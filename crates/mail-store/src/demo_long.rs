//! A long conversation for the demo account: thirteen messages among five
//! people, so the reader's fold ("10 earlier messages") has something to
//! fold. It is archived and read, so it changes no Inbox count and no
//! workflow's queue: it is the first row of Archive.
//!
//! All content is invented; every address is under `example.com`/`.org`.

use mail_domain::{Body, EmailAddress, LabelId, MessageId, ThreadId};

use crate::db::Db;
use crate::demo::{DemoStats, ME};
use crate::error::StoreResult;
use crate::write::{IncomingMessage, MailWriter};

/// The conversation's id.
pub const THREAD: &str = "demolong-offsite";

const SUBJECT: &str = "Planning the spring offsite";

/// Who wrote each message ("" is the user) and what they said.
const MESSAGES: &[(&str, &str, &str)] = &[
    (
        "Morgan Okafor",
        "morgan.okafor@example.com",
        "Starting a thread for the spring offsite. Two days, somewhere we can all reach by train. Ideas for where and when?",
    ),
    (
        "Sam Rivera",
        "sam.rivera@example.com",
        "The last week of April suits my team. I would avoid the Monday: half of us travel back from a conference.",
    ),
    (
        "Taylor Chen",
        "taylor.chen@example.com",
        "April works. For the place, the lake house we used two years ago has the big room and sleeps twelve.",
    ),
    (
        "",
        "",
        "The lake house was good. Can we check it has a second room for the smaller sessions? We ran out of space last time.",
    ),
    (
        "Avery Kim",
        "avery.kim@example.com",
        "I called them. There is a second room now, for eight, and the kitchen has been redone. They are free on the 22nd and 23rd.",
    ),
    (
        "Morgan Okafor",
        "morgan.okafor@example.com",
        "The 22nd and 23rd it is, unless someone objects by Friday. Sam, does that clear your conference?",
    ),
    ("Sam Rivera", "sam.rivera@example.com", "It does. We are back on the 20th."),
    (
        "Taylor Chen",
        "taylor.chen@example.com",
        "On the agenda: I would like half a day on the roadmap and half a day with no slides at all. The rest can be whatever people bring.",
    ),
    (
        "Jordan Park",
        "jordan.park@example.org",
        "Joining late. I can run the no-slides half day if nobody else wants it. I have a format that worked well for us last year.",
    ),
    (
        "",
        "",
        "Yes please, Jordan. I will take the roadmap half day. Avery, can you hold the booking in the company's name?",
    ),
    (
        "Avery Kim",
        "avery.kim@example.com",
        "Held until the end of next week. They need a head count and any dietary needs by then.",
    ),
    (
        "Morgan Okafor",
        "morgan.okafor@example.com",
        "I make it eleven of us. I will collect dietary needs in a separate note so this thread stays about the plan.",
    ),
    (
        "Taylor Chen",
        "taylor.chen@example.com",
        "One last thing before we book: the train back on the 23rd leaves at 16:10, so we should end by 15:00. I have drafted the two days around that and will send the outline tomorrow.",
    ),
];

/// Write the conversation, its last message twenty minutes before `now`.
/// Blocking, like [`crate::demo::generate`].
pub fn generate(db: &Db, now: i64) -> StoreResult<DemoStats> {
    let me = EmailAddress::new(Some("Me"), ME);
    let people: Vec<EmailAddress> = {
        let mut seen: Vec<&str> = Vec::new();
        MESSAGES
            .iter()
            .filter(|(_, email, _)| {
                !email.is_empty() && !seen.contains(email) && {
                    seen.push(email);
                    true
                }
            })
            .map(|(name, email, _)| EmailAddress::new(Some(name), email))
            .collect()
    };
    let count = MESSAGES.len() as i64;
    let messages: Vec<IncomingMessage> = MESSAGES
        .iter()
        .enumerate()
        .map(|(i, (name, email, text))| {
            let from_me = email.is_empty();
            let from = if from_me { me.clone() } else { EmailAddress::new(Some(name), email) };
            // Seven hours apart, the last one twenty minutes ago.
            let at = now - 20 * 60_000 - (count - 1 - i as i64) * 7 * 3_600_000;
            let author = if from_me { "Me" } else { name.split(' ').next().unwrap_or(name) };
            let mut to: Vec<EmailAddress> = people.iter().filter(|p| p.email != from.email).cloned().collect();
            if !from_me {
                to.insert(0, me.clone());
            }
            IncomingMessage {
                id: MessageId::new(format!("{THREAD}-m{i}")),
                thread_id: ThreadId::new(THREAD),
                rfc822_message_id: Some(format!("<{THREAD}.{i}@example.com>")),
                from: Some(from),
                to,
                subject: if i == 0 { SUBJECT.to_owned() } else { format!("Re: {SUBJECT}") },
                date: at,
                internal_date: at,
                snippet: text.chars().take(120).collect(),
                label_ids: if from_me { vec![LabelId::new("SENT")] } else { vec![LabelId::new("CATEGORY_PERSONAL")] },
                size_estimate: 2_000 + text.len() as u64,
                body: Some(Body {
                    text_plain: Some(format!("{text}\n\n{author}")),
                    html_sanitized: Some(format!("<p>{text}</p><p>{author}</p>")),
                    has_remote_images: false,
                }),
                ..Default::default()
            }
        })
        .collect();
    let stats = DemoStats { threads: 1, messages: messages.len() as u32 };
    db.write_blocking(move |tx| {
        let mut w = MailWriter::new(tx);
        for m in &messages {
            w.upsert_message(m)?;
        }
        w.finish()?;
        Ok(())
    })?;
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::read;

    #[test]
    fn the_demo_has_a_conversation_long_enough_to_fold() {
        let dir = std::env::temp_dir().join(format!("kaluta-demo-long-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        let now = 1_790_000_000_000;
        let stats = generate(&db, now).unwrap();
        assert_eq!(stats.messages, 13);
        let (_, messages) =
            db.read_blocking(|c| read::get_thread(c, &ThreadId::new(THREAD))).unwrap().expect("the conversation");
        assert_eq!(messages.len(), 13);
        assert!(messages.windows(2).all(|w| w[0].date < w[1].date), "in order");
        assert!(messages.iter().all(|m| m.from.as_ref().is_some_and(|f| f.email.contains("@example."))));
        let inbox = db.read_blocking(|c| read::list_threads(c, "INBOX", None, 10)).unwrap();
        assert!(inbox.rows.is_empty(), "archived: no Inbox count or workflow changes");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
