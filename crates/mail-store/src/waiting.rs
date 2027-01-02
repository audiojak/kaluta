//! Waiting on others (spec §14.13): the waiting check's running log, the
//! conversations waiting on someone's answer, and how each ended.

use mail_domain::Millis;
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::error::StoreResult;

/// Days a conversation waits before it joins the workflow, unless the user
/// changed it.
pub const DEFAULT_DAYS: i64 = 3;
/// `workflow_meta` keys.
pub const DAYS_KEY: &str = "waiting_days";
pub const LABEL_KEY: &str = "waiting_label";

const DAY_MS: i64 = 86_400_000;

/// Addresses that never answer.
pub(crate) const AUTOMATED: [&str; 6] =
    ["noreply", "no-reply", "donotreply", "do-not-reply", "notifications", "mailer-daemon"];

/// Who sends delivery failures.
const BOUNCERS: [&str; 2] = ["mailer-daemon@", "postmaster@"];
/// How the subject of a delivery failure begins (lower case).
const BOUNCE_SUBJECTS: [&str; 9] = [
    "undeliverable",
    "undelivered mail",
    "delivery status notification",
    "mail delivery failed",
    "mail delivery subsystem",
    "delivery failure",
    "failure notice",
    "returned mail",
    "message not delivered",
];
/// How the subject of an automatic reply begins (lower case).
const AUTOMATIC_SUBJECTS: [&str; 7] =
    ["automatic reply", "auto-reply", "autoreply", "auto reply", "auto:", "out of office", "out of the office"];

/// A delivery failure: from the mail system, or with one of its subjects.
/// Told by sender and subject, for mail whose headers were not kept or
/// say nothing (`messages.automatic`, which is asked first).
pub fn is_bounce(from_email: &str, subject: &str) -> bool {
    let (from, subject) = (from_email.to_lowercase(), subject.trim().to_lowercase());
    BOUNCERS.iter().any(|b| from.starts_with(b)) || BOUNCE_SUBJECTS.iter().any(|s| subject.starts_with(s))
}

/// An automatic reply (away, out of office): never an answer.
pub fn is_automatic_reply(subject: &str) -> bool {
    let subject = subject.trim().to_lowercase();
    AUTOMATIC_SUBJECTS.iter().any(|s| subject.starts_with(s))
}

/// A subject without its reply and forward marks, lower case, to compare.
fn bare_subject(subject: &str) -> String {
    let mut s = subject.trim().to_lowercase();
    loop {
        let rest = ["re:", "fwd:", "fw:", "aw:", "sv:", "tr:"].iter().find_map(|p| s.strip_prefix(p));
        match rest {
            Some(rest) => s = rest.trim_start().to_owned(),
            None => return s,
        }
    }
}

/// A sent message the check has not read: the user wrote last.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Unchecked {
    pub message_id: String,
    pub thread_id: String,
    pub at: Millis,
}

/// The conversations whose latest message is the user's, sent from `since`
/// up to (not including) `before` to at least one person (To, Cc or Bcc;
/// not a no-reply address), that the check has not read, oldest first.
pub fn unchecked(conn: &Connection, since: Millis, before: Millis, limit: usize) -> StoreResult<Vec<Unchecked>> {
    let mut stmt = conn.prepare_cached(
        "SELECT m.id, m.gmail_id, t.gmail_id, m.internal_date
           FROM threads t
           JOIN messages m ON m.id = (SELECT id FROM messages WHERE thread_id = t.id AND is_draft = 0
                                       ORDER BY internal_date DESC, id DESC LIMIT 1)
          WHERE m.is_sent_by_me = 1 AND m.internal_date >= ?1 AND m.internal_date < ?2
            AND NOT EXISTS (SELECT 1 FROM waiting_checks w WHERE w.message_id = m.gmail_id)
          ORDER BY m.internal_date, m.id",
    )?;
    let mut people =
        conn.prepare_cached("SELECT email FROM participants WHERE message_id = ?1 AND role IN ('to', 'cc', 'bcc')")?;
    let mut out = Vec::new();
    let mut rows = stmt.query(params![since, before])?;
    while let Some(r) = rows.next()? {
        if out.len() >= limit {
            break;
        }
        let message_id: String = r.get(1)?;
        if message_id.starts_with(crate::LOCAL_PREFIX) {
            continue;
        }
        let local: i64 = r.get(0)?;
        let emails: Vec<String> = people.query_map([local], |p| p.get(0))?.collect::<Result<_, _>>()?;
        let person = emails.iter().any(|e| {
            let e = e.to_lowercase();
            !AUTOMATED.iter().any(|a| e.contains(a))
        });
        if person {
            out.push(Unchecked { message_id, thread_id: r.get(2)?, at: r.get(3)? });
        }
    }
    Ok(out)
}

/// One entry of the running log.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Check {
    pub message_id: String,
    pub thread_id: String,
    pub checked_at: Millis,
    pub expects: bool,
    pub reason: String,
    pub agent: Option<String>,
}

pub fn record_check(tx: &Transaction, c: &Check) -> StoreResult<()> {
    tx.execute(
        "INSERT OR REPLACE INTO waiting_checks (message_id, thread_id, checked_at, expects, reason, agent)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![c.message_id, c.thread_id, c.checked_at, c.expects, c.reason, c.agent],
    )?;
    Ok(())
}

/// The log, newest first.
pub fn checks(conn: &Connection, limit: u32) -> StoreResult<Vec<Check>> {
    let mut stmt = conn.prepare_cached(
        "SELECT message_id, thread_id, checked_at, expects, reason, agent FROM waiting_checks
          ORDER BY checked_at DESC, rowid DESC LIMIT ?1",
    )?;
    let rows = stmt.query_map([limit], |r| {
        Ok(Check {
            message_id: r.get(0)?,
            thread_id: r.get(1)?,
            checked_at: r.get(2)?,
            expects: r.get(3)?,
            reason: r.get(4)?,
            agent: r.get(5)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// A conversation waiting (or that waited) on an answer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WaitingRow {
    pub thread_id: String,
    pub message_id: String,
    pub since: Millis,
    pub until: Option<Millis>,
    /// `waiting`, `answered` or `let_go`.
    pub state: String,
    pub labelled: bool,
    pub nudges_json: String,
}

fn row(r: &rusqlite::Row) -> rusqlite::Result<WaitingRow> {
    Ok(WaitingRow {
        thread_id: r.get(0)?,
        message_id: r.get(1)?,
        since: r.get(2)?,
        until: r.get(3)?,
        state: r.get(4)?,
        labelled: r.get(5)?,
        nudges_json: r.get(6)?,
    })
}

const COLUMNS: &str = "thread_id, message_id, since, until, state, labelled, nudges_json";

/// The conversation waits on `message_id`, sent at `since` (a newer sent
/// message starts the wait again, and clears what was written ahead).
pub fn start(
    tx: &Transaction,
    thread_id: &str,
    message_id: &str,
    since: Millis,
    labelled: bool,
    now: Millis,
) -> StoreResult<()> {
    tx.execute(
        "INSERT INTO waiting (thread_id, message_id, since, until, state, labelled, nudges_json, updated_at)
         VALUES (?1, ?2, ?3, NULL, 'waiting', ?4, '[]', ?5)
         ON CONFLICT (thread_id) DO UPDATE SET message_id = excluded.message_id, since = excluded.since,
           until = NULL, state = 'waiting', labelled = labelled OR excluded.labelled, nudges_json = '[]',
           updated_at = excluded.updated_at",
        params![thread_id, message_id, since, labelled, now],
    )?;
    Ok(())
}

pub fn get(conn: &Connection, thread_id: &str) -> StoreResult<Option<WaitingRow>> {
    Ok(conn.query_row(&format!("SELECT {COLUMNS} FROM waiting WHERE thread_id = ?1"), [thread_id], row).optional()?)
}

/// Someone a sent message asks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Asked {
    pub email: String,
    /// Their name, else their address.
    pub name: String,
}

/// How a wait stands: whom the message asked, who has answered since, and
/// whether a delivery failure came back.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Standing {
    /// The people asked: To and Bcc (Cc when there is nobody else), without
    /// the user and addresses that never answer.
    pub asked: Vec<Asked>,
    /// Those of `asked` who have answered, by any route.
    pub answered: Vec<Asked>,
    /// Someone has answered: one of `asked`, or anyone in the conversation.
    pub any_answer: bool,
    /// Each person is waited on by themselves: the message went to more
    /// than one person and some were on Bcc, so none sees another's answer.
    pub each: bool,
    /// A delivery failure came back since the message was sent.
    pub bounced: bool,
    /// An automatic reply (away, out of office) came back since then.
    pub automatic: bool,
    /// When the newest answer came, by any route.
    pub last_answer_at: Option<Millis>,
    /// When the user last wrote in the conversation.
    pub user_last_at: Option<Millis>,
    /// The newest message in the conversation that is not automatic is the
    /// user's own.
    pub user_wrote_last: bool,
}

impl Standing {
    /// Those asked who have not answered.
    pub fn pending(&self) -> Vec<Asked> {
        self.asked.iter().filter(|a| !self.answered.contains(a)).cloned().collect()
    }

    /// The wait is over: everyone has answered when each is waited on by
    /// themselves, else anyone has.
    pub fn ended(&self) -> bool {
        if self.each { !self.asked.is_empty() && self.pending().is_empty() } else { self.any_answer }
    }

    /// Whom the wait is still on, to read: "Ana", "Ana and Ben", "Ana, Ben
    /// and 3 others".
    pub fn who(&self) -> Option<String> {
        let pending = if self.each { self.pending() } else { self.asked.clone() };
        let names: Vec<&str> = pending.iter().map(|a| a.name.as_str()).collect();
        match names.as_slice() {
            [] => None,
            [one] => Some((*one).to_owned()),
            [one, two] => Some(format!("{one} and {two}")),
            [one, two, rest @ ..] => {
                Some(format!("{one}, {two} and {} other{}", rest.len(), if rest.len() == 1 { "" } else { "s" }))
            }
        }
    }
}

/// How the wait on `message_id` (sent at `since`) stands. An answer is a
/// message from someone else since then that is neither a delivery
/// failure nor an automatic reply, and is in the conversation, or replies
/// to the message from another conversation, or comes from one of the
/// people asked (any address of theirs) under the same subject.
pub fn standing(conn: &Connection, message_id: &str, since: Millis) -> StoreResult<Standing> {
    let sent = conn
        .prepare_cached(
            "SELECT id, thread_id, COALESCE(rfc822_message_id, ''), subject, COALESCE(from_email, '')
               FROM messages WHERE gmail_id = ?1",
        )?
        .query_row([message_id], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, i64>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, String>(3)?,
                r.get::<_, String>(4)?,
            ))
        })
        .optional()?;
    let Some((local, thread, rfc, subject, own)) = sent else { return Ok(Standing::default()) };

    // Whom it asks.
    let mut people = conn.prepare_cached(
        "SELECT p.role, p.email, COALESCE(NULLIF(p.name, ''), p.email) FROM participants p
          WHERE p.message_id = ?1 AND p.role IN ('to', 'cc', 'bcc') ORDER BY p.role = 'cc', p.role = 'bcc', p.position",
    )?;
    let rows: Vec<(String, String, String)> =
        people.query_map([local], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?.collect::<Result<_, _>>()?;
    let person = |email: &str| {
        let e = email.to_lowercase();
        e != own.to_lowercase() && !AUTOMATED.iter().any(|a| e.contains(a))
    };
    let mut asked: Vec<Asked> = Vec::new();
    for want_cc in [false, true] {
        for (role, email, name) in &rows {
            if (role == "cc") == want_cc && person(email) && !asked.iter().any(|a| a.email.eq_ignore_ascii_case(email))
            {
                asked.push(Asked { email: email.clone(), name: name.clone() });
            }
        }
        if !asked.is_empty() {
            break;
        }
    }
    let each = asked.len() > 1 && rows.iter().any(|(role, email, _)| role == "bcc" && person(email));

    // Every address of each person asked, to its place in `asked`.
    let mut addresses: Vec<(String, usize)> = Vec::new();
    let mut others = conn.prepare_cached(
        "SELECT c2.email FROM contacts c JOIN contacts c2 ON c2.person_id = c.person_id
          WHERE c.email = ?1 AND c.person_id IS NOT NULL",
    )?;
    for (i, a) in asked.iter().enumerate() {
        addresses.push((a.email.to_lowercase(), i));
        for other in others.query_map([&a.email], |r| r.get::<_, String>(0))? {
            addresses.push((other?.to_lowercase(), i));
        }
    }

    let mut out = Standing { asked, each, ..Standing::default() };
    let bare = bare_subject(&subject);
    let mut since_then = conn.prepare_cached(
        "SELECT m.thread_id = ?1,
                ?2 <> '' AND (COALESCE(m.in_reply_to, '') = ?2 OR instr(m.references_json, ?2) > 0),
                COALESCE(m.from_email, ''), m.subject, m.internal_date, m.automatic
           FROM messages m
          WHERE m.is_draft = 0 AND m.is_sent_by_me = 0 AND m.internal_date > ?3",
    )?;
    let mut rows = since_then.query(params![thread, rfc, since])?;
    while let Some(r) = rows.next()? {
        let (here, replies, from, subject): (bool, bool, String, String) = (r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?);
        let asked_index = addresses.iter().find(|(e, _)| *e == from.to_lowercase()).map(|(_, i)| *i);
        let same_subject = !bare.is_empty() && bare_subject(&subject) == bare;
        if !(here || replies || (asked_index.is_some() && same_subject)) {
            continue;
        }
        // What the message's own headers say comes first (`oagc-n3m3.4`).
        let marked: Option<String> = r.get(5)?;
        if marked.as_deref() == Some("bounce") || is_bounce(&from, &subject) {
            out.bounced = true;
            continue;
        }
        if marked.as_deref() == Some("reply") || is_automatic_reply(&subject) {
            out.automatic = true;
            continue;
        }
        out.any_answer = true;
        out.last_answer_at = out.last_answer_at.max(Some(r.get::<_, Millis>(4)?));
        if let Some(i) = asked_index {
            let who = out.asked[i].clone();
            if !out.answered.contains(&who) {
                out.answered.push(who);
            }
        }
    }

    // Who wrote last, leaving out what is automatic.
    let mut latest = conn.prepare_cached(
        "SELECT is_sent_by_me, COALESCE(from_email, ''), subject, COALESCE(automatic, 'no') FROM messages
          WHERE thread_id = ?1 AND is_draft = 0 ORDER BY internal_date DESC, id DESC",
    )?;
    out.user_last_at = conn
        .prepare_cached(
            "SELECT MAX(internal_date) FROM messages WHERE thread_id = ?1 AND is_draft = 0 AND is_sent_by_me = 1",
        )?
        .query_row([thread], |r| r.get(0))?;
    let mut rows = latest.query([thread])?;
    while let Some(r) = rows.next()? {
        let (mine, from, subject): (bool, String, String) = (r.get(0)?, r.get(1)?, r.get(2)?);
        let marked: String = r.get(3)?;
        if mine || !(marked != "no" || is_bounce(&from, &subject) || is_automatic_reply(&subject)) {
            out.user_wrote_last = mine;
            break;
        }
    }
    Ok(out)
}

fn waiting_rows(conn: &Connection) -> StoreResult<Vec<WaitingRow>> {
    let mut stmt = conn
        .prepare_cached(&format!("SELECT {COLUMNS} FROM waiting WHERE state = 'waiting' ORDER BY since, thread_id"))?;
    let rows = stmt.query_map([], row)?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// The workflow's set: waiting at least `days`, not hidden until later,
/// and still unanswered, the longest first. A wait on one person (or on
/// any of several) is due while the user's message is still the latest; a
/// wait on each of several is due while any of them has not answered.
pub fn due(conn: &Connection, now: Millis, days: i64) -> StoreResult<Vec<WaitingRow>> {
    let mut out = Vec::new();
    for w in waiting_rows(conn)? {
        if w.since > now - days * DAY_MS || w.until.is_some_and(|u| u > now) {
            continue;
        }
        let s = standing(conn, &w.message_id, w.since)?;
        if !s.ended() && (s.each || s.user_wrote_last) {
            out.push(w);
        }
    }
    Ok(out)
}

/// Waiting conversations that have their answer (see [`standing`]).
pub fn answered(conn: &Connection) -> StoreResult<Vec<WaitingRow>> {
    let mut out = Vec::new();
    for w in waiting_rows(conn)? {
        if standing(conn, &w.message_id, w.since)?.ended() {
            out.push(w);
        }
    }
    Ok(out)
}

/// `answered` or `let_go`; ends the wait.
pub fn end(tx: &Transaction, thread_id: &str, state: &str, now: Millis) -> StoreResult<()> {
    tx.execute("UPDATE waiting SET state = ?2, updated_at = ?3 WHERE thread_id = ?1", params![thread_id, state, now])?;
    Ok(())
}

/// Undo of `end`: waiting again, as it was.
pub fn reopen(tx: &Transaction, thread_id: &str, now: Millis) -> StoreResult<()> {
    tx.execute("UPDATE waiting SET state = 'waiting', updated_at = ?2 WHERE thread_id = ?1", params![thread_id, now])?;
    Ok(())
}

/// Check again: hidden until `until` (`None` shows it again).
pub fn set_until(tx: &Transaction, thread_id: &str, until: Option<Millis>, now: Millis) -> StoreResult<()> {
    tx.execute("UPDATE waiting SET until = ?2, updated_at = ?3 WHERE thread_id = ?1", params![thread_id, until, now])?;
    Ok(())
}

pub fn set_nudges(tx: &Transaction, thread_id: &str, json: &str, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE waiting SET nudges_json = ?2, updated_at = ?3 WHERE thread_id = ?1",
        params![thread_id, json, now],
    )?;
    Ok(())
}

/// Waiting conversations with no follow-ups written yet, the longest first.
pub fn needing_nudges(conn: &Connection, limit: u32) -> StoreResult<Vec<WaitingRow>> {
    let mut stmt = conn.prepare_cached(&format!(
        "SELECT {COLUMNS} FROM waiting WHERE state = 'waiting' AND nudges_json = '[]' ORDER BY since LIMIT ?1"
    ))?;
    let rows = stmt.query_map([limit], row)?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Restart the wait from `now` (a nudge was sent): shown again, its
/// follow-ups written afresh when it joins again.
pub fn restart(tx: &Transaction, thread_id: &str, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE waiting SET since = ?2, until = NULL, state = 'waiting', nudges_json = '[]', updated_at = ?2
          WHERE thread_id = ?1",
        params![thread_id, now],
    )?;
    Ok(())
}

/// Of the conversations in a set (thread ids), those no longer waiting:
/// answered, or ended.
pub fn no_longer_waiting(conn: &Connection, thread_ids: &[String]) -> StoreResult<Vec<String>> {
    let mut out = Vec::new();
    for id in thread_ids {
        let still = match get(conn, id)? {
            Some(w) if w.state == "waiting" => !standing(conn, &w.message_id, w.since)?.ended(),
            _ => false,
        };
        if !still {
            out.push(id.clone());
        }
    }
    Ok(out)
}

/// Whom a sent message asks, to read: everyone, or with `since` (when it
/// was sent) those still to answer where each is waited on by themselves.
pub fn who(conn: &Connection, message_id: &str) -> StoreResult<Option<String>> {
    let since = conn
        .prepare_cached("SELECT internal_date FROM messages WHERE gmail_id = ?1")?
        .query_row([message_id], |r| r.get::<_, Millis>(0))
        .optional()?;
    Ok(match since {
        Some(since) => standing(conn, message_id, since)?.who(),
        None => None,
    })
}

/// Whether the conversation carries the label (by its Gmail id).
pub fn has_label(conn: &Connection, thread_id: &str, label_id: &str) -> StoreResult<bool> {
    Ok(conn
        .prepare_cached(
            "SELECT 1 FROM thread_labels tl JOIN threads t ON t.id = tl.thread_id JOIN labels l ON l.id = tl.label_id
              WHERE t.gmail_id = ?1 AND l.gmail_id = ?2",
        )?
        .exists(params![thread_id, label_id])?)
}

/// How many days a conversation waits before it joins the workflow.
pub fn days(conn: &Connection) -> StoreResult<i64> {
    Ok(crate::workflows::meta(conn, DAYS_KEY)?.and_then(|v| v.parse().ok()).filter(|d| *d >= 1).unwrap_or(DEFAULT_DAYS))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Db;

    const NOW: Millis = 1_790_000_000_000;

    struct Store(std::path::PathBuf, Db);

    impl Drop for Store {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn store(name: &str) -> Store {
        let dir = std::env::temp_dir().join(format!("kaluta-waiting-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        Store(dir, db)
    }

    #[test]
    fn a_checked_message_is_never_read_again_and_a_newer_one_is_read_alone() {
        let Store(_, db) = &store("log");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let first = db.read_blocking(|c| unchecked(c, NOW - 14 * DAY_MS, NOW + 1, 50)).unwrap();
        let threads: Vec<&str> = first.iter().map(|u| u.thread_id.as_str()).collect();
        assert!(threads.contains(&"demowf-quote") && threads.contains(&"demowf-ip"), "{threads:?}");
        assert!(!threads.contains(&"demowf-renewal"), "someone else wrote last");
        let all = first.clone();
        db.write_blocking(move |tx| {
            for u in &all {
                record_check(
                    tx,
                    &Check {
                        message_id: u.message_id.clone(),
                        thread_id: u.thread_id.clone(),
                        checked_at: NOW,
                        expects: true,
                        reason: "Asks for a quote.".into(),
                        agent: None,
                    },
                )?;
            }
            Ok(())
        })
        .unwrap();
        assert!(db.read_blocking(|c| unchecked(c, NOW - 14 * DAY_MS, NOW + 1, 50)).unwrap().is_empty(), "never twice");

        // The user writes again in one conversation: that message alone.
        db.write_blocking(|tx| {
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, from_email, subject, date, internal_date, is_sent_by_me)
                 SELECT id, 'again', 'me@example.com', 'Re', ?1, ?1, 1 FROM threads WHERE gmail_id = 'demowf-quote'",
                [NOW],
            )?;
            tx.execute(
                "INSERT INTO participants (message_id, role, position, email)
                 SELECT id, 'to', 0, 'hayden@example.com' FROM messages WHERE gmail_id = 'again'",
                [],
            )?;
            Ok(())
        })
        .unwrap();
        let again = db.read_blocking(|c| unchecked(c, NOW - 14 * DAY_MS, NOW + 1, 50)).unwrap();
        assert_eq!(again.iter().map(|u| u.message_id.as_str()).collect::<Vec<_>>(), ["again"]);
        assert_eq!(db.read_blocking(|c| checks(c, 100)).unwrap().len(), first.len());
    }

    #[test]
    fn a_wait_joins_after_its_days_and_an_answer_ends_it() {
        let Store(_, db) = &store("due");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let sent = db.read_blocking(|c| unchecked(c, NOW - 14 * DAY_MS, NOW + 1, 50)).unwrap();
        let quote = sent.iter().find(|u| u.thread_id == "demowf-quote").unwrap().clone();
        let refs = sent.iter().find(|u| u.thread_id == "demowf-references").unwrap().clone();
        let (q, r) = (quote.clone(), refs.clone());
        db.write_blocking(move |tx| {
            start(tx, &q.thread_id, &q.message_id, q.at, true, NOW)?;
            start(tx, &r.thread_id, &r.message_id, r.at, true, NOW)
        })
        .unwrap();
        assert_eq!(db.read_blocking(days).unwrap(), DEFAULT_DAYS);
        let ids = |rows: Vec<WaitingRow>| rows.into_iter().map(|w| w.thread_id).collect::<Vec<_>>();
        assert_eq!(
            ids(db.read_blocking(|c| due(c, NOW, 3)).unwrap()),
            ["demowf-quote", "demowf-references"],
            "the longest first"
        );
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW, 5)).unwrap()), ["demowf-quote"], "not yet five days");

        // Check again: hidden until the day chosen.
        db.write_blocking(|tx| set_until(tx, "demowf-quote", Some(NOW + DAY_MS), NOW)).unwrap();
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW, 3)).unwrap()), ["demowf-references"]);
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW + DAY_MS, 3)).unwrap()).len(), 2);

        // Hayden answers.
        db.write_blocking(|tx| {
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, from_email, subject, date, internal_date)
                 SELECT id, 'answer', 'hayden@example.com', 'Re', ?1, ?1 FROM threads WHERE gmail_id = 'demowf-quote'",
                [NOW],
            )?;
            Ok(())
        })
        .unwrap();
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["demowf-quote"]);
        assert!(!ids(db.read_blocking(|c| due(c, NOW + DAY_MS, 3)).unwrap()).contains(&"demowf-quote".to_owned()));
        db.write_blocking(|tx| end(tx, "demowf-quote", "answered", NOW)).unwrap();
        assert!(db.read_blocking(answered).unwrap().is_empty());
        assert_eq!(db.read_blocking(|c| get(c, "demowf-quote")).unwrap().unwrap().state, "answered");
    }

    /// A conversation with one sent message, to `to` and `bcc`, and its wait.
    fn sent(db: &Db, thread: &'static str, to: &'static [&'static str], bcc: &'static [&'static str]) {
        db.write_blocking(move |tx| {
            tx.execute("INSERT INTO threads (gmail_id, subject) VALUES (?1, 'Launch day')", [thread])?;
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, rfc822_message_id, from_email, subject, date, internal_date,
                                       is_sent_by_me)
                 SELECT id, ?1 || '-sent', '<' || ?1 || '@mail>', 'me@example.com', 'Launch day', ?2, ?2, 1
                   FROM threads WHERE gmail_id = ?1",
                params![thread, NOW - 5 * DAY_MS],
            )?;
            for (role, list) in [("to", to), ("bcc", bcc)] {
                for (i, email) in list.iter().enumerate() {
                    tx.execute(
                        "INSERT INTO participants (message_id, role, position, name, email)
                         SELECT id, ?2, ?3, '', ?4 FROM messages WHERE gmail_id = ?1 || '-sent'",
                        params![thread, role, i as i64, email],
                    )?;
                }
            }
            start(tx, thread, &format!("{thread}-sent"), NOW - 5 * DAY_MS, true, NOW)
        })
        .unwrap();
    }

    /// A message from `from`, in `thread` (made if new), a day ago.
    fn received(
        db: &Db,
        id: &'static str,
        thread: &'static str,
        from: &'static str,
        subject: &'static str,
        re: &'static str,
    ) {
        db.write_blocking(move |tx| {
            tx.execute("INSERT OR IGNORE INTO threads (gmail_id, subject) VALUES (?1, ?2)", params![thread, subject])?;
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, from_email, subject, in_reply_to, date, internal_date)
                 SELECT id, ?1, ?3, ?4, NULLIF(?5, ''), ?6, ?6 FROM threads WHERE gmail_id = ?2",
                params![id, thread, from, subject, re, NOW - DAY_MS],
            )?;
            Ok(())
        })
        .unwrap();
    }

    fn ids(rows: Vec<WaitingRow>) -> Vec<String> {
        rows.into_iter().map(|w| w.thread_id).collect()
    }

    #[test]
    fn a_bounce_or_an_automatic_reply_is_not_an_answer() {
        let Store(_, db) = &store("bounce");
        sent(db, "t-bounce", &["ana@example.com"], &[]);
        sent(db, "t-away", &["ben@example.com"], &[]);
        received(db, "b1", "t-bounce", "MAILER-DAEMON@mail.example.com", "Undeliverable: Launch day", "");
        received(db, "a1", "t-away", "ben@example.com", "Automatic reply: Launch day", "");
        assert!(db.read_blocking(answered).unwrap().is_empty(), "neither is an answer");
        // Both are still waited on, and due: the user's message is the
        // latest that a person wrote.
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW, 3)).unwrap()), ["t-away", "t-bounce"]);
        let bounced = db.read_blocking(|c| standing(c, "t-bounce-sent", NOW - 5 * DAY_MS)).unwrap();
        assert!(bounced.bounced && !bounced.any_answer && bounced.user_wrote_last);
        let away = db.read_blocking(|c| standing(c, "t-away-sent", NOW - 5 * DAY_MS)).unwrap();
        assert!(!away.bounced && !away.any_answer);
        assert!(db.read_blocking(|c| no_longer_waiting(c, &["t-bounce".into(), "t-away".into()])).unwrap().is_empty());
        // A real answer after the automatic one ends it.
        received(db, "a2", "t-away", "ben@example.com", "Re: Launch day", "");
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-away"]);
        // What a message's own headers said is asked first (`oagc-n3m3.4`):
        // a failure report from an ordinary address with an ordinary
        // subject, and an away message that looks like a reply.
        sent(db, "t-marked-bounce", &["cal@example.com"], &[]);
        sent(db, "t-marked-away", &["dee@example.com"], &[]);
        received(db, "b2", "t-marked-bounce", "it@example.com", "About your message", "");
        received(db, "a3", "t-marked-away", "dee@example.com", "Re: Launch day", "");
        assert_eq!(
            ids(db.read_blocking(answered).unwrap()),
            ["t-away", "t-marked-away", "t-marked-bounce"],
            "unmarked, both read as answers"
        );
        db.write_blocking(|tx| {
            tx.execute("UPDATE messages SET automatic = 'bounce' WHERE gmail_id = 'b2'", [])?;
            tx.execute("UPDATE messages SET automatic = 'reply' WHERE gmail_id = 'a3'", [])?;
            // Headers that say neither leave the sender and subject to decide.
            tx.execute("UPDATE messages SET automatic = 'no' WHERE gmail_id IN ('b1', 'a1')", [])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-away"], "marked, neither is");
        let marked = db.read_blocking(|c| standing(c, "t-marked-bounce-sent", NOW - 5 * DAY_MS)).unwrap();
        assert!(marked.bounced && !marked.any_answer && marked.user_wrote_last);
        let marked = db.read_blocking(|c| standing(c, "t-marked-away-sent", NOW - 5 * DAY_MS)).unwrap();
        assert!(marked.automatic && !marked.any_answer && marked.user_wrote_last);
        let still = db.read_blocking(|c| standing(c, "t-bounce-sent", NOW - 5 * DAY_MS)).unwrap();
        assert!(still.bounced, "told by its sender, as before");
        assert!(is_bounce("postmaster@x.example", "Hello") && is_bounce("a@b.example", "Delivery Status Notification"));
        assert!(!is_bounce("ana@example.com", "Re: undeliverable parcels"));
        assert!(is_automatic_reply(" Out of Office: back Monday") && !is_automatic_reply("Re: out of office plans"));
    }

    #[test]
    fn an_answer_outside_the_conversation_ends_the_wait() {
        let Store(_, db) = &store("outside");
        sent(db, "t-reply", &["ana@example.com"], &[]);
        sent(db, "t-subject", &["ben@example.com"], &[]);
        sent(db, "t-other", &["cy@example.com"], &[]);
        // A reply the mail service put in another conversation, from an
        // address nobody was written to.
        received(db, "r1", "elsewhere-1", "ana@home.example", "A new subject", "<t-reply@mail>");
        // A new message from the person asked, under the same subject.
        received(db, "r2", "elsewhere-2", "BEN@example.com", "RE: Fwd: launch day", "");
        // The person asked writes about something else: not an answer.
        received(db, "r3", "elsewhere-3", "cy@example.com", "Lunch on Friday?", "");
        // A stranger under the same subject: not an answer either.
        received(db, "r4", "elsewhere-4", "dee@example.com", "Launch day", "");
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-reply", "t-subject"]);
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW, 3)).unwrap()), ["t-other"]);
        // Another address of the same person, under the same subject.
        db.write_blocking(|tx| {
            tx.execute("INSERT INTO people (name, created_at) VALUES ('Cy', ?1)", [NOW])?;
            let person = tx.last_insert_rowid();
            for email in ["cy@example.com", "cy@home.example"] {
                tx.execute(
                    "INSERT INTO contacts (email, person_id) VALUES (?1, ?2)
                     ON CONFLICT (email) DO UPDATE SET person_id = excluded.person_id",
                    params![email, person],
                )?;
            }
            Ok(())
        })
        .unwrap();
        received(db, "r5", "elsewhere-5", "cy@home.example", "Re: Launch day", "");
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-other", "t-reply", "t-subject"]);
    }

    #[test]
    fn a_message_to_many_on_bcc_waits_on_each_of_them() {
        let Store(_, db) = &store("many");
        sent(
            db,
            "t-many",
            &["me@example.com"],
            &["ana@example.com", "ben@example.com", "cy@example.com", "noreply@x.example"],
        );
        sent(db, "t-group", &["ana@example.com", "ben@example.com"], &[]);
        // Another subject, or an answer to one would answer the other.
        db.write_blocking(|tx| {
            Ok(tx.execute("UPDATE messages SET subject = 'Offsite' WHERE gmail_id = 't-group-sent'", []).map(|_| ())?)
        })
        .unwrap();
        let since = NOW - 5 * DAY_MS;
        let s = db.read_blocking(move |c| standing(c, "t-many-sent", since)).unwrap();
        assert!(s.each && s.asked.len() == 3, "the user and the no-reply address are not asked: {s:?}");
        assert_eq!(s.who().as_deref(), Some("ana@example.com, ben@example.com and 1 other"));
        assert_eq!(
            db.read_blocking(|c| who(c, "t-group-sent")).unwrap().as_deref(),
            Some("ana@example.com and ben@example.com")
        );

        // One of three answers: still waiting on the other two, and due,
        // although the user's message is no longer the latest.
        received(db, "m1", "t-many", "ben@example.com", "Re: Launch day", "");
        let s = db.read_blocking(move |c| standing(c, "t-many-sent", since)).unwrap();
        assert!(!s.ended() && !s.user_wrote_last);
        assert_eq!(s.who().as_deref(), Some("ana@example.com and cy@example.com"));
        assert_eq!(s.answered.iter().map(|a| a.email.as_str()).collect::<Vec<_>>(), ["ben@example.com"]);
        assert_eq!(ids(db.read_blocking(|c| due(c, NOW, 3)).unwrap()), ["t-group", "t-many"]);
        assert!(db.read_blocking(answered).unwrap().is_empty());

        // People who can all see the answer are waited on together: one
        // answer ends it.
        received(db, "g1", "t-group", "ana@example.com", "Re: Offsite", "");
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-group"]);

        // The last two answer: over.
        received(db, "m2", "t-many", "ana@example.com", "Re: Launch day", "");
        received(db, "m3", "t-many", "cy@example.com", "Re: Launch day", "");
        assert_eq!(ids(db.read_blocking(answered).unwrap()), ["t-group", "t-many"]);
        assert_eq!(db.read_blocking(|c| no_longer_waiting(c, &["t-many".into()])).unwrap(), ["t-many"]);
    }

    #[test]
    fn a_message_sent_only_on_bcc_is_read_by_the_check() {
        let Store(_, db) = &store("bcc");
        sent(db, "t-bcc", &[], &["ana@example.com"]);
        db.write_blocking(|tx| Ok(tx.execute("DELETE FROM waiting", []).map(|_| ())?)).unwrap();
        let found = db.read_blocking(|c| unchecked(c, NOW - 14 * DAY_MS, NOW + 1, 50)).unwrap();
        assert_eq!(found.iter().map(|u| u.thread_id.as_str()).collect::<Vec<_>>(), ["t-bcc"]);
    }
}
