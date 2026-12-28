//! Работники, копилки и кошелёк глазами игрока. Полная сверка с Godot — examples/verify_work.rs и
//! verify_phantom.rs.
use mur_glitch_core::{
    beams::{Device, RED},
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    night::Shadow,
    skills::Skills,
    terrain::Biome,
    world::{
        work::{Duty, Job, Trade, Why},
        Denial, GameWorld, Input, KnockStage, Mood, Player, Purse, Reply, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол двора в небе и столбец, где стоит котик.
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Двор, на котором ничего нет. Утро второго дня, в кошельке три рыбки, а на стук уже ответили:
/// колокольчик никого не зовёт.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = center((HOME, FLOOR - 1)).offset(0., -3.);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.knock.stage = KnockStage::Done;
    world.take_purse(purse(3), 7);
    world.step();
    world
}

fn purse(fish: i64) -> Purse {
    Purse {
        fish: Some(fish),
        ..Purse::default()
    }
}

fn build(world: &mut GameWorld, kind: Machine, right: i32) -> usize {
    world.build(kind, at(right)).expect("место свободно");
    world.building_at(at(right)).unwrap()
}

/// Копилка со столькими рыбками.
fn bank(world: &mut GameWorld, right: i32, fish: i32) -> usize {
    let i = build(world, Machine::Pail, right);
    let Work::Pail(pail) = &mut world.buildings[i].work else {
        panic!("это копилка")
    };
    pail.fish = fish;
    i
}

fn fish(world: &GameWorld, pail: usize) -> i32 {
    world.pail(pail).unwrap().fish
}

/// Котика расколдовали рядом с героем. Возвращает его место.
fn hire(world: &mut GameWorld) -> usize {
    let (place, words) = world.hire(world.hero.position);
    place.expect(&words)
}

fn stock(world: &mut GameWorld, chest: usize, stacks: &[(Item, u32)]) {
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots.fill(Stack::EMPTY);
    for (slot, &(item, count)) in slots.iter_mut().zip(stacks) {
        *slot = Stack::new(item, count);
    }
}

fn stored(world: &GameWorld, chest: usize, item: Item) -> u32 {
    let slots = &world.buildings[chest].chest.as_ref().unwrap().slots;
    let same = slots.iter().filter(|slot| slot.item == item);
    same.map(|slot| slot.count).sum()
}

/// Прожить столько секунд. Ответ — всё, что за это время сказало хозяйство.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP) as usize {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    said
}

/// Проспать до рассвета и пожить ещё столько секунд. Ответ — слова о хозяйстве, без зазывалы
/// из лавки разведчика, котёнка и налёта.
fn dawn(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let day = world.clock.day;
    world.clock.time = 0.03;
    let mut said = Vec::new();
    while world.clock.day == day {
        said.append(&mut live(world, STEP * 1.5));
        assert!(world.clock.time < 0.1, "рассвет не наступил");
    }
    said.append(&mut live(world, seconds));
    let others = ["Лавка в Мурграде", "Мяу-мяу! ", "Налёт с "];
    said.retain(|words| !others.iter().any(|other| words.starts_with(other)));
    said
}

fn duty(world: &GameWorld, place: usize) -> (Duty, Option<Why>) {
    let place = world.workplace(place).unwrap();
    (place.duty, place.why)
}

/// Подойти, взять вещь в лапу и нажать E. Ответ — что сказало хозяйство.
fn press_e(world: &mut GameWorld, cell: Cell, held: Stack) -> (Option<Reply>, Vec<String>) {
    world.hero.position = center((cell.x, cell.y)).offset(16., -3.);
    world.bag.slots[world.bag.selected] = held;
    world.touch(cell, false);
    world.said.clear();
    let reply = world.touch(cell, true);
    (reply, std::mem::take(&mut world.said))
}

/// Тележка, сундук за ней и горелка перед ней.
fn track(world: &mut GameWorld) -> [usize; 3] {
    [
        (Machine::Chest, 2),
        (Machine::Cart, 3),
        (Machine::Burner, 6),
    ]
    .map(|(kind, right)| build(world, kind, right))
}

/// Возчик берёт из сундука то, что горелка сожжёт, а в окне образца можно выбрать что-то одно.
#[test]
fn a_carter_feeds_the_burner_from_the_chest() {
    let mut world = yard();
    let [chest, cart, burner] = track(&mut world);
    stock(&mut world, chest, &[(Item::STONE, 5), (Item::COAL, 8)]);
    assert_eq!(hire(&mut world), cart);
    live(&mut world, 1.5);
    let cargo = |world: &GameWorld| match world.workplace(cart).unwrap().job {
        Job::Cart(cart) => cart.cargo,
        _ => panic!("это тележка"),
    };
    assert_eq!(duty(&world, cart), (Duty::Works, None));
    assert_eq!(cargo(&world), Stack::new(Item::COAL, 4), "за раз — четыре");
    live(&mut world, 20.);
    let left = [Item::COAL, Item::STONE].map(|item| stored(&world, chest, item));
    assert_eq!(left, [0, 5], "камень не горит");
    let Work::Burner(flame) = &world.buildings[burner].work else {
        panic!("это горелка")
    };
    assert!(flame.left > 0. && flame.fuel.iter().any(|stack| stack.item == Item::COAL));
    assert_eq!(world.workplace(cart).unwrap().moved, 8);
    assert_eq!(world.note_over(cart), Some("нечего везти"));

    // В лапе пусто — E открывает список, а с рудой из сундука выбирает её сразу.
    stock(&mut world, chest, &[(Item::COAL, 8), (Item::COPPER_ORE, 2)]);
    let (reply, _) = press_e(&mut world, at(3), Stack::EMPTY);
    assert_eq!(reply, Some(Reply::Foreign(at(3))));
    let choices = world.sample_choices(cart);
    assert_eq!(choices, [Item::NONE, Item::COAL, Item::COPPER_ORE]);
    let (reply, said) = press_e(&mut world, at(3), Stack::new(Item::COPPER_ORE, 1));
    assert!(reply.is_none() && said[0].starts_with("Тележка возит только: "));
    live(&mut world, 15.);
    let left = [Item::COAL, Item::COPPER_ORE].map(|item| stored(&world, chest, item));
    assert_eq!(left, [8, 0]);
    assert_eq!(
        world.choose_sample(cart, Item::NONE),
        "Тележка снова возит всё подряд."
    );
    let same = world.choose_sample(cart, Item::NONE);
    assert_eq!(same, "Тележка и так возит всё подряд.");
}

/// Жребий выпал на Уголька, а так зовут разведчика из деревни. Работник возьмёт имя следующее.
#[test]
fn a_worker_is_no_namesake_of_a_villager() {
    let mut world = yard();
    build(&mut world, Machine::Cart, 3);
    let (x, y) = cell_of(world.hero.position);
    world.crew.freed = -(i64::from(x) * 31 + i64::from(y) * 17);
    let (_, words) = world.hire(world.hero.position);
    assert!(words.starts_with("Тишка остался работать"), "{words}");
}

/// Корзине нужны сундук и дерево. Сборщик трясёт яблоню и несёт яблоки домой.
#[test]
fn a_picker_carries_apples_to_the_chest() {
    let mut world = yard();
    let basket = build(&mut world, Machine::Basket, 2);
    let hint = |world: &GameWorld| world.place_hint(basket).unwrap();
    assert_eq!(hint(&world), "Корзина: поставь сундук рядом");
    let chest = build(&mut world, Machine::Chest, 1);
    assert_eq!(hint(&world), "Корзина: рядом нет деревьев и кустов");
    world.set_tile(HOME + 6, FLOOR, Tile::GRASS.0);
    world.bag.slots[world.bag.selected] = Stack::new(Item::SEED_APPLE, 1);
    world.sow_held(at(6)).unwrap();
    assert_eq!(hint(&world), "Корзина ждёт котика-ниндзя");
    assert_eq!(hire(&mut world), basket);
    live(&mut world, 1.5);
    assert_eq!(duty(&world, basket), (Duty::Idle, Some(Why::Nothing)));
    assert_eq!(world.note_over(basket), Some("плоды зреют"));

    world.clock.seconds += 400.;
    world.plants.last_mut().unwrap().fruit = 2;
    live(&mut world, 1.5);
    let stand = world.workplace(basket).unwrap().stand;
    assert!(stand.walks && !stand.returns && stand.facing == 1);
    live(&mut world, 8.);
    assert_eq!(stored(&world, chest, Item::APPLE), 2);
    assert_eq!(world.plants.last().unwrap().fruit, 0);
}

/// Заказали зеркало, а стекла на него нет. Ящик сам дописывает строку, мастер делает стекло, а из
/// него и слитков — зеркало. Заказ набран — второго зеркала он не делает.
#[test]
fn a_crafter_fills_the_order_and_its_supplies() {
    let mut world = yard();
    let [chest, bench, boxed] = [
        (Machine::Chest, 1),
        (Machine::Bench, 3),
        (Machine::OrderBox, 5),
    ]
    .map(|(kind, right)| build(&mut world, kind, right));
    let goods = [(Item::SAND, 20), (Item::COPPER_INGOT, 10)];
    stock(&mut world, chest, &goods);
    for item in [Item::SAND, Item::COPPER_INGOT, Item::GLASS] {
        world.bag.seen.insert(item); // по находкам открываются рецепты
    }
    let said = world.choose_sample(bench, Item::MIRROR);
    assert!(
        said.contains("Мастеру нужно: медный слиток × 2 и стекло"),
        "{said}"
    );
    let said = world.choose_sample(bench, Item::GLASS);
    assert!(said.contains("в очереди под номером 2"), "{said}");
    world.choose_order(boxed, 0, Item::MIRROR);
    while world.buildings[boxed].orders().unwrap().rows[0]
        .unwrap()
        .count
        > 1
    {
        world.step_order(boxed, 0, false);
    }
    let (place, words) = world.hire(center((at(3).x, at(3).y)));
    assert_eq!(place, Some(bench), "{words}");
    live(&mut world, 3.);
    let helps = world.buildings[boxed].orders().unwrap().rows[1].unwrap();
    assert_eq!(
        (helps.item, helps.count, helps.auto),
        (Item::GLASS, 1, true)
    );
    assert_eq!(world.bench(bench).unwrap().sample, Item::GLASS);
    live(&mut world, 45.);
    assert_eq!(stored(&world, boxed, Item::MIRROR), 1);
    let left = goods.map(|(item, _)| stored(&world, chest, item));
    assert_eq!(
        left,
        [16, 8],
        "стекло никто не заказывал, его мастер делает про запас"
    );
    let orders = world.buildings[boxed].orders().unwrap();
    assert_eq!(orders.rows[1..], [None; 3], "свою строку ящик стёр");
    world.choose_sample(bench, Item::GLASS);
    live(&mut world, 20.);
    assert_eq!(duty(&world, bench), (Duty::Idle, Some(Why::Done)));
}

/// Лесоруб рубит взрослое дерево, сажает на его месте семечко и несёт брёвна в сундук.
#[test]
fn a_feller_leaves_a_sapling_behind() {
    let mut world = yard();
    let chest = build(&mut world, Machine::Chest, 1);
    let stump = build(&mut world, Machine::Lumber, 2);
    world.set_tile(HOME + 6, FLOOR, Tile::GRASS.0);
    world.bag.slots[world.bag.selected] = Stack::new(Item::SEED_APPLE, 1);
    world.sow_held(at(6)).unwrap();
    assert_eq!(hire(&mut world), stump);
    live(&mut world, 1.5);
    assert_eq!(world.note_over(stump), Some("деревья растут"));

    world.clock.seconds += 400.;
    let grown = |world: &GameWorld| {
        let tree = world.plants.last().unwrap();
        tree.alive && tree.growth(world.clock.seconds) >= 1.
    };
    assert!(grown(&world));
    live(&mut world, 25.);
    assert!(stored(&world, chest, Item::LOG) > 0);
    assert!(world.plants.last().unwrap().alive && !grown(&world));
}

/// Носильщик несёт заказанное из любого сундука в зоне копилки, по шесть вещей за раз.
#[test]
fn a_porter_fetches_the_order_from_the_whole_zone() {
    let mut world = yard();
    bank(&mut world, 4, 5);
    let boxed = build(&mut world, Machine::OrderBox, 1);
    let chest = build(&mut world, Machine::Chest, 14);
    stock(&mut world, chest, &[(Item::GLASS, 9), (Item::STONE, 9)]);
    assert!(world.row_trouble(boxed, 0).is_none(), "заказа ещё нет");
    world.choose_order(boxed, 0, Item::GLASS);
    let trouble = world.row_trouble(boxed, 0);
    assert_eq!(
        trouble.as_deref(),
        Some("Пока не несут: ящику нужен работник.")
    );
    assert_eq!(hire(&mut world), boxed);
    live(&mut world, 14.);
    assert_eq!(stored(&world, boxed, Item::GLASS), 6);
    live(&mut world, 14.);
    assert_eq!(stored(&world, boxed, Item::GLASS), 9);
    assert_eq!(world.note_over(boxed), Some("нечего нести"));
    assert_eq!(world.workplace(boxed).unwrap().moved, 9);

    // Число шагает по лесенке до 99, а ниже единицы заказ снят.
    let steps = |world: &mut GameWorld, more| {
        let said = (0..20).map(|_| world.step_order(boxed, 0, more));
        said.collect::<Vec<_>>()
    };
    let last = steps(&mut world, true).pop().unwrap();
    assert_eq!(last, "Больше 99 в один ящик не заказать.");
    assert!(steps(&mut world, false).contains(&"Заказ снят: стекло.".into()));
}

/// Первая смена даром, за каждую следующую работник берёт рыбку из копилки, а без неё ждёт.
#[test]
fn a_shift_costs_a_fish() {
    let mut world = yard();
    let [chest, cart, _] = track(&mut world);
    stock(&mut world, chest, &[(Item::COAL, 99); 4]);
    let pail = bank(&mut world, -2, 1);
    hire(&mut world);
    live(&mut world, 5.);
    assert_eq!(fish(&world, pail), 1, "сегодня даром");
    let said = dawn(&mut world, 5.);
    assert_eq!((fish(&world, pail), said.len()), (0, 0));
    assert_eq!(duty(&world, cart).0, Duty::Works);
    assert_eq!(world.purse.fish, Some(3 + 3), "за рассвет — три рыбки");

    let said = dawn(&mut world, 5.);
    assert_eq!(duty(&world, cart), (Duty::Hungry, Some(Why::NoPay)));
    assert_eq!(said[0], "Хозяйство за день 3: −1 рыбка — работникам −1.");
    assert!(said[1].ends_with("ждёт рыбку за смену: положи рыбки в копилку."));
    assert_eq!((said.len(), world.note_over(cart)), (2, Some("жду рыбку")));

    let (_, said) = press_e(&mut world, at(-2), Stack::EMPTY);
    assert_eq!(said, ["В копилку: 5 рыбок. Работникам хватит на 5 смен."]);
    assert_eq!((fish(&world, pail), world.purse.fish), (5, Some(4)));
    live(&mut world, 4.);
    assert_eq!((fish(&world, pail), duty(&world, cart).0), (4, Duty::Works));
}

/// На своём месте делать нечего — работник уходит туда, где есть дело, а под красным лучом стоит.
#[test]
fn a_worker_goes_where_the_work_is() {
    let mut world = yard();
    let basket = build(&mut world, Machine::Basket, -3);
    assert_eq!(hire(&mut world), basket);
    let [chest, cart, _] = track(&mut world);
    stock(&mut world, chest, &[(Item::COAL, 99); 4]);
    let said = live(&mut world, 6.);
    let moved = "пошёл туда, где есть дело: теперь возит груз на тележке";
    assert!(said.iter().any(|words| words.contains(moved)), "{said:?}");
    assert!(world.workplace(basket).unwrap().worker.is_none());
    live(&mut world, 8.);
    assert_eq!(duty(&world, cart).0, Duty::Works);

    // Огонёк снизу светит на тележку красным.
    let below = Cell {
        y: FLOOR + 2,
        ..at(3)
    };
    for y in FLOOR..=FLOOR + 2 {
        world.set_tile(HOME + 3, y, Tile::AIR.0);
    }
    world.build(Machine::Ember, below).unwrap();
    let ember = world.building_at(below).unwrap();
    while world.beams.placed()[ember].dir != 3 {
        world.turn(ember).unwrap();
    }
    let Work::Ember(coals) = &mut world.buildings[ember].work else {
        panic!("это огонёк")
    };
    coals.coal = 5;
    live(&mut world, 12.);
    assert_eq!(world.order(cart), RED);
    assert!(matches!(
        world.beams.placed()[ember].device,
        Device::Ember { on: true, .. }
    ));
    assert_eq!(duty(&world, cart), (Duty::Idle, Some(Why::Stop)));
    assert_eq!(
        world.place_hint(cart).unwrap().split_once(' ').unwrap().1,
        "стоит: красный луч"
    );
}

/// Больше четверых хозяйство не прокормит. Место сняли — работник ждёт нового.
#[test]
fn four_workers_are_enough_and_nobody_gets_lost() {
    let mut world = yard();
    for i in 0..5 {
        build(&mut world, Machine::Cart, 2 * i - 9);
    }
    let mut names = Vec::new();
    for _ in 0..4 {
        let place = hire(&mut world);
        names.push(world.workplace(place).unwrap().worker.unwrap().name);
    }
    names.sort_unstable();
    names.dedup();
    assert_eq!(names.len(), 4, "тёзок нет");
    let (place, words) = world.hire(world.hero.position);
    assert_eq!(place, None);
    assert!(words.starts_with("У тебя уже 4 работника"), "{words}");

    // Свободное место рядом одно: второму переехать некуда.
    let hired = |world: &GameWorld| -> Vec<usize> {
        let is_hired = |&i: &usize| {
            let place = world.workplace(i);
            place.is_some_and(|place| place.worker.is_some())
        };
        (0..world.buildings.len()).filter(is_hired).collect()
    };
    for said in ["перешёл: теперь", "подождёт: поставь корзину"]
    {
        world.said.clear();
        world.pick_up(hired(&world)[0]).unwrap();
        assert!(world.said[0].contains(said), "{:?}", world.said);
    }
    assert_eq!(hired(&world).len(), 3);
    let file = LegacySave { data: world.save() };
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    build(&mut world, Machine::Basket, 8);
    assert!(world.said[0].contains("переехал: теперь собирает плоды"));
    assert_eq!(hired(&world).len(), 4);
}

/// Чужое место с работником не забрать, а свою копилку — вместе с рыбками, но только один раз.
#[test]
fn an_old_save_does_not_pay_twice() {
    let mut world = yard();
    let pail = bank(&mut world, 2, 20);
    let file = world.save();
    world.pick_up(pail).unwrap();
    assert_eq!(world.purse.fish, Some(23));
    dawn(&mut world, 0.);
    assert_eq!(world.purse.fish, Some(26));

    // Кошелёк общий на все миры, и расписки в нём остались. В старой записи копилка уже пуста.
    let kept = world.purse.clone();
    let mut again = GameWorld::open(LegacySave { data: file.clone() }, PLAYER).unwrap();
    again.take_purse(kept, 8);
    let pail = again.building_at(at(2)).unwrap();
    assert_eq!(fish(&again, pail), 0);
    dawn(&mut again, 0.);
    assert_eq!(again.purse.fish, Some(26), "этот рассвет уже оплачен");
    dawn(&mut again, 0.);
    assert_eq!(again.purse.fish, Some(29));

    // А чужому кошельку та же запись платит.
    let mut other = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    other.take_purse(purse(0), 9);
    let pail = other.building_at(at(2)).unwrap();
    assert_eq!(fish(&other, pail), 20);
    let Work::Pail(bank) = &mut other.buildings[pail].work else {
        panic!("это копилка")
    };
    bank.owner = Some(77);
    assert_eq!(other.pick_up(pail), Err(Denial::Foreign));
}

/// Зона копилки течёт по клеткам: дверь её не держит, а стена — да.
#[test]
fn a_zone_flows_through_doors_but_not_through_walls() {
    let mut world = yard();
    let reach = |world: &GameWorld, right| world.zone(at(0), 12).steps(at(right));
    assert_eq!((reach(&world, 12), reach(&world, 13)), (Some(12), None));
    for y in 0..FLOOR {
        world.set_tile(HOME + 4, y, Tile::STEEL.0);
    }
    assert_eq!((reach(&world, 3), reach(&world, 5)), (Some(3), None));
    world.set_tile(HOME + 4, FLOOR - 1, Tile::DOOR.0);
    assert_eq!(reach(&world, 5), Some(5));
    let zone = world.zone(at(0), 12);
    assert!(zone.cells().all(|cell| zone.steps(cell).is_some()));
    assert!(zone.cells().count() > 100);
}

/// Ночь, копилка и тень с двумя рыбками из неё: ответ — мир, копилка, воровка и слова хозяйства.
fn robbery() -> (GameWorld, usize, usize, Vec<String>) {
    let mut world = yard();
    let pail = bank(&mut world, 12, 9);
    (world.clock.day, world.clock.time) = (3, 0.75);
    world.step();
    world.beckon(at(16), Shadow::Shade);
    world.hero.hp = 100.;
    let mut said = Vec::new();
    let mut seconds = 0.;
    let thief = loop {
        world.hero.hp = 100.;
        said.append(&mut live(&mut world, 0.1));
        seconds += 0.1;
        assert!(seconds < 60., "тень так ничего и не взяла");
        if let Some(thief) = world.phantoms.iter().position(|shade| shade.stolen() == 2) {
            break thief;
        }
    };
    said.retain(|words| !words.starts_with("Налёт с "));
    (world, pail, thief, said)
}

/// Ночью тень таскает рыбок. Спугнёшь её — вернёт.
#[test]
fn a_shade_robs_the_pail_and_drops_the_fish() {
    let (mut world, pail, thief, said) = robbery();
    assert_eq!(fish(&world, pail), 7);
    assert!(said[0].starts_with("Тень таскает рыбки из копилки!"));
    world.scare(world.phantoms[thief].position, 20., 2.);
    assert_eq!(
        world.said,
        ["Тень бросила рыбки: 2 рыбки — снова в копилке."]
    );
    assert_eq!((fish(&world, pail), world.phantoms[thief].stolen()), (9, 0));
    assert_eq!(world.purse.fish, Some(3));
}

/// Днём сторож спит, а ночью ходит с фонарём, и от его звона тени убегают.
#[test]
fn a_guard_rings_the_shades_away() {
    let mut world = yard();
    let post = build(&mut world, Machine::Guard, 12);
    let hint = |world: &GameWorld| world.place_hint(post).unwrap();
    let lantern = |world: &GameWorld| world.lights.at(at(12).x, at(12).y);
    assert_eq!(hint(&world), "Пост ждёт котика-ниндзя");
    let (place, words) = world.hire(center((at(12).x, at(12).y)));
    assert_eq!(place, Some(post), "{words}");
    live(&mut world, 1.5);
    assert_eq!(duty(&world, post).0, Duty::Sleeps);
    assert!(hint(&world).ends_with("спит до заката"));
    let dark = lantern(&world);

    world.clock.time = 0.75;
    world.hero.position.x -= 16. * 30.;
    world.beckon(at(14), Shadow::Shade);
    live(&mut world, 3.);
    assert_eq!(duty(&world, post).0, Duty::Works);
    assert!(world.workplace(post).unwrap().stand.walks);
    assert!(lantern(&world) > dark + 0.9, "фонарь горит");
    assert_ne!(world.phantoms[0].mood, Mood::Flee);
    let mut seconds = 3.;
    while world.phantoms[0].mood != Mood::Flee {
        live(&mut world, 0.1);
        seconds += 0.1;
        assert!(seconds < 9., "звонит раз в девять секунд");
    }
    assert!(hint(&world).ends_with(" сторожит, прогнал 1"));

    // Пост сняли: свет гаснет, а сторож ждёт нового места и на чужое не уходит.
    build(&mut world, Machine::Cart, 20);
    world.said.clear();
    world.pick_up(post).unwrap();
    assert_eq!(lantern(&world), dark);
    assert!(world.said[0].contains("подождёт"), "{:?}", world.said);
}

/// Пока тень убегала, копилку набили доверху: чему нет места, то хозяину в кошелёк.
#[test]
fn stolen_fish_go_to_the_purse_when_the_pail_is_full() {
    let (mut world, pail, thief, _) = robbery();
    let Work::Pail(bank) = &mut world.buildings[pail].work else {
        panic!("это копилка")
    };
    bank.fish += bank.room() - 1;
    let full = bank.fish + 1;
    world.scare(world.phantoms[thief].position, 20., 2.);
    assert_eq!(
        world.said,
        ["Тень бросила рыбки: 2 рыбки — тебе в кошелёк."]
    );
    assert_eq!((fish(&world, pail), world.purse.fish), (full, Some(3 + 1)));
}

/// Кто никому не служит, тот и не просит: первого котика расколдовали, а места для него нет.
#[test]
fn without_a_place_the_cat_just_says_thanks() {
    let mut world = yard();
    let (place, words) = world.hire(world.hero.position);
    assert!(place.is_none() && words.starts_with("Поставь корзину, тележку"));
    build(&mut world, Machine::Cart, 30);
    let far = center((HOME - 60, FLOOR - 1));
    let (place, words) = world.hire(far);
    assert!(place.is_none() && words.starts_with("Свободное рабочее место слишком далеко"));
    world.play(Input::default());
    assert!(world.said.is_empty());
}

/// Прилавок с сундуком, и первый покупатель уже у стойки. Ответ — сундук, прилавок и что сказано.
fn shop(world: &mut GameWorld) -> (usize, usize, Vec<String>) {
    let chest = build(world, Machine::Chest, 3);
    let stall = build(world, Machine::Stall, 5);
    let mut said = std::mem::take(&mut world.said);
    said.append(&mut live(world, 15.));
    assert!(world.stall(stall).unwrap().waiting().is_some(), "{said:?}");
    (chest, stall, said)
}

/// До первой продажи просят то, что у котика уже в рюкзаке. Платят тому, кто отдал товар.
#[test]
fn the_first_guest_asks_for_what_the_cat_carries() {
    let mut world = yard();
    world.bag.slots[12] = Stack::new(Item::STONE, 20);
    let (_, stall, said) = shop(&mut world);
    assert_eq!(
        said[0],
        "Прилавок открыт! Первый покупатель уже идёт — подожди его рядом."
    );
    assert!(said[1].ends_with(": просит Камень × 8. У тебя это есть — подойди и отдай!"));
    assert_eq!(world.place_hint(stall).unwrap(), "Отдать: Камень × 8");
    let (_, said) = press_e(&mut world, at(5), Stack::EMPTY);
    assert!(said[0].starts_with("Первая покупка!"), "{said:?}");
    assert_eq!(world.bag.count_of(Item::STONE), 12);
    assert_eq!(world.purse.fish, Some(3 + 1));
    let farm = world.household(0).unwrap();
    assert_eq!((farm.hearts, farm.streak), (1, 1));
    live(&mut world, 3.);
    let (_, said) = press_e(&mut world, at(5), Stack::EMPTY);
    assert!(said[0].contains("Звёзд 1 из 5"), "{said:?}");
}

/// Товар из сундука покупатель берёт сам. Встал продавец — выручка идёт в копилку, и котик не нужен.
#[test]
fn a_seller_trades_while_the_cat_is_away() {
    let mut world = yard();
    let (chest, stall, _) = shop(&mut world);
    let ware = world.stall(stall).unwrap().waiting().unwrap().ware;
    stock(&mut world, chest, &[(ware.item, ware.count + 1)]);
    live(&mut world, 3.);
    let left = stored(&world, chest, ware.item);
    assert_eq!((left, world.purse.fish), (1, Some(4)));

    let goods = [
        Item::APPLE,
        Item::CHERRY,
        Item::FLOWER,
        Item::LOG,
        Item::COAL,
        Item::STONE,
    ];
    stock(&mut world, chest, &goods.map(|item| (item, 99)));
    let pail = bank(&mut world, 7, 0);
    assert_eq!(hire(&mut world), stall);
    world.hero.position = center((HOME - 40, FLOOR - 1)).offset(0., -3.);
    let said = live(&mut world, 50.);
    assert_eq!((fish(&world, pail), world.purse.fish), (1, Some(4)));
    assert_eq!(world.workplace(stall).unwrap().moved, 1);
    let is_told = |words: &String| words.starts_with("Выручку продавец кладёт в копилку");
    assert!(said.iter().any(is_told), "{said:?}");
}

/// Заказа нет — покупатель уходит ни с чем, а утром хозяйство вспомнит, чего не хватило.
#[test]
fn a_guest_does_not_wait_forever() {
    let mut world = yard();
    let (_, stall, _) = shop(&mut world);
    let ware = world.stall(stall).unwrap().waiting().unwrap().ware;
    let said = live(&mut world, 95.);
    let left = said.iter().find(|words| words.contains("ушёл без покупки"));
    let order = format!("{} × {}", world.catalog.item_name(ware.item), ware.count);
    assert!(left.unwrap().contains(&order), "{said:?}");
    let said = dawn(&mut world, 1.);
    assert!(said[0].contains("Ушли без покупки: "), "{said:?}");
}

/// Торгует один прилавок. Сняли его — открывается запасной.
#[test]
fn the_spare_stall_opens_when_the_first_is_gone() {
    let mut world = yard();
    let (_, first, _) = shop(&mut world);
    let spare = build(&mut world, Machine::Stall, -4);
    live(&mut world, 1.);
    assert_eq!(world.stall(spare).unwrap().trade, Trade::Spare);
    world.pick_up(first).unwrap();
    live(&mut world, 1.);
    let spare = world.building_at(at(-4)).unwrap();
    assert_eq!(world.stall(spare).unwrap().trade, Trade::Open);
}
