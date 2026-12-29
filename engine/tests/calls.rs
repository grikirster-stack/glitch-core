//! Зов закрытой игры: когда звать, о чём и какими словами по счёту. Час в час с версией на Godot его сверяет
//! examples/verify_calls.rs.
use mur_glitch_core::{
    calls::{hour, Deed, Event, Memory, SECTION},
    catalog::{Item, Machine, Tile},
    godot::ConfigFile,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, Command, GameWorld, Player, RequestOp, Work, Worm},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const MINUTE: i64 = 60;
const HOUR: i64 = 60 * MINUTE;
const DAY: i64 = 24 * HOUR;
/// Полночь понедельника, 28 декабря 2026 года, по Москве.
const MONDAY: i64 = 1_798_405_200;
const MOSCOW: i64 = 3 * HOUR;
/// Самый долгий отдых мира, секунд.
const LONGEST: f64 = 2880.0;

/// Время по Москве: день недели от понедельника, часы и минуты.
fn clock(at: i64) -> (i64, i64, i64) {
    let since = at - MONDAY;
    let (day, rest) = (since.div_euclid(DAY), since.rem_euclid(DAY));
    (day, rest / HOUR, rest % HOUR / MINUTE)
}

/// Игру открыли и закрыли в такие день, час и минуту. Когда она позовёт?
fn after(opened: (i64, i64, i64), closed: (i64, i64, i64)) -> (i64, i64, i64) {
    let at = |(day, hour, minute)| MONDAY + day * DAY + hour * HOUR + minute * MINUTE;
    clock(hour(at(opened), at(closed), MOSCOW))
}

#[test]
fn the_game_calls_at_the_usual_hour_but_not_at_school_or_at_night() {
    assert_eq!(clock(MONDAY), (0, 0, 0));
    // Играл в пять — завтра позовёт в пять.
    assert_eq!(after((1, 17, 5), (1, 17, 30)), (2, 17, 5));
    // До школы и поздно вечером не зовёт: сдвигает на ближайшее разрешённое время того же дня.
    assert_eq!(after((1, 8, 0), (1, 8, 10)), (2, 15, 0));
    assert_eq!(after((1, 21, 0), (1, 21, 30)), (2, 19, 30));
    // В выходной можно и с десяти.
    assert_eq!(after((4, 11, 0), (4, 11, 20)), (5, 11, 0));
    assert_eq!(after((5, 7, 0), (5, 7, 20)), (6, 10, 0));
    // Играл за полночь — вечером того же дня.
    assert_eq!(after((1, 23, 50), (2, 0, 30)), (2, 19, 30));
    // Закрыл за полчаса до привычного часа — через день: между игрой и зовом лежит ночь.
    assert_eq!(after((1, 17, 0), (2, 16, 30)), (3, 17, 0));
}

#[test]
fn whenever_the_game_closes_the_call_keeps_the_rules() {
    for start in (0..7 * DAY).step_by(37 * MINUTE as usize) {
        for played in [MINUTE, HOUR, 7 * HOUR, 30 * HOUR] {
            for zone in [MOSCOW, -9 * HOUR - 30 * MINUTE, 12 * HOUR] {
                let opened = MONDAY + start;
                let closed = opened + played;
                let at = hour(opened, closed, zone);
                assert!(at >= closed + 8 * HOUR, "не сразу после игры");
                assert!(at <= closed + 2 * DAY, "и не через неделю");
                let (day, time) = ((at + zone).div_euclid(DAY), (at + zone).rem_euclid(DAY));
                let from = if (day + 3) % 7 >= 5 { 10 } else { 15 };
                assert!((from * HOUR..=19 * HOUR + 30 * MINUTE).contains(&time));
            }
        }
    }
}

fn deed(event: Event, key: &str) -> Deed {
    Deed {
        event,
        key: key.into(),
        who: "Буся",
        trips: 5,
    }
}

#[test]
fn a_deed_is_called_once_and_the_words_change() {
    let hungry = [
        deed(Event::Treats, "treats:1:2:5"),
        deed(Event::Bloom, "bloom:3:4:0"),
    ];
    let mut memory = Memory::default();
    assert_eq!(memory.plan(100, &hungry), None, "пока не включили — тишина");
    memory.switch(true);
    let (call, lead) = memory.plan(100, &hungry).unwrap();
    assert_eq!((call.at, call.event, call.text), (100, Event::Treats, 0));
    assert_eq!((call.keys.len(), lead), (2, &hungry[0]));

    // Вернулся раньше часа — о том же позовёт ещё раз, теми же словами.
    memory.settle(99);
    assert_eq!((&memory.plan, memory.told.len()), (&None, 0));
    assert_eq!(memory.plan(200, &hungry).unwrap().0.text, 0);
    // Прозвучало — об этих делах больше не зовёт, а новое скажет другими словами.
    memory.settle(200);
    assert_eq!(memory.told, ["treats:1:2:5", "bloom:3:4:0"]);
    assert_eq!(memory.plan(300, &hungry), None);
    let again = [hungry[0].clone(), deed(Event::Treats, "treats:1:2:9")];
    let texts: Vec<_> = (0..4)
        .map(|day| {
            let next = [deed(Event::Treats, &format!("treats:1:2:{}", 9 + day))];
            let deeds = if day == 0 { &again[..] } else { &next[..] };
            let (call, _) = memory.plan(300 + day, deeds).unwrap();
            assert_eq!(call.keys.len(), 1, "прежнее дело в счёт не идёт");
            let text = call.text;
            memory.settle(300 + day);
            text
        })
        .collect();
    assert_eq!(texts, [1, 2, 0, 1]);

    // Выключил — поставленное забыто, а о чём звали, помнит.
    memory
        .plan(400, &[deed(Event::Full, "full:1:2:3")])
        .unwrap();
    memory.switch(false);
    assert_eq!((&memory.plan, memory.is_asked), (&None, true));
    assert_eq!(memory.told.len(), 6);
}

#[test]
fn the_memory_survives_the_profile_and_does_not_grow_forever() {
    let mut memory = Memory::default();
    memory.switch(true);
    for day in 0..80 {
        let deeds = [deed(Event::Full, &format!("full:1:2:{day}"))];
        memory.plan(day, &deeds).unwrap();
        memory.settle(day);
    }
    assert_eq!((memory.told.len(), &*memory.told[0]), (64, "full:1:2:16"));
    memory
        .plan(500, &[deed(Event::Treats, "treats:7:8:9")])
        .unwrap();
    let mut config = ConfigFile::default();
    for (key, value) in memory.fields() {
        config.set(SECTION, key, value);
    }
    let config = ConfigFile::parse(config.text().as_bytes()).unwrap();
    assert_eq!(Memory::read(&config), memory);
    assert_eq!(Memory::read(&ConfigFile::default()), Memory::default());

    // Так память пишет версия на Godot.
    let godot = br#"[calls]
on=true
told=["bloom:3:4:0"]
last={"bloom": 2}
plan=[{"at": 900, "keys": ["full:1:2:3"], "kind": "full", "pick": 1, "text": "...", "title": "..."}]
asked=true
"#;
    let mut memory = Memory::read(&ConfigFile::parse(godot).unwrap());
    assert!(memory.is_on && memory.is_asked);
    memory.settle(900);
    assert_eq!(memory.told, ["bloom:3:4:0", "full:1:2:3"]);
    let next = [deed(Event::Bloom, "bloom:3:4:1")];
    assert_eq!(
        memory.plan(1000, &next).unwrap().0.text,
        0,
        "после третьего — первый"
    );
}

const HOME: Cell = Cell { x: 200, y: 12 };

fn at(right: i32) -> Cell {
    Cell {
        x: HOME.x + right,
        ..HOME
    }
}

/// Нора в небе, рядом кормушка с такими лакомствами и ящик.
fn yard(treats: &[Item]) -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for (kind, right) in [
        (Machine::WormBurrow, 0),
        (Machine::WormFeeder, 2),
        (Machine::RequestBox, -2),
    ] {
        world.build(kind, at(right)).unwrap();
    }
    for building in &mut world.buildings {
        match &mut building.work {
            Work::Burrow(home) => home.worm = Some(Worm::new(0)),
            Work::Feeder(feeder) => feeder.stock = treats.to_vec(),
            _ => {}
        }
    }
    world
}

/// Что случилось с червем, по карточке «С возвращением!».
fn outing(world: &mut GameWorld) -> (&'static str, i64) {
    let home = world.come_back(LONGEST, false).unwrap();
    let [worm] = home.farm.unwrap().worms[..] else {
        panic!("червь один")
    };
    (worm.name, worm.trips)
}

#[test]
fn the_call_says_what_the_card_will_say() {
    let mut world = yard(&[Item::APPLE; 5]);
    let file = world.save();
    let deeds = world.deeds_ahead();
    assert!(world.save() == file, "мир прожил отдых на копии");
    let [hungry] = &deeds[..] else {
        panic!("{deeds:?}")
    };
    assert_eq!(
        (hungry.event, hungry.who, hungry.trips),
        (Event::Treats, "Буся", 5)
    );
    assert_eq!(hungry.key, "treats:200:12:5");
    assert_eq!(outing(&mut world), ("Буся", 5));
    // Он уже стоит голодный: новых рейсов без лакомств не будет, и звать не о чем.
    assert_eq!(world.deeds_ahead(), []);

    let mut world = yard(&[Item::APPLE; 8]);
    let full = world.building_at(at(-2)).unwrap();
    let slots = &mut world.buildings[full].chest.as_mut().unwrap().slots;
    let free = slots.len() - 1;
    slots[..free].fill(Stack::new(Item::STONE, 99));
    slots[free] = Stack::new(Item::COAL, 90);
    let deeds = world.deeds_ahead();
    let (name, trips) = outing(&mut world);
    assert!(trips > 0 && trips < 8, "{trips}");
    let [full] = &deeds[..] else {
        panic!("{deeds:?}")
    };
    assert_eq!(
        (full.event, full.who, full.trips),
        (Event::Full, name, trips)
    );

    // Червь принёс, сколько просили, и отдыхает, как ему велели. А в пустом мире звать некому.
    let mut world = yard(&[Item::APPLE; 8]);
    let cell = at(-2);
    let op = RequestOp::Keep { cargo: 0, up: true };
    world.fulfil(Command::Request { cell, op });
    world.put_request(cell, Item::COAL, 2);
    assert_eq!(world.deeds_ahead(), []);
    assert_eq!(outing(&mut world), ("Буся", 2));
    assert_eq!(
        GameWorld::new(4242, Biome::Meadow, PLAYER).deeds_ahead(),
        []
    );
}

/// С этим миром уведомление проверяют на эмуляторе (client/android/smoke.py).
#[test]
fn the_world_for_the_emulator_has_one_deed_to_call_about() {
    let file = include_bytes!("../fixtures/worm.mgw");
    let world = GameWorld::open(save::decode(file).unwrap(), PLAYER).unwrap();
    let deeds = world.deeds_ahead();
    let [deed] = &deeds[..] else {
        panic!("{deeds:?}")
    };
    assert_eq!(
        (deed.event, deed.who, deed.trips),
        (Event::Treats, "Буся", 5)
    );
}

#[test]
fn a_guests_worm_is_his_own_business() {
    let mut world = yard(&[Item::APPLE; 5]);
    let home = world.building_at(at(0)).unwrap();
    let Work::Burrow(burrow) = &mut world.buildings[home].work else {
        panic!("это нора")
    };
    burrow.owner = Some(77);
    assert_eq!(world.deeds_ahead(), []);
}

#[test]
fn a_light_flower_calls_when_the_fuel_is_enough() {
    let floor = Cell { x: 100, y: 12 };
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in floor.x..=floor.x + 4 {
        world.set_tile(x, floor.y + 1, Tile::GRASS.0);
    }
    let lamp = Cell {
        x: floor.x + 4,
        ..floor
    };
    world.build(Machine::LightBud, floor).unwrap();
    world.build(Machine::Burner, lamp).unwrap();
    let lamp = world.building_at(lamp).unwrap();
    while world.beams.placed()[lamp].dir != 2 {
        world.turn(lamp).unwrap(); // Луч пойдёт влево, на росток.
    }
    for (coal, blooms) in [(4, false), (9, true)] {
        assert_eq!(world.feed(lamp, Stack::new(Item::COAL, coal)), coal);
        for _ in 0..6 {
            world.step();
        }
        let deeds = world.deeds_ahead();
        let keys: Vec<_> = deeds.iter().map(|deed| (deed.event, &*deed.key)).collect();
        let bloom = [(Event::Bloom, "bloom:100:12:0")];
        assert_eq!(keys, bloom[..usize::from(blooms)], "угля {coal}");
    }
}
