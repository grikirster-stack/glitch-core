//! Динамит глазами игрока: фитиль, что взрыв берёт и что обходит, цепочка, волна. Покадрово его сверяет
//! examples/verify_blast.rs.
use mur_glitch_core::{
    beams::{GREEN, RED},
    body::center,
    catalog::{balance::DYNAMITE_FUSE, Item, Machine, Tile},
    hero::Hurt,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{Denial, GameWorld, Haven, Input, Mood, Omen, Plant, Player, Reply, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Середина каменного куба в стороне от лагеря и домов.
const HERE: Cell = Cell { x: 450, y: 25 };
const HALF: i32 = 12;

fn at(right: i32, down: i32) -> Cell {
    Cell {
        x: HERE.x + right,
        y: HERE.y + down,
    }
}

fn set(world: &mut GameWorld, Cell { x, y }: Cell, tile: Tile) {
    world.set_tile(x, y, tile.0);
}

fn tile(world: &GameWorld, Cell { x, y }: Cell) -> Tile {
    Tile(world.cells.tile(x, y))
}

/// Небесный куб: нижняя половина каменная, верхняя пустая. Котик далеко.
fn quarry() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for right in -HALF..=HALF {
        for down in -HALF..=HALF {
            let ground = if down > 0 { Tile::STONE } else { Tile::AIR };
            set(&mut world, at(right, down), ground);
        }
        set(&mut world, at(right, HALF + 1), Tile::STEEL);
    }
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    world
}

fn charge(world: &mut GameWorld, cell: Cell) -> usize {
    world.build(Machine::Dynamite, cell).unwrap();
    world.building_at(cell).unwrap()
}

fn fuse(world: &GameWorld, cell: Cell) -> f64 {
    let i = world.building_at(cell).expect("заряд на месте");
    world.charge_at(i).unwrap().fuse
}

/// Котик у клетки нажимает E.
fn press(world: &mut GameWorld, cell: Cell) -> Option<Reply> {
    let Cell { x, y } = cell;
    world.hero.teleport(center((x - 1, y)));
    world.touch(cell, false);
    world.touch(cell, true)
}

/// Прожить столько секунд. Возвращает клетки взрывов по порядку и сколько их было за один шаг.
fn live(world: &mut GameWorld, seconds: f64) -> (Vec<Cell>, usize) {
    let (mut bangs, mut most) = (Vec::new(), 0);
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
        let before = bangs.len();
        bangs.extend(world.omens.iter().filter_map(|omen| match omen {
            Omen::Blast { cell, .. } => Some(*cell),
            _ => None,
        }));
        most = most.max(bangs.len() - before);
    }
    (bangs, most)
}

fn reopen(world: &GameWorld) -> GameWorld {
    GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap()
}

#[test]
fn a_blast_takes_soft_rock_and_spares_what_was_built() {
    let mut world = quarry();
    let deep = at(0, 5);
    set(&mut world, deep, Tile::AIR);
    set(&mut world, at(1, 5), Tile::STEEL);
    set(&mut world, at(-2, 5), Tile::AIR);
    world.build(Machine::Chest, at(-2, 5)).unwrap();
    charge(&mut world, deep);
    assert_eq!(press(&mut world, deep), Some(Reply::Fused(deep)));
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    assert_eq!(live(&mut world, 2.9), (vec![], 0));
    assert_eq!(live(&mut world, 0.2), (vec![deep], 1));
    assert!(world.building_at(deep).is_none(), "заряд потрачен");

    // Круг в 37 клеток, из них сталь, сундук и камень под ним остались.
    let around = (-4..=4).flat_map(|right| (1..=9).map(move |down| (right, down)));
    let open = around.filter(|&(right, down)| tile(&world, at(right, down)) == Tile::AIR);
    assert_eq!(open.count(), 37 - 2);
    assert_eq!(tile(&world, at(1, 5)), Tile::STEEL);
    assert_eq!(tile(&world, at(-2, 6)), Tile::STONE);
    assert!(world.building_at(at(-2, 5)).is_some());
    // Камня выбито 33 клетки, вещь падает с каждой третьей.
    let stones = world
        .drops
        .list
        .iter()
        .filter(|drop| drop.stack.item == Item::STONE);
    assert_eq!(stones.map(|drop| drop.stack.count).sum::<u32>(), 11);
}

#[test]
fn plants_and_graves_keep_their_ground() {
    let mut world = quarry();
    let (bush, grave) = (at(2, 1), at(-2, 0));
    set(&mut world, bush, Tile::GRASS);
    world.bag.selected = 0;
    world.bag.slots[0] = Stack::new(Item::SEED_BUSH, 1);
    world.sow_held(at(2, 0)).unwrap();
    // Котик прилёг слева от будущего взрыва, там и его могилка.
    world.hero.teleport(center((grave.x, grave.y)));
    assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Shadow));
    live(&mut world, 4.0);
    assert_eq!(world.graves.last().map(|grave| grave.cell), Some(grave));

    charge(&mut world, at(0, 0));
    press(&mut world, at(0, 0));
    assert_eq!(live(&mut world, 3.1).0, [at(0, 0)]);
    assert_eq!(tile(&world, bush), Tile::GRASS);
    assert_eq!(tile(&world, at(-2, 1)), Tile::STONE);
    assert_eq!(tile(&world, at(1, 1)), Tile::AIR);
    let grows = |plant: &Plant| plant.ground == bush && plant.alive;
    assert!(world.plants.iter().any(grows));
}

#[test]
fn a_fuse_can_be_put_out_and_a_burning_charge_stays() {
    let mut world = quarry();
    let i = charge(&mut world, at(0, 0));
    assert!(world.can_take(i));
    assert_eq!(press(&mut world, at(0, 0)), Some(Reply::Fused(at(0, 0))));
    assert_eq!(world.pick_up(i), Err(Denial::Fused));

    // Клавишу держат: только что зажжённый фитиль она не тушит, а заряд не разбирает.
    let hold = Input {
        hands: Hands {
            at: center((HERE.x, HERE.y)),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    };
    for _ in 0..90 {
        world.play(hold);
    }
    let left = fuse(&world, at(0, 0));
    assert!((left - (DYNAMITE_FUSE - 1.5)).abs() < 0.01, "{left}");

    assert_eq!(press(&mut world, at(0, 0)), Some(Reply::Snuffed(at(0, 0))));
    assert_eq!(live(&mut world, 5.0), (vec![], 0));
    assert_eq!(world.pick_up(i).unwrap().item, Item::DYNAMITE);
}

/// Луч поджигает, когда зажигается: потушенный под тем же лучом фитиль сам не загорится.
#[test]
fn a_beam_lights_the_fuse_once() {
    let mut world = quarry();
    world.build(Machine::Burner, at(-6, 0)).unwrap();
    let burner = world.building_at(at(-6, 0)).unwrap();
    let shine = |world: &mut GameWorld, color: u8| {
        let Work::Burner(burner) = &mut world.buildings[burner].work else {
            panic!("это горелка")
        };
        (burner.color, burner.left) = (color, 60.0);
    };
    shine(&mut world, RED);
    charge(&mut world, at(0, 0));
    live(&mut world, 0.5);
    let left = fuse(&world, at(0, 0));
    assert!((2.4..2.8).contains(&left), "{left}");

    assert_eq!(press(&mut world, at(0, 0)), Some(Reply::Snuffed(at(0, 0))));
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    assert_eq!(live(&mut world, 4.0), (vec![], 0));
    // После загрузки луч тот же, и взрыва тоже нет.
    let mut again = reopen(&world);
    again.hero.teleport(Vec2::new(9000.0, 40.0));
    assert_eq!(live(&mut again, 5.0), (vec![], 0));
    assert_eq!(fuse(&again, at(0, 0)), 0.0);

    // Луч погас и зажёгся снова.
    shine(&mut world, 0);
    live(&mut world, 0.5);
    shine(&mut world, GREEN);
    assert_eq!(live(&mut world, 4.0).0, [at(0, 0)]);
}

#[test]
fn a_row_goes_off_one_by_one() {
    let mut world = quarry();
    let row: Vec<Cell> = (0..4).map(|k| at(k * 3 - 5, 0)).collect();
    for &cell in &row {
        charge(&mut world, cell);
    }
    press(&mut world, row[0]);
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    assert_eq!(live(&mut world, 3.1).0, [row[0]]);
    // Сосед в круге догорает за 0,4 с.
    assert!(fuse(&world, row[1]) < 0.4 && fuse(&world, row[2]) == 0.0);
    assert_eq!(live(&mut world, 1.4), (row[1..].to_vec(), 1));

    // Куча хлопает не вся разом: за шаг — не больше двух.
    for right in 0..5 {
        charge(&mut world, at(right, -8));
    }
    press(&mut world, at(0, -8));
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    let (bangs, most) = live(&mut world, 4.5);
    assert_eq!((bangs.len(), most), (5, 2));
}

/// Котика у заряда подбрасывает, а падает он потом мягко. Здоровья взрыв не отнимает.
#[test]
fn the_wave_throws_the_cat_and_puts_it_down_softly() {
    let mut world = quarry();
    for right in -HALF..=HALF {
        for down in 1..=HALF {
            set(&mut world, at(right, down), Tile::STEEL);
        }
    }
    charge(&mut world, at(0, 0));
    press(&mut world, at(0, 0));
    live(&mut world, 1.0);
    let full = world.hero.hp;
    let (mut tossed, mut top) = (0, f64::MAX);
    for _ in 0..200 {
        world.play(Input::default());
        tossed += usize::from(world.hero.feats.tossed);
        top = top.min(world.hero.position.y());
    }
    let floor = f64::from(at(0, 1).y * 16) - 11.0;
    assert_eq!(tossed, 1);
    assert!(floor - top > 16.0, "взлетел на {}", floor - top);
    assert!(
        world.hero.position.x() < center((HERE.x - 1, HERE.y)).x() - 10.0,
        "и прочь от взрыва"
    );
    assert_eq!(world.hero.hp, full);

    // Упасть с десяти клеток сразу после взрыва не больно, а потом — как всегда.
    let fall = |world: &mut GameWorld| {
        world.hero.hp = full;
        world.hero.teleport(center((HERE.x - 3, HERE.y - 10)));
        let mut soft = None;
        for _ in 0..90 {
            world.play(Input::default());
            soft = soft.or(world.hero.feats.cushioned);
        }
        (world.hero.hp < full, soft)
    };
    assert_eq!(fall(&mut world), (false, Some(10)));
    live(&mut world, 6.0);
    assert_eq!(fall(&mut world), (true, None));
}

#[test]
fn shades_run_from_the_thunder() {
    let mut world = quarry();
    (world.clock.day, world.clock.time) = (1, 0.7);
    charge(&mut world, at(0, 0));
    press(&mut world, at(0, 0));
    world.hero.teleport(Vec2::new(9000.0, 40.0));
    live(&mut world, 0.9);
    // Через две секунды, перед самым взрывом, рядом выйдет тень.
    world.beckon(at(5, 0), Shadow::Echo);
    live(&mut world, 2.05);
    let runs = |world: &GameWorld| {
        let shades = world.phantoms.iter();
        shades.filter(|shade| shade.mood == Mood::Flee).count()
    };
    assert_eq!((world.phantoms.len(), runs(&world)), (1, 0));
    live(&mut world, 0.2);
    assert_eq!(runs(&world), 1);
}

#[test]
fn homes_and_the_big_tree_are_safe() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    let camp = world.land.camp;
    let near = |world: &GameWorld, cell: Cell, haven: Haven| {
        let tries = (-20..=20).map(|right| Cell {
            x: cell.x + right,
            y: cell.y,
        });
        let mut tries =
            tries.filter(|&c| tile(world, c) == Tile::AIR && world.building_at(c).is_none());
        tries.find(|&c| {
            let mut copy = GameWorld::from_snapshot(&world.snapshot()).unwrap();
            copy.build(Machine::Dynamite, c) == Err(Denial::Blast(haven))
        })
    };
    assert!(near(&world, camp, Haven::Tree).is_some());
    let house = world.land.protected[0];
    let porch = Cell {
        x: house.x - 2,
        y: house.y - 2,
    };
    assert!(near(&world, porch, Haven::Homes).is_some());

    // В мастерской взрывать можно везде, и из ямы ничего не падает.
    world = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 1);
    let spot = Cell {
        x: camp.x + 6,
        y: camp.y - 30,
    };
    set(
        &mut world,
        Cell {
            y: spot.y + 1,
            ..spot
        },
        Tile::STONE,
    );
    charge(&mut world, spot);
    assert_eq!(press(&mut world, spot), Some(Reply::Fused(spot)));
    let lying = world.drops.list.len();
    assert_eq!(live(&mut world, 3.1).0, [spot]);
    assert_eq!(
        tile(
            &world,
            Cell {
                y: spot.y + 1,
                ..spot
            }
        ),
        Tile::AIR
    );
    assert_eq!(world.drops.list.len(), lying);
}

#[test]
fn a_burning_fuse_survives_the_file() {
    let mut world = quarry();
    charge(&mut world, at(0, 0));
    press(&mut world, at(0, 0));
    live(&mut world, 1.0);
    let left = fuse(&world, at(0, 0));
    let mut again = reopen(&world);
    assert_eq!(fuse(&again, at(0, 0)), left);
    again.hero.teleport(Vec2::new(9000.0, 40.0));
    assert_eq!(live(&mut again, left + 0.1).0, [at(0, 0)]);
}

#[test]
fn a_held_charge_is_placed_and_hisses() {
    let mut world = quarry();
    world.bag.selected = 0;
    world.bag.slots[0] = Stack::new(Item::DYNAMITE, 2);
    world.build_held(at(0, 0)).unwrap();
    assert_eq!(world.bag.slots[0].count, 1);
    press(&mut world, at(0, 0));
    let mut heard = [0; 2];
    for _ in 0..190 {
        world.play(Input::default());
        for cue in &world.ear.cues {
            heard[0] += usize::from(cue.sound == Sound::Fuse);
            heard[1] += usize::from(cue.sound == Sound::Blast);
        }
    }
    assert_eq!(heard, [7, 1], "шипит раз в 0,45 с, потом грохот");
}
