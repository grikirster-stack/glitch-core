//! Сверка подарков фонтана желаний со свежей выгрузкой tools/fountain_reference.gd.
use mur_glitch_core::{catalog::Item, godot::Variant, terrain::Biome, world::Present};
use std::collections::BTreeSet;

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл fountain.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let wishes = data.as_array().unwrap();
    let mut kinds = BTreeSet::new();
    for wish in wishes {
        let [seed, day, who, biome, item, count] = wish.as_array().unwrap() else {
            panic!("запись {wish:?}");
        };
        let numbers = [seed, day, who, item, count];
        let [seed, day, who, item, count] = numbers.map(|number| number.as_int().unwrap());
        let id = biome.as_str().unwrap();
        let biome = Biome::ALL.into_iter().find(|biome| biome.id() == id);
        let present = match Present::of(seed, day, who, biome.unwrap()) {
            Present::Fish(count) => (0, count.into()),
            Present::Thing(Item(item), count) => (i64::from(item), i64::from(count)),
        };
        let what = format!("мир {seed}, день {day}, котик {who}, край {id}");
        assert_eq!((item, count), present, "{what}");
        kinds.insert(present);
    }
    // Восемь подарков, и плоды ещё трёх местных видов.
    assert_eq!(kinds.len(), 11, "попались не все подарки: {kinds:?}");
    println!("Желаний совпало {}, подарков {}", wishes.len(), kinds.len());
}
