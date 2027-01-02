//! Campaigns (ADR 0027, spec §14.17): one ask to many people, each person
//! in one state. A campaign is adopted from conversations already sent:
//! each person's state is worked out from what followed, and worked out
//! again on every look until the user sets it.

use mail_domain::{LabelId, Millis, ThreadId};
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::error::StoreResult;
use crate::waiting::{self, Asked, Standing};

/// Every state, in the order a campaign's page lists them: what the user
/// has to do first, then who is still to answer, then what is settled.
pub const STATES: [&str; 13] = [
    "to_answer",
    "question",
    "no_answer",
    "queued",
    "delayed",
    "not_sent",
    "away",
    "bounced",
    "answered",
    "agreed",
    "declined",
    "asked_to_stop",
    "left_out",
];

/// What Kaluta may read a reply as (`proposed`); `none` is a reply read
/// with nothing to propose.
pub const PROPOSED: [&str; 5] = ["agreed", "question", "declined", "asked_to_stop", "none"];

/// The states only the user gives a person.
pub const USER_STATES: [&str; 5] = ["agreed", "question", "declined", "asked_to_stop", "left_out"];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CampaignRow {
    pub id: i64,
    pub name: String,
    pub aim: String,
    pub aim_count: Option<i64>,
    pub kind: String,
    pub label_id: Option<String>,
    pub status: String,
    pub created_at: Millis,
    pub updated_at: Millis,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MemberRow {
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    pub thread_id: Option<String>,
    pub message_id: Option<String>,
    pub state: String,
    pub by_user: bool,
    pub step: i64,
    pub sent_at: Option<Millis>,
    pub state_at: Millis,
    pub note: String,
    /// The start of what they last wrote since the campaign's message,
    /// in its conversation or another; empty when they have not.
    pub last_said: String,
    /// They wrote after the user last wrote to them or dealt with them in
    /// a round: the round's next set has them.
    pub owed: bool,
}

/// One reply for the round: a person owed an answer in a running campaign.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RoundItem {
    pub campaign_id: i64,
    pub campaign: String,
    pub aim: String,
    pub thread_id: String,
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    pub state: String,
    pub by_user: bool,
    /// What Kaluta read their latest reply as, when it has read it and
    /// the user has given no state: `agreed`, `question`, `declined` or
    /// `asked_to_stop`. The first three are also `state`; asked to stop
    /// is only said, until the user confirms it.
    pub proposed: Option<String>,
    /// Why, in one line.
    pub proposed_reason: String,
}

/// A reply Kaluta has not read yet: a person owed an answer in a running
/// campaign whose state the user has not given.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UnreadReply {
    pub campaign_id: i64,
    pub aim: String,
    pub email: String,
    /// The conversation the reply is in, and the reply (provider ids).
    pub thread_id: String,
    pub message_id: String,
}

/// What adopting made.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Adopted {
    pub id: i64,
    /// People in the campaign.
    pub people: u32,
    /// Conversations with nothing sent by the user, left out.
    pub skipped: u32,
    /// The conversations that are in it (provider thread ids), to label.
    pub thread_ids: Vec<String>,
}

const COLUMNS: &str = "id, name, aim, aim_count, kind, label_id, status, created_at, updated_at";

fn campaign(r: &rusqlite::Row) -> rusqlite::Result<CampaignRow> {
    Ok(CampaignRow {
        id: r.get(0)?,
        name: r.get(1)?,
        aim: r.get(2)?,
        aim_count: r.get(3)?,
        kind: r.get(4)?,
        label_id: r.get(5)?,
        status: r.get(6)?,
        created_at: r.get(7)?,
        updated_at: r.get(8)?,
    })
}

/// Campaigns, running first, then newest first.
pub fn list(conn: &Connection) -> StoreResult<Vec<CampaignRow>> {
    let mut q = conn.prepare_cached(&format!(
        "SELECT {COLUMNS} FROM campaigns ORDER BY status = 'ended', created_at DESC, id DESC"
    ))?;
    Ok(q.query_map([], campaign)?.collect::<Result<_, _>>()?)
}

pub fn get(conn: &Connection, id: i64) -> StoreResult<Option<CampaignRow>> {
    Ok(conn
        .prepare_cached(&format!("SELECT {COLUMNS} FROM campaigns WHERE id = ?1"))?
        .query_row([id], campaign)
        .optional()?)
}

/// How many people are in each state, in the order of [`STATES`], without
/// the states nobody is in.
pub fn counts(conn: &Connection, id: i64) -> StoreResult<Vec<(String, u32)>> {
    let mut q =
        conn.prepare_cached("SELECT state, COUNT(*) FROM campaign_members WHERE campaign_id = ?1 GROUP BY state")?;
    let found: Vec<(String, u32)> = q.query_map([id], |r| Ok((r.get(0)?, r.get(1)?)))?.collect::<Result<_, _>>()?;
    Ok(STATES.iter().filter_map(|s| found.iter().find(|(state, _)| state == s).cloned()).collect())
}

/// A campaign's people: by state in the order of [`STATES`], and within a
/// state whoever changed last first.
pub fn members(conn: &Connection, id: i64) -> StoreResult<Vec<MemberRow>> {
    let mut q = conn.prepare_cached(
        "SELECT m.email, COALESCE(NULLIF(m.name, ''), m.email), m.thread_id, m.message_id, m.state, m.by_user,
                m.step, m.sent_at, m.state_at, m.note, m.owed,
                COALESCE((SELECT x.snippet FROM messages x
                           WHERE x.is_sent_by_me = 0 AND x.is_draft = 0
                             AND m.sent_at IS NOT NULL
                             AND x.from_email = m.email COLLATE NOCASE
                             AND x.internal_date > m.sent_at
                           ORDER BY x.internal_date DESC LIMIT 1), '')
           FROM campaign_members m WHERE m.campaign_id = ?1",
    )?;
    let mut rows: Vec<MemberRow> = q
        .query_map([id], |r| {
            Ok(MemberRow {
                email: r.get(0)?,
                name: r.get(1)?,
                thread_id: r.get(2)?,
                message_id: r.get(3)?,
                state: r.get(4)?,
                by_user: r.get(5)?,
                step: r.get(6)?,
                sent_at: r.get(7)?,
                state_at: r.get(8)?,
                note: r.get(9)?,
                owed: r.get(10)?,
                last_said: r.get(11)?,
            })
        })?
        .collect::<Result<_, _>>()?;
    let place = |s: &str| STATES.iter().position(|x| *x == s).unwrap_or(STATES.len());
    rows.sort_by(|a, b| {
        place(&a.state).cmp(&place(&b.state)).then(b.state_at.cmp(&a.state_at)).then(a.name.cmp(&b.name))
    });
    Ok(rows)
}

/// The state what followed gives one of the people a message asked, and
/// whether they are owed an answer. `handled_at`: when a round last dealt
/// with them without the user writing.
pub(crate) fn state_of(s: &Standing, who: &Asked, handled_at: Option<Millis>) -> (&'static str, bool) {
    // Asked alone or with others who all see the answers: anyone's answer
    // in the conversation is theirs. Each on their own: only their own.
    let answered = s.answered.contains(who) || (!s.each && s.any_answer);
    if answered {
        // Their answer has had the user's since (or the user's decision
        // that it needs none), or still wants one. An answer in another
        // conversation wants one until the user writes in the campaign's
        // own.
        if s.user_last_at.max(handled_at) >= s.last_answer_at { ("answered", false) } else { ("to_answer", true) }
    } else if s.bounced && s.asked.len() == 1 {
        ("bounced", false)
    } else if s.automatic && s.asked.len() == 1 {
        ("away", false)
    } else {
        ("no_answer", false)
    }
}

/// Make a campaign of conversations already sent: every person the
/// user's message in each asked becomes one of its people, in the state
/// what followed gives them. A person met twice is in it once, by their
/// first conversation. Sends nothing.
///
/// Which message is the campaign's: the campaign began at the earliest of
/// the conversations' last sends, and in each conversation it is the
/// user's first message from then on. (A search gives conversations, not
/// messages; this holds for a new conversation with each person and for
/// replies sent together on older ones.)
pub fn adopt(tx: &Transaction, name: &str, thread_ids: &[String], now: Millis) -> StoreResult<Adopted> {
    let mut last_send = tx.prepare_cached(
        "SELECT MAX(m.internal_date) FROM messages m JOIN threads t ON t.id = m.thread_id
              WHERE t.gmail_id = ?1 AND m.is_sent_by_me = 1 AND m.is_draft = 0",
    )?;
    let mut sends: Vec<(&String, Millis)> = Vec::new();
    let mut skipped = 0;
    for thread in thread_ids {
        match last_send.query_row([thread], |r| r.get::<_, Option<Millis>>(0))? {
            Some(at) => sends.push((thread, at)),
            None => skipped += 1,
        }
    }
    let began = sends.iter().map(|(_, at)| *at).min().unwrap_or(now);

    tx.execute("INSERT INTO campaigns (name, created_at, updated_at) VALUES (?1, ?2, ?2)", params![name.trim(), now])?;
    let id = tx.last_insert_rowid();

    let mut first_from = tx.prepare_cached(
        "SELECT m.gmail_id, m.internal_date,
                m.internal_date > (SELECT MIN(x.internal_date) FROM messages x WHERE x.thread_id = m.thread_id)
           FROM messages m JOIN threads t ON t.id = m.thread_id
          WHERE t.gmail_id = ?1 AND m.is_sent_by_me = 1 AND m.is_draft = 0 AND m.internal_date >= ?2
          ORDER BY m.internal_date, m.id LIMIT 1",
    )?;
    let mut add = tx.prepare_cached(
        "INSERT OR IGNORE INTO campaign_members
                (campaign_id, email, name, thread_id, message_id, state, sent_at, state_at, owed, step_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?7)",
    )?;
    let (mut people, mut replies, mut threads) = (0, 0, Vec::new());
    // Oldest send first, so a person met twice keeps their first conversation.
    sends.sort_by_key(|(_, at)| *at);
    for (thread, _) in &sends {
        let (message, sent_at, is_reply): (String, Millis, bool) =
            first_from.query_row(params![thread, began], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
        let standing = waiting::standing(tx, &message, sent_at)?;
        let mut any = false;
        for who in &standing.asked {
            let name = if who.name == who.email { "" } else { who.name.as_str() };
            let (state, owed) = state_of(&standing, who, None);
            if add.execute(params![id, who.email, name, thread, message, state, sent_at, now, owed])? > 0 {
                people += 1;
                any = true;
            }
        }
        if any {
            threads.push((*thread).clone());
            replies += u32::from(is_reply);
        }
    }
    if replies * 2 > threads.len() as u32 {
        tx.execute("UPDATE campaigns SET kind = 'reply' WHERE id = ?1", [id])?;
    }
    Ok(Adopted { id, people, skipped, thread_ids: threads })
}

/// Work out again the state of everyone whose state the user has not
/// set, from what has followed since. Returns how many changed.
pub fn refresh(tx: &Transaction, id: i64, now: Millis) -> StoreResult<u32> {
    // A message Kaluta sent for this campaign is known by the id it was
    // sent under: the copy that came back from the mail service (under
    // another id, in a conversation of the service's naming) is the one
    // to follow.
    const COPY: &str = "FROM messages x JOIN threads t ON t.id = x.thread_id
                        WHERE x.rfc822_message_id = campaign_members.rfc822_id
                        ORDER BY x.gmail_id LIKE 'local-%', x.id DESC LIMIT 1";
    tx.execute(
        &format!(
            "UPDATE campaign_members
                SET message_id = (SELECT x.gmail_id {COPY}), thread_id = (SELECT t.gmail_id {COPY})
              WHERE campaign_id = ?1 AND rfc822_id IS NOT NULL
                AND EXISTS (SELECT 1 FROM messages x WHERE x.rfc822_message_id = campaign_members.rfc822_id)"
        ),
        [id],
    )?;
    let mut q = tx.prepare_cached(&format!(
        "SELECT m.email, m.message_id, m.sent_at, m.state, m.by_user, m.handled_at, m.owed,
                CASE WHEN m.proposed_for = {REPLY_MESSAGE} THEN m.proposed END
           FROM campaign_members m
          WHERE m.campaign_id = ?1 AND m.message_id IS NOT NULL AND m.sent_at IS NOT NULL AND m.state <> 'left_out'"
    ))?;
    type Row = (String, String, Millis, String, bool, Option<Millis>, bool, Option<String>);
    let rows: Vec<Row> = q
        .query_map([id], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?, r.get(7)?))
        })?
        .collect::<Result<_, _>>()?;
    let mut changed = 0;
    let mut standings: Vec<(String, Standing)> = Vec::new();
    for (email, message, sent_at, state, by_user, handled_at, owed, proposed) in rows {
        if !standings.iter().any(|(m, _)| *m == message) {
            standings.push((message.clone(), waiting::standing(tx, &message, sent_at)?));
        }
        let standing = &standings.iter().find(|(m, _)| *m == message).expect("just pushed").1;
        // The message is gone from the store (deleted, or not yet synced
        // on this Mac): the state stays as it was.
        let Some(who) = standing.asked.iter().find(|a| a.email.eq_ignore_ascii_case(&email)) else { continue };
        let (now_state, now_owed) = state_of(standing, who, handled_at);
        // They answered, and Kaluta has read that answer as an outcome:
        // that is their state until the user says otherwise. Asked to
        // stop is never taken from a reading (ADR 0027).
        let now_state = match proposed.as_deref() {
            Some(p @ ("agreed" | "question" | "declined")) if matches!(now_state, "to_answer" | "answered") => {
                PROPOSED.iter().copied().find(|s| *s == p).unwrap_or(now_state)
            }
            _ => now_state,
        };
        // A state the user gave stays; whether they are owed an answer
        // still follows the mail.
        if by_user {
            if now_owed != owed {
                tx.execute(
                    "UPDATE campaign_members SET owed = ?3 WHERE campaign_id = ?1 AND email = ?2",
                    params![id, email, now_owed],
                )?;
                changed += 1;
            }
        } else if (state == "queued" || state == "delayed") && now_state == "no_answer" {
            // A follow-up is on its way to them: still silent, still queued.
        } else if now_state != state || now_owed != owed {
            tx.execute(
                "UPDATE campaign_members SET state = ?3, owed = ?4, state_at = CASE WHEN state = ?3 THEN state_at ELSE ?5 END
                  WHERE campaign_id = ?1 AND email = ?2",
                params![id, email, now_state, now_owed, now],
            )?;
            changed += 1;
        }
    }
    if changed > 0 {
        tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![id, now])?;
    }
    Ok(changed)
}

/// The conversation a person's reply is read in: where they last wrote
/// since the campaign's message (an answer may come as a new
/// conversation), else the campaign's own.
const REPLY_THREAD: &str = "COALESCE((SELECT t.gmail_id FROM messages x JOIN threads t ON t.id = x.thread_id
                                       WHERE x.is_sent_by_me = 0 AND x.is_draft = 0
                                         AND x.from_email = m.email COLLATE NOCASE
                                         AND x.internal_date > COALESCE(m.sent_at, 0)
                                       ORDER BY x.internal_date DESC, x.id DESC LIMIT 1), m.thread_id)";

/// A person's latest reply since the campaign's message (the provider's
/// message id); NULL when they have not written.
const REPLY_MESSAGE: &str = "(SELECT x.gmail_id FROM messages x
                               WHERE x.is_sent_by_me = 0 AND x.is_draft = 0
                                 AND x.from_email = m.email COLLATE NOCASE
                                 AND x.internal_date > COALESCE(m.sent_at, 0)
                               ORDER BY x.internal_date DESC, x.id DESC LIMIT 1)";

/// What Kaluta read the latest reply as, for a person whose state the
/// user has not given: nothing once they write again, or for `none`.
const READ_AS: &str =
    "CASE WHEN m.by_user = 0 AND m.proposed <> 'none' AND m.proposed_for = (SELECT x.gmail_id FROM messages x
                               WHERE x.is_sent_by_me = 0 AND x.is_draft = 0
                                 AND x.from_email = m.email COLLATE NOCASE
                                 AND x.internal_date > COALESCE(m.sent_at, 0)
                               ORDER BY x.internal_date DESC, x.id DESC LIMIT 1) THEN m.proposed END";

/// Replies Kaluta has not read: owed an answer in a running campaign, no
/// state from the user, and the latest reply not the one last read.
/// Oldest first, at most `limit`.
pub fn unread_replies(conn: &Connection, limit: usize) -> StoreResult<Vec<UnreadReply>> {
    let mut q = conn.prepare_cached(&format!(
        "SELECT c.id, c.aim, m.email, {REPLY_THREAD}, {REPLY_MESSAGE}
           FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
          WHERE c.status = 'running' AND m.owed = 1 AND m.by_user = 0 AND m.thread_id IS NOT NULL
            AND {REPLY_MESSAGE} IS NOT NULL
            AND COALESCE(m.proposed_for, '') <> {REPLY_MESSAGE}
          ORDER BY m.state_at, c.id, m.email LIMIT ?1"
    ))?;
    let rows = q.query_map([limit as i64], |r| {
        Ok(UnreadReply {
            campaign_id: r.get(0)?,
            aim: r.get(1)?,
            email: r.get(2)?,
            thread_id: r.get(3)?,
            message_id: r.get(4)?,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

/// Keep what Kaluta read a person's reply (`message_id`) as: one of
/// [`PROPOSED`], and why. The person's state follows (see [`refresh`]).
pub fn propose(
    tx: &Transaction,
    id: i64,
    email: &str,
    message_id: &str,
    proposed: &str,
    reason: &str,
    now: Millis,
) -> StoreResult<()> {
    if !PROPOSED.contains(&proposed) {
        return Err(rusqlite::Error::InvalidParameterName(format!("not a reading of a reply: {proposed}")).into());
    }
    tx.execute(
        "UPDATE campaign_members SET proposed = ?3, proposed_reason = ?4, proposed_for = ?5
          WHERE campaign_id = ?1 AND email = ?2 AND by_user = 0",
        params![id, email, proposed, reason, message_id],
    )?;
    refresh(tx, id, now)?;
    Ok(())
}

/// The replies owed across the running campaigns, for the round: one a
/// conversation (the one the reply is in), the campaigns oldest first, in
/// each the reply that has waited longest first.
pub fn round(conn: &Connection) -> StoreResult<Vec<RoundItem>> {
    let mut q = conn.prepare_cached(&format!(
        "SELECT c.id, c.name, c.aim, {REPLY_THREAD}, m.email, COALESCE(NULLIF(m.name, ''), m.email), m.state,
                m.by_user, {READ_AS}, m.proposed_reason
           FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
          WHERE c.status = 'running' AND m.owed = 1 AND m.thread_id IS NOT NULL
          ORDER BY c.created_at, c.id, m.state_at, m.email"
    ))?;
    let mut out: Vec<RoundItem> = Vec::new();
    for row in q.query_map([], round_item)? {
        let row = row?;
        if !out.iter().any(|r| r.thread_id == row.thread_id) {
            out.push(row);
        }
    }
    Ok(out)
}

fn round_item(r: &rusqlite::Row) -> rusqlite::Result<RoundItem> {
    Ok(RoundItem {
        campaign_id: r.get(0)?,
        campaign: r.get(1)?,
        aim: r.get(2)?,
        thread_id: r.get(3)?,
        email: r.get(4)?,
        name: r.get(5)?,
        state: r.get(6)?,
        by_user: r.get(7)?,
        proposed_reason: r.get::<_, Option<String>>(8)?.map_or_else(String::new, |_| r.get(9).unwrap_or_default()),
        proposed: r.get(8)?,
    })
}

/// The person a conversation stands for in a campaign (a running one
/// first), owed an answer or not: the campaign's own conversation with
/// them, or the one their reply is in.
pub fn on_thread(conn: &Connection, thread_id: &str) -> StoreResult<Option<RoundItem>> {
    Ok(conn
        .prepare_cached(&format!(
            "SELECT c.id, c.name, c.aim, ?1, m.email, COALESCE(NULLIF(m.name, ''), m.email), m.state, m.by_user,
                    {READ_AS}, m.proposed_reason
               FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
              WHERE m.thread_id = ?1 OR {REPLY_THREAD} = ?1
              ORDER BY c.status = 'ended', m.owed DESC, c.created_at, m.email LIMIT 1"
        ))?
        .query_row([thread_id], round_item)
        .optional()?)
}

/// The round dealt with a conversation's people (answered, or decided
/// that no answer is needed), or with `handled` false took that back.
/// They are owed nothing until they write again. Returns how many people.
pub fn handle(tx: &Transaction, thread_id: &str, handled: bool, now: Millis) -> StoreResult<usize> {
    // By the campaign's own conversation or the one the reply is in.
    let people: Vec<(i64, String)> = tx
        .prepare_cached(&format!(
            "SELECT m.campaign_id, m.email FROM campaign_members m WHERE m.thread_id = ?1 OR {REPLY_THREAD} = ?1"
        ))?
        .query_map([thread_id], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    for (id, email) in &people {
        tx.execute(
            "UPDATE campaign_members SET handled_at = ?3 WHERE campaign_id = ?1 AND email = ?2",
            params![id, email, handled.then_some(now)],
        )?;
    }
    let mut ids: Vec<i64> = people.iter().map(|(id, _)| *id).collect();
    ids.dedup();
    for id in ids {
        refresh(tx, id, now)?;
    }
    Ok(people.len())
}

/// How many people across the running campaigns have not answered yet.
/// (Those a follow-up is queued for are counted by their own state.)
pub fn still_to_hear(conn: &Connection) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached(
            "SELECT COUNT(*) FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
              WHERE c.status = 'running' AND m.state = 'no_answer'",
        )?
        .query_row([], |r| r.get(0))?)
}

/// How many of a campaign's people are owed an answer.
/// How many of a campaign's people it has written to (whatever followed).
pub fn sent_to(conn: &Connection, id: i64) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached("SELECT COUNT(*) FROM campaign_members WHERE campaign_id = ?1 AND sent_at IS NOT NULL")?
        .query_row([id], |r| r.get(0))?)
}

pub fn owed(conn: &Connection, id: i64) -> StoreResult<u32> {
    Ok(conn
        .prepare_cached("SELECT COUNT(*) FROM campaign_members WHERE campaign_id = ?1 AND owed = 1")?
        .query_row([id], |r| r.get(0))?)
}

/// The user gives a person a state (one of [`USER_STATES`]), or with
/// `None` hands it back to be worked out from the mail. *Asked to stop*
/// is also kept for the account. Returns whether the person is in the
/// campaign.
pub fn set_state(tx: &Transaction, id: i64, email: &str, state: Option<&str>, now: Millis) -> StoreResult<bool> {
    let changed = match state {
        Some(state) => {
            if !USER_STATES.contains(&state) {
                return Err(rusqlite::Error::InvalidParameterName(format!("not a state the user sets: {state}")).into());
            }
            tx.execute(
                // Giving the outcome deals with what they wrote: owed
                // nothing until they write again.
                "UPDATE campaign_members SET state = ?3, by_user = 1, state_at = ?4, handled_at = ?4, owed = 0
                  WHERE campaign_id = ?1 AND email = ?2",
                params![id, email, state, now],
            )?
        }
        None => tx.execute(
            "UPDATE campaign_members SET by_user = 0, state = 'no_answer', state_at = ?3, handled_at = NULL
              WHERE campaign_id = ?1 AND email = ?2",
            params![id, email, now],
        )?,
    };
    if changed == 0 {
        return Ok(false);
    }
    match state {
        Some("asked_to_stop") => {
            tx.execute(
                "INSERT INTO asked_to_stop (email, at, campaign_id) VALUES (?1, ?2, ?3)
                 ON CONFLICT (email) DO NOTHING",
                params![email, now, id],
            )?;
        }
        // Taken back in the campaign it was said in: taken back for the account.
        _ => {
            tx.execute("DELETE FROM asked_to_stop WHERE email = ?1 AND campaign_id = ?2", params![email, id])?;
        }
    }
    tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![id, now])?;
    if state.is_none() {
        refresh(tx, id, now)?;
    }
    Ok(true)
}

/// Whether this person asked not to be written to, in any campaign.
pub fn asked_to_stop(conn: &Connection, email: &str) -> StoreResult<bool> {
    Ok(conn.prepare_cached("SELECT 1 FROM asked_to_stop WHERE email = ?1")?.exists([email])?)
}

/// Conversations of labelled campaigns that do not carry the label yet
/// and that the mail service knows: (campaign, its label, conversation).
pub fn unlabelled(conn: &Connection) -> StoreResult<Vec<(i64, LabelId, ThreadId)>> {
    let mut q = conn.prepare_cached(
        "SELECT m.campaign_id, c.label_id, m.thread_id FROM campaign_members m JOIN campaigns c ON c.id = m.campaign_id
          WHERE c.label_id IS NOT NULL AND m.labelled = 0 AND m.thread_id IS NOT NULL
            AND m.thread_id NOT LIKE 'local-%'
          ORDER BY m.campaign_id LIMIT 200",
    )?;
    Ok(q.query_map([], |r| Ok((r.get(0)?, LabelId(r.get(1)?), ThreadId(r.get(2)?))))?.collect::<Result<_, _>>()?)
}

/// These conversations of a campaign carry its label now.
pub fn labelled(tx: &Transaction, id: i64, thread_ids: &[ThreadId]) -> StoreResult<()> {
    let mut q =
        tx.prepare_cached("UPDATE campaign_members SET labelled = 1 WHERE campaign_id = ?1 AND thread_id = ?2")?;
    for thread in thread_ids {
        q.execute(params![id, thread.as_str()])?;
    }
    Ok(())
}

pub fn set_label(tx: &Transaction, id: i64, label_id: &str) -> StoreResult<()> {
    tx.execute("UPDATE campaigns SET label_id = ?2 WHERE id = ?1", params![id, label_id])?;
    Ok(())
}

/// Remove a campaign and its people. The mail and its label stay.
pub fn delete(tx: &Transaction, id: i64) -> StoreResult<()> {
    tx.execute("DELETE FROM campaigns WHERE id = ?1", [id])?;
    Ok(())
}

/// Call a campaign something else. Its label keeps the name it was made
/// with. Returns whether there is such a campaign.
pub fn rename(tx: &Transaction, id: i64, name: &str, now: Millis) -> StoreResult<bool> {
    Ok(tx.execute("UPDATE campaigns SET name = ?2, updated_at = ?3 WHERE id = ?1", params![id, name.trim(), now])? > 0)
}

/// Say what the campaign is for; `count` is the number it is met at.
pub fn set_aim(tx: &Transaction, id: i64, aim: &str, count: Option<i64>, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaigns SET aim = ?2, aim_count = ?3, updated_at = ?4 WHERE id = ?1",
        params![id, aim.trim(), count, now],
    )?;
    Ok(())
}

/// End a campaign, or set it running again. Its people keep their states.
pub fn set_running(tx: &Transaction, id: i64, running: bool, now: Millis) -> StoreResult<()> {
    tx.execute(
        "UPDATE campaigns SET status = ?2, updated_at = ?3 WHERE id = ?1",
        params![id, if running { "running" } else { "ended" }, now],
    )?;
    Ok(())
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::Db;

    pub(crate) const NOW: Millis = 1_760_000_000_000;
    pub(crate) const DAY: Millis = 86_400_000;

    pub(crate) struct Store(pub(crate) std::path::PathBuf, pub(crate) Db);

    impl Drop for Store {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    pub(crate) fn store(name: &str) -> Store {
        let dir = std::env::temp_dir().join(format!("kaluta-campaigns-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        Store(dir, db)
    }

    /// A message in `thread` (made if new): the user's when `from` is
    /// empty, to `to`; else from `from`. `ago` days before [`NOW`].
    pub(crate) fn message(
        db: &Db,
        thread: &'static str,
        n: u32,
        from: &'static str,
        to: &'static str,
        subject: &'static str,
        ago: i64,
    ) {
        db.write_blocking(move |tx| {
            tx.execute("INSERT OR IGNORE INTO threads (gmail_id, subject) VALUES (?1, ?2)", params![thread, subject])?;
            let mine = from.is_empty();
            tx.execute(
                "INSERT INTO messages (thread_id, gmail_id, rfc822_message_id, from_email, subject, snippet, date,
                                       internal_date, is_sent_by_me)
                 SELECT id, ?1 || '-' || ?2, '<' || ?1 || '.' || ?2 || '@mail>', ?3, ?4, 'What ' || ?3 || ' wrote',
                        ?5, ?5, ?6
                   FROM threads WHERE gmail_id = ?1",
                params![thread, n, if mine { "me@example.com" } else { from }, subject, NOW - ago * DAY, mine],
            )?;
            if mine {
                tx.execute(
                    "INSERT INTO participants (message_id, role, position, name, email)
                     SELECT id, 'to', 0, '', ?3 FROM messages WHERE gmail_id = ?1 || '-' || ?2",
                    params![thread, n, to],
                )?;
            }
            Ok(())
        })
        .unwrap();
    }

    /// Six people asked five days ago, one conversation each, and what followed.
    pub(crate) fn asked(db: &Db) -> Vec<String> {
        for (thread, to) in [
            ("c-ana", "ana@example.com"),
            ("c-ben", "ben@example.com"),
            ("c-cy", "cy@example.com"),
            ("c-di", "di@example.com"),
            ("c-eli", "eli@example.com"),
            ("c-fay", "fay@example.com"),
        ] {
            message(db, thread, 0, "", to, "Would you be a design partner?", 5);
        }
        // Ana answered; Ben answered and the user wrote back; Cy's bounced;
        // Di is away; Eli answered under the same subject in a new
        // conversation; Fay has said nothing.
        message(db, "c-ana", 1, "ana@example.com", "", "Re: Would you be a design partner?", 2);
        message(db, "c-ben", 1, "ben@example.com", "", "Re: Would you be a design partner?", 3);
        message(db, "c-ben", 2, "", "ben@example.com", "Re: Would you be a design partner?", 2);
        message(db, "c-cy", 1, "mailer-daemon@example.com", "", "Undeliverable: Would you be a design partner?", 4);
        message(db, "c-di", 1, "di@example.com", "", "Automatic reply: Would you be a design partner?", 4);
        message(db, "c-eli-new", 0, "eli@example.com", "", "Would you be a design partner?", 1);
        ["c-ana", "c-ben", "c-cy", "c-di", "c-eli", "c-fay"].iter().map(|s| (*s).to_owned()).collect()
    }

    pub(crate) fn states(db: &Db, id: i64) -> Vec<(String, String)> {
        let mut out: Vec<(String, String)> =
            db.read_blocking(move |c| members(c, id)).unwrap().into_iter().map(|m| (m.email, m.state)).collect();
        out.sort();
        out
    }

    fn pairs(of: &[(&str, &str)]) -> Vec<(String, String)> {
        of.iter().map(|(a, b)| ((*a).to_owned(), (*b).to_owned())).collect()
    }

    #[test]
    fn adopting_gives_each_person_one_state_from_what_followed() {
        let Store(_, db) = &store("adopt");
        let mut threads = asked(db);
        // A conversation with nothing sent is left out, and Ana a second
        // time is still one person.
        message(db, "c-in", 0, "gus@example.com", "", "Hello", 4);
        message(db, "c-ana-again", 0, "", "ana@example.com", "Would you be a design partner?", 4);
        threads.extend(["c-in".to_owned(), "c-ana-again".to_owned()]);
        let made = db.write_blocking(move |tx| adopt(tx, " Design partners ", &threads, NOW)).unwrap();
        assert_eq!((made.people, made.skipped, made.thread_ids.len()), (6, 1, 6));
        assert_eq!(
            states(db, made.id),
            pairs(&[
                ("ana@example.com", "to_answer"),
                ("ben@example.com", "answered"),
                ("cy@example.com", "bounced"),
                ("di@example.com", "away"),
                ("eli@example.com", "to_answer"),
                ("fay@example.com", "no_answer"),
            ])
        );
        let id = made.id;
        let (row, by_state, people) =
            db.read_blocking(move |c| Ok((get(c, id)?.unwrap(), counts(c, id)?, members(c, id)?))).unwrap();
        assert_eq!((row.name.as_str(), row.kind.as_str(), row.status.as_str()), ("Design partners", "new", "running"));
        assert_eq!(
            by_state,
            pairs(&[("to_answer", "2"), ("no_answer", "1"), ("away", "1"), ("bounced", "1"), ("answered", "1")])
                .into_iter()
                .map(|(s, n)| (s, n.parse::<u32>().unwrap()))
                .collect::<Vec<_>>()
        );
        // Listed in the order of the states, with what each last said.
        assert_eq!(people[0].state, "to_answer");
        let ana = people.iter().find(|m| m.email == "ana@example.com").unwrap();
        assert_eq!((ana.thread_id.as_deref(), ana.last_said.as_str()), (Some("c-ana"), "What ana@example.com wrote"));
        assert_eq!(people.iter().find(|m| m.email == "fay@example.com").unwrap().last_said, "");
    }

    #[test]
    fn a_campaign_survives_a_quit_and_follows_the_mail() {
        let Store(dir, db) = &store("quit");
        let threads = asked(db);
        let id = db.write_blocking(move |tx| adopt(tx, "Design partners", &threads, NOW)).unwrap().id;
        let before = states(db, id);
        let reopened = Db::open(&dir.join("mail.sqlite")).unwrap();
        assert_eq!(states(&reopened, id), before);
        assert_eq!(reopened.read_blocking(list).unwrap().len(), 1);

        // Fay answers; the user writes back to Ana.
        message(&reopened, "c-fay", 1, "fay@example.com", "", "Re: Would you be a design partner?", 0);
        message(&reopened, "c-ana", 2, "", "ana@example.com", "Re: Would you be a design partner?", 0);
        assert_eq!(reopened.write_blocking(move |tx| refresh(tx, id, NOW)).unwrap(), 2);
        let now = states(&reopened, id);
        assert!(now.contains(&("fay@example.com".to_owned(), "to_answer".to_owned())));
        assert!(now.contains(&("ana@example.com".to_owned(), "answered".to_owned())));
        assert_eq!(reopened.write_blocking(move |tx| refresh(tx, id, NOW)).unwrap(), 0, "nothing new, nothing changed");
    }

    #[test]
    fn a_state_the_user_set_is_kept_and_asked_to_stop_is_for_the_account() {
        let Store(_, db) = &store("user");
        let threads = asked(db);
        let id = db.write_blocking(move |tx| adopt(tx, "Design partners", &threads, NOW)).unwrap().id;
        db.write_blocking(move |tx| {
            assert!(set_state(tx, id, "ana@example.com", Some("agreed"), NOW)?);
            assert!(set_state(tx, id, "FAY@example.com", Some("asked_to_stop"), NOW)?);
            assert!(!set_state(tx, id, "nobody@example.com", Some("agreed"), NOW)?);
            assert!(set_state(tx, id, "ben@example.com", Some("to_answer"), NOW).is_err(), "not the user's to set");
            Ok(())
        })
        .unwrap();
        // More mail does not move them.
        message(db, "c-fay", 1, "fay@example.com", "", "Re: Would you be a design partner?", 0);
        db.write_blocking(move |tx| refresh(tx, id, NOW)).unwrap();
        let now = states(db, id);
        assert!(now.contains(&("ana@example.com".to_owned(), "agreed".to_owned())));
        assert!(now.contains(&("fay@example.com".to_owned(), "asked_to_stop".to_owned())));
        assert!(db.read_blocking(|c| asked_to_stop(c, "fay@EXAMPLE.com")).unwrap());
        assert!(!db.read_blocking(|c| asked_to_stop(c, "ana@example.com")).unwrap());

        // Handed back: worked out from the mail again, and no longer stopped.
        db.write_blocking(move |tx| set_state(tx, id, "fay@example.com", None, NOW)).unwrap();
        assert!(states(db, id).contains(&("fay@example.com".to_owned(), "to_answer".to_owned())));
        assert!(!db.read_blocking(|c| asked_to_stop(c, "fay@example.com")).unwrap());
    }

    /// `oagc-kscm.11`: what Kaluta read a reply as is the person's state
    /// until the user gives one; they stay owed an answer; asked to stop
    /// is only ever said; and a later reply is read again.
    #[test]
    fn what_kaluta_read_a_reply_as_is_the_state_until_the_user_says() {
        let Store(_, db) = &store("proposed");
        let threads = asked(db);
        let id = db.write_blocking(move |tx| adopt(tx, "Design partners", &threads, NOW)).unwrap().id;
        let unread = |db: &Db| -> Vec<(String, String, String)> {
            db.read_blocking(|c| unread_replies(c, 10))
                .unwrap()
                .into_iter()
                .map(|u| (u.email, u.thread_id, u.message_id))
                .collect()
        };
        // Ana and Eli are owed an answer; nobody else's mail is read.
        assert_eq!(
            unread(db),
            [
                ("ana@example.com".to_owned(), "c-ana".to_owned(), "c-ana-1".to_owned()),
                ("eli@example.com".to_owned(), "c-eli-new".to_owned(), "c-eli-new-0".to_owned()),
            ]
        );
        db.write_blocking(move |tx| propose(tx, id, "ana@example.com", "c-ana-1", "agreed", "She says yes.", NOW))
            .unwrap();
        db.write_blocking(move |tx| {
            propose(tx, id, "eli@example.com", "c-eli-new-0", "asked_to_stop", "He asks not to be written to.", NOW)
        })
        .unwrap();
        assert!(unread(db).is_empty(), "read once");
        // Ana is agreed, by Kaluta's reading, and still owed an answer.
        let ana = db.read_blocking(|c| on_thread(c, "c-ana")).unwrap().unwrap();
        assert_eq!((ana.state.as_str(), ana.by_user, ana.proposed.as_deref()), ("agreed", false, Some("agreed")));
        assert_eq!(ana.proposed_reason, "She says yes.");
        assert_eq!(db.read_blocking(round).unwrap().len(), 2);
        // Eli's reading is only said: his state is the mail's, and the
        // account has nobody asked to stop.
        let eli = db.read_blocking(|c| on_thread(c, "c-eli-new")).unwrap().unwrap();
        assert_eq!((eli.state.as_str(), eli.proposed.as_deref()), ("to_answer", Some("asked_to_stop")));
        assert!(!db.read_blocking(|c| asked_to_stop(c, "eli@example.com")).unwrap());
        // Dealt with in the round with nothing said: the reading stays.
        db.write_blocking(|tx| handle(tx, "c-ana", true, NOW)).unwrap();
        assert!(states(db, id).contains(&("ana@example.com".to_owned(), "agreed".to_owned())));
        db.write_blocking(|tx| handle(tx, "c-ana", false, NOW)).unwrap();

        // The user says otherwise with one key: theirs, and no longer Kaluta's.
        db.write_blocking(move |tx| set_state(tx, id, "ana@example.com", Some("declined"), NOW)).unwrap();
        let ana = db.read_blocking(|c| on_thread(c, "c-ana")).unwrap().unwrap();
        assert_eq!((ana.state.as_str(), ana.by_user, ana.proposed), ("declined", true, None));
        // A reading never overwrites what the user said.
        db.write_blocking(move |tx| propose(tx, id, "ana@example.com", "c-ana-1", "agreed", "", NOW)).unwrap();
        assert!(states(db, id).contains(&("ana@example.com".to_owned(), "declined".to_owned())));
        // Taken back: it follows the mail, which Kaluta has read.
        db.write_blocking(move |tx| set_state(tx, id, "ana@example.com", None, NOW)).unwrap();
        assert!(states(db, id).contains(&("ana@example.com".to_owned(), "agreed".to_owned())));

        // She writes again: that reply has not been read, so the reading
        // no longer stands and it is read again.
        message(db, "c-ana", 2, "ana@example.com", "", "Re: Would you be a design partner?", -1);
        db.write_blocking(move |tx| refresh(tx, id, NOW + 2 * DAY)).unwrap();
        let ana = db.read_blocking(|c| on_thread(c, "c-ana")).unwrap().unwrap();
        assert_eq!((ana.state.as_str(), ana.proposed), ("to_answer", None));
        assert_eq!(unread(db).iter().map(|u| u.2.as_str()).collect::<Vec<_>>(), ["c-ana-2"]);
        // Read with nothing to propose: not read again, and nothing shown.
        db.write_blocking(move |tx| propose(tx, id, "ana@example.com", "c-ana-2", "none", "", NOW + 2 * DAY)).unwrap();
        assert!(unread(db).is_empty());
        assert_eq!(db.read_blocking(|c| on_thread(c, "c-ana")).unwrap().unwrap().proposed, None);
        assert!(db.write_blocking(move |tx| propose(tx, id, "ana@example.com", "c-ana-2", "maybe", "", NOW)).is_err());
    }

    #[test]
    fn the_round_has_those_owed_an_answer_until_they_are_dealt_with() {
        let Store(_, db) = &store("round");
        let threads = asked(db);
        let id = db.write_blocking(move |tx| adopt(tx, "Design partners", &threads, NOW)).unwrap().id;
        let round_of =
            |db: &Db| -> Vec<String> { db.read_blocking(round).unwrap().into_iter().map(|r| r.email).collect() };
        // Ana and Eli answered and have had no answer; Ben has had his.
        assert_eq!(round_of(db), ["ana@example.com", "eli@example.com"]);
        assert_eq!(db.read_blocking(move |c| owed(c, id)).unwrap(), 2);
        let ana = db.read_blocking(|c| on_thread(c, "c-ana")).unwrap().unwrap();
        assert_eq!(
            (ana.campaign.as_str(), ana.email.as_str(), ana.state.as_str()),
            ("Design partners", "ana@example.com", "to_answer")
        );
        assert_eq!(db.read_blocking(|c| on_thread(c, "c-in")).unwrap(), None);

        // Eli's answer came as a new conversation: that is the one the
        // round reads, and deals with him by.
        let eli = db.read_blocking(round).unwrap().remove(1);
        assert_eq!(eli.thread_id, "c-eli-new");
        assert_eq!(db.read_blocking(|c| on_thread(c, "c-eli-new")).unwrap().unwrap().email, "eli@example.com");
        assert_eq!(db.read_blocking(|c| on_thread(c, "c-eli")).unwrap().unwrap().email, "eli@example.com");
        assert_eq!(db.write_blocking(|tx| handle(tx, "c-eli-new", true, NOW)).unwrap(), 1);
        assert_eq!(round_of(db), ["ana@example.com"]);
        db.write_blocking(|tx| handle(tx, "c-eli-new", false, NOW)).unwrap();

        // Dealt with in the round with nothing sent: answered, and out of it.
        assert_eq!(db.write_blocking(|tx| handle(tx, "c-ana", true, NOW)).unwrap(), 1);
        assert_eq!(round_of(db), ["eli@example.com"]);
        assert!(states(db, id).contains(&("ana@example.com".to_owned(), "answered".to_owned())));
        // Taken back: to answer again.
        db.write_blocking(|tx| handle(tx, "c-ana", false, NOW)).unwrap();
        assert_eq!(round_of(db), ["ana@example.com", "eli@example.com"]);

        // The user gives the outcome: dealt with, and the outcome stays...
        db.write_blocking(move |tx| set_state(tx, id, "ana@example.com", Some("agreed"), NOW)).unwrap();
        db.write_blocking(move |tx| refresh(tx, id, NOW)).unwrap();
        assert_eq!(round_of(db), ["eli@example.com"]);
        // ...and when she writes again she is in the round, still agreed.
        message(db, "c-ana", 2, "ana@example.com", "", "Re: Would you be a design partner?", -1);
        db.write_blocking(move |tx| refresh(tx, id, NOW + 2 * DAY)).unwrap();
        assert_eq!(round_of(db), ["ana@example.com", "eli@example.com"]);
        assert!(states(db, id).contains(&("ana@example.com".to_owned(), "agreed".to_owned())));

        // An ended campaign has no round.
        db.write_blocking(move |tx| set_running(tx, id, false, NOW)).unwrap();
        assert!(round_of(db).is_empty());
    }
}
