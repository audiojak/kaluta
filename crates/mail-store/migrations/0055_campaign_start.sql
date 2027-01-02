-- Starting a campaign in Kaluta (ADR 0027 lines 4, 5, 7 and 10; spec
-- §14.17, step C8). The first message is reviewed and queued as the
-- follow-ups are, so it is step 0 of the same table, with a subject.
-- SQLite cannot change a CHECK in place, so the rows are copied into
-- tables that allow it (the people first: dropping the old follow-ups
-- would cascade to them).
CREATE TABLE campaign_followups_new (
  id             INTEGER PRIMARY KEY,
  campaign_id    INTEGER NOT NULL REFERENCES campaigns (id) ON DELETE CASCADE,
  -- 0: the campaign's first message; 1 or 2: which follow-up.
  step           INTEGER NOT NULL CHECK (step IN (0, 1, 2)),
  -- The first message's subject; a follow-up replies under its own.
  subject        TEXT NOT NULL DEFAULT '',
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
INSERT INTO campaign_followups_new (id, campaign_id, step, body, approved_at, parts_shown_at, queued_at, created_at)
  SELECT id, campaign_id, step, body, approved_at, parts_shown_at, queued_at, created_at FROM campaign_followups;

CREATE TABLE campaign_followup_people_new (
  followup_id INTEGER NOT NULL REFERENCES campaign_followups_new (id) ON DELETE CASCADE,
  email       TEXT NOT NULL COLLATE NOCASE,
  -- Their part: the name the text greets them by (from the conversation,
  -- their contact or the list they came in; empty when unknown, and then
  -- left out) and a line of their own, written by the user.
  name_part   TEXT NOT NULL DEFAULT '',
  line        TEXT NOT NULL DEFAULT '',
  -- The whole draft as the user edited it, in place of the shared text.
  body        TEXT,
  -- When the user read their whole draft.
  read_at     INTEGER,
  -- Struck from this step by the user.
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
INSERT INTO campaign_followup_people_new
  SELECT followup_id, email, name_part, line, body, read_at, left_out, outcome, outcome_at, draft_id
    FROM campaign_followup_people;
DROP TABLE campaign_followup_people;
DROP TABLE campaign_followups;
ALTER TABLE campaign_followups_new RENAME TO campaign_followups;
ALTER TABLE campaign_followup_people_new RENAME TO campaign_followup_people;

-- The campaign's own message to a person, by the id it was sent under:
-- the mail service gives the sent copy another id when it comes back, and
-- the person's conversation is found again by this one.
ALTER TABLE campaign_members ADD COLUMN rfc822_id TEXT;
-- Whether their conversation carries the campaign's label yet. A
-- conversation Kaluta started gets it once the mail service knows it.
ALTER TABLE campaign_members ADD COLUMN labelled INTEGER NOT NULL DEFAULT 0;
UPDATE campaign_members SET labelled = 1 WHERE thread_id IS NOT NULL;
