#!/usr/bin/env python3
"""Apply the healing-phase app changes to the staged app.js/index.html.
Every edit is anchored on exact text from the current tree files and
asserts its anchor count, so a drifted tree fails loudly."""
import pathlib

D = pathlib.Path(__file__).parent
app = (D / "app.js").read_text()
lib = (D / "heal_lib.js").read_text()

def rep(s, old, new, n=1):
    assert s.count(old) == n, f"anchor count {s.count(old)} != {n}: {old[:80]!r}"
    return s.replace(old, new)

# --- 1. callApplyChange gains an optional attribution argument ---
app = rep(app,
"""  async function callApplyChange(characterId, patch, expectedRevision, kind, detail, amount, source) {
    var res;
    try {
      res = await db.rpc("apply_character_change", {
        p_character_id: characterId,
        p_patch: patch,
        p_expected_revision: expectedRevision,
        p_kind: kind,
        p_detail: detail,
        p_amount: (amount === undefined || amount === null) ? null : amount,
        p_source: source || "app"
      });""",
"""  async function callApplyChange(characterId, patch, expectedRevision, kind, detail, amount, source, attribution) {
    var res;
    try {
      var params = {
        p_character_id: characterId,
        p_patch: patch,
        p_expected_revision: expectedRevision,
        p_kind: kind,
        p_detail: detail,
        p_amount: (amount === undefined || amount === null) ? null : amount,
        p_source: source || "app"
      };
      // Healing attribution (healing phase): the server validates
      // the actor against the target's table and writes it into the
      // change row's meta; the heal trigger credits that character.
      if (attribution && attribution.actorId) {
        params.p_actor_character_id = attribution.actorId;
        params.p_method = attribution.method || "other";
      }
      res = await db.rpc("apply_character_change", params);""")

# --- 2. heal library, inserted before the cast functions ---
app = rep(app,
"""  // Cast a spell at a chosen slot level. The character is re-read
  // right before the call, so the total and the revision are fresh.
  async function castSpellAtLevel(player, spell, level) {""",
lib + """
  // Cast a spell at a chosen slot level. The character is re-read
  // right before the call, so the total and the revision are fresh.
  async function castSpellAtLevel(player, spell, level) {""")

# --- 3. castSpellAtLevel: target picker + attributed heal ---
app = rep(app,
"""    var totals = slotTotals({ class: row.class, level: row.level });
    var total = totals ? (totals[level] || 0) : 0;
    if (!total) { appAlert("No slots of that level."); return; }
    var res;
    try {
      res = await db.rpc("spend_spell_slot", { p_character_id: row.id, p_level: level, p_total: total, p_spell: spell });
    } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not cast. Check the connection and try again.");
      return;
    }
    loadCharacters();""",
"""    var totals = slotTotals({ class: row.class, level: row.level });
    var total = totals ? (totals[level] || 0) : 0;
    if (!total) { appAlert("No slots of that level."); return; }
    // Healing spells carry a target (healing phase, Amendment 2):
    // the pick happens BEFORE the slot spends, and the cast log
    // itself becomes the attribution — caster, target, amount.
    var healTarget = null;
    if (HEALING_SPELLS[spell]) {
      var roster = await tableRosterRows();
      healTarget = await pickFromList("Cast " + spell, "Who does it land on?",
        roster.map(function (c) {
          return { id: c.id, player: c.player, label: c.name || "Unnamed",
                   sub: (c.hp === null || c.hp === undefined ? "-" : c.hp) + " / " +
                        (c.max_hp === null || c.max_hp === undefined ? "-" : c.max_hp) + " HP" };
        }));
      if (!healTarget) return; // dismissed: nothing spent, nothing recorded
    }
    var res;
    try {
      res = await db.rpc("spend_spell_slot", { p_character_id: row.id, p_level: level, p_total: total, p_spell: spell });
    } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not cast. Check the connection and try again.");
      return;
    }
    if (healTarget) {
      var rolledHeal = rollSpellHeal(spell, level, row);
      var tRow = await readCharRow(healTarget.player);
      if (tRow && rolledHeal) {
        var hpCalc = hpPatchFor(tRow, rolledHeal.total);
        await callApplyChange(tRow.id, hpCalc.patch, tRow.revision, "hp",
          spell + " (" + rolledHeal.text + "): " + hpCalc.detail,
          rolledHeal.total, "manual",
          { actorId: row.id, method: "spell" });
      }
    }
    loadCharacters();""")

# --- 4. castCantrip: Spare the Dying routes to stabilize_character ---
app = rep(app,
"""  async function castCantrip(player, spell) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    var res;
    try {
      res = await db.rpc("log_cantrip_cast", { p_character_id: row.id, p_spell: spell });""",
"""  async function castCantrip(player, spell) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    // Spare the Dying (healing phase): the cantrip IS a stabilize —
    // pick who it lands on, stabilize them with the caster as the
    // recorded actor, then log the cast as usual.
    if (spell === SPARE_THE_DYING) {
      var roster = await tableRosterRows();
      var downed = roster.filter(function (c) { return c.id !== row.id && (c.hp || 0) === 0; });
      if (!downed.length) { appAlert("Nobody is down right now."); return; }
      var picked = await pickFromList("Cast " + spell, "Who does it land on?",
        downed.map(function (c) {
          return { id: c.id, player: c.player, label: c.name || "Unnamed", sub: "0 HP — dying" };
        }));
      if (!picked) return;
      var sres;
      try {
        sres = await db.rpc("stabilize_character", {
          p_target_character_id: picked.id,
          p_actor_character_id: row.id,
          p_method: "spare_the_dying"
        });
      } catch (e) { appAlert("Could not cast. Check the connection and try again."); return; }
      if (sres.error) {
        appAlert(sres.error.message || "Could not cast. Check the connection and try again.");
        return;
      }
    }
    var res;
    try {
      res = await db.rpc("log_cantrip_cast", { p_character_id: row.id, p_spell: spell });""")

# --- 5. useItem: healing potions actually heal (potion_self) ---
app = rep(app,
"""  async function useItem(player, line) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }""",
"""  async function useItem(player, line) {
    if (!configured) return setupNeeded();
    if (!isActingDm() && player !== myPlayerKey()) return;
    var row = await readCharRow(player);
    if (!row) { appAlert("Could not read the character. Check the connection and try again."); return; }
    // Healing potions heal (healing phase): rolled by the app and
    // applied with the drinker as the recorded actor. A character
    // at 0 HP cannot drink — someone has to give it to them, and
    // that someone is the actor (Give potion, below).
    var potionSpec = potionSpecForLine(line);
    if (potionSpec) return useHealingPotion(player, line, potionSpec, row);""")

# --- 6. useHealingPotion + givePotion + helpUp, after useItem ---
use_item_tail = """    if (!result.ok) {
      appAlert(result.error || "Could not use the item. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }
"""
assert app.count(use_item_tail) == 1
new_funcs = use_item_tail + """
  // Drink a healing potion: heal first (attributed to the
  // drinker), then consume the item. Full HP and 0 HP are guards,
  // not silent no-ops: nothing is consumed either way.
  async function useHealingPotion(player, line, spec, row) {
    if ((row.hp || 0) <= 0) {
      appAlert("They're down — someone else has to give it to them.");
      return;
    }
    if (row.max_hp !== null && row.max_hp !== undefined && (row.hp || 0) >= row.max_hp) {
      appAlert("Already at full health — the potion stays in the pack.");
      return;
    }
    var rolled = rollDiceExpr(spec);
    var calc = hpPatchFor(row, rolled.total);
    var result = await callApplyChange(row.id, calc.patch, row.revision, "hp",
      itemNameOf(line) + " (" + rolled.text + "): " + calc.detail,
      rolled.total, "item",
      { actorId: row.id, method: "potion_self" });
    if (!result.ok && result.stale) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var calc2 = hpPatchFor(row2, rolled.total);
      result = await callApplyChange(row2.id, calc2.patch, row2.revision, "hp",
        itemNameOf(line) + " (" + rolled.text + "): " + calc2.detail,
        rolled.total, "item",
        { actorId: row2.id, method: "potion_self" });
      row = row2;
    }
    if (!result.ok) {
      appAlert(result.error || "Could not use the potion. Check the connection and try again.");
      return;
    }
    var fresh = await readCharRow(player);
    if (fresh) {
      var newInv = removeOneInventoryLine(fresh.inventory || "", line);
      if (newInv !== null) {
        await callApplyChange(fresh.id, { inventory: newInv }, fresh.revision,
          "item", "Used " + itemNameOf(line), null, "item");
      }
    }
    loadCharacters();
    loadHomeParty();
  }

  // Give a potion to the character whose card this is. The giver
  // pick is whose pack it comes out of — a fact the flow cannot
  // proceed without — and it doubles as the attribution with no
  // extra step. A player tapping this is the giver by
  // construction: their character, their potion.
  async function givePotion(targetPlayer) {
    if (!configured) return setupNeeded();
    var roster = await tableRosterRows();
    var target = null;
    roster.forEach(function (c) { if (c.player === targetPlayer) target = c; });
    if (!target) return;
    var carriers = roster.filter(function (c) {
      return c.id !== target.id &&
        textLines(c.inventory).some(function (l) { return !!potionSpecForLine(l); });
    });
    if (!isActingDm()) {
      carriers = carriers.filter(function (c) { return c.player === myPlayerKey(); });
    }
    if (!carriers.length) { appAlert("Nobody here is carrying a healing potion."); return; }
    var giver = carriers[0];
    if (carriers.length > 1) {
      giver = await pickFromList("Give a potion to " + (target.name || "them"),
        "Whose pack does it come out of?",
        carriers.map(function (c) {
          return { id: c.id, player: c.player, label: c.name || "Unnamed",
                   sub: textLines(c.inventory).filter(function (l) { return !!potionSpecForLine(l); }).join(", ") };
        }));
      if (!giver) return;
      giver = carriers.filter(function (c) { return c.id === giver.id; })[0] || carriers[0];
    }
    var giverRow = await readCharRow(giver.player);
    if (!giverRow) return;
    var line = textLines(giverRow.inventory).filter(function (l) { return !!potionSpecForLine(l); })[0];
    var spec = potionSpecForLine(line);
    var rolled = rollDiceExpr(spec);
    var amount = rolled.total;
    if (isActingDm()) {
      var adjusted = await appPrompt(
        (giverRow.name || "They") + " gives " + (target.name || "them") + " a " +
        itemNameOf(line) + " — rolled " + rolled.text + " = " + rolled.total + ". Adjust?",
        String(rolled.total));
      if (adjusted === null) return;
      var parsed = parseInt(adjusted, 10);
      if (!isNaN(parsed) && parsed >= 0) amount = parsed;
    }
    // Consume from the giver first, then heal the target with the
    // giver recorded as the actor.
    var newInv = removeOneInventoryLine(giverRow.inventory || "", line);
    if (newInv === null) { appAlert("That potion is no longer in the pack."); return; }
    var consumed = await callApplyChange(giverRow.id, { inventory: newInv },
      giverRow.revision, "item", "Gave " + itemNameOf(line) + " to " + (target.name || "them"),
      null, "item");
    if (!consumed.ok) {
      appAlert(consumed.error || "Could not give the potion. Check the connection and try again.");
      return;
    }
    var tRow = await readCharRow(targetPlayer);
    if (!tRow) return;
    var calc = hpPatchFor(tRow, amount);
    var healed = await callApplyChange(tRow.id, calc.patch, tRow.revision, "hp",
      itemNameOf(line) + " from " + (giverRow.name || "a friend") + " (" + rolled.text + "): " + calc.detail,
      amount, "item",
      { actorId: giverRow.id, method: "potion_given" });
    if (!healed.ok && healed.stale) {
      var tRow2 = await readCharRow(targetPlayer);
      if (tRow2) {
        var calc2 = hpPatchFor(tRow2, amount);
        healed = await callApplyChange(tRow2.id, calc2.patch, tRow2.revision, "hp",
          itemNameOf(line) + " from " + (giverRow.name || "a friend") + " (" + rolled.text + "): " + calc2.detail,
          amount, "item",
          { actorId: giverRow.id, method: "potion_given" });
      }
    }
    if (!healed.ok) {
      appAlert(healed.error || "The potion was given, but the HP could not be applied. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }

  // Help up: stabilize a downed character. For a player the tap IS
  // the action — the actor is their own character, no picker. The
  // DM picks which character they are running the action through
  // (companions included), the same way they tap a companion's
  // Cast button.
  async function helpUp(targetPlayer) {
    if (!configured) return setupNeeded();
    var roster = await tableRosterRows();
    var target = null;
    roster.forEach(function (c) { if (c.player === targetPlayer) target = c; });
    if (!target) return;
    var actor = null;
    if (isActingDm()) {
      var others = roster.filter(function (c) { return c.id !== target.id; });
      actor = await pickFromList("Help " + (target.name || "them") + " up", "Who helps?",
        others.map(function (c) {
          return { id: c.id, player: c.player, label: c.name || "Unnamed", sub: "" };
        }));
      if (!actor) return;
    } else {
      roster.forEach(function (c) { if (c.player === myPlayerKey()) actor = c; });
      if (!actor) { appAlert("You have no character at this table."); return; }
    }
    var res;
    try {
      res = await db.rpc("stabilize_character", {
        p_target_character_id: target.id,
        p_actor_character_id: actor.id,
        p_method: "help_up"
      });
    } catch (e) { appAlert("Could not help them up. Check the connection and try again."); return; }
    if (res.error) {
      appAlert(res.error.message || "Could not help them up. Check the connection and try again.");
      return;
    }
    loadCharacters();
    loadHomeParty();
  }
"""
app = app.replace(use_item_tail, new_funcs, 1)

# --- 7. changeCharHp: residue-path attribution ---
app = rep(app,
"""    var row = await readCharRow(player);
    if (!row) return;
    var calc = hpPatchFor(row, delta);
    var result = await callApplyChange(row.id, calc.patch, row.revision, "hp", calc.detail, delta, "manual");
    if (!result.ok && result.stale) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var calc2 = hpPatchFor(row2, delta);
      result = await callApplyChange(row2.id, calc2.patch, row2.revision, "hp", calc2.detail, delta, "manual");
    }""",
"""    var row = await readCharRow(player);
    if (!row) return;
    // Residue path (healing phase): a bare manual heal carries the
    // session default when one is set. With no default, a tap that
    // takes someone from 0 HP up opens the picker ONCE — its pick
    // becomes the default. Every other heal in the app attributes
    // itself (cast target, potion flow, tracker turn, Help up).
    var attribution = null;
    if (delta > 0) {
      var hd = healDefaultFor();
      if (hd) {
        attribution = { actorId: hd.actorId, method: hd.method };
      } else if ((row.hp || 0) === 0) {
        var roster = await tableRosterRows();
        var pickedActor = await pickHealActor("Bring " + (row.name || "them") + " back", roster);
        if (!pickedActor) return; // dismissed: nothing applied
        if (pickedActor.id) {
          var pickedMethod = await pickHealMethod();
          healDefault = { actorId: pickedActor.id, method: pickedMethod };
          attribution = { actorId: pickedActor.id, method: pickedMethod };
        }
      }
    }
    var calc = hpPatchFor(row, delta);
    var result = await callApplyChange(row.id, calc.patch, row.revision, "hp", calc.detail, delta, "manual", attribution);
    if (!result.ok && result.stale) {
      var row2 = await readCharRow(player);
      if (!row2) return;
      var calc2 = hpPatchFor(row2, delta);
      result = await callApplyChange(row2.id, calc2.patch, row2.revision, "hp", calc2.detail, delta, "manual", attribution);
    }""")

# --- 8. battleTrack gains the heal log ---
app = rep(app,
"""      lastHp: {},        // character_id -> last HP seen in the tracker""",
"""      lastHp: {},        // character_id -> last HP seen in the tracker
      healLog: [],       // per-heal attribution entries (healing phase)""")

# --- 9. recordCombatOutcome also flushes the heal log ---
app = rep(app,
"""    } catch (e) {
      console.warn("record_combat_outcome:", e);
    }
  }""",
"""    } catch (e) {
      console.warn("record_combat_outcome:", e);
    }
    await recordHealAttribution();
  }

  // Flush the battle's per-heal attribution entries (healing
  // phase): one record_heal_attribution call per tracker heal, in
  // order, keyed by the battle key + sequence so a retried Clear
  // Battle records nothing twice. Never blocks the clear.
  async function recordHealAttribution() {
    if (!battleTrack || !battleTrack.healLog || !battleTrack.healLog.length) return;
    var key = battleTrack.key || ("round-" + (battleState ? battleState.round : 1));
    for (var i = 0; i < battleTrack.healLog.length; i++) {
      var h = battleTrack.healLog[i];
      try {
        var res = await db.rpc("record_heal_attribution", {
          p_target_character_id: h.targetId,
          p_actor_character_id: h.actorId,
          p_method: h.method || "spell",
          p_hp_before: h.before,
          p_hp_after: h.after,
          p_battle_key: key,
          p_seq: i
        });
        if (res && res.error) console.warn("record_heal_attribution:", res.error.message || res.error);
      } catch (e) {
        console.warn("record_heal_attribution:", e);
      }
    }
  }""")

# --- 10. changeCombatantHp records heal entries (turn attribution) ---
app = rep(app,
"""  async function changeCombatantHp(id, delta) {
    if (!isActingDm()) return; // combat state is DM-only
    var res = await combatRetry(async function () {
      var c = combatants.find(function (x) { return x.id === id; });
      if (!c) return { error: null };
      var hp = c.hp + delta;
      if (hp < 0) hp = 0;
      if (hp > c.max_hp) hp = c.max_hp;
      return db.from("combatants").update({ hp: hp }).eq("campaign_id", campaignId()).eq("id", id);
    });
    if (res && res.error) appAlert(gateErrorMessage(res.error) || "Could not update HP. Check the connection and try again.");
    loadCombatants();
  }""",
"""  async function changeCombatantHp(id, delta) {
    if (!isActingDm()) return; // combat state is DM-only
    var healEntry = null;
    var res = await combatRetry(async function () {
      var c = combatants.find(function (x) { return x.id === id; });
      if (!c) return { error: null };
      var hp = c.hp + delta;
      if (hp < 0) hp = 0;
      if (hp > c.max_hp) hp = c.max_hp;
      if (delta > 0 && c.character_id && hp > c.hp) {
        healEntry = { targetId: c.character_id, before: c.hp, after: hp };
      }
      return db.from("combatants").update({ hp: hp }).eq("campaign_id", campaignId()).eq("id", id);
    });
    if (res && res.error) appAlert(gateErrorMessage(res.error) || "Could not update HP. Check the connection and try again.");
    // Automatic attribution (healing phase): a tracker heal names
    // the acting combatant — the character whose turn it is — or
    // the session default when the turn belongs to an enemy or
    // nobody. No actor at all: the heal lands unattributed.
    if (healEntry && battleTrack) {
      var turnChar = combatants[currentTurn];
      var hd = healDefaultFor();
      var actorId = (turnChar && turnChar.character_id) || (hd ? hd.actorId : null);
      if (actorId) {
        battleTrack.healLog.push({
          targetId: healEntry.targetId, actorId: actorId,
          method: (hd && hd.method) || "spell",
          before: healEntry.before, after: healEntry.after
        });
      }
    }
    loadCombatants();
  }""")

# --- 11. charCard: Help up / Give potion / heal-default caption ---
app = rep(app,
"""    var canEdit = isActingDm() || p.player === myPlayerKey();""",
"""    var canEdit = isActingDm() || p.player === myPlayerKey();
    // Healing actions (healing phase): Help up on a downed
    // character's card; Give potion when someone else at the table
    // carries one (for a player, only their own pack counts — the
    // giver is the actor by construction). The heal-default
    // caption rides the DM's view of the combat panel.
    var healActionsHtml = '';
    var potionCarriers = Object.keys(charByPlayer).map(function (k) { return charByPlayer[k]; })
      .filter(function (o) {
        return o && o.id !== c.id && o.inventory &&
          textLines(o.inventory).some(function (l) { return !!potionSpecForLine(l); });
      });
    if (!isActingDm()) {
      potionCarriers = potionCarriers.filter(function (o) { return o.player === myPlayerKey(); });
    }
    var healBtns = '';
    if (displayHp === 0 && (isActingDm() || myPlayerKey())) {
      healBtns += '<button type="button" class="small" data-mode="interact" data-help-up="' + p.player + '">Help up</button> ';
    }
    if (potionCarriers.length) {
      healBtns += '<button type="button" class="small" data-mode="interact" data-give-potion="' + p.player + '">Give potion</button>';
    }
    if (healBtns) healActionsHtml += '<div class="heal-actions">' + healBtns + '</div>';
    var hdNow = isActingDm() ? healDefaultFor() : null;
    if (hdNow) {
      var hdChar = null;
      Object.keys(charByPlayer).forEach(function (k) {
        if (charByPlayer[k].id === hdNow.actorId) hdChar = charByPlayer[k];
      });
      healActionsHtml += '<div class="heal-default-caption" data-heal-default="' + p.player + '">Heals by ' +
        escapeHtml(hdChar ? (hdChar.name || "someone") : "someone") + ' · ' +
        escapeHtml(HEAL_METHOD_LABELS[hdNow.method] || hdNow.method) + ' — tap to change</div>';
    }""")

app = rep(app,
"""      '<div class="death-saves"><span>Death Saves</span><span class="ds-group"><span class="ds-label">Success</span>' + deathSaveDots(c, "success", p.player) + '</span><span class="ds-group"><span class="ds-label">Failure</span>' + deathSaveDots(c, "failure", p.player) + '</span></div>' +
      '<p><strong>Saving Throws</strong></p>""",
"""      '<div class="death-saves"><span>Death Saves</span><span class="ds-group"><span class="ds-label">Success</span>' + deathSaveDots(c, "success", p.player) + '</span><span class="ds-group"><span class="ds-label">Failure</span>' + deathSaveDots(c, "failure", p.player) + '</span></div>' +
      healActionsHtml +
      '<p><strong>Saving Throws</strong></p>""")

# --- 12. change log names the actor ---
app = rep(app,
"""        return '<div class="change-log-row"><span>' + escapeHtml(ch.detail || ch.kind) + '</span>' +""",
"""        var byLine = '';
        if (ch.meta && ch.meta.actor_character_id) {
          var actorRow = null;
          Object.keys(charByPlayer).forEach(function (k) {
            if (charByPlayer[k].id === ch.meta.actor_character_id) actorRow = charByPlayer[k];
          });
          if (actorRow) byLine = ' — by ' + (actorRow.name || 'someone') +
            (ch.meta.method ? ' (' + (HEAL_METHOD_LABELS[ch.meta.method] || ch.meta.method) + ')' : '');
        }
        return '<div class="change-log-row"><span>' + escapeHtml((ch.detail || ch.kind) + byLine) + '</span>' +""")

# --- 13. bindings for the new card controls ---
app = rep(app,
"""    root.querySelectorAll("[data-use-item]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        useItem(btn.dataset.player, btn.dataset.useItem);
      });
    });""",
"""    root.querySelectorAll("[data-use-item]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        useItem(btn.dataset.player, btn.dataset.useItem);
      });
    });
    root.querySelectorAll("[data-help-up]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        helpUp(btn.dataset.helpUp);
      });
    });
    root.querySelectorAll("[data-give-potion]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        givePotion(btn.dataset.givePotion);
      });
    });
    root.querySelectorAll("[data-heal-default]").forEach(function (el) {
      el.addEventListener("click", async function () {
        var roster = await tableRosterRows();
        var picked = await pickHealActor("Manual heals are credited to", roster);
        if (!picked) return;
        if (!picked.id) { healDefault = null; loadCharacters(); return; }
        var method = await pickHealMethod();
        healDefault = { actorId: picked.id, method: method };
        loadCharacters();
      });
    });""")

(D / "app.js").write_text(app)

# --- index.html: the heal picker modal ---
idx = (D / "index.html").read_text()
anchor = """<!-- Board filter: the same four category groups as the profile"""
assert idx.count(anchor) == 1
modal = """<!-- Heal picker (healing phase): the one list sheet the healing
     flows share — cast targets, potion givers, helpers, and the
     residue path's last-resort actor pick. -->
<div id="heal-picker-modal" class="modal story-modal hidden" role="dialog" aria-modal="true" aria-labelledby="heal-picker-title">
  <div class="modal-box">
    <h2 id="heal-picker-title">Choose</h2>
    <p id="heal-picker-text"></p>
    <div id="heal-picker-list" class="heal-picker-list"></div>
    <div class="row">
      <button type="button" id="heal-picker-cancel">Cancel</button>
    </div>
  </div>
</div>

"""
idx = idx.replace(anchor, modal + anchor, 1)
(D / "index.html").write_text(idx)
print("app patch applied cleanly")
