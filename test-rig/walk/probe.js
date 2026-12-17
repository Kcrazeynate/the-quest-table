#!/usr/bin/env node
// Adjudication probe: dump the real DOM for the walk's failed checks.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
function out(label, v) { console.log("\n### " + label + "\n" + (typeof v === "string" ? v : JSON.stringify(v, null, 1)).slice(0, 2400)); }
(async () => {
  const dm = await launch("probe-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dm.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  // 1. campaign cards + buttons (DM)
  await openTab(dm, "campaigns"); await sleep(1500);
  out("DM campaign cards", await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-campaigns .card")).map(c => {
    const name = (c.querySelector("h3,h4,.card-title") || {}).textContent || (c.textContent || "").slice(0, 40);
    return { name: name.trim().slice(0, 44), btns: Array.from(c.querySelectorAll("button")).map(b => (b.textContent || "").trim()).slice(0, 8) };
  }))()`));
  // 2. pending: where is Pendina in the DM's DOM?
  await openTab(dm, "characters"); await sleep(1500);
  out("DM DOM search Pendina", await dm.evalSafe(`(() => {
    const hits = [];
    document.querySelectorAll("*").forEach(el => {
      if (el.children.length === 0 && (el.textContent || "").includes("Pendina")) {
        let p = el, chain = [];
        for (let i = 0; i < 6 && p; i++) { chain.push(p.tagName + (p.id ? "#" + p.id : "") + (p.className ? "." + String(p.className).split(" ")[0] : "")); p = p.parentElement; }
        hits.push(chain.join(" < "));
      }
    });
    return hits.slice(0, 4);
  })()`));
  // 3. Rigwald card: Combat section + HP controls
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const head = card && (card.querySelector(".npc-summary") || card); if (head) { head.scrollIntoView({ block: "center" }); head.click(); } return true; })()`);
  await sleep(1000);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && Array.from(card.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Combat"); if (b) b.click(); return true; })()`);
  await sleep(1000);
  out("Rigwald card controls (Combat)", await dm.evalSafe(`(() => {
    const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald"));
    if (!card) return "no card";
    return {
      inputs: Array.from(card.querySelectorAll("input")).map(i => ({ id: i.id, name: i.name, cls: i.className, ph: i.placeholder, val: i.value, type: i.type })).slice(0, 10),
      btns: Array.from(card.querySelectorAll("button")).map(b => (b.textContent || "").trim()).slice(0, 22),
    };
  })()`));
  // 4. log form submit + effect row
  await openTab(dm, "log"); await sleep(1500);
  out("Log effect add", await dm.evalSafe(`(async () => {
    const t = document.querySelector("#log-optional-toggle");
    if (t && !t.classList.contains("hidden")) t.click();
    await new Promise(r => setTimeout(r, 800));
    const add = document.querySelector("#log-effect-add");
    if (add) add.click();
    await new Promise(r => setTimeout(r, 1200));
    const rows = document.querySelectorAll("#log-effect-rows .effect-row").length;
    const allRows = document.querySelectorAll("#log-effect-rows > *").length;
    return { rows, allRows, effectsHtml: (document.querySelector("#log-effects") || {}).innerHTML ? document.querySelector("#log-effects").innerHTML.slice(0, 300) : null };
  })()`));
  out("Log submit with location", await dm.evalSafe(`(async () => {
    const title = document.querySelector("#log-title");
    if (title) { title.value = "Probe entry"; title.dispatchEvent(new Event("input", { bubbles: true })); }
    const body = document.querySelector("#log-body");
    if (body) { body.value = "Probe body text."; body.dispatchEvent(new Event("input", { bubbles: true })); }
    const sel = document.querySelector("#log-location-rows .location-where");
    let locOk = false;
    if (sel) { const opt = Array.from(sel.options).find(o => (o.textContent || "").includes("Rig Ruins")); if (opt) { sel.value = opt.value; sel.dispatchEvent(new Event("change", { bubbles: true })); locOk = true; } }
    const f = document.querySelector("#log-form");
    if (f) f.requestSubmit();
    await new Promise(r => setTimeout(r, 3500));
    const listed = (document.body.innerText || "").includes("Probe entry");
    const err = (document.querySelector("#log-form .error, #tab-log .error") || {}).textContent || null;
    return { locOk, listed, err, listText: ((document.querySelector("#log-list") || {}).innerText || "").slice(0, 200) };
  })()`));
  // 5. quests buttons
  await openTab(dm, "quests"); await sleep(1500);
  out("Quest tab buttons", await dm.evalSafe(`(() => {
    const scope = document.querySelector("#tab-quests");
    if (!scope) return "no tab";
    return { btns: Array.from(scope.querySelectorAll("button")).map(b => ({ t: (b.textContent || "").trim().slice(0, 30), cls: b.className, al: b.getAttribute("aria-label") })).slice(0, 20),
             text: (scope.innerText || "").slice(0, 300) };
  })()`));
  // 6. battle buttons + next turn + clear modal
  await openTab(dm, "battle"); await sleep(2000);
  out("Battle buttons", await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-battle button")).map(b => (b.textContent || "").trim()).slice(0, 24))()`));
  await dm.evalSafe(`(() => { const b = Array.from(document.querySelectorAll("#tab-battle button")).find(x => /next turn/i.test(x.textContent || "")); if (b) { b.scrollIntoView({ block: "center" }); b.click(); } return true; })()`);
  await sleep(2000);
  out("Battle round after Next Turn", await dm.evalSafe(`(() => (document.querySelector("#battle-round") || {}).textContent || "")()`));
  await dm.evalSafe(`(() => { const b = document.querySelector("#clear-battle-btn"); if (b) b.click(); return true; })()`);
  await sleep(2000);
  out("After clear click: modals", await dm.evalSafe(`(() => Array.from(document.querySelectorAll(".modal:not(.hidden), [role=dialog]:not(.hidden)")).map(m => ({ id: m.id, text: (m.innerText || "").slice(0, 240) })).slice(0, 4))()`));
  // 7. profile menu (achievements?)
  out("Profile menu", await dm.evalSafe(`(async () => {
    const pill = document.querySelector("#profile-pill, .profile-pill, [data-profile]") || Array.from(document.querySelectorAll("button")).find(b => (b.textContent || "").includes("Rig DM"));
    if (pill) pill.click();
    await new Promise(r => setTimeout(r, 1200));
    return Array.from(document.querySelectorAll("button, a")).filter(e => e.offsetParent !== null).map(e => (e.textContent || "").trim()).filter(t => /achieve|profile|friend|notif/i.test(t)).slice(0, 12);
  })()`));
  await dm.close();

  const p1 = await launch("probe-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await openTab(p1, "campaigns"); await sleep(1500);
  out("P1 campaign cards", await p1.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-campaigns .card")).map(c => {
    const name = (c.querySelector("h3,h4,.card-title") || {}).textContent || (c.textContent || "").slice(0, 40);
    return { name: name.trim().slice(0, 44), btns: Array.from(c.querySelectorAll("button")).map(b => (b.textContent || "").trim()).slice(0, 8) };
  }))()`));
  await p1.close();
  process.exit(0);
})();
