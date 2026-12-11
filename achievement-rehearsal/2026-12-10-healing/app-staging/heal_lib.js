
  // ---------- Healing attribution (healing phase, LOCKED design) ----------
  // Automatic attribution: the action names the actor. A healing
  // spell cast carries its target, a potion flow knows its giver
  // and drinker, a tracker heal takes the acting combatant, and
  // Help up is tapped by the helper. The ONLY path that ever asks
  // is a bare manual HP+ with no logged cause (the residue path):
  // it rides the session default below, and the picker sheet
  // appears there only when there is no default and the tap takes
  // someone from 0 HP up.

  // Healing spells recognised by the cast flow. Dice are per the
  // SRD; baseLevel is the spell's own level (upcasting adds
  // perLevel dice per slot level above base). Goodberry is
  // deliberately absent in v1: it makes berries, and the healing
  // happens when someone eats one — a different flow.
  var HEALING_SPELLS = {
    "Cure Wounds": { base: 1, count: 1, die: 8, perLevel: 1, mod: true },
    "Healing Word": { base: 1, count: 1, die: 4, perLevel: 1, mod: true },
    "Mass Cure Wounds": { base: 5, count: 5, die: 8, perLevel: 1, mod: true },
    "Heal": { base: 6, flat: 70, perLevelFlat: 10 },
    "Prayer of Healing": { base: 2, count: 2, die: 8, perLevel: 1, mod: true },
    "Aura of Vitality": { base: 3, count: 2, die: 6, perLevel: 0, mod: false }
  };
  var SPARE_THE_DYING = "Spare the Dying";

  // Healing potions by inventory name (7A: rolled by the app).
  var POTION_HEALS = {
    "Potion of Healing": { count: 2, die: 4, bonus: 2 },
    "Potion of Greater Healing": { count: 4, die: 4, bonus: 4 },
    "Potion of Superior Healing": { count: 8, die: 4, bonus: 8 },
    "Potion of Supreme Healing": { count: 10, die: 4, bonus: 20 }
  };
  function potionSpecForLine(line) {
    return POTION_HEALS[itemNameOf(line)] || null;
  }
  function rollDiceExpr(spec) {
    var total = spec.bonus || 0;
    var rolls = [];
    for (var i = 0; i < spec.count; i++) {
      var r = 1 + Math.floor(Math.random() * spec.die);
      rolls.push(r);
      total += r;
    }
    return { total: total, text: spec.count + "d" + spec.die +
      (spec.bonus ? "+" + spec.bonus : "") + " [" + rolls.join(", ") + "]" };
  }
  function rollSpellHeal(spell, slotLevel, casterRow) {
    var spec = HEALING_SPELLS[spell];
    if (!spec) return null;
    if (spec.flat) {
      var flat = spec.flat + (spec.perLevelFlat || 0) * Math.max(0, slotLevel - spec.base);
      return { total: flat, text: String(flat) };
    }
    var count = spec.count + (spec.perLevel || 0) * Math.max(0, slotLevel - spec.base);
    var rolled = rollDiceExpr({ count: count, die: spec.die, bonus: 0 });
    var mod = 0;
    if (spec.mod) {
      var ab = CASTER_ABILITY[classKey(casterRow.class)];
      if (ab) mod = abilityMod(casterRow[ab]);
    }
    return { total: rolled.total + mod, text: rolled.text + (mod ? " " + (mod >= 0 ? "+" : "") + mod + " modifier" : "") };
  }

  // Fresh roster rows for this table (id, player, name, hp, ...).
  async function tableRosterRows() {
    var res = await db.from("characters")
      .select("id, player, name, hp, max_hp, user_id, inventory, dismissed, join_mode")
      .eq("party_id", tableId());
    if (res.error || !res.data) return [];
    return res.data.filter(function (c) {
      return !c.dismissed && c.join_mode !== "pending";
    });
  }

  // The heal picker: one button per row, resolves the chosen row
  // or null (Cancel / Escape / backdrop). Rows: {id, label, sub}.
  var healPickerResolve = null;
  function pickFromList(title, text, rows) {
    return new Promise(function (resolve) {
      var modal = $("heal-picker-modal");
      var list = $("heal-picker-list");
      if (!modal || !list) { resolve(null); return; }
      healPickerResolve = resolve;
      $("heal-picker-title").textContent = title || "Choose";
      $("heal-picker-text").textContent = text || "";
      list.innerHTML = rows.map(function (r, i) {
        return '<button type="button" class="heal-picker-row" data-heal-pick="' + i + '">' +
          '<span>' + escapeHtml(r.label) + '</span>' +
          (r.sub ? '<span class="meta">' + escapeHtml(r.sub) + '</span>' : '') +
          '</button>';
      }).join("");
      list.querySelectorAll("[data-heal-pick]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          finishHealPicker(rows[parseInt(btn.dataset.healPick, 10)] || null);
        });
      });
      var cancelBtn = $("heal-picker-cancel");
      if (cancelBtn) cancelBtn.onclick = function () { finishHealPicker(null); };
      modal.onclick = function (e) { if (e.target === modal) finishHealPicker(null); };
      modal.classList.remove("hidden");
    });
  }
  function finishHealPicker(value) {
    var modal = $("heal-picker-modal");
    if (modal) modal.classList.add("hidden");
    var resolve = healPickerResolve;
    healPickerResolve = null;
    if (resolve) resolve(value);
  }

  // The residue path's carried default: last actor + method named
  // for a manual heal at this table. In memory only — it dies on
  // reload, and healDefaultFor() drops it when the table changes,
  // so a stale default can never fabricate credit across sessions.
  var healDefault = null;
  var healDefaultTable = null;
  function healDefaultFor() {
    if (healDefaultTable !== tableId()) {
      healDefault = null;
      healDefaultTable = tableId();
    }
    return healDefault;
  }
  var HEAL_METHOD_LABELS = {
    spell: "spell", potion_given: "potion", potion_self: "own potion",
    help_up: "helped up", spare_the_dying: "Spare the Dying", other: "other"
  };
  async function pickHealActor(title, roster) {
    var rows = roster.map(function (c) {
      return { id: c.id, label: c.name || "Unnamed",
               sub: (c.hp === null || c.hp === undefined ? "-" : c.hp) + " HP" };
    });
    rows.push({ id: "", label: "Someone else", sub: "not recorded" });
    return pickFromList(title, "Who did it?", rows);
  }
  async function pickHealMethod() {
    var rows = ["spell", "potion_given", "help_up", "other"].map(function (m) {
      return { id: m, label: HEAL_METHOD_LABELS[m] || m, sub: "" };
    });
    var picked = await pickFromList("How?", "", rows);
    return picked ? picked.id : "other";
  }
