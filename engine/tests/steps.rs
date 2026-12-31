//! Первые шаги новой игры: котик идёт, пока держат стрелку, и через вещи лагеря перешагивает сам.
use mur_glitch_core::{
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player, STEP},
};

/// На сколько клеток котик ушёл от места, где стоял, за шесть секунд. `way` — влево или вправо.
fn stride(world: &mut GameWorld, way: i32, runs: bool) -> f64 {
    let start = world.hero.position;
    for _ in 0..(6. / STEP) as usize {
        let mut input = Input::default();
        (input.keys.left, input.keys.right) = (way < 0, way > 0);
        input.keys.sprint = runs;
        world.play(input);
    }
    (world.hero.position.x() - start.x()) * f64::from(way) / 16.
}

/// То же от места, где начинают игру.
fn walk(world: &mut GameWorld, way: i32) -> f64 {
    stride(world, way, false)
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

/// Из воды котик тоже выходит сам. Дна под лапами там нет: в луже он висит на плаву, стоит с разбега в неё влететь или постоять, —
/// и раньше, сколько ни держи стрелку, оставался в ней. В озере так же стоит доплыть до берега.
#[test]
fn a_cat_leaves_the_water_without_a_jump() {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: true,
    };
    for (seed, way) in (0..6).flat_map(|seed| [(seed, -1), (seed, 1)]) {
        let mut world = GameWorld::new(seed, Biome::Meadow, player);
        let away = stride(&mut world, way, true);
        assert!(away > 12., "бегом, {seed}, {way}: {away}");

        let mut lakes = world.land.lakes.clone().into_iter().rev();
        let pool = lakes.next().expect("лужа двора");
        for (lake, reach) in [(pool, 6.)].into_iter().chain(lakes.map(|lake| (lake, 2.))) {
            let middle = f64::from(2 * lake.x + lake.w) * 8.;
            let top = f64::from(lake.y) * 16.;
            world.hero.teleport(Vec2::new(middle, top + 1.));
            world.hero.hp = world.traits.max_hp;
            for _ in 0..(1. / STEP) as usize {
                world.play(Input::default());
            }
            let shore = f64::from(lake.w) / 2.;
            let away = stride(&mut world, way, false);
            assert!(away > shore + reach, "{lake:?}, {seed}, {way}: {away}");
        }
    }
}
