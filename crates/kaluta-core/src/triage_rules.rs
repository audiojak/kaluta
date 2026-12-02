//! Triage rules learned from suggestions the user overrules (spec §14.13,
//! amended 2026-12-01). No agent and no prompt: SQL over what Kaluta
//! suggested for each conversation and what the user did with it.
//!
//! When the user decides every conversation from one sender the same way
//! (archive it, or keep it in the Inbox), and Kaluta suggested something
//! else for three or more of them, Kaluta proposes a rule in Teach
//! Kaluta. Accepted, the rule sets the suggestion for that sender's mail.

use std::collections::BTreeMap;

use mail_domain::{Millis, ThreadId};
use mail_store::routine_proposals::{self as proposals, Evidence};
use mail_store::{StoreResult, Transaction, triage_outcomes as outcomes};

use crate::triage::{TriageKind, TriageSuggestion};

/// Conversations decided against the suggestion before a rule is proposed.
pub(crate) const MIN_OVERRULED: usize = 3;
/// How far back the user's decisions count.
const WATCH_MS: Millis = 90 * 24 * 60 * 60 * 1000;
/// What a rule can say: the two decisions that need nothing written.
const KINDS: [&str; 2] = ["archive", "leave"];

/// A Triage decision as a suggestion kind: what the user did with the
/// conversation. `None` for one that says nothing (handled elsewhere).
fn decided_kind(decision: &str) -> Option<&'static str> {
    match decision {
        "reply" | "done" => Some("reply"),
        "task" => Some("task"),
        "archive" => Some("archive"),
        "leave" | "remind" => Some("leave"),
        _ => None,
    }
}

fn suggested_words(kind: &str) -> &'static str {
    match kind {
        "reply" => "a quick reply",
        "task" => "a task",
        "archive" => "archiving it",
        _ => "leaving it in the Inbox",
    }
}

pub(crate) fn statement(kind: &str, sender: &str) -> String {
    match kind {
        "archive" => format!("Suggest archiving mail from {sender}"),
        _ => format!("Suggest keeping mail from {sender} in the Inbox"),
    }
}

fn rule_text(kind: &str, sender: &str) -> String {
    match kind {
        "archive" => format!("Mail from {sender}: suggest archiving it"),
        _ => format!("Mail from {sender}: suggest leaving it in the Inbox"),
    }
}

/// An item of a workflow set was decided (`None`: the decision was
/// undone). In a Triage set, with a suggestion, it is recorded and the
/// sender's rule is looked at again.
pub(crate) fn on_decided(
    tx: &Transaction<'_>,
    set_id: i64,
    key: &str,
    decision: Option<&str>,
    now: Millis,
) -> StoreResult<()> {
    let Some(thread) = key.strip_prefix("thread:").map(ThreadId::new) else { return Ok(()) };
    if mail_store::workflows::get_set(tx, set_id)?.is_none_or(|s| s.kind != "triage") {
        return Ok(());
    }
    let sender = match decision.and_then(decided_kind) {
        Some(kind) => outcomes::record(tx, &thread, kind, now)?,
        None => outcomes::forget(tx, &thread)?,
    };
    match sender {
        Some(sender) => watch(tx, &sender, now),
        None => Ok(()),
    }
}

/// Propose, bring up to date or withdraw the rule for one sender.
fn watch(tx: &Transaction<'_>, sender: &str, now: Millis) -> StoreResult<()> {
    let all = outcomes::for_sender(tx, sender, now - WATCH_MS)?;
    // Every decision the same, one a rule can say, and enough of them
    // against what Kaluta suggested.
    let found = all.first().map(|o| o.decided.clone()).filter(|kind| {
        KINDS.contains(&kind.as_str())
            && all.iter().all(|o| o.decided == *kind)
            && all.iter().filter(|o| o.suggested != *kind).count() >= MIN_OVERRULED
    });
    for kind in KINDS {
        if found.as_deref() != Some(kind) {
            proposals::withdraw_triage(tx, &proposals::triage_key(kind, sender))?;
        }
    }
    let Some(kind) = found else { return Ok(()) };
    let evidence: Vec<Evidence> = all
        .iter()
        .filter(|o| o.suggested != kind)
        .map(|o| Evidence {
            thread_id: o.thread_id.0.clone(),
            subject: o.subject.clone(),
            bucket: suggested_words(&o.suggested).to_owned(),
            at: o.at,
            reason: String::new(),
        })
        .collect();
    proposals::propose_triage(
        tx,
        &statement(&kind, sender),
        &rule_text(&kind, sender),
        &proposals::triage_key(&kind, sender),
        &evidence,
        now,
    )?;
    Ok(())
}

/// Hold a suggestion to the user's rule for its sender, whatever the
/// agent said: nothing to write, nothing to do.
pub(crate) fn apply(rules: &BTreeMap<String, String>, sender: Option<&str>, s: &mut TriageSuggestion) {
    let Some(sender) = sender else { return };
    let Some(kind) = rules.get(sender) else { return };
    s.kind = if kind == "archive" { TriageKind::Archive } else { TriageKind::Leave };
    s.seconds = None;
    s.answers.clear();
    s.task = None;
    s.reason = match kind.as_str() {
        "archive" => format!("Your rule: mail from {sender} is archived"),
        _ => format!("Your rule: mail from {sender} stays in the Inbox"),
    };
}

#[cfg(test)]
mod tests {
    use futures::executor::block_on;

    use super::*;
    use crate::guide::tests::demo;
    use mail_store::workflows as store;

    /// Five Inbox conversations from one sender, each with a suggestion,
    /// in a Triage set.
    fn set_up(core: &crate::Core, suggested: [&'static str; 5]) -> (i64, Vec<String>) {
        block_on(core.debug_seed_demo_mailbox(60)).unwrap();
        let threads: Vec<String> = block_on(core.list_threads("INBOX".into(), None, 500))
            .unwrap()
            .rows
            .into_iter()
            .map(|t| t.id)
            .take(5)
            .collect();
        assert_eq!(threads.len(), 5);
        let ids = threads.clone();
        let set = core
            .db()
            .unwrap()
            .write_blocking(move |tx| {
                for (thread, kind) in ids.iter().zip(suggested) {
                    tx.execute(
                        "UPDATE messages SET from_email = 'News@Example.com'
                         WHERE thread_id = (SELECT id FROM threads WHERE gmail_id = ?1)",
                        [thread],
                    )?;
                    store::save_suggestion(
                        tx,
                        &store::SuggestionRow {
                            thread_id: thread.clone(),
                            message_id: "m".into(),
                            kind: kind.into(),
                            seconds: None,
                            reason: "why".into(),
                            answers_json: "[]".into(),
                            task_json: None,
                            agent: None,
                            created_at: 1,
                            summary: String::new(),
                            category: String::new(),
                            needs_reply: false,
                            options_json: "[]".into(),
                            answers_by: "triage".into(),
                        },
                    )?;
                }
                let keys: Vec<String> = ids.iter().map(|t| format!("thread:{t}")).collect();
                store::create_set(tx, "triage", "2026-12-01", &keys, 1)
            })
            .unwrap();
        (set, threads)
    }

    fn waiting(core: &crate::Core) -> Vec<crate::reading::RoutineProposalInfo> {
        block_on(core.routine_proposals()).unwrap()
    }

    #[test]
    fn overruling_the_same_way_three_times_proposes_a_rule_and_accepting_it_sets_the_suggestion() {
        let s = demo("triage-rules");
        let core = &s.1;
        let (set, threads) = set_up(core, ["task", "leave", "archive", "reply", "task"]);
        let decide = |i: usize, how: &str| {
            block_on(core.decide_workflow_item(set, format!("thread:{}", threads[i]), how.into(), 100)).unwrap()
        };
        decide(0, "archive");
        decide(1, "archive");
        decide(2, "archive");
        assert!(waiting(core).is_empty(), "two against the suggestion, one with it: not yet");
        decide(3, "archive");
        let proposed = waiting(core);
        assert_eq!(proposed.len(), 1, "{proposed:?}");
        let p = &proposed[0];
        assert_eq!((p.op.as_str(), p.statement.as_str()), ("triage", "Suggest archiving mail from news@example.com"));
        assert_eq!(p.evidence.len(), 3, "the three Kaluta got wrong");
        assert_eq!(p.evidence[0].bucket, "a task");
        let teach = core.db().unwrap().read_blocking(store::teach_items).unwrap();
        assert!(teach.contains(&format!("routine:{}", p.id)), "{teach:?}");

        // One kept in the Inbox: not every time, so the proposal goes.
        decide(4, "leave");
        assert!(waiting(core).is_empty(), "a counterexample withdraws it");
        // Undone, it is back; decided the same way, it has more evidence.
        block_on(core.undo_workflow_decision(set, format!("thread:{}", threads[4]))).unwrap();
        assert_eq!(waiting(core).len(), 1);
        decide(4, "archive");
        let p = waiting(core).remove(0);
        assert_eq!(p.evidence.len(), 4);

        // Accepting needs no sorting routine, and the rule then holds a
        // suggestion for that sender whatever the agent says.
        block_on(core.decide_routine_proposal(p.id, true)).unwrap();
        assert!(waiting(core).is_empty());
        let rules = core.db().unwrap().read_blocking(proposals::accepted_triage).unwrap();
        assert_eq!(rules.get("news@example.com").map(String::as_str), Some("archive"));
        let mut suggestion = TriageSuggestion {
            thread_id: "t".into(),
            kind: TriageKind::Task,
            seconds: Some(20),
            reason: "It asks for a report".into(),
            answers: vec![],
            answers_by_writer: false,
            needs_reply: false,
            options: vec![],
            task: None,
            summary: String::new(),
            category: String::new(),
        };
        apply(&rules, Some("someone@else.example"), &mut suggestion);
        assert_eq!(suggestion.kind, TriageKind::Task, "another sender's mail is as the agent said");
        apply(&rules, Some("news@example.com"), &mut suggestion);
        assert_eq!(suggestion.kind, TriageKind::Archive);
        assert_eq!(suggestion.reason, "Your rule: mail from news@example.com is archived");

        // Undo of the decision: proposed again, the rule gone.
        block_on(core.reopen_routine_proposal(p.id)).unwrap();
        assert!(core.db().unwrap().read_blocking(proposals::accepted_triage).unwrap().is_empty());
        // Rejected, it is not raised again.
        block_on(core.decide_routine_proposal(p.id, false)).unwrap();
        block_on(core.undo_workflow_decision(set, format!("thread:{}", threads[4]))).unwrap();
        decide(4, "archive");
        assert!(waiting(core).is_empty(), "rejected once");
    }

    #[test]
    fn replies_and_tasks_make_no_rule_and_other_workflows_are_not_counted() {
        let s = demo("triage-rules-none");
        let core = &s.1;
        let (set, threads) = set_up(core, ["archive", "archive", "archive", "archive", "archive"]);
        for (i, thread) in threads.iter().enumerate() {
            let how = if i % 2 == 0 { "task" } else { "reply" };
            block_on(core.decide_workflow_item(set, format!("thread:{thread}"), how.into(), 100)).unwrap();
        }
        assert!(waiting(core).is_empty(), "what to write or do is not a rule Kaluta can state");
        let keys: Vec<String> = threads.iter().map(|t| format!("thread:{t}")).collect();
        let reading = core
            .db()
            .unwrap()
            .write_blocking(move |tx| store::create_set(tx, "reading", "2026-12-01", &keys, 1))
            .unwrap();
        for thread in &threads {
            block_on(core.decide_workflow_item(reading, format!("thread:{thread}"), "archive".into(), 100)).unwrap();
        }
        assert!(waiting(core).is_empty(), "only Triage decisions are compared with Triage suggestions");
    }
}
