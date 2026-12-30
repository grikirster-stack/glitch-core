//! Проверка файла мира для его автора (docs/world-packs.md): `mur-server --pack-check=файл`. Мир строится, и автор читает
//! ошибки, поправки и сводку, а с `--pack-preview` получает и карту. Флаги и ответ — как у сервера на Godot: по строке
//! `PACK_REPORT` файл правит модель (tools/worldsmith).

use crate::{worlds, WARDEN};
use mur_glitch_core::{
    godot::{Dictionary, Variant},
    world::{Review, WorldFile},
};
use std::{fs, path::PathBuf};

const FILE: &str = "--pack-check=";
const MAP: &str = "--pack-preview=";
const SEED: &str = "--seed=";
const REFERENCE: &str = "--pack-reference";

/// О чём спросили.
#[derive(Clone, Debug, PartialEq)]
pub enum Question {
    /// Справка: всё, на что можно сослаться в файле.
    Reference,
    /// Что не так в этом файле и какой мир из него выйдет.
    File {
        name: String,
        /// Куда положить карту.
        map: Option<PathBuf>,
        seed: Option<i64>,
    },
}

/// Что сервер ответил автору.
#[derive(Clone, Debug, PartialEq)]
pub struct Answer {
    pub lines: Vec<String>,
    /// Поднимется ли мир.
    pub is_fine: bool,
}

fn table<const N: usize>(fields: [(&str, Variant); N]) -> Variant {
    let fields = fields.map(|(name, value)| (Variant::from(name), value));
    Variant::Dictionary(Dictionary(fields.into()))
}

fn list(lines: &[String]) -> Variant {
    lines.iter().map(|line| &**line).collect()
}

impl Question {
    /// `Ok(None)` — о файле мира не спрашивали. `Err` — спросили, но непонятно.
    pub fn read(args: &[String]) -> Result<Option<Self>, String> {
        if args.iter().any(|arg| arg == REFERENCE) {
            return Ok(Some(Self::Reference));
        }
        let value = |key| args.iter().find_map(|arg| arg.strip_prefix(key));
        let Some(name) = value(FILE) else {
            return Ok(None);
        };
        let seed = value(SEED).map(|seed| seed.trim().parse().map_err(|_| seed));
        Ok(Some(Self::File {
            name: name.into(),
            map: value(MAP)
                .filter(|path| !path.is_empty())
                .map(PathBuf::from),
            seed: seed
                .transpose()
                .map_err(|seed| format!("--seed: не понимаю «{seed}»"))?,
        }))
    }

    /// `lot` — случайный сид: он нужен, если его не назвали ни автор файла, ни тот, кто проверяет.
    pub fn answer(&self, lot: i64) -> Answer {
        let (name, map, seed) = match self {
            Self::Reference => {
                return Answer {
                    lines: vec![WorldFile::reference().to_json()],
                    is_fine: true,
                }
            }
            Self::File { name, map, seed } => (name, map, seed),
        };
        let text = worlds::text(name);
        let review = match &text {
            Ok(text) => Review::of(text),
            Err(why) => Review {
                errors: vec![why.clone()],
                warnings: Vec::new(),
            },
        };
        let mut lines = worlds::remarks(&review);
        let file = text.ok().filter(|_| review.is_fine());
        let Some(file) = file.and_then(|text| WorldFile::read(&text)) else {
            let report = table([
                ("ok", false.into()),
                ("errors", list(&review.errors)),
                ("warnings", list(&review.warnings)),
            ]);
            lines.push(format!("PACK_REPORT {}", report.to_json()));
            return Answer {
                lines,
                is_fine: false,
            };
        };
        lines.push(format!("МИР: «{}» ({name})", file.title));
        let seed = seed.or(file.seed).unwrap_or(lot);
        let mut world = file.found(seed, WARDEN);
        let mut report = table([
            ("ok", true.into()),
            ("errors", list(&[])),
            ("warnings", list(&review.warnings)),
            ("title", (&*file.title).into()),
            ("file", (&**name).into()),
            ("seed", seed.into()),
            ("biome", world.land.biome.id().into()),
            ("world", file.report(&mut world)),
        ]);
        if let Some(path) = map {
            let written = fs::write(path, file.map(&mut world));
            let shown = match written {
                Ok(()) => path.display().to_string(),
                Err(error) => format!("не записана: {error}"),
            };
            report.set("preview", &*shown);
        }
        lines.push(format!("PACK_REPORT {}", report.to_json()));
        Answer {
            lines,
            is_fine: true,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(line: &str) -> Result<Option<Question>, String> {
        let args: Vec<String> = line.split_whitespace().map(String::from).collect();
        Question::read(&args)
    }

    /// Ответ и то, что стоит в его последней строке после `PACK_REPORT`.
    fn ask(question: &Question) -> (Answer, Variant) {
        let answer = question.answer(7);
        let report = answer.lines.last().unwrap().strip_prefix("PACK_REPORT ");
        let report = Variant::from_json(report.unwrap()).unwrap();
        (answer, report)
    }

    #[test]
    fn the_old_command_line_is_understood() {
        assert_eq!(read("--name=Мурград --max=8"), Ok(None));
        let file = read("--headless -- --pack-check=мой.json --pack-preview=мой.png --seed=31337");
        let asked = Question::File {
            name: "мой.json".into(),
            map: Some("мой.png".into()),
            seed: Some(31337),
        };
        assert_eq!(file, Ok(Some(asked)));
        assert_eq!(read("--pack-reference"), Ok(Some(Question::Reference)));
        assert!(read("--pack-check=мой.json --seed=много").is_err());
    }

    #[test]
    fn our_world_is_built_and_drawn() {
        let path = std::env::temp_dir().join(format!("mur-map-{}.png", std::process::id()));
        let question = Question::File {
            name: "murgrad".into(),
            map: Some(path.clone()),
            seed: Some(31337),
        };
        let (answer, report) = ask(&question);
        assert!(answer.is_fine && report.flag("ok", false));
        assert_eq!(answer.lines[0], "МИР: «Мурград» (murgrad)");
        assert_eq!(report.int("seed", 0), 31337);
        assert_eq!(report.text("biome", ""), "meadow");
        assert_eq!(report.text("preview", ""), path.display().to_string());
        let map = fs::read(&path).unwrap();
        let _ = fs::remove_file(path);
        assert!(map.starts_with(b"\x89PNG"));
        let world = report.get("world").unwrap();
        let keeper = world.get("keeper").unwrap();
        assert_eq!(keeper.text("name", ""), "Пончик");
        assert!(keeper.flag("placed", false));
        // Карту положить некуда — остальное автор всё равно узнает.
        let question = Question::File {
            name: "murgrad".into(),
            map: Some("нет/такой/папки/карта.png".into()),
            seed: Some(31337),
        };
        let (answer, report) = ask(&question);
        assert!(answer.is_fine);
        assert!(report.text("preview", "").starts_with("не записана: "));
    }

    #[test]
    fn a_file_with_a_mistake_is_not_built() {
        let path = std::env::temp_dir().join(format!("mur-check-{}.json", std::process::id()));
        let text = r#"{"format":"glitch-world/1","title":"Проба","карта":1,"npcs":[{"i":9}]}"#;
        fs::write(&path, text).unwrap();
        let name = path.display().to_string();
        let question = Question::File {
            name: name.clone(),
            map: None,
            seed: None,
        };
        let (answer, report) = ask(&question);
        let _ = fs::remove_file(path);
        assert!(!answer.is_fine && !report.flag("ok", true));
        let lines = [
            "МИР: ошибка: npcs: i — номер жителя 0..5",
            "МИР: предупреждение: неизвестный раздел «карта» — пропущен",
        ];
        assert_eq!(answer.lines[..2], lines);
        assert_eq!(report.list("errors").len(), 1);
        // И файла может не быть вовсе.
        let (answer, _) = ask(&question);
        assert!(!answer.is_fine && answer.lines[0].contains(&name));
    }

    #[test]
    fn the_reference_is_one_line_of_json() {
        let answer = Question::Reference.answer(0);
        let [line] = &answer.lines[..] else {
            panic!("одна строка");
        };
        let reference = Variant::from_json(line).unwrap();
        assert!(reference.list("items").len() > 150 && reference.list("tiles").len() > 40);
        assert_eq!(reference.list("npcs").len(), 6);
    }
}
