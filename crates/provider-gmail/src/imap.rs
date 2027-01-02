//! Gmail over IMAP (docs/plans/imap-first-sync.md): listing, headers and
//! bodies; history, writes and drafts ids stay on the REST API, whose ids
//! are the source of truth.
//!
//! How it maps onto the API: Gmail's `X-GM-MSGID` and `X-GM-THRID` are the
//! API's message and thread ids (decimal here, hex there). One cheap
//! `UID FETCH 1:* (UID X-GM-MSGID RFC822.SIZE)` over
//! `[Gmail]/All Mail`, then Drafts, Spam and Trash (found by their
//! special-use attributes; All Mail has no spam or trash), maps ids to
//! folder and UID; bodies then come in batched `UID FETCH … BODY.PEEK[]`.
//! Messages over the size cap go to REST (which never downloads attachment
//! bytes); refused logins and a spent budget are errors the sync engine
//! falls back on.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::pin::Pin;
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{Arc, RwLock};
use std::task::{Context, Poll};

use async_imap::imap_proto::{AttributeValue, MessageSection, NameAttribute, Response, SectionPath, Status};
use async_trait::async_trait;
use mail_domain::{LabelId, MessageId, Millis, ThreadId, system_labels};
use provider_api::{
    BackfillSource, FetchedAttachment, FetchedBody, FetchedMessage, MailProvider, Priority, ProviderError,
    ProviderResult, TokenSource,
};
use tokio::io::{AsyncRead, AsyncWrite, ReadBuf};
use tokio::net::TcpStream;
use tokio::sync::Mutex;

pub const GMAIL_IMAP_HOST: &str = "imap.gmail.com";
const SNIPPET_CHARS: usize = 160;
/// Bytes of the message text fetched with headers, for a list snippet
/// without the body (spec §7.4 tiered download, 4).
const SNIPPET_TEXT_BYTES: usize = 2048;

/// Where to connect: Gmail over TLS, or a plain local socket (tests).
#[derive(Debug, Clone)]
pub enum ImapEndpoint {
    Tls { host: String, port: u16 },
    Plain(SocketAddr),
}

#[derive(Debug, Clone)]
pub struct ImapConfig {
    /// The account's address, for XOAUTH2.
    pub email: String,
    pub endpoint: ImapEndpoint,
    /// Messages larger than this go through REST.
    pub max_message_bytes: u64,
    /// Bytes per day over IMAP before yielding to REST (Gmail allows about
    /// 2,500 MB; this keeps headroom for the user's other clients).
    pub daily_budget_bytes: u64,
    /// UIDs per body fetch.
    pub batch: usize,
    /// How long a refused login keeps IMAP off before it is tried again.
    pub refusal_lasts: std::time::Duration,
}

impl ImapConfig {
    pub fn gmail(email: &str) -> Self {
        Self {
            email: email.to_owned(),
            endpoint: ImapEndpoint::Tls { host: GMAIL_IMAP_HOST.into(), port: 993 },
            max_message_bytes: 2 * 1024 * 1024,
            daily_budget_bytes: 2_000 * 1024 * 1024,
            batch: 200,
            refusal_lasts: std::time::Duration::from_secs(60 * 60),
        }
    }
}

/// Maps Gmail label names (as IMAP shows them) to API label ids; the core
/// keeps it in step with the stored label list.
pub type LabelNames = Arc<RwLock<HashMap<String, LabelId>>>;

/// The folders synced. All Mail holds everything but spam and trash;
/// Drafts is read too, in case a draft is missing from All Mail.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Folder {
    AllMail,
    Drafts,
    Spam,
    Trash,
}

impl Folder {
    const ALL: [Folder; 4] = [Folder::AllMail, Folder::Drafts, Folder::Spam, Folder::Trash];

    /// The English name, used when the server lists no special-use folders.
    fn default_name(self) -> &'static str {
        match self {
            Folder::AllMail => "[Gmail]/All Mail",
            Folder::Drafts => "[Gmail]/Drafts",
            Folder::Spam => "[Gmail]/Spam",
            Folder::Trash => "[Gmail]/Trash",
        }
    }

    fn special_use(attr: &NameAttribute<'_>) -> Option<Folder> {
        match attr {
            NameAttribute::All => Some(Folder::AllMail),
            NameAttribute::Drafts => Some(Folder::Drafts),
            NameAttribute::Junk => Some(Folder::Spam),
            NameAttribute::Trash => Some(Folder::Trash),
            _ => None,
        }
    }

    /// The label a message has for being in this folder; `X-GM-LABELS`
    /// omits it.
    fn label(self) -> Option<&'static str> {
        match self {
            Folder::AllMail => None,
            Folder::Drafts => Some(system_labels::DRAFT),
            Folder::Spam => Some(system_labels::SPAM),
            Folder::Trash => Some(system_labels::TRASH),
        }
    }

    /// A search's folder from its `in:` term, and the query without it.
    fn for_query(query: &str) -> (Folder, String) {
        let mut folder = Folder::AllMail;
        let rest: Vec<&str> = query
            .split_whitespace()
            .filter(|term| {
                let found = match term.to_ascii_lowercase().as_str() {
                    "in:spam" | "label:spam" => Some(Folder::Spam),
                    "in:trash" | "label:trash" => Some(Folder::Trash),
                    "in:drafts" | "in:draft" | "label:draft" | "is:draft" => Some(Folder::Drafts),
                    _ => None,
                };
                if let Some(f) = found {
                    folder = f;
                }
                found.is_none()
            })
            .collect();
        (folder, rest.join(" "))
    }
}

#[derive(Clone, Copy)]
struct Located {
    folder: Folder,
    uid: u32,
    size: u32,
}

#[derive(Default)]
struct State {
    session: Option<Session>,
    /// The folder the session has open.
    selected: Option<Folder>,
    /// Folder names as the server lists them.
    names: HashMap<Folder, String>,
    /// X-GM-MSGID → where it is.
    map: HashMap<u64, Located>,
    /// All Mail's next UID, from when it was last opened: new mail sits
    /// just below it.
    uid_next: Option<u32>,
}

/// How far back from the end of All Mail new mail is looked for before
/// the whole mailbox's ids are read.
const RECENT_UIDS: u32 = 5_000;
/// A search with more results than this not in the map reads the whole
/// map instead of asking for them.
const LIST_RESOLVE_MAX: usize = 10_000;
/// UIDs named in one command.
const UID_SET: usize = 500;

/// What an id-map row says.
fn located(attrs: &[AttributeValue<'_>], folder: Folder) -> Option<(u64, Located)> {
    let (mut uid, mut msgid, mut size) = (None, None, 0);
    for a in attrs {
        match a {
            AttributeValue::Uid(u) => uid = Some(*u),
            AttributeValue::GmailMsgId(m) => msgid = Some(*m),
            AttributeValue::Rfc822Size(s) => size = *s,
            _ => {}
        }
    }
    Some((msgid?, Located { folder, uid: uid?, size }))
}

impl State {
    /// Take the session, connecting (and finding the folders) if needed.
    async fn session(&mut self, source: &ImapBackfill) -> ProviderResult<Session> {
        if let Some(s) = self.session.take() {
            return Ok(s);
        }
        let mut session = source.connect().await?;
        self.selected = None;
        self.names = folder_names(&mut session).await;
        Ok(session)
    }

    /// Open `folder` read-only unless it is open already. `Ok(false)` when
    /// the account has no such folder.
    async fn open(&mut self, session: &mut Session, folder: Folder) -> ProviderResult<bool> {
        if self.selected == Some(folder) {
            return Ok(true);
        }
        let name = self.names.get(&folder).cloned().unwrap_or_else(|| folder.default_name().to_owned());
        match tokio::time::timeout(IO_TIMEOUT, session.examine(&name)).await {
            Ok(Ok(mailbox)) => {
                self.selected = Some(folder);
                if folder == Folder::AllMail {
                    self.uid_next = mailbox.uid_next;
                }
                Ok(true)
            }
            Ok(Err(async_imap::error::Error::No(_))) if folder != Folder::AllMail => {
                self.selected = None;
                Ok(false)
            }
            Ok(Err(e)) => Err(imap(e)),
            Err(_) => Err(ProviderError::Network("IMAP EXAMINE timed out".into())),
        }
    }

    /// Refresh the id map from every folder: All Mail first, so a message
    /// in both keeps its All Mail place and its full labels.
    async fn load_map(&mut self, session: &mut Session) -> ProviderResult<()> {
        let mut map = HashMap::new();
        for folder in Folder::ALL {
            if !self.open(session, folder).await? {
                continue;
            }
            for_each_fetch(session, "UID FETCH 1:* (UID X-GM-MSGID RFC822.SIZE)", |attrs| {
                if let Some((msgid, at)) = located(attrs, folder) {
                    map.entry(msgid).or_insert(at);
                }
            })
            .await
            .map_err(|e| ProviderError::Network(format!("IMAP id map: {e}")))?;
        }
        tracing::debug!(messages = map.len(), "IMAP id map loaded");
        self.map = map;
        Ok(())
    }

    /// Look for `wanted` where new mail is: the end of All Mail, and the
    /// small folders whole. Reading every id in a large mailbox takes
    /// minutes, and a round for new mail must not wait for it. `false`
    /// when one of them may still be further back in All Mail (it is
    /// older than everything looked at), so the whole map is needed.
    async fn load_recent(&mut self, session: &mut Session, wanted: &[u64]) -> ProviderResult<bool> {
        if !self.open(session, Folder::AllMail).await? {
            return Ok(false);
        }
        let Some(next) = self.uid_next else { return Ok(false) };
        let from = next.saturating_sub(RECENT_UIDS).max(1);
        let mut found: Vec<(u64, Located)> = Vec::new();
        for_each_fetch(session, &format!("UID FETCH {from}:* (UID X-GM-MSGID RFC822.SIZE)"), |attrs| {
            found.extend(located(attrs, Folder::AllMail));
        })
        .await
        .map_err(|e| ProviderError::Network(format!("IMAP recent ids: {e}")))?;
        // Everything in All Mail was looked at, or everything from this id on.
        let oldest = if from == 1 { 0 } else { found.iter().map(|(m, _)| *m).min().unwrap_or(u64::MAX) };
        self.map.extend(found);
        for folder in [Folder::Drafts, Folder::Spam, Folder::Trash] {
            if !self.open(session, folder).await? {
                continue;
            }
            let mut found: Vec<(u64, Located)> = Vec::new();
            for_each_fetch(session, "UID FETCH 1:* (UID X-GM-MSGID RFC822.SIZE)", |attrs| {
                found.extend(located(attrs, folder));
            })
            .await
            .map_err(|e| ProviderError::Network(format!("IMAP recent ids: {e}")))?;
            for (msgid, at) in found {
                self.map.entry(msgid).or_insert(at);
            }
        }
        Ok(wanted.iter().all(|m| self.map.contains_key(m) || *m >= oldest))
    }

    /// The ids of these UIDs in the open folder (a search's results),
    /// without reading the rest of the mailbox.
    async fn load_uids(&mut self, session: &mut Session, folder: Folder, uids: &[u32]) -> ProviderResult<()> {
        for chunk in uids.chunks(UID_SET) {
            let set = chunk.iter().map(u32::to_string).collect::<Vec<_>>().join(",");
            let mut found: Vec<(u64, Located)> = Vec::new();
            for_each_fetch(session, &format!("UID FETCH {set} (UID X-GM-MSGID RFC822.SIZE)"), |attrs| {
                found.extend(located(attrs, folder));
            })
            .await
            .map_err(|e| ProviderError::Network(format!("IMAP ids: {e}")))?;
            for (msgid, at) in found {
                self.map.entry(msgid).or_insert(at);
            }
        }
        Ok(())
    }
}

/// Group located messages by folder, keeping their order within each.
fn by_folder(wanted: &[(u64, Located)]) -> Vec<(Folder, Vec<u32>)> {
    Folder::ALL
        .iter()
        .map(|f| (*f, wanted.iter().filter(|(_, l)| l.folder == *f).map(|(_, l)| l.uid).collect::<Vec<_>>()))
        .filter(|(_, uids)| !uids.is_empty())
        .collect()
}

/// The special-use folders the server lists; empty when LIST fails or
/// shows none (the default names are used then).
async fn folder_names(session: &mut Session) -> HashMap<Folder, String> {
    use futures::TryStreamExt;
    let mut names = HashMap::new();
    let listed: Vec<async_imap::types::Name> =
        match tokio::time::timeout(IO_TIMEOUT, async { session.list(Some(""), Some("*")).await?.try_collect().await })
            .await
        {
            Ok(Ok(listed)) => listed,
            Ok(Err(e)) => {
                tracing::debug!(error = %e, "IMAP LIST failed; using the default folder names");
                return names;
            }
            Err(_) => return names,
        };
    for name in &listed {
        if let Some(folder) = name.attributes().iter().find_map(Folder::special_use) {
            names.insert(folder, name.name().to_owned());
        }
    }
    names
}

/// Longest wait for a connection, a login, or any single response line.
/// A half-open connection after sleep must not stall backfill forever.
const IO_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(60);

type Session = async_imap::Session<ImapStream>;

pub struct ImapBackfill {
    config: ImapConfig,
    tokens: Arc<dyn TokenSource>,
    rest: Arc<dyn MailProvider>,
    labels: LabelNames,
    state: Mutex<State>,
    /// What the server said it supports at the last login (diagnostics).
    capabilities: std::sync::RwLock<Vec<String>>,
    /// A connection of its own for IDLE, so waiting for mail never holds
    /// up fetching.
    idle: Mutex<Option<Session>>,
    /// When Google refused the login (IMAP disabled, or the token lacks
    /// the scope), in Unix milliseconds; 0 when it has not. REST only until
    /// `refusal_lasts` has passed, then IMAP is tried again.
    refused_at: AtomicI64,
    /// Day number (UTC) and bytes fetched on it; atomics so status never
    /// waits on a fetch in progress.
    day: std::sync::atomic::AtomicI64,
    bytes_today: std::sync::atomic::AtomicU64,
}

impl ImapBackfill {
    pub fn new(
        config: ImapConfig,
        tokens: Arc<dyn TokenSource>,
        rest: Arc<dyn MailProvider>,
        labels: LabelNames,
    ) -> Self {
        Self {
            config,
            tokens,
            rest,
            labels,
            state: Mutex::new(State::default()),
            idle: Mutex::new(None),
            capabilities: Default::default(),
            refused_at: AtomicI64::new(0),
            day: Default::default(),
            bytes_today: Default::default(),
        }
    }

    /// Whether IMAP was refused and everything now goes through REST.
    pub fn is_refused(&self) -> bool {
        let at = self.refused_at.load(Ordering::Relaxed);
        at != 0 && now_millis().saturating_sub(at) < self.config.refusal_lasts.as_millis() as i64
    }

    /// The server's capabilities at the last login; empty before one.
    pub fn capabilities(&self) -> Vec<String> {
        self.capabilities.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    /// Bytes per day over IMAP before yielding to the API.
    pub fn daily_budget_bytes(&self) -> u64 {
        self.config.daily_budget_bytes
    }

    /// Bytes fetched over IMAP today (diagnostics).
    pub async fn bytes_today(&self) -> u64 {
        if self.day.load(Ordering::Relaxed) != mail_domain_today() {
            return 0;
        }
        self.bytes_today.load(Ordering::Relaxed)
    }

    fn count_bytes(&self, bytes: u64) {
        let today = mail_domain_today();
        if self.day.swap(today, Ordering::Relaxed) != today {
            self.bytes_today.store(0, Ordering::Relaxed);
        }
        self.bytes_today.fetch_add(bytes, Ordering::Relaxed);
    }

    async fn connect(&self) -> ProviderResult<Session> {
        match tokio::time::timeout(IO_TIMEOUT, self.connect_inner()).await {
            Ok(result) => result,
            Err(_) => Err(ProviderError::Network("IMAP connection timed out".into())),
        }
    }

    /// A connection to the server, greeted and ready to log in.
    async fn open_client(&self) -> ProviderResult<async_imap::Client<ImapStream>> {
        let stream = match &self.config.endpoint {
            ImapEndpoint::Plain(addr) => ImapStream::Plain(TcpStream::connect(addr).await.map_err(net)?),
            ImapEndpoint::Tls { host, port } => {
                let tcp = TcpStream::connect((host.as_str(), *port)).await.map_err(net)?;
                let roots = tokio_rustls::rustls::RootCertStore { roots: webpki_roots::TLS_SERVER_ROOTS.to_vec() };
                let tls =
                    tokio_rustls::rustls::ClientConfig::builder().with_root_certificates(roots).with_no_client_auth();
                let name = tokio_rustls::rustls::pki_types::ServerName::try_from(host.clone())
                    .map_err(|e| ProviderError::Invalid(e.to_string()))?;
                let stream = tokio_rustls::TlsConnector::from(Arc::new(tls)).connect(name, tcp).await.map_err(net)?;
                ImapStream::Tls(Box::new(stream))
            }
        };
        let mut client = async_imap::Client::new(stream);
        client.read_response().await.map_err(net)?.ok_or_else(|| ProviderError::Network("no IMAP greeting".into()))?;
        Ok(client)
    }

    /// Log in with the cached token; when Google says it is invalid (it may
    /// have expired while the Mac slept), once more with a fresh one. Only
    /// a second refusal turns IMAP off for a while.
    async fn connect_inner(&self) -> ProviderResult<Session> {
        let mut attempt = 0;
        let mut session = loop {
            attempt += 1;
            let client = self.open_client().await?;
            let token = self.tokens.access_token().await?;
            let auth = XOAuth2(format!("user={}\u{1}auth=Bearer {}\u{1}\u{1}", self.config.email, token.expose()));
            match client.authenticate("XOAUTH2", auth).await {
                Ok(session) => break session,
                Err((e, _)) if attempt == 1 => {
                    tracing::info!(error = %e, "Gmail refused the IMAP login; trying again with a fresh token");
                    self.tokens.invalidate(&token).await;
                }
                Err((e, _)) => {
                    self.refused_at.store(now_millis().max(1), Ordering::Relaxed);
                    tracing::warn!(error = %e, "Gmail refused the IMAP login; backfill continues over the API");
                    return Err(ProviderError::Forbidden("IMAP login refused".into()));
                }
            }
        };
        self.refused_at.store(0, Ordering::Relaxed);
        if let Ok(caps) = session.capabilities().await {
            let mut names: Vec<String> = caps
                .iter()
                .filter_map(|c| match c {
                    async_imap::types::Capability::Atom(a) => Some(a.to_string()),
                    async_imap::types::Capability::Auth(a) => Some(format!("AUTH={a}")),
                    _ => None,
                })
                .collect();
            names.sort();
            *self.capabilities.write().unwrap_or_else(|e| e.into_inner()) = names;
        }
        Ok(session)
    }

    async fn fetch_imap(&self, wanted: &[(u64, Located)]) -> ProviderResult<Vec<FetchedMessage>> {
        if wanted.is_empty() {
            return Ok(Vec::new());
        }
        let mut state = self.state.lock().await;
        let mut session = state.session(self).await?;
        let labels = self.labels.read().unwrap_or_else(|e| e.into_inner()).clone();
        let mut out = Vec::with_capacity(wanted.len());
        let mut bytes = 0u64;
        let result: ProviderResult<()> = async {
            for (folder, uids) in by_folder(wanted) {
                if !state.open(&mut session, folder).await? {
                    continue;
                }
                for chunk in uids.chunks(self.config.batch.max(1)) {
                    let set = chunk.iter().map(u32::to_string).collect::<Vec<_>>().join(",");
                    let command = format!(
                        "UID FETCH {set} (UID X-GM-MSGID X-GM-THRID X-GM-LABELS FLAGS INTERNALDATE BODY.PEEK[])"
                    );
                    for_each_fetch(&mut session, &command, |attrs| {
                        if let Some(m) = to_fetched(attrs, &labels, folder) {
                            bytes += m.size_estimate;
                            out.push(m);
                        }
                    })
                    .await?;
                }
            }
            Ok(())
        }
        .await;
        match result {
            Ok(()) => {
                state.session = Some(session);
                self.count_bytes(bytes);
                Ok(out)
            }
            // A broken session is dropped; the next call reconnects.
            Err(e) => Err(e),
        }
    }
}

#[async_trait]
impl BackfillSource for ImapBackfill {
    async fn fetch(&self, ids: &[MessageId]) -> ProviderResult<Vec<FetchedMessage>> {
        self.available().await?;
        // Ids the map does not know yet (new mail since): look where new
        // mail is, and read the whole map only for one that may be older.
        let parsed: Vec<(MessageId, Option<u64>)> =
            ids.iter().map(|id| (id.clone(), u64::from_str_radix(id.as_str(), 16).ok())).collect();
        {
            let mut state = self.state.lock().await;
            let missing: Vec<u64> =
                parsed.iter().filter_map(|(_, m)| *m).filter(|m| !state.map.contains_key(m)).collect();
            if !missing.is_empty() {
                let mut session = state.session(self).await?;
                if !state.load_recent(&mut session, &missing).await? {
                    state.load_map(&mut session).await?;
                }
                state.session = Some(session);
            }
        }
        let (via_imap, via_rest) = {
            let state = self.state.lock().await;
            let mut imap = Vec::new();
            let mut rest = Vec::new();
            for (id, msgid) in &parsed {
                match msgid.and_then(|m| state.map.get(&m).map(|l| (m, *l))) {
                    Some((m, l)) if u64::from(l.size) <= self.config.max_message_bytes => imap.push((m, l)),
                    _ => rest.push(id.clone()),
                }
            }
            (imap, rest)
        };
        let mut out =
            self.fetch_imap(&via_imap).await.map_err(|e| ProviderError::Network(format!("IMAP fetch: {e}")))?;
        // Anything IMAP did not return (moved between folders since the
        // map loaded, or unparseable) goes over the API too; backfill
        // drops every requested id from its queue, so none may be skipped.
        let returned: std::collections::HashSet<&str> = out.iter().map(|m| m.id.as_str()).collect();
        let mut via_rest = via_rest;
        let mut stale = Vec::new();
        for (msgid, _) in &via_imap {
            let id = MessageId(format!("{msgid:x}"));
            if !returned.contains(id.as_str()) {
                stale.push(*msgid);
                via_rest.push(id);
            }
        }
        if !stale.is_empty() {
            let mut state = self.state.lock().await;
            for msgid in stale {
                state.map.remove(&msgid);
            }
        }
        if !via_rest.is_empty() {
            out.extend(self.rest.fetch_messages(&via_rest, Priority::Background).await?);
        }
        Ok(out)
    }

    async fn fetch_headers(&self, ids: &[MessageId]) -> ProviderResult<Option<Vec<FetchedMessage>>> {
        self.available().await?;
        let wanted: Vec<u64> = ids.iter().filter_map(|id| u64::from_str_radix(id.as_str(), 16).ok()).collect();
        let mut state = self.state.lock().await;
        let mut session = state.session(self).await?;
        if wanted.iter().any(|m| !state.map.contains_key(m)) {
            state.load_map(&mut session).await?;
        }
        let located: Vec<(u64, Located)> = wanted.iter().filter_map(|m| state.map.get(m).map(|l| (*m, *l))).collect();
        let labels = self.labels.read().unwrap_or_else(|e| e.into_inner()).clone();
        let mut out = Vec::with_capacity(located.len());
        let mut bytes = 0u64;
        let result: ProviderResult<()> = async {
            for (folder, uids) in by_folder(&located) {
                if !state.open(&mut session, folder).await? {
                    continue;
                }
                for chunk in uids.chunks(1000) {
                    let set = chunk.iter().map(u32::to_string).collect::<Vec<_>>().join(",");
                    let command = format!(
                        "UID FETCH {set} (UID X-GM-MSGID X-GM-THRID X-GM-LABELS FLAGS INTERNALDATE RFC822.SIZE \
                         BODY.PEEK[HEADER] BODY.PEEK[TEXT]<0.{SNIPPET_TEXT_BYTES}>)"
                    );
                    for_each_fetch(&mut session, &command, |attrs| {
                        bytes += attrs
                            .iter()
                            .map(|a| match a {
                                AttributeValue::BodySection { data: Some(d), .. } => d.len() as u64,
                                _ => 0,
                            })
                            .sum::<u64>();
                        if let Some(mut m) = to_fetched(attrs, &labels, folder) {
                            // Headers (and a snippet) only: no body yet.
                            m.body = None;
                            out.push(m);
                        }
                    })
                    .await?;
                }
            }
            Ok(())
        }
        .await;
        self.count_bytes(bytes);
        if let Err(e) = result {
            return Err(ProviderError::Network(format!("IMAP header fetch: {e}")));
        }
        state.session = Some(session);
        Ok(Some(out))
    }

    async fn list(&self, query: &str) -> ProviderResult<Option<Vec<MessageId>>> {
        self.available().await?;
        let mut state = self.state.lock().await;
        let mut session = state.session(self).await?;
        // Spam, Trash and Drafts are folders of their own; the rest of the
        // query is Gmail's own search syntax, or everything for "".
        let (folder, query) = Folder::for_query(query);
        if !state.open(&mut session, folder).await? {
            state.session = Some(session);
            return Ok(Some(Vec::new()));
        }
        let criteria = if query.trim().is_empty() {
            "ALL".to_owned()
        } else {
            format!("X-GM-RAW \"{}\"", query.replace('\\', "\\\\").replace('"', "\\\""))
        };
        let uids = session.uid_search(&criteria).await.map_err(imap)?;
        let in_folder = |state: &State| -> HashMap<u32, u64> {
            state.map.iter().filter(|(_, l)| l.folder == folder).map(|(m, l)| (l.uid, *m)).collect()
        };
        let mut by_uid = in_folder(&state);
        let missing: Vec<u32> = uids.iter().filter(|u| !by_uid.contains_key(u)).copied().collect();
        if !missing.is_empty() {
            // A few: ask for those. Most of a mailbox: read its map.
            if missing.len() <= LIST_RESOLVE_MAX {
                state.load_uids(&mut session, folder, &missing).await?;
            } else {
                state.load_map(&mut session).await?;
            }
            by_uid = in_folder(&state);
        }
        state.session = Some(session);
        let mut ids: Vec<MessageId> =
            uids.into_iter().filter_map(|u| by_uid.get(&u)).map(|m| MessageId(format!("{m:x}"))).collect();
        ids.sort_by(|a, b| b.0.len().cmp(&a.0.len()).then_with(|| b.0.cmp(&a.0)));
        Ok(Some(ids))
    }

    async fn watch(&self, max: std::time::Duration) -> ProviderResult<Option<bool>> {
        self.available().await?;
        let mut slot = self.idle.lock().await;
        let session = match slot.take() {
            Some(s) => s,
            None => {
                let mut s = self.connect().await?;
                let names = folder_names(&mut s).await;
                let all = names.get(&Folder::AllMail).map_or(Folder::AllMail.default_name(), String::as_str);
                s.examine(all).await.map_err(imap)?;
                s
            }
        };
        // A dropped connection shows as an error here; the next call
        // reconnects.
        let mut handle = session.idle();
        match tokio::time::timeout(IO_TIMEOUT, handle.init()).await {
            Ok(result) => result.map_err(imap)?,
            Err(_) => return Err(ProviderError::Network("IMAP IDLE timed out".into())),
        }
        let response = {
            let (wait, stop) = handle.wait_with_timeout(max);
            let response = wait.await.map_err(imap)?;
            drop(stop);
            response
        };
        let session = match tokio::time::timeout(IO_TIMEOUT, handle.done()).await {
            Ok(result) => result.map_err(imap)?,
            Err(_) => return Err(ProviderError::Network("IMAP IDLE did not end".into())),
        };
        *slot = Some(session);
        Ok(Some(matches!(response, async_imap::extensions::idle::IdleResponse::NewData(_))))
    }

    fn cheap_headers(&self) -> bool {
        !self.is_refused()
    }

    fn name(&self) -> &'static str {
        if self.is_refused() { "imap-refused" } else { "imap" }
    }
}

impl ImapBackfill {
    /// IMAP may be used now: not refused for the account, budget left.
    async fn available(&self) -> ProviderResult<()> {
        if self.is_refused() {
            return Err(ProviderError::Unavailable("IMAP sign-in was refused for this account".into()));
        }
        if self.over_budget().await {
            return Err(ProviderError::Unavailable("today's IMAP download budget is used".into()));
        }
        Ok(())
    }

    async fn over_budget(&self) -> bool {
        self.bytes_today().await >= self.config.daily_budget_bytes
    }
}

/// Run a FETCH command and call `each` with every FETCH response's
/// attributes, until the tagged completion.
async fn for_each_fetch(
    session: &mut Session,
    command: &str,
    mut each: impl FnMut(&[AttributeValue<'_>]),
) -> ProviderResult<()> {
    let tag = match tokio::time::timeout(IO_TIMEOUT, session.run_command(command)).await {
        Ok(result) => result.map_err(imap)?,
        Err(_) => return Err(ProviderError::Network("IMAP command timed out".into())),
    };
    loop {
        let read = match tokio::time::timeout(IO_TIMEOUT, session.read_response()).await {
            Ok(read) => read.map_err(net)?,
            Err(_) => return Err(ProviderError::Network("IMAP response timed out".into())),
        };
        let Some(response) = read else {
            return Err(ProviderError::Network("IMAP connection closed".into()));
        };
        match response.parsed() {
            Response::Fetch(_, attrs) => each(attrs),
            Response::Done { tag: done, status, information, .. } if *done == tag => {
                return match status {
                    Status::Ok => Ok(()),
                    _ => Err(ProviderError::Invalid(format!(
                        "IMAP {status:?}: {}",
                        information.as_deref().unwrap_or("")
                    ))),
                };
            }
            _ => {}
        }
    }
}

/// One FETCH response → a provider message, parsed exactly like the other
/// paths (headers, text, HTML, attachments with their bytes). A headers
/// fetch may carry the first bytes of the text too (`BODY[TEXT]<0>`): they
/// are parsed with the header for the snippet only.
fn to_fetched(
    attrs: &[AttributeValue<'_>],
    labels: &HashMap<String, LabelId>,
    folder: Folder,
) -> Option<FetchedMessage> {
    let (mut msgid, mut thrid, mut raw, mut internal, mut size) = (None, None, None, None, None);
    let mut partial_text: Option<Vec<u8>> = None;
    let mut label_ids: Vec<LabelId> = Vec::new();
    let (mut seen, mut flagged) = (false, false);
    for a in attrs {
        match a {
            AttributeValue::GmailMsgId(m) => msgid = Some(*m),
            AttributeValue::GmailThrId(t) => thrid = Some(*t),
            AttributeValue::Rfc822Size(n) => size = Some(u64::from(*n)),
            AttributeValue::BodySection {
                section: Some(SectionPath::Full(MessageSection::Text)),
                data: Some(d),
                ..
            } => {
                partial_text = Some(d.to_vec());
            }
            AttributeValue::BodySection { data: Some(d), .. } | AttributeValue::Rfc822(Some(d)) => {
                raw = Some(d.to_vec());
            }
            AttributeValue::InternalDate(d) => internal = parse_internal_date(d),
            AttributeValue::Flags(flags) => {
                seen = flags.iter().any(|f| f.eq_ignore_ascii_case("\\Seen"));
                flagged = flags.iter().any(|f| f.eq_ignore_ascii_case("\\Flagged"));
            }
            AttributeValue::GmailLabels(names) => {
                for name in names {
                    let name = unescape_label(name);
                    match system_label(&name) {
                        Some(id) => label_ids.push(LabelId::new(id)),
                        None => match labels.get(name.as_str()) {
                            Some(id) => label_ids.push(id.clone()),
                            None => tracing::debug!("IMAP label not in the label list yet; skipped"),
                        },
                    }
                }
            }
            _ => {}
        }
    }
    let (msgid, thrid, raw) = (msgid?, thrid?, raw?);
    if !seen {
        label_ids.push(LabelId::new(system_labels::UNREAD));
    }
    if flagged {
        label_ids.push(LabelId::new(system_labels::STARRED));
    }
    if let Some(label) = folder.label() {
        label_ids.push(LabelId::new(label));
    }
    label_ids.sort();
    label_ids.dedup();
    let size = size.unwrap_or(raw.len() as u64);
    let raw = match partial_text {
        Some(text) => with_partial_text(raw, &text),
        None => raw,
    };
    let parsed = mail_mime::parse(&raw).ok()?;
    let h = parsed.headers;
    let text = parsed.text.clone();
    let snippet = snippet(text.as_deref().or(parsed.html.as_deref()).unwrap_or(""));
    Some(FetchedMessage {
        id: MessageId(format!("{msgid:x}")),
        thread_id: ThreadId(format!("{thrid:x}")),
        label_ids,
        snippet,
        internal_date: internal.or(h.date).unwrap_or(0),
        size_estimate: size,
        message_id_header: h.message_id,
        in_reply_to: h.in_reply_to,
        references: h.references,
        from: h.from,
        to: h.to,
        cc: h.cc,
        bcc: h.bcc,
        reply_to: h.reply_to,
        subject: h.subject,
        date: h.date,
        list: h.list,
        sender_auth: Some(mail_mime::dmarc_verdict(h.authentication_results.as_deref(), crate::AUTHSERV_ID)),
        automatic: Some(h.automatic),
        body: Some(FetchedBody {
            text: parsed.text,
            html: parsed.html,
            attachments: parsed
                .attachments
                .into_iter()
                .enumerate()
                .map(|(i, a)| FetchedAttachment {
                    part_id: Some((i + 1).to_string()),
                    attachment_id: None,
                    filename: a.filename,
                    mime_type: a.mime_type,
                    size: a.size,
                    content_id: a.content_id,
                    is_inline: a.is_inline,
                    // Here with the message: nothing to fetch later.
                    data: Some(a.data),
                })
                .collect(),
        }),
    })
}

/// Gmail sends X-GM-LABELS either as atoms (`\Inbox`) or as quoted strings
/// with IMAP escaping (`"\\Inbox"`, `"Clients \"A\""`); the parser keeps the
/// escapes. Undo them so both forms compare the same.
fn unescape_label(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    let mut chars = name.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some(next @ ('\\' | '"')) => out.push(next),
                Some(next) => {
                    out.push(c);
                    out.push(next);
                }
                None => out.push(c),
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// IMAP's names for Gmail's system labels.
fn system_label(name: &str) -> Option<&'static str> {
    Some(match name {
        "\\Inbox" => system_labels::INBOX,
        "\\Sent" => system_labels::SENT,
        "\\Important" => system_labels::IMPORTANT,
        "\\Starred" => system_labels::STARRED,
        "\\Draft" => system_labels::DRAFT,
        "\\Spam" => system_labels::SPAM,
        "\\Trash" => system_labels::TRASH,
        _ => return None,
    })
}

/// The header block followed by the first bytes of the text, cut back to
/// the last whole line so a quoted-printable escape or a base64 quantum is
/// never split: a truncated message the MIME parser reads best effort.
fn with_partial_text(mut header: Vec<u8>, text: &[u8]) -> Vec<u8> {
    let whole = match text.iter().rposition(|&b| b == b'\n') {
        Some(end) if text.len() >= SNIPPET_TEXT_BYTES => &text[..=end],
        _ => text,
    };
    if !header.ends_with(b"\r\n\r\n") && !header.ends_with(b"\n\n") {
        header.extend_from_slice(b"\r\n");
    }
    header.extend_from_slice(whole);
    header
}

fn snippet(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(SNIPPET_CHARS).collect()
}

/// `17-Jul-1996 02:44:25 -0700` → epoch millis.
fn parse_internal_date(s: &str) -> Option<Millis> {
    let s = s.trim().trim_matches('"');
    let (date, rest) = s.split_once(' ')?;
    let (time, zone) = rest.trim().split_once(' ')?;
    let mut d = date.trim().split('-');
    let day: i64 = d.next()?.trim().parse().ok()?;
    let month_name = d.next()?;
    let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        .iter()
        .position(|m| m.eq_ignore_ascii_case(month_name))? as i64
        + 1;
    let year: i64 = d.next()?.parse().ok()?;
    let mut t = time.split(':').map(|x| x.parse::<i64>().ok());
    let (hh, mm, ss) = (t.next()??, t.next()??, t.next()??);
    let sign = if zone.starts_with('-') { -1 } else { 1 };
    let z: i64 = zone[1..].parse().ok()?;
    let offset = sign * ((z / 100) * 3600 + (z % 100) * 60);
    // Days from civil (Howard Hinnant's algorithm).
    let (y, m) = if month <= 2 { (year - 1, month + 9) } else { (year, month - 3) };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * m + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Some((days * 86_400 + hh * 3600 + mm * 60 + ss - offset) * 1000)
}

fn mail_domain_today() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64 / 86_400).unwrap_or(0)
}

fn net(e: impl std::fmt::Display) -> ProviderError {
    ProviderError::Network(e.to_string())
}

fn imap(e: async_imap::error::Error) -> ProviderError {
    ProviderError::Network(format!("IMAP: {e}"))
}

struct XOAuth2(String);

impl async_imap::Authenticator for XOAuth2 {
    type Response = String;
    fn process(&mut self, _challenge: &[u8]) -> String {
        // Gmail sends an error as a second challenge; an empty answer lets
        // it finish with NO.
        std::mem::take(&mut self.0)
    }
}

/// TLS to Gmail, or plain TCP to the local fake.
#[derive(Debug)]
pub enum ImapStream {
    Tls(Box<tokio_rustls::client::TlsStream<TcpStream>>),
    Plain(TcpStream),
}

impl AsyncRead for ImapStream {
    fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &mut ReadBuf<'_>) -> Poll<std::io::Result<()>> {
        match self.get_mut() {
            Self::Tls(s) => Pin::new(s.as_mut()).poll_read(cx, buf),
            Self::Plain(s) => Pin::new(s).poll_read(cx, buf),
        }
    }
}

impl AsyncWrite for ImapStream {
    fn poll_write(self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &[u8]) -> Poll<std::io::Result<usize>> {
        match self.get_mut() {
            Self::Tls(s) => Pin::new(s.as_mut()).poll_write(cx, buf),
            Self::Plain(s) => Pin::new(s).poll_write(cx, buf),
        }
    }

    fn poll_flush(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        match self.get_mut() {
            Self::Tls(s) => Pin::new(s.as_mut()).poll_flush(cx),
            Self::Plain(s) => Pin::new(s).poll_flush(cx),
        }
    }

    fn poll_shutdown(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
        match self.get_mut() {
            Self::Tls(s) => Pin::new(s.as_mut()).poll_shutdown(cx),
            Self::Plain(s) => Pin::new(s).poll_shutdown(cx),
        }
    }
}

fn now_millis() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn internal_dates_parse_to_epoch_millis() {
        assert_eq!(parse_internal_date("17-Jul-1996 02:44:25 -0700"), Some(837_596_665_000));
        assert_eq!(parse_internal_date("\"01-Jan-1970 00:00:00 +0000\""), Some(0));
        assert_eq!(parse_internal_date(" 1-Mar-2024 12:00:00 +0100"), Some(1_709_290_800_000));
        assert_eq!(parse_internal_date("nonsense"), None);
    }

    #[test]
    fn system_labels_use_the_api_names() {
        assert_eq!(system_label("\\Inbox"), Some("INBOX"));
        assert_eq!(system_label("\\Sent"), Some("SENT"));
        assert_eq!(system_label("Clients/Acme"), None);
    }

    #[test]
    fn labels_arrive_as_atoms_or_escaped_quoted_strings() {
        // As Gmail really sends them: a quoted string whose backslash is
        // escaped. The bug this guards against dropped every system label
        // on 6,000 messages of a real mailbox.
        assert_eq!(unescape_label("\\\\Important"), "\\Important");
        assert_eq!(system_label(&unescape_label("\\\\Important")), Some("IMPORTANT"));
        assert_eq!(system_label(&unescape_label("\\Inbox")), Some("INBOX"), "atom form");
        assert_eq!(unescape_label("Clients \\\"A\\\""), "Clients \"A\"");
        assert_eq!(unescape_label("Clients/Acme"), "Clients/Acme");
    }
}
