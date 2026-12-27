//! Растения в лапах и рассвет. Полная сверка с Godot — examples/verify_play.rs и verify_load.rs.
use mur_glitch_core::{
    catalog::{Item, Machine, Tile},
    dna,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        Barren, Deed, Denial, GameWorld, Input, Picked, Player, Reply, Sower, Stage, Tended, STEP,
    },
    worldgen::{Cell, PlantKind},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Клетка над травой посреди островка [`island`].
const BED: Cell = Cell { x: 100, y: 9 };

/// Котик на травяном островке в небе, над ним и вокруг пусто.
fn island(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    for x in BED.x - 4..=BED.x + 4 {
        world.set_tile(x, BED.y + 1, Tile::GRASS.0);
        for y in 0..=BED.y {
            world.set_tile(x, y, Tile::AIR.0);
        }
    }
    world.hero.position = Vec2::new(middle(BED).x() + 24.0, f64::from(BED.y * 16 + 5));
    world
}

fn middle(Cell { x, y }: Cell) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8))
}

/// Держать кнопку на клетке столько секунд.
fn work(world: &mut GameWorld, cell: Cell, dig: bool, seconds: f64) {
    let hands = Hands {
        at: middle(cell),
        dig,
        place: !dig,
    };
    let input = Input {
        hands,
        ..Input::default()
    };
    for _ in 0..(seconds / STEP).ceil() as usize {
        world.play(input);
    }
}

fn sow(world: &mut GameWorld, seed: Item, cell: Cell) -> Option<Denial> {
    world.bag.slots[world.bag.selected] = Stack::new(seed, 5);
    work(world, cell, false, STEP);
    world.play(Input::default());
    let before = world.plants.len();
    work(world, cell, false, STEP);
    let denied = world.denied;
    assert_eq!(world.plants.len(), before, "второе семечко рядом не встаёт");
    world.play(Input::default());
    denied
}

fn fallen(world: &GameWorld, item: Item) -> u32 {
    let lying = world.drops.list.iter().map(|drop| drop.stack);
    let bag = world.bag.slots.iter().copied();
    let same = lying.chain(bag).filter(|stack| stack.item == item);
    same.map(|stack| stack.count).sum()
}

#[test]
fn seed_becomes_a_tree_with_fruit_and_the_tree_becomes_logs_and_seeds() {
    let mut world = island(Biome::Meadow);
    let denied = sow(&mut world, Item::SEED_APPLE, BED);
    assert_eq!(denied, Some(Denial::Barren(Barren::Taken)));
    let tree = world.plants.len() - 1;
    assert!(matches!(
        world.plants[tree].stage(world.clock.seconds),
        Stage::Sprout(_)
    ));
    assert_eq!(world.bag.selected_stack().count, 4);

    // Яблоня растёт двести секунд, плод зреет ещё шестьдесят.
    world.clock.seconds += 130.0;
    assert_eq!(
        world.plants[tree].stage(world.clock.seconds),
        Stage::Young(0.5)
    );
    assert_eq!(world.plant_hint(tree, false), "Яблоня растёт: 65 %");
    world.clock.seconds += 80.0;
    assert_eq!(
        (world.plants[tree].fruit, fallen(&world, Item::APPLE)),
        (0, 0)
    );
    for _ in 0..(121.0 / STEP) as usize {
        world.step();
    }
    assert_eq!(world.plants[tree].fruit, 2);
    assert_eq!(world.plant_hint(tree, true), "[E] — потрясти: Яблоня");

    let touch = Input {
        touch: true,
        ..Input::default()
    };
    world.play(touch);
    let apples = Stack::new(Item::APPLE, 2);
    let apple = PlantKind::Apple;
    assert_eq!(
        world.reply,
        Some(Reply::Picked(apple, Picked::Fruit(apples)))
    );
    assert_eq!(
        world.harvest_words(apple, Picked::Fruit(apples)),
        "Собрано: Яблоко"
    );
    assert_eq!(
        world.plant_hint(tree, false),
        "Яблоня: плоды ещё зреют · ЛКМ — срубить"
    );
    world.play(Input::default());
    world.play(touch);
    assert_eq!(world.reply, Some(Reply::Picked(apple, Picked::Unripe)));
    assert_eq!(
        world.harvest_words(apple, Picked::Unripe),
        "Яблоня: плоды ещё зреют"
    );

    let seeds = fallen(&world, Item::SEED_APPLE);
    work(&mut world, BED, true, 1.4 - STEP);
    assert!(world.plants[tree].alive && world.paws.progress > 0.9);
    let hands = Hands {
        at: middle(BED),
        dig: true,
        place: false,
    };
    while world.tended.is_none() {
        world.play(Input {
            hands,
            ..Input::default()
        });
    }
    let Some(Tended::Felled { plant, seeds: more }) = world.tended else {
        panic!("{:?}", world.tended);
    };
    assert!(plant == tree && !world.plants[tree].alive && (1..=2).contains(&more));
    assert_eq!(fallen(&world, Item::LOG), 3);
    assert_eq!(fallen(&world, Item::SEED_APPLE), seeds + more);
    assert_eq!(world.can_sow(PlantKind::Apple, BED), Ok(()));
}

#[test]
fn seed_is_refused_where_it_would_not_grow() {
    let mut world = island(Biome::Meadow);
    let beside = |right: i32| Cell {
        x: BED.x + right,
        ..BED
    };
    assert_eq!(world.can_sow(PlantKind::Palm, BED), Err(Barren::NoSand));
    world.set_tile(BED.x, BED.y + 1, Tile::STONE.0);
    assert_eq!(world.can_sow(PlantKind::Apple, BED), Err(Barren::NoSoil));
    world.set_tile(BED.x, BED.y + 1, Tile::DIRT.0);
    world.set_tile(BED.x, BED.y - 3, Tile::STONE.0);
    assert_eq!(world.can_sow(PlantKind::Apple, BED), Err(Barren::Covered));
    // Кусту хватает одной клетки над собой.
    assert_eq!(world.can_sow(PlantKind::Bush, BED), Ok(()));
    world.set_tile(BED.x, BED.y - 3, Tile::AIR.0);
    sow(&mut world, Item::SEED_APPLE, BED);
    assert_eq!(
        world.can_sow(PlantKind::Sakura, beside(1)),
        Err(Barren::Crowded)
    );
    assert_eq!(world.can_sow(PlantKind::Sakura, beside(2)), Ok(()));
    assert_eq!(world.can_sow(PlantKind::Wheat, beside(1)), Ok(()));
    let village = world.land.village.as_ref().unwrap().cell;
    let pool = Cell {
        x: village.x - 48,
        y: village.y - 1,
    };
    assert_eq!(world.can_sow(PlantKind::Bush, pool), Err(Barren::Fountain));
}

#[test]
fn e_shakes_the_tree_before_taking_a_building_apart() {
    let mut world = island(Biome::Meadow);
    sow(&mut world, Item::SEED_APPLE, BED);
    let corner = Cell {
        x: BED.x + 2,
        ..BED
    };
    world.build(Machine::Collector, corner).unwrap();
    // Пустая лапа разбирает коллектор, но дерево рядом важнее.
    world.bag.slots[world.bag.selected] = Stack::EMPTY;
    let away = Cell { x: 5, y: 5 };
    let deed = |world: &GameWorld| world.target(away).map(|target| target.deed);
    assert_eq!(deed(&world), Some(Deed::Pick));
    world.fell(world.plants.len() - 1).unwrap();
    assert_eq!(deed(&world), Some(Deed::Dismantle));
}

#[test]
fn e_goes_to_the_plant_with_something_to_give_then_to_the_shown_one() {
    let mut world = island(Biome::Meadow);
    sow(&mut world, Item::SEED_RUBBER, BED);
    let beside = Cell {
        x: BED.x + 1,
        ..BED
    };
    sow(&mut world, Item::WHEAT, beside);
    let near = world.plants.len() - 1;
    let far = near - 1;
    let kinds = [far, near].map(|plant| world.plants[plant].kind);
    assert_eq!(kinds, [PlantKind::Rubber, PlantKind::Wheat]);
    let away = Cell { x: 5, y: 5 };
    let mut ask = |sap, ears, aim| {
        world.plants[far].fruit = sap;
        world.plants[near].fruit = ears;
        world.plant_for(aim)
    };
    assert_eq!(ask(2, 3, away), Some(near));
    assert_eq!(ask(2, 3, BED), Some(far));
    // Колоски ближе, и показали на них, но срезать пока нечего.
    assert_eq!(ask(2, 0, away), Some(far));
    assert_eq!(ask(2, 0, beside), Some(far));
    assert_eq!(ask(0, 0, away), Some(near));
    assert_eq!(ask(0, 0, BED), Some(far));
}

#[test]
fn tree_remembers_who_planted_it_and_grows_native_to_its_land() {
    let mut world = island(Biome::Snow);
    let patch = dna::patch(&format!("{:0>56}", "4456")).unwrap();
    world.sower = Sower {
        dna: dna::of(&patch, 2),
        coat: 2,
        nick: "Мурзик".into(),
    };
    sow(&mut world, Item::SEED_APPLE, BED);
    let tree = world.plants.last().unwrap();
    assert_eq!((tree.kind, tree.by.as_str()), (PlantKind::Spruce, "Мурзик"));
    // Две красные клетки, по одной оранжевой и жёлтой.
    assert_eq!(tree.dna & 0xfff, 0x654);
    assert_eq!(dna::clean(tree.dna), tree.dna);

    // Семечко этого дерева помнит его: помесь берёт листву от одного, цветки от другого.
    let other = dna::of(&dna::patch(&format!("{:0>56}", "78")).unwrap(), 5);
    for salt in 0..20 {
        let child = dna::cross(tree.dna, other, salt);
        assert_eq!(dna::clean(child), child);
        let colors = (child & 15, child >> 4 & 15);
        assert!([(4, 8), (7, 5)].contains(&colors), "{colors:?}");
    }
    assert_eq!(dna::cross(0, other, 1), other);
}

fn squirrel_forest() -> (GameWorld, usize) {
    let world = GameWorld::new(5150, Biome::Forest, PLAYER);
    let home = (0..world.plants.len())
        .find(|&i| world.has_squirrel(i))
        .unwrap();
    (world, home)
}

#[test]
fn squirrel_hint_depends_on_cones_in_the_crown_and_in_the_paw() {
    let (mut w, home) = squirrel_forest();
    assert_eq!(w.plant_hint(home, true), "[E] — потрясти ель");
    assert_eq!(
        w.plant_hint(home, false),
        "[E] — потрясти ель · белка ждёт шишку · ЛКМ — срубить"
    );
    w.plants[home].fruit = 0;
    // HUD берёт имя у самой ели, а ответ Game.plant_pick — из Plant.KINDS.
    assert_eq!(w.plant_hint(home, true), "Ель: плоды ещё зреют");
    let empty = w.pick_plant(home);
    assert_eq!(
        w.harvest_words(PlantKind::Spruce, empty),
        "Ёлочка: плоды ещё зреют"
    );
    w.bag.slots[w.bag.selected] = Stack::new(Item::SEED_SPRUCE, 2);
    assert_eq!(w.plant_hint(home, false), "[E] — угостить белку шишкой");
    let treat = w.pick_plant(home);
    assert_eq!(
        w.harvest_words(PlantKind::Spruce, treat),
        "Белка взяла шишку и сбросила тебе гриб из своих запасов — белки сушат грибы на ветках!"
    );
    let busy = w.pick_plant(home);
    assert_eq!(
        w.harvest_words(PlantKind::Spruce, busy),
        "Белка ещё грызёт прошлую шишку — загляни попозже"
    );
}

#[test]
fn fixed_plants_never_offer_chopping_but_wheat_can_be_cut() {
    let mut w = island(Biome::Meadow);
    let find = |kind| w.plants.iter().position(|p| p.kind == kind).unwrap();
    let cow = find(PlantKind::Cow);
    let wheat = find(PlantKind::Wheat);
    assert_eq!(w.plant_hint(cow, false), "[E] — подоить коровку");
    let milk = w.pick_plant(cow);
    assert_eq!(
        w.harvest_words(PlantKind::Cow, milk),
        "Собрано: молоко × 1. С мукой и яйцом — в печку: выйдут блинчики"
    );
    let wait = "Коровка-котик: коровка ещё не нагуляла молока";
    assert_eq!(w.plant_hint(cow, false), wait);
    assert_eq!(w.harvest_words(PlantKind::Cow, Picked::Unripe), wait);
    assert_eq!(
        w.plant_hint(wheat, false),
        "[E] — срезать колоски · ЛКМ — срубить"
    );
    let crop = w.pick_plant(wheat);
    assert_eq!(
        w.harvest_words(PlantKind::Wheat, crop),
        "Собрано: колосок × 3. Из трёх колосков выйдет мука"
    );
    assert_eq!(w.plant_hint(wheat, true), "Колоски: колоски ещё зреют");
}

#[test]
fn growth_rounding_does_not_make_sap_ready_and_anchors_hide_the_axe() {
    let mut w = island(Biome::Meadow);
    sow(&mut w, Item::SEED_RUBBER, BED);
    let tree = w.plants.len() - 1;
    let rubber = PlantKind::Rubber;
    let grown = w.plants[tree].born + rubber.breed().grows;
    w.clock.seconds = grown - STEP;
    assert_eq!(w.plant_hint(tree, true), "Каучуковое дерево растёт: 100 %");
    w.clock.seconds = grown;
    assert_eq!(
        w.plant_hint(tree, true),
        "Каучуковое дерево: сок ещё набегает"
    );
    assert_eq!(
        w.harvest_words(rubber, Picked::Unripe),
        "Каучуковое дерево: сок ещё набегает в плошку"
    );
    w.plants[tree].fruit = 2;
    w.plants[tree].anchor = true;
    assert_eq!(
        w.plant_hint(tree, false),
        "[E] — собрать сок: Каучуковое дерево"
    );
    let sap = w.pick_plant(tree);
    assert_eq!(
        w.harvest_words(rubber, sap),
        "Собрано: сок каучука × 2. С серой из него выйдет резина"
    );
}

#[test]
fn squirrels_live_on_every_fourth_plant_if_it_is_a_grown_forest_fir() {
    let (mut w, home) = squirrel_forest();
    for (i, plant) in w.plants.iter().enumerate() {
        assert_eq!(
            w.has_squirrel(i),
            i % 4 == 1 && plant.kind == PlantKind::Spruce
        );
    }
    // У одной и той же ели проверяем все три формы (номер % 3) и соседние номера.
    for i in 0..12 {
        w.plants.swap(home, i);
        assert_eq!(w.has_squirrel(i), i % 4 == 1);
        w.plants.swap(i, home);
    }
    let grows = w.plants[home].kind.breed().grows;
    w.plants[home].born = 0.;
    w.clock.seconds = grows * 0.75;
    assert!(!w.has_squirrel(home));
    w.clock.seconds = grows;
    assert!(w.has_squirrel(home));
    w.plants[home].alive = false;
    assert!(!w.has_squirrel(home));
    w.plants[home].alive = true;
    w.land.biome = Biome::Snow;
    assert!(!w.has_squirrel(home));
}

#[test]
fn each_squirrel_trades_at_once_then_rests_for_forty_five_seconds() {
    let (mut w, home) = squirrel_forest();
    let other = (home + 1..w.plants.len())
        .find(|&i| w.has_squirrel(i))
        .unwrap();
    w.bag.slots[2] = Stack::new(Item::SEED_SPRUCE, 3);
    assert!(!w.offers_cone());
    w.bag.selected = 2;
    assert!(w.offers_cone());
    let gift = Picked::Treat(Stack::new(Item::MUSHROOM, 1));
    let cones = w.plants[home].fruit;
    assert_eq!(w.pick_plant(home), gift);
    assert_eq!(w.plants[home].fruit, cones);
    assert_eq!(w.pick_plant(home), Picked::Busy);
    assert_eq!(w.bag.selected_stack().count, 2);
    assert_eq!(w.bag.count_of(Item::MUSHROOM), 1);
    // Белка на соседней ели не отдыхает. Своими запасами делится и при пустой кроне.
    w.plants[other].fruit = 0;
    assert_eq!(w.pick_plant(other), gift);
    w.clock.seconds = 45. - STEP;
    let before = w.bag.slots;
    assert_eq!(w.pick_plant(home), Picked::Busy);
    assert_eq!(w.bag.slots, before);
    w.clock.seconds = 45.;
    assert_eq!(w.pick_plant(home), gift);
    assert!(!w.offers_cone());
    assert_eq!(w.bag.count_of(Item::MUSHROOM), 3);
}

#[test]
fn a_full_bag_drops_the_gift_and_an_empty_stack_just_shakes_the_tree() {
    let (mut w, home) = squirrel_forest();
    w.bag.slots.fill(Stack::new(Item::STONE, 1));
    w.bag.slots[0] = Stack::new(Item::SEED_SPRUCE, 2);
    let gift = Stack::new(Item::MUSHROOM, 1);
    assert_eq!(w.pick_plant(home), Picked::Treat(gift));
    assert_eq!(w.bag.selected_stack().count, 1);
    assert_eq!(w.bag.count_of(Item::MUSHROOM), 0);
    assert_eq!(w.drops.list.len(), 1);
    let drop = &w.drops.list[0];
    assert_eq!((drop.stack, drop.position), (gift, w.hero.position));
    // В выбранной ячейке остался только номер предмета. Шишку из другой не тратим.
    w.bag.selected = 1;
    w.bag.slots[1] = Stack {
        item: Item::SEED_SPRUCE,
        ..Stack::EMPTY
    };
    assert!(!w.offers_cone());
    let fruit = Picked::Fruit(Stack::new(Item::SEED_SPRUCE, 2));
    assert_eq!(w.pick_plant(home), fruit);
    assert_eq!(w.plants[home].fruit, 1);
    assert_eq!(fallen(&w, Item::SEED_SPRUCE), 3);
}

#[test]
fn night_brings_back_ore_and_trees() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.hero.position = world.spawn;
    let ore = Tile::CRYSTAL_ORE.0;
    let count = |world: &GameWorld| {
        let tiles = world.cells.tiles().iter();
        tiles.filter(|&&tile| tile == ore).count()
    };
    let whole = count(&world);
    let veins: Vec<usize> = (0..world.cells.tiles().len())
        .filter(|&i| world.cells.tiles()[i] == ore)
        .collect();
    let width = world.land.surface.len();
    for i in &veins[..veins.len() / 2] {
        world.set_tile((i % width) as i32, (i / width) as i32, Tile::STONE.0);
    }
    let (left, plants) = (count(&world), world.plants.len());
    world.clock.time = 0.039;
    for _ in 0..(20.0 / STEP) as usize {
        world.step();
    }
    assert_eq!(world.clock.day, 2);
    let grown = count(&world) - left;
    assert!(
        grown > 0 && count(&world) < whole,
        "{left}, {grown}, {whole}"
    );
    assert!((1..=5).contains(&(world.plants.len() - plants)));
    let sprouts = &world.plants[plants..];
    assert!(sprouts
        .iter()
        .all(|sprout| sprout.fruit == 0 && sprout.born > 0.0));
}

#[test]
fn cow_swims_when_her_meadow_floods() {
    let mut world = island(Biome::Meadow);
    let cow = world
        .plants
        .iter()
        .position(|plant| plant.kind == PlantKind::Cow);
    let cow = cow.expect("коровка есть на лугу");
    world.step();
    let dry = world.plants[cow].root;
    assert!(!world.plants[cow].floats());
    let Cell { x, y } = world.plants[cow].ground;
    for column in x - 3..=x + 3 {
        for row in y - 4..y {
            let wall = (column - x).abs() == 3;
            world.set_tile(
                column,
                row,
                if wall { Tile::STONE.0 } else { Tile::WATER.0 },
            );
        }
        world.set_tile(column, y, Tile::STONE.0);
    }
    for _ in 0..120 {
        world.step();
    }
    assert!(world.plants[cow].floats() && world.plants[cow].root.y < dry.y);
    assert_eq!(world.fell(cow), Err(Denial::Fixed(PlantKind::Cow)));
}
