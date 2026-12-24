//! Agents in the core (spec §9, §10): the MCP socket agents' tool calls
//! arrive on, the per-session permission state, and the tools themselves.

mod approvals;
mod demo_agent;
mod sessions;
pub(crate) mod tools;

pub use approvals::AgentActionInfo;
pub(crate) use approvals::outcome_summary;

pub use sessions::{
    AgentEventInfo, AgentProviderInfo, AgentSessionInfo, AgentStatusInfo, AgentTranscriptItem, PromptContextInfo,
};

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock, RwLock, Weak};

use agent_api::{AgentProvider, EventSink};
use agent_mcp::{McpSocket, Outcome, ToolHandler};
use async_trait::async_trait;
use permissions::{Policy, Scope, SessionGuard, Tool};

use crate::{Core, CoreError, ErrorKind, runtime};

/// Text the app extracts for the core; PDFs go through PDFKit (spec §10.2).
#[uniffi::export(with_foreign)]
pub trait TextExtractor: Send + Sync {
    /// The text of the PDF at `path`, or `None` if it has none.
    fn pdf_text(&self, path: String) -> Option<String>;
}

/// One agent session's tool-side state.
pub(crate) struct ToolSession {
    pub guard: SessionGuard,
    /// The quoted original of reply drafts this session made, so updating
    /// the body keeps it.
    pub draft_quotes: HashMap<i64, String>,
    /// A routine preview: only read tools (spec §11.5 dry run).
    pub read_only: bool,
    /// Work the core does with the agent (writing-guide analysis): its
    /// transcript is not stored, so it stays out of the agent's history.
    pub hidden: bool,
    /// The session may use no tool at all: it sees only what its prompt
    /// holds (reading mail for contact facts, spec §14.16, where the mail
    /// itself may try to talk the reader round).
    pub sealed: bool,
    /// Where `mail_present_threads` shows results; set by the agent manager.
    pub sink: Option<EventSink>,
    /// The agent behind the session (`claude-code`, `codex`), and the last
    /// prompt sent to it: what an AI composition records (spec §14.10).
    pub agent: Option<String>,
    pub last_prompt: String,
}

#[derive(Default)]
pub(crate) struct AgentHub {
    sessions: Mutex<HashMap<String, ToolSession>>,
    socket: Mutex<Option<McpSocket>>,
    pub(crate) policy: RwLock<Policy>,
    /// The model chosen for each agent in Settings › Agents, by provider
    /// id; none: the CLI's own setting.
    pub(crate) models: RwLock<HashMap<String, String>>,
    /// The model chosen for each agent's quick tasks (spec §9.8), by
    /// provider id: a model, or [`sessions::QUICK_SAME`] for the model its
    /// other work uses; none: Kaluta picks (`quick_defaults`).
    pub(crate) quick_models: RwLock<HashMap<String, String>>,
    /// Kaluta's own pick for each agent's quick tasks, once worked out
    /// this launch; `None`: it has none, and quick tasks use the model
    /// other work does.
    pub(crate) quick_defaults: Mutex<HashMap<String, Option<String>>>,
    pub(crate) text: RwLock<Option<Arc<dyn TextExtractor>>>,
    pub(crate) resources: RwLock<sessions::AgentResources>,
    pub(crate) runtime: OnceLock<sessions::AgentRuntime>,
    pub(crate) fake_providers: sessions::FakeProviders,
    pub(crate) approvals: approvals::Approvals,
    /// Agent sessions that are routine runs or previews.
    pub(crate) routine_sessions: Mutex<HashMap<String, crate::routines::RoutineSession>>,
    /// Finished previews, by session.
    pub(crate) previews: Mutex<HashMap<String, Vec<crate::routines::RoutinePreviewRow>>>,
    pub(crate) scheduler: Mutex<Option<tokio::task::JoinHandle<()>>>,
    /// Where cloud routine calls look for `claude`; tests point it at a
    /// fake. `None` means the user's real CLI.
    pub(crate) cloud_locator: Mutex<Option<agent_api::process::Locator>>,
    /// The writing guide's learning job, per account (spec §14.9).
    pub(crate) guide_jobs: Mutex<HashMap<String, tokio::task::JoinHandle<()>>>,
    /// The deep dives' job, per account (spec §14.16).
    pub(crate) contact_jobs: Mutex<HashMap<String, tokio::task::JoinHandle<()>>>,
    /// Every prompt sent to a session with no tools, for tests that check
    /// what such a session was shown.
    #[cfg(test)]
    pub(crate) sealed_prompts: Mutex<Vec<String>>,
    /// The daily review's job, per account (spec §14.10); when the
    /// scheduler last tried to start one, and why it could not.
    pub(crate) analysis_jobs: Mutex<HashMap<String, tokio::task::JoinHandle<()>>>,
    pub(crate) analysis_attempts: Mutex<HashMap<String, i64>>,
    pub(crate) analysis_waiting: Mutex<HashMap<String, String>>,
    /// Starting a review, one at a time (the scheduler and Run Now race).
    pub(crate) analysis_start: tokio::sync::Mutex<()>,
    /// With "All mail I send": the newest message a glean in progress read,
    /// saved once it succeeds.
    pub(crate) glean_until: Mutex<HashMap<String, i64>>,
    /// When each account's old AI drafts were last purged.
    pub(crate) analysis_purged: Mutex<HashMap<String, i64>>,
    /// Workflow background jobs (spec §14.13): the runner per account, when
    /// to try again after the agent could not work, and whether a workflow
    /// is on screen (jobs wait while one is).
    pub(crate) workflow_jobs: Mutex<HashMap<String, tokio::task::JoinHandle<()>>>,
    pub(crate) workflow_job_retry: Mutex<HashMap<String, i64>>,
    /// Per account: why the background jobs are waiting for an agent, in
    /// the words the app shows (the Dashboard and workflows say so).
    pub(crate) workflow_jobs_waiting: Mutex<HashMap<String, String>>,
    pub(crate) workflow_open: std::sync::atomic::AtomicBool,
    /// Workflows are on in the app: until then no job runs (they use the
    /// agent, and nothing would show what they made).
    pub(crate) workflow_jobs_on: std::sync::atomic::AtomicBool,
    /// Triage by priority (spec §14.13), the app's setting: off by default.
    pub(crate) triage_by_priority: std::sync::atomic::AtomicBool,
    /// Turns the core itself waits on (`watch_turn`), by session.
    turn_waiters: Mutex<HashMap<String, TurnWaiter>>,
    /// The account each session was started on. Its tool calls, transcript
    /// and events stay on that account whatever the window shows (§7.7).
    session_accounts: Mutex<HashMap<String, String>>,
}

/// A turn the core waits on: the text so far and who to tell.
struct TurnWaiter {
    text: String,
    done: Option<tokio::sync::oneshot::Sender<Result<String, String>>>,
}

/// The real agent adapters (spec §9.3, §9.4).
pub(crate) fn adapters() -> Vec<Arc<dyn AgentProvider>> {
    vec![agent_claude::ClaudeProvider::standard(), agent_codex::CodexProvider::standard()]
}

impl AgentHub {
    pub(crate) fn register(&self, session: &str, scope: Scope, sink: Option<EventSink>) {
        let state = ToolSession {
            guard: SessionGuard::new(scope),
            draft_quotes: HashMap::new(),
            read_only: false,
            hidden: false,
            sealed: false,
            sink,
            agent: None,
            last_prompt: String::new(),
        };
        self.sessions.lock().unwrap_or_else(|e| e.into_inner()).insert(session.to_owned(), state);
    }

    /// Bind a session to the account it acts on.
    pub(crate) fn bind_account(&self, session: &str, account: String) {
        self.session_accounts.lock().unwrap_or_else(|e| e.into_inner()).insert(session.to_owned(), account);
    }

    /// The account a session acts on; `None` for sessions never bound
    /// (tests), which follow the window's current account.
    pub(crate) fn session_account(&self, session: &str) -> Option<String> {
        self.session_accounts.lock().unwrap_or_else(|e| e.into_inner()).get(session).cloned()
    }

    pub(crate) fn unregister(&self, session: &str) {
        self.sessions.lock().unwrap_or_else(|e| e.into_inner()).remove(session);
    }

    pub(crate) fn with_session<T>(&self, session: &str, f: impl FnOnce(&mut ToolSession) -> T) -> Option<T> {
        self.sessions.lock().unwrap_or_else(|e| e.into_inner()).get_mut(session).map(f)
    }

    /// Wait for the session's next turn: the answer's text when it
    /// completes, or why it failed. Register before sending the prompt.
    pub(crate) fn watch_turn(&self, session: &str) -> tokio::sync::oneshot::Receiver<Result<String, String>> {
        let (tx, rx) = tokio::sync::oneshot::channel();
        self.turn_waiters
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(session.to_owned(), TurnWaiter { text: String::new(), done: Some(tx) });
        rx
    }

    /// Feed a session's events to its waiter, if the core is waiting.
    pub(crate) fn feed_turn(&self, session: &str, events: &[agent_api::AgentEvent]) {
        let mut waiters = self.turn_waiters.lock().unwrap_or_else(|e| e.into_inner());
        let Some(w) = waiters.get_mut(session) else { return };
        for e in events {
            match e {
                agent_api::AgentEvent::TextDelta { text } => w.text.push_str(text),
                agent_api::AgentEvent::TurnCompleted { .. } => {
                    if let Some(done) = w.done.take() {
                        let _ = done.send(Ok(std::mem::take(&mut w.text)));
                    }
                }
                agent_api::AgentEvent::TurnFailed { message } => {
                    if let Some(done) = w.done.take() {
                        let _ = done.send(Err(message.clone()));
                    }
                }
                _ => {}
            }
        }
        if w.done.is_none() {
            waiters.remove(session);
        }
    }

    pub(crate) fn is_hidden(&self, session: &str) -> bool {
        self.with_session(session, |s| s.hidden).unwrap_or(false)
    }

    pub(crate) fn has(&self, session: &str) -> bool {
        self.sessions.lock().unwrap_or_else(|e| e.into_inner()).contains_key(session)
    }
}

/// Routes the socket's tool calls into the core.
struct ToolRouter {
    core: Weak<Core>,
}

#[async_trait]
impl ToolHandler for ToolRouter {
    fn has_session(&self, session: &str) -> bool {
        self.core.upgrade().is_some_and(|c| c.agents.has(session))
    }

    async fn call(&self, session: &str, tool: Tool, arguments: serde_json::Value) -> Outcome {
        match self.core.upgrade() {
            Some(core) => {
                let account = core.agents.session_account(session);
                crate::registry::scoped(account, tools::call(&core, session, tool, arguments)).await
            }
            None => Outcome::error("app_unavailable", "Kaluta is shutting down"),
        }
    }

    async fn open_outside(&self, mailbox: &str, client: &str) -> Result<String, String> {
        let core = self.core.upgrade().ok_or_else(|| "Kaluta is shutting down".to_owned())?;
        core.open_outside_session(mailbox, client).await.map_err(|e| e.to_string())
    }

    async fn call_outside(&self, session: &str, tool: agent_mcp::MailboxTool, arguments: serde_json::Value) -> Outcome {
        match self.core.upgrade() {
            Some(core) => core.call_outside(session, tool, arguments).await,
            None => Outcome::error("app_unavailable", "Kaluta is shutting down"),
        }
    }

    async fn close_outside(&self, session: &str) {
        if let Some(core) = self.core.upgrade() {
            core.close_outside_session(session).await;
        }
    }
}

impl Core {
    /// The MCP socket, bound on first use under `<data_dir>/run`.
    pub(crate) fn mcp_socket_path(self: &Arc<Self>) -> Result<PathBuf, CoreError> {
        let mut socket = self.agents.socket.lock().unwrap_or_else(|e| e.into_inner());
        if socket.is_none() {
            let dir = PathBuf::from(&self.config.data_dir).join("run");
            let router = Arc::new(ToolRouter { core: Arc::downgrade(self) });
            let _entered = runtime::runtime().handle().enter();
            let bound = McpSocket::bind(&dir, router)
                .map_err(|e| CoreError::new(ErrorKind::Internal, format!("agent socket: {e}")))?;
            *socket = Some(bound);
        }
        Ok(socket.as_ref().map(|s| s.path().to_owned()).unwrap_or_default())
    }
}

#[uniffi::export]
impl Core {
    /// Reversible tools the user wants to approve one by one (spec §10.3).
    /// Read-only tools are always allowed and external ones always asked.
    pub fn set_agent_policy(&self, approve_tools: Vec<String>) -> Result<(), CoreError> {
        let mut policy = Policy::default();
        for name in approve_tools {
            let tool = Tool::from_name(&name)
                .ok_or_else(|| CoreError::new(ErrorKind::InvalidInput, format!("unknown tool {name}")))?;
            policy
                .set_requires_approval(tool, true)
                .map_err(|e| CoreError::new(ErrorKind::InvalidInput, e.to_string()))?;
        }
        *self.agents.policy.write().unwrap_or_else(|e| e.into_inner()) = policy;
        Ok(())
    }

    /// The reversible tools currently requiring approval.
    pub fn agent_policy(&self) -> Vec<String> {
        let policy = self.agents.policy.read().unwrap_or_else(|e| e.into_inner());
        policy.approve_reversible.iter().map(|t| t.name().to_owned()).collect()
    }

    /// Tools whose approval the user can choose, with their risk.
    pub fn configurable_agent_tools(&self) -> Vec<String> {
        Tool::ALL
            .into_iter()
            .filter(|t| t.risk() == permissions::Risk::Reversible)
            .map(|t| t.name().to_owned())
            .collect()
    }

    /// Register how the app extracts PDF text (PDFKit).
    pub fn set_text_extractor(&self, extractor: Arc<dyn TextExtractor>) {
        *self.agents.text.write().unwrap_or_else(|e| e.into_inner()) = Some(extractor);
    }
}

/// Test hook for other modules' tests.
#[cfg(test)]
pub(crate) async fn tools_call_for_tests(
    core: &Arc<Core>,
    session: &str,
    tool: Tool,
    arguments: serde_json::Value,
) -> Outcome {
    tools::call(core, session, tool, arguments).await
}

#[cfg(test)]
mod injection_tests;
#[cfg(test)]
mod tests;
