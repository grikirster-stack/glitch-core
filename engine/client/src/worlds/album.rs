//! Наброски мастерской. На телефоне доступна только папка этой версии.
use super::godot_folders;
use mur_glitch_core::{
    editor::sketches::Album,
    godot::{ConfigFile, Variant},
};
#[cfg(windows)]
use std::os::windows::fs::MetadataExt;
use std::{
    fs::{self, File},
    io::{self, Read, Write},
    path::Path,
};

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
    Album::read(&read_bytes(path)?)
}

fn read_bytes(path: &Path) -> Option<Vec<u8>> {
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
    Some(bytes)
}

/// Пишем только в свою папку. Первое сохранение переносит весь прочитанный
/// альбом из профиля Godot. Черновик Godot (.cfg.tmp) при этом не трогаем.
pub(crate) fn write_album(own: &Path, previous: &Album, next: &Album) -> io::Result<()> {
    let invalid = || {
        io::Error::new(
            io::ErrorKind::InvalidData,
            "Альбом изменился или не читается",
        )
    };
    let bytes = next.encode();
    if bytes.len() as u64 > LIMIT || !Album::read(&bytes).is_some_and(|a| a.encode() == bytes) {
        return Err(invalid());
    }

    fs::create_dir_all(own)?;
    let path = own.join(FILE);
    // Писатели одной и той же игры проверяют состояние после захвата файла.
    let temp = own.join("sketches.cfg.new");
    let mut file = File::create_new(&temp)?;
    let result = (|| {
        match path.symlink_metadata() {
            Ok(_) => {
                let raw = read_bytes(&path).ok_or_else(invalid)?;
                let saved = Album::read(&raw).ok_or_else(invalid)?;
                if saved.encode() != previous.encode() {
                    return Err(invalid());
                }
                // Не затираем неизвестные разделы, дубликаты или наброски
                // будущей версии, которые чтение для показа могло пропустить.
                let config = ConfigFile::parse(&raw).map_err(|_| invalid())?;
                let list = config
                    .get("sketches", "list")
                    .and_then(Variant::as_array)
                    .ok_or_else(invalid)?;
                if config.values.len() != 1 || list.len() != saved.entries().len() {
                    return Err(invalid());
                }
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => (),
            Err(e) => return Err(e),
        }
        file.write_all(&bytes)?;
        file.sync_all()?;
        drop(file);
        if read_bytes(&temp).as_ref() != Some(&bytes) {
            return Err(invalid());
        }
        fs::rename(&temp, &path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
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

    #[test]
    fn copying_a_godot_album_only_updates_our_file_and_refuses_a_stale_writer() {
        let home = std::env::temp_dir().join(format!("mur-album-save-{}", std::process::id()));
        let own = home.join("worlds");
        let godot = home.join(FOLDERS[0]);
        fs::create_dir_all(&godot).unwrap();
        fs::write(godot.join(FILE), sketch(7)).unwrap();
        let base = read_album(&own, Some(&home));
        let mut next = base.clone();
        assert!(next.rename(7, "Свет"));
        write_album(&own, &base, &next).unwrap();
        assert_eq!(fs::read_to_string(godot.join(FILE)).unwrap(), sketch(7));
        assert_eq!(
            read_album(&own, None).find(7).unwrap().text("title", ""),
            "Свет"
        );
        assert!(write_album(&own, &base, &base).is_err());
        assert_eq!(fs::read(own.join(FILE)).unwrap(), next.encode());
        assert!(!own.join("sketches.cfg.new").exists());
        assert!(write_album(&own, &next, &base).is_ok());
        fs::remove_dir_all(home).unwrap();
    }

    #[test]
    fn unreadable_and_partly_readable_albums_survive_a_copy_attempt() {
        let own = std::env::temp_dir().join(format!("mur-album-error-{}", std::process::id()));
        fs::create_dir_all(&own).unwrap();
        for broken in [
            "[sketches]\nlist=[",
            "[sketches]\nlist=[{}]",
            "[future]\nversion=2",
        ] {
            fs::write(own.join(FILE), broken).unwrap();
            let album = read_album(&own, None);
            assert!(write_album(&own, &album, &album).is_err());
            assert_eq!(fs::read_to_string(own.join(FILE)).unwrap(), broken);
        }
        fs::remove_dir_all(own).unwrap();
    }
}
