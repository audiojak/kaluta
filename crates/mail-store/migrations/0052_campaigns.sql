-- Campaigns (ADR 0027, spec §14.17): one ask to many people, each person
-- in one state. A campaign row and a membership row; the conversations
-- also carry a label the mail service can see (`label_id`).
CREATE TABLE campaigns (
  id         INTEGER PRIMARY KEY,
  name       TEXT NOT NULL,
  -- The aim in the user's words, and the count it is met at (if counted).
  aim        TEXT NOT NULL DEFAULT '',
  aim_count  INTEGER,
  -- `new`: a conversation with each person; `reply`: on each person's
  -- own earlier message.
  kind       TEXT NOT NULL DEFAULT 'new' CHECK (kind IN ('new', 'reply')),
  -- The message, at most two follow-up steps, and the rules said once.
  subject    TEXT NOT NULL DEFAULT '',
  body       TEXT NOT NULL DEFAULT '',
  steps_json TEXT NOT NULL DEFAULT '[]',
  rules_json TEXT NOT NULL DEFAULT '[]',
  -- The provider's id of the campaign's label, once made.
  label_id   TEXT,
  status     TEXT NOT NULL DEFAULT 'running' CHECK (status IN ('running', 'ended')),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- One row a person in a campaign: one state each.
CREATE TABLE campaign_members (
  campaign_id INTEGER NOT NULL REFERENCES campaigns (id) ON DELETE CASCADE,
  email       TEXT NOT NULL COLLATE NOCASE,
  name        TEXT NOT NULL DEFAULT '',
  -- The conversation it happened in and the campaign's last message to
  -- them there (provider ids); none before anything is sent.
  thread_id   TEXT,
  message_id  TEXT,
  state       TEXT NOT NULL CHECK (state IN (
                'not_sent', 'left_out', 'queued', 'delayed',
                'no_answer', 'bounced', 'away',
                'to_answer', 'answered',
                'agreed', 'question', 'declined', 'asked_to_stop')),
  -- The user set the state: what followed in the mail no longer changes it.
  by_user     INTEGER NOT NULL DEFAULT 0,
  -- 0 the first message, 1 and 2 the follow-ups.
  step        INTEGER NOT NULL DEFAULT 0,
  sent_at     INTEGER,
  state_at    INTEGER NOT NULL,
  -- Why they were left out, in the user's or Kaluta's words.
  note        TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (campaign_id, email)
) WITHOUT ROWID;
CREATE INDEX campaign_members_by_thread ON campaign_members (thread_id);

-- People who asked not to be written to: kept for the account, checked
-- by every campaign, set only when the user confirms it (ADR 0027 line 7).
CREATE TABLE asked_to_stop (
  email       TEXT PRIMARY KEY COLLATE NOCASE,
  at          INTEGER NOT NULL,
  -- The campaign it was said in, if it still exists.
  campaign_id INTEGER REFERENCES campaigns (id) ON DELETE SET NULL
) WITHOUT ROWID;
