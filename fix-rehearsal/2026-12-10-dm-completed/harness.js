#!/usr/bin/env node
// Harness for the v430 DM Home "Completed campaigns" section.
// Extracts the relevant code VERBATIM from app.js (escapeHtml,
// campaignId, tableId, the new renderCompletedCampaigns +
// tableCompletedCampaigns, and the player-branch call shape) and
// drives it against a fake DOM box. The pre-v425 player inline
// renderer is reproduced as a golden reference so the refactor can
// be checked for byte-identical player output.
// Scenarios:
//   T1 DM Home, table has a completed campaign -> section renders
//      (heading, card, name, Finished date, View button)
//   T2 DM Home, completed campaigns exist only at OTHER tables ->
//      no section (box emptied)
//   T3 DM Home, no completed campaigns anywhere -> no section
//   T4 View click opens the campaign in place (setActiveCampaign +
//      switchCampaignInPlace with the right id); View on the
//      campaign already being viewed is a no-op
//   T5 Player rendering unchanged: the shared renderer fed the
//      player filter (all completed, cross-table) produces HTML
//      byte-identical to the pre-v430 inline player code
//   T6 DM viewing a completed campaign: its card carries
//      "Viewing now", the section still renders
//   T7 No current table (tableId null) -> no section, no throw
const fs = require("fs");
const app = fs.readFileSync("/home/hatch/workspace/dnd-hub/app.js", "utf8");
const indexHtml = fs.readFileSync("/home/hatch/workspace/dnd-hub/index.html", "utf8");

function extract(startMarker, endMarker) {
  const a = app.indexOf(startMarker);
  if (a < 0) throw new Error("start marker not found: " + startMarker);
  const b = app.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return app.slice(a, b);
}

// ---------- code under test (verbatim from app.js) ----------
const escapeBlock = extract("  function escapeHtml(", "\n  }\n") + "\n  }\n";
const idBlock = extract("  function campaignId() {", "  // Gate errors") ;
const renderBlock = extract("  function renderCompletedCampaigns(box, campaigns) {", "  async function loadHomeOverview()");

// ---------- fake DOM ----------
function fakeBox() {
  const box = { _html: "", buttons: [] };
  Object.defineProperty(box, "innerHTML", {
    get: function () { return this._html; },
    set: function (v) {
      this._html = v;
      this.buttons = [];
      const re = /data-completed-view="([^"]*)"/g;
      let m;
      while ((m = re.exec(v)) !== null) {
        const btn = { dataset: { completedView: m[1] }, _click: null,
          addEventListener: function (ev, fn) { if (ev === "click") this._click = fn; } };
        this.buttons.push(btn);
      }
    }
  });
  box.querySelectorAll = function (sel) {
    if (sel !== "[data-completed-view]") throw new Error("unexpected selector " + sel);
    return this.buttons;
  };
  return box;
}

// ---------- globals the extracted code reads ----------
let myCampaigns = [];
let currentCampaign = null;
let currentParty = null;
const calls = [];
function setActiveCampaign(id) { calls.push(["setActiveCampaign", id]); }
function switchCampaignInPlace(id) { calls.push(["switchCampaignInPlace", id]); }

const sandbox = { myCampaigns: null };
const code = escapeBlock + "\n" + idBlock + "\n" + renderBlock + "\n" +
  "this.__x = { renderCompletedCampaigns: renderCompletedCampaigns, tableCompletedCampaigns: tableCompletedCampaigns };";
const fn = new Function("myCampaigns", "currentCampaign", "currentParty", "setActiveCampaign", "switchCampaignInPlace",
  code + "\nreturn this.__x;");
// Rebind per scenario: the extracted functions close over the
// Function parameters, so build a fresh instance per scenario with
// that scenario's globals.
function build(mc, cc, cp) {
  const f = new Function("myCampaigns", "currentCampaign", "currentParty", "setActiveCampaign", "switchCampaignInPlace",
    code + "\nreturn this.__x;");
  return f(mc, cc, cp, setActiveCampaign, switchCampaignInPlace);
}

// ---------- golden reference: the pre-v430 player inline code ----------
function goldenPlayerHtml(completedOptions, cur) {
  if (!completedOptions.length) return "";
  return '<h3>Completed campaigns</h3><div class="list">' +
    completedOptions.map(function (c) {
      var when = c.completed_at ? new Date(c.completed_at).toLocaleDateString() : "";
      return '<div class="card"><p class="title">' + escapeHtmlRef(c.name) + '</p>' +
        '<p class="meta">Finished' + (when ? ' ' + escapeHtmlRef(when) : '') + (cur && c.id === cur.id ? ' · Viewing now' : '') + '</p>' +
        '<div class="row"><button type="button" data-completed-view="' + escapeHtmlRef(c.id) + '">View</button></div></div>';
    }).join("") + '</div>';
}
const escapeHtmlRef = (function () {
  const f = new Function(escapeBlock + "\nreturn escapeHtml;");
  return f();
})();

// ---------- fixtures ----------
const T1 = "party-table-1", T2 = "party-table-2";
const frozen = { id: "camp-frozen", name: "Couples Campaign", party_id: T1, completed_at: "2026-12-05T03:34:12Z", owner_id: "u-nathan" };
const otherDone = { id: "camp-other-done", name: "Old Solo Tale", party_id: T2, completed_at: "2026-11-01T00:00:00Z", owner_id: "u-nathan" };
const dragon = { id: "camp-dragon", name: "Dragon of Icespire Peak", party_id: T1, completed_at: null, owner_id: "u-nathan" };
const fresh = { id: "camp-fresh", name: "new test", party_id: T2, completed_at: null, owner_id: "u-rick" };

let pass = 0, fail = 0;
function check(name, cond) {
  if (cond) { pass++; console.log("PASS " + name); }
  else { fail++; console.log("FAIL " + name); }
}

// T1: DM Home, current table has a completed campaign
(function () {
  calls.length = 0;
  const x = build([frozen, dragon], dragon, { id: T1 });
  const box = fakeBox();
  x.renderCompletedCampaigns(box, x.tableCompletedCampaigns());
  check("T1 section renders heading", box.innerHTML.indexOf("<h3>Completed campaigns</h3>") === 0);
  check("T1 card names the campaign", box.innerHTML.indexOf("Couples Campaign") >= 0);
  check("T1 card shows Finished + date", /Finished \d/.test(box.innerHTML));
  check("T1 exactly one View button", box.buttons.length === 1 && box.buttons[0].dataset.completedView === "camp-frozen");
  check("T1 active campaign not listed", box.innerHTML.indexOf("Dragon of Icespire Peak") < 0);
})();

// T2: completed campaigns only at other tables -> no section
(function () {
  const x = build([otherDone, dragon], dragon, { id: T1 });
  const box = fakeBox();
  box.innerHTML = "stale";
  x.renderCompletedCampaigns(box, x.tableCompletedCampaigns());
  check("T2 box emptied, no section", box.innerHTML === "");
})();

// T3: no completed campaigns anywhere -> no section
(function () {
  const x = build([dragon], dragon, { id: T1 });
  const box = fakeBox();
  x.renderCompletedCampaigns(box, x.tableCompletedCampaigns());
  check("T3 box empty", box.innerHTML === "");
})();

// T4: View click behaviour
(function () {
  calls.length = 0;
  const x = build([frozen, dragon], dragon, { id: T1 });
  const box = fakeBox();
  x.renderCompletedCampaigns(box, x.tableCompletedCampaigns());
  box.buttons[0]._click();
  check("T4 View calls setActiveCampaign + switchCampaignInPlace",
    calls.length === 2 && calls[0][0] === "setActiveCampaign" && calls[0][1] === "camp-frozen" &&
    calls[1][0] === "switchCampaignInPlace" && calls[1][1] === "camp-frozen");
  // Viewing-now no-op: current campaign IS the completed one
  calls.length = 0;
  const x2 = build([frozen, dragon], frozen, { id: T1 });
  const box2 = fakeBox();
  x2.renderCompletedCampaigns(box2, x2.tableCompletedCampaigns());
  box2.buttons[0]._click();
  check("T4 View on the viewed campaign is a no-op", calls.length === 0);
})();

// T5: player rendering byte-identical to the pre-v425 inline code
(function () {
  const all = [frozen, otherDone, dragon];
  const x = build(all, dragon, { id: T1 });
  const box = fakeBox();
  const playerFilter = all.filter(function (c) { return !!c.completed_at; });
  x.renderCompletedCampaigns(box, playerFilter);
  check("T5 player HTML identical to golden", box.innerHTML === goldenPlayerHtml(playerFilter, dragon));
  const boxE = fakeBox();
  x.renderCompletedCampaigns(boxE, []);
  check("T5 player empty case identical", boxE.innerHTML === goldenPlayerHtml([], dragon));
})();

// T6: DM viewing the completed campaign itself
(function () {
  const x = build([frozen, dragon], frozen, { id: T1 });
  const box = fakeBox();
  x.renderCompletedCampaigns(box, x.tableCompletedCampaigns());
  check("T6 section renders while viewing completed", box.innerHTML.indexOf("Couples Campaign") >= 0);
  check("T6 card marked Viewing now", box.innerHTML.indexOf("· Viewing now") >= 0);
})();

// T7: no current table -> nothing, no throw
(function () {
  const x = build([frozen], null, null);
  const box = fakeBox();
  let threw = false;
  try { x.renderCompletedCampaigns(box, x.tableCompletedCampaigns()); } catch (e) { threw = true; }
  check("T7 no table -> empty box, no throw", !threw && box.innerHTML === "");
})();

// Static checks on the shipped files
(function () {
  const dmViewStart = indexHtml.indexOf('id="home-dm-view"');
  const dmBoxAt = indexHtml.indexOf('id="dm-completed-campaigns"');
  const dmViewEnd = indexHtml.indexOf("</section>", dmViewStart);
  check("S1 dm container exists inside home-dm-view", dmViewStart >= 0 && dmBoxAt > dmViewStart && dmBoxAt < dmViewEnd);
  check("S2 player container still present", indexHtml.indexOf('id="home-completed-campaigns"') >= 0);
  const pickerAt = app.indexOf('renderHomeStoryPicker($("dm-campaign-picker"), "dm-campaign-select")');
  const renderAt = app.indexOf('renderCompletedCampaigns($("dm-completed-campaigns"), tableCompletedCampaigns())');
  const dmScreenAt = app.indexOf("loadDmScreen();", pickerAt);
  check("S3 DM branch renders the section", pickerAt >= 0 && renderAt > pickerAt && renderAt < dmScreenAt);
  const playerBranchAt = app.indexOf('renderCompletedCampaigns($("home-completed-campaigns"), completedOptions)');
  check("S4 player branch uses the shared renderer", playerBranchAt >= 0);
  check("S5 Next story code untouched", app.indexOf('id="home-next-campaign-btn">Next story</button>') >= 0 &&
    app.indexOf("nextCampaignPartyId = nextPartyId;") >= 0);
})();

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
