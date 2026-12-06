# The Quest Table — Table Model Design

**Status: APPROVED (Nathan, 2026-12-05 ~13:27 PT). All 10 open-question recommendations in section 7 approved as written. Build proceeds in the phases in section 6; migrations and app diffs go to Nathan and his Copilot review before anything runs or deploys.**

**Decision (Nathan, 2026-12-04 ~22:52 PT): "Characters live on the table."**

## 0. The superseded migration — do not run it

`~/workspace/dnd-hub/migrations/party-move-carries-characters.sql` (19,941 bytes) is **SUPERSEDED by this rework and must NOT be run**. It was built to carry characters from a finished campaign into the next one, because characters were tied to a campaign. Under the table model characters no longer belong to a campaign at all, so there is nothing to carry. Running it would add a carry the new model does not need and would reintroduce the campaign coupling this rework removes. As of this writing it has **NOT** been run against the live database. If it ever is run anywhere, say so before building, because the design below assumes it never landed.

## 1. The model in Nathan's words

Nathan, 2026-12-04 ~22:50 PT:

> The site is called the Quest Table, so "share this campaign" should be "share this table". The party are the characters that sit at that table, and the campaign is the story on the table for the whole party to see. You don't have to change tables to put a new story on the table. It should feel like sitting at a table with friends to play DnD.

In plain language:

- **The TABLE is the persistent place where the party sits.** In the database, the closest thing to a table is the **party row** (`parties` table). A party has a name ("Nathan & Angela"), a join code, and a pointer to the story currently on it (`active_campaign_id`). The table does not go away when a story ends.
- **The PARTY is the characters that sit at that table.** The characters belong to the table, not to a story. Milo and Sylvie sit at the "Nathan & Angela" table. When the story on that table changes, Milo and Sylvie are already sitting there. Nothing moves.
- **The CAMPAIGN is the story placed on the table** for the whole party to see and play. A campaign row is a story: its quests, its log, its combat, its map, its music. A story can be finished, saved, reopened, or replaced. The table stays.
- **You do not change tables to put a new story on the table.** Starting a new campaign means: create a new story row, put it on the table (`active_campaign_id` flips to it). That is the whole operation. No character moves, no copy, no prompt, no "carry".
- **"Share this campaign" becomes "Share this table."** You invite people to sit at your table, not to a story. The invite is the table's join code.

### What this fixes

The bug that started this: Nathan tapped "Next campaign" on the completed couples campaign, the party moved to Dragon of Icespire Peak, and Milo stayed behind in the completed campaign. That happened because characters were tied to a campaign (`characters.campaign_id`), so a new story meant the characters were in the wrong place. The carry migration was a fix for the symptom. The table model removes the cause: a character's home is the table, so a new story can never leave a character behind.

It also removes a design consequence of the carry: after a carry, the completed campaign showed an empty roster (its characters had moved out). Under the table model the old story keeps its content (quests, log) and the roster shown with it is the table's roster, which is still sitting there. See section 5, "Opening an old story".

### What does not change conceptually

- A party still belongs to one story at a time (`active_campaign_id`). A story is still a campaign row.
- The party-per-room rules still hold: leaving a campaign only removes you from that campaign; joining the table's current story also joins the party; the party DM role auto-transfers on leave; the owner handoff on leave. Those rules are about **membership** (who is at the table, who is in a story). This rework is about **where characters sit**, which is a different thing. Section 4 spells out the difference, because it matters for leaving.

## 2. The schema change

### Current state (verified live 2026-12-04)

- `characters.campaign_id` (uuid, nullable). `NULL` means the character is in the vault. Non-null means the character is in that campaign.
- `UNIQUE (campaign_id, player)`: one character slot per player per campaign. The `player` column is the character's seat key (for example `nathan`, `angela`, or a `vault-…` key for vault characters). It is also what the app uses as the character's key on the sheet (`charByPlayer`, `myPlayerKey`).
- `FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE`: deleting a campaign **deletes** its characters. That is why the sole-owner leave path has to vault characters before deleting a campaign. It is a hazard the table model removes.
- `characters.status` is `pending` / `approved` / `rejected` (default `approved`). `join_mode` is `pending` while a character waits for DM approval. `dismissed` benches a companion.
- `characters.user_id` is the owner (nullable, `ON DELETE SET NULL`).

### The change (recommended)

Add one column:

```sql
alter table public.characters
  add column party_id uuid references public.parties(id) on delete set null;
create unique index characters_party_player_key
  on public.characters (party_id, player);
```

- **A character links to the table with `party_id`.** `party_id` set means the character sits at that table. `party_id` NULL means the character is in the vault. This is the same null-means-vault pattern `campaign_id` uses today, so the vault concept does not change.
- **The unique constraint becomes `UNIQUE (party_id, player)`.** One character slot per player per table. Postgres treats NULLs as distinct in a unique index, so vault characters (`party_id` NULL) never collide with each other. A player can have many characters in the vault and one seated at each table.
- **The `player` slot is assigned the same way as today**, but scoped to the table: `bring_vault_character` already derives a slot from the display-name slug and walks `-2`, `-3` until it is free. That collision check changes from `campaign_id = …` to `party_id = …`. The slot keeps meaning "this player's seat at this table".
- **What happens to `characters.campaign_id`: kept through the transition, dropped at the end.** It is read in ~30 places in the app and in a dozen RPCs, so it cannot be dropped in one step. The rollout (section 6) is: add `party_id` and backfill it, cut the RPCs and the app over to `party_id`, prove it live, and only then drop `campaign_id`, its foreign key, its unique constraint, and the `block_campaign_move` trigger. Keeping it during the transition is a safety net, not a second source of truth: once the RPCs are cut over, nothing writes it, and the drop is a cleanup.
- **Do not repurpose `campaign_id` to mean the party.** A column named `campaign_id` holding a party id would lie to every future reader. Add the honestly-named column and drop the old one.
- **No separate seat/join table.** The seat already lives on the character row (`player` slot, `join_mode`, `status`, `dismissed`). A join table would duplicate that. One column is the minimal change that matches the existing shape.

### RLS on characters (verified live 2026-12-04)

Today all four policies are keyed on `campaign_id`, with the same vault carve-out:

- "Members read": `(campaign_id IS NULL AND user_id = auth.uid()) OR is_campaign_member(campaign_id) OR is_admin()`
- "Own insert": `(campaign_id IS NULL AND user_id = auth.uid()) OR (is_campaign_member(campaign_id) AND user_id = auth.uid() AND status = 'pending') OR is_campaign_dm(campaign_id) OR is_admin()`
- "Own update": `(campaign_id IS NULL AND user_id = auth.uid()) OR (is_campaign_member(campaign_id) AND user_id = auth.uid()) OR is_campaign_dm(campaign_id) OR is_admin()`
- "DM delete": `(campaign_id IS NULL AND user_id = auth.uid()) OR is_campaign_dm(campaign_id) OR is_admin()`

Under the table model the policies are re-keyed on the table, using the `is_party_member` / `is_party_dm` helpers that already exist:

- "Members read": `(party_id IS NULL AND user_id = auth.uid()) OR is_party_member(party_id) OR is_admin()`
- "Own insert": `(party_id IS NULL AND user_id = auth.uid()) OR (is_party_member(party_id) AND user_id = auth.uid() AND status = 'pending') OR is_party_dm(party_id) OR is_admin()`
- "Own update": `(party_id IS NULL AND user_id = auth.uid()) OR (is_party_member(party_id) AND user_id = auth.uid()) OR is_party_dm(party_id) OR is_admin()`
- "DM delete": `(party_id IS NULL AND user_id = auth.uid()) OR is_party_dm(party_id) OR is_admin()`

That is the security heart of the rework: **who can see and touch a character is decided by the table, not by the story.** A character is readable by anyone sitting at its table. A player who is not at the table cannot read it, even if they are in the story another way. The `is_campaign_member` / `is_campaign_dm` / `is_campaign_owner` helpers stay, but they govern **story** access (quests, log, story settings), not characters.

During the transition (section 6, Phase A) the new party-based policies are added alongside the campaign-based ones, so nothing breaks before the cutover. The campaign-based policies are dropped in the cleanup phase, after the cutover is proven.

### Triggers on characters

- `block_campaign_move` (blocks `campaign_id` changes unless the `app.character_move` flag is set) is retired with `campaign_id`. It is replaced by the same pattern on the new column: a `block_party_move` trigger that blocks `party_id` changes unless the sanctioned-move flag is set, so a plain API update can never move a character between tables. Recommendation: reuse the existing `app.character_move` flag for this, so the RPCs that set it today keep working and there is one "sanctioned character move" flag, not two.
- `block_character_stat_change`: the DM branch today is `is_campaign_dm(OLD.campaign_id)`. Under the table model it becomes `is_party_dm(OLD.party_id)`: the table's DM can change a seated character's stats. The `character_move` branch allow-list (`campaign_id, join_mode, status, updated_at, revision`) becomes (`party_id, join_mode, status, updated_at, revision`). The player allow-list and the `character_change` / `slot_change` branches are unchanged in shape. Open question 4 (section 7) asks whether the DM role is per table or per story; the trigger assumes per table, which is the recommendation.
- `force_character_pending` (INSERT-only: a new character is `pending` unless the seater is the DM) stays, but its DM check becomes `is_party_dm` on the table the character is being seated at.
- `characters_bump_revision` is unchanged (it bumps `revision` on any update).

### What stays tied to the story (campaign)

These tables keep `campaign_id` and do not change. They are story content, not table content:

| Table | Why it stays on the story |
|---|---|
| `combatants` (`campaign_id`, `character_id`) | A fight happens in a story. The `character_id` link is the stable one; the `campaign_id` says which story the fight is in. |
| `battle_state` (`campaign_id`) | The turn tracker belongs to the story's fight. |
| `quests` (`campaign_id`) | Quests are the story's missions. |
| `messages` / log entries (`campaign_id`) | The log is the story's record. |
| `music_state` (`campaign_id`) | The mood/track belongs to the story being played. |
| `map_markers` (`campaign_id`) | Markers are on the story's map. |
| `campaign_members`, `campaign_players` (`campaign_id`) | Story membership is separate from table membership. |
| `character_changes`, `dm_events` (`campaign_id`) | The change log records which story was in progress when the change happened (see section 3). |
| `campaigns` itself | The story row. `party_id` on the campaign still says which table the story belongs to. `active_campaign_id` on the party still says which story is on the table. |

`party_members` and `party_kick_votes` are already table-scoped (`party_id`) and do not change.

## 3. How each affected RPC changes

Design level only, not full SQL. The rule for all of them: **a character's home is its table (`party_id`). The "current story" for anything a character does is derived from that table's `active_campaign_id`, never stored on the character.**

### The current-story derivation

```
-- for a character seated at a table:
select p.active_campaign_id
  into v_story
  from public.parties p
  join public.characters ch on ch.party_id = p.id
 where ch.id = p_character_id;
```

If the table has no active story (`active_campaign_id` is null, between stories), there is no current story. Combat cannot start, and a character change is logged with no story (or not logged to a story at all — see `apply_character_change` below). Nothing on the character row records the story; it is always looked up fresh from the table, so flipping the story can never leave a character pointing at the wrong one. That lookup is what makes "a new story moves nothing" true.

### RPC by RPC

**`bring_vault_character(p_character_id, p_target_campaign_id)` → seat a vault character at a table.**
Today it takes a campaign id, requires the character to be in the vault (`campaign_id` null), requires story membership, and assigns a fresh `player` slot scoped to that campaign (display-name slug, `-2`/`-3` on collision), landing `pending` unless the caller is the story's DM.
Under the table model it takes a **party id** instead: requires the character to be in the vault (`party_id` null), requires **party** membership, assigns the fresh slot scoped to that **party**, and lands `pending` unless the caller is the table's DM (`is_party_dm`). Nothing about a story is involved. This is the "bring a character to this table" call the app uses after the first-character prompt and from the vault. The name can stay (`bring_vault_character`) or be renamed to make the table target explicit; the parameter is what matters.

**`move_character(p_character_id, p_target_campaign_id)` → move a character between tables.**
Today it moves a character between campaigns, with guards: own character only, target exists and is not finished, caller is a member of the target, and both campaigns are between missions (no Active quests). It also deletes the mover's old campaign membership when they have no other character there and the old campaign is not in a party they belong to. The live version still has the owner ban; the superseded carry migration removed it, but that migration must not run (section 0).
Under the table model this becomes **move between tables**: parameters become `(p_character_id, p_target_party_id)`. Guards: own character only; target table exists; caller is a member of the target table; the caller has no character already seated at the target table (the unique `(party_id, player)` index is the backstop, and the RPC should raise a clear error first, as the carry-migration review already established for the campaign version). The "between missions" guard becomes: the old table's current story and the new table's current story must both be between missions (no Active quests), if they have a current story at all. The membership cleanup goes away entirely: moving a character between tables does **not** change party membership. A player who moves their only character off a table stays a member of that table (they can seat another character there) unless they separately leave the party. That separation is deliberate and is what section 4 is about.
The vault guard from the carry review stays, in table form: a vault character (`party_id` null) cannot be moved this way; it must be brought in with `bring_vault_character` so it gets a fresh slot. And the owner ban stays gone: no one is ever hard locked at a table (section 4).

**`kick_character(p_character_id)` → the DM takes a character off the table.**
Today it is owner-only (campaign owner, via `campaign_members` role `owner` or `campaigns.owner_id`), does combat cleanup in the character's campaign (`vault_character_combat`), writes combat HP back, and vaults the character (`campaign_id` null, `status` approved, `join_mode` null). The kicked player stays a member, so they can bring in another character.
Under the table model it becomes a **party-DM action**: the caller must be the table's DM (`is_party_dm` on the character's table). Combat cleanup runs against the table's **current story** (derived from `active_campaign_id`), not the character's campaign, because combat only ever happens in the current story. Then the character is vaulted (`party_id` null, `status` approved, `join_mode` null). The kicked player stays a member of the party, so they can seat another character. The DM's kick and the player's own leave (section 4) are the same vaulting with different initiators.

**`leave_campaign(p_campaign_id)` → leave a story.**
This is the most delicate one, because today it mixes three things: leaving a story, leaving the party (Q7: leaving the group's current room also leaves the group), and vaulting characters. Under the table model those separate:
- Leaving a **saved or finished story** (not the table's current story): removes the caller's membership in that story only. Their character stays seated at the table. Their party membership is untouched. The story's content stays for everyone else.
- Leaving the **table's current story**: this is leaving the game in progress. Recommendation: it is the same as leaving the table (the Q7 rule, carried over) — it runs the `leave_party` path below. Leaving the story that is on the table while staying seated at the table would leave a player at a table with no story to play, which is incoherent. So the current-story case leaves the table; the saved-story case just drops story membership.
- The **sole-owner-deletes-the-story** path simplifies drastically: if the caller is the sole owner of a story and leaves it, the story row is deleted (quests, log, combatants cascade away, as today) — but the characters are **not** vaulted and **not** touched at all, because they live at the table, not in the story. The table's `active_campaign_id` nulls itself through its foreign key when the story goes, as today. This removes the most fragile part of the current function (the vault-every-character loop before the delete).
- The **owner handoff** (earliest-joined other member becomes owner) stays exactly as today, because it is about story ownership, not characters.
- The **party-DM auto-transfer** when the party DM leaves the current room stays exactly as today, because it is about the party roster, not characters.

**`leave_party(p_party_id)` → leave the table as a player.**
Today it vaults the leaver's characters **in the current room only** (`campaign_id = v_current`), deletes their membership in the current room, and deletes their party membership. The DM auto-transfer and the sole-DM-deletes-the-party paths stay.
Under the table model it vaults **all** the leaver's characters at that table (`party_id = p_party_id`), because every character they have is at the table, not in one story. The current-story scoping goes away. It still deletes their membership in the table's current story (the story being played), and their party membership. Membership in saved stories is kept as history (they played those stories). The DM auto-transfer (earliest-joined other member) and the sole-member-deletes-the-party path are unchanged. Combat cleanup runs per character against the table's current story before vaulting, as today.

**`create_party_campaign(p_party_id, p_name, p_old_action, p_starter_id, p_expected_active_id)` → put a new story on the table.**
Today it is DM-only, locks the party, runs the stale-start check, ends or saves the old campaign, inserts the new campaign row, inserts `campaign_members` from `party_members` (DM becomes `owner`), **copies the old room's active NPC companions into the new room**, and flips `active_campaign_id`. The companion copy exists only because NPC rows were campaign-scoped.
Under the table model the companion copy **goes away**: companions are characters at the table (see below), so they are already there. Everything else stays: the DM-only gate, the party lock, the stale-start check, end-or-save of the old story, the new story row, the `campaign_members` insert from `party_members`, and the `active_campaign_id` flip. Characters do not move — there is no character code in this function at all any more. The function name can stay (`create_party_campaign` still creates a campaign for a party); its meaning is now "put a new story on the table". The end-or-save question stays too: it is about what happens to the old **story**, not to the characters.

**Companions.** NPC companion rows (`player` starting `npc_`) are characters, and under the table model they sit at the table like everyone else. That makes the Q4 design ("companions move with the party") automatic instead of a copy: the companions are already at the table when a new story goes on it. The DM recruits a companion by inserting a character row at the table (`party_id` set, `player = 'npc_…'`). The DM dismisses one by setting `dismissed = true` at the table, as today. One detail to resolve in implementation: `recruitmentLocked()` is true once a non-mechanics log entry exists, and the log is per story. Under the table model it should stay locked once the table has a companion seated or any story the table has played has a non-mechanics log entry, so putting a new story on the table does not unlock recruitment again. The app's companion loader (`loadCompanions`) is re-scoped from the story to the table.

**`set_party_active_campaign(p_party_id, p_campaign_id, p_old_action)` → put a different story on the table.**
Today it flips `active_campaign_id` to an existing campaign in the party, ends or saves the old one, and inserts party members into the new room's `campaign_members`. It never touched characters. Under the table model it is unchanged in shape: it is how the table reopens a saved story. Characters do not move, because they are already at the table.

**`join_campaign(p_campaign_id, p_code)` / `join_party(p_party_id, p_code)`.**
Both stay, with the same membership logic: joining a story that is the table's current story also joins the party (Q5), and joining a party adds the joiner to the current story's membership. The character seat is separate in both cases: after joining, the app offers to seat a character (vault bring-in or new), it is not automatic. No character code is added to either function.

**`apply_character_change`, `equip_spell`, `log_cantrip_cast`, `log_ritual_cast` (step-3/step-4 character RPCs).**
Today each takes a character id, reads `v_campaign := v_char.campaign_id`, authorizes with `is_campaign_member` / `is_campaign_dm` on that campaign, and logs the change to `character_changes` with that `campaign_id`.
Under the table model each derives the **table** from the character (`v_party := v_char.party_id`) and the **story** from the table's `active_campaign_id`. Authorization becomes `is_party_member` / `is_party_dm` for the character-level action (changing your own sheet, spending a slot, equipping a spell). The `character_changes` log entry keeps `campaign_id`, but it now means "the story in progress when the change happened" (the table's active story at the time), not "the character's campaign". If the table has no active story, the log entry's `campaign_id` is null. The log table itself does not change shape.

**`vault_character_combat(p_character_id, p_campaign_id)`.**
Unchanged in shape: it is already campaign-scoped for combat (it finds combatant rows for the character in a given campaign, writes HP back, removes them, passes the turn). What changes is the **caller**: instead of passing the character's `campaign_id`, callers pass the table's current story (`active_campaign_id`). Combat only ever happens in the current story, so that is always the right campaign. The legacy name-match path inside it (combatants with null `character_id`, matched by name) still works, because it matches on the character's name and the story's combatants, and it already guards against two characters in the same story matching the same name — that guard's `characters` subquery becomes party-scoped (characters at the same table) instead of campaign-scoped.

**`check_achievements`.**
Unchanged. It counts campaign rows by membership and ownership (created, completed, DM, hosted), and friend counts by campaign membership. None of that reads `characters.campaign_id`, so the table model does not touch it. The couples campaign still counts toward Nathan's completed/hosted/DM tiers when it is complete.

**`get_profile_scorecard`.**
Small update needed. Today it counts a player's characters and their highest level, and for non-owners it shows only characters in a **public campaign** with at least 2 members (it joins `characters` to `campaigns` on `campaign_id` and checks `is_public`). Under the table model a character's "public" status comes from its table's stories: recommendation is that a character shows to non-owners when its table's **current story** is public and has at least 2 members. The exact rule (current story only, or any story the table has played) is open question 9 in section 7; the scorecard is the one place it matters.

**`force_character_pending`, `is_campaign_*`, `is_party_*`.**
`force_character_pending` stays, re-keyed to `is_party_dm` (section 2). `is_campaign_member` / `is_campaign_dm` / `is_campaign_owner` stay for story authorization. `is_party_member` / `is_party_dm` already exist and become the character authorization helpers.

### Combatant linking and HP write-back, in one paragraph

A combatant row already links to a character by `character_id` (stable) and to a story by `campaign_id` (the story the fight is in). That does not change. What changes is how the app finds the characters to join to those combatants: it loads the **table's** characters (`party_id = currentParty.id`) and the **current story's** combatants (`campaign_id = active story`), and joins them on `character_id` (with the existing legacy name-match fallback for old rows with null `character_id`). HP write-back already flows combatant → character by id (`vault_character_combat`, and the app's own write-back patches HP by character id). Under the table model the write-back target is the same character row at the same table; only the story it is written back from is derived from the table instead of stored on the character.

## 4. Leaving the table — the no-hard-lock rule, carried into the table model

This is a requirement, not an afterthought. Nathan, 2026-12-04 ~22:53 PT: **a character should still be able to leave the table whenever they want.** This is the no-hard-lock rule (2026-12-04 ~22:37 PT: "no one should ever be hard locked in a campaign anymore") carried into the table model: **no character is ever trapped at a table.**

There are two different leaves, and the design keeps them separate. Confusing them is how the old model hurt people.

### 4a. A character leaves the table (seat-level)

The character takes itself off the table and goes back to the vault. The **player stays**. They are still a member of the party and still a member of the story on the table. They just have no character seated. They can seat a different character from their vault, make a new one, or bring the same one back later.

- **New RPC, e.g. `leave_table_character(p_character_id)`.** It is the character-level leave, and it is deliberately the smallest possible exit.
- **Own character only.** It locks the character row and checks `user_id = auth.uid()`, the same as `move_character` does today. Nobody can take someone else's character off a table (that is the DM's kick, below).
- **Works for the table owner's character.** The table owner (party DM) taking their own character off the table is allowed. Table ownership is about the party and the story, not about the character seat, so the character leaving changes no ownership and triggers no transfer. The owner stays the owner and the DM.
- **Works for the only character at the table.** If the last seated character leaves, the table stays and the story stays on it. The table simply has no characters seated until someone seats one. Nothing is deleted, nothing is transferred, no one is blocked. A table is the party, not its characters.
- **Works for a pending character.** A character waiting for DM approval was never seated; it goes back to the vault the same way.
- **No DM approval needed.** The DM cannot block a player from taking their own character off the table. That is what no-hard-lock means.
- **No mid-mission guard.** The current `move_character` requires both campaigns to be between missions. The character leave has no such guard: a character can leave whenever they want, including mid-mission. If the table's current story is mid-mission and the character is in combat, the combat cleanup below handles it. The no-hard-lock rule wins over the between-missions rule for leaving. (If Nathan wants a guard here after all, that is a decision, not an oversight — see open question 7.)
- **Combat cleanup.** If the character has combatant rows in the table's **current story**, the leave runs `vault_character_combat` against that story first: combat HP is written back to the character, its combatant rows are removed, and the turn passes to the next fighter if it held the turn. The story is derived from the table's `active_campaign_id` at call time. If the table has no current story, or the character is not in combat, there is nothing to clean up.
- **The vaulting itself.** Under the `app.character_move` flag (so the `block_party_move` trigger allows it): `party_id = null, status = 'approved', join_mode = null, updated_at = now()`. The character keeps its sheet, XP, gold, and items — the same as the current leave/kick vaulting.
- **No membership changes.** The player's `party_members` row stays. Their `campaign_members` row in the current story stays. Their role (including party DM) stays. The only thing that changes is the character's seat.
- **App affordance.** A "Leave the table" button on the character card (next to Edit), visible to the character's owner. Confirm dialog, in plain language: "Take [name] off the table? They go back to your vault. You stay at the table and can bring in another character." After the leave, the party view refreshes. This is distinct from the DM's "Kick out" button, which is the DM-initiated version of the same vaulting.

### 4b. A player leaves the party (party-level)

This is the existing `leave_party`, re-scoped to the table. The **player** leaves the table entirely:

- All of the leaver's characters at that table go to the vault (not just the ones in the current story — under the table model they are all at the table). Combat cleanup runs per character against the current story first.
- Their `party_members` row is deleted. Their membership in the table's **current story** is deleted. Membership in saved stories is kept as history.
- If they were the party DM and others remain, the DM role passes to the earliest-joined other member (unchanged, and the story ownership syncs with it, as today). If they were the sole member, the party is deleted (their characters are already vaulted, so nothing is lost).
- Kick votes involving the leaver go too (unchanged).

### 4c. How the two leaves interact

| | Character leaves the table (4a) | Player leaves the party (4b) |
|---|---|---|
| What goes to the vault | That one character | All of the leaver's characters at the table |
| Party membership | Stays | Deleted |
| Story membership | Stays | Deleted for the current story; kept for saved stories |
| Party DM role | Stays (even if it is the DM's own character) | Transfers to the earliest-joined other member, or the party is deleted if sole |
| Needs DM approval | No | No |
| Mid-mission guard | No | No (leaving is leaving; the existing leave paths have no mission guard) |
| Who can do it | The character's owner | The player themselves |

The practical case this unlocks: a player at the table wants to swap characters — take Milo off the table and bring Borg in — without leaving the party, without asking the DM, and without touching anyone else. Today that is a move between campaigns with a mission guard and a membership side effect. Under the table model it is two small steps: leave the table with Milo (vault), bring Borg in from the vault (seat at the table). Neither step touches membership.

### 4d. The DM's kick, for comparison

`kick_character` is the DM-initiated version of the same vaulting: the **party DM** takes a character off the table (combat cleanup in the current story, then vault). The kicked player stays a member of the party, so they can seat another character. The difference from 4a is only who initiates it. The DM cannot kick themself out of the table by kicking their own character — that is 4a, and it leaves their DM role untouched. The DM can only be removed from the table by leaving the party (4b) or being removed as a member, which is the existing `remove_party_member` path.

## 5. How the app changes

The app is `~/workspace/dnd-hub/app.js` (17,767 lines, v265 live). About 30 places query `characters` by `campaign_id`. The change is mechanical in shape but wide: every character read switches from the story to the table, while every story-content read stays on the story.

### A table id alongside the campaign id

Today the app has `campaignId()` (the current story, `currentCampaign.id`) and `currentParty` (the party of the current campaign). The table model adds a `tableId()` helper returning `currentParty.id`, and character queries switch to it:

```js
// before (story):
db.from("characters").select("*").eq("campaign_id", campaignId())
// after (table):
db.from("characters").select("*").eq("party_id", tableId())
```

The campaign id keeps being used for everything story-scoped: quests, log, combatants, battle_state, music_state, map markers, campaign members. Only character reads move. `switchCampaignInPlace` keeps its shape (it re-resolves memberships and clears per-campaign caches), but the character prompt it offers at the end is the table-scoped one below, and the "per-campaign caches" it clears now include the table's character cache, which is re-read for the new story's table (usually the same table, so the characters are already there).

### Home party view and Characters tab

- `loadHomeParty` (today: `characters` where `campaign_id = campaignId()`) becomes: characters where `party_id = tableId()`. Pending approvals are the table's characters with `join_mode = 'pending'`; the DM approves them **at the table**, and they appear in the party from then on, in every story the table plays. The "No party yet" empty state means the table has no characters seated, not that the story has none.
- `loadCharacters` (the Characters tab) is the same switch. The player list is built from the table's characters. `charByPlayer` / `charPlayers` keep their shape, now keyed by the table. The `PLAYERS` fallback (the `nathan`/`angela` empty cards) is couples-campaign-specific and should be re-examined: under the table model the empty cards belong to the table, not the story, so the fallback keys off the party, not `campaignId() === COUPLES_CAMPAIGN_ID`.
- `refreshDmScreen` (the DM screen) loads the **table's** characters and the **current story's** quests, log, combatants, and battle state. Same split as the player Home: roster from the table, story content from the story.
- `charCard` and the stat writes (HP, slots, spells, level, inventory) patch by character id. The places that today scope an update by `.eq("campaign_id", …).eq("player", …)` scope by `.eq("party_id", …).eq("player", …)` instead, and the upsert `onConflict: "campaign_id,player"` becomes `onConflict: "party_id,player"`. The sheet itself does not change.

### The first-character prompt

`promptFirstCharacter` gets much simpler, because the case it was built for — "you have a character, but it is in the wrong campaign" — stops existing. It fires only when the player has **no character at this table**:

- If they have a character in the vault: "You have no character at this table yet. Bring one from your vault, or make a new one."
- If they have a character at **another table** and none here and none in the vault: offer to move it to this table (the between-tables move), or make a new one. The move takes it off the other table; the warning text changes from "leave that story behind" to "leave that table".
- If they have nothing anywhere: offer to make a new character.
- If they already have a character at this table: nothing. It is already sitting there, whatever story is on the table. This is the case that matters most: when the table puts a new story on, **no prompt fires at all**, because the characters are already at the table. The "Next campaign" flow stops being a moment where anyone can be left behind.

`offerCharacterMove` becomes the between-tables move: same confirm-then-`move_character` shape, but the old place is named as a table and the new place is this table, and the "leaves your party" wording goes away (moving a character does not change party membership any more). `renderMoveCharacterButton` ("Your character is in [another campaign]") becomes "Your character is at [another table]", shown when the player has a character at a different table and none at this one. The vault-character quirk the carry review found (the button could show a vault character because `campaign_id` null passed its filter) is fixed by the same change: the filter becomes `party_id` null (vault) vs. set (at a table), so a vault character is never offered as a move.

### "Share this table"

- `index.html:317`: the button label `Share this campaign` becomes `Share this table`. The hint at `index.html:812` changes with it ("Share this table with an invite link. A private table still needs its join code; a public table lets anyone with the link join.").
- The button stays DM-only (it hands out the invite link). What it hands out changes: today it is the campaign's invite link/code; under the table model it is the **table's** invite link and join code (the party already has a `join_code`). The link format is open question 10: the current join link is `?join=<campaign_id>` and the party join intent key already exists (`hub-party-join-intent`), so the table link should reuse the party join path rather than invent a third one.
- The Campaign settings button next to it stays as it is (it is story settings).

### The Next campaign / new-story flow

- The "Next campaign" button on a completed story (DM-only, `home-next-campaign-btn`) becomes **"Next story"**. Recommendation: rename it, because the model word for a campaign is "story" and the button's job is to put a new story on the table. Its hint becomes: "This story is complete. Pick the next story from the Mission Board and it goes on the table with this party." The flow is unchanged in shape (it sets `nextCampaignPartyId` and opens the Mission Board; the start flow fixes the party), and `create_party_campaign` puts the new story on the table and flips `active_campaign_id`. **Characters do not move, are not copied, and no prompt fires.** The whole point is that the party is already sitting there.
- The start flows (board story start, starter start, own-story start, party-list new campaign) keep the Player / DM role picker. The role choice is stored per user per **party** now, not per campaign (see below), because the DM runs the table.
- The party-switch modal ("Choose what happens to the current campaign: end or save") stays, but its wording is about the **story**, not the party: the old story is ended or saved; the table and its characters are untouched either way.

### Opening a completed or saved story

The Home campaign picker (view-only since v257) lists the campaigns the player is in. Under the table model it lists the **stories on this table** — the table's campaigns, current and saved — so a player can open an old story to look at it. Picking one switches the **view**, not the table's active story (the DM changes the active story through the switch flow, as today).

What an old story shows, under the table model:

- **Story content from the story row:** its quests, its log, its combatants, its map, its music state. That is all still keyed by `campaign_id`.
- **Roster from the table:** the characters shown are the table's current characters, because characters live at the table. An old story does not have its own roster any more.

That is a deliberate consequence, and it is open question 3: if Nathan wants an old story to show the characters who played it (a historical roster), that is a snapshot feature and is not in this design. The recommendation is the table's current roster, because the table is the persistent thing and the story is just content.

### Role choice: per table, not per story

The Player / DM choice (v257) is stored per user per campaign in localStorage (`hub-role-<userId>:<campaignId>`). Under the table model the DM runs the **table**, so the choice should be stored per user per **party** (`hub-role-<userId>:<partyId>`). `myRoleChoice` / `setMyRoleChoice` and `deriveHubMode` change their key accordingly. Existing stored choices are per campaign; the app should fall back to the old key once (so a DM does not silently become a Player on the cutover) and then write the new key, or simply re-derive from the table's characters (a player with a character at the table is a Player; the party DM with no character there is the DM). The DM screen gating (`isActingDm`) is unchanged in shape.

### Music, Realtime, and polls

- Music stays story-scoped (`music_state` by campaign). When the table puts a new story on, the music switches to that story's state, which is already what happens on a campaign switch. No change.
- The polls (`pollDmEvents`, `pollCharacterChanges`, `pollBattleState`) are per campaign today. Under the table model the character-changes poll is table-scoped (it watches the table's characters) while the DM-events and battle-state polls stay story-scoped (the current story). The Realtime channel filters change the same way. This is an implementation detail, not a model decision.
- The DM screen's private AI chat key (`hub-dm-ai-chat-<userId>:<campaignId>`) should become per table (`…:<partyId>`), since the DM's notes belong to the table they run, not to one story.

## 6. Migration and rollout

### The data move, for the live data (verified 2026-12-04)

There are 6 characters live. The backfill is: a character's new `party_id` is the `party_id` of the campaign it is in today. Vault characters stay vault.

| Character | Today (campaign) | After (table) |
|---|---|---|
| Milo Thornwhistle | Nathan & Angela `a752cf4c` (completed) | Nathan & Angela table `a84ec9c9` |
| Sylvie (Sylvara Dawnmere) | Nathan & Angela `a752cf4c` (completed) | Nathan & Angela table `a84ec9c9` |
| Bram Ironwood (`pending`) | new test `a3b87b1a` | new test table `3602345e`, still `pending` |
| Borg Wolfmaw | vault | vault (`party_id` null) |
| Cassian Ashford | vault | vault (`party_id` null) |
| Faelar Galanodel | vault | vault (`party_id` null) |

Note what this means: Milo and Sylvie are in the **completed** couples campaign today, while the table's active story is Dragon of Icespire Peak (`be05183e`, which has no characters). After the backfill they sit at the "Nathan & Angela" table, whose current story is Icespire Peak — so they are in the new story without any move. That is the whole point. Bram stays `pending` at the "new test" table (his approval is a table matter, not a story matter).

Edge case the migration must handle even though it does not occur live today: a character in a campaign whose `party_id` is null (a standalone story with no table). Recommendation: assert zero such characters at migration time; if any exist, leave their `party_id` null (vault) and list them for Nathan, rather than inventing a table for them. Do not silently create parties.

### Phase A — additive schema, backfill, RLS (no behavior change)

1. Add `characters.party_id` (nullable, FK `parties(id) ON DELETE SET NULL`) and the unique index `characters_party_player_key (party_id, player)`.
2. Backfill: `update characters set party_id = campaigns.party_id from campaigns where characters.campaign_id = campaigns.id`. Verify: every non-vault character has a `party_id`; every vault character has `party_id` null; the counts match the table above; no character is left with a `party_id` pointing at a party it is not a member of (check `party_members`).
3. Add the party-based RLS policies alongside the campaign-based ones (both sets active, so old reads and new reads both pass). Add the `block_party_move` trigger alongside `block_campaign_move`.
4. Do **not** change any RPC or any app code in this phase. Nothing behaves differently. This phase is safe to run on its own.

Verify live after Phase A: the 6-character table above holds; a table member can read the table's characters through the new policy (test as the member, not as postgres); the app is unchanged and still works (it still reads by `campaign_id`, which is still populated).

### Phase B — RPCs and app, one version, coordinated

This is the cutover. It ships as one version (the next version number after v265), and the migration and the deploy are coordinated: Nathan runs the migration in the SQL editor, Rick deploys the app immediately after. The window between them is brief, and the site is a small friends-and-family app, so a short window where the old app calls the new RPCs (or vice versa) is acceptable — but it should be minutes, not hours, and Nathan and Rick should test right after.

1. Rewrite the RPCs to `party_id` as designed in section 3 (bring, move-between-tables, kick, leave_campaign, leave_party, create_party_campaign without the companion copy, set_party_active_campaign unchanged in shape, apply/equip/cast re-keyed, `leave_table_character` new, `vault_character_combat` callers updated, `get_profile_scorecard` public rule updated, `force_character_pending` re-keyed, `block_campaign_move` retired in favor of `block_party_move`). Grants restated (revoke public/anon, grant authenticated) as in every migration.
2. Deploy the app with the section 5 changes in the same version: character reads by `party_id`, the simplified first-character prompt, the between-tables move button, "Share this table", "Next story", the "Leave the table" button, the per-party role key, and the DM screen split.
3. Do **not** drop `campaign_id` in this phase. It stays populated (stale but harmless) as a safety net. If Phase B has to be rolled back, the old app and old RPCs can be restored and `campaign_id` is still there.

Verify live after Phase B, in order:
- The table's characters load on Home and in the Characters tab for each of the three tables.
- A new story goes on a table (start one from a completed story, or switch the active story): the characters are already there, no prompt fires, no character is duplicated, and the old story still opens with its quests and log.
- A vault character can be seated at a table (bring-in), lands `pending` for a non-DM, and the DM can approve it at the table.
- A character can be moved between tables (move), and a character can leave the table (section 4a) including the table owner's character and the only character at a table. The player stays a member after a character leave.
- The DM can kick a character off the table, and the kicked player stays a member.
- Leaving the party vaults all of the leaver's characters at that table, and the DM role transfers as before.
- A sole owner leaving a story deletes the story but **does not** vault or delete the table's characters.
- RLS: a non-member cannot read a table's characters; a table member can; a vault character is readable only by its owner.

### Phase C — cleanup (later, after Phase B is proven)

Only after Phase B has been live and used for a while, with no reverts:

1. Drop `characters.campaign_id`, its foreign key, its unique constraint, and the `block_campaign_move` trigger.
2. Drop the campaign-based RLS policies on `characters` (the party-based ones are the only ones left).
3. Remove any remaining `campaign_id` reads on characters from the app (there should be none left; this phase is a grep-and-confirm).
4. Delete the superseded carry migration file from `migrations/` (or move it to an `archive/` note) so no one runs it by mistake. It must never be run.

Verify live after Phase C: the app works end to end; `characters` has no `campaign_id` column; the 6-character table still holds; a fresh sign-in and a fresh character creation work.

## 7. Open questions for Nathan

These need his call. Recommendations are given; they are not decisions until he says so.

1. **Can a character sit at two tables at once?** Recommendation: no. One table at a time, the same as one campaign today. A character is one sheet; moving it to another table takes it off the first. The unique `(party_id, player)` index and the move guards enforce it.
2. **What happens to a character when its table's story is deleted?** Recommendation: nothing. The character stays at the table. Deleting a story only deletes story content. The sole-owner-leaves-story path no longer vaults characters.
3. **Should opening an old/completed story show the table's current roster, or the roster from when that story was played?** Recommendation: the table's current roster. The table is the persistent thing; the story is content. A historical roster would be a snapshot feature and is not in this design.
4. **Is the DM role per table or per story?** Recommendation: per table. The DM runs the table; the story is just what is on it. The role choice key becomes per party, and `is_party_dm` governs character stat changes. (This changes the v257 modes storage from per-campaign to per-party.)
5. **"Next campaign" button: rename to "Next story"?** Recommendation: yes. It matches the model (a campaign is a story), and the button's job is to put a new story on the table.
6. **Do NPC companions sit at the table too?** Recommendation: yes. They are part of the party, so they are already there when a new story goes on. The companion copy in `create_party_campaign` goes away, and recruitment stays locked once the table has a companion or any of its stories has a log entry.
7. **Character leave mid-mission: really no guard?** Recommendation: no guard. The no-hard-lock rule ("whenever they want") wins; the combat cleanup handles the in-combat case. Confirm this is what he wants, because it is a deliberate choice to let a character walk off the table in the middle of a mission.
8. **One character per player per table?** Recommendation: yes, the same rule as today (one per campaign). A player can have many characters in the vault, but only one seated at each table. The character limits and pricing (free = 1 character total, and so on) are about total characters, not per table, and do not change.
9. **Scorecard "public character" rule: current story only, or any story the table has played?** Recommendation: the table's current story being public with at least 2 members. This is the one place the table/story distinction shows up in the profile scorecard.
10. **The table invite link format?** Recommendation: reuse the party join path (the party already has a `join_code`, and the `hub-party-join-intent` key exists). Do not invent a third join link format. The exact URL shape is an implementation detail, but it should be the table's link, not a story's.

## 8. What is explicitly NOT changing

- **Story content.** Campaigns (stories), quests, log/messages, combatants, battle_state, music_state, map markers all stay campaign-scoped. The story is still a campaign row, and a story still has its own quests, log, fights, and music.
- **The party-per-room rules that still hold.** A party belongs to one story at a time (`active_campaign_id`). Leaving a campaign only removes you from that campaign. Joining the table's current story also joins the party. The party DM role auto-transfers on leave, and story ownership hands off to the earliest-joined member. The one-DM-per-party index stays. These are membership rules; this rework does not touch them.
- **Achievements.** They count campaign rows by membership and ownership. Nothing about them reads `characters.campaign_id`, so they are untouched.
- **The Mission Board, the Story Creator, and ratings.** They deal with stories (and their player-facing blurbs), not with where characters sit.
- **Music.** Story-scoped, as today. Putting a new story on the table switches the music to that story, as a campaign switch already does.
- **The vault.** Still the place a character lives when it is not seated anywhere (`party_id` null, same as `campaign_id` null today). Bring-in, new-character creation, and the vault UI do not change in concept.
- **Friends and profiles.** The friends system, campaign invites, notifications, and the scorecard tabs are unchanged, except for the one scorecard rule in open question 9.
- **The DM tools and the Story Creator's AI.** The DM AI's job (creating story, then running the campaign for the people the DM hosts) does not change. The DM screen is the same screen, fed by the table's roster and the current story's content.
- **The "Share this campaign" button's DM-only gating.** Only the label and what it hands out change (the table's invite, not a story's). It stays DM-only.

---

*Research basis (all verified live 2026-12-04 unless noted): `characters` columns and constraints, `parties` / `campaigns` columns, `characters` RLS policies, the live definitions of `move_character`, `bring_vault_character`, `kick_character`, `leave_campaign`, `leave_party`, `create_party_campaign`, `set_party_active_campaign`, `join_campaign`, `join_party`, `vault_character_combat`, `block_campaign_move`, `block_character_stat_change`, `block_last_owner_leave`, and the `is_campaign_*` / `is_party_*` helpers (via `~/workspace/dnd-hub/mgmt_query.py`); `~/workspace/dnd-hub/app.js` character reads (loadHomeParty, loadCharacters, promptFirstCharacter, offerCharacterMove, renderMoveCharacterButton, charCard/stat writes, refreshDmScreen, switchCampaignInPlace); the live character counts (6 total: 2 in the completed couples campaign, 1 pending in "new test", 3 in the vault); the three live parties and their active stories; and the superseded carry migration `~/workspace/dnd-hub/migrations/party-move-carries-characters.sql` (19,941 bytes, NOT run).*
