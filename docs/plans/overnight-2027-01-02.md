# Overnight 2027-01-02: the remaining issues

Asked for on 2027-01-02: work through every issue that is ready, on
branch `overnight-2027-01-02` (cut from `main` at `dc5b28b`), pushing
after each closed issue and never to `main`. Checks run on the build
Mac (`scripts/remote-gate.sh`, `scripts/remote-shots.sh`); every test
is against the fakes and the demo account.

## Order

1. P1 bugs: `oagc-7cen` (the app ended on switching to an agent
   mailbox), `oagc-8ssu` (what is left of the sign-in notice).
2. Campaigns: `oagc-kscm.10` (rename, end, remove), `oagc-kscm.11`
   (Kaluta proposes a reply's state).
3. P2 bugs: `oagc-1310`, `oagc-kxzi`, `oagc-pvvo`, `oagc-qka0`,
   `oagc-mixp`, `oagc-n3m3.2`, `oagc-9jef`.
4. Contacts: `oagc-7cgk.8`, `.15`, then `.9`, `.10`, `.17`, `.11`.
5. P3: `oagc-emif` and `oagc-59o9` (one flaky test, filed twice),
   `oagc-gcca`, `oagc-hthv`, `oagc-2x9g`, `oagc-nq0b`, `oagc-bvf2`,
   `oagc-k6o8.23`, `oagc-n3m3.4`, `oagc-0y3a.16`, `.11`, `.13`, `.14`,
   `oagc-kscm.15`, `.14`, `.13`, `.12`, `oagc-gmn7.9`.

## Not built tonight, and why

- `oagc-qtt`, and `oagc-0c8` and `oagc-7la` behind it: the release
  pipeline needs the maintainer's Developer ID certificate and notary
  profile.
- `oagc-uys.7`, and `oagc-zq3.1` behind it: needs an App ID and a
  provisioning profile from the maintainer first.
- `oagc-gmn7.8`: who runs a hosted rules server, and where, is not
  decided.
- `oagc-n3m3.3`: a question for the maintainer, not a task.
- `oagc-m2aw`, `oagc-sadi`, `oagc-vyfp`: each was left in stage A as
  "needs a design before code". A design is the maintainer's to
  accept; if time is left, a proposal is written here and nothing is
  built.

## Log

Each issue gets an entry here when it is closed or set down: what was
done, what was checked, what is left.
