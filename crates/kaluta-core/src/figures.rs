//! Figures over time (ADR 0029, spec §14.13): the week on Today. One row
//! a day, counts and durations only; a day the app was not opened is a
//! gap. The row for a day is written at the first look of a later day,
//! from what stood at that day's own first look.

use chrono::{Days, NaiveDate, TimeZone};
use mail_domain::Millis;
use mail_store::figures as store;

use crate::workflows::{MAX_SET, REPLIES_DAYS, WorkflowKind};
use crate::{Core, CoreError, runtime};

/// A draft whose sent text differs from Kaluta's by no more than this
/// share of its words went *as written*.
const AS_WRITTEN: f64 = 0.05;
/// Decisions listed behind *Kaluta's suggestion taken*.
const DECIDED_SHOWN: u32 = 200;

/// One day of the week on Today.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DayFigure {
    /// The local day, `YYYY-MM-DD`.
    pub day: String,
    /// Whether the app was opened that day; the rest is zero when not.
    pub kept: bool,
    /// The day's estimate as it stood at its first look.
    pub estimate_secs: u32,
    pub spent_secs: u32,
    pub arrived: u32,
    /// Emails that left the Inbox, worked out from its change: approximate.
    pub cleared: u32,
    /// Replies owed at the day's first look.
    pub owed: u32,
}

/// The week on Today (ADR 0029).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct WeekFigures {
    /// Days kept in all, today included once it is opened: the week is
    /// shown from seven.
    pub days_kept: u32,
    /// The seven days ending today, oldest first; today is as it stands.
    pub days: Vec<DayFigure>,
    /// The seven days before those.
    pub before: Vec<DayFigure>,
    /// Emails in the Inbox at the first look of the week's first kept day.
    pub carried: u32,
    /// Replies owed now, and the age of the oldest.
    pub owed: u32,
    pub oldest_owed_secs: Option<i64>,
    /// Triage decisions this week that had a suggestion, and how many
    /// took it; the same for the week before.
    pub taken: u32,
    pub taken_of: u32,
    pub taken_before: u32,
    pub taken_of_before: u32,
    /// Kaluta's drafts sent this week, and how many went as written.
    pub as_written: u32,
    pub drafts: u32,
}

/// A Triage decision that had a suggestion.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SuggestionDecided {
    pub thread_id: String,
    pub sender: String,
    pub subject: String,
    /// `reply`, `task`, `archive` or `leave`.
    pub suggested: String,
    pub decided: String,
    pub at: i64,
}

/// Whether a workflow is one of the day's jobs with mail in it: Agents and
/// Teach Kaluta are places in the sidebar, and are not in the day's
/// minutes (design review 2026-12, *The Dashboard with figures*).
pub(crate) fn is_job(kind: WorkflowKind) -> bool {
    !matches!(kind, WorkflowKind::Agents | WorkflowKind::Teach)
}

fn local_date(ms: Millis) -> NaiveDate {
    match chrono::Local.timestamp_millis_opt(ms) {
        chrono::LocalResult::Single(t) | chrono::LocalResult::Ambiguous(t, _) => t.date_naive(),
        chrono::LocalResult::None => NaiveDate::default(),
    }
}

/// When the local day `d` starts.
fn day_start(d: NaiveDate) -> Millis {
    let midnight = d.and_hms_opt(0, 0, 0).unwrap_or_default();
    match chrono::Local.from_local_datetime(&midnight) {
        chrono::LocalResult::Single(t) | chrono::LocalResult::Ambiguous(t, _) => t.timestamp_millis(),
        // Midnight skipped by a clock change: the hour after.
        chrono::LocalResult::None => chrono::Local
            .from_local_datetime(&(midnight + chrono::Duration::hours(1)))
            .earliest()
            .map_or(0, |t| t.timestamp_millis()),
    }
}

fn key(d: NaiveDate) -> String {
    d.format("%Y-%m-%d").to_string()
}

fn back(d: NaiveDate, days: u64) -> NaiveDate {
    d.checked_sub_days(Days::new(days)).unwrap_or(d)
}

/// The days before `now`'s, newest first, as keys (the demo's history).
pub(crate) fn days_before(now: Millis, count: u64) -> Vec<String> {
    let today = local_date(now);
    (1..=count).map(|n| key(back(today, n))).collect()
}

fn count(n: i64) -> u32 {
    n.clamp(0, i64::from(u32::MAX)) as u32
}

fn from_row(r: &store::DayRow) -> DayFigure {
    DayFigure {
        day: r.day.clone(),
        kept: true,
        estimate_secs: count(r.estimate_secs),
        spent_secs: count(r.spent_secs),
        arrived: count(r.arrived),
        cleared: count(r.cleared),
        owed: count(r.owed),
    }
}

fn gap(day: String) -> DayFigure {
    DayFigure { day, kept: false, estimate_secs: 0, spent_secs: 0, arrived: 0, cleared: 0, owed: 0 }
}

#[uniffi::export]
impl Core {
    /// The week on Today. Also keeps the record: the first call of a day
    /// writes the row of the day last opened and opens today.
    pub async fn week_figures(&self) -> Result<WeekFigures, CoreError> {
        self.week_figures_at(mail_sync::now_millis()).await
    }

    /// This week's Triage decisions that had a suggestion, newest first:
    /// the list behind *Kaluta's suggestion taken*.
    pub async fn week_decided(&self) -> Result<Vec<SuggestionDecided>, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move {
            Ok(db
                .read(move |c| {
                    let from = day_start(back(local_date(now), 6));
                    Ok(store::decided(c, from, now + 1, DECIDED_SHOWN)?
                        .into_iter()
                        .map(|d| SuggestionDecided {
                            thread_id: d.thread_id,
                            sender: d.sender,
                            subject: d.subject,
                            suggested: d.suggested,
                            decided: d.decided,
                            at: d.at,
                        })
                        .collect())
                })
                .await?)
        })
        .await
    }
}

impl Core {
    pub(crate) async fn week_figures_at(&self, now: Millis) -> Result<WeekFigures, CoreError> {
        let db = self.db()?;
        let today = local_date(now);
        let today_key = key(today);

        // The record first: is today open?
        let (open, inbox, filling) = {
            let db = db.clone();
            runtime::run(async move {
                Ok(db
                    .read(|c| {
                        Ok((
                            store::opening(c)?,
                            mail_store::cleanup::inbox_count(c)? as i64,
                            mail_store::queue::inbox_filling(c)?,
                        ))
                    })
                    .await?)
            })
            .await?
        };
        let is_today = open.as_ref().is_some_and(|o| o.day == today_key);
        if !is_today {
            // What stands now, for today's opening.
            let overview = self.workflow_overview().await?;
            let estimate: u32 = overview.workflows.iter().filter(|w| is_job(w.kind)).map(|w| w.estimate_secs).sum();
            let waiting =
                overview.workflows.iter().find(|w| w.kind == WorkflowKind::Waiting).map_or(0, |w| i64::from(w.count));
            let (db, today_key) = (db.clone(), today_key.clone());
            runtime::run(async move {
                Ok(db
                    .write(move |tx| {
                        if let Some(old) = store::opening(tx)? {
                            // A day from before: its row, once.
                            if let Ok(day) = NaiveDate::parse_from_str(&old.day, "%Y-%m-%d") {
                                let end = day.succ_opt().map_or(now, day_start);
                                store::close_day(tx, &old, day_start(day), end)?;
                            }
                        }
                        // Not while the Inbox is still filling: a partial
                        // count would stand as what was carried.
                        if !filling {
                            let owed = mail_store::workflows::replies_candidates(tx, now, REPLIES_DAYS, MAX_SET)?;
                            store::open_day(
                                tx,
                                &store::Opening {
                                    day: today_key,
                                    opened_at: now,
                                    estimate_secs: i64::from(estimate),
                                    carried: inbox,
                                    owed: owed.len() as i64,
                                    oldest_owed_secs: owed
                                        .iter()
                                        .map(|c| c.at)
                                        .min()
                                        .map(|at| (now - at).max(0) / 1000),
                                    waiting,
                                    inbox_last: inbox,
                                },
                            )?;
                        }
                        Ok(())
                    })
                    .await?)
            })
            .await?;
        } else if open.as_ref().is_some_and(|o| o.inbox_last != inbox) {
            let db = db.clone();
            runtime::run(async move { Ok(db.write(move |tx| store::note_inbox(tx, inbox)).await?) }).await?;
        }

        runtime::run(async move {
            Ok(db
                .read(move |c| {
                    let first = back(today, 6);
                    let rows = store::rows(c, &key(back(today, 13)))?;
                    let day = |d: NaiveDate| {
                        let k = key(d);
                        rows.iter().find(|r| r.day == k).map_or_else(|| gap(k), from_row)
                    };
                    let mut days: Vec<DayFigure> = (1..=6).rev().map(|n| day(back(today, n))).collect();
                    let before: Vec<DayFigure> = (7..=13).rev().map(|n| day(back(today, n))).collect();

                    let owed = mail_store::workflows::replies_candidates(c, now, REPLIES_DAYS, MAX_SET)?;
                    let open = store::opening(c)?.filter(|o| o.day == key(today));
                    let start = day_start(today);
                    let came = store::arrived(c, start, now + 1)?;
                    days.push(match &open {
                        Some(o) => DayFigure {
                            day: key(today),
                            kept: true,
                            estimate_secs: count(o.estimate_secs),
                            spent_secs: count(store::spent_secs(c, start, now + 1)?),
                            arrived: count(came),
                            cleared: count(store::cleared(c, o, now + 1)?),
                            owed: count(o.owed),
                        },
                        None => gap(key(today)),
                    });

                    let week_start = day_start(first);
                    let (taken, taken_of) = store::suggestions_taken(c, week_start, now + 1)?;
                    let (taken_before, taken_of_before) =
                        store::suggestions_taken(c, day_start(back(today, 13)), week_start)?;
                    let (as_written, drafts) = store::drafts_as_written(c, week_start, now + 1, AS_WRITTEN)?;
                    // What the week began with: the first kept day's.
                    let carried = rows
                        .iter()
                        .find(|r| r.day >= key(first))
                        .map(|r| r.carried)
                        .or(open.as_ref().map(|o| o.carried))
                        .unwrap_or(0);
                    Ok(WeekFigures {
                        days_kept: store::days_kept(c)? + u32::from(open.is_some()),
                        days,
                        before,
                        carried: count(carried),
                        owed: owed.len() as u32,
                        oldest_owed_secs: owed.iter().map(|c| c.at).min().map(|at| (now - at).max(0) / 1000),
                        taken,
                        taken_of,
                        taken_before,
                        taken_of_before,
                        as_written,
                        drafts,
                    })
                })
                .await?)
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use futures::executor::block_on;

    use super::*;
    use crate::{CoreConfig, CoreEvent};

    struct Quiet;
    impl crate::EventListener for Quiet {
        fn on_event(&self, _account: Option<String>, _event: CoreEvent) {}
    }

    fn core(name: &str) -> Arc<Core> {
        let dir = std::env::temp_dir().join(format!("kaluta-core-figures-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Quiet),
        )
        .unwrap();
        block_on(core.clone().open_account("demo".into())).unwrap();
        core
    }

    const DAY: Millis = 86_400_000;

    #[test]
    fn the_demo_has_a_week_to_show() {
        let core = core("demo");
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let week = block_on(core.week_figures()).unwrap();
        assert!(week.days_kept >= 7, "enough days for the week to be shown: {}", week.days_kept);
        assert_eq!((week.days.len(), week.before.len()), (7, 7));
        assert!(week.days.iter().all(|d| d.kept), "today is open and the six before have rows");
        assert_eq!(week.before.iter().filter(|d| !d.kept).count(), 1, "the day the app was not opened is a gap");
        assert!(week.days.iter().map(|d| d.spent_secs).sum::<u32>() > 0);
        assert!(week.days.iter().map(|d| d.arrived).sum::<u32>() > 0);
        assert_eq!((week.taken, week.taken_of), (51, 61));
        assert_eq!((week.taken_before, week.taken_of_before), (33, 44));
        assert_eq!((week.as_written, week.drafts), (7, 9));
        assert!(week.owed > 0 && week.oldest_owed_secs.is_some(), "the demo owes replies");
        let decided = block_on(core.week_decided()).unwrap();
        assert_eq!(decided.len(), 61, "the list behind the figure is the figure's size");
    }

    #[test]
    fn a_days_row_is_written_once_at_a_later_days_first_look() {
        let core = core("days");
        block_on(core.debug_seed_workflow_demo(0)).unwrap();
        let db = core.db().unwrap();
        // The demo's own history out of the way.
        db.write_blocking(|tx| Ok(tx.execute("DELETE FROM daily_figures", []).map(|_| ())?)).unwrap();
        let now = mail_sync::now_millis();
        let today = key(local_date(now));

        let first = block_on(core.week_figures_at(now)).unwrap();
        assert_eq!(first.days_kept, 1, "today is open and nothing is written yet");
        let open = db.read_blocking(store::opening).unwrap().unwrap();
        assert_eq!(open.day, today);
        assert!(open.carried > 0 && open.estimate_secs > 0, "what stood at the first look: {open:?}");
        assert!(db.read_blocking(|c| store::rows(c, "")).unwrap().is_empty());

        // Later the same day: the opening stands.
        block_on(core.week_figures_at(now + 1000)).unwrap();
        assert_eq!(db.read_blocking(store::opening).unwrap().unwrap().opened_at, now);

        // Three days on: the day last opened gets its row; the two days
        // between were not opened and are gaps.
        let later = now + 3 * DAY;
        let week = block_on(core.week_figures_at(later)).unwrap();
        let rows = db.read_blocking(|c| store::rows(c, "")).unwrap();
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].day, today);
        assert_eq!(rows[0].estimate_secs, open.estimate_secs, "the estimate as it stood");
        assert_eq!(rows[0].carried, open.carried);
        assert_eq!(rows[0].cleared, 0, "nothing left the Inbox");
        assert_eq!(week.days_kept, 2);
        let kept: Vec<bool> = week.days.iter().rev().take(4).map(|d| d.kept).collect();
        assert_eq!(kept, [true, false, false, true], "newest first: today, two gaps, the day with a row");

        // Asked again: the row is not written twice or changed.
        block_on(core.week_figures_at(later + 5000)).unwrap();
        assert_eq!(db.read_blocking(|c| store::rows(c, "")).unwrap(), rows);
    }

    #[test]
    fn the_row_holds_counts_and_durations_only() {
        let core = core("counts");
        let db = core.db().unwrap();
        let columns: Vec<(String, String)> = db
            .read_blocking(|c| {
                let mut stmt = c.prepare("SELECT name, type FROM pragma_table_info('daily_figures')")?;
                let rows = stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?;
                Ok(rows.collect::<Result<_, _>>()?)
            })
            .unwrap();
        assert!(!columns.is_empty());
        for (name, kind) in columns {
            assert!(name == "day" || kind == "INTEGER", "{name} is {kind}: only the day is text (ADR 0029 line 2)");
        }
    }
}
