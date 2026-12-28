//! Запустите tools/light_harvest_reference.gd в Godot, затем эту сверку.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::{Inventory, Stack},
    skills::Skills,
    terrain::Biome,
    world::{petal, GameWorld, Player, Reply, Work, RAINBOW},
    worldgen::Cell,
};

fn stack(row: &Variant) -> Stack {
    let [id, count] = row.as_array().unwrap() else {
        panic!("Стопка {row:?}")
    };
    Stack::new(
        Item(u16::try_from(id.as_int().unwrap()).unwrap()),
        u32::try_from(count.as_int().unwrap()).unwrap(),
    )
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/light_harvest.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let mut world = GameWorld::new(
        31337,
        Biome::Meadow,
        Player {
            hotbar: 10,
            skills: Skills(0),
            auto_step: false,
        },
    );
    let cell = Cell { x: 20, y: 9 };
    world.hero.position = center((cell.x - 1, cell.y));
    world.set_tile(cell.x, cell.y + 1, Tile::GRASS.0);
    world.build(Machine::LightBud, cell).unwrap();
    let i = world.building_at(cell).unwrap();
    world.bag = Inventory::new(10);
    let steps = data.list("steps");
    let (mut messages, mut overflow, mut discoveries) = (0, 0, 0);
    for (n, step) in steps.iter().enumerate() {
        let color = u8::try_from(step.int("color", -1)).unwrap();
        let mask = u8::try_from(step.int("threads", -1)).unwrap();
        let title = format!("Сбор {}, цвет {color}", n + 1);
        let seen = (1..=RAINBOW)
            .filter(|&c| world.bag.seen.contains(petal(c)))
            .fold(0_i64, |m, c| m | (1 << (c - 1)));
        assert_eq!(seen, step.int("seen", -1), "{title}, гербарий");
        let before = step.list("before");
        assert_eq!(world.bag.slots.len(), before.len());
        for (slot, row) in world.bag.slots.iter_mut().zip(before) {
            *slot = stack(row);
        }
        let Work::Bud(bud) = &mut world.buildings[i].work else {
            panic!()
        };
        bud.grow = 1.;
        bud.bloom = color;
        bud.seen = true;
        let old = world.drops.list.len();
        world.touch(cell, false);
        let Some(Reply::Plucked(flower)) = world.touch(cell, true) else {
            panic!("{title}")
        };
        assert_eq!(flower.item, petal(color), "{title}");
        let words: Vec<_> = step
            .list("notes")
            .iter()
            .map(|note| note.as_str().unwrap())
            .collect();
        assert_eq!(flower.news(&world.catalog, mask), words, "{title}");
        let after: Vec<_> = step.list("after").iter().map(stack).collect();
        assert_eq!(world.bag.slots.as_slice(), after, "{title}, рюкзак");
        let drops: Vec<_> = step.list("drops").iter().map(stack).collect();
        let actual = &world.drops.list[old..];
        assert_eq!(actual.len(), drops.len(), "{title}");
        for (drop, expected) in actual.iter().zip(&drops) {
            assert_eq!(drop.stack, *expected, "{title}");
            assert_eq!(drop.position, world.hero.position, "{title}");
        }
        messages += words.len();
        overflow += drops.len();
        discoveries += usize::from(flower.found.is_some());
    }
    assert_eq!((steps.len(), discoveries, overflow), (15, 8, 3));
    println!(
        "Сборов {}, новых цветов {discoveries}, подсказок {messages}, выпавших стопок {overflow}",
        steps.len()
    );
}
