//! Три именных слота мастерской и копии для обычной игры (`Creative.play_map`).
use super::{godot_folders, MapFile, OWN};
use mur_glitch_core::world::{save, GameWorld};
use std::{
    fs, io,
    path::{Path, PathBuf},
};

fn slot(number: usize) -> String {
    format!("s_Мастерская_{number}")
}

fn candidates(own: &Path, godot: Option<&Path>, stem: &str) -> Vec<PathBuf> {
    let mut paths = Vec::new();
    for name in [format!("{stem}.{OWN}"), format!("save_{stem}.sav")] {
        for folder in std::iter::once(own.to_owned()).chain(godot_folders(godot)) {
            paths.push(folder.join(&name));
        }
    }
    paths
}

fn present(path: &Path) -> bool {
    !matches!(path.symlink_metadata(), Err(e) if e.kind() == io::ErrorKind::NotFound)
}

/// Сначала ищем копию этой версии. Даже повреждённый или недоступный мир занимает слот.
fn occupied(own: &Path, godot: Option<&Path>, stem: &str) -> Option<PathBuf> {
    candidates(own, godot, stem)
        .into_iter()
        .find(|p| present(p))
}

/// Два нажатия «Заново» должны относиться к одной и той же мастерской.
/// Внешняя запись заняла бы место снова, поэтому при ней сброс недоступен.
pub(crate) struct Reset {
    number: usize,
    file: MapFile,
}

impl Reset {
    pub(crate) fn number(&self) -> usize {
        self.number
    }

    fn local(
        own: &Path,
        godot: Option<&Path>,
        number: usize,
        path: &Path,
    ) -> Result<(), &'static str> {
        let stem = slot(number);
        if !(1..=3).contains(&number) || path != own.join(format!("{stem}.{OWN}")) {
            return Err("Исходную мастерскую из Godot здесь не стирают");
        }
        let other = candidates(own, godot, &stem)
            .into_iter()
            .skip(1)
            .any(|p| present(&p));
        if other {
            return Err("Есть вторая запись этого места. Обе оставлены");
        }
        Ok(())
    }

    pub(crate) fn ask(
        own: &Path,
        godot: Option<&Path>,
        number: usize,
        path: &Path,
        player: super::Player,
    ) -> Result<Self, &'static str> {
        Self::local(own, godot, number, path)?;
        let bytes = fs::read(path).map_err(|_| "Мастерская не читается")?;
        if !super::open_checked(path, player, Some(&bytes))?.is_workshop() {
            return Err("Здесь сохранён обычный мир");
        }
        let file = MapFile::new(path, bytes);
        if !file.unchanged(path) {
            return Err("Мастерская недоступна или уже изменилась");
        }
        Ok(Self { number, file })
    }

    /// Прячем прежнюю карту из атласа, оставляя исходные байты, имя и все края
    /// в отдельной папке. Обычная «Моя карта» живёт в своём файле.
    pub(crate) fn confirm(
        self,
        own: &Path,
        godot: Option<&Path>,
        path: &Path,
    ) -> Result<(), &'static str> {
        Self::local(own, godot, self.number, path)?;
        let name = path.file_name().ok_or("Нет имени карты")?;
        let failed = "Не удалось отложить карту. Место осталось занятым";
        let time = super::unix_now();
        for n in 1..=99 {
            let bin = own.join(format!("workshop-{}-{time}-{n}", self.number));
            match fs::create_dir(&bin) {
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
                Err(_) => return Err(failed),
                Ok(()) => (),
            }
            if !self.file.unchanged(path) {
                let _ = fs::remove_dir(&bin);
                return Err("Мастерская изменилась. Выберите её заново");
            }
            if fs::rename(path, bin.join(name)).is_ok() {
                return Ok(());
            }
            let _ = fs::remove_dir(&bin);
            break;
        }
        Err(failed)
    }
}

pub(crate) fn workshop_slots(own: &Path, godot: Option<&Path>) -> [Option<PathBuf>; 3] {
    [1, 2, 3].map(|number| occupied(own, godot, &slot(number)))
}

/// Чужой мир с тем же именем не заменяем. Из папок Godot играем в отдельной копии.
pub(crate) fn open_workshop(
    own: &Path,
    godot: Option<&Path>,
    number: usize,
    path: &Path,
    player: super::Player,
) -> Result<(PathBuf, GameWorld), &'static str> {
    let stem = slot(number);
    if occupied(own, godot, &stem).as_deref() != Some(path) {
        return Err("Список миров изменился");
    }
    let world = super::open(path, player)?;
    if !world.is_workshop() {
        return Err("Здесь сохранён обычный мир");
    }
    let file = if path.parent() == Some(own) && super::is_own(path) {
        path.to_owned()
    } else {
        first_save(own, &stem, &world).map_err(|_| "Копия не записалась")?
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
    let stem = slot(number);
    if occupied(own, godot, &stem).is_some() {
        return Err(io::ErrorKind::AlreadyExists.into());
    }
    first_save(own, &stem, world)
}

const NO_TITLES: &str = "Все 99 названий «Моя карта» заняты";
const WRITE_FAILED: &str = "Карта не записалась";

/// Обычная игра на копии мастерской. Название и слот выбираем вместе
/// (`Creative.free_map_title`, `Save.title_slot`).
pub(crate) fn create_map(
    own: &Path,
    godot: Option<&Path>,
    world: &mut GameWorld,
) -> Result<(PathBuf, MapFile), &'static str> {
    if world.is_workshop() {
        return Err("Мир ещё в режиме мастерской");
    }
    fs::create_dir_all(own).map_err(|_| WRITE_FAILED)?;
    for number in 1..=99 {
        let title = if number == 1 {
            "Моя карта".to_owned()
        } else {
            format!("Моя карта {number}")
        };
        let stem = format!("s_{}", title.replace(' ', "_"));
        if occupied(own, godot, &stem).is_some() {
            continue;
        }
        let previous = std::mem::replace(&mut world.title, title);
        let path = own.join(format!("{stem}.{OWN}"));
        let bytes = save::encode(&world.save());
        match super::create(&path, &bytes) {
            Ok(()) => {
                let trial = MapFile::new(&path, bytes);
                return Ok((path, trial));
            }
            Err(error) => {
                world.title = previous;
                // Пока собирали файл, это имя могло занять другое окно.
                if error.kind() != io::ErrorKind::AlreadyExists {
                    return Err(WRITE_FAILED);
                }
            }
        }
    }
    Err(NO_TITLES)
}

fn first_save(own: &Path, stem: &str, world: &GameWorld) -> io::Result<PathBuf> {
    fs::create_dir_all(own)?;
    let path = own.join(format!("{stem}.{OWN}"));
    super::create(&path, &save::encode(&world.save()))?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worlds::{self, FOLDERS};
    use mur_glitch_core::{skills::Skills, terrain::Biome, world::Player};

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    fn workshop() -> GameWorld {
        GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 2)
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

    #[test]
    fn maps_skip_broken_files_in_all_folders_and_stop_at_99() {
        let dir = std::env::temp_dir().join(format!("mur-map-names-{}", std::process::id()));
        let own = dir.join("worlds");
        let godot = Some(dir.as_path());
        let taken = [
            dir.join(FOLDERS[0]).join("save_s_Моя_карта.sav"),
            dir.join(FOLDERS[1]).join("save_s_Моя_карта_2.sav"),
            own.join("s_Моя_карта_3.mgw"),
            own.join("save_s_Моя_карта_4.sav"),
        ];
        for path in &taken {
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, b"?").unwrap();
        }
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        let (path, _) = create_map(&own, godot, &mut world).unwrap();
        assert_eq!(path, own.join("s_Моя_карта_5.mgw"));
        assert_eq!(world.title, "Моя карта 5");
        // Продолжение из атласа пишет в ту же копию.
        let opened = worlds::open(&path, PLAYER).unwrap();
        assert!(!opened.is_workshop());
        assert_eq!(opened.title, world.title);
        assert_eq!(worlds::target(&own, Some(&path), &opened), path);

        for n in 6..99 {
            fs::write(own.join(format!("s_Моя_карта_{n}.mgw")), b"?").unwrap();
        }
        let (last, _) = create_map(&own, godot, &mut world).unwrap();
        assert_eq!(last, own.join("s_Моя_карта_99.mgw"));
        assert!(matches!(
            create_map(&own, godot, &mut world),
            Err(NO_TITLES)
        ));
        assert_eq!(world.title, "Моя карта 99");
        assert!(!own.join("s_Моя_карта_100.mgw").exists());
        for path in taken {
            assert_eq!(fs::read(path).unwrap(), b"?");
        }
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn failed_map_write_keeps_the_old_name() {
        let own = std::env::temp_dir().join(format!("mur-map-full-{}", std::process::id()));
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        world.title = "До записи".into();
        fs::write(&own, b"blocked").unwrap();
        assert!(matches!(
            create_map(&own, None, &mut world),
            Err(WRITE_FAILED)
        ));
        assert_eq!(world.title, "До записи");
        assert_eq!(fs::read(&own).unwrap(), b"blocked");
        fs::remove_file(own).unwrap();
    }

    #[test]
    fn two_windows_get_distinct_map_names_and_keep_their_own_worlds() {
        let own = std::env::temp_dir().join(format!("mur-map-race-{}", std::process::id()));
        let mut a = GameWorld::new(4242, Biome::Meadow, PLAYER);
        let mut b = GameWorld::new(31337, Biome::Snow, PLAYER);
        let start = std::sync::Barrier::new(2);
        let create = |world: &mut GameWorld| {
            start.wait();
            create_map(&own, None, world).unwrap().0
        };
        let (first, second) = std::thread::scope(|scope| {
            let other = scope.spawn(|| create(&mut a));
            let second = create(&mut b);
            (other.join().unwrap(), second)
        });
        assert_ne!(first, second);
        for (path, world) in [(first, &a), (second, &b)] {
            let saved = save::decode(&fs::read(&path).unwrap()).unwrap().summary();
            assert!(matches!(saved.title.as_str(), "Моя карта" | "Моя карта 2"));
            assert_eq!(saved.title, worlds::name(&path));
            assert_eq!(saved.title, world.title);
            assert_eq!(saved.seed, world.land.seed);
        }
        fs::remove_dir_all(own).unwrap();
    }
}
