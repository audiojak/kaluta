//! Campaigns (ADR 0027, spec §14.17): one ask to many people, each person
//! in one state. A campaign is adopted from conversations already sent:
//! each person's state is worked out from what followed, and worked out
//! again on every look until the user sets it.

use mail_domain::Millis;
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::error::StoreResult;
use crate::waiting::{self, Asked, Standing};

/// Every state, in the order a campaign's page lists them: what the user
/// has to do first, then who is still to answer, then what is settled.
pub const STATES: [&str; 13] = [
    "to_answer",
    "question",
    "no_answer",
    "away",
    "bounced",
    "answered",
    "agreed",
    "declined",
    "asked_to_stop",
    "left_out",
    "not_sent",
    "queued",
    "delayed",
];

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
                m.step, m.sent_at, m.state_at, m.note,
                COALESCE((SELECT x.snippet FROM messages x
                           WHERE x.is_sent_by_me = 0 AND x.is_draft = 0
                             AND x.from_email = m.email COLLATE NOCASE
                             AND x.internal_date > COALESCE(m.sent_at, 0)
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
                last_said: r.get(10)?,
            })
        })?
        .collect::<Result<_, _>>()?;
    let place = |s: &str| STATES.iter().position(|x| *x == s).unwrap_or(STATES.len());
    rows.sort_by(|a, b| {
        place(&a.state).cmp(&place(&b.state)).then(b.state_at.cmp(&a.state_at)).then(a.name.cmp(&b.name))
    });
    Ok(rows)
}

/// The state what followed gives one of the people a message asked.
fn state_of(s: &Standing, who: &Asked) -> &'static str {
    // Asked alone or with others who all see the answers: anyone's answer
    // in the conversation is theirs. Each on their own: only their own.
    let answered = s.answered.contains(who) || (!s.each && s.any_answer);
    if answered {
        // Their answer has had the user's since, or still wants one. An
        // answer in another conversation wants one until the user writes
        // in the campaign's own.
        if s.user_last_at >= s.last_answer_at { "answered" } else { "to_answer" }
    } else if s.bounced && s.asked.len() == 1 {
        "bounced"
    } else if s.automatic && s.asked.len() == 1 {
        "away"
    } else {
        "no_answer"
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
                (campaign_id, email, name, thread_id, message_id, state, sent_at, state_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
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
            let state = state_of(&standing, who);
            if add.execute(params![id, who.email, name, thread, message, state, sent_at, now])? > 0 {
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
    let mut q = tx.prepare_cached(
        "SELECT email, COALESCE(NULLIF(name, ''), email), message_id, sent_at, state FROM campaign_members
          WHERE campaign_id = ?1 AND by_user = 0 AND message_id IS NOT NULL AND sent_at IS NOT NULL",
    )?;
    let rows: Vec<(String, String, String, Millis, String)> = q
        .query_map([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)))?
        .collect::<Result<_, _>>()?;
    let mut changed = 0;
    let mut standings: Vec<(String, Standing)> = Vec::new();
    for (email, _, message, sent_at, state) in rows {
        if !standings.iter().any(|(m, _)| *m == message) {
            standings.push((message.clone(), waiting::standing(tx, &message, sent_at)?));
        }
        let standing = &standings.iter().find(|(m, _)| *m == message).expect("just pushed").1;
        // The message is gone from the store (deleted, or not yet synced
        // on this Mac): the state stays as it was.
        let Some(who) = standing.asked.iter().find(|a| a.email.eq_ignore_ascii_case(&email)) else { continue };
        let now_state = state_of(standing, who);
        if now_state != state {
            tx.execute(
                "UPDATE campaign_members SET state = ?3, state_at = ?4 WHERE campaign_id = ?1 AND email = ?2",
                params![id, email, now_state, now],
            )?;
            changed += 1;
        }
    }
    if changed > 0 {
        tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![id, now])?;
    }
    Ok(changed)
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
                "UPDATE campaign_members SET state = ?3, by_user = 1, state_at = ?4
                  WHERE campaign_id = ?1 AND email = ?2",
                params![id, email, state, now],
            )?
        }
        None => tx.execute(
            "UPDATE campaign_members SET by_user = 0, state = 'no_answer', state_at = ?3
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

pub fn set_label(tx: &Transaction, id: i64, label_id: &str) -> StoreResult<()> {
    tx.execute("UPDATE campaigns SET label_id = ?2 WHERE id = ?1", params![id, label_id])?;
    Ok(())
}

/// Remove a campaign and its people. The mail and its label stay.
pub fn delete(tx: &Transaction, id: i64) -> StoreResult<()> {
    tx.execute("DELETE FROM campaigns WHERE id = ?1", [id])?;
    Ok(())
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
mod tests {
    use super::*;
    use crate::Db;

    const NOW: Millis = 1_760_000_000_000;
    const DAY: Millis = 86_400_000;

    struct Store(std::path::PathBuf, Db);

    impl Drop for Store {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn store(name: &str) -> Store {
        let dir = std::env::temp_dir().join(format!("kaluta-campaigns-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        Store(dir, db)
    }

    /// A message in `thread` (made if new): the user's when `from` is
    /// empty, to `to`; else from `from`. `ago` days before [`NOW`].
    fn message(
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
    fn asked(db: &Db) -> Vec<String> {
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

    fn states(db: &Db, id: i64) -> Vec<(String, String)> {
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
}
