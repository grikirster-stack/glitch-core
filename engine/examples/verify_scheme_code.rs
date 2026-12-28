//! Повтор tools/scheme_code_reference.gd: схемы из чужих рук — код, слова, «Мои схемы» и тетрадь мира.
use mur_glitch_core::{
    godot::Variant,
    scheme::{
        mine::{put, Kept},
        Scheme,
    },
    skills::Skills,
    terrain::Biome,
    world::{Command, GameWorld, Player},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let dump = Variant::decode(&file).expect("Эталон не читается");
    let schemes = dump.list("schemes");
    let (mut whole, mut refused) = (0, 0);
    for (i, case) in schemes.iter().enumerate() {
        let scheme = Scheme::read(&case.get("raw").unwrap());
        compare(i, "пределы", scheme.as_ref(), &case.get("clean").unwrap());
        for (key, free) in [("free", true), ("plain", false)] {
            let tamed = scheme.clone().map(|scheme| scheme.tamed(free));
            compare(i, key, tamed.as_ref(), &case.get(key).unwrap());
        }
        let reads = case.list("reads");
        for read in reads {
            let [Variant::String(text), theirs, Variant::String(why)] = read.as_array().unwrap()
            else {
                panic!("код {read:?}");
            };
            match Scheme::decode(text) {
                Ok(ours) => {
                    compare(i, text, Some(&ours), theirs);
                    whole += 1;
                }
                Err(ours) => {
                    compare(i, text, None, theirs);
                    assert_eq!(ours, *why, "схема {i}: {text}");
                    refused += 1;
                }
            }
        }
        if let Some(scheme) = scheme {
            // Наш код другой, но схема из него та же.
            let theirs = reads[0].as_array().unwrap()[1].clone();
            let ours = Scheme::decode(&scheme.code()).expect("свой код читается");
            compare(i, "свой код", Some(&ours), &theirs);
        }
    }
    let shared = check_world(&dump.get("shared").unwrap());
    let deeds = check_mine(dump.list("mine"));
    println!(
        "Схемы из чужих рук: {}, кодов прочитано {whole}, с отказом {refused}, в тетрадь мира положено {shared}, \
         со своими сделано {deeds}",
        schemes.len()
    );
}

/// Пустая запись — схемы нет.
fn compare(number: usize, what: &str, ours: Option<&Scheme>, theirs: &Variant) {
    let empty = Variant::Dictionary(Default::default());
    let ours = ours.map_or(empty, Scheme::save);
    if ours != *theirs {
        panic!("схема {number}, {what}\n  Godot {theirs:?}\n  Rust  {ours:?}");
    }
}

/// Сколько схем котики отправили «В мир».
fn check_world(dump: &Variant) -> usize {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let [raw, Variant::String(by), names] = step.as_array().unwrap() else {
            panic!("отправили {step:?}");
        };
        world.sower.nick.clone_from(by);
        if let Some(scheme) = Scheme::read(raw) {
            world.fulfil(Command::ShareScheme(scheme));
        }
        let ours = world.schemes.iter();
        let ours = ours.map(|scheme| words([&scheme.title, &scheme.by]));
        assert_eq!(*names, ours.collect(), "отправили схему {i}");
    }
    let ours = world.schemes.iter().map(Scheme::save).collect();
    assert_eq!(Variant::Array(ours), *dump.get("schemes").unwrap());
    steps.len()
}

/// Сколько раз котик вставил, назвал или удалил свою схему.
fn check_mine(steps: &[Variant]) -> usize {
    let mut mine = Vec::new();
    for (i, step) in steps.iter().enumerate() {
        let titles = match step.as_array().unwrap() {
            [Variant::String(deed), Variant::Int(number), titles] if deed == "drop" => {
                mine.remove(*number as usize);
                titles
            }
            [Variant::String(deed), Variant::Int(number), Variant::String(name), titles]
                if deed == "name" =>
            {
                let scheme: &mut Scheme = &mut mine[*number as usize];
                scheme.rename(name);
                titles
            }
            [_, Variant::String(code), Variant::Int(page), titles] => {
                let scheme = Scheme::decode(code).expect("код читается");
                let ours = match put(&mut mine, scheme) {
                    Kept::New(at) | Kept::Known(at) => at as i64,
                    Kept::Full => -1,
                };
                assert_eq!(ours, *page, "дело {i}: {step:?}");
                titles
            }
            _ => panic!("дело {step:?}"),
        };
        let ours = words(mine.iter().map(|scheme| &scheme.title));
        assert_eq!(ours, *titles, "дело {i}");
    }
    steps.len()
}

fn words<'a>(words: impl IntoIterator<Item = &'a String>) -> Variant {
    words.into_iter().cloned().map(Variant::String).collect()
}
