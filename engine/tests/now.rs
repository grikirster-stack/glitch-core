//! Карточка «Сейчас» глазами игрока: что она говорит новичку, куда ведёт и когда меняет дело.
//! Слово в слово её сверяет examples/verify_now.rs.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    drops::Drop,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Input, Pace, Player, Work, STEP},
    worldgen::{Cell, Place},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола двора и столбец доски склада.
const FLOOR: i32 = 40;
const HOME: i32 = 100;

/// Новая игра: котик у лагеря с вещами и чертежами новичка.
fn camp(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    world.give_kit();
    live(&mut world, 0.5);
    world
}

/// Ровный двор вдали от лагеря: доска склада, сундук рядом с ней и котик с пустым рюкзаком.
fn yard() -> GameWorld {
    let mut world = bare_yard();
    build(&mut world, Machine::Storage, HOME);
    build(&mut world, Machine::Chest, HOME + 1);
    live(&mut world, 0.5);
    world
}

/// Тот же двор, на котором ещё ничего не построили.
fn bare_yard() -> GameWorld {
    let mut world = camp(Biome::Meadow);
    for x in HOME - 70..=HOME + 70 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..FLOOR + 4 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    world.bag.slots.fill(Stack::EMPTY);
    stand(&mut world, HOME - 20);
    live(&mut world, 0.5);
    world
}

/// Построить на полу двора. Возвращает номер постройки.
fn build(world: &mut GameWorld, kind: Machine, x: i32) -> usize {
    let cell = Cell { x, y: FLOOR - 1 };
    world.build(kind, cell).unwrap();
    world.building_at(cell).unwrap()
}

fn floor(x: i32) -> Vec2 {
    center((x, FLOOR - 1))
}

fn stand(world: &mut GameWorld, x: i32) {
    world.hero.position = Vec2::new(floor(x).x(), f64::from(FLOOR * 16 - 11));
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let left = world.bag.add(&world.catalog, Stack::new(item, count));
    assert!(left.is_empty());
}

/// Положить в сундук одну стопку.
fn store(world: &mut GameWorld, chest: usize, item: Item, count: u32) {
    let chest = world.buildings[chest].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(item, count);
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
    }
}

/// Прошло столько секунд, а котик ничего не делал. Карточку клиент спрашивает всё это время.
fn idle(world: &mut GameWorld, seconds: f64) {
    world.clock.seconds += seconds;
}

fn card(world: &mut GameWorld) -> Card {
    world.now(false).unwrap()
}

/// Дело и счёт одной строкой.
fn told(world: &mut GameWorld) -> String {
    let card = card(world);
    format!("{} {}/{}", card.text, card.have, card.need)
}

#[test]
fn newcomer_is_led_from_the_first_tree_to_the_store() {
    let mut world = camp(Biome::Meadow);
    let first = card(&mut world);
    assert_eq!(first.text, "Собери брёвна для склада");
    assert_eq!((first.have, first.need), (4, 6), "четыре дают с собой");
    assert_eq!(first.title, "Котолёт → «Снег»");
    // Ближе всех стоит яблоня двора, но её рубить не зовут: с неё угощают соседа.
    let tree = first.at.unwrap();
    assert_ne!(cell_of(tree).0, world.land.camp.x - 14);
    world.hero.position = tree;
    assert_eq!(card(&mut world).text, "Зажми левую кнопку мыши на стволе");
    let touch = world.now(true).unwrap();
    assert_eq!(touch.text, "«Копать» — держи палец на стволе");

    give(&mut world, Item::LOG, 2);
    let recipe = card(&mut world);
    assert_eq!(recipe.text, "Сделай доску склада");
    assert_eq!((recipe.make, recipe.at), (Some(Item::STORAGE), None));
    give(&mut world, Item::STORAGE, 1);
    let place = card(&mut world);
    assert_eq!(place.text, "Поставь доску склада");
    let Cell { x, y } = world.land.camp;
    assert_eq!(place.at, Some(center((x + 1, y))), "рядом с флажком базы");
}

#[test]
fn cargo_card_follows_what_the_cat_is_digging() {
    let mut world = yard();
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
    give(&mut world, Item::STONE, 5);
    assert_eq!(told(&mut world), "Собери груз · Камень 5/80");
    // Под землёй всё идёт вперемешку, и карточка не прыгает с каждой клеткой.
    give(&mut world, Item::COAL, 1);
    assert_eq!(told(&mut world), "Собери груз · Камень 5/80");
    idle(&mut world, 8.0);
    give(&mut world, Item::COAL, 1);
    let coal = card(&mut world);
    assert_eq!((coal.text.as_str(), coal.have), ("Собери груз · Уголь", 2));
    assert!(coal.detail.ends_with("собрано 0/7"), "{}", coal.detail);
    // Собрали всю строку — дальше первая из неполных.
    give(&mut world, Item::COAL, 18);
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
}

#[test]
fn ready_line_is_carried_to_the_store() {
    let mut world = yard();
    give(&mut world, Item::LOG, 30);
    assert_eq!(told(&mut world), "Собери груз · Камень 0/80");
    // Сбор встал на минуту — зовут издалека, а у доски — сразу.
    idle(&mut world, 61.0);
    let carry = card(&mut world);
    assert_eq!(carry.text, "Неси груз на склад");
    assert_eq!(carry.detail, "Открой доску · Бревно ×30");
    assert_eq!((carry.counter, carry.have, carry.need), ("Груз", 0, 7));
    assert_eq!(carry.at, Some(floor(HOME)));
    give(&mut world, Item::STONE, 1);
    assert_eq!(told(&mut world), "Собери груз · Камень 1/80");
    stand(&mut world, HOME - 8);
    assert_eq!(told(&mut world), "Неси груз на склад 0/7");
}

#[test]
fn own_chest_is_remembered_before_the_mine() {
    let mut world = yard();
    let far = build(&mut world, Machine::Chest, HOME - 60);
    store(&mut world, far, Item::LOG, 9);
    stand(&mut world, HOME - 30);
    let tree = card(&mut world);
    assert_ne!(
        tree.at,
        Some(floor(HOME - 60)),
        "девять брёвен — это горсть"
    );
    store(&mut world, far, Item::LOG, 12);
    let part = card(&mut world);
    assert_eq!(part.at, Some(floor(HOME - 60)));
    let detail = "Лежит в твоём сундуке: 12 · там кнопка «Груз на склад»";
    assert_eq!(part.detail, detail);

    // Со склада так далеко не носят: сундук закроет строку, и груз уедет прямо из него.
    store(&mut world, far, Item::LOG, 30);
    stand(&mut world, HOME - 55);
    idle(&mut world, 61.0);
    let send = card(&mut world);
    assert_eq!(send.text, "Отправь груз на склад");
    assert!(send.send);
    assert_eq!(send.at, Some(floor(HOME - 60)));
    // Чужой сундук ни при чём.
    world.buildings[far].chest.as_mut().unwrap().owner = Some(77);
    assert_ne!(card(&mut world).at, Some(floor(HOME - 60)));
}

#[test]
fn parcel_is_offered_for_a_minute_when_the_store_stands_still() {
    let mut world = yard();
    world.purse.fish = Some(50);
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
    idle(&mut world, 121.0);
    let parcel = card(&mut world);
    assert_eq!(parcel.text, "Докупи груз за рыбки");
    assert_eq!(parcel.detail, "Бревно ×30 за 18 рыбок · открой доску");
    idle(&mut world, 61.0);
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
    // Груз шёл и снова встал.
    for logs in 1..=2 {
        give(&mut world, Item::LOG, 1);
        assert_eq!(told(&mut world), format!("Собери груз · Бревно {logs}/30"));
        idle(&mut world, 121.0);
    }
    assert_eq!(card(&mut world).text, "Докупи груз за рыбки");
    world.purse.fish = Some(3);
    assert_eq!(told(&mut world), "Собери груз · Бревно 2/30");
}

/// Рамка «Поставь…» стоит на свободной клетке, а не на том, у чего просят поставить: тап по ней сразу ставит вещь.
#[test]
fn the_frame_shows_a_free_cell_beside_the_thing() {
    let mut world = bare_yard();
    build(&mut world, Machine::Storage, HOME);
    give(&mut world, Item::CHEST, 1);
    live(&mut world, 0.5);
    let place = card(&mut world);
    assert_eq!(place.text, "Поставь сундук у доски");
    assert_eq!(
        (place.at, place.paw),
        (Some(floor(HOME + 1)), Some(Item::CHEST))
    );
    world.set_tile(HOME + 1, FLOOR - 1, Tile::STONE.0);
    assert_eq!(
        card(&mut world).at,
        Some(floor(HOME - 1)),
        "справа уже занято"
    );
    // Сверки с Godot ждут саму доску.
    world.bell_only = true;
    assert_eq!(card(&mut world).at, Some(floor(HOME)));
}

/// Дерево упало, брёвна лежат в стороне: сперва поднять их, а не бежать за новым деревом. Что магнит притянет сам, того
/// карточка не показывает.
#[test]
fn what_already_lies_on_the_ground_is_picked_up_first() {
    let mut world = yard();
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
    let lies = floor(HOME - 10);
    let logs = Drop::new(Stack::new(Item::LOG, 3), lies);
    world.drops.restore(logs);
    let lost = card(&mut world);
    assert_eq!(lost.text, "Подбери вещь с земли");
    assert_eq!((lost.at, lost.have, lost.need), (Some(lies), 0, 30));
    stand(&mut world, HOME - 13);
    assert_eq!(told(&mut world), "Собери груз · Бревно 0/30");
}

/// Слитков на доску не хватает. Раньше карточка звала за медью в никуда: ни стрелки, ни слова, как глубоко копать.
#[test]
fn copper_for_the_store_is_looked_for_underground() {
    let mut world = bare_yard();
    give(&mut world, Item::LOG, 6);
    let dig = card(&mut world);
    assert_eq!((dig.text.as_str(), dig.at), ("Добудь медную руду", None));
    let why = " · Из руды сделай слитки для склада";
    assert!(dig.detail.starts_with("Жилы — с глубины"), "{}", dig.detail);
    assert!(dig.detail.ends_with(why), "{}", dig.detail);
    let ore = (HOME - 18, FLOOR + 2);
    world.set_tile(ore.0, ore.1, Tile::COPPER_ORE.0);
    live(&mut world, 0.5);
    let seen = card(&mut world);
    assert_eq!(seen.at, Some(center(ore)));
    assert!(seen.detail.starts_with("Жила уже видна"), "{}", seen.detail);
}

#[test]
fn full_bag_is_emptied_before_gathering_more() {
    let mut world = yard();
    world.bag.slots.fill(Stack::new(Item::SCRAP, 99));
    let lies = floor(HOME - 18);
    world
        .drops
        .restore(Drop::new(Stack::new(Item::LOG, 3), lies));
    let free = card(&mut world);
    assert_eq!(free.text, "Освободи место в рюкзаке");
    assert_eq!((free.at, free.need), (Some(lies), 30));
    assert!(free.detail.ends_with("жми Q"));
    assert!(world.now(true).unwrap().detail.ends_with("жми «бросить»"));
    // В полном рюкзаке есть груз — самое время его отнести.
    world.bag.slots[4] = Stack::new(Item::LOG, 1);
    assert_eq!(told(&mut world), "Неси груз на склад 0/7");
}

#[test]
fn fallen_cat_is_led_back_to_his_things() {
    let mut world = yard();
    for (item, count) in [(Item::STONE, 7), (Item::COAL, 20), (Item::LOG, 3)] {
        give(&mut world, item, count);
    }
    let spot = world.hero.position;
    world.hero.hp = 0.0;
    for _ in 0..600 {
        world.play(Input::default());
    }
    assert!(!world.hero.is_dead(), "он проснулся в лагере");
    let sack = card(&mut world);
    assert_eq!(sack.text, "Забери свой мешок");
    assert_eq!(sack.title, "Уголь ×20, Камень ×7 и ещё 1");
    assert!(world.loot[0].drop.position.distance_to(spot) < 64.0);

    // Пять минут не шёл — значит, не нужен.
    idle(&mut world, 300.0);
    assert_ne!(card(&mut world).text, "Забери свой мешок");
}

#[test]
fn sack_is_forgotten_once_it_is_taken() {
    let mut world = yard();
    give(&mut world, Item::COAL, 20);
    let spot = world.hero.position;
    world.hero.hp = 0.0;
    for _ in 0..600 {
        world.play(Input::default());
    }
    assert_eq!(card(&mut world).text, "Забери свой мешок");
    world.hero.position = spot;
    live(&mut world, 2.0);
    assert_eq!(world.bag.count_of(Item::COAL), 20);
    assert_ne!(card(&mut world).text, "Забери свой мешок");
}

/// Двор, где котолёт уже загружен.
fn launchpad() -> GameWorld {
    let mut world = yard();
    let chests = world.store_chests();
    for (slot, line) in world.voyage.cargo.clone().into_iter().enumerate() {
        let chest = world.buildings[chests[0]].chest.as_mut().unwrap();
        chest.slots[slot] = Stack::new(line.item, line.need);
    }
    live(&mut world, 0.5);
    assert_eq!(told(&mut world), "Построй котолёт у доски 1/1");
    assert_eq!(world.build_rocket(), None);
    live(&mut world, 4.5);
    world
}

#[test]
fn loaded_rocket_asks_for_the_core_and_its_arcs_one_by_one() {
    let mut world = launchpad();
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    // Одно ядро лежит в сундуке лагеря.
    assert_eq!(told(&mut world), "Возьми ядро из сундука 0/1");
    for building in &mut world.buildings {
        if let Some(chest) = &mut building.chest {
            chest.slots.fill(Stack::EMPTY);
        }
    }
    let craft = card(&mut world);
    assert_eq!(craft.text, "Сделай Радужное ядро");
    assert_eq!(craft.make, Some(Item::RAINBOW_CORE));
    give(&mut world, Item::RAINBOW_CORE, 1);
    assert_eq!(told(&mut world), "Поставь ядро у котолёта 0/1");
    let core = pad.x - 8;
    build(&mut world, Machine::RainbowCore, core);
    live(&mut world, 0.1);
    // Чего ещё не видел, то показывают: рамка — на камне, а потом на глине.
    for (asks, item) in [
        ("Накопай 4 камня 0/4", Item::STONE),
        ("Накопай 2 глины 0/2", Item::CLAY),
    ] {
        assert_eq!(told(&mut world), asks);
        let (x, y) = cell_of(card(&mut world).at.unwrap());
        let tile = Tile(world.cells.tile(x, y));
        assert_eq!(world.catalog.drop(tile), item);
        give(&mut world, item, 4);
    }
    world.bag.slots.fill(Stack::EMPTY);
    give(&mut world, Item::BURNER, 1);
    let place = card(&mut world);
    assert_eq!(place.text, "Поставь горелку у ядра");
    assert_eq!((place.have, place.need), (0, 6), "считают дуги");

    // Горелка стоит в ряд с ядром, но пуста, потом смотрит не туда.
    world.bag.slots.fill(Stack::EMPTY);
    let burner = build(&mut world, Machine::Burner, core - 3);
    give(&mut world, Item::COAL, 1);
    assert_eq!(told(&mut world), "Положи уголь в горелку 0/6");
    world.feed(burner, Stack::new(Item::COAL, 5));
    let cell = world.buildings[burner].cell;
    let place = cell.y as usize * mur_glitch_core::terrain::WIDTH + cell.x as usize;
    world.beams.at_mut(place).unwrap().dir = 6;
    live(&mut world, 0.1);
    assert_eq!(told(&mut world), "Поверни горелку к ядру 0/6");
    world.beams.at_mut(place).unwrap().dir = 0;
    live(&mut world, 0.1);
    assert!(world.rainbow.is_lit(0));
    // Дальше зелёная дуга: медь.
    let green = card(&mut world);
    assert_eq!(green.text, "Накопай медную руду");
    assert!(
        green.detail.starts_with("Зелёная дуга: "),
        "{}",
        green.detail
    );

    world.rainbow.arcs = 0x3F;
    live(&mut world, 0.1);
    assert_eq!(card(&mut world).text, "Защищай котолёт!");
    world.voyage.rocket.as_mut().unwrap().fuel = 1.0;
    live(&mut world, 0.1);
    assert_eq!(card(&mut world).text, "Садись в котолёт");
    world.set_tile(pad.x, pad.y - 9, Tile::STONE.0);
    assert_eq!(card(&mut world).text, "Освободи небо над котолётом");
}

/// Горелка, которую поставили лапой справа от ядра, сразу смотрит на него. В Godot её крутили.
#[test]
fn a_new_burner_looks_at_the_core_by_itself() {
    for (side, is_godot, dir) in [(2, false, 2), (-2, false, 0), (2, true, 0)] {
        let mut world = launchpad();
        world.bell_only = is_godot;
        let core = world.voyage.rocket.as_ref().unwrap().cell.x - 8;
        build(&mut world, Machine::RainbowCore, core);
        // 0 — вправо, 2 — влево.
        world.bag.slots[0] = Stack::new(Item::BURNER, 1);
        world.bag.selected = 0;
        let cell = Cell {
            x: core + side,
            y: FLOOR - 1,
        };
        world.build_held(cell).unwrap();
        let burner = world.building_at(cell).unwrap();
        assert_eq!(world.beams.placed()[burner].dir, dir, "{side}, {is_godot}");
    }
}

/// Росток света у самого ядра: свою горелку карточка просит и для него, и для дуг.
#[test]
fn a_bud_keeps_its_burner_next_to_the_core() {
    let mut world = launchpad();
    let core = world.voyage.rocket.as_ref().unwrap().cell.x - 8;
    build(&mut world, Machine::RainbowCore, core);
    let bud = build(&mut world, Machine::LightBud, core - 6);
    let burner = build(&mut world, Machine::Burner, core - 4);
    world.feed(burner, Stack::new(Item::COAL, 5));
    let Cell { x, y } = world.buildings[burner].cell;
    let place = y as usize * mur_glitch_core::terrain::WIDTH + x as usize;
    world.beams.at_mut(place).unwrap().dir = 2;
    live(&mut world, 0.1);
    let own = card(&mut world);
    assert_eq!(own.text, "Накопай 4 камня");
    let why = "Красная дуга: горелка рядом растит росток — ядру нужна своя";
    assert!(own.detail.ends_with(why), "{}", own.detail);
    // Погасла, а смотрит всё туда же: ростку она ещё нужна.
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("здесь горелка");
    };
    (flame.fuel, flame.left) = (Vec::new(), 0.0);
    live(&mut world, 0.1);
    assert_eq!(card(&mut world).detail, own.detail);

    // Отвернулась к ядру — теперь его. Между ними сундук: блоки тут ни при чём.
    world.beams.at_mut(place).unwrap().dir = 0;
    live(&mut world, 0.1);
    assert_eq!(card(&mut world).text, "Накопай уголь");
    world.feed(burner, Stack::new(Item::COAL, 5));
    build(&mut world, Machine::Chest, core - 2);
    live(&mut world, 0.1);
    let blocked = card(&mut world);
    assert_eq!(blocked.text, "Переставь горелку");
    assert!(blocked.detail.starts_with("На пути луча другая постройка"));
    assert_eq!(blocked.at, Some(floor(core - 4)));
    assert_eq!(world.buildings[bud].kind, Machine::LightBud);
}

#[test]
fn a_loaded_rocket_waits_for_its_arcs_but_the_yard_does_not() {
    let mut world = launchpad();
    let core = world.voyage.rocket.as_ref().unwrap().cell.x - 8;
    build(&mut world, Machine::RainbowCore, core);
    build(&mut world, Machine::Burner, core - 3);
    build(&mut world, Machine::Basket, HOME + 20);
    give(&mut world, Item::COAL, 1);
    (world.clock.day, world.clock.time) = (2, 0.62);
    live(&mut world, 0.1);
    // Ночью придут ниндзя, а у корзины свободно. Дуги подождут.
    let meet = card(&mut world);
    assert_eq!(meet.text, "Жди ниндзя у рабочего места");
    assert_eq!(meet.title, "Место ждёт работника");
    assert_eq!(meet.at, Some(floor(HOME + 20)));
    // Котик уже у ядра и заряжает горелку: топлива в ней на считаные секунды.
    stand(&mut world, core - 5);
    let load = card(&mut world);
    assert_eq!(load.text, "Положи уголь в горелку");
    assert_eq!(load.title, "Котолёт → «Снег»");
    idle(&mut world, 301.0);
    let load = card(&mut world);
    assert_eq!(load.text, "Положи уголь в горелку", "дугу не бросают");
}

#[test]
fn villagers_open_the_next_land() {
    let mut world = camp(Biome::Snow);
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    live(&mut world, 0.5);
    let ask = card(&mut world);
    assert_eq!(ask.title, "Маршрут в «Грибной лес»");
    assert!(ask.text.starts_with("Собери припасы · "), "{}", ask.text);
    assert!(ask.detail.ends_with("Поручения 0/5"), "{}", ask.detail);
    // Собрал, сколько просили, — неси.
    give(&mut world, ask.icon, ask.need - ask.have);
    let bring = card(&mut world);
    assert!(bring.text.starts_with("Отнеси жителям · "));
    assert_eq!((bring.counter, bring.have, bring.need), ("Поручения", 0, 5));
}

#[test]
fn arrow_to_a_hidden_village_starts_at_its_liana() {
    // Остров висит над лагерем, а не вровень с ним: в горах на него можно и зайти.
    let island = |biome| {
        let world = camp(biome);
        let village = world.land.village.as_ref()?;
        let high = village.cell.y + 8 < world.land.camp.y;
        (village.place == Place::Sky && high).then_some(world)
    };
    let mut lands = Biome::ALL.into_iter().skip(1);
    let mut world = lands.find_map(island).expect("край с островом");
    let here = Biome::ALL.iter().position(|&land| land == world.land.biome);
    world.voyage.visited = Biome::ALL[..=here.unwrap()].to_vec();
    live(&mut world, 0.5);
    // В Адском краю гора зовёт раньше жителей. Поднимемся и вернёмся в лагерь.
    if let Some(volcano) = world.land.volcano {
        assert_eq!(card(&mut world).text, "Поднимись к вулкану");
        let camp = world.hero.position;
        let Cell { x, y } = volcano.rim();
        world.hero.teleport(center((x, y)));
        world.step_volcano(0.5, false);
        assert!(world.volcano_visited());
        world.hero.teleport(camp);
    }
    let ask = card(&mut world);
    give(&mut world, ask.icon, ask.need);
    let bring = card(&mut world);
    assert!(bring.text.starts_with("Отнеси жителям"), "{}", bring.text);
    assert!(bring.detail.starts_with("Вверх по лиане · "));
    let foot = cell_of(bring.at.unwrap());
    assert!(world.land.lianas.iter().any(|liana| liana.top.x == foot.0));
}

#[test]
fn signal_leads_where_there_is_nowhere_left_to_fly() {
    let mut world = camp(Biome::Meadow);
    world.voyage.visited = Biome::ALL.to_vec();
    world.bag.slots.fill(Stack::EMPTY);
    live(&mut world, 0.5);
    assert_eq!(told(&mut world), "Поставь горелку 0/1");
    let Cell { x, y } = world.land.camp;
    let place = Cell { x: x - 6, y: y - 2 };
    world.build(Machine::Burner, place).unwrap();
    let mut said = Vec::new();
    for _ in 0..20 {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    let goal = "Цель 2/6: накопай 12 руды. Камень и глина не считаются.";
    assert_eq!(said, [goal]);
    assert_eq!(told(&mut world), "Накопай руды 0/12");
    // К ночи горелку зажигают: темнота тянет теней.
    world.clock.time = 0.7;
    assert_eq!(told(&mut world), "Положи уголь в горелку 0/1");
    let burner = world.building_at(place).unwrap();
    world.feed(burner, Stack::new(Item::COAL, 3));
    assert!(matches!(&world.buildings[burner].work, Work::Burner(burner) if burner.left > 0.0));
    assert_eq!(told(&mut world), "Накопай руды 0/12");
}

#[test]
fn only_ore_counts_for_the_goal() {
    let mut world = yard();
    let dig = |world: &mut GameWorld, tile: Tile| {
        let (x, y) = cell_of(world.hero.position);
        world.set_tile(x + 1, y, tile.0);
        let hands = Hands {
            at: center((x + 1, y)),
            dig: true,
            place: false,
        };
        while world.cells.tile(x + 1, y) == tile.0 {
            world.play(Input {
                hands,
                ..Input::default()
            });
        }
    };
    for tile in [Tile::COAL_ORE, Tile::STONE, Tile::CRYSTAL_ORE, Tile::DIRT] {
        dig(&mut world, tile);
    }
    let game = world.save();
    let game = game.get("game").unwrap();
    assert_eq!(game.int("stats_mined", 0), 4);
    assert_eq!(game.int("stats_ore", 0), 2);
}

#[test]
fn workshop_has_no_card() {
    let mut world = camp(Biome::Meadow);
    world.clock.pace = Pace::Workshop;
    assert_eq!(world.now(false), None);
}

/// Сигнал ушёл, лететь некуда, читать нечего: карточка ведёт к тому, кто зовёт, а нет таких — к рассвету.
#[test]
fn an_idle_cat_is_led_to_the_farm_that_calls() {
    let mut world = camp(Biome::Meadow);
    world.voyage.visited = Biome::ALL.to_vec();
    world.rainbow.sent = true;
    world.land.terminals.clear();
    assert_eq!(card(&mut world).text, "Смени день");
    let Cell { x, y } = world.land.camp;
    let place = Cell { x: x - 6, y: y - 2 };
    world.build(Machine::Cart, place).unwrap();
    let (place, words) = world.hire(world.hero.position);
    let cart = place.expect(&words);
    live(&mut world, 1.5);
    world.refresh_board();
    let name = world.workplace(cart).unwrap().worker.unwrap().nick();
    let call = card(&mut world);
    assert_eq!(call.text, format!("Зовёт: {name}"));
    assert_eq!(call.title, "ждёт: нет сундука за спиной");
    assert_eq!(call.at, Some(center((x - 6, y - 2))));
}
