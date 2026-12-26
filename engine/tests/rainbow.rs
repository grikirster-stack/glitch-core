//! Радужное ядро глазами игрока: дуги, сигнал и кот. Покадрово их сверяет examples/verify_rainbow.rs.
use mur_glitch_core::{
    beams::{BLUE, GREEN, RED},
    body::center,
    catalog::{
        balance::{CAT_RECHARGE, CAT_TIME, CORE_HP, RELAY_TIME},
        Item, Machine, Tile,
    },
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Deed, GameWorld, Input, Omen, Player, RainbowEvent, Reply, ARCS, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец ядра.
const FLOOR: i32 = 24;
const HOME: i32 = 100;
const CORE: Cell = Cell {
    x: HOME,
    y: FLOOR - 1,
};
const ALL: u8 = 0x3F;

fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

/// Утро, каменная площадка в небе, посередине ядро, котик рядом слева.
fn terrace() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 30..=HOME + 30 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.build(Machine::RainbowCore, CORE).unwrap();
    world.hero.position = Vec2::new(middle(CORE).x() - 20.0, f64::from(FLOOR * 16 - 11));
    world
}

/// Горелка в трёх клетках от ядра, которая светит в него с этой стороны: 0 — слева, 1 — сверху,
/// 2 — справа.
fn shine(world: &mut GameWorld, side: u8, fuel: Item) {
    let (dx, dy) = [(-3, 0), (0, -3), (3, 0)][usize::from(side)];
    let cell = Cell {
        x: CORE.x + dx,
        y: CORE.y + dy,
    };
    world.build(Machine::Burner, cell).unwrap();
    let burner = world.building_at(cell).unwrap();
    for _ in 0..side {
        world.turn(burner).unwrap();
    }
    assert_eq!(world.feed(burner, Stack::new(fuel, 9)), 9);
}

fn touch() -> Input {
    Input {
        hands: Hands {
            at: middle(CORE),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    }
}

/// Прожить столько секунд и собрать, что случилось с ядром.
fn live(world: &mut GameWorld, input: Input, seconds: f64) -> Vec<RainbowEvent> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        // Котик тут не герой: тени ему не помеха.
        world.hero.hp = world.traits.max_hp;
        world.play(input);
        told.append(&mut world.rainbow.events);
    }
    told
}

fn wait() -> Input {
    Input::default()
}

/// Перевести часы на начало ночи.
fn fall_night(world: &mut GameWorld) {
    world.clock.time = 0.661;
    assert!(world.clock.is_night());
}

#[test]
fn every_pure_colour_lights_its_own_arc_and_white_lights_none() {
    let fuels = [
        (RED, Item::COAL),
        (GREEN, Item::COPPER_ORE),
        (BLUE, Item::CRYSTAL),
    ];
    for (arc, color) in ARCS.into_iter().enumerate() {
        let mut world = terrace();
        for (side, (_, fuel)) in (0..).zip(fuels.iter().filter(|(ray, _)| color & ray != 0)) {
            shine(&mut world, side, *fuel);
        }
        let told = live(&mut world, wait(), 0.1);
        assert_eq!(told, [RainbowEvent::Lit(color, 1)]);
        assert_eq!(world.rainbow.arcs, 1 << arc);
        assert!(world.rainbow.next_arc().is_some_and(|next| next != arc));
        // Горит она и дальше, но второй раз не зажигается.
        assert_eq!(live(&mut world, wait(), 1.0), []);
    }
    let mut world = terrace();
    for (side, (_, fuel)) in (0..).zip(fuels) {
        shine(&mut world, side, fuel);
    }
    assert_eq!(live(&mut world, wait(), 0.5), []);
    assert_eq!((world.rainbow.arcs, world.rainbow.lit()), (0, 0));
}

#[test]
fn arcs_outlive_the_core_and_the_last_one_answers() {
    let mut world = terrace();
    world.rainbow.arcs = 0b101;
    let hp = |world: &GameWorld, cell| {
        let core = &world.buildings[world.building_at(cell).unwrap()];
        (core.hp, core.max_hp)
    };
    assert_eq!(hp(&world, CORE), (CORE_HP, CORE_HP));
    let other = Cell {
        x: CORE.x + 6,
        ..CORE
    };
    world.build(Machine::RainbowCore, other).unwrap();
    assert_eq!(world.rainbow.cell, Some(other));
    world.hero.position = middle(other).offset(-20.0, 0.0);
    world.pick_up(world.building_at(other).unwrap()).unwrap();
    assert_eq!(world.rainbow.cell, Some(CORE));
    world.pick_up(world.building_at(CORE).unwrap()).unwrap();
    assert_eq!((world.rainbow.cell, world.rainbow.arcs), (None, 0b101));
}

#[test]
fn dim_core_tells_what_to_do_and_a_full_one_waits_three_seconds() {
    let mut world = terrace();
    let target = world.target(CORE).unwrap();
    assert_eq!((target.cell, target.deed), (CORE, Deed::Launch));
    world.play(touch());
    assert_eq!(world.reply, Some(Reply::Dim));
    // Держать дальше незачем: ничего не копится.
    assert_eq!(live(&mut world, touch(), 4.0), []);
    assert_eq!((world.reply, world.key.progress()), (None, 0.0));
    world.play(wait());
    world.rainbow.arcs = ALL;
    assert_eq!(live(&mut world, touch(), 2.9), []);
    assert!(world.key.progress() > 0.9);
    // Отпустил — всё сначала.
    world.play(wait());
    assert_eq!(live(&mut world, touch(), 2.9), []);
    assert_eq!(live(&mut world, touch(), 0.2), [RainbowEvent::Launched]);
    // Запущенному ядру второй запуск ни к чему.
    world.play(wait());
    let replies = (0..185).filter_map(|_| {
        world.play(touch());
        world.reply
    });
    assert_eq!(replies.collect::<Vec<_>>(), [Reply::Counting]);
}

#[test]
fn signal_goes_away_after_ninety_seconds_and_the_file_remembers_it() {
    let mut world = terrace();
    world.rainbow.arcs = ALL;
    let dark = world.lights.count();
    live(&mut world, touch(), 3.1);
    // Столб от ядра до верха мира светит в каждой клетке.
    assert_eq!(world.lights.count(), dark + CORE.y as usize + 1);
    // В сохранении отсчёт стоит там же.
    let file = encode(&world.save());
    let mut copy = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(copy.rainbow.cell, Some(CORE));
    assert_eq!(
        (copy.rainbow.arcs, copy.rainbow.hold),
        (ALL, world.rainbow.hold)
    );
    let told = live(&mut copy, wait(), RELAY_TIME);
    let [first, second, third] = [60, 30, 10].map(RainbowEvent::Left);
    let marks: Vec<_> = told
        .iter()
        .filter(|event| !matches!(event, RainbowEvent::CatOut | RainbowEvent::CatHome))
        .copied()
        .collect();
    assert_eq!(marks, [first, second, third, RainbowEvent::Sent(1)]);
    assert!(copy.rainbow.sent && copy.rainbow.hold.is_none());
    copy.rainbow.cat = None;
    let file = encode(&copy.save());
    let saved = decode(&file).unwrap().data;
    let game = saved.get("game").unwrap();
    assert!(game.flag("signal_sent", false) && !game.flag("relay_active", true));
    // Хроника запомнила, который это сигнал.
    let pages = game.get("chronicle").unwrap().list("list");
    let events = pages.last().unwrap().list("ev");
    let signal = Variant::Array(vec!["signal".into(), "".into(), "".into(), 1.into()]);
    assert!(events.contains(&signal), "{events:?}");
}

#[test]
fn held_signal_wakes_the_shades_even_by_day() {
    let mut world = terrace();
    world.rainbow.arcs = ALL;
    live(&mut world, wait(), 20.0);
    assert!(!world.night.active && world.phantoms.is_empty());
    live(&mut world, touch(), 3.1);
    let mut called = 0;
    for _ in 0..60 * 10 {
        world.play(wait());
        let calls = |omen: &&Omen| matches!(omen, Omen::Steam { .. } | Omen::Arrived { .. });
        called += world.omens.iter().filter(calls).count();
    }
    assert!(world.night.active && !world.clock.is_night());
    assert!(called > 0, "никто не вышел");
}

#[test]
fn cat_hunts_the_shades_of_the_night_then_goes_home_to_drink_light() {
    let mut world = terrace();
    fall_night(&mut world);
    // До первого сигнала кот из ядра не выходит.
    assert_eq!(live(&mut world, wait(), 0.5), []);
    world.rainbow.sent = true;
    assert_eq!(live(&mut world, wait(), 0.05), [RainbowEvent::CatOut]);
    let near = |right| Cell {
        x: CORE.x + right,
        ..CORE
    };
    for right in [-14, 15] {
        world.beckon(near(right), Shadow::Echo);
    }
    let kills = |world: &GameWorld| {
        world
            .rest
            .get("game")
            .map_or(0, |game| game.int("stats_kills", 0))
    };
    let before = kills(&world);
    live(&mut world, wait(), 6.0);
    assert!(kills(&world) >= before + 2, "кот никого не догнал");
    // След тянется полторы секунды и не длиннее тридцати точек.
    let cat = world.rainbow.cat.as_ref().unwrap();
    assert!((20..=30).contains(&cat.trail.len()), "{}", cat.trail.len());
    let told = live(&mut world, wait(), CAT_TIME);
    assert_eq!(told, [RainbowEvent::CatHome]);
    assert_eq!(
        (world.rainbow.cat.is_none(), world.rainbow.charge),
        (true, 0.0)
    );
    // Ночь одна — и выход один. Без луча кот не наедается, с лучом — за минуту.
    live(&mut world, wait(), 5.0);
    assert_eq!(world.rainbow.charge, 0.0);
    shine(&mut world, 0, Item::COAL);
    let told = live(&mut world, wait(), CAT_RECHARGE + 1.0);
    assert!(told.contains(&RainbowEvent::CatReady));
    assert!(
        !told.contains(&RainbowEvent::CatOut),
        "вылетел второй раз за ночь"
    );
}

#[test]
fn bored_cat_returns_early_and_takes_its_light_away() {
    let mut world = terrace();
    world.rainbow.sent = true;
    let dark = world.lights.count();
    // Ночь без теней: мастерская. Директор молчит, а кот всё равно вылетает.
    fall_night(&mut world);
    world.night.roster.clear();
    world.rest = Variant::Nil;
    live(&mut world, wait(), 0.05);
    let mut told = Vec::new();
    for _ in 0..60 * 14 {
        world.phantoms.clear();
        world.night.pending.clear();
        told.extend(live(&mut world, wait(), STEP));
    }
    assert_eq!(told, [RainbowEvent::CatHome]);
    assert_eq!(world.lights.count(), dark);
}

#[test]
fn hero_wakes_above_the_core_or_beside_it() {
    let mut world = terrace();
    let fall = |world: &mut GameWorld| {
        world.hero.position = middle(CORE).offset(-160.0, 0.0);
        world.hero.hp = 0.0;
        world.hero.invuln = 0.0;
        world.play(wait());
        assert!(world.hero.is_dead());
        world.wake_home();
        world.hero.position
    };
    let place = |dx: i32, dy: i32| {
        let cell = Cell {
            x: CORE.x + dx,
            y: CORE.y + dy,
        };
        middle(cell).offset(0.0, -4.0)
    };
    assert_eq!(fall(&mut world), place(0, -1));
    // Над ядром крыша: котик встаёт сбоку, сначала слева.
    world.set_tile(CORE.x, CORE.y - 1, Tile::STONE.0);
    world.set_tile(CORE.x, CORE.y - 2, Tile::STONE.0);
    assert_eq!(fall(&mut world), place(-1, 0));
    let core = world.building_at(CORE).unwrap();
    world.hero.position = middle(CORE).offset(-20.0, 0.0);
    world.pick_up(core).unwrap();
    assert_eq!(fall(&mut world), world.spawn);
}
