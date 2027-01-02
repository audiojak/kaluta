-- What a message's own headers say of a machine having sent it (spec
-- §14.13, ADR 0027 line 6): 'bounce' (a delivery status report), 'reply'
-- (an automatic reply: away, out of office) or 'no'. NULL (mail synced
-- before this, imported and agent mailboxes) reads as not known, and the
-- sender and subject decide as before. Not backfilled.
ALTER TABLE messages ADD COLUMN automatic TEXT CHECK (automatic IN ('bounce', 'reply', 'no'));
