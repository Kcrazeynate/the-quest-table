# Party (table) rename — clone rehearsal report

Nathan's directive 2026-12-10 ~22:54 PT. Status: **server rehearsed
on the clone, app change built and staged, NOTHING run on
production, app NOT deployed.** Waiting on Nathan's Go.

## Why an RPC (design note)

The campaign rename is a direct `campaigns` update under the
"Owner update" RLS policy. Parties have no client update path at
all: `parties` is SELECT-only for clients ("Party members read")
and every party write goes through a SECURITY DEFINER RPC
(create_party, transfer_party_dm, leave_party, ...). So the party
equivalent is a new RPC in that family, `rename_party`, gated on
`public.is_party_dm(p_party_id)` — the exact gate transfer_party_dm
uses. No RLS change.

## The migration

`~/workspace/dnd-hub/migrations/rename-party.sql` — one function:

- `public.rename_party(p_party_id uuid, p_name text) returns boolean`,
  SECURITY DEFINER, `set search_path = ''`, house-style header.
- Checks, in order: signed in (`auth.uid()` null → "rename_party
  requires a signed-in user."); caller is the table's DM
  (`is_party_dm` false → "Only the party DM can rename the party.");
  name trimmed, blank → "Give the party a name." (create_party's own
  message); over 60 chars → "Party names are limited to 60
  characters." (60 = the app's longest name-field cap, the DM
  animation name input; every real table name is far under it).
- `update public.parties set name = ...`; revoke execute from
  public/anon, grant to authenticated — the party RPC family pattern.
- Idempotent (create or replace): applied twice on the clone, both
  runs clean.

## Clone rehearsal evidence (project yenjnwgshqattyxbsnra)

Actors were simulated by setting `request.jwt.claims` per
transaction (probe first proved `auth.uid()` + `is_party_dm`
respond to it). Fixtures: "Scratch Table Two"
(00b6b18c-4eeb-47df-a3ba-61cd2a1519ba; DM 77fcb763…, player
1a8fe25e…) and "Scratch Table One" (8d4d720c-41a4-4876-b1fe-25ce9ce0ffe4).

Rejections (all in one transaction; both party names verified
unchanged afterwards):

| Case | Result |
|---|---|
| Non-DM member renames own table | ERR: Only the party DM can rename the party. |
| DM of another table (Nathan), not a member | ERR: Only the party DM can rename the party. |
| DM of other tables, but a *player* member here (28a5dc82…) | ERR: Only the party DM can rename the party. |
| Real DM, whitespace-only name | ERR: Give the party a name. |
| Real DM, null name | ERR: Give the party a name. |
| Real DM, 61-char name | ERR: Party names are limited to 60 characters. |
| Signed out (no sub claim) | ERR: rename_party requires a signed-in user. |
| Real DM, nonexistent party id | ERR: Only the party DM can rename the party. |

Success (committed, then read back in a separate request):
- Exactly-60-char name accepted; padded name
  `'  Scratch Table Two (Renamed)  '` stored trimmed as
  "Scratch Table Two (Renamed)" (27 chars) on the fresh read.
- Grants verified: `has_function_privilege` — authenticated
  execute = true, anon = false.
- Clone restored afterwards: the fixture is back to
  "Scratch Table Two" (restored through the RPC itself).

Visibility: nothing caches the party name. The app reads
`parties.name` on every load (Parties cards, Profile → Tables);
the push senders fetch `parties.name` fresh from REST on every
run (`~/workspace/dnd-hub-push/push-common.js`, watchedCampaigns),
so push naming follows a rename with no sender change.

## The app change (staged, NOT in the tree, NOT deployed)

Staged here so tonight's concurrent deploys cannot carry it live
before the production SQL exists:

- `app.js` — the full staged file (base = tree app.js md5
  f47730df…; staged md5 c9b8cfc9…), `node --check` clean.
- `party-rename.patch` — the same change as a unified diff;
  verified to apply cleanly to the current tree app.js and
  reproduce the staged file byte-for-byte.
- `harness.js` — **18/18 pass**, extracting the shipped snippets
  verbatim: DM card renders the prefilled field + "Rename table"
  button + note (maxlength 60); player card renders nothing;
  blank/same-name short-circuit with the campaign rename's own
  messages and no RPC; success calls `rename_party` with the
  trimmed name, updates the in-memory party, reloads the section
  once, and lands "Table name saved." in the fresh note; a server
  rejection surfaces the server's message; a missing-RPC error
  points at migrations/rename-party.sql.

UX placement: on the Campaign Settings → Parties card, DM only
(the same `p.role === "dm"` gate as Transfer DM on that card),
directly under the Join code line and above Copy invite link:
a "Table name" label, the prefilled input, a "Rename table"
button, and a hint note — the campaign rename's field + button +
note pattern and messages ("Give the party a name." / "That is
already the table name." / "Table name saved."). One deliberate
deviation: the missing-function note names rename-party.sql
instead of reusing PARTY_UNAVAILABLE, which points at
phase4-parties.sql and would send Nathan to the wrong file.

## Production steps when Nathan says Go

1. Run `~/workspace/dnd-hub/migrations/rename-party.sql` in the
   production SQL editor (one chunk; expect "Success. No rows
   returned"). Nathan runs production SQL himself, per the gate.
2. Apply `party-rename.patch` to the then-current tree app.js
   (re-check it still applies cleanly; the hunks touch only
   loadPartiesSection and add renamePartyFlow beside
   transferPartyDmFlow), bump the version + version-log entry,
   deploy via upload_hub.py, live-verify byte-for-byte.
3. Nathan's re-check: as DM, Campaign Settings → Parties → the
   couples table card shows the Table name field; rename "new
   test" (or any table) and confirm the new name on the Parties
   card and in Profile → Tables; as a player on a table, no
   rename control appears.
