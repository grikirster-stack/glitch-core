//! Последняя версия файла мира в этом окне. Убрать пробу можно только при явном
//! возврате в мастерскую и только в том виде, в каком её создали.
#[cfg(unix)]
use std::os::unix::fs::MetadataExt;
#[cfg(windows)]
use std::os::windows::fs::MetadataExt;
use std::{
    fs,
    path::{Path, PathBuf},
    time::SystemTime,
};

#[derive(Clone, Debug)]
pub(crate) struct MapFile {
    path: PathBuf,
    bytes: Vec<u8>,
    stamp: Option<Stamp>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Stamp {
    len: u64,
    modified: SystemTime,
    #[cfg(unix)]
    identity: (u64, u64, i64, i64),
    #[cfg(windows)]
    created: SystemTime,
}

fn metadata(path: &Path) -> Option<fs::Metadata> {
    let info = path.symlink_metadata().ok()?;
    // В Windows к точкам повторной обработки относятся и ссылки на папки.
    #[cfg(windows)]
    if info.file_attributes() & 0x400 != 0 {
        return None;
    }
    (!info.is_symlink()).then_some(info)
}

fn stamp(path: &Path) -> Option<Stamp> {
    if !super::is_own(path) || !metadata(path.parent()?)?.is_dir() {
        return None;
    }
    let file = metadata(path)?;
    if !file.is_file() || file.permissions().readonly() {
        return None;
    }
    #[cfg(unix)]
    if file.nlink() != 1 {
        return None;
    }
    Some(Stamp {
        len: file.len(),
        modified: file.modified().ok()?,
        #[cfg(unix)]
        identity: (file.dev(), file.ino(), file.ctime(), file.ctime_nsec()),
        #[cfg(windows)]
        created: file.created().ok()?,
    })
}

impl MapFile {
    /// Передаём именно те байты, которые прочитали или успешно записали.
    pub(crate) fn new(path: &Path, bytes: Vec<u8>) -> Self {
        Self {
            path: path.to_owned(),
            stamp: stamp(path).filter(|s| s.len == bytes.len() as u64),
            bytes,
        }
    }

    pub(crate) fn bytes(&self) -> &[u8] {
        &self.bytes
    }

    pub(crate) fn path(&self) -> &Path {
        &self.path
    }

    pub(crate) fn unchanged(&self, path: &Path) -> bool {
        let Some(expected) = &self.stamp else {
            return false;
        };
        let same = || stamp(path).as_ref() == Some(expected);
        // Пока читали карту, другое окно могло заменить файл целиком.
        path.as_os_str() == self.path.as_os_str()
            && same()
            && fs::read(path).is_ok_and(|bytes| bytes == self.bytes)
            && same()
    }

    pub(crate) fn discard(self, own: &Path, path: &Path) -> bool {
        let Some(name) = path.file_name() else {
            return false;
        };
        if own.join(name).as_os_str() != path.as_os_str() {
            return false;
        }
        let Ok(_guard) = super::lock(own) else {
            return false;
        };
        // Другое окно могло уже войти в пробу, но ещё не записать мир.
        matches!(super::history::reserved(path), Ok(false))
            && !super::Favorites::read(own, None).has(path)
            && self.unchanged(path)
            && fs::remove_file(path).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const DATA: &[u8] = b"MGRW-trial";

    fn sample(name: &str) -> (PathBuf, PathBuf) {
        let dir = std::env::temp_dir().join(format!("mur-trial-{name}-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("s_Моя_карта.mgw");
        fs::write(&path, DATA).unwrap();
        (dir, path)
    }

    #[test]
    fn only_explicit_return_removes_the_unchanged_copy() {
        let (own, path) = sample("return");
        drop(MapFile::new(&path, DATA.to_vec()));
        let trial = MapFile::new(&path, DATA.to_vec());
        assert!(trial.unchanged(&path));
        assert!(trial.discard(&own, &path));
        assert!(!path.exists());
        fs::remove_file(own.join("worlds.lock")).unwrap();
        fs::remove_dir(own).unwrap();
    }

    #[test]
    fn a_star_in_a_second_window_keeps_the_trial_in_the_atlas() {
        let (own, path) = sample("favorite");
        let trial = MapFile::new(&path, DATA.to_vec());
        crate::worlds::Favorites::set(&own, None, &path, true).unwrap();
        assert!(!trial.discard(&own, &path));
        assert_eq!(fs::read(path).unwrap(), DATA);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn another_slot_folder_or_godot_file_is_never_discarded() {
        let (own, path) = sample("path");
        let other = own.join("s_Моя_карта_2.mgw");
        fs::write(&other, DATA).unwrap();
        assert!(!MapFile::new(&path, DATA.to_vec()).discard(&own, &other));
        assert!(!MapFile::new(&path, DATA.to_vec()).discard(own.parent().unwrap(), &path));
        let godot = own.join("save_s_Моя_карта.sav");
        fs::write(&godot, DATA).unwrap();
        assert!(!MapFile::new(&godot, DATA.to_vec()).discard(&own, &godot));
        for file in [path, other, godot] {
            assert_eq!(fs::read(file).unwrap(), DATA);
        }
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn both_the_bytes_and_the_file_stamp_must_match() {
        let (own, path) = sample("changed");
        let wrong = MapFile::new(&path, b"MGRW-other".to_vec());
        assert!(!wrong.discard(&own, &path));
        let trial = MapFile::new(&path, DATA.to_vec());
        let file = fs::File::options().write(true).open(&path).unwrap();
        file.set_modified(SystemTime::UNIX_EPOCH).unwrap();
        drop(file);
        assert!(!trial.unchanged(&path));
        assert!(!trial.discard(&own, &path));
        let trial = MapFile::new(&path, DATA.to_vec());
        fs::write(&path, b"MGRW-saved").unwrap();
        assert!(!trial.discard(&own, &path));
        assert_eq!(fs::read(&path).unwrap(), b"MGRW-saved");
        fs::remove_dir_all(own).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_replacement_with_the_same_time_and_bytes_or_a_link_is_kept() {
        let (own, path) = sample("replacement");
        let trial = MapFile::new(&path, DATA.to_vec());
        let time = path.metadata().unwrap().modified().unwrap();
        let other = own.join("other.mgw");
        fs::rename(&path, &other).unwrap();
        fs::write(&path, DATA).unwrap();
        fs::File::open(&path).unwrap().set_modified(time).unwrap();
        assert!(!trial.discard(&own, &path));
        fs::remove_file(&path).unwrap();
        std::os::unix::fs::symlink(&other, &path).unwrap();
        assert!(!MapFile::new(&path, DATA.to_vec()).discard(&own, &path));
        assert!(path.is_symlink());
        assert_eq!(fs::read(other).unwrap(), DATA);
        fs::remove_dir_all(own).unwrap();
    }
}
