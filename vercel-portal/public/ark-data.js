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
    egg_magma:     { name: 'Magmasaur Egg', aff: 450, food: 80, resId: null, img: 'https://ark.wiki.gg/images/thumb/Magmasaur_Egg.png/64px-Magmasaur_Egg.png' },
    veggie_cake:   { name: 'Sweet Vegetable Cake', aff: 600, food: 100, resId: null, img: 'https://ark.wiki.gg/images/thumb/Sweet_Vegetable_Cake.png/64px-Sweet_Vegetable_Cake.png' },
    beer:          { name: 'Beer Jar', aff: 400, food: 80, resId: null, img: 'https://ark.wiki.gg/images/thumb/Beer_Jar.png/64px-Beer_Jar.png' },
    broth:         { name: 'Broth of Enlightenment', aff: 500, food: 80, resId: null, img: 'https://ark.wiki.gg/images/thumb/Broth_of_Enlightenment.png/64px-Broth_of_Enlightenment.png' },
    deathworm_horn:{ name: 'Deathworm Horn', aff: 400, food: 80, resId: 'res_horn', img: 'https://ark.wiki.gg/images/thumb/Deathworm_Horn.png/64px-Deathworm_Horn.png' },
    sap:           { name: 'Sap', aff: 120, food: 30, resId: 'res_sap', img: 'https://ark.wiki.gg/images/thumb/Sap.png/64px-Sap.png' },
    rare_mushroom: { name: 'Rare Mushroom', aff: 90, food: 25, resId: 'res_rareshroom', img: 'https://ark.wiki.gg/images/thumb/Rare_Mushroom.png/64px-Rare_Mushroom.png' },
    angler_gel:    { name: 'AnglerGel', aff: 150, food: 30, resId: 'res_anglergel', img: 'https://ark.wiki.gg/images/thumb/AnglerGel.png/64px-AnglerGel.png' },
    egg_any:       { name: 'Eggs (Giga/Quetz/Rex best)', aff: 300, food: 50, resId: null, img: 'https://ark.wiki.gg/images/thumb/Rex_Egg.png/64px-Rex_Egg.png' },
    biotoxin_food: { name: 'Bio Toxin', aff: 180, food: 40, resId: 'res_biotoxin', img: 'https://ark.wiki.gg/images/thumb/Bio_Toxin.png/64px-Bio_Toxin.png' },
    mutagen:       { name: 'Mutagen', aff: 450, food: 100, resId: 'res_mutagen', img: 'https://ark.wiki.gg/images/thumb/Mutagen.png/64px-Mutagen.png' }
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

  // Complete searchable Resource Codex (57 resources with Dododex-ranked harvesters, crafting recipes & creature/node heatmap links)
  const HARVESTER_IMGS = {
    'Mammoth': 'https://ark.wiki.gg/images/thumb/Mammoth.png/64px-Mammoth.png',
    'Brontosaurus': 'https://ark.wiki.gg/images/thumb/Brontosaurus.png/64px-Brontosaurus.png',
    'Beelzebufo': 'https://ark.wiki.gg/images/thumb/Beelzebufo.png/64px-Beelzebufo.png',
    'Achatina': 'https://ark.wiki.gg/images/thumb/Achatina.png/64px-Achatina.png',
    'Megaloceros': 'https://ark.wiki.gg/images/thumb/Megaloceros.png/64px-Megaloceros.png',
    'Direwolf': 'https://ark.wiki.gg/images/thumb/Direwolf.png/64px-Direwolf.png',
    'Sabertooth': 'https://ark.wiki.gg/images/thumb/Sabertooth.png/64px-Sabertooth.png',
    'Mantis': 'https://ark.wiki.gg/images/thumb/Mantis.png/64px-Mantis.png',
    'Dunkleosteus': 'https://ark.wiki.gg/images/thumb/Dunkleosteus.png/64px-Dunkleosteus.png',
    'Moschops': 'https://ark.wiki.gg/images/thumb/Moschops.png/64px-Moschops.png',
    'Dire Bear': 'https://ark.wiki.gg/images/thumb/Dire_Bear.png/64px-Dire_Bear.png',
    'Gigantopithecus': 'https://ark.wiki.gg/images/thumb/Gigantopithecus.png/64px-Gigantopithecus.png',
    'Ovis': 'https://ark.wiki.gg/images/thumb/Ovis.png/64px-Ovis.png',
    'Roll Rat': 'https://ark.wiki.gg/images/thumb/Roll_Rat.png/64px-Roll_Rat.png',
    'Kairuku': 'https://ark.wiki.gg/images/thumb/Kairuku.png/64px-Kairuku.png'
  };

  function getHarvesterImg(h) {
    if (!h) return '';
    if (h.cid && IMAGES[h.cid]) return IMAGES[h.cid];
    return HARVESTER_IMGS[h.name] || '';
  }

  const RESOURCES = [
    { id:'res_metal', name:'Metal', category:'map', zones:['mountain','obsidian','redwoods'], harvesters:['nat_magmasaur','core_anky'], dropCreatures:['core_golem'], usedToTame:[],
      topHarvesters:[
        { name:'Magmasaur', cid:'nat_magmasaur', stars:5.0, note:'Top raw Metal & mobile forge' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.9, note:'85% Metal weight reduction; carry with Argy' },
        { name:'Dunkleosteus', cid:null, stars:4.4, note:'Best underwater Metal harvester' },
        { name:'Mantis', cid:null, stars:4.3, note:'Dual high-tier metal Picks' }
      ],
      whereToGet:'Rich gold/silver veins on mountain peaks, North Birch Ridge, cliffs, Obsidian Island, and caves.', tip:'Use an Anky carried by an Argentavis (50% weight reduction) or a Magmasaur.' },
    { id:'res_paste', name:'Cementing Paste', category:'craft', zones:['redwood_w','swamp','grassland'], harvesters:['core_beaver'], dropCreatures:[], usedToTame:[],
      mapSourceCreatures:['core_beaver'], mapSourceLabel:'Beaver Dam spawn boxes',
      recipe:'4x Chitin/Keratin + 8x Stone (Mortar & Pestle / Chem Bench) — or loot Giant Beaver Dams!',
      topHarvesters:[
        { name:'Giant Beaver (Dams)', cid:'core_beaver', stars:5.0, note:'Loot 100–600 per dam! Empty whole dam so it respawns' },
        { name:'Beelzebufo (Frog)', cid:null, stars:4.9, note:'Turns eaten bugs in Swamp Cave into instant Paste' },
        { name:'Achatina (Snail)', cid:null, stars:4.8, note:'Passive 100 Achatina Paste/hr (eats Veggie Cakes)' },
        { name:'Megatherium', cid:'core_megatherium', stars:4.3, note:'Fastest Chitin farm for crafting Paste' }
      ],
      whereToGet:'Loot Giant Beaver Dams in rivers/lakes (shown on Heatmap!), kill bugs with a Beelzebufo frog, keep tamed Achatinas, or craft from Chitin + Stone.',
      tip:'ALWAYS drop unwanted Wood out of Beaver Dams so they break and respawn fresh Paste dams!' },
    { id:'res_crystal', name:'Crystal', category:'map', zones:['mountain','snow','ab_grotto'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:[], usedToTame:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Highest yield & reduced carry weight' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.9, note:'Wide AoE smash on dense clusters' },
        { name:'Mantis', cid:null, stars:4.5, note:'High-tier Pick swings fast' }
      ],
      whereToGet:'Mountain peaks, Snow ridges, Volcanic slopes, and Aberration glowing caverns.', tip:'Also usable to tame Crystal Wyverns if you lack Primal Crystal.' },
    { id:'res_obsidian', name:'Obsidian', category:'map', zones:['obsidian','mountain'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:['core_golem'], usedToTame:[],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Best Obsidian yield & weight efficiency' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.8, note:'Clears volcanic clusters quickly' },
        { name:'Mantis', cid:null, stars:4.4, note:'Strong with ascendant Pick' }
      ],
      whereToGet:'NE Volcanic/Obsidian coast, volcanic slopes, and high mountain peaks.', tip:'Pair 2x Obsidian + 2x Cementing Paste in a Fabricator for hard Polymer.' },
    { id:'res_oil', name:'Oil', category:'map', zones:['snow','deep_ocean','ocean'], harvesters:['core_anky','core_basilo'], dropCreatures:['core_basilo'], usedToTame:[],
      topHarvesters:[
        { name:'Basilosaurus', cid:'core_basilo', stars:5.0, note:'Passively generates free Oil in inventory!' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.8, note:'Smacks snow-shore & seabed oil rocks' },
        { name:'Dunkleosteus', cid:null, stars:4.7, note:'Fastest underwater oil rock farmer' }
      ],
      whereToGet:'Northern Snow shoreline rocks, underwater oil seeps, oil veins, and tamed Basilosaurus inventory.', tip:'Cook 6x Oil + 5x Hide in a Forge for Gasoline.' },
    { id:'res_silica', name:'Silica Pearls', category:'map', zones:['ocean','redwood_w','snow'], harvesters:['core_angler'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Anglerfish', cid:'core_angler', stars:5.0, note:'Insane pearl yield — #1 in ARK' },
        { name:'Phoenix', cid:'nat_phoenix', stars:4.1, note:'Poops Silica Pearls passively' },
        { name:'Giant Beaver (Dams)', cid:'core_beaver', stars:4.0, note:'Bonus pearls inside Beaver Dams' }
      ],
      whereToGet:'Ocean floor clams, shallow cold northern water, riverbeds, and Giant Beaver Dams.', tip:'An Anglerfish harvests thousands in minutes.' },
    { id:'res_blackpearl', name:'Black Pearls', category:'map', zones:['deep_ocean','ab_grotto'], harvesters:['nat_gacha'], dropCreatures:['nat_alpha_sea','nat_deathworm','core_tuso'], usedToTame:['core_tuso'],
      topHarvesters:[
        { name:'Gacha', cid:'nat_gacha', stars:5.0, note:'Infinite passive Black Pearl crystals' },
        { name:'Tusoteuthis', cid:'core_tuso', stars:4.7, note:'Hunts Alpha sea mobs & Eurypterids' },
        { name:'Basilosaurus', cid:'core_basilo', stars:4.4, note:'Shock-immune Alpha killer' }
      ],
      whereToGet:'Deep ocean trenches, underwater caves, Alpha Mosa/Tuso, Deathworms, Eurypterids, and Gachas.', tip:'Needed in bulk (50/feed) to tame Tusoteuthis.' },
    { id:'res_polymer', name:'Polymer (Hard)', category:'craft', zones:['obsidian','mountain'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'2x Obsidian + 2x Cementing Paste (Fabricator / Tek Replicator)',
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Farms the Obsidian half' },
        { name:'Giant Beaver (Dams)', cid:'core_beaver', stars:4.9, note:'Farms the Cementing Paste half' },
        { name:'Achatina (Snail)', cid:null, stars:4.7, note:'Makes free Paste + Organic Polymer' }
      ],
      whereToGet:'Crafted inside a Fabricator from 2x Obsidian + 2x Cementing Paste. Never spoils!', tip:'For cheaper bulk crafting, substitute Organic Polymer (counts 1:1 in most recipes).' },
    { id:'res_orgpoly', name:'Organic Polymer', category:'drop', zones:['snow','swamp','desert'], harvesters:['core_bary','core_argy'], dropCreatures:['nat_deathworm'], usedToTame:[],
      topHarvesters:[
        { name:'Moschops', cid:null, stars:5.0, note:'Huge bonus yield on Kairuku/Mantis corpses' },
        { name:'Dire Bear', cid:null, stars:4.7, note:'Fast & safe Mantis/penguin killer' },
        { name:'Achatina (Snail)', cid:null, stars:4.5, note:'Generates passively in inventory' },
        { name:'Kairuku', cid:null, stars:4.3, note:'Primary snow target (harvest with Club!)' }
      ],
      whereToGet:'Kairuku penguins (Snow), Hesperornis, Mantis & Deathworms (Desert), Karkinos, and Organic Polymer plants on some maps.', tip:'Hit penguin corpses with a Wooden Club for max early yield; use Soap to store Polymer permanently!' },
    { id:'res_electronics', name:'Electronics', category:'craft', zones:['ocean','mountain'], harvesters:[], dropCreatures:['dlc_enforcer','dlc_scout'], usedToTame:[],
      recipe:'3x Silica Pearls + 1x Metal Ingot (Fabricator / Tek Replicator)',
      topHarvesters:[
        { name:'Anglerfish', cid:'core_angler', stars:5.0, note:'Farms the Silica Pearls fast' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.9, note:'Farms the Metal Ore fast' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.7, note:'Smelts Metal Ingots on the move' }
      ],
      whereToGet:'Crafted in a Fabricator (3x Silica Pearls + 1x Metal Ingot), or kill Tek dinos, Enforcers, and Scouts.', tip:'Tame an Anglerfish once and you will never run short of Electronics.' },
    { id:'res_chitin', name:'Chitin / Keratin', category:'drop', zones:['swamp','redwoods','desert'], harvesters:['core_megatherium'], dropCreatures:[], usedToTame:['dlc_sinomacrops'],
      topHarvesters:[
        { name:'Megatherium', cid:'core_megatherium', stars:5.0, note:'Bug-killer buff = massive Chitin!' },
        { name:'Sabertooth', cid:null, stars:4.6, note:'Strong cave chitin/keratin gatherer' },
        { name:'Direwolf', cid:null, stars:4.5, note:'High melee cave clearer' },
        { name:'Beelzebufo', cid:null, stars:4.3, note:'Auto-converts bugs straight to Paste' }
      ],
      whereToGet:'Bugs, Scorpions, Meganeura, Mantis, Trilobites, and Keratin shells (Trike/Stego/Turtle).', tip:'Keep Chitin in your last hotbar slot to passively tame Sinomacrops.' },
    { id:'res_wood', name:'Wood', category:'map', zones:['redwoods','grassland','swamp'], harvesters:['core_theri','core_beaver'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Castoroides (Beaver)', cid:'core_beaver', stars:5.0, note:'50% Wood weight reduction & auto-harvests' },
        { name:'Mammoth', cid:null, stars:4.9, note:'75% Wood weight reduction — #1 hauler' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.8, note:'Insane Wood/sec with Delicates level' },
        { name:'Roll Rat', cid:null, stars:4.7, note:'80% Wood weight reduction' }
      ],
      whereToGet:'Every tree across Redwoods, Grasslands, Forests, and Swamp.', tip:'Also grinds inside an Industrial Grinder into Thatch + huge AFK XP!' },
    { id:'res_thatch', name:'Thatch', category:'map', zones:['grassland','steppe','redwoods'], harvesters:['core_stego','core_trike'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Megaloceros', cid:null, stars:5.0, note:'#1 Thatch farmer in ARK (male antlers)' },
        { name:'Brontosaurus', cid:null, stars:4.8, note:'Massive tail swipe clears whole groves' },
        { name:'Triceratops', cid:'core_trike', stars:4.5, note:'Best early-game starter gatherer' },
        { name:'Stegosaurus', cid:'core_stego', stars:4.5, note:'Heavy plate mode boosts Thatch yield' }
      ],
      whereToGet:'Harvest trees with a Pick (or grind Wood in an Industrial Grinder for 1:1 Thatch).', tip:'Use Thatch as fuel in Cooking Pots so Wood Charcoal does not turn recipes into Dye!' },
    { id:'res_stone', name:'Stone', category:'map', zones:['mountain','steppe','grassland'], harvesters:['core_doed','nat_magmasaur'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Doedicurus', cid:'core_doed', stars:5.0, note:'75% Stone weight reduction & auto-smashes!' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.8, note:'Strong AoE alternative to Doedicurus' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.2, note:'Solid backup when mining metal' }
      ],
      whereToGet:'Boulders everywhere, riverbanks, beaches, and cliffs.', tip:'Carry a Doedicurus with an Argentavis for effortless Stone runs.' },
    { id:'res_flint', name:'Flint', category:'map', zones:['mountain','steppe','grassland'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Best Flint farmer on river & cliff boulders' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.8, note:'Huge yield from rocks & stone' },
        { name:'Mantis', cid:null, stars:4.4, note:'High-tier metal Picks shred boulders' }
      ],
      whereToGet:'Harvest boulders with a Pick/Anky, or grind Stone inside an Industrial Grinder (1 Stone → 1 Flint).', tip:'Flint + Stone = Sparkpowder; Flint + Wood = Arrows.' },
    { id:'res_fiber', name:'Fiber', category:'map', zones:['grassland','steppe','swamp'], harvesters:['core_theri'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Thousands of Fiber in seconds!' },
        { name:'Gigantopithecus', cid:null, stars:4.8, note:'Wander mode auto-gathers Fiber passively' },
        { name:'Dire Bear', cid:null, stars:4.6, note:'Fast sprint-sweeping through bushes' },
        { name:'Moschops', cid:null, stars:4.4, note:'Great early saddle-free Fiber farmer' }
      ],
      whereToGet:'Hand-pick any bush early, switch to Metal Sickle, then Therizinosaur.', tip:'Pump Delicate Harvesting levels on a Therizinosaur for obscene Fiber stacks.' },
    { id:'res_berries', name:'Berries (Mejoberry / All)', category:'map', zones:['grassland','steppe','swamp'], harvesters:['core_stego','core_trike'], dropCreatures:[], usedToTame:['core_stego','core_trike','core_doed'],
      topHarvesters:[
        { name:'Brontosaurus', cid:null, stars:5.0, note:'One tail swing clears an entire field' },
        { name:'Stegosaurus', cid:'core_stego', stars:4.8, note:'Early-mid king (toggle Hardened Plate)' },
        { name:'Triceratops', cid:'core_trike', stars:4.5, note:'Best starter berry & Narcoberry farmer' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.5, note:'Huge yield in Delicate mode' }
      ],
      whereToGet:'Bushes across every grassland, forest, swamp, and shoreline.', tip:'Keep Narcoberries for Narcotics and Mejoberries for Kibble & herbivore taming.' },
    { id:'res_hide', name:'Hide', category:'drop', zones:['grassland','redwoods','mountain'], harvesters:['core_rex','core_thyla'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Power Harvesting mode = tons of Hide!' },
        { name:'Direwolf', cid:null, stars:4.7, note:'Strong early/mid Hide & Pelt gatherer' },
        { name:'Sabertooth', cid:null, stars:4.6, note:'High hide multiplier on corpses' },
        { name:'Rex', cid:'core_rex', stars:4.4, note:'Easy bulk farming on meat runs' }
      ],
      whereToGet:'Harvest almost any creature corpse (highest from large herbivores, Brontos, Rexes & Ovis).', tip:'You will need thousands of Hide for Ascendant saddles — breed a Power Theri.' },
    { id:'res_pelt', name:'Pelt / Hair / Wool', category:'drop', zones:['snow','grassland'], harvesters:['core_thyla','core_megatherium'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Ovis (Sheep)', cid:null, stars:5.0, note:'Shear alive with Scissors for infinite Wool!' },
        { name:'Direwolf', cid:null, stars:4.8, note:'Best corpse Pelt harvester' },
        { name:'Sabertooth', cid:null, stars:4.7, note:'Strong Pelt bonus on snow mobs' },
        { name:'Thylacoleo', cid:'core_thyla', stars:4.5, note:'Fast snow hunter for Mammoths/Rhinos' }
      ],
      whereToGet:'Kill Mammoths, Megaloceros, Direwolves, Yutys & Rhinos in Snow — or shear tamed Ovis for Wool (counts as Pelt).', tip:'Used for Fur Armor and Bug Repellant.' },
    { id:'res_meat', name:'Raw Meat', category:'drop', zones:['grassland','redwoods','mountain'], harvesters:['core_rex','dlc_carcha'], dropCreatures:[], usedToTame:['core_rex','core_argy'],
      topHarvesters:[
        { name:'Carcharodontosaurus', cid:'dlc_carcha', stars:5.0, note:'Fastest meat run killer in ARK' },
        { name:'Giganotosaurus', cid:'core_giga', stars:4.9, note:'Clears whole mountains in seconds' },
        { name:'Rex', cid:'core_rex', stars:4.6, note:'Reliable boss-army meat farmer' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.3, note:'Great when leveled in Power' }
      ],
      whereToGet:'Harvest any land dino corpse.', tip:'Split meat stacks to spoil rapidly for mass Narcotic crafting!' },
    { id:'res_prime', name:'Raw Prime Meat', category:'drop', zones:['mountain','grassland','swamp'], harvesters:['core_rex','core_giga'], dropCreatures:[], usedToTame:['core_rex','core_argy','core_spino'],
      topHarvesters:[
        { name:'Giganotosaurus', cid:'core_giga', stars:5.0, note:'Massive Prime yield on large dinos' },
        { name:'Rex', cid:'core_rex', stars:4.7, note:'Easy Paracer/Bronto/Stego hunter' },
        { name:'Spinosaur', cid:'core_spino', stars:4.6, note:'Great for Prime Meat & Prime Fish' }
      ],
      whereToGet:'Large creatures: Bronto, Paracer, Stego, Trike (small chance), Rex, Spino, Alpha dinos & baby dinos.', tip:'Keep inside a Preserving Bin/Fridge or cook into Jerky for Kibble.' },
    { id:'res_mutton', name:'Raw Mutton', category:'drop', zones:['snow','grassland','mountain'], harvesters:['core_theri','core_rex'], dropCreatures:[], usedToTame:['core_rex','core_argy','nat_griffin'],
      topHarvesters:[
        { name:'Ovis (Slaughter)', cid:null, stars:5.0, note:'Only creature that drops Raw Mutton!' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.9, note:'Power mode multiplies Mutton massively' },
        { name:'Sabertooth', cid:null, stars:4.6, note:'High corpse harvest multiplier' }
      ],
      whereToGet:'Harvest wild or tamed Ovis (sheep) — higher HP on the Ovis = MORE Raw Mutton!', tip:'Best non-kibble carnivore taming food in ARK (beats Raw Prime Meat!).' },
    { id:'res_fish', name:'Raw Fish Meat', category:'drop', zones:['ocean','redwood_w','swamp'], harvesters:['core_bary','core_spino'], dropCreatures:[], usedToTame:['core_bary','core_spino'],
      topHarvesters:[
        { name:'Spinosaur', cid:'core_spino', stars:5.0, note:'Crushes fish & gets water speed buff' },
        { name:'Baryonyx', cid:'core_bary', stars:4.8, note:'Fastest river fish harvester' },
        { name:'Basilosaurus', cid:'core_basilo', stars:4.5, note:'Safe deep ocean fish runs' }
      ],
      whereToGet:'Coelacanth, Sabertooth Salmon, Megalodon, Leedsichthys & ocean fish.', tip:'Essential for taming & feeding Baryonyx, Spinos, Otters & Pelagornis.' },
    { id:'res_charcoal', name:'Charcoal', category:'craft', zones:['grassland','obsidian'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'Burn Wood in Campfire, Refining Forge, or Industrial Forge (1 Wood → 1 Charcoal)',
      topHarvesters:[
        { name:'Castoroides (Beaver)', cid:'core_beaver', stars:5.0, note:'Farms the Wood fastest' },
        { name:'Mammoth', cid:null, stars:4.9, note:'Best Wood weight reduction' }
      ],
      whereToGet:'Leftover byproduct of burning Wood inside any Campfire or Forge (or burnt volcanic trees on Scorched/Rag).', tip:'Burn Wood in an Industrial Forge for huge bulk Charcoal to feed Gunpowder crafting.' },
    { id:'res_sparkpowder', name:'Sparkpowder', category:'craft', zones:['mountain','steppe'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'2x Flint + 1x Stone → 2x Sparkpowder (Mortar & Pestle / Chem Bench)',
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Farms the Flint' },
        { name:'Doedicurus', cid:'core_doed', stars:5.0, note:'Farms the Stone' }
      ],
      whereToGet:'Crafted in Mortar & Pestle or Chemistry Bench (4x faster!).', tip:'Best fuel for Preserving Bins and Cooking Pots (never makes Charcoal/Dye!).' },
    { id:'res_gunpowder', name:'Gunpowder', category:'craft', zones:['mountain','grassland'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'1x Sparkpowder + 1x Charcoal → 1x Gunpowder (Mortar & Pestle / Chem Bench)',
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:4.9, note:'Farms Flint for Sparkpowder' },
        { name:'Doedicurus', cid:'core_doed', stars:4.9, note:'Farms Stone for Sparkpowder' },
        { name:'Mammoth', cid:null, stars:4.8, note:'Farms Wood for Charcoal' }
      ],
      whereToGet:'Crafted in Mortar & Pestle or Chemistry Bench.', tip:'Required for all Rifle Ammo, Turrets, C4, and Rockets.' },
    { id:'res_gasoline', name:'Gasoline', category:'craft', zones:['snow','ocean'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'6x Oil + 5x Hide → 5x Gasoline (Refining Forge / Industrial Forge)',
      topHarvesters:[
        { name:'Basilosaurus', cid:'core_basilo', stars:5.0, note:'Passive Oil while swimming' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.8, note:'Bulk Hide via Power Harvesting' }
      ],
      whereToGet:'Smelt 6x Oil + 5x Hide inside a Refining Forge or Industrial Forge (takes 30s per 5 Gasoline).', tip:'Powers Fabricator, Chemistry Bench, Industrial Forge/Grill/Grinder & Tropeo jetpack.' },
    { id:'res_narcotic', name:'Narcotic', category:'craft', zones:['grassland','swamp'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'5x Narcoberry + 1x Spoiled Meat → 1x Narcotic (Mortar & Pestle / Chem Bench)',
      topHarvesters:[
        { name:'Brontosaurus', cid:null, stars:5.0, note:'Massive Narcoberry hauls' },
        { name:'Stegosaurus', cid:'core_stego', stars:4.8, note:'Best mid-game berry farmer' },
        { name:'Rex', cid:'core_rex', stars:4.6, note:'Bulk Raw Meat to spoil' }
      ],
      whereToGet:'Crafted in Mortar & Pestle (2.0 base XP each!) or Chemistry Bench (8.0 XP per 4x cycle).', tip:'#1 early-mid AFK leveling craft AND core ingredient for Tranq Arrows/Darts.' },
    { id:'res_stimulant', name:'Stimulant', category:'craft', zones:['grassland','steppe'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'5x Stimberry + 2x Sparkpowder → 1x Stimulant (Mortar & Pestle / Chem Bench)',
      topHarvesters:[
        { name:'Brontosaurus', cid:null, stars:5.0, note:'Huge Stimberry stacks' },
        { name:'Stegosaurus', cid:'core_stego', stars:4.7, note:'Fast early berry sweeps' }
      ],
      whereToGet:'Crafted in Mortar & Pestle or Chemistry Bench.', tip:'Used in Battle Tartare, Calien Soup, Enduro Stew, Energy Brew, Mindwipe & Veggie Cakes!' },
    { id:'res_biotoxin', name:'Bio Toxin', category:'drop', zones:['ocean','deep_ocean'], harvesters:['core_basilo'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Basilosaurus', cid:'core_basilo', stars:5.0, note:'100% immune to jellyfish shock!' },
        { name:'Tusoteuthis', cid:'core_tuso', stars:4.7, note:'Huge reach safely clears swarms' }
      ],
      whereToGet:'Kill Cnidaria jellyfish in the ocean (best with a shock-immune Basilosaurus!).', tip:'2x stronger than Narcotic (80 torpor vs 40) & crafts Shocking Tranq Darts!' },
    { id:'res_gems', name:'Green / Blue / Red Gems', category:'map', zones:['ab_grotto'], harvesters:['core_anky','nat_gacha'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Highest raw crystal-cluster yield' },
        { name:'Gacha', cid:'nat_gacha', stars:4.8, note:'Produces all 3 Gem colors passively' },
        { name:'Roll Rat', cid:null, stars:4.5, note:'Digs up free gems when burrowing' }
      ],
      whereToGet:'Underground Aberration domes (Caballus tree stump entrance near 64.4 / 44.0) or Gacha crystals.', tip:'Use Gas + Gems for Hazard Suits, Climbing Picks, Gliders & Rock Drake saddles.' },
    { id:'res_element', name:'Element Ore / Shards', category:'map', zones:['ab_grotto','obsidian'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:[], usedToTame:['dlc_astrodelphis','nat_ferox'],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Mines Element Veins & Shard nodes' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.9, note:'Lava-immune Element farmer' },
        { name:'Mantis', cid:null, stars:4.6, note:'Great on Element Shard crystals' }
      ],
      whereToGet:'Endgame Aberration caverns, Magma Cave, Boss arena drops, and Charge Node crafting (1,000 Dust = 1 Element).', tip:'Also required to tame Astrodelphis & transform Ferox.' },
    { id:'res_el_dust', name:'Element Dust', category:'drop', zones:['mountain','obsidian','ab_grotto'], harvesters:['nat_gacha'], dropCreatures:['dlc_enforcer','dlc_scout'], usedToTame:[],
      topHarvesters:[
        { name:'Gacha', cid:'nat_gacha', stars:5.0, note:'Dedicated Element Dust Gachas = infinite Element' },
        { name:'Enforcer / Tek Dinos', cid:'dlc_enforcer', stars:4.5, note:'Kill & harvest with high-tier Pick/Chainsaw' }
      ],
      whereToGet:'Kill wild Enforcers/Scouts, Tek dinos (Rex/Stego/Raptor/Parasaur), or breed Element Dust Gachas.', tip:'1,000 Dust crafts 1 Unstable Element.' },
    { id:'res_sulfur', name:'Sulfur', category:'map', zones:['desert','obsidian'], harvesters:['core_anky','nat_magmasaur'], dropCreatures:['core_golem'], usedToTame:['core_golem','nat_phoenix','nat_magmasaur'],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'Top yield on yellow sulfur rocks' },
        { name:'Magmasaur', cid:'nat_magmasaur', stars:4.8, note:'Clears desert/lava clusters fast' }
      ],
      whereToGet:'Yellow rocky deposits across Desert / Black Wideness, Volcanic slopes, and Rock Elementals.', tip:'Primary food for taming Rock Elementals & feeding Phoenix.' },
    { id:'res_clay', name:'Clay', category:'craft', zones:['desert','steppe'], harvesters:['core_doed'], dropCreatures:[], usedToTame:[],
      recipe:'2x Sand + 1x Cactus Sap (Mortar & Pestle) — or mine Clay deposits on Rag/Valguero',
      topHarvesters:[
        { name:'Doedicurus', cid:'core_doed', stars:5.0, note:'Farms the Sand component fast' },
        { name:'Mantis', cid:null, stars:4.6, note:'Harvests Cactus Sap & Clay veins' }
      ],
      whereToGet:'Crafted from 2x Sand + 1x Cactus Sap, or mined directly on Ragnarok/Valguero.', tip:'Used in Adobe structures and Rock Elemental saddles!' },
    { id:'res_salt', name:'Raw Salt', category:'map', zones:['desert','obsidian'], harvesters:['core_anky','core_doed'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Ankylosaurus', cid:'core_anky', stars:5.0, note:'High yield on white salt deposits' },
        { name:'Doedicurus', cid:'core_doed', stars:4.6, note:'Good secondary option' }
      ],
      whereToGet:'White crystalline salt rocks in Desert / Salt Flats / Volcanic areas.', tip:'Combine with Sulfur in Mortar & Pestle for Preserving Salt (doubles spoil timers!).' },
    { id:'res_sand', name:'Sand', category:'map', zones:['desert','steppe'], harvesters:['core_doed'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Doedicurus', cid:'core_doed', stars:5.0, note:'Massive Sand from desert boulders' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.4, note:'Decent secondary harvester' }
      ],
      whereToGet:'Yellow/tan sandstone rocks in the Desert / Black Wideness biome.', tip:'Pair with Cactus Sap to craft Clay for Adobe & Rock Golem saddles.' },
    { id:'res_cactus', name:'Cactus Sap', category:'map', zones:['desert','steppe'], harvesters:['core_theri'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Mantis', cid:null, stars:4.9, note:'Fastest cactus chopper with high-tier Hatchet' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.7, note:'Quickly clears cactus patches' }
      ],
      whereToGet:'Harvest cacti across Desert / Steppe biomes (shown on Heatmap!).', tip:'Key ingredient for Cactus Broth (reduces wild dino aggro!) and Clay.' },
    { id:'res_sap', name:'Sap (Redwood Tree Sap)', category:'map', zones:['redwoods'], harvesters:['nat_gacha'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Gacha', cid:'nat_gacha', stars:5.0, note:'Passive Sap without tree taps!' },
        { name:'Tree Sap Tap', cid:null, stars:4.7, note:'Place on giant Redwood trunks (20 Sap/tap)' }
      ],
      whereToGet:'Tree Sap Taps attached to huge Redwood trunks, Joshua trees in Desert, or Sap Gachas.', tip:'Required for Sweet Vegetable Cakes & Superior Kibble!' },
    { id:'res_silk', name:'Silk', category:'map', zones:['desert','steppe'], harvesters:['core_theri'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Tons of Silk from purple flowers' },
        { name:'Moschops', cid:null, stars:4.6, note:'Great early alternative' }
      ],
      whereToGet:'Purple flowers in Desert / Steppe biomes and Lymantria moths.', tip:'Used in Desert Armor, Whips, Tents & Gasbags saddles.' },
    { id:'res_honey', name:'Giant Bee Honey', category:'map', zones:['redwoods'], harvesters:['core_argy'], dropCreatures:[], usedToTame:['dlc_andrewsarchus'],
      topHarvesters:[
        { name:'Dire Bear', cid:null, stars:5.0, note:'Swipes hives with 3x yield & immune to bees!' },
        { name:'Moschops', cid:null, stars:4.5, note:'High bonus from broken hives' }
      ],
      whereToGet:'Giant Beehives on Redwood tree trunks & cliff walls (use Ghillie + Bug Repellant or a Dire Bear!).', tip:'Essential to tame Andrewsarchus, Extraordinary Kibble & Sweet Vegetable Cakes.' },
    { id:'res_rareflower', name:'Rare Flower', category:'map', zones:['swamp','snow'], harvesters:['core_stego','core_theri','dlc_megachelon'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Clears swamp cattails in seconds' },
        { name:'Megachelon', cid:'dlc_megachelon', stars:4.8, note:'Generates Rare Flowers passively on back' },
        { name:'Giant Beaver (Dams)', cid:'core_beaver', stars:4.5, note:'Bonus stacks inside Beaver Dams' },
        { name:'Brontosaurus', cid:null, stars:4.4, note:'Giant swamp sweep' }
      ],
      whereToGet:'Swamp cattails, mountain red bushes, Beaver dams, and Megachelon back.', tip:'Used in Exceptional Kibble, Battle Tartare, Mindwipe & Lesser Antidote.' },
    { id:'res_rareshroom', name:'Rare Mushroom', category:'map', zones:['swamp','redwoods','ab_grotto'], harvesters:['core_stego','core_theri','dlc_megachelon'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Best yield on swamp mangrove trees' },
        { name:'Ankylosaurus', cid:'core_anky', stars:4.8, note:'Bonus mushrooms while mining Crystal' },
        { name:'Megachelon', cid:'dlc_megachelon', stars:4.7, note:'Generates Rare Mushrooms passively' }
      ],
      whereToGet:'Swamp mangrove trees, crystal nodes, Aberration mushrooms, Beaver Dams, and Megachelon back.', tip:'Used in Superior Kibble, Shadow Steak, Mindwipe & Lesser Antidote.' },
    { id:'res_anglergel', name:'AnglerGel', category:'drop', zones:['deep_ocean'], harvesters:['core_basilo','core_angler'], dropCreatures:['core_angler'], usedToTame:[],
      mapSourceCreatures:['core_angler'], mapSourceLabel:'Anglerfish spawn boxes',
      topHarvesters:[
        { name:'Basilosaurus', cid:'core_basilo', stars:5.0, note:'Safest deep-sea Anglerfish hunter' },
        { name:'Tusoteuthis', cid:'core_tuso', stars:4.8, note:'Strong harvest & massive range' }
      ],
      whereToGet:'Kill & harvest Anglerfish in deep ocean trenches (spawn boxes shown on Heatmap!).', tip:'Long-lasting blue fuel for Standing Torches & Electric Prod ammo.' },
    { id:'res_leechblood', name:'Leech Blood', category:'drop', zones:['swamp'], harvesters:['core_bary','core_spino'], dropCreatures:[], usedToTame:[],
      topHarvesters:[
        { name:'Baryonyx', cid:'core_bary', stars:5.0, note:'Clears swamp leeches safely' },
        { name:'Therizinosaur', cid:'core_theri', stars:4.8, note:'High harvest multiplier on leeches' }
      ],
      whereToGet:'Kill Leeches (and Deathworms drop Horns which substitute!) in Swamps.', tip:'Used in Lesser Antidote (cures Swamp Fever!) and Fishing Rod bait.' },
    { id:'res_absorbent', name:'Absorbent Substrate', category:'craft', zones:['ocean','swamp'], harvesters:[], dropCreatures:[], usedToTame:[],
      recipe:'8x Black Pearls + 8x Sap + 8x Oil (Fabricator)',
      topHarvesters:[
        { name:'Gacha', cid:'nat_gacha', stars:5.0, note:'Farms Black Pearls + Sap passively' },
        { name:'Basilosaurus', cid:'core_basilo', stars:4.8, note:'Generates Oil passively' }
      ],
      whereToGet:'Crafted in a Fabricator from 8x Black Pearls + 8x Sap + 8x Oil.', tip:'Used for Gas Masks and Night Vision Goggles.' },
    { id:'res_horn', name:'Deathworm / Rhino Horn', category:'drop', zones:['desert','snow'], harvesters:['core_rex','core_giga'], dropCreatures:['nat_deathworm'], usedToTame:[],
      mapSourceCreatures:['nat_deathworm'], mapSourceLabel:'Deathworm spawn boxes',
      topHarvesters:[
        { name:'Giganotosaurus', cid:'core_giga', stars:5.0, note:'Shreds Deathworms in seconds' },
        { name:'Rex', cid:'core_rex', stars:4.7, note:'Strong Woolly Rhino & worm hunter' }
      ],
      whereToGet:'Kill Deathworms in the Desert (spawn boxes shown on Heatmap!) or Woolly Rhinos in Snow.', tip:'Essential for Broth of Enlightenment (+50% XP!), Lesser Antidote & Mantis taming.' },
    { id:'res_wyvernmilk', name:'Wyvern Milk', category:'drop', zones:['obsidian'], harvesters:['nat_griffin','core_argy'], dropCreatures:['nat_firewyvern'], usedToTame:[],
      mapSourceCreatures:['nat_firewyvern'], mapSourceLabel:'Fire Wyvern spawn boxes',
      topHarvesters:[
        { name:'Griffin', cid:'nat_griffin', stars:5.0, note:'Lures female Wyverns cleanly into trap' },
        { name:'Snow Owl', cid:'nat_snowowl', stars:4.6, note:'Heals trapped flyer & scouts alphas' }
      ],
      whereToGet:'KO wild female Fire/Lightning/Poison Wyverns (5x Milk) or kill Alpha Fire Wyverns (50x Milk).', tip:'Only food baby classic Wyverns eat! Store with Preserving Salt to double spoil timer.' },
    { id:'res_bloodpack', name:'Blood Pack', category:'craft', zones:['grassland','obsidian','ab_grotto'], harvesters:[], dropCreatures:[], usedToTame:['dlc_desmodus','nat_bloodstalker'],
      recipe:'Use Blood Extraction Syringe on yourself (press Attack)',
      whereToGet:'Crafted using a Blood Extraction Syringe on yourself (press Attack) — or harvest with a Desmodus.', tip:'Bring 40–100+ packs when taming Desmodus or Bloodstalkers.' },
    { id:'res_kibble', name:'Kibble (All Tiers)', category:'craft', zones:['grassland'], harvesters:[], dropCreatures:[], usedToTame:['core_rex','core_giga','core_argy','nat_managarmr','nat_griffin','nat_yuty'],
      recipe:'Fertilized Egg + Crops/Jerky/Honey + Berries + Fiber + Water (Cooking Pot / Industrial Cooker)',
      whereToGet:'Craft in S+ Industrial Cooker (see exact recipes inside the Dododex tab!).', tip:'Saves huge time and gives near-100% taming effectiveness (+49% bonus levels).' },
    // --- Custom Added Game.ini Drop Resources ---
    { id:'res_mutagel', name:'Mutagel (Custom Drop)', category:'drop', zones:['redwood_w','swamp','ab_grotto','mountain','deep_ocean'], harvesters:[],
      dropCreatures:['dlc_shadowmane','nat_alphas','nat_alpha_sea'], usedToTame:['dlc_voidwyrm'],
      topHarvesters:[
        { name:'Shadowmane', cid:'dlc_shadowmane', stars:5.0, note:'Drops 5–15 Mutagel per kill' },
        { name:'Alpha Rex / Carno / Raptor', cid:'nat_alphas', stars:4.9, note:'Drops 10–50 Mutagel' },
        { name:'Alpha Mosa / Tuso', cid:'nat_alpha_sea', stars:4.9, note:'Drops 25–50 Mutagel' }
      ],
      whereToGet:'CUSTOM SERVER DROP: Shadowmanes (5-15), Alpha Raptor (10-25), Alpha Carno (15-30), Alpha Rex/Mosa/Tuso (25-50).',
      tip:'Primary food required to tame Voidwyrms!' },
    { id:'res_mutagen', name:'Mutagen (Custom Drop)', category:'drop', zones:['mountain','obsidian','deep_ocean'], harvesters:[],
      dropCreatures:['nat_alphas','nat_alpha_sea'], usedToTame:[],
      topHarvesters:[
        { name:'Alpha Rex / Carno', cid:'nat_alphas', stars:5.0, note:'Drops 1–5 Mutagen per kill' },
        { name:'Alpha Mosa / Tuso', cid:'nat_alpha_sea', stars:5.0, note:'Drops 2–5 Mutagen per kill' }
      ],
      whereToGet:'CUSTOM SERVER DROP: Alpha Carno (1-2), Alpha Rex (2-5), Alpha Mosa (2-5), Alpha Tuso (2-5).',
      tip:'Permanently boosts your best dinos (+20 base stat levels).' },
    { id:'res_venom', name:'Nameless Venom (Custom Drop)', category:'drop', zones:['ab_grotto','swamp','obsidian'], harvesters:[],
      dropCreatures:['nat_boa','nat_seeker','nat_basilisk'], usedToTame:['nat_rockdrake'],
      topHarvesters:[
        { name:'Basilisk', cid:'nat_basilisk', stars:5.0, note:'Drops 3–6 Nameless Venom' },
        { name:'Seeker', cid:'nat_seeker', stars:4.6, note:'Drops 2–4 Nameless Venom' },
        { name:'Titanoboa', cid:'nat_boa', stars:4.4, note:'Drops 1–3 Nameless Venom' }
      ],
      whereToGet:'CUSTOM SERVER DROP: Titanoboa (1-3), Seeker (2-4), Basilisk (3-6).',
      tip:'Required to feed and raise baby Rock Drakes!' },
    { id:'res_gas', name:'Congealed & Condensed Gas (Custom Drop)', category:'drop', zones:['desert','grassland'], harvesters:[],
      dropCreatures:['nat_gasbags'], usedToTame:[],
      topHarvesters:[
        { name:'Gasbags', cid:'nat_gasbags', stars:5.0, note:'Drops 15–35 Congealed + 10–25 Condensed Gas' }
      ],
      whereToGet:'Gas Veins on Fjordur/Valguero/Crystal Isles + CUSTOM SERVER DROP on Caballus: Gasbags drop 15-35 Congealed Gas Ball + 10-25 Condensed Gas.',
      tip:'Used for Hazard Suits, Cryofridges, Gas Mask & Extinction gear.' },
    { id:'res_fungal', name:'Fungal Wood (Custom Drop)', category:'drop', zones:['redwoods','grassland'], harvesters:[],
      dropCreatures:['core_thyla','core_theri'], usedToTame:[],
      topHarvesters:[
        { name:'Therizinosaur', cid:'core_theri', stars:5.0, note:'Drops 40–100 Fungal Wood' },
        { name:'Thylacoleo', cid:'core_thyla', stars:4.8, note:'Drops 30–75 Fungal Wood' }
      ],
      whereToGet:'CUSTOM SERVER DROP: Thylacoleo (30-75) and Therizinosaur (40-100).',
      tip:'Used in Aberration saddles, Zipline & Climbing Picks.' },
    { id:'res_primalc', name:'Primal Crystal (Custom Drop)', category:'drop', zones:['steppe','swamp','obsidian'], harvesters:[],
      dropCreatures:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'], usedToTame:['dlc_cw_trop','dlc_cw_blood','dlc_cw_ember'],
      topHarvesters:[
        { name:'Tropical Crystal Wyvern', cid:'dlc_cw_trop', stars:5.0, note:'Drops 3–8 (Alphas 15–30)' },
        { name:'Blood Crystal Wyvern', cid:'dlc_cw_blood', stars:4.9, note:'Drops 3–8 Primal Crystal' },
        { name:'Ember Crystal Wyvern', cid:'dlc_cw_ember', stars:4.9, note:'Drops 3–8 Primal Crystal' }
      ],
      whereToGet:'CUSTOM SERVER DROP: Crystal Wyvern (3-8) and Alpha Crystal Wyvern (15-30).',
      tip:'Far faster than regular Crystal for taming & raising Crystal Wyverns.' },
    { id:'res_ambergris', name:'Ambergris (Custom Drop)', category:'drop', zones:['obsidian','desert'], harvesters:[],
      dropCreatures:['nat_firewyvern','nat_deathworm'], usedToTame:['nat_magmasaur'],
      topHarvesters:[
        { name:'Fire Wyvern', cid:'nat_firewyvern', stars:5.0, note:'Drops 3–8 Ambergris' },
        { name:'Deathworm', cid:'nat_deathworm', stars:4.9, note:'Drops 3–8 Ambergris' }
      ],
      whereToGet:'Fjordur glowing cave nodes + CUSTOM SERVER DROP on Caballus: Fire Wyvern (3-8) & Deathworm (3-8).',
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
    const BASE_ARK_TAME = 4.0; // Wildcard permanently doubled base official taming twice (2016 2x * 2020 2x)
    const tameMult = Math.max(0.1, parseFloat((rates && rates.TamingSpeedMultiplier) || 4.0));
    const effTameMult = tameMult * BASE_ARK_TAME;
    const foodDrainMult = Math.max(0.1, parseFloat((rates && rates.DinoCharacterFoodDrainMultiplier) || 1.0));
    const lvl = Math.max(1, level || 150);
    const foods = getFoodsForCreature(creature);
    if (!foods.length || creature.tameType === 'craft' || creature.tameType === 'egg' || creature.baseAff <= 0) {
      return [];
    }
    const reqAff = creature.baseAff + creature.affPerLvl * Math.max(0, lvl - 1);
    const fDrain = (creature.foodDrain || 0.2) * 2.0 * foodDrainMult;
    const torpor = creature.tameType === 'ko' ? Math.round(creature.baseTorpor * (1 + 0.06 * (lvl - 1))) : 0;
    const tDrain = creature.torporDrain || 0.2;

    return foods.map(fKey => {
      const f = FOODS[fKey];
      if (!f) return null;
      const effAff = f.aff * effTameMult;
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
    'res_venom': 'https://ark.wiki.gg/images/thumb/Nameless_Venom.png/128px-Nameless_Venom.png',
    'res_absorbent': 'https://ark.wiki.gg/images/thumb/Absorbent_Substrate.png/128px-Absorbent_Substrate.png',
    'res_anglergel': 'https://ark.wiki.gg/images/thumb/AnglerGel.png/128px-AnglerGel.png',
    'res_berries': 'https://ark.wiki.gg/images/thumb/Mejoberry.png/128px-Mejoberry.png',
    'res_cactus': 'https://ark.wiki.gg/images/thumb/Cactus_Sap.png/128px-Cactus_Sap.png',
    'res_charcoal': 'https://ark.wiki.gg/images/thumb/Charcoal.png/128px-Charcoal.png',
    'res_clay': 'https://ark.wiki.gg/images/thumb/Clay.png/128px-Clay.png',
    'res_electronics': 'https://ark.wiki.gg/images/thumb/Electronics.png/128px-Electronics.png',
    'res_fiber': 'https://ark.wiki.gg/images/thumb/Fiber.png/128px-Fiber.png',
    'res_fish': 'https://ark.wiki.gg/images/thumb/Raw_Fish_Meat.png/128px-Raw_Fish_Meat.png',
    'res_flint': 'https://ark.wiki.gg/images/thumb/Flint.png/128px-Flint.png',
    'res_gasoline': 'https://ark.wiki.gg/images/thumb/Gasoline.png/128px-Gasoline.png',
    'res_gunpowder': 'https://ark.wiki.gg/images/thumb/Gunpowder.png/128px-Gunpowder.png',
    'res_hide': 'https://ark.wiki.gg/images/thumb/Hide.png/128px-Hide.png',
    'res_horn': 'https://ark.wiki.gg/images/thumb/Deathworm_Horn.png/128px-Deathworm_Horn.png',
    'res_leechblood': 'https://ark.wiki.gg/images/thumb/Leech_Blood.png/128px-Leech_Blood.png',
    'res_meat': 'https://ark.wiki.gg/images/thumb/Raw_Meat.png/128px-Raw_Meat.png',
    'res_mutton': 'https://ark.wiki.gg/images/thumb/Raw_Mutton.png/128px-Raw_Mutton.png',
    'res_narcotic': 'https://ark.wiki.gg/images/thumb/Narcotic.png/128px-Narcotic.png',
    'res_paste': 'https://ark.wiki.gg/images/thumb/Cementing_Paste.png/128px-Cementing_Paste.png',
    'res_pelt': 'https://ark.wiki.gg/images/thumb/Pelt.png/128px-Pelt.png',
    'res_polymer': 'https://ark.wiki.gg/images/thumb/Polymer.png/128px-Polymer.png',
    'res_prime': 'https://ark.wiki.gg/images/thumb/Raw_Prime_Meat.png/128px-Raw_Prime_Meat.png',
    'res_salt': 'https://ark.wiki.gg/images/thumb/Raw_Salt.png/128px-Raw_Salt.png',
    'res_sand': 'https://ark.wiki.gg/images/thumb/Sand.png/128px-Sand.png',
    'res_sap': 'https://ark.wiki.gg/images/thumb/Sap.png/128px-Sap.png',
    'res_sparkpowder': 'https://ark.wiki.gg/images/thumb/Sparkpowder.png/128px-Sparkpowder.png',
    'res_stimulant': 'https://ark.wiki.gg/images/thumb/Stimulant.png/128px-Stimulant.png',
    'res_stone': 'https://ark.wiki.gg/images/thumb/Stone.png/128px-Stone.png',
    'res_thatch': 'https://ark.wiki.gg/images/thumb/Thatch.png/128px-Thatch.png',
    'res_wood': 'https://ark.wiki.gg/images/thumb/Wood.png/128px-Wood.png',
    'res_wyvernmilk': 'https://ark.wiki.gg/images/thumb/Wyvern_Milk.png/128px-Wyvern_Milk.png'
  };

  const MAP_CATALOG = {
    caballus:      { key: 'caballus',      label: 'Caballus (Mod)',  mapNames: ['caballus_p', 'caballus'],                img: '/maps/caballus.jpg',      dataUrl: '/maps/caballus.json' },
    theisland:     { key: 'theisland',     label: 'The Island',      mapNames: ['theisland'],                             img: '/maps/theisland.jpg',     dataUrl: '/maps/theisland.json' },
    thecenter:     { key: 'thecenter',     label: 'The Center',      mapNames: ['thecenter'],                             img: '/maps/thecenter.jpg',     dataUrl: '/maps/thecenter.json' },
    scorchedearth: { key: 'scorchedearth', label: 'Scorched Earth',  mapNames: ['scorchedearth_p', 'scorchedearth'],      img: '/maps/scorchedearth.jpg', dataUrl: '/maps/scorchedearth.json' },
    ragnarok:      { key: 'ragnarok',      label: 'Ragnarok',        mapNames: ['ragnarok'],                              img: '/maps/ragnarok.jpg',      dataUrl: '/maps/ragnarok.json' },
    aberration:    { key: 'aberration',    label: 'Aberration',      mapNames: ['aberration_p', 'aberration'],            img: '/maps/aberration.jpg',    dataUrl: '/maps/aberration.json' },
    extinction:    { key: 'extinction',    label: 'Extinction',      mapNames: ['extinction'],                            img: '/maps/extinction.jpg',    dataUrl: '/maps/extinction.json' },
    valguero:      { key: 'valguero',      label: 'Valguero',        mapNames: ['valguero_p', 'valguero'],                img: '/maps/valguero.jpg',      dataUrl: '/maps/valguero.json' },
    genesis:       { key: 'genesis',       label: 'Genesis: Part 1', mapNames: ['genesis', 'gen1'],                       img: '/maps/genesis.jpg',       dataUrl: '/maps/genesis.json' },
    crystalisles:  { key: 'crystalisles',  label: 'Crystal Isles',   mapNames: ['crystalisles'],                          img: '/maps/crystalisles.jpg',  dataUrl: '/maps/crystalisles.json' },
    gen2:          { key: 'gen2',          label: 'Genesis: Part 2', mapNames: ['gen2', 'genesis2', 'genesis part 2'],    img: '/maps/gen2.jpg',          dataUrl: '/maps/gen2.json' },
    lostisland:    { key: 'lostisland',    label: 'Lost Island',     mapNames: ['lostisland'],                            img: '/maps/lostisland.jpg',    dataUrl: '/maps/lostisland.json' },
    fjordur:       { key: 'fjordur',       label: 'Fjordur',         mapNames: ['fjordur'],                               img: '/maps/fjordur.jpg',       dataUrl: '/maps/fjordur.json' }
  };

  function resolveMapKey(mapName) {
    const raw = String(mapName || '').trim();
    if (!raw) return 'theisland';
    const n = raw.toLowerCase();
    for (const k of Object.keys(MAP_CATALOG)) {
      if (MAP_CATALOG[k].mapNames.includes(n)) return k;
    }
    if (n.includes('caball')) return 'caballus';
    if (n.includes('fjord')) return 'fjordur';
    if (n.includes('rag')) return 'ragnarok';
    if (n.includes('val')) return 'valguero';
    if (n.includes('crystal')) return 'crystalisles';
    if (n.includes('lost')) return 'lostisland';
    if (n.includes('center')) return 'thecenter';
    if (n.includes('scorch')) return 'scorchedearth';
    if (n.includes('aberr')) return 'aberration';
    if (n.includes('extinct')) return 'extinction';
    if (n.includes('gen2') || n.includes('genesis2') || n.includes('part 2') || n.includes('part2')) return 'gen2';
    if (n.includes('genesis') || n.includes('gen1')) return 'genesis';
    if (n.includes('island')) return 'theisland';
    return 'custom:' + raw;
  }

  const W64 = f => 'https://ark.wiki.gg/images/thumb/' + f + '/64px-' + f;
  const ec = (name, file, cid, tag) => ({ name, img: W64(file), cid: cid || null, tag: tag || '' });

  const ITEM_IMGS = {
    'Extra Small Egg': W64('Dodo_Egg.png'),
    'Small Egg': W64('Pteranodon_Egg.png'),
    'Medium Egg': W64('Ankylo_Egg.png'),
    'Large Egg': W64('Argentavis_Egg.png'),
    'Extra Large Egg': W64('Rex_Egg.png'),
    'Special Egg': W64('Yutyrannus_Egg.png'),
    'Hide': W64('Hide.png'),
    'Fiber': W64('Fiber.png'),
    'Wood': W64('Wood.png'),
    'Thatch': W64('Thatch.png'),
    'Stone': W64('Stone.png'),
    'Cementing Paste': W64('Cementing_Paste.png'),
    'Electronics': W64('Electronics.png'),
    'Clay': W64('Clay.png'),
    'Sap': W64('Sap.png'),
    'Pelt / Hair / Wool': W64('Pelt.png'),
    'Oil': W64('Oil.png'),
    'Narcotic': W64('Narcotic.png'),
    'Stimulant': W64('Stimulant.png'),
    'Cactus Sap / Blood Sap': W64('Cactus_Sap.png'),
    'Leech Blood / Horns': W64('Leech_Blood.png'),
    'Deathworm / Woolly Rhino Horn': W64('Woolly_Rhino_Horn.png'),
    'Metal Ingot': W64('Metal_Ingot.png'),
    'Chitin': W64('Chitin.png'),
    'Crystal': W64('Crystal.png'),
    'Silica Pearls': W64('Silica_Pearls.png'),
    'Black Pearl': W64('Black_Pearl.png'),
    'Black Pearls': W64('Black_Pearl.png'),
    'Polymer': W64('Polymer.png'),
    'Polymer / Org. Polymer': W64('Organic_Polymer.png'),
    'Sulfur': W64('Sulfur.png'),
    'Silk': W64('Silk.png'),
    'Element': W64('Element.png'),
    'Blue/Green Gem': W64('Blue_Gem.png'),
    'Green Gem': W64('Green_Gem.png'),
    'Rare Flower': W64('Rare_Flower.png'),
    'Rare Mushroom': W64('Rare_Mushroom.png'),
    'Giant Bee Honey': W64('Giant_Bee_Honey.png'),
    'Amarberry': W64('Amarberry.png'),
    'Azulberry': W64('Azulberry.png'),
    'Mejoberry': W64('Mejoberry.png'),
    'Tintoberry': W64('Tintoberry.png'),
    'Any Berries': W64('Mejoberry.png'),
    'Citronal': W64('Citronal.png'),
    'Longrass': W64('Longrass.png'),
    'Rockarrot': W64('Rockarrot.png'),
    'Savoroot': W64('Savoroot.png'),
    'Cooked Meat': W64('Cooked_Meat.png'),
    'Cooked Fish Meat': W64('Cooked_Fish_Meat.png'),
    'Cooked Meat / Fish / Jerky': W64('Cooked_Meat.png'),
    'Cooked Meat Jerky': W64('Cooked_Meat_Jerky.png'),
    'Prime Meat Jerky': W64('Prime_Meat_Jerky.png'),
    'Cooked Prime Meat / Jerky': W64('Cooked_Prime_Meat.png'),
    'Raw Prime Meat / Mutton': W64('Raw_Prime_Meat.png'),
    'Water': W64('Water_Jar.png'),
    'Focal Chili': W64('Focal_Chili.png'),
    'Lazarus Chowder': W64('Lazarus_Chowder.png')
  };

  const MAT_RES_MAP = {
    'Hide': 'res_hide',
    'Fiber': 'res_fiber',
    'Wood': 'res_wood',
    'Thatch': 'res_thatch',
    'Stone': 'res_stone',
    'Cementing Paste': 'res_paste',
    'Electronics': 'res_electronics',
    'Clay': 'res_clay',
    'Sap': 'res_sap',
    'Pelt / Hair / Wool': 'res_pelt',
    'Oil': 'res_oil',
    'Narcotic': 'res_narcotic',
    'Stimulant': 'res_stimulant',
    'Cactus Sap / Blood Sap': 'res_cactus',
    'Any Berries': 'res_berries',
    'Rare Mushroom': 'res_rareshroom',
    'Rare Flower': 'res_rareflower',
    'Giant Bee Honey': 'res_honey'
  };

  function getMatResourceId(name, rid) {
    const cand = rid || MAT_RES_MAP[name] || null;
    return (cand && getResourceById(cand)) ? cand : null;
  }
  function getItemImg(name, rid) {
    if (ITEM_IMGS[name]) return ITEM_IMGS[name];
    const resolved = getMatResourceId(name, rid);
    if (resolved) {
      const r = getResourceById(resolved);
      if (r && r.img) return r.img;
    }
    return '';
  }

  const KIBBLE_RECIPES = {
    kibble_basic: {
      name: 'Basic Kibble', color: '#e2e8f0', img: FOODS.kibble_basic.img,
      eggSize: 'Extra Small Egg', eggImg: W64('Dodo_Egg.png'),
      egg: 'Extra Small Egg (8 creatures)',
      eggTip: 'Easiest farm: Dodo or Lystrosaurus (tiny footprint, fast egg laying).',
      eggCreatures: [
        ec('Dodo', 'Dodo.png', null, 'Best Farm'),
        ec('Lystrosaurus', 'Lystrosaurus.png', null, 'Easy'),
        ec('Dilophosaur', 'Dilophosaur.png'),
        ec('Parasaur', 'Parasaur.png', null, '+Tek'),
        ec('Kairuku', 'Kairuku.png'),
        ec('Featherlight', 'Featherlight.png'),
        ec('Vulture', 'Vulture.png'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
      mats: [[1,'Extra Small Egg',null],[10,'Amarberry',null],[5,'Mejoberry',null],[10,'Tintoberry',null],[1,'Cooked Meat',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_simple: {
      name: 'Simple Kibble', color: '#86efac', img: FOODS.kibble_simple.img,
      eggSize: 'Small Egg', eggImg: W64('Pteranodon_Egg.png'),
      egg: 'Small Egg (17 creatures)',
      eggTip: 'Best farms: Pteranodon, Raptor, or Trike. Note: Hesperornis eggs turn into Oil in a vanilla Cooking Pot.',
      eggCreatures: [
        ec('Pteranodon', 'Pteranodon.png', 'core_pt', 'Best Farm'),
        ec('Raptor', 'Raptor.png', null, '+Tek'),
        ec('Triceratops', 'Trike.png', 'core_trike', '+Tek'),
        ec('Oviraptor', 'Oviraptor.png'),
        ec('Dimorphodon', 'Dimorphodon.png'),
        ec('Compy', 'Compy.png'),
        ec('Archaeopteryx', 'Archaeopteryx.png'),
        ec('Gallimimus', 'Gallimimus.png'),
        ec('Glowtail', 'Glowtail.png'),
        ec('Ichthyornis', 'Ichthyornis.png'),
        ec('Microraptor', 'Microraptor.png'),
        ec('Morellatops', 'Morellatops.png'),
        ec('Pachy', 'Pachy.png'),
        ec('Pegomastax', 'Pegomastax.png'),
        ec('Fjordhawk', 'Fjordhawk.png', 'dlc_fjordhawk'),
        ec('Sinomacrops', 'Sinomacrops.png', 'dlc_sinomacrops'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
      mats: [[1,'Small Egg',null],[1,'Cooked Fish Meat',null],[2,'Rockarrot',null],[5,'Mejoberry',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_reg: {
      name: 'Regular Kibble', color: '#60a5fa', img: FOODS.kibble_reg.img,
      eggSize: 'Medium Egg', eggImg: W64('Ankylo_Egg.png'),
      egg: 'Medium Egg (19 creatures)',
      eggTip: 'Best farms: Ankylosaurus, Stego, Carbonemys (compact), or Velonasaur.',
      eggCreatures: [
        ec('Ankylosaurus', 'Ankylosaurus.png', 'core_anky', 'Best Farm'),
        ec('Baryonyx', 'Baryonyx.png', 'core_bary'),
        ec('Stegosaurus', 'Stegosaurus.png', 'core_stego', '+Tek'),
        ec('Carnotaurus', 'Carnotaurus.png'),
        ec('Carbonemys', 'Carbonemys.png'),
        ec('Sarco', 'Sarco.png'),
        ec('Dimetrodon', 'Dimetrodon.png'),
        ec('Diplodocus', 'Diplodocus.png'),
        ec('Iguanodon', 'Iguanodon.png'),
        ec('Kaprosuchus', 'Kaprosuchus.png'),
        ec('Kentrosaurus', 'Kentrosaurus.png'),
        ec('Pachyrhinosaurus', 'Pachyrhinosaurus.png'),
        ec('Pelagornis', 'Pelagornis.png'),
        ec('Pulmonoscorpius', 'Scorpion.png'),
        ec('Terror Bird', 'Terror_Bird.png'),
        ec('Thorny Dragon', 'Thorny_Dragon.png'),
        ec('Troodon', 'Troodon.png'),
        ec('Velonasaur', 'Velonasaur.png', 'nat_velonasaur'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
      mats: [[1,'Medium Egg',null],[1,'Cooked Meat Jerky',null],[2,'Longrass',null],[2,'Savoroot',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_sup: {
      name: 'Superior Kibble', color: '#c084fc', img: FOODS.kibble_sup.img,
      eggSize: 'Large Egg', eggImg: W64('Argentavis_Egg.png'),
      egg: 'Large Egg (13 creatures)',
      eggTip: 'Best farms: Moschops (passive tame, compact, lays Large eggs!), Argentavis, or Snow Owl.',
      eggCreatures: [
        ec('Moschops', 'Moschops.png', null, 'Best Farm'),
        ec('Argentavis', 'Argentavis.png', 'core_argy', 'Best Farm'),
        ec('Snow Owl', 'Snow_Owl.png', 'nat_snowowl'),
        ec('Spinosaur', 'Spino.png', 'core_spino'),
        ec('Allosaurus', 'Allosaurus.png'),
        ec('Tapejara', 'Tapejara.png'),
        ec('Megalosaurus', 'Megalosaurus.png'),
        ec('Megalania', 'Megalania.png'),
        ec('Titanoboa', 'Titanoboa.png', 'nat_boa'),
        ec('Bloodstalker', 'Bloodstalker.png', 'nat_bloodstalker'),
        ec('Amargasaurus', 'Amargasaurus.png', 'dlc_amargasaurus'),
        ec('Tropeognathus', 'Tropeognathus.png', 'dlc_tropeo'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
      mats: [[1,'Large Egg',null],[1,'Prime Meat Jerky',null],[2,'Citronal',null],[1,'Sap',null],[2,'Rare Mushroom','res_rareshroom'],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_except: {
      name: 'Exceptional Kibble', color: '#facc15', img: FOODS.kibble_except.img,
      eggSize: 'Extra Large Egg', eggImg: W64('Rex_Egg.png'),
      egg: 'Extra Large Egg (9 creatures)',
      eggTip: 'Best farms: Rex or Therizinosaur (Spino lays Large, not Extra Large).',
      eggCreatures: [
        ec('Rex', 'Rex.png', 'core_rex', '+Tek • Best'),
        ec('Therizinosaur', 'Therizinosaur.png', 'core_theri', 'Best Farm'),
        ec('Brontosaurus', 'Brontosaurus.png'),
        ec('Quetzal', 'Quetzal.png', 'core_quetzal', '+Tek'),
        ec('Giganotosaurus', 'Giganotosaurus.png', 'core_giga'),
        ec('Carcharodontosaurus', 'Carcharodontosaurus.png', 'dlc_carcha'),
        ec('Basilisk', 'Basilisk.png', 'nat_basilisk'),
        ec('Megachelon', 'Megachelon.png', 'dlc_megachelon'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
      mats: [[1,'Extra Large Egg',null],[1,'Focal Chili',null],[1,'Rare Flower','res_rareflower'],[10,'Mejoberry',null],[5,'Fiber',null],[1,'Water',null]]
    },
    kibble_extra: {
      name: 'Extraordinary Kibble', color: '#67e8f9', img: FOODS.kibble_extra.img,
      eggSize: 'Special Egg', eggImg: W64('Yutyrannus_Egg.png'),
      egg: 'Special Egg (9 creatures)',
      eggTip: 'Best farms: Yutyrannus (lays unfertilized Special eggs) or bred Deinonychus (fertilized eggs make Extraordinary Kibble in ASE). Higher-tier kibble works for all lower tiers!',
      eggCreatures: [
        ec('Yutyrannus', 'Yutyrannus.png', 'core_yuty', 'Best Farm'),
        ec('Deinonychus', 'Deinonychus.png', 'nat_deino', 'Fertilized'),
        ec('Fire Wyvern', 'Fire_Wyvern.png', 'nat_firewyvern'),
        ec('Crystal Wyvern', 'Crystal_Wyvern.png', 'dlc_cw_trop'),
        ec('Rock Drake', 'Rock_Drake.png', 'nat_rockdrake'),
        ec('Magmasaur', 'Magmasaur.png', 'nat_magmasaur'),
        ec('Voidwyrm', 'Voidwyrm.png', 'dlc_voidwyrm'),
        ec('Hesperornis', 'Hesperornis.png', null, 'Golden Egg'),
        ec('Maewing', 'Maewing.png', 'dlc_maewing', 'All Sizes')
      ],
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
    const boxIds = (Array.isArray(r.mapSourceCreatures) && r.mapSourceCreatures.length)
      ? r.mapSourceCreatures
      : (Array.isArray(r.dropCreatures) ? r.dropCreatures : []);
    if (boxIds.length && md.creatureBoxes) {
      const seen = new Set(); const union = [];
      boxIds.forEach(cid => {
        (md.creatureBoxes[cid] || []).forEach(b => {
          const k = b.join(',');
          if (!seen.has(k)) { seen.add(k); union.push(b); }
        });
      });
      if (union.length) {
        const counts = getLayerCountsForBoxes(union);
        const filtered = layer === 'surface' ? union.filter(b => !b[4]) : (layer === 'underground' ? union.filter(b => !!b[4]) : union);
        return { nodes: [], boxes: filtered.slice(0, 120), rawCount: union.length, surfaceCount: counts.surface, undergroundCount: counts.underground, undergroundNote, sourceLabel: r.mapSourceLabel || 'dropper container boxes', mode: 'drop_boxes' };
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

  const W320 = f => 'https://ark.wiki.gg/images/thumb/' + f + '/320px-' + f;
  const CREATURE_PHOTOS = {
    dlc_maewing: W320('Maewing_image.png'),
    dlc_andrewsarchus: W320('Dossier_Andrewsarchus.png'),
    dlc_sinomacrops: W320('Dossier_Sinomacrops.png'),
    dlc_cw_trop: W320('Crystal_Wyvern_Image.jpg'),
    dlc_cw_blood: W320('Crystal_Wyvern_Image.jpg'),
    dlc_cw_ember: W320('Crystal_Wyvern_Image.jpg'),
    dlc_dinopithecus: W320('Dossier_Dinopithecus.png'),
    dlc_fjordhawk: W320('Dossier_Fjordhawk.png'),
    dlc_tropeo: W320('Tropeognathus_Image.jpg'),
    dlc_rhynio: W320('Dossier_Rhyniognatha.png'),
    dlc_shadowmane: W320('Shadowmane_image.png'),
    dlc_amargasaurus: W320('Dossier_Amargasaurus.png'),
    dlc_carcha: W320('ASA_Carcharodontosaurus.jpg'),
    dlc_voidwyrm: W320('Voidwyrm_image.png'),
    dlc_desmodus: W320('Dossier_Desmodus.png'),
    dlc_noglin: W320('Noglin_image.png'),
    dlc_megachelon: W320('Genesis_3.jpg'),
    dlc_astrocetus: W320('Astrocetus_Image.jpg'),
    dlc_astrodelphis: W320('Astrodelphis_image.png'),
    dlc_enforcer: W320('Dossier_Enforcer.png'),
    dlc_scout: W320('Dossier_Scout.png'),
    nat_rockdrake: W320('Dossier_Rock_Drake.png'),
    nat_reaper: W320('Dossier_Reaper.png'),
    nat_magmasaur: W320('Magmasaur_Image.jpg'),
    nat_managarmr: W320('Dossier_Managarmr.png'),
    nat_snowowl: W320('Dossier_Snow_Owl.png'),
    nat_velonasaur: 'https://ark.wiki.gg/images/Velonasaur_Image.jpg',
    nat_gacha: W320('Gacha_Image.jpg'),
    nat_gasbags: W320('Gasbags_Image.jpg'),
    nat_bloodstalker: W320('Bloodstalker_Image.jpg'),
    nat_ferox: W320('Ferox_Image.jpg'),
    nat_griffin: W320('Dossier_Griffin.png'),
    nat_deino: W320('ASA_Deinonychus.jpg'),
    nat_firewyvern: W320('Dossier_Wyvern.png'),
    nat_deathworm: W320('Dossier_Deathworm.png'),
    nat_phoenix: W320('Dossier_Phoenix.png'),
    nat_basilisk: W320('Dossier_Basilisk.png'),
    nat_seeker: W320('Dossier_Seeker.png'),
    nat_boa: W320('Dossier_Titanoboa.png'),
    nat_alphas: W320('Alpha_Rex_Image.jpg'),
    nat_alpha_sea: W320('Alpha_Mosasaur.jpg'),
    core_rex: W320('Dossier_Rex.png'),
    core_giga: W320('Dossier_Giganotosaurus.png'),
    core_argy: W320('ASA_Argentavis.jpg'),
    core_anky: W320('ASA_Ankylosaurus.jpg'),
    core_doed: W320('Dossier_Doedicurus.png'),
    core_beaver: W320('Dossier_Castoroides.png'),
    core_theri: W320('Dossier_Therizinosaur.png'),
    core_thyla: W320('Dossier_Thylacoleo.png'),
    core_bary: W320('ASA_Baryonyx.jpg'),
    core_yuty: W320('Dossier_Yutyrannus.png'),
    core_basilo: W320('ASA_Basilosaurus.jpg'),
    core_angler: W320('ASA_Anglerfish.jpg'),
    core_tuso: W320('Dossier_Tusoteuthis.png'),
    core_pt: W320('Dossier_Pteranodon.png'),
    core_equus: W320('Dossier_Equus.png'),
    core_spino: W320('Dossier_Spino.png'),
    core_megatherium: W320('Dossier_Megatherium.png'),
    core_golem: W320('Dossier_Rock_Elemental.png'),
    core_quetzal: W320('Dossier_Quetzal.png'),
    core_trike: W320('Dossier_Triceratops.png'),
    core_stego: W320('Dossier_Stegosaurus.png')
  };

  const INCUBATION_IMGS = {
    ac: 'https://ark.wiki.gg/images/Air_Conditioner.png',
    torch: 'https://ark.wiki.gg/images/Standing_Torch.png',
    campfire: 'https://ark.wiki.gg/images/Campfire.png',
    fireplace: 'https://ark.wiki.gg/images/Stone_Fireplace.png',
    incubator: 'https://ark.wiki.gg/images/Egg_Incubator.png',
    dimetrodon: 'https://ark.wiki.gg/images/Dimetrodon.png'
  };

  const EGG_INCUBATION = {
    dlc_maewing: { type:'egg', minC:22, maxC:26 },
    dlc_sinomacrops: { type:'egg', minC:38, maxC:40 },
    dlc_cw_trop: { type:'egg', minC:75, maxC:85 },
    dlc_cw_blood: { type:'egg', minC:75, maxC:85 },
    dlc_cw_ember: { type:'egg', minC:75, maxC:85 },
    dlc_fjordhawk: { type:'egg', minC:29, maxC:32 },
    dlc_tropeo: { type:'egg', minC:29, maxC:32 },
    dlc_amargasaurus: { type:'egg', minC:26, maxC:29 },
    dlc_carcha: { type:'egg', minC:37, maxC:39 },
    dlc_voidwyrm: { type:'egg', minC:80, maxC:90 },
    dlc_megachelon: { type:'egg', minC:-75, maxC:75, deepWater:true },
    nat_rockdrake: { type:'egg', minC:-90, maxC:-80 },
    nat_magmasaur: { type:'egg', minC:90, maxC:110 },
    nat_snowowl: { type:'egg', minC:12, maxC:13.5 },
    nat_velonasaur: { type:'egg', minC:28, maxC:32 },
    nat_bloodstalker: { type:'egg', minC:27, maxC:30 },
    nat_deino: { type:'egg', minC:80, maxC:90 },
    nat_firewyvern: { type:'egg', minC:80, maxC:90 },
    core_rex: { type:'egg', minC:32, maxC:34 },
    core_giga: { type:'egg', minC:43, maxC:44 },
    core_argy: { type:'egg', minC:12, maxC:13.5 },
    core_anky: { type:'egg', minC:16, maxC:20 },
    core_theri: { type:'egg', minC:26, maxC:32 },
    core_bary: { type:'egg', minC:29, maxC:35 },
    core_yuty: { type:'egg', minC:32, maxC:34 },
    core_angler: { type:'egg', minC:-75, maxC:75, underwater:true },
    core_tuso: { type:'egg', minC:0, maxC:50, underwater:true },
    core_pt: { type:'egg', minC:29, maxC:32 },
    core_spino: { type:'egg', minC:30, maxC:32 },
    core_quetzal: { type:'egg', minC:5, maxC:6 },
    core_trike: { type:'egg', minC:22, maxC:28 },
    core_stego: { type:'egg', minC:22, maxC:28 },
    dlc_andrewsarchus: { type:'gestation' },
    dlc_dinopithecus: { type:'gestation' },
    dlc_shadowmane: { type:'gestation' },
    dlc_desmodus: { type:'gestation' },
    dlc_noglin: { type:'gestation' },
    dlc_astrocetus: { type:'gestation' },
    dlc_astrodelphis: { type:'gestation' },
    nat_managarmr: { type:'gestation' },
    nat_gacha: { type:'gestation' },
    nat_gasbags: { type:'gestation' },
    nat_ferox: { type:'gestation' },
    core_doed: { type:'gestation' },
    core_beaver: { type:'gestation' },
    core_thyla: { type:'gestation' },
    core_basilo: { type:'gestation' },
    core_equus: { type:'gestation' },
    core_megatherium: { type:'gestation' },
    dlc_rhynio: { type:'special', note:'Host gestation: female Rhyniognatha impregnates a large tamed dino (Bronto/Rex/Giga) instead of laying an egg.' },
    nat_reaper: { type:'special', note:'Player gestation: Reaper Queen impregnates your character; no egg or ACs needed.' }
  };

  function getCreaturePhoto(c) {
    return c ? (c.photo || CREATURE_PHOTOS[c.id] || c.img || '') : '';
  }

  function calcIncubation(creature, ambientC) {
    const info = creature && EGG_INCUBATION[creature.id];
    if (!info) return null;
    if (info.type !== 'egg') return info;
    const amb = isFinite(Number(ambientC)) ? Number(ambientC) : 24;
    const toF = c => Math.round((c * 9 / 5) + 32);
    let status = 'ideal', deltaC = 0;
    if (info.deepWater) status = 'deep_water';
    else if (info.underwater) status = 'underwater';
    else if (amb < info.minC) { status = 'cold'; deltaC = +(info.minC - amb).toFixed(1); }
    else if (amb > info.maxC) { status = 'hot'; deltaC = +(amb - info.maxC).toFixed(1); }
    const ac = deltaC > 0 ? Math.ceil(deltaC / 4.5) : 0;
    const standingTorch = deltaC > 0 ? (status === 'cold' ? Math.ceil(deltaC / 4.5) : null) : 0;
    const campfire = deltaC > 0 ? (status === 'cold' ? Math.ceil(deltaC / 4.0) : null) : 0;
    const fireplace = deltaC > 0 ? (status === 'cold' ? Math.ceil(deltaC / 11.0) : null) : 0;
    const dimetrodon = deltaC > 0 ? Math.max(1, Math.ceil(deltaC / 15)) : 0;
    return {
      type:'egg', minC:info.minC, maxC:info.maxC, minF:toF(info.minC), maxF:toF(info.maxC),
      ambientC:amb, status, deltaC, ac, standingTorch, campfire, fireplace, dimetrodon, incubator:1,
      deepWater:!!info.deepWater, underwater:!!info.underwater
    };
  }

  const CARRY_EXTRA_IMGS = {
    human:    'https://ark.wiki.gg/images/thumb/Human.png/64px-Human.png',
    karkinos: 'https://ark.wiki.gg/images/thumb/Karkinos.png/64px-Karkinos.png',
    mammoth:  'https://ark.wiki.gg/images/thumb/Mammoth.png/64px-Mammoth.png',
    megalo:   'https://ark.wiki.gg/images/thumb/Megalosaurus.png/64px-Megalosaurus.png',
    kapro:    'https://ark.wiki.gg/images/thumb/Kaprosuchus.png/64px-Kaprosuchus.png',
    tapejara: 'https://ark.wiki.gg/images/thumb/Tapejara.png/64px-Tapejara.png'
  };

  // Official ARK Wiki Drag Weight values (ASE / ASA base adult)
  const DRAG_WEIGHTS = {
    dlc_maewing: 300,
    dlc_andrewsarchus: 250,
    dlc_sinomacrops: 60,
    dlc_cw_trop: 416,
    dlc_cw_blood: 416,
    dlc_cw_ember: 416,
    dlc_dinopithecus: 300,
    dlc_fjordhawk: 70,
    dlc_tropeo: 149,
    dlc_rhynio: 500,
    dlc_shadowmane: 350,
    dlc_amargasaurus: 375,
    dlc_carcha: 950,
    dlc_voidwyrm: 555,
    dlc_desmodus: 149,
    dlc_noglin: 20,
    dlc_megachelon: 3000,
    dlc_astrocetus: 4000,
    dlc_astrodelphis: 220,
    dlc_enforcer: 35,
    dlc_scout: 149,
    nat_rockdrake: 425,
    nat_reaper: 525,
    nat_magmasaur: 550,
    nat_managarmr: 250,
    nat_snowowl: 250,
    nat_velonasaur: 200,
    nat_gacha: 350,
    nat_gasbags: 300,
    nat_bloodstalker: 300,
    nat_ferox: 25,
    nat_griffin: 200,
    nat_deino: 85,
    nat_firewyvern: 416,
    nat_deathworm: 1000,
    nat_phoenix: 35,
    nat_basilisk: 425,
    nat_seeker: 35,
    nat_boa: 110,
    nat_alphas: 550,
    nat_alpha_sea: 1500,
    core_rex: 550,
    core_giga: 950,
    core_argy: 150,
    core_anky: 160,
    core_doed: 160,
    core_beaver: 120,
    core_theri: 250,
    core_thyla: 180,
    core_bary: 210,
    core_yuty: 500,
    core_basilo: 12000,
    core_angler: 250,
    core_tuso: 1500,
    core_pt: 149,
    core_equus: 125,
    core_spino: 550,
    core_megatherium: 295,
    core_golem: 1000,
    core_quetzal: 500,
    core_trike: 300,
    core_stego: 250
  };

  const CARRY_CARRIERS = {
    human:    { name: 'Human (Player)', cid: null, img: CARRY_EXTRA_IMGS.human, tag: 'Shoulder' },
    kapro:    { name: 'Kaprosuchus',    cid: 'ase_kaprosuchus',  img: CARRY_EXTRA_IMGS.kapro, tag: 'Jaws' },
    megalo:   { name: 'Megalosaurus',   cid: 'ase_megalosaurus', img: CARRY_EXTRA_IMGS.megalo, tag: 'Jaws' },
    mammoth:  { name: 'Mammoth',        cid: 'ase_mammoth',      img: CARRY_EXTRA_IMGS.mammoth, tag: 'Trunk' },
    karkinos: { name: 'Karkinos',       cid: 'ase_karkinos',     img: CARRY_EXTRA_IMGS.karkinos, tag: '2x Claws' },
    tapejara: { name: 'Tapejara',       cid: 'ase_tapejara',     img: CARRY_EXTRA_IMGS.tapejara },
    pt:       { name: 'Pteranodon',     cid: 'core_pt' },
    griffin:  { name: 'Griffin',        cid: 'nat_griffin' },
    tropeo:   { name: 'Tropeognathus',  cid: 'dlc_tropeo' },
    desmodus: { name: 'Desmodus',       cid: 'dlc_desmodus' },
    argy:     { name: 'Argentavis',     cid: 'core_argy' },
    cwyvern:  { name: 'Crystal Wyvern', cid: 'dlc_cw_trop' },
    wyvern:   { name: 'Wyvern',         cid: 'nat_firewyvern' },
    quetzal:  { name: 'Quetzal',        cid: 'core_quetzal' },
    rhynio:   { name: 'Rhyniognatha',   cid: 'dlc_rhynio' },
    tuso:     { name: 'Tusoteuthis',    cid: 'core_tuso', tag: 'Water' }
  };

  // Creatures that can be picked up / grabbed by other creatures (uncarryable omitted)
  const CARRIED_BY_MAP = {
    // Shoulder pets
    dlc_sinomacrops:   ['human'],
    dlc_fjordhawk:     ['human'],
    dlc_noglin:        ['human'],
    nat_ferox:         ['human'],
    // Light land
    dlc_enforcer:      ['tapejara','pt','griffin','tropeo','desmodus','argy','cwyvern','wyvern','quetzal','rhynio'],
    nat_deino:         ['kapro','megalo','mammoth','karkinos','desmodus','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    nat_boa:           ['megalo','mammoth','karkinos','desmodus','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    core_beaver:       ['megalo','mammoth','karkinos','desmodus','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    core_equus:        ['megalo','mammoth','karkinos','desmodus','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    // Landed flyers grabbed by Megalosaurus
    core_pt:           ['megalo'],
    core_argy:         ['megalo'],
    // Medium
    core_anky:         ['karkinos','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    core_doed:         ['karkinos','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    core_thyla:        ['karkinos','argy','cwyvern','wyvern','quetzal','rhynio','tuso'],
    nat_velonasaur:    ['cwyvern','wyvern','quetzal','rhynio'],
    core_bary:         ['karkinos','cwyvern','wyvern','quetzal','rhynio','tuso'],
    // Heavy medium
    core_stego:        ['karkinos','wyvern','quetzal','rhynio','tuso'],
    core_theri:        ['karkinos','wyvern','quetzal','rhynio','tuso'],
    dlc_andrewsarchus: ['karkinos','wyvern','quetzal','rhynio','tuso'],
    core_angler:       ['tuso'],
    core_megatherium:  ['wyvern','quetzal','rhynio','tuso'],
    core_trike:        ['wyvern','quetzal','rhynio','tuso'],
    nat_gasbags:       ['wyvern','quetzal','rhynio'],
    dlc_dinopithecus:  ['wyvern','quetzal','rhynio','tuso'],
    dlc_maewing:       ['wyvern','quetzal','rhynio'],
    nat_bloodstalker:  ['wyvern','quetzal','rhynio'],
    nat_gacha:         ['quetzal','rhynio'],
    dlc_shadowmane:    ['quetzal','rhynio','tuso'],
    // Extra-heavy (Rhynio / Tuso tier)
    dlc_amargasaurus:  ['rhynio','tuso'],
    nat_rockdrake:     ['rhynio','tuso'],
    nat_basilisk:      ['rhynio'],
    core_yuty:         ['rhynio','tuso'],
    nat_reaper:        ['rhynio','tuso'],
    core_rex:          ['rhynio','tuso'],
    core_spino:        ['rhynio','tuso'],
    nat_magmasaur:     ['rhynio']
  };

  const CARRIER_CAPABILITIES = {
    core_pt:          { key: 'pt',       cap: '<= 75 DW',                    extras: ['Players', 'Small dinos (Dodo, Raptor, Ovis, etc.)'] },
    nat_griffin:      { key: 'griffin',  cap: '<= 75 DW',                    extras: ['Players', 'Small dinos (Dodo, Raptor, Ovis, etc.)'] },
    dlc_tropeo:       { key: 'tropeo',   cap: '<= 60 DW',                    extras: ['Players', 'Tiny dinos while jet-boosting'] },
    dlc_desmodus:     { key: 'desmodus', cap: '<= 150 DW',                   extras: ['Players', 'Small-medium dinos (can fly in caves!)'] },
    core_argy:        { key: 'argy',     cap: '<= 180 DW (Claws) + Tiny (Beak)', extras: ['Players', 'Tiny/shoulder pets in beak at the same time'] },
    dlc_cw_trop:      { key: 'cwyvern',  cap: '<= 220 DW',                   extras: ['Players', 'Small-medium dinos'] },
    dlc_cw_blood:     { key: 'cwyvern',  cap: '<= 220 DW',                   extras: ['Players', 'Small-medium dinos'] },
    dlc_cw_ember:     { key: 'cwyvern',  cap: '<= 220 DW',                   extras: ['Players', 'Small-medium dinos'] },
    nat_firewyvern:   { key: 'wyvern',   cap: '<= 300 DW',                   extras: ['Players', 'Small-large land dinos'] },
    dlc_voidwyrm:     { key: 'wyvern',   cap: '<= 300 DW',                   extras: ['Players', 'Small-large land dinos'] },
    core_quetzal:     { key: 'quetzal',  cap: '<= 350 DW',                   extras: ['Players', 'Most land tames up to 350 DW'] },
    dlc_rhynio:       { key: 'rhynio',   cap: '<= 600 DW',                   extras: ['Players', 'Structures & Vaults (costs Resin)', 'Any non-platform land tame up to 600 DW'] },
    dlc_maewing:      { key: null,       cap: 'Up to 4 Babies',              extras: ['Up to 4 Baby Creatures (in saddle baskets on land & gliding)'] },
    nat_bloodstalker: { key: null,       cap: 'Web Reel (Small)',            extras: ['Players & small dinos (reels in with webbing)'] },
    core_tuso:        { key: 'tuso',     cap: '<= 900 DW (Underwater)',      extras: ['Players', 'Most aquatic & swimming dinos (not Basilosaurus or Alphas)'] }
  };

  function getCarryInfoForCreature(creature) {
    if (!creature || !creature.id) return null;
    const byKeys = CARRIED_BY_MAP[creature.id] || [];
    const carriedBy = byKeys.map(k => {
      const meta = CARRY_CARRIERS[k];
      if (!meta) return null;
      const img = (meta.cid && IMAGES[meta.cid]) ? IMAGES[meta.cid] : (meta.img || '');
      let tag = meta.tag || '';
      if (creature.id === 'nat_ferox' && k === 'human') tag = 'Shoulder (Small)';
      return { name: meta.name, cid: meta.cid || null, img, tag };
    }).filter(Boolean);

    const capDef = CARRIER_CAPABILITIES[creature.id] || null;
    let canCarry = null;
    if (capDef) {
      const list = capDef.key
        ? CREATURES
            .filter(other => other.id !== creature.id && (CARRIED_BY_MAP[other.id] || []).includes(capDef.key))
            .sort((a, b) => a.name.localeCompare(b.name))
            .map(other => ({ cid: other.id, name: other.name, img: other.img || IMAGES[other.id] || '', dw: DRAG_WEIGHTS[other.id] || null }))
        : [];
      canCarry = { cap: capDef.cap, extras: capDef.extras || [], creatures: list };
    }

    if (carriedBy.length === 0 && !canCarry) return null;
    return {
      dragWeight: DRAG_WEIGHTS[creature.id] || null,
      carriedBy,
      canCarry
    };
  }

  const HARVESTERS_BY_RESOURCE = {};

  // Merge generated full ASE creature roster from ark-creatures-extra.js (non-destructive)
  const EXTRA = window.ARK_EXTRA_CREATURES;
  if (EXTRA && Array.isArray(EXTRA.creatures)) {
    const existingIds = new Set(CREATURES.map(c => c.id));
    EXTRA.creatures.forEach(c => {
      if (!c || !c.id || existingIds.has(c.id)) return;
      existingIds.add(c.id);
      if (c.img && !IMAGES[c.id]) IMAGES[c.id] = c.img;
      if (c.photo && !CREATURE_PHOTOS[c.id]) CREATURE_PHOTOS[c.id] = c.photo;
      CREATURES.push(c);
    });
    if (EXTRA.saddles) Object.keys(EXTRA.saddles).forEach(k => { if (!SADDLES[k]) SADDLES[k] = EXTRA.saddles[k]; });
    if (EXTRA.incubation) Object.keys(EXTRA.incubation).forEach(k => { if (!EGG_INCUBATION[k]) EGG_INCUBATION[k] = EXTRA.incubation[k]; });
    if (EXTRA.dragWeights) Object.keys(EXTRA.dragWeights).forEach(k => { if (DRAG_WEIGHTS[k] === undefined) DRAG_WEIGHTS[k] = EXTRA.dragWeights[k]; });
    if (EXTRA.carriedBy) Object.keys(EXTRA.carriedBy).forEach(k => { if (!CARRIED_BY_MAP[k]) CARRIED_BY_MAP[k] = EXTRA.carriedBy[k]; });
    if (EXTRA.carrierCapabilities) Object.keys(EXTRA.carrierCapabilities).forEach(k => { if (!CARRIER_CAPABILITIES[k]) CARRIER_CAPABILITIES[k] = EXTRA.carrierCapabilities[k]; });
    if (EXTRA.harvestersByResource) Object.keys(EXTRA.harvestersByResource).forEach(k => { HARVESTERS_BY_RESOURCE[k] = EXTRA.harvestersByResource[k]; });
  }

  // Auto-link Kibble egg-layers & Resource topHarvesters to matching CREATURES entries
  const creatureByLowerName = {};
  CREATURES.forEach(c => { creatureByLowerName[String(c.name || '').toLowerCase()] = c.id; });
  Object.keys(KIBBLE_RECIPES).forEach(k => {
    const rec = KIBBLE_RECIPES[k];
    if (!rec || !Array.isArray(rec.eggCreatures)) return;
    rec.eggCreatures.forEach(item => {
      if (item && !item.cid && item.name) {
        const hit = creatureByLowerName[item.name.toLowerCase()];
        if (hit) item.cid = hit;
      }
    });
  });
  RESOURCES.forEach(r => {
    if (!r || !Array.isArray(r.topHarvesters)) return;
    r.topHarvesters.forEach(h => {
      if (h && !h.cid && h.name) {
        const base = h.name.replace(/\s*\([^)]*\)\s*/g, '').trim().toLowerCase();
        if (creatureByLowerName[base]) h.cid = creatureByLowerName[base];
      }
    });
  });

  function normHarvesterName(n) {
    return String(n || '').replace(/\s*\([^)]*\)\s*/g, '').trim().toLowerCase().replace(/[^a-z0-9]/g, '');
  }

  function getAllHarvestersForResource(r) {
    if (!r) return [];
    const wikiList = Array.isArray(HARVESTERS_BY_RESOURCE[r.id]) ? HARVESTERS_BY_RESOURCE[r.id] : [];
    const wikiByNorm = {};
    wikiList.forEach(w => { wikiByNorm[normHarvesterName(w.name)] = w; });

    const seen = new Set();
    const out = [];

    (Array.isArray(r.topHarvesters) ? r.topHarvesters : []).forEach(h => {
      const key = normHarvesterName(h.name);
      if (!key || seen.has(key)) return;
      seen.add(key);
      const w = wikiByNorm[key];
      const cid = h.cid || creatureByLowerName[String(h.name).replace(/\s*\([^)]*\)\s*/g, '').trim().toLowerCase()] || null;
      const img = (cid && IMAGES[cid]) ? IMAGES[cid] : (HARVESTER_IMGS[h.name] || (w && w.img) || '');
      out.push({
        name: h.name,
        cid,
        stars: Number(h.stars || 0),
        note: h.note || '',
        wtRed: w ? Number(w.wtRed || 0) : 0,
        auto: w ? !!w.auto : false,
        isTool: w ? !!w.isTool : false,
        hauler: false,
        img
      });
    });

    wikiList.forEach(w => {
      const key = normHarvesterName(w.name);
      if (!key || seen.has(key)) return;
      seen.add(key);
      const baseLower = String(w.name || '').trim().toLowerCase();
      const cid = creatureByLowerName[baseLower] || null;
      const img = (cid && IMAGES[cid]) ? IMAGES[cid] : (HARVESTER_IMGS[w.name] || w.img || '');
      let note = '';
      if (w.hauler && w.wtRed > 0) {
        note = `Weight-reduction hauler (-${w.wtRed}% carry weight for ${r.name}).`;
      } else if (w.auto) {
        note = `Gathers ${r.name} autonomously${w.wtRed > 0 ? ` (-${w.wtRed}% weight)` : ''}.`;
      } else if (w.isTool) {
        note = `Harvesting tool / equipment${w.wtRed > 0 ? ` (-${w.wtRed}% weight)` : ''}.`;
      } else {
        note = `Compatible harvester for ${r.name}${w.wtRed > 0 ? ` (-${w.wtRed}% carry weight)` : ''}.`;
      }
      out.push({
        name: w.name,
        cid,
        stars: Number(w.stars || 0),
        note,
        wtRed: Number(w.wtRed || 0),
        auto: !!w.auto,
        isTool: !!w.isTool,
        hauler: !!w.hauler,
        img
      });
    });

    return out;
  }

  CREATURES.forEach(c => { c.img = IMAGES[c.id] || c.img || ''; c.photo = CREATURE_PHOTOS[c.id] || c.photo || c.img; });
  RESOURCES.forEach(r => { r.img = IMAGES[r.id] || ''; });

  window.ARK_DATA = {
    BIOMES, ZONES, PINS, CONTAINER_TO_ZONE, WEAPONS, FOODS, NARCS,
    CREATURES, RESOURCES, MAP_CATALOG, resolveMapKey, KIBBLE_RECIPES, SOUP_RECIPES, PLAYER_XP_TABLE, LEVELING_CRAFTS, LEVELING_TIPS, SADDLES,
    CREATURE_PHOTOS, getCreaturePhoto, EGG_INCUBATION, INCUBATION_IMGS, calcIncubation,
    DRAG_WEIGHTS, getCarryInfoForCreature, getAllHarvestersForResource,
    formatDuration, calcKO, calcTame, calcBreeding, calcXpRange,
    getCreatureById, getCreatureByBp, getResourceById,
    getSaddleForCreature, getKibbleRecipeForCreature,
    ITEM_IMGS, getItemImg, getMatResourceId,
    IMAGES, HARVESTER_IMGS, getImg, getHarvesterImg, getLayerCountsForBoxes, getBoxesForCreature, getResourceMapOverlay, scoutResourcesNear
  };
})();

