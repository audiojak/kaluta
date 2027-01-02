//! A campaign's follow-ups (ADR 0027 lines 1, 2, 4 and 5; spec §14.17,
//! step C6): to the people with no answer yet, reviewed before anyone is
//! queued, and each send checked just before it goes.
//!
//! Queued follow-ups are sent one at a time by [`Core::campaign_send_next`],
//! which only the account's paced queue calls (`campaign_queue`, ADR 0027
//! line 3); nothing here sends by itself.

use mail_domain::Millis;
use mail_store::campaign_followups as store;

use crate::ffi::AddressInfo;
use crate::{Core, CoreError, CoreEvent, ErrorKind, runtime};

/// Mail checked longer ago than this cannot say that someone has not
/// answered: the check before a send cannot be made (ADR 0027 line 2).
const FRESH_MS: Millis = 10 * 60 * 1000;

/// A follow-up a campaign could start now.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignFollowUpDue {
    /// 1 or 2.
    pub step: u32,
    pub people: u32,
    /// Days of silence it waited for.
    pub days: u32,
}

/// How a campaign's latest queued follow-up stands.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignFollowUpProgress {
    pub step: u32,
    /// Still to go.
    pub waiting: u32,
    pub sent: u32,
    /// Left out because they answered, bounced or are away.
    pub answered: u32,
    /// Left out because they asked not to be written to.
    pub stopped: u32,
    /// Not sent because the check before sending could not be made.
    pub unchecked: u32,
}

/// One person a follow-up would go to.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignFollowUpPerson {
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    /// Their part: the name the text greets them by (empty: unknown, and
    /// left out of the text) and a line of their own.
    pub name_part: String,
    pub line: String,
    /// Their whole draft was edited by hand, in place of the shared text.
    pub own_text: bool,
    /// The whole text as it would go to them.
    pub text: String,
    pub subject: String,
    pub read: bool,
    pub left_out: bool,
    /// What became of it, once tried: `sent`, or why not.
    pub outcome: Option<String>,
}

/// A follow-up under review, or queued.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignFollowUp {
    pub id: i64,
    pub campaign_id: i64,
    /// 0: the campaign's first message (a new conversation with each
    /// person); 1 or 2: a follow-up.
    pub step: u32,
    /// The first message's subject; empty for a follow-up.
    pub subject: String,
    /// The shared text; `{name}` stands for each person's name.
    pub text: String,
    pub approved: bool,
    pub parts_shown: bool,
    pub queued: bool,
    /// Whole drafts that must be read before it may be queued, and how
    /// many have been.
    pub must_read: u32,
    pub read: u32,
    /// What the review still lacks, in words; `None` when it is complete.
    pub missing: Option<String>,
    pub people: Vec<CampaignFollowUpPerson>,
}

/// What queueing a follow-up did.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignFollowUpQueued {
    pub queued: u32,
    /// Left out because they answered while it was being reviewed.
    pub answered: u32,
}

/// What one try to send a queued follow-up did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CampaignSend {
    /// Nobody is queued.
    Nothing,
    /// It went (to the outbox, with no Undo Send hold).
    Sent { email: String },
    /// Not sent, and why: `answered`, `bounced`, `away`, `stopped`, `written`.
    Skipped { email: String, why: String },
    /// The check could not be made, so nothing was sent. `again`: the
    /// person is still queued (mail has not been checked lately); else
    /// they are out of this follow-up and the page says so.
    Unchecked { email: String, why: String, again: bool },
}

pub(crate) fn due(d: store::Due) -> CampaignFollowUpDue {
    CampaignFollowUpDue { step: d.step as u32, people: d.people, days: d.days as u32 }
}

pub(crate) fn progress(p: store::Progress) -> CampaignFollowUpProgress {
    CampaignFollowUpProgress {
        step: p.step as u32,
        waiting: p.waiting,
        sent: p.sent,
        answered: p.answered,
        stopped: p.stopped,
        unchecked: p.unchecked,
    }
}

pub(crate) fn follow_up(f: store::FollowUp) -> CampaignFollowUp {
    let missing = if f.queued_at.is_some() { None } else { store::review_missing(&f) };
    let going = f.people.iter().filter(|p| !p.left_out).count() as u32;
    CampaignFollowUp {
        id: f.id,
        campaign_id: f.campaign_id,
        step: f.step as u32,
        subject: f.subject.clone(),
        approved: f.approved_at.is_some(),
        parts_shown: f.parts_shown_at.is_some(),
        queued: f.queued_at.is_some(),
        must_read: going.min(store::MIN_READ),
        read: f.people.iter().filter(|p| !p.left_out && p.read_at.is_some()).count() as u32,
        missing,
        people: f
            .people
            .iter()
            .map(|p| CampaignFollowUpPerson {
                email: p.email.clone(),
                name: p.name.clone(),
                name_part: p.name_part.clone(),
                line: p.line.clone(),
                own_text: p.body.is_some(),
                text: store::render(p.body.as_deref().unwrap_or(&f.body), &p.name_part, &p.line),
                subject: p.subject.clone(),
                read: p.read_at.is_some(),
                left_out: p.left_out,
                outcome: p.outcome.clone(),
            })
            .collect(),
        text: f.body,
    }
}

fn gone(id: i64) -> CoreError {
    CoreError::new(ErrorKind::NotFound, format!("no follow-up {id}"))
}

impl Core {
    /// Change a follow-up under review and read it back.
    async fn follow_up_edit(
        &self,
        id: i64,
        edit: impl FnOnce(&mail_store::Transaction, Millis) -> mail_store::StoreResult<()> + Send + 'static,
    ) -> Result<CampaignFollowUp, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let found = runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    edit(tx, now)?;
                    store::get(tx, id)
                })
                .await?)
        })
        .await?;
        found.map(follow_up).ok_or_else(|| gone(id))
    }

    /// Whether mail has been checked lately enough to say that someone has
    /// not answered. An account with no mail service behind it (the demo)
    /// has nothing newer than its store.
    pub(crate) async fn mail_is_fresh(&self, now: Millis) -> bool {
        let Some(service) = self.sync_service() else { return true };
        let checked = runtime::run(async move { service.engine().last_checked().await.map_err(CoreError::from) }).await;
        matches!(checked, Ok(Some(at)) if now - at <= FRESH_MS)
    }

    /// Send the next queued follow-up of a campaign, after the check that
    /// must come immediately before each send (ADR 0027 line 2): this
    /// campaign has not already written this step to the person, they have
    /// not asked to be left alone, and they have not answered by any
    /// route. A check that cannot be made is a send not made. The reply
    /// goes on the campaign's own message to them, with no Undo Send hold.
    ///
    /// The account's paced queue calls this (ADR 0027 line 3); nothing
    /// else does.
    pub async fn campaign_send_next(&self, campaign_id: i64) -> Result<CampaignSend, CoreError> {
        self.refuse_if_archive()?;
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let reader = db.clone();
        let Some((id, email)) =
            runtime::run(async move { Ok(reader.read(move |c| store::next(c, campaign_id)).await?) }).await?
        else {
            return Ok(CampaignSend::Nothing);
        };
        if !self.mail_is_fresh(now).await {
            return Ok(CampaignSend::Unchecked { email, why: "mail has not been checked lately".into(), again: true });
        }
        let (writer, who) = (db.clone(), email.clone());
        let check =
            runtime::run(async move { Ok(writer.write(move |tx| store::check(tx, id, &who, now)).await?) }).await?;
        let to = |name: String| vec![AddressInfo { name: (name != email).then_some(name), email: email.clone() }];
        let draft = match check {
            // A reply on the campaign's own message, to this person alone.
            store::Check::Send { message_id, name, body, .. } => {
                let mut draft = self.reply_draft(message_id.0, false).await?;
                draft.to = to(name);
                draft.cc.clear();
                draft.bcc.clear();
                draft.body_html = mail_mime::text_to_html(&body);
                draft
            }
            // The first message: a new conversation with this person alone,
            // the text as it was reviewed and nothing added to it (no
            // tracking, no rewritten links: ADR 0027 line 8).
            store::Check::New { name, subject, body, .. } => crate::compose::DraftInfo {
                id: 0,
                thread_id: None,
                in_reply_to_message_id: None,
                to: to(name),
                cc: vec![],
                bcc: vec![],
                subject,
                body_html: mail_mime::text_to_html(&body),
                quoted_html: String::new(),
                attachments: vec![],
                status: crate::compose::DraftStatus::Editing,
                error: None,
                updated_at: now,
            },
            store::Check::Skip(why) => {
                self.account_events().emit(CoreEvent::CampaignsChanged);
                return Ok(CampaignSend::Skipped { email, why: why.to_owned() });
            }
            store::Check::Unchecked(why) => {
                self.account_events().emit(CoreEvent::CampaignsChanged);
                return Ok(CampaignSend::Unchecked { email, why, again: false });
            }
        };
        let draft_id = self.save_draft(draft).await?;
        // Kept before it is handed over: a try that does not finish is
        // never repeated blind.
        let (writer, who) = (db.clone(), email.clone());
        runtime::run(async move { Ok(writer.write(move |tx| store::claim(tx, id, &who, draft_id)).await?) }).await?;
        let sent = self.send_draft_holding(draft_id, Some(0)).await;
        let (writer, who, ok) = (db.clone(), email.clone(), sent.is_ok());
        runtime::run(async move {
            Ok(writer
                .write(move |tx| if ok { store::sent(tx, id, &who, now) } else { store::failed(tx, id, &who, now) })
                .await?)
        })
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        match sent {
            Ok(_) => Ok(CampaignSend::Sent { email }),
            Err(e) => {
                let _ = self.delete_draft(draft_id).await;
                Err(e)
            }
        }
    }
}

#[uniffi::export]
impl Core {
    /// Start reviewing the follow-up a campaign is due, or go on with the
    /// one under review. Sends nothing and queues nobody.
    pub async fn campaign_follow_up_begin(&self, campaign_id: i64) -> Result<CampaignFollowUp, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let found = runtime::run(async move {
            Ok(db
                .write(move |tx| match store::begin(tx, campaign_id, now)? {
                    Some(id) => store::get(tx, id),
                    None => Ok(None),
                })
                .await?)
        })
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        found.map(follow_up).ok_or_else(|| CoreError::new(ErrorKind::InvalidInput, "no follow-up is due yet"))
    }

    /// Change the shared text: its approval and the drafts read are taken back.
    pub async fn campaign_follow_up_set_text(&self, id: i64, text: String) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, _| store::set_body(tx, id, &text)).await
    }

    /// Change a first message's subject: its approval and the drafts read
    /// are taken back.
    pub async fn campaign_follow_up_set_subject(
        &self,
        id: i64,
        subject: String,
    ) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, _| store::set_subject(tx, id, &subject)).await
    }

    /// Approve the shared text as it stands.
    pub async fn campaign_follow_up_approve(&self, id: i64) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, now| store::approve(tx, id, now)).await
    }

    /// Change a person's part: the name they are greeted by, their own
    /// line, or whether they are left out of this follow-up.
    pub async fn campaign_follow_up_set_part(
        &self,
        id: i64,
        email: String,
        name_part: Option<String>,
        line: Option<String>,
        left_out: Option<bool>,
    ) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, _| {
            store::set_person(tx, id, &email, name_part.as_deref(), line.as_deref(), None, left_out)
        })
        .await
    }

    /// A person's whole draft as the user edited it; `None` goes back to
    /// the shared text with their part.
    pub async fn campaign_follow_up_set_draft(
        &self,
        id: i64,
        email: String,
        text: Option<String>,
    ) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, _| store::set_person(tx, id, &email, None, None, Some(text.as_deref()), None))
            .await
    }

    /// The user read this person's whole draft.
    pub async fn campaign_follow_up_read(&self, id: i64, email: String) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, now| store::mark_read(tx, id, &email, now)).await
    }

    /// Every per-person part has been put in front of the user.
    pub async fn campaign_follow_up_parts_shown(&self, id: i64) -> Result<CampaignFollowUp, CoreError> {
        self.follow_up_edit(id, move |tx, now| store::parts_shown(tx, id, now)).await
    }

    /// Queue a reviewed follow-up. Refused, with what is missing, until
    /// the text is approved, five whole drafts are read (or all, when
    /// fewer go) and every part has been shown (ADR 0027 line 4). Anyone
    /// who answered meanwhile is left out and counted. Sends nothing: the
    /// account's queue does.
    pub async fn campaign_follow_up_queue(&self, id: i64) -> Result<CampaignFollowUpQueued, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let (done, first) = runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    let Some(f) = store::get(tx, id)? else { return Ok(Err(gone(id))) };
                    let first = (f.step == 0).then_some(f.campaign_id);
                    if f.queued_at.is_some() {
                        return Ok(Err(CoreError::new(ErrorKind::InvalidInput, "this follow-up is already queued")));
                    }
                    if let Some(missing) = store::review_missing(&f) {
                        return Ok(Err(CoreError::new(ErrorKind::InvalidInput, missing)));
                    }
                    Ok(Ok((store::queue(tx, id, now)?, first)))
                })
                .await?)
        })
        .await??;
        // A campaign started here gets its label when its first message is
        // queued; each conversation carries it once the mail service knows
        // the conversation (ADR 0027 line 1).
        if let Some(campaign_id) = first {
            self.campaign_make_label(campaign_id).await;
        }
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(CampaignFollowUpQueued { queued: done.0, answered: done.1 })
    }

    /// Drop a follow-up that is still under review. Nobody was queued. A
    /// first message nobody was sent takes its campaign with it.
    pub async fn campaign_follow_up_discard(&self, id: i64) -> Result<(), CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move { Ok(db.write(move |tx| store::discard(tx, id, now)).await?) }).await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(())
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

    fn core(name: &str) -> Arc<Core> {
        let dir = std::env::temp_dir().join(format!("kaluta-core-followups-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let core = Core::new(
            CoreConfig { data_dir: dir.to_string_lossy().into_owned(), log_dir: None },
            Arc::new(crate::secrets::MemorySecrets::default()),
            Arc::new(Quiet),
        )
        .unwrap();
        block_on(core.clone().open_account("demo".into())).unwrap();
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        core
    }

    fn state(core: &Core, id: i64, email: &str) -> String {
        block_on(core.campaign(id)).unwrap().people.into_iter().find(|p| p.email == email).unwrap().state
    }

    /// Messages in Sent.
    fn sent(core: &Core) -> usize {
        block_on(core.list_threads("SENT".into(), None, 500))
            .unwrap()
            .rows
            .iter()
            .map(|t| t.message_count as usize)
            .sum()
    }

    #[test]
    fn a_follow_up_is_reviewed_then_queued_and_each_send_is_checked() {
        let core = core("review");
        let c = block_on(core.campaigns()).unwrap().remove(0);
        // The demo's ask went six days ago: five people are still silent.
        let page = block_on(core.campaign(c.id)).unwrap();
        assert_eq!(page.follow_up_due, Some(CampaignFollowUpDue { step: 1, people: 5, days: 5 }));
        assert!(!page.follow_up_open && page.follow_up.is_none());

        let f = block_on(core.campaign_follow_up_begin(c.id)).unwrap();
        assert_eq!((f.step, f.people.len(), f.must_read, f.read), (1, 5, 5, 0));
        assert!(
            f.people
                .iter()
                .all(|p| !p.name_part.is_empty() && p.text.contains(&p.name_part) && !p.text.contains("{name}"))
        );
        assert!(
            f.people.iter().all(|p| p.subject.contains("design partner")),
            "each goes on the campaign's own message"
        );
        let page = block_on(core.campaign(c.id)).unwrap();
        assert!(page.follow_up_open && page.follow_up_due.is_none());

        // Not before its review is complete, and the refusal says what is missing.
        let before = sent(&core);
        let refused = || block_on(core.campaign_follow_up_queue(f.id)).unwrap_err().to_string();
        assert!(refused().contains("Approve the text first"), "{}", refused());
        assert_eq!(block_on(core.campaign_send_next(c.id)).unwrap(), CampaignSend::Nothing, "nobody is queued");
        let text = "Hello {name},\n\nA short nudge on my note below about the spring release. Is it a yes or a no?";
        let f2 = block_on(core.campaign_follow_up_set_text(f.id, text.into())).unwrap();
        assert!(f2.people.iter().all(|p| p.text.contains("A short nudge")));
        block_on(core.campaign_follow_up_approve(f.id)).unwrap();
        for (i, p) in f.people.iter().enumerate() {
            assert!(refused().contains(&format!("Read {} more", 5 - i)), "{}", refused());
            block_on(core.campaign_follow_up_read(f.id, p.email.clone())).unwrap();
        }
        // A line of their own for one person: their draft is unread again.
        let first = f.people[0].email.clone();
        let with_line = block_on(core.campaign_follow_up_set_part(
            f.id,
            first.clone(),
            None,
            Some("It was good to meet your team in March.".into()),
            None,
        ))
        .unwrap();
        assert!(with_line.people[0].text.contains("good to meet your team") && !with_line.people[0].read);
        assert!(refused().contains("Read 1 more"), "{}", refused());
        block_on(core.campaign_follow_up_read(f.id, first.clone())).unwrap();
        assert!(refused().contains("Look over each person"), "{}", refused());
        let ready = block_on(core.campaign_follow_up_parts_shown(f.id)).unwrap();
        assert_eq!(ready.missing, None);

        // One of them answers by another route (a new conversation under
        // the same subject) while it waits; another is given a state.
        let second = f.people[1].email.clone();
        let third = f.people[2].email.clone();
        let queued = block_on(core.campaign_follow_up_queue(f.id)).unwrap();
        assert_eq!((queued.queued, queued.answered), (5, 0));
        assert_eq!(sent(&core), before, "queueing sends nothing");
        assert_eq!(state(&core, c.id, &first), "queued");
        let db = core.db().unwrap();
        let (who, now) = (second.clone(), mail_sync::now_millis());
        db.write_blocking(move |tx| {
            let mut writer = mail_store::MailWriter::new(tx);
            writer.upsert_message(&mail_store::IncomingMessage {
                id: mail_domain::MessageId("other-route-1".into()),
                thread_id: mail_domain::ThreadId("other-route".into()),
                from: Some(mail_domain::EmailAddress::new(None, &who)),
                to: vec![mail_domain::EmailAddress::new(None, mail_store::demo::ME)],
                subject: "Would your team be a design partner this spring?".into(),
                snippet: "Yes, sorry for the wait.".into(),
                internal_date: now - 1_000,
                label_ids: vec![mail_domain::LabelId("INBOX".into())],
                ..Default::default()
            })?;
            Ok(())
        })
        .unwrap();
        block_on(core.campaign_set_state(c.id, third.clone(), Some("declined".into()))).unwrap();

        // The queue's turn: each send is checked just before it goes.
        let mut went = Vec::new();
        let mut skipped = Vec::new();
        loop {
            match block_on(core.campaign_send_next(c.id)).unwrap() {
                CampaignSend::Nothing => break,
                CampaignSend::Sent { email } => went.push(email),
                CampaignSend::Skipped { email, why } => skipped.push((email, why)),
                other => panic!("{other:?}"),
            }
        }
        assert_eq!(went.len(), 3, "{went:?}");
        skipped.sort();
        let mut expect = vec![(second.clone(), "answered".to_owned()), (third.clone(), "answered".to_owned())];
        expect.sort();
        assert_eq!(skipped, expect);
        assert_eq!(sent(&core), before + 3, "three replies went, each on its own conversation");
        assert_eq!(state(&core, c.id, &second), "to_answer");
        assert_eq!(state(&core, c.id, &third), "declined");
        assert_eq!(state(&core, c.id, &first), "no_answer", "written to again, and silent from now");
        let page = block_on(core.campaign(c.id)).unwrap();
        let p = page.follow_up.expect("how it went");
        assert_eq!((p.step, p.waiting, p.sent, p.answered, p.unchecked), (1, 0, 3, 2, 0));
        assert_eq!(page.follow_up_due, None, "nobody is due the second one for five days");
        // The same step is never written twice.
        assert_eq!(block_on(core.campaign_send_next(c.id)).unwrap(), CampaignSend::Nothing);
    }

    #[test]
    fn a_check_that_cannot_be_made_sends_nothing() {
        let core = core("unchecked");
        let c = block_on(core.campaigns()).unwrap().remove(0);
        let f = block_on(core.campaign_follow_up_begin(c.id)).unwrap();
        block_on(core.campaign_follow_up_approve(f.id)).unwrap();
        for p in &f.people {
            block_on(core.campaign_follow_up_read(f.id, p.email.clone())).unwrap();
        }
        block_on(core.campaign_follow_up_parts_shown(f.id)).unwrap();
        block_on(core.campaign_follow_up_queue(f.id)).unwrap();
        let before = sent(&core);
        // The campaign's own messages are no longer on this Mac: whether
        // anyone answered cannot be said.
        core.db()
            .unwrap()
            .write_blocking(move |tx| {
                tx.execute(
                    "DELETE FROM messages WHERE gmail_id IN (SELECT message_id FROM campaign_members WHERE campaign_id = ?1)",
                    [c.id],
                )?;
                Ok(())
            })
            .unwrap();
        for _ in 0..5 {
            let tried = block_on(core.campaign_send_next(c.id)).unwrap();
            assert!(matches!(tried, CampaignSend::Unchecked { again: false, .. }), "{tried:?}");
        }
        assert_eq!(block_on(core.campaign_send_next(c.id)).unwrap(), CampaignSend::Nothing);
        assert_eq!(sent(&core), before, "nothing was sent");
        let p = block_on(core.campaign(c.id)).unwrap().follow_up.unwrap();
        assert_eq!((p.unchecked, p.sent, p.waiting), (5, 0, 0));
    }
}
