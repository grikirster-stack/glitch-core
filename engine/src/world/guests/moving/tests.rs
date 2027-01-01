use super::*;
use crate::{
    catalog::Tile,
    chat::Mode,
    godot::Dictionary,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        FairAct, Guest, GuestStory, Park, Player, WorldFile,
    },
    worldgen::Cell,
};
use alloc::vec;

const NOW: i64 = 1_900_000_000;
const HOUR: i64 = 3600;
const DAY: i64 = 86_400;
/// Номер профиля хозяйки, её подруги, которая у неё уже играла, и того, кого тут не видели.
const MURA: i64 = 7001;
const ANYA: i64 = 7002;
const BORIS: i64 = 7003;
const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
/// Двор хозяйки: у этих построек есть хозяин.
const YARD: [(i32, Kind); 9] = [
    (3, Kind::Chest),
    (5, Kind::RequestBox),
    (8, Kind::Pail),
    (10, Kind::Basket),
    (13, Kind::WormBurrow),
    (15, Kind::Stall),
    (18, Kind::Mail),
    (21, Kind::LightBud),
    (24, Kind::Statue),
];
/// А здесь помнят, и то не всегда, только кто поставил.
const MIRROR: i32 = 27;
const LEVER: i32 = 29;

fn at(right: i32) -> Cell {
    Cell {
        x: 100 + right,
        y: FLOOR - 1,
    }
}

fn found(world: &GameWorld, right: i32) -> usize {
    world.building_at(at(right)).unwrap()
}

fn owner(world: &GameWorld, right: i32) -> Option<i64> {
    world.owner(found(world, right))
}

fn enter(world: &mut GameWorld, uid: i64, nick: &str) {
    let mut guest = Guest::blank(uid, PLAYER);
    guest.sower.nick = nick.into();
    let who = world.join(guest);
    world.pass_turn(who);
}

/// Записать и открыть снова, как после перезапуска.
fn again(world: &mut GameWorld) -> GameWorld {
    world.share_turn();
    let file = decode(&encode(&world.save())).unwrap();
    let mut next = GameWorld::open(file, PLAYER).unwrap();
    next.unix = world.unix;
    next
}

/// Своя игра Муры за час до переезда: двор, добыча в рюкзаке, работник без места, пруд, груз в трюме и подруга Аня,
/// которая у неё гостила.
fn own() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.unix = NOW - HOUR;
    world.sower.nick = "Мура".into();
    for x in 60..=140 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::DIRT.0);
    }
    for (right, kind) in YARD
        .into_iter()
        .chain([(MIRROR, Kind::Mirror), (LEVER, Kind::Lever)])
    {
        world.build(kind, at(right)).unwrap();
    }
    let chest = found(&world, 3);
    let chest = world.buildings[chest].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(Item::COAL, 5);
    world.attend_fair(FairAct::Join).unwrap();
    world.household_mut(0).hearts = 7;
    world.open_to_friends(Mode::Text);
    enter(&mut world, ANYA, "Аня");
    world.hero.position = world.spawn.offset(96., 0.);
    world.bag.slots[7] = Stack::new(Item::SAND, 9);
    world.close_to_friends();
    world.bag.slots.fill(Stack::EMPTY);
    world.bag.slots[2] = Stack::new(Item::COPPER_ORE, 33);
    world.hero.position = world.spawn.offset(-160., -40.);
    world.hero.hp = 41.;
    let mut tree = world.save();
    let game = tree.get_mut("game").unwrap();
    let queue = Variant::from_iter([Variant::from_iter([3_i64, 5])]);
    let queues = Dictionary(vec![(0.into(), queue)]);
    game.set("workers_waiting", Variant::Dictionary(queues));
    game.set("volcano_seen", Variant::from_iter([0_i64, ANYA]));
    let cargo = Variant::from_iter([Variant::from_iter([i64::from(Item::PLANKS.0), 6])]);
    let hold = Variant::from_iter([0.into(), cargo]);
    let voyage = tree.get_mut("voyage").unwrap();
    voyage.set("holds", Variant::from_iter([hold]));
    let file = decode(&encode(&tree)).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    let pond = &mut world.waters.list[0];
    (pond.owner, pond.lake) = (Some(0), None);
    world.unix = NOW - HOUR;
    world
}

/// Она же на сервере, и хозяйка ещё не входила.
fn moved() -> GameWorld {
    let mut world = again(&mut own());
    world.waters.list[0].owner = Some(0);
    world.unix = NOW;
    assert!(world.await_settler(NOW - HOUR));
    world.open_to_guests(Mode::Text);
    world
}

/// Строки карточки «С возвращением!».
fn card(world: &GameWorld) -> Vec<String> {
    match world.guest_story() {
        Some(GuestStory::Return(welcome)) => {
            let lines = welcome.farm.into_iter().chain(welcome.world);
            lines.map(|line| line.words).collect()
        }
        _ => Vec::new(),
    }
}

/// Все номера хозяев, какие есть в файле мира.
fn owners(file: &Variant) -> Vec<i64> {
    let mut found = Vec::new();
    let rows = |key: &str| file.get("game").and_then(|game| game.get(key));
    for key in ["farm", "workers_waiting"] {
        let rows = rows(key).and_then(Variant::as_dictionary).unwrap();
        found.extend(rows.0.iter().filter_map(|(uid, _)| uid.as_int()));
    }
    let fair = rows("neighbor_fair").and_then(|fair| fair.get("members"));
    let members = fair.and_then(Variant::as_dictionary).unwrap();
    found.extend(members.0.iter().filter_map(|(uid, _)| uid.as_int()));
    let marks = [
        file.list("machines"),
        file.get("game").unwrap().list("waters"),
    ];
    for thing in marks.into_iter().flatten() {
        for key in ["owner_uid", "owner", "by"] {
            found.extend(thing.get(key).and_then(Variant::as_int));
        }
    }
    let holds = file.get("voyage").unwrap().list("holds").iter();
    found.extend(holds.filter_map(|row| row.as_array()?.first()?.as_int()));
    found.retain(|&uid| uid >= 0 && !crate::world::is_fair_neighbor(uid));
    found.sort_unstable();
    found.dedup();
    found
}

#[test]
fn the_first_one_the_world_does_not_know_is_its_owner() {
    let mut world = moved();
    // Подруга вошла раньше хозяйки: рюкзак у неё свой, а чужой двор остаётся чужим.
    enter(&mut world, ANYA, "Аня");
    assert_eq!(world.bag.slots[7], Stack::new(Item::SAND, 9));
    assert!(world.awaits_settler() && card(&world).len() < 2);
    let (chest, mirror) = (found(&world, 3), found(&world, MIRROR));
    assert!(world.is_foreign_chest(chest) && world.has_signs(chest));
    assert_eq!(world.nick_by(AWAITED), "Мура");
    assert_eq!(world.barred_by(mirror), Some(AWAITED));
    // Рычаг бывает и от самого мира: чей он, неизвестно.
    assert_eq!(world.barred_by(found(&world, LEVER)), None);
    // Проба только смотрит, пускает ли мир.
    enter(&mut world, PROBE, "Проба");
    assert!(world.has_only_kit() && world.awaits_settler());
    world.part(PROBE);

    world.share_turn();
    let mut twin = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    for world in [&mut world, &mut twin] {
        enter(world, MURA, "Мурка");
        world.share_turn();
    }
    assert!(world.snapshot() == twin.snapshot(), "у гостей всё то же");
    world.pass_turn(world.seat_of(MURA).unwrap());
    assert_eq!(world.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    assert_eq!(world.hero.position, world.spawn.offset(-160., -40.));
    assert_eq!((world.hero.hp, world.uid), (41., MURA));
    for (right, kind) in YARD {
        let i = found(&world, right);
        assert_eq!(world.owner(i), Some(MURA), "{kind:?}");
        assert_eq!(world.barred_by(i), None, "{kind:?}");
    }
    assert_eq!(world.barred_by(mirror), None);
    assert!(!world.is_foreign_chest(chest));
    assert_eq!(world.buildings[found(&world, 8)].owner_nick(), "Мурка");
    assert_eq!(world.household(MURA).unwrap().hearts, 7);
    assert_eq!(world.crew.waiting_for(MURA), 1);
    assert!(world.my_yard().is_some());
    assert_eq!(world.voyage.hold_of(MURA), [Stack::new(Item::PLANKS, 6)]);
    assert_eq!(world.waters.list[0].owner, Some(MURA));
    let words = "Твой мир переехал на сервер: рюкзак и хозяйство ждали тебя здесь.";
    assert_eq!(card(&world)[0], words);
    assert!(!world.awaits_settler());
    assert_eq!(world.settler_nick(), "Мурка");

    // Второй новичок — просто новичок, и ничего нулевого в файле не осталось.
    enter(&mut world, BORIS, "Борис");
    assert!(world.has_only_kit() && card(&world).is_empty());
    let mut world = again(&mut world);
    assert_eq!(owners(&world.save()), [MURA]);
    world.open_to_guests(Mode::Text);
    world.unix += DAY;
    enter(&mut world, MURA, "Мурка");
    assert_eq!(world.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    assert!(card(&world).iter().all(|line| line != words));
}

#[test]
fn a_restart_keeps_waiting_and_a_second_move_changes_nothing() {
    let mut world = again(&mut moved());
    assert!(world.awaits_settler());
    let before = world.save();
    // Файл с одного сервера взяли на другой, а хозяйка так и не вошла.
    assert!(world.await_settler(NOW));
    assert_eq!(world.save(), before);
    world.open_to_guests(Mode::Text);
    enter(&mut world, MURA, "Мурка");
    assert_eq!(world.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    let mut world = again(&mut world);
    assert!(!world.await_settler(NOW), "она уже вошла");
}

#[test]
fn a_world_where_nobody_left_anything_waits_for_nobody() {
    let mut fresh = GameWorld::new(4242, Biome::Meadow, PLAYER);
    assert!(!fresh.await_settler(NOW), "рюкзак пуст");
    fresh.give_kit();
    fresh.hero.position = fresh.spawn.offset(500., 0.);
    assert!(!fresh.await_settler(NOW), "в рюкзаке только набор");
    assert_eq!(fresh.rest.get(HOST), None);
    let free = fresh.bag.slots.iter().position(Stack::is_empty).unwrap();
    fresh.bag.slots[free] = Stack::new(Item::IRON_ORE, 1);
    assert!(fresh.await_settler(NOW));
    fresh.open_to_guests(Mode::Text);
    enter(&mut fresh, MURA, "Мура");
    assert_eq!(fresh.bag.count_of(Item::IRON_ORE), 1);
    assert_eq!(
        card(&fresh),
        ["Твой мир переехал на сервер: рюкзак ждал тебя здесь."]
    );
}

/// Сторож серверного мира — не хозяин, что бы ни лежало у него в рюкзаке.
#[test]
fn a_world_born_on_a_server_has_no_owner_to_wait_for() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.bag.slots[0] = Stack::new(Item::SAND, 9);
    world.unix = NOW;
    world.open_to_guests(Mode::Text);
    enter(&mut world, ANYA, "Аня");
    world.build(Kind::Chest, at(3)).ok();
    let mut world = again(&mut world);
    assert!(!world.await_settler(NOW));
    world.open_to_guests(Mode::Text);
    enter(&mut world, BORIS, "Борис");
    assert!(world.has_only_kit());
}

/// Файл лежал год, и это не её вина. А вот сто дней на сервере без хозяйки — уже срок: двор станет общим, рюкзак
/// подождёт.
#[test]
fn the_term_of_the_yard_starts_with_the_move() {
    let mut world = again(&mut own());
    world.unix = NOW;
    assert!(world.await_settler(NOW - 365 * DAY));
    world.open_to_guests(Mode::Text);
    world.sweep_farms();
    assert_eq!(world.take_freed(), []);
    assert_eq!(owner(&world, 3), Some(AWAITED));
    world.unix = NOW + 101 * DAY;
    world.sweep_farms();
    let freed = world.take_freed();
    assert!(freed.len() == 1 && freed[0].0 == "Мура", "{freed:?}");
    enter(&mut world, MURA, "Мурка");
    assert_eq!(owner(&world, 3), None);
    assert_eq!(world.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    let card = card(&world);
    assert!(card[0].contains("рюкзак ждал") && card[1].contains("стало общим"));
}

/// Остальные края игры лежат в том же файле, и двор там — тоже её.
#[test]
fn every_land_of_the_game_goes_to_the_same_owner() {
    let land = encode(&again(&mut own()).save());
    let mut home = moved();
    home.join_universe();
    let open = |home: &GameWorld| {
        let file = decode(&land).unwrap().data;
        let mut snow = GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();
        snow.follow_settler(&home.settler());
        snow.open_to_guests(Mode::Text);
        snow
    };
    let mut early = open(&home);
    assert_eq!(owner(&early, 3), Some(AWAITED));
    assert!(early.has_signs(found(&early, 3)));
    enter(&mut home, MURA, "Мурка");
    home.share_turn();
    let mut common = early.common();
    common.absorb(&home.common());
    assert!(early.common().lacks(&common));
    early.share_common(&common);
    let mut late = open(&home);
    for land in [&mut early, &mut late] {
        for (right, kind) in YARD {
            assert_eq!(owner(land, right), Some(MURA), "{kind:?}");
        }
        // Рюкзак у неё один.
        enter(land, BORIS, "Борис");
        assert!(land.has_only_kit());
        assert!(!land.common().lacks(&common));
    }
}

#[test]
fn a_world_comes_home_with_everything_its_owner_got() {
    let mut world = moved();
    enter(&mut world, MURA, "Мурка");
    world.bag.slots[3] = Stack::new(Item::IRON_ORE, 4);
    world.build(Kind::Chest, at(6)).unwrap();
    world.part(MURA);
    enter(&mut world, BORIS, "Борис");
    world.build(Kind::Chest, at(-3)).unwrap();
    world.hero.position = world.spawn.offset(96., 0.);
    let file = again(&mut world).save();
    let open = || GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();

    // Файл открыл Борис: он тут начинает заново, а двор Муры остаётся за ней.
    let mut foreign = open();
    assert!(!foreign.settle_home(BORIS), "мир не его");
    assert_eq!((foreign.uid, owner(&foreign, 6)), (0, Some(MURA)));
    assert_eq!(foreign.bag.count_of(Item::COPPER_ORE), 0);
    let mut expected = open();
    expected.set_settler(0, "");
    assert_eq!(foreign.save(), expected.save());
    // Построил своё и сам повёз мир на сервер: там ждут его, а Мура придёт за своим.
    foreign.build(Kind::Chest, at(7)).unwrap();
    let mut foreign = again(&mut foreign);
    assert!(foreign.await_settler(NOW));
    foreign.open_to_guests(Mode::Text);
    enter(&mut foreign, MURA, "Мурка");
    assert_eq!(foreign.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    assert!(foreign.keeps_settler());
    enter(&mut foreign, 7004, "Гриша");
    assert_eq!(owner(&foreign, 7), Some(7004));

    let mut own = open();
    assert!(own.settle_home(MURA));
    assert_eq!(own.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    assert_eq!(own.bag.slots[3], Stack::new(Item::IRON_ORE, 4));
    assert_eq!((own.uid, owner(&own, 6)), (0, Some(0)));
    assert_eq!(owner(&own, -3), Some(BORIS));
    assert_eq!(own.household(0).unwrap().hearts, 7);
    assert!(own.my_yard().is_some());
    let mut own = again(&mut own);
    assert_eq!(owners(&own.save()), [0, BORIS]);
    assert!(!own.settle_home(MURA), "она уже дома");
    // И снова на сервер.
    assert!(own.await_settler(NOW));
    own.open_to_guests(Mode::Text);
    enter(&mut own, MURA, "Мурка");
    assert_eq!(own.bag.slots[3], Stack::new(Item::IRON_ORE, 4));
    assert_eq!(owner(&own, 6), Some(MURA));
}

/// На сервере со всеми краями хозяйка улетела в Снег и вышла там, а файл забрали домой. Рюкзак лежал в Снегу — и второго
/// там не осталось.
#[test]
fn a_cat_who_stayed_in_another_land_comes_home_too() {
    let mut home = moved();
    home.join_universe();
    enter(&mut home, MURA, "Мурка");
    let mut snow = home.open_land(Biome::Snow, None).unwrap();
    enter(&mut snow, MURA, "Мурка");
    snow.bag.slots.fill(Stack::EMPTY);
    snow.bag.slots[4] = Stack::new(Item::SAND, 7);
    snow.hero.position = snow.spawn.offset(96., 0.);
    snow.part(MURA);
    home.part(MURA);
    home.forget_twin(MURA, Biome::Snow.into());
    let mut file = home.save();
    let park = Park {
        id: Biome::Snow.id().into(),
        file: encode(&snow.save()),
        left: NOW,
    };
    Park::stow([park], &mut file);

    let mut own = GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();
    assert!(own.settle_home(MURA));
    assert_eq!(own.bag.slots[4], Stack::new(Item::SAND, 7));
    assert_eq!(own.bag.count_of(Item::COPPER_ORE), 0);
    assert_eq!((own.uid, owner(&own, 3)), (0, Some(0)));
    let away = own.hero.position.distance_to(own.spawn);
    assert!(away < 32., "она у лагеря, а не на том же месте чужого края");
    assert_eq!(own.waiting_cats(), [ANYA]);
    let parks = own.take_parks();
    let snow = GameWorld::open(decode(&parks[0].file).unwrap(), PLAYER);
    assert_eq!(snow.unwrap().waiting_cats(), []);
}

/// Хозяйка не вошла, а мир забрали домой.
#[test]
fn a_world_nobody_entered_comes_home_as_it_was() {
    let mut world = again(&mut moved());
    assert!(world.settle_home(MURA));
    assert_eq!(world.bag.slots[2], Stack::new(Item::COPPER_ORE, 33));
    assert_eq!(world.hero.position, world.spawn.offset(-160., -40.));
    assert_eq!(owners(&world.save()), [0]);
    assert!(world.pick_up(found(&world, 5)).is_ok());
}

/// Что сосед мира числил за хозяйкой, он ей и отдаст.
#[test]
fn the_neighbour_owes_the_same_cat() {
    let text = include_str!("../../../../../worlds/rubber_forest.json").replace("\r\n", "\n");
    let fresh = WorldFile::read(&text).unwrap().found(7, PLAYER).save();
    let count = |uid: i64, count: i64| {
        let goods = Dictionary(vec![(Item::COAL.0.into(), count.into())]);
        (uid.into(), Variant::Dictionary(goods))
    };
    let owes = |rows: [(Variant, Variant); 2]| {
        let mut owes = Variant::Nil;
        owes.set("back", Variant::Dictionary(Dictionary(rows.into())));
        owes
    };
    // И Аня ему одолжила: её счёт — её.
    let mut tree = fresh.clone();
    let Some(Variant::Array(machines)) = tree.get_mut("machines") else {
        panic!("построек нет");
    };
    let is_post = |machine: &Variant| machine.text("kind", "") == "KeeperPost";
    let post = machines.iter().position(is_post).unwrap();
    machines[post].set("owes", owes([count(0, 6), count(ANYA, 2)]));
    let mut world = GameWorld::open(decode(&encode(&tree)).unwrap(), PLAYER).unwrap();
    world.make_over(0, MURA, "");
    let saved = world.save();
    let post = saved
        .list("machines")
        .iter()
        .find(|machine| is_post(machine));
    let rows = post.unwrap().get("owes").unwrap().get("back").unwrap();
    let mut rows = rows.as_dictionary().unwrap().0.clone();
    rows.sort_by_key(|(uid, _)| uid.as_int());
    assert_eq!(rows, [count(MURA, 6), count(ANYA, 2)]);
    // Что стоит без подписи в готовом мире, поставил его автор.
    assert!(world.buildings.iter().all(|building| building.builder == 0));
}
