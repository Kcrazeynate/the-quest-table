// The Quest Table app logic.
// Tabs, Supabase reads and writes, dice roller, battle tracker.

(function () {
  "use strict";

  var PLACEHOLDER_URL = "PASTE_SUPABASE_URL_HERE";
  var PLACEHOLDER_KEY = "PASTE_SUPABASE_ANON_KEY_HERE";

  var db = null;
  var configured = false;
  var selectedDie = 20;
  var selectedCount = 1;
  var combatants = [];
  var currentTurn = 0;
  var battleState = { round: 1, current_combatant_id: null };
  var battleStateReady = false;

  // ---------- multi-campaign + auth (Phase 1, Step 2) ----------
  //
  // Every row in every table carries a campaign_id, and every query
  // filters on the active campaign (see campaignId()). The active
  // campaign is stored per device; switching campaigns reloads the
  // page so no stale per-campaign state survives the switch.
  // Sign-in is Supabase Auth (email/password). The old shared
  // passphrase gate is gone, and the DM passphrase is gone too: DM
  // powers come from the member role in campaign_members.

  var COUPLES_CAMPAIGN_ID = "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d";
  var ACTIVE_CAMPAIGN_KEY = "hub-active-campaign";
  var MY_PLAYER_KEY_PREFIX = "hub-my-player-";

  var currentUser = null;       // supabase auth user, once signed in
  var myMemberships = [];       // campaign_members rows for currentUser
  var myCampaigns = [];         // campaigns rows for myMemberships
  var currentCampaign = null;   // the active campaign row { id, name }
  var currentRole = null;       // 'owner' | 'dm' | 'player' | null
  var appStarted = false;       // true once initApp has run (v241: enterApp is now called from the gate too, so guard against binding the app handlers twice)

  // ---------- parties (Phase 4) ----------
  //
  // A party is a persistent group of players with a DM, and it lives
  // across campaigns. When the DM starts a new campaign for the
  // party, the players are already in: no join codes, no rejoining.
  // The party's active campaign is set by the DM, so every member
  // sees the same campaign. A player can be in more than one party,
  // each with its own active campaign. Campaigns with no party keep
  // the old behavior: each player picks their own active campaign.
  var PARTY_UNAVAILABLE = "Party features need the database update. Run migrations/phase4-parties.sql in the Supabase SQL editor, then reload.";
  var PARTY_JOIN_INTENT_KEY = "hub-party-join-intent";

  var partiesAvailable = false; // true once the parties tables answer
  var myParties = [];           // parties for currentUser: { id, name, role, active_campaign_id, join_code }
  var currentParty = null;      // the party of currentCampaign, or null

  // v329: no fallback to the finished couples campaign. When no
  // campaign is resolved yet (or the load failed), this is null and
  // the State/Home glance retry (v330, limited, reason shown)
  // instead of Frozen Sick. Angela's AI hit the finished state because a stale saved
  // campaign (see resolveActiveCampaignId) made the finished story
  // the current one; a null fallback can never do that.
  function campaignId() {
    return currentCampaign ? currentCampaign.id : null;
  }

  // Table model (Phase B): characters live on the table (party),
  // the campaign is the story on it. Character reads scope by
  // party_id; story content stays on campaign_id.
  function tableId() {
    if (currentParty && currentParty.id) return currentParty.id;
    if (currentCampaign && currentCampaign.party_id) return currentCampaign.party_id;
    return null;
  }

  // Gate errors (Phase B pre-request hook) share code 42501 with
  // ordinary permission errors; distinguish by detail.
  function gateErrorKind(error) {
    if (!error) return null;
    var detail = String(error.details || error.detail || "");
    var msg = String(error.message || "");
    if (detail.indexOf("quest_gate:stale_client") !== -1 || msg.indexOf("quest_gate:stale_client") !== -1) return "stale_client";
    if (detail.indexOf("quest_gate:maintenance") !== -1 || msg.indexOf("quest_gate:maintenance") !== -1) return "maintenance";
    return null;
  }
  function gateErrorMessage(error) {
    var kind = gateErrorKind(error);
    if (kind === "stale_client") return "This copy of the app is out of date. Refresh the page to load the new version, then try again.";
    if (kind === "maintenance") return "The Quest Table is paused for a short update. Your work is safe; try again in a few minutes.";
    return null;
  }

  function isDm() {
    return currentRole === "owner" || currentRole === "dm";
  }
  // Campaign owner/host, even when playing a character (Nathan hosts
  // the couples table while Angela is mechanical DM).
  function isCampaignOwner() {
    return !!(currentUser && currentCampaign && currentCampaign.owner_id && currentCampaign.owner_id === currentUser.id);
  }
  // Table host: whoever created the table (parties.created_by). This
  // is not the same as the active story's owner: on the Nathan &
  // Angela table Nathan created the table and plays a character,
  // while Angela is DM and owns the Dragon of Icespire Peak story,
  // so a campaign-owner check alone hid the music mode selector
  // from the host (v284).
  function isTableHost() {
    if (!currentUser) return false;
    var party = currentParty || partyById(tableId());
    return !!(party && party.created_by && party.created_by === currentUser.id);
  }
  function canControlMusic() {
    return isDm() || isCampaignOwner() || isTableHost() ||
      isPartyDm(tableId()) || hubMode === "dm";
  }

  // ---------- hub modes: View / Player / Dungeon Master (v257) ----------
  //
  // The mode is the user's role in the current campaign. Player and
  // Dungeon Master are chosen by the host when a campaign is started
  // for the party (see the role picker in the start flows); hosting
  // does not equal DMing. The choice is stored per user per campaign
  // in localStorage. There is no manual mode picker any more: the old
  // View / Interact / Dungeon Master picker in Settings is gone.
  //
  // View is the read-only fallback for someone with no character here
  // who is not the DM (a spectator). Player behaves exactly like the
  // old Interact mode: every data-mode="interact" button shows, and
  // data-mode="dm" controls stay hidden. Dungeon Master adds the
  // DM-only controls. The data-mode="interact" attribute name is
  // unchanged (the many buttons keep it); only the internal mode
  // value and the body class changed from "interact" to "player".
  //
  // The mode is derived, not restored: the old per-device hub-mode
  // value is ignored (and removed at startup), so a saved DM mode
  // can never force a Player back into DM controls.
  var hubMode = "view";
  var ROLE_CHOICE_PREFIX = "hub-role-";
  function myRoleChoice() {
    if (!currentUser) return null;
    try {
      var tid = tableId();
      if (tid) {
        var v = localStorage.getItem(ROLE_CHOICE_PREFIX + currentUser.id + ":" + tid);
        if (v === "player" || v === "dm") return v;
      }
      // One-time fallback to the old per-campaign key.
      var cid = campaignId();
      if (cid) {
        var old = localStorage.getItem(ROLE_CHOICE_PREFIX + currentUser.id + ":" + cid);
        if (old === "player" || old === "dm") return old;
      }
      return null;
    } catch (e) { return null; }
  }
  function setMyRoleChoice(role, partyId) {
    if (!currentUser) return;
    var id = partyId || tableId();
    if (!id) return;
    if (role !== "player" && role !== "dm") return;
    try { localStorage.setItem(ROLE_CHOICE_PREFIX + currentUser.id + ":" + id, role); } catch (e) {}
  }
  // The role picker's value in a start modal (story-start-role or
  // starter-start-role). Player is the default: the AI runs the game
  // unless a human picks Dungeon Master.
  function startRoleChoice(selectId) {
    var el = $(selectId);
    var v = el ? el.value : "";
    return v === "dm" ? "dm" : "player";
  }
  // The role picker HTML for a start modal. Player is selected: the
  // AI runs the game unless the host picks Dungeon Master.
  function startRolePickerHtml(selectId) {
    return '<p><label>Your role in this campaign <select id="' + selectId + '">' +
      '<option value="player" selected>Player: play your character, the AI runs the game</option>' +
      '<option value="dm">Dungeon Master: you run the game</option>' +
      '</select></label></p>';
  }
  // Does the signed-in user have an approved character in this
  // campaign? NPC companions never count (they are not player
  // characters), and neither do pending or dismissed ones.
  function hasCharacterHere(rows) {
    if (!currentUser || !rows) return false;
    var mine = myPlayerKey();
    return (rows || []).some(function (c) {
      if (!c || c.join_mode === "pending" || c.dismissed) return false;
      if (isNpcPlayer(c.player)) return false;
      return (c.user_id && c.user_id === currentUser.id) || (mine && c.player === mine);
    });
  }
  // The mode for this campaign, from the host's chosen role, or, for
  // a campaign started before the choice existed, from the default:
  // a player with a character here is a Player; the owner or party
  // DM with no character here is the DM; anyone else spectates.
  // A stored choice always wins over the default.
  function deriveHubMode(rows) {
    var choice = myRoleChoice();
    if (choice === "dm") return "dm";
    if (choice === "player") return "player";
    if (hasCharacterHere(rows)) return "player";
    if (isDm() || isPartyDm(currentParty ? currentParty.id : null)) return "dm";
    return "view";
  }
  function applyHubMode(mode) {
    hubMode = mode;
    document.body.classList.remove("mode-view", "mode-player", "mode-dm");
    document.body.classList.add("mode-" + mode);
    // A character sheet being edited must not stay open in View mode.
    if (mode === "view") closeCharModal();
    // The DM bar button only shows in DM mode (item 50), so a mode
    // change re-runs the visibility check.
    updatePreviewNote();
    renderSettingsRoleLine();
  }
  function applyDerivedMode(rows) {
    applyHubMode(deriveHubMode(rows));
  }
  // Re-derive the mode from a fresh read of this campaign's
  // characters. Used at sign-in and on campaign switch, where no
  // loader has fetched the characters yet.
  async function refreshHubMode() {
    if (!configured || !db || !currentUser || !currentCampaign) return;
    var res = await db.from("characters").select("id, player, user_id, join_mode, dismissed").eq("party_id", tableId());
    if (res.error) return;
    applyDerivedMode(res.data || []);
  }
  // The acting DM for mode purposes: the host's chosen role (or the
  // default for an older campaign), NOT the campaign_members role.
  // An owner who picked Player is a Player, and gets no DM controls.
  // The owner role still exists for ownership and transfer; it does
  // not by itself make someone the DM. Reads the cached derived
  // mode, so it never re-derives from stale or unloaded characters.
  function isActingDm() {
    return hubMode === "dm";
  }
  // The Settings readout for the current role in this campaign.
  function settingsRoleText() {
    if (hubMode === "dm") return "Dungeon Master";
    if (hubMode === "player") {
      var me = myCharacterId();
      var c = me && (charByPlayer || {})[me];
      return c ? "Player (" + (c.name || "your character") + ")" : "Player";
    }
    return "Spectator";
  }
  function renderSettingsRoleLine() {
    var el = $("settings-role-line");
    if (el) el.textContent = "Your role in this campaign: " + settingsRoleText() + ".";
  }

  // The battle_state and music_state tables have integer primary keys
  // with one row per campaign (music has two: the main row and the
  // skip-votes row). The couples campaign keeps the historic ids 1 and
  // 2. Any other campaign gets a deterministic hashed id, so the same
  // campaign always maps to the same rows and two campaigns never share
  // one. A later migration may give these tables uuid ids instead.
  function campaignIntId(kind) {
    if (!campaignId()) return null;
    if (campaignId() === COUPLES_CAMPAIGN_ID) {
      return kind === "skip" ? 2 : 1;
    }
    var s = campaignId() + ":" + kind;
    var h = 0;
    for (var i = 0; i < s.length; i++) { h = ((h << 5) - h + s.charCodeAt(i)) | 0; }
    return 1000000 + (Math.abs(h) % 1000000000);
  }
  function musicMainRowId() { return campaignIntId("music"); }
  function musicSkipRowId() { return campaignIntId("skip"); }
  function battleRowId() { return campaignIntId("battle"); }

  // Which player character belongs to the signed-in user on this device.
  // Guessed from the email address when the account first signs in
  // (nathan@... plays the "nathan" character), and changeable in the
  // Campaigns tab. The DM approval flow sets it when a character is
  // created. Until it is set, the user has no "own" character.
  function myPlayerKey() {
    if (!campaignId()) return null;
    try { return localStorage.getItem(MY_PLAYER_KEY_PREFIX + campaignId()) || null; } catch (e) { return null; }
  }
  function setMyPlayerKey(key) {
    if (!campaignId()) return;
    try {
      if (key) localStorage.setItem(MY_PLAYER_KEY_PREFIX + campaignId(), key);
      else localStorage.removeItem(MY_PLAYER_KEY_PREFIX + campaignId());
    } catch (e) {}
  }
  function guessMyPlayerKey(rows) {
    if (!currentUser || !currentUser.email) return null;
    // Ownership first: the player key is often a gamer tag, not the
    // email name (Cassian's key is "crazeynate", not "nathan"), so
    // the email guess misses it. A character owned by my account
    // is mine in this campaign.
    var owned = null;
    (rows || []).forEach(function (r) { if (r.user_id && r.user_id === currentUser.id && r.player) owned = r.player; });
    if (owned) return owned;
    var local = String(currentUser.email).split("@")[0].toLowerCase();
    var cands = [local.replace(/[^a-z0-9_-]/g, "-").replace(/^-+|-+$/g, ""), local.split(/[._-]/)[0]];
    var keys = {};
    (rows || []).forEach(function (r) { if (r.player) keys[String(r.player).toLowerCase()] = r.player; });
    for (var i = 0; i < cands.length; i++) {
      if (cands[i] && keys[cands[i]]) return keys[cands[i]];
    }
    return null;
  }

  // ---------- helpers ----------

  function $(id) {
    return document.getElementById(id);
  }

  function escapeHtml(text) {
    if (text === null || text === undefined) return "";
    return String(text)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function fmtTime(iso) {
    if (!iso) return "";
    var d = new Date(iso);
    return d.toLocaleString(undefined, {
      month: "short",
      day: "numeric",
      hour: "numeric",
      minute: "2-digit"
    });
  }

  function numOrNull(value) {
    if (value === "" || value === null || value === undefined) return null;
    var n = parseInt(value, 10);
    return isNaN(n) ? null : n;
  }

  function rollDie(sides) {
    if (window.crypto && window.crypto.getRandomValues) {
      var arr = new Uint32Array(1);
      window.crypto.getRandomValues(arr);
      return (arr[0] % sides) + 1;
    }
    return Math.floor(Math.random() * sides) + 1;
  }

  function setupNeeded() {
    appAlert("Setup is not finished yet. Fill in config.js first. See README.md.");
  }

  // ---------- campaign select (in the Quests tab) ----------
  //
  // Starter campaigns for the carousel, in display order. The detail
  // modal and the Start button read from this same list. The Start
  // button is a placeholder for now: it explains that starting will
  // send the campaign prompt to the group's AI DM. The AI handoff
  // itself is a separate step and is not wired yet.

  var STARTER_CAMPAIGNS = [
    {
      id: "frozen-sick",
      title: "Frozen Sick",
      levels: "Levels 1-3",
      source: "Free on D&D Beyond",
      author: "by Matt Mercer",
      sessions: "1-2 sessions",
      image: "assets/campaign-frozen-sick.webp",
      synopsis: "A deadly illness plagues a small mountain community. A mystery to solve, not just a dungeon to clear.",
      description: "A deadly illness called the Frigid Woe is spreading through the remote village of Palebank. The party must find where it came from, help the sick, and stop it before the whole village freezes from the inside out. A short mystery campaign with investigation, social play, and danger in the wilds beyond the village.",
      categories: ["short", "mystery", "survival", "roleplay", "casual", "family"]
    },
    {
      id: "potent-brew",
      title: "A Most Potent Brew",
      levels: "Level 1",
      source: "Winghorn Press, free",
      sessions: "1 session",
      image: "assets/campaign-potent-brew.webp",
      synopsis: "A brewery cellar has a problem, and the party is asked to deal with it. Simple, funny, and the easiest free adventure to run. A perfect first dungeon.",
      description: "The local brewery's cellar has a problem, and the brewers need brave souls to sort it out. A short, funny first dungeon with a surprise waiting below the barrels. The easiest free adventure to run, and a perfect first taste of D&D.",
      categories: ["short", "dungeon-crawl", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "icespire-peak",
      title: "Dragon of Icespire Peak",
      levels: "Levels 1-6",
      source: "Free version",
      sessions: "A few sessions",
      image: "assets/campaign-icespire-peak.webp",
      synopsis: "A white dragon named Cryovain terrorizes the frontier town of Phandalin. A sprawling adventure of quests, danger, and a dragon to face. Free version, with the first part of the adventure and the Gnomengarde section.",
      description: "The frontier town of Phandalin needs heroes. A white dragon named Cryovain has claimed Icespire Peak and terrorizes the region, while quests pile up: a missing prospector, orc raiders, a haunted lighthouse, and more. This is the free abridged version Wizards released for d20 Day, with the first part of the adventure and the Gnomengarde section, plus pre-generated characters.",
      categories: ["long", "hexcrawl", "epic-quest", "roleplay", "casual", "family"],
      // Opening jobs (v304): a starter that lists quests starts
      // with them Active, so the Quests tab and the map can track
      // them from the first session instead of the DM retyping
      // the board. Worded without the town name: the table that
      // plays this starter may call the town Phandalin or, as the
      // couples table does, Riverton.
      quests: [
        { title: "Gnomengarde", description: "The rock gnomes of Gnomengarde, southeast of town, trade magical things to the town. Their messengers have stopped coming, and no one knows why." },
        { title: "Dwarven Excavation", description: "A crew of dwarves digging an old working east in the hills has not sent word back in days. Someone needs to check on them." },
        { title: "Umbrage Hill", description: "Adabra Gwynn, a healer who lives alone on the hill southwest of town, has not been heard from. The last traveler saw something large circling above her house." }
      ]
    },
    {
      id: "lost-mine-phandelver",
      title: "Lost Mine of Phandelver",
      levels: "Levels 1-5",
      source: "Free version",
      sessions: "A full campaign",
      image: "assets/campaign-lost-mine-phandelver.webp",
      synopsis: "A missing dwarf, a lost mine, and a town in trouble. Hired to escort supplies to Phandalin, the party finds the job gone wrong, and the trail leads to a cave of goblins, a ruined mine, and a dragon's lair. Free version.",
      description: "The party is hired to escort a wagon of supplies to the frontier town of Phandalin, but the job goes wrong before they arrive. A dwarf friend has gone missing, goblins haunt the roads, and the trail leads to a mine lost for centuries, and the dragon that lairs nearby. A classic first campaign that takes a party from level 1 to 5. This is the free version; an expanded paid version also exists.",
      categories: ["long", "dungeon-crawl", "epic-quest", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "dragons-stormwreck-isle",
      title: "Intro to Stormwreck Isle",
      levels: "Level 1",
      source: "Free version",
      sessions: "1-2 sessions",
      image: "assets/campaign-dragons-stormwreck-isle.webp",
      synopsis: "Shipwrecked on a storm-lashed island, the party must survive, explore, and uncover what lurks in the ruins before the dragons that call the isle home notice them. Free version, covering the Voyage to Stormwreck Isle and Drowned Sailors encounters, which lead into the full Dragons of Stormwreck Isle.",
      description: "A storm wrecks the party's ship on a strange island, and survival comes first. As they explore the isle they find ruined towers, strange magic, and the dragons that call it home. This free version covers the Voyage to Stormwreck Isle and Drowned Sailors encounters, which lead into the full Dragons of Stormwreck Isle adventure.",
      categories: ["short", "dungeon-crawl", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "delian-tomb",
      title: "The Delian Tomb",
      levels: "Level 1",
      source: "Free",
      author: "by Matt Colville",
      sessions: "1 session",
      image: "assets/campaign-delian-tomb.webp",
      synopsis: "A small dungeon, a clear goal, and a dead wizard's tomb. Built to teach a first-time DM how to run a session, and a perfect first adventure for new players.",
      description: "A dead wizard lies in a small tomb beneath the hills, and the local lord wants his treasures back. A short dungeon with a clear goal, built to teach a first-time DM how to run a session, and a perfect first adventure for new players.",
      categories: ["short", "dungeon-crawl", "roleplay", "casual", "family"]
    },
    {
      id: "peril-pinebrook",
      title: "Peril in Pinebrook",
      levels: "Level 1",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-peril-pinebrook.webp",
      synopsis: "The party finds a newborn dragon and must carry it home to its mother, whose lair is under attack. A gentle tutorial that explains the game as you play.",
      description: "The party finds a newborn dragon, alone and far from home, and must carry it back to its mother, whose lair is under attack. A gentle tutorial adventure that explains the game as you play, made for a first session.",
      categories: ["short", "epic-quest", "roleplay", "casual", "family"]
    },
    {
      id: "moon-graymoor",
      title: "Moon over Graymoor",
      levels: "Level 1",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-moon-graymoor.webp",
      synopsis: "A short adventure for first-level characters, pitched as a good first game for a new Dungeon Master.",
      description: "A short adventure for first-level characters under a full moon, pitched as a good first game for a new Dungeon Master. A village, a mystery, and a night that goes wrong.",
      categories: ["short", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "borderlands-dagger-danger",
      title: "Borderlands Quest: Dagger Danger",
      levels: "Level 1",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-borderlands-dagger-danger.webp",
      synopsis: "A stolen heirloom, a trail into the Caves of Chaos, and a short level 1 adventure to get it back.",
      description: "A family heirloom has been stolen, and the trail leads into the Caves of Chaos. A short level 1 adventure to track the thieves down and get it back.",
      categories: ["short", "dungeon-crawl", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "wolves-welton",
      title: "The Wolves of Welton",
      levels: "Levels 2-3",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-wolves-welton.webp",
      synopsis: "A village's livestock is being taken by unusually determined wolves. A gentle one-session investigation for a 2nd or 3rd level party.",
      description: "A village's livestock is being taken, and the wolves doing it are far too determined to be ordinary beasts. A gentle one-session investigation for a 2nd or 3rd level party.",
      categories: ["short", "mystery", "roleplay", "casual", "family"]
    },
    {
      id: "death-house",
      title: "Death House",
      levels: "Levels 1-3",
      source: "Free",
      sessions: "2 sessions",
      image: "assets/campaign-death-house.webp",
      synopsis: "A haunted house on a fog-shrouded hill, and the free introduction to Curse of Strahd. Two sessions of gothic horror for levels 1 to 3.",
      description: "A haunted house stands on a fog-shrouded hill, and its doors only open one way. The free introduction to Curse of Strahd: two sessions of gothic horror for levels 1 to 3.",
      categories: ["short", "dungeon-crawl", "mystery", "roleplay", "adult"]
    },
    {
      id: "wild-sheep-chase",
      title: "A Wild Sheep Chase",
      levels: "Levels 4-5",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-wild-sheep-chase.webp",
      synopsis: "A wizard's sheep has turned into a dragon, and the party has to chase it down. A lighthearted comedy one-shot for levels 4 to 5.",
      description: "A wizard's sheep has turned into a dragon, and the party has to chase it down before it causes real trouble. A lighthearted comedy one-shot for levels 4 to 5.",
      categories: ["short", "epic-quest", "roleplay", "casual", "family"]
    },
    {
      id: "prisoner-13",
      title: "Prisoner 13",
      levels: "Level 4",
      source: "Free",
      sessions: "1 session",
      image: "assets/campaign-prisoner-13.webp",
      synopsis: "Infiltrate the icy prison of Revel's End and crack a dwarven treasure vault. A heist with real stakes, for level 4.",
      description: "Infiltrate the icy prison of Revel's End and crack a dwarven treasure vault. A heist with real stakes, for level 4 characters.",
      categories: ["short", "heist", "roleplay", "casual", "family"]
    }
  ];

  function findCampaign(id) {
    var found = null;
    STARTER_CAMPAIGNS.forEach(function (c) {
      if (c.id === id) found = c;
    });
    return found;
  }

  function initCampaigns() {
    var track = $("carousel-track");
    if (!track) return;

    // Render one card per starter campaign.
    STARTER_CAMPAIGNS.forEach(function (c) {
      var card = document.createElement("article");
      card.className = "campaign-card";
      card.tabIndex = 0;
      card.setAttribute("role", "button");
      card.setAttribute("aria-label", c.title + ", " + c.levels + ". View details.");
      card.innerHTML =
        '<img src="' + c.image + '" alt="' + c.title + ' artwork">' +
        '<div class="campaign-card-body">' +
        '<h3>' + c.title + '</h3>' +
        '<p class="meta">' + c.levels + ' | ' + c.source + '</p>' +
        '<p>' + c.synopsis + '</p>' +
        '</div>';
      card.addEventListener("click", function () { openCampaignDetail(c.id); });
      card.addEventListener("keydown", function (e) {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          openCampaignDetail(c.id);
        }
      });
      track.appendChild(card);
    });

    // Arrow buttons scroll the track by one card.
    function cardStep() {
      var first = track.querySelector(".campaign-card");
      if (!first) return 320;
      return first.offsetWidth + 16;
    }
    var prev = $("carousel-prev");
    var next = $("carousel-next");
    if (prev) {
      prev.addEventListener("click", function () {
        track.scrollBy({ left: -cardStep(), behavior: "smooth" });
      });
    }
    if (next) {
      next.addEventListener("click", function () {
        track.scrollBy({ left: cardStep(), behavior: "smooth" });
      });
    }

    // Detail modal.
    var modal = $("campaign-modal");
    var closeBtn = $("campaign-detail-close");
    var startBtn = $("campaign-start-btn");
    var startNote = $("campaign-start-note");
    var currentId = null;

    function openCampaignDetail(id) {
      var c = findCampaign(id);
      if (!c || !modal) return;
      currentId = id;
      boardDetailCampaign = null;
      boardDetailStory = null;
      var img = $("campaign-detail-img");
      img.src = c.image;
      img.alt = c.title + " artwork";
      img.style.display = "";
      $("campaign-detail-title").textContent = c.title;
      $("campaign-detail-desc").textContent = c.description;
      var extra = $("campaign-detail-extra");
      if (extra) { extra.innerHTML = ""; extra.classList.add("hidden"); }
      var tags = $("campaign-detail-tags");
      if (tags) {
        tags.innerHTML = boardCategoryTags(c.categories || []).join("");
        tags.classList.toggle("hidden", !(c.categories && c.categories.length));
      }
      var facts = modal.querySelector(".campaign-facts");
      if (facts) facts.classList.remove("hidden");
      $("campaign-detail-levels").textContent = c.levels + (c.author ? " (" + c.author + ")" : "");
      $("campaign-detail-source").textContent = c.source;
      $("campaign-detail-sessions").textContent = c.sessions;
      var ratingBox = $("campaign-detail-rating");
      if (ratingBox) {
        ratingBox.classList.remove("hidden");
        ratingBox.innerHTML = '<p class="hint">Loading ratings...</p>';
      }
      startNote.classList.add("hidden");
      startNote.textContent = "";
      startBtn.disabled = false;
      startBtn.textContent = "Start this campaign";
      modal.classList.remove("hidden");
      if (ratingBox) renderStarterRating(c, ratingBox);
    }

    // The board opens starter details too, so expose the opener.
    openStarterDetail = openCampaignDetail;

    function closeCampaignDetail() {
      if (!modal) return;
      modal.classList.add("hidden");
      currentId = null;
      boardDetailCampaign = null;
      boardDetailStory = null;
      var extra = $("campaign-detail-extra");
      if (extra) { extra.innerHTML = ""; extra.classList.add("hidden"); }
    }

    if (closeBtn) closeBtn.addEventListener("click", closeCampaignDetail);
    if (modal) {
      modal.addEventListener("click", function (e) {
        if (e.target === modal) closeCampaignDetail();
      });
    }
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && modal && !modal.classList.contains("hidden")) {
        closeCampaignDetail();
      }
    });
    if (startBtn) {
      startBtn.addEventListener("click", function () {
        // A shared story open in this modal starts a campaign
        // from it (Stage 5): the story is copied by the database,
        // so the board never holds the full story. A visitor is
        // asked for an account first.
        if (boardDetailStory) {
          var story = boardDetailStory;
          closeCampaignDetail();
          if (!currentUser) { showGate("signup"); return; }
          sharedStoryOpenStart(story);
          return;
        }
        // A board campaign open in this modal joins instead of
        // starting: the Join flow asks a visitor for an account
        // first, and a signed-in player joins through the code
        // check. The starter handler below returns early for a
        // board campaign, since it is not in the starter list.
        if (boardDetailCampaign) {
          var bid = boardDetailCampaign.id;
          closeCampaignDetail();
          requestJoinCampaign(bid);
          return;
        }
        var c = findCampaign(currentId);
        if (!c) return;
        // Starting a campaign is doing something, so a visitor is
        // asked for an account first. A signed-in user gets the
        // starter start review: party pick or a fresh party, then
        // the campaign starts with the starter recorded on it.
        if (!currentUser) {
          closeCampaignDetail();
          showGate("signup");
          return;
        }
        closeCampaignDetail();
        starterStartOpen(c);
        return;
      });
    }
  }

  // ---------- sign-in gate (replaces the passphrase gate) ----------
  //
  // No session: the sign-in screen. Session: load the user's campaign
  // memberships. No memberships yet: the join-or-create screen (the
  // couples campaign bootstrap, see joinCouplesCampaign). Memberships:
  // straight into the app on the active campaign.

  var authMode = "signin"; // or "signup"

  function showAuthError(msg) {
    var err = $("auth-error");
    if (!err) return;
    err.textContent = msg;
    err.classList.remove("hidden");
  }

  function showAuthNote(msg) {
    var note = $("auth-note");
    if (!note) return;
    note.textContent = msg;
    note.classList.remove("hidden");
  }

  function friendlyAuthError(err) {
    var m = String((err && err.message) || "");
    if (/invalid login credentials/i.test(m)) return "Wrong email or password.";
    if (/already registered/i.test(m)) return "That email already has an account. Sign in instead.";
    if (/password.*8|8.*password/i.test(m)) return "Password must be at least 8 characters.";
    if (/email.*confirm/i.test(m)) return "Check your email to confirm the account, then sign in.";
    return m || "Could not sign in. Check the connection and try again.";
  }

  function showAuthForm() {
    $("auth-form").classList.remove("hidden");
    $("gate-join").classList.add("hidden");
    var rec = $("auth-recovery");
    if (rec) rec.classList.add("hidden");
    var err = $("auth-error");
    if (err) err.classList.add("hidden");
    var note = $("auth-note");
    if (note) note.classList.add("hidden");
    var email = $("auth-email");
    if (email) email.focus();
  }

  function showJoinBox() {
    $("auth-form").classList.add("hidden");
    $("gate-join").classList.remove("hidden");
    var err = $("gate-join-error");
    if (err) err.classList.add("hidden");
    // The "Join Nathan & Angela" button only shows when the player
    // arrived with a join link for the couples campaign. A brand-new
    // player with no join link sees only "start a new campaign".
    var couples = $("gate-join-couples");
    var showCouples = joinIntentCampaignId === COUPLES_CAMPAIGN_ID;
    if (couples) {
      if (showCouples) couples.classList.remove("hidden");
      else couples.classList.add("hidden");
    }
    if (showCouples) {
      var btn = $("join-couples-btn");
      if (btn) btn.focus();
    } else {
      var nameInput = $("new-campaign-name");
      if (nameInput) nameInput.focus();
    }
  }

  function showJoinError(msg) {
    var err = $("gate-join-error");
    if (!err) return;
    err.textContent = msg;
    err.classList.remove("hidden");
  }

  // v330: why the active campaign last failed to resolve, in plain
  // words. Shown to the player when retries run out, so the failure
  // can be fixed instead of stared at.
  var lastCampaignResolveError = "";

  async function loadMyMemberships() {
    myMemberships = [];
    myCampaigns = [];
    currentCampaign = null;
    currentRole = null;
    myParties = [];
    partiesAvailable = false;
    currentParty = null;
    lastCampaignResolveError = "";
    if (!currentUser) { lastCampaignResolveError = "You are not signed in."; return false; }
    var mRes = await db.from("campaign_members").select("campaign_id, role").eq("user_id", currentUser.id);
    if (mRes.error) { lastCampaignResolveError = "Your campaign memberships could not be read (network or database error)."; return false; }
    myMemberships = mRes.data || [];
    // Parties load even when the player has no campaigns yet: a
    // player can join a party that has no campaign in it yet.
    await loadMyParties();
    if (!myMemberships.length) return true;
    var ids = myMemberships.map(function (m) { return m.campaign_id; });
    var cRes = await db.from("campaigns").select("id, name, party_id, completed_at, owner_id").in("id", ids);
    if (cRes.error) {
      // The party_id column lands with the Phase 4 migration. Before
      // it runs, read the old columns so sign-in still works.
      cRes = await db.from("campaigns").select("id, name").in("id", ids);
    }
    if (cRes.error) { lastCampaignResolveError = "Your campaigns could not be read (network or database error)."; return false; }
    myCampaigns = (cRes.data || []).map(function (c) {
      return { id: c.id, name: c.name, party_id: c.party_id || null, completed_at: c.completed_at || null, owner_id: c.owner_id || null };
    });
    var activeId = resolveActiveCampaignId();
    var found = null;
    myCampaigns.forEach(function (c) { if (c.id === activeId) found = c; });
    currentCampaign = found || myCampaigns[0] || null;
    var mem = null;
    myMemberships.forEach(function (m) { if (currentCampaign && m.campaign_id === currentCampaign.id) mem = m; });
    currentRole = mem ? mem.role : null;
    currentParty = campaignParty(currentCampaign);
    // Heal a split membership: a campaign whose table row is missing
    // (written by the old direct-insert join path) is repaired by an
    // already-member join_campaign call, which adds the party row
    // when the campaign is the party's active room and otherwise
    // returns true without changing anything. Runs once per load;
    // a split that cannot heal (for example a finished campaign)
    // is left alone and the error is ignored.
    var splitHealed = false;
    for (var si = 0; si < myCampaigns.length; si++) {
      var sc = myCampaigns[si];
      if (!sc.party_id || partyById(sc.party_id)) continue;
      try {
        var hRes = await db.rpc("join_campaign", { p_campaign_id: sc.id, p_code: null });
        if (!hRes.error) splitHealed = true;
      } catch (e) {}
    }
    if (splitHealed) {
      await loadMyParties();
      currentParty = campaignParty(currentCampaign);
    }
    return true;
  }

  // The parties the signed-in user belongs to, with their role and
  // each party's active campaign. When the parties tables are not
  // there yet (the Phase 4 migration has not run), the read fails
  // and party features stay off instead of breaking sign-in.
  async function loadMyParties() {
    myParties = [];
    partiesAvailable = false;
    if (!currentUser) return;
    var mRes = await db.from("party_members").select("party_id, role").eq("user_id", currentUser.id);
    if (mRes.error) return;
    var rows = mRes.data || [];
    if (!rows.length) { partiesAvailable = true; return; }
    var ids = rows.map(function (r) { return r.party_id; });
    // created_by is the table host (see isTableHost); fall back to
    // the old column list if it is not there yet.
    var pRes = await db.from("parties").select("id, name, active_campaign_id, join_code, created_by").in("id", ids);
    if (pRes.error) {
      pRes = await db.from("parties").select("id, name, active_campaign_id, join_code").in("id", ids);
    }
    if (pRes.error) return;
    var byId = {};
    (pRes.data || []).forEach(function (p) { byId[p.id] = p; });
    myParties = rows.map(function (r) {
      var p = byId[r.party_id] || {};
      return { id: r.party_id, name: p.name || "Party", role: r.role || "player", active_campaign_id: p.active_campaign_id || null, join_code: p.join_code || null, created_by: p.created_by || null };
    });
    partiesAvailable = true;
  }

  function partyById(id) {
    if (!id) return null;
    for (var i = 0; i < myParties.length; i++) { if (myParties[i].id === id) return myParties[i]; }
    return null;
  }

  function isPartyDm(partyId) {
    var p = partyById(partyId);
    return !!p && p.role === "dm";
  }

  function campaignParty(campaign) {
    if (!campaign || !campaign.party_id) return null;
    return partyById(campaign.party_id);
  }

  function resolveActiveCampaignId() {
    var saved = null;
    try { saved = localStorage.getItem(ACTIVE_CAMPAIGN_KEY); } catch (e) {}
    if (saved) {
      var savedCampaign = null;
      myCampaigns.forEach(function (c) { if (c.id === saved) savedCampaign = c; });
      // The player's own saved choice sticks, unless it is a
      // finished campaign: a device that saved Frozen Sick before
      // Dragon became the table's active story would otherwise
      // keep opening the finished story (and its State) forever,
      // even though the party has moved on. A finished saved
      // campaign is stale: clear it and follow the party's active
      // campaign below. A player can still open a finished campaign
      // deliberately from the campaign switcher.
      if (savedCampaign && !savedCampaign.completed_at) return saved;
      if (savedCampaign && savedCampaign.completed_at) {
        try { localStorage.removeItem(ACTIVE_CAMPAIGN_KEY); } catch (e) {}
      }
    }
    // No saved campaign (or the saved one is gone): if the player is
    // in a party, follow that party's active campaign first.
    for (var k = 0; k < myCampaigns.length; k++) {
      var pc = myCampaigns[k];
      var pp = campaignParty(pc);
      if (pp && pp.active_campaign_id) {
        var pa = null;
        myCampaigns.forEach(function (c) { if (c.id === pp.active_campaign_id) pa = c; });
        if (pa && !pa.completed_at) return pa.id;
      }
    }
    // No party active campaign: prefer a campaign that is not
    // finished. Only when every campaign the player is in is
    // finished (or there is just one) do we return the first
    // membership at all, which is a deliberate view of that story,
    // never a silent fallback to Frozen Sick while an active story
    // exists.
    for (var j = 0; j < myMemberships.length; j++) {
      var mc = null;
      myCampaigns.forEach(function (c) { if (c.id === myMemberships[j].campaign_id) mc = c; });
      if (mc && !mc.completed_at) return mc.id;
    }
    return myMemberships.length ? myMemberships[0].campaign_id : null;
  }

  // v330: retry resolving the active campaign, with a LIMIT, not
  // unlimited retries, and a visible retry state. Never shows a
  // blank no-state and never falls back to the finished couples
  // campaign. Returns true when a campaign resolved. Stops early
  // when retrying cannot help (not signed in, or not a member of
  // any campaign yet) instead of burning attempts on it. The caller
  // shows campaignResolveReason() when this returns false.
  var CAMPAIGN_RESOLVE_MAX_ATTEMPTS = 3;
  function campaignResolveReason() {
    if (lastCampaignResolveError) return lastCampaignResolveError;
    if (!currentUser) return "You are not signed in.";
    if (!myMemberships.length) return "You are not a member of any campaign yet.";
    return "Your active campaign could not be found.";
  }
  async function ensureActiveCampaign(statusEl) {
    var attempts = 0;
    while (!campaignId() && attempts < CAMPAIGN_RESOLVE_MAX_ATTEMPTS) {
      attempts++;
      if (statusEl) statusEl.innerHTML = '<p class="empty">Finding your active story… (attempt ' + attempts + ' of ' + CAMPAIGN_RESOLVE_MAX_ATTEMPTS + ')</p>';
      await loadMyMemberships();
      if (campaignId()) return true;
      // Retrying cannot fix these: stop and show the reason.
      if (!currentUser || !myMemberships.length) break;
      if (attempts < CAMPAIGN_RESOLVE_MAX_ATTEMPTS) await new Promise(function (r) { setTimeout(r, 1000); });
    }
    return !!campaignId();
  }
  function showCampaignResolveFailed(wrap, retryFn, retryBtnId) {
    wrap.innerHTML = '<p class="empty">Could not find your active story: ' + escapeHtml(campaignResolveReason()) + ' Tap Try again, reload the page, or sign out and sign back in. If it keeps failing, ask the DM to check you are still a member of the table.</p><p><button class="btn" id="' + retryBtnId + '">Try again</button></p>';
    var btn = $(retryBtnId);
    if (btn) btn.addEventListener("click", retryFn);
  }

  function setActiveCampaign(id) {
    try { localStorage.setItem(ACTIVE_CAMPAIGN_KEY, id); } catch (e) {}
  }

  // Switch campaigns without reloading the page, so the music never
  // stops and the background morphs instead of popping in. A reload
  // kills the audio element, and the browser blocks autoplay on the
  // fresh load, so the music sat paused until Play was tapped again.
  // The switch re-resolves the memberships (which sets
  // currentCampaign/currentRole/currentParty), clears the
  // per-campaign caches, re-subscribes Realtime to the new campaign
  // (its filters are baked in at subscribe time), re-runs the
  // startup loaders, refreshes the tab the user is on, and offers
  // the character prompt for the new campaign. If the memberships
  // cannot be re-read, or the new campaign is not the one resolved,
  // fall back to the old reload, which is the known-good recovery.
  async function switchCampaignInPlace(id) {
    var ok = await loadMyMemberships();
    if (!ok || !currentCampaign || currentCampaign.id !== id) { location.reload(); return; }
    // Per-campaign caches: the next tab open or music read rebuilds
    // them for the new campaign. The vote label especially must not
    // carry over, or a vote would be cast under the old campaign's
    // character name.
    charPlayers = [];
    charByPlayer = {};
    // DM events poll (v226): a new campaign has its own events, so
    // forget the old seen list and start the clock again.
    dmEventSeenIds = {};
    dmEventLastSeen = null;
    // Character-change poll (v230): same reset as the dm_events poll.
    charChangeSeenIds = {};
    charChangeLastSeen = null;
    // Battle-state poll (v231): a new campaign has its own turn, so
    // forget the old key and let the next poll record the new one
    // silently instead of flashing for it.
    battleStatePollKey = null;
    musicSkipVoter = null;
    musicSkipVotes = [];
    musicSkipTrack = null;
    // A hand-picked music mood belongs to the campaign it was picked
    // in, so the selector goes back to Auto on a switch.
    musicMoodManual = null;
    try { localStorage.removeItem("hub-music-manual-mood"); } catch (e) {}
    // Realtime filters are baked in at subscribe time, so the old
    // channel would keep listening to the old campaign and miss the
    // new one entirely.
    if (liveChannel) {
      try { await db.removeChannel(liveChannel); } catch (e) {}
      liveChannel = null;
    }
    subscribeLive();
    // The mode follows the host's chosen role for this campaign
    // (v257): a stored Player/DM choice wins, otherwise the default
    // (a player with a character here, else the owner or party DM
    // with no character here, else a spectator). Characters for the
    // new campaign are not loaded yet, so the mode is derived from
    // a fresh read here instead of a stale one from the old campaign.
    await refreshHubMode();
    // Same eager loaders as startup, in the same order: combatants
    // first, because battleActive feeds the background the music
    // loader applies. Music keeps playing across the switch: the
    // audio element survives, so the new campaign's track starts
    // without needing a fresh autoplay gesture. The music loader gets
    // force-follow, so the switch resyncs to wherever the music is
    // playing in the new campaign instead of keeping the old song.
    loadMessages();
    loadAiChat();
    loadCombatants();
    loadMusicState(true);
    refreshPushDevices();
    var currentTab = "home";
    try { currentTab = sessionStorage.getItem("hub-current-tab") || "home"; } catch (e) {}
    if (!document.getElementById("tab-" + currentTab)) currentTab = "home";
    switchTab(currentTab, false);
    promptFirstCharacter();
  }

  async function switchCampaign(id) {
    if (!id || id === campaignId()) return;
    var target = null;
    myCampaigns.forEach(function (c) { if (c.id === id) target = c; });
    if (target && target.party_id && isPartyDm(target.party_id)) {
      // The DM switching the party's active campaign goes through
      // the party flow, which asks what happens to the old campaign
      // first. This changes the active campaign for the whole party,
      // and what the campaign cards show.
      await switchPartyCampaign(target.party_id, id);
      return;
    }
    // Anyone else switching, to any campaign they are in, only
    // changes their own view. Players can open whatever campaign
    // they want, including a saved or ended one in a party; the DM
    // only updates what shows up on the card.
    setActiveCampaign(id);
    await switchCampaignInPlace(id);
  }

  // ---------- party flows (Phase 4) ----------
  //
  // The DM's end-or-save choice, the party campaign switch, starting
  // a campaign for a party, creating and joining parties, and the
  // character choice a player makes when a new campaign starts for
  // their party. The server enforces the same rules as the app, so a
  // skipped choice or a non-DM switch cannot slip through.

  // Ask what happens to the old campaign when the DM switches the
  // party's active campaign. Resolves 'end' or 'save', or null when
  // the DM cancels. The DM has to pick one before the new campaign
  // starts: the choice is required, not optional.
  function askPartySwitchChoice(oldName) {
    return new Promise(function (resolve) {
      var box = $("party-switch-modal");
      var nameEl = $("party-switch-old-name");
      var endBtn = $("party-switch-end");
      var saveBtn = $("party-switch-save");
      var cancelBtn = $("party-switch-cancel");
      if (!box || !endBtn || !saveBtn || !cancelBtn) { resolve(null); return; }
      if (nameEl) nameEl.textContent = oldName || "the current campaign";
      box.classList.remove("hidden");
      function done(value) {
        box.classList.add("hidden");
        endBtn.removeEventListener("click", onEnd);
        saveBtn.removeEventListener("click", onSave);
        cancelBtn.removeEventListener("click", onCancel);
        resolve(value);
      }
      function onEnd() { done("end"); }
      function onSave() { done("save"); }
      function onCancel() { done(null); }
      endBtn.addEventListener("click", onEnd);
      saveBtn.addEventListener("click", onSave);
      cancelBtn.addEventListener("click", onCancel);
    });
  }

  // Switch the party's active campaign (DM only). When the current
  // active campaign is still going, the DM picks end or save first;
  // the new campaign does not start until they do.
  async function switchPartyCampaign(partyId, newCampaignId) {
    if (!partiesAvailable) { appAlert(PARTY_UNAVAILABLE); return; }
    var party = partyById(partyId);
    if (!party) return;
    var oldId = party.active_campaign_id;
    if (oldId && oldId !== newCampaignId) {
      var oldCampaign = null;
      myCampaigns.forEach(function (c) { if (c.id === oldId) oldCampaign = c; });
      if (oldCampaign && !oldCampaign.completed_at) {
        var choice = await askPartySwitchChoice(oldCampaign.name);
        if (!choice) return;
        var res = await db.rpc("set_party_active_campaign", { p_party_id: partyId, p_campaign_id: newCampaignId, p_old_action: choice, p_expected_active_id: oldId });
        if (res.error) {
          appAlert("Could not switch the campaign: " + (res.error.message || "try again."));
          return;
        }
        setActiveCampaign(newCampaignId);
        await switchCampaignInPlace(newCampaignId);
        return;
      }
    }
    var res2 = await db.rpc("set_party_active_campaign", { p_party_id: partyId, p_campaign_id: newCampaignId, p_old_action: null });
    if (res2.error) {
      appAlert("Could not switch the campaign: " + (res2.error.message || "try again."));
      return;
    }
    setActiveCampaign(newCampaignId);
    await switchCampaignInPlace(newCampaignId);
  }

  // Start a new campaign for a party (DM only). The party's players
  // are already in: the server adds every party member, so nobody
  // rejoins and nobody needs an invite code. When the party has a
  // current campaign still going, the DM picks end or save for it
  // first, the same as switching.
  async function createPartyCampaign(partyId, name, role) {
    if (!partiesAvailable) { appAlert(PARTY_UNAVAILABLE); return; }
    var party = partyById(partyId);
    if (!party || !isPartyDm(partyId)) return;
    var oldAction = null;
    var oldId = party.active_campaign_id;
    if (oldId) {
      var oldCampaign = null;
      myCampaigns.forEach(function (c) { if (c.id === oldId) oldCampaign = c; });
      if (oldCampaign && !oldCampaign.completed_at) {
        oldAction = await askPartySwitchChoice(oldCampaign.name);
        if (!oldAction) return;
      }
    }
    var res;
    try {
      res = await db.rpc("create_party_campaign", { p_party_id: partyId, p_name: name, p_old_action: oldAction, p_expected_active_id: oldId });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not start the campaign. " + PARTY_UNAVAILABLE);
      else appAlert("Could not start the campaign: " + msg);
      return;
    }
    setActiveCampaign(res.data);
    // A campaign was just started with this party: check for the
    // "first campaign created" and "first campaign DM'd" achievements.
    await noteAchievements();
    // The host's role in this campaign (v257), picked when starting
    // it. Saved before the switch, so the mode derives from the
    // pick, not from ownership.
    if (role) setMyRoleChoice(role, partyId);
    await switchCampaignInPlace(res.data);
  }

  // Create a party. The creator becomes its DM.
  async function createParty(name, code) {
    var res;
    try {
      res = await db.rpc("create_party", { p_name: name, p_code: code || null });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not create the party. " + PARTY_UNAVAILABLE);
      else appAlert("Could not create the party: " + msg);
      return;
    }
    await loadMyParties();
    loadPartiesSection();
  }

  // Join a party with its join code. The page reloads, so the
  // party's campaigns and active campaign load for the new member.
  async function joinParty(partyId, code) {
    var res;
    try {
      res = await db.rpc("join_party", { p_party_id: partyId, p_code: code });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) { appAlert("Could not join the party. " + PARTY_UNAVAILABLE); return; }
      appAlert("Could not join the party: " + msg);
      return;
    }
    try { localStorage.removeItem(PARTY_JOIN_INTENT_KEY); } catch (e) {}
    try { sessionStorage.setItem("quest-prompt-character", partyId); } catch (e) {}
    await appAlert("You joined " + (res.data || "the party") + ".");
    location.reload();
  }

  // Leave a party. The player is removed from the party and from
  // all its campaigns, and their characters in those campaigns go
  // back to their vault. The DM cannot leave while others remain;
  // transfer the DM role first. The page reloads so memberships and
  // the active campaign recompute.
  // Leave the party (the group). This leaves the group and the room
  // it is in now; characters in that room go back to the vault.
  // Leaving one room is a different action: leaveCampaignFlow.
  async function leavePartyFlow(partyId) {
    var party = partyById(partyId);
    if (!party) return;
    if (!(await appConfirm("Leave " + party.name + "? Your characters in its current campaign go back to your vault."))) return;
    var res;
    try { res = await db.rpc("leave_party", { p_party_id: partyId }); } catch (e) { res = { error: e }; }
    if (res.error) {
      // Pending member/character: seat character back to vault, retry.
      try {
        var mine = await db.from("characters").select("id").eq("party_id", partyId).eq("user_id", currentUser.id);
        for (var i = 0; i < ((mine.data || []).length); i++) await db.rpc("leave_table_character", { p_character_id: mine.data[i].id });
        res = await db.rpc("leave_party", { p_party_id: partyId });
      } catch (e) {}
    }
    if (res.error) { appAlert("Could not leave the table: " + (res.error.message || "try again.")); return; }
    location.reload();
  }

  // Leave one campaign (one room). Characters in it go back to
  // the vault. Under the rooms rule (2026-12-04) this works on any
  // campaign, party or not, and touches only that campaign. When
  // the owner leaves, the campaign drops to another player if
  // there is one; when the owner is the only member, leaving
  // deletes the campaign (Nathan, 2026-12-03: a character is never
  // stuck in a campaign), so the confirm warns about the delete or
  // the handover in those cases.
  async function leaveCampaignFlow(campaignId) {
    var c = null;
    myCampaigns.forEach(function (x) { if (x.id === campaignId) c = x; });
    if (!c) return;
    var soleOwner = false;
    var ownerWithOthers = false;
    if (c.owner_id && currentUser && c.owner_id === currentUser.id) {
      var mc = await db.from("campaign_members").select("user_id", { count: "exact", head: true }).eq("campaign_id", campaignId);
      if (!mc.error && typeof mc.count === "number") {
        if (mc.count <= 1) soleOwner = true;
        else ownerWithOthers = true;
      }
    }
    var confirmText = soleOwner
      ? "Leave " + c.name + "? You are the only member, so the campaign will be deleted and your characters in it go back to your vault."
      : ownerWithOthers
        ? "Leave " + c.name + "? Another player will become the owner and the campaign stays. Your characters in it go back to your vault."
        : "Leave " + c.name + "? Your characters in it go back to your vault.";
    if (!(await appConfirm(confirmText))) return;
    var res;
    try { res = await db.rpc("leave_campaign", { p_campaign_id: campaignId }); } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not leave the campaign. " + PARTY_UNAVAILABLE);
      else appAlert("Could not leave the campaign: " + msg);
      return;
    }
    location.reload();
  }

  // Vote to kick a player (players only; the DM kicks directly).
  // Toggles the caller's vote: the button shows the new state and
  // the count after the section reloads. The vote tells the DM
  // there is an issue; it does not kick by itself.
  async function voteToKickFlow(partyId, targetUserId) {
    var res;
    try { res = await db.rpc("vote_to_kick", { p_party_id: partyId, p_target_user_id: targetUserId }); } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not vote. " + PARTY_UNAVAILABLE);
      else appAlert("Could not vote: " + msg);
      return;
    }
    await loadPartiesSection();
  }

  // Kick a player from a party (DM only). Their characters in the
  // party's current campaign go back to their vault.
  async function kickPartyMemberFlow(partyId, targetUserId) {
    var party = partyById(partyId);
    if (!party) return;
    var label = profileName(targetUserId);
    if (!(await appConfirm("Kick " + label + " from " + party.name + "? Their characters in its current campaign go back to their vault."))) return;
    var res;
    try { res = await db.rpc("remove_party_member", { p_party_id: partyId, p_user_id: targetUserId }); } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not kick that player. " + PARTY_UNAVAILABLE);
      else appAlert("Could not kick that player: " + msg);
      return;
    }
    await loadPartiesSection();
  }

  // Hand the DM role to another party member (current DM only).
  // Above two members the new DM must be a paying subscriber; the
  // server enforces that through can_be_dm. The page reloads
  // because the DM role changes what this user can see and do.
  async function transferPartyDmFlow(partyId, newDmId) {
    var party = partyById(partyId);
    if (!party || !newDmId) return;
    if (!(await appConfirm("Hand the DM role for " + party.name + " to this player? You become a player in the party."))) return;
    var res;
    try { res = await db.rpc("transfer_party_dm", { p_party_id: partyId, p_new_dm_id: newDmId }); } catch (e) { res = { error: e }; }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) appAlert("Could not transfer the DM role. " + PARTY_UNAVAILABLE);
      else appAlert("Could not transfer the DM role: " + msg);
      return;
    }
    location.reload();
  }

  // A party invite link (?join-party=<id>) or a bare party id, from
  // the join form. Returns the party id, or null when it is neither.
  function parsePartyInvite(value) {
    if (!value) return null;
    var m = value.match(/join-party=([0-9a-f-]{36})/i);
    if (m) return m[1];
    if (/^[0-9a-f-]{36}$/i.test(value)) return value;
    return null;
  }

  // The ?join-party= link a player was sent. Read it once on load
  // and store it as the join intent, so the Campaigns tab join form
  // is prefilled with it. The param is stripped from the address bar
  // once stored, so a reload does not re-trigger it. Call this before
  // readJoinParam: that one strips the whole query string.
  function readJoinPartyParam() {
    var id = null;
    try {
      var params = new URLSearchParams(window.location.search);
      id = params.get("join-party");
    } catch (e) { id = null; }
    if (!id || !/^[0-9a-f-]{36}$/i.test(id)) return null;
    try { localStorage.setItem(PARTY_JOIN_INTENT_KEY, id); } catch (e) {}
    try {
      var url = window.location.pathname + window.location.hash;
      window.history.replaceState(null, "", url);
    } catch (e) {}
    return id;
  }

  // One shared modal for the "you have no character in this
  // campaign yet" choice. buttons is [{ label, value }]; resolves the
  // value of the button picked, or null for "Not yet". The buttons
  // are rebuilt each time, so no listener bookkeeping is needed.
  // opts.dropdown, when given, replaces a long run of per-character
  // buttons with one select: { placeholder, confirmLabel, options:
  // [{ label, value }] }. The confirm button stays disabled until
  // a character is picked, so the popup stays small even with ten
  // or more vault characters; the remaining buttons (for example
  // "Make a new character") still show underneath.
  function askCharacterChoice(text, buttons, opts) {
    return new Promise(function (resolve) {
      var box = $("party-char-choice-modal");
      var textEl = $("party-char-choice-text");
      var actions = $("party-char-choice-actions");
      if (!box || !textEl || !actions) { resolve(null); return; }
      textEl.textContent = text;
      actions.innerHTML = "";
      function done(value) {
        box.classList.add("hidden");
        actions.innerHTML = "";
        resolve(value);
      }
      if (opts && opts.dropdown && opts.dropdown.options && opts.dropdown.options.length) {
        var dd = opts.dropdown;
        var wrap = document.createElement("div");
        wrap.className = "party-char-choice-select";
        var sel = document.createElement("select");
        sel.setAttribute("aria-label", "Choose a character to bring in");
        var ph = document.createElement("option");
        ph.value = "";
        ph.textContent = dd.placeholder || "Choose a character...";
        ph.disabled = true;
        ph.selected = true;
        sel.appendChild(ph);
        dd.options.forEach(function (o) {
          var opt = document.createElement("option");
          opt.value = String(o.value);
          opt.textContent = o.label;
          sel.appendChild(opt);
        });
        wrap.appendChild(sel);
        var confirmBtn = document.createElement("button");
        confirmBtn.type = "button";
        confirmBtn.textContent = dd.confirmLabel || "Bring in";
        confirmBtn.disabled = true;
        confirmBtn.addEventListener("click", function () {
          var idx = sel.selectedIndex;
          if (idx <= 0) return;
          done(dd.options[idx - 1].value);
        });
        sel.addEventListener("change", function () {
          confirmBtn.disabled = sel.selectedIndex <= 0;
        });
        wrap.appendChild(confirmBtn);
        actions.appendChild(wrap);
      }
      buttons.forEach(function (b) {
        var btn = document.createElement("button");
        btn.type = "button";
        btn.textContent = b.label;
        btn.addEventListener("click", function () { done(b.value); });
        actions.appendChild(btn);
      });
      var later = document.createElement("button");
      later.type = "button";
      later.textContent = "Not yet";
      later.addEventListener("click", function () { done(null); });
      actions.appendChild(later);
      box.classList.remove("hidden");
    });
  }

  // The player key for a first character, from the account email.
  function firstCharacterKey() {
    if (!currentUser || !currentUser.email) return "";
    return String(currentUser.email).split("@")[0].toLowerCase()
      .replace(/[^a-z0-9_-]/g, "-").replace(/^-+|-+$/g, "");
  }

  // The Parties section in the Campaign Settings tab: the parties
  // the player is in, with the active campaign, the members, and the
  // DM's controls (invite link, start a new campaign). Plus the forms
  // to create a party and to join one. Before the Phase 4 migration
  // runs, the section shows a plain note and nothing else.
  async function loadPartiesSection() {
    var section = $("parties-section");
    if (!section) return;
    var unavail = $("parties-unavailable");
    var list = $("parties-list");
    var createBox = $("party-create-box");
    var joinBox = $("party-join-box");
    if (!partiesAvailable) {
      if (unavail) { unavail.textContent = PARTY_UNAVAILABLE; unavail.classList.remove("hidden"); }
      if (list) list.innerHTML = "";
      if (createBox) createBox.classList.add("hidden");
      if (joinBox) joinBox.classList.add("hidden");
      return;
    }
    if (unavail) unavail.classList.add("hidden");
    if (createBox) createBox.classList.remove("hidden");
    if (joinBox) joinBox.classList.remove("hidden");
    var intent = null;
    try { intent = localStorage.getItem(PARTY_JOIN_INTENT_KEY); } catch (e) {}
    var joinId = $("party-join-id");
    var joinNote = $("party-join-note");
    if (joinId && intent && !joinId.value) joinId.value = intent;
    if (joinNote && intent) joinNote.textContent = "You were invited to a party. Enter its join code.";
    if (!list) return;
    if (!myParties.length) {
      list.innerHTML = '<p class="empty">You are not in a party yet. Create one, or join one with its invite link and join code.</p>';
      return;
    }
    // Members of each party, for the DM to see. Emails are not
    // visible to the app, so members show by their profile display
    // name (gamer tag), or "Player" when they have not set one, with
    // "you" for the signed-in user, the same as campaign members.
    // Kick votes ride along: each member row shows the vote button
    // (players) or the vote count and Kick button (DM). If the
    // votes table is not there yet, the read fails and the rows
    // simply show no votes.
    var memberRows = [];
    var mRes = await db.from("party_members").select("party_id, user_id, role").in("party_id", myParties.map(function (p) { return p.id; }));
    if (!mRes.error && mRes.data) memberRows = mRes.data;
    await loadProfileNames(memberRows.map(function (m) { return m.user_id; }));
    var voteRows = [];
    var vRes = await db.from("party_kick_votes").select("party_id, target_user_id, voter_user_id").in("party_id", myParties.map(function (p) { return p.id; }));
    if (!vRes.error && vRes.data) voteRows = vRes.data;
    list.innerHTML = myParties.map(function (p) {
      var active = null;
      myCampaigns.forEach(function (c) { if (c.id === p.active_campaign_id) active = c; });
      var dm = p.role === "dm";
      var members = memberRows.filter(function (m) { return m.party_id === p.id; });
      var memberHtml = members.length
        ? '<div class="party-members">' + members.map(function (m) {
            var you = currentUser && m.user_id === currentUser.id;
            var labelHtml = (you ? "You" : escapeHtml(profileName(m.user_id))) + (m.role === "dm" ? " (DM)" : "");
            var actions = "";
            var votesAgainst = voteRows.filter(function (v) { return v.party_id === p.id && v.target_user_id === m.user_id; });
            if (!you && m.role !== "dm" && !dm) {
              // A player votes on another player. The vote tells the
              // DM there is an issue; it does not kick by itself.
              var myVote = currentUser && votesAgainst.some(function (v) { return v.voter_user_id === currentUser.id; });
              var voteLabel = (myVote ? "Voted to kick" : "Vote to kick") + (votesAgainst.length ? " (" + votesAgainst.length + ")" : "");
              actions = '<button type="button" data-party-vote-kick="' + p.id + '" data-vote-target="' + m.user_id + '">' + escapeHtml(voteLabel) + '</button>';
            } else if (!you && m.role !== "dm" && dm && votesAgainst.length) {
              // The DM sees how many players voted, and decides.
              actions = '<span class="meta">' + votesAgainst.length + (votesAgainst.length === 1 ? " player voted" : " players voted") + ' to kick</span>' +
                '<button type="button" class="small-danger" data-party-kick="' + p.id + '" data-kick-target="' + m.user_id + '">Kick</button>';
            }
            return '<div class="party-member"><span>' + labelHtml + '</span>' + (actions ? '<span class="party-member-actions">' + actions + '</span>' : '') + '</div>';
          }).join("") + '</div>'
        : "";
      var partyCampaigns = myCampaigns.filter(function (c) { return c.party_id === p.id; });
      var campHtml = partyCampaigns.length
        ? '<p class="meta">Campaigns: ' + partyCampaigns.map(function (c) {
            var state = "";
            if (active && c.id === active.id) state = "active";
            else if (c.completed_at && dm) state = "ended";
            return escapeHtml(c.name) + (state ? " (" + state + ")" : "");
          }).join(", ") + '</p>'
        : '<p class="meta">No campaigns yet.</p>';
      // Transfer DM is a privilege, and it only renders for the
      // current DM. Anyone else sees no button, no select, and no
      // mention of it on the card at all.
      var transferHtml = "";
      if (dm) {
        var others = members.filter(function (m) { return !(currentUser && m.user_id === currentUser.id); });
        if (others.length) {
          transferHtml = '<div class="party-transfer"><label>Transfer DM</label><select data-party-transfer-select="' + p.id + '">' +
            others.map(function (m) {
              return '<option value="' + m.user_id + '">' + escapeHtml(profileName(m.user_id)) + '</option>';
            }).join("") + '</select><button type="button" data-party-transfer="' + p.id + '">Transfer</button></div>';
        }
      }
      return '<div class="card"><p class="title">' + escapeHtml(p.name) + '</p>' +
        '<p class="meta">Your role: ' + (dm ? "DM" : "Player") + (active ? ' · Active campaign: ' + escapeHtml(active.name) : ' · No active campaign yet') + '</p>' +
        memberHtml + campHtml +
        (dm && p.join_code ? '<p class="meta">Join code: ' + escapeHtml(p.join_code) + '</p>' : '') +
        (dm ? '<div class="actions"><button type="button" data-party-invite="' + p.id + '">Copy invite link</button></div>' : '') +
        (dm ? '<div><label>Start a new campaign for this party</label><input type="text" data-party-new-name="' + p.id + '" placeholder="Campaign name" autocomplete="off"><label>Your role <select data-party-new-role="' + p.id + '"><option value="player" selected>Player: the AI runs the game</option><option value="dm">Dungeon Master: you run the game</option></select></label><div class="actions"><button type="button" data-party-new-campaign="' + p.id + '">Start new campaign</button></div></div>' : '') +
        transferHtml +
        '<div class="actions"><button type="button" class="small-danger" data-party-leave="' + p.id + '">Leave party</button></div>' +
        '</div>';
    }).join("");
    list.querySelectorAll("[data-party-invite]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var link = INVITE_BASE_URL + "?join-party=" + encodeURIComponent(btn.dataset.partyInvite);
        var ok = false;
        try { ok = await copyText(link); } catch (e) { ok = false; }
        var label = btn.textContent;
        btn.textContent = ok ? "Link copied" : "Could not copy the link";
        setTimeout(function () { btn.textContent = label; }, 2000);
      });
    });
    list.querySelectorAll("[data-party-new-campaign]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var pid = btn.dataset.partyNewCampaign;
        var input = list.querySelector('[data-party-new-name="' + pid + '"]');
        var name = input ? (input.value || "").trim() : "";
        if (!name) { appAlert("Give the campaign a name."); return; }
        var roleSel = list.querySelector('[data-party-new-role="' + pid + '"]');
        var role = roleSel && roleSel.value === "dm" ? "dm" : "player";
        await createPartyCampaign(pid, name, role);
      });
    });
    list.querySelectorAll("[data-party-leave]").forEach(function (btn) {
      btn.addEventListener("click", function () { leavePartyFlow(btn.dataset.partyLeave); });
    });
    list.querySelectorAll("[data-party-vote-kick]").forEach(function (btn) {
      btn.addEventListener("click", function () { voteToKickFlow(btn.dataset.partyVoteKick, btn.dataset.voteTarget); });
    });
    list.querySelectorAll("[data-party-kick]").forEach(function (btn) {
      btn.addEventListener("click", function () { kickPartyMemberFlow(btn.dataset.partyKick, btn.dataset.kickTarget); });
    });
    list.querySelectorAll("[data-party-transfer]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var pid = btn.dataset.partyTransfer;
        var sel = list.querySelector('[data-party-transfer-select="' + pid + '"]');
        var newDm = sel ? sel.value : "";
        if (newDm) transferPartyDmFlow(pid, newDm);
      });
    });
  }

  async function signOut() {
    try { await db.auth.signOut(); } catch (e) {}
    try { localStorage.removeItem(ACTIVE_CAMPAIGN_KEY); } catch (e) {}
    location.reload();
  }

  // The gamer tag chosen at sign-up travels with the auth account
  // (user_metadata), so it survives the email confirmation step and
  // works on any device. On sign-in it fills the profile's display
  // name, but only when the profile has none yet: a name the player
  // later sets on their Profile tab is never overwritten. It also
  // makes sure the profiles row itself exists, even when there is no
  // tag to fill in (an account made outside the sign-up form): the
  // row is what the board and member lists read for a display name.
  async function saveSignupGamerTag() {
    if (!currentUser) return;
    var tag = currentUser.user_metadata && currentUser.user_metadata.display_name;
    tag = (tag || "").trim();
    try {
      var res = await db.from("profiles").select("display_name").eq("user_id", currentUser.id);
      var row = !res.error && res.data && res.data[0];
      if (row && row.display_name) return;
      // No profile row, or a row with no display name yet. Make sure
      // the row exists, and set the display name from the sign-up
      // gamer tag when there is one.
      var patch = { user_id: currentUser.id, updated_at: new Date().toISOString() };
      if (tag) patch.display_name = tag;
      var up = await db.from("profiles").upsert(patch, { onConflict: "user_id" });
      // Item 68: the unique index is the backstop for the pre-check
      // race (two sign-ups picking the same tag at once). A 23505
      // here means someone else took the tag first; tell the player
      // to pick another one instead of failing silently.
      if (up.error && up.error.code === "23505") {
        appAlert("That gamer tag is already taken. Pick another one.");
      }
    } catch (e) { /* the profile save can wait for the Profile tab */ }
  }

  // Before a story or campaign is created, make sure the player has
  // a profile to save it under. A display name is what the board and
  // member lists show, so a missing one means their work goes out
  // with no name on it. Returns true when they have one; otherwise
  // offers the Profile tab and returns false, so the caller does not
  // create anything yet.
  // v241 (fix-batch #69): the profile prompt is a styled in-app modal
  // now, not a native browser confirm, so it looks like part of the
  // Table. It resolves true when the user picks "Set up profile" and
  // false on "Not now" or Escape. The gate behavior is unchanged:
  // a no (or no display name) returns false, so nothing is created.
  function askProfileSetup(what) {
    return new Promise(function (resolve) {
      var modal = $("profile-prompt-modal");
      var text = $("profile-prompt-text");
      var goBtn = $("profile-prompt-go");
      var cancelBtn = $("profile-prompt-cancel");
      if (!modal || !goBtn || !cancelBtn) { resolve(false); return; }
      if (text) text.textContent = "You can create a " + what + ", but to save it you need a profile to save it under. Set up your profile first?";
      var done = false;
      function finish(value) {
        if (done) return;
        done = true;
        modal.classList.add("hidden");
        goBtn.removeEventListener("click", onGo);
        cancelBtn.removeEventListener("click", onCancel);
        document.removeEventListener("keydown", onKey);
        resolve(value);
      }
      function onGo() { finish(true); }
      function onCancel() { finish(false); }
      function onKey(e) { if (e.key === "Escape") finish(false); }
      goBtn.addEventListener("click", onGo);
      cancelBtn.addEventListener("click", onCancel);
      document.addEventListener("keydown", onKey);
      modal.classList.remove("hidden");
    });
  }

  // v242 (fix-batch #70): styled dialogs that replace the native
  // alert()/confirm()/prompt() everywhere. One modal
  // (#app-dialog-modal) serves all three, so every pop-up looks like
  // part of the Table, the same .modal/.modal-box pattern as the
  // profile prompt. appAlert is fire-and-forget: it shows the
  // message and returns at once, and a queue keeps a second message
  // from clobbering the first (a native alert blocks, this one does
  // not, so two in a row would otherwise fight over one modal).
  // appConfirm and appPrompt return Promises, so callers await them.
  // The two call sites whose message is followed by a page reload
  // (joinParty, offerCharacterMove) await appAlert, so the user sees
  // the message before the reload.
  var appDialogQueue = [];
  var appDialogOpen = false;

  function showAppDialog(opts) {
    return new Promise(function (resolve) {
      var modal = $("app-dialog-modal");
      var title = $("app-dialog-title");
      var text = $("app-dialog-text");
      var image = $("app-dialog-image");
      var input = $("app-dialog-input");
      var okBtn = $("app-dialog-ok");
      var cancelBtn = $("app-dialog-cancel");
      if (!modal || !title || !text || !input || !okBtn || !cancelBtn) { resolve(opts.cancelValue); return; }
      if (appDialogOpen) {
        appDialogQueue.push({ opts: opts, resolve: resolve });
        return;
      }
      appDialogOpen = true;
      if (title) title.textContent = opts.title || "The Quest Table";
      if (text) text.textContent = opts.text || "";
      if (image) {
        if (opts.image) {
          image.src = opts.image;
          image.alt = opts.imageAlt || "";
          image.classList.remove("hidden");
        } else {
          image.removeAttribute("src");
          image.alt = "";
          image.classList.add("hidden");
        }
      }
      if (input) {
        if (opts.showInput) {
          input.classList.remove("hidden");
          input.value = (opts.inputValue == null ? "" : String(opts.inputValue));
        } else {
          input.classList.add("hidden");
          input.value = "";
        }
      }
      if (okBtn) okBtn.textContent = opts.okLabel || "OK";
      if (cancelBtn) {
        if (opts.showCancel) cancelBtn.classList.remove("hidden");
        else cancelBtn.classList.add("hidden");
        cancelBtn.textContent = opts.cancelLabel || "Cancel";
      }
      var done = false;
      function finish(value) {
        if (done) return;
        done = true;
        modal.classList.add("hidden");
        okBtn.removeEventListener("click", onOk);
        cancelBtn.removeEventListener("click", onCancel);
        document.removeEventListener("keydown", onKey);
        if (input) input.removeEventListener("keydown", onInputKey);
        appDialogOpen = false;
        resolve(value);
        var next = appDialogQueue.shift();
        if (next) showAppDialog(next.opts).then(next.resolve);
      }
      function onOk() { finish(opts.showInput ? (input ? input.value : "") : opts.okValue); }
      function onCancel() { finish(opts.cancelValue); }
      function onKey(e) { if (e.key === "Escape") finish(opts.cancelValue); }
      function onInputKey(e) { if (e.key === "Enter") { e.preventDefault(); onOk(); } }
      okBtn.addEventListener("click", onOk);
      cancelBtn.addEventListener("click", onCancel);
      document.addEventListener("keydown", onKey);
      if (input && opts.showInput) input.addEventListener("keydown", onInputKey);
      modal.classList.remove("hidden");
      if (input && opts.showInput) { input.focus(); input.select(); }
      else if (okBtn) okBtn.focus();
    });
  }

  function appAlert(message) {
    return showAppDialog({ text: message, showCancel: false, okValue: undefined, cancelValue: undefined });
  }

  function appConfirm(message, okLabel, cancelLabel) {
    return showAppDialog({ text: message, showCancel: true, okLabel: okLabel, cancelLabel: cancelLabel, okValue: true, cancelValue: false });
  }

  function appPrompt(message, defaultValue) {
    return showAppDialog({ text: message, showCancel: true, showInput: true, inputValue: defaultValue, okValue: null, cancelValue: null });
  }

  // Bridge for dice3d.js (a separate module, loaded before app.js):
  // its one alert uses the styled modal when the app has loaded,
  // and falls back to the native alert if it has not.
  window.appAlert = appAlert;

  // v241: take the user to profile creation. The Profile lives inside
  // the Home tab (#home-profile-view), not a tab of its own, so the old
  // switchTab("profile") did nothing visible. Enter the app first when
  // the gate is showing (a new user with no campaigns never ran
  // initApp, so Home is not reachable yet), then show the profile view
  // of Home, which loads the profile form.
  function goToProfileSetup() {
    var gate = $("gate");
    if (gate && !gate.classList.contains("hidden")) enterApp();
    setHomeView("profile");
    switchTab("home");
  }

  async function ensureProfileForCreate(what) {
    if (!currentUser) return false;
    var name = null;
    try {
      var res = await db.from("profiles").select("display_name").eq("user_id", currentUser.id).single();
      if (!res.error && res.data) name = (res.data.display_name || "").trim();
    } catch (e) {}
    if (name) return true;
    var go = await askProfileSetup(what);
    if (go) goToProfileSetup();
    return false;
  }

  async function afterSignIn() {
    // A stale auth fragment (a failed magic link's #error, or a used
    // recovery hash) is cleared once sign-in succeeds, so the address
    // bar stops saying "access denied" on a page that works.
    clearRecoveryHash();
    await saveSignupGamerTag();
    var ok = await loadMyMemberships();
    if (!ok) {
      showAuthError("Could not load your campaigns. Check the connection and try again.");
      return;
    }
    // The mode follows the host's chosen role for this campaign
    // (v257). Derive it now, so the first render after sign-in
    // already uses the right DM-ness.
    await refreshHubMode();
    if (myMemberships.length) {
      // In the app first, so an invite code prompt appears over the
      // app, not a blank page. A failed invite is a plain alert here:
      // the join box is only for players with no campaigns.
      enterApp();
      var invite = await tryInviteJoin();
      if (invite === "wrong-code" || invite === "no-code" || invite === "failed") {
        appAlert(inviteMessage(invite));
      }
      promptFirstCharacter();
      return;
    }
    var pending = await tryPendingJoin();
    if (pending === "joined") return;
    if (pending === "wrong-code" || pending === "no-code" || pending === "failed") {
      showJoinBox();
      showJoinError(inviteMessage(pending));
      return;
    }
    showJoinBox();
  }

  // After a player lands on the home page, if they have no character
  // in this campaign yet, prompt them about one. The rule the prompt
  // states: a character can only be in one campaign at a time, so
  // the prompt never offers to take a character out of another
  // campaign. A vault character is offered to bring in; otherwise
  // the offer is a new character for this campaign. Only when the
  // player has exactly one character, in another campaign and none
  // in the vault, is moving it offered as a secondary choice, with
  // a warning that it gives up that campaign's progress: the only
  // way to keep it is to leave the character there. DMs who play get
  // the prompt too; a DM with no characters at all is skipped, since
  // they manage NPCs and may not play. The create prompt repeats on
  // each sign-in until they have a character; the Characters tab has
  // a move button for later.
  async function promptFirstCharacter() {
    if (!currentUser) return;
    var res = await db.from("characters").select("id, player, user_id").eq("party_id", tableId());
    if (res.error || !res.data) return;
    var mine = myPlayerKey();
    var hasHere = res.data.some(function (c) {
      return (c.user_id && c.user_id === currentUser.id) ||
             (mine && c.player === mine);
    });
    if (hasHere) return;
    // No character here. What do they have elsewhere, and in the vault?
    var all = await db.from("characters").select("id, name, player, campaign_id, party_id").eq("user_id", currentUser.id);
    var rows = all.data || [];
    var vault = rows.filter(function (c) { return !c.party_id; });
    var elsewhere = rows.filter(function (c) { return c.party_id && c.party_id !== tableId(); });
    if (isActingDm() && !vault.length && !elsewhere.length) return;
    var rule = "A character can only be in one campaign at a time, so your characters in other campaigns stay where they are. ";
    if (vault.length) {
      var choice = await askCharacterChoice(
        "You have no character in this campaign yet. " + rule + "Bring in a character from your vault, or make a new one for this campaign?",
        [{ label: "Make a new character", value: { action: "new" } }],
        { dropdown: {
          placeholder: "Choose a character to bring in...",
          confirmLabel: "Bring in",
          options: vault.map(function (c) {
            return { label: c.name || "My character", value: { action: "bring", charId: c.id } };
          })
        } }
      );
      if (choice && choice.action === "bring") {
        if (await bringVaultCharacter(choice.charId, tableId())) location.reload();
        return;
      }
      if (choice && choice.action === "new") {
        var vaultKey = firstCharacterKey();
        if (vaultKey) openCharModal(vaultKey, null);
        return;
      }
      return;
    }
    if (elsewhere.length === 1 && rows.length === 1) {
      var only = elsewhere[0];
      var oldName = "your other campaign";
      var cn = await db.from("parties").select("name").eq("id", only.party_id).single();
      if (!cn.error && cn.data && cn.data.name) oldName = cn.data.name;
      var onlyName = only.name || "your character";
      var moveChoice = await askCharacterChoice(
        "You have no character in this campaign yet. " + rule + "Your only character, " + onlyName + ", is in " + oldName + ". Moving them here takes them out of " + oldName + ". They will no longer be part of that story, and their story progress there will be left behind. Their XP, gold, and items stay with them. The only way to keep them in that story is to leave them there.",
        [
          { label: "Make a new character", value: { action: "new" } },
          { label: "Move " + onlyName + " here instead", value: { action: "move" } }
        ]
      );
      if (moveChoice && moveChoice.action === "new") {
        var moveKey = firstCharacterKey();
        if (moveKey) openCharModal(moveKey, null);
        return;
      }
      if (moveChoice && moveChoice.action === "move") {
        await offerCharacterMove(only, "Are you sure you want to take " + onlyName + " out of " + oldName + "? They will no longer be part of that story, and their story progress there will be left behind. Their XP, gold, and items stay with them. The only way to keep them in that story is to leave them there.");
        return;
      }
      return;
    }
    // No vault character and not a single-character move case: prompt
    // to make a new character for this campaign.
    var key = firstCharacterKey();
    if (!key) return;
    if (await appConfirm("You don't have a character in this campaign yet. " + rule + "Make a new character for this campaign?")) {
      openCharModal(key, null);
    }
  }

  // Offer to move the player's existing character into this campaign.
  // A move abandons the old party: the character leaves that campaign
  // and the player leaves its membership. The target must be between
  // missions (no Active quests); the new DM still approves the sheet,
  // which lands as pending. The move_character() function enforces
  // all of this server-side too.
  async function offerCharacterMove(char, confirmText) {
    if (!char || !currentCampaign) return;
    var oldName = "your old campaign";
    var cn = await db.from("parties").select("name").eq("id", char.party_id).single();
    if (!cn.error && cn.data && cn.data.name) oldName = cn.data.name;
    var oldParty = char.party_id || null;
    var sameParty = !!oldParty && !!currentCampaign.party_id && oldParty === currentCampaign.party_id;
    var q = await db.from("quests").select("id").eq("campaign_id", campaignId()).eq("status", "Active").limit(1);
    if (q.error) return;
    if (q.data && q.data.length) {
      appAlert("This campaign is in the middle of a mission. You can move " + (char.name || "your character") + " here once they are between missions. Use the Characters tab to move it later.");
      return;
    }
    var label = char.name ? char.name + " (" + playerLabel(char.player) + ")" : playerLabel(char.player);
    var ask = confirmText || (sameParty
      ? "You have " + label + " in " + oldName + ". Move it here? It will no longer be part of that story, and its story progress there will be left behind. Its XP, gold, and items stay with it. You stay in the party. The DM will approve it."
      : "You have " + label + " in " + oldName + ". Move it here? It will no longer be part of that story, and its story progress there will be left behind. Its XP, gold, and items stay with it. This leaves your party in " + oldName + ". The new DM will approve it.");
    if (!(await appConfirm(ask))) return;
    var res = await db.rpc("move_character", { p_character_id: char.id, p_target_party_id: tableId() });
    if (res.error) {
      appAlert("Could not move your character: " + (res.error.message || "try again."));
      return;
    }
    setMyPlayerKey(char.player);
    await appAlert(label + " moved here. It is pending the DM's approval.");
    location.reload();
  }

  // Kick a character out of the current campaign (owner only,
  // Nathan 2026-12-03). The kicked character goes back to its
  // owner's vault, not deleted. The kicked player stays a member,
  // so they can bring in another character.
  async function kickCharacter(charId, charName) {
    if (!charId || !currentCampaign) return;
    var label = charName || "this character";
    if (!(await appConfirm("Kick " + label + " out of " + currentCampaign.name + "? They go back to their vault."))) return;
    var res = await db.rpc("kick_character", { p_character_id: charId });
    if (res.error) {
      appAlert("Could not kick out " + label + ": " + (res.error.message || "try again."));
      return;
    }
    await appAlert(label + " is out of " + currentCampaign.name + " and back in their vault.");
    location.reload();
  }

  // Leave the table (Phase B): owner-only, any time, character
  // goes back to the vault. No mission guard.
  async function leaveTableCharacter(charId, charName) {
    if (!charId) return;
    var label = charName || "this character";
    if (!(await appConfirm("Leave the table with " + label + "? They go back to your vault and leave this party's story."))) return;
    var res = await db.rpc("leave_table_character", { p_character_id: charId });
    if (res.error) { appAlert(gateErrorMessage(res.error) || ("Could not leave the table: " + (res.error.message || "try again."))); return; }
    await appAlert(label + " left the table and is back in your vault.");
    location.reload();
  }

  // Gamer tag uniqueness check (v185): "taken" when another account
  // already uses the tag, "free" when it is available, "missing" when
  // the check function is not in the database yet (the migration has
  // not run), "error" for any other failure. "missing" lets the
  // sign-up go through: the migration's unique index is the backstop
  // once it lands, and the only tag in the database today is
  // Kcrazeynate, so nothing can collide in the meantime.
  async function isGamerTagTaken(tag) {
    var res;
    try {
      res = await db.rpc("is_gamer_tag_taken", { p_display_name: tag });
    } catch (e) {
      return "error";
    }
    if (res.error) {
      if (res.error.code === "PGRST202" || (res.error.message && res.error.message.indexOf("Could not find the function") !== -1)) return "missing";
      return "error";
    }
    return res.data ? "taken" : "free";
  }

  async function tryAuth() {
    var email = ($("auth-email").value || "").trim();
    var password = $("auth-password").value || "";
    if (!email || !password) {
      showAuthError("Enter your email and password.");
      return;
    }
    // The gamer tag is required at sign-up: it is how other players
    // see you in member lists, so no account is made without one.
    var tag = ($("auth-gamertag").value || "").trim();
    if (authMode === "signup" && !tag) {
      showAuthError("Pick a gamer tag. It is how other players see you.");
      return;
    }
    var err = $("auth-error");
    if (err) err.classList.add("hidden");
    var note = $("auth-note");
    if (note) note.classList.add("hidden");
    // Preview: walk the flow without calling the auth API. Sign-up
    // shows the same confirmation the real flow shows; sign-in says
    // plainly that nothing was sent.
    if (previewMode) {
      if (authMode === "signup") {
        if (password.length < 8) {
          showAuthError("Password must be at least 8 characters.");
          return;
        }
        showAuthNote("Account created. Check your email to confirm it, then sign in.");
        setAuthMode("signin");
        return;
      }
      showAuthNote("Preview: that would sign you in. Nothing was sent or changed.");
      return;
    }
    if (authMode === "signup") {
      var taken = await isGamerTagTaken(tag);
      if (taken === "taken") {
        showAuthError("That gamer tag is already taken. Pick another one.");
        return;
      }
      if (taken === "error") {
        showAuthError("Could not check that gamer tag. Try again.");
        return;
      }
      var res = await db.auth.signUp({
        email: email,
        password: password,
        options: { emailRedirectTo: INVITE_BASE_URL, data: { display_name: tag } }
      });
      if (res.error) {
        showAuthError(friendlyAuthError(res.error));
        return;
      }
      if (res.data && res.data.session) {
        currentUser = res.data.session.user;
        afterSignIn();
      } else {
        // Email confirmation is on: the account exists but there is no
        // session until the user clicks the link in the email.
        showAuthNote("Account created. Check your email to confirm it, then sign in.");
        setAuthMode("signin");
      }
      return;
    }
    var res2 = await db.auth.signInWithPassword({ email: email, password: password });
    if (res2.error) {
      showAuthError(friendlyAuthError(res2.error));
      return;
    }
    currentUser = res2.data.user;
    afterSignIn();
  }

  function setAuthMode(mode) {
    authMode = mode;
    var btn = $("auth-signin-btn");
    if (btn) btn.textContent = mode === "signup" ? "Create account" : "Sign in";
    var toggle = $("auth-toggle-mode");
    if (toggle) toggle.textContent = mode === "signup" ? "Sign in instead" : "Create one";
    var pw = $("auth-password");
    if (pw) pw.setAttribute("autocomplete", mode === "signup" ? "new-password" : "current-password");
    var gt = $("auth-gamertag-row");
    if (gt) gt.classList.toggle("hidden", mode !== "signup");
    var forgot = $("auth-forgot-btn");
    if (forgot) forgot.classList.toggle("hidden", mode !== "signin");
    var rec = $("auth-recovery");
    if (rec) rec.classList.add("hidden");
  }

  // Show or hide a password field. The eye button swaps its icon and
  // label, so the user can check what they typed before submitting.
  function setPasswordVisible(input, btn, visible) {
    if (!input || !btn) return;
    input.type = visible ? "text" : "password";
    btn.classList.toggle("showing", visible);
    btn.setAttribute("aria-pressed", visible ? "true" : "false");
    btn.setAttribute("aria-label", visible ? "Hide password" : "Show password");
  }

  function bindPasswordEye(inputId, btnId) {
    var input = $(inputId);
    var btn = $(btnId);
    if (!input || !btn) return;
    btn.addEventListener("click", function () {
      setPasswordVisible(input, btn, input.type !== "text");
    });
  }

  // Profile display names (gamer tags) for member lists. The auth user
  // id is backend info and is never shown on screen; members are
  // shown by their profile display name, or "Player" when they have
  // not set one. The cache is filled by loadProfileNames whenever a
  // member list renders.
  var profileNameCache = {};

  async function loadProfileNames(userIds) {
    var ids = (userIds || []).filter(Boolean);
    if (!ids.length) return;
    var missing = ids.filter(function (id) { return !(id in profileNameCache); });
    if (!missing.length) return;
    try {
      var res = await db.from("profiles").select("user_id, display_name").in("user_id", missing);
      if (!res.error && res.data) {
        res.data.forEach(function (pr) { profileNameCache[pr.user_id] = pr.display_name || null; });
      }
      missing.forEach(function (id) { if (!(id in profileNameCache)) profileNameCache[id] = null; });
    } catch (e) { /* names stay "Player" when the read fails */ }
  }

  function profileName(userId) {
    return profileNameCache[userId] || "Player";
  }

  // Password recovery by reset link, the Supabase built-in flow.
  // resetPasswordForEmail sends the default reset email (a link, no
  // code); clicking it lands back here with a recovery session
  // (#access_token=...&type=recovery), and initGate shows the new
  // password form instead of entering the app. The reply never says
  // whether the email has an account: the same note shows either
  // way. In preview the link is never sent and the note says so
  // plainly, instead of pretending a link is on its way.

  function showRecovery() {
    $("auth-form").classList.add("hidden");
    $("auth-recovery").classList.remove("hidden");
    showRecoveryEmailStep();
    var email = $("recovery-email");
    if (email) {
      email.value = ($("auth-email").value || "").trim();
      email.focus();
    }
  }

  function hideRecovery() {
    $("auth-recovery").classList.add("hidden");
    $("auth-form").classList.remove("hidden");
  }

  function showRecoveryEmailStep() {
    $("recovery-step-email").classList.remove("hidden");
    $("recovery-step-code").classList.add("hidden");
    var err = $("recovery-error");
    if (err) err.classList.add("hidden");
  }

  function showRecoveryPasswordStep() {
    $("recovery-step-email").classList.add("hidden");
    $("recovery-step-password").classList.remove("hidden");
    var err = $("recovery-password-error");
    if (err) err.classList.add("hidden");
    var pw = $("recovery-password");
    if (pw) { pw.value = ""; pw.focus(); }
    var pw2 = $("recovery-password-confirm");
    if (pw2) pw2.value = "";
  }

  function showRecoveryError(msg) {
    var err = $("recovery-error");
    if (!err) return;
    err.textContent = msg;
    err.classList.remove("hidden");
  }

  function showRecoveryPasswordError(msg) {
    var err = $("recovery-password-error");
    if (!err) return;
    err.textContent = msg;
    err.classList.remove("hidden");
  }

  function showRecoveryNote(msg) {
    var note = $("recovery-note");
    if (!note) return;
    note.textContent = msg;
    note.classList.remove("hidden");
  }

  function clearRecoveryHash() {
    // The reset link's token sits in the URL hash; strip it once it
    // has been used, so a reload does not reopen the password form.
    // A failed auth link also leaves an #error fragment behind; strip
    // that too, so a later successful sign-in does not keep showing
    // "access denied" in the address bar.
    try {
      var h = window.location.hash || "";
      if (h.indexOf("type=recovery") !== -1 || h.indexOf("error=") !== -1) {
        history.replaceState(null, "", window.location.pathname + window.location.search);
      }
    } catch (e) {}
  }

  async function sendRecoveryLink() {
    var email = ($("recovery-email").value || "").trim();
    if (!email || email.indexOf("@") < 0) {
      showRecoveryError("Enter your email address.");
      return;
    }
    var note = $("recovery-note");
    if (note) note.classList.add("hidden");
    var err = $("recovery-error");
    if (err) err.classList.add("hidden");
    // Preview: walk the flow without calling the auth API, and say
    // plainly that nothing was sent.
    if (previewMode) {
      showRecoveryNote("Preview: that would send a reset link. Nothing was sent or changed.");
      return;
    }
    // No redirect is passed, so Supabase sends the link back to the
    // Site URL. The same note shows whether or not the email has an
    // account, so the reply never reveals if it is on file. A failed
    // send is shown, not swallowed: a quiet "link is on its way" over
    // a failed request is how the code flow went wrong.
    var res = null;
    try { res = await db.auth.resetPasswordForEmail(email); } catch (e) { res = { error: e }; }
    if (res && res.error) {
      showRecoveryError(friendlyAuthError(res.error));
      return;
    }
    showRecoveryNote("If that email matches an account, a reset link is on its way from Supabase. Look for the subject \"Reset Your Password\". The link expires in about an hour.");
    var resend = $("recovery-resend-wrap");
    if (resend) resend.classList.remove("hidden");
  }

  async function resetPasswordFromLink() {
    var pw = $("recovery-password").value || "";
    var pw2 = $("recovery-password-confirm").value || "";
    var err = $("recovery-password-error");
    if (err) err.classList.add("hidden");
    if (pw.length < 8) {
      showRecoveryPasswordError("Password must be at least 8 characters.");
      return;
    }
    if (pw !== pw2) {
      showRecoveryPasswordError("The new passwords do not match.");
      return;
    }
    // Preview: no password is set. Show the success state the real
    // flow would reach, and say it is a preview.
    if (previewMode) {
      clearRecoveryHash();
      hideRecovery();
      showAuthNote("Preview: that password would be set and you would be signed in. Nothing was sent or changed.");
      return;
    }
    var upd = await db.auth.updateUser({ password: pw });
    if (upd.error) {
      showRecoveryPasswordError(friendlyAuthError(upd.error));
      return;
    }
    currentUser = (upd.data && upd.data.user) || currentUser;
    clearRecoveryHash();
    hideRecovery();
    afterSignIn();
  }

  // Joining the couples campaign, the bootstrap for the first accounts.
  // Whoever signs in first and joins claims the owner seat, so Nathan
  // should be the first to join.
  async function joinCouplesCampaign() {
    var ok = await joinCampaign(COUPLES_CAMPAIGN_ID, null);
    if (!ok) showJoinError(/finished/i.test(lastJoinError) ? "That campaign is finished." : "Could not join. Check the connection and try again.");
  }

  // Joining any campaign by id, through the server RPC. The old
  // version inserted a campaign_members row directly and never
  // touched party_members, so a player could see a campaign while
  // the table did not list them as a member (Nathan / 'new test',
  // 2026-12-06: the board join wrote only the campaign row). The
  // RPC inserts both rows when the campaign is the party's active
  // room, enforces public-or-code, and refuses a finished campaign.
  // An already-member call heals a missing party row instead of
  // failing (see migrations/join-campaign-heal-party-membership.sql).
  var lastJoinError = "";
  async function joinCampaign(id, code) {
    var res;
    try {
      res = await db.rpc("join_campaign", { p_campaign_id: id, p_code: code || null });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      lastJoinError = String((res.error && res.error.message) || "");
      return false;
    }
    lastJoinError = "";
    setActiveCampaign(id);
    // Remember that this campaign was just joined, so the sign-in
    // flow can offer to move the player's character here (abandoning
    // their old party). The flag is consumed once, on the next load.
    try { localStorage.setItem("hub-just-joined-" + id, "1"); } catch (e) {}
    location.reload();
    return true;
  }

  async function createCampaign(name, visibility, password) {
    var res = await db.from("campaigns").insert({ name: name, owner_id: currentUser.id }).select("id").single();
    if (res.error || !res.data) return null;
    var ins = await db.from("campaign_members").insert({ campaign_id: res.data.id, user_id: currentUser.id, role: "owner" });
    if (ins.error) return null;
    // A campaign was just created: check for the "first campaign
    // created" and "first campaign DM'd" achievements before the
    // caller navigates or reloads.
    await noteAchievements();
    // Visibility and the campaign password have no columns yet (they
    // land with the campaign-password migration). Record them on this
    // device as the host's intent until then; they are not enforced.
    try { localStorage.setItem("hub-campaign-settings-" + res.data.id, JSON.stringify({ visibility: visibility, password: password })); } catch (e) {}
    return res.data.id;
  }

  async function createCampaignFromGate() {
    var name = ($("new-campaign-name").value || "").trim();
    if (!name) {
      showJoinError("Give the campaign a name.");
      return;
    }
    if (!(await ensureProfileForCreate("campaign"))) return;
    var id = await createCampaign(name, $("new-campaign-visibility").value || "private", $("new-campaign-password").value || "");
    if (!id) {
      showJoinError("Could not create the campaign. Check the connection and try again.");
      return;
    }
    setActiveCampaign(id);
    location.reload();
  }

  function enterApp() {
    $("gate").classList.add("hidden");
    var home = $("home");
    if (home) home.classList.add("hidden");
    document.body.classList.remove("store");
    $("app").classList.remove("hidden");
    updateHeaderSubtitle("home");
    // v241: enterApp is now also called from the gate (explore first,
    // profile prompt, home button), so only run initApp once. Sign-out
    // reloads the page, so the flag resets with the session.
    if (!appStarted) { appStarted = true; initApp(); }
    // v319: the profile pill and bell start hidden in the HTML and
    // are only unhidden by refreshNotificationBadge(), which nothing
    // at startup ever called — after any page reload they stayed gone
    // until Profile/Friends was visited, and the bell itself was
    // hidden so it could not be tapped to fix it. Refresh here on
    // every entry into the app so they always come back; signed-out
    // it hides them, which is the correct state there.
    refreshNotificationBadge();
  }

  async function initGate() {
    var gate = $("gate");
    var setupMsg = $("gate-setup");

    // Read an invite link (?join=) before any routing, so the
    // campaign it names is remembered as the join intent.
    // The party invite (?join-party=) is read first: readJoinParam
    // strips the whole query string once it runs.
    readJoinPartyParam();
    readJoinParam();

    initDb();
    // Render the campaign select carousel into the store window. The
    // app opens on the home page: the store window first, unless this
    // is a remembered session, which goes straight into the overview.
    initCampaigns();

    if (!configured) {
      setupMsg.classList.remove("hidden");
      $("auth-form").classList.add("hidden");
      $("gate-join").classList.add("hidden");
      gate.classList.remove("hidden");
      return;
    }

    setAuthMode("signin");
    $("auth-signin-btn").addEventListener("click", tryAuth);
    $("auth-password").addEventListener("keydown", function (e) {
      if (e.key === "Enter") tryAuth();
    });
    $("auth-email").addEventListener("keydown", function (e) {
      if (e.key === "Enter") tryAuth();
    });
    $("auth-toggle-mode").addEventListener("click", function () {
      setAuthMode(authMode === "signup" ? "signin" : "signup");
    });
    bindPasswordEye("auth-password", "auth-password-eye");
    bindPasswordEye("recovery-password", "recovery-password-eye");
    $("auth-forgot-btn").addEventListener("click", showRecovery);
    $("recovery-back-btn").addEventListener("click", hideRecovery);
    $("recovery-send-btn").addEventListener("click", sendRecoveryLink);
    $("recovery-reset-btn").addEventListener("click", resetPasswordFromLink);
    $("recovery-resend-btn").addEventListener("click", sendRecoveryLink);
    $("recovery-email").addEventListener("keydown", function (e) {
      if (e.key === "Enter") sendRecoveryLink();
    });
    $("recovery-password").addEventListener("keydown", function (e) {
      if (e.key === "Enter") resetPasswordFromLink();
    });
    $("recovery-password-confirm").addEventListener("keydown", function (e) {
      if (e.key === "Enter") resetPasswordFromLink();
    });
    $("join-couples-btn").addEventListener("click", joinCouplesCampaign);
    $("create-campaign-btn").addEventListener("click", createCampaignFromGate);
    // v241 (fix-batch #69): a new user does not have to create a
    // campaign right away. "Not now, explore the Table first" enters
    // the app with no campaign, so they can set up their profile or
    // build a character in the vault first. With no campaigns the Home
    // tab opens on the profile view, and the vault needs no campaign.
    var exploreBtn = $("gate-explore-btn");
    if (exploreBtn) exploreBtn.addEventListener("click", function () { enterApp(); });
    // v241 (fix-batch #67): the floating buttons are visible on the
    // gate, but their handlers live in initApp, which never runs for
    // a user with no campaigns, so they look dead. Bind gate-aware
    // handlers here: while the gate is showing, tapping one enters the
    // app, and once in the app these do nothing and the initApp
    // handlers take over. A handler bound by initApp during enterApp
    // does not fire for the tap that triggered it, so there is no
    // double action on the first tap.
    ["home-btn", "menu-btn", "dice-btn", "music-btn"].forEach(function (id) {
      var b = $(id);
      if (b) b.addEventListener("click", function () {
        var gate = $("gate");
        if (gate && !gate.classList.contains("hidden")) enterApp();
      });
    });
    // Store window buttons: sign up or sign in opens the gate, and
    // the gate has a way back to browsing for a visitor.
    [$("home-signup-btn"), $("home-signup-btn-bottom")].forEach(function (b) {
      if (b) b.addEventListener("click", function () { showGate("signup"); });
    });
    [$("home-signin-link"), $("home-signin-link-bottom")].forEach(function (b) {
      if (b) b.addEventListener("click", function () { showGate("signin"); });
    });
    var backBtn = $("gate-back-btn");
    if (backBtn) backBtn.addEventListener("click", showStore);

    var session = null;
    try {
      var sRes = await db.auth.getSession();
      session = sRes && sRes.data ? sRes.data.session : null;
    } catch (e) { session = null; }

    // A password-reset link lands here with a recovery session
    // (#access_token=...&type=recovery in the URL hash). Show the
    // new-password form instead of entering the app, so the password
    // is set before anything else. A link that is expired or already
    // used brings no session: say so on the recovery screen instead
    // of dropping into the app.
    if ((window.location.hash || "").indexOf("type=recovery") !== -1) {
      if (session && session.user) {
        currentUser = session.user;
        showGate("signin");
        showRecovery();
        showRecoveryPasswordStep();
        return;
      }
      clearRecoveryHash();
      showGate("signin");
      showRecovery();
      showRecoveryError("That reset link has expired or was already used. Ask for a new one.");
      return;
    }

    if (session && session.user) {
      currentUser = session.user;
      // The email-link and returning-session path never went through
      // afterSignIn, so make sure the profiles row exists here too
      // (item 66: it used to be created only on password sign-in).
      await saveSignupGamerTag();
      var ok = await loadMyMemberships();
      if (!ok) {
        showGate("signin");
        showAuthError("Could not load your campaigns. Check the connection and try again.");
        return;
      }
      // The mode follows the host's chosen role for this campaign
      // (v257). Derive it now, so the first render after sign-in
      // already uses the right DM-ness.
      await refreshHubMode();
      if (myMemberships.length) {
        // In the app first, so an invite code prompt appears over the
        // app, not a blank page. A failed invite is a plain alert here:
        // the join box is only for players with no campaigns.
        enterApp();
        var invite = await tryInviteJoin();
        if (invite === "wrong-code" || invite === "no-code" || invite === "failed") {
          appAlert(inviteMessage(invite));
        }
        return;
      }
      var pending = await tryPendingJoin();
      if (pending === "joined") return;
      if (pending === "wrong-code" || pending === "no-code" || pending === "failed") {
        showGate("signin");
        showJoinBox();
        showJoinError(inviteMessage(pending));
        return;
      }
      showGate("signin");
      showJoinBox();
      return;
    }

    showStore();
  }

  // ---------- home page (store window + overview) ----------
  //
  // The home page is the front door. Signed out, the store window
  // (#home) shows what the Table is, what you can do, the starter
  // campaigns, public campaigns, and why join. Signed in, the app
  // opens on the Home tab, which is the overview: what is going on,
  // the last few moves, the party, and a quick way in. The gate is
  // only the sign-in screen now, reached from the store buttons or a
  // join button. Reading the store window never asks for an account.

  var JOIN_INTENT_KEY = "hub-join-intent";

  // The campaign id from the most recent join link (?join=) or stored
  // join intent, remembered so the join box can decide whether to
  // offer "Join Nathan & Angela". It is set when a join link is read
  // (readJoinParam) and when a stored intent is consumed
  // (tryPendingJoin). The couples button only shows when this is the
  // couples campaign id; a brand-new player with no join link never
  // sees it.
  var joinIntentCampaignId = null;

  function showStore() {
    $("gate").classList.add("hidden");
    $("app").classList.add("hidden");
    document.body.classList.add("store");
    var home = $("home");
    if (home) home.classList.remove("hidden");
    updatePreviewNote();
    loadStoreMissionBoard();
  }

  function showGate(mode) {
    var home = $("home");
    if (home) home.classList.add("hidden");
    $("app").classList.add("hidden");
    document.body.classList.remove("store");
    $("gate").classList.remove("hidden");
    setAuthMode(mode || "signin");
    showAuthForm();
    var back = $("gate-back-btn");
    if (back) back.classList.toggle("hidden", !!currentUser && !previewMode);
    updatePreviewNote();
  }

  // Preview as visitor: a site-admin-only way to walk the visitor side (the
  // store window and the gate) without signing out. The session is
  // untouched; the app only renders as if signed out. In preview the
  // auth calls are never made, so no account is created, no email is
  // sent, and no password changes. The flag is in-memory only and
  // resets when the page reloads.
  var previewMode = false;
  // Site-admin cache for the preview eye: Nathan only, not DM/host.
  var siteAdminCached = false;
  var siteAdminUserId = null;
  var siteAdminLoading = false;
  function refreshSiteAdmin() {
    if (!currentUser || !db) { siteAdminCached = false; siteAdminUserId = null; return; }
    if (siteAdminUserId === currentUser.id || siteAdminLoading) return;
    siteAdminLoading = true;
    var uid = currentUser.id;
    db.rpc("is_admin").then(function (res) {
      siteAdminLoading = false;
      siteAdminUserId = uid;
      siteAdminCached = !res.error && res.data === true;
      updatePreviewNote();
    }).catch(function () { siteAdminLoading = false; siteAdminUserId = uid; siteAdminCached = false; });
  }

  function updatePreviewNote() {
    refreshSiteAdmin();
    var note = $("gate-preview-note");
    if (note) note.classList.toggle("hidden", !previewMode);
    // The one preview toggle is a floating button. It only shows for
    // the signed-in site admin; a real visitor never sees it. Its label and
    // pressed state follow the mode, so it reads as on or off.
    var btn = $("preview-float-btn");
    if (btn) {
      btn.classList.toggle("hidden", !currentUser || !siteAdminCached);
      btn.setAttribute("aria-label", previewMode ? "Back to my view" : "Preview as visitor");
      btn.setAttribute("aria-pressed", previewMode ? "true" : "false");
    }
    // DM controls (v225): the DM bar button shows only for a signed-in
    // DM in DM mode (item 50). The mode lives on the body class, so
    // this also stays right when the mode changes.
    var dmBtn = $("dm-btn");
    if (dmBtn) dmBtn.classList.toggle("hidden", !currentUser || !isActingDm() || !document.body.classList.contains("mode-dm"));
  }

  function enterPreview() {
    if (!currentUser) return;
    previewMode = true;
    updatePreviewNote();
    showStore();
  }

  function exitPreview() {
    previewMode = false;
    updatePreviewNote();
    $("gate").classList.add("hidden");
    $("home").classList.add("hidden");
    document.body.classList.remove("store");
    $("app").classList.remove("hidden");
    switchTab("home", false);
  }

  // Joining a public campaign. A visitor who taps Join is asked for
  // an account first; the campaign they wanted is remembered, so
  // after sign-in they join it instead of landing on the join box.
  async function requestJoinCampaign(id) {
    if (!id) return;
    // Preview: joining writes a campaign member row, so it is off.
    if (previewMode) {
      appAlert("Preview: joining is turned off. No campaign was joined.");
      return;
    }
    if (!currentUser) {
      try { localStorage.setItem(JOIN_INTENT_KEY, id); } catch (e) {}
      showGate("signup");
      return;
    }
    // A signed-in player joining from the public list still goes
    // through the code check, so a private campaign cannot be joined
    // without its code even when it is listed.
    var res = await joinWithCode(id);
    if (res === "wrong-code" || res === "no-code" || res === "failed" || res === "finished") {
      appAlert(inviteMessage(res));
    }
  }

  // The campaign a visitor wanted to join, carried across sign-up
  // and sign-in. Returns "none" when there is no intent, "joined"
  // when the join went through (the page reloads), "failed",
  // "wrong-code", or "no-code" when it did not, so the caller can
  // fall back to the join box. A cancelled code prompt counts as
  // "none": the player just does not join.
  async function tryPendingJoin() {
    var id = null;
    try { id = localStorage.getItem(JOIN_INTENT_KEY); } catch (e) {}
    if (!id) return "none";
    joinIntentCampaignId = id;
    try { localStorage.removeItem(JOIN_INTENT_KEY); } catch (e) {}
    var res = await joinWithCode(id);
    if (res === "cancelled") return "none";
    return res;
  }

  // ---------- campaign invite ----------
  //
  // Sharing a campaign is an invite link: the site URL with ?join=
  // and the campaign id. Tapping Share copies it, so the person who
  // gets it can open it and join. The link carries the current
  // campaign, never a hardcoded one. Joining from a link still needs
  // the campaign's join code, unless the campaign is public.
  //
  // The code and the public flag live in the campaigns table
  // (join_code, is_public; migrations/phase1-step2b-campaign-codes.sql).
  // The app reads them when they exist. Before that migration runs,
  // the read fails and the join goes through with no code, so nothing
  // breaks while the columns are missing. Once it runs, the code
  // check takes effect.

  var INVITE_BASE_URL = "https://kcrazeynate.github.io/the-quest-table/";

  function inviteLink(id) {
    if (!id) return null;
    return INVITE_BASE_URL + "?join=" + encodeURIComponent(id);
  }

  function copyTextFallback(text) {
    var ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    var ok = false;
    try { ok = document.execCommand("copy"); } catch (e) { ok = false; }
    document.body.removeChild(ta);
    return ok;
  }

  function copyText(text) {
    // navigator.clipboard is the reliable path on modern browsers.
    // The textarea fallback covers older browsers and pages served
    // without a secure context.
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text).then(function () { return true; }).catch(function () { return copyTextFallback(text); });
    }
    return Promise.resolve(copyTextFallback(text));
  }

  // Share the current campaign: copy its invite link, and briefly
  // confirm on the button that was tapped, so the user knows it worked.
  async function shareCampaign(btn) {
    // Share this table: hand out the party invite link (?join-party=),
    // which lands on the existing party join path with its join code.
    var tid = tableId();
    if (!tid) return;
    var link = INVITE_BASE_URL + "?join-party=" + encodeURIComponent(tid);
    var ok = false;
    try { ok = await copyText(link); } catch (e) { ok = false; }
    if (!btn) return;
    var label = btn.textContent;
    btn.textContent = ok ? "Link copied" : "Could not copy the link";
    setTimeout(function () { btn.textContent = label; }, 2000);
  }

  // The ?join= link a player was sent. Read it once on load and store
  // it as the join intent, so the existing carryover handles it: a
  // signed-out visitor signs up or signs in and joins it, a signed-in
  // player joins it directly. The param is stripped from the address
  // bar once stored, so a reload does not re-trigger the join.
  function readJoinParam() {
    var id = null;
    try {
      var params = new URLSearchParams(window.location.search);
      id = params.get("join");
    } catch (e) { id = null; }
    if (!id || !/^[0-9a-f-]{36}$/i.test(id)) return null;
    joinIntentCampaignId = id;
    try { localStorage.setItem(JOIN_INTENT_KEY, id); } catch (e) {}
    try {
      var url = window.location.pathname + window.location.hash;
      window.history.replaceState(null, "", url);
    } catch (e) {}
    return id;
  }

  // The invite columns for a campaign: whether it is public and its
  // join code. Returns null when the columns are not there yet (the
  // migration has not run) or the read fails, so the caller joins
  // with no code, as before.
  async function campaignInviteInfo(id) {
    var res = await db.from("campaigns").select("id, name, is_public, join_code").eq("id", id).single();
    if (res.error || !res.data) return null;
    return {
      name: res.data.name || "this campaign",
      isPublic: res.data.is_public === true,
      code: (res.data.join_code || "").trim() || null
    };
  }

  // Ask for a campaign's join code, in a small prompt over the app.
  // Resolves to the code the player typed, or null when they cancel.
  // When wrong is true, the prompt says the last code did not match.
  function askJoinCode(campaignName, wrong) {
    return new Promise(function (resolve) {
      var box = $("invite-code-prompt");
      var title = $("invite-code-title");
      var input = $("invite-code-input");
      var err = $("invite-code-error");
      var joinBtn = $("invite-code-join");
      var cancelBtn = $("invite-code-cancel");
      if (!box || !input || !joinBtn || !cancelBtn) { resolve(null); return; }
      if (title) title.textContent = "Join " + campaignName;
      if (err) {
        err.textContent = wrong ? "That code did not match. Try again." : "";
        err.classList.toggle("hidden", !wrong);
      }
      input.value = "";
      box.classList.remove("hidden");
      input.focus();
      function done(value) {
        box.classList.add("hidden");
        joinBtn.removeEventListener("click", onJoin);
        cancelBtn.removeEventListener("click", onCancel);
        input.removeEventListener("keydown", onKey);
        resolve(value);
      }
      function onJoin() { done((input.value || "").trim()); }
      function onCancel() { done(null); }
      function onKey(e) { if (e.key === "Enter") onJoin(); }
      joinBtn.addEventListener("click", onJoin);
      cancelBtn.addEventListener("click", onCancel);
      input.addEventListener("keydown", onKey);
    });
  }

  // Join a campaign, asking for its join code first when it is
  // private. A public campaign joins with no code. When the invite
  // columns are not there yet, the read fails and the join goes
  // through with no code, as before. Returns "joined" (the page
  // reloads), "failed", "cancelled", "wrong-code", or "no-code"
  // (private, and the host has not set a code yet).
  async function joinWithCode(id) {
    var info = await campaignInviteInfo(id);
    if (!info) {
      var ok = await joinCampaign(id, null);
      if (!ok && /finished/i.test(lastJoinError)) return "finished";
      return ok ? "joined" : "failed";
    }
    if (info.isPublic) {
      var ok2 = await joinCampaign(id, null);
      if (!ok2 && /finished/i.test(lastJoinError)) return "finished";
      return ok2 ? "joined" : "failed";
    }
    if (!info.code) return "no-code";
    var wrong = false;
    for (var attempt = 0; attempt < 3; attempt++) {
      var code = await askJoinCode(info.name, wrong);
      if (code === null) return "cancelled";
      if (code === info.code) {
        var ok3 = await joinCampaign(id, code);
        if (!ok3 && /finished/i.test(lastJoinError)) return "finished";
        return ok3 ? "joined" : "failed";
      }
      wrong = true;
    }
    return "wrong-code";
  }

  // The join intent, honored for a signed-in player who already has
  // campaigns. The existing tryPendingJoin only runs when the player
  // has no campaigns; this one also runs when they do, so a player
  // sent an invite link joins the new campaign instead of landing in
  // their old one. If they are already a member of the invited
  // campaign, it just switches to it. Returns "none", "joined" (the
  // page reloads), "already" (the page reloads), "failed",
  // "wrong-code", or "no-code".
  async function tryInviteJoin() {
    var id = null;
    try { id = localStorage.getItem(JOIN_INTENT_KEY); } catch (e) {}
    if (!id) return "none";
    var already = false;
    myMemberships.forEach(function (m) { if (m.campaign_id === id) already = true; });
    if (already) {
      try { localStorage.removeItem(JOIN_INTENT_KEY); } catch (e) {}
      setActiveCampaign(id);
      location.reload();
      return "already";
    }
    return tryPendingJoin();
  }

  // The message for a failed invite join, by reason.
  function inviteMessage(reason) {
    if (reason === "wrong-code") return "That join code did not match. Check the code and try the link again.";
    if (reason === "no-code") return "This campaign does not have a join code set yet. Ask the host for the code.";
    if (reason === "finished") return "That campaign is finished.";
    return "Could not join that campaign. Check the connection and try again.";
  }

  // The Invite section in the Campaign Settings tab: the link, the
  // code, and who can join with it. The whole section is DM only;
  // a player sees only their own settings on this tab.
  async function loadInviteSection() {
    var section = $("campaign-invite-section");
    var linkEl = $("campaign-invite-link");
    var settings = $("campaign-invite-settings");
    var codeEl = $("campaign-join-code");
    var pubEl = $("campaign-is-public");
    var note = $("campaign-invite-note");
    var saveBtn = $("campaign-invite-save");
    if (!linkEl || !currentCampaign) return;
    var dm = isDm();
    if (section) section.classList.toggle("hidden", !dm);
    if (!dm) return;
    linkEl.value = inviteLink(currentCampaign.id) || "";
    if (settings) settings.classList.toggle("hidden", !dm);
    if (note) note.textContent = "";
    var info = await campaignInviteInfo(currentCampaign.id);
    if (!info) {
      if (note) note.textContent = "Invite settings are not set up yet. Run migrations/phase1-step2b-campaign-codes.sql in the SQL editor first.";
      if (codeEl) codeEl.disabled = true;
      if (pubEl) pubEl.disabled = true;
      if (saveBtn) saveBtn.disabled = true;
      return;
    }
    if (codeEl) { codeEl.disabled = false; codeEl.value = info.code || ""; }
    if (pubEl) { pubEl.disabled = false; pubEl.value = info.isPublic ? "public" : "private"; }
    if (saveBtn) saveBtn.disabled = false;
    // Invite a friend (Profile + Friends, 2026-12-04): the DM picks
    // a friend and sends them an invite to this campaign. They
    // answer it in Notifications.
    var friendBlock = $("campaign-invite-friend");
    var friendSel = $("campaign-invite-friend-select");
    var friendBtn = $("campaign-invite-friend-btn");
    var friendNote = $("campaign-invite-friend-note");
    if (friendBlock) friendBlock.classList.remove("hidden");
    if (friendSel) {
      var fr2;
      try { fr2 = await db.from("friendships").select("friend_id").eq("user_id", currentUser.id); } catch (e) { fr2 = { error: e }; }
      var fids = (!fr2.error && fr2.data) ? fr2.data.map(function (r) { return r.friend_id; }) : [];
      if (fids.length) {
        await loadProfileNames(fids);
        friendSel.innerHTML = fids.map(function (id) {
          return '<option value="' + escapeHtml(id) + '">' + escapeHtml(profileName(id)) + '</option>';
        }).join("");
        if (friendBtn) friendBtn.disabled = false;
        if (friendNote) friendNote.textContent = "";
      } else {
        friendSel.innerHTML = "";
        if (friendBtn) friendBtn.disabled = true;
        if (friendNote) friendNote.textContent = "You have no friends yet. Add some from the Friends tab on your profile.";
      }
    }
  }

  // Save the invite settings for the current campaign: the join code
  // and whether it is public. Only the DM sees these controls. The
  // confirmation is set after the reload, because reloading the tab
  // clears the note first.
  async function saveInviteSettings() {
    var codeEl = $("campaign-join-code");
    var pubEl = $("campaign-is-public");
    var note = $("campaign-invite-note");
    if (!codeEl || !pubEl || !currentCampaign) return;
    var code = (codeEl.value || "").trim();
    var isPublic = pubEl.value === "public";
    var res = await db.from("campaigns").update({ join_code: code || null, is_public: isPublic }).eq("id", currentCampaign.id);
    if (res.error) {
      if (note) note.textContent = "Could not save the invite settings. The invite columns are not set up yet.";
      return;
    }
    await loadCampaigns();
    if (note) note.textContent = "Invite settings saved.";
  }

  // The campaign name editor in the Campaign Settings tab. Owner
  // only: a DM who is not the owner, and a player, never see it.
  // No migration is needed: name is already a column on campaigns,
  // and the public update policy already covers it, the same as the
  // invite settings above.
  // Background test, DM/owner only. The buttons force one background
  // on this device only, so the morph can be tried without changing
  // any quest or battle. "Back to live" clears the override and the
  // real state takes over again.
  var bgTestOverride = null;

  function loadBackgroundTestSection() {
    var section = $("background-test-section");
    if (!section) return;
    section.classList.toggle("hidden", !isActingDm());
  }

  function setBackgroundTest(state) {
    var note = $("background-test-note");
    if (state === "live") {
      bgTestOverride = null;
      if (note) note.textContent = "Back to live.";
    } else {
      bgTestOverride = state;
      var labels = { opening: "Opening", travel: "Travel", combat: "Battle", rest: "Rest", dungeon: "Dungeon", town: "Town" };
      var label = labels[state] || state;
      if (note) note.textContent = "Showing " + label + " (test only).";
    }
    updateBgTestButtons();
    applyBackground();
  }

  // Button rule (fix-batch #35): the Background test buttons show
  // which background is being previewed, gold for the active one,
  // muted for the rest. With no override, "Back to live" is active.
  function updateBgTestButtons() {
    var active = bgTestOverride || "live";
    document.querySelectorAll("[data-bg-test]").forEach(function (btn) {
      btn.classList.toggle("active", btn.dataset.bgTest === active);
    });
  }

  function loadRenameSection() {
    var section = $("campaign-rename-section");
    var input = $("campaign-name-input");
    var saveBtn = $("campaign-name-save");
    var note = $("campaign-name-note");
    if (!section || !currentCampaign) return;
    var owner = currentRole === "owner";
    section.classList.toggle("hidden", !owner);
    if (!owner) return;
    if (input) { input.disabled = false; input.value = currentCampaign.name; }
    if (saveBtn) saveBtn.disabled = false;
    if (note) note.textContent = "";
  }

  // Save the new campaign name for the current campaign. The
  // in-memory copies are updated first, because loadCampaigns
  // re-renders from them and does not re-fetch; the confirmation is
  // set after that reload, because reloading the tab clears the
  // note first. Home picks the new name up on its next load.
  async function saveCampaignName() {
    var input = $("campaign-name-input");
    var note = $("campaign-name-note");
    if (!input || !currentCampaign) return;
    if (currentRole !== "owner") return;
    var name = (input.value || "").trim();
    if (!name) {
      if (note) note.textContent = "Give the campaign a name.";
      return;
    }
    if (name === currentCampaign.name) {
      if (note) note.textContent = "That is already the campaign name.";
      return;
    }
    var res = await db.from("campaigns").update({ name: name }).eq("id", currentCampaign.id);
    if (res.error) {
      if (note) note.textContent = "Could not save the campaign name. Check the connection and try again.";
      return;
    }
    currentCampaign.name = name;
    myCampaigns.forEach(function (c) { if (c.id === currentCampaign.id) c.name = name; });
    await loadCampaigns();
    var homeName = $("home-campaign-name");
    if (homeName) homeName.textContent = name;
    updateHeaderSubtitle();
    if (note) note.textContent = "Campaign name saved.";
  }

  // ---------- home overview (signed-in Home tab) ----------

  async function loadHomeOverview() {
    var nameEl = $("home-campaign-name");
    var picker = $("home-campaign-picker");
    var glance = $("home-glance");
    if (!nameEl || !glance) return;
    if (!configured) {
      glance.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    // The home page has two views. The profile view is the front door
    // for players in zero or more than one campaign. The campaign view
    // is the overview for one campaign, and it is the default when the
    // player is in exactly one campaign, the way home worked before.
    var view = homeView();
    var profileView = $("home-profile-view");
    var campaignView = $("home-campaign-view");
    var backBtn = $("home-back-profile-btn");
    if (profileView) profileView.classList.toggle("hidden", view !== "profile");
    if (campaignView) campaignView.classList.toggle("hidden", view !== "campaign");
    if (backBtn) backBtn.classList.toggle("hidden", view !== "campaign");
    // DM screen (v257): when you are the DM of this campaign (the
    // role you picked at campaign start, not ownership), Home is the
    // DM screen instead of the player Home. Players keep the normal
    // Home. The profile view is still the front door for picking a
    // campaign.
    var dmView = $("home-dm-view");
    var isDmView = view === "campaign" && isActingDm();
    if (dmView) dmView.classList.toggle("hidden", !isDmView);
    if (isDmView) {
      if (campaignView) campaignView.classList.add("hidden");
      if (backBtn) backBtn.classList.add("hidden");
    }
    if (view === "profile") {
      showProfilePanel(activeProfilePanel);
      return;
    }
    if (isDmView) {
      var dmName = $("dm-campaign-name");
      if (dmName) dmName.textContent = currentCampaign ? ("DM: " + currentCampaign.name) : "DM screen";
      var dmBackRow = $("dm-back-profile-row");
      if (dmBackRow) dmBackRow.classList.remove("hidden");
      loadDmScreen();
      return;
    }
    if (nameEl) nameEl.textContent = currentCampaign ? currentCampaign.name : "Home";
    // The Share button hands out the invite link, so it is DM only.
    // The Campaign settings button stays visible to everyone.
    var shareBtn = $("home-share-btn");
    if (shareBtn) shareBtn.classList.toggle("hidden", !isDm());
    if (picker) {
      // The picker lists every campaign the player is in. Players
      // can open whatever campaign they want; the DM only updates
      // what shows up on the card. The picker is view-only (v257):
      // it never changes the party's active campaign. The DM moves
      // the party to another campaign through the Start/switch flow,
      // not by picking here.
      var pickerOptions = myCampaigns;
      if (pickerOptions.length > 1) {
        picker.innerHTML = '<label for="home-campaign-select">Story</label><select id="home-campaign-select">' +
          pickerOptions.map(function (c) {
            return '<option value="' + escapeHtml(c.id) + '"' + (currentCampaign && c.id === currentCampaign.id ? " selected" : "") + '>' + escapeHtml(c.name) + (c.completed_at ? ' (finished)' : '') + '</option>';
          }).join("") + '</select>';
        var sel = $("home-campaign-select");
        if (sel) sel.addEventListener("change", function () {
          var id = sel.value;
          if (!id || id === campaignId()) return;
          setActiveCampaign(id);
          switchCampaignInPlace(id);
        });
      } else {
        picker.innerHTML = "";
      }
    }
    // Next story (v257, renamed Phase B): once this campaign is complete, the DM
    // gets a button to start the next one with the same party. The
    // button only opens the Mission Board; the story is picked there,
    // and the party is fixed to this campaign's party. The completed
    // flag is read fresh, because the in-memory campaign row can be
    // stale right after the campaign is marked complete in Settings.
    var nextRow = $("home-next-campaign-row");
    if (nextRow) {
      var showNext = false;
      var nextPartyId = null;
      if (currentCampaign && isDm()) {
        var nc = null;
        try {
          var nRes = await db.from("campaigns").select("completed_at, party_id").eq("id", currentCampaign.id).single();
          if (!nRes.error && nRes.data) nc = nRes.data;
        } catch (e) { nc = null; }
        var doneAt = nc ? nc.completed_at : currentCampaign.completed_at;
        var pid = nc ? nc.party_id : currentCampaign.party_id;
        if (doneAt && pid) { showNext = true; nextPartyId = pid; }
      }
      var nextSlot = $("home-next-campaign-slot");
      var shareNextRow = $("home-share-next-row");
      if (showNext) {
        if (nextSlot) nextSlot.innerHTML = '<button type="button" id="home-next-campaign-btn">Next story</button>';
        nextRow.innerHTML = '<p class="hint">This story is complete. Pick the next story from the Mission Board and it starts at this table, with the same party seated.</p>';
        var nextBtn = $("home-next-campaign-btn");
        if (nextBtn) nextBtn.addEventListener("click", function () {
          nextCampaignPartyId = nextPartyId;
          switchTab("mission");
        });
      } else {
        if (nextSlot) nextSlot.innerHTML = "";
        nextRow.innerHTML = "";
      }
      // Share sits beside Next story; on an active campaign it
      // sits alone in the row, and for a player with no Share
      // button and no Next story the row hides entirely.
      if (shareNextRow) {
        var shareHidden = !shareBtn || shareBtn.classList.contains("hidden");
        shareNextRow.classList.toggle("hidden", shareHidden && !showNext);
      }
    }
    loadHomeGlance();
    loadHomeMoves();
    loadHomeParty();
  }

  // ---------- DM screen (v257) ----------
  //
  // The homepage for a campaign you are DMing. It replaces the player
  // Home view for the DM only (see loadHomeOverview); players keep the
  // normal Home. Gated on the chosen DM role (isActingDm), never on
  // ownership alone: an owner who picked Player sees the player Home.
  // No SQL: it reuses the characters, quests, combatants, battle_state
  // and log_entries reads, and the gemini-ai Edge Function for the
  // private AI chat. The chat is client-side only (localStorage on the
  // DM's device); it never writes to the messages or log tables, so no
  // player ever sees it.
  var dmScreenData = { chars: [], quests: [], latestLog: null };
  var dmAiChat = [];
  var DM_AI_CHAT_PREFIX = "hub-dm-ai-chat-";

  function dmAiChatKey() {
    if (!currentUser) return null;
    var tid = tableId();
    if (!tid && !currentCampaign) return null;
    return DM_AI_CHAT_PREFIX + currentUser.id + ":" + (tid || currentCampaign.id);
  }
  function loadDmAiChat() {
    dmAiChat = [];
    var key = dmAiChatKey();
    if (!key) return;
    try {
      var raw = localStorage.getItem(key);
      var parsed = raw ? JSON.parse(raw) : null;
      if (Array.isArray(parsed)) dmAiChat = parsed.filter(function (m) { return m && (m.role === "dm" || m.role === "ai") && typeof m.text === "string"; }).slice(-40);
    } catch (e) { dmAiChat = []; }
  }
  function saveDmAiChat() {
    var key = dmAiChatKey();
    if (!key) return;
    try { localStorage.setItem(key, JSON.stringify(dmAiChat.slice(-40))); } catch (e) {}
  }
  function renderDmAiChat() {
    var el = $("dm-ai-chat");
    if (!el) return;
    var note = $("dm-ai-note");
    if (note) note.textContent = aiKeyAvailable() ? "" : "No AI key is connected. Connect one in Settings, Your AI, and the DM chat will use it.";
    if (!dmAiChat.length) {
      el.innerHTML = '<p class="empty">No questions yet. Ask for a rule, a creature, a spell, or a story change.</p>';
      return;
    }
    el.innerHTML = dmAiChat.map(function (m) {
      if (m.role === "dm") return '<p><strong>You:</strong> ' + escapeHtml(m.text) + '</p>';
      return '<div class="card"><p>' + escapeHtml(m.text) + '</p></div>';
    }).join("");
  }
  // Plain-text AI call for the DM chat (the story draft path asks for
  // JSON; this one does not). No campaign_id: the DM's own key, and no
  // shared campaign call, so the chat stays private to the DM.
  async function callGeminiText(promptText) {
    if (!aiKeyAvailable()) return { ok: false, message: "No AI key is saved on your account. Save one in Settings, or use the copy and paste option below." };
    var invoked;
    try {
      invoked = await db.functions.invoke("gemini-ai", { body: { action: "generate", prompt: promptText } });
    } catch (e) {
      return { ok: false, message: "The AI connection is not set up yet. The Edge Function has not been deployed." };
    }
    if (invoked.error || !invoked.data || !invoked.data.ok) {
      return { ok: false, message: (invoked.data && invoked.data.message) || "The AI could not be reached. Check the connection and try again." };
    }
    return { ok: true, text: invoked.data.text || "" };
  }
  function dmAiChatPrompt(question) {
    var lines = [
      "You are helping the Dungeon Master of a fifth-edition Dungeons & Dragons game using the 2024 rules.",
      "Answer rules, creature, and spell lookups briefly and exactly, with the book (Player's Handbook, Dungeon Master's Guide, Monster Manual, or SRD) when you know it. For story adjustments, propose the change concretely (what changes, who it affects) and say it is a proposal: you do not change the game yourself, the DM applies it.",
      "Do not invent rules, creature stats, or spell effects the books do not give. If you are unsure, say so and give the closest rule you are sure of.",
      "Campaign: " + (currentCampaign ? currentCampaign.name : "(none)") + "."
    ];
    var party = (dmScreenData.chars || []).filter(function (c) { return c.join_mode !== "pending" && !c.dismissed; });
    if (party.length) {
      lines.push("Party: " + party.map(function (c) { return (c.name || "Unnamed") + " (" + (c.race || "") + " " + (c.class || "") + " " + (c.level || 1) + ", HP " + (c.hp === null || c.hp === undefined ? "-" : c.hp) + "/" + (c.max_hp === null || c.max_hp === undefined ? "-" : c.max_hp) + ")"; }).join(", ") + ".");
    }
    var active = (dmScreenData.quests || []).filter(function (q) { return q.status === "Active"; });
    if (active.length) lines.push("Active quests: " + active.map(function (q) { return q.title; }).join("; ") + ".");
    if (dmScreenData.latestLog) lines.push("Latest log entry (" + dmScreenData.latestLog.title + "): " + dmScreenData.latestLog.body);
    var history = dmAiChat.slice(-6);
    if (history.length) {
      lines.push("Earlier in this chat:");
      history.forEach(function (m) { lines.push((m.role === "dm" ? "DM: " : "AI: ") + m.text); });
    }
    lines.push("The DM asks: " + question);
    return lines.join("\n");
  }
  async function sendDmAiChat(e) {
    if (e) e.preventDefault();
    if (!isActingDm()) return; // DM-only, and private to the DM
    var input = $("dm-ai-input");
    var note = $("dm-ai-note");
    if (!input) return;
    var q = (input.value || "").trim();
    if (!q) return;
    dmAiChat.push({ role: "dm", text: q });
    input.value = "";
    saveDmAiChat();
    renderDmAiChat();
    if (note) note.textContent = "Asking the AI...";
    var r = await callGeminiText(dmAiChatPrompt(q));
    if (r.ok && r.text) dmAiChat.push({ role: "ai", text: r.text });
    else dmAiChat.push({ role: "ai", text: "Could not reach the AI: " + (r.message || "try again.") });
    saveDmAiChat();
    renderDmAiChat();
    if (note) note.textContent = "";
  }
  // Party status: HP, who is down, and death saves. There is no
  // conditions field on characters (nothing in the app stores one),
  // so the screen shows what exists: HP, temp HP, down, and saves.
  function renderDmPartyStatus(chars) {
    var el = $("dm-party-status");
    if (!el) return;
    var rows = (chars || []).filter(function (c) { return c.join_mode !== "pending" && !c.dismissed; });
    if (!rows.length) { el.innerHTML = '<p class="empty">No party yet.</p>'; return; }
    el.innerHTML = rows.map(function (c) {
      var hp = (c.hp === null || c.hp === undefined ? "-" : c.hp) + " / " + (c.max_hp === null || c.max_hp === undefined ? "-" : c.max_hp);
      var temp = c.temp_hp ? " (+" + c.temp_hp + " temp)" : "";
      var down = (c.hp !== null && c.hp !== undefined && c.hp <= 0);
      var ds = down ? "Down" + ((c.death_save_successes || c.death_save_failures) ? " (" + (c.death_save_successes || 0) + " saves, " + (c.death_save_failures || 0) + " failures)" : "") : "";
      var npc = isNpcPlayer(c.player) ? ' <span class="meta">companion</span>' : "";
      return '<div class="card"><p class="title">' + escapeHtml(c.name || "Unnamed") + npc + '</p>' +
        '<p>' + escapeHtml(c.race || "") + " " + escapeHtml(c.class || "") + ", level " + (c.level || 1) + '</p>' +
        '<p>HP ' + escapeHtml(hp) + escapeHtml(temp) + '</p>' +
        (down ? '<p><strong>' + escapeHtml(ds) + '</strong></p>' : '') +
        '</div>';
    }).join("");
  }
  function renderDmQuestState(quests, latestLog) {
    var el = $("dm-quest-state");
    if (!el) return;
    var active = (quests || []).filter(function (q) { return q.status === "Active"; });
    var done = (quests || []).filter(function (q) { return q.status === "Done"; });
    var html = "";
    if (active.length) {
      html += active.map(function (q) {
        return '<div class="card"><p class="title">' + escapeHtml(q.title) + '</p><p>' + escapeHtml(q.description || "") + '</p></div>';
      }).join("");
    } else {
      html += '<p class="empty">No active quests.</p>';
    }
    if (done.length) html += '<p class="meta">' + done.length + ' quest' + (done.length === 1 ? "" : "s") + ' done.</p>';
    if (latestLog) {
      html += '<p class="title">Where the story stands</p><div class="card"><p class="meta">' + escapeHtml(fmtTime(latestLog.created_at)) + '</p><p class="title">' + escapeHtml(latestLog.title) + '</p><p>' + escapeHtml(latestLog.body) + '</p></div>';
    } else {
      html += '<p class="empty">No log entries yet.</p>';
    }
    el.innerHTML = html;
  }
  function renderDmBattle(combatants, battleState) {
    var el = $("dm-battle");
    if (!el) return;
    if (!combatants || !combatants.length) { el.innerHTML = '<p class="empty">No battle right now.</p>'; return; }
    var currentId = battleState ? battleState.current_combatant_id : null;
    var round = battleState && battleState.round ? battleState.round : 1;
    el.innerHTML = '<p class="meta">Round ' + round + '</p>' + combatants.map(function (c, i) {
      var isCurrent = currentId ? c.id === currentId : i === 0;
      var hp = (c.hp === null || c.hp === undefined ? "-" : c.hp) + " / " + (c.max_hp === null || c.max_hp === undefined ? "-" : c.max_hp);
      var down = (c.hp !== null && c.hp !== undefined && c.hp <= 0);
      return '<div class="card"><p class="title">' + escapeHtml(c.name || "Unnamed") + (isCurrent ? ' — current turn' : '') + '</p>' +
        '<p>Initiative ' + (c.initiative === null || c.initiative === undefined ? "-" : c.initiative) + ' · HP ' + escapeHtml(hp) + (down ? ' · <strong>Down</strong>' : '') + '</p>' +
        (c.note ? '<p class="meta">' + escapeHtml(c.note) + '</p>' : '') +
        '</div>';
    }).join("");
  }
  function renderDmRecentLog(entries) {
    var el = $("dm-recent-log");
    if (!el) return;
    if (!entries || !entries.length) { el.innerHTML = '<p class="empty">No log entries yet.</p>'; return; }
    el.innerHTML = entries.map(function (entry) {
      return '<div class="card"><p class="meta">' + escapeHtml(fmtTime(entry.created_at)) + '</p>' +
        '<p class="title">' + escapeHtml(entry.title) + '</p>' +
        '<p>' + escapeHtml(truncateText(entry.body || "", 280)) + '</p></div>';
    }).join("");
  }
  async function loadDmScreen() {
    if (!isActingDm()) return;
    if (!configured || !currentCampaign) return;
    loadDmAiChat();
    renderDmAiChat();
    await refreshDmScreen();
  }
  // The data half of the DM screen, without the chat: re-runs when a
  // character change or a battle turn lands (see the pollers), so the
  // party HP and the battle stay fresh while the DM is looking.
  async function refreshDmScreen() {
    var dmView = $("home-dm-view");
    if (!dmView || dmView.classList.contains("hidden")) return;
    if (!isActingDm() || !configured || !currentCampaign) return;
    var cRes = await db.from("characters").select("*").eq("party_id", tableId());
    var chars = (!cRes.error && cRes.data) ? cRes.data : [];
    dmScreenData.chars = chars;
    // The mode follows the host's chosen role (v257). Derive it from
    // these fresh rows; if the role changed and we are no longer the
    // DM, fall back to the player Home.
    applyDerivedMode(chars);
    if (!isActingDm()) { loadHomeOverview(); return; }
    renderDmPartyStatus(chars);
    var qRes = await db.from("quests").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false });
    var quests = (!qRes.error && qRes.data) ? qRes.data : [];
    dmScreenData.quests = quests;
    var lRes = await db.from("log_entries").select("id, title, body, created_at").eq("campaign_id", campaignId()).order("created_at", { ascending: false }).limit(5);
    var logs = (!lRes.error && lRes.data) ? lRes.data : [];
    dmScreenData.latestLog = logs.length ? logs[0] : null;
    renderDmQuestState(quests, dmScreenData.latestLog);
    renderDmRecentLog(logs);
    var bRes = await db.from("combatants").select("*").eq("campaign_id", campaignId()).order("initiative", { ascending: false }).order("created_at", { ascending: true }).order("id", { ascending: true });
    var bsRes = await db.from("battle_state").select("current_combatant_id, round").eq("campaign_id", campaignId()).single();
    renderDmBattle((!bRes.error && bRes.data) ? bRes.data : [], (!bsRes.error && bsRes.data) ? bsRes.data : null);
  }

  // What is going on, in a glance: where the party is, the situation,
  // the current goal, and what is waiting. Drawn from the Campaign
  // State for the current campaign (per-campaign file, v314).
  async function loadHomeGlance() {
    var glance = $("home-glance");
    if (!glance) return;
    if (!campaignId()) {
      // v330: retry (limited, with the reason shown), never a blank
      // no-state and never the finished story.
      var foundGlance = await ensureActiveCampaign(glance);
      if (!foundGlance) { showCampaignResolveFailed(glance, loadHomeGlance, "glance-retry-btn"); return; }
    }
    glance.innerHTML = '<p class="empty">Loading...</p>';
    try {
      var s = await fetchCampaignState(campaignId());
      glance.innerHTML = renderGlance(s);
    } catch (e) {
      glance.innerHTML = '<p class="empty">No campaign state yet for this story.</p>';
    }
  }

  function renderGlance(s) {
    var inner = "";
    if (s.location) inner += '<p class="meta">Where: ' + escapeHtml(s.location) + '</p>';
    if (s.situation) inner += '<p>' + escapeHtml(s.situation) + '</p>';
    if (s.current_goal) inner += '<p><strong>Current goal:</strong> ' + escapeHtml(s.current_goal) + '</p>';
    if (s.waiting_on) inner += '<p><strong>Waiting on:</strong> ' + escapeHtml(s.waiting_on) + '</p>';
    if (s.open_threads && s.open_threads.length) {
      inner += '<p><strong>Open threads:</strong></p><ul>' + s.open_threads.slice(0, 2).map(function (t) { return '<li>' + escapeHtml(t) + '</li>'; }).join("") + '</ul>';
    }
    if (!inner) return '<p class="empty">No state yet.</p>';
    return '<div class="card">' + inner + '</div>';
  }

  // The last few moves: the most recent board posts, five at most.
  // Each move shows who went, what they did, the outcome, and who is
  // up next. Tapping a move opens the board.
  async function loadHomeMoves() {
    var list = $("home-moves");
    if (!list) return;
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("messages").select("author, body, created_at").eq("campaign_id", campaignId()).not("body", "like", "[AI chat]%").order("created_at", { ascending: false }).limit(10);
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load the last few moves.</p>';
      return;
    }
    var rows = (res.data || []).filter(function (m) {
      var tag = messageTag(m.body);
      return !(tag && (tag.tag === "Scene start" || tag.tag === "Scene end"));
    });
    // Who is up next when a fight is on: the combatant whose turn it
    // is now. Otherwise the turn falls to the DM or the party.
    var battleNext = null;
    try {
      var bRes = await db.from("battle_state").select("current_combatant_id").eq("campaign_id", campaignId()).single();
      var cRes = await db.from("combatants").select("id, name, initiative").eq("campaign_id", campaignId()).order("initiative", { ascending: false }).order("created_at", { ascending: true }).order("id", { ascending: true });
      var combatants = (!cRes.error && cRes.data) ? cRes.data : [];
      if (combatants.length) {
        var currentId = (bRes && !bRes.error && bRes.data) ? bRes.data.current_combatant_id : null;
        var idx = combatants.findIndex(function (c) { return c.id === currentId; });
        if (idx < 0) idx = 0;
        battleNext = combatants[idx].name;
      }
    } catch (e) {}
    var moves = rows.slice(0, 5);
    if (!moves.length) {
      list.innerHTML = '<p class="empty">No moves yet. Post the first one on the board.</p>';
      return;
    }
    list.innerHTML = moves.map(function (m, i) {
      var tag = messageTag(m.body);
      var what = tag ? tag.text : m.body;
      what = truncateText(what, 160);
      var outcome = moveOutcome(m, rows, i);
      var next = moveNext(m, rows, i, battleNext);
      return '<div class="card home-move" data-home-move>' +
        '<p class="meta">' + escapeHtml(m.author) + ' - ' + escapeHtml(fmtTime(m.created_at)) + '</p>' +
        '<p>' + escapeHtml(what) + '</p>' +
        '<p><strong>Outcome:</strong> ' + escapeHtml(outcome) + '</p>' +
        '<p><strong>Up next:</strong> ' + escapeHtml(next) + '</p>' +
        '</div>';
    }).join("");
    list.querySelectorAll("[data-home-move]").forEach(function (card) {
      card.addEventListener("click", function () { switchTab("board"); });
    });
  }

  function truncateText(text, len) {
    var t = String(text || "");
    if (t.length <= len) return t;
    return t.slice(0, len).replace(/\s+\S*$/, "") + "...";
  }

  // The outcome of a move is the DM's reply to it: the closest DM
  // post after it in time. If the move is the DM's own narration,
  // the story moved on. If no reply has come yet, the move is still
  // waiting on the DM.
  function moveOutcome(move, rows, i) {
    if (move.author === "Rick") return "The DM moved the story.";
    for (var j = i - 1; j >= 0; j--) {
      if (rows[j].author === "Rick") {
        var tag = messageTag(rows[j].body);
        return truncateText(tag ? tag.text : rows[j].body, 160);
      }
    }
    return "Waiting for the DM to answer.";
  }

  // Who is up next after a move: whoever posted next, or, for the
  // latest move, the turn in the battle, or the DM, or the party.
  function moveNext(move, rows, i, battleNext) {
    if (i > 0) return rows[i - 1].author;
    if (battleNext) return battleNext;
    return move.author === "Rick" ? "the party" : "the DM";
  }

  // The party, with portraits. My character first: the full sheet
  // at the top of the home page (fix-batch #36), open when you land
  // and still collapsible, with the rest of the party as compact
  // rows below. Tapping a compact row opens the Characters tab.
  async function loadHomeParty() {
    var list = $("home-party");
    if (!list) return;
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    // The full row, not the compact columns: charCard needs the
    // whole sheet (AC, stats, spells, inventory) for my card.
    var res = await db.from("characters").select("*").eq("party_id", tableId());
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load the party.</p>';
      return;
    }
    // Resolve who I am before rendering the pending list: on a fresh
    // device myPlayerKey is not saved yet, and the pending list only
    // shows the DM or the character's owner. The guess looks at every
    // character in the campaign, including pending ones, so it can
    // find my key from a pending character of mine (v257).
    var mine = myPlayerKey();
    if (!mine) {
      var guessed = guessMyPlayerKey(res.data || []);
      if (guessed) { setMyPlayerKey(guessed); mine = guessed; }
    }
    // The mode follows the host's chosen role for this campaign
    // (v257). Derive it from these fresh rows before rendering,
    // so the character cards and approval buttons use the right
    // DM-ness (an owner who picked Player gets no DM controls).
    applyDerivedMode(res.data || []);
    // Pending characters (join_mode "pending") are not in the party
    // yet: they wait for the DM's approval in the section under
    // "Your party" on this Home view, not in the Characters tab.
    var pending = (res.data || []).filter(function (c) {
      return !isNpcPlayer(c.player) && c.join_mode === "pending" && !c.dismissed;
    });
    renderPendingCharacters(pending);
    var rows = (res.data || []).filter(function (c) {
      return c.join_mode !== "pending" && !c.dismissed;
    });
    if (!rows.length) {
      list.innerHTML = '<p class="empty">No party yet.</p>';
      return;
    }
    // Step 3: the change log and the combatant list, so my card can
    // show recent changes, the in-combat HP, and the slot picker.
    await loadCharChanges();
    await refreshCombatantList();
    rows.sort(function (a, b) {
      if (a.player === mine && b.player !== mine) return -1;
      if (b.player === mine && a.player !== mine) return 1;
      return String(a.name || "").localeCompare(String(b.name || ""));
    });
    var myChar = null;
    rows.forEach(function (c) { if (c.player === mine) myChar = c; });
    var html = "";
    if (myChar) {
      html += charCard({ player: myChar.player, label: labelFromPlayer(myChar.player) }, myChar, homeSheetOpen);
    }
    html += rows.filter(function (c) { return c.player !== mine; }).map(function (c) {
      var pic = c.image_url
        ? '<img class="npc-pic" src="' + escapeHtml(c.image_url) + '" alt="">'
        : '<div class="npc-pic npc-pic-fallback">' + escapeHtml((c.class || "?").charAt(0)) + '</div>';
      var hp = (c.hp === null || c.hp === undefined ? "-" : c.hp) + " / " + (c.max_hp === null || c.max_hp === undefined ? "-" : c.max_hp);
      return '<div class="card home-party-row" data-party-player="' + escapeHtml(c.player) + '">' +
        '<div class="npc-summary">' + pic +
        '<div class="npc-id"><span class="name">' + escapeHtml(c.name || "Unnamed") + (c.player === mine ? " (you)" : "") + '</span>' +
        '<span class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</span>' +
        '<span class="meta">HP ' + hp + '</span>' +
        '</div></div></div>';
    }).join("");
    list.innerHTML = html;
    if (myChar) bindCharCards(list);
    list.querySelectorAll("[data-party-player]").forEach(function (card) {
      card.addEventListener("click", function () { switchTab("characters"); });
    });
  }

  // ---------- Player profile ----------
  // The signed-in home page is a profile and trophy room. The profile
  // view holds three sub-tabs: Profile, Character Vault, and Campaigns.
  // The campaign view is the overview for one campaign. Which view home
  // opens on is kept in sessionStorage, so a reload after tapping a
  // campaign card still lands on that campaign. A fresh visit defaults
  // to the campaign view for a player in exactly one campaign, and to
  // the profile view otherwise.

  var HOME_VIEW_KEY = "hub-home-view";
  var activeProfilePanel = "profile";
  var profileFormLoaded = false;
  var PROFILE_UNAVAILABLE = "The profile feature needs the database update. Run the Phase 2 migration in the Supabase SQL editor, then reload.";

  function homeView() {
    var saved = null;
    try { saved = sessionStorage.getItem(HOME_VIEW_KEY); } catch (e) {}
    if (saved === "profile" || saved === "campaign") return saved;
    return myCampaigns.length === 1 ? "campaign" : "profile";
  }

  function setHomeView(view) {
    try { sessionStorage.setItem(HOME_VIEW_KEY, view); } catch (e) {}
  }

  // Viewing another player's profile (Profile + Friends, 2026-12-04):
  // viewedProfileId is null for your own profile, or the user id of
  // the profile you opened from a friend. Anyone can see the
  // scorecard tabs; only your own profile shows the edit form, the
  // vault, campaigns, and Friends. Notifications live on the bell,
  // not on a tab.
  var viewedProfileId = null;

  function showProfilePanel(name) {
    // A profile you are only viewing has no Friends tab, so any
    // other tab falls back to the scorecard.
    if (viewedProfileId && name !== "profile") name = "profile";
    activeProfilePanel = name;
    document.querySelectorAll(".profile-tab[data-profile-tab]").forEach(function (b) {
      b.classList.toggle("active", b.dataset.profileTab === name);
    });
    document.querySelectorAll(".profile-panel").forEach(function (p) {
      p.classList.toggle("hidden", p.id !== "profile-panel-" + name);
    });
    if (name === "profile") { renderProfileViewMode(); if (!viewedProfileId) loadProfileForm(); loadProfileRecord(); }
    if (name === "vault") loadVaultList();
    if (name === "campaigns") loadProfileCampaigns();
    if (name === "friends") loadFriendsTab();
    if (name === "profile" || name === "friends") refreshNotificationBadge();
  }

  // Open another player's profile by user id, or come back to your
  // own. The scorecard is public; the form and the Friends tab are
  // yours only.
  function viewProfile(userId) {
    if (!userId || (currentUser && userId === currentUser.id)) { viewOwnProfile(); return; }
    viewedProfileId = userId;
    setHomeView("profile");
    loadHomeOverview();
  }

  function viewOwnProfile() {
    viewedProfileId = null;
    setHomeView("profile");
    loadHomeOverview();
  }

  function renderProfileViewMode() {
    var viewing = !!viewedProfileId;
    var form = $("profile-form");
    if (form) form.classList.toggle("hidden", viewing);
    var other = $("profile-other-header");
    if (other) other.classList.toggle("hidden", !viewing);
    var row = $("profile-viewing-row");
    if (row) row.classList.toggle("hidden", !viewing);
    document.querySelectorAll(".profile-tab[data-profile-tab]").forEach(function (b) {
      if (b.dataset.profileTab === "profile") return;
      b.classList.toggle("hidden", viewing);
    });
  }

  function defaultDisplayName() {
    if (currentUser && currentUser.user_metadata && currentUser.user_metadata.full_name) return String(currentUser.user_metadata.full_name);
    if (currentUser && currentUser.email) return String(currentUser.email).split("@")[0];
    return "";
  }

  // Looking-for picker (v167): the "what kind of quest are you looking
  // to play" field is a checklist, not free text, so the choices match
  // the Looking for a Campaign Boards exactly. "Any" is only a shortcut
  // on this side: tapping it checks every specific option in its
  // category, tapping it again unchecks them all. Only specific values
  // are saved, so a profile with every option in a category checked
  // matches any campaign in that category on the boards, with no "any"
  // concept stored. The "Any" box stays in sync: it shows checked when
  // every specific option in its category is checked.
  var LOOKING_FOR_LABELS = {
    "long": "Long campaign", "short": "Short campaign",
    "dungeon-crawl": "Dungeon Crawl", "epic-quest": "Epic Quest",
    "mystery": "Mystery / Investigation", "intrigue": "Intrigue / Politics",
    "hexcrawl": "Hexcrawl / Sandbox", "heist": "Heist",
    "survival": "Survival & Treasure Hunt", "war": "War",
    "roleplay": "Roleplay", "casual": "Casual",
    "adult": "Adult", "family": "Family friendly"
  };

  function lookingForBoxes() {
    return Array.prototype.slice.call(document.querySelectorAll("[data-looking-for]"));
  }

  function isAnyBox(box) {
    return box.dataset.lookingFor.indexOf("any-") === 0;
  }

  function lookingForValues() {
    return lookingForBoxes().filter(function (b) { return b.checked && !isAnyBox(b); }).map(function (b) { return b.dataset.lookingFor; });
  }

  function syncAnyBoxes() {
    document.querySelectorAll(".looking-for-group").forEach(function (group) {
      var anyBox = group.querySelector("[data-looking-for^='any-']");
      if (!anyBox) return;
      var specifics = Array.prototype.slice.call(group.querySelectorAll("[data-looking-for]")).filter(function (b) { return !isAnyBox(b); });
      anyBox.checked = specifics.length > 0 && specifics.every(function (b) { return b.checked; });
    });
    updateLookingForGroupHints();
  }

  // Collapsed group headers show what is picked in that group, so the
  // user can see their choices without opening it.
  function updateLookingForGroupHints() {
    document.querySelectorAll(".looking-for-group").forEach(function (group) {
      var hint = group.querySelector(".looking-for-group-picked");
      if (!hint) return;
      var specifics = Array.prototype.slice.call(group.querySelectorAll("[data-looking-for]")).filter(function (b) { return !isAnyBox(b); });
      var picked = specifics.filter(function (b) { return b.checked; });
      if (!picked.length) { hint.textContent = ""; return; }
      if (picked.length === specifics.length) { hint.textContent = "Any"; return; }
      if (picked.length <= 2) {
        hint.textContent = picked.map(function (b) { return LOOKING_FOR_LABELS[b.dataset.lookingFor]; }).join(", ");
        return;
      }
      hint.textContent = picked.length + " picked";
    });
  }

  function setLookingFor(values) {
    var wanted = {};
    (values || []).forEach(function (v) { if (LOOKING_FOR_LABELS[v]) wanted[v] = true; });
    lookingForBoxes().forEach(function (b) {
      if (isAnyBox(b)) return;
      b.checked = !!wanted[b.dataset.lookingFor];
    });
    syncAnyBoxes();
    updateLookingForSummary();
  }

  function parseLookingFor(text) {
    if (!text) return [];
    try {
      var parsed = JSON.parse(text);
      if (!Array.isArray(parsed)) return [];
      return parsed.filter(function (v) { return typeof v === "string" && !!LOOKING_FOR_LABELS[v]; });
    } catch (e) {
      // Legacy plain text from the old free-type field: no selection.
      return [];
    }
  }

  function updateLookingForSummary() {
    var btn = $("profile-looking-for-btn");
    if (!btn) return;
    var values = lookingForValues();
    if (!values.length) { btn.textContent = "Choose what you are looking for"; return; }
    if (values.length > 3) { btn.textContent = values.length + " selected"; return; }
    btn.textContent = values.map(function (v) { return LOOKING_FOR_LABELS[v]; }).join(", ");
  }

  function openLookingForModal() {
    var modal = $("looking-for-modal");
    if (!modal) return;
    // Groups start collapsed every time the modal opens.
    modal.querySelectorAll(".looking-for-group").forEach(function (g) { g.classList.remove("open"); });
    updateLookingForGroupHints();
    modal.classList.remove("hidden");
  }

  function closeLookingForModal() {
    var modal = $("looking-for-modal");
    if (modal) modal.classList.add("hidden");
  }

  function wireLookingForPicker() {
    var btn = $("profile-looking-for-btn");
    if (btn) btn.addEventListener("click", openLookingForModal);
    var done = $("looking-for-done");
    if (done) done.addEventListener("click", closeLookingForModal);
    var modal = $("looking-for-modal");
    if (modal) modal.addEventListener("click", function (e) { if (e.target === modal) closeLookingForModal(); });
    document.querySelectorAll(".looking-for-group-toggle").forEach(function (toggle) {
      toggle.addEventListener("click", function () {
        var group = toggle.closest(".looking-for-group");
        if (group) group.classList.toggle("open");
      });
    });
    lookingForBoxes().forEach(function (box) {
      box.addEventListener("change", function () {
        var group = box.closest(".looking-for-group");
        if (group) {
          if (isAnyBox(box)) {
            // "Any" is a shortcut: it checks or unchecks every specific
            // option in its category.
            group.querySelectorAll("[data-looking-for]").forEach(function (other) {
              if (!isAnyBox(other)) other.checked = box.checked;
            });
          } else {
            // A specific change re-syncs the "Any" box for its category.
            syncAnyBoxes();
          }
        }
        updateLookingForSummary();
      });
    });
  }


  // Profile picture (v273), app-only: stored in the public
  // story-images bucket under <uid>/portrait/avatar-<ts>.<ext>
  // (existing storage policy allows that folder). No profiles
  // column exists, so the newest avatar-* file in the own folder
  // is the current picture.
  var myAvatarUrl = null;
  async function refreshMyAvatar() {
    var btn = $("profile-avatar-btn");
    if (!btn) return;
    if (!currentUser || !db) { btn.classList.add("hidden"); return; }
    if (!profileNameCache[currentUser.id]) { try { var pr = await db.from("profiles").select("display_name").eq("user_id", currentUser.id).single(); if (!pr.error && pr.data && pr.data.display_name) profileNameCache[currentUser.id] = pr.data.display_name; } catch (e) {} }
    var tag = profileNameCache[currentUser.id] || "Profile";
    var tagEl = $("profile-avatar-tag"); if (tagEl) tagEl.textContent = tag;
    var initEl = $("profile-avatar-initial"); if (initEl) initEl.textContent = tag.charAt(0).toUpperCase();
    btn.classList.remove("hidden");
    try {
      var res = await db.storage.from("story-images").list(currentUser.id + "/portrait", { limit: 100, sortBy: { column: "created_at", order: "desc" } });
      var files = (!res.error && res.data) ? res.data.filter(function (f) { return f.name.indexOf("avatar-") === 0; }) : [];
      if (files.length) {
        var pub = db.storage.from("story-images").getPublicUrl(currentUser.id + "/portrait/" + files[0].name);
        myAvatarUrl = pub && pub.data ? pub.data.publicUrl : null;
      }
    } catch (e) {}
    var img = $("profile-avatar-img"), prev = $("profile-avatar-preview");
    [img, prev].forEach(function (el) { if (el) { if (myAvatarUrl) { el.src = myAvatarUrl; el.classList.remove("hidden"); } } });
    if (initEl && myAvatarUrl) initEl.classList.add("hidden");
  }
  async function uploadMyAvatar(file) {
    var status = $("profile-avatar-status");
    if (!file || !currentUser) return;
    if (!/^image\//.test(file.type || "")) { if (status) status.textContent = "Pick an image file."; return; }
    if (status) status.textContent = "Uploading...";
    var ext = (file.name.split(".").pop() || "jpg").toLowerCase().replace(/[^a-z0-9]/g, "") || "jpg";
    var path = currentUser.id + "/portrait/avatar-" + Date.now() + "." + ext;
    var up = await db.storage.from("story-images").upload(path, file, { contentType: file.type, upsert: false });
    if (up.error) { if (status) status.textContent = "Could not upload: " + up.error.message; return; }
    var pub = db.storage.from("story-images").getPublicUrl(path);
    myAvatarUrl = pub && pub.data ? pub.data.publicUrl : null;
    if (status) status.textContent = "Profile picture saved.";
    refreshMyAvatar();
  }

  async function loadProfileForm() {
    if (profileFormLoaded) return;
    var form = $("profile-form");
    var note = $("profile-unavailable");
    if (!form || !currentUser) return;
    var res;
    try {
      res = await db.from("profiles").select("display_name, bio, looking_for").eq("user_id", currentUser.id).single();
    } catch (e) {
      res = { error: e };
    }
    if (res.error && res.error.code !== "PGRST116") {
      // No profiles table yet (the Phase 2 migration has not run), or
      // the read failed. Say so plainly instead of crashing.
      if (note) { note.textContent = PROFILE_UNAVAILABLE; note.classList.remove("hidden"); }
      form.classList.add("hidden");
      profileFormLoaded = true;
      return;
    }
    var row = res.data || null;
    $("profile-display-name").value = row && row.display_name ? row.display_name : defaultDisplayName();
    $("profile-bio").value = row && row.bio ? row.bio : "";
    setLookingFor(parseLookingFor(row && row.looking_for ? row.looking_for : ""));
    var nameEl = $("home-profile-name");
    if (nameEl) nameEl.textContent = $("profile-display-name").value || "Your profile";
    profileFormLoaded = true;
  }

  async function saveProfile(e) {
    if (e) e.preventDefault();
    if (!configured) return setupNeeded();
    if (!currentUser) return;
    var status = $("profile-save-status");
    var name = $("profile-display-name").value.trim() || null;
    // The check excludes your own row, so saving the tag you already
    // have passes; only another account's tag is refused.
    if (name) {
      var taken = await isGamerTagTaken(name);
      if (taken === "taken") {
        if (status) status.textContent = "That gamer tag is already taken. Pick another one.";
        return;
      }
      if (taken === "error") {
        if (status) status.textContent = "Could not check that gamer tag. Try again.";
        return;
      }
    }
    var looking = lookingForValues();
    var row = {
      user_id: currentUser.id,
      display_name: name,
      bio: $("profile-bio").value.trim() || null,
      looking_for: looking.length ? JSON.stringify(looking) : null,
      updated_at: new Date().toISOString()
    };
    var res = await db.from("profiles").upsert(row, { onConflict: "user_id" });
    if (res.error) {
      // Item 68: the unique index is the backstop for the pre-check
      // race. A 23505 here means another account took the tag after
      // the check passed; say so plainly instead of the generic error.
      if (res.error.code === "23505") {
        if (status) status.textContent = "That gamer tag is already taken. Pick another one.";
        return;
      }
      if (status) status.textContent = "Could not save the profile. " + PROFILE_UNAVAILABLE;
      return;
    }
    var nameEl = $("home-profile-name");
    if (nameEl) nameEl.textContent = row.display_name || "Your profile";
    if (status) status.textContent = "Saved.";
    profileNameCache[currentUser.id] = row.display_name; refreshMyAvatar();
  }

  // Game record (Profile + Friends, 2026-12-04): the scorecard for
  // the profile being viewed, your own or another player's. One RPC
  // read returns all four tabs, because characters and campaign
  // rosters are only readable for campaigns you are in, so the app
  // cannot build another player's scorecard from direct reads. The
  // achievement check runs first, so progress earned before this
  // feature (or since the last visit) lands on the tab.
  var scorecardData = null;

  // Invite from another player's profile (Nathan, 2026-12-05):
  // characters are public for looking-for-group, so a host/DM who
  // sees a character that fills a party hole can invite that player
  // straight from their profile, through the existing invite flow.
  function renderProfileInvite() {
    var box = $("profile-other-invite");
    if (!box) return;
    box.innerHTML = "";
    if (!viewedProfileId || !currentUser || viewedProfileId === currentUser.id) return;
    var hostCampaigns = (myCampaigns || []).filter(function (c) {
      return c.owner_id === currentUser.id || (c.party_id && isPartyDm(c.party_id));
    });
    if (!hostCampaigns.length) return;
    box.innerHTML = '<div class="row"><select id="profile-invite-campaign" aria-label="Campaign to invite to">' +
      hostCampaigns.map(function (c) { return '<option value="' + escapeHtml(c.id) + '">' + escapeHtml(c.name) + '</option>'; }).join("") +
      '</select><button type="button" id="profile-invite-btn">Invite to campaign</button></div>';
    var btn = $("profile-invite-btn");
    if (btn) btn.addEventListener("click", async function () {
      var sel = $("profile-invite-campaign");
      if (!sel || !sel.value) return;
      if (await sendCampaignInvite(sel.value, viewedProfileId)) {
        appAlert("Invite sent. They will find it in Notifications.");
      }
    });
  }

  async function loadProfileRecord() {
    if (!currentUser) return;
    var target = viewedProfileId || currentUser.id;
    try { await db.rpc("check_achievements"); } catch (e) {}
    var res;
    try {
      res = await db.rpc("get_profile_scorecard", { p_user_id: target });
    } catch (e) { res = { error: e }; }
    if (res.error || !res.data) {
      ["achievements", "completed", "levels", "characters"].forEach(function (n) {
        var box = $("scorecard-" + n);
        if (box) box.innerHTML = '<p class="empty">Could not load the game record. The database update has not run yet.</p>';
      });
      return;
    }
    scorecardData = res.data;
    if (viewedProfileId) {
      var nameEl = $("home-profile-name");
      if (nameEl) nameEl.textContent = scorecardData.display_name || "Profile";
      var otherName = $("profile-other-name");
      if (otherName) otherName.textContent = scorecardData.display_name || "Player";
      var otherBio = $("profile-other-bio");
      if (otherBio) otherBio.textContent = scorecardData.bio || "";
    }
    renderProfileInvite();
    renderScorecardAchievements();
    renderScorecardCompleted();
    renderScorecardLevels();
    renderScorecardCharacters();
  }

  var activeScorecardTab = "achievements";
  function showScorecardTab(name) {
    activeScorecardTab = name;
    document.querySelectorAll(".scorecard-tab").forEach(function (b) {
      b.classList.toggle("active", b.dataset.scorecardTab === name);
    });
    document.querySelectorAll(".scorecard-panel").forEach(function (p) {
      p.classList.toggle("hidden", p.id !== "scorecard-panel-" + name);
    });
  }

  // Achievements (Nathan, 2026-12-04/05). Earned badges only:
  // unearned achievements are never listed. Tapping an earned badge
  // opens a popup saying how it was earned. Tiered keys award at 1,
  // then every 5 up to 100, except Seasoned Adventurer (levels 5,
  // 10, 15, 20). Keys the database does not award yet simply never
  // appear until their tracking lands.
  var ACHIEVEMENT_DEFS = [
    { key: "campaign_created", name: "Campaign Creator", image: "campaign-created", unit: "campaigns created", how: "Create a campaign with at least one other member." },
    { key: "campaign_completed", name: "Campaign Completer", image: "campaign-completed", unit: "campaigns completed", how: "Complete a campaign with at least one other member." },
    { key: "campaign_dm", name: "Dungeon Master", image: "dungeon-master", unit: "campaigns DM'd", how: "Complete a campaign as its DM, with at least one other member." },
    { key: "campaign_hosted", name: "Campaign Hosted", image: "campaign-hosted", unit: "campaigns hosted", how: "Host a campaign through to completion." },
    { key: "friends", name: "Friend Maker", image: "first-friend", unit: "friends", how: "Make friends on the Quest Table." },
    { key: "played_with_friend", name: "Playing with Friends", image: "campaign-with-friend", how: "Play in a campaign with a friend." },
    { key: "played_full_party_friends", name: "Full Party of Friends", image: "full-party-friends", how: "Play in a campaign where every other member is your friend." },
    { key: "first_character", name: "First Character", image: "first-character", how: "Create your first character." },
    { key: "seasoned_adventurer", name: "Seasoned Adventurer", image: "seasoned-adventurer", unit: "level", how: "Get a character to level 5. Higher tiers land at levels 10, 15, and 20." },
    { key: "published_storyteller", name: "Published Storyteller", image: "published-storyteller", how: "Publish a story to the Mission Board." },
    { key: "both_sides_of_the_screen", name: "Both Sides of the Screen", image: "both-sides-of-the-screen", how: "Complete one campaign as a player and one as the DM." },
    { key: "the_story_continues", name: "The Story Continues", image: "the-story-continues", how: "Finish a story, then start the next story at the same table with the same party." },
    { key: "welcoming_table", name: "Welcoming Table", image: "welcoming-table", how: "Invite someone who joins your table." },
    { key: "natural_20", name: "Natural 20", image: "natural-20", how: "Roll a natural 20." },
    { key: "first_spell", name: "First Spell", image: "first-spell", how: "Cast your first spell." },
    { key: "questing", name: "Questing", image: "questing", unit: "quests completed", how: "Complete quests." },
    { key: "boss_slayer", name: "Boss Slayer", image: "boss-slayer", how: "Defeat a boss." },
    { key: "treasure_hunter", name: "Treasure Hunter", image: "treasure-hunter", how: "Find or earn a major treasure." },
    { key: "lifesaver", name: "Lifesaver", image: "lifesaver", how: "Heal or revive a downed party member." },
    { key: "flawless_victory", name: "Flawless Victory", image: "flawless-victory", how: "Win a combat without anyone dropping to 0 HP." },
    { key: "first_review", name: "First Review", image: "first-review", how: "Rate a campaign you played." },
    { key: "five_star_story", name: "Five-Star Story", image: "five-star-story", how: "Receive a five-star rating on a story you published." },
    { key: "a_story_worth_playing", name: "A Story Worth Playing", image: "a-story-worth-playing", how: "Have other people start your published story." },
    { key: "new_tables_new_friends", name: "New Tables, New Friends", image: "new-tables-new-friends", how: "Play at five different tables." },
    { key: "table_regular", name: "Table Regular", image: "table-regular", how: "Complete multiple stories with the same party." },
    { key: "character_for_every_occasion", name: "Character for Every Occasion", image: "character-for-every-occasion", how: "Create characters from several different classes." },
    { key: "natural_1", name: "It Could Have Gone Better", image: "natural-1", how: "Roll a natural 1." },
    { key: "back_from_the_brink", name: "Back from the Brink", image: "back-from-the-brink", how: "Survive death saving throws." },
    { key: "last_one_standing", name: "Last One Standing", image: "last-one-standing", how: "Be the only party member still conscious at the end of a fight." }
  ];

  function achievementTierLabel(def, tier) {
    if (def.key === "seasoned_adventurer") return "Level " + tier;
    if (tier === 1) {
      if (def.key === "campaign_created") return "First campaign created";
      if (def.key === "campaign_completed") return "First campaign completed";
      if (def.key === "campaign_dm") return "First campaign DM'd";
      if (def.key === "campaign_hosted") return "First campaign hosted";
      if (def.key === "friends") return "First friend";
      if (def.key === "questing") return "First quest completed";
      return def.name;
    }
    return tier + " " + (def.unit || "");
  }

  function renderScorecardAchievements() {
    var box = $("scorecard-achievements");
    if (!box || !scorecardData) return;
    var earned = {};
    (scorecardData.achievements || []).forEach(function (a) {
      (earned[a.key] = earned[a.key] || []).push(a.tier);
    });
    var badges = [];
    ACHIEVEMENT_DEFS.forEach(function (def) {
      (earned[def.key] || []).slice().sort(function (a, b) { return a - b; }).forEach(function (tier) {
        badges.push({ def: def, tier: tier });
      });
    });
    if (!badges.length) {
      box.innerHTML = '<p class="empty">No achievements yet. Earned badges will appear here.</p>';
      return;
    }
    box.innerHTML = '<div class="achievement-grid">' + badges.map(function (b, i) {
      var label = achievementTierLabel(b.def, b.tier);
      var sub = label === b.def.name ? "" : '<span class="achievement-badge-tier">' + escapeHtml(label) + '</span>';
      return '<button type="button" class="achievement-badge-card" data-achievement-index="' + i + '">' +
        '<img src="assets/achievements/' + b.def.image + '.webp?v=267" alt="' + escapeHtml(b.def.name) + ' badge" loading="lazy">' +
        '<span class="achievement-badge-name">' + escapeHtml(b.def.name) + '</span>' + sub + '</button>';
    }).join("") + '</div>';
    box.querySelectorAll("[data-achievement-index]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var b = badges[Number(btn.dataset.achievementIndex)];
        if (!b) return;
        showAppDialog({
          title: b.def.name,
          text: achievementTierLabel(b.def, b.tier) + ". " + b.def.how,
          image: "assets/achievements/" + b.def.image + ".webp",
          imageAlt: b.def.name + " badge",
          showCancel: false,
          okLabel: "Close",
          okValue: undefined,
          cancelValue: undefined
        });
      });
    });
  }

  function renderScorecardCompleted() {
    var box = $("scorecard-completed");
    if (!box || !scorecardData) return;
    var rows = scorecardData.completed_campaigns || [];
    if (!rows.length) { box.innerHTML = '<p class="empty">No completed campaigns yet.</p>'; return; }
    box.innerHTML = rows.map(function (c) {
      var when = c.completed_at ? new Date(c.completed_at).toLocaleDateString() : "";
      return '<div class="card"><p class="title">' + escapeHtml(c.name || "Unnamed campaign") + '</p>' +
        (when ? '<p class="meta">Completed ' + escapeHtml(when) + '</p>' : '') + '</div>';
    }).join("");
  }

  function renderScorecardLevels() {
    var box = $("scorecard-levels");
    if (!box || !scorecardData) return;
    var chars = (scorecardData.characters || []).slice().sort(function (a, b) { return (b.level || 0) - (a.level || 0); });
    var top = scorecardData.highest_level;
    var html = '<div class="card"><p><strong>Highest level:</strong> ' + (top === null || top === undefined ? "-" : top) + '</p></div>';
    if (!chars.length) { box.innerHTML = html + '<p class="empty">No characters yet.</p>'; return; }
    html += chars.map(function (c) {
      return '<div class="card"><p class="title">' + escapeHtml(c.name || "Unnamed") + '</p>' +
        '<p class="meta">' + escapeHtml([c.race, c.class].filter(Boolean).join(" ")) + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</p></div>';
    }).join("");
    box.innerHTML = html;
  }

  function renderScorecardCharacters() {
    var box = $("scorecard-characters");
    if (!box || !scorecardData) return;
    var rows = scorecardData.characters || [];
    if (!rows.length) { box.innerHTML = '<p class="empty">No characters yet.</p>'; return; }
    box.innerHTML = rows.map(function (c) {
      var where = c.campaign_name ? escapeHtml(c.campaign_name) : (c.seated ? "At a table" : "Vault");
      return '<div class="card"><p class="title">' + escapeHtml(c.name || "Unnamed") + '</p>' +
        '<p class="meta">' + escapeHtml([c.race, c.class].filter(Boolean).join(" ")) + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + ' - ' + where + '</p>' +
        '<div class="actions"><button type="button" data-scorecard-sheet="' + escapeHtml(c.id) + '">Full sheet</button></div></div>';
    }).join("");
    box.querySelectorAll("[data-scorecard-sheet]").forEach(function (btn) {
      btn.addEventListener("click", function () { openScorecardSheet(btn.dataset.scorecardSheet); });
    });
  }

  async function openScorecardSheet(charId) {
    var res;
    try {
      res = await db.from("characters").select("*").eq("id", charId).single();
    } catch (e) { res = { error: e }; }
    if (res.error || !res.data) {
      appAlert("That character sheet is only visible inside its campaign.");
      return;
    }
    openVaultSheet(res.data);
  }

  async function loadVaultList() {
    var list = $("vault-list");
    if (!list || !currentUser) return;
    list.innerHTML = '<p class="empty">Loading...</p>';
    var res;
    try {
      res = await db.from("characters").select("*").eq("user_id", currentUser.id).is("party_id", null).order("name", { ascending: true });
    } catch (e) {
      res = { error: e };
    }
    if (res.error) {
      list.innerHTML = '<p class="empty">' + escapeHtml(PROFILE_UNAVAILABLE) + '</p>';
      return;
    }
    var rows = res.data || [];
    if (!rows.length) {
      list.innerHTML = '<p class="empty">No characters in your vault yet. Build one above.</p>';
      return;
    }
    var campaignOptions = myParties.map(function (c) {
      return '<option value="' + escapeHtml(c.id) + '"' + (tableId() && c.id === tableId() ? " selected" : "") + '>' + escapeHtml(c.name) + '</option>';
    }).join("");
    list.innerHTML = rows.map(function (c) {
      var pic = c.image_url
        ? '<img class="npc-pic" src="' + escapeHtml(c.image_url) + '" alt="">'
        : '<div class="npc-pic npc-pic-fallback">' + escapeHtml((c.class || "?").charAt(0)) + '</div>';
      var bring = myParties.length
        ? '<div data-mode="interact"><label>Bring to a table</label><div class="row"><select data-vault-target="' + escapeHtml(c.id) + '">' + campaignOptions + '</select>' +
          '<button type="button" data-vault-bring="' + escapeHtml(c.id) + '">Bring in</button><button type="button" data-vault-new-table="' + escapeHtml(c.id) + '">New table</button></div></div>'
        : '<div class="actions"><button type="button" data-vault-new-table="' + escapeHtml(c.id) + '">New table</button></div>';
      return '<div class="card"><div class="npc-summary">' + pic +
        '<div class="npc-id"><span class="name">' + escapeHtml(c.name || "Unnamed") + '</span>' +
        '<span class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</span>' +
        '</div></div>' +
        '<div class="actions" data-mode="interact">' +
        '<button type="button" data-vault-view="' + escapeHtml(c.id) + '">Full sheet</button>' +
        '<button type="button" data-vault-edit="' + escapeHtml(c.id) + '">Edit</button>' +
        '<button type="button" data-vault-delete="' + escapeHtml(c.id) + '">Delete</button>' +
        '</div>' + bring + '</div>';
    }).join("");
    list.querySelectorAll("[data-vault-view]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var row = null;
        rows.forEach(function (r) { if (r.id === btn.dataset.vaultView) row = r; });
        if (row) openVaultSheet(row);
      });
    });
    list.querySelectorAll("[data-vault-edit]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var row = null;
        rows.forEach(function (r) { if (r.id === btn.dataset.vaultEdit) row = r; });
        if (row) openVaultCharModal(row);
      });
    });
    list.querySelectorAll("[data-vault-delete]").forEach(function (btn) {
      btn.addEventListener("click", function () { deleteVaultCharacter(btn.dataset.vaultDelete); });
    });
    list.querySelectorAll("[data-vault-new-table]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var name = await appPrompt("Name your new table:", "");
        if (!name) return;
        var res; try { res = await db.rpc("create_party", { p_name: name, p_code: null }); } catch (e) { res = { error: e }; }
        if (res.error) { appAlert("Could not create the table: " + res.error.message); return; }
        var partyId = res.data && res.data.id ? res.data.id : res.data;
        await loadMyParties();
        if (!partyId) { var mine = myParties.filter(function (x) { return x.name === name; }); partyId = mine.length ? mine[mine.length-1].id : null; }
        if (partyId) await bringVaultCharacter(btn.dataset.vaultNewTable, partyId);
        switchTab("mission");
      });
    });
    list.querySelectorAll("[data-vault-bring]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var sel = list.querySelector('[data-vault-target="' + btn.dataset.vaultBring + '"]');
        if (sel) bringVaultCharacter(btn.dataset.vaultBring, sel.value);
      });
    });
  }

  // Vault sheet (v257): read-only full sheet for a vault character.
  // The sheet reuses charCard, so it looks exactly like the sheet on
  // the Characters tab and Home. The modal's CSS hides every control
  // that would change something or open the edit form, and nothing
  // here is bound to a mutating handler, so the sheet can only be
  // read. The spell "?" buttons only reveal text, so those are bound.
  function openVaultSheet(c) {
    var body = $("vault-sheet-body");
    var title = $("vault-sheet-title");
    var modal = $("vault-sheet-modal");
    if (!body || !modal) return;
    if (title) title.textContent = (c.name || "Unnamed") + " — Full sheet";
    body.innerHTML = charCard({ player: c.player, label: "Your character" }, c, true);
    bindCharSheetTabs(body);
    body.querySelectorAll("[data-spell-desc]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var row = btn.closest(".spell-row");
        var desc = row ? row.querySelector("[data-spell-desc-text]") : null;
        if (!desc) return;
        desc.classList.toggle("hidden");
        btn.classList.toggle("active", !desc.classList.contains("hidden"));
      });
    });
    modal.classList.remove("hidden");
  }

  function closeVaultSheet() {
    var modal = $("vault-sheet-modal");
    if (modal) modal.classList.add("hidden");
  }

  async function deleteVaultCharacter(charId) {
    if (!currentUser) return;
    if (!(await appConfirm("Delete this character from your vault? This cannot be undone."))) return;
    var res = await db.from("characters").delete().eq("id", charId).eq("user_id", currentUser.id);
    if (res.error) {
      appAlert("Could not delete the character. Check the connection and try again.");
      return;
    }
    loadVaultList();
  }

  async function bringVaultCharacter(charId, targetPartyId) {
    if (!configured) { setupNeeded(); return false; }
    if (!targetPartyId) return false;
    var res;
    try {
      res = await db.rpc("bring_vault_character", { p_character_id: charId, p_target_party_id: targetPartyId });
    } catch (e) {
      res = { error: e };
    }
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (/could not find the function/i.test(msg)) {
        appAlert("Could not bring the character in. " + PROFILE_UNAVAILABLE);
      } else {
        appAlert("Could not bring the character in. " + msg);
      }
      return false;
    }
    // A DM bringing their own vault character into their own campaign is
    // auto-approved by the database; anyone else goes pending for the DM.
    if (isPartyDm(targetPartyId)) {
      appAlert("Character is at the table.");
    } else {
      appAlert("Character submitted. The DM needs to approve it before it can play.");
    }
    loadVaultList();
    return true;
  }

  // The state shown on a profile campaign card. A player sees only
  // which campaign is the party's active one, for their board; the
  // DM also sees when a campaign is ended. A campaign that is
  // neither needs no tag. Campaigns with no party show nothing.
  function campaignCardState(c) {
    if (!c || !c.party_id) return "";
    if (c.completed_at) return isPartyDm(c.party_id) ? "Ended" : "";
    var party = partyById(c.party_id);
    if (party && party.active_campaign_id === c.id) return "Active";
    return "";
  }

  async function loadProfileCampaigns() {
    var list = $("profile-campaigns-list");
    if (!list) return;
    // New campaign: only a DM/owner sees it. It opens the Mission
    // Board, where a DM picks a starter to start a new campaign.
    var newBtn = $("profile-new-campaign-btn");
    if (newBtn) newBtn.classList.toggle("hidden", !isDm());
    if (!myCampaigns.length) {
      list.innerHTML = '<p class="empty">You are not at a table yet. Join one or start your own.</p>';
      return;
    }
    list.innerHTML = '<p class="empty">Loading...</p>';
    // One card per table: stories on the same table group together.
    var groups = [], groupByKey = {};
    myCampaigns.forEach(function (c) {
      var key = c.party_id || ("solo:" + c.id);
      if (!groupByKey[key]) { groupByKey[key] = { partyId: c.party_id || null, campaigns: [] }; groups.push(groupByKey[key]); }
      groupByKey[key].campaigns.push(c);
    });
    var cards = [];
    for (var i = 0; i < groups.length; i++) {
      var group = groups[i];
      var party = group.partyId ? partyById(group.partyId) : null;
      var c = null;
      group.campaigns.forEach(function (x) { if (party && party.active_campaign_id === x.id) c = x; });
      if (!c) group.campaigns.forEach(function (x) { if (!c && !x.completed_at) c = x; });
      if (!c) c = group.campaigns[0];
      var story = c.name;
      var where = "Whereabouts unknown.";
      try {
        var stateLoaded = false;
        try {
          var s = await fetchCampaignState(c.id);
          if (s.situation) story = truncateText(s.situation, 160);
          if (s.location) where = s.location;
          stateLoaded = true;
        } catch (se) {}
        if (!stateLoaded) {
          var lRes = await db.from("log_entries").select("body").eq("campaign_id", c.id).order("created_at", { ascending: false }).limit(1);
          if (!lRes.error && lRes.data && lRes.data.length && lRes.data[0].body) story = truncateText(lRes.data[0].body, 160);
          var pRes = await db.from("party_locations").select("marker_id").eq("campaign_id", c.id).order("created_at", { ascending: false }).limit(1);
          if (!pRes.error && pRes.data && pRes.data.length && pRes.data[0].marker_id) {
            var mRes = await db.from("map_markers").select("label").eq("id", pRes.data[0].marker_id).single();
            if (!mRes.error && mRes.data && mRes.data.label) where = mRes.data.label;
          }
        }
      } catch (e) {}
      cards.push({ id: c.id, partyId: group.partyId, name: party ? party.name : c.name, story: story, where: where, state: campaignCardState(c),
        stories: group.campaigns.map(function (x) { return x.name + (x.completed_at ? " (finished)" : (party && party.active_campaign_id === x.id ? " (active)" : "")); }).join(", ") });
    }
    list.innerHTML = cards.map(function (card) {
      return '<div class="card profile-campaign-card" data-campaign-card="' + escapeHtml(card.id) + '">' +
        '<p class="title">' + escapeHtml(card.name) + (card.state ? ' <span class="meta">(' + escapeHtml(card.state) + ')</span>' : '') + '</p>' +
        '<p class="meta">Stories: ' + escapeHtml(card.stories) + '</p>' +
        '<p>' + escapeHtml(card.story) + '</p>' +
        '<p class="meta">Where: ' + escapeHtml(card.where) + '</p>' +
        '<div class="actions"><button type="button" class="small-danger" data-profile-leave="' + escapeHtml(card.partyId || card.id) + '" data-profile-leave-party="' + (card.partyId ? "1" : "") + '">Leave table</button></div>' +
        '</div>';
    }).join("");
    list.querySelectorAll("[data-campaign-card]").forEach(function (el) {
      el.addEventListener("click", function () { openCampaignFromCard(el.dataset.campaignCard); });
    });
    list.querySelectorAll("[data-profile-leave]").forEach(function (btn) {
      btn.addEventListener("click", function (ev) {
        // The Leave button sits inside the card, so stop the click
        // reaching the card's open handler.
        ev.stopPropagation();
        if (btn.dataset.profileLeaveParty) leavePartyFlow(btn.dataset.profileLeave);
        else leaveCampaignFlow(btn.dataset.profileLeave);
      });
    });
  }

  // Achievements (Profile + Friends, 2026-12-04): check_achievements
  // awards anything newly earned for the caller, idempotently.
  // Fire-and-forget, so an achievements failure never breaks the
  // thing the player was actually doing. Awaited at the hook points
  // below, so it lands before any navigation or reload.
  async function noteAchievements() {
    if (!configured || !currentUser) return;
    try { await db.rpc("check_achievements"); } catch (e) {}
  }

  // Friends tab (Profile + Friends, 2026-12-04). Your own profile
  // only. Search finds players by gamer tag; a request goes out and
  // the other player answers it in Notifications. Friends can be
  // invited to a campaign you host, and unfriended here.
  var friendsCache = [];
  var friendsLoaded = false;

  async function loadFriendsTab() {
    var list = $("friends-list");
    if (!list || !currentUser) return;
    list.innerHTML = '<p class="empty">Loading...</p>';
    var res;
    try {
      res = await db.from("friendships").select("friend_id").eq("user_id", currentUser.id).order("created_at", { ascending: true });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      list.innerHTML = '<p class="empty">Could not load friends. The database update has not run yet.</p>';
      return;
    }
    var ids = (res.data || []).map(function (r) { return r.friend_id; });
    friendsCache = [];
    if (ids.length) {
      await loadProfileNames(ids);
      var profs;
      try {
        profs = await db.from("profiles").select("user_id, display_name").in("user_id", ids);
      } catch (e) { profs = { error: e }; }
      if (!profs.error && profs.data) friendsCache = profs.data;
    }
    friendsLoaded = true;
    renderFriendsList();
  }

  function renderFriendsList() {
    var list = $("friends-list");
    if (!list) return;
    if (!friendsCache.length) {
      list.innerHTML = '<p class="empty">No friends yet. Search for a gamer tag above to send a friend request.</p>';
      return;
    }
    var hostCampaigns = myCampaigns.filter(function (c) {
      return c.owner_id === currentUser.id || (c.party_id && isPartyDm(c.party_id));
    });
    list.innerHTML = friendsCache.map(function (f) {
      var invite = hostCampaigns.length
        ? '<div class="row"><select data-friend-invite-campaign="' + escapeHtml(f.user_id) + '">' +
            hostCampaigns.map(function (c) { return '<option value="' + escapeHtml(c.id) + '">' + escapeHtml(c.name) + '</option>'; }).join("") +
          '</select><button type="button" data-friend-invite="' + escapeHtml(f.user_id) + '">Invite to campaign</button></div>'
        : '<p class="hint">You host no campaigns yet, so there is nothing to invite them to.</p>';
      return '<div class="card"><p class="title">' + escapeHtml(f.display_name || "Player") + '</p>' +
        '<div class="actions"><button type="button" data-friend-view="' + escapeHtml(f.user_id) + '">View profile</button>' +
        '<button type="button" data-friend-remove="' + escapeHtml(f.user_id) + '">Unfriend</button></div>' +
        invite + '</div>';
    }).join("");
    list.querySelectorAll("[data-friend-view]").forEach(function (btn) {
      btn.addEventListener("click", function () { viewProfile(btn.dataset.friendView); });
    });
    list.querySelectorAll("[data-friend-remove]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!(await appConfirm("Unfriend " + profileName(btn.dataset.friendRemove) + "? They will not be told."))) return;
        await removeFriend(btn.dataset.friendRemove);
      });
    });
    list.querySelectorAll("[data-friend-invite]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var sel = list.querySelector('[data-friend-invite-campaign="' + btn.dataset.friendInvite + '"]');
        if (!sel || !sel.value) return;
        if (await sendCampaignInvite(sel.value, btn.dataset.friendInvite)) {
          appAlert("Invite sent. They will find it in Notifications.");
        }
      });
    });
  }

  async function searchFriends() {
    var input = $("friends-search");
    var box = $("friends-search-results");
    if (!input || !box || !currentUser) return;
    var q = (input.value || "").trim();
    if (q.length < 2) { box.innerHTML = '<p class="empty">Type at least 2 characters of a gamer tag.</p>'; return; }
    // The relationship buttons need the friends list loaded first,
    // or an existing friend would wrongly offer a new request.
    if (!friendsLoaded) await loadFriendsTab();
    box.innerHTML = '<p class="empty">Searching...</p>';
    var res;
    try {
      // Friend search goes through the RPC, not a direct profiles
      // read, so a signed-in user cannot list every profile. The
      // RPC escapes % and _ and caps the results at 10.
      res = await db.rpc("search_profiles_by_tag", { p_query: q });
    } catch (e) { res = { error: e }; }
    if (res.error) { box.innerHTML = '<p class="empty">Search is not available right now.</p>'; return; }
    var rows = (res.data || []).filter(function (r) { return r.user_id !== currentUser.id; });
    if (!rows.length) { box.innerHTML = '<p class="empty">No players found for that gamer tag.</p>'; return; }
    var friendIds = {};
    friendsCache.forEach(function (f) { friendIds[f.user_id] = true; });
    var pendingOut = {};
    var pendingIn = {};
    try {
      // RLS only returns rows you are part of, so this is your
      // pending requests in both directions.
      var pr = await db.from("friend_requests").select("from_user_id, to_user_id").eq("status", "pending");
      (pr.data || []).forEach(function (r) {
        if (r.from_user_id === currentUser.id) pendingOut[r.to_user_id] = true;
        if (r.to_user_id === currentUser.id) pendingIn[r.from_user_id] = true;
      });
    } catch (e) {}
    box.innerHTML = rows.map(function (r) {
      var state;
      if (friendIds[r.user_id]) state = '<span class="meta">Already friends</span>';
      else if (pendingOut[r.user_id]) state = '<span class="meta">Request sent</span>';
      else if (pendingIn[r.user_id]) state = '<span class="meta">They sent you a request — answer it in Notifications</span>';
      else state = '<button type="button" data-friend-request="' + escapeHtml(r.user_id) + '">Send friend request</button>';
      return '<div class="card"><p class="title">' + escapeHtml(r.display_name || "Player") + '</p><div class="actions">' + state + '</div></div>';
    }).join("");
    box.querySelectorAll("[data-friend-request]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        await sendFriendRequest(btn.dataset.friendRequest);
      });
    });
  }

  async function sendFriendRequest(userId) {
    var res;
    try { res = await db.rpc("send_friend_request", { p_to_user_id: userId }); }
    catch (e) { res = { error: e }; }
    if (res.error) {
      // Two people sending each other a request at the same time
      // hits the least/greatest unique index (23505). Say so
      // plainly instead of showing a raw error.
      if (res.error.code === "23505") {
        appAlert("There's already a pending friend request between you.");
        return;
      }
      appAlert("Could not send the friend request: " + (res.error.message || "try again."));
      return;
    }
    await searchFriends();
  }

  async function removeFriend(userId) {
    var res;
    try { res = await db.rpc("remove_friend", { p_friend_id: userId }); }
    catch (e) { res = { error: e }; }
    if (res.error) { appAlert("Could not unfriend: " + (res.error.message || "try again.")); return; }
    await loadFriendsTab();
  }

  async function sendCampaignInvite(campaignId, userId) {
    var res;
    try { res = await db.rpc("send_campaign_invite", { p_campaign_id: campaignId, p_to_user_id: userId }); }
    catch (e) { res = { error: e }; }
    if (res.error) {
      // Two hosts inviting the same player to the same campaign at
      // the same time hit the campaign_invites_one_pending unique
      // index (23505). Say so plainly instead of showing a raw
      // error.
      if (res.error.code === "23505") {
        appAlert("That player already has a pending invite to this campaign.");
        return false;
      }
      appAlert("Could not send the invite: " + (res.error.message || "try again."));
      return false;
    }
    return true;
  }

  // Notifications (Profile + Friends, 2026-12-04): pending friend
  // requests and campaign invites addressed to you, each with
  // Accept / Decline. There is no notifications table; this reads
  // the pending rows of the two request tables. The badge on the
  // bell shows the count while anything waits.
  async function loadNotifications() {
    var list = $("notifications-list");
    if (!list || !currentUser) return;
    list.innerHTML = '<p class="empty">Loading...</p>';
    var fr = { data: [] };
    var ci = { data: [] };
    try { fr = await db.from("friend_requests").select("id, from_user_id, created_at").eq("to_user_id", currentUser.id).eq("status", "pending").order("created_at", { ascending: false }); } catch (e) {}
    try { ci = await db.from("campaign_invites").select("id, campaign_id, campaign_name, from_user_id, created_at").eq("to_user_id", currentUser.id).eq("status", "pending").order("created_at", { ascending: false }); } catch (e) {}
    var reqs = (!fr.error && fr.data) ? fr.data : [];
    var invs = (!ci.error && ci.data) ? ci.data : [];
    if (!reqs.length && !invs.length) {
      list.innerHTML = '<p class="empty">Nothing waiting. Friend requests and campaign invites will show up here.</p>';
      refreshNotificationBadge();
      return;
    }
    var ids = [];
    reqs.forEach(function (r) { ids.push(r.from_user_id); });
    invs.forEach(function (v) { ids.push(v.from_user_id); });
    await loadProfileNames(ids);
    var campNames = {};
    if (invs.length) {
      // The invite carries the campaign name (a private campaign
      // cannot be read by someone not in it yet), with the live
      // name as a fallback for campaigns you are already in.
      invs.forEach(function (v) { if (v.campaign_name) campNames[v.campaign_id] = v.campaign_name; });
      myCampaigns.forEach(function (c) { if (!campNames[c.id]) campNames[c.id] = c.name; });
    }
    var html = reqs.map(function (r) {
      return '<div class="card"><p class="title">Friend request from ' + escapeHtml(profileName(r.from_user_id)) + '</p>' +
        '<div class="actions"><button type="button" data-notif-accept-friend="' + escapeHtml(r.id) + '">Accept</button>' +
        '<button type="button" data-notif-decline-friend="' + escapeHtml(r.id) + '">Decline</button></div></div>';
    }).join("");
    html += invs.map(function (v) {
      return '<div class="card"><p class="title">Campaign invite: ' + escapeHtml(campNames[v.campaign_id] || "A campaign") + '</p>' +
        '<p class="meta">From ' + escapeHtml(profileName(v.from_user_id)) + ' — accepting puts you in the campaign and its party. Your character still needs the DM to approve it.</p>' +
        '<div class="actions"><button type="button" data-notif-accept-invite="' + escapeHtml(v.id) + '">Accept</button>' +
        '<button type="button" data-notif-decline-invite="' + escapeHtml(v.id) + '">Decline</button></div></div>';
    }).join("");
    list.innerHTML = html;
    list.querySelectorAll("[data-notif-accept-friend]").forEach(function (btn) {
      btn.addEventListener("click", function () { respondNotification("friend", btn.dataset.notifAcceptFriend, true); });
    });
    list.querySelectorAll("[data-notif-decline-friend]").forEach(function (btn) {
      btn.addEventListener("click", function () { respondNotification("friend", btn.dataset.notifDeclineFriend, false); });
    });
    list.querySelectorAll("[data-notif-accept-invite]").forEach(function (btn) {
      btn.addEventListener("click", function () { respondNotification("invite", btn.dataset.notifAcceptInvite, true); });
    });
    list.querySelectorAll("[data-notif-decline-invite]").forEach(function (btn) {
      btn.addEventListener("click", function () { respondNotification("invite", btn.dataset.notifDeclineInvite, false); });
    });
    refreshNotificationBadge();
  }

  async function respondNotification(kind, id, accept) {
    var fn = kind === "friend" ? "respond_friend_request" : "respond_campaign_invite";
    var arg = kind === "friend" ? { p_request_id: id, p_accept: accept } : { p_invite_id: id, p_accept: accept };
    var res;
    try { res = await db.rpc(fn, arg); } catch (e) { res = { error: e }; }
    if (res.error) {
      appAlert("Could not answer that: " + (res.error.message || "try again."));
      return;
    }
    if (accept) await noteAchievements();
    await loadNotifications();
    if (kind === "friend") await loadFriendsTab();
  }

  // The badge on the bell: a dot carrying the pending count, shown
  // only while anything waits. The bell itself is shown only while
  // a user is signed in.
  async function refreshNotificationBadge() {
    var badge = $("notif-bell-badge");
    var bell = $("notif-bell-btn");
    if (bell) bell.classList.toggle("hidden", !currentUser);
    refreshMyAvatar();
    if (!badge || !currentUser) return;
    var count = 0;
    try {
      var fr = await db.from("friend_requests").select("id").eq("to_user_id", currentUser.id).eq("status", "pending");
      if (!fr.error && fr.data) count += fr.data.length;
      var ci = await db.from("campaign_invites").select("id").eq("to_user_id", currentUser.id).eq("status", "pending");
      if (!ci.error && ci.data) count += ci.data.length;
    } catch (e) {}
    badge.textContent = count > 0 ? String(count) : "";
    badge.classList.toggle("hidden", count === 0);
  }

  async function openCampaignFromCard(id) {
    if (!id) return;
    // Tapping a campaign card opens that campaign for the player.
    // Any campaign they are in, including a saved or ended one in
    // a party: the DM only updates what shows up on the card, not
    // what a player is allowed to open.
    setHomeView("campaign");
    if (id === campaignId()) {
      loadHomeOverview();
      return;
    }
    setActiveCampaign(id);
    await switchCampaignInPlace(id);
  }

  // ---------- Supabase ----------

  function initDb() {
    if (db) return; // already created (initGate calls this before initApp)
    if (CONFIG.SUPABASE_URL === PLACEHOLDER_URL ||
        CONFIG.SUPABASE_ANON_KEY === PLACEHOLDER_KEY) {
      configured = false;
      return;
    }
    configured = true;
    db = window.supabase.createClient(CONFIG.SUPABASE_URL, CONFIG.SUPABASE_ANON_KEY, { global: { headers: { "x-quest-client-contract": "table-model-1" } } });
  }

  // ---------- Mission Board ----------
  //
  // The Mission Board is where players find a campaign: carousel rows
  // (Starters, Most popular, New, Matches for you, All), a search bar
  // (campaign or host name), and a filter by the same four category
  // groups as the profile checklist. Signed-in players reach it from
  // the nav; visitors browse the same board on the store window.
  // A player rates a campaign 1 to 5 stars once they have finished
  // it, or played in it and left. Most popular blends players joined
  // with average rating, so an unrated campaign can rank on players
  // alone, while a much-played but low-rated one drops.

  var BOARD_CATEGORY_GROUPS = [
    { key: "length", name: "Length", options: ["long", "short"] },
    { key: "theme", name: "Theme", options: ["dungeon-crawl", "epic-quest", "mystery", "intrigue", "hexcrawl", "heist", "survival", "war"] },
    { key: "playstyle", name: "Play style", options: ["roleplay", "casual"] },
    { key: "rating", name: "Content rating", options: ["adult", "family"] }
  ];

  var boardDetailCampaign = null;
  var boardDetailStory = null;
  var openStarterDetail = null;
  var boardData = null;
  var boardState = { search: "", filters: [] };
  var boardFilterModalWired = false;

  function boardValueGroup(value) {
    for (var i = 0; i < BOARD_CATEGORY_GROUPS.length; i++) {
      if (BOARD_CATEGORY_GROUPS[i].options.indexOf(value) !== -1) return BOARD_CATEGORY_GROUPS[i].key;
    }
    return null;
  }

  function boardCategoryTags(values) {
    return (values || []).filter(function (v) { return !!LOOKING_FOR_LABELS[v]; }).map(function (v) {
      return '<span class="board-tag">' + escapeHtml(LOOKING_FOR_LABELS[v]) + '</span>';
    });
  }

  // Build the four collapsible category groups as HTML. attr is the
  // data attribute on the checkboxes (board-filter or board-category).
  // includeAny adds the "Any" shortcut row to each group, which checks
  // or unchecks every specific option in that group.
  function buildBoardCategoryGroups(attr, includeAny) {
    return BOARD_CATEGORY_GROUPS.map(function (g) {
      var rows = "";
      if (includeAny) {
        rows += '<label class="check"><input type="checkbox" data-' + attr + '="any-' + g.key + '"> Any ' + escapeHtml(g.name.toLowerCase()) + '</label>';
      }
      g.options.forEach(function (v) {
        rows += '<label class="check"><input type="checkbox" data-' + attr + '="' + v + '"> ' + escapeHtml(LOOKING_FOR_LABELS[v]) + '</label>';
      });
      return '<div class="board-cat-group">' +
        '<button type="button" class="board-cat-toggle"><span class="board-cat-chevron"></span><span class="board-cat-name">' + escapeHtml(g.name) + '</span><span class="board-cat-picked"></span></button>' +
        '<div class="board-cat-rows">' + rows + '</div></div>';
    }).join("");
  }

  function boardCategoryBoxes(container, attr) {
    return Array.prototype.slice.call(container.querySelectorAll("[data-" + attr + "]"));
  }

  function boardBoxValue(box, attr) {
    return box.getAttribute("data-" + attr) || "";
  }

  function isBoardAnyBox(box, attr) {
    return boardBoxValue(box, attr).indexOf("any-") === 0;
  }

  function boardCategoryValues(container, attr) {
    return boardCategoryBoxes(container, attr).filter(function (b) {
      return b.checked && !isBoardAnyBox(b, attr);
    }).map(function (b) { return boardBoxValue(b, attr); });
  }

  function setBoardCategoryValues(container, attr, values) {
    var wanted = {};
    (values || []).forEach(function (v) { if (LOOKING_FOR_LABELS[v]) wanted[v] = true; });
    boardCategoryBoxes(container, attr).forEach(function (b) {
      if (isBoardAnyBox(b, attr)) return;
      b.checked = !!wanted[boardBoxValue(b, attr)];
    });
    syncBoardCategoryAny(container, attr);
  }

  function syncBoardCategoryAny(container, attr) {
    container.querySelectorAll(".board-cat-group").forEach(function (group) {
      var anyBox = null;
      var specifics = [];
      group.querySelectorAll("[data-" + attr + "]").forEach(function (b) {
        if (isBoardAnyBox(b, attr)) anyBox = b;
        else specifics.push(b);
      });
      if (anyBox) anyBox.checked = specifics.length > 0 && specifics.every(function (b) { return b.checked; });
      var hint = group.querySelector(".board-cat-picked");
      if (hint) {
        var picked = specifics.filter(function (b) { return b.checked; });
        if (!picked.length) hint.textContent = "";
        else if (picked.length === specifics.length) hint.textContent = "Any";
        else if (picked.length <= 2) hint.textContent = picked.map(function (b) { return LOOKING_FOR_LABELS[boardBoxValue(b, attr)]; }).join(", ");
        else hint.textContent = picked.length + " picked";
      }
    });
  }

  function wireBoardCategoryGroups(container, attr, onChange) {
    container.querySelectorAll(".board-cat-toggle").forEach(function (toggle) {
      toggle.addEventListener("click", function () {
        var group = toggle.closest(".board-cat-group");
        if (group) group.classList.toggle("open");
      });
    });
    boardCategoryBoxes(container, attr).forEach(function (box) {
      box.addEventListener("change", function () {
        var group = box.closest(".board-cat-group");
        if (!group) return;
        if (isBoardAnyBox(box, attr)) {
          var on = box.checked;
          group.querySelectorAll("[data-" + attr + "]").forEach(function (other) {
            if (!isBoardAnyBox(other, attr)) other.checked = on;
          });
        }
        syncBoardCategoryAny(container, attr);
        if (onChange) onChange();
      });
    });
  }

  function boardCreatorName(c) {
    // Shared stories carry their author's display name from the
    // board projection, so no account id is ever shown. Campaigns
    // keep the creators lookup, unchanged.
    if (c && c.author_name) return c.author_name;
    if (!boardData || !boardData.creators) return "Host";
    return boardData.creators[c.owner_id] || "Host";
  }

  function boardAvg(c) {
    if (c.kind === "story") {
      var sagg = boardData && boardData.storyRatings ? boardData.storyRatings[c.id] : null;
      return sagg || { count: 0, sum: 0, avg: null, mine: null };
    }
    var agg = boardData && boardData.ratings ? boardData.ratings[c.id] : null;
    return agg || { count: 0, sum: 0, avg: null, mine: null };
  }

  function boardPlayerCount(c) {
    // A shared story carries its player count from the board
    // function (distinct players across campaigns started from
    // it), so it is known even to visitors.
    if (c.kind === "story") return (typeof c.players === "number" ? c.players : 0);
    if (!boardData || !boardData.playersReady) return null;
    return boardData.players[c.id] || 0;
  }

  // Every board item, public campaigns plus shared stories, so the
  // rows sort and filter them together.
  function boardAllItems() {
    var campaigns = (boardData && boardData.campaigns) || [];
    var stories = (boardData && boardData.sharedStories) || [];
    return campaigns.concat(stories);
  }

  function storyLevelText(s) {
    if (s.level_min && s.level_max) return s.level_min === s.level_max ? "Level " + s.level_min : "Levels " + s.level_min + " to " + s.level_max;
    if (s.level_min) return "Level " + s.level_min + "+";
    if (s.level_max) return "Up to level " + s.level_max;
    return "";
  }

  function boardStoryCardHTML(c) {
    var agg = boardAvg(c);
    var players = boardPlayerCount(c);
    var meta = [];
    if (agg.count) meta.push(boardStarsText(agg.avg) + " " + agg.avg.toFixed(1) + " (" + agg.count + ")");
    else meta.push("No ratings yet");
    if (players !== null) meta.push(players + (players === 1 ? " player" : " players"));
    var levels = storyLevelText(c);
    return '<article class="campaign-card board-card" tabindex="0" role="button" data-board-story="' + escapeHtml(c.id) + '" aria-label="' + escapeHtml(c.name) + '. Community story. View details.">' +
      (c.cover_image ? '<img src="' + escapeHtml(c.cover_image) + '" alt="' + escapeHtml(c.name) + ' artwork" onerror="this.style.display=\'none\'">' : "") +
      '<div class="campaign-card-body">' +
      '<h3>' + escapeHtml(c.name) + '</h3>' +
      '<p class="meta">by ' + escapeHtml(boardCreatorName(c)) + '</p>' +
      '<p class="board-tags"><span class="board-tag">Community story</span>' + (levels ? '<span class="board-tag">' + escapeHtml(levels) + '</span>' : "") + '</p>' +
      (c.blurb ? '<p>' + escapeHtml(c.blurb) + '</p>' : "") +
      '<p class="board-meta">' + escapeHtml(meta.join(" · ")) + '</p>' +
      '</div></article>';
  }

  function boardPopularScore(c) {
    var players = boardPlayerCount(c);
    if (players === null) players = 0;
    var avg = boardAvg(c).avg;
    return players * (avg === null ? 3 : avg);
  }

  function boardStarsText(avg) {
    if (avg === null) return "";
    var full = Math.round(avg);
    var s = "";
    for (var i = 1; i <= 5; i++) s += i <= full ? "★" : "☆";
    return s;
  }

  // Load everything the board shows. If the Phase 3 columns are not
  // there yet, the first select fails and the board falls back to the
  // old columns, so the starter row and the public campaigns still
  // load and the rating control says the update is needed instead of
  // crashing. Ratings, player counts, and creator names need a
  // signed-in user; visitors get the campaigns without them.
  async function loadBoardData() {
    var data = { campaigns: [], sharedStories: [], ratings: {}, storyRatings: {}, starterRatings: {}, players: {}, creators: {}, myLookingFor: [], dbReady: true, ratingsReady: true, storyRatingsReady: true, starterRatingsReady: true, playersReady: true, sharedStoriesReady: true };
    var res = await db.from("campaigns").select("id, name, owner_id, created_at, is_public, categories, completed_at").order("created_at", { ascending: false });
    if (res.error) {
      var res2 = await db.from("campaigns").select("id, name, owner_id, created_at").order("created_at", { ascending: false });
      if (res2.error || !res2.data) return data;
      data.dbReady = false;
      data.campaigns = res2.data.map(function (c) {
        return { id: c.id, name: c.name, owner_id: c.owner_id, created_at: c.created_at, is_public: null, categories: [], completed_at: null };
      });
    } else {
      data.campaigns = (res.data || []).map(function (c) {
        return {
          id: c.id, name: c.name, owner_id: c.owner_id, created_at: c.created_at,
          is_public: c.is_public === true,
          categories: Array.isArray(c.categories) ? c.categories.filter(function (v) { return !!LOOKING_FOR_LABELS[v]; }) : [],
          completed_at: c.completed_at || null
        };
      });
    }
    data.campaigns = data.campaigns.filter(function (c) {
      if (c.id === COUPLES_CAMPAIGN_ID) return false;
      if (c.is_public === null) return true;
      return c.is_public === true;
    });
    // Shared stories (Stage 5): the board listing comes from the
    // list_shared_stories function, which returns only the
    // player-facing projection, never DM-only content. If the Stage
    // 5 migration has not run yet the RPC errors and the board
    // simply shows no shared stories instead of crashing. Visitors
    // see them too: the function is public board content.
    try {
      var shared = await db.rpc("list_shared_stories");
      if (shared.error) { data.sharedStoriesReady = false; data.storyRatingsReady = false; }
      else {
        data.sharedStories = (shared.data || []).map(function (s) {
          var rAvg = (s.rating_avg === null || s.rating_avg === undefined) ? null : Number(s.rating_avg);
          var rCount = (s.rating_count === null || s.rating_count === undefined) ? 0 : (parseInt(s.rating_count, 10) || 0);
          var rMine = (s.my_rating === null || s.my_rating === undefined) ? null : (parseInt(s.my_rating, 10) || null);
          var item = {
            id: s.id, kind: "story", name: s.title || "Untitled story", title: s.title || "Untitled story",
            author_name: s.author_name || "Host", created_at: s.shared_at || s.created_at, shared_at: s.shared_at || null,
            is_public: true, categories: [], completed_at: null,
            blurb: s.blurb || "", level_min: s.level_min, level_max: s.level_max,
            party_size: s.party_size, start_level: s.start_level,
            setting: s.setting || "", tone: s.tone || "", length: s.length || "",
            hook: s.hook || "", hook_alt: s.hook_alt || "", players_know: s.players_know || "",
            structure: s.structure || "", checklist: s.checklist || {},
            cover_image: s.cover_image || "",
            fields: s.fields || { locations: [], npcs: [], quests: [] },
            players: (typeof s.players === "number" ? s.players : (parseInt(s.players, 10) || 0))
          };
          // Rating aggregates come from the projection now, not
          // from reading the ratings table.
          data.storyRatings[s.id] = { count: rCount, sum: (rAvg === null ? 0 : rAvg * rCount), avg: rAvg, mine: rMine };
          return item;
        });
        data.storyRatingsReady = true;
      }
    } catch (e) { data.sharedStoriesReady = false; }
    if (!currentUser) return data;
    try {
      var r = await db.from("campaign_ratings").select("campaign_id, user_id, rating");
      if (r.error) { data.ratingsReady = false; }
      else {
        (r.data || []).forEach(function (row) {
          var agg = data.ratings[row.campaign_id] || { count: 0, sum: 0, avg: null, mine: null };
          agg.count += 1;
          agg.sum += row.rating;
          if (row.user_id === currentUser.id) agg.mine = row.rating;
          data.ratings[row.campaign_id] = agg;
        });
        Object.keys(data.ratings).forEach(function (id) {
          var agg = data.ratings[id];
          agg.avg = agg.count ? agg.sum / agg.count : null;
        });
      }
    } catch (e) { data.ratingsReady = false; }
    // Starter ratings load the same way as campaign ratings, one
    // row per player per starter, aggregated here. Visitors skip
    // this block with the rest of the ratings above.
    try {
      var sr = await db.from("starter_ratings").select("starter_id, user_id, rating");
      if (sr.error) { data.starterRatingsReady = false; }
      else {
        (sr.data || []).forEach(function (row) {
          var agg = data.starterRatings[row.starter_id] || { count: 0, sum: 0, avg: null, mine: null };
          agg.count += 1;
          agg.sum += row.rating;
          if (row.user_id === currentUser.id) agg.mine = row.rating;
          data.starterRatings[row.starter_id] = agg;
        });
        Object.keys(data.starterRatings).forEach(function (id) {
          var agg = data.starterRatings[id];
          agg.avg = agg.count ? agg.sum / agg.count : null;
        });
      }
    } catch (e) { data.starterRatingsReady = false; }
    // Story rating aggregates come from the list_shared_stories
    // projection now, not from reading the ratings table.
    try {
      var p = await db.from("campaign_players").select("campaign_id");
      if (p.error) { data.playersReady = false; }
      else {
        (p.data || []).forEach(function (row) {
          data.players[row.campaign_id] = (data.players[row.campaign_id] || 0) + 1;
        });
      }
    } catch (e) { data.playersReady = false; }
    try {
      var prof = await db.from("profiles").select("user_id, display_name, looking_for");
      if (!prof.error && prof.data) {
        prof.data.forEach(function (row) {
          if (row.display_name) data.creators[row.user_id] = row.display_name;
          if (currentUser && row.user_id === currentUser.id) data.myLookingFor = parseLookingFor(row.looking_for || "");
        });
      }
    } catch (e) {}
    return data;
  }

  function boardMatchesFilter(c) {
    var byGroup = {};
    boardState.filters.forEach(function (v) {
      var g = boardValueGroup(v);
      if (!g) return;
      (byGroup[g] = byGroup[g] || []).push(v);
    });
    var groups = Object.keys(byGroup);
    for (var i = 0; i < groups.length; i++) {
      var wanted = byGroup[groups[i]];
      var ok = wanted.some(function (v) { return (c.categories || []).indexOf(v) !== -1; });
      if (!ok) return false;
    }
    return true;
  }

  function boardMatchesSearch(c) {
    var q = (boardState.search || "").trim().toLowerCase();
    if (!q) return true;
    return (c.name || c.title || "").toLowerCase().indexOf(q) !== -1 ||
      boardCreatorName(c).toLowerCase().indexOf(q) !== -1;
  }

  function boardIsFiltering() {
    return (boardState.search || "").trim() !== "" || boardState.filters.length > 0;
  }

  function boardByPopular(list) {
    return list.slice().sort(function (a, b) {
      var sa = boardPopularScore(a), sb = boardPopularScore(b);
      if (sb !== sa) return sb - sa;
      var aa = boardAvg(a).avg, ab = boardAvg(b).avg;
      if ((ab || 0) !== (aa || 0)) return (ab || 0) - (aa || 0);
      return new Date(b.created_at) - new Date(a.created_at);
    });
  }

  function boardByNew(list) {
    return list.slice().sort(function (a, b) { return new Date(b.created_at) - new Date(a.created_at); });
  }

  function boardCampaignCardHTML(c) {
    var agg = boardAvg(c);
    var players = boardPlayerCount(c);
    var meta = [];
    if (agg.count) meta.push(boardStarsText(agg.avg) + " " + agg.avg.toFixed(1) + " (" + agg.count + ")");
    else meta.push("No ratings yet");
    if (players !== null) meta.push(players + (players === 1 ? " player" : " players"));
    var tags = boardCategoryTags(c.categories).join("");
    return '<article class="campaign-card board-card" tabindex="0" role="button" data-board-campaign="' + escapeHtml(c.id) + '" aria-label="' + escapeHtml(c.name) + '. View details.">' +
      '<div class="campaign-card-body">' +
      '<h3>' + escapeHtml(c.name) + '</h3>' +
      '<p class="meta">by ' + escapeHtml(boardCreatorName(c)) + '</p>' +
      (tags ? '<p class="board-tags">' + tags + '</p>' : "") +
      '<p class="board-meta">' + escapeHtml(meta.join(" · ")) + '</p>' +
      '</div></article>';
  }

  // Stars on a starter card, from the starter ratings loaded with
  // the board. No line when nobody has rated it yet.
  function starterRatingLine(c) {
    var agg = (boardData && boardData.starterRatings ? boardData.starterRatings[c.id] : null) || { count: 0, avg: null };
    if (!agg.count) return "";
    return '<p>' + escapeHtml(boardStarsText(agg.avg)) + ' ' + agg.avg.toFixed(1) + ' (' + agg.count + (agg.count === 1 ? ' rating' : ' ratings') + ')</p>';
  }

  function boardStarterCardHTML(c) {
    var tags = boardCategoryTags(c.categories || []).join("");
    if (c.id === "icespire-peak") tags += '<span class="board-tag">Free version</span>';
    if (c.id === "lost-mine-phandelver") tags += '<span class="board-tag">Free version</span>';
    if (c.id === "dragons-stormwreck-isle") tags += '<span class="board-tag">Free version</span>';
    return '<article class="campaign-card" tabindex="0" role="button" data-board-starter="' + escapeHtml(c.id) + '" aria-label="' + escapeHtml(c.title) + ', ' + escapeHtml(c.levels) + '. View details.">' +
      '<img src="' + c.image + '" alt="' + escapeHtml(c.title) + ' artwork">' +
      '<div class="campaign-card-body">' +
      '<h3>' + escapeHtml(c.title) + '</h3>' +
      '<p class="meta">' + escapeHtml(c.levels) + ' | ' + escapeHtml(c.source) + '</p>' +
      '<p>' + escapeHtml(c.synopsis) + '</p>' +
      starterRatingLine(c) +
      (tags ? '<p class="board-tags">' + tags + '</p>' : "") +
      '</div></article>';
  }

  // A board item is a public campaign or a shared story; the card
  // depends on which one it is.
  function boardItemCardHTML(c) {
    return c.kind === "story" ? boardStoryCardHTML(c) : boardCampaignCardHTML(c);
  }

  function boardRowHTML(title, cardsHTML, emptyText) {
    var inner = cardsHTML.length ? cardsHTML.join("") : '<p class="empty">' + escapeHtml(emptyText) + '</p>';
    return '<div class="board-row">' +
      '<div class="board-row-head"><h3>' + escapeHtml(title) + '</h3>' +
      '<div class="board-row-arrows"><button type="button" data-board-scroll="-1" aria-label="Scroll left">‹</button><button type="button" data-board-scroll="1" aria-label="Scroll right">›</button></div></div>' +
      '<div class="carousel"><div class="carousel-track">' + inner + '</div></div></div>';
  }

  function boardRowsHTML() {
    var campaigns = boardAllItems();
    var html = "";
    html += boardRowHTML("Starters", STARTER_CAMPAIGNS.map(boardStarterCardHTML), "");
    html += boardRowHTML("Most popular", boardByPopular(campaigns).slice(0, 10).map(boardItemCardHTML), "No public campaigns yet.");
    html += boardRowHTML("New", boardByNew(campaigns).slice(0, 10).map(boardItemCardHTML), "No public campaigns yet.");
    if (currentUser) {
      var mine = (boardData && boardData.myLookingFor) || [];
      if (!mine.length) {
        html += boardRowHTML("Matches for you", [], "Pick what you are looking for in your profile to see matching campaigns here.");
      } else {
        var matches = campaigns.filter(function (c) {
          return (c.categories || []).some(function (v) { return mine.indexOf(v) !== -1; });
        });
        var starterMatches = STARTER_CAMPAIGNS.filter(function (c) {
          return (c.categories || []).some(function (v) { return mine.indexOf(v) !== -1; });
        });
        var cards = starterMatches.map(boardStarterCardHTML).concat(matches.map(boardItemCardHTML));
        html += boardRowHTML("Matches for you", cards, "No campaigns match your picks yet.");
      }
    }
    html += boardRowHTML("All", boardByNew(campaigns).map(boardItemCardHTML), "No public campaigns yet.");
    return html;
  }

  function boardResultsHTML() {
    var campaigns = boardAllItems();
    var matches = campaigns.filter(function (c) { return boardMatchesFilter(c) && boardMatchesSearch(c); });
    var starters = STARTER_CAMPAIGNS.filter(function (c) { return boardMatchesFilter(c) && boardMatchesSearch(c); });
    var total = matches.length + starters.length;
    var head = '<h3>Results</h3><p class="hint">' + total + (total === 1 ? " campaign matches." : " campaigns match.") + '</p>';
    if (!total) return head + '<p class="empty">No campaigns match that search. Try fewer filters or a different name.</p>';
    return head + '<div class="list">' + starters.map(boardStarterCardHTML).join("") + matches.map(boardItemCardHTML).join("") + '</div>';
  }

  // Render the board into a container (the tab panel or the store
  // window). The shell is built once, so the search box keeps its
  // value and focus while the rows update underneath it.
  function renderMissionBoard(root) {
    if (!root) return;
    if (!root.dataset.boardBuilt) {
      root.innerHTML =
        '<div class="board-search-row">' +
        '<input type="search" class="board-search" placeholder="Search by campaign or host name" aria-label="Search campaigns">' +
        '<button type="button" class="board-filter-btn">Filter</button>' +
        '</div>' +
        '<p class="hint board-db-note hidden">The Mission Board needs the database update. Run migrations/phase3-mission-board.sql in the SQL editor first.</p>' +
        '<div class="board-rows"></div>' +
        '<div class="board-results hidden"></div>';
      root.dataset.boardBuilt = "1";
      var search = root.querySelector(".board-search");
      if (search) {
        search.value = boardState.search;
        search.addEventListener("input", function () {
          boardState.search = search.value;
          updateBoardRows(root);
        });
      }
      var filterBtn = root.querySelector(".board-filter-btn");
      if (filterBtn) filterBtn.addEventListener("click", openBoardFilterModal);
      root.addEventListener("click", function (e) {
        var scrollBtn = e.target.closest ? e.target.closest("[data-board-scroll]") : null;
        if (scrollBtn) {
          var row = scrollBtn.closest(".board-row");
          var track = row ? row.querySelector(".carousel-track") : null;
          if (track) {
            var first = track.querySelector(".campaign-card");
            var step = first ? first.offsetWidth + 16 : 320;
            track.scrollBy({ left: parseInt(scrollBtn.dataset.boardScroll, 10) * step, behavior: "smooth" });
          }
          return;
        }
        var card = e.target.closest ? e.target.closest("[data-board-campaign]") : null;
        if (card) { openBoardCampaignDetail(card.dataset.boardCampaign); return; }
        var story = e.target.closest ? e.target.closest("[data-board-story]") : null;
        if (story) { openSharedStoryDetail(story.dataset.boardStory); return; }
        var starter = e.target.closest ? e.target.closest("[data-board-starter]") : null;
        if (starter && openStarterDetail) openStarterDetail(starter.dataset.boardStarter);
      });
      root.addEventListener("keydown", function (e) {
        if (e.key !== "Enter" && e.key !== " ") return;
        var card = e.target.closest ? e.target.closest("[data-board-campaign]") : null;
        if (card) { e.preventDefault(); openBoardCampaignDetail(card.dataset.boardCampaign); return; }
        var story = e.target.closest ? e.target.closest("[data-board-story]") : null;
        if (story) { e.preventDefault(); openSharedStoryDetail(story.dataset.boardStory); return; }
        var starter = e.target.closest ? e.target.closest("[data-board-starter]") : null;
        if (starter && openStarterDetail) { e.preventDefault(); openStarterDetail(starter.dataset.boardStarter); }
      });
    }
    updateBoardRows(root);
  }

  function updateBoardRows(root) {
    if (!root || !root.dataset.boardBuilt) return;
    var search = root.querySelector(".board-search");
    if (search && search.value !== boardState.search) search.value = boardState.search;
    var filterBtn = root.querySelector(".board-filter-btn");
    if (filterBtn) filterBtn.textContent = boardState.filters.length ? "Filter (" + boardState.filters.length + ")" : "Filter";
    var note = root.querySelector(".board-db-note");
    if (note) note.classList.toggle("hidden", !boardData || boardData.dbReady);
    var rows = root.querySelector(".board-rows");
    var results = root.querySelector(".board-results");
    if (!rows || !results) return;
    if (boardIsFiltering()) {
      rows.classList.add("hidden");
      results.classList.remove("hidden");
      results.innerHTML = boardResultsHTML();
    } else {
      results.classList.add("hidden");
      rows.classList.remove("hidden");
      rows.innerHTML = boardRowsHTML();
    }
  }

  function boardVisibleRoot() {
    var tab = $("tab-mission");
    if (tab && tab.classList.contains("active")) return $("mission-board");
    var home = $("home");
    if (home && !home.classList.contains("hidden")) return $("store-mission-board");
    return $("mission-board");
  }

  function openBoardFilterModal() {
    var modal = $("board-filter-modal");
    if (!modal) return;
    var groups = $("board-filter-groups");
    if (groups && !groups.dataset.built) {
      groups.innerHTML = buildBoardCategoryGroups("board-filter", false);
      wireBoardCategoryGroups(groups, "board-filter");
      groups.dataset.built = "1";
    }
    if (groups) setBoardCategoryValues(groups, "board-filter", boardState.filters);
    modal.classList.remove("hidden");
    if (!boardFilterModalWired) {
      boardFilterModalWired = true;
      var done = $("board-filter-done");
      if (done) done.addEventListener("click", function () {
        var g = $("board-filter-groups");
        boardState.filters = g ? boardCategoryValues(g, "board-filter") : [];
        closeBoardFilterModal();
        var root = boardVisibleRoot();
        if (root) updateBoardRows(root);
      });
      var clear = $("board-filter-clear");
      if (clear) clear.addEventListener("click", function () {
        var g = $("board-filter-groups");
        if (g) setBoardCategoryValues(g, "board-filter", []);
        boardState.filters = [];
        var root = boardVisibleRoot();
        if (root) updateBoardRows(root);
      });
      modal.addEventListener("click", function (e) { if (e.target === modal) closeBoardFilterModal(); });
    }
  }

  function closeBoardFilterModal() {
    var modal = $("board-filter-modal");
    if (modal) modal.classList.add("hidden");
  }

  // A public campaign open in the campaign detail modal. The modal is
  // shared with the starters: the image and the starter facts hide,
  // the action button joins, and the rating section shows below.
  async function openBoardCampaignDetail(id) {
    var c = null;
    ((boardData && boardData.campaigns) || []).forEach(function (x) { if (x.id === id) c = x; });
    if (!c) return;
    boardDetailCampaign = c;
    boardDetailStory = null;
    var modal = $("campaign-modal");
    if (!modal) return;
    var img = $("campaign-detail-img");
    if (img) img.style.display = "none";
    $("campaign-detail-title").textContent = c.name;
    $("campaign-detail-desc").textContent = "A campaign looking for players, hosted by " + boardCreatorName(c) + "." + (c.completed_at ? " This campaign is complete." : "");
    var extra = $("campaign-detail-extra");
    if (extra) { extra.innerHTML = ""; extra.classList.add("hidden"); }
    var tags = $("campaign-detail-tags");
    if (tags) {
      tags.innerHTML = boardCategoryTags(c.categories).join("");
      tags.classList.toggle("hidden", !c.categories.length);
    }
    var facts = modal.querySelector(".campaign-facts");
    if (facts) facts.classList.add("hidden");
    var startBtn = $("campaign-start-btn");
    var already = false;
    myMemberships.forEach(function (m) { if (m.campaign_id === id) already = true; });
    if (startBtn) {
      startBtn.disabled = already;
      startBtn.textContent = already ? "You are already in this campaign" : "Join this campaign";
    }
    var note = $("campaign-start-note");
    if (note) { note.classList.add("hidden"); note.textContent = ""; }
    var ratingBox = $("campaign-detail-rating");
    if (ratingBox) {
      ratingBox.classList.remove("hidden");
      ratingBox.innerHTML = '<p class="hint">Loading ratings...</p>';
    }
    modal.classList.remove("hidden");
    if (ratingBox) await renderBoardRating(c, ratingBox);
  }

  // Whether the signed-in user may rate a campaign is decided by the
  // database, not the app: public.can_rate_campaign says yes when the
  // user played in the campaign, is not its owner, and any of the
  // three conditions holds (the DM marked it complete, every quest is
  // Done, or the user played and left). The function matches the RLS
  // policy, so the app and the database agree. When the function is
  // missing (the Phase 3 migration has not run) the RPC errors, and
  // the rating box says the update is needed instead of crashing.
  async function boardRatingEligibility(c) {
    if (!currentUser) return { eligible: false };
    try {
      var res = await db.rpc("can_rate_campaign", { p_campaign_id: c.id });
      if (res.error) return { eligible: false, missing: true };
      return { eligible: res.data === true };
    } catch (e) {
      return { eligible: false, missing: true };
    }
  }

  async function renderBoardRating(c, box) {
    if (!box) return;
    var agg = (boardData && boardData.ratings ? boardData.ratings[c.id] : null) || { count: 0, avg: null, mine: null };
    var head = "<h3>Rating</h3>" +
      (agg.count ? "<p>" + escapeHtml(boardStarsText(agg.avg)) + " " + agg.avg.toFixed(1) + " (" + agg.count + (agg.count === 1 ? " rating" : " ratings") + ")</p>"
        : '<p class="hint">No ratings yet.</p>');
    if (!currentUser) {
      box.innerHTML = head + '<p class="hint">Sign in to rate this campaign.</p>';
      return;
    }
    if (!boardData || !boardData.ratingsReady) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/phase3-mission-board.sql in the SQL editor first.</p>';
      return;
    }
    var el = await boardRatingEligibility(c);
    if (el.missing) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/phase3-mission-board.sql in the SQL editor first.</p>';
      return;
    }
    if (!el.eligible) {
      box.innerHTML = head + '<p class="hint">Rating opens after the campaign ends, or after you have played in it and left.</p>';
      return;
    }
    box.innerHTML = head +
      '<p class="hint">Tap a star to rate it. You can change your rating later.</p>' +
      '<div class="board-rate-row">' + [1, 2, 3, 4, 5].map(function (n) {
        return '<button type="button" class="board-star" data-rate="' + n + '" aria-label="Rate ' + n + ' star' + (n > 1 ? 's' : '') + '">' + (agg.mine && n <= agg.mine ? '★' : '☆') + '</button>';
      }).join("") + '</div>' +
      '<p class="hint board-rate-note">' + (agg.mine ? 'Your rating: ' + agg.mine + ' of 5 stars.' : '') + '</p>';
    box.querySelectorAll("[data-rate]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var n = parseInt(btn.dataset.rate, 10);
        if (!n || n < 1 || n > 5) return;
        var res = await db.rpc("rate_campaign", { p_campaign_id: c.id, p_rating: n });
        if (res.error) {
          var noteEl = box.querySelector(".board-rate-note");
          if (noteEl) noteEl.textContent = "Could not save your rating. Check the connection and try again.";
          return;
        }
        boardData = await loadBoardData();
        var root = boardVisibleRoot();
        if (root) updateBoardRows(root);
        await renderBoardRating(c, box);
      });
    });
  }

  // Whether the signed-in user may rate a starter is decided by the
  // database, not the app: public.can_rate_starter says yes when the
  // user played in a campaign started from the starter and any of
  // the three conditions holds (the DM marked it complete, every
  // quest is Done, or the user played and left). The hosting DM
  // counts too: they did not write the starter, they just hosted it
  // while the AI DMed. The function matches the RLS policy, so the
  // app and the database agree. When the function is missing (the
  // Phase 5 migration has not run) the RPC errors, and the rating
  // box says the update is needed instead of crashing.
  async function starterRatingEligibility(starter) {
    if (!currentUser) return { eligible: false };
    try {
      var res = await db.rpc("can_rate_starter", { p_starter_id: starter.id });
      if (res.error) return { eligible: false, missing: true };
      return { eligible: res.data === true };
    } catch (e) {
      return { eligible: false, missing: true };
    }
  }

  async function renderStarterRating(starter, box) {
    if (!box) return;
    var agg = (boardData && boardData.starterRatings ? boardData.starterRatings[starter.id] : null) || { count: 0, avg: null, mine: null };
    var head = "<h3>Rating</h3>" +
      (agg.count ? "<p>" + escapeHtml(boardStarsText(agg.avg)) + " " + agg.avg.toFixed(1) + " (" + agg.count + (agg.count === 1 ? " rating" : " ratings") + ")</p>"
        : '<p class="hint">No ratings yet.</p>');
    if (!currentUser) {
      box.innerHTML = head + '<p class="hint">Sign in to rate this starter.</p>';
      return;
    }
    if (!boardData || !boardData.starterRatingsReady) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/phase5-starter-ratings-chunk1.sql through chunk4.sql in the SQL editor first.</p>';
      return;
    }
    var el = await starterRatingEligibility(starter);
    if (el.missing) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/phase5-starter-ratings-chunk1.sql through chunk4.sql in the SQL editor first.</p>';
      return;
    }
    if (!el.eligible) {
      box.innerHTML = head + '<p class="hint">Rating opens after the campaign ends, or after you have played in it and left.</p>';
      return;
    }
    box.innerHTML = head +
      '<p class="hint">Tap a star to rate it. You can change your rating later.</p>' +
      '<div class="board-rate-row">' + [1, 2, 3, 4, 5].map(function (n) {
        return '<button type="button" class="board-star" data-rate="' + n + '" aria-label="Rate ' + n + ' star' + (n > 1 ? 's' : '') + '">' + (agg.mine && n <= agg.mine ? '★' : '☆') + '</button>';
      }).join("") + '</div>' +
      '<p class="hint board-rate-note">' + (agg.mine ? 'Your rating: ' + agg.mine + ' of 5 stars.' : '') + '</p>';
    box.querySelectorAll("[data-rate]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var n = parseInt(btn.dataset.rate, 10);
        if (!n || n < 1 || n > 5) return;
        var res = await db.rpc("rate_starter", { p_starter_id: starter.id, p_rating: n });
        if (res.error) {
          var noteEl = box.querySelector(".board-rate-note");
          if (noteEl) noteEl.textContent = "Could not save your rating. Check the connection and try again.";
          return;
        }
        boardData = await loadBoardData();
        var root = boardVisibleRoot();
        if (root) updateBoardRows(root);
        await renderStarterRating(starter, box);
      });
    });
  }

  // A shared story open in the campaign detail modal (Stage 5).
  // The modal is shared with the starters and the public
  // campaigns: the image hides, the facts show the level range,
  // source, and length, and the extra block shows the
  // player-facing hook, what the players know, quests, and places.
  // Only the player-facing projection is ever in the app for a
  // shared story: DM-only background, secrets, and the villain
  // plan never leave the author's account. The action button
  // starts a campaign from the story, and the rating section rates
  // the story itself.
  async function openSharedStoryDetail(id) {
    var s = null;
    ((boardData && boardData.sharedStories) || []).forEach(function (x) { if (x.id === id) s = x; });
    if (!s) return;
    boardDetailStory = s;
    boardDetailCampaign = null;
    var modal = $("campaign-modal");
    if (!modal) return;
    var img = $("campaign-detail-img");
    if (img) {
      // A cover that no longer loads (deleted, or a copied story
      // pointing at the original author's private file) hides
      // instead of showing a broken image.
      img.onerror = function () { img.style.display = "none"; };
      if (s.cover_image) { img.src = s.cover_image; img.style.display = ""; }
      else img.style.display = "none";
    }
    $("campaign-detail-title").textContent = s.name;
    $("campaign-detail-desc").textContent = s.blurb || "No description yet.";
    var tags = $("campaign-detail-tags");
    if (tags) {
      var levels = storyLevelText(s);
      tags.innerHTML = '<span class="board-tag">Community story</span>' + (levels ? '<span class="board-tag">' + escapeHtml(levels) + '</span>' : "");
      tags.classList.remove("hidden");
    }
    var facts = modal.querySelector(".campaign-facts");
    if (facts) facts.classList.remove("hidden");
    $("campaign-detail-levels").textContent = storyLevelText(s) || "Not set";
    $("campaign-detail-source").textContent = "Community story by " + boardCreatorName(s);
    $("campaign-detail-sessions").textContent = s.length || "Not set";
    var extra = $("campaign-detail-extra");
    if (extra) {
      var html = "";
      if (s.hook) html += "<p><strong>The hook:</strong> " + escapeHtml(s.hook) + "</p>";
      if (s.players_know) html += "<p><strong>What you know:</strong> " + escapeHtml(s.players_know) + "</p>";
      var quests = (s.fields && s.fields.quests) || [];
      var shownQuests = quests.filter(function (q) { return q && (q.goal || q.giver); });
      if (shownQuests.length) {
        html += "<p><strong>Quests:</strong></p><ul>" + shownQuests.map(function (q) {
          return "<li>" + escapeHtml(q.goal || "") + (q.giver ? " (" + escapeHtml(q.giver) + ")" : "") + "</li>";
        }).join("") + "</ul>";
      }
      var locs = (s.fields && s.fields.locations) || [];
      var shownLocs = locs.filter(function (l) { return l && l.name; });
      if (shownLocs.length) {
        html += "<p><strong>Places:</strong> " + shownLocs.map(function (l) { return escapeHtml(l.name); }).join(", ") + "</p>";
      }
      var npcs = (s.fields && s.fields.npcs) || [];
      var shownNpcs = npcs.filter(function (n) { return n && n.name; });
      if (shownNpcs.length) {
        html += '<p><strong>People:</strong></p><ul class="board-people">' + shownNpcs.map(function (n) {
          return '<li>' + (n.portrait ? '<img class="board-person-pic" src="' + escapeHtml(n.portrait) + '" alt="" onerror="this.style.display=\'none\'">' : "") + escapeHtml(n.name) + (n.role ? " (" + escapeHtml(n.role) + ")" : "") + '</li>';
        }).join("") + '</ul>';
      }
      extra.innerHTML = html;
      extra.classList.toggle("hidden", !html);
    }
    var startBtn = $("campaign-start-btn");
    if (startBtn) {
      startBtn.disabled = false;
      startBtn.textContent = currentUser ? "Start this campaign" : "Sign in to start this campaign";
    }
    var note = $("campaign-start-note");
    if (note) { note.classList.add("hidden"); note.textContent = ""; }
    var ratingBox = $("campaign-detail-rating");
    if (ratingBox) {
      ratingBox.classList.remove("hidden");
      ratingBox.innerHTML = '<p class="hint">Loading ratings...</p>';
    }
    modal.classList.remove("hidden");
    if (ratingBox) await renderSharedStoryRating(s, ratingBox);
  }

  // Whether the signed-in user may rate a shared story is decided
  // by the database, not the app: public.can_rate_story says yes
  // when the user played in a campaign started from the story, is
  // not its author, and that campaign is complete, or the user left
  // it, or all of its quests are Done. It mirrors
  // can_rate_campaign, and matches the RLS policy on story_ratings.
  async function sharedStoryRatingEligibility(s) {
    if (!currentUser) return { eligible: false };
    try {
      var res = await db.rpc("can_rate_story", { p_story_id: s.id });
      if (res.error) return { eligible: false, missing: true };
      return { eligible: res.data === true };
    } catch (e) {
      return { eligible: false, missing: true };
    }
  }

  async function renderSharedStoryRating(s, box) {
    if (!box) return;
    var agg = (boardData && boardData.storyRatings ? boardData.storyRatings[s.id] : null) || { count: 0, avg: null, mine: null };
    var head = "<h3>Rating</h3>" +
      (agg.count ? "<p>" + escapeHtml(boardStarsText(agg.avg)) + " " + agg.avg.toFixed(1) + " (" + agg.count + (agg.count === 1 ? " rating" : " ratings") + ")</p>"
        : '<p class="hint">No ratings yet.</p>');
    if (!currentUser) {
      box.innerHTML = head + '<p class="hint">Sign in to rate this story.</p>';
      return;
    }
    if (!boardData || !boardData.storyRatingsReady) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/stage5-board-sharing.sql in the SQL editor first.</p>';
      return;
    }
    var el = await sharedStoryRatingEligibility(s);
    if (el.missing) {
      box.innerHTML = head + '<p class="hint">Ratings need the database update. Run migrations/stage5-board-sharing.sql in the SQL editor first.</p>';
      return;
    }
    if (!el.eligible) {
      box.innerHTML = head + '<p class="hint">Rating opens after you have played in a campaign that ran this story, once it ends or you have left it.</p>';
      return;
    }
    box.innerHTML = head +
      '<p class="hint">Tap a star to rate it. You can change your rating later.</p>' +
      '<div class="board-rate-row">' + [1, 2, 3, 4, 5].map(function (n) {
        return '<button type="button" class="board-star" data-rate="' + n + '" aria-label="Rate ' + n + ' star' + (n > 1 ? 's' : '') + '">' + (agg.mine && n <= agg.mine ? '★' : '☆') + '</button>';
      }).join("") + '</div>' +
      '<p class="hint board-rate-note">' + (agg.mine ? 'Your rating: ' + agg.mine + ' of 5 stars.' : '') + '</p>';
    box.querySelectorAll("[data-rate]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var n = parseInt(btn.dataset.rate, 10);
        if (!n || n < 1 || n > 5) return;
        var res = await db.rpc("rate_story", { p_story_id: s.id, p_rating: n });
        if (res.error) {
          var noteEl = box.querySelector(".board-rate-note");
          if (noteEl) noteEl.textContent = "Could not save your rating. Check the connection and try again.";
          return;
        }
        boardData = await loadBoardData();
        var root = boardVisibleRoot();
        if (root) updateBoardRows(root);
        await renderSharedStoryRating(s, box);
      });
    });
  }

  async function loadMissionBoard() {
    var root = $("mission-board");
    if (!root) return;
    if (!configured) {
      root.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    boardData = await loadBoardData();
    renderMissionBoard(root);
  }

  async function loadStoreMissionBoard() {
    var root = $("store-mission-board");
    if (!root) return;
    if (!configured) {
      root.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    boardData = await loadBoardData();
    renderMissionBoard(root);
  }

  // The Mission Board listing in Campaign Settings: the DM sets the
  // campaign's categories and marks it complete when the story ends.
  // Only public campaigns are listed. Only the owner can save these
  // (the campaigns update policy is owner-only), so a DM who is not
  // the owner sees a plain error on save.
  async function loadBoardListingSection() {
    var section = $("campaign-board-section");
    if (!section || !currentCampaign) return;
    var dm = isDm();
    section.classList.toggle("hidden", !dm);
    if (!dm) return;
    var box = $("campaign-board-categories");
    var note = $("campaign-board-note");
    var unavail = $("campaign-board-unavailable");
    var saveBtn = $("campaign-board-save");
    var completeBtn = $("campaign-board-complete");
    var completeNote = $("campaign-board-complete-note");
    var res = await db.from("campaigns").select("categories, completed_at, is_public").eq("id", currentCampaign.id).single();
    if (res.error || !res.data) {
      if (unavail) {
        unavail.textContent = "The Mission Board listing needs the database update. Run migrations/phase3-mission-board.sql in the SQL editor first.";
        unavail.classList.remove("hidden");
      }
      if (box) box.innerHTML = "";
      if (saveBtn) saveBtn.disabled = true;
      if (completeBtn) completeBtn.disabled = true;
      return;
    }
    if (unavail) unavail.classList.add("hidden");
    var cats = Array.isArray(res.data.categories) ? res.data.categories.filter(function (v) { return !!LOOKING_FOR_LABELS[v]; }) : [];
    var done = res.data.completed_at || null;
    var isPublic = res.data.is_public === true;
    if (box) {
      box.innerHTML = buildBoardCategoryGroups("board-category", true);
      wireBoardCategoryGroups(box, "board-category");
      setBoardCategoryValues(box, "board-category", cats);
    }
    if (note) note.textContent = isPublic ? "" : "This campaign is private, so it is not listed on the Mission Board. Make it public in the Invite section above to list it.";
    if (saveBtn) {
      saveBtn.disabled = false;
      saveBtn.onclick = async function () {
        var values = box ? boardCategoryValues(box, "board-category") : [];
        var r = await db.from("campaigns").update({ categories: values }).eq("id", currentCampaign.id);
        if (r.error) {
          if (note) note.textContent = "Could not save the listing. Only the campaign owner can change it.";
          return;
        }
        if (note) note.textContent = "Listing saved.";
      };
    }
    if (completeBtn) {
      completeBtn.disabled = false;
      completeBtn.textContent = done ? "Reopen campaign" : "Mark campaign complete";
      completeBtn.onclick = async function () {
        // The Phase 4 guard trigger blocks direct completed_at writes,
        // so mark it complete through the RPC. Before the Phase 4
        // migration the RPC does not exist yet; fall back to the direct
        // update the old code used.
        var r = await db.rpc("set_campaign_complete", { p_campaign_id: currentCampaign.id, p_complete: !done });
        if (r.error) {
          r = await db.from("campaigns").update({ completed_at: done ? null : new Date().toISOString() }).eq("id", currentCampaign.id);
        }
        if (r.error) {
          if (completeNote) completeNote.textContent = "Could not save. Only the campaign owner can change this.";
          return;
        }
        // A campaign was just marked complete (or reopened): check
        // for the "first campaign completed" achievement.
        await noteAchievements();
        await loadCampaigns();
      };
    }
    if (completeNote) completeNote.textContent = done ? "Completed on " + new Date(done).toLocaleDateString() + "." : "Mark it complete when the story ends. Players can rate it once it is complete.";
  }

  // ---------- tabs ----------

  var TAB_LOADERS = {
    home: loadHomeOverview,
    mission: loadMissionBoard,
    board: loadMessages,
    log: loadLogEntries,
    state: loadState,
    characters: loadCharacters,
    companions: loadCompanions,
    quests: loadQuests,
    npcs: loadNpcs,
    dice: loadRolls,
    battle: loadCombatants,
    maps: loadMaps,
    music: renderMusicTab,
    campaigns: loadCampaigns,
    story: loadStories,
    settings: loadSettings
  };

  // Settings tabs (fix-batch #40): seven folder tabs grouping the
  // fourteen sections. Display is the default; the last tab is
  // remembered per device in localStorage as hub-settings-tab.
  var SETTINGS_TABS = ["display", "audio", "controls", "table", "story", "help", "account"];
  function readSettingsTabPref() {
    var saved = null;
    try { saved = window.localStorage.getItem("hub-settings-tab"); } catch (e) {}
    return SETTINGS_TABS.indexOf(saved) !== -1 ? saved : "display";
  }
  function showSettingsTab(name) {
    if (SETTINGS_TABS.indexOf(name) === -1) name = "display";
    var panel = $("tab-settings");
    if (!panel) return;
    panel.querySelectorAll(".settings-tab").forEach(function (btn) {
      var on = btn.dataset.settingsTab === name;
      btn.classList.toggle("active", on);
      btn.setAttribute("aria-selected", on ? "true" : "false");
    });
    panel.querySelectorAll(".settings-group").forEach(function (group) {
      group.classList.toggle("hidden", group.dataset.settingsGroup !== name);
    });
    try { window.localStorage.setItem("hub-settings-tab", name); } catch (e) {}
  }

  // Settings has no list to load, but the Background test card is
  // DM/owner only, so its visibility is set when the page opens,
  // and the Account line shows who is signed in.
  function loadSettings() {
    showSettingsTab(readSettingsTabPref());
    showDiceDesign();
    loadBackgroundTestSection();
    renderSettingsRoleLine();
    refreshPushDevices();
    refreshAiKeySection();
    loadAiChatHours();
    loadAiUsage();
    var saveReminderSel = $("story-save-reminder-select");
    if (saveReminderSel) saveReminderSel.value = readStorySaveReminderPref();
    var account = $("settings-account");
    if (account) account.textContent = currentUser ? ("Signed in as " + currentUser.email) : "";
  }

  // Header subtitle (fix-batch #49): the line under The Quest Table
  // names the tab you are on, not the campaign. Home keeps the
  // campaign name, Settings just says Settings, and every other tab
  // shows its own name. An unknown tab falls back to the campaign
  // name. With no tab given, the current tab is read back, so a
  // campaign rename refreshes the subtitle wherever you are.
  var TAB_SUBTITLES = {
    mission: "Mission Board",
    board: "Turn log",
    log: "Campaign Log",
    state: "State",
    characters: "Player characters",
    companions: "Companions",
    quests: "Quest logs",
    npcs: "NPCs",
    dice: "Dice",
    battle: "Battle Tracker",
    maps: "Maps",
    music: "Music",
    campaigns: "Campaigns",
    story: "Story Creator",
    settings: "Settings"
  };
  function updateHeaderSubtitle(tab) {
    if (!tab) {
      try { tab = sessionStorage.getItem("hub-current-tab") || "home"; } catch (e) { tab = "home"; }
    }
    var sub = $("campaign-subtitle");
    if (!sub) return;
    if (tab === "home" || !TAB_SUBTITLES[tab]) {
      sub.textContent = currentCampaign ? currentCampaign.name : "Our shared campaign";
      return;
    }
    sub.textContent = TAB_SUBTITLES[tab];
  }

  function switchTab(name, push) {
    // Leaving the Story Creator editor with unsaved edits asks
    // first (fix-batch #27). The choice runs the switch for real:
    // Save saves and then switches, Leave without saving discards
    // the edits, Stay cancels and keeps editing. Switching to the
    // story tab itself, or with nothing unsaved, goes straight
    // through.
    if (name !== "story" && currentStory && storyDirty) {
      var activePanel = document.querySelector(".tab-panel.active");
      if (activePanel && activePanel.id === "tab-story") {
        storyRequestLeave(function () { switchTab(name, push); });
        return;
      }
    }
    // v319: every tab switch closes the AI Chat popup and drops the
    // aichat-open body class that hides the profile pill and bell.
    // switchTab is the one choke point every switch goes through
    // (tab buttons, Home quick buttons, profile cards, back/forward),
    // and several of those callers never closed the chat — the v307
    // comment said switching tabs closes it, but only some paths did.
    // Done here by id/class, not via closeAiChatPanel(), which lives
    // inside initApp and is out of scope here. The backdrop is hidden
    // too, but only when the chat was actually open: the backdrop is
    // shared with the music panel, and a switch while music is open
    // must not strip it.
    var aiChatPanelEl = document.getElementById("aichat-panel");
    if (aiChatPanelEl && !aiChatPanelEl.classList.contains("hidden")) {
      aiChatPanelEl.classList.add("hidden");
      document.body.classList.remove("aichat-open");
      var aiChatBackdropEl = document.getElementById("menu-backdrop");
      if (aiChatBackdropEl) aiChatBackdropEl.classList.add("hidden");
    } else {
      document.body.classList.remove("aichat-open");
    }
    document.querySelectorAll(".tab-btn").forEach(function (b) {
      b.classList.toggle("active", b.dataset.tab === name);
    });
    document.querySelectorAll(".tab-panel").forEach(function (p) {
      p.classList.toggle("active", p.id === "tab-" + name);
    });
    // Remember the tab within this session, so leaving the app and
    // coming back puts you where you were. sessionStorage is cleared
    // when the tab or app is fully closed, so a full close still
    // starts at home (Home).
    try { sessionStorage.setItem("hub-current-tab", name); } catch (e) {}
    // A tab switch is a step in the browser history, so the back
    // button returns to the previous tab. The initial landing and a
    // back or forward step pass push as false, so they add no entry.
    // Switching to the tab already in the current entry adds none.
    if (push !== false) {
      var current = null;
      try { current = history.state && history.state.tab; } catch (e) {}
      if (current !== name) {
        try { history.pushState({ tab: name }, "", location.href); } catch (e) {}
      }
    }
    if (name === "home") viewedProfileId = null;
    updateHeaderSubtitle(name);
    var loader = TAB_LOADERS[name];
    if (loader) loader();
  }

  // ---------- Story Creator ----------

  // The Story Creator writes adventures as fields (see
  // DM-STORY-CREATOR-DESIGN.md). Scalar must-have fields live as
  // columns on the stories table; repeatable lists live in the
  // `fields` jsonb column; per-field visibility lives in
  // `visibility`; the six-element check lives in `checklist`.
  // The stories table is owner-only (authenticated users only), so a
  // signed-out reader sees the sign-in note and a missing table
  // shows the setup note instead of crashing. Level and party-size
  // inputs are validated in the editor: the table rejects levels
  // outside 1-20, a lowest level above the highest, and a party
  // size below 1, so the save never sends those.
  var STORY_SCALAR_FIELDS = [
    { key: "title", label: "Title", type: "text", group: "basics" },
    { key: "premise", label: "One-sentence premise", type: "textarea", group: "basics", hint: "Something happening + someone wants something + a complication." },
    { key: "blurb", label: "Player-facing description", type: "textarea", group: "basics", hint: "What players read before playing. No spoilers." },
    { key: "level_min", label: "Lowest level", type: "number", group: "basics", min: 1, max: 20 },
    { key: "level_max", label: "Highest level", type: "number", group: "basics", min: 1, max: 20 },
    { key: "party_size", label: "Party size", type: "number", group: "basics", min: 1 },
    { key: "start_level", label: "Starting level", type: "number", group: "basics", min: 1, max: 20 },
    { key: "setting", label: "Setting / world", type: "text", group: "basics" },
    { key: "tone", label: "Tone and genre", type: "text", group: "basics", hint: "For example heroic, gritty, horror, comedic, mystery." },
    { key: "length", label: "Estimated length", type: "select", group: "basics", options: [["", "No length picked yet"], ["One-shot", "One-shot"], ["Short campaign", "Short campaign"], ["Long campaign", "Long campaign"], ["Epic", "Epic"]], hint: "How long the adventure runs. The AI draft scales to this length." },
    { key: "structure", label: "Structure", type: "select", group: "basics", options: [["", "No structure picked yet"], ["five-room", "Five-room dungeon"], ["three-act", "Three-act"], ["node-based", "Node-based"], ["lazy-dm", "Lazy DM"], ["dmg-2024", "2024 DMG"]] },
    { key: "status", label: "Status", type: "select", group: "basics", options: [["draft", "Draft"], ["ready", "Ready to run"]] },
    { key: "hook", label: "Hook", type: "textarea", group: "story" },
    { key: "hook_alt", label: "Alternative hook", type: "textarea", group: "story", hint: "In case the party refuses the first hook." },
    { key: "players_know", label: "What the players know at the start", type: "textarea", group: "story" },
    { key: "dm_background", label: "DM-only background (what really happened)", type: "textarea", group: "story" },
    { key: "villain_name", label: "Antagonist name", type: "text", group: "story" },
    { key: "villain_goal", label: "Antagonist goal", type: "textarea", group: "story" },
    { key: "villain_plan", label: "Antagonist plan", type: "textarea", group: "story" },
    { key: "villain_motive", label: "Antagonist motivation", type: "textarea", group: "story" },
    { key: "stakes", label: "Stakes", type: "textarea", group: "story" },
    { key: "failure_condition", label: "Failure condition", type: "textarea", group: "story", hint: "What happens if the party walks away or fails." },
    { key: "climax", label: "Climax", type: "textarea", group: "story", hint: "Where, who, and what decision or fight resolves the central conflict." },
    { key: "rewards", label: "Rewards", type: "textarea", group: "payoff", hint: "Treasure, gold, magic items with rarity." },
    { key: "progression", label: "Progression", type: "textarea", group: "payoff", hint: "XP or milestone levelling points." }
  ];

  var STORY_GROUPS = [
    { key: "basics", title: "Basics" },
    { key: "story", title: "The story" },
    { key: "payoff", title: "Payoff" }
  ];

  // Fields that default to player-facing. Everything else defaults
  // to DM-only.
  var STORY_PLAYER_FIELDS = { blurb: true, hook: true, hook_alt: true, players_know: true };

  // Repeatable lists, stored as arrays of objects in the `fields`
  // jsonb column. List items carry no visibility flag of their own:
  // the sub-field decides it (a location's read-aloud text is
  // player-facing by design, its description is DM-only).
  var STORY_LIST_DEFS = {
    locations: { title: "Locations / scenes", singular: "location", fields: [
      { key: "name", label: "Name", type: "text" },
      { key: "description", label: "Description", type: "textarea", hint: "What can be discovered or done here." },
      { key: "readaloud", label: "Read-aloud text", type: "textarea", hint: "2-4 sentences, read when the party arrives." },
      { key: "trigger", label: "Read-aloud trigger", type: "text", hint: "When to read it, for example when the party enters." },
      { key: "map_id", label: "Map", type: "map" },
      { key: "map_section", label: "Section on the map", type: "section" }
    ]},
    npcs: { title: "NPCs", singular: "NPC", fields: [
      { key: "name", label: "Name", type: "text" },
      { key: "role", label: "Role", type: "text" },
      { key: "description", label: "Appearance and personality", type: "textarea" },
      { key: "portrait", label: "Portrait", type: "image" },
      { key: "wants", label: "What they want", type: "textarea" },
      { key: "knows", label: "What they know", type: "textarea" }
    ]},
    encounters: { title: "Encounters", singular: "encounter", fields: [
      { key: "type", label: "Type", type: "select", options: [["", "—"], ["combat", "Combat"], ["social", "Social"], ["exploration", "Exploration"], ["puzzle", "Puzzle"]] },
      { key: "objective", label: "Objective", type: "textarea" },
      { key: "creatures", label: "Creatures", type: "text", hint: "For example 3 goblins, 1 bugbear." },
      { key: "image", label: "Image", type: "image" },
      { key: "cr", label: "CR", type: "text" },
      { key: "terrain", label: "Terrain and tactics", type: "textarea" }
    ]},
    secrets: { title: "Secrets and clues", singular: "secret or clue", fields: [
      { key: "text", label: "Secret or clue", type: "textarea" },
      { key: "conclusion", label: "What conclusion it supports", type: "text" },
      { key: "found", label: "How it can be found", type: "text" }
    ]},
    quests: { title: "Quests / objectives", singular: "quest", fields: [
      { key: "giver", label: "Giver", type: "text" },
      { key: "goal", label: "Goal", type: "textarea" },
      { key: "completion", label: "Completion condition", type: "textarea", hint: "In testable terms, for example the party recovers the idol and returns it." },
      { key: "reward", label: "Reward", type: "text" }
    ]},
    endings: { title: "Endings", singular: "ending", fields: [
      { key: "kind", label: "Kind", type: "select", options: [["", "—"], ["victory", "Victory"], ["negotiation", "Negotiation"], ["retreat", "Retreat"], ["tragic", "Tragic"], ["compromise", "Compromise"]] },
      { key: "text", label: "Ending", type: "textarea" }
    ]}
  };

  var storyList = [];
  var currentStory = null;
  var storyMaps = [];
  var storyMapMarkersCache = {};
  var storyMapsLoaded = false;

  // Story Creator save safety (fix-batch #27): dirty means the
  // open story has edits since the last save. The reminder timer
  // only runs while the editor is open and dirty; the leave guard
  // holds the navigation until the DM picks Save, Leave without
  // saving, or Stay. storySaveBtnIndex is which Save button was
  // tapped, so the Saved flip lands on that button.
  var storyDirty = false;
  var storyReminderTimer = null;
  var storySaveBtnIndex = 0;
  var storyLeavePending = null;

  // Stage 2 (AI drafting) state. The AI panel inputs and the
  // uncertain list live here so a re-render of the editor does not
  // wipe them. storyAiNote is the panel status line, shown until
  // the next AI action replaces it.
  var storyAiUncertain = [];
  var storyAiNote = "";
  var storyAiNoteIsError = false;
  var storyAiDraftInputs = { premise: "", villain: "", setting: "" };
  var storyAiImportText = "";
  var storyAiFallbackPrompt = "";
  var storyAiFallbackKind = "";
  var storyChecklistEvidence = {};

  // Story Creator tabs (fix-batch #45): seven tabs over the groups
  // the editor already has. Basics is the scalar Basics group plus
  // the cover. Story is the story scalars plus Payoff. Places &
  // people is Locations plus NPCs. Secrets & quests is Secrets
  // plus Quests. Encounters and Endings keep their own tab, and
  // the Adventure check is the last tab. The AI panel stays above
  // the tabs, always visible, and every group still renders on
  // every pass, hidden ones included, so the AI and the form
  // collector see all fields. The choice lives in localStorage so
  // a re-render (AI fill, save, image upload) puts you back on
  // the tab you were on.
  var STORY_TABS = [
    { key: "basics", title: "Basics" },
    { key: "story", title: "Story" },
    { key: "places", title: "Places & people" },
    { key: "encounters", title: "Encounters" },
    { key: "secrets", title: "Secrets & quests" },
    { key: "endings", title: "Endings" },
    { key: "checklist", title: "Checklist" }
  ];
  var storyActiveTab = readStoryTabPref();
  function readStoryTabPref() {
    var saved = null;
    try { saved = window.localStorage.getItem("hub-story-tab"); } catch (e) {}
    var ok = false;
    STORY_TABS.forEach(function (t) { if (t.key === saved) ok = true; });
    return ok ? saved : "basics";
  }
  function showStoryTab(name) {
    var ok = false;
    STORY_TABS.forEach(function (t) { if (t.key === name) ok = true; });
    if (!ok) name = "basics";
    storyActiveTab = name;
    try { window.localStorage.setItem("hub-story-tab", name); } catch (e) {}
    var editor = $("story-editor");
    if (!editor) return;
    editor.querySelectorAll("[data-story-tab]").forEach(function (btn) {
      var on = btn.getAttribute("data-story-tab") === name;
      btn.classList.toggle("active", on);
      btn.setAttribute("aria-selected", on ? "true" : "false");
    });
    editor.querySelectorAll("[data-story-tab-panel]").forEach(function (panel) {
      panel.classList.toggle("hidden", panel.getAttribute("data-story-tab-panel") !== name);
    });
  }
  function storyScalarGroupHtml(groupKey) {
    var g = null;
    STORY_GROUPS.forEach(function (gg) { if (gg.key === groupKey) g = gg; });
    if (!g) return "";
    var html = '<h3>' + g.title + '</h3><div class="card">';
    STORY_SCALAR_FIELDS.forEach(function (f) {
      if (f.group !== g.key) return;
      html += storyScalarFieldHtml(f, currentStory);
    });
    html += '</div>';
    return html;
  }

  function blankStory() {
    return {
      id: null, title: "", premise: "", blurb: "",
      level_min: null, level_max: null, party_size: null, start_level: null,
      setting: "", tone: "", length: "", hook: "", hook_alt: "",
      players_know: "", dm_background: "", villain_name: "", villain_goal: "",
      villain_plan: "", villain_motive: "", stakes: "", failure_condition: "",
      climax: "", rewards: "", progression: "", structure: "", status: "draft",
      fields: { locations: [], npcs: [], encounters: [], secrets: [], quests: [], endings: [] },
      visibility: {}, checklist: {}
    };
  }

  async function refreshStoryListData() {
    if (!currentUser) return;
    var res = await db.from("stories").select("*").eq("owner_id", currentUser.id).order("updated_at", { ascending: false });
    if (!res.error && res.data) storyList = res.data;
  }

  async function loadStories() {
    var list = $("story-list");
    var editor = $("story-editor");
    if (!list) return;
    closeStoryHelp();
    if (editor) editor.innerHTML = "";
    if (list) list.classList.remove("hidden");
    var newBtn = $("story-new-btn");
    if (newBtn) {
      newBtn.classList.remove("hidden");
      newBtn.onclick = async function () { if (!(await ensureProfileForCreate("story"))) return; openStoryEditor(blankStory()); };
    }
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    if (!currentUser) {
      list.innerHTML = '<p class="empty">Sign in to write stories.</p>';
      return;
    }
    var res = await db.from("stories").select("*").eq("owner_id", currentUser.id).order("updated_at", { ascending: false });
    if (res.error) {
      // The migration has not run yet: the table does not exist.
      // Say so plainly instead of crashing.
      var msg = String((res.error && res.error.message) || "");
      if (res.error.code === "42P01" || msg.indexOf("does not exist") !== -1 || msg.indexOf("relation") !== -1) {
        list.innerHTML = '<p class="empty">Stories are not set up yet. The story-creator migration has not been run in the database.</p>';
      } else {
        list.innerHTML = '<p class="error">Could not load stories.</p>';
      }
      return;
    }
    storyList = res.data || [];
    renderStoryList();
  }

  function renderStoryList() {
    var list = $("story-list");
    if (!list) return;
    // A started campaign keeps its own copy of the story (the
    // snapshot, Stages 3 and 4). Snapshots are the framework the
    // campaign AI reads; they are not stories to edit, so the list
    // shows only stories with no source story.
    var visible = storyList.filter(function (s) { return !s.source_story_id; });
    if (!visible.length) {
      list.innerHTML = '<p class="empty">No stories yet. Start a new one below.</p>';
      return;
    }
    list.innerHTML = visible.map(function (s) {
      var meta = (s.status === "ready" ? "Ready to run" : "Draft") + (s.updated_at ? " · Updated " + escapeHtml(fmtTime(s.updated_at)) : "");
      if (s.campaign_id) meta += " · Started as a campaign";
      if (s.shared) meta += " · Shared on the Mission Board";
      var cover = storyPublicImageUrl((s.fields && s.fields.cover_image) || "");
      return '<div class="card">' +
        (cover ? '<img class="story-list-cover" src="' + escapeHtml(cover) + '" alt="" onerror="this.style.display=\'none\'">' : "") +
        '<p class="title">' + escapeHtml(s.title || "Untitled story") + '</p>' +
        '<p class="meta">' + meta + '</p>' +
        '<div class="actions"><button type="button" data-story-open="' + s.id + '">Open</button><button type="button" data-story-start="' + s.id + '">Start as a campaign</button></div></div>';
    }).join("");
    list.querySelectorAll("[data-story-open]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var found = null;
        storyList.forEach(function (s) { if (s.id === btn.dataset.storyOpen) found = s; });
        if (found) openStoryEditor(found);
      });
    });
    // Fix-batch #31: start from the card, without opening the
    // editor. The story is already saved, so the button goes
    // straight to the same start review the editor button opens.
    list.querySelectorAll("[data-story-start]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var found = null;
        storyList.forEach(function (s) { if (s.id === btn.dataset.storyStart) found = s; });
        if (found) storyOpenStart(found);
      });
    });
  }

  // Maps for the location picker come from every campaign the DM is
  // a member of, not just the current one: a story is not tied to a
  // campaign until it starts, and the world map lives in the couples
  // campaign even when another campaign is current.
  async function loadStoryMaps() {
    if (storyMapsLoaded) return;
    storyMapsLoaded = true;
    var ids = myCampaigns.map(function (c) { return c.id; });
    if (!ids.length && currentCampaign) ids = [currentCampaign.id];
    storyMaps = [];
    if (ids.length) {
      var res = await db.from("maps").select("id,name,image_url,campaign_id,created_at").in("campaign_id", ids).order("created_at");
      if (!res.error) {
        var names = {};
        myCampaigns.forEach(function (c) { names[c.id] = c.name; });
        var allMaps = (res.data || []).map(function (m) {
          return { id: m.id, name: m.name, image_url: m.image_url, campaign_id: m.campaign_id, campaign_name: names[m.campaign_id] || "", created_at: m.created_at };
        });
        // One entry per world (v324, Nathan): a world map lives in
        // a row per campaign, so Valenor showed up twice — once
        // with just the couples-table markers, once with those
        // plus Dragon's. A world is one place on the table, so
        // its rows merge into a single picker entry whose markers
        // are the union of every row for that world (see
        // loadStoryMapMarkers). Canonical row is the current
        // campaign's, else the newest; a location saved against
        // an older row keeps working because storyMapById resolves
        // any of the merged ids to this entry, and its section is
        // a region id, which is the same on every row of a world.
        storyMaps = [];
        var byWorld = {};
        allMaps.forEach(function (m) {
          var wid = storyWorldMapId(m);
          if (!wid) { storyMaps.push(m); return; }
          var cur = byWorld[wid];
          if (!cur) { byWorld[wid] = m; m.source_map_ids = [m.id]; storyMaps.push(m); return; }
          cur.source_map_ids.push(m.id);
          var curIsCurrent = currentCampaign && String(cur.campaign_id) === String(currentCampaign.id);
          var mIsCurrent = currentCampaign && String(m.campaign_id) === String(currentCampaign.id);
          if ((mIsCurrent && !curIsCurrent) || (!mIsCurrent && !curIsCurrent && String(m.created_at || "") > String(cur.created_at || ""))) {
            var idx = storyMaps.indexOf(cur);
            m.source_map_ids = cur.source_map_ids;
            if (idx !== -1) storyMaps[idx] = m;
            byWorld[wid] = m;
          }
        });
      }
    }
    // The eight worlds are always pickable in the location picker
    // (v288), even before any of them has a map row in a campaign:
    // a world with no real row yet gets a virtual entry
    // ("world:<id>") that the picker can show, preview, and pick
    // regions on. Picking one materializes it into a real map row
    // (see the [data-story-map] change handler); a story saved
    // before that still resolves at start (see
    // resolveVirtualWorldMapsInStory).
    WORLD_MAPS.forEach(function (w) {
      var hasReal = storyMaps.some(function (m) { return storyWorldMapId(m) === w.id; });
      if (!hasReal) storyMaps.push({ id: "world:" + w.id, name: w.name + " (world map)", image_url: w.file, campaign_id: "", campaign_name: "", virtual_world: w.id });
    });
  }

  async function loadStoryMapMarkers(mapId) {
    if (!mapId) return [];
    if (String(mapId).indexOf("world:") === 0) return [];
    // A merged world entry (v324) draws its markers from every
    // campaign row for that world, so the preview shows the places
    // the table has explored in every story, not just one. Same
    // place in two rows is one dot: deduped by name, visited if
    // visited on any row, the canonical row's copy kept.
    var entry = storyMapById(mapId);
    var key = entry ? entry.id : mapId;
    if (storyMapMarkersCache[key]) return storyMapMarkersCache[key];
    var ids = (entry && entry.source_map_ids) ? entry.source_map_ids : [mapId];
    var res = await db.from("map_markers").select("id,label,x,y,kind,visited,map_id").in("map_id", ids).order("label");
    var rows = (!res.error && res.data) ? res.data : [];
    rows.sort(function (a, b) {
      var aCanon = String(a.map_id) === String(key) ? 0 : 1;
      var bCanon = String(b.map_id) === String(key) ? 0 : 1;
      if (aCanon !== bCanon) return aCanon - bCanon;
      return String(a.label || "").localeCompare(String(b.label || ""));
    });
    var seen = {};
    var merged = [];
    rows.forEach(function (r) {
      var k = normName(r.label);
      if (seen[k]) { if (r.visited) seen[k].visited = true; return; }
      seen[k] = r;
      merged.push(r);
    });
    storyMapMarkersCache[key] = merged;
    return merged;
  }

  // The eight worlds (v285). Valenor is the original live map
  // (assets/world-map.jpg); the other seven are the Drive variants,
  // optimized to WebP under assets/world-maps/. A world's file is
  // its identity: a maps row whose image_url is one of these files
  // IS that world's map, and a story's world pick is the world's id,
  // stored in the story's fields.world_map (no new table column).
  var WORLD_MAPS = [
    { id: "valenor", name: "Valenor", file: "assets/world-map.jpg", blurb: "The original Quest Table world." },
    { id: "aethoria", name: "Aethoria", file: "assets/world-maps/aethoria.webp", blurb: "Floating sky-isles and a great tree." },
    { id: "thalindor", name: "Thalindor", file: "assets/world-maps/thalindor.webp", blurb: "Clean top-down read, desert in the west." },
    { id: "pyravane", name: "Pyravane", file: "assets/world-maps/pyravane.webp", blurb: "A huge volcano and a black void rift." },
    { id: "sylvaris", name: "Sylvaris", file: "assets/world-maps/sylvaris.webp", blurb: "Jungle-dominant, red-canyon desert." },
    { id: "caelumere", name: "Caelumere", file: "assets/world-maps/caelumere.webp", blurb: "A big central lake and snowy southern isles." },
    { id: "kharadune", name: "Kharadune", file: "assets/world-maps/kharadune.webp", blurb: "A vast eastern desert, frontier feel." },
    { id: "isilmere", name: "Isilmere", file: "assets/world-maps/isilmere.webp", blurb: "Island-heavy, western archipelago." }
  ];
  function worldMapById(id) {
    var found = null;
    WORLD_MAPS.forEach(function (w) { if (w.id === id) found = w; });
    return found || WORLD_MAPS[0];
  }
  function worldMapByFile(url) {
    var found = null;
    if (url) WORLD_MAPS.forEach(function (w) { if (String(url).indexOf(w.file) !== -1) found = w; });
    return found;
  }
  function storyWorldMapId(map) {
    var w = map && worldMapByFile(map.image_url);
    return w ? w.id : null;
  }
  function storyWorldMapName(story) {
    var id = (story && story.fields && story.fields.world_map) || "valenor";
    return worldMapById(id).name;
  }

  function storyIsWorldMap(map) {
    return !!map && !!map.image_url && !!worldMapByFile(map.image_url);
  }
  // Resolve a map id to its Story Creator entry (v324): a world
  // entry merges several campaign rows, so an id saved against an
  // older row (or the canonical row) both resolve to the one entry.
  function storyMapById(id) {
    var found = null;
    storyMaps.forEach(function (m) {
      if (String(m.id) === String(id)) found = m;
      else if (m.source_map_ids && m.source_map_ids.some(function (s) { return String(s) === String(id); })) found = m;
    });
    return found;
  }

  async function openStoryEditor(story) {
    storyClearDirty();
    currentStory = JSON.parse(JSON.stringify(story));
    if (!currentStory.fields) currentStory.fields = {};
    Object.keys(STORY_LIST_DEFS).forEach(function (k) {
      if (!Array.isArray(currentStory.fields[k])) currentStory.fields[k] = [];
    });
    if (!currentStory.visibility) currentStory.visibility = {};
    if (!currentStory.checklist) currentStory.checklist = {};
    // The world pick lives in fields; older stories have none,
    // and they stay on Valenor, the world they already play on.
    if (!WORLD_MAPS.some(function (w) { return w.id === currentStory.fields.world_map; })) currentStory.fields.world_map = "valenor";
    var list = $("story-list");
    var newBtn = $("story-new-btn");
    if (list) list.classList.add("hidden");
    if (newBtn) newBtn.classList.add("hidden");
    await loadStoryMaps();
    await loadAiConnection();
    // Warm the marker cache for every map already linked from a
    // location, so the editor renders with previews in place.
    // Virtual world picks ("world:<id>") have no markers yet;
    // they get a real row when picked, so skip the lookup.
    var locs = currentStory.fields.locations || [];
    for (var i = 0; i < locs.length; i++) {
      if (locs[i].map_id && String(locs[i].map_id).indexOf("world:") !== 0) await loadStoryMapMarkers(locs[i].map_id);
    }
    renderStoryEditor();
  }

  // Field help (hub todo #28): one short plain-language explanation
  // per Story Creator field, shown in a small bubble from the "?"
  // button next to the field label. Scalar fields are keyed by
  // field key, list sub-fields by "list.field", checklist items by
  // "check.key", and the visibility dropdown by "visibility".
  var STORY_FIELD_HELP = {
    title: "The name of the adventure. Players see it on the Mission Board if you share the story, so pick something that sounds like an adventure they would want to play.",
    premise: "The whole adventure in one sentence. Something is happening, someone wants something, and a complication stands in the way.",
    blurb: "The short description players read before they play. It sells the adventure, so keep it inviting and leave out every spoiler.",
    cover_image: "The picture on the story's board card and in your story list. It is player-facing, so it should sell the adventure without giving away a twist.",
    level_min: "The lowest character level this adventure is built for. Fights and rewards are balanced for a party at this level and up.",
    level_max: "The highest character level this adventure is built for. A party above this level will find the fights too easy.",
    party_size: "How many player characters the adventure expects. Most parties are 3 to 5 players.",
    start_level: "The level the party should be when the adventure begins. The opening encounters are built for this level.",
    setting: "Where the adventure takes place. A town, a region, a dungeon, or a whole world, in a few words.",
    world_map: "The world this adventure plays in. Valenor is the original world every existing story plays on. When the story starts as a campaign, the campaign opens with this world map; campaigns already running keep the world they have.",
    tone: "How the adventure feels to play. Heroic, gritty, horror, comedic, mystery, or a mix of your own.",
    length: "How long the adventure runs. Pick one-shot, short campaign, long campaign, or epic; the AI draft scales the adventure to the length you pick. A length typed in before the picker existed is kept as-is until you change it.",
    structure: "The shape the adventure is built around. Five-room dungeon is five linked scenes. Three-act is setup, confrontation, and resolution. Node-based lets the party tackle connected locations in any order. Lazy DM is light prep built on secrets and clues. 2024 DMG follows the structure guidance in the 2024 Dungeon Master's Guide.",
    status: "Draft means you are still writing it. Ready to run means it is finished and can be started as a campaign.",
    hook: "The opening moment that pulls the party into the adventure. A cry for help, a strange discovery, a job offer, or a threat they cannot ignore.",
    hook_alt: "A backup hook in case the party refuses the first one. A second reason to get involved that leads to the same adventure.",
    players_know: "What the player characters already know when the adventure starts. Common knowledge, rumors, and anything they were told before play begins.",
    dm_background: "What really happened, for your eyes only. The truth behind the mystery and anything the players must not know yet.",
    villain_name: "The name of the main antagonist. The person or creature driving the trouble in the adventure.",
    villain_goal: "What the antagonist wants to achieve. A clear goal makes their actions make sense.",
    villain_plan: "How the antagonist intends to get what they want. The steps they are already taking, and what they will do next.",
    villain_motive: "Why the antagonist wants it. The reason behind the goal is what makes them more than a monster to fight.",
    stakes: "What is lost if the party fails. A town, a life, a secret, or something bigger. Stakes are what make the players care.",
    failure_condition: "What happens if the party walks away or fails. The adventure does not have to end, but the world should change because they did not act.",
    climax: "The final confrontation. Where it happens, who is there, and what decision or fight resolves the central conflict.",
    rewards: "What the party earns. Treasure, gold, and magic items, with a rarity for the items.",
    progression: "How the party levels up. XP from fights and challenges, or milestone levelling at set story points.",
    visibility: "Who can see this field. Player-facing fields show up in what the players read. DM-only fields stay hidden and are only for you.",
    "locations.name": "The name of this place. Use the name the players will hear.",
    "locations.description": "What can be discovered or done here. The details you need to run the scene, for your eyes only.",
    "locations.readaloud": "The words you read out loud when the party arrives. Two to four sentences that set the scene.",
    "locations.trigger": "When to read the read-aloud text. For example, when the party enters the room or opens the door.",
    "locations.map_id": "Importing a story does not choose a map or section for you. Pick a map yourself, or upload one, then pick the section below.",
    "locations.map_section": "Which part of the linked map this location is. Importing does not pick this either: choose a named marker or a region on the world map yourself.",
    "npcs.name": "The name of this character.",
    "npcs.role": "What this character does in the adventure. A shopkeeper, a quest giver, a suspect, a rival, and so on.",
    "npcs.description": "What they look like and how they act. Enough to play them at the table.",
    "npcs.wants": "What this character wants. It drives what they do and what they will ask the party for.",
    "npcs.knows": "What this character knows. Facts, rumors, or secrets they can share, or lie about.",
    "encounters.type": "What kind of encounter this is. Combat is a fight, social is talking, exploration is discovering, and puzzle is solving.",
    "encounters.objective": "What the party needs to do here. Win the fight, convince the guard, find the hidden door, and so on.",
    "encounters.creatures": "What the party faces. For example, 3 goblins and 1 bugbear.",
    "encounters.cr": "Challenge Rating. A number that says how dangerous a creature is. A CR 2 creature is a fair fight for a level 2 party.",
    "encounters.terrain": "The lay of the land and how the fight plays out. Cover, high ground, hazards, and the tactics the creatures use.",
    "secrets.text": "A secret or a clue the party can find. One fact that points toward the truth.",
    "secrets.conclusion": "What this secret or clue proves. The conclusion the party should be able to reach from it.",
    "secrets.found": "How the party can find it. A search, a conversation, a hidden compartment, and so on.",
    "quests.giver": "Who gives the party this quest.",
    "quests.goal": "What the party has to do.",
    "quests.completion": "How you know the quest is done. Write it so it can be checked, like the party recovers the idol and returns it.",
    "quests.reward": "What the party gets for finishing the quest.",
    "endings.kind": "What kind of ending this is. Victory, negotiation, retreat, tragic, or compromise.",
    "endings.text": "How this ending plays out. Describe what happens if the adventure ends this way.",
    "check.three_leads": "Three separate ways for the party to find the adventure. If one lead fails, the other two still get them there.",
    "check.twists": "A twist in the middle and a twist at the end. The first suspect is never the whole story.",
    "check.real_choice": "A choice where something real is lost either way. The party has to give something up to get something.",
    "check.win_and_lose": "A way to win without fighting, and a way to lose without dying. Losing should cost the party, not end the game.",
    "check.npcs_want_and_lie": "One NPC who wants something different from the party, and one who will lie for a good reason.",
    "check.consequence": "Something that carries forward after the adventure ends. A debt, a rival, a promise, or a changed world."
  };

  // One bubble at a time. It closes on a tap outside it, on the X,
  // on the same "?" again, on Escape, or on any scroll. The bubble
  // is a single element on the body, so re-rendering the editor
  // never leaves a stale copy behind.
  var storyHelpPop = null;
  var storyHelpOpenKey = null;
  function storyHelpBtnHtml(key) {
    if (!STORY_FIELD_HELP[key]) return "";
    return '<button type="button" class="story-help-btn" data-story-help="' + key + '" aria-label="What is this field?">?</button>';
  }
  function closeStoryHelp() {
    if (storyHelpPop) storyHelpPop.classList.add("hidden");
    storyHelpOpenKey = null;
  }
  function toggleStoryHelp(btn, key) {
    var text = STORY_FIELD_HELP[key];
    if (!text) return;
    if (storyHelpOpenKey === key && storyHelpPop && !storyHelpPop.classList.contains("hidden")) { closeStoryHelp(); return; }
    if (!storyHelpPop) {
      storyHelpPop = document.createElement("div");
      storyHelpPop.className = "story-help-pop hidden";
      storyHelpPop.innerHTML = '<button type="button" class="story-help-close" aria-label="Close help">×</button><p></p>';
      document.body.appendChild(storyHelpPop);
      storyHelpPop.querySelector(".story-help-close").addEventListener("click", function (e) { e.stopPropagation(); closeStoryHelp(); });
    }
    storyHelpPop.querySelector("p").textContent = text;
    storyHelpPop.classList.remove("hidden");
    storyHelpOpenKey = key;
    var r = btn.getBoundingClientRect();
    var w = Math.min(320, window.innerWidth - 24);
    storyHelpPop.style.width = w + "px";
    var left = Math.min(Math.max(12, r.left), window.innerWidth - w - 12);
    storyHelpPop.style.left = left + "px";
    storyHelpPop.style.top = (r.bottom + 8) + "px";
    var h = storyHelpPop.offsetHeight;
    if (r.bottom + 8 + h > window.innerHeight - 8) {
      var top = r.top - h - 8;
      if (top >= 8) storyHelpPop.style.top = top + "px";
    }
  }
  document.addEventListener("click", function (e) {
    if (!storyHelpPop || storyHelpPop.classList.contains("hidden")) return;
    if (storyHelpPop.contains(e.target)) return;
    if (e.target && e.target.closest && e.target.closest("[data-story-help]")) return;
    closeStoryHelp();
  });
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") closeStoryHelp();
  });
  window.addEventListener("scroll", function () { closeStoryHelp(); }, true);

  function storyVisibilitySelectHtml(fieldKey, current) {
    var vis = current || (STORY_PLAYER_FIELDS[fieldKey] ? "player" : "dm");
    return '<select id="story-vis-' + fieldKey + '" aria-label="Who can see this field">' +
      '<option value="player"' + (vis === "player" ? " selected" : "") + '>Player-facing</option>' +
      '<option value="dm"' + (vis !== "player" ? " selected" : "") + '>DM-only</option></select>';
  }

  function storyScalarFieldHtml(f, s) {
    var val = s[f.key];
    if (val === null || val === undefined) val = "";
    var vis = (s.visibility && s.visibility[f.key]) || null;
    var html = '<div class="story-field-head">' +
      '<span class="story-field-head-label"><label for="story-f-' + f.key + '">' + f.label + '</label>' + storyHelpBtnHtml(f.key) + '</span>' +
      '<span class="story-field-head-vis">' + storyVisibilitySelectHtml(f.key, vis) + storyHelpBtnHtml("visibility") + '</span></div>';
    if (f.type === "textarea") {
      html += '<textarea id="story-f-' + f.key + '" rows="3">' + escapeHtml(val) + '</textarea>';
    } else if (f.type === "select") {
      var opts = f.options.slice();
      // A stored value from before the options existed (a free-text
      // length like "6+ sessions") stays selectable, so opening and
      // saving the story does not silently replace it with the first
      // option. (v257, length picker.)
      if (val !== "" && !opts.some(function (o) { return String(o[0]) === String(val); })) {
        opts.unshift([val, val]);
      }
      html += '<select id="story-f-' + f.key + '">' + opts.map(function (o) {
        return '<option value="' + escapeHtml(o[0]) + '"' + (String(val) === String(o[0]) ? " selected" : "") + '>' + escapeHtml(o[1]) + '</option>';
      }).join("") + '</select>';
    } else if (f.type === "number") {
      var attrs = 'min="' + (f.min !== undefined ? f.min : 1) + '"' + (f.max !== undefined ? ' max="' + f.max + '"' : "");
      html += '<input type="number" id="story-f-' + f.key + '" value="' + escapeHtml(val) + '" ' + attrs + '>';
    } else {
      html += '<input type="text" id="story-f-' + f.key + '" value="' + escapeHtml(val) + '" autocomplete="off">';
    }
    if (f.hint) html += '<p class="hint">' + f.hint + '</p>';
    return html;
  }

  // The 14 named regions of the world map (fix-batch #21). x and y
  // are percent positions of each region name on the regions
  // overlay image, measured from the overlay itself. A region is
  // picked as a location's section with the value "region:<slug>".
  var STORY_WORLD_REGIONS = [
    { id: "region:frost-isle", label: "Frost Isle", x: 26.7, y: 5.5 },
    { id: "region:the-frostpeaks", label: "The Frostpeaks", x: 48.5, y: 9.4 },
    { id: "region:cinder-isle", label: "Cinder Isle", x: 93.6, y: 16.7 },
    { id: "region:the-westwood", label: "The Westwood", x: 18.3, y: 33.0 },
    { id: "region:stillwater-lake", label: "Stillwater Lake", x: 52.0, y: 31.6 },
    { id: "region:the-amethyst-grove", label: "The Amethyst Grove", x: 39.4, y: 42.6 },
    { id: "region:the-dragons-spine", label: "The Dragon's Spine", x: 61.9, y: 47.0 },
    { id: "region:the-east-isle", label: "The East Isle", x: 88.0, y: 45.1 },
    { id: "region:the-west-isles", label: "The West Isles", x: 7.1, y: 47.1 },
    { id: "region:the-ember-wastes", label: "The Ember Wastes", x: 81.0, y: 51.9 },
    { id: "region:the-shattered-bay", label: "The Shattered Bay", x: 28.1, y: 56.9 },
    { id: "region:mirror-lake", label: "Mirror Lake", x: 53.5, y: 67.0 },
    { id: "region:the-verdant-wilds", label: "The Verdant Wilds", x: 45.0, y: 83.2 },
    { id: "region:the-south-isle", label: "The South Isle", x: 53.4, y: 93.3 }
  ];

  // Region coordinates per world (v285). The 14 names reuse across
  // worlds, but the positions do not: each map was measured from
  // its own image, so the same region id points at the right place
  // on each world. Three worlds differ from the 14: Pyravane adds
  // The Hollow Rift (its black void rift), Caelumere adds The
  // Ashen Scar (its grey blighted land), and Kharadune swaps The
  // Frostpeaks for The Pale Hills (its north is low hills, not
  // great peaks). Valenor keeps STORY_WORLD_REGIONS as-is.
  function worldRegions(list) {
    return list.map(function (r) { return { id: r[0], label: r[1], x: r[2], y: r[3] }; });
  }
  var WORLD_MAP_REGIONS = {
    valenor: STORY_WORLD_REGIONS,
    aethoria: worldRegions([
      ["region:frost-isle", "Frost Isle", 18, 8], ["region:the-frostpeaks", "The Frostpeaks", 52, 11],
      ["region:cinder-isle", "Cinder Isle", 92, 14], ["region:the-westwood", "The Westwood", 22, 42],
      ["region:stillwater-lake", "Stillwater Lake", 56, 56], ["region:the-amethyst-grove", "The Amethyst Grove", 28, 30],
      ["region:the-dragons-spine", "The Dragon's Spine", 38, 50], ["region:the-east-isle", "The East Isle", 90, 35],
      ["region:the-west-isles", "The West Isles", 10, 78], ["region:the-ember-wastes", "The Ember Wastes", 72, 48],
      ["region:the-shattered-bay", "The Shattered Bay", 18, 68], ["region:mirror-lake", "Mirror Lake", 66, 82],
      ["region:the-verdant-wilds", "The Verdant Wilds", 55, 78], ["region:the-south-isle", "The South Isle", 70, 90]
    ]),
    thalindor: worldRegions([
      ["region:frost-isle", "Frost Isle", 11, 11], ["region:the-frostpeaks", "The Frostpeaks", 55, 12],
      ["region:cinder-isle", "Cinder Isle", 91, 13], ["region:the-westwood", "The Westwood", 28, 24],
      ["region:stillwater-lake", "Stillwater Lake", 58, 58], ["region:the-amethyst-grove", "The Amethyst Grove", 50, 33],
      ["region:the-dragons-spine", "The Dragon's Spine", 72, 47], ["region:the-east-isle", "The East Isle", 89, 55],
      ["region:the-west-isles", "The West Isles", 12, 80], ["region:the-ember-wastes", "The Ember Wastes", 24, 52],
      ["region:the-shattered-bay", "The Shattered Bay", 16, 68], ["region:mirror-lake", "Mirror Lake", 41, 71],
      ["region:the-verdant-wilds", "The Verdant Wilds", 55, 78], ["region:the-south-isle", "The South Isle", 88, 82]
    ]),
    pyravane: worldRegions([
      ["region:frost-isle", "Frost Isle", 7, 10], ["region:the-frostpeaks", "The Frostpeaks", 38, 12],
      ["region:cinder-isle", "Cinder Isle", 92, 11], ["region:the-westwood", "The Westwood", 30, 22],
      ["region:stillwater-lake", "Stillwater Lake", 38, 55], ["region:the-amethyst-grove", "The Amethyst Grove", 62, 33],
      ["region:the-dragons-spine", "The Dragon's Spine", 55, 55], ["region:the-east-isle", "The East Isle", 90, 47],
      ["region:the-west-isles", "The West Isles", 8, 83], ["region:the-ember-wastes", "The Ember Wastes", 12, 45],
      ["region:the-shattered-bay", "The Shattered Bay", 6, 68], ["region:mirror-lake", "Mirror Lake", 70, 80],
      ["region:the-verdant-wilds", "The Verdant Wilds", 30, 75], ["region:the-south-isle", "The South Isle", 89, 78],
      ["region:the-hollow-rift", "The Hollow Rift", 76, 40]
    ]),
    sylvaris: worldRegions([
      ["region:frost-isle", "Frost Isle", 8, 10], ["region:the-frostpeaks", "The Frostpeaks", 45, 9],
      ["region:cinder-isle", "Cinder Isle", 92, 11], ["region:the-westwood", "The Westwood", 30, 17],
      ["region:stillwater-lake", "Stillwater Lake", 44, 56], ["region:the-amethyst-grove", "The Amethyst Grove", 72, 28],
      ["region:the-dragons-spine", "The Dragon's Spine", 55, 32], ["region:the-east-isle", "The East Isle", 90, 48],
      ["region:the-west-isles", "The West Isles", 9, 80], ["region:the-ember-wastes", "The Ember Wastes", 62, 36],
      ["region:the-shattered-bay", "The Shattered Bay", 45, 72], ["region:mirror-lake", "Mirror Lake", 27, 48],
      ["region:the-verdant-wilds", "The Verdant Wilds", 62, 78], ["region:the-south-isle", "The South Isle", 88, 80]
    ]),
    caelumere: worldRegions([
      ["region:frost-isle", "Frost Isle", 10, 10], ["region:the-frostpeaks", "The Frostpeaks", 52, 8],
      ["region:cinder-isle", "Cinder Isle", 91, 11], ["region:the-westwood", "The Westwood", 38, 16],
      ["region:stillwater-lake", "Stillwater Lake", 48, 50], ["region:the-amethyst-grove", "The Amethyst Grove", 66, 28],
      ["region:the-dragons-spine", "The Dragon's Spine", 32, 42], ["region:the-east-isle", "The East Isle", 88, 38],
      ["region:the-west-isles", "The West Isles", 8, 68], ["region:the-ember-wastes", "The Ember Wastes", 38, 36],
      ["region:the-shattered-bay", "The Shattered Bay", 30, 72], ["region:mirror-lake", "Mirror Lake", 20, 28],
      ["region:the-verdant-wilds", "The Verdant Wilds", 55, 68], ["region:the-south-isle", "The South Isle", 86, 72],
      ["region:the-ashen-scar", "The Ashen Scar", 66, 42]
    ]),
    kharadune: worldRegions([
      ["region:frost-isle", "Frost Isle", 9, 10], ["region:the-pale-hills", "The Pale Hills", 55, 9],
      ["region:cinder-isle", "Cinder Isle", 92, 11], ["region:the-westwood", "The Westwood", 12, 26],
      ["region:stillwater-lake", "Stillwater Lake", 46, 84], ["region:the-amethyst-grove", "The Amethyst Grove", 12, 43],
      ["region:the-dragons-spine", "The Dragon's Spine", 38, 38], ["region:the-east-isle", "The East Isle", 91, 43],
      ["region:the-west-isles", "The West Isles", 9, 85], ["region:the-ember-wastes", "The Ember Wastes", 70, 45],
      ["region:the-shattered-bay", "The Shattered Bay", 12, 72], ["region:mirror-lake", "Mirror Lake", 40, 52],
      ["region:the-verdant-wilds", "The Verdant Wilds", 55, 75], ["region:the-south-isle", "The South Isle", 88, 80]
    ]),
    isilmere: worldRegions([
      ["region:frost-isle", "Frost Isle", 80, 10], ["region:the-frostpeaks", "The Frostpeaks", 45, 10],
      ["region:cinder-isle", "Cinder Isle", 92, 40], ["region:the-westwood", "The Westwood", 35, 20],
      ["region:stillwater-lake", "Stillwater Lake", 57, 36], ["region:the-amethyst-grove", "The Amethyst Grove", 32, 30],
      ["region:the-dragons-spine", "The Dragon's Spine", 72, 38], ["region:the-east-isle", "The East Isle", 84, 72],
      ["region:the-west-isles", "The West Isles", 9, 30], ["region:the-ember-wastes", "The Ember Wastes", 30, 50],
      ["region:the-shattered-bay", "The Shattered Bay", 22, 62], ["region:mirror-lake", "Mirror Lake", 68, 20],
      ["region:the-verdant-wilds", "The Verdant Wilds", 68, 68], ["region:the-south-isle", "The South Isle", 62, 88]
    ])
  };
  // The regions for one map row: that world's own list, Valenor's
  // when the map is not a world map at all.
  function storyWorldRegions(map) {
    var id = storyWorldMapId(map);
    return (id && WORLD_MAP_REGIONS[id]) || STORY_WORLD_REGIONS;
  }
  // Every region id ever used, for labels when a stored section
  // belongs to another world than the map now linked.
  function storyRegionById(id) {
    var found = null;
    Object.keys(WORLD_MAP_REGIONS).forEach(function (k) {
      WORLD_MAP_REGIONS[k].forEach(function (rg) { if (rg.id === id) found = rg; });
    });
    return found;
  }
  // Options for a world picker select. `selected` defaults to
  // Valenor, the world every existing story already plays on.
  function worldMapOptionsHtml(selected) {
    var sel = selected || "valenor";
    return WORLD_MAPS.map(function (w) {
      return '<option value="' + w.id + '"' + (w.id === sel ? " selected" : "") + '>' + escapeHtml(w.name) + (w.id === "valenor" ? " (the original world)" : "") + ' — ' + escapeHtml(w.blurb) + '</option>';
    }).join("");
  }
  // The world-map picker in the Story Creator (Basics). It lives in
  // fields.world_map, so no table change is needed: saveStory already
  // writes row.fields, and the start snapshot copies fields along.
  function storyWorldMapHtml() {
    var s = currentStory;
    var sel = (s.fields && s.fields.world_map) || "valenor";
    return '<h3>World map</h3><div class="card">' +
      '<span class="story-field-head-label"><label for="story-f-world_map">World map</label>' + storyHelpBtnHtml("world_map") + '</span>' +
      '<select id="story-f-world_map">' + worldMapOptionsHtml(sel) + '</select>' +
      '<p class="hint">The world this adventure plays in. Valenor is the original world. When the story starts as a campaign, the campaign opens with this world map; existing campaigns keep the world they already have.</p>' +
      '<p class="hint">Region names are the same on every world, but each world puts them in its own places — pick a location\'s map and section after choosing the world.</p></div>';
  }
  // Make sure a new campaign opens with the picked world. A
  // campaign that already has a world map keeps it: this never
  // re-points an existing campaign, it only fills the gap for a
  // campaign that has no world map yet. Returns false when the
  // insert fails; the campaign itself is already created, so the
  // caller does not treat that as a failed start — the DM can add
  // the world from the Maps tab instead.
  async function ensureCampaignWorldMap(campaignId, worldId) {
    var w = worldMapById(worldId || "valenor");
    try {
      var res = await db.from("maps").select("id,image_url").eq("campaign_id", campaignId);
      if (!res.error && res.data) {
        var has = false;
        res.data.forEach(function (m) { if (storyIsWorldMap(m)) has = true; });
        if (has) return true;
      }
      var ins = await db.from("maps").insert({ campaign_id: campaignId, name: w.name, image_url: w.file }).select("id").single();
      if (ins.error || !ins.data) return false;
      // A new story on the same table opens on the same world the
      // party already explored: carry its fog and places over.
      await copyTableWorldState(ins.data.id, w.id, campaignId);
      return true;
    } catch (e) { return false; }
  }
  // Map persistence per world + table (v317). Fog, markers and
  // visited places belong to the WORLD on a TABLE, not to one story:
  // a new story on the same table opens on the same ground the party
  // already uncovered, and switching away from a world and back
  // keeps everything. Map rows stay per-campaign in the database, so
  // a fresh row for a world copies the table's existing state for
  // that world from the most-explored row of the same world on
  // another campaign of the same party (most revealed squares wins;
  // the old Frozen Sick row never beats Dragon's newer one). Only
  // revealed cells are copied (unrevealed is the default); markers
  // copy with their visited flags, skipping a label the target
  // already has. Copying is best-effort and never fails a start or
  // a switch: if the source cannot be read (RLS) the new map simply
  // starts covered. Quests are NOT copied: they belong to the story,
  // and each story brings its own.
  async function copyTableWorldState(newMapId, worldId, newCampaignId) {
    if (!newMapId || !worldId || !tableId()) return false;
    try {
      var campRes = await db.from("campaigns").select("id").eq("party_id", tableId());
      if (campRes.error || !campRes.data || !campRes.data.length) return false;
      var campIds = campRes.data.map(function (c) { return c.id; });
      var mapsRes = await db.from("maps").select("id,image_url").in("campaign_id", campIds);
      if (mapsRes.error || !mapsRes.data) return false;
      var sources = mapsRes.data.filter(function (m) {
        return String(m.id) !== String(newMapId) && storyWorldMapId(m) === worldId;
      });
      if (!sources.length) return false;
      var best = null, bestCount = -1;
      for (var i = 0; i < sources.length; i++) {
        var cRes = await db.from("map_cells").select("id").eq("map_id", sources[i].id).eq("revealed", true);
        var n = (!cRes.error && cRes.data) ? cRes.data.length : 0;
        if (n > bestCount) { bestCount = n; best = sources[i]; }
      }
      if (!best) return false;
      var cellsRes = await db.from("map_cells").select("x,y").eq("map_id", best.id).eq("revealed", true);
      if (!cellsRes.error && cellsRes.data) {
        for (var j = 0; j < cellsRes.data.length; j++) {
          await db.from("map_cells").upsert({ campaign_id: newCampaignId, map_id: newMapId, x: cellsRes.data[j].x, y: cellsRes.data[j].y, revealed: true }, { onConflict: "map_id,x,y" });
        }
      }
      var tgtRes = await db.from("map_markers").select("label").eq("map_id", newMapId);
      var have = {};
      if (!tgtRes.error && tgtRes.data) tgtRes.data.forEach(function (m) { have[normName(m.label)] = true; });
      var mkRes = await db.from("map_markers").select("x,y,label,kind,visited,area_map_url").eq("map_id", best.id).order("created_at", { ascending: true });
      var copiedMarkers = 0;
      if (!mkRes.error && mkRes.data) {
        for (var k = 0; k < mkRes.data.length; k++) {
          var mk = mkRes.data[k];
          if (have[normName(mk.label)]) continue;
          var mIns = await db.from("map_markers").insert({ campaign_id: newCampaignId, map_id: newMapId, x: mk.x, y: mk.y, label: mk.label, kind: mk.kind, visited: !!mk.visited, area_map_url: mk.area_map_url || null });
          if (!mIns.error) copiedMarkers++;
        }
      }
      return bestCount > 0 || copiedMarkers > 0;
    } catch (e) { return false; }
  }
  // Resolve virtual world picks ("world:<id>") in a story's
  // locations to real map rows in the new campaign (v288). A
  // location can point at a world the DM picked in the location
  // picker before any campaign existed, so the pick was saved
  // virtual; at start the campaign gets a real row for that world
  // and the location is re-pointed at it. Returns true when any
  // location was re-pointed; the caller writes the changed fields
  // back. Markers and the picked section are untouched: sections
  // are region ids or marker ids, and region ids are per-world,
  // so a section picked on that world stays valid on its row.
  async function resolveVirtualWorldMapsInStory(campaignId, storyObj) {
    if (!campaignId || !storyObj || !storyObj.fields) return false;
    var locs = storyObj.fields.locations || [];
    var worlds = [];
    locs.forEach(function (loc) {
      if (loc && typeof loc.map_id === "string" && loc.map_id.indexOf("world:") === 0) {
        var wid = loc.map_id.slice(6);
        if (worlds.indexOf(wid) === -1) worlds.push(wid);
      }
    });
    if (!worlds.length) return false;
    var changed = false;
    for (var i = 0; i < worlds.length; i++) {
      var w = worldMapById(worlds[i]);
      var rows = await db.from("maps").select("id,image_url").eq("campaign_id", campaignId);
      var realId = null;
      if (!rows.error && rows.data) rows.data.forEach(function (m) { if (storyWorldMapId(m) === w.id) realId = m.id; });
      if (!realId) {
        var ins = await db.from("maps").insert({ campaign_id: campaignId, name: w.name, image_url: w.file }).select("id").single();
        if (!ins.error && ins.data) {
          realId = ins.data.id;
          await copyTableWorldState(realId, w.id, campaignId);
        }
      }
      if (!realId) continue;
      locs.forEach(function (loc) {
        if (loc && loc.map_id === "world:" + w.id) { loc.map_id = realId; changed = true; }
      });
    }
    return changed;
  }
  // The world picker in a start review. `story` is the story (or
  // shared story) being started; its saved pick is the default,
  // Valenor when it has none.
  function storyStartWorldPickerHtml(story) {
    var sel = (story && story.fields && story.fields.world_map) || "valenor";
    return '<p><label>World map <select id="story-start-world_map">' + worldMapOptionsHtml(sel) + '</select></label></p>' +
      '<p class="hint">The new campaign opens with this world map. It does not change any campaign already running.</p>';
  }

  function storySectionOptionsHtml(mapId, selected) {
    var html = '<option value="">No section picked</option>';
    var map = storyMapById(mapId);
    if (map && storyIsWorldMap(map)) {
      html += '<option value="__regions__"' + (selected === "__regions__" ? " selected" : "") + '>Regions (whole map)</option>';
      html += '<optgroup label="Regions">';
      var regions = storyWorldRegions(map);
      regions.forEach(function (rg) {
        html += '<option value="' + rg.id + '"' + (selected === rg.id ? " selected" : "") + '>' + escapeHtml(rg.label) + '</option>';
      });
      // A section picked on another world keeps its name in the
      // list, so opening the story does not silently wipe it when
      // the DM switches the location to a world without that region.
      if (selected && selected.indexOf("region:") === 0 && !regions.some(function (rg) { return rg.id === selected; })) {
        var other = storyRegionById(selected);
        if (other) html += '<option value="' + other.id + '" selected>' + escapeHtml(other.label) + ' (another world)</option>';
      }
      html += '</optgroup>';
    }
    var markers = (map && storyMapMarkersCache[map.id]) || [];
    markers.forEach(function (mk) {
      html += '<option value="' + mk.id + '"' + (String(selected) === String(mk.id) ? " selected" : "") + '>' + escapeHtml(mk.label || "Unnamed marker") + '</option>';
    });
    return html;
  }

  function storyListFieldHtml(key, idx, f, row) {
    var value = row[f.key];
    if (value === null || value === undefined) value = "";
    var html = '<span style="display:flex;align-items:center;gap:6px;"><label style="margin:0;">' + f.label + '</label>' + storyHelpBtnHtml(key + "." + f.key) + '</span>';
    if (f.type === "textarea") {
      html += '<textarea data-f="' + f.key + '" rows="2">' + escapeHtml(value) + '</textarea>';
    } else if (f.type === "select") {
      html += '<select data-f="' + f.key + '">' + f.options.map(function (o) {
        return '<option value="' + escapeHtml(o[0]) + '"' + (String(value) === String(o[0]) ? " selected" : "") + '>' + escapeHtml(o[1]) + '</option>';
      }).join("") + '</select>';
    } else if (f.type === "map") {
      // Worlds first, as their own group, so all eight are
      // visible in the picker (v288) instead of only the worlds
      // that already have a map row in a campaign; your own
      // uploaded/area maps follow in a second group.
      var worldOpts = "";
      var ownOpts = "";
      storyMaps.forEach(function (m) {
        var wid = storyWorldMapId(m);
        var label = wid ? (wid === "valenor" ? "Valenor — Quest Table map" : worldMapById(wid).name + " (world map)") : (m.name + (m.campaign_name ? " (" + m.campaign_name + ")" : ""));
        // A location saved against an older row of a merged world
        // (v324) still counts as this entry being picked, so the
        // picker shows it and the next save re-points it at the
        // canonical row; its region section is the same on any row.
        var isPicked = String(value) === String(m.id) || (m.source_map_ids && m.source_map_ids.some(function (s) { return String(s) === String(value); }));
        var opt = '<option value="' + m.id + '"' + (isPicked ? " selected" : "") + '>' + escapeHtml(label) + '</option>';
        if (wid) worldOpts += opt; else ownOpts += opt;
      });
      html += '<select data-f="map_id" data-story-map>' +
        '<option value="">No map linked</option>' +
        '<optgroup label="World maps">' + worldOpts + '</optgroup>' +
        (ownOpts ? '<optgroup label="Your maps">' + ownOpts + '</optgroup>' : '') +
        '</select>';
      html += '<p class="hint">Pick a world map or one of your maps, then pick the section below. Each world appears once, with the places your table has explored in every story on it. A world you pick is added to your current campaign, so its regions and markers stay with it.</p>';
      // Uploading a map is the primary path in the picker
      // (fix-batch #19): most DMs will use their own map, so the
      // upload sits here, not buried in the Maps tab.
      html += '<span class="row"><label class="story-upload-btn">Upload a map<input type="file" accept="image/*" data-story-map-upload data-list="' + key + '" data-idx="' + idx + '" style="display:none;"></label></span>' +
        '<p class="hint" data-story-map-note data-list="' + key + '" data-idx="' + idx + '"></p>';
    } else if (f.type === "section") {
      html += '<select data-f="map_section" data-story-section>' + storySectionOptionsHtml(row.map_id, value) + '</select>';
      html += '<div class="story-map-preview"></div>';
    } else if (f.type === "image") {
      // The URL lives in a hidden input so the form collector
      // reads it back like any other field; the file input only
      // uploads, it never carries the value itself.
      html += '<input type="hidden" data-f="' + f.key + '" value="' + escapeHtml(value) + '">';
      // NPC portraits live in the public bucket, so the preview
      // URL is built right away. Enemy images live in the private
      // bucket: the preview is drawn without a src, and the signed
      // URL lands on it after the editor renders.
      if (value) {
        if (key === "npcs") html += '<img class="story-img-preview" src="' + escapeHtml(storyPublicImageUrl(value)) + '" alt="" onerror="this.style.display=\'none\'">';
        else html += '<img class="story-img-preview" data-story-private-img="' + escapeHtml(value) + '" alt="" onerror="this.style.display=\'none\'">';
      }
      html += '<span class="row"><label class="story-upload-btn">Upload ' + f.label.toLowerCase() + '<input type="file" accept="image/*" data-story-image-upload data-list="' + key + '" data-idx="' + idx + '" data-field="' + f.key + '" style="display:none;"></label>';
      if (value) html += '<button type="button" data-story-image-remove data-list="' + key + '" data-idx="' + idx + '" data-field="' + f.key + '">Remove image</button>';
      html += '</span><p class="hint" data-story-image-note data-list="' + key + '" data-idx="' + idx + '" data-field="' + f.key + '"></p>';
    } else {
      html += '<input type="text" data-f="' + f.key + '" value="' + escapeHtml(value) + '" autocomplete="off">';
    }
    if (f.hint) html += '<p class="hint">' + f.hint + '</p>';
    return html;
  }

  function storyListSectionHtml(key) {
    var def = STORY_LIST_DEFS[key];
    var rows = (currentStory.fields && currentStory.fields[key]) || [];
    var html = '<h3>' + def.title + '</h3>';
    if (!rows.length) html += '<p class="empty">No ' + def.title.toLowerCase() + ' yet.</p>';
    rows.forEach(function (row, idx) {
      html += '<div class="card story-list-row" data-list="' + key + '" data-idx="' + idx + '">';
      def.fields.forEach(function (f) {
        html += storyListFieldHtml(key, idx, f, row);
      });
      // Locations, people, and quests can be kept off the board
      // when the name itself would spoil the plot. Encounters,
      // secrets, and endings are never shared, so they get none.
      if (key === "locations" || key === "npcs" || key === "quests") {
        html += '<label><input type="checkbox" data-f="hidden"' + ((row.hidden === true || row.hidden === "true") ? " checked" : "") + '> Hide from board</label>';
      }
      html += '<div class="actions"><button type="button" class="small-danger" data-story-remove="' + key + '" data-idx="' + idx + '">Remove this ' + def.singular + '</button></div></div>';
    });
    html += '<div class="row"><button type="button" data-story-add="' + key + '">Add ' + def.singular + '</button></div>';
    return html;
  }

  // The map preview is a reference, not a bare dropdown: the map
  // image is shown with its sections (markers) drawn on it, and the
  // picked section is ringed. Marker positions use the same 48x32
  // grid formula as the main map view. The world map's Regions
  // option swaps in the regions overlay, which already has the 14
  // named regions drawn on it; each name is a tap target that picks
  // that region as the section, and a picked region is ringed the
  // same way a picked marker is. Only the picked marker gets a
  // visible label: clustered markers stack their labels on top of
  // each other so none of them can be read, and every dot still
  // carries its name as a title.
  function storyMapPreviewHtml(map, markers, section) {
    if (!map || !map.image_url) return "";
    var img = map.image_url;
    var dots = "";
    var note = "";
    if (section === "__regions__") {
      // Valenor keeps its baked regions overlay, with the 14 names
      // drawn on it. The other worlds have no overlay: the region
      // buttons sit on the world's own map art, at that world's
      // measured positions.
      var regions = storyWorldRegions(map);
      var isValenor = storyWorldMapId(map) === "valenor";
      if (isValenor) {
        img = "assets/world-map-regions-overlay.jpg";
      } else {
        img = map.image_url;
      }
      dots = regions.map(function (rg) {
        var w = (rg.label.length * 1.3 + 2).toFixed(1);
        var left = Math.min(Math.max(rg.x, w / 2), 100 - w / 2).toFixed(1);
        // Valenor's overlay already has the names drawn on it, so
        // its buttons stay invisible tap targets. The other worlds
        // have no baked labels, so their buttons carry the name as
        // a visible chip, or the DM would see a bare map with
        // nothing to tap.
        return '<button type="button" class="story-region-btn' + (isValenor ? '' : ' story-region-label') + '" data-story-region="' + rg.id + '" title="' + escapeHtml(rg.label) + '" aria-label="Pick region ' + escapeHtml(rg.label) + '" style="left:' + left + '%;top:' + rg.y.toFixed(1) + '%;width:' + w + '%;">' + (isValenor ? '' : escapeHtml(rg.label)) + '</button>';
      }).join("");
      // Hover ring (v290): outlines the region under the mouse
      // without picking it. Tap still picks, which is the phone path.
      dots += '<div class="story-region-ring hidden"></div>';
      note = '<p class="hint">Regions overview: hover a region to outline it, tap a region name to pick it for this location.</p>';
    } else if (section && section.indexOf("region:") === 0) {
      // Same split as above: Valenor rings the region on its
      // overlay, other worlds ring it on their own map art. A
      // region from another world has no position on this map, so
      // the map shows with a note instead of a wrong ring.
      var picked = null;
      storyWorldRegions(map).forEach(function (rg) { if (rg.id === section) picked = rg; });
      if (storyWorldMapId(map) === "valenor") img = "assets/world-map-regions-overlay.jpg";
      else img = map.image_url;
      if (picked) {
        dots = '<div title="' + escapeHtml(picked.label) + '" style="position:absolute;left:' + picked.x.toFixed(1) + '%;top:' + picked.y.toFixed(1) + '%;transform:translate(-50%,-50%);width:26px;height:26px;border-radius:50%;border:3px solid #d8a419;background:rgba(216,164,25,0.25);box-shadow:0 0 0 3px rgba(255,255,255,0.7);"></div>';
        note = '<p class="hint">Region: ' + escapeHtml(picked.label) + '.</p>';
      } else {
        var otherRg = storyRegionById(section);
        note = '<p class="hint">Regions overview: ' + (otherRg ? escapeHtml(otherRg.label) + ' belongs to another world, so it has no place on this map. Pick a region on this world instead.' : 'the named regions of this world map.') + '</p>';
      }
    } else {
      (markers || []).forEach(function (mk) {
        var left = (fineCoord(mk.x) / MAP_COLS * 100).toFixed(2);
        var top = (fineCoord(mk.y) / MAP_ROWS * 100).toFixed(2);
        var selected = section && String(mk.id) === String(section);
        dots += '<div title="' + escapeHtml(mk.label || "") + '" style="position:absolute;left:' + left + '%;top:' + top + '%;transform:translate(-50%,-50%);' +
          (selected
            ? 'width:22px;height:22px;border-radius:50%;border:3px solid #d8a419;background:rgba(216,164,25,0.35);box-shadow:0 0 0 3px rgba(255,255,255,0.7);'
            : 'width:10px;height:10px;border-radius:50%;background:#d8a419;border:2px solid #fff;') + '"></div>';
        if (selected) {
          // The label is centered on the marker; near the left or
          // right edge it would run off the preview (fix-batch
          // #25). Clamp its center the same way the region buttons
          // clamp theirs, so the label stays inside the map.
          var lw = (String(mk.label || "").length * 2.0 + 3).toFixed(1);
          var ll = Math.min(Math.max(parseFloat(left), lw / 2), 100 - lw / 2).toFixed(1);
          dots += '<div style="position:absolute;left:' + ll + '%;top:' + top + '%;transform:translate(-50%,14px);font-size:11px;background:rgba(0,0,0,0.65);color:#fff;padding:1px 5px;border-radius:8px;white-space:nowrap;">' + escapeHtml(mk.label || "") + '</div>';
        }
      });
      // Regions work straight from this map too (v324, Nathan):
      // before this, the regions only appeared after picking one
      // in the section dropdown, so there was nothing to hover.
      // Now every region has an invisible tap target over the map
      // itself — hover it to see its name and outline, tap it to
      // pick it for this location. The dropdown stays as the other
      // way to pick. The buttons are transparent here on every
      // world (unlike the regions overview, where other worlds show
      // name chips), so the markers stay the thing you see.
      if (storyIsWorldMap(map)) {
        storyWorldRegions(map).forEach(function (rg) {
          var w = (rg.label.length * 1.3 + 2).toFixed(1);
          var left = Math.min(Math.max(rg.x, w / 2), 100 - w / 2).toFixed(1);
          dots += '<button type="button" class="story-region-btn" data-story-region="' + rg.id + '" title="' + escapeHtml(rg.label) + '" aria-label="Pick region ' + escapeHtml(rg.label) + '" style="left:' + left + '%;top:' + rg.y.toFixed(1) + '%;width:' + w + '%;">' + '</button>';
        });
        dots += '<div class="story-region-ring hidden"></div>';
        dots += '<div class="story-region-hover-label hidden"></div>';
        note = '<p class="hint">Hover a region on the map to see its name, tap it to pick it for this location. Markers are the places your table has explored.</p>';
      }
    }
    return '<div style="position:relative;width:100%;margin-top:8px;">' +
      '<img src="' + escapeHtml(img) + '" alt="Map preview" style="display:block;width:100%;height:auto;" onerror="this.style.display=\'none\'">' + dots + '</div>' + note;
  }

  // The map image is resolved when the preview renders: a
  // stored upload path needs a signed URL, while a legacy asset
  // path or full URL is used as-is. The preview is skipped if
  // the row picked another map while the URL was resolving.
  async function renderStoryMapPreview(rowEl) {
    var preview = rowEl.querySelector(".story-map-preview");
    if (!preview) return;
    var mapSel = rowEl.querySelector('[data-f="map_id"]');
    var secSel = rowEl.querySelector('[data-f="map_section"]');
    var mapId = mapSel ? mapSel.value : "";
    var section = secSel ? secSel.value : "";
    var map = storyMapById(mapId);
    if (!map) { preview.innerHTML = ""; return; }
    if (!map.image_url) {
      preview.innerHTML = '<p class="hint">This map has no image to preview.</p>';
      return;
    }
    var markers = storyMapMarkersCache[map.id] || [];
    var imgUrl = await storyMapImageUrl(map);
    if (!preview.isConnected) return;
    var stillSel = rowEl.querySelector('[data-f="map_id"]');
    if (!stillSel || String(stillSel.value) !== String(mapId)) return;
    preview.innerHTML = storyMapPreviewHtml({ image_url: imgUrl }, markers, section);
    preview.querySelectorAll("[data-story-region]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var secSel = rowEl.querySelector('[data-f="map_section"]');
        if (!secSel) return;
        secSel.value = btn.getAttribute("data-story-region");
        storyMarkDirty();
        renderStoryMapPreview(rowEl);
      });
      // Hover outlines the region without picking it (mouse only;
      // on a phone the tap above is the pick, and the picked region
      // is ringed in the single-region view). On the plain map
      // view (v324) the hover also shows the region's name, since
      // the plain map has no baked labels; in the regions overview
      // there is no label element and the name is already visible.
      btn.addEventListener("mouseenter", function () {
        var ring = preview.querySelector(".story-region-ring");
        var rg = null;
        storyWorldRegions(map).forEach(function (r) { if (r.id === btn.getAttribute("data-story-region")) rg = r; });
        if (!ring || !rg) return;
        ring.style.left = rg.x.toFixed(1) + "%";
        ring.style.top = rg.y.toFixed(1) + "%";
        ring.classList.remove("hidden");
        var label = preview.querySelector(".story-region-hover-label");
        if (label) {
          var lw = (rg.label.length * 2.0 + 3).toFixed(1);
          label.textContent = rg.label;
          label.style.left = Math.min(Math.max(rg.x, lw / 2), 100 - lw / 2).toFixed(1) + "%";
          label.style.top = rg.y.toFixed(1) + "%";
          label.classList.remove("hidden");
        }
      });
      btn.addEventListener("mouseleave", function () {
        var ring = preview.querySelector(".story-region-ring");
        if (ring) ring.classList.add("hidden");
        var label = preview.querySelector(".story-region-hover-label");
        if (label) label.classList.add("hidden");
      });
    });
  }

  // Image uploads (fix-batch #19 and #29): two Storage buckets
  // hold the images a DM uploads for a story. The public bucket
  // holds the cover photo and NPC portraits, the images the
  // public board shows. The private bucket holds enemy images
  // and maps, which never leave the author's account and are
  // viewed through signed URLs. The file goes up as soon as it
  // is picked, into a folder named with the DM's own account
  // id, under a random filename, and only the object path is
  // stored on the story or the map row, never a full URL. Until
  // the storage migration runs the buckets do not exist, and the
  // upload says so plainly instead of failing silently.
  var STORY_IMAGE_BUCKET = "story-images";
  var STORY_IMAGE_PRIVATE_BUCKET = "story-images-private";
  var STORY_IMAGE_MAX_BYTES = 5 * 1024 * 1024;
  var STORY_IMAGE_TYPES = ["image/jpeg", "image/png", "image/webp", "image/gif"];
  var STORY_IMAGE_EXT_BY_TYPE = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/gif": "gif" };
  function storyImageRandomName(ext) {
    var id = "";
    if (window.crypto && window.crypto.randomUUID) id = window.crypto.randomUUID();
    else {
      // Fallback for browsers without randomUUID: still a UUID
      // shape (8-4-4-4-12 hex), so the board's strict path check
      // accepts it exactly like a real randomUUID.
      var hex = function (n) { var s = ""; for (var i = 0; i < n; i++) s += "0123456789abcdef".charAt(Math.floor(Math.random() * 16)); return s; };
      id = hex(8) + "-" + hex(4) + "-" + hex(4) + "-" + hex(4) + "-" + hex(12);
    }
    return id + "." + ext;
  }
  function storyImageBucketForKind(kind) {
    return (kind === "enemy" || kind === "map") ? STORY_IMAGE_PRIVATE_BUCKET : STORY_IMAGE_BUCKET;
  }
  async function storyUploadImage(file, kind) {
    if (!currentUser) return { error: "Sign in to upload images." };
    if (!file || file.type.indexOf("image/") !== 0 || STORY_IMAGE_TYPES.indexOf(file.type) === -1) {
      return { error: "Pick a JPEG, PNG, WebP, or GIF image." };
    }
    if (file.size > STORY_IMAGE_MAX_BYTES) {
      return { error: "That image is over 5 MB. Pick a smaller one." };
    }
    var bucket = storyImageBucketForKind(kind);
    var path = currentUser.id + "/" + kind + "/" + storyImageRandomName(STORY_IMAGE_EXT_BY_TYPE[file.type] || "jpg");
    var up = await db.storage.from(bucket).upload(path, file, { contentType: file.type, upsert: false });
    if (up.error) {
      var msg = String((up.error && up.error.message) || "");
      if (msg.indexOf("Bucket not found") !== -1 || msg.indexOf("not found") !== -1) {
        return { error: "Image uploads need the database update. Run migrations/story-images-storage.sql in the SQL editor first." };
      }
      return { error: "Could not upload that image. Check the connection and try again." };
    }
    return { path: path, bucket: bucket };
  }
  // The public URL for a stored path in the public bucket. A
  // full URL stored by an older build passes through unchanged.
  function storyPublicImageUrl(path) {
    if (!path) return "";
    if (path.indexOf("http://") === 0 || path.indexOf("https://") === 0) return path;
    var pub = db.storage.from(STORY_IMAGE_BUCKET).getPublicUrl(path);
    return (pub && pub.data && pub.data.publicUrl) || "";
  }
  // A signed URL for a stored path in the private bucket, good
  // for an hour. Signed URLs are cached per path so a re-render
  // does not sign the same file again.
  var storySignedUrlCache = {};
  function storySignedImageUrl(path) {
    if (!path) return Promise.resolve("");
    if (path.indexOf("http://") === 0 || path.indexOf("https://") === 0) return Promise.resolve(path);
    var hit = storySignedUrlCache[path];
    if (hit && hit.expires > Date.now() + 60000) return hit.promise;
    var promise = db.storage.from(STORY_IMAGE_PRIVATE_BUCKET).createSignedUrl(path, 3600).then(function (res) {
      var url = res && res.data && res.data.signedUrl;
      return url || "";
    }).catch(function () { return ""; });
    storySignedUrlCache[path] = { promise: promise, expires: Date.now() + 3300 * 1000 };
    return promise;
  }
  // Fill in every private image preview in a rendered editor:
  // the preview is drawn without a src, and the signed URL lands
  // on it as soon as it is ready.
  function storyResolvePrivateImages(root) {
    if (!root) return;
    root.querySelectorAll("[data-story-private-img]").forEach(function (img) {
      var path = img.getAttribute("data-story-private-img");
      if (!path) return;
      storySignedImageUrl(path).then(function (url) { if (url) img.src = url; });
    });
  }
  // The display URL for a map row. Legacy maps keep their asset
  // path or full URL as-is; a stored path is a private-bucket
  // upload and needs a signed URL.
  function storyMapImageUrl(map) {
    var url = (map && map.image_url) || "";
    if (!url) return Promise.resolve("");
    if (url.indexOf("http://") === 0 || url.indexOf("https://") === 0 || url.indexOf("assets/") === 0 || url.charAt(0) === "/") return Promise.resolve(url);
    return storySignedImageUrl(url);
  }
  function storyMapNameFromFile(name) {
    var base = String(name || "").replace(/\.[^.]*$/, "").replace(/[-_]+/g, " ").trim();
    return base || "Uploaded map";
  }

  // Cover photo (fix-batch #29): the picture on the story's board
  // card and in the story list. It lives in fields.cover_image,
  // so saving never breaks before the storage migration runs.
  // The cover is player-facing by design.
  function storyCoverHtml() {
    var s = currentStory;
    var cover = (s.fields && s.fields.cover_image) || "";
    var html = '<h3>Cover photo</h3><div class="card">' +
      '<span class="story-field-head-label"><span>Cover photo</span>' + storyHelpBtnHtml("cover_image") + '</span>' +
      '<p class="hint">The picture on the story\'s board card. It is player-facing, so pick something that sells the adventure without giving away a twist.</p>';
    if (cover) html += '<img class="story-cover-preview" src="' + escapeHtml(storyPublicImageUrl(cover)) + '" alt="Cover photo" onerror="this.style.display=\'none\'">';
    html += '<span class="row"><label class="story-upload-btn">Upload cover photo<input type="file" accept="image/*" data-story-cover-upload style="display:none;"></label>';
    if (cover) html += '<button type="button" data-story-cover-remove>Remove cover</button>';
    html += '</span><p class="hint" id="story-cover-note"></p></div>';
    return html;
  }

  function renderStoryEditor() {
    var editor = $("story-editor");
    if (!editor || !currentStory) return;
    closeStoryHelp();
    var s = currentStory;
    var html = '<div class="row"><button type="button" id="story-back-btn">← Back to my stories</button></div>';
    html += '<h3>' + escapeHtml(s.title || "Untitled story") + '</h3>';
    html += storyAiPanelHtml();
    html += storySectionSaveHtml();
    html += '<div class="story-tabs" role="tablist">' + STORY_TABS.map(function (t) {
      return '<button type="button" class="story-tab" data-story-tab="' + t.key + '" role="tab">' + t.title + '</button>';
    }).join("") + '</div>';
    html += '<div class="story-page">';
    html += '<div class="story-tab-panel" data-story-tab-panel="basics">';
    html += storyScalarGroupHtml("basics");
    html += storyWorldMapHtml();
    html += storyCoverHtml();
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="story">';
    html += storyScalarGroupHtml("story");
    html += storySectionSaveHtml();
    html += storyScalarGroupHtml("payoff");
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="places">';
    html += storyListSectionHtml("locations");
    html += storySectionSaveHtml();
    html += storyListSectionHtml("npcs");
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="encounters">';
    html += storyListSectionHtml("encounters");
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="secrets">';
    html += storyListSectionHtml("secrets");
    html += storySectionSaveHtml();
    html += storyListSectionHtml("quests");
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="endings">';
    html += storyListSectionHtml("endings");
    html += storySectionSaveHtml();
    html += '</div>';
    html += '<div class="story-tab-panel" data-story-tab-panel="checklist">';
    html += storyChecklistHtml();
    html += '</div>';
    html += '</div>';
    // Fix-batch #30: no per-section Save after the Adventure check.
    // It is the last section, and the bottom Save row right below
    // it already serves that spot, so a second button looked like
    // a duplicate.
    html += '<div class="row"><button type="button" id="story-save-btn" class="story-save-btn">Save story</button>';
    if (s.id) html += '<button type="button" class="small-danger" id="story-delete-btn">Delete story</button>';
    html += '<span class="story-save-status"><label for="story-status-bottom">Status</label><select id="story-status-bottom">' +
      '<option value="draft"' + (s.status !== "ready" ? " selected" : "") + '>Draft</option>' +
      '<option value="ready"' + (s.status === "ready" ? " selected" : "") + '>Ready to run</option></select></span>';
    html += '<button type="button" id="story-start-btn">Start as a campaign</button>';
    html += '</div><p class="hint" id="story-save-note"></p>';
    html += storyShareHtml();
    editor.innerHTML = html;
    // Dirty tracking (fix-batch #27): any edit to a story field
    // marks the open story unsaved. The listener lives on the
    // editor container, so it survives re-renders; the dataset flag
    // keeps it attached once. AI panel inputs are session-only
    // (they are not part of the saved story), so they never mark
    // the story dirty.
    if (!editor.dataset.storyDirtyBound) {
      editor.dataset.storyDirtyBound = "1";
      editor.addEventListener("input", storyEditorDirtyHandler);
      editor.addEventListener("change", storyEditorDirtyHandler);
    }
    // Story Creator tabs: tap a tab to show its groups. The
    // wiring is re-attached on every render, and showStoryTab
    // puts you back on the tab you were on.
    editor.querySelectorAll("[data-story-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () { showStoryTab(btn.getAttribute("data-story-tab")); });
    });
    showStoryTab(storyActiveTab);
    editor.querySelectorAll("[data-story-help]").forEach(function (btn) {
      btn.addEventListener("click", function (e) {
        e.stopPropagation();
        toggleStoryHelp(btn, btn.getAttribute("data-story-help"));
      });
    });
    var backBtn = $("story-back-btn");
    // Leaving the list with unsaved edits asks first (fix-batch
    // #27): Save saves and then goes back, Leave without saving
    // discards the edits, Stay cancels and keeps editing.
    if (backBtn) backBtn.addEventListener("click", function () {
      storyRequestLeave(function () {
        storyClearDirty();
        currentStory = null;
        loadStories();
      });
    });
    // Every section has its own Save button (fix-batch #27). They
    // all save the whole story exactly like the bottom button; the
    // index remembers which one was tapped so the Saved flip lands
    // on that button.
    editor.querySelectorAll(".story-save-btn").forEach(function (btn, idx) {
      btn.addEventListener("click", function () {
        storySaveBtnIndex = idx;
        saveStory();
      });
    });
    // Status is also shown next to the Save button (fix-batch #24),
    // because the Basics field sits at the top of a very long
    // editor. The two selects mirror each other, so changing either
    // updates the story status and the other select at once.
    var statusBottom = $("story-status-bottom");
    var statusTop = $("story-f-status");
    if (statusBottom) statusBottom.addEventListener("change", function () {
      currentStory.status = statusBottom.value;
      if (statusTop) statusTop.value = statusBottom.value;
      storyMarkDirty();
    });
    if (statusTop) statusTop.addEventListener("change", function () {
      currentStory.status = statusTop.value;
      if (statusBottom) statusBottom.value = statusTop.value;
      storyMarkDirty();
    });
    var delBtn = $("story-delete-btn");
    if (delBtn) delBtn.addEventListener("click", deleteStory);
    // Start as a campaign (Stages 3 and 4): the checklist warning,
    // the party pick, the AI check, and the copy-on-start handoff.
    var storyStartBtn = $("story-start-btn");
    if (storyStartBtn) storyStartBtn.addEventListener("click", function () { storyOpenStart(); });
    // Share to the Mission Board (Stage 5): share a finished story,
    // or take it down again.
    var shareBtn = $("story-share-btn");
    if (shareBtn) shareBtn.addEventListener("click", function () { storyShareToggle(false); });
    var unshareBtn = $("story-unshare-btn");
    if (unshareBtn) unshareBtn.addEventListener("click", function () { storyShareToggle(true); });
    // Cover photo upload and removal (fix-batch #29).
    var coverUpload = editor.querySelector("[data-story-cover-upload]");
    if (coverUpload) coverUpload.addEventListener("change", async function () {
      var file = coverUpload.files && coverUpload.files[0];
      if (!file) return;
      var note = $("story-cover-note");
      var res = await storyUploadImage(file, "cover");
      if (res.error) {
        if (note) { note.className = "error"; note.textContent = res.error; }
        coverUpload.value = "";
        return;
      }
      collectStoryForm();
      if (!currentStory.fields) currentStory.fields = {};
      currentStory.fields.cover_image = res.path;
      storyMarkDirty();
      renderStoryEditor();
    });
    var coverRemove = editor.querySelector("[data-story-cover-remove]");
    if (coverRemove) coverRemove.addEventListener("click", function () {
      collectStoryForm();
      if (currentStory.fields) delete currentStory.fields.cover_image;
      storyMarkDirty();
      renderStoryEditor();
    });
    // NPC portrait and enemy image uploads (fix-batch #29).
    editor.querySelectorAll("[data-story-image-upload]").forEach(function (input) {
      input.addEventListener("change", async function () {
        var file = input.files && input.files[0];
        if (!file) return;
        var list = input.dataset.list, idx = parseInt(input.dataset.idx, 10), field = input.dataset.field;
        var kind = list === "npcs" ? "portrait" : "enemy";
        var note = editor.querySelector('[data-story-image-note][data-list="' + list + '"][data-idx="' + idx + '"][data-field="' + field + '"]');
        var res = await storyUploadImage(file, kind);
        if (res.error) {
          if (note) { note.className = "error"; note.textContent = res.error; }
          input.value = "";
          return;
        }
        collectStoryForm();
        if (!currentStory.fields[list] || !currentStory.fields[list][idx]) return;
        currentStory.fields[list][idx][field] = res.path;
        storyMarkDirty();
        renderStoryEditor();
      });
    });
    editor.querySelectorAll("[data-story-image-remove]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        collectStoryForm();
        var list = btn.dataset.list, idx = parseInt(btn.dataset.idx, 10), field = btn.dataset.field;
        if (currentStory.fields[list] && currentStory.fields[list][idx]) currentStory.fields[list][idx][field] = "";
        storyMarkDirty();
        renderStoryEditor();
      });
    });
    // Map uploads (fix-batch #19): the file goes up, a map row is
    // created in the current campaign, and the map is picked for
    // this location at once. The Maps tab shows it like any other
    // map, because it is one.
    editor.querySelectorAll("[data-story-map-upload]").forEach(function (input) {
      input.addEventListener("change", async function () {
        var file = input.files && input.files[0];
        if (!file) return;
        var idx = parseInt(input.dataset.idx, 10);
        var note = editor.querySelector('[data-story-map-note][data-idx="' + idx + '"]');
        var res = await storyUploadImage(file, "map");
        if (res.error) {
          if (note) { note.className = "error"; note.textContent = res.error; }
          input.value = "";
          return;
        }
        var campId = currentCampaign ? currentCampaign.id : (myCampaigns[0] && myCampaigns[0].id);
        if (!campId) {
          if (note) { note.className = "error"; note.textContent = "Open a campaign first, so the map has a campaign to live in."; }
          input.value = "";
          return;
        }
        var name = storyMapNameFromFile(file.name);
        var ins = await db.from("maps").insert({ name: name, image_url: res.path, campaign_id: campId }).select("id").single();
        if (ins.error || !ins.data) {
          if (note) { note.className = "error"; note.textContent = "Could not save the map. Check the connection and try again."; }
          input.value = "";
          return;
        }
        var campName = "";
        myCampaigns.forEach(function (c) { if (c.id === campId) campName = c.name; });
        storyMaps.push({ id: ins.data.id, name: name, image_url: res.path, campaign_id: campId, campaign_name: campName });
        collectStoryForm();
        if (!currentStory.fields.locations || !currentStory.fields.locations[idx]) return;
        currentStory.fields.locations[idx].map_id = ins.data.id;
        storyMarkDirty();
        renderStoryEditor();
      });
    });
    editor.querySelectorAll("[data-story-add]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        collectStoryForm();
        var key = btn.dataset.storyAdd;
        if (!Array.isArray(currentStory.fields[key])) currentStory.fields[key] = [];
        var blank = {};
        STORY_LIST_DEFS[key].fields.forEach(function (f) { blank[f.key] = ""; });
        currentStory.fields[key].push(blank);
        storyMarkDirty();
        renderStoryEditor();
      });
    });
    editor.querySelectorAll("[data-story-remove]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        collectStoryForm();
        var key = btn.dataset.storyRemove;
        var idx = parseInt(btn.dataset.idx, 10);
        if (!isNaN(idx) && currentStory.fields[key]) currentStory.fields[key].splice(idx, 1);
        storyMarkDirty();
        renderStoryEditor();
      });
    });
    editor.querySelectorAll("[data-story-map]").forEach(function (sel) {
      sel.addEventListener("change", async function () {
        collectStoryForm();
        var mapId = sel.value;
        // Picking a world that has no map row yet (v288): add it
        // to the current campaign (or the first campaign) right
        // now, so the location points at a real map row and its
        // regions/markers live somewhere. With no campaign at all
        // the virtual pick stays saved and resolves at start.
        if (mapId && mapId.indexOf("world:") === 0) {
          var rowEl = sel.closest(".story-list-row");
          var idx = rowEl ? parseInt(rowEl.getAttribute("data-idx"), 10) : NaN;
          var w = worldMapById(mapId.slice(6));
          var campId = currentCampaign ? currentCampaign.id : (myCampaigns[0] && myCampaigns[0].id);
          var real = null;
          storyMaps.forEach(function (m) { if (storyWorldMapId(m) === w.id && String(m.id).indexOf("world:") !== 0) real = m; });
          if (!real && campId) {
            var ins = await db.from("maps").insert({ campaign_id: campId, name: w.name, image_url: w.file }).select("id").single();
            if (!ins.error && ins.data) {
              real = { id: ins.data.id, name: w.name, image_url: w.file, campaign_id: campId, campaign_name: "" };
              myCampaigns.forEach(function (c) { if (c.id === campId) real.campaign_name = c.name; });
              storyMaps = storyMaps.filter(function (m) { return m.id !== mapId; });
              storyMaps.push(real);
            }
          }
          if (real && !isNaN(idx) && currentStory.fields.locations && currentStory.fields.locations[idx]) {
            currentStory.fields.locations[idx].map_id = real.id;
            mapId = real.id;
          } else if (!real && campId) {
            var note = rowEl ? rowEl.querySelector("[data-story-map-note]") : null;
            if (note) { note.className = "error"; note.textContent = "Could not add the world map to the campaign. Check the connection and try again."; }
          }
          storyMarkDirty();
        }
        if (mapId) await loadStoryMapMarkers(mapId);
        renderStoryEditor();
      });
    });
    editor.querySelectorAll("[data-story-section]").forEach(function (sel) {
      sel.addEventListener("change", function () {
        var rowEl = sel.closest(".story-list-row");
        if (rowEl) renderStoryMapPreview(rowEl);
      });
    });
    editor.querySelectorAll('.story-list-row[data-list="locations"]').forEach(function (rowEl) {
      renderStoryMapPreview(rowEl);
    });
    // Private image previews (enemy images) are drawn without a
    // src and filled in here, once the editor is on the page.
    storyResolvePrivateImages(editor);
    var draftBtn = $("story-ai-draft-btn");
    if (draftBtn) draftBtn.addEventListener("click", storyAiDraft);
    var parseBtn = $("story-ai-parse-btn");
    if (parseBtn) parseBtn.addEventListener("click", storyAiParse);
    var checkBtn = $("story-ai-check-btn");
    if (checkBtn) checkBtn.addEventListener("click", storyAiChecklist);
    var copyBtn = $("story-ai-copy-btn");
    if (copyBtn) copyBtn.addEventListener("click", storyAiCopyFallback);
    var applyBtn = $("story-ai-apply-btn");
    if (applyBtn) applyBtn.addEventListener("click", storyAiApplyPasted);
    ["story-ai-premise", "story-ai-villain", "story-ai-setting"].forEach(function (id) {
      var el = $(id);
      if (el) el.addEventListener("input", function () {
        if (id === "story-ai-premise") storyAiDraftInputs.premise = el.value;
        if (id === "story-ai-villain") storyAiDraftInputs.villain = el.value;
        if (id === "story-ai-setting") storyAiDraftInputs.setting = el.value;
      });
    });
    var importEl = $("story-ai-import");
    if (importEl) importEl.addEventListener("input", function () { storyAiImportText = importEl.value; });
    var answerEl = $("story-ai-fallback-answer");
    if (answerEl) answerEl.addEventListener("input", function () { storyAiFallbackAnswer = answerEl.value; });
    editor.querySelectorAll("[data-story-check]").forEach(function (cb) {
      cb.addEventListener("change", function () {
        if (currentStory) currentStory.checklist[cb.dataset.storyCheck] = cb.checked;
        storyMarkDirty();
      });
    });
  }

  // Reads the whole editor back into currentStory without saving.
  // Used before any re-render (add/remove row, map change) so typed
  // values are not lost. List rows are only collected while the
  // editor is rendered; otherwise the in-memory lists stay untouched.
  function collectStoryForm() {
    if (!currentStory) return;
    STORY_SCALAR_FIELDS.forEach(function (f) {
      var el = $("story-f-" + f.key);
      if (el) {
        if (f.type === "number") {
          var n = parseInt(el.value, 10);
          currentStory[f.key] = isNaN(n) ? null : n;
        } else {
          currentStory[f.key] = el.value;
        }
      }
      var vis = $("story-vis-" + f.key);
      if (vis) currentStory.visibility[f.key] = vis.value;
    });
    var editor = $("story-editor");
    if (!editor || !editor.querySelector("[data-story-add]")) return;
    // The world pick is not a scalar column, so it is collected
    // here by hand; saveStory writes it out with row.fields.
    var worldSel = $("story-f-world_map");
    if (worldSel) currentStory.fields.world_map = worldSel.value || "valenor";
    STORY_CHECKLIST_DEFS.forEach(function (d) {
      var cb = $("story-check-" + d.key);
      if (cb) currentStory.checklist[d.key] = cb.checked;
    });
    Object.keys(STORY_LIST_DEFS).forEach(function (key) {
      var rows = [];
      editor.querySelectorAll('.story-list-row[data-list="' + key + '"]').forEach(function (rowEl) {
        var row = {};
        rowEl.querySelectorAll("[data-f]").forEach(function (input) {
          row[input.dataset.f] = input.type === "checkbox" ? input.checked : input.value;
        });
        rows.push(row);
      });
      currentStory.fields[key] = rows;
    });
  }

  // The table rejects levels outside 1-20, a lowest level above the
  // highest, and a party size below 1. Check here and say so, rather
  // than letting the save fail with a database error.
  function storyValidateLevels() {
    var s = currentStory;
    var problems = [];
    [["level_min", "Lowest level"], ["level_max", "Highest level"], ["start_level", "Starting level"]].forEach(function (pair) {
      var v = s[pair[0]];
      if (v !== null && v !== undefined && (v < 1 || v > 20)) problems.push(pair[1] + " must be between 1 and 20.");
    });
    if (s.level_min !== null && s.level_min !== undefined && s.level_max !== null && s.level_max !== undefined && s.level_min > s.level_max) {
      problems.push("Lowest level must not be higher than highest level.");
    }
    if (s.party_size !== null && s.party_size !== undefined && s.party_size < 1) {
      problems.push("Party size must be at least 1.");
    }
    return problems;
  }

  async function saveStory() {
    if (!currentStory || !currentUser) return false;
    // A save attempt answers the reminder, so the popup goes away
    // and its timer stops. If the save fails the timer restarts
    // below, because the edits are still unsaved.
    storyHideSaveReminder();
    storyClearReminderTimer();
    collectStoryForm();
    var note = $("story-save-note");
    var problems = storyValidateLevels();
    if (problems.length) {
      if (note) {
        note.className = "error";
        note.textContent = problems.join(" ");
      }
      if (storyDirty) storyStartReminderTimer();
      return false;
    }
    STORY_SCALAR_FIELDS.forEach(function (f) { if (f.type === "select") { var nv = storyNormalizeSelect(f, currentStory[f.key] || ""); currentStory[f.key] = nv === null ? (f.key === "status" ? "draft" : "") : nv; } });
    var row = {};
    STORY_SCALAR_FIELDS.forEach(function (f) { row[f.key] = currentStory[f.key]; });
    row.fields = currentStory.fields;
    row.visibility = currentStory.visibility;
    row.checklist = currentStory.checklist || {};
    // updated_at is maintained by a trigger; setting it here is
    // harmless and keeps the row honest if the trigger ever goes.
    row.updated_at = new Date().toISOString();
    var res;
    if (currentStory.id) {
      res = await db.from("stories").update(row).eq("id", currentStory.id).select("id").single();
    } else {
      row.owner_id = currentUser.id;
      res = await db.from("stories").insert(row).select("id").single();
    }
    if (res.error) {
      if (note) {
        note.className = "error";
        note.textContent = "Could not save this story. Check the connection and try again.";
      }
      if (storyDirty) storyStartReminderTimer();
      return false;
    }
    if (!currentStory.id && res.data) currentStory.id = res.data.id;
    await refreshStoryListData();
    renderStoryEditor();
    storyClearDirty();
    var noteAfter = $("story-save-note");
    if (noteAfter) {
      noteAfter.className = "hint";
      noteAfter.textContent = "Saved.";
    }
    // The Save button itself shows it saved (fix-batch #24): the
    // small note at the bottom is too easy to miss. It flips back
    // to "Save story" after a few seconds; the re-query means a
    // re-render or a move away from the editor makes the timeout a
    // no-op instead of touching a fresh button. With a Save button
    // after every section (fix-batch #27) the flip lands on the
    // button that was tapped, remembered by index.
    var saveBtns = document.querySelectorAll(".story-save-btn");
    var saveBtnAfter = saveBtns[storySaveBtnIndex] || $("story-save-btn");
    if (saveBtnAfter) {
      saveBtnAfter.textContent = "Saved";
      saveBtnAfter.classList.add("story-save-saved");
      setTimeout(function () {
        var btns = document.querySelectorAll(".story-save-btn");
        var b = btns[storySaveBtnIndex] || $("story-save-btn");
        if (b && b.classList.contains("story-save-saved")) {
          b.textContent = "Save story";
          b.classList.remove("story-save-saved");
        }
      }, 3000);
    }
    return true;
  }

  async function deleteStory() {
    if (!currentStory || !currentStory.id) return;
    if (!(await appConfirm("Delete this story? This cannot be undone."))) return;
    var res = await db.from("stories").delete().eq("id", currentStory.id);
    if (res.error) {
      var note = $("story-save-note");
      if (note) {
        note.className = "error";
        note.textContent = "Could not delete this story. Check the connection and try again.";
      }
      return;
    }
    storyClearDirty();
    currentStory = null;
    await loadStories();
  }

  // Share to the Mission Board (Stage 5): the author shares a
  // finished story, and can unpublish it later. The board shows
  // only the player-facing projection, never DM-only background,
  // secrets, or the villain plan. Unpublishing never touches
  // campaigns already running from the story: they have their own
  // copies. Sharing needs the Stage 5 database update; until it
  // runs, the button says so instead of failing silently.
  function storyShareHtml() {
    var s = currentStory;
    var html = '<h3>Share on the Mission Board</h3><div class="card">';
    html += '<p class="hint">The board shows only the player-facing blurb, the cover photo, levels, setting, hook, what the players know, and the quest and location names. DM-only background, secrets, and the villain plan never leave your account. Locations, people, and quests marked Hide from board stay off the board. Campaigns already running from this story keep their own copy if you take it down.</p>';
    if (!s.id) {
      html += '<p class="hint">Save the story first, then you can share it.</p>';
    } else if (s.status !== "ready") {
      html += '<p class="hint">Mark the story Ready to run before sharing it on the Mission Board.</p>';
    } else if (s.shared) {
      html += '<p>This story is shared on the Mission Board.</p><div class="row"><button type="button" id="story-unshare-btn">Remove from the Mission Board</button></div>';
    } else {
      html += '<div class="row"><button type="button" id="story-share-btn">Share to the Mission Board</button></div>';
    }
    html += '<p class="hint" id="story-share-note"></p></div>';
    return html;
  }

  async function storyShareToggle(unshare) {
    if (!currentStory || !currentStory.id || currentStory.status !== "ready") return;
    var note = $("story-share-note");
    // Sharing goes through the share_story function, which checks
    // ownership, the Ready to run status, and the adventure
    // checklist, and sets the flag and its timestamp itself. A
    // trigger blocks direct writes to those columns, so the flag
    // can never be set from here.
    var res = await db.rpc("share_story", { p_id: currentStory.id, p_shared: !unshare });
    if (res.error) {
      if (note) {
        var msg = String((res.error && res.error.message) || "");
        if (res.error.code === "PGRST202" || res.error.code === "42883" || msg.indexOf("Could not find the function") !== -1 || msg.indexOf("does not exist") !== -1) {
          note.className = "error";
          note.textContent = "Sharing needs the database update. Run migrations/stage5-board-sharing.sql in the SQL editor first.";
        } else if (msg.indexOf("Ready to run") !== -1 || msg.indexOf("checklist") !== -1) {
          note.className = "error";
          note.textContent = "Mark the story Ready to run and review its adventure checklist first.";
        } else {
          note.className = "error";
          note.textContent = msg || "Could not share this story. Check the connection and try again.";
        }
      }
      return;
    }
    currentStory.shared = !unshare;
    currentStory.shared_at = unshare ? null : new Date().toISOString();
    await refreshStoryListData();
    renderStoryEditor();
    var noteAfter = $("story-share-note");
    if (noteAfter) {
      noteAfter.className = "hint";
      noteAfter.textContent = unshare ? "Removed from the Mission Board. Campaigns already running from it are not affected." : "Shared on the Mission Board.";
    }
  }

  // ---------- Story Creator save safety (fix-batch #27) ----------
  //
  // A Save button after every section, a reminder that pops up
  // after a while of unsaved editing, and a prompt before leaving
  // the editor with unsaved changes. The reminder interval is a
  // per-device setting in Settings (Off, 2, 5, 10, 15 minutes,
  // default 5), stored in localStorage as
  // hub-story-save-reminder like handedness and theme.

  // One Save button after each editor section. They all save the
  // whole story exactly like the bottom button does.
  function storySectionSaveHtml() {
    return '<div class="row"><button type="button" class="story-save-btn">Save story</button></div>';
  }

  function readStorySaveReminderPref() {
    var saved = null;
    try { saved = window.localStorage.getItem("hub-story-save-reminder"); } catch (e) {}
    if (saved === "off" || saved === "2" || saved === "5" || saved === "10" || saved === "15") return saved;
    return "5";
  }

  function setStorySaveReminderPref(v) {
    if (v !== "off" && v !== "2" && v !== "5" && v !== "10" && v !== "15") return;
    try { window.localStorage.setItem("hub-story-save-reminder", v); } catch (e) {}
    var sel = $("story-save-reminder-select");
    if (sel) sel.value = v;
    storyClearReminderTimer();
    if (storyDirty) storyStartReminderTimer();
  }

  // The delegated listener on the editor container calls this for
  // any edit to a story field. AI panel inputs are session-only,
  // so they are skipped by id and never mark the story dirty.
  // List-row fields carry no id, only data-f, so only an id that
  // starts with story-ai- is skipped; everything else counts.
  function storyEditorDirtyHandler(e) {
    var t = e && e.target;
    if (!t) return;
    if (t.id && t.id.indexOf("story-ai-") === 0) return;
    storyMarkDirty();
  }

  function storyMarkDirty() {
    if (!currentStory) return;
    if (!storyDirty) {
      storyDirty = true;
      storyStartReminderTimer();
    }
  }

  function storyClearDirty() {
    storyDirty = false;
    storyClearReminderTimer();
    storyHideSaveReminder();
  }

  function storyClearReminderTimer() {
    if (storyReminderTimer) {
      clearTimeout(storyReminderTimer);
      storyReminderTimer = null;
    }
  }

  // The timer only runs while the editor is open with unsaved
  // edits. It fires once per dirty stretch; dismissing the popup
  // restarts it for another full interval.
  function storyStartReminderTimer() {
    if (!currentStory || !storyDirty || storyReminderTimer) return;
    var pref = readStorySaveReminderPref();
    if (pref === "off") return;
    var ms = parseInt(pref, 10) * 60000;
    if (!ms) return;
    storyReminderTimer = setTimeout(storyShowSaveReminder, ms);
  }

  function storyShowSaveReminder() {
    storyReminderTimer = null;
    if (!currentStory || !storyDirty) return;
    var modal = $("story-save-reminder-modal");
    if (modal) modal.classList.remove("hidden");
  }

  function storyHideSaveReminder() {
    var modal = $("story-save-reminder-modal");
    if (modal) modal.classList.add("hidden");
  }

  // Leaving the editor with unsaved edits asks first. Save saves
  // and then leaves; Leave without saving discards the edits;
  // Stay cancels and keeps editing. With nothing unsaved, leaving
  // goes straight through.
  function storyRequestLeave(onLeave) {
    if (!currentStory || !storyDirty) {
      onLeave();
      return;
    }
    storyLeavePending = onLeave;
    storyClearReminderTimer();
    storyHideSaveReminder();
    var modal = $("story-leave-modal");
    if (modal) modal.classList.remove("hidden");
  }

  function storyHideLeaveModal() {
    var modal = $("story-leave-modal");
    if (modal) modal.classList.add("hidden");
    storyLeavePending = null;
  }

  // ---------- Story Creator start (Stages 3 and 4) ----------
  //
  // Stage 3: at Start, the six-element adventure check warns about
  // what is missing and nudges toward a fully checked-off list, but
  // it never blocks. Nathan's reason: not every story needs every
  // one of these elements to be interesting and fun.
  //
  // Stage 4: starting a story creates a campaign the DM runs, from
  // a copy of the story, so later edits to the story do not change
  // the running campaign. The copy (the snapshot) is the framework
  // the campaign AI reads, stored in the stories table with
  // source_story_id pointing at the original and campaign_id at the
  // new campaign. It is owner-only and hidden from the story list,
  // so players never read it. When the host has no AI connected, or
  // it is switched off, Start says so plainly, points at Settings,
  // Your AI, and offers the framework as clean text to paste into
  // the DM's own AI. The text never carries the API key.

  var storyStartSnapshot = null;
  var storyStartDmParties = [];
  var storyStartGoText = "Start campaign";
  var storyStartIsDone = false;

  function storyMissingChecklist() {
    if (!currentStory) return [];
    return STORY_CHECKLIST_DEFS.filter(function (d) {
      return !(currentStory.checklist && currentStory.checklist[d.key] === true);
    });
  }

  function storyIsPlayerField(key, s) {
    var vis = (s.visibility && s.visibility[key]) || "";
    if (vis === "player") return true;
    if (vis === "dm" || vis === "revealed") return false;
    return !!STORY_PLAYER_FIELDS[key];
  }

  function storyFrameworkText(s) {
    var lines = [];
    lines.push("Quest Table story framework: " + (s.title || "Untitled story"));
    lines.push("This is the framework for the campaign AI. Sections marked DM-only must never be told to the players directly.");
    function val(key) {
      var v = s[key];
      if (v === null || v === undefined || v === "") return "";
      return String(v);
    }
    function kv(label, value) {
      if (!value) return;
      lines.push(label + ": " + value);
    }
    var levels = "";
    if (s.level_min || s.level_max) levels = "Levels " + (s.level_min || "?") + " to " + (s.level_max || "?");
    if (s.start_level) levels += (levels ? ", " : "") + "starting at level " + s.start_level;
    if (s.party_size) levels += (levels ? ", " : "") + "party of " + s.party_size;
    function section(title, build) {
      var before = lines.length;
      lines.push("");
      lines.push(title);
      build();
      if (lines.length === before + 2) lines.length = before;
    }
    section("The story", function () {
      kv("Premise", val("premise"));
      kv("Setting", val("setting"));
      kv("World", storyWorldMapName(s));
      kv("Tone", val("tone"));
      kv("Length", val("length"));
      kv("Levels", levels);
      kv("Structure", val("structure"));
    });
    section("What the players know", function () {
      STORY_SCALAR_FIELDS.forEach(function (f) {
        if (f.group !== "basics" && f.group !== "story") return;
        if (f.key === "premise" || f.key === "setting" || f.key === "tone" || f.key === "length" || f.key === "structure") return;
        if (!storyIsPlayerField(f.key, s)) return;
        kv(f.label, val(f.key));
      });
      var readAlouds = (s.fields && s.fields.locations) || [];
      readAlouds.forEach(function (loc) {
        if (loc && loc.readaloud) {
          lines.push("Read aloud at " + (loc.name || "a location") + (loc.trigger ? " (" + loc.trigger + ")" : "") + ": " + loc.readaloud);
        }
      });
    });
    section("DM only", function () {
      STORY_SCALAR_FIELDS.forEach(function (f) {
        if (f.group !== "story" && f.group !== "payoff") return;
        if (storyIsPlayerField(f.key, s)) return;
        if (f.key === "title" || f.key === "status") return;
        kv(f.label, val(f.key));
      });
    });
    function listSection(key, title, itemLines) {
      var items = (s.fields && s.fields[key]) || [];
      var shown = items.filter(function (it) {
        if (!it) return false;
        return Object.keys(it).some(function (k) { return it[k] !== "" && it[k] !== null && it[k] !== undefined; });
      });
      if (!shown.length) return;
      lines.push("");
      lines.push(title);
      shown.forEach(function (it, i) {
        // The title is the item's identifying field, so the detail
        // lines below do not repeat it.
        var t = it.name || it.kind || it.type || "";
        if (!t && key === "secrets") t = it.text || "";
        if (!t && key === "quests") t = it.goal || "";
        if (!t && key === "encounters") t = it.objective || "";
        if (t) lines.push((i + 1) + ". " + t);
        itemLines(it);
      });
    }
    listSection("locations", "Locations", function (it) {
      kv("  Description", it.description || "");
      if (it.map_section) lines.push("  Map section: " + it.map_section);
      var mapName = "";
      if (it.map_id) {
        (storyMaps || []).forEach(function (m) { if (m.id === it.map_id) mapName = m.name; });
      }
      if (mapName) lines.push("  Map: " + mapName);
    });
    listSection("npcs", "NPCs", function (it) {
      kv("  Role", it.role || "");
      kv("  Appearance and personality", it.description || "");
      kv("  What they want", it.wants || "");
      kv("  What they know", it.knows || "");
    });
    listSection("encounters", "Encounters", function (it) {
      // The type is the title when there is no name, so it is not
      // printed again here. The objective is the title only when
      // there is no type, so it is printed when the type took it.
      if (it.type) kv("  Objective", it.objective || "");
      kv("  Creatures", it.creatures || "");
      kv("  CR", it.cr || "");
      kv("  Terrain and tactics", it.terrain || "");
    });
    listSection("secrets", "Secrets and clues", function (it) {
      kv("  What conclusion it supports", it.conclusion || "");
      kv("  How it can be found", it.found || "");
    });
    listSection("quests", "Quests", function (it) {
      kv("  Giver", it.giver || "");
      kv("  Completion condition", it.completion || "");
      kv("  Reward", it.reward || "");
    });
    listSection("endings", "Endings", function (it) {
      kv("  Ending", it.text || "");
    });
    lines.push("");
    lines.push("Adventure check");
    STORY_CHECKLIST_DEFS.forEach(function (d) {
      var met = s.checklist && s.checklist[d.key] === true;
      lines.push((met ? "Met: " : "Not yet: ") + d.label);
    });
    return lines.join("\n");
  }

  function storySnapshotRow(orig, campaignId) {
    var row = { owner_id: currentUser.id, source_story_id: orig.id, campaign_id: campaignId };
    STORY_SCALAR_FIELDS.forEach(function (f) { row[f.key] = orig[f.key]; });
    row.fields = JSON.parse(JSON.stringify(orig.fields || {}));
    row.visibility = JSON.parse(JSON.stringify(orig.visibility || {}));
    row.checklist = JSON.parse(JSON.stringify(orig.checklist || {}));
    return row;
  }

  function storyHideStartModal() {
    var modal = $("story-start-modal");
    if (modal) modal.classList.add("hidden");
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("story-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Start campaign"; }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.remove("hidden");
    var title = $("story-start-title");
    if (title) title.textContent = "Start this story";
    storyStartIsDone = false;
    storyStartSnapshot = null;
    sharedStoryStart = null;
    // Cancelling a start cancels the next-campaign pick too, so a
    // later start is not locked to the old party.
    nextCampaignPartyId = null;
  }

  // Open the Start review: save first so the snapshot and the
  // framework text match what the DM sees, then show the checklist
  // warning, the party pick, and the AI status. Nothing starts
  // until the DM confirms.
  // Fix-batch #31: the story list card also starts a campaign,
  // without opening the editor. A story passed in is already
  // saved, so it goes straight to the review; with no story the
  // editor path saves currentStory first, as before.
  async function storyOpenStart(story) {
    var src = story || currentStory;
    if (!src || !currentUser) return;
    if (!story) {
      var ok = await saveStory();
      if (!ok) return;
    }
    storyStartSnapshot = JSON.parse(JSON.stringify(src));
    storyStartIsDone = false;
    var title = $("story-start-title");
    if (title) title.textContent = "Start this story";
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    await loadMyParties();
    await loadAiConnection();
    storyStartDmParties = myParties.filter(function (p) { return p.role === "dm"; });
    var missing = story ? sharedStoryMissingChecklist(story) : storyMissingChecklist();
    storyStartGoText = missing.length ? "Start anyway" : "Start campaign";
    var body = $("story-start-body");
    if (body) {
      var html = "";
      if (missing.length) {
        html += "<p><strong>Missing from the adventure check:</strong></p><ul>" +
          missing.map(function (d) { return "<li>" + escapeHtml(d.label) + "</li>"; }).join("") + "</ul>" +
          "<p>These are only a warning. Not every story needs every one of these to be interesting and fun, but a fully checked-off list makes a stronger start. You can start anyway, or go back and fill in what is missing.</p>";
      }
      if (!storyStartDmParties.length) {
        html += "<p>You need a party first. Make one in Campaign Settings, then start this story for it.</p>";
      } else if (storyStartDmParties.length === 1) {
        html += "<p>Party: " + escapeHtml(storyStartDmParties[0].name || "Party") + "</p>";
      } else {
        html += '<p><label>Party <select id="story-start-party">' +
          storyStartDmParties.map(function (p) { return '<option value="' + escapeHtml(p.id) + '">' + escapeHtml(p.name || "Party") + "</option>"; }).join("") +
          "</select></label></p>";
      }
      // Who can join: same choice as Campaign Settings, Invite.
      // Private is the default. Public means the campaign is listed
      // on the Mission Board; private means only the party can see it.
      html += '<p><label>Who can join <select id="story-start-public">' +
        '<option value="private" selected>Private: only the party can see it, needs the join code</option>' +
        '<option value="public">Public: listed on the Mission Board, anyone with the link can join</option>' +
        '</select></label></p>';
      // The world for the new campaign (v285): the story's pick,
      // Valenor when the story has none.
      html += storyStartWorldPickerHtml(storyStartSnapshot);
      // Your role in this campaign (v257): hosting does not equal
      // DMing. Player is the default: the AI runs the game unless
      // the host picks Dungeon Master.
      html += startRolePickerHtml("story-start-role");
      var hasKey = aiKeyAvailable();
      if (hasKey) {
        html += "<p>Your connected AI will run this campaign from the story framework. Nothing else to set up.</p>";
      } else {
        html += "<p>No AI is connected, or it is switched off. Connect one in Settings, Your AI, and the campaign AI will use it. Or copy the framework below and paste it into your own AI.</p>" +
          '<p><textarea id="story-start-framework" readonly rows="12">' + escapeHtml(storyFrameworkText(storyStartSnapshot)) + "</textarea></p>" +
          '<div class="row"><button type="button" id="story-start-copy-btn">Copy framework</button></div>';
      }
      body.innerHTML = html;
      var copyBtn = $("story-start-copy-btn");
      if (copyBtn) copyBtn.addEventListener("click", function () {
        var ta = $("story-start-framework");
        if (!ta) return;
        ta.focus();
        ta.select();
        try {
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
          else document.execCommand("copy");
        } catch (e) {}
        var n = $("story-start-note");
        if (n) { n.className = "hint"; n.textContent = "Copied."; }
      });
    }
    var goBtn = $("story-start-go-btn");
    if (goBtn) {
      goBtn.disabled = !storyStartDmParties.length;
      goBtn.textContent = storyStartGoText;
    }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.remove("hidden");
    var modal = $("story-start-modal");
    if (modal) modal.classList.remove("hidden");
  }

  // Start the campaign from the snapshot taken when the review
  // opened. The party may have a campaign still going, so the DM
  // picks end or save for it first, the same as starting a
  // campaign from Campaign Settings. The snapshot and the link on
  // the original story are written before the app switches to the
  // new campaign, so a reload on the switch cannot leave a
  // campaign with no framework.
  async function storyDoStart() {
    var goBtn = $("story-start-go-btn");
    var note = $("story-start-note");
    if (!storyStartSnapshot || !currentUser) return;
    var partyId = null;
    var sel = $("story-start-party");
    if (sel) partyId = sel.value;
    else if (storyStartDmParties.length === 1) partyId = storyStartDmParties[0].id;
    if (!partyId) {
      if (note) { note.className = "error"; note.textContent = "Pick a party first."; }
      return;
    }
    if (goBtn) { goBtn.disabled = true; goBtn.textContent = "Starting..."; }
    var party = partyById(partyId);
    var oldAction = null;
    var oldId = party ? party.active_campaign_id : null;
    if (oldId) {
      var oldCampaign = null;
      myCampaigns.forEach(function (c) { if (c.id === oldId) oldCampaign = c; });
      if (oldCampaign && !oldCampaign.completed_at) {
        oldAction = await askPartySwitchChoice(oldCampaign.name);
        if (!oldAction) {
          if (goBtn) { goBtn.disabled = false; goBtn.textContent = storyStartGoText; }
          return;
        }
      }
    }
    var res;
    try {
      res = await db.rpc("create_party_campaign", { p_party_id: partyId, p_name: storyStartSnapshot.title || "Untitled story", p_old_action: oldAction, p_expected_active_id: oldId });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      if (note) { note.className = "error"; note.textContent = "Could not start the campaign: " + (res.error.message || "try again."); }
      if (goBtn) { goBtn.disabled = false; goBtn.textContent = storyStartGoText; }
      return;
    }
    var newCampaignId = res.data;
    // A campaign was just started: check for the "first campaign
    // created" and "first campaign DM'd" achievements.
    await noteAchievements();
    // The world for the new campaign (v285): the pick from the
    // start review, Valenor when it has none. A campaign that
    // already has a world map keeps it.
    var startWorldSel = $("story-start-world_map");
    await ensureCampaignWorldMap(newCampaignId, startWorldSel ? startWorldSel.value : ((storyStartSnapshot.fields && storyStartSnapshot.fields.world_map) || "valenor"));
    // A location picked on a world before any campaign existed
    // was saved virtual ("world:<id>"); re-point it at the real
    // row in this campaign (v288), and carry the fix back to the
    // original story so the next start is already clean.
    var startResolved = await resolveVirtualWorldMapsInStory(newCampaignId, storyStartSnapshot);
    // The host's role in this campaign (v257): Player or Dungeon
    // Master, picked in the start review. Saved before the switch,
    // so the mode derives from the pick, not from ownership.
    setMyRoleChoice(startRoleChoice("story-start-role"), partyId);
    // The public/private choice from the review. A new campaign is
    // private by default, so only a public pick needs a write, and
    // the Owner update policy lets the owner make it.
    var pubSel = $("story-start-public");
    var startIsPublic = pubSel ? pubSel.value === "public" : false;
    var startPublicFailed = false;
    if (startIsPublic) {
      var pubRes = await db.from("campaigns").update({ is_public: true }).eq("id", newCampaignId);
      if (pubRes.error) startPublicFailed = true;
    }
    var snap = storySnapshotRow(storyStartSnapshot, newCampaignId);
    var ins = await db.from("stories").insert(snap).select("id").single();
    if (ins.error) {
      // The campaign already exists, so do not offer to start it
      // again: that would make a second campaign. Land in the new
      // campaign and leave the framework here to paste by hand.
      storyClearDirty();
      setActiveCampaign(newCampaignId);
      await switchCampaignInPlace(newCampaignId);
      storyShowStartFailed(startPublicFailed);
      return;
    }
    await db.from("stories").update(startResolved ? { campaign_id: newCampaignId, fields: storyStartSnapshot.fields } : { campaign_id: newCampaignId }).eq("id", storyStartSnapshot.id);
    storyClearDirty();
    setActiveCampaign(newCampaignId);
    await switchCampaignInPlace(newCampaignId);
    storyShowStartDone(startPublicFailed);
  }

  function storyShowStartDone(publicFailed) {
    var body = $("story-start-body");
    if (body) body.innerHTML = "<p>Started as a campaign. The framework is saved to the campaign, and the campaign AI reads it from there. You are now on the new campaign.</p>" +
      (publicFailed ? "<p>The public setting did not save. Change it in Campaign Settings, under Invite.</p>" : "");
    var title = $("story-start-title");
    if (title) title.textContent = "Campaign started";
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("story-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Done"; }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.add("hidden");
    storyStartIsDone = true;
  }

  // The campaign started but the snapshot did not save. The
  // framework is shown here to copy by hand, since starting again
  // would make a second campaign.
  function storyShowStartFailed(publicFailed) {
    var body = $("story-start-body");
    if (body) {
      body.innerHTML = "<p>The campaign started, but the framework did not save to it. Copy it below and paste it into your AI by hand.</p>" +
        (publicFailed ? "<p>The public setting did not save either. Change it in Campaign Settings, under Invite.</p>" : "") +
        '<p><textarea id="story-start-framework" readonly rows="12">' + escapeHtml(storyFrameworkText(storyStartSnapshot)) + "</textarea></p>" +
        '<div class="row"><button type="button" id="story-start-copy-btn">Copy framework</button></div>';
      var copyBtn = $("story-start-copy-btn");
      if (copyBtn) copyBtn.addEventListener("click", function () {
        var ta = $("story-start-framework");
        if (!ta) return;
        ta.focus();
        ta.select();
        try {
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
          else document.execCommand("copy");
        } catch (e) {}
        var n = $("story-start-note");
        if (n) { n.className = "hint"; n.textContent = "Copied."; }
      });
    }
    var title = $("story-start-title");
    if (title) title.textContent = "Campaign started";
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("story-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Done"; }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.add("hidden");
    storyStartIsDone = true;
  }

  // Next story (v257, renamed Phase B): the party the "Next story" button on a
  // completed campaign's Home page was tapped in. While it is set,
  // the Mission Board start flows (shared story and starter) skip
  // the party picker and start the picked story with this party
  // automatically. Cleared once the campaign starts, or when the
  // start modal is cancelled.
  var nextCampaignPartyId = null;

  // ---------- Starting a campaign from a shared story (Stage 5) ----------
  //
  // A DM on the Mission Board starts a campaign from a shared story
  // the same way Stage 4 starts one from their own story, except
  // the framework copy comes from the database: the board only ever
  // holds the player-facing projection, so the full story is copied
  // by copy_shared_story, which checks the story is still shared
  // and the caller owns the new campaign. The copy is the new DM's
  // own story (source_story_id points at the original), hidden
  // from the story list like every snapshot, and the original is
  // never touched: unpublishing or editing it later does not change
  // the running campaign.

  var sharedStoryStart = null;

  function sharedStoryMissingChecklist(s) {
    if (!s) return [];
    return STORY_CHECKLIST_DEFS.filter(function (d) {
      return !(s.checklist && s.checklist[d.key] === true);
    });
  }

  async function sharedStoryOpenStart(story) {
    if (!story || !currentUser) return;
    sharedStoryStart = story;
    storyStartSnapshot = null;
    storyStartIsDone = false;
    var title = $("story-start-title");
    if (title) title.textContent = "Start this story";
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    await loadMyParties();
    await loadAiConnection();
    storyStartDmParties = myParties.filter(function (p) { return p.role === "dm"; });
    // Next story (v257, renamed Phase B): the party is already fixed, so there is
    // no picker. The picked story starts with this party.
    var nextParty = nextCampaignPartyId && isPartyDm(nextCampaignPartyId) ? partyById(nextCampaignPartyId) : null;
    var missing = sharedStoryMissingChecklist(story);
    storyStartGoText = missing.length ? "Start anyway" : "Start campaign";
    var body = $("story-start-body");
    if (body) {
      var html = "";
      if (missing.length) {
        html += "<p><strong>Missing from the adventure check:</strong></p><ul>" +
          missing.map(function (d) { return "<li>" + escapeHtml(d.label) + "</li>"; }).join("") + "</ul>" +
          "<p>These are only a warning. Not every story needs every one of these to be interesting and fun, but a fully checked-off list makes a stronger start. You can start anyway.</p>";
      }
      if (nextParty) {
        html += "<p>Party: " + escapeHtml(nextParty.name || "Party") + " — starting the next campaign with this party.</p>";
      } else if (!storyStartDmParties.length) {
        html += "<p>You need a party first. Make one in Campaign Settings, then start this story for it.</p>";
      } else if (storyStartDmParties.length === 1) {
        html += "<p>Party: " + escapeHtml(storyStartDmParties[0].name || "Party") + "</p>";
      } else {
        html += '<p><label>Party <select id="story-start-party">' +
          storyStartDmParties.map(function (p) { return '<option value="' + escapeHtml(p.id) + '">' + escapeHtml(p.name || "Party") + "</option>"; }).join("") +
          "</select></label></p>";
      }
      // Your role in this campaign (v257): hosting does not equal
      // DMing. Player is the default: the AI runs the game unless
      // the host picks Dungeon Master.
      html += startRolePickerHtml("story-start-role");
      // The world for the new campaign (v285): the shared story's
      // pick, Valenor when it has none.
      html += storyStartWorldPickerHtml(sharedStoryStart);
      var hasKey = aiKeyAvailable();
      if (hasKey) {
        html += "<p>Your connected AI will run this campaign from the story framework. Nothing else to set up.</p>";
      } else {
        html += "<p>No AI is connected, or it is switched off. Connect one in Settings, Your AI, and the campaign AI will use it. Or start anyway: the framework will be shown here to copy after the campaign starts.</p>";
      }
      body.innerHTML = html;
    }
    var goBtn = $("story-start-go-btn");
    if (goBtn) {
      goBtn.disabled = !nextParty && !storyStartDmParties.length;
      goBtn.textContent = storyStartGoText;
    }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.remove("hidden");
    var modal = $("story-start-modal");
    if (modal) modal.classList.remove("hidden");
  }

  async function sharedStoryDoStart() {
    var goBtn = $("story-start-go-btn");
    var note = $("story-start-note");
    if (!sharedStoryStart || !currentUser) return;
    var partyId = null;
    if (nextCampaignPartyId && isPartyDm(nextCampaignPartyId)) {
      // Next story (v257, renamed Phase B): the party was fixed when the button
      // was tapped on the completed campaign's Home page.
      partyId = nextCampaignPartyId;
    } else {
      var sel = $("story-start-party");
      if (sel) partyId = sel.value;
      else if (storyStartDmParties.length === 1) partyId = storyStartDmParties[0].id;
    }
    if (!partyId) {
      if (note) { note.className = "error"; note.textContent = "Pick a party first."; }
      return;
    }
    if (goBtn) { goBtn.disabled = true; goBtn.textContent = "Starting..."; }
    var party = partyById(partyId);
    var oldAction = null;
    var oldId = party ? party.active_campaign_id : null;
    if (oldId) {
      var oldCampaign = null;
      myCampaigns.forEach(function (c) { if (c.id === oldId) oldCampaign = c; });
      if (oldCampaign && !oldCampaign.completed_at) {
        oldAction = await askPartySwitchChoice(oldCampaign.name);
        if (!oldAction) {
          if (goBtn) { goBtn.disabled = false; goBtn.textContent = storyStartGoText; }
          return;
        }
      }
    }
    var res;
    try {
      res = await db.rpc("create_party_campaign", { p_party_id: partyId, p_name: sharedStoryStart.title || "Untitled story", p_old_action: oldAction, p_expected_active_id: oldId });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      if (note) { note.className = "error"; note.textContent = "Could not start the campaign: " + (res.error.message || "try again."); }
      if (goBtn) { goBtn.disabled = false; goBtn.textContent = storyStartGoText; }
      return;
    }
    var newCampaignId = res.data;
    // A campaign was just started: check for the "first campaign
    // created" and "first campaign DM'd" achievements.
    await noteAchievements();
    // The world for the new campaign (v285): the pick from the
    // start review, Valenor when it has none.
    var sharedStartWorldSel = $("story-start-world_map");
    await ensureCampaignWorldMap(newCampaignId, sharedStartWorldSel ? sharedStartWorldSel.value : ((sharedStoryStart.fields && sharedStoryStart.fields.world_map) || "valenor"));
    // The host's role in this campaign (v257): Player or Dungeon
    // Master, picked in the start review. Saved before the switch,
    // so the mode derives from the pick, not from ownership.
    setMyRoleChoice(startRoleChoice("story-start-role"), partyId);
    // The campaign is started, so the next-campaign pick is done.
    nextCampaignPartyId = null;
    var copy;
    try {
      copy = await db.rpc("copy_shared_story", { p_shared_story_id: sharedStoryStart.id, p_campaign_id: newCampaignId });
    } catch (e) { copy = { error: e }; }
    if (copy.error) {
      // The campaign already exists, so do not offer to start it
      // again. Land in the new campaign; the framework did not
      // copy, so the campaign is running without one for now.
      storyClearDirty();
      setActiveCampaign(newCampaignId);
      await switchCampaignInPlace(newCampaignId);
      var body = $("story-start-body");
      if (body) body.innerHTML = "<p>The campaign started, but the story framework did not copy. The campaign is running without a framework for now.</p>";
      var title = $("story-start-title");
      if (title) title.textContent = "Campaign started";
      if (note) { note.className = "hint"; note.textContent = ""; }
      if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Done"; }
      var cancelBtn = $("story-start-cancel-btn");
      if (cancelBtn) cancelBtn.classList.add("hidden");
      storyStartIsDone = true;
      return;
    }
    var copyId = copy.data;
    var fetched = await db.from("stories").select("*").eq("id", copyId).single();
    if (!fetched.error && fetched.data) {
      storyStartSnapshot = fetched.data;
      // Virtual world picks in the copied framework (v288).
      if (await resolveVirtualWorldMapsInStory(newCampaignId, storyStartSnapshot)) {
        await db.from("stories").update({ fields: storyStartSnapshot.fields }).eq("id", copyId);
      }
    }
    storyClearDirty();
    setActiveCampaign(newCampaignId);
    await switchCampaignInPlace(newCampaignId);
    if (aiKeyAvailable()) {
      storyShowStartDone();
    } else {
      sharedStoryShowStartNoKey();
    }
  }

  // The campaign started from a shared story, but no AI is
  // connected: show the framework to copy by hand, the same way
  // the Stage 4 start does when the snapshot did not save.
  function sharedStoryShowStartNoKey() {
    var body = $("story-start-body");
    if (body) {
      if (storyStartSnapshot) {
        body.innerHTML = "<p>Campaign started. No AI is connected, so copy the framework below and paste it into your own AI.</p>" +
          '<p><textarea id="story-start-framework" readonly rows="12">' + escapeHtml(storyFrameworkText(storyStartSnapshot)) + "</textarea></p>" +
          '<div class="row"><button type="button" id="story-start-copy-btn">Copy framework</button></div>';
        var copyBtn = $("story-start-copy-btn");
        if (copyBtn) copyBtn.addEventListener("click", function () {
          var ta = $("story-start-framework");
          if (!ta) return;
          ta.focus();
          ta.select();
          try {
            if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
            else document.execCommand("copy");
          } catch (e) {}
          var n = $("story-start-note");
          if (n) { n.className = "hint"; n.textContent = "Copied."; }
        });
      } else {
        body.innerHTML = "<p>Campaign started. No AI is connected, and the framework could not be loaded to copy. The story copy is saved to the campaign, so connect an AI in Settings, Your AI, and it will pick it up.</p>";
      }
    }
    var title = $("story-start-title");
    if (title) title.textContent = "Campaign started";
    var note = $("story-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("story-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Done"; }
    var cancelBtn = $("story-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.add("hidden");
    storyStartIsDone = true;
  }

  // ---------- Starter start (Phase 5, step 2) ----------
  //
  // Starting a starter campaign, mirroring the story start review:
  // the party pick or a fresh party, the AI status, and the premise
  // to copy. The starter is recorded on the campaign at creation
  // (starter_id), so plays and ratings count toward it later. The
  // starter frameworks come after this step, so for now the campaign
  // starts with the starter's premise to copy by hand, the same
  // fallback the story start uses with no AI connected.
  var starterStartStarter = null;
  var starterStartDmParties = [];
  var starterStartIsDone = false;

  function starterHideStartModal() {
    var modal = $("starter-start-modal");
    if (modal) modal.classList.add("hidden");
    var note = $("starter-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("starter-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Start campaign"; }
    var cancelBtn = $("starter-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.remove("hidden");
    var title = $("starter-start-title");
    if (title) title.textContent = "Start this starter";
    starterStartIsDone = false;
    starterStartStarter = null;
    // Cancelling a start cancels the next-campaign pick too, so a
    // later start is not locked to the old party.
    nextCampaignPartyId = null;
  }

  async function starterStartOpen(starter) {
    if (!starter || !currentUser) return;
    starterStartStarter = starter;
    starterStartIsDone = false;
    var title = $("starter-start-title");
    if (title) title.textContent = "Start " + starter.title;
    var note = $("starter-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    await loadMyParties();
    await loadAiConnection();
    starterStartDmParties = myParties.filter(function (p) { return p.role === "dm"; });
    // Next story (v257, renamed Phase B): the party is already fixed, so there is
    // no picker and no fresh-party option. The picked starter starts
    // with this party.
    var nextParty = nextCampaignPartyId && isPartyDm(nextCampaignPartyId) ? partyById(nextCampaignPartyId) : null;
    var body = $("starter-start-body");
    if (body) {
      var html = "";
      // Party pick, or a fresh party with just the DM. A fresh
      // party is always available, so the Start button never needs
      // disabling for want of a party.
      if (nextParty) {
        html += "<p>Party: " + escapeHtml(nextParty.name || "Party") + " — starting the next campaign with this party.</p>";
      } else {
        var options = starterStartDmParties.map(function (p) { return '<option value="' + escapeHtml(p.id) + '">' + escapeHtml(p.name || "Party") + "</option>"; }).join("");
        options += '<option value="__fresh__">Fresh party, just me</option>';
        html += '<p><label>Party <select id="starter-start-party">' + options + "</select></label></p>";
      }
      // Your role in this campaign (v257): hosting does not equal
      // DMing. Player is the default: the AI runs the game unless
      // the host picks Dungeon Master.
      html += startRolePickerHtml("starter-start-role");
      var hasKey = aiKeyAvailable();
      if (hasKey) {
        html += "<p>Your connected AI will run this campaign. The starter framework is coming later; for now the campaign starts with the starter recorded, and the premise below is yours to copy into your AI.</p>";
      } else {
        html += "<p>No AI is connected, or it is switched off. Connect one in Settings, Your AI, and the campaign AI will use it. Or start anyway: the premise below is yours to copy into your own AI.</p>";
      }
      html += '<p><textarea id="starter-start-premise" readonly rows="8">' + escapeHtml(starter.description || starter.synopsis || "") + "</textarea></p>" +
        '<div class="row"><button type="button" id="starter-start-copy-btn">Copy premise</button></div>';
      body.innerHTML = html;
      var copyBtn = $("starter-start-copy-btn");
      if (copyBtn) copyBtn.addEventListener("click", function () {
        var ta = $("starter-start-premise");
        if (!ta) return;
        ta.focus();
        ta.select();
        try {
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
          else document.execCommand("copy");
        } catch (e) {}
        var n = $("starter-start-note");
        if (n) { n.className = "hint"; n.textContent = "Copied."; }
      });
    }
    var goBtn = $("starter-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Start campaign"; }
    var cancelBtn = $("starter-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.remove("hidden");
    var modal = $("starter-start-modal");
    if (modal) modal.classList.remove("hidden");
  }

  async function starterStartDo() {
    var goBtn = $("starter-start-go-btn");
    var note = $("starter-start-note");
    if (!starterStartStarter || !currentUser) return;
    var starter = starterStartStarter;
    var sel = $("starter-start-party");
    // Next story (v257, renamed Phase B): the party was fixed when the button was
    // tapped on the completed campaign's Home page.
    var choice = nextCampaignPartyId && isPartyDm(nextCampaignPartyId)
      ? nextCampaignPartyId
      : (sel ? sel.value : "__fresh__");
    var partyId = null;
    var expectedActive = null;
    var party = null;
    if (choice === "__fresh__") {
      var pr;
      try {
        pr = await db.rpc("create_party", { p_name: starter.title, p_code: null });
      } catch (e) { pr = { error: e }; }
      if (pr.error) {
        if (note) { note.className = "error"; note.textContent = "Could not make the party: " + (pr.error.message || "try again."); }
        return;
      }
      partyId = pr.data;
      await loadMyParties();
    } else {
      partyId = choice;
      party = partyById(partyId);
      if (!party || !isPartyDm(partyId)) {
        if (note) { note.className = "error"; note.textContent = "Pick a party you run as DM."; }
        return;
      }
      expectedActive = party.active_campaign_id || null;
    }
    if (goBtn) { goBtn.disabled = true; goBtn.textContent = "Starting..."; }
    var oldAction = null;
    if (party) {
      var oldId = party.active_campaign_id;
      if (oldId) {
        var oldCampaign = null;
        myCampaigns.forEach(function (c) { if (c.id === oldId) oldCampaign = c; });
        if (oldCampaign && !oldCampaign.completed_at) {
          oldAction = await askPartySwitchChoice(oldCampaign.name);
          if (!oldAction) {
            if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Start campaign"; }
            return;
          }
        }
      }
    }
    var res;
    try {
      res = await db.rpc("create_party_campaign", { p_party_id: partyId, p_name: starter.title, p_old_action: oldAction, p_starter_id: starter.id, p_expected_active_id: expectedActive });
    } catch (e) { res = { error: e }; }
    if (res.error) {
      if (note) { note.className = "error"; note.textContent = "Could not start the campaign: " + (res.error.message || "try again."); }
      if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Start campaign"; }
      return;
    }
    var newCampaignId = res.data;
    // A campaign was just started: check for the "first campaign
    // created" and "first campaign DM'd" achievements.
    await noteAchievements();
    // The world for the new campaign (v304): starters open on
    // Valenor, the default world, just like story starts do via
    // ensureCampaignWorldMap. A starter used to start with no map
    // at all, so the Maps tab showed "No maps yet" until someone
    // picked a world by hand — that is how Dragon of Icespire
    // Peak ended up with five variant worlds and no Valenor.
    await ensureCampaignWorldMap(newCampaignId, "valenor");
    // The starter's opening jobs (v304): seed them Active via
    // the DM-only quest RPC, so the Quests tab and the map track
    // them from the first session. The starter is the new
    // campaign's owner, so the RPC's DM check passes. One bad
    // job must not block the start.
    if (starter.quests) {
      for (var qi = 0; qi < starter.quests.length; qi++) {
        try { await db.rpc("create_quest", { p_campaign_id: newCampaignId, p_title: starter.quests[qi].title, p_description: starter.quests[qi].description || null }); } catch (e) { /* keep starting */ }
      }
    }
    // The host's role in this campaign (v257): Player or Dungeon
    // Master, picked in the start review. Saved before the switch,
    // so the mode derives from the pick, not from ownership.
    setMyRoleChoice(startRoleChoice("starter-start-role"), partyId);
    // The campaign is started, so the next-campaign pick is done.
    nextCampaignPartyId = null;
    setActiveCampaign(newCampaignId);
    await switchCampaignInPlace(newCampaignId);
    starterShowStartDone();
  }

  function starterShowStartDone() {
    var starter = starterStartStarter;
    var body = $("starter-start-body");
    if (body) body.innerHTML = "<p>Started as a campaign. The starter is recorded on the campaign, and the framework comes next. You are now on the new campaign.</p>" +
      (starter ? '<p><textarea id="starter-start-premise" readonly rows="8">' + escapeHtml(starter.description || starter.synopsis || "") + "</textarea></p>" +
      '<div class="row"><button type="button" id="starter-start-copy-btn">Copy premise</button></div>' : "");
    var copyBtn = $("starter-start-copy-btn");
    if (copyBtn) copyBtn.addEventListener("click", function () {
      var ta = $("starter-start-premise");
      if (!ta) return;
      ta.focus();
      ta.select();
      try {
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
        else document.execCommand("copy");
      } catch (e) {}
      var n = $("starter-start-note");
      if (n) { n.className = "hint"; n.textContent = "Copied."; }
    });
    var title = $("starter-start-title");
    if (title) title.textContent = "Campaign started";
    var note = $("starter-start-note");
    if (note) { note.className = "hint"; note.textContent = ""; }
    var goBtn = $("starter-start-go-btn");
    if (goBtn) { goBtn.disabled = false; goBtn.textContent = "Done"; }
    var cancelBtn = $("starter-start-cancel-btn");
    if (cancelBtn) cancelBtn.classList.add("hidden");
    starterStartIsDone = true;
  }

  // ---------- Site-wide AI connection (Stage 2) ----------
  //
  // One API connection for the whole site, not one per feature
  // Story Creator AI (DM-STORY-CREATOR-DESIGN.md, Stage 2 call path).
  // One API connection for the whole site: a paying member connects
  // their AI once, with a Gemini API key in Settings, and the same
  // connection is used everywhere the site needs AI: the story
  // creator drafting here and the campaign AI. The creator never
  // asks for its own key. The key lives in Supabase Vault; the
  // ai_connections table keeps only the Vault secret id. Drafting
  // calls the gemini-ai Edge Function (supabase/functions/gemini-ai),
  // which checks the caller, the enabled flag, and the paid-host
  // rule, loads the key with the service role, and calls Gemini.
  // The browser never reads the key. Until a key is re-saved in
  // Settings (the cutover), the function reads the old plaintext
  // copy in ai_connections instead, so a saved key keeps working.
  // The app change must ship together with the function deploy:
  // deploying the app first would point drafting at a function
  // that does not exist yet. If the table does not exist yet
  // (migration not run) the drafting actions fall back to the
  // manual paste option instead of crashing.
  var GEMINI_MODEL = "gemini-3.5-flash-lite";
  var GEMINI_API_URL = "https://generativelanguage.googleapis.com/v1beta/models/" + GEMINI_MODEL + ":generateContent";
  var storyAiBusy = false;
  var storyAiBusyKind = "";
  var storyAiBusyTimer = null;
  var storyAiBusyIdx = 0;
  var STORY_AI_BUSY_MESSAGES = [
    "Rolling for initiative\u2026",
    "The DM is scribbling behind the screen\u2026",
    "Consulting the ancient tomes\u2026",
    "Asking the bard to keep it down\u2026",
    "Checking for traps\u2026",
    "Feeding the mimic, just in case\u2026"
  ];
  var storyAiFallbackAnswer = "";

  // Whether the signed-in user has an AI key saved, and whether
  // the connection is switched on. The key itself never reaches
  // the browser: it lives in Supabase Vault, and the Edge Function
  // is the only path that loads it. The app only ever learns "a
  // key is saved" from the function's status action. The Settings
  // section and the drafting actions all read this cache; Save and
  // Clear go through the function and keep it in step.
  var aiConnectionHasKey = false;
  var aiConnectionEnabled = true;
  var aiConnectionLoaded = false;
  var aiConnectionTableMissing = false;

  // The key is only usable while the connection is switched on.
  // When the host turns it off, drafting and the campaign AI
  // fall back as if no key were saved, so nobody can use the
  // host's allotment.
  function aiKeyAvailable() {
    return !!(aiConnectionEnabled && aiConnectionHasKey);
  }

  // Loads the signed-in user's AI connection. A missing table (the
  // host-ai-connection migration has not run yet) is not an
  // error: the key is treated as absent and the drafting actions
  // fall back to the paste option. Same missing-table handling
  // pattern as loadStories. The enabled flag is the only column
  // the browser reads: the key itself lives in Vault. Whether a
  // key is saved comes from the Edge Function's status action,
  // which reads the row with the service role, so a key saved
  // before the Vault cutover still counts. If the function is not
  // deployed yet the status call fails and the key is treated as
  // absent, so drafting falls back to the paste option instead of
  // crashing.
  async function loadAiConnection(force) {
    if (aiConnectionLoaded && !force) return;
    aiConnectionLoaded = true;
    aiConnectionHasKey = false;
    aiConnectionEnabled = true;
    if (!currentUser) return;
    var res = await db.from("ai_connections").select("enabled").eq("owner_id", currentUser.id).limit(1);
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (res.error.code === "42P01" || msg.indexOf("does not exist") !== -1 || msg.indexOf("relation") !== -1) {
        aiConnectionTableMissing = true;
      }
      return;
    }
    aiConnectionTableMissing = false;
    var row = (res.data && res.data[0]) || null;
    aiConnectionEnabled = row ? row.enabled !== false : true;
    if (!row) return;
    try {
      var st = await db.functions.invoke("gemini-ai", { body: { action: "status" } });
      if (st.data && st.data.ok) {
        aiConnectionHasKey = !!st.data.has_key;
        if (typeof st.data.enabled === "boolean") aiConnectionEnabled = st.data.enabled;
      }
    } catch (e) {}
  }

  var STORY_CHECKLIST_DEFS = [
    { key: "three_leads", label: "Three separate leads" },
    { key: "twists", label: "A twist in the middle and a twist at the end, first suspect never the whole story" },
    { key: "real_choice", label: "A choice with a real cost" },
    { key: "win_and_lose", label: "A non-combat way to win, and a way to lose without dying" },
    { key: "npcs_want_and_lie", label: "An NPC who wants something different, and an NPC who will lie for a good reason" },
    { key: "consequence", label: "A consequence that carries forward" }
  ];

  // The "Your AI" card in Settings. The key itself is never shown
  // back, only whether one is saved on this account. Save validates
  // with one small test call first, so a bad key is caught here
  // and never stored, then hands the key to the Edge Function,
  // which stores it in Supabase Vault and clears the old plaintext
  // copy. Clear goes through the function too, so the Vault secret
  // is deleted with the row instead of orphaned.
  function refreshAiKeySection() {
    var input = $("ai-key-input");
    var saveBtn = $("ai-key-save");
    var clearBtn = $("ai-key-clear");
    var status = $("ai-key-status");
    var toggle = $("ai-key-enabled");
    if (!input || !saveBtn || !clearBtn) return;
    input.value = "";
    function aiKeyStatusText() {
      if (aiConnectionTableMissing) return "The AI connection is not set up yet. The host-ai-connection migration has not been run in the database.";
      if (!aiConnectionHasKey) return "No key saved on your account.";
      if (!aiConnectionEnabled) return "A key is saved on your account, but the AI is off.";
      return "A key is saved on your account.";
    }
    function syncAiKeyToggle() {
      if (!toggle) return;
      toggle.checked = aiConnectionEnabled;
      toggle.disabled = aiConnectionTableMissing || !aiConnectionHasKey;
    }
    if (status) {
      status.className = "hint";
      status.textContent = aiKeyStatusText();
    }
    syncAiKeyToggle();
    loadAiConnection().then(function () {
      if (status) {
        status.className = "hint";
        status.textContent = aiKeyStatusText();
      }
      syncAiKeyToggle();
    });
    if (toggle) toggle.onchange = async function () {
      if (!currentUser) {
        toggle.checked = aiConnectionEnabled;
        if (status) { status.className = "error"; status.textContent = "Sign in to change the AI setting."; }
        return;
      }
      var want = toggle.checked;
      if (status) { status.className = "hint"; status.textContent = want ? "Turning the AI on..." : "Turning the AI off..."; }
      var up = await db.from("ai_connections").update({ enabled: want }).eq("owner_id", currentUser.id);
      if (up.error) {
        toggle.checked = aiConnectionEnabled;
        if (status) { status.className = "error"; status.textContent = "Could not change the AI setting. Check the connection and try again."; }
        return;
      }
      aiConnectionEnabled = want;
      if (status) { status.className = "hint"; status.textContent = aiKeyStatusText(); }
    };
    saveBtn.onclick = async function () {
      if (!currentUser) {
        if (status) { status.className = "error"; status.textContent = "Sign in to save a key."; }
        return;
      }
      var key = input.value.trim();
      if (!key) {
        if (status) { status.className = "error"; status.textContent = "Paste a key first."; }
        return;
      }
      if (status) { status.className = "hint"; status.textContent = "Checking the key..."; }
      var r = await geminiGenerate("Say hello in three words.", false, key, false);
      if (!r.ok) {
        if (status) { status.className = "error"; status.textContent = r.message; }
        return;
      }
      // The migration may have been run while the app was open, so
      // re-check the table before giving up on it.
      await loadAiConnection(true);
      if (aiConnectionTableMissing) {
        if (status) { status.className = "error"; status.textContent = "The AI connection is not set up yet. The host-ai-connection migration has not been run in the database."; }
        return;
      }
      var saved = await db.functions.invoke("gemini-ai", { body: { action: "save_key", api_key: key } });
      if (saved.error || !saved.data || !saved.data.ok) {
        if (status) { status.className = "error"; status.textContent = (saved.data && saved.data.message) || "Could not save the key. Check the connection and try again."; }
        return;
      }
      aiConnectionHasKey = true;
      input.value = "";
      syncAiKeyToggle();
      if (status) { status.className = "hint"; status.textContent = "Key saved. The story creator and the campaign AI use this connection."; }
    };
    clearBtn.onclick = async function () {
      if (!currentUser) {
        if (status) { status.className = "error"; status.textContent = "Sign in to clear the key."; }
        return;
      }
      // Clear goes through the Edge Function too, so the Vault
      // secret is deleted with the row instead of orphaned.
      var cleared = await db.functions.invoke("gemini-ai", { body: { action: "clear_key" } });
      if (cleared.error || !cleared.data || !cleared.data.ok) {
        if (status) { status.className = "error"; status.textContent = (cleared.data && cleared.data.message) || "Could not clear the key. Check the connection and try again."; }
        return;
      }
      aiConnectionHasKey = false;
      aiConnectionEnabled = true;
      input.value = "";
      syncAiKeyToggle();
      if (status) { status.className = "hint"; status.textContent = "Key cleared from your account."; }
    };
  }

  // The "AI Chat hours" card in Settings. The hours live in the
  // site_settings table so the watcher hook, which runs outside
  // the app, can read them. Only a site admin can change them;
  // the table's RLS enforces that, and the card disables its
  // controls for anyone who is not an admin. Times are "HH:MM"
  // in Pacific time. If the table is missing (the site-settings
  // migration has not run), the card says so instead of failing.
  var aiChatHoursTableMissing = false;
  var aiChatHoursLoaded = false;
  var aiUsageTableMissing = false;
  var aiUsageLoaded = false;
  var aiUsageCap = 500;
  async function loadAiChatHours() {
    var startInput = $("ai-chat-start");
    var endInput = $("ai-chat-end");
    var saveBtn = $("ai-chat-hours-save");
    var status = $("ai-chat-hours-status");
    if (!startInput || !endInput || !saveBtn) return;
    function aiChatHoursStatusText() {
      if (aiChatHoursTableMissing) return "The AI Chat hours setting is not set up yet. The site-settings migration has not been run in the database.";
      return "the DM replies in AI Chat inside these hours, Pacific time.";
    }
    function setAiChatHoursEditable(canEdit) {
      startInput.disabled = !canEdit;
      endInput.disabled = !canEdit;
      saveBtn.disabled = !canEdit;
      if (status && !canEdit && !aiChatHoursTableMissing) {
        status.className = "hint";
        status.textContent = "Only the site admin can change these hours.";
      }
    }
    if (status) {
      status.className = "hint";
      status.textContent = aiChatHoursStatusText();
    }
    setAiChatHoursEditable(false);
    if (!currentUser) {
      if (status) { status.className = "error"; status.textContent = "Sign in to change the AI Chat hours."; }
      return;
    }
    // Admin check first: the RLS on site_settings only lets an
    // admin write, so a non-admin gets read-only controls.
    var adminRes = await db.rpc("is_admin");
    var isAdmin = !adminRes.error && adminRes.data === true;
    var res = await db.from("site_settings").select("key,value").in("key", ["ai_chat_start", "ai_chat_end"]);
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (res.error.code === "42P01" || msg.indexOf("does not exist") !== -1 || msg.indexOf("relation") !== -1) {
        aiChatHoursTableMissing = true;
      }
      if (status) {
        status.className = "hint";
        status.textContent = aiChatHoursStatusText();
      }
      return;
    }
    aiChatHoursTableMissing = false;
    aiChatHoursLoaded = true;
    var rows = res.data || [];
    var startVal = "09:00";
    var endVal = "23:30";
    rows.forEach(function (row) {
      if (row.key === "ai_chat_start" && /^\d{2}:\d{2}$/.test(row.value)) startVal = row.value;
      if (row.key === "ai_chat_end" && /^\d{2}:\d{2}$/.test(row.value)) endVal = row.value;
    });
    startInput.value = startVal;
    endInput.value = endVal;
    setAiChatHoursEditable(isAdmin);
    if (status && isAdmin) {
      status.className = "hint";
      status.textContent = aiChatHoursStatusText();
    }
    saveBtn.onclick = async function () {
      if (!currentUser) {
        if (status) { status.className = "error"; status.textContent = "Sign in to save the hours."; }
        return;
      }
      var start = startInput.value;
      var end = endInput.value;
      if (!/^\d{2}:\d{2}$/.test(start) || !/^\d{2}:\d{2}$/.test(end)) {
        if (status) { status.className = "error"; status.textContent = "Pick a start and an end time first."; }
        return;
      }
      if (start === end) {
        if (status) { status.className = "error"; status.textContent = "Start and end cannot be the same. Pick different times; for most of the day, use a wide window like 00:00 to 23:59."; }
        return;
      }
      if (status) { status.className = "hint"; status.textContent = "Saving the hours..."; }
      // The migration may have been run while the app was open, so
      // re-check the table before giving up on it.
      if (aiChatHoursTableMissing) {
        var recheck = await db.from("site_settings").select("key").limit(1);
        if (!recheck.error) aiChatHoursTableMissing = false;
      }
      if (aiChatHoursTableMissing) {
        if (status) { status.className = "error"; status.textContent = "The AI Chat hours setting is not set up yet. The site-settings migration has not been run in the database."; }
        return;
      }
      var now = new Date().toISOString();
      var up = await db.from("site_settings").upsert([
        { key: "ai_chat_start", value: start, updated_at: now },
        { key: "ai_chat_end", value: end, updated_at: now }
      ], { onConflict: "key" });
      if (up.error) {
        if (status) { status.className = "error"; status.textContent = "Could not save the hours. Check the connection and try again."; }
        return;
      }
      if (status) { status.className = "hint"; status.textContent = "Hours saved. The DM replies in AI Chat from " + start + " to " + end + ", Pacific time."; }
    };
  }

  // AI usage cap (fix-batch item 28, step 7 part 2). One daily
  // cap on your own AI key, plus the pictures switch. The cap
  // and the flag live on your ai_connections row (daily_cap,
  // default 500; allow_images, default false), so each DM who
  // connects a key controls their own. The Edge Function reads
  // them from that row on every call, and there is no ceiling
  // in the code, so a host with a large AI subscription can set
  // a high cap. The count line shows today's usage from
  // ai_usage_today(), the same rolling 24-hour window the Edge
  // Function enforces.
  async function loadAiUsage() {
    var capInput = $("ai-daily-cap");
    var imagesInput = $("ai-allow-images");
    var saveBtn = $("ai-usage-save");
    var status = $("ai-usage-status");
    var countEl = $("ai-usage-count");
    if (!capInput || !imagesInput || !saveBtn) return;
    function aiUsageStatusText() {
      if (aiUsageTableMissing) return "The AI usage setting is not set up yet. The ai-connections-cap migration has not been run in the database.";
      return "Your daily cap for your own key. No ceiling in the code; set it as high as your AI subscription allows.";
    }
    function setAiUsageEditable(canEdit) {
      capInput.disabled = !canEdit;
      imagesInput.disabled = !canEdit;
      saveBtn.disabled = !canEdit;
      if (status && !canEdit && !aiUsageTableMissing) {
        status.className = "hint";
        status.textContent = "Sign in to change your AI usage cap.";
      }
    }
    async function refreshAiUsageCount() {
      if (!countEl) return;
      var used = await db.rpc("ai_usage_today");
      if (used.error || typeof used.data !== "number") {
        countEl.textContent = "";
        return;
      }
      if (aiUsageCap > 0) {
        countEl.textContent = used.data + " of " + aiUsageCap + " used in the last 24 hours.";
      } else {
        countEl.textContent = used.data + " used in the last 24 hours.";
      }
    }
    if (status) {
      status.className = "hint";
      status.textContent = aiUsageStatusText();
    }
    setAiUsageEditable(false);
    if (!currentUser) {
      if (status) { status.className = "error"; status.textContent = "Sign in to change the AI usage cap."; }
      return;
    }
    // Your own ai_connections row. The owner-only RLS already
    // restricts this to your row, so no admin check is needed:
    // each DM controls their own key.
    var res = await db.from("ai_connections").select("daily_cap,allow_images").eq("owner_id", currentUser.id).limit(1);
    if (res.error) {
      var msg = String((res.error && res.error.message) || "");
      if (res.error.code === "42P01" || res.error.code === "42703" || msg.indexOf("does not exist") !== -1 || msg.indexOf("relation") !== -1 || msg.indexOf("column") !== -1) {
        aiUsageTableMissing = true;
      }
      if (status) {
        status.className = "hint";
        status.textContent = aiUsageStatusText();
      }
      return;
    }
    aiUsageTableMissing = false;
    aiUsageLoaded = true;
    var row = (res.data && res.data[0]) || null;
    var capVal = "500";
    var imagesVal = false;
    if (row) {
      if (typeof row.daily_cap === "number" && row.daily_cap >= 1 && row.daily_cap <= 999999) capVal = String(row.daily_cap);
      imagesVal = row.allow_images === true;
    }
    aiUsageCap = Number.parseInt(capVal, 10);
    capInput.value = capVal;
    imagesInput.checked = imagesVal;
    setAiUsageEditable(true);
    if (status) {
      status.className = "hint";
      status.textContent = aiUsageStatusText();
    }
    refreshAiUsageCount();
    saveBtn.onclick = async function () {
      if (!currentUser) {
        if (status) { status.className = "error"; status.textContent = "Sign in to save the AI usage cap."; }
        return;
      }
      var cap = String(capInput.value).trim();
      if (!/^[1-9][0-9]{0,5}$/.test(cap)) {
        if (status) { status.className = "error"; status.textContent = "The daily cap must be a whole number from 1 to 999999."; }
        return;
      }
      if (status) { status.className = "hint"; status.textContent = "Saving the AI usage settings..."; }
      // The migration may have been run while the app was open, so
      // re-check the table before giving up on it.
      if (aiUsageTableMissing) {
        var recheck = await db.from("ai_connections").select("daily_cap").limit(1);
        if (!recheck.error) aiUsageTableMissing = false;
      }
      if (aiUsageTableMissing) {
        if (status) { status.className = "error"; status.textContent = "The AI usage setting is not set up yet. The ai-connections-cap migration has not been run in the database."; }
        return;
      }
      var up = await db.from("ai_connections").upsert({
        owner_id: currentUser.id,
        daily_cap: Number.parseInt(cap, 10),
        allow_images: imagesInput.checked
      }, { onConflict: "owner_id" });
      if (up.error) {
        if (status) { status.className = "error"; status.textContent = "Could not save the AI usage settings. Check the connection and try again."; }
        return;
      }
      aiUsageCap = Number.parseInt(cap, 10);
      refreshAiUsageCount();
      if (status) {
        status.className = "hint";
        status.textContent = "Usage saved. Daily cap " + cap + " calls; pictures " + (imagesInput.checked ? "allowed" : "off") + ".";
      }
    };
  }

  // One Gemini call, direct from the browser. Used only to
  // validate a freshly typed key in Settings before it is handed
  // to the Edge Function: the typed key is the user's own, pasted
  // a moment ago. Story drafting never calls this; it goes through
  // the function (callGeminiJson). Retries once on a 503 (model
  // unavailable), never loops on a 429 (rate limit). Returns
  // { ok, text } or { ok: false, message } with a plain message
  // for the editor.
  async function geminiGenerate(promptText, useJson, key, retried) {
    var body = { contents: [{ parts: [{ text: promptText }] }] };
    if (useJson) body.generationConfig = { responseMimeType: "application/json" };
    var res;
    try {
      res = await fetch(GEMINI_API_URL, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": key },
        body: JSON.stringify(body)
      });
    } catch (e) {
      return { ok: false, message: "Gemini could not be reached. Check the connection and try again." };
    }
    if (res.status === 401 || res.status === 403) {
      return { ok: false, message: "That key was not accepted. Check the key in Settings and save it again." };
    }
    if (res.status === 429) {
      return { ok: false, message: "Gemini is rate limited right now. Wait a little and try again." };
    }
    if (res.status === 503) {
      if (!retried) {
        await new Promise(function (r) { setTimeout(r, 2000); });
        return geminiGenerate(promptText, useJson, key, true);
      }
      return { ok: false, message: "Gemini is unavailable right now. Try again in a bit." };
    }
    if (!res.ok) {
      return { ok: false, message: "Gemini returned an error. Try again in a bit." };
    }
    var json;
    try { json = await res.json(); } catch (e) {
      return { ok: false, message: "Gemini sent back something unreadable. Try again." };
    }
    var text = "";
    try {
      text = json.candidates[0].content.parts.map(function (p) { return p.text || ""; }).join("");
    } catch (e) {}
    if (!text) return { ok: false, message: "Gemini sent back nothing. Try again." };
    return { ok: true, text: text };
  }

  // The model is asked for JSON, but a pasted answer may arrive
  // with fences or prose around it. Strip those and parse.
  function parseAiJson(text) {
    if (!text) return null;
    var t = String(text).trim();
    if (t.indexOf("```") === 0) {
      t = t.replace(/^```[a-zA-Z]*\s*/, "").replace(/\s*```$/, "");
    }
    try { return JSON.parse(t); } catch (e) {}
    var start = t.indexOf("{");
    var end = t.lastIndexOf("}");
    if (start !== -1 && end > start) {
      try { return JSON.parse(t.slice(start, end + 1)); } catch (e2) {}
    }
    return null;
  }

  // Story drafting goes through the gemini-ai Edge Function,
  // which loads the host's key from Vault and calls Gemini. The
  // browser never sees the key. A missing function (not deployed
  // yet) is a plain message, not a crash, and the editor falls
  // back to the paste option through the no-key guard above it.
  async function callGeminiJson(promptText) {
    if (!aiKeyAvailable()) return { ok: false, message: "No AI key is saved on your account. Save one in Settings, or use the copy and paste option below." };
    var invoked;
    try {
      invoked = await db.functions.invoke("gemini-ai", { body: { action: "generate", prompt: promptText, json: true } });
    } catch (e) {
      return { ok: false, message: "The AI connection is not set up yet. The Edge Function has not been deployed. Use the copy and paste option below." };
    }
    if (invoked.error || !invoked.data || !invoked.data.ok) {
      return { ok: false, message: (invoked.data && invoked.data.message) || "The AI could not be reached. Check the connection and try again." };
    }
    var data = parseAiJson(invoked.data.text);
    if (!data) return { ok: false, message: "The AI sent back something that was not JSON. Try again." };
    return { ok: true, data: data };
  }

  // Prompt specs live in DM-STORY-AI-PROMPTS.md. The schema below
  // uses the app's actual field keys: locations carry readaloud
  // (not read_aloud) and secrets carry found (not how_found), and
  // map links are picked by the DM in the editor, so the AI is not
  // asked for them. The apply step still accepts the spec's
  // spellings on the way back, in case a pasted answer uses them.
  function storyAiSchemaText() {
    return [
      "Field schema. Columns: title, premise, blurb, level_min, level_max, party_size, start_level, setting, tone, length, hook, hook_alt, players_know, dm_background, villain_name, villain_goal, villain_plan, villain_motive, stakes, failure_condition, climax, rewards, progression, structure, status.",
      "Lists: locations [{name, description, readaloud, trigger}], npcs [{name, role, description, wants, knows}], encounters [{type, objective, creatures, cr, terrain}], secrets [{text, conclusion, found}], quests [{giver, goal, completion, reward}], endings [{kind, text}].",
      "Map links are picked by the DM in the editor, not by the AI, so leave map fields out.",
      "Visibility defaults: blurb, hook, hook_alt, players_know are player-facing; everything else is DM-only unless the DM changes it. Return a visibility map (field name to \"player\" or \"dm\") following those defaults.",
      "Never invent: villain identity, map layout, quest outcomes, new magic items, or a DC the source does not give. Where the source is silent, leave the field empty and list it in \"uncertain\" instead of guessing."
    ].join("\n");
  }

  function storyAiDraftPrompt(premise, villain, setting, levelMin, levelMax, partySize, length, startLevel) {
    var lines = [
      "You are helping write a fifth-edition Dungeons & Dragons adventure using the 2024 rules.",
      "Output JSON only, no prose outside the JSON object.",
      storyAiSchemaText(),
      "Task: draft every must-have field from the schema above. Write for a fifth-edition Dungeons & Dragons adventure using the 2024 rules, SRD 5.2 creatures only unless the DM names homebrew. Keep the one-sentence premise to one sentence (something happening + someone wants something + a complication). Give the hook plus one alternative. Give at least three leads, at least one twist in the middle and one at the end with the first suspect never the whole story, a choice with a real cost, a non-combat way to win and a way to lose without dying, an NPC who wants something different and an NPC who will lie for a good reason, and a consequence that carries forward. List anything you had to guess in \"uncertain\".",
      "The DM's idea:",
      "Premise: " + (premise || "(not given)"),
      "Villain: " + (villain || "(not given)"),
      "Setting: " + (setting || "(not given)")
    ];
    if (levelMin || levelMax) lines.push("Level range: " + (levelMin || "?") + " to " + (levelMax || "?") + ".");
    if (partySize) lines.push("Party size: " + partySize + ".");
    if (length) lines.push("Length: " + length + ". Scale the adventure to this length: a one-shot is a single session with one tight arc; a short campaign runs a few sessions; a long campaign runs many sessions with more leads, more twists, more quests, more NPCs, and more locations; an epic is a long multi-arc campaign. The minimums above (three leads, two twists, and the rest) still apply at every length; longer lengths add more of each, they do not replace them.");
    if (startLevel) {
      var scaleLine = "The party starts at level " + startLevel + ". Start encounter difficulty at the starting level and scale it up as the story progresses";
      if (levelMax) scaleLine += " toward level " + levelMax + ", so the challenge rating (CR) ramps from the start level to the end level: early encounters suit level " + startLevel + " and late encounters suit level " + levelMax;
      scaleLine += ".";
      lines.push(scaleLine);
    }
    lines.push("Output: { \"fields\": { ...columns and lists... }, \"visibility\": { ... }, \"uncertain\": [\"...\"] }.");
    return lines.join("\n");
  }

  function storyAiParsePrompt(text) {
    return [
      "You are helping write a fifth-edition Dungeons & Dragons adventure using the 2024 rules.",
      "Output JSON only, no prose outside the JSON object.",
      storyAiSchemaText(),
      "Task: parse the adventure below into the same schema. Copy wording where the text already says it; do not rephrase DM text into your own words. Map each part of the text to the field it belongs in. Flag in \"uncertain\" everything you had to decide without evidence: a red herring taken as fact, a missed clue, a guessed DC, and every DM-only vs player-facing call (the DM sets those flags while verifying). If a must-have field has no source in the text, leave it empty and name it in \"uncertain\" rather than inventing it.",
      "Output: { \"fields\": { ...columns and lists... }, \"visibility\": { ... }, \"uncertain\": [\"...\"] }.",
      "The adventure:",
      text
    ].join("\n");
  }

  function storyAiChecklistPrompt(fieldsJson) {
    return [
      "You are checking a fifth-edition Dungeons & Dragons adventure against six elements.",
      "Output JSON only, no prose outside the JSON object.",
      "For each of the six elements, say whether the fields show it, and name the field that shows it. Keys:",
      "three_leads: three separate leads exist.",
      "twists: a twist in the middle and a twist at the end, first suspect never the whole story.",
      "real_choice: a choice with a real cost.",
      "win_and_lose: a non-combat way to win, and a way to lose without dying.",
      "npcs_want_and_lie: an NPC who wants something different, and an NPC who will lie for a good reason.",
      "consequence: a consequence that carries forward.",
      "Output: { \"checklist\": { \"<key>\": true or false, ... }, \"evidence\": { \"<key>\": \"<field name>\", ... } }. No element may be marked true without naming the field that shows it.",
      "The story fields:",
      fieldsJson
    ].join("\n");
  }

  function storyAiSetNote(text, isError) {
    storyAiNote = text || "";
    storyAiNoteIsError = !!isError;
  }

  function storyAiBusyMessage() {
    return STORY_AI_BUSY_MESSAGES[storyAiBusyIdx % STORY_AI_BUSY_MESSAGES.length];
  }
  function storyAiBusyBtnLabel(kind, label) {
    return (storyAiBusy && storyAiBusyKind === kind) ? storyAiBusyMessage() : label;
  }
  function storyAiApplyBusyUi() {
    var note = $("story-ai-note");
    if (note) { note.className = "hint"; note.textContent = storyAiBusyMessage(); }
    [["story-ai-draft-btn", "draft", "Draft with AI"], ["story-ai-parse-btn", "parse", "Parse with AI"], ["story-ai-check-btn", "check", "Check with AI"]].forEach(function (b) {
      var btn = $(b[0]);
      if (!btn) return;
      btn.disabled = storyAiBusy;
      btn.textContent = storyAiBusyBtnLabel(b[1], b[2]);
    });
  }
  function storyAiStartBusy(kind) {
    storyAiBusy = true;
    storyAiBusyKind = kind;
    storyAiBusyIdx = 0;
    storyAiSetNote(storyAiBusyMessage(), false);
    renderStoryEditor();
    storyAiApplyBusyUi();
    if (storyAiBusyTimer) clearInterval(storyAiBusyTimer);
    storyAiBusyTimer = setInterval(function () {
      storyAiBusyIdx++;
      storyAiNote = storyAiBusyMessage();
      storyAiApplyBusyUi();
    }, 2200);
  }
  function storyAiStopBusy() {
    storyAiBusy = false;
    storyAiBusyKind = "";
    if (storyAiBusyTimer) { clearInterval(storyAiBusyTimer); storyAiBusyTimer = null; }
  }

  function storyAiReadPanelInputs() {
    var p = $("story-ai-premise");
    var v = $("story-ai-villain");
    var s = $("story-ai-setting");
    var im = $("story-ai-import");
    if (p) storyAiDraftInputs.premise = p.value;
    if (v) storyAiDraftInputs.villain = v.value;
    if (s) storyAiDraftInputs.setting = s.value;
    if (im) storyAiImportText = im.value;
  }

  // Applies an AI result ({ fields, visibility, uncertain }) to
  // the open story. Nothing is saved here: the editor re-renders
  // with the filled values and the DM checks them before saving.
  // Returns how many fields were filled in.
  function storyNormalizeSelect(def, v) {
    var t = String(v).trim().toLowerCase();
    for (var i = 0; i < (def.options || []).length; i++) {
      if (String(def.options[i][0]).toLowerCase() === t || String(def.options[i][1]).toLowerCase() === t) return def.options[i][0];
    }
    return null;
  }
  function storyAiApplyResult(data) {
    if (!currentStory || !data) return 0;
    var filled = 0;
    var f = data.fields || data;
    STORY_SCALAR_FIELDS.forEach(function (def) {
      var v = f[def.key] !== undefined ? f[def.key] : data[def.key];
      if (v === undefined || v === null) return;
      if (def.type === "number") { var n = parseInt(v, 10); if (!isNaN(n)) { currentStory[def.key] = n; filled++; } }
      else if (def.type === "select") { var nv = storyNormalizeSelect(def, v); if (nv !== null) { currentStory[def.key] = nv; filled++; } }
      else { currentStory[def.key] = String(v); filled++; }
    });
    Object.keys(STORY_LIST_DEFS).forEach(function (listKey) {
      var rows = f[listKey] !== undefined ? f[listKey] : data[listKey];
      if (rows && !Array.isArray(rows) && typeof rows === "object") rows = Object.keys(rows).map(function (k) { var r = rows[k]; if (r && typeof r === "object" && !r.name && !r.text && !r.objective && !r.goal) r = Object.assign({ name: k }, r); return r; });
      if (!Array.isArray(rows) || !rows.length) return;
      var def = STORY_LIST_DEFS[listKey];
      currentStory.fields[listKey] = rows.map(function (item) {
        var row = {};
        def.fields.forEach(function (fd) {
          var v = (item && typeof item === "object") ? item[fd.key] : undefined;
          if (fd.type === "select" && v !== undefined && v !== null) { var nv = storyNormalizeSelect(fd, v); row[fd.key] = nv === null ? "" : nv; }
          else row[fd.key] = (v !== undefined && v !== null) ? String(v) : "";
        });
        if (typeof item === "string") { var first = def.fields.filter(function (fd) { return fd.type !== "select" && fd.type !== "image" && fd.type !== "map" && fd.type !== "section"; })[0]; if (first) row[first.key] = item; }
        if (listKey === "locations" && item && !row.readaloud && item.read_aloud) row.readaloud = String(item.read_aloud);
        if (listKey === "secrets" && item && !row.found && item.how_found) row.found = String(item.how_found);
        if (listKey === "encounters" && item && typeof item === "object") {
          if (!row.objective) row.objective = String(item.name || item.title || item.description || "");
          if (!row.creatures && item.enemies) row.creatures = String(item.enemies);
          if (!row.terrain && item.tactics) row.terrain = String(item.tactics);
        }
        return row;
      });
      filled += rows.length;
    });
    if (data.visibility) Object.keys(data.visibility).forEach(function (k) { if (data.visibility[k] === "player" || data.visibility[k] === "dm") currentStory.visibility[k] = data.visibility[k]; });
    storyAiUncertain = Array.isArray(data.uncertain) ? data.uncertain.map(function (u) { return String(u); }) : [];
    if (filled > 0) storyMarkDirty();
    return filled;
  }

  function storyAiApplyChecklist(data) {
    if (!currentStory || !data || !data.checklist) return;
    STORY_CHECKLIST_DEFS.forEach(function (d) {
      if (typeof data.checklist[d.key] === "boolean") currentStory.checklist[d.key] = data.checklist[d.key];
    });
    storyChecklistEvidence = {};
    if (data.evidence) {
      STORY_CHECKLIST_DEFS.forEach(function (d) {
        if (data.evidence[d.key]) storyChecklistEvidence[d.key] = String(data.evidence[d.key]);
      });
    }
    // The AI ticked boxes the DM has not saved yet (fix-batch #27).
    storyMarkDirty();
  }

  function storyAiFieldsForChecklist() {
    var out = {};
    STORY_SCALAR_FIELDS.forEach(function (f) { out[f.key] = currentStory[f.key]; });
    Object.keys(STORY_LIST_DEFS).forEach(function (k) { out[k] = currentStory.fields[k] || []; });
    return out;
  }

  // No key saved: do not ask for one. Show the prompt to copy
  // into the DM's own AI, plus a box to paste the answer back.
  function storyAiShowFallback(kind, prompt) {
    storyAiFallbackKind = kind;
    storyAiFallbackPrompt = prompt;
    storyAiSetNote("No AI key is saved on your account. Copy the prompt below into your own AI, then paste the answer back.", false);
  }

  async function storyAiDraft() {
    if (storyAiBusy || !currentStory) return;
    collectStoryForm();
    storyAiReadPanelInputs();
    var premise = storyAiDraftInputs.premise.trim();
    var villain = storyAiDraftInputs.villain.trim();
    var setting = storyAiDraftInputs.setting.trim();
    if (!premise && !villain && !setting) {
      storyAiSetNote("Write a few lines of premise, villain, or setting first.", true);
      renderStoryEditor();
      return;
    }
    var prompt = storyAiDraftPrompt(premise, villain, setting, currentStory.level_min, currentStory.level_max, currentStory.party_size, currentStory.length, currentStory.start_level);
    storyAiStartBusy("draft");
    await loadAiConnection();
    if (!aiKeyAvailable()) {
      storyAiStopBusy();
      storyAiShowFallback("draft", prompt);
      renderStoryEditor();
      return;
    }
    var r = await callGeminiJson(prompt);
    storyAiStopBusy();
    if (!r.ok) {
      storyAiSetNote(r.message, true);
      renderStoryEditor();
      return;
    }
    var filled = storyAiApplyResult(r.data);
    storyAiSetNote("AI draft ready. Check each field, set Player-facing or DM-only, then save. " + filled + " fields filled in.", false);
    renderStoryEditor();
  }

  async function storyAiParse() {
    if (storyAiBusy || !currentStory) return;
    collectStoryForm();
    storyAiReadPanelInputs();
    var text = storyAiImportText.trim();
    if (!text) {
      storyAiSetNote("Paste an adventure first.", true);
      renderStoryEditor();
      return;
    }
    var prompt = storyAiParsePrompt(text);
    storyAiStartBusy("parse");
    await loadAiConnection();
    if (!aiKeyAvailable()) {
      storyAiStopBusy();
      storyAiShowFallback("parse", prompt);
      renderStoryEditor();
      return;
    }
    var r = await callGeminiJson(prompt);
    storyAiStopBusy();
    if (!r.ok) {
      storyAiSetNote(r.message, true);
      renderStoryEditor();
      return;
    }
    var filled = storyAiApplyResult(r.data);
    storyAiSetNote("Adventure parsed. Check each field, set Player-facing or DM-only, then save. " + filled + " fields filled in.", false);
    renderStoryEditor();
  }

  async function storyAiChecklist() {
    if (storyAiBusy || !currentStory) return;
    collectStoryForm();
    storyAiStartBusy("check");
    await loadAiConnection();
    if (!aiKeyAvailable()) {
      storyAiStopBusy();
      storyAiSetNote("No AI key is saved on your account, so tick the boxes by hand. Save a key in Settings to check with AI.", true);
      renderStoryEditor();
      return;
    }
    var prompt = storyAiChecklistPrompt(JSON.stringify(storyAiFieldsForChecklist(), null, 2));
    var r = await callGeminiJson(prompt);
    storyAiStopBusy();
    if (!r.ok) {
      storyAiSetNote(r.message, true);
      renderStoryEditor();
      return;
    }
    storyAiApplyChecklist(r.data);
    var found = STORY_CHECKLIST_DEFS.filter(function (d) { return currentStory.checklist[d.key]; }).length;
    storyAiSetNote(found === 0 ? "None of the six are in the story yet. Correct any ticks it got wrong." : found + " of 6 found. Correct any ticks it got wrong.", false);
    renderStoryEditor();
  }

  function storyAiCopyFallback() {
    var ta = $("story-ai-fallback-prompt");
    if (!ta) return;
    ta.focus();
    ta.select();
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(ta.value);
      else document.execCommand("copy");
    } catch (e) {}
    var note = $("story-ai-note");
    if (note) {
      note.className = "hint";
      note.textContent = "Prompt copied. Paste it into your AI, then paste the answer back below.";
    }
  }

  function storyAiApplyPasted() {
    var ta = $("story-ai-fallback-answer");
    var text = ta ? ta.value : "";
    storyAiFallbackAnswer = text;
    var data = parseAiJson(text);
    if (!data || !data.fields) {
      storyAiSetNote("That did not look like the AI's JSON answer. Paste the whole JSON answer and try again.", true);
      renderStoryEditor();
      return;
    }
    collectStoryForm();
    var filled = storyAiApplyResult(data);
    storyAiFallbackPrompt = "";
    storyAiFallbackKind = "";
    storyAiFallbackAnswer = "";
    storyAiSetNote("Pasted answer applied. Check each field, set Player-facing or DM-only, then save. " + filled + " fields filled in.", false);
    renderStoryEditor();
  }

  // The AI panel at the top of the story editor. Draft inputs and
  // the import box keep their values in module state, so adding a
  // row or changing a map does not wipe what the DM typed.
  function storyAiPanelHtml() {
    var hasKey = aiKeyAvailable();
    var html = '<h3>AI drafting</h3><div class="card">';
    html += '<p class="hint">Give the AI a few lines, or paste a whole adventure, and it drafts the fields below. You check every field before saving.</p>';
    if (!hasKey) html += '<p class="hint">No AI key is saved on your account. Drafting and parsing show a prompt you can copy into your own AI instead. Save a key in Settings to do it in the app.</p>';
    html += '<p class="' + (storyAiNoteIsError ? "error" : "hint") + '" id="story-ai-note">' + escapeHtml(storyAiNote) + '</p>';
    if (storyAiUncertain.length) {
      html += '<p class="hint">The AI was not sure about these. Check them before saving.</p><ul>' +
        storyAiUncertain.map(function (u) { return '<li>' + escapeHtml(u) + '</li>'; }).join("") + '</ul>';
    }
    html += '<label for="story-ai-premise">Premise (your idea)</label><textarea id="story-ai-premise" rows="2">' + escapeHtml(storyAiDraftInputs.premise) + '</textarea>';
    html += '<label for="story-ai-villain">Villain</label><textarea id="story-ai-villain" rows="2">' + escapeHtml(storyAiDraftInputs.villain) + '</textarea>';
    html += '<label for="story-ai-setting">Setting</label><textarea id="story-ai-setting" rows="2">' + escapeHtml(storyAiDraftInputs.setting) + '</textarea>';
    html += '<div class="row"><button type="button" id="story-ai-draft-btn"' + (storyAiBusy ? " disabled" : "") + '>' + escapeHtml(storyAiBusyBtnLabel("draft", "Draft with AI")) + '</button></div>';
    html += '<label for="story-ai-import">Or paste a whole adventure</label><textarea id="story-ai-import" rows="4">' + escapeHtml(storyAiImportText) + '</textarea>';
    html += '<p class="hint">The AI parses it into the fields. Photos or scans need text first.</p>';
    html += '<div class="row"><button type="button" id="story-ai-parse-btn"' + (storyAiBusy ? " disabled" : "") + '>' + escapeHtml(storyAiBusyBtnLabel("parse", "Parse with AI")) + '</button></div>';
    if (storyAiFallbackPrompt) {
      html += '<label for="story-ai-fallback-prompt">Prompt for your AI</label><textarea id="story-ai-fallback-prompt" rows="6" readonly>' + escapeHtml(storyAiFallbackPrompt) + '</textarea>';
      html += '<div class="row"><button type="button" id="story-ai-copy-btn">Copy prompt</button></div>';
      html += '<label for="story-ai-fallback-answer">Paste your AI\'s answer here</label><textarea id="story-ai-fallback-answer" rows="6">' + escapeHtml(storyAiFallbackAnswer) + '</textarea>';
      html += '<div class="row"><button type="button" id="story-ai-apply-btn">Apply pasted answer</button></div>';
    }
    html += '</div>';
    return html;
  }

  // Human-readable name for a story field key, for the "Shows in"
  // note on the adventure check. The AI names the field that shows
  // an element by its key, so the key is looked up against the
  // scalar fields, the list titles, and the list sub-fields. An
  // unknown key falls back to itself with underscores as spaces,
  // so it still reads plainly.
  function storyFieldLabel(key) {
    var found = null;
    STORY_SCALAR_FIELDS.forEach(function (f) { if (f.key === key) found = f.label; });
    if (found) return found;
    Object.keys(STORY_LIST_DEFS).forEach(function (listKey) {
      if (listKey === key) found = STORY_LIST_DEFS[listKey].title;
      STORY_LIST_DEFS[listKey].fields.forEach(function (f) { if (f.key === key) found = f.label; });
    });
    if (found) return found;
    return String(key).replace(/_/g, " ");
  }

  function storyChecklistHtml() {
    var html = '<h3>Adventure check</h3><div class="card">';
    html += '<p class="hint">The six things a good adventure has. The AI can fill these in from the fields, and you correct the ticks. Missing items only warn at Start, they never block it.</p>';
    STORY_CHECKLIST_DEFS.forEach(function (d) {
      var checked = currentStory.checklist && currentStory.checklist[d.key] === true;
      var ev = storyChecklistEvidence[d.key];
      html += '<div class="story-check-row"><div class="story-check-top"><label><input type="checkbox" id="story-check-' + d.key + '" data-story-check="' + d.key + '"' + (checked ? " checked" : "") + '><span>' + d.label + '</span></label>' + storyHelpBtnHtml("check." + d.key) + '</div>' + (ev ? '<p class="hint story-check-ev">Shows in: ' + escapeHtml(storyFieldLabel(ev)) + '</p>' : "") + '</div>';
    });
    html += '<div class="row"><button type="button" id="story-ai-check-btn"' + (storyAiBusy ? " disabled" : "") + '>' + escapeHtml(storyAiBusyBtnLabel("check", "Check with AI")) + '</button></div>';
    html += '</div>';
    return html;
  }

  // ---------- Board ----------

  function messageTag(body) {
    if (!body) return null;
    var clean = parseMoodTag(body).text; // mood tag first, then the type
    if (clean.indexOf("[Question] ") === 0) return { tag: "Question", cls: "tag-question", text: clean.slice(11) };
    if (clean.indexOf("[Decision] ") === 0) return { tag: "Decision", cls: "tag-decision", text: clean.slice(11) };
    if (clean.indexOf("[start of scene]") === 0) return { tag: "Scene start", cls: "tag-scene-start", text: clean.slice(16).replace(/^\s+/, "") };
    if (clean.indexOf("[end of scene]") === 0) return { tag: "Scene end", cls: "tag-scene-end", text: clean.slice(14).replace(/^\s+/, "") };
    return null;
  }

  async function loadMessages() {
    var list = $("messages-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("messages").select("*").eq("campaign_id", campaignId()).not("body", "like", "[AI chat]%").order("created_at", { ascending: false });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load messages.</p>';
      return;
    }
    if (!res.data.length) {
      autoMoodBoardRows = [];
      maybeAutoMoodFromAll();
      turnLogRows = [];
      rebuildAuthorFilter();
      list.innerHTML = '<p class="empty">No messages yet. Post the first one below.</p>';
      return;
    }
    // Music Auto (v271, v308): newest board entries drive the mood,
    // merged with the AI-chat DM narration (see maybeAutoMoodFromAll).
    autoMoodBoardRows = res.data.map(autoMoodRow).filter(function (r) { return !!r; });
    maybeAutoMoodFromAll();
    turnLogRows = res.data.slice();
    rebuildAuthorFilter();
    renderMessages();
  }

  // Search/filter (v321): the Turn Log is the one log with an
  // author on every entry, so it gets both a text search and an
  // author filter; the other logs get text search only (see below).
  // Rows are cached and re-rendered through the filter, so a poll
  // keeps whatever the reader typed. The query above stays
  // newest-first because the Auto-mood rows are built from it.
  var turnLogRows = [];
  function rebuildAuthorFilter() {
    var sel = $("messages-author");
    if (!sel) return;
    var cur = sel.value;
    var authors = [];
    turnLogRows.forEach(function (m) { if (m.author && authors.indexOf(m.author) === -1) authors.push(m.author); });
    authors.sort();
    sel.innerHTML = '<option value="">All authors</option>' + authors.map(function (a) {
      return '<option value="' + escapeHtml(a) + '"' + (a === cur ? ' selected' : '') + '>' + escapeHtml(a) + '</option>';
    }).join("");
  }
  function renderMessages() {
    var list = $("messages-list");
    if (!list) return;
    var q = ($("messages-search") ? $("messages-search").value : "").trim().toLowerCase();
    var author = $("messages-author") ? $("messages-author").value : "";
    // Chat order (v320): oldest at the top, newest at the bottom
    // right above the composer.
    var rows = turnLogRows.slice().reverse().filter(function (m) {
      if (author && m.author !== author) return false;
      if (!q) return true;
      var tag = messageTag(m.body);
      var bodyText = tag ? tag.text : parseMoodTag(m.body).text;
      return (String(m.author || "") + " " + bodyText).toLowerCase().indexOf(q) !== -1;
    });
    if (!rows.length) {
      list.innerHTML = '<p class="empty">' + (turnLogRows.length ? 'No messages match that search.' : 'No messages yet. Post the first one below.') + '</p>';
      return;
    }
    list.innerHTML = rows.map(function (m) {
      var tag = messageTag(m.body);
      var bodyText = tag ? tag.text : parseMoodTag(m.body).text;
      return '<div class="card">' +
        '<p class="meta">' + escapeHtml(m.author) + ' - ' + escapeHtml(fmtTime(m.created_at)) + '</p>' +
        (tag ? '<p><span class="badge ' + tag.cls + '">' + tag.tag + '</span></p>' : '') +
        '<p>' + escapeHtml(bodyText) + '</p>' +
        '</div>';
    }).join("");
  }

  async function postMessage(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    var author = $("message-author").value;
    var body = $("message-body").value.trim();
    if (!body) return;
    var type = $("message-type").value;
    if (type === "question") body = "[Question] " + body;
    if (type === "decision") body = "[Decision] " + body;
    if (type === "scene-start") body = "[start of scene] " + body;
    if (type === "scene-end") body = "[end of scene] " + body;
    var moodSel = $("message-mood");
    if (moodSel && moodSel.value) body = "[mood:" + moodSel.value + "] " + body;
    var res = await db.from("messages").insert({ campaign_id: campaignId(),  author: author, body: body });
    if (res.error) {
      appAlert("Could not post the message. Check the connection and try again.");
      return;
    }
    $("message-body").value = "";
    loadMessages();
  }

  // ---------- AI Chat ----------

  // The chat lives in the same messages table as the board, with the
  // "[AI chat] " prefix marking chat rows. The board query excludes
  // them, and the chat query only fetches them. The prefix is stripped
  // before rendering, so the player never sees it.
  var AI_CHAT_PREFIX = "[AI chat] ";
  // Hidden mood tag (v312): DM narration carries "[mood:town]" (or
  // travel/combat/dungeon/rest/opening) right after the "[AI chat] "
  // prefix, or first on a board post. The AI DM picks it for the scene
  // it is narrating — see the mood-tag rule in the DM Code
  // (dnd-campaign-couples/dm-code.md) and mood-tag-convention.md.
  // Auto reads the newest tag instead of guessing from keywords.
  // Players never see the tag: every renderer below strips it, the
  // auto-log trigger strips it, and TTS reads the stripped text.
  var MOOD_TAG_RE = /\[mood:(opening|travel|combat|dungeon|town|rest)\]/;
  function parseMoodTag(body) {
    if (!body) return { text: body || "", mood: null };
    var m = String(body).match(MOOD_TAG_RE);
    var mood = m ? m[1] : null;
    var text = String(body).replace(/\[mood:(opening|travel|combat|dungeon|town|rest)\]\s*/g, "");
    return { text: text, mood: mood };
  }
  var aiChatCache = {};

  // Chat scroll (v311): the list re-renders on every 15s poll, and it
  // used to snap to the bottom on every render, so reading a long
  // narration up top was impossible — a poll mid-read yanked the
  // reader down to the newest message. Now the scroll position is
  // the reader's: a render only scrolls to the bottom when the reader
  // was already near the bottom, or just sent a message, or just
  // opened the chat. When new messages arrive while the reader is
  // scrolled up, the position is kept and a "New messages" pill
  // appears above the composer instead; tapping it jumps to the
  // bottom. A render with no new messages restores the exact
  // position it had before, so a poll never moves the reader at all.
  var aiChatSig = "";
  var aiChatForceBottom = false;
  var aiChatHasUnseen = false;
  function aiChatNearBottom(list) {
    return list.scrollHeight - list.scrollTop - list.clientHeight <= 80;
  }
  function aiChatShowNewBtn(show) {
    var btn = $("aichat-new-btn");
    if (btn) btn.classList.toggle("hidden", !show);
  }
  function aiChatScrollToBottom() {
    var list = $("aichat-list");
    if (!list) return;
    list.scrollTop = list.scrollHeight;
    aiChatHasUnseen = false;
    aiChatShowNewBtn(false);
  }

  function aiChatText(body) {
    if (!body) return "";
    var text = body;
    if (text.indexOf(AI_CHAT_PREFIX) === 0) text = text.slice(AI_CHAT_PREFIX.length);
    return parseMoodTag(text).text;
  }

  async function loadAiChat() {
    var list = $("aichat-list");
    if (!list) return;
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("messages").select("*").eq("campaign_id", campaignId()).like("body", "[AI chat]%").order("created_at", { ascending: true });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load the chat.</p>';
      return;
    }
    // v311: note where the reader was before this render, and whether
    // the reader asked to be taken to the bottom (just opened the chat
    // or just sent a message). The flag is consumed here so a later
    // poll behaves normally.
    var wasNearBottom = aiChatNearBottom(list);
    var prevScrollTop = list.scrollTop;
    var prevSig = aiChatSig;
    var forceBottom = aiChatForceBottom;
    aiChatForceBottom = false;
    if (!res.data.length) {
      autoMoodAiRows = [];
      maybeAutoMoodFromAll();
      aiChatSig = "";
      aiChatHasUnseen = false;
      aiChatShowNewBtn(false);
      list.innerHTML = '<p class="empty">No messages yet. Say hello to the DM below.</p>';
      return;
    }
    aiChatCache = {};
    // Music Auto (v308): AI-chat DM narration feeds the mood too.
    autoMoodAiRows = res.data.map(autoMoodRow).filter(function (r) { return !!r; });
    maybeAutoMoodFromAll();
    list.innerHTML = res.data.map(function (m) {
      aiChatCache[m.id] = aiChatText(m.body);
      var isRick = m.author === "Rick";
      var playLabel = (m.id === aiChatPlayingId) ? "Pause" : (m.id === aiChatPausedId) ? "Resume" : "Play";
      return '<div class="aichat-bubble' + (isRick ? ' aichat-rick' : ' aichat-player') + '">' +
        '<p class="meta">' + escapeHtml(m.author) + ' - ' + escapeHtml(fmtTime(m.created_at)) + '</p>' +
        '<p>' + escapeHtml(aiChatText(m.body)) + '</p>' +
        (isRick ? '<button type="button" class="aichat-play" data-aichat-id="' + escapeHtml(String(m.id)) + '">' + playLabel + '</button>' : '') +
        '</div>';
    }).join("");
    // v311: decide where the reader lands after this render. Same
    // messages as before: put them back exactly where they were, so
    // a 15s poll never moves the reader. New messages and the reader
    // already near the bottom (or forced there): go to the bottom.
    // New messages and the reader up top reading: hold the position
    // and show the "New messages" pill instead of yanking them down.
    var newSig = res.data.length + ":" + res.data[res.data.length - 1].id;
    aiChatSig = newSig;
    if (newSig === prevSig) {
      list.scrollTop = prevScrollTop;
    } else if (wasNearBottom || forceBottom) {
      list.scrollTop = list.scrollHeight;
      aiChatHasUnseen = false;
      aiChatShowNewBtn(false);
    } else {
      list.scrollTop = prevScrollTop;
      aiChatHasUnseen = true;
      aiChatShowNewBtn(true);
    }
  }

  async function postAiChat(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    var author = $("aichat-author").value;
    var text = $("aichat-body").value.trim();
    if (!text) return;
    var res = await db.from("messages").insert({ campaign_id: campaignId(),  author: author, body: AI_CHAT_PREFIX + text });
    if (res.error) {
      appAlert("Could not send the message. Check the connection and try again.");
      return;
    }
    $("aichat-body").value = "";
    // v311: the reader just sent this message, so the render that
    // follows takes them to the bottom to see it land.
    aiChatForceBottom = true;
    loadAiChat();
  }

  // Reads a Rick reply aloud with the browser speech synthesis.
  // Tapping Play on a reply starts it and turns the button into
  // Pause; tapping Pause pauses it, and tapping again resumes it.
  // Tapping Play on another reply stops the one already playing.
  // Uses the narration voice picked in the AI Chat tab, when one is set.
  // iOS Safari needs resume() and a short pause after cancel(), or it
  // silently drops the new utterance, so a speak that follows a cancel
  // waits a beat first. Long replies are spoken sentence by sentence,
  // which keeps iOS Safari from garbling long utterances.
  var aiChatPlayingId = null;
  var aiChatPausedId = null;
  var aiChatSpeechToken = 0;

  function aiChatSetPlayLabel(id, label) {
    var btn = document.querySelector('[data-aichat-id="' + id + '"]');
    if (btn) btn.textContent = label;
  }

  function aiChatSpeakChunks(synth, text, voice, id, token) {
    var chunks = text.match(/[^.!?]+[.!?]+["')\]]*\s*|[^.!?]+$/g) || [text];
    chunks = chunks.map(function (c) { return c.trim(); }).filter(function (c) { return c.length > 0; });
    var i = 0;
    function speakNext() {
      if (token !== aiChatSpeechToken) return;
      if (i >= chunks.length) {
        aiChatPlayingId = null;
        aiChatPausedId = null;
        aiChatSetPlayLabel(id, "Play");
        return;
      }
      var utter = new SpeechSynthesisUtterance(chunks[i]);
      if (voice) utter.voice = voice;
      utter.onend = function () {
        if (token !== aiChatSpeechToken) return;
        i++;
        speakNext();
      };
      utter.onerror = function () {
        if (token !== aiChatSpeechToken) return;
        aiChatPlayingId = null;
        aiChatPausedId = null;
        aiChatSetPlayLabel(id, "Play");
      };
      synth.speak(utter);
    }
    speakNext();
  }

  function aiChatPlay(id) {
    if (!("speechSynthesis" in window)) {
      appAlert("This browser does not support reading aloud.");
      return;
    }
    var synth = window.speechSynthesis;
    if (aiChatPlayingId === id) {
      synth.pause();
      aiChatPausedId = id;
      aiChatPlayingId = null;
      aiChatSetPlayLabel(id, "Resume");
      return;
    }
    if (aiChatPausedId === id) {
      synth.resume();
      aiChatPlayingId = id;
      aiChatPausedId = null;
      aiChatSetPlayLabel(id, "Pause");
      return;
    }
    var text = aiChatCache[id];
    if (!text) return;
    if (aiChatPlayingId) aiChatSetPlayLabel(aiChatPlayingId, "Play");
    if (aiChatPausedId) aiChatSetPlayLabel(aiChatPausedId, "Play");
    aiChatPlayingId = null;
    aiChatPausedId = null;
    aiChatSpeechToken++;
    var token = aiChatSpeechToken;
    synth.resume();
    var voice = aiChatChosenVoice();
    if (synth.speaking || synth.pending) {
      synth.cancel();
      setTimeout(function () { aiChatSpeakChunks(synth, text, voice, id, token); }, 120);
    } else {
      aiChatSpeakChunks(synth, text, voice, id, token);
    }
    aiChatPlayingId = id;
    aiChatSetPlayLabel(id, "Pause");
  }

  // Narration voice picker for the AI Chat. Lists the voices on this
  // device, remembers the pick per device, and uses it when a Rick
  // reply is played aloud. Voices load asynchronously, so the list is
  // filled again when the browser reports them. The voice list is
  // filtered to the device language by default, with a language
  // dropdown to see the other languages.
  var AI_CHAT_VOICE_KEY = "hub-aichat-voice";
  var AI_CHAT_VOICE_LANG_KEY = "hub-aichat-voice-lang";

  function aiChatSavedVoiceURI() {
    try { return window.localStorage.getItem(AI_CHAT_VOICE_KEY) || ""; } catch (e) { return ""; }
  }

  function aiChatDeviceLang() {
    var lang = (navigator.language || "en").toLowerCase();
    return lang.split("-")[0];
  }

  function aiChatSavedVoiceLang() {
    try { return window.localStorage.getItem(AI_CHAT_VOICE_LANG_KEY) || ""; } catch (e) { return ""; }
  }

  function aiChatVoiceLang() {
    var saved = aiChatSavedVoiceLang();
    if (saved) return saved;
    return aiChatDeviceLang();
  }

  function aiChatLangName(code) {
    try {
      if ("Intl" in window && Intl.DisplayNames) {
        return new Intl.DisplayNames([navigator.language || "en"], { type: "language" }).of(code);
      }
    } catch (e) {}
    return code;
  }

  function aiChatPopulateLangs(voices) {
    var langSel = $("aichat-voice-lang");
    if (!langSel) return;
    var seen = {};
    var codes = [];
    voices.forEach(function (v) {
      var code = (v.lang || "").toLowerCase().split("-")[0];
      if (code && !seen[code]) { seen[code] = true; codes.push(code); }
    });
    codes.sort();
    var current = aiChatVoiceLang();
    langSel.innerHTML = "";
    var all = document.createElement("option");
    all.value = "";
    all.textContent = "All languages";
    langSel.appendChild(all);
    codes.forEach(function (code) {
      var opt = document.createElement("option");
      opt.value = code;
      opt.textContent = aiChatLangName(code);
      langSel.appendChild(opt);
    });
    langSel.value = current;
    if (langSel.value !== current) langSel.value = "";
  }

  function aiChatPopulateVoices() {
    var sel = $("aichat-voice");
    if (!sel || !("speechSynthesis" in window)) return;
    var voices = window.speechSynthesis.getVoices();
    aiChatPopulateLangs(voices);
    var lang = aiChatVoiceLang();
    var saved = aiChatSavedVoiceURI();
    sel.innerHTML = "";
    var def = document.createElement("option");
    def.value = "";
    def.textContent = "Default voice";
    sel.appendChild(def);
    voices.sort(function (a, b) {
      var sa = aiChatVoiceScore(a);
      var sb = aiChatVoiceScore(b);
      if (sa !== sb) return sa - sb;
      var na = (a.name || "").toLowerCase();
      var nb = (b.name || "").toLowerCase();
      return na < nb ? -1 : na > nb ? 1 : 0;
    });
    voices.forEach(function (v) {
      var code = (v.lang || "").toLowerCase().split("-")[0];
      if (lang && code !== lang) return;
      var opt = document.createElement("option");
      opt.value = v.voiceURI;
      opt.textContent = v.name + (v.lang ? " (" + v.lang + ")" : "");
      sel.appendChild(opt);
    });
    sel.value = saved;
    if (sel.value !== saved) sel.value = "";
  }

  // Best voices first in the picker: Enhanced or Premium voices, then
  // on-device voices, then the rest.
  function aiChatVoiceScore(v) {
    var name = (v.name || "").toLowerCase();
    if (name.indexOf("enhanced") !== -1 || name.indexOf("premium") !== -1) return 0;
    if (v.localService) return 1;
    return 2;
  }

  function aiChatChosenVoice() {
    if (!("speechSynthesis" in window)) return null;
    var uri = aiChatSavedVoiceURI();
    if (!uri) return null;
    var voices = window.speechSynthesis.getVoices();
    for (var i = 0; i < voices.length; i++) {
      if (voices[i].voiceURI === uri) return voices[i];
    }
    return null;
  }

  // Dictation with the browser speech recognition (Chrome and Safari).
  // The transcript is appended to the message box, so the player can
  // check it before sending.
  var aiChatRecognizing = false;
  var aiChatRecognition = null;

  function aiChatDictate() {
    var status = $("aichat-dictate-status");
    var btn = $("aichat-dictate");
    var SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) {
      if (status) status.textContent = "Dictation is not supported in this browser. Type your message instead.";
      return;
    }
    if (aiChatRecognizing && aiChatRecognition) {
      aiChatRecognition.stop();
      return;
    }
    var rec = new SR();
    aiChatRecognition = rec;
    rec.lang = "en-US";
    rec.interimResults = false;
    rec.maxAlternatives = 1;
    rec.onresult = function (ev) {
      var transcript = "";
      for (var i = ev.resultIndex; i < ev.results.length; i++) {
        if (ev.results[i].isFinal) transcript += ev.results[i][0].transcript;
      }
      if (transcript) {
        var box = $("aichat-body");
        box.value = (box.value ? box.value + " " : "") + transcript.trim();
        box.focus();
      }
    };
    rec.onend = function () {
      aiChatRecognizing = false;
      if (status) status.textContent = "";
      if (btn) btn.textContent = "Dictate";
    };
    rec.onerror = function () {
      aiChatRecognizing = false;
      if (status) status.textContent = "Dictation did not hear anything. Try again.";
      if (btn) btn.textContent = "Dictate";
    };
    try {
      rec.start();
      aiChatRecognizing = true;
      if (status) status.textContent = "Listening... tap Dictate again to stop.";
      if (btn) btn.textContent = "Stop";
    } catch (e) {
      aiChatRecognizing = false;
      if (status) status.textContent = "Dictation could not start in this browser.";
    }
  }

  // ---------- Push notifications ----------

  var pushRegistration = null;

  function urlBase64ToUint8Array(base64) {
    var padding = "=".repeat((4 - base64.length % 4) % 4);
    var base64url = (base64 + padding).replace(/\-/g, "+").replace(/_/g, "/");
    var raw = window.atob(base64url);
    var out = new Uint8Array(raw.length);
    for (var i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
    return out;
  }

  function pushSupported() {
    return "serviceWorker" in navigator && "PushManager" in window &&
      "Notification" in window && !!CONFIG.VAPID_PUBLIC_KEY;
  }

  async function setupPush() {
    var status = $("push-status");
    var btn = $("push-toggle");
    // The device list is database only, so it loads even when this
    // browser cannot do push: a phone can manage the PC and back.
    await refreshPushDevices();
    if (!pushSupported()) {
      status.textContent = "Notifications are not supported in this browser. On iPhone, open the Table from the home screen app and try again.";
      btn.disabled = true;
      return;
    }
    try {
      pushRegistration = await navigator.serviceWorker.register("sw.js");
    } catch (e) {
      status.textContent = "Could not set up notifications on this device.";
      btn.disabled = true;
      return;
    }
    btn.addEventListener("click", togglePush);
    await refreshPushStatus();
  }

  async function refreshPushStatus() {
    var status = $("push-status");
    var btn = $("push-toggle");
    var sub = await pushRegistration.pushManager.getSubscription();
    if (!sub) {
      status.textContent = "Notifications are off on this device.";
      btn.textContent = "Turn on notifications";
      return;
    }
    var res = await db.from("push_subscriptions").select("label,enabled").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
    if (res.error && (res.error.code === "42703" || (res.error.message && res.error.message.indexOf("enabled") !== -1))) {
      // The enabled column is not in the database yet (the
      // migration has not run): fall back to the label alone.
      res = await db.from("push_subscriptions").select("label").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
    }
    var label = res.data && res.data.length ? res.data[0].label : "this device";
    var paused = res.data && res.data.length && res.data[0].enabled === false;
    if (paused) {
      status.textContent = "Notifications are paused for " + label + " on this device. Turn them back on here or with the device toggle below.";
      btn.textContent = "Turn on notifications";
      return;
    }
    status.textContent = "Notifications are on for " + label + " on this device.";
    btn.textContent = "Turn off notifications";
  }

  // The Notifications device list: every subscription in this
  // campaign, with an on/off toggle each. A toggle flips the
  // enabled flag in the database, it does not unsubscribe the
  // device, so turning it back on needs no permission dance.
  // The list renders even when this browser cannot do push, so a
  // phone can pause the PC and the other way around.
  var pushEnabledColumn = true;
  async function refreshPushDevices() {
    var list = $("push-devices");
    var note = $("push-devices-note");
    if (!list) return;
    if (!configured) {
      list.innerHTML = "";
      return;
    }
    if (!currentUser) {
      // Signed out: the owner-only policy returns no rows anyway,
      // so leave the list blank instead of saying "No devices yet".
      list.innerHTML = "";
      if (note) note.textContent = "";
      return;
    }
    var res = await db.from("push_subscriptions").select("id,label,endpoint,enabled").eq("user_id", currentUser.id).order("created_at", { ascending: true });
    if (res.error && (res.error.code === "42703" || (res.error.message && res.error.message.indexOf("enabled") !== -1))) {
      // The enabled column is not in the database yet (the
      // migration has not run): fall back to the list without it,
      // toggles off until it lands.
      pushEnabledColumn = false;
      res = await db.from("push_subscriptions").select("id,label,endpoint").eq("user_id", currentUser.id).order("created_at", { ascending: true });
    }
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load the devices.</p>';
      return;
    }
    var myEndpoint = null;
    try {
      if (pushRegistration) {
        var mySub = await pushRegistration.pushManager.getSubscription();
        if (mySub) myEndpoint = mySub.endpoint;
      }
    } catch (e) {}
    if (!res.data.length) {
      list.innerHTML = '<p class="empty">No devices yet. Turn notifications on from any device to add one here.</p>';
      if (note) note.textContent = "";
      return;
    }
    list.innerHTML = res.data.map(function (d) {
      var on = d.enabled !== false;
      var mine = myEndpoint && d.endpoint === myEndpoint;
      return '<div class="row push-device-row"><span>' + escapeHtml(d.label) + (mine ? ' <span class="hint">(this device)</span>' : '') + '</span>' +
        '<button type="button" class="push-switch" data-push-id="' + escapeHtml(String(d.id)) + '" aria-pressed="' + on + '"' + (pushEnabledColumn ? '' : ' disabled') + '><span class="push-switch-knob"></span><span class="push-switch-label">' + (on ? "On" : "Off") + '</span></button></div>';
    }).join("");
    if (note) note.textContent = pushEnabledColumn ? "" : "Device toggles need a small database update first. Ask the site admin for the migration file.";
    list.querySelectorAll("[data-push-id]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var turningOn = btn.getAttribute("aria-pressed") !== "true";
        var up = await db.from("push_subscriptions").update({ enabled: turningOn }).eq("id", btn.dataset.pushId);
        if (up.error) {
          var status = $("push-status");
          if (status) status.textContent = "Could not change that device. Check the connection and try again.";
          return;
        }
        await refreshPushDevices();
        if (pushRegistration) await refreshPushStatus();
      });
    });
  }

  async function togglePush() {
    var status = $("push-status");
    var btn = $("push-toggle");
    var sub = await pushRegistration.pushManager.getSubscription();
    if (sub) {
      var row = await db.from("push_subscriptions").select("id,enabled").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
      if (row.data && row.data.length && row.data[0].enabled === false) {
        // Paused from the device list: turn it back on without
        // the permission dance, the browser subscription is intact.
        await db.from("push_subscriptions").update({ enabled: true }).eq("id", row.data[0].id);
        await refreshPushStatus();
        await refreshPushDevices();
        return;
      }
      await sub.unsubscribe();
      await db.from("push_subscriptions").delete().eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint);
      await refreshPushStatus();
      await refreshPushDevices();
      return;
    }
    var label = ($("push-label").value || "").trim();
    if (!label) {
      status.textContent = "Type a name first, for example Angela, so new posts do not notify you about your own messages.";
      return;
    }
    if (Notification.permission === "denied") {
      status.textContent = "Notifications are blocked for this site. Allow them in your device settings, then try again.";
      return;
    }
    var permission = await Notification.requestPermission();
    if (permission !== "granted") {
      status.textContent = "Notifications need permission to work.";
      return;
    }
    try {
      var newSub = await pushRegistration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: urlBase64ToUint8Array(CONFIG.VAPID_PUBLIC_KEY)
      });
      var json = newSub.toJSON();
      // Upsert on the endpoint: a device has one subscription, and
      // switching campaigns moves it to the campaign in view, so push
      // routing follows the campaign, not the device's first campaign.
      var res = await db.from("push_subscriptions").upsert({ campaign_id: campaignId(),
        user_id: currentUser.id,
        label: label,
        endpoint: json.endpoint,
        p256dh: json.keys.p256dh,
        auth: json.keys.auth
      }, { onConflict: "endpoint" });
      if (res.error) throw new Error(res.error.message);
      await refreshPushStatus();
      await refreshPushDevices();
    } catch (e) {
      status.textContent = "Could not turn on notifications. Check the connection and try again.";
    }
  }

  // ---------- Campaign Log ----------

  async function loadLogEntries() {
    var list = $("log-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("log_entries").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load the log.</p>';
      return;
    }
    if (!res.data.length) {
      logEntryRows = [];
      logEntryEffects = {};
      list.innerHTML = '<p class="empty">No log entries yet.</p>';
      return;
    }
    var effectsByLog = {};
    var effRes = await db.from("log_effects").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: true });
    if (!effRes.error && effRes.data) {
      effRes.data.forEach(function (fx) {
        (effectsByLog[fx.log_id] = effectsByLog[fx.log_id] || []).push(fx);
      });
    }
    logEntryRows = res.data.slice();
    logEntryEffects = effectsByLog;
    renderLogEntries();
  }

  // Search (v321): text search over title + body. Log entries have
  // no author field — they are written by the DM or auto-logged from
  // a board/chat post — so there is no author filter here; the Turn
  // Log is where entries carry a who.
  var logEntryRows = [];
  var logEntryEffects = {};
  function renderLogEntries() {
    var list = $("log-list");
    if (!list) return;
    var q = ($("log-search") ? $("log-search").value : "").trim().toLowerCase();
    // Chat order (v320): oldest at the top, newest at the bottom
    // right above the composer.
    var rows = logEntryRows.slice().reverse().filter(function (entry) {
      if (!q) return true;
      return (String(entry.title || "") + " " + String(entry.body || "")).toLowerCase().indexOf(q) !== -1;
    });
    if (!rows.length) {
      list.innerHTML = '<p class="empty">' + (logEntryRows.length ? 'No log entries match that search.' : 'No log entries yet.') + '</p>';
      return;
    }
    list.innerHTML = rows.map(function (entry) {
      var fxs = logEntryEffects[entry.id] || [];
      var fxHtml = fxs.length
        ? '<p class="meta">Changes: ' + fxs.map(function (fx) { return escapeHtml(effectText(fx)); }).join(" · ") + '</p>'
        : '';
      return '<div class="card">' +
        '<p class="meta">' + escapeHtml(fmtTime(entry.created_at)) + '</p>' +
        '<p class="title">' + escapeHtml(entry.title) + '</p>' +
        (entry.is_mechanics ? '<p class="meta">Mechanics note</p>' : '') +
        '<p>' + escapeHtml(entry.body) + '</p>' + fxHtml +
        '</div>';
    }).join("");
  }

  // ---------- Campaign State (what the AIs read) ----------

  // Campaign State is PER CAMPAIGN (v314): one file per campaign,
  // campaign-state-<campaign_id>.json, with campaign-state.json
  // mirroring the table's active campaign for older readers. The old
  // code only ever read the one file, and only for the completed
  // Frozen Sick campaign, so Dragon never had a State and the file
  // froze on 2026-11-25. A file whose campaign_id does not match the
  // campaign asked for is never used: a stale mirror is worse than
  // no state at all.
  async function fetchCampaignState(id) {
    if (!id) throw new Error("no active campaign");
    var res = await fetch("campaign-state-" + id + ".json?t=" + Date.now());
    if (res.ok) {
      var s = await res.json();
      if (!s.campaign_id || s.campaign_id === id) return s;
      throw new Error("state file is for another campaign");
    }
    var mirror = await fetch("campaign-state.json?t=" + Date.now());
    if (!mirror.ok) throw new Error("state fetch failed");
    var m = await mirror.json();
    if (m.campaign_id && m.campaign_id !== id) throw new Error("state file is for another campaign");
    return m;
  }

  async function fetchCampaignArchive(id) {
    var res = await fetch("campaign-state-archive-" + id + ".json?t=" + Date.now());
    if (!res.ok) throw new Error("archive fetch failed");
    return await res.json();
  }

  async function loadState() {
    var wrap = $("state-current");
    var arch = $("state-archive");
    if (!wrap) return;
    if (!campaignId()) {
      // v330: retry (limited, with the reason shown), never a blank
      // no-state and never the finished story.
      if (arch) arch.innerHTML = '<p class="empty">No archive for this campaign yet.</p>';
      var found = await ensureActiveCampaign(wrap);
      if (!found) { showCampaignResolveFailed(wrap, loadState, "state-retry-btn"); return; }
    }
    wrap.innerHTML = '<p class="empty">Loading state...</p>';
    try {
      var s = await fetchCampaignState(campaignId());
      wrap.innerHTML = renderState(s);
    } catch (e) {
      wrap.innerHTML = '<p class="empty">No campaign state yet for this story. The State is written as you play; check back after the next scene.</p>';
    }
    if (!arch) return;
    try {
      var a = await fetchCampaignArchive(campaignId());
      arch.innerHTML = renderArchive(a);
    } catch (e) {
      arch.innerHTML = '<p class="empty">No archive for this campaign yet.</p>';
    }
  }

  function renderState(s) {
    var h = "";
    if (s.location) h += '<div class="card"><p class="title">Where we are</p><p>' + escapeHtml(s.location) + '</p></div>';
    if (s.situation) h += '<div class="card"><p class="title">Situation</p><p>' + escapeHtml(s.situation) + '</p></div>';
    if (s.current_goal) h += '<div class="card"><p class="title">Current goal</p><p>' + escapeHtml(s.current_goal) + '</p></div>';
    if (s.open_threads && s.open_threads.length) {
      h += '<div class="card"><p class="title">Open threads</p><ul>' + s.open_threads.map(function (t) { return '<li>' + escapeHtml(t) + '</li>'; }).join("") + '</ul></div>';
    }
    if (s.waiting_on) h += '<div class="card"><p class="title">Waiting on</p><p>' + escapeHtml(s.waiting_on) + '</p></div>';
    if (s.key_facts && s.key_facts.length) {
      h += '<div class="card"><p class="title">Key facts</p><ul>' + s.key_facts.map(function (t) { return '<li>' + escapeHtml(t) + '</li>'; }).join("") + '</ul></div>';
    }
    if (s.party && s.party.length) {
      h += '<div class="card"><p class="title">Party</p><ul>' + s.party.map(function (p) { return '<li>' + escapeHtml(p.name) + ', HP ' + escapeHtml(p.hp) + ', XP ' + p.xp + ', level ' + p.level + '</li>'; }).join("") + '</ul></div>';
    }
    if (s.last_scene) h += '<p class="hint">Last scene: ' + escapeHtml(s.last_scene) + (s.updated_at ? ', updated ' + escapeHtml(fmtTime(s.updated_at)) : '') + '</p>';
    return h || '<p class="empty">No state yet.</p>';
  }

  function renderArchive(a) {
    if (!a || !a.length) return '<p class="empty">Nothing archived yet.</p>';
    var items = a.slice().reverse();
    return items.map(function (sc) {
      var h = '<div class="card"><p class="title">' + escapeHtml(sc.scene) + ', ' + escapeHtml(sc.date || "") + '</p>';
      if (sc.facts && sc.facts.length) {
        h += '<ul>' + sc.facts.map(function (f) { return '<li>' + escapeHtml(f) + '</li>'; }).join("") + '</ul>';
      }
      if (sc.changes) {
        h += '<p class="title">Changes</p><ul>';
        if (sc.changes.xp) h += '<li>XP: ' + escapeHtml(sc.changes.xp) + '</li>';
        if (sc.changes.gold) h += '<li>Gold: ' + escapeHtml(sc.changes.gold) + '</li>';
        if (sc.changes.items) sc.changes.items.forEach(function (it) { h += '<li>' + escapeHtml(it) + '</li>'; });
        h += '</ul>';
      }
      h += '</div>';
      return h;
    }).join("");
  }

  // ---------- Log entry effects ----------

  var logEffectsReady = false;

  function signedNum(n) {
    n = n || 0;
    return (n >= 0 ? "+" : "") + n;
  }

  function effectTargetName(target) {
    if (target === "party") return "Party";
    if (charByPlayer[target] && charByPlayer[target].name) return charByPlayer[target].name;
    return playerLabel(target);
  }

  function effectText(fx) {
    var who = effectTargetName(fx.target);
    if (fx.kind === "xp") return who + " " + signedNum(fx.amount) + " XP";
    if (fx.kind === "gold") return who + " " + signedNum(fx.amount) + " gold";
    if (fx.kind === "hp") return who + " " + signedNum(fx.amount) + " HP";
    if (fx.kind === "temp_hp") return who + " temp HP set to " + fx.amount;
    if (fx.kind === "level") return who + " is now level " + fx.amount;
    if (fx.kind === "add_item") return who + " gained: " + fx.item;
    if (fx.kind === "remove_item") return who + " lost: " + fx.item;
    return who + " " + fx.kind;
  }

  async function setupLogEffects() {
    var box = $("log-effects");
    if (!box) return;
    if (!isActingDm()) return; // log effects change character stats: DM-only
    var res = await db.from("log_effects").select("id").eq("campaign_id", campaignId()).limit(1);
    if (res.error) return; // table not there yet (SQL not run): leave the section hidden
    logEffectsReady = true;
    box.classList.remove("hidden");
    $("log-effect-add").addEventListener("click", addLogEffectRow);
  }

  function addLogEffectRow() {
    var row = document.createElement("div");
    row.className = "effect-row";
    var sources = charPlayers.length ? charPlayers : PLAYERS;
    var targetOpts = '<option value="party">Full party</option>' + sources.map(function (p) {
      return '<option value="' + p.player + '">' + escapeHtml(effectTargetName(p.player)) + '</option>';
    }).join("");
    row.innerHTML =
      '<select class="effect-target">' + targetOpts + '</select>' +
      '<select class="effect-kind">' +
        '<option value="xp">XP</option>' +
        '<option value="gold">Gold</option>' +
        '<option value="hp">HP</option>' +
        '<option value="temp_hp">Temp HP (set)</option>' +
        '<option value="add_item">Add item</option>' +
        '<option value="remove_item">Remove item</option>' +
        '<option value="level">Set level</option>' +
      '</select>' +
      '<input type="number" class="effect-value" placeholder="+/- amount">' +
      '<button type="button" class="effect-remove" title="Remove this change">x</button>';
    row.querySelector(".effect-kind").addEventListener("change", function (ev) {
      var v = row.querySelector(".effect-value");
      var itemKind = ev.target.value === "add_item" || ev.target.value === "remove_item";
      var next = document.createElement("input");
      next.className = "effect-value";
      if (itemKind) { next.type = "text"; next.placeholder = "Item name"; }
      else { next.type = "number"; next.placeholder = "+/- amount"; }
      v.replaceWith(next);
    });
    row.querySelector(".effect-remove").addEventListener("click", function () { row.remove(); });
    $("log-effect-rows").appendChild(row);
  }

  function clearLogEffectRows() { $("log-effect-rows").innerHTML = ""; }

  function readLogEffectRows() {
    var rows = document.querySelectorAll("#log-effect-rows .effect-row");
    var out = [];
    rows.forEach(function (row) {
      var target = row.querySelector(".effect-target").value;
      var kind = row.querySelector(".effect-kind").value;
      var val = row.querySelector(".effect-value").value.trim();
      if (!val) return;
      var fx = { target: target, kind: kind, amount: null, item: null };
      if (kind === "add_item" || kind === "remove_item") fx.item = val;
      else fx.amount = parseInt(val, 10);
      if (fx.amount !== null && isNaN(fx.amount)) return;
      out.push(fx);
    });
    return out;
  }

  // The patch, kind, and detail for one log effect on one character
  // row. Returns null when the effect does not apply.
  function logEffectCalc(fx, c) {
    var patch = {};
    var kind = null, detail = "";
    if (fx.kind === "xp") { patch.xp = (c.xp || 0) + (fx.amount || 0); kind = "xp"; detail = "Log: +" + (fx.amount || 0) + " XP"; }
    else if (fx.kind === "gold") { patch.gold = (c.gold || 0) + (fx.amount || 0); kind = "gold"; detail = "Log: +" + (fx.amount || 0) + " gold"; }
    else if (fx.kind === "hp") {
      var hp = (c.hp || 0) + (fx.amount || 0);
      if (hp < 0) hp = 0;
      if (c.max_hp !== null && c.max_hp !== undefined && hp > c.max_hp) hp = c.max_hp;
      patch.hp = hp; kind = "hp"; detail = "Log: HP " + (c.hp || 0) + " → " + hp;
    }
    else if (fx.kind === "temp_hp") { patch.temp_hp = fx.amount || 0; kind = "temp_hp"; detail = "Log: " + (fx.amount || 0) + " temp HP"; }
    else if (fx.kind === "level") { patch.level = fx.amount; kind = "level"; detail = "Log: level → " + fx.amount; }
    else if (fx.kind === "add_item" && fx.item) {
      patch.inventory = (c.inventory || "").trim() ? (c.inventory || "") + "\n" + fx.item : fx.item;
      kind = "item"; detail = "Log: gained " + fx.item;
    }
    else if (fx.kind === "remove_item" && fx.item) {
      var lines = (c.inventory || "").split("\n").filter(function (l) { return l.trim().toLowerCase() !== fx.item.trim().toLowerCase(); });
      patch.inventory = lines.join("\n");
      kind = "item"; detail = "Log: lost " + fx.item;
    }
    if (!kind) return null;
    return { patch: patch, kind: kind, detail: detail, amount: fx.amount || null };
  }

  // Step 3: log effects go through apply_character_change, so an XP
  // or gold award is logged on the card. Each target is re-read right
  // before the call; on a stale error it re-reads once and retries
  // with the fresh row (the patch is recomputed from the fresh row).
  async function applyLogEffect(fx) {
    if (!isActingDm()) return; // log effects change character stats: DM-only
    var targets = fx.target === "party"
      ? (charPlayers.length ? charPlayers.map(function (p) { return p.player; }) : PLAYERS.map(function (p) { return p.player; }))
      : [fx.target];
    for (var i = 0; i < targets.length; i++) {
      if (isNpcPlayer(targets[i]) && (fx.kind === "xp" || fx.kind === "gold" || fx.kind === "level")) continue;
      var row = await readCharRow(targets[i]);
      if (!row) continue;
      var calc = logEffectCalc(fx, row);
      if (!calc) continue;
      var result = await callApplyChange(row.id, calc.patch, row.revision, calc.kind, calc.detail, calc.amount, "log");
      if (!result.ok && result.stale) {
        var row2 = await readCharRow(targets[i]);
        if (!row2) continue;
        var calc2 = logEffectCalc(fx, row2);
        if (!calc2) continue;
        result = await callApplyChange(row2.id, calc2.patch, row2.revision, calc2.kind, calc2.detail, calc2.amount, "log");
      }
      if (!result.ok) {
        appAlert("A log effect did not apply to " + targets[i] + ": " + (result.error || "unknown error"));
      }
    }
  }

  async function addLogEntry(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // the campaign log is written by the DM
    var title = $("log-title").value.trim();
    var body = $("log-body").value.trim();
    if (!title || !body) return;
    // No "mechanics note" checkbox any more (v313): whether an entry
    // starts the campaign is decided by the entry itself, not by a
    // toggle the DM has to remember — see recruitmentLocked().
    var entryData = { campaign_id: campaignId(), title: title, body: body };
    if (logAreaMapReady) {
      var areaMapSel = $("log-area-map");
      if (areaMapSel && areaMapSel.value) entryData.area_map_url = areaMapSel.value;
    }
    var res = await db.from("log_entries").insert(entryData).select("id").single();
    if (res.error || !res.data) {
      appAlert("Could not add the entry. Check the connection and try again.");
      return;
    }
    var effects = logEffectsReady ? readLogEffectRows() : [];
    if (effects.length) {
      var ok = true;
      for (var i = 0; i < effects.length; i++) {
        var fx = effects[i];
        fx.log_id = res.data.id;
        fx.campaign_id = campaignId();
        var ins = await db.from("log_effects").insert(fx);
        if (ins.error) { ok = false; break; }
        await applyLogEffect(fx);
      }
      if (!ok) appAlert("Entry saved, but its character changes did not apply. Check the connection and try again.");
    }
    var locations = partyLocationsReady ? readLogLocationRows() : [];
    if (locations.length) {
      for (var j = 0; j < locations.length; j++) {
        locations[j].log_id = res.data.id;
        locations[j].campaign_id = campaignId();
        await db.from("party_locations").insert(locations[j]);
        await db.from("map_markers").update({ visited: true }).eq("campaign_id", campaignId()).eq("id", locations[j].marker_id);
        var mkRes = await db.from("map_markers").select("label").eq("campaign_id", campaignId()).eq("id", locations[j].marker_id).single();
        if (!mkRes.error && mkRes.data) {
          var npcRes = await db.from("npcs").select("id, name").eq("campaign_id", campaignId()).eq("kind", "Place");
          if (!npcRes.error && npcRes.data) {
            var match = npcRes.data.find(function (n) { return normName(n.name) === normName(mkRes.data.label); });
            if (match) await db.from("npcs").update({ visited: true }).eq("campaign_id", campaignId()).eq("id", match.id);
          }
        }
      }
    }
    $("log-title").value = "";
    $("log-body").value = "";
    if ($("log-area-map")) $("log-area-map").value = "";
    clearLogEffectRows();
    clearLogLocationRows();
    loadLogEntries();
    loadCharacters();
    loadPartyLocations();
    loadCurrentArea();
  }

  // ---------- Party locations ----------

  var locationOptionsHtml = '<option value="">Where?</option>';

  async function setupPartyLocations() {
    var res = await db.from("party_locations").select("id").eq("campaign_id", campaignId()).limit(1);
    if (res.error) return; // table not there yet (SQL not run): leave the section hidden
    partyLocationsReady = true;
    var box = $("log-locations");
    if (box) box.classList.remove("hidden");
    var addBtn = $("log-location-add");
    if (addBtn) addBtn.addEventListener("click", addLogLocationRow);
    addLogLocationRow();
    loadLocationOptions();
  }

  // ---------- Area maps on log entries ----------
  var HUB_BASE = "https://kcrazeynate.github.io/the-quest-table/assets/";
  // Each area map sits in one world square (wx, wy are the world-map
  // grid indices). The world square is the anchor: the area map is a
  // small patch of ground centered on its marker in that square.
  var AREA_MAP_OPTIONS = [
    { label: "Ruins north of Riverton", url: HUB_BASE + "area-ruins.jpg", grid: 144, rows: 192, wx: 5, wy: 2 },
    { label: "Lantern Inn", url: HUB_BASE + "area-lantern-inn.jpg", grid: 144, rows: 192, wx: 3, wy: 4 },
    { label: "Gilded Boar", url: HUB_BASE + "area-gilded-boar.jpg", grid: 144, rows: 192, wx: 5, wy: 4 },
    { label: "Toll house", url: HUB_BASE + "area-tollhouse.jpg", grid: 144, rows: 192, wx: 4, wy: 4 },
    { label: "Watchtower ruins", url: HUB_BASE + "area-watchtower.jpg", grid: 144, rows: 192, wx: 5, wy: 3 },
    { label: "Forest road", url: HUB_BASE + "area-forest-road.jpg", grid: 44, rows: 44, wx: 5, wy: 3 }
  ];

  function worldMilesPerSquare() {
    var v = parseFloat(localStorage.getItem("hub-map-scale"));
    return (isFinite(v) && v > 0) ? v : 12;
  }

  // Scale between the two maps. A world square is 12 miles by default
  // (editable in the world map settings); an area map is grid x rows
  // squares at 5 feet. Computed from the map in view, so a 44 x 44
  // map (220 ft) tiles 288 across and 288 down, and a 144 x 192 map
  // tiles 88 across and 66 down.
  function areaMapsPerWorldSquare(url) {
    var worldFt = worldMilesPerSquare() * 5280;
    var opt = AREA_MAP_OPTIONS.find(function (o) { return o.url === url; }) || AREA_MAP_OPTIONS[0];
    var wFt = (opt ? opt.grid : 44) * 5;
    var hFt = (opt ? opt.rows : 44) * 5;
    return { across: worldFt / wFt, down: worldFt / hFt };
  }

  function worldSquareForArea(url) {
    var opt = AREA_MAP_OPTIONS.find(function (o) { return o.url === url; });
    if (!opt || typeof opt.wx !== "number" || typeof opt.wy !== "number") return null;
    return worldCoord(opt.wx, opt.wy);
  }
  var logAreaMapReady = false;

  async function setupLogAreaMap() {
    var sel = $("log-area-map");
    if (!sel) return;
    sel.innerHTML = '<option value="">None</option>' + AREA_MAP_OPTIONS.map(function (o) {
      return '<option value="' + o.url + '">' + escapeHtml(o.label) + '</option>';
    }).join("");
    var res = await db.from("log_entries").select("area_map_url").eq("campaign_id", campaignId()).limit(1);
    if (res.error) return; // column not there yet (SQL not run): leave the section hidden
    logAreaMapReady = true;
    var box = $("log-area-map-wrap");
    if (box) box.classList.remove("hidden");
  }

  // Current area: the map for where the party is, from the latest log entry
  // that carries a map or a location. Entry's own map wins; otherwise the
  // location marker's map, then the matching place's map. Unvisited places
  // stay hidden.
  // ---------- Map view: world vs area ----------
  var currentAreaMapUrl = null;
  var currentAreaLabel = "";
  var battleActive = false;
  var prevBattleActive = false;
  var prevHasAreaMap = false;
  var prevAreaMapUrl = null;
  var mapViewOverride = null;
  var mapView = "world";

  // Page background, by music mood. One set per mood, each a
  // left/right pair in assets/, in both themes: the Dark sets are
  // Nathan's scenes rendered as tooled leather in dark brown, the
  // Light sets are the same scenes as white line art. Moods, by
  // music mood id:
  //   opening - the village at dawn, before the story starts
  //   travel  - the party on the road, goblins lurking
  //   combat  - the battle (also shown while a battle is active)
  //   dungeon - the stone corridor below
  //   town    - Town / Tavern, the inn
  //   rest    - Camp, the party around the fire
  // The background follows the music mood the DM picks, and
  // loadQuests / loadCombatants re-run on Realtime changes, so
  // every phone swaps in place with no reload. A real battle
  // forces the combat image whatever the mood is. The mood wins
  // over the quest: picking Combat music shows the fight art even
  // on a mission, and picking Rest / Camp at a campsite shows the
  // camps. Only the current theme's halves are preloaded on
  // startup; the other theme loads when the theme switches.
  var BG_SETS_DARK = {
    opening: { left: "assets/bg-opening-dark-left.webp", right: "assets/bg-opening-dark-right.webp" },
    travel: { left: "assets/bg-travel-dark-left.webp", right: "assets/bg-travel-dark-right.webp" },
    combat: { left: "assets/bg-combat-dark-left.webp", right: "assets/bg-combat-dark-right.webp" },
    dungeon: { left: "assets/bg-dungeon-dark-left.webp", right: "assets/bg-dungeon-dark-right.webp" },
    town: { left: "assets/bg-town-dark-left.webp", right: "assets/bg-town-dark-right.webp" },
    rest: { left: "assets/bg-rest-dark-left.webp", right: "assets/bg-rest-dark-right.webp" }
  };
  var BG_SETS_LIGHT = {
    opening: { left: "assets/bg-opening-light-left.webp", right: "assets/bg-opening-light-right.webp" },
    travel: { left: "assets/bg-travel-light-left.webp", right: "assets/bg-travel-light-right.webp" },
    combat: { left: "assets/bg-combat-light-left.webp", right: "assets/bg-combat-light-right.webp" },
    dungeon: { left: "assets/bg-dungeon-light-left.webp", right: "assets/bg-dungeon-light-right.webp" },
    town: { left: "assets/bg-town-light-left.webp", right: "assets/bg-town-light-right.webp" },
    rest: { left: "assets/bg-rest-light-left.webp", right: "assets/bg-rest-light-right.webp" }
  };
  var hasActiveQuest = false;
  var currentBgMood = null;
  var currentBgTheme = null;
  var bgFadeTimer = null;

  function applyBackground() {
    // A real battle forces combat; otherwise the current music
    // mood's image in the current theme. Every mood has an image
    // in both themes; the opening image is the safe fallback if a
    // mood is ever unmapped.
    var mood = bgTestOverride || (battleActive ? "combat" : musicMood);
    var theme = resolveTheme();
    if (mood === currentBgMood && theme === currentBgTheme) return;
    currentBgMood = mood;
    currentBgTheme = theme;
    var table = theme === "light" ? BG_SETS_LIGHT : BG_SETS_DARK;
    var set = table[mood] || table.opening;
    var left = $("bg-art-left");
    var right = $("bg-art-right");
    var leftB = $("bg-art-left-b");
    var rightB = $("bg-art-right-b");
    if (!left || !right || !leftB || !rightB) return;
    if (bgFadeTimer) clearTimeout(bgFadeTimer);
    // First load morphs too: the base layer starts on the default
    // opening-dark art from the stylesheet, and the new image fades
    // in on the top layer over the old one, the same as every later
    // change. Setting the base directly here used to pop the art in
    // with no transition on a fresh load or a campaign switch.
    // Morph: the new image goes on the top layer and fades in over
    // the old one. Once it is fully in, copy it down to the base
    // layer and reset the top layer, ready for the next change.
    leftB.style.backgroundImage = 'url("' + set.left + '")';
    rightB.style.backgroundImage = 'url("' + set.right + '")';
    leftB.style.opacity = "1";
    rightB.style.opacity = "1";
    bgFadeTimer = setTimeout(function () {
      left.style.backgroundImage = 'url("' + set.left + '")';
      right.style.backgroundImage = 'url("' + set.right + '")';
      // Reset the top layer instantly, not with a second fade: the
      // base now shows the same image, so an instant reset is
      // invisible, and it leaves the layer clean for the next morph
      // instead of sitting in a 3.5s fade-out that a new morph would
      // pop into at partial opacity.
      leftB.style.transition = "none";
      rightB.style.transition = "none";
      leftB.style.opacity = "0";
      rightB.style.opacity = "0";
      void leftB.offsetWidth;
      void rightB.offsetWidth;
      leftB.style.transition = "";
      rightB.style.transition = "";
    }, 3600);
  }

  // Preload one theme's halves, once per theme. Startup preloads
  // only the current theme (12 images); the other theme loads when
  // the theme switches, so the page never preloads all 24 at once.
  var bgPreloadedTheme = {};
  function preloadBackgroundTheme(themeName) {
    if (bgPreloadedTheme[themeName]) return;
    bgPreloadedTheme[themeName] = true;
    var table = themeName === "light" ? BG_SETS_LIGHT : BG_SETS_DARK;
    Object.keys(table).forEach(function (key) {
      var set = table[key];
      if (!set) return;
      ["left", "right"].forEach(function (side) {
        var img = new Image();
        img.src = set[side];
      });
    });
  }

  function preloadBackgrounds() {
    preloadBackgroundTheme(resolveTheme());
  }

  // ---------- theme: Auto / Light / Dark ----------
  // Light and dark mode, per device. "auto" (the default) follows
  // the device: window.matchMedia("(prefers-color-scheme: dark)"),
  // so it tracks iOS Appearance (including the automatic day/night
  // switch) and the Windows/Mac theme. Light and Dark override it.
  // The preference lives in localStorage as hub-theme. applyTheme
  // puts body.light on for light (dark is the default CSS), swaps
  // the mobile browser chrome colour and the app logo to the ink
  // mark on parchment, and re-runs applyBackground so the art
  // swaps to the light sets. The inline script right after <body>
  // in index.html does the same class + chrome-colour step before
  // first paint, so the page never flashes the wrong theme; this
  // is the live copy that also handles the logo, the buttons, and
  // system changes. Binding and restore live in initApp.
  var themePref = "auto";
  var themeMedia = null;
  try { themeMedia = window.matchMedia("(prefers-color-scheme: dark)"); } catch (e) {}

  function readThemePref() {
    var saved = null;
    try { saved = window.localStorage.getItem("hub-theme"); } catch (e) {}
    return (saved === "light" || saved === "dark" || saved === "auto") ? saved : "auto";
  }

  function resolveTheme() {
    if (themePref === "light") return "light";
    if (themePref === "dark") return "dark";
    return (themeMedia && themeMedia.matches) ? "dark" : "light";
  }

  function updateThemeButtons() {
    document.querySelectorAll("[data-theme-option]").forEach(function (btn) {
      btn.classList.toggle("active", btn.dataset.themeOption === themePref);
    });
  }

  function applyTheme() {
    var theme = resolveTheme();
    document.body.classList.toggle("light", theme === "light");
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute("content", theme === "light" ? "#f3ead3" : "#211910");
    var logo = document.querySelector(".app-logo-mark");
    if (logo) logo.src = theme === "light" ? "assets/logo-mark-ink.png?v=2" : "assets/logo-mark.png?v=2";
    updateThemeButtons();
    // Load this theme's art before the background swaps, so the
    // morph has the images ready instead of flashing them in.
    preloadBackgroundTheme(theme);
    applyBackground();
  }

  function setThemePref(pref) {
    if (pref !== "light" && pref !== "dark" && pref !== "auto") return;
    themePref = pref;
    try { window.localStorage.setItem("hub-theme", pref); } catch (e) {}
    applyTheme();
  }

  // Handedness: Right puts the floating buttons (Home, dice, music)
  // and the menu at the bottom right, under a right thumb; Left
  // mirrors them to the bottom left. The preference lives in
  // localStorage as hub-handedness; applyHandedness puts
  // body.hand-left on for left (right is the default CSS).
  var handPref = "right";
  function readHandPref() {
    var saved = null;
    try { saved = window.localStorage.getItem("hub-handedness"); } catch (e) {}
    return (saved === "left" || saved === "right") ? saved : "right";
  }
  function applyHandedness() {
    document.body.classList.toggle("hand-left", handPref === "left");
    document.querySelectorAll("[data-hand-option]").forEach(function (btn) {
      btn.classList.toggle("active", btn.dataset.handOption === handPref);
    });
  }
  function setHandPref(pref) {
    if (pref !== "left" && pref !== "right") return;
    handPref = pref;
    try { window.localStorage.setItem("hub-handedness", pref); } catch (e) {}
    applyHandedness();
  }

  function areaMapLabel(url) {
    var opt = AREA_MAP_OPTIONS.find(function (o) { return o.url === url; });
    return opt ? opt.label : null;
  }

  // Cache-buster for area map images. Bump this whenever the image files
  // change content but keep the same filename, or browsers keep showing
  // the cached copy. v8 = the 44 x 44 forest road with the wheel prop at
  // exact 1-square scale and the grid baked in.
  var AREA_IMG_VERSION = 8;

  function areaGridFor(url) {
    var opt = AREA_MAP_OPTIONS.find(function (o) { return o.url === url; });
    return (opt && opt.grid) || 14;
  }

  function areaGridRowsFor(url) {
    var opt = AREA_MAP_OPTIONS.find(function (o) { return o.url === url; });
    return (opt && opt.rows) || areaGridFor(url);
  }

  function characterForCombatant(name) {
    var n = String(name || "").toLowerCase().trim();
    if (!n) return null;
    var chars = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
    for (var i = 0; i < chars.length; i++) {
      var cn = String(chars[i].name || "").toLowerCase();
      if (!cn) continue;
      if (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) return chars[i];
    }
    return null;
  }

  function combatantSpeed(c) {
    if (typeof c.speed === "number" && c.speed > 0) return c.speed;
    var ch = characterForCombatant(c.name);
    if (ch) return speedFor(ch.race);
    return 30;
  }

  function combatantSide(c) {
    return c.side || "party";
  }

  // Grid distance in feet between two squares (each square is 5 ft).
  function gridFeet(ax, ay, bx, by) {
    return Math.max(Math.abs(bx - ax), Math.abs(by - ay)) * 5;
  }

  // Token positions are stored in fine grid units: TOKEN_FINE sub-squares per
  // map square (1 fine unit = 0.5 ft). A combatant's grid_x/grid_y hold the
  // token CENTRE in fine units, not the square: the centre of square S is
  // S * TOKEN_FINE + TOKEN_FINE / 2, the left edge of square S is
  // S * TOKEN_FINE. The square, for speed, reach, and opportunity attacks
  // (the rules measure in 5 ft squares), is Math.floor(grid / TOKEN_FINE).
  // This lets a token sit at a corner, an edge, or anywhere inside a square
  // instead of only the square centre, with no schema change
  // (grid_x/grid_y stay integers).
  var TOKEN_FINE = 10;
  // Area map display, no zoom. One grid square is AREA_CELL_PX on
  // screen, so about 15 squares fit across a phone and you drag to pan
  // around the rest. Tokens are TOKEN_SIZE_SQUARES squares across,
  // slightly bigger than one square like Table Forge, so they read
  // without zooming.
  var AREA_CELL_PX = 24;
  var TOKEN_SIZE_SQUARES = 1.5;
  function gridSquare(v) { return Math.floor(v / TOKEN_FINE); }
  function tokenLeftTop(gx, gy, cols, rows) {
    return {
      left: (gx / TOKEN_FINE / cols * 100).toFixed(2),
      top: (gy / TOKEN_FINE / rows * 100).toFixed(2)
    };
  }

  // The portrait for a combatant's area-map token: the player character's
  // image_url, or the NPC companion's roster image. Enemies have no
  // portrait and fall back to their initial letter.
  function combatantPortrait(c) {
    var pc = findPlayerChar(c.name);
    if (pc && pc.image_url) return pc.image_url;
    var npc = findNpc(c.name);
    if (npc && npc.image) return npc.image;
    return null;
  }

  // Area markers: player and NPC tokens on the area map outside battle.
  // They live in the area_markers table (area_map_url, label, grid_x,
  // grid_y in fine units, kind 'player' or 'npc'). They are display-only
  // here; the DM repositions them by updating the table.
  var areaMarkers = [];

  async function loadAreaMarkers() {
    if (!configured || !currentAreaMapUrl) { areaMarkers = []; renderAreaTokens(); return; }
    var res = await db.from("area_markers").select("*").eq("campaign_id", campaignId()).eq("area_map_url", currentAreaMapUrl).order("created_at", { ascending: true });
    if (res.error || !res.data) { areaMarkers = []; renderAreaTokens(); return; }
    areaMarkers = res.data;
    renderAreaTokens();
  }

  function markerPortrait(label) {
    var pc = findPlayerChar(label);
    if (pc && pc.image_url) return pc.image_url;
    var npc = findNpc(label);
    if (npc && npc.image) return npc.image;
    return null;
  }

  // Tokens are a little bigger than one grid square, like a Table Forge
  // tile, so they read without zoom. The width is a percentage of the
  // wrap, so the token stays the same size relative to the map.
  // Centering is by transform, not a fixed margin, so it holds at any
  // size. The letter scales with the token.
  function sizeAreaTokens() {
    var wrap = document.querySelector(".area-map-wrap");
    if (!wrap || !currentAreaMapUrl) return;
    var grid = areaGridFor(currentAreaMapUrl);
    if (!grid) return;
    var w = (TOKEN_SIZE_SQUARES * 100 / grid) + "%";
    var fs = Math.round(AREA_CELL_PX * TOKEN_SIZE_SQUARES * 0.45) + "px";
    document.querySelectorAll(".area-token").forEach(function (el) {
      el.style.width = w;
      el.style.fontSize = fs;
    });
  }

  // Key at the bottom of the area map, Table Forge style: who is in
  // this scene, with a portrait and name for each token on the map.
  // Tapping a name glides the map to that token (see centerAreaOn).
  function renderAreaKey() {
    var key = $("area-key");
    if (!key) return;
    var items = [];
    areaMarkers.forEach(function (m) {
      var portrait = markerPortrait(m.label);
      var inner = portrait
        ? '<img src="' + escapeHtml(portrait) + '" alt="' + escapeHtml(m.label) + '">'
        : '<span class="key-initial">' + escapeHtml(String(m.label || "?").trim().charAt(0).toUpperCase()) + '</span>';
      items.push('<div class="key-item" data-fx="' + m.grid_x + '" data-fy="' + m.grid_y + '" title="Tap to go to ' + escapeHtml(m.label) + '">' + inner + '<span class="key-name">' + escapeHtml(m.label) + '</span></div>');
    });
    combatants.filter(function (c) { return c.hp > 0; }).forEach(function (c) {
      var portrait = combatantPortrait(c);
      var inner = portrait
        ? '<img src="' + escapeHtml(portrait) + '" alt="' + escapeHtml(c.name) + '">'
        : '<span class="key-initial">' + escapeHtml(String(c.name || "?").trim().charAt(0).toUpperCase()) + '</span>';
      items.push('<div class="key-item" data-fx="' + c.grid_x + '" data-fy="' + c.grid_y + '" title="Tap to go to ' + escapeHtml(c.name) + '">' + inner + '<span class="key-name">' + escapeHtml(c.name) + '</span></div>');
    });
    if (!items.length) { key.innerHTML = ""; return; }
    key.innerHTML = '<p class="key-title">In this scene</p><div class="key-row">' + items.join("") + '</div>';
    key.querySelectorAll(".key-item").forEach(function (el) {
      el.addEventListener("click", function () {
        var fx = parseInt(el.dataset.fx, 10);
        var fy = parseInt(el.dataset.fy, 10);
        if (isFinite(fx) && isFinite(fy)) centerAreaOn(fx, fy, true);
      });
    });
  }

  function renderAreaTokens() {
    var layer = $("area-tokens");
    if (!layer || !currentAreaMapUrl) return;
    var grid = areaGridFor(currentAreaMapUrl);
    var rows = areaGridRowsFor(currentAreaMapUrl);
    layer.classList.toggle("editing", placesEdit);
    var html = combatants.filter(function (c) {
      return c.hp > 0 && typeof c.grid_x === "number" && typeof c.grid_y === "number";
    }).map(function (c) {
      var side = combatantSide(c);
      var isCurrent = battleStateReady && c.id === battleState.current_combatant_id;
      var initial = String(c.name || "?").trim().charAt(0).toUpperCase();
      var portrait = combatantPortrait(c);
      var inner = portrait
        ? '<img class="token-face" src="' + escapeHtml(portrait) + '" alt="' + escapeHtml(c.name) + '">'
        : escapeHtml(initial);
      var pos = tokenLeftTop(c.grid_x, c.grid_y, grid, rows);
      var left = pos.left;
      var top = pos.top;
      return '<div class="area-token ' + side + (isCurrent ? " current" : "") + (portrait ? " has-face" : "") + '" data-token-id="' + c.id + '" style="left:' + left + '%;top:' + top + '%" title="' + escapeHtml(c.name) + ' - HP ' + c.hp + '/' + c.max_hp + ', Speed ' + combatantSpeed(c) + ' ft">' + inner + '</div>';
    }).join("");
    // Area markers (outside battle): one token per person, gold border,
    // with the area coordinate in the tooltip. Not draggable.
    html += areaMarkers.filter(function (m) {
      return typeof m.grid_x === "number" && typeof m.grid_y === "number";
    }).map(function (m) {
      var initial = String(m.label || "?").trim().charAt(0).toUpperCase();
      var portrait = markerPortrait(m.label);
      var inner = portrait
        ? '<img class="token-face" src="' + escapeHtml(portrait) + '" alt="' + escapeHtml(m.label) + '">'
        : escapeHtml(initial);
      var pos = tokenLeftTop(m.grid_x, m.grid_y, grid, rows);
      var coord = areaCoord(m.grid_x, m.grid_y, currentAreaLabel || "Area");
      return '<div class="area-token party area-marker' + (portrait ? " has-face" : "") + '" style="left:' + pos.left + '%;top:' + pos.top + '%" title="' + escapeHtml(m.label) + ' - ' + escapeHtml(coord) + '">' + inner + '</div>';
    }).join("");
    layer.innerHTML = html;
    layer.querySelectorAll(".area-token[data-token-id]").forEach(function (el) {
      el.addEventListener("pointerdown", onTokenPointerDown);
    });
    sizeAreaTokens();
    renderAreaKey();
    // First render with markers for this area: center on the followed
    // token. Later renders (a marker moving, a combatant joining) leave
    // the view where the player put it. Only mark it done when the
    // centering actually happened; the markers load after the first
    // render, so an early attempt with no markers must retry.
    if (!areaMapCentered) {
      if (centerAreaOnFollow(false)) areaMapCentered = true;
    }
  }

  // The map follows one token per phone, so it opens centered on you.
  // Stored on the device, so Nathan's phone follows Milo and Angela's
  // follows Sylvie. "Party" centers on the middle of everyone on the map.
  var areaMapCentered = false;

  function mapFollow() {
    var v = localStorage.getItem("hub-map-follow");
    if (v === "sylvie" || v === "party") return v;
    return "milo";
  }

  function findAreaTokenPos(name) {
    var n = String(name || "").toLowerCase().trim();
    if (!n) return null;
    var m = areaMarkers.find(function (mm) { return String(mm.label || "").toLowerCase().indexOf(n) !== -1; });
    if (m && typeof m.grid_x === "number" && typeof m.grid_y === "number") return { fx: m.grid_x, fy: m.grid_y };
    var c = combatants.find(function (cc) { return String(cc.name || "").toLowerCase().indexOf(n) !== -1 && cc.hp > 0; });
    if (c && typeof c.grid_x === "number" && typeof c.grid_y === "number") return { fx: c.grid_x, fy: c.grid_y };
    return null;
  }

  function partyCenterPos() {
    var pts = [];
    areaMarkers.forEach(function (m) {
      if (typeof m.grid_x === "number" && typeof m.grid_y === "number") pts.push([m.grid_x, m.grid_y]);
    });
    combatants.forEach(function (c) {
      if (c.hp > 0 && typeof c.grid_x === "number" && typeof c.grid_y === "number") pts.push([c.grid_x, c.grid_y]);
    });
    if (!pts.length) return null;
    var sx = 0, sy = 0;
    pts.forEach(function (p) { sx += p[0]; sy += p[1]; });
    return { fx: Math.round(sx / pts.length), fy: Math.round(sy / pts.length) };
  }

  function centerAreaOnFollow(animate) {
    var follow = mapFollow();
    var pos = null;
    if (follow === "party") pos = partyCenterPos();
    else pos = findAreaTokenPos(follow) || partyCenterPos();
    if (!pos) return false;
    return centerAreaOn(pos.fx, pos.fy, animate);
  }

  // Scroll the area viewport so a fine-unit position sits in the middle
  // of the screen. With animate, it glides there over about a second so
  // you can follow the move and not get lost; without it, it jumps.
  // Returns true when it scrolled, false when there was nothing to
  // center on yet, so the caller can retry on the next render.
  function centerAreaOn(fx, fy, animate) {
    var viewport = document.querySelector(".area-map-viewport");
    var wrap = document.querySelector(".area-map-wrap");
    if (!viewport || !wrap || !currentAreaMapUrl) return false;
    var grid = areaGridFor(currentAreaMapUrl);
    var rows = areaGridRowsFor(currentAreaMapUrl);
    if (!grid || !rows) return false;
    var wrapW = wrap.clientWidth;
    var wrapH = wrap.clientHeight;
    if (!wrapW || !wrapH) return false;
    var px = fx / TOKEN_FINE / grid * wrapW;
    var py = fy / TOKEN_FINE / rows * wrapH;
    var targetLeft = Math.max(0, Math.min(wrapW - viewport.clientWidth, px - viewport.clientWidth / 2));
    var targetTop = Math.max(0, Math.min(wrapH - viewport.clientHeight, py - viewport.clientHeight / 2));
    if (!animate) {
      viewport.scrollLeft = targetLeft;
      viewport.scrollTop = targetTop;
      return true;
    }
    var startLeft = viewport.scrollLeft;
    var startTop = viewport.scrollTop;
    var startTime = null;
    var duration = 1000;
    function step(now) {
      if (startTime === null) startTime = now;
      var t = Math.min(1, (now - startTime) / duration);
      var eased = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
      viewport.scrollLeft = startLeft + (targetLeft - startLeft) * eased;
      viewport.scrollTop = startTop + (targetTop - startTop) * eased;
      if (t < 1) requestAnimationFrame(step);
    }
    requestAnimationFrame(step);
    return true;
  }

  var tokenDrag = null;

  function areaPosFromEvent(ev) {
    var wrap = document.querySelector(".area-map-wrap");
    if (!wrap || !currentAreaMapUrl) return null;
    var rect = wrap.getBoundingClientRect();
    var grid = areaGridFor(currentAreaMapUrl);
    var rows = areaGridRowsFor(currentAreaMapUrl);
    var fx = Math.round((ev.clientX - rect.left) / rect.width * grid * TOKEN_FINE);
    var fy = Math.round((ev.clientY - rect.top) / rect.height * rows * TOKEN_FINE);
    fx = Math.max(0, Math.min(grid * TOKEN_FINE, fx));
    fy = Math.max(0, Math.min(rows * TOKEN_FINE, fy));
    return { x: gridSquare(fx), y: gridSquare(fy), fx: fx, fy: fy, grid: grid, rows: rows };
  }

  function onTokenPointerDown(ev) {
    if (!placesEdit) return;
    var id = ev.currentTarget.dataset.tokenId;
    var c = combatants.find(function (cc) { return cc.id === id; });
    if (!c) return;
    ev.preventDefault();
    // Keep this pointer out of the viewport's pan/pinch handling.
    ev.stopPropagation();
    var sq = areaPosFromEvent(ev);
    if (!sq) return;
    tokenDrag = {
      id: id,
      startFX: c.grid_x,
      startFY: c.grid_y,
      startX: gridSquare(c.grid_x),
      startY: gridSquare(c.grid_y),
      moved: false,
      startClientX: ev.clientX,
      startClientY: ev.clientY
    };
    ev.currentTarget.classList.add("dragging");
    ev.currentTarget.setPointerCapture(ev.pointerId);
    ev.currentTarget.addEventListener("pointermove", onTokenPointerMove);
    ev.currentTarget.addEventListener("pointerup", onTokenPointerUp);
    ev.currentTarget.addEventListener("pointercancel", onTokenPointerUp);
  }

  function onTokenPointerMove(ev) {
    if (!tokenDrag) return;
    var sq = areaPosFromEvent(ev);
    if (!sq) return;
    if (Math.abs(ev.clientX - tokenDrag.startClientX) > 6 || Math.abs(ev.clientY - tokenDrag.startClientY) > 6) {
      tokenDrag.moved = true;
    }
    var el = document.querySelector('[data-token-id="' + tokenDrag.id + '"]');
    if (el) {
      var p = tokenLeftTop(sq.fx, sq.fy, sq.grid, sq.rows);
      el.style.left = p.left + "%";
      el.style.top = p.top + "%";
    }
    var c = combatants.find(function (cc) { return cc.id === tokenDrag.id; });
    var label = $("area-drag-label");
    if (c && label) {
      var feet = gridFeet(tokenDrag.startX, tokenDrag.startY, sq.x, sq.y);
      label.textContent = c.name + ": " + feet + " ft (speed " + combatantSpeed(c) + " ft)";
      label.classList.remove("hidden");
    }
    tokenDrag.fx = sq.fx;
    tokenDrag.fy = sq.fy;
    tokenDrag.x = sq.x;
    tokenDrag.y = sq.y;
  }

  async function onTokenPointerUp(ev) {
    var drag = tokenDrag;
    tokenDrag = null;
    var el = ev.currentTarget;
    el.classList.remove("dragging");
    el.removeEventListener("pointermove", onTokenPointerMove);
    el.removeEventListener("pointerup", onTokenPointerUp);
    el.removeEventListener("pointercancel", onTokenPointerUp);
    var label = $("area-drag-label");
    var c = combatants.find(function (cc) { return cc.id === drag.id; });
    if (!c) { renderAreaTokens(); return; }
    if (!drag.moved) {
      // A tap: show the token's details for a few seconds.
      if (label) {
        label.textContent = c.name + " - HP " + c.hp + "/" + c.max_hp + ", Speed " + combatantSpeed(c) + " ft, " + combatantSide(c);
        label.classList.remove("hidden");
        setTimeout(function () { label.classList.add("hidden"); }, 3000);
      }
      renderAreaTokens();
      return;
    }
    var toFX = (typeof drag.fx === "number") ? drag.fx : drag.startFX;
    var toFY = (typeof drag.fy === "number") ? drag.fy : drag.startFY;
    if (toFX === drag.startFX && toFY === drag.startFY) {
      if (label) label.classList.add("hidden");
      renderAreaTokens();
      return;
    }
    var toSX = gridSquare(toFX);
    var toSY = gridSquare(toFY);
    var feet = gridFeet(drag.startX, drag.startY, toSX, toSY);
    var speed = combatantSpeed(c);
    var side = combatantSide(c);
    var oa = [];
    combatants.forEach(function (other) {
      if (other.id === c.id || other.hp <= 0) return;
      if (combatantSide(other) === side) return;
      if (typeof other.grid_x !== "number" || typeof other.grid_y !== "number") return;
      var startAdj = gridFeet(drag.startX, drag.startY, gridSquare(other.grid_x), gridSquare(other.grid_y)) <= 5;
      var endAdj = gridFeet(toSX, toSY, gridSquare(other.grid_x), gridSquare(other.grid_y)) <= 5;
      if (startAdj && !endAdj) oa.push(other.name);
    });
    var problems = [];
    if (feet > speed) {
      problems.push(c.name + " has a speed of " + speed + " ft. This move is " + feet + " ft, so they can't move that far. Dashing would allow " + (speed * 2) + " ft.");
    }
    if (oa.length) {
      problems.push("Moving out of " + oa.join(", ") + "'s reach. " + oa.join(", ") + " get" + (oa.length > 1 ? "" : "s") + " an opportunity attack, unless " + c.name + " Disengaged.");
    }
    if (label) label.classList.add("hidden");
    if (problems.length) {
      var ok = await appConfirm(problems.join("\n\n") + "\n\nMove anyway?");
      if (!ok) { renderAreaTokens(); return; }
    }
    var res = await combatRetry(function () { return db.from("combatants").update({ grid_x: toFX, grid_y: toFY }).eq("campaign_id", campaignId()).eq("id", c.id); });
    if (res.error) {
      appAlert("Could not move the token. Check the connection and try again.");
      renderAreaTokens();
      return;
    }
    loadCombatants();
  }

  function renderAreaMapView() {
    var view = $("area-map-view");
    var content = $("area-map-content");
    if (!view || !content) return;
    if (!currentAreaMapUrl) {
      content.innerHTML = '<p class="empty">No area map for where the party is right now.</p>';
      return;
    }
    var ws = worldSquareForArea(currentAreaMapUrl);
    var per = areaMapsPerWorldSquare(currentAreaMapUrl);
    var scaleLine = ws ? '<p class="hint">In ' + escapeHtml(ws) + '. One world square (' + worldMilesPerSquare() + ' miles) holds exactly ' + Math.round(per.across) + ' area maps across and ' + Math.round(per.down) + ' down, so this map is one small patch of that square.</p>' : '';
    var follow = mapFollow();
    content.innerHTML = '<div class="card"><p class="title">Current area: ' + escapeHtml(currentAreaLabel || "this scene") + '</p>' +
      scaleLine +
      '<p class="hint">Follow <select id="area-follow" class="follow-select">' +
      '<option value="milo"' + (follow === "milo" ? " selected" : "") + '>Milo</option>' +
      '<option value="sylvie"' + (follow === "sylvie" ? " selected" : "") + '>Sylvie</option>' +
      '<option value="party"' + (follow === "party" ? " selected" : "") + '>Party</option>' +
      '</select> &mdash; the map opens centered on them. Drag to pan around. Tap a name below to glide to them.</p>' +
      '<div class="area-map-holder"><button type="button" class="area-fullscreen-btn">Full screen</button><div class="area-map-viewport"><div class="area-map-wrap"><img class="area-map-img" src="' + escapeHtml(currentAreaMapUrl) + '?v=' + AREA_IMG_VERSION + '" alt="Area map">' +
      '<div id="area-tokens" class="area-tokens"></div>' +
      '<div id="area-drag-label" class="area-drag-label hidden"></div></div></div></div></div>' +
      '<p class="hint">1 square = 5 feet. Tap a token to see who it is. Turn on Edit list to move tokens, only the DM moves them. Drop a token anywhere in a square, a corner, an edge, or the middle. Fighters not on the map yet can be placed from the Battle tab.</p>' +
      '<div id="area-key" class="area-key"></div>';
    content.querySelector("img").addEventListener("click", function () {
      openLightbox(currentAreaMapUrl + "?v=" + AREA_IMG_VERSION);
    });
    var followSel = $("area-follow");
    if (followSel) followSel.addEventListener("change", function () {
      localStorage.setItem("hub-map-follow", followSel.value);
      centerAreaOnFollow(true);
    });
    var fsBtn = content.querySelector(".area-fullscreen-btn");
    if (fsBtn) fsBtn.addEventListener("click", function () {
      var holder = content.querySelector(".area-map-holder");
      if (!holder) return;
      var on = holder.classList.toggle("area-fullscreen");
      fsBtn.textContent = on ? "Exit full screen" : "Full screen";
    });
    // Fixed scale, no zoom: the wrap is grid x rows squares at
    // AREA_CELL_PX each, so a square reads on a phone and you pan.
    var wrap = content.querySelector(".area-map-wrap");
    if (wrap) {
      wrap.style.width = (areaGridFor(currentAreaMapUrl) * AREA_CELL_PX) + "px";
      wrap.style.height = (areaGridRowsFor(currentAreaMapUrl) * AREA_CELL_PX) + "px";
    }
    areaMapCentered = false;
    loadAreaMarkers();
    renderAreaTokens();
  }

  function setMapView(view) {
    mapView = view;
    var worldView = $("map-view");
    var areaView = $("area-map-view");
    if (worldView) worldView.classList.toggle("hidden", view !== "world" || !mapsList.length);
    if (areaView) areaView.classList.toggle("hidden", view !== "area");
    var worldBtn = $("map-view-world");
    var areaBtn = $("map-view-area");
    if (worldBtn) worldBtn.classList.toggle("selected", view === "world");
    if (areaBtn) {
      areaBtn.classList.toggle("selected", view === "area");
      areaBtn.disabled = !currentAreaMapUrl;
    }
  }

  // Auto-switch: whenever the party is somewhere with an area map, show
  // the area map, not just in battle. A camp, a stop, any interaction
  // with a place that has a map. When the party leaves a mapped area, or
  // arrives somewhere new with a different map, it follows. A manual tap
  // on World/Area map sticks until the next battle start or end, the
  // area disappears, or the party arrives somewhere new.
  function updateMapView() {
    var hasAreaMap = !!currentAreaMapUrl;
    var inBattle = battleActive;
    if (inBattle !== prevBattleActive) mapViewOverride = null;
    if (!hasAreaMap && prevHasAreaMap) mapViewOverride = null;
    if (currentAreaMapUrl !== prevAreaMapUrl) mapViewOverride = null;
    prevBattleActive = inBattle;
    prevHasAreaMap = hasAreaMap;
    prevAreaMapUrl = currentAreaMapUrl;
    var auto = hasAreaMap ? "area" : "world";
    setMapView(mapViewOverride || auto);
  }

  async function loadCurrentArea() {
    var wrap = $("current-area");
    if (!wrap || !configured) return;
    var mapUrl = null;
    var placeName = null;
    var entryTitle = null;
    var entryDate = null;
    // A battle's area map wins while the battle is on.
    var battleRes = await db.from("battle_state").select("area_map_url").eq("campaign_id", campaignId()).single();
    var combatRes = await db.from("combatants").select("id").eq("campaign_id", campaignId()).limit(1);
    var inBattle = !combatRes.error && combatRes.data && combatRes.data.length > 0;
    battleActive = inBattle;
    if (inBattle && !battleRes.error && battleRes.data && battleRes.data.area_map_url) {
      mapUrl = battleRes.data.area_map_url;
      placeName = areaMapLabel(mapUrl) || "Battle";
    }
    // Otherwise fall back to the latest log entry.
    var res = await db.from("log_entries").select("id, title, created_at, area_map_url").eq("campaign_id", campaignId()).order("created_at", { ascending: false }).limit(20);
    if (res.error) {
      // column not there yet (SQL not run): retry without it, location maps still work
      res = await db.from("log_entries").select("id, title, created_at").eq("campaign_id", campaignId()).order("created_at", { ascending: false }).limit(20);
    }
    if (!mapUrl && !res.error && res.data && res.data.length) {
      var locRes = await db.from("party_locations").select("log_id, marker_id").eq("campaign_id", campaignId()).order("created_at", { ascending: false }).limit(50);
      var locByLog = {};
      (locRes.data || []).forEach(function (pl) {
        (locByLog[pl.log_id] = locByLog[pl.log_id] || []).push(pl.marker_id);
      });
      for (var i = 0; i < res.data.length; i++) {
        var e = res.data[i];
        var m = e.area_map_url || null;
        var pn = null;
        var mids = locByLog[e.id] || [];
        if (!m) {
          for (var j = 0; j < mids.length; j++) {
            var mk = mapMarkers.find(function (mm) { return mm.id === mids[j]; });
            if (!mk) continue;
            if (!pn) pn = mk.label;
            if (mk.area_map_url && mk.visited) { m = mk.area_map_url; break; }
            var entry = npcsByName[normName(mk.label)];
            if (entry && entry.area_map_url && entry.visited) { m = entry.area_map_url; break; }
          }
        }
        // This entry records where the party is: it has its own map or it
        // has locations. Stop here even if its place has no area map, so
        // the area map closes instead of falling back to an older place.
        if (m || mids.length) {
          mapUrl = m;
          placeName = pn;
          entryTitle = e.title;
          entryDate = e.created_at;
          break;
        }
      }
    }
    currentAreaMapUrl = mapUrl;
    currentAreaLabel = placeName || entryTitle || "";
    if (mapUrl) {
      var date = entryDate ? new Date(entryDate).toLocaleDateString() : "";
      var where = placeName ? escapeHtml(placeName) : "this scene";
      wrap.innerHTML = '<div class="card"><p class="title">Current area: ' + where + '</p>' +
        (entryTitle ? '<p>As of "' + escapeHtml(entryTitle) + '"' + (date ? ' (' + escapeHtml(date) + ')' : '') + '</p>' : '') +
        '<button type="button" class="area-map-btn" data-area-map="' + escapeHtml(mapUrl) + '">View area map</button></div>';
      wrap.querySelector("[data-area-map]").addEventListener("click", function (ev) {
        ev.stopPropagation();
        openLightbox(mapUrl);
      });
    } else {
      wrap.innerHTML = '<p class="empty">No area map for where the party is right now.</p>';
    }
    renderAreaMapView();
    updateMapView();
  }

  async function loadLocationOptions() {
    var res = await db.from("map_markers").select("id, label").eq("campaign_id", campaignId()).order("label", { ascending: true });
    if (res.error || !res.data) return;
    locationOptionsHtml = '<option value="">Where?</option>' + res.data.map(function (m) {
      return '<option value="' + m.id + '">' + escapeHtml(m.label) + '</option>';
    }).join("");
    document.querySelectorAll("#log-location-rows .location-where").forEach(function (sel) {
      var cur = sel.value;
      sel.innerHTML = locationOptionsHtml;
      sel.value = cur;
    });
  }

  function addLogLocationRow() {
    var row = document.createElement("div");
    row.className = "location-row";
    row.innerHTML =
      '<input type="text" class="location-who" placeholder="Who? e.g. Full party">' +
      '<select class="location-where">' + locationOptionsHtml + '</select>' +
      '<button type="button" class="effect-remove" title="Remove this group">x</button>';
    row.querySelector(".effect-remove").addEventListener("click", function () { row.remove(); });
    $("log-location-rows").appendChild(row);
  }

  function clearLogLocationRows() {
    $("log-location-rows").innerHTML = "";
    if (partyLocationsReady) addLogLocationRow();
  }

  function readLogLocationRows() {
    var rows = document.querySelectorAll("#log-location-rows .location-row");
    var out = [];
    rows.forEach(function (row) {
      var who = row.querySelector(".location-who").value.trim() || "Full party";
      var markerId = row.querySelector(".location-where").value;
      if (!markerId) return;
      out.push({ label: who, marker_id: markerId });
    });
    return out;
  }

  // Grid coordinates for the DM only. The letters run down one side and
  // the numbers down the other, like a spreadsheet, and they are never
  // drawn on the player-facing map. A coordinate always carries its map,
  // so there is no confusion between the two scales: "World F3" is a
  // world-map square (12 miles), "Forest Road CM101" is an area-map
  // square (5 feet). The world map is 12 columns by 8 rows; area maps
  // are 144 columns by 216 rows.
  function colLetters(col) {
    var s = "";
    var n = col + 1;
    while (n > 0) {
      var rem = (n - 1) % 26;
      s = String.fromCharCode(65 + rem) + s;
      n = Math.floor((n - 1) / 26);
    }
    return s;
  }

  function worldCoord(x, y) {
    return "World " + colLetters(Math.floor(x)) + (Math.floor(y) + 1);
  }

  function areaCoord(gridX, gridY, areaLabel) {
    var col = Math.floor(gridX / TOKEN_FINE);
    var row = Math.floor(gridY / TOKEN_FINE);
    return (areaLabel || "Area") + " " + colLetters(col) + (row + 1);
  }

  async function loadPartyLocations() {
    var layer = $("party-markers");
    if (!layer) return;
    layer.innerHTML = "";
    partyLocations = [];
    if (!configured) return;
    var res = await db.from("party_locations").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false });
    if (res.error || !res.data || !res.data.length) return;
    var latestLogId = res.data[0].log_id;
    var rows = res.data.filter(function (r) { return r.log_id === latestLogId; });
    var entryRes = await db.from("log_entries").select("title, created_at").eq("campaign_id", campaignId()).eq("id", latestLogId).single();
    partyEntryTitle = (!entryRes.error && entryRes.data) ? entryRes.data.title : "";
    partyEntryDate = (!entryRes.error && entryRes.data) ? entryRes.data.created_at : "";
    partyLocations = rows;
    renderPartyMarkers();
  }

  // Highlight the place marker where the party is, instead of drawing a
  // big token over it. Re-applied after every marker render, since
  // renderMapMarkers rebuilds the layer from scratch.
  function applyPartyHighlight() {
    document.querySelectorAll(".map-marker.party-here").forEach(function (m) { m.classList.remove("party-here"); });
    partyLocations.forEach(function (loc) {
      var el = document.querySelector('.map-marker[data-marker-id="' + loc.marker_id + '"]');
      if (el) el.classList.add("party-here");
    });
  }

  function renderPartyMarkers() {
    var layer = $("party-markers");
    if (!layer) return;
    layer.innerHTML = partyLocations.map(function (loc, i) {
      var mk = mapMarkers.find(function (m) { return m.id === loc.marker_id; });
      if (!mk) return "";
      // The party is at a marked place: highlight that marker instead of
      // covering it with a token.
      if (document.querySelector('.map-marker[data-marker-id="' + loc.marker_id + '"]')) return "";
      var color = PARTY_COLORS[i % PARTY_COLORS.length];
      var left = (fineCoord(mk.x) / MAP_COLS * 100).toFixed(2);
      var top = (fineCoord(mk.y) / MAP_ROWS * 100).toFixed(2);
      return '<div class="party-marker" data-party-idx="' + i + '" style="left:' + left + '%;top:' + top + '%;--party-color:' + color + '">' +
        '<span class="party-token"></span><span class="party-label">' + escapeHtml(loc.label) + '</span></div>';
    }).join("");
    layer.querySelectorAll(".party-marker").forEach(function (el) {
      el.addEventListener("click", function (e) {
        e.stopPropagation();
        togglePartyTooltip(parseInt(el.dataset.partyIdx, 10));
      });
    });
    applyPartyHighlight();
  }

  function togglePartyTooltip(idx) {
    var tip = $("map-tooltip");
    if (!tip) return;
    var loc = partyLocations[idx];
    if (!loc) return;
    var key = "party-" + idx;
    if (openTooltipMarker === key) {
      closeMapTooltip();
      return;
    }
    openTooltipMarker = key;
    var mk = mapMarkers.find(function (m) { return m.id === loc.marker_id; });
    var place = mk ? mk.label : "somewhere";
    var html = '<p class="tip-title">Party: ' + escapeHtml(loc.label) + '</p>' +
      '<p class="tip-notes">At ' + escapeHtml(place) + '</p>';
    if (mk) html += '<p class="tip-notes">' + escapeHtml(worldCoord(mk.x, mk.y)) + '</p>';
    if (partyEntryTitle) html += '<p class="tip-notes">As of "' + escapeHtml(partyEntryTitle) + '"' + (partyEntryDate ? ' (' + escapeHtml(fmtTime(partyEntryDate)) + ')' : '') + '</p>';
    tip.innerHTML = html;
    var wrap = $("map-wrap");
    var px = mk ? fineCoord(mk.x) / MAP_COLS * wrap.clientWidth : wrap.clientWidth / 2;
    var pinY = mk ? fineCoord(mk.y) / MAP_ROWS * wrap.clientHeight : wrap.clientHeight / 2;
    tip.classList.remove("hidden");
    tip.classList.remove("below");
    tip.style.transform = "";
    var tipH = tip.offsetHeight;
    var tipW = tip.offsetWidth;
    tip.style.left = Math.min(Math.max(px, tipW / 2 + 6), Math.max(tipW / 2 + 6, wrap.clientWidth - tipW / 2 - 6)) + "px";
    if (pinY - tipH - 14 >= 0) {
      tip.style.top = pinY + "px";
    } else if (pinY + 16 + tipH <= wrap.clientHeight) {
      tip.style.top = pinY + "px";
      tip.classList.add("below");
    } else {
      tip.style.top = Math.max(8, wrap.clientHeight - tipH - 8) + "px";
      tip.style.transform = "translate(-50%, 0)";
    }
    tip.scrollIntoView({ block: "nearest", inline: "nearest" });
  }

  // ---------- Characters ----------

  var PLAYERS = [
    { player: "nathan", label: "Nathan's character" },
    { player: "angela", label: "Angela's character" }
  ];

  var charPlayers = [];
  var charByPlayer = {};

  async function loadCharacters() {
    var list = $("characters-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("characters").select("*").eq("party_id", tableId());
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load characters.</p>';
      return;
    }
    await syncNpcLevels(res.data);
    var rows = res.data || [];
    // Step 3: the change log and the combatant list, so the cards can
    // show recent changes, the in-combat HP, and the slot picker.
    await loadCharChanges();
    await refreshCombatantList();
    // Pending characters (join_mode "pending") are not in the party yet:
    // they live in the approval section on the campaign Home view, not
    // in charByPlayer, so nothing else in the hub (tokens, rolls,
    // effects) can see them.
    var pending = rows.filter(function (c) { return !isNpcPlayer(c.player) && c.join_mode === "pending" && !c.dismissed; });
    var pendingKeys = {};
    pending.forEach(function (c) { pendingKeys[c.player] = true; });
    var byPlayer = {};
    rows.forEach(function (c) {
      if (c.join_mode === "pending") return;
      byPlayer[c.player] = c;
    });
    charByPlayer = byPlayer;
    // The mode follows the host's chosen role for this campaign
    // (v257). Derive it from these fresh rows before rendering the
    // character list, so DM-only buttons follow the chosen role.
    applyDerivedMode(rows);
    // Portraits may have just arrived after the area tokens first rendered
    // (the Maps tab can open before Characters loads), so refresh the
    // tokens now that the faces are known.
    renderAreaTokens();
    // The player list comes from this campaign's characters. The
    // nathan/angela slots are only for the couples campaign, so a new
    // campaign does not start with their empty cards.
    var players = campaignId() === COUPLES_CAMPAIGN_ID
      ? PLAYERS.filter(function (p) { return !pendingKeys[p.player]; })
      : [];
    var seen = {};
    players.forEach(function (p) { seen[p.player] = true; });
    rows.forEach(function (c) {
      if (c.player && !seen[c.player] && c.join_mode !== "pending" && !(isNpcPlayer(c.player) && c.dismissed)) {
        seen[c.player] = true;
        players.push({ player: c.player, label: labelFromPlayer(c.player) });
      }
    });
    charPlayers = players;
    // Guess which character is mine, once, from the email address.
    if (!myPlayerKey()) {
      var guessed = guessMyPlayerKey(rows);
      if (guessed) setMyPlayerKey(guessed);
    }
    list.innerHTML = players.map(function (p) {
      var c = byPlayer[p.player];
      if (!c) return emptyCharCard(p);
      // Fix-batch #36: a sheet that was open stays open across
      // re-renders (a Realtime characters change, an HP change),
      // instead of snapping shut under the reader.
      return charCard(p, c, !!openCharSheets[p.player]);
    }).join("");
    bindCharCards(list);
    renderMoveCharacterButton();
  }

  // If a player has a character in another campaign but none here,
  // offer a "Move my character here" button at the top of the
  // Characters tab, so they can move it later if they declined the
  // prompt when they joined. DMs do not get the button.
  async function renderMoveCharacterButton() {
    var list = $("characters-list");
    if (!list || isActingDm() || !currentUser) return;
    if (list.querySelector("[data-move-character]")) return;
    var mine = myPlayerKey();
    if (mine && charByPlayer[mine]) return;
    var all = null;
    try {
      var res = await db.from("characters").select("id, name, player, campaign_id, party_id").eq("user_id", currentUser.id);
      if (res.error || !res.data) return;
      all = res.data;
    } catch (e) { return; }
    var elsewhere = (all || []).filter(function (c) { return c.party_id && c.party_id !== tableId(); });
    if (!elsewhere.length) return;
    var char = elsewhere[0];
    var oldName = "another campaign";
    try {
      var cn = await db.from("parties").select("name").eq("id", char.party_id).single();
      if (!cn.error && cn.data && cn.data.name) oldName = cn.data.name;
    } catch (e) {}
    var label = char.name ? char.name + " (" + playerLabel(char.player) + ")" : playerLabel(char.player);
    var card = document.createElement("div");
    card.className = "card";
    card.innerHTML = '<p class="title">Your character is in ' + escapeHtml(oldName) + '</p>' +
      '<p>' + escapeHtml(label) + ' lives with you. Move it here to play in this campaign. This leaves your party in ' + escapeHtml(oldName) + '.</p>' +
      '<div class="actions"><button type="button" data-move-character="' + char.id + '">Move ' + escapeHtml(char.name || "my character") + ' here</button></div>';
    list.insertBefore(card, list.firstChild);
    var btn = card.querySelector("[data-move-character]");
    if (btn) btn.addEventListener("click", function () { offerCharacterMove(char); });
  }

  // ---------- Character approval (DM approves new characters) ----------
  //
  // A new player character starts with join_mode "pending" and cannot
  // roll, act, or appear in the party until the DM approves it. The
  // pending marker rides on join_mode because there is no
  // characters.status column yet (see PHASE-1-DESIGN.md, Character
  // creation and joining). When that column lands, the migration moves
  // join_mode "pending" rows to status "pending" and this code switches
  // to reading status.

  var SRD_RACES = ["human", "elf", "dwarf", "halfling", "gnome", "half-elf", "half-orc", "tiefling", "dragonborn"];
  var SRD_CLASSES = ["barbarian", "bard", "cleric", "druid", "fighter", "monk", "paladin", "ranger", "rogue", "sorcerer", "warlock", "wizard"];

  function pendingCharFlags(c) {
    var flags = [];
    var race = String(c.race || "").toLowerCase().trim();
    if (race && SRD_RACES.indexOf(race) === -1) flags.push('Race "' + c.race + '" is outside the SRD/PHB.');
    var cls = classKey(c.class);
    if (cls && SRD_CLASSES.indexOf(cls) === -1) flags.push('Class "' + c.class + '" is outside the SRD/PHB.');
    ["str", "dex", "con", "int", "wis", "cha"].forEach(function (ab) {
      if (typeof c[ab] === "number" && c[ab] > 20) flags.push(ab.toUpperCase() + " " + c[ab] + " is above 20, impossible without magic.");
      else if (typeof c[ab] === "number" && c[ab] > 18) flags.push(ab.toUpperCase() + " " + c[ab] + " is above 18, only possible with a racial bonus.");
    });
    return flags;
  }

  function pendingCharCard(c) {
    var scores = ["str", "dex", "con", "int", "wis", "cha"].map(function (ab) {
      return '<div class="sheet-score"><span class="score-name">' + ab.toUpperCase() + '</span><span class="score-val">' + (c[ab] === null || c[ab] === undefined ? "-" : c[ab]) + '</span></div>';
    }).join("");
    var flags = pendingCharFlags(c);
    var flagsHtml = flags.length
      ? '<p><strong>For the DM to check</strong></p><ul class="inventory">' + flags.map(function (f) { return "<li>" + escapeHtml(f) + "</li>"; }).join("") + '</ul>'
      : '<p class="meta">Nothing non-standard spotted. Check the Dice tab for this player\'s stat rolls.</p>';
    var actions = isActingDm()
      ? '<div class="actions"><button type="button" data-pending-approve="' + c.player + '">Approve</button>' +
        '<button type="button" class="small-danger" data-pending-reject="' + c.player + '">Reject</button></div>'
      : '<p class="meta">Waiting for the DM to approve this character.</p>';
    return '<div class="card sheet pending-card">' +
      '<div class="char-head"><span class="name">' + escapeHtml(c.name || "Unnamed") + '</span>' +
      '<span class="level">' + escapeHtml(labelFromPlayer(c.player)) + '</span></div>' +
      '<p class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</p>' +
      '<div class="sheet-scores">' + scores + '</div>' +
      (c.inventory ? '<p><strong>Inventory</strong></p>' + listHtml(textLines(c.inventory)) : '') +
      flagsHtml + actions + '</div>';
  }

  function renderPendingCharacters(pending) {
    var wrap = $("pending-list");
    if (!wrap) return;
    var visible = pending.filter(function (c) { return isActingDm() || c.player === myPlayerKey(); });
    if (!visible.length) { wrap.innerHTML = ""; return; }
    wrap.innerHTML = '<h3>Waiting for DM approval</h3>' +
      '<p class="hint">New characters cannot roll, act, or appear in the party until the DM approves them.</p>' +
      visible.map(pendingCharCard).join("");
    wrap.querySelectorAll("[data-pending-approve]").forEach(function (btn) {
      btn.addEventListener("click", function () { approvePendingCharacter(btn.dataset.pendingApprove); });
    });
    wrap.querySelectorAll("[data-pending-reject]").forEach(function (btn) {
      btn.addEventListener("click", function () { rejectPendingCharacter(btn.dataset.pendingReject); });
    });
  }

  async function approvePendingCharacter(player) {
    if (!isActingDm()) return;
    var res = await db.from("characters").update({ join_mode: null, status: "approved" }).eq("party_id", tableId()).eq("player", player);
    if (res.error) {
      appAlert("Could not approve. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  async function rejectPendingCharacter(player) {
    if (!isActingDm()) return;
    if (!(await appConfirm("Reject this character? It goes back to its owner's vault."))) return;
    var rowRes = await db.from("characters").select("id").eq("party_id", tableId()).eq("player", player).single();
    if (rowRes.error || !rowRes.data) { appAlert("Could not reject. Check the connection and try again."); return; }
    var res = await db.rpc("kick_character", { p_character_id: rowRes.data.id });
    if (res.error) { appAlert(gateErrorMessage(res.error) || "Could not reject. Check the connection and try again."); return; }
    loadCharacters();
    loadHomeParty();
  }

  async function loadCompanions() {
    var statusEl = $("companions-status");
    var list = $("companions-list");
    if (!configured) {
      statusEl.innerHTML = "";
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("characters").select("*").eq("party_id", tableId());
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load companions.</p>';
      return;
    }
    var rows = res.data || [];
    var byPlayer = {};
    rows.forEach(function (c) { byPlayer[c.player] = c; });
    var counts = partyCounts(rows);
    var locked = await recruitmentLocked();
    var targetLevel = npcTargetLevel(rows);
    var open = 6 - counts.real - counts.npcs;
    var status = "";
    if (locked) status = '<p class="meta">Recruitment is closed. The campaign has started, so no companions can be added.</p>';
    else status = '<p class="meta">Recruitment is open. Pick up to ' + open + ' companion' + (open === 1 ? '' : 's') + ' to fill the party of 6. Once the first story entry is posted, recruitment closes.</p>';
    status += '<p class="meta">Party: ' + counts.real + ' player' + (counts.real === 1 ? '' : 's') + ' + ' + counts.npcs + ' companion' + (counts.npcs === 1 ? '' : 's') + ' of 6. Companions scale to level ' + targetLevel + ' (average of the players, rounded up) and carry no gold.</p>';
    statusEl.innerHTML = status;
    list.innerHTML = NPC_ROSTER.map(function (entry) {
      return npcRosterCard(entry, byPlayer["npc_" + entry.key], locked, counts, targetLevel);
    }).join("");
    bindCompanionCards();
  }

  function npcRosterDetails(entry, targetLevel) {
    var pseudo = { level: targetLevel, str: entry.str, dex: entry.dex, con: entry.con, int: entry.int, wis: entry.wis, cha: entry.cha, skills: entry.skills, class: entry.class };
    var pb = profBonus(targetLevel);
    var scoresHtml = ["str", "dex", "con", "int", "wis", "cha"].map(function (ab) {
      return '<div class="sheet-score"><span class="mod">' + fmtMod(abilityMod(entry[ab])) + '</span><span class="score-name">' + ab.toUpperCase() + '</span><span class="score-val">' + entry[ab] + '</span></div>';
    }).join("");
    var saveProfs = SAVE_PROFS[classKey(entry.class)] || [];
    var saveNames = { str: "Strength", dex: "Dexterity", con: "Constitution", int: "Intelligence", wis: "Wisdom", cha: "Charisma" };
    var savesHtml = ["str", "dex", "con", "int", "wis", "cha"].map(function (ab) {
      var prof = saveProfs.indexOf(ab) !== -1;
      var bonus = abilityMod(entry[ab]) + (prof ? pb : 0);
      return '<div class="sheet-line' + (prof ? ' prof' : '') + '"><span class="dot">' + (prof ? "●" : "○") + '</span><span>' + saveNames[ab] + '</span><span class="num">' + fmtMod(bonus) + '</span></div>';
    }).join("");
    var skillsHtml = SKILLS.map(function (sk) {
      var r = skillBonus(pseudo, sk[0], sk[1]);
      return '<div class="sheet-line' + (r.proficient ? ' prof' : '') + '"><span class="dot">' + (r.proficient ? "●" : "○") + '</span><span>' + sk[0] + ' (' + sk[1].toUpperCase() + ')</span><span class="num">' + fmtMod(r.bonus) + '</span></div>';
    }).join("");
    var perc = skillBonus(pseudo, "Perception", "wis");
    var atkLines = textLines(entry.attacks);
    var attacksHtml = "";
    if (atkLines.length) {
      var rows = atkLines.map(function (line) {
        var parts = line.split(",").map(function (s) { return s.trim(); });
        return "<tr><td>" + escapeHtml(parts[0] || line) + "</td><td>" + escapeHtml(parts[1] || "-") + "</td><td>" + escapeHtml(parts.slice(2).join(", ") || "-") + "</td></tr>";
      }).join("");
      attacksHtml = '<p><strong>Attacks</strong></p><table class="sheet-attacks"><tr><th>Name</th><th>Attack</th><th>Damage</th></tr>' + rows + '</table>';
    }
    var spellLines = textLines(entry.spells);
    var sp = spellStats(pseudo);
    var spellsHtml = "";
    if (spellLines.length) {
      spellsHtml = '<p><strong>Spells</strong></p>' +
        (sp ? '<p class="meta">Spell save DC ' + sp.dc + ' · Spell attack ' + fmtMod(sp.attack) + '</p>' : '') +
        listHtml(spellLines);
    }
    var featLines = textLines(entry.features);
    var featuresHtml = featLines.length ? '<p><strong>Features &amp; Traits</strong></p>' + listHtml(featLines) : "";
    var invLines = textLines(entry.inventory);
    var invHtml = invLines.length ? listHtml(invLines) : '<p class="empty">No items yet.</p>';
    return '<div class="sheet-scores">' + scoresHtml + '</div>' +
      '<p><strong>Saving Throws</strong></p><div class="sheet-list">' + savesHtml + '</div>' +
      '<p><strong>Skills</strong></p><div class="sheet-list">' + skillsHtml + '</div>' +
      '<p class="meta">Passive Perception ' + (10 + perc.bonus) + '</p>' +
      attacksHtml + spellsHtml + featuresHtml +
      '<p><strong>Inventory</strong></p>' + invHtml;
  }

  function npcRosterCard(entry, row, locked, counts, targetLevel) {
    var recruited = !!row && !row.dismissed;
    var dismissed = !!row && !!row.dismissed;
    var maxHp = npcMaxHp(entry, targetLevel);
    var hpLine = recruited ? (row.hp + " / " + row.max_hp) : (maxHp + " max");
    var picHtml = entry.image
      ? '<img class="npc-pic" src="' + escapeHtml(entry.image) + '" alt="">'
      : '<div class="npc-pic npc-pic-fallback">' + escapeHtml(entry.class.charAt(0)) + '</div>';
    var action = "";
    if (!isActingDm()) {
      action = '<p class="meta">Only the DM can recruit or dismiss companions.</p>';
    } else if (dismissed) {
      action = '<p class="meta">Dismissed. Recruit again to bring them back to the table.</p>';
    } else if (recruited) {
      action = '<p class="meta">In the party · ' + escapeHtml(joinModeLabel(row.join_mode)) + '</p>' +
        '<div class="actions"><button type="button" data-mode="interact" data-dismiss-npc="' + entry.key + '">Dismiss</button></div>';
    } else if (locked) {
      action = '<p class="meta">Recruitment closed.</p>';
    } else if (counts.real + counts.npcs >= 6) {
      action = '<p class="meta">The party is full (6).</p>';
    } else {
      action = '<div class="actions"><label>Join as <select data-mode="interact" data-join-mode="' + entry.key + '"><option value="story">Met in the story</option><option value="start">Started with the party</option></select></label>' +
        '<button type="button" data-mode="interact" data-recruit-npc="' + entry.key + '">Recruit</button></div>';
    }
    return '<div class="card sheet npc">' +
      '<div class="npc-summary">' + picHtml +
      '<div class="npc-id"><span class="name">' + escapeHtml(entry.name) + '</span>' +
      '<span class="meta">' + escapeHtml(entry.race) + ' ' + escapeHtml(entry.class) + ' - Level ' + targetLevel + '</span>' +
      '<span class="meta">HP ' + hpLine + ' · AC ' + entry.ac + '</span>' +
      '<span class="meta">' + escapeHtml(entry.blurb) + '</span></div>' +
      '<button type="button" class="npc-toggle" data-npc-toggle="roster-' + entry.key + '">Full stats</button>' +
      '</div>' +
      '<div class="npc-details hidden" data-npc-details="roster-' + entry.key + '">' + npcRosterDetails(entry, targetLevel) + '</div>' +
      action +
      '</div>';
  }

  function bindCompanionCards() {
    document.querySelectorAll('[data-npc-toggle^="roster-"]').forEach(function (btn) {
      btn.addEventListener("click", function () {
        var card = btn.closest(".card");
        var details = card ? card.querySelector('[data-npc-details="' + btn.dataset.npcToggle + '"]') : null;
        if (!details) details = document.querySelector('[data-npc-details="' + btn.dataset.npcToggle + '"]');
        if (!details) return;
        var hidden = details.classList.toggle("hidden");
        btn.classList.toggle("active", !hidden);
        var hapticLabel = btn.querySelector("label.haptic-tick");
        btn.textContent = hidden ? "Full stats" : "Hide full stats";
        if (hapticLabel) btn.appendChild(hapticLabel);
      });
    });
    document.querySelectorAll("[data-recruit-npc]").forEach(function (btn) {
      btn.addEventListener("click", function () { recruitNpc(btn.dataset.recruitNpc); });
    });
    document.querySelectorAll("[data-dismiss-npc]").forEach(function (btn) {
      btn.addEventListener("click", function () { dismissNpc(btn.dataset.dismissNpc); });
    });
  }

  async function recruitNpc(key) {
    var entry = npcRosterByKey(key);
    if (!entry) return;
    if (!isActingDm()) return; // companions are recruited by the DM
    var sel = document.querySelector('[data-join-mode="' + key + '"]');
    var mode = sel ? sel.value : "story";
    var res = await db.from("characters").select("*").eq("party_id", tableId());
    var rows = (res.data || []);
    var counts = partyCounts(rows);
    if (counts.real + counts.npcs >= 6) { appAlert("The party is full (6)."); return; }
    if (await recruitmentLocked()) { appAlert("Recruitment is closed. The campaign has started."); loadCompanions(); return; }
    var targetLevel = npcTargetLevel(rows);
    var maxHp = npcMaxHp(entry, targetLevel);
    var existing = rows.filter(function (c) { return c.player === "npc_" + key; })[0];
    if (existing && existing.dismissed) {
      var re = await db.from("characters").update({ dismissed: false, join_mode: mode, updated_at: new Date().toISOString() }).eq("id", existing.id);
      if (re.error) { appAlert(gateErrorMessage(re.error) || ("Could not recruit " + entry.name + ".")); return; }
      loadCompanions(); loadCharacters(); return;
    }
    var insert = {
      player: "npc_" + key,
      name: entry.name, race: entry.race, class: entry.class, background: entry.background,
      level: targetLevel, hp: maxHp, max_hp: maxHp, temp_hp: 0, ac: entry.ac,
      str: entry.str, dex: entry.dex, con: entry.con, int: entry.int, wis: entry.wis, cha: entry.cha,
      skills: entry.skills, attacks: entry.attacks, spells: entry.spells, features: entry.features,
      inventory: entry.inventory, gold: 0, join_mode: mode, dismissed: false,
      hit_dice_used: 0, death_save_successes: 0, death_save_failures: 0,
      updated_at: new Date().toISOString()
    };
    var ins = await db.rpc("create_character_at_table", { p_party_id: tableId(), p_row: insert });
    if (ins.error) { appAlert(gateErrorMessage(ins.error) || ("Could not recruit " + entry.name + ".")); return; }
    loadCompanions();
    loadCharacters();
  }

  async function dismissNpc(key) {
    var entry = npcRosterByKey(key);
    if (!entry) return;
    if (!isActingDm()) return; // companions are dismissed by the DM
    if (!(await appConfirm("Dismiss " + entry.name + "? They leave the table until recruited again."))) return;
    await db.from("characters").update({ dismissed: true, updated_at: new Date().toISOString() }).eq("party_id", tableId()).eq("player", "npc_" + key);
    loadCompanions();
    loadCharacters();
  }

  function labelFromPlayer(player) {
    var words = String(player).split(/[-_ ]+/).filter(Boolean).map(function (w) {
      return w.charAt(0).toUpperCase() + w.slice(1);
    });
    var name = words.join(" ") || String(player);
    return name + "'s character";
  }

  function playerLabel(player) {
    for (var i = 0; i < PLAYERS.length; i++) {
      if (PLAYERS[i].player === player) return PLAYERS[i].label;
    }
    return labelFromPlayer(player);
  }

  function emptyCharCard(p) {
    return '<div class="card">' +
      '<p class="title">' + escapeHtml(p.label) + '</p>' +
      '<p class="empty">Not built yet</p>' +
      '<div class="actions"><button type="button" data-mode="interact" data-build="' + p.player + '">Build character</button></div>' +
      '</div>';
  }

  // ---------- Character sheet math (same as the real 5E sheet) ----------

  function abilityMod(score) {
    if (score === null || score === undefined || isNaN(score)) return 0;
    return Math.floor((score - 10) / 2);
  }

  function fmtMod(mod) {
    return (mod >= 0 ? "+" : "") + mod;
  }

  function profBonus(level) {
    var l = level || 1;
    if (l >= 17) return 6;
    if (l >= 13) return 5;
    if (l >= 9) return 4;
    if (l >= 5) return 3;
    return 2;
  }

  var SAVE_PROFS = {
    barbarian: ["str", "con"], bard: ["dex", "cha"], cleric: ["wis", "cha"],
    druid: ["int", "wis"], fighter: ["str", "con"], monk: ["str", "dex"],
    paladin: ["wis", "cha"], ranger: ["str", "dex"], rogue: ["dex", "int"],
    sorcerer: ["con", "cha"], warlock: ["wis", "cha"], wizard: ["int", "wis"]
  };

  function classKey(cls) {
    var s = String(cls || "").toLowerCase().replace(/\(.*\)/, "").trim();
    var words = s.split(/\s+/).filter(Boolean);
    return words.length ? words[words.length - 1] : "";
  }

  var SKILLS = [
    ["Acrobatics", "dex"], ["Animal Handling", "wis"], ["Arcana", "int"],
    ["Athletics", "str"], ["Deception", "cha"], ["History", "int"],
    ["Insight", "wis"], ["Intimidation", "cha"], ["Investigation", "int"],
    ["Medicine", "wis"], ["Nature", "int"], ["Perception", "wis"],
    ["Performance", "cha"], ["Persuasion", "cha"], ["Religion", "int"],
    ["Sleight of Hand", "dex"], ["Stealth", "dex"], ["Survival", "wis"]
  ];

  function parseSkillNames(skillsText) {
    return (skillsText || "").split("\n").map(function (s) {
      return s.trim().replace(/\s*[+-]\d+\s*$/, "").trim().toLowerCase();
    }).filter(Boolean);
  }

  function skillBonus(c, skillName, ability) {
    var mod = abilityMod(c[ability]);
    var prof = parseSkillNames(c.skills).indexOf(skillName.toLowerCase()) !== -1;
    return { bonus: mod + (prof ? profBonus(c.level) : 0), proficient: prof };
  }

  var SPEEDS = { halfling: 25, gnome: 25, dwarf: 25 };

  function speedFor(race) {
    var s = String(race || "").toLowerCase();
    for (var k in SPEEDS) { if (s.indexOf(k) !== -1) return SPEEDS[k]; }
    return 30;
  }

  var CASTER_ABILITY = { bard: "cha", cleric: "wis", druid: "wis", paladin: "cha", ranger: "wis", sorcerer: "cha", warlock: "cha", wizard: "int" };

  function spellStats(c) {
    var ab = CASTER_ABILITY[classKey(c.class)];
    if (!ab) return null;
    var mod = abilityMod(c[ab]);
    var pb = profBonus(c.level);
    return { dc: 8 + pb + mod, attack: pb + mod };
  }

  // ---------- Step 3: spell slots (v220) ----------
  // Slot totals come from the 2024 slot table (class + level). The app
  // only stores how many are used (slots_used); the totals are derived.
  // Track, not trade (Nathan, 2026-12-01): Cast spends exactly the
  // level the player picks. Nothing converts slots between levels, and
  // an empty picked level errors instead of grabbing a higher one.
  // Fighter and rogue are third casters, but no subclass is stored,
  // so no slots are shown for them.
  var FULL_CASTER_SLOTS = {
    1: [2, 0, 0, 0, 0, 0, 0, 0, 0], 2: [3, 0, 0, 0, 0, 0, 0, 0, 0],
    3: [4, 2, 0, 0, 0, 0, 0, 0, 0], 4: [4, 3, 0, 0, 0, 0, 0, 0, 0],
    5: [4, 3, 2, 0, 0, 0, 0, 0, 0], 6: [4, 3, 3, 0, 0, 0, 0, 0, 0],
    7: [4, 3, 3, 1, 0, 0, 0, 0, 0], 8: [4, 3, 3, 2, 0, 0, 0, 0, 0],
    9: [4, 3, 3, 3, 1, 0, 0, 0, 0], 10: [4, 3, 3, 3, 2, 0, 0, 0, 0],
    11: [4, 3, 3, 3, 2, 1, 0, 0, 0], 12: [4, 3, 3, 3, 2, 1, 0, 0, 0],
    13: [4, 3, 3, 3, 2, 1, 1, 0, 0], 14: [4, 3, 3, 3, 2, 1, 1, 0, 0],
    15: [4, 3, 3, 3, 2, 1, 1, 1, 0], 16: [4, 3, 3, 3, 2, 1, 1, 1, 0],
    17: [4, 3, 3, 3, 2, 1, 1, 1, 1], 18: [4, 3, 3, 3, 3, 1, 1, 1, 1],
    19: [4, 3, 3, 3, 3, 2, 1, 1, 1], 20: [4, 3, 3, 3, 3, 2, 2, 1, 1]
  };
  var HALF_CASTER_SLOTS = {
    1: [0, 0, 0, 0, 0], 2: [2, 0, 0, 0, 0], 3: [3, 0, 0, 0, 0],
    4: [3, 0, 0, 0, 0], 5: [4, 2, 0, 0, 0], 6: [4, 2, 0, 0, 0],
    7: [4, 3, 0, 0, 0], 8: [4, 3, 0, 0, 0], 9: [4, 3, 2, 0, 0],
    10: [4, 3, 2, 0, 0], 11: [4, 3, 3, 0, 0], 12: [4, 3, 3, 0, 0],
    13: [4, 3, 3, 1, 0], 14: [4, 3, 3, 1, 0], 15: [4, 3, 3, 2, 0],
    16: [4, 3, 3, 2, 0], 17: [4, 3, 3, 3, 1], 18: [4, 3, 3, 3, 1],
    19: [4, 3, 3, 3, 2], 20: [4, 3, 3, 3, 2]
  };
  // Warlock pact slots: all slots are one level, the count grows.
  function warlockPactSlots(level) {
    var lvl = level || 1;
    var pactLevel = lvl < 3 ? 1 : lvl < 5 ? 2 : lvl < 7 ? 3 : lvl < 9 ? 4 : 5;
    var count = lvl < 2 ? 1 : lvl < 11 ? 2 : lvl < 17 ? 3 : 4;
    return { level: pactLevel, total: count };
  }
  // Slot totals per level (1-9) for a character, or null when the class
  // has no slots to show. Warlocks return a single entry keyed by
  // their pact level.
  function slotTotals(c) {
    var key = classKey(c.class);
    var lvl = c.level || 1;
    if (key === "warlock") {
      var pact = warlockPactSlots(lvl);
      var out = {};
      out[pact.level] = pact.total;
      return out;
    }
    var table = null;
    if (key === "bard" || key === "cleric" || key === "druid" || key === "sorcerer" || key === "wizard") table = FULL_CASTER_SLOTS;
    else if (key === "paladin" || key === "ranger") table = HALF_CASTER_SLOTS;
    else return null;
    var row = table[Math.min(Math.max(lvl, 1), 20)] || table[1];
    var totals = {};
    row.forEach(function (n, i) { if (n > 0) totals[i + 1] = n; });
    return totals;
  }
  function slotsUsedMap(c) {
    var used = c.slots_used || {};
    var out = {};
    Object.keys(used).forEach(function (k) { out[parseInt(k, 10)] = used[k] || 0; });
    return out;
  }
  function ordinal(n) {
    n = parseInt(n, 10);
    if (n === 1) return "1st";
    if (n === 2) return "2nd";
    if (n === 3) return "3rd";
    return n + "th";
  }

  // ---------- Spell descriptions (v221) ----------
  // One-line summaries of what each spell does, for the "?" button
  // on a spell row. Written as short summaries, not spell text.
  // Covers every cantrip and 1st-level spell the app can produce
  // (the random character lists and the companions). A spell with no
  // entry here shows "No description yet."
  var SPELL_DESCRIPTIONS = {
    // Cantrips
    "Acid Splash": "Splash acid on one or two creatures close together; each takes 1d6 acid damage on a failed Dexterity save.",
    "Blade Ward": "Until your next turn, you resist bludgeoning, piercing, and slashing damage from weapon attacks.",
    "Chill Touch": "A ghostly hand deals 1d8 necrotic damage and stops the target regaining hit points until your next turn.",
    "Dancing Lights": "Create up to four torch-sized lights that hover and move where you direct them.",
    "Druidcraft": "A small nature trick: predict the weather, make a flower bloom, light or snuff a small flame, or make a tiny harmless effect.",
    "Eldritch Blast": "A beam of crackling energy; 1d10 force damage on a hit, and more beams as you level.",
    "Elementalism": "Shape a small piece of an element: a puff of air, a spark, a splash of water, or a clod of earth, with a minor effect.",
    "Fire Bolt": "Hurl a mote of fire; 1d10 fire damage on a hit, and it can light flammable objects.",
    "Friends": "For a minute, a creature you choose regards you as a friend; it knows it was charmed when the spell ends.",
    "Guidance": "Touch a willing creature; once before the spell ends, it can add 1d4 to one ability check it makes.",
    "Light": "An object you touch glows with bright light for an hour.",
    "Mage Hand": "A spectral floating hand that can move and carry a light object up to 30 feet away.",
    "Mending": "Repair a single break or tear in a small object, like a broken key or a torn cloak.",
    "Message": "Whisper a short message to a creature you can see within range; only it hears you, and it can answer the same way.",
    "Mind Sliver": "A spike of psychic energy; 1d6 psychic damage and the target subtracts 1d4 from its next saving throw.",
    "Minor Illusion": "Create a small still image or a sound that lasts a minute; a creature can tell it is false by investigating it.",
    "Poison Spray": "A puff of noxious gas; a creature within 10 feet takes 1d12 poison damage on a failed Constitution save.",
    "Prestidigitation": "A small magic trick: light or snuff a candle, clean or soil an object, chill or warm food, or make a tiny harmless effect.",
    "Produce Flame": "A flame appears in your hand, shedding light; you can hurl it for 1d8 fire damage.",
    "Ray of Frost": "A frigid beam; 1d8 cold damage on a hit, and the target's speed drops by 10 feet until your next turn.",
    "Resistance": "Touch a willing creature; once before the spell ends, it can add 1d4 to one saving throw it makes.",
    "Sacred Flame": "Radiant flame descends on a creature you can see; 1d8 radiant damage on a failed Dexterity save, and cover does not help it.",
    "Shillelagh": "Your club or quarterstaff becomes magical for a minute, using your spellcasting ability for attack and damage, 1d8 damage.",
    "Shocking Grasp": "Lightning springs from your hand; 1d8 lightning damage on a hit, and the target cannot take reactions until its next turn.",
    "Sorcerous Burst": "A burst of chaotic energy; 1d8 damage of a type you choose on a hit, and it can explode again on an 8.",
    "Spare the Dying": "Touch a living creature at 0 hit points; it becomes stable and stops making death saving throws.",
    "Starry Wisp": "A mote of starlight; 1d8 radiant damage on a hit, and the target sheds dim light until your next turn.",
    "Thaumaturgy": "A small divine wonder: your voice booms, a flame flickers, the ground trembles, or a door slams, up to three at once.",
    "Thorn Whip": "A vine lashes out; 1d6 piercing damage on a hit, and you pull the target up to 10 feet closer to you.",
    "Thunderclap": "A burst of thunder; every creature within 5 feet takes 1d6 thunder damage on a failed Constitution save.",
    "Toll the Dead": "A bell tolls; a creature takes 1d8 necrotic damage, or 1d12 if it is already missing hit points, on a failed Wisdom save.",
    "True Strike": "Point at a creature; you gain advantage on your next attack roll against it, and the attack can use your spellcasting ability.",
    "Vicious Mockery": "You insult a creature; it takes 1d4 psychic damage and has disadvantage on its next attack, on a failed Wisdom save.",
    "Word of Radiance": "A flash of divine light; each creature you choose within 5 feet takes 1d6 radiant damage on a failed Constitution save.",
    // 1st-level spells
    "Alarm": "Set a magical alarm on a door, window, or small area; it sounds a mental or audible alert if a creature enters.",
    "Animal Friendship": "Charm a beast you can see; it regards you as a friend for 24 hours, on a failed Wisdom save.",
    "Armor of Agathys": "A frosty shell gives you 5 temporary hit points per spell level, and a creature that hits you with a melee attack takes 5 cold damage per level.",
    "Arms of Hadar": "Dark tendrils erupt; each creature within 10 feet takes 2d6 necrotic damage and cannot take reactions, on a failed Strength save.",
    "Bane": "Up to three creatures subtract 1d4 from attack rolls and saving throws for a minute, on failed Charisma saves.",
    "Bless": "Up to three creatures add 1d4 to attack rolls and saving throws for a minute.",
    "Burning Hands": "A cone of flame; each creature in a 15-foot cone takes 3d6 fire damage on a failed Dexterity save.",
    "Charm Person": "A humanoid regards you as a friendly acquaintance for an hour, on a failed Wisdom save; it knows it was charmed when the spell ends.",
    "Chromatic Orb": "Hurl an orb of energy; 3d8 damage of a type you choose (acid, cold, fire, lightning, poison, or thunder) on a hit.",
    "Color Spray": "A dazzling fan of light blinds creatures, weakest first, until the end of your next turn.",
    "Command": "Speak a one-word command; the creature obeys it on its next turn (approach, drop, flee, grovel, halt), on a failed Wisdom save.",
    "Compelled Duel": "Challenge a creature; it has disadvantage on attacks against anyone but you, and cannot move more than 30 feet from you, on a failed Wisdom save.",
    "Comprehend Languages": "For an hour, you understand any spoken language and can read writing in a language you do not know.",
    "Create or Destroy Water": "Create or destroy up to 10 gallons of water in an open container, or rain it down in a 30-foot cube.",
    "Cure Wounds": "Touch a creature; it regains 1d8 + your spellcasting modifier hit points.",
    "Detect Evil and Good": "For 10 minutes, you sense aberrations, celestials, elementals, fey, fiends, and undead within 30 feet, and where consecrated or desecrated ground is.",
    "Detect Magic": "For 10 minutes, you sense the presence of magic within 30 feet and learn its school.",
    "Detect Poison and Disease": "For 10 minutes, you sense poison, poisonous creatures, and diseases within 30 feet.",
    "Disguise Self": "For an hour, you look like a different person, including clothing and gear; a creature can see through it by inspecting you.",
    "Dissonant Whispers": "A discordant melody only the target hears; 3d6 psychic damage and it must use its reaction to move away from you, on a failed Wisdom save.",
    "Divine Favor": "Your weapon attacks deal an extra 1d4 radiant damage for a minute.",
    "Divine Smite": "When you hit with a melee weapon attack, spend a slot to deal an extra 2d8 radiant damage, plus 1d8 per slot level above 1st.",
    "Ensnaring Strike": "Your next weapon hit wraps the target in vines; 1d6 piercing damage and it is restrained until it breaks free, on a failed Strength save.",
    "Entangle": "Plants grasp at creatures in a 20-foot square; each is restrained on a failed Strength save, and the ground is difficult terrain.",
    "Expeditious Retreat": "For 10 minutes, you can Dash as a bonus action on each of your turns.",
    "Faerie Fire": "Each creature in a 20-foot cube glows; attacks against an affected creature have advantage, on a failed Dexterity save.",
    "False Life": "Gain 1d4 + 4 temporary hit points, plus 5 more per slot level above 1st.",
    "Feather Fall": "As a reaction, up to five falling creatures drift safely to the ground, taking no falling damage.",
    "Find Familiar": "Summon a spirit in the form of a small animal that serves you, can deliver touch spells, and lets you see through its eyes.",
    "Fog Cloud": "A 20-foot-radius sphere of fog heavily obscures the area for an hour.",
    "Goodberry": "Create ten berries; eating one restores 1 hit point and counts as a day of food.",
    "Grease": "A 10-foot square becomes slick; creatures there fall prone on a failed Dexterity save, and the area is difficult terrain.",
    "Guiding Bolt": "A bolt of light; 4d6 radiant damage on a hit, and the next attack against the target has advantage.",
    "Hail of Thorns": "Your next ranged weapon hit erupts in thorns; the target and creatures near it take 1d10 piercing damage, on a failed Dexterity save.",
    "Healing Word": "As a bonus action, a creature you can see within 60 feet regains 1d4 + your spellcasting modifier hit points.",
    "Hellish Rebuke": "As a reaction to being damaged, flames wreath a creature within 60 feet; 2d10 fire damage on a failed Dexterity save.",
    "Heroism": "A willing creature is immune to being frightened and gains temporary hit points equal to your spellcasting modifier at the start of each of its turns, for a minute.",
    "Hex": "Curse a creature; it takes an extra 1d6 necrotic damage from your attacks, and has disadvantage on ability checks with one ability you choose, for up to an hour.",
    "Hunter's Mark": "Mark a creature; you deal an extra 1d6 damage to it with weapon attacks and have advantage tracking it, for up to an hour.",
    "Ice Knife": "Throw a shard of ice; 1d10 piercing damage on a hit, then it explodes for 2d6 cold damage to the target and nearby creatures, on a failed Dexterity save.",
    "Identify": "Learn the properties of a magic item or a creature's spell, and whether it is affected by a spell.",
    "Illusory Script": "Write a message only you and creatures you choose can read; others see meaningless scribbles.",
    "Inflict Wounds": "Touch a creature; 3d10 necrotic damage on a hit.",
    "Jump": "Touch a willing creature; its jump distance triples for a minute.",
    "Longstrider": "Touch a willing creature; its speed increases by 10 feet for an hour.",
    "Mage Armor": "Touch a willing creature; its base Armor Class becomes 13 + its Dexterity modifier for 8 hours.",
    "Magic Missile": "Three glowing darts that always hit, each dealing 1d4 + 1 force damage, plus one more dart per slot level above 1st.",
    "Protection from Evil and Good": "A willing creature is protected from aberrations, celestials, elementals, fey, fiends, and undead; they have disadvantage attacking it, and it cannot be charmed, frightened, or possessed by them.",
    "Purify Food and Drink": "Make food and drink in a 5-foot radius safe and clean, removing poison and disease.",
    "Ray of Sickness": "A ray of sickly green; 2d8 poison damage on a hit, and the target is poisoned until the end of your next turn, on a failed Constitution save.",
    "Sanctuary": "Ward a creature; attackers must succeed on a Wisdom save to attack it, until it attacks or casts a harmful spell.",
    "Searing Smite": "Your next melee weapon hit deals an extra 1d6 fire damage and sets the target burning, taking 1d6 fire at the start of its turns until it saves.",
    "Shield": "As a reaction, a magical barrier gives you +5 Armor Class until the start of your next turn, blocking Magic Missile.",
    "Shield of Faith": "A shimmering field gives a willing creature +2 Armor Class for 10 minutes.",
    "Silent Image": "Create a silent, still image of an object or creature up to 15 feet across, lasting 10 minutes; a creature can tell it is false by investigating it.",
    "Sleep": "Roll 5d8; creatures in a 20-foot radius fall asleep, weakest first, until the total is spent or they take damage.",
    "Speak with Animals": "For 10 minutes, you can understand and speak with beasts.",
    "Tasha's Hideous Laughter": "A creature falls prone and laughs helplessly, unable to act, on a failed Wisdom save; it can save again at the end of each turn.",
    "Tenser's Floating Disk": "A floating disk of force follows you, carrying up to 500 pounds.",
    "Thunderous Smite": "Your next melee weapon hit deals an extra 2d6 thunder damage and pushes the target 10 feet away, on a failed Strength save.",
    "Thunderwave": "A wave of thunder; each creature in a 15-foot cube takes 2d8 thunder damage and is pushed 10 feet, on a failed Constitution save.",
    "Unseen Servant": "An invisible servant follows your commands for an hour, fetching, cleaning, and carrying light loads.",
    "Witch Bolt": "A beam of crackling energy; 1d12 lightning damage on a hit, and you can deal 1d12 more on later turns as an action while you keep hold of it.",
    "Wrathful Smite": "Your next melee weapon hit deals an extra 1d6 psychic damage and frightens the target, on a failed Wisdom save."
  };

  // Split the spells text into groups of individual spells. A line
  // like "Cantrips: A, B" or "1st level: A, B" gives a group with a
  // level (0 for cantrips) and a list of spell names. A "Spellbook:"
  // line is not prepared, so it renders without a Cast button. A
  // line with no recognised level falls back to a single ungrouped
  // row carrying the whole line, as v220 did.
  function spellLevelFromLabel(label) {
    var l = String(label || "").trim().toLowerCase();
    if (l === "cantrip" || l === "cantrips") return 0;
    var m = l.match(/^(\d+)(st|nd|rd|th)?(\s+level)?$/);
    if (m) return parseInt(m[1], 10);
    return null;
  }
  function parseSpellLines(lines) {
    var groups = [];
    var ungrouped = [];
    (lines || []).forEach(function (line) {
      var idx = line.indexOf(":");
      if (idx === -1) { ungrouped.push(line); return; }
      var label = line.slice(0, idx).trim();
      var rest = line.slice(idx + 1).trim();
      if (String(label).toLowerCase() === "spellbook") {
        groups.push({ level: null, label: "Spellbook", names: rest.split(",").map(function (s) { return s.trim(); }).filter(Boolean), castable: false });
        return;
      }
      var lvl = spellLevelFromLabel(label);
      if (lvl === null || !rest) { ungrouped.push(line); return; }
      groups.push({ level: lvl, label: lvl === 0 ? "Cantrips" : ordinal(lvl) + " level", names: rest.split(",").map(function (s) { return s.trim(); }).filter(Boolean), castable: true });
    });
    return { groups: groups, ungrouped: ungrouped };
  }

  // ---------- Spellbook (v222) ----------
  // Ritual-tagged 1st-level spells: these can be cast as a ritual
  // (no slot spent) from the picker. No cantrip has the ritual tag.
  var RITUAL_SPELLS = {
    "Alarm": true, "Comprehend Languages": true, "Detect Magic": true,
    "Detect Poison and Disease": true, "Find Familiar": true,
    "Identify": true, "Illusory Script": true,
    "Purify Food and Drink": true, "Speak with Animals": true,
    "Tenser's Floating Disk": true, "Unseen Servant": true
  };
  // Spells known by level (2024) for the known casters, levels 1-20.
  // Bard and sorcerer share one progression; warlock and ranger each
  // have their own. These are the max equipped leveled spells for a
  // known caster (they cast what they know).
  var SPELLS_KNOWN_BARD_SORC = [4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 15, 15, 16, 18, 18, 19, 20, 21, 22, 22];
  var SPELLS_KNOWN_WARLOCK = [2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 15, 15];
  var SPELLS_KNOWN_RANGER = [0, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11];
  // Max equipped (prepared) leveled spells for a character, or null
  // when the class has no prepared limit. Prepared casters: ability
  // modifier + level (paladin: Cha modifier + half level, minimum 1).
  // Known casters: the class spells-known table. Cantrips never count
  // against the limit.
  function preparedMax(c) {
    var key = classKey(c.class);
    var lvl = Math.min(Math.max(c.level || 1, 1), 20);
    if (key === "cleric" || key === "druid" || key === "wizard") {
      var ab = CASTER_ABILITY[key];
      return Math.max(1, abilityMod(c[ab]) + lvl);
    }
    if (key === "paladin") {
      return Math.max(1, abilityMod(c.cha) + Math.floor(lvl / 2));
    }
    if (key === "bard" || key === "sorcerer") return SPELLS_KNOWN_BARD_SORC[lvl - 1];
    if (key === "warlock") return SPELLS_KNOWN_WARLOCK[lvl - 1];
    if (key === "ranger") return SPELLS_KNOWN_RANGER[lvl - 1];
    return null;
  }
  // The counter's label matches how the class gets its spells (v223,
  // Nathan's call: keep the D&D rule, make the card clearer). Known
  // casters (bard, sorcerer, warlock, ranger) learn a fixed list, so
  // it reads "Spells Known"; prepared casters (cleric, druid, wizard,
  // paladin) choose each day, so it reads "Prepared". That is the
  // spells she knows; the slot line is how many casts she has left.
  function preparedLabel(c) {
    var key = classKey(c.class);
    if (key === "bard" || key === "sorcerer" || key === "warlock" || key === "ranger") return "Spells Known";
    if (key === "cleric" || key === "druid" || key === "wizard" || key === "paladin") return "Prepared";
    return null;
  }
  // Slot pips (v224, Nathan): the slots a character has left show as
  // squares, filled light blue while the slot is there, emptying out
  // as she casts. The reverse of death saves, which fill in as they
  // happen; these start full and drain. Display only, not a button:
  // spending a slot still goes through the Cast picker, so it is logged.
  function slotPipsHtml(lvl, total, used) {
    var left = Math.max(0, total - (used || 0));
    var pips = "";
    for (var i = 1; i <= total; i++) {
      var filled = i <= left;
      pips += '<span class="slot-pip' + (filled ? ' filled' : '') + '" title="' + ordinal(lvl) + ' level: ' + left + ' of ' + total + ' slots left">' + (filled ? "■" : "□") + '</span>';
    }
    return ordinal(lvl) + " " + pips;
  }

  // ---------- DM controls: animations (v225) ----------
  //
  // One overlay, one animation at a time, queued. showDmAnimation takes
  // { text, effect } where effect is one of gold, damage, heal, levelup,
  // slot, item, down, turn, xp, sparkle. The overlay never takes taps.
  // Automatic animations fire from the character_changes and battle_state
  // Realtime rows; DM-fired ones (custom list, turn re-flash) arrive
  // through dm_events. All of them land here.
  // v227: the banner text stays, but the visual is the event itself.
  // runDmAnimationQueue also spawns per-effect particles, flashes the
  // turn vignette for "turn", an edge hit for damage, a closing dark
  // vignette for down, and plays the effect's own sound.
  var dmAnimQueue = [];
  var dmAnimShowing = false;
  var dmAnimTimer = null;

  // DM events poll fallback (v226): Realtime stays silent for dm_events
  // on some clients even when the channel says "on", and the animation
  // is the only feature with no other refresh. The poll picks up any
  // event the live feed missed. Played IDs are remembered so an event
  // that arrives both ways only plays once. lastSeen starts at app
  // load, so old events never replay.
  var dmEventSeenIds = {};
  var dmEventLastSeen = null;

  // Character-change poll fallback (v230): same story as dm_events —
  // Realtime stays silent for character_changes on some clients, and
  // the automatic animations (damage, heal, XP, gold, item, downed,
  // level up) are driven only by that Realtime handler, so they never
  // fired. The poll picks up new rows the same way pollDmEvents does.
  // Played IDs are remembered so a change that arrives both ways only
  // animates once. lastSeen starts at app load, so old changes never
  // replay.
  var charChangeSeenIds = {};
  var charChangeLastSeen = null;

  // Battle-state poll key (v231): the current combatant + round the
  // poll last saw. A change means the turn moved, so the tracker
  // reloads (which re-renders and runs maybeFlashTurn). Recorded
  // silently on the first poll, so opening the app never flashes for
  // the turn that is already current. Reset on campaign switch, next
  // to the other poll state.
  var battleStatePollKey = null;

  // Sound effects (v227, fix-batch item 52; playback reworked in v234,
  // fix-batch item 60). One short code-generated sound per animation
  // effect, in assets/sfx/<effect>.mp3. The toggle and volume live in
  // Settings under Audio and are kept per device (hub-sfx-enabled,
  // hub-sfx-volume). iPhone ignores an audio element's `volume`, so SFX
  // route through their own GainNode, the same trick the music player
  // uses. v234: the sounds are decoded once and played through Web
  // Audio (fetch -> decodeAudioData -> AudioBufferSourceNode). The old
  // path created a fresh Audio element per banner and called play()
  // from a poll callback, which Safari's playback policy would not let
  // start, and the empty catch hid the rejection. Buffer playback needs
  // no HTMLMediaElement.play() at all, so a poll can schedule it once
  // the context is running. The context is started only from a real
  // click (the Test sound button or the music Play tap), because a
  // resume outside a gesture does not stick on iOS.
  var sfxEnabled = true;
  var sfxVolume = 0.7;
  var sfxAudioCtx = null;
  var sfxGain = null;
  try {
    var sv = parseFloat(localStorage.getItem("hub-sfx-volume"));
    if (!isNaN(sv) && sv >= 0 && sv <= 1) sfxVolume = sv;
    if (localStorage.getItem("hub-sfx-enabled") === "0") sfxEnabled = false;
  } catch (e) { /* storage unavailable: defaults stand */ }
  function sfxSliderGain() {
    var v = Math.max(0, Math.min(1, sfxVolume));
    return 0.05 + 0.95 * v * v;
  }
  // Cache one decode promise per effect, not one playback node.
  var sfxBuffers = new Map();
  async function sfxUnlock() {
    try {
      if (navigator.audioSession) navigator.audioSession.type = "playback";
    } catch (e) { /* unsupported browser, ignore */ }
    if (!sfxAudioCtx || sfxAudioCtx.state === "closed") {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) throw new Error("Web Audio unavailable");
      var ctx = new AC();
      var gain = ctx.createGain();
      gain.gain.value = sfxSliderGain();
      gain.connect(ctx.destination);
      sfxAudioCtx = ctx;
      sfxGain = gain;
      ctx.addEventListener("statechange", function () {
        console.debug("[SFX] context:", ctx.state);
      });
    }
    // This call happens before any await. Invoke sfxUnlock from the click.
    if (sfxAudioCtx.state !== "running") await sfxAudioCtx.resume();
    // Preload all ten effect buffers so the first banner has no fetch delay.
    ["heal", "damage", "down", "levelup", "xp", "gold", "slot", "item", "turn", "sparkle"].forEach(function (eff) {
      sfxLoad(eff, sfxAudioCtx);
    });
  }
  function sfxLoad(effect, ctx) {
    if (!sfxBuffers.has(effect)) {
      var url = "assets/sfx/" + effect + ".mp3";
      sfxBuffers.set(effect, fetch(url)
        .then(function (res) {
          if (!res.ok) throw new Error(url + ": HTTP " + res.status);
          return res.arrayBuffer();
        })
        .then(function (bytes) {
          return ctx.decodeAudioData(bytes);
        })
        .catch(function (err) {
          sfxBuffers.delete(effect); // Let the next attempt retry.
          throw err;
        }));
    }
    return sfxBuffers.get(effect);
  }
  function sfxSetEnabled(on) {
    sfxEnabled = !!on;
    try { localStorage.setItem("hub-sfx-enabled", sfxEnabled ? "1" : "0"); } catch (e) {}
  }
  function sfxSetVolume(v) {
    sfxVolume = Math.max(0, Math.min(1, v));
    try { localStorage.setItem("hub-sfx-volume", String(sfxVolume)); } catch (e) {}
    if (sfxGain) { try { sfxGain.gain.value = sfxSliderGain(); } catch (e) {} }
  }
  async function playDmSound(effect) {
    if (!sfxEnabled || !effect) return;
    var ctx = sfxAudioCtx;
    if (!ctx || ctx.state !== "running") {
      console.warn("[SFX] skipped:", effect, ctx ? ctx.state : "not unlocked");
      return;
    }
    try {
      var buffer = await sfxLoad(effect, ctx);
      if (!sfxEnabled || ctx !== sfxAudioCtx || ctx.state !== "running") return;
      var source = ctx.createBufferSource();
      source.buffer = buffer;
      source.connect(sfxGain);
      source.onended = function () { source.disconnect(); };
      source.start();
    } catch (err) {
      console.warn("[SFX] playback failed:", effect, err);
    }
  }
  async function onTestSoundClick() {
    try {
      await sfxUnlock();
      await playDmSound("heal");
    } catch (err) {
      console.warn("[SFX] could not start audio:", err);
    }
  }

  // Particles (v227, fix-batch item 52). One real visual per trigger:
  // the banner text stays, but the motion is the event. Counts are
  // small (12-24 spans) so phones stay cheap, and the spans are
  // removed when the banner hides, so nothing runs when idle. Turn has
  // no particles: its visual is the green edge vignette (item 51).
  var DM_PARTICLES = {
    heal:    { count: 18, motion: "rise",    colors: ["#2ecc71", "#f0c96a"] },
    damage:  { count: 16, motion: "fall",    colors: ["#c0392b", "#ff6b4a"] },
    down:    { count: 12, motion: "fall",    colors: ["#7a1f1f", "#c0392b"] },
    levelup: { count: 24, motion: "burst",   colors: ["#f0c96a", "#ffe9a8", "#ffffff"] },
    xp:      { count: 14, motion: "rise",    colors: ["#8ecdf5", "#bfe6ff"] },
    gold:    { count: 18, motion: "twinkle", colors: ["#f0c96a", "#ffe9a8"] },
    slot:    { count: 14, motion: "shimmer", colors: ["#8ecdf5", "#d6efff"] },
    item:    { count: 14, motion: "twinkle", colors: ["#b388eb", "#d9c2ff"] },
    sparkle: { count: 18, motion: "twinkle", colors: ["#f0c96a", "#ffffff", "#ffe9a8"] },
    turn:    null
  };
  function spawnDmParticles(effect) {
    var box = document.querySelector("[data-dm-anim-particles]");
    if (!box) return;
    box.innerHTML = "";
    var cfg = DM_PARTICLES[effect];
    if (!cfg) return;
    // v233, fix-batch item 61: two-size mix. The current count spawns
    // as big particles (8-16px), plus half that count again as small
    // particles (4-10px), so both sizes are in the mix, fewer small
    // than big, and the screen fills up more. Heal: 18 big + 9 small.
    var bigCount = cfg.count;
    var smallCount = Math.floor(cfg.count / 2);
    for (var i = 0; i < bigCount + smallCount; i++) {
      var s = document.createElement("span");
      var size = i < bigCount
        ? 8 + Math.floor(Math.random() * 9)
        : 4 + Math.floor(Math.random() * 7);
      var color = cfg.colors[i % cfg.colors.length];
      s.className = "dm-particle dm-p-" + cfg.motion;
      s.style.width = size + "px";
      s.style.height = size + "px";
      s.style.background = color;
      s.style.boxShadow = "0 0 8px " + color;
      s.style.animationDelay = (Math.random() * 0.6).toFixed(2) + "s";
      if (cfg.motion === "burst") {
        s.style.left = "50%";
        s.style.top = "45%";
        var ang = Math.random() * Math.PI * 2;
        var dist = 90 + Math.random() * 180;
        s.style.setProperty("--dx", Math.round(Math.cos(ang) * dist) + "px");
        s.style.setProperty("--dy", Math.round(Math.sin(ang) * dist) + "px");
      } else if (cfg.motion === "rise") {
        s.style.left = (5 + Math.random() * 90).toFixed(1) + "%";
        s.style.top = (55 + Math.random() * 35).toFixed(1) + "%";
      } else if (cfg.motion === "fall") {
        s.style.left = (5 + Math.random() * 90).toFixed(1) + "%";
        s.style.top = (Math.random() * 20).toFixed(1) + "%";
      } else {
        s.style.left = (5 + Math.random() * 90).toFixed(1) + "%";
        s.style.top = (10 + Math.random() * 75).toFixed(1) + "%";
      }
      box.appendChild(s);
    }
  }
  function clearDmParticles() {
    var box = document.querySelector("[data-dm-anim-particles]");
    if (box) box.innerHTML = "";
    var edge = document.querySelector("[data-dm-anim-edge]");
    if (edge) edge.className = "dm-anim-edge hidden";
  }

  function showDmAnimation(opts) {
    if (!opts || !opts.text) return;
    dmAnimQueue.push(opts);
    if (!dmAnimShowing) runDmAnimationQueue();
  }

  function runDmAnimationQueue() {
    if (dmAnimShowing) return;
    var next = dmAnimQueue.shift();
    if (!next) return;
    var overlay = $("dm-anim-overlay");
    var inner = overlay ? overlay.querySelector("[data-dm-anim-inner]") : null;
    if (!overlay || !inner) { dmAnimShowing = false; return; }
    dmAnimShowing = true;
    inner.textContent = next.text;
    inner.className = "dm-anim-inner dm-anim-" + (next.effect || "gold");
    overlay.classList.remove("hidden");
    // v227: the visual is the event. Particles per effect, a red edge
    // hit for damage, a dark red vignette closing in for down, and the
    // green turn vignette for turn. Each effect also plays its own
    // short sound (muted by the Settings toggle).
    spawnDmParticles(next.effect || "gold");
    var edge = overlay.querySelector("[data-dm-anim-edge]");
    if (edge) {
      if (next.effect === "damage" || next.effect === "down") {
        edge.className = "dm-anim-edge dm-edge-" + next.effect;
      } else {
        edge.className = "dm-anim-edge hidden";
      }
    }
    var vig = $("turn-vignette");
    if (vig) {
      if (next.effect === "turn") {
        // Restart the keyframe even if it just played: drop the class,
        // force a reflow, then add it back.
        vig.classList.remove("playing");
        void vig.offsetWidth;
        vig.classList.remove("hidden");
        vig.classList.add("playing");
      } else {
        vig.classList.add("hidden");
        vig.classList.remove("playing");
      }
    }
    playDmSound(next.effect || "gold");
    // The keyframe fades the banner out; hide the overlay just after.
    var ms = (next.effect === "levelup" || next.effect === "down" || next.effect === "turn") ? 6000 : 5000;
    if (dmAnimTimer) clearTimeout(dmAnimTimer);
    dmAnimTimer = setTimeout(function () {
      overlay.classList.add("hidden");
      clearDmParticles();
      if (vig) { vig.classList.add("hidden"); vig.classList.remove("playing"); }
      dmAnimShowing = false;
      dmAnimTimer = null;
      runDmAnimationQueue();
    }, ms);
  }

  // A character change row just arrived over Realtime. Reload the cards
  // (as before) and animate the change on every screen.
  function onCharacterChange(payload) {
    loadCharacters();
    loadHomeParty();
    if (!payload || payload.eventType !== "INSERT" || !payload.new) return;
    playCharChangeRow(payload.new);
  }

  function charNameById(id) {
    if (!id) return "";
    var keys = Object.keys(charByPlayer || {});
    for (var i = 0; i < keys.length; i++) {
      var c = charByPlayer[keys[i]];
      if (c && c.id === id) return c.name || "";
    }
    return "";
  }

  function characterChangeAnimation(row) {
    var kind = row.kind;
    var amount = row.amount;
    var name = charNameById(row.character_id);
    var detail = String(row.detail || "").replace(/^Log: /, "");
    var text = "";
    var effect = "";
    if (kind === "xp" && amount) {
      text = (name ? name + " " : "") + (amount > 0 ? "+" : "") + amount + " XP";
      effect = "xp";
    } else if (kind === "gold" && amount) {
      text = (name ? name + " " : "") + (amount > 0 ? "+" : "") + amount + " GP";
      effect = "gold";
    } else if (kind === "hp" && amount) {
      if (amount < 0 && row.meta && row.meta.hp_to === 0) {
        text = (name ? name + " " : "") + "is down!";
        effect = "down";
      } else if (amount < 0) {
        text = (name ? name + " " : "") + amount + " HP";
        effect = "damage";
      } else {
        text = (name ? name + " " : "") + "+" + amount + " HP";
        effect = "heal";
      }
    } else if (kind === "level" && amount) {
      text = (name ? name + " " : "") + "is now level " + amount + "!";
      effect = "levelup";
    } else if (kind === "item") {
      text = (name ? name + " " : "") + detail;
      effect = "item";
    } else if (kind === "slot") {
      text = (name ? name + " — " : "") + detail;
      effect = "slot";
    } else {
      return null;
    }
    if (!text) return null;
    return { text: text, effect: effect };
  }

  // Play one character_changes row, once. Shared by the Realtime handler
  // and the poll fallback (v230), mirroring playDmEventRow: a change
  // that arrives both ways only animates once. Returns true when the row
  // is new (unseen), whether or not it mapped to an animation, so the
  // poll knows the cards need a reload.
  function playCharChangeRow(row) {
    if (!row || !row.id) return false;
    if (charChangeSeenIds[row.id]) return false;
    charChangeSeenIds[row.id] = true;
    var anim = characterChangeAnimation(row);
    if (anim) showDmAnimation(anim);
    return true;
  }

  // Play one dm_events row, once, if it is for this client. Shared by
  // the Realtime handler and the poll fallback, so the logic lives in
  // one place. A custom animation plays for everyone in the campaign,
  // or only on the client of the player of the character it was sent
  // to. The row itself stays readable in the log by every campaign
  // member, so the table can verify it happened; a targeted send is
  // not a secret. A turn re-flash plays only for the player whose
  // character holds that turn.
  function playDmEventRow(row) {
    if (!row || !row.id) return;
    if (dmEventSeenIds[row.id]) return;
    dmEventSeenIds[row.id] = true;
    if (row.kind === "turn") {
      if (!row.target_combatant) return;
      var cur = null;
      for (var i = 0; i < combatants.length; i++) {
        if (combatants[i].id === row.target_combatant) { cur = combatants[i]; break; }
      }
      if (!cur) return;
      var ch = charForCombatant(cur);
      if (ch && ch.player === myPlayerKey()) {
        showDmAnimation({ text: "Your turn!", effect: "turn" });
      }
      return;
    }
    if (row.kind === "custom" && row.text) {
      if (row.target_character && row.target_character !== myCharacterId()) return;
      showDmAnimation({ text: row.text, effect: row.effect || "gold" });
    }
  }

  // A dm_events row just arrived over Realtime.
  function onDmEvent(payload) {
    if (!payload || payload.eventType !== "INSERT" || !payload.new) return;
    playDmEventRow(payload.new);
  }

  // Poll fallback for dm_events (v226). Runs every few seconds and
  // picks up any event the live feed missed. Only events created after
  // this client loaded play; older ones are never replayed.
  async function pollDmEvents() {
    // v232: never consume an event while the tab is hidden. A
    // background poll run would advance the watermark and mark rows
    // seen, so the visibility poll would find nothing new when the
    // tab comes back; skip the fetch entirely and let the
    // visibilitychange/focus handler catch up on return.
    if (typeof document !== "undefined" && document.hidden) return;
    if (!configured || !db) return;
    var cid = campaignId();
    if (!cid) return;
    if (!dmEventLastSeen) dmEventLastSeen = new Date().toISOString();
    var res = await db.from("dm_events")
      .select("id,kind,text,effect,target_combatant,target_character,created_at")
      .eq("campaign_id", cid)
      .gte("created_at", dmEventLastSeen)
      .order("created_at", { ascending: true })
      .limit(10);
    if (res.error || !res.data) return;
    res.data.forEach(function (row) {
      if (row.created_at && row.created_at > dmEventLastSeen) dmEventLastSeen = row.created_at;
      playDmEventRow(row);
    });
  }

  // Poll fallback for character_changes (v230). Runs every few seconds
  // and picks up any change the live feed missed, so the automatic
  // animations fire even when Realtime stays silent. Only changes
  // created after this client loaded play; older ones are never
  // replayed. When a fresh change arrives the cards reload too, which
  // is what the Realtime handler does (and what keeps the cards
  // auto-updating while the live feed is down).
  async function pollCharacterChanges() {
    // v232: never consume a change while the tab is hidden. A
    // background poll run would advance the watermark and mark rows
    // seen, so the visibility poll would find nothing new when the
    // tab comes back; skip the fetch entirely and let the
    // visibilitychange/focus handler catch up on return.
    if (typeof document !== "undefined" && document.hidden) return;
    if (!configured || !db) return;
    var cid = campaignId();
    if (!cid) return;
    if (!charChangeLastSeen) charChangeLastSeen = new Date().toISOString();
    var res = await db.from("character_changes")
      .select("id,character_id,kind,amount,detail,meta,created_at,campaign_id,party_id")
      .or("campaign_id.eq." + cid + (tableId() ? ",and(party_id.eq." + tableId() + ",campaign_id.is.null)" : ""))
      .gte("created_at", charChangeLastSeen)
      .order("created_at", { ascending: true })
      .limit(25);
    if (res.error || !res.data) return;
    var fresh = false;
    res.data.forEach(function (row) {
      if (row.created_at && row.created_at > charChangeLastSeen) charChangeLastSeen = row.created_at;
      if (playCharChangeRow(row)) fresh = true;
    });
    if (fresh) { loadCharacters(); loadHomeParty(); refreshDmScreen(); }
  }

  // Battle-state poll (v231). The turn highlight has no live-feed
  // fallback: when the DM advances the turn on one screen, the other
  // screens only learn it through Realtime (onBattleState), which
  // stays silent, so they never see the turn move. Check every few
  // seconds; when the current combatant or the round changes, reload
  // the tracker, which re-renders and runs maybeFlashTurn. Only the
  // turn fields are compared, so an unrelated battle_state touch does
  // not reload anything. The key is recorded silently on the first
  // poll, so opening the app never flashes for the turn that is
  // already current.
  async function pollBattleState() {
    // v232: never consume a turn change while the tab is hidden. A
    // background poll run would update the key and reload the tracker,
    // which updates lastTurnKey unseen, so the visibility poll would
    // find no change when the tab comes back; skip the fetch entirely
    // and let the visibilitychange/focus handler catch up on return.
    if (typeof document !== "undefined" && document.hidden) return;
    if (!configured || !db) return;
    var cid = campaignId();
    if (!cid) return;
    var res = await db.from("battle_state")
      .select("current_combatant_id, round")
      .eq("campaign_id", cid)
      .single();
    if (res.error || !res.data) return;
    var key = (res.data.current_combatant_id || "none") + "|" + (res.data.round || 1);
    if (battleStatePollKey === null) { battleStatePollKey = key; return; }
    if (key === battleStatePollKey) return;
    battleStatePollKey = key;
    loadCombatants();
    refreshDmScreen(); // DM screen: battle section stays fresh
  }

  // My character's row id in this campaign, or null. The targeted
  // animation check uses it: a custom event sent to one character
  // shows only on that character's player's screen.
  function myCharacterId() {
    var me = myPlayerKey();
    if (!me) return null;
    var c = (charByPlayer || {})[me];
    return c ? c.id : null;
  }

  // A readable label for a character in a list, for the DM to pick
  // from. First name plus last initial; when that still matches more
  // than one character in the list, a number is added. The background
  // code uses the character ID; the DM never sees one.
  function disambiguatedLabel(c, chars) {
    var parts = String(c.name || "").trim().split(/\s+/);
    var first = parts[0] || "";
    var lastInitial = parts.length > 1 ? parts[parts.length - 1].charAt(0).toUpperCase() + "." : "";
    var base = lastInitial ? first + " " + lastInitial : first;
    var same = (chars || []).filter(function (x) {
      var xp = String(x.name || "").trim().split(/\s+/);
      var xf = xp[0] || "";
      var xl = xp.length > 1 ? xp[xp.length - 1].charAt(0).toUpperCase() + "." : "";
      var xb = xl ? xf + " " + xl : xf;
      return xb === base;
    });
    if (same.length <= 1) return base;
    return base + " " + (same.indexOf(c) + 1);
  }

  // Battle state just arrived over Realtime. Reload the tracker; the
  // turn flash itself runs at the end of loadCombatants, once the new
  // state is in hand.
  function onBattleState() {
    loadCombatants();
  }

  // Green turn highlight. Fires when the turn changes to my character.
  // lastTurnKey is combatant + round, so a plain reload does not
  // re-flash; the first load sets it silently. Combatants carry no
  // player column, they link to characters by name, so the match runs
  // through charForCombatant (the reverse of combatantForChar).
  var lastTurnKey = null;

  function charForCombatant(combatant) {
    if (!combatant) return null;
    // The ID link is exact: the combatant points at one character row,
    // so two same-named characters never collide. A gamer tag would
    // work too (it is unique), but the user can change it; the row ID
    // never changes.
    if (combatant.character_id) {
      var keys = Object.keys(charByPlayer || {});
      for (var i = 0; i < keys.length; i++) {
        var c = charByPlayer[keys[i]];
        if (c && c.id === combatant.character_id) return c;
      }
      return null;
    }
    // Fallback for older combatants, created before the link existed:
    // match by name, and only for party-side combatants. An enemy or
    // NPC named like a player must never highlight that player, and a
    // null character_id can also mean a deleted character, so the
    // fallback is legacy-only in intent: party side, one match, or
    // nothing. Skip the match rather than guessing when two characters
    // share the name.
    if (!combatant.name || combatant.side !== "party") return null;
    var n = normCombatName(combatant.name);
    if (!n) return null;
    var nkeys = Object.keys(charByPlayer || {});
    var match = null;
    for (var j = 0; j < nkeys.length; j++) {
      var nc = charByPlayer[nkeys[j]];
      if (!nc || !nc.name) continue;
      var cn = String(nc.name).toLowerCase();
      var hit = (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) || (n === "sylvie" && nc.player === "angela");
      if (!hit) continue;
      if (match) return null;
      match = nc;
    }
    return match;
  }

  function maybeFlashTurn() {
    if (!battleStateReady || !battleState.current_combatant_id) return;
    // v232: never consume the flash while the tab is hidden. A
    // background load would update lastTurnKey unseen, so the flash
    // would be gone by the time the tab comes back; leave the key
    // alone and let the visibility poll trigger it on return.
    if (typeof document !== "undefined" && document.hidden) return;
    var key = battleState.current_combatant_id + "|" + battleState.round;
    if (lastTurnKey === null) { lastTurnKey = key; return; }
    if (key === lastTurnKey) return;
    lastTurnKey = key;
    var me = myPlayerKey();
    var cur = null;
    for (var i = 0; i < combatants.length; i++) {
      if (combatants[i].id === battleState.current_combatant_id) { cur = combatants[i]; break; }
    }
    if (!cur) return;
    var ch = charForCombatant(cur);
    if (ch && ch.player === me) {
      showDmAnimation({ text: "Your turn!", effect: "turn" });
    }
  }

  // ---------- DM controls: firing and the saved list (v225) ----------
  //
  // These are top-level on purpose (see the v223 scope lesson): the
  // battle tracker button, the DM panel, and the Realtime handlers all
  // call them, and the panel open/close lives in initApp. Firing goes
  // through the narrow RPCs (chunk 2), never a direct insert: the RPC
  // checks the caller is the current DM, finds the preset or combatant
  // in that campaign, and copies the text and effect from the row.
  var dmAnimations = [];

  async function fireDmAnimation(anim) {
    if (!anim) return false;
    if (!configured || !currentUser) return false;
    if (!isActingDm()) return false;
    var targetSel = $("dm-send-to");
    var target = targetSel ? (targetSel.value || null) : null;
    var res = await db.rpc("fire_dm_animation", {
      p_campaign_id: campaignId(),
      p_animation_id: anim.id,
      p_target_character_id: target
    });
    if (res.error) {
      appAlert("Could not send that. " + (res.error.message || ""));
      return false;
    }
    return true;
  }

  async function reflashTurn() {
    if (!battleStateReady || !battleState.current_combatant_id) {
      appAlert("No turn to re-flash right now.");
      return;
    }
    var cur = null;
    for (var i = 0; i < combatants.length; i++) {
      if (combatants[i].id === battleState.current_combatant_id) { cur = combatants[i]; break; }
    }
    if (!cur) {
      appAlert("No turn to re-flash right now.");
      return;
    }
    if (!configured || !currentUser) return;
    if (!isActingDm()) return;
    var res = await db.rpc("reflash_dm_turn", {
      p_campaign_id: campaignId(),
      p_combatant_id: cur.id
    });
    if (res.error) {
      appAlert("Could not send that. " + (res.error.message || ""));
    }
  }

  async function loadDmAnimations() {
    if (!configured || !currentUser) { dmAnimations = []; renderDmPanel(); return; }
    var res = await db.from("dm_animations").select("*").eq("campaign_id", campaignId()).eq("owner_id", currentUser.id).order("created_at", { ascending: true });
    if (res.error) { dmAnimations = []; renderDmPanel(); return; }
    dmAnimations = res.data || [];
    renderDmPanel();
  }

  function renderDmPanel() {
    var panel = $("dm-panel");
    if (!panel) return;
    // The "Send to" dropdown: everyone, or one character. The options
    // show readable names (first name plus last initial, then a number
    // when those still match); the value is the character ID.
    var sendTo = $("dm-send-to");
    if (sendTo) {
      var chars = Object.keys(charByPlayer || {}).map(function (k) { return charByPlayer[k]; });
      var prev = sendTo.value || "";
      var opts = '<option value="">Everyone at the table</option>';
      chars.forEach(function (c) {
        opts += '<option value="' + c.id + '">' + escapeHtml(disambiguatedLabel(c, chars)) + '</option>';
      });
      sendTo.innerHTML = opts;
      if (prev) sendTo.value = prev;
    }
    var list = panel.querySelector("[data-dm-list]");
    if (!list) return;
    if (!dmAnimations.length) {
      list.innerHTML = '<p class="meta">No saved animations yet. Build one below.</p>';
      return;
    }
    list.innerHTML = dmAnimations.map(function (a) {
      return '<div class="dm-anim-row">' +
        '<button type="button" class="dm-anim-fire" data-dm-fire="' + a.id + '">' + escapeHtml(a.name) + '</button>' +
        '<button type="button" class="small" data-dm-delete="' + a.id + '" aria-label="Delete ' + escapeHtml(a.name) + '">Delete</button>' +
        '</div>';
    }).join("");
    list.querySelectorAll("[data-dm-fire]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var anim = null;
        for (var i = 0; i < dmAnimations.length; i++) {
          if (dmAnimations[i].id === btn.dataset.dmFire) { anim = dmAnimations[i]; break; }
        }
        fireDmAnimation(anim);
      });
    });
    list.querySelectorAll("[data-dm-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!(await appConfirm("Delete this animation?"))) return;
        await db.from("dm_animations").delete().eq("id", btn.dataset.dmDelete);
        loadDmAnimations();
      });
    });
  }

  async function saveDmAnimation() {
    if (!configured || !currentUser) return;
    if (!isActingDm()) return;
    var name = ($("dm-anim-name").value || "").trim();
    var text = ($("dm-anim-text").value || "").trim();
    var effect = $("dm-anim-effect").value || "gold";
    if (!name || !text) {
      appAlert("Give the animation a name and the words it shows.");
      return;
    }
    var res = await db.from("dm_animations").insert({
      campaign_id: campaignId(),
      owner_id: currentUser.id,
      name: name,
      text: text,
      effect: effect
    });
    if (res.error) {
      appAlert("Could not save that animation. " + (res.error.message || ""));
      return;
    }
    $("dm-anim-name").value = "";
    $("dm-anim-text").value = "";
    loadDmAnimations();
  }
  // How many leveled spells are equipped right now (cantrips excluded).
  function preparedCount(c) {
    var parsed = parseSpellLines(textLines(c.spells));
    var n = 0;
    parsed.groups.forEach(function (g) {
      if (g.level !== null && g.level >= 1) n += g.names.length;
    });
    return n;
  }
  // Rebuild grouped spell text from a parse: one "Label: A, B" line
  // per group, then any ungrouped lines, in order.
  function rebuildSpellText(parsed) {
    var lines = parsed.groups.map(function (g) {
      return g.label + ": " + g.names.join(", ");
    });
    return lines.concat(parsed.ungrouped).join("\n");
  }
  // Add a spell name to the group with this label, creating the group
  // in level order (cantrips first) when it does not exist yet.
  function addSpellToText(text, name, groupLabel) {
    var parsed = parseSpellLines(textLines(text));
    var lvl = spellLevelFromLabel(groupLabel);
    var found = false;
    parsed.groups.forEach(function (g) {
      if (g.label.toLowerCase() === String(groupLabel).toLowerCase() && g.names.indexOf(name) === -1) {
        g.names.push(name);
        found = true;
      }
    });
    if (!found) {
      var ng = { level: lvl, label: groupLabel, names: [name], castable: true };
      var idx = parsed.groups.length;
      for (var i = 0; i < parsed.groups.length; i++) {
        var gl = parsed.groups[i].level;
        if (gl !== null && lvl !== null && gl > lvl) { idx = i; break; }
      }
      parsed.groups.splice(idx, 0, ng);
    }
    return rebuildSpellText(parsed);
  }
  // Remove a spell name from wherever it sits (group or ungrouped).
  // Returns null when the name is not in the text; drops a group
  // line that becomes empty.
  function removeSpellFromText(text, name) {
    var parsed = parseSpellLines(textLines(text));
    var found = false;
    parsed.groups.forEach(function (g) {
      var i = g.names.indexOf(name);
      if (i !== -1) { g.names.splice(i, 1); found = true; }
    });
    if (!found) {
      var u = parsed.ungrouped.indexOf(name);
      if (u !== -1) { parsed.ungrouped.splice(u, 1); found = true; }
    }
    if (!found) return null;
    parsed.groups = parsed.groups.filter(function (g) { return g.names.length > 0; });
    return rebuildSpellText(parsed);
  }

  // The combatant fighting for a character, if any (mirrors the
  // matching in findPlayerChar, reversed: combatant name to character).
  function combatantForChar(c) {
    var cn = String(c.name || "").toLowerCase();
    if (!cn) return null;
    for (var i = 0; i < combatants.length; i++) {
      var n = normCombatName(combatants[i].name);
      if (!n) continue;
      if (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) return combatants[i];
      if (n === "sylvie" && c.player === "angela") return combatants[i];
    }
    return null;
  }

  // ---------- Step 3: change log (v220) ----------
  // The recent changes for each character, loaded with the characters.
  // charCard shows the last 5 non-undone entries, with Undo only on
  // the entry at the character's current revision (undo is one-step,
  // not a stack).
  var charChangesById = {};
  async function loadCharChanges() {
    charChangesById = {};
    if (!configured) return;
    var res = await db.from("character_changes").select("*").or("campaign_id.eq." + campaignId() + (tableId() ? ",and(party_id.eq." + tableId() + ",campaign_id.is.null)" : "")).order("created_at", { ascending: false }).limit(100);
    if (res.error || !res.data) return;
    res.data.forEach(function (ch) {
      if (!charChangesById[ch.character_id]) charChangesById[ch.character_id] = [];
      charChangesById[ch.character_id].push(ch);
    });
  }

  // The combatant list, without the battle tab's side effects (no
  // music flip, no re-render). The cards need it to know who is in
  // combat; loadCharacters and loadHomeParty refresh it before they
  // render. It uses the same turn ordering as loadCombatants
  // (initiative desc, created_at asc, id asc): it writes the same
  // shared list nextTurn advances through, so a tied fighter must
  // sit in the same place here as on the battle tab.
  async function refreshCombatantList() {
    if (!configured) return;
    var res = await db.from("combatants").select("id, name, hp, max_hp").eq("campaign_id", campaignId()).order("initiative", { ascending: false }).order("created_at", { ascending: true }).order("id", { ascending: true });
    if (!res.error && res.data) combatants = res.data;
  }

  // Re-read one character row fresh, right before an RPC call, so the
  // values and the revision are never based on a stale render.
  async function readCharRow(player) {
    var res = await db.from("characters").select("id, class, hp, max_hp, temp_hp, xp, gold, level, inventory, revision, slots_used, spells, spellbook, int, wis, cha, name").eq("party_id", tableId()).eq("player", player).single();
    if (res.error || !res.data) return null;
    return res.data;
  }

  // Call apply_character_change. Returns { ok, data } or
  // { ok: false, error, stale } (stale when the message starts with
  // "stale:"). The caller decides whether to retry or show the error.
  async function callApplyChange(characterId, patch, expectedRevision, kind, detail, amount, source) {
    var res;
    try {
      res = await db.rpc("apply_character_change", {
        p_character_id: characterId,
        p_patch: patch,
        p_expected_revision: expectedRevision,
        p_kind: kind,
        p_detail: detail,
        p_amount: (amount === undefined || amount === null) ? null : amount,
        p_source: source || "app"
      });
    } catch (e) { return { ok: false, error: e }; }
    if (res.error) {
      var msg = (res.error.message || String(res.error));
      return { ok: false, error: msg, stale: msg.indexOf("stale:") === 0 };
    }
    return { ok: true, data: res.data };
  }

  // The HP patch for a +/- tap, with temp HP absorbing damage first.
  function hpPatchFor(row, delta) {
    var hp = (row.hp === null || row.hp === undefined) ? 0 : row.hp;
    var tempHp = row.temp_hp || 0;
    var fromHp = hp;
    var patch = {};
    if (delta < 0) {
      var dmg = -delta;
      var absorbed = Math.min(tempHp, dmg);
      tempHp -= absorbed;
      dmg -= absorbed;
      hp -= dmg;
      if (hp < 0) hp = 0;
      patch.hp = hp;
      patch.temp_hp = tempHp;
    } else {
      hp += delta;
      if (row.max_hp !== null && row.max_hp !== undefined && hp > row.max_hp) hp = row.max_hp;
      patch.hp = hp;
    }
    return { patch: patch, detail: "HP " + fromHp + " → " + patch.hp };
  }

  // Cast a spell at a chosen slot level. The character is re-read
  // right before the call, so the total and the revision are fresh.
  async function castSpellAtLevel(player, spell, level) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var totals = slotTotals({ class: row.class, level: row.level });
    var total = totals ? (totals[level] || 0) : 0;
    if (!total) { appAlert("No slots of that level."); return; }
    var res;
    try {
      res = await db.rpc("spend_spell_slot", { p_character_id: row.id, p_level: level, p_total: total, p_spell: spell });
    } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not cast. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // Cast a cantrip: no slot, just a log entry.
  async function castCantrip(player, spell) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var res;
    try {
      res = await db.rpc("log_cantrip_cast", { p_character_id: row.id, p_spell: spell });
    } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not cast. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // Cast a ritual-tagged spell as a ritual: no slot spent, just a
  // log entry (mirrors castCantrip, kind 'ritual').
  async function castRitual(player, spell) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var res;
    try {
      res = await db.rpc("log_ritual_cast", { p_character_id: row.id, p_spell: spell });
    } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not cast. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // Equip or unequip a spell from the spellbook. The character is
  // re-read right before the call, so the spells text and the
  // revision are fresh; on a stale revision it reloads and retries
  // once, like useItem. Equipping is blocked at the prepared max.
  async function equipSpell(player, spell, groupLabel, equip) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var newSpells;
    if (equip) {
      var parsed = parseSpellLines(textLines(row.spells));
      var already = false;
      parsed.groups.forEach(function (g) { if (g.names.indexOf(spell) !== -1) already = true; });
      if (already) { appAlert(spell + " is already equipped."); return; }
      var max = preparedMax({ class: row.class, level: row.level, cha: row.cha, wis: row.wis, int: row.int });
      var lvl = spellLevelFromLabel(groupLabel);
      if (max !== null && lvl !== null && lvl >= 1 && preparedCount(row) >= max) {
        appAlert("Prepared " + preparedCount(row) + "/" + max + ". Unequip a spell first.");
        return;
      }
      newSpells = addSpellToText(row.spells || "", spell, groupLabel);
    } else {
      newSpells = removeSpellFromText(row.spells || "", spell);
      if (newSpells === null) { appAlert(spell + " is not equipped."); loadCharacters(); loadHomeParty(); return; }
    }
    var res;
    try {
      res = await db.rpc("equip_spell", { p_character_id: row.id, p_spell: spell, p_equip: equip, p_new_spells: newSpells, p_expected_revision: row.revision });
    } catch (e) { appAlert("Could not change the spell. Check the connection and try again."); return; }
    if (res.error && /stale/i.test(res.error.message || "")) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var newSpells2 = equip ? addSpellToText(row2.spells || "", spell, groupLabel) : removeSpellFromText(row2.spells || "", spell);
      if (newSpells2 === null) { appAlert(spell + " is not equipped."); loadCharacters(); loadHomeParty(); return; }
      try {
        res = await db.rpc("equip_spell", { p_character_id: row2.id, p_spell: spell, p_equip: equip, p_new_spells: newSpells2, p_expected_revision: row2.revision });
      } catch (e2) { appAlert("Could not change the spell. Check the connection and try again."); return; }
    }
    if (res.error) {
      appAlert(res.error.message || "Could not change the spell. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
    // v223: the popup re-renders too, so the Equip/Unequip button
    // flips and the Prepared count updates in place. It dispatches
    // an event (the panel lives in initApp, out of scope here).
    document.dispatchEvent(new CustomEvent("spellbook-changed", { detail: { player: player } }));
  }

  // Remove one instance of an inventory line: "2x Potion" becomes
  // "1x Potion"; "1x Potion" or a plain line is removed. Returns
  // null when the line is not found.
  function removeOneInventoryLine(inventory, line) {
    var lines = (inventory || "").split("\n");
    var idx = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim() === line.trim()) { idx = i; break; }
    }
    if (idx === -1) return null;
    var m = lines[idx].trim().match(/^(\d+)x\s+(.+)$/);
    if (m && parseInt(m[1], 10) > 1) {
      lines[idx] = (parseInt(m[1], 10) - 1) + "x " + m[2];
    } else {
      lines.splice(idx, 1);
    }
    return lines.join("\n");
  }
  function itemNameOf(line) {
    var m = String(line || "").trim().match(/^(\d+)x\s+(.+)$/);
    return m ? m[2] : String(line || "").trim();
  }

  // Use one inventory line and log it. The character is re-read right
  // before the call, so the inventory text and the revision are fresh.
  async function useItem(player, line) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var newInv = removeOneInventoryLine(row.inventory || "", line);
    if (newInv === null) { appAlert("That item is no longer in the inventory."); loadCharacters(); loadHomeParty(); return; }
    var result = await callApplyChange(row.id, { inventory: newInv }, row.revision, "item", "Used " + itemNameOf(line), null, "item");
    if (!result.ok && result.stale) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var newInv2 = removeOneInventoryLine(row2.inventory || "", line);
      if (newInv2 === null) { appAlert("That item is no longer in the inventory."); loadCharacters(); loadHomeParty(); return; }
      result = await callApplyChange(row2.id, { inventory: newInv2 }, row2.revision, "item", "Used " + itemNameOf(line), null, "item");
    }
    if (!result.ok) {
      appAlert(result.error || "Could not use the item. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // Undo one log entry. The RPC rejects a stale entry, so the error
  // is shown plainly instead of silently doing nothing.
  async function undoChange(changeId) {
    if (!configured) return setupNeeded();
    var res;
    try {
      res = await db.rpc("undo_character_change", { p_change_id: changeId });
    } catch (e) { appAlert("Could not undo. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not undo. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // ---------- Step 3: battle write-back (v220) ----------
  // When a battle starts, snapshot each player character's HP and temp
  // HP. At battle end the write-back compares the character's current
  // HP to that snapshot: an unrelated edit (HP unchanged) is safe to
  // retry with a fresh revision; an HP conflict asks the DM. There is
  // no automatic retry with a fresh revision and a stale HP value.
  // The snapshot is in memory only; a page reload mid-battle re-takes
  // it from the current HP, and the write-back is logged, so a bad
  // overwrite can still be undone from the card.
  var battleBaseline = {};
  async function snapshotBattleBaseline() {
    battleBaseline = {};
    if (!configured) return;
    var res = await db.from("characters").select("player, hp, temp_hp").eq("party_id", tableId());
    if (res.error || !res.data) return;
    res.data.forEach(function (c) {
      if (isNpcPlayer(c.player)) return;
      battleBaseline[c.player] = { hp: c.hp, temp_hp: c.temp_hp || 0 };
    });
  }

  // Match a combatant name to a player character row (same matching
  // as findPlayerChar, but against a given rows array instead of
  // charByPlayer, so the write-back works even when the Characters
  // tab has never been opened).
  function matchCharForCombatant(cbName, rows) {
    var n = normCombatName(cbName);
    if (!n) return null;
    for (var i = 0; i < rows.length; i++) {
      var cn = String(rows[i].name || "").toLowerCase();
      if (!cn) continue;
      if (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) return rows[i];
      if (n === "sylvie" && rows[i].player === "angela") return rows[i];
    }
    return null;
  }

  // Write one combatant's HP back to its character. Returns
  // "written", "kept" (the DM chose to keep the character HP), or
  // "abort" (a failure that must keep the combatants in place).
  async function writeBackOne(combatant, char) {
    var row = await readCharRow(char.player);
    if (!row) return "abort";
    var base = battleBaseline[char.player];
    var hpChanged = !base || row.hp !== base.hp || (row.temp_hp || 0) !== (base.temp_hp || 0);
    var cur = row;
    if (!hpChanged) {
      var detail = "Battle: HP " + (cur.hp === null || cur.hp === undefined ? "-" : cur.hp) + " → " + combatant.hp;
      var r = await callApplyChange(cur.id, { hp: combatant.hp }, cur.revision, "hp", detail, combatant.hp - (cur.hp || 0), "battle");
      if (r.ok) return "written";
      if (!r.stale) return "abort";
      // Stale in the window between the read and the call: re-read
      // once and re-check against the baseline before retrying.
      var row2 = await readCharRow(char.player);
      if (!row2) return "abort";
      cur = row2;
      if (row2.hp === base.hp && (row2.temp_hp || 0) === (base.temp_hp || 0)) {
        var detail2 = "Battle: HP " + row2.hp + " → " + combatant.hp;
        var r2 = await callApplyChange(row2.id, { hp: combatant.hp }, row2.revision, "hp", detail2, combatant.hp - (row2.hp || 0), "battle");
        if (r2.ok) return "written";
        if (!r2.stale) return "abort";
      }
      // Falls through to the conflict dialog.
    }
    // HP conflict (or no baseline): ask the DM. OK uses the tracker
    // HP, Cancel keeps the character HP.
    var curHp = (cur.hp === null || cur.hp === undefined ? "-" : cur.hp);
    var useTracker = await appConfirm(char.name + "'s HP changed during the battle. Tracker: " + combatant.hp + ". Character now: " + curHp + ". Use the tracker HP? OK uses " + combatant.hp + ", Cancel keeps " + curHp + ".");
    if (!useTracker) return "kept";
    var row3 = await readCharRow(char.player);
    if (!row3) return "abort";
    var detail3 = "Battle: HP " + row3.hp + " → " + combatant.hp;
    var r3 = await callApplyChange(row3.id, { hp: combatant.hp }, row3.revision, "hp", detail3, combatant.hp - (row3.hp || 0), "battle");
    return r3.ok ? "written" : "abort";
  }

  // Write back every player combatant's HP, tracking which ones
  // resolved so a retry never re-applies one. Returns true when all
  // resolved (written or kept); false aborts the clear and keeps the
  // combatants in place.
  async function writeBackBattle() {
    var rowsRes = await db.from("characters").select("player, name, join_mode, dismissed").eq("party_id", tableId());
    var rows = (!rowsRes.error && rowsRes.data) ? rowsRes.data.filter(function (r) { return r.join_mode !== "pending" && !r.dismissed; }) : [];
    var seen = {};
    var list = [];
    combatants.forEach(function (cb) {
      var ch = matchCharForCombatant(cb.name, rows);
      if (!ch || isNpcPlayer(ch.player) || seen[ch.player]) return;
      seen[ch.player] = true;
      list.push({ combatant: cb, char: ch });
    });
    for (var i = 0; i < list.length; i++) {
      var result = await writeBackOne(list[i].combatant, list[i].char);
      if (result === "abort") {
        appAlert("Could not write back " + list[i].char.name + "'s HP. The battle is still there, nothing was cleared.");
        return false;
      }
    }
    return true;
  }

  // Write back one combatant's HP (used when the last fighter is
  // removed by hand). Returns false when the removal must be aborted.
  async function writeBackSingle(cb) {
    var rowsRes = await db.from("characters").select("player, name, join_mode, dismissed").eq("party_id", tableId());
    var rows = (!rowsRes.error && rowsRes.data) ? rowsRes.data.filter(function (r) { return r.join_mode !== "pending" && !r.dismissed; }) : [];
    var ch = matchCharForCombatant(cb.name, rows);
    if (!ch || isNpcPlayer(ch.player)) return true;
    var result = await writeBackOne(cb, ch);
    if (result === "abort") {
      appAlert("Could not write back " + ch.name + "'s HP. The fighter stays in the battle.");
      return false;
    }
    return true;
  }

  function textLines(text) {
    return (text || "").split("\n").map(function (s) { return s.trim(); }).filter(Boolean);
  }

  function listHtml(lines) {
    return '<ul class="inventory">' + lines.map(function (l) { return "<li>" + escapeHtml(l) + "</li>"; }).join("") + "</ul>";
  }

  var HIT_DICE = {
    barbarian: 12, bard: 8, cleric: 8, druid: 8, fighter: 10, monk: 8,
    paladin: 10, ranger: 10, rogue: 8, sorcerer: 6, warlock: 8, wizard: 6
  };

  function hitDieFor(c) {
    return HIT_DICE[classKey(c.class)] || 8;
  }

  function hitDiceTotal(c) {
    return c.level || 1;
  }

  function hitDiceLeft(c) {
    var left = hitDiceTotal(c) - (c.hit_dice_used || 0);
    if (left < 0) left = 0;
    return left;
  }

  function deathSaveDots(c, kind, player) {
    var count = kind === "success" ? (c.death_save_successes || 0) : (c.death_save_failures || 0);
    var dots = "";
    for (var i = 1; i <= 3; i++) {
      // Death saves are DM-only to change (see the Security section of
      // PHASE-1-DESIGN.md): players see static dots, the DM gets buttons.
      if (isActingDm()) {
        dots += '<button type="button" class="ds-dot' + (i <= count ? ' filled' : '') + '" data-mode="interact" data-death-save="' + kind + '" data-death-n="' + i + '" data-player="' + player + '" title="' + kind + ' ' + i + '">' + (i <= count ? "●" : "○") + '</button>';
      } else {
        dots += '<span class="ds-dot' + (i <= count ? ' filled' : '') + '">' + (i <= count ? "●" : "○") + '</span>';
      }
    }
    return dots;
  }

  var HUB_URL = "https://kcrazeynate.github.io/the-quest-table/";

  function isNpcPlayer(player) {
    return String(player || "").indexOf("npc_") === 0;
  }

  var NPC_ROSTER = [
    { key: "barbarian", name: "Ghorza", race: "Half-orc", class: "Barbarian", background: "Outlander", ac: 13, str: 15, dex: 13, con: 14, int: 8, wis: 12, cha: 10, skills: "Athletics, Intimidation, Survival", attacks: "Greataxe, +4, 1d12+2 slashing\nHandaxe, +4, 1d6+2 slashing", spells: "", features: "Rage", inventory: "Greataxe\n2x Handaxe\nJavelin\nExplorer's Pack", image: HUB_URL + "assets/npc-ghorza.jpg", blurb: "Laughs first, hits second." },
    { key: "bard", name: "Pip", race: "Half-elf", class: "Bard", background: "Entertainer", ac: 13, str: 8, dex: 14, con: 13, int: 12, wis: 10, cha: 15, skills: "Performance, Persuasion, Insight", attacks: "Rapier, +4, 1d8+2 piercing\nDagger, +4, 1d4+2 piercing", spells: "Cantrips: Vicious Mockery, Minor Illusion\n1st level: Healing Word, Cure Wounds", features: "Bardic Inspiration (d6)\nJack of All Trades\nSpellcasting", inventory: "Rapier\nLute\nLeather armor\nEntertainer's Pack", image: HUB_URL + "assets/npc-pip.jpg", blurb: "Sings the party's deeds before they've done them." },
    { key: "cleric", name: "Liora", race: "Half-elf", class: "Cleric", background: "Acolyte", ac: 16, str: 10, dex: 13, con: 14, int: 8, wis: 15, cha: 12, skills: "Medicine, Insight, Religion", attacks: "Mace, +2, 1d6 bludgeoning\nLight crossbow, +3, 1d8+1 piercing\nDagger, +2, 1d4 piercing", spells: "Cantrips: Sacred Flame, Guidance, Light\n1st level: Bless, Cure Wounds", features: "Disciple of Life\nSpellcasting", inventory: "Mace\nLight crossbow\n20x Bolt\nDagger\nHoly symbol\nExplorer's Pack", image: HUB_URL + "assets/npc-liora.jpg", blurb: "Warm, steady, the one who looks away when the party gets rough." },
    { key: "druid", name: "Ash", race: "Wood elf", class: "Druid", background: "Hermit", ac: 14, str: 10, dex: 14, con: 13, int: 12, wis: 15, cha: 8, skills: "Nature, Survival, Animal Handling", attacks: "Quarterstaff, +2, 1d6 bludgeoning\nDagger, +4, 1d4+2 piercing", spells: "Cantrips: Druidcraft, Produce Flame\n1st level: Cure Wounds, Entangle", features: "Wild Shape\nSpellcasting", inventory: "Quarterstaff\nLeather armor\nHerbalism kit\nExplorer's Pack", image: HUB_URL + "assets/npc-ash.jpg", blurb: "Talks to the road more than to people." },
    { key: "fighter", name: "Bram", race: "Human", class: "Fighter", background: "Soldier", ac: 19, str: 16, dex: 14, con: 18, int: 10, wis: 12, cha: 8, skills: "Athletics, Intimidation", attacks: "Longsword, +5, 1d8+3 slashing", spells: "", features: "Second Wind\nAction Surge", inventory: "Longsword\nShield\nSplint armor\nExplorer's Pack", image: HUB_URL + "assets/npc-bram.jpg", blurb: "Big, loyal, carries the shield and the debt." },
    { key: "monk", name: "Kira", race: "Human", class: "Monk", background: "Acolyte", ac: 14, str: 12, dex: 15, con: 13, int: 10, wis: 14, cha: 8, skills: "Acrobatics, Stealth, Insight", attacks: "Unarmed strike, +4, 1d4+2 bludgeoning\nQuarterstaff, +4, 1d6+2 bludgeoning", spells: "", features: "Unarmored Defense\nMartial Arts", inventory: "Quarterstaff\n10x Dart\nExplorer's Pack", image: HUB_URL + "assets/npc-kira.jpg", blurb: "Calm hands, fast feet." },
    { key: "paladin", name: "Ser Aldric", race: "Human", class: "Paladin", background: "Soldier", ac: 18, str: 15, dex: 10, con: 13, int: 8, wis: 12, cha: 14, skills: "Athletics, Religion, Persuasion", attacks: "Longsword, +4, 1d8+2 slashing", spells: "1st level: Cure Wounds, Bless", features: "Divine Sense\nLay on Hands", inventory: "Longsword\nShield\nChain mail\nHoly symbol\nExplorer's Pack", image: HUB_URL + "assets/npc-aldric.jpg", blurb: "An oath he keeps, even when it costs him." },
    { key: "ranger", name: "Sable", race: "Wood elf", class: "Ranger", background: "Outlander", ac: 14, str: 12, dex: 15, con: 13, int: 10, wis: 14, cha: 8, skills: "Perception, Survival, Stealth", attacks: "Longbow, +4, 1d8+2 piercing\nShortsword, +4, 1d6+2 piercing", spells: "", features: "Favored Enemy\nNatural Explorer", inventory: "Longbow\n20x Arrow\nShortsword\nStudded leather armor\nExplorer's Pack", image: HUB_URL + "assets/npc-sable.jpg", blurb: "Reads the ground like a letter." },
    { key: "rogue", name: "Nix", race: "Halfling", class: "Rogue", background: "Criminal", ac: 13, str: 8, dex: 15, con: 13, int: 14, wis: 12, cha: 10, skills: "Stealth, Sleight of Hand, Perception, Investigation", attacks: "Shortsword, +4, 1d6+2 piercing\nDagger, +4, 1d4+2 piercing\nShortbow, +4, 1d6+2 piercing", spells: "", features: "Sneak Attack\nThieves' Cant\nCunning Action", inventory: "Shortsword\nDagger\nShortbow\n20x Arrow\nThieves' tools\nLeather armor\nBurglar's Pack", image: HUB_URL + "assets/npc-nix.jpg", blurb: "Small, quick, already gone." },
    { key: "sorcerer", name: "Ember", race: "Tiefling", class: "Sorcerer", background: "Sage", ac: 11, str: 8, dex: 13, con: 14, int: 12, wis: 10, cha: 15, skills: "Arcana, Persuasion, Deception", attacks: "Dagger, +3, 1d4+1 piercing", spells: "Cantrips: Fire Bolt, Mage Hand, Prestidigitation\n1st level: Magic Missile, Burning Hands", features: "Spellcasting\nSorcerous Origin", inventory: "Dagger\nComponent pouch\nExplorer's Pack", image: HUB_URL + "assets/npc-ember.jpg", blurb: "The magic came first, the control came later." },
    { key: "warlock", name: "Morvain", race: "Half-elf", class: "Warlock", background: "Charlatan", ac: 13, str: 8, dex: 13, con: 14, int: 12, wis: 10, cha: 15, skills: "Arcana, Deception, Intimidation", attacks: "Dagger, +3, 1d4+1 piercing", spells: "Cantrips: Eldritch Blast, Minor Illusion\n1st level: Hex, Arms of Hadar", features: "Spellcasting\nOtherworldly Patron", inventory: "Dagger\nLeather armor\nComponent pouch\nExplorer's Pack", image: HUB_URL + "assets/npc-morvain.jpg", blurb: "Made a deal, won't say with who." },
    { key: "wizard", name: "Finn", race: "Gnome", class: "Wizard", background: "Sage", ac: 12, str: 8, dex: 14, con: 13, int: 15, wis: 12, cha: 10, skills: "Arcana, Investigation", attacks: "Dagger, +4, 1d4+2 piercing", spells: "Cantrips: Fire Bolt, Mage Hand, Prestidigitation\n1st level: Sleep, Magic Missile, Detect Magic", features: "Darkvision\nGnome Cunning\nSpellcasting\nArcane Recovery", inventory: "Spellbook\nComponent pouch\nDagger\nExplorer's Pack", image: HUB_URL + "assets/npc-finn.jpg", blurb: "Quiet, clever, stays back by the trees until he's needed." }
  ];

  function npcRosterByKey(key) {
    for (var i = 0; i < NPC_ROSTER.length; i++) {
      if (NPC_ROSTER[i].key === key) return NPC_ROSTER[i];
    }
    return null;
  }

  function npcTargetLevel(rows) {
    var levels = rows.filter(function (r) { return !isNpcPlayer(r.player) && !r.dismissed && r.join_mode !== "pending"; }).map(function (r) { return r.level || 1; });
    if (!levels.length) return 1;
    var sum = levels.reduce(function (a, b) { return a + b; }, 0);
    return Math.ceil(sum / levels.length);
  }

  function npcMaxHp(entry, level) {
    var die = HIT_DICE[entry.key] || 8;
    var conMod = abilityMod(entry.con);
    var perLevel = Math.ceil((die + 1) / 2) + conMod;
    return (die + conMod) + (level - 1) * perLevel;
  }

  async function syncNpcLevels(rows) {
    var target = npcTargetLevel(rows);
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      if (!isNpcPlayer(r.player) || r.dismissed) continue;
      var entry = npcRosterByKey(classKey(r.class));
      if (!entry) continue;
      var newMax = npcMaxHp(entry, target);
      if (r.level === target && r.max_hp === newMax) continue;
      var newHp = (r.hp || 0) + (newMax - (r.max_hp || 0));
      if (newHp < 0) newHp = 0;
      if (newHp > newMax) newHp = newMax;
      await db.from("characters").update({ level: target, max_hp: newMax, hp: newHp, updated_at: new Date().toISOString() }).eq("party_id", tableId()).eq("player", r.player);
      r.level = target;
      r.max_hp = newMax;
      r.hp = newHp;
    }
  }

  function partyCounts(rows) {
    var real = 0, npcs = 0;
    rows.forEach(function (r) {
      if (r.dismissed) return;
      if (r.join_mode === "pending") return;
      if (isNpcPlayer(r.player)) npcs++;
      else real++;
    });
    return { real: real, npcs: npcs };
  }

  async function recruitmentLocked() {
    // Locked once the table has a companion or any of its stories
    // has real play behind it. No checkbox (v313): an entry counts
    // as play when it proves play on its own — auto-logged from
    // board or chat narration (source_message_id set), or carrying
    // character changes or a party location. A hand-written entry
    // with none of those is a note (rules, prep) and does not start
    // the campaign on its own. The old is_mechanics flag survives
    // only on old rows (shown as "Mechanics note" in the list);
    // nothing new writes or reads it. Known edge, fail-open: a
    // table played entirely through hand-written plain entries, with
    // no board/chat play and no changes or locations, stays
    // recruitable until real play lands — the next narration,
    // decision, change or move locks it.
    var comp = await db.from("characters").select("id").eq("party_id", tableId()).like("player", "npc_%").limit(1);
    if (!comp.error && comp.data && comp.data.length) return true;
    var camps = await db.from("campaigns").select("id").eq("party_id", tableId());
    var ids = (!camps.error && camps.data && camps.data.length) ? camps.data.map(function (c) { return c.id; }) : [campaignId()];
    var auto = await db.from("log_entries").select("id").in("campaign_id", ids).not("source_message_id", "is", null).limit(1);
    if (auto.error) return true;
    if (auto.data && auto.data.length) return true;
    var fx = await db.from("log_effects").select("id").in("campaign_id", ids).limit(1);
    if (!fx.error && fx.data && fx.data.length) return true;
    var loc = await db.from("party_locations").select("id").in("campaign_id", ids).limit(1);
    if (!loc.error && loc.data && loc.data.length) return true;
    return false;
  }

  function joinModeLabel(mode) {
    return mode === "story" ? "Met in the story" : "Started with the party";
  }

  // Open-sheet state (fix-batch #36). The Characters tab keeps one
  // open flag per player, so a re-render (a Realtime characters
  // change, an HP change) does not snap an open sheet shut or pop a
  // closed one back open. The home page keeps its own flag for the
  // current character's sheet, which starts open: the home page
  // lands on the stat sheet.
  var openCharSheets = {};
  var homeSheetOpen = true;

  function charCard(p, c, open) {
    var isNpc = isNpcPlayer(p.player);
    var pb = profBonus(c.level);
    // Step 3: while a matching combatant exists, the tracker is the
    // source of truth for HP, so the card shows the combat HP with an
    // "In combat" marker, and the card HP buttons hide.
    var combatant = combatantForChar(c);
    var inCombat = !!combatant;
    var displayHp = inCombat ? combatant.hp : c.hp;
    var displayMaxHp = inCombat ? combatant.max_hp : c.max_hp;
    var hpText = (displayHp === null || displayHp === undefined ? "-" : displayHp) +
      " / " + (displayMaxHp === null || displayMaxHp === undefined ? "-" : displayMaxHp);
    var tempHp = c.temp_hp || 0;
    var items = textLines(c.inventory);
    var canUseItem = (isActingDm() || p.player === myPlayerKey()) && !isNpc;
    var invHtml = items.length
      ? '<ul class="inventory inventory-use">' + items.map(function (l) {
          return "<li>" +
            (canUseItem ? '<button type="button" class="small" data-mode="interact" data-use-item="' + escapeHtml(l) + '" data-player="' + p.player + '">Use</button>' : '') +
            '<span>' + escapeHtml(l) + '</span></li>';
        }).join("") + "</ul>"
      : '<p class="empty">No items yet.</p>';
    var saveProfs = SAVE_PROFS[classKey(c.class)] || [];
    var saveNames = { str: "Strength", dex: "Dexterity", con: "Constitution", int: "Intelligence", wis: "Wisdom", cha: "Charisma" };
    var savesHtml = ["str", "dex", "con", "int", "wis", "cha"].map(function (ab) {
      var prof = saveProfs.indexOf(ab) !== -1;
      var bonus = abilityMod(c[ab]) + (prof ? pb : 0);
      return '<div class="sheet-line' + (prof ? ' prof' : '') + '"><span class="dot">' + (prof ? "●" : "○") + '</span><span>' + saveNames[ab] + '</span><span class="num">' + fmtMod(bonus) + '</span></div>';
    }).join("");
    var skillsHtml = SKILLS.map(function (sk) {
      var r = skillBonus(c, sk[0], sk[1]);
      return '<div class="sheet-line' + (r.proficient ? ' prof' : '') + '"><span class="dot">' + (r.proficient ? "●" : "○") + '</span><span>' + sk[0] + ' (' + sk[1].toUpperCase() + ')</span><span class="num">' + fmtMod(r.bonus) + '</span></div>';
    }).join("");
    var perc = skillBonus(c, "Perception", "wis");
    var scoresHtml = ["str", "dex", "con", "int", "wis", "cha"].map(function (ab) {
      return '<div class="sheet-score"><span class="mod">' + fmtMod(abilityMod(c[ab])) + '</span>' +
        '<span class="score-name">' + ab.toUpperCase() + '</span>' +
        '<span class="score-val">' + (c[ab] === null || c[ab] === undefined ? "-" : c[ab]) + '</span></div>';
    }).join("");
    var atkLines = textLines(c.attacks);
    var attacksHtml = "";
    if (atkLines.length) {
      var rows = atkLines.map(function (line) {
        var parts = line.split(",").map(function (s) { return s.trim(); });
        return "<tr><td>" + escapeHtml(parts[0] || line) + "</td><td>" + escapeHtml(parts[1] || "-") + "</td><td>" + escapeHtml(parts.slice(2).join(", ") || "-") + "</td></tr>";
      }).join("");
      attacksHtml = '<p><strong>Attacks</strong></p><table class="sheet-attacks"><tr><th>Name</th><th>Attack</th><th>Damage</th></tr>' + rows + '</table>';
    }
    var spellLines = textLines(c.spells);
    var sp = spellStats(c);
    // Step 3: spell slots, shown used/total per level, with a Cast
    // tap per spell. The picker lists the levels the character has
    // slots for (full ones disabled) plus Cantrip, no slot. Track,
    // not trade: the tap spends exactly the level picked.
    var totals = slotTotals(c);
    var used = slotsUsedMap(c);
    var canCast = (isActingDm() || p.player === myPlayerKey()) && !isNpc;
    var slotsHtml = "";
    if (totals) {
      var slotParts = Object.keys(totals).map(function (lvl) {
        return slotPipsHtml(lvl, totals[lvl], used[lvl] || 0);
      });
      slotsHtml = '<p class="meta slot-pips">Spell slots: ' + slotParts.join(" · ") + '</p>';
    }
    var spellsHtml = "";
    // A caster is anyone with slots, equipped spells, or a book:
    // the Spells section (with its Prepared counter and Spellbook
    // button) shows even when nothing is equipped yet, so the player
    // can open the book and equip from there.
    var isCaster = !!totals || spellLines.length > 0 || textLines(c.spellbook).length > 0;
    if (spellLines.length || isCaster) {
      var parsed = parseSpellLines(spellLines);
      var spellGroupHtml = "";
      // One row per spell, buttons first so the Cast column is
      // clean: [Cast] [?] Name, with the slot picker and the
      // description opening under the row. The "?" has no
      // data-mode, so it shows in View mode too: it only reveals
      // text, it changes nothing.
      parsed.groups.forEach(function (g) {
        spellGroupHtml += '<p class="spell-group">' + escapeHtml(g.label) + '</p>';
        g.names.forEach(function (name) {
          var desc = SPELL_DESCRIPTIONS[name] || "No description yet.";
          var isCantrip = g.level === 0;
          var canCastThis = canCast && g.castable && (isCantrip || totals);
          var castBtn = canCastThis
            ? '<button type="button" class="small" data-mode="interact" data-cast-toggle data-player="' + p.player + '">Cast</button>'
            : '';
          var picker = "";
          if (canCastThis) {
            if (isCantrip) {
              picker = '<div class="slot-picker hidden" data-slot-picker>' +
                '<button type="button" class="small" data-mode="interact" data-cast-cantrip data-cast-spell="' + escapeHtml(name) + '" data-player="' + p.player + '">Cantrip</button></div>';
            } else if (totals) {
              var levelBtns = Object.keys(totals).map(function (lvl) {
                var t = totals[lvl];
                var u = used[lvl] || 0;
                var full = u >= t;
                return '<button type="button" class="small"' + (full ? ' disabled' : '') + ' data-mode="interact" data-cast-level="' + lvl + '" data-cast-spell="' + escapeHtml(name) + '" data-player="' + p.player + '">' + ordinal(lvl) + ' ' + u + '/' + t + '</button>';
              }).join("");
              // Ritual-tagged spells get a Ritual button too: it casts
              // without spending a slot, so it stays enabled even when
              // every slot of that level is full.
              var ritualBtn = RITUAL_SPELLS[name]
                ? ' <button type="button" class="small" data-mode="interact" data-cast-ritual data-cast-spell="' + escapeHtml(name) + '" data-player="' + p.player + '">Ritual</button>'
                : '';
              picker = '<div class="slot-picker hidden" data-slot-picker>' + levelBtns + ritualBtn + '</div>';
            }
          }
          spellGroupHtml += '<div class="spell-row">' + castBtn +
            ' <button type="button" class="small spell-help" data-spell-desc>?</button>' +
            ' <span>' + escapeHtml(name) + '</span>' + picker +
            '<div class="spell-desc hidden" data-spell-desc-text>' + escapeHtml(desc) + '</div></div>';
        });
      });
      // Lines with no recognised level fall back to the v220
      // per-line row (button first), picker as before.
      parsed.ungrouped.forEach(function (line) {
        var castBtn = canCast
          ? '<button type="button" class="small" data-mode="interact" data-cast-toggle data-player="' + p.player + '">Cast</button>'
          : '';
        var picker = "";
        if (canCast && totals) {
          var levelBtns = Object.keys(totals).map(function (lvl) {
            var t = totals[lvl];
            var u = used[lvl] || 0;
            var full = u >= t;
            return '<button type="button" class="small"' + (full ? ' disabled' : '') + ' data-mode="interact" data-cast-level="' + lvl + '" data-cast-spell="' + escapeHtml(line) + '" data-player="' + p.player + '">' + ordinal(lvl) + ' ' + u + '/' + t + '</button>';
          }).join("");
          picker = '<div class="slot-picker hidden" data-slot-picker>' + levelBtns +
            ' <button type="button" class="small" data-mode="interact" data-cast-cantrip data-cast-spell="' + escapeHtml(line) + '" data-player="' + p.player + '">Cantrip</button></div>';
        }
        spellGroupHtml += '<div class="spell-row">' + castBtn + ' <span>' + escapeHtml(line) + '</span>' + picker + '</div>';
      });
      // Counter (v222, label v223): equipped leveled spells out of
      // the max the character may have ready. Cantrips do not count.
      // The label says what the number is (known vs prepared), so it
      // reads apart from the slot line, which is casts left today.
      var maxPrep = preparedMax(c);
      var prepN = preparedCount(c);
      var prepHtml = maxPrep !== null
        ? '<p class="meta">' + (preparedLabel(c) || "Prepared") + ' ' + prepN + '/' + maxPrep + '</p>'
        : '';
      // Spellbook button (v223): the book opens in a floating panel
      // over the card, not inline, so the card stays uncluttered.
      var bookBtn = isCaster
        ? '<p><button type="button" class="small" data-mode="interact" data-spellbook-open data-player="' + p.player + '">Spellbook</button></p>'
        : '';
      spellsHtml = '<p><strong>Spells</strong></p>' +
        (sp ? '<p class="meta">Spell save DC ' + sp.dc + ' · Spell attack ' + fmtMod(sp.attack) + '</p>' : '') +
        slotsHtml + prepHtml + bookBtn + spellGroupHtml;
    }
    // The Spellbook itself lives in a floating panel (v223), opened
    // by the Spellbook button above; it is not rendered inline on
    // the card. See renderSpellbookPanel.

    var featLines = textLines(c.features);
    var featuresHtml = featLines.length ? '<p><strong>Features &amp; Traits</strong></p>' + listHtml(featLines) : "";
    var persHtml = "";
    [["Personality traits", c.personality_traits], ["Ideals", c.ideals], ["Bonds", c.bonds], ["Flaws", c.flaws]].forEach(function (pair) {
      if (pair[1]) persHtml += '<p><strong>' + pair[0] + '</strong></p><p>' + escapeHtml(pair[1]) + '</p>';
    });
    // Step 3: the recent change log, last 5 non-undone entries. Undo
    // shows only on the entry at the character's current revision
    // (one-step, not a stack), and only to whoever may undo that kind:
    // stat kinds are DM-only, item/slot/cantrip are owner-or-DM.
    var changes = (charChangesById[c.id] || []).filter(function (ch) { return !ch.undone; }).slice(0, 5);
    var changesHtml = "";
    if (changes.length) {
      changesHtml = '<p><strong>Recent changes</strong></p><div class="change-log">' + changes.map(function (ch) {
        var atRevision = ch.meta && ch.meta.revision !== undefined && ch.meta.revision !== null && ch.meta.revision === c.revision;
        var undoAllowed = false;
        if (atRevision) {
          if (ch.kind === "hp" || ch.kind === "temp_hp" || ch.kind === "xp" || ch.kind === "gold" || ch.kind === "level") undoAllowed = isActingDm();
          else undoAllowed = isActingDm() || p.player === myPlayerKey();
        }
        return '<div class="change-log-row"><span>' + escapeHtml(ch.detail || ch.kind) + '</span>' +
          '<span class="meta">' + escapeHtml(fmtTime(ch.created_at)) + '</span>' +
          (undoAllowed ? ' <button type="button" class="small" data-mode="interact" data-undo-change="' + ch.id + '">Undo</button>' : '') +
          '</div>';
      }).join("") + '</div>';
    }
    var subMeta = [];
    if (c.background) subMeta.push(c.background);
    if (c.alignment) subMeta.push(c.alignment);
    if (c.xp !== null && c.xp !== undefined) subMeta.push(c.xp + " XP");
    // HP, hit dice, and death saves are DM-only to change (see the
    // Security section of PHASE-1-DESIGN.md): players see the numbers,
    // the DM gets the buttons. A player may edit only their own sheet.
    var hpBtns = (isActingDm() && !inCombat)
      ? '<button type="button" class="hp-btn" data-mode="interact" data-hp-delta="-1" data-player="' + p.player + '">-</button>' +
        '<button type="button" class="hp-btn" data-mode="interact" data-hp-delta="1" data-player="' + p.player + '">+</button>'
      : '';
    var hdBtns = isActingDm()
      ? '<button type="button" class="hp-btn" data-mode="interact" data-hit-dice-delta="-1" data-player="' + p.player + '">-</button>' +
        '<button type="button" class="hp-btn" data-mode="interact" data-hit-dice-delta="1" data-player="' + p.player + '">+</button>'
      : '';
    var canEdit = isActingDm() || p.player === myPlayerKey();
    var sheetTabs = '<div class="row profile-tabs char-sheet-tabs" role="tablist">' +
      '<button type="button" class="profile-tab active" data-char-sheet-tab="basics">Basics</button>' +
      '<button type="button" class="profile-tab" data-char-sheet-tab="combat">Combat</button>' +
      '<button type="button" class="profile-tab" data-char-sheet-tab="gear">Gear &amp; traits</button>' +
      '<button type="button" class="profile-tab" data-char-sheet-tab="spells">Spells</button></div>';
    var inner = sheetTabs +
      '<div class="char-tab-panel" data-char-sheet-panel="basics">' +
      (c.image_url ? '<img class="char-img" src="' + escapeHtml(c.image_url) + '" alt="">' : '') +
      '<div class="char-head"><span class="name">' + escapeHtml(c.name || "Unnamed") + '</span>' +
      '<span class="level">' + escapeHtml(p.label) + '</span></div>' +
      '<p class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") +
      ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) +
      ' - AC ' + (c.ac === null || c.ac === undefined ? "-" : c.ac) + '</p>' +
      (subMeta.length ? '<p class="meta">' + subMeta.map(escapeHtml).join(" · ") + '</p>' : '') +
      '<div class="sheet-scores">' + scoresHtml + '</div></div>' +
      '<div class="char-tab-panel hidden" data-char-sheet-panel="combat">' +
      '<div class="combat-grid">' +
      '<div class="combat-stat"><span>Armor Class</span><strong>' + (c.ac === null || c.ac === undefined ? "-" : c.ac) + '</strong></div>' +
      '<div class="combat-stat"><span>Initiative</span><strong>' + fmtMod(abilityMod(c.dex)) + '</strong></div>' +
      '<div class="combat-stat"><span>Speed</span><strong>' + speedFor(c.race) + ' ft</strong></div>' +
      '<div class="combat-stat"><span>Prof. Bonus</span><strong>' + fmtMod(pb) + '</strong></div>' +
      '</div>' +
      '<div class="hp-row"><span>HP</span><span class="hp">' + hpText + (tempHp > 0 ? ' <span class="temp-hp">+ ' + tempHp + ' temp</span>' : '') + (inCombat ? ' <span class="in-combat-tag">In combat</span>' : '') + '</span>' +
      hpBtns + '</div>' +
      '<div class="hp-row"><span>Hit Dice</span><span class="hp">' + hitDiceTotal(c) + 'd' + hitDieFor(c) + ' · ' + hitDiceLeft(c) + ' left</span>' +
      hdBtns + '</div>' +
      '<div class="death-saves"><span>Death Saves</span><span class="ds-group"><span class="ds-label">Success</span>' + deathSaveDots(c, "success", p.player) + '</span><span class="ds-group"><span class="ds-label">Failure</span>' + deathSaveDots(c, "failure", p.player) + '</span></div>' +
      '<p><strong>Saving Throws</strong></p><div class="sheet-list">' + savesHtml + '</div>' +
      '<p><strong>Skills</strong></p><div class="sheet-list">' + skillsHtml + '</div>' +
      '<p class="meta">Passive Perception ' + (10 + perc.bonus) + '</p>' +
      attacksHtml + '</div>' +
      '<div class="char-tab-panel hidden" data-char-sheet-panel="gear">' +
      featuresHtml + persHtml +
      (isNpc ? '' : '<p>Gold: ' + (c.gold === null || c.gold === undefined ? "-" : c.gold) + '</p>') +
      '<p><strong>Inventory</strong></p>' + invHtml + changesHtml +
      (c.notes ? '<p><strong>Notes</strong></p><p>' + escapeHtml(c.notes) + '</p>' : '') + '</div>' +
      '<div class="char-tab-panel hidden" data-char-sheet-panel="spells">' +
      (spellsHtml || '<p class="empty">No spells yet.</p>') + '</div>' +
      (canEdit ? '<div class="actions"><button type="button" data-mode="interact" data-edit="' + p.player + '">Edit</button>' + (!isNpc && c.user_id && currentUser && c.user_id === currentUser.id && c.party_id ? ' <button type="button" data-mode="interact" data-leave-table="' + c.id + '" data-leave-name="' + escapeHtml(c.name || "this character") + '">Leave the table</button>' : '') + (isActingDm() && !isNpc ? ' <button type="button" data-mode="interact" data-kick-character="' + c.id + '" data-kick-name="' + escapeHtml(c.name || "this character") + '">Kick out</button>' : '') + '</div>' : '');
    if (!isNpc) {
      var picHtml = c.image_url
        ? '<img class="npc-pic" src="' + escapeHtml(c.image_url) + '" alt="">'
        : '<div class="npc-pic npc-pic-fallback">' + escapeHtml((c.class || "?").charAt(0)) + '</div>';
      return '<div class="card sheet">' +
        '<div class="npc-summary">' + picHtml +
        '<div class="npc-id"><span class="name">' + escapeHtml(c.name || "Unnamed") + '</span>' +
        '<span class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</span>' +
        '<span class="meta">HP ' + hpText + (tempHp > 0 ? ' + ' + tempHp + ' temp' : '') + (inCombat ? ' · In combat' : '') + ' · <span class="nowrap">AC ' + (c.ac === null || c.ac === undefined ? "-" : c.ac) + '</span></span>' +
        '</div>' +
        hpBtns +
        '<button type="button" class="npc-toggle' + (open ? ' active' : '') + '" data-npc-toggle="' + p.player + '">' + (open ? 'Hide full sheet' : 'Full sheet') + '</button>' +
        '</div>' +
        '<div class="npc-details' + (open ? '' : ' hidden') + '" data-npc-details="' + p.player + '">' +
        inner + '</div>' +
        '</div>';
    }
    var picHtml = c.image_url
      ? '<img class="npc-pic" src="' + escapeHtml(c.image_url) + '" alt="">'
      : '<div class="npc-pic npc-pic-fallback">' + escapeHtml((c.class || "?").charAt(0)) + '</div>';
    var joinHtml = c.join_mode ? '<span class="meta">' + escapeHtml(joinModeLabel(c.join_mode)) + '</span>' : '';
    return '<div class="card sheet npc">' +
      '<div class="npc-summary">' + picHtml +
      '<div class="npc-id"><span class="name">' + escapeHtml(c.name || "Unnamed") + '</span>' +
      '<span class="meta">' + escapeHtml(c.race || "") + (c.race && c.class ? " " : "") + escapeHtml(c.class || "") + ' - Level ' + (c.level === null || c.level === undefined ? "-" : c.level) + '</span>' +
      '<span class="meta">HP ' + hpText + (tempHp > 0 ? ' + ' + tempHp + ' temp' : '') + (inCombat ? ' · In combat' : '') + ' · <span class="nowrap">AC ' + (c.ac === null || c.ac === undefined ? "-" : c.ac) + '</span></span>' +
      joinHtml + '</div>' +
      hpBtns +
      '<button type="button" class="npc-toggle' + (open ? ' active' : '') + '" data-npc-toggle="' + p.player + '">' + (open ? 'Hide full sheet' : 'Full sheet') + '</button>' +
      '</div>' +
      '<div class="npc-details' + (open ? '' : ' hidden') + '" data-npc-details="' + p.player + '">' + inner + '</div>' +
      '</div>';
  }

  // Bind the buttons on one freshly rendered set of character cards.
  // The root matters: the same character can now appear on the home
  // page and on the Characters tab at once (fix-batch #36), so
  // binding the whole document would bind the other tab's buttons a
  // second time, and a second listener would toggle the sheet twice,
  // netting nothing, so the toggle would look stuck. Each render
  // binds only its own container.

  function bindCharSheetTabs(root) {
    (root || document).querySelectorAll("[data-char-sheet-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var scope = btn.closest(".npc-details") || btn.closest(".card") || document;
        scope.querySelectorAll("[data-char-sheet-tab]").forEach(function (b) { b.classList.toggle("active", b === btn); });
        scope.querySelectorAll("[data-char-sheet-panel]").forEach(function (panel) {
          panel.classList.toggle("hidden", panel.dataset.charSheetPanel !== btn.dataset.charSheetTab);
        });
      });
    });
  }

  function bindCharCards(root) {
    bindCharSheetTabs(root);
    root = root || document;
    root.querySelectorAll("[data-npc-toggle]:not([data-npc-toggle^='roster-'])").forEach(function (btn) {
      btn.addEventListener("click", function () {
        // The details are looked up inside this button's own card,
        // not the whole document: the same player key exists on the
        // home page and on the Characters tab, and the document-wide
        // lookup would find the first copy, so a tap on one tab
        // would flip the other tab's sheet and look stuck.
        var card = btn.closest(".card");
        var details = card ? card.querySelector('[data-npc-details="' + btn.dataset.npcToggle + '"]') : null;
        if (!details) details = root.querySelector('[data-npc-details="' + btn.dataset.npcToggle + '"]');
        if (!details) return;
        var hidden = details.classList.toggle("hidden");
        btn.classList.toggle("active", !hidden);
        // Setting textContent would destroy the v206 haptic overlay
        // label inside the button, so keep it and put it back.
        var hapticLabel = btn.querySelector("label.haptic-tick");
        btn.textContent = hidden ? "Full sheet" : "Hide full sheet";
        if (hapticLabel) btn.appendChild(hapticLabel);
        // Remember the open state, so a re-render (a Realtime
        // characters change, an HP change) does not snap the sheet
        // shut or pop it back open. The home sheet has its own flag;
        // the Characters tab keeps one per player.
        if (btn.closest("#home-party")) homeSheetOpen = !hidden;
        else if (hidden) delete openCharSheets[btn.dataset.npcToggle];
        else openCharSheets[btn.dataset.npcToggle] = true;
      });
    });
    root.querySelectorAll("[data-build]").forEach(function (btn) {
      btn.addEventListener("click", function () { openCharModal(btn.dataset.build, null); });
    });
    root.querySelectorAll("[data-edit]").forEach(function (btn) {
      btn.addEventListener("click", function () { openCharModal(btn.dataset.edit, null); });
    });
    root.querySelectorAll("[data-kick-character]").forEach(function (btn) {
      btn.addEventListener("click", function () { kickCharacter(btn.dataset.kickCharacter, btn.dataset.kickName); });
    });
    root.querySelectorAll("[data-leave-table]").forEach(function (btn) {
      btn.addEventListener("click", function () { leaveTableCharacter(btn.dataset.leaveTable, btn.dataset.leaveName); });
    });
    root.querySelectorAll("[data-hp-delta]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        changeCharHp(btn.dataset.player, parseInt(btn.dataset.hpDelta, 10));
      });
    });
    root.querySelectorAll("[data-hit-dice-delta]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        changeHitDice(btn.dataset.player, parseInt(btn.dataset.hitDiceDelta, 10));
      });
    });
    root.querySelectorAll("[data-death-save]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        setDeathSave(btn.dataset.player, btn.dataset.deathSave, parseInt(btn.dataset.deathN, 10));
      });
    });
    // Step 3: Cast (toggle the slot picker), slot level, cantrip,
    // inventory Use, and change-log Undo.
    root.querySelectorAll("[data-cast-toggle]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var row = btn.closest(".spell-row");
        var picker = row ? row.querySelector("[data-slot-picker]") : null;
        if (!picker) return;
        root.querySelectorAll("[data-slot-picker]").forEach(function (pk) { if (pk !== picker) pk.classList.add("hidden"); });
        picker.classList.toggle("hidden");
      });
    });
    // v221: "?" on a spell row toggles the one-line description
    // under that spell. It only reveals text, so it has no
    // data-mode and shows in View mode too.
    root.querySelectorAll("[data-spell-desc]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var row = btn.closest(".spell-row");
        var desc = row ? row.querySelector("[data-spell-desc-text]") : null;
        if (!desc) return;
        desc.classList.toggle("hidden");
        btn.classList.toggle("active", !desc.classList.contains("hidden"));
      });
    });
    root.querySelectorAll("[data-cast-level]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        castSpellAtLevel(btn.dataset.player, btn.dataset.castSpell, parseInt(btn.dataset.castLevel, 10));
      });
    });
    root.querySelectorAll("[data-cast-cantrip]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        castCantrip(btn.dataset.player, btn.dataset.castSpell);
      });
    });
    // v222: Ritual (no slot spent). The Equip/Unequip buttons live
    // in the Spellbook popup (v223), bound by bindSpellbookPanel,
    // not here.
    root.querySelectorAll("[data-cast-ritual]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        castRitual(btn.dataset.player, btn.dataset.castSpell);
      });
    });
    // v223: Spellbook button on the card opens the floating panel.
    // It dispatches an event (the panel lives in initApp, out of
    // scope here); initApp listens and opens it.
    root.querySelectorAll("[data-spellbook-open]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        document.dispatchEvent(new CustomEvent("open-spellbook", { detail: { player: btn.dataset.player } }));
      });
    });
    root.querySelectorAll("[data-use-item]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        useItem(btn.dataset.player, btn.dataset.useItem);
      });
    });
    root.querySelectorAll("[data-undo-change]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        undoChange(btn.dataset.undoChange);
      });
    });
  }

  // Step 3: the DM's HP +/- buttons go through apply_character_change,
  // so the change is logged on the card. The character is re-read
  // right before the call; on a stale error it re-reads once and
  // retries with the fresh row (the patch is recomputed from the
  // fresh row, so the retry is safe).
  async function changeCharHp(player, delta) {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // HP is DM-only (see PHASE-1-DESIGN.md, Security)
    var row = await readCharRow(player);
    if (!row) return;
    var calc = hpPatchFor(row, delta);
    var result = await callApplyChange(row.id, calc.patch, row.revision, "hp", calc.detail, delta, "manual");
    if (!result.ok && result.stale) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var calc2 = hpPatchFor(row2, delta);
      result = await callApplyChange(row2.id, calc2.patch, row2.revision, "hp", calc2.detail, delta, "manual");
    }
    if (!result.ok) {
      appAlert(result.error || "Could not change HP. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  async function changeHitDice(player, delta) {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // hit dice are DM-only (see PHASE-1-DESIGN.md, Security)
    var res = await db.from("characters").select("level, hit_dice_used").eq("party_id", tableId()).eq("player", player).single();
    if (res.error || !res.data) return;
    var total = res.data.level || 1;
    var used = res.data.hit_dice_used || 0;
    var left = total - used + delta;
    if (left < 0) left = 0;
    if (left > total) left = total;
    await db.from("characters").update({ hit_dice_used: total - left, updated_at: new Date().toISOString() }).eq("party_id", tableId()).eq("player", player);
    loadCharacters();
  }

  async function setDeathSave(player, kind, n) {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // death saves are DM-only (see PHASE-1-DESIGN.md, Security)
    var col = kind === "success" ? "death_save_successes" : "death_save_failures";
    var res = await db.from("characters").select(col).eq("party_id", tableId()).eq("player", player).single();
    if (res.error || !res.data) return;
    var current = res.data[col] || 0;
    var next = current === n ? n - 1 : n;
    var patch = { updated_at: new Date().toISOString() };
    patch[col] = next;
    await db.from("characters").update(patch).eq("party_id", tableId()).eq("player", player);
    loadCharacters();
  }

  // Whether the character open in the modal is brand new (no row yet).
  // A new character goes through DM approval; an existing one edited by
  // a player keeps its stat fields locked (see saveChar).
  var charModalIsNew = false;
  // Vault mode for the character modal: the character lives in the
  // vault (campaign_id NULL) instead of a campaign. charModalRowId is
  // the row to update when editing an existing vault character.
  var charModalVault = false;
  var charModalRowId = null;

  // A vault character gets a generated player key: "vault-" plus 8
  // random hex chars. The key only has to be unique per owner, since
  // vault rows are found by user_id, not by player key.
  function vaultPlayerKey() {
    var hex = "";
    var chars = "0123456789abcdef";
    for (var i = 0; i < 8; i++) hex += chars[Math.floor(Math.random() * 16)];
    return "vault-" + hex;
  }

  // Open the character modal for a vault character. Pass the existing
  // row to edit it, or null to build a new one. The title says what it
  // is instead of the generated player key.
  async function openVaultCharModal(existing) {
    if (!configured) return setupNeeded();
    var key = existing ? existing.player : vaultPlayerKey();
    await openCharModal(key, existing || null, true);
    var title = $("char-modal-title");
    if (title) title.textContent = existing ? (existing.name || "Edit character") : "New character";
  }

  async function openCharModal(player, existing, vault) {
    if (!configured) return setupNeeded();
    var c = existing;
    if (!c && !vault) {
      var res = await db.from("characters").select("*").eq("party_id", tableId()).eq("player", player).single();
      if (!res.error && res.data) c = res.data;
    }
    // Players may open only their own sheet (the DM may open any).
    // A character that does not exist yet is a new build, open to anyone:
    // saving it starts the DM approval flow. A vault character belongs
    // to its owner, so the check there is on user_id, not the player key.
    if (c && !isActingDm()) {
      if (vault) {
        if (!currentUser || c.user_id !== currentUser.id) return;
      } else if (player !== myPlayerKey()) return;
    }
    charModalIsNew = !c;
    charModalVault = !!vault;
    charModalRowId = c ? c.id : null;
    $("char-player").value = player;
    $("char-modal-title").textContent = playerLabel(player);
    $("char-name").value = c ? (c.name || "") : "";
    $("char-image").value = c ? (c.image_url || "") : "";
    $("char-race").value = c ? (c.race || "") : "";
    $("char-class").value = c ? (c.class || "") : "";
    $("char-background").value = c ? (c.background || "") : "";
    $("char-level").value = c && c.level !== null && c.level !== undefined ? c.level : 1;
    $("char-hp").value = c && c.hp !== null && c.hp !== undefined ? c.hp : "";
    $("char-max-hp").value = c && c.max_hp !== null && c.max_hp !== undefined ? c.max_hp : "";
    $("char-ac").value = c && c.ac !== null && c.ac !== undefined ? c.ac : "";
    $("char-gold").value = c && c.gold !== null && c.gold !== undefined ? c.gold : 0;
    $("char-gold-field").style.display = isNpcPlayer(player) ? "none" : "";
    $("char-temp-hp").value = c && c.temp_hp !== null && c.temp_hp !== undefined ? c.temp_hp : "";
    $("char-hit-dice-used").value = c && c.hit_dice_used !== null && c.hit_dice_used !== undefined ? c.hit_dice_used : "";
    $("char-death-successes").value = c && c.death_save_successes !== null && c.death_save_successes !== undefined ? c.death_save_successes : "";
    $("char-death-failures").value = c && c.death_save_failures !== null && c.death_save_failures !== undefined ? c.death_save_failures : "";
    $("char-str").value = c && c.str !== null && c.str !== undefined ? c.str : "";
    $("char-dex").value = c && c.dex !== null && c.dex !== undefined ? c.dex : "";
    $("char-con").value = c && c.con !== null && c.con !== undefined ? c.con : "";
    $("char-int").value = c && c.int !== null && c.int !== undefined ? c.int : "";
    $("char-wis").value = c && c.wis !== null && c.wis !== undefined ? c.wis : "";
    $("char-cha").value = c && c.cha !== null && c.cha !== undefined ? c.cha : "";
    $("char-skills").value = c ? (c.skills || "") : "";
    $("char-inventory").value = c ? (c.inventory || "") : "";
    $("char-notes").value = c ? (c.notes || "") : "";
    $("char-attacks").value = c ? (c.attacks || "") : "";
    $("char-spells").value = c ? (c.spells || "") : "";
    $("char-spellbook").value = c ? (c.spellbook || "") : "";
    $("char-features").value = c ? (c.features || "") : "";
    $("char-personality").value = c ? (c.personality_traits || "") : "";
    $("char-ideals").value = c ? (c.ideals || "") : "";
    $("char-bonds").value = c ? (c.bonds || "") : "";
    $("char-flaws").value = c ? (c.flaws || "") : "";
    $("char-xp").value = c && c.xp !== null && c.xp !== undefined ? c.xp : "";
    $("char-alignment").value = c ? (c.alignment || "") : "";
    // A player editing their own existing sheet cannot change stat
    // fields (level, HP, AC, gold, XP, abilities, hit dice, death
    // saves): those are DM-only. The fields are disabled here and
    // stripped again in saveChar, so a tampered form cannot smuggle
    // them through. A new character (DM approval pending) fills them in.
    var lockStats = !isActingDm() && !!c;
    ["char-level", "char-hp", "char-max-hp", "char-ac", "char-gold", "char-temp-hp",
     "char-hit-dice-used", "char-death-successes", "char-death-failures",
     "char-str", "char-dex", "char-con", "char-int", "char-wis", "char-cha",
     "char-xp"].forEach(function (id) {
      var el = $(id);
      if (el) el.disabled = lockStats;
    });
    $("char-modal").classList.remove("hidden");
  }

  function closeCharModal() {
    $("char-modal").classList.add("hidden");
  }

  // ---------- Random character generator ----------
  // Fills the character form with a random level 1 character, using
  // the 2024 Player's Handbook data in random-class-data.js: starting
  // equipment, armor-based AC, weapons with attack bonus and damage,
  // cantrips and 1st-level spells, level 1 features, class and
  // background skills, the background feat and gold. Spells and skills
  // are picked at random from the class lists, the right number for
  // level 1. In the 2024 book no class gets a subclass until level 3,
  // so a level 1 random character has none. It only fills the form;
  // nothing is saved until the Save button runs saveChar, so the
  // normal flow still applies, including DM approval for a new player
  // character. Personality fields are left alone.

  var RANDOM_RACES = ["Human", "Elf", "Dwarf", "Halfling", "Gnome", "Half-Elf", "Half-Orc", "Tiefling", "Dragonborn"];

  // Hit die and ability priority per class, highest rolled score goes
  // to the first ability in the list, so a Fighter gets a high
  // Strength and a Wizard a high Intelligence.
  var RANDOM_CLASSES = [
    { name: "Barbarian", hitDie: 12, priority: ["str", "con", "dex", "wis", "cha", "int"] },
    { name: "Bard", hitDie: 8, priority: ["cha", "dex", "con", "wis", "int", "str"] },
    { name: "Cleric", hitDie: 8, priority: ["wis", "con", "str", "cha", "dex", "int"] },
    { name: "Druid", hitDie: 8, priority: ["wis", "con", "dex", "int", "cha", "str"] },
    { name: "Fighter", hitDie: 10, priority: ["str", "con", "dex", "wis", "cha", "int"] },
    { name: "Monk", hitDie: 8, priority: ["dex", "wis", "con", "str", "cha", "int"] },
    { name: "Paladin", hitDie: 10, priority: ["str", "cha", "con", "wis", "dex", "int"] },
    { name: "Ranger", hitDie: 10, priority: ["dex", "wis", "con", "str", "int", "cha"] },
    { name: "Rogue", hitDie: 8, priority: ["dex", "con", "int", "cha", "wis", "str"] },
    { name: "Sorcerer", hitDie: 6, priority: ["cha", "con", "dex", "wis", "int", "str"] },
    { name: "Warlock", hitDie: 8, priority: ["cha", "con", "dex", "wis", "int", "str"] },
    { name: "Wizard", hitDie: 6, priority: ["int", "con", "dex", "wis", "cha", "str"] }
  ];

  // The 2024 Player's Handbook backgrounds. Their skills, feat,
  // equipment, and gold come from RANDOM_BACKGROUNDS_2024 in
  // random-class-data.js.
  var RANDOM_BACKGROUNDS = ["Acolyte", "Artisan", "Charlatan", "Criminal", "Entertainer", "Farmer", "Guard", "Guide", "Hermit", "Merchant", "Noble", "Sage", "Sailor", "Scribe", "Soldier", "Wayfarer"];

  var RANDOM_ALIGNMENTS = ["Lawful Good", "Neutral Good", "Chaotic Good", "Lawful Neutral", "True Neutral", "Chaotic Neutral", "Lawful Evil", "Neutral Evil", "Chaotic Evil"];

  var RANDOM_NAMES = {
    "Human": { first: ["Alden", "Bryn", "Cedric", "Elowen", "Gareth", "Isolde", "Rowan", "Tessa"], last: ["Ashford", "Blackwood", "Fairbanks", "Hawthorne", "Ironfield", "Marlowe"] },
    "Elf": { first: ["Aerendyl", "Caladwen", "Elenion", "Faelar", "Illyria", "Kaelith", "Sylvaris", "Thalanil"], last: ["Amastacia", "Galanodel", "Liadon", "Moonwhisper", "Starweaver", "Windrunner"] },
    "Dwarf": { first: ["Brogan", "Dagny", "Durgan", "Fenna", "Grimm", "Helga", "Rurik", "Sigrun"], last: ["Bronzebeard", "Forgehammer", "Ironfist", "Stonebrew", "Battlehammer", "Frostbeard"] },
    "Halfling": { first: ["Berylla", "Cora", "Hamish", "Poppy", "Roscoe", "Sadie", "Tobin", "Willa"], last: ["Appleblossom", "Bramblefoot", "Goodbarrel", "Hayward", "Proudfoot", "Tealeaf"] },
    "Gnome": { first: ["Alston", "Boddynock", "Duvall", "Nissa", "Orryn", "Tink", "Wrenn", "Zook"], last: ["Copperkettle", "Geargrinder", "Nackle", "Sparklebottom", "Timbers", "Wobblefoot"] },
    "Half-Elf": { first: ["Arannis", "Cassian", "Jorah", "Lyra", "Seraphina", "Tamryn", "Valen", "Wrenna"], last: ["Ashford", "Galanodel", "Moonwhisper", "Fairbanks", "Starweaver", "Windrunner"] },
    "Half-Orc": { first: ["Borg", "Durza", "Karguk", "Maza", "Rognar", "Shara", "Uglar", "Yavena"], last: ["Bonecrusher", "Gorefang", "Ironhide", "Skullsplitter", "Stormfist", "Wolfmaw"] },
    "Tiefling": { first: ["Akmenos", "Ashara", "Bael", "Damaia", "Kael", "Nyx", "Ravyn", "Zepar"], last: ["Emberflame", "Hellbringer", "Nightshade", "Shadowborn", "Soulweaver", "Thornwhip"] },
    "Dragonborn": { first: ["Arjhan", "Balasar", "Donaar", "Ghesh", "Heskan", "Kriv", "Medrash", "Sora"], last: ["Emberclaw", "Goldenscale", "Ironmaw", "Stormwing", "Thunderhide", "Wyrmblood"] }
  };

  function randomPick(list) {
    return list[Math.floor(Math.random() * list.length)];
  }

  // One ability score: roll 4d6, drop the lowest.
  function rollAbilityScore() {
    var rolls = [rollDie(6), rollDie(6), rollDie(6), rollDie(6)];
    rolls.sort(function (a, b) { return a - b; });
    return rolls[1] + rolls[2] + rolls[3];
  }

  // Pick n different items from a list, in random order.
  function randomSample(list, n) {
    var copy = (list || []).slice();
    for (var i = copy.length - 1; i > 0; i--) {
      var j = Math.floor(Math.random() * (i + 1));
      var t = copy[i]; copy[i] = copy[j]; copy[j] = t;
    }
    return copy.slice(0, Math.max(0, Math.min(n, copy.length)));
  }

  function randomCharacter() {
    var race = randomPick(RANDOM_RACES);
    var cls = randomPick(RANDOM_CLASSES);
    var key = cls.name.toLowerCase();
    var data = (typeof RANDOM_CLASS_DATA !== "undefined" && RANDOM_CLASS_DATA[key]) || null;
    var background = randomPick(RANDOM_BACKGROUNDS);
    var bg = (typeof RANDOM_BACKGROUNDS_2024 !== "undefined" && RANDOM_BACKGROUNDS_2024[background]) || null;
    var names = RANDOM_NAMES[race] || RANDOM_NAMES["Human"];
    var scores = [rollAbilityScore(), rollAbilityScore(), rollAbilityScore(), rollAbilityScore(), rollAbilityScore(), rollAbilityScore()];
    scores.sort(function (a, b) { return b - a; });
    var abilities = {};
    cls.priority.forEach(function (ab, i) { abilities[ab] = scores[i]; });
    var hp = Math.max(1, cls.hitDie + abilityMod(abilities.con));
    var dexMod = abilityMod(abilities.dex);
    var ac = 10 + dexMod;
    if (data) {
      if (data.armor) {
        var cappedDex = (data.armor.dexMax === null || data.armor.dexMax === undefined)
          ? dexMod : Math.max(0, Math.min(dexMod, data.armor.dexMax));
        var armorAc = data.armor.base + cappedDex + (data.shield ? 2 : 0);
        ac = Math.max(ac, armorAc);
      }
      if (data.unarmoredAc) {
        ac = Math.max(ac, 10 + dexMod + abilityMod(abilities[data.unarmoredAc]));
      }
    }
    $("char-name").value = randomPick(names.first) + " " + randomPick(names.last);
    $("char-race").value = race;
    $("char-class").value = cls.name;
    $("char-background").value = background;
    $("char-level").value = 1;
    $("char-hp").value = hp;
    $("char-max-hp").value = hp;
    $("char-ac").value = ac;
    $("char-str").value = abilities.str;
    $("char-dex").value = abilities.dex;
    $("char-con").value = abilities.con;
    $("char-int").value = abilities.int;
    $("char-wis").value = abilities.wis;
    $("char-cha").value = abilities.cha;
    $("char-xp").value = 0;
    $("char-alignment").value = randomPick(RANDOM_ALIGNMENTS);
    if (!data) return;
    var pb = 2; // level 1 proficiency bonus
    var attacks = data.weapons.map(function (w) {
      var mod = w.ability === "str" ? abilityMod(abilities.str)
        : (w.ability === "dex" || w.ability === "ranged") ? dexMod
        : Math.max(abilityMod(abilities.str), dexMod);
      var dmg = w.die + (mod !== 0 ? fmtMod(mod) : "");
      return w.name + ", " + fmtMod(pb + mod) + ", " + dmg + " " + w.type;
    });
    $("char-attacks").value = attacks.join("\n");
    var spellLines = [];
    randomSample(data.cantrips.list, data.cantrips.count).forEach(function (s) { spellLines.push("Cantrip: " + s); });
    var pickList = key === "ranger"
      ? data.spells1.list.filter(function (s) { return s !== "Hunter's Mark"; })
      : data.spells1.list;
    var prepared = randomSample(pickList, data.spells1.count);
    prepared.forEach(function (s) { spellLines.push("1st: " + s); });
    if (key === "ranger") spellLines.push("1st: Hunter's Mark (Favored Enemy, always prepared)");
    // Spellbook (v222): everything the character knows. That is the
    // equipped spells, plus a wizard's extra book spells (which used
    // to be "Spellbook:" lines inside the spells field).
    var bookLines = spellLines.slice();
    if (key === "wizard" && data.spells1.spellbook) {
      var rest = data.spells1.list.filter(function (s) { return prepared.indexOf(s) === -1; });
      randomSample(rest, data.spells1.spellbook - prepared.length).forEach(function (s) { bookLines.push("1st: " + s); });
    }
    $("char-spells").value = spellLines.join("\n");
    $("char-spellbook").value = bookLines.join("\n");
    var features = data.features.slice();
    if (bg && bg.feat) features.push(bg.feat);
    $("char-features").value = features.join("\n");
    var skills = randomSample(data.skills.list, data.skills.count);
    if (bg) bg.skills.forEach(function (s) { if (skills.indexOf(s) === -1) skills.push(s); });
    $("char-skills").value = skills.join("\n");
    var items = data.equipment.slice();
    if (bg) bg.equipment.forEach(function (it) { if (items.indexOf(it) === -1) items.push(it); });
    $("char-inventory").value = items.join("\n");
    if (bg && bg.gold) $("char-gold").value = bg.gold;
  }

  async function saveChar(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    var playerKey = $("char-player").value;
    var row = {
      campaign_id: null,
      party_id: null,
      user_id: currentUser.id,
      player: playerKey,
      name: $("char-name").value.trim() || null,
      image_url: $("char-image").value.trim() || null,
      race: $("char-race").value.trim() || null,
      class: $("char-class").value.trim() || null,
      background: $("char-background").value.trim() || null,
      level: numOrNull($("char-level").value),
      hp: numOrNull($("char-hp").value),
      max_hp: numOrNull($("char-max-hp").value),
      ac: numOrNull($("char-ac").value),
      str: numOrNull($("char-str").value),
      dex: numOrNull($("char-dex").value),
      con: numOrNull($("char-con").value),
      int: numOrNull($("char-int").value),
      wis: numOrNull($("char-wis").value),
      cha: numOrNull($("char-cha").value),
      skills: $("char-skills").value.trim(),
      gold: isNpcPlayer($("char-player").value) ? 0 : numOrNull($("char-gold").value),
      temp_hp: numOrNull($("char-temp-hp").value),
      hit_dice_used: numOrNull($("char-hit-dice-used").value),
      death_save_successes: numOrNull($("char-death-successes").value),
      death_save_failures: numOrNull($("char-death-failures").value),
      inventory: $("char-inventory").value.trim(),
      notes: $("char-notes").value.trim(),
      attacks: $("char-attacks").value.trim(),
      spells: $("char-spells").value.trim(),
      spellbook: $("char-spellbook").value.trim(),
      features: $("char-features").value.trim(),
      personality_traits: $("char-personality").value.trim(),
      ideals: $("char-ideals").value.trim(),
      bonds: $("char-bonds").value.trim(),
      flaws: $("char-flaws").value.trim(),
      xp: numOrNull($("char-xp").value),
      alignment: $("char-alignment").value.trim() || null,
      updated_at: new Date().toISOString()
    };
    var isNew = charModalIsNew;
    if (!isActingDm() && !isNew) {
      // A player editing their own sheet may change story fields only.
      // Omit the stat fields so the upsert leaves them exactly as they
      // are; a tampered form cannot raise HP, XP, gold, or abilities.
      delete row.level; delete row.hp; delete row.max_hp; delete row.ac;
      delete row.str; delete row.dex; delete row.con; delete row.int; delete row.wis; delete row.cha;
      delete row.gold; delete row.temp_hp; delete row.hit_dice_used;
      delete row.death_save_successes; delete row.death_save_failures; delete row.xp;
    }
    if (isNew && !isNpcPlayer(playerKey) && !charModalVault) {
      // A new player character starts pending DM approval (see the
      // Character approval section). The DM sees it under "Your party"
      // on the campaign Home view and approves or rejects it. A vault
      // character has no DM, so it stays approved until it is brought
      // into a campaign.
      row.join_mode = "pending";
    }
    var res;
    if (charModalRowId && !isNew) {
      // Editing (vault or seated): UPDATE by row id, never upsert.
      // Seat/mirror fields are not sent, so an edit cannot move a
      // character or break the active-story mirror.
      delete row.campaign_id; delete row.party_id; delete row.user_id;
      res = await db.from("characters").update(row).eq("id", charModalRowId);
    } else if (charModalVault) {
      // Vault creation: direct insert, party/campaign null (the only
      // browser INSERT the Phase B policy allows).
      res = await db.from("characters").insert(row);
    } else {
      // Seated creation goes through the RPC, which derives the
      // mirror from the table's active story and sets pending.
      delete row.campaign_id; delete row.party_id; delete row.user_id; delete row.join_mode;
      res = await db.rpc("create_character_at_table", { p_party_id: tableId(), p_row: row });
    }
    if (res.error) {
      appAlert(gateErrorMessage(res.error) || "Could not save the character. Check the connection and try again.");
      return;
    }
    if (isNew && !isNpcPlayer(playerKey) && !charModalVault) {
      setMyPlayerKey(playerKey);
      appAlert("Character submitted. The DM needs to approve it before it can play.");
    }
    var wasVault = charModalVault;
    closeCharModal();
    charModalVault = false;
    charModalRowId = null;
    if (wasVault) loadVaultList();
    else loadCharacters();
  }

  // ---------- Quests ----------

  async function loadQuests() {
    var list = $("quests-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("quests").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load quests.</p>';
      return;
    }
    // A mission is started when any quest is Active. That is what
    // gates moving a character out (see offerCharacterMove); the
    // page background follows the music mood instead.
    hasActiveQuest = (res.data || []).some(function (q) { return q.status === "Active"; });
    applyBackground();
    if (!res.data.length) {
      questRows = [];
      list.innerHTML = '<p class="empty">No quests yet.</p>';
      return;
    }
    questRows = res.data.slice();
    renderQuests();
  }

  // Search (v321): text search over title + description + status.
  // Quests have no author, so no author filter here either.
  var questRows = [];
  function renderQuests() {
    var list = $("quests-list");
    if (!list) return;
    var q = ($("quest-search") ? $("quest-search").value : "").trim().toLowerCase();
    // Chat order (v320): oldest at the top, newest at the bottom
    // right above the composer.
    var rows = questRows.slice().reverse().filter(function (quest) {
      if (!q) return true;
      return (String(quest.title || "") + " " + String(quest.description || "") + " " + String(quest.status || "")).toLowerCase().indexOf(q) !== -1;
    });
    if (!rows.length) {
      list.innerHTML = '<p class="empty">' + (questRows.length ? 'No quests match that search.' : 'No quests yet.') + '</p>';
      return;
    }
    list.innerHTML = rows.map(function (quest) {
      var done = quest.status === "Done";
      return '<div class="card">' +
        '<p class="title">' + escapeHtml(quest.title) + ' <span class="badge' + (done ? " done" : "") + '">' + escapeHtml(quest.status) + '</span></p>' +
        '<p>' + escapeHtml(quest.description || "") + '</p>' +
        '<p class="meta">' + escapeHtml(fmtTime(quest.created_at)) + '</p>' +
        // Quests are DM-only to change (see the Security section of
        // PHASE-1-DESIGN.md): players see the list, the DM gets the buttons.
        (isActingDm() ? '<div class="actions">' +
        '<button type="button" data-mode="interact" data-quest-toggle="' + quest.id + '" data-status="' + quest.status + '">' + (done ? "Mark Active" : "Mark Done") + '</button>' +
        '<button type="button" class="small-danger" data-mode="interact" data-quest-delete="' + quest.id + '">Delete</button>' +
        '</div>' : '') + '</div>';
    }).join("");
    bindQuestButtons();
  }

  function bindQuestButtons() {
    document.querySelectorAll("[data-quest-toggle]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!isActingDm()) return; // quests are DM-only
        var next = btn.dataset.status === "Done" ? "Active" : "Done";
        var qres = await db.rpc("set_quest_status", { p_quest_id: btn.dataset.questToggle, p_status: next });
        if (qres.error) appAlert(gateErrorMessage(qres.error) || "Could not update the quest.");
        loadQuests();
      });
    });
    document.querySelectorAll("[data-quest-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!isActingDm()) return; // quests are DM-only
        if (!(await appConfirm("Delete this quest?"))) return;
        await db.from("quests").delete().eq("campaign_id", campaignId()).eq("id", btn.dataset.questDelete);
        loadQuests();
      });
    });
  }

  async function addQuest(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // quests are DM-only
    var title = $("quest-title").value.trim();
    var description = $("quest-description").value.trim();
    if (!title) return;
    var res = await db.rpc("create_quest", { p_campaign_id: campaignId(), p_title: title, p_description: description });
    if (res.error) {
      appAlert("Could not add the quest. Check the connection and try again.");
      return;
    }
    $("quest-title").value = "";
    $("quest-description").value = "";
    loadQuests();
  }

  // ---------- NPCs and Places ----------

  async function loadNpcs() {
    var list = $("npcs-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    var res = await db.from("npcs").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load NPCs.</p>';
      return;
    }
    var rows = (res.data || []).filter(function (n) {
      return (n.kind || "").toLowerCase() !== "place";
    });
    if (!rows.length) {
      list.innerHTML = '<p class="empty">Nothing here yet.</p>';
      return;
    }
    list.innerHTML = rows.map(function (n) {
      var img = n.image_url ? '<img class="npc-img" src="' + escapeHtml(n.image_url) + '" alt="">' : "";
      return '<div class="card npc-card">' + img +
        '<p class="title">' + escapeHtml(n.name) + ' <span class="badge">' + escapeHtml(n.kind) + '</span></p>' +
        '<p>' + escapeHtml(n.notes || "") + '</p>' +
        '<div class="actions">' +
        '<button type="button" class="small-danger" data-mode="dm" data-npc-delete="' + n.id + '">Delete</button>' +
        '</div></div>';
    }).join("");
    document.querySelectorAll("[data-npc-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!(await appConfirm("Delete this entry?"))) return;
        await db.from("npcs").delete().eq("campaign_id", campaignId()).eq("id", btn.dataset.npcDelete);
        loadNpcs();
      });
    });
  }

  async function addNpc(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // NPC entries are DM-only
    var name = $("npc-name").value.trim();
    var kind = $("npc-kind").value;
    var notes = $("npc-notes").value.trim();
    var imageUrl = $("npc-image").value.trim() || null;
    if (!name) return;
    var row = { campaign_id: campaignId(), name: name, kind: kind, notes: notes };
    if (imageUrl) row.image_url = imageUrl;
    var res = await db.from("npcs").insert(row);
    if (res.error && imageUrl) {
      var retry = await db.from("npcs").insert({ campaign_id: campaignId(),  name: name, kind: kind, notes: notes });
      if (retry.error) {
        appAlert("Could not add the entry. Check the connection and try again.");
        return;
      }
      appAlert("Entry added, but the picture was not saved. Run the SQL line for the image column first, then add the picture.");
      $("npc-name").value = "";
      $("npc-notes").value = "";
      $("npc-image").value = "";
      loadNpcs();
      return;
    }
    if (res.error) {
      appAlert("Could not add the entry. Check the connection and try again.");
      return;
    }
    $("npc-name").value = "";
    $("npc-notes").value = "";
    $("npc-image").value = "";
    loadNpcs();
  }

  // ---------- Dice ----------

  // Lightweight roll-list refresh: only re-fetches and re-renders the
  // list. Used by the live Realtime handler and the 15-second poll, so a
  // new roll on another phone shows up without rebuilding the "Rolling
  // as" and "Modifier from" pickers while someone is using them.
  async function refreshRollsList() {
    var list = $("rolls-list");
    if (!list || !configured) return;
    var res = await db.from("rolls").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: false }).limit(50);
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load rolls.</p>';
      return;
    }
    if (!res.data.length) {
      list.innerHTML = '<p class="empty">No rolls yet.</p>';
      return;
    }
    list.innerHTML = res.data.map(rollRowHtml).join("");
  }

  // Roll log, compact (v313): one tight row per roll instead of a tall
  // three-line card. Left: roller + time on one line, breakdown under
  // it. Right: the big total, so the number is what the eye lands on
  // while playing. All info kept: die, modifier, natural die/dice,
  // total, roller, time. Detail is always "XdY + mod = total
  // [rolls a, b]"; unparseable rows fall back to the raw detail text.
  // A natural 20 on a single d20 gets a gold total, a natural 1 a red
  // one, so crits read at a glance.
  function rollRowHtml(r) {
    var detail = String((r && r.detail) || "");
    var m = detail.match(/^(\S+)\s*\+\s*(-?\d+)\s*=\s*(-?\d+)\s*\[rolls ([^\]]+)\]/);
    var dice = m ? m[1] : String((r && r.label) || "");
    var mod = m ? parseInt(m[2], 10) : null;
    var rolls = m ? m[4].split(",").map(function (s) { return s.trim(); }) : [];
    var breakdown = m
      ? dice + " " + (mod >= 0 ? "+" : "-") + " " + Math.abs(mod) +
        " \u00b7 " + (rolls.length > 1 ? "dice " : "die ") + rolls.join(", ")
      : detail;
    var cls = "roll-row";
    if (dice === "d20" && rolls.length === 1) {
      if (rolls[0] === "20") cls += " roll-nat20";
      if (rolls[0] === "1") cls += " roll-nat1";
    }
    return '<div class="' + cls + '">' +
      '<div class="roll-main">' +
        '<div class="roll-top"><span class="roll-who">' + escapeHtml(r.roller) + '</span>' +
        '<span class="roll-time">' + escapeHtml(fmtTime(r.created_at)) + '</span></div>' +
        '<div class="roll-detail">' + escapeHtml(breakdown) + '</div>' +
      '</div>' +
      '<span class="roll-total">' + escapeHtml(String(r.result)) + '</span>' +
    '</div>';
  }

  async function loadRolls() {
    var list = $("rolls-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    initDice3D();
    await loadDiceRollers();
    buildModSourcePicker();
    refreshRollsList();
  }

  function shortCharName(name) {
    var n = String(name || "").trim();
    if (!n) return "Someone";
    if (n === "Sylvara Dawnmere") return "Sylvie";
    if (n.indexOf("Sister ") === 0) return n.slice(7).split(" ")[0];
    return n.split(" ")[0];
  }

  // Who is rolling, by this phone. The push subscription label (for example
  // "Nathan's iphone") names the phone's owner, so the roller fills itself
  // in. The dropdown changes it when someone else is playing on this device.
  async function detectDeviceRoller(names) {
    try {
      if (typeof pushRegistration === "undefined" || !pushRegistration) return null;
      var sub = await pushRegistration.pushManager.getSubscription();
      if (!sub) return null;
      var res = await db.from("push_subscriptions").select("label").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
      if (!res.data || !res.data.length) return null;
      var label = String(res.data[0].label || "").toLowerCase();
      if (!label) return null;
      var chars = await db.from("characters").select("player, name, join_mode").eq("party_id", tableId());
      if (chars.error || !chars.data) return null;
      for (var i = 0; i < chars.data.length; i++) {
        if (chars.data[i].join_mode === "pending") continue;
        var player = String(chars.data[i].player || "").toLowerCase();
        if (player && label.indexOf(player) !== -1) {
          var short = shortCharName(chars.data[i].name);
          if (names.indexOf(short) !== -1) return short;
        }
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  async function loadDiceRollers() {
    var sel = $("dice-roller");
    if (!sel || !configured) return;
    var names = [];
    var res = await db.from("characters").select("name, join_mode").eq("party_id", tableId()).eq("dismissed", false);
    if (!res.error && res.data) {
      res.data.forEach(function (c) {
        if (c.join_mode === "pending") return;
        var short = shortCharName(c.name);
        if (names.indexOf(short) === -1) names.push(short);
      });
    }
    // The DM's party companions, who roll but are not character rows.
    ["cleric", "wizard", "fighter"].forEach(function (key) {
      var entry = npcRosterByKey(key);
      if (entry && names.indexOf(entry.name) === -1) names.push(entry.name);
    });
    names.push("DM");
    var cur = sel.value;
    sel.innerHTML = names.map(function (n) {
      return '<option value="' + escapeHtml(n) + '">' + escapeHtml(n) + '</option>';
    }).join("");
    var stored = null;
    try { stored = window.localStorage.getItem("hub-dice-roller"); } catch (e) {}
    var picked = null;
    if (cur && names.indexOf(cur) !== -1) {
      picked = cur;
    } else if (stored && names.indexOf(stored) !== -1) {
      picked = stored;
    } else {
      picked = await detectDeviceRoller(names);
      if (!picked) picked = names[0] || "DM";
    }
    sel.value = picked;
    try { window.localStorage.setItem("hub-dice-roller", picked); } catch (e) {}
  }

  // Modifier auto-fill: pick an ability, skill, or saving throw and the
  // Modifier fills itself from the rolling character's sheet.
  var ABILITIES = [
    ["str", "Strength"], ["dex", "Dexterity"], ["con", "Constitution"],
    ["int", "Intelligence"], ["wis", "Wisdom"], ["cha", "Charisma"]
  ];

  // Resolve the roller dropdown's short name to a character-like object.
  function charForRoller(name, rows) {
    if (!name || name === "DM") return null;
    for (var i = 0; i < rows.length; i++) {
      if (shortCharName(rows[i].name) === name) return rows[i];
    }
    // A DM-run companion who is not a character row yet: use the roster
    // template at the party's target level.
    for (var j = 0; j < NPC_ROSTER.length; j++) {
      if (NPC_ROSTER[j].name === name) {
        var e = NPC_ROSTER[j];
        return { level: npcTargetLevel(rows), str: e.str, dex: e.dex, con: e.con, int: e.int, wis: e.wis, cha: e.cha, skills: e.skills, class: e.class };
      }
    }
    return null;
  }

  function modSourceBonus(c, source) {
    if (!c || !source || source === "manual") return null;
    var parts = source.split(":");
    var kind = parts[0], key = parts[1];
    if (kind === "ab") return abilityMod(c[key]);
    if (kind === "skill") {
      var sk = null;
      for (var i = 0; i < SKILLS.length; i++) if (SKILLS[i][0] === key) sk = SKILLS[i];
      if (!sk) return null;
      return skillBonus(c, sk[0], sk[1]).bonus;
    }
    if (kind === "save") {
      var profs = SAVE_PROFS[classKey(c.class)] || [];
      return abilityMod(c[key]) + (profs.indexOf(key) !== -1 ? profBonus(c.level) : 0);
    }
    if (kind === "spell") {
      var ss = spellStats(c);
      return ss ? ss.attack : null;
    }
    return null;
  }

  async function buildModSourcePicker() {
    var sel = $("dice-mod-source");
    if (!sel) return;
    var rows = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
    if (!rows.length) {
      var res = await db.from("characters").select("*").eq("party_id", tableId()).eq("dismissed", false);
      if (!res.error && res.data) rows = res.data.filter(function (r) { return r.join_mode !== "pending"; });
    }
    var roller = $("dice-roller") ? $("dice-roller").value : "";
    var c = charForRoller(roller, rows);
    var saved = null;
    try { saved = window.localStorage.getItem("hub-dice-mod-source"); } catch (e) {}
    var html = '<option value="manual">Manual (type it)</option>';
    if (c) {
      html += '<optgroup label="Abilities">';
      ABILITIES.forEach(function (ab) {
        html += '<option value="ab:' + ab[0] + '">' + ab[1] + ' (' + fmtMod(abilityMod(c[ab[0]])) + ')</option>';
      });
      html += '</optgroup><optgroup label="Skills">';
      SKILLS.forEach(function (sk) {
        var sb = skillBonus(c, sk[0], sk[1]);
        html += '<option value="skill:' + sk[0] + '">' + sk[0] + ' (' + fmtMod(sb.bonus) + ')</option>';
      });
      html += '</optgroup><optgroup label="Saving throws">';
      ABILITIES.forEach(function (ab) {
        var profs = SAVE_PROFS[classKey(c.class)] || [];
        var bonus = abilityMod(c[ab[0]]) + (profs.indexOf(ab[0]) !== -1 ? profBonus(c.level) : 0);
        html += '<option value="save:' + ab[0] + '">' + ab[1] + ' (' + fmtMod(bonus) + ')</option>';
      });
      html += '</optgroup>';
      var ss = spellStats(c);
      if (ss) html += '<option value="spell">Spell attack (' + fmtMod(ss.attack) + ')</option>';
    }
    sel.innerHTML = html;
    if (saved && sel.querySelector('option[value="' + saved + '"]')) {
      sel.value = saved;
    } else {
      sel.value = "manual";
    }
    applyModSource();
  }

  // Fill the Modifier from the selected source. The picker builds its
  // options from the DB when charByPlayer is not loaded yet, so this
  // needs the same fallback: without it, picking a skill on a fresh
  // Dice tab (Characters never opened) showed the bonus in the option
  // label but left the Modifier at 0, and the roll logged +0.
  async function applyModSource() {
    var sel = $("dice-mod-source");
    var modInput = $("dice-mod");
    if (!sel || !modInput) return;
    var source = sel.value;
    try { window.localStorage.setItem("hub-dice-mod-source", source); } catch (e) {}
    if (source === "manual") return;
    var roller = $("dice-roller") ? $("dice-roller").value : "";
    var rows = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
    if (!rows.length) {
      var res = await db.from("characters").select("*").eq("party_id", tableId()).eq("dismissed", false);
      if (!res.error && res.data) rows = res.data.filter(function (r) { return r.join_mode !== "pending"; });
    }
    var c = charForRoller(roller, rows);
    var bonus = modSourceBonus(c, source);
    if (bonus !== null && bonus !== undefined) modInput.value = String(bonus);
  }

  function updateDiceMode() {
    var modeSel = $("dice-mode");
    if (!modeSel) return;
    var advOk = selectedDie === 20 && selectedCount === 2;
    if (!advOk && modeSel.value !== "normal") modeSel.value = "normal";
  }

  // 3D physics roller: start it the first time the Dice tab opens, once
  // the dice3d module has loaded. If it never loads, the tray stays hidden
  // and the 2D roller below is used instead.
  var dice3DStarted = false;
  var dice3DRetries = 0;
  var diceDesignShown = false;
  var diceDesignRetries = 0;
  // The dice Design disclosure lives in Settings (Display tab),
  // but it was only unhidden and populated by initDice3D, which
  // runs when the Dice tab loads. Going straight to Settings left
  // the section with no Design control at all (fix-batch #46).
  // This shows it and fills the pickers whenever Settings
  // renders, and initDice3D calls it too, so the pickers are
  // built exactly once. The dice3d module loads as a deferred
  // module script, so it retries briefly until it arrives.
  function showDiceDesign() {
    if (diceDesignShown) return;
    if (typeof window.HubDice3D === "undefined" || !window.HubDice3D || !window.HubDice3D.buildPickers) {
      if (diceDesignRetries < 20) {
        diceDesignRetries++;
        setTimeout(showDiceDesign, 250);
      }
      return;
    }
    var styleSec = $("dice3d-style");
    if (!styleSec) return;
    styleSec.classList.remove("hidden");
    try { window.HubDice3D.buildPickers(); } catch (e) {}
    diceDesignShown = true;
  }
  function initDice3D() {
    if (dice3DStarted) return;
    if (typeof window.HubDice3D === "undefined" || !window.HubDice3D || !window.HubDice3D.init) {
      // The dice3d module loads async and may not be here yet when the
      // Dice tab first opens. Retry briefly until it arrives, so the
      // 3D tray shows on load instead of only after the first roll.
      if (dice3DRetries < 20) {
        dice3DRetries++;
        setTimeout(initDice3D, 250);
      }
      return;
    }
    var tray = $("dice3d-tray");
    if (!tray) return;
    var ok = false;
    try { ok = window.HubDice3D.init(tray); } catch (e) { ok = false; }
    if (!ok) return;
    dice3DStarted = true;
    var wrap = $("dice3d-wrap");
    if (wrap) wrap.classList.remove("hidden");
    showDiceDesign();
  }

  function saveRoll(roller, label, result, detail) {
    db.from("rolls").insert({ campaign_id: campaignId(), 
      roller: roller,
      label: label,
      result: result,
      detail: detail
    }).then(function (res) {
      if (res.error) {
        appAlert("Roll was made but could not be saved. Check the connection.");
        return;
      }
      loadRolls();
    });
  }

  async function doRoll(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    var roller = $("dice-roller").value || "Someone";
    var mod = numOrNull($("dice-mod").value) || 0;
    var mode = $("dice-mode").value;
    var count = selectedCount;
    var label = (count > 1 ? count : "") + "d" + selectedDie;
    var isAdv = selectedDie === 20 && (mode === "advantage" || mode === "disadvantage");
    var box = $("dice-result");
    var rollBtn = document.querySelector(".roll-btn");
    box.classList.remove("hidden");
    if (rollBtn) rollBtn.disabled = true;

    // 3D physics path: the dice decide the result, then it is logged
    // exactly like a 2D roll.
    var use3D = typeof window.HubDice3D !== "undefined" && window.HubDice3D && window.HubDice3D.ready;
    if (use3D) {
      var physCount = isAdv ? 2 : count;
      box.innerHTML = '<span class="big">...</span><span class="detail">Rolling...</span>';
      var values = null;
      try {
        values = await window.HubDice3D.roll(selectedDie, physCount);
      } catch (err) {
        values = null;
      }
      if (values && values.length === physCount) {
        var dice = values;
        var result, detail;
        if (isAdv) {
          var kept = mode === "advantage" ? Math.max(dice[0], dice[1]) : Math.min(dice[0], dice[1]);
          result = kept + mod;
          detail = "d20 (" + mode + ") " + (mod >= 0 ? "+ " : "- ") + Math.abs(mod) + " = " + result + " [rolls " + dice[0] + ", " + dice[1] + ", kept " + kept + "]";
          label = "d20";
        } else {
          var sum = dice.reduce(function (a, b) { return a + b; }, 0);
          result = sum + mod;
          detail = label + " " + (mod >= 0 ? "+ " : "- ") + Math.abs(mod) + " = " + result + " [rolls " + dice.join(", ") + "]";
        }
        box.innerHTML = '<span class="big">' + result + '</span><span class="detail">' + escapeHtml(detail) + '</span>';
        if (rollBtn) rollBtn.disabled = false;
        saveRoll(roller, label, result, detail);
        return;
      }
      // 3D roll did not produce a result: fall through to the 2D path.
    }

    // 2D fallback path (used when the 3D module is not ready).
    var dice = [];
    var keptIdx = [];
    var result, detail;
    if (isAdv) {
      var r1 = rollDie(20);
      var r2 = rollDie(20);
      dice = [r1, r2];
      var kept = mode === "advantage" ? Math.max(r1, r2) : Math.min(r1, r2);
      keptIdx = [r1 === kept ? 0 : 1];
      result = kept + mod;
      detail = "d20 (" + mode + ") " + (mod >= 0 ? "+ " : "- ") + Math.abs(mod) + " = " + result + " [rolls " + r1 + ", " + r2 + ", kept " + kept + "]";
      label = "d20";
    } else {
      for (var i = 0; i < count; i++) dice.push(rollDie(selectedDie));
      keptIdx = dice.map(function (_, i) { return i; });
      var sum = dice.reduce(function (a, b) { return a + b; }, 0);
      result = sum + mod;
      detail = label + " " + (mod >= 0 ? "+ " : "- ") + Math.abs(mod) + " = " + result + " [rolls " + dice.join(", ") + "]";
    }
    var shapeClass = "die-d" + selectedDie;
    box.innerHTML = '<div class="dice-faces">' + dice.map(function () {
      return '<span class="die-face ' + shapeClass + ' rolling"><span class="die-num">' + rollDie(selectedDie) + '</span></span>';
    }).join("") + '</div>' + '<span class="big">...</span>' + '<span class="detail">Rolling...</span>';
    var nums = box.querySelectorAll(".die-num");
    var faces = box.querySelectorAll(".die-face");
    var ticks = 0;
    var timer = setInterval(function () {
      ticks++;
      nums.forEach(function (n) { n.textContent = rollDie(selectedDie); });
      if (ticks < 12) return;
      clearInterval(timer);
      nums.forEach(function (n, i) { n.textContent = dice[i]; });
      faces.forEach(function (f, i) {
        f.classList.remove("rolling");
        if (keptIdx.indexOf(i) === -1) f.classList.add("dropped");
      });
      box.querySelector(".big").textContent = String(result);
      box.querySelector(".detail").textContent = detail;
      if (rollBtn) rollBtn.disabled = false;
      saveRoll(roller, label, result, detail);
    }, 100);
  }

  // ---------- Battle ----------

  // Battle state lives in the DB so the turn and round sync across devices
  // and follow the board: the auto-tracker updates combatant HP and this row
  // from the board narration as the DM resolves actions, and the tracker
  // reloads live. The DM only corrects HP by hand when the tracker gets one wrong.
  async function loadBattleState() {
    var res = await db.from("battle_state").select("current_combatant_id, round, area_map_url").eq("campaign_id", campaignId()).single();
    if (res.error || !res.data) {
      // No row for this campaign yet (a new campaign has none): create
      // it, so the turn and round have somewhere to live. The id is a
      // per-campaign integer (see campaignIntId): the couples campaign
      // keeps the historic id 1, other campaigns get a hashed id.
      var ins = await db.from("battle_state").insert({ id: battleRowId(), campaign_id: campaignId(), current_combatant_id: null, round: 1, area_map_url: null }).select("current_combatant_id, round, area_map_url").single();
      if (ins.error || !ins.data) return; // table not there yet (SQL not run): local turn only
      battleState = ins.data;
      battleStateReady = true;
      return;
    }
    battleState = res.data;
    battleStateReady = true;
  }

  // Deadlock retry (Phase B): on 40P01 re-read current state and
  // retry the whole operation once; never replay a partial write.
  async function combatRetry(op) {
    var res = await op();
    if (res && res.error && res.error.code === "40P01") {
      await loadCombatants();
      res = await op();
    }
    return res;
  }

  async function saveBattleState() {
    if (!battleStateReady) return { error: null };
    return db.from("battle_state").update({
      current_combatant_id: battleState.current_combatant_id,
      round: battleState.round,
      updated_at: new Date().toISOString()
    }).eq("campaign_id", campaignId());
  }

  async function loadCombatants() {
    var list = $("combatants-list");
    if (!configured) {
      list.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    loadEnemyRef();
    // Turn order is initiative desc, then created_at asc (added
    // earlier goes first on a tie), then id asc. This is the shared
    // ordering rule: kick_character in the database uses the same
    // order to pass the turn when a combatant is kicked out, so a
    // tied fighter is never skipped. Change one, change both.
    var res = await db.from("combatants").select("*").eq("campaign_id", campaignId()).order("initiative", { ascending: false }).order("created_at", { ascending: true }).order("id", { ascending: true });
    if (res.error) {
      list.innerHTML = '<p class="error">Could not load combatants.</p>';
      return;
    }
    combatants = res.data || [];
    var wasActive = battleActive;
    battleActive = combatants.length > 0;
    await loadBattleState();
    if (battleStateReady) {
      var idx = combatants.findIndex(function (c) { return c.id === battleState.current_combatant_id; });
      currentTurn = idx >= 0 ? idx : 0;
    } else if (currentTurn >= combatants.length) {
      currentTurn = 0;
    }
    renderCombatants();
    if (battleActive !== wasActive) {
      loadCurrentArea();
      // A fight starting flips the music to combat; when the last fighter
      // leaves, it goes back to the mood from before the fight, unless the
      // DM picked a different mood by hand during the fight.
      // Step 3: snapshot the fighters' HP when the battle starts, so
      // the write-back at the end can tell an unrelated edit from an
      // HP conflict. The snapshot clears when the battle ends.
      if (!wasActive && battleActive) {
        await snapshotBattleBaseline();
        // Only remember a pre-fight mood worth returning to. If the
        // mood is already combat (stuck from an earlier fight, or the
        // DM picked it), there is nothing to remember; the fight-end
        // fallback (or the manual pick, which wins explicitly below)
        // covers it.
        musicPreCombatMood = (musicMood === "combat") ? null : musicMood;
        setMusicMood("combat");
      } else if (wasActive && !battleActive) {
        battleBaseline = {};
        // The DM's manual pick wins outright (even if the pick is
        // combat itself). Otherwise go back to the mood from before
        // the fight, or opening if nothing was remembered.
        if (musicMoodManual) {
          setMusicMood(musicMoodManual);
        } else if (musicMood === "combat") {
          setMusicMood(deriveAutoMood());
        }
        musicPreCombatMood = null;
      }
    }
    applyBackground();
    updateMapView();
    // DM controls (v225): the green turn highlight fires here, once
    // the new battle state is in hand.
    maybeFlashTurn();
  }

  function renderCombatants() {
    var list = $("combatants-list");
    var roundEl = $("battle-round");
    if (roundEl) roundEl.textContent = combatants.length ? ("Round " + battleState.round) : "";
    if (!combatants.length) {
      list.innerHTML = '<p class="empty">No combatants yet. Add the fighters above.</p>';
      return;
    }
    list.innerHTML = combatants.map(function (c, i) {
      var isCurrent = i === currentTurn;
      // Combat state is DM-only to change (see the Security section of
      // PHASE-1-DESIGN.md): players see HP and the turn, the DM gets
      // the Damage, Heal, Place, and Remove buttons.
      var dm = isActingDm();
      var hpBtns = dm
        ? '<button type="button" class="hp-btn" data-mode="interact" data-combat-hp="-1" data-id="' + c.id + '">-</button>' +
          '<button type="button" class="hp-btn" data-mode="interact" data-combat-hp="1" data-id="' + c.id + '">+</button>' +
          '<input type="number" class="hp-amount" data-mode="interact" data-amount-id="' + c.id + '" placeholder="Amount" min="1" step="1">' +
          '<button type="button" class="hp-btn" data-mode="interact" data-combat-damage="' + c.id + '">Damage</button>' +
          '<button type="button" class="hp-btn" data-mode="interact" data-combat-heal="' + c.id + '">Heal</button>'
        : '';
      var actions = dm
        ? '<div class="actions">' +
          ((typeof c.grid_x !== "number" || typeof c.grid_y !== "number") && currentAreaMapUrl ? '<button type="button" class="small" data-mode="interact" data-combat-place="' + c.id + '">Place on map</button>' : '') +
          '<button type="button" class="small-danger" data-mode="interact" data-combat-delete="' + c.id + '">Remove</button>' +
          '</div>'
        : '';
      return '<div class="card combatant' + (isCurrent ? " current" : "") + '">' +
        '<p class="title">' + escapeHtml(c.name) + ' ' +
        '<span class="init">(Init ' + c.initiative + ')</span> ' +
        '<span class="init">Speed ' + combatantSpeed(c) + ' ft</span>' +
        (isCurrent ? ' <span class="turn-tag">Current turn</span>' : '') + '</p>' +
        '<div class="hp-row"><span>HP</span><span class="hp">' + c.hp + ' / ' + c.max_hp + '</span>' +
        hpBtns + '</div>' +
        (c.note ? '<p>' + escapeHtml(c.note) + '</p>' : '') +
        actions + '</div>';
    }).join("");
    document.querySelectorAll("[data-combat-hp]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        changeCombatantHp(btn.dataset.id, parseInt(btn.dataset.combatHp, 10));
      });
    });
    document.querySelectorAll("[data-combat-damage]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var input = document.querySelector('[data-amount-id="' + btn.dataset.combatDamage + '"]');
        var amt = input ? parseInt(input.value, 10) : NaN;
        if (!amt || amt <= 0) return;
        changeCombatantHp(btn.dataset.combatDamage, -amt);
      });
    });
    document.querySelectorAll("[data-combat-heal]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var input = document.querySelector('[data-amount-id="' + btn.dataset.combatHeal + '"]');
        var amt = input ? parseInt(input.value, 10) : NaN;
        if (!amt || amt <= 0) return;
        changeCombatantHp(btn.dataset.combatHeal, amt);
      });
    });
    document.querySelectorAll("[data-combat-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var id = btn.dataset.combatDelete;
        var target = combatants.find(function (x) { return x.id === id; });
        if (target && combatants.length === 1) {
          // Step 3: last fighter, so the battle ends. Write its HP
          // back first; if that cannot be resolved, the fighter stays.
          var ok = await writeBackSingle(target);
          if (!ok) return;
        }
        await combatRetry(function () { return db.from("combatants").delete().eq("campaign_id", campaignId()).eq("id", id); });
        loadCombatants();
      });
    });
    document.querySelectorAll("[data-combat-place]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        placeCombatantOnMap(btn.dataset.combatPlace);
      });
    });
    renderAreaTokens();
  }

  // Drop an unplaced fighter onto the area map at the centre of the first
  // empty square. The DM then drags the token to the exact spot.
  async function placeCombatantOnMap(id) {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // combat state is DM-only
    var c = combatants.find(function (cc) { return cc.id === id; });
    if (!c || !currentAreaMapUrl) return;
    var grid = areaGridFor(currentAreaMapUrl);
    var rows = areaGridRowsFor(currentAreaMapUrl);
    var taken = {};
    combatants.forEach(function (o) {
      if (typeof o.grid_x === "number" && typeof o.grid_y === "number") {
        taken[gridSquare(o.grid_x) + "," + gridSquare(o.grid_y)] = true;
      }
    });
    var sx = 0, sy = 0, found = false;
    for (var y = 0; y < rows && !found; y++) {
      for (var x = 0; x < grid && !found; x++) {
        if (!taken[x + "," + y]) { sx = x; sy = y; found = true; }
      }
    }
    var fx = sx * TOKEN_FINE + Math.floor(TOKEN_FINE / 2);
    var fy = sy * TOKEN_FINE + Math.floor(TOKEN_FINE / 2);
    var res = await combatRetry(function () { return db.from("combatants").update({ grid_x: fx, grid_y: fy }).eq("campaign_id", campaignId()).eq("id", id); });
    if (res.error) {
      appAlert("Could not place the token. Check the connection and try again.");
      return;
    }
    loadCombatants();
  }

  async function changeCombatantHp(id, delta) {
    if (!isActingDm()) return; // combat state is DM-only
    var res = await combatRetry(async function () {
      var c = combatants.find(function (x) { return x.id === id; });
      if (!c) return { error: null };
      var hp = c.hp + delta;
      if (hp < 0) hp = 0;
      if (hp > c.max_hp) hp = c.max_hp;
      return db.from("combatants").update({ hp: hp }).eq("campaign_id", campaignId()).eq("id", id);
    });
    if (res && res.error) appAlert(gateErrorMessage(res.error) || "Could not update HP. Check the connection and try again.");
    loadCombatants();
  }

  // ---------- Enemy reference and combatant auto-fill ----------
  // The enemy reference (enemy-reference.json, SRD 5.2.1 plus the DM's
  // homebrew entries under "custom") supplies standard stats so the DM
  // does not type them by hand. Typing a name fills HP, speed and the
  // initiative modifier, and initiative rolls itself for NPCs and
  // enemies. Player characters (Milo, Sylvie) fill HP only; they roll
  // their own initiative and the DM enters the result.
  var enemyRef = null;
  var lastAutofillName = "";

  async function loadEnemyRef() {
    if (enemyRef) return enemyRef;
    try {
      var res = await fetch(HUB_URL + "enemy-reference.json?t=" + Date.now());
      if (!res.ok) return null;
      enemyRef = await res.json();
      return enemyRef;
    } catch (e) { return null; }
  }

  function normCombatName(name) {
    return String(name || "").toLowerCase().trim().replace(/\s+\d+$/, "");
  }

  function findEnemy(name) {
    if (!enemyRef) return null;
    var n = normCombatName(name);
    if (!n) return null;
    var lists = [];
    if (enemyRef.enemies) lists = lists.concat(enemyRef.enemies);
    if (enemyRef.custom) lists = lists.concat(enemyRef.custom);
    for (var i = 0; i < lists.length; i++) {
      if (String(lists[i].name || "").toLowerCase() === n) return lists[i];
    }
    return null;
  }

  function findNpc(name) {
    var n = normCombatName(name);
    if (!n) return null;
    for (var i = 0; i < NPC_ROSTER.length; i++) {
      if (NPC_ROSTER[i].name.toLowerCase() === n) return NPC_ROSTER[i];
    }
    return null;
  }

  function findPlayerChar(name) {
    var n = normCombatName(name);
    if (!n) return null;
    var chars = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
    for (var i = 0; i < chars.length; i++) {
      var cn = String(chars[i].name || "").toLowerCase();
      if (!cn) continue;
      if (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) return chars[i];
      if (n === "sylvie" && chars[i].player === "angela") return chars[i];
    }
    return null;
  }

  // The same name match, but only when exactly one character matches.
  // Used when a combatant is created, so its character_id points at
  // one character and never at the wrong one of two same-named ones.
  function findPlayerCharUnique(name) {
    var n = normCombatName(name);
    if (!n) return null;
    var chars = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
    var match = null;
    for (var i = 0; i < chars.length; i++) {
      var cn = String(chars[i].name || "").toLowerCase();
      if (!cn) continue;
      var hit = (cn.indexOf(n) !== -1 || n.indexOf(cn.split(" ")[0]) !== -1) || (n === "sylvie" && chars[i].player === "angela");
      if (!hit) continue;
      if (match) return null;
      match = chars[i];
    }
    return match;
  }

  function rollD20() { return 1 + Math.floor(Math.random() * 20); }

  async function autofillCombatant() {
    var name = $("combatant-name").value.trim();
    if (!name) { lastAutofillName = ""; return; }
    var base = normCombatName(name);
    if (base === lastAutofillName) return;
    if (!Object.keys(charByPlayer).length) await loadCharacters();
    await loadEnemyRef();
    var enemy = findEnemy(name);
    if (enemy) {
      var eInit = (typeof enemy.init_mod === "number" ? enemy.init_mod : (enemy.dex_mod || 0));
      $("combatant-hp").value = enemy.hp;
      $("combatant-max-hp").value = enemy.hp;
      if (enemy.speed) $("combatant-speed").value = enemy.speed;
      $("combatant-init-mod").value = eInit;
      if (!$("combatant-initiative").value) $("combatant-initiative").value = rollD20() + eInit;
      $("combatant-side").value = "enemy";
      lastAutofillName = base;
      return;
    }
    var npc = findNpc(name);
    if (npc) {
      var rows = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; });
      var hp = npcMaxHp(npc, npcTargetLevel(rows));
      $("combatant-hp").value = hp;
      $("combatant-max-hp").value = hp;
      $("combatant-speed").value = "";
      $("combatant-init-mod").value = abilityMod(npc.dex);
      if (!$("combatant-initiative").value) $("combatant-initiative").value = rollD20() + abilityMod(npc.dex);
      $("combatant-side").value = "party";
      lastAutofillName = base;
      return;
    }
    var pc = findPlayerChar(name);
    if (pc) {
      $("combatant-hp").value = pc.hp;
      $("combatant-max-hp").value = pc.max_hp;
      $("combatant-speed").value = "";
      $("combatant-init-mod").value = abilityMod(pc.dex);
      $("combatant-side").value = "party";
      lastAutofillName = base;
      return;
    }
  }

  function rollInitiative() {
    var mod = numOrNull($("combatant-init-mod").value) || 0;
    $("combatant-initiative").value = rollD20() + mod;
  }

  async function addCombatant(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // combat state is DM-only
    var name = $("combatant-name").value.trim();
    if (!name) return;
    await autofillCombatant();
    var initVal = numOrNull($("combatant-initiative").value);
    var row = {
      campaign_id: campaignId(),
      name: name,
      initiative: (initVal === null ? 10 : initVal),
      hp: numOrNull($("combatant-hp").value) || 0,
      max_hp: numOrNull($("combatant-max-hp").value) || 1,
      speed: numOrNull($("combatant-speed").value),
      side: $("combatant-side").value,
      note: $("combatant-note").value.trim()
    };
    // DM controls (v225): link the combatant to its character by ID
    // when the name matches exactly one player character, so the turn
    // highlight matches by ID and two same-named characters never
    // collide. Enemies, NPCs, and ambiguous names leave it null.
    var pc = findPlayerCharUnique(name);
    if (pc) row.character_id = pc.id;
    var res = await combatRetry(function () { return db.from("combatants").insert(row); });
    if (res.error) {
      appAlert("Could not add the combatant. Check the connection and try again.");
      return;
    }
    $("combatant-name").value = "";
    $("combatant-note").value = "";
    lastAutofillName = "";
    loadCombatants();
  }

  async function nextTurn() {
    if (!isActingDm()) return; // combat state is DM-only
    if (!combatants.length) return;
    var startId = battleState.current_combatant_id;
    var startRound = battleState.round;
    var advance = async function () {
      // Recompute from the freshest loaded state each attempt, so a
      // 40P01 retry advances exactly once from the re-read turn.
      var idx = combatants.findIndex(function (c) { return c.id === battleState.current_combatant_id; });
      var cur = idx >= 0 ? idx : currentTurn;
      var next = (cur + 1) % combatants.length;
      if (next === 0) battleState.round += 1;
      currentTurn = next;
      battleState.current_combatant_id = combatants[currentTurn].id;
      return saveBattleState();
    };
    var res = await advance();
    if (res && res.error && res.error.code === "40P01") {
      await loadCombatants();
      // If the re-read shows the turn already moved past start, the
      // advance landed elsewhere; do not advance twice.
      if (battleState.current_combatant_id === startId && battleState.round === startRound) {
        res = await advance();
      }
    }
    if (res && res.error) appAlert(gateErrorMessage(res.error) || "Could not advance the turn. Check the connection and try again.");
    renderCombatants();
    // v231: the turn highlight fires here, not only when the tracker
    // reloads. nextTurn used to just re-render, so advancing the turn
    // never showed the "Your turn!" banner on the DM's own tab; the
    // other tabs only learned it through the live feed, which stays
    // silent. maybeFlashTurn is guarded by lastTurnKey, so a later
    // loadCombatants for the same turn does not flash twice.
    maybeFlashTurn();
  }

  // Clear Battle arms on the first tap and clears on the second, so
  // the DM still confirms but there is no native confirm() dialog.
  // The dialog was the bug (item 55): in headless and automated
  // browsers it is auto-dismissed and returns false, so the tap did
  // nothing at all except tick the haptic switch inside the button.
  // The inline two-tap confirm works everywhere. The arm resets
  // after 5 s.
  var clearBattleArmed = false;
  var clearBattleArmTimer = null;
  function setClearBattleLabel(text) {
    var btn = $("clear-battle-btn");
    if (!btn) return;
    // Setting textContent would destroy the v206 haptic overlay
    // label inside the button, so keep it and put it back.
    var hapticLabel = btn.querySelector("label.haptic-tick");
    btn.textContent = text;
    if (hapticLabel) btn.appendChild(hapticLabel);
  }
  async function clearBattle() {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // combat state is DM-only
    if (!combatants.length) return;
    if (!clearBattleArmed) {
      clearBattleArmed = true;
      setClearBattleLabel("Tap again to clear");
      if (clearBattleArmTimer) clearTimeout(clearBattleArmTimer);
      clearBattleArmTimer = setTimeout(function () {
        clearBattleArmed = false;
        setClearBattleLabel("Clear Battle");
      }, 5000);
      return;
    }
    clearBattleArmed = false;
    if (clearBattleArmTimer) { clearTimeout(clearBattleArmTimer); clearBattleArmTimer = null; }
    setClearBattleLabel("Clear Battle");
    // Step 3: write the fighters' HP back to their sheets first. If
    // a write-back cannot be resolved, the combatants stay put.
    var ok = await writeBackBattle();
    if (!ok) return;
    await combatRetry(function () { return db.from("combatants").delete().eq("campaign_id", campaignId()).neq("id", "00000000-0000-0000-0000-000000000000"); });
    currentTurn = 0;
    battleState = { round: 1, current_combatant_id: null };
    await combatRetry(function () { return saveBattleState(); });
    loadCombatants();
  }

  // ---------- Music ----------

  // Ambient music, synced across phones by mood only. Each phone plays its
  // own copy of the audio files from the site; only the "which mood" signal
  // travels through Supabase. The DM picks the mood by hand, the battle
  // tracker flips to combat when a fight starts and back when it ends.
  // MP3 only. Tracks live under assets/music/ and are added by Nathan;
  // until he adds them the lists are empty and the player shows that.
  var MUSIC_MOODS = [
    { id: "opening", label: "Opening", desc: "Before the story starts, setup time" },
    { id: "travel", label: "Travel", desc: "On the road north" },
    { id: "combat", label: "Combat", desc: "A fight is on" },
    { id: "dungeon", label: "Dungeon", desc: "Scary / underground" },
    { id: "town", label: "Town / Tavern", desc: "Riverton" },
    { id: "rest", label: "Rest / Camp", desc: "Campfire rest" }
  ];
  // Track lists per mood. A track is { file, title, gain }. Files are MP3s
  // under assets/music/. gain is a per-track loudness level; each track's
  // loudness was measured (ffmpeg loudnorm, integrated LUFS) and gain is set
  // so all tracks play at the same perceived level as the quietest track
  // (Old Creek Grove, -18.5 LUFS): a loud track gets a gain below 1, a
  // quiet one stays at 1. Measured: Voyages of the Valiant -13.4 LUFS,
  // To Crush Your Enemies -18.3 LUFS, Black Shadow -14.8 LUFS,
  // Magical Forest -14.8 LUFS, Old Creek Grove -18.5 LUFS,
  // The North Wind -14.3 LUFS, Trouble's Theme -15.8 LUFS,
  // Scholars of Mysterious Arts -17.7 LUFS, The Herd -27.3 LUFS.
  // Medieval Kitchen -14.8 LUFS, The Ascendancy Festival -19.6 LUFS,
  // Eldemmor's Market -16.5 LUFS, Lockwood -22.5 LUFS,
  // Blood Magic -19.9 LUFS, The House of Pleasures -16.3 LUFS,
  // Underworld -17.0 LUFS.
  // Louis -17.5 LUFS, Out of the Nest -16.4 LUFS, Oarsmarket -18.0 LUFS,
  // The Ogier -14.1 LUFS, March of the Heroes -14.7 LUFS,
  // Protecting Neverwinter -11.6 LUFS.
  // Trollocs -9.9 LUFS, The Valleys of Death -23.9 LUFS,
  // Emerald Spear -16.8 LUFS, Spiralling Down -22.9 LUFS.
  // Valleys of Death and Spiralling Down are quiet outliers; boosted to
  // a safe peak of -1.5 dBTP (1.64 and 1.48), landing about 1 dB below
  // the reference instead of fully matching, to avoid clipping.
  // The Herd is a quiet outlier; its true peak is -10.5 dBTP, so its gain
  // is boosted to 2.76 to match, peaking at -1.7 dBTP, no clipping.
  // Lockwood is also boosted (1.58, peak -1.4 dBTP) for the same reason.
  // Tracks only slightly quieter than the reference (Ascendancy Festival,
  // Blood Magic) stay at 1.0; the difference is barely noticeable.
  // Track sync: music_state also carries track (the file now playing) and
  // started_at (when it started). The first phone to start a track writes
  // both; the other phone follows that track at the right offset, so both
  // hear the same song together. A phone that is paused never follows on
  // its own; it joins the shared track when Play is tapped.
  // Add entries here when more files arrive.
  // Treblo batch 2026-11-25: The Gathering Light -15.6 LUFS, While You Settle In -14.4 LUFS, The Gathering of Heroes -14.3 LUFS, Riverton -14.5 LUFS, As They Settle In -14.1 LUFS, Dripping Through the Catacombs -14.2 LUFS, Oubliette Echoes -14.7 LUFS, Relentless -13.9 LUFS, Riverton Hearth -14.9 LUFS, The Damp Halls of Durnholm -14.4 LUFS, The Dungeon -14.2 LUFS, The Gatekeeper's Halls -15.3 LUFS, The Hearth of Riverton -17.0 LUFS, By the Fire in Riverton -17.9 LUFS, Riverton Celebration -13.8 LUFS, Riverton Revelry -13.8 LUFS, The Hearth at Riverton -13.4 LUFS, Town of Riverton -13.9 LUFS, Town of Riverton (Violin) -14.8 LUFS, A Moment's Rest on the Road -15.9 LUFS, By the Campfire -14.2 LUFS, Descent into the Forgotten Crypt -14.2 LUFS.
  // Incompetech batch 2026-12-06: Midnight Tale -17.5 LUFS, Summer Day -14.5 LUFS, Cattails -12.3 LUFS, Dreamer -19.3 LUFS, Evening -13.4 LUFS, Morning -18.1 LUFS, Royal Coupling -11.9 LUFS, Adventures in Adventureland -13.1 LUFS, Call to Adventure -12.5 LUFS, Journey To Ascend -10.9 LUFS, On My Way -12.4 LUFS, Windswept -16.2 LUFS, Enchanted Valley -17.6 LUFS, Monkeys Spinning Monkeys -17.2 LUFS, Rainbows -15.2 LUFS, Quasi Motion -10.1 LUFS.
  // Incompetech batch 2 2026-12-06: Second Coming - no percussion -13.3 LUFS, Procession of the King -23.8 LUFS, Mighty and Meek -15.6 LUFS, Americana -16.9 LUFS, Immersed -21.6 LUFS, The Parting -18.3 LUFS, Memory Lane -16.7 LUFS, Overture -27.3 LUFS, Ranz des Vaches -13.5 LUFS, Prelude in C - BWV 846 -15.1 LUFS, The Path of the Goblin King -22.7 LUFS, Enchanted Journey -18.3 LUFS, Old Road -16.5 LUFS, Cello Suite #1 in G - Prelude -15.5 LUFS, Pennsylvania Rose -19.0 LUFS, Galway -14.7 LUFS, Fiddles McGinty -10.8 LUFS, Village Consort -9.3 LUFS, Thatched Villagers -12.4 LUFS, Master of the Feast -15.8 LUFS, Lord of the Land -24.1 LUFS, Ave Marimba -14.7 LUFS, Volatile Reaction -7.9 LUFS, Egmont Overture Finale -9.3 LUFS, Oppressive Gloom -17.3 LUFS, Dream Culture -17.3 LUFS, Movement Proposition -11.7 LUFS.
  // Incompetech batch 3 2026-12-06: Thaxted (Holst) -15.7 LUFS, Fanfare for Space -12.3 LUFS, Dark Star -12.5 LUFS, At Launch -16.7 LUFS, Virtutes Instrumenti -16.2 LUFS, The Snow Queen -17.6 LUFS, Bathed in the Light -16.4 LUFS, Gymnopedie No. 1 -20.0 LUFS, Gymnopedie No. 2 -20.0 LUFS, Longing and Concern -18.0 LUFS, Stoic Morning -20.9 LUFS, Reunited -11.8 LUFS, Danse Morialta -13.4 LUFS, Serene -17.2 LUFS, Stoneworld Battle -21.3 LUFS, Mistake the Getaway -12.8 LUFS, Chase -18.6 LUFS.
  var MUSIC_TRACKS = {
    opening: [
      { file: "assets/music/opening-voyages-of-the-valiant.mp3", title: "Voyages of the Valiant", gain: 0.55 },
      { file: "assets/music/opening-louis.mp3", title: "Louis", gain: 0.89 },
      { file: "assets/music/opening-out-of-the-nest.mp3", title: "Out of the Nest", gain: 0.78 },

      { file: "assets/music/opening-the-gathering-light.mp3", title: "The Gathering Light", gain: 0.72 },
      { file: "assets/music/opening-while-you-settle-in.mp3", title: "While You Settle In", gain: 0.63 },
      { file: "assets/music/opening-the-gathering-of-heroes.mp3", title: "The Gathering of Heroes", gain: 0.62 },
      { file: "assets/music/opening-brawl-at-the-castle-gates-the-inn-at-dawn.mp3", title: "Brawl at the Castle Gates - The Inn at Dawn", gain: 0.6 },

      { file: "assets/music/opening-royal-coupling.mp3", title: "Royal Coupling", gain: 0.47 },
      { file: "assets/music/opening-adventures-in-adventureland.mp3", title: "Adventures in Adventureland", gain: 0.54 },
      { file: "assets/music/opening-call-to-adventure.mp3", title: "Call to Adventure", gain: 0.5 },

      { file: "assets/music/opening-second-coming-no-percussion.mp3", title: "Second Coming - no percussion", gain: 0.55 },
      { file: "assets/music/opening-procession-of-the-king.mp3", title: "Procession of the King", gain: 1.83 },
      { file: "assets/music/opening-mighty-and-meek.mp3", title: "Mighty and Meek", gain: 0.71 },
      { file: "assets/music/opening-americana.mp3", title: "Americana", gain: 0.83 },

      { file: "assets/music/opening-thaxted.mp3", title: "Thaxted (Holst)", gain: 0.72 },
      { file: "assets/music/opening-fanfare-for-space.mp3", title: "Fanfare for Space", gain: 0.49 },
      { file: "assets/music/opening-dark-star.mp3", title: "Dark Star", gain: 0.5 },
      { file: "assets/music/opening-at-launch.mp3", title: "At Launch", gain: 0.81 },
      { file: "assets/music/opening-virtutes-instrumenti.mp3", title: "Virtutes Instrumenti", gain: 0.77 },
      { file: "assets/music/opening-the-snow-queen.mp3", title: "The Snow Queen", gain: 0.85 },
      { file: "assets/music/opening-bathed-in-the-light.mp3", title: "Bathed in the Light", gain: 0.78 },
    ],
    travel: [
      { file: "assets/music/travel-the-north-wind.mp3", title: "The North Wind", gain: 0.62 },
      { file: "assets/music/travel-troubles-theme.mp3", title: "Trouble's Theme", gain: 0.73 },
      { file: "assets/music/travel-scholars-of-mysterious-arts.mp3", title: "Scholars of Mysterious Arts", gain: 0.91 },
      { file: "assets/music/travel-the-herd.mp3", title: "The Herd", gain: 2.76 },
      { file: "assets/music/travel-the-valleys-of-death.mp3", title: "The Valleys of Death", gain: 1.64 },
      { file: "assets/music/travel-emerald-spear.mp3", title: "Emerald Spear", gain: 0.83 },

      { file: "assets/music/travel-the-road-goes-ever-on.mp3", title: "The Road Goes Ever On", gain: 0.61 },
      { file: "assets/music/travel-the-road-goes-ever-on-north-by-foot.mp3", title: "The Road Goes Ever On (North by Foot)", gain: 0.61 },
      { file: "assets/music/travel-pine-forests-in-the-morning-sun.mp3", title: "Pine Forests in the Morning Sun", gain: 0.63 },
      { file: "assets/music/travel-brawl-at-the-castle-gates-walking-road-music.mp3", title: "Brawl at the Castle Gates - Walking Road Music", gain: 0.77 },

      { file: "assets/music/travel-journey-to-ascend.mp3", title: "Journey To Ascend", gain: 0.42 },
      { file: "assets/music/travel-on-my-way.mp3", title: "On My Way", gain: 0.49 },
      { file: "assets/music/travel-windswept.mp3", title: "Windswept", gain: 0.77 },
      { file: "assets/music/travel-enchanted-valley.mp3", title: "Enchanted Valley", gain: 0.85 },

      { file: "assets/music/travel-the-path-of-the-goblin-king.mp3", title: "The Path of the Goblin King", gain: 0.85 },
      { file: "assets/music/travel-enchanted-journey.mp3", title: "Enchanted Journey", gain: 0.83 },
      { file: "assets/music/travel-old-road.mp3", title: "Old Road", gain: 0.8 },
      { file: "assets/music/travel-cello-suite-1-in-g-prelude.mp3", title: "Cello Suite #1 in G - Prelude", gain: 0.71 },
      { file: "assets/music/travel-pennsylvania-rose.mp3", title: "Pennsylvania Rose", gain: 1.0 },
    ],
    combat: [
      { file: "assets/music/combat-to-crush-your-enemies.mp3", title: "To Crush Your Enemies", gain: 0.98 },
      { file: "assets/music/combat-black-shadow.mp3", title: "Black Shadow", gain: 0.66 },
      { file: "assets/music/combat-march-of-the-heroes.mp3", title: "March of the Heroes", gain: 0.65 },
      { file: "assets/music/combat-protecting-neverwinter.mp3", title: "Protecting Neverwinter", gain: 0.45 },
      { file: "assets/music/combat-trollocs.mp3", title: "Trollocs", gain: 0.37 },

      { file: "assets/music/combat-riverton.mp3", title: "Riverton", gain: 0.63 },
      { file: "assets/music/combat-battle-against-unrivaled-combatants.mp3", title: "Battle Against Unrivaled Combatants", gain: 0.62 },
      { file: "assets/music/combat-the-skirmish-in-the-keep.mp3", title: "The Skirmish in the Keep", gain: 0.58 },
      { file: "assets/music/combat-the-siege-of-night-battle-at-the-gates.mp3", title: "The Siege of Night - Battle at the Gates", gain: 0.59 },
      { file: "assets/music/combat-the-siege-of-night-siege-of-the-undead.mp3", title: "The Siege of Night - Siege of the Undead", gain: 0.63 },
      { file: "assets/music/combat-the-siege-of-night-shadows-over-the-erdtree.mp3", title: "The Siege of Night - Shadows over the Erdtree", gain: 0.64 },
      { file: "assets/music/combat-brawl-at-the-castle-gates-trial-of-the-undead-sentinels.mp3", title: "Brawl at the Castle Gates - Trial of the Undead Sentinels", gain: 0.89 },
      { file: "assets/music/combat-brawl-at-the-castle-gates-danger-lurks-on-the-path.mp3", title: "Brawl at the Castle Gates - Danger Lurks on the Path", gain: 0.59 },
      { file: "assets/music/combat-brawl-at-the-castle-gates-the-tipsy-tankard.mp3", title: "Brawl at the Castle Gates - The Tipsy Tankard", gain: 0.62 },
      { file: "assets/music/combat-brawl-at-the-castle-gates-the-endless-path.mp3", title: "Brawl at the Castle Gates - The Endless Path", gain: 0.71 },

      { file: "assets/music/combat-quasi-motion.mp3", title: "Quasi Motion", gain: 0.38 },

      { file: "assets/music/combat-volatile-reaction.mp3", title: "Volatile Reaction", gain: 0.3 },
      { file: "assets/music/combat-egmont-overture-finale.mp3", title: "Egmont Overture Finale", gain: 0.35 },

      { file: "assets/music/combat-stoneworld-battle.mp3", title: "Stoneworld Battle", gain: 0.84 },
      { file: "assets/music/combat-mistake-the-getaway.mp3", title: "Mistake the Getaway", gain: 0.52 },
      { file: "assets/music/combat-chase.mp3", title: "Chase", gain: 1.0 },
    ],
    dungeon: [
      { file: "assets/music/dungeon-blood-magic.mp3", title: "Blood Magic", gain: 1.0 },
      { file: "assets/music/dungeon-the-house-of-pleasures.mp3", title: "The House of Pleasures", gain: 0.78 },
      { file: "assets/music/dungeon-underworld.mp3", title: "Underworld", gain: 0.85 },
      { file: "assets/music/dungeon-spiralling-down.mp3", title: "Spiralling Down", gain: 1.48 },

      { file: "assets/music/dungeon-as-they-settle-in.mp3", title: "As They Settle In", gain: 0.6 },
      { file: "assets/music/dungeon-dripping-through-the-catacombs.mp3", title: "Dripping Through the Catacombs", gain: 0.61 },
      { file: "assets/music/dungeon-oubliette-echoes.mp3", title: "Oubliette Echoes", gain: 0.64 },
      { file: "assets/music/dungeon-relentless.mp3", title: "Relentless", gain: 0.59 },
      { file: "assets/music/dungeon-riverton-hearth.mp3", title: "Riverton Hearth", gain: 0.66 },
      { file: "assets/music/dungeon-the-damp-halls-of-durnholm.mp3", title: "The Damp Halls of Durnholm", gain: 0.63 },
      { file: "assets/music/dungeon-the-dungeon.mp3", title: "The Dungeon", gain: 0.61 },
      { file: "assets/music/dungeon-the-gatekeepers-halls.mp3", title: "The Gatekeeper's Halls", gain: 0.69 },
      { file: "assets/music/dungeon-the-hearth-of-riverton.mp3", title: "The Hearth of Riverton", gain: 0.84 },
      { file: "assets/music/dungeon-the-siege-of-night-desolate-battlefield.mp3", title: "The Siege of Night - Desolate Battlefield", gain: 0.63 },
      { file: "assets/music/dungeon-the-siege-of-night-the-witch.mp3", title: "The Siege of Night - The Witch", gain: 0.61 },
      { file: "assets/music/dungeon-the-siege-of-night-ominous-presence.mp3", title: "The Siege of Night - Ominous Presence", gain: 0.65 },
      { file: "assets/music/dungeon-brawl-at-the-castle-gates-gather-round-the-table.mp3", title: "Brawl at the Castle Gates - Gather Round the Table", gain: 0.6 },

      { file: "assets/music/dungeon-oppressive-gloom.mp3", title: "Oppressive Gloom", gain: 0.87 },
      { file: "assets/music/dungeon-dream-culture.mp3", title: "Dream Culture", gain: 0.87 },
      { file: "assets/music/dungeon-movement-proposition.mp3", title: "Movement Proposition", gain: 0.46 },
    ],
    town: [
      { file: "assets/music/town-medieval-kitchen.mp3", title: "Medieval Kitchen", gain: 0.65 },
      { file: "assets/music/town-the-ascendancy-festival.mp3", title: "The Ascendancy Festival", gain: 1.0 },
      { file: "assets/music/town-eldemmors-market.mp3", title: "Eldemmor's Market", gain: 0.8 },
      { file: "assets/music/town-lockwood.mp3", title: "Lockwood", gain: 1.58 },
      { file: "assets/music/town-oarsmarket.mp3", title: "Oarsmarket", gain: 0.95 },
      { file: "assets/music/town-the-ogier.mp3", title: "The Ogier", gain: 0.61 },

      { file: "assets/music/town-by-the-fire-in-riverton.mp3", title: "By the Fire in Riverton", gain: 0.93 },
      { file: "assets/music/town-riverton-celebration.mp3", title: "Riverton Celebration", gain: 0.58 },
      { file: "assets/music/town-riverton-revelry.mp3", title: "Riverton Revelry", gain: 0.59 },
      { file: "assets/music/town-the-hearth-at-riverton.mp3", title: "The Hearth at Riverton", gain: 0.56 },
      { file: "assets/music/town-town-of-riverton.mp3", title: "Town of Riverton", gain: 0.59 },
      { file: "assets/music/town-town-of-riverton-alt.mp3", title: "Town of Riverton (Violin)", gain: 0.65 },
      { file: "assets/music/town-brawl-at-the-castle-gates-the-deepest-dungeons.mp3", title: "Brawl at the Castle Gates - The Deepest Dungeons", gain: 0.59 },

      { file: "assets/music/town-monkeys-spinning-monkeys.mp3", title: "Monkeys Spinning Monkeys", gain: 0.87 },
      { file: "assets/music/town-rainbows.mp3", title: "Rainbows", gain: 0.68 },

      { file: "assets/music/town-galway.mp3", title: "Galway", gain: 0.64 },
      { file: "assets/music/town-fiddles-mcginty.mp3", title: "Fiddles McGinty", gain: 0.41 },
      { file: "assets/music/town-village-consort.mp3", title: "Village Consort", gain: 0.35 },
      { file: "assets/music/town-thatched-villagers.mp3", title: "Thatched Villagers", gain: 0.5 },
      { file: "assets/music/town-master-of-the-feast.mp3", title: "Master of the Feast", gain: 0.73 },
      { file: "assets/music/town-lord-of-the-land.mp3", title: "Lord of the Land", gain: 1.08 },
      { file: "assets/music/town-ave-marimba.mp3", title: "Ave Marimba", gain: 0.65 },
    ],
    rest: [
      { file: "assets/music/rest-magical-forest.mp3", title: "Magical Forest", gain: 0.66 },
      { file: "assets/music/rest-old-creek-grove.mp3", title: "Old Creek Grove", gain: 1.0 },

      { file: "assets/music/rest-a-moments-rest-on-the-road.mp3", title: "A Moment's Rest on the Road", gain: 0.74 },
      { file: "assets/music/rest-by-the-campfire.mp3", title: "By the Campfire", gain: 0.61 },
      { file: "assets/music/rest-descent-into-the-forgotten-crypt.mp3", title: "Descent into the Forgotten Crypt", gain: 0.61 },

      { file: "assets/music/rest-midnight-tale.mp3", title: "Midnight Tale", gain: 0.86 },
      { file: "assets/music/rest-summer-day.mp3", title: "Summer Day", gain: 0.63 },
      { file: "assets/music/rest-cattails.mp3", title: "Cattails", gain: 0.49 },
      { file: "assets/music/rest-dreamer.mp3", title: "Dreamer", gain: 1.0 },
      { file: "assets/music/rest-evening.mp3", title: "Evening", gain: 0.56 },
      { file: "assets/music/rest-morning.mp3", title: "Morning", gain: 0.95 },

      { file: "assets/music/rest-immersed.mp3", title: "Immersed", gain: 1.14 },
      { file: "assets/music/rest-the-parting.mp3", title: "The Parting", gain: 0.85 },
      { file: "assets/music/rest-memory-lane.mp3", title: "Memory Lane", gain: 0.82 },
      { file: "assets/music/rest-overture.mp3", title: "Overture", gain: 1.62 },
      { file: "assets/music/rest-ranz-des-vaches.mp3", title: "Ranz des Vaches", gain: 0.56 },
      { file: "assets/music/rest-prelude-in-c-bwv-846.mp3", title: "Prelude in C - BWV 846", gain: 0.68 },

      { file: "assets/music/rest-gymnopedie-no-1.mp3", title: "Gymnopedie No. 1", gain: 1.0 },
      { file: "assets/music/rest-gymnopedie-no-2.mp3", title: "Gymnopedie No. 2", gain: 1.0 },
      { file: "assets/music/rest-longing-and-concern.mp3", title: "Longing and Concern", gain: 0.85 },
      { file: "assets/music/rest-stoic-morning.mp3", title: "Stoic Morning", gain: 1.09 },
      { file: "assets/music/rest-reunited.mp3", title: "Reunited", gain: 0.46 },
      { file: "assets/music/rest-danse-morialta.mp3", title: "Danse Morialta", gain: 0.56 },
      { file: "assets/music/rest-serene.mp3", title: "Serene", gain: 0.85 },
    ]
  };
  var MUSIC_FADE_MS = 4000;
  var musicMood = "opening";
  // DM mode override: the music pop-out's mode selector lets the DM
  // pick a mood by hand instead of the automatic one. null means Auto:
  // the mood follows the automatic logic (a battle flips it to combat,
  // and it returns to the mood from before the fight when the fight
  // ends). A picked mood is per-device and clears when the campaign
  // is switched. A fight still flips to combat while a pick is active,
  // and the pick comes back when the fight ends.
  var musicMoodManual = null;
  try {
    var savedManual = localStorage.getItem("hub-music-manual-mood");
    if (savedManual && MUSIC_TRACKS.hasOwnProperty(savedManual)) musicMoodManual = savedManual;
  } catch (e) { /* storage unavailable: defaults to Auto */ }
  var musicReady = false;
  var musicPlaying = false;
  var musicVolume = 0.7;
  var musicQueue = [];
  var musicQueuePos = 0;
  var musicAudioA = null;
  var musicAudioB = null;
  var musicActive = "A";
  var musicCurrentTitle = "";
  var musicCurrentGain = 1;
  var musicLastFile = "";
  var musicAdvancing = false;
  var musicPreCombatMood = null;
  // Shared track sync: the music_state row names the track currently
  // playing and when it started, so both phones play the same song
  // together instead of each shuffling its own track within the mood.
  // musicSharedTrack / musicSharedStartedAt are the latest values from
  // the row; musicCurrentFile is the file this phone is playing now.
  // Pause is per-device only (the Music tab says so too): pausing
  // here writes nothing shared, and this phone never pauses because
  // the other phone paused. The row's `playing` flag is retired —
  // nothing reads or writes it for pause sync any more.
  var musicSharedTrack = null;
  var musicSharedStartedAt = null;
  var musicCurrentFile = "";
  try {
    var mv = parseFloat(localStorage.getItem("hub-music-volume"));
    if (!isNaN(mv) && mv >= 0 && mv <= 1) musicVolume = mv;
  } catch (e) { /* storage unavailable: defaults stand */ }

  // Songs turned off in the Music tab, kept on this device. The shuffle
  // never picks them, and a shared track the other phone picked is
  // skipped too, so a turned-off song never plays on this device.
  // There is no shared place to keep the list: music_state has no
  // spare column and no DDL access exists, so each phone keeps its
  // own list and the two phones can disagree.
  var musicDisabled = [];
  try {
    var savedDisabled = JSON.parse(localStorage.getItem("hub-music-disabled") || "[]");
    if (Array.isArray(savedDisabled)) musicDisabled = savedDisabled.filter(function (f) { return typeof f === "string"; });
  } catch (e) { musicDisabled = []; }
  function musicIsDisabled(file) { return musicDisabled.indexOf(file) !== -1; }
  function musicSetDisabled(file, off) {
    var i = musicDisabled.indexOf(file);
    if (off && i === -1) musicDisabled.push(file);
    if (!off && i !== -1) musicDisabled.splice(i, 1);
    try { localStorage.setItem("hub-music-disabled", JSON.stringify(musicDisabled)); } catch (e) { /* ignore */ }
  }

  // Web Audio volume: iPhone ignores an audio element's `volume`
  // property entirely, so the slider cannot change it that way. Routing
  // each element through its own GainNode does control it, because the
  // gain is applied inside the audio graph. The elements themselves stay
  // at full volume and the GainNode does all the levelling (slider,
  // crossfade, per-track gain). The files are same-origin, so there is no
  // CORS problem. If Web Audio is unavailable the helpers below fall back
  // to the element volume, which works on desktop.
  var musicAudioCtx = null;
  var musicGainA = null;
  var musicGainB = null;
  function musicGainForEl(el) {
    if (!el) return null;
    if (el === musicAudioA) return musicGainA;
    if (el === musicAudioB) return musicGainB;
    return null;
  }
  function musicSetElVolume(el, v) {
    if (!el) return;
    var g = musicGainForEl(el);
    var val = Math.max(0, Math.min(1, v));
    if (g) {
      try { g.gain.value = val; } catch (e) {}
    } else {
      try { el.volume = val; } catch (e) {}
    }
  }
  function musicGetElVolume(el) {
    if (!el) return 0;
    var g = musicGainForEl(el);
    if (g) {
      try { return g.gain.value; } catch (e) { return 0; }
    }
    try { return el.volume; } catch (e) { return 0; }
  }
  // Audio session: on iOS, Web Audio is muted by the silent switch and
  // the AudioContext is suspended in the background unless the page opts
  // into the playback audio session. Setting navigator.audioSession.type
  // to "playback" on the first user gesture (and re-asserting it when a
  // track starts) is the sanctioned web way to ask iOS to treat this as
  // music playback. It is version-dependent and is known to fail in
  // standalone home-screen apps on some iOS versions, so it is a try, not
  // a guarantee. The v59 plain-element handoff is removed: starting
  // playback after the page is already hidden does not work reliably.
  function musicSetAudioSession() {
    try {
      if (navigator.audioSession) navigator.audioSession.type = "playback";
    } catch (e) { /* unsupported browser, ignore */ }
  }
  function musicMoodLabel(id) {
    var m = MUSIC_MOODS.find(function (x) { return x.id === id; });
    return m ? m.label : id;
  }
  // Perceptual volume: the slider feels even across its travel, with
  // finer control at the quiet end, and it never reaches silence. The
  // floor is the quietest the slider goes; Mute and Pause are for
  // turning the sound off, not the slider.
  function musicSliderGain() {
    var v = Math.max(0, Math.min(1, musicVolume));
    return 0.05 + 0.95 * v * v;
  }
  function musicEffectiveVolume() {
    return musicSliderGain();
  }
  function musicTargetVolume() {
    return Math.max(0, Math.min(1, musicEffectiveVolume() * musicCurrentGain));
  }
  // Media Session (lock screen / Control Center): wire Play and Pause to
  // the same functions as the hub buttons, so a pause from the lock
  // screen is a real pause (musicPlaying false) and the auto-resume
  // below does not fight it. Also shows the track title on the lock
  // screen. Set once when the audio elements are created.
  function musicSetupMediaSession() {
    try {
      if (!("mediaSession" in navigator)) return;
      navigator.mediaSession.setActionHandler("play", function () { musicStart(); });
      navigator.mediaSession.setActionHandler("pause", function () { musicPause(); });
      navigator.mediaSession.setActionHandler("previoustrack", function () { musicAdvance(); });
      navigator.mediaSession.setActionHandler("nexttrack", function () { musicAdvance(); });
    } catch (e) { /* unsupported, ignore */ }
  }
  function musicUpdateMediaSession() {
    try {
      if (!("mediaSession" in navigator) || !("MediaMetadata" in window)) return;
      navigator.mediaSession.metadata = new MediaMetadata({
        title: musicCurrentTitle || musicMoodLabel(musicMood),
        artist: "The Quest Table",
        album: musicMoodLabel(musicMood)
      });
    } catch (e) { /* ignore */ }
  }
  // Resume after an interruption (another app playing audio, such as a
  // voice note, pauses this page's audio). After an interruption the
  // AudioContext stays suspended and the element stays paused, so neither
  // comes back on its own. Keep trying to resume the context and restart
  // the element. Both calls are safe to attempt while another app still
  // holds the session: they fail silently and the watchdog retries.
  // The context resume is attempted even when the element is already
  // playing, because a playing element through a suspended context is
  // silent, and the sound only returns once the context is running.
  // Only runs when musicPlaying is true, so a deliberate pause (hub
  // button or lock screen) is never resumed.
  function musicResumeIfInterrupted() {
    if (!musicPlaying) return;
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el) return;
    if (musicAudioCtx && musicAudioCtx.state !== "running") {
      try {
        var rp = musicAudioCtx.resume();
        if (rp && rp.catch) rp.catch(function () {});
      } catch (e) {}
    }
    if (el.paused) {
      var p = el.play();
      if (p && p.catch) p.catch(function () {});
    }
  }
  function musicEnsureAudio() {
    if (!musicAudioA) {
      musicAudioA = new Audio();
      musicAudioA.preload = "auto";
      musicAudioB = new Audio();
      musicAudioB.preload = "auto";
      musicAudioA.addEventListener("ended", musicOnTrackEnded);
      musicAudioB.addEventListener("ended", musicOnTrackEnded);
      musicAudioA.addEventListener("timeupdate", musicMaybeAdvance);
      musicAudioB.addEventListener("timeupdate", musicMaybeAdvance);
      // Route each element through its own GainNode so the volume can be
      // controlled on iPhone, which ignores the element volume. One
      // MediaElementSource per element, created once here. If Web Audio
      // is unavailable, the volume helpers fall back to the element
      // volume and the elements play at their own level.
      try {
        var AC = window.AudioContext || window.webkitAudioContext;
        if (AC) {
          musicAudioCtx = new AC();
          musicAudioCtx.addEventListener("statechange", function () {
            musicResumeIfInterrupted();
          });
          var srcA = musicAudioCtx.createMediaElementSource(musicAudioA);
          var srcB = musicAudioCtx.createMediaElementSource(musicAudioB);
          musicGainA = musicAudioCtx.createGain();
          musicGainB = musicAudioCtx.createGain();
          srcA.connect(musicGainA);
          srcB.connect(musicGainB);
          musicGainA.connect(musicAudioCtx.destination);
          musicGainB.connect(musicAudioCtx.destination);
        }
      } catch (e) {
        musicAudioCtx = null;
        musicGainA = null;
        musicGainB = null;
      }
      // Volumes are set only when the elements are created. Setting them
      // here on every track change used to cut the playing track to 0
      // before its fade-out ran; the crossfade handles the handover now.
      // When a GainNode is doing the levelling the element itself stays
      // at full volume; when there is no GainNode the helper sets the
      // element volume instead.
      musicSetElVolume(musicAudioA, musicTargetVolume());
      musicSetElVolume(musicAudioB, 0);
      musicSetupMediaSession();
      // Watchdog: if the music should be playing but the element is
      // paused (interrupted by another app's audio), resume it once the
      // context is running again. Runs every few seconds as a safety net
      // for interruptions whose statechange does not fire.
      setInterval(musicResumeIfInterrupted, 3000);
      // Resume on return. After an interruption, iOS will not let a
      // timer wake the audio session back up on its own: it needs a user
      // action. So also try whenever the page becomes visible again
      // (switching back to Safari) and whenever the window gets focus.
      // The pointerdown listener that was here is gone: it fired on the
      // Play button tap itself and fought the button's own toggle, so
      // after an interruption a tap resumed the track and the click
      // then paused it again, and the music would not start.
      document.addEventListener("visibilitychange", function () {
        if (!document.hidden) { musicResumeIfInterrupted(); musicResyncTick(); }
      });
      window.addEventListener("focus", function () { musicResumeIfInterrupted(); musicResyncTick(); });
    }
    return musicActive === "A" ? musicAudioA : musicAudioB;
  }
  function musicOtherEl() {
    return musicActive === "A" ? musicAudioB : musicAudioA;
  }
  // A fade-in re-reads the live target volume on every tick, so dragging
  // the volume slider mid-fade is honoured instead of being overwritten by
  // the target from when the fade started. A fade-out always heads to 0
  // and pauses the element at the end; a fade-in never pauses, even if
  // the user mutes mid-fade (it just plays silently).
  // v259: one fade timer per audio element, stored on the element.
  // A new fade on an element cancels the old one, so a fade-out left
  // over from a previous track can never finish after the element was
  // reused for a new track and pause it. The two elements take turns,
  // and a four-second fade outlives a rapid track change.
  function musicClearFade(el) {
    if (!el) return;
    if (el._musicFadeTimer) {
      clearInterval(el._musicFadeTimer);
      el._musicFadeTimer = null;
    }
  }
  function musicFade(el, to, ms) {
    if (!el) return;
    musicClearFade(el);
    var from = musicGetElVolume(el);
    var steps = Math.max(1, Math.round(ms / 50));
    var i = 0;
    var isFadeOut = (to === 0);
    var timer = setInterval(function () {
      i++;
      var target = isFadeOut ? 0 : musicTargetVolume();
      musicSetElVolume(el, from + (target - from) * (i / steps));
      if (i >= steps) {
        clearInterval(timer);
        if (el._musicFadeTimer === timer) el._musicFadeTimer = null;
        musicSetElVolume(el, target);
        // v259: only pause if this element is still the inactive one.
        // If it was reused for a new track mid-fade, pausing it here
        // would silence the new track. The timer clear above is the
        // main guard; this is the belt and braces for any fade that
        // runs to completion after a reuse without a new fade.
        if (isFadeOut) {
          var activeEl = musicActive === "A" ? musicAudioA : musicAudioB;
          if (el !== activeEl) { try { el.pause(); } catch (e) {} }
        }
      }
    }, 50);
    el._musicFadeTimer = timer;
  }
  function musicShuffleQueue(mood) {
    var tracks = MUSIC_TRACKS[mood] || [];
    // Turned-off songs never enter the queue, so the shuffle never
    // picks them. If every track in the mood is off, the queue is
    // empty and the next pick returns null (nothing to play).
    var idx = tracks.map(function (_, i) { return i; }).filter(function (i) { return !musicIsDisabled(tracks[i].file); });
    for (var i = idx.length - 1; i > 0; i--) {
      var j = Math.floor(Math.random() * (i + 1));
      var t = idx[i]; idx[i] = idx[j]; idx[j] = t;
    }
    // Never play the same track twice in a row across a reshuffle: if the
    // new queue would open with the track that just played, swap it with
    // the next one. A one-track list just replays (the only exception).
    if (idx.length > 1 && musicLastFile && tracks[idx[0]] && tracks[idx[0]].file === musicLastFile) {
      var tmp = idx[0]; idx[0] = idx[1]; idx[1] = tmp;
    }
    musicQueue = idx;
    musicQueuePos = 0;
  }
  function musicNextTrack() {
    var tracks = MUSIC_TRACKS[musicMood] || [];
    if (!tracks.length) return null;
    // Skip any turned-off track still sitting in an older queue, so a
    // song turned off mid-mood never plays. Reshuffles filter them
    // out up front; this is the safety net for a queue built before
    // the song was turned off.
    for (;;) {
      if (!musicQueue.length || musicQueuePos >= musicQueue.length) {
        musicShuffleQueue(musicMood);
        if (!musicQueue.length) return null;
      }
      var track = tracks[musicQueue[musicQueuePos]];
      musicQueuePos++;
      if (!musicIsDisabled(track.file)) {
        musicLastFile = track.file;
        return track;
      }
    }
  }
  // Share the track this phone just started, so the other phone follows
  // it instead of shuffling its own. Fire and forget; the Realtime
  // update carries it to the other phone, and this phone ignores its
  // own write because the shared track then matches what it is playing.
  async function musicWriteTrackState(track) {
    if (!musicReady || !track) return;
    var now = new Date().toISOString();
    musicSharedTrack = track.file;
    musicSharedStartedAt = Date.parse(now);
    try {
      await db.from("music_state").update({ track: track.file, started_at: now, updated_at: now }).eq("campaign_id", campaignId()).eq("id", musicMainRowId());
    } catch (e) { /* offline: the other phone just picks its own track */ }
  }
  // Which phone this is, for the music-start notification (Milo is
  // Nathan's phone, Sylvie is Angela's). Read from the roller dropdown,
  // which the hub already sets per device.
  function musicDeviceName() {
    var roller = null;
    try {
      var sel = $("dice-roller");
      if (sel && sel.value) roller = sel.value;
    } catch (e) {}
    if (!roller) {
      try { roller = window.localStorage.getItem("hub-dice-roller"); } catch (e) {}
    }
    return roller || null;
  }
  // Pause is per-device: it used to write playing:false to the shared
  // music_state row, and the other phone paused on seeing it (Realtime
  // loadMusicState and the 15s resync tick both paused when the flag
  // was false). That is gone now — there is no shared pause flag, so
  // pausing here silences only this phone. The shared track and mood
  // are still shared: Play rejoins the shared track at its offset.
  // Join the track the other phone already started, at the right offset
  // so both phones hear the same song together. Returns true when it
  // started a follow. A phone that is paused never follows on its own;
  // it only follows when it is already playing or when Play is tapped.
  function musicFollowShared(cut) {
    if (!musicSharedTrack || !musicSharedStartedAt) return false;
    // The other phone picked a song this phone has turned off: do not
    // follow it. The caller then picks from this phone's own queue,
    // which skips turned-off songs, and shares that pick instead.
    if (musicIsDisabled(musicSharedTrack)) return false;
    if (musicSharedTrack === musicCurrentFile) return false;
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var track = null;
    for (var i = 0; i < tracks.length; i++) if (tracks[i].file === musicSharedTrack) track = tracks[i];
    if (!track) return false; // the shared track is from another mood
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0) offset = 0;
    if (offset > 600) return false; // stale: the track is long over
    musicPlayTrack(track, offset, true, cut);
    return true;
  }
  // Nathan's switch rule: switching campaigns while music is playing
  // treats it like a pause and resyncs to wherever the music is playing
  // in that campaign. Always join the shared track at its offset, even
  // when it is the same file this phone is already playing (re-seek to
  // the shared position) and even when the offset is old: the seek in
  // musicPlayTrack starts from 0 when the offset is past the track's
  // length, so it is the same song at least.
  function musicForceFollowShared() {
    if (!musicSharedTrack || !musicSharedStartedAt) return false;
    if (musicIsDisabled(musicSharedTrack)) return false;
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var track = null;
    for (var i = 0; i < tracks.length; i++) if (tracks[i].file === musicSharedTrack) track = tracks[i];
    if (!track) return false; // the shared track is from another mood
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0) offset = 0;
    musicPlayTrack(track, offset, true);
    return true;
  }
  // Skip vote: no one person can skip a song for the group on their
  // own, but if more than half of the real players vote to skip, the
  // track advances. The voting pool is the real players only (Nathan
  // and Angela, as Milo and Sylvie); the DM-run companions do not
  // vote. Votes live in a second music_state row (id 2) so both
  // phones see the same count: track names the song the votes apply
  // to, and started_by holds the voter names as a JSON list. A vote
  // for a song that already ended is ignored, so votes reset whenever
  // the track changes. Tapping again removes your vote.
  // The skip voting pool is this campaign's real players (their
  // character short names). The couples campaign keeps Milo and
  // Sylvie; a new campaign uses its own players' names. The DM-run
  // companions do not vote.
  function musicSkipVoters() {
    if (campaignId() === COUPLES_CAMPAIGN_ID) return ["Milo", "Sylvie"];
    var names = (charPlayers || []).filter(function (p) { return !isNpcPlayer(p.player); }).map(function (p) {
      var c = charByPlayer[p.player];
      return shortCharName(c && c.name ? c.name : p.label);
    });
    return names.length ? names : ["Milo", "Sylvie"];
  }
  var musicSkipVotes = [];
  var musicSkipTrack = null;
  var musicSkipVoter = null;

  // Which real player is using this phone. The push label names the
  // phone's owner (like detectDeviceRoller); the roller is the
  // fallback. Companions and the DM are not real players, so a vote
  // under one of those names does not count toward the skip.
  async function musicVoterName() {
    if (musicSkipVoter) return musicSkipVoter;
    // The vote pool and my own vote label come from this campaign's
    // characters. The music panel can open before the Characters tab
    // ever loaded, so load them here when nothing is cached yet; a
    // solo campaign otherwise falls back to Milo and Sylvie and the
    // one player's vote never counts.
    if (!Object.keys(charByPlayer).length) await loadCharacters();
    var voter = null;
    // My own character's name is the most reliable vote label.
    var myChar = charByPlayer[myPlayerKey()];
    if (!myChar && currentUser) {
      // Same ownership rule as the guess: the stored key can be
      // missing or stale when it was guessed from the email, so
      // fall back to the character this account owns in this
      // campaign. Without this the vote falls through to the dice
      // roller name (Milo, from the couples campaign) and does not
      // count toward this campaign's pool.
      var keys = Object.keys(charByPlayer);
      for (var i = 0; i < keys.length; i++) {
        var c = charByPlayer[keys[i]];
        if (c && c.user_id === currentUser.id) { myChar = c; break; }
      }
    }
    if (myChar) voter = shortCharName(myChar.name);
    if (!voter) {
      try {
        if (typeof pushRegistration !== "undefined" && pushRegistration) {
          var sub = await pushRegistration.pushManager.getSubscription();
          if (sub) {
            var res = await db.from("push_subscriptions").select("label").eq("campaign_id", campaignId()).eq("endpoint", sub.endpoint).limit(1);
            if (res.data && res.data.length) {
              var label = String(res.data[0].label || "").toLowerCase();
              if (campaignId() === COUPLES_CAMPAIGN_ID) {
                if (label.indexOf("nathan") !== -1) voter = "Milo";
                else if (label.indexOf("angela") !== -1) voter = "Sylvie";
              }
            }
          }
        }
      } catch (e) {}
    }
    if (!voter) {
      var roller = musicDeviceName();
      if (roller) voter = roller;
    }
    musicSkipVoter = voter || "Someone";
    return musicSkipVoter;
  }

  function musicSkipCount() {
    var seen = {};
    var n = 0;
    var voters = musicSkipVoters();
    musicSkipVotes.forEach(function (v) {
      if (voters.indexOf(v) !== -1 && !seen[v]) { seen[v] = true; n++; }
    });
    return n;
  }

  function musicUpdateSkipButton() {
    var btn = document.querySelector("[data-music-skip]");
    if (!btn) return;
    var n = musicSkipCount();
    var voted = musicSkipVoter && musicSkipVotes.indexOf(musicSkipVoter) !== -1;
    btn.textContent = (voted ? "Voted" : "Vote to skip") + " (" + n + "/" + musicSkipVoters().length + ")";
    btn.classList.toggle("voted", !!voted);
  }

  // v259: read the shared skip votes without acting on them. The
  // claim retry in musicCheckSkip needs a fresh read that does not
  // re-enter the check.
  async function musicReadSkipVotes() {
    await musicVoterName();
    try {
      var res = await db.from("music_state").select("track, started_by").eq("campaign_id", campaignId()).eq("id", musicSkipRowId()).single();
      if (res.error || !res.data) { musicSkipVotes = []; musicSkipTrack = null; }
      else {
        var track = res.data.track || null;
        var voters = [];
        try {
          var parsed = JSON.parse(res.data.started_by || "[]");
          if (Array.isArray(parsed)) voters = parsed.filter(function (v) { return typeof v === "string"; });
        } catch (e) {}
        // Votes only apply to the song they were cast for. A stored
        // vote for a song that already ended is stale and ignored.
        var current = musicCurrentFile || musicSharedTrack;
        if (track && current && track !== current) { musicSkipVotes = []; musicSkipTrack = null; }
        else { musicSkipVotes = voters; musicSkipTrack = track; }
      }
    } catch (e) { musicSkipVotes = []; musicSkipTrack = null; }
    musicUpdateSkipButton();
  }

  async function musicLoadSkipVotes() {
    await musicReadSkipVotes();
    musicCheckSkip();
  }

  async function musicWriteSkipVotes(voters, track) {
    try {
      var now = new Date().toISOString();
      await db.from("music_state").upsert(
        { id: musicSkipRowId(), campaign_id: campaignId(), mood: "skip-votes", track: track, started_by: JSON.stringify(voters), playing: false, updated_at: now },
        { onConflict: "id" }
      );
    } catch (e) { /* offline: the vote is lost until the next refresh */ }
  }

  // v259: claim the skip advance. The clear is a conditional write
  // that only succeeds when the stored votes still match the votes
  // this phone saw, so two phones racing on the same majority cannot
  // both advance: the first write wins, the second finds the votes
  // already cleared (0 rows) and loses. No new SQL: this is the same
  // music_state update the app already does, with one extra filter.
  // Returns true when this phone won the claim. A lost claim is not
  // an error: the votes stay until a claim succeeds, so a later poll
  // retries the skip instead of stranding it.
  async function musicClaimSkip(track, voters) {
    try {
      var now = new Date().toISOString();
      var res = await db.from("music_state").update(
        { track: track, started_by: "[]", updated_at: now }
      ).eq("campaign_id", campaignId()).eq("id", musicSkipRowId()).eq("started_by", JSON.stringify(voters));
      return !!(res.data && res.data.length);
    } catch (e) { return false; }
  }

  // v259: after losing the skip claim, the winning phone advances and
  // shares the new track. Follow it promptly instead of waiting up to
  // 15 seconds for the next resync tick. Only a phone that is actually
  // playing follows; a paused phone stays paused.
  function musicFollowAfterSkipLoss() {
    if (!musicPlaying) return;
    setTimeout(async function () {
      if (!musicPlaying) return;
      try { await musicRefreshShared(); } catch (e) {}
      if (musicPlaying && musicSharedTrack && musicSharedTrack !== musicCurrentFile) musicFollowShared();
    }, 2000);
  }

  async function musicToggleSkipVote() {
    var voter = await musicVoterName();
    var track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    // Re-read first, so a vote the other phone just cast is not lost.
    await musicLoadSkipVotes();
    // The re-read may have flushed a pending skip, so the track may
    // have moved on. Re-read it before casting the vote.
    track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    if (musicSkipTrack !== track) { musicSkipVotes = []; musicSkipTrack = track; }
    var i = musicSkipVotes.indexOf(voter);
    if (i !== -1) musicSkipVotes.splice(i, 1);
    else musicSkipVotes.push(voter);
    musicUpdateSkipButton();
    await musicWriteSkipVotes(musicSkipVotes, track);
    await musicLoadSkipVotes();
  }

  async function musicCheckSkip() {
    if (!musicReady) return;
    var track = musicCurrentFile || musicSharedTrack;
    if (!track) return;
    if (musicSkipTrack !== track) return;
    // A majority skips: more than half the voters. One player in a
    // solo campaign skips on their own, and two of three skip without
    // waiting on the third. (This used to need every voter, so a
    // single vote in a two-player campaign did nothing.)
    if (musicSkipCount() * 2 <= musicSkipVoters().length) return;
    // v259: claim the advance, so only one phone moves on. The
    // conditional clear in musicClaimSkip is the claim: the first
    // phone to write wins, the second finds the votes already cleared
    // and loses. The advance picks the next track from the shuffle,
    // which skips turned-off songs. Only a phone that is actually
    // playing advances the track; a paused phone just clears the
    // votes and lets the playing phone move on.
    var won = await musicClaimSkip(track, musicSkipVotes.slice());
    if (!won) {
      // Lost the claim. Either the other phone already claimed and
      // cleared, or a vote landed after this phone's read (so the
      // stored votes no longer match what it saw). Re-read once: if
      // the votes are gone the other phone won and this phone just
      // follows; if the majority still holds with fresh votes, try
      // the claim once more with those.
      await musicReadSkipVotes();
      track = musicCurrentFile || musicSharedTrack;
      if (!track || musicSkipTrack !== track || musicSkipCount() * 2 <= musicSkipVoters().length) {
        musicSkipVotes = [];
        musicSkipTrack = null;
        musicUpdateSkipButton();
        musicFollowAfterSkipLoss();
        return;
      }
      won = await musicClaimSkip(track, musicSkipVotes.slice());
      if (!won) {
        musicSkipVotes = [];
        musicSkipTrack = null;
        musicUpdateSkipButton();
        musicFollowAfterSkipLoss();
        return;
      }
    }
    musicSkipVotes = [];
    musicSkipTrack = null;
    musicUpdateSkipButton();
    if (musicPlaying) musicAdvance();
  }

  // Move to the next track: follow the shared one if the other phone
  // already moved on, otherwise pick the next track ourselves (which
  // shares it). Used by the natural advance paths and mood changes.
  function musicAdvance() {
    if (musicFollowShared()) return;
    var track = musicNextTrack();
    if (track) musicPlayTrack(track);
  }
  function musicPlayTrack(track, startAtSec, isFollow, cut) {
    if (!track) return;
    musicEnsureAudio();
    musicSetAudioSession();
    // The AudioContext must be resumed from a user gesture, or it stays
    // suspended and nothing is heard. Play is that gesture; resuming an
    // already-running context is a no-op. Resume from any non-running
    // state, not just "suspended": after an interruption iOS leaves the
    // context "interrupted", and skipping the resume there leaves the
    // track playing silently even when Play is tapped.
    try {
      if (musicAudioCtx && musicAudioCtx.state !== "running") {
        var rp = musicAudioCtx.resume();
        if (rp && rp.catch) rp.catch(function () {});
      }
    } catch (e) {}
    var next = musicOtherEl();
    var cur = musicActive === "A" ? musicAudioA : musicAudioB;
    // v259: a fade-out left over from the previous track on this
    // element must not survive into the new track. The fade-in below
    // clears it in the crossfade path, but the cut path starts no fade
    // on next, so clear it here up front.
    musicClearFade(next);
    next.src = track.file;
    musicSetElVolume(next, 0);
    musicCurrentTitle = track.title || track.file;
    musicUpdateMediaSession();
    musicCurrentGain = (typeof track.gain === "number" && track.gain > 0) ? track.gain : 1;
    musicCurrentFile = track.file;
    musicAdvancing = false;
    if (!isFollow) musicWriteTrackState(track);
    var doPlay = function () {
      var p = next.play();
      if (p && p.catch) p.catch(function () {
        // A rejected play must not leave the button lying: it already
        // flipped to Pause while nothing is heard. Drop back to paused
        // and forget the file, so tapping Play again rejoins the shared
        // track instead of skipping to a different song.
        musicPlaying = false;
        musicCurrentFile = "";
        musicUpdateUI();
      });
      if (cut) {
        // A resume correction, not a track change: the track this
        // phone just started was stale, so cut it at once instead
        // of fading it out over the right one for four seconds.
        musicSetElVolume(next, musicTargetVolume());
        // v259: clear any fade still running on the outgoing element
        // before pausing it, or a leftover fade-in would keep setting
        // its volume back up after the cut.
        if (cur) { musicClearFade(cur); musicSetElVolume(cur, 0); try { cur.pause(); } catch (e) {} }
      } else {
        musicFade(next, musicTargetVolume(), MUSIC_FADE_MS);
        musicFade(cur, 0, MUSIC_FADE_MS);
      }
      musicActive = musicActive === "A" ? "B" : "A";
      musicUpdateUI();
    };
    if (typeof startAtSec === "number" && startAtSec > 0) {
      // Seek to the shared offset once the metadata is in, so this phone
      // joins the song where the other phone already is. Play starts
      // immediately, inside the tap gesture, and the seek follows:
      // gating play on the metadata left iOS playing silently, with the
      // button already flipped to Pause.
      var onMeta = function () {
        next.removeEventListener("loadedmetadata", onMeta);
        if (next.duration && startAtSec < next.duration) {
          try { next.currentTime = startAtSec; } catch (e) {}
        }
      };
      next.addEventListener("loadedmetadata", onMeta);
      if (next.readyState >= 1) onMeta();
    }
    doPlay();
  }
  // Start the next track a little before the current one ends, so the
  // outgoing track fades out while the incoming one fades in and there is
  // no silence gap and no hard cut. The ended event below is the fallback
  // for tracks too short to pre-roll or if the timer is missed.
  function musicMaybeAdvance() {
    if (!musicPlaying || musicAdvancing) return;
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el || !el.duration || isNaN(el.duration)) return;
    if (el.duration - el.currentTime <= MUSIC_FADE_MS / 1000 + 0.5) {
      musicAdvancing = true;
      musicAdvance();
    }
  }
  function musicOnTrackEnded(ev) {
    var el = (ev && (ev.target || ev.currentTarget)) || null;
    var activeEl = musicActive === "A" ? musicAudioA : musicAudioB;
    if (el && el !== activeEl) return; // the fading-out element ended; ignore it
    if (!musicPlaying) return;
    musicAdvance();
  }
  // Read the shared row fresh from the server, so a phone that was paused
  // or asleep rejoins the track the other phone is actually on, not the
  // one it last heard about over Realtime (which may have dropped while
  // the phone was paused). Updates the mood and the shared track, and
  // reshuffles the queue if the mood changed.
  async function musicRefreshShared() {
    try {
      var res = await db.from("music_state").select("mood, track, started_at").eq("campaign_id", campaignId()).eq("id", musicMainRowId()).single();
      if (res.error || !res.data) return;
      var mood = res.data.mood;
      if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
      if (mood !== musicMood) {
        musicMood = mood;
        musicShuffleQueue(mood);
        applyBackground();
      }
      musicSharedTrack = res.data.track || null;
      musicSharedStartedAt = res.data.started_at ? Date.parse(res.data.started_at) : null;
    } catch (e) { /* offline: fall back to the cached shared track */ }
  }
  // Pull a drifting phone back to the shared song: if the other phone
  // moved to a different song, join it; if it is the same song but this
  // phone's position is more than a few seconds off the shared spot,
  // seek to the shared spot. Pause is per-device, so a paused other
  // phone never pauses this one: there is no shared pause flag to read.
  // Runs on the 15s tick and whenever the page comes back into view, so
  // a phone that missed a Realtime update (sleep, background tab) does
  // not sit a whole song behind the other phone. A paused phone only
  // refreshes the shared track below (no pause or play), so its cache
  // is fresh when Play is tapped instead of still naming the track it
  // paused on while the other phone moved on.
  async function musicResyncTick() {
    if (!musicReady || musicAdvancing) return;
    try { await musicRefreshShared(); } catch (e) { return; }
    if (!musicPlaying) return;
    if (!musicSharedTrack || !musicSharedStartedAt) return;
    if (musicSharedTrack !== musicCurrentFile) { musicFollowShared(); return; }
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (!el || !el.duration || isNaN(el.duration)) return;
    var offset = (Date.now() - musicSharedStartedAt) / 1000;
    if (offset < 0 || offset >= el.duration) return;
    if (Math.abs(el.currentTime - offset) > 5) {
      try { el.currentTime = offset; } catch (e) {}
    }
  }
  // After a track start, check that this phone is actually making
  // sound (v258). If the phone claims to be playing but the active
  // element is paused, or the AudioContext never got running, the
  // button is lying: drop back to paused honestly so the next Play
  // tap retries cleanly instead of sitting on "Pause" with no sound.
  // Runs once, shortly after the start, so a normal startup (play()
  // still resolving, context still resuming) is not mistaken for a
  // failure. The watchdog keeps retrying a resume in the background;
  // this only corrects the flag when the sound is genuinely absent.
  function musicVerifyAudible() {
    setTimeout(function () {
      if (!musicPlaying) return;
      var el = musicActive === "A" ? musicAudioA : musicAudioB;
      var ctxSilent = !!(musicAudioCtx && musicAudioCtx.state !== "running");
      var elPaused = !el || el.paused;
      if (!elPaused && !ctxSilent) return;
      // One revival attempt first: resume the context and re-play the
      // element, in case the startup was just slow.
      try {
        if (musicAudioCtx && musicAudioCtx.state !== "running") {
          var rp = musicAudioCtx.resume();
          if (rp && rp.catch) rp.catch(function () {});
        }
      } catch (e) {}
      if (el && el.paused) {
        var p = el.play();
        if (p && p.catch) p.catch(function () {});
      }
      setTimeout(function () {
        if (!musicPlaying) return;
        var el2 = musicActive === "A" ? musicAudioA : musicAudioB;
        var stillSilent = !el2 || el2.paused || !!(musicAudioCtx && musicAudioCtx.state !== "running");
        if (stillSilent) {
          musicPlaying = false;
          musicCurrentFile = "";
          musicUpdateUI();
        }
      }, 1200);
    }, 1200);
  }
  async function musicStart() {
    musicSetAudioSession();
    // v234: start the SFX context from this same tap, so effect sounds
    // can play later from a poll. Fire and forget: the resume inside
    // sfxUnlock runs synchronously in this gesture, before any await.
    var sfxP = sfxUnlock();
    if (sfxP && sfxP.catch) sfxP.catch(function () {});
    // Unlock audio synchronously inside this tap (the user gesture)
    // and await the resume, so the AudioContext is actually running
    // before any track starts (v258). A fire-and-forget resume can
    // leave play() running into a still suspended context, which
    // plays silently with the button already flipped to Pause. After
    // an interruption iOS leaves the context "interrupted", not
    // "suspended", so resume from any non-running state. The race
    // caps the wait so a hung resume cannot block the Play tap.
    musicEnsureAudio();
    // v259: unlock the media element itself inside this tap, before
    // any await. The fresh read below is a network fetch that can
    // outlast the tap gesture on iOS, so a play() issued after it can
    // be rejected even though the AudioContext was resumed in the tap.
    // Starting the element here (at volume 0, so nothing is heard)
    // unlocks it within the gesture; the correct track is chosen after
    // the fresh read and takes over this same element with a fade, so
    // the previous campaign's song never sounds. This is NOT the old
    // cached-track-first start (v258): nothing is chosen or shared
    // here, the element is only unlocked. If it has no source yet
    // (fresh page load), the cached shared track is used as the unlock
    // vehicle only; its src is replaced by the correct track below.
    // The two return paths below that start no track pause the unlock
    // element again, so it never sits playing silently.
    var unlockEl = musicOtherEl();
    if (!unlockEl.src && musicSharedTrack) unlockEl.src = musicSharedTrack;
    musicSetElVolume(unlockEl, 0);
    try {
      var up = unlockEl.play();
      if (up && up.catch) up.catch(function () {});
    } catch (e) {}
    try {
      if (musicAudioCtx && musicAudioCtx.state !== "running") {
        await Promise.race([
          musicAudioCtx.resume(),
          new Promise(function (res) { setTimeout(res, 700); })
        ]);
      }
    } catch (e) { /* resume failed: the play below may still work, and the verify step drops back honestly if it does not */ }
    // Fresh-read the CURRENT campaign's shared state before choosing
    // any track (v258). The cached values can still describe the
    // previous campaign after a pause + switch (they only update when
    // loadMusicState's read lands), and starting the cached track
    // first rejoins the wrong campaign's song. Read first, then join
    // this campaign's track at its shared position. The context was
    // already resumed in the tap above, so the play() after this
    // fetch still produces sound. A paused phone stays paused on a
    // switch and only plays when Play is tapped; this is that tap.
    try { await musicRefreshShared(); } catch (e) { /* offline: fall back to the cached shared track */ }
    musicPlaying = true;
    if (musicSharedTrack) {
      var sharedOffset = musicSharedStartedAt ? (Date.now() - musicSharedStartedAt) / 1000 : 0;
      if (sharedOffset > 600) {
        // Shared clock is stale: no live track can be 10 minutes in
        // (hub tracks run about 2-4 minutes), so the other phone is
        // not mid-song on it — restart the shared track from the top
        // with a fresh clock instead of joining a dead offset.
        var shared = null;
        var sharedList = MUSIC_TRACKS[musicMood] || [];
        for (var si = 0; si < sharedList.length; si++) if (sharedList[si].file === musicSharedTrack) shared = sharedList[si];
        if (shared && !musicIsDisabled(musicSharedTrack)) {
          musicPlayTrack(shared, 0, false, true);
          musicUpdateUI();
          musicVerifyAudible();
          return;
        }
        // Shared track turned off here: fall through to pick this
        // phone's own next track below.
      } else if (musicFollowShared(true)) {
        musicUpdateUI();
        musicVerifyAudible();
        return;
      }
    }
    var track = musicNextTrack();
    if (!track) {
      musicPlaying = false;
      // v259: no track to take over the unlock element, so pause it
      // again rather than leaving it playing silently at 0.
      try { unlockEl.pause(); } catch (e) {}
      musicUpdateUI();
      return;
    }
    musicPlayTrack(track);
    musicVerifyAudible();
  }
  function musicPause() {
    musicPlaying = false;
    // Pause is local only: it writes nothing to the shared row, so the
    // other phone keeps playing. Forget which file this phone was on,
    // so tapping Play again rejoins the shared track where the other
    // phone is, instead of starting a different track.
    musicCurrentFile = "";
    if (musicAudioA) musicAudioA.pause();
    if (musicAudioB) musicAudioB.pause();
    musicUpdateUI();
  }
  function musicToggle() {
    if (musicPlaying) musicPause();
    else musicStart();
  }
  function musicSetVolume(v) {
    musicVolume = Math.max(0, Math.min(1, v));
    try { localStorage.setItem("hub-music-volume", String(musicVolume)); } catch (e) { /* ignore */ }
    var el = musicActive === "A" ? musicAudioA : musicAudioB;
    if (el) musicSetElVolume(el, musicTargetVolume());
    musicUpdateUI();
  }
  async function loadMusicState(forceFollow) {
    var res = await db.from("music_state").select("mood, track, started_at").eq("campaign_id", campaignId()).eq("id", musicMainRowId()).single();
    if (res.error || !res.data) {
      // No row for this campaign yet (a new campaign has none): create
      // it with the Opening mood, so the shared mood has somewhere to
      // live. The id is a per-campaign integer (see campaignIntId).
      var ins = await db.from("music_state").insert({ id: musicMainRowId(), campaign_id: campaignId(), mood: "opening", track: null, started_at: null, started_by: null, playing: false, updated_at: new Date().toISOString() }).select("mood, track, started_at").single();
      if (ins.error || !ins.data) return; // table not there yet (SQL not run): local mood only
      res = ins;
    }
    var mood = res.data.mood;
    if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
    var changed = mood !== musicMood;
    musicMood = mood;
    musicReady = true;
    // Remember the shared track so Play and advances can follow it.
    musicSharedTrack = res.data.track || null;
    musicSharedStartedAt = res.data.started_at ? Date.parse(res.data.started_at) : null;
    if (musicPlaying) {
      // Pause is per-device: a paused other phone never pauses this
      // one, so there is no shared-playing check here any more.
      if (changed) musicShuffleQueue(musicMood);
      if (forceFollow) {
        // Nathan's switch rule: switching campaigns while music is
        // playing treats it like a pause and resyncs to wherever the
        // music is playing in that campaign. Join the shared track
        // at its offset even when it is the same file (re-seek) and
        // even when the offset is old. If that cannot join, fall
        // through to the normal advance below.
        if (!musicForceFollowShared()) musicAdvance();
      } else if (changed) {
        musicAdvance();
      } else {
        // Same mood, but the other phone moved to a new track: follow it.
        musicFollowShared();
      }
    }
    musicUpdateUI();
    musicLoadSkipVotes();
    applyBackground();
  }
  async function setMusicMood(mood) {
    if (!MUSIC_TRACKS.hasOwnProperty(mood)) return;
    var changed = mood !== musicMood;
    musicMood = mood;
    applyBackground();
    if (changed) musicShuffleQueue(mood);
    musicUpdateUI();
    if (musicReady) {
      await db.from("music_state").update({ mood: mood, updated_at: new Date().toISOString() }).eq("campaign_id", campaignId()).eq("id", musicMainRowId());
    }
    if (changed && musicPlaying) {
      musicAdvance();
    }
  }
  // Auto means "follow the live state right now": a fight forces
  // combat; otherwise go back to the mood from before the last fight,
  // or the DM's manual pick if one is set, or opening as the last
  // fallback. (v228: Auto re-derives the mood on tap instead of just
  // clearing the pick and waiting for the next automatic change,
  // which left a stuck combat mood stuck.)
  // Music Auto from logs (v271): keyword-classify the newest board
  // log entries. Recency-weighted, needs a clear winner (score >= 2
  // and strictly ahead) so one stray word cannot flap the mood.
  var musicLogMood = null;
  var MUSIC_LOG_KEYWORDS = {
    town: ["town", "village", "tavern", "inn", "innkeeper", "market", "shop", "merchant", "blacksmith", "mayor", "street", "square", "festival", "guild", "ale", "barmaid", "stable"],
    dungeon: ["dungeon", "cave", "cavern", "crypt", "tomb", "ruins", "underground", "tunnel", "chamber", "corridor", "vault", "catacombs", "mine", "sewer", "lair", "trap", "sarcophagus"],
    travel: ["road", "trail", "journey", "travel", "forest", "mountain", "river", "bridge", "wilderness", "path", "horse", "wagon", "sail", "ship", "desert", "snow", "coast", "valley"],
    // v312: bare "rest" is gone on purpose. It matched "like the rest"
    // (meaning "the others") in a wine-room narration and flipped the
    // whole table to the camp background while the party stood in
    // Gnomengarde. "long rest" / "short rest" still count as resting.
    rest: ["campfire", "camp", "sleep", "slept", "night watch", "dawn", "breakfast", "recover", "long rest", "short rest", "bedroll", "tent"],
    // v308: "attack" and "kill" are gone from this list on purpose.
    // The matcher is a bare-word regex, so "attacks" never matched in
    // the first place; the hits it did catch were backstory and quest
    // orders ("it tried to attack you", "find it and kill it"), which
    // flipped the mood to combat while nobody was fighting. A real
    // fight already forces combat through battleActive, so these two
    // words were noise, not signal.
    combat: ["battle", "fight", "enemy", "ambush", "initiative", "sword", "arrow", "damage", "wound", "goblin", "dragon", "monster", "charge"],
    opening: ["adventure begins", "quest begins", "our story", "once upon"]
  };
  // Music Auto feed (v308): the mood reads the newest DM narration
  // from BOTH the board and the AI chat, merged newest-first. Before
  // v308 only board posts fed it, and the board query excludes
  // "[AI chat]" rows, so a whole session played in the AI chat left
  // the mood (and the background) stuck. Eligibility mirrors the
  // auto-log rules: Rick's narration counts, board or AI chat;
  // [Decision] and scene posts count whoever wrote them; player
  // questions, plain player posts, and AI-chat posts by anyone
  // other than Rick do not.
  var autoMoodBoardRows = [];
  var autoMoodAiRows = [];
  function autoMoodRow(m) {
    if (!m || !m.body) return null;
    var parsed = parseMoodTag(String(m.body));
    var mood = parsed.mood;
    var body = parsed.text;
    if (body.indexOf(AI_CHAT_PREFIX) === 0) {
      if (m.author !== "Rick") return null;
      body = body.slice(AI_CHAT_PREFIX.length);
    } else if (/^\[Question\]/.test(body)) {
      return null;
    } else if (/^\[(Decision|start of scene|end of scene)\]/.test(body)) {
      // A decision / scene marker counts whoever posted it.
    } else if (m.author !== "Rick") {
      return null;
    }
    return { body: body, created_at: m.created_at, mood: mood };
  }
  function maybeAutoMoodFromAll() {
    var rows = autoMoodBoardRows.concat(autoMoodAiRows)
      .sort(function (a, b) { return new Date(b.created_at) - new Date(a.created_at); })
      .slice(0, 8);
    // A mood tag on the newest narration wins outright: the DM picked
    // it for the scene, so there is nothing to guess. Keywords below
    // are only the fallback for untagged posts.
    if (rows.length && rows[0].mood) {
      var tagged = rows[0].mood;
      musicLogMood = tagged;
      if (!musicMoodManual && typeof battleActive !== "undefined" && !battleActive && tagged !== musicMood && canControlMusic()) setMusicMood(tagged);
      return;
    }
    maybeAutoMoodFromLogs(rows);
  }
  function classifyLogMoodScores(rows) {
    var scores = {};
    (rows || []).forEach(function (m, i) {
      var body = " " + String((m && m.body) || m || "").toLowerCase() + " ";
      var weight = i < 2 ? 3 : (i < 5 ? 2 : 1);
      Object.keys(MUSIC_LOG_KEYWORDS).forEach(function (mood) {
        MUSIC_LOG_KEYWORDS[mood].forEach(function (kw) {
          var re = new RegExp("\\b" + kw.replace(/ /g, "\\s+") + "\\b", "g");
          var hits = (body.match(re) || []).length;
          if (hits) scores[mood] = (scores[mood] || 0) + hits * weight;
        });
      });
    });
    var best = null, bestScore = 0, second = 0;
    Object.keys(scores).forEach(function (mood) {
      if (scores[mood] > bestScore) { second = bestScore; bestScore = scores[mood]; best = mood; }
      else if (scores[mood] > second) second = scores[mood];
    });
    return { mood: (best && bestScore >= 2 && bestScore > second) ? best : null, score: bestScore, second: second };
  }
  function classifyLogMood(rows) {
    // Newest entry wins outright only when it is clear on its own:
    // at least two keyword hits (score >= 6 at weight 3). One stray
    // word — "like the rest" flipping Gnomengarde to camp, v312 —
    // must never flip the mood on its own.
    if (rows && rows.length > 1) {
      var newest = classifyLogMoodScores([rows[0]]);
      if (newest.mood && newest.score >= 6) return newest.mood;
    }
    return classifyLogMoodScores(rows).mood;
  }
  function maybeAutoMoodFromLogs(rows) {
    var mood = classifyLogMood(rows);
    if (mood) musicLogMood = mood;
    if (!mood || musicMoodManual) return;
    if (typeof battleActive !== "undefined" && battleActive) return;
    if (mood === musicMood) return;
    // Only DM/owner/host writes the shared mood; players follow music_state.
    if (!canControlMusic()) return;
    setMusicMood(mood);
  }
  function deriveAutoMood() {
    if (typeof battleActive !== "undefined" && battleActive) return "combat";
    if (musicMoodManual) return musicMoodManual;
    if (musicLogMood) return musicLogMood;
    if (musicPreCombatMood) return musicPreCombatMood;
    return "opening";
  }
  // DM mode selector in the music pop-out: pick a mood by hand, or
  // Auto to hand control back to the automatic logic. A picked mood
  // switches the shared mood now, so both phones hear it. Auto clears
  // the pick and re-derives the mood from the live state right now
  // (fight -> combat, else the mood from before the last fight, else
  // opening), so a mood stuck on combat does not stay stuck.
  function musicSetManualMood(value) {
    if (value === "auto") {
      // v229: clear the pick BEFORE deriving, or deriveAutoMood sees
      // the old manual pick and returns it (a hand-picked "combat"
      // made Auto a no-op and the mood stayed stuck on combat).
      musicMoodManual = null;
      try { localStorage.removeItem("hub-music-manual-mood"); } catch (e) {}
      var target = deriveAutoMood();
      setMusicMood(target);
      loadMessages(); // re-derive from newest logs
      loadAiChat(); // and from the AI chat too (v308)
      return;
    }
    if (!MUSIC_TRACKS.hasOwnProperty(value)) return;
    musicMoodManual = value;
    try { localStorage.setItem("hub-music-manual-mood", value); } catch (e) {}
    setMusicMood(value);
  }
  // If the song title in the music panel is too long to fit, scroll
  // it across so the whole name is visible. The shift is how far the
  // text has to travel, and the duration keeps the scroll speed
  // readable. Runs after layout, so a just-opened panel reports
  // real widths. When the panel is hidden the widths are zero and
  // nothing scrolls; opening the panel runs musicUpdateUI again.
  function musicTitleMarquee() {
    var title = document.querySelector(".music-panel-title");
    var text = title ? title.querySelector("[data-music-title]") : null;
    if (!title || !text) return;
    requestAnimationFrame(function () {
      title.classList.remove("scrolling");
      var overflow = text.offsetWidth - title.clientWidth;
      if (overflow > 4) {
        title.style.setProperty("--marquee-shift", (-overflow) + "px");
        title.style.setProperty("--marquee-duration", ((overflow / 60) + 3).toFixed(2) + "s");
        void title.offsetWidth;
        title.classList.add("scrolling");
      }
    });
  }
  function musicUpdateUI() {
    var label = musicMoodLabel(musicMood);
    var tracks = MUSIC_TRACKS[musicMood] || [];
    var status = tracks.length ? (musicPlaying ? ("Now playing: " + musicCurrentTitle) : ("Paused: " + (musicCurrentTitle || label))) : "No tracks yet for " + label + ". Nathan will add MP3s.";
    try {
      if ("mediaSession" in navigator) {
        navigator.mediaSession.playbackState = musicPlaying ? "playing" : "paused";
      }
    } catch (e) { /* ignore */ }
    document.querySelectorAll("[data-music-mood-label]").forEach(function (el) { el.textContent = label; });
    document.querySelectorAll("[data-music-title]").forEach(function (el) { el.textContent = musicCurrentTitle || label; });
    document.querySelectorAll("[data-music-status]").forEach(function (el) { el.textContent = status; });
    document.querySelectorAll("[data-music-play-label]").forEach(function (el) { el.textContent = musicPlaying ? "Pause" : "Play"; });
    document.querySelectorAll("[data-music-volume]").forEach(function (el) { el.value = Math.round(musicVolume * 100); });
    document.querySelectorAll("[data-music-mood-btn]").forEach(function (btn) {
      btn.classList.toggle("active", btn.dataset.musicMoodBtn === musicMood);
    });
    document.querySelectorAll("[data-music-mode-select]").forEach(function (sel) { sel.value = musicMoodManual || "auto"; });
    document.querySelectorAll(".music-mode-row").forEach(function (row) { row.classList.toggle("hidden", !canControlMusic()); });
    musicTitleMarquee();
  }
  // Music credits: the 60 Incompetech tracks (Kevin MacLeod, CC-BY 4.0,
  // rounds 1-3, added 2026-12-06) are named by file; every other
  // credited hub track was generated for The Quest Table with Treblo.
  var MUSIC_INCOMPETECH = {
    "opening-royal-coupling.mp3": 1,
    "opening-adventures-in-adventureland.mp3": 1,
    "opening-call-to-adventure.mp3": 1,
    "opening-second-coming-no-percussion.mp3": 1,
    "opening-procession-of-the-king.mp3": 1,
    "opening-mighty-and-meek.mp3": 1,
    "opening-americana.mp3": 1,
    "opening-thaxted.mp3": 1,
    "opening-fanfare-for-space.mp3": 1,
    "opening-dark-star.mp3": 1,
    "opening-at-launch.mp3": 1,
    "opening-virtutes-instrumenti.mp3": 1,
    "opening-the-snow-queen.mp3": 1,
    "opening-bathed-in-the-light.mp3": 1,
    "travel-journey-to-ascend.mp3": 1,
    "travel-on-my-way.mp3": 1,
    "travel-windswept.mp3": 1,
    "travel-enchanted-valley.mp3": 1,
    "travel-the-path-of-the-goblin-king.mp3": 1,
    "travel-enchanted-journey.mp3": 1,
    "travel-old-road.mp3": 1,
    "travel-cello-suite-1-in-g-prelude.mp3": 1,
    "travel-pennsylvania-rose.mp3": 1,
    "combat-quasi-motion.mp3": 1,
    "combat-volatile-reaction.mp3": 1,
    "combat-egmont-overture-finale.mp3": 1,
    "combat-stoneworld-battle.mp3": 1,
    "combat-mistake-the-getaway.mp3": 1,
    "combat-chase.mp3": 1,
    "dungeon-oppressive-gloom.mp3": 1,
    "dungeon-dream-culture.mp3": 1,
    "dungeon-movement-proposition.mp3": 1,
    "town-monkeys-spinning-monkeys.mp3": 1,
    "town-rainbows.mp3": 1,
    "town-galway.mp3": 1,
    "town-fiddles-mcginty.mp3": 1,
    "town-village-consort.mp3": 1,
    "town-thatched-villagers.mp3": 1,
    "town-master-of-the-feast.mp3": 1,
    "town-lord-of-the-land.mp3": 1,
    "town-ave-marimba.mp3": 1,
    "rest-midnight-tale.mp3": 1,
    "rest-summer-day.mp3": 1,
    "rest-cattails.mp3": 1,
    "rest-dreamer.mp3": 1,
    "rest-evening.mp3": 1,
    "rest-morning.mp3": 1,
    "rest-immersed.mp3": 1,
    "rest-the-parting.mp3": 1,
    "rest-memory-lane.mp3": 1,
    "rest-overture.mp3": 1,
    "rest-ranz-des-vaches.mp3": 1,
    "rest-prelude-in-c-bwv-846.mp3": 1,
    "rest-gymnopedie-no-1.mp3": 1,
    "rest-gymnopedie-no-2.mp3": 1,
    "rest-longing-and-concern.mp3": 1,
    "rest-stoic-morning.mp3": 1,
    "rest-reunited.mp3": 1,
    "rest-danse-morialta.mp3": 1,
    "rest-serene.mp3": 1
  };
  function musicSourceFor(file) {
    var base = String(file || "").split("/").pop();
    return MUSIC_INCOMPETECH[base] ? "incompetech" : "treblo";
  }
  // Grouped CC-BY form: one header per source states the licence once
  // (CC-BY 4.0 requires attribution, not a repeated credit line per
  // track), then each title is listed once, one per line, in two
  // columns (movie-credits style). Rendered from MUSIC_TRACKS, so it
  // lists exactly the 127 live tracks.
  function renderMusicCredits() {
    var box = $("music-credits-list");
    if (!box) return;
    var groups = [
      { id: "incompetech", title: "Kevin MacLeod — Incompetech",
        noteHtml: 'The following tracks are by <a href="https://incompetech.com" target="_blank" rel="noopener">Kevin MacLeod (incompetech.com)</a>, licensed under <a href="https://creativecommons.org/licenses/by/4.0/" target="_blank" rel="noopener">Creative Commons Attribution 4.0 (CC-BY 4.0)</a>.' },
      { id: "treblo", title: "Generated with Treblo",
        noteHtml: "The following tracks were generated for The Quest Table with Treblo." }
    ];
    box.innerHTML = groups.map(function (g) {
      var rows = [];
      MUSIC_MOODS.forEach(function (m) {
        (MUSIC_TRACKS[m.id] || []).forEach(function (t) {
          if (musicSourceFor(t.file) === g.id) {
            rows.push('<li><span>' + escapeHtml(t.title || t.file) + '</span> &middot; <span class="meta">' + escapeHtml(m.label) + '</span></li>');
          }
        });
      });
      if (!rows.length) return "";
      return '<div class="card"><p class="title">' + escapeHtml(g.title) + ' (' + rows.length + ')</p>' +
        '<p class="meta">' + g.noteHtml + '</p>' +
        '<ul class="music-tracks music-credits-tracks">' + rows.join("") + '</ul></div>';
    }).join("");
  }
  // Music mood tabs (v297): the Music tab shows one mood at a time
  // behind a folder-tab row (same look as the Settings tabs), so the
  // page stays short. The selected tab sticks while browsing; it
  // starts on the mood currently playing. Credits stay below the
  // tabs in the HTML, so they are always at the very bottom.
  var musicTabMood = null;
  function renderMusicTab() {
    var tabs = $("music-mood-tabs");
    var sel = (musicTabMood && MUSIC_TRACKS.hasOwnProperty(musicTabMood)) ? musicTabMood : musicMood;
    if (tabs) {
      tabs.innerHTML = MUSIC_MOODS.map(function (m) {
        var n = (MUSIC_TRACKS[m.id] || []).length;
        return '<button type="button" class="settings-tab' + (m.id === sel ? ' active' : '') + '" role="tab" aria-selected="' + (m.id === sel) + '" data-music-tab="' + escapeHtml(m.id) + '">' + escapeHtml(m.label) + ' (' + n + ')</button>';
      }).join("");
      tabs.querySelectorAll("[data-music-tab]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          musicTabMood = btn.dataset.musicTab;
          renderMusicTab();
        });
      });
    }
    var list = $("music-mood-list");
    if (list) {
      var m = MUSIC_MOODS.find(function (x) { return x.id === sel; }) || MUSIC_MOODS[0];
      var tracks = MUSIC_TRACKS[m.id] || [];
      var trackHtml = tracks.length
        ? '<ul class="music-tracks">' + tracks.map(function (t) {
            var off = musicIsDisabled(t.file);
            return '<li class="' + (off ? 'music-track-off' : '') + '"><span>' + escapeHtml(t.title || t.file) + '</span>' +
              '<button type="button" class="music-track-toggle" data-mode="interact" data-music-track-toggle="' + escapeHtml(t.file) + '" aria-pressed="' + (off ? 'false' : 'true') + '">' + (off ? 'Off' : 'On') + '</button></li>';
          }).join("") + '</ul>'
        : '<p class="empty">No tracks yet. Nathan will add MP3s for this mood.</p>';
      list.innerHTML = '<div class="card"><p class="title">' + escapeHtml(m.label) + '</p>' +
        '<p class="meta">' + escapeHtml(m.desc) + '</p>' +
        '<button type="button" class="mood-btn" data-mode="interact" data-music-mood-btn="' + m.id + '">Play ' + escapeHtml(m.label) + '</button>' +
        trackHtml + '</div>';
      list.querySelectorAll("[data-music-mood-btn]").forEach(function (btn) {
        btn.addEventListener("click", function () { setMusicMood(btn.dataset.musicMoodBtn); });
      });
      list.querySelectorAll("[data-music-track-toggle]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var file = btn.dataset.musicTrackToggle;
          var off = !musicIsDisabled(file);
          musicSetDisabled(file, off);
          if (off && musicPlaying && musicCurrentFile === file) musicAdvance();
          renderMusicTab();
        });
      });
    }
    renderMusicCredits();
    musicUpdateUI();
  }

  // ---------- Maps ----------

  var MAP_COLS = 48;
  var MAP_ROWS = 32;
  var mapsList = [];
  var currentMapId = null;
  var healedWorldMaps = {}; // map ids already healed from the table's
  // explored state this session (v323): copyTableWorldState only ran
  // when a map row was created, so rows created before v317 never got
  // the table's older explored markers/fog. Heal once per map on load.
  var mapCells = {};
  var mapMarkers = [];
  var activeQuestTitles = []; // Active quest titles, for the Maps tab (v304)
  var partyLocations = [];
  var partyLocationsReady = false;
  var partyEntryTitle = "";
  var partyEntryDate = "";
  var PARTY_COLORS = ["#c9a227", "#6a9bd8", "#b678c9", "#7fb069"];
  var mapMode = "view";
  var mapEdit = false;
  var npcsEdit = false;
  var placesEdit = false;
  var questsEdit = false;
  var suppressMapClick = false;
  var npcsByName = {};
  var mapZoom = 1;
  // Full-screen table display: when locked, the map cannot be
  // panned or pinch/wheel zoomed by accident; the menu zoom buttons
  // still work. Reset when leaving full screen.
  var mapLocked = false;
  var measureA = null;
  var measureB = null;
  var milesPerSquare = 12;
  try {
    var savedScale = parseFloat(localStorage.getItem("hub-map-scale"));
    if (savedScale && savedScale > 0) milesPerSquare = savedScale;
  } catch (e) {}

  function normName(s) {
    return (s || "").toLowerCase().trim().replace(/^the\s+/, "");
  }

  async function loadMaps() {
    var tabs = $("map-tabs");
    if (!configured) {
      tabs.innerHTML = '<p class="empty">Setup is not finished yet. See README.md.</p>';
      return;
    }
    // Faces for the area tokens come from the characters table, so make
    // sure it is loaded even if the Maps tab opens first.
    loadCharacters();
    var res = await db.from("maps").select("*").eq("campaign_id", campaignId()).order("created_at", { ascending: true });
    if (res.error) {
      tabs.innerHTML = '<p class="error">Could not load maps.</p>';
      return;
    }
    mapsList = res.data || [];
    if (!mapsList.length) {
      tabs.innerHTML = "";
      $("map-view").classList.add("hidden");
      $("map-empty").classList.remove("hidden");
      syncWorldMapSwitch();
      loadTableWorlds();
      return;
    }
    $("map-empty").classList.add("hidden");
    if (!currentMapId || !mapsList.some(function (m) { return m.id === currentMapId; })) {
      // Default map (v304): Valenor, the original world, wins
      // over whichever variant was added first. A DM who switched
      // worlds still keeps their pick while this session lasts
      // (currentMapId is set then); this only picks the map a
      // fresh load opens on.
      var valenorMap = null;
      mapsList.forEach(function (m) { if (!valenorMap && storyWorldMapId(m) === "valenor") valenorMap = m; });
      currentMapId = valenorMap ? valenorMap.id : mapsList[0].id;
    }
    tabs.innerHTML = mapsList.map(function (m) {
      return '<button type="button" class="map-tab' + (m.id === currentMapId ? " active" : "") + '" data-map="' + m.id + '">' + escapeHtml(m.name) + '</button>';
    }).join("");
    document.querySelectorAll(".map-tab").forEach(function (btn) {
      btn.addEventListener("click", function () {
        currentMapId = btn.dataset.map;
        loadMaps();
      });
    });
    // With only one map there is nothing to switch between, so hide the
    // map tabs and the switch hint. They come back when a second map
    // exists. The World map / Area map toggle below is a different
    // control: it switches the view of the current map, not the map.
    var multiMap = mapsList.length > 1;
    tabs.classList.toggle("hidden", !multiMap);
    var switchHint = $("map-switch-hint");
    if (switchHint) switchHint.classList.toggle("hidden", !multiMap);
    $("map-view").classList.remove("hidden");
    // Heal a pre-v317 map row (v323): a row created before the
    // persistence copy existed never received the table's older
    // explored state for its world (Dragon's Valenor row was seeded
    // by v305 before v317, so the four explored Frozen Sick places
    // never carried over). Best-effort, in the background, once per
    // map per session; the Realtime map_cells/map_markers handlers
    // re-render the view when the healed rows land.
    var curMap = mapsList.find(function (m) { return m.id === currentMapId; });
    if (curMap && !healedWorldMaps[curMap.id]) {
      healedWorldMaps[curMap.id] = true;
      copyTableWorldState(curMap.id, storyWorldMapId(curMap), campaignId());
    }
    loadMapView();
    syncWorldMapSwitch();
    loadTableWorlds();
  }

  async function loadMapView() {
    var map = mapsList.find(function (m) { return m.id === currentMapId; });
    if (!map) return;
    var wrap = $("map-wrap");
    var mapImg = await storyMapImageUrl(map);
    wrap.style.backgroundImage = mapImg ? 'url("' + mapImg + '")' : "none";
    // The DM sees the map art through the fog (see renderMapFog),
    // so the map fills the frame at any zoom, including full screen
    // at 3x, instead of reading as a small lit patch in a dark
    // frame. Players see 90% fog (v327); a DM previewing as a
    // visitor does too.
    $("map-view").classList.toggle("map-dm", isActingDm() && !previewMode);
    mapCells = {};
    renderMapGrid();
    $("map-markers").innerHTML = "";
    var cellsRes = await db.from("map_cells").select("*").eq("campaign_id", campaignId()).eq("map_id", map.id);
    mapCells = {};
    if (!cellsRes.error && cellsRes.data) {
      cellsRes.data.forEach(function (c) {
        if (c.revealed) mapCells[c.x + "," + c.y] = true;
      });
    }
    var markersRes = await db.from("map_markers").select("*").eq("campaign_id", campaignId()).eq("map_id", map.id).order("created_at", { ascending: true });
    mapMarkers = markersRes.error ? [] : (markersRes.data || []);
    // Active quests on this map (v304): the quests the party is
    // tracking, so the Maps tab shows what the map is for. There
    // is no quests.marker_id column yet, so a marker counts as a
    // quest destination when its label matches an Active quest
    // title (see renderMapMarkers / toggleMapTooltip).
    var questsRes = await db.from("quests").select("id,title").eq("campaign_id", campaignId()).eq("status", "Active").order("created_at", { ascending: true });
    activeQuestTitles = (!questsRes.error && questsRes.data) ? questsRes.data.map(function (q) { return q.title; }) : [];
    renderMapActiveQuests();
    var npcsRes = await db.from("npcs").select("*").eq("campaign_id", campaignId());
    npcsByName = {};
    if (!npcsRes.error && npcsRes.data) {
      npcsRes.data.forEach(function (n) {
        npcsByName[normName(n.name)] = n;
      });
    }
    closeMapTooltip();
    measureA = null;
    measureB = null;
    renderMapGrid();
    renderMapMarkers();
    loadPartyLocations();
    renderUnmarkedPlaces();
    loadCurrentArea();
    loadCombatants();
    renderMeasure();
  }

  function renderMapGrid() {
    var grid = $("map-grid");
    var html = "";
    for (var y = 0; y < MAP_ROWS; y++) {
      for (var x = 0; x < MAP_COLS; x++) {
        var revealed = !!mapCells[x + "," + y];
        html += '<div class="map-cell' + (revealed ? " revealed" : " fog") + '" data-x="' + x + '" data-y="' + y + '"></div>';
      }
    }
    grid.innerHTML = html;
    grid.querySelectorAll(".map-cell").forEach(function (cell) {
      cell.addEventListener("click", function (ev) {
        // Pass the exact tap point, not just the square: placing a
        // marker uses the fractional point, reveal/hide/measure use
        // the square it falls in.
        var pt = mapPointFromEvent(ev);
        if (!pt) { onMapCellClick(parseInt(cell.dataset.x, 10), parseInt(cell.dataset.y, 10)); return; }
        onMapCellClick(pt.x, pt.y, pt.fx, pt.fy);
      });
    });
    renderMapFog();
  }

  // One full-map fog mask (v326/v328, Nathan): instead of a square
  // on every grid cell, a single canvas over the whole map is
  // painted fog, then a soft round hole is punched for each
  // revealed cell, one small feathered circle per square (~1.3
  // cells across), so a revealed cluster reads as the union of
  // small circles, not one big disc. v327 grouped a cluster into
  // one big circle and Nathan said the brush was much too large:
  // at 12 miles per square you would not see a whole cluster from
  // a shoreline, so the holes go back to one per cell. Covered
  // ground stays 90% fog with no feathering. The canvas never
  // takes taps (pointer-events: none in CSS), so the grid cells
  // underneath still get every tap. Redrawn on every grid render
  // (load, reveal, hide, clear) and on zoom / resize, because the
  // canvas bitmap is sized to the wrap. Grid lines are drawn on
  // the canvas last (v328), faint, above the fog, so the square
  // grid shows again over both fogged and revealed ground.
  function renderMapFog() {
    var canvas = $("map-fog-canvas");
    var wrap = $("map-wrap");
    if (!canvas || !wrap) return;
    var w = wrap.clientWidth, h = wrap.clientHeight;
    if (!w || !h) return;
    var dpr = Math.min(2, window.devicePixelRatio || 1);
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
    var ctx = canvas.getContext("2d");
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.globalCompositeOperation = "source-over";
    ctx.clearRect(0, 0, w, h);
    // 90% opaque fog for players (v327: v326 made it solid, Nathan
    // wants the map art faintly visible through, as in v323); the
    // DM still sees through it further (0.45) to run the game and
    // place markers, and a DM previewing as a visitor sees 90% fog.
    var fogAlpha = (isActingDm() && !previewMode) ? 0.45 : 0.9;
    ctx.fillStyle = "rgba(33,25,16," + fogAlpha + ")";
    ctx.fillRect(0, 0, w, h);
    // One soft round hole per revealed cell (v328): a feathered
    // circle about 1.3 cells across, fully clear in the core and
    // fading to nothing at the edge, so neighbouring holes overlap
    // and a cluster reads as a union of small circles.
    ctx.globalCompositeOperation = "destination-out";
    var cellW = w / MAP_COLS, cellH = h / MAP_ROWS;
    var cellR = Math.max(cellW, cellH) * 1.3 / 2;
    Object.keys(mapCells).forEach(function (key) {
      if (!mapCells[key]) return;
      var p = key.split(",");
      var cx = (parseInt(p[0], 10) + 0.5) * cellW, cy = (parseInt(p[1], 10) + 0.5) * cellH;
      var g = ctx.createRadialGradient(cx, cy, 0, cx, cy, cellR);
      g.addColorStop(0, "rgba(0,0,0,1)");
      g.addColorStop(0.55, "rgba(0,0,0,1)");
      g.addColorStop(1, "rgba(0,0,0,0)");
      ctx.fillStyle = g;
      ctx.beginPath();
      ctx.arc(cx, cy, cellR, 0, Math.PI * 2);
      ctx.fill();
    });
    ctx.globalCompositeOperation = "source-over";
    // Grid lines, faint, above the fog (v328): the v326 cells are
    // invisible tap targets, so the square grid vanished under the
    // fog canvas. Draw one line per square over the whole map, so
    // the grid shows on fogged and revealed ground alike.
    ctx.strokeStyle = "rgba(255,240,200,0.20)";
    ctx.lineWidth = 1;
    ctx.beginPath();
    for (var gx = 1; gx < MAP_COLS; gx++) {
      ctx.moveTo(gx * cellW, 0);
      ctx.lineTo(gx * cellW, h);
    }
    for (var gy = 1; gy < MAP_ROWS; gy++) {
      ctx.moveTo(0, gy * cellH);
      ctx.lineTo(w, gy * cellH);
    }
    ctx.stroke();
  }

  var openTooltipMarker = null;

  function closeMapTooltip() {
    var tip = $("map-tooltip");
    if (tip) tip.classList.add("hidden");
    openTooltipMarker = null;
  }

  function toggleMapTooltip(markerId) {
    var tip = $("map-tooltip");
    if (!tip) return;
    var mk = mapMarkers.find(function (m) { return m.id === markerId; });
    if (!mk) return;
    if (openTooltipMarker === markerId) {
      closeMapTooltip();
      return;
    }
    openTooltipMarker = markerId;
    var entry = npcsByName[normName(mk.label)];
    var html = '<p class="tip-title">' + escapeHtml(mk.label) + '</p>';
    if (entry && entry.image_url) html += '<img class="tip-img" src="' + escapeHtml(entry.image_url) + '" alt="">';
    if (entry && entry.notes) html += '<p class="tip-notes">' + escapeHtml(entry.notes) + '</p>';
    var partyHere = partyLocations.find(function (loc) { return loc.marker_id === markerId; });
    if (partyHere) {
      html += '<p class="tip-notes">Party is here: ' + escapeHtml(partyHere.label) + ' (' + escapeHtml(worldCoord(mk.x, mk.y)) + ')</p>';
      if (partyEntryTitle) html += '<p class="tip-notes">As of "' + escapeHtml(partyEntryTitle) + '"' + (partyEntryDate ? ' (' + escapeHtml(fmtTime(partyEntryDate)) + ')' : '') + '</p>';
    }
    var questHere = activeQuestTitles.filter(function (t) { return normName(t) === normName(mk.label); });
    if (questHere.length) html += '<p class="tip-notes">Active quest: ' + escapeHtml(questHere.join(", ")) + '</p>';
    tip.innerHTML = html;
    var wrap = $("map-wrap");
    var px = fineCoord(mk.x) / MAP_COLS * wrap.clientWidth;
    var pinY = fineCoord(mk.y) / MAP_ROWS * wrap.clientHeight;
    tip.classList.remove("hidden");
    tip.classList.remove("below");
    tip.style.transform = "";
    var tipH = tip.offsetHeight;
    var tipW = tip.offsetWidth;
    tip.style.left = Math.min(Math.max(px, tipW / 2 + 6), Math.max(tipW / 2 + 6, wrap.clientWidth - tipW / 2 - 6)) + "px";
    if (pinY - tipH - 14 >= 0) {
      tip.style.top = pinY + "px";
    } else if (pinY + 16 + tipH <= wrap.clientHeight) {
      tip.style.top = pinY + "px";
      tip.classList.add("below");
    } else {
      tip.style.top = Math.max(8, wrap.clientHeight - tipH - 8) + "px";
      tip.style.transform = "translate(-50%, 0)";
    }
    tip.scrollIntoView({ block: "nearest", inline: "nearest" });
  }

  // Region name chips / hover-tap rings used to live on this
  // Maps tab too (v290/v291). Removed in v322: they belong only in
  // the Story Creator regions preview, where they help pick an area
  // before a story is created. See storyMapPreviewHtml /
  // .story-region-ring there.
  // World map marker icons. One small gold glyph per place kind, so a marker
  // shows what the place is instead of just a dot. Kinds come from the
  // map_markers.kind column; anything unrecognised falls back to the dot.
  var MAP_KINDS = ["City", "Town", "Village", "Castle", "Fort", "Watchtower", "Ruins", "Dungeon", "Cave", "Tomb", "Mine", "Camp", "Inn", "Tavern", "Temple", "Shrine", "Mill", "Farm", "Warehouse", "Brewery", "Shop", "Bridge", "Port", "Lighthouse", "Graveyard", "House"];
  var MAP_ICONS = {
    city: '<rect x="2" y="18" width="20" height="4"/><rect x="3" y="12" width="5" height="6"/><rect x="10" y="6" width="4" height="12"/><rect x="16" y="10" width="5" height="8"/><rect x="11.5" y="2" width="1" height="4"/><polygon points="12.5,2 12.5,5 15,3.5"/>',
    town: '<rect x="2" y="14" width="7" height="6"/><polygon points="1,14 5.5,9 10,14"/><polygon points="12,20 14,5 16,20"/><rect x="16" y="15" width="6" height="5"/><polygon points="15,15 19,11 23,15"/>',
    village: '<rect x="2" y="14" width="8" height="6"/><polygon points="1,14 6,9 11,14"/><rect x="13" y="15" width="8" height="5"/><polygon points="12,15 17,10 22,15"/>',
    castle: '<rect x="2" y="8" width="5" height="12"/><rect x="2" y="6" width="1.5" height="2"/><rect x="4" y="6" width="1.5" height="2"/><rect x="17" y="8" width="5" height="12"/><rect x="17" y="6" width="1.5" height="2"/><rect x="19" y="6" width="1.5" height="2"/><rect x="8" y="10" width="8" height="10"/><rect x="8" y="8" width="1.5" height="2"/><rect x="10.5" y="8" width="1.5" height="2"/><rect x="13" y="8" width="1.5" height="2"/>',
    fort: '<polygon points="3,20 3,10 5,7 7,10 7,20"/><polygon points="8,20 8,10 10,7 12,10 12,20"/><polygon points="13,20 13,10 15,7 17,10 17,20"/><polygon points="18,20 18,10 20,7 22,10 22,20"/>',
    watchtower: '<rect x="10" y="8" width="4" height="12"/><polygon points="8,8 16,8 14,4 10,4"/><rect x="8" y="2" width="8" height="2"/><rect x="11" y="0" width="1" height="2"/><polygon points="12,0 12,2.5 15,1.2"/>',
    ruins: '<rect x="3" y="12" width="3" height="8"/><polygon points="3,12 6,12 5,8 4,10"/><rect x="9" y="8" width="3" height="12"/><polygon points="9,8 12,8 11,4 10,6"/><rect x="15" y="14" width="4" height="6"/><polygon points="15,14 19,14 18,11 16,12"/>',
    dungeon: '<rect x="3" y="3" width="18" height="2"/><path fill-rule="evenodd" d="M4 21 L4 5 L20 5 L20 21 Z M9 21 L9 12 A3 3 0 0 1 15 12 L15 21 Z"/>',
    cave: '<path fill-rule="evenodd" d="M2 21 L12 3 L22 21 Z M9 21 L9 14 A3 3 0 0 1 15 14 L15 21 Z"/>',
    tomb: '<rect x="8" y="8" width="8" height="12"/><path d="M8 8 A4 4 0 0 1 16 8 Z"/><rect x="11" y="12" width="2" height="5"/><rect x="9.5" y="13.5" width="5" height="2"/>',
    mine: '<rect x="2" y="6" width="20" height="2"/><path fill-rule="evenodd" d="M4 21 L4 8 L20 8 L20 21 Z M9 21 L9 12 L15 12 L15 21 Z"/>',
    camp: '<polygon points="11,5 3,20 19,20"/><path d="M20.5 20 C18.5 18 19 15 20.5 13 C22 15 22.5 18 20.5 20 Z"/>',
    inn: '<rect x="3" y="12" width="10" height="8"/><polygon points="2,12 8,7 14,12"/><rect x="14" y="9" width="1" height="3"/><rect x="15" y="9" width="6" height="4"/>',
    tavern: '<rect x="6" y="8" width="10" height="12"/><path d="M16 10 L19 10 A2 2 0 0 1 19 16 L16 16 Z"/><circle cx="8.5" cy="7" r="1.5"/><circle cx="11.5" cy="6" r="1.5"/><circle cx="14" cy="7" r="1.5"/>',
    temple: '<polygon points="2,8 12,2 22,8"/><rect x="4" y="10" width="2" height="8"/><rect x="8" y="10" width="2" height="8"/><rect x="11" y="10" width="2" height="8"/><rect x="14" y="10" width="2" height="8"/><rect x="18" y="10" width="2" height="8"/><rect x="3" y="18" width="18" height="2"/>',
    shrine: '<rect x="9" y="8" width="6" height="12"/><path d="M9 8 A3 3 0 0 1 15 8 Z"/><rect x="17" y="14" width="4" height="6"/>',
    mill: '<polygon points="10,20 11,9 13,9 14,20"/><polygon points="11,9 13,9 12,2"/><polygon points="12,8 12,10 19,9"/><polygon points="11,9 13,9 12,16"/><polygon points="12,8 12,10 5,9"/><circle cx="12" cy="9" r="1.2"/>',
    farm: '<rect x="3" y="11" width="13" height="9"/><polygon points="2,11 9.5,5 17,11"/><rect x="17" y="8" width="4" height="12"/><path d="M17 8 A2 2 0 0 1 21 8 Z"/>',
    warehouse: '<path fill-rule="evenodd" d="M2 20 L2 10 L12 5 L22 10 L22 20 Z M5 20 L5 14 L8 14 L8 20 Z M10.5 20 L10.5 14 L13.5 14 L13.5 20 Z M16 20 L16 14 L19 14 L19 20 Z"/>',
    brewery: '<rect x="6" y="8" width="12" height="10" rx="3"/><rect x="10" y="4" width="4" height="4"/><rect x="18" y="12" width="4" height="2"/>',
    shop: '<polygon points="3,8 21,8 19,4 5,4"/><rect x="4" y="10" width="2" height="8"/><rect x="18" y="10" width="2" height="8"/><rect x="4" y="14" width="16" height="4"/>',
    bridge: '<path fill-rule="evenodd" d="M2 11 L22 11 L22 15 L2 15 Z M9 15 L9 12 A3 2.5 0 0 1 15 12 L15 15 Z"/><rect x="4" y="7" width="1.5" height="4"/><rect x="18.5" y="7" width="1.5" height="4"/><path d="M3 19 C6 17.5 9 20.5 12 19 C15 17.5 18 20.5 21 19" stroke="currentColor" stroke-width="1.5" fill="none"/>',
    port: '<circle cx="12" cy="4" r="2" fill="none" stroke="currentColor" stroke-width="1.8"/><rect x="11" y="6" width="2" height="11"/><rect x="6" y="9" width="12" height="2"/><polygon points="5,14 8,14 7,19 4,16"/><polygon points="19,14 16,14 17,19 20,16"/>',
    lighthouse: '<polygon points="10,20 11,9 13,9 14,20"/><rect x="9" y="5" width="6" height="4"/><polygon points="9,5 15,5 13,2 11,2"/><rect x="4" y="6" width="3" height="1.5"/><rect x="17" y="6" width="3" height="1.5"/>',
    graveyard: '<rect x="4" y="10" width="5" height="10"/><path d="M4 10 A2.5 2.5 0 0 1 9 10 Z"/><rect x="6" y="13" width="1" height="3"/><rect x="5" y="14" width="3" height="1"/><rect x="15" y="12" width="5" height="8"/><path d="M15 12 A2.5 2.5 0 0 1 20 12 Z"/><rect x="12" y="18" width="10" height="2"/>',
    house: '<path fill-rule="evenodd" d="M5 20 L5 11 L12 4 L19 11 L19 20 Z M10.5 20 L10.5 14 L13.5 14 L13.5 20 Z"/>'
  };
  var MAP_ICON_ALIASES = {
    "capital": "city", "walled city": "city",
    "market town": "town",
    "hamlet": "village",
    "keep": "castle", "grand castle": "castle",
    "fortress": "fort", "border keep": "fort", "stockade": "fort",
    "tower": "watchtower", "wizard tower": "watchtower",
    "ruin": "ruins", "overgrown ruins": "ruins",
    "dungeon entrance": "dungeon",
    "cave entrance": "cave", "cavern": "cave",
    "crypt": "tomb", "catacomb": "tomb", "catacombs": "tomb",
    "mine entrance": "mine",
    "nomad camp": "camp", "bandit camp": "camp",
    "church": "temple", "cathedral": "temple", "monastery": "temple",
    "standing stones": "shrine",
    "windmill": "mill", "old mill": "mill",
    "farmstead": "farm",
    "brewery company": "brewery",
    "market": "shop", "market stall": "shop", "store": "shop",
    "stone bridge": "bridge",
    "harbor": "port", "dock": "port", "docks": "port",
    "cemetery": "graveyard",
    "toll house": "house", "cottage": "house", "home": "house"
  };
  function normMapKind(kind) {
    var k = (kind || "").toString().toLowerCase().trim();
    var key = MAP_ICONS[k] ? k : MAP_ICON_ALIASES[k];
    if (!key) return "Place";
    return key.charAt(0).toUpperCase() + key.slice(1);
  }
  function mapIconFor(kind) {
    var k = (kind || "").toString().toLowerCase().trim();
    var key = MAP_ICONS[k] ? k : MAP_ICON_ALIASES[k];
    if (!key) return null;
    return '<svg viewBox="0 0 24 24" aria-hidden="true">' + MAP_ICONS[key] + '</svg>';
  }

  // A marker's stored position is a precise point in cell units: 23.5
  // is the centre of square 23, 23.25 is a quarter of the way across
  // it. Rows written before fine positions existed are plain integers
  // and still mean the square centre, so they read back as +0.5 until
  // the migration rewrites them to the centre in fine units. Every
  // reader must use fineCoord, never mk.x + 0.5 directly, or markers
  // drift half a square once the stored value goes fractional.
  function fineCoord(v) {
    return Number.isInteger(v) ? v + 0.5 : v;
  }

  // The exact point inside the map for a pointer event, in cell units
  // (fractional). Used to place and drag markers at a precise spot
  // instead of snapping to the square centre. Rounds to 2 decimals;
  // a value landing exactly on a whole number is nudged 0.01 in so it
  // can never be mistaken for a legacy integer (square centre), and
  // the result is clamped just inside the map edges.
  function roundFine(v) {
    var r = Math.round(v * 100) / 100;
    if (Number.isInteger(r)) r += 0.01;
    return r;
  }
  function mapPointFromEvent(ev) {
    var wrap = $("map-wrap");
    if (!wrap) return null;
    var rect = wrap.getBoundingClientRect();
    if (!rect.width || !rect.height) return null;
    var fx = Math.max(0.01, Math.min(MAP_COLS - 0.01, roundFine((ev.clientX - rect.left) / rect.width * MAP_COLS)));
    var fy = Math.max(0.01, Math.min(MAP_ROWS - 0.01, roundFine((ev.clientY - rect.top) / rect.height * MAP_ROWS)));
    return { x: Math.floor(fx), y: Math.floor(fy), fx: fx, fy: fy };
  }

  // Dragging a world map marker to a precise point, mirroring the
  // battle-token drag: only in Add Place mode while editing the map
  // (DM only). The pointer is kept out of the viewport's pan/pinch
  // handling, the marker follows the pointer live, and the exact spot
  // is written back on release. A tap without moving is not a drag:
  // it falls through to the click handler, which opens the tooltip.
  var markerDrag = null;
  function onMarkerPointerDown(ev) {
    if (!mapEdit || mapMode !== "marker") return;
    var id = ev.currentTarget.dataset.markerId;
    var mk = mapMarkers.find(function (m) { return m.id === id; });
    if (!mk) return;
    // Keep this pointer out of the viewport's pan/pinch handling.
    // No preventDefault here: a tap without moving must still produce
    // its click, so the tooltip opens as usual.
    ev.stopPropagation();
    markerDrag = {
      id: id,
      startX: mk.x,
      startY: mk.y,
      moved: false,
      startClientX: ev.clientX,
      startClientY: ev.clientY
    };
    ev.currentTarget.classList.add("dragging");
    ev.currentTarget.setPointerCapture(ev.pointerId);
    ev.currentTarget.addEventListener("pointermove", onMarkerPointerMove);
    ev.currentTarget.addEventListener("pointerup", onMarkerPointerUp);
    ev.currentTarget.addEventListener("pointercancel", onMarkerPointerUp);
  }
  function onMarkerPointerMove(ev) {
    if (!markerDrag) return;
    var pt = mapPointFromEvent(ev);
    if (!pt) return;
    if (Math.abs(ev.clientX - markerDrag.startClientX) > 6 || Math.abs(ev.clientY - markerDrag.startClientY) > 6) {
      markerDrag.moved = true;
    }
    var el = document.querySelector('.map-marker[data-marker-id="' + markerDrag.id + '"]');
    if (el) {
      el.style.left = (pt.fx / MAP_COLS * 100).toFixed(2) + "%";
      el.style.top = (pt.fy / MAP_ROWS * 100).toFixed(2) + "%";
    }
    markerDrag.fx = pt.fx;
    markerDrag.fy = pt.fy;
  }
  async function onMarkerPointerUp(ev) {
    var drag = markerDrag;
    markerDrag = null;
    var el = ev.currentTarget;
    el.classList.remove("dragging");
    el.removeEventListener("pointermove", onMarkerPointerMove);
    el.removeEventListener("pointerup", onMarkerPointerUp);
    el.removeEventListener("pointercancel", onMarkerPointerUp);
    // A canceled gesture is not a release: the drag was interrupted,
    // not finished, so throw it away and put the marker back where it
    // was. Never save a cancel.
    if (ev && ev.type === "pointercancel") {
      if (drag) renderMapMarkers();
      return;
    }
    if (!drag || !drag.moved) return; // Tap: let the click handler open the tooltip.
    var mk = mapMarkers.find(function (m) { return m.id === drag.id; });
    if (!mk) { renderMapMarkers(); return; }
    var fx = (typeof drag.fx === "number") ? drag.fx : fineCoord(mk.x);
    var fy = (typeof drag.fy === "number") ? drag.fy : fineCoord(mk.y);
    if (fx === mk.x && fy === mk.y) { renderMapMarkers(); return; }
    // Suppress the click that follows the drag, so it does not open
    // the tooltip for a marker that just moved.
    suppressMapClick = true;
    setTimeout(function () { suppressMapClick = false; }, 150);
    // Only move the marker if it is still where this drag started:
    // another device may have deleted it or moved it first. Supabase
    // returns no error when an update matches zero rows, so ask for
    // the updated row back and check one came back.
    var res = await db.from("map_markers").update({ x: fx, y: fy }).eq("id", drag.id).eq("x", drag.startX).eq("y", drag.startY).select("id");
    if (res.error) {
      appAlert("Could not move that place. Check the connection and try again.");
      renderMapMarkers();
      return;
    }
    if (!res.data || !res.data.length) {
      // No row came back: the marker is gone, or another device moved
      // it first. Do not overwrite their move and do not keep a stale
      // marker. Re-fetch so this phone shows the current state: a
      // deleted marker drops out of the list, a moved one comes back
      // at the other device's position.
      var fresh = await db.from("map_markers").select("*").eq("campaign_id", campaignId()).eq("map_id", currentMapId).order("created_at", { ascending: true });
      if (!fresh.error && fresh.data) mapMarkers = fresh.data;
      renderMapMarkers();
      return;
    }
    mk.x = fx;
    mk.y = fy;
    renderMapMarkers();
  }

  // Active quests above the Places list (v304). Empty when
  // nothing is Active, so the Maps tab stays clean.
  function renderMapActiveQuests() {
    var box = $("map-active-quests");
    if (!box) return;
    if (!activeQuestTitles.length) { box.innerHTML = ""; return; }
    box.innerHTML = '<h3>Active quests</h3><div class="list">' + activeQuestTitles.map(function (t) {
      return '<div class="card"><p class="title">' + escapeHtml(t) + '</p></div>';
    }).join("") + '</div>';
  }

  function renderMapMarkers() {
    var layer = $("map-markers");
    layer.innerHTML = mapMarkers.map(function (mk) {
      var left = (fineCoord(mk.x) / MAP_COLS * 100).toFixed(2);
      var top = (fineCoord(mk.y) / MAP_ROWS * 100).toFixed(2);
      var icon = mapIconFor(mk.kind);
      var inner = icon ? '<span class="map-icon">' + icon + '</span>' : '<span class="pin"></span>';
      var isQuestDest = activeQuestTitles.some(function (t) { return normName(t) === normName(mk.label); });
      return '<div class="map-marker' + (isQuestDest ? " quest-dest" : "") + '" data-marker-id="' + mk.id + '" style="left:' + left + '%;top:' + top + '%">' + inner + '</div>';
    }).join("");
    layer.querySelectorAll(".map-marker").forEach(function (el) {
      el.addEventListener("click", function (e) {
        e.stopPropagation();
        if (suppressMapClick) return;
        if (mapMode === "measure") {
          var mk = mapMarkers.find(function (m) { return m.id === el.dataset.markerId; });
          if (mk) onMapCellClick(mk.x, mk.y);
          return;
        }
        toggleMapTooltip(el.dataset.markerId);
      });
      el.addEventListener("pointerdown", onMarkerPointerDown);
    });
    applyPartyHighlight();
    var list = $("map-markers-list");
    if (!mapMarkers.length) {
      list.innerHTML = '<p class="empty">No places marked on this map yet.</p>';
      return;
    }
    list.innerHTML = mapMarkers.map(function (mk) {
      var entry = npcsByName[normName(mk.label)];
      var img = entry && entry.image_url ? '<img class="place-thumb" src="' + escapeHtml(entry.image_url) + '" alt="">' : "";
      var areaBtn = (mk.area_map_url && (mk.visited || placesEdit)) ? '<button type="button" class="area-map-btn" data-area-map="' + escapeHtml(mk.area_map_url) + '">View area map</button>' : "";
      var cardIcon = mapIconFor(mk.kind);
      var iconHtml = cardIcon ? '<span class="place-icon">' + cardIcon + '</span>' : '';
      var questBadge = activeQuestTitles.some(function (t) { return normName(t) === normName(mk.label); }) ? ' <span class="badge">Active quest</span>' : '';
      return '<div class="card place-card" data-marker-id="' + mk.id + '">' + img +
        '<p class="title">' + iconHtml + escapeHtml(mk.label) + questBadge + '</p>' +
        '<p class="meta">' + escapeHtml(mk.kind || "Place") + '</p>' +
        areaBtn +
        '<div class="actions"><button type="button" class="small-danger" data-mode="dm" data-marker-delete="' + mk.id + '">Delete</button></div></div>';
    }).join("");
    list.querySelectorAll(".place-card").forEach(function (card) {
      card.addEventListener("click", function () {
        highlightMapMarker(card.dataset.markerId);
      });
    });
    document.querySelectorAll("[data-area-map]").forEach(function (btn) {
      btn.addEventListener("click", function (e) {
        e.stopPropagation();
        openLightbox(btn.dataset.areaMap);
      });
    });
    document.querySelectorAll("[data-marker-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function (e) {
        e.stopPropagation();
        if (!(await appConfirm("Delete this place?"))) return;
        await db.from("map_markers").delete().eq("campaign_id", campaignId()).eq("id", btn.dataset.markerDelete);
        loadMapView();
      });
    });
  }

  var highlightTimer = null;

  function highlightMapMarker(markerId) {
    var mk = mapMarkers.find(function (m) { return m.id === markerId; });
    if (!mk) return;
    var el = document.querySelector('.map-marker[data-marker-id="' + markerId + '"]');
    if (el) {
      el.scrollIntoView({ block: "center", inline: "center" });
      document.querySelectorAll(".map-marker.highlight").forEach(function (m) { m.classList.remove("highlight"); });
      el.classList.add("highlight");
      if (highlightTimer) clearTimeout(highlightTimer);
      highlightTimer = setTimeout(function () { el.classList.remove("highlight"); }, 3000);
    }
    if (openTooltipMarker !== markerId) toggleMapTooltip(markerId);
  }

  function renderUnmarkedPlaces() {
    var wrap = $("map-places-unmarked-wrap");
    var list = $("map-places-unmarked");
    if (!wrap || !list) return;
    var marked = {};
    mapMarkers.forEach(function (mk) { marked[normName(mk.label)] = true; });
    var rows = Object.keys(npcsByName).map(function (k) { return npcsByName[k]; }).filter(function (n) {
      return (n.kind || "").toLowerCase() === "place" && !marked[normName(n.name)];
    });
    if (!rows.length) {
      wrap.classList.add("hidden");
      list.innerHTML = "";
      return;
    }
    wrap.classList.remove("hidden");
    list.innerHTML = rows.map(function (n) {
      var img = n.image_url ? '<img class="place-thumb" src="' + escapeHtml(n.image_url) + '" alt="">' : "";
      var areaBtn = (n.area_map_url && (n.visited || placesEdit)) ? '<button type="button" class="area-map-btn" data-area-map="' + escapeHtml(n.area_map_url) + '">View area map</button>' : "";
      return '<div class="card place-card">' + img +
        '<p class="title">' + escapeHtml(n.name) + '</p>' +
        '<p>' + escapeHtml(n.notes || "") + '</p>' +
        areaBtn +
        '<div class="actions"><button type="button" class="small-danger" data-mode="dm" data-place-delete="' + n.id + '">Delete</button></div></div>';
    }).join("");
    list.querySelectorAll("[data-area-map]").forEach(function (btn) {
      btn.addEventListener("click", function (e) {
        e.stopPropagation();
        openLightbox(btn.dataset.areaMap);
      });
    });
    list.querySelectorAll("[data-place-delete]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        if (!(await appConfirm("Delete this place?"))) return;
        await db.from("npcs").delete().eq("campaign_id", campaignId()).eq("id", btn.dataset.placeDelete);
        loadMapView();
      });
    });
  }

  // Painting the fog mask (v326, Nathan): the DM's brush is one
  // square, a feathered circle per square (see renderMapFog).
  // Reveal paints a hole, Hide paints fog back on (erasing). The
  // underlying data is still one revealed-cells row per square, so
  // persistence, copy-over and Clear all work exactly as before;
  // only the interaction is a brush stroke instead of toggling
  // tiles one tap at a time. A stroke paints each square once
  // (paintStroke.seen), so dragging back over a square does not
  // re-write it, and a failed write is left unmarked so the next
  // pass over it retries. The mask is redrawn after each painted
  // square, so the hole appears under the brush as you drag.
  var paintStroke = null;
  async function paintMapCell(x, y, reveal) {
    var key = x + "," + y;
    if (reveal && mapCells[key]) return;
    if (!reveal && !mapCells[key]) return;
    if (paintStroke && paintStroke.seen[key]) return;
    if (paintStroke) paintStroke.seen[key] = true;
    var res = await db.from("map_cells").upsert({ campaign_id: campaignId(), map_id: currentMapId, x: x, y: y, revealed: reveal }, { onConflict: "map_id,x,y" });
    if (res.error) {
      if (paintStroke) delete paintStroke.seen[key];
      appAlert(reveal ? "Could not reveal that square. Check the connection and try again." : "Could not cover that square again. Check the connection and try again.");
      return;
    }
    if (reveal) mapCells[key] = true; else delete mapCells[key];
    renderMapFog();
  }

  async function onMapCellClick(x, y, fx, fy) {
    if (!configured) return setupNeeded();
    var key = x + "," + y;
    closeMapTooltip();
    if (suppressMapClick) return;
    if ((mapMode === "reveal" || mapMode === "hide" || mapMode === "marker") && !mapEdit) return;
    if (mapMode === "measure") {
      if (!measureA || measureB) {
        measureA = { x: x, y: y };
        measureB = null;
      } else {
        measureB = { x: x, y: y };
      }
      renderMeasure();
      return;
    }
    if (mapMode === "reveal") {
      await paintMapCell(x, y, true);
    } else if (mapMode === "hide") {
      await paintMapCell(x, y, false);
    } else if (mapMode === "marker") {
      if (!mapCells[key]) {
        appAlert("Reveal this area first, then you can mark a place on it.");
        return;
      }
      var label = await appPrompt("Place name:");
      if (!label || !label.trim()) return;
      var kindInput = await appPrompt("Kind (" + MAP_KINDS.join(", ") + "). Leave blank for a plain dot:", "Place");
      var kind = normMapKind(kindInput);
      // Place at the exact tapped point inside the square, not the
      // square centre, so a place can sit on its feature (a riverbank,
      // a road). Falls back to the centre for calls without a point.
      var px = (typeof fx === "number") ? fx : x + 0.5;
      var py = (typeof fy === "number") ? fy : y + 0.5;
      var resMark = await db.from("map_markers").insert({ campaign_id: campaignId(),  map_id: currentMapId, x: px, y: py, label: label.trim(), kind: kind });
      if (resMark.error) {
        appAlert("Could not add the place. Check the connection and try again.");
        return;
      }
      loadMapView();
    }
  }

  function markerAt(x, y) {
    // A marker lives in a square if its precise point falls inside it.
    return mapMarkers.find(function (m) { return Math.floor(m.x) === Math.floor(x) && Math.floor(m.y) === Math.floor(y); });
  }

  function pointName(p) {
    var mk = markerAt(p.x, p.y);
    return mk ? mk.label : "Square (" + p.x + ", " + p.y + ")";
  }

  function renderMeasure() {
    var svg = $("map-measure-svg");
    var text = $("map-measure-text");
    if (!svg || !text) return;
    if (!measureA) {
      svg.innerHTML = "";
      text.textContent = "Tap Measure, then tap two squares or places to see distance and travel time.";
      return;
    }
    var ax = (fineCoord(measureA.x) / MAP_COLS * 100).toFixed(2);
    var ay = (fineCoord(measureA.y) / MAP_ROWS * 100).toFixed(2);
    var shapes = '<circle cx="' + ax + '%" cy="' + ay + '%" r="6" class="measure-dot"/>';
    if (measureB) {
      var bx = (fineCoord(measureB.x) / MAP_COLS * 100).toFixed(2);
      var by = (fineCoord(measureB.y) / MAP_ROWS * 100).toFixed(2);
      shapes += '<line x1="' + ax + '%" y1="' + ay + '%" x2="' + bx + '%" y2="' + by + '%" class="measure-line"/>' +
        '<circle cx="' + bx + '%" cy="' + by + '%" r="6" class="measure-dot"/>';
      var dx = measureB.x - measureA.x;
      var dy = measureB.y - measureA.y;
      var squares = Math.sqrt(dx * dx + dy * dy);
      var miles = squares * milesPerSquare;
      text.textContent = pointName(measureA) + " to " + pointName(measureB) + ": " +
        Math.round(miles) + " miles (" + squares.toFixed(1) + " squares). On foot by road: " + (miles / 24).toFixed(1) +
        " days. Rough country: " + (miles / 12).toFixed(1) + " days. On horseback: " + (miles / 30).toFixed(1) + " days.";
    } else {
      text.textContent = pointName(measureA) + " set. Tap a second square or place.";
    }
    svg.innerHTML = shapes;
  }

  // Where the party is, as a fraction of the map (0-1). Used to
  // centre the view when zooming. Falls back to the first marker,
  // then the middle of the map.
  function partyMapPoint() {
    var mk = null;
    if (partyLocations && partyLocations.length) {
      var loc = partyLocations[0];
      mk = mapMarkers.find(function (m) { return m.id === loc.marker_id; });
    }
    if (!mk && mapMarkers && mapMarkers.length) mk = mapMarkers[0];
    if (mk) return { fx: fineCoord(mk.x) / MAP_COLS, fy: fineCoord(mk.y) / MAP_ROWS };
    return { fx: 0.5, fy: 0.5 };
  }

  // Full-screen fit: how wide the map is at zoom 1, as a fraction
  // of the viewport width. The map is 3:2 (MAP_COLS/MAP_ROWS). In
  // full screen the script reads the screen aspect ratio and fits
  // the limiting dimension: on a wide screen the height limits, so
  // the map is narrower than the viewport; on a tall screen the
  // width limits and the fraction is 1. Outside full screen the map
  // is always full viewport width, so the fraction is 1. Centring
  // in the slack dimension is margin auto on the wrap (see
  // styles.css).
  function mapFitScale() {
    var view = $("map-view");
    var viewport = $("map-viewport");
    if (!view || !viewport || !view.classList.contains("map-fullscreen")) return 1;
    var vw = viewport.clientWidth;
    var vh = viewport.clientHeight;
    if (!vw || !vh) return 1;
    var screenAspect = vw / vh;
    var mapAspect = MAP_COLS / MAP_ROWS;
    return screenAspect >= mapAspect ? mapAspect / screenAspect : 1;
  }

  function centerMapOnParty() {
    var viewport = $("map-viewport");
    if (!viewport || mapZoom <= 1) return;
    var pt = partyMapPoint();
    var contentW = viewport.clientWidth * mapZoom * mapFitScale();
    var contentH = contentW * 2 / 3;
    viewport.scrollLeft = Math.max(0, pt.fx * contentW - viewport.clientWidth / 2);
    viewport.scrollTop = Math.max(0, pt.fy * contentH - viewport.clientHeight / 2);
  }

  function applyMapZoom(centerOnParty) {
    var wrap = $("map-wrap");
    if (!wrap) return;
    // Zoom by resizing the wrap, not transform: scale(). A transform
    // scales the 1px grid borders too, so at 1.5x/2x they land on
    // fractional pixels and the grid goes uneven, and the markers
    // balloon with it. Resizing keeps borders at 1px and markers at
    // their fixed size, and the grid stays even at every zoom.
    // In full screen the base width is the fitted size (see
    // mapFitScale), so zoom 1 fills the screen instead of
    // overflowing it.
    wrap.style.transform = "";
    wrap.style.width = (mapZoom * mapFitScale() * 100) + "%";
    var label = $("map-zoom-level");
    if (label) label.textContent = mapZoom.toFixed(1) + "x";
    if (centerOnParty) centerMapOnParty();
    renderMapFog();
  }

  function setMapZoom(z, smooth) {
    mapZoom = Math.min(3, Math.max(1, smooth ? z : Math.round(z * 2) / 2));
    // Pinch zoom (smooth) centres on the pinch point itself, in
    // initMapGestures below. Button and wheel zoom centre on the party.
    applyMapZoom(!smooth);
  }

  async function addMap(e) {
    e.preventDefault();
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // maps are DM-only
    var name = $("new-map-name").value.trim();
    if (!name) return;
    var imageUrl = $("new-map-image").value.trim() || null;
    var res = await db.from("maps").insert({ campaign_id: campaignId(),  name: name, image_url: imageUrl }).select().single();
    if (res.error || !res.data) {
      appAlert("Could not add the map. Check the connection and try again.");
      return;
    }
    $("new-map-name").value = "";
    $("new-map-image").value = "";
    currentMapId = res.data.id;
    loadMaps();
  }

  // The world-map switcher on the Maps tab (v285, DM-only). It
  // adds the picked world's map to this campaign and opens it, or
  // just opens it when that world is already added. Nothing is
  // removed or re-pointed: the campaign's other maps, their
  // markers, and the fog on them all stay exactly as they were,
  // so switching worlds never strands a location that pointed at
  // the old world.
  function syncWorldMapSwitch() {
    var sel = $("world-map-switch");
    if (!sel) return;
    var current = "valenor";
    (mapsList || []).forEach(function (m) {
      var wid = storyWorldMapId(m);
      if (wid && currentMapId && String(m.id) === String(currentMapId)) current = wid;
    });
    if (current === "valenor") {
      (mapsList || []).forEach(function (m) {
        var wid = storyWorldMapId(m);
        if (wid) current = wid;
      });
    }
    sel.innerHTML = worldMapOptionsHtml(current);
  }
  // Open a world on this campaign, creating its map row when this
  // campaign does not have it yet. A row created here carries the
  // table's existing state for that world (see
  // copyTableWorldState), so switching away and back never wipes
  // what the party uncovered.
  async function switchWorldMapTo(worldId) {
    if (!configured) return setupNeeded();
    if (!isActingDm()) return; // maps are DM-only
    var w = worldMapById(worldId || "valenor");
    var existing = null;
    (mapsList || []).forEach(function (m) { if (storyWorldMapId(m) === w.id) existing = m; });
    if (existing) {
      currentMapId = existing.id;
      loadMaps();
      return;
    }
    var res = await db.from("maps").insert({ campaign_id: campaignId(), name: w.name, image_url: w.file }).select().single();
    if (res.error || !res.data) {
      appAlert("Could not switch the world map. Check the connection and try again.");
      return;
    }
    await copyTableWorldState(res.data.id, w.id, campaignId());
    currentMapId = res.data.id;
    loadMaps();
  }
  async function switchWorldMap(e) {
    if (e) e.preventDefault();
    var sel = $("world-map-switch");
    switchWorldMapTo(sel ? sel.value : "valenor");
  }

  // "Worlds on this table" (v317): the Maps settings section.
  // One row per world, for THIS table: what the party has uncovered
  // on that world across all its stories, which story last played
  // there, and whether the DM saved it for later. Persistence is
  // automatic (see copyTableWorldState) — the "Save for later" mark
  // is a bookmark, stored in table_saved_maps, so a world the DM
  // means to return to is listed first and easy to find again.
  // Counts take the most-explored row of each world, not the sum:
  // the same world on two stories is the same ground.
  async function loadTableWorlds() {
    var box = $("map-worlds-list");
    if (!box) return;
    var pid = tableId();
    if (!pid) { box.innerHTML = '<p class="empty">No table selected.</p>'; return; }
    box.innerHTML = '<p class="empty">Loading worlds…</p>';
    try {
      var camps = (myCampaigns || []).filter(function (c) { return c.party_id === pid; });
      var campNames = {};
      camps.forEach(function (c) { campNames[c.id] = c.name; });
      var campIds = camps.map(function (c) { return c.id; });
      var rows = [];
      if (campIds.length) {
        var mapsRes = await db.from("maps").select("id,campaign_id,image_url,created_at").in("campaign_id", campIds).order("created_at", { ascending: true });
        if (!mapsRes.error && mapsRes.data) rows = mapsRes.data;
      }
      var byWorld = {};
      WORLD_MAPS.forEach(function (w) { byWorld[w.id] = { world: w, maps: [], revealed: 0, markers: 0, visited: 0, lastCampaign: "" }; });
      rows.forEach(function (m) {
        var wid = storyWorldMapId(m);
        if (!wid || !byWorld[wid]) return;
        byWorld[wid].maps.push(m);
        byWorld[wid].lastCampaign = campNames[m.campaign_id] || byWorld[wid].lastCampaign;
      });
      for (var i = 0; i < rows.length; i++) {
        var wid2 = storyWorldMapId(rows[i]);
        if (!wid2 || !byWorld[wid2]) continue;
        var cellsRes = await db.from("map_cells").select("id").eq("map_id", rows[i].id).eq("revealed", true);
        var n = (!cellsRes.error && cellsRes.data) ? cellsRes.data.length : 0;
        if (n > byWorld[wid2].revealed) byWorld[wid2].revealed = n;
        var mkRes = await db.from("map_markers").select("id,visited").eq("map_id", rows[i].id);
        var mk = (!mkRes.error && mkRes.data) ? mkRes.data : [];
        if (mk.length > byWorld[wid2].markers) byWorld[wid2].markers = mk.length;
        var vis = 0;
        mk.forEach(function (m2) { if (m2.visited) vis++; });
        if (vis > byWorld[wid2].visited) byWorld[wid2].visited = vis;
      }
      var saved = {};
      var savedRes = await db.from("table_saved_maps").select("world_id").eq("party_id", pid);
      if (!savedRes.error && savedRes.data) savedRes.data.forEach(function (s) { saved[s.world_id] = true; });
      var dm = isActingDm();
      var ordered = WORLD_MAPS.slice().sort(function (a, b) {
        return ((saved[b.id] ? 1 : 0) - (saved[a.id] ? 1 : 0)) || ((byWorld[b.id].maps.length ? 1 : 0) - (byWorld[a.id].maps.length ? 1 : 0));
      });
      box.innerHTML = ordered.map(function (w) {
        var st = byWorld[w.id];
        var has = st.maps.length > 0;
        var status = !has ? "Not started on this table" : (saved[w.id] ? "Saved for later" : "Explored on this table");
        var line = '<p class="meta">' + escapeHtml(status) +
          (has ? " · " + st.revealed + " squares uncovered · " + st.markers + " places (" + st.visited + " visited)" : "") +
          (st.lastCampaign ? " · Last played in " + escapeHtml(st.lastCampaign) : "") + "</p>";
        var btns = "";
        if (dm) {
          btns = '<div class="actions">' +
            '<button type="button" data-world-open="' + w.id + '">' + (has ? "Open" : "Start here") + "</button>" +
            (saved[w.id]
              ? '<button type="button" data-world-unsave="' + w.id + '">Remove saved</button>'
              : '<button type="button" data-world-save="' + w.id + '">Save for later</button>') +
            (has ? '<button type="button" class="small-danger" data-world-clear="' + w.id + '">Clear data</button>' : "") +
            "</div>";
        }
        return '<div class="card"><p class="title">' + escapeHtml(w.name) + "</p>" + line + btns + "</div>";
      }).join("") || '<p class="empty">No worlds yet.</p>';
      box.querySelectorAll("[data-world-open]").forEach(function (btn) {
        btn.addEventListener("click", function () { switchWorldMapTo(btn.dataset.worldOpen); });
      });
      box.querySelectorAll("[data-world-save]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          var r = await db.from("table_saved_maps").insert({ party_id: pid, world_id: btn.dataset.worldSave, saved_by: currentUser ? currentUser.id : null });
          if (r.error) { appAlert("Could not save that world. Check the connection and try again."); return; }
          loadTableWorlds();
        });
      });
      box.querySelectorAll("[data-world-unsave]").forEach(function (btn) {
        btn.addEventListener("click", async function () {
          await db.from("table_saved_maps").delete().eq("party_id", pid).eq("world_id", btn.dataset.worldUnsave);
          loadTableWorlds();
        });
      });
      box.querySelectorAll("[data-world-clear]").forEach(function (btn) {
        btn.addEventListener("click", function () { clearTableWorld(btn.dataset.worldClear); });
      });
    } catch (e) {
      box.innerHTML = '<p class="error">Could not load worlds.</p>';
    }
  }

  // Clear one world's data for this table (DM-only, confirmed).
  // Fog goes back over every uncovered square and every place
  // becomes unvisited, on every story on this table. The places
  // themselves stay on the map — Milo and Sylvie do not forget a
  // place exists, they just have not been back to it — and the
  // saved-for-later mark is removed with the data.
  async function clearTableWorld(worldId) {
    var w = worldMapById(worldId);
    if (!w || !tableId()) return;
    if (!(await appConfirm("Clear " + w.name + " for this table? Every uncovered square goes back under fog and every place becomes unvisited, on every story on this table. The places themselves stay on the map. This cannot be undone.", "Clear it", "Keep it"))) return;
    var camps = (myCampaigns || []).filter(function (c) { return c.party_id === tableId(); });
    var campIds = camps.map(function (c) { return c.id; });
    if (!campIds.length) return;
    var mapsRes = await db.from("maps").select("id,image_url").in("campaign_id", campIds);
    var rows = (!mapsRes.error && mapsRes.data) ? mapsRes.data.filter(function (m) { return storyWorldMapId(m) === worldId; }) : [];
    var cellsCleared = 0, placesReset = 0, failed = 0;
    for (var i = 0; i < rows.length; i++) {
      var cntRes = await db.from("map_cells").select("id").eq("map_id", rows[i].id).eq("revealed", true);
      var n = (!cntRes.error && cntRes.data) ? cntRes.data.length : 0;
      var dRes = await db.from("map_cells").delete().eq("map_id", rows[i].id).eq("revealed", true);
      if (dRes.error) { failed++; continue; }
      cellsCleared += n;
      var uRes = await db.from("map_markers").update({ visited: false }).eq("map_id", rows[i].id).eq("visited", true).select("id");
      if (!uRes.error && uRes.data) placesReset += uRes.data.length;
    }
    await db.from("table_saved_maps").delete().eq("party_id", tableId()).eq("world_id", worldId);
    await appAlert(failed
      ? "Cleared what could be cleared on " + w.name + " (" + cellsCleared + " squares, " + placesReset + " places), but " + failed + " map row(s) could not be cleared — the DM may not have rights on an older story. The rest is unchanged."
      : "Cleared " + w.name + ": " + cellsCleared + " squares back under fog, " + placesReset + " places unvisited.");
    loadMaps();
  }

  // ---------- Campaigns ----------

  async function loadCampaigns() {
    var current = $("campaigns-current");
    var list = $("campaigns-list");
    var membersBox = $("campaign-members");
    var account = $("campaigns-account");
    if (!list) return;
    if (account) account.textContent = currentUser ? ("Signed in as " + currentUser.email) : "";
    if (current) {
      current.innerHTML = currentCampaign
        ? '<div class="card"><p class="title">' + escapeHtml(currentCampaign.name) + '</p><p class="meta">Your role: ' + escapeHtml(currentRole || "player") + (currentParty ? ' · Party: ' + escapeHtml(currentParty.name) : '') + '</p></div>'
        : '<p class="empty">No campaign selected.</p>';
    }
    await loadInviteSection();
    await loadBoardListingSection();
    await loadPartiesSection();
    loadRenameSection();
    loadBackgroundTestSection();
    list.innerHTML = myCampaigns.map(function (c) {
      var role = "";
      myMemberships.forEach(function (m) { if (m.campaign_id === c.id) role = m.role; });
      var active = currentCampaign && c.id === currentCampaign.id;
      var party = campaignParty(c);
      var stateNote = "";
      var switchBtn = "";
      var leaveBtn = "";
      if (party) {
        // In a party, the DM sets the active campaign. A player sees
        // only whether a campaign is the party's current one; the DM
        // also sees when one is ended.
        stateNote = ' · Party: ' + escapeHtml(party.name);
        if (active) stateNote += ' · Current campaign';
        else if (c.completed_at && isPartyDm(party.id)) stateNote += ' · Ended';
        if (!active && !c.completed_at && isPartyDm(party.id)) {
          switchBtn = '<div class="actions"><button type="button" data-switch-campaign="' + c.id + '">Switch to this campaign</button></div>';
        }
      } else {
        if (!active) {
          switchBtn = '<div class="actions"><button type="button" data-switch-campaign="' + c.id + '">Switch to this campaign</button></div>';
        }
      }
      // Every card is one room, so this is always the room-leave
      // flow (rooms rule, 2026-12-04). Leaving a room never touches
      // another room; the group-level Leave party action lives on
      // the party card.
      leaveBtn = '<div class="actions"><button type="button" class="small-danger" data-leave-campaign="' + c.id + '">Leave campaign</button></div>';
      return '<div class="card"><p class="title">' + escapeHtml(c.name) + '</p>' +
        '<p class="meta">Your role: ' + escapeHtml(role || "player") + (active && !party ? ' · Current campaign' : '') + stateNote + '</p>' +
        switchBtn + leaveBtn +
        '</div>';
    }).join("") || '<p class="empty">No campaigns yet.</p>';
    list.querySelectorAll("[data-switch-campaign]").forEach(function (btn) {
      btn.addEventListener("click", function () { switchCampaign(btn.dataset.switchCampaign); });
    });
    list.querySelectorAll("[data-leave-campaign]").forEach(function (btn) {
      btn.addEventListener("click", function () { leaveCampaignFlow(btn.dataset.leaveCampaign); });
    });
    // Members of this campaign, for the DM to manage. Emails are not
    // visible to the app (auth users are not queryable), so members show
    // by their profile display name (gamer tag), or "Player" when they
    // have not set one, with "you" for the signed-in user. Your own role cannot be changed here, so the owner seat cannot be given
    // away by accident; handing it over needs a database edit for now.
    if (membersBox) {
      if (!isDm()) {
        membersBox.innerHTML = '<p class="hint">Only the DM can see and change members.</p>';
      } else {
        var mRes = await db.from("campaign_members").select("user_id, role").eq("campaign_id", campaignId());
        var rows = (!mRes.error && mRes.data) ? mRes.data : [];
        await loadProfileNames(rows.map(function (m) { return m.user_id; }));
        membersBox.innerHTML = rows.map(function (m) {
          var you = currentUser && m.user_id === currentUser.id;
          var labelHtml = you ? "You" : escapeHtml(profileName(m.user_id));
          var sel = '<select data-member-role="' + m.user_id + '"' + (you ? ' disabled' : '') + '>' +
            ["owner", "dm", "player"].map(function (r) {
              return '<option value="' + r + '"' + (m.role === r ? " selected" : "") + '>' + r + '</option>';
            }).join("") + '</select>';
          return '<div class="card"><p class="title">' + labelHtml + '</p><p class="meta">Role: ' + sel + '</p></div>';
        }).join("") || '<p class="empty">No members yet.</p>';
        membersBox.querySelectorAll("[data-member-role]").forEach(function (sel) {
          sel.addEventListener("change", async function () {
            var uid = sel.dataset.memberRole;
            var res = await db.from("campaign_members").update({ role: sel.value }).eq("campaign_id", campaignId()).eq("user_id", uid);
            if (res.error) {
              appAlert("Could not change that role. Check the connection and try again.");
              loadCampaigns();
            }
          });
        });
      }
    }
    // Which character is mine in this campaign. The DM uses this to know
    // whose sheet you may edit, and the dice roller uses it to name you.
    // Only my own characters are listed: another player's character is
    // never mine, so it does not appear here at all.
    var mySel = $("my-character-select");
    if (mySel) {
      var ownRes = await db.from("characters").select("player, name, user_id, join_mode").eq("party_id", tableId()).eq("dismissed", false);
      var players = [];
      var queryFailed = false;
      if (!ownRes.error && ownRes.data) {
        ownRes.data.forEach(function (c) {
          if (isNpcPlayer(c.player)) return;
          if (c.join_mode === "pending") return;
          if (currentUser && c.user_id && c.user_id !== currentUser.id) return;
          players.push({ player: c.player, label: c.name || c.player });
        });
      } else {
        queryFailed = true;
      }
      if (queryFailed && charPlayers.length) {
        players = charPlayers.slice();
      }
      mySel.innerHTML = '<option value="">No character yet</option>' + players.map(function (p) {
        var c = charByPlayer[p.player];
        var name = c && c.name ? c.name : p.label;
        return '<option value="' + escapeHtml(p.player) + '">' + escapeHtml(name) + '</option>';
      }).join("");
      var mine = myPlayerKey() || "";
      mySel.value = mine;
      if (mySel.value !== mine) mySel.value = "";
    }
  }

  // ---------- live updates ----------

  var liveChannel = null;

  function setLiveStatus(text, ok) {
    var el = $("live-status");
    if (!el) return;
    el.textContent = "Live updates: " + text;
    el.classList.toggle("live-on", !!ok);
    el.classList.toggle("live-off", !ok);
  }

  function subscribeLive() {
    if (!configured || !db) {
      setLiveStatus("off (setup not finished)", false);
      return;
    }
    var tables = {
      messages: function () { loadMessages(); loadAiChat(); },
      log_entries: function () { loadLogEntries(); loadCurrentArea(); },
      // Step 3: a character change refreshes both the Characters tab
      // and the home sheet (my card lives on Home too). A log entry
      // refreshes the cards as well: a cantrip changes no character
      // row, so it would not arrive through the characters event.
      // A combatant change refreshes the cards too, so the in-combat
      // HP and the card HP buttons follow the tracker.
      characters: function () { loadCharacters(); loadHomeParty(); },
      character_changes: onCharacterChange,
      quests: loadQuests,
      npcs: loadNpcs,
      rolls: refreshRollsList,
      combatants: function () { loadCombatants(); loadCharacters(); loadHomeParty(); },
      battle_state: onBattleState,
      music_state: loadMusicState,
      maps: loadMaps,
      map_cells: loadMapView,
      map_markers: loadMapView,
      party_locations: function () { loadPartyLocations(); loadCurrentArea(); },
      area_markers: loadAreaMarkers,
      // DM controls (v225): a fired animation. The row carries the
      // text and effect, so the render needs nothing else.
      dm_events: onDmEvent
    };
    liveChannel = db.channel("hub-live");
    // DM controls (v225): dm_events is INSERT-only for playback, so
    // the ON DELETE SET NULL flip on an old row (when a preset is
    // deleted) never replays it as a new animation.
    var tableEvents = { dm_events: ["INSERT"] };
    Object.keys(tables).forEach(function (table) {
      var events = tableEvents[table] || ["INSERT", "UPDATE", "DELETE"];
      events.forEach(function (event) {
        // Only this campaign's rows: another campaign's changes must
        // not reload our data (see PHASE-1-DESIGN.md, Step 2). The
        // payload is passed through so the DM-controls handlers can
        // animate the exact row that just arrived (v225).
        var filter = (table === "characters")
          ? "party_id=eq." + tableId()
          : "campaign_id=eq." + campaignId();
        liveChannel.on("postgres_changes", { event: event, schema: "public", table: table, filter: filter }, function (payload) {
          tables[table](payload);
        });
        if (table === "character_changes" && tableId()) {
          // Between-story rows carry party_id and no campaign_id.
          liveChannel.on("postgres_changes", { event: event, schema: "public", table: table, filter: "party_id=eq." + tableId() }, function (payload) {
            if (payload && payload.new && payload.new.campaign_id) return; // story row already delivered
            tables[table](payload);
          });
        }
      });
    });
    liveChannel.subscribe(function (status) {
      if (status === "SUBSCRIBED") {
        setLiveStatus("on", true);
      } else {
        setLiveStatus("off (refreshing every 15 seconds)", false);
      }
    });
  }

  // ---------- image lightbox ----------

  function openLightbox(src) {
    var box = $("image-lightbox");
    var img = $("lightbox-img");
    if (!box || !img || !src) return;
    img.src = src;
    box.classList.remove("hidden");
  }

  function closeLightbox() {
    var box = $("image-lightbox");
    if (box) box.classList.add("hidden");
    var img = $("lightbox-img");
    if (img) img.src = "";
  }

  // ---------- edit-list mode ----------

  function setNpcsEdit(on) {
    npcsEdit = on;
    var tab = $("tab-npcs");
    if (tab) tab.classList.toggle("editing", on);
    var form = $("npc-form");
    if (form) form.classList.toggle("hidden", !on);
    var btn = $("npcs-edit-toggle");
    if (btn) btn.textContent = on ? "Done" : "Edit list";
  }

  function setPlacesEdit(on) {
    placesEdit = on;
    var view = $("map-view");
    if (view) view.classList.toggle("editing", on);
    var btn = $("places-edit-toggle");
    if (btn) btn.textContent = on ? "Done" : "Edit list";
    renderMapMarkers();
    renderUnmarkedPlaces();
    renderAreaTokens();
  }

  function setQuestsEdit(on) {
    if (on && !isActingDm()) return; // quests are DM-only
    questsEdit = on;
    var tab = $("tab-quests");
    if (tab) tab.classList.toggle("editing", on);
    var form = $("quest-form");
    if (form) form.classList.toggle("hidden", !on);
    var btn = $("quests-edit-toggle");
    if (btn) btn.textContent = on ? "Done" : "Edit list";
  }

  // ---------- tap tick (haptic feedback, v206) ----------
  // One short tick per button tap, so a tap feels answered under the
  // thumb the way it does in a native app. The tick is garnish only:
  // the button rule still requires every tap to give visible
  // feedback, because desktop users, iPhone users on some controls,
  // and anyone with haptics off will not feel it.
  //
  // Android / Chromium: navigator.vibrate(15), guarded so it is a
  // silent no-op where the API is absent (iOS, desktop, Firefox).
  // It must run synchronously inside the tap handler, before any
  // await: once execution goes async the gesture token expires and
  // the call is silently ignored. One delegated capture listener on
  // document covers every button, static and rendered later.
  //
  // iPhone / Safari: Apple never shipped navigator.vibrate and
  // WebKit opposes it, so a function call cannot reach the Taptic
  // Engine. The only path is a real tap on a native switch control:
  // Safari 17.4 added <input type="checkbox" switch>, and toggling
  // it plays one system tick. Since iOS 26.5 WebKit requires the
  // tap to be a trusted user event, so a scripted click no longer
  // ticks. Each wired button therefore carries a transparent label
  // over it with a hidden switch input inside; the user's own tap
  // lands on the label, forwards a trusted click to the switch, and
  // the switch ticks. The label's click still bubbles to the button,
  // so the button's own handler fires exactly once; the input's own
  // click is stopped before it can bubble up and fire it a second
  // time. One fixed tick per tap, no pattern, no strength control.
  // The input has no name, so it never ends up in a form submission,
  // and it is kept out of the tab order. Outside iOS the overlay is
  // inert: the tap just toggles a hidden checkbox nobody sees.
  function hapticTick() {
    try {
      if (typeof navigator === "undefined" || typeof navigator.vibrate !== "function") return false;
      if (navigator.userActivation && !navigator.userActivation.hasBeenActive) return false;
      return navigator.vibrate(15);
    } catch (e) {
      return false; // feedback is never worth an exception
    }
  }

  // Buttons the iOS overlay must never cover: the lightbox close
  // button (its handler checks e.target.id, and with a label on top
  // the target would be the label, so the tap would not close it),
  // and any button holding an <img> (a tap on the image opens the
  // lightbox through a delegated listener that checks the target is
  // an IMG; a label on top would swallow that). Disabled buttons
  // are skipped too, so a tap on a button that does nothing cannot
  // tick. Submit and reset buttons are skipped as well: a submit
  // button has no click listener, it relies on the button's own
  // activation behavior to submit its form, and a label inside the
  // button has its own activation behavior that consumes the tap,
  // so the form never submits (the dice Roll button did nothing at
  // all in v206-v208). Everywhere else the overlay is safe: the
  // app's handlers read the button through closures or closest(),
  // never through e.target identity.
  function hapticOverlayAllowed(btn) {
    if (!btn || btn.disabled) return false;
    if (btn.id === "lightbox-close") return false;
    if (btn.closest("#image-lightbox")) return false;
    if (btn.querySelector("img")) return false;
    // A working button beats a tick. The Android tick still fires
    // for submit buttons through the delegated capture-phase
    // listener, which does not need the overlay.
    if (btn.type === "submit" || btn.type === "reset") return false;
    return true;
  }

  function addHapticOverlay(btn) {
    if (!btn || btn.querySelector("label.haptic-tick")) return;
    if (!hapticOverlayAllowed(btn)) return;
    // The label is positioned against the button, so the button needs
    // a positioning context, but only when it does not already have
    // one: setting relative on a fixed floating button would unpin it.
    try {
      if (window.getComputedStyle(btn).position === "static") btn.classList.add("haptic-tick-host");
    } catch (e) {
      btn.classList.add("haptic-tick-host");
    }
    var label = document.createElement("label");
    label.className = "haptic-tick";
    label.setAttribute("aria-hidden", "true");
    var input = document.createElement("input");
    input.setAttribute("type", "checkbox");
    input.setAttribute("switch", "");
    input.tabIndex = -1;
    // The label forwards its click to the input; stop that second
    // click here so the button's handler fires once, from the tap.
    input.addEventListener("click", function (e) { e.stopPropagation(); });
    label.appendChild(input);
    btn.appendChild(label);
  }

  function wireHaptics(root) {
    if (!root || !root.querySelectorAll) return;
    if (root.tagName === "BUTTON") addHapticOverlay(root);
    root.querySelectorAll("button").forEach(addHapticOverlay);
  }

  function initHaptics() {
    // Android tick for every button tap, including buttons rendered
    // later. Capture phase, so it runs synchronously inside the
    // gesture, before the button's own handler and before any await.
    document.addEventListener("click", function (e) {
      var t = e.target;
      if (t && t.closest && t.closest("button")) hapticTick();
    }, true);
    // iOS tick: overlay every button already on the page, then keep
    // wiring buttons as the app renders them (tabs, cards, pinned
    // buttons, popups). The check inside addHapticOverlay keeps this
    // idempotent, so the observer firing on the overlay's own
    // insertion is harmless.
    wireHaptics(document.body);
    if (window.MutationObserver) {
      var hapticObserver = new MutationObserver(function (mutations) {
        mutations.forEach(function (m) {
          m.addedNodes.forEach(function (node) {
            if (node.nodeType === 1) wireHaptics(node);
          });
        });
      });
      hapticObserver.observe(document.body, { childList: true, subtree: true });
    }
  }

  // ---------- init ----------

  function initApp() {
    initHaptics();
    initDb();
    subscribeLive();
    preloadBackgrounds();
    document.querySelectorAll("[data-bg-test]").forEach(function (btn) {
      btn.addEventListener("click", function () { setBackgroundTest(btn.dataset.bgTest); });
    });
    updateBgTestButtons();

    // ---------- floating hamburger menu ----------
    // The tab grid is gone. One button floats bottom-right; tapping it
    // opens a panel with the same tabs. Tapping a tab switches to it
    // and closes the menu; tapping outside, or Escape, closes it too.
    var menuBtn = $("menu-btn");
    var navMenu = $("nav-menu");
    var menuBackdrop = $("menu-backdrop");
    function closeMenu() {
      if (!navMenu) return;
      navMenu.classList.add("hidden");
      menuBackdrop.classList.add("hidden");
      menuBtn.classList.remove("open");
      menuBtn.setAttribute("aria-expanded", "false");
      menuBtn.setAttribute("aria-label", "Open menu");
      // Closing the main menu collapses every submenu, so the next
      // open always starts with all groups collapsed. Every close
      // path goes through here (backdrop, Escape, tab tap, mode
      // switch, dice button), so no group stays expanded across
      // a close and reopen.
      navMenu.querySelectorAll(".nav-menu-sub").forEach(function (sub) {
        sub.classList.remove("open");
        var t = sub.querySelector(".nav-menu-sub-toggle");
        if (t) t.setAttribute("aria-expanded", "false");
      });
    }
    function toggleMenu() {
      if (navMenu.classList.contains("hidden")) {
        closeMusicPanel();
        closeAiChatPanel();
        closeSpellbookPanel();
        closeDmPanel();
        navMenu.classList.remove("hidden");
        menuBackdrop.classList.remove("hidden");
        menuBtn.classList.add("open");
        menuBtn.setAttribute("aria-expanded", "true");
        menuBtn.setAttribute("aria-label", "Close menu");
        // Submenus always start collapsed when the menu opens.
        // Nothing auto-expands, not even the group holding the active
        // tab or mode; the user opens a group by tapping its header.
        var subs = navMenu.querySelectorAll(".nav-menu-sub");
        subs.forEach(function (sub) {
          sub.classList.remove("open");
          var t = sub.querySelector(".nav-menu-sub-toggle");
          if (t) t.setAttribute("aria-expanded", "false");
        });
      } else {
        closeMenu();
      }
    }
    menuBtn.addEventListener("click", toggleMenu);
    menuBackdrop.addEventListener("click", function () { closeMenu(); closeMusicPanel(); closeAiChatPanel(); closeSpellbookPanel(); closeDmPanel(); closeNotificationsPanel(); });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") { closeMenu(); closeMusicPanel(); closeAiChatPanel(); closeSpellbookPanel(); closeDmPanel(); closeNotificationsPanel(); }
    });

    // Buttons with no data-tab (Sign out) get their own handlers
    // below; they are not tabs.
    document.querySelectorAll(".tab-btn").forEach(function (btn) {
      if (!btn.dataset.tab) return;
      btn.addEventListener("click", function () { switchTab(btn.dataset.tab); closeMenu(); closeSpellbookPanel(); closeDmPanel(); closeNotificationsPanel(); });
    });

    // Home tab quick buttons: Board, Dice, Maps, Campaign Log.
    document.querySelectorAll("[data-home-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () { switchTab(btn.dataset.homeTab); });
    });

    // Collapsing submenu headers: tapping a group header expands or
    // collapses just that group; the other groups are untouched.
    document.querySelectorAll(".nav-menu-sub-toggle").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var sub = btn.closest(".nav-menu-sub");
        if (!sub) return;
        var open = sub.classList.toggle("open");
        btn.setAttribute("aria-expanded", open ? "true" : "false");
      });
    });

    // ---------- floating dice button ----------
    // A smaller floating button directly above the hamburger button,
    // so the dice roller is one tap away from any tab. It carries no
    // data-mode tag, so it is visible in every mode, and tapping it
    // closes the menu (if open) and jumps to the Dice tab.
    var diceBtn = $("dice-btn");
    if (diceBtn) {
      diceBtn.addEventListener("click", function () { switchTab("dice"); closeMenu(); closeMusicPanel(); closeAiChatPanel(); closeSpellbookPanel(); closeDmPanel(); closeNotificationsPanel(); });
    }

    // A smaller floating button to the left of the hamburger button,
    // so Home is one tap away from any tab. It carries no
    // data-mode tag, so it is visible in every mode, and tapping it
    // closes the menu (if open) and jumps to the Home tab. AI Chat
    // stays reachable from the menu and Settings, it just loses the
    // floating button.
    var homeBtn = $("home-btn");
    if (homeBtn) {
      // Fix-batch #37: the home button also resets the home view to
      // the campaign view first. Without it, tapping home from the
      // profile view only reloaded the profile view, so the button
      // looked dead. Same pattern the campaign card tap uses.
      homeBtn.addEventListener("click", function () { setHomeView("campaign"); switchTab("home"); closeMenu(); closeMusicPanel(); closeAiChatPanel(); closeSpellbookPanel(); closeDmPanel(); closeNotificationsPanel(); });
    }

    // ---------- floating music button ----------
    // A smaller floating button directly above the home button, so the
    // music controls are one tap away from any tab. It carries no
    // data-mode tag, so it is visible in every mode. Tapping it pops
    // out a small panel with the song now playing, the volume slider,
    // and a play/pause button; tapping it again, tapping outside, or
    // Escape closes it. Opening the panel closes the menu, and
    // opening the menu closes the panel. There is no mute button:
    // pause silences this phone and rejoins in sync on resume, so it
    // does the same job.
    var musicBtn = $("music-btn");
    var musicPanel = $("music-panel");
    function closeMusicPanel() {
      if (!musicPanel) return;
      musicPanel.classList.add("hidden");
      if (menuBackdrop) menuBackdrop.classList.add("hidden");
      if (musicBtn) {
        musicBtn.setAttribute("aria-expanded", "false");
        musicBtn.setAttribute("aria-label", "Music controls");
      }
    }
    function toggleMusicPanel() {
      if (!musicPanel) return;
      if (musicPanel.classList.contains("hidden")) {
        closeMenu();
        closeAiChatPanel();
        closeSpellbookPanel();
        closeDmPanel();
        closeNotificationsPanel();
        musicPanel.classList.remove("hidden");
        if (menuBackdrop) menuBackdrop.classList.remove("hidden");
        if (musicBtn) {
          musicBtn.setAttribute("aria-expanded", "true");
          musicBtn.setAttribute("aria-label", "Close music controls");
        }
        musicUpdateUI();
        musicLoadSkipVotes();
      } else {
        closeMusicPanel();
      }
    }
    if (musicBtn) {
      musicBtn.addEventListener("click", toggleMusicPanel);
    }
    document.querySelectorAll("[data-music-credits]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        closeMusicPanel();
        switchTab("music");
        var head = $("music-credits");
        if (head) head.scrollIntoView();
      });
    });

    // ---------- Notifications bell + popup ----------
    // The bell sits fixed at the top right, like the other floating
    // buttons. Tapping it pops out the notifications panel; tapping
    // it again, tapping outside, or Escape closes it. One popup at a
    // time: opening it closes the menu, music, chat, spellbook, and
    // DM panel, and those close it. Opening the panel loads the
    // pending friend requests and campaign invites (the same
    // loadNotifications the old Notifications tab used).
    var notifBellBtn = $("notif-bell-btn");
    var notificationsPanel = $("notifications-panel");
    function closeNotificationsPanel() {
      if (!notificationsPanel) return;
      notificationsPanel.classList.add("hidden");
      if (menuBackdrop) menuBackdrop.classList.add("hidden");
      if (notifBellBtn) {
        notifBellBtn.setAttribute("aria-expanded", "false");
        notifBellBtn.setAttribute("aria-label", "Notifications");
      }
    }
    function openNotificationsPanel() {
      if (!notificationsPanel) return;
      closeMenu();
      closeMusicPanel();
      closeAiChatPanel();
      closeSpellbookPanel();
      closeDmPanel();
      notificationsPanel.classList.remove("hidden");
      if (menuBackdrop) menuBackdrop.classList.remove("hidden");
      if (notifBellBtn) {
        notifBellBtn.setAttribute("aria-expanded", "true");
        notifBellBtn.setAttribute("aria-label", "Close notifications");
      }
      loadNotifications();
    }
    if (notifBellBtn) {
      notifBellBtn.addEventListener("click", function () {
        if (!notificationsPanel) return;
        if (notificationsPanel.classList.contains("hidden")) openNotificationsPanel();
        else closeNotificationsPanel();
      });
    }
    var notifCloseBtn = $("notifications-close-btn");
    if (notifCloseBtn) notifCloseBtn.addEventListener("click", closeNotificationsPanel);

    // ---------- AI Chat popup ----------
    // The chat lives in a floating panel like the music controls,
    // not a tab: it opens over whatever the player was doing, and
    // closing it (a tap outside, Escape, or switching tabs) puts
    // them straight back where they were. There is no X button: a
    // tap outside already closes it. One popup at a time: opening
    // the chat closes the music panel, and opening the music panel
    // closes the chat. The Settings AI Chat button opens it.
    var aiChatPanel = $("aichat-panel");
    // v307: the chat is a texting screen, not a settings page. The
    // "who is texting" picker and the voice/language picks live in a
    // collapsible drawer under the header chip, hidden by default;
    // the conversation list and composer own the panel. While the
    // chat is open the body carries aichat-open, which hides the
    // floating buttons, profile pill, and bell so nothing overlaps
    // the panel (they sat above it at z-index 41 vs the panel's 40).
    function syncAiChatWhoLabel() {
      var btn = $("aichat-who-btn");
      var sel = $("aichat-author");
      var drawer = $("aichat-settings");
      if (!btn || !sel) return;
      var open = drawer && !drawer.classList.contains("hidden");
      btn.innerHTML = escapeHtml(sel.value) + (open ? " &#9652;" : " &#9662;");
      btn.setAttribute("aria-expanded", open ? "true" : "false");
    }
    function closeAiChatPanel() {
      if (!aiChatPanel) return;
      aiChatPanel.classList.add("hidden");
      document.body.classList.remove("aichat-open");
      var drawer = $("aichat-settings");
      if (drawer) drawer.classList.add("hidden");
      syncAiChatWhoLabel();
      if (menuBackdrop) menuBackdrop.classList.add("hidden");
    }
    function openAiChatPanel() {
      if (!aiChatPanel) return;
      closeMenu();
      closeMusicPanel();
      closeSpellbookPanel();
      closeDmPanel();
      closeNotificationsPanel();
      aiChatPanel.classList.remove("hidden");
      document.body.classList.add("aichat-open");
      syncAiChatWhoLabel();
      if (menuBackdrop) menuBackdrop.classList.remove("hidden");
      // v311: opening the chat fresh shows the newest messages.
      aiChatForceBottom = true;
      loadAiChat();
    }
    document.querySelectorAll("[data-open-aichat]").forEach(function (btn) {
      btn.addEventListener("click", function () { openAiChatPanel(); });
    });

    // ---------- Spellbook popup (v223) ----------
    // The book opens in a floating panel over the card, like the AI
    // Chat panel, instead of living inline on the card. One popup at
    // a time: opening it closes the menu, music, and chat, and those
    // close it. A tap outside, Escape, switching tabs, or the Close
    // button dismisses it. The rows are re-rendered after every
    // equip/unequip, so the buttons and the Prepared count stay true.
    var spellbookPanel = $("spellbook-panel");
    var spellbookPlayer = null;
    function closeSpellbookPanel() {
      if (!spellbookPanel) return;
      spellbookPanel.classList.add("hidden");
      spellbookPlayer = null;
      if (menuBackdrop) menuBackdrop.classList.add("hidden");
    }
    function spellbookRowsHtml(c, p, inCombat) {
      var bookParsed = parseSpellLines(textLines(c.spellbook));
      var equippedParsed = parseSpellLines(textLines(c.spells));
      var equippedNames = {};
      equippedParsed.groups.forEach(function (g) { g.names.forEach(function (n) { equippedNames[n] = true; }); });
      equippedParsed.ungrouped.forEach(function (line) { equippedNames[line] = true; });
      var maxPrep = preparedMax(c);
      var prepN = preparedCount(c);
      var canEquip = (isActingDm() || p.player === myPlayerKey()) && !isNpcPlayer(p.player) && !inCombat;
      var rows = "";
      bookParsed.groups.forEach(function (g) {
        rows += '<p class="spell-group">' + escapeHtml(g.label) + '</p>';
        g.names.forEach(function (name) {
          var desc = SPELL_DESCRIPTIONS[name] || "No description yet.";
          var isEq = !!equippedNames[name];
          var equipBtn = "";
          // Only groups with a recognised level can be equipped: a
          // legacy "Spellbook:" group has no level, so its spells
          // show here without an Equip button.
          if (canEquip && g.level !== null) {
            var atMax = maxPrep !== null && g.level >= 1 && !isEq && prepN >= maxPrep;
            equipBtn = '<button type="button" class="small" data-mode="interact"' + (atMax ? ' disabled' : '') +
              ' data-equip-spell data-equip="' + (isEq ? 'false' : 'true') + '" data-spell-group="' + escapeHtml(g.label) + '" data-spell-name="' + escapeHtml(name) + '" data-player="' + p.player + '">' + (isEq ? 'Unequip' : 'Equip') + '</button>';
          }
          rows += '<div class="spell-row">' + equipBtn +
            ' <button type="button" class="small spell-help" data-spell-desc>?</button>' +
            ' <span>' + escapeHtml(name) + (isEq ? ' <span class="meta">(equipped)</span>' : '') + '</span>' +
            '<div class="spell-desc hidden" data-spell-desc-text>' + escapeHtml(desc) + '</div></div>';
        });
      });
      bookParsed.ungrouped.forEach(function (line) {
        rows += '<div class="spell-row"><span>' + escapeHtml(line) + '</span></div>';
      });
      if (!rows) rows = '<p class="empty">No spells in the spellbook yet. Add known spells in the edit form.</p>';
      return rows;
    }
    async function renderSpellbookPanel(player) {
      if (!spellbookPanel) return false;
      var c = await readCharRow(player);
      if (!c) return false;
      var p = { player: player };
      var inCombat = !!combatantForChar(c);
      var maxPrep = preparedMax(c);
      var prepN = preparedCount(c);
      var title = spellbookPanel.querySelector("[data-spellbook-title]");
      var sub = spellbookPanel.querySelector("[data-spellbook-sub]");
      var body = spellbookPanel.querySelector("[data-spellbook-body]");
      if (title) title.textContent = (c.name || playerLabel(player)) + "'s Spellbook";
      if (sub) sub.textContent = (maxPrep !== null ? (preparedLabel(c) || "Prepared") + " " + prepN + "/" + maxPrep : "") + (inCombat ? (maxPrep !== null ? " · " : "") + "Swapping paused while in combat." : "");
      if (body) {
        body.innerHTML = spellbookRowsHtml(c, p, inCombat);
        bindSpellbookPanel(body);
      }
      return true;
    }
    function bindSpellbookPanel(root) {
      root.querySelectorAll("[data-spell-desc]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var row = btn.closest(".spell-row");
          var desc = row ? row.querySelector("[data-spell-desc-text]") : null;
          if (!desc) return;
          desc.classList.toggle("hidden");
          btn.classList.toggle("active", !desc.classList.contains("hidden"));
        });
      });
      root.querySelectorAll("[data-equip-spell]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          equipSpell(btn.dataset.player, btn.dataset.spellName, btn.dataset.spellGroup, btn.dataset.equip === "true");
        });
      });
    }
    async function openSpellbookPanel(player) {
      if (!spellbookPanel) return;
      spellbookPlayer = player;
      var ok = await renderSpellbookPanel(player);
      if (!ok) { spellbookPlayer = null; return; }
      closeMenu();
      closeMusicPanel();
      closeAiChatPanel();
      closeDmPanel();
      closeNotificationsPanel();
      spellbookPanel.classList.remove("hidden");
      if (menuBackdrop) menuBackdrop.classList.remove("hidden");
    }
    document.querySelectorAll("[data-spellbook-close]").forEach(function (btn) {
      btn.addEventListener("click", function () { closeSpellbookPanel(); });
    });
    // The card button and the equip flow live outside initApp, so
    // they reach the panel through events, not direct calls.
    document.addEventListener("open-spellbook", function (e) {
      if (e.detail && e.detail.player) openSpellbookPanel(e.detail.player);
    });
    document.addEventListener("spellbook-changed", function (e) {
      if (e.detail && e.detail.player && spellbookPlayer === e.detail.player) renderSpellbookPanel(e.detail.player);
    });

    // ---------- DM controls panel (v225) ----------
    // A floating button (DM only) opens the DM bar: re-flash the turn
    // highlight, fire a saved animation, or build a new one. One popup
    // at a time, like the other panels.
    var dmPanel = $("dm-panel");
    var dmBtn = $("dm-btn");
    function closeDmPanel() {
      if (!dmPanel) return;
      dmPanel.classList.add("hidden");
      if (dmBtn) dmBtn.setAttribute("aria-expanded", "false");
      if (menuBackdrop) menuBackdrop.classList.add("hidden");
    }
    function openDmPanel() {
      if (!dmPanel) return;
      closeMenu();
      closeMusicPanel();
      closeAiChatPanel();
      closeSpellbookPanel();
      closeNotificationsPanel();
      loadDmAnimations();
      dmPanel.classList.remove("hidden");
      if (dmBtn) dmBtn.setAttribute("aria-expanded", "true");
      if (menuBackdrop) menuBackdrop.classList.remove("hidden");
    }
    if (dmBtn) {
      dmBtn.addEventListener("click", function () {
        if (dmPanel.classList.contains("hidden")) openDmPanel();
        else closeDmPanel();
      });
    }
    document.querySelectorAll("[data-dm-close]").forEach(function (btn) {
      btn.addEventListener("click", function () { closeDmPanel(); });
    });
    var dmReflashBtn = $("dm-reflash-btn");
    if (dmReflashBtn) dmReflashBtn.addEventListener("click", function () { reflashTurn(); });
    var dmSaveBtn = $("dm-anim-save");
    if (dmSaveBtn) dmSaveBtn.addEventListener("click", function () { saveDmAnimation(); });

    // ---------- Pinned buttons ----------
    // A small registry of actions that can live as floating buttons
    // stacked above the dice button. Adding a new one is one entry
    // here: no new layout code. Saved per device in localStorage as
    // hub-pinned-buttons, max four. The chat button was the first
    // test case; v308 made pinning general, so every log is
    // pinnable the same way (Turn log, Campaign Log, Quest logs).
    // v311 adds Maps the same way, with its own folded-map icon.
    // Pinning is opt-in from Settings, Pinned buttons: a fresh
    // device still starts with only AI Chat pinned. DM buttons
    // (like DM effects) and a direct to Settings button can join
    // later the same way.
    // A pinned tab action closes any open popup first, like the
    // floating dice/home buttons do, then switches to its tab.
    function openPinnedTab(name) {
      closeMenu();
      closeMusicPanel();
      closeAiChatPanel();
      closeSpellbookPanel();
      closeDmPanel();
      closeNotificationsPanel();
      switchTab(name);
    }
    var PINNED_ACTIONS = [
      { id: "aichat", label: "AI Chat", icon: '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-8l-4 4v-4H6a2 2 0 0 1-2-2V5z" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linejoin="round"/><circle cx="8.5" cy="9.5" r="1.4" fill="#f0c96a"/><circle cx="12" cy="9.5" r="1.4" fill="#f0c96a"/><circle cx="15.5" cy="9.5" r="1.4" fill="#f0c96a"/></svg>', run: openAiChatPanel },
      { id: "board", label: "Turn log", icon: '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M20 12a8 8 0 1 1-2.34-5.66" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linecap="round"/><path d="M20 3.5v4.5h-4.5" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>', run: function () { openPinnedTab("board"); } },
      { id: "log", label: "Campaign Log", icon: '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M4 5c3-1.2 6-1.2 8 1 2-2.2 5-2.2 8-1v13c-3-1.2-6-1.2-8 1-2-2.2-5-2.2-8-1V5z" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linejoin="round"/><path d="M12 6v13" fill="none" stroke="#f0c96a" stroke-width="1.8"/></svg>', run: function () { openPinnedTab("log"); } },
      { id: "quests", label: "Quest logs", icon: '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><rect x="6" y="3" width="13" height="18" rx="2" fill="none" stroke="#f0c96a" stroke-width="1.8"/><path d="M10 8h5M10 12h5M10 16h3" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linecap="round"/></svg>', run: function () { openPinnedTab("quests"); } },
      { id: "maps", label: "Maps", icon: '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M9 4 3 6v14l6-2 6 2 6-2V4l-6 2-6-2z" fill="none" stroke="#f0c96a" stroke-width="1.8" stroke-linejoin="round"/><path d="M9 4v14M15 6v14" fill="none" stroke="#f0c96a" stroke-width="1.8"/></svg>', run: function () { openPinnedTab("maps"); } }
    ];
    var PINNED_MAX = 4;
    function readPinnedButtons() {
      var saved = null;
      try { saved = localStorage.getItem("hub-pinned-buttons"); } catch (e) {}
      if (saved === null) return ["aichat"]; // first run: the chat test button
      try {
        var list = JSON.parse(saved);
        if (!Array.isArray(list)) return [];
        return list.filter(function (id) {
          return PINNED_ACTIONS.some(function (a) { return a.id === id; });
        }).slice(0, PINNED_MAX);
      } catch (e) { return []; }
    }
    function renderPinnedButtons() {
      var wrap = $("pinned-btns");
      if (!wrap) return;
      var pinned = readPinnedButtons();
      wrap.innerHTML = pinned.map(function (id) {
        var action = PINNED_ACTIONS.find(function (a) { return a.id === id; });
        if (!action) return "";
        return '<button type="button" class="pinned-btn" data-pinned="' + escapeHtml(action.id) + '" aria-label="' + escapeHtml(action.label) + '">' + action.icon + '</button>';
      }).join("");
      wrap.querySelectorAll("[data-pinned]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var action = PINNED_ACTIONS.find(function (a) { return a.id === btn.dataset.pinned; });
          if (action) action.run();
          // A tap must not leave the button focused: on a phone the
          // focus ring would linger and the button would read as
          // still highlighted after it was pressed. Same blur-on-tap
          // as the profile pill (v278).
          btn.blur();
        });
      });
      renderPinnedList();
    }
    function renderPinnedList() {
      var list = $("pinned-list");
      if (!list) return;
      var pinned = readPinnedButtons();
      list.innerHTML = PINNED_ACTIONS.map(function (action) {
        var on = pinned.indexOf(action.id) !== -1;
        return '<div class="row pinned-row"><span>' + escapeHtml(action.label) + '</span><button type="button" class="pinned-toggle" data-pin="' + escapeHtml(action.id) + '" aria-pressed="' + on + '">' + (on ? "✓ Pinned" : "Pin") + '</button></div>';
      }).join("");
      list.querySelectorAll("[data-pin]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          // Blur up front: the list re-renders after a pin/unpin, so
          // focus is usually lost with the old button, but the
          // max-four early return below re-renders nothing, and a tap
          // there would otherwise leave the toggle focused and
          // highlighted. See the floating-button blur above.
          btn.blur();
          var pinned = readPinnedButtons();
          var id = btn.dataset.pin;
          var at = pinned.indexOf(id);
          if (at !== -1) pinned.splice(at, 1);
          else {
            if (pinned.length >= PINNED_MAX) return;
            pinned.push(id);
          }
          try { localStorage.setItem("hub-pinned-buttons", JSON.stringify(pinned)); } catch (e) {}
          renderPinnedButtons();
        });
      });
    }
    renderPinnedButtons();

    // Re-check the title scroll when the window size changes, so a
    // title that fits after a rotation stops scrolling and one that
    // no longer fits starts.
    window.addEventListener("resize", function () {
      if (musicPanel && !musicPanel.classList.contains("hidden")) musicTitleMarquee();
    });

    // Refreshing or closing the page with unsaved story edits
    // warns first (fix-batch #27). The in-app leave prompt covers
    // tab switches and the back button; this covers the browser.
    window.addEventListener("beforeunload", function (e) {
      if (currentStory && storyDirty) {
        e.preventDefault();
        e.returnValue = "";
      }
    });

    // ---------- story save reminder and leave guard ----------
    // The two modals live in index.html next to the character
    // modal. Save in the reminder saves and closes it; Not now
    // closes it and the timer restarts for another full interval.
    // In the leave prompt, Save saves and then leaves, Leave
    // without saving discards the edits, Stay cancels.
    var reminderSaveBtn = $("story-reminder-save-btn");
    if (reminderSaveBtn) reminderSaveBtn.addEventListener("click", function () {
      var btns = document.querySelectorAll(".story-save-btn");
      storySaveBtnIndex = btns.length ? btns.length - 1 : 0;
      storyHideSaveReminder();
      saveStory();
    });
    var reminderDismissBtn = $("story-reminder-dismiss-btn");
    if (reminderDismissBtn) reminderDismissBtn.addEventListener("click", function () {
      storyHideSaveReminder();
      if (storyDirty) storyStartReminderTimer();
    });
    var leaveSaveBtn = $("story-leave-save-btn");
    if (leaveSaveBtn) leaveSaveBtn.addEventListener("click", async function () {
      var pending = storyLeavePending;
      var btns = document.querySelectorAll(".story-save-btn");
      storySaveBtnIndex = btns.length ? btns.length - 1 : 0;
      storyHideLeaveModal();
      var ok = await saveStory();
      if (ok && pending) pending();
    });
    var leaveDiscardBtn = $("story-leave-discard-btn");
    if (leaveDiscardBtn) leaveDiscardBtn.addEventListener("click", function () {
      var pending = storyLeavePending;
      storyHideLeaveModal();
      storyClearDirty();
      if (pending) pending();
    });
    var leaveStayBtn = $("story-leave-stay-btn");
    if (leaveStayBtn) leaveStayBtn.addEventListener("click", function () { storyHideLeaveModal(); });

    // Story start (Stages 3 and 4): Go starts the campaign from
    // the snapshot, or closes the modal once it has started. A
    // shared story start (Stage 5) goes through its own start
    // instead: the framework copy comes from the database, not
    // from the DM's own story.
    var startGoBtn = $("story-start-go-btn");
    if (startGoBtn) startGoBtn.addEventListener("click", function () {
      if (storyStartIsDone) { storyHideStartModal(); return; }
      if (sharedStoryStart) { sharedStoryDoStart(); return; }
      storyDoStart();
    });
    var startCancelBtn = $("story-start-cancel-btn");
    if (startCancelBtn) startCancelBtn.addEventListener("click", function () { storyHideStartModal(); });

    // Starter start (Phase 5, step 2): Go starts the campaign from
    // the starter, or closes the modal once it has started.
    var starterGoBtn = $("starter-start-go-btn");
    if (starterGoBtn) starterGoBtn.addEventListener("click", function () {
      if (starterStartIsDone) { starterHideStartModal(); return; }
      starterStartDo();
    });
    var starterCancelBtn = $("starter-start-cancel-btn");
    if (starterCancelBtn) starterCancelBtn.addEventListener("click", function () { starterHideStartModal(); });

    // Vault sheet (v257): read-only full sheet for a vault
    // character. Close only hides the modal; nothing is saved.
    var vaultSheetCloseBtn = $("vault-sheet-close-btn");
    if (vaultSheetCloseBtn) vaultSheetCloseBtn.addEventListener("click", function () { closeVaultSheet(); });
    var vaultSheetModal = $("vault-sheet-modal");
    if (vaultSheetModal) vaultSheetModal.addEventListener("click", function (e) { if (e.target === vaultSheetModal) closeVaultSheet(); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") closeVaultSheet(); });

    // Save reminder interval (fix-batch #27): per-device, like
    // handedness and theme. Off, 2, 5, 10, or 15 minutes.
    var saveReminderSel = $("story-save-reminder-select");
    if (saveReminderSel) {
      saveReminderSel.value = readStorySaveReminderPref();
      saveReminderSel.addEventListener("change", function () { setStorySaveReminderPref(saveReminderSel.value); });
    }

    // ---------- theme: Auto / Light / Dark ----------
    // The functions live near applyBackground (top level); this is
    // the wiring. The Theme row is on the Settings page, available
    // to every player, not DM-only. Follow the device while the
    // preference is auto: a system theme change (iOS day/night
    // switch, PC theme change) re-applies.
    document.querySelectorAll("[data-theme-option]").forEach(function (btn) {
      btn.addEventListener("click", function () { setThemePref(btn.dataset.themeOption); });
    });
    if (themeMedia) {
      var onSystemTheme = function () { if (themePref === "auto") applyTheme(); };
      if (themeMedia.addEventListener) themeMedia.addEventListener("change", onSystemTheme);
      else if (themeMedia.addListener) themeMedia.addListener(onSystemTheme);
    }
    // Restore the saved preference (default auto) and apply it. The
    // early inline script already set the class, so this is the logo,
    // the buttons, and the background catching up.
    themePref = readThemePref();
    applyTheme();

    // Handedness restore and wiring, mirroring the theme row above.
    document.querySelectorAll("[data-hand-option]").forEach(function (btn) {
      btn.addEventListener("click", function () { setHandPref(btn.dataset.handOption); });
    });
    handPref = readHandPref();
    applyHandedness();

    // Settings tabs (fix-batch #40): the seven folder tabs on the
    // Settings page. Tapping one shows only its sections; the
    // choice is remembered per device.
    document.querySelectorAll(".settings-tab").forEach(function (btn) {
      btn.addEventListener("click", function () { showSettingsTab(btn.dataset.settingsTab); });
    });

    // Tab rows on a PC (fix-batch #48): the rows scroll by swipe
    // on a phone, but a mouse wheel scrolls the page vertically
    // instead of moving the row sideways, and the scrollbar was
    // hidden, so the last tab could not be reached. A vertical
    // wheel over either tab row moves that row sideways. Delegated
    // on the document because the Story Creator tabs are rebuilt
    // on every editor render. Only when the row actually overflows,
    // so a wheel over a row that fits still scrolls the page.
    document.addEventListener("wheel", function (e) {
      if (!e.deltaY || e.deltaX) return;
      var row = e.target && e.target.closest ? e.target.closest(".settings-tabs, .story-tabs") : null;
      if (!row || row.scrollWidth <= row.clientWidth) return;
      e.preventDefault();
      row.scrollLeft += e.deltaY;
    }, { passive: false });

    // Hub modes (v257): Player / Dungeon Master are chosen at
    // campaign start, and View is the spectator fallback. The mode
    // lives at the top level now (see isDm), and is derived when the
    // campaign loads (refreshHubMode, loadHomeParty, loadCharacters).
    // The old per-device hub-mode value is ignored now, so remove it
    // rather than letting a saved DM mode force a Player back into
    // DM controls.
    try { localStorage.removeItem("hub-mode"); } catch (e) {}

    var backToTop = document.querySelector(".back-to-top");
    var scrollUpdatePending = false;
    var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    function updateBackToTop() {
      var visible = window.scrollY >= Math.max(window.innerHeight, document.documentElement.clientHeight);
      backToTop.classList.toggle("is-visible", visible);
      backToTop.setAttribute("aria-hidden", visible ? "false" : "true");
      backToTop.tabIndex = visible ? 0 : -1;
      scrollUpdatePending = false;
    }
    window.addEventListener("scroll", function () {
      if (!scrollUpdatePending) { scrollUpdatePending = true; window.requestAnimationFrame(updateBackToTop); }
    }, { passive: true });
    window.addEventListener("resize", updateBackToTop);
    backToTop.addEventListener("click", function () { window.scrollTo({ top: 0, behavior: reduceMotion ? "auto" : "smooth" }); });
    updateBackToTop();

    document.addEventListener("click", function (e) {
      var t = e.target;
      if (t && t.tagName === "IMG" && !t.closest("#image-lightbox") && !t.closest(".key-item")) {
        e.stopPropagation();
        openLightbox(t.src);
      }
    }, true);
    $("image-lightbox").addEventListener("click", function (e) {
      if (e.target === this || e.target.id === "lightbox-close") closeLightbox();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") closeLightbox();
    });
    $("npcs-edit-toggle").addEventListener("click", function () { setNpcsEdit(!npcsEdit); });
    $("places-edit-toggle").addEventListener("click", function () { setPlacesEdit(!placesEdit); });
    $("quests-edit-toggle").addEventListener("click", function () { setQuestsEdit(!questsEdit); });
    $("npc-form").classList.add("hidden");
    $("quest-form").classList.add("hidden");
    setupPush();
    setupLogEffects();
    setupPartyLocations();
    setupLogAreaMap();

    // Log search/filter (v321): typing re-renders from the cached
    // rows; Clear empties the box and shows everything again.
    var msgSearch = $("messages-search");
    if (msgSearch) msgSearch.addEventListener("input", renderMessages);
    var msgAuthor = $("messages-author");
    if (msgAuthor) msgAuthor.addEventListener("change", renderMessages);
    var msgClear = $("messages-clear-filter");
    if (msgClear) msgClear.addEventListener("click", function () { if (msgSearch) msgSearch.value = ""; if (msgAuthor) msgAuthor.value = ""; renderMessages(); });
    var logSearch = $("log-search");
    if (logSearch) logSearch.addEventListener("input", renderLogEntries);
    var logClear = $("log-clear-filter");
    if (logClear) logClear.addEventListener("click", function () { if (logSearch) logSearch.value = ""; renderLogEntries(); });
    var questSearch = $("quest-search");
    if (questSearch) questSearch.addEventListener("input", renderQuests);
    var questClear = $("quest-clear-filter");
    if (questClear) questClear.addEventListener("click", function () { if (questSearch) questSearch.value = ""; renderQuests(); });

    $("message-form").addEventListener("submit", postMessage);
    $("messages-refresh").addEventListener("click", loadMessages);
    $("aichat-form").addEventListener("submit", postAiChat);
    $("aichat-refresh").addEventListener("click", loadAiChat);

    // Chat scroll (v311): track whether the reader is at the bottom.
    // Scrolling back down hides the "New messages" pill (its job is
    // done); tapping the pill jumps to the bottom. Registered once
    // here, not in loadAiChat, so a re-render never stacks handlers.
    var aiChatListEl = $("aichat-list");
    if (aiChatListEl) {
      aiChatListEl.addEventListener("scroll", function () {
        if (aiChatNearBottom(aiChatListEl)) {
          aiChatHasUnseen = false;
          aiChatShowNewBtn(false);
        }
      });
    }
    var aiChatNewBtn = $("aichat-new-btn");
    if (aiChatNewBtn) aiChatNewBtn.addEventListener("click", function () {
      aiChatScrollToBottom();
    });
    $("aichat-dictate").addEventListener("click", aiChatDictate);
    // v307: header chip toggles the sender/voice drawer; the X
    // closes the panel (tap outside / Escape already did).
    var aiChatWhoBtn = $("aichat-who-btn");
    if (aiChatWhoBtn) aiChatWhoBtn.addEventListener("click", function () {
      var drawer = $("aichat-settings");
      if (!drawer) return;
      drawer.classList.toggle("hidden");
      syncAiChatWhoLabel();
    });
    var aiChatCloseBtn = $("aichat-close-btn");
    if (aiChatCloseBtn) aiChatCloseBtn.addEventListener("click", closeAiChatPanel);
    var aiChatAuthorSel = $("aichat-author");
    if (aiChatAuthorSel) aiChatAuthorSel.addEventListener("change", syncAiChatWhoLabel);
    var aiChatVoiceSel = $("aichat-voice");
    if (aiChatVoiceSel) {
      aiChatVoiceSel.addEventListener("change", function () {
        try { window.localStorage.setItem(AI_CHAT_VOICE_KEY, aiChatVoiceSel.value); } catch (e) {}
      });
    }
    var aiChatVoiceLangSel = $("aichat-voice-lang");
    if (aiChatVoiceLangSel) {
      aiChatVoiceLangSel.addEventListener("change", function () {
        try { window.localStorage.setItem(AI_CHAT_VOICE_LANG_KEY, aiChatVoiceLangSel.value); } catch (e) {}
        aiChatPopulateVoices();
      });
    }
    if ("speechSynthesis" in window) {
      aiChatPopulateVoices();
      window.speechSynthesis.addEventListener("voiceschanged", aiChatPopulateVoices);
    }
    $("aichat-list").addEventListener("click", function (e) {
      var btn = e.target.closest ? e.target.closest("[data-aichat-id]") : null;
      if (btn) aiChatPlay(btn.getAttribute("data-aichat-id"));
    });
    $("log-form").addEventListener("submit", addLogEntry);
    $("char-form").addEventListener("submit", saveChar);
    $("char-random").addEventListener("click", randomCharacter);
    $("char-cancel").addEventListener("click", closeCharModal);
    $("add-player-form").addEventListener("submit", function (e) {
      e.preventDefault();
      if (!configured) return setupNeeded();
      var name = $("new-player-name").value.trim();
      if (!name) return;
      var id = name.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
      if (!id) return;
      $("new-player-name").value = "";
      openCharModal(id, null);
    });
    $("quest-form").addEventListener("submit", addQuest);
    $("npc-form").addEventListener("submit", addNpc);
    $("dice-form").addEventListener("submit", doRoll);
    $("combatant-form").addEventListener("submit", addCombatant);
    $("combatant-name").addEventListener("change", autofillCombatant);
    $("combatant-roll-init-btn").addEventListener("click", rollInitiative);
    $("next-turn-btn").addEventListener("click", nextTurn);
    $("reflash-turn-btn").addEventListener("click", reflashTurn);
    $("clear-battle-btn").addEventListener("click", clearBattle);
    $("map-view-world").addEventListener("click", function () {
      mapViewOverride = "world";
      setMapView("world");
    });
    $("map-view-area").addEventListener("click", function () {
      if (!currentAreaMapUrl) return;
      mapViewOverride = "area";
      setMapView("area");
    });
    $("add-map-form").addEventListener("submit", addMap);
    var worldMapForm = $("world-map-form");
    if (worldMapForm) worldMapForm.addEventListener("submit", switchWorldMap);
    var campaignCreateForm = $("campaign-create-form");
    if (campaignCreateForm) campaignCreateForm.addEventListener("submit", async function (e) {
      e.preventDefault();
      if (!configured) return setupNeeded();
      var name = ($("campaign-create-name").value || "").trim();
      if (!name) return;
      var id = await createCampaign(name, $("campaign-create-visibility").value || "private", $("campaign-create-password").value || "");
      if (!id) {
        appAlert("Could not create the campaign. Check the connection and try again.");
        return;
      }
      switchCampaign(id);
    });
    var signoutBtn = $("signout-btn");
    if (signoutBtn) signoutBtn.addEventListener("click", signOut);
    var settingsSignoutBtn = $("settings-signout-btn");
    if (settingsSignoutBtn) settingsSignoutBtn.addEventListener("click", signOut);
    // Preview as visitor: one floating toggle, site-admin only. It is
    // hidden for everyone else and when signed out.
    // Tapping it shows the store window as a visitor sees it; tapping
    // again returns to your view. The button floats outside the app,
    // so it stays visible in preview too.
    var previewFloatBtn = $("preview-float-btn");
    if (previewFloatBtn) {
      previewFloatBtn.addEventListener("click", function () {
        closeMenu();
        closeMusicPanel();
        closeAiChatPanel();
        closeSpellbookPanel();
        closeDmPanel();
        if (previewMode) exitPreview();
        else enterPreview();
      });
      updatePreviewNote();
    }
    var campaignSignoutBtn = $("campaign-signout-btn");
    if (campaignSignoutBtn) campaignSignoutBtn.addEventListener("click", signOut);
    // Share and invite settings. The Home Share button and the
    // Campaigns tab copy button both copy the current campaign's
    // invite link; the save button stores the join code and the
    // public setting for the current campaign.
    var homeShareBtn = $("home-share-btn");
    if (homeShareBtn) homeShareBtn.addEventListener("click", function () { shareCampaign(homeShareBtn); });
    var homeSettingsBtn = $("home-settings-btn");
    if (homeSettingsBtn) homeSettingsBtn.addEventListener("click", function () { switchTab("campaigns"); });
    // Player profile: sub-tabs, Back to profile, the profile form,
    // and the vault New character button. The profile-tab selector
    // is scoped to data-profile-tab, so the scorecard tabs (which
    // share the .profile-tab look but carry data-scorecard-tab)
    // do not open a profile panel.
    document.querySelectorAll(".profile-tab[data-profile-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () { showProfilePanel(btn.dataset.profileTab); });
    });
    // Scorecard tabs inside the Profile panel (Profile + Friends,
    // 2026-12-04).
    document.querySelectorAll(".scorecard-tab").forEach(function (btn) {
      btn.addEventListener("click", function () { showScorecardTab(btn.dataset.scorecardTab); });
    });
    var backMineBtn = $("profile-back-mine-btn");
    if (backMineBtn) backMineBtn.addEventListener("click", function () { viewOwnProfile(); });
    var friendsSearchBtn = $("friends-search-btn");
    if (friendsSearchBtn) friendsSearchBtn.addEventListener("click", function () { searchFriends(); });
    var friendsSearchInput = $("friends-search");
    if (friendsSearchInput) friendsSearchInput.addEventListener("keydown", function (e) { if (e.key === "Enter") searchFriends(); });
    var inviteFriendBtn = $("campaign-invite-friend-btn");
    if (inviteFriendBtn) inviteFriendBtn.addEventListener("click", async function () {
      var sel = $("campaign-invite-friend-select");
      var note = $("campaign-invite-friend-note");
      if (!sel || !sel.value || !currentCampaign) return;
      if (await sendCampaignInvite(currentCampaign.id, sel.value) && note) note.textContent = "Invite sent. They will find it in Notifications.";
    });
    var homeBackBtn = $("home-back-profile-btn");
    if (homeBackBtn) homeBackBtn.addEventListener("click", function () { viewedProfileId = null; setHomeView("profile"); loadHomeOverview(); });
    // DM screen (v257): back to the profile view, open the DM controls
    // panel, and the private AI chat form.
    var dmBackBtn = $("dm-back-profile-btn");
    if (dmBackBtn) dmBackBtn.addEventListener("click", function () { viewedProfileId = null; setHomeView("profile"); loadHomeOverview(); });
    var dmOpenBtn = $("dm-open-controls-btn");
    if (dmOpenBtn) dmOpenBtn.addEventListener("click", function () {
      var panel = $("dm-panel");
      var floatBtn = $("dm-btn");
      if (panel && panel.classList.contains("hidden") && floatBtn) floatBtn.click();
    });
    var dmAiForm = $("dm-ai-form");
    if (dmAiForm) dmAiForm.addEventListener("submit", sendDmAiChat);
    var profileForm = $("profile-form");
    if (profileForm) profileForm.addEventListener("submit", saveProfile);
    wireLookingForPicker();
    var avatarBtn = $("profile-avatar-btn");
    if (avatarBtn) avatarBtn.addEventListener("click", function () { avatarBtn.blur(); switchTab("home", false); viewOwnProfile(); showProfilePanel("profile"); });
    var avatarInput = $("profile-avatar-input");
    if (avatarInput) avatarInput.addEventListener("change", function () { if (avatarInput.files && avatarInput.files[0]) uploadMyAvatar(avatarInput.files[0]); });
    document.querySelectorAll("[data-char-editor-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        document.querySelectorAll("[data-char-editor-tab]").forEach(function (b) { b.classList.toggle("active", b === btn); });
        document.querySelectorAll("[data-char-editor-panel]").forEach(function (panel) {
          panel.classList.toggle("hidden", panel.dataset.charEditorPanel !== btn.dataset.charEditorTab);
        });
      });
    });
    var charImgInput = $("char-image-input");
    if (charImgInput) charImgInput.addEventListener("change", async function () {
      var f = charImgInput.files && charImgInput.files[0]; if (!f || !currentUser) return;
      var st = $("char-image-status");
      if (!/^image\//.test(f.type || "")) { if (st) st.textContent = "Pick an image file."; return; }
      if (st) st.textContent = "Uploading...";
      var ext = (f.name.split(".").pop() || "jpg").toLowerCase().replace(/[^a-z0-9]/g, "") || "jpg";
      var path = currentUser.id + "/portrait/char-" + Date.now() + "." + ext;
      var up = await db.storage.from("story-images").upload(path, f, { contentType: f.type, upsert: false });
      if (up.error) { if (st) st.textContent = "Could not upload: " + up.error.message; return; }
      var pub = db.storage.from("story-images").getPublicUrl(path);
      $("char-image").value = pub && pub.data ? pub.data.publicUrl : "";
      if (st) st.textContent = "Portrait uploaded. Save the character to keep it.";
    });
    var vaultNewBtn = $("vault-new-btn");
    if (vaultNewBtn) vaultNewBtn.addEventListener("click", function () { openVaultCharModal(null); });
    var profileNewCampaignBtn = $("profile-new-campaign-btn");
    if (profileNewCampaignBtn) profileNewCampaignBtn.addEventListener("click", function () { switchTab("mission"); });
    var campaignsShareBtn = $("campaigns-share-btn");
    if (campaignsShareBtn) campaignsShareBtn.addEventListener("click", function () { shareCampaign(campaignsShareBtn); });
    var inviteSaveBtn = $("campaign-invite-save");
    if (inviteSaveBtn) inviteSaveBtn.addEventListener("click", saveInviteSettings);
    var renameSaveBtn = $("campaign-name-save");
    if (renameSaveBtn) renameSaveBtn.addEventListener("click", saveCampaignName);
    // Parties: create a party (you become its DM) and join a party
    // with its invite link and join code.
    var partyCreateBtn = $("party-create-btn");
    if (partyCreateBtn) partyCreateBtn.addEventListener("click", async function () {
      if (!configured) return setupNeeded();
      var name = ($("party-create-name").value || "").trim();
      if (!name) { appAlert("Give the party a name."); return; }
      await createParty(name, ($("party-create-code").value || "").trim());
    });
    var partyJoinBtn = $("party-join-btn");
    if (partyJoinBtn) partyJoinBtn.addEventListener("click", async function () {
      if (!configured) return setupNeeded();
      var raw = ($("party-join-id").value || "").trim();
      var code = ($("party-join-code").value || "").trim();
      var note = $("party-join-note");
      var id = parsePartyInvite(raw);
      if (!id) { if (note) note.textContent = "Paste the party's invite link, or its party id."; return; }
      if (!code) { if (note) note.textContent = "Enter the party's join code."; return; }
      await joinParty(id, code);
    });
    var myCharSel = $("my-character-select");
    if (myCharSel) myCharSel.addEventListener("change", function () { setMyPlayerKey(myCharSel.value || null); });
    document.querySelectorAll(".map-modes .mode-btn").forEach(function (btn) {
      btn.addEventListener("click", function () {
        document.querySelectorAll(".map-modes .mode-btn").forEach(function (b) {
          b.classList.remove("selected");
        });
        btn.classList.add("selected");
        mapMode = btn.id.replace("map-mode-", "");
        $("map-mode-hint").textContent =
          mapMode === "reveal" ? "Paint the fog away: drag across the map with a one-square feathered brush, or tap a dark square." :
          mapMode === "hide" ? "Paint fog back on: drag to erase what you uncovered, or tap a revealed square." :
          mapMode === "measure" ? "Tap two squares or places to measure the distance between them." :
          "Tap a revealed square to mark a place there.";
      });
    });

    $("map-zoom-in").addEventListener("click", function () { setMapZoom(mapZoom + 0.5); });
    $("map-zoom-out").addEventListener("click", function () { setMapZoom(mapZoom - 0.5); });
    $("map-zoom-reset").addEventListener("click", function () { setMapZoom(1); });
    // Full screen is a CSS class on #map-view (no Fullscreen API, so
    // it works on iPhone Safari). In full screen the map fills the
    // screen and the only control is the hamburger menu button
    // floating in the corner; the zoom row and the other panels are
    // hidden by CSS. Entering or leaving changes the viewport size,
    // so the map is re-fitted to the screen once the new layout has
    // settled.
    function setMapFullscreen(on) {
      var view = $("map-view");
      if (!view) return;
      view.classList.toggle("map-fullscreen", on);
      // The floating buttons live outside #map-view, so the
      // full-screen rules on the map view never reached them. The
      // body class lets CSS hide them (and the music panel and nav
      // menu) while the map is full screen.
      document.body.classList.toggle("map-fullscreen-on", on);
      $("map-fullscreen-btn").setAttribute("aria-label", on ? "Exit full screen" : "Full screen");
      var fsControls = $("map-fs-controls");
      if (fsControls) fsControls.classList.toggle("hidden", !on);
      if (!on) {
        // Leaving full screen unlocks the map and closes the menu,
        // so the normal view is never stuck locked.
        mapLocked = false;
        updateFsLockButton();
        setFsMenu(false);
      }
      setTimeout(function () { applyMapZoom(mapZoom > 1); }, 0);
    }
    $("map-fullscreen-btn").addEventListener("click", function () {
      var view = $("map-view");
      if (!view) return;
      setMapFullscreen(!view.classList.contains("map-fullscreen"));
    });
    // The full-screen hamburger menu: the only control over the map
    // in full screen. Zoom in/out, lock the map's position so it
    // cannot be panned by accident on the table screen, snap to a
    // location, and exit. The menu stays open for repeated zoom
    // taps; picking a location or exiting closes it.
    function setFsMenu(open) {
      var menu = $("map-fs-menu");
      var btn = $("map-fs-menu-btn");
      if (!menu || !btn) return;
      menu.classList.toggle("hidden", !open);
      btn.setAttribute("aria-expanded", open ? "true" : "false");
      if (open) renderFsLocations();
    }
    var fsMenuBtn = $("map-fs-menu-btn");
    if (fsMenuBtn) fsMenuBtn.addEventListener("click", function () {
      var menu = $("map-fs-menu");
      setFsMenu(!menu || menu.classList.contains("hidden"));
    });
    var fsZoomIn = $("map-fs-zoom-in");
    if (fsZoomIn) fsZoomIn.addEventListener("click", function () { setMapZoom(mapZoom + 0.5); });
    var fsZoomOut = $("map-fs-zoom-out");
    if (fsZoomOut) fsZoomOut.addEventListener("click", function () { setMapZoom(mapZoom - 0.5); });
    function updateFsLockButton() {
      var lockBtn = $("map-fs-lock");
      if (!lockBtn) return;
      lockBtn.setAttribute("aria-pressed", mapLocked ? "true" : "false");
      lockBtn.textContent = mapLocked ? "Unlock map position" : "Lock map position";
    }
    var fsLock = $("map-fs-lock");
    if (fsLock) fsLock.addEventListener("click", function () {
      mapLocked = !mapLocked;
      updateFsLockButton();
    });
    // Snap the map to a point: if the map is fitted to the screen,
    // zoom in first so the snap is visible, then centre on it.
    function centerMapOnPoint(fx, fy) {
      var viewport = $("map-viewport");
      if (!viewport) return;
      if (mapZoom <= 1) setMapZoom(1.5);
      setTimeout(function () {
        var contentW = viewport.clientWidth * mapZoom * mapFitScale();
        var contentH = contentW * 2 / 3;
        viewport.scrollLeft = Math.max(0, fx * contentW - viewport.clientWidth / 2);
        viewport.scrollTop = Math.max(0, fy * contentH - viewport.clientHeight / 2);
      }, 0);
    }
    function renderFsLocations() {
      var list = $("map-fs-locations");
      if (!list) return;
      var html = '<button type="button" class="map-fs-menu-item" data-fs-loc="party">Party location</button>';
      mapMarkers.forEach(function (mk, i) {
        html += '<button type="button" class="map-fs-menu-item" data-fs-loc="' + i + '">' + escapeHtml(mk.label || "Place") + '</button>';
      });
      list.innerHTML = html;
      list.querySelectorAll("[data-fs-loc]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var key = btn.getAttribute("data-fs-loc");
          if (key === "party") {
            var pt = partyMapPoint();
            centerMapOnPoint(pt.fx, pt.fy);
          } else {
            var mk = mapMarkers[parseInt(key, 10)];
            if (mk) centerMapOnPoint(fineCoord(mk.x) / MAP_COLS, fineCoord(mk.y) / MAP_ROWS);
          }
          setFsMenu(false);
        });
      });
    }
    var fsExit = $("map-fs-exit");
    if (fsExit) fsExit.addEventListener("click", function () { setMapFullscreen(false); });
    // Rotating the phone changes the screen aspect ratio, so re-fit
    // the map while full screen is open. Any resize also re-sizes
    // the fog canvas (renderMapFog is a no-op while the map is
    // hidden, and applyMapZoom already redraws it in full screen).
    window.addEventListener("resize", function () {
      var view = $("map-view");
      if (view && view.classList.contains("map-fullscreen")) applyMapZoom(false);
      else renderMapFog();
    });
    $("map-viewport").addEventListener("wheel", function (e) {
      if (mapLocked) return;
      if (!e.ctrlKey) return;
      e.preventDefault();
      setMapZoom(mapZoom + (e.deltaY < 0 ? 0.5 : -0.5));
    }, { passive: false });
    $("map-edit-toggle").addEventListener("click", function () {
      mapEdit = !mapEdit;
      var toggle = $("map-edit-toggle");
      toggle.textContent = mapEdit ? "Done" : "Edit map";
      toggle.classList.toggle("selected", mapEdit);
      // The DM sees through the fog by role (see loadMapView), so this
      // class is only the Edit-mode hook now, not what lifts the fog.
      $("map-view").classList.toggle("map-editing", mapEdit);
      document.querySelectorAll(".edit-mode-btn").forEach(function (b) {
        b.classList.toggle("hidden", !mapEdit);
      });
      document.querySelectorAll(".map-modes .mode-btn").forEach(function (b) {
        b.classList.remove("selected");
      });
      closeMapTooltip();
      if (mapEdit) {
        mapMode = "reveal";
        $("map-mode-reveal").classList.add("selected");
        $("map-mode-hint").textContent = "Tap a dark square to reveal it.";
      } else {
        mapMode = "view";
        $("map-mode-hint").textContent = "Tap a place to see it. Tap Edit map to change the map.";
      }
    });
    initMapGestures();

    function initMapGestures() {
      var viewport = $("map-viewport");
      var pointers = new Map();
      var panStart = null;
      var pinchStart = null;
      var dragged = false;
      viewport.addEventListener("pointerdown", function (e) {
        // A locked map cannot be panned or pinched by accident on
        // the table screen. Taps still work (they open places).
        if (mapLocked) return;
        // Painting the fog mask (v326): in Edit mode with Reveal or
        // Hide picked, a drag is a brush stroke, not a pan. The
        // brush is one square, so painting starts on the square
        // under the pointer and keeps painting every square the
        // pointer crosses. A second pointer is a pinch, never a
        // stroke, so it ends any painting in progress.
        if (pointers.size === 0 && mapEdit && (mapMode === "reveal" || mapMode === "hide")) {
          pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
          paintStroke = { reveal: mapMode === "reveal", seen: {} };
          suppressMapClick = true;
          var view = $("map-view");
          if (view) view.classList.add("map-painting");
          try { viewport.setPointerCapture(e.pointerId); } catch (err) {}
          var pt0 = mapPointFromEvent(e);
          if (pt0) paintMapCell(pt0.x, pt0.y, paintStroke.reveal);
          return;
        }
        // Do NOT capture the pointer here (v325): capturing on
        // pointerdown retargets the tap's click to the viewport, so
        // a tap on a marker never reaches the marker's own click
        // handler and no tooltip opens — same for taps on map
        // squares. Capture only once a pan or pinch actually starts
        // (see pointermove / second pointer below), when the
        // gesture is no longer a tap.
        pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
        if (pointers.size === 1) {
          panStart = { x: e.clientX, y: e.clientY, scrollLeft: viewport.scrollLeft, scrollTop: viewport.scrollTop };
          dragged = false;
        } else if (pointers.size === 2) {
          // A pinch is never a tap, so capturing the second pointer
          // cannot eat a marker/cell click. It also ends any brush
          // stroke in progress.
          if (paintStroke) {
            paintStroke = null;
            var view2 = $("map-view");
            if (view2) view2.classList.remove("map-painting");
          }
          try { viewport.setPointerCapture(e.pointerId); } catch (err) {}
          var pts = Array.from(pointers.values());
          pinchStart = {
            dist: Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y),
            zoom: mapZoom,
            // The fit scale at pinch start: content pixels are
            // viewport width * zoom * base, so the pinch math has to
            // divide and multiply by it too (it is 1 outside full
            // screen and constant while the pinch lasts).
            base: mapFitScale(),
            midX: (pts[0].x + pts[1].x) / 2 - viewport.getBoundingClientRect().left,
            midY: (pts[0].y + pts[1].y) / 2 - viewport.getBoundingClientRect().top,
            scrollLeft: viewport.scrollLeft,
            scrollTop: viewport.scrollTop
          };
          panStart = null;
        }
      });
      viewport.addEventListener("pointermove", function (e) {
        if (!pointers.has(e.pointerId)) return;
        pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
        if (paintStroke) {
          // Brush stroke: paint the square under the pointer.
          // No pan while painting — the map stays put under the
          // brush, and the fog mask redraws under it as you drag.
          var pt = mapPointFromEvent(e);
          if (pt) paintMapCell(pt.x, pt.y, paintStroke.reveal);
          return;
        }
        if (pointers.size === 1 && panStart) {
          var dx = e.clientX - panStart.x;
          var dy = e.clientY - panStart.y;
          if (Math.abs(dx) + Math.abs(dy) > 8) {
            // The gesture is a pan, not a tap: capture now so the
            // pointer stream keeps coming to the viewport even if
            // the finger slides off the starting square/marker.
            if (!dragged) { try { viewport.setPointerCapture(e.pointerId); } catch (err) {} }
            dragged = true;
          }
          if (dragged) {
            viewport.scrollLeft = panStart.scrollLeft - dx;
            viewport.scrollTop = panStart.scrollTop - dy;
          }
        } else if (pointers.size === 2 && pinchStart) {
          var pts2 = Array.from(pointers.values());
          var dist = Math.hypot(pts2[0].x - pts2[1].x, pts2[0].y - pts2[1].y);
          if (dist > 0) {
            var rect = viewport.getBoundingClientRect();
            var midX = (pts2[0].x + pts2[1].x) / 2 - rect.left;
            var midY = (pts2[0].y + pts2[1].y) / 2 - rect.top;
            var contentX = (pinchStart.scrollLeft + pinchStart.midX) / (pinchStart.zoom * pinchStart.base);
            var contentY = (pinchStart.scrollTop + pinchStart.midY) / (pinchStart.zoom * pinchStart.base);
            dragged = true;
            setMapZoom(pinchStart.zoom * dist / pinchStart.dist, true);
            viewport.scrollLeft = contentX * mapZoom * pinchStart.base - midX;
            viewport.scrollTop = contentY * mapZoom * pinchStart.base - midY;
          }
        }
      });
      function endPointer(e) {
        pointers.delete(e.pointerId);
        if (pointers.size < 2) pinchStart = null;
        if (pointers.size === 0) {
          panStart = null;
          if (paintStroke) {
            // Stroke over: the trailing click must not also toggle
            // the square the stroke ended on.
            paintStroke = null;
            var view = $("map-view");
            if (view) view.classList.remove("map-painting");
            suppressMapClick = true;
            setTimeout(function () { suppressMapClick = false; }, 150);
          }
          if (dragged) {
            suppressMapClick = true;
            setTimeout(function () { suppressMapClick = false; }, 150);
          }
        }
      }
      viewport.addEventListener("pointerup", endPointer);
      viewport.addEventListener("pointercancel", endPointer);
    }
    var scaleInput = $("map-scale-input");
    scaleInput.value = milesPerSquare;
    scaleInput.addEventListener("change", function () {
      var v = parseFloat(scaleInput.value);
      if (v && v > 0) {
        milesPerSquare = v;
        try { localStorage.setItem("hub-map-scale", String(v)); } catch (e) {}
        renderMeasure();
      } else {
        scaleInput.value = milesPerSquare;
      }
    });

    document.querySelectorAll("#dice-buttons button").forEach(function (btn) {
      btn.addEventListener("click", function () {
        document.querySelectorAll("#dice-buttons button").forEach(function (b) {
          b.classList.remove("selected");
        });
        btn.classList.add("selected");
        selectedDie = parseInt(btn.dataset.die, 10);
        updateDiceMode();
      });
    });

    document.querySelectorAll("#dice-count-buttons button").forEach(function (btn) {
      btn.addEventListener("click", function () {
        document.querySelectorAll("#dice-count-buttons button").forEach(function (b) {
          b.classList.remove("selected");
        });
        btn.classList.add("selected");
        selectedCount = parseInt(btn.dataset.count, 10);
        updateDiceMode();
      });
    });

    $("dice-roller").addEventListener("change", function () {
      try { window.localStorage.setItem("hub-dice-roller", $("dice-roller").value); } catch (e) {}
      buildModSourcePicker();
    });

    $("dice-mod-source").addEventListener("change", function () {
      applyModSource();
    });

    // Typing a modifier by hand switches the source back to Manual, so
    // the auto-fill does not overwrite what was just typed.
    $("dice-mod").addEventListener("input", function () {
      var sel = $("dice-mod-source");
      if (sel && sel.value !== "manual") {
        sel.value = "manual";
        try { window.localStorage.setItem("hub-dice-mod-source", "manual"); } catch (e) {}
      }
    });

    $("dice-mode").addEventListener("change", function () {
      var modeSel = $("dice-mode");
      if (modeSel.value === "advantage" || modeSel.value === "disadvantage") {
        selectedDie = 20;
        selectedCount = 2;
        document.querySelectorAll("#dice-buttons button").forEach(function (b) {
          b.classList.toggle("selected", parseInt(b.dataset.die, 10) === 20);
        });
        document.querySelectorAll("#dice-count-buttons button").forEach(function (b) {
          b.classList.toggle("selected", parseInt(b.dataset.count, 10) === 2);
        });
      }
      updateDiceMode();
    });

    updateDiceMode();

    loadMessages();
    loadAiChat();
    // The 15-second fallback refresh covers the board AND the roll log
    // AND the AI Chat. Realtime drops on phones (sleep, background
    // tabs), and the fallback used to refresh only the board, so a roll
    // on another phone never showed up until the Dice tab was reopened.
    setInterval(function () { loadMessages(); loadAiChat(); refreshRollsList(); musicResyncTick(); }, 15000);
    // DM events poll (v226): the live feed stays silent for dm_events
    // on some clients, so check for new ones every 3 seconds. The
    // dedup set keeps an event that arrives both ways from playing twice.
    setInterval(pollDmEvents, 3000);
    // Character-change poll (v230): the live feed stays silent for
    // character_changes on some clients too, so the automatic
    // animations need the same 3-second fallback.
    setInterval(pollCharacterChanges, 3000);
    // Battle-state poll (v231): the turn highlight needs the same
    // fallback. Without it, a turn advanced on one screen never
    // reaches the others, because the live feed stays silent.
    setInterval(pollBattleState, 3000);
    // A background tab's 3-second timers are throttled by the browser
    // to about once a minute, so a tab that sat in the background
    // while changes happened would only catch up a minute late (and a
    // backlog of queued animations would push the newest ones further
    // out). The moment the tab becomes visible again, run all three
    // polls at once so it catches up immediately instead of waiting
    // for the throttled interval.
    document.addEventListener("visibilitychange", function () {
      if (!document.hidden) { pollDmEvents(); pollCharacterChanges(); pollBattleState(); }
    });
    window.addEventListener("focus", function () { pollDmEvents(); pollCharacterChanges(); pollBattleState(); });
    loadCombatants();
    loadMusicState();
    document.querySelectorAll("[data-music-toggle]").forEach(function (btn) {
      btn.addEventListener("click", function () { musicToggle(); });
    });
    document.querySelectorAll("[data-music-skip]").forEach(function (btn) {
      btn.addEventListener("click", function () { musicToggleSkipVote(); });
    });
    document.querySelectorAll("[data-music-volume]").forEach(function (el) {
      el.addEventListener("input", function () { musicSetVolume(parseInt(el.value, 10) / 100); });
      // The change event fires when the slider is released; a backup for
      // browsers that swallow input events mid-drag.
      el.addEventListener("change", function () { musicSetVolume(parseInt(el.value, 10) / 100); });
    });
    // Sound effects toggle and volume (v227, Settings under Audio).
    // Top-level sfx functions; initApp only wires the controls.
    document.querySelectorAll("[data-sfx-enabled]").forEach(function (el) {
      el.checked = sfxEnabled;
      el.addEventListener("change", function () { sfxSetEnabled(el.checked); });
    });
    document.querySelectorAll("[data-sfx-volume]").forEach(function (el) {
      el.value = Math.round(sfxVolume * 100);
      el.addEventListener("input", function () { sfxSetVolume(parseInt(el.value, 10) / 100); });
      el.addEventListener("change", function () { sfxSetVolume(parseInt(el.value, 10) / 100); });
    });
    // Test sound button (v234, fix-batch item 60): a real click that
    // starts the SFX context and plays the heal sound, so the user can
    // hear the effects work and restore audio after an interruption.
    // The old one-shot pointerdown unlock is gone: it fired once even
    // if the context never started, and a poll-driven sound is never
    // itself a gesture. The music Play tap also starts the SFX context
    // (see musicStart).
    document.querySelectorAll("[data-sfx-test]").forEach(function (btn) {
      btn.addEventListener("click", function () { onTestSoundClick(); });
    });
    document.querySelectorAll("[data-music-mode-select]").forEach(function (sel) {
      sel.addEventListener("change", function () { musicSetManualMood(sel.value); });
    });
    // Put the user back on the tab they were on when they left, if this
    // is still the same session. A full close clears sessionStorage, so
    // a fresh start still lands on Home, the overview.
    var savedTab = null;
    try { savedTab = sessionStorage.getItem("hub-current-tab"); } catch (e) {}
    var startTab = (savedTab && document.getElementById("tab-" + savedTab)) ? savedTab : "home";
    // A music-start push opens the Table with #music; land straight on
    // the Music tab instead of Home. The push itself never starts audio.
    if (location.hash === "#music") startTab = "music";
    switchTab(startTab, false);
    // Tag this history entry with the starting tab, so the back
    // button can return to it. This replaces the entry, it does not
    // add one: opening the app is not a step back, and Back from the
    // starting tab leaves the site.
    try { history.replaceState({ tab: startTab }, "", location.href); } catch (e) {}
    musicUpdateUI();
  }

  // The browser back and forward buttons walk through the tabs.
  // A popstate carries the tab in its state; switch to it without
  // pushing another entry, so back and forward mirror each other.
  // If the app is not showing (store window or gate), do nothing.
  window.addEventListener("popstate", function (e) {
    var app = $("app");
    if (app && app.classList.contains("hidden")) return;
    var tab = e.state && e.state.tab;
    if (tab && document.getElementById("tab-" + tab)) switchTab(tab, false);
  });

  initGate();
})();
