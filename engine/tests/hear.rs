//! Что слышно ночью и в сумерках. Полная сверка с Godot — examples/verify_phantom.rs: в ней сошлись
//! и звуки, и гул каждого кадра.
use mur_glitch_core::{
    body::center,
    catalog::{
        balance::{DUSK_START, NIGHT_START},
        Tile,
    },
    night::Shadow,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{GameWorld, Input, Pace, Player, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const HOME: i32 = 100;
const FLOOR: i32 = 14;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Площадка в небе и вентиляции в ряд, столько клеток вправо от котика.
fn terrace(vents: &[i32]) -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 80..=HOME + 80 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.land.vents = vents.iter().map(|&right| at(right)).collect();
    world.hero.position = center((HOME, FLOOR - 1)).offset(0.0, 5.0);
    world
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
    }
}

/// Откуда гудит, в клетках вправо от котика, и насколько громко.
fn hums(world: &GameWorld) -> Vec<(i32, f32)> {
    let hums = world.ear.hums().into_iter();
    hums.map(|hum| (hum.at.x as i32 / 16 - HOME, hum.volume))
        .collect()
}

#[test]
fn three_vents_hum_at_dusk_and_the_night_silences_them() {
    // Одна вентиляция вплотную к котику, одна за полмира, у одной решётка.
    let mut world = terrace(&[5, 40, 15, -20, 70, 30, -25]);
    world.set_tile(at(-20).x, at(-20).y, Tile::VENT_GRATE.0);
    world.clock.time = DUSK_START - 1e-6;
    assert!(hums(&world).is_empty());
    live(&mut world, STEP);
    let dusk = [(15, -20.0), (-25, -20.0), (30, -20.0)];
    assert_eq!(hums(&world), dusk);
    // Котик отошёл, а гудят всё те же.
    world.hero.position = center((HOME + 45, FLOOR - 1)).offset(0.0, 5.0);
    live(&mut world, 1.0);
    assert_eq!(hums(&world), dusk);
    world.clock.time = NIGHT_START;
    live(&mut world, STEP);
    assert!(hums(&world).is_empty());

    // В мастерской теней нет, и пугать вентиляциям некем.
    world.clock = Default::default();
    world.clock.time = DUSK_START;
    world.clock.pace = Pace::Workshop;
    live(&mut world, STEP);
    assert!(hums(&world).is_empty());
}

#[test]
fn a_vent_hums_until_its_shade_comes_out() {
    let mut world = terrace(&[]);
    world.beckon(at(12), Shadow::Echo);
    live(&mut world, 0.5);
    world.beckon(at(-9), Shadow::Echo);
    live(&mut world, 1.0);
    assert_eq!(hums(&world), [(12, -14.0), (-9, -14.0)]);
    let [first, second] = world.ear.hums()[..] else {
        panic!("гудят двое");
    };
    assert_ne!(first.id, second.id, "тон у каждой свой");
    live(&mut world, 0.6);
    assert_eq!(hums(&world), [(-9, -14.0)]);
    live(&mut world, 0.5);
    assert_eq!((hums(&world).len(), world.phantoms.len()), (0, 2));
}

/// Днём тень выходит тихо, а ночью на всю стаю один сигнал.
#[test]
fn a_flock_is_announced_once_and_only_at_night() {
    let alarms = |time: f64| {
        let mut world = terrace(&[]);
        world.clock.time = time;
        world.beckon(at(12), Shadow::Swarm);
        let mut alarms = 0;
        while world.phantoms.is_empty() {
            world.play(Input::default());
            let cues = world.ear.cues.iter();
            alarms += cues.filter(|cue| cue.sound == Sound::Alarm).count();
        }
        assert!(world.phantoms.len() > 2);
        alarms
    };
    assert_eq!((alarms(0.3), alarms(0.8)), (0, 1));
}
