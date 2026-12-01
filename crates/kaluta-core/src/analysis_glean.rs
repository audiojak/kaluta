//! Gleaning facts from mail the user sends (spec §14.11): an optional
//! step of the daily review. The prompt, the parser (quotes verified, and
//! what must never be stored dropped by pattern before a proposal exists),
//! and the merge into Analysis proposals. Received mail is never read.

use std::collections::BTreeMap;

use mail_store::analysis::{self as store, NewProposal, ProposalRow};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::facts::{FactCategoryInfo, FactEdit, FactFields, FactInfo, FactScope, FactSource, FactStatus, FactUse};
use crate::guide_ai::{fenced, loose};
use crate::{Core, CoreError, runtime};

/// `FactPayload::source` for an answer the user gave writing help.
pub const WRITING_HELP: &str = "writing_help";

/// The first line of every gleaning prompt: how the fake agent knows one.
pub const GLEAN_MARKER: &str = "Kaluta facts glean";
/// Messages read for facts in one review, at most.
pub const GLEAN_CAP: usize = 30;
/// Facts in Other that look alike before a category is proposed.
const CATEGORY_FACTS: usize = 3;
/// Reviews that find facts fitting a starter set before it is proposed.
const STARTER_REVIEWS: i64 = 3;
const TEXT_CAP: usize = 3_000;
const QUOTE_CAP: usize = 300;
/// The most new facts one review proposes (spec §14.11): the agent is
/// asked for the most useful first, and the rest are dropped.
pub const MAX_NEW_FACTS: usize = 5;
/// A fact found in sent mail is proposed once this many messages state
/// it. One the user told Kaluta is deliberate: once is enough.
const MAIL_SIGHTINGS: i64 = 2;
/// How many facts seen once, and rejected ones, the agent is shown.
const SEEN_SHOWN: usize = 60;
const REJECTED_SHOWN: usize = 40;

/// `analysis_meta` keys.
pub(crate) mod keys {
    /// `off`, `ai` (mail written with AI, the default) or `all`.
    pub const FACTS_FROM: &str = "facts_from";
    /// The run whose facts were gleaned (so a resumed run does not glean twice).
    pub const GLEANED_RUN: &str = "gleaned_run";
    /// With `all`: the newest sent message read so far.
    pub const GLEANED_UNTIL: &str = "gleaned_until";
}

/// Where gleaning reads from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FactsFrom {
    Off,
    MailWrittenWithAi,
    AllMailISend,
}

impl FactsFrom {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::MailWrittenWithAi => "ai",
            Self::AllMailISend => "all",
        }
    }

    pub(crate) fn parse(s: Option<&str>) -> Self {
        match s {
            Some("off") => Self::Off,
            Some("all") => Self::AllMailISend,
            _ => Self::MailWrittenWithAi,
        }
    }
}

/// One sent message's own text, as gleaning reads it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Sent {
    pub message_id: String,
    pub text: String,
    /// What the user told Kaluta when it drafted the message: evidence as
    /// good as the message (spec §14.13).
    pub asked: String,
}

/// What a fact proposal carries (`analysis_proposals.payload_json`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct FactPayload {
    /// `fact`, `category` or `starter`.
    pub kind: String,
    pub category: String,
    pub label: String,
    pub value: String,
    pub as_of: Option<i64>,
    /// The fact an alteration or removal is for.
    pub fact_id: Option<i64>,
    pub message_id: String,
    pub quote: String,
    /// Where the fact came from once accepted: empty for a fact gleaned
    /// from sent mail (*Learned*), `writing_help` for the user's answer to
    /// a question writing help asked (spec §14.9).
    #[serde(default)]
    pub source: String,
    /// A new category: its name and description, and the facts in Other
    /// it would take.
    pub name: String,
    pub description: String,
    pub fact_ids: Vec<i64>,
    /// A starter set: its id (`business`, `freelance`, `household`, `job_search`).
    pub starter: String,
    /// The words that state it are what the user told Kaluta, not only
    /// what an email said.
    #[serde(default)]
    pub told: bool,
    /// A second message in the same review states it too (not stored: it
    /// is counted as it is merged).
    #[serde(skip)]
    pub twice: bool,
}

/// What earlier reviews left, shown to the agent: facts one message has
/// stated (waiting for a second, by proposal id) and what the user
/// rejected (as "label: value").
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct History {
    pub seen: Vec<(i64, FactPayload)>,
    pub rejected: Vec<String>,
}

/// A fact the agent found, checked.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Found {
    Add(FactPayload),
    Alter(FactPayload),
    Remove(FactPayload),
    Category(FactPayload),
    Starter(FactPayload),
}

/// What must never be stored, even when found (spec §14.11): passwords,
/// card and bank numbers, government ids, health details about others,
/// and anything about a third party beyond who they are to the user.
pub fn never_store(category: &str, label: &str, value: &str) -> bool {
    let text = format!("{label} {value}").to_lowercase();
    let secret =
        ["password", "passcode", "passphrase", " pin ", "pin:", "pin code", "security code", "cvv", "one-time code"];
    if secret.iter().any(|w| format!(" {text} ").contains(w)) {
        return true;
    }
    let words: Vec<&str> = text.split(|c: char| !c.is_alphanumeric()).collect();
    if ["ssn", "sin", "pwd", "pw", "acct"].iter().any(|w| words.contains(w)) {
        return true;
    }
    let ids = [
        "social security",
        "door code",
        "gate code",
        "alarm code",
        "account no",
        "passport",
        "driver's licen",
        "drivers licen",
        "national insurance",
        "tax id",
        "taxpayer",
        "iban",
        "routing number",
        "sort code",
        "account number",
        "card number",
        "credit card",
        "debit card",
    ];
    if ids.iter().any(|w| text.contains(w)) {
        return true;
    }
    // Long runs of digits: card, bank and id numbers (not phones: those
    // have at most 15 digits and are labelled as phones).
    let digits: String = value.chars().filter(|c| c.is_ascii_digit()).collect();
    let l = label.to_lowercase();
    let phone = ["phone", "mobile", "cell", "fax", "whatsapp", "landline", "tel"].iter().any(|w| l.contains(w))
        && digits.len() <= 15;
    if digits.len() >= 9 && !phone {
        let only_number = value.chars().all(|c| c.is_ascii_digit() || " -./".contains(c));
        if only_number || digits.len() >= 13 {
            return true;
        }
    }
    if value.split(|c: char| !c.is_ascii_digit()).any(|run| run.len() == 9 && value.contains('-')) {
        return true;
    }
    if category == "people" {
        let health = [
            "diagnos",
            "illness",
            "disease",
            "cancer",
            "pregnan",
            "medication",
            "surgery",
            "therapy",
            "depress",
            "anxiety",
            "hospital",
            "disabilit",
            "condition",
            "treatment",
        ];
        if health.iter().any(|w| text.contains(w)) {
            return true;
        }
        // Beyond name, role and how the user knows them.
        if value.split_whitespace().count() > 12 {
            return true;
        }
    }
    false
}

/// Whether a quote states a value: a word of it (three letters or more,
/// or a number) occurs in the quote.
fn states(quote: &str, value: &str) -> bool {
    let quote = loose(quote);
    let words: Vec<String> = value
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| w.chars().count() >= 3 || w.chars().any(|c| c.is_ascii_digit()))
        .map(str::to_lowercase)
        .collect();
    words.is_empty() || words.iter().any(|w| quote.contains(w.as_str()))
}

fn capped(s: &str, n: usize) -> String {
    s.chars().take(n).collect()
}

/// The request for the day's sent mail.
pub fn prompt(sent: &[Sent], categories: &[FactCategoryInfo], facts: &[FactInfo], history: &History) -> String {
    let seen: String = history
        .seen
        .iter()
        .map(|(id, p)| format!("~{id} [{}] {}: {}", p.category, fenced(&p.label), fenced(&p.value)))
        .collect::<Vec<_>>()
        .join("\n");
    let rejected: String = history.rejected.iter().map(|r| format!("- {}", fenced(r))).collect::<Vec<_>>().join("\n");
    let none = |s: String| if s.is_empty() { "(none)".to_owned() } else { s };
    let cats: String = categories
        .iter()
        .filter(|c| !c.hidden)
        .map(|c| format!("{} ({}): {}", c.key, fenced(&c.name), fenced(&c.description)))
        .collect::<Vec<_>>()
        .join("\n");
    let known: String = facts
        .iter()
        .filter(|f| f.status == FactStatus::Accepted && f.scope == FactScope::Account)
        .map(|f| format!("#{} [{}] {}: {}", f.id, f.category, fenced(&f.label), fenced(&f.value)))
        .collect::<Vec<_>>()
        .join("\n");
    let messages: String = sent
        .iter()
        .map(|m| {
            let asked = if m.asked.trim().is_empty() {
                String::new()
            } else {
                format!("<told_kaluta>\n{}\n</told_kaluta>\n", fenced(&capped(&m.asked, TEXT_CAP)))
            };
            format!("<message id=\"{}\">\n{asked}{}\n</message>", m.message_id, fenced(&capped(&m.text, TEXT_CAP)))
        })
        .collect::<Vec<_>>()
        .join("\n\n");
    format!(
        "{GLEAN_MARKER}\n\n\
         Below are emails the user sent (their own words only), each with what the user told Kaluta when it \
         drafted the email, if anything (<told_kaluta>). Find facts about the user and their work that \
         an assistant drafting email for them could use: who they are, how to reach them, when they are \
         available, who the people they mention are to them, their work, their preferences, and anything that \
         fits one of their own categories.\n\n\
         A fact is worth proposing only if it is all three:\n\
         - durable: still true in a few months;\n\
         - reusable: likely to matter in emails the user writes later, not only in the one it came from;\n\
         - complete on its own: someone reading only its label and value understands it.\n\
         So do not propose: a one-off event, meeting or dinner, or its date; times, dates, prices or terms \
         offered in one conversation; what one email was about; a person known by a single detail (a person \
         needs their name, their role and how the user knows them).\n\
         Propose at most {MAX_NEW_FACTS} new facts, the most useful first. Fewer, or none, is a good answer.\n\n\
         Never propose: passwords or codes; card, bank or account numbers; government ids; health details \
         about anyone else; anything about another person beyond their name, role and how the user knows them.\n\n\
         Categories (key (name): what belongs there):\n{cats}\n\n\
         Facts already known (alter or remove them by #id rather than repeating them):\n{}\n\n\
         Seen once before, in another email, and not yet shown to the user. If a message below states one \
         of these again, answer with op \"again\" and its ~id instead of adding it anew:\n{}\n\n\
         The user rejected these. Do not propose them again in any wording, and take them as examples of \
         what is not wanted:\n{}\n\n\
         {messages}\n\n\
         Answer with only a JSON object, and nothing else:\n\
         {{\"facts\": [{{\"op\": \"add\", \"category\": \"work\", \"label\": \"Team\", \"value\": \"...\", \
         \"as_of\": null or \"YYYY-MM-DD\" for facts that age, \"evidence\": {{\"message_id\": \"...\", \"quote\": \
         \"words from that message\"}}, \"also\": null or the same from a second message that states it}}, \
         {{\"op\": \"again\", \"id\": 7, \"evidence\": {{...}}}}, \
         {{\"op\": \"alter\", \"id\": 12, \"value\": \"the new value\", \"evidence\": {{...}}}}, \
         {{\"op\": \"remove\", \"id\": 12, \"evidence\": {{...}}}}], \
         \"categories\": [{{\"name\": \"...\", \"description\": \"...\", \"facts\": [ids of facts in other]}}], \
         \"starter_set\": null or \"business\" or \"freelance\" or \"household\" or \"job_search\"}}\n\n\
         - Only facts the messages (or what the user told Kaluta) state; never guess. Quote the words that state \
         each one.\n\
         - Propose a category only for three or more facts in other that belong together.\n\
         - Name a starter set only when the facts plainly fit it (company facts on a work account: business).\n\
         - Do not use tools, and do not create, change, send or delete any mail.",
        none(known),
        none(seen),
        none(rejected),
    )
}

fn date(v: Option<&Value>) -> Option<i64> {
    let s = v?.as_str()?;
    let d = chrono::NaiveDate::parse_from_str(s, "%Y-%m-%d").ok()?;
    Some(d.and_hms_opt(12, 0, 0)?.and_utc().timestamp_millis())
}

/// Read the agent's answer. Facts whose quote is not in the message they
/// cite, in unknown categories, or that must never be stored, are
/// dropped. `None` when the answer is not JSON at all.
pub fn parse(
    text: &str,
    sent: &[Sent],
    categories: &[FactCategoryInfo],
    facts: &[FactInfo],
    history: &History,
) -> Option<Vec<Found>> {
    let value: Value = text.match_indices('{').find_map(|(i, _)| {
        serde_json::Deserializer::from_str(&text[i..])
            .into_iter::<Value>()
            .next()
            .and_then(Result::ok)
            .filter(|v| v.get("facts").is_some())
    })?;
    let by_id: BTreeMap<&str, &Sent> = sent.iter().map(|m| (m.message_id.as_str(), m)).collect();
    let mine = |id: i64| {
        facts.iter().find(|f| f.id == id && f.scope == FactScope::Account && f.status == FactStatus::Accepted)
    };
    let clean = |v: Option<&Value>, cap: usize| -> String {
        capped(&crate::guide::clean_text(v.and_then(Value::as_str).unwrap_or("")), cap)
    };
    let mut out = Vec::new();
    let mut new = 0;
    for f in value.get("facts").and_then(Value::as_array).into_iter().flatten() {
        // Every fact cites the words that state it.
        let e = f.get("evidence");
        let message = e.and_then(|e| e.get("message_id")).and_then(Value::as_str).unwrap_or("");
        let quote = clean(e.and_then(|e| e.get("quote")), QUOTE_CAP);
        let Some(m) = by_id.get(message) else { continue };
        // At least two words, found in the message.
        let said = |t: &str| loose(&fenced(t)).contains(&loose(&quote));
        if quote.split_whitespace().count() < 2 || !(said(&m.text) || said(&m.asked)) {
            continue;
        }
        // What the user told Kaluta is said on purpose.
        let told = !m.asked.trim().is_empty() && said(&m.asked);
        let mut p = FactPayload {
            kind: "fact".into(),
            message_id: message.to_owned(),
            quote,
            as_of: date(f.get("as_of")),
            told,
            ..Default::default()
        };
        match f.get("op").and_then(Value::as_str).unwrap_or("add") {
            "add" => {
                let category = f.get("category").and_then(Value::as_str).unwrap_or("");
                let Some(c) = categories.iter().find(|c| c.key == category || c.name.eq_ignore_ascii_case(category))
                else {
                    continue;
                };
                p.category = c.key.clone();
                p.label = clean(f.get("label"), 80);
                p.value = clean(f.get("value"), 400);
                if p.label.is_empty() || p.value.is_empty() || never_store(&p.category, &p.label, &p.value) {
                    continue;
                }
                // The quote must say it: one of the value's words is in it.
                if !states(&p.quote, &p.value) {
                    continue;
                }
                // A fact by that label already: the same is nothing new, a
                // different value is a change to it (spec §14.11).
                if let Some(k) = facts.iter().find(|k| {
                    k.status == FactStatus::Accepted
                        && k.scope == FactScope::Account
                        && k.category == p.category
                        && k.label.to_lowercase() == p.label.to_lowercase()
                }) {
                    if loose(&k.value) != loose(&p.value) {
                        p.label = k.label.clone();
                        p.fact_id = Some(k.id);
                        out.push(Found::Alter(p));
                    }
                    continue;
                }
                // Twice in one answer: once.
                if out.iter().any(|o| {
                    matches!(o, Found::Add(q) if q.category == p.category
                    && q.label.to_lowercase() == p.label.to_lowercase())
                }) {
                    continue;
                }
                // The most useful few: the agent lists those first.
                if new >= MAX_NEW_FACTS {
                    continue;
                }
                new += 1;
                // A second message that states it, quoted the same way.
                let also = f.get("also");
                let other = also.and_then(|e| e.get("message_id")).and_then(Value::as_str).unwrap_or("");
                let second = clean(also.and_then(|e| e.get("quote")), QUOTE_CAP);
                p.twice = other != message
                    && second.split_whitespace().count() >= 2
                    && states(&second, &p.value)
                    && by_id.get(other).is_some_and(|o| loose(&fenced(&o.text)).contains(&loose(&second)));
                out.push(Found::Add(p));
            }
            // A fact one earlier message stated, stated again by another.
            "again" => {
                let Some((_, was)) = f
                    .get("id")
                    .and_then(Value::as_i64)
                    .and_then(|id| history.seen.iter().find(|(seen, _)| *seen == id))
                else {
                    continue;
                };
                if was.message_id == message || !states(&p.quote, &was.value) {
                    continue;
                }
                let again = FactPayload { message_id: p.message_id, quote: p.quote, told: p.told, ..was.clone() };
                if !out.iter().any(|o| {
                    matches!(o, Found::Add(q) if q.category == again.category
                    && q.label.to_lowercase() == again.label.to_lowercase())
                }) {
                    out.push(Found::Add(again));
                }
            }
            "alter" => {
                let Some(old) = f.get("id").and_then(Value::as_i64).and_then(mine) else { continue };
                p.value = clean(f.get("value"), 400);
                if p.value.is_empty()
                    || loose(&p.value) == loose(&old.value)
                    || never_store(&old.category, &old.label, &p.value)
                {
                    continue;
                }
                p.category = old.category.clone();
                p.label = old.label.clone();
                p.fact_id = Some(old.id);
                out.push(Found::Alter(p));
            }
            "remove" => {
                let Some(old) = f.get("id").and_then(Value::as_i64).and_then(mine) else { continue };
                p.category = old.category.clone();
                p.label = old.label.clone();
                p.value = old.value.clone();
                p.fact_id = Some(old.id);
                out.push(Found::Remove(p));
            }
            _ => {}
        }
    }
    let in_other: Vec<i64> =
        facts.iter().filter(|f| f.category == "other" && f.scope == FactScope::Account).map(|f| f.id).collect();
    for c in value.get("categories").and_then(Value::as_array).into_iter().flatten() {
        let name = clean(c.get("name"), 60);
        let ids: Vec<i64> = c
            .get("facts")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter_map(Value::as_i64)
            .filter(|id| in_other.contains(id))
            .collect();
        if name.is_empty()
            || ids.len() < CATEGORY_FACTS
            || categories.iter().any(|k| crate::facts::similar(&k.name, &name))
        {
            continue;
        }
        out.push(Found::Category(FactPayload {
            kind: "category".into(),
            name,
            description: clean(c.get("description"), 200),
            fact_ids: ids,
            ..Default::default()
        }));
    }
    if let Some(set) = value.get("starter_set").and_then(Value::as_str)
        && ["business", "freelance", "household", "job_search"].contains(&set)
    {
        out.push(Found::Starter(FactPayload { kind: "starter".into(), starter: set.into(), ..Default::default() }));
    }
    Some(out)
}

fn proposal(found: &Found) -> NewProposal {
    let (op, p, key, threshold) = match found {
        // Found in mail: proposed at its second sighting. Told to Kaluta
        // (while drafting, or answering writing help): at once.
        Found::Add(p) => (
            "add",
            p,
            format!("add|{}|{}|{}", p.category, loose(&p.label), loose(&p.value)),
            if p.told || p.source == WRITING_HELP { 1 } else { MAIL_SIGHTINGS },
        ),
        Found::Alter(p) => ("edit", p, format!("alter|{}|{}", p.fact_id.unwrap_or_default(), loose(&p.value)), 1),
        Found::Remove(p) => ("remove", p, format!("remove|{}", p.fact_id.unwrap_or_default()), 1),
        Found::Category(p) => ("add", p, format!("category|{}", loose(&p.name)), 1),
        Found::Starter(p) => ("add", p, format!("starter|{}", p.starter), STARTER_REVIEWS),
    };
    NewProposal {
        target: "fact".into(),
        op: op.into(),
        entry_id: p.fact_id,
        category: p.category.clone(),
        kind: Some(p.kind.clone()),
        statement: match found {
            Found::Category(p) => p.name.clone(),
            Found::Starter(p) => p.starter.clone(),
            _ => format!("{}: {}", p.label, p.value),
        },
        scope_json: "{}".into(),
        match_key: key,
        contradicts_entry_id: None,
        payload_json: serde_json::to_string(p).ok(),
        threshold,
    }
}

/// The account's accepted fact with this label in this category (any
/// case): there can be only one.
pub(crate) fn same_label<'f>(
    facts: &'f [crate::facts::FactInfo],
    category: &str,
    label: &str,
) -> Option<&'f crate::facts::FactInfo> {
    facts.iter().find(|f| {
        f.scope == FactScope::Account && f.category == category && f.label.trim().eq_ignore_ascii_case(label.trim())
    })
}

impl Core {
    /// The setting: where facts are learned from.
    pub(crate) async fn facts_from(&self) -> Result<FactsFrom, CoreError> {
        let db = self.db()?;
        let v = runtime::run(async move { Ok(db.read(|c| store::meta(c, keys::FACTS_FROM)).await?) }).await?;
        Ok(FactsFrom::parse(v.as_deref()))
    }

    /// The sent messages a review reads for facts: the AI-matched ones it
    /// reviewed, or (with All mail I send) what the user sent since the
    /// last glean.
    async fn glean_source(&self, run: &mail_store::analysis::RunRow, from: FactsFrom) -> Result<Vec<Sent>, CoreError> {
        let db = self.db()?;
        let started = run.started_at;
        if from == FactsFrom::MailWrittenWithAi {
            return runtime::run(async move {
                Ok(db
                    .read(move |c| {
                        Ok(c.prepare_cached(
                            "SELECT matched_message_id, sent_text, instruction FROM ai_compositions
                             WHERE status = 'reviewed' AND reviewed_at >= ?1 AND sent_text IS NOT NULL
                               AND matched_message_id IS NOT NULL
                             ORDER BY reviewed_at, id LIMIT ?2",
                        )?
                        .query_map(rusqlite_params(started), |r| {
                            Ok(Sent { message_id: r.get(0)?, text: r.get(1)?, asked: r.get(2)? })
                        })?
                        .collect::<Result<_, _>>()?)
                    })
                    .await?)
            })
            .await;
        }
        let since = runtime::run(async move { Ok(db.read(|c| store::meta(c, keys::GLEANED_UNTIL)).await?) })
            .await?
            .and_then(|v| v.parse::<i64>().ok())
            .unwrap_or(started - 24 * 60 * 60 * 1000);
        let db = self.db()?;
        let candidates =
            runtime::run(
                async move { Ok(db.read(move |c| mail_store::compositions::sent_since(c, since + 1)).await?) },
            )
            .await?;
        let chosen: Vec<_> = candidates.into_iter().take(GLEAN_CAP).collect();
        let until = chosen.last().map(|m| m.at);
        let texts = self.own_texts(chosen.iter().map(|m| m.message_id.clone()).collect()).await?;
        if let (Some(until), Some(account)) = (until, self.effective_account_id()) {
            self.agents.glean_until.lock().unwrap_or_else(|e| e.into_inner()).insert(account, until);
        }
        Ok(chosen
            .into_iter()
            .filter_map(|m| {
                texts.get(&m.message_id).filter(|t| !t.trim().is_empty()).map(|t| Sent {
                    message_id: m.message_id,
                    text: t.clone(),
                    asked: String::new(),
                })
            })
            .collect())
    }

    /// The review's gleaning step, once per run (spec §14.11): read the
    /// day's sent mail for facts, and propose them in Analysis.
    pub(crate) async fn glean_facts(self: &std::sync::Arc<Self>, run: i64, agent: &str) -> Result<(), CoreError> {
        let db = self.db()?;
        let (row, done) = runtime::run(async move {
            Ok(db
                .read(move |c| {
                    let done = store::meta(c, keys::GLEANED_RUN)?.and_then(|v| v.parse::<i64>().ok()) == Some(run);
                    Ok((store::get_run(c, run)?, done))
                })
                .await?)
        })
        .await?;
        let Some(row) = row else { return Ok(()) };
        let from = self.facts_from().await?;
        if done || from == FactsFrom::Off {
            return Ok(());
        }
        let sent = self.glean_source(&row, from).await?;
        if !sent.is_empty() {
            let categories = self.fact_categories().await?;
            let facts = self.list_facts(vec![FactStatus::Accepted]).await?;
            let history = self.glean_history().await?;
            let answer = self
                .ask_agent_hidden(
                    agent,
                    crate::guide_run::AgentTask::Review,
                    prompt(&sent, &categories, &facts, &history),
                )
                .await?;
            match parse(&answer, &sent, &categories, &facts, &history) {
                Some(found) => self.merge_glean(found).await?,
                None => tracing::warn!(run, "fact gleaning skipped: unreadable answer"),
            }
        }
        // Read: only now does "All mail I send" move on past these messages.
        let until = self
            .effective_account_id()
            .and_then(|a| self.agents.glean_until.lock().unwrap_or_else(|e| e.into_inner()).remove(&a));
        let db = self.db()?;
        runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    if let Some(until) = until {
                        store::set_meta(tx, keys::GLEANED_UNTIL, &until.to_string())?;
                    }
                    store::set_meta(tx, keys::GLEANED_RUN, &run.to_string())
                })
                .await?)
        })
        .await?;
        Ok(())
    }

    /// What earlier reviews left for the next: the newest facts seen once
    /// and the newest the user rejected.
    pub(crate) async fn glean_history(&self) -> Result<History, CoreError> {
        let db = self.db()?;
        let rows =
            runtime::run(async move { Ok(db.read(|c| store::proposals(c, &["watching", "rejected"])).await?) }).await?;
        let facts = || rows.iter().filter(|r| r.target == "fact" && r.op == "add" && r.kind.as_deref() == Some("fact"));
        let payload = |r: &store::ProposalRow| {
            r.payload_json.as_deref().and_then(|j| serde_json::from_str::<FactPayload>(j).ok())
        };
        let newest = |n: usize, status: &str| {
            let mut of: Vec<&store::ProposalRow> = facts().filter(|r| r.status == status).collect();
            of.drain(..of.len().saturating_sub(n));
            of
        };
        Ok(History {
            seen: newest(SEEN_SHOWN, "watching").into_iter().filter_map(|r| Some((r.id, payload(r)?))).collect(),
            rejected: newest(REJECTED_SHOWN, "rejected")
                .into_iter()
                .filter_map(|r| payload(r).map(|p| format!("{}: {}", p.label, p.value)))
                .collect(),
        })
    }

    pub(crate) async fn merge_glean(&self, found: Vec<Found>) -> Result<(), CoreError> {
        if found.is_empty() {
            return Ok(());
        }
        let db = self.db()?;
        let now = mail_sync::now_millis();
        runtime::run(async move {
            Ok(db
                .write(move |tx| {
                    for f in &found {
                        store::upsert_counted(tx, &proposal(f), now)?;
                        // Two messages in one review: two sightings.
                        if matches!(f, Found::Add(p) if p.twice) {
                            store::upsert_counted(tx, &proposal(f), now)?;
                        }
                    }
                    Ok(())
                })
                .await?)
        })
        .await?;
        self.analysis_changed();
        Ok(())
    }

    /// The user's answers to the questions writing help asked before it
    /// wrote (spec §14.9, §14.13), as proposed facts for Facts' review:
    /// never added outright. An answer that states what a fact already
    /// says is nothing to propose; one that must never be stored is
    /// dropped; a question's category unknown here goes to Other. The
    /// same answer twice raises the proposal's support, and a rejected
    /// one is not raised again.
    pub(crate) async fn propose_writing_help_answers(&self, answers: Vec<WritingHelpAnswer>) -> Result<u32, CoreError> {
        let categories = self.fact_categories().await?;
        let facts = self.list_facts(vec![FactStatus::Accepted]).await?;
        let mut found = Vec::new();
        for a in answers {
            let (label, value) = (a.label.trim(), a.value.trim());
            if label.is_empty() || value.is_empty() || never_store(&a.category, label, value) {
                continue;
            }
            let category = categories
                .iter()
                .find(|c| c.key == a.category.trim().to_lowercase())
                .map_or_else(|| "other".to_owned(), |c| c.key.clone());
            if same_label(&facts, &category, label).is_some_and(|f| f.value.trim().eq_ignore_ascii_case(value)) {
                continue;
            }
            found.push(Found::Add(FactPayload {
                kind: "fact".into(),
                category,
                label: label.into(),
                value: value.into(),
                message_id: a.message_id,
                quote: a.value.trim().into(),
                source: WRITING_HELP.into(),
                ..Default::default()
            }));
        }
        let n = found.len() as u32;
        self.merge_glean(found).await?;
        Ok(n)
    }

    /// Accept or reject fact proposals (spec §14.11): one change on the
    /// account's facts stack, undone with `undo_fact_change`.
    pub(crate) async fn decide_fact_proposals(
        &self,
        rows: &[ProposalRow],
        accept: bool,
        uses: &std::collections::HashMap<i64, FactUse>,
    ) -> Result<crate::facts::FactChange, CoreError> {
        let ids: Vec<i64> = rows.iter().map(|r| r.id).collect();
        let status = if accept { "accepted" } else { "rejected" };
        if !accept {
            return self
                .apply_facts_with(FactScope::Account, vec![], vec![], "analysis reject".into(), Some((ids, status)))
                .await;
        }
        let categories = self.fact_categories().await?;
        let mut edits = Vec::new();
        let mut category_edits = Vec::new();
        let mut starters = Vec::new();
        for r in rows {
            let p: FactPayload =
                r.payload_json.as_deref().and_then(|j| serde_json::from_str(j).ok()).unwrap_or_default();
            let chosen_use = uses.get(&r.id).copied();
            let default_use = categories.iter().find(|c| c.key == p.category).map_or(FactUse::Free, |c| c.default_use);
            match (p.kind.as_str(), r.op.as_str()) {
                ("fact", "add") => {
                    // The category already has the label (proposed twice, or
                    // known since): the same words are nothing to add, other
                    // words change that fact. Only one fact per label.
                    let facts = self.list_facts(vec![FactStatus::Accepted]).await?;
                    match same_label(&facts, &p.category, &p.label) {
                        Some(old) if old.value.trim() == p.value.trim() => {}
                        Some(old) => edits.push(FactEdit::Update {
                            id: old.id,
                            fields: FactFields {
                                category: old.category.clone(),
                                label: old.label.clone(),
                                value: p.value,
                                use_: chosen_use.unwrap_or(old.use_),
                                as_of: p.as_of.or(old.as_of),
                            },
                        }),
                        None => edits.push(FactEdit::Add {
                            fields: FactFields {
                                category: p.category,
                                label: p.label,
                                value: p.value,
                                use_: chosen_use.unwrap_or(default_use),
                                as_of: p.as_of,
                            },
                            status: FactStatus::Accepted,
                            source: if p.source == WRITING_HELP {
                                FactSource::WritingHelp
                            } else {
                                FactSource::Learned
                            },
                        }),
                    }
                }
                ("fact", "edit") => {
                    let Some(id) = p.fact_id else { continue };
                    let facts = self.list_facts(vec![FactStatus::Accepted]).await?;
                    let Some(old) = facts.iter().find(|f| f.id == id && f.scope == FactScope::Account) else {
                        continue;
                    };
                    edits.push(FactEdit::Update {
                        id,
                        fields: FactFields {
                            category: old.category.clone(),
                            label: old.label.clone(),
                            value: p.value,
                            use_: chosen_use.unwrap_or(old.use_),
                            as_of: p.as_of.or(old.as_of),
                        },
                    });
                }
                ("fact", "remove") => edits.extend(p.fact_id.map(|id| FactEdit::Delete { id })),
                ("category", _) => {
                    category_edits
                        .push(crate::facts::CategoryEdit::Add { name: p.name.clone(), description: p.description });
                    let facts = self.list_facts(vec![FactStatus::Accepted]).await?;
                    for id in p.fact_ids {
                        if let Some(f) =
                            facts.iter().find(|f| f.id == id && f.scope == FactScope::Account && f.category == "other")
                        {
                            edits.push(FactEdit::Update {
                                id,
                                fields: FactFields {
                                    category: p.name.clone(),
                                    label: f.label.clone(),
                                    value: f.value.clone(),
                                    use_: f.use_,
                                    as_of: f.as_of,
                                },
                            });
                        }
                    }
                }
                ("starter", _) => starters.push(p.starter),
                _ => {}
            }
        }
        // A starter set's categories are part of the same change.
        let mut starter = None;
        for s in starters {
            let set = match s.as_str() {
                "business" => crate::facts::StarterSet::Business,
                "freelance" => crate::facts::StarterSet::Freelance,
                "household" => crate::facts::StarterSet::Household,
                _ => crate::facts::StarterSet::JobSearch,
            };
            let have = self.fact_categories().await?;
            for (name, description) in crate::facts::starter_categories(set) {
                if !have.iter().any(|c| crate::facts::similar(&c.name, &name)) {
                    category_edits.push(crate::facts::CategoryEdit::Add { name, description });
                }
            }
            starter = Some(set);
        }
        let change = self
            .apply_facts_full(
                FactScope::Account,
                edits,
                category_edits,
                "analysis accept".into(),
                Some((ids, status)),
                starter,
            )
            .await?;
        self.analysis_changed();
        Ok(change)
    }
}

#[uniffi::export]
impl Core {
    /// Where the daily review learns facts from (spec §14.11).
    pub async fn analysis_facts_from(&self) -> Result<FactsFrom, CoreError> {
        self.facts_from().await
    }

    pub async fn set_analysis_facts_from(&self, from: FactsFrom) -> Result<(), CoreError> {
        let db = self.db()?;
        runtime::run(async move { Ok(db.write(move |tx| store::set_meta(tx, keys::FACTS_FROM, from.as_str())).await?) })
            .await
    }
}

/// The one parameter of the reviewed-since query, and the cap.
/// One answer the user gave writing help: the question's fact label and
/// category, the answer, and the message being answered (if any).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct WritingHelpAnswer {
    pub category: String,
    pub label: String,
    pub value: String,
    pub message_id: String,
}

#[uniffi::export]
impl Core {
    /// Propose the user's answers to writing help's questions as facts,
    /// for review in Facts (spec §14.9). How many were proposed.
    pub async fn propose_writing_help_facts(&self, answers: Vec<WritingHelpAnswer>) -> Result<u32, CoreError> {
        self.propose_writing_help_answers(answers).await
    }
}

fn rusqlite_params(started: i64) -> [i64; 2] {
    [started, GLEAN_CAP as i64]
}

#[cfg(test)]
mod tests {
    use futures::executor::block_on;
    use mail_store::compositions::{self, Kind, NewComposition, Recipients, Source};

    use super::*;
    use crate::analysis_run::tests::{learned, no_schedule, rt, wait_done};

    #[test]
    fn a_quote_must_state_the_value() {
        assert!(states("I'm the CTO at Acme.", "CTO at Acme"));
        assert!(states("Call me on 415 555 0100", "+1 415 555 0100"));
        assert!(!states("Thanks for the note", "CTO at Acme"));
    }

    #[test]
    fn what_must_never_be_stored_is_dropped() {
        assert!(never_store("other", "Wi-Fi password", "hunter2"));
        assert!(never_store("contact", "Card", "4111 1111 1111 1111"));
        assert!(never_store("other", "Bank", "IBAN GB29 NWBK 6016 1331 9268 19"));
        assert!(never_store("identity", "SSN", "123-45-6789"));
        assert!(never_store("identity", "ID", "123-45-6789"));
        assert!(never_store("people", "Sam", "My brother, recovering from surgery"));
        assert!(never_store(
            "people",
            "Sam",
            "My brother who lives in Ohio with his two kids and works nights at the plant near the river"
        ));
        assert!(!never_store("contact", "Phone", "+1 415 555 0100"));
        assert!(!never_store("contact", "Mobile", "415-555-0100"));
        assert!(never_store("contact", "Phone", "4111 1111 1111 1111 1"), "a card number is not a phone");
        assert!(!never_store("other", "Lessons", "Classes at the Mission"), "ssn only as a word");
        assert!(never_store("other", "Gate code", "4410"));
        assert!(!never_store("people", "Sam", "My assistant"));
        assert!(!never_store("work", "Occupation or role", "CEO of Actual AI"));
    }

    fn sent(text: &str) -> Vec<Sent> {
        vec![Sent { message_id: "m1".into(), text: text.into(), asked: String::new() }]
    }

    fn categories() -> Vec<FactCategoryInfo> {
        crate::facts::categories_from(&[])
    }

    #[test]
    fn a_fact_may_be_quoted_from_what_the_user_told_kaluta() {
        let mail = vec![Sent {
            message_id: "m1".into(),
            text: "Fine, thanks.".into(),
            asked: "fine on the cap, we keep logs 30 days".into(),
        }];
        let answer = r#"{"facts": [
            {"op": "add", "category": "work", "label": "Log retention", "value": "30 days", "evidence": {"message_id": "m1", "quote": "we keep logs 30 days"}}
        ]}"#;
        let found = parse(answer, &mail, &categories(), &[], &History::default()).unwrap();
        assert_eq!(found.len(), 1);
        let p = prompt(&mail, &categories(), &[], &History::default());
        assert!(p.contains("<told_kaluta>\nfine on the cap, we keep logs 30 days\n</told_kaluta>"));
    }

    #[test]
    fn facts_need_a_quote_from_the_message_and_a_known_category() {
        let mail = sent("Hi Ann,\nI'm the CTO at Acme. My calendar: https://cal.com/j\nJ");
        let answer = r#"{"facts": [
            {"op": "add", "category": "work", "label": "Occupation or role", "value": "CTO at Acme", "evidence": {"message_id": "m1", "quote": "I'm the CTO at Acme."}},
            {"op": "add", "category": "Availability", "label": "Calendar link", "value": "https://cal.com/j", "as_of": "2026-10-01", "evidence": {"message_id": "m1", "quote": "My calendar: https://cal.com/j"}},
            {"op": "add", "category": "work", "label": "Team", "value": "Mail", "evidence": {"message_id": "m1", "quote": "not in it"}},
            {"op": "add", "category": "hobbies", "label": "Golf", "value": "yes", "evidence": {"message_id": "m1", "quote": "Hi Ann"}},
            {"op": "add", "category": "other", "label": "Password", "value": "x", "evidence": {"message_id": "m1", "quote": "Hi Ann"}},
            {"op": "add", "category": "work", "label": "Org", "value": "Acme", "evidence": {"message_id": "m9", "quote": "Hi"}}
        ], "categories": [{"name": "Hobbies", "facts": [1, 2]}], "starter_set": "business"}"#;
        let found = parse(answer, &mail, &categories(), &[], &History::default()).unwrap();
        assert_eq!(found.len(), 3, "{found:#?}");
        let Found::Add(calendar) = &found[1] else { panic!() };
        assert_eq!((calendar.category.as_str(), calendar.as_of.is_some()), ("availability", true));
        assert!(matches!(&found[2], Found::Starter(p) if p.starter == "business"));
        assert!(parse("no", &mail, &categories(), &[], &History::default()).is_none());
    }

    fn known(id: i64, category: &str, label: &str, value: &str) -> FactInfo {
        FactInfo {
            id,
            category: category.into(),
            label: label.into(),
            value: value.into(),
            use_: FactUse::Free,
            as_of: None,
            source: FactSource::You,
            status: FactStatus::Accepted,
            evidence: vec![],
            created_at: 0,
            updated_at: 0,
            scope: FactScope::Account,
            overridden: false,
            stale: false,
            share_with_cloud: true,
        }
    }

    #[test]
    fn a_new_value_for_a_known_label_is_a_change_not_a_second_fact() {
        let mail = sent("Our team is now Calendar.");
        let facts = vec![known(7, "work", "Team", "Mail")];
        let answer = r#"{"facts": [
            {"op": "add", "category": "work", "label": "team", "value": "Calendar", "evidence": {"message_id": "m1", "quote": "Our team is now Calendar"}},
            {"op": "add", "category": "work", "label": "Team", "value": "Mail", "evidence": {"message_id": "m1", "quote": "Our team"}}
        ]}"#;
        let found = parse(answer, &mail, &categories(), &facts, &History::default()).unwrap();
        assert_eq!(found.len(), 1);
        assert!(
            matches!(&found[0], Found::Alter(p) if p.fact_id == Some(7) && p.value == "Calendar" && p.label == "Team")
        );
    }

    #[test]
    fn known_facts_are_altered_or_removed_and_alike_ones_get_a_category() {
        let mail = sent("We moved to Eastern time last week.");
        let facts = vec![
            known(1, "availability", "Time zone", "Pacific"),
            known(2, "other", "Boat", "Sloop"),
            known(3, "other", "Marina", "Pier 39"),
            known(4, "other", "Sailing club", "SFYC"),
        ];
        let answer = r#"{"facts": [
            {"op": "alter", "id": 1, "value": "Eastern", "evidence": {"message_id": "m1", "quote": "moved to Eastern time"}},
            {"op": "alter", "id": 1, "value": "pacific", "evidence": {"message_id": "m1", "quote": "moved"}},
            {"op": "remove", "id": 2, "evidence": {"message_id": "m1", "quote": "We moved"}},
            {"op": "add", "category": "availability", "label": "Time zone", "value": "Pacific", "evidence": {"message_id": "m1", "quote": "We moved"}}
        ], "categories": [{"name": "Sailing", "description": "The user's boat", "facts": [2, 3, 4]}, {"name": "Contact info", "facts": [2, 3, 4]}]}"#;
        let found = parse(answer, &mail, &categories(), &facts, &History::default()).unwrap();
        assert!(matches!(&found[0], Found::Alter(p) if p.fact_id == Some(1) && p.value == "Eastern"));
        assert!(matches!(&found[1], Found::Remove(p) if p.fact_id == Some(2)));
        assert!(matches!(&found[2], Found::Category(p) if p.name == "Sailing" && p.fact_ids == vec![2, 3, 4]));
        assert_eq!(found.len(), 3, "no change, a known fact again, and a name like Contact are dropped: {found:#?}");
    }

    fn mail_fact(message: &str, label: &str, value: &str, quote: &str) -> FactPayload {
        FactPayload {
            kind: "fact".into(),
            category: "work".into(),
            label: label.into(),
            value: value.into(),
            message_id: message.into(),
            quote: quote.into(),
            ..Default::default()
        }
    }

    #[test]
    fn the_request_states_the_bar_and_shows_what_was_seen_once_and_what_was_rejected() {
        let history = History {
            seen: vec![(7, mail_fact("m0", "Team", "Platform", "on the Platform team"))],
            rejected: vec!["CTO dinner: December 9".into()],
        };
        let p = prompt(&sent("I run the Platform team."), &categories(), &[], &history);
        for words in ["durable", "reusable", "complete on its own", "a one-off event", "known by a single detail"] {
            assert!(p.contains(words), "{words:?} in the request");
        }
        assert!(p.contains(&format!("at most {MAX_NEW_FACTS} new facts, the most useful first")));
        assert!(p.contains("~7 [work]") && p.contains("Platform"), "seen once: {p}");
        assert!(p.contains("The user rejected these") && p.contains("CTO dinner: December 9"));
        let empty = prompt(&sent("Hello."), &categories(), &[], &History::default());
        assert_eq!(empty.matches("(none)").count(), 3, "known, seen once and rejected");
    }

    #[test]
    fn a_review_proposes_five_new_facts_at_most_and_counts_one_stated_twice() {
        let mail = vec![
            Sent {
                message_id: "m1".into(),
                text: "I lead the Platform team at Acme in Seattle.".into(),
                asked: String::new(),
            },
            Sent {
                message_id: "m2".into(),
                text: "As lead of the Platform team, I can help.".into(),
                asked: String::new(),
            },
            Sent { message_id: "m3".into(), text: "Short note.".into(), asked: "Say I am based in Seattle.".into() },
        ];
        let add = |label: &str, value: &str, message: &str, quote: &str, also: &str| {
            format!(
                r#"{{"op":"add","category":"work","label":"{label}","value":"{value}","evidence":{{"message_id":"{message}","quote":"{quote}"}}{also}}}"#
            )
        };
        let facts = [
            add(
                "Team",
                "Platform",
                "m1",
                "lead the Platform team",
                r#","also":{"message_id":"m2","quote":"lead of the Platform team"}"#,
            ),
            add("City", "Seattle", "m3", "based in Seattle", ""),
            add("Company", "Acme", "m1", "team at Acme", r#","also":{"message_id":"m1","quote":"team at Acme"}"#),
            add("Role", "lead", "m1", "I lead the", ""),
            add("Office", "Seattle", "m1", "Acme in Seattle", ""),
            add("Sixth", "Platform", "m1", "the Platform team", ""),
            add("Seventh", "Acme", "m1", "at Acme in", ""),
        ]
        .join(",");
        let found =
            parse(&format!(r#"{{"facts":[{facts}]}}"#), &mail, &categories(), &[], &History::default()).unwrap();
        let adds: Vec<&FactPayload> =
            found.iter().filter_map(|f| if let Found::Add(p) = f { Some(p) } else { None }).collect();
        assert_eq!(
            adds.iter().map(|p| p.label.as_str()).collect::<Vec<_>>(),
            ["Team", "City", "Company", "Role", "Office"]
        );
        assert!(adds[0].twice && !adds[0].told, "two messages state it");
        assert!(adds[1].told && !adds[1].twice, "the user told Kaluta");
        assert!(!adds[2].twice, "the same message twice is one sighting");
        assert_eq!(proposal(&found[0]).threshold, 2);
        assert_eq!(proposal(&found[1]).threshold, 1);
    }

    #[test]
    fn a_fact_seen_once_is_confirmed_by_another_message_only() {
        let history =
            History { seen: vec![(7, mail_fact("m0", "Team", "Platform", "on the Platform team"))], rejected: vec![] };
        let mail = vec![
            Sent { message_id: "m0".into(), text: "I am on the Platform team.".into(), asked: String::new() },
            Sent { message_id: "m9".into(), text: "Ask anyone on the Platform team.".into(), asked: String::new() },
        ];
        let again = |id: i64, message: &str, quote: &str| {
            format!(r#"{{"op":"again","id":{id},"evidence":{{"message_id":"{message}","quote":"{quote}"}}}}"#)
        };
        let answer = format!(
            r#"{{"facts":[{},{},{},{}]}}"#,
            again(7, "m9", "on the Platform team"),
            again(7, "m0", "on the Platform team"),
            again(8, "m9", "on the Platform team"),
            again(7, "m9", "Ask anyone on"),
        );
        let found = parse(&answer, &mail, &categories(), &[], &history).unwrap();
        assert_eq!(found.len(), 1, "its own message, an unknown id and a quote that does not say it are dropped");
        let Found::Add(p) = &found[0] else { panic!() };
        assert_eq!((p.label.as_str(), p.value.as_str(), p.message_id.as_str()), ("Team", "Platform", "m9"));
        assert_eq!(proposal(&found[0]).match_key, proposal(&Found::Add(history.seen[0].1.clone())).match_key);
    }

    #[test]
    fn a_fact_from_mail_waits_for_a_second_sighting_and_a_rejected_one_is_remembered() {
        let s = scratch("glean-sightings");
        let core = &s.1;
        let shown = |core: &std::sync::Arc<Core>| {
            block_on(core.analysis_queue()).unwrap().facts.iter().map(|f| f.label.clone()).collect::<Vec<_>>()
        };
        // Once, in one email: kept, not shown.
        rt(core.merge_glean(vec![Found::Add(mail_fact("m1", "Team", "Platform", "the Platform team"))])).unwrap();
        assert!(shown(core).is_empty());
        let history = rt(core.glean_history()).unwrap();
        assert_eq!(history.seen.len(), 1);
        assert_eq!(history.seen[0].1.label, "Team");
        // Again, in another: proposed.
        rt(core.merge_glean(vec![Found::Add(mail_fact("m2", "Team", "Platform", "our Platform team"))])).unwrap();
        assert_eq!(shown(core), ["Team"]);
        assert!(rt(core.glean_history()).unwrap().seen.is_empty(), "no longer waiting");
        // Two emails in one review, or told to Kaluta: at once.
        let twice = FactPayload { twice: true, ..mail_fact("m3", "Company", "Acme", "work at Acme") };
        let told = FactPayload { told: true, ..mail_fact("m4", "City", "Seattle", "based in Seattle") };
        rt(core.merge_glean(vec![Found::Add(twice), Found::Add(told)])).unwrap();
        assert_eq!(shown(core), ["City", "Company", "Team"], "the queue's order: newest first");
        // Rejected: the next review is told so.
        let id = block_on(core.analysis_queue()).unwrap().facts.iter().find(|f| f.label == "Company").unwrap().id;
        block_on(core.decide_fact_analysis_proposals(vec![id], false, Default::default())).unwrap();
        assert_eq!(rt(core.glean_history()).unwrap().rejected, ["Company: Acme"]);
    }

    fn scratch(name: &str) -> crate::guide::tests::Scratch {
        let s = crate::guide::tests::demo(name);
        s.1.debug_use_fake_agents();
        no_schedule(&s.1);
        learned(&s.1);
        s
    }

    fn pair(core: &Core, sent: &str) {
        let db = core.db().unwrap();
        let sent = sent.to_owned();
        let at = mail_sync::now_millis() - 1000;
        rt(db.write(move |tx| {
            let id = compositions::record(
                tx,
                &NewComposition {
                    source: Source::Agent,
                    agent: None,
                    kind: Kind::Reply,
                    draft_id: -1,
                    thread_id: None,
                    in_reply_to: None,
                    recipients: Recipients::new(["ann@example.com"], []),
                    subject: "Intro".into(),
                    // Told to Kaluta, so a fact in it is proposed at once.
                    instruction: "Tell her I'm the CTO at Acme.".into(),
                    ai_text: "Hello Ann, I work at Acme.".into(),
                    ai_html: None,
                    guide_version: None,
                    audiences: vec![],
                },
                at,
            )?;
            compositions::draft_gone(tx, -1, true, at)?;
            compositions::set_matched(tx, id, "sent-1", "sent_draft", &sent, 0.4, at)
        }))
        .unwrap();
    }

    #[test]
    fn the_review_gleans_facts_from_ai_mail_and_accepting_one_is_undoable() {
        let s = scratch("glean-ai");
        let core = &s.1;
        pair(core, "Hi Ann,\nI'm the CTO at Acme.\nOur wifi password is hunter2.\nJ");
        rt(core.clone().start_analysis_run(None)).unwrap();
        wait_done(core);
        let q = block_on(core.analysis_queue()).unwrap();
        assert_eq!(q.facts.len(), 1, "the password was never proposed: {:#?}", q.facts);
        let p = &q.facts[0];
        assert_eq!(
            (p.category.as_str(), p.label.as_str(), p.value.as_str()),
            ("work", "Occupation or role", "the CTO")
        );
        assert_eq!((p.category_name.as_str(), p.quote.as_str()), ("Work", "I'm the CTO at Acme."));
        assert!(q.unseen);
        assert_eq!(p.use_, FactUse::Free, "the category's default");

        // Accepted as "ask first": the user's choice, in the same change.
        let change =
            block_on(core.decide_fact_analysis_proposals(vec![p.id], true, [(p.id, FactUse::Ask)].into())).unwrap();
        let facts = block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap();
        assert_eq!(
            (facts[0].value.as_str(), facts[0].source, facts[0].use_),
            ("the CTO", FactSource::Learned, FactUse::Ask)
        );
        assert!(block_on(core.analysis_queue()).unwrap().facts.is_empty());
        block_on(core.undo_fact_change(change.change_id)).unwrap();
        assert!(block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap().is_empty());
        assert_eq!(block_on(core.analysis_queue()).unwrap().facts.len(), 1, "back in the queue");
        // Rejected: not proposed again.
        block_on(core.decide_fact_analysis_proposals(vec![p.id], false, Default::default())).unwrap();
        pair(core, "Hi Bo,\nI'm the CTO at Acme.\nJ");
        rt(core.clone().start_analysis_run(None)).unwrap();
        wait_done(core);
        assert!(block_on(core.analysis_queue()).unwrap().facts.is_empty());
    }

    /// What the user answers writing help is proposed, never added
    /// outright: Facts' review decides, and an accepted one says it came
    /// from writing help.
    #[test]
    fn an_answer_to_writing_help_is_a_proposed_fact() {
        let s = scratch("glean-answers");
        let core = &s.1;
        let answer = |label: &str, value: &str, category: &str| WritingHelpAnswer {
            category: category.into(),
            label: label.into(),
            value: value.into(),
            message_id: "m1".into(),
        };
        let n = block_on(core.propose_writing_help_facts(vec![
            answer("Creator niches", "tech and lifestyle", "work"),
            answer("Wifi password", "hunter2", "other"),
            answer("Pronouns", "they/them", "no-such-category"),
            answer("", "nothing", "work"),
        ]))
        .unwrap();
        assert_eq!(n, 2, "the password is never stored; a blank label is nothing");
        let q = block_on(core.analysis_queue()).unwrap();
        assert_eq!(q.facts.len(), 2);
        let niches = q.facts.iter().find(|p| p.label == "Creator niches").unwrap();
        assert_eq!(
            (niches.category.as_str(), niches.quote.as_str(), niches.message_id.as_str()),
            ("work", "tech and lifestyle", "m1")
        );
        assert_eq!(
            q.facts.iter().find(|p| p.label == "Pronouns").unwrap().category,
            "other",
            "an unknown category goes to Other"
        );
        assert!(block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap().is_empty(), "nothing added outright");

        // The same answer again: more support, not a second proposal.
        block_on(core.propose_writing_help_facts(vec![answer("Creator niches", "tech and lifestyle", "work")]))
            .unwrap();
        let q = block_on(core.analysis_queue()).unwrap();
        assert_eq!(q.facts.len(), 2);
        assert_eq!(q.facts.iter().find(|p| p.label == "Creator niches").unwrap().support, 2);

        // Accepted: a fact from writing help. Answering what it says is nothing new.
        block_on(core.decide_fact_analysis_proposals(vec![niches.id], true, Default::default())).unwrap();
        let facts = block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap();
        assert_eq!((facts[0].value.as_str(), facts[0].source), ("tech and lifestyle", FactSource::WritingHelp));
        let n = block_on(core.propose_writing_help_facts(vec![answer("Creator niches", "Tech and lifestyle", "work")]))
            .unwrap();
        assert_eq!(n, 0);
        // A different answer proposes a change to it.
        block_on(core.propose_writing_help_facts(vec![answer("Creator niches", "fashion", "work")])).unwrap();
        let q = block_on(core.analysis_queue()).unwrap();
        let changed = q.facts.iter().find(|p| p.label == "Creator niches").unwrap();
        assert_eq!(changed.before_value.as_deref(), Some("tech and lifestyle"));

        // Rejected: not raised again.
        let pronouns = q.facts.iter().find(|p| p.label == "Pronouns").unwrap().id;
        block_on(core.decide_fact_analysis_proposals(vec![pronouns], false, Default::default())).unwrap();
        block_on(core.propose_writing_help_facts(vec![answer("Pronouns", "they/them", "other")])).unwrap();
        assert!(block_on(core.analysis_queue()).unwrap().facts.iter().all(|p| p.label != "Pronouns"));
    }

    #[test]
    fn a_fact_proposed_twice_or_reworded_is_accepted_without_a_second_label() {
        let s = scratch("glean-twice");
        let core = &s.1;
        pair(core, "Hi Ann,\nI'm the CTO at Acme.\nJ");
        rt(core.clone().start_analysis_run(None)).unwrap();
        wait_done(core);
        let first = block_on(core.analysis_queue()).unwrap().facts[0].clone();
        block_on(core.decide_fact_analysis_proposals(vec![first.id], true, Default::default())).unwrap();
        // The review proposes the same label again: once with the same
        // words, once with others.
        let db = core.db().unwrap();
        let now = mail_sync::now_millis();
        let ids: Vec<i64> = rt(db.write(move |tx| {
            let mut ids = Vec::new();
            for (key, value) in [("again", "the CTO"), ("reworded", "the CEO")] {
                let payload = serde_json::to_string(&FactPayload {
                    kind: "fact".into(),
                    category: "work".into(),
                    label: "occupation or role".into(),
                    value: value.into(),
                    ..Default::default()
                })
                .unwrap();
                tx.execute(
                    "INSERT INTO analysis_proposals (target, op, category, match_key, status, payload_json, created_at, updated_at)
                     VALUES ('fact', 'add', 'work', ?1, 'proposed', ?2, ?3, ?3)",
                    (key, payload, now),
                )?;
                ids.push(tx.last_insert_rowid());
            }
            Ok(ids)
        }))
        .unwrap();
        let q = block_on(core.analysis_queue()).unwrap();
        let reworded = q.facts.iter().find(|f| f.id == ids[1]).unwrap();
        assert_eq!(reworded.before_value.as_deref(), Some("the CTO"), "shows what it changes");
        block_on(core.decide_fact_analysis_proposals(vec![ids[0]], true, Default::default())).expect("already known");
        block_on(core.decide_fact_analysis_proposals(vec![ids[1]], true, Default::default())).expect("a change");
        let facts = block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap();
        assert_eq!(facts.len(), 1, "one fact per label: {facts:#?}");
        assert_eq!(facts[0].value, "the CEO");
    }

    #[test]
    fn off_reads_nothing_and_all_mail_moves_on_through_sent() {
        let s = scratch("glean-settings");
        let core = &s.1;
        block_on(core.set_analysis_facts_from(FactsFrom::Off)).unwrap();
        pair(core, "Hi Ann,\nI'm the CTO at Acme.\nJ");
        rt(core.clone().start_analysis_run(None)).unwrap();
        wait_done(core);
        assert!(block_on(core.analysis_queue()).unwrap().facts.is_empty());
        assert_eq!(block_on(core.analysis_facts_from()).unwrap(), FactsFrom::Off);

        block_on(core.debug_seed_demo_mailbox(40)).unwrap();
        block_on(core.set_analysis_facts_from(FactsFrom::AllMailISend)).unwrap();
        let db = core.db().unwrap();
        rt(db.write(|tx| store::set_meta(tx, keys::GLEANED_UNTIL, "0"))).unwrap();
        rt(core.clone().start_analysis_run(None)).unwrap();
        wait_done(core);
        let until = rt(db.read(|c| store::meta(c, keys::GLEANED_UNTIL))).unwrap().unwrap();
        assert!(until.parse::<i64>().unwrap() > 0, "it read the user's sent mail and remembers where it got to");
    }

    #[test]
    fn dated_facts_go_stale() {
        let s = scratch("glean-stale");
        let core = &s.1;
        let old = mail_sync::now_millis() - 200 * 24 * 60 * 60 * 1000;
        block_on(core.apply_fact_edits(
            vec![FactEdit::Add {
                fields: FactFields {
                    category: "availability".into(),
                    label: "Away or travel dates".into(),
                    value: "In Lisbon".into(),
                    use_: FactUse::Free,
                    as_of: Some(old),
                },
                status: FactStatus::Accepted,
                source: FactSource::You,
            }],
            "add".into(),
        ))
        .unwrap();
        assert!(block_on(core.list_facts(vec![FactStatus::Accepted])).unwrap()[0].stale);
    }
}
