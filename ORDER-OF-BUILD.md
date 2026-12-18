# ORDER OF BUILD — The Quest Table (set by Nathan 2026-12-17)

The standing queue: one list of everything to fix, do, or build, in the most sensible order, including things already promised — "and stick to that." Working rule: work top to bottom; new ideas join the bottom unless Nathan moves them; the assembly line and launch gates still apply to every item as before. Builds do NOT start from this list alone — each still needs his go as usual, except items already under a go.

**In progress now**
0. Map Overhaul Batch A — LAUNCHED as v492 on 2026-12-17 (Nathan's Go ~09:12 PT). The separate Emberford clean-up decision rides with the Batch A report, not part of the build — still Nathan's to make.

**Must-fix defects and foundations**
1. ~~Stuck update notice (fix-batch 125)~~ **SHIPPED v494 on 2026-12-17** (Nathan's go; page carries its own qt-build stamp, all version numbers move together at every deploy). Phone check still his: Reload once and the notice stays gone. Also shipped the same day on his go, outside this queue's order: fix-batch 141 (NPC leave fix) as **v495** — phone check #13 unblocked, retest his.
2. Silent delete failures (126) and the battle delete / Clear Battle resurrection (128) — same trust theme, small.
3. Campaign password actually enforces joining (sweep Lens 2 A1) — private must mean private before more users arrive.
4. Server-side move: push senders AND the Campaign State publisher off Rick's VM, server-side. Target state per Nathan: the product depends on nothing running on Rick's machine; Rick only writes and updates code. Also resolves the Home-reads-file vs State-tab-reads-database disagreement. **Progress (2026-12-18): Piece 1 (State route) LAUNCHED as v500** — readers moved to the database, the render address built (Decision 3 = B), gemini-ai v12, and the `dnd-hub-ai-dm-state-watch` hook disabled: the Campaign State publisher is retired. Remaining: the push-sender pieces (PLAN.md Pieces 2–6) on Nathan's go. All five server-side decisions ruled 2026-12-18 (pushes 24/7; product-only boundary; render address built; existing VAPID key moves to a server secret; shadow-first changeovers).
5. Conditions and concentration tracking (sweep Lens 2 B1) — foundational for AI DM correctness; include the self-explaining condition chip for new players (dual-audience rule).
6. Short AI DM test campaign (Nathan's pinned spec: 3–4 turns, a short battle, then awards, all the basic AI DM steps, and a poisoning so conditions get exercised) — proves item 5 and the full AI DM cycle. Built/run right after 5, not before.
7. One-tap Short/Long Rest (B2), with Nathan's ruling: the rest button prompts the player to roll hit dice if they need to, on BOTH rests; never auto-rolled.
8. Completion plumbing: quest completion pays its reward, keeps the giver/goal/reward fields at creation, writes to the Log, notifies the whole table, and sets the holding-pattern state until the next campaign (all Nathan's words). Battle endings made consistent: XP offered on every ending path, never lost, and human-run battles write to the Log.
9. Achievements checked at the moment of play (quest completion, battle clear, log effects, level-ups, AI DM turns) — rides on item 8's trigger points.
10. Human play visible to the AI DM: regular AI turns read the Campaign Log, and humans get a way to mark an NPC met (fix-batch 129).
11. Leftover defects batch: 127 (pending AI DM roll request never expires, not campaign-tied), 130 (State tools vanish before first State), 131 (Leave table still offered on ended campaigns' Profile cards), 132 (full-exit confirm count vs server with a pending character), 133 (Player-mode DM forms visible but silently inert).
12. Map overhaul batches B–J, in their designed order; fold the sweep's arrival-never-lifts-fog gap into the travel-reveal batch.

**Already-promised builds**
13. Narration voices for the AI DM (design ruled A on 2026-12-16; build on Nathan's go).
14. Trust and safety group: parental controls plus the age disclaimer/gate (Nathan's idea, 2026-12-17, checked against the AI providers' own age terms), privacy policy, terms, account deletion, data export (sweep Lens 2 A4). Must land before subscriptions charge anyone.
15. Pictures toggle honesty (Lens 2 A2): label it truthfully or build image generation — Nathan's call when reached.
16. Subscriptions build (master switch, admin ladder, promo windows, cohort rules) — only after item 14, and its own performance-polish gate still stands before anyone is charged.

**Standing items in Nathan's hands**
- ~~FIRST task for Nathan: the two Phase 2 database webhooks~~ **DONE 2026-12-17 ~09:26 PT** — Nathan created both in the Supabase dashboard (`ai-dm-messages`, `ai-dm-collection-answers`, timeout 10000); verified live and enabled from the database side. Phase 2 is fully wired; the app door is no longer the only path.
- Phone checks (full list in the Quest Table Testing thread).

**Long-range**
17. Other tabletop systems support (the standing personal goal) — resolves the landing-copy vs 5e-only-build gap (Lens 2 A3) by building, not rewording.

**Joined the bottom 2026-12-17 (phone-check findings, awaiting Nathan's placement/go — not reordered into the queue above)**
- Anon-all policy fix (advisor triage 2026-12-17): five tables (`battle_state`, `log_effects`, `party_locations`, `area_markers`, `music_state`) let anyone with the public anon key read/write/delete every row. Proposed at the TOP of must-fix beside items 1–3; Nathan's decision still pending (the original ask's "buttons first" option is moot — button sweep shipped v493, item 1 shipped v494).
- Fix-batch 135 (friend invite dropdown), 136 (Join Voice visibility), 137 (profile tables ordering, builds with 131), 138 (Campaign Settings navigation + no Delete campaign control — design first), 139 (delete-control findability), 140 (pop-up titles name their purpose), 142 (Story Creator rolling-d20 loading state), 143 (Story Creator "?" buttons borderless), 144 (auto-fill Enemies for existing stories — proposed, awaiting go), 145 (character sheet close arrow + tap-outside), 146 (AI Chat read-aloud playing state), 147 (AI Chat jump-to-bottom three taps), 148 (AI Chat top edge under iOS frosted strip), 149 (Campaign Log composer docked to bottom, auto-collapse on leave), 150 (Turn Log Posting-as omits tablemates), 151 (Campaign Log opens on newest entry; builds against 149's dock).
