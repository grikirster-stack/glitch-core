//! Замки котиков рядом с миром (`Мурград.locks`): номер профиля → отпечаток тайны того, кто первым пришёл с этим
//! номером. Номера игроков видят все, а тайну знает только свой профиль, поэтому чужой номер не откроет чужого котика.
//! Пропадёт файл — котика снова откроет тот, кто придёт с его номером первым, поэтому испорченный файл сервер не
//! пропускает молча.

use mur_glitch_core::godot::Variant;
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

/// Замки из файла. Нет файла — замков нет, а `Err` говорит, чем файл плох.
pub fn read(path: &Path) -> Result<BTreeMap<i64, u64>, String> {
    let text = match fs::read_to_string(path) {
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(BTreeMap::new()),
        text => text.map_err(|error| error.to_string())?,
    };
    let bad = || "замки котиков не читаются".to_string();
    let saved = Variant::from_json(&text).ok_or_else(bad)?;
    let mut locks = BTreeMap::new();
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
        let print = print
            .as_str()
            .and_then(|print| u64::from_str_radix(print, 16).ok());
        locks.insert(uid, print.ok_or_else(bad)?);
    }
    Ok(locks)
}

/// Записать целиком или не записать вовсе.
pub fn write(path: &Path, locks: &BTreeMap<i64, u64>) -> io::Result<()> {
    let mut text = String::from("{\"version\":1,\"locks\":{");
    for (i, (uid, print)) in locks.iter().enumerate() {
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
        assert_eq!(read(&path), Ok(BTreeMap::new()));
        let locks = BTreeMap::from([(77, 0x0123_4567_89ab_cdef), (i64::MAX, u64::MAX)]);
        write(&path, &locks).unwrap();
        assert_eq!(read(&path), Ok(locks));
        fs::write(&path, "{\"locks\":{\"77\":\"не число\"}}").unwrap();
        assert!(read(&path).is_err());
        fs::remove_dir_all(folder).unwrap();
    }
}
