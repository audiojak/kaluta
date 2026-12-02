-- What Kaluta suggested for a conversation in Triage and what the user
-- did with it (spec §14.13, amended 2026-12-01): one row per conversation
-- decided in a Triage set while it had a suggestion. A sender whose mail
-- the user keeps deciding the same way, against the suggestion, becomes a
-- proposed triage rule in Teach Kaluta.
CREATE TABLE triage_outcomes (
  thread_id TEXT PRIMARY KEY,
  -- Who the conversation's latest received message is from, lowercased.
  sender    TEXT NOT NULL,
  subject   TEXT NOT NULL DEFAULT '',
  -- 'reply', 'task', 'archive' or 'leave', as triage_suggestions.kind.
  suggested TEXT NOT NULL,
  decided   TEXT NOT NULL,
  at        INTEGER NOT NULL
) WITHOUT ROWID;
CREATE INDEX triage_outcomes_by_sender ON triage_outcomes (sender, at);

-- A proposed change may now be a triage rule (op 'triage': its match key
-- is `triage:<kind>:<sender>`, and accepting it changes no routine). The
-- op is checked, so the table is made again.
CREATE TABLE routine_proposals_new (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  routine_id    TEXT,
  op            TEXT NOT NULL CHECK (op IN ('leave_alone', 'triage')),
  statement     TEXT NOT NULL,
  rule          TEXT NOT NULL,
  match_key     TEXT NOT NULL UNIQUE,
  status        TEXT NOT NULL CHECK (status IN ('proposed', 'accepted', 'rejected')),
  evidence_json TEXT NOT NULL DEFAULT '[]',
  created_at    INTEGER NOT NULL,
  updated_at    INTEGER NOT NULL,
  decided_at    INTEGER
);
INSERT INTO routine_proposals_new
  (id, routine_id, op, statement, rule, match_key, status, evidence_json, created_at, updated_at, decided_at)
  SELECT id, routine_id, op, statement, rule, match_key, status, evidence_json, created_at, updated_at, decided_at
  FROM routine_proposals;
DROP TABLE routine_proposals;
ALTER TABLE routine_proposals_new RENAME TO routine_proposals;
