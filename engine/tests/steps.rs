//! Первые шаги новой игры: котик идёт, пока держат стрелку, и через вещи лагеря перешагивает сам.
use mur_glitch_core::{
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player, STEP},
};

/// На сколько клеток котик ушёл от места, где начинают, за шесть секунд. `way` — влево или вправо.
fn walk(world: &mut GameWorld, way: i32) -> f64 {
    let start = world.spawn;
    for _ in 0..(6. / STEP) as usize {
        let mut input = Input::default();
        (input.keys.left, input.keys.right) = (way < 0, way > 0);
        world.play(input);
    }
    (world.hero.position.x() - start.x()) * f64::from(way) / 16.
}

/// Фонари, терминалы, сундук и лужа с рыбкой у лагеря никого не держат: в каком бы краю ни начали и куда бы ни пошли,
/// за шесть секунд котик уже за лагерем.
#[test]
fn a_new_game_starts_with_a_free_road() {
    let mut player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: true,
    };
    for land in Biome::ALL {
        for (seed, way) in (0..6).flat_map(|seed| [(seed, -1), (seed, 1)]) {
            let mut world = GameWorld::new(seed, land, player);
            let away = walk(&mut world, way);
            assert!(away > 12., "{land:?}, {seed}, {way}: {away}");
        }
    }
    // Лужа — корытце между терминалом и панелью. В Godot сам котик из неё не выходит.
    let mut godot = GameWorld::new(4, Biome::Meadow, player);
    godot.bell_only = true;
    assert!(walk(&mut godot, -1) < 6.);
    // А если ступеньки «кнопкой», он упирается в первый же фонарь.
    player.auto_step = false;
    let mut world = GameWorld::new(4, Biome::Meadow, player);
    assert!(walk(&mut world, 1) < 2.);
}
