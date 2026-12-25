//! Постройки в лапах и под ударом глазами игрока. Полная сверка с Godot — examples/verify_registry.rs.
use mur_glitch_core::{
    beams::{BLUE, GREEN},
    body::center,
    catalog::{Item, Machine, Tile},
    drops::Drop,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Denial, GameWorld, Input, Player, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Пустое место в небе, где стоит всё нужное для проверки.
const YARD: Cell = Cell { x: 200, y: 12 };

fn at(right: i32, down: i32) -> Cell {
    Cell {
        x: YARD.x + right,
        y: YARD.y + down,
    }
}

/// Середина клетки в пикселях мира.
fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

fn world() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.hero.position = Vec2::new(5000.0, 300.0);
    world
}

fn hold(world: &mut GameWorld, item: Item, count: u32) {
    world.bag.selected = 0;
    world.bag.slots[0] = Stack::new(item, count);
}

fn build(world: &mut GameWorld, kind: Machine, cell: Cell) -> usize {
    world.build(kind, cell).expect("место свободно");
    world.building_at(cell).unwrap()
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        world.step();
    }
}

/// Что лежит на земле и ждёт ли оно без срока.
fn spilled(world: &GameWorld) -> Vec<(Item, u32, bool)> {
    let line = |drop: &Drop| (drop.stack.item, drop.stack.count, drop.keeps);
    world.drops.list.iter().map(line).collect()
}

#[test]
fn mirror_goes_from_the_paw_to_the_wall_and_back() {
    let mut world = world();
    hold(&mut world, Item::MIRROR, 2);
    assert_eq!(world.build_held(YARD), Ok(()));
    assert_eq!(world.build_held(YARD), Err(Denial::Busy));
    let mirror = world.building_at(YARD).unwrap();
    assert_eq!(world.bag.slots[0].count, 1, "потрачена одна");
    assert_eq!(world.turn(mirror), Ok(()));
    assert_eq!(world.beams.placed()[mirror].dir, 1);
    world.bag.selected = 3;
    let taken = world.pick_up(mirror).unwrap();
    assert_eq!((taken.item, taken.dropped), (Item::MIRROR, false));
    assert_eq!((world.bag.selected, world.bag.slots[0].count), (0, 2));
    assert_eq!(world.building_at(YARD), None);
    assert_eq!(world.beams.placed().len(), world.buildings.len());
}

#[test]
fn chest_is_taken_only_when_empty_and_spills_when_broken() {
    let mut world = world();
    let chest = build(&mut world, Machine::Chest, YARD);
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[5] = Stack::new(Item::COAL, 40);
    slots[9] = Stack::with_dna(Item::SEED_APPLE, 2, 0x3421);
    assert_eq!(world.pick_up(chest), Err(Denial::NotEmpty));
    assert!(!world.damage(chest, 60.0, 0.0));
    assert!(world.damage(chest, 60.0, 0.0), "прочности на два удара");
    let expected = [
        (Item::COAL, 40, true),
        (Item::SEED_APPLE, 2, true),
        (Item::CHEST, 1, true),
    ];
    assert_eq!(spilled(&world), expected);
    assert_eq!(world.building_at(YARD), None);
}

#[test]
fn full_bag_leaves_the_lighthouse_and_its_lens_underfoot() {
    let mut world = world();
    let tower = build(&mut world, Machine::Pharos, YARD);
    let Work::Pharos(pharos) = &mut world.buildings[tower].work else {
        panic!("это маяк")
    };
    pharos.lens = true;
    world.bag.slots.fill(Stack::new(Item::STONE, 99));
    let taken = world.pick_up(tower).unwrap();
    assert!(taken.lens && taken.dropped);
    let expected = [(Item::PHAROS, 1, false), (Item::LENS, 1, false)];
    assert_eq!(spilled(&world), expected);
    assert_eq!(world.drops.list[0].position, world.hero.position);
}

/// Горелка с голубым пламенем светит в маяк, рядом с маяком стоит кровать.
#[test]
fn dome_takes_the_blows_and_comes_back() {
    let mut world = world();
    let burner = build(&mut world, Machine::Burner, at(0, 0));
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("это горелка")
    };
    (flame.color, flame.left) = (GREEN | BLUE, 60.0);
    let tower = build(&mut world, Machine::Pharos, at(4, 0));
    let bed = build(&mut world, Machine::CatBed, at(6, 1));
    let far = build(&mut world, Machine::CatBed, at(6, 3));
    live(&mut world, 0.1);
    assert!(!world.damage(bed, 120.0, 0.0) && !world.damage(bed, 120.0, 0.0));
    assert_eq!(world.buildings[bed].hp, 100.0, "купол держит двести");
    world.damage(far, 30.0, 0.0);
    assert_eq!(
        world.buildings[far].hp, 70.0,
        "дальше трёх клеток купола нет"
    );
    world.damage(tower, 30.0, 0.0);
    assert_eq!(world.buildings[tower].hp, 70.0, "купол погас");
    live(&mut world, 10.1);
    world.damage(bed, 30.0, 0.0);
    assert_eq!(
        world.buildings[bed].hp, 100.0,
        "через десять секунд он снова стоит"
    );
}

#[test]
fn raided_collector_is_dark_until_mended() {
    let mut world = world();
    let collector = build(&mut world, Machine::Collector, YARD);
    let shines = |world: &GameWorld| !world.beams.light().is_empty();
    live(&mut world, 0.1);
    assert!(shines(&world), "утро");
    world.halt(collector);
    live(&mut world, 0.1);
    assert!(!shines(&world));
    hold(&mut world, Item::COAL, 5);
    assert!(!world.repair_held(collector), "углём не чинят");
    hold(&mut world, Item::SCRAP, 1);
    assert!(world.repair_held(collector));
    live(&mut world, 0.1);
    assert!(shines(&world));
    assert_eq!(world.buildings[collector].hp, 40.0);
    assert!(world.bag.slots[0].is_empty(), "хлам потрачен");
}

#[test]
fn some_places_do_not_suit() {
    let mut world = world();
    world.set_tile(YARD.x, YARD.y, Tile::WATER.0);
    assert_eq!(world.build(Machine::Mirror, YARD), Err(Denial::Wet));
    assert_eq!(world.build(Machine::LightBud, at(3, 0)), Err(Denial::Soil));
    world.set_tile(at(3, 1).x, at(3, 1).y, Tile::GRASS.0);
    build(&mut world, Machine::Mirror, at(3, -1));
    assert_eq!(
        world.build(Machine::LightBud, at(3, 0)),
        Err(Denial::Cramped)
    );
    assert_eq!(
        world.build(Machine::Scoreboard, at(3, 2)),
        Err(Denial::Cramped)
    );
    // За прилавком стоит котик, а котиков в ядре ещё нет.
    hold(&mut world, Item::STALL, 1);
    assert_eq!(world.build_held(at(8, 0)), Err(Denial::Unready));
    assert_eq!(world.bag.slots[0].count, 1);
}

/// Кольцо перекидывается на другую сторону щита, если там свободно.
#[test]
fn hoop_needs_room_on_the_side_it_turns_to() {
    let mut world = world();
    let hoop = build(&mut world, Machine::Hoop, YARD);
    let lamp = build(&mut world, Machine::SignalLamp, at(-1, -3));
    assert_eq!(world.turn(hoop), Err(Denial::Cramped));
    world.pick_up(lamp).unwrap();
    assert_eq!(world.turn(hoop), Ok(()));
    assert_eq!(world.beams.placed()[hoop].dir, 1);
}

/// Всё то же кнопками, за живые шаги игры: правая ставит и крутит, X забирает.
#[test]
fn keys_build_turn_and_take_once_per_press() {
    let mut world = world();
    hold(&mut world, Item::MIRROR, 1);
    let press = |world: &mut GameWorld, place, take| {
        // Котик стоит в воздухе рядом и за один шаг не успевает упасть.
        (world.hero.position, world.hero.velocity) = (middle(at(-2, 0)), Vec2::default());
        world.play(Input {
            hands: Hands {
                at: middle(YARD),
                dig: false,
                place,
            },
            take,
            ..Input::default()
        });
    };
    for _ in 0..30 {
        press(&mut world, true, false);
    }
    let mirror = world.building_at(YARD).expect("зеркало стоит");
    assert_eq!(world.beams.placed()[mirror].dir, 0);
    for turn in 1..=3 {
        press(&mut world, false, false);
        press(&mut world, true, false);
        press(&mut world, true, false);
        assert_eq!(world.beams.placed()[mirror].dir, turn);
    }
    press(&mut world, false, true);
    let taken = world.taken.map(|taken| taken.item);
    assert_eq!((taken, world.building_at(YARD)), (Some(Item::MIRROR), None));

    // Клавишу не отпустили — вторая постройка остаётся на месте. Издалека её не взять.
    let lamp = build(&mut world, Machine::SignalLamp, YARD);
    press(&mut world, false, true);
    assert_eq!(world.building_at(YARD), Some(lamp));
    press(&mut world, false, false);
    world.buildings[lamp].permanent = true;
    press(&mut world, false, true);
    assert_eq!(world.denied, Some(Denial::Permanent));
    world.buildings[lamp].permanent = false;
    world.hero.position = middle(at(-20, 0));
    let hands = Hands {
        at: middle(YARD),
        ..Hands::default()
    };
    for take in [false, true] {
        world.play(Input {
            hands,
            take,
            ..Input::default()
        });
    }
    assert_eq!((world.taken, world.building_at(YARD)), (None, Some(lamp)));
}
