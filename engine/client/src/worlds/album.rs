//! Наброски мастерской. На телефоне доступна только папка этой версии.
use super::godot_folders;
use mur_glitch_core::editor::sketches::Album;
#[cfg(windows)]
use std::os::windows::fs::MetadataExt;
use std::{fs::File, io::Read, path::Path};

// Ограничиваем чтение с диска так же, как для файла мира (Save.BUNDLE_MAX_BYTES).
const LIMIT: u64 = 64 * 1024 * 1024;
const FILE: &str = "sketches.cfg";
const TEMP: &str = "sketches.cfg.tmp";

/// Сначала свой альбом, затем нынешняя и прежняя папки профиля Godot.
/// Как в Profile.fetch, даже пустой альбом главнее временного файла.
pub(crate) fn read_album(own: &Path, godot: Option<&Path>) -> Album {
    std::iter::once(own.to_owned())
        .chain(godot_folders(godot))
        .find_map(|dir| read(&dir.join(FILE)).or_else(|| read(&dir.join(TEMP))))
        .unwrap_or_default()
}

fn read(path: &Path) -> Option<Album> {
    let info = path.symlink_metadata().ok()?;
    if !info.is_file() || info.len() > LIMIT {
        return None;
    }
    #[cfg(windows)]
    if info.file_attributes() & 0x400 != 0 {
        return None; // Точка повторной обработки.
    }
    // Если файл ещё пишется, не принимаем его начало за готовый альбом.
    let mut bytes = Vec::new();
    let file = File::open(path).ok()?;
    file.take(info.len() + 1).read_to_end(&mut bytes).ok()?;
    if bytes.len() as u64 != info.len() {
        return None;
    }
    Album::read(&bytes)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worlds::FOLDERS;
    use std::fs;

    fn sketch(id: i64) -> String {
        let b = "eJxjAgAAAwAD"; // Одна клетка из workshop_sketches.rs.
        format!(
            r#"[sketches]
list=[{{"id":{id},"w":1,"h":1,"tiles":"{b}","fluid":"{b}","sheath":"{b}"}}]
"#
        )
    }

    #[test]
    fn local_then_current_then_old_without_merging_or_writing() {
        let dir = std::env::temp_dir().join(format!("mur-album-{}", std::process::id()));
        let own = dir.join("worlds");
        let [current, old] = FOLDERS.map(|name| dir.join(name));
        let load = || read_album(&own, Some(&dir));
        assert!(load().entries().is_empty());
        assert!(!dir.exists());
        for (i, folder) in [&old, &current, &own].into_iter().enumerate() {
            fs::create_dir_all(folder).unwrap();
            let id = i as i64 + 1;
            fs::write(folder.join(FILE), sketch(id)).unwrap();
            let album = load();
            assert_eq!(album.entries().len(), 1);
            assert!(album.find(id).is_some());
        }
        assert!(read_album(&own, None).find(3).is_some());
        assert_eq!(fs::read_to_string(old.join(FILE)).unwrap(), sketch(1));
        assert_eq!(fs::read_to_string(current.join(FILE)).unwrap(), sketch(2));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn temporary_file_recovers_a_missing_or_broken_album_only() {
        let dir = std::env::temp_dir().join(format!("mur-album-tmp-{}", std::process::id()));
        let current = dir.join(FOLDERS[0]);
        let old = dir.join(FOLDERS[1]);
        fs::create_dir_all(&current).unwrap();
        fs::create_dir_all(&old).unwrap();
        fs::write(old.join(FILE), sketch(1)).unwrap();
        fs::write(current.join(TEMP), sketch(2)).unwrap();
        let load = || read_album(&dir.join("worlds"), Some(&dir));
        assert!(load().find(2).is_some());
        fs::write(current.join(FILE), "[sketches]\nlist=[{").unwrap();
        assert!(load().find(2).is_some());
        fs::write(current.join(FILE), "[sketches]\nlist=[]").unwrap();
        assert!(load().entries().is_empty());
        assert_eq!(fs::read_to_string(current.join(TEMP)).unwrap(), sketch(2));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn skips_directories_oversized_files_and_links() {
        let dir = std::env::temp_dir().join(format!("mur-album-skip-{}", std::process::id()));
        let path = dir.join(FILE);
        fs::create_dir_all(&path).unwrap();
        assert!(read(&path).is_none());
        fs::remove_dir(&path).unwrap();
        File::create_new(&path).unwrap().set_len(LIMIT + 1).unwrap();
        assert!(read(&path).is_none());
        #[cfg(unix)]
        {
            fs::remove_file(&path).unwrap();
            fs::write(dir.join(TEMP), sketch(1)).unwrap();
            std::os::unix::fs::symlink(TEMP, &path).unwrap();
            assert!(read(&path).is_none());
        }
        fs::remove_dir_all(dir).unwrap();
    }
}
