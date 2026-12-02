//! What Kaluta suggested for a conversation in Triage and what the user
//! did with it (spec §14.13, amended 2026-12-01).

use mail_domain::{Millis, ThreadId};
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::error::StoreResult;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Outcome {
    pub thread_id: ThreadId,
    pub subject: String,
    pub suggested: String,
    pub decided: String,
    pub at: Millis,
}

/// Who a conversation's latest received message is from (lowercased), and
/// its subject.
pub fn sender_of(conn: &Connection, thread_id: &ThreadId) -> StoreResult<Option<(String, String)>> {
    Ok(conn
        .prepare_cached(
            "SELECT LOWER(m.from_email), t.subject FROM threads t JOIN messages m ON m.thread_id = t.id
             WHERE t.gmail_id = ?1 AND m.is_sent_by_me = 0 AND m.is_draft = 0 AND m.from_email IS NOT NULL
             ORDER BY m.internal_date DESC LIMIT 1",
        )?
        .query_row([&thread_id.0], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
        .optional()?
        .filter(|(sender, _)| !sender.is_empty()))
}

/// The user decided a conversation in Triage as `decided`. Recorded when
/// Kaluta had a suggestion for it; the sender, when it was.
pub fn record(tx: &Transaction, thread_id: &ThreadId, decided: &str, now: Millis) -> StoreResult<Option<String>> {
    let suggested: Option<String> = tx
        .prepare_cached("SELECT kind FROM triage_suggestions WHERE thread_id = ?1")?
        .query_row([&thread_id.0], |r| r.get(0))
        .optional()?;
    let (Some(suggested), Some((sender, subject))) = (suggested, sender_of(tx, thread_id)?) else { return Ok(None) };
    tx.prepare_cached(
        "INSERT OR REPLACE INTO triage_outcomes (thread_id, sender, subject, suggested, decided, at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
    )?
    .execute(params![thread_id.0, sender, subject, suggested, decided, now])?;
    Ok(Some(sender))
}

/// A decision was undone: it no longer counts. The sender it was for.
pub fn forget(tx: &Transaction, thread_id: &ThreadId) -> StoreResult<Option<String>> {
    let sender: Option<String> = tx
        .prepare_cached("SELECT sender FROM triage_outcomes WHERE thread_id = ?1")?
        .query_row([&thread_id.0], |r| r.get(0))
        .optional()?;
    tx.prepare_cached("DELETE FROM triage_outcomes WHERE thread_id = ?1")?.execute([&thread_id.0])?;
    Ok(sender)
}

/// A sender's outcomes since `since`, oldest first.
pub fn for_sender(conn: &Connection, sender: &str, since: Millis) -> StoreResult<Vec<Outcome>> {
    let mut stmt = conn.prepare_cached(
        "SELECT thread_id, subject, suggested, decided, at FROM triage_outcomes
         WHERE sender = ?1 AND at >= ?2 ORDER BY at, thread_id",
    )?;
    let rows = stmt.query_map(params![sender, since], |r| {
        Ok(Outcome {
            thread_id: ThreadId(r.get(0)?),
            subject: r.get(1)?,
            suggested: r.get(2)?,
            decided: r.get(3)?,
            at: r.get(4)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}
