# Supabase Advisor Triage — The Quest Table (production)

Pulled read-only 2026-12-17 ~09:35 PT from the Management API advisor endpoints
(`GET /v1/projects/lstaouwvgalwceswnwvi/advisors/security` and `.../performance`).
No database, dashboard, or file changes were made. Policy/function verification
used the local clone snapshot (`clone/08_policies.sql`, `clone/02_functions.sql`,
2026-12-09) and migrations, because the read-only SQL query path was denied in
this session; live `pg_policies` should be re-confirmed during fix rehearsal.

## Headline verdict

**Yes, one genuinely urgent group — and it is not in the security list's own
warnings.** Five tables carry an `"anon all"` RLS policy with `using (true)`:
anyone holding the public anon key (it ships in the app) can read, insert,
update, and **delete every row** in those tables, across every table/campaign,
without signing in. It surfaced in the *performance* list as "multiple
permissive policies." The data is game state, not passwords or personal data,
so this is an integrity/wipe risk, not an account-takeover risk — but it is
exactly the kind of hole that must close before more users arrive, and the fix
is small.

Everything else is mostly by-design noise: of 157 security items, 19 are
correct-by-design lockouts and ~130 are "signed-in users / anon can execute a
SECURITY DEFINER function" warnings against an app whose whole design is
signed-in RPCs with internal authorization checks. One real-but-not-urgent
item (leaked-password protection off) and a handful of anon-executable
functions that should have their anon grant revoked for cleanliness.

## Counts, reconciled against Nathan's numbers

Nathan (2026-12-17 ~09:17 PT): security 143 warnings + 19 suggestions;
performance 121 advisories + 49 suggestions.

### Security — API returned 138 WARN + 19 INFO = 157

| Level | Lint | Count | Meaning in plain words |
|---|---|---|---|
| WARN | `authenticated_security_definer_function_executable` | 109 | Signed-in users can call a SECURITY DEFINER function |
| WARN | `anon_security_definer_function_executable` | 28 | People not signed in can call one |
| WARN | `auth_leaked_password_protection` | 1 | HaveIBeenPwned password check is off |
| INFO | `rls_enabled_no_policy` | 19 | RLS on, no policies = nobody via the API can touch the table |

The INFO count matches Nathan's 19 suggestions exactly. Warnings are 138 vs
his 143 — five fewer. The five-table `"anon all"` group below is exactly five
items, and "RLS policy always true" is a dashboard security lint that this API
response did not include (it only showed up indirectly in the performance
list). That is the most likely explanation for the gap; it is an inference
from the exact count match, not something the API stated. Either way, those
five are triaged below as the urgent item.

### Performance — API returned 121 WARN + 49 INFO = 170 (exact match)

| Level | Lint | Count | Meaning |
|---|---|---|---|
| WARN | `multiple_permissive_policies` | 69 | Overlapping policies evaluated on every query |
| WARN | `auth_rls_initplan` | 52 | `auth.uid()` re-evaluated per row instead of once per query |
| INFO | `unindexed_foreign_keys` | 33 | Foreign keys with no covering index |
| INFO | `unused_index` | 16 | Indexes never used (yet) |

## 1. Genuinely urgent

### The five `"anon all"` tables

Verified in `clone/08_policies.sql` (2026-12-09 snapshot; the live performance
advisor still lists all five today, so they are still live):

| Table | Policy | Who | Effect |
|---|---|---|---|
| `battle_state` | `"anon all"` for all, `using (true) with check (true)` | public (anon + signed-in) | Full read/write/delete, all campaigns |
| `log_effects` | `"anon all"` for all, `using (true) with check (true)` | public | Full read/write/delete, all campaigns |
| `party_locations` | `"anon all"` for all, `using (true) with check (true)` | public | Full read/write/delete, all campaigns |
| `area_markers` | `"anon all"` for all, `using (true)` | anon | Full read/write/delete, all campaigns |
| `music_state` | `"anon all"` for all, `using (true)` | anon | Full read/write/delete, all campaigns |

Each table already has proper scoped policies sitting next to the hole
("Members read", "DM insert/update/delete"), but RLS policies are OR-ed, so
the always-true one wins and the scoped ones are decoration. This is the same
failure shape as the push_subscriptions bug fixed 2026-12-01.

What an attacker gets: wipe or corrupt any table's battle state, log effects
(the HP/XP/gold effect ledger), party location history, map markers, and
music state; read other groups' game state. What they do **not** get:
passwords, emails, AI keys, Discord webhooks, characters, messages — those
tables have real policies. No personal data lives in these five tables.

**Fix shape (important): do not just drop the policy.** The client writes
directly to these tables (`app.js`: `battle_state` insert/update,
`log_effects` insert, `party_locations` insert, `music_state` updates
including player tap-to-play paths), and the surviving scoped policies only
allow DM writes + member reads. Dropping `"anon all"` alone would likely break
non-DM player writes. The fix is one rehearsed migration that, per table,
drops `"anon all"` and adds member-scoped write policies matching how the app
actually writes (member insert/update where players legitimately write,
DM-only delete), then a clone rehearsal walking battle, log-effect, location,
marker, and music flows as DM and as player. This also clears 68 of the 69
multiple-permissive-policy performance warnings in the same stroke.

**RESOLVED 2026-12-19 ~19:08 PT.** The rehearsed migration shipped to
production exactly as designed (package
`fix-rehearsal/2026-12-19-anon-all-policies/`, builder + independent checker
both PASS; launch record in its REPORT.md §7). All five `"anon all"` policies
are dropped; `"Members insert"` was added on `battle_state`, `"Members
insert"` + `"Members update"` on `music_state` (Nathan ruled the music-writes
change in at launch — non-DM players' music writes now land as designed
instead of being silently denied), drop-only for the other three. Production
read-back: 23 policies on the five tables (was 25), zero `"anon all"`
remaining, every other policy byte-identical to the pre-launch baseline. The
"clears 68 of 69 warnings" figure above was not re-measured (no advisor
endpoint reachable from the build/check/launch tooling); the structural
overlap is gone. The other items in this report (anon EXECUTE revokes,
leaked-password protection, etc.) are NOT closed by this launch.

## 2. Real but not urgent

- **Leaked password protection disabled** (1 WARN). Turning on the
  HaveIBeenPwned check stops users picking passwords from known breaches.
  It is a dashboard Auth setting; whether the current plan includes it needs
  confirming in the dashboard. Nathan's hands, two minutes, no build.
- **Anon-executable functions that should lose the anon grant** (subset of the
  28 below). None verified as exploitable, but anon has no business calling:
  `get_ai_dm_info(p_campaign_id)` and `can_control_ai_dm(p_campaign_id)`
  (app comments describe `get_ai_dm_info` as members-only; its body is not in
  the local migrations, so its internal check could not be verified here —
  verify and revoke anon), `validate_achievement_definitions()` and
  `validate_achievement_definition_row(...)` (read-only validation, harmless
  but pointless to expose), and the 21 trigger functions (next section).
  One `REVOKE EXECUTE ... FROM anon` migration, rehearsed.
- **`list_shared_stories()` and `is_gamer_tag_taken(text)` anon-callable.**
  Verified from source: the first returns only `shared = true` stories with
  DM-hidden fields filtered by the story's visibility settings; the second
  returns a boolean. Both look by-design (public story catalogue, signup
  name check). Leave, or revoke anon if the catalogue is meant to be
  signed-in only — Nathan's call, low stakes either way.
- **Authenticated RPC surface (109).** By design (below), but the advisor
  cannot tell whether each function checks authorization internally. The
  sampled pattern is good — e.g. `apply_character_change` fails closed
  (`auth.uid() is not null` plus member/DM/owner checks) even though anon can
  technically call it. Several newer RPC bodies are not in the local
  migrations, so a one-time internal-check audit is worth doing for the
  sensitive ones before subscriptions: `restore_campaign_state`,
  `update_campaign_state`, `get_campaign_state`, `get_campaign_state_history`,
  `get_ai_dm_turn_audit`, `set_party_discord_webhook`, `award_xp`,
  `run_catchup`, `ai_dm_challenge_rule`, `set_ai_dm_enabled`. This is a
  verify pass, not a known hole.

## 3. By-design noise (security)

- **RLS enabled, no policy — 19 tables.** This is the correct posture, not a
  hole: with RLS on and no policies, anon and signed-in users get nothing;
  only the service role (server-side) can read/write. The list is exactly the
  tables that should be locked: achievement backfill/audit machinery
  (`achievement_backfill_*`, `achievement_live_audit_log`,
  `achievement_story_activations`, `achievement_tracker_launch`,
  `achievement_writer_pause_attestation`), AI DM internals (`ai_dm_state`,
  `ai_dm_state_versions`, `ai_dm_state_archive`, `ai_dm_turns`,
  `ai_dm_battle_heal_keys`, `ai_usage_log`), `campaign_completion_snapshots`,
  cutover machinery (`cutover_gate_state`, `cutover_smoke_identities`), and
  `party_discord_settings` — the Discord webhook table being unreachable via
  the API is precisely right. The app reaches what it needs through RPCs.
  **Ignore all 19.**
- **Authenticated SECURITY DEFINER RPCs — 109.** This app is built on
  signed-in RPCs; the warning fires on the mechanism, not on a missing check.
  Roughly: ~21 are trigger functions, ~15 are `is_*`/`can_*` helpers that RLS
  policies themselves call (revoking execute would break the policies), and
  the rest are the game's real actions (join, leave, rate, vote, award,
  AI DM controls), which follow the fail-closed internal-check pattern where
  verified. **Ignore as a category**; the spot-audit in §2 covers the risk.
- **Anon SECURITY DEFINER — 28.** 21 are trigger functions (`trg_achievement_*`
  ×15, `trg_validate_achievement_definition`, `auto_log_campaign_message`,
  `sync_campaign_players`, `npcs_fill_party_id`, `validate_combatant_character`):
  trigger-returning functions cannot be usefully invoked as RPCs, and revoking
  execute does not affect trigger firing — pure noise, revoke for tidiness.
  `check_client_version()` is the version/maintenance gate and must stay
  callable pre-login. `apply_character_change` fails closed for anon
  (verified). The remainder are covered in §2.

Net: of 157 security items, 5 urgent (the anon-all tables, counted in
Nathan's 143), ~8 real-but-small (leaked passwords + anon revokes), and the
rest — roughly 145 — noise or correct-by-design.

## 4. Performance: worth fixing vs noise

Scale context: the design goal is hundreds of tables/campaigns, and
Performance Batch C (paginate big lists, signature-gate re-renders,
Realtime-first polling) is already planned. These advisor items are database
hygiene that complements Batch C; none is hurting at today's two-table scale.

- **Multiple permissive policies — 69 WARN.** 68 of 69 come from the five
  `"anon all"` tables (each overlaps "Members read"/"DM …" for every role and
  action; the advisor counts role×action pairs, inflating 5 policies into 68
  warnings). The urgent security fix clears them. The 1 remaining is
  `stories` SELECT for authenticated ("Campaign DM and admin read attached
  story" + "owner all") — legitimate overlap, negligible cost. **Worth
  fixing via §1; otherwise noise.**
- **Auth RLS initplan — 52 WARN, 25 tables.** Policies call `auth.uid()`
  bare, so Postgres re-evaluates it per row instead of once per query.
  Mechanical fix: wrap as `(select auth.uid())`. No behavior change. Worth
  one migration batch, ideally before/at Batch C, prioritising the hot,
  growing tables: `characters` (4), `profiles` (4), `campaigns` (3),
  `campaign_members` (2), `character_map_knowledge` (4), ratings tables
  (4 each), `dm_animations` (4), `ai_dm_collection_answers` (3). At hundreds
  of tables this is the difference between policy checks being free and
  being a per-row tax on every list the app loads.
- **Unindexed foreign keys — 33 INFO, 23 tables.** Mostly achievement and
  AI DM tables (`achievement_story_activations` 4, `achievement_events` 3,
  `dm_events` 3, `battle_state` 2, `party_kick_votes` 2, `party_locations` 2,
  rest singletons incl. `campaign_members`, `campaign_players`,
  `campaign_invites`, `character_changes`, `push_subscriptions`). Cost shows
  up on joins and on parent-row deletes (full scan to check children).
  Indexes are cheap at this size; add them in the same migration batch as
  the initplan wrap. **Worth fixing, low urgency.**
- **Unused indexes — 16 INFO.** Do **not** drop on this evidence. Several sit
  on brand-new AI DM tables (`ai_dm_turns_campaign_idx`,
  `ai_dm_challenges_campaign_idx`, `ai_dm_answers_*`,
  `ai_dm_state_archive_campaign_idx`) that simply have not accumulated query
  history, and others (`quests_campaign_id_idx`, `maps_campaign_id_idx`,
  `campaigns_party_id_idx`, `party_members_user_id_idx`) are exactly the
  indexes hundreds-of-tables scale will want. Usage stats also reset.
  **Noise; revisit after real multi-table traffic.**

## Proposed fix order (slots against ORDER-OF-BUILD, not edited)

1. **New item, slot at the top of "Must-fix defects and foundations" —
   alongside items 1–3, before item 3's spirit ("private must mean private
   before more users arrive"):** the five-table `"anon all"` replacement
   migration (member-scoped writes + drop always-true policies), clone-
   rehearsed as DM and player, launched on Nathan's go per assembly line.
   It is the same trust theme as items 1–3 and smaller than item 4. If Nathan
   prefers not to disturb the queue, the latest defensible slot is with
   item 14 (trust and safety) — but it should not wait for subscriptions
   (item 16); it is a live hole today, just a low-value target today.
2. **Same migration or the next small one:** revoke anon EXECUTE on the
   trigger functions, `get_ai_dm_info`, `can_control_ai_dm`, and the
   achievement validators (after verifying `get_ai_dm_info`'s internal
   check). Rides with item 1's rehearsal.
3. **Nathan dashboard step, any time:** enable leaked-password protection if
   the plan includes it. Pairs naturally with his Phase 2 webhook dashboard
   session.
4. **Performance hygiene batch, slot with/just before Performance Batch C:**
   initplan wrap (52) + foreign-key indexes (33) in one rehearsed migration.
   No user-visible change; pure scale insurance.
5. **Verify-only audit, slot before item 16 (subscriptions):** internal
   authorization check on the sensitive authenticated RPCs listed in §2.
   Fits item 14's trust-and-safety window.
6. **Explicitly do nothing:** 19 RLS-no-policy tables, 109 authenticated-RPC
   warnings as a category, 16 unused indexes, the 1 `stories` policy overlap.

## Caveats

- Live policy/function bodies could not be read directly this session (the
  read-only SQL path was policy-denied); verification rests on the advisor
  output itself (live, today) plus the 2026-12-09 clone snapshot and
  migrations. The advisor confirming all five `"anon all"` tables today is
  the load-bearing fact; exact live policy text should be re-read in
  rehearsal before writing the fix.
- The 143-vs-138 reconciliation (five always-true-policy warnings in the
  dashboard but not the API response) is an inference from the exact count.
