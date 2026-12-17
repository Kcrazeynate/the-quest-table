# ORDER OF BUILD — The Quest Table (set by Nathan 2026-12-17)

The standing queue: one list of everything to fix, do, or build, in the most sensible order, including things already promised — "and stick to that." Working rule: work top to bottom; new ideas join the bottom unless Nathan moves them; the assembly line and launch gates still apply to every item as before. Builds do NOT start from this list alone — each still needs his go as usual, except items already under a go.

**In progress now**
0. Map Overhaul Batch A — built, checked, and rehearsed; report delivered in the Quest Table thread 2026-12-17 ~08:24 PT; launch waits for Nathan's go. The separate Emberford clean-up decision rides with that report, not part of the build.

**Must-fix defects and foundations**
1. Stuck update notice (fix-batch 125) — small, live, hits every user, and poisons trust in every later launch's update flow.
2. Silent delete failures (126) and the battle delete / Clear Battle resurrection (128) — same trust theme, small.
3. Campaign password actually enforces joining (sweep Lens 2 A1) — private must mean private before more users arrive.
4. Server-side move: push senders AND the Campaign State publisher off Rick's VM, server-side. Target state per Nathan: the product depends on nothing running on Rick's machine; Rick only writes and updates code. Also resolves the Home-reads-file vs State-tab-reads-database disagreement.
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
- **FIRST task for Nathan: the two Phase 2 database webhooks** (Supabase dashboard). Moved up by Nathan 2026-12-17 ~08:36 PT: "That should be one of the first things I do because that's holding up something that's already been completed." They finish the already-launched Phase 2/3 AI DM work rather than starting anything new, and come before the new builds on this list.
- Phone checks (full list in the Quest Table Testing thread).

**Long-range**
17. Other tabletop systems support (the standing personal goal) — resolves the landing-copy vs 5e-only-build gap (Lens 2 A3) by building, not rewording.
