//! The daily review's runs and Analysis settings (spec §14.10): one run
//! per account per calendar day, or on demand, comparing matched AI
//! compositions in batches. Recorded batch by batch, like learning runs,
//! so a run survives quitting.

use mail_domain::Millis;
use rusqlite::{Connection, OptionalExtension, Row, Transaction, params};

use crate::error::StoreResult;

/// A pair whose sent text is this close to the AI's was sent as written.
pub const UNCHANGED: f64 = 0.05;

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct RunRow {
    pub id: i64,
    /// The local calendar day, YYYY-MM-DD.
    pub day: String,
    /// `daily` or `manual`.
    pub trigger: String,
    /// `running`, `paused`, `done`, `cancelled`, `failed`.
    pub status: String,
    pub agent: Option<String>,
    pub error: Option<String>,
    pub matched: i64,
    pub unmatched: i64,
    pub unchanged: i64,
    pub batch_size: i64,
    /// Pairs to compare, and compared so far.
    pub total: i64,
    pub done: i64,
    pub timed_batches: i64,
    pub timed_ms: i64,
    pub started_at: Millis,
    pub finished_at: Option<Millis>,
}

const COLUMNS: &str = "id, day, trigger, status, agent, error, matched, unmatched, unchanged, batch_size, total, done, \
                       timed_batches, timed_ms, started_at, finished_at";

fn run(r: &Row<'_>) -> rusqlite::Result<RunRow> {
    Ok(RunRow {
        id: r.get(0)?,
        day: r.get(1)?,
        trigger: r.get(2)?,
        status: r.get(3)?,
        agent: r.get(4)?,
        error: r.get(5)?,
        matched: r.get(6)?,
        unmatched: r.get(7)?,
        unchanged: r.get(8)?,
        batch_size: r.get(9)?,
        total: r.get(10)?,
        done: r.get(11)?,
        timed_batches: r.get(12)?,
        timed_ms: r.get(13)?,
        started_at: r.get(14)?,
        finished_at: r.get(15)?,
    })
}

/// What a new run starts with.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewRun<'a> {
    pub day: &'a str,
    pub trigger: &'a str,
    pub agent: Option<&'a str>,
    pub matched: i64,
    pub unmatched: i64,
    pub unchanged: i64,
    /// Compositions to compare, in order.
    pub pairs: &'a [i64],
    pub batch_size: usize,
}

pub fn create_run(tx: &Transaction<'_>, new: &NewRun<'_>, now: Millis) -> StoreResult<i64> {
    let size = new.batch_size.max(1);
    tx.prepare_cached(
        "INSERT INTO analysis_runs (day, trigger, status, agent, matched, unmatched, unchanged, batch_size, total,
           started_at)
         VALUES (?1, ?2, 'running', ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
    )?
    .execute(params![
        new.day,
        new.trigger,
        new.agent,
        new.matched,
        new.unmatched,
        new.unchanged,
        size as i64,
        new.pairs.len() as i64,
        now
    ])?;
    let id = tx.last_insert_rowid();
    let mut insert = tx.prepare_cached(
        "INSERT OR IGNORE INTO analysis_run_pairs (run_id, composition_id, batch) VALUES (?1, ?2, ?3)",
    )?;
    for (i, pair) in new.pairs.iter().enumerate() {
        insert.execute(params![id, pair, (i / size) as i64])?;
    }
    Ok(id)
}

pub fn get_run(conn: &Connection, id: i64) -> StoreResult<Option<RunRow>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {COLUMNS} FROM analysis_runs WHERE id = ?1"))?
        .query_row([id], run)
        .optional()?)
}

/// The run in progress (running or paused), if any: one at a time.
pub fn active_run(conn: &Connection) -> StoreResult<Option<RunRow>> {
    Ok(conn
        .prepare_cached(&format!(
            "SELECT {COLUMNS} FROM analysis_runs WHERE status IN ('running', 'paused') ORDER BY id DESC LIMIT 1"
        ))?
        .query_row([], run)
        .optional()?)
}

/// The latest run, whatever its state.
pub fn latest_run(conn: &Connection) -> StoreResult<Option<RunRow>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {COLUMNS} FROM analysis_runs ORDER BY id DESC LIMIT 1"))?
        .query_row([], run)
        .optional()?)
}

/// Whether a daily run was made for `day` (whatever became of it).
pub fn ran_on(conn: &Connection, day: &str) -> StoreResult<bool> {
    Ok(conn
        .prepare_cached("SELECT EXISTS (SELECT 1 FROM analysis_runs WHERE day = ?1 AND trigger = 'daily')")?
        .query_row([day], |r| r.get(0))?)
}

/// The next batch not yet compared: its number and compositions.
pub fn next_batch(conn: &Connection, run_id: i64) -> StoreResult<Option<(i64, Vec<i64>)>> {
    let batch: Option<i64> = conn
        .prepare_cached("SELECT MIN(batch) FROM analysis_run_pairs WHERE run_id = ?1 AND NOT done")?
        .query_row([run_id], |r| r.get(0))?;
    let Some(batch) = batch else { return Ok(None) };
    let ids = conn
        .prepare_cached(
            "SELECT composition_id FROM analysis_run_pairs WHERE run_id = ?1 AND batch = ?2 ORDER BY composition_id",
        )?
        .query_map(params![run_id, batch], |r| r.get(0))?
        .collect::<Result<Vec<i64>, _>>()?;
    Ok(Some((batch, ids)))
}

/// A batch was compared: its matched compositions are reviewed (one never
/// sent keeps its status: it is counted as discarded or unmatched), and
/// the run counts it; `elapsed_ms` is how long the agent took, when it was
/// asked.
pub fn finish_batch(
    tx: &Transaction<'_>,
    run_id: i64,
    batch: i64,
    elapsed_ms: Option<i64>,
    now: Millis,
) -> StoreResult<()> {
    if let Some(ms) = elapsed_ms {
        tx.prepare_cached(
            "UPDATE analysis_runs SET timed_batches = timed_batches + 1, timed_ms = timed_ms + ?2 WHERE id = ?1",
        )?
        .execute(params![run_id, ms.max(0)])?;
    }
    tx.prepare_cached(
        "UPDATE ai_compositions SET status = 'reviewed', reviewed_at = ?3, updated_at = ?3
         WHERE status = 'matched'
           AND id IN (SELECT composition_id FROM analysis_run_pairs WHERE run_id = ?1 AND batch = ?2)",
    )?
    .execute(params![run_id, batch, now])?;
    tx.prepare_cached("UPDATE analysis_run_pairs SET done = 1 WHERE run_id = ?1 AND batch = ?2")?
        .execute(params![run_id, batch])?;
    tx.prepare_cached(
        "UPDATE analysis_runs SET done = (SELECT COUNT(*) FROM analysis_run_pairs WHERE run_id = ?1 AND done)
         WHERE id = ?1",
    )?
    .execute([run_id])?;
    Ok(())
}

pub fn set_run_status(
    tx: &Transaction<'_>,
    run_id: i64,
    status: &str,
    error: Option<&str>,
    now: Millis,
) -> StoreResult<()> {
    let finished = matches!(status, "done" | "cancelled" | "failed").then_some(now);
    tx.prepare_cached("UPDATE analysis_runs SET status = ?2, error = ?3, finished_at = ?4 WHERE id = ?1")?
        .execute(params![run_id, status, error, finished])?;
    Ok(())
}

/// Give a stopped run's pairs not compared back to the next review.
pub fn release_pairs(tx: &Transaction<'_>, run_id: i64) -> StoreResult<()> {
    tx.prepare_cached("DELETE FROM analysis_run_pairs WHERE run_id = ?1 AND NOT done")?.execute([run_id])?;
    Ok(())
}

/// Pairs taken by runs made for `day`: what counts against the day's cap.
pub fn pairs_taken_on(conn: &Connection, day: &str) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached(
            "SELECT COUNT(*) FROM analysis_run_pairs p JOIN analysis_runs r ON r.id = p.run_id WHERE r.day = ?1",
        )?
        .query_row([day], |r| r.get(0))?)
}

/// Matched pairs the user changed, oldest first: what a run compares. At
/// most `limit` (the cost cap); the rest wait for the next day. A draft
/// the user directed and never sent (discarded, or given up on) is
/// compared too, for what they told Kaluta alone (spec §14.10, amended
/// 2026-12-01).
pub fn pairs_to_compare(conn: &Connection, limit: u32) -> StoreResult<Vec<i64>> {
    Ok(conn
        .prepare_cached(&format!(
            "SELECT id FROM ai_compositions
             WHERE ((status = 'matched' AND (distance > ?1 OR {DIRECTED}))
                 OR (status IN ('unmatched', 'discarded') AND {DIRECTED} AND ai_text IS NOT NULL))
             AND id NOT IN (SELECT composition_id FROM analysis_run_pairs)
             ORDER BY created_at, id LIMIT ?2"
        ))?
        .query_map(params![UNCHANGED, limit], |r| r.get(0))?
        .collect::<Result<_, _>>()?)
}

/// A composition the user directed: what they told Kaluta says more than
/// "write it" (spec §14.13), so it is evidence even when the draft was
/// sent as written.
const DIRECTED: &str = "LOWER(TRIM(instruction)) NOT IN ('', 'write a reply', 'write this message')";

/// Of `ids`, the compositions sent as written (a directed one is compared
/// all the same, and counts for what applied when it is).
pub fn unchanged_among(conn: &Connection, ids: &[i64]) -> StoreResult<Vec<i64>> {
    let mut stmt = conn.prepare_cached("SELECT distance <= ?2 FROM ai_compositions WHERE id = ?1")?;
    let mut out = Vec::new();
    for id in ids {
        if stmt.query_row(params![id, UNCHANGED], |r| r.get::<_, Option<bool>>(0)).optional()?.flatten() == Some(true) {
            out.push(*id);
        }
    }
    Ok(out)
}

/// Matched pairs sent as written with no direction: they need no agent.
pub fn unchanged_pairs(conn: &Connection) -> StoreResult<Vec<i64>> {
    Ok(conn
        .prepare_cached(&format!(
            "SELECT id FROM ai_compositions WHERE status = 'matched' AND distance <= ?1 AND NOT {DIRECTED}
             ORDER BY created_at, id"
        ))?
        .query_map([UNCHANGED], |r| r.get(0))?
        .collect::<Result<_, _>>()?)
}

/// Mark compositions reviewed without comparing them.
pub fn mark_reviewed(tx: &Transaction<'_>, ids: &[i64], now: Millis) -> StoreResult<()> {
    let mut stmt = tx.prepare_cached(
        "UPDATE ai_compositions SET status = 'reviewed', reviewed_at = ?2, updated_at = ?2 WHERE id = ?1",
    )?;
    for id in ids {
        stmt.execute(params![id, now])?;
    }
    Ok(())
}

pub fn meta(conn: &Connection, key: &str) -> StoreResult<Option<String>> {
    Ok(conn
        .prepare_cached("SELECT value FROM analysis_meta WHERE key = ?1")?
        .query_row([key], |r| r.get(0))
        .optional()?)
}

pub fn set_meta(tx: &Transaction<'_>, key: &str, value: &str) -> StoreResult<()> {
    tx.prepare_cached("INSERT OR REPLACE INTO analysis_meta (key, value) VALUES (?1, ?2)")?.execute([key, value])?;
    Ok(())
}

// MARK: Proposals

/// A proposed change, as stored.
#[derive(Debug, Clone, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
pub struct ProposalRow {
    pub id: i64,
    /// `guide` or `fact`.
    pub target: String,
    /// `add`, `edit`, `rescope` or `remove`.
    pub op: String,
    pub entry_id: Option<i64>,
    pub category: String,
    pub kind: Option<String>,
    pub statement: String,
    pub scope_json: String,
    pub match_key: String,
    /// `watching`, `proposed`, `accepted` or `rejected`.
    pub status: String,
    pub support: i64,
    pub contradicts_entry_id: Option<i64>,
    pub payload_json: Option<String>,
    pub created_at: Millis,
    pub updated_at: Millis,
    pub shown_at: Option<Millis>,
    pub decided_at: Option<Millis>,
}

const PROPOSAL_COLUMNS: &str = "id, target, op, entry_id, category, kind, statement, scope_json, match_key, status, \
                                support, contradicts_entry_id, payload_json, created_at, updated_at, shown_at, decided_at";

fn proposal_row(r: &Row<'_>) -> rusqlite::Result<ProposalRow> {
    Ok(ProposalRow {
        id: r.get(0)?,
        target: r.get(1)?,
        op: r.get(2)?,
        entry_id: r.get(3)?,
        category: r.get(4)?,
        kind: r.get(5)?,
        statement: r.get(6)?,
        scope_json: r.get(7)?,
        match_key: r.get(8)?,
        status: r.get(9)?,
        support: r.get(10)?,
        contradicts_entry_id: r.get(11)?,
        payload_json: r.get(12)?,
        created_at: r.get(13)?,
        updated_at: r.get(14)?,
        shown_at: r.get(15)?,
        decided_at: r.get(16)?,
    })
}

/// One pair's evidence for a proposal.
#[derive(Debug, Clone, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
pub struct EvidenceRow {
    pub composition_id: i64,
    pub sent_quote: String,
    pub ai_quote: String,
    /// Words from what the user told Kaluta for the draft.
    #[serde(default)]
    pub asked_quote: String,
}

/// What a comparison proposes; `threshold` is how many pairs it needs
/// before it shows.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct NewProposal {
    pub target: String,
    pub op: String,
    pub entry_id: Option<i64>,
    pub category: String,
    pub kind: Option<String>,
    pub statement: String,
    pub scope_json: String,
    pub match_key: String,
    pub contradicts_entry_id: Option<i64>,
    pub payload_json: Option<String>,
    pub threshold: i64,
}

/// Add a proposal, or more evidence for the same one (same target and
/// key). A proposal already decided is not raised again: `None`.
/// Otherwise its id; it shows once its pairs reach the threshold.
pub fn upsert_proposal(
    tx: &Transaction<'_>,
    p: &NewProposal,
    evidence: &[EvidenceRow],
    now: Millis,
) -> StoreResult<Option<i64>> {
    let existing: Option<(i64, String)> = tx
        .prepare_cached("SELECT id, status FROM analysis_proposals WHERE target = ?1 AND match_key = ?2")?
        .query_row(params![p.target, p.match_key], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    let id = match existing {
        Some((_, status)) if status == "accepted" || status == "rejected" => return Ok(None),
        Some((id, _)) => {
            tx.prepare_cached(
                "UPDATE analysis_proposals SET updated_at = ?2,
                   contradicts_entry_id = COALESCE(contradicts_entry_id, ?3) WHERE id = ?1",
            )?
            .execute(params![id, now, p.contradicts_entry_id])?;
            id
        }
        None => {
            tx.prepare_cached(
                "INSERT INTO analysis_proposals (target, op, entry_id, category, kind, statement, scope_json, match_key,
                   status, contradicts_entry_id, payload_json, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 'watching', ?9, ?10, ?11, ?11)",
            )?
            .execute(params![
                p.target,
                p.op,
                p.entry_id,
                p.category,
                p.kind,
                p.statement,
                p.scope_json,
                p.match_key,
                p.contradicts_entry_id,
                p.payload_json,
                now
            ])?;
            tx.last_insert_rowid()
        }
    };
    let mut add = tx.prepare_cached(
        "INSERT OR IGNORE INTO analysis_evidence
           (proposal_id, composition_id, sent_quote, ai_quote, asked_quote, added_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
    )?;
    for e in evidence {
        add.execute(params![id, e.composition_id, e.sent_quote, e.ai_quote, e.asked_quote, now])?;
    }
    tx.prepare_cached(
        "UPDATE analysis_proposals SET support = (SELECT COUNT(*) FROM analysis_evidence WHERE proposal_id = ?1)
         WHERE id = ?1",
    )?
    .execute([id])?;
    tx.prepare_cached(
        "UPDATE analysis_proposals SET status = 'proposed', shown_at = ?3
         WHERE id = ?1 AND status = 'watching' AND support >= ?2",
    )?
    .execute(params![id, p.threshold.max(1), now])?;
    Ok(Some(id))
}

/// Add a proposal without pair evidence, or count it once more (fact
/// proposals: their quote is in the payload). A decided one is not raised
/// again: `None`. It shows once its count reaches the threshold.
pub fn upsert_counted(tx: &Transaction<'_>, p: &NewProposal, now: Millis) -> StoreResult<Option<i64>> {
    let existing: Option<(i64, String)> = tx
        .prepare_cached("SELECT id, status FROM analysis_proposals WHERE target = ?1 AND match_key = ?2")?
        .query_row(params![p.target, p.match_key], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    let id = match existing {
        Some((_, status)) if status == "accepted" || status == "rejected" => return Ok(None),
        Some((id, _)) => {
            tx.prepare_cached(
                "UPDATE analysis_proposals SET support = support + 1, updated_at = ?2,
                   payload_json = COALESCE(?3, payload_json) WHERE id = ?1",
            )?
            .execute(params![id, now, p.payload_json])?;
            id
        }
        None => {
            tx.prepare_cached(
                "INSERT INTO analysis_proposals (target, op, entry_id, category, kind, statement, scope_json, match_key,
                   status, support, contradicts_entry_id, payload_json, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 'watching', 1, ?9, ?10, ?11, ?11)",
            )?
            .execute(params![
                p.target,
                p.op,
                p.entry_id,
                p.category,
                p.kind,
                p.statement,
                p.scope_json,
                p.match_key,
                p.contradicts_entry_id,
                p.payload_json,
                now
            ])?;
            tx.last_insert_rowid()
        }
    };
    tx.prepare_cached(
        "UPDATE analysis_proposals SET status = 'proposed', shown_at = ?3
         WHERE id = ?1 AND status = 'watching' AND support >= ?2",
    )?
    .execute(params![id, p.threshold.max(1), now])?;
    Ok(Some(id))
}

pub fn proposal(conn: &Connection, id: i64) -> StoreResult<Option<ProposalRow>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {PROPOSAL_COLUMNS} FROM analysis_proposals WHERE id = ?1"))?
        .query_row([id], proposal_row)
        .optional()?)
}

/// Proposals in any of `statuses`, oldest first.
pub fn proposals(conn: &Connection, statuses: &[&str]) -> StoreResult<Vec<ProposalRow>> {
    let all: Vec<ProposalRow> = conn
        .prepare_cached(&format!("SELECT {PROPOSAL_COLUMNS} FROM analysis_proposals ORDER BY id"))?
        .query_map([], proposal_row)?
        .collect::<Result<_, _>>()?;
    Ok(all.into_iter().filter(|p| statuses.contains(&p.status.as_str())).collect())
}

/// The pairs behind a proposal, oldest first.
pub fn evidence(conn: &Connection, proposal_id: i64) -> StoreResult<Vec<EvidenceRow>> {
    Ok(conn
        .prepare_cached(
            "SELECT composition_id, sent_quote, ai_quote, asked_quote FROM analysis_evidence WHERE proposal_id = ?1
             ORDER BY added_at, composition_id",
        )?
        .query_map([proposal_id], |r| {
            Ok(EvidenceRow {
                composition_id: r.get(0)?,
                sent_quote: r.get(1)?,
                ai_quote: r.get(2)?,
                asked_quote: r.get(3)?,
            })
        })?
        .collect::<Result<_, _>>()?)
}

pub fn set_proposal_status(tx: &Transaction<'_>, id: i64, status: &str, now: Millis) -> StoreResult<()> {
    let decided = matches!(status, "accepted" | "rejected").then_some(now);
    tx.prepare_cached("UPDATE analysis_proposals SET status = ?2, decided_at = ?3, updated_at = ?4 WHERE id = ?1")?
        .execute(params![id, status, decided, now])?;
    Ok(())
}

/// A proposal and its evidence, for undo.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct ProposalSnapshot {
    pub proposal: ProposalRow,
    pub evidence: Vec<EvidenceRow>,
}

pub fn snapshot_proposal(conn: &Connection, id: i64) -> StoreResult<Option<ProposalSnapshot>> {
    Ok(match proposal(conn, id)? {
        Some(p) => Some(ProposalSnapshot { evidence: evidence(conn, id)?, proposal: p }),
        None => None,
    })
}

/// Put proposals back as the snapshots have them (undo and redo).
pub fn restore_proposals(tx: &Transaction<'_>, snapshots: &[ProposalSnapshot], now: Millis) -> StoreResult<()> {
    for s in snapshots {
        let p = &s.proposal;
        tx.prepare_cached(
            "INSERT OR REPLACE INTO analysis_proposals (id, target, op, entry_id, category, kind, statement,
               scope_json, match_key, status, support, contradicts_entry_id, payload_json, created_at, updated_at,
               shown_at, decided_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17)",
        )?
        .execute(params![
            p.id,
            p.target,
            p.op,
            p.entry_id,
            p.category,
            p.kind,
            p.statement,
            p.scope_json,
            p.match_key,
            p.status,
            p.support,
            p.contradicts_entry_id,
            p.payload_json,
            p.created_at,
            p.updated_at,
            p.shown_at,
            p.decided_at
        ])?;
        tx.prepare_cached("DELETE FROM analysis_evidence WHERE proposal_id = ?1")?.execute([p.id])?;
        let mut add = tx.prepare_cached(
            "INSERT OR IGNORE INTO analysis_evidence
               (proposal_id, composition_id, sent_quote, ai_quote, asked_quote, added_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        )?;
        for e in &s.evidence {
            add.execute(params![p.id, e.composition_id, e.sent_quote, e.ai_quote, e.asked_quote, now])?;
        }
    }
    Ok(())
}

/// Open proposals a pair is evidence for.
pub fn pair_proposals(conn: &Connection, composition_id: i64) -> StoreResult<Vec<i64>> {
    Ok(conn
        .prepare_cached(
            "SELECT p.id FROM analysis_proposals p JOIN analysis_evidence e ON e.proposal_id = p.id
             WHERE e.composition_id = ?1 AND p.status IN ('watching', 'proposed') ORDER BY p.id",
        )?
        .query_map([composition_id], |r| r.get(0))?
        .collect::<Result<_, _>>()?)
}

/// Leave one pair out of every open proposal ("Ignore Edits to This
/// Message"); returns the evidence it removed, by proposal, so undo puts
/// back exactly that (evidence added since stays).
pub fn drop_pair(tx: &Transaction<'_>, composition_id: i64) -> StoreResult<Vec<(i64, EvidenceRow)>> {
    let ids = pair_proposals(tx, composition_id)?;
    let mut removed = Vec::new();
    for id in &ids {
        let row = evidence(tx, *id)?.into_iter().find(|e| e.composition_id == composition_id);
        removed.extend(row.map(|r| (*id, r)));
        tx.prepare_cached("DELETE FROM analysis_evidence WHERE proposal_id = ?1 AND composition_id = ?2")?
            .execute(params![id, composition_id])?;
        tx.prepare_cached(
            "UPDATE analysis_proposals SET support = (SELECT COUNT(*) FROM analysis_evidence WHERE proposal_id = ?1)
             WHERE id = ?1",
        )?
        .execute([id])?;
        // Nothing left behind it: back to watching, out of the queue.
        tx.prepare_cached("UPDATE analysis_proposals SET status = 'watching' WHERE id = ?1 AND support = 0")?
            .execute([id])?;
    }
    Ok(removed)
}

/// Undo of `drop_pair`: put those evidence rows back and recount; a
/// proposal shown before shows again.
pub fn restore_pair(tx: &Transaction<'_>, removed: &[(i64, EvidenceRow)], now: Millis) -> StoreResult<()> {
    for (id, row) in removed {
        tx.prepare_cached(
            "INSERT OR IGNORE INTO analysis_evidence
               (proposal_id, composition_id, sent_quote, ai_quote, asked_quote, added_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        )?
        .execute(params![id, row.composition_id, row.sent_quote, row.ai_quote, row.asked_quote, now])?;
        tx.prepare_cached(
            "UPDATE analysis_proposals SET support = (SELECT COUNT(*) FROM analysis_evidence WHERE proposal_id = ?1),
               status = CASE WHEN status = 'watching' AND shown_at IS NOT NULL THEN 'proposed' ELSE status END
             WHERE id = ?1",
        )?
        .execute([id])?;
    }
    Ok(())
}

/// Count drafts that applied an entry: sent as written, or changed
/// against it.
pub fn add_health(
    tx: &Transaction<'_>,
    entry_id: i64,
    unchanged: i64,
    overridden: i64,
    now: Millis,
) -> StoreResult<()> {
    tx.prepare_cached(
        "INSERT INTO analysis_entry_health (entry_id, unchanged, overridden, updated_at) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (entry_id) DO UPDATE SET unchanged = unchanged + ?2, overridden = overridden + ?3, updated_at = ?4",
    )?
    .execute(params![entry_id, unchanged, overridden, now])?;
    Ok(())
}

/// Per entry: drafts sent as written, and changed against it.
pub fn health(conn: &Connection) -> StoreResult<Vec<(i64, i64, i64)>> {
    Ok(conn
        .prepare_cached("SELECT entry_id, unchanged, overridden FROM analysis_entry_health ORDER BY entry_id")?
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
        .collect::<Result<_, _>>()?)
}

/// Pairs behind any open change to `entry_id` (edits, rescopes,
/// removals): how often the user went against it.
pub fn pairs_against(conn: &Connection, entry_id: i64) -> StoreResult<Vec<EvidenceRow>> {
    Ok(conn
        .prepare_cached(
            "SELECT e.composition_id, MIN(e.sent_quote), MIN(e.ai_quote), MIN(e.asked_quote) FROM analysis_evidence e
             JOIN analysis_proposals p ON p.id = e.proposal_id
             WHERE p.target = 'guide' AND p.entry_id = ?1 AND p.status IN ('watching', 'proposed')
             GROUP BY e.composition_id ORDER BY e.composition_id",
        )?
        .query_map([entry_id], |r| {
            Ok(EvidenceRow {
                composition_id: r.get(0)?,
                sent_quote: r.get(1)?,
                ai_quote: r.get(2)?,
                asked_quote: r.get(3)?,
            })
        })?
        .collect::<Result<_, _>>()?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Db;
    use crate::compositions::{self, Kind, NewComposition, Recipients, Source};

    fn db(name: &str) -> (Db, std::path::PathBuf) {
        let dir = std::env::temp_dir().join(format!("kaluta-analysis-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        (Db::open(&dir.join("mail.sqlite")).unwrap(), dir)
    }

    fn matched(db: &Db, at: Millis, distance: f64) -> i64 {
        directed(db, at, distance, "")
    }

    fn directed(db: &Db, at: Millis, distance: f64, instruction: &'static str) -> i64 {
        db.write_blocking(move |tx| {
            let id = compositions::record(
                tx,
                &NewComposition {
                    source: Source::Agent,
                    agent: None,
                    kind: Kind::New,
                    draft_id: at,
                    thread_id: None,
                    in_reply_to: None,
                    recipients: Recipients::default(),
                    subject: String::new(),
                    instruction: instruction.into(),
                    ai_text: "text".into(),
                    ai_html: None,
                    guide_version: None,
                    audiences: vec![],
                },
                at,
            )?;
            compositions::set_matched(tx, id, &format!("m{id}"), "thread_next", "text", distance, at)?;
            Ok(id)
        })
        .unwrap()
    }

    #[test]
    fn a_direction_is_compared_even_when_sent_as_written() {
        let (db, dir) = db("directed");
        let plain = directed(&db, 1, 0.0, "Write a reply");
        let told = directed(&db, 2, 0.0, "Keep it short, no exclamation marks");
        assert_eq!(db.read_blocking(|c| pairs_to_compare(c, 50)).unwrap(), vec![told]);
        assert_eq!(db.read_blocking(unchanged_pairs).unwrap(), vec![plain], "\"write a reply\" directs nothing");
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A directed draft that was never sent is compared for what the user
    /// told Kaluta, and keeps its status: it still counts as discarded.
    #[test]
    fn a_directed_draft_never_sent_is_compared_and_stays_discarded() {
        let (db, dir) = db("unsent");
        let record = |at: Millis, instruction: &'static str| {
            db.write_blocking(move |tx| {
                let new = NewComposition {
                    source: Source::WritingHelp,
                    agent: None,
                    kind: Kind::Reply,
                    draft_id: at,
                    thread_id: None,
                    in_reply_to: None,
                    recipients: Recipients::default(),
                    subject: String::new(),
                    instruction: instruction.into(),
                    ai_text: "text".into(),
                    ai_html: None,
                    guide_version: None,
                    audiences: vec![],
                };
                let id = compositions::record(tx, &new, at)?;
                compositions::draft_gone(tx, at, false, at)?;
                Ok(id)
            })
            .unwrap()
        };
        let _plain = record(1, "Write a reply");
        let told = record(2, "shorter, and drop the thanks");
        assert_eq!(db.read_blocking(|c| pairs_to_compare(c, 50)).unwrap(), vec![told]);
        let run = db
            .write_blocking(move |tx| {
                let new = NewRun {
                    day: "2026-12-01",
                    trigger: "daily",
                    agent: None,
                    matched: 0,
                    unmatched: 0,
                    unchanged: 0,
                    pairs: &[told],
                    batch_size: 10,
                };
                create_run(tx, &new, 10)
            })
            .unwrap();
        db.write_blocking(move |tx| finish_batch(tx, run, 0, None, 20)).unwrap();
        let after = db.read_blocking(move |c| compositions::get(c, told)).unwrap().unwrap();
        assert_eq!(after.status, compositions::Status::Discarded);
        assert!(db.read_blocking(|c| pairs_to_compare(c, 50)).unwrap().is_empty(), "compared once");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_run_compares_the_oldest_changed_pairs_in_batches_up_to_the_cap() {
        let (db, dir) = db("run");
        let a = matched(&db, 3, 0.4);
        let b = matched(&db, 1, 0.2);
        let same = matched(&db, 2, 0.0);
        let c = matched(&db, 4, 0.3);
        assert_eq!(db.read_blocking(|c| pairs_to_compare(c, 2)).unwrap(), vec![b, a], "oldest first, capped");
        assert_eq!(db.read_blocking(unchanged_pairs).unwrap(), vec![same]);

        let pairs = vec![b, a];
        let run = db
            .write_blocking(move |tx| {
                let new = NewRun {
                    day: "2026-10-05",
                    trigger: "daily",
                    agent: Some("claude-code"),
                    matched: 4,
                    unmatched: 0,
                    unchanged: 1,
                    pairs: &pairs,
                    batch_size: 1,
                };
                create_run(tx, &new, 10)
            })
            .unwrap();
        assert!(db.read_blocking(|c| ran_on(c, "2026-10-05")).unwrap());
        assert!(!db.read_blocking(|c| ran_on(c, "2026-10-06")).unwrap());
        assert_eq!(
            db.read_blocking(|c| pairs_to_compare(c, 50)).unwrap(),
            vec![c],
            "taken pairs are not offered again"
        );
        assert_eq!(db.read_blocking(move |c| next_batch(c, run)).unwrap(), Some((0, vec![b])));
        db.write_blocking(move |tx| finish_batch(tx, run, 0, Some(1500), 20)).unwrap();
        assert_eq!(db.read_blocking(move |c| next_batch(c, run)).unwrap(), Some((1, vec![a])));
        let row = db.read_blocking(move |c| get_run(c, run)).unwrap().unwrap();
        assert_eq!((row.total, row.done, row.timed_batches, row.timed_ms), (2, 1, 1, 1500));
        let reviewed = db.read_blocking(move |c| compositions::get(c, b)).unwrap().unwrap();
        assert_eq!((reviewed.status, reviewed.reviewed_at), (compositions::Status::Reviewed, Some(20)));
        assert_eq!(db.read_blocking(active_run).unwrap().map(|r| r.id), Some(run));
        db.write_blocking(move |tx| set_run_status(tx, run, "done", None, 30)).unwrap();
        assert!(db.read_blocking(active_run).unwrap().is_none());
        assert_eq!(db.read_blocking(latest_run).unwrap().unwrap().finished_at, Some(30));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn settings_are_kept() {
        let (db, dir) = db("meta");
        assert_eq!(db.read_blocking(|c| meta(c, "pairs_per_day")).unwrap(), None);
        db.write_blocking(|tx| set_meta(tx, "pairs_per_day", "20")).unwrap();
        assert_eq!(db.read_blocking(|c| meta(c, "pairs_per_day")).unwrap().as_deref(), Some("20"));
        let _ = std::fs::remove_dir_all(dir);
    }

    fn guideline(key: &str) -> NewProposal {
        NewProposal {
            target: "guide".into(),
            op: "add".into(),
            category: "B6".into(),
            kind: Some("guideline".into()),
            statement: "Sign off with 'J'".into(),
            scope_json: "{}".into(),
            match_key: key.into(),
            threshold: 2,
            ..Default::default()
        }
    }

    fn quote(pair: i64) -> EvidenceRow {
        EvidenceRow {
            composition_id: pair,
            sent_quote: "J".into(),
            ai_quote: "Best, John".into(),
            ..Default::default()
        }
    }

    #[test]
    fn a_proposal_watches_until_enough_pairs_then_shows_and_a_decided_one_stays_decided() {
        let (db, dir) = db("proposals");
        let a = matched(&db, 1, 0.3);
        let b = matched(&db, 2, 0.3);
        let c = matched(&db, 3, 0.3);
        let id = db.write_blocking(move |tx| upsert_proposal(tx, &guideline("k"), &[quote(a)], 10)).unwrap().unwrap();
        let p = db.read_blocking(move |c| proposal(c, id)).unwrap().unwrap();
        assert_eq!((p.status.as_str(), p.support, p.shown_at), ("watching", 1, None));
        // The same pair again does not count twice.
        db.write_blocking(move |tx| upsert_proposal(tx, &guideline("k"), &[quote(a)], 11)).unwrap();
        assert_eq!(db.read_blocking(move |c| proposal(c, id)).unwrap().unwrap().support, 1);
        let again = db.write_blocking(move |tx| upsert_proposal(tx, &guideline("k"), &[quote(b)], 20)).unwrap();
        assert_eq!(again, Some(id), "one proposal; its evidence grows");
        let p = db.read_blocking(move |c| proposal(c, id)).unwrap().unwrap();
        assert_eq!((p.status.as_str(), p.support, p.shown_at), ("proposed", 2, Some(20)));
        assert_eq!(db.read_blocking(move |c| evidence(c, id)).unwrap().len(), 2);
        assert_eq!(db.read_blocking(|c| proposals(c, &["proposed"])).unwrap().len(), 1);

        db.write_blocking(move |tx| set_proposal_status(tx, id, "rejected", 30)).unwrap();
        let raised = db.write_blocking(move |tx| upsert_proposal(tx, &guideline("k"), &[quote(c)], 40)).unwrap();
        assert_eq!(raised, None, "a rejected proposal is not raised again");
        let p = db.read_blocking(move |c| proposal(c, id)).unwrap().unwrap();
        assert_eq!((p.status.as_str(), p.support, p.decided_at), ("rejected", 2, Some(30)));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn health_counts_add_up_and_changes_against_an_entry_are_found() {
        let (db, dir) = db("health");
        let a = matched(&db, 1, 0.3);
        let b = matched(&db, 2, 0.3);
        db.write_blocking(move |tx| {
            add_health(tx, 7, 1, 0, 1)?;
            add_health(tx, 7, 2, 1, 2)?;
            let edit =
                NewProposal { op: "edit".into(), entry_id: Some(7), match_key: "edit|7|x".into(), ..guideline("") };
            upsert_proposal(tx, &edit, &[quote(a)], 3)?;
            let remove =
                NewProposal { op: "remove".into(), entry_id: Some(7), match_key: "remove|7".into(), ..guideline("") };
            upsert_proposal(tx, &remove, &[quote(a), quote(b)], 3)?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.read_blocking(health).unwrap(), vec![(7, 3, 1)]);
        let against: Vec<i64> =
            db.read_blocking(|c| pairs_against(c, 7)).unwrap().into_iter().map(|e| e.composition_id).collect();
        assert_eq!(against, vec![a, b], "each pair once");
        let _ = std::fs::remove_dir_all(dir);
    }
}
