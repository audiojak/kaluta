//! Plain mail domain types shared by every crate (spec §5).

mod ids;
mod model;
mod redacted;
mod time;

pub use ids::{AccountId, AttachmentId, DraftId, LabelId, MessageId, Millis, ThreadId};
pub use model::{
    Attachment, Automatic, Body, BodyState, Draft, EmailAddress, HiddenText, Label, LabelColor, LabelKind, ListHeaders,
    Mailbox, MailboxKind, Message, SenderAuth, ThreadSummary, system_labels,
};
pub use redacted::Redacted;
pub use time::{civil_from_days, iso8601_utc};
