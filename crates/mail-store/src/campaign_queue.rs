//! The account's campaign queue (ADR 0027 line 3; spec §14.17, step C7):
//! a campaign's mail goes one at a time under one cap, counted over a
//! rolling day and shared with the user's other mail, inside a send
//! window and evenly spaced. Over the cap or outside the window a send is
//! delayed and resumes by itself. Nothing here sends: it says whether the
//! next one may go, and when.

use mail_domain::Millis;
use rusqlite::{Connection, Transaction, params};

use crate::error::StoreResult;

pub const DAY: Millis = 86_400_000;
const HOUR: Millis = 3_600_000;
/// Campaign mail in a rolling day, with the user's other mail, unless
/// the user sets another (the maintainer's choice, 2026-12-30).
pub const DEFAULT_CAP: u32 = 50;
/// The gap between two of a campaign's messages.
pub const PACE: Millis = 60_000;
/// The send window: weekdays, from nine to five, in the user's time.
pub const WINDOW: (Millis, Millis) = (9 * HOUR, 17 * HOUR);

/// Whether the next message may go.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Turn {
    Go,
    /// Evenly spaced: not before this.
    Pace(Millis),
    /// The cap for a rolling day is reached: delayed until this.
    Cap(Millis),
    /// Outside the send window: delayed until it opens.
    Window(Millis),
}

/// When the send window is next open, at or after `now`: `now` itself
/// when it is open. `offset_secs` is the user's time ahead of UTC.
pub fn window_opens(now: Millis, offset_secs: i64) -> Millis {
    let local = now + offset_secs * 1_000;
    for ahead in 0..8 {
        let day = local.div_euclid(DAY) + ahead;
        // 1970-01-01 was a Thursday; 0 is Sunday.
        let weekday = (day + 4).rem_euclid(7);
        if !(1..=5).contains(&weekday) {
            continue;
        }
        let (open, close) = (day * DAY + WINDOW.0, day * DAY + WINDOW.1);
        if local < open {
            return open - offset_secs * 1_000;
        }
        if local < close {
            return now;
        }
    }
    now
}

/// Whether a message may go now. `sent` is when each of the account's
/// messages of the last day went, oldest first; `pending` is how many
/// more are on their way out; `last` is when the queue last sent one.
/// `window` is whether the send window applies.
pub fn turn(now: Millis, sent: &[Millis], pending: u32, cap: u32, last: Option<Millis>, window: Option<i64>) -> Turn {
    if let Some(offset) = window {
        let opens = window_opens(now, offset);
        if opens > now {
            return Turn::Window(opens);
        }
    }
    let used = sent.len() + pending as usize;
    if used >= cap as usize {
        // Room comes when enough of the day's messages are a day old; one
        // still on its way out has no time yet, so look again in an hour.
        let frees = sent.get(used - cap as usize).map_or(now + HOUR, |at| at + DAY);
        return Turn::Cap(frees.max(now + 1));
    }
    match last {
        Some(at) if at + PACE > now => Turn::Pace(at + PACE),
        _ => Turn::Go,
    }
}

/// When each of the account's own messages of the last day went, oldest
/// first: the user's ordinary mail and every campaign's alike.
pub fn sent_in_day(conn: &Connection, now: Millis) -> StoreResult<Vec<Millis>> {
    let mut q = conn.prepare_cached(
        "SELECT internal_date FROM messages
          WHERE is_sent_by_me = 1 AND is_draft = 0 AND internal_date > ?1 AND internal_date <= ?2
          ORDER BY internal_date",
    )?;
    Ok(q.query_map(params![now - DAY, now], |r| r.get(0))?.collect::<Result<_, _>>()?)
}

/// When the queue last sent a message.
pub fn last_sent(conn: &Connection) -> StoreResult<Option<Millis>> {
    Ok(conn
        .prepare_cached("SELECT MAX(outcome_at) FROM campaign_followup_people WHERE outcome = 'sent'")?
        .query_row([], |r| r.get(0))?)
}

/// The running campaigns with people still to be sent to, in the order
/// their follow-ups were queued, and how many people that is in all.
pub fn waiting(conn: &Connection) -> StoreResult<(Vec<i64>, u32)> {
    let mut q = conn.prepare_cached(
        "SELECT f.campaign_id, COUNT(*) FROM campaign_followup_people p
           JOIN campaign_followups f ON f.id = p.followup_id
           JOIN campaigns c ON c.id = f.campaign_id
          WHERE c.status = 'running' AND f.queued_at IS NOT NULL AND p.left_out = 0 AND p.outcome IS NULL
          GROUP BY f.campaign_id ORDER BY MIN(f.queued_at), f.campaign_id",
    )?;
    let rows: Vec<(i64, u32)> = q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?.collect::<Result<_, _>>()?;
    Ok((rows.iter().map(|r| r.0).collect(), rows.iter().map(|r| r.1).sum()))
}

/// Those still to be sent to are shown as delayed, or as queued again.
/// Returns whether anyone's state changed.
pub fn set_delayed(tx: &Transaction, delayed: bool, now: Millis) -> StoreResult<bool> {
    let (from, to) = if delayed { ("queued", "delayed") } else { ("delayed", "queued") };
    let n = tx.execute(
        "UPDATE campaign_members SET state = ?2, state_at = ?3
          WHERE state = ?1 AND EXISTS (
                SELECT 1 FROM campaign_followup_people p JOIN campaign_followups f ON f.id = p.followup_id
                 WHERE f.campaign_id = campaign_members.campaign_id AND p.email = campaign_members.email
                   AND f.queued_at IS NOT NULL AND p.left_out = 0 AND p.outcome IS NULL)",
        params![from, to, now],
    )?;
    Ok(n > 0)
}

/// Stop what has not gone (ADR 0006 line 6 as amended): everyone a
/// campaign's queued follow-ups have not reached yet is taken out of them
/// and is silent again, not queued. What went stays sent. Returns how
/// many were stopped.
pub fn stop(tx: &Transaction, campaign_id: i64, now: Millis) -> StoreResult<u32> {
    tx.execute(
        "UPDATE campaign_members
            SET state = CASE WHEN sent_at IS NULL THEN 'not_sent' ELSE 'no_answer' END, state_at = ?2
          WHERE campaign_id = ?1 AND state IN ('queued', 'delayed')",
        params![campaign_id, now],
    )?;
    let n = tx.execute(
        "UPDATE campaign_followup_people SET left_out = 1
          WHERE outcome IS NULL AND left_out = 0 AND followup_id IN (
                SELECT id FROM campaign_followups WHERE campaign_id = ?1 AND queued_at IS NOT NULL)",
        [campaign_id],
    )?;
    Ok(n as u32)
}

#[cfg(test)]
mod tests {
    use super::*;

    const MIN: Millis = 60_000;
    /// Monday 2026-12-28 12:00 UTC.
    const MONDAY_NOON: Millis = 1_798_459_200_000;

    #[test]
    fn the_window_is_weekdays_nine_to_five_in_the_users_time() {
        assert_eq!(window_opens(MONDAY_NOON, 0), MONDAY_NOON, "open");
        // Monday 08:00: opens at nine.
        assert_eq!(window_opens(MONDAY_NOON - 4 * HOUR, 0), MONDAY_NOON - 3 * HOUR);
        // Monday 17:00 is closed: Tuesday at nine.
        assert_eq!(window_opens(MONDAY_NOON + 5 * HOUR, 0), MONDAY_NOON + DAY - 3 * HOUR);
        // Friday 18:00: Monday at nine.
        let friday_evening = MONDAY_NOON + 4 * DAY + 6 * HOUR;
        assert_eq!(window_opens(friday_evening, 0), MONDAY_NOON + 7 * DAY - 3 * HOUR);
        // Saturday and Sunday likewise.
        assert_eq!(window_opens(MONDAY_NOON - DAY, 0), MONDAY_NOON - 3 * HOUR);
        // Eight hours behind UTC, Monday noon UTC is four in the morning.
        assert_eq!(window_opens(MONDAY_NOON, -8 * 3_600), MONDAY_NOON + 5 * HOUR);
        // Ten ahead, it is ten at night: Tuesday nine there is Monday 23:00 UTC.
        assert_eq!(window_opens(MONDAY_NOON, 10 * 3_600), MONDAY_NOON + 11 * HOUR);
    }

    #[test]
    fn a_turn_waits_for_the_window_the_cap_and_the_pace() {
        let now = MONDAY_NOON;
        assert_eq!(turn(now, &[], 0, 50, None, Some(0)), Turn::Go);
        // Evenly spaced: a minute after the last.
        assert_eq!(turn(now, &[], 0, 50, Some(now - 20_000), Some(0)), Turn::Pace(now + 40_000));
        assert_eq!(turn(now, &[], 0, 50, Some(now - MIN), Some(0)), Turn::Go);
        // The cap counts everything sent in the rolling day: with three of
        // three used, room comes when the oldest is a day old.
        let sent = [now - 20 * HOUR, now - 2 * HOUR, now - MIN];
        assert_eq!(turn(now, &sent, 0, 3, None, Some(0)), Turn::Cap(now + 4 * HOUR));
        assert_eq!(turn(now, &sent, 0, 4, None, Some(0)), Turn::Go);
        // One more on its way out counts too, and two must then age out.
        assert_eq!(turn(now, &sent, 1, 4, None, Some(0)), Turn::Cap(now + 4 * HOUR));
        assert_eq!(turn(now, &sent, 1, 3, None, Some(0)), Turn::Cap(now + 22 * HOUR));
        // Only things on their way out: look again in an hour.
        assert_eq!(turn(now, &[], 2, 2, None, Some(0)), Turn::Cap(now + HOUR));
        // The window comes first, and can be off.
        let sunday = now - DAY;
        assert_eq!(turn(sunday, &[], 0, 50, None, Some(0)), Turn::Window(now - 3 * HOUR));
        assert_eq!(turn(sunday, &[], 0, 50, None, None), Turn::Go);
    }
}
