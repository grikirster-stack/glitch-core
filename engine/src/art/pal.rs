//! Палитра игры: DB.PAL и цвета блоков из scripts/autoload/db.gd.
use super::Color;

const fn c(rgb: u32) -> Color {
    Color::hex(rgb)
}

// Поверхность: глина, лишайник.
pub const S_BASE: Color = c(0xB58A72);
pub const S_DARK: Color = c(0x94685A);
pub const S_HI: Color = c(0xCDA48A);
pub const S_TOP: Color = c(0xC9A445);
pub const S_TOP2: Color = c(0xF2D27A);
// Средние пещеры: фиолетовый камень и бирюзовый мицелий.
pub const M_BASE: Color = c(0x5D4A68);
pub const M_DARK: Color = c(0x3D3049);
pub const M_HI: Color = c(0x7B6786);
pub const M_GLOW: Color = c(0x7FE6D2);
// Глубина у лавы.
pub const D_BASE: Color = c(0x6B3035);
pub const D_DARK: Color = c(0x461D25);
pub const D_HI: Color = c(0x94474A);
pub const D_GLOW: Color = c(0xFF9A5C);
pub const BED: Color = c(0x241A22);
pub const COPPER: Color = c(0xF08C3C);
pub const CRYSTAL: Color = c(0x6FF5E0);
pub const CRYSTAL_D: Color = c(0x21807E);
pub const SCRAP: Color = c(0x9A9E94);
pub const SCRAP_D: Color = c(0x4E423C);
pub const SAND: Color = c(0xE2C79C);
pub const SAND_D: Color = c(0xC4A47A);
pub const SAND_HI: Color = c(0xF2DDB8);
pub const LAVA: Color = c(0xFF7A2E);
pub const LAVA_HI: Color = c(0xFFD86E);
pub const WATER_HI: Color = c(0xC4E6E0);
pub const WATER_TOP: Color = c(0x93D4D1);
pub const WATER_DEEP: Color = c(0x24538C);
// Металл базы.
pub const METAL: Color = c(0xE3DDCD);
pub const METAL_D: Color = c(0xA39E92);
pub const METAL_HI: Color = c(0xFFF8EA);
pub const FRAME: Color = c(0x5E6B78);
pub const HAZARD: Color = c(0xE3B341);
pub const SCREEN: Color = c(0x23353A);
pub const SCREEN_HI: Color = c(0x8CF0C8);
pub const BIO: Color = c(0x7FE6D2);
// Свечник.
pub const FL1: Color = c(0xF2B8A0);
pub const FL1_D: Color = c(0xC47E78);
pub const FL3: Color = c(0xF4EBCF);
// Снег и лёд.
pub const SNOW: Color = c(0xF2F6FB);
pub const SNOW_D: Color = c(0xC9D6E6);
pub const SNOW_HI: Color = c(0xFFFFFF);
pub const SNOW_BLUE: Color = c(0xA9C6E8);
pub const FROST: Color = c(0xB9C2D0);
pub const FROST_D: Color = c(0x8C97AA);
pub const FROST_HI: Color = c(0xDCE4EE);
pub const ICE: Color = c(0xBFE6F5);
pub const ICE_D: Color = c(0x86C2DE);
pub const ICE_HI: Color = c(0xF2FCFF);
// Грибной лес.
pub const MYC: Color = c(0x6E5680);
pub const MYC_D: Color = c(0x4A3858);
pub const MYC_HI: Color = c(0x8E74A2);
pub const MYC_TOP: Color = c(0x9A72D0);
pub const MYC_TOP2: Color = c(0xC6A8F0);
pub const CAP: Color = c(0xE0483E);
pub const CAP_D: Color = c(0xA8302E);
pub const CAP_HI: Color = c(0xF47A62);
pub const CAP_SPOT: Color = c(0xFFF4EA);
// Резина и сера.
pub const RUBBER: Color = c(0x3C3846);
pub const RUBBER_D: Color = c(0x25222C);
pub const RUBBER_HI: Color = c(0x5E5A6A);
pub const RUBBER_GLOSS: Color = c(0xA9A4B8);
pub const SULFUR: Color = c(0xFFE23A);
pub const SULFUR_D: Color = c(0x9A7A12);
pub const SULFUR_HI: Color = c(0xFFF8B8);
// Город котиков.
pub const PAVE: Color = c(0xB9B2C8);
pub const PAVE_D: Color = c(0x8A8399);
pub const PAVE_HI: Color = c(0xDDD8E8);
pub const PAVE_GAP: Color = c(0x5F586E);
pub const C_BASE: Color = c(0xA7867C);
pub const C_DARK: Color = c(0x84655F);
pub const C_HI: Color = c(0xC2A093);
// Ёлочный лес.
pub const F_BASE: Color = c(0x6A4E3A);
pub const F_DARK: Color = c(0x46322A);
pub const F_HI: Color = c(0x8A6A4C);
pub const F_MOSS: Color = c(0x4E8A3E);
pub const F_MOSS2: Color = c(0x86B65A);
pub const F_MOSS_D: Color = c(0x2E5A30);
pub const F_NEEDLE: Color = c(0xA8743E);
pub const F_NEEDLE2: Color = c(0xD09A58);
// Костяной край.
pub const B_BASE: Color = c(0xC08A58);
pub const B_DARK: Color = c(0x8E5E3A);
pub const B_HI: Color = c(0xDCAA72);
pub const B_GRASS: Color = c(0xC8B060);
pub const B_GRASS2: Color = c(0xE8D48A);
pub const B_CRACK: Color = c(0x6E4428);
pub const BONE: Color = c(0xEDE2C8);
pub const BONE_D: Color = c(0xB8A47E);
pub const BONE_HI: Color = c(0xFFFCF0);
pub const BONE_OUT: Color = c(0x4A3424);
// Обсидиан и атомное стекло.
pub const OBS: Color = c(0x22182E);
pub const OBS_D: Color = c(0x130D1B);
pub const OBS_DEEP: Color = c(0x0B0710);
pub const OBS_FACET: Color = c(0x2E2140);
pub const OBS_HI: Color = c(0x4A3868);
pub const OBS_GLINT: Color = c(0x9C84D8);
pub const OBS_SPARK: Color = c(0xE4D8FF);
pub const ATOM: Color = c(0x7BD84A);
pub const ATOM_D: Color = c(0x3F8F2E);
pub const ATOM_DEEP: Color = c(0x27601F);
pub const ATOM_HI: Color = c(0xC9F58A);
pub const ATOM_SPARK: Color = c(0xF6FFD8);
// Дерево брёвен и настил мастерской.
pub const WOOD: Color = c(0xA86E44);
pub const WOOD_D: Color = c(0x7A4A2C);
pub const WOOD_HI: Color = c(0xC89260);
pub const WOOD_OUT: Color = c(0x4A2C1E);
pub const PLANK_SEAM: Color = c(0x8E5A3A);
pub const PLANK_NAIL: Color = c(0xC98A4B);
pub const TERMINAL_EAR: Color = c(0xF2A8B8);
pub const TERMINAL_BACK: Color = c(0x4A4650);
pub const IRON_METAL: Color = Color::rgb(0.80, 0.84, 0.89);
// Двор у Большого дерева. В тройках основа, тень и блик.
pub const YARD_BARK: [Color; 3] = [c(0x7A4E36), c(0x553422), c(0x9C6A48)];
pub const YARD_LEAF: [Color; 3] = [c(0x4FB89A), c(0x2F7F72), c(0x8FE0C0)];
pub const YARD_BLOSSOM: Color = c(0xFFD1E8);
pub const YARD_PLANK: [Color; 3] = [c(0xE0B07A), c(0xA8743E), c(0xF6D9A8)];
pub const YARD_WALL: [Color; 3] = [c(0xF3DDB5), c(0xCDAE80), c(0xFFF1D6)];
pub const YARD_ROOF: [Color; 3] = [c(0xE0605A), c(0x9E2E2B), c(0xF59A8C)];
pub const YARD_GLOW: [Color; 3] = [c(0xFFC857), c(0xB86A1E), c(0xFFF3C4)];
pub const YARD_WIRE: Color = c(0x6B4A3A);
pub const YARD_TASSEL: Color = c(0xE0605A);
pub const GEL: [Color; 4] = [c(0x8FE3CF), c(0x4E9E95), c(0xE6FFF7), c(0x5E5470)];

/// Номера `IDs.T`, у которых есть своя картинка.
pub mod id {
    pub use crate::terrain::tile::{
        BEDROCK, COAL_ORE, COPPER_ORE, CRYSTAL_ORE, DIRT, FOSSIL, GLASS, GRASS, IRON_ORE, LAVA,
        LEAVES, LIGHT_CRYSTAL, MOSS, OBSIDIAN, PANEL, SAND, SANDSTONE, SCRAP_ORE, STEEL, STONE,
        SULFUR_ORE, TERMINAL, TREE, WATER,
    };
    pub const LOG: u8 = 6;
    pub const COPPER_BLOCK: u8 = 20;
    pub const IRON_BLOCK: u8 = 21;
    pub const CRYSTAL_BLOCK: u8 = 22;
    pub const RELAY_CORE: u8 = 25;
    pub const STEEL_WALL: u8 = 27;
    pub const AIRLOCK: u8 = 28;
    pub const AIRLOCK_OPEN: u8 = 29;
    pub const VENT_GRATE: u8 = 30;
    pub const ROOM_PANEL: u8 = 31;
    pub const DOOR: u8 = 32;
    pub const DOOR_OPEN: u8 = 33;
    pub const ICE: u8 = 34;
    pub const MUSH_CAP: u8 = 35;
    pub const CUSTOM_0: u8 = 36;
    pub const CUSTOM_7: u8 = 43;
    pub const LIGHT_DOOR: u8 = 44;
    pub const LIGHT_DOOR_OPEN: u8 = 45;
    pub const SNOW: u8 = 46;
    pub const SNOW_RAMP_R: u8 = 47;
    pub const SNOW_RAMP_L: u8 = 48;
    pub const SNOW_HALF: u8 = 49;
    pub const RUBBER: u8 = 50;
    pub const BARK: u8 = 52;
    pub const FOLIAGE: u8 = 53;
    pub const PLANKS: u8 = 54;
    pub const ROOF: u8 = 55;
    pub const GARLAND: u8 = 56;
    pub const GEL: u8 = 57;
    pub const ATOM_GLASS: u8 = 60;
}
