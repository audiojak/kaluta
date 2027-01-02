//! A campaign's steps (ADR 0027 lines 1, 2, 4 and 5; spec §14.17): the
//! first message of a campaign started here (step 0, a new conversation
//! with each person; `campaign_start` gathers its people) and at most two
//! follow-ups, to the people with no answer yet. A step is
//! reviewed before anyone is queued (the shared text approved, at least
//! five whole drafts read, every per-person part shown), and each send is
//! checked just before it goes: a person who answered by any route is
//! left out, and a check that cannot be made is a send not made.

use mail_domain::{MessageId, Millis, ThreadId};
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::campaigns;
use crate::error::{StoreError, StoreResult};
use crate::waiting;

/// Days of silence after the campaign's last message before a follow-up
/// is due.
pub const WAIT_DAYS: i64 = 5;
/// Follow-up steps a campaign may have (ADR 0027 line 1).
pub const MAX_STEPS: i64 = 2;
/// Whole drafts to read before a follow-up may be queued (line 4), or all
/// of them when it goes to fewer.
pub const MIN_READ: u32 = 5;
/// Where each person's name goes in the shared text.
pub const NAME: &str = "{name}";
/// The text a first message starts from: the greeting, and the rest is
/// the user's to write.
pub const FIRST_BODY: &str = "Hello {name},\n\n";
/// The text a follow-up starts from, for the user to make their own.
pub const DEFAULT_BODY: &str = "Hello {name},\n\nI am following up on my message below, in case it was missed. \
                                Would you have a moment to answer?\n\nThank you";

const DAY: Millis = 86_400_000;

/// A follow-up that could be started now: the step and how many it is due to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Due {
    pub step: i64,
    pub people: u32,
    /// Days of silence it waits for.
    pub days: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FollowUp {
    pub id: i64,
    pub campaign_id: i64,
    pub step: i64,
    /// The first message's subject; empty for a follow-up, which replies
    /// under each conversation's own.
    pub subject: String,
    pub body: String,
    pub approved_at: Option<Millis>,
    pub parts_shown_at: Option<Millis>,
    pub queued_at: Option<Millis>,
    pub people: Vec<Person>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Person {
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    /// The name the text greets them by; empty when unknown.
    pub name_part: String,
    /// A line of their own, written by the user.
    pub line: String,
    /// The whole draft as the user edited it, in place of the shared text.
    pub body: Option<String>,
    pub read_at: Option<Millis>,
    pub left_out: bool,
    pub outcome: Option<String>,
    /// The conversation it goes on, and its subject.
    pub thread_id: Option<ThreadId>,
    pub subject: String,
}

/// What became of a follow-up's people so far.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Progress {
    pub step: i64,
    /// Still to go.
    pub waiting: u32,
    pub sent: u32,
    /// Left out because they answered, bounced or are away.
    pub answered: u32,
    /// Left out because they asked not to be written to.
    pub stopped: u32,
    /// Not sent because the check could not be made.
    pub unchecked: u32,
}

/// The check before a send (ADR 0027 line 2).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Check {
    /// Nothing stands in its way: the message to reply on, whom to, and
    /// the text.
    Send { message_id: MessageId, email: String, name: String, body: String },
    /// Nothing stands in the first message's way: a new conversation.
    New { email: String, name: String, subject: String, body: String },
    /// Not sent, and the outcome recorded.
    Skip(&'static str),
    /// The check could not be made: not sent.
    Unchecked(String),
}

/// A person's whole text: the shared text (or their own draft) with their
/// name in place, and their own line after the greeting. With no name the
/// greeting stands without one, never with a placeholder showing.
pub fn render(body: &str, name_part: &str, line: &str) -> String {
    let name = name_part.trim();
    let text = if name.is_empty() {
        body.replace(&format!(" {NAME}"), "").replace(NAME, "")
    } else {
        body.replace(NAME, name)
    };
    let line = line.trim();
    if line.is_empty() {
        return text;
    }
    // After the first paragraph (the greeting); with one paragraph, after it.
    match text.split_once("\n\n") {
        Some((greeting, rest)) => format!("{greeting}\n\n{line}\n\n{rest}"),
        None => format!("{text}\n\n{line}"),
    }
}

/// The name a text greets someone by: the first word of their name as the
/// conversation or their contact has it; nothing when only the address
/// is known.
pub fn name_part(name: &str) -> String {
    let name = name.trim();
    if name.is_empty() || name.contains('@') {
        return String::new();
    }
    name.split_whitespace().next().unwrap_or_default().trim_matches(|c: char| !c.is_alphanumeric()).to_owned()
}

/// The follow-up a running campaign could start now: the lowest step
/// with people silent for [`WAIT_DAYS`] since the campaign last wrote to
/// them. Those who asked not to be written to are never due, and a step
/// is not due again while its queued follow-up still has people to go to.
pub fn due(conn: &Connection, campaign_id: i64, now: Millis) -> StoreResult<Option<Due>> {
    Ok(conn
        .prepare_cached(
            "SELECT m.step + 1, COUNT(*) FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
              WHERE m.campaign_id = ?1 AND c.status = 'running' AND m.state = 'no_answer' AND m.by_user = 0
                AND m.step < ?2 AND m.message_id IS NOT NULL AND COALESCE(m.step_at, m.sent_at) <= ?3
                AND NOT EXISTS (SELECT 1 FROM asked_to_stop a WHERE a.email = m.email)
                AND NOT EXISTS (SELECT 1 FROM campaign_followups f
                                  JOIN campaign_followup_people p ON p.followup_id = f.id
                                 WHERE f.campaign_id = m.campaign_id AND f.step = m.step + 1
                                   AND f.queued_at IS NOT NULL AND p.left_out = 0 AND p.outcome IS NULL)
              GROUP BY m.step ORDER BY m.step LIMIT 1",
        )?
        .query_row(params![campaign_id, MAX_STEPS, now - WAIT_DAYS * DAY], |r| {
            Ok(Due { step: r.get(0)?, people: r.get(1)?, days: WAIT_DAYS })
        })
        .optional()?)
}

/// The follow-up being reviewed for a campaign (not yet queued), if any.
pub fn open(conn: &Connection, campaign_id: i64) -> StoreResult<Option<FollowUp>> {
    let id: Option<i64> = conn
        .prepare_cached("SELECT id FROM campaign_followups WHERE campaign_id = ?1 AND queued_at IS NULL")?
        .query_row([campaign_id], |r| r.get(0))
        .optional()?;
    match id {
        Some(id) => get(conn, id),
        None => Ok(None),
    }
}

pub fn get(conn: &Connection, id: i64) -> StoreResult<Option<FollowUp>> {
    let Some(mut found) = conn
        .prepare_cached(
            "SELECT id, campaign_id, step, body, approved_at, parts_shown_at, queued_at, subject
               FROM campaign_followups WHERE id = ?1",
        )?
        .query_row([id], |r| {
            Ok(FollowUp {
                id: r.get(0)?,
                campaign_id: r.get(1)?,
                step: r.get(2)?,
                body: r.get(3)?,
                approved_at: r.get(4)?,
                parts_shown_at: r.get(5)?,
                queued_at: r.get(6)?,
                subject: r.get(7)?,
                people: Vec::new(),
            })
        })
        .optional()?
    else {
        return Ok(None);
    };
    let mut q = conn.prepare_cached(
        "SELECT p.email, COALESCE(NULLIF(m.name, ''), p.email), p.name_part, p.line, p.body, p.read_at, p.left_out,
                p.outcome, m.thread_id,
                COALESCE((SELECT x.subject FROM messages x WHERE x.gmail_id = m.message_id), '')
           FROM campaign_followup_people p
           LEFT JOIN campaign_members m ON m.campaign_id = ?2 AND m.email = p.email
          WHERE p.followup_id = ?1 ORDER BY 2 COLLATE NOCASE, p.email",
    )?;
    found.people = q
        .query_map(params![id, found.campaign_id], |r| {
            Ok(Person {
                email: r.get(0)?,
                name: r.get(1)?,
                name_part: r.get(2)?,
                line: r.get(3)?,
                body: r.get(4)?,
                read_at: r.get(5)?,
                left_out: r.get(6)?,
                outcome: r.get(7)?,
                thread_id: r.get::<_, Option<String>>(8)?.map(ThreadId),
                subject: r.get(9)?,
            })
        })?
        .collect::<Result<_, _>>()?;
    if found.step == 0 {
        for p in &mut found.people {
            p.subject.clone_from(&found.subject);
        }
    }
    Ok(Some(found))
}

/// A first message that was stopped before it reached everyone is taken
/// up again: reviewed afresh, for those it has not been sent to.
fn reopen_first(tx: &Transaction, campaign_id: i64) -> StoreResult<()> {
    let first: Option<i64> = tx
        .prepare_cached(
            "SELECT f.id FROM campaign_followups f
              WHERE f.campaign_id = ?1 AND f.step = 0 AND f.queued_at IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM campaign_followup_people p
                                 WHERE p.followup_id = f.id AND p.left_out = 0 AND p.outcome IS NULL)
                AND EXISTS (SELECT 1 FROM campaign_members m
                             WHERE m.campaign_id = f.campaign_id AND m.state = 'not_sent')",
        )?
        .query_row([campaign_id], |r| r.get(0))
        .optional()?;
    let Some(id) = first else { return Ok(()) };
    tx.execute(
        "UPDATE campaign_followups SET approved_at = NULL, parts_shown_at = NULL, queued_at = NULL WHERE id = ?1",
        [id],
    )?;
    tx.execute(
        "UPDATE campaign_followup_people SET left_out = 0, read_at = NULL
          WHERE followup_id = ?1 AND outcome IS NULL
            AND email IN (SELECT email FROM campaign_members WHERE campaign_id = ?2 AND state = 'not_sent')",
        params![id, campaign_id],
    )?;
    Ok(())
}

/// Whether a campaign's first message still has people to go to and is
/// not on its way: under review, or stopped part-way.
pub fn first_open(conn: &Connection, campaign_id: i64) -> StoreResult<bool> {
    Ok(conn
        .prepare_cached(
            "SELECT EXISTS (SELECT 1 FROM campaign_followups f
                             WHERE f.campaign_id = ?1 AND f.step = 0
                               AND (f.queued_at IS NULL
                                    OR (NOT EXISTS (SELECT 1 FROM campaign_followup_people p
                                                     WHERE p.followup_id = f.id AND p.left_out = 0 AND p.outcome IS NULL)
                                        AND EXISTS (SELECT 1 FROM campaign_members m
                                                     WHERE m.campaign_id = f.campaign_id AND m.state = 'not_sent'))))",
        )?
        .query_row([campaign_id], |r| r.get(0))?)
}

/// Start reviewing the follow-up that is due, or go on with the one being
/// reviewed. Each person due gets a row with their name's part filled from
/// what is known. `None` when nothing is due. Sends nothing.
pub fn begin(tx: &Transaction, campaign_id: i64, now: Millis) -> StoreResult<Option<i64>> {
    campaigns::refresh(tx, campaign_id, now)?;
    reopen_first(tx, campaign_id)?;
    if let Some(open) = open(tx, campaign_id)? {
        return Ok(Some(open.id));
    }
    let Some(due) = due(tx, campaign_id, now)? else { return Ok(None) };
    // A step is reviewed and queued once: a second batch of the same step
    // (people who came due later) joins it afresh.
    let existing: Option<i64> = tx
        .prepare_cached("SELECT id FROM campaign_followups WHERE campaign_id = ?1 AND step = ?2")?
        .query_row(params![campaign_id, due.step], |r| r.get(0))
        .optional()?;
    let id = match existing {
        Some(id) => {
            tx.execute(
                "UPDATE campaign_followups SET approved_at = NULL, parts_shown_at = NULL, queued_at = NULL WHERE id = ?1",
                [id],
            )?;
            tx.execute("DELETE FROM campaign_followup_people WHERE followup_id = ?1 AND outcome IS NULL", [id])?;
            id
        }
        None => {
            tx.execute(
                "INSERT INTO campaign_followups (campaign_id, step, body, created_at) VALUES (?1, ?2, ?3, ?4)",
                params![campaign_id, due.step, DEFAULT_BODY, now],
            )?;
            tx.last_insert_rowid()
        }
    };
    let people: Vec<(String, String)> = tx
        .prepare_cached(
            "SELECT m.email, m.name FROM campaign_members m
              WHERE m.campaign_id = ?1 AND m.state = 'no_answer' AND m.by_user = 0 AND m.step = ?2
                AND m.message_id IS NOT NULL AND COALESCE(m.step_at, m.sent_at) <= ?3
                AND NOT EXISTS (SELECT 1 FROM asked_to_stop a WHERE a.email = m.email)",
        )?
        .query_map(params![campaign_id, due.step - 1, now - WAIT_DAYS * DAY], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    for (email, name) in people {
        tx.execute(
            "INSERT OR IGNORE INTO campaign_followup_people (followup_id, email, name_part) VALUES (?1, ?2, ?3)",
            params![id, email, name_part(&name)],
        )?;
    }
    Ok(Some(id))
}

fn unqueued(tx: &Transaction, id: i64) -> StoreResult<()> {
    let queued: Option<Option<Millis>> = tx
        .prepare_cached("SELECT queued_at FROM campaign_followups WHERE id = ?1")?
        .query_row([id], |r| r.get(0))
        .optional()?;
    match queued {
        None => Err(StoreError::NotFound(format!("follow-up {id}"))),
        Some(Some(_)) => Err(StoreError::Invalid("this follow-up is already queued".into())),
        Some(None) => Ok(()),
    }
}

/// Change the shared text. It is a different text: its approval and the
/// drafts read are taken back (a person's own edited draft keeps its read).
pub fn set_body(tx: &Transaction, id: i64, body: &str) -> StoreResult<()> {
    unqueued(tx, id)?;
    let changed =
        tx.execute("UPDATE campaign_followups SET body = ?2 WHERE id = ?1 AND body <> ?2", params![id, body])?;
    if changed > 0 {
        tx.execute("UPDATE campaign_followups SET approved_at = NULL WHERE id = ?1", [id])?;
        tx.execute("UPDATE campaign_followup_people SET read_at = NULL WHERE followup_id = ?1 AND body IS NULL", [id])?;
    }
    Ok(())
}

/// Change the first message's subject. It is a different message: its
/// approval and the drafts read are taken back.
pub fn set_subject(tx: &Transaction, id: i64, subject: &str) -> StoreResult<()> {
    unqueued(tx, id)?;
    let changed = tx.execute(
        "UPDATE campaign_followups SET subject = ?2 WHERE id = ?1 AND step = 0 AND subject <> ?2",
        params![id, subject.trim()],
    )?;
    if changed > 0 {
        tx.execute("UPDATE campaign_followups SET approved_at = NULL WHERE id = ?1", [id])?;
        tx.execute("UPDATE campaign_followup_people SET read_at = NULL WHERE followup_id = ?1", [id])?;
    }
    Ok(())
}

/// The shared text is approved as it stands. An empty text is not one,
/// and a first message needs a subject and more than its greeting.
pub fn approve(tx: &Transaction, id: i64, now: Millis) -> StoreResult<()> {
    unqueued(tx, id)?;
    let (step, subject, body): (i64, String, String) = tx
        .prepare_cached("SELECT step, subject, body FROM campaign_followups WHERE id = ?1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
    if step == 0 {
        if subject.trim().is_empty() {
            return Err(StoreError::Invalid("the message needs a subject".into()));
        }
        if body.trim().is_empty() || body.trim() == FIRST_BODY.trim() {
            return Err(StoreError::Invalid("write the message first".into()));
        }
    } else if body.trim().is_empty() {
        return Err(StoreError::Invalid("a follow-up needs a text".into()));
    }
    tx.execute("UPDATE campaign_followups SET approved_at = ?2 WHERE id = ?1", params![id, now])?;
    Ok(())
}

/// Change a person's part: the name they are greeted by, their own line,
/// their whole draft (`Some(None)` goes back to the shared text), or
/// whether they are left out. A changed text is unread again.
pub fn set_person(
    tx: &Transaction,
    id: i64,
    email: &str,
    name_part: Option<&str>,
    line: Option<&str>,
    body: Option<Option<&str>>,
    left_out: Option<bool>,
) -> StoreResult<()> {
    unqueued(tx, id)?;
    if let Some(name) = name_part {
        tx.execute(
            "UPDATE campaign_followup_people SET name_part = ?3, read_at = CASE WHEN name_part = ?3 THEN read_at END
              WHERE followup_id = ?1 AND email = ?2",
            params![id, email, name.trim()],
        )?;
    }
    if let Some(line) = line {
        tx.execute(
            "UPDATE campaign_followup_people SET line = ?3, read_at = CASE WHEN line = ?3 THEN read_at END
              WHERE followup_id = ?1 AND email = ?2",
            params![id, email, line.trim()],
        )?;
    }
    if let Some(body) = body {
        tx.execute(
            "UPDATE campaign_followup_people SET body = ?3, read_at = NULL WHERE followup_id = ?1 AND email = ?2",
            params![id, email, body],
        )?;
    }
    if let Some(out) = left_out {
        tx.execute(
            "UPDATE campaign_followup_people SET left_out = ?3 WHERE followup_id = ?1 AND email = ?2",
            params![id, email, out],
        )?;
    }
    Ok(())
}

/// The user read this person's whole draft.
pub fn mark_read(tx: &Transaction, id: i64, email: &str, now: Millis) -> StoreResult<()> {
    unqueued(tx, id)?;
    tx.execute(
        "UPDATE campaign_followup_people SET read_at = COALESCE(read_at, ?3) WHERE followup_id = ?1 AND email = ?2",
        params![id, email, now],
    )?;
    Ok(())
}

/// Every per-person part has been put in front of the user.
pub fn parts_shown(tx: &Transaction, id: i64, now: Millis) -> StoreResult<()> {
    unqueued(tx, id)?;
    tx.execute(
        "UPDATE campaign_followups SET parts_shown_at = COALESCE(parts_shown_at, ?2) WHERE id = ?1",
        params![id, now],
    )?;
    Ok(())
}

/// What the review still lacks before the follow-up may be queued, in
/// words; `None` when it is complete.
pub fn review_missing(f: &FollowUp) -> Option<String> {
    let going: Vec<&Person> = f.people.iter().filter(|p| !p.left_out).collect();
    if going.is_empty() {
        return Some("Nobody is left to send it to".into());
    }
    if f.approved_at.is_none() {
        return Some("Approve the text first".into());
    }
    let need = going.len().min(MIN_READ as usize);
    let read = going.iter().filter(|p| p.read_at.is_some()).count();
    if read < need {
        let left = need - read;
        return Some(format!("Read {left} more whole draft{}", if left == 1 { "" } else { "s" }));
    }
    if f.parts_shown_at.is_none() {
        return Some("Look over each person's part".into());
    }
    None
}

/// Queue a reviewed follow-up: its people wait to be sent. Refused until
/// the review is complete (ADR 0027 line 4). Anyone who answered while it
/// was being reviewed is left out, and counted. Returns (queued, left out
/// because they answered). Sends nothing.
pub fn queue(tx: &Transaction, id: i64, now: Millis) -> StoreResult<(u32, u32)> {
    unqueued(tx, id)?;
    let Some(before) = get(tx, id)? else { return Err(StoreError::NotFound(format!("follow-up {id}"))) };
    if let Some(missing) = review_missing(&before) {
        return Err(StoreError::Invalid(missing));
    }
    campaigns::refresh(tx, before.campaign_id, now)?;
    if before.step == 0 {
        // The message is the campaign's from here on, and those struck
        // from it are left out of the campaign, with why.
        tx.execute(
            "UPDATE campaigns SET subject = ?2, body = ?3, updated_at = ?4 WHERE id = ?1",
            params![before.campaign_id, before.subject, before.body, now],
        )?;
        for p in before.people.iter().filter(|p| p.left_out && p.outcome.is_none()) {
            tx.execute(
                "UPDATE campaign_members SET state = 'left_out', by_user = 1, state_at = ?3,
                        note = 'Left out before it was sent'
                  WHERE campaign_id = ?1 AND email = ?2 AND state = 'not_sent'",
                params![before.campaign_id, p.email, now],
            )?;
        }
    }
    let (mut queued, mut answered) = (0, 0);
    for p in before.people.iter().filter(|p| !p.left_out && p.outcome.is_none()) {
        let n = tx.execute(
            "UPDATE campaign_members SET state = 'queued', state_at = ?3
              WHERE campaign_id = ?1 AND email = ?2 AND by_user = 0
                AND ((state = 'no_answer' AND step < ?4) OR (?4 = 0 AND state = 'not_sent'))",
            params![before.campaign_id, p.email, now, before.step],
        )?;
        if n > 0 {
            queued += 1;
        } else {
            let state: Option<String> = tx
                .prepare_cached("SELECT state FROM campaign_members WHERE campaign_id = ?1 AND email = ?2")?
                .query_row(params![before.campaign_id, p.email], |r| r.get(0))
                .optional()?;
            record(tx, id, &p.email, outcome_of(state.as_deref().unwrap_or("answered")), now)?;
            answered += 1;
        }
    }
    tx.execute("UPDATE campaign_followups SET queued_at = ?2 WHERE id = ?1", params![id, now])?;
    Ok((queued, answered))
}

/// Why someone in this state is not sent a follow-up.
fn outcome_of(state: &str) -> &'static str {
    match state {
        "bounced" => "bounced",
        "away" => "away",
        "asked_to_stop" | "left_out" => "stopped",
        _ => "answered",
    }
}

fn record(tx: &Transaction, id: i64, email: &str, outcome: &str, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaign_followup_people SET outcome = ?3, outcome_at = ?4 WHERE followup_id = ?1 AND email = ?2",
        params![id, email, outcome, now],
    )?;
    Ok(())
}

/// Drop a follow-up that is still being reviewed. Nobody was queued. A
/// first message nobody was sent takes its campaign with it: there is
/// nothing else to it yet. One that reached some people keeps them, and
/// those it did not reach are left out.
pub fn discard(tx: &Transaction, id: i64, now: Millis) -> StoreResult<()> {
    unqueued(tx, id)?;
    let (campaign_id, step): (i64, i64) = tx
        .prepare_cached("SELECT campaign_id, step FROM campaign_followups WHERE id = ?1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?)))?;
    if step != 0 {
        tx.execute("DELETE FROM campaign_followups WHERE id = ?1", [id])?;
        return Ok(());
    }
    let sent: bool = tx
        .prepare_cached(
            "SELECT EXISTS (SELECT 1 FROM campaign_members WHERE campaign_id = ?1 AND sent_at IS NOT NULL)",
        )?
        .query_row([campaign_id], |r| r.get(0))?;
    if !sent {
        return campaigns::delete(tx, campaign_id);
    }
    tx.execute(
        "UPDATE campaign_members SET state = 'left_out', by_user = 1, state_at = ?2, note = 'Not sent to'
          WHERE campaign_id = ?1 AND state = 'not_sent'",
        params![campaign_id, now],
    )?;
    tx.execute("UPDATE campaign_followup_people SET left_out = 1 WHERE followup_id = ?1 AND outcome IS NULL", [id])?;
    tx.execute("UPDATE campaign_followups SET queued_at = ?2 WHERE id = ?1", params![id, now])?;
    Ok(())
}

/// The next person a queued follow-up of this campaign is still to go to.
pub fn next(conn: &Connection, campaign_id: i64) -> StoreResult<Option<(i64, String)>> {
    Ok(conn
        .prepare_cached(
            "SELECT p.followup_id, p.email FROM campaign_followup_people p
               JOIN campaign_followups f ON f.id = p.followup_id
               JOIN campaigns c ON c.id = f.campaign_id
              WHERE f.campaign_id = ?1 AND c.status = 'running' AND f.queued_at IS NOT NULL
                AND p.left_out = 0 AND p.outcome IS NULL
              ORDER BY f.step, p.email LIMIT 1",
        )?
        .query_row([campaign_id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?)
}

/// The check immediately before a send (ADR 0027 line 2): this campaign
/// has not already written this step to the person, they have not asked
/// to be left alone, and they have not answered by any route. A reason
/// not to send is recorded as the person's outcome and their state
/// follows the mail; a check that cannot be made is a send not made.
pub fn check(tx: &Transaction, id: i64, email: &str, now: Millis) -> StoreResult<Check> {
    let Some(f) = get(tx, id)? else { return Ok(Check::Unchecked("the follow-up is gone".into())) };
    let Some(p) = f.people.iter().find(|p| p.email.eq_ignore_ascii_case(email)) else {
        return Ok(Check::Unchecked("they are not in this follow-up".into()));
    };
    if f.queued_at.is_none() {
        return Ok(Check::Unchecked("the follow-up has not been reviewed".into()));
    }
    if p.outcome.is_some() || p.left_out {
        return Ok(Check::Skip("written"));
    }
    let skip = |tx: &Transaction, outcome: &'static str| -> StoreResult<Check> {
        record(tx, id, email, outcome, now)?;
        campaigns::refresh(tx, f.campaign_id, now)?;
        Ok(Check::Skip(outcome))
    };
    let unchecked = |tx: &Transaction, why: &str| -> StoreResult<Check> {
        record(tx, id, email, "unchecked", now)?;
        release(tx, f.campaign_id, email, now)?;
        Ok(Check::Unchecked(why.to_owned()))
    };
    // A draft was already handed over for them and how it ended is not
    // known: it may have gone.
    let claimed: Option<i64> = tx
        .prepare_cached("SELECT draft_id FROM campaign_followup_people WHERE followup_id = ?1 AND email = ?2")?
        .query_row(params![id, email], |r| r.get(0))?;
    if claimed.is_some() {
        return unchecked(tx, "an earlier try to send it did not finish");
    }
    if campaigns::asked_to_stop(tx, email)? {
        tx.execute(
            "UPDATE campaign_members SET state = 'left_out', by_user = 1, state_at = ?3,
                    note = 'Asked not to be written to'
              WHERE campaign_id = ?1 AND email = ?2",
            params![f.campaign_id, email, now],
        )?;
        record(tx, id, email, "stopped", now)?;
        return Ok(Check::Skip("stopped"));
    }
    if f.step == 0 {
        return check_first(tx, &f, p, now);
    }
    type Member = (Option<MessageId>, Option<Millis>, i64, Option<Millis>, String, bool);
    let member: Option<Member> = tx
        .prepare_cached(
            "SELECT message_id, sent_at, step, handled_at, state, by_user FROM campaign_members
              WHERE campaign_id = ?1 AND email = ?2",
        )?
        .query_row(params![f.campaign_id, email], |r| {
            Ok((r.get::<_, Option<String>>(0)?.map(MessageId), r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?))
        })
        .optional()?;
    let Some((Some(message_id), Some(sent_at), step, handled_at, state, by_user)) = member else {
        return unchecked(tx, "the campaign's message to them is not known");
    };
    if step >= f.step {
        return skip(tx, "written");
    }
    // The user gave them a state meanwhile: theirs stands.
    if by_user {
        return skip(tx, outcome_of(&state));
    }
    let standing = waiting::standing(tx, &message_id.0, sent_at)?;
    let Some(who) = standing.asked.iter().find(|a| a.email.eq_ignore_ascii_case(email)) else {
        return unchecked(tx, "the campaign's message to them is not on this Mac");
    };
    match campaigns::state_of(&standing, who, handled_at).0 {
        "no_answer" => {}
        other => return skip(tx, outcome_of(other)),
    }
    Ok(Check::Send {
        message_id,
        email: p.email.clone(),
        name: p.name.clone(),
        body: render(p.body.as_deref().unwrap_or(&f.body), &p.name_part, &p.line),
    })
}

/// The check before a first message (ADR 0027 line 2): this campaign has
/// not already written to the person. They cannot have answered what has
/// not been sent; asked to stop was checked by the caller.
fn check_first(tx: &Transaction, f: &FollowUp, p: &Person, now: Millis) -> StoreResult<Check> {
    type Member = (Option<String>, Option<Millis>, String, bool);
    let member: Option<Member> = tx
        .prepare_cached(
            "SELECT message_id, sent_at, state, by_user FROM campaign_members WHERE campaign_id = ?1 AND email = ?2",
        )?
        .query_row(params![f.campaign_id, p.email], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
        .optional()?;
    let Some((message_id, sent_at, state, by_user)) = member else {
        record(tx, f.id, &p.email, "unchecked", now)?;
        return Ok(Check::Unchecked("they are no longer in this campaign".into()));
    };
    if message_id.is_some() || sent_at.is_some() {
        record(tx, f.id, &p.email, "written", now)?;
        return Ok(Check::Skip("written"));
    }
    // The user gave them a state meanwhile (left out): theirs stands.
    if by_user || !matches!(state.as_str(), "queued" | "delayed") {
        record(tx, f.id, &p.email, "stopped", now)?;
        return Ok(Check::Skip("stopped"));
    }
    // Sent holds this campaign's message to them already (a try whose end
    // was not recorded, or another Mac): it is theirs, and not sent again.
    if first_in_sent(tx, f.campaign_id, &f.subject, &p.email)?.is_some() {
        sent(tx, f.id, &p.email, now)?;
        tx.execute(
            "UPDATE campaign_followup_people SET outcome = 'written' WHERE followup_id = ?1 AND email = ?2",
            params![f.id, p.email],
        )?;
        return Ok(Check::Skip("written"));
    }
    Ok(Check::New {
        email: p.email.clone(),
        name: p.name.clone(),
        subject: f.subject.clone(),
        body: render(p.body.as_deref().unwrap_or(&f.body), &p.name_part, &p.line),
    })
}

/// The campaign's first message to a person as Sent holds it: its id, its
/// conversation, the id it was sent under, and when.
type InSent = (String, String, Option<String>, Millis);
fn first_in_sent(conn: &Connection, campaign_id: i64, subject: &str, email: &str) -> StoreResult<Option<InSent>> {
    Ok(conn
        .prepare_cached(
            "SELECT x.gmail_id, t.gmail_id, x.rfc822_message_id, x.internal_date
               FROM messages x JOIN threads t ON t.id = x.thread_id
               JOIN participants p ON p.message_id = x.id AND p.role = 'to' AND p.email = ?3 COLLATE NOCASE
              WHERE x.is_sent_by_me = 1 AND x.is_draft = 0 AND x.subject = ?2
                AND x.internal_date >= (SELECT created_at FROM campaigns WHERE id = ?1)
              ORDER BY x.internal_date DESC, x.id DESC LIMIT 1",
        )?
        .query_row(params![campaign_id, subject, email], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
        .optional()?)
}

/// Someone a step will not reach this time is as they were before it was
/// queued: silent, or not yet sent to.
fn release(tx: &Transaction, campaign_id: i64, email: &str, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaign_members
            SET state = CASE WHEN sent_at IS NULL THEN 'not_sent' ELSE 'no_answer' END, state_at = ?3
          WHERE campaign_id = ?1 AND email = ?2 AND state IN ('queued', 'delayed')",
        params![campaign_id, email, now],
    )?;
    Ok(())
}

/// The draft a person's follow-up is about to be sent as: kept before it
/// is handed to the outbox, so a try that did not finish is never repeated
/// blind.
pub fn claim(tx: &Transaction, id: i64, email: &str, draft_id: i64) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaign_followup_people SET draft_id = ?3 WHERE followup_id = ?1 AND email = ?2",
        params![id, email, draft_id],
    )?;
    Ok(())
}

/// The follow-up went: the person is at this step, silent from now.
pub fn sent(tx: &Transaction, id: i64, email: &str, now: Millis) -> StoreResult<()> {
    let Some((campaign_id, step)): Option<(i64, i64)> = tx
        .prepare_cached("SELECT campaign_id, step FROM campaign_followups WHERE id = ?1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?
    else {
        return Ok(());
    };
    record(tx, id, email, "sent", now)?;
    if step == 0 {
        // The conversation it started, as Sent holds it. The mail service
        // gives the copy another id when it comes back; the id it was sent
        // under finds it again (`campaigns::refresh`).
        let subject: String =
            tx.prepare_cached("SELECT subject FROM campaign_followups WHERE id = ?1")?.query_row([id], |r| r.get(0))?;
        let found = first_in_sent(tx, campaign_id, &subject, email)?;
        let (message, thread, rfc, at) = match found {
            Some((m, t, rfc, at)) => (Some(m), Some(t), rfc, at),
            None => (None, None, None, now),
        };
        tx.execute(
            "UPDATE campaign_members
                SET message_id = ?3, thread_id = ?4, rfc822_id = ?5, sent_at = ?6, step = 0, step_at = ?6,
                    state = 'no_answer', state_at = ?7, labelled = 0
              WHERE campaign_id = ?1 AND email = ?2",
            params![campaign_id, email, message, thread, rfc, at, now],
        )?;
        tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![campaign_id, now])?;
        return Ok(());
    }
    tx.execute(
        "UPDATE campaign_members SET step = ?3, step_at = ?4, state = 'no_answer', state_at = ?4
          WHERE campaign_id = ?1 AND email = ?2",
        params![campaign_id, email, step, now],
    )?;
    tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![campaign_id, now])?;
    Ok(())
}

/// The send was refused before anything left (the outbox would not take
/// it): the person is delayed and will be tried again.
pub fn failed(tx: &Transaction, id: i64, email: &str, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaign_followup_people SET draft_id = NULL WHERE followup_id = ?1 AND email = ?2",
        params![id, email],
    )?;
    tx.execute(
        "UPDATE campaign_members SET state = 'delayed', state_at = ?3
          WHERE email = ?2 AND state = 'queued'
            AND campaign_id = (SELECT campaign_id FROM campaign_followups WHERE id = ?1)",
        params![id, email, now],
    )?;
    Ok(())
}

/// How a campaign's latest queued follow-up stands; `None` before one is queued.
pub fn progress(conn: &Connection, campaign_id: i64) -> StoreResult<Option<Progress>> {
    let Some((id, step)): Option<(i64, i64)> = conn
        .prepare_cached(
            "SELECT id, step FROM campaign_followups WHERE campaign_id = ?1 AND queued_at IS NOT NULL
              ORDER BY queued_at DESC, id DESC LIMIT 1",
        )?
        .query_row([campaign_id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?
    else {
        return Ok(None);
    };
    let mut out = Progress { step, ..Default::default() };
    let mut q = conn.prepare_cached(
        "SELECT outcome, COUNT(*) FROM campaign_followup_people WHERE followup_id = ?1 AND left_out = 0 GROUP BY outcome",
    )?;
    for row in q.query_map([id], |r| Ok((r.get::<_, Option<String>>(0)?, r.get::<_, u32>(1)?)))? {
        let (outcome, n) = row?;
        match outcome.as_deref() {
            None => out.waiting += n,
            Some("sent") | Some("written") => out.sent += n,
            Some("stopped") => out.stopped += n,
            Some("unchecked") => out.unchecked += n,
            Some(_) => out.answered += n,
        }
    }
    Ok(Some(out))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Db;
    use crate::campaigns::tests::{DAY as D, NOW, Store, asked, message, states, store};

    /// The six asked five days ago (Ana and Eli answered, Ben has had his
    /// answer, Cy bounced, Di is away, Fay is silent) and four more who are
    /// silent, adopted as a campaign.
    fn campaign(db: &Db) -> i64 {
        let mut threads = asked(db);
        for (thread, to) in [
            ("c-gil", "gil@example.com"),
            ("c-hal", "hal@example.com"),
            ("c-ivy", "ivy@example.com"),
            ("c-jo", "jo@example.com"),
        ] {
            message(db, thread, 0, "", to, "Would you be a design partner?", 5);
            threads.push(thread.to_owned());
        }
        db.write_blocking(move |tx| {
            let id = campaigns::adopt(tx, "Design partners", &threads, NOW)?.id;
            tx.execute("UPDATE campaign_members SET name = 'Fay Okoro' WHERE email = 'fay@example.com'", [])?;
            Ok(id)
        })
        .unwrap()
    }

    fn state(db: &Db, id: i64, email: &str) -> String {
        states(db, id).into_iter().find(|(e, _)| e == email).unwrap().1
    }

    #[test]
    fn a_text_is_each_persons_with_their_name_and_line_or_without() {
        assert_eq!(render("Hello {name},\n\nStill keen?", "Fay", ""), "Hello Fay,\n\nStill keen?");
        // Nothing known: the greeting stands without a name, no placeholder.
        assert_eq!(render("Hello {name},\n\nStill keen?", " ", ""), "Hello,\n\nStill keen?");
        assert_eq!(
            render("Hello {name},\n\nStill keen?", "Fay", " Good to see you in Leeds. "),
            "Hello Fay,\n\nGood to see you in Leeds.\n\nStill keen?"
        );
        assert_eq!(render("Still keen?", "", "One line"), "Still keen?\n\nOne line");
        assert_eq!(name_part("Fay Okoro"), "Fay");
        assert_eq!(name_part("fay@example.com"), "", "an address is not a name");
        assert_eq!(name_part("  "), "");
    }

    #[test]
    fn a_follow_up_is_due_to_the_silent_and_cannot_be_queued_before_its_review() {
        let Store(_, db) = &store("followup-review");
        let id = campaign(db);
        // Not yet: five days have not passed.
        assert_eq!(db.read_blocking(move |c| due(c, id, NOW - D)).unwrap(), None);
        // Fay, Gil, Hal, Ivy and Jo are silent; the rest answered, bounced or are away.
        assert_eq!(db.read_blocking(move |c| due(c, id, NOW)).unwrap(), Some(Due { step: 1, people: 5, days: 5 }));
        let f = db.write_blocking(move |tx| begin(tx, id, NOW)).unwrap().unwrap();
        assert_eq!(db.write_blocking(move |tx| begin(tx, id, NOW)).unwrap(), Some(f), "the same one, gone on with");
        let got = db.read_blocking(move |c| get(c, f)).unwrap().unwrap();
        assert_eq!(got.people.len(), 5);
        let fay = got.people.iter().find(|p| p.email == "fay@example.com").unwrap();
        assert_eq!((fay.name_part.as_str(), fay.subject.as_str()), ("Fay", "Would you be a design partner?"));
        assert_eq!(
            got.people.iter().find(|p| p.email == "gil@example.com").unwrap().name_part,
            "",
            "only an address is known"
        );
        assert_eq!(state(db, id, "fay@example.com"), "no_answer", "reviewing queues nobody");

        // Each part of the review is asked for, by the store itself.
        let refused = |db: &Db| db.write_blocking(move |tx| queue(tx, f, NOW)).unwrap_err().to_string();
        assert!(refused(db).contains("Approve the text first"), "{}", refused(db));
        db.write_blocking(move |tx| set_body(tx, f, "Hello {name},\n\nStill keen?")).unwrap();
        db.write_blocking(move |tx| approve(tx, f, NOW)).unwrap();
        assert!(refused(db).contains("Read 5 more whole drafts"), "{}", refused(db));
        for email in ["fay@example.com", "gil@example.com", "hal@example.com", "ivy@example.com"] {
            db.write_blocking(move |tx| mark_read(tx, f, email, NOW)).unwrap();
        }
        assert!(refused(db).contains("Read 1 more whole draft"), "{}", refused(db));
        db.write_blocking(move |tx| mark_read(tx, f, "jo@example.com", NOW)).unwrap();
        assert!(refused(db).contains("Look over each person"), "{}", refused(db));
        db.write_blocking(move |tx| parts_shown(tx, f, NOW)).unwrap();

        // A changed text is a different text: approval and reads are taken back.
        db.write_blocking(move |tx| set_body(tx, f, "Hello {name},\n\nAre you still keen?")).unwrap();
        assert!(refused(db).contains("Approve the text first"));
        db.write_blocking(move |tx| approve(tx, f, NOW)).unwrap();
        assert!(refused(db).contains("Read 5 more"));
        // Jo is left out, so four go and four are to be read; Fay gets a line.
        db.write_blocking(move |tx| {
            set_person(tx, f, "jo@example.com", None, None, None, Some(true))?;
            for email in ["fay@example.com", "gil@example.com", "hal@example.com", "ivy@example.com"] {
                mark_read(tx, f, email, NOW)?;
            }
            set_person(tx, f, "fay@example.com", None, Some("Good to see you in Leeds."), None, None)
        })
        .unwrap();
        assert!(refused(db).contains("Read 1 more"), "a changed part is unread again");
        db.write_blocking(move |tx| mark_read(tx, f, "fay@example.com", NOW)).unwrap();

        // Ivy answers while it is being reviewed: left out, and counted.
        message(db, "c-ivy", 1, "ivy@example.com", "", "Re: Would you be a design partner?", 0);
        assert_eq!(db.write_blocking(move |tx| queue(tx, f, NOW + 1)).unwrap(), (3, 1));
        assert_eq!(state(db, id, "fay@example.com"), "queued");
        assert_eq!(state(db, id, "ivy@example.com"), "to_answer");
        assert_eq!(state(db, id, "jo@example.com"), "no_answer", "left out of this follow-up, still silent");
        let p = db.read_blocking(move |c| progress(c, id)).unwrap().unwrap();
        assert_eq!((p.step, p.waiting, p.sent, p.answered), (1, 3, 0, 1));
        // Queued once: it cannot be changed or queued again, and the mail does not unqueue the silent.
        assert!(db.write_blocking(move |tx| set_body(tx, f, "Other")).is_err());
        assert!(db.write_blocking(move |tx| queue(tx, f, NOW + 2)).is_err());
        db.write_blocking(move |tx| campaigns::refresh(tx, id, NOW + 3)).unwrap();
        assert_eq!(state(db, id, "gil@example.com"), "queued");
        // Jo was left out and is still silent, but the step is not offered
        // again while its follow-up has people to go to.
        assert_eq!(db.read_blocking(move |c| due(c, id, NOW + 3)).unwrap(), None);
        assert_eq!(db.write_blocking(move |tx| begin(tx, id, NOW + 3)).unwrap(), None);
    }

    /// A follow-up to the silent five, reviewed and queued.
    fn queued(db: &Db) -> (i64, i64) {
        let id = campaign(db);
        let f = db
            .write_blocking(move |tx| {
                let f = begin(tx, id, NOW)?.unwrap();
                approve(tx, f, NOW)?;
                for p in get(tx, f)?.unwrap().people {
                    mark_read(tx, f, &p.email, NOW)?;
                }
                parts_shown(tx, f, NOW)?;
                queue(tx, f, NOW)?;
                Ok(f)
            })
            .unwrap();
        (id, f)
    }

    #[test]
    fn each_send_is_checked_and_one_who_answered_by_another_route_is_skipped() {
        let Store(_, db) = &store("followup-check");
        let (id, f) = queued(db);
        assert_eq!(db.read_blocking(move |c| next(c, id)).unwrap(), Some((f, "fay@example.com".to_owned())));

        // Fay is still silent: her text, with her name, on the campaign's message.
        let fay = db.write_blocking(move |tx| check(tx, f, "fay@example.com", NOW)).unwrap();
        let Check::Send { message_id, body, .. } = fay else { panic!("{fay:?}") };
        assert_eq!(message_id.0, "c-fay-0");
        assert!(body.starts_with("Hello Fay,\n\n"), "{body}");
        // Handed to the outbox and gone: she is at step 1, silent from now.
        db.write_blocking(move |tx| {
            claim(tx, f, "fay@example.com", 41)?;
            sent(tx, f, "fay@example.com", NOW)
        })
        .unwrap();
        assert_eq!(state(db, id, "fay@example.com"), "no_answer");
        assert_eq!(db.write_blocking(move |tx| check(tx, f, "fay@example.com", NOW)).unwrap(), Check::Skip("written"));

        // Gil answers under the same subject in a new conversation: skipped.
        message(db, "c-gil-new", 0, "gil@example.com", "", "Would you be a design partner?", 0);
        assert_eq!(
            db.write_blocking(move |tx| check(tx, f, "gil@example.com", NOW + 1)).unwrap(),
            Check::Skip("answered")
        );
        assert_eq!(state(db, id, "gil@example.com"), "to_answer");

        // Hal asked another campaign to stop: never written to, by any.
        db.write_blocking(|tx| {
            tx.execute("INSERT INTO asked_to_stop (email, at) VALUES ('HAL@example.com', ?1)", [NOW])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(
            db.write_blocking(move |tx| check(tx, f, "hal@example.com", NOW + 1)).unwrap(),
            Check::Skip("stopped")
        );
        assert_eq!(state(db, id, "hal@example.com"), "left_out");

        // The user gave Ivy a state meanwhile: theirs stands, nothing goes.
        db.write_blocking(move |tx| campaigns::set_state(tx, id, "ivy@example.com", Some("declined"), NOW)).unwrap();
        assert_eq!(
            db.write_blocking(move |tx| check(tx, f, "ivy@example.com", NOW + 1)).unwrap(),
            Check::Skip("answered")
        );

        let p = db.read_blocking(move |c| progress(c, id)).unwrap().unwrap();
        assert_eq!((p.waiting, p.sent, p.answered, p.stopped, p.unchecked), (1, 1, 2, 1, 0));
        assert_eq!(db.read_blocking(move |c| next(c, id)).unwrap(), Some((f, "jo@example.com".to_owned())));

        // Five days on, Fay is still silent: the second follow-up is due to
        // her alone (Jo is still queued for the first), and there is no third.
        let later = NOW + 5 * D;
        assert_eq!(db.read_blocking(move |c| due(c, id, later)).unwrap().map(|d| (d.step, d.people)), Some((2, 1)));
        let second = db.write_blocking(move |tx| begin(tx, id, later)).unwrap().unwrap();
        let people = db.read_blocking(move |c| get(c, second)).unwrap().unwrap().people;
        assert_eq!(people.iter().map(|p| p.email.as_str()).collect::<Vec<_>>(), ["fay@example.com"]);
        db.write_blocking(move |tx| {
            discard(tx, second, NOW)?;
            tx.execute("UPDATE campaign_members SET step = 2 WHERE email = 'fay@example.com'", [])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(db.read_blocking(move |c| due(c, id, later + 9 * D)).unwrap(), None);
    }

    #[test]
    fn a_check_that_cannot_be_made_sends_nothing() {
        let Store(_, db) = &store("followup-unchecked");
        let (id, f) = queued(db);
        // The campaign's message to Fay is not on this Mac.
        db.write_blocking(|tx| {
            tx.execute("DELETE FROM messages WHERE gmail_id = 'c-fay-0'", [])?;
            Ok(())
        })
        .unwrap();
        let fay = db.write_blocking(move |tx| check(tx, f, "fay@example.com", NOW)).unwrap();
        assert!(matches!(fay, Check::Unchecked(_)), "{fay:?}");
        assert_eq!(state(db, id, "fay@example.com"), "no_answer", "not queued any more, and not sent");

        // A draft was handed over for Gil and how it ended is not known:
        // not tried again blind.
        db.write_blocking(move |tx| claim(tx, f, "gil@example.com", 7)).unwrap();
        let gil = db.write_blocking(move |tx| check(tx, f, "gil@example.com", NOW)).unwrap();
        assert!(matches!(gil, Check::Unchecked(_)), "{gil:?}");
        // The outbox would not take Hal's: delayed, and tried again.
        db.write_blocking(move |tx| {
            claim(tx, f, "hal@example.com", 8)?;
            failed(tx, f, "hal@example.com", NOW)
        })
        .unwrap();
        assert_eq!(state(db, id, "hal@example.com"), "delayed");
        assert!(matches!(
            db.write_blocking(move |tx| check(tx, f, "hal@example.com", NOW)).unwrap(),
            Check::Send { .. }
        ));

        let p = db.read_blocking(move |c| progress(c, id)).unwrap().unwrap();
        assert_eq!((p.unchecked, p.sent, p.waiting), (2, 0, 3));
        // A follow-up not yet reviewed sends to nobody.
        let other = db
            .write_blocking(move |tx| {
                tx.execute("UPDATE campaign_followups SET queued_at = NULL WHERE id = ?1", [f])?;
                check(tx, f, "ivy@example.com", NOW)
            })
            .unwrap();
        assert!(matches!(other, Check::Unchecked(_)), "{other:?}");
    }
}
