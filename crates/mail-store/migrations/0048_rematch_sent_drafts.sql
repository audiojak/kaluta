-- AI drafts sent with a Message-ID waited only for a sent copy carrying
-- it, and were given up on after 14 days when the provider gave the copy
-- an id of its own (spec §14.10, amended 2026-12-01). They wait again:
-- the next review matches them by conversation or recipient, or gives up
-- on them again. A cloud agent's reports are matched by Message-ID only
-- and stay as they are.
UPDATE ai_compositions SET status = 'waiting'
 WHERE status = 'unmatched' AND rfc822_message_id IS NOT NULL
   AND (agent IS NULL OR agent NOT LIKE 'cloud:%');
