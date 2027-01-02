//! Campaigns (ADR 0027, spec §14.17): one ask to many people, each person
//! in one state. Step C4: a campaign is adopted from a search of Sent, so
//! it reads what was already sent and sends nothing; its conversations
//! get a label the mail service can see; its page lists the people by
//! state.

use mail_domain::{LabelId, Millis, ThreadId};
use mail_store::campaigns as store;
use mail_sync::LocalChange;

use crate::{Core, CoreError, CoreEvent, ErrorKind, runtime};

/// Conversations read from a search when adopting: more is not a
/// campaign from one mailbox (the mail service's own limit for a day).
const MAX_ADOPTED: usize = 2_000;
/// Conversations asked of the search at a time.
const PAGE: u32 = 500;
/// The campaign labels' parent, as the mail service shows them.
const LABEL_PARENT: &str = "Campaign";

/// How many of a campaign's people are in a state.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignCount {
    pub state: String,
    pub count: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Campaign {
    pub id: i64,
    pub name: String,
    /// What it is for, in the user's words, and the count it is met at.
    pub aim: String,
    pub aim_count: Option<u32>,
    /// `new` (a conversation with each person) or `reply` (on each
    /// person's own earlier message).
    pub kind: String,
    /// The label its conversations carry, once made.
    pub label_id: Option<String>,
    pub running: bool,
    pub created_at: Millis,
    /// Everyone in it, and how many in each state, in the page's order.
    pub people: u32,
    pub counts: Vec<CampaignCount>,
    /// Replies owed an answer: the round's next set from this campaign.
    pub to_answer: u32,
    /// People it has written to, whatever followed: the base of "answered".
    pub sent_to: u32,
    /// People a follow-up could be started to now; 0 while one is under
    /// review or none is due.
    pub follow_up_due: u32,
}

/// The reply on screen in the round: whose it is and where they stand.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignReply {
    pub campaign_id: i64,
    pub campaign: String,
    pub aim: String,
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    pub state: String,
    /// The user gave the state; else it follows the mail.
    pub by_user: bool,
    /// What Kaluta read the reply as, when it has and the user has given
    /// no state: `agreed`, `question`, `declined` (then also `state`) or
    /// `asked_to_stop` (only said; the user's X confirms it).
    pub proposed: Option<String>,
    /// Why Kaluta read it so, in one line; empty with no reading.
    pub reason: String,
}

/// One person in a campaign.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignPerson {
    pub email: String,
    /// Their name, else their address.
    pub name: String,
    /// The conversation it happened in.
    pub thread_id: Option<String>,
    pub state: String,
    /// The user set the state; else it follows the mail.
    pub by_user: bool,
    pub sent_at: Option<Millis>,
    pub state_at: Millis,
    /// The start of what they last wrote since; empty when nothing.
    pub last_said: String,
    /// Why they were left out.
    pub note: String,
    /// They wrote after the user last wrote to them or dealt with them.
    pub owed: bool,
}

/// A campaign's page: the campaign and its people, by state.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignPage {
    pub campaign: Campaign,
    pub people: Vec<CampaignPerson>,
    /// A follow-up that could be started now, to those still silent.
    pub follow_up_due: Option<crate::campaign_followups::CampaignFollowUpDue>,
    /// A follow-up is under review (begun and not yet queued).
    pub follow_up_open: bool,
    /// The campaign was started here and its first message has people
    /// still to go to: it is under review, or was stopped part-way.
    pub starting: bool,
    /// How the latest queued follow-up stands.
    pub follow_up: Option<crate::campaign_followups::CampaignFollowUpProgress>,
}

/// What adopting a search made.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignAdopted {
    pub campaign: Campaign,
    /// Conversations the search found with nothing sent by the user.
    pub skipped: u32,
}

fn campaign(
    row: store::CampaignRow,
    counts: Vec<(String, u32)>,
    to_answer: u32,
    sent_to: u32,
    follow_up_due: u32,
) -> Campaign {
    Campaign {
        to_answer,
        sent_to,
        follow_up_due,
        id: row.id,
        name: row.name,
        aim: row.aim,
        aim_count: row.aim_count.and_then(|n| u32::try_from(n).ok()),
        kind: row.kind,
        label_id: row.label_id,
        running: row.status == "running",
        created_at: row.created_at,
        people: counts.iter().map(|(_, n)| n).sum(),
        counts: counts.into_iter().map(|(state, count)| CampaignCount { state, count }).collect(),
    }
}

/// How many people a follow-up could be started to now.
fn due_people(conn: &mail_store::Connection, row: &store::CampaignRow, now: Millis) -> mail_store::StoreResult<u32> {
    use mail_store::campaign_followups as followups;
    if row.status != "running" || followups::open(conn, row.id)?.is_some() {
        return Ok(0);
    }
    Ok(followups::due(conn, row.id, now)?.map_or(0, |d| d.people))
}

/// Bring every running campaign up to date with the mail.
pub(crate) fn refresh_running(tx: &mail_store::Transaction, now: Millis) -> mail_store::StoreResult<()> {
    for row in store::list(tx)?.iter().filter(|r| r.status == "running") {
        store::refresh(tx, row.id, now)?;
    }
    Ok(())
}

/// Conversations without those the campaigns' round holds: a campaign's
/// replies appear there and not in Triage or Replies (ADR 0027).
pub(crate) fn without_round(
    conn: &mail_store::Connection,
    found: Vec<mail_store::workflows::Candidate>,
) -> mail_store::StoreResult<Vec<mail_store::workflows::Candidate>> {
    let round = store::round(conn)?;
    Ok(found.into_iter().filter(|c| !round.iter().any(|r| r.thread_id == c.thread_id)).collect())
}

/// A round's item was decided (`None`: the decision undone). Answered or
/// done, its people are owed nothing until they write again; put off, they
/// stay owed. Returns whether the set is a round.
pub(crate) fn on_decided(
    tx: &mail_store::Transaction,
    set_id: i64,
    key: &str,
    decision: Option<&str>,
    now: Millis,
) -> mail_store::StoreResult<bool> {
    let Some(set) = mail_store::workflows::get_set(tx, set_id)? else { return Ok(false) };
    if set.kind != crate::workflows::WorkflowKind::Campaign.key() {
        return Ok(false);
    }
    let Some(thread) = key.strip_prefix("thread:") else { return Ok(true) };
    match decision {
        Some("later") | Some("elsewhere") => {}
        Some(_) => {
            store::handle(tx, thread, true, now)?;
        }
        None => {
            store::handle(tx, thread, false, now)?;
        }
    }
    Ok(true)
}

/// An open round's items that are owed nothing any more (answered from
/// the mail list or another mail client): decided `elsewhere`.
pub(crate) fn decide_dealt_elsewhere(
    tx: &mail_store::Transaction,
    set_id: i64,
    now: Millis,
) -> mail_store::StoreResult<usize> {
    let Some(set) = mail_store::workflows::get_set(tx, set_id)? else { return Ok(0) };
    let decided: Vec<String> = mail_store::workflows::decisions(tx, set_id)?.into_iter().map(|d| d.item).collect();
    let round = store::round(tx)?;
    let mut n = 0;
    for key in set.items.iter().filter(|k| !decided.contains(k)) {
        let Some(thread) = key.strip_prefix("thread:") else { continue };
        if !round.iter().any(|r| r.thread_id == thread) {
            mail_store::workflows::decide(tx, set_id, key, "elsewhere", now, 0)?;
            n += 1;
        }
    }
    Ok(n)
}

impl Core {
    /// Give a campaign the label its conversations carry, if it has none.
    /// Best effort: the campaign stands whether or not the label lands.
    pub(crate) async fn campaign_make_label(&self, id: i64) {
        let Ok(db) = self.db() else { return };
        let reader = db.clone();
        let row = runtime::run(async move { Ok(reader.read(move |c| store::get(c, id)).await?) }).await;
        let Ok(Some(row)) = row else { return };
        if row.label_id.is_some() {
            return;
        }
        match self.create_label(format!("{LABEL_PARENT}/{}", row.name), None).await {
            Ok(label) => {
                let done =
                    runtime::run(async move { Ok(db.write(move |tx| store::set_label(tx, id, &label.id)).await?) })
                        .await;
                if let Err(e) = done {
                    tracing::warn!(error = %e, "campaign label not kept");
                }
            }
            Err(e) => tracing::warn!(error = %e, "campaign label not made"),
        }
    }

    /// Label the conversations of labelled campaigns that do not carry
    /// the label yet and that the mail service knows: those Kaluta
    /// started, once their sent copy has come back. Best effort.
    pub(crate) async fn campaign_label_pending(&self) {
        let Ok(db) = self.db() else { return };
        let reader = db.clone();
        let Ok(pending) = runtime::run(async move { Ok(reader.read(store::unlabelled).await?) }).await else { return };
        let mut by_campaign: Vec<(i64, LabelId, Vec<ThreadId>)> = Vec::new();
        for (id, label, thread) in pending {
            match by_campaign.iter_mut().find(|(c, _, _)| *c == id) {
                Some((_, _, threads)) => threads.push(thread),
                None => by_campaign.push((id, label, vec![thread])),
            }
        }
        for (id, label, threads) in by_campaign {
            let change = LocalChange::Labels { thread_ids: threads.clone(), add: vec![label], remove: vec![] };
            if let Err(e) = self.mutate_unrecorded(change).await {
                tracing::warn!(error = %e, "campaign label not added");
                continue;
            }
            let db = db.clone();
            let _ = runtime::run(async move { Ok(db.write(move |tx| store::labelled(tx, id, &threads)).await?) }).await;
        }
    }
}

fn not_found(id: i64) -> CoreError {
    CoreError::new(ErrorKind::NotFound, format!("no campaign {id}"))
}

#[uniffi::export]
impl Core {
    /// The account's campaigns, running first. Each running one is first
    /// brought up to date with the mail.
    pub async fn campaigns(&self) -> Result<Vec<Campaign>, CoreError> {
        self.campaign_label_pending().await;
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    let rows = store::list(tx)?;
                    for row in rows.iter().filter(|r| r.status == "running") {
                        store::refresh(tx, row.id, now)?;
                    }
                    rows.into_iter()
                        .map(|row| {
                            let (counts, owed) = (store::counts(tx, row.id)?, store::owed(tx, row.id)?);
                            let sent = store::sent_to(tx, row.id)?;
                            let due = due_people(tx, &row, now)?;
                            Ok(campaign(row, counts, owed, sent, due))
                        })
                        .collect()
                })
                .await?)
        })
        .await
    }

    /// One campaign's page, brought up to date with the mail.
    pub async fn campaign(&self, id: i64) -> Result<CampaignPage, CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move {
            let page = db
                .write(move |tx| {
                    let Some(row) = store::get(tx, id)? else { return Ok(None) };
                    if row.status == "running" {
                        store::refresh(tx, id, now)?;
                    }
                    let people = store::members(tx, id)?
                        .into_iter()
                        .map(|m| CampaignPerson {
                            email: m.email,
                            name: m.name,
                            thread_id: m.thread_id,
                            state: m.state,
                            by_user: m.by_user,
                            sent_at: m.sent_at,
                            state_at: m.state_at,
                            last_said: m.last_said,
                            note: m.note,
                            owed: m.owed,
                        })
                        .collect();
                    let (counts, owed) = (store::counts(tx, id)?, store::owed(tx, id)?);
                    use mail_store::campaign_followups as followups;
                    let running = row.status == "running";
                    let open = followups::open(tx, id)?.is_some();
                    let due = if running && !open { followups::due(tx, id, now)? } else { None };
                    let due_people = due.as_ref().map_or(0, |d| d.people);
                    Ok(Some(CampaignPage {
                        campaign: campaign(row, counts, owed, store::sent_to(tx, id)?, due_people),
                        people,
                        follow_up_due: due.map(crate::campaign_followups::due),
                        follow_up_open: running && open,
                        starting: running && followups::first_open(tx, id)?,
                        follow_up: followups::progress(tx, id)?.map(crate::campaign_followups::progress),
                    }))
                })
                .await?;
            page.ok_or_else(|| not_found(id))
        })
        .await
    }

    /// *Make a campaign from these*: the conversations a search finds
    /// become a campaign, each person the user's message asked in the
    /// state what followed gives them. Sends nothing. The conversations
    /// are then labelled `Campaign/<name>`, so the mail service can see
    /// what belongs to it.
    pub async fn campaign_adopt(&self, name: String, query: String) -> Result<CampaignAdopted, CoreError> {
        let name = name.trim().to_owned();
        if name.is_empty() {
            return Err(CoreError::new(ErrorKind::InvalidInput, "a campaign needs a name"));
        }
        let expr =
            mail_store::search::parse(&query).map_err(|e| CoreError::new(ErrorKind::InvalidInput, e.to_string()))?;
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let (campaign_name, reader) = (name.clone(), db.clone());
        let made = runtime::run(async move {
            let mut threads: Vec<String> = Vec::new();
            let mut cursor: Option<String> = None;
            loop {
                let (expr, after) = (expr.clone(), cursor.clone());
                let page =
                    reader.read(move |c| mail_store::search::search(c, &expr, now, after.as_deref(), PAGE)).await?;
                threads.extend(page.rows.into_iter().map(|r| r.id.0));
                cursor = page.next_cursor;
                if cursor.is_none() || threads.len() >= MAX_ADOPTED {
                    break;
                }
            }
            threads.truncate(MAX_ADOPTED);
            Ok(reader.write(move |tx| store::adopt(tx, &campaign_name, &threads, now)).await?)
        })
        .await?;
        if made.people == 0 {
            // Nothing sent to anyone: not a campaign. Take the empty row back.
            let (db, id) = (self.db()?, made.id);
            runtime::run(async move { Ok(db.write(move |tx| store::delete(tx, id)).await?) }).await?;
            return Err(CoreError::new(
                ErrorKind::InvalidInput,
                "none of these conversations has a message you sent to someone",
            ));
        }

        // Best effort: the campaign stands whether or not the label lands.
        match self.create_label(format!("{LABEL_PARENT}/{name}"), None).await {
            Ok(label) => {
                let (db, id, label_id) = (self.db()?, made.id, label.id.clone());
                runtime::run(async move { Ok(db.write(move |tx| store::set_label(tx, id, &label_id)).await?) }).await?;
                let change = LocalChange::Labels {
                    thread_ids: made.thread_ids.iter().cloned().map(ThreadId).collect(),
                    add: vec![LabelId(label.id)],
                    remove: vec![],
                };
                match self.mutate_unrecorded(change).await {
                    Ok(_) => {
                        let (db, id) = (self.db()?, made.id);
                        let threads: Vec<ThreadId> = made.thread_ids.iter().cloned().map(ThreadId).collect();
                        runtime::run(async move { Ok(db.write(move |tx| store::labelled(tx, id, &threads)).await?) })
                            .await?;
                    }
                    Err(e) => tracing::warn!(error = %e, "campaign label not added"),
                }
            }
            Err(e) => tracing::warn!(error = %e, "campaign label not made"),
        }

        self.account_events().emit(CoreEvent::CampaignsChanged);
        let (db, id) = (self.db()?, made.id);
        let campaign = runtime::run(async move {
            let found = db
                .read(move |c| {
                    let Some(row) = store::get(c, id)? else { return Ok(None) };
                    let (counts, owed) = (store::counts(c, id)?, store::owed(c, id)?);
                    let due = due_people(c, &row, now)?;
                    Ok(Some(campaign(row, counts, owed, store::sent_to(c, id)?, due)))
                })
                .await?;
            found.ok_or_else(|| not_found(id))
        })
        .await?;
        Ok(CampaignAdopted { campaign, skipped: made.skipped })
    }

    /// The campaign reply a conversation is, for the round's screen: whose
    /// it is and the state they are in. `None` when it is in no campaign.
    pub async fn campaign_reply(&self, thread_id: String) -> Result<Option<CampaignReply>, CoreError> {
        let db = self.db()?;
        runtime::run(async move {
            Ok(db
                .read(move |c| {
                    Ok(store::on_thread(c, &thread_id)?.map(|r| CampaignReply {
                        campaign_id: r.campaign_id,
                        campaign: r.campaign,
                        aim: r.aim,
                        email: r.email,
                        name: r.name,
                        state: r.state,
                        by_user: r.by_user,
                        proposed: r.proposed,
                        reason: r.proposed_reason,
                    }))
                })
                .await?)
        })
        .await
    }

    /// Give a person a state (`agreed`, `question`, `declined`,
    /// `asked_to_stop`, `left_out`), or with `None` hand it back to follow
    /// the mail. *Asked to stop* is kept for the account.
    pub async fn campaign_set_state(&self, id: i64, email: String, state: Option<String>) -> Result<(), CoreError> {
        if let Some(state) = &state
            && !store::USER_STATES.contains(&state.as_str())
        {
            return Err(CoreError::new(ErrorKind::InvalidInput, format!("{state} is not a state to set")));
        }
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let found = runtime::run(async move {
            Ok(db.write(move |tx| store::set_state(tx, id, &email, state.as_deref(), now)).await?)
        })
        .await?;
        if !found {
            return Err(CoreError::new(ErrorKind::NotFound, "that person is not in the campaign"));
        }
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(())
    }

    /// Say what a campaign is for, and the count it is met at.
    pub async fn campaign_set_aim(&self, id: i64, aim: String, count: Option<u32>) -> Result<(), CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(
            async move { Ok(db.write(move |tx| store::set_aim(tx, id, &aim, count.map(i64::from), now)).await?) },
        )
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(())
    }

    /// End a campaign, or set it running again. Its people keep their states.
    pub async fn campaign_set_running(&self, id: i64, running: bool) -> Result<(), CoreError> {
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move { Ok(db.write(move |tx| store::set_running(tx, id, running, now)).await?) }).await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(())
    }

    /// Call a campaign something else. The label on its conversations
    /// keeps the name it was made with.
    pub async fn campaign_rename(&self, id: i64, name: String) -> Result<(), CoreError> {
        let name = name.trim().to_owned();
        if name.is_empty() {
            return Err(CoreError::new(ErrorKind::InvalidInput, "a campaign needs a name"));
        }
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let found =
            runtime::run(async move { Ok(db.write(move |tx| store::rename(tx, id, &name, now)).await?) }).await?;
        if !found {
            return Err(CoreError::new(ErrorKind::NotFound, "no such campaign"));
        }
        self.account_events().emit(CoreEvent::CampaignsChanged);
        Ok(())
    }

    /// Remove a campaign from Kaluta: its people, their states and its
    /// follow-ups go, and with them anything queued and not yet sent. The
    /// mail stays, and so does its label. *Asked to stop* is the
    /// account's and stays too (ADR 0027 line 7). This cannot be undone.
    pub async fn campaign_remove(&self, id: i64) -> Result<(), CoreError> {
        let db = self.db()?;
        runtime::run(async move { Ok(db.write(move |tx| store::delete(tx, id)).await?) }).await?;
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
        let dir = std::env::temp_dir().join(format!("kaluta-core-campaigns-{name}-{}", std::process::id()));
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

    fn of(c: &Campaign, state: &str) -> u32 {
        c.counts.iter().find(|n| n.state == state).map_or(0, |n| n.count)
    }

    #[test]
    fn a_campaign_is_renamed_ended_and_removed_and_asked_to_stop_outlives_it() {
        let core = core("rename-end-remove");
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let id = block_on(core.campaigns()).unwrap()[0].id;
        let named = |core: &Arc<Core>| block_on(core.campaigns()).unwrap().into_iter().find(|c| c.id == id);

        block_on(core.campaign_rename(id, "  Design partners, spring  ".into())).unwrap();
        assert_eq!(named(&core).unwrap().name, "Design partners, spring");
        assert!(block_on(core.campaign_rename(id, "  ".into())).is_err(), "a campaign needs a name");
        assert!(block_on(core.campaign_rename(id + 99, "Other".into())).is_err());

        // Ended: its people keep their states, and it can be set running again.
        let before = block_on(core.campaign(id)).unwrap().people.len();
        block_on(core.campaign_set_running(id, false)).unwrap();
        let ended = block_on(core.campaign(id)).unwrap();
        assert!(!ended.campaign.running);
        assert_eq!(ended.people.len(), before);
        block_on(core.campaign_set_running(id, true)).unwrap();
        assert!(named(&core).unwrap().running);

        // Removed: the campaign and its people go; the mail, and the word
        // of someone who asked to stop, stay.
        let person = ended.people.iter().find(|p| p.thread_id.is_some()).unwrap().clone();
        block_on(core.campaign_set_state(id, person.email.clone(), Some("asked_to_stop".into()))).unwrap();
        block_on(core.campaign_remove(id)).unwrap();
        assert!(named(&core).is_none());
        assert!(block_on(core.campaign(id)).is_err());
        let (db, email, thread) = (core.db().unwrap(), person.email.clone(), person.thread_id.clone().unwrap());
        let (stopped, mail) = block_on(crate::runtime::run(async move {
            Ok::<_, CoreError>(
                db.read(move |c| {
                    Ok((
                        store::asked_to_stop(c, &email)?,
                        mail_store::read::get_thread(c, &mail_domain::ThreadId::new(thread))?.is_some(),
                    ))
                })
                .await?,
            )
        }))
        .unwrap();
        assert!(stopped, "asked to stop is the account's");
        assert!(mail, "the mail stays");
    }

    #[test]
    fn the_demo_has_a_campaign_and_its_page_is_not_empty() {
        let core = core("demo");
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let all = block_on(core.campaigns()).unwrap();
        // The second is begun and not yet sent (`campaign_start`).
        assert_eq!(all.iter().map(|c| c.name.as_str()).collect::<Vec<_>>(), vec!["Design partners", "Spring workshop"]);
        let c = &all[0];
        assert_eq!((c.name.as_str(), c.people, c.aim_count, c.running), ("Design partners", 14, Some(10), true));
        // One of the four replies Kaluta has read as a question owed.
        assert_eq!((of(c, "to_answer"), of(c, "question"), of(c, "no_answer"), of(c, "agreed")), (3, 1, 5, 2));
        assert_eq!(c.to_answer, 4, "all four are still owed an answer");
        // What its card on Today says is due (step C9); none to a campaign not sent.
        assert_eq!((c.follow_up_due, all[1].follow_up_due), (5, 0));
        let page = block_on(core.campaign(c.id)).unwrap();
        assert_eq!(page.people.len(), 14);
        assert_eq!(page.people[0].state, "to_answer", "what there is to do comes first");
        assert!(page.people.iter().all(|p| p.thread_id.is_some() && !p.name.contains('@')));
        assert!(block_on(core.campaign(c.id + 99)).is_err());
    }

    #[test]
    fn a_search_of_sent_is_adopted_labelled_and_sends_nothing() {
        let core = core("adopt");
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let sent = || block_on(core.list_threads("SENT".into(), None, 500)).unwrap().rows.len();
        let before = sent();
        let query = "in:sent subject:\"design partner\"".to_owned();
        let made = block_on(core.campaign_adopt("  Partners again ".into(), query)).unwrap();
        let c = made.campaign;
        assert_eq!((c.name.as_str(), c.people, made.skipped), ("Partners again", 14, 0));
        assert_eq!(c.counts.iter().map(|n| n.count).sum::<u32>(), 14, "each person has one state");
        // The states are worked out from the mail, not copied from the demo's campaign.
        assert_eq!((of(&c, "to_answer"), of(&c, "answered"), of(&c, "agreed")), (4, 3, 0));

        // Its label is on every conversation (by the same change as any
        // labelling, which is what goes to the mail service), and no send.
        let label = c.label_id.clone().expect("label made");
        let labels = block_on(core.list_mailboxes()).unwrap();
        assert!(labels.iter().any(|l| l.id == label && l.name == "Campaign/Partners again"));
        let page = block_on(core.campaign(c.id)).unwrap();
        let labelled = block_on(core.list_threads(label.clone(), None, 500)).unwrap().rows;
        assert_eq!(labelled.len(), 14, "every conversation is labelled");
        assert!(page.people.iter().all(|p| labelled.iter().any(|t| Some(&t.id) == p.thread_id.as_ref())));
        assert_eq!(sent(), before, "nothing was sent");

        // The user's word is kept; a state that is not theirs is refused.
        block_on(core.campaign_set_state(c.id, page.people[0].email.clone(), Some("agreed".into()))).unwrap();
        assert!(block_on(core.campaign_set_state(c.id, page.people[0].email.clone(), Some("bounced".into()))).is_err());
        assert!(block_on(core.campaign_set_state(c.id, "nobody@example.com".into(), Some("agreed".into()))).is_err());
        assert_eq!(of(&block_on(core.campaign(c.id)).unwrap().campaign, "agreed"), 1);

        // Nothing sent to anyone is not a campaign, and leaves none behind.
        assert!(block_on(core.campaign_adopt("Empty".into(), "subject:\"no such subject anywhere\"".into())).is_err());
        assert!(block_on(core.campaign_adopt(" ".into(), "in:sent".into())).is_err());
        assert_eq!(block_on(core.campaigns()).unwrap().len(), 3);

        block_on(core.campaign_set_running(c.id, false)).unwrap();
        let all = block_on(core.campaigns()).unwrap();
        assert_eq!((all[0].name.as_str(), all[2].running), ("Design partners", false), "running first");
    }

    #[test]
    fn the_round_is_a_fixed_set_and_each_answer_moves_its_person() {
        use crate::workflows::WorkflowKind;
        let core = core("round");
        block_on(core.debug_seed_workflow_demo(20)).unwrap();
        let c = block_on(core.campaigns()).unwrap().remove(0);
        assert_eq!(c.to_answer, 4);
        let overview = block_on(core.workflow_overview()).unwrap();
        let card = overview.workflows.iter().find(|w| w.kind == WorkflowKind::Campaign).expect("the round's card");
        assert_eq!((card.count, card.later, card.preview.len()), (4, 5, 4), "four to answer, five still to hear from");
        // Today counts the round in the day's minutes (step C9).
        let jobs: u32 = overview.workflows.iter().map(|w| w.estimate_secs).sum();
        assert!(card.estimate_secs > 0 && overview.estimate_secs == jobs, "the round's minutes are the day's too");

        // A known count, fixed on entry; each item is a person's conversation.
        let set = block_on(core.start_workflow(WorkflowKind::Campaign)).unwrap();
        assert_eq!(set.items.len(), 4);
        let threads: Vec<String> = set.items.iter().map(|i| i.thread_id.clone().unwrap()).collect();
        let who = block_on(core.campaign_reply(threads[0].clone())).unwrap().expect("a campaign's reply");
        assert_eq!((who.campaign.as_str(), who.state.as_str(), who.by_user), ("Design partners", "to_answer", false));
        assert_eq!(block_on(core.campaign_reply("no-such-thread".into())).unwrap(), None);

        // A campaign's replies are the round's, not Triage's or Replies':
        // one of them in the Inbox is in neither.
        let db = core.db().unwrap();
        let thread = threads[0].clone();
        block_on(db.write(move |tx| {
            tx.execute(
                "INSERT OR IGNORE INTO thread_labels (thread_id, label_id)
                 SELECT t.id, l.id FROM threads t, labels l WHERE t.gmail_id = ?1 AND l.gmail_id = 'INBOX'",
                [&thread],
            )?;
            Ok(())
        }))
        .unwrap();
        for kind in [WorkflowKind::Triage, WorkflowKind::Replies] {
            let other = block_on(core.start_workflow(kind)).unwrap();
            assert!(other.items.iter().all(|i| i.thread_id.as_ref() != Some(&threads[0])), "{kind:?}");
        }

        // Done with no answer sent: answered, and owed nothing.
        block_on(core.decide_workflow_item(set.id, set.items[0].key.clone(), "done".into(), 1_000)).unwrap();
        let after = block_on(core.campaigns()).unwrap().remove(0);
        assert_eq!(
            (after.to_answer, of(&after, "to_answer"), of(&after, "answered")),
            (3, of(&c, "to_answer") - 1, of(&c, "answered") + 1)
        );
        // Undone: to answer again.
        assert!(block_on(core.undo_workflow_decision(set.id, set.items[0].key.clone())).unwrap());
        assert_eq!(block_on(core.campaigns()).unwrap()[0].to_answer, 4);

        // The outcome given on the round's screen, then the reply sent.
        block_on(core.campaign_set_state(c.id, who.email.clone(), Some("agreed".into()))).unwrap();
        block_on(core.decide_workflow_item(set.id, set.items[0].key.clone(), "reply".into(), 1_000)).unwrap();
        // Put off: still owed tomorrow.
        block_on(core.decide_workflow_item(set.id, set.items[1].key.clone(), "later".into(), 1_000)).unwrap();
        let after = block_on(core.campaigns()).unwrap().remove(0);
        assert_eq!((after.to_answer, of(&after, "agreed")), (3, of(&c, "agreed") + 1));

        // Resumed: the same set, and the round has an end.
        let again = block_on(core.start_workflow(WorkflowKind::Campaign)).unwrap();
        assert!(again.resumed && again.id == set.id && again.items.len() == 4);
        for item in again.items.iter().filter(|i| i.decision.is_none()) {
            block_on(core.decide_workflow_item(set.id, item.key.clone(), "done".into(), 1_000)).unwrap();
        }
        let score = block_on(core.finish_workflow(set.id)).unwrap();
        assert_eq!((score.kind, score.items, score.decided), (WorkflowKind::Campaign, 4, 4));
        assert_eq!(block_on(core.campaigns()).unwrap()[0].to_answer, 1, "the one put off");
    }
}
