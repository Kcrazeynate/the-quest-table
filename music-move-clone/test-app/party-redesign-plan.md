# Party / Campaign Redesign Plan

**Status: PLAN ONLY. Nothing here is built. No code changed, no migration written, nothing deployed.**
**Written:** 2026-12-04. **Approves the plan:** Nathan, before any building starts.
**Code review gate (Nathan, 2026-12-04):** "I want to review the code before we launch." The build must be presented as a code diff for his review (and his Copilot review) before anything is run or deployed. No deploy without his code review first.

## Nathan's words — the model this plan implements

Locked 2026-12-03:
- (a) A party is the characters playing together (Milo + Sylvie + companions), NOT the player accounts. Membership and ownership follow the characters.
- (b) A character can be removed from a campaign at any time. The consequence is losing its story save in that campaign.
- (c) A campaign is a story. It carries a party (or individual characters) through that story.
- (d) The same party can transfer to a different campaign and continue into the next story.
- (e) Party limit = character limit per tier (free = 1 character / 1 party; non-subscriber up to 3 / 3; subscriber $5/month up to 10 / 10), counting EVERY party you are in whether you host as DM or play as a regular player. Character limits are recorded, not enforced.

Added 2026-12-04 (the "rooms" rule, which triggered this plan):
- "You should be able to leave a campaign without it forcing you to leave a different campaign. They should be independent."
- "Campaign should be like rooms that you have your players in that can be in a party in that room."
- "Completely independent of any other party, you have in any other campaigns."

So: **a campaign is a room. A party is the group of players and characters in that ONE room. A party belongs to ONE campaign at a time. Leaving a campaign only removes you from that campaign, never from another.** A party can move to a new room later (transfer), but it only lives in one at a time.

## The problem today

Right now one party object spans two live campaigns. The party "Nathan & Angela" (`a84ec9c9`) is the party for BOTH the campaign "Nathan & Angela" and the campaign "new test". Because the party is the unit that leaving operates on, tapping Leave on "new test" removes you from the whole party, which means both campaigns. That is the bug Nathan hit on 2026-12-04: the dialog (fixed in v261 to say so honestly) still could not offer what he actually wanted, which is to leave one room and stay in the other.

Two more symptoms of the same shape, found while reading the live data:
- Rick is a member of the "new test" campaign but is NOT a member of the party. Joining a campaign directly (the way he joined the public "new test") adds you to the campaign only, not to the party. So the room and the group disagree about who is in them.
- "The Vanishing Soul" campaign (mentioned in earlier notes as standalone with Nathan as sole member) no longer exists in the live database at all. Nothing to migrate for it; see the data inventory at the end.

## 1. Target model — the rooms

- **A campaign is a room.** It is one story, played in one place. It has its own members, its own characters, its own story save, its own log, map, music, and battle state. Rooms are independent: what happens in one room never touches another room.
- **A party is the group in one room.** It is the players and characters playing together in that room right now. It has a name, a DM, a join code, and a roster. It is the group, not the room.
- **One party, one live room at a time.** A party can only be in one unfinished campaign at a time. When the group finishes a story and starts the next one, the party moves rooms: the old room is ended or saved, and the party's pointer moves to the new room. The old room keeps its link to the party as history (see open question 2).
- **Leaving a room only leaves that room.** Tapping Leave on a campaign removes you from that campaign only: your characters in that room go back to your vault, your membership in that room ends. It never removes you from any other room, and it never removes anyone else.
- **Leaving the group leaves the room the group is in.** "Leave party" means leaving the group itself. That takes you out of the room the group is currently in, and out of the group's roster. It does not touch finished rooms the group played in before (those are finished books, not rooms you are in), and it does not touch any other group you belong to.
- **Characters belong to rooms, not to groups.** A character lives in one campaign. The party in a room is the set of characters in that room. Moving a character to a different room is a separate action with its own rules (see the `move_character` note in section 3).

### Where the locked design and the rooms rule meet

- Rule (d) ("the same party can transfer to a different campaign") and the rooms rule do NOT conflict, as long as transfer means MOVE: the party leaves one room and enters another. It only conflicts if transfer were read as "be in two rooms at once", which the rooms rule forbids. **The rooms rule wins for simultaneous presence; transfer is a move.**
- Rule (a) ("membership follows the characters") and the existing roster table (`party_members`, keyed by player account) pull in different directions. Resolution in this plan: the roster stays as the group's membership list (it is needed for the DM role, join codes, and kick votes), and the playing party in a room is the characters in that campaign. When the group starts a new room, the roster is copied into that room's membership, which is what the start flow already does. The two agree because joining a room joins the group (see open question 5).
- Rule (e) (party limit = character limit) does not conflict with anything here. It stays recorded, not enforced, unless Nathan answers question 3 otherwise.
- The v257 "Next campaign" flow (finish a story, pick the next one from the board, same party starts it) is the transfer/move in action. It already works this way and stays.

## 2. Data model changes

No tables are deleted. Two things change, and one new guard is added.

| Table | What it is | Change |
|---|---|---|
| `parties` | The group's identity: name, join code, who created it, and `active_campaign_id` (the room the group is in right now) | No column changes. `active_campaign_id` keeps its meaning: the group's current room. |
| `party_members` | The group's roster: which players belong to the group, and who is the DM | No column changes. Its meaning narrows: it is the roster of the group, not a pass into every room the group ever played in. |
| `campaigns` | A room: name, owner, `party_id` (which group is playing in it), `completed_at` (when the story ended) | No column changes. New guard (below): a party can only be linked to ONE unfinished campaign at a time. |
| `campaign_members` | Who is in each room, and their role there (owner / player) | No changes. **This is the source of truth for "who is in this room."** |
| `characters` | A character, in one room (`campaign_id`) or in the vault (`campaign_id` null) | No changes. The party in a room is the characters in that room. |
| `campaign_players` | History: who joined each room and when they left (`left_at`) | No changes. A trigger already keeps it in step with `campaign_members`. |
| `party_kick_votes` | Kick votes inside a group | No changes. Votes are about the group, not a room. |

**The new guard:** a partial unique index on `campaigns(party_id)` that applies only where `completed_at IS NULL`. In plain words: the database itself refuses to let one party be linked to two unfinished campaigns. This is the rule that would have prevented the current shared-party state. It is cheap, it is enforceable in the database, and it is the single most important structural change in this plan.

**What stays as the source of truth:**
- "Who is in this room?" — `campaign_members` for that campaign, plus `characters` for the playing party.
- "Who belongs to this group?" — `party_members` for that party.
- "Which room is this group in right now?" — `parties.active_campaign_id`.
- "Which group is playing in this room?" — `campaigns.party_id`.

## 3. Rule changes (the database functions)

These are the stored rules the app calls. Each one is listed with what happens to it. No new tables are needed; the changes are behavior inside the existing functions, plus the index above.

- **`leave_campaign` — CHANGES (the core fix).** Today it refuses outright when a campaign has a party: "That campaign is in a party. Leave the party instead." That refusal goes away. It works on ANY campaign, party or not, and it touches ONLY that campaign: your characters in that room go to the vault, your membership in that room ends, your `left_at` is stamped for that room only. The owner rules stay exactly as they are: if you own the room and others remain, ownership drops to the earliest-joined other member; if you are the only member, your characters vault and the room is deleted. New detail: if the room you leave is the party's current room, you also come off the group's roster (see open question 7 — the recommendation is yes, leaving the room the group is in means leaving the group; you can rejoin).
- **`leave_party` — CHANGES (narrows).** Today it removes you from the party AND from every campaign the party ever had, vaulting your characters in all of them. Under the new model it removes you from the party and from the party's CURRENT room only. Characters in finished rooms the group played in before stay where they are: those are finished stories, not rooms you are in. The DM rules stay: a DM cannot leave while others remain (transfer the DM role first); a sole-member DM leaving deletes the party, and the current room goes standalone (its `party_id` becomes null — the database already does this automatically).
- **`remove_party_member` (DM kicks a player out of the group) — CHANGES (narrows the same way).** Today it vaults the target's characters in all of the party's campaigns. Under the new model it vaults only their characters in the party's current room, and removes only their membership in that room. The finished rooms keep their record.
- **`transfer_party_dm` — SMALL CHANGE.** The DM handover itself is unchanged. The owner sync at the end currently updates every unfinished campaign of the party; under the new model there is only one, so it updates the current room's owner only. Finished rooms keep their historical owner.
- **`vote_to_kick` — NO CHANGE.** Votes are about the group, not a room. The vote tells the DM there is an issue; it does not kick by itself.
- **`join_party` — NO CHANGE in effect.** It adds you to the group and to the group's current room. There is now only one live room, so "all unfinished campaigns of the party" and "the current room" are the same thing.
- **`join_campaign` — NO CHANGE unless question 5 says otherwise.** Today it adds you to that campaign only, not to the party. That is how Rick ended up in "new test" without being in the party. See question 5 for the decision.
- **`create_party` — NO CHANGE.** It makes a group with no room yet. The creator becomes its DM.
- **`create_party_campaign` — NO CHANGE in shape.** It already does the rooms rule: before starting a new room for a group, the old room must be ended or saved first, then the new room is created, every group member is added to it, and the group's pointer moves to it. The index in section 2 is what guarantees it can never again produce two live rooms for one group.
- **`set_party_active_campaign` — NO CHANGE in shape.** This is the "move the group to a different room" rule. It stays the only way the group's pointer moves, and it still requires the old room to be ended or saved first. Its meaning narrows to moving rooms; there is no longer a list of live rooms to switch between.
- **`move_character` — REVIEW at build time.** It has an owner rule that compares the old campaign's party with the target campaign's party ("you own this campaign, so you cannot abandon it"). Under the new model the party comparison no longer carries the meaning it used to, because a party is per-room. The rule should become a plain per-room check: you cannot move your character out of a room you own into a different room unless you transfer ownership or delete the room first. The exact wording is a build-time detail, not a new decision.
- **`kick_character` — NO CHANGE.** Kicking a character out of a room already works per-room (vaults that one character, passes the turn, writes HP back). It is the character-level tool; `remove_party_member` is the player-level one.
- **Helpers (`is_party_member`, `is_party_dm`, `is_campaign_member`, `is_campaign_dm`, `is_campaign_owner`) — NO CHANGE.**
- **Triggers — NO CHANGE.** The guard that blocks direct writes to a campaign's party/completion (`block_direct_campaign_state_change`), the one that keeps `campaign_players` in step (`sync_campaign_players`), the one that stops the last owner leaving (`block_last_owner_leave`), and the character guards all stay as they are. The split migration runs in the SQL editor as Nathan, where these guards let it through (server-side connections have no signed-in user, so they are trusted).
- **Access rules (RLS policies) — NO CHANGE expected.** The policies on parties, party members, campaigns, and campaign members are all membership-based and still correct under the new model. To be verified at build time, not assumed.

## 4. App changes

What the player sees, screen by screen. The app is one file (`app.js`) plus the page (`index.html`); all the changes below are in `app.js` unless noted.

- **Profile > Campaigns, the per-room Leave button (the screen Nathan was on).** Today each room card has a "Leave party" button that calls the group-leave flow. It becomes "Leave campaign" and calls the room-leave flow, which will now work on party rooms. The v261 two-name dialog ("Leave new test? It is part of the party Nathan & Angela, so leaving the party removes you from all of its campaigns…") is superseded and goes away — under the new model that sentence is no longer true. The dialog goes back to naming the one room: "Leave new test? Your characters in it go back to your vault." (Plus the owner handover/delete warnings, which already exist for standalone rooms.)
- **The leave flows (`leavePartyFlow`, `leaveCampaignFlow`).** `leaveCampaignFlow` no longer sends party rooms to the group-leave flow; it handles them directly. `leavePartyFlow` goes back to the single-group wording, and the campaign-name parameter added in v261 is removed. The two flows become what their names say: one leaves a room, one leaves a group.
- **Home party view ("Your party" on the campaign Home page).** It already reads the characters in the current room, so it is already per-room and does not change. The "Leave party" button on that view stays as the group-level action (leaving the group and its current room), with its scope now being one room.
- **Settings > Parties (the party cards).** The card lists the group's rooms ("Campaigns: …"), its members, kick votes, the DM transfer control, the "Start a new campaign for this party" box, and "Leave party". All of that stays. What changes is scope: the room list is now the group's history (one current room plus finished ones), and "Leave party" leaves the group and its current room only.
- **Party switch dialog (end-or-save).** When the DM moves the group to a different room, the dialog asking what happens to the old room stays exactly as it is. Its meaning is now clearly "moving rooms".
- **Switching campaigns (`switchCampaign`, `switchCampaignInPlace`).** Unchanged. A player opening a different room they are in only changes their own view. A DM opening a different room for the group still goes through the group switch. The in-place switch (music keeps playing, caches clear, mode re-derives) does not change.
- **Starting a campaign (board story, shared story, starter, and the "Next campaign" button).** Unchanged in shape. Every start flow already asks which party, ends-or-saves the old room first, and creates the new room for that party. The starter flow's "fresh party" option (make a brand-new group for this starter) stays. The "Next campaign" button (finish a story, pick the next one, same party starts it) is the transfer/move and stays.
- **Creating a campaign from the gate ("New campaign").** Unchanged. It makes a standalone room with no group, owned by the creator.
- **DM screen (the homepage for campaigns you DM).** Unchanged. It already reads per-room data (party status, quests, battle, log) for the current room.
- **Home campaign dropdown.** Unchanged (it only switches which room you are looking at, never the group's room).
- **Character prompt, vault, and bringing a character into a room.** Unchanged. The vault is per-player and room-independent already.

## 5. The data move — splitting the shared party

The concrete case. Read from the live database on 2026-12-04 (see the inventory at the end for the full picture).

**Today:** party `a84ec9c9` "Nathan & Angela" is the party for TWO live campaigns: "Nathan & Angela" (`a752cf4c`) and "new test" (`a3b87b1a`). Its roster is Nathan (DM) and Angela (player). Its current room pointer is "Nathan & Angela". Rick is a member of "new test" but not of the party.

**After the split:** two parties, one per room.
- Party `a84ec9c9` "Nathan & Angela" keeps the couples campaign. Roster: Nathan (DM), Angela (player). Current room pointer: "Nathan & Angela" (`a752cf4c`). Nothing changes about this party except that it no longer also covers "new test".
- A NEW party is created for "new test". Its name is open question 1 (recommendation: "new test", after the room it serves). Its current room pointer is "new test" (`a3b87b1a`). Its roster is Nathan (DM), Angela (player), and Rick (player). Its join code is generated the same way a new party's code is generated today.
- The campaign "new test" is re-pointed to the new party (`party_id` changes from `a84ec9c9` to the new party). The campaign "Nathan & Angela" keeps `a84ec9c9`.

**Every row that changes, in order:**
1. INSERT one row into `parties`: the new party for "new test" (name per question 1, `active_campaign_id` = `a3b87b1a`, `created_by` = Nathan).
2. INSERT three rows into `party_members` for the new party: Nathan as DM, Angela as player, Rick as player. Their join dates are copied from their "new test" campaign membership dates (Nathan and Angela 2026-11-30, Rick 2026-12-03) so the earliest-joined order stays meaningful.
3. UPDATE `campaigns` SET `party_id` = new party WHERE `id` = `a3b87b1a` ("new test").
4. Nothing else changes. No rows are deleted. No character moves: Milo and Sylvie stay in "Nathan & Angela"; Cassian and Bram stay in "new test". No `campaign_members` rows change: each room keeps its members. No `campaign_players` rows change.

**What does NOT change:** "Ricks Table" (`529097b7`) and The Toll at Hollow Creek are already one party with one live room and are untouched. The vault characters (Borg Wolfmaw, Faelar Galanodel) are untouched. The Vanishing Soul does not exist in the live database, so there is nothing to move for it.

**How hard is this to undo?** The split itself is easy to undo before anyone acts under the new model: re-point "new test" back to `a84ec9c9` and delete the new party and its three member rows. Once someone leaves or joins under the new model, undoing it by hand stops being clean, which is why the split and the new rules ship together and the live test (step 5) happens right after.

**Risk in the split:** low. It creates rows and changes one pointer. The one thing to get right is the new party's name (question 1) and whether Rick joins the new party (question 5 — the recommendation is yes, because he is in the room; if Nathan picks the other option, the new party has only Nathan and Angela, and Rick stays a campaign-only member of "new test").

## 6. Step order

1. **Nathan approves this plan** (and answers the open questions in section 7, or defers the ones he wants to decide later). Nothing is built before this.
2. **Build, then code review — before anything runs.** The build produces (a) the migration SQL: the split, the rewritten rules, and the index; and (b) the app diff for the next version. Nathan reviews the code and runs his Copilot review on it, exactly as he has been doing for the kick and map reviews. Nothing is run in the SQL editor and nothing is deployed until he says the code is good. **No deploy without his code review first.**
3. **Data migration (SQL, Nathan runs it in the Supabase editor).** The split from section 5. Verify right after, with read-only checks: two parties exist; each has exactly one unfinished campaign; "Nathan & Angela" still has Nathan and Angela; "new test" has Nathan, Angela, and Rick in its new party; no characters moved; no rows deleted. If any check fails, stop and say so before going on.
4. **Rule migration (SQL, Nathan runs it in the Supabase editor).** The rewritten `leave_campaign`, the narrowed `leave_party` and `remove_party_member`, the `transfer_party_dm` touch-up, and the partial unique index. Verify by reading the live function definitions back and by confirming the index holds on the live data (it will, because the split in step 3 already made the data conform).
5. **App version (deploy).** The app changes from section 4 ship as one version. Verify live the usual way: byte sizes match local, and the new wording and button labels are grepped in the live file. The v261 two-name dialog text is gone from the live file.
6. **Live test on Nathan's phones.** The test that matters: as Nathan, tap Leave on the "new test" card and confirm the dialog now names only "new test" and that leaving it leaves "Nathan & Angela" untouched (Milo and Sylvie still there, Nathan still a member, the party still intact). Then rejoin "new test" if he wants it back. Also test: a DM leaving a group (transfer first), kicking a character mid-campaign, and starting the next campaign with the same party after finishing one.
7. **Cleanup.** Drop any superseded rule versions if new names were used during the build, remove the now-unused v261 campaign-name parameter path, update the version log and the fix list, and record the new model in memory. Post Versions chat entries when Nathan says so.

**What Nathan runs himself vs what ships in an app version:** steps 3 and 4 are SQL he runs in the Supabase editor (that is how every migration has been run). Step 5 is the app deploy, built by Rick and deployed on Nathan's go-ahead after the code review in step 2.

## 7. Open questions for Nathan

Each one is a decision only he can make. Recommendations are Rick's; the answers are Nathan's.

**1. What is the new party for "new test" called?**
ANSWERED (Nathan, 2026-12-04 ~09:53 PT): "new test". The new party is called "new test".
Options: (a) "new test", after the room it serves; (b) a name after the players, in the style of "Nathan & Angela"; (c) something else he picks.
Recommendation: (a) "new test". Parties are named after their room in practice (the starter flow names a fresh party after the starter), and it keeps the two parties visibly distinct.

**2. When a party moves to a new room, does the old room keep its party link?**
ANSWERED (Nathan, 2026-12-04 ~09:53 PT): Yes. The old room keeps its party link as history.
Options: (a) Yes, the old room keeps pointing at the party as history — the party card keeps listing its past rooms, and the finished room keeps its record; (b) No, the old room goes standalone (`party_id` cleared) when the party moves on.
Recommendation: (a) keep the link. It preserves the record and the party card's room history, and the index only restricts unfinished rooms, so history costs nothing.

**3. Is the party limit enforced now, or does it stay recorded-not-enforced?**
ANSWERED (Nathan, 2026-12-04 ~09:56 PT): "Yes leave it unenforced for the free but put the cap at 10 as if it was a paid account." The free 1-party limit is NOT enforced; the cap is 10 (the paid tier's cap) for everyone, as if paid.
Rule (e) says free = 1 party, non-subscriber up to 3, subscriber up to 10, counting every party you are in. Today it is recorded, not enforced, because there is no subscription system yet.
Options: (a) Stay recorded-not-enforced; (b) Enforce the free/non-subscriber counts in the app now (subscriptions still later).
Recommendation: (a) stay recorded-not-enforced. The redesign does not need enforcement to work, and enforcing a limit without subscriptions built would block real play.

**4. Do companions (NPC allies) move with the party, or stay per-room?**
ANSWERED (Nathan, 2026-12-04 ~10:05 PT): Companions move with the party. His words: "I don't think you should have to reinvent companions every time you start a new campaign, maybe the campaign should be the movie brought into the room, which is the connection between players, where the party is, which is the party as the collection of characters." So the campaign is the movie/story brought into the room; the room is the connection between players, where the party is; the party is the collection of characters, companions included. When a new campaign starts, the party (including its companions) is already there — it is not rebuilt. This flips the plan's original recommendation. Build implication: when a new campaign starts for a party, the party's characters (including companion rows) carry into the new campaign; the start flow must bring them along, not recruit fresh.
Companions are characters in a room (rows with a player name starting `npc_`). When the group moves to a new room, do the companions come along?
Options: (a) They stay per-room — a new room means recruiting companions fresh there; (b) They move with the party to the new room.
Recommendation: (a) stay per-room. A companion belongs to a story (Liora, Finn, and Bram belong to Frozen Sick's story, not to the group in the abstract), and the party's character set is per-room by rule (a). Note this is mostly future-facing: the couples campaign has no companion rows today and recruitment there is locked.

**5. When someone joins a campaign directly, do they also join the party?**
ANSWERED (Nathan, 2026-12-04 ~10:06 PT): Yes. Joining the group's current room also joins the group.
Today, joining a campaign (public campaign, invite link, join code) adds you to that room only, not to the group. That is how Rick is in "new test" without being in the party.
Options: (a) Yes — joining the group's current room also joins the group, so the room and the group always agree; (b) No — joining a room stays room-only, and the group is joined separately (by invite link and code).
Recommendation: (a) yes for the group's current room. It is what "the party is the group in this room" means in practice, and it fixes the Rick inconsistency in the migration (he joins the new party). Joining a finished room stays room-only under either option.

**6. Can you leave a finished (completed) room, and what happens to your character there?**
ANSWERED (Nathan, 2026-12-04 ~10:07 PT): Yes. Leaving a finished room is allowed.
Options: (a) Yes, allowed — your character vaults out of the finished room (losing its save there, per rule (b)) and your membership in that room ends; the room stays for everyone else; (b) No — finished rooms are read-only history and cannot be left.
Recommendation: (a) allowed. Rule (b) already says a character can be removed from a campaign at any time at the cost of its save, and a finished room is still a campaign. If Nathan wants finished rooms to be permanent records, (b) is the answer.

**7. When you leave the group's current room, do you also leave the group?**
ANSWERED (Nathan, 2026-12-04 ~10:07 PT): Yes. Leaving the room the group is in means leaving the group.
Options: (a) Yes — leaving the room the group is in means leaving the group; you can rejoin the group later by invite; (b) No — you stay on the group's roster, so when the group starts its next room you are added to it again.
Recommendation: (a) yes. Option (b) would undo the leave: you left a room only to be put back in the next one without asking. Option (a) is also what makes "leave a room" and "leave a group" two different, honest actions.

## Appendix — live data inventory (read 2026-12-04, read-only)

Campaigns (3 live rows):
- "Nathan & Angela" (`a752cf4c`), owner_id NULL (legacy row), party `a84ec9c9`, private, not completed. Members: Nathan (owner), Angela (player). Characters: Milo Thornwhistle (level 2, 711 XP), Sylvara Dawnmere (level 2, 711 XP).
- "new test" (`a3b87b1a`), owner Nathan, party `a84ec9c9`, public, not completed. Members: Nathan (owner), Angela (player), Rick (player). Characters: Cassian Ashford (level 1), Bram Ironwood (level 1).
- "The Toll at Hollow Creek" (`d322193f`), owner Rick, party `529097b7` "Ricks Table", private, not completed. Members: Rick (owner). No characters in it.

Parties (2 live rows):
- "Nathan & Angela" (`a84ec9c9`), current room "Nathan & Angela", created by Nathan. Roster: Nathan (DM), Angela (player). Covers TWO live campaigns today — the state this plan fixes.
- "Ricks Table" (`529097b7`), current room The Toll at Hollow Creek, created by Rick. Roster: Rick (DM).

Vault characters (no room): Borg Wolfmaw (level 5, 1,000 XP, Nathan's), Faelar Galanodel (level 1, Nathan's).

Notable discrepancies found while reading (do not change the split, but worth knowing):
- Rick is a member of "new test" but not of its party. See question 5.
- Bram Ironwood's row reads status `pending` with `join_mode` null, which does not match the record that he was approved on 2026-12-03. Worth a look on its own; it does not change the split, since his character stays in "new test" either way.
- "The Vanishing Soul" (`6d6d6b13`) has no row in the live campaigns table. Earlier notes described it as standalone with Nathan as sole member; as of 2026-12-04 it is gone, so there is nothing to migrate for it.
- No `campaign_players` row has a `left_at` stamp; all memberships are current.
- The `campaign_members` roles in live data are only `owner` and `player`; no row uses the `dm` role, although the `is_campaign_dm` check accepts it.
