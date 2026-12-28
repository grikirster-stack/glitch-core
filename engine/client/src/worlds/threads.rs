//! Пожизненные покупки за лепестки. В старом профиле ничего не меняем.
use std::{
    fs::{self, File},
    io::{self, Write},
    path::Path,
};

const FILE: &str = "threads.txt";
const LOCK: &str = "threads.lock";

fn invalid() -> io::Error {
    io::Error::new(
        io::ErrorKind::InvalidData,
        "Не удалось прочитать нитки света",
    )
}

pub(super) fn read(own: &Path) -> io::Result<u8> {
    let path = own.join(FILE);
    match path.symlink_metadata() {
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(0),
        Err(err) => return Err(err),
        Ok(info) if info.is_file() && info.len() == 3 => (),
        _ => return Err(invalid()),
    }
    let text = fs::read_to_string(path)?;
    let hex = text.strip_suffix('\n').ok_or_else(invalid)?;
    if hex.len() != 2 || !hex.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(invalid());
    }
    u8::from_str_radix(hex, 16).map_err(|_| invalid())
}

// Для показа годится и уцелевшая часть профиля. При покупке нельзя принять
// нечитаемую старую запись за отсутствие ниток и взять плату второй раз.
fn profile_bits(path: &Path) -> io::Result<Option<u8>> {
    let bytes = match fs::read(path) {
        Ok(bytes) => bytes,
        Err(e)
            if e.kind() == io::ErrorKind::NotFound
                && path
                    .symlink_metadata()
                    .is_err_and(|e| e.kind() == io::ErrorKind::NotFound) =>
        {
            return Ok(None)
        }
        Err(e) => return Err(e),
    };
    let config = super::ConfigFile::parse(&bytes).map_err(|_| invalid())?;
    match config.get("atelier", "light") {
        None => Ok(Some(0)),
        Some(value) => value.as_int().map(|n| Some(n as u8)).ok_or_else(invalid),
    }
}

fn known(own: &Path, godot: Option<&Path>) -> io::Result<u8> {
    let settings = profile_bits(&own.join(super::SETTINGS))?.unwrap_or_default();
    if let Some(root) = godot {
        for folder in super::FOLDERS {
            if let Some(mask) = profile_bits(&root.join(folder).join("profile.cfg"))? {
                return Ok(mask | settings);
            }
        }
    }
    Ok(settings)
}

/// Если другое окно успело купить ту же нитку, оно уже заплатило за неё.
/// Возвращаем прежнюю маску, чтобы не списывать лепестки повторно.
pub(crate) fn grant_thread(own: &Path, godot: Option<&Path>, bit: u8) -> io::Result<u8> {
    if !bit.is_power_of_two() {
        return Err(invalid());
    }
    fs::create_dir_all(own)?;
    // Система отпускает блокировку при выходе, в том числе аварийном.
    let lock = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(own.join(LOCK))?;
    lock.try_lock()?;
    let local = read(own)?;
    let previous = known(own, godot)? | local;
    if previous & bit != 0 {
        return Ok(previous);
    }
    // Уникальное имя оставляет оборванную запись в покое.
    use std::hash::{BuildHasher, RandomState};
    let id = RandomState::new().hash_one(bit);
    let temp = own.join(format!("threads-{id:016x}.new"));
    let mut file = File::create_new(&temp)?;
    let result = (|| {
        let text = format!("{:02x}\n", local | bit);
        file.write_all(text.as_bytes())?;
        file.sync_all()?;
        drop(file);
        if fs::read(&temp)? != text.as_bytes() {
            return Err(invalid());
        }
        fs::rename(&temp, own.join(FILE))?;
        Ok(previous)
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}
