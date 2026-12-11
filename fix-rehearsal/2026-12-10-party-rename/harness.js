// Harness for the staged party-rename app change.
// Extracts renamePartyFlow and the renameHtml gate VERBATIM from the
// staged app.js and exercises them against stubs. Run: node harness.js
const fs = require("fs");
const src = fs.readFileSync(__dirname + "/app.js", "utf8");

let pass = 0, fail = 0;
function check(label, cond) {
  if (cond) { pass++; console.log("PASS  " + label); }
  else { fail++; console.log("FAIL  " + label); }
}

// ---- 1. Render gate: the renameHtml construction, verbatim ----
const gateStart = src.indexOf('var renameHtml = "";');
const gateEnd = src.indexOf('var transferHtml = "";');
if (gateStart < 0 || gateEnd < 0) { console.log("FAIL  gate snippet not found"); process.exit(1); }
const gateSnippet = src.slice(gateStart, gateEnd);
function escapeHtml(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}
function buildRenameHtml(dm, p) {
  let renameHtml;
  eval(gateSnippet.replace("var renameHtml", "renameHtml"));
  return renameHtml;
}
const fakeParty = { id: "party-1", name: "Nathan & Angela" };
const dmHtml = buildRenameHtml(true, fakeParty);
check("DM card includes the rename input", dmHtml.includes('data-party-rename-name="party-1"'));
check("DM card input is prefilled with the current name", dmHtml.includes('value="Nathan &amp; Angela"'));
check("DM card includes the Rename table button", dmHtml.includes('data-party-rename="party-1"') && dmHtml.includes("Rename table"));
check("DM card includes the note line", dmHtml.includes('data-party-rename-note="party-1"'));
check("DM card input carries the 60-char cap", dmHtml.includes('maxlength="60"'));
const playerHtml = buildRenameHtml(false, fakeParty);
check("player card has NO rename control at all", playerHtml === "" && !playerHtml.includes("party-rename"));

// ---- 2. renamePartyFlow, verbatim, against stubs ----
const flowStart = src.indexOf("async function renamePartyFlow");
const flowEnd = src.indexOf("\n  }", src.indexOf('"Table name saved."', flowStart)) + 4;
if (flowStart < 0 || flowEnd < 4) { console.log("FAIL  flow not found"); process.exit(1); }
const flowSrc = src.slice(flowStart, flowEnd);

let rpcCalls, rpcResult, party, inputEl, noteEl, reloads;
function resetStubs(value) {
  rpcCalls = []; rpcResult = { data: true, error: null }; reloads = 0;
  party = { id: "party-1", name: "Old Name" };
  inputEl = { value: value };
  noteEl = { textContent: "" };
}
const listStub = {
  querySelector(sel) {
    if (sel.includes("rename-name")) return inputEl;
    if (sel.includes("rename-note")) return noteEl;
    return null;
  }
};
const $ = (id) => (id === "parties-list" ? listStub : null);
const partyById = (id) => (party && party.id === id ? party : null);
const db = { rpc(name, args) { rpcCalls.push([name, args]); return Promise.resolve(rpcResult); } };
const loadPartiesSection = async () => { reloads++; /* re-render wipes the note, like the real one */ noteEl = { textContent: "" }; };

eval(flowSrc.replace("async function renamePartyFlow", "globalThis.renamePartyFlow = async function"));

(async () => {
  // blank name -> note, no RPC
  resetStubs("   ");
  await renamePartyFlow("party-1");
  check("blank name: note says give it a name", noteEl.textContent === "Give the party a name.");
  check("blank name: no RPC call", rpcCalls.length === 0);

  // same name -> note, no RPC
  resetStubs("Old Name");
  await renamePartyFlow("party-1");
  check("same name: note says already the table name", noteEl.textContent === "That is already the table name.");
  check("same name: no RPC call", rpcCalls.length === 0);

  // success -> RPC with trimmed name, in-memory updated, note set after reload
  resetStubs("  New Name  ");
  await renamePartyFlow("party-1");
  check("success: one RPC call to rename_party", rpcCalls.length === 1 && rpcCalls[0][0] === "rename_party");
  check("success: RPC got the party id and the TRIMMED name",
    rpcCalls[0][1].p_party_id === "party-1" && rpcCalls[0][1].p_name === "New Name");
  check("success: in-memory party renamed", party.name === "New Name");
  check("success: section reloaded once", reloads === 1);
  check("success: note after reload says saved", noteEl.textContent === "Table name saved.");

  // server rejection (non-DM) -> server message in the note, no reload
  resetStubs("Other Name");
  rpcResult = { data: null, error: { message: "Only the party DM can rename the party." } };
  await renamePartyFlow("party-1");
  check("server rejection: note carries the server message",
    noteEl.textContent === "Could not rename the table: Only the party DM can rename the party.");
  check("server rejection: in-memory name untouched, no reload", party.name === "Old Name" && reloads === 0);

  // RPC missing (migration not run yet) -> points at rename-party.sql
  resetStubs("Other Name");
  rpcResult = { data: null, error: { message: "Could not find the function public.rename_party(uuid, text) in the schema cache" } };
  await renamePartyFlow("party-1");
  check("missing RPC: note names migrations/rename-party.sql",
    noteEl.textContent.includes("migrations/rename-party.sql"));

  console.log("\n" + pass + " passed, " + fail + " failed");
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
