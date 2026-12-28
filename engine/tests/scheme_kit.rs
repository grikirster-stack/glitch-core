//! Детали схемы за рыбки у Рыжика-кузнеца (scripts/world/scheme_kit.gd; сценарий tools/scenarios/scheme_kit.gd):
//! кнопка «Детали за …» в тетради, заказ к призраку, мало рыбок, полный рюкзак и один заказ за смену на ярмарке.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    scheme::{kit, Draft, Part, Scheme, PAGES},
    skills::Skills,
    terrain::Biome,
    world::{work::Deal, Command, FairAct, FairRule, GameWorld, Input, Outcome, Player, STEP},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 24;
const HOME: i32 = 450;
/// Блоки страниц, которые кузнец не присылает: постройки двора, взрывчатку и нейрон делают лапками.
const HAND: [Item; 10] = [
    Item::WORK_ROD,
    Item::WORKBENCH,
    Item::FISH_PAIL,
    Item::CHEST,
    Item::ORDER_BOX,
    Item::STALL,
    Item::NEURON,
    Item::DYNAMITE,
    Item::WORM_FEEDER,
    Item::OVEN,
];
const SENT: &str = "Рыжик-кузнец прислал детали: огонёк, датчик";

/// Ровный двор в небе, утро. В рюкзаке ни огонька, ни датчика.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 30..=HOME + 30 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    (world.clock.day, world.clock.time) = (2, 0.3);
    world.hero.teleport(center((HOME, FLOOR - 1)));
    for item in [Item::EMBER, Item::SENSOR] {
        world.bag.remove(item, world.bag.count_of(item));
    }
    world
}

/// «Пруд дышит»: огонёк, датчик и удочка, которую делают лапками.
fn pond() -> (usize, Scheme) {
    let page = PAGES
        .iter()
        .position(|page| page.title == "Пруд дышит")
        .unwrap();
    (page, PAGES[page].scheme())
}

fn order(world: &mut GameWorld, page: usize) -> Vec<String> {
    match world.fulfil(Command::OrderKit(Draft::Page(page))) {
        Outcome::Told(lines) => lines,
        other => panic!("{other:?}"),
    }
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let catalog = world.catalog.clone();
    world.bag.add(&catalog, Stack::new(item, count));
}

fn has(world: &GameWorld) -> [u32; 2] {
    [Item::EMBER, Item::SENSOR].map(|item| world.bag.count_of(item))
}

fn ghost_title(world: &GameWorld) -> Option<String> {
    world
        .ghost_of(world.seated())
        .map(|ghost| ghost.title.clone())
}

#[test]
fn every_block_of_the_book_has_a_price_or_is_made_by_paw() {
    let world = yard();
    let mut used = Vec::new();
    for page in PAGES {
        for (item, _) in page.scheme().needs(&world.catalog) {
            let name = world.catalog.item_name(item);
            assert_ne!(
                kit::price(item).is_some(),
                HAND.contains(&item),
                "{name} («{}»)",
                page.title
            );
            if !used.contains(&item) {
                used.push(item);
            }
        }
    }
    assert!(used.len() > 20, "{}", used.len());
}

#[test]
fn the_button_asks_for_what_the_scheme_lacks() {
    let mut world = yard();
    let (_, pond) = pond();
    assert_eq!(world.kit_cost(&pond), 8, "огонёк и датчик");
    give(&mut world, Item::SENSOR, 1);
    assert_eq!(world.kit_cost(&pond), 5, "датчик есть — только огонёк");
    give(&mut world, Item::EMBER, 1);
    assert_eq!(world.kit_cost(&pond), 0, "всё есть — кнопки нет");
    // Заказ дороже двухсот рыбок не берут: такая бывает только своя большая схема.
    let clockwork = |x| Part {
        x,
        y: 0,
        item: Item::CLOCKWORK,
        tag: String::new(),
        dir: -1,
        mode: -1,
    };
    let big = Scheme {
        title: "Сорок пультов".into(),
        parts: (0..40).map(clockwork).collect(),
        ..Scheme::default()
    };
    assert_eq!(kit::sum(&[(Item::CLOCKWORK, 40)]), 320);
    assert_eq!(world.kit_cost(&big), 0);
}

#[test]
fn an_order_puts_the_ghost_and_sends_the_parts() {
    let mut world = yard();
    let (page, pond) = pond();
    world.purse.fish = Some(13);
    let said = order(&mut world, page);
    assert_eq!(ghost_title(&world).as_deref(), Some("Пруд дышит"));
    assert_eq!(said.last().map(String::as_str), Some(SENT), "{said:?}");
    assert!(
        said[0].starts_with("Призрак схемы «Пруд дышит»"),
        "{said:?}"
    );
    assert!(
        !said
            .iter()
            .any(|line| line.starts_with("Для схемы не хватает")),
        "{said:?}"
    );
    assert_eq!((world.purse.fish, has(&world)), (Some(5), [1, 1]));

    // Заказать больше нечего, и рыбки целы.
    assert_eq!(world.kit_cost(&pond), 0);
    assert!(order(&mut world, page).is_empty());
    assert_eq!(world.purse.fish, Some(5));

    // Огонёк потратили на другое — дозаказ к тому же призраку.
    let cells = world.ghost_of(0).unwrap().cells.clone();
    world.bag.remove(Item::EMBER, 1);
    assert_eq!(world.kit_cost(&pond), 5);
    assert_eq!(
        order(&mut world, page),
        ["Рыжик-кузнец прислал детали: огонёк"]
    );
    assert_eq!(world.ghost_of(0).unwrap().cells, cells);
    assert_eq!((world.purse.fish, has(&world)), (Some(0), [1, 1]));
}

#[test]
fn without_fish_nothing_comes_but_the_ghost_stands() {
    let mut world = yard();
    let (page, _) = pond();
    world.purse.fish = Some(2);
    let said = order(&mut world, page);
    let poor =
        "Не хватает рыбок: нужно 8, а у тебя 2. Рыбки дают котики за задания, рыбалка и рассветы";
    assert_eq!(said.last().map(String::as_str), Some(poor), "{said:?}");
    assert_eq!((world.purse.fish, has(&world)), (Some(2), [0, 0]));
    assert_eq!(
        ghost_title(&world).as_deref(),
        Some("Пруд дышит"),
        "собирай сам"
    );
}

#[test]
fn what_does_not_fit_waits_at_the_paws() {
    let mut world = yard();
    let (page, _) = pond();
    world.purse.fish = Some(20);
    for slot in world.bag.slots.iter_mut().filter(|slot| slot.is_empty()) {
        *slot = Stack::new(Item::STONE, 1);
    }
    let said = order(&mut world, page);
    let line = format!("{SENT}. В рюкзак влезло не всё — остальное у твоих лап");
    assert_eq!(said.last(), Some(&line), "{said:?}");
    assert_eq!(world.purse.fish, Some(12));
    let lying = |item| world.drops.list.iter().any(|drop| drop.stack.item == item);
    assert!(lying(Item::EMBER) && lying(Item::SENSOR));
}

#[test]
fn at_the_fair_the_smith_sends_once_a_shift() {
    let mut world = yard();
    let (page, _) = pond();
    world.set_fair_rule(FairRule::Fair);
    let joined = world.fulfil(Command::Trade(Deal::Fair(FairAct::Join)));
    assert!(matches!(joined, Outcome::Trade(Some(Ok(_)))), "{joined:?}");
    world.purse.fish = Some(60);
    assert_eq!(
        order(&mut world, page).last().map(String::as_str),
        Some(SENT)
    );
    for item in [Item::EMBER, Item::SENSOR] {
        world.bag.remove(item, 1);
    }
    let once = "На ярмарке кузнец шлёт детали раз в смену: следующий заказ — после рассвета";
    assert_eq!(order(&mut world, page), [once]);
    assert_eq!((world.purse.fish, has(&world)), (Some(52), [0, 0]));

    // Сохранился и загрузил — заказ за смену всё равно один. Призрак в файл не пишут: он встаёт снова.
    let mut again = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    again.purse.fish = Some(52);
    assert_eq!(
        order(&mut again, page).last().map(String::as_str),
        Some(once)
    );
    assert_eq!(again.purse.fish, Some(52));

    // Рассвет — можно снова.
    let day = world.clock.day;
    world.clock.time = 0.0399;
    while world.clock.day == day {
        world.play(Input::default());
    }
    for _ in 0..(1.0 / STEP) as usize {
        world.play(Input::default());
    }
    assert_eq!(
        order(&mut world, page).last().map(String::as_str),
        Some(SENT)
    );
}
