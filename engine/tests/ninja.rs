//! Ниндзя и звёздочки на каменной площадке в небе. Полная сверка с Godot — examples/verify_ninja.rs.
use mur_glitch_core::{
    beams::Device,
    body::center,
    catalog::{Item, Machine, Tile},
    hero::Hurt,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    night::Shadow,
    ninja::Spell,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Act, GameWorld, Input, Omen, Player, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец, где стоит котик.
const FLOOR: i32 = 14;
const HOME: i32 = 100;

/// Клетка над полом, столько клеток вправо от котика.
fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Тело, которое стоит в этой клетке.
fn stand(right: i32) -> Vec2 {
    let Cell { x, y } = at(right);
    center((x, y)).offset(0., -3.)
}

/// Ночь второй смены на площадке, вокруг никого.
fn terrace() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 60..=HOME + 60 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = stand(0);
    (world.clock.day, world.clock.time) = (2, 0.7);
    world.play(Input::default());
    world.ninjas.clear();
    world.birds.clear();
    world
}

/// Ночь, и на площадке один ниндзя, столько клеток вправо от котика.
fn duel(right: i32) -> GameWorld {
    let mut world = terrace();
    world.send_squad(7);
    assert_eq!(world.ninjas.len(), 2);
    world.ninjas.truncate(1);
    world.ninjas[0].position = stand(right);
    world
}

fn press(at: Vec2, dig: bool) -> Input {
    let hands = Hands {
        at,
        dig,
        place: !dig,
    };
    Input {
        hands,
        ..Input::default()
    }
}

/// Играет, пока не случится то, чего ждём, и отвечает, сколько прошло секунд.
fn until(
    world: &mut GameWorld,
    mut act: impl FnMut(&GameWorld) -> Input,
    what: impl Fn(&Omen) -> bool,
) -> f64 {
    for step in 1..60 * 30 {
        let input = act(world);
        world.play(input);
        if world.omens.iter().any(&what) {
            return f64::from(step) * STEP;
        }
    }
    panic!("за полминуты этого не случилось");
}

fn idle(_: &GameWorld) -> Input {
    Input::default()
}

#[test]
fn a_squad_comes_on_some_nights_and_leaves_in_smoke_at_dawn() {
    let mut world = terrace();
    let mut came = Vec::new();
    for day in 1..=20 {
        (world.clock.day, world.clock.time) = (day, 0.7);
        world.ninjas.clear();
        let mut nights = 0;
        for _ in 0..30 {
            world.play(Input::default());
            nights += usize::from(world.omens.contains(&Omen::Ambush));
        }
        assert!(nights <= 1, "отряд приходит раз за ночь");
        if nights == 1 {
            came.push((day, world.ninjas.len()));
        }
    }
    // Каждая ночь со второй — как повезёт, с пятой смены отряд больше.
    assert!(came.len() > 5 && came.len() < 15, "{came:?}");
    let fits = |&(day, count): &(i64, usize)| day > 1 && count == if day < 5 { 2 } else { 3 };
    assert!(came.iter().all(fits), "{came:?}");

    let count = world.ninjas.len();
    world.send_squad(3);
    let count = world.ninjas.len() - count;
    world.clock.time = 0.3;
    world.play(Input::default());
    assert!(count > 0 && world.ninjas.is_empty());
    let puffs = world
        .omens
        .iter()
        .filter(|omen| matches!(omen, Omen::Puff { .. }));
    assert!(puffs.count() >= count, "каждый ушёл в дым");
}

#[test]
fn a_parried_star_frees_the_ninja_at_once() {
    let mut world = duel(8);
    let aims = |world: &GameWorld| world.ninjas[0].figure().aims;
    assert!(!aims(&world));
    let warned = until(&mut world, idle, |omen| matches!(omen, Omen::WindUp { .. }));
    assert!(warned < 4. && aims(&world));
    let thrown = until(&mut world, idle, |omen| matches!(omen, Omen::Threw { .. }));
    assert!((thrown - 0.6).abs() < 0.05, "замах виден {thrown} с");
    assert!(world.ninjas[0].act == Act::Runs && !aims(&world));

    // Отбить можно и мимо звёздочки, лишь бы она была рядом с котиком.
    let sky = world.hero.position.offset(0., -60.);
    until(
        &mut world,
        |world| {
            let near = world.stars[0].position.distance_to(world.hero.position) < 26.;
            if near {
                press(sky, true)
            } else {
                Input::default()
            }
        },
        |omen| matches!(omen, Omen::Parried { .. }),
    );
    assert!(world.stars[0].golden && world.hero.hp == 100.);
    assert!(!world.bag.seen.contains(Item::WORK_BASKET));
    until(&mut world, idle, |omen| {
        matches!(
            omen,
            Omen::Freed {
                credit: Some(0),
                ..
            }
        )
    });
    assert!(world.said[0].contains("В рецептах появились корзина и тележка"));
    assert!(world.bag.seen.contains(Item::WORK_BASKET) && world.stars.is_empty());
    assert_eq!(world.ninjas[0].act, Act::Freed);
    let fled = until(&mut world, idle, |omen| matches!(omen, Omen::Puff { .. }));
    assert!((fled - 1.6).abs() < 0.05 && world.ninjas.is_empty());
}

#[test]
fn a_missed_star_hurts_and_a_far_one_goes_out() {
    let mut world = duel(8);
    until(&mut world, idle, |omen| {
        matches!(omen, Omen::Pricked { .. })
    });
    assert_eq!((world.hero.hp, world.hero.hurt), (93., Some(Hurt::Ninja)));
    let pushed = world.hero.velocity.x();
    assert!(
        world.stars.is_empty() && pushed < 0.,
        "летела справа: {pushed}"
    );
    // Последний удар попадает на могилку: от чего котик прилёг.
    world.hero.hp = 5.;
    until(&mut world, idle, |omen| {
        matches!(omen, Omen::Pricked { .. })
    });
    assert!(world.hero.is_dead());
    let grave = world.graves.last().unwrap();
    assert_eq!(grave.cause, "ninja");
    assert!(grave.epitaph()[1].to_lowercase().contains("ниндзя"));
    let mut world = duel(8);
    // Котик ушёл с дороги, и пола больше нет: ни ранить, ни воткнуться звёздочке не во что.
    until(&mut world, idle, |omen| matches!(omen, Omen::Threw { .. }));
    world.ninjas.clear();
    world.hero.teleport(Vec2::new(200., 40.));
    for x in HOME - 60..=HOME + 60 {
        world.set_tile(x, FLOOR, Tile::AIR.0);
    }
    let mut left = 0.;
    while !world.stars.is_empty() {
        world.play(Input::default());
        left += STEP;
    }
    assert!((left - 2.5).abs() < 0.05 && world.drops.list.is_empty());
}

#[test]
fn two_slashes_break_the_spell() {
    let mut world = duel(3);
    let hit = |world: &GameWorld| press(world.ninjas[0].position, true);
    let cracked =
        |tell| move |omen: &Omen| matches!(omen, Omen::Cracked { tell: told, .. } if *told == tell);
    let looks = |world: &GameWorld| {
        let figure = world.ninjas[0].figure();
        (figure.spell, figure.hurt)
    };
    assert_eq!(looks(&world), (Spell::Holds(2), false));
    until(&mut world, hit, cracked(Some(0)));
    assert_eq!(world.ninjas[0].hp, 22.);
    assert_eq!(looks(&world), (Spell::Holds(1), true));
    // Нажатие занято ударом, а раненый уже шагнул дымом в сторону.
    assert_eq!(world.paws.target, None);
    assert!(world
        .omens
        .iter()
        .any(|omen| matches!(omen, Omen::Smoke { .. })));
    let away = |world: &GameWorld| {
        let gap = world.ninjas[0].position.x() - world.hero.position.x();
        gap.abs()
    };
    assert!((110. ..=170.).contains(&away(&world)), "{}", away(&world));

    world.ninjas[0].position = stand(-3);
    until(&mut world, hit, |omen| matches!(omen, Omen::Freed { .. }));
    // Расколдованного не бьют: клетка за ним снова копается.
    assert!(!world.ninjas[0].is_spelled());
    let input = hit(&world);
    world.play(input);
    assert!(!world
        .omens
        .iter()
        .any(|omen| matches!(omen, Omen::Slash { .. })));
}

#[test]
fn the_game_explains_spells_and_stars_only_when_it_helps() {
    let mut world = terrace();
    let mut crack = |wait: f64| {
        world.clock.seconds += wait;
        world.ninjas.clear();
        world.send_squad(9);
        world.ninjas[0].position = stand(3);
        world.hero.claws = 0.;
        world.play(press(stand(3), true));
        let told = |omen: &Omen| match *omen {
            Omen::Cracked { tell, .. } => Some(tell),
            _ => None,
        };
        world.omens.iter().find_map(told).expect("чары треснули")
    };
    let tells = [0., 19.8, 0.3].map(&mut crack);
    assert_eq!(tells, [Some(0), None, Some(0)]);

    // О звёздочке в стене — один раз, рядом с котиком и пока он сам её не держал.
    let teaches = |right: i32, tries: usize, seen: bool| {
        let mut world = terrace();
        for y in 0..FLOOR {
            world.set_tile(HOME + right, y, Tile::STONE.0);
        }
        world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 5);
        if seen {
            world.bag.seen.insert(Item::NINJA_STAR);
        }
        let mut taught = 0;
        for _ in 0..tries {
            world.play(Input::default());
            let aim = |world: &GameWorld| press(world.hero.position.offset(90., -4.), false);
            until(&mut world, aim, |omen| matches!(omen, Omen::Stuck { .. }));
            let taught_now = |omen: &Omen| matches!(omen, Omen::Stuck { teach: Some(0), .. });
            taught += usize::from(world.omens.iter().any(taught_now));
        }
        taught
    };
    assert_eq!(teaches(10, 2, false), 1);
    assert_eq!(teaches(10, 1, true), 0);
    assert_eq!(teaches(11, 1, false), 0, "дальше десяти клеток");
}

#[test]
fn a_star_is_parried_near_the_cat_or_under_the_cursor() {
    let parries = |up: f64, aim: f64| {
        let mut world = duel(8);
        until(&mut world, idle, |omen| matches!(omen, Omen::Threw { .. }));
        let hero = world.hero.position;
        world.stars[0].position = hero.offset(0., -up);
        world.play(press(hero.offset(0., -aim), true));
        let parried = |omen: &Omen| matches!(omen, Omen::Parried { .. });
        world.omens.iter().any(parried)
    };
    assert!(parries(25., 80.) && !parries(27., 80.));
    assert!(parries(60., 73.) && !parries(60., 75.));
    assert!(parries(88., 80.) && !parries(91., 80.), "лапа не достаёт");
}

#[test]
fn pulse_cracks_every_spell_around() {
    let mut world = duel(5);
    world.send_squad(11);
    world.ninjas[1].position = stand(-6);
    world.ninjas[2].position = stand(20);
    let pulse = Input {
        pulse: true,
        ..Input::default()
    };
    world.play(pulse);
    let hp: Vec<f64> = world.ninjas.iter().map(|ninja| ninja.hp).collect();
    assert_eq!(hp, [30., 30., 60.], "третий дальше восьми клеток");
}

#[test]
fn the_cat_throws_stars_and_they_wait_in_the_wall() {
    let mut world = terrace();
    for y in 0..FLOOR {
        world.set_tile(HOME + 10, y, Tile::STONE.0);
    }
    world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 3);
    let wall = stand(10);
    let hold = |_: &GameWorld| press(wall, false);
    let landed = until(&mut world, hold, |omen| matches!(omen, Omen::Stuck { .. }));
    assert!((0.4..0.7).contains(&landed), "{landed}");
    // Кнопку держат, а бросок один.
    assert_eq!((world.bag.slots[0].count, world.stars.len()), (2, 0));
    let pinned = |world: &GameWorld| world.drops.list[0].pin.is_some();
    assert!(pinned(&world) && world.drops.list[0].pin == Some((HOME + 10, FLOOR - 1)));

    // Издалека она не прилетит, а мигать начнёт за шесть секунд до конца.
    world.hero.position = stand(7);
    for _ in 0..60 * 18 {
        world.play(Input::default());
    }
    assert!(pinned(&world) && !world.drops.list[0].is_fading());
    for _ in 0..60 * 2 {
        world.play(Input::default());
    }
    assert!(world.drops.list[0].is_fading());
    world.hero.position = stand(8);
    for _ in 0..30 {
        world.play(Input::default());
    }
    assert_eq!((world.bag.slots[0].count, world.drops.list.len()), (3, 0));

    // Стену выкопали — звёздочка падает и лежит, как любая вещь.
    world.hero.position = stand(0);
    world.play(Input::default());
    until(&mut world, hold, |omen| matches!(omen, Omen::Stuck { .. }));
    let file = LegacySave { data: world.save() };
    let reopened = GameWorld::open(file, PLAYER).unwrap();
    let saved = reopened.drops.list[0];
    assert!(
        saved.pin.is_none() && !saved.grounded,
        "в файле она обычная"
    );
    world.set_tile(HOME + 10, FLOOR - 1, Tile::AIR.0);
    for _ in 0..60 {
        world.play(Input::default());
    }
    assert!(!pinned(&world) && world.drops.list[0].grounded);
}

#[test]
fn a_throw_that_hits_nothing_falls_and_the_next_one_waits() {
    let mut world = terrace();
    world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 5);
    let up = world.hero.position.offset(300., -80.);
    let mut thrown = Vec::new();
    for step in 0..90 {
        // Нажимает через кадр, чтобы каждое нажатие было новым.
        let input = press(up, false);
        world.play(if step % 2 == 0 {
            input
        } else {
            Input::default()
        });
        if world.stars.len() > thrown.len() {
            thrown.push(step);
        }
    }
    assert_eq!(thrown, [0, 28, 56, 84], "между бросками 0,45 с");
    for _ in 0..60 * 3 {
        world.play(Input::default());
    }
    assert!(world.stars.is_empty());
    let lying: u32 = world.drops.list.iter().map(|drop| drop.stack.count).sum();
    assert_eq!(lying, 4, "все упали вещами");
}

#[test]
fn no_more_than_two_dozen_stars_stick_out_at_once() {
    let mut world = terrace();
    for y in 0..FLOOR {
        world.set_tile(HOME + 10, y, Tile::STONE.0);
    }
    world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 30);
    for row in 0..30 {
        let up = stand(10).offset(0., f64::from(-6 * row));
        let throw = |_: &GameWorld| press(up, false);
        world.paws = Default::default();
        world.bag.slots[0].count = 30;
        until(&mut world, throw, |omen| matches!(omen, Omen::Stuck { .. }));
        world.play(Input::default());
    }
    let pins = world.drops.list.iter().filter(|drop| drop.pin.is_some());
    assert_eq!(pins.count(), 24);
}

#[test]
fn rubber_sends_a_star_back() {
    let mut world = terrace();
    for y in 0..FLOOR {
        world.set_tile(HOME + 6, y, Tile::RUBBER.0);
        world.set_tile(HOME - 6, y, Tile::RUBBER.0);
    }
    world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 1);
    let aim = world.hero.position.offset(80., -4.);
    world.play(press(aim, false));
    let (mut turns, mut stuck) = (0, 0);
    while !world.stars.is_empty() {
        let before = world.stars[0].velocity.x;
        world.play(Input::default());
        let count = |what: fn(&Omen) -> bool| world.omens.iter().filter(|omen| what(omen)).count();
        stuck += count(|omen| matches!(omen, Omen::Stuck { .. }));
        if count(|omen| matches!(omen, Omen::Rebound { .. })) > 0 {
            assert_eq!(world.stars[0].velocity.x, -before);
            turns += 1;
        }
    }
    // Три отскока, а в четвёртый раз резина её держит.
    assert_eq!((turns, stuck), (3, 1));
}

#[test]
fn a_star_turns_the_shade_against_the_ninja() {
    let mut world = duel(9);
    world.beckon(at(4), Shadow::Burrower);
    until(&mut world, idle, |omen| {
        matches!(omen, Omen::Arrived { .. })
    });
    let scratched = |omen: &Omen| matches!(omen, Omen::Scratched { .. });
    until(
        &mut world,
        |world| {
            assert!(world.hero.hp > 0.);
            Input::default()
        },
        scratched,
    );
    let shade = &world.phantoms[0];
    assert_eq!(shade.hp, shade.max_hp() - 30.);
    let before = shade.position.x();
    for _ in 0..40 {
        world.play(Input::default());
    }
    assert!(
        world.phantoms[0].position.x() > before + 10.,
        "идёт к ниндзя, а не к котику"
    );
}

#[test]
fn a_ninja_steps_on_plates_and_wakes_the_guard() {
    let mut world = duel(12);
    world.build(Machine::Plate, at(12)).unwrap();
    let plate = world.building_at(at(12)).unwrap();
    let on = |world: &GameWorld| {
        let device = &world.beams.placed()[plate].device;
        matches!(device, Device::Gate { open: true, .. })
    };
    for _ in 0..12 {
        world.play(Input::default());
    }
    assert!(on(&world), "плитка нажата");
    world.ninjas.clear();
    for _ in 0..12 {
        world.play(Input::default());
    }
    assert!(!on(&world));
}
