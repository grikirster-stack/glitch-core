//! «Плюх» птички глазами игрока. Покадрово его сверяет examples/verify_splash.rs, а рисунок —
//! examples/verify_nap.rs.
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    splash::Blot,
    terrain::Biome,
    world::{save, Denial, GameWorld, Input, Player, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол под пустым небом.
const LEFT: i32 = 100;
const FLOOR: i32 = 40;
const LAMP: Cell = Cell {
    x: LEFT + 40,
    y: FLOOR - 1,
};

/// День на открытой площадке: справа от котика горит цветная лампа.
fn field() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    for x in LEFT..LEFT + 80 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
        world.land.surface[x as usize] = FLOOR as u8;
    }
    let ember = Cell {
        x: LAMP.x - 2,
        ..LAMP
    };
    // Днём под открытым небом огонёк горит от солнца.
    world.build(Machine::Ember, ember).unwrap();
    world.build(Machine::SignalLamp, LAMP).unwrap();
    world.bag.slots[0] = Stack::new(Item::FEATHER, 5);
    world.bag.slots[1] = Stack::new(Item::BUCKET_WATER, 1);
    world.hero.teleport(over(LAMP, 24.));
    live(&mut world, Input::default(), 1.);
    world
}

/// Столько точек над серединой клетки.
fn over(cell: Cell, up: f64) -> Vec2 {
    Vec2::new(f64::from(cell.x * 16 + 8), f64::from(cell.y * 16 + 8) - up)
}

fn live(world: &mut GameWorld, input: Input, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as i32 {
        world.play(input);
    }
}

fn hands(at: Vec2, place: bool) -> Input {
    Input {
        hands: Hands {
            at,
            dig: false,
            place,
        },
        ..Input::default()
    }
}

const SPLASH: Input = Input {
    pulse: true,
    ..REST
};
const REST: Input = Input {
    keys: mur_glitch_core::hero::Keys {
        left: false,
        right: false,
        up: false,
        down: false,
        jump: false,
        sprint: false,
    },
    hands: Hands {
        at: Vec2 { x: 0., y: 0. },
        dig: false,
        place: false,
    },
    take: false,
    touch: false,
    points: false,
    pulse: false,
    rocket: false,
    busy: false,
};

/// Котик взмахнул пером и висит здесь.
fn fly_to(world: &mut GameWorld, at: Vec2) {
    if !world.hero.is_bird() {
        world.bag.selected = 0;
        let up = world.hero.position.offset(200., -200.);
        world.play(hands(up, true));
        world.play(Input::default());
        assert!(world.hero.is_bird());
    }
    world.hero.teleport(at);
    world.play(Input::default());
}

/// Уронить каплю и подождать, пока она упадёт.
fn splash(world: &mut GameWorld) {
    world.play(SPLASH);
    assert_eq!(world.blobs().count(), 1);
    for _ in 0..120 {
        world.play(Input::default());
        if world.blobs().count() == 0 {
            return;
        }
    }
    panic!("капля висит");
}

fn blots(world: &GameWorld) -> Vec<Blot> {
    world.blots().collect()
}

fn lamp(world: &GameWorld) -> u8 {
    let i = world.building_at(LAMP).unwrap();
    match world.buildings[i].work {
        Work::Lamp(color, ..) => color,
        ref work => panic!("тут не лампа, а {work:?}"),
    }
}

#[test]
fn one_press_is_one_blob_and_the_blot_dries_in_a_minute() {
    let mut world = field();
    let beside = Cell {
        x: LAMP.x + 8,
        ..LAMP
    };
    fly_to(&mut world, over(beside, 60.));
    assert_eq!(world.charge(), 1.);
    world.play(SPLASH);
    assert!(world.charge() < 0.01);
    // Q держат дольше перезарядки, а капля всё одна.
    live(&mut world, SPLASH, 1.5);
    let blot = blots(&world)[0];
    assert_eq!((blots(&world).len(), world.blobs().count()), (1, 0));
    assert!(blot.on_ground && blot.angle == 0.);
    assert!((blot.at.y() - f64::from(FLOOR * 16)).abs() < 0.2);
    assert_eq!(world.charge(), 1.);
    live(&mut world, Input::default(), 57.);
    assert_eq!(blots(&world).len(), 1);
    live(&mut world, Input::default(), 3.);
    assert_eq!(blots(&world), []);
}

#[test]
fn a_soiled_lamp_is_dark_until_a_bucket_washes_it() {
    let mut world = field();
    let color = lamp(&world);
    assert_ne!(color, 0);
    fly_to(&mut world, over(LAMP, 50.));
    splash(&mut world);
    assert_eq!((lamp(&world), world.is_lamp_soiled(LAMP)), (0, true));
    // Перо погасло: котик стоит рядом и лампу забрать не может.
    world.hero.bird = STEP / 2.;
    live(&mut world, Input::default(), 1.);
    let at = over(LAMP, 0.);
    let take = Input {
        take: true,
        ..hands(at, false)
    };
    world.play(take);
    assert_eq!(world.denied, Some(Denial::Soiled));
    world.bag.selected = 1;
    world.play(hands(at, true));
    assert_eq!(world.bag.count_of(Item::BUCKET), 1);
    assert_eq!((lamp(&world), world.is_lamp_soiled(LAMP)), (color, false));
    assert_eq!(blots(&world), []);
    world.play(Input::default());
    world.play(take);
    assert_eq!(world.building_at(LAMP), None);
}

#[test]
fn a_blot_turns_with_the_villager() {
    let mut world = field();
    let at = world.villagers[0].body.at;
    fly_to(&mut world, at.offset(2., -40.));
    splash(&mut world);
    let shift = |world: &GameWorld| {
        let (blot, body) = (blots(world)[0], &world.villagers[0].body);
        assert!(!blot.on_ground);
        (blot.at.x() - body.at.x()) * f64::from(body.facing)
    };
    let before = shift(&world);
    // Житель смотрит на птичку, с какой бы стороны она ни висела.
    for side in [1, -1, 1] {
        let at = world.villagers[0].body.at;
        world.hero.teleport(at.offset(f64::from(side) * 40., -40.));
        live(&mut world, Input::default(), 0.5);
        assert_eq!(world.villagers[0].body.facing, side);
        assert!((shift(&world) - before).abs() < 0.01);
    }
}

#[test]
fn a_thief_drops_the_fish_under_a_blot() {
    let mut world = field();
    let pail = Cell {
        x: LAMP.x + 10,
        ..LAMP
    };
    world.build(Machine::Pail, pail).unwrap();
    let i = world.building_at(pail).unwrap();
    let Work::Pail(saved) = &mut world.buildings[i].work else {
        panic!("тут не копилка");
    };
    saved.fish = 9;
    world.clock.time = 0.7;
    fly_to(&mut world, over(pail, 300.));
    let side = Cell {
        x: pail.x + 2,
        ..pail
    };
    world.beckon(side, Shadow::Shade);
    let mut told = false;
    let mut caught = false;
    for _ in 0..60 * 30 {
        (world.hero.bird, world.hero.hp) = (10., 100.);
        world.birds.clear();
        world.ninjas.clear();
        let thief = world.phantoms.iter().find(|shade| shade.stolen() > 0);
        if let Some(at) = thief.map(|shade| shade.position) {
            caught = true;
            world.hero.teleport(at.offset(0., -28.));
        } else if caught {
            break;
        }
        // Q жмут, как только капля готова.
        let pulse = caught && world.hero.reload == 0.;
        world.play(Input {
            pulse,
            ..Input::default()
        });
        told |= world
            .said
            .iter()
            .any(|words| words.contains("Плюхни на неё"));
    }
    let i = world.building_at(pail).unwrap();
    let Work::Pail(pail) = &world.buildings[i].work else {
        panic!("копилка пропала");
    };
    assert!(told && caught);
    assert_eq!(pail.fish, 9);
}

#[test]
fn blots_on_a_lamp_and_a_thing_survive_the_file() {
    let mut world = field();
    let beside = over(LAMP, 0.).offset(200., 0.);
    world.drops.toss(Stack::new(Item::STONE, 3), beside);
    live(&mut world, Input::default(), 1.);
    let thing = world.drops.list.last().unwrap().position;
    fly_to(&mut world, over(LAMP, 50.));
    splash(&mut world);
    live(&mut world, Input::default(), 1.);
    fly_to(&mut world, thing.offset(5., -50.));
    splash(&mut world);
    let before: Vec<Vec2> = blots(&world).iter().map(|blot| blot.at).collect();
    assert_eq!(before.len(), 2);
    let file = save::encode(&world.save());
    let world = GameWorld::open(save::read(&file).unwrap(), PLAYER).unwrap();
    let after = blots(&world);
    assert!(world.is_lamp_soiled(LAMP) && lamp(&world) == 0);
    assert_eq!(after.len(), 2);
    for (blot, at) in after.iter().zip(before) {
        // Вещь на земле покачивается, а в файле лежит ровно.
        assert!(blot.at.distance_to(at) < 3., "{:?} и {at:?}", blot.at);
    }
}
