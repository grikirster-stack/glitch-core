//! Номера IDs.T из scripts/core/ids.gd, которые ставит генератор.
pub const AIR: u8 = 0;
pub const STONE: u8 = 1;
pub const DIRT: u8 = 2;
pub const GRASS: u8 = 3;
pub const SAND: u8 = 4;
pub const SANDSTONE: u8 = 5;
pub const LEAVES: u8 = 7;
pub const COPPER_ORE: u8 = 8;
pub const IRON_ORE: u8 = 9;
pub const CRYSTAL_ORE: u8 = 10;
pub const COAL_ORE: u8 = 11;
pub const SCRAP_ORE: u8 = 12;
pub const WATER: u8 = 13;
pub const LAVA: u8 = 14;
pub const BEDROCK: u8 = 15;
pub const STEEL: u8 = 16;
pub const PANEL: u8 = 17;
pub const TERMINAL: u8 = 18;
pub const GLASS: u8 = 19;
pub const LIGHT_CRYSTAL: u8 = 23;
pub const MOSS: u8 = 24;
pub const TREE: u8 = 26;
pub const ICE: u8 = 34;
pub const SNOW: u8 = 46;
/// Горки ◢ и ◣.
pub const SNOW_RAMP_R: u8 = 47;
pub const SNOW_RAMP_L: u8 = 48;
pub const RUBBER: u8 = 50;
pub const SULFUR_ORE: u8 = 51;
pub const BARK: u8 = 52;
pub const FOLIAGE: u8 = 53;
pub const PLANKS: u8 = 54;
pub const ROOF: u8 = 55;
pub const GARLAND: u8 = 56;
pub const FOSSIL: u8 = 58;
pub const OBSIDIAN: u8 = 59;

/// DB.tile_solid для клеток, которые встречаются при генерации.
pub fn solid(id: u8) -> bool {
    !matches!(id, AIR | WATER | LAVA | TREE | LEAVES | FOLIAGE | GARLAND)
}
