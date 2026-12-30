//! Вещи на земле, которые ждут ушедшего хозяина (`NetLapse.hold`), и раздатчик с цветком. Проверки — из сценариев
//! `farm_lapse_owner` и `farm_gift` игры на Godot.
use super::*;
use mur_glitch_core::{beams::RED, body::cell_of, drops::Drop, world::Work};

const WAITS: &str = "Эта вещь — из хозяйства котика Мура: она ждёт его, взять её может только он.";
/// Горелка светит вправо, на раздатчик под сундуком, а он бросает туда, где стоит Пушок.
const BURNER: i32 = -2;
const DISPENSER: i32 = 1;

fn above(right: i32) -> Cell {
    Cell {
        y: FLOOR - 2,
        ..at(right)
    }
}

/// Мура поставила раздатчик под свой запертый сундук с яблоками и ушла. Пушок стоит у носика.
fn stall(with_flower: bool) -> GameWorld {
    let mut world = served();
    let chest = above(DISPENSER);
    build(&mut world, MURA, Machine::Burner, at(BURNER));
    build(&mut world, MURA, Machine::Dispenser, at(DISPENSER));
    build(&mut world, MURA, Machine::Chest, chest);
    at_chest(&mut world, MURA, chest, Command::HangSigns(Some(SECRET)));
    slots(&mut world, chest)[0] = Stack::new(Item::APPLE, 5);
    if with_flower {
        let reply = friends::press_e(&mut world, MURA, at(DISPENSER), Item::FLOWER);
        assert_eq!(reply, Some(Reply::Tied(true)));
        as_cat(&mut world, MURA, |world| world.hero.position.x -= 200.);
    }
    world.part(UIDS[MURA]);
    world
}

/// Луч гаснет и вспыхивает снова: раздатчик бросает вещь. Что за это время услышал Пушок.
fn flash(world: &mut GameWorld) -> Vec<String> {
    let mut told = Vec::new();
    for left in [0., 60.] {
        let burner = world.building_at(at(BURNER)).unwrap();
        let Work::Burner(flame) = &mut world.buildings[burner].work else {
            unreachable!()
        };
        (flame.color, flame.left) = (RED, left);
        told.extend(hear(world, 0, 1.));
    }
    told
}

/// Сколько яблок в рюкзаке у котика на этом месте.
fn picked(world: &mut GameWorld, who: usize) -> u32 {
    as_cat(world, who, |world| world.bag.count_of(Item::APPLE))
}

fn apples(world: &GameWorld) -> Vec<Drop> {
    let drops = world.drops.list.iter();
    let apples = drops.filter(|drop| drop.stack.item == Item::APPLE);
    apples.copied().collect()
}

#[test]
fn a_treat_thrown_without_the_owner_waits_for_her() {
    let mut world = stall(false);
    let told = [flash(&mut world), hear(&mut world, 0, 2.)].concat();
    let [apple] = apples(&world)[..] else {
        panic!("{:?}", world.drops.list)
    };
    assert_eq!((apple.kept_for, apple.keeps), (UIDS[MURA], true));
    let gap = apple.position.distance_to(world.hero.position);
    assert!(gap < 60. && apple.grounded && !apple.is_pulled(), "{gap}");
    assert!(world.is_kept(&apple), "на ней замочек");
    assert_eq!(told.iter().filter(|line| *line == WAITS).count(), 1);

    // Пока её не забрали, второй такой же раздатчик не бросит, а Пушку больше ничего не говорят.
    let told = [flash(&mut world), hear(&mut world, 0, 2.)].concat();
    assert!(!told.contains(&WAITS.into()), "{told:?}");
    assert_eq!(apples(&world).len(), 1);
    assert_eq!(slots(&mut world, above(DISPENSER))[0].count, 4);

    // В файле мира вещь помнит, кого ждёт.
    let file = encode(&world.save());
    let mut again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(apples(&again)[0].kept_for, UIDS[MURA]);
    assert!(!again.is_kept(&apples(&again)[0]), "дома замков нет");
    again.open_to_guests(Mode::Text);
    let pushok = again.join(guest(PUSHOK));
    again.pass_turn(pushok);
    assert!(again.is_kept(&apples(&again)[0]));
}

/// Хозяйка вернулась — вещь всё равно её: гость не должен стоять над ней и ждать.
#[test]
fn it_is_hers_when_she_is_back_too() {
    let mut world = stall(false);
    flash(&mut world);
    let mura = world.join(guest(MURA));
    live(&mut world, 1.);
    assert_eq!(apples(&world).len(), 1);
    assert_eq!(picked(&mut world, 0), 0);
    let spot = apples(&world)[0].position;
    as_cat(&mut world, mura, |world| {
        world.hero.teleport(spot.offset(0., -4.))
    });
    live(&mut world, 1.);
    assert!(apples(&world).is_empty());
    assert_eq!(picked(&mut world, mura), 1);
}

/// Кормушку гостя, поставленную под чужой раздатчик, яблоко не кормит, а хозяйкину — кормит.
#[test]
fn only_her_feeder_takes_it() {
    let mut world = stall(false);
    flash(&mut world);
    let (x, y) = cell_of(apples(&world)[0].rest());
    let spot = Cell { x, y };
    let fed = |world: &GameWorld| {
        let feeder = world.building_at(spot).and_then(|i| world.feeder(i));
        feeder.unwrap().stock.len()
    };
    let foreign = build(&mut world, 0, Machine::WormFeeder, spot);
    live(&mut world, 1.);
    assert_eq!((fed(&world), apples(&world).len()), (0, 1));
    as_cat(&mut world, 0, |world| world.pick_up(foreign).unwrap());
    let mura = world.join(guest(MURA));
    build(&mut world, mura, Machine::WormFeeder, spot);
    world.part(UIDS[MURA]);
    live(&mut world, 1.);
    assert_eq!((fed(&world), apples(&world).len()), (1, 0));
}

/// С цветком раздатчик дарит и без хозяйки. А чей раздатчик — неизвестно, чужое он не раздаёт и с цветком.
#[test]
fn a_flower_makes_it_a_gift_unless_the_dispenser_is_no_ones() {
    let mut world = stall(true);
    let told = [flash(&mut world), hear(&mut world, 0, 2.)].concat();
    assert_eq!(picked(&mut world, 0), 1);
    assert!(!told.contains(&WAITS.into()));

    let mut world = yard();
    let old = world.build(Machine::Dispenser, at(DISPENSER));
    old.unwrap();
    world.open_to_guests(Mode::Text);
    arrive(&mut world);
    build(&mut world, MURA, Machine::Burner, at(BURNER));
    let chest = above(DISPENSER);
    build(&mut world, MURA, Machine::Chest, chest);
    slots(&mut world, chest)[0] = Stack::new(Item::APPLE, 5);
    let tied = friends::press_e(&mut world, PUSHOK, at(DISPENSER), Item::FLOWER);
    assert_eq!(tied, Some(Reply::Tied(true)));
    at_chest(&mut world, MURA, chest, Command::HangSigns(Some(SECRET)));
    world.part(UIDS[MURA]);
    flash(&mut world);
    assert_eq!(apples(&world)[0].kept_for, UIDS[MURA]);
}

/// Рядом с печкой нет сундука: пирог ждёт хозяйку на земле. При ней он обычный.
#[test]
fn a_pie_without_a_chest_waits_too() {
    for is_here in [false, true] {
        let mut world = served();
        let oven = build(&mut world, MURA, Machine::Oven, at(-9));
        as_cat(&mut world, MURA, |world| world.hero.position.x -= 200.);
        let Work::Oven(oven) = &mut world.buildings[oven].work else {
            unreachable!()
        };
        let parts = oven.bake.parts(Biome::Meadow).into_iter();
        let parts = parts.map(|part| Stack::new(part.any[0], part.count));
        oven.stock = parts.collect();
        if !is_here {
            world.part(UIDS[MURA]);
        }
        live(&mut world, 8.);
        let [pie] = world.drops.list[..] else {
            panic!("{:?}", world.drops.list)
        };
        let owner = if is_here { 0 } else { UIDS[MURA] };
        assert_eq!((pie.kept_for, pie.keeps), (owner, !is_here));
    }
}
