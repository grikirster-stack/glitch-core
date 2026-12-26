//! Разведка и туман без Godot. Прогулки по 16 мирам сверяет examples/verify_fog.rs.
use mur_glitch_core::{
    catalog::Item,
    fog::{hides, Fog},
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, HEIGHT, WIDTH},
    world::{GameWorld, Player},
};

const SIZE: (i32, i32) = (640, 360);
const WHITE: u32 = 0xffff_ffff;

fn world(biome: Biome) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    GameWorld::new(31337, biome, player)
}

/// Поставить героя в клетку и дать миру это заметить.
fn stand(world: &mut GameWorld, x: i32, y: i32) {
    world.hero.position = Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8));
    world.step();
}

fn seen(world: &GameWorld, x: i32, y: i32) -> bool {
    world.explored[y as usize * WIDTH + x as usize] != 0
}

/// Белый кадр вокруг героя под туманом.
fn frame(world: &GameWorld, fog: &Fog) -> (Vec<u32>, (i32, i32)) {
    let corner = (
        world.hero.position.x as i32 - SIZE.0 / 2,
        world.hero.position.y as i32 - SIZE.1 / 2,
    );
    let mut pixels = vec![WHITE; (SIZE.0 * SIZE.1) as usize];
    fog.draw(&mut pixels, SIZE, corner, &world.explored);
    (pixels, corner)
}

#[test]
fn hero_sees_less_underground_and_the_flashlight_helps() {
    let mut world = world(Biome::Snow);
    let (x, y) = (150, HEIGHT as i32 - 40);
    stand(&mut world, x, y);
    assert_eq!(world.sight(), 8);
    assert!(seen(&world, x + 8, y) && !seen(&world, x + 9, y));
    world.bag.slots[0] = Stack::new(Item::FLASHLIGHT, 1);
    world.hero.facing = -1;
    world.step();
    assert!(seen(&world, x - 14, y) && !seen(&world, x - 15, y));
    assert!(!seen(&world, x + 9, y), "фонарик светит только вперёд");
    // «Ночные глаза» работают под землёй, а наверху и так видно далеко.
    world.traits.sight = 4;
    stand(&mut world, x, y - 1);
    assert_eq!(world.sight(), 12);
    let sky = i32::from(world.land.surface[400]) - 2;
    stand(&mut world, 400, sky);
    assert_eq!((world.sight(), world.flashlight()), (16, None));
}

#[test]
fn the_map_opens_from_the_top_of_the_big_tree_once() {
    let mut world = world(Biome::Meadow);
    let camp = world.land.camp;
    let far = (
        camp.x - 105,
        i32::from(world.land.surface[camp.x as usize - 105]),
    );
    assert!(!seen(&world, far.0, far.1));
    stand(&mut world, camp.x, camp.y - 15);
    assert!(world.vista && seen(&world, far.0, far.1));
    world.explored.fill(0);
    stand(&mut world, camp.x - 40, camp.y);
    stand(&mut world, camp.x, camp.y - 15);
    assert!(!world.vista, "второй раз за игру карта не открывается");
}

#[test]
fn fog_hides_the_unknown_and_spares_the_home() {
    let mut world = world(Biome::Meadow);
    let camp = world.land.camp;
    // Герой ушёл под землю рядом с лагерем: дом остаётся светлым, а соседний холм темнеет.
    stand(&mut world, camp.x + 30, camp.y + 9);
    let mut fog = Fog::default();
    fog.step(&world, 0.);
    let (pixels, corner) = frame(&world, &fog);
    let at = |x: i32, y: i32| pixels[((y - corner.1) * SIZE.0 + x - corner.0) as usize];
    assert_eq!(
        at(world.hero.position.x as i32, world.hero.position.y as i32),
        WHITE
    );
    let edge = fog.home.unwrap()[2] as i32 / 16 - 2;
    let grass = i32::from(world.land.surface[edge as usize]);
    assert_eq!(at(edge * 16 + 8, grass * 16 + 8), WHITE);
    let (mut hidden, mut shown) = (0, 0);
    for y in corner.1.div_euclid(16) + 1..(corner.1 + SIZE.1) / 16 {
        for x in corner.0.div_euclid(16) + 1..(corner.0 + SIZE.0) / 16 {
            let middle = at(x * 16 + 8, y * 16 + 8);
            if hides(&world.explored, x, y) {
                hidden += 1;
                assert_eq!(middle, 0xff00_0000, "клетка ({x}, {y}) просвечивает");
            } else if seen(&world, x, y) {
                shown += 1;
                assert!(middle & 255 >= 100, "клетка ({x}, {y}) слишком тёмная");
            }
        }
    }
    assert!(hidden > 200 && shown > 200, "{hidden} и {shown}");
}

#[test]
fn circle_of_sight_grows_smoothly_at_the_cave_mouth() {
    let mut world = world(Biome::Hell);
    stand(&mut world, 200, HEIGHT as i32 - 30);
    let mut fog = Fog::default();
    fog.step(&world, 1. / 60.);
    assert_eq!(fog.radius, 128.);
    let sky = i32::from(world.land.surface[200]) - 1;
    stand(&mut world, 200, sky);
    fog.step(&world, 1. / 60.);
    assert!((140. ..142.).contains(&fog.radius), "{}", fog.radius);
    for _ in 0..90 {
        fog.step(&world, 1. / 60.);
    }
    assert_eq!(fog.radius, 256.);
}

#[test]
fn fog_keeps_the_picture_checked_against_the_game() {
    // Отпечаток снят, когда 120 кадров разошлись со снимком видеокарты не больше чем на единицу.
    // Стыки кусков 32 × 32 не сравнивались: у игры край тумана на них жёсткий, здесь мягкий.
    let mut world = world(Biome::City);
    let mut hash = 0xcbf2_9ce4_8422_2325_u64;
    world.bag.slots[0] = Stack::new(Item::FLASHLIGHT, 1);
    for (x, depth, facing) in [(320, 0, 1), (250, 12, -1), (90, 30, 1), (420, 6, 1)] {
        world.hero.facing = facing;
        world.bag.selected = usize::from(facing < 0);
        let y = i32::from(world.land.surface[x as usize]) + depth;
        stand(&mut world, x, y);
        let mut fog = Fog::default();
        fog.step(&world, 0.);
        for dot in frame(&world, &fog).0 {
            hash = (hash ^ u64::from(dot)).wrapping_mul(0x0100_0000_01b3);
        }
    }
    assert_eq!(hash, FINGERPRINT);
}

const FINGERPRINT: u64 = 0x1d37_1281_1934_9ff9;
