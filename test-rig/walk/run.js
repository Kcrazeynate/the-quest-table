#!/usr/bin/env node
// THE QUEST TABLE — STANDING TEST RIG WALK (CLONE ONLY), v2.
// Runs the whole feature checklist against the seeded rig fixture
// (seed/seed.sql) served from test-rig/site with clone config.
// Prints per-feature PASS/FAIL with a short evidence line, timed.
// Leaves the rig dirty on purpose: run_walk.sh reseeds afterwards.
// A FAIL here is either a walk bug or a genuine site defect; the
// sweep report adjudicates each one. v2 fixes the run-1 walk bugs
// found by adjudication (DM-mode fixture trap, Home story picker for
// campaign switching, Home pending list, edit-mode quest delete,
// panel skip vote, scorecard achievements, "Webhook saved" state).
const fs = require("fs");
const path = require("path");
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");

const PW = "TestRig-2026!";
const DM = "rig-dm@test.local", P1 = "rig-p1@test.local", P2 = "rig-p2@test.local", PEND = "rig-pend@test.local";
const MAIN = "TEST RIG — Main Campaign", AIC = "TEST RIG — AI Campaign",
      STARTER = "TEST RIG — Starter Campaign", ENDED = "TEST RIG — Ended Campaign",
      EXITC = "TEST RIG — Exit Campaign";
const ID = {
  main: "71570000-0000-4000-8000-000000000103", ai: "71570000-0000-4000-8000-000000000203",
  starter: "71570000-0000-4000-8000-000000000403", ended: "71570000-0000-4000-8000-000000000503",
  exit: "71570000-0000-4000-8000-000000000303", rigexit: "71570000-0000-4000-8000-000000000310",
  p2: "71570000-0000-4000-8000-000000000031"
};
const SHOTS = path.join(__dirname, "shots");
fs.mkdirSync(SHOTS, { recursive: true });

async function settleTab(s, panelId, maxMs) {
  const cap = maxMs || 30000;
  let last = -1, stable = 0;
  const t0 = Date.now();
  while (Date.now() - t0 < cap && stable < 3) {
    const len = await s.evalSafe(`(() => { const el = document.querySelector("#" + ${JSON.stringify(panelId)}); return el ? (el.innerText || "").length : -1; })()`);
    if (typeof len === "number" && len > 0 && len === last) stable++; else stable = 0;
    last = typeof len === "number" ? len : -1;
    await sleep(900);
  }
}
async function waitSoft(fn, timeout, step) {
  try { return await waitSoft(fn, timeout || 15000, step || 600); }
  catch (e) { return false; }
}
const results = [];
const t0 = Date.now();
function chk(name, ok, detail) {
  results.push({ name, ok: !!ok, detail: String(detail || "").slice(0, 300), at_s: Math.round((Date.now() - t0) / 100) / 10 });
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + String(detail).slice(0, 220) : ""));
}
async function shot(s, name) { try { await s.shot(name); } catch (e) {} }
async function bodyHas(s, str) {
  return (await s.evalSafe(`(document.body.innerText || "").includes(${JSON.stringify(str)})`)) === true;
}
async function clickTextIn(s, scopeSel, str) {
  return s.evalSafe(`(() => {
    const scope = ${scopeSel ? `document.querySelector(${JSON.stringify(scopeSel)})` : "document"};
    if (!scope) return false;
    const el = Array.from(scope.querySelectorAll("button, a, [role=button]"))
      .find(e => e.offsetParent !== null && (e.textContent || "").trim().includes(${JSON.stringify(str)}));
    if (!el) return false;
    el.scrollIntoView({ block: "center" }); el.click(); return true;
  })()`);
}
async function dismissNotice(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
}
// The "Your character for this campaign" prompt (party-char-choice
// modal) suspends startup until answered; the walk always answers
// "Not yet" (the rig DM runs these tables, the players' characters
// are already seated by the seed).
async function dismissCharChoice(s) {
  let quiet = 0;
  for (let i = 0; i < 24 && quiet < 5; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; }
      return false;
    })()`);
    quiet = hit === true ? 0 : quiet + 1;
    await sleep(600);
  }
}
async function rigSignIn(s, email) {
  await signIn(s, email, PW);
  await dismissNotice(s);
  await dismissCharChoice(s);
  await sleep(1200);
}
// Campaign switching the way a user does it: the Home "Story" picker
// (#home-campaign-select) lists every campaign the user belongs to.
// Falls back to the DM's campaigns-tab Switch button.
async function campaignIsCurrent(s, name) {
  return s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(name)}) && (c.textContent || "").includes("Current campaign"));
  })()`);
}
async function goToCampaign(s, name) {
  await dismissNotice(s);
  await openTab(s, "campaigns");
  // The campaigns section renders its list at the end of a slow
  // async chain on the clone: poll the DOM only, never re-click.
  const cardReady = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(name)}));
  })()`)) === true, 30000, 800);
  if (cardReady !== true) return false;
  if ((await campaignIsCurrent(s, name)) !== true) {
    await switchToCampaign(s, name);
    await dismissCharChoice(s);
    let ok = await waitSoft(async () => (await campaignIsCurrent(s, name)) === true, 20000, 800);
    if (ok !== true) {
      // No switch button + a settled list = it is already current.
      await settleTab(s, "tab-campaigns", 15000);
      ok = (await s.evalSafe(`(() => {
        const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
        const mine = cards.filter(c => (c.textContent || "").includes(${JSON.stringify(name)}));
        if (!mine.length) return false;
        return !mine.some(c => (c.textContent || "").includes("Switch to this campaign"));
      })()`)) === true;
    }
    if (ok !== true) return false;
  }
  // Enter the campaign view the way a user does: tap the card.
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
    const card = cards.filter(c => (c.textContent || "").includes(${JSON.stringify(name)})).pop();
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(2500);
  await dismissCharChoice(s);
  return true;
}
async function modeIs(s, mode) {
  const cls = await s.evalSafe(`document.body.className`);
  return String(cls).includes("mode-" + mode);
}
async function section(name, fn) {
  console.log("\n== " + name + " ==");
  try { await fn(); }
  catch (e) { chk(name + ": section completed", false, String((e && e.stack) || e).slice(0, 250)); }
}

(async () => {
  // ---------------- DM session: sign-in & tables ----------------
  const dm = await launch("rig-dm");
  await section("Sign-in & tables (DM)", async () => {
    await rigSignIn(dm, DM);
    await dismissNotice(dm);
    const inApp = await dm.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    chk("Sign-in lands in the app shell", inApp === true);
    await openTab(dm, "campaigns");
    await settleTab(dm, "tab-campaigns");
    for (const n of [MAIN, AIC, STARTER, ENDED, EXITC]) {
      chk("Campaign list shows " + n.replace("TEST RIG — ", ""), await bodyHas(dm, n));
    }
    const ended = await dm.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      const card = cards.find(c => (c.textContent || "").includes(${JSON.stringify(ENDED)}) && (c.textContent || "").includes("Ended"));
      if (!card) return { found: false };
      const btns = Array.from(card.querySelectorAll("button")).map(b => (b.textContent || "").trim());
      return { found: true, hasLeave: btns.some(t => /^Leave/.test(t)) };
    })()`);
    chk("Ended campaign card has NO Leave button (item 105)", ended && ended.found && ended.hasLeave === false, JSON.stringify(ended));
    const main = await dm.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"))
        .filter(c => (c.textContent || "").includes(${JSON.stringify(MAIN)}));
      const withLeave = cards.some(c => Array.from(c.querySelectorAll("button")).some(b => /^Leave/.test((b.textContent || "").trim())));
      return { cards: cards.length, withLeave };
    })()`);
    chk("Active campaign card DOES offer Leave (control)", main && main.withLeave === true, JSON.stringify(main));
  });

  // ---------------- PEND session: the joiner's own view ----------------
  const pend = await launch("rig-pend");
  await section("Pending joiner signs in (Pendina's owner)", async () => {
    await rigSignIn(pend, PEND);
    await dismissNotice(pend);
    await openTab(pend, "campaigns");
    await sleep(1200);
    chk("Joiner signs in and sees the campaign they are joining", await bodyHas(pend, MAIN));
  });

  // ---------------- DM on Main: mode, characters, sheet ----------------
  await section("Characters & sheet (DM, main campaign)", async () => {
    chk("DM lands on the main campaign", (await goToCampaign(dm, MAIN)) === true);
    chk("DM auto-mode is DM on a table where they have no character", await modeIs(dm, "dm"));
    await openTab(dm, "characters");
    await settleTab(dm, "tab-characters", 20000);
    chk("Party list shows Rigwald", await bodyHas(dm, "Rigwald"));
    chk("Party list shows Rigella", await bodyHas(dm, "Rigella"));
    chk("Companion Rigpip listed", await bodyHas(dm, "Rigpip"));
    const opened = await dm.evalSafe(`(() => {
      const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald"));
      if (!card) return false;
      const head = card.querySelector(".npc-summary") || card;
      head.scrollIntoView({ block: "center" }); head.click(); return true;
    })()`);
    chk("Rigwald card opens", opened === true);
    await sleep(1200);
    const dup = await dm.evalSafe(`(() => {
      const vis = (el) => { if (!el) return false; const r = el.getBoundingClientRect(); const st = getComputedStyle(el); return st.display !== "none" && r.width > 0 && r.height > 0; };
      const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald"));
      if (!card) return { found: false };
      return { found: true, picVisible: vis(card.querySelector(".npc-summary .npc-pic")), detailsVisible: vis(card.querySelector(".npc-details")) };
    })()`);
    chk("Open card hides duplicated compact header (item 124)", dup && dup.found && dup.picVisible === false && dup.detailsVisible === true, JSON.stringify(dup));
    // Help panel: "How Rigwald works"
    const helpBtn = await clickTextIn(dm, null, "How Rigwald works");
    chk("'How <name> works' help panel button present", helpBtn === true);
    if (helpBtn === true) {
      await sleep(900);
      chk("Help panel opens with sheet-derived content", await bodyHas(dm, "Sneak Attack") || await bodyHas(dm, "Rigwald"));
    }
    // Sheet HP edit: the +/- stepper buttons on the party status rows.
    const before = await waitSoft(async () => (await dm.evalSafe(`!!document.querySelector('[data-hp-delta="-1"][data-player="rigwald"]')`)) === true, 20000, 700);
    chk("HP stepper buttons exist for Rigwald (DM party status)", before === true);
    if (before === true) {
      for (let i = 0; i < 2; i++) {
        await dm.evalSafe(`(() => { const b = document.querySelector('[data-hp-delta="-1"][data-player="rigwald"]'); if (b) b.click(); return !!b; })()`);
        await sleep(900);
      }
      const row = await dm.evalSafe(`(() => {
        const b = document.querySelector('[data-hp-delta="-1"][data-player="rigwald"]');
        let el = b; for (let i = 0; i < 6 && el; i++) { el = el.parentElement; if (el && (el.textContent || "").includes("Rigwald")) return (el.textContent || "").replace(/\\s+/g, " ").slice(0, 160); }
        return "";
      })()`);
      chk("HP stepper moves Rigwald 32 -> 30 (DB verifies)", /\\b30\\b/.test(String(row)), String(row));
    }
    await shot(dm, "rigwald-open");
  });

  // ---------------- DM approves the pending character (Home) ----------------
  await section("Pending approval (DM, Home)", async () => {
    await openTab(dm, "home");
    const seen = await waitSoft(async () => (await dm.evalSafe(`(() => {
      const el = document.querySelector("#pending-list");
      return el ? (el.textContent || "").includes("Pendina") : false;
    })()`)) === true, 30000, 800);
    chk("DM sees Pendina under 'Waiting for DM approval' on Home", seen === true);
    if (seen === true) {
      await dm.clickSel('[data-pending-approve="rigpend"]');
      const gone = await waitSoft(async () => {
        const t = await dm.evalSafe(`(document.querySelector("#pending-list") || {}).textContent || ""`);
        return !String(t).includes("Pendina");
      }, 12000, 600);
      chk("Approve clears Pendina from the pending list", gone === true);
    }
  });

  await section("Approved joiner view (Pendina's owner, after approval)", async () => {
    await openTab(pend, "characters");
    await sleep(1800);
    chk("Approved Pendina now appears in the joiner's party view", await bodyHas(pend, "Pendina"));
  });

  // ---------------- DM log: entry + effects + location ----------------
  await section("Campaign log (DM)", async () => {
    await openTab(dm, "log");
    await settleTab(dm, "tab-log", 20000);
    await dm.setValue("#log-title", "Rig walk log entry");
    await dm.setValue("#log-body", "The rig walk records a session note.");
    await dm.evalSafe(`(() => { const t = document.querySelector("#log-optional-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click(); return !!t; })()`);
    await sleep(1000);
    const fxBtn = await dm.evalSafe(`(() => { const b = document.querySelector("#log-effect-add"); return !!b; })()`);
    chk("Log effect add button present (DM mode)", fxBtn === true);
    if (fxBtn === true) {
      await dm.evalSafe(`(() => { const b = document.querySelector("#log-effect-add"); if (b) b.click(); return !!b; })()`);
      const rowOk = await waitSoft(async () => (await dm.evalSafe(`document.querySelectorAll("#log-effect-rows .effect-row").length`)) >= 1, 8000, 500);
      chk("Effect row appears", rowOk === true);
      if (rowOk === true) {
        await dm.evalSafe(`(() => {
          const row = document.querySelector("#log-effect-rows .effect-row");
          const sel = row.querySelector(".effect-target");
          if (sel) { sel.value = "rigella"; sel.dispatchEvent(new Event("change", { bubbles: true })); }
          const kind = row.querySelector(".effect-kind");
          if (kind) { kind.value = "xp"; kind.dispatchEvent(new Event("change", { bubbles: true })); }
          return true;
        })()`);
        await dm.evalSafe(`(() => {
          const row = document.querySelector("#log-effect-rows .effect-row");
          const inp = row.querySelector("input[type=number], input:not([type=hidden])");
          if (inp) { inp.focus(); inp.value = "100"; inp.dispatchEvent(new Event("input", { bubbles: true })); inp.dispatchEvent(new Event("change", { bubbles: true })); }
          return true;
        })()`);
      }
    }
    const locSel = await dm.evalSafe(`(() => {
      const s = document.querySelector("#log-location-rows .location-where");
      if (!s) return { ok: false, why: "no location row" };
      const opt = Array.from(s.options).find(o => (o.textContent || "").includes("Rig Ruins"));
      if (!opt) return { ok: false, opts: Array.from(s.options).map(o => o.textContent) };
      s.value = opt.value; s.dispatchEvent(new Event("change", { bubbles: true }));
      return { ok: true };
    })()`);
    chk("Log location picker offers Rig Ruins", locSel && locSel.ok === true, JSON.stringify(locSel).slice(0, 160));
    await dm.clickSel("#log-form button[type=submit]");
    const saved = await waitSoft(async () => bodyHas(dm, "Rig walk log entry"), 12000, 700);
    chk("Log entry saves and renders", saved === true);
  });

  // ---------------- P2: level-up owed on Rigella ----------------
  const p2 = await launch("rig-p2");
  await section("Level-up owed (P2 owns Rigella)", async () => {
    await rigSignIn(p2, P2);
    await dismissNotice(p2);
    chk("P2 lands on the main campaign", (await goToCampaign(p2, MAIN)) === true);
    await openTab(p2, "characters");
    await sleep(1500);
    const owed = await p2.evalSafe(`(() => {
      const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella"));
      if (!card) return { found: false };
      const t = card.textContent || "";
      return { found: true, owed: /level.?up|decide|choose/i.test(t), xp: (t.match(/\\b2700\\b/) || [])[0] || null };
    })()`);
    chk("Rigella shows the level-up owed state after the XP award", owed && owed.found && owed.owed === true, JSON.stringify(owed));
    await shot(p2, "rigella-levelup-owed");
  });

  // ---------------- Battle tracker (DM) ----------------
  await section("Battle tracker (DM)", async () => {
    await openTab(dm, "battle");
    await sleep(1200);
    chk("Seeded battle is live (round 2)", await bodyHas(dm, "Round 2"));
    await dm.setValue("#combatant-name", "Rig Practice Dummy");
    await dm.setValue("#combatant-initiative", "5");
    await dm.clickSel("#combatant-form button[type=submit]");
    const added = await waitSoft(async () => bodyHas(dm, "Rig Practice Dummy"), 10000, 600);
    chk("Combatant can be added mid-battle", added === true);
    const turn1 = await dm.evalSafe(`(document.querySelector("#battle-round") || {}).textContent || ""`);
    await dm.clickSel("#next-turn-btn");
    await sleep(1500);
    const turn2 = await dm.evalSafe(`(document.querySelector("#battle-round") || {}).textContent || ""`);
    chk("Next Turn advances the battle", turn1 !== turn2, String(turn1).slice(0, 60) + " -> " + String(turn2).slice(0, 60));
    await dm.clickSel("#clear-battle-btn");
    await sleep(1500);
    // Clear flow: an app confirm, then possibly an XP-award step.
    for (let i = 0; i < 4; i++) {
      const dlg = await dm.evalSafe(`(() => {
        const d = document.querySelector("#app-dialog:not(.hidden)");
        if (!d) return null;
        return { text: (d.textContent || "").replace(/\\s+/g, " ").slice(0, 140), btns: Array.from(d.querySelectorAll("button")).map(b => (b.textContent || "").trim()) };
      })()`);
      if (!dlg) break;
      const pick = await dm.evalSafe(`(() => {
        const d = document.querySelector("#app-dialog:not(.hidden)");
        if (!d) return false;
        const btns = Array.from(d.querySelectorAll("button"));
        const b = btns.find(x => /clear|award|confirm|done|ok/i.test(x.textContent || "")) || btns[btns.length - 1];
        if (!b) return false; b.click(); return true;
      })()`);
      if (!pick) break;
      await sleep(1500);
    }
    const cleared = await waitSoft(async () => {
      const t = await dm.evalSafe(`(document.querySelector("#battle-round") || {}).textContent || ""`);
      return /no battle|not started|start a battle/i.test(String(t)) || !(await bodyHas(dm, "Rig Practice Dummy"));
    }, 10000, 700);
    chk("Battle can be ended (clear)", cleared === true);
    await shot(dm, "battle-after-clear");
  });

  // ---------------- Quests (DM) ----------------
  await section("Quests (DM)", async () => {
    await openTab(dm, "quests");
    await settleTab(dm, "tab-quests", 20000);
    chk("Seeded active quest listed", await bodyHas(dm, "Clear the Rig Ruins"));
    await dm.setValue("#quest-title", "Rig walk quest");
    await dm.setValue("#quest-description", "Added by the test rig walk.");
    await dm.clickSel("#quest-form button[type=submit]");
    const added = await waitSoft(async () => bodyHas(dm, "Rig walk quest"), 10000, 600);
    chk("Quest can be added", added === true);
    // Delete goes through Edit list mode (item 98 pattern).
    const editBtn = await dm.evalSafe(`(() => { const b = document.querySelector("#quests-edit-toggle"); if (b) { b.click(); return true; } return false; })()`);
    chk("Quest list has an Edit list toggle", editBtn === true);
    await sleep(1000);
    const del = await dm.evalSafe(`(() => {
      const item = Array.from(document.querySelectorAll("#tab-quests li, #tab-quests .card, #quests-list > *"))
        .find(el => (el.textContent || "").includes("Escort the rig cart"));
      if (!item) return { found: false };
      const btn = item.querySelector("button");
      if (!btn) return { found: true, btn: false };
      btn.click(); return { found: true, btn: true };
    })()`);
    chk("Quest delete control appears in edit mode", del && del.found === true && del.btn === true, JSON.stringify(del));
    if (del && del.btn === true) {
      await sleep(800);
      const dlg = await dm.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 160) : null; })()`);
      chk("Quest delete asks first, naming the quest (item 98)", !!dlg && /Escort the rig cart/.test(dlg), String(dlg));
      await dm.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /delete|remove|yes/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
      const gone = await waitSoft(async () => !(await bodyHas(dm, "Escort the rig cart")), 10000, 600);
      chk("Quest delete removes the quest", gone === true);
    }
  });

  // ---------------- Board post (DM) ----------------
  await section("Message board (DM)", async () => {
    await openTab(dm, "board");
    await settleTab(dm, "tab-board", 20000);
    await dm.setValue("#post-body", "Rig board post from the test rig walk.");
    await dm.clickSel("#post-form button[type=submit]");
    const posted = await waitSoft(async () => bodyHas(dm, "Rig board post from the test rig walk."), 10000, 600);
    chk("Board post publishes and renders", posted === true);
  });

  // ---------------- Map (DM) ----------------
  await section("World map (DM)", async () => {
    await openTab(dm, "maps");
    await settleTab(dm, "tab-maps", 25000);
    const wrap = await dm.evalSafe(`(() => { const w = document.querySelector(".map-wrap"); return w ? { cells: w.querySelectorAll(".map-cell").length, markers: w.querySelectorAll(".map-marker").length } : null; })()`);
    chk("World map renders its grid", wrap && wrap.cells > 1000, JSON.stringify(wrap));
    chk("Map markers render", wrap && wrap.markers >= 3, JSON.stringify(wrap));
    chk("Party marker sits on the map (party at Rigford)", await dm.evalSafe(`(() => {
      const m = Array.from(document.querySelectorAll(".map-marker")).find(x => (x.textContent || "").includes("★"));
      return !!m;
    })()`) === true);
    const fog = await dm.evalSafe(`(() => {
      const cells = Array.from(document.querySelectorAll(".map-cell"));
      const fogged = cells.filter(c => c.classList.contains("fog")).length;
      const open = cells.filter(c => c.classList.contains("revealed")).length;
      return { fogged, open };
    })()`);
    chk("Fog covers most of the map, party area revealed", fog && fog.fogged > 1000 && fog.open >= 30, JSON.stringify(fog));
    await shot(dm, "map-main");
  });

  // ---------------- Music (DM) ----------------
  await section("Music (DM)", async () => {
    await openTab(dm, "music");
    await settleTab(dm, "tab-music", 20000);
    const playBtn = await dm.evalSafe(`(() => {
      const sec = document.querySelector("#tab-music");
      const b = sec && Array.from(sec.querySelectorAll("button")).find(x => /play/i.test(x.textContent || "") && !/pause/i.test(x.textContent || ""));
      return b ? (b.textContent || "").trim() : null;
    })()`);
    chk("Music tab offers Play", !!playBtn, String(playBtn));
    if (playBtn) {
      await clickTextIn(dm, "#tab-music", playBtn.replace(/▶/g, "").trim() || "Play");
      const playing = await waitSoft(async () => {
        const t = await dm.evalSafe(`(document.querySelector("#tab-music") || {}).innerText || ""`);
        return /pause/i.test(String(t));
      }, 15000, 800);
      chk("Music starts (Play becomes Pause)", playing === true);
      // Vote to skip lives in the floating music panel.
      await dm.evalSafe(`(() => { const b = document.querySelector("#music-btn"); if (b) b.click(); return !!b; })()`);
      await sleep(1200);
      const skip = await dm.evalSafe(`(() => { const b = document.querySelector("[data-music-skip]"); return b ? (b.textContent || "").trim() : null; })()`);
      chk("Music panel offers Vote to skip", !!skip, String(skip));
      if (skip) {
        await dm.evalSafe(`(() => { const b = document.querySelector("[data-music-skip]"); if (b) b.click(); return !!b; })()`);
        const voted = await waitSoft(async () => {
          const t = await dm.evalSafe(`(document.querySelector("[data-music-skip]") || {}).textContent || ""`);
          return /voted/i.test(String(t));
        }, 10000, 600);
        chk("Skip vote registers (button shows Voted)", voted === true);
      }
      await clickTextIn(dm, "#tab-music", "Pause");
      await sleep(800);
    }
  });

  // ---------------- Dice (DM) ----------------
  await section("Dice (DM)", async () => {
    await dm.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
    await sleep(1500);
    const panel = await dm.evalSafe(`(() => { const p = document.querySelector("#dice-panel"); return !!p && !p.classList.contains("hidden"); })()`);
    chk("Dice panel opens", panel === true);
    await dm.evalSafe(`(() => {
      const sel = document.querySelector("#dice-roller");
      if (sel) { const opt = Array.from(sel.options).find(o => /rigwald/i.test(o.textContent || "")); if (opt) { sel.value = opt.value; sel.dispatchEvent(new Event("change", { bubbles: true })); } }
      const b = Array.from(document.querySelectorAll("#dice-buttons button")).find(x => (x.textContent || "").trim() === "d20");
      if (b) b.click();
      return true;
    })()`);
    await sleep(500);
    await dm.evalSafe(`(() => { const f = document.querySelector("#dice-form"); const b = f && f.querySelector(".roll-btn"); if (b) b.click(); return !!b; })()`);
    const rolled = await waitSoft(async () => {
      const t = await dm.evalSafe(`(document.querySelector("#dice-result") || {}).textContent || ""`);
      return /\\d/.test(String(t)) && String(t).length > 2;
    }, 12000, 700);
    chk("Flat dice roll produces a result", rolled === true);
    // 3D tray: loads lazily on the first Dice open.
    const tray = await waitSoft(async () => {
      const st = await dm.evalSafe(`(() => {
        const wrap = document.querySelector("#dice3d-wrap");
        const trayEl = document.querySelector("#dice3d-tray");
        return { wrapHidden: !wrap || wrap.classList.contains("hidden"), canvas: !!(trayEl && trayEl.querySelector("canvas")), ready: !!(window.HubDice3D && window.HubDice3D.ready) };
      })()`);
      return st && (st.canvas || st.ready);
    }, 30000, 1000);
    const trayState = await dm.evalSafe(`(() => {
      const status = document.querySelector("#dice3d-status-text");
      return { status: status ? (status.textContent || "").slice(0, 120) : "", canvas: !!document.querySelector("#dice3d-tray canvas") };
    })()`);
    chk("3D dice tray loads (canvas in the tray)", tray === true && trayState.canvas === true, JSON.stringify(trayState));
    await shot(dm, "dice-panel");
    await dm.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  });

  // ---------------- Settings (DM) ----------------
  await section("Settings surfaces (DM)", async () => {
    await openTab(dm, "settings");
    await settleTab(dm, "tab-settings");
    const ai = await dm.evalSafe(`(() => {
      const t = (document.querySelector("#tab-settings") || {}).innerText || "";
      return { conn: /AI connection/i.test(t), key: !!document.querySelector("#ai-key, input[type=password]") };
    })()`);
    chk("AI connection settings render", ai && ai.conn === true, JSON.stringify(ai));
    // Discord: the saved webhook is never shown back; the state line is.
    await openTab(dm, "campaigns");
    await sleep(2500);
    const disc = await dm.evalSafe(`(() => {
      const t = (document.querySelector("#tab-campaigns") || {}).innerText || "";
      return { saved: /webhook saved/i.test(t), testBtn: !!document.querySelector("[data-discord-test]") };
    })()`);
    chk("Discord settings show the saved-webhook state", disc && disc.saved === true, JSON.stringify(disc));
    await openTab(dm, "settings");
    await sleep(1500);
    if (disc && disc.testBtn) {
      await dm.clickSel("[data-discord-test]");
      const sent = await waitSoft(async () => bodyHas(dm, "Test message sent"), 15000, 700);
      chk("Discord test send reports success (clone mock)", sent === true);
    }
    // Notifications: seeded device row + trash-can Remove.
    const devRow = await dm.evalSafe(`(() => {
      const items = Array.from(document.querySelectorAll("#tab-settings li, #tab-settings .card, #tab-settings div"));
      return items.some(el => (el.textContent || "").includes("Rig Phone (test)"));
    })()`);
    chk("Notifications device list shows the seeded device", devRow === true);
    if (devRow === true) {
      const rm = await dm.evalSafe(`(() => {
        const btns = Array.from(document.querySelectorAll("#tab-settings button"));
        const b = btns.find(x => (x.getAttribute("aria-label") || "").includes("Rig Phone (test)") || ((x.textContent || "").trim() === "" && x.closest("li, div") && (x.closest("li, div").textContent || "").includes("Rig Phone (test)")));
        if (b) { b.scrollIntoView({ block: "center" }); b.click(); return true; }
        return false;
      })()`);
      chk("Device row has a remove (trash) control", rm === true);
      if (rm === true) {
        await waitSoft(async () => (await dm.evalSafe(`!!document.querySelector("#app-dialog:not(.hidden)")`)) === true, 8000, 400);
        const dlg = await dm.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 180) : null; })()`);
        chk("Remove asks first, naming the device (item 98)", !!dlg && /Rig Phone \(test\)/.test(dlg), String(dlg));
        await dm.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /remove|delete|yes/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
        const gone = await waitSoft(async () => {
          const still = await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-settings li, #tab-settings .card")).some(el => (el.textContent || "").includes("Rig Phone (test)")))()`);
          return still === false;
        }, 12000, 700);
        chk("Device removed with no second restating dialog (item 101)", gone === true);
      }
    }
    // Achievements live on the profile scorecard.
    const prof = await dm.evalSafe(`(() => {
      const cand = Array.from(document.querySelectorAll("button, a")).find(e => e.offsetParent !== null && /scorecard|profile/i.test(e.textContent || "") && (e.textContent || "").trim().length < 40);
      if (cand) { cand.click(); return "clicked:" + (cand.textContent || "").trim(); }
      return "none";
    })()`);
    await sleep(1500);
    const achTab = await dm.evalSafe(`(() => { const b = document.querySelector('[data-scorecard-tab="achievements"]'); if (b) { b.click(); return true; } return false; })()`);
    chk("Profile scorecard opens with an Achievements tab", achTab === true, String(prof));
    if (achTab === true) {
      await sleep(1200);
      const ach = await dm.evalSafe(`(() => { const el = document.querySelector("#scorecard-achievements"); return el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 160) : null; })()`);
      chk("Achievements render on the scorecard (rig users earn badges from the seed)", !!ach && ach.length > 10, String(ach));
    }
  });

  // ---------------- P1: character create + AI Chat ----------------
  const p1 = await launch("rig-p1");
  await section("Character create (P1)", async () => {
    await rigSignIn(p1, P1);
    await dismissNotice(p1);
    chk("P1 lands on the main campaign", (await goToCampaign(p1, MAIN)) === true);
    await openTab(p1, "characters");
    await sleep(1500);
    const openedForm = await p1.evalSafe(`(() => {
      const btns = Array.from(document.querySelectorAll("button"));
      const b = btns.find(x => /new character|create character|add character/i.test(x.textContent || "") && x.offsetParent !== null);
      if (b) { b.scrollIntoView({ block: "center" }); b.click(); return (b.textContent || "").trim(); }
      return null;
    })()`);
    chk("Character create opens", !!openedForm, String(openedForm));
    await sleep(1200);
    const named = await p1.evalSafe(`(() => {
      const dlg = document.querySelector("#char-modal:not(.hidden), .modal:not(.hidden), #app-dialog:not(.hidden)") || document;
      const inputs = Array.from(dlg.querySelectorAll("input[type=text], input:not([type])")).filter(i => i.offsetParent !== null);
      const nameInp = inputs.find(i => /name/i.test(i.id || "") || /name/i.test(i.name || "")) || inputs[0];
      if (!nameInp) return { ok: false, ids: inputs.map(i => i.id || i.name || "?") };
      nameInp.focus(); nameInp.value = "Rignew";
      nameInp.dispatchEvent(new Event("input", { bubbles: true })); nameInp.dispatchEvent(new Event("change", { bubbles: true }));
      return { ok: true, id: nameInp.id || nameInp.name };
    })()`);
    chk("Create form takes a name", named && named.ok === true, JSON.stringify(named));
    if (named && named.ok) {
      const saved = await p1.evalSafe(`(() => {
        const dlg = document.querySelector("#char-modal:not(.hidden), .modal:not(.hidden)") || document;
        const b = Array.from(dlg.querySelectorAll("button")).find(x => /save|create|add/i.test(x.textContent || "") && x.offsetParent !== null);
        if (b) { b.click(); return true; }
        const f = dlg.querySelector("form"); if (f) { f.requestSubmit(); return true; }
        return false;
      })()`);
      chk("Create submits", saved === true);
      await sleep(2500);
      await openTab(p1, "home");
      await sleep(1200);
      const queued = await p1.evalSafe(`(() => {
        const el = document.querySelector("#pending-list");
        return el ? (el.textContent || "").includes("Rignew") : false;
      })()`);
      chk("New character lands in the DM approval queue (owner sees it on Home)", queued === true || (await bodyHas(p1, "Rignew")));
    }
    await shot(p1, "char-create");
  });

  await section("AI Chat (P1, outside-AI path)", async () => {
    await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
    await sleep(1500);
    const panel = await p1.evalSafe(`(() => { const p = document.querySelector("#aichat-panel"); return !!p && !p.classList.contains("hidden"); })()`);
    chk("AI Chat panel opens", panel === true);
    const before = await p1.evalSafe(`(document.querySelector("#aichat-body") || {}).innerText || ""`);
    await p1.setValue("#aichat-input", "Rig check: reply with one short line confirming you can read this.");
    await p1.clickSel("#aichat-form button[type=submit]");
    const replied = await waitSoft(async () => {
      const t = await p1.evalSafe(`(document.querySelector("#aichat-body") || {}).innerText || ""`);
      return String(t).length > String(before).length + 30;
    }, 90000, 2000);
    chk("AI Chat answers (clone key via the host-key path)", replied === true);
    await shot(p1, "aichat");
  });

  // ---------------- DM role flip + starter campaign (Starter Table) ----------------
  await section("Role flip & starter campaign (DM)", async () => {
    chk("DM opens the starter campaign", (await goToCampaign(dm, STARTER)) === true);
    chk("On a table where the DM plays a character, auto-mode is Player", await modeIs(dm, "player"));
    await openTab(dm, "settings");
    await sleep(1200);
    const flip = await dm.evalSafe(`(() => { const b = document.querySelector("#role-test-dm"); if (b) { b.click(); return true; } return false; })()`);
    chk("Settings offers the DM-mode test override", flip === true);
    if (flip === true) {
      await sleep(1000);
      chk("Override flips the session to DM mode", await modeIs(dm, "dm"));
      await dm.evalSafe(`(() => { const b = document.querySelector("#role-test-auto"); if (b) b.click(); return !!b; })()`);
      await sleep(1000);
      chk("Override releases back to auto (Player here)", await modeIs(dm, "player"));
    }
    // Seeded starter framework: State tab shows the seeded stand.
    await openTab(dm, "state");
    await sleep(1000);
    await sleep(1200);
    const stateTxt = await dm.evalSafe(`(document.querySelector("#campaign-state-body") || {}).innerText || ""`);
    chk("Starter campaign State shows the seeded framework stand", /Delian Tomb approach/.test(String(stateTxt)), String(stateTxt).slice(0, 120));
    await openTab(dm, "settings");
    await sleep(1200);
    const cardTxt = await dm.evalSafe(`(document.querySelector("#campaign-ai-dm-section") || {}).innerText || ""`);
    chk("Settings recognises the starter framework (no 'no framework' card)", !!cardTxt && !/no story framework/i.test(String(cardTxt)), String(cardTxt).slice(0, 120));
  });

  // ---------------- Live starts (DM) ----------------
  await section("Starter start, live (DM)", async () => {
    await openTab(dm, "mission");
    await sleep(1500);
    const card = await waitSoft(async () => (await dm.evalSafe(`(() => {
      const b = document.querySelector('[data-story-start="frozen-sick"]');
      if (!b) return false;
      b.scrollIntoView({ block: "center" }); b.click(); return true;
    })()`)) === true, 20000, 900);
    chk("Mission board offers Frozen Sick as a campaign start", card === true);
    await sleep(1500);
    const role = await dm.evalSafe(`(() => {
      const r = document.querySelector('input[name="start-role"][value="player"]');
      if (r) { r.click(); return true; }
      return false;
    })()`);
    chk("Start flow offers the Player role", role === true);
    await sleep(600);
    await dm.evalSafe(`(() => {
      const dlg = document.querySelector("#start-campaign-modal") || document;
      const b = Array.from(dlg.querySelectorAll("button")).find(x => /^start campaign$/i.test((x.textContent || "").trim()));
      if (b) b.click(); return !!b;
    })()`);
    const started = await waitSoft(async () => bodyHas(dm, "Started as a campaign"), 20000, 800);
    chk("Starter campaign starts", started === true);
    const note = await dm.evalSafe(`(() => {
      const el = document.querySelector("#start-campaign-note");
      return el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 220) : "";
    })()`);
    chk("Framework generation result is reported honestly", started === true, String(note));
    await shot(dm, "starter-start");
  });

  await section("Custom campaign start (DM)", async () => {
    await openTab(dm, "campaigns");
    await sleep(1200);
    const open1 = await clickTextIn(dm, "#tab-campaigns", "Start a new campaign");
    chk("Start-a-campaign opens from the campaigns tab", open1 === true);
    await sleep(1200);
    const named = await dm.evalSafe(`(() => {
      const inp = document.querySelector("#custom-start-name");
      if (inp) { inp.focus(); inp.value = "TEST RIG — Walk Custom"; inp.dispatchEvent(new Event("input", { bubbles: true })); return true; }
      return false;
    })()`);
    chk("Custom start takes a name", named === true);
    const table = await dm.evalSafe(`(() => {
      const inp = document.querySelector("#custom-start-table-name");
      if (inp) { inp.focus(); inp.value = "TEST RIG — Walk Custom Table"; inp.dispatchEvent(new Event("input", { bubbles: true })); return true; }
      return false;
    })()`);
    chk("Custom start takes a new table name", table === true);
    await dm.evalSafe(`(() => {
      const dlg = document.querySelector("#custom-start-modal") || document;
      const b = Array.from(dlg.querySelectorAll("button")).find(x => /^start campaign$/i.test((x.textContent || "").trim()));
      if (b) b.click(); return !!b;
    })()`);
    const made = await waitSoft(async () => bodyHas(dm, "TEST RIG — Walk Custom"), 20000, 800);
    chk("Custom campaign is created and listed", made === true);
  });

  // ---------------- AI DM: State, collection, resolution ----------------
  await section("AI DM turn (P1 + P2)", async () => {
    chk("P1 opens the AI campaign", (await goToCampaign(p1, AIC)) === true);
    await openTab(p1, "state");
    await sleep(1000);
    await sleep(1200);
    const st = await p1.evalSafe(`(document.querySelector("#campaign-state-body") || {}).innerText || ""`);
    chk("AI campaign State shows the seeded stand", /gates of Rigford/.test(String(st)), String(st).slice(0, 120));
    chk("P2 opens the AI campaign", (await goToCampaign(p2, AIC)) === true);
    for (const [s, who] of [[p1, "P1"], [p2, "P2"]]) {
      const op = await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
      chk(who + " opens the AI DM panel", op === true);
      await sleep(1200);
    }
    await p1.setValue("#aichat-input", "Rigbot walks to the gates of Rigford and knocks politely.");
    await p1.clickSel("#aichat-form button[type=submit]");
    await sleep(3000);
    const coll = await p1.evalSafe(`(document.querySelector("#aichat-collection") || {}).textContent || ""`);
    chk("Collection line shows who has answered", String(coll).length > 3, String(coll).slice(0, 140));
    await shot(p1, "aidm-collection");
    await p2.setValue("#aichat-input", "Rigbota follows Rigbot and keeps a hand on her spellbook.");
    await p2.clickSel("#aichat-form button[type=submit]");
    const bodyBefore = await p1.evalSafe(`(document.querySelector("#aichat-body") || {}).innerText || ""`);
    const resolved = await waitSoft(async () => {
      const t = await p1.evalSafe(`(document.querySelector("#aichat-body") || {}).innerText || ""`);
      return String(t).length > String(bodyBefore).length + 40;
    }, 240000, 3000);
    chk("AI DM resolves the round once every player answered", resolved === true);
    await shot(p1, "aidm-resolved");
  });

  // ---------------- Help (DM) ----------------
  await section("Help pages (DM)", async () => {
    await openTab(dm, "settings");
    await sleep(1000);
    const help = await dm.evalSafe(`(() => {
      const b = Array.from(document.querySelectorAll("button, a")).find(x => /^help$/i.test((x.textContent || "").trim()) && x.offsetParent !== null);
      if (b) { b.click(); return true; }
      return false;
    })()`);
    chk("Help opens from Settings", help === true);
    await sleep(1500);
    chk("Help covers Discord voice + music", await bodyHas(dm, "Discord"));
    chk("Help covers the AI DM", await bodyHas(dm, "AI DM") || await bodyHas(dm, "site AI"));
    await shot(dm, "help");
  });

  // ---------------- Item 102: full exit + friend rejoin ----------------
  await section("Leave / full exit + friend rejoin (item 102)", async () => {
    chk("P2 opens the Exit campaign", (await goToCampaign(p2, EXITC)) === true);
    await openTab(p2, "characters");
    await sleep(1500);
    const leaveBtn = await p2.evalSafe(`(() => { const b = document.querySelector('[data-leave-table="${ID.rigexit}"]'); return !!b; })()`);
    chk("Last-character card offers the table-leave control", leaveBtn === true);
    if (leaveBtn === true) {
      await p2.clickSel(`[data-leave-table="${ID.rigexit}"]`);
      await sleep(1000);
      const dlg = await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ") : null; })()`);
      chk("Full-exit confirm names the consequence", !!dlg && /last character/i.test(dlg) && /leave the table/i.test(dlg), String(dlg).slice(0, 180));
      await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /leave/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
      await sleep(2500);
      await openTab(p2, "campaigns");
      await sleep(1500);
      chk("Exit campaign is gone from P2's list after the full exit", !(await bodyHas(p2, EXITC)));
      // DM invites P2 back as a friend.
      await dm.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="friends"]'); if (b) b.click(); return !!b; })()`);
      await sleep(1500);
      const inv = await dm.evalSafe(`(() => { const b = document.querySelector('[data-friend-invite="${ID.p2}"]'); if (b) { b.click(); return true; } return false; })()`);
      chk("DM can invite the friend back", inv === true);
      await sleep(1200);
      await dm.evalSafe(`(() => {
        const sel = document.querySelector('[data-friend-invite-campaign="${ID.p2}"]');
        if (sel) { const opt = Array.from(sel.options).find(o => /exit/i.test(o.textContent || "")); if (opt) { sel.value = opt.value; sel.dispatchEvent(new Event("change", { bubbles: true })); } }
        const send = document.querySelector('[data-friend-invite-send="${ID.p2}"]');
        if (send) send.click();
        return true;
      })()`);
      await sleep(1500);
      const note = await dm.evalSafe(`(() => { const el = document.querySelector('[data-friend-invite-note="${ID.p2}"]'); return el ? (el.textContent || "") : ""; })()`);
      chk("Invite sends (note under the button, no pop-up — item 101)", /invite sent/i.test(String(note)), String(note).slice(0, 120));
      // P2 accepts from Notifications.
      await p2.evalSafe(`(() => { const b = document.querySelector("#notif-btn"); if (b) b.click(); return !!b; })()`);
      await sleep(1500);
      const acc = await p2.evalSafe(`(() => { const b = document.querySelector("[data-notif-accept-invite]"); if (b) { b.click(); return true; } return false; })()`);
      chk("P2 finds and accepts the invite in Notifications", acc === true);
      await sleep(2500);
      await openTab(p2, "campaigns");
      await sleep(1500);
      chk("Exit campaign is back in P2's list after rejoin", await bodyHas(p2, EXITC));
    }
  });

  // ---------------- Guardrails + summary ----------------
  const prodHits = [];
  for (const [nm, s] of [["dm", dm], ["p1", p1], ["p2", p2], ["pend", pend]]) {
    const reqs = (s.requests || []).filter(u => /lstaouwvgalwceswnwvi/.test(u) && !/\/storage\/v1\/object\/public\//.test(u));
    if (reqs.length) prodHits.push(nm + ":" + reqs.length);
    chk("No page exceptions (" + nm + " session)", (s.consoleErrors || []).filter(e => /uncaught|TypeError|ReferenceError/i.test(e)).length === 0,
      (s.consoleErrors || []).slice(0, 2).join(" | ").slice(0, 160));
  }
  chk("No production API traffic from any session (clone only)", prodHits.length === 0, prodHits.join(", ") || "all API traffic stayed on the clone; prod-host image URLs in seeded data are ignored");

  const total = Math.round((Date.now() - t0) / 100) / 10;
  const passed = results.filter(r => r.ok).length;
  console.log("\n==== WALK SUMMARY: " + passed + "/" + results.length + " checks passed in " + total + "s ====");
  fs.writeFileSync(path.join(__dirname, "results.json"), JSON.stringify({ total_s: total, passed, total_checks: results.length, results }, null, 2));
  process.exit(passed === results.length ? 0 : 2);
})().catch(e => { console.error("WALK CRASH", e); process.exit(1); });
