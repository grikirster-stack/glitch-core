//! Следы и искры: сколько живут, откуда берутся и какого цвета. Полная сверка с Godot —
//! examples/verify_sparks.rs.
use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    catalog::{Machine, Rgba, Tile},
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    sparks::Sparks,
    terrain::Biome,
    world::{GameWorld, Input, Player, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Клетка в небе, вокруг которой всё и происходит, и кадр вокруг неё.
const SPOT: Cell = Cell { x: 100, y: 10 };
const VIEW: Rect = Rect::new(1300.0, 0.0, 640.0, 360.0);

fn middle(Cell { x, y }: Cell) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8))
}

/// Что нарисовано поверх мира.
fn drawn(sparks: &Sparks, world: &GameWorld) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    sparks.draw(&mut canvas, world, VIEW);
    canvas.list
}

fn wait(sparks: &mut Sparks, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        sparks.advance(STEP);
    }
}

fn crumbs(list: &[Draw]) -> Vec<Rgba> {
    let color = |draw: &Draw| match draw {
        Draw::Rect(_, color) => Some(color.alpha(1.0)),
        _ => None,
    };
    list.iter().filter_map(color).collect()
}

#[test]
fn steam_goes_until_the_shadow_comes_out() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    let mut sparks = Sparks::new(1);
    world.beckon(SPOT, Shadow::Echo);
    sparks.step(&world, VIEW, &[]);
    let puffs = |sparks: &Sparks| drawn(sparks, &world).len();
    assert_eq!(puffs(&sparks), 1);
    wait(&mut sparks, 1.5);
    let thick = puffs(&sparks);
    assert!((15..=20).contains(&thick), "{thick} клубов");
    let rises = |draw: &Draw| match draw {
        Draw::Circle { center, .. } => center.y < middle(SPOT).y + 2.0,
        _ => false,
    };
    assert!(drawn(&sparks, &world).iter().all(rises));
    wait(&mut sparks, 2.0);
    assert_eq!(puffs(&sparks), 0);
}

#[test]
fn dusk_smokes_only_the_open_vents_in_view() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    let grated = Cell { x: 104, ..SPOT };
    world.land.vents = vec![SPOT, grated, Cell { x: 300, ..SPOT }];
    world.set_tile(grated.x, grated.y, Tile::VENT_GRATE.0);
    let mut sparks = Sparks::new(1);
    let mut puffs = |time: f64| {
        world.clock.time = time;
        for _ in 0..(1.0 / STEP) as usize {
            sparks.step(&world, VIEW, &[]);
        }
        let smoke = |draw: &&Draw| matches!(draw, Draw::Circle { .. });
        drawn(&sparks, &world).iter().filter(smoke).count()
    };
    assert_eq!(puffs(0.4), 0, "днём они не курятся");
    assert_eq!(puffs(0.62), 2, "одна вентиляция, клуб раз в полсекунды");
    // Сами решётки видно всегда: две в кадре, по пять прямоугольников и три прутка.
    assert_eq!(puffs(0.4), 0);
    assert_eq!(drawn(&sparks, &world).len(), 2 * 8);
}

#[test]
fn crumbs_have_the_colour_of_what_was_broken() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    let mut sparks = Sparks::new(1);
    for x in SPOT.x - 2..=SPOT.x + 2 {
        world.set_tile(x, SPOT.y + 2, Tile::STEEL.0);
    }
    world.set_tile(SPOT.x + 1, SPOT.y + 1, Tile::SAND.0);
    world.hero.position = middle(SPOT);
    let hands = Hands {
        at: middle(Cell {
            x: SPOT.x + 1,
            y: SPOT.y + 1,
        }),
        dig: true,
        place: false,
    };
    let dig = Input {
        hands,
        ..Input::default()
    };
    while world.cells.tile(SPOT.x + 1, SPOT.y + 1) != Tile::AIR.0 {
        world.play(dig);
        sparks.step(&world, VIEW, &[]);
    }
    let sand = world.catalog.tile(Tile::SAND).color;
    let list = crumbs(&drawn(&sparks, &world));
    assert!(list.len() >= 4 && list.iter().all(|&color| color == sand));

    // Разбитая постройка сыплет вчетверо больше, цвета своего предмета.
    wait(&mut sparks, 1.0);
    world.play(Input::default());
    world.build(Machine::Mirror, SPOT).unwrap();
    let mirror = world.building_at(SPOT).unwrap();
    world.damage(mirror, 1000.0, 1.0);
    sparks.step(&world, VIEW, &[]);
    let item = Machine::Mirror.item().unwrap();
    let list = crumbs(&drawn(&sparks, &world));
    assert_eq!(list, [world.catalog.item(item).color; 16]);
}

#[test]
fn traces_fade_in_their_time_and_never_pile_up() {
    let world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    let mut sparks = Sparks::new(1);
    let at = middle(SPOT);
    let count = |sparks: &Sparks| drawn(sparks, &world).len();
    sparks.slash(at);
    sparks.bolt(at, at.offset(90.0, 20.0), Rgba::WHITE);
    sparks.ring(at, Rgba::WHITE);
    // Молния — две линии по семь звеньев, взмах — одиннадцать отрезков, кольцо — тридцать девять.
    assert_eq!(count(&sparks), 14 + 11 + 39);
    wait(&mut sparks, 0.15);
    assert_eq!(count(&sparks), 11 + 39);
    wait(&mut sparks, 0.1);
    assert_eq!(count(&sparks), 39);
    wait(&mut sparks, 0.5);
    assert_eq!(count(&sparks), 0);
    for _ in 0..100 {
        sparks.chip(SPOT, Rgba::WHITE);
        sparks.ring(at, Rgba::WHITE);
        sparks.slash(at);
        sparks.bolt(at, at.offset(9.0, 2.0), Rgba::WHITE);
    }
    assert_eq!(count(&sparks), 160 + 48 * 39 + 32 * 11 + 24 * 14);
}
