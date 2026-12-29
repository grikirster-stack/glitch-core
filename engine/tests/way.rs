//! Дорога к котикам: куда идти и «горячо-холодно», пока Мурград не найден. Говорит это экран, когда пора.
use mur_glitch_core::{
    body::center,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{GameWorld, Player, Warmth},
    worldgen::Place,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Новый мир, где Мурград стоит вот так.
fn world(biome: Biome, place: Place) -> GameWorld {
    let mut worlds = (1..60).map(|seed| GameWorld::new(seed, biome, PLAYER));
    let stands = |world: &GameWorld| world.land.village.as_ref().map(|village| village.place);
    let found = worlds.find(|world| stands(world) == Some(place));
    found.unwrap_or_else(|| panic!("нет мира: {biome:?}, {place:?}"))
}

/// Котик в стольких клетках правее и ниже середины деревни.
fn stand(world: &mut GameWorld, right: i32, down: i32) {
    let cell = world.land.village.as_ref().unwrap().cell;
    let at = center((cell.x + right, cell.y + down));
    world.hero.teleport(at);
}

/// Туман над деревней снят.
fn find(world: &mut GameWorld) {
    let cell = world.land.village.as_ref().unwrap().cell;
    world.explored[(cell.y - 2) as usize * WIDTH + cell.x as usize] = 1;
}

#[test]
fn the_way_leads_to_the_side_where_the_village_is() {
    let mut world = world(Biome::Meadow, Place::Surface);
    for (right, words) in [
        (-90, "Котики Мурграда ждут тебя: иди направо → по табличкам"),
        (90, "Котики Мурграда ждут тебя: иди ← налево по табличкам"),
    ] {
        stand(&mut world, right, 0);
        assert_eq!(world.village_way().as_deref(), Some(words));
    }
    stand(&mut world, 20, 0);
    assert_eq!(world.village_way(), None, "домики и так видно");
    stand(&mut world, -90, 0);
    find(&mut world);
    assert_eq!(world.village_way(), None, "Мурград уже нашли");
}

/// Деревня на острове или в пещере: по табличкам до лианы, а там — вверх или вниз.
#[test]
fn a_hidden_village_is_up_or_down() {
    for (biome, place, home, arrow) in [
        (Biome::Forest, Place::Sky, "на острове в небе", '↑'),
        (Biome::Bones, Place::Deep, "глубоко под землёй", '↓'),
    ] {
        let mut world = world(biome, place);
        for right in [-90, 0] {
            stand(
                &mut world,
                right,
                if place == Place::Sky { 40 } else { -40 },
            );
            let words = world.village_way().expect("даже прямо под ней");
            assert!(words.contains(home) && words.ends_with(arrow), "{words}");
        }
    }
}

/// В первом чужом краю игрок спросит, откуда тут снова Мурград: котики прилетели следом. Дальше уже не спросит.
#[test]
fn in_the_first_far_land_the_village_has_followed_the_cat() {
    let mut world = world(Biome::Snow, Place::Surface);
    stand(&mut world, -90, 0);
    let plain = world.village_way().unwrap();
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    assert_eq!(
        world.village_way(),
        Some(format!("Мурград прилетел следом! {plain}"))
    );
    stand(&mut world, 20, 0);
    assert_eq!(
        world.village_way().as_deref(),
        Some("Мурград прилетел следом — вон его домики!")
    );
    world.voyage.visited.push(Biome::Forest);
    assert_eq!(world.village_way(), None);
}

#[test]
fn it_gets_warmer_and_shows_the_side() {
    let mut world = world(Biome::Meadow, Place::Surface);
    for (right, down, warmth, side) in [
        (-50, 0, Warmth::Warm, "справа →"),
        (50, 3, Warmth::Warm, "← слева"),
        (-20, 0, Warmth::Hot, "справа →"),
        (20, 0, Warmth::Hot, "← слева"),
        (5, 20, Warmth::Hot, "наверху ↑"),
        (-5, -20, Warmth::Hot, "внизу ↓"),
    ] {
        stand(&mut world, right, down);
        let (felt, words) = world.village_warmth().unwrap();
        assert_eq!(felt, warmth, "{right} {down}");
        assert!(words.ends_with(side), "{words}");
    }
    for (right, down) in [(-70, 0), (0, 5)] {
        stand(&mut world, right, down);
        assert_eq!(world.village_warmth(), None, "далеко или уже на улице");
    }
    stand(&mut world, -20, 0);
    find(&mut world);
    assert_eq!(world.village_warmth(), None);
}
