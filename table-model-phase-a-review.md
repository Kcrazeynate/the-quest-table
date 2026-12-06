# Table Model Phase A — Review Note

## Revision after review (2026-12-05)

The review held Phase A as first written: it was not
behavior-neutral. Permissive party policies OR with the campaign
policies, so they would widen write access before the live writers
maintain `characters.party_id`, and the backfill only proves the
columns matched at migration time. Accepted and applied:

- Party-based RLS policies, the `block_party_move` guard, and the
  unique `(party_id, player)` index are deferred to Phase B, when
  writers are synchronized.
- Phase A is now a staging snapshot only: nullable column, FK, and
  backfill. `party_id` stays inert; Phase B reconciles it again
  before enabling party access or relying on party uniqueness.
- Orphan check is explicit (`campaign_id` non-null with no matching
  campaign fails, in precheck and post-check).
- Duplicate-slot precheck excludes null players, matching default
  unique-index semantics, and warns instead of blocking.
- Milo membership gap stays a Phase B cutover blocker; verify with
  Nathan's actual session under the final policies.
- Phase B must test the app party-delete path with a signed-in
  caller before combining ON DELETE SET NULL with the move guard.

The sections below describe the original draft and are superseded
where they conflict with this revision.

Drafted 2026-12-05 for Nathan + Copilot review. Design:
`table-model-design.md` section 6, Phase A (approved 2026-12-05, all
10 recommendations). Migration:
`migrations/table-model-phase-a.sql`. **Not run.** Nathan runs SQL
only after review.

## What it does

Additive only, one transaction, no behavior change:

1. Adds `characters.party_id` (nullable, FK `parties(id)` ON DELETE
   SET NULL) and unique index `characters_party_player_key
   (party_id, player)`.
2. Backfills `party_id` from each character's campaign's `party_id`.
   Vault characters stay `party_id` null.
3. Adds four party-based RLS policies alongside the existing
   campaign-based ones: "Members read (table)", "Own insert
   (table)", "Own update (table)", "DM delete (table)".
4. Adds `block_party_move()` function + trigger alongside
   `block_campaign_move`, reusing the `app.character_move` flag.
5. Prechecks and a post-check inside the transaction; any raise
   rolls everything back. Read-only verification SELECTs after the
   commit.

Explicitly not in Phase A: no RPC changes, no app changes, no
`campaign_id` drop, no campaign-policy drop. Those are Phase B/C.
The superseded `party-move-carries-characters.sql` must not run.

## Dependency order

Prechecks → column → unique index → backfill → policies → trigger
function → trigger → post-check → commit → verification SELECTs.
The file is idempotent in shape (`if not exists`, `drop policy/
trigger if exists`, `create or replace function`), so a re-run after
a partial manual step does not error on objects that already exist;
the backfill only touches rows whose `party_id` differs.

## Live schema verified read-only 2026-12-05

Via `mgmt_query.py` SELECTs only. Nothing was written.

- `characters` has no `party_id` column yet. `campaign_id` FK is
  ON DELETE CASCADE; unique `(campaign_id, player)` present.
- Four campaign-based RLS policies present, exactly as the design
  quotes them. `is_party_member` / `is_party_dm` helpers exist.
- Triggers present: `block_campaign_move`,
  `characters_block_stat_change`, `characters_bump_revision`,
  `characters_force_pending`.
- 6 characters: Milo + Sylvara in the completed Nathan & Angela
  campaign (party `a84ec9c9`), Bram Ironwood `pending` in new test
  (party `3602345e`), Borg / Cassian / Faelar in the vault.
- Zero characters in a campaign with `party_id` null. Zero
  duplicate `(party_id, player)` pairs after the simulated backfill.

## Blocker found (Phase B, not Phase A)

**Milo's owner is not a party member of his table.** `party_members`
for the Nathan & Angela table lists only Angela (role `dm`).
Nathan owns Milo and is `owner` in `campaign_members` for the
completed couples campaign, and Angela is `owner` of Dragon of
Icespire Peak, but Nathan has no `party_members` row.

Phase A is still safe: the campaign-based policies stay active, so
Nathan keeps reading Milo exactly as today. The migration raises a
WARNING naming the character instead of failing. But Phase B cuts
RLS over to party-only, so **Phase B must not run until Nathan's
party membership is repaired or Nathan rules on it**, or he loses
read access to Milo. The design's Phase A verify line ("no
character is left with a party_id pointing at a party it is not a
member of") does not hold live today for this one row; that is a
data gap, not a migration bug. No one-off data fix is included;
the repair belongs in the general membership code or Nathan's call.

## What Nathan / Copilot should verify

1. **Policy widening is intended.** Permissive policies OR together,
   so after Phase A a table member passes the new policies even for
   a character whose campaign they are not in. That is the design's
   transition plan, but confirm the four policy bodies match the
   design section 2 wording, especially "Own insert (table)"
   allowing a party member to insert a `pending` character with
   `party_id` set and `campaign_id` null before Phase B exists.
2. **Trigger mirror.** `block_party_move` copies
   `block_campaign_move` semantics: `auth.uid()` null bypass (SQL
   editor / service role trusted), `app.character_move = '1'`
   sanctioned-move bypass, same table check. Confirm reusing the
   one flag is still wanted.
3. **Backfill side effect.** `characters_bump_revision` fires on
   backfilled rows (revision + 1). Confirm nothing treats revision
   as a value that must not move outside app writes.
4. **`block_character_stat_change` is untouched in Phase A.** Its
   allow-list does not include `party_id`, so a plain API update
   cannot change `party_id` even before the new trigger; its
   sanctioned-move branch still keys on `campaign_id`. Phase B must
   re-key it per design section 2. Confirm Phase A leaving it alone
   is right.
5. **Precheck behavior.** Null-party campaigns and duplicate
   `(party_id, player)` pairs raise and roll back; the
   owner-not-a-party-member case only warns (Milo, above). Confirm
   warn-not-fail is the right call for Phase A.
6. **Expected verification output.** Milo + Sylvara →
   `a84ec9c9-d441-4c10-87bc-f6ca78aff690`; Bram (pending) →
   `3602345e-2a73-46ac-9c41-2344c8ed2ce0`; Borg, Cassian, Faelar →
   `party_id` null; 8 policies and 5 triggers on `characters`.
7. **Grants.** No grant statements: the new column inherits table
   grants, and no new table or RPC is created. Confirm no grant
   restatement is needed for the new trigger function (it is not
   callable as an RPC in any useful way; `block_campaign_move` has
   the same shape today).
