//! SQLite mail store: schema, migrations, queries, full-text search
//! (spec §6). The store is the only writer of the database; every write
//! that changes messages also maintains the denormalized thread data and
//! search index in the same transaction.

pub mod agents;
pub mod analysis;
pub mod briefs;
pub mod calendar;
pub mod campaign_followups;
pub mod campaign_queue;
pub mod campaign_start;
pub mod campaigns;
pub mod cleanup;
pub mod cloud_reports;
pub mod compositions;
pub mod consistency;
pub mod contact_facts;
pub mod contact_learn;
pub mod contact_page;
mod db;
pub mod demo;
pub mod demo_campaigns;
pub mod demo_contacts;
pub mod demo_figures;
pub mod demo_forwarding;
pub mod demo_long;
pub mod demo_workflows;
pub mod drafts;
pub mod embeddings;
mod error;
pub mod facts;
pub mod figures;
pub mod followups;
pub mod forward_rules;
pub mod guide;
pub mod outbox;
pub mod priority;
pub mod queue;
pub mod read;
pub mod reading;
pub mod reminders;
pub mod routine_proposals;
pub mod routines;
pub mod scheduled;
pub mod search;
pub mod snippets;
pub mod tasks;
pub mod triage_outcomes;
pub mod undo;
pub mod waiting;
pub mod watches;
pub mod workflows;
mod write;

pub use db::{Db, READER_COUNT, schema_version};
pub use error::{StoreError, StoreResult};
pub use read::ThreadPage;
/// The writer's transaction, for callers that compose store functions in one.
pub use rusqlite::{Connection, Transaction};
pub use write::{
    ARCHIVE_LABEL, IncomingAttachment, IncomingMessage, LOCAL_PREFIX, MailWriter, MailboxChange, StoredLabels,
    ThreadChanges,
};
