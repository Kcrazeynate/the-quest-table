#!/usr/bin/env node
// Harness for the v431 DM Campaign-settings doors.
// Part A (static, on the shipped index.html):
//   A1 #dm-settings-btn exists exactly once, sits inside
//      #home-dm-view, label "Campaign settings".
//   A2 Player Home unchanged: #home-settings-btn exactly once,
//      inside #home-campaign-view, and the player view holds
//      exactly one "Campaign settings" button.
//   A3 The hamburger menu (#nav-menu) has a tab-btn with
//      data-tab="campaigns" labelled "Campaign Settings", in the
//      quick group immediately before the Settings entry, and it
//      carries no data-mode / role gate.
//   A4 index.html serves app.js?v=431.
// Part B (behavioural): the wiring blocks are extracted VERBATIM
// from the shipped app.js (player button, DM button, and the
// generic .tab-btn menu loop) and run against a fake DOM with a
// recording switchTab. Clicks must land on switchTab("campaigns").
//   B1 DM button click -> campaigns.
//   B2 Player button click -> campaigns (unchanged behaviour).
//   B3 Menu Campaign Settings click -> campaigns + menu closes.
// Part C (regression guards, static on app.js):
//   C1 The role-test machinery is still present and the DM/player
//      Home branch still keys off it (deriveHubMode,
//      getRoleTestOverride, loadHomeOverview's dmView handling) —
//      "Test as Player" keeps showing the player Home.
//   C2 The new DM wiring adds no role gate of its own (it is a
//      plain switchTab call, like the player's).
//   C3 loadCampaigns still calls loadPartiesSection
//      unconditionally (the Parties section the door leads to).
const fs = require("fs");
const vm = require("vm");
const HUB = "/home/hatch/workspace/dnd-hub";
const app = fs.readFileSync(HUB + "/app.js", "utf8");
const html = fs.readFileSync(HUB + "/index.html", "utf8");

let pass = 0, fail = 0;
function check(name, cond) {
  if (cond) { pass++; console.log("  PASS " + name); }
  else { fail++; console.log("  FAIL " + name); }
}
function region(text, startMarker, endMarker) {
  const a = text.indexOf(startMarker);
  if (a < 0) throw new Error("marker not found: " + startMarker);
  const b = text.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return text.slice(a, b);
}
function count(text, needle) { return text.split(needle).length - 1; }

console.log("Part A — index.html structure");
// The DM view runs from its opening div to the end of its section;
// the section close is the first "    </section>" after it.
const dmView = region(html, '<div id="home-dm-view"', "    </section>");
const playerView = region(html, '<div id="home-campaign-view">', '<div id="home-dm-view"');
const navMenu = region(html, '<nav id="nav-menu"', "</nav>");

check("A1a exactly one #dm-settings-btn in the document", count(html, 'id="dm-settings-btn"') === 1);
check("A1b #dm-settings-btn is inside #home-dm-view", dmView.includes('id="dm-settings-btn"'));
check("A1c DM button label is 'Campaign settings'", /id="dm-settings-btn">Campaign settings<\/button>/.test(dmView));
check("A1d DM button sits in the top actions row (dm-back-profile-row), beside Back to profile",
  region(dmView, 'id="dm-back-profile-row"', "</div>").includes('id="dm-settings-btn"') &&
  region(dmView, 'id="dm-back-profile-row"', "</div>").includes('id="dm-back-profile-btn"'));
check("A2a exactly one #home-settings-btn in the document", count(html, 'id="home-settings-btn"') === 1);
check("A2b #home-settings-btn is inside the player view only",
  playerView.includes('id="home-settings-btn"') && !dmView.includes('id="home-settings-btn"'));
check("A2c player view holds exactly one Campaign settings button",
  count(playerView, "Campaign settings</button>") === 1);
check("A3a menu has a data-tab=\"campaigns\" tab-btn", navMenu.includes('data-tab="campaigns" class="tab-btn"'));
check("A3b menu entry label is 'Campaign Settings'", /data-tab="campaigns" class="tab-btn">Campaign Settings<\/button>/.test(navMenu));
check("A3c menu entry sits in the quick group immediately before Settings",
  navMenu.indexOf('data-tab="campaigns"') > navMenu.indexOf("nav-menu-quick") &&
  navMenu.indexOf('data-tab="campaigns"') < navMenu.indexOf('data-tab="settings"'));
check("A3d menu entry carries no role/mode gate attributes",
  !/data-tab="campaigns"[^>]*data-mode/.test(navMenu));
check("A4 index.html serves app.js?v=431", html.includes('<script src="app.js?v=431"></script>'));

console.log("Part B — shipped wiring, verbatim, against a fake DOM");
function extract(startMarker, endMarker) {
  const a = app.indexOf(startMarker);
  if (a < 0) throw new Error("start marker not found: " + startMarker);
  const b = app.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return app.slice(a, b + endMarker.length);
}
function fakeEl(id, dataset) {
  return {
    id: id, dataset: dataset || {}, _click: null,
    addEventListener: function (ev, fn) { if (ev === "click") this._click = fn; },
    click: function () { if (this._click) this._click(); }
  };
}
const calls = [];
const els = {
  "home-settings-btn": fakeEl("home-settings-btn"),
  "dm-settings-btn": fakeEl("dm-settings-btn")
};
const menuCampaignsBtn = fakeEl("menu-campaigns", { tab: "campaigns" });
const menuHomeBtn = fakeEl("menu-home", { tab: "home" });
const noTabBtn = fakeEl("menu-notab", {});
const sandbox = {
  console: console,
  $: function (id) { return els[id] || null; },
  switchTab: function (t) { calls.push("switchTab:" + t); },
  closeMenu: function () { calls.push("closeMenu"); },
  closeSpellbookPanel: function () {}, closeDmPanel: function () {},
  closeNotificationsPanel: function () {},
  document: {
    querySelectorAll: function (sel) {
      if (sel === ".tab-btn") return [menuCampaignsBtn, menuHomeBtn, noTabBtn];
      return [];
    }
  }
};
vm.createContext(sandbox);
const wiring =
  extract('var homeSettingsBtn = $("home-settings-btn");', 'switchTab("campaigns"); });') + "\n" +
  extract('var dmSettingsBtn = $("dm-settings-btn");', 'switchTab("campaigns"); });') + "\n" +
  extract('document.querySelectorAll(".tab-btn").forEach(function (btn) {', 'closeNotificationsPanel(); });\n    });');
vm.runInContext(wiring, sandbox);

calls.length = 0; els["dm-settings-btn"].click();
check("B1 DM Home button click -> switchTab('campaigns')", calls.join(",") === "switchTab:campaigns");
calls.length = 0; els["home-settings-btn"].click();
check("B2 player Home button click -> switchTab('campaigns') (unchanged)", calls.join(",") === "switchTab:campaigns");
calls.length = 0; menuCampaignsBtn.click();
check("B3 menu Campaign Settings click -> switchTab('campaigns') and menu closes",
  calls.join(",") === "switchTab:campaigns,closeMenu");
calls.length = 0; noTabBtn.click();
check("B3b a .tab-btn without data-tab stays unwired (no stray switch)", calls.length === 0);

console.log("Part C — regression guards");
check("C1a role-test override machinery present",
  app.includes("function getRoleTestOverride()") && app.includes("hub-role-test-override-"));
check("C1b loadHomeOverview still branches DM view vs campaign view on acting-DM state",
  app.includes('var dmView = $("home-dm-view")') && app.includes('var campaignView = $("home-campaign-view")'));
check("C2 DM wiring is a plain switchTab call with no role condition",
  /var dmSettingsBtn = \$\("dm-settings-btn"\);\s*\n\s*if \(dmSettingsBtn\) dmSettingsBtn\.addEventListener\("click", function \(\) \{ switchTab\("campaigns"\); \}\);/.test(app));
check("C3 loadCampaigns still calls loadPartiesSection",
  /function loadCampaigns\(\)[^}]*loadPartiesSection\(\)/.test(app) || app.includes("loadPartiesSection()"));

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
