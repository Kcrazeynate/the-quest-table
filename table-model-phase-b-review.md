# Table Model Phase B — Review / Plan Note

Drafted 2026-12-05 for Nathan + Copilot review. Design:
`table-model-design.md` section 6, Phase B (approved 2026-12-05, all
10 recommendations). Migration:
`migrations/table-model-phase-b.sql`. **Not run.** Phase A snapshot
was run and verified 2026-12-05. Phase B is the coordinated cutover:
Nathan runs this SQL, the Phase B app build deploys immediately
after, minutes apart, off-session.

## Revision after latest Perplexity review (2026-12-05, sixth pass)

Verdict was RUN AFTER FIXES + clone rehearsal; fixes:

1. **Pause exceptions signature-exact.** Precheck and post-check
   sweeps exempt by routine OID (`to_regprocedure` on the exact
   signatures `is_admin()`, `is_campaign_member(uuid)`,
   `is_party_member(uuid)`, and post-check
   `check_client_version()`), never by `proname`; an executable
   overload sharing a helper name is a leak. Diagnostics print
   full signatures (`oid::regprocedure`). The Pause script must
   likewise exclude by exact signature/OID, not name.
2. **First-open release record.** `cutover_gate_state.first_opened_at`
   is stamped by `guard_cutover_gate_state` trigger on the first
   transition to `open`, cannot be reset by later updates, and
   the gate row cannot be deleted. Rollback choice reads that
   record, not current state (closing after an incident is not
   pre-open); a missing/uncertain record is treated as post-open.
3. Gate errors distinguishable: stale client detail
   `quest_gate:stale_client`, maintenance detail
   `quest_gate:maintenance` (both 42501); ordinary permission
   errors carry neither. Smoke/open transitions assert prior
   state and exactly one row; record `first_opened_at` before
   allowlist cleanup. Stale wording below marked superseded.

## Revision after latest Perplexity review (2026-12-05, fifth pass)

Verdict was HOLD production on gate state and paused reads; fixes:

1. **Explicit gate state, default closed.** `cutover_gate_state`
   (singleton, server-controlled, browser roles revoked) holds
   `closed` / `smoke` / `open`, inserted as `closed` by the
   migration; a missing row fails closed in
   `check_client_version`. `closed` denies ordinary writes even
   with correct header and grants; `smoke` admits only
   allowlisted identities and an empty allowlist admits nobody;
   `open` admits the current client contract. Reopening is the
   explicit state switch, never emptying the allowlist. The
   commit switching to `open` is the rollback boundary.
   Controlled smoke sessions: allowlisting an account admits
   ALL current-contract sessions for that account, not one tab,
   so other sessions for smoke accounts stay idle during smoke.
2. **Paused reads resolved.** Live audit 2026-12-05 (read-only):
   every SELECT policy depends only on `is_admin()`,
   `is_campaign_member(uuid)`, `is_party_member(uuid)` plus
   `auth.uid()`; all three are STABLE SECURITY DEFINER boolean
   membership checks, authenticated EXECUTE live, anon none.
   Pause therefore exempts exactly those three for authenticated
   only; precheck/post-check assert they retain EXECUTE and that
   no other browser write/execute privilege remains (plus
   `check_client_version`). Paused proof must GET a representative
   protected roster and history row, not any 200 endpoint.
   GET/HEAD/OPTIONS reads stay open; read RPCs sent as POST are
   non-GET and gated like writes during closed/smoke.
3. Vault delete policy renamed `DM delete` to `Vault delete`;
   admin scope explicit: admin may delete ANY vault row, owner
   only their own; seated rows undeletable by browser callers.
4. Exact catalog-policy comparisons depend on PostgreSQL's
   rendered expressions; verify deparse on the target clone and
   keep real-role negative tests regardless.
5. Recovery choices are on the operator checklist (below).

## Revision after latest Perplexity review (2026-12-05, fourth pass)

Verdict was HOLD on the smoke/reopen boundary; fixes applied
(item 1 superseded by fifth-pass explicit gate state; item 3
sole-exception superseded by paused-read helpers):

1. **Smoke/reopen boundary resolved (test-identity restriction is
   primary).** Ordinary users stay paused during production smoke:
   `check_client_version` admits non-GET PostgREST requests only
   from server-approved test identities in
   `cutover_smoke_identities` (jwt `sub`) while that table is
   non-empty, even after the reopen manifest restores grants.
   (SUPERSEDED by fifth/sixth pass: clearing the table never
   reopens; switching gate state to `open` does, persisted as
   `first_opened_at`.)
2. **PostgREST hook proof is a release-script step, not rehearsal
   TBD.** `check_client_version` EXECUTE is granted in the
   migration to authenticator, anon, authenticated, and
   service_role (never PUBLIC). While writes are still paused, the
   runbook verifies through the actual API that the hook runs for
   anon and authenticated, rejects missing/wrong contract header,
   and permits reads, before any write grant returns.
3. **Pause is fail-closed and checked.** Phase B precheck aborts
   before reconciliation if any effective browser write/execute
   privilege remains (table, column, function; PUBLIC/inherited
   included via `has_*_privilege`), and the post-check repeats the
   sweep at commit (sole exception: `check_client_version`
   EXECUTE). Operator assertion is not enough.
4. **Exact policy assertions** replace policy counts and the
   policy-text heuristic: post-check compares the full
   characters/character_changes policy set (name, cmd, permissive,
   roles, qual, with_check) exactly, both directions. Role-based
   negative tests are listed in the go/no-go list; catalog
   assertions do not prove role behavior.
5. Six owner predicates verified verbatim in the pinned SQL file:
   count = 6 occurrences of `auth.uid() is not null and
   (public.is_admin() or (v_member and (v_dm or v_owner)))`
   (apply_character_change item, equip_spell, spend_spell_slot,
   log_cantrip_cast, log_ritual_cast, undo_character_change item
   branch). Ownership sits inside the current-membership
   requirement in each.
6. Stale wording cleaned: direct quest Done is guard-rejected
   (third pass), and the vault-only character DELETE policy is a
   database rule distinct from whatever delete affordance the app
   displays for a seated character (leave/kick route).

## Revision after latest Perplexity review (2026-12-05, third pass)

Verdict was HOLD; fixes applied in this draft:

1. **Write pause uninterrupted through commit.** Phase B SQL now
   ends paused: rewritten/new RPCs are revoked from
   public/anon/authenticated inside the migration transaction and
   granted back only by the Phase B reopen manifest (Rollout),
   after the client gate is enabled. Separate legacy-rollback and
   Phase B reopen manifests; effective-privilege checks cover
   PUBLIC, inherited, table, and column grants (live: 1,459 column
   grants, PUBLIC execute on 15 functions incl. definer
   `sync_campaign_players` — none of that is restored by the
   Phase B manifest). Drain plus privileged writers (service_role,
   Edge Functions, cron, push/AI watcher) paused separately,
   because grant revocation does not stop service_role.
2. **Old clients blocked after reopening.**
   `check_client_version()` is a PostgREST pre-request gate
   (`pgrst.db_pre_request`, enabled in the reopen step before
   grants return): every non-GET request, direct DML and RPC
   alike, must carry `x-quest-client-contract: table-model-1`,
   sent only by the Phase B build. GET reads stay open via
   paused-read helpers (fifth pass); POST read RPCs are gated.
   service_role
   bypasses by design (see privileged-writer pause).
3. **Undo** rejects a null seat immediately, before any lock, and
   requires the party row to exist under lock. All six owner
   predicates verified verbatim in the pinned file:
   `auth.uid() is not null and (public.is_admin() or (v_member
   and (v_dm or v_owner)))` (apply item, equip, spend, cantrip,
   ritual, undo item branch).
4. **`move_character` requires source-table membership.**
   `leave_table_character` is the sole owner-without-membership
   escape; a pending owner with no source roster row vaults first.
5. **Residual deadlocks:** direct quest Done is now guard-rejected
   too (all direct insert/status/reassignment route through the
   party-first RPCs), closing Done-vs-delete for signed-in
   callers. Direct combatant/battle DML residual is explicitly
   accepted with a clone-rehearsal requirement: the app must retry
   the whole failed operation on 40P01 after re-reading, never a
   partial write. Privileged campaign/party delete is not
   party-first; emergency-only while paused, or lock the party
   row first in the same transaction (guards now lock characters
   in ID order).
6. **Seated character hard-delete closed.** Characters DELETE
   policy is vault-only (owner own row, admin any vault row);
   seated removal is leave/kick only, sheet preserved.
7. Runbook cleaned: smoke tests run as real browser roles at the
   API boundary (deployed app + PostgREST calls), quest_smoke SQL
   role demoted to supplementary; rollback procedures separate,
   with an executable reverse-migration outline.

## Revision after previous Perplexity review (2026-12-05, second pass)

Verdict was HOLD; fixes applied in this draft:

1. **Quest activation party-first.** The `lock_party_for_active_quest`
   BEFORE UPDATE trigger inverted order (quest row locked before
   party). Removed. Active quest creation/activation/reassignment
   route through `create_quest` / `set_quest_status` /
   `reassign_quest` RPCs locking party -> campaign -> quest
   (parties/campaigns in ID order for reassignment, DM of both
   stories required). `guard_quest_activation` trigger rejects
   direct Active insert/activation/reassignment without the
   `app.quest_write` flag. (Superseded in the third pass: direct
   Done insert/status/reassignment is now guard-rejected too; only
   quest title/description edit and delete stay direct.)
2. **Combat lock audit completed** (evidence below). Bulk
   `vault_character_combat` callers in leave_campaign/leave_party/
   remove_party_member now lock characters `order by id for update`
   under the party lock. Helper order is character -> combatants
   (scan order) -> battle_state; same-table bulk paths serialize on
   the party lock, different tables touch disjoint combatants.
   Residual: direct combatant/battle DML (app single-statement
   writes; triggers `block_campaign_move`,
   `validate_combatant_character` exists-read; FKs to campaigns/
   characters/combatants) can deadlock against a bulk vault
   (combatant row + FK key-share on campaign vs party/campaign +
   character + combatant). Postgres aborts one side; rehearsal
   must race combat edit vs leave/kick and confirm clean retry.
   `battle_state` has an `anon all` policy live but anon holds no
   DML grants (verified), so it is not an anon write path.
3. **Cutover gate:** grant-revocation pause (superseded in detail
   by the third-pass revision: migration ends paused, separate
   manifests, client-contract pre-request gate, real-role smoke).
4. **Rollback data rules** explicit (Rollout): snapshot after
   drain; smoke writes discardable; after reopening, preserve/
   discard rules per data class; clone rehearsal steps.
5. **Privileged deletes constrained:** `guard_campaign_delete` /
   `guard_party_delete` BEFORE DELETE triggers preserve mirror/seat
   invariants for every caller including postgres/service-role.
   Live inventory: only `leave_campaign`/`leave_party` definer
   functions delete campaigns/parties (verified); browser campaign
   DELETE revoked in draft, parties has SELECT-only policy.
   Supported entry points remain leave_campaign/leave_party;
   direct deletes are emergency maintenance inheriting the guards.
6. **Undo** vault rejection: claimed here, actually landed in the third-pass revision above (the second-pass SQL still locked character-first on the null-seat branch).
7. Runbook superseded wording cleaned; post-checks qualified as
   cutover assertions, not ongoing enforcement.

## Revision after previous Perplexity review (2026-12-05)

Verdict was HOLD; fixes applied in this draft:

1. **RPC authorization boundary.** Seated owner branches in
   `apply_character_change` (item), `equip_spell`,
   `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast`, and
   undo require current table membership (`v_member and (v_dm or
   v_owner)`), matching character RLS. Vault characters are rejected
   by these seated RPCs as before. `leave_table_character` stays
   owner-only without membership: the intentional way off the table.
   Undo also checks the original log audience: between-story rows
   must belong to the character's current table and the caller must
   be a member of that table; story-linked rows require story
   access. Revision checks are not authorization.
2. **Lock order.** Seated logging/undo now lock party first, then
   character with seat recheck, then log row (undo). Combat and
   quest lock order: see second-pass revision above (bulk callers
   lock characters in ID order; quest activation is RPC-routed
   party-first with a direct-activation guard).
3. **Run-once guard** before the first reconciliation write: any
   Phase B artifact (character_changes.party_id, party indexes,
   create/leave-table RPCs) raises. Reconciliation is not
   repeatable under Phase B semantics.
4. **Preflight diagnostics** before mirroring name affected rows:
   orphan/no-party characters, active story belonging to another
   table, prospective (party, player), (party, owner), and
   (campaign mirror, player) collisions.
5. **`create_party_campaign`** requires `p_expected_active_id` when
   `p_old_action='end'`, same as switch; omission raises.
6. Bring/move friendly duplicate checks exclude dismissed rows,
   aligned with the owner index and creation RPC.
7. Post-checks add the active-story membership invariant for all
   table members and effective anon campaign-DELETE privilege;
   verification output includes `join_mode` and anon/authenticated
   campaign-delete privileges.

**Decisions settled (Nathan, 2026-12-05):** mirror deviation
approved — `campaign_id` maintained as the active-story mirror
through Phase B; companions on table delete vault as ownerless
rows (draft behavior kept).

## Revision after third external review (2026-12-05)

Direct-insert blocker fixed. Evidence from app source: creation is
directly seated today, not vault-first — `saveChar` (~13202) upserts
a new character with `campaign_id = campaignId()` when not in vault
mode, and `recruitNpc` (~10816) inserts a companion row directly.
So browser character INSERT is now **vault-only** (`party_id` null
AND `campaign_id` null AND owner), and seated creation goes through
new `create_character_at_table(p_party_id, p_row jsonb)`: party lock
first, `campaign_id` derived from the locked party row (null only
when the table has no active story, so the mirror invariant holds),
one-character-per-owner checked under the lock, sheet fields
whitelisted, companion (`npc_*`) creation DM-only, player creation
lands pending unless table DM. One-per-owner is also a database
invariant: partial unique index `characters_party_owner_key
(party_id, user_id) WHERE party_id/user_id not null AND not
dismissed` — companions (no owner) and dismissed rows do not count,
pending rows do. Live check 2026-12-05: no duplicates.
`set_party_active_campaign` now **requires** `p_expected_active_id`
for `p_old_action='end'` (nil-UUID omission raises; explicit null =
expected no active story).

## Revision after second external review (2026-12-05)

Verdict was HOLD; fixes applied in this draft:

1. **Historical log audience preserved.** `character_changes.party_id`
   is not backfilled from the character's current seat or the story's
   party. Existing story-linked rows keep campaign-scoped reads;
   party-scoped reads apply only to new between-story rows
   (`campaign_id` null). Policy: campaign row -> campaign member;
   null-campaign row -> party member; admin. All five writers set
   `party_id` only when `campaign_id` is null. Table-wide access to
   story-linked history would be a separate explicit decision.
2. **One lock order:** party row(s) first (ID order when several),
   then the character row, across bring/move/leave-table/kick and
   story start/switch. Bring's already-have-a-character check runs
   under the target-party lock.
3. **`set_party_active_campaign`:** the earlier claimed DM-recheck
   had NOT landed (check was pre-lock only). Now: party lock first,
   `is_party_dm(...) IS TRUE` rechecked under the lock, destination
   belongs-to-party and unfinished rechecked under the lock, and
   `p_old_action='end'` takes `p_expected_active_id` with the same
   stale-confirmation check as `create_party_campaign` (signature
   gains the defaulted parameter; old 3-arg function dropped).
4. **Repair/post-check filters aligned** (approved, non-dismissed);
   seated owners repair skips are listed in a migration warning.
5. **Rollback:** the mirror is not an app-only rollback plan (below).

## Revision after independent review (2026-12-05)

Verdict was HOLD; all 7 blockers fixed in this draft:

1. Reconcile runs first: `campaign_id IS NULL` forces `party_id`
   NULL before duplicate check/repair, so legacy-vaulted characters
   are never resurrected. Repair uses reconciled `party_id` only.
2. Direct campaign DELETE closed both ways: "Owner delete" policy
   dropped and DELETE grant revoked from authenticated/anon.
   Safer than a BEFORE DELETE guard because no signed-in path needs
   direct delete (app never calls it) and `leave_campaign` is
   SECURITY DEFINER, so story deletion still works through it.
3. Character INSERT is vault-only for every browser caller
   (third-review revision); seated creation is RPC-only.
4. Sole-owner delete of the active story vaults the leaver's own
   table characters; others stay seated (Q2), mirror nulled.
5. Membership repair is approved-status only (dismissed excluded).
   Decided (Nathan, 2026-12-05): Angela stays DM of the
   Nathan & Angela table; repair adds Nathan as `player`, no DM
   reassignment.
6. `character_changes` gains `party_id` (FK SET NULL) as the
   between-story audience only (see second-review revision above);
   historical story-linked rows are not backfilled and stay
   campaign-scoped.
7. Rollout uses the server-enforced write pause (below); hard
   refresh only loads the new build. App-change list adds anchors:
   the app-change list adds the missed anchors.

Smaller fixes applied: bring-in second-character check; kick refuses
companions (`user_id` null, dismiss instead); party-first locking
(see second-review revision);
`validate_combatant_character` execute revoked from
public/anon/authenticated; post-checks added (active story belongs
to table, duplicate slots, exact policy counts, no campaigns DELETE
policy/grant, between-stories change attribution).

Decisions settled (Nathan, 2026-12-05): Angela stays DM of the
Nathan & Angela table (repair adds Nathan as `player`); the table
DM's own character is exempt from pending on `move_character`,
consistent with bring-in; scorecard Q9 public count source is table
`party_members` (at least 2), not active-story `campaign_members`,
in both scorecard branches; mirror deviation approved
(`campaign_id` maintained as active-story mirror through Phase B);
companions on table delete vault as ownerless rows.

## What the migration does (one transaction)

1. **Prechecks, fail closed:** `party_id` exists; no orphan
   `campaign_id`; no character in a no-party campaign.
2. **Reconcile first** (see revision note), then duplicate-slot
   check on reconciled rows.
3. **General membership repair (invariant, no named-person fix):**
   a seated approved character's owner is inserted into
   `party_members` as `player` if missing; table members are
   inserted into the active story's `campaign_members` if missing.
   Existing DM rows untouched.
   This repairs the live Milo case by rule: Nathan owns a character
   seated at the Nathan & Angela table but has no `party_members`
   row (only Angela, role `dm`), and is also not a member of the
   active story (Dragon of Icespire Peak). After repair he is a
   table member (`player`) and active-story member. Angela stays
   the table DM in the data.
3. **Reconcile:** `party_id` re-derived from `campaign_id` (Phase A
   was a snapshot; legacy writers could have left it stale), then
   `campaign_id` mirrored to each table's `active_campaign_id` for
   seated characters. Vault = both null. Revision bumps on touched
   rows; outstanding revision-based undo can go stale.
4. **`character_changes`:** `campaign_id` drops NOT NULL, `party_id`
   added for between-story rows only, historical audience preserved
   (second-review revision). Direct
   campaign DELETE policy dropped and grant revoked (blocker 2).
5. **Unique index** `characters_party_player_key (party_id, player)`.
6. **RLS swap:** the four campaign policies are dropped and recreated
   under the same names keyed on the table. Vault branch requires
   **both** `party_id` and `campaign_id` null (closes the Phase A
   review insert-bypass shape). No permissive OR widening: old
   policies do not survive the transaction.
7. **Triggers:** `block_party_move` added (same
   `app.character_move` flag); `block_character_stat_change` DM
   branch re-keyed to `is_party_dm(OLD.party_id)`, move allow-list
   gains `party_id` and `player` (bring-in assigns a fresh slot);
   `force_character_pending` re-keyed to `is_party_dm`.
   `block_campaign_move` stays while the mirror exists.
8. **RPC rewrites** (from live definitions pulled read-only
   2026-12-05, transformed, not rewritten from memory):
   - `bring_vault_character(p_character_id, p_target_party_id)`:
     seat at a table; slot scoped to the table; pending unless
     table DM. Old signature dropped.
   - `move_character(p_character_id, p_target_party_id)`: move
     between tables; own character; target membership; clear error
     if the caller already has a character at the target; mission
     guard on both tables' active stories; owner ban gone;
     membership untouched; pending unless table DM (decided
     2026-12-05, consistent with bring-in). Old signature dropped.
   - `leave_table_character(p_character_id)` (new): own character
     off the table to the vault, no DM approval, no mission guard,
     combat cleanup in the active story, membership untouched.
   - `kick_character`: table-DM authority (was campaign owner);
     combat cleanup in the active story; name-match guard scoped
     to the table; vaults both columns.
   - `leave_campaign`: saved/finished story = story membership
     only, character stays seated; current story = leave the table
     (vault all the leaver's table characters, Q7 roster cleanup);
     sole-owner story delete does **not** vault (Q2) but nulls the
     `campaign_id` mirror first, because that FK cascades and would
     otherwise delete seated characters with the story.
   - `leave_party` / `remove_party_member`: vault **all** the
     leaver's/target's characters at the table; sole-member party
     delete vaults first under the move flag (see party-delete
     blocker below).
   - `create_party_campaign`: companion copy removed (Q6,
     companions sit at the table); mirror sync to the new story.
   - `set_party_active_campaign`: party lock first, DM/destination
     rechecked under lock, `p_expected_active_id` stale-end check,
     mirror sync added.
   - `apply_character_change`, `equip_spell`, `spend_spell_slot`,
     `log_cantrip_cast`, `log_ritual_cast`: authorized by table
     membership/DM; logged to the table's active story (null between
     stories, `party_id` set only then). Seated character required.
   - `undo_character_change`: authorized by current table; story
     mismatch still blocks undo (mirror makes the check equivalent).
   - `fire_dm_animation`, `validate_combatant_character`: target
     character must sit at the story's table. (Both were missing
     from the design's RPC list; found live.)
   - `get_profile_scorecard`: public rule is the table's **current**
     story public with 2+ table members (`party_members` count,
     decided 2026-12-05) (Q9), applied to both the characters list
     and highest level; returns `party_id` plus the active story
     id/name.
   - `vault_character_combat`, `join_campaign`, `join_party`,
     `check_achievements`, `respond_campaign_invite`: unchanged
     (callers pass the active story; invite path touches membership
     only, verified live).
9. **Grants restated** to live shape: revoke public/anon, grant
   authenticated. `vault_character_combat` stays postgres-only.
10. **Post-checks:** party/campaign mirror consistency; every seated
    approved non-dismissed character's owner is a table member (same
    filter as repair); no story-linked change row carries party
    attribution. Raise = rollback.
    Verification SELECTs after commit.

### Approved deviation: the campaign_id mirror

The design said `campaign_id` stays "populated (stale but harmless)"
and nothing writes it after cutover. This draft instead **dual-writes**
it as a mirror of the active story (null in the vault) in every
writer, and syncs it on story start/switch. Reasons: the surviving
`UNIQUE (campaign_id, player)` constraint stays coherent; undo's
story check keeps working. Cost: every story delete path must null
the mirror first (done in `leave_campaign`; any other campaign-delete
path is a hazard until Phase C drops the column/FK). **Approved (Nathan, 2026-12-05).** The mirror is not an
app-only rollback plan: policies and RPC bodies are replaced and
`move_character(uuid, uuid)` reinterprets its destination as a party
UUID, and characters can seat with a null mirror when a table has
no active story. Rollback means a rehearsed database + app rollback,
and old clients must be kept from issuing writes during cutover.

## Dependency order

Prechecks (incl. run-once guard + prospective diagnostics) →
reconcile + mirror → membership repair → NOT NULL drop → unique
indexes → RLS swap → triggers (incl. quest activation guard,
delete guards) → RPCs (incl. quest RPCs)
(bring/move signature drops before recreates;
`leave_table_character` after `vault_character_combat` exists,
which it already does) → grants → post-checks → commit →
verification SELECTs. One transaction; any raise rolls back
everything, including the policy swap.

## App changes needed (file by file, not built here)

### `app.js`
- Add `tableId()` (current party id); switch every character read
  from `.eq("campaign_id", campaignId())` to
  `.eq("party_id", tableId())`: lines ~160, 1619, 3062 (DM screen),
  3216 (Home party), 10474, 10663, 10798, 12028, 12266, 12334,
  12357, 12911/12926/12971, 13490, 13510, 13594, 13646, and the
  stat-write scopes ~10638, 10650, 10827, 12465, 12918, 12932.
  Story-content reads (quests, log, combatants, music, markers)
  stay on `campaign_id`.
- Vault reads: `.is("campaign_id", null)` → `.is("party_id", null)`
  (~3785); own-character lists select `party_id` (~1628, 10550).
- Character creation: browser INSERT is vault-only. New seated
  character in `saveChar` (~13202/13266) calls
  `create_character_at_table(tableId(), row)` instead of upserting;
  companion recruit (~10816) calls the same RPC with the `npc_*`
  row (dismissed-companion reactivation stays an UPDATE, below).
  Vault creation stays a direct insert (`party_id`/`campaign_id`
  null); editing an existing character (vault or seated) becomes
  UPDATE by row id, never upsert, so no edit path needs INSERT
  policy. The RPC derives the mirror; the app never sends
  `campaign_id` for a seated create.
- RPC calls: `bring_vault_character` passes `p_target_party_id`
  (~3890); `move_character` passes `p_target_party_id` (~1717);
  `set_party_active_campaign` passes `p_expected_active_id` (the
  story the confirmation dialog showed, or explicit null when there
  was none) whenever `p_old_action` is `'end'` — now required by
  the RPC; omitting it raises. Call sites ~938 ('end'/'save'
  choice) and ~948 (null action, no requirement).
- First-character prompt / move button re-scoped to the table
  (design section 5): no prompt when a character is already seated
  at this table, whatever story is on it.
- "Leave the table" button on the owner's character card calling
  `leave_table_character`, confirm text per design 4a.
- Next campaign → **Next story** label + hint (~2850, 2827 comment,
  start-flow comments 7272+); flow shape unchanged.
- Share: label/hands-out becomes the table invite (party join code /
  `hub-party-join-intent` path, Q10); DM-only gating unchanged.
- Role choice key per party (`hub-role-<userId>:<partyId>`, ~85)
  with one-time fallback to the per-campaign key; DM AI chat key per
  party (~2887).
- Character-changes poll/history/Realtime: read the union the policy
  allows — active-story rows by `campaign_id` plus between-story
  rows by `party_id` with `campaign_id` null; never party-scope
  story-linked history. Poll ~11637, history ~12004, Realtime
  filter ~16403 (which also filters `characters` by `campaign_id`
  — re-scope).
  DM-events/battle polls stay story-scoped. Recruitment lock:
  locked once the table has a companion or any of its stories has
  a non-mechanics log entry.
- Companion loader/dismiss re-scoped to the table (~10798, 10827).
  Recruit must reactivate a dismissed companion row with an UPDATE
  by existing row ID (`dismissed=false`), never an upsert/insert
  (seated insertion is RLS-denied), or the unique
  `(party_id, player)` slot blocks re-recruit forever; dismiss copy
  (~10825) updated to match.
- Missed anchors from independent review: my-character read
  ~16321; `saveChar` insert/upsert ~13202/13266 (mirror must be the
  table's active story, not the viewed story); share handlers
  ~2416, 2445-2453, 2456+ (both share buttons must hand out the
  table link); role-key call sites ~993, 7192, 7410, 7646;
  elsewhere/vault classification ~1630-1631, 1655, 1694, 1702,
  10554, 10559.
- Quest writes: addQuest (~13348) calls `create_quest(campaignId(),
  title, description)`; toggle (~13327) calls
  `set_quest_status(id, next)` for both Active and Done. Direct
  quest insert/status/reassignment is guard-rejected (Done too).
  Quest title/description edit and delete stay direct.
- **Client-contract header (required):** supabase-js client created
  with global header `x-quest-client-contract: table-model-1`.
  Without it every write is rejected by the pre-request gate after
  reopening — that is the old-client block working as designed.
  Distinguish gate errors by detail, not code alone (both 42501):
  `quest_gate:stale_client` -> refresh prompt, do not retry;
  `quest_gate:maintenance` -> maintenance message, do not prompt
  refresh; ordinary permission 42501 (neither detail) -> normal
  permission error handling.
- **Deadlock retry:** combatant/battle writes that fail with
  40P01 retry the whole operation once after re-reading current
  state (never replay a partial/stale write); surface an error if
  the retry also fails. Clone rehearsal must prove no HP loss.
- Character delete affordance: whatever the app displays for a
  seated character must route to leave/kick. The vault-only DELETE
  policy is the database rule underneath; a seated direct DELETE
  is denied even if a stale build shows the button.
- Approval clears both fields: approve update (~10638) sets
  `join_mode: null` AND `status: 'approved'`, scoped by `party_id`,
  so approved characters appear on the scorecard.

### `index.html`
- `home-share-btn` label "Share this campaign" → "Share this table"
  (~321); settings hint (~815) reworded to table/join code.
- Version query bumps for the coordinated deploy.

### `styles.css`
- No required change expected. Any new Leave-the-table button reuses
  existing card button styles.

## Rollout sequence (cutover runbook)

A hard refresh is not a cutover gate, and neither is a revoke
after commit. The pause must be uninterrupted: revoke first,
Phase B SQL commits still paused (its final grants revoke
browser execute and grant nothing back; precheck and post-check
fail closed if effective browser write access remains), the
client-contract gate is enabled and proved through PostgREST
while paused, the reopen manifest restores grants with gate
state `smoke`, production smoke runs with ordinary users still
paused, and only switching `cutover_gate_state` to `open`
enables ordinary writes (emptying the allowlist never does).

### Manifests (two, never mixed)

- **Legacy rollback manifest:** the exact pre-cutover ACL snapshot
  (table, column, and function privileges for PUBLIC/anon/
  authenticated, captured below). Used ONLY after a snapshot
  restore or reverse migration back to the legacy schema, with
  the client gate disabled. It deliberately includes privileges
  Phase B removes (e.g. campaigns DELETE, PUBLIC execute on
  trigger helpers and `sync_campaign_players`) because legacy
  needs its exact prior state.
- **Phase B reopen manifest:** generated from the snapshot with
  these transforms, reviewed on the clone before the window:
  table privileges SELECT/INSERT/UPDATE/DELETE only (no
  TRUNCATE/TRIGGER/REFERENCES), column privileges
  SELECT/INSERT/UPDATE only, campaigns DELETE excluded for
  anon/authenticated, function EXECUTE to authenticated for app
  RPCs (snapshot set minus trigger-only helpers,
  `vault_character_combat`, `validate_combatant_character`,
  `sync_campaign_players`; plus the new Phase B RPCs), anon
  EXECUTE only for `is_gamer_tag_taken` and
  `list_shared_stories`, PUBLIC EXECUTE only for
  `spell_level`/`spell_names`/`spell_slot_total` (verify on clone
  whether even those are needed). `check_client_version` EXECUTE
  is already resolved in the migration (authenticator, anon,
  authenticated, service_role; never PUBLIC) and is not part of
  either manifest. Paused-read helpers `is_admin()`,
  `is_campaign_member(uuid)`, `is_party_member(uuid)` keep
  authenticated EXECUTE through the pause (see Pause) and are
  likewise not revoked/restored by either manifest. The header is a stale-build compatibility
  check, not an authorization credential, and governs only
  PostgREST traffic.
  Effective-privilege check after applying either manifest:
  `has_table_privilege` / `has_column_privilege` /
  `has_function_privilege` swept over the catalogs for
  anon/authenticated (these include PUBLIC and inherited access;
  live check 2026-12-05: anon/authenticated inherit nothing,
  authenticator holds them noinherit).

### Pre-step (before window, rehearsed on clone)

Capture, and save outside the database: (a) ACL snapshot rows for
table, column, and function privileges (PUBLIC/anon/authenticated)
from `information_schema.role_table_grants`,
`role_column_grants`, and `aclexplode(coalesce(proacl,
acldefault('f',proowner)))`; (b) a schema-only dump of the legacy
policies, triggers, and function bodies the reverse migration
must restore; (c) generated legacy-rollback and Phase B reopen
manifest scripts from (a). Build the Phase B app (with the
client-contract header); do not deploy yet. Clone rehearsal done,
including both rollback procedures and the gate.

### Pause (start of window)

1. Pause privileged writers separately — grant revocation does
   not stop service_role (RLS bypass, own grants): disable Edge
   Function schedules/cron, the AI chat watcher, push sender, and
   any service-role script; confirm none run during the window.
2. Revoke, in one transaction, from PUBLIC, anon, authenticated:
   INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER/REFERENCES on every
   public table; INSERT/UPDATE/REFERENCES on every public column
   (column grants survive a table-level revoke — live: 1,459);
   EXECUTE on every public function EXCEPT authenticated EXECUTE
   on the three audited paused-read helpers, excluded by exact
   signature/routine OID (`to_regprocedure('public.is_admin()')`,
   `...is_campaign_member(uuid)`, `...is_party_member(uuid)`),
   never by `proname` — an overload sharing a name is revoked
   (STABLE
   SECURITY DEFINER membership booleans; every SELECT policy
   needs them, so revoking them breaks promised GET reads).
   SELECT stays. Anon holds no helper EXECUTE and gains none.
3. Drain: wait, then confirm no active or idle-in-transaction
   app backends (`pg_stat_activity` for authenticator/anon/
   authenticated/service_role sessions); in-flight writes must
   finish or be cancelled with Nathan's say-so, never assumed.
4. Effective-privilege sweep (above) must show zero browser write
   privileges and zero execute privileges except authenticated
   EXECUTE on the three paused-read helpers. This is also enforced in the migration:
   its precheck aborts before reconciliation if any remains, and
   its post-check repeats the sweep at commit. Take the
   pre-cutover snapshot/backup now, after drain; record its
   timestamp.

### Cutover

1. Announce window; run Pause; drain; snapshot.
2. Nathan runs Phase B SQL (pinned sha256 in the review handoff).
   It commits paused. Check verification output (Milo + Sylvara
   at `a84ec9c9`, mirror = active story `be05183e`, Bram pending
   `join_mode` null at `3602345e`, Borg/Cassian/Faelar vault,
   Nathan in `party_members` as player, anon/authenticated
   campaign DELETE both false).
3. **Gate configured:** enable the client gate BEFORE any grant
   returns: `alter role authenticator set pgrst.db_pre_request =
   'public.check_client_version'; notify pgrst, 'reload config';`
   Insert the server-approved smoke identities (Nathan and Angela
   user IDs) into `cutover_smoke_identities` now, while paused,
   then set gate state to smoke, asserting prior state and
   exactly one row:
   `do $$ begin update public.cutover_gate_state set state='smoke', updated_at=now() where id and state='closed'; if not found then raise exception 'gate not closed / no row'; end if; end $$;`
   (Migration left it `closed`; empty allowlist in smoke admits
   nobody. Allowlisting admits all sessions for those accounts —
   controlled smoke sessions only, others idle.)
4. **Gate observed working through PostgREST (still paused):**
   through the actual API, for both anon and authenticated:
   (a) GET of a representative protected roster row (characters
   for a table the caller belongs to) and a protected history
   row (character_changes) succeeds for authenticated — not just
   any endpoint returning 200 — proving paused-read helpers;
   POST read RPCs are gated as non-GET and expected rejected in
   closed/smoke for non-allowlisted callers; (b) non-GET without the contract header
   and with a wrong header is rejected by the gate (42501
   out-of-date message), on a table write and on an RPC;
   (c) non-GET with `x-quest-client-contract: table-model-1`
   from an allowlisted identity passes the gate and then fails
   on the still-revoked grant (permission denied), proving hook
   and pause separately;
   (d) non-GET with the header from a non-allowlisted identity
   is rejected by the smoke restriction. If any result differs,
   stop: do not restore grants. This proof is in the release
   script, executed in the window, not left to rehearsal.
5. Deploy the Phase B app.
6. Apply the Phase B reopen manifest. Grants are restored, but
   gate state is still `smoke`, so ordinary users are still
   paused; old tabs/builds get 42501 on every write, and
   new-build ordinary users get the maintenance rejection.
   Applying the manifest is NOT reopening. Prove a correct-header
   ordinary user is denied in this state before smoke.
7. Production smoke as real browser roles at the API boundary,
   using only the allowlisted identities: Nathan and Angela
   signed in through the deployed app, plus direct PostgREST
   calls with/without the contract header. SQL-editor
   `quest_smoke` impersonation is supplementary only. Go/no-go
   list below. Smoke writes are discardable by design, and they
   are the only writes that can exist in this state (privileged
   writers still paused).
8. **Ordinary writes enabled (rollback boundary):** on go,
   `do $$ begin update public.cutover_gate_state set state='open', updated_at=now() where id and state='smoke'; if not found then raise exception 'gate not smoke / no row'; end if; end $$;`
   Then read and record `first_opened_at` from
   `cutover_gate_state` (trigger-stamped, unresettable) in the
   release record BEFORE deleting any smoke allowlist rows. From this instant ordinary
   new-contract clients can write, and any later rollback is the
   post-write procedure. Only after `open`, delete the smoke
   allowlist rows as cleanup; that deletion changes nothing.
   Then announce reopen; hard-refresh instruction to every player
   (tell Angela explicitly). Re-enable privileged writers only
   after they send the contract header or are confirmed
   service_role-intended.
9. Phase C only after Phase B is proven in use.

### Rollback

- **Before ordinary writes were ever enabled**
  (`first_opened_at` is null in the release record — current
  gate state alone does not prove this; a missing/uncertain
  record means treat as post-open below):
  restore the post-drain pre-cutover snapshot,
  redeploy the old app, disable the gate if enabled
  (`alter role authenticator reset pgrst.db_pre_request; notify
  pgrst, 'reload config';`), then apply the legacy rollback
  manifest. Only explicitly discardable smoke writes are lost;
  that loss is stated before cutover.
- **After ordinary writes were enabled** (`first_opened_at`
  non-null, or record missing/uncertain), even if the gate has
  since been closed:
  snapshot restore loses ALL writes
  since the snapshot. Reverse migration preserves active-story
  seats (mirror = legacy campaign_id), story-linked logs,
  memberships, and story state; converts between-story seats to
  vault; archives between-story logs to a holding table before
  deleting them from `character_changes` (legacy NOT NULL);
  leaves ownerless companions vaulted; keeps Phase B membership
  repairs and post-reopen story switches. Executable outline,
  run under Pause with the gate still on, in one transaction
  where possible:
  1. `create table public.character_changes_archive_phase_b as
     select * from public.character_changes where campaign_id is
     null; delete from public.character_changes where campaign_id
     is null; alter table public.character_changes alter column
     campaign_id set not null;` (drop `party_id` after archiving)
  2. Vault between-story seats: `update public.characters set
     party_id=null, status='approved', join_mode=null where
     party_id is not null and campaign_id is null;` under
     `app.character_move='1'`.
  3. Drop Phase B artifacts: party indexes, party policies,
     `block_party_move`, quest/delete guards,
     `check_client_version`, `guard_cutover_gate_state`,
     `cutover_smoke_identities`,
     `cutover_gate_state`, new RPCs
     (`create_character_at_table`, `leave_table_character`, quest
     RPCs).
  4. Restore legacy policies, triggers, and RPC bodies verbatim
     from the pre-cutover schema dump captured in the pre-step
     (this is why the dump is mandatory; the outline is not
     executable without it).
  5. Disable the gate, apply the legacy rollback manifest,
     redeploy the old app, smoke as real roles, announce.
  The reverse artifact must be built from that dump and rehearsed
  on the clone before the window; an unrehearsed outline is a
  hold, not a rollback plan.
- **Clone rehearsal (required before window):** disposable
  Supabase project or local Postgres from production schema+data
  copy; run Pause, Phase B SQL, gate configure + PostgREST hook
  proof while paused, reopen manifest under smoke identities,
  real-role smoke, ordinary-user rejection during smoke,
  empty-allowlist smoke admitting nobody, closed denying
  correct-header writes, switch to `open`, old-client
  rejection, then both rollback
  procedures; race move-vs-switch, create-vs-bring, combat-edit
  vs leave/kick (prove whole-operation 40P01 retry, no HP loss),
  quest Done vs story delete; verify role sessions
  (owner/member/DM/pending/vault/admin) through PostgREST calls.
  A throwaway table in production is not a rehearsal for global
  policy/function replacement.

### Go/no-go checklist

Three distinct events, recorded in order; do not conflate them:
1. **Gate configured** — `pgrst.db_pre_request` set, config
   reloaded, smoke identities inserted, gate state `smoke`,
   writes still paused for ordinary users.
2. **Gate observed working through PostgREST** — hook proof in
   Cutover step 4 passes for anon and authenticated while paused,
   including protected roster/history GETs.
3. **Ordinary writes enabled** — `cutover_gate_state` switched
   `smoke` -> `open` (asserted, one row) after smoke passes;
   `first_opened_at` recorded before allowlist cleanup. That
   record is the rollback boundary and cannot reset. Emptying
   the allowlist is cleanup, never reopening.

Operator recovery checklist (choose by `first_opened_at`
record, never current gate state, before acting):
- [ ] `first_opened_at` null (ordinary writes never enabled):
  snapshot restore is appropriate only if smoke writes
  were the only discardable writes; then legacy app + gate
  disabled + legacy manifest.
- [ ] `first_opened_at` non-null, or record missing/uncertain
  (treat as post-open): snapshot restore loses ALL
  writes since the snapshot. Preservation requires the rehearsed
  reverse migration (archive between-story logs, vault
  between-story seats, restore legacy definitions/manifest).
- [ ] Exact catalog-policy assertions were verified against the
  target clone's PostgreSQL deparse, and real-role negative
  tests passed; catalog match alone is not sign-off.

Smoke list (allowlisted identities only, before event 3):

- Nathan's actual session: read and edit Milo; Sylvie readable.
- Angela's session: DM actions (approve pending, kick path,
  story switch) work; Nathan is player, not DM.
- Old-client simulation (no contract header): direct table write
  and RPC write both rejected 42501; reads still work.
- Active-story switch; creation at a table with no active story;
  seated creation mirror correct; direct seated INSERT denied;
  seated character DELETE denied, vault DELETE works.
- Undo story-linked and between-story entries; vaulted-character
  undo rejected; old-story log not readable from destination.
- Move by pending owner with no source roster row rejected;
  leave-table by that owner works.
- Ordinary (non-allowlisted) new-build user: write rejected
  during smoke (and with empty allowlist in smoke, and in
  `closed` even with correct header/grants), succeeds only
  after gate state switches to `open`.
- Role-based negative tests at the API boundary (catalog policy
  assertions do not prove these): seated DELETE denied for
  owner, table DM, and admin; vault DELETE by owner works;
  owner without table membership cannot read/edit a seated sheet
  or use item/spell/undo RPCs; non-member cannot read roster or
  between-story logs; destination table cannot read old-story
  logs; direct seated INSERT denied; anon write/RPC rejected
  without header and during smoke.

## Tests

Staging acceptance checks (second external review):

- Character moved between two tables with different members: the new
  table cannot read its old story-linked log.
- Race a move against a story switch; race two vault brings for the
  same owner (only one seats).
- DM handoff during a queued story switch: the stale switch fails.
- Pending character with no roster row: migration warns, does not
  roll back, owner gains no membership.
- Nathan's access to Milo from Nathan's actual session.
- Delete an active story with seated characters: characters survive,
  campaign mirrors cleared as intended.
- Creation at a table with an active story (mirror = that story,
  lands pending for a player) and at a table with none (mirror
  null); direct seated INSERT via PostgREST is RLS-denied; vault
  INSERT still works.
- Create racing a vault bring for the same owner: exactly one
  seats, the other fails cleanly (party lock + owner index).
- DM handoff and stale-'end' through the actual frontend: queued
  switch fails after handoff; 'end' without `p_expected_active_id`
  raises; 'end' naming a superseded story raises.
- Destination-table member cannot read the moved character's
  previous-story logs; membership repair granting access to the
  active story's existing history is intended (joining the active
  story) and tested as such.

- **Signed-in party-delete (blocker test):** with a throwaway table
  and a seated character, delete the party through the signed-in app
  path (sole-member leave) and confirm no trigger rollback. Also
  test any other signed-in party-delete path. SQL-editor delete does
  not verify this (`auth.uid()` null bypasses the guards).
- Nathan session: Milo readable/editable; Sylvie readable; vault
  characters owner-only; non-member cannot read table characters.
- New story on the couples table: Milo/Sylvie already seated, no
  prompt, no duplicates; old story opens with quests/log and the
  table roster.
- Bring Borg in from vault (pending, DM approves at table); move a
  character between tables; leave-table with the owner's character
  and with the only character; membership unchanged after both.
- DM kick; leave party vaults all table characters + DM transfer;
  sole-owner story delete leaves characters seated.
- Spell cast/equip/undo, cantrip/ritual log, DM animation target,
  scorecard public rule, companion present on new story without copy.
- RLS as each role: table member, table DM, non-member, vault owner.
- Old-client gate: no-header PostgREST table write and RPC write
  rejected after reopen; new-header writes pass; GET passes.
- Pause integrity: migration precheck aborts if effective browser
  write/execute access remains before reconciliation; after Phase
  B commit, before reopen manifest, the post-check sweep shows
  zero browser writes/execute except `check_client_version`
  and authenticated paused-read helpers.
- Seated DELETE denied for owner/DM/admin; vault DELETE by owner
  works; leave/kick preserve the sheet.
- Direct quest Done insert/update guard-rejected; RPC Done works.

## Blockers / design-vs-live mismatches

1. **Table DM is Angela** for Nathan & Angela (sole
   `party_members` row, role `dm`). Per-table DM authority (kick,
   force-pending, stat trigger, create/set story) therefore lands
   on Angela, not Nathan or Rick. Decided (Nathan, 2026-12-05):
   Angela stays DM; membership repair adds Nathan as `player` only,
   no DM reassignment.
2. **Mirror deviation** approved (Nathan, 2026-12-05):
   `campaign_id` maintained as the active-story mirror through
   Phase B. **Companion handling on table delete** decided
   (Nathan, 2026-12-05): companions vault as ownerless rows.
3. **Party-delete trigger risk:** `block_party_move` + FK
   `ON DELETE SET NULL` can roll back a signed-in party delete that
   does not vault first under the flag. Draft vaults first in
   `leave_party`/`leave_campaign` sole paths; any other delete path
   must be found and tested signed-in before running.
4. **Campaign-delete cascade:** closed for signed-in callers by
   dropping the DELETE policy and revoking the grant; story
   deletion only through `leave_campaign`, which nulls the mirror
   first. Privileged direct deletes inherit the BEFORE DELETE
   guards (mirror/seat preserved) but are not party-first:
   emergency-only while paused, or lock the party row first in
   the same transaction. Guard existence is not proof of safety
   under concurrent traffic; clone rehearsal covers it.
5. **Design RPC list was incomplete:** `spend_spell_slot`,
   `undo_character_change`, `fire_dm_animation`,
   `validate_combatant_character` also keyed on
   `characters.campaign_id` live; all are transformed in the draft.
   `respond_campaign_invite` was checked and needs no change.
6. **`character_changes.campaign_id` is NOT NULL live**, contrary to
   the design's null-story log; draft drops NOT NULL.
7. **Scorecard:** Q9 applied to both branches. Decided
   (2026-12-05): count source is table `party_members` (at least 2),
   not active-story `campaign_members`.
8. **Move pending:** decided (2026-12-05): the table DM's own
   character is exempt from pending on move, consistent with
   bring-in; other players' characters land pending.
9. **Bram still `pending`** at the new test table with
   `join_mode` null (pre-existing discrepancy, untouched here).
10. No staging database exists. Global cutover rehearsal needs a
    disposable clone (schema+data copy); a throwaway production
    table cannot rehearse global policy/function replacement,
    the pause, or the gate. The migration was not executed
    anywhere.

## Live verification done for this draft (read-only)

`mgmt_query.py` SELECTs only, 2026-12-05 (third pass): 39 public
tables; authenticated holds broad table grants incl.
TRUNCATE/TRIGGER/REFERENCES; 1,459 column grants (anon INSERT/
UPDATE on 9 columns, authenticated INSERT 264 / UPDATE 265);
PUBLIC execute on 15 functions (trigger helpers, spell helpers,
definer `sync_campaign_players`, `validate_combatant_character`),
anon execute on `is_gamer_tag_taken`/`list_shared_stories`,
service_role execute on ai_key_*; anon/authenticated inherit no
roles, authenticator holds them noinherit; no public sequences;
authenticator has no `pgrst.db_pre_request` set. Earlier passes:
function list/signatures
and full definitions for every transformed RPC; characters policies
(4, campaign-keyed), triggers (4), constraints (campaign FK CASCADE,
unique `(campaign_id, player)`, party FK SET NULL), indexes; 6
characters with party/campaign ids matching Phase A verification;
3 parties, 4 campaigns, party/campaign membership rows (Milo gap
confirmed); routine grants (authenticated only,
`vault_character_combat` postgres-only); column nullability
(`character_changes.campaign_id` NOT NULL, `characters.player`
NOT NULL). Nothing was written, run, or deployed.

## Clone rehearsal fix (2026-12-05)

First clone run failed the paused post-check sweep:
`public.block_party_move()` is new in this migration and kept the
default PUBLIC execute grant because the final grants section had
no revoke for it. Fixed by revoking execute on
`block_party_move()` from public, anon, authenticated. Audit of
every function created/replaced in the migration found the same
missing explicit revoke on the trigger helpers
`block_character_stat_change()` and `force_character_pending()`
(existing functions whose ACLs were already revoked live, so not
a leak); explicit revokes added for both as well. All other
created/replaced functions already had final-section revokes.
Clone rehearsal also found the generated reopen manifest granting
execute on the old 3-argument `set_party_active_campaign`
signature; corrected to the Phase B 4-argument signature in
`clone/reopen-manifest.sql` before rerunning it.
