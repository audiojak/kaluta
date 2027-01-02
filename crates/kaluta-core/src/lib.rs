//! The Rust core behind the Kaluta app. This is the only crate that knows
//! about UniFFI; everything Swift can see is exported from here.

use std::sync::{Arc, RwLock};

uniffi::setup_scaffolding!();

mod account;
mod agent_connect;
mod agent_mailbox;
mod agents;
mod agents_workflow;
mod analysis_compare;
mod analysis_glean;
mod analysis_match;
mod analysis_queue;
mod analysis_run;
mod analysis_settings;
mod archive;
mod attachments;
mod calendar;
mod campaign_followups;
mod campaign_queue;
mod campaign_replies;
mod campaign_start;
mod campaigns;
mod cleanup;
mod cloud_routines;
mod compose;
mod compositions;
mod contacts;
#[cfg(test)]
mod contacts_adversarial_tests;
mod contacts_dive;
mod contacts_gate;
mod contacts_learn;
mod contacts_prompt;
mod demo;
mod embeddings;
mod error;
mod events;
mod facts;
mod facts_io;
mod feedback;
pub mod ffi;
mod figures;
mod followups;
mod forward_rules;
mod granola;
mod guide;
mod guide_ai;
mod guide_change;
mod guide_learn;
mod guide_merge;
mod guide_render;
mod guide_run;
mod invites;
mod logging;
mod mail;
mod mutations;
mod outside;
mod prep;
mod prompt_mail;
mod queue;
mod reading;
mod registry;
mod reminders;
mod reply_answers;
mod routines;
mod rules_publish;
mod runtime;
mod scheduled;
pub mod secrets;
mod snippets;
mod sync;
mod task_match;
mod tasks;
mod tasks_ai;
mod triage;
mod triage_rules;
mod waiting;
mod watches;
mod workflow_jobs;
mod workflows;

pub use account::{BackfillStatus, ConnectedAccount, OAuthClientConfig, SignInStart};
pub use agent_connect::{AgentClient, AgentConnection};
pub use agent_mailbox::{
    AgentAdded, AgentDnsRecord, AgentDomain, AgentMailboxCreated, AgentMailboxPlan, AgentSendMode, AgentSendRule,
    AgentService, AgentVerification, ServiceAccountSummary,
};
pub use agents::{
    AgentActionInfo, AgentEventInfo, AgentProviderInfo, AgentSessionInfo, AgentStatusInfo, AgentTranscriptItem,
    PromptContextInfo, TextExtractor,
};
pub use archive::{ImportStatus, MailboxScan};
pub use attachments::AttachmentFileInfo;
pub use cleanup::{
    CleanupAction, CleanupDay, CleanupGroup, CleanupLoadEstimate, CleanupLoadStatus, CleanupMessage, CleanupProgress,
    CleanupResult, CleanupScope, CleanupUnsubscribeMethod, CleanupUnsubscribeResult, CleanupUnsubscribeTarget,
    CleanupView, InboxTidy, TidySuggestion,
};
pub use cloud_routines::RoutineHandoff;
pub use compose::{AccountComposer, DraftAttachmentInfo, DraftInfo, DraftStatus};
pub use contacts::{
    ContactAddress, ContactChange, ContactConversation, ContactEdit, ContactFactClass, ContactFactFields,
    ContactFactInfo, ContactFactKind, ContactFactSource, ContactFactStatus, ContactInfo, ContactLinks, ContactParty,
    ContactQuote, ContactSummary, ContactTagEdit, ContactTagInfo, ContactTagSet, ContactTask, ContactWait, SaidBy,
};
pub use contacts_dive::{ContactBatch, ContactBatchEstimate, ContactDive, ContactDiveEstimate};
pub use contacts_learn::ContactLearning;
pub use error::{CoreError, ErrorKind};
pub use events::{ChangeHint, CoreEvent, EventBus, EventListener, LogLevel, NewMailInfo, SyncState};
pub use followups::{FollowUpOption, MeetingFollowUp, MeetingPerson};
pub use granola::GranolaStatus;
pub use guide::{
    GuideCheck, GuideCheckKind, GuideEdit, GuideEntryFields, GuideKind, GuideScope, GuideSource, GuideStatus,
};
pub use invites::{CalendarInvite, InviteResponse, InviteState};
pub use mutations::OutboxStatus;
pub use outside::{OUTSIDE_SOCKET_FILE, QUEUED_MESSAGE, outside_socket};
pub use queue::{QueuedChange, QueuedChangeState};
pub use registry::{AccountKind, AccountSummary, OrphanedStore};
pub use routines::{RoutineInfo, RoutinePreviewRow, RoutineRunInfo};
pub use rules_publish::{
    CloudReportInfo, CloudReportMatch, RulesPreview, RulesPreviewAudience, RulesPreviewEntry, RulesPreviewFact,
    RulesPublication,
};
pub use secrets::SecretStore;
pub use task_match::TaskMatch;

/// Configuration the app passes when it creates the core.
#[derive(Debug, Clone, uniffi::Record)]
pub struct CoreConfig {
    /// Directory for databases and runtime files,
    /// e.g. `~/Library/Application Support/Kaluta`.
    pub data_dir: String,
    /// Directory for `core.log`, e.g. `~/Library/Logs/Kaluta`. `None`
    /// disables the file log (tests); warnings still reach Swift.
    pub log_dir: Option<String>,
}

/// The core. Swift holds exactly one for the app's lifetime.
#[derive(uniffi::Object)]
pub struct Core {
    config: CoreConfig,
    events: EventBus,
    secrets: Arc<dyn SecretStore>,
    open_accounts: RwLock<registry::OpenAccounts>,
    /// Serializes changes to `accounts/index.json`.
    index_lock: tokio::sync::Mutex<()>,
    /// Held while an account's store is opened, so two callers at launch
    /// do not both open (and migrate) the same store.
    store_open_lock: tokio::sync::Mutex<()>,
    /// The global facts store (ADR 0012), opened when first needed.
    global_facts: std::sync::OnceLock<mail_store::Db>,
    global_facts_lock: std::sync::Mutex<()>,
    /// How many times a store was opened (tests check it is once each).
    store_opens: std::sync::atomic::AtomicUsize,
    imports: archive::Imports,
    accounts: account::AccountState,
    agent_mail: agent_mailbox::AgentMailState,
    agents: agents::AgentHub,
    /// How long a send waits in the outbox so it can be undone (spec
    /// §14.6a); set from Settings, 0 = off.
    send_delay_ms: std::sync::atomic::AtomicU64,
    /// The headless MCP's core (`kaluta-mcp --mailbox` with the app
    /// closed, spec §10.1): stores open without migrating, read-only until
    /// a send writes; no secrets, no sync; sends are queued for the app.
    headless: bool,
    /// Publishing agent mailboxes to rules servers (spec §10.6).
    rules: rules_publish::RulesState,
    /// Offering times from the user's calendar (spec §14.9).
    calendar: calendar::CalendarState,
    granola: granola::GranolaState,
    /// This core, for work it starts on its own (the rules publisher).
    me: std::sync::Weak<Core>,
}

#[uniffi::export]
impl Core {
    #[uniffi::constructor]
    pub fn new(
        config: CoreConfig,
        secrets: Arc<dyn SecretStore>,
        listener: Arc<dyn EventListener>,
    ) -> Result<Arc<Self>, CoreError> {
        Self::build(config, secrets, listener, false)
    }

    /// Round-trip check used by the app at launch and by tests.
    pub fn ping(&self, message: String) -> String {
        format!("pong: {message}")
    }

    /// Async round-trip: proves exported futures run on the core runtime
    /// (the sleep needs tokio's timer) when awaited from Swift.
    pub async fn ping_async(&self, message: String) -> Result<String, CoreError> {
        runtime::run(async move {
            tokio::time::sleep(std::time::Duration::from_millis(1)).await;
            let thread = std::thread::current().name().unwrap_or_default().to_owned();
            Ok(format!("pong: {message} (on {thread})"))
        })
        .await
    }

    /// The core's version, for About and diagnostics.
    pub fn version(&self) -> String {
        env!("CARGO_PKG_VERSION").to_owned()
    }

    pub fn data_dir(&self) -> String {
        self.config.data_dir.clone()
    }

    /// Diagnostics hook: emit `ThreadsChanged` events as if a sync had
    /// inserted `thread_ids`, one event per id, to exercise coalescing.
    pub fn debug_emit_threads_changed(&self, mailbox_id: String, thread_ids: Vec<String>) {
        for id in thread_ids {
            self.account_events().emit(CoreEvent::ThreadsChanged {
                mailbox_id: mailbox_id.clone(),
                hint: ChangeHint { inserted: vec![id], ..ChangeHint::default() },
            });
        }
    }
}

impl Core {
    fn build(
        config: CoreConfig,
        secrets: Arc<dyn SecretStore>,
        listener: Arc<dyn EventListener>,
        headless: bool,
    ) -> Result<Arc<Self>, CoreError> {
        if config.data_dir.is_empty() {
            return Err(CoreError::new(ErrorKind::InvalidInput, "data_dir must not be empty"));
        }
        let events = EventBus::start(listener, runtime::runtime().handle());
        logging::init(config.log_dir.as_deref().map(std::path::Path::new), events.clone());
        tracing::info!(version = env!("CARGO_PKG_VERSION"), headless, "core started");
        Ok(Arc::new_cyclic(|me| Self {
            config,
            events,
            secrets,
            open_accounts: RwLock::new(registry::OpenAccounts::default()),
            index_lock: tokio::sync::Mutex::new(()),
            store_open_lock: tokio::sync::Mutex::new(()),
            global_facts: std::sync::OnceLock::new(),
            global_facts_lock: std::sync::Mutex::new(()),
            store_opens: Default::default(),
            imports: Default::default(),
            accounts: Default::default(),
            agent_mail: Default::default(),
            agents: Default::default(),
            send_delay_ms: Default::default(),
            headless,
            rules: Default::default(),
            calendar: Default::default(),
            granola: Default::default(),
            me: me.clone(),
        }))
    }

    /// The core of `kaluta-mcp --mailbox` while the app is closed (spec
    /// §10.1): the app's data directory, no secrets (the Keychain is the
    /// app's; spec §12), no events, no log file, no sync. Stores open
    /// without migrating and stay read-only until a send writes; a send is
    /// queued in the outbox for the app to send when it next opens.
    pub fn headless(data_dir: &str) -> Result<Arc<Self>, CoreError> {
        struct Silent;
        impl EventListener for Silent {
            fn on_event(&self, _account: Option<String>, _event: CoreEvent) {}
        }
        let config = CoreConfig { data_dir: data_dir.to_owned(), log_dir: None };
        Self::build(config, Arc::new(secrets::NoSecrets), Arc::new(Silent), true)
    }

    /// Whether this is the headless MCP's core.
    pub fn is_headless(&self) -> bool {
        self.headless
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn config() -> CoreConfig {
        CoreConfig { data_dir: "/tmp/kaluta-test".into(), log_dir: None }
    }

    struct NoopListener;
    impl EventListener for NoopListener {
        fn on_event(&self, _: Option<String>, _: CoreEvent) {}
    }

    fn core() -> Arc<Core> {
        Core::new(config(), Arc::new(secrets::MemorySecrets::default()), Arc::new(NoopListener)).unwrap()
    }

    #[test]
    fn ping_round_trips() {
        let core = core();
        assert_eq!(core.ping("hi".into()), "pong: hi");
    }

    /// Awaited from a plain thread with a non-tokio executor, as Swift does.
    #[test]
    fn async_exports_run_on_the_core_runtime_from_any_executor() {
        let core = core();
        let reply = std::thread::spawn(move || futures::executor::block_on(core.ping_async("hi".into())))
            .join()
            .unwrap()
            .unwrap();
        assert_eq!(reply, "pong: hi (on kaluta-core)");
    }

    #[test]
    fn empty_data_dir_is_rejected() {
        let err = Core::new(
            CoreConfig { data_dir: String::new(), log_dir: None },
            Arc::new(secrets::MemorySecrets::default()),
            Arc::new(NoopListener),
        )
        .err()
        .unwrap();
        assert_eq!(err.kind(), ErrorKind::InvalidInput);
    }
}
