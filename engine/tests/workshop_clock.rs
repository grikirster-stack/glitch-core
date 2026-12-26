//! Кнопка времени в мастерской (ADR-011, Game.cycle_clock и Game.load_state).
use mur_glitch_core::{
    catalog::balance::DAY_LENGTH,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Pace, Player, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

#[test]
fn each_clock_position_survives_reopening_the_world() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.clock.pace = Pace::Workshop;
    for (mode, time) in [(1, 0.10), (2, 0.42), (3, 0.85), (0, 0.85)] {
        let before = world.clock;
        assert!(world.clock.cycle_clock());
        assert_eq!(world.clock.pace.clock_mode(), mode);
        assert_eq!(world.clock.time, time);
        assert_eq!(world.clock.day, before.day);
        assert_eq!(world.clock.seconds, before.seconds);

        let saved = world.clock;
        let file = encode(&world.save());
        world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
        assert!(world.is_workshop());
        assert_eq!(world.clock, saved);

        // На паузе только солнце. После ночи часы идут с той же отметки.
        world.step();
        let shift = if mode == 0 { STEP / DAY_LENGTH } else { 0.0 };
        assert_eq!(world.clock.time, time + shift);
        assert_eq!(world.clock.seconds, saved.seconds + STEP);
        assert_eq!(world.clock.day, saved.day);
    }
}

#[test]
fn loading_clamps_the_mode_but_only_a_click_sets_the_time() {
    let mut data = GameWorld::new(31337, Biome::Meadow, PLAYER).save();
    let game = data.get_mut("game").unwrap();
    game.set("creative", true);
    game.set("time_of_day", 0.317);
    for mode in -1_i64..=4 {
        let mut file = LegacySave { data: data.clone() };
        file.data.get_mut("game").unwrap().set("clock_mode", mode);
        let mut clock = GameWorld::open(file, PLAYER).unwrap().clock;
        let expected = mode.clamp(0, 3);
        assert_ne!(clock.pace, Pace::Game);
        assert_eq!(clock.pace.clock_mode(), expected);
        assert_eq!(clock.time, 0.317);
        clock.set_clock(mode);
        assert_eq!(clock.pace.clock_mode(), expected);
        assert_eq!(clock.time, [0.317, 0.10, 0.42, 0.85][expected as usize]);
    }
}

#[test]
fn ordinary_game_ignores_saved_and_requested_clock_modes() {
    let mut data = GameWorld::new(12345, Biome::Meadow, PLAYER).save();
    data.get_mut("game").unwrap().set("clock_mode", 3_i64);
    let mut clock = GameWorld::open(LegacySave { data }, PLAYER).unwrap().clock;
    let before = clock;
    assert_eq!(clock.pace, Pace::Game);
    for mode in -1..=4 {
        clock.set_clock(mode);
        assert!(!clock.cycle_clock());
        assert_eq!(clock, before);
    }
}
