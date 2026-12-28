//! Звёздочки миров. У каждой папки Godot свой saves.cfg. Изменения храним
//! у себя, не меняя ни эти файлы, ни время записи самих миров.
use super::{godot_folders, history::checked, is_own, lock, slot, FOLDERS};
use mur_glitch_core::godot::{ConfigFile, Variant};
use std::{
    collections::BTreeSet,
    fs::{self, File, Metadata},
    io::{self, Write},
    path::{Path, PathBuf},
};

const FILE: &str = "favorites.cfg";
const LOCAL: &str = "rust";

#[derive(Default)]
pub(crate) struct Favorites(BTreeSet<PathBuf>);

/// В файле ключи относительные: rust/s_Имя.mgw, Мур-Глитч/save_s_Имя.sav.
/// Снятая в этой версии звезда не должна проявляться снова при каждом входе.
#[derive(Default)]
struct Changes {
    added: BTreeSet<String>,
    removed: BTreeSet<String>,
}

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Не удалось изменить избранное")
}

fn folders<'a>(
    own: &Path,
    godot: Option<&'a Path>,
) -> impl Iterator<Item = (&'static str, PathBuf)> + 'a {
    let godot = godot.filter(|dir| checked(dir, Metadata::is_dir).is_ok_and(|v| v.is_some()));
    let originals = FOLDERS.into_iter().zip(godot_folders(godot));
    std::iter::once((LOCAL, own.to_owned())).chain(originals)
}

fn valid(key: &str) -> bool {
    let Some((source, name)) = key.split_once('/') else {
        return false;
    };
    if name.contains(['/', '\\', ':']) || name.chars().any(char::is_control) {
        return false;
    }
    let path = Path::new(name);
    let folder_ok = if is_own(path) {
        source == LOCAL
    } else {
        FOLDERS.contains(&source)
    };
    folder_ok && slot(path).is_some()
}

pub(super) fn inherited(folder: &Path) -> Vec<String> {
    let path = folder.join("saves.cfg");
    if !matches!(checked(&path, Metadata::is_file), Ok(Some(_))) {
        return Vec::new();
    }
    let config = fs::read(path)
        .ok()
        .and_then(|bytes| ConfigFile::parse(&bytes).ok());
    match config.as_ref().and_then(|cfg| cfg.get("saves", "fav")) {
        Some(Variant::PackedStringArray(slots)) => slots.clone(),
        _ => Vec::new(),
    }
}

impl Favorites {
    pub(crate) fn read(own: &Path, godot: Option<&Path>) -> Self {
        let changes = Changes::read(own).unwrap_or_default();
        let mut paths = BTreeSet::new();
        for (source, folder) in folders(own, godot) {
            if !matches!(checked(&folder, Metadata::is_dir), Ok(Some(_))) {
                continue;
            }
            let prefix = format!("{source}/");
            let mut add = |name: &str| {
                let path = folder.join(name);
                if matches!(checked(&path, Metadata::is_file), Ok(Some(_))) {
                    paths.insert(path);
                }
            };
            if source != LOCAL {
                for id in inherited(&folder) {
                    let name = format!("save_{id}.sav");
                    let key = format!("{prefix}{name}");
                    if valid(&key) && !changes.removed.contains(&key) {
                        add(&name);
                    }
                }
            }
            for key in &changes.added {
                if let Some(name) = key.strip_prefix(&prefix) {
                    add(name);
                }
            }
        }
        Self(paths)
    }

    pub(crate) fn has(&self, path: &Path) -> bool {
        self.0.contains(path)
    }

    pub(crate) fn set(own: &Path, godot: Option<&Path>, path: &Path, on: bool) -> io::Result<()> {
        let _guard = lock(own)?;
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or_else(invalid)?;
        let (source, folder) = folders(own, godot)
            .find(|(_, dir)| dir.join(name).as_os_str() == path.as_os_str())
            .ok_or_else(invalid)?;
        let key = format!("{source}/{name}");
        if !valid(&key) {
            return Err(invalid());
        }
        checked(&folder, Metadata::is_dir)?.ok_or_else(invalid)?;
        checked(path, Metadata::is_file)?.ok_or_else(invalid)?;
        let mut changes = Changes::read(own)?;
        let id = slot(path).ok_or_else(invalid)?;
        let original = source != LOCAL && inherited(&folder).iter().any(|s| s == id);
        let before = changes.added.contains(&key) || original && !changes.removed.contains(&key);
        if on == before {
            return Ok(());
        }
        changes.added.remove(&key);
        changes.removed.remove(&key);
        if on && !original {
            changes.added.insert(key);
        } else if !on && original {
            changes.removed.insert(key);
        }
        changes.write(own)
    }

    /// «Заново» уже держит замок и перенесло прежний мир вместе с историей.
    /// У новой мастерской с тем же номером будет своя звёздочка.
    pub(super) fn clear_locked(own: &Path, path: &Path) -> io::Result<()> {
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or_else(invalid)?;
        let key = format!("{LOCAL}/{name}");
        let mut changes = Changes::read(own)?;
        if !valid(&key)
            || own.join(name).as_os_str() != path.as_os_str()
            || checked(path, Metadata::is_file)?.is_some()
        {
            return Err(invalid());
        }
        if changes.added.remove(&key) {
            changes.write(own)?;
        }
        Ok(())
    }
}

impl Changes {
    fn read(own: &Path) -> io::Result<Self> {
        checked(own, Metadata::is_dir)?;
        let path = own.join(FILE);
        if checked(&path, Metadata::is_file)?.is_none() {
            return Ok(Self::default());
        }
        let bytes = fs::read(path)?;
        let cfg = ConfigFile::parse(&bytes).map_err(|_| invalid())?;
        let keys = |key| match cfg.get("saves", key) {
            Some(Variant::PackedStringArray(values)) if values.iter().all(|v| valid(v)) => {
                Ok(values.iter().cloned().collect::<BTreeSet<_>>())
            }
            _ => Err(invalid()),
        };
        let changes = Self {
            added: keys("fav")?,
            removed: keys("removed")?,
        };
        // Не перепишем оборванный файл, дубликаты или настройки из будущей версии.
        if !changes.added.is_disjoint(&changes.removed) || changes.text().as_bytes() != bytes {
            return Err(invalid());
        }
        Ok(changes)
    }

    fn text(&self) -> String {
        let mut cfg = ConfigFile::default();
        for (key, keys) in [("fav", &self.added), ("removed", &self.removed)] {
            cfg.set(
                "saves",
                key,
                Variant::PackedStringArray(keys.iter().cloned().collect()),
            );
        }
        cfg.text()
    }

    fn write(&self, own: &Path) -> io::Result<()> {
        let path = own.join(FILE);
        if self.added.is_empty() && self.removed.is_empty() {
            return fs::remove_file(path);
        }
        let text = self.text();
        let temp = path.with_extension(format!("{}.tmp", std::process::id()));
        let mut file = File::create_new(&temp)?;
        let result = (|| {
            file.write_all(text.as_bytes())?;
            file.sync_all()?;
            drop(file);
            if fs::read(&temp)? != text.as_bytes() {
                return Err(invalid());
            }
            checked(&path, Metadata::is_file)?;
            fs::rename(&temp, path)
        })();
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(tag: &str) -> (PathBuf, PathBuf, PathBuf) {
        let root = std::env::temp_dir().join(format!("mur-favs-{tag}-{}", std::process::id()));
        let own = root.join("worlds");
        let world = own.join("s_Холм.mgw");
        fs::create_dir_all(&own).unwrap();
        fs::write(&world, b"world").unwrap();
        (root, own, world)
    }

    #[test]
    fn three_slots_of_the_same_name_remain_independent() {
        let (root, own, local) = sample("names");
        let godot = Some(root.as_path());
        let cfg = "[saves]\n\nfav=PackedStringArray(\"s_Холм\")\n";
        let [new, old] = FOLDERS.map(|name| {
            let folder = root.join(name);
            fs::create_dir(&folder).unwrap();
            fs::write(folder.join("saves.cfg"), cfg).unwrap();
            let world = folder.join("save_s_Холм.sav");
            fs::write(&world, b"original").unwrap();
            world
        });
        let stars = Favorites::read(&own, godot);
        assert!(stars.has(&new) && stars.has(&old) && !stars.has(&local));
        Favorites::set(&own, godot, &new, false).unwrap();
        // Другое окно меняет свой мир, даже не видя в этот момент папок Godot.
        Favorites::set(&own, None, &local, true).unwrap();
        let stars = Favorites::read(&own, godot);
        assert!(!stars.has(&new) && stars.has(&old) && stars.has(&local));
        Favorites::set(&own, godot, &new, true).unwrap();
        Favorites::set(&own, godot, &local, false).unwrap();
        assert!(!own.join(FILE).exists());
        for dir in godot_folders(godot) {
            assert_eq!(fs::read_to_string(dir.join("saves.cfg")).unwrap(), cfg);
        }
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn no_file_for_an_absent_star_and_no_marks_for_foreign_slots() {
        let (root, own, local) = sample("paths");
        Favorites::set(&own, None, &local, false).unwrap();
        let folder = root.join(FOLDERS[0]);
        fs::create_dir(&folder).unwrap();
        let godot = Some(root.as_path());
        for path in [
            root.join("s_Холм.mgw"),
            folder.join("save_1@snow.sav"),
            folder.join("save_1~t1.sav"),
            own.join("settings.cfg"),
        ] {
            fs::write(&path, b"other").unwrap();
            assert!(Favorites::set(&own, godot, &path, true).is_err());
        }
        assert!(!own.join(FILE).exists());
        let world = folder.join("save_1.sav");
        fs::write(&world, b"original").unwrap();
        Favorites::set(&own, godot, &world, true).unwrap();
        assert!(Favorites::read(&own, godot).has(&world));
        assert!(!folder.join("saves.cfg").exists());
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn broken_settings_and_a_busy_temp_survive() {
        let (root, own, local) = sample("error");
        let file = own.join(FILE);
        for broken in ["[saves]\nfav=PackedStringArray(", "[saves]\nfav=123\n"] {
            fs::write(&file, broken).unwrap();
            assert!(Favorites::set(&own, None, &local, true).is_err());
            assert_eq!(fs::read_to_string(&file).unwrap(), broken);
        }
        fs::remove_file(&file).unwrap();
        let temp = file.with_extension(format!("{}.tmp", std::process::id()));
        fs::write(&temp, b"busy").unwrap();
        assert!(Favorites::set(&own, None, &local, true).is_err());
        assert_eq!(fs::read(temp).unwrap(), b"busy");
        assert!(!file.exists());
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn resetting_a_workshop_forgets_only_its_star_under_the_same_lock() {
        let (root, own, other) = sample("reset");
        let slot = own.join("s_Мастерская_1.mgw");
        fs::write(&slot, b"old").unwrap();
        Favorites::set(&own, None, &slot, true).unwrap();
        Favorites::set(&own, None, &other, true).unwrap();
        {
            let _guard = lock(&own).unwrap();
            assert!(Favorites::clear_locked(&own, &slot).is_err());
            fs::rename(&slot, root.join("old.mgw")).unwrap();
            Favorites::clear_locked(&own, &slot).unwrap();
        }
        fs::write(&slot, b"new").unwrap();
        let stars = Favorites::read(&own, None);
        assert!(stars.has(&other) && !stars.has(&slot));
        fs::remove_dir_all(root).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn refuses_links_to_worlds_and_settings() {
        use std::os::unix::fs::symlink;
        let (root, own, local) = sample("links");
        let link = own.join("elsewhere.mgw");
        symlink(&local, &link).unwrap();
        assert!(Favorites::set(&own, None, &link, true).is_err());
        symlink(&local, own.join(FILE)).unwrap();
        assert!(Favorites::set(&own, None, &local, true).is_err());
        assert_eq!(fs::read(local).unwrap(), b"world");
        fs::remove_dir_all(root).unwrap();
    }
}
