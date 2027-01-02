-- What Kaluta read a person's reply as (spec §14.17, `oagc-kscm.11`): the
-- state it proposes, in one line why, and the reply it was read from (the
-- provider's message id), so a later reply is read again. 'none': read,
-- with nothing to propose. A proposal of agreed, question or declined is
-- the person's state until the user gives one; asked_to_stop is only
-- ever shown, and set when the user confirms it (ADR 0027).
ALTER TABLE campaign_members ADD COLUMN proposed TEXT
  CHECK (proposed IN ('agreed', 'question', 'declined', 'asked_to_stop', 'none'));
ALTER TABLE campaign_members ADD COLUMN proposed_reason TEXT NOT NULL DEFAULT '';
ALTER TABLE campaign_members ADD COLUMN proposed_for TEXT;
