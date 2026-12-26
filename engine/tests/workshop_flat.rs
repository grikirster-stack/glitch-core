//! Ровная площадка из Creative.canvas_text — от породы до лагеря.
use mur_glitch_core::{
    terrain::{tile::*, Biome, Terrain, HEIGHT, WIDTH},
    worldgen::{Place, PlantKind, World},
};

#[test]
fn flat_ground_has_no_hollows_or_veins_but_keeps_the_bottom_layer() {
    for biome in Biome::ALL {
        let map = Terrain::flat(4242, biome);
        let top = if biome == Biome::Bones { 45 } else { 44 };
        assert_eq!(map.surface, [top; WIDTH]);
        assert!(map.tree_spots.is_empty());
        let under = &map.tiles[usize::from(top) * WIDTH..];
        assert!(
            under.iter().all(|&tile| !matches!(
                tile,
                AIR | WATER | LAVA | COPPER_ORE | IRON_ORE | SULFUR_ORE | COAL_ORE | CRYSTAL_ORE
            )),
            "{biome:?}"
        );
        assert!(map.tiles[(HEIGHT - 4) * WIDTH..(HEIGHT - 3) * WIDTH]
            .iter()
            .all(|&tile| tile == SCRAP_ORE));
        assert!(map.tiles[(HEIGHT - 3) * WIDTH..]
            .iter()
            .all(|&tile| tile == BEDROCK));
    }
}

#[test]
fn a_flat_workshop_keeps_the_camp_and_village_on_the_surface() {
    for biome in Biome::ALL {
        let world = World::flat(31337, biome);
        assert_eq!(world.village.as_ref().unwrap().place, Place::Surface);
        assert_eq!(world.tile(world.camp.x, world.camp.y + 1), STEEL);
        assert!(world.lakes.is_empty() && !world.has_yard);
        assert!(world.resort.is_none() && world.murosaur.is_none());
        assert!(world.volcano.is_none() && world.peaks.is_empty());
        assert!(world.added_sand.is_empty());
        // На каменной поверхности Гор нет травы для низких растений.
        // В поселении по-прежнему стоят три ели и пять кустов.
        let count = |kind| {
            world
                .plants
                .iter()
                .filter(|plant| plant.kind == kind)
                .count()
        };
        let small = [
            count(PlantKind::Wheat),
            count(PlantKind::Nest),
            count(PlantKind::Cow),
        ];
        if biome == Biome::Mountains {
            assert_eq!(small, [0; 3]);
            assert_eq!([count(PlantKind::Spruce), count(PlantKind::Bush)], [3, 5]);
        } else {
            assert_eq!(small, [8, 5, 3], "{biome:?}");
        }
    }
    let meadow = World::flat(31337, Biome::Meadow);
    assert!(meadow
        .plants
        .iter()
        .any(|plant| plant.kind == PlantKind::Rubber));
    let game = World::generate(31337, Biome::Meadow);
    assert!(game.has_yard);
    assert_ne!(game.surface, meadow.surface);
}
