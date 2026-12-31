//! Starting a campaign (ADR 0027 lines 4, 5, 7 and 10; spec §14.17, step
//! C8): the campaign and its aim, then its people, from a list the user
//! brings, from their mail or from their contacts. Kaluta never finds an
//! address. The first message is then reviewed and queued as a follow-up
//! is (`campaign_followups`, step 0), and the account's queue sends it.

use mail_store::campaign_followups as steps;
use mail_store::campaign_start as store;

use crate::campaign_followups::{CampaignFollowUp, follow_up};
use crate::{Core, CoreError, CoreEvent, ErrorKind, runtime};

/// Conversations asked of a search at a time.
const PAGE: u32 = 500;

/// Where people to add come from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum CampaignPeopleSource {
    /// A list the user brings: one person a line, or separated by commas.
    List,
    /// The people of the conversations a search of the user's mail finds.
    Mail,
    /// The user's contacts, all or those matching a name or address.
    Contacts,
}

/// Someone who was not added, as they were given, and why.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignLeftOut {
    pub entry: String,
    pub why: String,
}

/// What adding people did, and the first message as it now stands.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CampaignPeopleAdded {
    pub message: CampaignFollowUp,
    pub added: u32,
    /// Those not added, each with why: not an address, already in it,
    /// the user's own address, or asked not to be written to.
    pub left_out: Vec<CampaignLeftOut>,
}

#[uniffi::export]
impl Core {
    /// Begin a campaign: its name and aim, nobody in it yet, and a first
    /// message to write and review. Sends nothing.
    pub async fn campaign_start(
        &self,
        name: String,
        aim: String,
        aim_count: Option<u32>,
    ) -> Result<CampaignFollowUp, CoreError> {
        self.refuse_if_archive()?;
        if name.trim().is_empty() {
            return Err(CoreError::new(ErrorKind::InvalidInput, "a campaign needs a name"));
        }
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let made = runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    let id = store::create(tx, &name, &aim, aim_count.map(i64::from), now)?;
                    steps::get(tx, id)
                })
                .await?)
        })
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        made.map(follow_up).ok_or_else(|| CoreError::new(ErrorKind::Internal, "the campaign was not made"))
    }

    /// Add people to a campaign whose first message is under review, from
    /// a list (`text` is the list), the user's mail (`text` is a search)
    /// or their contacts (`text` narrows them; empty is all). Each person
    /// is in a campaign once, and anyone who asked not to be written to
    /// is left out, with why (ADR 0027 line 7). Sends nothing.
    pub async fn campaign_start_add(
        &self,
        id: i64,
        source: CampaignPeopleSource,
        text: String,
    ) -> Result<CampaignPeopleAdded, CoreError> {
        let own = self.own_addresses().await?;
        let db = self.db()?;
        let now = mail_sync::now_millis();
        let (entries, not) = match source {
            CampaignPeopleSource::List => store::parse_list(&text),
            CampaignPeopleSource::Contacts => {
                let found = self.list_contacts(vec![], text.trim().to_owned()).await?;
                (found.into_iter().map(|c| store::Entry { name: c.name, email: c.email }).collect(), vec![])
            }
            CampaignPeopleSource::Mail => {
                let expr = mail_store::search::parse(&text)
                    .map_err(|e| CoreError::new(ErrorKind::InvalidInput, e.to_string()))?;
                let (reader, own) = (db.clone(), own.clone());
                let found = runtime::run(async move {
                    let mut threads: Vec<mail_domain::ThreadId> = Vec::new();
                    let mut cursor: Option<String> = None;
                    loop {
                        let (expr, after) = (expr.clone(), cursor.clone());
                        let page = reader
                            .read(move |c| mail_store::search::search(c, &expr, now, after.as_deref(), PAGE))
                            .await?;
                        threads.extend(page.rows.into_iter().map(|r| r.id));
                        cursor = page.next_cursor;
                        if cursor.is_none() || threads.len() >= store::MAX_PEOPLE {
                            break;
                        }
                    }
                    Ok(reader.read(move |c| store::from_threads(c, &threads, &own)).await?)
                })
                .await?;
                (found, vec![])
            }
        };
        let done = runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    let added = store::add(tx, id, &entries, &own, now)?;
                    Ok((added, steps::get(tx, id)?))
                })
                .await?)
        })
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        let (added, message) = done;
        let message =
            message.ok_or_else(|| CoreError::new(ErrorKind::NotFound, format!("no campaign message {id}")))?;
        let mut left_out: Vec<CampaignLeftOut> =
            not.into_iter().map(|entry| CampaignLeftOut { entry, why: store::NOT_AN_ADDRESS.to_owned() }).collect();
        left_out.extend(added.left_out.into_iter().map(|l| CampaignLeftOut { entry: l.entry, why: l.why.to_owned() }));
        Ok(CampaignPeopleAdded { message: follow_up(message), added: added.added, left_out })
    }

    /// Take someone out of a campaign that has not written to them.
    pub async fn campaign_start_remove(&self, id: i64, email: String) -> Result<CampaignFollowUp, CoreError> {
        let db = self.db()?;
        let found = runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    store::remove(tx, id, &email)?;
                    steps::get(tx, id)
                })
                .await?)
        })
        .await?;
        self.account_events().emit(CoreEvent::CampaignsChanged);
        found.map(follow_up).ok_or_else(|| CoreError::new(ErrorKind::NotFound, format!("no campaign message {id}")))
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use futures::executor::block_on;

    use super::*;
    use crate::CoreConfig;
    use crate::campaign_queue::CampaignQueueSettings;

    struct Quiet;
    impl crate::EventListener for Quiet {
        fn on_event(&self, _account: Option<String>, _event: CoreEvent) {}
    }

    fn core(name: &str) -> Arc<Core> {
        let dir = std::env::temp_dir().join(format!("kaluta-core-start-{name}-{}", std::process::id()));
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

    /// Messages in Sent.
    fn sent(core: &Core) -> usize {
        block_on(core.list_threads("SENT".into(), None, 500))
            .unwrap()
            .rows
            .iter()
            .map(|t| t.message_count as usize)
            .sum()
    }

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

    const LIST: &str = "Ana Lima <ana.lima@example.com>\n\
                        ben.okafor@example.org\n\
                        Cy Moreau, cy.moreau@example.com\n\
                        Di Tran <di.tran@example.org>\n\
                        Eli Voss <eli.voss@example.com>\n\
                        Fay Aldana <fay.aldana@example.org>\n\
                        Gil Stop <gil.stop@example.com>\n\
                        not an address";

    #[test]
    fn a_campaign_is_started_end_to_end_and_nothing_goes_before_its_review() {
        let core = core("end-to-end");
        // Gil asked, in an earlier campaign, not to be written to.
        core.db()
            .unwrap()
            .write_blocking(|tx| {
                tx.execute("INSERT INTO asked_to_stop (email, at) VALUES ('gil.stop@example.com', 1)", [])?;
                Ok(())
            })
            .unwrap();
        let before = sent(&core);
        let m = block_on(core.campaign_start("Spring workshop".into(), "Twenty people come".into(), Some(20))).unwrap();
        assert_eq!((m.step, m.people.len()), (0, 0));
        let campaign_id = m.campaign_id;

        // A list the user brings.
        let added = block_on(core.campaign_start_add(m.id, CampaignPeopleSource::List, LIST.into())).unwrap();
        assert_eq!(added.added, 6);
        let why: Vec<(&str, &str)> = added.left_out.iter().map(|l| (l.entry.as_str(), l.why.as_str())).collect();
        assert_eq!(
            why,
            vec![
                ("not an address", "Not an address"),
                ("Gil Stop <gil.stop@example.com>", "Asked not to be written to")
            ]
        );
        // Their contacts: nobody twice, and never the user.
        let contacts = block_on(core.list_contacts(vec![], String::new())).unwrap().len() as u32;
        assert!(contacts > 0, "the demo has contacts");
        let more = block_on(core.campaign_start_add(m.id, CampaignPeopleSource::Contacts, String::new())).unwrap();
        assert_eq!(more.added, contacts);
        let again = block_on(core.campaign_start_add(m.id, CampaignPeopleSource::Contacts, String::new())).unwrap();
        assert_eq!((again.added, again.left_out.len() as u32), (0, contacts));
        assert!(again.left_out.iter().all(|l| l.why == "Already in this campaign"));
        // Their mail: the people of the conversations a search finds.
        let mail = block_on(core.campaign_start_add(m.id, CampaignPeopleSource::Mail, "in:inbox".into())).unwrap();
        assert!(mail.added > 0, "the demo's Inbox has people");
        let me = block_on(core.own_addresses()).unwrap();
        assert!(mail.message.people.iter().all(|p| !me.contains(&p.email.to_lowercase())));
        // Back to the six and the contacts, to keep the rest of this short.
        let from_mail: Vec<String> = mail
            .message
            .people
            .iter()
            .filter(|p| !more.message.people.iter().any(|q| q.email == p.email))
            .map(|p| p.email.clone())
            .collect();
        for email in from_mail {
            block_on(core.campaign_start_remove(m.id, email)).unwrap();
        }
        let page = block_on(core.campaign(campaign_id)).unwrap();
        assert!(page.starting && page.follow_up_due.is_none());
        assert_eq!(page.campaign.sent_to, 0);

        // The message: a subject and a text, with each person's name in it.
        assert!(block_on(core.campaign_follow_up_approve(m.id)).is_err(), "not without a subject and a text");
        block_on(core.campaign_follow_up_set_subject(m.id, "A workshop in May".into())).unwrap();
        block_on(
            core.campaign_follow_up_set_text(m.id, "Hello {name},\n\nWould you come to a workshop in May?".into()),
        )
        .unwrap();
        let f = block_on(core.campaign_follow_up_approve(m.id)).unwrap();
        let ana = f.people.iter().find(|p| p.email == "ana.lima@example.com").unwrap();
        assert_eq!(
            (ana.subject.as_str(), ana.text.as_str()),
            ("A workshop in May", "Hello Ana,\n\nWould you come to a workshop in May?")
        );
        let ben = f.people.iter().find(|p| p.email == "ben.okafor@example.org").unwrap();
        assert_eq!(ben.text, "Hello,\n\nWould you come to a workshop in May?", "no name known, none shown");

        // Send is refused until five whole drafts are read and the parts
        // are shown, and nothing has gone.
        assert_eq!(f.missing.as_deref(), Some("Read 5 more whole drafts"));
        assert!(block_on(core.campaign_follow_up_queue(m.id)).is_err());
        for p in f.people.iter().take(5) {
            block_on(core.campaign_follow_up_read(m.id, p.email.clone())).unwrap();
        }
        assert!(block_on(core.campaign_follow_up_queue(m.id)).is_err(), "the parts have not been shown");
        // Strike one out on the parts page.
        block_on(core.campaign_follow_up_set_part(m.id, "fay.aldana@example.org".into(), None, None, Some(true)))
            .unwrap();
        let f = block_on(core.campaign_follow_up_parts_shown(m.id)).unwrap();
        assert_eq!(f.missing, None);
        assert_eq!(sent(&core), before, "nothing was sent by the review");
        let going = f.people.iter().filter(|p| !p.left_out).count() as u32;
        assert_eq!(block_on(core.campaign_follow_up_queue(m.id)).unwrap().queued, going);
        assert_eq!(sent(&core), before, "queueing sends nothing");

        // The account's queue sends them, one a turn, each a conversation of its own.
        let settings = CampaignQueueSettings { cap: 500, window: false };
        assert_eq!(block_on(core.campaign_queue_tick(settings)).unwrap().sent, 1);
        assert_eq!(sent(&core), before + 1);
        let page = block_on(core.campaign(campaign_id)).unwrap();
        assert!(page.campaign.label_id.is_some(), "the campaign has its label");
        let first: Vec<_> = page.people.iter().filter(|p| p.state == "no_answer").collect();
        assert_eq!(first.len(), 1);
        assert!(first[0].thread_id.is_some() && first[0].sent_at.is_some());
        let thread = block_on(core.get_thread(first[0].thread_id.clone().unwrap())).unwrap().unwrap();
        let message = &thread.messages[0];
        assert_eq!(thread.messages.len(), 1);
        assert_eq!(message.subject, "A workshop in May");
        assert_eq!(message.to.len(), 1, "to them alone");
        let body = block_on(core.get_rendered_body(message.id.clone())).unwrap().unwrap();
        let html = body.html.unwrap_or_default();
        assert!(html.contains("workshop in May"));
        assert!(!html.contains("<img") && !html.contains("http"), "no pixel and no link that was not written");
        let state = |email: &str| page.people.iter().find(|p| p.email == email).unwrap().state.clone();
        assert_eq!(state("fay.aldana@example.org"), "left_out");
        assert_eq!(state("gil.stop@example.com"), "left_out");
        assert!(!page.starting, "it is on its way");

        // The rest go by themselves, and nobody gets two.
        for _ in 0..going + 2 {
            let_a_minute_pass(&core);
            block_on(core.campaign_queue_tick(settings)).unwrap();
        }
        assert_eq!(sent(&core), before + going as usize);
        let page = block_on(core.campaign(campaign_id)).unwrap();
        assert_eq!(page.campaign.sent_to, going);
        assert_eq!(page.follow_up.as_ref().map(|p| (p.step, p.sent, p.waiting)), Some((0, going, 0)));
    }
}
