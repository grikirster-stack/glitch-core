//! Временная проба: куда ведёт стрелка из-под пещеры Мурграда.
use mur_glitch_core::{
    body::{cell_of, center}, catalog::Item, inventory::Stack, skills::Skills, terrain::Biome,
    world::{GameWorld, Player}, worldgen::{Cell, Place},
};
const PLAYER: Player = Player { hotbar: 10, skills: Skills(0), auto_step: false };

#[test]
fn probe() {
    for biome in [Biome::Bones, Biome::Meadow] {
        let mut worlds = (1..60).map(|seed| GameWorld::new(seed, biome, PLAYER));
        let is_deep = |world: &GameWorld| {
            let village = world.land.village.as_ref();
            village.is_some_and(|village| village.place == Place::Deep)
        };
        let mut world = worlds.find(is_deep).unwrap();
        let left = world.bag.add(&world.catalog, Stack::new(Item::STORAGE, 1));
        assert!(left.is_empty());
        let Cell { x: middle, y: street } = world.land.village.as_ref().unwrap().cell;
        println!("{biome:?} середина {middle}, улица {street}, колодец {:?}, лагерь {:?}", world.land.way.well, world.land.camp);
        println!("{:?}", world.land.protected);
        for down in [2, 5, 8] {
            for x in (middle - 56..=middle + 56).step_by(4).chain([middle - 51, middle - 52, middle + 43, middle + 51]) {
                world.hero.position = center((x, street + down));
                world.bell_only = false;
                let own = world.now(false).unwrap();
                world.bell_only = true;
                let old = world.now(false).unwrap();
                world.bell_only = false;
                println!("{down} {}: {} → {:?}, Godot {:?}, трава {}", x - middle, own.text, own.at.map(cell_of), old.at.map(cell_of), world.land.surface[x as usize]);
            }
        }
    }
}
