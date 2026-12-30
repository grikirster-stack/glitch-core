//! Сроки, отказы и записи — те же, что в сценарии `farm_lapse` игры на Godot.
use super::*;
use crate::{
    body::center,
    catalog::{Machine, Tile},
    chat::Mode,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Chest, Denial, Guest, GuestStory, Loot, Player, Sign, Welcome, Worm,
    },
};
use alloc::vec;

const NOW: i64 = 1_900_000_000;
const ANYA: i64 = 7001;
const BORIS: i64 = 7002;
const VERA: i64 = 7003;
const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
/// Хозяйство Ани: у каждой постройки есть хозяин.
const FARM: [(i32, Machine); 10] = [
    (3, Machine::Chest),
    (4, Machine::Chest),
    (5, Machine::RequestBox),
    (6, Machine::OrderBox),
    (8, Machine::Pail),
    (10, Machine::Basket),
    (13, Machine::WormBurrow),
    (15, Machine::Stall),
    (18, Machine::Mail),
    (21, Machine::LightBud),
];

fn at(right: i32) -> Cell {
    Cell {
        x: 100 + right,
        y: FLOOR - 1,
    }
}

/// Мир на сервере с чистой площадкой.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in 60..=140 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::DIRT.0);
    }
    world.unix = NOW;
    world.open_to_guests(Mode::Text);
    world
}

/// Котик вошёл, и ход у него.
fn enter(world: &mut GameWorld, uid: i64, nick: &str) {
    let mut guest = Guest::blank(uid, PLAYER);
    guest.sower.nick = nick.into();
    let who = world.join(guest);
    world.pass_turn(who);
    // Кто не сходил с места, того мир не помнит.
    world.hero.position = world.spawn.offset(96., 0.);
}

fn build(world: &mut GameWorld, right: i32, kind: Machine) -> usize {
    world.build(kind, at(right)).unwrap();
    world.building_at(at(right)).unwrap()
}

fn chest(world: &mut GameWorld, right: i32) -> &mut Chest {
    let i = world.building_at(at(right)).unwrap();
    world.buildings[i].chest.as_mut().unwrap()
}

/// Сундук под замком, и в нём столько вещей.
fn stock(world: &mut GameWorld, right: i32, item: Item, count: u32) {
    build(world, right, Machine::Chest);
    let chest = chest(world, right);
    chest.slots[0] = Stack::new(item, count);
    chest.padlock = Padlock::On([Sign::Fish; 3]);
}

fn owner(world: &GameWorld, right: i32) -> Option<i64> {
    world.owner(world.building_at(at(right)).unwrap())
}

/// Проверить сроки в этот день. Чьи хозяйства стали общими.
fn sweep(world: &mut GameWorld, day: i64) -> Vec<(String, i64)> {
    world.unix = NOW + day * DAY;
    world.sweep_farms();
    world.take_freed()
}

/// Аня построила хозяйство, Вера поставила сундук, и обе ушли. В мире Борис со своим сундуком.
fn farm() -> GameWorld {
    let mut world = yard();
    enter(&mut world, ANYA, "Аня");
    stock(&mut world, 3, Item::COAL, 5);
    for &(right, kind) in &FARM[1..] {
        build(&mut world, right, kind);
    }
    build(&mut world, 12, Machine::WormFeeder);
    chest(&mut world, 5).slots[0] = Stack::new(Item::STONE, 4);
    let (place, words) = world.hire(center((110, FLOOR - 1)));
    place.expect(&words);
    for building in &mut world.buildings {
        match &mut building.work {
            Work::Pail(pail) => pail.fish = 6,
            Work::Burrow(home) => home.worm = Some(Worm::new(0)),
            _ => (),
        }
    }
    world.part(ANYA);
    enter(&mut world, VERA, "Вера");
    stock(&mut world, 24, Item::IRON_ORE, 7);
    world.part(VERA);
    enter(&mut world, BORIS, "Борис");
    stock(&mut world, 26, Item::SAND, 2);
    world
}

#[test]
fn a_farm_without_its_cat_is_everyones_on_the_hundred_and_first_day() {
    let mut world = farm();
    for (right, _) in FARM {
        assert_eq!(owner(&world, right), Some(ANYA), "{right}");
    }
    for day in [99, 100] {
        assert_eq!(sweep(&mut world, day), []);
        assert_eq!(owner(&world, 3), Some(ANYA));
        assert!(world.is_foreign_chest(world.building_at(at(3)).unwrap()));
    }
    let empty = world.building_at(at(4)).unwrap();
    assert_eq!(world.pick_up(empty).unwrap_err(), Denial::Barred(ANYA));

    // Вера заходила на пятидесятый день, и её срок пошёл заново.
    world.unix = NOW + 50 * DAY;
    enter(&mut world, VERA, "Вера");
    world.part(VERA);
    world.pass_turn(0);
    assert_eq!(sweep(&mut world, 101), [("Аня".into(), 10)]);
    for (right, _) in FARM {
        assert_eq!(owner(&world, right), None, "{right}");
    }
    assert_eq!(owner(&world, 24), Some(VERA));
    assert_eq!(owner(&world, 26), Some(BORIS));
    assert_eq!(world.take_untold(), [(ANYA, "Аня".into())]);
    let (_, page) = world.chronicle.pages("", true).next().unwrap();
    let written = "Хозяйство котика Аня стало общим — построек: 10";
    assert!(page.iter().any(|line| line.contains(written)), "{page:?}");

    // Вещи на месте, замка нет, работник ждёт хозяйку, а червь ушёл.
    let coal = chest(&mut world, 3);
    assert_eq!(coal.slots[0], Stack::new(Item::COAL, 5));
    assert_eq!(coal.padlock, Padlock::Off);
    assert!(!world.is_foreign_chest(world.building_at(at(3)).unwrap()));
    assert_eq!(chest(&mut world, 5).slots[0], Stack::new(Item::STONE, 4));
    assert_eq!(world.crew.waiting_for(ANYA), 1);
    for building in &world.buildings {
        match &building.work {
            Work::Place(place) => assert!(place.worker.is_none() && place.nick.is_empty()),
            Work::Burrow(home) => assert!(home.worm.is_none() && home.nick.is_empty()),
            Work::Pail(pail) => assert_eq!((pail.fish, &*pail.nick), (6, "")),
            _ => (),
        }
    }
    for (right, _) in FARM {
        let i = world.building_at(at(right)).unwrap();
        assert_eq!(world.can_take(i), ![3, 5].contains(&right), "{right}");
    }
    world.purse.fish = Some(0);
    let pail = world.building_at(at(8)).unwrap();
    assert!(world.pick_up(pail).is_ok());
    assert_eq!(
        world.purse.fish,
        Some(6),
        "рыбки — тому, кто снял ничью копилку"
    );
    // Второй раз о том же не говорим, а срок Веры — от её последнего ухода.
    for day in [101, 149, 150] {
        assert_eq!(sweep(&mut world, day), []);
    }
    assert_eq!(owner(&world, 24), Some(VERA));
    assert_eq!(sweep(&mut world, 151), [("Вера".into(), 1)]);
}

#[test]
fn a_cat_who_came_too_late_reads_about_it_once() {
    let mut world = farm();
    // Пустой мир спал, и проверить сроки было некому: его разбудила сама хозяйка.
    world.part(BORIS);
    world.unix = NOW + 151 * DAY;
    enter(&mut world, ANYA, "Аня");
    let freed = [("Аня", 10), ("Борис", 1), ("Вера", 1)];
    assert_eq!(
        world.take_freed(),
        freed.map(|(who, count)| (who.into(), count))
    );
    let Some(GuestStory::Return(Welcome { seconds, farm, .. })) = world.guest_story() else {
        panic!("{:?}", world.guest_story());
    };
    assert_eq!(seconds, 151 * DAY);
    let words: Vec<&str> = farm.iter().map(|line| &*line.words).collect();
    assert_eq!(
        words,
        [
            "Тебя не было больше 100 дней — твоё хозяйство стало общим: его могли разобрать другие котики.",
            "Герой и рюкзак — на месте. Построишь новое — оно снова будет твоим.",
            "Котики-работники тебя ждут: поставь рабочее место — придут. Их: 1.",
        ]
    );

    // Новое — снова её, и её работник пришёл сам.
    let basket = build(&mut world, 30, Machine::Basket);
    assert_eq!(world.owner(basket), Some(ANYA));
    let Work::Place(place) = &world.buildings[basket].work else {
        panic!("не рабочее место");
    };
    assert!(place.worker.is_some());
    assert_eq!(world.crew.waiting_for(ANYA), 0);
    world.part(ANYA);
    world.unix += 2 * DAY;
    enter(&mut world, ANYA, "Аня");
    let Some(GuestStory::Return(again)) = world.guest_story() else {
        panic!("{:?}", world.guest_story());
    };
    assert_eq!((again.seconds, again.farm), (2 * DAY, Vec::new()));
}

#[test]
fn a_visit_in_time_starts_the_term_again() {
    let mut world = farm();
    world.unix = NOW + 60 * DAY;
    enter(&mut world, ANYA, "Аня");
    assert_eq!(owner(&world, 3), Some(ANYA));
    world.part(ANYA);
    world.pass_turn(0);
    assert_eq!(sweep(&mut world, 100), []);
    assert_eq!(sweep(&mut world, 160), [("Вера".into(), 1)]);
    assert_eq!(sweep(&mut world, 161), [("Аня".into(), 10)]);
}

/// Файл старше сроков: они идут с ухода, а о ком мир ничего не знает — с этой минуты.
#[test]
fn nobody_loses_a_farm_in_hindsight() {
    let mut world = farm();
    chest(&mut world, 24).owner = Some(7020);
    world.unix = NOW + 20 * DAY;
    world.part(BORIS);
    world.owners.lapse = Lapse::default();
    world.unix = NOW + 110 * DAY;
    world.adopt_owners();
    let seen = [(ANYA, NOW), (BORIS, NOW + 20 * DAY), (7020, world.unix)];
    assert_eq!(world.owners.lapse.seen, BTreeMap::from(seen));
    // Мир без хозяина по-прежнему ничей: в реестр он не попал.
    let mut home = GameWorld::new(4242, Biome::Meadow, PLAYER);
    home.unix = NOW + 9000 * DAY;
    home.sweep_farms();
    assert!(home.owners.lapse.seen.is_empty() && home.save_owners().is_none());
}

#[test]
fn a_server_that_was_off_does_not_count_the_days_against_anyone() {
    let mut world = farm();
    // Сервер жил шестьдесят дней, а потом пятьдесят стоял.
    world.unix = NOW + 110 * DAY;
    assert!(world.excuse_absence(50 * DAY));
    assert!(!world.excuse_absence(DOWN - 1), "короткий перезапуск");
    assert_eq!(world.owners.lapse.seen[&ANYA], NOW + 50 * DAY);
    assert_eq!(sweep(&mut world, 150), []);
    let freed = [("Аня".into(), 10), ("Вера".into(), 1)];
    assert_eq!(sweep(&mut world, 151), freed);
    // Часы ушли назад: в будущем никого не видели.
    world.excuse_absence(999 * DAY);
    assert_eq!(world.owners.lapse.seen[&BORIS], world.unix);
}

#[test]
fn the_server_sets_the_term_and_zero_means_never() {
    let mut world = farm();
    world.set_farm_lapse(30);
    assert_eq!(sweep(&mut world, 30), []);
    world.set_farm_lapse(0);
    assert_eq!(sweep(&mut world, 3000), []);
    let i = world.building_at(at(3)).unwrap();
    assert!(world.is_foreign_chest(i) && world.lapse_hint(i).is_none());
    world.set_farm_lapse(99_999);
    assert_eq!(world.owners.lapse.days, 3650);
    world.set_farm_lapse(30);
    let freed = [("Аня".into(), 10), ("Вера".into(), 1)];
    assert_eq!(sweep(&mut world, 31), freed);
}

#[test]
fn the_term_and_its_news_survive_a_restart() {
    let mut world = farm();
    sweep(&mut world, 101);
    world.share_turn();
    let file = decode(&encode(&world.save())).unwrap().data;
    let saved = file.get("lapse").unwrap();
    assert_eq!(saved.int("v", 0), 1);
    let (uid, note) = rows(saved, "freed").next().unwrap();
    let numbers = ["at", "seen", "n"].map(|key| note.int(key, 0));
    assert_eq!((uid, numbers), (ANYA, [NOW + 101 * DAY, NOW, 10]));

    let read = Owners::read(Some(saved));
    let Lapse {
        seen, freed, cells, ..
    } = &world.owners.lapse;
    assert_eq!((&read.lapse.freed, &read.lapse.cells), (freed, cells));
    assert_eq!(cells.len(), 11, "десять построек Ани и сундук Веры");
    // Борис играл, когда мир записали: его видели в эту минуту.
    let mut seen = seen.clone();
    seen.insert(BORIS, world.unix);
    assert_eq!(read.lapse.seen, seen);

    // Испорченные строки — мимо.
    let junk = |uid: Variant, value: Variant| Variant::Dictionary(Dictionary(vec![(uid, value)]));
    let mut broken = Variant::Nil;
    broken.set("seen", junk((-5).into(), NOW.into()));
    broken.set("freed", junk(ANYA.into(), Variant::Nil));
    broken.set("cells", vec![-1, (WIDTH * HEIGHT) as i32, 7]);
    let read = Owners::read(Some(&broken)).lapse;
    assert!(read.seen.is_empty());
    assert_eq!(read.cells, [Cell { x: 7, y: 0 }]);
}

#[test]
fn the_last_days_of_the_term_are_counted_in_words() {
    let mut world = farm();
    let i = world.building_at(at(3)).unwrap();
    for (day, seconds, words) in [
        (50, 0, None),
        (90, 0, None),
        (90, 1, Some("через 9 дней станет общим")),
        (97, 0, Some("через 3 дня станет общим")),
        (99, 0, Some("через 1 день станет общим")),
        (99, DAY - 1, Some("через 1 день станет общим")),
        (100, 0, None),
    ] {
        world.unix = NOW + day * DAY + seconds;
        assert_eq!(world.lapse_hint(i).as_deref(), words, "{day}");
    }
    world.unix = NOW + 97 * DAY;
    assert_eq!(
        world.settings_words(ANYA),
        "Это ящик котика Аня, а его сейчас нет в мире: настройки менять нельзя. Через 3 дня он станет общим."
    );
    assert_eq!(
        world.barred_words(ANYA),
        "Это постройка котика Аня: забрать её может только он. Через 3 дня она станет общей."
    );
    // Хозяин тут — про срок ни слова.
    enter(&mut world, ANYA, "Аня");
    world.pass_turn(0);
    assert_eq!(world.lapse_hint(i), None);
    assert_eq!(
        world.barred_words(ANYA),
        "Это постройка котика Аня: забрать её может только он."
    );
}

/// Вещь ждала хозяина на земле. Его срок вышел — берёт любой; а друг хозяйства берёт и раньше.
#[test]
fn things_that_waited_for_the_owner_are_anyones_too() {
    let mut world = farm();
    let mut thing = Loot::read(&Variant::Nil);
    thing.kept_for = ANYA;
    world.loot.push(thing);
    assert_eq!(world.loot_owners(ANYA, true), Some(vec![ANYA]));
    world.owners.friends = vec![(ANYA, vec![BORIS])];
    assert_eq!(world.loot_owners(ANYA, true), Some(vec![ANYA, BORIS]));
    // Мешок погибшего ждёт только его самого.
    assert_eq!(world.loot_owners(ANYA, false), Some(vec![ANYA]));
    world.unix = NOW + 101 * DAY;
    assert_eq!(world.loot_owners(ANYA, true), None);
    let lying = world.drops.list.len();
    sweep(&mut world, 101);
    assert!(world.loot.is_empty());
    assert_eq!(world.drops.list.len(), lying + 1);
}
