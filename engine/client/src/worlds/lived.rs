//! Прожитые миры. У котика там была одна жизнь, и мир закончился вместе с ней: из списка он уходит, но файл не
//! стираем. Меню этой папки не показывает, а вернуть мир может взрослый — кнопкой «Принять файл».
use super::{history, unix_now, Favorites, MapFile, OWN};
use std::{
    cmp::Reverse,
    fs::{self, Metadata},
    io,
    path::Path,
};

/// Папка рядом с мирами игрока.
const FOLDER: &str = "lived";
/// Столько последних миров в ней остаётся.
const KEEPS: usize = 10;

/// Убрать мир из списка. Другое окно могло изменить его файл, тогда мир остаётся на месте.
pub(crate) fn lay_to_rest(own: &Path, file: &MapFile) -> io::Result<()> {
    let _guard = super::lock(own)?;
    let path = file.path();
    history::directory(own, path)?;
    if !file.unchanged(path) {
        return Err(io::Error::other("Мир изменился в другом окне"));
    }
    let folder = own.join(FOLDER);
    history::checked(&folder, Metadata::is_dir)?;
    fs::create_dir_all(&folder)?;
    let stem = path.file_stem().unwrap_or_default().to_string_lossy();
    let time = unix_now();
    let mut names = (1..).map(|n| folder.join(format!("{stem}-{time}-{n}.{OWN}")));
    let target = names.find(|name| !name.exists());
    fs::rename(path, target.expect("имён хватит на всех"))?;
    // Иначе звёздочка досталась бы следующему миру с таким же именем.
    let _ = Favorites::clear_locked(own, path);
    forget_old(&folder)
}

/// Самые давние миры место больше не занимают.
fn forget_old(folder: &Path) -> io::Result<()> {
    let mut files = Vec::new();
    for entry in fs::read_dir(folder)? {
        let path = entry?.path();
        if !super::is_own(&path) {
            continue;
        }
        if let Some(info) = history::checked(&path, Metadata::is_file)? {
            files.push((Reverse(info.modified()?), path));
        }
    }
    files.sort();
    let old = files.into_iter().skip(KEEPS);
    old.map(|(_, path)| path).try_for_each(fs::remove_file)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    const DATA: &[u8] = b"MGRW-lived";

    fn folder(name: &str) -> PathBuf {
        let own = std::env::temp_dir().join(format!("mur-lived-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&own);
        fs::create_dir_all(&own).unwrap();
        own
    }

    /// Записать мир и сразу его прожить.
    fn live(own: &Path) -> io::Result<()> {
        let path = own.join("meadow_4242.mgw");
        fs::write(&path, DATA).unwrap();
        lay_to_rest(own, &MapFile::new(&path, DATA.to_vec()))
    }

    fn kept(own: &Path) -> Vec<PathBuf> {
        let files = fs::read_dir(own.join(FOLDER)).unwrap();
        files.map(|file| file.unwrap().path()).collect()
    }

    #[test]
    fn a_lived_world_leaves_the_list_and_keeps_its_file() {
        let own = folder("rest");
        let path = own.join("meadow_4242.mgw");
        fs::write(&path, DATA).unwrap();
        Favorites::set(&own, None, &path, true).unwrap();
        live(&own).unwrap();
        assert!(!path.exists() && super::super::list(&own, None).is_empty());
        assert_eq!(kept(&own).len(), 1);
        assert_eq!(fs::read(&kept(&own)[0]).unwrap(), DATA);
        // Новый мир с тем же именем звёздочки не получает.
        fs::write(&path, DATA).unwrap();
        assert!(!Favorites::read(&own, None).has(&path));
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn only_the_last_ten_lived_worlds_stay() {
        let own = folder("ten");
        for _ in 0..KEEPS + 3 {
            live(&own).unwrap();
        }
        assert_eq!(kept(&own).len(), KEEPS);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn a_world_changed_in_another_window_stays() {
        let own = folder("changed");
        let path = own.join("meadow_4242.mgw");
        fs::write(&path, DATA).unwrap();
        let file = MapFile::new(&path, DATA.to_vec());
        fs::write(&path, b"MGRW-other").unwrap();
        assert!(lay_to_rest(&own, &file).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"MGRW-other");
        fs::remove_dir_all(own).unwrap();
    }
}
