# The Quest Table: Business Plan (Hosted Service)

Planned for the business way: one hosted service where any group can run their own campaign with their own AI as DM. Launch on the free tiers; move to a paid server only when usage grows.

## The idea

The Quest Table is a hosted service where any group can run their own tabletop RPG campaign with their own AI as DM. Sign up, create a campaign, invite your players, pick your AI DM, and play. No setup, no server, no code.

## Who it is for

- Groups who want to play D&D and tabletop RPGs with an AI DM.
- Groups who want a shared Table (board, log, characters, battle, maps, music) without setting up their own server.
- People who already use ChatGPT, Perplexity, Gemini, Claude, or another AI and want that AI to run their game.

## What it is (the product)

One hosted site (The Quest Table) where each group gets their own campaign space. Each campaign has: a message board, a campaign log, character sheets, companions, quests, NPCs, a dice roller, a battle tracker, maps (world and area), music, and an AI chat box.

The AI DM: each campaign picks its AI (ChatGPT, Perplexity, Gemini, Claude, and so on) and enters its own API key. The AI gets the campaign's state and log as context, plus the DM rules, and it narrates and runs the game.

Voice: dictate to the AI (speech-to-text) and hear the narration read aloud (text-to-speech), both in the browser.

## How it works (user journey)

1. Sign up (email).
2. Create a campaign (name, world, adventure).
3. Pick your AI DM and enter your API key (stored securely; only your campaign can use it).
4. Invite your players (link or email).
5. Play: board, log, characters, dice, battle, maps, music, AI chat.
6. The AI DM reads the campaign state and log, so it knows what is happening and can DM.

## Architecture

- Frontend: the existing Table (HTML, CSS, JS). For the business, host it on Cloudflare Pages (free, unlimited static requests and bandwidth). Do NOT use GitHub Pages for the business (GitHub's terms do not allow using Pages as free hosting for a commercial business) and do NOT use Vercel Hobby (non-commercial personal use only).
- Backend: Supabase (Postgres, Auth, Realtime, Edge Functions, Storage).
  - Multi-tenant: every row carries a campaign_id. Row Level Security (RLS) ensures a user only sees their own campaigns' data.
  - Auth: Supabase Auth (email and password, or magic link). Each user belongs to one or more campaigns with a role (DM, player).
  - Realtime: Supabase Realtime for the board, music, and battle.
  - Edge Functions: server-side work that cannot be done in the browser, for example calling an AI API with a key that must not be exposed to the browser.
- AI DM (BYOK, bring your own key):
  - Each campaign's DM enters their own API key for their chosen provider. The key is stored encrypted in the backend, never exposed to other users' browsers.
  - Providers: OpenAI (ChatGPT), Perplexity, Google (Gemini), Anthropic (Claude), or any provider with a chat API.
  - The AI gets: the campaign state (characters, quests, NPCs, places), the recent log and board, the DM instructions (the DM Code and rules), and the player's message. It replies as the DM.
  - "Rick" (Nathan's personal DM) is only for Nathan's campaign. Other groups use their own AI. Rick is Nathan's personal agent, not a shared service.
- Voice: dictation via the browser's Web Speech API; narration playback via the browser's speechSynthesis. Both client-side.

## Free hosting — yes, there is a free way

- Frontend: Cloudflare Pages. Free, unlimited static requests and bandwidth, 500 builds a month, 100 projects, 20,000 files per site, 25 MiB per file. Workers free tier: 100,000 requests a day.
- Backend: Supabase free tier. $0, 2 active projects, 500 MB database per project, 5 GB egress a month (plus 5 GB cached egress), 1 GB file storage, 50,000 monthly active users, 500,000 Edge Function invocations a month, 200 concurrent Realtime connections.
- AI usage: BYOK, so each group pays their own AI provider. Nathan pays nothing for AI calls.
- Total cost at launch: $0.

Caveats:

- Supabase free projects pause after 1 week of inactivity. Regular use keeps it awake. If it becomes a problem, Pro ($25 a month) never pauses.
- GitHub Pages and Vercel Hobby are NOT suitable for a business (GitHub Pages terms forbid commercial use; Vercel Hobby is non-commercial only). Use Cloudflare Pages.
- The free tier covers a launch with dozens of campaigns. When usage grows, upgrade Supabase Pro ($25 a month: 8 GB disk, 250 GB egress, 100,000 monthly active users, 2 million Edge Function invocations). That is the "launch to a server later" step, and you only pay when it grows.

## Business model

- Joining someone's game is always free. Players never pay to join.
- The host (the DM or campaign owner) pays for the tier. How many players can join depends on whether the host paid.
- Free tier: 1 campaign, party of two max, core features (board, log, characters, dice, battle, maps, music, AI chat with BYOK), or join a paid hosted campaign.
- Paid tier: more players, more campaigns, more storage, priority support, custom themes. Exact price still to be set.
- The price takes BYOK into account: each group pays for their own AI API usage, so the subscription only covers hosting and infrastructure, not AI calls. It is priced lower than a service that includes AI.
- Or: free for all while it is small, add paid tiers once there is demand. Do not charge until it is proven.

## Advertising and tipping revenue (free site model)

The site is free for everyone: no paywall, no required payment, full features for all. People can play and create whatever they want on it. The money comes from three places, none of which gate access: display ads off to the side, tips to creators, and affiliate links.

This is also the model that fits Wizards of the Coast's Fan Content Policy best. The policy requires fan content to be free and explicitly allows creators to "subsidize your Fan Content by taking advantage of sponsorships, ad revenue, and donations, so long as it doesn't interfere with the Community's access." A free site with ads on the side and a tip jar is inside that policy; a paywall is not.

### Display ads: how they work

- The ads live in a sidebar (or a side column) on the public pages: the landing page, the Mission Board, starter pages, and help pages. They never sit inside the campaign play view (board, battle tracker, maps, character sheets). During play the table is the whole screen; ads stay out of the way.
- The money is per thousand page views (RPM). Gaming is a low-paying niche: roughly $2 to $3 per 1,000 page views for US, UK, Canadian, and Australian readers, less for the rest of the world. A realistic planning figure is about $2.80 per 1,000 Tier-1 page views.
- What that earns: 10,000 page views a month is about $20 to $30 a month. 100,000 is about $200 to $300 a month. It takes roughly 10,000 page views a month to cover the $25 Supabase Pro server. Ads are slow money compared to subscriptions (six paying hosts at $5 a month is about $27 a month), but they fit a free site and they grow with traffic instead of with paywalls.
- Ad blockers cut into it. A good share of tabletop players run blockers, so real earnings land below the benchmarks. Treat the figures above as a ceiling, not a promise.

### The ad network ladder (how you get ads)

Start at the bottom and move up as traffic grows. Each step pays better than the last.

1. **Google AdSense (from day one, no traffic minimum).** Free to apply, no minimum traffic, and you can serve ads the same day you are accepted. Approval is about content and policy compliance, not traffic: the site needs original content on public pages, a privacy policy, and to be live on a real domain. AdSense keeps 32% and pays the publisher 68%. Payout is monthly once you reach $100. This is the starting point.
2. **Journey by Mediavine (from 1,000 sessions a month from the US, UK, Canada, Australia, Germany, France, or the Netherlands).** The first step up from AdSense. Publisher keeps 70%, paid on Net 65 (about two months after the impressions). Domain must be at least 4 months old with original content.
3. **Raptive (from 25,000 page views a month).** Publisher keeps about 75%. Most traffic must come from Tier-1 countries.
4. **Mediavine full program (from $5,000 a year in ad revenue).** Publisher keeps 75%, rising to 90% at higher earnings. Entry is by revenue, not traffic, so you have to have earned at that level already (which means running ads somewhere first).
5. **Ezoic is not the step it used to be.** New sites now need 250,000 monthly users. Skip it unless the site gets very large.

How to actually get AdSense: put the site on its real domain (Cloudflare Pages, already planned), make sure the public pages have real content (landing page, Mission Board, starter pages, help), add a privacy policy page and cookie consent for EU visitors (AdSense requires both), apply at adsense.google.com, and paste the ad code into the sidebar slot. One or two ad units, sidebar only.

### Affiliate links (the natural fit for a D&D site)

These are not display ads; they are links to products the audience already buys, and the site earns a cut when someone buys through them. They fit on starter cards ("buy the book here") and on the board. Real programs, all free to join:

- **DMsGuild and DriveThruRPG**: the leading source for PDF sourcebooks and adventures. A D&D site's most natural affiliate.
- **Amazon Associates**: books, dice, minis, and everything else; low commission but huge catalog.
- **FanRoll (Metallic Dice Games)**: 10% commission on every dice sale through a referral link or coupon code, 30-day cookie, paid monthly via PayPal.
- **Die Hard Dice**: has its own affiliate program ("Dicefiliates") for creators and podcasts.
- **HeroForge** (custom minis) and **Humble Bundle** (game bundles) also run affiliate programs.

Mark every affiliate link clearly as one. Only recommend products the site actually uses or trusts.

### Tipping creators

Players can tip the creator of an adventure they played and liked. This is the creator revenue stream (decided as a later phase, after subscriptions): the tip goes to the adventure's author, and the site takes a small platform cut to be decided. Payments go through Stripe when that is built (Stripe takes 2.9% plus $0.30 per payment). Tipping is unpredictable and creator-dependent; treat it as a bonus, not the budget.

### Constraints to plan around

- **Adult content vs ad networks.** The plan allows adult-only campaigns, but AdSense, Mediavine, and Raptive do not allow adult content. Ads run only on clean public pages (landing, board, starters, help). Adult campaigns get no ads, and no ad-serving page can carry adult content. If adult content ever touches a page with ads, it risks the whole ad account.
- **The app is a single-page app, not a content site.** AdSense counts page views, and the campaign view is one URL with many tabs. Ads only make sense on the public pages with real URLs (landing, board, starter detail). The private campaign views behind sign-in are not good ad surfaces anyway, since the content is user-generated and private.
- **Privacy policy and consent.** AdSense requires a privacy policy page, and EU visitors need cookie consent before personalized ads. Both are small pages to add at launch.
- **Donations.** A tip jar for the site itself (Ko-fi, Patreon, or a donate button) is allowed under the Fan Content Policy and costs nothing to add. It is the simplest revenue line and the first one to turn on.

### What it earns vs what it costs

- Costs: $0 at launch (Cloudflare Pages free, Supabase free). $25 a month for Supabase Pro when usage grows, plus about $12 a year for the domain.
- Break-even on ads alone: roughly 10,000 page views a month covers the $25 server. Below that, donations and affiliate links carry it.
- Compared to subscriptions: six paying hosts at $5 a month is about $27 a month, which ads need roughly 10,000 page views a month to match. Subscriptions are faster money; ads are slower but let the site stay completely free.

## Promotion (free model: getting the views)

The whole plan is organic, not paid. At about $2.80 per 1,000 page views, a new user would have to generate hundreds of page views to be worth a dollar of ad spend, so paid user acquisition loses money. The product itself is the promotion engine.

### The channels, in order of leverage

- **The creator flywheel (strongest).** Every creator who shares an adventure on the Mission Board brings their own players with them, and those players see the site. The pitch to creators: publish free, get tipped, get featured. Each shared story is a public page anyone can link to. This is self-reinforcing and the one channel that grows on its own.
- **The free starters as search traffic.** People already search for Frozen Sick, Lost Mine, Icespire Peak, and "play D&D online free" by name. Each starter's board page is a landing page for those searches. Do not try to outrank Roll20 and D&D Beyond for "free D&D online" head-on; win the long tail: the specific adventure names plus "online" and "free."
- **Reddit, as a community member, not an advertiser.** r/DnD, r/DMAcademy, r/dndnext, r/lfg. An "I built a free tool" post does well when it is honest and the poster is actually part of the community; the fact that it is genuinely free is what makes it welcome instead of spam. r/lfg fits the Mission Board idea directly. One good launch post beats ten drive-by links.
- **Short video.** Thirty-second demos on TikTok, Reels, and YouTube Shorts: the table, the DM animations, the music syncing across phones. The D&D community there is huge. One clip of an animation landing on everyone's phone at the same time is the whole pitch.
- **Discord.** The big D&D servers mostly have a self-promo channel, and a lot of DMs live there. A Quest Table server of its own comes later, once there is a community to put in it.
- **A launch day.** Product Hunt and a Show HN post, once, when the front door is solid. D&D tools do well there when they are free.
- **Small actual-play creators.** The highest leverage and the slowest: a small streamer or YouTuber running a campaign on the table shows it to exactly the right audience. Reach out to a few once the product is stable, not before.

### What the site needs first

- Ad views come from public pages, not from the table itself, since play happens behind sign-in on one URL. The site needs public content people keep visiting: the board, the starters, help pages, and a few DM guides.
- Do not spend the launch spike on a half-built front door. Landing to board to starting a campaign has to work cleanly first.

### Sequence

1. Get the public pages solid (help section is already next in the finish order).
2. One launch push on Reddit and Product Hunt the same week.
3. Slow drip after that: one guide or starter page a week, plus creator outreach. The views compound.

## Phases

- Phase 1, Multi-campaign (foundation): add campaign_id to all tables, RLS policies, Supabase Auth, campaign switching in the Table, campaign creation. Test with a second campaign to prove isolation.
- Phase 2, AI DM provider picker and BYOK: provider picker in the AI chat box, secure API key storage (encrypted), campaign context sent to the AI, DM instructions. Test with ChatGPT and Gemini.
- Phase 3, Onboarding: sign-up, create campaign, invite players (link or email), pick AI DM, guided setup. A new group goes from sign-up to playing in 10 minutes.
- Phase 4, Launch (free): deploy the frontend to Cloudflare Pages, backend on the Supabase free tier. Invite a few friendly groups to try it. Gather feedback.
- Phase 5, Scale: when usage grows, upgrade Supabase Pro ($25 a month), add paid tiers, move to a paid server if needed.

## Decisions locked (Nathan, 2026-11-25)

- The "Rick" DM: only for Nathan's campaign (BYOK only for others).
- Name and branding: the hosted service keeps the name "The Quest Table".
- Content: user campaigns are their own; the Table uses SRD content for rules. Avoid D&D trademarks in branding (already done).
- Moderation: basic moderation (abuse reporting). Adult-only campaigns with adult content are allowed; nothing illegal.
- Pricing model: joining someone's game is always free. How many players can join depends on whether the host paid. The price takes BYOK into account (each group pays for their own AI, so the subscription only covers hosting and infrastructure). Exact price still to be set.

## Player usability — modes and live play (Nathan, 2026-11-26)

- Modes: remote first, in-person second. Remote is the mode where the app carries the whole game; in person the app is a helper, not the table.
- Voice/video: Discord integration, not built in. Each campaign links to a Discord voice channel; the Table has a join-voice button that drops the player straight into it. Hybrid table (five in person, one phoning in): the remote player sees the same map, board, and initiative as the table, and their rolls and messages show up on the table display.
- Table view: a player-facing display mode for a shared screen (TV or laptop on the table) showing just the map and the story, no menus. The DM runs two screens by opening the Table twice: table display (player view) plus their laptop (DM tools view), kept in sync live.
- DM-to-player signals: sent over the live channel (Supabase Realtime), NOT Bluetooth. iPhones cannot do Bluetooth from a web page, Bluetooth only works in the same room (breaks the remote player), and pairing is friction. Realtime does the same job and works for the phoning-in player too. The DM (or AI DM) sends turn, damage, conditions, and story beats to players' phones.
- Turn/effect signals: in-app green highlight around the screen plus a sound; phone vibrate on Android (iOS web pages cannot vibrate the phone); push notification when the app is closed (push already built for board posts; extend it to turn signals).
- Manual dice entry: DM-controlled, per player or whole party. The DM flips it on (for example, in-person night, everyone rolls physical dice; or one player with real dice). Entries show in the log as manual with the player's name. Players cannot enable it themselves.
- Photo-to-map: the DM photographs a hand-drawn physical map and the app straightens it into a digital area map. The fiddly part is grid alignment so tokens sit right; the DM drags the corners to align it.
- AI DM as the DM for small groups: a lot of people struggle to play because groups are small and no one wants to DM. The AI DM runs the game and sends turn/effect signals to players' phones. This is a core value of the product.
- DM/player view split: yes. The DM sees enemy health, hidden map areas, and secret notes; the player view does not. The AI DM also needs its own control surface (strictness dial, tone, pacing, per the DM Code).
- Live session view: a compact "at the table" screen with hit points, initiative order, current map, last few story posts, and one-tap dice, all on one screen with no menu digging mid-combat. Hit points, spell slots, and conditions tappable and quick, visible to the DM live.

## Decisions still needed (Nathan's calls)

- Exact paid tier price and player limits.
- Whether the free model (ads plus tips plus affiliates) replaces the paid tiers or sits alongside them. Nathan likes the free-site idea (2026-12-02): completely free, people create whatever they want, tip the creator, ads off to the side out of the way.

## Risks

- API key security: keys must be encrypted and never exposed to other users' browsers.
- Cost: if Nathan provides a shared AI key, he pays for all usage. BYOK avoids this.
- Scale: Supabase free tier limits (500 MB database, 5 GB egress, 50,000 monthly active users, 500,000 Edge Function invocations, 1-week inactivity pause). Monitor usage and upgrade before hitting limits.
- Wizards of the Coast: do not use D&D or Dungeons and Dragons in branding; SRD content only for rules.
- GitHub Pages and Vercel Hobby: not allowed for commercial use; use Cloudflare Pages for the business.

## Sources (hosting limits, checked November 2026)

- Supabase billing docs: https://supabase.com/docs/guides/platform/billing-on-supabase
- Supabase free tier limits, 2026: https://dev.to/nayankyada/supabase-pricing-2026-free-tier-limits-compute-costs-when-to-upgrade-52af
- Static hosting free tiers compared (Cloudflare Pages, Vercel Hobby, Netlify Free, GitHub Pages), November 2026: https://zenn.dev/yythzy/articles/free-hosting-static?locale=en
- Hosting free tiers side by side, checked September 2026: https://flaviocopes.com/hosting-free-tiers/

## Sources (advertising and affiliate revenue, checked December 2026)

- AdSense RPM benchmarks by niche and region (gaming about $2.80 per 1,000 Tier-1 page views; AdSense has no traffic minimum; publisher keeps 68%): https://www.appadrevenue.com/adsense-revenue-calculator
- Google's own AdSense calculator figures (page RPM $1 to $4.50 for most categories; 100,000 page views earns about $90 to $430 a month): https://www.outrank.so/blog/adsense-revenue-calculator
- Ad network entry requirements compared, late 2026 (Journey by Mediavine from 1,000 Tier-1 sessions, Raptive from 25,000 page views, Mediavine full from $5,000 a year in ad revenue, Ezoic now 250,000 monthly users): https://www.outrank.so/blog/best-ad-networks-for-bloggers
- RPGBOT sponsors and affiliates page (direct sales, podcast and newsletter sponsors, and its affiliate list): https://rpgbot.net/about/sponsors/
- FanRoll affiliate program (10% commission on dice sales, 30-day cookie, paid monthly via PayPal): https://www.fanrolldice.com/blogs/news/love-fanroll-join-our-affiliate-program
- Die Hard Dice affiliate program ("Dicefiliates"): https://www.dieharddice.com/pages/dicefiliate
- Wizards of the Coast Fan Content Policy (fan content must be free; sponsorships, ad revenue, and donations explicitly allowed to subsidize it; verbatim copying of Wizards IP is not fan content): https://company.wizards.com/en/legal/fancontentpolicy
