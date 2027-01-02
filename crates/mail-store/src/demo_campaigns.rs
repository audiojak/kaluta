//! A campaign for the demo account (ADR 0027): one ask sent to fourteen
//! invented people six days ago, what followed, and the campaign adopted
//! from it, so the campaign's page is not empty. Every conversation is
//! archived and read: it changes no Inbox count and no workflow's queue.
//!
//! A second campaign is begun and not yet sent (step C8): its people
//! gathered from a list, one of them left out because they asked not to
//! be written to, and its message written, with the review still to do.
//!
//! All content is invented; every address is under `example.com`/`.org`.

use mail_domain::{Body, EmailAddress, LabelId, MessageId, ThreadId};

use crate::campaign_followups as steps;
use crate::campaign_start::{self, Entry};
use crate::campaigns;
use crate::db::Db;
use crate::demo::{DemoStats, ME};
use crate::error::StoreResult;
use crate::write::{IncomingMessage, MailWriter};

const MINUTE: i64 = 60_000;
const HOUR: i64 = 60 * MINUTE;
const DAY: i64 = 24 * HOUR;

pub const NAME: &str = "Design partners";
const AIM: &str = "Ten teams agree to be design partners for the spring release";
const AIM_COUNT: i64 = 10;
const SUBJECT: &str = "Would your team be a design partner this spring?";
const ASK: &str = "We are choosing ten teams to shape the spring release with us: early builds, a call every two weeks, \
                   and your name on what you asked for. Would your team be one of them?";

/// The campaign that is begun and not yet sent.
pub const START_NAME: &str = "Spring workshop";
const START_AIM: &str = "Twenty people come to the spring workshop";
const START_COUNT: i64 = 20;
const START_SUBJECT: &str = "A workshop on the spring release, 14 May";
const START_BODY: &str = "Hello {name},\n\nWe are holding a half-day workshop on the spring release on 14 May, in \
                          person and online. Would you like a place?\n\nThank you";
/// Its people, as a list the user brought. The last asked, in an earlier
/// campaign, not to be written to.
const START_PEOPLE: &[(&str, &str)] = &[
    ("Amara Lindqvist", "amara.lindqvist@example.com"),
    ("Bastien Oyelaran", "bastien.oyelaran@example.org"),
    ("Chiara Vandermeer", "chiara.vandermeer@example.com"),
    ("Devika Sorensen", "devika.sorensen@example.org"),
    ("Emeka Halvorsen", "emeka.halvorsen@example.com"),
    ("", "f.arceneaux@example.org"),
    ("Greta Maalouf", "greta.maalouf@example.com"),
    ("Rafael Quintero", "rafael.quintero@example.org"),
];
const START_STOPPED: &str = "rafael.quintero@example.org";

/// The reply Kaluta has already read, and what it made of it.
pub const READ_EMAIL: &str = "ines.bergstrom@example.org";
const READ_REASON: &str = "She would like to, and asks which day the calls are on.";

/// What followed the ask.
enum Then {
    Nothing,
    /// They answered, hours after the ask.
    Said(i64, &'static str),
    /// They answered and the user wrote back.
    Settled(i64, &'static str, &'static str),
    /// They answered in a new conversation under the same subject.
    Elsewhere(i64, &'static str),
    Bounced,
    Away(&'static str),
}

/// Name, address, what followed, and the state the user gave them (if any).
const PEOPLE: &[(&str, &str, Then, Option<&str>)] = &[
    (
        "Noor Castellanos",
        "noor.castellanos@example.com",
        Then::Said(
            96,
            "Yes, with one question first: how early is an early build? We cannot put anything unstable in front of our support team.",
        ),
        None,
    ),
    (
        "Ines Bergstrom",
        "ines.bergstrom@example.org",
        Then::Said(
            118,
            "We would like to. Can the calls be on a Tuesday or a Thursday? Those are the days the whole team is in.",
        ),
        None,
    ),
    (
        "Mateo Fairweather",
        "mateo.fairweather@example.com",
        Then::Said(127, "Count us in. Who should I introduce you to on our side for the first call?"),
        None,
    ),
    (
        "Laila Whitcombe",
        "laila.whitcombe@example.org",
        Then::Elsewhere(
            110,
            "Answering from my phone, so this may land as a new message: yes in principle, but not before the end of the quarter.",
        ),
        None,
    ),
    (
        "Tobias Enright",
        "tobias.enright@example.com",
        Then::Settled(
            30,
            "Yes. Send the details and I will get it on the team's calendar.",
            "Wonderful. The first call is on the 14th; an invitation follows today.",
        ),
        Some("agreed"),
    ),
    (
        "Soraya Lindgren",
        "soraya.lindgren@example.org",
        Then::Settled(
            41,
            "We are in. Two of us will join the calls.",
            "Thank you, Soraya. I have you both down, and the first build goes out next week.",
        ),
        Some("agreed"),
    ),
    (
        "Callum Adeyemi",
        "callum.adeyemi@example.com",
        Then::Settled(
            52,
            "Possibly. What would you need from us each fortnight, in hours?",
            "About an hour for the call and whatever time you choose to spend with the build. No reports.",
        ),
        None,
    ),
    ("Henrik Vasquez", "henrik.vasquez@example.org", Then::Bounced, None),
    (
        "Amara Thistlewood",
        "amara.thistlewood@example.com",
        Then::Away("I am away until the 9th with no access to email. For anything urgent, write to the team address."),
        None,
    ),
    ("Dmitri Halloran", "dmitri.halloran@example.org", Then::Nothing, None),
    ("Freya Okonkwo", "freya.okonkwo@example.com", Then::Nothing, None),
    ("Jonas Pemberton", "jonas.pemberton@example.org", Then::Nothing, None),
    ("Mirela Castaneda", "mirela.castaneda@example.com", Then::Nothing, None),
    ("Oskar Delacroix", "oskar.delacroix@example.org", Then::Nothing, None),
];

fn key(email: &str) -> String {
    format!("democamp-{}", email.split('@').next().unwrap_or(email).replace('.', "-"))
}

fn message(
    thread: &str,
    n: usize,
    from: EmailAddress,
    to: EmailAddress,
    subject: String,
    text: &str,
    at: i64,
) -> IncomingMessage {
    let mine = from.email == ME;
    let author = from.name.clone().unwrap_or_default();
    let author = if mine { "Me" } else { author.split(' ').next().unwrap_or("") };
    IncomingMessage {
        id: MessageId::new(format!("{thread}-m{n}")),
        thread_id: ThreadId::new(thread),
        rfc822_message_id: Some(format!("<{thread}.{n}@example.com>")),
        in_reply_to: (n > 0).then(|| format!("<{thread}.0@example.com>")),
        from: Some(from),
        to: vec![to],
        subject,
        date: at,
        internal_date: at,
        snippet: text.chars().take(120).collect(),
        label_ids: if mine { vec![LabelId::new("SENT")] } else { vec![LabelId::new("CATEGORY_PERSONAL")] },
        size_estimate: 2_000 + text.len() as u64,
        body: Some(Body {
            text_plain: Some(format!("{text}\n\n{author}")),
            html_sanitized: Some(format!("<p>{text}</p><p>{author}</p>")),
            has_remote_images: false,
        }),
        ..Default::default()
    }
}

/// Write the conversations and adopt them as a campaign. Blocking, like
/// [`crate::demo::generate`].
pub fn generate(db: &Db, now: i64) -> StoreResult<DemoStats> {
    let me = EmailAddress::new(Some("Me"), ME);
    let asked_at = now - 6 * DAY;
    let re = format!("Re: {SUBJECT}");
    let mut messages: Vec<IncomingMessage> = Vec::new();
    let mut threads: Vec<String> = Vec::new();
    for (i, (name, email, then, _)) in PEOPLE.iter().enumerate() {
        let them = EmailAddress::new(Some(name), email);
        let thread = key(email);
        let first = name.split(' ').next().unwrap_or(name);
        // A minute apart, as a paced send goes.
        let sent = asked_at + i as i64 * MINUTE;
        messages.push(message(
            &thread,
            0,
            me.clone(),
            them.clone(),
            SUBJECT.to_owned(),
            &format!("Hello {first}. {ASK}"),
            sent,
        ));
        match then {
            Then::Nothing => {}
            Then::Said(hours, text) => {
                messages.push(message(&thread, 1, them.clone(), me.clone(), re.clone(), text, sent + hours * HOUR));
            }
            Then::Settled(hours, text, answer) => {
                messages.push(message(&thread, 1, them.clone(), me.clone(), re.clone(), text, sent + hours * HOUR));
                messages.push(message(
                    &thread,
                    2,
                    me.clone(),
                    them.clone(),
                    re.clone(),
                    answer,
                    sent + (hours + 3) * HOUR,
                ));
            }
            Then::Elsewhere(hours, text) => {
                let mut m = message(
                    &format!("{thread}-new"),
                    0,
                    them.clone(),
                    me.clone(),
                    re.clone(),
                    text,
                    sent + hours * HOUR,
                );
                m.in_reply_to = None;
                messages.push(m);
            }
            Then::Bounced => {
                let daemon = EmailAddress::new(Some("Mail Delivery Subsystem"), "mailer-daemon@example.com");
                let text = format!("Your message to {email} could not be delivered: the address was not found.");
                let mut m =
                    message(&thread, 1, daemon, me.clone(), format!("Undeliverable: {SUBJECT}"), &text, sent + MINUTE);
                // As its headers would have said (migration 0056).
                m.automatic = Some(mail_domain::Automatic::Bounce);
                messages.push(m);
            }
            Then::Away(text) => {
                let mut m = message(
                    &thread,
                    1,
                    them.clone(),
                    me.clone(),
                    format!("Automatic reply: {SUBJECT}"),
                    text,
                    sent + MINUTE,
                );
                m.automatic = Some(mail_domain::Automatic::Reply);
                messages.push(m);
            }
        }
        threads.push(thread);
    }
    let stats = DemoStats { threads: threads.len() as u32 + 1, messages: messages.len() as u32 };
    db.write_blocking(move |tx| {
        let mut w = MailWriter::new(tx);
        for m in &messages {
            w.upsert_message(m)?;
        }
        w.finish()?;
        let made = campaigns::adopt(tx, NAME, &threads, now - 5 * DAY)?;
        campaigns::set_aim(tx, made.id, AIM, Some(AIM_COUNT), now - 5 * DAY)?;
        for (_, email, _, state) in PEOPLE {
            if let Some(state) = state {
                campaigns::set_state(tx, made.id, email, Some(state), now - DAY)?;
            }
        }
        // Kaluta has read one of the replies (`oagc-kscm.11`): a question
        // to answer first, which is her state until the user says.
        campaigns::propose(
            tx,
            made.id,
            READ_EMAIL,
            &format!("{}-m1", key(READ_EMAIL)),
            "question",
            READ_REASON,
            now - DAY,
        )?;
        // Begun the day before the other went out, and still not sent.
        let began = now - 6 * DAY;
        tx.execute("INSERT OR IGNORE INTO asked_to_stop (email, at) VALUES (?1, ?2)", (START_STOPPED, now - 40 * DAY))?;
        let first = campaign_start::create(tx, START_NAME, START_AIM, Some(START_COUNT), began)?;
        let people: Vec<Entry> =
            START_PEOPLE.iter().map(|(name, email)| Entry { email: (*email).into(), name: (*name).into() }).collect();
        campaign_start::add(tx, first, &people, &[ME.to_owned()], began)?;
        steps::set_subject(tx, first, START_SUBJECT)?;
        steps::set_body(tx, first, START_BODY)?;
        Ok(())
    })?;
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_demo_has_a_campaign_with_people_in_every_kind_of_state() {
        let dir = std::env::temp_dir().join(format!("kaluta-demo-campaigns-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        db.write_blocking(|tx| crate::read::set_sync_state(tx, "account_email", ME)).unwrap();
        generate(&db, 1_760_000_000_000).unwrap();
        let all = db.read_blocking(campaigns::list).unwrap();
        assert_eq!(all.len(), 2);
        let id = all[0].id;
        assert_eq!((all[0].name.as_str(), all[0].aim_count), (NAME, Some(AIM_COUNT)));
        let counts = db.read_blocking(move |c| campaigns::counts(c, id)).unwrap();
        let of = |s: &str| counts.iter().find(|(state, _)| state == s).map_or(0, |(_, n)| *n);
        assert_eq!(
            (of("to_answer"), of("no_answer"), of("away"), of("bounced"), of("answered"), of("agreed")),
            (3, 5, 1, 1, 1, 2)
        );
        // One reply has been read by Kaluta: a question owed, by its
        // reading, and she is still owed an answer in the round.
        assert_eq!(of("question"), 1);
        let round = db.read_blocking(campaigns::round).unwrap();
        assert_eq!(round.len(), 4);
        let read = round.iter().find(|r| r.email == READ_EMAIL).expect("the reply Kaluta read is in the round");
        assert_eq!(
            (read.state.as_str(), read.by_user, read.proposed.as_deref()),
            ("question", false, Some("question"))
        );
        assert!(!read.proposed_reason.is_empty());
        assert_eq!(counts.iter().map(|(_, n)| n).sum::<u32>(), PEOPLE.len() as u32, "one state each");
        let people = db.read_blocking(move |c| campaigns::members(c, id)).unwrap();
        assert!(people.iter().filter(|m| m.state == "to_answer").all(|m| !m.last_said.is_empty()));
        // Nothing of it is in the Inbox.
        let inbox: i64 = db
            .read_blocking(|c| {
                Ok(c.query_row(
                    "SELECT COUNT(*) FROM threads WHERE gmail_id LIKE 'democamp-%' AND label_ids_json LIKE '%INBOX%'",
                    [],
                    |r| r.get(0),
                )?)
            })
            .unwrap();
        assert_eq!(inbox, 0);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_demo_has_a_campaign_begun_and_not_sent_with_its_people_and_message() {
        let dir = std::env::temp_dir().join(format!("kaluta-demo-campaign-start-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        db.write_blocking(|tx| crate::read::set_sync_state(tx, "account_email", ME)).unwrap();
        generate(&db, 1_760_000_000_000).unwrap();
        let begun = db.read_blocking(campaigns::list).unwrap().remove(1);
        assert_eq!(begun.name, START_NAME);
        let id = begun.id;
        let counts = db.read_blocking(move |c| campaigns::counts(c, id)).unwrap();
        assert_eq!(counts, vec![("not_sent".to_owned(), 7), ("left_out".to_owned(), 1)]);
        assert!(db.read_blocking(move |c| steps::first_open(c, id)).unwrap());
        let first = db.read_blocking(move |c| steps::open(c, id)).unwrap().expect("its first message is under review");
        assert_eq!((first.step, first.people.len()), (0, 7));
        assert!(!first.subject.is_empty() && first.approved_at.is_none());
        // One has no name known: their greeting goes without one.
        assert_eq!(first.people.iter().filter(|p| p.name_part.is_empty()).count(), 1);
        let left = db.read_blocking(move |c| campaigns::members(c, id)).unwrap();
        assert!(left.iter().any(|m| m.state == "left_out" && m.note == "Asked not to be written to"));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
