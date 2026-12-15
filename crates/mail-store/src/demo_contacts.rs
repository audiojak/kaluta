//! The demo's contacts (spec §14.16): what Kaluta knows about the people
//! of the workflow demo ([`crate::demo_workflows`]), so the Contacts page
//! and a contact's page have something to show. Accepted items, tags, an
//! open topic, a commitment each way, and a few items held for review.
//! All content is invented; every address is under `example.com`/`.org`.
//!
//! Whenever the data model gains something a page shows, the demo gains
//! rows for it here or beside this file, in the same change.

use rusqlite::Transaction;

use crate::contact_facts::{self, ContactFactRow, PersonRow};
use crate::db::Db;
use crate::error::StoreResult;

const DAY: i64 = 86_400_000;

/// What the demo knows about one person.
struct Person {
    email: &'static str,
    /// The name the user gave, where it differs from the mail's.
    name: Option<&'static str>,
    tags: &'static [&'static str],
    items: &'static [Item],
}

/// kind, label, value, class, and how it stands.
struct Item {
    kind: &'static str,
    label: &'static str,
    value: &'static str,
    class: &'static str,
    /// Commitments: `you` or `them`.
    owed_by: Option<&'static str>,
    /// Commitments: due this many days from now.
    due_in_days: Option<i64>,
    /// `accepted`, or `proposed` (held for the user's review).
    status: &'static str,
    /// `you` or `learned`.
    source: &'static str,
}

const fn fact(label: &'static str, value: &'static str, class: &'static str) -> Item {
    Item { kind: "fact", label, value, class, owed_by: None, due_in_days: None, status: "accepted", source: "learned" }
}

const fn told(label: &'static str, value: &'static str, class: &'static str) -> Item {
    Item { kind: "fact", label, value, class, owed_by: None, due_in_days: None, status: "accepted", source: "you" }
}

const fn held(label: &'static str, value: &'static str, class: &'static str) -> Item {
    Item { kind: "fact", label, value, class, owed_by: None, due_in_days: None, status: "proposed", source: "learned" }
}

const fn topic(label: &'static str, value: &'static str) -> Item {
    Item {
        kind: "topic",
        label,
        value,
        class: "topic",
        owed_by: None,
        due_in_days: None,
        status: "accepted",
        source: "learned",
    }
}

const fn owed(by: &'static str, label: &'static str, value: &'static str, days: i64) -> Item {
    Item {
        kind: "commitment",
        label,
        value,
        class: "agreement",
        owed_by: Some(by),
        due_in_days: Some(days),
        status: "accepted",
        source: "learned",
    }
}

const PEOPLE: &[Person] = &[
    Person {
        email: "morgan.okafor@example.com",
        name: None,
        tags: &["rel.customer"],
        items: &[
            fact("Role", "Head of operations at Acme", "role"),
            fact("Decides", "Signs the renewal; finance checks the numbers first", "role"),
            told("Prefers", "Short answers with the figure in the first line", "preference"),
            topic("Renewal for next year", "Asked whether two years keeps this year's per-seat price"),
            owed("you", "Answer on two-year pricing", "Their finance team needs it by Friday", 3),
            held("Budget cycle", "Plans next year's budget in December", "money"),
        ],
    },
    Person {
        email: "sam.rivera@example.com",
        name: None,
        tags: &["rel.colleague"],
        items: &[
            told("Role", "My assistant; keeps the calendar", "role"),
            fact("Works", "Mornings, Pacific time", "preference"),
            topic("Board prep", "Looking for a time on Thursday with Avery"),
            owed("you", "Pick a time for board prep", "Thursday at 2 or Friday at 10", 1),
        ],
    },
    Person {
        email: "taylor.chen@example.com",
        name: None,
        tags: &["rel.colleague"],
        items: &[
            fact("Role", "Design lead; runs the designer interviews", "role"),
            topic("Designer offer", "Leans towards an offer; asked whether to meet them once more"),
            owed("you", "Decide on the designer offer", "Taylor is waiting to start on the offer", 0),
        ],
    },
    Person {
        email: "avery.kim@example.com",
        name: None,
        tags: &["rel.colleague"],
        items: &[
            fact("Role", "Engineering lead; owns the launch", "role"),
            topic("Launch date", "QA signed off; the pricing page copy is the open item"),
            owed("them", "Pricing page copy", "Avery's team sends the final copy", 2),
            held("Out of office", "Away the last week of December", "personal"),
        ],
    },
    Person {
        email: "jordan.park@example.org",
        name: None,
        tags: &["rel.professional-adviser"],
        items: &[
            fact("Role", "Adviser; makes introductions", "role"),
            topic("Intro to Riley Moreau", "Riley runs partnerships at a company with the same customers"),
        ],
    },
    Person {
        email: "riley.moreau@example.org",
        name: None,
        tags: &["rel.prospect"],
        items: &[
            fact("Role", "Runs partnerships", "role"),
            fact("Met through", "Jordan Park's introduction", "identity"),
            held("Wants", "A joint webinar in the new year", "topic"),
        ],
    },
    Person {
        email: "reese.tanaka@example.org",
        name: Some("Reese Tanaka (pricing)"),
        tags: &["rel.prospect"],
        items: &[
            fact("Role", "Procurement lead", "role"),
            told("Call", "Prefers a call to a long email", "preference"),
            topic("Pricing call", "Wants volume pricing for forty seats"),
            owed("them", "Seat count", "Reese confirms the number of seats before the call", 1),
        ],
    },
    Person {
        email: "peyton.kowalski@example.com",
        name: None,
        tags: &["rel.colleague"],
        items: &[
            fact("Role", "Product manager; sends the standup notes", "role"),
            fact("Standup", "Notes go out every weekday afternoon", "preference"),
        ],
    },
    Person {
        email: "kendall.lindqvist@example.org",
        name: None,
        tags: &["rel.vendor"],
        items: &[
            fact("Role", "Account manager at our hosting provider", "role"),
            fact("Billing", "Invoices on the first of the month", "money"),
            held("Renewal", "Our hosting contract renews in March", "deadline"),
        ],
    },
    Person {
        email: "quinn.silva@example.org",
        name: None,
        tags: &[],
        items: &[
            told("Friend", "From university; not work", "personal"),
            topic("Dinner", "Asked about dinner next Wednesday or Thursday"),
        ],
    },
];

/// Add the demo's contacts to `db`, dated back from `now`. Run after the
/// demo's mail, so each address is one mail has recorded. Returns how
/// many people have something to show.
pub fn generate(db: &Db, now: i64) -> StoreResult<u32> {
    db.write_blocking(move |tx| {
        for (n, p) in PEOPLE.iter().enumerate() {
            // Newest first in the list is the order written here.
            let at = now - (n as i64) * DAY / 4;
            person(tx, p, at)?;
        }
        Ok(())
    })?;
    Ok(PEOPLE.len() as u32)
}

fn person(tx: &Transaction<'_>, p: &Person, at: i64) -> StoreResult<()> {
    let id = contact_facts::ensure_person(tx, p.email, at)?;
    if let Some(name) = p.name {
        contact_facts::put_person(tx, &PersonRow { id, name: Some(name.to_owned()), created_at: at })?;
    }
    for tag in p.tags {
        contact_facts::insert(
            tx,
            &ContactFactRow {
                person_id: id,
                kind: "tag".into(),
                value: (*tag).to_owned(),
                class: "other".into(),
                use_: "free".into(),
                source: "you".into(),
                risk: "low".into(),
                status: "accepted".into(),
                seen: true,
                created_at: at,
                updated_at: at,
                ..Default::default()
            },
        )?;
    }
    for item in p.items {
        let open = matches!(item.kind, "topic" | "commitment");
        contact_facts::insert(
            tx,
            &ContactFactRow {
                person_id: id,
                kind: item.kind.to_owned(),
                label: item.label.to_owned(),
                value: item.value.to_owned(),
                class: item.class.to_owned(),
                owed_by: item.owed_by.map(str::to_owned),
                due: item.due_in_days.map(|d| at + d * DAY),
                state: open.then(|| "open".to_owned()),
                use_: "free".into(),
                as_of: Some(at - DAY),
                source: item.source.to_owned(),
                risk: "low".into(),
                status: item.status.to_owned(),
                seen: item.status == "accepted",
                created_at: at - DAY,
                updated_at: at,
                ..Default::default()
            },
        )?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_demo_has_contacts_with_items_tags_and_some_held() {
        let dir = std::env::temp_dir().join(format!("kaluta-demo-contacts-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let db = Db::open(&dir.join("mail.sqlite")).unwrap();
        let now = 1_800_000_000_000;
        crate::demo_workflows::generate(&db, now).unwrap();
        assert_eq!(generate(&db, now).unwrap() as usize, PEOPLE.len());

        let (people, held, tagged) = db
            .read_blocking(|conn| {
                let people = contact_facts::people_with_items(conn)?;
                let held = contact_facts::held_count(conn)?;
                let tagged = contact_facts::tag_counts(conn)?;
                Ok((people, held, tagged))
            })
            .unwrap();
        assert_eq!(people.len(), PEOPLE.len(), "everyone has something to show");
        assert!(held >= 3, "some items wait for review");
        assert!(tagged.iter().any(|(id, n)| id == "rel.colleague" && *n >= 3));
        // Every tag named is one the account has, and the people are the
        // demo's own: all but one (whose first mail arrives later, known
        // so far from an introduction) have mail already.
        db.read_blocking(|conn| {
            let mut without_mail = Vec::new();
            for p in PEOPLE {
                for tag in p.tags {
                    assert!(contact_facts::get_tag(conn, tag)?.is_some(), "{tag}");
                }
                let row = contact_facts::address_row(conn, p.email)?.expect(p.email);
                if row.sent_count + row.received_count == 0 {
                    without_mail.push(p.email);
                }
            }
            assert_eq!(without_mail, ["riley.moreau@example.org"]);
            Ok(())
        })
        .unwrap();
    }
}
