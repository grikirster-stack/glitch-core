//! Ратуша и крыши глазами игрока: поручение города, салют вечером, секретик на башне и слова хозяина.
//! Полная сверка с Godot — examples/verify_rooms.rs.
use mur_glitch_core::{
    catalog::Item,
    hero::{Keys, SIZE},
    inventory::Stack,
    math::Vec2,
    room::Fixture,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Firework, GameWorld, Input, Player, Purse, STEP,
    },
    worldgen::house::Kind,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Прожить столько секунд. Ответ — что за это время сказала игра.
fn live(world: &mut GameWorld, seconds: f64, keys: Keys) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input {
            keys,
            ..Input::default()
        });
        said.append(&mut world.said);
    }
    said
}

/// Нажать E. Ответ — что сказала игра.
fn touch(world: &mut GameWorld) -> Vec<String> {
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    let mut said = std::mem::take(&mut world.said);
    said.append(&mut live(world, 0.05, Keys::default()));
    said
}

/// Середина двери дома такого вида, пиксели мира.
fn door(world: &GameWorld, kind: Kind) -> Vec2 {
    let mut lots = world.land.houses.iter();
    let lot = lots.find(|lot| lot.house.kind == kind).unwrap();
    let middle = f64::from(lot.cell.x * 16) + lot.house.door + 11.;
    Vec2::new(middle, f64::from(lot.cell.y * 16 - 12))
}

/// Середина самого высокого блока дома такого вида, на `above` точек выше его стены.
fn over(world: &GameWorld, kind: Kind, above: f64) -> Vec2 {
    let mut lots = world.land.houses.iter();
    let lot = lots.find(|lot| lot.house.kind == kind).unwrap();
    let top = lot.house.blocks.iter().max_by_key(|block| block.rows.1);
    let top = top.unwrap();
    let middle = f64::from(top.cols.0 + top.cols.1) * 8.;
    Vec2::new(
        f64::from(lot.cell.x * 16) + middle,
        f64::from((lot.cell.y - top.rows.1) * 16) - above,
    )
}

fn approach(world: &mut GameWorld, kind: Fixture) {
    let room = world.room().unwrap();
    let thing = room.things.iter().find(|thing| thing.kind == kind);
    world.hero.position = room.corner + room.middle(thing.unwrap());
    live(world, 0.05, Keys::default());
}

/// Город утром первой смены. Рыбок у котика `fish`.
fn city(fish: i64) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::City, PLAYER);
    let purse = Purse {
        fish: Some(fish),
        ..Purse::default()
    };
    world.take_purse(purse, 77);
    world.clock.time = 0.4;
    world.hero.position = door(&world, Kind::Hall);
    live(&mut world, 0.1, Keys::default());
    world
}

#[test]
fn an_errand_is_read_at_the_board_and_handed_in_at_the_desk() {
    let mut world = city(0);
    // Сид 31337 начинает круг с колосков для пекаря.
    let ask = "колосок ×10";
    assert_eq!(
        world.door_words(),
        format!("[E] — в ратушу: поручение города — {ask}")
    );
    touch(&mut world);
    approach(&mut world, Fixture::Board);
    let hint = "[E] — почитать, что просит город";
    assert_eq!(world.room_words().as_deref(), Some(hint));
    let sheet =
        "Поручение города. Пекарю нужны колоски: мука кончается. Принеси к столу с печатью: \
                 колосок ×10. Взамен — вишнёвый пирог.";
    assert_eq!(touch(&mut world), [sheet]);
    assert!(touch(&mut world)[0].starts_with("Объявление: «В Городе праздник!"));

    approach(&mut world, Fixture::Desk);
    let hint = format!("[E] — сдать поручение города: {ask}");
    assert_eq!(world.room_words(), Some(hint));
    world.bag.slots[3] = Stack::new(Item::WHEAT, 9);
    let few = "Поручение города — колосок ×10, а у тебя 9. Принеси — и поставим печать.";
    assert_eq!(touch(&mut world), [few]);
    world.bag.slots[4] = Stack::new(Item::WHEAT, 4);
    let done =
        "Шлёп! Печать ратуши: поручение выполнено. Тебе — вишнёвый пирог. Вечером над ратушей \
                будет салют! Теперь ты — гость города!";
    assert_eq!(touch(&mut world), [done]);
    assert_eq!(world.bag.count_of(Item::WHEAT), 3);
    assert_eq!(world.bag.count_of(Item::PIE), 1);

    // Второй раз за смену город ничего не берёт.
    world.bag.slots[4] = Stack::new(Item::WHEAT, 20);
    let enough = "Сегодня город уже получил, что просил. Завтра на доске будет новое поручение.";
    assert_eq!(touch(&mut world), [enough]);
    assert_eq!(world.bag.count_of(Item::WHEAT), 20);
    world.clock.day += 1;
    let errand = world.errand().unwrap();
    assert_eq!((errand.ask, errand.is_done), ((Item::FLOWER, 8), false));
}

#[test]
fn the_city_thanks_with_a_salute_once() {
    let mut world = city(0);
    touch(&mut world);
    approach(&mut world, Fixture::Desk);
    world.bag.slots[3] = Stack::new(Item::WHEAT, 10);
    touch(&mut world);
    // Салют считает мир, поэтому запись посреди дня его не теряет.
    let file = decode(&encode(&world.save())).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    assert!(world.errand().unwrap().is_done);
    let thanks = "Салют над ратушей! Город благодарит за выполненное поручение.";
    let evening = |world: &mut GameWorld| {
        world.clock.time = 0.7;
        let (mut said, mut rockets) = (Vec::new(), Vec::new());
        for _ in 0..(4. / STEP) as usize {
            world.play(Input::default());
            said.append(&mut world.said);
            rockets.append(&mut world.fireworks);
        }
        (
            said.iter().filter(|words| *words == thanks).count(),
            rockets,
        )
    };
    let (told, rockets) = evening(&mut world);
    assert_eq!((told, rockets.len()), (1, 7));
    // Взлетают веером: от края до края над дверью ратуши.
    let hall = door(&world, Kind::Hall).x();
    let aside = |i: usize| match rockets[i] {
        Firework::Salute { at, .. } => (at.x() - hall).round(),
        Firework::Boost => f64::NAN,
    };
    assert_eq!([0, 3, 6].map(aside), [-90., 0., 90.]);
    world.clock.time = 0.4;
    assert_eq!(evening(&mut world).0, 0, "за одно поручение — один салют");
}

#[test]
fn fish_wait_on_the_spire() {
    let mut world = city(5);
    let at = over(&world, Kind::Hall, 30.);
    assert!(world.spire_shines());
    let up = Keys {
        up: true,
        ..Keys::default()
    };
    world.hero.teleport(at);
    let said = live(&mut world, 1., up);
    assert!(world.hero.ledge.is_some());
    let found = "Секретик! На башне ратуши спрятаны рыбки: +2";
    assert!(said.iter().any(|words| words == found));
    assert!(!world.spire_shines());
    assert_eq!(world.purse.fish, Some(7));
    world.hero.teleport(at);
    let again = live(&mut world, 1., up);
    assert!(!again.iter().any(|words| words == found));
    assert_eq!(world.purse.fish, Some(7));
}

#[test]
fn a_host_notices_the_cat_on_the_roof() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let roof = over(&world, Kind::Smith, 110.);
    let up = Keys {
        up: true,
        ..Keys::default()
    };
    let smith = 1;
    let mut visit = |seconds: f64| {
        world.hero.teleport(roof);
        world.villagers[smith].body.at.x = roof.x;
        live(&mut world, seconds, up);
        let feet = world.hero.position.y() + SIZE.y() * 0.5;
        assert!(world.hero.ledge.is_some(), "{feet}");
        let speech = world.villagers[smith].body.speech.as_ref();
        speech.map(|speech| speech.text.clone())
    };
    let first = "Эй, на крыше! Трубу мне не погни!";
    assert_eq!(visit(1.).as_deref(), Some(first));
    // Полминуты хозяин молчит, а потом говорит уже другое.
    assert_eq!(visit(9.), None);
    assert_eq!(visit(25.), None);
    let second = "Крыша крепкая: гвозди ковал сам.";
    assert_eq!(visit(1.).as_deref(), Some(second));
}
