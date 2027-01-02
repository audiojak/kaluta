//! Drafts, reply/forward and send, as Swift sees them (spec §14.5).

use mail_domain::{EmailAddress, MessageId};
use mail_store::drafts::{self, DraftAttachment, DraftRecord, DraftState};
use mail_store::read;

use crate::ffi::AddressInfo;
use crate::{Core, CoreError, ErrorKind, runtime};

/// The demo mailbox's own address.
const DEMO_ADDRESS: &str = mail_store::demo::ME;

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum DraftStatus {
    Editing,
    Sending,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DraftAttachmentInfo {
    pub path: String,
    pub filename: String,
    pub mime_type: String,
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DraftInfo {
    /// 0 until saved.
    pub id: i64,
    pub thread_id: Option<String>,
    pub in_reply_to_message_id: Option<String>,
    pub to: Vec<AddressInfo>,
    pub cc: Vec<AddressInfo>,
    pub bcc: Vec<AddressInfo>,
    pub subject: String,
    /// The editable body.
    pub body_html: String,
    /// For a new reply or forward: the quoted original, shown below the
    /// editor and appended on save. Empty for saved drafts.
    pub quoted_html: String,
    pub attachments: Vec<DraftAttachmentInfo>,
    pub status: DraftStatus,
    pub error: Option<String>,
    pub updated_at: i64,
}

impl From<DraftRecord> for DraftInfo {
    fn from(d: DraftRecord) -> Self {
        let addrs = |v: Vec<EmailAddress>| v.into_iter().map(Into::into).collect();
        Self {
            id: d.id,
            thread_id: d.thread_id,
            in_reply_to_message_id: d.in_reply_to,
            to: addrs(d.to),
            cc: addrs(d.cc),
            bcc: addrs(d.bcc),
            subject: d.subject,
            body_html: d.body_html,
            quoted_html: d.quoted_html,
            attachments: d
                .attachments
                .into_iter()
                .map(|a| DraftAttachmentInfo {
                    path: a.path,
                    filename: a.filename,
                    mime_type: a.mime_type,
                    size: a.size,
                })
                .collect(),
            status: match d.state {
                DraftState::Editing => DraftStatus::Editing,
                DraftState::Sending => DraftStatus::Sending,
                DraftState::Failed => DraftStatus::Failed,
            },
            error: d.last_error,
            updated_at: d.updated_at,
        }
    }
}

impl From<DraftInfo> for DraftRecord {
    fn from(d: DraftInfo) -> Self {
        let addrs = |v: Vec<AddressInfo>| v.into_iter().map(Into::into).collect();
        Self {
            // Owned by the store; saving never changes it.
            gmail_draft_id: None,
            id: d.id,
            thread_id: d.thread_id,
            in_reply_to: d.in_reply_to_message_id,
            to: addrs(d.to),
            cc: addrs(d.cc),
            bcc: addrs(d.bcc),
            subject: d.subject,
            body_html: d.body_html,
            quoted_html: d.quoted_html,
            attachments: d
                .attachments
                .into_iter()
                .map(|a| DraftAttachment { path: a.path, filename: a.filename, mime_type: a.mime_type, size: a.size })
                .collect(),
            updated_at: d.updated_at,
            state: DraftState::Editing,
            last_error: None,
        }
    }
}

impl Core {
    /// The open account's address: from Gmail's profile, or the demo's.
    async fn own_address(&self) -> Result<String, CoreError> {
        let db = self.db()?;
        let email = runtime::run(async move { Ok(db.read(|c| read::sync_state(c, "account_email")).await?) }).await?;
        Ok(email.unwrap_or_else(|| DEMO_ADDRESS.to_owned()))
    }
}

#[uniffi::export]
impl Core {
    /// The address mail is sent from, for the composer's From line.
    pub async fn account_address(&self) -> Result<String, CoreError> {
        self.own_address().await
    }

    /// Every address that is the user: the account's and the ones their
    /// sent mail came from (aliases), lowercased. Thread rows say "Me" for
    /// these rather than the user's own name.
    pub async fn own_addresses(&self) -> Result<Vec<String>, CoreError> {
        let account = self.own_address().await?.to_lowercase();
        let db = self.db()?;
        let mut sent = runtime::run(async move { Ok(db.read(read::sent_from_addresses).await?) }).await?;
        if !sent.contains(&account) {
            sent.insert(0, account);
        }
        Ok(sent)
    }

    pub async fn reply_draft(&self, message_id: String, reply_all: bool) -> Result<DraftInfo, CoreError> {
        self.refuse_if_archive()?;
        let me = self.own_addresses().await?;
        let db = self.db()?;
        let service = self.sync_service();
        runtime::run(async move {
            let id = MessageId(message_id);
            download_for_quote(service.as_deref(), &id).await;
            Ok(mail_sync::reply_draft(&db, &id, reply_all, &me).await?.into())
        })
        .await
    }

    /// A forward of `message_id`, with the original's attached files copied
    /// into the draft (spec §14.5): they show in the composer and can be
    /// removed there. A file that cannot be fetched is an error, never a
    /// forward that silently leaves it out.
    pub async fn forward_draft(&self, message_id: String) -> Result<DraftInfo, CoreError> {
        self.refuse_if_archive()?;
        let db = self.db()?;
        let service = self.sync_service();
        let cache = self.attachment_cache_dir()?;
        let drafts_dir = self.data_path().join("DraftAttachments");
        runtime::run(async move {
            let id = MessageId(message_id);
            download_for_quote(service.as_deref(), &id).await;
            let provider = service.as_ref().map(|s| s.engine().provider());
            Ok(mail_sync::forward_draft_with_attachments(&db, provider, &cache, &drafts_dir, &id).await?.into())
        })
        .await
    }

    /// Open a draft from the Drafts mailbox for editing (spec §14.5
    /// amendment 2026-09-28): `message_id` is the draft's message there.
    /// Downloads it in full if it came with headers only, then returns the
    /// local draft that edits it (made on first open, with its attachments;
    /// saving replaces the same draft on Gmail).
    pub async fn open_draft(&self, message_id: String) -> Result<DraftInfo, CoreError> {
        self.refuse_if_archive()?;
        let db = self.db()?;
        let service = self.sync_service();
        let cache = self.attachment_cache_dir()?;
        let drafts_dir = self.data_path().join("DraftAttachments");
        runtime::run(async move {
            let id = mail_domain::MessageId(message_id);
            let provider = service.as_ref().map(|s| s.engine().provider());
            if let Some(service) = &service {
                service.engine().ensure_bodies(vec![id.clone()]).await?;
            }
            let draft_id = mail_sync::draft_for_editing(&db, provider, &cache, &drafts_dir, &id).await?;
            let draft = db
                .read(move |c| drafts::get(c, draft_id))
                .await?
                .ok_or_else(|| CoreError::new(ErrorKind::NotFound, "that draft no longer exists"))?;
            Ok(draft.into())
        })
        .await
    }

    /// Save (autosave) a draft; returns its id.
    pub async fn save_draft(&self, draft: DraftInfo) -> Result<i64, CoreError> {
        self.refuse_if_archive()?;
        let db = self.db()?;
        runtime::run(async move {
            let record: DraftRecord = draft.into();
            let now = mail_sync::now_millis();
            Ok(db.write(move |tx| drafts::save(tx, &record, now)).await?)
        })
        .await
    }

    pub async fn get_draft(&self, id: i64) -> Result<Option<DraftInfo>, CoreError> {
        let db = self.db()?;
        runtime::run(async move { Ok(db.read(move |c| drafts::get(c, id)).await?.map(Into::into)) }).await
    }

    pub async fn list_drafts(&self) -> Result<Vec<DraftInfo>, CoreError> {
        let db = self.db()?;
        runtime::run(async move { Ok(db.read(drafts::list).await?.into_iter().map(Into::into).collect()) }).await
    }

    /// Discard a draft, and its server copy if it was mirrored.
    pub async fn delete_draft(&self, id: i64) -> Result<(), CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move { Ok(db.write(move |tx| drafts::discard(tx, id, now)).await?) }).await?;
        if let Some(service) = self.sync_service() {
            service.outbox_changed();
        }
        Ok(())
    }

    /// A composer closed: mirror its edits to the server now rather than
    /// at the next 30 s tick. Does nothing without a connected account.
    pub fn flush_drafts(&self) {
        if let Some(service) = self.sync_service() {
            service.flush_drafts();
        }
    }

    /// How long sends wait so they can be undone (Settings › General ›
    /// Undo send; 0 turns it off). Agents' approved sends wait too.
    pub fn set_send_delay(&self, seconds: u32) {
        self.send_delay_ms.store(u64::from(seconds.min(60)) * 1000, std::sync::atomic::Ordering::Relaxed);
    }

    /// Undo Send: take back a send still waiting out its delay. The draft
    /// returns to editing (the app reopens it). `false` if it has already
    /// gone, or went while this ran.
    pub async fn cancel_send(&self, draft_id: i64) -> Result<bool, CoreError> {
        let db = self.db()?;
        let events = self.account_events();
        let service = self.sync_service();
        runtime::run(async move {
            let now = mail_sync::now_millis();
            let changes = db.write(move |tx| mail_store::outbox::cancel_send(tx, draft_id, now)).await?;
            let Some(changes) = changes else { return Ok(false) };
            mail_sync::SyncObserver::threads_changed(&crate::sync::EventObserver { events, settled: None }, &changes);
            if let Some(service) = service {
                service.outbox_changed();
            }
            Ok(true)
        })
        .await
    }

    /// When the draft's send stops being held (Unix ms), if it is held:
    /// an agent's approved send can be taken back until then.
    pub async fn send_held_until(&self, draft_id: i64) -> Result<Option<i64>, CoreError> {
        let db = self.db()?;
        runtime::run(async move {
            let now = mail_sync::now_millis();
            Ok(db.read(move |c| mail_store::outbox::send_held_until(c, draft_id, now)).await?)
        })
        .await
    }

    /// [`Core::held_send_count`] without waiting on the runtime, for the
    /// app's quit handler (it must answer on the main thread at once). A
    /// pooled read; well under a millisecond.
    pub fn held_send_count_now(&self) -> u32 {
        let stores: Vec<mail_store::Db> =
            self.open_accounts.read().unwrap_or_else(|e| e.into_inner()).stores.values().cloned().collect();
        let now = mail_sync::now_millis();
        stores.iter().map(|db| db.read_blocking(move |c| mail_store::outbox::held_sends(c, now)).unwrap_or(0)).sum()
    }

    /// Sends quitting should wait for, answered at once (the quit handler
    /// cannot wait to ask): held, due, or on their way to Gmail.
    pub fn unsent_send_count_now(&self) -> u32 {
        let stores: Vec<mail_store::Db> =
            self.open_accounts.read().unwrap_or_else(|e| e.into_inner()).stores.values().cloned().collect();
        stores.iter().map(|db| db.read_blocking(mail_store::outbox::unsent_sends).unwrap_or(0)).sum()
    }

    /// Sends waiting out their Undo Send delay, in every account.
    pub async fn held_send_count(&self) -> u32 {
        let stores: Vec<mail_store::Db> =
            self.open_accounts.read().unwrap_or_else(|e| e.into_inner()).stores.values().cloned().collect();
        runtime::run(async move {
            let now = mail_sync::now_millis();
            let mut held = 0;
            for db in stores {
                held += db.read(move |c| mail_store::outbox::held_sends(c, now)).await.unwrap_or(0);
            }
            Ok::<_, CoreError>(held)
        })
        .await
        .unwrap_or(0)
    }

    /// The app is quitting: every held send goes now rather than waiting
    /// out its delay (spec §14.6a decision). Waits up to `timeout_ms` for
    /// them to reach Gmail; any not sent by then go at the next launch.
    /// Returns how many are still waiting.
    pub async fn send_held_now(&self, timeout_ms: u32) -> u32 {
        let stores: Vec<(String, mail_store::Db)> = self
            .open_accounts
            .read()
            .unwrap_or_else(|e| e.into_inner())
            .stores
            .iter()
            .map(|(id, db)| (id.clone(), db.clone()))
            .collect();
        let services: Vec<std::sync::Arc<crate::sync::SyncService>> =
            stores.iter().filter_map(|(id, _)| self.accounts_sync_service(id)).collect();
        runtime::run(async move {
            let now = mail_sync::now_millis();
            for (_, db) in &stores {
                db.write(move |tx| mail_store::outbox::release_held_sends(tx, now)).await.unwrap_or(0);
            }
            for service in &services {
                service.outbox_changed();
            }
            // Wait for every send not yet handed over, whether it was
            // released just now or its hold ran out a moment before.
            let deadline = std::time::Instant::now() + std::time::Duration::from_millis(u64::from(timeout_ms));
            loop {
                let mut waiting = 0;
                for (_, db) in &stores {
                    waiting += db.read(mail_store::outbox::unsent_sends).await.unwrap_or(0);
                }
                if waiting == 0 || std::time::Instant::now() >= deadline {
                    return Ok::<_, CoreError>(waiting);
                }
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
            }
        })
        .await
        .unwrap_or(0)
    }

    /// Send a saved draft. With Gmail connected it goes through the outbox
    /// (retried if offline), held for the Undo Send delay; the demo
    /// mailbox "sends" locally at once. Returns whether it is held, so can
    /// still be taken back with [`Core::cancel_send`].
    pub async fn send_draft(&self, id: i64) -> Result<bool, CoreError> {
        self.send_draft_holding(id, None).await
    }
}

impl Core {
    /// [`Core::send_draft`], held for `hold_ms` rather than the Undo Send
    /// delay when given: a forwarding rule's own forward has no one to
    /// undo it and is not held (spec §14.15).
    pub(crate) async fn send_draft_holding(&self, id: i64, hold_ms: Option<u64>) -> Result<bool, CoreError> {
        self.refuse_if_archive()?;
        let db = self.db()?;
        // An agent mailbox sends as the agent, within its service's limits
        // (spec §7.9).
        let agent = self.effective_account_id().and_then(|a| self.agent_name(&a));
        if agent.is_some() {
            let reader = db.clone();
            let recipients = runtime::run(async move {
                Ok(reader.read(move |c| mail_store::drafts::get(c, id)).await?.map_or_else(Vec::new, |d| {
                    d.to.iter().chain(&d.cc).chain(&d.bcc).map(|a| a.email.clone()).collect::<Vec<_>>()
                }))
            })
            .await?;
            self.check_agent_recipients(&recipients)?;
        }
        let from = EmailAddress::new(agent.as_deref(), &self.own_address().await?);
        let service = self.sync_service();
        let events = self.account_events();
        // The headless MCP queues for the app, which sends it when it next
        // opens (spec §10.1); there is no one to undo it meanwhile. An agent
        // mailbox always goes through its outbox, so its mail reaches the
        // service whenever its sync next runs, never only this Mac.
        let always_queue = self.headless || agent.is_some();
        let delay = hold_ms.unwrap_or_else(|| self.send_delay_ms.load(std::sync::atomic::Ordering::Relaxed));
        let hold = if self.headless { 0 } else { delay };
        let hold = hold as mail_domain::Millis;
        runtime::run(async move {
            let queue = service.is_some() || always_queue;
            let changes = mail_sync::send_draft(&db, id, from, queue, hold).await.map_err(|e| match e {
                mail_sync::SyncError::Store(mail_store::StoreError::Invalid(m)) => {
                    CoreError::new(ErrorKind::InvalidInput, m)
                }
                other => other.into(),
            })?;
            mail_sync::SyncObserver::threads_changed(&crate::sync::EventObserver { events, settled: None }, &changes);
            if let Some(service) = service {
                service.outbox_changed();
            }
            Ok(queue && hold > 0)
        })
        .await
    }
}

#[uniffi::export]
impl Core {
    /// Recipient suggestions for AppKit's token field, which asks
    /// synchronously on the main thread. A deliberate exception to "sync
    /// exports never block": it runs on a pooled read-only connection (no
    /// wait on the writer in WAL mode) and takes well under a millisecond.
    pub fn suggest_contacts_now(&self, text: String, limit: u32) -> Vec<AddressInfo> {
        let Ok(db) = self.db() else { return vec![] };
        db.read_blocking(|c| read::suggest_contacts(c, &text, limit))
            .map(|v| v.into_iter().map(Into::into).collect())
            .unwrap_or_default()
    }

    /// Recipient suggestions, most-written-to first.
    pub async fn suggest_contacts(&self, text: String, limit: u32) -> Result<Vec<AddressInfo>, CoreError> {
        let db = self.db()?;
        runtime::run(async move {
            Ok(db.read(move |c| read::suggest_contacts(c, &text, limit)).await?.into_iter().map(Into::into).collect())
        })
        .await
    }
}

/// Compose operations pinned to one account (spec §7.7): a composer window
/// keeps saving and sending as the account it was opened on, whichever
/// account the main window shows by then.
#[derive(uniffi::Object)]
pub struct AccountComposer {
    core: std::sync::Arc<Core>,
    account: String,
}

impl AccountComposer {
    async fn scoped<F: std::future::Future>(&self, fut: F) -> F::Output {
        crate::registry::scoped(Some(self.account.clone()), fut).await
    }
}

#[uniffi::export]
impl AccountComposer {
    pub fn account_id(&self) -> String {
        self.account.clone()
    }

    pub async fn account_address(&self) -> Result<String, CoreError> {
        self.scoped(self.core.account_address()).await
    }

    pub async fn own_addresses(&self) -> Result<Vec<String>, CoreError> {
        self.scoped(self.core.own_addresses()).await
    }

    pub async fn reply_draft(&self, message_id: String, reply_all: bool) -> Result<DraftInfo, CoreError> {
        self.scoped(self.core.reply_draft(message_id, reply_all)).await
    }

    pub async fn forward_draft(&self, message_id: String) -> Result<DraftInfo, CoreError> {
        self.scoped(self.core.forward_draft(message_id)).await
    }

    pub async fn save_draft(&self, draft: DraftInfo) -> Result<i64, CoreError> {
        self.scoped(self.core.save_draft(draft)).await
    }

    pub async fn open_draft(&self, message_id: String) -> Result<DraftInfo, CoreError> {
        self.scoped(self.core.open_draft(message_id)).await
    }

    pub async fn get_draft(&self, id: i64) -> Result<Option<DraftInfo>, CoreError> {
        self.scoped(self.core.get_draft(id)).await
    }

    pub async fn delete_draft(&self, id: i64) -> Result<(), CoreError> {
        self.scoped(self.core.delete_draft(id)).await
    }

    pub async fn send_draft(&self, id: i64) -> Result<bool, CoreError> {
        self.scoped(self.core.send_draft(id)).await
    }

    pub async fn cancel_send(&self, draft_id: i64) -> Result<bool, CoreError> {
        self.scoped(self.core.cancel_send(draft_id)).await
    }

    pub async fn schedule_send(&self, draft_id: i64, send_at: Option<i64>) -> Result<Option<i64>, CoreError> {
        self.scoped(self.core.schedule_send(draft_id, send_at)).await
    }

    pub async fn scheduled_send(&self, draft_id: i64) -> Result<Option<i64>, CoreError> {
        self.scoped(self.core.scheduled_send(draft_id)).await
    }

    pub async fn send_held_until(&self, draft_id: i64) -> Result<Option<i64>, CoreError> {
        self.scoped(self.core.send_held_until(draft_id)).await
    }

    pub fn flush_drafts(&self) {
        crate::registry::SCOPED_ACCOUNT.sync_scope(self.account.clone(), || self.core.flush_drafts());
    }

    pub fn suggest_contacts_now(&self, text: String, limit: u32) -> Vec<AddressInfo> {
        crate::registry::SCOPED_ACCOUNT.sync_scope(self.account.clone(), || self.core.suggest_contacts_now(text, limit))
    }
}

#[uniffi::export]
impl Core {
    /// Compose operations for `account_id` (see `AccountComposer`).
    pub fn composer_for(self: std::sync::Arc<Self>, account_id: String) -> std::sync::Arc<AccountComposer> {
        std::sync::Arc::new(AccountComposer { core: self, account: account_id })
    }
}

/// A message stored with headers only has no text to quote and no
/// attachments to forward: download it first. Best effort: offline, the
/// reply opens with what is stored.
pub(crate) async fn download_for_quote(service: Option<&crate::sync::SyncService>, id: &MessageId) {
    if let Some(service) = service
        && let Err(e) = service.engine().ensure_bodies(vec![id.clone()]).await
    {
        tracing::warn!(error = %e, "could not download the message to quote; replying with what is stored");
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use futures::executor::block_on;

    use crate::{Core, CoreConfig, CoreEvent, EventListener};

    struct Noop;
    impl EventListener for Noop {
        fn on_event(&self, _: Option<String>, _: CoreEvent) {}
    }

    #[test]
    fn demo_reply_save_send_and_suggestions() {
        let dir = std::env::temp_dir().join(format!("kaluta-core-compose-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Noop),
        )
        .unwrap();
        block_on(core.clone().open_account("demo".into())).unwrap();
        block_on(core.debug_seed_demo_mailbox(60)).unwrap();
        assert_eq!(block_on(core.account_address()).unwrap(), "me@example.com");

        let thread = block_on(core.list_threads("INBOX".into(), None, 1)).unwrap().rows.remove(0);
        let detail = block_on(core.get_thread(thread.id.clone())).unwrap().unwrap();
        let last = detail.messages.last().unwrap().id.clone();
        let mut draft = block_on(core.reply_draft(last, false)).unwrap();
        assert!(draft.subject.starts_with("Re: "));
        assert!(!draft.to.is_empty());
        draft.body_html = "<p>Sounds good.</p>".into();
        let id = block_on(core.save_draft(draft)).unwrap();
        assert_eq!(block_on(core.list_drafts()).unwrap().len(), 1);

        let sent_before = block_on(core.list_threads("SENT".into(), None, 500)).unwrap().rows.len();
        block_on(core.send_draft(id)).unwrap();
        assert!(block_on(core.get_draft(id)).unwrap().is_none());
        let sent = block_on(core.list_threads("SENT".into(), None, 500)).unwrap().rows;
        assert!(sent.iter().any(|t| t.id == thread.id), "the reply joined its thread in Sent");
        assert!(sent.len() >= sent_before);

        let suggestions = block_on(core.suggest_contacts("rive".into(), 5)).unwrap();
        assert!(
            suggestions
                .iter()
                .all(|a| a.email.contains("rive") || a.name.as_deref().unwrap_or("").to_lowercase().contains("rive"))
        );
        assert!(block_on(core.suggest_contacts("".into(), 5)).unwrap().is_empty());
    }

    fn wait_until(mut done: impl FnMut() -> bool) -> bool {
        for _ in 0..250 {
            if done() {
                return true;
            }
            std::thread::sleep(std::time::Duration::from_millis(20));
        }
        false
    }

    #[test]
    fn closing_a_composer_mirrors_the_draft_and_discarding_removes_it() {
        let dir = std::env::temp_dir().join(format!("kaluta-core-mirror-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Noop),
        )
        .unwrap();
        block_on(core.clone().open_account("acct".into())).unwrap();
        let fake = Arc::new(provider_api::fake::FakeProvider::new("me@example.com", 1_790_000_000_000, 50));
        core.start_sync_with(fake.clone()).unwrap();
        assert!(wait_until(|| block_on(core.account_address()).is_ok_and(|a| a == "me@example.com")));

        let draft = super::DraftInfo {
            id: 0,
            thread_id: None,
            in_reply_to_message_id: None,
            to: vec![],
            cc: vec![],
            bcc: vec![],
            subject: "Plans".into(),
            body_html: "<p>Draft</p>".into(),
            quoted_html: String::new(),
            attachments: vec![],
            status: super::DraftStatus::Editing,
            error: None,
            updated_at: 0,
        };
        let id = block_on(core.save_draft(draft)).unwrap();
        core.flush_drafts();
        assert!(wait_until(|| fake.drafts().len() == 1), "mirrored without waiting for the 30 s tick");
        assert!(wait_until(|| block_on(core.get_draft(id)).unwrap().is_some()));
        block_on(core.delete_draft(id)).unwrap();
        assert!(wait_until(|| fake.drafts().is_empty()), "server copy deleted");
        core.stop_sync();
    }

    fn draft_to(subject: &str) -> super::DraftInfo {
        super::DraftInfo {
            id: 0,
            thread_id: None,
            in_reply_to_message_id: None,
            to: vec![crate::ffi::AddressInfo { name: None, email: "sam@example.com".into() }],
            cc: vec![],
            bcc: vec![],
            subject: subject.into(),
            body_html: "<p>Hello</p>".into(),
            quoted_html: String::new(),
            attachments: vec![],
            status: super::DraftStatus::Editing,
            error: None,
            updated_at: 0,
        }
    }

    #[test]
    fn a_held_send_can_be_taken_back_and_quitting_sends_it_at_once() {
        use mail_domain::MessageId;
        let dir = std::env::temp_dir().join(format!("kaluta-core-undosend-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Noop),
        )
        .unwrap();
        block_on(core.clone().open_account("acct".into())).unwrap();
        let fake = Arc::new(provider_api::fake::FakeProvider::new("me@example.com", 1_790_000_000_000, 50));
        core.start_sync_with(fake.clone()).unwrap();
        assert!(wait_until(|| block_on(core.account_address()).is_ok_and(|a| a == "me@example.com")));
        core.set_send_delay(30);

        // Sent, held, then taken back: nothing reaches Gmail, the draft is
        // editable again and the Sent copy is gone.
        let id = block_on(core.save_draft(draft_to("Held"))).unwrap();
        let before = mail_sync::now_millis();
        assert!(block_on(core.send_draft(id)).unwrap(), "held");
        let until = block_on(core.send_held_until(id)).unwrap().expect("held until");
        assert!((before + 29_000..=mail_sync::now_millis() + 30_000).contains(&until), "about 30 s from now");
        assert_eq!(block_on(core.send_held_until(id + 1)).unwrap(), None, "another draft is not held");
        assert_eq!(block_on(core.held_send_count()), 1);
        assert_eq!(core.held_send_count_now(), 1);
        assert!(block_on(core.list_threads("SENT".into(), None, 10)).unwrap().rows.iter().any(|t| t.subject == "Held"));
        std::thread::sleep(std::time::Duration::from_millis(200));
        assert!(fake.message(&MessageId::new("sent1")).is_none(), "held, not sent");
        assert!(block_on(core.cancel_send(id)).unwrap());
        let back = block_on(core.get_draft(id)).unwrap().expect("the draft is back");
        assert_eq!(back.status, super::DraftStatus::Editing);
        assert!(
            !block_on(core.list_threads("SENT".into(), None, 10)).unwrap().rows.iter().any(|t| t.subject == "Held")
        );
        assert!(!block_on(core.cancel_send(id)).unwrap(), "nothing left to take back");
        assert_eq!(block_on(core.send_held_until(id)).unwrap(), None);

        // A send already tried (it timed out after Gmail may have taken
        // it) cannot be taken back: that could mean sending it twice.
        block_on(core.send_draft(id)).unwrap();
        let db = core.db().unwrap();
        db.write_blocking(|tx| Ok(tx.execute("UPDATE outbox SET attempts = 1 WHERE kind = 'send'", [])?)).unwrap();
        assert!(!block_on(core.cancel_send(id)).unwrap(), "already attempted");
        db.write_blocking(|tx| Ok(tx.execute("UPDATE outbox SET attempts = 0 WHERE kind = 'send'", [])?)).unwrap();
        assert_eq!(core.unsent_send_count_now(), 1);

        // Then the app quits: it goes at once.
        assert_eq!(block_on(core.send_held_now(5_000)), 0, "delivered before quitting");
        assert!(fake.message(&MessageId::new("sent1")).is_some());
        assert_eq!(core.unsent_send_count_now(), 0);
        assert!(!block_on(core.cancel_send(id)).unwrap(), "too late to take back");

        // No delay: straight out.
        core.set_send_delay(0);
        let id = block_on(core.save_draft(draft_to("Now"))).unwrap();
        assert!(!block_on(core.send_draft(id)).unwrap(), "not held");
        assert_eq!(block_on(core.held_send_count()), 0);
        assert!(wait_until(|| fake.message(&MessageId::new("sent2")).is_some()));
        core.stop_sync();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_draft_written_elsewhere_opens_for_editing_with_its_attachment_and_saves_in_place() {
        use mail_domain::{EmailAddress, LabelId, MessageId, ThreadId};
        use provider_api::{FetchedAttachment, FetchedBody, FetchedMessage};
        let dir = std::env::temp_dir().join(format!("kaluta-core-opendraft-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Noop),
        )
        .unwrap();
        block_on(core.clone().open_account("acct".into())).unwrap();
        let fake = Arc::new(provider_api::fake::FakeProvider::new("me@example.com", 1_790_000_000_000, 50));
        fake.seed_draft(
            "r-web1",
            FetchedMessage {
                id: MessageId::new("webdraft1"),
                thread_id: ThreadId::new("twebdraft"),
                label_ids: vec![LabelId::new("DRAFT")],
                internal_date: 1_760_000_000_000, // long before the sync window
                from: Some(EmailAddress::new(None, "me@example.com")),
                to: vec![EmailAddress::new(Some("Sam"), "sam@example.com")],
                subject: "Budget".into(),
                body: Some(FetchedBody {
                    text: None,
                    html: Some("<p>Numbers attached.</p>".into()),
                    attachments: vec![FetchedAttachment {
                        attachment_id: Some("att1".into()),
                        filename: "budget.pdf".into(),
                        mime_type: "application/pdf".into(),
                        size: 25,
                        ..Default::default()
                    }],
                }),
                ..Default::default()
            },
        );
        core.start_sync_with(fake.clone()).unwrap();
        let drafts = || block_on(core.list_threads("DRAFT".into(), None, 10)).unwrap().rows;
        assert!(wait_until(|| drafts().len() == 1), "the draft synced though it is outside the window");
        assert!(drafts()[0].has_attachments, "the list shows its attachment");

        let draft = block_on(core.open_draft("webdraft1".into())).unwrap();
        assert!(draft.id > 0);
        assert_eq!(draft.subject, "Budget");
        assert_eq!(draft.to.iter().map(|a| a.email.as_str()).collect::<Vec<_>>(), ["sam@example.com"]);
        assert!(draft.body_html.contains("Numbers attached."));
        assert_eq!(draft.attachments.len(), 1);
        assert_eq!(std::fs::read(&draft.attachments[0].path).unwrap(), b"fake bytes of budget.pdf");
        assert_eq!(block_on(core.open_draft("webdraft1".into())).unwrap().id, draft.id, "opened again: the same draft");
        core.flush_drafts();
        std::thread::sleep(std::time::Duration::from_millis(200));
        assert!(fake.drafts()["r-web1"].0.is_empty(), "opening alone uploads nothing");

        // Saving mirrors to the same server draft, not a second one.
        let mut edited = draft.clone();
        edited.subject = "Budget v2".into();
        block_on(core.save_draft(edited)).unwrap();
        core.flush_drafts();
        assert!(wait_until(|| fake
            .drafts()
            .get("r-web1")
            .is_some_and(|(raw, _)| { String::from_utf8_lossy(raw).contains("Budget v2") })));
        assert_eq!(fake.drafts().len(), 1, "replaced in place");
        core.stop_sync();
        let _ = std::fs::remove_dir_all(&dir);
    }
}
