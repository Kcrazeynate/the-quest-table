# Profile + Friends Plan

Date: 2026-12-04. Plan only, no code changed. Nathan approves this plan,
then the build starts, then CODE REVIEW before anything runs or deploys
(his rule). This builds item 65 (profile build-out) plus the friends list.

## What it is

A profile page that is a scorecard of everything you have done, with a
friends list so you can friend people and invite them to play your
campaign with you. Plus a notification section where friend requests and
campaign invites land so you can accept or decline them.

## Decisions (all Nathan's)

- Profile is a scorecard in folder tabs, like the Settings menu: **Achievements,
  Completed campaigns, Highest levels, Characters**, plus the find/connect
  side as a **Friends** tab. (Item 65 decision, 2026-12-03.)
- Finding friends: search by **gamer tag** (the unique display name).
- Friends: **send a request, they accept.** No direct add.
- Campaign invites: the host/DM sends an invite, the friend accepts if
  they want to join. On accept they go right into the campaign **and**
  the party (both). **Their character still needs DM approval** (the
  existing pending flow, unchanged).
- Only the host/DM invites for now. **Players inviting people to a
  campaign someone else is hosting is LATER** (figure out how it works
  then).
- Profile visibility: **anyone** can see a profile.
- Block list: **LATER, after profiles work.** A blocked person cannot
  see your profile or connect to you. Viewable and manageable in
  Settings. Not in this build.
- Discord: the profile should be able to **link to Discord eventually**.
  Design the profile so a Discord link/handle can slot in later. Do
  not build Discord now.
- Notification section: needed. Friend requests and campaign invites
  land there to accept or decline.

## Data model (new tables)

No friends, invites, notifications, achievements, or blocks table
exists today (verified live 2026-12-04). `profiles` has user_id,
display_name (gamer tag), bio, looking_for, updated_at.
`campaign_players` has campaign_id, user_id, joined_at, left_at.

- `friend_requests`: id, from_user_id, to_user_id, status
  ('pending', 'accepted', 'declined'), created_at, responded_at.
  One pending request per (from, to) pair.
- `friendships`: id, user_id, friend_id, created_at. Two rows per
  friendship (A to B and B to A) so "my friends" is a simple query.
- `campaign_invites`: id, campaign_id, from_user_id (the DM/host),
  to_user_id, status ('pending', 'accepted', 'declined'), created_at,
  responded_at. One pending invite per (campaign, to) pair.
- No separate notifications table. The notification section reads the
  pending rows of `friend_requests` and `campaign_invites` addressed
  to you. If more notification kinds come later, add a table then.
- No blocks table in this build (later, with the block list).

## Functions (SECURITY DEFINER RPCs, same pattern as the rest)

Revoke execute from public/anon, grant to authenticated.

- `send_friend_request(p_to_user_id)`: signed in; not yourself; not
  already friends; no pending request either way. Creates a pending
  request.
- `respond_friend_request(p_request_id, p_accept)`: only the recipient.
  Accept creates the two friendship rows; decline marks declined.
- `remove_friend(p_friend_id)`: deletes both friendship rows.
- `send_campaign_invite(p_campaign_id, p_to_user_id)`: only the
  campaign's DM/host (owner or party DM). Not already a member; no
  pending invite for that person in that campaign.
- `respond_campaign_invite(p_invite_id, p_accept)`: only the recipient.
  Accept adds them to `campaign_members` (role 'player') **and** to
  `party_members` for the campaign's party (role 'player'). Decline
  marks declined. The character they bring still goes through the
  existing pending approval flow (`approvePendingCharacter`,
  unchanged).
- When the block list lands later, add a "not blocked" check to the
  send functions. The functions are written so that check slots in.

## App

- **Profile page**, folder tabs like Settings:
  - **Completed campaigns**: campaigns with completed_at set where you
    are or were a member (`campaign_members` or `campaign_players`).
  - **Highest levels**: highest level across your characters, with the
    per-character levels.
  - **Characters**: your characters (vault + in campaigns), linking to
    their full sheets.
  - **Friends**: search by gamer tag, send a request, your friends
    list, unfriend. Incoming requests are handled in Notifications,
    not here, so there is one place to accept or decline.
  - **Achievements**: tab lists the starter set below.
- **Notification section**: one place listing your pending friend
  requests and campaign invites, each with Accept / Decline. A count
  badge shows when something is waiting.
- **Invite to a campaign**: from a friend on the Friends tab, or from
  the campaign page (DM/host only). Sends the invite; the friend
  answers in Notifications.
- **Profile viewing**: anyone can open a profile by gamer tag and see
  the scorecard tabs. Your own profile also shows your Friends tab
  and Notifications. (Block list later will hide a profile from
  people you blocked.)

## Achievements starter set (Nathan, 2026-12-04)

- First campaign created, then every 5 as a ranking-up tier
  (5, 10, 15, ...).
- First campaign completed, then every 5 as a ranking-up tier
  (5, 10, 15, ...).
- Play with a friend.
- Play with a full party of friends.
- Friends: making friends (first friend, then count tiers).
- DM your first campaign, then every 5 as a ranking-up tier up to
  100 for now (5, 10, 15, ..., 100). Rule (Nathan, 2026-12-04):
  you have to FINISH the campaign as the DM to earn it, so only
  completed campaigns where you are the owner or the party DM
  count.
- Host campaigns, then every 5 as a ranking-up tier up to 100 for
  now (5, 10, 15, ..., 100). Rule (Nathan, 2026-12-04): anyone
  can host, it does not have to be your own campaign, and even a
  solo campaign counts, but it has to be completed. No 2-member
  minimum.
- Ranking tiers cap at 100 for now (applies to created, completed,
  DM'd, and hosted).
- Anti-farm: campaign_created, campaign_completed, and campaign_dm
  only count campaigns with at least 2 members. Alt accounts
  (Nathan, 2026-12-04): an alternate account tied to a different
  email does not matter, it looks like more traffic for the site
  anyway, so no extra activity signal is required.
- More later: other achievements that prompt interaction with the
  site.

## Build order

1. Migration: the three new tables + the five RPCs + grants.
2. App: profile scorecard tabs (Completed campaigns, Highest levels,
   Characters) + Friends tab.
3. App: campaign invites (send + accept/decline).
4. App: notification section + badge.
5. Achievements tab with the starter set above.
6. Code review (Nathan + Copilot) before anything runs or deploys.
7. Nathan runs the migration, then deploy, then live phone test.

## Later (not in this build)

- Block list (Settings, viewable and manageable; blocked people cannot
  see your profile or connect to you).
- Discord link on the profile.
- Players inviting people to a campaign someone else hosts.
- Full achievements catalog and earning rules beyond the starter set.
