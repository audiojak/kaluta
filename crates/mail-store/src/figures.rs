//! Figures over time (ADR 0029): one row per day the app was opened,
//! holding counts and durations only. A day is *opened* at its first
//! look (what stood then is kept beside the workflow settings) and its
//! row is written once, at the first look of a later day. A day the app
//! was not opened has no row.

use mail_domain::{Millis, system_labels};
use rusqlite::{Connection, OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};

use crate::error::StoreResult;
use crate::workflows::{meta, set_meta};

/// `workflow_meta` key: the day now open, as JSON.
const OPEN_KEY: &str = "figures_open";

/// What stood at a day's first look.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Opening {
    /// The local day, `YYYY-MM-DD`.
    pub day: String,
    /// When the first look was.
    pub opened_at: Millis,
    pub estimate_secs: i64,
    /// Emails in the Inbox.
    pub carried: i64,
    pub owed: i64,
    pub oldest_owed_secs: Option<i64>,
    pub waiting: i64,
    /// The Inbox when it was last counted that day.
    pub inbox_last: i64,
}

/// One day, as kept.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DayRow {
    pub day: String,
    pub estimate_secs: i64,
    pub spent_secs: i64,
    pub arrived: i64,
    pub cleared: i64,
    pub carried: i64,
    pub owed: i64,
    pub oldest_owed_secs: Option<i64>,
    pub waiting: i64,
}

/// The day now open, if any.
pub fn opening(conn: &Connection) -> StoreResult<Option<Opening>> {
    Ok(meta(conn, OPEN_KEY)?.and_then(|v| serde_json::from_str(&v).ok()))
}

/// Open a day: what stands now is kept until the day's row is written.
pub fn open_day(tx: &Transaction<'_>, opening: &Opening) -> StoreResult<()> {
    set_meta(tx, OPEN_KEY, &serde_json::to_string(opening).unwrap_or_default())
}

/// The Inbox was counted again on the open day; a no-op when unchanged.
pub fn note_inbox(tx: &Transaction<'_>, inbox: i64) -> StoreResult<()> {
    if let Some(mut open) = opening(tx)?
        && open.inbox_last != inbox
    {
        open.inbox_last = inbox;
        open_day(tx, &open)?;
    }
    Ok(())
}

/// What the workflow decisions made in `[start, end)` took, in seconds.
pub fn spent_secs(conn: &Connection, start: Millis, end: Millis) -> StoreResult<i64> {
    let ms: i64 = conn
        .prepare_cached(
            "SELECT COALESCE(SUM(millis), 0) FROM workflow_decisions WHERE decided_at >= ?1 AND decided_at < ?2",
        )?
        .query_row(params![start, end], |r| r.get(0))?;
    Ok((ms + 500) / 1000)
}

/// Emails that arrived in `[start, end)`: not the user's own, not drafts,
/// not Spam.
pub fn arrived(conn: &Connection, start: Millis, end: Millis) -> StoreResult<i64> {
    let n: i64 = conn
        .prepare_cached(
            "SELECT COUNT(*) FROM messages m
              WHERE m.internal_date >= ?1 AND m.internal_date < ?2 AND m.is_sent_by_me = 0 AND m.is_draft = 0
                AND m.gmail_id NOT LIKE ?4
                AND m.id NOT IN (SELECT message_id FROM message_labels
                                  WHERE label_id = (SELECT id FROM labels WHERE gmail_id = ?3))",
        )?
        .query_row(params![start, end, system_labels::SPAM, format!("{}%", crate::write::LOCAL_PREFIX)], |r| {
            r.get(0)
        })?;
    Ok(n)
}

/// Emails that left the Inbox since the day's first look: what was there
/// and what has come since (up to `end`), less what is there now.
/// Approximate (mail that never reached the Inbox counts as cleared, and
/// what was cleared before the first look is not seen), and never
/// negative.
pub fn cleared(conn: &Connection, open: &Opening, end: Millis) -> StoreResult<i64> {
    Ok((open.carried + arrived(conn, open.opened_at, end)? - open.inbox_last).max(0))
}

/// Write the open day's row, the day having ended (`[start, end)` is that
/// day), and forget the opening. The first row of a day stands.
pub fn close_day(tx: &Transaction<'_>, open: &Opening, start: Millis, end: Millis) -> StoreResult<()> {
    let came = arrived(tx, start, end)?;
    tx.prepare_cached(
        "INSERT OR IGNORE INTO daily_figures
           (day, estimate_secs, spent_secs, arrived, cleared, carried, owed, oldest_owed_secs, waiting)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
    )?
    .execute(params![
        open.day,
        open.estimate_secs,
        spent_secs(tx, start, end)?,
        came,
        cleared(tx, open, end)?,
        open.carried,
        open.owed,
        open.oldest_owed_secs,
        open.waiting
    ])?;
    tx.prepare_cached("DELETE FROM workflow_meta WHERE key = ?1")?.execute([OPEN_KEY])?;
    Ok(())
}

/// Write a day's row as given (the demo's history).
pub fn put_row(tx: &Transaction<'_>, r: &DayRow) -> StoreResult<()> {
    tx.prepare_cached(
        "INSERT OR REPLACE INTO daily_figures
           (day, estimate_secs, spent_secs, arrived, cleared, carried, owed, oldest_owed_secs, waiting)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
    )?
    .execute(params![
        r.day,
        r.estimate_secs,
        r.spent_secs,
        r.arrived,
        r.cleared,
        r.carried,
        r.owed,
        r.oldest_owed_secs,
        r.waiting
    ])?;
    Ok(())
}

/// The rows from `since` (`YYYY-MM-DD`) on, oldest first.
pub fn rows(conn: &Connection, since: &str) -> StoreResult<Vec<DayRow>> {
    let mut stmt = conn.prepare_cached(
        "SELECT day, estimate_secs, spent_secs, arrived, cleared, carried, owed, oldest_owed_secs, waiting
           FROM daily_figures WHERE day >= ?1 ORDER BY day",
    )?;
    let rows = stmt.query_map([since], |r| {
        Ok(DayRow {
            day: r.get(0)?,
            estimate_secs: r.get(1)?,
            spent_secs: r.get(2)?,
            arrived: r.get(3)?,
            cleared: r.get(4)?,
            carried: r.get(5)?,
            owed: r.get(6)?,
            oldest_owed_secs: r.get(7)?,
            waiting: r.get(8)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// How many days are kept.
pub fn days_kept(conn: &Connection) -> StoreResult<u32> {
    Ok(conn.prepare_cached("SELECT COUNT(*) FROM daily_figures")?.query_row([], |r| r.get(0))?)
}

/// A Triage decision made while Kaluta had a suggestion.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Decided {
    pub thread_id: String,
    pub sender: String,
    pub subject: String,
    pub suggested: String,
    pub decided: String,
    pub at: Millis,
}

/// Triage decisions in `[start, end)` that had a suggestion, newest first.
pub fn decided(conn: &Connection, start: Millis, end: Millis, limit: u32) -> StoreResult<Vec<Decided>> {
    let mut stmt = conn.prepare_cached(
        "SELECT thread_id, sender, subject, suggested, decided, at FROM triage_outcomes
          WHERE at >= ?1 AND at < ?2 ORDER BY at DESC, thread_id LIMIT ?3",
    )?;
    let rows = stmt.query_map(params![start, end, limit], |r| {
        Ok(Decided {
            thread_id: r.get(0)?,
            sender: r.get(1)?,
            subject: r.get(2)?,
            suggested: r.get(3)?,
            decided: r.get(4)?,
            at: r.get(5)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Of the Triage decisions in `[start, end)` that had a suggestion: how
/// many took it, and how many there were.
pub fn suggestions_taken(conn: &Connection, start: Millis, end: Millis) -> StoreResult<(u32, u32)> {
    Ok(conn
        .prepare_cached(
            "SELECT COALESCE(SUM(suggested = decided), 0), COUNT(*) FROM triage_outcomes WHERE at >= ?1 AND at < ?2",
        )?
        .query_row(params![start, end], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?
        .unwrap_or((0, 0)))
}

/// Of Kaluta's drafts sent in `[start, end)` (by when they were matched
/// with what was sent): how many went as written (`distance` at most
/// `as_written`), and how many there were.
pub fn drafts_as_written(conn: &Connection, start: Millis, end: Millis, as_written: f64) -> StoreResult<(u32, u32)> {
    Ok(conn
        .prepare_cached(
            "SELECT COALESCE(SUM(distance <= ?3), 0), COUNT(*) FROM ai_compositions
              WHERE distance IS NOT NULL AND updated_at >= ?1 AND updated_at < ?2",
        )?
        .query_row(params![start, end, as_written], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?
        .unwrap_or((0, 0)))
}
