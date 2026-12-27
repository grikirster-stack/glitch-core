//! Ручной червь: нора, кормушка, ящик и рейсы между ними. С игрой их сверяет examples/verify_worm.rs.
use mur_glitch_core::{
    body::center,
    catalog::{
        balance::{PET_REST, PET_TRIPS},
        Item, Machine,
    },
    drops::Drop,
    inventory::Stack,
    skills::{Skill, Skills},
    terrain::Biome,
    world::{
        save,
        worm::{Lack, Mood},
        Command, Deed, Denial, GameWorld, Player, RequestOp, Unready, Work, Worm,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const HOME: Cell = Cell { x: 200, y: 12 };
/// Клетки построек, считая от норы.
const FEEDER: i32 = 2;
const BOX: i32 = -2;
/// Каким по счёту в ящике идёт железо: до него нужен Каменный зуб.
const IRON: usize = 5;
/// Червь отдохнул и решил, идти ли ему. С запасом: секунды складываются из шагов неточно.
const REST: f64 = PET_REST + 0.1;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME.x + right,
        ..HOME
    }
}

/// Нора в небе, рядом кормушка с такими лакомствами и ящик. `lodger` — кличка червя и его рейсы.
fn yard(lodger: Option<(u8, i64)>, treats: &[Item]) -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.bag.slots.fill(Stack::EMPTY);
    for (kind, right) in [
        (Machine::WormBurrow, 0),
        (Machine::WormFeeder, FEEDER),
        (Machine::RequestBox, BOX),
    ] {
        world.build(kind, at(right)).unwrap();
    }
    for building in &mut world.buildings {
        match &mut building.work {
            Work::Burrow(home) => {
                home.worm = lodger.map(|(name, trips)| {
                    let mut worm = Worm::new(name);
                    worm.trips = trips;
                    worm
                });
            }
            Work::Feeder(feeder) => feeder.stock = treats.to_vec(),
            _ => {}
        }
    }
    world
}

fn find(world: &GameWorld, right: i32) -> usize {
    world.building_at(at(right)).unwrap()
}

fn worm(world: &GameWorld) -> &Worm {
    let homes = (0..world.buildings.len()).filter_map(|i| world.burrow(i));
    homes.filter_map(|home| home.worm.as_ref()).next().unwrap()
}

/// Прожить столько секунд и собрать всё, что игра сказала.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds * 60.0).ceil() as usize {
        world.step();
        said.append(&mut world.said);
    }
    said
}

/// Взять вещь в лапу и нажать E у этой постройки. Возвращает, что она ответила.
fn press(world: &mut GameWorld, right: i32, held: Stack) -> String {
    world.said.clear();
    world.bag.slots[world.bag.selected] = held;
    world.hero.position = center((HOME.x + right, HOME.y - 1));
    assert_eq!(world.target(at(right)).unwrap().deed, Deed::Use);
    world.touch(at(right), true);
    world.touch(at(right), false);
    std::mem::take(&mut world.said).join(" ")
}

fn one(item: Item) -> Stack {
    Stack::new(item, 1)
}

/// Повернуть ящик на железо.
fn ask_for_iron(world: &mut GameWorld) {
    for _ in 0..IRON {
        world.turn(find(world, BOX)).unwrap();
    }
}

#[test]
fn the_worm_eats_goes_down_and_brings_what_the_box_asks() {
    let mut world = yard(Some((0, 0)), &[Item::CHERRY, Item::APPLE]);
    live(&mut world, REST);
    let trip = worm(&world);
    assert_eq!((trip.mood, trip.cargo), (Mood::Away, Item::COAL));
    let feeder = find(&world, FEEDER);
    assert_eq!(world.feeder(feeder).unwrap().stock, [Item::APPLE]);
    let hint = world.pet_hint(find(&world, 0)).unwrap();
    assert_eq!(hint, "[E] — Буся в рейсе, ещё 60 с");

    let said = live(&mut world, PET_TRIPS[0]);
    let first = "Буся вернулся из первого рейса: Уголь × 4. Загляни в ящик червя!";
    assert_eq!(said, [first]);
    let request = world.request_box(at(BOX)).unwrap();
    assert_eq!(request.count_of(Item::COAL), 4);
    assert_eq!((worm(&world).mood, worm(&world).trips), (Mood::Home, 1));

    // Лакомство осталось одно: после второго рейса червь засыпает и зовёт хозяина, но только раз.
    let said = live(&mut world, 2.0 * PET_TRIPS[0]);
    let hungry = "Буся проголодался и уснул. Положи лакомство в кормушку у норы.";
    assert_eq!(said, [hungry]);
    assert_eq!((worm(&world).mood, worm(&world).trips), (Mood::Sleeps, 2));
    assert_eq!(world.farm_board().calls().count(), 1);
    let said = press(&mut world, FEEDER, Stack::new(Item::COCONUT, 3));
    assert_eq!(said, "В кормушке 3 из 8.");
    assert!(world.bag.selected_stack().is_empty());
    live(&mut world, 1.1);
    assert_eq!(worm(&world).mood, Mood::Away);
}

#[test]
fn the_worm_rests_while_the_box_has_enough() {
    let mut world = yard(Some((1, 0)), &[Item::APPLE; 8]);
    let cell = at(BOX);
    let op = RequestOp::Keep { cargo: 0, up: true };
    world.fulfil(Command::Request { cell, op });
    world.put_request(cell, Item::COAL, 8);
    live(&mut world, REST);
    let lack = worm(&world).lack;
    assert_eq!(lack, Some(Lack::Nothing), "до десяти меньше целого груза");
    assert_eq!(world.farm_board().calls().count(), 0, "это не затор");

    let mut world = yard(Some((1, 0)), &[Item::APPLE; 8]);
    let full = find(&world, BOX);
    let slots = &mut world.buildings[full].chest.as_mut().unwrap().slots;
    slots.fill(Stack::new(Item::STONE, 99));
    live(&mut world, REST);
    assert_eq!(worm(&world).lack, Some(Lack::Room));
    assert_eq!(world.farm_board().calls().count(), 1);
    let feeder = world.feeder(find(&world, FEEDER)).unwrap();
    assert_eq!(feeder.stock.len(), 8, "зря лакомство не съедено");
}

#[test]
fn iron_lies_deeper_than_a_small_worm_digs() {
    let mut world = yard(Some((2, 19)), &[Item::APPLE; 8]);
    ask_for_iron(&mut world);
    // Хозяин прочёл это, пока крутил ящик, и червь о том же молчит.
    let note = world.request_turned_note(at(BOX));
    assert_eq!(
        note[1],
        "Каменный зуб впору червю 2-го уровня: Бублик подрастёт через 1 рейс."
    );
    assert!(live(&mut world, REST).is_empty());
    assert_eq!(worm(&world).lack, Some(Lack::Gear));
    let small = press(&mut world, 0, one(Item::WORM_TOOTH));
    assert_eq!(
        small,
        "Бублик ещё мал для этого: каменный зуб впору червю 2-го уровня. До роста рейсов: 1."
    );
    assert_eq!(world.bag.selected_stack(), one(Item::WORM_TOOTH));

    let mut world = yard(Some((2, 60)), &[Item::APPLE; 8]);
    let said = press(&mut world, 0, one(Item::WORM_TOOTH));
    assert_eq!(
        said,
        "Бублик надел каменный зуб! Теперь в ящике червя можно выбрать: железная руда."
    );
    press(&mut world, 0, one(Item::WORM_DRILL));
    assert_eq!(worm(&world).gear, 2);
    assert_eq!(world.bag.count_of(Item::WORM_TOOTH), 1, "зуб вернулся");
    ask_for_iron(&mut world);
    live(&mut world, REST);
    let trip = worm(&world);
    assert_eq!((trip.cargo, trip.mood), (Item::IRON_ORE, Mood::Away));
    assert!(trip.timer > PET_TRIPS[0], "за железом идут дольше");
}

#[test]
fn the_second_press_moves_the_worm_to_another_burrow() {
    let mut world = yard(Some((3, 25)), &[]);
    world.skills.set(Skill::Worms, 1);
    world.build(Machine::WormBurrow, at(4)).unwrap();
    let asks = press(&mut world, 4, Stack::EMPTY);
    assert_eq!(
        asks,
        "Нора ждёт нового червя. Переселить сюда Пончик — нажми E ещё раз."
    );
    assert!(world.burrow(find(&world, 4)).unwrap().worm.is_none());
    let done = press(&mut world, 4, Stack::EMPTY);
    assert_eq!(done, "Пончик переехал в эту нору!");
    assert!(world.burrow(find(&world, 0)).unwrap().worm.is_none());
    let home = world.burrow(find(&world, 4)).unwrap();
    assert_eq!(home.worm.as_ref().unwrap().trips, 25);
    world.pick_up(find(&world, 0)).unwrap();
}

#[test]
fn a_lodger_keeps_its_burrow_and_an_empty_one_returns_the_scales() {
    let mut world = yard(Some((4, 0)), &[]);
    let home = find(&world, 0);
    assert_eq!(world.pick_up(home), Err(Denial::Inhabited(4)));
    assert!(!world.damage(home, 1e6, 0.0));

    let mut world = yard(None, &[]);
    for (count, name) in ["цветы у входа", "фонарик"].iter().enumerate() {
        let said = press(&mut world, 0, one(Item::WORM_SCALE));
        assert_eq!(said, format!("Нора украшена: {name} ({} из 4).", count + 1));
    }
    let said = press(&mut world, 0, Stack::EMPTY);
    assert!(said.starts_with("Нора пуста."), "{said}");
    world.pick_up(find(&world, 0)).unwrap();
    let scales: Vec<Stack> = world.drops.list.iter().map(|drop| drop.stack).collect();
    assert_eq!(scales, [Stack::new(Item::WORM_SCALE, 2)]);
}

#[test]
fn the_feeder_picks_treats_beside_it() {
    let mut world = yard(None, &[Item::PIE; 6]);
    let lay = |world: &mut GameWorld, item, right: i32, count| {
        let mut drop = Drop::new(Stack::new(item, count), center((HOME.x + right, HOME.y)));
        drop.grounded = true;
        world.drops.restore(drop);
    };
    lay(&mut world, Item::CHERRY, FEEDER + 1, 5);
    lay(&mut world, Item::APPLE, FEEDER + 3, 5);
    lay(&mut world, Item::COAL, FEEDER, 5);
    live(&mut world, 1.0);
    let feeder = world.feeder(find(&world, FEEDER)).unwrap();
    assert_eq!(feeder.stock[6..], [Item::CHERRY; 2]);
    let left = world.drops.list.iter().map(|drop| drop.stack.count);
    assert_eq!(
        left.collect::<Vec<_>>(),
        [3, 5, 5],
        "остальное не влезло или далеко"
    );
}

#[test]
fn the_worm_works_while_nobody_plays() {
    let mut world = yard(Some((5, 18)), &[Item::APPLE; 5]);
    world.plants.clear();
    let promise = world.away_promise();
    let trips = "Пока тебя нет, мир не замрёт: Шуршик сходит в рейсы (лакомств: 5)";
    assert!(promise.starts_with(trips), "{promise}");
    let home = world.come_back(4000.0, false).unwrap();
    let farm = home.farm.as_ref().unwrap();
    let [outing] = farm.worms[..] else {
        panic!("червь один");
    };
    assert_eq!(
        (outing.name, outing.trips, outing.grew, outing.lack),
        ("Шуршик", 5, true, Some(Lack::Food))
    );
    let news = home.news.iter().map(|news| news.words.as_str());
    let news: Vec<&str> = news.skip(1).take(4).collect();
    assert_eq!(
        news,
        [
            "В сундуках прибавилось: уголь × 23.",
            "Шуршик сходил в рейсы: 5.",
            "Шуршик проголодался и уснул — положи лакомства в кормушку.",
            "Шуршик подрос — теперь носит больше!",
        ]
    );
    let ask = "Кормушка пуста: положи лакомства — и Шуршик будет ходить в рейсы без тебя.";
    assert!(world.away_promise().ends_with(ask));
}

#[test]
fn trips_teach_to_keep_more_worms() {
    let mut world = yard(Some((6, 39)), &[Item::APPLE]);
    world.purse.fish = Some(1000);
    let short = Unready::Trips { need: 40, done: 39 };
    assert_eq!(world.can_learn(Skill::Worms), Err(short));
    live(&mut world, REST + PET_TRIPS[0]);
    assert_eq!((world.worm_trips(), world.worm_limit()), (40, 1));
    world.learn(Skill::Worms).unwrap();
    assert_eq!(world.worm_limit(), 2);
}

#[test]
fn the_file_and_the_snapshot_remember_the_trip() {
    let mut world = yard(Some((7, 30)), &[Item::PIE, Item::MUSHROOM]);
    live(&mut world, REST + 20.0);
    let i = find(&world, 0);
    let file = save::encode(&world.save());
    let again = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(
        again.burrow(i).unwrap().numbers(),
        world.burrow(i).unwrap().numbers()
    );
    assert_eq!(again.feeder(i + 1).unwrap().stock, [Item::MUSHROOM]);
    let mut again = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    live(&mut world, PET_TRIPS[0]);
    live(&mut again, PET_TRIPS[0]);
    assert_eq!(again.burrow(i), world.burrow(i));
    // С пирогом груза в полтора раза больше.
    let request = world.request_box(at(BOX)).unwrap();
    assert_eq!(request.count_of(Item::COAL), 7);
}
