// Выгружено из игры: tools/catalog_reference.gd -- --write. Руками не править.
use super::{Bucket, Form, Item, ItemDef, Machine, Place, Recipe, Reveal, Rgba, Section, SectionDef, Slope, Throw, Tile, TileDef};
use crate::terrain::Biome;

pub(super) const TILES: [TileDef; Tile::COUNT] = [
    // AIR
    TileDef { name: "Воздух", solid: false, hard: 0.0, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xA39E92FF) },
    // STONE
    TileDef { name: "Камень", solid: true, hard: 1.4, drop: Item::STONE, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba { r: 0.6606275, g: 0.4905098, b: 0.41129413, a: 1.0 } },
    // DIRT
    TileDef { name: "Глина", solid: true, hard: 0.5, drop: Item::CLAY, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xCDA48AFF) },
    // GRASS
    TileDef { name: "Лишайник", solid: true, hard: 0.6, drop: Item::CLAY, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xC9A445FF) },
    // SAND
    TileDef { name: "Песок", solid: true, hard: 0.4, drop: Item::SAND, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE2C79CFF) },
    // SANDSTONE
    TileDef { name: "Песчаник", solid: true, hard: 1.2, drop: Item::STONE, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xC4A47AFF) },
    // LOG
    TileDef { name: "Брёвна", solid: true, hard: 1.0, drop: Item::LOG, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xA86E44FF) },
    // LEAVES
    TileDef { name: "Шляпка свечника", solid: false, hard: 0.2, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xF2B8A0FF) },
    // COPPER_ORE
    TileDef { name: "Медная руда", solid: true, hard: 2.0, drop: Item::COPPER_ORE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xF08C3CFF) },
    // IRON_ORE
    TileDef { name: "Железная руда", solid: true, hard: 2.6, drop: Item::IRON_ORE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE2CDB2FF) },
    // CRYSTAL_ORE
    TileDef { name: "Кристалл глитча", solid: true, hard: 3.4, drop: Item::CRYSTAL, light: 0.15, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x6FF5E0FF) },
    // COAL_ORE
    TileDef { name: "Уголь", solid: true, hard: 1.8, drop: Item::COAL, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x1E1719FF) },
    // SCRAP_ORE
    TileDef { name: "Хлам", solid: true, hard: 1.0, drop: Item::SCRAP, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A9E94FF) },
    // WATER
    TileDef { name: "Вода", solid: false, hard: 999.0, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x6FA7B0FF) },
    // LAVA
    TileDef { name: "Лава", solid: false, hard: 999.0, drop: Item::NONE, light: 0.4, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xFF7A2EFF) },
    // BEDROCK
    TileDef { name: "Коренная порода", solid: true, hard: 999.0, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x241A22FF) },
    // STEEL
    TileDef { name: "Плита мастерской", solid: true, hard: 3.0, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3DDCDFF) },
    // PANEL
    TileDef { name: "Стена мастерской", solid: true, hard: 3.0, drop: Item::NONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xA39E92FF) },
    // TERMINAL
    TileDef { name: "Терминал", solid: true, hard: 3.0, drop: Item::NONE, light: 0.25, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xA39E92FF) },
    // GLASS
    TileDef { name: "Стекло", solid: true, hard: 0.8, drop: Item::GLASS, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xC4E6E0FF) },
    // COPPER_BLOCK
    TileDef { name: "Медный блок", solid: true, hard: 2.4, drop: Item::COPPER_BLOCK, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xF08C3CFF) },
    // IRON_BLOCK
    TileDef { name: "Железный блок", solid: true, hard: 2.8, drop: Item::IRON_BLOCK, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE2CDB2FF) },
    // CRYSTAL_BLOCK
    TileDef { name: "Кристальный блок", solid: true, hard: 2.6, drop: Item::CRYSTAL_BLOCK, light: 0.2, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x6FF5E0FF) },
    // LIGHT_CRYSTAL
    TileDef { name: "Фонарь", solid: true, hard: 0.6, drop: Item::LAMP, light: 1.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xFF9A5CFF) },
    // MOSS
    TileDef { name: "Лишайниковая кочка", solid: true, hard: 0.6, drop: Item::CLAY, light: 0.0, dig: true, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xC9A445FF) },
    // RELAY_CORE
    TileDef { name: "Радужное ядро", solid: true, hard: 999.0, drop: Item::NONE, light: 0.5, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x7FE6D2FF) },
    // TREE
    TileDef { name: "Стебель свечника", solid: false, hard: 1.0, drop: Item::LOG, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xF4EBCFFF) },
    // STEEL_WALL
    TileDef { name: "Стальная стена", solid: true, hard: 4.0, drop: Item::STEEL_WALL, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x5E6B78FF) },
    // AIRLOCK
    TileDef { name: "Шлюз", solid: true, hard: 3.0, drop: Item::AIRLOCK, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3B341FF) },
    // AIRLOCK_OPEN
    TileDef { name: "Шлюз (открыт)", solid: false, hard: 3.0, drop: Item::AIRLOCK, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3B341FF) },
    // VENT_GRATE
    TileDef { name: "Решётка вентиляции", solid: false, hard: 1.0, drop: Item::VENT_GRATE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xA39E92FF) },
    // ROOM_PANEL
    TileDef { name: "Панель", solid: true, hard: 3.0, drop: Item::PANEL, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3DDCDFF) },
    // DOOR
    TileDef { name: "Дверь", solid: true, hard: 2.0, drop: Item::DOOR, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3B341FF) },
    // DOOR_OPEN
    TileDef { name: "Дверь (открыта)", solid: false, hard: 2.0, drop: Item::DOOR, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE3B341FF) },
    // ICE
    TileDef { name: "Лёд", solid: true, hard: 0.8, drop: Item::ICE, light: 0.0, dig: true, bouncy: false, slippery: true, rubber: false, slope: Slope::Full, color: Rgba::hex(0xBFE6F5FF) },
    // MUSH_CAP
    TileDef { name: "Шляпка гриба", solid: true, hard: 0.6, drop: Item::MUSH_CAP, light: 0.0, dig: true, bouncy: true, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE0483EFF) },
    // CUSTOM_0
    TileDef { name: "Свой блок 1", solid: true, hard: 1.0, drop: Item::CUSTOM_0, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_1
    TileDef { name: "Свой блок 2", solid: true, hard: 1.0, drop: Item::CUSTOM_1, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_2
    TileDef { name: "Свой блок 3", solid: true, hard: 1.0, drop: Item::CUSTOM_2, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_3
    TileDef { name: "Свой блок 4", solid: true, hard: 1.0, drop: Item::CUSTOM_3, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_4
    TileDef { name: "Свой блок 5", solid: true, hard: 1.0, drop: Item::CUSTOM_4, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_5
    TileDef { name: "Свой блок 6", solid: true, hard: 1.0, drop: Item::CUSTOM_5, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_6
    TileDef { name: "Свой блок 7", solid: true, hard: 1.0, drop: Item::CUSTOM_6, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // CUSTOM_7
    TileDef { name: "Свой блок 8", solid: true, hard: 1.0, drop: Item::CUSTOM_7, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x9A92A6FF) },
    // LIGHT_DOOR
    TileDef { name: "Дверь на луче", solid: true, hard: 3.0, drop: Item::LIGHT_DOOR, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x7FE6D2FF) },
    // LIGHT_DOOR_OPEN
    TileDef { name: "Дверь на луче (открыта)", solid: false, hard: 3.0, drop: Item::LIGHT_DOOR, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x7FE6D2FF) },
    // SNOW
    TileDef { name: "Снежный блок", solid: true, hard: 0.35, drop: Item::SNOW, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xF2F6FBFF) },
    // SNOW_RAMP_R
    TileDef { name: "Снежная горка", solid: true, hard: 0.35, drop: Item::SNOW, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Right, color: Rgba::hex(0xF2F6FBFF) },
    // SNOW_RAMP_L
    TileDef { name: "Снежная горка", solid: true, hard: 0.35, drop: Item::SNOW, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Left, color: Rgba::hex(0xF2F6FBFF) },
    // SNOW_HALF
    TileDef { name: "Снежный полублок", solid: true, hard: 0.3, drop: Item::SNOW, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Half, color: Rgba::hex(0xF2F6FBFF) },
    // RUBBER
    TileDef { name: "Резиновый блок", solid: true, hard: 0.9, drop: Item::RUBBER, light: 0.0, dig: false, bouncy: true, slippery: false, rubber: true, slope: Slope::Full, color: Rgba::hex(0x5E5A6AFF) },
    // SULFUR_ORE
    TileDef { name: "Серная жила", solid: true, hard: 2.2, drop: Item::SULFUR, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xFFE23AFF) },
    // BARK
    TileDef { name: "Кора", solid: true, hard: 2.4, drop: Item::BARK, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x7A4E36FF) },
    // FOLIAGE
    TileDef { name: "Листва", solid: false, hard: 0.3, drop: Item::FOLIAGE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x4FB89AFF) },
    // PLANKS
    TileDef { name: "Доски", solid: true, hard: 1.0, drop: Item::PLANKS, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE0B07AFF) },
    // ROOF
    TileDef { name: "Черепица", solid: true, hard: 1.2, drop: Item::ROOF, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xE0605AFF) },
    // GARLAND
    TileDef { name: "Гирлянда", solid: false, hard: 0.4, drop: Item::GARLAND, light: 0.9, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xFFC857FF) },
    // GEL
    TileDef { name: "Гель", solid: true, hard: 0.4, drop: Item::NONE, light: 0.3, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x8FE3CFFF) },
    // FOSSIL
    TileDef { name: "Окаменелая кость", solid: true, hard: 1.8, drop: Item::BONE, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0xEDE2C8FF) },
    // OBSIDIAN
    TileDef { name: "Обсидиан", solid: true, hard: 4.0, drop: Item::OBSIDIAN, light: 0.0, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x2E2140FF) },
    // ATOM_GLASS
    TileDef { name: "Атомное стекло", solid: true, hard: 1.6, drop: Item::ATOM_GLASS, light: 0.7, dig: false, bouncy: false, slippery: false, rubber: false, slope: Slope::Full, color: Rgba::hex(0x7BD84AFF) },
];

pub(super) const ITEMS: [ItemDef; Item::COUNT] = [
    // NONE
    ItemDef { name: "—", color: Rgba::hex(0x00000000), shape: "none", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // COPPER_ORE
    ItemDef { name: "Медная руда", color: Rgba::hex(0xF08C3CFF), shape: "nug_copper", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // IRON_ORE
    ItemDef { name: "Железная руда", color: Rgba::hex(0xE2CDB2FF), shape: "nug_iron", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // CRYSTAL
    ItemDef { name: "Кристалл глитча", color: Rgba::hex(0x6FF5E0FF), shape: "crystal_claw", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // COAL
    ItemDef { name: "Уголь", color: Rgba { r: 0.17058824, g: 0.14478432, b: 0.15215686, a: 1.0 }, shape: "nug_coal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // SCRAP
    ItemDef { name: "Хлам", color: Rgba::hex(0x9A9E94FF), shape: "scrap", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // SAND
    ItemDef { name: "Песок", color: Rgba::hex(0xE2C79CFF), shape: "pile", stack: 99, place: Place::Tile(Tile::SAND), food: 0.0, legacy: false },
    // LOG
    ItemDef { name: "Бревно", color: Rgba::hex(0xA86E44FF), shape: "log", stack: 99, place: Place::Tile(Tile::LOG), food: 0.0, legacy: false },
    // STONE
    ItemDef { name: "Камень", color: Rgba { r: 0.44, g: 0.46, b: 0.5, a: 1.0 }, shape: "block", stack: 99, place: Place::Tile(Tile::STONE), food: 0.0, legacy: false },
    // COPPER_INGOT
    ItemDef { name: "Медный слиток", color: Rgba { r: 0.86, g: 0.53, b: 0.3, a: 1.0 }, shape: "ingot", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // IRON_INGOT
    ItemDef { name: "Железный слиток", color: Rgba { r: 0.87, g: 0.9, b: 0.94, a: 1.0 }, shape: "ingot", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // GLASS
    ItemDef { name: "Стекло", color: Rgba { r: 0.62, g: 0.85, b: 0.91, a: 1.0 }, shape: "glass", stack: 99, place: Place::Tile(Tile::GLASS), food: 0.0, legacy: false },
    // COPPER_PLATE
    ItemDef { name: "Медная пластина", color: Rgba { r: 0.9, g: 0.58, b: 0.33, a: 1.0 }, shape: "plate", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // IRON_PLATE
    ItemDef { name: "Железная пластина", color: Rgba { r: 0.9, g: 0.93, b: 0.97, a: 1.0 }, shape: "plate", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // CIRCUIT
    ItemDef { name: "Микросхема", color: Rgba { r: 0.29, g: 0.75, b: 0.42, a: 1.0 }, shape: "circuit", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // STEEL_PLATE
    ItemDef { name: "Стальная пластина", color: Rgba { r: 0.62, g: 0.67, b: 0.74, a: 1.0 }, shape: "plate", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // POWER_CELL
    ItemDef { name: "Энергоячейка", color: Rgba { r: 0.35, g: 0.8, b: 0.95, a: 1.0 }, shape: "cell", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // DRILL
    ItemDef { name: "Буровая станция", color: Rgba { r: 0.55, g: 0.58, b: 0.63, a: 1.0 }, shape: "drill", stack: 5, place: Place::None, food: 0.0, legacy: true },
    // SMELTER
    ItemDef { name: "Плавильня", color: Rgba { r: 0.72, g: 0.42, b: 0.28, a: 1.0 }, shape: "smelter", stack: 5, place: Place::None, food: 0.0, legacy: true },
    // ASSEMBLER
    ItemDef { name: "Верстак", color: Rgba { r: 0.45, g: 0.62, b: 0.78, a: 1.0 }, shape: "assembler", stack: 3, place: Place::None, food: 0.0, legacy: true },
    // BELT
    ItemDef { name: "Конвейер", color: Rgba { r: 0.75, g: 0.6, b: 0.25, a: 1.0 }, shape: "belt", stack: 30, place: Place::None, food: 0.0, legacy: true },
    // CHEST
    ItemDef { name: "Сундук", color: Rgba { r: 0.55, g: 0.36, b: 0.2, a: 1.0 }, shape: "chest", stack: 10, place: Place::Machine(Machine::Chest), food: 0.0, legacy: false },
    // COAL_GEN
    ItemDef { name: "Угольная ТЭЦ", color: Rgba { r: 0.35, g: 0.35, b: 0.4, a: 1.0 }, shape: "gen", stack: 5, place: Place::None, food: 0.0, legacy: true },
    // SOLAR
    ItemDef { name: "Солнечная панель", color: Rgba { r: 0.25, g: 0.4, b: 0.72, a: 1.0 }, shape: "solar", stack: 5, place: Place::None, food: 0.0, legacy: true },
    // LAMP
    ItemDef { name: "Фонарь", color: Rgba { r: 1.0, g: 0.91, b: 0.64, a: 1.0 }, shape: "lamp", stack: 99, place: Place::Tile(Tile::LIGHT_CRYSTAL), food: 0.0, legacy: false },
    // COPPER_BLOCK
    ItemDef { name: "Медный блок", color: Rgba { r: 0.8, g: 0.46, b: 0.26, a: 1.0 }, shape: "block", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // IRON_BLOCK
    ItemDef { name: "Железный блок", color: Rgba { r: 0.85, g: 0.88, b: 0.92, a: 1.0 }, shape: "block", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // CRYSTAL_BLOCK
    ItemDef { name: "Кристальный блок", color: Rgba { r: 0.2517647, g: 0.68549025, b: 0.6478431, a: 1.0 }, shape: "block", stack: 99, place: Place::None, food: 0.0, legacy: true },
    // INSERTER
    ItemDef { name: "Рука", color: Rgba { r: 0.8, g: 0.62, b: 0.3, a: 1.0 }, shape: "inserter", stack: 30, place: Place::None, food: 0.0, legacy: true },
    // ANALYZER
    ItemDef { name: "Анализатор", color: Rgba { r: 0.4, g: 0.75, b: 0.7, a: 1.0 }, shape: "analyzer", stack: 3, place: Place::None, food: 0.0, legacy: true },
    // TURRET
    ItemDef { name: "Турель-разрядник", color: Rgba { r: 0.55, g: 0.6, b: 0.7, a: 1.0 }, shape: "turret", stack: 5, place: Place::None, food: 0.0, legacy: true },
    // FLOODLIGHT
    ItemDef { name: "Прожектор", color: Rgba { r: 0.95, g: 0.9, b: 0.6, a: 1.0 }, shape: "floodlight", stack: 10, place: Place::None, food: 0.0, legacy: true },
    // STEEL_WALL
    ItemDef { name: "Стальная стена", color: Rgba { r: 0.58, g: 0.62, b: 0.68, a: 1.0 }, shape: "wall", stack: 99, place: Place::Tile(Tile::STEEL_WALL), food: 0.0, legacy: false },
    // AIRLOCK
    ItemDef { name: "Шлюз", color: Rgba { r: 0.85, g: 0.7, b: 0.2, a: 1.0 }, shape: "airlock", stack: 10, place: Place::None, food: 0.0, legacy: true },
    // VENT_GRATE
    ItemDef { name: "Решётка", color: Rgba { r: 0.5, g: 0.55, b: 0.6, a: 1.0 }, shape: "grate", stack: 99, place: Place::Tile(Tile::VENT_GRATE), food: 0.0, legacy: false },
    // DEEP_DRILL
    ItemDef { name: "Глубинный бур", color: Rgba { r: 0.4, g: 0.44, b: 0.52, a: 1.0 }, shape: "deep_drill", stack: 3, place: Place::None, food: 0.0, legacy: true },
    // RELAY_ANTENNA
    ItemDef { name: "Антенна релея", color: Rgba { r: 0.35, g: 0.95, b: 0.8, a: 1.0 }, shape: "antenna", stack: 1, place: Place::None, food: 0.0, legacy: true },
    // BLACK_BOX
    ItemDef { name: "Шкатулка", color: Rgba { r: 0.9, g: 0.35, b: 0.2, a: 1.0 }, shape: "blackbox", stack: 20, place: Place::None, food: 0.0, legacy: false },
    // LOOT_BAG
    ItemDef { name: "Мешок", color: Rgba { r: 0.45, g: 0.38, b: 0.3, a: 1.0 }, shape: "bag", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // BURNER
    ItemDef { name: "Горелка", color: Rgba { r: 0.55, g: 0.32, b: 0.22, a: 1.0 }, shape: "burner", stack: 10, place: Place::Machine(Machine::Burner), food: 0.0, legacy: false },
    // PHAROS
    ItemDef { name: "Маяк", color: Rgba { r: 0.72, g: 0.55, b: 0.38, a: 1.0 }, shape: "pharos", stack: 5, place: Place::Machine(Machine::Pharos), food: 0.0, legacy: false },
    // MIRROR
    ItemDef { name: "Зеркало", color: Rgba { r: 0.72, g: 0.78, b: 0.86, a: 1.0 }, shape: "mirror", stack: 20, place: Place::Machine(Machine::Mirror), food: 0.0, legacy: false },
    // MIXER
    ItemDef { name: "Смеситель", color: Rgba { r: 0.45, g: 0.55, b: 0.62, a: 1.0 }, shape: "mixer", stack: 10, place: Place::Machine(Machine::Mixer), food: 0.0, legacy: false },
    // PRISM
    ItemDef { name: "Призма", color: Rgba { r: 0.75, g: 0.88, b: 0.95, a: 1.0 }, shape: "prism", stack: 20, place: Place::Machine(Machine::Prism), food: 0.0, legacy: false },
    // COLLECTOR
    ItemDef { name: "Коллектор", color: Rgba { r: 0.95, g: 0.86, b: 0.42, a: 1.0 }, shape: "collector", stack: 10, place: Place::Machine(Machine::Collector), food: 0.0, legacy: false },
    // ACCUMULATOR
    ItemDef { name: "Накопитель", color: Rgba { r: 0.55, g: 0.62, b: 0.72, a: 1.0 }, shape: "accumulator", stack: 5, place: Place::Machine(Machine::Accumulator), food: 0.0, legacy: false },
    // SIREN
    ItemDef { name: "Сирена", color: Rgba { r: 0.85, g: 0.45, b: 0.18, a: 1.0 }, shape: "siren", stack: 5, place: Place::Machine(Machine::Siren), food: 0.0, legacy: false },
    // LENS
    ItemDef { name: "Линза", color: Rgba { r: 0.82, g: 0.92, b: 1.0, a: 1.0 }, shape: "lens", stack: 5, place: Place::None, food: 0.0, legacy: false },
    // RAINBOW_CORE
    ItemDef { name: "Радужное ядро", color: Rgba { r: 0.22, g: 0.24, b: 0.3, a: 1.0 }, shape: "rainbow_core", stack: 5, place: Place::Machine(Machine::RainbowCore), food: 0.0, legacy: false },
    // SPORE_FIBER
    ItemDef { name: "Споровое волокно", color: Rgba { r: 0.72, g: 0.86, b: 0.42, a: 1.0 }, shape: "fiber", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PANEL
    ItemDef { name: "Панель", color: Rgba { r: 0.78, g: 0.8, b: 0.74, a: 1.0 }, shape: "panel", stack: 99, place: Place::Tile(Tile::ROOM_PANEL), food: 0.0, legacy: false },
    // SPORE_BED
    ItemDef { name: "Споровая грядка", color: Rgba { r: 0.55, g: 0.72, b: 0.38, a: 1.0 }, shape: "spore_bed", stack: 5, place: Place::Machine(Machine::SporeBed), food: 0.0, legacy: false },
    // DOOR
    ItemDef { name: "Дверь", color: Rgba { r: 0.72, g: 0.55, b: 0.28, a: 1.0 }, shape: "door", stack: 99, place: Place::Tile(Tile::DOOR), food: 0.0, legacy: false },
    // SHEATH
    ItemDef { name: "Обшивка", color: Rgba { r: 0.55, g: 0.62, b: 0.48, a: 1.0 }, shape: "sheath", stack: 99, place: Place::Sheath(1), food: 0.0, legacy: false },
    // PRESS
    ItemDef { name: "Пресс", color: Rgba { r: 0.62, g: 0.48, b: 0.32, a: 1.0 }, shape: "press", stack: 5, place: Place::Machine(Machine::Press), food: 0.0, legacy: false },
    // ELYTRA
    ItemDef { name: "Элитры", color: Rgba { r: 0.6, g: 0.54, b: 0.78, a: 1.0 }, shape: "elytra", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // APPLE
    ItemDef { name: "Яблоко", color: Rgba::hex(0xE03A3AFF), shape: "apple", stack: 30, place: Place::None, food: 20.0, legacy: false },
    // CHERRY
    ItemDef { name: "Вишня", color: Rgba::hex(0xD81E50FF), shape: "cherry", stack: 30, place: Place::None, food: 10.0, legacy: false },
    // FLOWER
    ItemDef { name: "Цветок", color: Rgba::hex(0xFF8AC0FF), shape: "flower", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // COCONUT
    ItemDef { name: "Кокос", color: Rgba::hex(0x8E623EFF), shape: "coconut", stack: 30, place: Place::None, food: 25.0, legacy: false },
    // SEED_SAKURA
    ItemDef { name: "Семечко сакуры", color: Rgba::hex(0xFFAACCFF), shape: "seed", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // SEED_APPLE
    ItemDef { name: "Семечко яблони", color: Rgba::hex(0x8CC86AFF), shape: "seed", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // SEED_PALM
    ItemDef { name: "Росток пальмы", color: Rgba::hex(0xC8A06AFF), shape: "seed", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // SEED_BUSH
    ItemDef { name: "Семечко куста", color: Rgba::hex(0xFF8AC0FF), shape: "seed", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // STORAGE
    ItemDef { name: "Доска склада", color: Rgba::hex(0xC08A58FF), shape: "storage", stack: 5, place: Place::Machine(Machine::Storage), food: 0.0, legacy: false },
    // ICE
    ItemDef { name: "Лёд", color: Rgba::hex(0xBFE6F5FF), shape: "ice", stack: 99, place: Place::Tile(Tile::ICE), food: 0.0, legacy: false },
    // SEED_SPRUCE
    ItemDef { name: "Шишка", color: Rgba::hex(0x8E623EFF), shape: "cone", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // MUSH_CAP
    ItemDef { name: "Шляпка гриба", color: Rgba::hex(0xE0483EFF), shape: "mush_cap", stack: 99, place: Place::Tile(Tile::MUSH_CAP), food: 0.0, legacy: false },
    // MUSHROOM
    ItemDef { name: "Гриб", color: Rgba::hex(0xC9865AFF), shape: "mushroom", stack: 30, place: Place::None, food: 15.0, legacy: false },
    // SPORE
    ItemDef { name: "Спора", color: Rgba::hex(0xB48CE0FF), shape: "spore", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // CLAY
    ItemDef { name: "Глина", color: Rgba::hex(0xCDA48AFF), shape: "clay", stack: 99, place: Place::Tile(Tile::DIRT), food: 0.0, legacy: false },
    // CUSTOM_0
    ItemDef { name: "Свой блок 1", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_0), food: 0.0, legacy: true },
    // CUSTOM_1
    ItemDef { name: "Свой блок 2", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_1), food: 0.0, legacy: true },
    // CUSTOM_2
    ItemDef { name: "Свой блок 3", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_2), food: 0.0, legacy: true },
    // CUSTOM_3
    ItemDef { name: "Свой блок 4", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_3), food: 0.0, legacy: true },
    // CUSTOM_4
    ItemDef { name: "Свой блок 5", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_4), food: 0.0, legacy: true },
    // CUSTOM_5
    ItemDef { name: "Свой блок 6", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_5), food: 0.0, legacy: true },
    // CUSTOM_6
    ItemDef { name: "Свой блок 7", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_6), food: 0.0, legacy: true },
    // CUSTOM_7
    ItemDef { name: "Свой блок 8", color: Rgba::hex(0x9A92A6FF), shape: "block", stack: 99, place: Place::Tile(Tile::CUSTOM_7), food: 0.0, legacy: true },
    // FIREWORK
    ItemDef { name: "Фейерверк", color: Rgba::hex(0xE8503AFF), shape: "firework", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // CAT_BED
    ItemDef { name: "Лежанка", color: Rgba::hex(0xF08AB0FF), shape: "cat_bed", stack: 5, place: Place::Machine(Machine::CatBed), food: 0.0, legacy: false },
    // PIE
    ItemDef { name: "Вишнёвый пирог", color: Rgba::hex(0xC8743AFF), shape: "pie", stack: 20, place: Place::None, food: 50.0, legacy: false },
    // EMBER
    ItemDef { name: "Огонёк", color: Rgba::hex(0xFFB24AFF), shape: "burner", stack: 10, place: Place::Machine(Machine::Ember), food: 0.0, legacy: false },
    // COLOR_GLASS
    ItemDef { name: "Цветное стекло", color: Rgba::hex(0xE87AB8FF), shape: "glass", stack: 30, place: Place::Machine(Machine::ColorGlass), food: 0.0, legacy: false },
    // SHUTTER
    ItemDef { name: "Заслонка", color: Rgba::hex(0x8E9AA8FF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Shutter), food: 0.0, legacy: false },
    // LEVER
    ItemDef { name: "Рычаг", color: Rgba::hex(0xB08A5AFF), shape: "mirror", stack: 10, place: Place::Machine(Machine::Lever), food: 0.0, legacy: false },
    // BUTTON
    ItemDef { name: "Кнопка", color: Rgba::hex(0xE0503CFF), shape: "lamp", stack: 10, place: Place::Machine(Machine::Button), food: 0.0, legacy: false },
    // LIGHT_DOOR
    ItemDef { name: "Дверь на луче", color: Rgba::hex(0x7FE6D2FF), shape: "door", stack: 99, place: Place::Tile(Tile::LIGHT_DOOR), food: 0.0, legacy: false },
    // SNOW
    ItemDef { name: "Снег", color: Rgba::hex(0xF2F6FBFF), shape: "snow", stack: 99, place: Place::Tile(Tile::SNOW), food: 0.0, legacy: false },
    // SHAPER
    ItemDef { name: "Шейпер", color: Rgba::hex(0xA9C6E8FF), shape: "shaper", stack: 1, place: Place::Shaper, food: 0.0, legacy: false },
    // SLED
    ItemDef { name: "Санки", color: Rgba::hex(0xC0392BFF), shape: "sled", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // SKIS
    ItemDef { name: "Лыжи", color: Rgba::hex(0x2E86DEFF), shape: "skis", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // SNOWBOARD
    ItemDef { name: "Сноуборд", color: Rgba::hex(0x8E44ADFF), shape: "snowboard", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // PYLON
    ItemDef { name: "Опора канатки", color: Rgba::hex(0x7E8CA4FF), shape: "pylon", stack: 10, place: Place::Machine(Machine::Pylon), food: 0.0, legacy: false },
    // CABLE
    ItemDef { name: "Трос", color: Rgba::hex(0x5E6B78FF), shape: "cable", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // GONDOLA
    ItemDef { name: "Гондола", color: Rgba::hex(0xD64541FF), shape: "gondola", stack: 5, place: Place::Gondola, food: 0.0, legacy: false },
    // SCOREBOARD
    ItemDef { name: "Табло курорта", color: Rgba::hex(0x2E3A4AFF), shape: "scoreboard", stack: 5, place: Place::Machine(Machine::Scoreboard), food: 0.0, legacy: false },
    // SKI_RENTAL
    ItemDef { name: "Прокат", color: Rgba::hex(0xC0392BFF), shape: "rental", stack: 5, place: Place::Machine(Machine::SkiRental), food: 0.0, legacy: false },
    // PLATE
    ItemDef { name: "Нажимная плитка", color: Rgba::hex(0xC8743AFF), shape: "mirror", stack: 10, place: Place::Machine(Machine::Plate), food: 0.0, legacy: false },
    // SENSOR
    ItemDef { name: "Датчик", color: Rgba::hex(0xFFD23FFF), shape: "lamp", stack: 10, place: Place::Machine(Machine::Sensor), food: 0.0, legacy: false },
    // SIGNAL_LAMP
    ItemDef { name: "Цветная лампа", color: Rgba::hex(0x7FE6D2FF), shape: "lamp", stack: 10, place: Place::Machine(Machine::SignalLamp), food: 0.0, legacy: false },
    // PIANO
    ItemDef { name: "Мяу-пианино", color: Rgba::hex(0x8B5A2BFF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Piano), food: 0.0, legacy: false },
    // LAUNCHER
    ItemDef { name: "Салютница", color: Rgba::hex(0xC0392BFF), shape: "burner", stack: 10, place: Place::Machine(Machine::Launcher), food: 0.0, legacy: false },
    // LATCH
    ItemDef { name: "Защёлка", color: Rgba::hex(0x5FA8D3FF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Latch), food: 0.0, legacy: false },
    // DELAY
    ItemDef { name: "Задержка", color: Rgba::hex(0xB08A5AFF), shape: "mirror", stack: 10, place: Place::Machine(Machine::Delay), food: 0.0, legacy: false },
    // BLINKER
    ItemDef { name: "Мигалка", color: Rgba::hex(0xFFB24AFF), shape: "lamp", stack: 10, place: Place::Machine(Machine::Blinker), food: 0.0, legacy: false },
    // DISPENSER
    ItemDef { name: "Раздатчик", color: Rgba::hex(0x8E9AA8FF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Dispenser), food: 0.0, legacy: false },
    // NEURON
    ItemDef { name: "Нейрон", color: Rgba::hex(0x7E6BB0FF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Neuron), food: 0.0, legacy: false },
    // WORM_BURROW
    ItemDef { name: "Нора червя", color: Rgba::hex(0x8A6A50FF), shape: "cat_bed", stack: 5, place: Place::Machine(Machine::WormBurrow), food: 0.0, legacy: false },
    // WORM_FEEDER
    ItemDef { name: "Кормушка", color: Rgba::hex(0xA86E44FF), shape: "storage", stack: 5, place: Place::Machine(Machine::WormFeeder), food: 0.0, legacy: false },
    // REQUEST_BOX
    ItemDef { name: "Ящик червя", color: Rgba::hex(0xA86E44FF), shape: "chest", stack: 5, place: Place::Machine(Machine::RequestBox), food: 0.0, legacy: false },
    // WORM_SCALE
    ItemDef { name: "Чешуйка червя", color: Rgba::hex(0xC9779EFF), shape: "worm_scale", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // WORM_TOOTH
    ItemDef { name: "Каменный зуб", color: Rgba::hex(0x9AA0AEFF), shape: "worm_tooth", stack: 5, place: Place::None, food: 0.0, legacy: false },
    // WORM_DRILL
    ItemDef { name: "Кристальный бур", color: Rgba::hex(0x6FF5E0FF), shape: "worm_drill", stack: 5, place: Place::None, food: 0.0, legacy: false },
    // WORK_BASKET
    ItemDef { name: "Корзина", color: Rgba::hex(0xC89A5AFF), shape: "chest", stack: 5, place: Place::Machine(Machine::Basket), food: 0.0, legacy: false },
    // WORK_CART
    ItemDef { name: "Тележка", color: Rgba::hex(0xA86E44FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Cart), food: 0.0, legacy: false },
    // FISH_PAIL
    ItemDef { name: "Копилка", color: Rgba::hex(0x9AA4B4FF), shape: "storage", stack: 5, place: Place::Machine(Machine::Pail), food: 0.0, legacy: false },
    // RENT_SLED
    ItemDef { name: "Прокатные санки", color: Rgba::hex(0xC0392BFF), shape: "sled", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // RENT_SKIS
    ItemDef { name: "Прокатные лыжи", color: Rgba::hex(0x2E86DEFF), shape: "skis", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // RENT_SNOWBOARD
    ItemDef { name: "Прокатный сноуборд", color: Rgba::hex(0x8E44ADFF), shape: "snowboard", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // STALL
    ItemDef { name: "Прилавок", color: Rgba::hex(0xC8743AFF), shape: "chest", stack: 5, place: Place::Machine(Machine::Stall), food: 0.0, legacy: false },
    // WORK_ROD
    ItemDef { name: "Удочка", color: Rgba::hex(0x7A5230FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Rod), food: 0.0, legacy: false },
    // BUCKET
    ItemDef { name: "Ведро", color: Rgba::hex(0x9AA4B4FF), shape: "bucket", stack: 10, place: Place::Bucket(Bucket::Empty), food: 0.0, legacy: false },
    // BUCKET_WATER
    ItemDef { name: "Ведро воды", color: Rgba::hex(0x9AA4B4FF), shape: "bucket_water", stack: 10, place: Place::Bucket(Bucket::Water), food: 0.0, legacy: false },
    // BUCKET_FISH
    ItemDef { name: "Ведро с рыбкой", color: Rgba::hex(0x9AA4B4FF), shape: "bucket_fish", stack: 10, place: Place::Bucket(Bucket::Fish), food: 0.0, legacy: false },
    // RAIN_BARREL
    ItemDef { name: "Дождевая бочка", color: Rgba::hex(0xA86E44FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Barrel), food: 0.0, legacy: false },
    // MAIL_PAD
    ItemDef { name: "Почтовая площадка", color: Rgba::hex(0x6B7486FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Mail), food: 0.0, legacy: false },
    // WORKBENCH
    ItemDef { name: "Верстак", color: Rgba::hex(0xB07A48FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Bench), food: 0.0, legacy: false },
    // GUARD_POST
    ItemDef { name: "Пост сторожа", color: Rgba::hex(0x7A5230FF), shape: "lamp", stack: 5, place: Place::Machine(Machine::Guard), food: 0.0, legacy: false },
    // LATEX
    ItemDef { name: "Сок каучука", color: Rgba::hex(0xF6F1E2FF), shape: "latex", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // SULFUR
    ItemDef { name: "Сера", color: Rgba::hex(0xFFE23AFF), shape: "sulfur", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // RUBBER
    ItemDef { name: "Резиновый блок", color: Rgba::hex(0x3C3846FF), shape: "block", stack: 99, place: Place::Tile(Tile::RUBBER), food: 0.0, legacy: false },
    // SEED_RUBBER
    ItemDef { name: "Семечко каучука", color: Rgba::hex(0x3F9A6EFF), shape: "seed", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // NINJA_STAR
    ItemDef { name: "Звёздочка ниндзя", color: Rgba::hex(0xC8CED8FF), shape: "ninja_star", stack: 30, place: Place::Throw(Throw::Star), food: 0.0, legacy: false },
    // WHEAT
    ItemDef { name: "Колосок", color: Rgba::hex(0xE8C24AFF), shape: "wheat", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // FLOUR
    ItemDef { name: "Мука", color: Rgba::hex(0xF4EBD8FF), shape: "flour", stack: 30, place: Place::None, food: 0.0, legacy: false },
    // EGG
    ItemDef { name: "Яйцо", color: Rgba::hex(0xF6EBD2FF), shape: "egg", stack: 30, place: Place::None, food: 8.0, legacy: false },
    // OVEN
    ItemDef { name: "Печка", color: Rgba::hex(0xB5654AFF), shape: "oven", stack: 5, place: Place::Machine(Machine::Oven), food: 0.0, legacy: false },
    // CLAW_PICK
    ItemDef { name: "Медная кирка", color: Rgba::hex(0xF08C3CFF), shape: "claw_pick", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // CLAW_PICK_IRON
    ItemDef { name: "Железная кирка", color: Rgba { r: 0.87, g: 0.9, b: 0.94, a: 1.0 }, shape: "claw_pick", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // CLAW_PICK_CRYSTAL
    ItemDef { name: "Кристальная кирка", color: Rgba::hex(0x6FF5E0FF), shape: "claw_pick", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // ORDER_BOX
    ItemDef { name: "Ящик заказа", color: Rgba::hex(0x5E8A5AFF), shape: "chest", stack: 5, place: Place::Machine(Machine::OrderBox), food: 0.0, legacy: false },
    // COUNTER
    ItemDef { name: "Счётчик", color: Rgba::hex(0x3E5A78FF), shape: "mixer", stack: 10, place: Place::Machine(Machine::Counter), food: 0.0, legacy: false },
    // WORK_LUMBER
    ItemDef { name: "Пенёк лесоруба", color: Rgba::hex(0x8A5636FF), shape: "chest", stack: 5, place: Place::Machine(Machine::Lumber), food: 0.0, legacy: false },
    // CLOCKWORK
    ItemDef { name: "Пульт", color: Rgba::hex(0xC9A445FF), shape: "mixer", stack: 5, place: Place::Machine(Machine::Clockwork), food: 0.0, legacy: false },
    // BARK
    ItemDef { name: "Кора", color: Rgba::hex(0x7A4E36FF), shape: "block", stack: 99, place: Place::Tile(Tile::BARK), food: 0.0, legacy: false },
    // BARK_HOLLOW
    ItemDef { name: "Дупло", color: Rgba::hex(0x553422FF), shape: "sheath", stack: 99, place: Place::Sheath(3), food: 0.0, legacy: false },
    // FOLIAGE
    ItemDef { name: "Листва", color: Rgba::hex(0x4FB89AFF), shape: "block", stack: 99, place: Place::Tile(Tile::FOLIAGE), food: 0.0, legacy: false },
    // PLANKS
    ItemDef { name: "Доски", color: Rgba::hex(0xE0B07AFF), shape: "block", stack: 99, place: Place::Tile(Tile::PLANKS), food: 0.0, legacy: false },
    // ROOF
    ItemDef { name: "Черепица", color: Rgba::hex(0xE0605AFF), shape: "block", stack: 99, place: Place::Tile(Tile::ROOF), food: 0.0, legacy: false },
    // GARLAND
    ItemDef { name: "Гирлянда", color: Rgba::hex(0xFFC857FF), shape: "block", stack: 99, place: Place::Tile(Tile::GARLAND), food: 0.0, legacy: false },
    // PLANK_WALL
    ItemDef { name: "Дощатая стенка", color: Rgba::hex(0xF3DDB5FF), shape: "sheath", stack: 99, place: Place::Sheath(2), food: 0.0, legacy: false },
    // LIGHT_BUD
    ItemDef { name: "Росток света", color: Rgba::hex(0x7ACB3AFF), shape: "light_bud", stack: 10, place: Place::Machine(Machine::LightBud), food: 0.0, legacy: false },
    // PETAL_R
    ItemDef { name: "Красный лепесток", color: Rgba::hex(0xFF5A52FF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_G
    ItemDef { name: "Зелёный лепесток", color: Rgba::hex(0x5BE07AFF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_Y
    ItemDef { name: "Жёлтый лепесток", color: Rgba::hex(0xFFE14DFF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_B
    ItemDef { name: "Синий лепесток", color: Rgba::hex(0x4D9BFFFF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_M
    ItemDef { name: "Пурпурный лепесток", color: Rgba::hex(0xF06BE8FF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_C
    ItemDef { name: "Голубой лепесток", color: Rgba::hex(0x5CF2F2FF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // PETAL_W
    ItemDef { name: "Белый лепесток", color: Rgba::hex(0xFFFFFFFF), shape: "petal", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // FLOWER_LAMP
    ItemDef { name: "Фонарик-цветок", color: Rgba::hex(0xFFE14DFF), shape: "flower_lamp", stack: 20, place: Place::Machine(Machine::FlowerLamp), food: 0.0, legacy: false },
    // PETAL_RAINBOW
    ItemDef { name: "Радужный лепесток", color: Rgba::hex(0xFFE9A8FF), shape: "petal_rainbow", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // BALL
    ItemDef { name: "Мячик", color: Rgba::hex(0xF25C54FF), shape: "ball", stack: 10, place: Place::Throw(Throw::Ball), food: 0.0, legacy: false },
    // GOAL
    ItemDef { name: "Ворота", color: Rgba::hex(0xF2F6FBFF), shape: "goal", stack: 10, place: Place::Machine(Machine::Goal), food: 0.0, legacy: false },
    // FEATHER
    ItemDef { name: "Перо ночной птицы", color: Rgba { r: 0.86, g: 0.84, b: 0.96, a: 1.0 }, shape: "feather", stack: 30, place: Place::Wave(Form::Bird), food: 0.0, legacy: false },
    // CAULDRON
    ItemDef { name: "Котёл", color: Rgba::hex(0xC8743AFF), shape: "cauldron", stack: 5, place: Place::Machine(Machine::Cauldron), food: 0.0, legacy: false },
    // MOUSE_POTION
    ItemDef { name: "Мышиное зелье", color: Rgba::hex(0xB985F2FF), shape: "potion", stack: 10, place: Place::Wave(Form::Mouse), food: 0.0, legacy: false },
    // FLASK
    ItemDef { name: "Склянка", color: Rgba::hex(0xBFE3ECFF), shape: "flask", stack: 20, place: Place::Flask, food: 0.0, legacy: false },
    // FLASK_WATER
    ItemDef { name: "Склянка воды", color: Rgba::hex(0xBFE3ECFF), shape: "flask_water", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FIRE_POTION
    ItemDef { name: "Огненное зелье", color: Rgba::hex(0xFF7A3AFF), shape: "potion", stack: 10, place: Place::Wave(Form::Salamander), food: 0.0, legacy: false },
    // ICE_POTION
    ItemDef { name: "Ледяное зелье", color: Rgba::hex(0x8FD8FFFF), shape: "potion", stack: 10, place: Place::Wave(Form::Penguin), food: 0.0, legacy: false },
    // MOUNTAIN_POTION
    ItemDef { name: "Горное зелье", color: Rgba::hex(0xC8A060FF), shape: "potion", stack: 10, place: Place::Wave(Form::Mole), food: 0.0, legacy: false },
    // MUSHROOM_POTION
    ItemDef { name: "Грибное зелье", color: Rgba::hex(0x86CC5AFF), shape: "potion", stack: 10, place: Place::Wave(Form::Snail), food: 0.0, legacy: false },
    // CITY_POTION
    ItemDef { name: "Городское зелье", color: Rgba::hex(0xFF7FB0FF), shape: "potion", stack: 10, place: Place::Wave(Form::Ball), food: 0.0, legacy: false },
    // FLASK_MOUSE
    ItemDef { name: "Мышиная склянка", color: Rgba::hex(0xB985F2FF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FLASK_FIRE
    ItemDef { name: "Огненная склянка", color: Rgba::hex(0xFF7A3AFF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FLASK_ICE
    ItemDef { name: "Ледяная склянка", color: Rgba::hex(0x8FD8FFFF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FLASK_MOUNTAIN
    ItemDef { name: "Горная склянка", color: Rgba::hex(0xC8A060FF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FLASK_MUSHROOM
    ItemDef { name: "Грибная склянка", color: Rgba::hex(0x86CC5AFF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // FLASK_CITY
    ItemDef { name: "Городская склянка", color: Rgba::hex(0xFF7FB0FF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // BREAD
    ItemDef { name: "Хлеб", color: Rgba::hex(0xC98B47FF), shape: "bread", stack: 20, place: Place::None, food: 30.0, legacy: false },
    // APPLE_PIE
    ItemDef { name: "Яблочный пирог", color: Rgba::hex(0xDDA65AFF), shape: "apple_pie", stack: 20, place: Place::None, food: 50.0, legacy: false },
    // COOKIE
    ItemDef { name: "Кокосовое печенье", color: Rgba::hex(0xB9824EFF), shape: "cookie", stack: 30, place: Place::None, food: 15.0, legacy: false },
    // NET
    ItemDef { name: "Сачок", color: Rgba::hex(0xE8D9A8FF), shape: "net", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // MILK
    ItemDef { name: "Молоко", color: Rgba::hex(0xF6F3EAFF), shape: "milk", stack: 20, place: Place::None, food: 10.0, legacy: false },
    // PANCAKE
    ItemDef { name: "Блинчики", color: Rgba::hex(0xE8B868FF), shape: "pancake", stack: 30, place: Place::None, food: 20.0, legacy: false },
    // FLASHLIGHT
    ItemDef { name: "Фонарик-светлячок", color: Rgba::hex(0xFFE27AFF), shape: "flashlight", stack: 1, place: Place::None, food: 0.0, legacy: false },
    // BONE
    ItemDef { name: "Кость", color: Rgba::hex(0xEDE2C8FF), shape: "bone", stack: 99, place: Place::None, food: 0.0, legacy: false },
    // OBSIDIAN
    ItemDef { name: "Обсидиан", color: Rgba::hex(0x2E2140FF), shape: "block", stack: 99, place: Place::Tile(Tile::OBSIDIAN), food: 0.0, legacy: false },
    // FOREST_POTION
    ItemDef { name: "Лесное зелье", color: Rgba::hex(0x4FB07AFF), shape: "potion", stack: 10, place: Place::Wave(Form::Squirrel), food: 0.0, legacy: false },
    // FLASK_FOREST
    ItemDef { name: "Лесная склянка", color: Rgba::hex(0x4FB07AFF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // SAND_POTION
    ItemDef { name: "Песчаное зелье", color: Rgba::hex(0xE2B866FF), shape: "potion", stack: 10, place: Place::Wave(Form::Lizard), food: 0.0, legacy: false },
    // FLASK_SAND
    ItemDef { name: "Песчаная склянка", color: Rgba::hex(0xE2B866FF), shape: "flask_potion", stack: 20, place: Place::Throw(Throw::Flask), food: 0.0, legacy: false },
    // BASKETBALL
    ItemDef { name: "Баскетбольный мяч", color: Rgba::hex(0xE8762CFF), shape: "basketball", stack: 10, place: Place::Throw(Throw::Ball), food: 0.0, legacy: false },
    // HOOP
    ItemDef { name: "Кольцо для мяча", color: Rgba::hex(0xF2F6FBFF), shape: "hoop", stack: 10, place: Place::Machine(Machine::Hoop), food: 0.0, legacy: false },
    // DYNAMITE
    ItemDef { name: "Динамит", color: Rgba::hex(0xD8453AFF), shape: "dynamite", stack: 10, place: Place::Machine(Machine::Dynamite), food: 0.0, legacy: false },
    // ATOM_BOMB
    ItemDef { name: "Атомная бомба", color: Rgba::hex(0xE3DDCDFF), shape: "atom_bomb", stack: 5, place: Place::Machine(Machine::AtomBomb), food: 0.0, legacy: false },
    // ATOM_GLASS
    ItemDef { name: "Атомное стекло", color: Rgba::hex(0x7BD84AFF), shape: "block", stack: 99, place: Place::Tile(Tile::ATOM_GLASS), food: 0.0, legacy: false },
    // SCREEN
    ItemDef { name: "Экран", color: Rgba::hex(0x3FBF7FFF), shape: "mixer", stack: 99, place: Place::Machine(Machine::Screen), food: 0.0, legacy: false },
    // STATUE
    ItemDef { name: "Памятник", color: Rgba::hex(0xE0A020FF), shape: "statue", stack: 10, place: Place::Machine(Machine::Statue), food: 0.0, legacy: false },
    // CURE_CANDY
    ItemDef { name: "Расколдунчик", color: Rgba::hex(0xF29AD0FF), shape: "cookie", stack: 30, place: Place::None, food: 5.0, legacy: false },
];

pub(super) const RECIPES: [Recipe; 110] = [
    Recipe::new(Item::COPPER_INGOT, 1, &[(Item::COPPER_ORE, 2)], Reveal::Ingredient),
    Recipe::new(Item::IRON_INGOT, 1, &[(Item::IRON_ORE, 2)], Reveal::Ingredient),
    Recipe::new(Item::GLASS, 1, &[(Item::SAND, 2)], Reveal::Ingredient),
    Recipe::new(Item::LAMP, 1, &[(Item::CRYSTAL, 1), (Item::COAL, 1)], Reveal::Ingredient),
    Recipe::new(Item::BURNER, 1, &[(Item::STONE, 4), (Item::CLAY, 2)], Reveal::Ingredient),
    Recipe::new(Item::CHEST, 1, &[(Item::COPPER_INGOT, 3)], Reveal::Ingredient),
    Recipe::new(Item::STORAGE, 1, &[(Item::LOG, 6), (Item::COPPER_INGOT, 2)], Reveal::Always),
    Recipe::new(Item::PHAROS, 1, &[(Item::IRON_INGOT, 2), (Item::GLASS, 1), (Item::CRYSTAL, 1)], Reveal::Always),
    Recipe::new(Item::RAINBOW_CORE, 1, &[(Item::IRON_INGOT, 4), (Item::CRYSTAL, 3)], Reveal::Always),
    Recipe::new(Item::STEEL_WALL, 4, &[(Item::IRON_INGOT, 2), (Item::COAL, 1)], Reveal::Always),
    Recipe::new(Item::VENT_GRATE, 2, &[(Item::IRON_INGOT, 1), (Item::SCRAP, 2)], Reveal::Always),
    Recipe::new(Item::MIRROR, 1, &[(Item::COPPER_INGOT, 2), (Item::GLASS, 1)], Reveal::Ingredient),
    Recipe::new(Item::MIXER, 1, &[(Item::COPPER_INGOT, 2), (Item::GLASS, 2)], Reveal::Always),
    Recipe::new(Item::PRISM, 1, &[(Item::GLASS, 3)], Reveal::Ingredient),
    Recipe::new(Item::COLLECTOR, 1, &[(Item::COPPER_INGOT, 1), (Item::GLASS, 1)], Reveal::Always),
    Recipe::new(Item::ACCUMULATOR, 1, &[(Item::IRON_INGOT, 2), (Item::CRYSTAL, 1)], Reveal::Always),
    Recipe::new(Item::SIREN, 1, &[(Item::COPPER_INGOT, 2), (Item::CRYSTAL, 1), (Item::GLASS, 1)], Reveal::Always),
    Recipe::new(Item::LENS, 1, &[(Item::GLASS, 3), (Item::CRYSTAL, 2)], Reveal::Always),
    Recipe::new(Item::SPORE_BED, 1, &[(Item::COPPER_INGOT, 1), (Item::LOG, 2)], Reveal::Always),
    Recipe::new(Item::PRESS, 1, &[(Item::IRON_INGOT, 2), (Item::LOG, 2)], Reveal::Always),
    Recipe::new(Item::CAT_BED, 1, &[(Item::LOG, 3), (Item::FLOWER, 2)], Reveal::Ingredient),
    Recipe::new(Item::DOOR, 1, &[(Item::LOG, 3)], Reveal::Ingredient),
    Recipe::new(Item::SHEATH, 4, &[(Item::PANEL, 1)], Reveal::Ingredient),
    Recipe::new(Item::PLANKS, 2, &[(Item::LOG, 1)], Reveal::Ingredient),
    Recipe::new(Item::PLANK_WALL, 4, &[(Item::PLANKS, 1)], Reveal::Found(&[Item::PLANKS])),
    Recipe::new(Item::ROOF, 2, &[(Item::CLAY, 2)], Reveal::Found(&[Item::PLANKS])),
    Recipe::new(Item::BARK, 2, &[(Item::LOG, 1)], Reveal::Quiet(&[])),
    Recipe::new(Item::BARK_HOLLOW, 4, &[(Item::BARK, 1)], Reveal::Quiet(&[])),
    Recipe::new(Item::FOLIAGE, 2, &[(Item::FLOWER, 1)], Reveal::Quiet(&[])),
    Recipe::new(Item::GARLAND, 1, &[(Item::LAMP, 1), (Item::FLOWER, 1)], Reveal::Quiet(&[])),
    Recipe::new(Item::FIREWORK, 2, &[(Item::COAL, 1), (Item::FLOWER, 1)], Reveal::Quiet(&[Item::ELYTRA])),
    Recipe::new(Item::EMBER, 1, &[(Item::COAL, 3), (Item::GLASS, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::COLOR_GLASS, 2, &[(Item::GLASS, 2), (Item::FLOWER, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::SHUTTER, 1, &[(Item::COPPER_INGOT, 2), (Item::GLASS, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::SENSOR])),
    Recipe::new(Item::LEVER, 1, &[(Item::STONE, 2), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::BUTTON, 2, &[(Item::STONE, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::LIGHT_DOOR, 2, &[(Item::LOG, 2), (Item::GLASS, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::SHAPER, 1, &[(Item::IRON_INGOT, 1), (Item::LOG, 1)], Reveal::Snow),
    Recipe::new(Item::SLED, 1, &[(Item::LOG, 4), (Item::IRON_INGOT, 1)], Reveal::Snow),
    Recipe::new(Item::SKIS, 1, &[(Item::LOG, 4), (Item::COPPER_INGOT, 1)], Reveal::Snow),
    Recipe::new(Item::SNOWBOARD, 1, &[(Item::LOG, 3), (Item::COPPER_INGOT, 1), (Item::IRON_INGOT, 1)], Reveal::Snow),
    Recipe::new(Item::ICE, 1, &[(Item::SNOW, 4)], Reveal::Snow),
    Recipe::new(Item::PYLON, 1, &[(Item::IRON_INGOT, 1), (Item::LOG, 3)], Reveal::Found(&[Item::IRON_INGOT])),
    Recipe::new(Item::CABLE, 2, &[(Item::IRON_INGOT, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::IRON_INGOT])),
    Recipe::new(Item::GONDOLA, 1, &[(Item::IRON_INGOT, 2), (Item::LOG, 2), (Item::GLASS, 1)], Reveal::Found(&[Item::IRON_INGOT])),
    Recipe::new(Item::SCOREBOARD, 1, &[(Item::GLASS, 2), (Item::COPPER_INGOT, 2), (Item::CRYSTAL, 1)], Reveal::Snow),
    Recipe::new(Item::SKI_RENTAL, 1, &[(Item::LOG, 6), (Item::IRON_INGOT, 1)], Reveal::Snow),
    Recipe::new(Item::PLATE, 2, &[(Item::STONE, 2), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::SENSOR])),
    Recipe::new(Item::SENSOR, 1, &[(Item::GLASS, 1), (Item::COPPER_INGOT, 1), (Item::STONE, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::FISH_PAIL])),
    Recipe::new(Item::SIGNAL_LAMP, 2, &[(Item::GLASS, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::PIANO, 1, &[(Item::LOG, 2), (Item::COPPER_INGOT, 1), (Item::GLASS, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::SENSOR])),
    Recipe::new(Item::LAUNCHER, 1, &[(Item::COPPER_INGOT, 2), (Item::COAL, 2), (Item::FLOWER, 1)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::LATCH, 1, &[(Item::COPPER_INGOT, 1), (Item::GLASS, 1), (Item::COAL, 1)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::DELAY, 2, &[(Item::COPPER_INGOT, 1), (Item::LOG, 1), (Item::STONE, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::SENSOR])),
    Recipe::new(Item::BLINKER, 1, &[(Item::COPPER_INGOT, 1), (Item::GLASS, 1), (Item::CRYSTAL, 1)], Reveal::Found(&[Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::SIGNAL_LAMP, Item::SENSOR])),
    Recipe::new(Item::DISPENSER, 1, &[(Item::IRON_INGOT, 1), (Item::COPPER_INGOT, 1), (Item::LOG, 2)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::NEURON, 1, &[(Item::COPPER_INGOT, 2), (Item::GLASS, 1), (Item::CRYSTAL, 1)], Reveal::Quiet(&[])),
    Recipe::new(Item::WORM_BURROW, 1, &[(Item::LOG, 4), (Item::CLAY, 6)], Reveal::Quiet(&[Item::WORM_BURROW])),
    Recipe::new(Item::WORM_FEEDER, 1, &[(Item::LOG, 3), (Item::STONE, 2)], Reveal::Quiet(&[Item::WORM_BURROW])),
    Recipe::new(Item::REQUEST_BOX, 1, &[(Item::LOG, 4), (Item::COPPER_INGOT, 1)], Reveal::Quiet(&[Item::WORM_BURROW])),
    Recipe::new(Item::WORM_TOOTH, 1, &[(Item::IRON_INGOT, 8), (Item::WORM_SCALE, 1)], Reveal::Found(&[Item::WORM_SCALE])),
    Recipe::new(Item::WORM_DRILL, 1, &[(Item::CRYSTAL, 10), (Item::IRON_INGOT, 4), (Item::WORM_SCALE, 3)], Reveal::Found(&[Item::WORM_SCALE])),
    Recipe::new(Item::WORK_BASKET, 1, &[(Item::LOG, 2), (Item::FLOWER, 3)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::WORK_CART, 1, &[(Item::LOG, 5), (Item::COPPER_INGOT, 1), (Item::IRON_INGOT, 1)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::FISH_PAIL, 1, &[(Item::COPPER_INGOT, 2), (Item::IRON_INGOT, 1)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::WORKBENCH, 1, &[(Item::LOG, 4), (Item::IRON_INGOT, 2)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::GUARD_POST, 1, &[(Item::LOG, 3), (Item::LAMP, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::STALL, 1, &[(Item::LOG, 6), (Item::FLOWER, 2)], Reveal::Village),
    Recipe::new(Item::WORK_ROD, 1, &[(Item::LOG, 3), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::COPPER_INGOT])),
    Recipe::new(Item::BUCKET, 1, &[(Item::COPPER_INGOT, 2)], Reveal::Found(&[Item::COPPER_INGOT])),
    Recipe::new(Item::FLASK, 2, &[(Item::GLASS, 1)], Reveal::Ingredient),
    Recipe::new(Item::RAIN_BARREL, 1, &[(Item::LOG, 6), (Item::IRON_INGOT, 1)], Reveal::Found(&[Item::IRON_INGOT])),
    Recipe::new(Item::MAIL_PAD, 1, &[(Item::IRON_INGOT, 4), (Item::COPPER_INGOT, 2), (Item::GLASS, 2)], Reveal::Found(&[Item::STALL])),
    Recipe::new(Item::PANEL, 4, &[(Item::SPORE_FIBER, 2)], Reveal::Ingredient),
    Recipe::new(Item::RUBBER, 2, &[(Item::LATEX, 2), (Item::SULFUR, 1)], Reveal::Ingredient),
    Recipe::new(Item::FLOUR, 1, &[(Item::WHEAT, 3)], Reveal::Ingredient),
    Recipe::new(Item::OVEN, 1, &[(Item::CLAY, 8), (Item::STONE, 4)], Reveal::Found(&[Item::WHEAT, Item::FLOUR, Item::EGG, Item::PIE, Item::BREAD, Item::APPLE_PIE, Item::COOKIE, Item::MILK, Item::PANCAKE])),
    Recipe::new(Item::CLAW_PICK, 1, &[(Item::COPPER_INGOT, 3), (Item::LOG, 2)], Reveal::Found(&[Item::COPPER_INGOT])),
    Recipe::new(Item::CLAW_PICK_IRON, 1, &[(Item::CLAW_PICK, 1), (Item::IRON_INGOT, 3)], Reveal::Found(&[Item::CLAW_PICK])),
    Recipe::new(Item::CLAW_PICK_CRYSTAL, 1, &[(Item::CLAW_PICK_IRON, 1), (Item::CRYSTAL, 3)], Reveal::Found(&[Item::CLAW_PICK_IRON])),
    Recipe::new(Item::ORDER_BOX, 1, &[(Item::LOG, 4), (Item::IRON_INGOT, 1)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::COUNTER, 1, &[(Item::COPPER_INGOT, 2), (Item::GLASS, 1), (Item::COAL, 1)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::WORK_LUMBER, 1, &[(Item::LOG, 3), (Item::IRON_INGOT, 2)], Reveal::Found(&[Item::WORK_BASKET])),
    Recipe::new(Item::CLOCKWORK, 1, &[(Item::COPPER_INGOT, 2), (Item::IRON_INGOT, 1), (Item::GLASS, 1), (Item::CRYSTAL, 1)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::LIGHT_BUD, 1, &[(Item::FLOWER, 2), (Item::LAMP, 1)], Reveal::Found(&[Item::BURNER, Item::MIRROR, Item::FISH_PAIL])),
    Recipe::new(Item::FLOWER_LAMP, 1, &[(Item::LAMP, 1), (Item::GLASS, 1)], Reveal::Found(&[Item::PETAL_R, Item::PETAL_G, Item::PETAL_Y, Item::PETAL_B, Item::PETAL_M, Item::PETAL_C, Item::PETAL_W, Item::PETAL_RAINBOW])),
    Recipe::new(Item::BALL, 1, &[(Item::RUBBER, 1)], Reveal::Ingredient),
    Recipe::new(Item::GOAL, 1, &[(Item::PLANKS, 3), (Item::RUBBER, 1)], Reveal::Found(&[Item::RUBBER, Item::BALL])),
    Recipe::new(Item::CAULDRON, 1, &[(Item::COPPER_INGOT, 3), (Item::STONE, 2)], Reveal::Found(&[Item::COPPER_INGOT])),
    Recipe::new(Item::ELYTRA, 1, &[(Item::FEATHER, 12)], Reveal::Ingredient),
    Recipe::new(Item::FLASK_MOUSE, 1, &[(Item::MOUSE_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::MOUSE_POTION])),
    Recipe::new(Item::FLASK_FIRE, 1, &[(Item::FIRE_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::FIRE_POTION])),
    Recipe::new(Item::FLASK_ICE, 1, &[(Item::ICE_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::ICE_POTION])),
    Recipe::new(Item::FLASK_MOUNTAIN, 1, &[(Item::MOUNTAIN_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::MOUNTAIN_POTION])),
    Recipe::new(Item::FLASK_MUSHROOM, 1, &[(Item::MUSHROOM_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::MUSHROOM_POTION])),
    Recipe::new(Item::FLASK_CITY, 1, &[(Item::CITY_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::CITY_POTION])),
    Recipe::new(Item::FLASK_FOREST, 1, &[(Item::FOREST_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::FOREST_POTION])),
    Recipe::new(Item::FLASK_SAND, 1, &[(Item::SAND_POTION, 1), (Item::FLASK, 1)], Reveal::Found(&[Item::SAND_POTION])),
    Recipe::new(Item::NET, 1, &[(Item::LOG, 2), (Item::WHEAT, 4)], Reveal::Found(&[Item::WHEAT, Item::FEATHER])),
    Recipe::new(Item::FLASHLIGHT, 1, &[(Item::LAMP, 1), (Item::COPPER_INGOT, 1)], Reveal::Found(&[Item::LAMP])),
    Recipe::new(Item::BASKETBALL, 1, &[(Item::RUBBER, 2)], Reveal::Found(&[Item::RUBBER, Item::BALL])),
    Recipe::new(Item::HOOP, 1, &[(Item::PLANKS, 2), (Item::IRON_INGOT, 1)], Reveal::Found(&[Item::RUBBER, Item::BALL])),
    Recipe::new(Item::DYNAMITE, 1, &[(Item::SULFUR, 12), (Item::COAL, 8), (Item::CRYSTAL, 6)], Reveal::Found(&[Item::SULFUR])),
    Recipe::new(Item::ATOM_BOMB, 1, &[(Item::DYNAMITE, 7), (Item::IRON_INGOT, 4), (Item::CRYSTAL, 13)], Reveal::Found(&[Item::DYNAMITE])),
    Recipe::new(Item::SCREEN, 2, &[(Item::COPPER_INGOT, 1), (Item::GLASS, 2)], Reveal::Found(&[Item::PLATE, Item::SENSOR, Item::SHUTTER, Item::PIANO, Item::DELAY, Item::BLINKER, Item::NEURON])),
    Recipe::new(Item::STATUE, 1, &[(Item::STONE, 8), (Item::COPPER_INGOT, 2)], Reveal::Found(&[Item::COPPER_INGOT])),
    Recipe::new(Item::CURE_CANDY, 1, &[(Item::CLAY, 3)], Reveal::Cure),
    Recipe::new(Item::CURE_CANDY, 1, &[(Item::STONE, 3)], Reveal::Cure),
    Recipe::new(Item::CURE_CANDY, 1, &[(Item::SAND, 3)], Reveal::Cure),
    Recipe::new(Item::CURE_CANDY, 1, &[(Item::SNOW, 3)], Reveal::Cure),
];

/// Имена поверхности по краям: рельеф один, а называется по-своему.
pub(super) const BIOME_NAMES: [(Tile, Biome, &str); 5] = [
    (Tile::GRASS, Biome::Snow, "Снег"),
    (Tile::GRASS, Biome::Mushroom, "Мицелий"),
    (Tile::DIRT, Biome::Snow, "Мёрзлая глина"),
    (Tile::MOSS, Biome::Snow, "Сугроб"),
    (Tile::MOSS, Biome::Mushroom, "Кочка мицелия"),
];

/// Зелье и его склянка для розыгрыша.
pub(super) const FLASKS: [(Item, Item); 8] = [
    (Item::MOUSE_POTION, Item::FLASK_MOUSE),
    (Item::FIRE_POTION, Item::FLASK_FIRE),
    (Item::ICE_POTION, Item::FLASK_ICE),
    (Item::MOUNTAIN_POTION, Item::FLASK_MOUNTAIN),
    (Item::MUSHROOM_POTION, Item::FLASK_MUSHROOM),
    (Item::CITY_POTION, Item::FLASK_CITY),
    (Item::FOREST_POTION, Item::FLASK_FOREST),
    (Item::SAND_POTION, Item::FLASK_SAND),
];

/// Чертежи под именами, которыми они лежат в сохранении.
pub(super) const BLUEPRINTS: [(&str, Item); 11] = [
    ("MIXER", Item::MIXER),
    ("PHAROS", Item::PHAROS),
    ("COLLECTOR", Item::COLLECTOR),
    ("ACCUMULATOR", Item::ACCUMULATOR),
    ("STEEL_WALL", Item::STEEL_WALL),
    ("VENT_GRATE", Item::VENT_GRATE),
    ("SIREN", Item::SIREN),
    ("LENS", Item::LENS),
    ("RAINBOW_CORE", Item::RAINBOW_CORE),
    ("SPORE_BED", Item::SPORE_BED),
    ("PRESS", Item::PRESS),
];

/// Разделы списка рецептов, строка — Section.
pub(super) const SECTIONS: [SectionDef; 7] = [
    SectionDef { name: "Основа", about: "Слитки, стекло, сундук, стены, двери, резина, кирка-коготь — с чего всё начинается", icon: Item::CHEST, items: &[Item::COPPER_INGOT, Item::IRON_INGOT, Item::GLASS, Item::PANEL, Item::LAMP, Item::CHEST, Item::STORAGE, Item::DOOR, Item::SHEATH, Item::STEEL_WALL, Item::VENT_GRATE, Item::CAT_BED, Item::FIREWORK, Item::RUBBER, Item::CLAW_PICK, Item::CLAW_PICK_IRON, Item::CLAW_PICK_CRYSTAL, Item::PLANKS, Item::PLANK_WALL, Item::ROOF, Item::BARK, Item::BARK_HOLLOW, Item::FOLIAGE, Item::GARLAND, Item::FLOWER_LAMP, Item::BALL, Item::GOAL, Item::BASKETBALL, Item::HOOP, Item::STATUE, Item::CURE_CANDY, Item::ELYTRA, Item::FLASK, Item::NET, Item::FLASHLIGHT, Item::DYNAMITE, Item::ATOM_BOMB] },
    SectionDef { name: "Лучи", about: "Горелка и всё, что ведёт, красит и ловит её луч", icon: Item::BURNER, items: &[Item::BURNER, Item::MIRROR, Item::MIXER, Item::PRISM, Item::COLLECTOR, Item::ACCUMULATOR, Item::PHAROS, Item::LENS, Item::RAINBOW_CORE, Item::SIREN, Item::SPORE_BED, Item::PRESS, Item::LIGHT_BUD] },
    SectionDef { name: "Логика", about: "Огонёк, рычаги, датчики и блоки, которые думают", icon: Item::LEVER, items: &[Item::EMBER, Item::COLOR_GLASS, Item::SHUTTER, Item::LEVER, Item::BUTTON, Item::LIGHT_DOOR, Item::PLATE, Item::SENSOR, Item::SIGNAL_LAMP, Item::PIANO, Item::LAUNCHER, Item::LATCH, Item::DELAY, Item::BLINKER, Item::DISPENSER, Item::NEURON, Item::COUNTER, Item::CLOCKWORK, Item::SCREEN] },
    SectionDef { name: "Хозяйство", about: "Места для работников, сундук, ящик заказа, копилка, прилавок, удочка, почта, мука и печка", icon: Item::WORK_BASKET, items: &[Item::WORK_BASKET, Item::WORK_CART, Item::FISH_PAIL, Item::WORKBENCH, Item::GUARD_POST, Item::STALL, Item::WORK_ROD, Item::BUCKET, Item::RAIN_BARREL, Item::MAIL_PAD, Item::FLOUR, Item::OVEN, Item::ORDER_BOX, Item::WORK_LUMBER, Item::CAULDRON, Item::FLASK_MOUSE, Item::FLASK_FIRE, Item::FLASK_ICE, Item::FLASK_MOUNTAIN, Item::FLASK_MUSHROOM, Item::FLASK_CITY, Item::FLASK_FOREST, Item::FLASK_SAND] },
    SectionDef { name: "Червь", about: "Нора, кормушка, ящик червя и снаряжение червя", icon: Item::WORM_BURROW, items: &[Item::WORM_BURROW, Item::WORM_FEEDER, Item::REQUEST_BOX, Item::WORM_TOOTH, Item::WORM_DRILL] },
    SectionDef { name: "Курорт", about: "Снег, санки и лыжи, канатка, табло и прокат", icon: Item::SKIS, items: &[Item::SHAPER, Item::SLED, Item::SKIS, Item::SNOWBOARD, Item::ICE, Item::PYLON, Item::CABLE, Item::GONDOLA, Item::SCOREBOARD, Item::SKI_RENTAL] },
    SectionDef { name: "Сырьё", about: "Руда, семена, еда и находки — то, что лапками не делают", icon: Item::COAL, items: &[] },
];

/// Рецепт показывают и в другом разделе.
pub(super) const ALSO: [(Item, Section); 1] = [(Item::CHEST, Section::Farm)];
