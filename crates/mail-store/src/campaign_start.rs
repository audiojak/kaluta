//! Starting a campaign (ADR 0027 lines 4, 5, 7 and 10; spec §14.17, step
//! C8): the campaign and its aim, then its people. People come from a
//! list the user brings, from their mail or from their contacts; Kaluta
//! never finds an address. Everyone is checked against *asked to stop*
//! as they are added, and again before each send. The first message is
//! then reviewed and queued as step 0 of `campaign_followups`.

use mail_domain::{Millis, ThreadId};
use rusqlite::{Connection, OptionalExtension, Transaction, params};

use crate::campaign_followups::{self as steps, FIRST_BODY};
use crate::campaigns;
use crate::error::{StoreError, StoreResult};
use crate::waiting::AUTOMATED;

/// People a campaign may be started with: more is not a campaign from one
/// mailbox (the mail service's own limit for a day).
pub const MAX_PEOPLE: usize = 2_000;

/// Someone to add: an address, and a name when one came with it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    pub email: String,
    pub name: String,
}

/// Someone who was not added, as they were given, and why.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LeftOut {
    pub entry: String,
    pub why: &'static str,
}

/// What adding people did.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Added {
    pub added: u32,
    pub left_out: Vec<LeftOut>,
}

pub const NOT_AN_ADDRESS: &str = "Not an address";
pub const ALREADY: &str = "Already in this campaign";
pub const ASKED_TO_STOP: &str = "Asked not to be written to";
pub const YOURS: &str = "Your own address";
pub const TOO_MANY: &str = "More than a campaign may have";

/// Whether this could be someone's address: one `@`, something before
/// it, a dotted domain after it, and no spaces.
pub fn is_address(email: &str) -> bool {
    let Some((local, domain)) = email.split_once('@') else { return false };
    !local.is_empty()
        && !domain.contains('@')
        && domain.contains('.')
        && !domain.starts_with('.')
        && !domain.ends_with('.')
        && !email.chars().any(|c| c.is_whitespace() || matches!(c, '<' | '>' | ',' | ';' | '"'))
}

/// Read a list the user brought: one person a line, or addresses
/// separated by commas or semicolons. `Name <address>` and `Name, address`
/// keep the name. What holds no address comes back as it was written.
pub fn parse_list(text: &str) -> (Vec<Entry>, Vec<String>) {
    let (mut found, mut not): (Vec<Entry>, Vec<String>) = (Vec::new(), Vec::new());
    for line in text.lines().map(str::trim).filter(|l| !l.is_empty()) {
        if !line.contains('<') {
            plain(line, &mut found, &mut not);
            continue;
        }
        // `Name <address>`, perhaps several to a line, perhaps among others.
        for part in line.split('>').map(|p| p.trim().trim_start_matches([',', ';']).trim()).filter(|p| !p.is_empty()) {
            match part.rsplit_once('<') {
                Some((before, email)) if is_address(email.trim()) => {
                    // What stands before the last comma is someone else.
                    let (others, name) = before.rsplit_once([',', ';']).unwrap_or(("", before));
                    if !others.trim().is_empty() {
                        plain(others, &mut found, &mut not);
                    }
                    found.push(Entry { email: email.trim().to_owned(), name: clean(name) });
                }
                Some(_) => not.push(part.to_owned()),
                None => plain(part, &mut found, &mut not),
            }
        }
    }
    (found, not)
}

fn clean(s: &str) -> String {
    s.trim().trim_matches(|c| matches!(c, '"' | '\'' | '<' | '>' | '(' | ')')).trim().to_owned()
}

/// A line, or a piece of one, with no `<address>` in it.
fn plain(line: &str, found: &mut Vec<Entry>, not: &mut Vec<String>) {
    let line = line.trim();
    let fields: Vec<String> = line.split([',', ';', '\t']).map(clean).filter(|f| !f.is_empty()).collect();
    match fields.iter().filter(|f| is_address(f)).count() {
        0 => {
            // `Name address` with only spaces between; else each piece is
            // something that is not an address.
            for piece in if fields.len() > 1 { fields } else { vec![line.to_owned()] } {
                let words: Vec<&str> = piece.split_whitespace().collect();
                match words.iter().position(|w| is_address(&clean(w))) {
                    Some(at) => {
                        let name: Vec<&str> =
                            words.iter().enumerate().filter(|(i, _)| *i != at).map(|(_, w)| *w).collect();
                        found.push(Entry { email: clean(words[at]), name: clean(&name.join(" ")) });
                    }
                    None if !piece.trim().is_empty() => not.push(piece.trim().to_owned()),
                    None => {}
                }
            }
        }
        // One address and the rest is their name.
        1 => {
            let email = fields.iter().find(|f| is_address(f)).cloned().unwrap_or_default();
            let name: Vec<&str> = fields.iter().filter(|f| !is_address(f)).map(String::as_str).collect();
            found.push(Entry { email, name: name.join(" ") });
        }
        // Several addresses: each a person, and anything else is not one.
        _ => {
            for f in fields {
                if is_address(&f) {
                    found.push(Entry { email: f, name: String::new() });
                } else {
                    not.push(f);
                }
            }
        }
    }
}

/// The people of these conversations other than the user: whoever wrote
/// in them or was written to. Automatic senders are not people.
pub fn from_threads(conn: &Connection, thread_ids: &[ThreadId], own: &[String]) -> StoreResult<Vec<Entry>> {
    let mut q = conn.prepare_cached(
        "SELECT p.email, COALESCE(p.name, '') FROM participants p
           JOIN messages m ON m.id = p.message_id JOIN threads t ON t.id = m.thread_id
          WHERE t.gmail_id = ?1 AND m.is_draft = 0 AND p.role IN ('from', 'to', 'cc')
          ORDER BY m.internal_date DESC, p.position",
    )?;
    let mut found: Vec<Entry> = Vec::new();
    for thread in thread_ids {
        let rows: Vec<(String, String)> =
            q.query_map([thread.as_str()], |r| Ok((r.get(0)?, r.get(1)?)))?.collect::<Result<_, _>>()?;
        for (email, name) in rows {
            let lower = email.to_lowercase();
            if own.iter().any(|o| o.eq_ignore_ascii_case(&email)) || AUTOMATED.iter().any(|a| lower.contains(a)) {
                continue;
            }
            match found.iter_mut().find(|e| e.email.eq_ignore_ascii_case(&email)) {
                Some(known) if known.name.is_empty() => known.name = name,
                Some(_) => {}
                None => found.push(Entry { email, name }),
            }
        }
    }
    Ok(found)
}

/// The name mail to or from this address last carried, if any.
fn known_name(conn: &Connection, email: &str) -> StoreResult<String> {
    Ok(conn
        .prepare_cached(
            "SELECT name FROM participants
              WHERE email = ?1 COLLATE NOCASE AND name IS NOT NULL AND name <> '' AND name NOT LIKE '%@%'
              ORDER BY message_id DESC LIMIT 1",
        )?
        .query_row([email], |r| r.get(0))
        .optional()?
        .unwrap_or_default())
}

/// Begin a campaign: its name and aim, nobody in it, and a first message
/// to write. Returns the first message's id (a step under review). Sends
/// nothing.
pub fn create(tx: &Transaction, name: &str, aim: &str, aim_count: Option<i64>, now: Millis) -> StoreResult<i64> {
    let name = name.trim();
    if name.is_empty() {
        return Err(StoreError::Invalid("a campaign needs a name".into()));
    }
    tx.execute(
        "INSERT INTO campaigns (name, aim, aim_count, kind, created_at, updated_at) VALUES (?1, ?2, ?3, 'new', ?4, ?4)",
        params![name, aim.trim(), aim_count.filter(|n| *n > 0), now],
    )?;
    let campaign_id = tx.last_insert_rowid();
    tx.execute(
        "INSERT INTO campaign_followups (campaign_id, step, body, created_at) VALUES (?1, 0, ?2, ?3)",
        params![campaign_id, FIRST_BODY, now],
    )?;
    Ok(tx.last_insert_rowid())
}

/// The first message under review, and its campaign.
fn first(tx: &Transaction, id: i64) -> StoreResult<i64> {
    let found: Option<(i64, i64, Option<Millis>)> = tx
        .prepare_cached("SELECT campaign_id, step, queued_at FROM campaign_followups WHERE id = ?1")?
        .query_row([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .optional()?;
    match found {
        None => Err(StoreError::NotFound(format!("campaign message {id}"))),
        Some((_, step, _)) if step != 0 => {
            Err(StoreError::Invalid("people join a campaign at its first message".into()))
        }
        Some((_, _, Some(_))) => Err(StoreError::Invalid("this message is already queued".into())),
        Some((campaign_id, _, None)) => Ok(campaign_id),
    }
}

/// Add people to a campaign whose first message is under review. Each is
/// in it once; someone who asked not to be written to is in it as left
/// out, with why, and is not written to (ADR 0027 line 7). The part of
/// the text that is theirs, their name, is what came with them or what
/// their mail carries, else nothing (line 5). The parts are new, so they
/// are to be shown again.
pub fn add(tx: &Transaction, id: i64, entries: &[Entry], own: &[String], now: Millis) -> StoreResult<Added> {
    let campaign_id = first(tx, id)?;
    let mut out = Added::default();
    let mut have: i64 = tx
        .prepare_cached("SELECT COUNT(*) FROM campaign_members WHERE campaign_id = ?1")?
        .query_row([campaign_id], |r| r.get(0))?;
    for e in entries {
        let email = e.email.trim();
        let shown = if e.name.trim().is_empty() { email.to_owned() } else { format!("{} <{email}>", e.name.trim()) };
        let mut leave = |why| out.left_out.push(LeftOut { entry: shown.clone(), why });
        if !is_address(email) {
            leave(NOT_AN_ADDRESS);
            continue;
        }
        if own.iter().any(|o| o.eq_ignore_ascii_case(email)) {
            leave(YOURS);
            continue;
        }
        let already: bool = tx
            .prepare_cached("SELECT EXISTS (SELECT 1 FROM campaign_members WHERE campaign_id = ?1 AND email = ?2)")?
            .query_row(params![campaign_id, email], |r| r.get(0))?;
        if already {
            leave(ALREADY);
            continue;
        }
        if have as usize >= MAX_PEOPLE {
            leave(TOO_MANY);
            continue;
        }
        have += 1;
        let name = match e.name.trim() {
            "" => known_name(tx, email)?,
            name => name.to_owned(),
        };
        if campaigns::asked_to_stop(tx, email)? {
            tx.execute(
                "INSERT INTO campaign_members (campaign_id, email, name, state, by_user, state_at, note)
                 VALUES (?1, ?2, ?3, 'left_out', 1, ?4, ?5)",
                params![campaign_id, email, name, now, ASKED_TO_STOP],
            )?;
            leave(ASKED_TO_STOP);
            continue;
        }
        tx.execute(
            "INSERT INTO campaign_members (campaign_id, email, name, state, state_at) VALUES (?1, ?2, ?3, 'not_sent', ?4)",
            params![campaign_id, email, name, now],
        )?;
        tx.execute(
            "INSERT INTO campaign_followup_people (followup_id, email, name_part) VALUES (?1, ?2, ?3)",
            params![id, email, steps::name_part(&name)],
        )?;
        out.added += 1;
    }
    if out.added > 0 {
        tx.execute("UPDATE campaign_followups SET parts_shown_at = NULL WHERE id = ?1", [id])?;
        tx.execute("UPDATE campaigns SET updated_at = ?2 WHERE id = ?1", params![campaign_id, now])?;
    }
    Ok(out)
}

/// Take someone out of a campaign that has not written to them.
pub fn remove(tx: &Transaction, id: i64, email: &str) -> StoreResult<()> {
    let campaign_id = first(tx, id)?;
    tx.execute(
        "DELETE FROM campaign_members WHERE campaign_id = ?1 AND email = ?2 AND sent_at IS NULL",
        params![campaign_id, email],
    )?;
    tx.execute(
        "DELETE FROM campaign_followup_people WHERE followup_id = ?1 AND email = ?2 AND outcome IS NULL",
        params![id, email],
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Db;
    use crate::campaigns::tests::{NOW, states, store};

    fn entry(email: &str, name: &str) -> Entry {
        Entry { email: email.into(), name: name.into() }
    }

    #[test]
    fn a_list_is_read_however_it_was_written() {
        let (found, not) = parse_list(
            "Ana Lima <ana@example.com>\n\
             ben@example.org\n\
             Cy Okafor, cy@example.com\n\
             di@example.com; eli@example.org , fay@example.com\n\
             \"Gil Moreau\" <gil@example.com>, Hal Voss <hal@example.org>\n\
             Ivy Tran ivy@example.com\n\
             not an address\n\
             jo@nowhere\n\
             Kit Adeyemi <kit@example.org>, lu@example.com, Mo Hale <mo@example.com>",
        );
        assert_eq!(
            found,
            vec![
                entry("ana@example.com", "Ana Lima"),
                entry("ben@example.org", ""),
                entry("cy@example.com", "Cy Okafor"),
                entry("di@example.com", ""),
                entry("eli@example.org", ""),
                entry("fay@example.com", ""),
                entry("gil@example.com", "Gil Moreau"),
                entry("hal@example.org", "Hal Voss"),
                entry("ivy@example.com", "Ivy Tran"),
                entry("kit@example.org", "Kit Adeyemi"),
                entry("lu@example.com", ""),
                entry("mo@example.com", "Mo Hale"),
            ]
        );
        assert_eq!(not, vec!["not an address".to_owned(), "jo@nowhere".to_owned()]);
    }

    fn people(db: &Db, id: i64) -> Vec<(String, String, bool)> {
        db.read_blocking(move |c| Ok(steps::get(c, id)?.unwrap()))
            .unwrap()
            .people
            .into_iter()
            .map(|p| (p.email, p.name_part, p.left_out))
            .collect()
    }

    #[test]
    fn people_are_added_once_and_those_who_asked_to_stop_are_left_out_with_why() {
        let held = store("start-people");
        let db = held.1.clone();
        db.write_blocking(|tx| {
            tx.execute("INSERT INTO asked_to_stop (email, at) VALUES ('stop@example.com', ?1)", [NOW])?;
            Ok(())
        })
        .unwrap();
        let id = db.write_blocking(|tx| create(tx, " Spring workshop ", "Twenty come", Some(20), NOW)).unwrap();
        let own = vec!["me@example.com".to_owned()];
        let added = db
            .write_blocking(move |tx| {
                add(
                    tx,
                    id,
                    &[
                        entry("ana@example.com", "Ana Lima"),
                        entry("ANA@example.com", ""),
                        entry("ben@example.org", ""),
                        entry("stop@example.com", "Sam Stop"),
                        entry("me@example.com", ""),
                        entry("nobody", ""),
                    ],
                    &own,
                    NOW,
                )
            })
            .unwrap();
        assert_eq!(added.added, 2);
        let why: Vec<(&str, &str)> = added.left_out.iter().map(|l| (l.entry.as_str(), l.why)).collect();
        assert_eq!(
            why,
            vec![
                ("ANA@example.com", ALREADY),
                ("Sam Stop <stop@example.com>", ASKED_TO_STOP),
                ("me@example.com", YOURS),
                ("nobody", NOT_AN_ADDRESS)
            ]
        );
        // A name is greeted by its first word; no name, no greeting by name.
        assert_eq!(
            people(&db, id),
            vec![("ana@example.com".into(), "Ana".into(), false), ("ben@example.org".into(), String::new(), false)]
        );
        let campaign = db.read_blocking(campaigns::list).unwrap().remove(0);
        assert_eq!(
            (campaign.name.as_str(), campaign.aim_count, campaign.kind.as_str()),
            ("Spring workshop", Some(20), "new")
        );
        assert_eq!(
            states(&db, campaign.id),
            vec![
                ("ana@example.com".to_owned(), "not_sent".to_owned()),
                ("ben@example.org".to_owned(), "not_sent".to_owned()),
                ("stop@example.com".to_owned(), "left_out".to_owned())
            ]
        );
        db.write_blocking(move |tx| remove(tx, id, "ben@example.org")).unwrap();
        assert_eq!(people(&db, id).len(), 1);
    }

    #[test]
    fn the_first_message_is_reviewed_queued_checked_and_stopped_as_a_follow_up_is() {
        let held = store("start-review");
        let db = held.1.clone();
        let id = db.write_blocking(|tx| create(tx, "Workshop", "", None, NOW)).unwrap();
        let six: Vec<Entry> = ["ana", "ben", "cy", "di", "eli", "fay"]
            .iter()
            .map(|n| entry(&format!("{n}@example.com"), &format!("{} Test", n.to_uppercase())))
            .collect();
        db.write_blocking(move |tx| add(tx, id, &six, &[], NOW)).unwrap();
        let get = |db: &Db| db.read_blocking(move |c| Ok(steps::get(c, id)?.unwrap())).unwrap();
        let campaign_id = get(&db).campaign_id;

        // Not without a subject, nor with only the greeting.
        assert!(db.write_blocking(move |tx| steps::approve(tx, id, NOW)).is_err());
        db.write_blocking(move |tx| steps::set_subject(tx, id, "A workshop in May")).unwrap();
        assert!(db.write_blocking(move |tx| steps::approve(tx, id, NOW)).is_err());
        db.write_blocking(move |tx| steps::set_body(tx, id, "Hello {name},\n\nWould you come?")).unwrap();
        db.write_blocking(move |tx| steps::approve(tx, id, NOW)).unwrap();
        assert_eq!(steps::review_missing(&get(&db)).as_deref(), Some("Read 5 more whole drafts"));
        assert!(db.write_blocking(move |tx| steps::queue(tx, id, NOW)).is_err(), "not before the review");
        for n in ["ana", "ben", "cy", "di", "eli"] {
            db.write_blocking(move |tx| steps::mark_read(tx, id, &format!("{n}@example.com"), NOW)).unwrap();
        }
        assert_eq!(steps::review_missing(&get(&db)).as_deref(), Some("Look over each person's part"));
        db.write_blocking(move |tx| {
            steps::set_person(tx, id, "fay@example.com", None, None, None, Some(true))?;
            steps::parts_shown(tx, id, NOW)
        })
        .unwrap();
        assert_eq!(db.write_blocking(move |tx| steps::queue(tx, id, NOW)).unwrap(), (5, 0));
        let of = |db: &Db, who: &str| states(db, campaign_id).into_iter().find(|(e, _)| e.starts_with(who)).unwrap().1;
        assert_eq!((of(&db, "ana"), of(&db, "fay")), ("queued".to_owned(), "left_out".to_owned()));

        // Each is a new conversation under the subject, with their name in.
        let check = db.write_blocking(move |tx| steps::check(tx, id, "ana@example.com", NOW)).unwrap();
        assert_eq!(
            check,
            steps::Check::New {
                email: "ana@example.com".into(),
                name: "ANA Test".into(),
                subject: "A workshop in May".into(),
                body: "Hello ANA,\n\nWould you come?".into(),
            }
        );
        db.write_blocking(move |tx| steps::sent(tx, id, "ana@example.com", NOW + 1)).unwrap();
        assert_eq!(of(&db, "ana"), "no_answer");
        // Nobody gets two.
        assert_eq!(
            db.write_blocking(move |tx| steps::check(tx, id, "ana@example.com", NOW + 2)).unwrap(),
            steps::Check::Skip("written")
        );
        // Asked to stop meanwhile: not written to.
        db.write_blocking(|tx| {
            tx.execute("INSERT INTO asked_to_stop (email, at) VALUES ('ben@example.com', ?1)", [NOW])?;
            Ok(())
        })
        .unwrap();
        assert_eq!(
            db.write_blocking(move |tx| steps::check(tx, id, "ben@example.com", NOW + 2)).unwrap(),
            steps::Check::Skip("stopped")
        );
        assert_eq!(of(&db, "ben"), "left_out");

        // Stopped: those not reached are not sent to, and it is reviewed
        // again before it goes on.
        assert_eq!(db.write_blocking(move |tx| crate::campaign_queue::stop(tx, campaign_id, NOW + 3)).unwrap(), 3);
        assert_eq!((of(&db, "cy"), of(&db, "ana")), ("not_sent".to_owned(), "no_answer".to_owned()));
        assert!(db.read_blocking(move |c| steps::first_open(c, campaign_id)).unwrap());
        assert_eq!(db.write_blocking(move |tx| steps::begin(tx, campaign_id, NOW + 4)).unwrap(), Some(id));
        let again = get(&db);
        assert!(again.queued_at.is_none() && again.approved_at.is_none());
        assert_eq!(again.people.iter().filter(|p| !p.left_out && p.outcome.is_none()).count(), 3, "cy, di and eli");
        // Dropped now, the campaign stays for the one it reached.
        db.write_blocking(move |tx| steps::discard(tx, id, NOW + 5)).unwrap();
        assert_eq!((of(&db, "cy"), of(&db, "ana")), ("left_out".to_owned(), "no_answer".to_owned()));
        assert!(!db.read_blocking(move |c| steps::first_open(c, campaign_id)).unwrap());
    }

    #[test]
    fn a_first_message_nobody_was_sent_takes_its_campaign_with_it() {
        let held = store("start-discard");
        let db = held.1.clone();
        let id = db.write_blocking(|tx| create(tx, "Workshop", "", None, NOW)).unwrap();
        db.write_blocking(move |tx| add(tx, id, &[entry("ana@example.com", "")], &[], NOW)).unwrap();
        db.write_blocking(move |tx| steps::discard(tx, id, NOW)).unwrap();
        assert!(db.read_blocking(campaigns::list).unwrap().is_empty());
    }
}
