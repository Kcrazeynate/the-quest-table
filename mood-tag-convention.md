# Mood tag convention (2026-12-06, v312)

Nathan: tag messages so Auto reads the tag instead of keyword-guessing
the mood from narration text — and the AI DM picks the mood itself when
it narrates.

## The tag

`[mood:<mood>]`, where `<mood>` is one of `opening`, `travel`,
`combat`, `dungeon`, `town`, `rest`.

- AI chat narration: `[AI chat] [mood:town] <narration>`
- Board DM post: `[mood:town] <narration>` — mood tag first, before any
  `[Decision]` or scene marker.
- A human DM posting on the board picks it from the Mood dropdown next
  to the post type (default Auto = no tag, keyword fallback).

## Who sets it

- **AI DM (Rick, Couples Campaign chat):** picks the mood for the scene
  it is narrating and includes the tag on every narration post. Rule is
  in the DM Code (`~/workspace/dnd-campaign-couples/dm-code.md`,
  "Mood tag on every narration post"), which the DM reads at the start
  of every session. The DM never mentions the tag in play.
- **In-app AI:** there is currently no in-app AI that posts DM narration
  to the player-facing chat (the DM private AI chat is localStorage-only
  and never posts; the gemini-ai Edge Function just runs whatever prompt
  it is given). If an in-app AI DM reply is ever built, its prompt must
  tell it to choose the scene mood and return the narration with the tag
  in the same format — the app already parses it.
- **Human DM on the board:** the Mood dropdown in the Turn Log composer.

## What it means

The mood of the scene being narrated, not what was talked about:

- `town` — a settlement at work (Gnomengarde, Riverton, a tavern).
- `travel` — on the road, between places.
- `dungeon` — below ground, ruins, caves, a lair.
- `rest` — actually resting, camping, sleeping, a long/short rest.
- `combat` — a fight happening right now. Talk about a fight that has
  not started is not combat (a real fight forces combat anyway).
- `opening` — before the story starts, setup.

If the narrator genuinely cannot tell, it leaves the tag off and the
keyword fallback guesses. A wrong tag is worse than no tag.

## How Auto reads it

`maybeAutoMoodFromAll()` in `app.js`: the newest eligible narration
(board or AI chat) with a tag wins outright — Auto sets that mood, so
the music and the background follow the scene. Manual mood pick still
wins over a tag; a real battle still forces combat.

Keyword classification is only the fallback for untagged posts
(newest 8, clear winner, score >= 2 and strictly ahead; a single
newest post only wins with at least two keyword hits, score >= 6).

## Where it is hidden

Players never see the tag. It is stripped in:

- `aiChatText()` — AI chat bubbles and TTS (it is never read aloud).
- `messageTag()` / board rendering — Turn Log cards.
- The auto-log trigger (`migrations/auto-log-strip-mood-tag.sql`) —
  Campaign Log entries never carry it.

## Why this replaced keyword-guessing

2026-12-06: the background sat on rest/camp while the party stood in
Gnomengarde. The newest narration said "like the rest" (meaning "the
others") and the bare-word `rest` keyword matched it; the
newest-entry-wins rule let that one word flip the mood. The bare
`rest` keyword is removed (long/short rest still count) and the
newest-wins rule now needs two keyword hits — but the tag is the real
fix: the narrator knows the scene, the classifier was guessing.
