// Auto-anim rehearsal — client-logic harness (node).
// Extracts battleTrackStart / battleTrackObserve / battleTerminalCheck
// VERBATIM from the staged app.js and drives them against stubs,
// with db.rpc implemented as a faithful JS mirror of the SQL
// fire_battle_terminal_once (marker + live-row re-verification).
// The SQL fixtures (test4_terminal.sql) prove the real RPC; this
// harness proves the client decides and asks correctly.
const fs = require("fs");
const src = fs.readFileSync(process.env.HOME + "/workspace/dnd-hub/app.js", "utf8");
const start = src.indexOf("function battleTrackStart");
const end = src.indexOf("// Report the finished battle");
if (start < 0 || end < 0 || end <= start) {
  console.error("EXTRACTION FAILED"); process.exit(1);
}
const code = src.slice(start, end);

// ---- stubs -------------------------------------------------------------
let combatants = [];
let battleTrack = null;
let battleState = { round: 1, current_combatant_id: null };
let configured = true;
let currentUser = { id: "dm-user" };
let actingDm = true;
function isActingDm() { return actingDm; }
function campaignId() { return "camp-1"; }

const server = { marker: null, events: [] };
const rpcCalls = [];
const db = {
  rpc(name, args) {
    rpcCalls.push({ name, args });
    if (name !== "fire_battle_terminal_once") return Promise.resolve({ data: null, error: null });
    if (server.marker === args.p_battle_key) return Promise.resolve({ data: null, error: null });
    const es = combatants.filter(c => c.side === "enemy" && c.hp > 0).length;
    const ed = combatants.filter(c => c.side === "enemy" && c.hp <= 0).length;
    const ps = combatants.filter(c => c.side === "party" && c.hp > 0).length;
    const pp = combatants.filter(c => c.side === "party").length;
    if (args.p_result === "victory") {
      if (es > 0 || (ed === 0 && !args.p_enemies_seen) || ps === 0)
        return Promise.resolve({ data: null, error: null });
    } else {
      if (es === 0 || ps > 0 || (pp === 0 && !args.p_party_down_seen))
        return Promise.resolve({ data: null, error: null });
    }
    server.marker = args.p_battle_key;
    server.events.push({ text: args.p_result === "victory" ? "Victory!" : "Defeat!", effect: args.p_result === "victory" ? "sparkle" : "down" });
    return Promise.resolve({ data: "evt-id", error: null });
  }
};

eval(code);

// ---- scenario driver ---------------------------------------------------
let seq = 0;
function C(side, hp, createdMin) {
  seq++;
  return { id: "c" + seq, side, hp, max_hp: 20, is_boss: false, character_id: side === "party" ? "char" + seq : null,
           created_at: "2026-12-10T20:0" + createdMin + ":00.000Z" };
}
const tick = () => new Promise(r => setImmediate(r));
let failures = 0;
function check(label, cond) {
  console.log((cond ? "PASS" : "FAIL") + "  " + label);
  if (!cond) failures++;
}
function resetWorld() {
  combatants = []; rpcCalls.length = 0;
  server.marker = null; server.events = [];
  actingDm = true; seq = 0;
  battleTrackStart(true);
}

(async function main() {
  // C1+C2: mid-battle — enemies standing, then one down -> no ask.
  resetWorld();
  combatants = [C("party", 10, 0), C("party", 10, 0), C("enemy", 12, 1), C("enemy", 9, 1)];
  battleTrackObserve(); await tick();
  check("C1 mid-battle: no rpc call", rpcCalls.length === 0);
  combatants[2].hp = 0;
  battleTrackObserve(); await tick();
  check("C2 one enemy down, one standing: no rpc call", rpcCalls.length === 0);

  // C3: last enemy drops -> exactly one victory ask, one event.
  combatants[3].hp = 0;
  battleTrackObserve(); await tick();
  check("C3 last enemy down: one rpc call", rpcCalls.length === 1);
  check("C3 result is victory", rpcCalls.length && rpcCalls[0].args.p_result === "victory");
  check("C3 one event recorded", server.events.length === 1 && server.events[0].text === "Victory!");

  // C4: re-observe the same snapshot -> client does not ask again.
  battleTrackObserve(); await tick();
  check("C4 re-observe: still one rpc call (terminalSent)", rpcCalls.length === 1);

  // C5: reload (fresh tracker) -> client asks, server marker refuses.
  battleTrackStart(false);
  battleTrackObserve(); await tick();
  check("C5 reload: client asked again", rpcCalls.length === 2);
  check("C5 reload: still one event (server marker)", server.events.length === 1);

  // C10: reinforcements after the fire -> no second event (v1 limit).
  combatants.push(C("enemy", 15, 5));
  battleTrackStart(false);
  battleTrackObserve(); await tick();
  check("C10 reinforcements: no second event", server.events.length === 1);

  // C6: rout — enemies seen standing, then removed entirely.
  resetWorld();
  combatants = [C("party", 10, 0), C("enemy", 12, 1), C("enemy", 9, 1)];
  battleTrackObserve(); await tick();
  combatants = combatants.filter(c => c.side === "party");
  battleTrackObserve(); await tick();
  check("C6 rout (all enemies removed): victory fired once",
    rpcCalls.length === 1 && server.events.length === 1 && server.events[0].text === "Victory!");
  check("C6 enemies_seen carried true", rpcCalls.length && rpcCalls[0].args.p_enemies_seen === true);

  // C7: wipe -> defeat once, and no victory.
  resetWorld();
  combatants = [C("party", 0, 0), C("party", 0, 0), C("enemy", 9, 1)];
  battleTrackObserve(); await tick();
  battleTrackObserve(); await tick();
  check("C7 wipe: exactly one defeat", rpcCalls.length === 1 && server.events.length === 1 && server.events[0].text === "Defeat!");
  check("C7 defeat effect is 'down'", server.events.length && server.events[0].effect === "down");

  // C8: no-enemy tracker -> never asks.
  resetWorld();
  combatants = [C("party", 10, 0), C("party", 0, 0)];
  battleTrackObserve(); await tick();
  check("C8 party-only tracker: no rpc call", rpcCalls.length === 0);

  // C9: non-DM client on a terminal snapshot -> never asks.
  resetWorld();
  actingDm = false;
  combatants = [C("party", 10, 0), C("enemy", 0, 1)];
  battleTrackObserve(); await tick();
  check("C9 non-DM client: no rpc call", rpcCalls.length === 0);
  actingDm = true;

  // C11: hook-driven battle — combatants change under an open DM
  // client; the next observation fires exactly once.
  resetWorld();
  combatants = [C("party", 10, 0), C("enemy", 4, 1)];
  battleTrackObserve(); await tick();
  combatants = [C("party", 10, 0), C("enemy", 0, 1)]; // REST write lands
  battleTrackObserve(); await tick();
  battleTrackObserve(); await tick();
  check("C11 hook-driven drop: one victory", rpcCalls.length === 1 && server.events.length === 1);

  // C12: mutual wipe snapshot -> neither.
  resetWorld();
  combatants = [C("party", 0, 0), C("enemy", 0, 1)];
  battleTrackObserve(); await tick();
  check("C12 mutual wipe: no rpc call", rpcCalls.length === 0);

  console.log(failures === 0 ? "CLIENT HARNESS: ALL PASS" : "CLIENT HARNESS: " + failures + " FAILURES");
  process.exit(failures === 0 ? 0 : 1);
})();
