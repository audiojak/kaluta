-- A learning run Kaluta started by itself, weekly, over mail sent since
-- the last run (spec §14.9, amended 2026-12-01): the app does not ask
-- about its decisions when it finishes; they wait in Teach Kaluta.
ALTER TABLE guide_runs ADD COLUMN automatic INTEGER NOT NULL DEFAULT 0;
