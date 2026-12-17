// Random character data for The Quest Table, extracted from the 2024 Player's Handbook
// (players-handbook-2024.pdf). Everything below comes from that book; nothing is
// invented from memory. Where the book offers a choice of starting equipment, the
// FIRST option (A) was taken. Gold is not included in equipment lists; background
// gold is in each background's gold field.
//
// SOURCES (2024 PHB, chapter 3 unless noted):
//   Barbarian: pp. 50-53 (core traits p. 50, features table p. 52)
//   Bard: pp. 58-63 (core traits p. 59, features table p. 60, spell list pp. 62-63)
//   Cleric: pp. 68-72 (core traits p. 69, features table p. 70, spell list p. 71)
//   Druid: pp. 78-83 (core traits p. 79, features table p. 80, spell list pp. 82-83)
//   Fighter: pp. 90-92 (core traits p. 91, features table p. 92)
//   Monk: pp. 100-103 (core traits p. 101, features table p. 102)
//   Paladin: pp. 108-112 (core traits p. 109, features table p. 110, spell list p. 112)
//   Ranger: pp. 118-121 (core traits p. 119, features table p. 120, spell list p. 121)
//   Rogue: pp. 128-131 (core traits p. 129, features table p. 130)
//   Sorcerer: pp. 138-144 (core traits p. 139, features table p. 140, spell list pp. 142-143)
//   Warlock: pp. 152-158 (core traits p. 153, features table p. 154, spell list pp. 157-158)
//   Wizard: pp. 164-171 (core traits p. 165, features table p. 166, spell list pp. 168-169)
//   Backgrounds: ch. 4, pp. 177-185
//   Weapons table: pp. 214-215. Armor table: p. 219. Skills table: p. 13.
//
// IMPORTANT 2024-BOOK NOTES (these differ from the 2014 rules):
//   - Prepared spells: in this book every prepared caster takes its number from the
//     "Prepared Spells" column of its class features table at level 1, NOT from an
//     ability-modifier + level formula. So counts here are fixed numbers: Bard 4,
//     Cleric 4, Druid 4, Paladin 2, Ranger 2, Sorcerer 2, Warlock 2, Wizard 4.
//     All eight casters use mode "prepared", including Bard, Sorcerer, Warlock and
//     Wizard, because the book's Spellcasting feature for each of them says
//     "Prepared Spells of Level 1+". The app should treat these counts as fixed
//     table numbers, not compute them from an ability score.
//   - Subclasses: NO class chooses a subclass at level 1 in this book. Every class
//     gains its subclass at level 3 (Barbarian, Bard, Cleric, Druid, Fighter, Monk,
//     Paladin, Ranger, Rogue, Sorcerer, Warlock and Wizard all list their subclass
//     feature at level 3 in their features table). So subclasses is null for all 12.
//     There is no level-1 Draconic Resilience, domain, or patron to apply.
//   - Barbarian starting equipment (option A) in this book is Greataxe, 4 Handaxes,
//     Explorer's Pack (plus 15 GP, not listed here). It has no Javelins.
//   - Acolyte background in this book: Calligrapher's Supplies, Book (prayers),
//     Holy Symbol, Parchment (10 sheets), Robe, 8 GP (not the 2014 list).
//   - Paladin and Ranger both cast spells at level 1 in this book; neither has
//     cantrips. Ranger always has Hunter's Mark prepared via Favored Enemy, on top
//     of its 2 prepared spells; that is not counted in spells1.count.
//   - Druid and Wizard starting equipment include a spellcasting focus that is a
//     quarterstaff (Druidic Focus (Quarterstaff) / Arcane Focus (Quarterstaff)).
//     Those are listed in weapons as Quarterstaff, since they are quarterstaffs.
//   - Bard starting equipment includes a "Musical Instrument of your choice" and
//     Monk equipment includes the tool chosen for its tool proficiency ("Artisan's
//     Tools or Musical Instrument"); both are written generically below.
//   - Bard skills are "Choose any 3 skills", so its list is all 18 skills (p. 13).
//
// Hit dice cross-checked against each class features table: Barbarian d12, Bard d8,
// Cleric d8, Druid d8, Fighter d10, Monk d8, Paladin d10, Ranger d10, Rogue d8,
// Sorcerer d6, Warlock d8, Wizard d6.

var RANDOM_CLASS_DATA = {
  barbarian: {
    equipment: ["Greataxe", "4 Handaxes", "Explorer's Pack"],
    armor: null,
    shield: false,
    unarmoredAc: "con",
    weapons: [
      { name: "Greataxe", ability: "str", die: "1d12", type: "slashing" },
      { name: "Handaxe", ability: "str", die: "1d6", type: "slashing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 0, list: [], mode: "known" },
    features: ["Rage", "Unarmored Defense", "Weapon Mastery"],
    skills: { count: 2, list: ["Animal Handling", "Athletics", "Intimidation", "Nature", "Perception", "Survival"] },
    subclasses: null
  },
  bard: {
    // Equipment option A: Leather Armor, 2 Daggers, Musical Instrument of your
    // choice, Entertainer's Pack (plus 19 GP). Instrument written generically.
    equipment: ["Leather Armor", "2 Daggers", "Musical Instrument", "Entertainer's Pack"],
    armor: { base: 11, dexMax: null },
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" }
    ],
    cantrips: { count: 2, list: ["Blade Ward", "Dancing Lights", "Friends", "Light", "Mage Hand", "Mending", "Message", "Minor Illusion", "Prestidigitation", "Starry Wisp", "Thunderclap", "True Strike", "Vicious Mockery"] },
    spells1: { count: 4, list: ["Animal Friendship", "Bane", "Charm Person", "Color Spray", "Command", "Comprehend Languages", "Cure Wounds", "Detect Magic", "Disguise Self", "Dissonant Whispers", "Faerie Fire", "Feather Fall", "Healing Word", "Heroism", "Identify", "Illusory Script", "Longstrider", "Silent Image", "Sleep", "Speak with Animals", "Tasha's Hideous Laughter", "Thunderwave", "Unseen Servant"], mode: "prepared" },
    features: ["Bardic Inspiration", "Spellcasting"],
    skills: { count: 3, list: ["Acrobatics", "Animal Handling", "Arcana", "Athletics", "Deception", "History", "Insight", "Intimidation", "Investigation", "Medicine", "Nature", "Perception", "Performance", "Persuasion", "Religion", "Sleight of Hand", "Stealth", "Survival"] },
    subclasses: null
  },
  cleric: {
    equipment: ["Chain Shirt", "Shield", "Mace", "Holy Symbol", "Priest's Pack"],
    armor: { base: 13, dexMax: 2 },
    shield: true,
    unarmoredAc: null,
    weapons: [
      { name: "Mace", ability: "str", die: "1d6", type: "bludgeoning" }
    ],
    cantrips: { count: 3, list: ["Guidance", "Light", "Mending", "Resistance", "Sacred Flame", "Spare the Dying", "Thaumaturgy", "Toll the Dead", "Word of Radiance"] },
    spells1: { count: 4, list: ["Bane", "Bless", "Command", "Create or Destroy Water", "Cure Wounds", "Detect Evil and Good", "Detect Magic", "Detect Poison and Disease", "Guiding Bolt", "Healing Word", "Inflict Wounds", "Protection from Evil and Good", "Purify Food and Drink", "Sanctuary", "Shield of Faith"], mode: "prepared" },
    features: ["Spellcasting", "Divine Order"],
    skills: { count: 2, list: ["History", "Insight", "Medicine", "Persuasion", "Religion"] },
    subclasses: null
  },
  druid: {
    equipment: ["Leather Armor", "Shield", "Sickle", "Druidic Focus (Quarterstaff)", "Explorer's Pack", "Herbalism Kit"],
    armor: { base: 11, dexMax: null },
    shield: true,
    unarmoredAc: null,
    weapons: [
      { name: "Sickle", ability: "str", die: "1d4", type: "slashing" },
      { name: "Quarterstaff", ability: "str", die: "1d6", type: "bludgeoning" }
    ],
    cantrips: { count: 2, list: ["Druidcraft", "Elementalism", "Guidance", "Mending", "Message", "Poison Spray", "Produce Flame", "Resistance", "Shillelagh", "Spare the Dying", "Starry Wisp", "Thorn Whip", "Thunderclap"] },
    spells1: { count: 4, list: ["Animal Friendship", "Charm Person", "Create or Destroy Water", "Cure Wounds", "Detect Magic", "Detect Poison and Disease", "Entangle", "Faerie Fire", "Fog Cloud", "Goodberry", "Healing Word", "Ice Knife", "Jump", "Longstrider", "Protection from Evil and Good", "Purify Food and Drink", "Speak with Animals", "Thunderwave"], mode: "prepared" },
    features: ["Spellcasting", "Druidic", "Primal Order"],
    skills: { count: 2, list: ["Arcana", "Animal Handling", "Insight", "Medicine", "Nature", "Perception", "Religion", "Survival"] },
    subclasses: null
  },
  fighter: {
    // Equipment option A of three (A/B/C): Chain Mail, Greatsword, Flail,
    // 8 Javelins, Dungeoneer's Pack (plus 4 GP).
    equipment: ["Chain Mail", "Greatsword", "Flail", "8 Javelins", "Dungeoneer's Pack"],
    armor: { base: 16, dexMax: 0 },
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Greatsword", ability: "str", die: "2d6", type: "slashing" },
      { name: "Flail", ability: "str", die: "1d8", type: "bludgeoning" },
      { name: "Javelin", ability: "str", die: "1d6", type: "piercing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 0, list: [], mode: "known" },
    features: ["Fighting Style", "Second Wind", "Weapon Mastery"],
    skills: { count: 2, list: ["Acrobatics", "Animal Handling", "Athletics", "History", "Insight", "Intimidation", "Persuasion", "Perception", "Survival"] },
    subclasses: null
  },
  monk: {
    // Equipment option A: Spear, 5 Daggers, the Artisan's Tools or Musical
    // Instrument chosen for the tool proficiency, Explorer's Pack (plus 11 GP).
    equipment: ["Spear", "5 Daggers", "Artisan's Tools or Musical Instrument", "Explorer's Pack"],
    armor: null,
    shield: false,
    unarmoredAc: "wis",
    weapons: [
      { name: "Spear", ability: "str", die: "1d6", type: "piercing" },
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 0, list: [], mode: "known" },
    features: ["Martial Arts", "Unarmored Defense"],
    skills: { count: 2, list: ["Acrobatics", "Athletics", "History", "Insight", "Religion", "Stealth"] },
    subclasses: null
  },
  paladin: {
    equipment: ["Chain Mail", "Shield", "Longsword", "6 Javelins", "Holy Symbol", "Priest's Pack"],
    armor: { base: 16, dexMax: 0 },
    shield: true,
    unarmoredAc: null,
    weapons: [
      { name: "Longsword", ability: "str", die: "1d8", type: "slashing" },
      { name: "Javelin", ability: "str", die: "1d6", type: "piercing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 2, list: ["Bless", "Command", "Compelled Duel", "Cure Wounds", "Detect Evil and Good", "Detect Magic", "Detect Poison and Disease", "Divine Favor", "Divine Smite", "Heroism", "Protection from Evil and Good", "Purify Food and Drink", "Searing Smite", "Shield of Faith", "Thunderous Smite", "Wrathful Smite"], mode: "prepared" },
    features: ["Lay on Hands", "Spellcasting", "Weapon Mastery"],
    skills: { count: 2, list: ["Athletics", "Insight", "Intimidation", "Medicine", "Persuasion", "Religion"] },
    subclasses: null
  },
  ranger: {
    // Favored Enemy always has Hunter's Mark prepared, in addition to the
    // 2 prepared spells counted here.
    equipment: ["Studded Leather Armor", "Scimitar", "Shortsword", "Longbow", "20 Arrows", "Quiver", "Druidic Focus (sprig of mistletoe)", "Explorer's Pack"],
    armor: { base: 12, dexMax: null },
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Scimitar", ability: "finesse", die: "1d6", type: "slashing" },
      { name: "Shortsword", ability: "finesse", die: "1d6", type: "piercing" },
      { name: "Longbow", ability: "ranged", die: "1d8", type: "piercing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 2, list: ["Alarm", "Animal Friendship", "Cure Wounds", "Detect Magic", "Detect Poison and Disease", "Ensnaring Strike", "Entangle", "Fog Cloud", "Goodberry", "Hail of Thorns", "Hunter's Mark", "Jump", "Longstrider", "Speak with Animals"], mode: "prepared" },
    features: ["Spellcasting", "Favored Enemy", "Weapon Mastery"],
    skills: { count: 3, list: ["Animal Handling", "Athletics", "Insight", "Investigation", "Nature", "Perception", "Stealth", "Survival"] },
    subclasses: null
  },
  rogue: {
    equipment: ["Leather Armor", "2 Daggers", "Shortsword", "Shortbow", "20 Arrows", "Quiver", "Thieves' Tools", "Burglar's Pack"],
    armor: { base: 11, dexMax: null },
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" },
      { name: "Shortsword", ability: "finesse", die: "1d6", type: "piercing" },
      { name: "Shortbow", ability: "ranged", die: "1d6", type: "piercing" }
    ],
    cantrips: { count: 0, list: [] },
    spells1: { count: 0, list: [], mode: "known" },
    features: ["Expertise", "Sneak Attack", "Thieves' Cant", "Weapon Mastery"],
    skills: { count: 4, list: ["Acrobatics", "Athletics", "Deception", "Insight", "Intimidation", "Investigation", "Perception", "Persuasion", "Sleight of Hand", "Stealth"] },
    subclasses: null
  },
  sorcerer: {
    equipment: ["Spear", "2 Daggers", "Arcane Focus (crystal)", "Dungeoneer's Pack"],
    armor: null,
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Spear", ability: "str", die: "1d6", type: "piercing" },
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" }
    ],
    cantrips: { count: 4, list: ["Acid Splash", "Blade Ward", "Chill Touch", "Dancing Lights", "Elementalism", "Fire Bolt", "Friends", "Light", "Mage Hand", "Mending", "Message", "Mind Sliver", "Minor Illusion", "Poison Spray", "Prestidigitation", "Ray of Frost", "Shocking Grasp", "Sorcerous Burst", "Thunderclap", "True Strike"] },
    spells1: { count: 2, list: ["Burning Hands", "Charm Person", "Chromatic Orb", "Color Spray", "Comprehend Languages", "Detect Magic", "Disguise Self", "Expeditious Retreat", "False Life", "Feather Fall", "Fog Cloud", "Grease", "Ice Knife", "Jump", "Mage Armor", "Magic Missile", "Ray of Sickness", "Shield", "Silent Image", "Sleep", "Thunderwave", "Witch Bolt"], mode: "prepared" },
    features: ["Spellcasting", "Innate Sorcery"],
    skills: { count: 2, list: ["Arcana", "Deception", "Insight", "Intimidation", "Persuasion", "Religion"] },
    subclasses: null
  },
  warlock: {
    equipment: ["Leather Armor", "Sickle", "2 Daggers", "Arcane Focus (orb)", "Book (occult lore)", "Scholar's Pack"],
    armor: { base: 11, dexMax: null },
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Sickle", ability: "str", die: "1d4", type: "slashing" },
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" }
    ],
    cantrips: { count: 2, list: ["Blade Ward", "Chill Touch", "Eldritch Blast", "Friends", "Mage Hand", "Mind Sliver", "Minor Illusion", "Poison Spray", "Prestidigitation", "Thunderclap", "Toll the Dead", "True Strike"] },
    spells1: { count: 2, list: ["Armor of Agathys", "Arms of Hadar", "Bane", "Charm Person", "Comprehend Languages", "Detect Magic", "Expeditious Retreat", "Hellish Rebuke", "Hex", "Illusory Script", "Protection from Evil and Good", "Speak with Animals", "Tasha's Hideous Laughter", "Unseen Servant", "Witch Bolt"], mode: "prepared" },
    features: ["Eldritch Invocations", "Pact Magic"],
    skills: { count: 2, list: ["Arcana", "Deception", "History", "Intimidation", "Investigation", "Nature", "Religion"] },
    subclasses: null
  },
  wizard: {
    equipment: ["2 Daggers", "Arcane Focus (Quarterstaff)", "Robe", "Spellbook", "Scholar's Pack"],
    armor: null,
    shield: false,
    unarmoredAc: null,
    weapons: [
      { name: "Dagger", ability: "finesse", die: "1d4", type: "piercing" },
      { name: "Quarterstaff", ability: "str", die: "1d6", type: "bludgeoning" }
    ],
    cantrips: { count: 3, list: ["Acid Splash", "Blade Ward", "Chill Touch", "Dancing Lights", "Elementalism", "Fire Bolt", "Friends", "Light", "Mage Hand", "Mending", "Message", "Mind Sliver", "Minor Illusion", "Poison Spray", "Prestidigitation", "Ray of Frost", "Shocking Grasp", "Thunderclap", "Toll the Dead", "True Strike"] },
    spells1: { count: 4, list: ["Alarm", "Burning Hands", "Charm Person", "Chromatic Orb", "Color Spray", "Comprehend Languages", "Detect Magic", "Disguise Self", "Expeditious Retreat", "False Life", "Feather Fall", "Find Familiar", "Fog Cloud", "Grease", "Ice Knife", "Identify", "Illusory Script", "Jump", "Longstrider", "Mage Armor", "Magic Missile", "Protection from Evil and Good", "Ray of Sickness", "Shield", "Silent Image", "Sleep", "Tasha's Hideous Laughter", "Tenser's Floating Disk", "Thunderwave", "Unseen Servant", "Witch Bolt"], mode: "prepared", spellbook: 6 },
    features: ["Spellcasting", "Ritual Adept", "Arcane Recovery"],
    skills: { count: 2, list: ["Arcana", "History", "Insight", "Investigation", "Medicine", "Nature", "Religion"] },
    subclasses: null
  }
};

var RANDOM_BACKGROUNDS_2024 = {
  // Background equipment is option A in each case (option B is 50 GP).
  // Tools that the book lets the player choose a kind of are written generically
  // (Artisan's Tools, Musical Instrument, Gaming Set). Wayfarer's equipment
  // includes a "Gaming Set (any)" per the book, written here as "Gaming Set".
  "Acolyte": { skills: ["Insight", "Religion"], tool: "Calligrapher's Supplies", feat: "Magic Initiate (Cleric)", equipment: ["Calligrapher's Supplies", "Book (prayers)", "Holy Symbol", "Parchment (10 sheets)", "Robe"], gold: 8 },
  "Artisan": { skills: ["Investigation", "Persuasion"], tool: "Artisan's Tools", feat: "Crafter", equipment: ["Artisan's Tools", "2 Pouches", "Traveler's Clothes"], gold: 32 },
  "Charlatan": { skills: ["Deception", "Sleight of Hand"], tool: "Forgery Kit", feat: "Skilled", equipment: ["Forgery Kit", "Costume", "Fine Clothes"], gold: 15 },
  "Criminal": { skills: ["Sleight of Hand", "Stealth"], tool: "Thieves' Tools", feat: "Alert", equipment: ["2 Daggers", "Thieves' Tools", "Crowbar", "2 Pouches", "Traveler's Clothes"], gold: 16 },
  "Entertainer": { skills: ["Acrobatics", "Performance"], tool: "Musical Instrument", feat: "Musician", equipment: ["Musical Instrument", "2 Costumes", "Mirror", "Perfume", "Traveler's Clothes"], gold: 11 },
  "Farmer": { skills: ["Animal Handling", "Nature"], tool: "Carpenter's Tools", feat: "Tough", equipment: ["Sickle", "Carpenter's Tools", "Healer's Kit", "Iron Pot", "Shovel", "Traveler's Clothes"], gold: 30 },
  "Guard": { skills: ["Athletics", "Perception"], tool: "Gaming Set", feat: "Alert", equipment: ["Spear", "Light Crossbow", "20 Bolts", "Gaming Set", "Hooded Lantern", "Manacles", "Quiver", "Traveler's Clothes"], gold: 12 },
  "Guide": { skills: ["Stealth", "Survival"], tool: "Cartographer's Tools", feat: "Magic Initiate (Druid)", equipment: ["Shortbow", "20 Arrows", "Cartographer's Tools", "Bedroll", "Quiver", "Tent", "Traveler's Clothes"], gold: 3 },
  "Hermit": { skills: ["Medicine", "Religion"], tool: "Herbalism Kit", feat: "Healer", equipment: ["Quarterstaff", "Herbalism Kit", "Bedroll", "Book (philosophy)", "Lamp", "Oil (3 flasks)", "Traveler's Clothes"], gold: 16 },
  "Merchant": { skills: ["Animal Handling", "Persuasion"], tool: "Navigator's Tools", feat: "Lucky", equipment: ["Navigator's Tools", "2 Pouches", "Traveler's Clothes"], gold: 22 },
  "Noble": { skills: ["History", "Persuasion"], tool: "Gaming Set", feat: "Skilled", equipment: ["Gaming Set", "Fine Clothes", "Perfume"], gold: 29 },
  "Sage": { skills: ["Arcana", "History"], tool: "Calligrapher's Supplies", feat: "Magic Initiate (Wizard)", equipment: ["Quarterstaff", "Calligrapher's Supplies", "Book (history)", "Parchment (8 sheets)", "Robe"], gold: 8 },
  "Sailor": { skills: ["Acrobatics", "Perception"], tool: "Navigator's Tools", feat: "Tavern Brawler", equipment: ["Dagger", "Navigator's Tools", "Rope", "Traveler's Clothes"], gold: 20 },
  "Scribe": { skills: ["Investigation", "Perception"], tool: "Calligrapher's Supplies", feat: "Skilled", equipment: ["Calligrapher's Supplies", "Fine Clothes", "Lamp", "Oil (3 flasks)", "Parchment (12 sheets)"], gold: 23 },
  "Soldier": { skills: ["Athletics", "Intimidation"], tool: "Gaming Set", feat: "Savage Attacker", equipment: ["Spear", "Shortbow", "20 Arrows", "Gaming Set", "Healer's Kit", "Quiver", "Traveler's Clothes"], gold: 14 },
  "Wayfarer": { skills: ["Insight", "Stealth"], tool: "Thieves' Tools", feat: "Lucky", equipment: ["2 Daggers", "Thieves' Tools", "Gaming Set", "Bedroll", "2 Pouches", "Traveler's Clothes"], gold: 16 }
};

// UNVERIFIED / LEFT OUT:
// - Nothing was left out for lack of a source: every class, subclass timing,
//   cantrip/1st-level spell list, feature name, skill list, equipment package,
//   weapon die/type, armor value and background was read from the book.
// - Two judgement calls are recorded in the header comments above rather than
//   as omissions: (1) the Druid/Wizard quarterstaff focuses are listed as
//   weapons because they are quarterstaffs; (2) choice tools/instruments are
//   written generically (the book says "of your choice" / "same as above").
// - The 2024 book's prepared-spell counts are fixed class-table numbers, not
//   ability-modifier formulas, so spells1.count is a number for prepared
//   casters. If the app expects a formula string (e.g. "wis+1"), that formula
//   does not exist in this book and would give wrong counts for any ability
//   score other than the one that happens to match the table.
