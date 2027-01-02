//! Почтовая ракета глазами игрока. Полная сверка с Godot — examples/verify_mail.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Address, Pad, Parcel, Service},
        Barter, GameWorld, Input, Letter, Load, Pay, Player, Purse, Shut, Sister, Trade, WorldFile,
        WorldId, STEP,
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

/// Площадка с сундуком на чистом дворе. Утро второго дня, в кошельке три рыбки.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.is_idle = true; // На рассвете слушаем почту, звонок пролога подождёт.
    for x in HOME - 20..=HOME + 20 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = center((HOME, FLOOR - 1)).offset(0., -3.);
    (world.clock.day, world.clock.time) = (2, 0.2);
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

/// Рядом доска склада. Что собрано на рейс, почта не увозит и покупатели не уносят, а лишнее — пожалуйста. В Godot увозила,
/// и на рассвете карточка звала собирать груз заново.
#[test]
fn the_cargo_of_the_catcopter_is_not_for_sale() {
    let mut world = yard();
    world.build(Machine::Storage, at(6)).unwrap();
    live(&mut world, 1.);
    let fill = |world: &mut GameWorld, item: Item, count: u32| {
        let chest = world.building_at(at(4)).unwrap();
        let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
        slots.fill(Stack::EMPTY);
        (slots[0], slots[1]) = (Stack::new(item, count), Stack::new(Item::COAL, 90));
        live(world, 1.);
    };
    let lies = |world: &GameWorld, item: Item| -> u32 {
        let chest = world.building_at(at(4)).unwrap();
        let slots = world.buildings[chest].chest.as_ref().unwrap().slots;
        let same = slots.iter().filter(|slot| slot.item == item);
        same.map(|slot| slot.count).sum()
    };
    // Ждём дня, когда край просит то же, что и котолёт.
    let wanted = |world: &GameWorld| {
        pad(world).board.iter().enumerate().find_map(|(k, offer)| {
            let Parcel { item, count, .. } = offer.parcel;
            let mut lines = world.voyage.cargo.iter();
            let line = lines.find(|line| line.item == item && item != Item::COAL)?;
            Some((k, item, count, line.need))
        })
    };
    let meet = |world: &mut GameWorld| {
        for _ in 0..30 {
            if let Some(found) = wanted(world) {
                return found;
            }
            dawn(world);
        }
        panic!("за месяц таких заказов не было");
    };
    let (k, item, _, need) = meet(&mut world);
    fill(&mut world, item, need);
    assert!(!pad(&world).board[k].is_ready, "ровно груз");
    world.bell_only = true;
    live(&mut world, 1.);
    assert!(pad(&world).board[k].is_ready, "в Godot почта берёт и его");
    world.bell_only = false;
    world.build(Machine::Stall, at(0)).unwrap();
    let rest = world.clock.until_night();
    live(&mut world, rest);
    dawn(&mut world);
    assert_eq!(lies(&world, item), need, "груз дождался рейса");

    // Лишнее — продают и отсылают. Покупатель берёт понемногу, поэтому его с запасом.
    let (k, item, count, need) = meet(&mut world);
    fill(&mut world, item, need + 2 * count);
    assert!(pad(&world).board[k].is_ready, "{:?}", pad(&world).board);
    dawn(&mut world);
    let left = lies(&world, item);
    assert!((need..=need + count).contains(&left), "{left} при {need}");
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

fn id(name: &str) -> WorldId {
    WorldId::named(name).unwrap()
}

/// «Космосклон» с соседом по имени Иней: ему не хватает резины, а угля у него в избытке.
fn space(rests: Option<Shut>) -> Sister {
    Sister {
        id: id("kosmosklon"),
        name: "Космосклон".into(),
        biome: Biome::Snow,
        hosts: Vec::new(),
        port: 24652,
        players: 0,
        seats: 8,
        rests,
        trade: Trade {
            keeper: "Иней".into(),
            asks: vec![(Item::RUBBER, 8)],
            gives: vec![(Item::COAL, 30)],
        },
        news: Default::default(),
    }
}

const BARTER: Barter = Barter {
    item: Item::COAL,
    count: 5,
    fish: 1,
};

fn letter(load: Load) -> Letter {
    Letter {
        from: id("kosmosklon"),
        title: "Космосклон".into(),
        load,
    }
}

fn stock(world: &GameWorld) -> Vec<Stack> {
    let chest = world.building_at(at(4)).unwrap();
    let slots = world.buildings[chest].chest.as_ref().unwrap().slots.iter();
    slots.filter(|slot| !slot.is_empty()).copied().collect()
}

/// Последний заказ на доске — от соседа другого мира. Посылка улетает туда, а доплата возвращается почтой.
#[test]
fn a_parcel_flies_to_another_world() {
    let mut world = yard();
    world.sisters = vec![space(Some(Shut::Asleep))];
    dawn(&mut world);
    let is_far = |world: &GameWorld| {
        let board = &pad(world).board;
        let last = board.last().unwrap().parcel.to;
        (board.len(), matches!(last, Address::World(_)))
    };
    assert_eq!(is_far(&world), (3, false), "тот мир спит");
    world.sisters = vec![space(None)];
    dawn(&mut world);
    assert_eq!(is_far(&world), (3, true));
    let offer = *pad(&world).board.last().unwrap();
    let parcel = Parcel {
        to: Address::World(id("kosmosklon")),
        item: Item::RUBBER,
        count: 8,
        price: 2,
        barter: Some(BARTER),
    };
    assert_eq!((offer.parcel, offer.land), (parcel, Biome::Snow));
    let told = (0..3).map(|_| press_e(&mut world));
    let told: Vec<_> = told.filter(|said| said[0].contains("Миру")).collect();
    assert_eq!(
        told,
        [[
            "Миру «Космосклон» нужно: Резиновый блок × 8 — заплатят 2 рыбки, положи в сундук рядом.",
            "Это настоящий мир: посылку получит его сосед — Иней.",
            "И ещё пришлют из его излишков: Уголь × 5.",
        ]]
    );

    // Файл помнит и сам заказ, и чем за него доплатят.
    let purse = world.purse.clone();
    let mut world = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    world.take_purse(purse, 9);
    world.is_idle = true;
    world.sisters = vec![space(None)];
    live(&mut world, 1.);
    assert_eq!(pad(&world).board.last().unwrap().parcel, parcel);

    let chest = world.building_at(at(4)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    (slots[0], slots[1]) = (Stack::new(Item::RUBBER, 8), Stack::new(Item::COAL, 2));
    let said = dawn(&mut world);
    let words =
        "Ракета улетела: Миру «Космосклон» — Резиновый блок × 8. Вернётся на рассвете с рыбками.";
    assert_eq!(said[0], words, "отметок в книге товаров за миры нет");
    assert!(stock(&world).is_empty());
    let sent = std::mem::take(&mut world.outbox);
    let [(to, Load::Parcel { goods, back, .. })] = &sent[..] else {
        panic!("{sent:?}");
    };
    assert_eq!((*to, *goods), (id("kosmosklon"), (Item::RUBBER, 8)));
    assert_eq!(*back, Some((world.uid, BARTER)));

    // Доплата пришла: вещи — в сундук у площадки, а чего в почте не бывает, того не берут.
    let uid = world.uid;
    let coal = letter(Load::Payment(uid, Pay::Goods(Item::COAL, 5)));
    world.open_letter(&coal);
    world.open_letter(&letter(Load::Payment(uid, Pay::Goods(Item::CRYSTAL, 50))));
    world.open_letter(&letter(Load::Payment(uid, Pay::Fish(1))));
    assert!(stock(&world).is_empty(), "раскладывает сама площадка");
    let said = live(&mut world, 1.);
    assert_eq!(
        said,
        [
            "Мир «Космосклон» доплатил за посылку: Уголь × 5. Ищи у почтовой площадки.",
            "Мир «Космосклон» доплатил за посылку рыбками: 1 рыбка — излишка у соседа не нашлось.",
        ]
    );
    assert_eq!(stock(&world), [Stack::new(Item::COAL, 5)]);
    assert_eq!(pad(&world).till, 1);
    let said = dawn(&mut world);
    let words = "Почтовая ракета вернулась: 2 рыбки. Письмо из мира «Космосклон»: «Иней: спасибо! \
                 Посылка уже в деле.»";
    assert!(said[0].starts_with(words), "{said:?}");
}

/// Мира, которому везли посылку, рядом больше нет: доплатить некому, и всю цену привозит ракета.
#[test]
fn a_lost_world_leaves_the_whole_price_to_the_rocket() {
    let mut world = yard();
    world.sisters = vec![space(None)];
    dawn(&mut world);
    pack(&mut world, 2);
    let board = pad(&world).board.iter();
    let fish: i32 = board.map(|offer| offer.parcel.price).sum();
    world.sisters.clear();
    dawn(&mut world);
    assert!(pad(&world).away && world.outbox.is_empty());
    let said = dawn(&mut world);
    let words = format!("Почтовая ракета вернулась: {} рыбок.", fish + BARTER.fish);
    assert!(said[0].starts_with(&words), "{said:?}");
}

/// Чего сосед мира ждёт от других миров, видно по его сундуку. Посылку он кладёт туда же и доплачивает за неё.
#[test]
fn the_keeper_takes_the_parcel_and_pays_with_what_he_can_spare() {
    let text = include_str!("../../worlds/kosmosklon.json");
    let mut world = WorldFile::read(text).unwrap().found(31337, PLAYER);
    world.take_purse(Purse::default(), 7);
    let mut trade = Trade {
        keeper: "Иней".into(),
        ..Trade::default()
    };
    assert_eq!(world.keeper_trade(true).unwrap(), trade, "его запас цел");

    let mut cells = world.buildings.iter().map(|building| building.cell);
    let post = cells.find(|&cell| world.is_keeper_post(cell)).unwrap();
    let beside = Cell {
        x: post.x + 1,
        ..post
    };
    let chest = world.building_at(beside).unwrap();
    let count = |world: &GameWorld, item| world.buildings[chest].count_of(item);
    let put = |world: &mut GameWorld, item: Item, count: u32| {
        let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
        let same = slots.iter_mut().filter(|slot| slot.item == item);
        same.for_each(|slot| *slot = Stack::EMPTY);
        let mut free = slots.iter_mut().filter(|slot| slot.is_empty());
        *free.next().unwrap() = Stack::new(item, count);
    };
    put(&mut world, Item::LAMP, 1);
    put(&mut world, Item::COAL, 70);
    trade.asks = vec![(Item::LAMP, 4)];
    trade.gives = vec![(Item::COAL, 30)];
    assert_eq!(world.keeper_trade(true).unwrap(), trade);

    let parcel = |goods| Letter {
        from: id("murgrad"),
        title: "Мурград".into(),
        load: Load::Parcel {
            nick: "Мура".into(),
            goods,
            back: Some((11, BARTER)),
        },
    };
    let paid = |world: &mut GameWorld, pay| {
        let sent = std::mem::take(&mut world.outbox);
        assert_eq!(sent, [(id("murgrad"), Load::Payment(11, pay))]);
    };
    world.open_letter(&parcel((Item::LAMP, 4)));
    assert_eq!(count(&world, Item::LAMP), 5);
    assert_eq!(count(&world, Item::COAL), 65);
    paid(&mut world, Pay::Goods(Item::COAL, 5));

    // Лишнего угля больше нет, а резина ему не нужна: она ждёт у таблички, а доплатит он рыбками.
    put(&mut world, Item::COAL, 41);
    let lying = world.drops.list.len();
    world.open_letter(&parcel((Item::RUBBER, 6)));
    assert_eq!(count(&world, Item::RUBBER), 0);
    assert_eq!(world.drops.list.len(), lying + 1);
    paid(&mut world, Pay::Fish(1));
    let story = world.chronicle.pages("Иней", true).next().unwrap().1;
    assert_eq!(story, ["Посылки почтой из мира «Мурград»: Мура — 10"]);
}
