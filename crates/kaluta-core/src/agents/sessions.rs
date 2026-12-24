//! Agent sessions across the FFI (spec §4.2, §9.5): providers, start,
//! prompt, cancel, close, and the event stream batched every 16 ms so a
//! fast token stream costs Swift one main-actor hop per frame.

use std::collections::BTreeSet;
use std::path::PathBuf;
use std::sync::{Arc, OnceLock, Weak};
use std::time::Duration;

use agent_api::{
    AgentError, AgentEvent, AgentManager, AgentProvider, AgentStatus, EventSink, McpEndpoint, PromptContext,
    ProviderId, SessionConfig, SessionId, TurnInput,
};
use mail_domain::ThreadId;
use permissions::Scope;
use tokio::sync::mpsc;

use crate::events::CoreEvent;
use crate::{Core, CoreError, ErrorKind, EventBus, runtime};

/// Events from one session within one frame are sent together.
pub const AGENT_EVENT_BATCH: Duration = Duration::from_millis(16);

/// A quick-task model choice that means "the model other work uses".
pub const QUICK_SAME: &str = "same";
/// Kaluta's pick for Claude's quick tasks: the alias for the latest of
/// the family that was quickest at triage when measured (2026-12-19,
/// `docs/plans/stage-b-2026-12.md`). Not `haiku`: the CLI's alias named
/// an old model that was the slowest.
const CLAUDE_QUICK_MODEL: &str = "sonnet";
/// The family of Codex's small models, as their ids end. Codex has no
/// alias for "the latest of a family", so the pick is read from the
/// account's own list.
const CODEX_QUICK_FAMILY: &str = "-luna";

/// Kaluta's pick for Codex's quick tasks from the account's models, as
/// listed (newest first): the first of the small family, if any.
fn codex_quick_pick(models: &[agent_api::AgentModel]) -> Option<String> {
    models.iter().map(|m| m.id.as_str()).find(|id| id.to_lowercase().ends_with(CODEX_QUICK_FAMILY)).map(str::to_owned)
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum AgentStatusInfo {
    Ready { version: String },
    NotInstalled,
    NotAuthenticated { version: String },
    UpdateRequired { version: String, minimum: String },
    Error { message: String },
}

impl From<AgentStatus> for AgentStatusInfo {
    fn from(s: AgentStatus) -> Self {
        match s {
            AgentStatus::Ready { version, .. } => Self::Ready { version },
            AgentStatus::NotInstalled => Self::NotInstalled,
            AgentStatus::NotAuthenticated { version, .. } => Self::NotAuthenticated { version },
            AgentStatus::UpdateRequired { version, minimum, .. } => Self::UpdateRequired { version, minimum },
            AgentStatus::Error { message } => Self::Error { message },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AgentProviderInfo {
    /// `claude-code` or `codex`.
    pub id: String,
    pub name: String,
    pub status: AgentStatusInfo,
}

/// A model an agent's account can use (Settings › Agents).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AgentModelInfo {
    pub id: String,
    pub name: String,
    pub is_default: bool,
}

/// The model an agent was asked for was refused this launch, and another
/// was used: the one asked for (none: the CLI's own setting), the one
/// refused, the one used.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct AgentModelFallback {
    pub requested: Option<String>,
    pub refused: String,
    pub used: String,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct PromptContextInfo {
    pub mailbox_id: Option<String>,
    /// One line on what the list shows (spec §9.7).
    pub list_description: Option<String>,
    /// The rows on screen, top first; the context when nothing is selected.
    pub visible_thread_ids: Vec<String>,
    pub selected_thread_ids: Vec<String>,
    pub search_query: Option<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct AgentSessionInfo {
    pub session_id: String,
    pub provider: String,
    /// The first prompt.
    pub title: String,
    pub started_at: i64,
    pub prompt_count: u32,
    pub cost_usd: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum AgentTranscriptItem {
    Prompt { text: String },
    Event { event: AgentEventInfo },
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum AgentEventInfo {
    SessionStarted {
        external_id: Option<String>,
    },
    TurnStarted,
    TextDelta {
        text: String,
    },
    ThinkingDelta {
        text: String,
    },
    ToolCallStarted {
        call_id: String,
        tool: String,
        args_summary: String,
    },
    ToolCallFinished {
        call_id: String,
        ok: bool,
        summary: String,
    },
    ActionProposed {
        action_id: i64,
        tool: String,
        summary: String,
        draft_id: Option<i64>,
    },
    /// A proposal was decided (by the user, a timeout or the session ending).
    ActionResolved {
        action_id: i64,
        approved: bool,
    },
    ResultsAvailable {
        thread_ids: Vec<String>,
        title: Option<String>,
    },
    TurnCompleted {
        input_tokens: Option<u64>,
        output_tokens: Option<u64>,
        cost_usd: Option<f64>,
    },
    TurnFailed {
        message: String,
    },
    SessionEnded,
}

impl From<AgentEvent> for AgentEventInfo {
    fn from(e: AgentEvent) -> Self {
        match e {
            AgentEvent::SessionStarted { external_id } => Self::SessionStarted { external_id },
            AgentEvent::TurnStarted => Self::TurnStarted,
            AgentEvent::TextDelta { text } => Self::TextDelta { text },
            AgentEvent::ThinkingDelta { text } => Self::ThinkingDelta { text },
            AgentEvent::ToolCallStarted { call_id, tool, args_summary } => {
                Self::ToolCallStarted { call_id, tool, args_summary }
            }
            AgentEvent::ToolCallFinished { call_id, ok, summary } => Self::ToolCallFinished { call_id, ok, summary },
            AgentEvent::ActionProposed { action_id, tool, summary, draft_id } => {
                Self::ActionProposed { action_id, tool, summary, draft_id }
            }
            AgentEvent::ActionResolved { action_id, approved } => Self::ActionResolved { action_id, approved },
            AgentEvent::ResultsAvailable { thread_ids, title } => {
                Self::ResultsAvailable { thread_ids: thread_ids.into_iter().map(|t| t.0).collect(), title }
            }
            AgentEvent::TurnCompleted { usage, cost_usd } => Self::TurnCompleted {
                input_tokens: usage.map(|u| u.input_tokens),
                output_tokens: usage.map(|u| u.output_tokens),
                cost_usd,
            },
            AgentEvent::TurnFailed { message } => Self::TurnFailed { message },
            AgentEvent::SessionEnded => Self::SessionEnded,
        }
    }
}

/// Forward agent events to Swift, one `AgentEvents` per session per frame,
/// storing each session's transcript on the way.
async fn forward(mut rx: mpsc::UnboundedReceiver<(SessionId, AgentEvent)>, events: EventBus, core: Weak<Core>) {
    while let Some(first) = rx.recv().await {
        let mut batch = vec![first];
        let deadline = tokio::time::Instant::now() + AGENT_EVENT_BATCH;
        while let Ok(Some(e)) = tokio::time::timeout_at(deadline, rx.recv()).await {
            batch.push(e);
        }
        // Per session, in arrival order.
        let mut sessions: Vec<(SessionId, Vec<AgentEvent>)> = Vec::new();
        for (sid, e) in batch {
            match sessions.iter_mut().find(|(s, _)| *s == sid) {
                Some((_, list)) => list.push(e),
                None => sessions.push((sid, vec![e])),
            }
        }
        for (sid, list) in sessions {
            let list = agent_api::coalesce(list);
            let ended = list.iter().find_map(|e| match e {
                AgentEvent::TurnCompleted { .. } => Some(true),
                AgentEvent::TurnFailed { .. } => Some(false),
                _ => None,
            });
            let account = core.upgrade().and_then(|c| c.agents.session_account(sid.as_str()));
            if let Some(core) = core.upgrade() {
                core.agents.feed_turn(sid.as_str(), &list);
                if !core.agents.is_hidden(sid.as_str()) {
                    crate::registry::scoped(account.clone(), core.persist_agent_events(&sid, &list)).await;
                }
                // Routine runs finish when their turn does (off this task, so
                // the event stream keeps flowing while the run is recorded).
                if let Some(succeeded) = ended {
                    let session = sid.0.clone();
                    let account = account.clone();
                    tokio::spawn(crate::registry::scoped(account, async move {
                        core.routine_turn_ended(&session, succeeded).await
                    }));
                }
            }
            // The core's own sessions (writing-guide analysis) are not the
            // window's business.
            if core.upgrade().is_some_and(|c| c.agents.is_hidden(sid.as_str())) {
                continue;
            }
            events
                .for_account(account)
                .emit(CoreEvent::AgentEvents { session_id: sid.0, events: list.into_iter().map(Into::into).collect() });
        }
    }
}

/// Paths the app provides: the bundled shim and system prompt.
#[derive(Debug, Clone, Default)]
pub(crate) struct AgentResources {
    pub shim_path: PathBuf,
    pub system_prompt_path: PathBuf,
}

pub(crate) struct AgentRuntime {
    pub manager: AgentManager,
    pub tx: mpsc::UnboundedSender<(SessionId, AgentEvent)>,
}

impl Core {
    /// The providers the app offers: the real adapters, or fakes installed
    /// for UI development and tests.
    fn agent_providers(&self) -> Vec<Arc<dyn AgentProvider>> {
        if let Some(fakes) = self.agents.fake_providers.get() {
            return fakes.clone();
        }
        crate::agents::adapters()
    }

    pub(crate) fn agent_runtime(self: &Arc<Self>) -> &AgentRuntime {
        self.agents.runtime.get_or_init(|| {
            let (tx, rx) = mpsc::unbounded_channel();
            runtime::runtime().spawn(forward(rx, self.events.clone(), Arc::downgrade(self)));
            // Unique across launches: the id keys the stored transcript.
            let mut b = [0u8; 4];
            let _ = getrandom::fill(&mut b);
            let prefix = format!("agent-{}", b.iter().map(|x| format!("{x:02x}")).collect::<String>());
            AgentRuntime { manager: AgentManager::new(self.agent_providers(), prefix, tx.clone()), tx }
        })
    }

    /// Store a batch of a session's events in its transcript. Deltas were
    /// already merged; start and end markers are kept as columns instead.
    async fn persist_agent_events(&self, sid: &SessionId, events: &[AgentEvent]) {
        let Ok(db) = self.db() else { return };
        let uuid = sid.0.clone();
        let events = events.to_vec();
        let written = db
            .write(move |tx| {
                for e in &events {
                    match e {
                        AgentEvent::SessionStarted { external_id: Some(id) } => {
                            mail_store::agents::set_external_id(tx, &uuid, id)?
                        }
                        AgentEvent::SessionStarted { .. } | AgentEvent::SessionEnded | AgentEvent::TurnStarted => {}
                        other => {
                            if let AgentEvent::TurnCompleted { cost_usd: Some(cost), .. } = other {
                                mail_store::agents::add_cost(tx, &uuid, *cost)?;
                            }
                            let json = serde_json::to_string(other).unwrap_or_default();
                            mail_store::agents::append(tx, &uuid, "agent", &json)?;
                        }
                    }
                }
                Ok(())
            })
            .await;
        if let Err(e) = written {
            tracing::warn!(error = %e, "storing the agent transcript failed");
        }
    }
}

fn provider_id(id: &str) -> Result<ProviderId, CoreError> {
    match id {
        "claude-code" => Ok(ProviderId::ClaudeCode),
        "codex" => Ok(ProviderId::Codex),
        other => Err(CoreError::new(ErrorKind::InvalidInput, format!("unknown agent {other:?}"))),
    }
}

impl From<AgentError> for CoreError {
    fn from(e: AgentError) -> Self {
        let kind = match e {
            AgentError::NotInstalled(_) | AgentError::UnknownSession => ErrorKind::NotFound,
            AgentError::NotAuthenticated(_) => ErrorKind::Auth,
            AgentError::Busy => ErrorKind::InvalidInput,
            _ => ErrorKind::Agent,
        };
        CoreError::new(kind, e.to_string())
    }
}

#[uniffi::export]
impl Core {
    /// Where the bundled `kaluta-mcp` and `agent-system-prompt.md` are.
    /// Called once at launch.
    pub fn configure_agents(&self, shim_path: String, system_prompt_path: String) {
        *self.agents.resources.write().unwrap_or_else(|e| e.into_inner()) =
            AgentResources { shim_path: shim_path.into(), system_prompt_path: system_prompt_path.into() };
    }

    /// Development and UI tests: replace the real agents with scripted ones
    /// that echo prompts. Only effective before the first agent call.
    pub fn debug_use_fake_agents(&self) {
        let fakes: Vec<Arc<dyn AgentProvider>> = vec![
            Arc::new(agent_api::fake::FakeAgent::ready(ProviderId::ClaudeCode)),
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::Codex, AgentStatus::NotInstalled)),
        ];
        let _ = self.agents.fake_providers.set(fakes);
        // With scripted agents, cloud routines must not reach the real CLI.
        let mut cloud = self.agents.cloud_locator.lock().unwrap_or_else(|e| e.into_inner());
        if cloud.is_none() {
            *cloud = Some(agent_api::process::Locator::only(vec![]));
        }
    }

    /// The workflow demo (docs/plans/design-review.md): like
    /// [`Self::debug_use_fake_agents`], but Claude Code carries out a few
    /// requests with the real tools (result lists, drafts, approvals,
    /// routine runs). Only effective before the first agent call.
    pub fn debug_use_demo_agents(&self) {
        let agents: Vec<Arc<dyn AgentProvider>> = vec![
            Arc::new(super::demo_agent::DemoAgent::ready(ProviderId::ClaudeCode)),
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::Codex, AgentStatus::NotInstalled)),
        ];
        let _ = self.agents.fake_providers.set(agents);
        let mut cloud = self.agents.cloud_locator.lock().unwrap_or_else(|e| e.into_inner());
        if cloud.is_none() {
            *cloud = Some(agent_api::process::Locator::only(vec![]));
        }
    }

    /// Installed agents and whether they can be used. Cached per launch
    /// unless `refresh`.
    pub async fn list_agent_providers(self: Arc<Self>, refresh: bool) -> Vec<AgentProviderInfo> {
        let core = self.clone();
        let providers = runtime::run(async move {
            let statuses = core.agent_runtime().manager.statuses(refresh).await;
            // A fresh look that finds an agent ready (the user signed in
            // again, Settings › Agents checked): background work waiting
            // for one tries again on its next look, not in an hour.
            if refresh && statuses.iter().any(|(_, s)| matches!(s, AgentStatus::Ready { .. })) {
                core.agents.workflow_job_retry.lock().unwrap_or_else(|e| e.into_inner()).clear();
            }
            Ok::<_, CoreError>(
                statuses
                    .into_iter()
                    .map(|(id, status)| AgentProviderInfo {
                        id: id.as_str().to_owned(),
                        name: id.display_name().to_owned(),
                        status: status.into(),
                    })
                    .collect(),
            )
        })
        .await
        .unwrap_or_default();
        if refresh {
            self.agent_connected_again().await;
        }
        providers
    }

    /// After a fresh look at the agents: when the one background work uses
    /// is ready, the app stops saying that work is waiting for it. The
    /// reason was true when the last try failed; it is not left on screen
    /// until the next try happens to run.
    async fn agent_connected_again(self: &Arc<Self>) {
        let Some(account) = self.effective_account_id() else { return };
        if !matches!(self.learning_agent().await, Ok(Ok(_))) {
            return;
        }
        let was_waiting =
            self.agents.workflow_jobs_waiting.lock().unwrap_or_else(|e| e.into_inner()).remove(&account).is_some();
        if was_waiting {
            self.account_events().emit(CoreEvent::WorkflowsChanged);
        }
    }

    /// The model `provider`'s sessions use from now on (Settings › Agents);
    /// none: the CLI's own setting.
    pub fn set_agent_model(&self, provider: String, model: Option<String>) -> Result<(), CoreError> {
        let id = provider_id(&provider)?;
        let mut models = self.agents.models.write().unwrap_or_else(|e| e.into_inner());
        match model.filter(|m| !m.trim().is_empty()) {
            Some(m) => models.insert(id.as_str().to_owned(), m.trim().to_owned()),
            None => models.remove(id.as_str()),
        };
        Ok(())
    }

    /// The model `provider`'s quick tasks use from now on (spec §9.8: the
    /// background tasks at low effort): a model, [`QUICK_SAME`] for the
    /// one its other work uses, or none for Kaluta's pick.
    pub fn set_agent_quick_model(&self, provider: String, model: Option<String>) -> Result<(), CoreError> {
        let id = provider_id(&provider)?;
        let mut models = self.agents.quick_models.write().unwrap_or_else(|e| e.into_inner());
        match model.filter(|m| !m.trim().is_empty()) {
            Some(m) => models.insert(id.as_str().to_owned(), m.trim().to_owned()),
            None => models.remove(id.as_str()),
        };
        Ok(())
    }

    /// Kaluta's pick for `provider`'s quick tasks, for Settings to name;
    /// none: the model its other work uses.
    pub async fn agent_quick_default(self: Arc<Self>, provider: String) -> Result<Option<String>, CoreError> {
        let id = provider_id(&provider)?;
        runtime::run(async move { Ok(self.quick_default(id).await) }).await
    }

    /// The models `provider`'s signed-in account can use; empty where the
    /// CLI lists none (no choice offered).
    pub async fn list_agent_models(self: Arc<Self>, provider: String) -> Result<Vec<AgentModelInfo>, CoreError> {
        let id = provider_id(&provider)?;
        let core = self.clone();
        runtime::run(async move {
            let models = core.agent_runtime().manager.models(id).await?;
            Ok(models
                .into_iter()
                .map(|m| AgentModelInfo { id: m.id, name: m.name, is_default: m.is_default })
                .collect())
        })
        .await
    }

    /// A model `provider` refused this launch, and what was used instead.
    pub fn agent_model_fallback(self: Arc<Self>, provider: String) -> Option<AgentModelFallback> {
        let id = provider_id(&provider).ok()?;
        self.agent_runtime().manager.model_fallback(id).map(|f| AgentModelFallback {
            requested: f.requested,
            refused: f.refused,
            used: f.used,
        })
    }

    /// Start a session with `provider`. With `selection`, the agent can only
    /// see those threads (spec §10.3). Returns Kaluta's session id.
    pub async fn start_agent_session(
        self: Arc<Self>,
        provider: String,
        selection: Option<Vec<String>>,
        resume: Option<String>,
    ) -> Result<String, CoreError> {
        let provider = provider_id(&provider)?;
        let id = self.agent_runtime().manager.new_session_id();
        self.start_session_with_id(provider, id, selection, resume, true, false, None).await
    }

    /// A session whose tools may only read (spec §14.5, §14.8): the
    /// composer's writing help and task suggestions. Anything that would
    /// change mail is refused by the core, whatever the agent is told.
    /// These are one-off jobs, so the provider is asked not to save them.
    pub async fn start_read_only_agent_session(
        self: Arc<Self>,
        provider: String,
        selection: Vec<String>,
    ) -> Result<String, CoreError> {
        self.start_read_only_session_for(provider, selection, None).await
    }

    /// Continue a stored conversation (spec §9.3, §9.4): the agent CLI
    /// resumes its own session and the transcript keeps growing.
    pub async fn resume_agent_session(self: Arc<Self>, session_id: String) -> Result<String, CoreError> {
        let rt = self.agent_runtime();
        if rt.manager.provider_of(&SessionId(session_id.clone())).await.is_ok() {
            return Ok(session_id); // still live
        }
        let db = self.db()?;
        let uuid = session_id.clone();
        let row = runtime::run(async move { Ok(db.read(move |c| mail_store::agents::get_session(c, &uuid)).await?) })
            .await?
            .ok_or_else(|| CoreError::new(ErrorKind::NotFound, "no such conversation"))?;
        let provider = provider_id(&row.provider)?;
        self.start_session_with_id(provider, SessionId(session_id), None, row.external_id, true, false, None).await
    }

    /// Stored conversations, newest first.
    pub async fn list_agent_history(&self, limit: u32) -> Result<Vec<AgentSessionInfo>, CoreError> {
        let db = self.db()?;
        runtime::run(async move {
            let rows = db.read(move |c| mail_store::agents::list_sessions(c, limit)).await?;
            Ok(rows
                .into_iter()
                .map(|r| AgentSessionInfo {
                    session_id: r.uuid,
                    provider: r.provider,
                    title: r.title,
                    started_at: r.started_at,
                    prompt_count: r.prompt_count,
                    cost_usd: r.cost_usd,
                })
                .collect())
        })
        .await
    }

    /// A stored conversation's prompts and events, for showing it again.
    pub async fn agent_transcript(&self, session_id: String) -> Result<Vec<AgentTranscriptItem>, CoreError> {
        // The session's own account, whatever the window shows (§7.7).
        let account = self.agents.session_account(&session_id).or_else(|| self.effective_account_id());
        crate::registry::scoped(account, async move {
            let db = self.db()?;
            runtime::run(async move {
                let rows = db.read(move |c| mail_store::agents::transcript(c, &session_id)).await?;
                Ok(rows
                    .into_iter()
                    .filter_map(|r| match r.role.as_str() {
                        "user" => serde_json::from_str::<String>(&r.content_json)
                            .ok()
                            .map(|text| AgentTranscriptItem::Prompt { text }),
                        _ => serde_json::from_str::<AgentEvent>(&r.content_json)
                            .ok()
                            .map(|e| AgentTranscriptItem::Event { event: e.into() }),
                    })
                    .collect())
            })
            .await
        })
        .await
    }
    /// Send a prompt; the reply streams as `AgentEvents`.
    pub async fn send_agent_prompt(
        self: Arc<Self>,
        session_id: String,
        prompt: String,
        context: PromptContextInfo,
    ) -> Result<(), CoreError> {
        // The session's own account, whatever the window shows (§7.7).
        let account = self.agents.session_account(&session_id).or_else(|| self.effective_account_id());
        crate::registry::scoped(account, async move {
            let turn = TurnInput {
                prompt,
                context: PromptContext {
                    mailbox: context.mailbox_id,
                    list_description: context.list_description,
                    visible_thread_ids: context.visible_thread_ids.into_iter().map(ThreadId).collect(),
                    selected_thread_ids: context.selected_thread_ids.into_iter().map(ThreadId).collect(),
                    search_query: context.search_query,
                },
            };
            // A new prompt from the user resets the session's bulk count.
            self.agents.with_session(&session_id, |s| {
                s.guard.new_user_prompt();
                s.last_prompt = turn.prompt.clone();
            });
            if let Ok(db) = self.db()
                && !self.agents.is_hidden(&session_id)
            {
                let (uuid, text) = (session_id.clone(), serde_json::to_string(&turn.prompt).unwrap_or_default());
                let _ = runtime::run(async move {
                    Ok::<_, CoreError>(db.write(move |tx| mail_store::agents::append(tx, &uuid, "user", &text)).await?)
                })
                .await;
            }
            let core = self.clone();
            runtime::run(async move { Ok(core.agent_runtime().manager.send(&SessionId(session_id), turn).await?) })
                .await
        })
        .await
    }

    pub async fn cancel_agent_turn(self: Arc<Self>, session_id: String) -> Result<(), CoreError> {
        // Cancelling rejects whatever the turn is waiting on (spec §10.4).
        self.agents.approvals.reject_session(&session_id);
        let core = self.clone();
        runtime::run(async move { Ok(core.agent_runtime().manager.cancel(&SessionId(session_id)).await?) }).await
    }

    /// End a session; its pending tool calls are refused from now on.
    pub async fn close_agent_session(self: Arc<Self>, session_id: String) -> Result<(), CoreError> {
        // The session's own account, whatever the window shows (§7.7).
        let account = self.agents.session_account(&session_id).or_else(|| self.effective_account_id());
        crate::registry::scoped(account, async move {
            self.agents.approvals.reject_session(&session_id);
            self.agents.unregister(&session_id);
            if let Ok(db) = self.db() {
                let (uuid, now) = (session_id.clone(), mail_sync::now_millis());
                let _ = runtime::run(async move {
                    Ok::<_, CoreError>(db.write(move |tx| mail_store::agents::end_session(tx, &uuid, now)).await?)
                })
                .await;
            }
            let core = self.clone();
            runtime::run(async move { Ok(core.agent_runtime().manager.close(&SessionId(session_id)).await?) }).await
        })
        .await
    }
}

impl Core {
    /// [`Self::start_read_only_agent_session`] at an effort level: the
    /// core's own background tasks say how hard each is (spec §9.8).
    pub(crate) async fn start_read_only_session_for(
        self: Arc<Self>,
        provider: String,
        selection: Vec<String>,
        effort: Option<agent_api::Effort>,
    ) -> Result<String, CoreError> {
        let provider = provider_id(&provider)?;
        let id = self.agent_runtime().manager.new_session_id();
        let session =
            self.clone().start_session_with_id(provider, id, Some(selection), None, false, true, effort).await?;
        self.agents.with_session(&session, |s| s.read_only = true);
        Ok(session)
    }

    /// Kaluta's pick for `provider`'s quick tasks, worked out once a
    /// launch: Claude's `sonnet` alias; for Codex the first model its
    /// account lists from the small family. None where there is none, or
    /// the list could not be read (asked again next time).
    async fn quick_default(self: &Arc<Self>, provider: ProviderId) -> Option<String> {
        let known =
            self.agents.quick_defaults.lock().unwrap_or_else(|e| e.into_inner()).get(provider.as_str()).cloned();
        if let Some(known) = known {
            return known;
        }
        let pick = match provider {
            ProviderId::ClaudeCode => Some(CLAUDE_QUICK_MODEL.to_owned()),
            ProviderId::Codex => match self.agent_runtime().manager.models(provider).await {
                Ok(models) => codex_quick_pick(&models),
                Err(_) => return None,
            },
        };
        self.agents
            .quick_defaults
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .insert(provider.as_str().to_owned(), pick.clone());
        pick
    }

    /// The model a session of `provider` asks for: a quick task's (low
    /// effort, spec §9.8) is the one chosen for quick tasks, else Kaluta's
    /// pick; anything else, and a quick task with no pick, the agent's
    /// model from Settings (none: the CLI's own setting).
    async fn session_model(
        self: &Arc<Self>,
        provider: ProviderId,
        effort: Option<agent_api::Effort>,
    ) -> Option<String> {
        let main = self.agents.models.read().unwrap_or_else(|e| e.into_inner()).get(provider.as_str()).cloned();
        if effort != Some(agent_api::Effort::Low) {
            return main;
        }
        let chosen = self.agents.quick_models.read().unwrap_or_else(|e| e.into_inner()).get(provider.as_str()).cloned();
        match chosen {
            Some(m) if m == QUICK_SAME => main,
            Some(m) => Some(m),
            None => self.quick_default(provider).await.or(main),
        }
    }

    #[allow(clippy::too_many_arguments)]
    async fn start_session_with_id(
        self: Arc<Self>,
        provider: ProviderId,
        id: SessionId,
        selection: Option<Vec<String>>,
        resume: Option<String>,
        with_guide: bool,
        ephemeral: bool,
        effort: Option<agent_api::Effort>,
    ) -> Result<String, CoreError> {
        let db = self.db()?; // an account must be open: the tools read it
        // Sessions that may draft mail follow the account's writing guide
        // (spec §14.9); the core's own read-only work does not need it.
        let guide =
            if with_guide { self.render_guide(None).await.map(|g| g.text).unwrap_or_default() } else { String::new() };
        let account = self.effective_account_id();
        let socket_path = self.mcp_socket_path()?;
        let resources = self.agents.resources.read().unwrap_or_else(|e| e.into_inner()).clone();
        let rt = self.agent_runtime();
        let working_dir = PathBuf::from(&self.config.data_dir).join("agents").join(id.as_str());
        std::fs::create_dir_all(&working_dir).map_err(|e| CoreError::new(ErrorKind::Storage, e.to_string()))?;
        let scope = match selection {
            Some(ids) => Scope::Selection(ids.into_iter().map(ThreadId).collect::<BTreeSet<_>>()),
            None => Scope::Mailbox,
        };
        // Registered before the CLI starts, so its first tool call finds it.
        if let Some(account) = account {
            self.agents.bind_account(id.as_str(), account);
        }
        self.agents.register(id.as_str(), scope, Some(EventSink::new(id.clone(), rt.tx.clone())));
        self.agents.with_session(id.as_str(), |s| s.agent = Some(provider.as_str().to_owned()));
        let (uuid, name, now) = (id.0.clone(), provider.as_str().to_owned(), mail_sync::now_millis());
        runtime::run(async move {
            Ok::<_, CoreError>(db.write(move |tx| mail_store::agents::start_session(tx, &uuid, &name, now)).await?)
        })
        .await?;
        let env = self.agent_environment(provider);
        let model = self.session_model(provider, effort).await;
        let cfg = SessionConfig {
            session_id: id.clone(),
            mcp: McpEndpoint { shim_path: resources.shim_path, socket_path },
            system_prompt_file: self.system_prompt_for_session(&resources.system_prompt_path, &working_dir, &guide),
            working_dir,
            model,
            effort,
            max_turns: SessionConfig::DEFAULT_MAX_TURNS,
            max_budget_usd: None,
            resume,
            ephemeral,
            env,
        };
        let core = self.clone();
        let started = runtime::run(async move { Ok(core.agent_runtime().manager.start(provider, cfg).await?) }).await;
        if started.is_err() {
            self.agents.unregister(id.as_str());
        }
        started.map(|id| id.0)
    }

    /// Environment for the agent CLI: the optional API key fallback from
    /// the Keychain (spec §9.3).
    fn agent_environment(&self, provider: ProviderId) -> Vec<(String, String)> {
        if provider != ProviderId::ClaudeCode {
            return vec![];
        }
        match self.secrets.get(crate::secrets::keys::ANTHROPIC_API_KEY.to_owned()) {
            Ok(Some(key)) if !key.is_empty() => vec![("ANTHROPIC_API_KEY".to_owned(), key)],
            _ => vec![],
        }
    }
}

/// Set once per launch.
pub(crate) type FakeProviders = OnceLock<Vec<Arc<dyn AgentProvider>>>;

#[cfg(test)]
impl Core {
    /// Tests: scripted agents with these statuses.
    pub(crate) fn debug_use_agents_with(&self, claude: AgentStatus, codex: AgentStatus) {
        let agents: Vec<Arc<dyn AgentProvider>> = vec![
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::ClaudeCode, claude)),
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::Codex, codex)),
        ];
        let _ = self.agents.fake_providers.set(agents);
        let mut cloud = self.agents.cloud_locator.lock().unwrap_or_else(|e| e.into_inner());
        if cloud.is_none() {
            *cloud = Some(agent_api::process::Locator::only(vec![]));
        }
    }

    /// Tests: no agent installed, so nothing reaches a real one.
    pub(crate) fn debug_use_no_agents(&self) {
        let none: Vec<Arc<dyn AgentProvider>> = vec![
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::ClaudeCode, AgentStatus::NotInstalled)),
            Arc::new(agent_api::fake::FakeAgent::with_status(ProviderId::Codex, AgentStatus::NotInstalled)),
        ];
        let _ = self.agents.fake_providers.set(none);
        let mut cloud = self.agents.cloud_locator.lock().unwrap_or_else(|e| e.into_inner());
        if cloud.is_none() {
            *cloud = Some(agent_api::process::Locator::only(vec![]));
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_chosen_model_is_kept_per_agent() {
        let s = crate::guide::tests::demo("agent-model");
        let core = &s.1;
        core.set_agent_model("codex".into(), Some(" gpt-5.5 ".into())).unwrap();
        assert_eq!(core.agents.models.read().unwrap().get("codex").map(String::as_str), Some("gpt-5.5"));
        core.set_agent_model("codex".into(), Some(String::new())).unwrap();
        assert!(core.agents.models.read().unwrap().is_empty(), "empty: the CLI's own setting");
        assert!(core.set_agent_model("other".into(), None).is_err());
    }

    /// Quick tasks (low effort) ask for their own model; everything else
    /// keeps the agent's.
    #[test]
    fn quick_tasks_have_a_model_of_their_own() {
        use super::super::sessions::QUICK_SAME;
        use agent_api::Effort::{Low, Medium};
        use agent_api::ProviderId;
        let s = crate::guide::tests::demo("quick-model");
        let core = &s.1;
        let model = |effort| futures::executor::block_on(core.session_model(ProviderId::ClaudeCode, effort));
        assert_eq!(model(Some(Low)).as_deref(), Some("sonnet"), "Kaluta's pick");
        assert_eq!(model(Some(Medium)), None, "other work: the CLI's own setting");
        assert_eq!(model(None), None);
        core.set_agent_model("claude-code".into(), Some("opus".into())).unwrap();
        assert_eq!(model(Some(Medium)).as_deref(), Some("opus"));
        assert_eq!(model(Some(Low)).as_deref(), Some("sonnet"), "the pick does not follow the main model");
        core.set_agent_quick_model("claude-code".into(), Some(QUICK_SAME.into())).unwrap();
        assert_eq!(model(Some(Low)).as_deref(), Some("opus"), "the same as other work");
        core.set_agent_quick_model("claude-code".into(), Some(" fable ".into())).unwrap();
        assert_eq!(model(Some(Low)).as_deref(), Some("fable"));
        core.set_agent_quick_model("claude-code".into(), None).unwrap();
        assert_eq!(model(Some(Low)).as_deref(), Some("sonnet"));
        assert!(core.set_agent_quick_model("other".into(), None).is_err());
    }

    #[test]
    fn codexs_pick_is_the_first_small_model_its_account_lists() {
        let m = |id: &str| agent_api::AgentModel { id: id.into(), name: id.into(), is_default: false };
        let listed = [m("gpt-6.3-astra"), m("gpt-6.1-sol"), m("gpt-6-luna"), m("gpt-5.6-luna")];
        assert_eq!(super::super::sessions::codex_quick_pick(&listed).as_deref(), Some("gpt-6-luna"));
        assert_eq!(
            super::super::sessions::codex_quick_pick(&listed[..2]),
            None,
            "none listed: the model other work uses"
        );
    }
}
