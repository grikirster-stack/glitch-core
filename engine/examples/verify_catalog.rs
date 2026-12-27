//! Проверка каталога по свежей выгрузке tools/catalog_reference.gd.
//! Строка файла — вопрос и ответ игры через табуляцию. По вопросу Rust строит
//! такую же строку заново, совпасть должна вся.
use mur_glitch_core::{
    brew,
    catalog::{pick_speed, Catalog, Item, ItemSet, Known, Slope, Tile},
    terrain::Biome,
    world::Bake,
};
use std::{collections::BTreeMap, fmt::Write};

fn bits(value: f64) -> String {
    let bytes = value.to_bits().to_be_bytes();
    // PackedByteArray.hex_encode пишет байты с младшего.
    bytes.iter().rev().fold(String::new(), |mut hex, byte| {
        write!(hex, "{byte:02x}").unwrap();
        hex
    })
}

fn number(value: f64, text: &str) -> f64 {
    // Аргументы — половинки пикселя: сверяем запись и берём само число.
    assert_eq!(bits(value), text);
    value
}

fn id(item: Option<Item>) -> u16 {
    item.unwrap_or(Item::NONE).0
}

/// Выпечка по номерам из файла мира.
const BAKES: [Bake; 5] = [
    Bake::Pie,
    Bake::ApplePie,
    Bake::Bread,
    Bake::Cookies,
    Bake::Pancakes,
];

fn land(name: &str) -> Biome {
    let biome = Biome::ALL.into_iter().find(|b| b.id() == name);
    biome.expect("Незнакомый край")
}

fn world(name: &str) -> Catalog {
    Catalog::new(land(name))
}

fn known(cells: &[&str]) -> Known {
    let flag = |cell: &str| cell == "1";
    let seen: ItemSet = cells[5]
        .split(',')
        .filter(|id| !id.is_empty())
        .map(|id| Item(id.parse().unwrap()))
        .collect();
    let every = (0..Item::COUNT as u16).map(Item).collect();
    Known {
        seen,
        blueprints: if flag(cells[1]) {
            every
        } else {
            ItemSet::default()
        },
        helped_village: flag(cells[2]),
        in_mission: flag(cells[3]),
        cure: Some(Item(cells[4].parse().unwrap())).filter(|&rock| rock != Item::NONE),
    }
}

/// Что на вопрос из строки отвечает Rust.
fn answer(row: &[&str], step: usize) -> String {
    match row[0] {
        "tile" => {
            let world = world(row[1]);
            let tile = Tile(row[2].parse().unwrap());
            let def = world.tile(tile);
            let flags = [
                def.solid,
                def.dig,
                def.bouncy,
                def.rubber,
                def.slippery,
                world.snowy(tile),
                tile.is_liquid(),
            ];
            format!(
                "{}\t{}\t{}\t{}\t{}\t{}\t{}",
                world.tile_name(tile),
                world.drop(tile).0,
                bits(def.hard),
                bits(def.light),
                flags.map(|flag| u8::from(flag).to_string()).join("\t"),
                def.slope as u8,
                world.shape_next(tile).map_or(-1, |t| i32::from(t.0))
            )
        }
        "slope" => {
            let kinds = [Slope::Full, Slope::Right, Slope::Left, Slope::Half];
            let x = number((step % 37) as f64 * 0.5 - 1., row[2]);
            bits(kinds[row[1].parse::<usize>().unwrap()].height(x))
        }
        "item" => {
            let world = world("meadow");
            let item = Item(row[1].parse().unwrap());
            let def = world.item(item);
            let tier = item.pick_tier();
            format!(
                "{}\t{}\t{}\t{}\t{}\t{tier}\t{}\t{}\t{}\t{}",
                def.stack,
                bits(def.food),
                u8::from(def.legacy),
                id(item.ski_gear()),
                u8::from(item.is_rented()),
                bits(pick_speed(tier)),
                id(item.flask_potion()),
                id(item.flask()),
                u8::from(item.is_potion())
            )
        }
        "open" => {
            let world = world(row[1]);
            let known = known(&row[1..]);
            let open = |recipe| char::from(b'0' + u8::from(world.unlocked(recipe, &known)));
            world.recipes().iter().map(open).collect()
        }
        "news" => {
            let world = world(row[1]);
            let item = Item(row[7].parse().unwrap());
            let fresh = world.opened_by(item, &known(&row[1..7]));
            fresh.map(|i| i.to_string()).collect::<Vec<_>>().join(",")
        }
        "how" => {
            let item = Item(row[7].parse().unwrap());
            world(row[1]).how_to_get(item, &known(&row[1..7]))
        }
        "where" => {
            let item = Item(row[7].parse().unwrap());
            world(row[1]).ways(item, &known(&row[1..7])).join("|")
        }
        "note" => {
            let world = world("meadow");
            let item = Item(row[1].parse().unwrap());
            let steps = item.note().steps.join("|");
            format!("{}\t{}\t{steps}", world.first_line(item), world.uses(item))
        }
        "bake" => {
            let bake = BAKES[row[2].parse::<usize>().unwrap()];
            let parts = bake.parts(land(row[1])).into_iter();
            let parts = parts.map(|part| {
                let any: Vec<_> = part.any.iter().map(|item| item.0.to_string()).collect();
                format!("{}:{}", any.join("|"), part.count)
            });
            let parts: Vec<_> = parts.collect();
            format!("{}\t{}\t{}", bake.item().0, bake.pieces(), parts.join(","))
        }
        "paw" => {
            let item = Item(row[2].parse().unwrap());
            let bake = Bake::chosen_by(item, land(row[1]));
            bake.map_or(-1, |bake| bake as i32).to_string()
        }
        "brew" => {
            let biome = land(row[1]);
            let seed = biome.seed(row[2].parse().unwrap());
            let ids = |items: &[Item]| {
                let ids: Vec<_> = items.iter().map(|item| item.0.to_string()).collect();
                ids.join(",")
            };
            let (larder, recipe) = (brew::larder(biome), brew::recipe(seed, biome));
            let potion = brew::potion(biome).0;
            format!("{seed}\t{}\t{}\t{potion}", ids(&larder), ids(&recipe))
        }
        kind => panic!("Незнакомый вопрос {kind}"),
    }
}

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл catalog.bin");
    let text = std::fs::read_to_string(path).unwrap();
    let mut rows: Vec<&str> = text.lines().collect();
    let end = rows.pop().unwrap_or_default();
    assert_eq!(end, format!("end\t{}", rows.len()), "Файл оборван");

    let mut counts = BTreeMap::new();
    let mut failures = 0;
    for line in rows {
        let row: Vec<&str> = line.split('\t').collect();
        let step = counts.entry(row[0]).or_insert(0);
        let question = match row[0] {
            "item" | "note" => 2,
            "tile" | "slope" | "bake" | "paw" | "brew" => 3,
            "open" => 7,
            _ => 8,
        };
        assert!(row.len() > question, "В строке нет ответа: {line}");
        let expected = row[question..].join("\t");
        let actual = answer(&row, *step);
        *step += 1;
        if expected != actual {
            failures += 1;
            if failures <= 10 {
                eprintln!(
                    "{}\n  Godot {expected}\n  Rust  {actual}",
                    row[..question].join(" ")
                );
            }
        }
    }
    assert_eq!(failures, 0, "Ответов с расхождениями");
    println!("Godot и Rust ответили одинаково, вопросов по видам {counts:?}");
}
