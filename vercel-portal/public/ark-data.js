(function () {
  'use strict';

  const BIOMES = {
    grassland:  { label: 'Grasslands', color: '#2d5a34', pts: [[18,52],[46,48],[50,72],[36,86],[16,76]] },
    steppe:     { label: 'Steppe / Coast', color: '#6b6f39', pts: [[12,72],[44,72],[64,80],[60,92],[18,90]] },
    redwoods:   { label: 'Redwoods', color: '#1f442a', pts: [[26,20],[52,22],[50,48],[24,48]] },
    redwood_w:  { label: 'Redwood Rivers', color: '#1d5668', pts: [[28,36],[46,38],[46,45],[28,43]] },
    swamp:      { label: 'Swamp / Jungle', color: '#334d36', pts: [[42,56],[64,54],[66,76],[46,74]] },
    snow:       { label: 'Snow / Tundra', color: '#a8c2d6', pts: [[12,10],[48,10],[46,26],[14,28]] },
    mountain:   { label: 'Central / Griffin Mtns', color: '#5c5957', pts: [[44,24],[66,24],[68,46],[46,48]] },
    desert:     { label: 'Desert / Black Wideness', color: '#8a6b3d', pts: [[64,46],[88,48],[86,82],[62,80]] },
    obsidian:   { label: 'Obsidian Island / Volcanic', color: '#3a2c2f', pts: [[70,12],[90,14],[90,42],[68,40]] },
    ab_grotto:  { label: 'Aberration Glow Grotto', color: '#274d5f', pts: [[34,42],[52,42],[52,66],[34,66]] },
    ocean:      { label: 'Open Ocean', color: '#123654', pts: [] },
    deep_ocean: { label: 'Deep Ocean', color: '#0c233a', pts: [] }
  };

  const ZONES = {
    grassland:  [{ lat:66, lon:32, r:16, w:0.9 }, { lat:74, lon:24, r:12, w:0.7 }],
    steppe:     [{ lat:84, lon:36, r:16, w:0.9 }, { lat:82, lon:52, r:13, w:0.65 }],
    redwoods:   [{ lat:34, lon:38, r:15, w:0.95 }, { lat:42, lon:32, r:12, w:0.7 }],
    redwood_w:  [{ lat:40, lon:37, r:9,  w:0.95 }],
    swamp:      [{ lat:65, lon:54, r:14, w:0.95 }, { lat:58, lon:48, r:10, w:0.65 }],
    snow:       [{ lat:18, lon:26, r:15, w:0.95 }, { lat:20, lon:40, r:11, w:0.7 }],
    mountain:   [{ lat:35, lon:56, r:14, w:0.95 }, { lat:42, lon:50, r:10, w:0.65 }],
    desert:     [{ lat:66, lon:76, r:16, w:0.95 }, { lat:76, lon:70, r:12, w:0.7 }],
    obsidian:   [{ lat:26, lon:80, r:14, w:1.0 }, { lat:36, lon:78, r:10, w:0.75 }],
    ab_grotto:  [{ lat:44, lon:47, r:11, w:0.95 }, { lat:58, lon:44, r:10, w:0.85 }],
    ocean:      [{ lat:15, lon:60, r:14, w:0.6 }, { lat:50, lon:10, r:14, w:0.75 }, { lat:92, lon:72, r:14, w:0.7 }, { lat:60, lon:94, r:12, w:0.7 }],
    deep_ocean: [{ lat:10, lon:8, r:14, w:0.9 }, { lat:92, lon:10, r:14, w:0.9 }, { lat:92, lon:90, r:14, w:0.9 }, { lat:10, lon:92, r:13, w:0.85 }]
  };

  const PINS = [
    { lat:64.4, lon:44.0, name:'Ab Entrance (Tree Stump)', color:'#38bdf8' },
    { lat:36.7, lon:47.5, name:'Underground Ocean Drop', color:'#38bdf8' },
    { lat:39.0, lon:49.0, name:'Rock Drake Dome', color:'#c084fc' },
    { lat:19.8, lon:61.3, name:'Redwood Tunnel Opening', color:'#4ade80' },
    { lat:22.0, lon:80.0, name:'Obsidian Island / Magma', color:'#f97316' },
    { lat:32.0, lon:20.0, name:'Wyvern Cave Area', color:'#ef4444' }
  ];

  const CONTAINER_TO_ZONE = {
    'CaballusDinoSpawnEntriesGrassland_C': 'grassland',
    'CaballusDinoSpawnEntriesSteppe_C': 'steppe',
    'CaballusDinoSpawnEntriesRedwoods_C': 'redwoods',
    'CaballusDinoSpawnEntries_RedwoodWater_C': 'redwood_w',
    'DinoSpawnEntriesSwamp_C': 'swamp',
    'DinoSpawnEntriesSnow_C': 'snow',
    'CaballusDinoSpawnEntriesMountain_C': 'mountain',
    'CaballusDinoSpawnEntriesObsidianIsland_2_C': 'obsidian',
    'AB_DinoSpawnEntries_Leuchttiere_C': 'ab_grotto',
    'DinoSpawnEntries_DeepWater_C': 'deep_ocean',
    'DinoSpawnEntries_Ocean_C': 'ocean'
  };

  // Standard ARK KO weapons (damage & torpor at 100% weapon damage)
  const WEAPONS = [
    { id: 'shock_dart', name: 'Longneck + Shocking Tranq Dart', ammo: 'Shocking Tranq Dart', damage: 26, torpor: 442, dotTorpor: 0, fireSec: 4.5, underwater: false,
      img: 'https://ark.wiki.gg/images/thumb/Longneck_Rifle.png/64px-Longneck_Rifle.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Shocking_Tranquilizer_Dart.png/64px-Shocking_Tranquilizer_Dart.png' },
    { id: 'tranq_dart', name: 'Longneck + Tranq Dart', ammo: 'Tranq Dart', damage: 26, torpor: 221, dotTorpor: 0, fireSec: 4.5, underwater: false,
      img: 'https://ark.wiki.gg/images/thumb/Longneck_Rifle.png/64px-Longneck_Rifle.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Tranquilizer_Dart.png/64px-Tranquilizer_Dart.png' },
    { id: 'xbow_tranq', name: 'Crossbow + Tranq Arrow', ammo: 'Tranq Arrow', damage: 35, torpor: 157.5, dotTorpor: 0, fireSec: 2.3, underwater: true,
      img: 'https://ark.wiki.gg/images/thumb/Crossbow.png/64px-Crossbow.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Tranq_Arrow.png/64px-Tranq_Arrow.png' },
    { id: 'bow_tranq', name: 'Bow + Tranq Arrow', ammo: 'Tranq Arrow', damage: 20, torpor: 90, dotTorpor: 0, fireSec: 2.0, underwater: false,
      img: 'https://ark.wiki.gg/images/thumb/Bow.png/64px-Bow.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Tranq_Arrow.png/64px-Tranq_Arrow.png' },
    { id: 'harpoon_tranq', name: 'Harpoon + Tranq Spear Bolt', ammo: 'Tranq Spear Bolt', damage: 36, torpor: 216, dotTorpor: 0, fireSec: 3.0, underwater: true,
      img: 'https://ark.wiki.gg/images/thumb/Harpoon_Launcher.png/64px-Harpoon_Launcher.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Tranq_Spear_Bolt.png/64px-Tranq_Spear_Bolt.png' },
    { id: 'slingshot', name: 'Slingshot', ammo: 'Stone', damage: 14, torpor: 24.5, dotTorpor: 0, fireSec: 1.5, underwater: false,
      img: 'https://ark.wiki.gg/images/thumb/Slingshot.png/64px-Slingshot.png',
      ammoImg: 'https://ark.wiki.gg/images/thumb/Stone.png/64px-Stone.png' },
    { id: 'club', name: 'Wooden Club (Melee %)', ammo: 'Melee', damage: 5, torpor: 18.75, dotTorpor: 0, fireSec: 0.7, underwater: false,
      img: 'https://ark.wiki.gg/images/thumb/Wooden_Club.png/64px-Wooden_Club.png',
      ammoImg: '' }
  ];

  // Standard ARK food affinity & food restoration values
  const FOODS = {
    kibble_extra:  { name: 'Extraordinary Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Extraordinary_Kibble.png/64px-Extraordinary_Kibble.png' },
    kibble_except: { name: 'Exceptional Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Exceptional_Kibble.png/64px-Exceptional_Kibble.png' },
    kibble_sup:    { name: 'Superior Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Superior_Kibble.png/64px-Superior_Kibble.png' },
    kibble_reg:    { name: 'Regular Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Regular_Kibble.png/64px-Regular_Kibble.png' },
    kibble_simple: { name: 'Simple Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Simple_Kibble.png/64px-Simple_Kibble.png' },
    kibble_basic:  { name: 'Basic Kibble', aff: 400, food: 80, resId: 'res_kibble', img: 'https://ark.wiki.gg/images/thumb/Basic_Kibble.png/64px-Basic_Kibble.png' },
    mutton:        { name: 'Raw Mutton', aff: 187.5, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Mutton.png/64px-Raw_Mutton.png' },
    prime:         { name: 'Raw Prime Meat', aff: 150, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Prime_Meat.png/64px-Raw_Prime_Meat.png' },
    prime_fish:    { name: 'Raw Prime Fish Meat', aff: 60, food: 25, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Prime_Fish_Meat.png/64px-Raw_Prime_Fish_Meat.png' },
    raw_meat:      { name: 'Raw Meat', aff: 50, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Meat.png/64px-Raw_Meat.png' },
    raw_fish:      { name: 'Raw Fish Meat', aff: 20, food: 25, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Fish_Meat.png/64px-Raw_Fish_Meat.png' },
    crops:         { name: 'Crops (Rockarrot/Savoroot/etc)', aff: 40, food: 40, resId: null, img: 'https://ark.wiki.gg/images/thumb/Rockarrot.png/64px-Rockarrot.png' },
    mejo:          { name: 'Mejoberry', aff: 30, food: 30, resId: null, img: 'https://ark.wiki.gg/images/thumb/Mejoberry.png/64px-Mejoberry.png' },
    berry:         { name: 'Other Berries', aff: 20, food: 20, resId: null, img: 'https://ark.wiki.gg/images/thumb/Amarberry.png/64px-Amarberry.png' },
    sulfur:        { name: 'Sulfur', aff: 65, food: 25, resId: 'res_sulfur', img: 'https://ark.wiki.gg/images/thumb/Sulfur.png/64px-Sulfur.png' },
    chitin:        { name: 'Chitin', aff: 50, food: 20, resId: 'res_chitin', img: 'https://ark.wiki.gg/images/thumb/Chitin.png/64px-Chitin.png' },
    honey:         { name: 'Giant Bee Honey', aff: 150, food: 50, resId: 'res_honey', img: 'https://ark.wiki.gg/images/thumb/Giant_Bee_Honey.png/64px-Giant_Bee_Honey.png' },
    primal_crystal:{ name: 'Primal Crystal', aff: 300, food: 80, resId: 'res_primalc', img: 'https://ark.wiki.gg/images/thumb/Primal_Crystal.png/64px-Primal_Crystal.png' },
    crystal:       { name: 'Crystal', aff: 120, food: 50, resId: 'res_crystal', img: 'https://ark.wiki.gg/images/thumb/Crystal.png/64px-Crystal.png' },
    rare_flower:   { name: 'Rare Flower', aff: 100, food: 20, resId: 'res_rareflower', img: 'https://ark.wiki.gg/images/thumb/Rare_Flower.png/64px-Rare_Flower.png' },
    plant_z:       { name: 'Plant Species Z / Rare Shroom', aff: 65, food: 25, resId: 'res_rareshroom', img: 'https://ark.wiki.gg/images/thumb/Plant_Species_Z_Fruit.png/64px-Plant_Species_Z_Fruit.png' },
    element:       { name: 'Element', aff: 500, food: 100, resId: 'res_element', img: 'https://ark.wiki.gg/images/thumb/Element.png/64px-Element.png' },
    mutagel:       { name: 'Mutagel', aff: 350, food: 100, resId: 'res_mutagel', img: 'https://ark.wiki.gg/images/thumb/Mutagel.png/64px-Mutagel.png' },
    blood_pack:    { name: 'Blood Pack', aff: 100, food: 50, resId: 'res_bloodpack', img: 'https://ark.wiki.gg/images/thumb/Blood_Pack.png/64px-Blood_Pack.png' },
    fish_basket:   { name: 'Fish Basket', aff: 350, food: 100, resId: null, img: 'https://ark.wiki.gg/images/thumb/Fish_Basket.png/64px-Fish_Basket.png' },
    stone:         { name: 'Stone (Gacha / Golem)', aff: 35, food: 20, resId: null, img: 'https://ark.wiki.gg/images/thumb/Stone.png/64px-Stone.png' },
    owl_pellet:    { name: 'Snow Owl Pellet', aff: 250, food: 80, resId: null, img: 'https://ark.wiki.gg/images/thumb/Snow_Owl_Pellet.png/64px-Snow_Owl_Pellet.png' },
    corpse:        { name: 'Fresh Dino Corpses', aff: 300, food: 100, resId: null, img: 'https://ark.wiki.gg/images/thumb/Raw_Meat.png/64px-Raw_Meat.png' },
    spore:         { name: 'Aquatic Mushroom / Bio Toxin', aff: 150, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Aquatic_Mushroom.png/64px-Aquatic_Mushroom.png' },
    rotten:        { name: 'Spoiled Meat', aff: 100, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Spoiled_Meat.png/64px-Spoiled_Meat.png' },
    egg_magma:     { name: 'Magmasaur Egg', aff: 450, food: 80, resId: null, img: 'https://ark.wiki.gg/images/thumb/Magmasaur_Egg.png/64px-Magmasaur_Egg.png' }
  };

  // Narcotic items
  const NARCS = {
    biotoxin:   { name: 'Bio Toxin', torpor: 80, resId: 'res_biotoxin', img: 'https://ark.wiki.gg/images/thumb/Bio_Toxin.png/64px-Bio_Toxin.png' },
    narcotic:   { name: 'Narcotic', torpor: 40, resId: null, img: 'https://ark.wiki.gg/images/thumb/Narcotic.png/64px-Narcotic.png' },
    narcoberry: { name: 'Narcoberry', torpor: 7.5, resId: null, img: 'https://ark.wiki.gg/images/thumb/Narcoberry.png/64px-Narcoberry.png' }
  };

  function getFoodsForCreature(c) {
    if (c.specialFoods && c.specialFoods.length) return c.specialFoods;
    const list = [];
    if (c.kibble && FOODS[c.kibble]) list.push(c.kibble);
    if (c.diet === 'carnivore') {
      list.push('mutton', 'prime', 'raw_meat', 'prime_fish', 'raw_fish');
    } else if (c.diet === 'herbivore') {
      list.push('crops', 'mejo', 'berry');
    } else if (c.diet === 'piscivore') {
      list.push('prime_fish', 'raw_fish');
    } else if (c.diet === 'omnivore') {
      list.push('mutton', 'prime', 'raw_meat', 'crops', 'mejo');
    } else if (c.diet === 'golem') {
      list.push('sulfur');
    }
    return list;
  }

  // Comprehensive creature database (All 21 added DLC + major Caballus natives + core harvesters/tames)
  const CREATURES = [
    // --- Added DLC Creatures (synced with Game.ini custom spawns) ---
    { id:'dlc_maewing', bp:'MilkGlider_Character_BP_C', name:'Maewing', source:'dlc', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:400, torporDrain:0.15, baseHp:450, hpPerLvl:90, headshot:1.0, baseAff:1200, affPerLvl:60, foodDrain:0.18, diet:'omnivore', kibble:'kibble_basic',
      hatchMin:60, matureMin:2200, saddleLvl:19, zones:['grassland','steppe'], drops:[], note:'Glides across the map and nurses baby dinos automatically. Net it first so it cannot flee.' },
    { id:'dlc_andrewsarchus', bp:'Andrewsarchus_Character_BP_C', name:'Andrewsarchus', source:'dlc', rare:false, rarity:'Common', tameType:'special',
      specialFoods:['honey'], baseAff:1200, affPerLvl:60, foodDrain:0.2, headshot:1.0, hatchMin:120, matureMin:3000, saddleLvl:74, zones:['grassland','redwoods'], drops:[],
      tameSteps:'Throw Giant Bee Honey near it, jump on its back when eating, and follow the left/right key prompts until tamed.', note:'Fast armored mount with minigun saddle (Lv 74). Immune to dismounting.' },
    { id:'dlc_sinomacrops', bp:'Sinomacrops_Character_BP_C', name:'Sinomacrops', source:'dlc', rare:false, rarity:'Common', tameType:'passive',
      specialFoods:['chitin'], baseAff:700, affPerLvl:35, foodDrain:0.25, headshot:1.0, hatchMin:90, matureMin:1800, saddleLvl:0, zones:['steppe','redwoods'], drops:[],
      tameSteps:'Put Chitin in your last hotbar slot, crouch near it without armor movement spikes, and feed when it flies down.', note:'Shoulder jetpack glider that scares away bugs and cuts item weight by 50%.' },
    { id:'dlc_cw_trop', bp:'CrystalWyvern_Character_BP_WS_C', name:'Tropical Crystal Wyvern', source:'dlc', rare:false, rarity:'Rare', tameType:'passive',
      specialFoods:['primal_crystal','crystal'], baseAff:2200, affPerLvl:110, foodDrain:0.22, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:0, zones:['steppe'], drops:['res_primalc'],
      tameSteps:'Wait for it to land (or grapple/stand on back) and passive-feed Primal Crystal (or regular Crystal at Lv 65+).', note:'Hydration speed buff near water. Drops Primal Crystal (3-8).' },
    { id:'dlc_cw_blood', bp:'CrystalWyvern_Character_BP_Blood_C', name:'Blood Crystal Wyvern', source:'dlc', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['primal_crystal','crystal'], baseAff:2400, affPerLvl:120, foodDrain:0.22, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:0, zones:['swamp'], drops:['res_primalc'],
      tameSteps:'Stand on its back or wait on the ground to feed Primal Crystal (much faster than regular Crystal).', note:'Life-steal breath attack. Drops Primal Crystal (3-8).' },
    { id:'dlc_cw_ember', bp:'CrystalWyvern_Character_BP_Ember_C', name:'Ember Crystal Wyvern', source:'dlc', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['primal_crystal','crystal'], baseAff:2400, affPerLvl:120, foodDrain:0.22, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:0, zones:['obsidian'], drops:['res_primalc'],
      tameSteps:'Feed Primal Crystal passively from behind/top while landed.', note:'Ramping fire breath damage. Drops Primal Crystal (3-8).' },
    { id:'dlc_dinopithecus', bp:'Dinopithecus_Character_BP_C', name:'Dinopithecus', source:'dlc', rare:false, rarity:'Common', tameType:'passive',
      specialFoods:['kibble_except','mutton','prime'], baseAff:1800, affPerLvl:90, foodDrain:0.22, headshot:1.0, hatchMin:240, matureMin:4200, saddleLvl:0, zones:['redwoods'], drops:[],
      tameSteps:'Kill the smaller troop members around the glowing alpha, hurt the alpha below 85% HP, then feed when it bows.', note:'Strong climbing pack mount that throws poop grenades that disable tek/shields.' },
    { id:'dlc_fjordhawk', bp:'Fjordhawk_Character_BP_C', name:'Fjordhawk', source:'dlc', rare:false, rarity:'Common', tameType:'special',
      specialFoods:['corpse'], baseAff:900, affPerLvl:45, foodDrain:0.3, headshot:1.0, hatchMin:90, matureMin:1900, saddleLvl:0, zones:['redwoods','snow','mountain'], drops:[],
      tameSteps:'Kill nearby sheep/dinos and let the Fjordhawk fly down to eat the corpses until tamed.', note:'Shoulder pet that brings your death bag straight back to your respawn point!' },
    { id:'dlc_tropeo', bp:'Tropeognathus_Character_BP_C', name:'Tropeognathus', source:'dlc', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['kibble_except','mutton','prime'], baseAff:2100, affPerLvl:105, foodDrain:0.25, headshot:1.0, hatchMin:240, matureMin:4400, saddleLvl:65, zones:['redwoods','mountain'], drops:[],
      tameSteps:'Trap it with a Chain Bola and feed Kibble/Mutton before it breaks free. Repeat until tamed.', note:'Jet-engine saddle (runs on Gasoline) with grenade launcher!' },
    { id:'dlc_rhynio', bp:'Rhynio_Character_BP_C', name:'Rhyniognatha', source:'dlc', rare:true, rarity:'Ultra-Rare', tameType:'special',
      specialFoods:['corpse'], baseAff:3000, affPerLvl:150, foodDrain:0.2, headshot:1.0, hatchMin:300, matureMin:6500, saddleLvl:90, zones:['redwoods','swamp'], drops:[],
      tameSteps:'1) Kill a male for Rhyniognatha Pheromone. 2) Lower a female under 10% HP. 3) Feed pheromone to a large tame (Bronto/Giga/Rex) so she impregnates it. 4) Feed requested cravings during gestation.', note:'Ultimate sky-battleship mount; carries Rexes/Brontos and shoots resin.' },
    { id:'dlc_shadowmane', bp:'LionfishLion_Character_BP_C', name:'Shadowmane', source:'dlc', rare:true, rarity:'Uncommon', tameType:'special',
      specialFoods:['fish_basket'], baseAff:2200, affPerLvl:110, foodDrain:0.25, headshot:1.0, hatchMin:240, matureMin:4500, saddleLvl:0, zones:['redwood_w','swamp','ab_grotto'], drops:['res_mutagel'],
      tameSteps:'Wait until daytime when it sleeps. Crouch slowly behind it (Cactus Broth/Ghillie helps) and feed filled Fish Baskets (0.5x+ fish work best).', note:'S-tier teleporter, swimmer, cloak & pack-buff mount. Drops Mutagel (5-15)!' },
    { id:'dlc_amargasaurus', bp:'Amargasaurus_Character_BP_C', name:'Amargasaurus', source:'dlc', rare:false, rarity:'Uncommon', tameType:'special',
      specialFoods:['kibble_extra','crops','mejo'], baseAff:2400, affPerLvl:120, foodDrain:0.2, headshot:1.0, hatchMin:300, matureMin:5200, saddleLvl:55, zones:['snow','mountain'], drops:[],
      tameSteps:'Use thermal armor/Calien/Fria curry, stay beside it, and hunt wild creatures together until its bar fills to let you feed it.', note:'Fires hot/cold armor-melting spikes.' },
    { id:'dlc_carcha', bp:'Carcha_Character_BP_C', name:'Carcharodontosaurus', source:'dlc', rare:true, rarity:'Ultra-Rare', tameType:'special',
      specialFoods:['corpse'], baseAff:4000, affPerLvl:200, foodDrain:0.15, headshot:1.0, hatchMin:600, matureMin:14000, saddleLvl:96, zones:['mountain','obsidian'], drops:[],
      tameSteps:'Kill high-drag-weight dinos (Rex, Yuty, Baby Rex) and drag corpses to it until trust fills, then ride it and kill wild dinos quickly.', note:'Rivals/beats Giga for clearing caves and meat runs.' },
    { id:'dlc_voidwyrm', bp:'TekWyvern_Character_BP_C', name:'Voidwyrm', source:'dlc', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['mutagel'], baseAff:2600, affPerLvl:130, foodDrain:0.2, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:0, zones:['obsidian'], drops:[],
      tameSteps:'Lower its HP below 10%, grapple/ride its back, and feed Mutagel (farmed from Shadowmanes & Alphas).', note:'Tek wyvern with stunning plasma breath.' },
    { id:'dlc_desmodus', bp:'Desmodus_Character_BP_C', name:'Desmodus', source:'dlc', rare:true, rarity:'Uncommon', tameType:'special',
      specialFoods:['blood_pack'], baseAff:1600, affPerLvl:80, foodDrain:0.25, headshot:1.0, hatchMin:180, matureMin:3800, saddleLvl:74, zones:['obsidian','ab_grotto'], drops:[],
      tameSteps:'Carry Blood Packs in your inventory and let the Desmodus grab you or a disposable tame (Moschops/Dodo) to drink blood.', note:'Can fly inside caves, turn invisible at night, and craft Sanguine Elixir (+30% tame/imprint!).' },
    { id:'dlc_noglin', bp:'BrainSlug_Character_BP_C', name:'Noglin', source:'dlc', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['corpse'], baseAff:1800, affPerLvl:90, foodDrain:0.25, headshot:1.0, hatchMin:200, matureMin:4200, saddleLvl:0, zones:['ab_grotto'], drops:[],
      tameSteps:'Sacrifice 3-5 high-level tamed dinos (or Voidwyrms/Brontos) by letting the Noglin latch onto them until tamed.', note:'Mind-controls wild dinos or players briefly.' },
    { id:'dlc_megachelon', bp:'GiantTurtle_Character_BP_C', name:'Megachelon', source:'dlc', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['fish_basket'], baseAff:2800, affPerLvl:140, foodDrain:0.2, headshot:1.0, hatchMin:300, matureMin:6500, saddleLvl:45, zones:['deep_ocean'], drops:[],
      tameSteps:'Lead a Parakeet Fish School swarm onto its belly and defend it from predators while it tames passively.', note:'Giant moving island base that generates Rare Flowers & Mushrooms.' },
    { id:'dlc_astrocetus', bp:'SpaceWhale_Character_BP_C', name:'Astrocetus', source:'dlc', rare:true, rarity:'Ultra-Rare', tameType:'ko',
      baseTorpor:4500, torporDrain:1.5, baseHp:6000, hpPerLvl:1200, headshot:1.0, baseAff:6000, affPerLvl:300, foodDrain:0.15, diet:'carnivore', kibble:'kibble_extra',
      hatchMin:300, matureMin:11000, saddleLvl:94, zones:['deep_ocean'], drops:[], note:'Knock out with Cannon shots to the head (normal tranqs do almost nothing). Tek hyperdrive saddle.' },
    { id:'dlc_astrodelphis', bp:'SpaceDolphin_Character_BP_C', name:'Astrodelphis', source:'dlc', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['element'], baseAff:1400, affPerLvl:70, foodDrain:0.25, headshot:1.0, hatchMin:180, matureMin:3800, saddleLvl:120, zones:['ocean'], drops:[],
      tameSteps:'Pet it first when prompted, then passively feed Element when it stops blinking.', note:'Space fighter jet dolphin (Starwing saddle).' },
    { id:'dlc_enforcer', bp:'Enforcer_Character_BP_C', name:'Enforcer', source:'dlc', rare:false, rarity:'Uncommon', tameType:'craft',
      specialFoods:['element'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['mountain','obsidian'], drops:['res_el_dust'],
      tameSteps:'Kill wild Enforcers to get higher-tier blueprints, then craft one at a City Terminal / Tek Replicator using Element Dust.', note:'Wall-climbing blink fighter; 4x damage vs Corrupted.' },
    { id:'dlc_scout', bp:'Scout_Character_BP_C', name:'Scout', source:'dlc', rare:false, rarity:'Uncommon', tameType:'craft',
      specialFoods:['element'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['mountain','obsidian'], drops:['res_el_dust'],
      tameSteps:'Kill wild Scouts for blueprints & Element Dust, then craft a Scout Remote at a terminal.', note:'Remote recon drone that tags dinos and repairs Meks.' },

    // --- Key Caballus Native DLC & Boss Creatures ---
    { id:'nat_rockdrake', name:'Rock Drake', source:'native', rare:true, rarity:'Rare', tameType:'egg',
      specialFoods:['venom'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:75, zones:['ab_grotto'], drops:[],
      tameSteps:'Steal a fertilized egg from the Aberration Radiation Dome (~39/49). Babies ONLY eat Nameless Venom (dropped by Titanoboa, Seeker & Basilisk!).', note:'Cloaking glider that climbs vertical walls.' },
    { id:'nat_reaper', name:'Reaper Queen', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['raw_meat'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:720, matureMin:4600, saddleLvl:0, zones:['ab_grotto'], drops:[],
      tameSteps:'Use Charge Light to drop her shield, weaken below 2000 HP, turn Charge Light OFF so she glows pink and impregnates you!', note:'Massive HP/damage tank with tail spin knockback.' },
    { id:'nat_magmasaur', name:'Magmasaur', source:'native', rare:true, rarity:'Rare', tameType:'egg',
      specialFoods:['ambergris','sulfur'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:95, zones:['obsidian'], drops:[],
      tameSteps:'Steal an egg from the Magma Cave. Babies eat Ambergris (or Sulfur; Ambergris dropped by Fire Wyvern & Deathworm!).', note:'Mobile smelting forge & #1 Metal/Stone harvester.' },
    { id:'nat_managarmr', name:'Managarmr', source:'native', rare:true, rarity:'Uncommon', tameType:'ko',
      baseTorpor:1400, torporDrain:1.0, baseHp:825, hpPerLvl:165, headshot:1.0, baseAff:2800, affPerLvl:140, foodDrain:0.15, diet:'carnivore', kibble:'kibble_extra',
      hatchMin:240, matureMin:5550, saddleLvl:66, zones:['snow'], drops:[], note:'Ice-breath dash predator. Freeze-trap with gates/nets before KO.' },
    { id:'nat_snowowl', name:'Snow Owl', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:600, torporDrain:0.5, baseHp:325, hpPerLvl:65, headshot:1.0, baseAff:1800, affPerLvl:90, foodDrain:0.18, diet:'carnivore', kibble:'kibble_sup',
      hatchMin:180, matureMin:3200, saddleLvl:61, zones:['snow'], drops:[], note:'Healing freeze, thermal vision, and drops Owl Pellets (for Gachas).' },
    { id:'nat_velonasaur', name:'Velonasaur', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:550, torporDrain:0.4, baseHp:440, hpPerLvl:88, headshot:1.0, baseAff:1600, affPerLvl:80, foodDrain:0.18, diet:'carnivore', kibble:'kibble_reg',
      hatchMin:150, matureMin:2800, saddleLvl:27, zones:['redwoods','desert'], drops:[], note:'Living machine-gun turret dino.' },
    { id:'nat_gacha', name:'Gacha', source:'native', rare:true, rarity:'Uncommon', tameType:'passive',
      specialFoods:['owl_pellet','stone'], baseAff:1400, affPerLvl:70, foodDrain:0.2, headshot:1.0, hatchMin:300, matureMin:7000, saddleLvl:38, zones:['ab_grotto','redwoods'], drops:[],
      tameSteps:'Drop Snow Owl Pellets or Stone in front of it so it sits down and eats.', note:'Produces Gems, Black Pearls, Element Dust, Sap, & loot crystals!' },
    { id:'nat_gasbags', name:'Gasbags', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:1400, torporDrain:0.2, baseHp:1200, hpPerLvl:240, headshot:1.0, baseAff:2200, affPerLvl:110, foodDrain:0.15, diet:'herbivore', kibble:'kibble_sup',
      hatchMin:200, matureMin:4000, saddleLvl:43, zones:['desert','grassland'], drops:['res_gas'], note:'Massive flying cargo hauler. Drops Congealed & Condensed Gas!' },
    { id:'nat_bloodstalker', name:'Bloodstalker', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['blood_pack'], baseAff:2000, affPerLvl:100, foodDrain:0.3, headshot:1.0, hatchMin:150, matureMin:2800, saddleLvl:0, zones:['redwoods','ab_grotto'], drops:[],
      tameSteps:'Carry lots of Blood Packs and let it reel you in from the trees.', note:'Spider-Man web-swinging mount.' },
    { id:'nat_ferox', name:'Ferox', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:['element'], baseAff:1200, affPerLvl:60, foodDrain:0.25, headshot:1.0, hatchMin:240, matureMin:5000, saddleLvl:0, zones:['snow','ab_grotto'], drops:[],
      tameSteps:'Feed Element passively to the small Ferox; run away while it transforms, then repeat.', note:'Cute shoulder pet that hulks out on Element.' },
    { id:'nat_griffin', name:'Griffin', source:'native', rare:true, rarity:'Uncommon', tameType:'ko',
      baseTorpor:1500, torporDrain:0.75, baseHp:950, hpPerLvl:190, headshot:1.0, baseAff:3200, affPerLvl:160, foodDrain:0.25, diet:'carnivore', kibble:'kibble_extra',
      hatchMin:0, matureMin:0, saddleLvl:0, zones:['mountain'], drops:[], note:'Dive-bomb speed flyer; lets you shoot weapons while riding.' },
    { id:'nat_deino', name:'Deinonychus', source:'native', rare:false, rarity:'Uncommon', tameType:'egg',
      specialFoods:['raw_meat'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:300, matureMin:2200, saddleLvl:32, zones:['grassland','redwoods'], drops:[],
      tameSteps:'Steal fertilized eggs from nests in forested cliffs.', note:'Boss-melter with stacking bleed damage.' },
    { id:'nat_firewyvern', name:'Fire Wyvern', source:'native', rare:true, rarity:'Rare', tameType:'egg',
      specialFoods:['ambergris'], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:300, matureMin:5550, saddleLvl:0, zones:['obsidian'], drops:['res_ambergris'],
      tameSteps:'Steal eggs from the volcanic Wyvern Cave. Also drops bonus Ambergris (3-8)!', note:'Classic apex fire wyvern.' },
    { id:'nat_deathworm', name:'Deathworm', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:[], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['desert'], drops:['res_ambergris','res_blackpearl','res_orgpoly'],
      tameSteps:'Untameable boss-like mob. Hunt for Deathworm Horns, Black Pearls, Polymer, and bonus Ambergris (3-8)!', note:'Found under the sands of Black Wideness.' },
    { id:'nat_phoenix', name:'Phoenix', source:'native', rare:true, rarity:'Ultra-Rare', tameType:'special',
      specialFoods:['sulfur'], baseAff:2500, affPerLvl:125, foodDrain:0.2, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['desert'], drops:[],
      tameSteps:'Only spawns during Superheat. Hit with fire/Flamethrower/Fire Wyvern breath to tame.', note:'Smelts ore inside inventory & poops Silica Pearls!' },
    { id:'nat_basilisk', name:'Basilisk', source:'native', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['egg_magma'], baseAff:2800, affPerLvl:140, foodDrain:0.2, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:85, zones:['ab_grotto','obsidian'], drops:['res_venom'],
      tameSteps:'Drop fertilized Rock Drake / Magmasaur / Voidwyrm eggs near it while hidden. Drops bonus Nameless Venom (3-6)!', note:'Massive burrowing serpent with poison spit.' },
    { id:'nat_seeker', name:'Seeker', source:'native', rare:false, rarity:'Uncommon', tameType:'special',
      specialFoods:[], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['ab_grotto'], drops:['res_venom'],
      tameSteps:'Untameable. Hunt in Aberration Glow Grotto for bonus Nameless Venom (2-4).', note:'Spawns where Charge Light is active.' },
    { id:'nat_boa', name:'Titanoboa', source:'native', rare:false, rarity:'Common', tameType:'passive',
      specialFoods:['egg_magma'], baseAff:1200, affPerLvl:60, foodDrain:0.2, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['swamp','obsidian'], drops:['res_venom'],
      tameSteps:'Drop fertilized eggs near it from above while staying undetected. Drops bonus Nameless Venom (1-3)!', note:'Great source of Nameless Venom on Caballus.' },
    { id:'nat_alphas', name:'Alpha Rex / Carno / Raptor', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:[], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['mountain','obsidian','grassland'], drops:['res_mutagel','res_mutagen'],
      tameSteps:'Untameable apex bosses. Kill for huge XP, high-tier gear, and bonus Mutagel (10-50) + Mutagen (1-5)!', note:'Primary Mutagel & Mutagen farm on land.' },
    { id:'nat_alpha_sea', name:'Alpha Mosa / Tuso', source:'native', rare:true, rarity:'Rare', tameType:'special',
      specialFoods:[], baseAff:0, affPerLvl:0, foodDrain:0, headshot:1.0, hatchMin:0, matureMin:0, saddleLvl:0, zones:['deep_ocean'], drops:['res_mutagel','res_mutagen','res_blackpearl'],
      tameSteps:'Untameable ocean bosses. Kill for Black Pearls + bonus Mutagel (25-50) & Mutagen (2-5)!', note:'Best deep-sea Mutagen & Black Pearl farm.' },

    // --- Essential Core ARK Tames & Harvesters ---
    { id:'core_rex', name:'Rex', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:1550, torporDrain:0.75, baseHp:1100, hpPerLvl:220, headshot:1.0, baseAff:3450, affPerLvl:172.5, foodDrain:0.18, diet:'carnivore', kibble:'kibble_except',
      hatchMin:300, matureMin:5550, saddleLvl:74, zones:['grassland','mountain','obsidian'], drops:[], note:'Classic boss army fighter.' },
    { id:'core_giga', name:'Giganotosaurus', source:'native', rare:true, rarity:'Ultra-Rare', tameType:'ko',
      baseTorpor:10000, torporDrain:25.0, baseHp:80000, hpPerLvl:40, headshot:1.0, baseAff:12400, affPerLvl:620, foodDrain:0.16, diet:'carnivore', kibble:'kibble_except',
      hatchMin:3000, matureMin:14400, saddleLvl:96, zones:['mountain','obsidian'], drops:[], note:'Bring 300-600+ Narcotics! Torpor drains brutally fast.' },
    { id:'core_argy', name:'Argentavis', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:600, torporDrain:0.15, baseHp:365, hpPerLvl:73, headshot:3.0, baseAff:2000, affPerLvl:100, foodDrain:0.19, diet:'carnivore', kibble:'kibble_sup',
      hatchMin:175, matureMin:3270, saddleLvl:62, zones:['mountain'], drops:[], note:'3x headshot multiplier! Mobile smithy & 50% weight reduction on Metal/Obsidian/Crystal.' },
    { id:'core_anky', name:'Ankylosaurus', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:420, torporDrain:0.1, baseHp:700, hpPerLvl:140, headshot:1.0, baseAff:2200, affPerLvl:110, foodDrain:0.17, diet:'herbivore', kibble:'kibble_reg',
      hatchMin:155, matureMin:2920, saddleLvl:36, zones:['mountain','obsidian'], drops:[], note:'#1 early/mid Metal, Crystal, Flint & Obsidian harvester.' },
    { id:'core_doed', name:'Doedicurus', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:800, torporDrain:0.1, baseHp:850, hpPerLvl:170, headshot:1.0, baseAff:2000, affPerLvl:100, foodDrain:0.17, diet:'herbivore', kibble:'kibble_reg',
      hatchMin:300, matureMin:3480, saddleLvl:34, zones:['grassland','redwoods'], drops:[], note:'#1 Stone harvester (rolls automatically when carrying low weight).' },
    { id:'core_beaver', name:'Castoroides (Beaver)', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:350, torporDrain:0.5, baseHp:450, hpPerLvl:90, headshot:1.0, baseAff:2000, affPerLvl:100, foodDrain:0.18, diet:'herbivore', kibble:'kibble_reg',
      hatchMin:110, matureMin:3680, saddleLvl:61, zones:['redwood_w'], drops:[], note:'Auto-harvests Wood & acts as mobile smithy.' },
    { id:'core_theri', name:'Therizinosaur', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:925, torporDrain:1.2, baseHp:870, hpPerLvl:174, headshot:1.0, baseAff:3200, affPerLvl:160, foodDrain:0.18, diet:'herbivore', kibble:'kibble_except',
      hatchMin:120, matureMin:6940, saddleLvl:69, zones:['grassland','redwoods'], drops:['res_fungal'], note:'Top Wood/Fiber/Berry harvester & Dragon boss killer! Drops bonus Fungal Wood (40-100).' },
    { id:'core_thyla', name:'Thylacoleo', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:700, torporDrain:0.25, baseHp:700, hpPerLvl:140, headshot:1.0, baseAff:2200, affPerLvl:110, foodDrain:0.22, diet:'carnivore', kibble:'kibble_except',
      hatchMin:240, matureMin:2920, saddleLvl:51, zones:['redwoods'], drops:['res_fungal'], note:'Best caving/bleed mount in ARK. Drops bonus Fungal Wood (30-75).' },
    { id:'core_bary', name:'Baryonyx', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:400, torporDrain:0.1, baseHp:440, hpPerLvl:88, headshot:1.0, baseAff:2000, affPerLvl:100, foodDrain:0.18, diet:'piscivore', kibble:'kibble_reg',
      hatchMin:120, matureMin:2780, saddleLvl:49, zones:['swamp','redwood_w'], drops:[], note:'King of water caves with stun tail-spin. Only eats fish!' },
    { id:'core_yuty', name:'Yutyrannus', source:'native', rare:true, rarity:'Uncommon', tameType:'ko',
      baseTorpor:1550, torporDrain:0.65, baseHp:1100, hpPerLvl:220, headshot:1.0, baseAff:3450, affPerLvl:172.5, foodDrain:0.18, diet:'carnivore', kibble:'kibble_extra',
      hatchMin:300, matureMin:11100, saddleLvl:80, zones:['snow'], drops:[], note:'Essential boss courage-roar buffer (+25% dmg / +20% defense).' },
    { id:'core_basilo', name:'Basilosaurus', source:'native', rare:false, rarity:'Uncommon', tameType:'passive',
      specialFoods:['kibble_except','mutton','prime','raw_meat'], baseAff:2500, affPerLvl:125, foodDrain:0.22, headshot:1.0, hatchMin:475, matureMin:5550, saddleLvl:60, zones:['ocean'], drops:['res_oil'],
      tameSteps:'Passive-feed while it swims near the ocean surface (ignore the mantas or kill them first).', note:'Immune to jellyfish shock & tuso grab; passively generates Oil!' },
    { id:'core_angler', name:'Anglerfish', source:'native', rare:false, rarity:'Uncommon', tameType:'ko',
      baseTorpor:900, torporDrain:0.25, baseHp:450, hpPerLvl:90, headshot:1.0, baseAff:1600, affPerLvl:80, foodDrain:0.2, diet:'carnivore', kibble:'kibble_reg',
      hatchMin:300, matureMin:2200, saddleLvl:0, zones:['deep_ocean'], drops:[], note:'#1 Silica Pearl harvester in the entire game.' },
    { id:'core_tuso', name:'Tusoteuthis', source:'native', rare:true, rarity:'Rare', tameType:'passive',
      specialFoods:['res_blackpearl_food'], baseAff:3200, affPerLvl:160, foodDrain:0.25, headshot:1.0, hatchMin:300, matureMin:6200, saddleLvl:91, zones:['deep_ocean'], drops:['res_blackpearl'],
      tameSteps:'Let it grab a high-HP tame (Turtle/Basilo), then swim to its beak and feed Black Pearls (50 per feed).', note:'Apex deep-sea monster with huge reach & heal.' },
    { id:'core_pt', name:'Pteranodon', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:120, torporDrain:0.1, baseHp:210, hpPerLvl:42, headshot:3.0, baseAff:1200, affPerLvl:60, foodDrain:0.22, diet:'carnivore', kibble:'kibble_reg',
      hatchMin:100, matureMin:2220, saddleLvl:38, zones:['steppe','grassland'], drops:[], note:'Bola + 1-2 Tranq Arrows to the head (3x headshot!). Fast starter flyer.' },
    { id:'core_equus', name:'Equus / Unicorn', source:'native', rare:false, rarity:'Common', tameType:'passive',
      specialFoods:['kibble_simple','crops','mejo'], baseAff:1100, affPerLvl:55, foodDrain:0.2, headshot:1.0, hatchMin:475, matureMin:3480, saddleLvl:20, zones:['grassland','steppe'], drops:[],
      tameSteps:'Put Carrots/Kibble in last slot, mount it, and press E whenever it bucks.', note:'Caballus star mount — mobile mortar & pestle + KO kick!' },
    { id:'core_spino', name:'Spinosaur', source:'native', rare:true, rarity:'Uncommon', tameType:'ko',
      baseTorpor:850, torporDrain:1.5, baseHp:700, hpPerLvl:140, headshot:1.0, baseAff:3200, affPerLvl:160, foodDrain:0.18, diet:'piscivore', kibble:'kibble_except',
      hatchMin:230, matureMin:4270, saddleLvl:71, zones:['redwood_w','swamp'], drops:[], note:'Huge hydration speed/damage buff in water. Prefers Prime Fish.' },
    { id:'core_megatherium', name:'Megatherium', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:1000, torporDrain:0.15, baseHp:740, hpPerLvl:148, headshot:1.0, baseAff:2500, affPerLvl:125, foodDrain:0.18, diet:'omnivore', kibble:'kibble_sup',
      hatchMin:295, matureMin:5550, saddleLvl:52, zones:['redwoods','snow'], drops:[], note:'Huge bug-killer buff; #1 Chitin/Keratin farmer & Broodmother boss killer.' },
    { id:'core_golem', name:'Rock Elemental', source:'native', rare:true, rarity:'Rare', tameType:'ko',
      baseTorpor:5000, torporDrain:1.0, baseHp:25000, hpPerLvl:1200, headshot:1.0, baseAff:4000, affPerLvl:200, foodDrain:0.15, diet:'golem', kibble:'kibble_extra',
      hatchMin:0, matureMin:0, saddleLvl:70, zones:['desert'], drops:['res_sulfur','res_obsidian','res_metal'], note:'Knock out with Cannon/Rocket shots to the head; eats Sulfur!' },
    { id:'core_quetzal', name:'Quetzal', source:'native', rare:true, rarity:'Ultra-Rare', tameType:'ko',
      baseTorpor:1850, torporDrain:0.8, baseHp:1200, hpPerLvl:240, headshot:3.0, baseAff:4000, affPerLvl:200, foodDrain:0.15, diet:'carnivore', kibble:'kibble_except',
      hatchMin:1000, matureMin:11100, saddleLvl:76, zones:['mountain','grassland'], drops:[], note:'3x headshot! Flying platform base; trap or net-gun it first.' },
    { id:'core_trike', name:'Triceratops', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:250, torporDrain:0.1, baseHp:375, hpPerLvl:75, headshot:0.15, baseAff:2000, affPerLvl:100, foodDrain:0.17, diet:'herbivore', kibble:'kibble_simple',
      hatchMin:150, matureMin:2780, saddleLvl:16, zones:['grassland','steppe'], drops:[], note:'Heavy armor on head (avoid headshots!). Great starter berry farmer.' },
    { id:'core_stego', name:'Stegosaurus', source:'native', rare:false, rarity:'Common', tameType:'ko',
      baseTorpor:500, torporDrain:0.1, baseHp:650, hpPerLvl:130, headshot:1.0, baseAff:2000, affPerLvl:100, foodDrain:0.17, diet:'herbivore', kibble:'kibble_reg',
      hatchMin:165, matureMin:3080, saddleLvl:26, zones:['grassland'], drops:[], note:'Best berry/thatch collector early game + anti-dismount plates.' }
  ];

  FOODS['res_blackpearl_food'] = { name: 'Black Pearls (x50/feed)', aff: 450, food: 80, resId: 'res_blackpearl', img: 'https://ark.wiki.gg/images/thumb/Black_Pearl.png/64px-Black_Pearl.png' };
  FOODS['venom'] = { name: 'Nameless Venom (Baby)', aff: 300, food: 100, resId: 'res_venom', img: 'https://ark.wiki.gg/images/thumb/Nameless_Venom.png/64px-Nameless_Venom.png' };
  FOODS['ambergris'] = { name: 'Ambergris (Baby)', aff: 300, food: 100, resId: 'res_ambergris', img: 'https://ark.wiki.gg/images/thumb/Ambergris.png/64px-Ambergris.png' };

  // Giant searchable Resource Codex
  const RESOURCES = [
    { id:'res_metal', name:'Metal', category:'map', zones:['mountain','obsidian','redwoods'], harvesters:['nat_magmasaur','core_anky'], dropCreatures:['core_golem'], usedToTame:[],
      whereToGet:'Rich gold/silver veins on Central / Griffin Mountains, Obsidian Island, and caves.', tip:'Use an Anky carried by an Argentavis (50% weight reduction) or a Magmasaur.' },
    { id:'res_crystal', name:'Crystal', category:'map', zones:['mountain','snow','ab_grotto'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:[], usedToTame:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'],
      whereToGet:'Mountain peaks, Snow ridges, and Aberration glowing caverns.', tip:'Also usable to tame Crystal Wyverns if you lack Primal Crystal.' },
    { id:'res_obsidian', name:'Obsidian', category:'map', zones:['obsidian','mountain'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:['core_golem'], usedToTame:[],
      whereToGet:'Obsidian Island (NE), volcanic slopes, and high mountain peaks.', tip:'Pair with Cementing Paste for hard Polymer.' },
    { id:'res_oil', name:'Oil', category:'map', zones:['snow','deep_ocean','ocean'], harvesters:['core_anky','core_basilo'], dropCreatures:['core_basilo'], usedToTame:[],
      whereToGet:'Northern Snow shoreline rocks, underwater oil seeps, and tamed Basilosaurus inventory.', tip:'Tame a Basilosaurus for effortless passive Oil generation.' },
    { id:'res_silica', name:'Silica Pearls', category:'map', zones:['ocean','redwood_w','snow'], harvesters:['core_angler'], dropCreatures:[], usedToTame:[],
      whereToGet:'Ocean floor clams, shallow cold northern water, and riverbeds.', tip:'An Anglerfish harvests massive amounts in minutes.' },
    { id:'res_blackpearl', name:'Black Pearls', category:'map', zones:['deep_ocean','ab_grotto'], harvesters:['nat_gacha'], dropCreatures:['nat_alpha_sea','nat_deathworm','core_tuso'], usedToTame:['core_tuso'],
      whereToGet:'Deep ocean trenches, Eye of Shell underwater cave, Alpha Mosa/Tuso, Deathworms, and Gachas.', tip:'Needed in bulk (50/feed) to tame Tusoteuthis.' },
    { id:'res_gems', name:'Green / Blue / Red Gems', category:'map', zones:['ab_grotto'], harvesters:['core_anky','nat_gacha'], dropCreatures:[], usedToTame:[],
      whereToGet:'Underground Aberration domes (entrance near 64.4 / 44.0) or Gacha crystals.', tip:'Use Gas Collector/Gasbags + Gems for Hazard Suits and Gliders.' },
    { id:'res_element', name:'Element Ore / Shards', category:'map', zones:['ab_grotto','obsidian'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:[], usedToTame:['dlc_astrodelphis','nat_ferox'],
      whereToGet:'Endgame Aberration caverns, Magma Cave, and boss fights.', tip:'Also required to tame Astrodelphis & transform Ferox.' },
    { id:'res_el_dust', name:'Element Dust', category:'drop', zones:['mountain','obsidian','ab_grotto'], harvesters:['nat_gacha'], dropCreatures:['dlc_enforcer','dlc_scout'], usedToTame:[],
      whereToGet:'Kill wild Enforcers/Scouts in Mountains & Obsidian Island, Tek dinos, or farm from Gachas.', tip:'1000 Dust crafts 1 unstable Element.' },
    { id:'res_sulfur', name:'Sulfur', category:'map', zones:['desert','obsidian'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:['core_golem'], usedToTame:['core_golem','nat_phoenix','nat_magmasaur'],
      whereToGet:'Yellow rocky deposits across Black Wideness desert and Obsidian Island.', tip:'Primary food for taming Rock Elementals & feeding Phoenix.' },
    { id:'res_silk', name:'Silk', category:'map', zones:['desert','steppe'], harvesters:['core_theri'], dropCreatures:[], usedToTame:[],
      whereToGet:'Purple flowers in the Desert / Steppe biomes and Lymantria moths.', tip:'Whip or Therizinosaur gathers Silk fast.' },
    { id:'res_orgpoly', name:'Organic Polymer', category:'drop', zones:['snow','swamp','desert'], harvesters:['core_bary','core_argy'], dropCreatures:['nat_deathworm'], usedToTame:[],
      whereToGet:'Kairuku penguins (Snow), Hesperornis, Mantis & Deathworms (Desert).', tip:'With Ultra Stacks, Polymer stacks higher and weighs less.' },
    { id:'res_chitin', name:'Chitin / Keratin', category:'drop', zones:['swamp','redwoods','desert'], harvesters:['core_megatherium'], dropCreatures:[], usedToTame:['dlc_sinomacrops'],
      whereToGet:'Bugs, Scorpions, Mantis, and Trilobites (huge yield with Megatherium).', tip:'Keep in your last hotbar slot to passively tame Sinomacrops.' },
    { id:'res_honey', name:'Giant Bee Honey', category:'map', zones:['redwoods'], harvesters:['core_argy'], dropCreatures:[], usedToTame:['dlc_andrewsarchus'],
      whereToGet:'Giant Beehives on Redwood tree trunks & cliff walls (use Ghillie + Bug Repellent).', tip:'Essential to tame Andrewsarchus and craft Extraordinary/Exceptional Kibble.' },
    { id:'res_rareflower', name:'Rare Flower', category:'map', zones:['swamp','snow'], harvesters:['core_stego','core_theri','dlc_megachelon'], dropCreatures:[], usedToTame:[],
      whereToGet:'Swamp cattails, mountain red bushes, Beaver dams, and Megachelon back.', tip:'Used in kibble and lure recipes.' },
    { id:'res_rareshroom', name:'Rare Mushroom', category:'map', zones:['swamp','redwoods','ab_grotto'], harvesters:['core_stego','core_theri','dlc_megachelon'], dropCreatures:[], usedToTame:[],
      whereToGet:'Swamp trees, crystal nodes, Aberration mushrooms, and Megachelon back.', tip:'Used in Superior/Exceptional kibble and Mindwipe.' },
    { id:'res_bloodpack', name:'Blood Pack', category:'craft', zones:['grassland','obsidian','ab_grotto'], harvesters:[], dropCreatures:[], usedToTame:['dlc_desmodus','nat_bloodstalker'],
      whereToGet:'Crafted using a Blood Extraction Syringe on yourself (press Attack).', tip:'Bring 40-100+ packs when taming Desmodus or Bloodstalkers.' },
    { id:'res_biotoxin', name:'Bio Toxin', category:'drop', zones:['ocean','deep_ocean'], harvesters:['core_basilo'], dropCreatures:[], usedToTame:[],
      whereToGet:'Kill Cnidaria jellyfish in the ocean (best with a shock-immune Basilosaurus!).', tip:'2x stronger than Narcotic (80 torpor vs 40) for knocking out/keeping Giga asleep.' },
    { id:'res_kibble', name:'Kibble (All Tiers)', category:'craft', zones:['grassland'], harvesters:[], dropCreatures:[], usedToTame:['core_rex','core_giga','core_argy','nat_managarmr','nat_griffin','nat_yuty'],
      whereToGet:'Craft in S+ Industrial Cooker using fertilized eggs, crops, jerky, honey, and fiber.', tip:'Saves huge time and gives near-100% taming effectiveness (+50% bonus levels).' },
    // --- Custom Added Game.ini Drop Resources ---
    { id:'res_mutagel', name:'Mutagel (Custom Drop)', category:'drop', zones:['redwood_w','swamp','ab_grotto','mountain','deep_ocean'], harvesters:[],
      dropCreatures:['dlc_shadowmane','nat_alphas','nat_alpha_sea'], usedToTame:['dlc_voidwyrm'],
      whereToGet:'CUSTOM SERVER DROP: Shadowmanes (5-15), Alpha Raptor (10-25), Alpha Carno (15-30), Alpha Rex/Mosa/Tuso (25-50).',
      tip:'Primary food required to tame Voidwyrms!' },
    { id:'res_mutagen', name:'Mutagen (Custom Drop)', category:'drop', zones:['mountain','obsidian','deep_ocean'], harvesters:[],
      dropCreatures:['nat_alphas','nat_alpha_sea'], usedToTame:[],
      whereToGet:'CUSTOM SERVER DROP: Alpha Carno (1-2), Alpha Rex (2-5), Alpha Mosa (2-5), Alpha Tuso (2-5).',
      tip:'Permanently boosts your best dinos (+20 base stat levels).' },
    { id:'res_venom', name:'Nameless Venom (Custom Drop)', category:'drop', zones:['ab_grotto','swamp','obsidian'], harvesters:[],
      dropCreatures:['nat_boa','nat_seeker','nat_basilisk'], usedToTame:['nat_rockdrake'],
      whereToGet:'CUSTOM SERVER DROP: Titanoboa (1-3), Seeker (2-4), Basilisk (3-6).',
      tip:'Required to feed and raise baby Rock Drakes!' },
    { id:'res_gas', name:'Congealed & Condensed Gas (Custom Drop)', category:'drop', zones:['desert','grassland'], harvesters:[],
      dropCreatures:['nat_gasbags'], usedToTame:[],
      whereToGet:'CUSTOM SERVER DROP: Gasbags drop 15-35 Congealed Gas Ball + 10-25 Condensed Gas.',
      tip:'Used for Hazard Suits, Cryofridges, Gas Mask & Extinction gear.' },
    { id:'res_fungal', name:'Fungal Wood (Custom Drop)', category:'drop', zones:['redwoods','grassland'], harvesters:[],
      dropCreatures:['core_thyla','core_theri'], usedToTame:[],
      whereToGet:'CUSTOM SERVER DROP: Thylacoleo (30-75) and Therizinosaur (40-100).',
      tip:'Used in Aberration saddles, Zipline & Climbing Picks.' },
    { id:'res_primalc', name:'Primal Crystal (Custom Drop)', category:'drop', zones:['steppe','swamp','obsidian'], harvesters:[],
      dropCreatures:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'], usedToTame:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'],
      whereToGet:'CUSTOM SERVER DROP: Crystal Wyvern (3-8) and Alpha Crystal Wyvern (15-30).',
      tip:'Far faster than regular Crystal for taming & raising Crystal Wyverns.' },
    { id:'res_ambergris', name:'Ambergris (Custom Drop)', category:'drop', zones:['obsidian','desert'], harvesters:[],
      dropCreatures:['nat_firewyvern','nat_deathworm'], usedToTame:['nat_magmasaur'],
      whereToGet:'Caballus glowing cave nodes + CUSTOM SERVER DROP: Fire Wyvern (3-8) & Deathworm (3-8).',
      tip:'Essential for raising baby Magmasaurs!' }
  ];

  function formatDuration(sec) {
    if (!isFinite(sec) || sec <= 0) return 'Instant';
    sec = Math.round(sec);
    const h = Math.floor(sec / 3600);
    const m = Math.floor((sec % 3600) / 60);
    const s = sec % 60;
    if (h > 0) return h + 'h ' + m + 'm';
    if (m > 0) return m + 'm ' + (s > 0 && m < 10 ? s + 's' : '');
    return s + 's';
  }

  function calcKO(creature, level, weaponDmgPct) {
    if (creature.tameType !== 'ko') return null;
    const mult = (weaponDmgPct || 100) / 100;
    const lvlSteps = Math.max(0, (level || 150) - 1);
    const torpor = Math.round(creature.baseTorpor * (1 + 0.06 * lvlSteps));
    const estHp = Math.round(creature.baseHp + creature.hpPerLvl * lvlSteps * 0.2);
    const isAquatic = creature.zones.every(z => z === 'ocean' || z === 'deep_ocean');
    const weapons = WEAPONS.filter(w => !isAquatic || w.underwater).map(w => {
      const dmg = w.damage * mult;
      const torp = w.torpor * mult;
      const bodyShots = Math.ceil(torpor / torp);
      const bodyDmg = bodyShots * dmg;
      const hsMult = creature.headshot || 1.0;
      const hsShots = hsMult !== 1.0 ? Math.ceil(torpor / (torp * hsMult)) : bodyShots;
      const hsDmg = hsShots * dmg * hsMult;
      const killRisk = bodyDmg >= estHp * 0.9;
      return {
        id: w.id, name: w.name, ammo: w.ammo, img: w.img || '', ammoImg: w.ammoImg || '',
        bodyShots, headShots: hsShots, hsMult,
        koSec: Math.round(bodyShots * w.fireSec),
        killRisk, killPct: Math.min(100, Math.round((bodyDmg / Math.max(1, estHp)) * 100))
      };
    });
    return { torpor, estHp, torporDrain: creature.torporDrain || 0.2, weapons };
  }

  function calcTame(creature, level, rates) {
    const tameMult = Math.max(0.1, parseFloat((rates && rates.TamingSpeedMultiplier) || 4.0));
    const foodDrainMult = Math.max(0.1, parseFloat((rates && rates.DinoCharacterFoodDrainMultiplier) || 1.0));
    const lvl = Math.max(1, level || 150);
    const foods = getFoodsForCreature(creature);
    if (!foods.length || creature.tameType === 'craft' || creature.tameType === 'egg' || creature.baseAff <= 0) {
      return [];
    }
    const reqAff = creature.baseAff + creature.affPerLvl * lvl;
    const fDrain = (creature.foodDrain || 0.2) * foodDrainMult;
    const torpor = creature.tameType === 'ko' ? Math.round(creature.baseTorpor * (1 + 0.06 * (lvl - 1))) : 0;
    const tDrain = creature.torporDrain || 0.2;

    return foods.map(fKey => {
      const f = FOODS[fKey];
      if (!f) return null;
      const effAff = f.aff * tameMult;
      const qty = Math.max(1, Math.ceil(reqAff / effAff));
      const totalFood = qty * f.food;
      const timeSec = Math.round(totalFood / Math.max(0.02, fDrain));
      let narcotics = 0, narcoberries = 0, biotoxin = 0;
      if (creature.tameType === 'ko') {
        const lostTorpor = Math.max(0, tDrain * timeSec - torpor * 0.8);
        narcotics = Math.ceil(lostTorpor / NARCS.narcotic.torpor);
        narcoberries = Math.ceil(lostTorpor / NARCS.narcoberry.torpor);
        biotoxin = Math.ceil(lostTorpor / NARCS.biotoxin.torpor);
      }
      return {
        key: fKey, name: f.name, resId: f.resId, img: f.img || '', qty, timeSec,
        timeStr: formatDuration(timeSec), narcotics, narcoberries, biotoxin,
        bonusLvls: Math.floor(lvl * (fKey.startsWith('kibble') || fKey === 'primal_crystal' || fKey === 'mutagel' || fKey === 'honey' || fKey === 'mutton' ? 0.49 : 0.38))
      };
    }).filter(Boolean);
  }

  function calcBreeding(creature, rates) {
    const hatchMult = Math.max(0.1, parseFloat((rates && rates.EggHatchSpeedMultiplier) || 8.0));
    const matureMult = Math.max(0.1, parseFloat((rates && rates.BabyMatureSpeedMultiplier) || 8.0));
    return {
      hatchStr: creature.hatchMin > 0 ? formatDuration((creature.hatchMin * 60) / hatchMult) : 'N/A',
      matureStr: creature.matureMin > 0 ? formatDuration((creature.matureMin * 60) / matureMult) : 'N/A'
    };
  }

  function getCreatureById(id) { return CREATURES.find(c => c.id === id) || null; }
  function getCreatureByBp(bp) { return CREATURES.find(c => c.bp === bp) || null; }
  function getResourceById(id) { return RESOURCES.find(r => r.id === id) || null; }

  const IMAGES = {
    'core_angler': 'https://ark.wiki.gg/images/thumb/Anglerfish.png/128px-Anglerfish.png',
    'core_anky': 'https://ark.wiki.gg/images/thumb/Ankylosaurus.png/128px-Ankylosaurus.png',
    'core_argy': 'https://ark.wiki.gg/images/thumb/Argentavis.png/128px-Argentavis.png',
    'core_bary': 'https://ark.wiki.gg/images/thumb/Baryonyx.png/128px-Baryonyx.png',
    'core_basilo': 'https://ark.wiki.gg/images/thumb/Basilosaurus.png/128px-Basilosaurus.png',
    'core_beaver': 'https://ark.wiki.gg/images/thumb/Giant_Beaver.png/128px-Giant_Beaver.png',
    'core_doed': 'https://ark.wiki.gg/images/thumb/Doedicurus.png/128px-Doedicurus.png',
    'core_equus': 'https://ark.wiki.gg/images/thumb/Equus.png/128px-Equus.png',
    'core_giga': 'https://ark.wiki.gg/images/thumb/Giganotosaurus.png/128px-Giganotosaurus.png',
    'core_golem': 'https://ark.wiki.gg/images/thumb/Rock_Elemental.png/128px-Rock_Elemental.png',
    'core_megatherium': 'https://ark.wiki.gg/images/thumb/Megatherium.png/128px-Megatherium.png',
    'core_pt': 'https://ark.wiki.gg/images/thumb/Pteranodon.png/128px-Pteranodon.png',
    'core_quetzal': 'https://ark.wiki.gg/images/thumb/Quetzal.png/128px-Quetzal.png',
    'core_rex': 'https://ark.wiki.gg/images/thumb/Rex.png/128px-Rex.png',
    'core_spino': 'https://ark.wiki.gg/images/thumb/Spino.png/128px-Spino.png',
    'core_stego': 'https://ark.wiki.gg/images/thumb/Stegosaurus.png/128px-Stegosaurus.png',
    'core_theri': 'https://ark.wiki.gg/images/thumb/Therizinosaur.png/128px-Therizinosaur.png',
    'core_thyla': 'https://ark.wiki.gg/images/thumb/Thylacoleo.png/128px-Thylacoleo.png',
    'core_trike': 'https://ark.wiki.gg/images/thumb/Trike.png/128px-Trike.png',
    'core_tuso': 'https://ark.wiki.gg/images/thumb/Tusoteuthis.png/128px-Tusoteuthis.png',
    'core_yuty': 'https://ark.wiki.gg/images/thumb/Yutyrannus.png/128px-Yutyrannus.png',
    'dlc_amargasaurus': 'https://ark.wiki.gg/images/thumb/Amargasaurus.png/128px-Amargasaurus.png',
    'dlc_andrewsarchus': 'https://ark.wiki.gg/images/thumb/Andrewsarchus.png/128px-Andrewsarchus.png',
    'dlc_astrocetus': 'https://ark.wiki.gg/images/thumb/Astrocetus.png/128px-Astrocetus.png',
    'dlc_astrodelphis': 'https://ark.wiki.gg/images/thumb/Astrodelphis.png/128px-Astrodelphis.png',
    'dlc_carcha': 'https://ark.wiki.gg/images/thumb/Carcharodontosaurus.png/128px-Carcharodontosaurus.png',
    'dlc_cw_blood': 'https://ark.wiki.gg/images/thumb/Blood_Crystal_Wyvern.png/128px-Blood_Crystal_Wyvern.png',
    'dlc_cw_ember': 'https://ark.wiki.gg/images/thumb/Ember_Crystal_Wyvern.png/128px-Ember_Crystal_Wyvern.png',
    'dlc_cw_trop': 'https://ark.wiki.gg/images/thumb/Tropical_Crystal_Wyvern.png/128px-Tropical_Crystal_Wyvern.png',
    'dlc_desmodus': 'https://ark.wiki.gg/images/thumb/Desmodus.png/128px-Desmodus.png',
    'dlc_dinopithecus': 'https://ark.wiki.gg/images/thumb/Dinopithecus.png/128px-Dinopithecus.png',
    'dlc_enforcer': 'https://ark.wiki.gg/images/thumb/Enforcer.png/128px-Enforcer.png',
    'dlc_fjordhawk': 'https://ark.wiki.gg/images/thumb/Fjordhawk.png/128px-Fjordhawk.png',
    'dlc_maewing': 'https://ark.wiki.gg/images/thumb/Maewing.png/128px-Maewing.png',
    'dlc_megachelon': 'https://ark.wiki.gg/images/thumb/Megachelon.png/128px-Megachelon.png',
    'dlc_noglin': 'https://ark.wiki.gg/images/thumb/Noglin.png/128px-Noglin.png',
    'dlc_rhynio': 'https://ark.wiki.gg/images/thumb/Rhyniognatha.png/128px-Rhyniognatha.png',
    'dlc_scout': 'https://ark.wiki.gg/images/thumb/Scout.png/128px-Scout.png',
    'dlc_shadowmane': 'https://ark.wiki.gg/images/thumb/Shadowmane.png/128px-Shadowmane.png',
    'dlc_sinomacrops': 'https://ark.wiki.gg/images/thumb/Sinomacrops.png/128px-Sinomacrops.png',
    'dlc_tropeo': 'https://ark.wiki.gg/images/thumb/Tropeognathus.png/128px-Tropeognathus.png',
    'dlc_voidwyrm': 'https://ark.wiki.gg/images/thumb/Voidwyrm.png/128px-Voidwyrm.png',
    'nat_alpha_sea': 'https://ark.wiki.gg/images/thumb/Alpha_Mosasaur.png/128px-Alpha_Mosasaur.png',
    'nat_alphas': 'https://ark.wiki.gg/images/thumb/Alpha_T-Rex.png/128px-Alpha_T-Rex.png',
    'nat_basilisk': 'https://ark.wiki.gg/images/thumb/Basilisk.png/128px-Basilisk.png',
    'nat_bloodstalker': 'https://ark.wiki.gg/images/thumb/Bloodstalker.png/128px-Bloodstalker.png',
    'nat_boa': 'https://ark.wiki.gg/images/thumb/Titanoboa.png/128px-Titanoboa.png',
    'nat_deathworm': 'https://ark.wiki.gg/images/thumb/Deathworm.png/128px-Deathworm.png',
    'nat_deino': 'https://ark.wiki.gg/images/thumb/Deinonychus.png/128px-Deinonychus.png',
    'nat_ferox': 'https://ark.wiki.gg/images/thumb/Ferox.png/128px-Ferox.png',
    'nat_firewyvern': 'https://ark.wiki.gg/images/thumb/Fire_Wyvern.png/128px-Fire_Wyvern.png',
    'nat_gacha': 'https://ark.wiki.gg/images/thumb/Gacha.png/128px-Gacha.png',
    'nat_gasbags': 'https://ark.wiki.gg/images/thumb/Gasbags.png/128px-Gasbags.png',
    'nat_griffin': 'https://ark.wiki.gg/images/thumb/Griffin.png/128px-Griffin.png',
    'nat_magmasaur': 'https://ark.wiki.gg/images/thumb/Magmasaur.png/128px-Magmasaur.png',
    'nat_managarmr': 'https://ark.wiki.gg/images/thumb/Managarmr.png/128px-Managarmr.png',
    'nat_phoenix': 'https://ark.wiki.gg/images/thumb/Phoenix.png/128px-Phoenix.png',
    'nat_reaper': 'https://ark.wiki.gg/images/thumb/Reaper_Queen.png/128px-Reaper_Queen.png',
    'nat_rockdrake': 'https://ark.wiki.gg/images/thumb/Rock_Drake.png/128px-Rock_Drake.png',
    'nat_seeker': 'https://ark.wiki.gg/images/thumb/Seeker.png/128px-Seeker.png',
    'nat_snowowl': 'https://ark.wiki.gg/images/thumb/Snow_Owl.png/128px-Snow_Owl.png',
    'nat_velonasaur': 'https://ark.wiki.gg/images/thumb/Velonasaur.png/128px-Velonasaur.png',
    'res_ambergris': 'https://ark.wiki.gg/images/thumb/Ambergris.png/128px-Ambergris.png',
    'res_biotoxin': 'https://ark.wiki.gg/images/thumb/Bio_Toxin.png/128px-Bio_Toxin.png',
    'res_blackpearl': 'https://ark.wiki.gg/images/thumb/Black_Pearl.png/128px-Black_Pearl.png',
    'res_bloodpack': 'https://ark.wiki.gg/images/thumb/Blood_Pack.png/128px-Blood_Pack.png',
    'res_chitin': 'https://ark.wiki.gg/images/thumb/Chitin.png/128px-Chitin.png',
    'res_crystal': 'https://ark.wiki.gg/images/thumb/Crystal.png/128px-Crystal.png',
    'res_el_dust': 'https://ark.wiki.gg/images/thumb/Element_Dust.png/128px-Element_Dust.png',
    'res_element': 'https://ark.wiki.gg/images/thumb/Element.png/128px-Element.png',
    'res_fungal': 'https://ark.wiki.gg/images/thumb/Fungal_Wood.png/128px-Fungal_Wood.png',
    'res_gas': 'https://ark.wiki.gg/images/thumb/Congealed_Gas_Ball.png/128px-Congealed_Gas_Ball.png',
    'res_gems': 'https://ark.wiki.gg/images/thumb/Green_Gem.png/128px-Green_Gem.png',
    'res_honey': 'https://ark.wiki.gg/images/thumb/Giant_Bee_Honey.png/128px-Giant_Bee_Honey.png',
    'res_kibble': 'https://ark.wiki.gg/images/thumb/Extraordinary_Kibble.png/128px-Extraordinary_Kibble.png',
    'res_metal': 'https://ark.wiki.gg/images/thumb/Metal.png/128px-Metal.png',
    'res_mutagel': 'https://ark.wiki.gg/images/thumb/Mutagel.png/128px-Mutagel.png',
    'res_mutagen': 'https://ark.wiki.gg/images/thumb/Mutagen.png/128px-Mutagen.png',
    'res_obsidian': 'https://ark.wiki.gg/images/thumb/Obsidian.png/128px-Obsidian.png',
    'res_oil': 'https://ark.wiki.gg/images/thumb/Oil.png/128px-Oil.png',
    'res_orgpoly': 'https://ark.wiki.gg/images/thumb/Organic_Polymer.png/128px-Organic_Polymer.png',
    'res_primalc': 'https://ark.wiki.gg/images/thumb/Primal_Crystal.png/128px-Primal_Crystal.png',
    'res_rareflower': 'https://ark.wiki.gg/images/thumb/Rare_Flower.png/128px-Rare_Flower.png',
    'res_rareshroom': 'https://ark.wiki.gg/images/thumb/Rare_Mushroom.png/128px-Rare_Mushroom.png',
    'res_silica': 'https://ark.wiki.gg/images/thumb/Silica_Pearls.png/128px-Silica_Pearls.png',
    'res_silk': 'https://ark.wiki.gg/images/thumb/Silk.png/128px-Silk.png',
    'res_sulfur': 'https://ark.wiki.gg/images/thumb/Sulfur.png/128px-Sulfur.png',
    'res_venom': 'https://ark.wiki.gg/images/thumb/Nameless_Venom.png/128px-Nameless_Venom.png'
  };

  const MAP_CATALOG = {
    caballus:     { key: 'caballus',     label: 'Caballus (Mod)',  mapNames: ['caballus_p', 'caballus'], img: '/maps/caballus.jpg',     dataUrl: '/maps/caballus.json' },
    theisland:    { key: 'theisland',    label: 'The Island',      mapNames: ['theisland'],              img: '/maps/theisland.jpg',    dataUrl: '/maps/theisland.json' },
    ragnarok:     { key: 'ragnarok',     label: 'Ragnarok',        mapNames: ['ragnarok'],               img: '/maps/ragnarok.jpg',     dataUrl: '/maps/ragnarok.json' },
    fjordur:      { key: 'fjordur',      label: 'Fjordur',         mapNames: ['fjordur'],                img: '/maps/fjordur.jpg',      dataUrl: '/maps/fjordur.json' },
    valguero:     { key: 'valguero',     label: 'Valguero',        mapNames: ['valguero_p', 'valguero'], img: '/maps/valguero.jpg',     dataUrl: '/maps/valguero.json' },
    crystalisles: { key: 'crystalisles', label: 'Crystal Isles',   mapNames: ['crystalisles'],           img: '/maps/crystalisles.jpg', dataUrl: '/maps/crystalisles.json' },
    lostisland:   { key: 'lostisland',   label: 'Lost Island',     mapNames: ['lostisland'],             img: '/maps/lostisland.jpg',   dataUrl: '/maps/lostisland.json' }
  };

  function resolveMapKey(mapName) {
    const n = String(mapName || '').trim().toLowerCase();
    for (const k of Object.keys(MAP_CATALOG)) {
      if (MAP_CATALOG[k].mapNames.includes(n)) return k;
    }
    if (n.includes('fjord')) return 'fjordur';
    if (n.includes('rag')) return 'ragnarok';
    if (n.includes('val')) return 'valguero';
    if (n.includes('crystal')) return 'crystalisles';
    if (n.includes('lost')) return 'lostisland';
    if (n.includes('island')) return 'theisland';
    return 'caballus';
  }

  const KIBBLE_RECIPES = {
    kibble_basic: {
      name: 'Basic Kibble', color: '#e2e8f0', img: FOODS.kibble_basic.img,
      egg: 'Extra Small Egg (Dodo / Lystro / Kairuku)',
      mats: [[1,'Extra Small Egg',null],[10,'Amarberry',null],[5,'Mejoberry',null],[10,'Tintoberry',null],[1,'Cooked Meat',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_simple: {
      name: 'Simple Kibble', color: '#86efac', img: FOODS.kibble_simple.img,
      egg: 'Small Egg (Pteranodon / Raptor / Trike)',
      mats: [[1,'Small Egg',null],[1,'Cooked Fish Meat',null],[2,'Rockarrot',null],[5,'Mejoberry',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_reg: {
      name: 'Regular Kibble', color: '#60a5fa', img: FOODS.kibble_reg.img,
      egg: 'Medium Egg (Anky / Baryonyx / Stego / Velona)',
      mats: [[1,'Medium Egg',null],[1,'Cooked Meat Jerky',null],[2,'Longrass',null],[2,'Savoroot',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_sup: {
      name: 'Superior Kibble', color: '#c084fc', img: FOODS.kibble_sup.img,
      egg: 'Large Egg (Argentavis / Snow Owl / Tapejara)',
      mats: [[1,'Large Egg',null],[1,'Prime Meat Jerky',null],[2,'Citronal',null],[1,'Sap',null],[2,'Rare Mushroom','res_rareshroom'],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_except: {
      name: 'Exceptional Kibble', color: '#facc15', img: FOODS.kibble_except.img,
      egg: 'Extra Large Egg (Rex / Spino / Theri / Quetzal)',
      mats: [[1,'Extra Large Egg',null],[1,'Focal Chili',null],[1,'Rare Flower','res_rareflower'],[10,'Mejoberry',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_extra: {
      name: 'Extraordinary Kibble', color: '#67e8f9', img: FOODS.kibble_extra.img,
      egg: 'Special Egg (Yuty / Deinonychus / Wyvern / Rock Drake)',
      mats: [[1,'Special Egg',null],[1,'Giant Bee Honey','res_honey'],[1,'Lazarus Chowder',null],[10,'Mejoberry',null],[5,'Fiber',null],[1,'Water',null]]
    }
  };

  // All 17 official ARK: Survival Evolved Soups, Stews, Brews, Tonics & Utility Recipes (wiki-verified)
  const SOUP_RECIPES = [
    { id: 'soup_battle_tartare', name: 'Battle Tartare', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '3m',
      img: 'https://ark.wiki.gg/images/thumb/Battle_Tartare.png/64px-Battle_Tartare.png',
      effect: '+60% Melee Damage, +50% Movement Speed, -15% Damage Taken (drains Food & Stamina faster).',
      tip: 'Use before boss fights or tough caves; pair with Medical Brews to offset the HP drain.',
      mats: [[3,'Raw Prime Meat / Mutton',null],[20,'Mejoberry',null],[8,'Stimulant',null],[2,'Rare Flower','res_rareflower'],[1,'Citronal',null],[1,'Longrass',null],[1,'Water',null]] },
    { id: 'soup_enlightenment', name: 'Broth of Enlightenment', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '20m',
      img: 'https://ark.wiki.gg/images/thumb/Broth_of_Enlightenment.png/64px-Broth_of_Enlightenment.png',
      effect: '+50% XP gain for players AND tamed dinos.',
      tip: 'Force-feed to boss dinos or drink right before hitting Explorer Notes or killing Alphas.',
      mats: [[10,'Mejoberry',null],[2,'Rockarrot',null],[2,'Longrass',null],[2,'Savoroot',null],[2,'Citronal',null],[5,'Deathworm / Woolly Rhino Horn',null],[1,'Black Pearl','res_blackpearl'],[1,'Water',null]] },
    { id: 'soup_cactus', name: 'Cactus Broth', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '10m',
      img: 'https://ark.wiki.gg/images/thumb/Cactus_Broth.png/64px-Cactus_Broth.png',
      effect: 'Greatly reduces wild creature aggro range and slows Water drain.',
      tip: 'Essential for sneaky passive tames like Shadowmanes, Rock Elemental caves, and running dungeons on foot.',
      mats: [[10,'Mejoberry',null],[30,'Cactus Sap / Blood Sap',null],[10,'Azulberry',null],[10,'Amarberry',null],[1,'Water',null]] },
    { id: 'soup_calien', name: 'Calien Soup', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '15m',
      img: 'https://ark.wiki.gg/images/thumb/Calien_Soup.png/64px-Calien_Soup.png',
      effect: '+50 Heat (Hyperthermal) Insulation & -25% Water drain.',
      tip: 'Lifesaver in the Desert / Black Wideness, Lava / Magma Caves, and Dragon arena.',
      mats: [[5,'Citronal',null],[20,'Tintoberry',null],[20,'Amarberry',null],[10,'Mejoberry',null],[2,'Stimulant',null],[1,'Water',null]] },
    { id: 'soup_enduro', name: 'Enduro Stew', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '15m',
      img: 'https://ark.wiki.gg/images/thumb/Enduro_Stew.png/64px-Enduro_Stew.png',
      effect: '+35% Melee Damage & +1.2 HP/sec health regeneration.',
      tip: 'Cheaper everyday melee buff than Battle Tartare with zero negative side effects.',
      mats: [[9,'Cooked Meat / Fish / Jerky',null],[5,'Rockarrot',null],[5,'Savoroot',null],[10,'Mejoberry',null],[2,'Stimulant',null],[1,'Water',null]] },
    { id: 'soup_focal', name: 'Focal Chili', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '15m',
      img: 'https://ark.wiki.gg/images/thumb/Focal_Chili.png/64px-Focal_Chili.png',
      effect: '+25% Movement Speed & +100% Crafting Skill (also used in Exceptional Kibble).',
      tip: 'Drink before crafting high-tier blueprint saddles/weapons if you do not want to Mindwipe.',
      mats: [[9,'Cooked Meat / Fish / Jerky',null],[5,'Citronal',null],[20,'Amarberry',null],[20,'Azulberry',null],[20,'Tintoberry',null],[10,'Mejoberry',null],[1,'Water',null]] },
    { id: 'soup_fria', name: 'Fria Curry', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '15m',
      img: 'https://ark.wiki.gg/images/thumb/Fria_Curry.png/64px-Fria_Curry.png',
      effect: '+50 Cold (Hypothermal) Insulation & -25% Food drain.',
      tip: 'Must-have for Snow biomes, Ice Caves, and taming Amargasaurus in freezing mountains.',
      mats: [[5,'Longrass',null],[5,'Rockarrot',null],[20,'Azulberry',null],[10,'Mejoberry',null],[2,'Narcotic',null],[1,'Water',null]] },
    { id: 'soup_lazarus', name: 'Lazarus Chowder', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '10m',
      img: 'https://ark.wiki.gg/images/thumb/Lazarus_Chowder.png/64px-Lazarus_Chowder.png',
      effect: '-85% Underwater Oxygen drain + passive Stamina regen (also used in Extraordinary Kibble).',
      tip: 'Lets you dive deep caves for Black Pearls or Silica Pearls without SCUBA gear.',
      mats: [[9,'Cooked Meat / Fish / Jerky',null],[5,'Savoroot',null],[5,'Longrass',null],[10,'Mejoberry',null],[2,'Narcotic',null],[1,'Water',null]] },
    { id: 'soup_shadow_steak', name: 'Shadow Steak Saute', category: 'soups', station: 'Cooking Pot / Industrial Cooker', duration: '3m',
      img: 'https://ark.wiki.gg/images/thumb/Shadow_Steak_Saute.png/64px-Shadow_Steak_Saute.png',
      effect: 'Night Vision, +50 Cold & Heat Insulation, and -80% Weapon Recoil.',
      tip: 'Amazing for cave runs, dark Aberration zones, and precision long-range tranq shooting.',
      mats: [[3,'Cooked Prime Meat / Jerky',null],[20,'Mejoberry',null],[8,'Narcotic',null],[2,'Rare Mushroom','res_rareshroom'],[1,'Savoroot',null],[1,'Rockarrot',null],[1,'Water',null]] },
    { id: 'brew_medical', name: 'Medical Brew', category: 'brews', station: 'Cooking Pot / Industrial Cooker', duration: '5s',
      img: 'https://ark.wiki.gg/images/thumb/Medical_Brew.png/64px-Medical_Brew.png',
      effect: 'Restores +40 Health over 5 seconds (instant hotbar spam heal).',
      tip: 'Always carry a stack in boss fights and caves — never hurts to have 20+ on your hotbar.',
      mats: [[20,'Tintoberry',null],[2,'Narcotic',null],[1,'Water',null]] },
    { id: 'brew_energy', name: 'Energy Brew', category: 'brews', station: 'Cooking Pot / Industrial Cooker', duration: '5s',
      img: 'https://ark.wiki.gg/images/thumb/Energy_Brew.png/64px-Energy_Brew.png',
      effect: 'Restores +40 Stamina over 5 seconds.',
      tip: 'Pairs nicely with Battle Tartare or grappling/swimming escapes when stamina bottoms out.',
      mats: [[20,'Azulberry',null],[2,'Stimulant',null],[1,'Water',null]] },
    { id: 'brew_mindwipe', name: 'Mindwipe Tonic', category: 'brews', station: 'Cooking Pot / Industrial Cooker', duration: 'Instant',
      img: 'https://ark.wiki.gg/images/thumb/Mindwipe_Tonic.png/64px-Mindwipe_Tonic.png',
      effect: 'Resets all Character Stats and learned Engram Points.',
      tip: 'Great for temporarily dumping everything into Crafting Skill to craft mastercraft saddles, then resetting back.',
      mats: [[24,'Cooked Prime Meat / Jerky',null],[200,'Mejoberry',null],[72,'Narcotic',null],[72,'Stimulant',null],[20,'Rare Mushroom','res_rareshroom'],[20,'Rare Flower','res_rareflower'],[1,'Water',null]] },
    { id: 'brew_beer', name: 'Beer Jar', category: 'brews', station: 'Beer Barrel', duration: '2m',
      img: 'https://ark.wiki.gg/images/thumb/Beer_Jar.png/64px-Beer_Jar.png',
      effect: 'Damage resistance & insulation buff (drains stamina; also tames Chalicotherium).',
      tip: 'Takes 6 hours to ferment 1 Beer Liquid inside an irrigated Beer Barrel; fill with an empty Water Jar.',
      mats: [[40,'Thatch',null],[50,'Any Berries',null],[1,'Water',null]] },
    { id: 'util_veggie_cake', name: 'Sweet Vegetable Cake', category: 'utility', station: 'Cooking Pot / Industrial Cooker', duration: 'Instant',
      img: 'https://ark.wiki.gg/images/thumb/Sweet_Vegetable_Cake.png/64px-Sweet_Vegetable_Cake.png',
      effect: 'Heals Herbivores +10% Max HP (up to 2,100 HP); also tames Achatina & Ovis.',
      tip: 'Mandatory for Dragon boss fights — put 10–15 cakes in each Therizinosaur inventory so they auto-heal.',
      mats: [[2,'Giant Bee Honey','res_honey'],[4,'Sap',null],[2,'Rockarrot',null],[2,'Longrass',null],[2,'Savoroot',null],[4,'Stimulant',null],[25,'Fiber',null],[1,'Water',null]] },
    { id: 'util_bug_repellant', name: 'Bug Repellant', category: 'utility', station: 'Mortar & Pestle', duration: '10m',
      img: 'https://ark.wiki.gg/images/thumb/Bug_Repellant.png/64px-Bug_Repellant.png',
      effect: 'Prevents insects, bats, spiders, leeches & mantas from aggroing (unless touched/attacked).',
      tip: 'Pair with Ghillie armor when raiding Giant Beehives for Honey or passive-taming Arthros/Mantis.',
      mats: [[6,'Pelt / Hair / Wool',null],[2,'Narcotic',null],[4,'Citronal',null],[4,'Rockarrot',null]] },
    { id: 'util_antidote', name: 'Lesser Antidote', category: 'utility', station: 'Mortar & Pestle', duration: '3m',
      img: 'https://ark.wiki.gg/images/thumb/Lesser_Antidote.png/64px-Lesser_Antidote.png',
      effect: 'Cures Swamp Fever & Mega Rabies and grants 3 minutes of immunity.',
      tip: 'Keep a couple stored in your fridge before running Swamp Cave or fighting Onyc bats.',
      mats: [[10,'Rare Flower','res_rareflower'],[10,'Rare Mushroom','res_rareshroom'],[3,'Leech Blood / Horns',null],[1,'Narcotic',null]] },
    { id: 'util_soap', name: 'Soap', category: 'utility', station: 'Cooking Pot / Industrial Cooker', duration: 'Instant',
      img: 'https://ark.wiki.gg/images/thumb/Soap.png/64px-Soap.png',
      effect: 'Washes paint/dye cleanly off structures, dinos, and armor.',
      tip: 'Super cheap way to fix mis-colored buildings or reset painted armor pieces.',
      mats: [[3,'Polymer / Org. Polymer','res_orgpoly'],[2,'Oil','res_oil']] }
  ];

  // Exact cumulative Player XP table for Levels 1-105 (index = level - 1, wiki-verified)
  const PLAYER_XP_TABLE = [
    0,5,20,40,70,120,190,270,360,450,
    550,660,780,910,1050,1200,1360,1530,1710,1900,
    2100,2310,2530,2760,3000,3250,3510,3780,4060,4350,
    4650,4960,5280,5610,5950,6300,6660,7030,7410,7800,
    8200,8610,9030,9460,9900,10350,10810,11280,11760,12250,
    12750,13260,13780,14310,14850,15400,15960,16530,17110,17700,
    18850,21078,22448,23908,25462,27499,30249,34786,40004,46805,
    54762,63714,73000,85000,98000,112000,127500,144500,163500,184500,
    207500,232570,259896,289681,323189,360886,403318,451484,506186,566358,
    632547,705354,785442,873538,971538,1083538,1213538,1368538,1558538,1798538,
    2098538,2468538,2918538,3458538,4098538
  ];

  // Wiki-verified crafting XP rates (base 1x XP before server XPMultiplier and buffs)
  const LEVELING_CRAFTS = [
    { id: 'xp_cloth_hat', name: 'Cloth Hat', tier: 'early', lvl: 3, baseXp: 0.6, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Cloth_Hat.png/64px-Cloth_Hat.png',
      mats: '10 Fiber', tip: 'Spam-craft right on the beach to jump from Lv 3 to Lv 8 in minutes.' },
    { id: 'xp_thatch_fnd', name: 'Thatch Foundation', tier: 'early', lvl: 4, baseXp: 1.5, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Thatch_Foundation.png/64px-Thatch_Foundation.png',
      mats: '20 Thatch, 6 Wood, 15 Fiber', tip: 'Great filler XP while building your starter hut.' },
    { id: 'xp_sleep_bag', name: 'Hide Sleeping Bag', tier: 'early', lvl: 4, baseXp: 3.1, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Hide_Sleeping_Bag.png/64px-Hide_Sleeping_Bag.png',
      mats: '25 Hide, 15 Fiber', tip: 'Strong early XP dump if you have extra Hide from hunting dodos/dilos.' },
    { id: 'xp_wood_sign', name: 'Wooden Sign', tier: 'early', lvl: 5, baseXp: 0.8, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Wooden_Sign.png/64px-Wooden_Sign.png',
      mats: '5 Wood, 3 Thatch, 4 Fiber', tip: 'Cheapest early wooden spam craft when Fiber is abundant.' },
    { id: 'xp_narcotic', name: 'Narcotic', tier: 'early', lvl: 6, baseXp: 2.0, unitLabel: 'craft', station: 'Mortar & Pestle / Chem Bench',
      img: 'https://ark.wiki.gg/images/thumb/Narcotic.png/64px-Narcotic.png',
      mats: '5 Narcoberry, 1 Spoiled Meat', tip: '#1 Early-Mid AFK XP! Queue 4+ Mortar & Pestles at once; Chem Bench does 4x (8 XP) per cycle.' },
    { id: 'xp_sparkpowder', name: 'Sparkpowder', tier: 'early', lvl: 6, baseXp: 0.06, unitLabel: 'craft', station: 'Mortar & Pestle / Chem Bench',
      img: 'https://ark.wiki.gg/images/thumb/Sparkpowder.png/64px-Sparkpowder.png',
      mats: '2 Flint, 1 Stone', tip: 'Low XP per piece, but you need thousands anyway for Gunpowder & Forges.' },
    { id: 'xp_cooking_pot', name: 'Cooking Pot', tier: 'early', lvl: 8, baseXp: 19.5, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Cooking_Pot.png/64px-Cooking_Pot.png',
      mats: '75 Stone, 15 Thatch, 10 Wood, 5 Flint', tip: 'Huge XP spike right at Lv 8! Best raw burst until Raft at Lv 16.' },
    { id: 'xp_wood_fnd', name: 'Wooden Foundation', tier: 'early', lvl: 11, baseXp: 9.3, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Wooden_Foundation.png/64px-Wooden_Foundation.png',
      mats: '80 Wood, 20 Thatch, 15 Fiber', tip: 'Easy mid-early XP; demolish old ones to recover half the mats.' },
    { id: 'xp_gunpowder', name: 'Gunpowder', tier: 'mid', lvl: 15, baseXp: 0.05, unitLabel: 'craft', station: 'Mortar & Pestle / Chem Bench',
      img: 'https://ark.wiki.gg/images/thumb/Gunpowder.png/64px-Gunpowder.png',
      mats: '1 Sparkpowder, 1 Charcoal', tip: 'Run passively while crafting Narcotics — essential for late ammo & turrets.' },
    { id: 'xp_raft', name: 'Wooden Raft', tier: 'mid', lvl: 16, baseXp: 93.75, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Wooden_Raft.png/64px-Wooden_Raft.png',
      mats: '250 Wood, 125 Fiber, 75 Hide', tip: '#1 Early-Mid Burst XP! Building just a few Rafts skyrockets you straight into Stone tier.' },
    { id: 'xp_stone_fnd', name: 'Stone Foundation', tier: 'mid', lvl: 24, baseXp: 13.5, unitLabel: 'craft', station: 'Inventory',
      img: 'https://ark.wiki.gg/images/thumb/Stone_Foundation.png/64px-Stone_Foundation.png',
      mats: '80 Stone, 40 Wood, 30 Thatch', tip: '#1 Mid-Game Mass Craft once you have a Doedicurus + Beaver/Mammoth.' },
    { id: 'xp_metal_fnd', name: 'Metal Foundation', tier: 'late', lvl: 45, baseXp: 23.0, unitLabel: 'craft', station: 'Smithy',
      img: 'https://ark.wiki.gg/images/thumb/Metal_Foundation.png/64px-Metal_Foundation.png',
      mats: '50 Metal Ingot, 15 Cementing Paste', tip: 'Solid XP while upgrading your main base to metal — pair with Anky + Argy runs.' },
    { id: 'xp_grinder', name: 'Industrial Grinder (Grind Wood)', tier: 'late', lvl: 64, baseXp: 1.0, unitLabel: 'Wood/Stone ground', station: 'Industrial Grinder',
      img: 'https://ark.wiki.gg/images/thumb/Industrial_Grinder.png/64px-Industrial_Grinder.png',
      mats: '1 Wood → 1 Thatch (or 1 Stone → 1 Flint)', tip: '#1 Late-Game AFK XP! Stand beside it while grinding 1,000s of Wood/Stone (33 XP just to build).' },
    { id: 'xp_chem_bench', name: 'Chemistry Bench (4x Narcotics)', tier: 'late', lvl: 82, baseXp: 33.0, unitLabel: 'build (+8 XP/batch)', station: 'Fabricator',
      img: 'https://ark.wiki.gg/images/thumb/Chemistry_Bench.png/64px-Chemistry_Bench.png',
      mats: '250 Metal, 250 Paste, 100 Sparkpowder, 250 Crystal', tip: 'Replaces 10 Mortar & Pestles: crafts 4x Narcotics at once for 8.0 base XP per cycle.' }
  ];

  const LEVELING_TIPS = [
    { badge: 'Lv 1–24', cls: 'ok', title: 'Early Sprint (Beach to Rafts)',
      body: 'Spam Cloth Hats & Hide Sleeping Bags while grabbing fiber/berries. At Lv 6 place 4+ Mortar & Pestles and queue Narcotics nonstop. Craft Cooking Pots at Lv 8 and Wooden Rafts at Lv 16 to blow past Lv 24 fast.' },
    { badge: 'Lv 24–64', cls: '', title: 'Mid-Game Base & Narcotic Engine',
      body: 'Tame a Doedicurus (Stone) + Trike/Bronto (Narcoberries) + Beaver/Theri (Wood). Mass-craft Stone Foundations (13.5 base XP) and keep Mortar & Pestles churning Narcotics while you explore.' },
    { badge: 'Lv 64–105', cls: 'warn', title: 'Endgame Power-Leveling (Grinder & Alphas)',
      body: 'Build an Industrial Grinder at Lv 64 and grind stacks of Wood → Thatch & Stone → Flint while sitting on a Toilet. Hunt Alpha Raptors/Carnos/Rexes for massive combat XP plus Mutagel & Mutagen!' },
    { badge: 'Stacking', cls: 'ok', title: 'Stack Multipliers & Shared Tribe XP',
      body: 'Buffs MULTIPLY together! Server XP × Explorer Note (2x) × Broth of Enlightenment (+50%) × Toilet (+33%) = 4x–8x+ total XP. Remember: stand near Mortar & Pestles/Grinders (and stay on your dino during Alpha kills) so XP hits both you and your mount!' }
  ];

  function calcXpRange(fromLvl, toLvl) {
    const f = Math.max(1, Math.min(105, parseInt(fromLvl, 10) || 1));
    const t = Math.max(f, Math.min(105, parseInt(toLvl, 10) || 64));
    const fromXp = PLAYER_XP_TABLE[f - 1] || 0;
    const toXp = PLAYER_XP_TABLE[t - 1] || 0;
    return { fromLvl: f, toLvl: t, fromXp, toXp, needed: Math.max(0, toXp - fromXp) };
  }

  const SADDLES = {
    dlc_maewing:       { lvl: 19, station: 'Inventory', mats: [[115,'Hide',null],[70,'Fiber',null],[20,'Thatch',null],[5,'Wood',null]] },
    dlc_andrewsarchus: { lvl: 74, station: 'Fabricator', mats: [[320,'Hide',null],[210,'Fiber',null],[145,'Metal Ingot','res_metal'],[65,'Cementing Paste',null],[40,'Polymer','res_orgpoly']] },
    dlc_tropeo:        { lvl: 65, station: 'Smithy', mats: [[260,'Hide',null],[160,'Fiber',null],[100,'Metal Ingot','res_metal'],[45,'Polymer','res_orgpoly'],[35,'Electronics',null]] },
    dlc_rhynio:        { lvl: 90, station: 'Smithy', mats: [[450,'Hide',null],[260,'Fiber',null],[160,'Chitin','res_chitin'],[120,'Metal Ingot','res_metal'],[60,'Cementing Paste',null]] },
    dlc_amargasaurus:  { lvl: 55, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[85,'Metal Ingot','res_metal']] },
    dlc_carcha:        { lvl: 96, station: 'Smithy', mats: [[680,'Hide',null],[350,'Fiber',null],[120,'Metal Ingot','res_metal']] },
    dlc_desmodus:      { lvl: 74, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[80,'Chitin','res_chitin'],[45,'Metal Ingot','res_metal']] },
    dlc_megachelon:    { lvl: 45, station: 'Smithy', mats: [[450,'Hide',null],[240,'Fiber',null],[150,'Cementing Paste',null],[135,'Metal Ingot','res_metal'],[45,'Wood',null]] },
    dlc_astrocetus:    { lvl: 94, station: 'Tek Replicator', mats: [[420,'Polymer','res_orgpoly'],[550,'Metal Ingot','res_metal'],[180,'Crystal','res_crystal'],[220,'Black Pearls','res_blackpearl'],[20,'Element','res_element']] },
    dlc_astrodelphis:  { lvl: 120, station: 'Tek Replicator', mats: [[120,'Polymer','res_orgpoly'],[240,'Metal Ingot','res_metal'],[90,'Crystal','res_crystal'],[100,'Black Pearls','res_blackpearl'],[15,'Element','res_element']] },
    nat_rockdrake:     { lvl: 75, station: 'Smithy', mats: [[350,'Hide',null],[225,'Fiber',null],[125,'Metal Ingot','res_metal'],[85,'Blue/Green Gem','res_gems']] },
    nat_magmasaur:     { lvl: 95, station: 'Fabricator', mats: [[350,'Hide',null],[240,'Fiber',null],[180,'Metal Ingot','res_metal'],[110,'Cementing Paste',null],[85,'Sulfur','res_sulfur']] },
    nat_managarmr:     { lvl: 66, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[75,'Metal Ingot','res_metal']] },
    nat_snowowl:       { lvl: 61, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[65,'Metal Ingot','res_metal']] },
    nat_velonasaur:    { lvl: 27, station: 'Inventory', mats: [[190,'Hide',null],[110,'Fiber',null],[15,'Wood',null]] },
    nat_gacha:         { lvl: 38, station: 'Smithy', mats: [[230,'Hide',null],[140,'Fiber',null],[45,'Metal Ingot','res_metal']] },
    nat_gasbags:       { lvl: 43, station: 'Smithy', mats: [[250,'Hide',null],[145,'Fiber',null],[60,'Silk','res_silk']] },
    nat_basilisk:      { lvl: 85, station: 'Smithy', mats: [[320,'Hide',null],[200,'Fiber',null],[100,'Metal Ingot','res_metal'],[45,'Green Gem','res_gems']] },
    nat_deino:         { lvl: 32, station: 'Inventory', mats: [[180,'Hide',null],[110,'Fiber',null],[20,'Wood',null]] },
    core_rex:          { lvl: 74, station: 'Smithy', mats: [[380,'Hide',null],[200,'Fiber',null],[50,'Metal Ingot','res_metal']] },
    core_giga:         { lvl: 96, station: 'Smithy', mats: [[680,'Hide',null],[350,'Fiber',null],[120,'Metal Ingot','res_metal']] },
    core_argy:         { lvl: 62, station: 'Smithy', mats: [[350,'Hide',null],[185,'Fiber',null],[150,'Chitin','res_chitin']] },
    core_anky:         { lvl: 36, station: 'Smithy', mats: [[260,'Hide',null],[140,'Fiber',null],[10,'Metal Ingot','res_metal']] },
    core_doed:         { lvl: 34, station: 'Smithy', mats: [[200,'Hide',null],[110,'Fiber',null],[15,'Stone',null],[5,'Metal Ingot','res_metal']] },
    core_beaver:       { lvl: 61, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[140,'Metal Ingot','res_metal'],[100,'Cementing Paste',null]] },
    core_theri:        { lvl: 69, station: 'Smithy', mats: [[285,'Hide',null],[160,'Fiber',null],[120,'Wood',null],[55,'Metal Ingot','res_metal']] },
    core_thyla:        { lvl: 51, station: 'Smithy', mats: [[290,'Hide',null],[155,'Fiber',null],[20,'Metal Ingot','res_metal']] },
    core_bary:         { lvl: 49, station: 'Smithy', mats: [[225,'Hide',null],[120,'Fiber',null],[25,'Metal Ingot','res_metal']] },
    core_yuty:         { lvl: 80, station: 'Smithy', mats: [[425,'Hide',null],[245,'Fiber',null],[110,'Metal Ingot','res_metal'],[100,'Silica Pearls','res_silica']] },
    core_basilo:       { lvl: 60, station: 'Smithy', mats: [[200,'Hide',null],[110,'Fiber',null],[55,'Metal Ingot','res_metal']] },
    core_tuso:         { lvl: 91, station: 'Smithy', mats: [[320,'Hide',null],[180,'Fiber',null],[85,'Metal Ingot','res_metal'],[45,'Cementing Paste',null]] },
    core_pt:           { lvl: 38, station: 'Inventory', mats: [[230,'Hide',null],[125,'Fiber',null],[75,'Chitin','res_chitin']] },
    core_equus:        { lvl: 20, station: 'Inventory', mats: [[240,'Hide',null],[160,'Fiber',null],[85,'Wood',null]] },
    core_spino:        { lvl: 71, station: 'Smithy', mats: [[380,'Hide',null],[200,'Fiber',null],[45,'Silica Pearls','res_silica'],[25,'Cementing Paste',null]] },
    core_megatherium:  { lvl: 52, station: 'Smithy', mats: [[325,'Hide',null],[130,'Fiber',null],[55,'Metal Ingot','res_metal']] },
    core_golem:        { lvl: 70, station: 'Smithy', mats: [[270,'Hide',null],[150,'Fiber',null],[120,'Metal Ingot','res_metal'],[100,'Clay',null]] },
    core_quetzal:      { lvl: 76, station: 'Smithy', mats: [[750,'Hide',null],[500,'Fiber',null],[100,'Cementing Paste',null],[85,'Silica Pearls','res_silica']] },
    core_trike:        { lvl: 16, station: 'Inventory', mats: [[140,'Hide',null],[80,'Fiber',null],[25,'Wood',null]] },
    core_stego:        { lvl: 26, station: 'Inventory', mats: [[200,'Hide',null],[110,'Fiber',null],[35,'Wood',null]] }
  };

  function getSaddleForCreature(c) { return c ? (SADDLES[c.id] || null) : null; }
  function getKibbleRecipeForCreature(c) { return (c && c.kibble && KIBBLE_RECIPES[c.kibble]) ? KIBBLE_RECIPES[c.kibble] : null; }

  function getImg(id) { return IMAGES[id] || ''; }
  function getLayerCountsForBoxes(boxes) {
    let surface = 0, underground = 0;
    (boxes || []).forEach(b => { if (b && b[4]) underground++; else surface++; });
    return { surface, underground };
  }
  function getBoxesForCreature(c, mapData, layer) {
    const md = mapData || window.CABALLUS_MAP_DATA;
    if (!md || !md.creatureBoxes || !Array.isArray(md.creatureBoxes[c.id]) || !md.creatureBoxes[c.id].length) return [];
    const all = md.creatureBoxes[c.id];
    if (layer === 'surface') return all.filter(b => !b[4]);
    if (layer === 'underground') return all.filter(b => !!b[4]);
    return all;
  }
  function getResourceMapOverlay(r, mapData, layer) {
    const md = mapData || window.CABALLUS_MAP_DATA;
    if (!md) return { nodes: [], boxes: [], rawCount: 0, surfaceCount: 0, undergroundCount: 0, undergroundNote: '', mode: 'fallback' };
    const undergroundNote = md.undergroundNote || '';
    const allNodes = (md.resourceNodes && Array.isArray(md.resourceNodes[r.id])) ? md.resourceNodes[r.id] : [];
    if (allNodes.length) {
      const norm = allNodes.map(nd => [nd[0], nd[1], nd[2] || 1, nd[3] ? 1 : 0]);
      const lc = md.resourceLayerCounts && md.resourceLayerCounts[r.id];
      const surfaceCount = lc ? lc[0] : norm.filter(x => !x[3]).reduce((a, b) => a + b[2], 0);
      const undergroundCount = lc ? lc[1] : norm.filter(x => x[3]).reduce((a, b) => a + b[2], 0);
      const nodes = layer === 'surface' ? norm.filter(x => !x[3]) : (layer === 'underground' ? norm.filter(x => x[3]) : norm);
      return { nodes, boxes: [], rawCount: surfaceCount + undergroundCount, surfaceCount, undergroundCount, undergroundNote, mode: 'nodes' };
    }
    if (Array.isArray(r.dropCreatures) && r.dropCreatures.length && md.creatureBoxes) {
      const seen = new Set(); const union = [];
      r.dropCreatures.forEach(cid => {
        (md.creatureBoxes[cid] || []).forEach(b => {
          const k = b.join(',');
          if (!seen.has(k)) { seen.add(k); union.push(b); }
        });
      });
      if (union.length) {
        const counts = getLayerCountsForBoxes(union);
        const filtered = layer === 'surface' ? union.filter(b => !b[4]) : (layer === 'underground' ? union.filter(b => !!b[4]) : union);
        return { nodes: [], boxes: filtered.slice(0, 120), rawCount: union.length, surfaceCount: counts.surface, undergroundCount: counts.underground, undergroundNote, mode: 'drop_boxes' };
      }
    }
    return { nodes: [], boxes: [], rawCount: 0, surfaceCount: 0, undergroundCount: 0, undergroundNote, mode: 'fallback' };
  }
  function scoutResourcesNear(lon, lat, radius, mapData) {
    const md = mapData || window.CABALLUS_MAP_DATA;
    const rad = Math.max(1, parseFloat(radius) || 12);
    const r2 = rad * rad;
    const surface = {}, underground = {}, points = [];
    let totalSurface = 0, totalUnderground = 0;
    if (md && md.resourceNodes) {
      const priority = ['res_metal','res_crystal','res_obsidian','res_oil','res_silica','res_sulfur','res_blackpearl','res_gems','res_element','res_honey','res_rareflower','res_chitin','res_ambergris'];
      const keys = priority.filter(k => Array.isArray(md.resourceNodes[k]));
      Object.keys(md.resourceNodes).forEach(k => { if (!keys.includes(k) && Array.isArray(md.resourceNodes[k])) keys.push(k); });
      keys.forEach(rid => {
        md.resourceNodes[rid].forEach(nd => {
          const nlon = nd[0], nlat = nd[1], cnt = nd[2] || 1, u = nd[3] ? 1 : 0;
          const dx = nlon - lon, dy = nlat - lat;
          if ((dx * dx + dy * dy) <= r2) {
            if (u) { underground[rid] = (underground[rid] || 0) + cnt; totalUnderground += cnt; }
            else   { surface[rid] = (surface[rid] || 0) + cnt; totalSurface += cnt; }
            points.push({ lon: nlon, lat: nlat, resId: rid, n: cnt, u });
          }
        });
      });
    }
    const score = Math.round(
      (surface.res_metal || 0) * 3.0 +
      (surface.res_crystal || 0) * 2.5 +
      (surface.res_obsidian || 0) * 2.0 +
      (surface.res_oil || 0) * 1.5 +
      (surface.res_silica || 0) * 1.0
    );
    return { lon, lat, radius: rad, surface, underground, totalSurface, totalUnderground, score, points };
  }

  CREATURES.forEach(c => { c.img = IMAGES[c.id] || ''; });
  RESOURCES.forEach(r => { r.img = IMAGES[r.id] || ''; });

  window.ARK_DATA = {
    BIOMES, ZONES, PINS, CONTAINER_TO_ZONE, WEAPONS, FOODS, NARCS,
    CREATURES, RESOURCES, MAP_CATALOG, resolveMapKey, KIBBLE_RECIPES, SOUP_RECIPES, PLAYER_XP_TABLE, LEVELING_CRAFTS, LEVELING_TIPS, SADDLES,
    formatDuration, calcKO, calcTame, calcBreeding, calcXpRange,
    getCreatureById, getCreatureByBp, getResourceById,
    getSaddleForCreature, getKibbleRecipeForCreature,
    IMAGES, getImg, getLayerCountsForBoxes, getBoxesForCreature, getResourceMapOverlay, scoutResourcesNear
  };
})();

