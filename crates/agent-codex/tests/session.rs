//! A Codex session against a fake app-server.

use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::time::Duration;

use agent_api::process::Locator;
use agent_api::{
    AgentError, AgentEvent, AgentProvider, EventSink, McpEndpoint, PromptContext, SessionConfig, SessionId, TurnInput,
    Usage,
};
use agent_codex::CodexProvider;
use serde_json::Value;
use tokio::sync::mpsc;

fn setup(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!("oagc-codex-session-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    let fake = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fake_app_server.py");
    std::fs::copy(&fake, d.join("codex")).unwrap();
    std::fs::set_permissions(d.join("codex"), std::fs::Permissions::from_mode(0o755)).unwrap();
    std::fs::write(d.join("prompt.md"), "mail rules").unwrap();
    d
}

fn config(d: &Path, resume: Option<&str>) -> SessionConfig {
    SessionConfig {
        session_id: SessionId("agent-3".into()),
        mcp: McpEndpoint {
            shim_path: "/Apps/Kaluta.app/Contents/MacOS/kaluta-mcp".into(),
            socket_path: "/tmp/s.sock".into(),
        },
        system_prompt_file: d.join("prompt.md"),
        working_dir: d.to_owned(),
        model: None,
        effort: None,
        max_turns: 40,
        max_budget_usd: None,
        resume: resume.map(str::to_owned),
        ephemeral: false,
        env: vec![],
    }
}

async fn until_done(rx: &mut mpsc::UnboundedReceiver<(SessionId, AgentEvent)>) -> Vec<AgentEvent> {
    let mut out = Vec::new();
    loop {
        let (_, e) = tokio::time::timeout(Duration::from_secs(10), rx.recv()).await.expect("events in time").unwrap();
        let end = matches!(e, AgentEvent::TurnCompleted { .. } | AgentEvent::TurnFailed { .. });
        out.push(e);
        if end {
            return out;
        }
    }
}

fn turn(text: &str) -> TurnInput {
    TurnInput { prompt: text.into(), context: PromptContext::default() }
}

fn received(d: &Path) -> Vec<Value> {
    std::fs::read_to_string(d.join("received.jsonl"))
        .unwrap()
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect()
}

#[tokio::test]
async fn a_turn_maps_codex_notifications_and_refuses_approval_requests() {
    let d = setup("turn");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let mut session =
        provider.start_session(config(&d, None), EventSink::new(SessionId("agent-3".into()), tx)).await.unwrap();
    assert_eq!(rx.recv().await.unwrap().1, AgentEvent::SessionStarted { external_id: Some("thr_1".into()) });
    assert_eq!(session.external_id().as_deref(), Some("thr_1"));

    session.send(turn("anything unread?")).await.unwrap();
    let events = until_done(&mut rx).await;
    assert_eq!(
        events,
        vec![
            AgentEvent::TurnStarted,
            AgentEvent::ToolCallStarted {
                call_id: "call_1".into(),
                tool: "mail_search".into(),
                args_summary: "query: is:unread".into()
            },
            AgentEvent::ToolCallFinished { call_id: "call_1".into(), ok: true, summary: "{\"threads\":[]}".into() },
            AgentEvent::ThinkingDelta { text: "Checking.".into() },
            AgentEvent::TextDelta { text: "No unread ".into() },
            AgentEvent::TextDelta { text: "mail.".into() },
            AgentEvent::TurnCompleted {
                usage: Some(Usage { input_tokens: 50, output_tokens: 7, cached_input_tokens: 10 }),
                cost_usd: None,
            },
        ]
    );

    let argv: Vec<String> = serde_json::from_str(&std::fs::read_to_string(d.join("argv.json")).unwrap()).unwrap();
    assert_eq!(&argv[..3], ["app-server", "--listen", "stdio://"]);
    let joined = argv.join(" ");
    assert!(joined.contains(r#"mcp_servers={kaluta={command="/Apps/Kaluta.app/Contents/MacOS/kaluta-mcp",args=["--socket","/tmp/s.sock","--session","agent-3"]"#), "{joined}");
    assert!(joined.contains(r#"sandbox_mode="read-only""#) && joined.contains(r#"approval_policy="never""#));
    assert!(joined.contains("--disable shell_tool") && joined.contains("--disable unified_exec"));

    let got = received(&d);
    assert_eq!(got[0]["method"], "initialize");
    assert!(got[0].get("jsonrpc").is_none(), "the protocol omits the jsonrpc field");
    assert_eq!(got[0]["params"]["clientInfo"]["name"], "kaluta");
    assert_eq!(got[1]["method"], "initialized");
    assert_eq!(got[2]["method"], "thread/start");
    assert_eq!(got[2]["params"]["sandbox"], "read-only");
    assert_eq!(got[2]["params"]["approvalPolicy"], "never");
    assert_eq!(got[2]["params"]["ephemeral"], false, "a conversation the user can continue is saved");
    assert_eq!(got[2]["params"]["developerInstructions"], "mail rules");
    assert_eq!(got[3]["method"], "turn/start");
    assert_eq!(got[3]["params"]["threadId"], "thr_1");
    let refusal = got.iter().find(|m| m["id"] == 900).expect("answered the approval request");
    assert_eq!(refusal["error"]["code"], -32601);
    session.close().await;
}

/// A one-off job is not saved by Codex, so it stays out of the user's
/// ChatGPT history, and no thread id is kept to resume.
#[tokio::test]
async fn a_one_off_job_is_not_saved() {
    let d = setup("unsaved");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let cfg = SessionConfig { ephemeral: true, ..config(&d, None) };
    let mut session = provider.start_session(cfg, EventSink::new(SessionId("agent-3".into()), tx)).await.unwrap();
    assert_eq!(rx.recv().await.unwrap().1, AgentEvent::SessionStarted { external_id: None });
    let start = received(&d).into_iter().find(|m| m["method"] == "thread/start").unwrap();
    assert_eq!(start["params"]["ephemeral"], true);
    session.close().await;
}

#[tokio::test]
async fn interrupt_resume_and_busy() {
    let d = setup("interrupt");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let mut session = provider
        .start_session(config(&d, Some("thr_old")), EventSink::new(SessionId("agent-3".into()), tx))
        .await
        .unwrap();
    assert_eq!(rx.recv().await.unwrap().1, AgentEvent::SessionStarted { external_id: Some("thr_old".into()) });

    session.send(turn("please hang")).await.unwrap();
    assert_eq!(session.send(turn("again")).await.unwrap_err(), AgentError::Busy);
    session.cancel().await.unwrap();
    let events = until_done(&mut rx).await;
    assert_eq!(events.last(), Some(&AgentEvent::TurnFailed { message: "The turn was stopped.".into() }));

    session.send(turn("fine")).await.unwrap();
    assert!(matches!(until_done(&mut rx).await.last(), Some(AgentEvent::TurnCompleted { .. })));
    let got = received(&d);
    assert!(got.iter().any(|m| m["method"] == "thread/resume" && m["params"]["threadId"] == "thr_old"));
    assert!(got.iter().any(|m| m["method"] == "turn/interrupt" && m["params"]["turnId"] == "turn_1"));
    session.close().await;
}

/// Codex is set to a model the account cannot use: the turn goes again
/// on the account's default, the provider remembers it for its next
/// sessions, and the models it lists leave hidden ones out.
#[tokio::test]
async fn a_refused_model_falls_back_to_the_accounts_default() {
    let d = setup("refused");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let mut session =
        provider.start_session(config(&d, None), EventSink::new(SessionId("agent-3".into()), tx)).await.unwrap();
    rx.recv().await.unwrap();
    session.send(turn("please refuse")).await.unwrap();
    let events = until_done(&mut rx).await;
    assert!(matches!(events.last(), Some(AgentEvent::TurnCompleted { .. })), "{events:?}");
    let starts: Vec<Value> = received(&d).into_iter().filter(|m| m["method"] == "turn/start").collect();
    assert_eq!(starts.len(), 2);
    assert_eq!(starts[1]["params"]["model"], "gpt-5.5", "the account's default");
    let fallback = provider.model_fallback().unwrap();
    assert_eq!(
        (fallback.requested, fallback.refused.as_str(), fallback.used.as_str()),
        (None, "gpt-6.1-sol", "gpt-5.5")
    );
    session.close().await;

    // The next session starts on the model that worked.
    let (tx, mut rx) = mpsc::unbounded_channel();
    let mut next =
        provider.start_session(config(&d, None), EventSink::new(SessionId("agent-4".into()), tx)).await.unwrap();
    rx.recv().await.unwrap();
    let start = received(&d).into_iter().find(|m| m["method"] == "thread/start").unwrap();
    assert_eq!(start["params"]["model"], "gpt-5.5");
    next.close().await;

    let models = provider.models().await.unwrap();
    assert_eq!(models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(), ["gpt-5.5-mini", "gpt-5.5"]);
    assert!(models[1].is_default && models[1].name == "GPT-5.5");
}

#[test]
fn a_refused_model_reads_as_what_to_do() {
    let raw = r#"{"type":"error","status":400,"error":{"type":"invalid_request_error","message":"The 'gpt-6.1-sol' model is not supported when using Codex with a ChatGPT account."}}"#;
    assert_eq!(agent_codex::refused_model(raw).as_deref(), Some("gpt-6.1-sol"));
    let text = agent_codex::readable_error(raw, None);
    assert!(text.starts_with("Codex is set to use gpt-6.1-sol, which your account can't use."), "{text}");
    assert!(text.contains("Settings › Agents") && !text.contains('{'));
    assert!(agent_codex::readable_error(raw, Some("gpt-6.1-sol")).starts_with("The model chosen in Kaluta's Settings"));
    assert_eq!(agent_codex::readable_error(r#"{"error":{"message":"Rate limited."}}"#, None), "Rate limited.");
    assert_eq!(agent_codex::readable_error("Codex stopped", None), "Codex stopped");
    assert!(agent_codex::refused_model("Codex stopped").is_none());
}

/// Effort is Kaluta's control of speed and spend: sent with the turn when
/// the task has a level, left to Codex's own setting when it has none,
/// and dropped for a model that does not offer it.
#[tokio::test]
async fn a_tasks_effort_goes_with_the_turn_and_is_dropped_when_refused() {
    let d = setup("effort");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let cfg = SessionConfig { effort: Some(agent_api::Effort::Low), ..config(&d, None) };
    let mut session = provider.start_session(cfg, EventSink::new(SessionId("agent-3".into()), tx)).await.unwrap();
    rx.recv().await.unwrap();
    session.send(turn("sort these")).await.unwrap();
    until_done(&mut rx).await;
    session.send(turn("this model is picky")).await.unwrap();
    let events = until_done(&mut rx).await;
    assert!(matches!(events.last(), Some(AgentEvent::TurnCompleted { .. })), "{events:?}");
    session.send(turn("and again")).await.unwrap();
    until_done(&mut rx).await;
    let starts: Vec<Value> = received(&d).into_iter().filter(|m| m["method"] == "turn/start").collect();
    assert_eq!(starts.len(), 4);
    assert_eq!(starts[0]["params"]["effort"], "low");
    assert_eq!(starts[1]["params"]["effort"], "low", "asked for, and refused");
    assert!(starts[2]["params"].get("effort").is_none(), "the same turn again on the model's own setting");
    assert!(starts[3]["params"].get("effort").is_none(), "not asked for again in this session");
    session.close().await;

    let d = setup("no-effort");
    let (tx, mut rx) = mpsc::unbounded_channel();
    let provider = CodexProvider::new(Locator::only(vec![d.clone()]));
    let mut session =
        provider.start_session(config(&d, None), EventSink::new(SessionId("agent-3".into()), tx)).await.unwrap();
    rx.recv().await.unwrap();
    session.send(turn("what you asked directly")).await.unwrap();
    until_done(&mut rx).await;
    let starts: Vec<Value> = received(&d).into_iter().filter(|m| m["method"] == "turn/start").collect();
    assert!(starts[0]["params"].get("effort").is_none(), "Codex's own setting");
    session.close().await;
}
