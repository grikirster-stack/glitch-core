//! Схемы автоматики на карточке «Сейчас» (docs/workers.md, § 4; сценарий tools/scenarios/scheme_card.gd): какую она
//! предлагает двору и как ведёт за деталями, когда призрак уже стоит. Предложение с эталоном сверяет
//! examples/verify_now.rs.
use mur_glitch_core::{
    beams::RED,
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    math::Vec2,
    scheme::{Draft, PAGES},
    skills::Skills,
    terrain::Biome,
    world::{
        work::Deal, Card, Command, FairAct, FairRule, GameWorld, Input, Player, Purse, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 40;
const HOME: i32 = 100;
const BURNER: i32 = HOME + 30;
/// Столько секунд дело стоит, прежде чем карточка сменит его.
const STUCK: f64 = 301.0;
const CARGO: &str = "Котолёт → «Снег»: Собери груз · Бревно 0/30";
const NIGHT: &str = "Горелка на ночь";
const WHY: &str = "Горелка жжёт топливо и днём. Луч огонька включит её на ночь.";
const PRESS: &str = "Нажми на призрак";

/// Ровный двор вдали от лагеря: доска склада, сундук рядом с ней и горелка, которая горит и днём. Рюкзак и кошелёк
/// пусты, а котик стоит у горелки.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.give_kit();
    for x in HOME - 70..=HOME + 90 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in FLOOR..FLOOR + 5 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    build(&mut world, Machine::Storage, HOME);
    build(&mut world, Machine::Chest, HOME + 1);
    let burner = build(&mut world, Machine::Burner, BURNER);
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("это горелка")
    };
    (flame.color, flame.left, flame.enabled) = (RED, 1e6, true);
    world.bag.slots.fill(Stack::EMPTY);
    world.take_purse(Purse::default(), 7);
    world.purse.fish = Some(0);
    (world.clock.day, world.clock.time) = (2, 0.3);
    stand(&mut world, BURNER - 10);
    live(&mut world, 0.5);
    world
}

/// То же, а рецепты огонька и датчика открыла копилка.
fn skilled_yard() -> GameWorld {
    let mut world = yard();
    world.bag.seen.insert(Item::FISH_PAIL);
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
    world.hero.position = floor(x).offset(0., -3.);
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let left = world.bag.add(&world.catalog, Stack::new(item, count));
    assert!(left.is_empty());
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
    }
}

/// Прошло столько секунд, а котик ничего не делал.
fn idle(world: &mut GameWorld, seconds: f64) {
    world.clock.seconds += seconds;
}

fn card(world: &mut GameWorld) -> Card {
    let card = world.now(false).unwrap();
    println!("CARD {card:?}");
    card
}

/// Ради чего дело, оно само и счёт.
fn told(world: &mut GameWorld) -> String {
    let card = card(world);
    format!("{}: {} {}/{}", card.title, card.text, card.have, card.need)
}

fn page() -> usize {
    PAGES.iter().position(|page| page.title == NIGHT).unwrap()
}

/// Котик ничего не делает, и карточка обходит всю очередь построек. Дошла ли она до схемы?
fn until_scheme(world: &mut GameWorld) -> Option<Card> {
    (0..24).find_map(|_| {
        idle(world, STUCK);
        Some(card(world)).filter(|card| card.title == "Автоматика двора")
    })
}

/// «Построить по схеме»: призрак встаёт к горелке. Не хватает огонька и датчика.
fn start_ghost(world: &mut GameWorld) {
    world.fulfil(Command::StartGhost(Draft::Page(page())));
    live(world, 0.5);
    let ghost = world.ghost_of(0).unwrap();
    assert_eq!((ghost.cells.len(), ghost.pending()), (3, 2));
}

/// Клетка призрака, где встанет эта деталь.
fn spot(world: &GameWorld, item: Item) -> Cell {
    let cells = &world.ghost_of(0).unwrap().cells;
    cells.iter().find(|spot| spot.item == item).unwrap().cell
}

/// Нажать на рецепт, который открыла карточка.
fn craft(world: &mut GameWorld, item: Item) {
    let lines = world.book().listed(&world.catalog, None);
    let line = lines
        .into_iter()
        .find(|line| line.output(&world.catalog).0 == item);
    let had = world.bag.count_of(item);
    world.craft(line.unwrap()).unwrap();
    assert!(world.bag.count_of(item) > had);
}

/// Карточка ведёт за деталью, а не к сундуку и не к призраку.
fn is_part(card: &Card) -> bool {
    card.text.starts_with("Деталь схемы · ")
}

#[test]
fn a_still_cargo_gives_way_to_a_scheme_once() {
    let mut world = yard();
    stand(&mut world, HOME - 20);
    assert_eq!(told(&mut world), CARGO, "груз ещё не простоял своё");
    let far = until_scheme(&mut world).unwrap();
    assert_eq!(far.text, format!("Схема «{NIGHT}»"));
    assert_eq!(far.detail, format!("Иди к постройке: Горелка · {WHY}"));
    assert_eq!(
        (far.at, far.scheme),
        (Some(floor(BURNER)), None),
        "призрак встанет рядом с котиком: сперва дойти до горелки"
    );
    stand(&mut world, BURNER - 10);
    let near = card(&mut world);
    assert_eq!(near.detail, format!("Открой схему на карточке · {WHY}"));
    assert_eq!((near.at, near.scheme), (Some(floor(BURNER)), Some(page())));
    assert!(world.has_offered_scheme(page()), "ленте повторять незачем");

    idle(&mut world, STUCK);
    assert_eq!(told(&mut world), CARGO, "не заинтересовала");
    assert_eq!(until_scheme(&mut world), None, "второй раз не предлагает");
}

/// Пока котик строит одну схему, о другой карточка молчит, но и не забывает.
#[test]
fn a_standing_ghost_keeps_the_offer_for_later() {
    let mut world = yard();
    start_ghost(&mut world);
    assert_eq!(until_scheme(&mut world), None);
    assert!(!world.has_offered_scheme(page()));
    world.fulfil(Command::DropGhost);
    assert!(until_scheme(&mut world).is_some());
}

/// Котик делает только то, что просит карточка: приносит сырьё, нажимает рецепты и призраки — и схема собрана.
#[test]
fn the_card_leads_from_ore_to_the_last_block() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    let mut all = [
        (Item::COAL, 3),
        (Item::SAND, 4),
        (Item::COPPER_ORE, 4),
        (Item::STONE, 1),
    ];
    let mut raws = Vec::new();
    for _ in 0..24 {
        let card = card(&mut world);
        if card.title.starts_with("Котолёт") {
            break;
        }
        assert_eq!(card.title, format!("Схема «{NIGHT}»"));
        assert_eq!((card.counter, card.need), ("Блоки", 3));
        if let Some(item) = card.make {
            assert!(is_part(&card), "{}", card.text);
            craft(&mut world, item);
        } else if card.text == PRESS {
            let name = world.catalog.item_name(card.icon);
            assert_eq!(card.detail, format!("Сюда встанет: {name}"));
            let cell = spot(&world, card.icon);
            assert_eq!(card.at, Some(center((cell.x, cell.y))));
            world.bag.hold(card.icon);
            world.build_held(cell).unwrap();
            live(&mut world, 0.5);
        } else {
            // «Песок 0/4 · …»: столько нужно на обе детали сразу.
            assert!(is_part(&card), "{}", card.text);
            let asked = card.detail.split(" · ").find(|words| words.contains('/'));
            let (name, count) = asked.unwrap().rsplit_once(' ').unwrap();
            let (have, need) = count.split_once('/').unwrap();
            let [have, need]: [u32; 2] = [have, need].map(|count| count.parse().unwrap());
            let mut all = all.iter().map(|&(raw, _)| raw);
            let raw = all.find(|&raw| world.catalog.item_name(raw) == name);
            raws.push((raw.unwrap(), need));
            give(&mut world, raw.unwrap(), need - have);
        }
    }
    all.sort();
    raws.sort();
    assert_eq!(raws, all, "за каждым сырьём — один раз");
    for kind in [Machine::Ember, Machine::Sensor] {
        assert!(world.buildings.iter().any(|building| building.kind == kind));
    }
    assert_eq!(told(&mut world), CARGO, "собрано");
}

/// Готовая деталь или сырьё лежит в сундуке двора — карточка сперва зовёт туда, а не под землю.
#[test]
fn what_lies_in_a_chest_of_the_yard_goes_first() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    let near = BURNER - 16;
    build(&mut world, Machine::Chest, near);
    let put = |world: &mut GameWorld, x, item, owner| {
        let cell = Cell { x, y: FLOOR - 1 };
        let i = world.building_at(cell).unwrap();
        let chest = world.buildings[i].chest.as_mut().unwrap();
        chest.slots[0] = Stack::new(item, 9);
        chest.owner = owner;
        card(world)
    };
    let me = world.uid;
    let own = put(&mut world, near, Item::SENSOR, Some(me));
    assert_eq!(own.text, "Возьми из сундука · Датчик");
    assert_eq!(own.detail, "Пригодится для схемы");
    assert_eq!(
        (own.at, own.icon, own.aim),
        (Some(floor(near)), Item::SENSOR, Some(Item::SENSOR))
    );
    let foreign = put(&mut world, near, Item::SENSOR, Some(me + 1));
    assert!(is_part(&foreign), "чужой сундук: {}", foreign.text);
    let common = put(&mut world, near, Item::SENSOR, None);
    assert_eq!(common.text, own.text, "ничей сундук");
    let cache = world.land.ruins[0].chest;
    world.land.ruins[0].chest = Cell {
        x: near,
        y: FLOOR - 1,
    };
    let secret = card(&mut world);
    assert!(is_part(&secret), "тайник руины: {}", secret.text);
    world.land.ruins[0].chest = cache;

    let raw = put(&mut world, near, Item::COPPER_INGOT, Some(me));
    assert_eq!(raw.text, "Возьми из сундука · Медный слиток");
    assert_eq!(raw.aim, Some(Item::EMBER), "первой он нужен огоньку");
    let empty = put(&mut world, near, Item::NONE, Some(me));
    assert!(is_part(&empty), "{}", empty.text);

    // Уголь на складе — груз «Снега», он улетит на котолёте. А датчик в груз не входит.
    let cargo = put(&mut world, HOME + 1, Item::COAL, None);
    assert!(is_part(&cargo), "{}", cargo.text);
    let part = put(&mut world, HOME + 1, Item::SENSOR, None);
    assert_eq!((part.text, part.at), (own.text, Some(floor(HOME + 1))));

    // Название из трёх слов видно целиком: дверь нужна «Автодвери».
    world.fulfil(Command::DropGhost);
    world.fulfil(Command::StartGhost(Draft::Page(0)));
    let door = put(&mut world, near, Item::LIGHT_DOOR, None);
    assert_eq!(door.text, "Возьми из сундука · Дверь на луче");
}

/// Кузнец пришлёт детали за рыбки: карточка говорит об этом, когда их хватает, а за сырьём ещё идти.
#[test]
fn a_shut_recipe_is_explained_and_the_smith_sends_the_parts() {
    let mut world = yard();
    start_ghost(&mut world);
    let shut = card(&mut world);
    assert_eq!(shut.text, "Деталь схемы · Датчик");
    let how = "Рецепт откроет любая находка из списка: ";
    assert!(shut.detail.starts_with(how), "{}", shut.detail);
    assert_eq!((shut.make, shut.scheme), (None, None));

    world.purse.fish = Some(7);
    assert_eq!(card(&mut world), shut);
    world.purse.fish = Some(8);
    let sent = card(&mut world);
    let order = "Открой схему на карточке · Детали за 8 рыбок";
    assert_eq!(sent.detail, format!("{order} · {}", shut.detail));
    assert_eq!(sent.scheme, Some(page()), "там и кнопка «Детали за 8»");

    // Рецепты открыты: за сырьём ещё идти. А сделать можно сразу — тут кузнец ни к чему.
    world.bag.seen.insert(Item::FISH_PAIL);
    let raw = card(&mut world);
    let order = " · или закажи за 8 рыбок";
    assert!(raw.detail.ends_with(order), "{}", raw.detail);
    assert_eq!(raw.scheme, Some(page()));
    give(&mut world, Item::COPPER_ORE, 4);
    let make = card(&mut world);
    assert_eq!(make.make, Some(Item::COPPER_INGOT));
    assert_eq!(make.scheme, None);
}

/// На ярмарке кузнец шлёт детали раз в смену. Сегодня уже слал — карточка о нём молчит.
#[test]
fn at_the_fair_the_smith_is_named_once_a_shift() {
    let mut world = skilled_yard();
    world.set_fair_rule(FairRule::Fair);
    world.fulfil(Command::Trade(Deal::Fair(FairAct::Join)));
    start_ghost(&mut world);
    world.purse.fish = Some(60);
    assert_eq!(card(&mut world).scheme, Some(page()));
    world.fulfil(Command::OrderKit(Draft::Page(page())));
    assert_eq!(card(&mut world).text, PRESS);
    for item in [Item::EMBER, Item::SENSOR] {
        world.bag.remove(item, 1);
    }
    let late = card(&mut world);
    assert!(is_part(&late), "{}", late.text);
    assert_eq!(late.scheme, None);
}

#[test]
fn a_busy_cell_is_cleared_first() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    let cells = [Item::EMBER, Item::SENSOR].map(|item| spot(&world, item));
    for (item, Cell { x, y }) in [Item::EMBER, Item::SENSOR].into_iter().zip(cells) {
        give(&mut world, item, 1);
        world.set_tile(x, y, Tile::STONE.0);
    }
    let busy = card(&mut world);
    assert_eq!(busy.text, "Освободи место для схемы");
    assert_eq!(busy.detail, "Убери то, что стоит в красной клетке");
    // Одна клетка свободна — сперва она, хотя занятая ближе.
    let [ember, sensor] = cells;
    world.set_tile(sensor.x, sensor.y, Tile::AIR.0);
    let free = card(&mut world);
    assert_eq!(free.text, PRESS);
    assert_eq!(free.at, Some(center((sensor.x, sensor.y))));
    world.set_tile(ember.x, ember.y, Tile::AIR.0);
    assert_eq!(card(&mut world).at, Some(center((ember.x, ember.y))));

    // Всё собрано, а котик ушёл: карточка зовёт обратно. Датчика нет — сперва за ним.
    stand(&mut world, HOME - 20);
    assert_eq!(card(&mut world).text, PRESS);
    world.bag.remove(Item::SENSOR, 1);
    assert_eq!(card(&mut world).aim, Some(Item::SENSOR));
    stand(&mut world, BURNER - 10);
    assert_eq!(card(&mut world).icon, Item::EMBER, "огонёк можно ставить");
}

/// Призрак забыли — карточка за него не держится. Дело сдвинулось — ведёт снова.
#[test]
fn a_forgotten_ghost_lets_the_cargo_back() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    assert!(is_part(&card(&mut world)));
    idle(&mut world, STUCK - 2.0);
    assert!(is_part(&card(&mut world)), "ещё не прошло пяти минут");
    idle(&mut world, 2.0);
    assert_eq!(told(&mut world), CARGO);
    give(&mut world, Item::COAL, 1);
    assert!(is_part(&card(&mut world)), "принёс уголь");
    world.fulfil(Command::DropGhost);
    let cargo = card(&mut world);
    assert_eq!(cargo.text, "Собери груз · Уголь", "призрак убран");
}

/// Стук вот-вот стихнет, а детали подождут.
#[test]
fn the_knock_outweighs_the_parts() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    assert!(is_part(&card(&mut world)));
    world.clock.time = 0.62;
    live(&mut world, 1.0);
    assert_eq!(card(&mut world).text, "Ответь на стук");
    (world.clock.day, world.clock.time) = (3, 0.3);
    live(&mut world, 1.0);
    assert!(is_part(&card(&mut world)));
}

/// Деталь выпала из лап или не влезла в рюкзак: подобрать её проще, чем сделать новую.
#[test]
fn a_part_on_the_ground_is_picked_up_first() {
    let mut world = skilled_yard();
    start_ghost(&mut world);
    give(&mut world, Item::SENSOR, 1);
    assert_eq!(card(&mut world).text, PRESS);
    world.bag.remove(Item::SENSOR, 1);
    let paws = world.hero.position.offset(40., 0.);
    world.drops.spill(Stack::new(Item::SENSOR, 1), paws, true);
    let at = world.drops.list.last().unwrap().position;
    let lost = card(&mut world);
    assert_eq!(lost.title, format!("Схема «{NIGHT}»"));
    assert_eq!(lost.text, "Подбери вещь с земли");
    assert_eq!((lost.icon, lost.aim), (Item::SENSOR, Some(Item::SENSOR)));
    assert_eq!(lost.at, Some(at));
}
