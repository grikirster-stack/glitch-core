//! Подсказки у растений и сообщения о сборе по tools/harvest_words_reference.gd.
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Picked, Player},
    worldgen::PlantKind::*,
};
use std::collections::BTreeSet;

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл harvest_words.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let seed = data.get("seed").unwrap().as_int().unwrap();
    let mut world = GameWorld::new(seed, Biome::Meadow, player);
    world.clock.seconds = data.get("seconds").unwrap().as_float().unwrap();
    let kinds = [
        Sakura, Apple, Bush, Palm, Spruce, Mushroom, Rubber, Wheat, Nest, Cow, Boletus,
    ];
    let mut checked = BTreeSet::new();
    let (mut picks, mut shorter, mut treats, mut busy) = (0, 0, 0, 0);
    for (number, plant) in data.list("plants").iter().enumerate() {
        let name = plant.text("kind", "");
        let kind = kinds
            .into_iter()
            .find(|kind| kind.breed().name == name)
            .unwrap_or_else(|| panic!("Неизвестный вид {name}"));
        let biome = plant.text("biome", "");
        world.land.biome = Biome::ALL.into_iter().find(|b| b.id() == biome).unwrap();
        for (i, step) in plant.list("steps").iter().enumerate() {
            let at = format!("{biome}, растение {number} ({name}), шаг {i}");
            let tree = &mut world.plants[number];
            tree.kind = kind;
            tree.alive = true;
            tree.born = step.get("born").unwrap().as_float().unwrap();
            tree.anchor = step.flag("anchor", false);
            tree.fruit = u8::try_from(step.int("fruit", -1)).unwrap();
            world.bag.slots[0] = if step.flag("cone", false) {
                Stack::new(Item::SEED_SPRUCE, 2)
            } else {
                Stack::EMPTY
            };
            for (key, touch) in [("desktop", false), ("touch", true)] {
                let expected = step.text(key, "");
                assert!(!expected.is_empty(), "{at}, нет подсказки {key}");
                assert_eq!(world.plant_hint(number, touch), expected, "{at}, {key}");
            }
            if step.get("desktop") != step.get("touch") {
                shorter += 1;
            }
            let picked = world.pick_plant(number);
            assert_eq!(
                world.harvest_words(kind, picked),
                step.text("picked", ""),
                "{at}, сбор {picked:?}"
            );
            assert_eq!(
                i64::from(world.plants[number].fruit),
                step.int("left", -1),
                "{at}, остаток"
            );
            match picked {
                Picked::Treat(_) => treats += 1,
                Picked::Busy => busy += 1,
                Picked::Fruit(_) | Picked::Unripe => {
                    checked.insert((name, matches!(picked, Picked::Fruit(_))));
                }
                Picked::Foreign => panic!("{at}: сад соседей по ярмарке сверяет verify_fair"),
            }
            picks += 1;
        }
    }
    assert_eq!(
        checked.len(),
        kinds.len() * 2,
        "Сбор и ожидание у всех видов"
    );
    assert_eq!((treats, busy), (1, 1), "Угощение белки и её отдых");
    assert!(shorter > 0, "Нет сокращённых подсказок телефона");
    println!(
        "Урожай: подсказок {}, сокращено на телефоне {shorter}, сообщений {picks}",
        picks * 2
    );
}
