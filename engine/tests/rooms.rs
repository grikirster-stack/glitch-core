//! В гостях глазами игрока: лавки, новости рассвета, лесенка, секретики и запись мира. Полная сверка с
//! Godot — examples/verify_rooms.rs, рисунки комнат — examples/verify_interior.rs.
use mur_glitch_core::{
    catalog::{balance::NIGHT_END, Item},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    room::{Fixture, Shop, Thing},
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Input, Player, Purse, STEP,
    },
    worldgen::house::Kind,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Котик у двери первого такого дома, в кошельке у него `fish` рыбок.
fn at_door(biome: Biome, kind: Kind, fish: i64) -> GameWorld {
    let mut world = GameWorld::new(31337, biome, PLAYER);
    let purse = Purse {
        fish: Some(fish),
        ..Purse::default()
    };
    world.take_purse(purse, 77);
    step_to(&mut world, kind);
    world
}

fn step_to(world: &mut GameWorld, kind: Kind) {
    let mut houses = world.land.houses.iter();
    let lot = houses.find(|lot| lot.house.kind == kind).unwrap();
    let door = f64::from(lot.cell.x * 16) + lot.house.door + 11.;
    world.hero.position = Vec2::new(door, f64::from(lot.cell.y * 16 - 12));
    live(world, 0.1);
}

/// Прожить столько секунд. Ответ — что за это время сказала игра.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    said
}

/// Нажать E.
fn touch(world: &mut GameWorld) -> Vec<String> {
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    let mut said = std::mem::take(&mut world.said);
    said.append(&mut live(world, 0.05));
    said
}

fn approach(world: &mut GameWorld, kind: Fixture) {
    let room = world.room().unwrap();
    let thing = room.things.iter().find(|thing| thing.kind == kind);
    world.hero.position = room.corner + room.middle(thing.unwrap());
    live(world, 0.05);
}

#[test]
fn a_shop_sells_the_ware_of_the_day() {
    let mut world = at_door(Biome::Meadow, Kind::Scout, 5);
    let door = "[E] — в гости: Уголёк-разведчик, у него лавка";
    assert_eq!(world.door_words(), door);
    touch(&mut world);
    approach(&mut world, Fixture::Counter(Shop::Home));
    let ball = "баскетбольный мяч за 3 рыбки";
    assert_eq!(world.room_words(), Some(format!("[E] — купить: {ball}")));
    assert_eq!(touch(&mut world), [format!("Куплено: {ball}")]);
    assert_eq!(world.bag.count_of(Item::BASKETBALL), 1);
    assert_eq!(world.purse.fish, Some(2));

    let poor =
        "Не хватает рыбок: нужно 3, а у тебя 2. Рыбки дают котики за задания, рыбалка и рассветы";
    assert_eq!(touch(&mut world), [poor]);
    assert_eq!(world.purse.fish, Some(2));

    // Покупка, которой нет места, ждёт на улице.
    world.purse.fish = Some(3);
    world.bag.slots.fill(Stack::new(Item::STONE, 99));
    let full = "Рюкзак полон: покупка лежит за дверью лавки";
    assert_eq!(touch(&mut world), [format!("Куплено: {ball}"), full.into()]);
    let ball = world
        .drops
        .list
        .iter()
        .find(|drop| drop.stack.item == Item::BASKETBALL);
    let gap = ball.unwrap().position.x() - world.hero.position.x();
    assert!(gap.abs() < 200.);
    assert_eq!(world.purse.fish, Some(0));
}

#[test]
fn dawn_calls_to_the_shops() {
    /// Что скажут о лавках на рассвете дня `day`.
    fn news(world: &mut GameWorld, day: i64) -> Vec<String> {
        world.clock.day = day - 1;
        world.clock.time = NIGHT_END - 1e-4;
        let said = live(world, 0.5);
        assert_eq!(world.clock.day, day);
        let shops = said.into_iter();
        let shops = shops.filter(|words| words.contains("Лавка") || words.contains("редкость"));
        shops.collect()
    }
    let mut home = at_door(Biome::Meadow, Kind::Elder, 0);
    // За рассвет дают три рыбки, как раз на мяч. На маяк их не хватит, и о нём молчат.
    let ball = "Лавка в Мурграде: сегодня баскетбольный мяч за 3 рыбки. Хозяин — Уголёк-разведчик.";
    assert_eq!(news(&mut home, 8), [ball]);
    assert!(news(&mut home, 14).is_empty());

    let mut city = at_door(Biome::City, Kind::Bakery, 0);
    let rare = "Сегодня в лавке игрушек редкость: салютница!";
    assert_eq!(news(&mut city, 4), [rare]);
    assert!(news(&mut city, 5).is_empty());
}

#[test]
fn a_ladder_lets_the_cat_down_on_any_floor() {
    let mut world = at_door(Biome::City, Kind::Town, 0);
    touch(&mut world);
    let room = world.room().unwrap().clone();
    let top = room.spans.len() as i32 - 1;
    assert!(top >= 1);
    for (floor, above) in [(0, 2.), (top, 2.), (top, -3.)] {
        let rung = Thing {
            kind: Fixture::Bed,
            column: room.ladder.unwrap(),
            width: 1,
            floor,
        };
        let stands = room.corner + room.middle(&rung);
        world.hero.position = stands.offset(0., -above);
        world.hero.velocity = Vec2::default();
        (world.hero.climbing, world.hero.on_ground) = (true, false);
        live(&mut world, 0.6);
        assert!(
            world.hero.on_ground && !world.hero.climbing,
            "{floor}, {above}"
        );
        assert!((world.hero.position.y() - stands.y()).abs() < 1.);
    }
}

#[test]
fn a_secret_is_found_once_a_world() {
    let mut world = at_door(Biome::Meadow, Kind::Smith, 0);
    let mut search = |kind: Kind| {
        step_to(&mut world, kind);
        touch(&mut world);
        approach(&mut world, Fixture::Secret);
        let said = touch(&mut world);
        world.hero.position = world.room().unwrap().threshold();
        touch(&mut world);
        assert!(world.room().is_none());
        (said, world.purse.fish)
    };
    let found = "Секретик! Под подушкой спрятаны рыбки: +2";
    assert_eq!(search(Kind::Smith), (vec![found.into()], Some(2)));
    let empty = "Тут пусто — этот секретик уже найден.";
    assert_eq!(search(Kind::Smith), (vec![empty.into()], Some(2)));
    assert_eq!(search(Kind::Elder), (vec![found.into()], Some(4)));
}

#[test]
fn a_visit_is_written_as_a_walk_by_the_door() {
    let mut world = at_door(Biome::Meadow, Kind::Garden, 0);
    let street = world.hero.position;
    touch(&mut world);
    approach(&mut world, Fixture::Shelf);
    assert!(world.hero.indoors);
    let file = decode(&encode(&world.save())).unwrap();
    let mut again = GameWorld::open(file, PLAYER).unwrap();
    assert!(!again.hero.indoors && again.room().is_none());
    assert!(again.hero.position.distance_to(street) < 12.);
    live(&mut again, 0.2);
    assert_eq!(again.door_words(), "[E] — в гости: Мятка-садовница");
}

/// Мышью показали на вещь: и слова, и E — о ней, а не о той, что ближе. Не достаёт лапа — о ближней.
#[test]
fn a_shown_thing_wins_over_the_nearest() {
    let kinds = [Kind::Scout, Kind::Smith, Kind::Elder, Kind::Garden];
    let mut pairs = 0;
    for kind in kinds {
        let mut world = at_door(Biome::Meadow, kind, 0);
        touch(&mut world);
        let room = world.room().unwrap().clone();
        let places = room
            .things
            .iter()
            .map(|thing| (*thing, room.corner + room.middle(thing)));
        let places: Vec<_> = places.collect();
        for &(thing, place) in &places {
            world.hero.position = place;
            live(&mut world, 0.05);
            let own = world.room_words();
            // Хозяин ближе вещи — E ему. А лежанка уносит котика к себе.
            let is_plain =
                |thing: &Thing| !matches!(thing.kind, Fixture::Bed | Fixture::Counter(_));
            if own.is_none() || !is_plain(&thing) {
                continue;
            }
            for &(other, shown) in places.iter().filter(|(other, _)| is_plain(other)) {
                // Рисунок вещи стоит на полу, а мышь — где-то на нём.
                let shown = shown.offset(0., -4.);
                let host = world.host().map(|npc| world.villagers[npc].body.at);
                let is_hidden = host.is_some_and(|host| (host.x() - shown.x()).abs() < 20.);
                let is_near = place.distance_to(shown) < 19. && thing.floor == other.floor;
                if other == thing || is_hidden || !is_near {
                    continue;
                }
                let words = world.room_words_under(shown).unwrap();
                assert_ne!(Some(&words), own.as_ref(), "{thing:?} и {other:?}");
                world.play(Input {
                    hands: Hands {
                        at: shown,
                        ..Hands::default()
                    },
                    points: true,
                    touch: true,
                    ..Input::default()
                });
                assert_eq!(world.handled.map(|(thing, _)| thing), Some(other));
                pairs += 1;
                live(&mut world, 0.4);
                world.hero.position = place;
                live(&mut world, 0.05);
            }
        }
        // У двери — тоже, а пустая стена ничего не меняет.
        let door = room.threshold();
        world.hero.position = door;
        live(&mut world, 0.05);
        let leaves = Some("[E] — выйти из домика".to_owned());
        assert_eq!(world.room_words_under(door.offset(0., -60.)), leaves);
        assert_eq!(world.room_words_under(door), leaves);
    }
    assert!(pairs > 3, "рядом стоящих вещей: {pairs}");
}
