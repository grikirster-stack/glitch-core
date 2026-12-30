//! Свой пруд бережёт тот, кто его оживил (`NetLapse.pond_locked`, docs/workers.md § 4). Проверки — из сценария
//! `pond_owner` игры на Godot.
use super::*;
use friends::{press_e, share};
use mur_glitch_core::{
    paws::{Event, Hands, Refusal},
    world::{
        work::{Cast, Why},
        Input, Water,
    },
};

const SHUT: &str = "Пруд котика Мура доступен только хозяину и его друзьям.";
/// Пруд шесть на две клетки, а справа от него удочка.
const LEFT: i32 = 6;
const WIDE: i32 = 6;
const ROD: i32 = LEFT + WIDE;

fn water(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR,
    }
}

/// Вырыть пруд с земляными берегами. Рыбы в нём нет.
fn dig(world: &mut GameWorld) {
    for x in LEFT - 1..=LEFT + WIDE {
        for deep in 0..3 {
            let is_wet = (LEFT..LEFT + WIDE).contains(&x) && deep < 2;
            let tile = if is_wet { Tile::WATER } else { Tile::DIRT };
            let Cell { x, y } = water(x);
            world.set_tile(x, y + deep, tile.0);
        }
    }
}

fn pond(world: &mut GameWorld) -> &mut Water {
    let mut waters = world.waters.list.iter_mut();
    waters.find(|water| water.lake.is_none()).expect("пруд")
}

/// Котик встал у правого края пруда и одно нажатие работает лапами. Остальные ждут. Что ему сказали и отказали ли лапам.
fn paws(world: &mut GameWorld, who: usize, item: Item, cell: Cell, place: bool) -> Vec<String> {
    as_cat(world, who, |world| {
        let spot = Vec2::new(center((HOME + ROD, 0)).x(), f64::from(FLOOR * 16 - 11));
        world.hero.teleport(spot);
        world.bag.slots[world.bag.selected] = Stack::new(item, 5);
    });
    let mut said = Vec::new();
    for is_down in [false, true] {
        let mut inputs = vec![Input::default(); world.players()];
        inputs[who].hands = Hands {
            at: center((cell.x, cell.y)),
            dig: is_down && !place,
            place: is_down && place,
        };
        // Клетку копают не за один шаг.
        let steps = if is_down && !place { 240 } else { 1 };
        for _ in 0..steps {
            world.play_turn(&inputs);
            as_cat(world, who, |world| {
                said.extend(world.said.clone());
                for event in &world.paws.events {
                    if let Event::Refused {
                        cell: (x, y),
                        why: Refusal::Pond,
                    } = *event
                    {
                        said.push(world.foreign_pond_words(Cell { x, y }));
                    }
                }
            });
        }
    }
    said
}

fn tile(world: &GameWorld, cell: Cell) -> Tile {
    Tile(world.cells.tile(cell.x, cell.y))
}

/// Мура оживила пруд, а у берега стоит удочка Пушка.
fn revived() -> (GameWorld, usize) {
    let mut world = served();
    dig(&mut world);
    let fry = Item::BUCKET_FISH;
    let said = paws(&mut world, MURA, fry, water(LEFT + 4), true);
    assert!(said.concat().contains("Рыбка выпущена"), "{said:?}");
    assert_eq!(pond(&mut world).owner, Some(UIDS[MURA]));
    pond(&mut world).fish = 5.;
    let rod = build(&mut world, PUSHOK, Machine::Rod, at(ROD));
    live(&mut world, 2.5);
    (world, rod)
}

/// Нажать E у удочки. Что услышал котик.
fn touch(world: &mut GameWorld, who: usize) -> Vec<String> {
    press_e(world, who, at(ROD), Item::NONE);
    said(world, who)
}

fn cast(world: &GameWorld, rod: usize) -> Cast {
    world.rod(rod).unwrap().cast
}

/// Хозяин — тот, кто выпустил малька в пустой пруд. Мальки в живой пруд хозяина не меняют.
#[test]
fn whoever_brings_a_pond_to_life_owns_it() {
    let (mut world, _) = revived();
    pond(&mut world).fish = 3.;
    paws(&mut world, PUSHOK, Item::BUCKET_FISH, water(LEFT + 4), true);
    assert_eq!(pond(&mut world).owner, Some(UIDS[MURA]));
    assert!(pond(&mut world).fish >= 4.);

    let file = encode(&world.save());
    let mut again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(pond(&mut again).owner, Some(UIDS[MURA]));

    // Дома, когда котик один, хозяев у прудов нет.
    let mut home = yard();
    dig(&mut home);
    paws(&mut home, 0, Item::BUCKET_FISH, water(LEFT + 4), true);
    assert_eq!(pond(&mut home).owner, None);
}

/// Гость не ловит, не черпает, не засыпает и не роет берег — ни без хозяйки, ни при ней.
#[test]
fn a_guest_does_not_touch_a_foreign_pond() {
    let (mut world, rod) = revived();
    let (edge, bank) = (water(LEFT + WIDE - 1), water(LEFT + WIDE));
    for is_here in [true, false] {
        if !is_here {
            world.part(UIDS[MURA]);
        }
        let who = world.seat_of(UIDS[PUSHOK]).unwrap();
        assert_eq!(touch(&mut world, who), [SHUT], "при хозяйке: {is_here}");
        assert_eq!(cast(&world, rod), Cast::Idle);
        for (item, cell, place) in [
            (Item::BUCKET, edge, true),
            (Item::FLASK, edge, true),
            (Item::STONE, edge, true),
            (Item::NONE, bank, false),
        ] {
            let before = tile(&world, cell);
            let said = paws(&mut world, who, item, cell, place);
            assert!(said.contains(&SHUT.into()), "{item:?}: {said:?}");
            assert_eq!(tile(&world, cell), before, "{item:?}");
        }
        assert_eq!(pond(&mut world).cells, 12);
    }

    // Стала другом — и ведро черпает, и берег копается.
    let mura = world.join(guest(MURA));
    share(&mut world, mura, PUSHOK, true).unwrap();
    assert!(!paws(&mut world, 0, Item::BUCKET, edge, true).contains(&SHUT.into()));
    assert!(!paws(&mut world, 0, Item::NONE, bank, false).contains(&SHUT.into()));
    assert_ne!(tile(&world, bank), Tile::DIRT);
}

/// Друг хозяйства ловит, а перестала делить — уже нет, даже если поплавок нырнул.
#[test]
fn a_friend_fishes_until_she_changes_her_mind() {
    let (mut world, rod) = revived();
    share(&mut world, MURA, PUSHOK, true).unwrap();
    touch(&mut world, PUSHOK);
    assert!(matches!(cast(&world, rod), Cast::Waits(_)));
    share(&mut world, MURA, PUSHOK, false).unwrap();
    let mut waited = 0.;
    while !matches!(cast(&world, rod), Cast::Bites(_)) {
        assert!(cast(&world, rod) != Cast::Idle && waited < 60., "не клюёт");
        live(&mut world, 0.05);
        waited += 0.05;
    }
    let fish = pond(&mut world).count();
    assert_eq!(touch(&mut world, PUSHOK), [SHUT]);
    assert_eq!(
        (cast(&world, rod), pond(&mut world).count()),
        (Cast::Idle, fish)
    );
}

/// Рыбак чужой удочки у пруда ждёт, а удочка самой хозяйки ловит и без неё.
#[test]
fn her_rod_works_without_her_and_a_foreign_one_waits() {
    let (mut world, rod) = revived();
    build(&mut world, PUSHOK, Machine::Pail, at(ROD + 2));
    let why = as_cat(&mut world, PUSHOK, |world| {
        let (place, words) = world.hire(world.hero.position);
        assert_eq!(place, Some(rod), "{words}");
        rod
    });
    live(&mut world, 3.);
    assert_eq!(world.workplace(why).unwrap().why, Some(Why::Locked));

    let mut world = served();
    dig(&mut world);
    paws(&mut world, MURA, Item::BUCKET_FISH, water(LEFT + 4), true);
    let rod = build(&mut world, MURA, Machine::Rod, at(ROD));
    build(&mut world, MURA, Machine::Pail, at(ROD + 2));
    as_cat(&mut world, MURA, |world| {
        world.hire(world.hero.position).0.unwrap()
    });
    pond(&mut world).fish = 5.;
    world.part(UIDS[MURA]);
    live(&mut world, 3.);
    assert_ne!(world.workplace(rod).unwrap().why, Some(Why::Locked));
}

/// Сто дней хозяйки нет — пруд общий.
#[test]
fn a_pond_of_a_lapsed_farm_is_everyones() {
    let (mut world, rod) = revived();
    world.unix = 1_900_000_000;
    world.part(UIDS[MURA]);
    world.unix += 101 * 86_400;
    world.sweep_farms();
    assert_eq!(pond(&mut world).owner, None);
    let said = touch(&mut world, 0);
    assert!(!said.contains(&SHUT.into()), "{said:?}");
    assert!(matches!(cast(&world, rod), Cast::Waits(_)));
}

/// В своей игре с друзьями пруд тоже бережёт хозяин, и сам хозяин мира — тоже хозяин.
#[test]
fn at_home_with_friends_a_pond_is_kept_too() {
    let mut world = yard();
    world.open_to_friends(Mode::Text);
    world.join(guest(PUSHOK));
    dig(&mut world);
    paws(&mut world, 0, Item::BUCKET_FISH, water(LEFT + 4), true);
    assert_eq!(pond(&mut world).owner, Some(0));
    let edge = water(LEFT + WIDE - 1);
    let said = paws(&mut world, PUSHOK, Item::BUCKET, edge, true);
    assert!(
        said.concat().contains("доступен только хозяину"),
        "{said:?}"
    );
    let said = paws(&mut world, 0, Item::BUCKET, edge, true);
    assert!(
        !said.concat().contains("доступен только хозяину"),
        "{said:?}"
    );
}

/// Удочку забросил гость, а хозяин мира далеко: леска цела. И чужой поплавок не вытянуть.
#[test]
fn the_float_watches_the_cat_who_cast_it() {
    let (mut world, rod) = revived();
    share(&mut world, MURA, PUSHOK, true).unwrap();
    as_cat(&mut world, MURA, |world| world.hero.position.x -= 16. * 30.);
    touch(&mut world, PUSHOK);
    live(&mut world, 0.5);
    assert!(matches!(cast(&world, rod), Cast::Waits(_) | Cast::Bites(_)));
    let busy = "Удочка занята: рыбачит другой котик.";
    assert_eq!(touch(&mut world, MURA), [busy]);
    as_cat(&mut world, PUSHOK, |world| {
        world.hero.position.x -= 16. * 30.
    });
    live(&mut world, 0.1);
    assert_eq!(cast(&world, rod), Cast::Idle, "ушёл — леска смотана");
}
