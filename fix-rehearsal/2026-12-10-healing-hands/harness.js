// Healing Hands wiring harness: extracts the shipped functions verbatim
// from app.js and runs them under stubs.
const fs = require('fs');
const src = fs.readFileSync(process.argv[2] || '/home/hatch/workspace/dnd-hub/app.js', 'utf8');

function slice(startMarker, endMarker) {
  const a = src.indexOf(startMarker);
  if (a < 0) throw new Error('marker not found: ' + startMarker);
  const b = src.indexOf(endMarker, a);
  if (b < 0) throw new Error('end marker not found: ' + endMarker);
  return src.slice(a, b);
}

let code = '';
code += slice('var ACHIEVEMENT_DEFS = [', '  ];') + '  ];\n';
code += slice('function toRoman(n)', '\n  function achievementTierLabel');
code += slice('function achievementTierLabel(def, tier)', '\n  function renderScorecardAchievements');
code += slice('function achvAppDef(key)', '\n  // Tier label for a badge the app def list');
code += slice('function achvFallbackTierLabel(key, tier, name)', '\n  async function loadAchvDefs');
code += slice('function playAchievementRow(row, dbDefs)', '\n  // Achievement pop poll');

let pops = [];
const ctx = {
  achvSeenKeys: {},
  achvDefsCache: null,
  showDmAnimation: function (o) { pops.push(o); },
  console
};
const vm = require('vm');
vm.createContext(ctx);
vm.runInContext(code + '\nthis.__x = { ACHIEVEMENT_DEFS, toRoman, achievementTierLabel, achvAppDef, achvFallbackTierLabel, playAchievementRow };', ctx);
const X = ctx.__x;

let pass = 0, fail = 0;
function t(name, cond) { if (cond) { pass++; } else { fail++; console.log('FAIL: ' + name); } }

// 1. Def resolves app-side with the right image/name
const def = X.achvAppDef('healing_hands');
t('def exists', !!def);
t('def image', def && def.image === 'healing-hands');
t('def name', def && def.name === 'Healing Hands');

// 2. Amount labels across the whole tier ladder
[25, 50, 100, 200, 350, 500, 750, 1000, 1500, 2000, 3000, 5000].forEach(function (amt) {
  t('label ' + amt, X.achievementTierLabel(def, amt) === amt + ' HP healed');
});

// 3. Pop path: image + name + sub resolve exactly like production will
const dbDefs = { healing_hands: { key: 'healing_hands', name: 'Healing Hands', image: 'healing-hands', tier_steps: [25,50,100,200,350,500,750,1000,1500,2000,3000,5000] } };
X.playAchievementRow({ key: 'healing_hands', tier: 50 }, dbDefs);
t('one pop', pops.length === 1);
t('pop image', pops[0] && pops[0].image === 'assets/achievements/healing-hands.webp?v=267');
t('pop name', pops[0] && pops[0].text === 'Healing Hands');
t('pop sub', pops[0] && pops[0].sub === '50 HP healed');
t('pop effect', pops[0] && pops[0].effect === 'sparkle');
// pop also resolves with NO db defs (app def alone carries it now)
pops = []; ctx.achvSeenKeys = {};
X.playAchievementRow({ key: 'healing_hands', tier: 500 }, null);
t('pop w/o dbdef image', pops[0] && pops[0].image === 'assets/achievements/healing-hands.webp?v=267');
t('pop w/o dbdef sub', pops[0] && pops[0].sub === '500 HP healed');

// 4. No other badge changed: spot-check the neighbours' labels
const th = X.achvAppDef('treasure_hunter');
t('treasure_hunter 500', X.achievementTierLabel(th, 500) === 'D gold');
const sa = X.achvAppDef('seasoned_adventurer');
t('seasoned tier label', X.achievementTierLabel(sa, 5) === 'Level V');
const ls = X.achvAppDef('lifesaver');
t('lifesaver tier1', X.achievementTierLabel(ls, 1) === 'Lifesaver');
t('lifesaver tier3', X.achievementTierLabel(ls, 3) === 'Level III');
const n20 = X.achvAppDef('natural_20');
t('natural_20 unchanged', !!n20 && n20.image === 'natural-20');
// def count: was 29 entries before this build (30 files incl. healing-hands gap) -> now +1
t('def count 30', X.ACHIEVEMENT_DEFS.length === 30);
// every def's image file exists on disk
const path = require('path');
X.ACHIEVEMENT_DEFS.forEach(function (d) {
  const p = '/home/hatch/workspace/dnd-hub/assets/achievements/' + d.image + '.webp';
  t('image exists: ' + d.key, fs.existsSync(p));
});

console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
