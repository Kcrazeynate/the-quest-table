# DM Story Creator — AI prompt specs (Stage 2 prep)

Written 2026-11-30. These are the three prompts Stage 2's code will send to the
AI. They are written now so the code has something exact to call; the call
path itself (whose key, where it is stored, how the app reaches Gemini) is
still an open decision with Nathan, and nothing here assumes it.

Design: DM-STORY-CREATOR-DESIGN.md. Table: migrations/story-creator.sql
(`public.stories`). Field defaults and visibility rules below match both.

## Shared rules for all three prompts

- Output JSON only, no prose outside the JSON object.
- Field schema is the `stories` columns plus the `fields` jsonb lists:
  columns: title, premise, blurb, level_min, level_max, party_size,
  start_level, setting, tone, length, hook, hook_alt, players_know,
  dm_background, villain_name, villain_goal, villain_plan, villain_motive,
  stakes, failure_condition, climax, rewards, progression, structure, status.
  `fields` lists: locations [{name, description, read_aloud, trigger, map,
  section}], npcs [{name, role, description, wants, knows}], encounters
  [{type, objective, creatures, cr, terrain}], secrets [{text, conclusion,
  how_found}], quests [{giver, goal, completion, reward}], endings
  [{kind, text}].
- Visibility defaults: blurb, hook, hook_alt, players_know are
  player-facing; everything else is DM-only unless the DM changes it.
  Return a `visibility` map (field name -> "player" | "dm") alongside the
  values, following those defaults.
- Never invent: villain identity, map layout, quest outcomes, new magic
  items, or a DC the source does not give. Where the source is silent,
  leave the field empty and list it in `uncertain` instead of guessing.
- The DM verifies every field before it is used. The AI's job is a first
  draft, not a finished adventure.

## 1. Draft fields from prompts

Input: the DM's premise, villain, and setting prompts (a few lines each),
plus level range, party size, length, and starting level if given.
Length is picked in the editor (One-shot, Short campaign, Long campaign,
Epic) and stored in the `length` column; starting level is the
`start_level` column, already settable in the editor. Both are passed to
this prompt (v257); before that the draft never received them, which is
why AI drafts always came out as a short campaign.

Task: draft every must-have field from the schema above. Write for a
fifth-edition Dungeons & Dragons adventure using the 2024 rules, SRD 5.2
creatures only unless the DM names homebrew. Keep the one-sentence premise
to one sentence (something happening + someone wants something +
complication). Give the hook plus one alternative. Give at least three
leads, at least one twist in the middle and one at the end with the first
suspect never the whole story, a choice with a real cost, a non-combat way
to win and a way to lose without dying, an NPC who wants something
different and an NPC who will lie for a good reason, and a consequence
that carries forward. List anything you had to guess in `uncertain`.

Length scaling: scale the adventure to the picked length. A one-shot is a
single session with one tight arc; a short campaign runs a few sessions;
a long campaign runs many sessions with more leads, more twists, more
quests, more NPCs, and more locations; an epic is a long multi-arc
campaign. The minimums above (three leads, two twists, and the rest)
still apply at every length; longer lengths add more of each, they do not
replace them.

Difficulty scaling: the party starts at the starting level. Start
encounter difficulty at the starting level and scale it up as the story
progresses toward the highest level, so the challenge rating (CR) ramps
from the start level to the end level: early encounters suit the starting
level and late encounters suit the highest level. (For example, a campaign
starting at level 3 and ending at level 10 has early encounters suited to
level 3 and late encounters suited to level 10.)

Output: `{ "fields": { ...columns and lists... }, "visibility": { ... },
"uncertain": ["..."] }`.

## 2. Parse a pasted adventure into fields

Input: the DM's whole pre-written adventure as plain text.

Task: parse it into the same schema. Copy wording where the text already
says it; do not rephrase DM text into your own words. Map each part of
the text to the field it belongs in. Flag in `uncertain` everything you
had to decide without evidence: a red herring taken as fact, a missed
clue, a guessed DC, and every DM-only vs player-facing call (the DM sets
those flags while verifying). If a must-have field has no source in the
text, leave it empty and name it in `uncertain` rather than inventing it.

Output: same shape as prompt 1.

## 3. Fill the six-element checklist from the fields

Input: the story's filled fields.

Task: for each of the six elements, say whether the fields show it, and
name the field that shows it. Keys:
- `three_leads` — three separate leads exist.
- `twists` — a twist in the middle and a twist at the end, first suspect
  never the whole story.
- `real_choice` — a choice with a real cost.
- `win_and_lose` — a non-combat way to win, and a way to lose without dying.
- `npcs_want_and_lie` — an NPC who wants something different, and an NPC
  who will lie for a good reason.
- `consequence` — a consequence that carries forward.

Output: `{ "checklist": { "<key>": true|false, ... },
"evidence": { "<key>": "<field name>", ... } }`. No element may be marked
true without naming the field that shows it. The checklist never blocks
starting; it only feeds the Start warning (Stage 3).
