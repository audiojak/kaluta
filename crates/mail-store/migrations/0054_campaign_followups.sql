-- A campaign's follow-ups (ADR 0027 lines 1, 2, 4 and 5; spec §14.17,
-- step C6): at most two steps, to people with no answer yet. A follow-up
-- is reviewed before anyone is queued: its shared text approved, at least
-- five whole drafts read, every per-person part shown.
CREATE TABLE campaign_followups (
  id             INTEGER PRIMARY KEY,
  campaign_id    INTEGER NOT NULL REFERENCES campaigns (id) ON DELETE CASCADE,
  -- 1 or 2: which follow-up of the campaign.
  step           INTEGER NOT NULL CHECK (step IN (1, 2)),
  -- The shared text; `{name}` stands for each person's name.
  body           TEXT NOT NULL,
  -- The review: the text approved, the per-person parts shown, and, once
  -- complete, its people queued.
  approved_at    INTEGER,
  parts_shown_at INTEGER,
  queued_at      INTEGER,
  created_at     INTEGER NOT NULL,
  UNIQUE (campaign_id, step)
);

-- One row a person a follow-up would go to.
CREATE TABLE campaign_followup_people (
  followup_id INTEGER NOT NULL REFERENCES campaign_followups (id) ON DELETE CASCADE,
  email       TEXT NOT NULL COLLATE NOCASE,
  -- Their part: the name the text greets them by (from the conversation
  -- or their contact; empty when unknown, and then left out) and a line
  -- of their own, written by the user.
  name_part   TEXT NOT NULL DEFAULT '',
  line        TEXT NOT NULL DEFAULT '',
  -- The whole draft as the user edited it, in place of the shared text.
  body        TEXT,
  -- When the user read their whole draft.
  read_at     INTEGER,
  -- Struck from this follow-up by the user.
  left_out    INTEGER NOT NULL DEFAULT 0,
  -- What became of it: NULL until tried; `sent`; not sent, and why:
  -- `answered` (by any route), `bounced`, `away`, `stopped` (they asked
  -- not to be written to), `written` (this campaign already wrote this
  -- step to them); `unchecked` (the check before sending could not be
  -- made, so nothing was sent).
  outcome     TEXT CHECK (outcome IN ('sent', 'answered', 'bounced', 'away', 'stopped', 'written', 'unchecked')),
  outcome_at  INTEGER,
  -- The draft it was sent as, set before it is handed to the outbox.
  draft_id    INTEGER,
  PRIMARY KEY (followup_id, email)
) WITHOUT ROWID;

-- When the campaign's latest message to a person went (the first, or a
-- follow-up): what "no answer in five days" counts from.
ALTER TABLE campaign_members ADD COLUMN step_at INTEGER;
UPDATE campaign_members SET step_at = sent_at;
