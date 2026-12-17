// Local helpers for the buffer-player rehearsal (sign-in / tab /
// campaign switching), following the Stage 4 apputil shapes.
const { sleep } = require("./drive");

async function signIn(s, email, password) {
  await s.goto("/index.html");
  await sleep(2500);
  // The landing's sign-in form is not always up within a fixed
  // sleep (cold clone, slow first paint): poll for the email field,
  // re-clicking the sign-in link, for up to ~20s.
  let ready = false;
  for (let i = 0; i < 14 && !ready; i++) {
    ready = (await s.evalSafe(`!!document.querySelector("#auth-email")`)) === true;
    if (!ready) {
      await s.evalSafe(`(() => { const b = document.querySelector("#home-signin-link") || document.querySelector("#auth-signin-btn"); if (b) b.click(); return !!b; })()`);
      await sleep(1400);
    }
  }
  if (!ready) throw new Error("sign-in form never appeared");
  await s.setValue("#auth-email", email);
  await s.setValue("#auth-password", password);
  await s.clickSel("#auth-signin-btn");
  await sleep(4000);
}

async function openTab(s, tab) {
  const already = await s.evalSafe(`(() => {
    const p = document.querySelector("#tab-" + "${tab}");
    return !!p && !p.classList.contains("hidden");
  })()`);
  if (already === true) { await sleep(400); return; }
  await s.eval(`(() => { const b = document.querySelector('.tab-btn[data-tab="${tab}"]'); if (!b) throw new Error("no tab ${tab}"); b.click(); return true; })()`);
  await sleep(1500);
}

async function switchToCampaign(s, name) {
  await openTab(s, "campaigns");
  let clicked = false;
  for (let i = 0; i < 24 && !clicked; i++) {
    clicked = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      const card = cards.find(c => (c.textContent || "").includes(${JSON.stringify(name)}) && (c.textContent || "").includes("Switch to this campaign"));
      if (!card) return false;
      const btn = Array.from(card.querySelectorAll("button")).find(b => (b.textContent || "").includes("Switch to this campaign"));
      if (!btn) return false;
      btn.click();
      return true;
    })()`);
    if (clicked !== true) { clicked = false; await sleep(700); }
  }
  await sleep(3500);
  return clicked;
}

async function visibleText(s) { return s.evalSafe("document.body.innerText"); }

module.exports = { signIn, openTab, switchToCampaign, visibleText, sleep };
