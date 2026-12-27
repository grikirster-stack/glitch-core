//! Тени и котик на каменной площадке в небе: кто чего боится и чем занят. Полная сверка с Godot —
//! examples/verify_phantom.rs.
use mur_glitch_core::{
    beams::{BLUE, RED},
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    hero::Hurt,
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Mood, Omen, Player, Work, STEP,
    },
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
const MAGENTA: u8 = RED | BLUE;

/// Клетка над полом, столько клеток вправо от котика.
fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

/// Утро, вокруг темно и никого. Котик смотрит вправо.
fn terrace() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 60..=HOME + 60 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = Vec2::new(middle(at(0)).x(), f64::from(FLOOR * 16 - 11));
    world
}

fn live(world: &mut GameWorld, input: Input, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(input);
    }
}

/// Вызывает теней и ждёт, пока они выйдут из пара.
fn call(world: &mut GameWorld, shades: &[(i32, Shadow)]) {
    for &(right, kind) in shades {
        world.beckon(at(right), kind);
    }
    let before = world.phantoms.len();
    let steps = (0..240).take_while(|_| {
        world.play(Input::default());
        world.phantoms.len() < before + shades.len()
    });
    assert_eq!(steps.count(), 120, "пар идёт две секунды");
}

fn wait() -> Input {
    Input::default()
}

fn dig(at: Vec2) -> Input {
    let hands = Hands {
        at,
        dig: true,
        place: false,
    };
    Input {
        hands,
        ..Input::default()
    }
}

/// Ставит маяк и горелку, которая светит в него этим цветом.
fn lighthouse(world: &mut GameWorld, right: i32, color: u8) {
    let burner = at(right - 2);
    world.build(Machine::Burner, burner).unwrap();
    let i = world.building_at(burner).unwrap();
    let Work::Burner(flame) = &mut world.buildings[i].work else {
        panic!("это горелка")
    };
    (flame.color, flame.left) = (color, 600.0);
    world.build(Machine::Pharos, at(right)).unwrap();
}

#[test]
fn moths_crumble_one_by_one_and_the_echo_strikes_back() {
    let mut world = terrace();
    world.beckon(at(3), Shadow::Swarm);
    live(&mut world, wait(), 2.1);
    let flock = world.phantoms.len();
    assert!(flock >= 3 && world.phantoms.iter().all(|shade| shade.pack != 0));
    let moth = world.phantoms[0].position;
    world.play(dig(moth));
    assert!(world.omens.contains(&Omen::Slash { at: moth }));
    let won = |omen: &Omen| {
        matches!(
            omen,
            Omen::Dispelled {
                credit: Some(0),
                ..
            }
        )
    };
    assert!(world.omens.iter().any(won));
    // Лапа бьёт не каждый шаг, но нажатие занято ударом: земля под роем цела.
    let moth = world.phantoms[0].position;
    world.play(dig(moth));
    assert_eq!((world.phantoms.len(), world.paws.target), (flock - 1, None));

    // Эхо крепче, и раненое оно помнит обидчика.
    let mut world = terrace();
    call(&mut world, &[(4, Shadow::Echo)]);
    let whole = world.phantoms[0].max_hp();
    let echo = world.phantoms[0].position;
    world.play(dig(echo));
    assert_eq!(world.phantoms[0].hp, whole - 38.0);
    live(&mut world, wait(), 2.0);
    assert!(world.hero.hp < 100.0 && world.hero.hurt == Some(Hurt::Shadow));
}

#[test]
fn pulse_dazes_everyone_near_and_charges_again() {
    let mut world = terrace();
    let shades = [
        (4, Shadow::Echo),
        (-5, Shadow::Burrower),
        (12, Shadow::Echo),
    ];
    call(&mut world, &shades);
    let pulse = Input {
        pulse: true,
        ..wait()
    };
    let before: Vec<f64> = world.phantoms.iter().map(|shade| shade.hp).collect();
    live(&mut world, pulse, STEP);
    assert_eq!(
        world.omens[0],
        Omen::Pulse {
            at: world.hero.position
        }
    );
    let lost = world.phantoms.iter().zip(&before);
    let lost: Vec<f64> = lost.map(|(shade, before)| before - shade.hp).collect();
    assert_eq!(lost, [10.0, 10.0, 0.0], "третья дальше восьми клеток");
    let still = |world: &GameWorld| {
        let still = world.phantoms.iter().map(|shade| shade.mood == Mood::Still);
        still.take(2).all(|still| still)
    };
    assert!(still(&world) && world.charge() < 0.01);
    // Держать клавишу бесполезно: заряд копится восемь секунд.
    live(&mut world, pulse, 2.9);
    assert!(still(&world) && world.phantoms[0].hp == before[0] - 10.0);
    live(&mut world, wait(), 0.2);
    assert!(!still(&world));
    world.hero.hp = 1000.0;
    live(&mut world, wait(), 5.0);
    assert!(world.charge() >= 1.0);
}

#[test]
fn doppel_freezes_only_under_a_steady_gaze() {
    let mut world = terrace();
    call(&mut world, &[(8, Shadow::Doppel)]);
    let place = |world: &GameWorld| world.phantoms[0].position.x();
    live(&mut world, wait(), 0.5);
    let frozen = place(&world);
    live(&mut world, wait(), 1.0);
    assert!(world.phantoms[0].frozen && place(&world) == frozen);

    // Открыл рюкзак — уже не смотрит.
    let busy = Input {
        busy: true,
        ..wait()
    };
    live(&mut world, busy, 0.5);
    let nearer = place(&world);
    assert!(!world.phantoms[0].frozen && nearer < frozen - 20.0);
    live(&mut world, wait(), 0.5);
    let stopped = place(&world);
    // Отвернулся — двойник подходит и бьёт.
    let mut away = wait();
    away.keys.left = true;
    live(&mut world, away, STEP);
    live(&mut world, wait(), 2.0);
    assert!(place(&world) < stopped - 20.0 && world.hero.hp < 100.0);
}

#[test]
fn shade_eats_the_fire_and_forgets_the_cat() {
    let mut world = terrace();
    world.build(Machine::Burner, at(20)).unwrap();
    let i = world.building_at(at(20)).unwrap();
    world.feed(i, Stack::new(Item::COAL, 5));
    let coal = |world: &GameWorld| match &world.buildings[i].work {
        Work::Burner(burner) => burner.fuel.iter().map(|stack| stack.count).sum::<u32>(),
        _ => panic!("это горелка"),
    };
    call(&mut world, &[(26, Shadow::Shade)]);
    live(&mut world, wait(), 7.0);
    assert_eq!(
        coal(&world),
        4,
        "одна единица горит, а ест тень раз в восемь секунд"
    );
    live(&mut world, wait(), 5.0);
    // Погасло то, что горело, и ещё одной не стало. Горелка тут же занялась снова.
    assert_eq!(coal(&world), 2);
    assert_eq!(world.hero.hp, 100.0);
}

#[test]
fn burrower_gnaws_through_a_grate() {
    let mut world = terrace();
    // Котик в стальной коробке, вместо двери — решётка.
    for y in FLOOR - 6..FLOOR {
        world.set_tile(at(3).x, y, Tile::STEEL.0);
        world.set_tile(at(-3).x, y, Tile::STEEL.0);
    }
    for right in -3..=3 {
        world.set_tile(at(right).x, FLOOR - 6, Tile::STEEL.0);
    }
    world.set_tile(at(3).x, FLOOR - 1, Tile::VENT_GRATE.0);
    call(&mut world, &[(5, Shadow::Burrower)]);
    assert_eq!(world.grates.len(), 1);
    live(&mut world, wait(), 7.0);
    assert!(world.grates[0].1 > 0.0 && world.grates[0].1 < 40.0);
    let broken = Omen::Dug {
        cell: at(3),
        tile: Tile::VENT_GRATE,
    };
    let steps = (0..300).take_while(|_| {
        world.play(wait());
        !world.omens.contains(&broken)
    });
    assert!(steps.count() < 200, "решётка держится восемь секунд");
    assert!(world.grates.is_empty());
}

#[test]
fn beacons_shoot_freeze_and_lure() {
    let mut world = terrace();
    lighthouse(&mut world, 20, RED);
    call(&mut world, &[(24, Shadow::Doppel)]);
    let zaps = |world: &mut GameWorld, seconds: f64| {
        let steps = (seconds / STEP) as usize;
        let hits = (0..steps).filter(|_| {
            world.play(wait());
            let zap = |omen: &Omen| matches!(omen, Omen::Zap { .. });
            world.omens.iter().any(zap)
        });
        hits.count()
    };
    let shots = zaps(&mut world, 2.0);
    assert!((2..=4).contains(&shots), "{shots} выстрелов за две секунды");
    assert!(world.phantoms[0].hp < world.phantoms[0].max_hp());

    // Синий раз в три секунды замораживает и вдвое замедляет.
    let mut world = terrace();
    lighthouse(&mut world, 20, BLUE);
    call(&mut world, &[(22, Shadow::Doppel)]);
    let frosts = (0..360).filter(|_| {
        world.play(wait());
        world
            .omens
            .iter()
            .any(|omen| matches!(omen, Omen::Frost { .. }))
    });
    assert!((1..=2).contains(&frosts.count()));

    // Пурпурный манит рой издалека, и котик рядом его не отвлекает.
    let mut world = terrace();
    lighthouse(&mut world, 20, MAGENTA);
    call(&mut world, &[(4, Shadow::Swarm)]);
    live(&mut world, wait(), 3.0);
    let moth = world.phantoms[0].position;
    assert!(moth.distance_to(middle(at(20))) < 40.0, "{moth:?}");
    assert_eq!(world.hero.hp, 100.0);
}

#[test]
fn siren_drives_the_shadows_away() {
    let mut world = terrace();
    world.build(Machine::Siren, at(1)).unwrap();
    let siren = world.building_at(at(1)).unwrap();
    let Work::Siren(siren) = &mut world.buildings[siren].work else {
        panic!("это сирена")
    };
    siren.charge = 20.0;
    call(&mut world, &[(5, Shadow::Echo), (-6, Shadow::Doppel)]);
    let mut press = wait();
    (press.touch, press.hands.at) = (true, middle(at(1)));
    world.play(press);
    let blare = Omen::Blare { at: middle(at(1)) };
    assert!(world.omens.contains(&blare));
    // Зарядить её нечем, и второй раз она не загудит.
    world.play(wait());
    world.play(press);
    assert!(!world.omens.contains(&blare));
    live(&mut world, wait(), 2.0);
    for shade in &world.phantoms {
        let gap = shade.position.distance_to(world.hero.position);
        assert!(shade.mood == Mood::Flee && gap > 200.0, "{gap}");
    }
    assert_eq!(world.hero.hp, 100.0);
}

#[test]
fn echo_strikes_once_and_runs_from_the_lamps() {
    let mut world = terrace();
    for right in [-3, 0, 3] {
        world.set_tile(at(right).x, at(0).y - 3, Tile::LIGHT_CRYSTAL.0);
    }
    call(&mut world, &[(9, Shadow::Echo)]);
    // Позванная идёт к котику и сквозь свет, но только один раз.
    live(&mut world, wait(), 3.0);
    let hurt = world.hero.hp;
    assert!(hurt < 100.0 && world.phantoms[0].mood == Mood::Flee);
    live(&mut world, wait(), 11.0);
    assert!(world.hero.hp >= hurt);
    let (x, y) = cell_of(world.phantoms[0].position);
    assert_eq!(world.lights.at(x, y), 0.0, "она ушла в темноту");
}

#[test]
fn night_goes_on_after_the_save() {
    let mut world = terrace();
    world.clock.time = 0.75;
    let vent = world.land.vents[0];
    world.set_tile(vent.x, vent.y, Tile::VENT_GRATE.0);
    world.grates[0].1 = 12.5;
    for _ in 0..(40.0 / STEP) as usize {
        world.hero.hp = 100.0;
        world.play(wait());
    }
    let (night, alive) = (&world.night, world.phantoms.len());
    assert!(night.active && alive > 0 && night.pending.is_empty());
    let left = (night.day, night.budget, night.spawn_timer);
    let returned = night.roster.len() + alive;
    let file = encode(&world.save());
    let again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let night = &again.night;
    assert!(night.active && again.phantoms.is_empty());
    assert_eq!((night.day, night.budget, night.spawn_timer), left);
    assert_eq!(
        night.roster.len(),
        returned,
        "кто был в мире, выйдет заново"
    );
    assert_eq!(again.save().get("threat"), world.save().get("threat"));
    assert_eq!(again.grates, [(vent, 12.5)]);
}
