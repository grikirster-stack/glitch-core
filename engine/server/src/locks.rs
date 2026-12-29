//! Замки котиков рядом с миром (`Мурград.locks`): номер профиля → отпечаток тайны того, кто первым пришёл с этим
//! номером. Номера игроков видят все, а тайну знает только свой профиль, поэтому чужой номер не откроет чужого котика.
//! Пропадёт файл — котика снова откроет тот, кто придёт с его номером первым, поэтому испорченный файл сервер не
//! пропускает молча.
//!
//! Здесь же лежит `realm` — какой это мир: тайну профиля каждый мир узнаёт свою. В первой версии файла её ещё не было,
//! и отпечатки там от общей тайны: такие замки ставят заново.

use mur_glitch_core::godot::Variant;
use mur_glitch_net::Locks;
use std::{
    collections::BTreeMap,
    fmt::Write as _,
    fs,
    io::{self, ErrorKind},
    path::{Path, PathBuf},
};

/// Где лежат замки мира из этого файла.
pub fn path(world: &Path) -> PathBuf {
    world.with_extension("locks")
}

/// Замки из файла. `None` — их ещё нет, а `Err` говорит, чем файл плох.
pub fn read(path: &Path) -> Result<Option<Locks>, String> {
    let text = match fs::read_to_string(path) {
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        text => text.map_err(|error| error.to_string())?,
    };
    let bad = || "замки котиков не читаются".to_string();
    let hex = |value: &Variant| {
        let value = value.as_str()?;
        u64::from_str_radix(value, 16).ok()
    };
    let saved = Variant::from_json(&text).ok_or_else(bad)?;
    if saved.int("version", 0) == 1 {
        return Ok(None);
    }
    let realm = saved.get("realm").and_then(hex).ok_or_else(bad)?;
    let mut prints = BTreeMap::new();
    for (uid, print) in &saved
        .get("locks")
        .and_then(Variant::as_dictionary)
        .ok_or_else(bad)?
        .0
    {
        let uid = uid
            .as_str()
            .and_then(|uid| uid.parse().ok())
            .ok_or_else(bad)?;
        prints.insert(uid, hex(print).ok_or_else(bad)?);
    }
    Ok(Some(Locks { realm, prints }))
}

/// Записать целиком или не записать вовсе.
pub fn write(path: &Path, locks: &Locks) -> io::Result<()> {
    let mut text = format!(
        "{{\"version\":2,\"realm\":\"{:016x}\",\"locks\":{{",
        locks.realm
    );
    for (i, (uid, print)) in locks.prints.iter().enumerate() {
        let comma = if i == 0 { "" } else { "," };
        let _ = write!(text, "{comma}\"{uid}\":\"{print:016x}\"");
    }
    text.push_str("}}\n");
    let draft = path.with_extension("locks.tmp");
    fs::write(&draft, text)?;
    fs::rename(&draft, path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn locks_survive_the_file_and_a_spoiled_file_is_not_a_blank_one() {
        let folder = std::env::temp_dir().join(format!("mur-locks-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let path = path(&folder.join("Мурград.mgw"));
        assert_eq!(read(&path), Ok(None));
        let prints = BTreeMap::from([(77, 0x0123_4567_89ab_cdef), (i64::MAX, u64::MAX)]);
        let locks = Locks { realm: 5, prints };
        write(&path, &locks).unwrap();
        assert_eq!(read(&path), Ok(Some(locks)));
        for bad in [
            r#"{"version":2,"realm":"5","locks":{"77":"не число"}}"#,
            r#"{"version":2,"locks":{}}"#,
            r#"{"version":2,"realm":"5""#,
        ] {
            fs::write(&path, bad).unwrap();
            assert!(read(&path).is_err(), "{bad}");
        }
        // Замки от общей тайны уже никому не подойдут.
        fs::write(&path, r#"{"version":1,"locks":{"77":"5"}}"#).unwrap();
        assert_eq!(read(&path), Ok(None));
        fs::remove_dir_all(folder).unwrap();
    }
}
