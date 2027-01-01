//! Мир одним файлом для друга и удаление мира («Отправить другу» и «Удалить» в scripts/ui/main_menu.gd).
use super::{history, lock, Favorites, MapFile, OWN};
use mur_glitch_core::{
    godot::Variant,
    world::{save, GameWorld},
};
use std::{
    fs::{self, Metadata},
    io,
    path::{Path, PathBuf},
    time::Duration,
};

/// Здесь лежат посылки: мессенджер забирает файл не сразу, а буфер обмена помнит только путь к нему.
const FOLDER: &str = "share";
/// Через столько посылку уже забрали.
const KEPT: Duration = Duration::from_secs(24 * 3600);
/// Раздел с котиками друзей, которые здесь играли: номера, рюкзаки и клички. Другому другу они ни к чему.
const GUESTS: &str = "players";
const PARKS: &str = "parks";

/// Мир без чужих котиков, вместе со всеми краями. Свой мир от этого не меняется.
fn without_guests(mut tree: Variant) -> Variant {
    tree.set_or_drop(GUESTS, None::<Variant>);
    let mut parks = tree.take(PARKS);
    let lands: Vec<_> = parks
        .as_dictionary()
        .map(|parks| {
            let names = parks.0.iter();
            names
                .filter_map(|(land, _)| Some(land.as_str()?.to_owned()))
                .collect()
        })
        .unwrap_or_default();
    for land in lands {
        let file = parks.get(&land).and_then(Variant::as_bytes);
        let park = file.and_then(|file| save::read(file).ok());
        if let Some(park) = park.filter(|park| park.data.get(GUESTS).is_some()) {
            parks.set(&land, save::encode(&without_guests(park.data)));
        }
    }
    tree.set_or_drop(PARKS, Some(parks).filter(|parks| *parks != Variant::Nil));
    tree
}

/// Собрать посылку. Имя файла увидит друг.
pub(crate) fn pack(own: &Path, world: &GameWorld, name: &str) -> io::Result<PathBuf> {
    let path = place(own, name, OWN)?;
    fs::write(&path, save::encode(&without_guests(world.save())))?;
    Ok(path)
}

/// Место для посылки с таким именем и расширением. Старые, которые уже забрали, при этом убирают.
pub(crate) fn place(own: &Path, name: &str, kind: &str) -> io::Result<PathBuf> {
    let folder = own.join(FOLDER);
    history::checked(own, Metadata::is_dir)?;
    history::checked(&folder, Metadata::is_dir)?;
    fs::create_dir_all(&folder)?;
    for old in fs::read_dir(&folder)?.flatten() {
        let age = old.metadata().and_then(|info| info.modified()).ok();
        let age = age.and_then(|time| time.elapsed().ok());
        if age.is_some_and(|age| age > KEPT) {
            let _ = fs::remove_file(old.path());
        }
    }
    let keep = |c: char| c.is_alphanumeric() || " ,-_".contains(c);
    let name: String = name
        .chars()
        .map(|c| if keep(c) { c } else { '_' })
        .collect();
    Ok(folder.join(format!("{}.{kind}", name.trim())))
}

/// Удалить мир насовсем: файл, копии и звёздочку (`SaveFiles.delete_world`). Удаляем только тот мир, который игрок
/// видел: пока он думал, другое окно могло записать здесь новый.
pub(crate) fn remove(own: &Path, file: &MapFile) -> io::Result<()> {
    let path = file.path();
    let _guard = lock(own)?;
    let copies = history::directory(own, path)?;
    if !file.unchanged(path) {
        return Err(io::Error::other("Мир изменился"));
    }
    fs::remove_file(path)?;
    // Мира уже нет. Без него остатков никто не увидит, а новый мир с таким именем их не подхватит.
    let _ = Favorites::clear_locked(own, path);
    if copies.is_dir() {
        let _ = fs::remove_dir_all(copies);
    }
    Ok(())
}
