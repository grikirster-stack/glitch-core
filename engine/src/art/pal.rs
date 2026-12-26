//! Палитра игры: DB.PAL и цвета блоков из scripts/autoload/db.gd.
use crate::catalog::Rgba;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Тона одного материала, от блика к тени.
pub type Tones<const N: usize> = [Rgba; N];

/// Тона из чисел палитры.
pub const fn tones<const N: usize>(rgb: [u32; N]) -> Tones<N> {
    let mut list = [Rgba::WHITE; N];
    let mut i = 0;
    while i < N {
        list[i] = c(rgb[i]);
        i += 1;
    }
    list
}

// Поверхность: глина, лишайник.
pub const S_BASE: Rgba = c(0xB58A72);
pub const S_DARK: Rgba = c(0x94685A);
pub const S_HI: Rgba = c(0xCDA48A);
pub const S_TOP: Rgba = c(0xC9A445);
pub const S_TOP2: Rgba = c(0xF2D27A);
// Средние пещеры: фиолетовый камень и бирюзовый мицелий.
pub const M_BASE: Rgba = c(0x5D4A68);
pub const M_DARK: Rgba = c(0x3D3049);
pub const M_HI: Rgba = c(0x7B6786);
pub const M_GLOW: Rgba = c(0x7FE6D2);
// Глубина у лавы.
pub const D_BASE: Rgba = c(0x6B3035);
pub const D_DARK: Rgba = c(0x461D25);
pub const D_HI: Rgba = c(0x94474A);
pub const D_GLOW: Rgba = c(0xFF9A5C);
pub const BED: Rgba = c(0x241A22);
pub const COPPER: Rgba = c(0xF08C3C);
pub const CRYSTAL: Rgba = c(0x6FF5E0);
pub const CRYSTAL_D: Rgba = c(0x21807E);
pub const SCRAP: Rgba = c(0x9A9E94);
pub const SCRAP_D: Rgba = c(0x4E423C);
pub const SAND: Rgba = c(0xE2C79C);
pub const SAND_D: Rgba = c(0xC4A47A);
pub const SAND_HI: Rgba = c(0xF2DDB8);
pub const LAVA: Rgba = c(0xFF7A2E);
pub const LAVA_HI: Rgba = c(0xFFD86E);
pub const WATER_HI: Rgba = c(0xC4E6E0);
pub const WATER_TOP: Rgba = c(0x93D4D1);
pub const WATER_DEEP: Rgba = c(0x24538C);
// Металл базы.
pub const METAL: Rgba = c(0xE3DDCD);
pub const METAL_D: Rgba = c(0xA39E92);
pub const METAL_HI: Rgba = c(0xFFF8EA);
pub const FRAME: Rgba = c(0x5E6B78);
pub const HAZARD: Rgba = c(0xE3B341);
pub const SCREEN: Rgba = c(0x23353A);
pub const SCREEN_HI: Rgba = c(0x8CF0C8);
pub const BIO: Rgba = c(0x7FE6D2);
pub const BIO_CORE: Rgba = c(0xE8FFF8);
// Свечник.
pub const FL1: Rgba = c(0xF2B8A0);
pub const FL1_D: Rgba = c(0xC47E78);
pub const FL3: Rgba = c(0xF4EBCF);
// Пузырник и трутовик, мешки глубин.
pub const FL2: Rgba = c(0xDCCDEA);
pub const FL2_D: Rgba = c(0xA68FBC);
pub const SAC: Rgba = c(0xC8786A);
pub const SAC_HI: Rgba = c(0xE8A090);
// Снег и лёд.
pub const SNOW: Rgba = c(0xF2F6FB);
pub const SNOW_D: Rgba = c(0xC9D6E6);
pub const SNOW_HI: Rgba = c(0xFFFFFF);
pub const SNOW_BLUE: Rgba = c(0xA9C6E8);
pub const FROST: Rgba = c(0xB9C2D0);
pub const FROST_D: Rgba = c(0x8C97AA);
pub const FROST_HI: Rgba = c(0xDCE4EE);
pub const ICE: Rgba = c(0xBFE6F5);
pub const ICE_D: Rgba = c(0x86C2DE);
pub const ICE_HI: Rgba = c(0xF2FCFF);
// Грибной лес.
pub const MYC: Rgba = c(0x6E5680);
pub const MYC_D: Rgba = c(0x4A3858);
pub const MYC_HI: Rgba = c(0x8E74A2);
pub const MYC_TOP: Rgba = c(0x9A72D0);
pub const MYC_TOP2: Rgba = c(0xC6A8F0);
pub const CAP: Rgba = c(0xE0483E);
pub const CAP_D: Rgba = c(0xA8302E);
pub const CAP_HI: Rgba = c(0xF47A62);
pub const CAP_SPOT: Rgba = c(0xFFF4EA);
// Резина и сера.
pub const RUBBER: Rgba = c(0x3C3846);
pub const RUBBER_D: Rgba = c(0x25222C);
pub const RUBBER_HI: Rgba = c(0x5E5A6A);
pub const RUBBER_GLOSS: Rgba = c(0xA9A4B8);
pub const SULFUR: Rgba = c(0xFFE23A);
pub const SULFUR_D: Rgba = c(0x9A7A12);
pub const SULFUR_HI: Rgba = c(0xFFF8B8);
// Город котиков.
pub const PAVE: Rgba = c(0xB9B2C8);
pub const PAVE_D: Rgba = c(0x8A8399);
pub const PAVE_HI: Rgba = c(0xDDD8E8);
pub const PAVE_GAP: Rgba = c(0x5F586E);
pub const C_BASE: Rgba = c(0xA7867C);
pub const C_DARK: Rgba = c(0x84655F);
pub const C_HI: Rgba = c(0xC2A093);
// Ёлочный лес.
pub const F_BASE: Rgba = c(0x6A4E3A);
pub const F_DARK: Rgba = c(0x46322A);
pub const F_HI: Rgba = c(0x8A6A4C);
pub const F_MOSS: Rgba = c(0x4E8A3E);
pub const F_MOSS2: Rgba = c(0x86B65A);
pub const F_MOSS_D: Rgba = c(0x2E5A30);
pub const F_NEEDLE: Rgba = c(0xA8743E);
pub const F_NEEDLE2: Rgba = c(0xD09A58);
// Костяной край.
pub const B_BASE: Rgba = c(0xC08A58);
pub const B_DARK: Rgba = c(0x8E5E3A);
pub const B_HI: Rgba = c(0xDCAA72);
pub const B_GRASS: Rgba = c(0xC8B060);
pub const B_GRASS2: Rgba = c(0xE8D48A);
pub const B_CRACK: Rgba = c(0x6E4428);
pub const BONE: Rgba = c(0xEDE2C8);
pub const BONE_D: Rgba = c(0xB8A47E);
pub const BONE_HI: Rgba = c(0xFFFCF0);
pub const BONE_OUT: Rgba = c(0x4A3424);
// Обсидиан и атомное стекло.
pub const OBS: Rgba = c(0x22182E);
pub const OBS_D: Rgba = c(0x130D1B);
pub const OBS_DEEP: Rgba = c(0x0B0710);
pub const OBS_FACET: Rgba = c(0x2E2140);
pub const OBS_HI: Rgba = c(0x4A3868);
pub const OBS_GLINT: Rgba = c(0x9C84D8);
pub const OBS_SPARK: Rgba = c(0xE4D8FF);
pub const ATOM: Rgba = c(0x7BD84A);
pub const ATOM_D: Rgba = c(0x3F8F2E);
pub const ATOM_DEEP: Rgba = c(0x27601F);
pub const ATOM_HI: Rgba = c(0xC9F58A);
pub const ATOM_SPARK: Rgba = c(0xF6FFD8);
// Дерево брёвен и настил мастерской.
pub const WOOD: Rgba = c(0xA86E44);
pub const WOOD_D: Rgba = c(0x7A4A2C);
pub const WOOD_HI: Rgba = c(0xC89260);
pub const WOOD_OUT: Rgba = c(0x4A2C1E);
pub const PLANK_SEAM: Rgba = c(0x8E5A3A);
pub const PLANK_NAIL: Rgba = c(0xC98A4B);
pub const TERMINAL_EAR: Rgba = c(0xF2A8B8);
pub const TERMINAL_BACK: Rgba = c(0x4A4650);
pub const IRON_METAL: Rgba = Rgba::rgb(0.80, 0.84, 0.89);
/// Цвета луча по маске: красный — 1, зелёный — 2, синий — 4 (`Beams.COLOR`).
pub const BEAM: [Rgba; 8] = [
    Rgba::hex(0),
    c(0xFF5A52),
    c(0x5BE07A),
    c(0xFFE14D),
    c(0x4D9BFF),
    c(0xF06BE8),
    c(0x5CF2F2),
    Rgba::WHITE,
];
// Двор у Большого дерева. В тройках основа, тень и блик.
pub const YARD_BARK: [Rgba; 3] = [c(0x7A4E36), c(0x553422), c(0x9C6A48)];
pub const YARD_LEAF: [Rgba; 3] = [c(0x4FB89A), c(0x2F7F72), c(0x8FE0C0)];
pub const YARD_BLOSSOM: Rgba = c(0xFFD1E8);
pub const YARD_PLANK: [Rgba; 3] = [c(0xE0B07A), c(0xA8743E), c(0xF6D9A8)];
pub const YARD_WALL: [Rgba; 3] = [c(0xF3DDB5), c(0xCDAE80), c(0xFFF1D6)];
pub const YARD_ROOF: [Rgba; 3] = [c(0xE0605A), c(0x9E2E2B), c(0xF59A8C)];
pub const YARD_GLOW: [Rgba; 3] = [c(0xFFC857), c(0xB86A1E), c(0xFFF3C4)];
pub const YARD_WIRE: Rgba = c(0x6B4A3A);
pub const YARD_TASSEL: Rgba = c(0xE0605A);
pub const GEL: [Rgba; 4] = [c(0x8FE3CF), c(0x4E9E95), c(0xE6FFF7), c(0x5E5470)];

/// Номера клеток с картинкой. Образцы в `match` сравнивают с `u8`, поэтому без обёртки `Tile`.
pub mod id {
    use crate::catalog::Tile;

    macro_rules! numbers {
        ($($name:ident)*) => { $(pub const $name: u8 = Tile::$name.0;)* };
    }
    numbers! {
        STONE DIRT GRASS SAND SANDSTONE LOG LEAVES COPPER_ORE IRON_ORE CRYSTAL_ORE COAL_ORE
        SCRAP_ORE WATER LAVA BEDROCK STEEL PANEL TERMINAL GLASS COPPER_BLOCK IRON_BLOCK
        CRYSTAL_BLOCK LIGHT_CRYSTAL MOSS RELAY_CORE TREE STEEL_WALL AIRLOCK AIRLOCK_OPEN
        VENT_GRATE ROOM_PANEL DOOR DOOR_OPEN ICE MUSH_CAP CUSTOM_0 CUSTOM_7 LIGHT_DOOR
        LIGHT_DOOR_OPEN SNOW SNOW_RAMP_R SNOW_RAMP_L SNOW_HALF RUBBER SULFUR_ORE BARK FOLIAGE
        PLANKS ROOF GARLAND GEL FOSSIL OBSIDIAN ATOM_GLASS
    }
}
