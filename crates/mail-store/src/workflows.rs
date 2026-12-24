//! Workflows (spec §14.13): the sets the user works through, what they
//! decided and how long it took, and the queries that find each set's
//! items in the account's mail and tasks.

use mail_domain::{Millis, system_labels};
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::error::StoreResult;

/// `workflow_meta` key: when the last triage set finished.
pub const TRIAGE_SINCE_KEY: &str = "triage_since";

const DAY_MS: Millis = 86_400_000;

/// A set as stored.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SetRow {
    pub id: i64,
    pub kind: String,
    pub day: String,
    pub items: Vec<String>,
    pub started_at: Millis,
    pub finished_at: Option<Millis>,
    /// Triage: which group each item came from (item key to group name),
    /// empty for sets without groups.
    pub groups: std::collections::BTreeMap<String, String>,
}

/// One decided item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecisionRow {
    pub item: String,
    pub decision: String,
    pub decided_at: Millis,
    pub millis: i64,
}

/// What a kind of workflow did on one day, for *Done today*.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct DaySummary {
    pub kind: String,
    pub sets_finished: u32,
    pub decisions: u32,
    pub millis: i64,
}

fn set_from_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<SetRow> {
    let items: String = r.get(3)?;
    Ok(SetRow {
        id: r.get(0)?,
        kind: r.get(1)?,
        day: r.get(2)?,
        items: serde_json::from_str(&items).unwrap_or_default(),
        started_at: r.get(4)?,
        finished_at: r.get(5)?,
        groups: r.get::<_, Option<String>>(6)?.and_then(|g| serde_json::from_str(&g).ok()).unwrap_or_default(),
    })
}

const SET_COLUMNS: &str = "id, kind, day, items_json, started_at, finished_at, groups_json";

/// The set of `kind` the user started on `day` and has not finished, if any.
pub fn open_set(conn: &Connection, kind: &str, day: &str) -> StoreResult<Option<SetRow>> {
    Ok(conn
        .prepare_cached(&format!(
            "SELECT {SET_COLUMNS} FROM workflow_sets
              WHERE kind = ?1 AND day = ?2 AND finished_at IS NULL ORDER BY id DESC LIMIT 1"
        ))?
        .query_row(params![kind, day], set_from_row)
        .optional()?)
}

pub fn get_set(conn: &Connection, id: i64) -> StoreResult<Option<SetRow>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {SET_COLUMNS} FROM workflow_sets WHERE id = ?1"))?
        .query_row([id], set_from_row)
        .optional()?)
}

pub fn create_set(tx: &Transaction<'_>, kind: &str, day: &str, items: &[String], now: Millis) -> StoreResult<i64> {
    tx.prepare_cached("INSERT INTO workflow_sets (kind, day, items_json, started_at) VALUES (?1, ?2, ?3, ?4)")?
        .execute(params![kind, day, serde_json::to_string(items)?, now])?;
    Ok(tx.last_insert_rowid())
}

/// Set the group of some of a set's items, keeping the others'.
pub fn set_groups<'a>(
    tx: &Transaction<'_>,
    set_id: i64,
    groups: impl IntoIterator<Item = (&'a str, &'a str)>,
) -> StoreResult<()> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(()) };
    let mut all = set.groups;
    for (item, group) in groups {
        all.insert(item.to_owned(), group.to_owned());
    }
    tx.prepare_cached("UPDATE workflow_sets SET groups_json = ?2 WHERE id = ?1")?
        .execute(params![set_id, serde_json::to_string(&all)?])?;
    Ok(())
}

pub fn decisions(conn: &Connection, set_id: i64) -> StoreResult<Vec<DecisionRow>> {
    let mut stmt = conn.prepare_cached(
        "SELECT item, decision, decided_at, millis FROM workflow_decisions WHERE set_id = ?1 ORDER BY decided_at",
    )?;
    let rows = stmt.query_map([set_id], |r| {
        Ok(DecisionRow { item: r.get(0)?, decision: r.get(1)?, decided_at: r.get(2)?, millis: r.get(3)? })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Record (or replace) the decision on one item.
pub fn decide(
    tx: &Transaction<'_>,
    set_id: i64,
    item: &str,
    decision: &str,
    now: Millis,
    millis: i64,
) -> StoreResult<()> {
    tx.prepare_cached(
        "INSERT INTO workflow_decisions (set_id, item, decision, decided_at, millis) VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT (set_id, item) DO UPDATE SET decision = excluded.decision,
           decided_at = excluded.decided_at, millis = excluded.millis",
    )?
    .execute(params![set_id, item, decision, now, millis.max(0)])?;
    Ok(())
}

/// Undo a decision: the item is undecided again, where it was in the set.
pub fn undecide(tx: &Transaction<'_>, set_id: i64, item: &str) -> StoreResult<bool> {
    Ok(tx
        .prepare_cached("DELETE FROM workflow_decisions WHERE set_id = ?1 AND item = ?2")?
        .execute(params![set_id, item])?
        > 0)
}

/// A set's items, in a new order.
pub fn set_items(tx: &Transaction<'_>, set_id: i64, items: &[String]) -> StoreResult<()> {
    tx.prepare_cached("UPDATE workflow_sets SET items_json = ?2 WHERE id = ?1")?
        .execute(params![set_id, serde_json::to_string(items)?])?;
    Ok(())
}

/// Skip an item: it moves to the end of the set.
pub fn skip(tx: &Transaction<'_>, set_id: i64, item: &str) -> StoreResult<()> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(()) };
    let mut items: Vec<String> = set.items.into_iter().filter(|i| i != item).collect();
    items.push(item.to_owned());
    tx.prepare_cached("UPDATE workflow_sets SET items_json = ?2 WHERE id = ?1")?
        .execute(params![set_id, serde_json::to_string(&items)?])?;
    Ok(())
}

/// Bring an item up next: it moves to just before the first undecided
/// item, so it is the one on screen. A decided item, or one not in the
/// set, stays where it is; false then.
pub fn bring_forward(tx: &Transaction<'_>, set_id: i64, item: &str) -> StoreResult<bool> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(false) };
    let decided: std::collections::HashSet<String> = decisions(tx, set_id)?.into_iter().map(|d| d.item).collect();
    if decided.contains(item) || !set.items.iter().any(|i| i == item) {
        return Ok(false);
    }
    let mut items: Vec<String> = set.items.into_iter().filter(|i| i != item).collect();
    let at = items.iter().position(|i| !decided.contains(i)).unwrap_or(items.len());
    items.insert(at, item.to_owned());
    tx.prepare_cached("UPDATE workflow_sets SET items_json = ?2 WHERE id = ?1")?
        .execute(params![set_id, serde_json::to_string(&items)?])?;
    Ok(true)
}

pub fn finish(tx: &Transaction<'_>, set_id: i64, now: Millis) -> StoreResult<()> {
    tx.prepare_cached("UPDATE workflow_sets SET finished_at = ?2 WHERE id = ?1 AND finished_at IS NULL")?
        .execute(params![set_id, now])?;
    Ok(())
}

pub fn meta(conn: &Connection, key: &str) -> StoreResult<Option<String>> {
    Ok(conn
        .prepare_cached("SELECT value FROM workflow_meta WHERE key = ?1")?
        .query_row([key], |r| r.get(0))
        .optional()?)
}

pub fn set_meta(tx: &Transaction<'_>, key: &str, value: &str) -> StoreResult<()> {
    tx.prepare_cached(
        "INSERT INTO workflow_meta (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
    )?
    .execute(params![key, value])?;
    Ok(())
}

/// Each kind's sets finished and decisions made on `day`.
pub fn day_summary(conn: &Connection, day: &str) -> StoreResult<Vec<DaySummary>> {
    let mut stmt = conn.prepare_cached(
        "SELECT s.kind,
                (SELECT COUNT(*) FROM workflow_sets f WHERE f.kind = s.kind AND f.day = ?1 AND f.finished_at IS NOT NULL),
                COUNT(d.item), COALESCE(SUM(d.millis), 0)
           FROM workflow_sets s LEFT JOIN workflow_decisions d ON d.set_id = s.id
          WHERE s.day = ?1
          GROUP BY s.kind ORDER BY s.kind",
    )?;
    let rows = stmt.query_map([day], |r| {
        Ok(DaySummary { kind: r.get(0)?, sets_finished: r.get(1)?, decisions: r.get(2)?, millis: r.get(3)? })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// The median time the user takes per decision in `kind` since `since`,
/// when there are at least `min_samples` to go on.
pub fn pace(conn: &Connection, kind: &str, since: Millis, min_samples: usize) -> StoreResult<Option<i64>> {
    let mut stmt = conn.prepare_cached(
        "SELECT d.millis FROM workflow_decisions d JOIN workflow_sets s ON s.id = d.set_id
          WHERE s.kind = ?1 AND d.decided_at >= ?2 AND d.millis > 0 ORDER BY d.millis",
    )?;
    let times: Vec<i64> = stmt.query_map(params![kind, since], |r| r.get(0))?.collect::<Result<_, _>>()?;
    if times.len() < min_samples.max(1) {
        return Ok(None);
    }
    Ok(Some(times[times.len() / 2]))
}

/// A conversation a workflow may hold: its latest message from someone else.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    pub thread_id: String,
    pub subject: String,
    pub from_name: Option<String>,
    pub from_email: Option<String>,
    pub at: Millis,
    /// From a person (Primary, or no category), not a service.
    pub person: bool,
    /// The latest message's Gmail id.
    pub message_id: String,
}

fn label_rowid(conn: &Connection, gmail_id: &str) -> StoreResult<i64> {
    Ok(conn
        .prepare_cached("SELECT id FROM labels WHERE gmail_id = ?1")?
        .query_row([gmail_id], |r| r.get(0))
        .optional()?
        .unwrap_or(-1))
}

/// Inbox conversations whose latest message is someone else's and arrived
/// at or after `since`; `asking`: only those from people whose latest
/// message asks something and that have no open task (Replies).
fn inbox_candidates(conn: &Connection, since: Millis, limit: u32) -> StoreResult<Vec<Candidate>> {
    Ok(inbox_rows(conn, "m.internal_date >= ?3", since, limit)?.into_iter().map(|(c, ..)| c).collect())
}

/// What came in since the user last looked (spec §14.13 amendment
/// 2026-11-18): Inbox conversations whose latest message is someone
/// else's, from `since`; and how many of them the triage job suggested
/// answering or making a task of. No new inference.
pub fn catch_up(conn: &Connection, since: Millis) -> StoreResult<(u32, u32)> {
    let new = inbox_candidates(conn, since, 5_000)?;
    let mut needs_you = 0;
    for c in &new {
        if suggestion(conn, &c.thread_id)?.is_some_and(|s| s.kind == "reply" || s.kind == "task") {
            needs_you += 1;
        }
    }
    Ok((new.len() as u32, needs_you))
}

/// One Inbox conversation as a candidate, if its latest message is
/// someone else's.
pub(crate) fn inbox_candidate(conn: &Connection, thread_id: &str) -> StoreResult<Option<Candidate>> {
    Ok(inbox_rows(conn, "t.gmail_id = ?3", thread_id, 1)?.into_iter().next().map(|(c, ..)| c))
}

/// Inbox conversations matching `filter` (on `?3`), newest first: each
/// with whether it asks something and whether it has an open task.
fn inbox_rows(
    conn: &Connection,
    filter: &str,
    arg: impl rusqlite::ToSql,
    limit: u32,
) -> StoreResult<Vec<(Candidate, bool, bool)>> {
    let inbox = label_rowid(conn, system_labels::INBOX)?;
    let personal = label_rowid(conn, "CATEGORY_PERSONAL")?;
    let mut stmt = conn.prepare_cached(&format!(
        "SELECT t.gmail_id, COALESCE(NULLIF(t.subject, ''), m.subject), m.from_name, m.from_email, m.internal_date,
                (EXISTS (SELECT 1 FROM thread_labels p WHERE p.thread_id = t.id AND p.label_id = ?2)
                 OR NOT EXISTS (SELECT 1 FROM thread_labels c JOIN labels l ON l.id = c.label_id
                                 WHERE c.thread_id = t.id AND l.gmail_id LIKE 'CATEGORY\\_%' ESCAPE '\\')) AS person,
                instr(m.snippet, '?') > 0 OR instr(m.subject, '?') > 0 AS asks,
                m.gmail_id,
                EXISTS (SELECT 1 FROM tasks k WHERE k.thread_id = t.gmail_id AND k.status = 'open') AS tasked
           FROM thread_labels i
           JOIN threads t ON t.id = i.thread_id
           JOIN messages m ON m.id = (SELECT id FROM messages WHERE thread_id = t.id AND is_draft = 0
                                       ORDER BY internal_date DESC, id DESC LIMIT 1)
          WHERE i.label_id = ?1 AND m.is_sent_by_me = 0 AND {filter}
          ORDER BY m.internal_date DESC
          LIMIT ?4"
    ))?;
    let rows = stmt.query_map(params![inbox, personal, arg, limit], |r| {
        Ok((
            Candidate {
                thread_id: r.get(0)?,
                subject: r.get(1)?,
                from_name: r.get(2)?,
                from_email: r.get(3)?,
                at: r.get(4)?,
                person: r.get(5)?,
                message_id: r.get(7)?,
            },
            r.get::<_, bool>(6)?,
            r.get::<_, bool>(8)?,
        ))
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Triage's set (spec §14.13): new conversations since `since`, people
/// first, newest first; then automated mail grouped by sender, the
/// sender with the newest mail first.
pub fn triage_candidates(conn: &Connection, since: Millis, limit: u32) -> StoreResult<Vec<Candidate>> {
    let all = inbox_candidates(conn, since, limit)?;
    let (people, automated): (Vec<Candidate>, Vec<Candidate>) = all.into_iter().partition(|c| c.person);
    let mut groups: Vec<(String, Vec<Candidate>)> = Vec::new();
    for c in automated {
        let sender = c.from_email.clone().unwrap_or_default().to_lowercase();
        match groups.iter_mut().find(|(s, _)| *s == sender) {
            Some((_, g)) => g.push(c),
            None => groups.push((sender, vec![c])),
        }
    }
    Ok(people.into_iter().chain(groups.into_iter().flat_map(|(_, g)| g)).collect())
}

/// Triage's set at `now` (spec §14.13): conversations whose reminder is
/// due first (*Remind me later*), then the new ones less those put off.
pub fn triage_set(conn: &Connection, since: Millis, now: Millis, limit: u32) -> StoreResult<Vec<Candidate>> {
    let due = crate::reminders::due(conn, now)?;
    Ok(due.iter().cloned().chain(triage_new(conn, since, now, limit, &due)?).collect())
}

/// `triage_candidates` less what is put off until later and what `due` holds.
pub fn triage_new(
    conn: &Connection,
    since: Millis,
    now: Millis,
    limit: u32,
    due: &[Candidate],
) -> StoreResult<Vec<Candidate>> {
    let hidden = crate::reminders::hidden(conn, now)?;
    Ok(triage_candidates(conn, since, limit)?
        .into_iter()
        .filter(|c| !hidden.contains(&c.thread_id) && !due.iter().any(|d| d.thread_id == c.thread_id))
        .collect())
}

/// Replies' set (spec §14.13): people's conversations in the Inbox from
/// the last `days` days that need the user's reply and have no open
/// task. Whether one needs a reply is Kaluta's read of it (its triage
/// suggestion's `needs_reply`, as the mail list's *Answer* group has it);
/// for a conversation not read yet, or changed since, a question mark in
/// the latest message's subject or preview.
pub fn replies_candidates(conn: &Connection, now: Millis, days: i64, limit: u32) -> StoreResult<Vec<Candidate>> {
    let mut out = Vec::new();
    for (c, asks, tasked) in inbox_rows(conn, "m.internal_date >= ?3", now - days * DAY_MS, limit)? {
        if !c.person || tasked {
            continue;
        }
        if suggestion(conn, &c.thread_id)?.map_or(asks, |s| s.needs_reply) {
            out.push(c);
        }
    }
    Ok(out)
}

/// An open task due on or before a day.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DueTask {
    pub id: i64,
    pub thread_id: String,
    pub title: String,
    pub due_day: String,
}

/// Tasks' set (spec §14.13): open tasks due on or before `today`, by
/// category in the account's order (one it no longer has after them),
/// those carried over from earlier days first within each.
pub fn tasks_due(conn: &Connection, today: &str) -> StoreResult<Vec<DueTask>> {
    let mut stmt = conn.prepare_cached(
        "SELECT t.id, t.thread_id, t.title, t.due_day FROM tasks t
          LEFT JOIN task_categories c ON c.name = t.category
          WHERE t.status = 'open' AND t.due_day IS NOT NULL AND t.due_day <= ?1
          ORDER BY c.position IS NULL, c.position, t.category COLLATE NOCASE, t.due_day, t.created_at, t.id",
    )?;
    let rows = stmt.query_map([today], |r| {
        Ok(DueTask { id: r.get(0)?, thread_id: r.get(1)?, title: r.get(2)?, due_day: r.get(3)? })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Open tasks due after `today` up to and including `until`.
pub fn tasks_due_later(conn: &Connection, today: &str, until: &str) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached(
            "SELECT COUNT(*) FROM tasks WHERE status = 'open' AND due_day IS NOT NULL AND due_day > ?1 AND due_day <= ?2",
        )?
        .query_row(params![today, until], |r| r.get(0))?)
}

/// Teach Kaluta's queue (spec §14.13): proposed rules (the learning run's
/// and the daily review's) and proposed facts.
pub fn teach_count(conn: &Connection) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached(
            "SELECT (SELECT COUNT(*) FROM guide_entries WHERE status = 'proposed')
                  + (SELECT COUNT(*) FROM analysis_proposals WHERE status = 'proposed')
                  + (SELECT COUNT(*) FROM routine_proposals WHERE status = 'proposed')",
        )?
        .query_row([], |r| r.get(0))?)
}

/// Each Teach Kaluta key's prefix and the proposed ones of its kind.
const TEACH_SOURCES: [(&str, &str); 5] = [
    ("routine", "SELECT id FROM routine_proposals WHERE status = 'proposed' ORDER BY id"),
    ("forward", "SELECT id FROM forward_rule_proposals WHERE status = 'proposed' ORDER BY id"),
    ("rule", "SELECT id FROM guide_entries WHERE status = 'proposed' ORDER BY id"),
    ("proposal", "SELECT id FROM analysis_proposals WHERE status = 'proposed' AND target = 'guide' ORDER BY id"),
    ("fact", "SELECT id FROM analysis_proposals WHERE status = 'proposed' AND target = 'fact' ORDER BY id"),
];

/// Teach Kaluta's items, grouped by kind: changes to the sorting routine
/// (`routine:<id>`), proposed forwarding rules (`forward:<id>`, spec
/// §14.15), proposed rules (`rule:<id>` from the learning run,
/// `proposal:<id>` from the daily review), then the daily review's
/// proposed facts (`fact:<id>`, also an analysis proposal). Facts merged
/// from a file that differ wait on the Facts page, not here.
pub fn teach_items(conn: &Connection) -> StoreResult<Vec<String>> {
    let mut out = Vec::new();
    for (prefix, sql) in TEACH_SOURCES {
        let mut stmt = conn.prepare_cached(sql)?;
        let ids: Vec<i64> = stmt.query_map([], |r| r.get(0))?.collect::<Result<_, _>>()?;
        out.extend(ids.into_iter().map(|id| format!("{prefix}:{id}")));
    }
    Ok(out)
}

/// Tasks finished outside the set (a reply sent in Triage, the task list)
/// are decided `elsewhere`, with no time spent: they show done and the set
/// moves past them. The number decided.
pub fn decide_done_elsewhere(tx: &Transaction, set_id: i64, now: Millis) -> StoreResult<usize> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(0) };
    let decided: Vec<String> = decisions(tx, set_id)?.into_iter().map(|d| d.item).collect();
    let mut open = tx.prepare_cached("SELECT status = 'open' FROM tasks WHERE id = ?1")?;
    let mut n = 0;
    for key in set.items.iter().filter(|k| !decided.contains(k)) {
        let Some(id) = key.strip_prefix("task:").and_then(|id| id.parse::<i64>().ok()) else { continue };
        let still_open = open.query_row([id], |r| r.get::<_, bool>(0)).optional()?.unwrap_or(false);
        if !still_open {
            decide(tx, set_id, key, "elsewhere", now, 0)?;
            n += 1;
        }
    }
    Ok(n)
}

/// Teach Kaluta's items decided outside the set (on the Writing Guide or
/// Facts page, or accepted as edited): no longer proposed, they are
/// decided `elsewhere`, with no time spent. The number decided.
pub fn decide_taught_elsewhere(tx: &Transaction, set_id: i64, now: Millis) -> StoreResult<usize> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(0) };
    let decided: Vec<String> = decisions(tx, set_id)?.into_iter().map(|d| d.item).collect();
    let mut waiting: Vec<String> = Vec::new();
    for (prefix, sql) in TEACH_SOURCES {
        let mut stmt = tx.prepare_cached(sql)?;
        let ids: Vec<i64> = stmt.query_map([], |r| r.get(0))?.collect::<Result<_, _>>()?;
        waiting.extend(ids.into_iter().map(|id| format!("{prefix}:{id}")));
    }
    let mut n = 0;
    for key in set.items.iter().filter(|k| !decided.contains(k) && !waiting.contains(k)) {
        decide(tx, set_id, key, "elsewhere", now, 0)?;
        n += 1;
    }
    Ok(n)
}

/// Conversations handled outside the set (Triage, Replies): out of the
/// Inbox, or answered (the latest message is the user's), in Gmail or
/// here, since the set was fixed. Decided `elsewhere`, with no time spent,
/// as for tasks. The number decided.
pub fn decide_handled_elsewhere(tx: &Transaction, set_id: i64, now: Millis) -> StoreResult<usize> {
    let Some(set) = get_set(tx, set_id)? else { return Ok(0) };
    let decided: Vec<String> = decisions(tx, set_id)?.into_iter().map(|d| d.item).collect();
    let inbox = label_rowid(tx, system_labels::INBOX)?;
    let mut waiting = tx.prepare_cached(
        "SELECT EXISTS (SELECT 1 FROM thread_labels i WHERE i.thread_id = t.id AND i.label_id = ?2)
                AND NOT COALESCE((SELECT m.is_sent_by_me FROM messages m WHERE m.thread_id = t.id AND m.is_draft = 0
                                   ORDER BY m.internal_date DESC, m.id DESC LIMIT 1), 0)
           FROM threads t WHERE t.gmail_id = ?1",
    )?;
    let mut n = 0;
    for key in set.items.iter().filter(|k| !decided.contains(k)) {
        let Some(thread) = key.strip_prefix("thread:") else { continue };
        let still = waiting.query_row(params![thread, inbox], |r| r.get::<_, bool>(0)).optional()?.unwrap_or(false);
        if !still {
            decide(tx, set_id, key, "elsewhere", now, 0)?;
            n += 1;
        }
    }
    Ok(n)
}

/// A triage suggestion as stored (spec §14.13).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SuggestionRow {
    pub thread_id: String,
    pub message_id: String,
    /// `reply`, `task`, `archive` or `leave`.
    pub kind: String,
    pub seconds: Option<u32>,
    pub reason: String,
    pub answers_json: String,
    pub task_json: Option<String>,
    pub agent: Option<String>,
    pub created_at: Millis,
    /// A long email's summary, else empty.
    pub summary: String,
    /// What kind of email it is (`newsletter`, `receipt`, …), else empty.
    pub category: String,
    /// The conversation needs a reply from the user, whatever the kind.
    pub needs_reply: bool,
    /// The different answers the user might give: `["Yes", "No"]`.
    pub options_json: String,
    /// Who wrote `answers_json`: `triage` or `writer`.
    pub answers_by: String,
}

/// Keep a suggestion, replacing the conversation's last.
pub fn save_suggestion(tx: &Transaction, s: &SuggestionRow) -> StoreResult<()> {
    tx.execute(
        "INSERT OR REPLACE INTO triage_suggestions
           (thread_id, message_id, kind, seconds, reason, answers_json, task_json, agent, created_at, summary,
            category, needs_reply, options_json, answers_by)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)",
        params![
            s.thread_id,
            s.message_id,
            s.kind,
            s.seconds,
            s.reason,
            s.answers_json,
            s.task_json,
            s.agent,
            s.created_at,
            s.summary,
            s.category,
            s.needs_reply,
            s.options_json,
            s.answers_by
        ],
    )?;
    Ok(())
}

/// The conversation's suggestion, if it is for the conversation as it is
/// now: its latest message is still the one suggested for.
pub fn suggestion(conn: &Connection, thread_id: &str) -> StoreResult<Option<SuggestionRow>> {
    Ok(conn
        .query_row(
            "SELECT s.thread_id, s.message_id, s.kind, s.seconds, s.reason, s.answers_json, s.task_json, s.agent,
                    s.created_at, s.summary, s.category, s.needs_reply, s.options_json, s.answers_by
               FROM triage_suggestions s
               JOIN threads t ON t.gmail_id = s.thread_id
               JOIN messages m ON m.id = (SELECT id FROM messages WHERE thread_id = t.id AND is_draft = 0
                                           ORDER BY internal_date DESC, id DESC LIMIT 1)
              WHERE s.thread_id = ?1 AND m.gmail_id = s.message_id",
            [thread_id],
            |r| {
                Ok(SuggestionRow {
                    thread_id: r.get(0)?,
                    message_id: r.get(1)?,
                    kind: r.get(2)?,
                    seconds: r.get(3)?,
                    reason: r.get(4)?,
                    answers_json: r.get(5)?,
                    task_json: r.get(6)?,
                    agent: r.get(7)?,
                    created_at: r.get(8)?,
                    summary: r.get(9)?,
                    category: r.get(10)?,
                    needs_reply: r.get(11)?,
                    options_json: r.get(12)?,
                    answers_by: r.get(13)?,
                })
            },
        )
        .optional()?)
}

/// Triage's next conversations to suggest for, in the set's order: new
/// since `since` (or reminded about), with no suggestion for their
/// latest message.
pub fn to_suggest(conn: &Connection, since: Millis, now: Millis, limit: usize) -> StoreResult<Vec<Candidate>> {
    let mut have = conn.prepare_cached("SELECT 1 FROM triage_suggestions WHERE thread_id = ?1 AND message_id = ?2")?;
    let mut out = Vec::new();
    for c in triage_set(conn, since, now, 500)? {
        if out.len() >= limit {
            break;
        }
        if !have.exists(params![c.thread_id, c.message_id])? {
            out.push(c);
        }
    }
    Ok(out)
}

/// A conversation that needs a reply and has options, with no whole
/// answers written for them yet (spec §14.13, ready answers).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ToAnswer {
    pub thread_id: String,
    /// The latest message, which the answers are for.
    pub message_id: String,
    /// `["Yes", "No"]`.
    pub options_json: String,
    /// Who the reply goes to.
    pub from_email: Option<String>,
    pub at: Millis,
}

/// The next conversations to write whole answers for, newest first: in the
/// Inbox, latest message since `since` and not the user's own, its
/// suggestion still for that message, needing a reply, with options, and
/// not yet answered by the writer (`answers_by` is still `triage`).
pub fn to_answer(conn: &Connection, since: Millis, limit: usize) -> StoreResult<Vec<ToAnswer>> {
    let inbox = label_rowid(conn, system_labels::INBOX)?;
    let mut stmt = conn.prepare_cached(
        "SELECT s.thread_id, s.message_id, s.options_json, m.from_email, m.internal_date
           FROM triage_suggestions s
           JOIN threads t ON t.gmail_id = s.thread_id
           JOIN messages m ON m.id = (SELECT id FROM messages WHERE thread_id = t.id AND is_draft = 0
                                       ORDER BY internal_date DESC, id DESC LIMIT 1)
          WHERE s.needs_reply = 1 AND s.options_json <> '[]' AND s.answers_by = 'triage'
            AND m.gmail_id = s.message_id AND m.is_sent_by_me = 0 AND m.internal_date >= ?1
            AND EXISTS (SELECT 1 FROM thread_labels i WHERE i.thread_id = t.id AND i.label_id = ?2)
          ORDER BY m.internal_date DESC
          LIMIT ?3",
    )?;
    let rows = stmt.query_map(params![since, inbox, limit as i64], |r| {
        Ok(ToAnswer {
            thread_id: r.get(0)?,
            message_id: r.get(1)?,
            options_json: r.get(2)?,
            from_email: r.get(3)?,
            at: r.get(4)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// The writer's whole answers for a conversation's latest message
/// (`answers_by` becomes `writer`), or, with `None`, that it wrote none
/// (`none`: the triage prompt's answers stay, and it is not asked again).
/// Nothing changes when a newer message arrived meanwhile.
pub fn save_answers(
    tx: &Transaction,
    thread_id: &str,
    message_id: &str,
    answers_json: Option<&str>,
) -> StoreResult<bool> {
    let n = match answers_json {
        Some(json) => tx.execute(
            "UPDATE triage_suggestions SET answers_json = ?3, answers_by = 'writer'
              WHERE thread_id = ?1 AND message_id = ?2",
            params![thread_id, message_id, json],
        )?,
        None => tx.execute(
            "UPDATE triage_suggestions SET answers_by = 'none' WHERE thread_id = ?1 AND message_id = ?2",
            params![thread_id, message_id],
        )?,
    };
    Ok(n > 0)
}

/// What a background job did on one day (spec §14.13).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JobDay {
    pub job: String,
    pub day: String,
    pub items: u32,
    pub last_run_at: Millis,
    pub last_error: Option<String>,
}

/// Items `job` has done on `day`.
pub fn job_items(conn: &Connection, job: &str, day: &str) -> StoreResult<u32> {
    Ok(conn
        .query_row("SELECT items FROM workflow_job_days WHERE job = ?1 AND day = ?2", params![job, day], |r| {
            r.get::<_, u32>(0)
        })
        .optional()?
        .unwrap_or(0))
}

/// Count `items` more for `job` on `day`, with how the attempt ended.
pub fn record_job(
    tx: &Transaction,
    job: &str,
    day: &str,
    items: u32,
    error: Option<&str>,
    now: Millis,
) -> StoreResult<()> {
    tx.execute(
        "INSERT INTO workflow_job_days (job, day, items, last_run_at, last_error) VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT (job, day) DO UPDATE SET items = items + excluded.items,
           last_run_at = excluded.last_run_at, last_error = excluded.last_error",
        params![job, day, items, now, error],
    )?;
    Ok(())
}

/// Every job's record for `day`.
pub fn job_days(conn: &Connection, day: &str) -> StoreResult<Vec<JobDay>> {
    let mut stmt = conn.prepare(
        "SELECT job, day, items, last_run_at, last_error FROM workflow_job_days WHERE day = ?1 ORDER BY job",
    )?;
    let rows = stmt.query_map(params![day], |r| {
        Ok(JobDay { job: r.get(0)?, day: r.get(1)?, items: r.get(2)?, last_run_at: r.get(3)?, last_error: r.get(4)? })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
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
        let dir = std::env::temp_dir().join(format!("kaluta-workflows-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        Store(dir, db)
    }

    #[test]
    fn catching_up_counts_what_came_in_and_what_kaluta_said_needs_the_user() {
        let Store(_, db) = &store("catch-up");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let (all, none_suggested) = db.read_blocking(|c| catch_up(c, 0)).unwrap();
        assert!(all > 2, "the demo's Inbox");
        assert_eq!(none_suggested, 0, "nothing suggested yet");
        assert_eq!(db.read_blocking(|c| catch_up(c, NOW + 1)).unwrap(), (0, 0), "nothing since now");
        let found = db.read_blocking(|c| triage_candidates(c, 0, 10)).unwrap();
        let suggest = |c: &Candidate, kind: &str| SuggestionRow {
            thread_id: c.thread_id.clone(),
            message_id: c.message_id.clone(),
            kind: kind.into(),
            seconds: None,
            reason: String::new(),
            answers_json: "[]".into(),
            task_json: None,
            agent: None,
            created_at: NOW,
            summary: String::new(),
            category: String::new(),
            needs_reply: kind == "reply",
            options_json: "[]".into(),
            answers_by: "triage".into(),
        };
        let rows = [suggest(&found[0], "reply"), suggest(&found[1], "task"), suggest(&found[2], "archive")];
        db.write_blocking(move |tx| rows.iter().try_for_each(|r| save_suggestion(tx, r))).unwrap();
        assert_eq!(db.read_blocking(|c| catch_up(c, 0)).unwrap(), (all, 2), "a reply and a task; not an archive");
    }

    fn keys(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| (*s).to_owned()).collect()
    }

    #[test]
    fn a_set_resumes_skips_to_the_end_and_finishes() {
        let Store(_, db) = &store("sets");
        let id = db
            .write_blocking(|tx| {
                create_set(tx, "triage", "2026-10-11", &keys(&["thread:a", "thread:b", "thread:c"]), NOW)
            })
            .unwrap();
        assert_eq!(db.read_blocking(move |c| open_set(c, "triage", "2026-10-11")).unwrap().unwrap().id, id);
        assert!(
            db.read_blocking(move |c| open_set(c, "triage", "2026-10-12")).unwrap().is_none(),
            "a new day, a new set"
        );

        db.write_blocking(move |tx| skip(tx, id, "thread:a")).unwrap();
        let set = db.read_blocking(move |c| get_set(c, id)).unwrap().unwrap();
        assert_eq!(set.items, keys(&["thread:b", "thread:c", "thread:a"]));

        db.write_blocking(move |tx| decide(tx, id, "thread:b", "archive", NOW + 1_000, 1_000)).unwrap();
        db.write_blocking(move |tx| decide(tx, id, "thread:b", "task", NOW + 2_000, 2_000)).unwrap();
        let d = db.read_blocking(move |c| decisions(c, id)).unwrap();
        assert_eq!((d.len(), d[0].decision.as_str()), (1, "task"), "deciding again replaces");
        assert!(db.write_blocking(move |tx| undecide(tx, id, "thread:b")).unwrap());
        assert!(db.read_blocking(move |c| decisions(c, id)).unwrap().is_empty());

        db.write_blocking(move |tx| finish(tx, id, NOW + 3_000)).unwrap();
        assert!(db.read_blocking(move |c| open_set(c, "triage", "2026-10-11")).unwrap().is_none());
    }

    #[test]
    fn an_item_brought_forward_is_up_next() {
        let Store(_, db) = &store("forward");
        let id = db
            .write_blocking(|tx| {
                create_set(tx, "tasks", "2026-10-11", &keys(&["task:1", "task:2", "task:3", "task:4"]), NOW)
            })
            .unwrap();
        db.write_blocking(move |tx| decide(tx, id, "task:1", "done", NOW, 1)).unwrap();
        // Before the first undecided (task:2), after what is decided.
        assert!(db.write_blocking(move |tx| bring_forward(tx, id, "task:4")).unwrap());
        let items = |db: &Db| db.read_blocking(move |c| get_set(c, id)).unwrap().unwrap().items;
        assert_eq!(items(db), keys(&["task:1", "task:4", "task:2", "task:3"]));
        // Decided, or not in the set: nothing moves.
        assert!(!db.write_blocking(move |tx| bring_forward(tx, id, "task:1")).unwrap());
        assert!(!db.write_blocking(move |tx| bring_forward(tx, id, "task:9")).unwrap());
        assert_eq!(items(db), keys(&["task:1", "task:4", "task:2", "task:3"]));
        // Already up next: stays.
        assert!(db.write_blocking(move |tx| bring_forward(tx, id, "task:4")).unwrap());
        assert_eq!(items(db), keys(&["task:1", "task:4", "task:2", "task:3"]));
    }

    #[test]
    fn the_day_summary_and_the_pace_come_from_decisions() {
        let Store(_, db) = &store("pace");
        let id = db
            .write_blocking(move |tx| {
                create_set(tx, "tasks", "2026-10-11", &keys(&["task:1", "task:2", "task:3"]), NOW)
            })
            .unwrap();
        for (i, ms) in [("task:1", 30_000), ("task:2", 90_000), ("task:3", 60_000)] {
            db.write_blocking(move |tx| decide(tx, id, i, "done", NOW, ms)).unwrap();
        }
        db.write_blocking(move |tx| finish(tx, id, NOW)).unwrap();
        let day = db.read_blocking(move |c| day_summary(c, "2026-10-11")).unwrap();
        assert_eq!(day, vec![DaySummary { kind: "tasks".into(), sets_finished: 1, decisions: 3, millis: 180_000 }]);
        assert_eq!(db.read_blocking(move |c| pace(c, "tasks", NOW - DAY_MS, 3)).unwrap(), Some(60_000));
        assert_eq!(db.read_blocking(move |c| pace(c, "tasks", NOW - DAY_MS, 4)).unwrap(), None, "too few to go on");
    }

    #[test]
    fn triage_puts_people_first_and_groups_automated_mail_by_sender() {
        let Store(_, db) = &store("triage");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let set = db.read_blocking(move |c| triage_candidates(c, NOW - DAY_MS, 500)).unwrap();
        assert!(!set.is_empty());
        let first_automated = set.iter().position(|c| !c.person).unwrap();
        assert!(set[..first_automated].iter().all(|c| c.person), "people first");
        assert!(set[first_automated..].iter().all(|c| !c.person));
        // Automated mail from one sender sits together.
        let senders: Vec<String> = set[first_automated..].iter().filter_map(|c| c.from_email.clone()).collect();
        let mut seen: Vec<&String> = Vec::new();
        for (i, s) in senders.iter().enumerate() {
            if seen.contains(&s) {
                assert_eq!(&senders[i - 1], s, "{senders:?}");
            }
            seen.push(s);
        }
        assert!(set.iter().all(|c| c.at >= NOW - DAY_MS));
        assert!(!set.iter().any(|c| c.thread_id == "demowf-ip"), "the user's own last word is not new mail");
    }

    #[test]
    fn replies_hold_peoples_questions_without_a_task() {
        let Store(_, db) = &store("replies");
        crate::demo_workflows::generate(db, NOW).unwrap();
        db.write_blocking(move |tx| {
            tx.execute(
                "INSERT INTO tasks (thread_id, title, category, source, created_at) VALUES ('demowf-renewal', 'x', 'Decide', 'you', 0)",
                [],
            )?;
            Ok(())
        })
        .unwrap();
        let ids: Vec<String> = db
            .read_blocking(move |c| replies_candidates(c, NOW, 14, 500))
            .unwrap()
            .into_iter()
            .map(|c| c.thread_id)
            .collect();
        assert!(ids.contains(&"demowf-board-prep".to_owned()), "{ids:?}");
        assert!(!ids.contains(&"demowf-renewal".to_owned()), "a task takes it to Tasks");
        assert!(!ids.contains(&"demowf-standup".to_owned()), "asks nothing");
        assert!(!ids.contains(&"demowf-outage".to_owned()), "not a person");
    }

    /// Kaluta's read of a conversation decides, where it has one: a
    /// request with no question mark is in, a question that needs no
    /// answer is out; the question mark stands in until it is read.
    #[test]
    fn replies_follow_what_kaluta_read() {
        let Store(_, db) = &store("replies-read");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let ids = || -> Vec<String> {
            db.read_blocking(move |c| replies_candidates(c, NOW, 14, 500))
                .unwrap()
                .into_iter()
                .map(|c| c.thread_id)
                .collect()
        };
        let before = ids();
        assert!(before.contains(&"demowf-board-prep".to_owned()), "a question mark, not read yet: {before:?}");
        assert!(!before.contains(&"demowf-intro".to_owned()), "no question mark, not read yet: {before:?}");
        db.write_blocking(move |tx| {
            for (thread, needs_reply) in [("demowf-board-prep", false), ("demowf-intro", true), ("demowf-outage", true)]
            {
                let c = inbox_candidate(tx, thread)?.expect("in the demo Inbox");
                save_suggestion(
                    tx,
                    &SuggestionRow {
                        thread_id: c.thread_id,
                        message_id: c.message_id,
                        kind: "leave".into(),
                        seconds: None,
                        reason: String::new(),
                        answers_json: "[]".into(),
                        task_json: None,
                        agent: None,
                        created_at: NOW,
                        summary: String::new(),
                        category: String::new(),
                        needs_reply,
                        options_json: "[]".into(),
                        answers_by: "triage".into(),
                    },
                )?;
            }
            Ok(())
        })
        .unwrap();
        let after = ids();
        assert!(after.contains(&"demowf-intro".to_owned()), "read as needing a reply: {after:?}");
        assert!(!after.contains(&"demowf-board-prep".to_owned()), "read as needing none: {after:?}");
        assert!(!after.contains(&"demowf-outage".to_owned()), "still not a person: {after:?}");
    }

    #[test]
    fn tasks_due_carry_over_first() {
        let Store(_, db) = &store("tasks");
        db.write_blocking(move |tx| {
            for (t, due) in [("a", "2026-10-11"), ("b", "2026-10-09"), ("c", "2026-10-13"), ("d", "2026-10-25")] {
                tx.execute(
                    "INSERT INTO tasks (thread_id, title, category, due_day, source, created_at) VALUES (?1, 'x', 'Admin', ?2, 'you', 0)",
                    params![t, due],
                )?;
            }
            Ok(())
        })
        .unwrap();
        let due: Vec<String> =
            db.read_blocking(move |c| tasks_due(c, "2026-10-11")).unwrap().into_iter().map(|t| t.thread_id).collect();
        assert_eq!(due, keys(&["b", "a"]));
        assert_eq!(db.read_blocking(move |c| tasks_due_later(c, "2026-10-11", "2026-10-17")).unwrap(), 1);
    }

    #[test]
    fn tasks_due_come_by_category_in_the_accounts_order() {
        let Store(_, db) = &store("task-categories");
        db.write_blocking(move |tx| {
            for (t, category, due) in [
                ("old-gone", "Gone", "2026-10-01"),
                ("follow", "Follow Up", "2026-10-11"),
                ("decide-new", "Decide", "2026-10-11"),
                ("decide-old", "Decide", "2026-10-02"),
                ("reply", "Reply", "2026-10-10"),
            ] {
                tx.execute(
                    "INSERT INTO tasks (thread_id, title, category, due_day, source, created_at) VALUES (?1, 'x', ?2, ?3, 'you', 0)",
                    params![t, category, due],
                )?;
            }
            Ok(())
        })
        .unwrap();
        let due: Vec<String> =
            db.read_blocking(move |c| tasks_due(c, "2026-10-11")).unwrap().into_iter().map(|t| t.thread_id).collect();
        // Reply, Decide, … Follow Up as the account orders them; a category
        // it no longer has comes last.
        assert_eq!(due, keys(&["reply", "decide-old", "decide-new", "follow", "old-gone"]));
    }

    #[test]
    fn a_jobs_items_add_up_per_day() {
        let s = store("jobs");
        let db = &s.1;
        db.write_blocking(|tx| {
            record_job(tx, "triage", "2026-10-11", 3, None, 1)?;
            record_job(tx, "triage", "2026-10-11", 2, Some("The agent stopped"), 2)?;
            record_job(tx, "triage", "2026-10-12", 1, None, 3)
        })
        .unwrap();
        assert_eq!(db.read_blocking(|c| job_items(c, "triage", "2026-10-11")).unwrap(), 5);
        assert_eq!(db.read_blocking(|c| job_items(c, "waiting", "2026-10-11")).unwrap(), 0);
        let days = db.read_blocking(|c| job_days(c, "2026-10-11")).unwrap();
        assert_eq!(days.len(), 1);
        assert_eq!((days[0].items, days[0].last_run_at), (5, 2));
        assert_eq!(days[0].last_error.as_deref(), Some("The agent stopped"));
    }

    #[test]
    fn a_conversation_is_answered_once_for_its_latest_message() {
        let Store(_, db) = &store("to-answer");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let since = NOW - DAY_MS;
        let all = db.read_blocking(move |c| to_suggest(c, since, NOW, 500)).unwrap();
        let (needs, fyi) = (all[0].clone(), all[1].clone());
        for (c, needs_reply, options) in [(&needs, true, r#"["Yes","No"]"#), (&fyi, false, "[]")] {
            let row = SuggestionRow {
                thread_id: c.thread_id.clone(),
                message_id: c.message_id.clone(),
                kind: "leave".into(),
                seconds: None,
                reason: String::new(),
                answers_json: "[]".into(),
                task_json: None,
                agent: None,
                created_at: NOW,
                summary: String::new(),
                category: String::new(),
                needs_reply,
                options_json: options.into(),
                answers_by: "triage".into(),
            };
            db.write_blocking(move |tx| save_suggestion(tx, &row)).unwrap();
        }
        let queue = db.read_blocking(move |c| to_answer(c, since, 50)).unwrap();
        assert_eq!(queue.iter().map(|a| a.thread_id.as_str()).collect::<Vec<_>>(), [needs.thread_id.as_str()]);
        assert_eq!(queue[0].options_json, r#"["Yes","No"]"#);
        assert!(db.read_blocking(move |c| to_answer(c, NOW + 1, 50)).unwrap().is_empty(), "too old");

        // Written: not asked again, and the suggestion says who wrote them.
        let (t, m) = (needs.thread_id.clone(), needs.message_id.clone());
        let json = r#"[{"label":"Yes","text":"Yes."}]"#;
        assert!(db.write_blocking(move |tx| save_answers(tx, &t, &m, Some(json))).unwrap());
        assert!(db.read_blocking(move |c| to_answer(c, since, 50)).unwrap().is_empty());
        let t = needs.thread_id.clone();
        let kept = db.read_blocking(move |c| suggestion(c, &t)).unwrap().unwrap();
        assert_eq!((kept.answers_by.as_str(), kept.answers_json.as_str()), ("writer", json));
        // For a message that is no longer the latest: nothing changes.
        let t = needs.thread_id.clone();
        assert!(!db.write_blocking(move |tx| save_answers(tx, &t, "older", None)).unwrap());
    }

    #[test]
    fn a_suggestion_counts_until_the_conversation_changes() {
        let Store(_, db) = &store("suggestions");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let since = NOW - DAY_MS;
        let all = db.read_blocking(move |c| to_suggest(c, since, NOW, 500)).unwrap();
        let first = all[0].clone();
        let row = SuggestionRow {
            thread_id: first.thread_id.clone(),
            message_id: first.message_id.clone(),
            kind: "reply".into(),
            seconds: Some(20),
            reason: "They ask for a time.".into(),
            answers_json: "[]".into(),
            task_json: None,
            agent: Some("claude-code".into()),
            created_at: NOW,
            summary: String::new(),
            category: String::new(),
            needs_reply: true,
            options_json: r#"["Yes","No"]"#.into(),
            answers_by: "triage".into(),
        };
        db.write_blocking(move |tx| save_suggestion(tx, &row)).unwrap();
        let left = db.read_blocking(move |c| to_suggest(c, since, NOW, 500)).unwrap();
        assert_eq!(left.len(), all.len() - 1);
        assert!(!left.iter().any(|c| c.thread_id == first.thread_id));
        let thread = first.thread_id.clone();
        let kept = db.read_blocking(move |c| suggestion(c, &thread)).unwrap().unwrap();
        assert_eq!(
            (kept.kind.as_str(), kept.needs_reply, kept.options_json.as_str()),
            ("reply", true, r#"["Yes","No"]"#)
        );

        // A newer message: the suggestion no longer counts.
        let thread = first.thread_id.clone();
        db.write_blocking(move |tx| {
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, from_email, subject, date, internal_date)
                 SELECT id, 'newer', 'ann@example.com', 'Re', ?2, ?2 FROM threads WHERE gmail_id = ?1",
                params![thread, NOW],
            )?;
            Ok(())
        })
        .unwrap();
        let thread = first.thread_id.clone();
        assert!(db.read_blocking(move |c| suggestion(c, &thread)).unwrap().is_none());
        // …and its answers are not written: they would answer the old one.
        let (thread, message) = (first.thread_id.clone(), first.message_id.clone());
        let answering = db.read_blocking(move |c| to_answer(c, 0, 50)).unwrap();
        assert!(!answering.iter().any(|a| a.thread_id == thread && a.message_id == message));
        let again = db.read_blocking(move |c| to_suggest(c, since, NOW, 500)).unwrap();
        assert!(again.iter().any(|c| c.thread_id == first.thread_id && c.message_id == "newer"));
    }

    #[test]
    fn teach_kaluta_holds_proposals_by_kind_and_lets_go_of_those_decided_elsewhere() {
        let Store(_, db) = &store("teach");
        db.write_blocking(|tx| {
            tx.execute(
                "INSERT INTO routine_proposals (op, statement, rule, match_key, status, created_at, updated_at)
                 VALUES ('leave_alone', 'Leave mail from a@example.com', 'a', 'a', 'proposed', 0, 0)",
                [],
            )?;
            tx.execute(
                "INSERT INTO guide_entries (category, kind, statement, norm, status, source, created_at, updated_at)
                 VALUES ('C8', 'rule', 'Never write circle back', 'never write circle back', 'proposed', 'learned', 0, 0)",
                [],
            )?;
            for (target, key) in [("fact", "f"), ("guide", "g"), ("guide", "w")] {
                tx.execute(
                    "INSERT INTO analysis_proposals (target, op, category, match_key, status, created_at, updated_at)
                     VALUES (?1, 'add', 'A1', ?2, ?3, 0, 0)",
                    params![target, key, if key == "w" { "watching" } else { "proposed" }],
                )?;
            }
            Ok(())
        })
        .unwrap();
        let items = db.read_blocking(teach_items).unwrap();
        assert_eq!(items, keys(&["routine:1", "rule:1", "proposal:2", "fact:1"]), "watching ones wait for more");
        assert_eq!(db.read_blocking(teach_count).unwrap(), 4);
        let set = db.write_blocking(move |tx| create_set(tx, "teach", "2026-10-12", &items, NOW)).unwrap();
        assert_eq!(db.write_blocking(move |tx| decide_taught_elsewhere(tx, set, NOW)).unwrap(), 0);
        // Accepted on the Writing Guide page meanwhile.
        db.write_blocking(|tx| {
            tx.execute("UPDATE analysis_proposals SET status = 'accepted' WHERE id = 2", [])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.write_blocking(move |tx| decide_taught_elsewhere(tx, set, NOW)).unwrap(), 1);
        let d = db.read_blocking(move |c| decisions(c, set)).unwrap();
        assert_eq!((d[0].item.as_str(), d[0].decision.as_str()), ("proposal:2", "elsewhere"));
    }

    #[test]
    fn conversations_answered_or_archived_elsewhere_leave_the_set() {
        let Store(_, db) = &store("handled");
        crate::demo_workflows::generate(db, NOW).unwrap();
        let items =
            keys(&["thread:demowf-board-prep", "thread:demowf-renewal", "thread:demowf-standup", "thread:gone"]);
        let set = db.write_blocking(move |tx| create_set(tx, "triage", "2026-10-12", &items, NOW)).unwrap();
        assert_eq!(
            db.write_blocking(move |tx| decide_handled_elsewhere(tx, set, NOW)).unwrap(),
            1,
            "only the deleted one"
        );
        // Answered in Gmail; archived in Gmail.
        db.write_blocking(move |tx| {
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, from_email, subject, date, internal_date, is_sent_by_me)
                 SELECT id, 'my-reply', 'me@example.com', 'Re', ?1, ?1, 1 FROM threads WHERE gmail_id = 'demowf-board-prep'",
                [NOW],
            )?;
            let inbox = label_rowid(tx, system_labels::INBOX)?;
            tx.execute(
                "DELETE FROM thread_labels WHERE label_id = ?1
                   AND thread_id = (SELECT id FROM threads WHERE gmail_id = 'demowf-renewal')",
                [inbox],
            )?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.write_blocking(move |tx| decide_handled_elsewhere(tx, set, NOW)).unwrap(), 2);
        let d = db.read_blocking(move |c| decisions(c, set)).unwrap();
        assert!(d.iter().all(|d| d.decision == "elsewhere" && d.millis == 0));
        assert!(!d.iter().any(|d| d.item == "thread:demowf-standup"), "still waiting in the Inbox");
        assert_eq!(db.write_blocking(move |tx| decide_handled_elsewhere(tx, set, NOW)).unwrap(), 0, "once");
    }

    #[test]
    fn tasks_finished_elsewhere_are_decided_with_no_time() {
        let Store(_, db) = &store("elsewhere");
        let (a, b) = db
            .write_blocking(|tx| {
                for t in ["a", "b"] {
                    tx.execute(
                        "INSERT INTO tasks (thread_id, title, category, source, created_at) VALUES (?1, ?1, 'Reply', 'you', 0)",
                        [t],
                    )?;
                }
                Ok((1i64, 2i64))
            })
            .unwrap();
        let items = vec![format!("task:{a}"), format!("task:{b}"), "task:99".into()];
        let set = db.write_blocking(move |tx| create_set(tx, "tasks", "2026-10-12", &items, NOW)).unwrap();
        db.write_blocking(move |tx| {
            tx.execute("UPDATE tasks SET status = 'done' WHERE id = ?1", [b])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.write_blocking(move |tx| decide_done_elsewhere(tx, set, NOW)).unwrap(), 2, "done, and deleted");
        let d = db.read_blocking(move |c| decisions(c, set)).unwrap();
        assert!(d.iter().all(|d| d.decision == "elsewhere" && d.millis == 0));
        assert!(!d.iter().any(|d| d.item == format!("task:{a}")), "an open task stays to decide");
        assert_eq!(db.write_blocking(move |tx| decide_done_elsewhere(tx, set, NOW)).unwrap(), 0, "once");
    }
}
