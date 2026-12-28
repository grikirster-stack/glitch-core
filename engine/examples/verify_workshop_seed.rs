//! Поле номера мира и смена края по tools/workshop_seed_reference.gd.
use mur_glitch_core::{
    editor::{next_workshop_biome, workshop_seed},
    godot::Variant,
    terrain::Biome,
};

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/workshop_seed.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let cases = data.list("cases");
    let mut random = 0;
    for case in cases {
        let text = case.get("text").unwrap().as_str().unwrap();
        let expected = match case.get("seed").unwrap() {
            Variant::Nil => {
                random += 1;
                None
            }
            Variant::Int(n) => Some(*n),
            other => panic!("Неверный номер для {text:?}: {other:?}"),
        };
        assert_eq!(workshop_seed(text), expected, "поле {text:?}");
    }
    assert!(cases.len() >= 48 && random >= 3 && random < cases.len());

    let cycle = data.list("biomes");
    assert_eq!(cycle.len(), Biome::ALL.len() + 1);
    let mut biome = Biome::Meadow;
    for (i, expected) in cycle.iter().enumerate() {
        if i != 0 {
            biome = next_workshop_biome(biome);
        }
        assert_eq!(biome.id(), expected.as_str().unwrap(), "переход {i}");
    }
    assert_eq!(biome, Biome::Meadow);
    println!(
        "Номеров {}, из них случайных {random}, переходов между краями {}",
        cases.len(),
        cycle.len() - 1
    );
}
