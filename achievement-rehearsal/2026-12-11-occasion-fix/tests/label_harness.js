// Label harness for the occasion fix: pulls the REAL tier-label
// functions out of the patched app.js and send-badge-push.js and
// checks the battery. Character for Every Occasion must show its
// name alone everywhere; genuinely tiered badges keep their labels.
"use strict";
const fs = require("fs");

function extract(src, startMarker, endMarker) {
  const a = src.indexOf(startMarker);
  if (a < 0) throw new Error("start marker not found: " + startMarker);
  const b = src.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return src.slice(a, b);
}

const app = fs.readFileSync(process.env.HOME + "/workspace/dnd-hub/app.js", "utf8");
const appFns = extract(app, "function toRoman(n)", "function renderScorecardAchievements")
  + extract(app, "function achvFallbackTierLabel", "async function loadAchvDefs");
const appScope = new Function(appFns + "\nreturn { achievementTierLabel, achvFallbackTierLabel };")();

const push = fs.readFileSync(process.env.HOME + "/workspace/dnd-hub-push/send-badge-push.js", "utf8");
const pushFns = extract(push, "const UNITS", "async function main");
const pushScope = new Function(pushFns + "\nreturn { tierLabel };")();

let pass = 0, fail = 0;
function check(what, got, want) {
  if (got === want) { pass++; console.log("PASS  " + what + " -> " + JSON.stringify(got)); }
  else { fail++; console.log("FAIL  " + what + " -> got " + JSON.stringify(got) + ", want " + JSON.stringify(want)); }
}

const OCC = { key: "character_for_every_occasion", name: "Character for Every Occasion" };
// The fix: name alone, no "Level III", in all three implementations.
check("app achievementTierLabel occasion t3", appScope.achievementTierLabel(OCC, 3), "Character for Every Occasion");
check("app fallback occasion t3", appScope.achvFallbackTierLabel("character_for_every_occasion", 3, OCC.name), "Character for Every Occasion");
check("push tierLabel occasion t3", pushScope.tierLabel("character_for_every_occasion", OCC.name, 3), "Character for Every Occasion");
// Genuinely tiered badges keep their labels.
check("app healing_hands t50", appScope.achievementTierLabel({ key: "healing_hands", name: "Healing Hands" }, 50), "50 HP healed");
check("push healing_hands t500", pushScope.tierLabel("healing_hands", "Healing Hands", 500), "500 HP healed");
check("app seasoned t5", appScope.achievementTierLabel({ key: "seasoned_adventurer", name: "Seasoned Adventurer" }, 5), "Level V");
check("push seasoned t5", pushScope.tierLabel("seasoned_adventurer", "Seasoned Adventurer", 5), "Level V");
// Treasure Hunter's tier IS the gold amount and the shipped
// convention renders it Roman ("D gold" for 500) in both places —
// pre-existing behaviour, unchanged by this fix; what matters is
// that app and push agree.
check("app treasure t500", appScope.achievementTierLabel({ key: "treasure_hunter", name: "Treasure Hunter", unit: "gold" }, 500), "D gold");
check("push treasure t500", pushScope.tierLabel("treasure_hunter", "Treasure Hunter", 500), "D gold");
check("app campaign_created t3", appScope.achievementTierLabel({ key: "campaign_created", name: "Campaign Creator", unit: "campaigns created" }, 3), "III campaigns created");
check("push campaign_created t3", pushScope.tierLabel("campaign_created", "Campaign Creator", 3), "III campaigns created");
check("app campaign_created t1", appScope.achievementTierLabel({ key: "campaign_created", name: "Campaign Creator", unit: "campaigns created" }, 1), "First campaign created");
check("push campaign_created t1", pushScope.tierLabel("campaign_created", "Campaign Creator", 1), "First campaign created");
check("app first_character t1", appScope.achievementTierLabel({ key: "first_character", name: "First Character" }, 1), "First Character");
check("app fallback generic t4", appScope.achvFallbackTierLabel("some_badge", 4, "Some Badge"), "Level IV");
check("push generic unitless t2", pushScope.tierLabel("some_badge", "Some Badge", 2), "Level II");

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
