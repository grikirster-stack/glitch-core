// Выгружено из игры: tools/catalog_reference.gd -- --write. Руками не править.
use super::{Item, Tile};
use crate::state::State;

impl Tile {
    pub const AIR: Self = Self(0);
    pub const STONE: Self = Self(1);
    pub const DIRT: Self = Self(2);
    pub const GRASS: Self = Self(3);
    pub const SAND: Self = Self(4);
    pub const SANDSTONE: Self = Self(5);
    pub const LOG: Self = Self(6);
    pub const LEAVES: Self = Self(7);
    pub const COPPER_ORE: Self = Self(8);
    pub const IRON_ORE: Self = Self(9);
    pub const CRYSTAL_ORE: Self = Self(10);
    pub const COAL_ORE: Self = Self(11);
    pub const SCRAP_ORE: Self = Self(12);
    pub const WATER: Self = Self(13);
    pub const LAVA: Self = Self(14);
    pub const BEDROCK: Self = Self(15);
    pub const STEEL: Self = Self(16);
    pub const PANEL: Self = Self(17);
    pub const TERMINAL: Self = Self(18);
    pub const GLASS: Self = Self(19);
    pub const COPPER_BLOCK: Self = Self(20);
    pub const IRON_BLOCK: Self = Self(21);
    pub const CRYSTAL_BLOCK: Self = Self(22);
    pub const LIGHT_CRYSTAL: Self = Self(23);
    pub const MOSS: Self = Self(24);
    pub const RELAY_CORE: Self = Self(25);
    pub const TREE: Self = Self(26);
    pub const STEEL_WALL: Self = Self(27);
    pub const AIRLOCK: Self = Self(28);
    pub const AIRLOCK_OPEN: Self = Self(29);
    pub const VENT_GRATE: Self = Self(30);
    pub const ROOM_PANEL: Self = Self(31);
    pub const DOOR: Self = Self(32);
    pub const DOOR_OPEN: Self = Self(33);
    pub const ICE: Self = Self(34);
    pub const MUSH_CAP: Self = Self(35);
    pub const CUSTOM_0: Self = Self(36);
    pub const CUSTOM_1: Self = Self(37);
    pub const CUSTOM_2: Self = Self(38);
    pub const CUSTOM_3: Self = Self(39);
    pub const CUSTOM_4: Self = Self(40);
    pub const CUSTOM_5: Self = Self(41);
    pub const CUSTOM_6: Self = Self(42);
    pub const CUSTOM_7: Self = Self(43);
    pub const LIGHT_DOOR: Self = Self(44);
    pub const LIGHT_DOOR_OPEN: Self = Self(45);
    pub const SNOW: Self = Self(46);
    pub const SNOW_RAMP_R: Self = Self(47);
    pub const SNOW_RAMP_L: Self = Self(48);
    pub const SNOW_HALF: Self = Self(49);
    pub const RUBBER: Self = Self(50);
    pub const SULFUR_ORE: Self = Self(51);
    pub const BARK: Self = Self(52);
    pub const FOLIAGE: Self = Self(53);
    pub const PLANKS: Self = Self(54);
    pub const ROOF: Self = Self(55);
    pub const GARLAND: Self = Self(56);
    pub const GEL: Self = Self(57);
    pub const FOSSIL: Self = Self(58);
    pub const OBSIDIAN: Self = Self(59);
    pub const ATOM_GLASS: Self = Self(60);
    /// Сколько номеров занято. Новые добавляют только в конец.
    pub const COUNT: usize = 61;
}

impl Item {
    pub const NONE: Self = Self(0);
    pub const COPPER_ORE: Self = Self(1);
    pub const IRON_ORE: Self = Self(2);
    pub const CRYSTAL: Self = Self(3);
    pub const COAL: Self = Self(4);
    pub const SCRAP: Self = Self(5);
    pub const SAND: Self = Self(6);
    pub const LOG: Self = Self(7);
    pub const STONE: Self = Self(8);
    pub const COPPER_INGOT: Self = Self(9);
    pub const IRON_INGOT: Self = Self(10);
    pub const GLASS: Self = Self(11);
    pub const COPPER_PLATE: Self = Self(12);
    pub const IRON_PLATE: Self = Self(13);
    pub const CIRCUIT: Self = Self(14);
    pub const STEEL_PLATE: Self = Self(15);
    pub const POWER_CELL: Self = Self(16);
    pub const DRILL: Self = Self(17);
    pub const SMELTER: Self = Self(18);
    pub const ASSEMBLER: Self = Self(19);
    pub const BELT: Self = Self(20);
    pub const CHEST: Self = Self(21);
    pub const COAL_GEN: Self = Self(22);
    pub const SOLAR: Self = Self(23);
    pub const LAMP: Self = Self(24);
    pub const COPPER_BLOCK: Self = Self(25);
    pub const IRON_BLOCK: Self = Self(26);
    pub const CRYSTAL_BLOCK: Self = Self(27);
    pub const INSERTER: Self = Self(28);
    pub const ANALYZER: Self = Self(29);
    pub const TURRET: Self = Self(30);
    pub const FLOODLIGHT: Self = Self(31);
    pub const STEEL_WALL: Self = Self(32);
    pub const AIRLOCK: Self = Self(33);
    pub const VENT_GRATE: Self = Self(34);
    pub const DEEP_DRILL: Self = Self(35);
    pub const RELAY_ANTENNA: Self = Self(36);
    pub const BLACK_BOX: Self = Self(37);
    pub const LOOT_BAG: Self = Self(38);
    pub const BURNER: Self = Self(39);
    pub const PHAROS: Self = Self(40);
    pub const MIRROR: Self = Self(41);
    pub const MIXER: Self = Self(42);
    pub const PRISM: Self = Self(43);
    pub const COLLECTOR: Self = Self(44);
    pub const ACCUMULATOR: Self = Self(45);
    pub const SIREN: Self = Self(46);
    pub const LENS: Self = Self(47);
    pub const RAINBOW_CORE: Self = Self(48);
    pub const SPORE_FIBER: Self = Self(49);
    pub const PANEL: Self = Self(50);
    pub const SPORE_BED: Self = Self(51);
    pub const DOOR: Self = Self(52);
    pub const SHEATH: Self = Self(53);
    pub const PRESS: Self = Self(54);
    pub const ELYTRA: Self = Self(55);
    pub const APPLE: Self = Self(56);
    pub const CHERRY: Self = Self(57);
    pub const FLOWER: Self = Self(58);
    pub const COCONUT: Self = Self(59);
    pub const SEED_SAKURA: Self = Self(60);
    pub const SEED_APPLE: Self = Self(61);
    pub const SEED_PALM: Self = Self(62);
    pub const SEED_BUSH: Self = Self(63);
    pub const STORAGE: Self = Self(64);
    pub const ICE: Self = Self(65);
    pub const SEED_SPRUCE: Self = Self(66);
    pub const MUSH_CAP: Self = Self(67);
    pub const MUSHROOM: Self = Self(68);
    pub const SPORE: Self = Self(69);
    pub const CLAY: Self = Self(70);
    pub const CUSTOM_0: Self = Self(71);
    pub const CUSTOM_1: Self = Self(72);
    pub const CUSTOM_2: Self = Self(73);
    pub const CUSTOM_3: Self = Self(74);
    pub const CUSTOM_4: Self = Self(75);
    pub const CUSTOM_5: Self = Self(76);
    pub const CUSTOM_6: Self = Self(77);
    pub const CUSTOM_7: Self = Self(78);
    pub const FIREWORK: Self = Self(79);
    pub const CAT_BED: Self = Self(80);
    pub const PIE: Self = Self(81);
    pub const EMBER: Self = Self(82);
    pub const COLOR_GLASS: Self = Self(83);
    pub const SHUTTER: Self = Self(84);
    pub const LEVER: Self = Self(85);
    pub const BUTTON: Self = Self(86);
    pub const LIGHT_DOOR: Self = Self(87);
    pub const SNOW: Self = Self(88);
    pub const SHAPER: Self = Self(89);
    pub const SLED: Self = Self(90);
    pub const SKIS: Self = Self(91);
    pub const SNOWBOARD: Self = Self(92);
    pub const PYLON: Self = Self(93);
    pub const CABLE: Self = Self(94);
    pub const GONDOLA: Self = Self(95);
    pub const SCOREBOARD: Self = Self(96);
    pub const SKI_RENTAL: Self = Self(97);
    pub const PLATE: Self = Self(98);
    pub const SENSOR: Self = Self(99);
    pub const SIGNAL_LAMP: Self = Self(100);
    pub const PIANO: Self = Self(101);
    pub const LAUNCHER: Self = Self(102);
    pub const LATCH: Self = Self(103);
    pub const DELAY: Self = Self(104);
    pub const BLINKER: Self = Self(105);
    pub const DISPENSER: Self = Self(106);
    pub const NEURON: Self = Self(107);
    pub const WORM_BURROW: Self = Self(108);
    pub const WORM_FEEDER: Self = Self(109);
    pub const REQUEST_BOX: Self = Self(110);
    pub const WORM_SCALE: Self = Self(111);
    pub const WORM_TOOTH: Self = Self(112);
    pub const WORM_DRILL: Self = Self(113);
    pub const WORK_BASKET: Self = Self(114);
    pub const WORK_CART: Self = Self(115);
    pub const FISH_PAIL: Self = Self(116);
    pub const RENT_SLED: Self = Self(117);
    pub const RENT_SKIS: Self = Self(118);
    pub const RENT_SNOWBOARD: Self = Self(119);
    pub const STALL: Self = Self(120);
    pub const WORK_ROD: Self = Self(121);
    pub const BUCKET: Self = Self(122);
    pub const BUCKET_WATER: Self = Self(123);
    pub const BUCKET_FISH: Self = Self(124);
    pub const RAIN_BARREL: Self = Self(125);
    pub const MAIL_PAD: Self = Self(126);
    pub const WORKBENCH: Self = Self(127);
    pub const GUARD_POST: Self = Self(128);
    pub const LATEX: Self = Self(129);
    pub const SULFUR: Self = Self(130);
    pub const RUBBER: Self = Self(131);
    pub const SEED_RUBBER: Self = Self(132);
    pub const NINJA_STAR: Self = Self(133);
    pub const WHEAT: Self = Self(134);
    pub const FLOUR: Self = Self(135);
    pub const EGG: Self = Self(136);
    pub const OVEN: Self = Self(137);
    pub const CLAW_PICK: Self = Self(138);
    pub const CLAW_PICK_IRON: Self = Self(139);
    pub const CLAW_PICK_CRYSTAL: Self = Self(140);
    pub const ORDER_BOX: Self = Self(141);
    pub const COUNTER: Self = Self(142);
    pub const WORK_LUMBER: Self = Self(143);
    pub const CLOCKWORK: Self = Self(144);
    pub const BARK: Self = Self(145);
    pub const BARK_HOLLOW: Self = Self(146);
    pub const FOLIAGE: Self = Self(147);
    pub const PLANKS: Self = Self(148);
    pub const ROOF: Self = Self(149);
    pub const GARLAND: Self = Self(150);
    pub const PLANK_WALL: Self = Self(151);
    pub const LIGHT_BUD: Self = Self(152);
    pub const PETAL_R: Self = Self(153);
    pub const PETAL_G: Self = Self(154);
    pub const PETAL_Y: Self = Self(155);
    pub const PETAL_B: Self = Self(156);
    pub const PETAL_M: Self = Self(157);
    pub const PETAL_C: Self = Self(158);
    pub const PETAL_W: Self = Self(159);
    pub const FLOWER_LAMP: Self = Self(160);
    pub const PETAL_RAINBOW: Self = Self(161);
    pub const BALL: Self = Self(162);
    pub const GOAL: Self = Self(163);
    pub const FEATHER: Self = Self(164);
    pub const CAULDRON: Self = Self(165);
    pub const MOUSE_POTION: Self = Self(166);
    pub const FLASK: Self = Self(167);
    pub const FLASK_WATER: Self = Self(168);
    pub const FIRE_POTION: Self = Self(169);
    pub const ICE_POTION: Self = Self(170);
    pub const MOUNTAIN_POTION: Self = Self(171);
    pub const MUSHROOM_POTION: Self = Self(172);
    pub const CITY_POTION: Self = Self(173);
    pub const FLASK_MOUSE: Self = Self(174);
    pub const FLASK_FIRE: Self = Self(175);
    pub const FLASK_ICE: Self = Self(176);
    pub const FLASK_MOUNTAIN: Self = Self(177);
    pub const FLASK_MUSHROOM: Self = Self(178);
    pub const FLASK_CITY: Self = Self(179);
    pub const BREAD: Self = Self(180);
    pub const APPLE_PIE: Self = Self(181);
    pub const COOKIE: Self = Self(182);
    pub const NET: Self = Self(183);
    pub const MILK: Self = Self(184);
    pub const PANCAKE: Self = Self(185);
    pub const FLASHLIGHT: Self = Self(186);
    pub const BONE: Self = Self(187);
    pub const OBSIDIAN: Self = Self(188);
    pub const FOREST_POTION: Self = Self(189);
    pub const FLASK_FOREST: Self = Self(190);
    pub const SAND_POTION: Self = Self(191);
    pub const FLASK_SAND: Self = Self(192);
    pub const BASKETBALL: Self = Self(193);
    pub const HOOP: Self = Self(194);
    pub const DYNAMITE: Self = Self(195);
    pub const ATOM_BOMB: Self = Self(196);
    pub const ATOM_GLASS: Self = Self(197);
    pub const SCREEN: Self = Self(198);
    pub const STATUE: Self = Self(199);
    pub const CURE_CANDY: Self = Self(200);
    /// Сколько номеров занято. Новые добавляют только в конец.
    pub const COUNT: usize = 201;
}

/// Виды построек. Имя варианта — ключ в сохранении Godot и в файле мира.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, State)]
pub enum Machine {
    Chest,
    Burner,
    Pharos,
    Mirror,
    Mixer,
    Prism,
    Collector,
    Accumulator,
    Siren,
    RainbowCore,
    SporeBed,
    Press,
    Storage,
    CatBed,
    Ember,
    ColorGlass,
    Shutter,
    Lever,
    Button,
    Pylon,
    Scoreboard,
    SkiRental,
    Plate,
    Sensor,
    SignalLamp,
    Piano,
    Launcher,
    Latch,
    Delay,
    Blinker,
    Dispenser,
    Neuron,
    WormBurrow,
    WormFeeder,
    RequestBox,
    Basket,
    Cart,
    Pail,
    Stall,
    Rod,
    Barrel,
    Mail,
    Bench,
    Guard,
    Oven,
    OrderBox,
    Counter,
    Lumber,
    Clockwork,
    LightBud,
    FlowerLamp,
    Goal,
    Hoop,
    Cauldron,
    Dynamite,
    AtomBomb,
    Screen,
    Statue,
    KeeperPost,
}

pub(super) const MACHINES: [(Machine, &str); 59] = [
    (Machine::Chest, "Chest"),
    (Machine::Burner, "Burner"),
    (Machine::Pharos, "Pharos"),
    (Machine::Mirror, "Mirror"),
    (Machine::Mixer, "Mixer"),
    (Machine::Prism, "Prism"),
    (Machine::Collector, "Collector"),
    (Machine::Accumulator, "Accumulator"),
    (Machine::Siren, "Siren"),
    (Machine::RainbowCore, "RainbowCore"),
    (Machine::SporeBed, "SporeBed"),
    (Machine::Press, "Press"),
    (Machine::Storage, "Storage"),
    (Machine::CatBed, "CatBed"),
    (Machine::Ember, "Ember"),
    (Machine::ColorGlass, "ColorGlass"),
    (Machine::Shutter, "Shutter"),
    (Machine::Lever, "Lever"),
    (Machine::Button, "Button"),
    (Machine::Pylon, "Pylon"),
    (Machine::Scoreboard, "Scoreboard"),
    (Machine::SkiRental, "SkiRental"),
    (Machine::Plate, "Plate"),
    (Machine::Sensor, "Sensor"),
    (Machine::SignalLamp, "SignalLamp"),
    (Machine::Piano, "Piano"),
    (Machine::Launcher, "Launcher"),
    (Machine::Latch, "Latch"),
    (Machine::Delay, "Delay"),
    (Machine::Blinker, "Blinker"),
    (Machine::Dispenser, "Dispenser"),
    (Machine::Neuron, "Neuron"),
    (Machine::WormBurrow, "WormBurrow"),
    (Machine::WormFeeder, "WormFeeder"),
    (Machine::RequestBox, "RequestBox"),
    (Machine::Basket, "Basket"),
    (Machine::Cart, "Cart"),
    (Machine::Pail, "Pail"),
    (Machine::Stall, "Stall"),
    (Machine::Rod, "Rod"),
    (Machine::Barrel, "Barrel"),
    (Machine::Mail, "Mail"),
    (Machine::Bench, "Bench"),
    (Machine::Guard, "Guard"),
    (Machine::Oven, "Oven"),
    (Machine::OrderBox, "OrderBox"),
    (Machine::Counter, "Counter"),
    (Machine::Lumber, "Lumber"),
    (Machine::Clockwork, "Clockwork"),
    (Machine::LightBud, "LightBud"),
    (Machine::FlowerLamp, "FlowerLamp"),
    (Machine::Goal, "Goal"),
    (Machine::Hoop, "Hoop"),
    (Machine::Cauldron, "Cauldron"),
    (Machine::Dynamite, "Dynamite"),
    (Machine::AtomBomb, "AtomBomb"),
    (Machine::Screen, "Screen"),
    (Machine::Statue, "Statue"),
    (Machine::KeeperPost, "KeeperPost"),
];

/// Как предметы и клетки зовутся в файле мира, по порядку номеров (`WorldPack.item_id`, `tile_id`).
pub(super) const ITEMS: [&str; Item::COUNT] = [
    "NONE",
    "COPPER_ORE",
    "IRON_ORE",
    "CRYSTAL",
    "COAL",
    "SCRAP",
    "SAND",
    "LOG",
    "STONE",
    "COPPER_INGOT",
    "IRON_INGOT",
    "GLASS",
    "COPPER_PLATE",
    "IRON_PLATE",
    "CIRCUIT",
    "STEEL_PLATE",
    "POWER_CELL",
    "DRILL",
    "SMELTER",
    "ASSEMBLER",
    "BELT",
    "CHEST",
    "COAL_GEN",
    "SOLAR",
    "LAMP",
    "COPPER_BLOCK",
    "IRON_BLOCK",
    "CRYSTAL_BLOCK",
    "INSERTER",
    "ANALYZER",
    "TURRET",
    "FLOODLIGHT",
    "STEEL_WALL",
    "AIRLOCK",
    "VENT_GRATE",
    "DEEP_DRILL",
    "RELAY_ANTENNA",
    "BLACK_BOX",
    "LOOT_BAG",
    "BURNER",
    "PHAROS",
    "MIRROR",
    "MIXER",
    "PRISM",
    "COLLECTOR",
    "ACCUMULATOR",
    "SIREN",
    "LENS",
    "RAINBOW_CORE",
    "SPORE_FIBER",
    "PANEL",
    "SPORE_BED",
    "DOOR",
    "SHEATH",
    "PRESS",
    "ELYTRA",
    "APPLE",
    "CHERRY",
    "FLOWER",
    "COCONUT",
    "SEED_SAKURA",
    "SEED_APPLE",
    "SEED_PALM",
    "SEED_BUSH",
    "STORAGE",
    "ICE",
    "SEED_SPRUCE",
    "MUSH_CAP",
    "MUSHROOM",
    "SPORE",
    "CLAY",
    "CUSTOM_0",
    "CUSTOM_1",
    "CUSTOM_2",
    "CUSTOM_3",
    "CUSTOM_4",
    "CUSTOM_5",
    "CUSTOM_6",
    "CUSTOM_7",
    "FIREWORK",
    "CAT_BED",
    "PIE",
    "EMBER",
    "COLOR_GLASS",
    "SHUTTER",
    "LEVER",
    "BUTTON",
    "LIGHT_DOOR",
    "SNOW",
    "SHAPER",
    "SLED",
    "SKIS",
    "SNOWBOARD",
    "PYLON",
    "CABLE",
    "GONDOLA",
    "SCOREBOARD",
    "SKI_RENTAL",
    "PLATE",
    "SENSOR",
    "SIGNAL_LAMP",
    "PIANO",
    "LAUNCHER",
    "LATCH",
    "DELAY",
    "BLINKER",
    "DISPENSER",
    "NEURON",
    "WORM_BURROW",
    "WORM_FEEDER",
    "REQUEST_BOX",
    "WORM_SCALE",
    "WORM_TOOTH",
    "WORM_DRILL",
    "WORK_BASKET",
    "WORK_CART",
    "FISH_PAIL",
    "RENT_SLED",
    "RENT_SKIS",
    "RENT_SNOWBOARD",
    "STALL",
    "WORK_ROD",
    "BUCKET",
    "BUCKET_WATER",
    "BUCKET_FISH",
    "RAIN_BARREL",
    "MAIL_PAD",
    "WORKBENCH",
    "GUARD_POST",
    "LATEX",
    "SULFUR",
    "RUBBER",
    "SEED_RUBBER",
    "NINJA_STAR",
    "WHEAT",
    "FLOUR",
    "EGG",
    "OVEN",
    "CLAW_PICK",
    "CLAW_PICK_IRON",
    "CLAW_PICK_CRYSTAL",
    "ORDER_BOX",
    "COUNTER",
    "WORK_LUMBER",
    "CLOCKWORK",
    "BARK",
    "BARK_HOLLOW",
    "FOLIAGE",
    "PLANKS",
    "ROOF",
    "GARLAND",
    "PLANK_WALL",
    "LIGHT_BUD",
    "PETAL_R",
    "PETAL_G",
    "PETAL_Y",
    "PETAL_B",
    "PETAL_M",
    "PETAL_C",
    "PETAL_W",
    "FLOWER_LAMP",
    "PETAL_RAINBOW",
    "BALL",
    "GOAL",
    "FEATHER",
    "CAULDRON",
    "MOUSE_POTION",
    "FLASK",
    "FLASK_WATER",
    "FIRE_POTION",
    "ICE_POTION",
    "MOUNTAIN_POTION",
    "MUSHROOM_POTION",
    "CITY_POTION",
    "FLASK_MOUSE",
    "FLASK_FIRE",
    "FLASK_ICE",
    "FLASK_MOUNTAIN",
    "FLASK_MUSHROOM",
    "FLASK_CITY",
    "BREAD",
    "APPLE_PIE",
    "COOKIE",
    "NET",
    "MILK",
    "PANCAKE",
    "FLASHLIGHT",
    "BONE",
    "OBSIDIAN",
    "FOREST_POTION",
    "FLASK_FOREST",
    "SAND_POTION",
    "FLASK_SAND",
    "BASKETBALL",
    "HOOP",
    "DYNAMITE",
    "ATOM_BOMB",
    "ATOM_GLASS",
    "SCREEN",
    "STATUE",
    "CURE_CANDY",
];
pub(super) const TILES: [&str; Tile::COUNT] = [
    "AIR",
    "STONE",
    "DIRT",
    "GRASS",
    "SAND",
    "SANDSTONE",
    "LOG",
    "LEAVES",
    "COPPER_ORE",
    "IRON_ORE",
    "CRYSTAL_ORE",
    "COAL_ORE",
    "SCRAP_ORE",
    "WATER",
    "LAVA",
    "BEDROCK",
    "STEEL",
    "PANEL",
    "TERMINAL",
    "GLASS",
    "COPPER_BLOCK",
    "IRON_BLOCK",
    "CRYSTAL_BLOCK",
    "LIGHT_CRYSTAL",
    "MOSS",
    "RELAY_CORE",
    "TREE",
    "STEEL_WALL",
    "AIRLOCK",
    "AIRLOCK_OPEN",
    "VENT_GRATE",
    "ROOM_PANEL",
    "DOOR",
    "DOOR_OPEN",
    "ICE",
    "MUSH_CAP",
    "CUSTOM_0",
    "CUSTOM_1",
    "CUSTOM_2",
    "CUSTOM_3",
    "CUSTOM_4",
    "CUSTOM_5",
    "CUSTOM_6",
    "CUSTOM_7",
    "LIGHT_DOOR",
    "LIGHT_DOOR_OPEN",
    "SNOW",
    "SNOW_RAMP_R",
    "SNOW_RAMP_L",
    "SNOW_HALF",
    "RUBBER",
    "SULFUR_ORE",
    "BARK",
    "FOLIAGE",
    "PLANKS",
    "ROOF",
    "GARLAND",
    "GEL",
    "FOSSIL",
    "OBSIDIAN",
    "ATOM_GLASS",
];
