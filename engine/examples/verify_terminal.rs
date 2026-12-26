//! Повтор tools/terminal_reference.gd: дневник, письма и записки Первой семёрки, подарки терминалов
//! и комната, где котик держит E. Комната сверяется так же, как в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

use mur_glitch_core::{
    godot::Variant,
    letters,
    lore::{letter_title, Lore, Page, Tales, LETTER_COUNT, PARTS},
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
};
use std::time::Instant;

fn main() {
    let default = format!("{}/target/terminal.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(path).expect("Сначала запустите tools/terminal_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    read_tales(dump.list("tales"));
    play::check("terminal");
}

/// Всё, что написала семёрка, для многих пар «сид дома и сид края».
fn read_tales(pairs: &[Variant]) {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let (mut failures, mut lines, mut notes) = (0, 0, 0);
    let start = Instant::now();
    for pair in pairs {
        let [home, land] = ["home", "land"].map(|key| pair.int(key, 0));
        let tales = Tales::new(home);
        let lore = Lore::generate(home, land);
        let mut compare = |what: &str, godot: &Variant, rust: &str| {
            if godot.as_str() != Some(rust) {
                eprintln!("Дом {home}, край {land}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}");
                failures += 1;
            }
        };
        let said = pair.list("lines");
        let written = write(&tales, &lore);
        assert_eq!(said.len(), written.len(), "строк");
        lines += said.len();
        for (i, (godot, rust)) in said.iter().zip(&written).enumerate() {
            compare(&format!("строка {i}"), godot, rust);
        }
        let chapters = Page::all().filter(|page| matches!(page, Page::Chapter(_)));
        let sheets = chapters.flat_map(|page| letters::sheets(&tales, page, false));
        let sheets: Vec<_> = sheets.collect();
        assert_eq!(pair.list("sheets").len(), sheets.len(), "листков");
        for (i, (godot, rust)) in pair.list("sheets").iter().zip(&sheets).enumerate() {
            let godot = godot.as_array().unwrap();
            compare(&format!("листок {i}"), &godot[0], &rust.title);
            compare(&format!("листок {i}"), &godot[1], &rust.text);
        }
        for note in pair.list("notes") {
            let [seed, note] = note.as_array().unwrap() else {
                panic!("не записка: {note:?}");
            };
            let seed = seed.as_int().unwrap();
            compare(&format!("записка {seed}"), note, &tales.signed_note(seed));
            notes += 1;
        }
        world.land.seed = land;
        world.land.lore = lore;
        for (chapter, gift) in pair.list("gifts").iter().enumerate() {
            let things = world.terminal_gift(chapter as u8);
            let things = things
                .iter()
                .map(|thing| [thing.item.0.into(), thing.count.into()]);
            let things: Variant = things.map(Variant::from_iter::<[Variant; 2]>).collect();
            if *gift != things {
                eprintln!("Край {land}, подарок {chapter}\n  Godot {gift:?}\n  Rust  {things:?}");
                failures += 1;
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Дневник, письма и записки одинаковы. Пар сидов {}, строк {lines}, записок {notes}, \
         {:.0?} на пару",
        pairs.len(),
        start.elapsed() / pairs.len() as u32
    );
}

/// Строки в том порядке, в каком их пишет `_tales` в инструменте.
fn write(tales: &Tales, lore: &Lore) -> Vec<String> {
    let mut lines = Vec::new();
    for (i, chapter) in tales.chapters.iter().enumerate() {
        let author = tales.crew()[chapter.author].name;
        lines.extend([chapter.title.into(), chapter.text.clone(), author.into()]);
        lines.extend([chapter.place.clone(), lore.terminal_place(i).into()]);
    }
    for land in 0..LETTER_COUNT {
        lines.push(letter_title(land).into());
        lines.extend((0..PARTS).map(|part| tales.letter_part(land, part)));
        lines.push(tales.letter_sign(land));
        lines.push(tales.letter_twin(land).unwrap_or_default());
        lines.push(tales.letter_hint(land));
    }
    lines
}
