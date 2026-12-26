//! Лазанье глазами игрока: лианы, карнизы и крыши настоящих миров.
//! Покадрово героя сверяет с Godot examples/verify_climb.rs.
use mur_glitch_core::{
    hero::{Hero, Keys, SIZE},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player},
    worldgen::Liana,
};

const NOTHING: Keys = Keys {
    left: false,
    right: false,
    up: false,
    down: false,
    jump: false,
    sprint: false,
};
const UP: Keys = Keys {
    up: true,
    ..NOTHING
};
const DOWN: Keys = Keys {
    down: true,
    ..NOTHING
};
const SPACE: Keys = Keys {
    jump: true,
    ..NOTHING
};
const RIGHT: Keys = Keys {
    right: true,
    ..NOTHING
};

fn meadow(auto_step: bool) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step,
    };
    GameWorld::new(31337, Biome::Meadow, player)
}

/// Ставит котика ступнями на эту высоту и ждёт, пока он сядет.
fn put(world: &mut GameWorld, x: f64, feet: f64) {
    world.hero = Hero::new(Vec2::new(x, feet - SIZE.y() * 0.5 - 0.1));
    play(world, NOTHING, 2);
}

fn play(world: &mut GameWorld, keys: Keys, steps: usize) {
    for _ in 0..steps {
        world.play(Input {
            keys,
            ..Input::default()
        });
    }
}

fn feet(world: &GameWorld) -> f64 {
    world.hero.position.y() + SIZE.y() * 0.5
}

/// Лиана двора — последняя в списке. До настила она не достаёт двух клеток.
fn under_yard_liana(world: &mut GameWorld) -> Liana {
    let liana = *world.land.lianas.last().unwrap();
    let ground = f64::from((world.land.camp.y + 1) * 16);
    put(world, f64::from(liana.top.x * 16 + 8), ground);
    assert!(world.hero.on_ground);
    liana
}

#[test]
fn liana_leads_up_the_big_tree() {
    let mut world = meadow(false);
    let liana = under_yard_liana(&mut world);
    assert!(world.hero.is_under_liana(&world));
    play(&mut world, UP, 300);
    assert!(world.hero.on_liana && world.hero.climbing);
    let row = (world.hero.position.y() / 16.) as i32;
    assert!((liana.top.y..=liana.top.y + 1).contains(&row), "ряд {row}");
    // Отпустил клавиши — висит на месте.
    let before = world.hero.position;
    play(&mut world, NOTHING, 60);
    assert_eq!(world.hero.position, before);
    play(&mut world, DOWN, 60);
    assert!(world.hero.position.y > before.y + 60.);
}

#[test]
fn space_leaps_off_the_liana() {
    let mut world = meadow(false);
    under_yard_liana(&mut world);
    play(&mut world, UP, 90);
    assert!(world.hero.on_liana);
    for _ in 0..2 {
        play(&mut world, SPACE, 1);
        assert!(!world.hero.on_liana && world.hero.velocity.y < 0.);
        play(&mut world, UP, 20);
        assert!(world.hero.on_liana);
    }
}

#[test]
fn running_past_the_liana_is_a_jump() {
    let mut world = meadow(false);
    under_yard_liana(&mut world);
    let start = world.hero.position.offset(-24., 0.);
    world.hero = Hero::new(start);
    play(&mut world, RIGHT, 6);
    let run = Keys { up: true, ..RIGHT };
    for _ in 0..40 {
        play(&mut world, run, 1);
        assert!(!world.hero.on_liana);
    }
}

#[test]
fn liana_falls_with_its_tree_and_stops_at_a_block() {
    let mut world = meadow(false);
    let star = world.land.lianas.iter().position(|l| l.anchor.is_some());
    let number = star.unwrap();
    let Liana { top, len, anchor } = world.land.lianas[number];
    let hang = |world: &mut GameWorld, row: i32| {
        world.hero = Hero::new(Vec2::new(
            f64::from(top.x * 16 + 8),
            f64::from((top.y + row) * 16 + 8),
        ));
        play(world, UP, 2);
        world.hero.on_liana
    };
    assert!(hang(&mut world, len / 2));
    // Над обрывом шаг вбок котика не роняет.
    let before = world.hero.position;
    play(&mut world, RIGHT, 30);
    assert_eq!(world.hero.position.x, before.x);
    world.set_tile(top.x, top.y + len / 2, 2);
    assert_eq!(world.liana_runs(number).len(), 2);
    world.plants[anchor.unwrap()].alive = false;
    assert!(!hang(&mut world, len / 2 - 3));
}

/// Окно первого этажа с подоконником: его середина и ряд земли под домом.
fn sill(world: &GameWorld) -> (f64, f64) {
    let lot = &world.land.houses[0];
    let window = &lot.house.windows[0];
    let left = f64::from(lot.cell.x * 16) + f64::from(window.x);
    let middle = left + window.size * 0.5;
    (middle, f64::from(lot.cell.y * 16))
}

#[test]
fn hops_with_up_reach_the_roof() {
    let mut world = meadow(false);
    let (x, ground) = sill(&world);
    put(&mut world, x, ground);
    let mut heights = vec![feet(&world)];
    for _ in 0..8 {
        play(&mut world, UP, 34);
        play(&mut world, NOTHING, 8);
        if world.hero.on_ground && feet(&world) < heights[heights.len() - 1] - 8. {
            assert!(world.hero.ledge.is_some());
            heights.push(feet(&world));
        }
    }
    assert!(heights.len() > 3, "{heights:?}");
    assert!(heights[heights.len() - 1] < ground - 100., "{heights:?}");
    // Ушибов нет: на каждый уступ он встал сам.
    assert_eq!(world.hero.hp, world.traits.max_hp);
    // «Вниз» — на уступ ниже, а потом и на землю.
    while world.hero.ledge.is_some() {
        let before = feet(&world);
        play(&mut world, DOWN, 1);
        assert!(world.hero.has_dropped());
        play(&mut world, NOTHING, 60);
        assert!(world.hero.on_ground && feet(&world) > before + 8.);
    }
    assert!(feet(&world) >= ground - 1.);
}

#[test]
fn jump_without_up_passes_the_sill() {
    let mut world = meadow(false);
    let (x, ground) = sill(&world);
    put(&mut world, x, ground);
    assert!(world
        .hero
        .is_under_ledge(&mur_glitch_core::houses::Ledges::of(&world.land)));
    let mut top = feet(&world);
    for step in 0..60 {
        play(&mut world, if step < 20 { SPACE } else { NOTHING }, 1);
        top = top.min(feet(&world));
        assert!(world.hero.ledge.is_none());
    }
    assert!(top < ground - 40. && world.hero.on_ground);
}

#[test]
fn digging_cat_does_not_hop_on_steps() {
    for digs in [false, true] {
        let mut world = meadow(true);
        let camp = world.land.camp;
        let (x, ground) = (f64::from(camp.x * 16 + 24), f64::from((camp.y + 1) * 16));
        world.set_tile(camp.x + 4, camp.y, 2);
        put(&mut world, x, ground);
        let hands = Hands {
            at: Vec2::new(x, 0.),
            dig: digs,
            place: false,
        };
        let mut rose = false;
        for _ in 0..40 {
            world.play(Input {
                keys: RIGHT,
                hands,
                ..Input::default()
            });
            rose |= feet(&world) < ground - 8.;
        }
        assert_eq!(rose, !digs);
    }
}
