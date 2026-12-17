// The Quest Table — level-up pure logic (Stage 2, staged build).
//
// One implementation of the level-up maths, shared by the app and
// the node harness (stage2/harness/run_tests.js). It mirrors the
// database functions in stage1/003a/003b (level_for_xp,
// grants_at_level, run_catchup's diffing) so the harness can prove
// the two agree; the database stays the authority at runtime — the
// card reads owed choices from character_owed_choices, never from
// this module. Data comes from class-data.js (window.QT_CLASS_DATA),
// generated from the verified Stage 0 JSONs.
//
// Loaded before app.js (see index.html). In node, module.exports
// carries the same object.
(function (root) {
  "use strict";

  function makeLevelUp(data) {
    var THRESHOLDS = data.xpThresholds; // index 0 = level 1 .. 19 = level 20
    var CR_XP = data.crXp;
    var BUDGETS = data.budgets2024;
    var CLASSES = data.classes;

    function classKeyOf(cls) {
      var s = String(cls || "").replace(/\(.*\)/, "").trim().toLowerCase();
      var words = s.split(/\s+/).filter(Boolean);
      return words.length ? words[words.length - 1] : "";
    }

    function subclassOf(cls) {
      var m = String(cls || "").match(/\(([^)]+)\)/);
      return m ? m[1].trim() : null;
    }

    function classData(cls) {
      return CLASSES[classKeyOf(cls)] || null;
    }

    function levelForXp(xp) {
      var x = Math.max(0, Math.floor(xp || 0));
      var lvl = 1;
      for (var i = 0; i < THRESHOLDS.length; i++) {
        if (x >= THRESHOLDS[i]) lvl = i + 1;
      }
      return lvl;
    }

    // { level, nextAt (XP for the next level, null at 20), remaining }
    function xpProgress(xp) {
      var lvl = levelForXp(xp);
      if (lvl >= 20) return { level: 20, nextAt: null, remaining: 0 };
      var nextAt = THRESHOLDS[lvl]; // THRESHOLDS[level] is the NEXT level's floor
      return { level: lvl, nextAt: nextAt, remaining: nextAt - Math.max(0, xp || 0) };
    }

    function xpForCr(cr) {
      if (cr === null || cr === undefined || cr === "") return null;
      var key = String(cr).trim().replace(/^cr\s*/i, "");
      var row = CR_XP[key];
      if (row && typeof row.xp === "number") return row.xp;
      if (typeof row === "number") return row;
      var n = Number(key);
      if (!isNaN(n)) {
        var row2 = CR_XP[String(n)];
        if (row2 && typeof row2.xp === "number") return row2.xp;
      }
      return null;
    }

    // enemies: [{ name, count, cr }] -> { xp, unpriced: [names] }
    function priceEnemies(enemies) {
      var xp = 0, unpriced = [];
      (enemies || []).forEach(function (e) {
        var v = xpForCr(e.cr);
        var count = Math.max(0, parseInt(e.count, 10) || 0);
        if (v === null) { if (count > 0) unpriced.push(e.name || "Unknown enemy"); return; }
        xp += v * count;
      });
      return { xp: xp, unpriced: unpriced };
    }

    function encounterXp(enemies) { return priceEnemies(enemies).xp; }

    function subclassEntry(cd, subclassName) {
      if (!cd || !subclassName) return null;
      var want = String(subclassName).toLowerCase();
      var found = null;
      (cd.subclasses || []).forEach(function (s) { if (s.name.toLowerCase() === want) found = s; });
      return found;
    }

    function subclassSpellcasting(cd, subclassName) {
      var e = subclassEntry(cd, subclassName);
      return !!(e && e.spellcasting);
    }

    function levelRow(cd, level) {
      if (!cd || !Array.isArray(cd.levels)) return null;
      return cd.levels[level - 1] || null;
    }

    // The spellcasting block that applies: the class's own, or the
    // subclass's for third-casters (Eldritch Knight / Arcane Trickster).
    function spellcastingFor(cd, subclassName) {
      if (cd && cd.spellcasting) return cd.spellcasting;
      var se = subclassEntry(cd, subclassName);
      return se && se.spellcasting ? se.spellcasting : null;
    }

    // SQL rule: pick-casters are bard/sorcerer/warlock/ranger, plus
    // any class whose subclass brings spellcasting.
    var PICK_CASTER_KEYS = ["bard", "sorcerer", "warlock", "ranger"];
    function isPickCaster(cd, subclassName) {
      if (!cd) return false;
      if (PICK_CASTER_KEYS.indexOf(classKeyOf(cd.class)) !== -1) return true;
      return subclassSpellcasting(cd, subclassName);
    }

    function listDelta(list, level) {
      if (!Array.isArray(list)) return 0;
      var cur = typeof list[level - 1] === "number" ? list[level - 1] : 0;
      var prev = typeof list[level - 2] === "number" ? list[level - 2] : 0;
      return cur - prev;
    }

    // Mirror of stage1 grants_at_level(). Returns
    // { grants: [{kind, grantKey, picks, feature, subclass}], automatic: [names] }.
    function grantsAtLevel(cd, level, subclassName) {
      var grants = [], automatic = [];
      if (!cd || level < 1 || level > 20) return { grants: grants, automatic: automatic };
      var lvl = levelRow(cd, level);
      if (!lvl) return { grants: grants, automatic: automatic };
      (lvl.features || []).forEach(function (f) {
        var ch = f.choice;
        if (!ch) { automatic.push(f.name); return; }
        var t = ch.type;
        if (t === "subclass") grants.push({ kind: "subclass", grantKey: "subclass@" + level, picks: 1, feature: f.name });
        else if (t === "expertise") grants.push({ kind: "expertise", grantKey: "expertise@" + level, picks: ch.picks || 1, feature: f.name });
        else if (t === "asi-or-feat") grants.push({ kind: "asi-or-feat", grantKey: "asi@" + level, picks: 1, feature: f.name });
        else if (t === "epic-boon-or-feat") grants.push({ kind: "epic-boon-or-feat", grantKey: "epic-boon@" + level, picks: 1, feature: f.name });
        else if (t === "spells-always-prepared") automatic.push(f.name);
        else if (t === "invocations") { /* resources delta below carries it */ }
        else grants.push({ kind: t, grantKey: t + "@" + level + ":" + f.name, picks: ch.picks || 1, feature: f.name });
      });
      if (level >= 2) {
        var sc = spellcastingFor(cd, subclassName);
        if (sc) {
          if (isPickCaster(cd, subclassName)) {
            var dPrep = listDelta(sc.preparedSpells, level);
            if (dPrep > 0) grants.push({ kind: "spell-pick", grantKey: "spell-pick@" + level, picks: dPrep, feature: "Spellcasting" });
          }
          var dCant = listDelta(sc.cantripsKnown, level);
          if (dCant > 0) grants.push({ kind: "cantrip-pick", grantKey: "cantrip-pick@" + level, picks: dCant, feature: "Spellcasting" });
        }
        var prev = levelRow(cd, level - 1);
        var dInv = ((lvl.resources && lvl.resources.invocationsKnown) || 0) -
                   ((prev && prev.resources && prev.resources.invocationsKnown) || 0);
        if (dInv > 0) grants.push({ kind: "invocations", grantKey: "invocations@" + level, picks: dInv, feature: "Eldritch Invocations" });
      }
      if (subclassName) {
        var se = subclassEntry(cd, subclassName);
        if (se && Array.isArray(se.features)) {
          se.features.filter(function (f) { return f.level === level; }).forEach(function (f) {
            var ch = f.choice;
            if (!ch || ch.type === "spells-always-prepared") { automatic.push(f.name); return; }
            grants.push({ kind: ch.type, grantKey: "sub:" + se.name + ":" + ch.type + "@" + level, picks: ch.picks || 1, feature: f.name, subclass: se.name });
          });
        }
      }
      return { grants: grants, automatic: automatic };
    }

    // Parse the house spell text into counts, mirroring the SQL
    // parse_spell_counts: group lines ("Cantrips: A, B",
    // "1st level: ...") and singular lines ("Cantrip: X", "1st: Y").
    function parseSpellCounts(spellsText) {
      var cantrips = 0, leveled = 0;
      String(spellsText || "").split("\n").forEach(function (raw) {
        var line = raw.trim();
        var m = line.match(/^(.+?):\s*(.+)$/);
        if (!m) return;
        var label = m[1].trim().toLowerCase();
        var items = m[2].split(",").map(function (s) { return s.trim(); }).filter(Boolean).length;
        if (label === "cantrips" || label === "cantrip") cantrips += (label === "cantrip" ? 1 : items);
        else if (/^\d+(st|nd|rd|th)?( level)?$/.test(label)) leveled += (/ level$/.test(label) ? items : 1);
      });
      return { cantrips: cantrips, leveled: leveled };
    }

    // Mirror of run_catchup's diffing, for the harness and for the
    // creator-side preview. char: { class, level, skills: [names],
    // features: text, expertise: [names], background, spells: text }.
    // Returns { subclass, seededExpertise, appendedFeatures, owed:
    // [{ kind, grantKey, picks, feature, reportOnly }] }.
    function catchupOwed(cd, char) {
      var out = { subclass: null, seededExpertise: [], appendedFeatures: [], owed: [] };
      if (!cd) return out;
      var level = char.level || 1;
      var featuresText = String(char.features || "");
      var lower = featuresText.toLowerCase();
      var subclassName = char.subclass || subclassOf(char.class) || null;

      // Seed Expertise from the features mirror line.
      var expMatch = featuresText.match(/Expertise \(([^)]*)\)/i);
      if (expMatch) {
        out.seededExpertise = expMatch[1].split(",").map(function (s) { return s.trim(); }).filter(Boolean);
      }
      var expertise = (char.expertise && char.expertise.length) ? char.expertise.slice() : out.seededExpertise.slice();

      // Automatic features + generic choice features, levels 1..level.
      var subEntry = subclassName ? subclassEntry(cd, subclassName) : null;
      for (var l = 1; l <= level; l++) {
        var g = grantsAtLevel(cd, l, subclassName);
        g.automatic.forEach(function (name) {
          if (lower.indexOf(name.toLowerCase()) === -1 && out.appendedFeatures.indexOf(name) === -1) {
            out.appendedFeatures.push(name);
          }
        });
        g.grants.forEach(function (gr) {
          if (gr.kind === "subclass" || gr.kind === "expertise" || gr.kind === "asi-or-feat" ||
              gr.kind === "spell-pick" || gr.kind === "cantrip-pick") return;
          // Invocations and epic-boon grants take the generic path,
          // exactly as run_catchup does: owed unless the feature line
          // is already on the sheet, under grants_at_level's own key.
          if (gr.subclass && gr.kind === "skill-proficiency") return; // diffed below against the sheet
          if (gr.feature && lower.indexOf(gr.feature.toLowerCase()) === -1) {
            out.owed.push({ kind: gr.kind, grantKey: gr.grantKey, picks: gr.picks, feature: gr.feature, reportOnly: false });
          }
        });
        if (subEntry && Array.isArray(subEntry.features)) {
          subEntry.features.filter(function (f) { return f.level === l; }).forEach(function (f) {
            if (!f.choice && lower.indexOf(f.name.toLowerCase()) === -1 && out.appendedFeatures.indexOf(f.name) === -1) {
              out.appendedFeatures.push(f.name);
            }
          });
        }
      }

      // Subclass owed?
      var subLevel = cd.subclassLevel || 3;
      if (level >= subLevel && !subclassName) {
        out.owed.push({ kind: "subclass", grantKey: "subclass@" + subLevel, picks: 1, feature: null, reportOnly: false });
      }
      out.subclass = subclassName;

      // Expertise grants, in order, covered by picks already made.
      var covered = expertise.length;
      (cd.expertiseGrants || []).forEach(function (gr) {
        if (gr.level > level) return;
        if (covered >= gr.picks) { covered -= gr.picks; return; }
        out.owed.push({ kind: "expertise", grantKey: "expertise@" + gr.level, picks: gr.picks - covered, feature: null, reportOnly: false });
        covered = 0;
      });

      // ASI levels passed: report-only (the sheet may already hold them).
      (cd.asiLevels || []).forEach(function (al) {
        if (al <= level) out.owed.push({ kind: "asi-or-feat", grantKey: "asi@" + al, picks: 1, feature: null, reportOnly: true });
      });

      // Subclass skill-proficiency grants vs the skills on the sheet.
      if (subEntry) {
        var granted = [];
        (Array.isArray(subEntry.features) ? subEntry.features : []).forEach(function (f) {
          if (f.level > level) return;
          if (f.choice && f.choice.type === "skill-proficiency") {
            granted.push({ level: f.level, picks: f.choice.picks || 1, feature: f.name });
          }
        });
        if (granted.length) {
          var baseline = (cd.skillChoices ? cd.skillChoices.count : 0) +
            ((data.backgroundSkills[char.background] || []).length) +
            (/Skill Versatility/i.test(featuresText) ? 2 : 0);
          var totalGranted = granted.reduce(function (a, g) { return a + g.picks; }, 0);
          var made = Math.min(totalGranted, Math.max(0, (char.skills || []).length - baseline));
          granted.forEach(function (g) {
            var use = Math.min(made, g.picks); made -= use;
            if (g.picks - use > 0) {
              out.owed.push({ kind: "skill-proficiency", grantKey: "sub:" + subEntry.name + ":skill-proficiency@" + g.level, picks: g.picks - use, feature: g.feature, reportOnly: false });
            }
          });
        }
      }

      // Spell / cantrip deficits, mirroring run_catchup's split:
      // spell deficits are owed by pick-casters only, but cantrip
      // deficits are owed by any caster whose spellcasting block
      // tracks cantrips known (prepared casters included). Both use
      // the SQL's flat "@catchup" grant keys.
      var scf = spellcastingFor(cd, subclassName);
      if (scf) {
        var counts = parseSpellCounts(char.spells);
        if (isPickCaster(cd, subclassName)) {
          var wantSpells = Array.isArray(scf.preparedSpells) ? scf.preparedSpells[level - 1] : null;
          if (typeof wantSpells === "number" && counts.leveled < wantSpells) {
            out.owed.push({ kind: "spell-pick", grantKey: "spell-pick@catchup", picks: wantSpells - counts.leveled, feature: null, reportOnly: false });
          }
        }
        var wantCant = Array.isArray(scf.cantripsKnown) ? scf.cantripsKnown[level - 1] : null;
        if (typeof wantCant === "number" && counts.cantrips < wantCant) {
          out.owed.push({ kind: "cantrip-pick", grantKey: "cantrip-pick@catchup", picks: wantCant - counts.cantrips, feature: null, reportOnly: false });
        }
      }
      return out;
    }

    // ---- Story creator check (ruling 11: report, never block) ----
    function challengeClass(levelMin, levelMax, startLevel) {
      var top = levelMax || levelMin || startLevel || null;
      if (!top) return null;
      if (top <= 4) return "Easy mission";
      if (top <= 10) return "Moderate mission";
      if (top <= 16) return "Hard mission";
      return "Deadly mission";
    }

    function bandFor(xp, level, partySize) {
      var b = BUDGETS[String(level)];
      if (!b) return { index: 0, label: "Low", lowEnd: 0, highEnd: 0 };
      var lowEnd = b.low * partySize, modEnd = b.moderate * partySize, highEnd = b.high * partySize;
      if (xp > highEnd) return { index: 3, label: "above High", lowEnd: lowEnd, highEnd: highEnd };
      if (xp > modEnd) return { index: 2, label: "High", lowEnd: lowEnd, highEnd: highEnd };
      if (xp > lowEnd) return { index: 1, label: "Moderate", lowEnd: lowEnd, highEnd: highEnd };
      return { index: 0, label: "Low", lowEnd: lowEnd, highEnd: highEnd };
    }

    // story: { partySize, startLevel, levelMin, levelMax,
    //          encounters: [{ type, enemies: [{name,count,cr}] }] }
    function storyCheck(story) {
      // Party size is never assumed silently (build plan, ruling
      // 11): unpicked means the check prices the encounters but
      // gives no difficulty verdicts — the panel says a party size
      // is needed. Solo is a real verdict only when picked (1).
      var partySize = (story.partySize === null || story.partySize === undefined || story.partySize === "")
        ? null : Math.max(1, story.partySize);
      var sizeKnown = partySize !== null;
      var startLevel = story.startLevel || story.levelMin || 1;
      var startXp = THRESHOLDS[startLevel - 1] || 0;
      var report = {
        partySize: partySize, partySizeKnown: sizeKnown, startLevel: startLevel,
        challengeClass: challengeClass(story.levelMin, story.levelMax, startLevel),
        encounters: [], flags: [], totalXpPerCharacter: null,
        endLevel: startLevel, reachesTarget: null
      };
      var cumPerChar = 0, prevBand = null, maxBandBeforeLast = -1, lastPriced = null;
      (story.encounters || []).forEach(function (enc, i) {
        var priced = priceEnemies(enc.enemies || []);
        var hasEnemies = (enc.enemies || []).length > 0;
        var expectedLevel = levelForXp(startXp + Math.floor(cumPerChar));
        var row = { index: i, xp: hasEnemies ? priced.xp : null, unpriced: priced.unpriced,
                    expectedLevel: expectedLevel, band: null, perCharacter: null };
        if (hasEnemies && sizeKnown) {
          row.perCharacter = Math.floor(priced.xp / partySize);
          row.band = bandFor(priced.xp, expectedLevel, partySize);
          if (row.band.index === 3) {
            report.flags.push({ kind: "overwhelming", index: i,
              text: "Encounter " + (i + 1) + " is above the High budget for a level " + expectedLevel +
                    " party of " + partySize + " (" + priced.xp + " XP against a High budget of " + row.band.highEnd + ")." +
                    (i === 0 ? " It opens the story, so the party meets it at their starting level." : "") });
          }
          if (priced.xp < row.band.lowEnd) {
            report.flags.push({ kind: "underweight", index: i,
              text: "Encounter " + (i + 1) + " is below the Low budget for a level " + expectedLevel +
                    " party of " + partySize + " (" + priced.xp + " XP against a Low budget of " + row.band.lowEnd + ") — it may feel like a pushover for this party." });
          }
          if (prevBand !== null && row.band.index - prevBand >= 2) {
            report.flags.push({ kind: "spike", index: i,
              text: "Encounter " + (i + 1) + " jumps sharply in difficulty from the encounter before it." });
          }
          if (lastPriced) maxBandBeforeLast = Math.max(maxBandBeforeLast, lastPriced.band.index);
          prevBand = row.band.index;
          lastPriced = row;
          cumPerChar += priced.xp / partySize;
        }
        report.encounters.push(row);
      });
      if (lastPriced && maxBandBeforeLast > lastPriced.band.index) {
        report.flags.push({ kind: "weak-climax", index: lastPriced.index,
          text: "The last priced encounter is gentler than the hardest fight before it — the climax may not feel like the peak." });
      }
      if (sizeKnown) {
        report.totalXpPerCharacter = Math.floor(cumPerChar);
        report.endLevel = levelForXp(startXp + report.totalXpPerCharacter);
        if (story.levelMax) {
          report.reachesTarget = report.endLevel >= story.levelMax;
          if (!report.reachesTarget) {
            report.flags.push({ kind: "xp-shortfall", index: null,
              text: "The encounters award about " + report.totalXpPerCharacter + " XP per character, taking a party from level " +
                    startLevel + " to level " + report.endLevel + " — short of the story's top level " + story.levelMax +
                    ". More or tougher encounters would close the gap." });
          }
        }
      }
      return report;
    }

    return {
      classKeyOf: classKeyOf, subclassOf: subclassOf, classData: classData,
      levelForXp: levelForXp, xpProgress: xpProgress,
      xpForCr: xpForCr, priceEnemies: priceEnemies, encounterXp: encounterXp,
      grantsAtLevel: grantsAtLevel, catchupOwed: catchupOwed,
      parseSpellCounts: parseSpellCounts, isPickCaster: isPickCaster,
      challengeClass: challengeClass, storyCheck: storyCheck,
      thresholds: THRESHOLDS
    };
  }

  var api = { make: makeLevelUp };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  root.QTLevelUpFactory = api;
  if (root.QT_CLASS_DATA) root.QTLevelUp = makeLevelUp(root.QT_CLASS_DATA);
})(typeof window !== "undefined" ? window : globalThis);
