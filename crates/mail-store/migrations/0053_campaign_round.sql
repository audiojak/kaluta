-- The campaign round (ADR 0027, spec §14.17, step C5). A person is owed
-- an answer when they wrote after the user last wrote to them or dealt
-- with them in a round; `handled_at` is when a round last dealt with
-- them without the user writing.
ALTER TABLE campaign_members ADD COLUMN handled_at INTEGER;
ALTER TABLE campaign_members ADD COLUMN owed INTEGER NOT NULL DEFAULT 0;
UPDATE campaign_members SET owed = 1 WHERE state = 'to_answer';

-- The round is a workflow kind. SQLite cannot change a CHECK in place, so
-- the sets are copied into a table that allows it, their decisions with
-- them (copied first: dropping the old sets would cascade to them).
CREATE TABLE workflow_sets_new (
  id          INTEGER PRIMARY KEY,
  kind        TEXT NOT NULL
              CHECK (kind IN ('triage', 'replies', 'tasks', 'waiting', 'reading', 'agents', 'teach', 'followups',
                              'campaign')),
  day         TEXT NOT NULL,
  items_json  TEXT NOT NULL,
  started_at  INTEGER NOT NULL,
  finished_at INTEGER,
  groups_json TEXT
);
INSERT INTO workflow_sets_new (id, kind, day, items_json, started_at, finished_at, groups_json)
  SELECT id, kind, day, items_json, started_at, finished_at, groups_json FROM workflow_sets;
CREATE TABLE workflow_decisions_new (
  set_id     INTEGER NOT NULL REFERENCES workflow_sets_new (id) ON DELETE CASCADE,
  item       TEXT NOT NULL,
  decision   TEXT NOT NULL,
  decided_at INTEGER NOT NULL,
  millis     INTEGER NOT NULL,
  PRIMARY KEY (set_id, item)
) WITHOUT ROWID;
INSERT INTO workflow_decisions_new (set_id, item, decision, decided_at, millis)
  SELECT set_id, item, decision, decided_at, millis FROM workflow_decisions;
DROP TABLE workflow_decisions;
DROP TABLE workflow_sets;
ALTER TABLE workflow_sets_new RENAME TO workflow_sets;
ALTER TABLE workflow_decisions_new RENAME TO workflow_decisions;
CREATE INDEX workflow_sets_by_day ON workflow_sets (day, kind);
CREATE INDEX workflow_decisions_by_time ON workflow_decisions (decided_at);
