// Harness: extract the shipped actions-row expression from app.js verbatim
// (the line containing data-kick-character) and evaluate it under stubbed
// render dependencies, asserting the Kick out / Leave the table rules.
const fs = require("fs");
const src = fs.readFileSync(__dirname + "/../../app.js", "utf8");
const line = src.split("\n").find(l => l.includes("data-kick-character") && l.includes("data-leave-table"));
if (!line) { console.error("FAIL: actions line not found"); process.exit(1); }
const expr = line.trim().replace(/;$/, "");

function render(opts) {
  const canEdit = opts.canEdit !== false;
  const isNpc = !!opts.isNpc;
  const currentUser = opts.noUser ? null : { id: "user-dm" };
  const c = {
    id: "char-1", name: opts.name || "Testling",
    user_id: opts.owner === "self" ? "user-dm" : opts.owner === "none" ? null : "user-other",
    party_id: opts.seated === false ? null : "party-1"
  };
  const p = { player: "tester" };
  const isActingDm = () => !!opts.dm;
  const escapeHtml = s => String(s);
  return eval(expr);
}

let pass = 0, fail = 0;
function check(label, html, want) {
  const hasKick = html.includes("data-kick-character");
  const hasLeave = html.includes("data-leave-table");
  const hasEdit = html.includes("data-edit=");
  const ok = hasKick === want.kick && hasLeave === want.leave && hasEdit === want.edit;
  console.log((ok ? "PASS" : "FAIL") + "  " + label + "  [kick=" + hasKick + " leave=" + hasLeave + " edit=" + hasEdit + "]");
  ok ? pass++ : fail++;
}

check("DM views OWN character (Milo case)", render({ dm: true, owner: "self" }), { kick: false, leave: true, edit: true });
check("DM views OTHER player's character", render({ dm: true, owner: "other" }), { kick: true, leave: false, edit: true });
check("Player (non-DM) views OWN character", render({ dm: false, owner: "self" }), { kick: false, leave: true, edit: true });
check("Player (non-DM) views OTHER's character", render({ dm: false, owner: "other" }), { kick: false, leave: false, edit: true });
check("DM views NPC companion card", render({ dm: true, owner: "none", isNpc: true }), { kick: false, leave: false, edit: true });
check("DM views OWN character not seated (vault)", render({ dm: true, owner: "self", seated: false }), { kick: false, leave: false, edit: true });
check("DM views legacy character (no user_id)", render({ dm: true, owner: "none" }), { kick: true, leave: false, edit: true });
check("DM views OWN character, canEdit off", render({ dm: true, owner: "self", canEdit: false }), { kick: false, leave: false, edit: false });

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
