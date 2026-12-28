//! История одиночной игры (`SaveHistory`). Все края уже внутри .mgw.
#[cfg(unix)]
use std::os::unix::fs::MetadataExt;
#[cfg(windows)]
use std::os::windows::fs::MetadataExt;
use std::{
    cmp::Reverse,
    fs::{self, File, Metadata},
    io,
    path::{Path, PathBuf},
    time::SystemTime,
};

fn invalid() -> io::Error {
    io::Error::other("Мир или его история изменились либо недоступны")
}

/// Отсутствующий путь можно создать. По ссылкам не переходим даже для чтения.
pub(super) fn checked(path: &Path, kind: fn(&Metadata) -> bool) -> io::Result<Option<Metadata>> {
    let info = match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        other => other?,
    };
    if !kind(&info) || info.is_symlink() {
        return Err(invalid());
    }
    #[cfg(windows)]
    if info.file_attributes() & 0x400 != 0 {
        return Err(invalid());
    }
    #[cfg(unix)]
    if info.is_file() && info.nlink() != 1 {
        return Err(invalid());
    }
    Ok(Some(info))
}

/// Удалённый слот мог оставить записи, которые не принадлежат новому миру.
pub(super) fn reserved(path: &Path) -> io::Result<bool> {
    let root = path.parent().ok_or_else(invalid)?.join("history");
    if checked(&root, Metadata::is_dir)?.is_none() {
        return Ok(false);
    }
    let dir = root.join(path.file_name().ok_or_else(invalid)?);
    Ok(checked(&dir, Metadata::is_dir)?.is_some())
}

/// Путь нужен и при сбросе мастерской. У мира может ещё не быть истории.
pub(super) fn directory(own: &Path, path: &Path) -> io::Result<PathBuf> {
    let name = path.file_name().ok_or_else(invalid)?;
    if !super::is_own(path) || own.join(name).as_os_str() != path.as_os_str() {
        return Err(invalid());
    }
    let root = own.join("history");
    let dir = root.join(name);
    checked(own, Metadata::is_dir)?;
    checked(path, Metadata::is_file)?;
    checked(&root, Metadata::is_dir)?;
    checked(&dir, Metadata::is_dir)?;
    Ok(dir)
}

fn prepare(own: &Path, path: &Path, day: i64, bytes: &[u8]) -> io::Result<(PathBuf, SystemTime)> {
    let dir = directory(own, path)?;
    let info = checked(path, Metadata::is_file)?.ok_or_else(invalid)?;
    if info.len() != bytes.len() as u64 || fs::read(path)? != bytes {
        return Err(invalid());
    }
    let save = super::save::decode(bytes).map_err(|_| invalid())?;
    if save.grid().is_err() || save.summary().day != day {
        return Err(invalid());
    }
    fs::create_dir_all(&dir)?;
    Ok((dir, info.modified()?))
}

struct Record {
    path: PathBuf,
    kind: char,
    day: i64,
    info: Metadata,
}

/// Только ключи игры: d0, e1, u12, но не d01 и не временные файлы.
fn key(path: &Path) -> Option<(char, i64)> {
    if !super::is_own(path) {
        return None;
    }
    parse_key(path.file_stem()?.to_str()?)
}

fn parse_key(name: &str) -> Option<(char, i64)> {
    let mut name = name.chars();
    let kind = name.next()?;
    let tail = name.as_str();
    let day: i64 = tail.parse().ok()?;
    (matches!(kind, 'd' | 'e' | 'u') && day >= 0 && day.to_string() == tail).then_some((kind, day))
}

fn records(dir: &Path) -> io::Result<Vec<Record>> {
    let mut records = Vec::new();
    for file in fs::read_dir(dir)? {
        let path = file?.path();
        let Some((kind, day)) = key(&path) else {
            continue;
        };
        if let Some(info) = checked(&path, Metadata::is_file)? {
            records.push(Record {
                path,
                kind,
                day,
                info,
            });
        }
    }
    Ok(records)
}

/// До подмены проверяем записанные байты. Прежняя копия переживёт ошибку записи.
fn publish(path: &Path, bytes: &[u8], at: Option<SystemTime>) -> io::Result<()> {
    let temp = path.with_extension(format!("{}.tmp", std::process::id()));
    super::create(&temp, bytes)?;
    let result = (|| {
        if let Some(time) = at {
            File::options()
                .write(true)
                .open(&temp)?
                .set_modified(time)?;
        }
        checked(path, Metadata::is_file)?;
        fs::rename(&temp, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}

/// Единственный вход на мир. Сразу после рассвета или возврата такая копия уже есть.
pub(crate) fn entry(own: &Path, path: &Path, day: i64, bytes: &[u8]) -> io::Result<()> {
    let _guard = super::lock(own)?;
    let (dir, at) = prepare(own, path, day, bytes)?;
    let old = records(&dir)?;
    let mut covered = false;
    for copy in &old {
        if copy.info.len() == bytes.len() as u64 && fs::read(&copy.path)? == bytes {
            if copy.kind == 'e' {
                return Ok(());
            }
            covered = true;
        }
    }
    let next = dir.join(format!("e{}.mgw", day.max(0)));
    if !covered {
        publish(&next, bytes, Some(at))?;
    }
    for copy in old {
        if copy.kind == 'e' && (covered || copy.path != next) {
            fs::remove_file(copy.path)?;
        }
    }
    Ok(())
}

/// Три последних рассвета и три более старых с шагом в пять дней.
/// После возврата назад день с меньшим номером может быть новее.
pub(crate) fn dawn(own: &Path, path: &Path, day: i64, bytes: &[u8]) -> io::Result<()> {
    let _guard = super::lock(own)?;
    let (dir, _) = prepare(own, path, day, bytes)?;
    publish(&dir.join(format!("d{}.mgw", day.max(0))), bytes, None)?;
    let mut days = Vec::new();
    for copy in records(&dir)? {
        if copy.kind == 'd' {
            let time = super::unix(copy.info.modified()?);
            days.push((time, copy.day, copy.path));
        }
    }
    days.sort_unstable_by_key(|&(time, day, _)| Reverse((time, day)));
    let mut sparse = 0;
    for (_, day, path) in days.into_iter().skip(3) {
        if day % 5 == 0 && sparse < 3 {
            sparse += 1;
        } else {
            fs::remove_file(path)?;
        }
    }
    Ok(())
}

#[cfg(any(target_os = "android", test))]
mod godot;
mod named;
mod restore;
#[cfg(any(target_os = "android", test))]
pub(crate) use godot::import;
pub(crate) use named::Named;
pub(crate) use restore::{CopyInfo, History};

/// В атласе достаточно сосчитать имена. Файлы читаем при открытии списка.
pub(crate) fn count(path: &Path) -> usize {
    let Some(own) = path.parent() else { return 0 };
    directory(own, path)
        .and_then(|dir| records(&dir))
        .map_or(0, |files| files.len())
}

#[cfg(test)]
mod tests;
