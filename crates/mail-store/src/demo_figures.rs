//! Demo history for the week on Today (ADR 0029): a row for each of the
//! last days but one (a day the app was not opened), Triage decisions
//! with what Kaluta suggested, and a few drafts with how they were sent.
//! Invented, and holding no text beyond invented senders and subjects.

use mail_domain::Millis;
use rusqlite::params;

use crate::Db;
use crate::error::StoreResult;
use crate::figures::{DayRow, put_row};

const DAY_MS: Millis = 86_400_000;

/// Minutes estimated, minutes spent, arrived, cleared, replies owed: one
/// line a day, the day before today first.
const DAYS: [(i64, i64, i64, i64, i64); 13] = [
    (26, 22, 9, 11, 6),
    (31, 29, 12, 12, 6),
    (24, 38, 19, 15, 8),
    (35, 24, 11, 12, 9),
    (28, 31, 14, 14, 5),
    (9, 4, 2, 0, 4),
    (22, 26, 9, 10, 4),
    (30, 36, 13, 16, 7),
    // The app was not opened: a gap, never filled in.
    (0, 0, 0, 0, 0),
    (33, 41, 18, 13, 6),
    (27, 30, 12, 15, 4),
    (29, 35, 15, 12, 5),
    (25, 33, 10, 11, 3),
];
const GAP: usize = 8;

const SENDERS: [&str; 6] = [
    "taylor.chen@example.com",
    "avery.kim@example.org",
    "billing@example.com",
    "digest@example.org",
    "reese.schmidt@example.com",
    "priya.nair@example.org",
];
const SUBJECTS: [&str; 6] = [
    "Notes from Thursday",
    "Contract renewal",
    "Your invoice for December",
    "This week in design systems",
    "Customer escalation",
    "Would you be a design partner?",
];
const KINDS: [&str; 4] = ["archive", "reply", "task", "leave"];

/// Write the demo's history. `days`: the local days before today as
/// `YYYY-MM-DD`, newest first (as many as there are lines above).
pub fn generate(db: &Db, days: &[String], now: Millis) -> StoreResult<()> {
    let days: Vec<String> = days.iter().take(DAYS.len()).cloned().collect();
    db.write_blocking(move |tx| {
        let mut carried = 23;
        for (n, day) in days.iter().enumerate().rev() {
            let (estimate, spent, arrived, cleared, owed) = DAYS[n];
            if n == GAP {
                continue;
            }
            put_row(
                tx,
                &DayRow {
                    day: day.clone(),
                    estimate_secs: estimate * 60,
                    spent_secs: spent * 60,
                    arrived,
                    cleared,
                    carried,
                    owed,
                    oldest_owed_secs: Some((2 + (n as i64 % 3)) * 86_400),
                    waiting: 2 + (n as i64 % 4),
                },
            )?;
            carried = (carried + arrived - cleared).max(0);
        }
        // Triage decisions: 61 this week, 51 of them as suggested; 44 the
        // week before, 33 as suggested.
        for (count, taken, from_days) in [(61_i64, 51_i64, 0_i64), (44, 33, 7)] {
            for i in 0..count {
                // Mixed, so one day's list names several people.
                let which = (i as usize / 5 + from_days as usize) % SENDERS.len();
                let suggested = KINDS[i as usize % KINDS.len()];
                let decided = if i < taken { suggested } else { KINDS[(i as usize + 1) % KINDS.len()] };
                // Spread over five days of the stretch, a day clear of each
                // end: up to an hour earlier still falls in the same week,
                // whatever the time of day. The minute is shuffled, so the
                // changed ones are not all last.
                let at = now - (from_days + 1 + i % 5) * DAY_MS - (i * 37 % 61) * 60_000;
                tx.execute(
                    "INSERT OR REPLACE INTO triage_outcomes (thread_id, sender, subject, suggested, decided, at)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![format!("demofig-{from_days}-{i}"), SENDERS[which], SUBJECTS[which], suggested, decided, at],
                )?;
            }
        }
        // Drafts: nine sent this week, seven of them as written.
        let already: i64 =
            tx.query_row("SELECT COUNT(*) FROM ai_compositions WHERE instruction = 'demo figures'", [], |r| r.get(0))?;
        if already == 0 {
            for i in 0..9_i64 {
                let at = now - (1 + i % 6) * DAY_MS;
                tx.execute(
                    "INSERT INTO ai_compositions (created_at, updated_at, source, kind, instruction, status, distance, reviewed_at)
                     VALUES (?1, ?1, 'writing_help', 'reply', 'demo figures', 'reviewed', ?2, ?1)",
                    params![at, if i < 7 { 0.0 } else { 0.4 }],
                )?;
            }
        }
        Ok(())
    })
}
