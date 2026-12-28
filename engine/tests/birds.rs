//! Ночные птицы и перо глазами игрока. Покадрово всё это сверяет examples/verify_birds.rs, а рисунок —
//! examples/verify_nap.rs.
use mur_glitch_core::{
    catalog::{
        balance::{ELYTRA_FEATHERS, FEATHER_FALL, FEATHER_SPEED, FEATHER_TIME, NET_REACH},
        Item, Tile,
    },
    hero::{Keys, Plume},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{save, Flight, GameWorld, Input, Omen, Player, STEP},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const TILE: f64 = 16.;
/// Каменный пол под пустым небом.
const LEFT: i32 = 100;
const FLOOR: i32 = 40;
const FEATHERS: (usize, Item, u32) = (0, Item::FEATHER, 3);

/// Ночь на открытой площадке, птиц вокруг нет.
fn field(biome: Biome, items: &[(usize, Item, u32)]) -> GameWorld {
    let mut world = GameWorld::new(31337, biome, PLAYER);
    for x in LEFT..LEFT + 160 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
        // Земли на площадке нет, и своя высота тут — её пол.
        world.land.surface[x as usize] = FLOOR as u8;
    }
    world.purse.fish = Some(0);
    for &(slot, item, count) in items {
        world.bag.slots[slot] = Stack::new(item, count);
    }
    let floor = f64::from(FLOOR) * TILE - 11.01;
    world
        .hero
        .teleport(Vec2::new(f64::from(LEFT + 80) * TILE, floor));
    (world.clock.day, world.clock.time) = (2, 0.7);
    live(&mut world, Input::default(), 0.2);
    world.birds.clear();
    world.ninjas.clear();
    world
}

fn live(world: &mut GameWorld, input: Input, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as i32 {
        world.play(input);
    }
}

fn hands(at: Vec2, dig: bool) -> Input {
    Input {
        hands: Hands {
            at,
            dig,
            place: !dig,
        },
        ..Input::default()
    }
}

fn hold(keys: Keys) -> Input {
    Input {
        keys,
        ..Input::default()
    }
}

/// Стая, и первая птица висит у головы котика.
fn hunt(biome: Biome, items: &[(usize, Item, u32)]) -> GameWorld {
    let mut world = field(biome, items);
    world.send_flock(5);
    let at = world.hero.position.offset(24., -20.);
    world.birds.truncate(1);
    world.birds[0].position = at;
    world
}

/// Бить птицу, пока она не упадёт. Ответ — что об этом известно.
fn shoot(world: &mut GameWorld) -> Omen {
    for _ in 0..600 {
        let bird = world.birds[0].position;
        world.play(hands(bird, true));
        let mut omens = world.omens.iter();
        if let Some(&omen) = omens.find(|omen| matches!(omen, Omen::Downed { .. })) {
            return omen;
        }
        if let Some(bird) = world.birds.first_mut() {
            // Испуганная улетает, а ждать нового нырка долго.
            bird.position = world.hero.position.offset(24., -20.);
        }
    }
    panic!("птица цела");
}

fn wave(world: &mut GameWorld) {
    let aside = world.hero.position.offset(300., -200.);
    world.play(hands(aside, false));
}

#[test]
fn a_flock_comes_on_some_nights_and_leaves_at_dawn() {
    let mut world = field(Biome::Meadow, &[]);
    let mut nights = 0;
    for day in 3..43 {
        (world.clock.day, world.clock.time) = (day, 0.7);
        world.birds.clear();
        let mut flocks = 0;
        for _ in 0..20 {
            world.play(Input::default());
            flocks += world.omens.iter().filter(|&&o| o == Omen::Flock).count();
        }
        assert!(flocks <= 1, "стая прилетает раз за ночь");
        assert_eq!(flocks == 1, (3..=5).contains(&world.birds.len()));
        nights += flocks;
    }
    // Каждая ночь — три шанса из десяти.
    assert!((5..=20).contains(&nights), "{nights}");

    world.birds.clear();
    world.send_flock(9);
    live(&mut world, Input::default(), 5.);
    assert!(world.birds.iter().all(|bird| bird.flight != Flight::Leave));
    world.clock.time = 0.3;
    live(&mut world, Input::default(), 12.);
    assert!(world.birds.is_empty(), "днём птицы улетают");
}

#[test]
fn no_birds_come_to_the_workshop() {
    let mut world = GameWorld::new_workshop(7, Biome::Snow, PLAYER, 1);
    for day in 1..30 {
        (world.clock.day, world.clock.time) = (day, 0.7);
        world.play(Input::default());
        assert!(world.birds.is_empty());
    }
}

#[test]
fn a_bird_leaves_a_feather_and_two_fish() {
    let mut world = hunt(Biome::Meadow, &[]);
    world.bag.selected = 5;
    let taught = |omen| matches!(omen, Omen::Downed { teach: true, .. });
    assert!(taught(shoot(&mut world)));
    assert_eq!(world.purse.fish, Some(2));
    live(&mut world, Input::default(), 2.);
    assert_eq!(world.bag.count_of(Item::FEATHER), 1);
    assert_eq!(world.album.count(), 0, "сбитую в альбом не пишут");

    // Как взмахнуть пером, рассказывают один раз. Из многих птиц какая-нибудь роняет и элитры.
    let mut wings = 0;
    for seed in 0..25 {
        world.send_flock(seed);
        world.birds.truncate(1);
        world.birds[0].position = world.hero.position.offset(24., -20.);
        let omen = shoot(&mut world);
        assert!(!taught(omen));
        wings += u32::from(matches!(omen, Omen::Downed { elytra: true, .. }));
    }
    assert!((1..8).contains(&wings), "{wings}");
}

#[test]
fn a_net_catches_the_bird_alive_and_from_farther() {
    let mut world = hunt(Biome::Forest, &[(0, Item::NET, 1)]);
    let bird = world.birds[0].position;
    let aim = bird.offset(NET_REACH - 2., 0.);
    world.play(hands(aim, true));
    let caught = |omen: &&Omen| matches!(omen, Omen::Netted { teach: true, .. });
    assert!(world.omens.iter().any(|omen| caught(&omen)));
    assert!(world.birds[0].is_free && world.birds[0].flight == Flight::Leave);
    assert!(world.album.has(Biome::Forest) && world.album.count() == 1);
    assert_eq!(world.purse.fish, Some(2));

    // Отпущенную ни поймать, ни сбить, и она улетает.
    live(&mut world, Input::default(), 0.5);
    let bird = world.birds[0].position;
    world.play(hands(bird, true));
    assert!(!world.omens.iter().any(|omen| caught(&omen)));
    live(&mut world, Input::default(), 10.);
    assert!(world.birds.is_empty());
    assert_eq!(world.bag.count_of(Item::FEATHER), 1);
}

#[test]
fn a_feather_makes_the_cat_a_bird() {
    let mut world = field(Biome::Snow, &[FEATHERS]);
    let floor = world.hero.position;
    wave(&mut world);
    assert!(world.hero.is_bird() && world.hero.flying);
    assert_eq!(world.hero.feats.plume, Some(Plume::Waved));
    assert_eq!(world.bag.count_of(Item::FEATHER), 2);
    assert!(world.album.has(Biome::Snow));

    // Кнопка зажата — второе перо цело, и бег не ускоряет.
    let far = world.hero.position.offset(300., 0.);
    let up = Input {
        keys: Keys {
            up: true,
            ..Keys::default()
        },
        ..hands(far, false)
    };
    live(&mut world, up, 1.);
    let height = floor.y() - world.hero.position.y();
    assert!(height > 7. * TILE, "выше прыжка: {height}");
    assert_eq!(world.bag.count_of(Item::FEATHER), 2);
    let right = hold(Keys {
        right: true,
        sprint: true,
        ..Keys::default()
    });
    live(&mut world, right, 1.);
    assert!((world.hero.velocity.x() - FEATHER_SPEED).abs() < 0.01);
    live(&mut world, Input::default(), 1.);
    let still = world.hero.position;
    live(&mut world, Input::default(), 1.);
    assert_eq!(world.hero.position, still, "без клавиш висит на месте");
}

#[test]
fn a_bird_has_wings_instead_of_paws() {
    let mut world = field(Biome::Meadow, &[FEATHERS, (1, Item::STONE, 5)]);
    world.bag.slots[2] = Stack::new(Item::FIREWORK, 2);
    wave(&mut world);
    world.bag.selected = 1;
    let below = world.hero.position.offset(0., 20.);
    let all = Input {
        take: true,
        touch: true,
        points: false,
        pulse: true,
        rocket: true,
        ..hands(below, false)
    };
    live(&mut world, all, 1.);
    live(&mut world, hands(below, true), 3.);
    assert_eq!(world.bag.count_of(Item::STONE), 5);
    assert_eq!(world.bag.count_of(Item::FIREWORK), 2);
    assert_eq!((world.hero.pulse, world.paws.progress), (0., 0.));
    // И слов об этом нет: лапы просто молчат.
    assert!(world.paws.events.is_empty());

    // Q, зажатая с тех пор, импульса не даст, пока её не отпустят.
    let held = Input {
        pulse: true,
        ..Input::default()
    };
    live(&mut world, held, FEATHER_TIME);
    assert!(!world.hero.is_bird() && world.hero.pulse == 0.);
    world.play(Input::default());
    world.play(held);
    assert!(world.hero.pulse > 0.);
}

#[test]
fn the_feather_goes_out_softly() {
    let mut world = field(Biome::Meadow, &[FEATHERS]);
    let up = hold(Keys {
        up: true,
        ..Keys::default()
    });
    wave(&mut world);
    live(&mut world, up, 2.);
    world.hero.bird = 0.5;
    assert!(world.hero.position.y() < f64::from(FLOOR - 14) * TILE);
    let mut shown = [0; 2];
    while world.hero.is_bird() {
        shown[usize::from(world.hero.blinks())] += 1;
        world.play(Input::default());
    }
    assert!(shown.iter().all(|&frames| frames > 5), "мигает: {shown:?}");
    assert_eq!(world.hero.feats.plume, Some(Plume::Floats));
    assert!(world.hero.floats && !world.hero.flying);
    let mut fastest: f64 = 0.;
    while !world.hero.on_ground {
        world.play(Input::default());
        fastest = fastest.max(world.hero.velocity.y());
    }
    assert!((fastest - FEATHER_FALL).abs() < 0.01, "{fastest}");
    assert_eq!(world.hero.hp, 100., "сел и не ушибся");
    world.play(Input::default());
    assert!(!world.hero.floats);

    // У самой земли птичка просто садится.
    wave(&mut world);
    world.hero.bird = STEP;
    world.play(Input::default());
    assert_eq!(world.hero.feats.plume, Some(Plume::Spent));
    assert!(!world.hero.floats);
}

#[test]
fn a_bird_stays_a_bird_after_loading_and_dies_a_cat() {
    let mut world = field(Biome::Hell, &[FEATHERS]);
    wave(&mut world);
    let up = hold(Keys {
        up: true,
        ..Keys::default()
    });
    live(&mut world, up, 2.);
    let reload = |world: &GameWorld| {
        let file = save::encode(&world.save());
        GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap()
    };
    let mut loaded = reload(&world);
    assert_eq!(loaded.hero.bird, world.hero.bird);
    assert!(loaded.hero.flying);
    loaded.hero.bird = STEP;
    loaded.play(Input::default());
    assert!(loaded.hero.floats && reload(&loaded).hero.floats);

    world.hero.hp = 0.;
    world.play(Input::default());
    assert!(world.hero.is_dead() && !world.hero.is_bird() && !world.hero.flying);
}

#[test]
fn a_dozen_feathers_is_worth_a_word_once() {
    let need = ELYTRA_FEATHERS as u32;
    let gather = |items: &[(usize, Item, u32)]| {
        let mut world = field(Biome::Meadow, items);
        let mut told = 0;
        for _ in 0..3 {
            let at = world.hero.position.offset(4., 0.);
            world.drops.toss(Stack::new(Item::FEATHER, 1), at);
            for _ in 0..120 {
                world.play(Input::default());
                told += world.said.iter().filter(|w| w.contains("Дюжина")).count();
            }
        }
        assert!(world.bag.count_of(Item::FEATHER) > need);
        told
    };
    let feathers = (0, Item::FEATHER, need - 2);
    assert_eq!(gather(&[feathers]), 1);
    // У кого элитры уже есть, тот о них знает.
    assert_eq!(gather(&[feathers, (20, Item::ELYTRA, 1)]), 0);
}
