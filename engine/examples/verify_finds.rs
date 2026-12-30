//! Повтор tools/finds_reference.gd: карточки «Находок» журнала у разных котиков, строка в строку.
use mur_glitch_core::{
    catalog::Item,
    clockwork::tasks::Solved,
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Lands,
    world::{FindLine, GameWorld, Player},
};

/// Полоску значков игра отмечает этим числом вместо цвета.
const THINGS: i64 = 6;

fn main() {
    let default = format!("{}/target/finds.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(path).expect("Сначала запустите tools/finds_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let (mut failures, mut cards, mut lines) = (0, 0, 0);
    for (number, cat) in dump.list("cats").iter().enumerate() {
        let file = cat.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player).expect("мир открывается");
        world.bell_only = true;
        world.book = Lands(cat.int("book", 0) as u8);
        world.album = Lands(cat.int("album", 0) as u8);
        let solved = Solved(cat.int("solved", 0) as u16);
        let title = format!("Котик {number}, {}", world.land.biome.id());
        let godot = cat.list("cards");
        assert_eq!(godot.len(), Item::collection().len(), "вещей в «Находках»");
        for (&item, card) in Item::collection().iter().zip(godot) {
            let [id, place, facts] = card.as_array().unwrap() else {
                panic!("не карточка: {card:?}");
            };
            assert_eq!(id.as_int(), Some(item.0.into()), "порядок вещей");
            let is_seen = world.bag.seen.contains(item);
            let name = if is_seen {
                world.catalog.item_name(item)
            } else {
                "???"
            };
            // Имя в журнале стоит первой строкой, золотом.
            let mut rust = vec![(name.to_owned(), 5)];
            rust.extend(world.find_card(item, is_seen, solved).into_iter().map(told));
            let facts: Vec<_> = facts.as_array().unwrap().iter().map(asked).collect();
            cards += 1;
            lines += rust.len();
            if facts != rust || place.as_str() != Some(world.place_words(item)) {
                failures += 1;
                if failures <= 5 {
                    eprintln!("{title}, {}: {place:?}", world.catalog.item_name(item));
                    eprintln!("  Godot {facts:#?}\n  Rust  {rust:#?}");
                }
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!("Находки Godot и Rust совпали: карточек {cards}, строк {lines}");
}

/// Строка игры: слова и о чём они. Заголовки в ней большими буквами.
fn asked(line: &Variant) -> (String, i64) {
    let [words, tone] = line.as_array().unwrap() else {
        panic!("не строка: {line:?}");
    };
    (words.as_str().unwrap().into(), tone.as_int().unwrap())
}

fn told(line: FindLine) -> (String, i64) {
    match line {
        FindLine::Words(tone, words) => {
            let is_head = tone == mur_glitch_core::world::FindTone::Head;
            let words = if is_head { words.to_uppercase() } else { words };
            (words, tone as i64)
        }
        FindLine::Things(_) | FindLine::Birds(_) => (String::new(), THINGS),
    }
}
