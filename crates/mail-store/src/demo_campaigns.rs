//! A campaign for the demo account (ADR 0027): one ask sent to fourteen
//! invented people six days ago, what followed, and the campaign adopted
//! from it, so the campaign's page is not empty. Every conversation is
//! archived and read: it changes no Inbox count and no workflow's queue.
//!
//! All content is invented; every address is under `example.com`/`.org`.

use mail_domain::{Body, EmailAddress, LabelId, MessageId, ThreadId};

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
                messages.push(message(
                    &thread,
                    1,
                    daemon,
                    me.clone(),
                    format!("Undeliverable: {SUBJECT}"),
                    &text,
                    sent + MINUTE,
                ));
            }
            Then::Away(text) => {
                messages.push(message(
                    &thread,
                    1,
                    them.clone(),
                    me.clone(),
                    format!("Automatic reply: {SUBJECT}"),
                    text,
                    sent + MINUTE,
                ));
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
        assert_eq!(all.len(), 1);
        let id = all[0].id;
        assert_eq!((all[0].name.as_str(), all[0].aim_count), (NAME, Some(AIM_COUNT)));
        let counts = db.read_blocking(move |c| campaigns::counts(c, id)).unwrap();
        let of = |s: &str| counts.iter().find(|(state, _)| state == s).map_or(0, |(_, n)| *n);
        assert_eq!(
            (of("to_answer"), of("no_answer"), of("away"), of("bounced"), of("answered"), of("agreed")),
            (4, 5, 1, 1, 1, 2)
        );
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
}
