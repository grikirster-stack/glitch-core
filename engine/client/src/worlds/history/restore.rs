//! Копии, которые были на экране. Индекс относится только к этому списку.
use super::{checked, directory, invalid, publish, records};
use crate::worlds::{self, MapFile};
use mur_glitch_core::{
    legacy_save::LegacySave,
    world::{save, GameWorld, Player, Port},
};
use std::{
    cmp::Reverse,
    fs::{self, Metadata},
    io,
    path::{Path, PathBuf},
};

#[derive(Clone, Copy, Debug)]
pub(crate) struct CopyInfo {
    pub kind: char,
    pub day: i64,
    pub unix: i64,
    pub error: Option<&'static str>,
}

#[derive(Debug)]
pub(crate) struct History {
    own: PathBuf,
    slot: MapFile,
    origin: Origin,
    day: i64,
    rows: Vec<CopyInfo>,
    files: Vec<MapFile>,
}

/// При перелёте меняются seed и biome, но не дом, режим и холст.
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Origin {
    home: i64,
    creative: bool,
    handmade: bool,
    flat: bool,
}

impl Origin {
    pub(super) fn of(save: &LegacySave) -> Self {
        let summary = save.summary();
        Self {
            home: summary.home_seed,
            creative: summary.creative,
            handmade: save
                .data
                .get("game")
                .is_some_and(|g| g.flag("handmade", false)),
            flat: !save.data.text("world_pack", "").is_empty(),
        }
    }

    fn check(&self, save: &LegacySave) -> Result<(), &'static str> {
        save.grid().map_err(worlds::refusal)?;
        if *self != Self::of(save) {
            return Err("Копия другого мира или режима");
        }
        Ok(())
    }

    /// Проверяем и припаркованные края: иначе при перелёте вместо повреждённого
    /// края игра откроет заново сгенерированный. Сами файлы не пересобираем.
    pub(super) fn validate(
        &self,
        saved: LegacySave,
        player: Option<Player>,
    ) -> Result<(), &'static str> {
        self.check(&saved)?;
        if let Some(parks) = saved.data.get("parks") {
            let parks = parks.as_dictionary().ok_or("Повреждён список краёв")?;
            for (name, data) in &parks.0 {
                let park = save::read(data.as_bytes().ok_or("Повреждён край")?)
                    .map_err(worlds::refusal)?;
                self.check(&park)?;
                // Кроме краёв, котолёта ждут звёзды, у которых он побывал.
                let place = Port::of(&park).map(Port::id);
                let is_same = place.is_some_and(|place| name.as_str() == Some(&*place));
                let voyage = park.data.get("voyage");
                if !is_same || voyage.and_then(|v| v.get("home_seed")).is_none() {
                    return Err("Край не соответствует записи");
                }
                if let Some(player) = player {
                    GameWorld::open(park, player).map_err(worlds::refusal)?;
                }
            }
        }
        if let Some(player) = player {
            GameWorld::open(saved, player).map_err(worlds::refusal)?;
        }
        Ok(())
    }
}

fn snapshot(path: &Path) -> io::Result<MapFile> {
    let info = checked(path, Metadata::is_file)?.ok_or_else(invalid)?;
    if info.len() > 64 * 1024 * 1024 {
        return Err(invalid());
    }
    Ok(MapFile::new(path, fs::read(path)?))
}

impl History {
    pub(crate) fn open(own: &Path, path: &Path, player: Player) -> io::Result<Self> {
        // Генерация мира и разбор деревьев не держат другие окна.
        let (slot, copies) = {
            let _guard = worlds::lock(own)?;
            let dir = directory(own, path)?;
            let slot = snapshot(path)?;
            let mut copies = Vec::new();
            if checked(&dir, Metadata::is_dir)?.is_some() {
                for record in records(&dir)? {
                    let file = snapshot(&record.path)?;
                    let unix = worlds::unix(record.info.modified()?);
                    copies.push((record.kind, record.day, unix, file));
                }
            }
            (slot, copies)
        };
        let saved =
            save::decode(slot.bytes()).map_err(|why| io::Error::other(worlds::refusal(why)))?;
        let origin = Origin::of(&saved);
        let day = saved.summary().day;
        GameWorld::open(saved, player).map_err(|why| io::Error::other(worlds::refusal(why)))?;

        let mut list = Vec::with_capacity(copies.len());
        for (kind, mut day, unix, file) in copies {
            let error = save::decode(file.bytes())
                .map_err(worlds::refusal)
                .and_then(|copy| {
                    day = copy.summary().day;
                    origin.validate(copy, None)
                })
                .err();
            list.push((
                CopyInfo {
                    kind,
                    day,
                    unix,
                    error,
                },
                file,
            ));
        }
        list.sort_by_key(|(row, _)| (Reverse(row.unix), Reverse(row.day), row.kind));
        let (rows, files) = list.into_iter().unzip();
        Ok(Self {
            own: own.to_owned(),
            slot,
            origin,
            day,
            rows,
            files,
        })
    }

    pub(crate) fn rows(&self) -> &[CopyInfo] {
        &self.rows
    }

    /// Под замком заново проверяем все папки, имена и обе версии файлов.
    fn verify(&self, selected: &MapFile) -> io::Result<PathBuf> {
        let path = self.slot.path();
        let dir = directory(&self.own, path)?;
        let name = selected.path().file_name().ok_or_else(invalid)?;
        if !self.slot.unchanged(path) || !selected.unchanged(&dir.join(name)) {
            return Err(invalid());
        }
        Ok(dir)
    }

    pub(crate) fn remove(&self, index: usize) -> io::Result<()> {
        let selected = self.files.get(index).ok_or_else(invalid)?;
        let _guard = worlds::lock(&self.own)?;
        self.verify(selected)?;
        fs::remove_file(selected.path())
    }

    pub(crate) fn restore(&self, index: usize, player: Player) -> io::Result<()> {
        let selected = self.files.get(index).ok_or_else(invalid)?;
        let saved =
            save::decode(selected.bytes()).map_err(|why| io::Error::other(worlds::refusal(why)))?;
        self.origin
            .validate(saved, Some(player))
            .map_err(io::Error::other)?;
        // Перед заменой убедимся, что у прежнего мира тоже откроются
        // все края. Иначе кнопка «До возврата» окажется бесполезной.
        let original = save::decode(self.slot.bytes())
            .map_err(|why| io::Error::other(worlds::refusal(why)))?;
        self.origin
            .validate(original, Some(player))
            .map_err(io::Error::other)?;
        let _guard = worlds::lock(&self.own)?;
        let dir = self.verify(selected)?;
        let current = self.slot.bytes();
        if selected.bytes() == current {
            return Ok(());
        }
        let path = self.slot.path();
        let copies = records(&dir)?;
        for copy in &copies {
            // Вход заменится при открытии мира, а рассвет можно переиграть.
            // Только прежняя отмена переживёт оба события.
            if copy.kind == 'u'
                && copy.info.len() == current.len() as u64
                && fs::read(&copy.path)? == current
            {
                return publish(path, selected.bytes(), None);
            }
        }

        // Старую отмену нельзя перезаписать до замены мира: это может быть
        // как раз выбранная строка. Запасной ключ тоже читается меню, даже
        // если приложение закроется сразу после замены основного файла.
        let undo = dir.join(format!("u{}.mgw", self.day.max(0)));
        let backup = std::iter::once(undo.clone())
            .chain((0..=copies.len()).map(|n| dir.join(format!("u{n}.mgw"))))
            .find(|name| !copies.iter().any(|copy| copy.path == *name))
            .ok_or_else(invalid)?;
        let at = fs::metadata(path)?.modified()?;
        publish(&backup, current, Some(at))?;
        if let Err(why) = publish(path, selected.bytes(), None) {
            let _ = fs::remove_file(&backup);
            return Err(why);
        }

        // Мир и обратный ход уже записаны. Убираем лишь известную нам отмену.
        // Подменённые и повреждённые записи оставляем владельцу.
        for (row, old) in self.rows.iter().zip(&self.files) {
            if row.kind != 'u' || row.error.is_some() || !old.unchanged(old.path()) {
                continue;
            }
            if old.path() == undo {
                let _ = fs::rename(&backup, &undo);
            } else {
                let _ = fs::remove_file(old.path());
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::{godot::Variant, skills::Skills, terrain::Biome};
    use std::{
        fs::File,
        time::{Duration, UNIX_EPOCH},
    };

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    fn sample(tag: &str) -> (PathBuf, PathBuf, PathBuf, Variant) {
        let own = std::env::temp_dir().join(format!("mur-restore-{tag}-{}", std::process::id()));
        let path = own.join("s_Кот.mgw");
        let dir = own.join("history/s_Кот.mgw");
        fs::create_dir_all(&dir).unwrap();
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.clock.day = 4;
        let tree = world.save();
        fs::write(&path, save::encode(&tree)).unwrap();
        (own, path, dir, tree)
    }

    #[test]
    fn same_day_undo_survives_a_failed_write_and_works_both_ways() {
        let (own, path, dir, mut tree) = sample("same");
        let original = fs::read(&path).unwrap();
        let undo = dir.join("u4.mgw");
        tree.get_mut("game").unwrap().set("time_of_day", 0.79);
        let earlier = save::encode(&tree);
        fs::write(&undo, &earlier).unwrap();
        let list = History::open(&own, &path, PLAYER).unwrap();
        for blocked in [dir.join("u0.mgw"), path.clone()] {
            let tmp = blocked.with_extension(format!("{}.tmp", std::process::id()));
            fs::create_dir(&tmp).unwrap();
            assert!(list.restore(0, PLAYER).is_err());
            assert!(fs::read(&path).unwrap() == original);
            assert!(fs::read(&undo).unwrap() == earlier);
            fs::remove_dir(tmp).unwrap();
        }
        list.restore(0, PLAYER).unwrap();
        assert!(fs::read(&path).unwrap() == earlier);
        assert!(fs::read(&undo).unwrap() == original);
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 1);
        assert!(list.remove(0).is_err());
        History::open(&own, &path, PLAYER)
            .unwrap()
            .restore(0, PLAYER)
            .unwrap();
        assert!(fs::read(&path).unwrap() == original);
        assert!(fs::read(&undo).unwrap() == earlier);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn replaying_the_same_dawn_does_not_replace_the_way_back() {
        let (own, path, dir, mut tree) = sample("repeat");
        let original = fs::read(&path).unwrap();
        super::super::dawn(&own, &path, 4, &original).unwrap();
        tree.get_mut("game").unwrap().set("day_number", 3_i64);
        let earlier = save::encode(&tree);
        fs::write(dir.join("d3.mgw"), &earlier).unwrap();
        let list = History::open(&own, &path, PLAYER).unwrap();
        let index = list.rows().iter().position(|row| row.day == 3).unwrap();
        list.restore(index, PLAYER).unwrap();
        assert!(fs::read(&path).unwrap() == earlier);

        tree.get_mut("game").unwrap().set("day_number", 4_i64);
        tree.get_mut("game").unwrap().set("time_of_day", 0.39);
        let replay = save::encode(&tree);
        assert!(replay != original);
        fs::write(&path, &replay).unwrap();
        super::super::dawn(&own, &path, 4, &replay).unwrap();
        assert!(fs::read(dir.join("d4.mgw")).unwrap() == replay);
        let list = History::open(&own, &path, PLAYER).unwrap();
        let undo = list.rows().iter().position(|row| row.kind == 'u').unwrap();
        list.restore(undo, PLAYER).unwrap();
        assert!(fs::read(&path).unwrap() == original);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn a_broken_park_cannot_leave_the_previous_world_unrestorable() {
        let (own, path, dir, mut tree) = sample("park");
        let copy = save::encode(&tree);
        fs::write(dir.join("d4.mgw"), &copy).unwrap();
        let mut parks = Variant::Nil;
        parks.set("snow", vec![0_u8, 1, 2]);
        tree.set("parks", parks);
        let original = save::encode(&tree);
        fs::write(&path, &original).unwrap();
        let list = History::open(&own, &path, PLAYER).unwrap();
        assert!(list.restore(0, PLAYER).is_err());
        assert!(fs::read(&path).unwrap() == original);
        assert!(fs::read(dir.join("d4.mgw")).unwrap() == copy);
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 1);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn preview_order_damage_and_replaced_files() {
        let (own, path, dir, tree) = sample("list");
        let copy = dir.join("d4.mgw");
        let broken = dir.join("u9.mgw");
        fs::write(&broken, b"bad").unwrap();
        for name in ["e4.mgw", "d4.mgw"] {
            fs::write(dir.join(name), save::encode(&tree)).unwrap();
        }
        for file in fs::read_dir(&dir).unwrap() {
            File::options()
                .write(true)
                .open(file.unwrap().path())
                .unwrap()
                .set_modified(UNIX_EPOCH + Duration::from_secs(1_600_000_000))
                .unwrap();
        }
        let history = History::open(&own, &path, PLAYER).unwrap();
        let keys: String = history.rows().iter().map(|row| row.kind).collect();
        assert_eq!(keys, "ude");
        assert!(history.rows()[0].error.is_some());
        assert!(history.restore(0, PLAYER).is_err());
        history.remove(0).unwrap();
        assert!(!broken.exists());
        fs::write(&copy, b"changed").unwrap();
        assert!(history.remove(1).is_err() && history.restore(1, PLAYER).is_err());
        fs::write(&path, b"another window").unwrap();
        assert!(history.remove(2).is_err() && history.restore(2, PLAYER).is_err());
        assert_eq!(fs::read(&copy).unwrap(), b"changed");
        assert_eq!(fs::read(&path).unwrap(), b"another window");
        assert!(dir.join("e4.mgw").is_file());
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn restores_all_lands_and_keeps_the_old_home_when_the_entry_expires() {
        let (own, path, dir, mut tree) = sample("flight");
        let home = fs::read(&path).unwrap();
        fs::write(dir.join("e4.mgw"), &home).unwrap();
        let mut snow = GameWorld::new(Biome::Snow.seed(31337), Biome::Snow, PLAYER);
        snow.home = 31337;
        let mut parks = Variant::Nil;
        parks.set("meadow", home.clone());
        snow.rest.set("parks", parks);
        let copy = save::encode(&snow.save());
        fs::write(dir.join("d1.mgw"), &copy).unwrap();
        let list = History::open(&own, &path, PLAYER).unwrap();
        let dawn = list.rows().iter().position(|row| row.kind == 'd').unwrap();
        list.restore(dawn, PLAYER).unwrap();
        assert!(fs::read(&path).unwrap() == copy);
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 3);
        assert!(fs::read(dir.join("u4.mgw")).unwrap() == home);
        assert!(fs::read(dir.join("e4.mgw")).unwrap() == home);

        tree.get_mut("voyage").unwrap().set("home_seed", 4242);
        let foreign = save::encode(&tree);
        fs::write(dir.join("e4.mgw"), &foreign).unwrap();
        snow.rest.get_mut("parks").unwrap().set("meadow", foreign);
        fs::write(dir.join("d1.mgw"), save::encode(&snow.save())).unwrap();
        tree.get_mut("voyage").unwrap().set("home_seed", 31337);
        tree.get_mut("game").unwrap().set("creative", true);
        fs::write(dir.join("u4.mgw"), save::encode(&tree)).unwrap();
        let list = History::open(&own, &path, PLAYER).unwrap();
        assert_eq!(list.rows().len(), 3);
        for i in 0..3 {
            assert!(list.rows()[i].error.is_some());
            assert!(list.restore(i, PLAYER).is_err());
        }
        assert!(fs::read(&path).unwrap() == copy);
        fs::remove_dir_all(own).unwrap();
    }

    /// Звёзды, у которых побывал котолёт, ждут его в записи рядом с краями.
    #[test]
    fn a_copy_keeps_the_stars_you_have_been_to() {
        let (own, path, dir, mut tree) = sample("star");
        let mut pal = Variant::Nil;
        pal.set("name", 250_i64);
        let mut star = tree.clone();
        star.get_mut("game").unwrap().set("pal", pal);
        let star = save::encode(&star);
        for (day, name) in [(1, "star/250"), (2, "star/7"), (3, "meadow")] {
            let mut parks = Variant::Nil;
            parks.set(name, star.clone());
            tree.set("parks", parks);
            tree.get_mut("game").unwrap().set("day_number", day);
            fs::write(dir.join(format!("d{day}.mgw")), save::encode(&tree)).unwrap();
        }
        let list = History::open(&own, &path, PLAYER).unwrap();
        let row = |day| list.rows().iter().position(|row| row.day == day).unwrap();
        for day in [2, 3] {
            assert!(list.rows()[row(day)].error.is_some(), "чужая запись {day}");
        }
        assert!(list.rows()[row(1)].error.is_none());
        list.restore(row(1), PLAYER).unwrap();
        assert!(fs::read(&path).unwrap() == fs::read(dir.join("d1.mgw")).unwrap());
        fs::remove_dir_all(own).unwrap();
    }
}
