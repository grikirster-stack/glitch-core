//! Канатка без Godot: то, до чего котик в комнатах examples/verify_cable.rs не доходит.
use mur_glitch_core::{
    catalog::{balance::CABLE_RANGE, Item, Machine, Tile},
    godot::Variant,
    hero::{Hurt, Keys},
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{save, station, Cabin, GameWorld, Input, Lift, Player, Reply, Snag, Tap, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Пол в небе: под ним и над ним пусто.
const FLOOR: i32 = 30;

fn cell(x: i32, y: i32) -> Cell {
    Cell { x, y }
}

/// Луг, над которым висит длинный каменный пол.
fn meadow() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    for x in 100..200 {
        for y in 2..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STONE.0);
    }
    stand(&mut world, 102);
    world
}

fn stand(world: &mut GameWorld, x: i32) {
    let feet = station(cell(x, FLOOR - 1));
    world.hero.position = feet.offset(0., -11.5);
    world.hero.velocity = Vec2::default();
    world.play(Input::default());
}

fn give(world: &mut GameWorld, slot: usize, item: Item, count: u32) {
    world.bag.slots[slot] = Stack::new(item, count);
}

/// Поставить опору лапой и вернуть, что вышло с канатом.
fn raise(world: &mut GameWorld, pylon: Cell) -> Option<Lift> {
    world.bag.selected = 0;
    give(world, 0, Item::PYLON, 1);
    stand(world, pylon.x + 2);
    press(world, pylon, |input| input.hands.place = true)
}

/// Нажать и отпустить. Ответ — первого шага.
fn press(world: &mut GameWorld, aim: Cell, change: impl Fn(&mut Input)) -> Option<Lift> {
    let at = station(aim).offset(0., -8.);
    let still = Input {
        hands: Hands {
            at,
            ..Hands::default()
        },
        ..Input::default()
    };
    let mut input = still;
    change(&mut input);
    world.play(still);
    world.play(input);
    let lift = world.lift;
    world.play(still);
    lift
}

fn use_at(world: &mut GameWorld, aim: Cell) -> Option<Lift> {
    press(world, aim, |input| input.touch = true)
}

fn hang(world: &mut GameWorld, aim: Cell) -> Option<Lift> {
    world.bag.selected = 2;
    give(world, 2, Item::GONDOLA, 1);
    press(world, aim, |input| input.hands.place = true)
}

fn run(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP) as i32 {
        world.play(Input::default());
    }
}

fn cabin(world: &GameWorld) -> &Cabin {
    &world.cable.cabins[0]
}

/// Две опоры на полу через десять клеток и гондола у первой.
fn line() -> (GameWorld, Cell, Cell) {
    let mut world = meadow();
    let (near, far) = (cell(110, FLOOR - 1), cell(120, FLOOR - 1));
    assert_eq!(raise(&mut world, far), Some(Lift::Loose(None)));
    give(&mut world, 1, Item::CABLE, 5);
    assert_eq!(raise(&mut world, near), Some(Lift::Roped(10, false)));
    assert_eq!(hang(&mut world, near), Some(Lift::Hung(false)));
    world.bag.selected = 9;
    (world, near, far)
}

/// Ящик заказа у дальней опоры ждёт угля, а лежит он в сундуке у ближней. Гондола берёт сколько
/// просили и привозит, а снятая по дороге высыпает груз.
#[test]
fn a_gondola_brings_what_was_ordered_at_the_other_end() {
    let (mut world, near, far) = line();
    world.build(Machine::Chest, cell(107, FLOOR - 1)).unwrap();
    let chest = world.building_at(cell(107, FLOOR - 1)).unwrap();
    world.buildings[chest].chest.as_mut().unwrap().slots[0] = Stack::new(Item::COAL, 40);
    assert!(!world.has_freight(near), "без заказов она катает котиков");
    stand(&mut world, 122);
    world.bag.selected = 3;
    give(&mut world, 3, Item::ORDER_BOX, 1);
    let place = |input: &mut Input| input.hands.place = true;
    let at = cell(123, FLOOR - 1);
    assert_eq!(press(&mut world, at, place), Some(Lift::Boxed));
    let boxed = world.building_at(at).unwrap();
    world.choose_order(boxed, 0, Item::COAL);
    assert!(world.has_freight(near));

    let coal = |world: &GameWorld, i: usize| world.buildings[i].count_of(Item::COAL);
    assert_eq!(use_at(&mut world, far), Some(Lift::Called));
    let cargo = world.cargo_brief(cabin(&world));
    assert_eq!(cargo.as_deref(), Some("уголь ×10"));
    run(&mut world, 4.);
    assert!(cabin(&world).stands_at(far));
    assert_eq!([coal(&world, chest), coal(&world, boxed)], [30, 10]);
    assert_eq!(cabin(&world).load(), 0);

    // Просят ещё два. Гондола съездила за ними, а на обратной дороге опору сняли.
    world.step_order(boxed, 0, true);
    stand(&mut world, 112);
    assert_eq!(use_at(&mut world, near), Some(Lift::Called));
    run(&mut world, 4.);
    assert_eq!(cabin(&world).load(), 2);
    let pylon = world.building_at(near).unwrap();
    world.pick_up(pylon).unwrap();
    assert!(world.cable.cabins.is_empty());
    let lies = |item| world.drops.list.iter().any(|drop| drop.stack == item);
    assert!(lies(Stack::new(Item::COAL, 2)) && lies(Stack::new(Item::GONDOLA, 1)));
}

#[test]
fn rider_goes_to_the_far_end_and_steps_out() {
    let (mut world, near, far) = line();
    assert_eq!(world.bag.count_of(Item::CABLE), 4);
    assert_eq!(use_at(&mut world, near), Some(Lift::Boarded));
    assert_eq!(world.hero.position, cabin(&world).seat());
    run(&mut world, 1.5);
    assert!(!cabin(&world).is_moving, "две секунды на раздумья");
    run(&mut world, 1.);
    assert!(cabin(&world).is_moving);
    assert_eq!(world.hero.position, cabin(&world).seat());
    assert_eq!(use_at(&mut world, near), Some(Lift::Moving));
    assert!(world.hero.ride.is_some(), "на ходу E не выпускает");
    run(&mut world, 2.);
    assert!(cabin(&world).stands_at(far));
    assert_eq!(use_at(&mut world, far), None);
    assert_eq!(world.hero.ride, None);
    assert_eq!(world.hero.hp, world.traits.max_hp);
    assert!((world.hero.position.x() - station(far).x()).abs() < 1.);
}

#[test]
fn key_at_the_pylon_seats_from_two_steps_away() {
    let (mut world, near, _) = line();
    stand(&mut world, near.x + 2);
    let away = cabin(&world).seat().distance_to(world.hero.position);
    assert!((30. ..40.).contains(&away), "до гондолы {away}");
    assert_eq!(use_at(&mut world, near), Some(Lift::Boarded));
}

#[test]
fn leap_leaves_the_moving_cabin() {
    let (mut world, near, _) = line();
    use_at(&mut world, near);
    run(&mut world, 3.);
    let leap = Input {
        keys: Keys {
            jump: true,
            ..Keys::default()
        },
        ..Input::default()
    };
    let before = world.hero.position;
    world.play(leap);
    assert!(world.hero.ride.is_none() && !world.hero.on_ground);
    assert!(world.hero.velocity.y() < -200.);
    world.play(leap);
    assert!(world.hero.position.y() < before.y());
    assert!(cabin(&world).is_moving, "гондола едет дальше без него");
}

#[test]
fn dead_rider_wakes_up_at_home() {
    let (mut world, near, _) = line();
    use_at(&mut world, near);
    assert!(world.hero.strike(1e6, Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
    assert!(world.hero.is_dead() && world.hero.ride.is_none());
    run(&mut world, 4.);
    assert!(!world.hero.is_dead());
    let home = world.hero.position.distance_to(world.spawn);
    assert!(home < 64., "до дома {home}");
}

#[test]
fn rope_reaches_sixty_four_cells_and_no_further() {
    let range = CABLE_RANGE as i32;
    for (gap, up, expected) in [
        (range, 0, Lift::Roped(range, false)),
        // Чуть дальше опору ещё видно, а канат до неё уже не достаёт.
        (range, 1, Lift::Loose(Some(Snag::Far))),
        (range + 1, 0, Lift::Loose(None)),
    ] {
        let mut world = meadow();
        raise(&mut world, cell(110, FLOOR - 1));
        give(&mut world, 1, Item::CABLE, 1);
        let far = cell(110 + gap, FLOOR - 1 - up);
        assert_eq!(raise(&mut world, far), Some(expected));
    }
}

#[test]
fn wall_under_the_rope_stops_it() {
    let mut world = meadow();
    raise(&mut world, cell(110, FLOOR - 1));
    for y in FLOOR - 2..FLOOR {
        world.set_tile(115, y, Tile::STONE.0);
    }
    give(&mut world, 1, Item::CABLE, 1);
    let blocked = Lift::Loose(Some(Snag::Blocked));
    assert_eq!(raise(&mut world, cell(120, FLOOR - 1)), Some(blocked));
    assert_eq!(world.bag.count_of(Item::CABLE), 1, "трос цел");
}

#[test]
fn mast_needs_three_free_cells() {
    let mut world = meadow();
    world.set_tile(110, FLOOR - 3, Tile::STONE.0);
    assert_eq!(raise(&mut world, cell(110, FLOOR - 1)), None);
    assert!(world.building_at(cell(110, FLOOR - 1)).is_none());
}

#[test]
fn far_pylon_takes_no_gondola() {
    let (mut world, near, _) = line();
    // Мачта опоры видна рядом с лапой, а до самой опоры не дотянуться.
    stand(&mut world, near.x - 6);
    let aim = cell(near.x - 1, FLOOR - 3);
    world.hero.position = world.hero.position.offset(0., -48.);
    assert_eq!(hang(&mut world, aim), Some(Lift::Far));
}

#[test]
fn pylon_gives_back_ropes_and_the_gondola() {
    let (mut world, near, _) = line();
    let i = world.building_at(near).unwrap();
    world.pick_up(i).unwrap();
    assert!(world.cable.cabins.is_empty() && world.cable.ropes().count() == 0);
    let fallen: Vec<_> = world
        .drops
        .list
        .iter()
        .map(|drop| drop.stack.item)
        .collect();
    assert_eq!(fallen, [Item::CABLE, Item::GONDOLA]);
    assert!(world.drops.list.iter().all(|drop| drop.keeps));
}

#[test]
fn cabin_goes_back_to_the_bag() {
    let (mut world, near, _) = line();
    let middle = cell(near.x, near.y - 1);
    press(&mut world, middle, |input| input.take = true);
    assert!(world.cable.cabins.is_empty());
    assert_eq!(world.bag.count_of(Item::GONDOLA), 1);
    assert_eq!(world.cable.ropes().count(), 1, "канат на месте");
}

#[test]
fn finger_on_the_cabin_is_the_key() {
    let (mut world, near, far) = line();
    let at = cabin(&world).seat();
    stand(&mut world, near.x);
    assert_eq!(world.tap(at, true), Some(Tap::Use));
    // С гондолой в лапе правая кнопка по опоре вешает её, а не зовёт.
    let pylon = station(far).offset(0., -8.);
    stand(&mut world, far.x + 1);
    assert_eq!(world.tap(pylon, true), Some(Tap::Use));
    give(&mut world, 9, Item::GONDOLA, 1);
    assert_eq!(
        (world.tap(pylon, true), world.tap(pylon, false)),
        (None, Some(Tap::Use))
    );
    world.hero.ride = Some(1);
    assert_eq!(world.tap(at, true), None, "в гондоле лапы заняты");
}

#[test]
fn line_survives_the_file() {
    let (mut world, near, _) = line();
    use_at(&mut world, near);
    run(&mut world, 3.);
    let LegacySave { data } = save::decode(&save::encode(&world.save())).unwrap();
    let cable = data.get("world").and_then(|world| world.get("cable"));
    let records = cable.unwrap().get("rj");
    assert!(records.is_some(), "рекорды ждут лыжников");
    let copy = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(copy.cable, world.cable);
    assert!(copy.cable.cabins[0].is_moving && copy.hero.ride.is_none());
}

#[test]
fn cargo_stays_in_the_cabin() {
    let (world, near, _) = line();
    let mut tree = world.save();
    let cable = tree
        .get_mut("world")
        .and_then(|world| world.get_mut("cable"));
    let Some(Variant::Array(cabins)) = cable.unwrap().get_mut("c") else {
        panic!("гондолы в файле");
    };
    let Variant::Array(row) = &mut cabins[0] else {
        panic!("гондола — строка");
    };
    // Уголь, вещь новее этой игры и больше, чем влезает.
    let coal = i64::from(Item::COAL.0);
    let cargo = [coal, 20, 0, 60_000, 5, 0, coal, 90, 7];
    row[10] = cargo.into_iter().collect();
    let mut world = GameWorld::open(LegacySave { data: tree }, PLAYER).unwrap();
    assert_eq!(cabin(&world).load(), 24);
    let i = world.building_at(near).unwrap();
    world.pick_up(i).unwrap();
    let coal = world
        .drops
        .list
        .iter()
        .filter(|drop| drop.stack.item == Item::COAL);
    assert_eq!(coal.map(|drop| drop.stack.count).sum::<u32>(), 24);
}

#[test]
fn city_line_runs_by_itself() {
    let mut world = GameWorld::new(31337, Biome::City, PLAYER);
    let start = cabin(&world).floor();
    let is_moving = |world: &GameWorld| cabin(world).is_moving;
    run(&mut world, 4.);
    assert!(world.is_automatic(cabin(&world)) && is_moving(&world));
    let cable = world.land.city.as_ref().unwrap().cable.as_ref().unwrap();
    let (lever, ends) = (
        cable.lever,
        (cable.pylons[0], *cable.pylons.last().unwrap()),
    );
    run(&mut world, 60.);
    assert_ne!(cabin(&world).floor(), start);
    // Рычаг погасил луч: доехала и стоит.
    let i = world.building_at(lever).unwrap();
    assert_eq!(world.buildings[i].kind, Machine::Lever);
    world.hero.position = station(lever).offset(20., -12.);
    let reply = press(&mut world, lever, |input| input.touch = true);
    assert_eq!((reply, world.reply), (None, None::<Reply>));
    run(&mut world, 60.);
    let cabin = cabin(&world);
    assert!(!cabin.is_moving && !world.is_automatic(cabin));
    assert!(cabin.stands_at(ends.0) || cabin.stands_at(ends.1));
}
