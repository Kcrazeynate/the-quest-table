# Table Model Phase B — Independent Review (Rick, 2026-12-05)

Verdict: HOLD. Run only after blockers are fixed and decisions made.
Findings only; no files edited during review, no SQL writes, nothing
deployed. Live verification was read-only SELECTs plus app-source
checks.

## Blockers

1. Reconcile resurrects legacy-vaulted characters. Legacy leave/kick
   set only campaign_id null, leaving stale party_id; repair uses
   coalesce(c.party_id, ch.party_id) and mirror re-seats them.
   Fix: campaign_id IS NULL -> party_id = NULL unconditionally,
   before duplicate check and repair.
2. Direct campaign DELETE cascades into seated characters. Live FK
   ON DELETE CASCADE, Owner delete policy + DELETE grant, no DELETE
   trigger. Fix: revoke direct delete or BEFORE DELETE mirror guard.
3. Direct character INSERT can break the mirror: Own insert policy
   does not constrain campaign_id. Fix: campaign_id null or party's
   active_campaign_id, all branches.
4. Sole-owner delete of active story can strand leaver seated but
   no longer a member. Fix: vault leaver's table characters when
   deleted story was active.
5. Membership repair is status-blind (pending/rejected/dismissed
   owners regain access). Fix: approved only. Angela is table DM in
   data; Nathan must explicitly call who is DM before cutover.
6. Null-story character_changes rows are write-only: SELECT policy
   is campaign-member keyed, no party_id column. Decision: add
   party_id + party policy/app reads, or accept invisible
   between-stories logs with in-session-only undo.
7. Rollout/cached clients understated: renamed RPC params break old
   clients indefinitely; old creation/recruit inserts RLS-denied.
   Needs all-players-hard-refresh step. App-change list misses
   anchors (my-character read, change history/poll/Realtime,
   saveChar mirror, share handlers, role-key sites, vault
   classification).

## Smaller fixes

Companion dismissal permanent / kick orphaning; bring-vs-move
asymmetry (second character, DM pending); locking races on party
row and set_party_active_campaign DM recheck; party-delete race;
leave_party sole non-DM empty party; approval status split
(join_mode vs status); fire_dm_animation/validate widening and
split DM authority; undo stale at every story switch; scorecard
count source confirm; validate_combatant_character grant;
force_character_pending insert gaps; run-once non-idempotent,
post-check gaps, no table locks (off-session load-bearing).

## Could not verify

Signed-in runtime behavior needs real sessions and the throwaway
table test. No staging database. Phase B app build does not exist
yet.
