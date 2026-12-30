//! Повтор tools/terminal_reference.gd: дневник, письма и записки Первой семёрки, подарки терминалов
//! и комната, где котик держит E. Комната сверяется так же, как в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

use mur_glitch_core::{
    godot::Variant,
    letters,
    lore::{letter_title, Lore, Page, Tales, Tongue, LETTER_COUNT, PARTS},
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
};
use std::{borrow::Cow, collections::HashMap, time::Instant};

fn main() {
    let default = format!("{}/target/terminal.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(path).expect("Сначала запустите tools/terminal_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    read_tales(dump.list("tales"));
    for code in ["en", "tr"] {
        read_translated(dump.list("tales"), code);
    }
    play::check("terminal");
}

/// Перевод из `i18n/<язык>.po`, как `Tr.s` в игре на Godot: строки без контекста и без форм числа.
struct Po {
    turkish: bool,
    words: HashMap<String, String>,
}

impl Po {
    fn read(code: &str) -> &'static Self {
        let path = format!("{}/../i18n/{code}.po", env!("CARGO_MANIFEST_DIR"));
        let source = std::fs::read_to_string(path).expect("Файл перевода");
        let source = source.replace("\r\n", "\n");
        let words = source.split("\n\n").filter_map(entry).collect();
        Box::leak(Box::new(Self {
            turkish: code == "tr",
            words,
        }))
    }
}

/// Одна запись PO: ключ и перевод. Контекст, формы числа, черновик и пустой перевод — мимо.
fn entry(entry: &str) -> Option<(String, String)> {
    let (mut key, mut value, mut part) = (String::new(), String::new(), None);
    for line in entry.lines() {
        let skip = line.starts_with("msgctxt ")
            || line.starts_with("msgid_plural ")
            || line.starts_with("#,") && line.contains("fuzzy");
        if skip {
            return None;
        }
        let quoted = if let Some(rest) = line.strip_prefix("msgid ") {
            part = Some(false);
            rest
        } else if let Some(rest) = line.strip_prefix("msgstr ") {
            part = Some(true);
            rest
        } else if line.starts_with('"') {
            line
        } else {
            continue;
        };
        let body = quoted.strip_prefix('"')?.strip_suffix('"')?;
        let out = if part? { &mut value } else { &mut key };
        let mut chars = body.chars();
        while let Some(ch) = chars.next() {
            out.push(match ch {
                '\\' => match chars.next()? {
                    'n' => '\n',
                    't' => '\t',
                    other => other,
                },
                ch => ch,
            });
        }
    }
    (!key.is_empty() && !value.is_empty()).then_some((key, value))
}

impl Tongue for Po {
    fn word<'a>(&self, key: &'a str) -> Cow<'a, str> {
        self.words
            .get(key)
            .map_or(Cow::Borrowed(key), |words| Cow::Owned(words.clone()))
    }

    fn capital(&self, words: &str) -> String {
        let mut letters = words.chars();
        let Some(first) = letters.next() else {
            return String::new();
        };
        let first: String = match first {
            'i' if self.turkish => "İ".into(),
            first => first.to_uppercase().collect(),
        };
        first + letters.as_str()
    }
}

/// Те же главы, письма и записки на другом языке: `Tales::new_in` против `Tr.s` и `Lore._localize` игры.
fn read_translated(pairs: &[Variant], code: &str) {
    let tongue = Po::read(code);
    let lines_key = format!("lines_{code}");
    let notes_key = format!("notes_{code}");
    let (mut failures, mut lines, mut notes) = (0, 0, 0);
    for pair in pairs
        .iter()
        .filter(|pair| !pair.list(&lines_key).is_empty())
    {
        let [home, land] = ["home", "land"].map(|key| pair.int(key, 0));
        let tales = Tales::new_in(home, tongue);
        let lore = Lore::generate_in(home, land, tongue);
        let mut compare = |what: &str, godot: &Variant, rust: &str| {
            if godot.as_str() != Some(rust) {
                eprintln!(
                    "{code}: дом {home}, край {land}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}"
                );
                failures += 1;
            }
        };
        let said = pair.list(&lines_key);
        let written = write_in(&tales, &lore, tongue);
        assert_eq!(said.len(), written.len(), "строк");
        lines += said.len();
        for (i, (godot, rust)) in said.iter().zip(&written).enumerate() {
            compare(&format!("строка {i}"), godot, rust);
        }
        for (note, godot) in pair.list("notes").iter().zip(pair.list(&notes_key)) {
            let saved = note.as_array().unwrap()[1].as_str().unwrap();
            compare("записка", godot, &tales.read_note(saved));
            notes += 1;
        }
    }
    assert!(lines > 0, "{code}: Godot не написал переводов");
    assert_eq!(failures, 0, "{code}: количество расхождений");
    println!("{code}: дневник, письма и записки одинаковы. Строк {lines}, записок {notes}");
}

/// Строки в том порядке, в каком их пишет `_translate` в инструменте.
fn write_in(tales: &Tales, lore: &Lore, tongue: &dyn Tongue) -> Vec<String> {
    let mut lines = Vec::new();
    for (i, chapter) in tales.chapters.iter().enumerate() {
        lines.extend([
            tongue.word(&chapter.title).into_owned(),
            chapter.text.clone(),
        ]);
        lines.extend([
            chapter.place.clone(),
            tongue.word(lore.terminal_place(i)).into_owned(),
        ]);
    }
    for land in 0..LETTER_COUNT {
        lines.push(tongue.word(letter_title(land)).into_owned());
        lines.extend((0..PARTS).map(|part| tales.letter_part(land, part)));
        lines.push(tales.letter_sign(land));
        lines.push(tales.letter_twin(land).unwrap_or_default());
        lines.push(tales.letter_hint(land));
    }
    lines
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
        lines.extend([
            chapter.title.to_string(),
            chapter.text.clone(),
            author.into(),
        ]);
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
