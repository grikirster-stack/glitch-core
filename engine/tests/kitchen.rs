//! Печка и котёл глазами игрока. Полная сверка с Godot — examples/verify_registry.rs,
//! verify_load.rs, verify_play.rs и verify_catalog.rs.
use mur_glitch_core::{
    body::center,
    brew::{larder, potion},
    catalog::{balance::BREW_TIME, Item, Machine},
    godot::{Dictionary, Variant},
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{Bake, Brewed, FarmEvent, GameWorld, Player, Reply, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Пустое место в небе.
const HEARTH: Cell = Cell { x: 200, y: 16 };

fn world(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    world.hero.position = Vec2::new(5000.0, 300.0);
    world
}

fn at(right: i32) -> Cell {
    Cell {
        x: HEARTH.x + right,
        ..HEARTH
    }
}

fn build(world: &mut GameWorld, kind: Machine, cell: Cell) -> usize {
    world.build(kind, cell).expect("место свободно");
    world.building_at(cell).unwrap()
}

/// Подойти к постройке, взять в лапу вещь и нажать E.
fn press_e(world: &mut GameWorld, cell: Cell, item: Item) -> Option<Reply> {
    world.hero.position = center((cell.x, cell.y - 1));
    let slots = &world.bag.slots;
    let slot = slots.iter().position(|slot| slot.item == item);
    world.bag.selected = slot.expect("вещь лежит в быстром ряду");
    world.touch(cell, false);
    world.touch(cell, true)
}

/// Прожить столько секунд и собрать, что случилось само.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<FarmEvent> {
    let steps = (seconds / STEP).round() as usize;
    let mut events = Vec::new();
    for _ in 0..steps {
        world.step();
        events.extend(world.events.iter().copied());
    }
    events
}

fn give(world: &mut GameWorld, stacks: &[(Item, u32)]) {
    for (slot, &(item, count)) in world.bag.slots.iter_mut().zip(stacks) {
        *slot = Stack::new(item, count);
    }
}

fn stored(world: &GameWorld, chest: usize, item: Item) -> u32 {
    let slots = &world.buildings[chest].chest.as_ref().unwrap().slots;
    let same = slots.iter().filter(|slot| slot.item == item);
    same.map(|slot| slot.count).sum()
}

const SUPPLIES: [(Item, u32); 6] = [
    (Item::CHERRY, 4),
    (Item::FLOUR, 5),
    (Item::EGG, 2),
    (Item::COAL, 5),
    (Item::MILK, 1),
    (Item::STONE, 1),
];

/// Из рюкзака уходит ровно на одну закладку, готовое ложится в ближний сундук без замочка.
#[test]
fn an_oven_bakes_from_the_bag_into_the_chest() {
    let mut world = world(Biome::Meadow);
    let oven = build(&mut world, Machine::Oven, at(0));
    let [locked, near, _far] = [1, -2, 3].map(|x| build(&mut world, Machine::Chest, at(x)));
    world.buildings[locked].chest.as_mut().unwrap().locked = true;
    give(&mut world, &SUPPLIES);
    let reply = press_e(&mut world, HEARTH, Item::CHERRY);
    assert_eq!(reply, Some(Reply::Stocked(HEARTH, false)));
    let left = [Item::CHERRY, Item::FLOUR, Item::EGG, Item::COAL];
    assert_eq!(left.map(|item| world.bag.count_of(item)), [2, 4, 1, 4]);
    // Камнем не выбрать выпечку: ещё одна такая же закладка ждёт своей очереди.
    let reply = press_e(&mut world, HEARTH, Item::STONE);
    assert_eq!(reply, Some(Reply::Stocked(HEARTH, false)));
    let reply = press_e(&mut world, HEARTH, Item::STONE);
    assert_eq!(reply, Some(Reply::Lacking(HEARTH)));
    let Work::Oven(cold) = &world.buildings[oven].work else {
        panic!("это печка")
    };
    let lack = [Stack::new(Item::EGG, 1), Stack::new(Item::CHERRY, 2)];
    assert_eq!(world.oven_lacks(cold), (Bake::Pie, lack.to_vec()));
    live(&mut world, 5.9);
    assert_eq!(stored(&world, near, Item::PIE), 0);
    live(&mut world, 6.2);
    assert_eq!([locked, near].map(|i| stored(&world, i, Item::PIE)), [0, 2]);
}

/// С края досягаемости печка берёт из лапы сколько влезет, остальное остаётся в рюкзаке.
#[test]
fn an_oven_takes_from_afar_only_what_fits() {
    let mut world = world(Biome::Meadow);
    build(&mut world, Machine::Oven, HEARTH);
    give(&mut world, &[(Item::FLOUR, 20)]);
    world.hero.position = center((HEARTH.x, HEARTH.y)).offset(42.0, 0.0);
    let reply = world.touch(HEARTH, true);
    assert_eq!(reply, Some(Reply::Loaded(HEARTH)));
    // Пирогу нужна одна мука, а закладок в печке бывает четыре.
    assert_eq!(world.bag.count_of(Item::FLOUR), 16);
    assert_eq!(world.touch(HEARTH, true), None);
}

/// Молоко в лапе просит блинчики. Вишни они не берут, а начатый пирог допекается.
#[test]
fn a_change_of_mind_returns_the_supplies() {
    let mut world = world(Biome::Meadow);
    build(&mut world, Machine::Oven, HEARTH);
    give(&mut world, &SUPPLIES);
    press_e(&mut world, HEARTH, Item::CHERRY);
    // Вторую закладку пирога заберут блинчики — и мука с яйцом останутся в печке.
    press_e(&mut world, HEARTH, Item::CHERRY);
    assert_eq!(world.bag.count_of(Item::CHERRY), 0);
    let reply = press_e(&mut world, HEARTH, Item::MILK);
    assert_eq!(reply, Some(Reply::Stocked(HEARTH, true)));
    assert_eq!(world.bag.count_of(Item::CHERRY), 2);
    assert_eq!(world.bag.count_of(Item::EGG), 0);
    live(&mut world, 12.2);
    let baked = world.drops.list.iter();
    let baked: Vec<_> = baked
        .map(|drop| (drop.stack.item, drop.stack.count))
        .collect();
    assert_eq!(baked, [(Item::PIE, 1), (Item::PANCAKE, 3)]);
}

/// Сложить дары в котёл и доварить.
fn brew(world: &mut GameWorld, gifts: [Item; 3]) -> Brewed {
    for gift in gifts {
        let reply = press_e(world, HEARTH, gift);
        assert_eq!(reply, Some(Reply::Loaded(HEARTH)));
    }
    match live(world, BREW_TIME + 0.1)[..] {
        [FarmEvent::Brewed(brewed)] => brewed,
        ref other => panic!("котёл не доварил: {other:?}"),
    }
}

#[test]
fn the_secret_recipe_makes_the_potion_of_the_land() {
    let mut world = world(Biome::Snow);
    build(&mut world, Machine::Cauldron, HEARTH);
    let gifts = larder(Biome::Snow);
    let stacks: Vec<_> = gifts.iter().map(|&gift| (gift, 9)).collect();
    give(&mut world, &stacks);
    let recipe = world.recipe();
    let spare = gifts.iter().copied().find(|gift| !recipe.contains(gift));
    let wrong = brew(&mut world, [recipe[0], spare.unwrap(), recipe[2]]);
    assert_eq!((wrong.land, wrong.hits, wrong.cook), (None, 2, Some(0)));
    assert!(!world.secret.known);

    let right = brew(&mut world, [recipe[1], recipe[0], recipe[2]]);
    assert_eq!((right.land, right.hits), (Some(Biome::Snow), 3));
    assert!(right.first && world.secret.known && world.book.has(Biome::Snow));
    assert_eq!(world.bag.count_of(potion(Biome::Snow)), 1);
    // Находка записана в хронику мира.
    let file = world.save();
    let chronicle = file.get("game").and_then(|game| game.get("chronicle"));
    let day = &chronicle.unwrap().list("list")[0];
    let event = Variant::Array(vec!["brew".into(), "".into(), "".into(), 1.into()]);
    assert_eq!((day.int("a", 0), day.list("ev")), (1, &[event][..]));

    let again = brew(&mut world, recipe);
    assert!(!again.first);
}

/// Дар чужого края котёл берёт, только если этот край уже в книге рецептов.
#[test]
fn a_recipe_from_the_book_is_brewed_abroad() {
    let mut world = world(Biome::Meadow);
    build(&mut world, Machine::Cauldron, HEARTH);
    let own = larder(Biome::Meadow);
    let brought = |land: Biome| {
        let gifts = world.land_recipe(land).into_iter();
        gifts.into_iter().find(|gift| !own.contains(gift))
    };
    let mut lands = Biome::ALL.into_iter();
    let land = lands.find_map(|land| Some((land, brought(land)?)));
    let (land, foreign) = land.expect("в чьём-то рецепте есть привозной дар");
    let gifts = world.land_recipe(land);
    give(&mut world, &gifts.map(|gift| (gift, 5)));
    let reply = press_e(&mut world, HEARTH, foreign);
    assert_eq!(reply, Some(Reply::Unfit(HEARTH)));

    world.book.note(land);
    let brewed = brew(&mut world, gifts);
    assert_eq!(brewed.land, Some(land));
    assert_eq!(world.bag.count_of(potion(land)), 1);
    // О своём рецепте мир от этого ничего не узнал.
    assert!(!world.secret.known);
    assert_eq!(world.book, Lands(1 << land as u8));
}

/// Записать мир, испортить в файле запись этой постройки и открыть его снова.
fn spoil(world: &GameWorld, i: usize, changes: Vec<(&str, Variant)>) -> Work {
    let mut data = world.save();
    let Some(Variant::Array(buildings)) = data.get_mut("machines") else {
        panic!("в файле есть постройки")
    };
    for (key, value) in changes {
        buildings[i].set(key, value);
    }
    let mut world = GameWorld::open(LegacySave { data }, PLAYER).expect("мир открывается");
    world.buildings.remove(i).work
}

/// Из испорченного файла печка не берёт ни чужого, ни лишнего и без припасов в печи не печёт.
#[test]
fn a_broken_record_leaves_the_oven_cold() {
    let mut world = world(Biome::Meadow);
    let oven = build(&mut world, Machine::Oven, HEARTH);
    let read = |key: &str, stock: &[(Item, i64)], baking: bool| {
        let rows = stock.iter();
        let rows = rows.map(|&(item, count)| (item.0.into(), count.into()));
        let stock = Variant::Dictionary(Dictionary(rows.collect()));
        let Work::Oven(oven) = spoil(&world, oven, vec![(key, stock), ("baking", baking.into())])
        else {
            panic!("это печка")
        };
        ([oven.stock, oven.in_work], oven.job)
    };
    let flour = |count| vec![Stack::new(Item::FLOUR, count)];
    let odd = [(Item::FLOUR, 500), (Item::STONE, 3), (Item::EGG, -2)];
    assert_eq!(read("stock", &odd, true), ([flour(99), vec![]], None));
    let mix = [(Item::FLOUR, 1)];
    assert_eq!(read("in_work", &mix, false), ([vec![], vec![]], None));
    assert_eq!(read("in_work", &mix, true), ([vec![], flour(1)], Some(0.0)));
}

/// Котёл берёт из файла три разных дара, а варит, только когда их три.
#[test]
fn a_broken_record_leaves_the_cauldron_cold() {
    let mut world = world(Biome::Meadow);
    let cauldron = build(&mut world, Machine::Cauldron, HEARTH);
    let read = |pot: &[Item]| {
        let pot = pot.iter().map(|gift| gift.0).collect();
        match spoil(
            &world,
            cauldron,
            vec![("pot", pot), ("brewing", true.into())],
        ) {
            Work::Cauldron(cauldron) => (cauldron.pot, cauldron.job),
            _ => panic!("это котёл"),
        }
    };
    let gifts = larder(Biome::Meadow);
    let [first, second, third, fourth] = [0, 1, 2, 3].map(|i| gifts[i]);
    assert_eq!(
        read(&[first, Item::BUCKET, first, second]),
        (vec![first, second], None)
    );
    assert_eq!(
        read(&[first, second, third, fourth]),
        (vec![first, second, third], Some(0.0))
    );
}

/// После загрузки котёл доваривает, но отдавать зелье некому: оно ложится рядом.
#[test]
fn a_kitchen_goes_on_after_the_save() {
    let mut world = world(Biome::Meadow);
    build(&mut world, Machine::Cauldron, HEARTH);
    let oven = build(&mut world, Machine::Oven, at(3));
    let recipe = world.recipe();
    give(&mut world, &recipe.map(|gift| (gift, 1)));
    for gift in recipe {
        press_e(&mut world, HEARTH, gift);
    }
    give(&mut world, &SUPPLIES);
    press_e(&mut world, at(3), Item::CHERRY);
    live(&mut world, 2.0);
    let save = LegacySave { data: world.save() };
    let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
    let Work::Oven(hot) = &world.buildings[oven].work else {
        panic!("это печка")
    };
    assert_eq!((hot.job.is_some(), hot.in_work.len()), (true, 4));
    let events = live(&mut world, 4.1);
    let brewed = Brewed {
        cell: HEARTH,
        land: Some(Biome::Meadow),
        hits: 3,
        first: true,
        cook: None,
    };
    assert_eq!(events, [FarmEvent::Brewed(brewed)]);
    let lying = world.drops.list.iter();
    let lying: Vec<_> = lying.map(|drop| drop.stack.item).collect();
    assert_eq!(lying, [Item::MOUSE_POTION, Item::PIE]);
}
