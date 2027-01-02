//! Склад и котолёт глазами игрока: что считается складом, куда ложится груз и где встаёт корабль.
//! Покадрово их сверяет examples/verify_voyage.rs, рисунок — examples/verify_rocket.rs.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{balance::DUSK_START, Item, Machine, Tile},
    chat::Mode,
    daily::{Date, Goal},
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Answer, Chest, Deed, FountainReply, GameWorld, Guest, Help, Hitch, Input, KnockStage, Park,
        Player, Port, Purse, Reply, Rocket, Rules, Tap, VoyageEvent, WorldFile, NPCS, STEP,
    },
    worldgen::{Cell, World},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и столбец доски.
const FLOOR: i32 = 40;
const HOME: i32 = 100;
const BOARD: Cell = Cell {
    x: HOME,
    y: FLOOR - 1,
};
/// Что просит первый рейс, в Снег.
const SNOW: [(Item, u32); 7] = [
    (Item::LOG, 30),
    (Item::STONE, 80),
    (Item::COAL, 20),
    (Item::COPPER_ORE, 15),
    (Item::IRON_ORE, 8),
    (Item::APPLE, 8),
    (Item::FLOWER, 5),
];

/// Ровный двор под открытым небом, доска и котик рядом с ней.
fn yard() -> GameWorld {
    prepare_yard(GameWorld::new(4242, Biome::Meadow, PLAYER))
}

fn prepare_yard(mut world: GameWorld) -> GameWorld {
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..FLOOR + 4 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    world.build(Machine::Storage, BOARD).unwrap();
    stand(&mut world, HOME - 1);
    live(&mut world, 0.5);
    world
}

fn stand(world: &mut GameWorld, x: i32) {
    world.hero.position = Vec2::new(center((x, 0)).x(), f64::from(FLOOR * 16 - 11));
}

/// Сундук в стольких клетках от доски. Возвращает его номер.
fn chest(world: &mut GameWorld, dx: i32) -> usize {
    let cell = Cell {
        x: HOME + dx,
        ..BOARD
    };
    world.build(Machine::Chest, cell).unwrap();
    world.building_at(cell).unwrap()
}

fn cells(world: &mut GameWorld, chest: usize) -> &mut [Stack; Chest::SIZE] {
    &mut world.buildings[chest].chest.as_mut().unwrap().slots
}

fn count(world: &mut GameWorld, chest: usize, item: Item) -> u32 {
    let slots = cells(world, chest).iter();
    let same = slots.filter(|slot| slot.item == item);
    same.map(|slot| slot.count).sum()
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let left = world.bag.add(&world.catalog, Stack::new(item, count));
    assert!(left.is_empty());
}

/// Прожить столько секунд и собрать, что случилось со складом.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<VoyageEvent> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
        told.append(&mut world.voyage.events);
    }
    told
}

fn stored(parts: &[(Item, u32)], full: bool) -> Option<Answer> {
    let parts = parts.to_vec();
    Some(Answer::Stored { parts, full })
}

/// Двор, где в сундуке у доски уже лежит весь груз.
fn packed_yard() -> GameWorld {
    pack(yard())
}

fn pack(mut world: GameWorld) -> GameWorld {
    let store = chest(&mut world, 1);
    let next = chest(&mut world, 2);
    for (slot, (item, need)) in SNOW.into_iter().enumerate() {
        cells(&mut world, store)[slot] = Stack::new(item, need.min(64));
        cells(&mut world, next)[slot] = Stack::new(item, need - need.min(64));
    }
    assert_eq!(live(&mut world, 0.5), [VoyageEvent::Ready(false)]);
    world
}

#[test]
fn store_is_the_chests_within_eight_cells() {
    let mut world = yard();
    let list = world.voyage.cargo.iter().map(|line| (line.item, line.need));
    assert_eq!(list.collect::<Vec<_>>(), SNOW);
    let (near, far) = (chest(&mut world, 8), chest(&mut world, 9));
    cells(&mut world, near)[0] = Stack::new(Item::LOG, 7);
    cells(&mut world, far)[0] = Stack::new(Item::LOG, 50);
    live(&mut world, 0.5);
    assert_eq!(world.store_chests(), [near]);
    assert_eq!(world.voyage.cargo[0].have, 7);
    // Доля считается штуками: семь из ста шестидесяти шести.
    assert!((world.cargo_share() - 7.0 / 166.0).abs() < 1e-9);
}

#[test]
fn board_answers_why_nothing_was_stored() {
    let mut world = yard();
    give(&mut world, Item::LOG, 5);
    assert_eq!(world.store_cargo(false), Some(Answer::NoChests));
    let store = chest(&mut world, 1);
    world.bag.slots.fill(Stack::default());
    assert_eq!(world.store_cargo(false), Some(Answer::Nothing));
    give(&mut world, Item::LOG, 5);
    cells(&mut world, store).fill(Stack::new(Item::PANEL, 1));
    assert_eq!(world.store_cargo(false), Some(Answer::Crammed));
    assert_eq!(world.bag.count_of(Item::LOG), 5);
    stand(&mut world, HOME - 9);
    assert_eq!(world.store_cargo(false), Some(Answer::Far));
    assert_eq!(world.store_cargo(true), Some(Answer::NoSource));
}

#[test]
fn cargo_goes_to_the_open_chest_and_only_as_much_as_needed() {
    let mut world = yard();
    let (locked, open) = (chest(&mut world, 1), chest(&mut world, 2));
    world.buildings[locked].chest.as_mut().unwrap().locked = true;
    give(&mut world, Item::LOG, 50);
    give(&mut world, Item::COAL, 3);
    give(&mut world, Item::GLASS, 9);
    let parts = [(Item::LOG, 30), (Item::COAL, 3)];
    assert_eq!(world.store_cargo(false), stored(&parts, false));
    assert_eq!(count(&mut world, open, Item::LOG), 30);
    assert_eq!(count(&mut world, locked, Item::LOG), 0);
    assert_eq!(world.bag.count_of(Item::LOG), 20);
    assert_eq!(world.bag.count_of(Item::GLASS), 9);

    // Других сундуков у доски нет — годится и с замочком.
    let mut world = yard();
    let locked = chest(&mut world, 1);
    world.buildings[locked].chest.as_mut().unwrap().locked = true;
    give(&mut world, Item::LOG, 4);
    let parts = [(Item::LOG, 4)];
    assert_eq!(world.store_cargo(false), stored(&parts, false));
}

#[test]
fn what_does_not_fit_stays_in_the_bag() {
    let mut world = yard();
    let store = chest(&mut world, 1);
    cells(&mut world, store).fill(Stack::new(Item::PANEL, 1));
    cells(&mut world, store)[3] = Stack::default();
    give(&mut world, Item::LOG, 30);
    give(&mut world, Item::COAL, 20);
    let parts = [(Item::LOG, 30)];
    assert_eq!(world.store_cargo(false), stored(&parts, true));
    assert_eq!(world.bag.count_of(Item::COAL), 20);
}

#[test]
fn own_far_chest_sends_the_missing_cargo() {
    let mut world = yard();
    let store = chest(&mut world, 1);
    let source = chest(&mut world, -12);
    cells(&mut world, source)[0] = Stack::new(Item::STONE, 64);
    cells(&mut world, source)[1] = Stack::new(Item::STONE, 64);
    give(&mut world, Item::COAL, 20);
    stand(&mut world, HOME - 11);
    live(&mut world, 0.5);
    assert_eq!(world.packed_words(Some(source)), "Камень ×80, Уголь ×20");
    assert!(world.closes_cargo(source));

    // Чужой, ничейный и запертый сундук груз не отдают.
    for (owner, locked) in [(Some(7), false), (None, false), (Some(0), true)] {
        let chest = world.buildings[source].chest.as_mut().unwrap();
        (chest.owner, chest.locked) = (owner, locked);
        assert!(world.packed_words(Some(source)).is_empty());
        assert_eq!(world.store_cargo(true), Some(Answer::NoSource));
    }
    let chest = world.buildings[source].chest.as_mut().unwrap();
    (chest.owner, chest.locked) = (Some(0), false);
    let parts = [(Item::STONE, 80), (Item::COAL, 20)];
    assert_eq!(world.store_cargo(true), stored(&parts, false));
    assert_eq!(count(&mut world, source, Item::STONE), 48);
    assert_eq!(count(&mut world, store, Item::STONE), 80);
    assert_eq!(world.bag.count_of(Item::COAL), 0);
}

#[test]
fn parcel_brings_what_is_missing_once_a_day() {
    let mut world = yard();
    let store = chest(&mut world, 1);
    world.purse.fish = Some(100);
    cells(&mut world, store)[0] = Stack::new(Item::STONE, 20);
    live(&mut world, 0.5);
    // Десять камней стоят пять рыбок, а те, что в рюкзаке, котик донесёт сам.
    assert_eq!(world.parcel_price(Item::STONE), Some(30));
    give(&mut world, Item::STONE, 25);
    assert_eq!(world.parcel_size(Item::STONE), 35);
    assert_eq!(
        world.parcel_price(Item::STONE),
        Some(18),
        "17,5 рыбок — это 18"
    );
    let item = Item::STONE;
    let parcel = |count, spilled| Answer::Parcel {
        item,
        count,
        spilled,
    };
    assert_eq!(world.buy_cargo(item), Some(parcel(35, false)));
    assert_eq!(count(&mut world, store, item), 55);
    assert_eq!(world.purse.fish, Some(82));
    let words = parcel(35, false).words(&world);
    assert_eq!(words, "Посылка пришла на склад: Камень ×35. Груз 0/7.");
    assert_eq!(world.parcel_price(item), None, "остальное в рюкзаке");

    // Вторая в тот же день не придёт, и память об этом хранит файл.
    assert_eq!(world.buy_cargo(Item::LOG), Some(Answer::Spent));
    let file = encode(&world.save());
    let mut copy = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    copy.purse.fish = Some(82);
    live(&mut copy, 0.5);
    assert_eq!(copy.buy_cargo(Item::LOG), Some(Answer::Spent));
    copy.clock.day += 1;
    assert!(matches!(
        copy.buy_cargo(Item::LOG),
        Some(Answer::Parcel { count: 30, .. })
    ));
    assert_eq!(copy.purse.fish, Some(82 - 18));
}

#[test]
fn parcel_is_refused_without_fish_or_chests() {
    let mut world = yard();
    world.purse.fish = Some(17);
    assert_eq!(world.buy_cargo(Item::LOG), Some(Answer::NoChests));
    let store = chest(&mut world, 1);
    let poor = Answer::Poor {
        price: 18,
        have: 17,
    };
    assert_eq!(world.buy_cargo(Item::LOG), Some(poor));
    assert_eq!(world.purse.fish, Some(17));
    // Чего нет в списке, того не продают.
    assert_eq!(world.buy_cargo(Item::CLAW_PICK_IRON), None);

    // На складе тесно — остаток приходит прямо в рюкзак.
    world.purse.fish = Some(18);
    cells(&mut world, store).fill(Stack::new(Item::PANEL, 1));
    let answer = world.buy_cargo(Item::LOG).unwrap();
    assert!(matches!(answer, Answer::Parcel { spilled: true, .. }));
    assert_eq!(world.bag.count_of(Item::LOG), 30);
    assert_eq!(world.purse.fish, Some(0));
}

/// Что сказали о грузе за полсекунды с лишним.
fn cargo_news(world: &mut GameWorld) -> Vec<String> {
    let mut told = Vec::new();
    for _ in 0..36 {
        world.play(Input::default());
        told.append(&mut world.said);
    }
    told.retain(|words| words.contains("на груз хватит"));
    told
}

#[test]
fn cat_hears_once_that_a_line_is_covered() {
    let mut world = yard();
    chest(&mut world, 1);
    cargo_news(&mut world);
    give(&mut world, Item::LOG, 29);
    assert!(cargo_news(&mut world).is_empty());
    give(&mut world, Item::LOG, 1);
    let told = cargo_news(&mut world);
    assert_eq!(told, ["Бревно — на груз хватит! Собрано 1 из 7"]);
    // Выложил и взял снова — это уже не новость.
    world.bag.slots.fill(Stack::default());
    assert!(cargo_news(&mut world).is_empty());
    give(&mut world, Item::LOG, 30);
    assert!(cargo_news(&mut world).is_empty());
}

#[test]
fn rocket_rises_in_four_seconds_with_the_cargo_aboard() {
    let mut world = packed_yard();
    assert_eq!(world.build_rocket(), None);
    let rocket = world.voyage.rocket.clone().unwrap();
    // Справа два сундука, поэтому место нашлось слева: корпус занимает три клетки.
    let pad = Cell {
        x: HOME - 2,
        ..BOARD
    };
    assert_eq!((rocket.cell, rocket.build), (pad, 0.0));
    assert_eq!(rocket.hold, Some(Port::Land(Biome::Snow)));
    assert!(world.is_loaded() && world.voyage.cargo.iter().all(|line| line.have == 0));
    live(&mut world, 3.9);
    assert!(world.voyage.rocket.as_ref().unwrap().build < 1.0);
    live(&mut world, 0.2);
    assert_eq!(world.voyage.rocket.as_ref().unwrap().build, 1.0);
    assert_eq!(world.build_rocket(), Some(Answer::Packed));
}

#[test]
fn rocket_needs_three_flat_cells_and_open_sky() {
    let mut world = yard();
    assert_eq!(world.build_rocket(), Some(Answer::Short));

    // Потолок над всем двором: взлететь некуда, груз остаётся в сундуке.
    let mut world = packed_yard();
    for x in HOME - 40..=HOME + 40 {
        world.set_tile(x, FLOOR - 15, Tile::STONE.0);
    }
    assert_eq!(world.build_rocket(), Some(Answer::NoPad));
    assert_eq!(world.voyage.cargo[1].have, 80);
    // Листва полёту не мешает, но только выше корпуса.
    for x in HOME - 40..=HOME + 40 {
        world.set_tile(x, FLOOR - 15, Tile::FOLIAGE.0);
    }
    assert_eq!(world.build_rocket(), None);
}

#[test]
fn undermined_rocket_slides_down_to_the_ground() {
    let mut world = packed_yard();
    world.build_rocket();
    let Cell { x, y } = world.voyage.rocket.as_ref().unwrap().cell;
    let place = |world: &GameWorld| world.voyage.rocket.as_ref().unwrap().cell;
    // Пока под ним есть хоть одна клетка из трёх, он стоит.
    world.set_tile(x - 1, FLOOR, Tile::AIR.0);
    world.set_tile(x, FLOOR, Tile::AIR.0);
    live(&mut world, 1.2);
    assert_eq!(place(&world), Cell { x, y });
    world.set_tile(x + 1, FLOOR, Tile::AIR.0);
    live(&mut world, 1.2);
    assert_eq!(place(&world), Cell { x, y: y + 1 });
}

#[test]
fn routes_open_one_by_one_and_the_way_back_costs_a_quarter() {
    let mut world = yard();
    let open = |world: &GameWorld| {
        let lands = Biome::ALL.into_iter().filter(|&land| world.can_fly(land));
        lands.collect::<Vec<_>>()
    };
    assert_eq!(open(&world), [Biome::Snow]);
    let next = |world: &GameWorld, step| world.turn_course(step).and_then(Port::land);
    assert_eq!(next(&world, 1), Some(Biome::Snow));
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    // Дальше Снега пускают после пяти заданий деревни.
    assert_eq!(open(&world), [Biome::Snow]);
    let shut = world.set_course(Biome::Mushroom);
    assert_eq!(shut, Answer::Shut(Biome::Mushroom.into()));
    let words = "Туда пока нельзя: помоги котикам этого края: заданий 0/5.";
    assert_eq!(shut.words(&world), words);
    world.favors[0].level = 3;
    world.favors[1].level = 2;
    live(&mut world, 0.5);
    assert_eq!(open(&world), [Biome::Snow, Biome::Mushroom]);

    let answer = world.set_course(Biome::Snow);
    assert_eq!(answer, Answer::Course(Biome::Snow.into()));
    let needs = world.voyage.cargo.iter().map(|line| line.need);
    assert_eq!(needs.collect::<Vec<_>>(), [8, 20, 5, 4, 2, 2, 2]);
    let around = [next(&world, 1), next(&world, -1)];
    assert_eq!(around, [Some(Biome::Mushroom); 2]);
}

/// Котик уже везде побывал — котолёт зовут вокруг планеты ещё раз, а не туда-сюда между Мурградом и Снегом.
#[test]
fn the_second_round_goes_from_land_to_land() {
    let mut next = Biome::ALL;
    next.rotate_left(1);
    for (here, next) in Biome::ALL.into_iter().zip(next) {
        let mut world = GameWorld::new(4242, here, PLAYER);
        world.voyage.visited = Biome::ALL.to_vec();
        assert_eq!(world.destination(), Some(next));
        let first = Biome::ALL.into_iter().find(|&land| world.can_fly(land));
        world.bell_only = true;
        assert_eq!(world.destination(), first, "в Godot он летал туда-сюда");
        // Свой выбор главнее.
        world.bell_only = false;
        world.set_course(first.unwrap());
        assert_eq!(world.destination(), first);
    }
}

#[test]
fn another_course_asks_for_another_cargo() {
    let mut world = packed_yard();
    world.build_rocket();
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow, Biome::Mushroom];
    world.set_course(Biome::Mushroom);
    assert!(!world.is_loaded());
    let store = world.store_chests()[0];
    for (slot, line) in world.voyage.cargo.clone().into_iter().enumerate() {
        cells(&mut world, store)[slot] = Stack::new(line.item, line.need);
    }
    assert_eq!(live(&mut world, 0.5), [VoyageEvent::Ready(true)]);
    assert_eq!(world.build_rocket(), None);
    assert_eq!(
        world.voyage.events,
        [VoyageEvent::Loaded(Biome::Mushroom.into())]
    );
    assert!(world.is_loaded());
}

#[test]
fn rocket_and_course_live_through_the_file() {
    let mut world = packed_yard();
    world.build_rocket();
    live(&mut world, 2.0);
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    world.voyage.flights = 3;
    world.set_course(Biome::Snow);
    let file = encode(&world.save());
    let mut copy = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let (known, read) = (&world.voyage, &copy.voyage);
    assert_eq!((&read.visited, read.flights), (&known.visited, 3));
    let (known, read) = (known.rocket.as_ref(), read.rocket.as_ref());
    let place = |rocket: &Rocket| (rocket.cell, rocket.build, rocket.hold);
    assert_eq!(read.map(place), known.map(place));
    assert!(read.unwrap().build < 1.0);
    // Полезный груз не пропал: котолёт достроится и останется загруженным.
    live(&mut copy, 2.5);
    assert!(copy.is_loaded() && copy.voyage.rocket.as_ref().unwrap().build == 1.0);
}

// ------------------------------------------------------------------ КАБИНА И ПЕРЕЛЁТ

/// Котик встаёт у дверцы, а бак полон и груз для выбранного края в трюме.
fn beside_the_hatch(world: &mut GameWorld) {
    let hold = world.course();
    let rocket = world.voyage.rocket.as_mut().unwrap();
    (rocket.fuel, rocket.hold) = (1.0, hold);
    let Cell { x, y } = rocket.cell;
    world.hero.position = center((x, y));
}

fn ready_rocket() -> GameWorld {
    let mut world = packed_yard();
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.1);
    beside_the_hatch(&mut world);
    world
}

/// Нажать E.
fn tap(world: &mut GameWorld) {
    for touch in [true, false] {
        world.play(Input {
            touch,
            ..Input::default()
        });
    }
}

/// Подойти к фонтану Мурграда и нажать E.
fn drink(world: &mut GameWorld) -> Option<Reply> {
    let pool = world.fountain().unwrap();
    world.hero.teleport(pool.offset(16.0, -3.0));
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    let reply = world.reply;
    world.play(Input::default());
    reply
}

/// Войти, подойти к красной кнопке и нажать её.
fn push_the_button(world: &mut GameWorld) {
    tap(world);
    let corner = world.room().expect("котик в кабине").corner;
    world.hero.position = corner.offset(10.5 * 16.0, -11.0);
    tap(world);
    assert!(world.voyage.countdown.is_some());
}

/// Нажать красную кнопку и долететь. Возвращает, что игра сказала в пути.
fn fly(world: &mut GameWorld) -> Vec<String> {
    push_the_button(world);
    let mut told = Vec::new();
    for _ in 0..990 {
        live(world, STEP);
        told.append(&mut world.said);
    }
    assert!(world.voyage.flight.is_none() && world.room().is_none());
    told
}

/// Отсчёт идёт, а котик уже в кабине: карточка велит держаться и никуда не ведёт. Стрелка к дверце звала его нажать E, и
/// отсчёт обрывался.
#[test]
fn the_countdown_card_leads_nowhere_from_the_cabin() {
    let mut world = ready_rocket();
    push_the_button(&mut world);
    let card = world.now(false).unwrap();
    assert_eq!((card.text.as_str(), card.at), ("Отсчёт: 10…", None));
    assert_eq!(card.detail, "Держись крепче — летим!");
    world.bell_only = true;
    assert!(world.now(false).unwrap().at.is_some());
}

/// У дверцы с камнем в лапе чинят помятое: E — если оно ближе, правая кнопка — если показали на
/// него.
#[test]
fn a_ruin_beside_the_hatch_is_mended() {
    let mut world = ready_rocket();
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    let ruin = Cell {
        x: hatch.x - 2,
        ..hatch
    };
    let [door, spot] = [hatch, ruin].map(|cell| center((cell.x, cell.y)));
    world.build(Machine::Burner, ruin).unwrap();
    let burner = world.building_at(ruin).unwrap();
    world.halt(burner);
    let nowhere = Cell { x: 0, y: 0 };
    let deed = |world: &GameWorld| world.target(nowhere).map(|target| target.deed);

    world.hero.position = door.offset(-18.0, 0.0);
    assert_eq!(deed(&world), Some(Deed::Enter));
    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::STONE, 9);
    assert_eq!(deed(&world), Some(Deed::Repair));
    world.hero.position = door.offset(-8.0, 0.0);
    assert_eq!(deed(&world), Some(Deed::Enter));
    assert_eq!(world.tap(spot, true), Some(Tap::Mend(ruin)));
    assert_eq!(world.tap(door, true), Some(Tap::Use));
}

/// Котолёт готов, и карточка зовёт на борт: E берёт дверцу издали. Тому, что ближе, она уступает, а пока бак пуст, зовёт
/// только вблизи — как в Godot всегда.
#[test]
fn a_ready_rocket_is_boarded_from_two_cells_away() {
    let mut world = ready_rocket();
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    let nowhere = Cell { x: 0, y: 0 };
    let enters = |world: &GameWorld| {
        let target = world.target(nowhere);
        target.is_some_and(|target| target.deed == Deed::Enter)
    };
    let door = center((hatch.x, hatch.y));
    world.hero.position = door.offset(-34., 0.);
    assert!(enters(&world));
    world.bell_only = true;
    assert!(!enters(&world));
    world.bell_only = false;
    let fuel = |world: &mut GameWorld, fuel: f64| {
        world.voyage.rocket.as_mut().unwrap().fuel = fuel;
    };
    fuel(&mut world, 0.4);
    assert!(!enters(&world));
    fuel(&mut world, 1.);

    let chest = Cell {
        x: hatch.x - 3,
        ..hatch
    };
    world.build(Machine::Chest, chest).unwrap();
    assert!(!enters(&world), "сундук ближе");
    world.hero.position = door.offset(-20., 0.);
    assert!(enters(&world));
}

/// Горелки для дуг стоят в двух шагах от котолёта. Показали на горелку — E ей, хоть котик и у самой дверцы.
#[test]
fn a_burner_beside_the_hatch_answers_when_pointed_at() {
    let mut world = ready_rocket();
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    let burner = Cell {
        x: hatch.x - 2,
        ..hatch
    };
    world.build(Machine::Burner, burner).unwrap();
    let deed = |world: &GameWorld, aim| world.target(aim).map(|target| target.deed);
    assert_eq!(deed(&world, burner), Some(Deed::Use));
    assert_eq!(deed(&world, Cell { x: 0, y: 0 }), Some(Deed::Enter));
    world.bell_only = true;
    assert_eq!(deed(&world, burner), Some(Deed::Enter), "так в Godot");
}

/// Котик погиб у самой дверцы, и могилка встала в проёме. Показали на дверцу — войти. Раньше E доставалась надписи, и новичок по
/// пять минут не мог сесть в готовый котолёт.
#[test]
fn a_grave_in_the_hatch_does_not_keep_the_cat_out() {
    let mut world = ready_rocket();
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    world.bury();
    assert_eq!(world.graves[0].cell, hatch);
    let deed = |world: &GameWorld| world.target(hatch).map(|target| target.deed);
    assert_eq!(deed(&world), Some(Deed::Enter));
    world.bell_only = true;
    assert_eq!(
        deed(&world),
        Some(Deed::Enter),
        "в Godot дверца главнее всего"
    );
}

#[test]
fn old_land_waits_and_everything_on_the_cat_flies() {
    let mut world = ready_rocket();
    let (home, seconds) = (world.land.seed, world.clock.seconds);
    give(&mut world, Item::LAMP, 3);
    world.gifts.waits = true;
    world.set_tile(HOME + 20, FLOOR - 3, Tile::STEEL.0);
    let drank = Some(Reply::Fountain(FountainReply::Drank));
    assert_eq!(drink(&mut world), drank);
    beside_the_hatch(&mut world);
    world.set_one_life();
    fly(&mut world);
    assert!(world.gifts.waits, "подарок рассвета ждёт котика, а не край");
    assert_eq!(world.land.biome, Biome::Snow);
    // Одна жизнь летит с ним и помнит, откуда всё началось.
    assert_eq!(world.one_life(), Some(Biome::Meadow));
    assert_ne!(world.land.seed, home);
    assert_eq!(world.bag.count_of(Item::LAMP), 3);
    assert!(world.clock.seconds > seconds + 16.0);
    let is_board = |world: &GameWorld| world.building_at(BOARD).is_some();
    assert!(!is_board(&world));
    // День тот же, и у фонтана Снега котик только намочит лапку.
    let splashed = Some(Reply::Fountain(FountainReply::Splashed));
    assert_eq!(drink(&mut world), splashed);

    // Игру закрыли уже в Снегу: Мурград лежит в том же файле.
    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(
        world.set_course(Biome::Meadow),
        Answer::Course(Biome::Meadow.into())
    );
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert_eq!((world.land.biome, world.land.seed), (Biome::Meadow, home));
    assert!(is_board(&world));
    assert_eq!(world.cells.tile(HOME + 20, FLOOR - 3), Tile::STEEL.0);
    assert_eq!(world.bag.count_of(Item::LAMP), 3);
    assert_eq!(world.voyage.visited, [Biome::Meadow, Biome::Snow]);
}

/// Игра погостила на сервере со всеми краями и вернулась домой. Прежний номер хозяина ждёт её и в краях, которые лежат в
/// файле: прилетела туда — и двор снова её.
#[test]
fn a_yard_in_another_land_is_hers_again_after_the_server() {
    const MURA: i64 = 77;
    let guest = |world: &GameWorld| Guest {
        uid: MURA,
        ..world.guest()
    };
    let mut own = ready_rocket();
    give(&mut own, Item::LAMP, 3);
    let file = decode(&encode(&own.save())).unwrap();
    let mut home = GameWorld::open(file, PLAYER).unwrap();
    home.unix = 1_900_000_000;
    assert!(home.await_settler(home.unix));
    home.open_to_guests(Mode::Text);
    home.join_universe();
    home.join(guest(&own));
    let mut snow = home.open_land(Biome::Snow, None).unwrap();
    let who = snow.join(guest(&own));
    snow.pass_turn(who);
    let (x, y) = cell_of(snow.spawn);
    let mut cells = (3..60).map(|far| Cell { x: x + far, y });
    let chest = cells.find(|&cell| snow.build(Machine::Chest, cell).is_ok());
    let chest = chest.unwrap();
    let owner = |world: &GameWorld| {
        let i = world.building_at(chest)?;
        world.buildings[i].chest.as_ref()?.owner
    };
    assert_eq!(owner(&snow), Some(MURA));
    snow.part(MURA);
    home.part(MURA);
    let mut file = home.save();
    let park = Park {
        id: Biome::Snow.id().into(),
        file: encode(&snow.save()),
        left: home.unix,
    };
    Park::stow([park], &mut file);

    let file = decode(&encode(&file)).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    assert!(world.settle_home(MURA));
    assert_eq!((world.uid, world.bag.count_of(Item::LAMP)), (0, 3));
    let _ = world.set_course(Biome::Snow);
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert_eq!(world.land.biome, Biome::Snow);
    assert_eq!(owner(&world), Some(0));
    assert_eq!(world.bag.count_of(Item::LAMP), 3);
}

/// На сервере мир никуда не улетает: котолёт облетает планету с теми, кто в кабине, и садится на ту же площадку.
#[test]
fn a_server_rocket_flies_around_the_planet_with_whoever_is_aboard() {
    let mut world = ready_rocket();
    let (seed, pad) = (world.land.seed, world.voyage.rocket.as_ref().unwrap().cell);
    world.open_to_guests(Mode::Text);
    for (uid, nick) in [(11, "Мура"), (12, "Пушок")] {
        let mut guest = world.guest();
        (guest.uid, guest.sower.nick) = (uid, nick.into());
        guest.purse = Purse {
            fish: Some(10),
            ..Purse::default()
        };
        world.join(guest);
    }
    world.share_turn();
    assert!(world.can_fly(Biome::Meadow) && !world.can_fly(Biome::Snow));
    world.count_cargo();
    assert!(!world.voyage.cargo.is_empty());
    assert_eq!(world.launch_hitch(), Some(Hitch::Unladen));
    assert_eq!(world.course_words()[0], "Облёт планеты");
    beside_the_hatch(&mut world);
    assert_eq!(world.launch_hitch(), None);

    // Мура сел один, а Пушок остался на земле. Никто никого не ждёт.
    tap(&mut world);
    let corner = world.room().expect("котик в кабине").corner;
    world.hero.position = corner.offset(10.5 * 16.0, -11.0);
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    assert!(world.voyage.countdown.is_some());
    let mut events = std::mem::take(&mut world.voyage.events);
    let mut said = [Vec::new(), Vec::new()];
    let mut seen = [false; 2];
    for _ in 0..990 {
        events.extend(live(&mut world, STEP));
        for who in 0..2 {
            world.pass_turn(who);
            said[who].append(&mut world.said);
            seen[who] |= world.is_in_flight();
        }
        world.share_turn();
    }
    let words = events.into_iter().map(|event| event.words(&world));
    let words: Vec<String> = words.collect();
    assert!(words.contains(&"Облёт планеты! Кто в кабине — летит. 10… 9… 8…".into()));
    assert!(words.contains(&"Посадка! Облетели «Мурград» — и снова дома.".into()));
    assert_eq!(seen, [true, false]);

    assert_eq!((world.land.biome, world.land.seed), (Biome::Meadow, seed));
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.cell, rocket.fuel, rocket.hold), (pad, 0.0, None));
    let done = "Облёт закончен! На борту были: Мура. Каждому — 5 рыбок.";
    for said in &said {
        assert!(said.iter().any(|line| line == done), "{said:?}");
        assert!(said
            .iter()
            .any(|line| line.starts_with("Над краем «Снег» в окно")));
    }
    assert!(world.diary.is_whole(0) && world.diary.parts(1) == 0);
    let fish = [0, 1].map(|who| {
        world.pass_turn(who);
        world.purse.fish.unwrap()
    });
    assert_eq!(fish, [15, 10]);
    world.share_turn();

    // В трюме снова груз, но Мура вышел, и отсчёт без него не начнётся.
    world.hero.position = world.room().unwrap().threshold();
    tap(&mut world);
    beside_the_hatch(&mut world);
    assert!(world.room().is_none() && world.launch_hitch().is_none());
}

/// Задание дня и его счёт летят с котиком: начатое в Мурграде доделывают в Снегу.
#[test]
fn a_task_of_the_day_flies_along() {
    let date = Date::of_world(20261218).unwrap();
    let mut world = pack(prepare_yard(GameWorld::of_day(date, PLAYER)));
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.1);
    beside_the_hatch(&mut world);
    world.note_task(Goal::Seeds);
    fly(&mut world);
    assert_eq!(world.land.biome, Biome::Snow);
    let line = |world: &GameWorld| world.daily_line().unwrap();
    assert_eq!(line(&world), "Задание дня: посади три семечка — 1 из 3.");

    world.note_task(Goal::Seeds);
    world.note_task(Goal::Seeds);
    let done = "Задание дня выполнено: посади три семечка.";
    assert_eq!(line(&world), done);
    world.set_course(Biome::Meadow);
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert_eq!(
        (world.land.biome, line(&world)),
        (Biome::Meadow, done.into())
    );
}

/// Помощь световой мастерской летит с котиком: включена и в другом крае, а шаги не начинаются заново.
#[test]
fn the_workshop_help_flies_along() {
    let mut world = ready_rocket();
    let Cell { x, y } = world.land.camp;
    world.set_tile(x + 2, y - 3, Tile::ROOM_PANEL.0);
    world.set_tile(x - 2, y - 1, Tile::DOOR.0);
    world.show_help(true);
    let step = |world: &mut GameWorld| {
        world.note_guide(false);
        world.now(false).unwrap().text
    };
    assert_eq!(step(&mut world), "Сделай споровую грядку");
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert_eq!(world.land.biome, Biome::Snow);
    let after = step(&mut world);
    assert_eq!(
        after, "Сделай споровую грядку",
        "панель и дверь уже ставили"
    );
    assert_eq!(world.help(), Help::Shown);
}

/// У хозяина помощь включена, у гостя нет, а мир у них один. Край, из которого улетели, ложится в общее
/// состояние, и помощи одного экрана в нём быть не должно (обезьянка, 29.12.2026).
#[test]
fn the_help_of_one_screen_does_not_part_the_worlds() {
    let mut host = ready_rocket();
    let mut guest = GameWorld::from_snapshot(&host.snapshot()).unwrap();
    host.show_help(true);
    host.note_guide(false);
    assert_eq!(host.digest(), guest.digest());
    for world in [&mut host, &mut guest] {
        fly(world);
    }
    assert_eq!(host.land.biome, Biome::Snow);
    assert_eq!(host.digest(), guest.digest(), "миры разошлись в полёте");
}

#[test]
fn a_land_grows_while_the_cat_is_in_another() {
    const NOON: i64 = 1_798_000_000;
    const RESTED: &str = "Пока тебя не было, этот край отдохнул. Дней прошло: ";
    let mut world = ready_rocket();
    world.unix = NOON;
    let is_rest = |line: &String| line.starts_with(RESTED);
    assert!(!fly(&mut world).iter().any(is_rest), "в Снегу ещё не были");

    // Игру закрыли в Снегу и открыли через час. Дом всё это время ждал, а со Снегом расстались только что.
    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    world.unix = NOON + 3600;
    world.set_course(Biome::Meadow);
    beside_the_hatch(&mut world);
    let told = fly(&mut world);
    let rested: Vec<_> = told.iter().filter(|line| is_rest(line)).collect();
    assert_eq!(rested, [&format!("{RESTED}12.")]);

    let snow = world.rest.get("parked").unwrap().int("snow", 0);
    assert_eq!(snow, NOON + 3600, "край помнит, когда из него улетели");
}

#[test]
fn flat_ground_and_the_home_canvas_travel_both_ways() {
    let flat = GameWorld::new_flat_workshop(4242, Biome::Meadow, PLAYER, 1);
    let mut world = pack(prepare_yard(flat));
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.1);
    beside_the_hatch(&mut world);
    world.set_tile(HOME + 20, FLOOR - 3, Tile::STEEL.0);
    // У чужого края тот же дом, но обычный рельеф. Брать его вместо площадки нельзя.
    let mut foreign = GameWorld::new(7, Biome::Snow, PLAYER);
    foreign.home = world.home;
    let mut parks = Variant::Nil;
    parks.set("snow", encode(&foreign.save()));
    world.rest.set("parks", parks);
    let profile = GameWorld::flat_text(Biome::Meadow);
    fly(&mut world);
    assert!(world.is_workshop() && world.land.resort.is_none());
    assert_eq!(world.land.biome, Biome::Snow);
    assert_eq!(world.land.seed, Biome::Snow.seed(4242));
    assert_eq!(world.save().text("world_pack", ""), profile);

    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert!(world.land.resort.is_none());
    assert_eq!(
        world.set_course(Biome::Meadow),
        Answer::Course(Biome::Meadow.into())
    );
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert!(world.is_workshop() && !world.land.has_yard);
    assert_eq!(world.land.biome, Biome::Meadow);
    assert_eq!(world.save().text("world_pack", ""), profile);
    assert_eq!(world.cells.tile(HOME + 20, FLOOR - 3), Tile::STEEL.0);
}

/// Файл мира рассказывает об одном крае. В остальных всё как обычно, а дома котика ждёт тот же мир.
#[test]
fn a_rocket_leaves_a_world_with_a_file_for_the_usual_lands() {
    let file = WorldFile::read(include_str!("../../worlds/star_garden.json")).unwrap();
    let mut world = pack(prepare_yard(file.found(4242, PLAYER)));
    world.title.clone_from(&file.title);
    let left = world.bag.add(&world.catalog, Stack::new(Item::CUSTOM_0, 5));
    assert!(left.is_empty());
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.1);
    beside_the_hatch(&mut world);
    let own = |world: &GameWorld| {
        let names = [0, 2, 4].map(|npc| world.npc_name(npc).to_owned());
        let looks = [0, 2, 4].map(|npc| world.villagers[npc].body.look);
        let rules = (world.rules(), world.clock.length, world.traits);
        (names, looks, rules, world.land.surface)
    };
    let home = own(&world);
    let recipes = world.catalog.recipes().to_vec();
    fly(&mut world);

    let is_usual = |world: &GameWorld| {
        let snow = World::visit(4242, Biome::Snow.seed(4242), Biome::Snow);
        assert_eq!(world.land.biome, Biome::Snow);
        assert!(world.land.surface == snow.surface && world.land.resort.is_some());
        assert_eq!((world.rules(), world.clock.length), (Rules::default(), 1.));
        assert_eq!(world.traits.world_gravity, 1.);
        assert_eq!(world.npc_name(0), NPCS[0].name);
        // Свои блоки и рецепты котик привёз с собой.
        let brick = world.catalog.item_name(Item::CUSTOM_0);
        assert_eq!(
            (brick, world.bag.count_of(Item::CUSTOM_0)),
            ("Розовый кафель", 5)
        );
        assert_eq!(world.catalog.recipes(), recipes);
        // И помнит, что дом у него в саду.
        let place = |land: Biome| world.port_name(land.into());
        let names = [Biome::Meadow, Biome::Snow].map(place);
        assert_eq!(names, ["Звёздный сад", "Снег"]);
        assert_eq!(world.sighting(Biome::Meadow).name, "Звёздный сад");
    };
    is_usual(&world);
    world.set_tile(HOME, 8, Tile::CUSTOM_0.0);
    let saved = encode(&world.save());
    let mut world = GameWorld::open(decode(&saved).unwrap(), PLAYER).unwrap();
    is_usual(&world);
    assert_eq!(world.cells.tile(HOME, 8), Tile::CUSTOM_0.0);

    world.set_course(Biome::Meadow);
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert!(own(&world) == home);
    world.title = "Мой сад".into();
    assert_eq!(world.port_name(Biome::Meadow.into()), "Мурград");
}

/// История живёт в Мурграде, и дорога туда открыта из любого края, даже из последнего. Долетел — вечером стучат.
#[test]
fn a_game_from_another_land_finds_its_way_to_the_story() {
    let home: Port = Biome::Meadow.into();
    for land in [Biome::Snow, Biome::Bones] {
        let mut world = GameWorld::new(4242, land, PLAYER);
        assert_eq!((world.course(), world.can_fly(home)), (Some(home), true));
        let seen = world.sighting(Biome::Meadow);
        assert!(seen.is_known && seen.story.contains("Там Большое дерево"));
        world.bell_only = true;
        assert!(!world.can_fly(home), "в Godot её нет");
    }
    let mut world = from_bones(Biome::Meadow, KnockStage::Quiet);
    assert!(world.land.has_yard);
    let call = "Колокольчик у Большого дерева зазвонил сам";
    let told = first_evening(&mut world);
    assert!(told.iter().any(|line| line.starts_with(call)), "{told:?}");
    // Отсюда — назад, в Костяной край, и дальше по порядку, как в любой игре.
    let open = Biome::ALL.into_iter().filter(|&land| world.can_fly(land));
    assert_eq!(open.collect::<Vec<_>>(), [Biome::Snow, Biome::Bones]);
}

/// Дома котолёт садится на батут у лагеря. Пока он там стоит, резина под ним не пружинит: прыгнешь у дверцы — и не
/// улетишь выше домика. И Пушок о батуте молчит. А без котолёта батут снова батут.
#[test]
fn the_rocket_presses_the_trampoline_it_stands_on() {
    let mut world = from_bones(Biome::Meadow, KnockStage::Quiet);
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    assert_eq!(pad.x, world.land.camp.x - 16);
    assert_eq!(Tile(world.cells.tile(pad.x, pad.y + 1)), Tile::RUBBER);

    let floor = center((pad.x, pad.y)).offset(0., -3.);
    // Прыжок держат шесть секунд. На сколько клеток котик поднялся?
    let jump = |world: &mut GameWorld| {
        world.hero.teleport(floor);
        live(world, 0.3);
        let mut top = world.hero.position.y();
        for _ in 0..360 {
            let mut input = Input::default();
            input.keys.jump = true;
            world.play(input);
            top = top.min(world.hero.position.y());
        }
        (floor.y() - top) / 16.
    };
    assert!(jump(&mut world) < 4.);
    world.bell_only = true;
    assert!(jump(&mut world) > 8., "в Godot пружинит и под котолётом");
    world.bell_only = false;

    let tips = |world: &mut GameWorld| -> Vec<String> {
        give(world, Item::APPLE, 1);
        let mut told = (0..9).filter_map(|_| world.ask_neighbour());
        let _ = told.by_ref().take(2).count();
        told.collect()
    };
    let is_trampoline = |line: &String| line.starts_with("Видишь батут");
    let told = tips(&mut world);
    assert!(
        told.len() == 7 && !told.iter().any(is_trampoline),
        "{told:?}"
    );
    world.voyage.rocket = None;
    assert!(tips(&mut world).iter().any(is_trampoline));
    assert!(jump(&mut world) > 8.);
}

/// Игру начали в Костяном краю, дошли там до этого места истории — и улетели.
fn from_bones(to: Biome, stage: KnockStage) -> GameWorld {
    let mut world = prepare_yard(GameWorld::new(4242, Biome::Bones, PLAYER));
    if to == Biome::Meadow {
        assert_eq!(world.course_words()[0], "Летим в «Мурград»");
    } else {
        // Здесь котик уже бывал, а дома ещё нет.
        world.voyage.visited.push(to);
        world.set_course(to);
    }
    if stage > KnockStage::Quiet {
        // Первый вечер прошёл ещё в Костяном краю.
        let is_call = |line: &String| line.starts_with("Под лапами кто-то стучит");
        assert!(first_evening(&mut world).iter().any(is_call));
        assert_eq!(world.knock.stage, KnockStage::Called);
        (world.clock.day, world.clock.time) = (world.clock.day + 1, 0.3);
        world.knock.stage = stage;
    }
    let store = chest(&mut world, 1);
    let list = world.voyage.cargo.iter().map(|line| (line.item, line.need));
    let list: Vec<_> = list.collect();
    for (slot, (item, need)) in list.into_iter().enumerate() {
        cells(&mut world, store)[slot] = Stack::new(item, need);
    }
    assert_eq!(live(&mut world, 0.5), [VoyageEvent::Ready(false)]);
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.1);
    beside_the_hatch(&mut world);
    fly(&mut world);
    assert_eq!(world.land.biome, to);
    assert!(world.voyage.visited.contains(&Biome::Bones));
    world
}

/// Что говорит первый вечер.
fn first_evening(world: &mut GameWorld) -> Vec<String> {
    world.clock.time = DUSK_START;
    let mut told = Vec::new();
    for _ in 0..180 {
        live(world, STEP);
        told.append(&mut world.said);
    }
    told
}

/// Стук услышали в другом краю, а дома история идёт дальше: зовёт уже колокольчик, и подарок ждёт под ним.
#[test]
fn the_story_goes_on_at_home_from_the_same_place() {
    let mut called = from_bones(Biome::Meadow, KnockStage::Called);
    let told = first_evening(&mut called);
    let again = "Снизу опять стучат: два раза коротко, один длинно. Ответь — позвони в колокольчик";
    assert!(told.iter().any(|line| line.starts_with(again)), "{told:?}");
    assert_eq!(called.bell_hint(), Some("[E] — ответить на стук"));

    let mut gift = from_bones(Biome::Meadow, KnockStage::Gift);
    assert!(!gift.clock.is_night());
    live(&mut gift, 1.);
    assert_eq!(gift.knock.stage, KnockStage::Gift);
    assert_eq!(gift.bell_hint(), Some("[E] — взять подарок снизу"));

    // Росток уже взят — второго не будет ни дома, ни в другом краю.
    for land in [Biome::Meadow, Biome::Snow] {
        let mut done = from_bones(land, KnockStage::Done);
        let told = first_evening(&mut done);
        let is_quiet = told.iter().all(|line| !line.contains("стуч"));
        assert!(is_quiet, "{told:?}");
        assert_eq!(done.knock.stage, KnockStage::Done);
    }
}

#[test]
fn land_of_another_game_is_built_anew() {
    let file = encode(&ready_rocket().save());
    let foreign = GameWorld::new(7, Biome::Snow, PLAYER);
    for park in [encode(&foreign.save()), b"GCSV".to_vec()] {
        let mut save = decode(&file).unwrap();
        let mut parks = Variant::Nil;
        parks.set("snow", park);
        save.data.set("parks", parks);
        let mut world = GameWorld::open(save, PLAYER).unwrap();
        beside_the_hatch(&mut world);
        fly(&mut world);
        assert_eq!(world.land.biome, Biome::Snow);
        assert_ne!(world.land.seed, foreign.land.seed);
    }
}

#[test]
fn button_names_what_is_missing_one_by_one() {
    let mut world = ready_rocket();
    assert_eq!(world.launch_hitch(), None);
    world.voyage.rocket.as_mut().unwrap().fuel = 0.5;
    assert_eq!(world.launch_hitch(), Some(Hitch::Dry(0, 6)));
    world.voyage.rocket.as_mut().unwrap().hold = None;
    let empty = Hitch::Empty(Biome::Snow.into());
    assert_eq!(world.launch_hitch(), Some(empty));
    let Cell { x, y } = world.voyage.rocket.as_ref().unwrap().cell;
    world.set_tile(x, y - 9, Tile::STONE.0);
    assert_eq!(world.launch_hitch(), Some(Hitch::Covered));
    world.voyage.rocket.as_mut().unwrap().build = 0.5;
    assert_eq!(world.launch_hitch(), Some(Hitch::Unbuilt));
}
