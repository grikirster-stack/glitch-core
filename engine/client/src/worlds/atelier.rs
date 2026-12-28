//! Вышивка этой версии. Профиль Godot и общие настройки только читаем.
use super::{godot_folders, settings};
use mur_glitch_core::{atelier::Atelier, godot::ConfigFile};
use std::{
    fs::{self, File},
    hash::{BuildHasher, RandomState},
    io::{self, Write},
    path::Path,
};

const FILE: &str = "atelier.cfg";
const LOCK: &str = "atelier.lock";

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Не удалось прочитать вышивку")
}

fn parse(bytes: &[u8]) -> io::Result<ConfigFile> {
    ConfigFile::parse(bytes).map_err(|_| invalid())
}

fn read(path: &Path, local: bool) -> io::Result<Option<ConfigFile>> {
    match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
        Ok(info) if info.is_file() && (!local || info.len() <= 4096) => (),
        _ => return Err(invalid()),
    }
    let bytes = fs::read(path)?;
    let config = parse(&bytes)?;
    // В своём файле не затираем оборванный рисунок, дубликаты или поля будущей версии.
    if local && Atelier::read(&config).text().as_bytes() != bytes {
        return Err(invalid());
    }
    Ok(Some(config))
}

fn original(godot: Option<&Path>) -> io::Result<ConfigFile> {
    for folder in godot_folders(godot) {
        // Как Profile.fetch, при обрыве записи в Godot смотрим соседний .tmp.
        let main = match read(&folder.join("profile.cfg"), false) {
            Ok(Some(profile)) => return Ok(profile),
            other => other,
        };
        if let Some(profile) = read(&folder.join("profile.cfg.tmp"), false)? {
            return Ok(profile);
        }
        let _ = main?;
    }
    Ok(ConfigFile::default())
}

/// В профиль попадают только рисунки, гардероб и катушки. Нитки света,
/// блеск и фартук работников остаются из исходных разделов.
pub(super) fn cover(own: &Path, config: &mut ConfigFile) -> io::Result<()> {
    if let Some(saved) = read(&own.join(FILE), true)? {
        let mut local = Atelier::read(&saved);
        local.keep_unlocks(&Atelier::read(config));
        local.write(config);
    }
    Ok(())
}

pub(crate) fn load(own: &Path, godot: Option<&Path>) -> io::Result<Atelier> {
    let mut config = original(godot)?;
    let legacy = Atelier::read(&config);
    config.cover(parse(&settings(own)?)?);
    let mut base = Atelier::read(&config);
    base.keep_unlocks(&legacy);
    base.write(&mut config);
    cover(own, &mut config)?;
    Ok(Atelier::read(&config))
}

pub(crate) fn save(
    own: &Path,
    godot: Option<&Path>,
    before: &Atelier,
    after: &Atelier,
) -> io::Result<()> {
    fs::create_dir_all(own)?;
    let lock = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(own.join(LOCK))?;
    lock.try_lock()?;

    // Пока рисовали, в Godot могли купить катушку или открыть новый наряд.
    // Изменение уже открытого рисунка в другом окне требует перечитать его.
    let current = load(own, godot)?;
    let mut expected = before.clone();
    expected.keep_unlocks(&current);
    if current != expected {
        return Err(io::Error::other("Вышивка изменилась в другом окне"));
    }
    let mut next = after.clone();
    next.keep_unlocks(&current);
    let text = next.text();
    let id = RandomState::new().hash_one(&text);
    let temp = own.join(format!("atelier-{id:016x}.new"));
    let mut file = File::create_new(&temp)?;
    let result = (|| {
        file.write_all(text.as_bytes())?;
        file.sync_all()?;
        drop(file);
        let verified = read(&temp, true)?.ok_or_else(invalid)?;
        if Atelier::read(&verified) != next {
            return Err(invalid());
        }
        fs::rename(&temp, own.join(FILE))
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::atelier::Canvas::{Chest, Hat};
    use std::path::PathBuf;

    fn folder() -> PathBuf {
        let id = RandomState::new().hash_one(std::process::id());
        std::env::temp_dir().join(format!("mur-atelier-{id:016x}"))
    }

    #[test]
    fn the_first_drawing_needs_no_profile_and_covers_only_the_wardrobe() {
        let own = folder();
        let blank = load(&own, None).unwrap();
        assert!(!own.exists());
        let mut drawn = blank.clone();
        assert_eq!(drawn.paint(Chest, 55, 15), Ok(true));
        assert_eq!(drawn.paint(Hat, 31, 4), Ok(true));
        save(&own, None, &blank, &drawn).unwrap();
        assert_eq!(load(&own, None).unwrap(), drawn);
        let mut config =
            parse(b"[atelier]\ncrew=2\nlight=129\nshine=5\n[access]\nsound=0\n").unwrap();
        let other = config.clone();
        cover(&own, &mut config).unwrap();
        assert_eq!(Atelier::read(&config), drawn);
        for (section, key, value) in other.values {
            assert_eq!(config.get(&section, &key), Some(&value));
        }
        save(&own, None, &drawn, &blank).unwrap();
        assert_eq!(load(&own, None).unwrap(), blank);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn a_new_outfit_and_spools_survive_an_edit_in_progress() {
        let root = folder();
        let own = root.join("worlds");
        let [current, old] = crate::worlds::FOLDERS.map(|name| root.join(name));
        for dir in [&own, &old, &current] {
            fs::create_dir_all(dir).unwrap();
        }
        let open = || load(&own, Some(&root)).unwrap();
        fs::write(old.join("profile.cfg"), "[atelier]\nspools=1\n").unwrap();
        assert_eq!(open().spools(), 1);
        let temp = current.join("profile.cfg.tmp");
        fs::write(&temp, "[atelier]\nspools=2\n").unwrap();
        assert_eq!(open().spools(), 2);
        let settings = own.join(crate::worlds::SETTINGS);
        let local = format!("[atelier]\nhat=\"7{}\"\nlight=4\n", "0".repeat(31));
        fs::write(&settings, &local).unwrap();
        let initial = open();
        assert_eq!(initial.cells(Hat)[0], 7);
        let mut first = initial.clone();
        first.paint(Chest, 1, 3).unwrap();
        save(&own, Some(&root), &initial, &first).unwrap();
        let mut next = first.clone();
        next.paint(Chest, 0, 5).unwrap();
        let path = current.join("profile.cfg");
        let added = format!(
            "[atelier]\nspools=3\noutfits=2\nwardrobe=[\"\", \"a{}\"]\n",
            "0".repeat(55)
        );
        fs::write(&path, &added).unwrap();
        save(&own, Some(&root), &first, &next).unwrap();
        let mut saved = open();
        assert_eq!((saved.spools(), saved.outfits()), (3, 2));
        assert_eq!(saved.cells(Chest), next.cells(Chest));
        assert!(saved.wear(1));
        assert_eq!(saved.cells(Chest)[0], 10);
        assert_eq!(saved.cells(Hat)[0], 7);
        assert_eq!(fs::read_to_string(path).unwrap(), added);
        assert_eq!(fs::read_to_string(settings).unwrap(), local);
        assert_eq!(load(&own, None).unwrap().outfits(), 2);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_lock_a_stale_drawing_or_an_unknown_field_prevents_replacement() {
        let own = folder();
        let blank = load(&own, None).unwrap();
        let mut mine = blank.clone();
        mine.paint(Chest, 2, 4).unwrap();
        save(&own, None, &blank, &mine).unwrap();
        let replace = || save(&own, None, &mine, &blank);
        let lock = File::options()
            .read(true)
            .write(true)
            .open(own.join(LOCK))
            .unwrap();
        lock.try_lock().unwrap();
        assert!(replace().is_err());
        drop(lock);
        assert!(save(&own, None, &blank, &blank).is_err());
        assert_eq!(load(&own, None).unwrap(), mine);
        let path = own.join(FILE);
        for text in [mine.text() + "crew=2\n", "[atelier]\nchest=\"".into()] {
            fs::write(&path, &text).unwrap();
            assert!(load(&own, None).is_err());
            assert!(replace().is_err());
            assert_eq!(fs::read_to_string(&path).unwrap(), text);
        }
        fs::remove_dir_all(own).unwrap();
    }
}
