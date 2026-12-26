//! Три именных слота мастерской (`CreativeSlots.slot`).
use super::{godot_folders, write_checked, OWN};
use mur_glitch_core::world::{save, GameWorld};
use std::{
    fs::{self, File},
    io,
    path::{Path, PathBuf},
};

fn slot(number: usize) -> String {
    format!("s_Мастерская_{number}")
}

/// Сначала ищем копию этой версии. Даже повреждённый или недоступный мир занимает слот.
fn occupied(own: &Path, godot: Option<&Path>, number: usize) -> Option<PathBuf> {
    let stem = slot(number);
    for name in [format!("{stem}.{OWN}"), format!("save_{stem}.sav")] {
        let folders = std::iter::once(own.to_owned()).chain(godot_folders(godot));
        for folder in folders {
            let path = folder.join(&name);
            match path.symlink_metadata() {
                Err(e) if e.kind() == io::ErrorKind::NotFound => (),
                _ => return Some(path),
            }
        }
    }
    None
}

pub(crate) fn workshop_slots(own: &Path, godot: Option<&Path>) -> [Option<PathBuf>; 3] {
    [1, 2, 3].map(|number| occupied(own, godot, number))
}

/// Чужой мир с тем же именем не заменяем. Из папок Godot играем в отдельной копии.
pub(crate) fn open_workshop(
    own: &Path,
    godot: Option<&Path>,
    number: usize,
    path: &Path,
    player: super::Player,
) -> Result<(PathBuf, GameWorld), &'static str> {
    if occupied(own, godot, number).as_deref() != Some(path) {
        return Err("Список миров изменился");
    }
    let world = super::open(path, player)?;
    if !world.is_workshop() {
        return Err("Здесь сохранён обычный мир");
    }
    let file = if path.parent() == Some(own) && super::is_own(path) {
        path.to_owned()
    } else {
        first_save(own, number, &world).map_err(|_| "Копия не записалась")?
    };
    Ok((file, world))
}

/// Первое сохранение. Между показом списка и нажатием слот могли занять в другом окне.
pub(crate) fn create_workshop(
    own: &Path,
    godot: Option<&Path>,
    number: usize,
    world: &GameWorld,
) -> io::Result<PathBuf> {
    if !(1..=3).contains(&number) || !world.is_workshop() {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    if occupied(own, godot, number).is_some() {
        return Err(io::ErrorKind::AlreadyExists.into());
    }
    first_save(own, number, world)
}

fn first_save(own: &Path, number: usize, world: &GameWorld) -> io::Result<PathBuf> {
    fs::create_dir_all(own)?;
    let path = own.join(format!("{}.{OWN}", slot(number)));
    let bytes = save::encode(&world.save());
    // В отличие от обычного сохранения, подменять существующий файл нельзя.
    let file = File::create_new(&path)?;
    if let Err(error) = write_checked(&path, file, &bytes) {
        let _ = fs::remove_file(&path);
        return Err(error);
    }
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worlds::FOLDERS;
    use mur_glitch_core::{skills::Skills, terrain::Biome, world::Player};

    fn workshop() -> GameWorld {
        let player = Player {
            hotbar: 10,
            skills: Skills(0),
            auto_step: false,
        };
        GameWorld::new_workshop(4242, Biome::Meadow, player, 2)
    }

    #[test]
    fn even_unreadable_saves_reserve_their_slots_and_the_copy_comes_first() {
        let dir = std::env::temp_dir().join(format!("mur-slots-{}", std::process::id()));
        let own = dir.join("worlds");
        let godot = Some(dir.as_path());
        let paths = [
            dir.join(FOLDERS[0]).join("save_s_Мастерская_1.sav"),
            dir.join(FOLDERS[1]).join("save_s_Мастерская_2.sav"),
            own.join("save_s_Мастерская_3.sav"),
        ];
        assert_eq!(workshop_slots(&own, godot), [None, None, None]);
        for path in &paths {
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, b"GCSV").unwrap();
        }
        assert_eq!(workshop_slots(&own, godot), paths.clone().map(Some));
        let world = workshop();
        for (index, path) in paths.iter().enumerate() {
            let err = create_workshop(&own, godot, index + 1, &world).unwrap_err();
            assert_eq!(err.kind(), io::ErrorKind::AlreadyExists);
            assert_eq!(fs::read(path).unwrap(), b"GCSV");
        }
        let copy = own.join("s_Мастерская_1.mgw");
        fs::write(&copy, b"MGRW").unwrap();
        assert_eq!(workshop_slots(&own, godot)[0].as_ref(), Some(&copy));
        assert!(create_workshop(&own, None, 1, &world).is_err());
        assert_eq!(fs::read(copy).unwrap(), b"MGRW");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn only_one_window_can_create_the_same_workshop() {
        let own = std::env::temp_dir().join(format!("mur-new-slot-{}", std::process::id()));
        let world = workshop();
        for number in [0, 4] {
            let err = create_workshop(&own, None, number, &world).unwrap_err();
            assert_eq!(err.kind(), io::ErrorKind::InvalidInput);
        }
        let create = || create_workshop(&own, None, 2, &world);
        let path = std::thread::scope(|scope| {
            let other = scope.spawn(create);
            match (create(), other.join().unwrap()) {
                (Ok(path), Err(e)) | (Err(e), Ok(path)) => {
                    assert_eq!(e.kind(), io::ErrorKind::AlreadyExists);
                    path
                }
                result => panic!("два окна создавали мастерскую: {result:?}"),
            }
        });
        assert_eq!(path, own.join("s_Мастерская_2.mgw"));
        let saved = save::decode(&fs::read(path).unwrap()).unwrap();
        assert!(saved.summary().creative);
        assert_eq!(saved.summary().title, "Мастерская 2");
        fs::remove_dir_all(own).unwrap();
    }
}
