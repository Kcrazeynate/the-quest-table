# Guided Site Tour — Design

**Status: DESIGN ONLY. Nothing built. Nathan ruled on all six §10 decisions on 2026-12-20/21 (see §10).**
Angela's idea, ruled by Nathan 2026-12-20 as the LAST build before the tester link is shared. Companion item: fix-batch 177 (the "set up your notifications" prompt), designed in §7 as part of this first-run work. Fix-batch 176 (stale notifications-hours copy) is context only and is not part of this design.

Everything below is grounded in the live app source (`app.js`, `index.html`, checked 2026-12-20). Element names in *italics* are the real controls on screen today.

---

## Nathan's rulings (2026-12-20)

Given after the design summary, before the §10 decisions:

1. **Dim and highlight.** The tour should be able to "dim" the screen while highlighting a button, to draw the eye to the button right away. — This is already how §3's spotlight is written: the screen dims, a clear hole and a gold ring sit over the target.
2. **The pop-up knows when they push the button.** There should be a pop-up window that knows when the player pushes the highlighted button — the caption listens for the real control's activation and advances on that event, not on a timer or a guess (§3).
3. **Real effects, not a simulation.** Steps that do something must do it for real on the real site — the notifications step actually turns notifications on (§7). A separate mock-up of the site is a **fallback only**, to be used if doing it through the real site proves too much during the build — and if that fallback is ever taken, it comes back to Nathan first. It is not the builder's silent call.

### The §10 decisions (ruled 2026-12-20/21)

4. **Offer card: A, plus two additions.** The card stays on Home until answered. It also stays available in Settings for a refresher (already the design, §8) — and the tour must be **re-activatable later to promote/highlight new features if we ever need to**: tour content is versioned, and a future new-feature walk is offered again as its own one-time offer (§8).
5. **"Answered" memory: B.** On the account, truly once ever. Nathan's reason: "I don't want it bugging people."
6. **Who opens the doors: A.** The player taps every hop and learns the routes — the design as written (§3, §4).
7. **Notifications ask memory: B, with a condition.** Once per account — with Nathan's condition: "make it clear every new device needs its own notification turned on" (§7).
8. **Tour length: C, plus pinning.** The Turn Log and Mission Board stops are in, "plus how to pining buttons and pin ai chat" — two more stops teaching pinning (§4, steps 10–11).
9. **DM walk: A.** The DM adaptation ships with the tour (§6).
10. **Docking gets a mention on the Logs and AI Chat steps (2026-12-21).** Nathan's words: "When showing the logs it should talk about the docking them on the sides if you are on pc and a larger screen." The mention is a conditional extra line inside the existing captions (§4, steps 6 and 8), not a new step. On a wide screen, where docking actually works, the line teaches the panel's own *Dock on the side* button right there. **Refined the same night (2026-12-21):** "It should still mention it's possible when on the phone." So at phone width the caption still mentions docking as a possibility — a look-only line, with no button to point at — and every player hears that docking exists. The step count is unchanged.

---

## 1. The first-run sequence: three moments that must not collide

A brand-new player's first sign-in already has one moment in it, and this build adds two more. They run in this order, one at a time, never stacked:

1. **The character prompt (exists today).** When a player lands in a campaign with no character there, *promptFirstCharacter()* asks them to bring in a vault character or make a new one. It is a modal, and it repeats on each sign-in until they have a character. It stays first: it is existing behaviour and it unblocks play.
2. **The tour offer (new).** A card on Home (§2). It never appears while the character prompt — or any modal — is open. If the player goes into character creation, the offer simply waits on Home until they come back to it.
3. **The notifications ask (fix-batch 177, new).** Last (§7). It is presented as the closing card of the tour if the player takes the tour, or as its own card on Home once the tour offer has been settled if they don't. It never appears at the same time as either of the other two.

One more existing wrinkle the sequence has to respect: a player whose character is waiting for DM approval, and the one-time legacy-character claim prompt that can render on Home (*#home-claim-block*, fix-batch 181). The rule that covers all of it: **the tour offer and the notifications ask only ever show on a clear Home — no modal open, no other prompt waiting.**

Existing players are not exempt: the "have we offered" memory starts unset for everyone, so on their first sign-in after this ships, Nathan, Angela, and the testers each get the one-time offer too. That is deliberate — the testers are exactly who this is for.

## 2. The offer

- **Where:** a card at the top of the Home view — above *Your party* in the campaign view (*#home-campaign-view*), at the top of the profile view for a player with no campaign yet (*#home-profile-view*), and at the top of the DM screen (*#home-dm-view*) for a player whose first landing is as a DM. Not a pop-up: the player can ignore it and play; it does not demand an answer before anything else works.
- **Wording (draft, for Nathan's eye):**
  - Title: **New to the Table?**
  - Body: "Take a short tour. It points at the main buttons, one at a time, and says what each one is for — and you tap the buttons yourself, so you learn the way by walking it. About a minute."
  - Buttons: **Start the tour** / **Not now**
- **Answering is final.** Either button removes the card for good. Starting and then quitting mid-tour also counts as answered — the offer never comes back on its own. The way back in is the Settings re-run (§8). One exception, and it is not the same offer returning: a future tour *version* — a new-feature walk — is a new offer in its own right (§8).
- **Persistence (ruled, Decision 1: A).** The card stays at the top of Home until the player answers it. Nobody can miss it; it sits there quietly meanwhile, and it never blocks anything underneath it.

## 3. How a step works

The tour is a runner over a list of steps. Each step has a target (a real control), one line of explanation, and an advance rule.

- **Spotlight.** The screen dims except for a clear hole over the target, which gets a gold ring (the site's gold, matching the floating buttons). The hole is a real hole: **the player's tap lands on the actual control, exactly as if the tour were not there.** The tour never forwards, imitates, or swallows a tap meant for the highlighted control. (The app has already been bitten once by an overlay eating taps — fix-batch 173. This design treats that as a hard rule, not a detail.)
- **Caption.** A card docked at the bottom of the screen — or the top, when the target is in the bottom half — so it never covers the target. It carries: the one-line explanation, "Step N of M", a **Skip tour** button (present on every step), and on informational steps a **Next** button. On action steps there is no Next: the caption says what to tap, and doing it is the way forward. Every caption also carries a small **Skip this step** link, so no single step can become a dead end.
- **Advance rules.**
  - *Action step:* advances when the player does the real thing — the menu opens, the sheet expands, the panel opens. Mechanically: the caption (the tour's pop-up window) listens for the highlighted control's real activation event and advances on that event. It does not poll, guess, or advance on a timer — it knows the button was pushed because the button itself says so (Nathan's ruling 2).
  - *Informational step:* advances on **Next**. Used where there is nothing safe or useful to make the player do (reading their own sheet, the dice button).
  - *Missing target:* if a step's target is not on screen or cannot be found (an empty party list, a character not rendered yet), the step quietly becomes informational — same caption, with Next — instead of stalling. The tour can never dead-end on a missing element.
- **Getting the target on screen.** Before spotlighting, the tour scrolls the target into view (the app already does this elsewhere — the Dice designer button scrolls its section in). Where a target lives behind another control — inside the menu, inside a submenu — the tour does **not** open it for the player. It highlights the control that opens it, the player taps, and the next step highlights the control inside. The route is the lesson: the player learns the path by walking it. (Ruled, Decision 3: A — the alternative, the tour opening everything itself, was not taken.)
- **Tidying between steps.** The tour may close only the things the tour itself caused to open, and only when moving past them: the AI Chat panel after its step, the menu when the next step lives outside it. It never closes anything the player opened before the tour started.
- **Exit.** **Skip tour** on any caption ends the tour immediately, restores the screen exactly as it was (dim off, anything the tour opened closed), and records the offer as answered. Finishing the last step shows a short end card ("That's the Table…") with one **Done** button.

## 4. The step sequence — a player who has landed in a campaign

This is the main path: the tester case, and the case Nathan described. Eleven steps plus the closing notifications card. The player starts on Home (*#tab-home*, campaign view).

| # | Points at | Caption (draft wording) | Advances when |
|---|-----------|--------------------------|----------------|
| 1 | The Home view itself — the campaign name (*#home-campaign-name*) and *What's going on* (*#home-glance*) | "This is Home, your table's front page. Up top is your campaign; here is what's going on in the story, and your party is just below." | Next |
| 2 | The player's own card in *Your party* (*#home-party*) | "This is your character's card. Tap it to open your full character sheet." | Player taps their card and the sheet expands |
| 3 | The open sheet (it expands inside the card) | "Your sheet: hit points, abilities, gear and spells, in the tabs along the top. **Edit** changes it. And when your XP earns you a level, your level-up choices appear right here on this card." | Next |
| 4 | The menu button (*#menu-btn*, always on screen) | "This button opens the menu. Every part of the Table lives in there. Tap it." | Player taps; the menu opens |
| 5 | The *Mission Board* button in the open menu's top row (*data-tab="mission"*) | "The Mission Board: campaigns looking for players, and games you can join. Worth knowing where it lives — it's how new tables find their people." | Next (the menu stays open; the tour does not take the player off their own table mid-walk) |
| 6 | Inside the open menu: first the *Logs* submenu toggle, then the *Turn log* button inside it (*data-tab="board"*) | First: "Your table's logs live together under Logs. Tap Logs." Then: "The Turn log is where your table talks day to day — posts, questions, and decisions as they happen. Tap it and take a look." On a wide screen, one more line: "On a screen this wide, the logs don't have to live in here. Each log has a *Dock on the side* button at its top — it pins the log to the side of the screen, so it stays in view while you play." On a phone, instead: "On a computer or bigger screen, you can dock this to the side so it stays in view while you play." | Player taps each in turn; the Turn log opens |
| 7 | The route back, then the *AI Chat* button: the menu button, the *Logs* toggle again, then *AI Chat* inside it (*data-open-aichat*) | First: "AI Chat lives behind the same door — menu, then Logs." Then, with *AI Chat* ringed: "AI Chat is where you talk with the DM during a game — say what your character does, ask questions, answer when the DM is waiting on you. Tap it to look inside." | Player taps each in turn; the AI Chat panel (*#aichat-panel*) opens |
| 8 | The AI Chat panel itself | "This is the chat. Type at the bottom and send. Close it with the × when you're done — it stays one tap away in the menu." On a wide screen, one more line: "AI Chat docks too — the *Dock on the side* button at the top of this panel pins it to the side of the screen, so the chat can stay open beside your game." On a phone, instead: "On a computer or bigger screen, you can dock this to the side so it stays in view while you play." | Next (the tour closes the panel and the menu) |
| 9 | The dice button (*#dice-btn*, always on screen) | "The dice button is always on screen. Your dice tray, your dice designs, and every roll you make live behind it." | Next |
| 10 | The pinned-button stack (*#pinned-btns*), floating directly above the dice button | "See the small buttons floating above the dice button? Those are pinned buttons — shortcuts you choose, up to four. They're picked in Settings, under **Pinned buttons**: a **Pin** button sits beside each control's name there." | Next |
| 11 | The pinned *AI Chat* button in that stack (*[data-pinned="aichat"]*, the speech-bubble button) | "This one is AI Chat — it comes pinned for you from the start, so the DM chat is always one tap away. In Settings → Pinned buttons you can unpin it, or pin the Turn log, the Mission Board, Maps, and more the same way." | Next |
| — | Closing card: the notifications ask (§7) | — | Its own two buttons |

Then the end card: "That's the Table. Everything else is in the menu, and Settings → Help explains every part in writing. You can run this tour again any time from Settings → Help." **Done**.

Notes on the sequence:

- **Level-up has no button to point at.** There is no standing "Level up" control anywhere in the app: level-up choices render on the character card only when a character actually owes them (the "Level-up choices — N to make" block). A new character owes none, so step 3 explains where they *will* appear instead of highlighting anything. Flagged as a gap in §9.
- **Step 7's caption is deliberately generic.** In an AI-run campaign the AI DM answers in AI Chat; in a human-run campaign the DM does. The wording says "talk with the DM" and promises nothing about who or what answers.
- **Battle Tracker and Maps are not steps.** The tour teaches the four things Nathan named (table information, character card, update/level up, AI Chat), the menu that holds everything else, the ever-present dice button, and — by his ruling on Decision 5 — the Mission Board, the Turn Log, and pinning. The end card points at the menu and Help for the rest.
- **The docking lines are screen-aware (Nathan's ruling 10, refined 2026-12-21).** Steps 6 and 8 each carry one extra caption line about docking, in two forms. On a wide screen — the app's own threshold, where its side grids exist (1,400px and up) — the line teaches the panel's own *Dock on the side* button right there, and the tour points at it. At phone width, where there is no side to dock to and the dock grids are not live, the caption still mentions docking as a possibility — "On a computer or bigger screen, you can dock this to the side so it stays in view while you play" — without pointing at any button, because there is nothing on that screen to tap. So every player hears that docking exists; only wide-screen players are shown the button in place. The steps are otherwise identical, and the step count does not change. The builder gates the two forms on the same "dock is live" condition the app itself uses. Both forms are look-only teaching in the §9 rule 8 sense: the tour says what docking does; it does not dock anything for the player.
- **The pinning stops (10–11) are informational on purpose.** Pinning is a preference, not a setup the player owes the app, so the tour teaches the mechanic and where it lives without changing the player's pins for them (§9, rule 1). The demonstration is real, though: the AI Chat button in step 11 is genuinely pinned on the player's own screen — on a fresh device it is the one pin everyone starts with — and the same Settings list that step 10 names is where it was pinned from.

## 5. The second starting situation — no campaign yet

A new player who taps *Not now, explore the Table first* (*#gate-explore-btn*) enters the app with no campaign; Home opens on their **profile view** (*#home-profile-view*) instead. The tour offer card sits at the top of that view, and the tour is a different, shorter walk — three steps:

| # | Points at | Caption (draft wording) | Advances when |
|---|-----------|--------------------------|----------------|
| 1 | The profile view | "This is your profile — how other players see you. You don't have a table yet, and that's fine: two things here work without one." | Next |
| 2 | The *Character Vault* tab (*data-profile-tab="vault"*) | "Your Character Vault. Tap it — you can build a character here any time, and it waits in your vault until you join a table." Then, with the vault open, the *New character* button is ringed: "That's the button when you're ready. No need to make one now." | Player taps the Vault tab; then Next |
| 3 | The *Tables* tab (*data-profile-tab="campaigns"*) | "And this is Tables: join a table you've been invited to, or start your own. Looking for a game instead? The menu button (top corner) has the Mission Board, where campaigns looking for players are listed." | Player taps the Tables tab; then Next |

- **No notifications ask on this path.** Push subscriptions are recorded against the campaign in view (that is how the existing subscribe path files them), so with no campaign there is nothing to attach a subscription to. The ask stays un-asked and fires later, once, at the player's first landing inside a campaign (§7).
- If this player later joins or starts a campaign, they do **not** get a second offer: the offer is once per account, whichever path they met first (§8). The campaign-path walk remains available to them any time from Settings → Help.

## 6. The third landing — a brand-new DM

A player whose first act is creating a campaign (from the gate's *Create campaign*, or *Start a new campaign* in Tables) lands on the **DM screen** (*#home-dm-view*) instead of the player Home. The tour adapts rather than having a third script:

- Step 1 points at the DM screen's own heading (*#dm-campaign-name*): "This is your DM screen — the same Home your players get, with the DM's view of the table."
- Step 2 points at *Party status* (*#dm-party-status*) instead of a personal card: "Your party's status lives here. When a player brings a character to your table, they wait here for your approval."
- Step 3 (the sheet) runs only if the DM also has a character of their own at the table; otherwise it is skipped silently.
- Steps 4–11 (menu, Mission Board, Logs, AI Chat, dice, pinning) and the closing notifications card are identical. The docking lines on the Logs and AI Chat steps (ruling 10) ride along unchanged, in both their forms — the wide-screen line that teaches the *Dock on the side* button in place, and the phone line that mentions docking as something a bigger screen can do. They matter most here, on the screen a DM runs a game from.

## 7. The notifications ask (fix-batch 177)

Nathan's ruling: a new player must be told notifications exist, early — they are how you know your table posted, the DM is waiting on you, or a friend request came in. Today nothing ever mentions them; the only door is the *Turn on notifications* button on the card in Settings → Account (*#push-toggle*).

- **Placement.** As designed in §1: the closing card of the tour, or its own card on Home (same slot the tour offer used) once the tour offer is settled. For explorers, deferred to their first campaign landing. It is a separate ask from the tour — its own card, its own two buttons — never a step the tour counts.
- **Wording (draft):**
  - Title: **Turn on notifications?**
  - Body: "Get a ping on this device when your table posts, when the DM is waiting on you, or when a friend request comes in. You can turn them off again any time in Settings."
  - Buttons: **Turn on notifications** / **Not now**
- **What "Turn on" does.** The effect is real, not simulated (Nathan's ruling 3): it runs the same subscribe path as the Settings button — browser permission, then the subscription is filed for the campaign in view. When the step completes, notifications are actually on for that device. One build requirement: the existing path stops cold if the device-name field on the Settings card (*#push-label*) is empty ("Type your name first…"). A first-run player cannot be asked to invent a device name mid-prompt, so the prompt's button supplies a ready-made label built from the player's gamer tag and device kind (shape: "*Kcrazeynate's phone*"), which the player can rename later in Settings → Account, where the device list lives. (The service-worker registration the path needs already runs at app start — *setupPush()* is called in the app's init wiring, not only when Settings opens — so no Settings visit is required first. The builder confirms this on the clone.)
- **The iOS rule.** Web push only works from the installed home-screen app. Where push is not supported in the current browser context — the app can already detect this; it is the same check the Settings card uses (*pushSupported()*) — the card **never fires a permission request**. It shows the install version instead:
  - Body: "On this phone, notifications only work when the Table is on your home screen. Add it there first — Share, then *Add to Home Screen* — and open the Table from that icon. When you do, the Table can ask you again, properly."
  - Button: **Got it**
  - This outcome is recorded as *"explained, not answered"*: the ask stays eligible and fires **once** when the player later opens the installed app, where the real **Turn on notifications** version can complete. It never fires more than once in its real form.
  - If the browser says notifications were already refused for the site, the card says so plainly and points at the device's settings (mirroring the Settings card's existing wording), and records the ask as answered.
- **Asked once, per account (ruled, Decision 4: B) — and the wording must carry Nathan's condition: "make it clear every new device needs its own notification turned on."** The ask's memory is one flag on the account: answered once, on whichever device comes first, it never asks again anywhere — the tour does not re-ask on a second device, ever. But a subscription itself still belongs to a device, so the ask has to leave the player understanding that turning notifications on here lights up *this* device only. Draft closing line for the card, whichever button they tap (for Nathan's eye): "Notifications live on each device separately. If you play on another phone or computer, turn them on there too — each device has its own switch, in Settings." A player who answered on their phone turns them on on their PC from the Settings → Account card, which remains the standing way in on every device. **Not now** is final for the account.

## 8. Remembering, and re-running from Settings

- **What is remembered:** one fact per account, per tour version — *this version's offer has been answered* (started, finished, skipped, or Not-now'd all count). It is written the moment any of those happens, so a crash or a closed tab mid-tour cannot resurrect the offer. The notifications ask keeps its own separate memory, also on the account (§7).
- **Where it is remembered (ruled, Decision 2: B):** on the account itself — a small server-side flag. Nathan's reason: "I don't want it bugging people." The offer truly happens once in a player's life per version, on whichever device comes first; signing in on a new phone or browser does not bring it back. (The device-local option is superseded.)
- **Versioning and re-activation (ruled, Decision 1's second addition).** Tour content carries a version. This first tour is version 1. If a future feature ever needs promoting — a new system, a changed flow — its walk ships as a new version with its own step list, and it is offered under exactly the same rules as version 1: a card at the top of Home, never forced, never stacked, and the answer is remembered against *that version's* flag. A player who finished or skipped version 1 still gets version 2's one-time offer; a player who answers version 2 hears nothing about version 1 again. Versions never re-offer themselves, and shipping a new version does not resurrect an old one. The Settings → Help shelf (§8, re-running) lists each version the player can run, by what it covers ("The basics", and later ones by their feature), so any walk stays re-runnable as a refresher even after its offer is long answered.
- **Re-running:** a card on the **Settings → Help** shelf — where all the app's teaching already lives, beside *How to Play* and the help sections (*data-settings-group="help"*):
  - Title: **Guided tour**
  - Hint: "A short walk around the Table: the main buttons, one at a time, and what each is for. About a minute."
  - Button: **Start the tour**
  - Tapping it leaves Settings, returns to Home, and runs the walk that matches the player's current situation (campaign path, explorer path, or the DM adaptation). When later tour versions exist (above), the shelf lists each by what it covers, each with its own Start. Re-running resets nothing: the offer memory stays answered, and the notifications ask is **not** shown again at the end of a re-run — the tour is the tour; notifications keep their own one-time rule.

## 9. What the tour must never do

1. **Never block play.** No step requires a real game action — nobody has to post, roll, edit, create, or join anything to get through or out of the tour. Every step can be skipped; the whole tour can be exited from every caption.
2. **Never fire twice.** The offer appears once per account per tour version; the notifications ask once per account. No re-offers, no badges, no "you haven't finished the tour" reminders.
3. **Never stack.** Not over the character prompt, the claim prompt, any modal, or a panel the player opened themselves.
4. **Never cover what it points at.** The caption docks away from the target; the spotlight leaves the target fully visible and fully tappable.
5. **Never eat a tap.** Taps land on the real controls (see §3). Taps elsewhere on the dimmed screen do nothing except on the caption's own buttons.
6. **Never leave the screen changed.** Exiting or finishing closes only what the tour opened and turns the dim off. Nothing the player had open is touched.
7. **Never lie.** Captions describe only what the controls actually do today — no promising an AI DM in a human-run campaign, no describing level-up as a button when it is a block that appears on the card.
8. **Real effects or labelled look-only.** Any step — now or added later — that appears to *do* something (turn a setting on, change a value, file anything) must do it for real, through the same path the app itself uses, the way the notifications ask does (§7). A step that only shows a control without acting must read as look-only in its caption, never as if it acted. No simulated effects anywhere in the tour (Nathan's ruling 3).
9. **Work at phone size.** Target and caption visible together at phone width and height; the tour scrolls before it spotlights; the caption never sits on top of the floating buttons it might point at next.

### Gaps in the current app the build has to handle

- **Level-up has no standing control** (§4): the tour can only explain where choices appear. If Nathan wants a tappable level-up step, the app would first need a standing element to point at — that is a separate build, not part of this one.
- **No tour machinery exists.** A search of the app finds no spotlight, coachmark, or walkthrough code of any kind. The build creates the overlay, caption, and step runner new — styled from the app's existing modal and gold-button language so it looks native, and reusing the existing *appConfirm*-style patterns where they fit.
- **The push path's device-label stop** (§7): the prompt needs its own subscribe entry with a ready-made label; it cannot invisibly press the Settings card's button.
- **Nothing else is missing.** Every other target named in §4–§6 exists on screen today: *#menu-btn*, *#dice-btn*, *#home-party* and its expanding sheet, the *Logs* submenu and its *AI Chat* button, *#aichat-panel*, the profile tabs and vault, *#dm-party-status*.

## 10. Decisions for Nathan — all ruled 2026-12-20/21

1. **The offer card's persistence. — RULED: A, with two additions (2026-12-20).**
   - A: The card stays at the top of Home until the player answers it (Start or Not now). Nobody can miss it; it sits there quietly meanwhile. *(Chosen — §2.)*
   - B: The card shows on the first landing only. If they ignore it, it is gone, and Settings → Help is the only way back in. Cleaner Home; some players never see it.
   - Addition (a): it stays available in Settings for a refresher — already the design (§8), confirmed against this ruling.
   - Addition (b): the tour must be re-activatable later to promote/highlight new features if ever needed — tour content is versioned, and a future new-feature walk is its own one-time offer under the same rules (§8).
2. **Where "offer answered" is remembered. — RULED: B (2026-12-20).**
   - A: On the device, like the dice style and role choices already are. Simple, no server change. Cost: the offer appears once more on each new device or browser the player signs in on.
   - B: On the account (a small server-side flag). The offer truly happens once in a player's life, on whichever device comes first. Cost: a small database addition rides with the build. *(Chosen — §8. Nathan's reason: "I don't want it bugging people." The flag is per tour version.)*
3. **Who opens the doors during the tour. — RULED: A (2026-12-20).**
   - A: The player taps everything, including the menu button and the Logs submenu, with the tour highlighting each hop. They learn the actual routes. *(Chosen — confirms §3 and §4 as written.)*
   - B: The tour opens the menu and submenus itself and only highlights the final control on each stop. Fewer taps, smoother — but the player arrives without learning the way.
4. **The notifications ask's memory. — RULED: B, with Nathan's condition (2026-12-21).**
   - A: Once per device — each device needs its own subscription, so each gets its own one-time ask.
   - B: Once per account — quieter, but a player who answered on their phone is never asked on their PC and has to find Settings themselves. *(Chosen — §7, with the condition: "make it clear every new device needs its own notification turned on." The account flag ends the ask forever; the card's wording makes plain that notifications are per device and each new device needs its own turn-on, through Settings on that device.)*
5. **Tour length. — RULED: C, plus pinning (2026-12-20).**
   - A: The original seven steps (Home, your card, your sheet, menu, AI Chat ×2, dice) plus the notifications card.
   - B: Add a stop for the **Turn Log** (where the table talks day to day) — one more action step inside the Logs submenu, before AI Chat.
   - C: Add a stop for the **Mission Board** (where new games are found) as well. *(Chosen — §4, steps 5–6.)*
   - Plus, in Nathan's words: "how to pining buttons and pin ai chat" — two further stops teaching pinning: the pinned-button stack and the Pinned buttons list in Settings, and the pinned AI Chat button itself (§4, steps 10–11). The walk is now eleven steps plus the notifications card.
6. **The DM screen. — RULED: A (2026-12-20).** §6 adapts the player tour for a first-time DM.
   - A: Ship the adaptation with the tour (DMs are half the testers' tables' hosts). *(Chosen — §6.)*
   - B: Player tour only for now; a first-time DM gets the same offer but the walk skips the sheet steps and points at Party status only (a thinner version of §6), with the full DM adaptation as later work.

## 11. Details the builder can settle

- Exact caption wording, tightened at build time against the generic-copy rule (all on-page text generic for anyone; the two protected lines are untouched by this build).
- Caption dock position per step (top vs bottom), ring styling, dim opacity, and step-count label format — within §3's rules.
- The ready-made device label's exact shape (§7), and renaming affordances in Settings (already exist via the device list).
- Whether *Skip this step* and *Skip tour* are both needed on every caption, or Skip tour alone suffices with the missing-target fallback — §3's dead-end rule is the requirement, the buttons are the mechanism.
- The tour's internal step list as data (one entry per step: target, caption, advance rule), carrying the tour's version id (§8), so future steps — map overhaul, narration voices — and future tour versions can be added without reworking the runner.
- Fix-batch 176's stale-copy fix is **not** in this build unless Nathan says so; it is a separate one-line copy change whose timing he already has noted.

---

## Addendum — 2026-12-21 (copy-audit batch): the DM walk gains an AI key stop

Nathan's ruling, 2026-12-21 ~11:55 PT: the AI running the game is the site's main feature, and the tour skipping the AI key entirely was a real gap. The **DM walk only** gains one stop (the player and explorer walks are unchanged, step for step):

- **Placement:** immediately after the AI Chat stop — the DM has just met the chat; now they learn where the AI behind it connects. The DM walk goes from eleven steps to twelve; the new stop is step 9, and the dice/pinning stops renumber after it. (Same-day update: the DM-controls stop of fix-batch 196 later took step 2, so the key stop stands at step 10 of 13 — see the addendum below.)
- **Route:** menu → Settings → the Story tab → the **Your AI** card, using the tour's existing mechanics — the real route, the real control highlighted, the visibility rule (fix-batch 190) guaranteeing the target is genuinely on screen. The route hops are action steps (the player taps each); the Your AI stop itself is look-only and advances on Next.
- **Look-only, strictly:** the tour never asks for, handles, or fakes a key. The caption teaches three true things: the site's AI can run the campaign; this is where the DM connects their own AI key; connecting is free and the key stays theirs (saved on their account, never shown to players). It names where the per-campaign AI DM switch lives (Campaign Settings → AI DM) and does **not** promise the key alone turns the AI DM on.
- **Versioning:** the stop is amended into tour **v1 in place**. No new tour version is minted and the tour is **not** re-offered to accounts that already settled v1; the amendment simply stands in the walk for anyone who runs it from here on (first run or Settings → Help re-run).

## Addendum — 2026-12-21 (fix-batch 191–197): runner authority and the phone re-test fixes

From Nathan's live v510 phone re-test and his rulings the same day:

- **Runner authority (191, Nathan's words: "It should be able to open tabs and character cards as needed and scroll if needed").** The runner may manipulate VIEW state to make a step's subject true and visible: scroll the page and containers, switch tabs, expand character cards, open panels. Where a caption asserts a state, the runner establishes it when it can (a step may carry a `prepare()` the runner runs while making the step visible) rather than only degrading the wording. The line that still holds: a step teaching a specific tap (the menu route hops, the Logs tap, the AI Chat tap) still waits for the player's real tap — the runner prepares the stage; the player takes the taught action. Also under 191: the runner re-resolves a step's targets while making them visible (a re-rendered list no longer strands the step on a detached node) and scrolls the window itself, aligning a taller-than-screen subject (an open sheet) by its top.
- **Look-only steps are covered (192, Nathan's words: highlighting is not an invitation).** An informational step draws its ring but an invisible overlay covers the ringed control: a tap lands on the overlay and does nothing — no navigation, no advance. Action steps keep the open hole and the real tap, exactly as shipped.
- **Captions never cover what they name (193).** Caption placement is gap-aware: above the target if that gap fits, else below, else (a panel that spans the screen) centred over the target's middle band, clear of its header controls and bottom input row.
- **The end card says "That's the basics" (194)** and points the player at exploring on their own, with Settings → Help named for the written explanations and the re-run. One shared card for all three walks.
- **The walk is chosen by role, not by acting mode (195).** A user who holds the DM role at the table (`isDm() || isPartyDm(...)`, the mode logic's own DM test) gets the DM walk even when they also play a character and their acting mode is Player. To present the DM walk the runner borrows DM mode for the length of the tour through the stored role choice — the app's own switch for acting as DM at a table, and the one input the mode derivation always honours (a bare mode flip is re-derived back to Player by the DM screen's own refresh, because the DM plays a character). The player's previous stored choice — including "no choice stored" — is restored verbatim on every exit. If the role-test override is set, the tour does not borrow.
- **The DM walk points out the DM controls (196).** Step 2 rings the floating wand button (`#dm-btn`); when the button is not rendered (a DM in Player mode with the override holding them there) the step degrades to wording that still teaches where the button lives in DM mode. The DM walk is now 13 steps: DM screen, DM controls, party status, own character, then the shared menu groups from step 5.
- **The player's scrolling is locked while the tour is up (197).** Gestures on the overlay do not scroll the page behind it; the runner's own programmatic scrolling keeps working; the lock lifts when the tour ends.
