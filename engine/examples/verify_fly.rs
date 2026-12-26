//! Кнопка и двойной прыжок в мастерской. По кадрам из tools/fly_reference.gd.
use mur_glitch_core::{
    cells::Cells,
    godot::Variant,
    hero::{Hero, Keys, Traits},
    math::Vec2,
    terrain::Biome,
    world::{GameWorld, Pace, Player, STEP},
};

fn vector(data: &Variant, key: &str) -> Vec2 {
    let Some(&Variant::Vector2([x, y])) = data.get(key) else {
        panic!("Нет вектора {key}")
    };
    Vec2 { x, y }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл fly.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let player = Player {
        hotbar: 10,
        skills: Default::default(),
        auto_step: false,
    };
    let (mut steps, mut flying, mut ceilings, mut landings) = (0, 0, 0, 0);
    for case in data.as_array().unwrap() {
        let seed = case.int("seed", 0);
        let mut world = GameWorld::new(seed, Biome::Meadow, player);
        let tiles = case.get("tiles").and_then(Variant::as_bytes).unwrap();
        world.cells = Cells::new(&world.catalog, tiles.into());
        for run in case.list("runs") {
            let creative = run.flag("creative", false);
            world.clock.pace = Pace::from_file(creative, 0);
            world.hero = Hero::new(vector(case, "start"));
            for (i, frame) in run.list("frames").iter().enumerate() {
                let bits = frame.int("keys", 0);
                let keys = Keys {
                    left: bits & 1 != 0,
                    right: bits & 2 != 0,
                    up: bits & 4 != 0,
                    down: bits & 8 != 0,
                    jump: bits & 16 != 0,
                    sprint: bits & 32 != 0,
                };
                let button = frame.int("button", 0);
                let changed = button != 0 && world.set_flying(button > 0);
                let mut hero = world.hero;
                let airborne = hero.flying;
                hero.step(&world.space(), &world, &Traits::default(), keys, STEP);
                world.hero = hero;
                let actual = (
                    changed,
                    hero.position,
                    hero.velocity,
                    i64::from(hero.facing),
                    hero.on_ground,
                    hero.climbing,
                    hero.flying,
                );
                let expected = (
                    frame.flag("changed", false),
                    vector(frame, "pos"),
                    vector(frame, "vel"),
                    frame.int("facing", 0),
                    frame.flag("ground", false),
                    frame.flag("climbing", false),
                    frame.flag("flying", false),
                );
                assert_eq!(
                    actual, expected,
                    "Сид {seed}, мастерская {creative}, кадр {i}, {keys:?}, кнопка {button}"
                );
                steps += 1;
                flying += i32::from(hero.flying);
                ceilings += i32::from(hero.flying && hero.position.y() == run.float("ceiling", 0.));
                landings += i32::from(airborne && !hero.flying && hero.on_ground && keys.down);
            }
        }
    }
    assert!(
        ceilings > 0 && landings > 0,
        "Не проверены потолок и посадка"
    );
    println!(
        "Кадров {steps}, в полёте {flying}, у потолка {ceilings}, посадок на землю {landings}"
    );
}
