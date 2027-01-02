//! The account's campaign queue (ADR 0027 line 3; spec §14.17, step C7):
//! queued campaign mail goes one message at a time under one cap for the
//! account, counted over a rolling day and shared with the user's other
//! mail, inside the send window and a minute apart. Over the cap or
//! outside the window it is delayed and resumes by itself: the app calls
//! [`Core::campaign_queue_tick`] while anything waits, and each call sends
//! at most one message an account, after the check before every send.

use mail_domain::Millis;
use mail_store::campaign_queue as store;

use crate::campaign_followups::CampaignSend;
use crate::{Core, CoreError, CoreEvent, runtime};

/// How the queue is to run: the user's settings.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct CampaignQueueSettings {
    /// Messages in a rolling day, the user's other mail included.
    pub cap: u32,
    /// Send only on weekdays from nine to five, in the user's time.
    pub window: bool,
}

/// How an account's queue stands.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignQueueStatus {
    /// People still to be sent to, across the running campaigns.
    pub waiting: u32,
    /// The account's messages in the last day, and the cap they count against.
    pub used: u32,
    pub cap: u32,
    /// `idle` (nobody waits), `sending`, `cap` (delayed: the day's cap is
    /// reached), `window` (delayed: outside the send window) or `stale`
    /// (mail has not been checked lately, so nothing can be checked).
    pub state: String,
    /// When it goes on: the next message, or when a delay ends.
    pub until: Option<Millis>,
}

/// What one turn of the queues did, for the app's timer.
#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct CampaignQueueTick {
    pub sent: u32,
    /// People still waiting, in every open account.
    pub waiting: u32,
    /// When to call again, if anyone waits.
    pub next_at: Option<Millis>,
}

/// One account's turn may look at this many people who turn out not to
/// be sent to (answered, asked to stop) before it gives way.
const MAX_SKIPS: usize = 25;

impl Core {
    /// What the queue of the account in scope could do now: its status,
    /// and the campaigns with people waiting. Marks them delayed or queued
    /// to match.
    async fn queue_look(&self, s: CampaignQueueSettings) -> Result<(CampaignQueueStatus, Vec<i64>, bool), CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let offset = s.window.then(crate::cleanup::utc_offset_now);
        let reader = db.clone();
        let (campaigns, waiting, sent, pending, last) = runtime::run(async move {
            Ok(reader
                .read(move |c| {
                    let (campaigns, waiting) = store::waiting(c)?;
                    Ok((
                        campaigns,
                        waiting,
                        store::sent_in_day(c, now)?,
                        mail_store::outbox::unsent_sends(c)?,
                        store::last_sent(c)?,
                    ))
                })
                .await?)
        })
        .await?;
        let used = sent.len() as u32 + pending;
        let status = |state: &str, until| CampaignQueueStatus { waiting, used, cap: s.cap, state: state.into(), until };
        if waiting == 0 {
            return Ok((status("idle", None), campaigns, false));
        }
        let turn = store::turn(now, &sent, pending, s.cap, last, offset);
        let delayed = matches!(turn, store::Turn::Cap(_) | store::Turn::Window(_));
        let changed =
            runtime::run(async move { Ok(db.write(move |tx| store::set_delayed(tx, delayed, now)).await?) }).await?;
        if changed {
            self.account_events().emit(CoreEvent::CampaignsChanged);
        }
        Ok(match turn {
            store::Turn::Window(at) => (status("window", Some(at)), campaigns, false),
            store::Turn::Cap(at) => (status("cap", Some(at)), campaigns, false),
            store::Turn::Pace(at) => (status("sending", Some(at)), campaigns, false),
            store::Turn::Go if !self.mail_is_fresh(now).await => (status("stale", None), campaigns, false),
            store::Turn::Go => (status("sending", Some(now)), campaigns, true),
        })
    }

    /// One turn of the queue of the account in scope: at most one message.
    async fn queue_turn(&self, s: CampaignQueueSettings) -> Result<(CampaignQueueStatus, u32), CoreError> {
        // Conversations the queue started carry the campaign's label once
        // the mail service knows them.
        self.campaign_label_pending().await;
        let (status, campaigns, go) = self.queue_look(s).await?;
        if !go {
            return Ok((status, 0));
        }
        let mut skips = 0;
        for campaign in campaigns {
            loop {
                match self.campaign_send_next(campaign).await? {
                    CampaignSend::Nothing => break,
                    CampaignSend::Sent { .. } => return Ok((self.queue_look(s).await?.0, 1)),
                    CampaignSend::Unchecked { again: true, .. } => return Ok((self.queue_look(s).await?.0, 0)),
                    CampaignSend::Skipped { .. } | CampaignSend::Unchecked { again: false, .. } => {
                        skips += 1;
                        if skips >= MAX_SKIPS {
                            return Ok((self.queue_look(s).await?.0, 0));
                        }
                    }
                }
            }
        }
        Ok((self.queue_look(s).await?.0, 0))
    }
}

#[uniffi::export]
impl Core {
    /// One turn of every open account's queue: each sends at most one
    /// message, if its cap, window and pace allow and the check before the
    /// send passes. Called by the app while anyone waits, at launch and on
    /// waking; a delayed send goes by itself on a later call.
    pub async fn campaign_queue_tick(&self, settings: CampaignQueueSettings) -> Result<CampaignQueueTick, CoreError> {
        let mut out = CampaignQueueTick::default();
        for account in self.open_account_ids() {
            match crate::registry::scoped(Some(account), self.queue_turn(settings)).await {
                Ok((status, sent)) => {
                    out.sent += sent;
                    out.waiting += status.waiting;
                    if status.waiting > 0 {
                        // Stale mail has no time of its own: look again in a minute.
                        let at = status.until.unwrap_or_else(|| mail_sync::now_millis() + store::PACE);
                        out.next_at = Some(out.next_at.map_or(at, |n: Millis| n.min(at)));
                    }
                }
                // No addresses or text: only that a queue's turn failed.
                Err(error) => tracing::warn!(kind = ?error.kind(), "campaign queue turn failed"),
            }
        }
        Ok(out)
    }

    /// How the open account's queue stands. Sends nothing.
    pub async fn campaign_queue_status(
        &self,
        settings: CampaignQueueSettings,
    ) -> Result<CampaignQueueStatus, CoreError> {
        Ok(self.queue_look(settings).await?.0)
    }

    /// Stop what has not gone: the people a campaign's queued follow-ups
    /// have not reached are taken out of them and are silent again. What
    /// went stays sent. Returns how many were stopped.
    pub async fn campaign_queue_stop(&self, campaign_id: i64) -> Result<u32, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let stopped =
            runtime::run(async move { Ok(db.write(move |tx| store::stop(tx, campaign_id, now)).await?) }).await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(stopped)
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use futures::executor::block_on;

    use super::*;
    use crate::CoreConfig;

    struct Quiet;
    impl crate::EventListener for Quiet {
        fn on_event(&self, _account: Option<String>, _event: CoreEvent) {}
    }

    fn config(name: &str) -> CoreConfig {
        let dir = std::env::temp_dir().join(format!("kaluta-core-queue-{name}-{}", std::process::id()));
        CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None }
    }

    fn open(name: &str) -> Arc<Core> {
        let core =
            Core::new(config(name), Arc::new(crate::secrets::MemorySecrets::default()), Arc::new(Quiet)).unwrap();
        block_on(core.clone().open_account("demo".into())).unwrap();
        core
    }

    /// The demo, with its campaign's first follow-up reviewed and queued
    /// for the five who have not answered.
    fn queued(name: &str) -> (Arc<Core>, i64) {
        let _ = std::fs::remove_dir_all(config(name).data_dir);
        let core = open(name);
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let c = block_on(core.campaigns()).unwrap().remove(0);
        let f = block_on(core.campaign_follow_up_begin(c.id)).unwrap();
        block_on(core.campaign_follow_up_approve(f.id)).unwrap();
        for p in &f.people {
            block_on(core.campaign_follow_up_read(f.id, p.email.clone())).unwrap();
        }
        block_on(core.campaign_follow_up_parts_shown(f.id)).unwrap();
        assert_eq!(block_on(core.campaign_follow_up_queue(f.id)).unwrap().queued, 5);
        (core, c.id)
    }

    fn of(core: &Core, id: i64, state: &str) -> u32 {
        let c = block_on(core.campaign(id)).unwrap().campaign;
        c.counts.iter().find(|n| n.state == state).map_or(0, |n| n.count)
    }

    /// The queue last sent this long ago: the next is not held by the pace.
    fn let_a_minute_pass(core: &Core) {
        core.db()
            .unwrap()
            .write_blocking(|tx| {
                tx.execute(
                    "UPDATE campaign_followup_people SET outcome_at = outcome_at - 61000 WHERE outcome = 'sent'",
                    [],
                )?;
                Ok(())
            })
            .unwrap();
    }

    fn settings(cap: u32) -> CampaignQueueSettings {
        CampaignQueueSettings { cap, window: false }
    }

    #[test]
    fn the_queue_sends_one_a_minute_under_the_cap_and_resumes_by_itself() {
        let (core, id) = queued("cap");
        // What the account has sent in the last day, the user's own mail included.
        let used = block_on(core.campaign_queue_status(settings(500))).unwrap().used;
        // The user's own mail counts: something they sent an hour ago is one more.
        let hour_ago = mail_sync::now_millis() - 3_600_000;
        core.db()
            .unwrap()
            .write_blocking(move |tx| {
                let n = tx.execute(
                    "UPDATE messages SET internal_date = ?1 WHERE gmail_id = (
                         SELECT gmail_id FROM messages WHERE is_sent_by_me = 1 AND is_draft = 0
                            AND internal_date < ?1 - 172800000 LIMIT 1)",
                    [hour_ago],
                )?;
                assert_eq!(n, 1);
                Ok(())
            })
            .unwrap();
        assert_eq!(block_on(core.campaign_queue_status(settings(500))).unwrap().used, used + 1);
        let used = used + 1;
        let s = block_on(core.campaign_queue_status(settings(used + 2))).unwrap();
        assert_eq!((s.waiting, s.state.as_str(), s.cap), (5, "sending", used + 2));

        // One message a turn, and the next not before a minute has passed.
        let t = block_on(core.campaign_queue_tick(settings(used + 2))).unwrap();
        assert_eq!((t.sent, t.waiting), (1, 4));
        let again = block_on(core.campaign_queue_tick(settings(used + 2))).unwrap();
        assert_eq!((again.sent, again.waiting), (0, 4), "evenly spaced");
        assert!(again.next_at.is_some());
        let_a_minute_pass(&core);
        assert_eq!(block_on(core.campaign_queue_tick(settings(used + 2))).unwrap().sent, 1);

        // The cap is reached, the user's other mail counted with the
        // campaign's: the rest are delayed, not failed, and say until when.
        let_a_minute_pass(&core);
        let held = block_on(core.campaign_queue_tick(settings(used + 2))).unwrap();
        assert_eq!((held.sent, held.waiting), (0, 3));
        let s = block_on(core.campaign_queue_status(settings(used + 2))).unwrap();
        assert_eq!((s.state.as_str(), s.used), ("cap", used + 2));
        assert!(s.until.unwrap() > mail_sync::now_millis());
        assert_eq!((of(&core, id, "delayed"), of(&core, id, "queued")), (3, 0));

        // It holds across a quit: the count is of what was sent, not of a
        // number kept in memory.
        drop(core);
        let core = open("cap");
        let after = block_on(core.campaign_queue_tick(settings(used + 2))).unwrap();
        assert_eq!((after.sent, after.waiting), (0, 3), "still held after a quit");
        assert_eq!(of(&core, id, "delayed"), 3);

        // Room again (a higher cap here; a day passing does the same):
        // the delayed sends resume by themselves, one a turn.
        let resumed = block_on(core.campaign_queue_tick(settings(used + 50))).unwrap();
        assert_eq!((resumed.sent, resumed.waiting), (1, 2));
        assert_eq!((of(&core, id, "delayed"), of(&core, id, "queued")), (0, 2));
    }

    #[test]
    fn stopping_takes_back_what_has_not_gone_and_only_that() {
        let (core, id) = queued("stop");
        assert_eq!(block_on(core.campaign_queue_tick(settings(500))).unwrap().sent, 1);
        assert_eq!(block_on(core.campaign_queue_stop(id)).unwrap(), 4);
        let page = block_on(core.campaign(id)).unwrap();
        let p = page.follow_up.unwrap();
        assert_eq!((p.sent, p.waiting), (1, 0), "what went stays sent");
        assert_eq!((of(&core, id, "queued"), of(&core, id, "no_answer")), (0, 5));
        let_a_minute_pass(&core);
        let t = block_on(core.campaign_queue_tick(settings(500))).unwrap();
        assert_eq!((t.sent, t.waiting, t.next_at), (0, 0, None), "nothing more goes");
        // Those stopped can be followed up again, after a fresh review.
        assert_eq!(page.follow_up_due.map(|d| (d.step, d.people)), Some((1, 4)));
        assert_eq!(block_on(core.campaign_queue_stop(id)).unwrap(), 0);
    }

    #[test]
    fn outside_the_window_everything_waits_and_an_ended_campaign_sends_nothing() {
        let (core, id) = queued("window");
        let s = block_on(core.campaign_queue_status(CampaignQueueSettings { cap: 500, window: true })).unwrap();
        // Whenever this runs: in the window it is sending, outside it says when it opens.
        match s.state.as_str() {
            "sending" => assert_eq!(of(&core, id, "queued"), 5),
            "window" => {
                assert!(s.until.unwrap() > mail_sync::now_millis());
                assert_eq!(of(&core, id, "delayed"), 5);
            }
            other => panic!("{other}"),
        }
        block_on(core.campaign_set_running(id, false)).unwrap();
        let t = block_on(core.campaign_queue_tick(settings(500))).unwrap();
        assert_eq!((t.sent, t.waiting), (0, 0), "an ended campaign's queue does not run");
    }
}
