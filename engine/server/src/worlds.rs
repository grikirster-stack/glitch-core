//! Файл мира, с которым поднимают сервер (`--world=`, docs/world-packs.md).

use mur_glitch_core::world::WorldFile;
use std::fs;

/// Наши миры лежат в самой программе: обновился сервер — обновились и они. «Звёздного сада» здесь нет, его рецептов и
/// жителей ядро ещё не знает.
const OURS: [(&str, &str); 5] = [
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
];

/// Файл по имени нашего мира (`murgrad`), по адресу из игры на Godot (`res://worlds/murgrad.json`) или по пути на диске.
/// `Err` — чем он плох.
pub fn read(name: &str) -> Result<WorldFile, String> {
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
    let text = text.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let why = "файл мира не читается, или в нём свои рецепты, жители или рельеф, которых сервер ещё не понимает";
    WorldFile::read(&text).ok_or_else(|| format!("{name}: {why}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_world_is_named_like_in_the_old_server() {
        for name in ["murgrad", "murgrad.json", "res://worlds/murgrad.json"] {
            assert_eq!(read(name).unwrap().title, "Мурград", "{name}");
        }
        for (own, _) in OURS {
            assert!(read(own).is_ok(), "{own}");
        }
        let missing = read("res://worlds/star_garden.json").unwrap_err();
        assert!(missing.contains("murgrad, kosmosklon"), "{missing}");
        let garden = concat!(env!("CARGO_MANIFEST_DIR"), "/../../worlds/star_garden.json");
        assert!(read(garden).unwrap_err().contains("свои рецепты"));
        assert!(read("нет/такого.json").is_err());
    }

    #[test]
    fn a_file_from_the_disk_is_the_same_world_whatever_its_lines_end_with() {
        let path = std::env::temp_dir().join(format!("mur-world-{}.json", std::process::id()));
        let text = OURS[0].1.replace("\r\n", "\n").replace('\n', "\r\n");
        fs::write(&path, text).unwrap();
        let from_disk = read(path.to_str().unwrap()).unwrap();
        let _ = fs::remove_file(path);
        let world = from_disk.found(7, crate::WARDEN);
        let own = read("murgrad").unwrap().found(7, crate::WARDEN);
        assert_eq!(
            world.save().text("world_pack", "?"),
            own.save().text("world_pack", "")
        );
    }
}
