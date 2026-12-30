//! Сверка разведки и тумана со свежей выгрузкой tools/fog_reference.gd: начало новой игры
//! и прогулка героя, каждый шаг.
use mur_glitch_core::{
    catalog::Item,
    fog::Fog,
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    skills::{Perk, Perks, Skills},
    terrain::{Biome, WIDTH},
    world::{GameWorld, Player},
};

/// Чисел на шаг в выгрузке.
const STEP: usize = 13;

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&file).expect("Эталон не читается");
    let worlds = list(&data);
    let (mut steps, mut vistas) = (0, 0);
    for (case, biome) in worlds.iter().zip(Biome::ALL.into_iter().cycle()) {
        let seed = case.get("seed").and_then(Variant::as_int).unwrap();
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new(seed, biome, player);
        world.bell_only = true;
        let name = format!("{seed}, {}", biome.id());
        same_map(
            &format!("{name}, начало"),
            case.get("start").unwrap(),
            &world,
        );
        let (walked, seen) = walk(&name, case.get("walk").unwrap(), &mut world);
        steps += walked;
        vistas += seen;
    }
    println!(
        "Туман Godot и Rust совпал: миров {}, шагов {steps}, с макушки посмотрели {vistas} раза",
        worlds.len()
    );
}

/// Сколько шагов сделал герой и сколько раз карта открылась с макушки дерева.
fn walk(name: &str, walk: &Variant, world: &mut GameWorld) -> (usize, usize) {
    let Some(Variant::PackedFloat64Array(steps)) = walk.get("steps") else {
        panic!("прогулка без шагов")
    };
    let maps = list(walk.get("maps").unwrap());
    let every = steps.len() / STEP / maps.len();
    world.bag.slots[0] = Stack::new(Item::FLASHLIGHT, 1);
    let mut fog = Fog::default();
    let mut vistas = 0;
    for (i, step) in steps.chunks(STEP).enumerate() {
        let &[x, y, facing, slot, perks, seconds, cells, radius, beam, ref home @ ..] = step else {
            unreachable!()
        };
        if i == 300 {
            fell(world, walk.get("felled").unwrap());
        }
        world.hero.position = Vec2::new(x, y);
        world.hero.facing = facing as i32;
        world.bag.selected = slot as usize;
        let eyes = Perks(perks as i64).has(Perk::Eyes);
        world.traits.sight = if eyes { 4 } else { 0 };
        world.step();
        fog.step(world, seconds);
        let when = format!("{name}, шаг {i}, герой в ({x}, {y})");
        vistas += usize::from(world.vista);
        assert_eq!(cells, count(world) as f64, "{when}: открыто клеток");
        assert_eq!(radius, fog.radius, "{when}: радиус обзора");
        assert_eq!(beam, fog.beam.map_or(0., f64::from), "{when}: фонарик");
        let ours = fog.home.map_or([0.; 4], |home| home.map(f64::from));
        assert_eq!(home, ours, "{when}: рамка дома");
        if (i + 1) % every == 0 {
            same_map(&when, &maps[i / every], world);
        }
    }
    (steps.len() / STEP, vistas)
}

fn fell(world: &mut GameWorld, cells: &Variant) {
    let Variant::PackedInt32Array(cells) = cells else {
        panic!("клетки дерева {cells:?}")
    };
    for &cell in cells {
        let width = WIDTH as i32;
        world.set_tile(cell % width, cell / width, 0);
    }
}

fn count(world: &GameWorld) -> usize {
    world.explored.iter().filter(|&&seen| seen != 0).count()
}

fn same_map(when: &str, godot: &Variant, world: &GameWorld) {
    let godot = godot.as_bytes().unwrap();
    let wrong: Vec<_> = (0..godot.len())
        .filter(|&i| godot[i] != world.explored[i])
        .map(|i| (i % WIDTH, i / WIDTH, godot[i]))
        .collect();
    let first = &wrong[..wrong.len().min(8)];
    assert!(
        wrong.is_empty(),
        "{when}: разошлось {} клеток, {first:?}",
        wrong.len()
    );
}

fn list(value: &Variant) -> &[Variant] {
    match value {
        Variant::Array(items) => items,
        other => panic!("ожидался список, а не {other:?}"),
    }
}
