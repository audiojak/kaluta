-- Figures over time (ADR 0029): one row per day the app was opened,
-- written once, at the first look of a later day. Counts and durations
-- only: no message text, subject or address. A day the app was not
-- opened has no row and is never filled in by estimate.
CREATE TABLE daily_figures (
  -- The local day, `YYYY-MM-DD`.
  day              TEXT PRIMARY KEY,
  -- Today's estimate as it stood at the day's first look.
  estimate_secs    INTEGER NOT NULL,
  -- What the day's workflow decisions took.
  spent_secs       INTEGER NOT NULL,
  -- Emails that arrived during the day.
  arrived          INTEGER NOT NULL,
  -- Emails that left the Inbox during the day, worked out from its
  -- change (so clearing done in another mail client counts): approximate.
  cleared          INTEGER NOT NULL,
  -- Emails in the Inbox at the day's first look.
  carried          INTEGER NOT NULL,
  -- Replies owed at the day's first look, and the age of the oldest.
  owed             INTEGER NOT NULL,
  oldest_owed_secs INTEGER,
  -- Conversations waiting on others at the day's first look.
  waiting          INTEGER NOT NULL
) WITHOUT ROWID;
