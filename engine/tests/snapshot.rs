//! Снимок мира: кто вошёл посреди ночи, живёт с хозяином одной жизнью. А числа, по которым сверяют миры,
//! CI сравнивает ещё и между процессорами: `cargo test --test snapshot -- --nocapture`.
use mur_glitch_core::{
    hero::Keys,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Player},
};
use std::ops::Range;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Ночь пятого дня: тени, ниндзя, птицы и налёт. У котика набор новичка.
fn night(seed: i64, biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(seed, biome, PLAYER);
    world.give_kit();
    (world.clock.day, world.clock.time) = (5, 0.66);
    world
}

/// Котик бегает туда-сюда, прыгает и копает под собой.
fn live(world: &mut GameWorld, steps: Range<u32>) {
    for step in steps {
        world.hero.hp = world.traits.max_hp;
        let mut input = Input {
            keys: Keys {
                left: step / 90 % 2 == 0,
                right: step / 90 % 2 == 1,
                jump: step % 50 < 10,
                ..Keys::default()
            },
            ..Input::default()
        };
        input.hands.at = world.hero.position.offset(20., 12.);
        input.hands.dig = step / 200 % 2 == 1;
        world.play(input);
    }
}

#[test]
fn a_guest_joins_at_night_and_lives_the_same_life() {
    let worlds = [
        (31337, Biome::Meadow),
        (4242, Biome::City),
        (12345, Biome::Snow),
    ];
    for (seed, biome) in worlds {
        let mut world = night(seed, biome);
        for start in [0, 700, 1400, 2100] {
            live(&mut world, start..start + 400);
            let bytes = world.snapshot();
            let mut guest = GameWorld::from_snapshot(&bytes).unwrap();
            assert!(guest.snapshot() == bytes, "{biome:?}: снимок с себя");
            assert!(world.digest() == guest.digest());

            live(&mut world, start + 400..start + 700);
            live(&mut guest, start + 400..start + 700);
            assert!(guest.snapshot() == world.snapshot(), "{biome:?} с {start}");
            println!("мир {biome:?} {start} {:016x}", world.digest());
        }
        assert!(world.phantoms.len() + world.ninjas.len() > 0, "ночь пуста");
    }
}

#[test]
fn torn_bytes_do_not_open() {
    let mut world = night(4242, Biome::Meadow);
    let bytes = world.snapshot();
    for size in [0, 1, 1000, bytes.len() / 2, bytes.len() - 1] {
        assert!(GameWorld::from_snapshot(&bytes[..size]).is_none(), "{size}");
    }
    let longer = [&bytes[..], &[0]].concat();
    assert!(GameWorld::from_snapshot(&longer).is_none());

    // Мир, который уже идёт, рваный снимок не портит, а целый возвращает его назад.
    live(&mut world, 0..60);
    let later = world.digest();
    assert!(!world.renew(&bytes[..1000]) && world.digest() == later);
    assert!(world.renew(&bytes) && world.snapshot() == bytes);
}

#[test]
fn one_step_makes_another_world() {
    let mut world = night(4242, Biome::Meadow);
    let before = world.digest();
    assert_eq!(world.digest(), before);
    world.play(Input::default());
    assert_ne!(world.digest(), before);
}
