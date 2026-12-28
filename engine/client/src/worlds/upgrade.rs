//! Первый запуск поверх Godot на Android. В files/ лежит user:// прежней игры.
//! Сначала проверяем копии в соседней папке. Одна смена имени публикует и миры,
//! и основу кошелька. Повторный запуск никогда не начисляет деньги заново.
use super::{flights, history, save, slot, with_parks, Favorites, Park, FOLDERS};
use mur_glitch_core::{
    editor::sketches::Album, godot::ConfigFile, legacy_save::LegacySave, terrain::Biome,
};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, Metadata},
    io::{self, Write},
    path::{Path, PathBuf},
};

#[cfg(test)]
mod tests;

const MARK: &str = "upgrade-v1";
const SOURCE: &str = "godot";
const STAGE: &str = ".mur-android-v1.pending";

fn invalid() -> io::Error {
    io::Error::other("Не удалось проверить сохранения. Исходные данные на месте")
}

fn exists(path: &Path) -> io::Result<bool> {
    Ok(history::checked(path, Metadata::is_file)?.is_some())
}

fn copy(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let mut file = File::create_new(path)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    drop(file);
    if fs::read(path)? != bytes {
        return Err(invalid());
    }
    Ok(())
}

// После обрыва записи уцелеть мог только временный файл. Сначала
// проверяем основную запись, даже если у временной более поздняя дата.
fn read<T>(path: &Path, parse: impl Fn(&[u8]) -> Option<T>) -> io::Result<Option<(PathBuf, T)>> {
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".tmp");
    let mut found = false;
    for file in [path.to_path_buf(), tmp.into()] {
        if let Some(info) = history::checked(&file, Metadata::is_file)? {
            found = true;
            if info.len() <= 64 * 1024 * 1024 {
                if let Some(data) = parse(&fs::read(&file)?) {
                    return Ok(Some((file, data)));
                }
            }
        }
    }
    // У оборванной первой записи один .tmp, а самого слота у Godot нет.
    // Такой черновик не должен отбрасывать целый мир или его края.
    if found && (path.extension().is_none_or(|ext| ext != "sav") || exists(path)?) {
        Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "Файл старой игры повреждён",
        ))
    } else {
        Ok(None)
    }
}

fn base(own: &Path) -> PathBuf {
    own.join(SOURCE).join(FOLDERS[0])
}

fn original_profile(old: &Path) -> io::Result<Option<(PathBuf, Vec<u8>)>> {
    read(&old.join("profile.cfg"), |bytes| {
        let config = ConfigFile::parse(bytes).ok()?;
        (!config.values.is_empty()).then(|| bytes.to_owned())
    })
}

fn profile(own: &Path, old: &Path) -> io::Result<bool> {
    // Здесь только настройки. Подключаем их тем же способом, что на ПК.
    // При изменении настроек пишет settings.cfg, кошелёк ведёт разницу от этой копии.
    let folder = base(own);
    fs::create_dir_all(&folder)?;
    let source = original_profile(old)?;
    if let Some((_, bytes)) = &source {
        copy(&folder.join("profile.cfg"), bytes)?;
    }
    if let Some((_, bytes)) = read(&old.join("sketches.cfg"), |bytes| {
        Album::read(bytes).map(|_| bytes.to_owned())
    })? {
        copy(&own.join("sketches.cfg"), &bytes)?;
    }
    Ok(source.is_some())
}

fn slots(old: &Path) -> io::Result<BTreeSet<String>> {
    let mut names = BTreeSet::new();
    for entry in fs::read_dir(old)? {
        let path = entry?.path();
        let Some(name) = path.file_name().and_then(|f| f.to_str()) else {
            continue;
        };
        let name = name.strip_suffix(".tmp").unwrap_or(name);
        if name.starts_with("save_") && name.ends_with(".sav") {
            if let Some(id) = slot(Path::new(name)) {
                if id.contains(['/', '\\', ':']) || id.chars().any(char::is_control) {
                    return Err(invalid());
                }
                names.insert(id.to_owned());
            }
        }
    }
    Ok(names)
}

fn world(old: &Path, id: &str, target: &Path) -> io::Result<bool> {
    let path = old.join(format!("save_{id}.sav"));
    let main = read(&path, |bytes| {
        let save = LegacySave::read(bytes).ok()?;
        save.grid().ok()?;
        Some(save)
    });
    let (source, tree) = match main {
        Ok(Some(pair)) => pair,
        // Ещё есть шанс вернуть мир из целой копии со всеми её краями.
        Err(err) if err.kind() == io::ErrorKind::InvalidData => return Ok(true),
        Ok(None) => return Ok(false),
        Err(err) => return Err(err),
    };
    let mut parks = Vec::new();
    for land in Biome::ALL {
        let path = old.join(format!("save_{id}@{}.sav", land.id()));
        let park = read(&path, |bytes| {
            LegacySave::read(bytes).ok()?.grid().ok()?;
            Some(bytes.to_owned())
        });
        let park = match park {
            Err(err) if err.kind() == io::ErrorKind::InvalidData => return Ok(true),
            other => other?,
        };
        if let Some((source, file)) = park {
            let written = super::unix(source.metadata()?.modified()?);
            parks.push(Park {
                land,
                file,
                written,
            });
        }
    }
    // Не пересобираем через GameWorld: у истории могут быть разделы,
    // которые эта версия ещё не меняет. Время нужно для роста вдали от мира.
    let bytes = save::encode(&with_parks(tree, parks).data);
    super::create(target, &bytes)?;
    let output = File::options().write(true).open(target)?;
    output.set_modified(source.metadata()?.modified()?)?;
    output.sync_all()?;
    Ok(true)
}

fn populate(old: &Path, own: &Path) -> io::Result<()> {
    let has_profile = profile(own, old)?;
    let mut paths = BTreeMap::new();
    for id in slots(old)? {
        let output = own.join(format!("{id}.mgw"));
        if world(old, &id, &output)? {
            paths.insert(id, output);
        }
    }
    history::import(own, old, &paths)?;
    for path in paths.values() {
        if !exists(path)? {
            return Err(invalid());
        }
    }
    for id in super::favorites::inherited(old) {
        if let Some(path) = paths.get(&id) {
            Favorites::set(own, None, path, true)?;
        }
    }
    flights::import(own, old)?;
    copy(
        &own.join(MARK),
        if has_profile { b"profile" } else { b"new" },
    )
}

pub(crate) fn prepare(dir: &Path) -> io::Result<()> {
    history::checked(dir, Metadata::is_dir)?.ok_or_else(invalid)?;
    let guard = dir.join(".mur-android-v1.lock");
    history::checked(&guard, Metadata::is_file)?;
    let guard = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(guard)?;
    guard.lock()?;
    let own = dir.join("worlds");
    if history::checked(&own, Metadata::is_dir)?.is_some() {
        let marker = own.join(MARK);
        if !exists(&marker)? {
            return Err(invalid());
        }
        // Нельзя открыть кошелёк с нулевой основой вместо пропавшего профиля.
        return match fs::read(marker)?.as_slice() {
            b"new" => Ok(()),
            b"profile" => {
                let profile = base(&own).join("profile.cfg");
                let (_, original) = original_profile(dir)?.ok_or_else(invalid)?;
                if exists(&profile)? && fs::read(profile)? == original {
                    Ok(())
                } else {
                    Err(invalid())
                }
            }
            _ => Err(invalid()),
        };
    }

    // После остановки процесса под замком осталась только незавершённая
    // копия. Папка Godot и уже опубликованные файлы сюда никогда не попадают.
    let pending = dir.join(STAGE);
    if history::checked(&pending, Metadata::is_dir)?.is_some() {
        fs::remove_dir_all(&pending)?;
    }
    fs::create_dir(&pending)?;
    let result = populate(dir, &pending).and_then(|()| {
        #[cfg(unix)]
        File::open(&pending)?.sync_all()?;
        fs::rename(&pending, &own)
    });
    if result.is_err() {
        let _ = fs::remove_dir_all(&pending);
    }
    result?;
    #[cfg(unix)]
    File::open(dir)?.sync_all()?;
    Ok(())
}

pub(crate) fn start(dir: &Path) -> io::Result<crate::App> {
    Ok(crate::App::game(dir)?
        .with_saves(dir.join("worlds").join(SOURCE))
        .at_menu())
}

/// Экран до первого кадра. Пока перенос не завершён, выбор мира недоступен.
pub(crate) fn notice(pixels: &mut [u32], failed: bool) {
    use crate::title::{centered, page, panel, BORDER, GOLD, INK, LIGHT, TEXT};
    let mut c = crate::Canvas::new(pixels, (640, 360));
    let (heading, info, help) = if failed {
        (
            "Перенос остановлен",
            "Старые файлы остались на месте",
            "Проверь место и перезапусти игру",
        )
    } else {
        (
            "Перенос игры",
            "Проверяем копии миров и профиль",
            "Оригиналы останутся на телефоне",
        )
    };
    page(&mut c, heading, 3);
    panel(&mut c, (60, 106, 520, 132), BORDER, INK);
    centered(&mut c, 320, 139, 2, info, TEXT);
    centered(&mut c, 320, 184, 2, help, if failed { GOLD } else { LIGHT });
    centered(
        &mut c,
        320,
        304,
        2,
        if failed {
            "Не удаляй игру и её данные"
        } else {
            "Прогресс в Rust хранится отдельно"
        },
        GOLD,
    );
}
