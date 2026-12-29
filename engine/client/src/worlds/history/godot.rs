//! История из плоской папки Godot на телефоне (`SaveHistory.keep`).
use super::{checked, directory, invalid, parse_key, records, restore::Origin};
use crate::{screen::Device, worlds};
use mur_glitch_core::{
    legacy_save::{Bundle, LegacySave},
    world::save,
};
use std::{
    cmp::Reverse,
    collections::BTreeMap,
    fs::{self, File, Metadata},
    io,
    path::{Path, PathBuf},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// Вызывается до публикации каталога миров. Берём только слоты из списка
/// переноса: история без основного файла не должна воскресить удалённую игру.
/// Ответ — слоты, где нет ни мира, ни копии, из которой его можно вернуть.
pub(crate) fn import(
    own: &Path,
    godot: &Path,
    slots: &BTreeMap<String, PathBuf>,
) -> io::Result<Vec<String>> {
    checked(godot, Metadata::is_dir)?.ok_or_else(invalid)?;
    for file in fs::read_dir(godot)? {
        let file = file?;
        let name = file.file_name();
        let Some((slot, key)) = name
            .to_str()
            .and_then(|n| n.strip_prefix("auto_"))
            .and_then(|n| n.strip_suffix(".gcpk"))
            .and_then(|n| n.rsplit_once('.'))
        else {
            continue;
        };
        let Some(path) = slots.get(slot) else {
            continue;
        };
        if parse_key(key).is_none() || !file.file_type()?.is_file() {
            continue;
        }
        let dir = directory(own, path)?;
        // Запись, которую не прочесть, не отнимает остальные. Не вышло записать
        // копию — напротив, прерываем весь перенос: не публикуем недописанную папку.
        let Some((saved, at)) = unpack(&file.path()) else {
            continue;
        };
        fs::create_dir_all(&dir)?;
        write(
            &dir.join(format!("{key}.mgw")),
            &save::encode(&saved.data),
            at,
        )?;
    }

    let mut lost = Vec::new();
    for (slot, path) in slots {
        let dir = directory(own, path)?;
        if checked(path, Metadata::is_file)?.is_none() && !recover(own, path, &dir)? {
            lost.push(slot.clone());
        }
    }
    Ok(lost)
}

fn unpack(path: &Path) -> Option<(LegacySave, SystemTime)> {
    let info = checked(path, Metadata::is_file).ok()??;
    if info.len() > 64 * 1024 * 1024 {
        return None;
    }
    let bundle = Bundle::read(&fs::read(path).ok()?).ok()?;
    let main = LegacySave::read(&bundle.main).ok()?;
    main.grid().ok()?;
    let secs = u64::try_from(bundle.at).ok().filter(|&secs| secs > 0);
    let at = secs.and_then(|secs| UNIX_EPOCH.checked_add(Duration::from_secs(secs)));
    let at = at.or_else(|| info.modified().ok())?;

    // У каждого снимка свой набор краёв. Время их файлов в GCPK не хранилось.
    let written = worlds::unix(at);
    let parks = bundle.parks.into_iter().map(|(land, file)| worlds::Park {
        land,
        file,
        written,
    });
    Some((worlds::with_parks(main, parks.collect()), at))
}

fn write(path: &Path, bytes: &[u8], at: SystemTime) -> io::Result<()> {
    worlds::create(path, bytes)?;
    let file = File::options().write(true).open(path)?;
    file.set_modified(at)?;
    file.sync_all()
}

/// Основное сохранение повреждено. В порядке меню пробуем целые записи
/// со всеми краями. Только здесь проверяем их полным открытием мира.
fn recover(own: &Path, path: &Path, dir: &Path) -> io::Result<bool> {
    if checked(dir, Metadata::is_dir)?.is_none() {
        return Ok(false);
    }
    let mut order = Vec::new();
    for copy in records(dir)? {
        order.push((copy.info.modified()?, copy));
    }
    order.sort_unstable_by_key(|(at, copy)| {
        (Reverse(worlds::unix(*at)), Reverse(copy.day), copy.kind)
    });
    let player = worlds::player(&worlds::profile(own, None), Device::Touch);
    for (at, copy) in order {
        let bytes = fs::read(copy.path)?;
        let Ok(saved) = save::decode(&bytes) else {
            continue;
        };
        if Origin::of(&saved).validate(saved, Some(player)).is_ok() {
            return write(path, &bytes, at).map(|()| true);
        }
    }
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worlds::history::{import, History};
    use mur_glitch_core::godot::{zstd, Variant};

    const MAIN: &[u8] = include_bytes!("../../../../../tools/fixtures/saves/v0.93.4.sav");
    const BASE: i64 = 1_700_000_000;

    fn setup(case: &str) -> (PathBuf, PathBuf, PathBuf) {
        let godot = std::env::temp_dir().join(format!("mur-auto-{case}-{}", std::process::id()));
        let own = godot.join("worlds");
        fs::create_dir_all(&own).unwrap();
        let path = own.join("s_Сад_2.mgw");
        (godot, own, path)
    }

    fn bundle(at: i64, snow: Option<&[u8]>) -> Vec<u8> {
        let mut body = Variant::Nil;
        body.set("main", MAIN);
        if at != 0 {
            body.set("at", at);
        }
        if let Some(bytes) = snow {
            let mut parks = Variant::Nil;
            parks.set("snow", bytes);
            body.set("parks", parks);
        }
        let mut file = b"GCPK".to_vec();
        file.extend(1u32.to_le_bytes());
        file.extend(body.encode());
        file
    }

    fn snow() -> Vec<u8> {
        let mut save = LegacySave::read(MAIN).unwrap();
        let mut voyage = Variant::Nil;
        voyage.set("home_seed", save.summary().home_seed);
        save.data.set("voyage", voyage);
        save.data.set("biome", "snow");
        let raw = save.data.encode();
        let mut file = b"GCSV".to_vec();
        file.extend(3u32.to_le_bytes());
        file.extend((raw.len() as u32).to_le_bytes());
        file.extend(zstd::compress(&raw));
        file
    }

    #[test]
    fn all_keys_follow_the_assigned_slot_and_keep_their_own_time_and_parks() {
        let (godot, own, path) = setup("keys");
        let original = save::encode(&LegacySave::read(MAIN).unwrap().data);
        fs::write(&path, &original).unwrap();
        let snow = snow();
        let dawn = bundle(BASE + 4, Some(&snow));
        fs::write(godot.join("auto_s_Сад.d1.gcpk"), &dawn).unwrap();
        fs::write(godot.join("auto_s_Сад.u1.gcpk"), bundle(BASE, None)).unwrap();
        let entry = godot.join("auto_s_Сад.e1.gcpk");
        fs::write(&entry, bundle(0, None)).unwrap();
        File::options()
            .write(true)
            .open(entry)
            .unwrap()
            .set_modified(UNIX_EPOCH + Duration::from_secs(BASE as u64 + 2))
            .unwrap();
        for id in ["s_Сад.d01", "s_Сад.d5~t42", "s_Сад.d2.tmp", "s_Сад_2.d7"] {
            fs::write(godot.join(format!("auto_{id}.gcpk")), &dawn).unwrap();
        }
        fs::write(godot.join("auto_s_Сад.d9.gcpk"), b"broken").unwrap();
        import(
            &own,
            &godot,
            &BTreeMap::from([("s_Сад".into(), path.clone())]),
        )
        .unwrap();
        let player = worlds::player(&worlds::profile(&own, None), Device::Touch);
        let list = History::open(&own, &path, player).unwrap();
        let rows: Vec<_> = list
            .rows()
            .iter()
            .map(|r| (r.kind, r.unix, r.error))
            .collect();
        assert_eq!(
            rows,
            [
                ('d', BASE + 4, None),
                ('e', BASE + 2, None),
                ('u', BASE, None)
            ]
        );
        let dir = directory(&own, &path).unwrap();
        let copy = save::decode(&fs::read(dir.join("d1.mgw")).unwrap())
            .unwrap()
            .data;
        assert_eq!(
            copy.get("parks").unwrap().get("snow").unwrap().as_bytes(),
            Some(snow.as_slice())
        );
        assert_eq!(copy.get("parked").unwrap().int("snow", 0), BASE + 4);
        assert!(fs::read(dir.join("e1.mgw")).unwrap() == original);
        assert!(fs::read(path).unwrap() == original);
        assert!(fs::read(godot.join("auto_s_Сад.d1.gcpk")).unwrap() == dawn);
        fs::remove_dir_all(godot).unwrap();
    }

    #[test]
    fn missing_world_uses_latest_playable_copy_even_after_rewind() {
        let (godot, own, path) = setup("recover");
        let slots = BTreeMap::from([("1".into(), path.clone())]);
        fs::write(
            godot.join("auto_1.d2.gcpk"),
            bundle(BASE + 8, Some(b"broken")),
        )
        .unwrap();
        fs::write(godot.join("auto_1.d9.gcpk"), bundle(BASE, None)).unwrap();
        fs::write(godot.join("auto_1.u1.gcpk"), bundle(BASE + 4, None)).unwrap();
        import(&own, &godot, &slots).unwrap();
        let dir = directory(&own, &path).unwrap();
        assert!(fs::read(&path).unwrap() == fs::read(dir.join("u1.mgw")).unwrap());
        assert_eq!(worlds::written(&path), BASE + 4);
        assert_eq!(fs::read_dir(dir).unwrap().count(), 3);
        fs::remove_dir_all(godot).unwrap();
    }

    #[test]
    fn a_broken_main_without_a_readable_copy_is_named() {
        let (godot, own, path) = setup("broken");
        let slots = BTreeMap::from([("1".into(), path.clone())]);
        fs::write(godot.join("auto_1.e1.gcpk"), b"broken").unwrap();
        fs::write(godot.join("auto_2.d1.gcpk"), bundle(BASE, None)).unwrap();
        assert_eq!(import(&own, &godot, &slots).unwrap(), ["1"]);
        assert!(!path.exists() && !own.join("2.mgw").exists());
        assert_eq!(fs::read(godot.join("auto_1.e1.gcpk")).unwrap(), b"broken");
        fs::remove_dir_all(godot).unwrap();
    }
}
