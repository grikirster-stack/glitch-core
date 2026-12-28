//! Почтовая ракета глазами игрока. Полная сверка с Godot — examples/verify_mail.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Pad, Service},
        GameWorld, Input, KnockStage, Player, Purse, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Площадка с сундуком на чистом дворе. Утро второго дня, в кошельке три рыбки, а на стук уже ответили:
/// колокольчик никого не зовёт.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 20..=HOME + 20 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = center((HOME, FLOOR - 1)).offset(0., -3.);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.knock.stage = KnockStage::Done;
    let purse = Purse {
        fish: Some(3),
        ..Purse::default()
    };
    world.take_purse(purse, 7);
    world.build(Machine::Chest, at(4)).unwrap();
    world.build(Machine::Mail, at(2)).unwrap();
    live(&mut world, 1.);
    world
}

fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP) as usize {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    said
}

/// Проспать до рассвета. Ответ — слова о хозяйстве, без зазывалы из лавки разведчика, котёнка и налёта.
fn dawn(world: &mut GameWorld) -> Vec<String> {
    let day = world.clock.day;
    world.clock.time = 0.03;
    let mut said = Vec::new();
    while world.clock.day == day {
        said.append(&mut live(world, STEP * 1.5));
        assert!(world.clock.time < 0.1, "рассвет не наступил");
    }
    said.append(&mut live(world, 1.));
    let others = ["Лавка в Мурграде", "Мяу-мяу! ", "Налёт с "];
    said.retain(|words| !others.iter().any(|other| words.starts_with(other)));
    said
}

fn pad(world: &GameWorld) -> &Pad {
    let i = world.building_at(at(2)).unwrap();
    world.mail_pad(i).unwrap()
}

/// Положить в сундук всё, что просят края, и столько угля.
fn pack(world: &mut GameWorld, coal: u32) {
    let board = pad(world).board.clone();
    let chest = world.building_at(at(4)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots.fill(Stack::EMPTY);
    for (slot, offer) in slots.iter_mut().zip(&board) {
        *slot = Stack::new(offer.parcel.item, offer.parcel.count);
    }
    slots[10] = Stack::new(Item::COAL, coal);
}

fn press_e(world: &mut GameWorld) -> Vec<String> {
    world.touch(at(2), false);
    world.said.clear();
    world.touch(at(2), true);
    std::mem::take(&mut world.said)
}

/// Заказы улетают на рассвете, а на следующем за них приходят рыбки и письмо.
#[test]
fn the_rocket_carries_the_orders_and_brings_the_fish() {
    let mut world = yard();
    let board = &pad(&world).board;
    assert_eq!(board.len(), 3);
    assert!(board
        .iter()
        .all(|offer| offer.parcel.price == 4 && !offer.is_ready));
    let said = press_e(&mut world);
    assert!(
        said[0].ends_with("— заплатят 4 рыбки, положи в сундук рядом."),
        "{said:?}"
    );

    pack(&mut world, 5);
    live(&mut world, 0.6);
    assert!(pad(&world).board.iter().all(|offer| offer.is_ready));
    let said = dawn(&mut world);
    assert!(said[0].starts_with("Ракета улетела: "), "{said:?}");
    assert!(said[0].contains("Первая посылка: "), "{said:?}");
    assert!(pad(&world).away && pad(&world).flight > 0.);
    let chest = world.building_at(at(4)).unwrap();
    let slots = &world.buildings[chest].chest.as_ref().unwrap().slots;
    let left: Vec<_> = slots.iter().filter(|slot| !slot.is_empty()).collect();
    assert_eq!(
        left,
        [&Stack::new(Item::COAL, 3)],
        "два угля сгорели на старте"
    );

    let said = dawn(&mut world);
    assert!(
        said[0].starts_with("Почтовая ракета вернулась: 12 рыбок. Письмо из "),
        "{said:?}"
    );
    assert_eq!((pad(&world).away, pad(&world).till), (false, 12));
    assert_eq!(
        press_e(&mut world),
        ["Из почтового ящика — в кошелёк: 12 рыбок."]
    );
    assert_eq!(
        world.purse.fish,
        Some(3 + 2 * 3 + 12),
        "и по три за рассвет"
    );

    // Сундук пуст: улететь нечему, и итог смены скажет почему.
    let said = dawn(&mut world);
    let shift = "Хозяйство за день 4: +12 рыбок — почта 12. Новый рекорд! Краям не хватило: ";
    assert!(said[0].starts_with(shift), "{said:?}");
}

/// Без угля на старт ракета остаётся, и посылки тоже.
#[test]
fn the_rocket_needs_coal() {
    let mut world = yard();
    pack(&mut world, 0);
    let said = dawn(&mut world);
    let words = "Ракета не улетела: на старт нужно 2 угля в сундуке у площадки.";
    assert_eq!(said, [words]);
    assert!(!pad(&world).away);
}

/// Рыбки из ящика переходят в копилку. Кошелёк помнит, что получил с почты: старая запись мира второй
/// раз не заплатит.
#[test]
fn the_pail_takes_the_mail_and_an_old_save_does_not_pay_twice() {
    let mut world = yard();
    pack(&mut world, 5);
    dawn(&mut world);
    dawn(&mut world);
    let file = world.save();
    world.build(Machine::Pail, at(-3)).unwrap();
    live(&mut world, 3.);
    let pail = world.building_at(at(-3)).unwrap();
    assert_eq!((world.pail(pail).unwrap().fish, pad(&world).till), (12, 0));
    world.pick_up(pail).unwrap();
    assert_eq!(world.purse.fish, Some(3 + 2 * 3 + 12));

    let kept = world.purse.clone();
    let mut again = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    again.take_purse(kept, 8);
    live(&mut again, 1.);
    assert_eq!(pad(&again).till, 0);
}

/// Работает одна площадка. Снял её — рыбки из ящика в кошельке, а запасная открылась.
#[test]
fn the_spare_pad_opens_when_the_first_is_gone() {
    let mut world = yard();
    world.build(Machine::Mail, at(-1)).unwrap();
    live(&mut world, 1.);
    let spare = |world: &GameWorld| {
        let i = world.building_at(at(-1)).unwrap();
        world.mail_pad(i).unwrap().service
    };
    assert_eq!(spare(&world), Service::Spare);
    pack(&mut world, 5);
    dawn(&mut world);
    dawn(&mut world);
    let first = world.building_at(at(2)).unwrap();
    world.pick_up(first).unwrap();
    assert_eq!(world.purse.fish, Some(3 + 2 * 3 + 12));
    live(&mut world, 1.);
    assert_eq!(spare(&world), Service::Works);
}
