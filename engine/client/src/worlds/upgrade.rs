//! Первый запуск поверх Godot на Android. В files/ лежит user:// прежней игры.
//! Сначала собираем копии в соседней папке. Одна смена имени публикует и миры,
//! и основу кошелька. Повторный запуск никогда не начисляет деньги заново.
//!
//! Битый файл перенос не останавливает. Вернуться на прежнюю игру телефон уже не даст, и игра, в которую
//! нельзя войти, хуже мира, который не открылся. Исходники остаются на месте, а такой мир видно в атласе.
//! Не вышло записать копию, например кончилось место, — перенос начнётся заново при следующем запуске.
use super::{flights, history, save, slot, with_parks, Favorites, Park, FOLDERS};
use crate::{
    title::{centered, page, panel, BORDER, GOLD, INK, LIGHT, TEXT},
    tr::Lang,
};
use mur_glitch_core::{
    editor::sketches::Album, godot::ConfigFile, legacy_save::LegacySave, profile::Profile,
    terrain::Biome,
};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, Metadata},
    io::{self, Write},
    path::{Path, PathBuf},
    time::SystemTime,
};

#[cfg(test)]
mod tests;

const MARK: &str = "upgrade-v1";
const SOURCE: &str = "godot";
const STAGE: &str = ".mur-android-v1.pending";
const PROFILE: &str = "profile.cfg";
/// Файлы больше этого игра не писала.
const SIZE_MAX: u64 = 64 * 1024 * 1024;

fn invalid() -> io::Error {
    io::Error::other("Не удалось проверить сохранения. Исходные данные на месте")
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

/// Байты файла старой игры. `None` — его нет, он не наш или телефон его не читает.
fn bytes(path: &Path) -> Option<Vec<u8>> {
    let info = history::checked(path, Metadata::is_file).ok()??;
    (info.len() <= SIZE_MAX).then(|| fs::read(path).ok())?
}

/// Что стоит на месте файла старой игры.
enum Found<T> {
    Whole(T, SystemTime),
    Torn,
    Nothing,
}

/// После обрыва записи уцелеть мог только временный файл. Сначала
/// проверяем основную запись, даже если у временной более поздняя дата.
fn read<T>(path: &Path, parse: impl Fn(&[u8]) -> Option<T>) -> Found<T> {
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".tmp");
    for file in [path.to_path_buf(), tmp.into()] {
        if let Some(data) = bytes(&file).and_then(|bytes| parse(&bytes)) {
            return Found::Whole(data, time(&file));
        }
    }
    // У оборванной первой записи один .tmp, а самого файла у Godot нет.
    if path.exists() {
        Found::Torn
    } else {
        Found::Nothing
    }
}

fn time(path: &Path) -> SystemTime {
    let time = path.metadata().and_then(|file| file.modified());
    time.unwrap_or(SystemTime::UNIX_EPOCH)
}

fn base(own: &Path) -> PathBuf {
    own.join(SOURCE).join(FOLDERS[0])
}

/// Профиль старой игры. Запись оборвалась — берём, что уцелело до места обрыва, как и она сама.
fn original_profile(old: &Path) -> Option<Vec<u8>> {
    let path = old.join(PROFILE);
    let whole = read(&path, |bytes| {
        let config = ConfigFile::parse(bytes).ok()?;
        (!config.values.is_empty()).then(|| bytes.to_owned())
    });
    if let Found::Whole(bytes, _) = whole {
        return Some(bytes);
    }
    let mut torn = bytes(&path)?;
    while ConfigFile::parse(&torn).is_err() {
        torn.truncate(torn.iter().rposition(|&b| b == b'\n').unwrap_or(0));
    }
    Some(torn)
}

fn profile(own: &Path, old: &Path) -> io::Result<bool> {
    // Здесь только настройки. Подключаем их тем же способом, что на ПК.
    // При изменении настроек пишет settings.cfg, кошелёк ведёт разницу от этой копии.
    let folder = base(own);
    fs::create_dir_all(&folder)?;
    let source = original_profile(old);
    if let Some(bytes) = &source {
        copy(&folder.join(PROFILE), bytes)?;
    }
    let sketches = "sketches.cfg";
    let album = read(&old.join(sketches), |bytes| {
        Album::read(bytes).map(|_| bytes.to_owned())
    });
    if let Found::Whole(bytes, _) = album {
        copy(&own.join(sketches), &bytes)?;
    }
    Ok(source.is_some())
}

/// Копия профиля — основа кошелька. Пропала или изменилась — берём её заново из папки старой игры: туда никто не пишет.
fn mend_profile(own: &Path, old: &Path) -> io::Result<()> {
    let path = base(own).join(PROFILE);
    let Some(original) = original_profile(old) else {
        return Ok(());
    };
    if bytes(&path).is_some_and(|copy| copy == original) {
        return Ok(());
    }
    fs::create_dir_all(base(own))?;
    let draft = path.with_extension("new");
    let _ = fs::remove_file(&draft);
    copy(&draft, &original)?;
    fs::rename(draft, path)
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
            names.extend(slot(Path::new(name)).map(str::to_owned));
        }
    }
    Ok(names)
}

fn main_file(old: &Path, id: &str) -> PathBuf {
    old.join(format!("save_{id}.sav"))
}

fn tree(bytes: &[u8]) -> Option<LegacySave> {
    let save = LegacySave::read(bytes).ok()?;
    save.grid().ok()?;
    Some(save)
}

/// Мир и края, куда летал котолёт. `is_strict` — край не прочитался, и мир целым не считаем.
fn world(old: &Path, id: &str, is_strict: bool) -> Found<LegacySave> {
    let (save, time) = match read(&main_file(old, id), tree) {
        Found::Whole(save, time) => (save, time),
        Found::Torn => return Found::Torn,
        Found::Nothing => return Found::Nothing,
    };
    let mut parks = Vec::new();
    for land in Biome::ALL {
        let path = old.join(format!("save_{id}@{}.sav", land.id()));
        let park = read(&path, |bytes| tree(bytes).map(|_| bytes.to_owned()));
        let (file, at) = match park {
            Found::Whole(file, at) => (file, at),
            Found::Torn if is_strict => return Found::Torn,
            Found::Torn | Found::Nothing => continue,
        };
        let written = super::unix(at);
        parks.push(Park {
            land,
            file,
            written,
        });
    }
    // Не пересобираем через GameWorld: у истории могут быть разделы,
    // которые эта версия ещё не меняет. Время нужно для роста вдали от мира.
    Found::Whole(with_parks(save, parks), time)
}

fn write(target: &Path, save: &LegacySave, time: SystemTime) -> io::Result<()> {
    super::create(target, &save::encode(&save.data))?;
    let output = File::options().write(true).open(target)?;
    output.set_modified(time)?;
    output.sync_all()
}

/// Целой копии в истории нет. Мир без пропавшего края всё ещё можно открыть, а нечитаемый кладём рядом с профилем:
/// оттуда атлас покажет его, как на ПК, и скажет, что файл повреждён.
fn salvage(old: &Path, own: &Path, id: &str) -> io::Result<()> {
    if let Found::Whole(save, time) = world(old, id, false) {
        return write(&own.join(format!("{id}.mgw")), &save, time);
    }
    let path = main_file(old, id);
    match bytes(&path) {
        Some(torn) => {
            let target = base(own).join(format!("save_{id}.sav"));
            copy(&target, &torn)?;
            let output = File::options().write(true).open(target)?;
            output.set_modified(time(&path))
        }
        None => Ok(()),
    }
}

fn populate(old: &Path, own: &Path) -> io::Result<()> {
    let has_profile = profile(own, old)?;
    let mut paths = BTreeMap::new();
    for id in slots(old)? {
        let output = own.join(format!("{id}.mgw"));
        match world(old, &id, true) {
            Found::Whole(save, time) => write(&output, &save, time)?,
            // Есть шанс вернуть мир из истории, целиком и со всеми краями.
            Found::Torn => (),
            Found::Nothing => continue,
        }
        paths.insert(id, output);
    }
    for id in history::import(own, old, &paths)? {
        salvage(old, own, &id)?;
    }
    for id in super::favorites::inherited(old) {
        if let Some(path) = paths.get(&id).filter(|path| path.is_file()) {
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
        // Папку с отметкой публикует только сам перенос. Чужую не трогаем.
        if history::checked(&own.join(MARK), Metadata::is_file)?.is_none() {
            return Err(invalid());
        }
        return mend_profile(&own, dir);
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

/// Есть ли что переносить: старая игра здесь была, а новая ещё нет.
pub(crate) fn is_ahead(dir: &Path) -> bool {
    let is_moved = dir.join("worlds").join(MARK).exists();
    let has_worlds = || slots(dir).is_ok_and(|slots| !slots.is_empty());
    !is_moved && (dir.join(PROFILE).exists() || has_worlds())
}

/// Язык, на котором играли в старую игру. Не выбирали — русский.
pub(crate) fn language(dir: &Path) -> Lang {
    let config = original_profile(dir).and_then(|bytes| ConfigFile::parse(&bytes).ok());
    let profile = config.map(|config| Profile::read(&config));
    profile.map_or(Lang::default(), |profile| {
        Lang::from_code(&profile.language)
    })
}

/// Экран до первого кадра. Пока перенос не завершён, выбор мира недоступен.
pub(crate) fn notice(pixels: &mut [u32], lang: Lang, failed: bool) {
    let mut c = crate::Canvas::new(pixels, (640, 360));
    let [heading, info, help, last] = words(failed).map(|words| lang.text(words));
    page(&mut c, heading, 3);
    panel(&mut c, (60, 106, 520, 132), BORDER, INK);
    centered(&mut c, 320, 139, 2, info, TEXT);
    centered(&mut c, 320, 184, 2, help, if failed { GOLD } else { LIGHT });
    centered(&mut c, 320, 304, 2, last, GOLD);
}

/// Заголовок, две строки в рамке и строка под ней.
fn words(failed: bool) -> [&'static str; 4] {
    if failed {
        [
            "Переезд не удался",
            "Твои миры целы, но копии не записались",
            "Освободи место и открой игру ещё раз",
            "Не удаляй игру: вместе с ней пропадут миры",
        ]
    } else {
        [
            "Переезжаем!",
            "Собираем твои миры и котика",
            "Это займёт несколько секунд",
            "Подожди, игра сейчас откроется",
        ]
    }
}
