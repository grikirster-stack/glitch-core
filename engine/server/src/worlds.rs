//! Файл мира, с которым поднимают сервер (`--world=`, docs/world-packs.md).

use mur_glitch_core::world::{Review, WorldFile};
use std::fs;

/// Наши миры лежат в самой программе: обновился сервер — обновились и они.
const OURS: [(&str, &str); 6] = [
    ("murgrad", include_str!("../../../worlds/murgrad.json")),
    (
        "kosmosklon",
        include_str!("../../../worlds/kosmosklon.json"),
    ),
    (
        "rubber_forest",
        include_str!("../../../worlds/rubber_forest.json"),
    ),
    (
        "clockwork_yard",
        include_str!("../../../worlds/clockwork_yard.json"),
    ),
    (
        "keeper_glade",
        include_str!("../../../worlds/keeper_glade.json"),
    ),
    (
        "star_garden",
        include_str!("../../../worlds/star_garden.json"),
    ),
];

/// Текст файла по имени нашего мира (`murgrad`), по адресу из игры на Godot (`res://worlds/murgrad.json`) или по пути на
/// диске. `Err` — почему не прочитался.
pub fn text(name: &str) -> Result<String, String> {
    let inner = name.strip_prefix("res://worlds/").unwrap_or(name);
    let inner = inner.strip_suffix(".json").unwrap_or(inner);
    let ours = OURS.iter().find(|(own, _)| *own == inner);
    let text = match ours {
        Some((_, text)) => text.to_string(),
        None if name.starts_with("res://") => {
            let ours: Vec<_> = OURS.iter().map(|(own, _)| *own).collect();
            let ours = ours.join(", ");
            return Err(format!(
                "{name}: в этом сервере такого мира нет, а есть {ours}"
            ));
        }
        None => fs::read_to_string(name).map_err(|error| format!("{name}: {error}"))?,
    };
    // Копию этого текста мир носит в сохранении, а под Windows те же строки кончаются иначе.
    Ok(text.trim_start_matches('\u{feff}').replace("\r\n", "\n"))
}

/// Что сказать автору о его файле. Слова — как у сервера на Godot.
pub fn remarks(review: &Review) -> Vec<String> {
    let errors = review.errors.iter();
    let errors = errors.map(|words| format!("МИР: ошибка: {words}"));
    let warnings = review.warnings.iter();
    let warnings = warnings.map(|words| format!("МИР: предупреждение: {words}"));
    errors.chain(warnings).collect()
}

/// Файл мира и что о нём сказать автору. `Err` — мир по нему не поднять, и почему.
pub fn read(name: &str) -> Result<(WorldFile, Vec<String>), String> {
    let text = text(name)?;
    let review = Review::of(&text);
    match WorldFile::read(&text) {
        Some(file) => Ok((file, remarks(&review))),
        None => Err(format!("{name}:\n{}", remarks(&review).join("\n"))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_world_is_named_like_in_the_old_server() {
        for name in ["murgrad", "murgrad.json", "res://worlds/murgrad.json"] {
            assert_eq!(read(name).unwrap().0.title, "Мурград", "{name}");
        }
        for (own, _) in OURS {
            let (_, remarks) = read(own).unwrap();
            assert!(remarks.is_empty(), "{own}: {remarks:?}");
        }
        let missing = read("res://worlds/moon_garden.json").err().unwrap();
        assert!(missing.contains("murgrad, kosmosklon"), "{missing}");
        assert!(read("нет/такого.json").is_err());
    }

    #[test]
    fn a_file_from_the_disk_is_the_same_world_whatever_its_lines_end_with() {
        let path = std::env::temp_dir().join(format!("mur-world-{}.json", std::process::id()));
        let text = OURS[0].1.replace("\r\n", "\n").replace('\n', "\r\n");
        fs::write(&path, text).unwrap();
        let (from_disk, _) = read(path.to_str().unwrap()).unwrap();
        let _ = fs::remove_file(path);
        let world = from_disk.found(7, crate::WARDEN);
        let own = read("murgrad").unwrap().0.found(7, crate::WARDEN);
        assert_eq!(
            world.save().text("world_pack", "?"),
            own.save().text("world_pack", "")
        );
    }

    #[test]
    fn a_broken_file_says_what_to_mend() {
        let path = std::env::temp_dir().join(format!("mur-broken-{}.json", std::process::id()));
        let text =
            r#"{"format":"glitch-world/1","title":"Проба","npcs":[{"i":9}],"rules":{"gravity":9}}"#;
        fs::write(&path, text).unwrap();
        let why = read(path.to_str().unwrap()).err().unwrap();
        let _ = fs::remove_file(path);
        assert!(
            why.contains("\nМИР: ошибка: npcs: i — номер жителя 0..5"),
            "{why}"
        );
        assert!(
            why.contains("\nМИР: предупреждение: rules.gravity = 9: "),
            "{why}"
        );
    }
}
