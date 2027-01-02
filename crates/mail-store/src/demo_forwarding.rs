//! Forwards for the demo account (spec §14.15): three monthly receipts
//! from one sender, each forwarded by the user to the same bookkeeping
//! address. That is the pattern Kaluta proposes a forwarding rule from,
//! so Teach Kaluta has a forwarding proposal to show; the proposal itself
//! is made by the core's own code from this mail, never written here.
//! The receipts are archived and read: no Inbox count or queue changes.
//!
//! All content is invented; every address is under `example.com`/`.org`.

use mail_domain::{Body, EmailAddress, LabelId, MessageId, ThreadId};

use crate::db::Db;
use crate::demo::{DemoStats, ME};
use crate::error::StoreResult;
use crate::write::{IncomingMessage, MailWriter};

pub const SENDER: &str = "billing@ledgerline.example.com";
pub const RECIPIENT: &str = "books@example.org";
const DAY: i64 = 86_400_000;

/// The month on each receipt, and how many days ago it came.
const RECEIPTS: &[(&str, i64)] = &[("October", 64), ("November", 33), ("December", 3)];

/// Write the receipts and the user's forwards of them, dated back from
/// `now`. Blocking, like [`crate::demo::generate`].
pub fn generate(db: &Db, now: i64) -> StoreResult<DemoStats> {
    let me = EmailAddress::new(Some("Me"), ME);
    let sender = EmailAddress::new(Some("Ledgerline Billing"), SENDER);
    let books = EmailAddress::new(Some("Bookkeeping"), RECIPIENT);
    let mut messages: Vec<IncomingMessage> = Vec::new();
    for (month, ago) in RECEIPTS {
        let thread = format!("demofwd-{}", month.to_lowercase());
        let subject = format!("Receipt: Ledgerline, {month}");
        let text =
            format!("Thank you for your payment. Your receipt for {month} is below.\n\nLedgerline Team plan: 48.00");
        let at = now - ago * DAY;
        let message =
            |n: u32, from: &EmailAddress, to: &EmailAddress, subject: String, text: String, at: i64| IncomingMessage {
                id: MessageId::new(format!("{thread}-m{n}")),
                thread_id: ThreadId::new(thread.clone()),
                rfc822_message_id: Some(format!("<{thread}.{n}@example.com>")),
                from: Some(from.clone()),
                to: vec![to.clone()],
                subject,
                date: at,
                internal_date: at,
                snippet: text.chars().take(120).collect(),
                label_ids: vec![LabelId::new(if from.email == ME { "SENT" } else { "CATEGORY_UPDATES" })],
                size_estimate: 2_000 + text.len() as u64,
                body: Some(Body {
                    html_sanitized: Some(format!("<p>{}</p>", text.replace('\n', "<br>"))),
                    text_plain: Some(text),
                    has_remote_images: false,
                }),
                ..Default::default()
            };
        messages.push(message(0, &sender, &me, subject.clone(), text.clone(), at));
        // Forwarded the same afternoon, as it was each month.
        let forwarded = format!("For the books.\n\n---------- Forwarded message ----------\n{text}");
        messages.push(message(1, &me, &books, format!("Fwd: {subject}"), forwarded, at + 4 * 3_600_000));
    }
    let stats = DemoStats { threads: RECEIPTS.len() as u32, messages: messages.len() as u32 };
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
    use crate::{forward_rules, read};

    #[test]
    fn the_demo_has_three_receipts_each_forwarded_to_the_same_address() {
        let dir = std::env::temp_dir().join(format!("kaluta-demo-forwarding-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        let now = 1_790_000_000_000;
        assert_eq!(generate(&db, now).unwrap().messages, 6);
        // As the core's watcher reads them: forwards of that sender's
        // mail, all to one address, within its ninety days.
        let forwards = db.read_blocking(move |c| forward_rules::sent_forwards(c, now - 90 * DAY)).unwrap();
        assert_eq!(forwards.len(), 3);
        assert!(forwards.iter().all(|f| f.recipient == RECIPIENT && f.original.from_email == SENDER));
        assert!(forwards.iter().all(|f| f.original.subject.starts_with("Receipt: Ledgerline, ")));
        // None of that sender's mail was left unforwarded: it is "always".
        let received = db.read_blocking(move |c| forward_rules::received_from(c, SENDER, false, 0)).unwrap();
        assert_eq!(received.len(), 3);
        let inbox = db.read_blocking(|c| read::list_threads(c, "INBOX", None, 10)).unwrap();
        assert!(inbox.rows.is_empty(), "archived: no Inbox count or workflow changes");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
