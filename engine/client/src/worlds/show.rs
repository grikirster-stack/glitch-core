//! Показ оставляет в профиле число благодарностей и открытые схемы.
//! У старой игры свой счёт, здесь пишем только прибавку этой версии.
use super::{atelier, write_local};
use mur_glitch_core::{
    atelier::{guides::WorldGuides, show::Score},
    godot::ConfigFile,
};
use std::{fs, io, path::Path};

const FILE: &str = "show.cfg";

fn read(own: &Path) -> io::Result<Score> {
    let path = own.join(FILE);
    let invalid = || io::Error::other("Не удалось прочитать счёт модельера");
    match path.symlink_metadata() {
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(Score::default()),
        Err(err) => return Err(err),
        Ok(info) if info.is_file() && info.len() <= 4096 => (),
        _ => return Err(invalid()),
    }
    let bytes = fs::read(path)?;
    let score = Score::read(&ConfigFile::parse(&bytes).map_err(|_| invalid())?);
    if score.text().as_bytes() != bytes {
        return Err(invalid());
    }
    Ok(score)
}

pub(super) fn total(own: &Path, original: &ConfigFile) -> Score {
    let mut score = Score::read(original);
    if let Ok(local) = read(own) {
        score.add(local.thanks);
        for id in local.guides.biomes() {
            score.award(id);
        }
    }
    score
}

/// Под одной блокировкой с вышивкой перечитываем счёт. Два одновременных
/// показа дают благодарности обоим окнам, но новая схема открывается один раз.
pub(crate) fn record(own: &Path, godot: Option<&Path>, gain: Score) -> io::Result<WorldGuides> {
    let _guard = atelier::lock(own)?;
    let known = WorldGuides::read(&atelier::load_config(own, godot)?);
    let mut score = read(own)?;
    score.add(gain.thanks);
    let mut fresh = WorldGuides::default();
    for id in gain.guides.biomes() {
        if !known.biomes().any(|name| name == id) && score.award(id) {
            fresh.unlock(id);
        }
    }
    write_local(own, FILE, &score.text())?;
    Ok(fresh)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::hash::{BuildHasher, RandomState};

    #[test]
    fn two_shows_and_a_recovered_profile_do_not_repeat_the_same_award() {
        let root = std::env::temp_dir().join(format!(
            "mur-show-{:016x}",
            RandomState::new().hash_one(std::process::id())
        ));
        let legacy = root.join(crate::worlds::FOLDERS[0]);
        let own = root.join("worlds");
        fs::create_dir_all(&legacy).unwrap();
        let cfg = legacy.join("profile.cfg.tmp");
        let body = "[atelier]\nthanks=3\nworld_guides=[\"meadow\"]\n";
        fs::write(&cfg, body).unwrap();
        let mut gain = Score::default();
        gain.add(6);
        gain.award("meadow");
        gain.award("snow");
        let viewer = || atelier::for_editor(&own, Some(&root)).unwrap().score;
        assert_eq!(viewer().thanks, 3);
        let lock = atelier::lock(&own).unwrap();
        assert!(record(&own, Some(&root), gain).is_err());
        drop(lock);
        assert_eq!(
            record(&own, Some(&root), gain)
                .unwrap()
                .biomes()
                .collect::<Vec<_>>(),
            ["snow"]
        );
        assert_eq!(
            record(&own, Some(&root), gain).unwrap(),
            WorldGuides::default()
        );
        let next = viewer();
        assert_eq!(next.thanks, 15);
        assert_eq!(next.guides.biomes().collect::<Vec<_>>(), ["meadow", "snow"]);
        assert_eq!(fs::read_to_string(cfg).unwrap(), body);
        let path = own.join(FILE);
        fs::write(&path, "[atelier]\nthanks=").unwrap();
        assert!(record(&own, Some(&root), gain).is_err());
        assert_eq!(fs::read_to_string(path).unwrap(), "[atelier]\nthanks=");
        fs::remove_dir_all(root).unwrap();
    }
}
