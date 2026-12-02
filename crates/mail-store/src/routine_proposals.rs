//! Changes Kaluta proposes to a sorting routine (spec §14.13), with the
//! conversations that show them.

use mail_domain::Millis;
use rusqlite::{Connection, OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};

use crate::error::StoreResult;

/// A conversation behind a proposal.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Evidence {
    pub thread_id: String,
    pub subject: String,
    /// The bucket it had been filed in (its label's name).
    pub bucket: String,
    pub at: Millis,
    /// Why the user moved it back, in their words, if they said
    /// (spec §14.13 amendment 2026-11-18).
    #[serde(default)]
    pub reason: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Proposal {
    pub id: i64,
    pub routine_id: Option<String>,
    pub op: String,
    pub statement: String,
    pub rule: String,
    pub status: String,
    pub evidence: Vec<Evidence>,
    pub created_at: Millis,
}

fn row(r: &rusqlite::Row) -> rusqlite::Result<Proposal> {
    let evidence: String = r.get(6)?;
    Ok(Proposal {
        id: r.get(0)?,
        routine_id: r.get(1)?,
        op: r.get(2)?,
        statement: r.get(3)?,
        rule: r.get(4)?,
        status: r.get(5)?,
        evidence: serde_json::from_str(&evidence).unwrap_or_default(),
        created_at: r.get(7)?,
    })
}

const COLUMNS: &str = "id, routine_id, op, statement, rule, status, evidence_json, created_at";

/// Propose a change, or add a conversation to the same one (same key). A
/// change already accepted or rejected is not raised again: `None`.
pub fn propose(
    tx: &Transaction,
    routine_id: Option<&str>,
    statement: &str,
    rule: &str,
    match_key: &str,
    evidence: Evidence,
    now: Millis,
) -> StoreResult<Option<i64>> {
    let existing = tx
        .prepare_cached(&format!("SELECT {COLUMNS} FROM routine_proposals WHERE match_key = ?1"))?
        .query_row([match_key], row)
        .optional()?;
    match existing {
        Some(p) if p.status != "proposed" => Ok(None),
        Some(mut p) => {
            if !p.evidence.iter().any(|e| e.thread_id == evidence.thread_id) {
                p.evidence.push(evidence);
            }
            tx.execute(
                "UPDATE routine_proposals SET evidence_json = ?2, updated_at = ?3 WHERE id = ?1",
                params![p.id, serde_json::to_string(&p.evidence).unwrap_or_else(|_| "[]".into()), now],
            )?;
            Ok(Some(p.id))
        }
        None => {
            tx.execute(
                "INSERT INTO routine_proposals
                   (routine_id, op, statement, rule, match_key, status, evidence_json, created_at, updated_at)
                 VALUES (?1, 'leave_alone', ?2, ?3, ?4, 'proposed', ?5, ?6, ?6)",
                params![
                    routine_id,
                    statement,
                    rule,
                    match_key,
                    serde_json::to_string(&[evidence]).unwrap_or_else(|_| "[]".into()),
                    now
                ],
            )?;
            Ok(Some(tx.last_insert_rowid()))
        }
    }
}

/// The key of a triage rule: mail from `sender` is suggested as `kind`
/// (`archive` or `leave`).
pub fn triage_key(kind: &str, sender: &str) -> String {
    format!("triage:{kind}:{sender}")
}

/// Propose a triage rule with the conversations that show it now, or
/// bring a waiting one's evidence up to date. One already accepted or
/// rejected is not raised again: `None`.
pub fn propose_triage(
    tx: &Transaction,
    statement: &str,
    rule: &str,
    match_key: &str,
    evidence: &[Evidence],
    now: Millis,
) -> StoreResult<Option<i64>> {
    let json = serde_json::to_string(evidence).unwrap_or_else(|_| "[]".into());
    let existing = tx
        .prepare_cached(&format!("SELECT {COLUMNS} FROM routine_proposals WHERE match_key = ?1"))?
        .query_row([match_key], row)
        .optional()?;
    match existing {
        Some(p) if p.status != "proposed" => Ok(None),
        Some(p) => {
            tx.execute(
                "UPDATE routine_proposals SET evidence_json = ?2, updated_at = ?3 WHERE id = ?1",
                params![p.id, json, now],
            )?;
            Ok(Some(p.id))
        }
        None => {
            tx.execute(
                "INSERT INTO routine_proposals
                   (op, statement, rule, match_key, status, evidence_json, created_at, updated_at)
                 VALUES ('triage', ?1, ?2, ?3, 'proposed', ?4, ?5, ?5)",
                params![statement, rule, match_key, json, now],
            )?;
            Ok(Some(tx.last_insert_rowid()))
        }
    }
}

/// A triage rule still waiting no longer holds (the user decided such
/// mail another way): it goes. A decided one stays decided.
pub fn withdraw_triage(tx: &Transaction, match_key: &str) -> StoreResult<()> {
    tx.execute(
        "DELETE FROM routine_proposals WHERE match_key = ?1 AND op = 'triage' AND status = 'proposed'",
        [match_key],
    )?;
    Ok(())
}

/// The triage rules the user accepted: sender to kind (`archive`, `leave`).
pub fn accepted_triage(conn: &Connection) -> StoreResult<std::collections::BTreeMap<String, String>> {
    let mut stmt = conn.prepare_cached(
        "SELECT match_key FROM routine_proposals WHERE op = 'triage' AND status = 'accepted' ORDER BY id",
    )?;
    let keys: Vec<String> = stmt.query_map([], |r| r.get(0))?.collect::<Result<_, _>>()?;
    Ok(keys
        .iter()
        .filter_map(|k| {
            let (kind, sender) = k.strip_prefix("triage:")?.split_once(':')?;
            Some((sender.to_owned(), kind.to_owned()))
        })
        .collect())
}

/// Undo of a move back to the Inbox: the conversation no longer counts; a
/// proposal left with none goes.
pub fn withdraw(tx: &Transaction, id: i64, thread_id: &str, now: Millis) -> StoreResult<()> {
    let Some(mut p) = get(tx, id)? else { return Ok(()) };
    p.evidence.retain(|e| e.thread_id != thread_id);
    if p.evidence.is_empty() && p.status == "proposed" {
        tx.execute("DELETE FROM routine_proposals WHERE id = ?1", [id])?;
    } else {
        tx.execute(
            "UPDATE routine_proposals SET evidence_json = ?2, updated_at = ?3 WHERE id = ?1",
            params![id, serde_json::to_string(&p.evidence).unwrap_or_else(|_| "[]".into()), now],
        )?;
    }
    Ok(())
}

/// The user's reason for one conversation behind a proposal; whether it
/// was found there.
pub fn explain(tx: &Transaction, id: i64, thread_id: &str, reason: &str, now: Millis) -> StoreResult<bool> {
    let Some(mut p) = get(tx, id)? else { return Ok(false) };
    let Some(e) = p.evidence.iter_mut().find(|e| e.thread_id == thread_id) else { return Ok(false) };
    e.reason = reason.trim().chars().take(500).collect();
    tx.execute(
        "UPDATE routine_proposals SET evidence_json = ?2, updated_at = ?3 WHERE id = ?1",
        params![id, serde_json::to_string(&p.evidence).unwrap_or_else(|_| "[]".into()), now],
    )?;
    Ok(true)
}

pub fn get(conn: &Connection, id: i64) -> StoreResult<Option<Proposal>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {COLUMNS} FROM routine_proposals WHERE id = ?1"))?
        .query_row([id], row)
        .optional()?)
}

/// Those waiting for the user, oldest first.
pub fn proposed(conn: &Connection) -> StoreResult<Vec<Proposal>> {
    let mut stmt =
        conn.prepare_cached(&format!("SELECT {COLUMNS} FROM routine_proposals WHERE status = 'proposed' ORDER BY id"))?;
    let rows = stmt.query_map([], row)?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// `proposed`, `accepted` or `rejected`; the routine it went to, once known.
pub fn set_status(tx: &Transaction, id: i64, status: &str, routine_id: Option<&str>, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE routine_proposals SET status = ?2, routine_id = COALESCE(?3, routine_id), updated_at = ?4,
           decided_at = CASE WHEN ?2 = 'proposed' THEN NULL ELSE ?4 END
         WHERE id = ?1",
        params![id, status, routine_id, now],
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Db;

    #[test]
    fn a_proposal_gathers_conversations_and_is_not_raised_again_once_decided() {
        let dir = std::env::temp_dir().join(format!("kaluta-routine-proposals-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        let ev = |t: &str| Evidence {
            thread_id: t.into(),
            subject: "Issue 42".into(),
            bucket: "2-Weekly".into(),
            at: 1,
            reason: String::new(),
        };
        let add = |t: &'static str| {
            let e = ev(t);
            db.write_blocking(move |tx| {
                propose(
                    tx,
                    None,
                    "Leave mail from news@x.com in the Inbox",
                    "Mail from news@x.com",
                    "leave:news@x.com",
                    e,
                    1,
                )
            })
            .unwrap()
        };
        let id = add("t1").unwrap();
        assert_eq!(add("t2"), Some(id));
        assert_eq!(add("t2"), Some(id), "the same conversation once");
        assert_eq!(db.read_blocking(move |c| get(c, id)).unwrap().unwrap().evidence.len(), 2);
        // The user says why, for one conversation.
        assert!(db.write_blocking(move |tx| explain(tx, id, "t2", "  It's my bank, not a newsletter. ", 2)).unwrap());
        let p = db.read_blocking(move |c| get(c, id)).unwrap().unwrap();
        assert_eq!(
            p.evidence.iter().map(|e| e.reason.as_str()).collect::<Vec<_>>(),
            ["", "It's my bank, not a newsletter."]
        );
        assert!(!db.write_blocking(move |tx| explain(tx, id, "nope", "x", 2)).unwrap());
        db.write_blocking(move |tx| withdraw(tx, id, "t2", 2)).unwrap();
        assert_eq!(db.read_blocking(proposed).unwrap()[0].evidence.len(), 1);
        db.write_blocking(move |tx| set_status(tx, id, "rejected", None, 3)).unwrap();
        assert_eq!(add("t3"), None, "rejected stays rejected");
        assert!(db.read_blocking(proposed).unwrap().is_empty());
        db.write_blocking(move |tx| set_status(tx, id, "proposed", None, 4)).unwrap();
        db.write_blocking(move |tx| withdraw(tx, id, "t1", 5)).unwrap();
        assert!(db.read_blocking(move |c| get(c, id)).unwrap().is_none(), "no evidence, no proposal");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
