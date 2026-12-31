//! Ошибка в игре: что о ней остаётся владельцу и тому, кто будет её чинить (docs/home-server.md, «Если край сломался»).

use mur_glitch_core::daily::Date;
use std::{
    backtrace::Backtrace,
    fs, io, panic,
    path::{Path, PathBuf},
    sync::{Mutex, MutexGuard, PoisonError},
};

/// Столько записей об ошибках лежит рядом с миром.
const KEPT: usize = 20;
static LAST: Mutex<String> = Mutex::new(String::new());
/// Рядом с каким миром об ошибках пишут.
static WORLD: Mutex<Option<PathBuf>> = Mutex::new(None);

fn open<T>(shelf: &Mutex<T>) -> MutexGuard<'_, T> {
    shelf.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Запоминать, на чём споткнулась программа. В журнал это пишется само, а нам оно нужно и в файле.
pub fn watch() {
    let usual = panic::take_hook();
    panic::set_hook(Box::new(move |error| {
        let words = format!("{error}\n\n{}", Backtrace::force_capture());
        *open(&LAST) = words;
        usual(error);
    }));
}

/// Что известно о последней ошибке. Пусто — о ней никто не спрашивал заранее.
pub fn last() -> String {
    open(&LAST).clone()
}

/// Дальше об ошибках пишем рядом с этим миром.
pub fn beside(world: &Path) {
    *open(&WORLD) = Some(world.into());
}

/// Сломался весь сервер: записать, что известно. В ответе — где. `None` — мир ещё не открывали или записать не вышло.
pub fn note(unix: i64) -> Option<PathBuf> {
    let world = open(&WORLD).clone()?;
    write(&world, unix, &last()).ok()
}

/// Записать об ошибке рядом с миром. В ответе — где.
pub fn write(world: &Path, unix: i64, story: &str) -> io::Result<PathBuf> {
    let folder = world.with_extension("crashes");
    fs::create_dir_all(&folder)?;
    let day = Date::of_clock(unix).number();
    let seconds = unix.rem_euclid(24 * 60 * 60);
    let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60);
    let name = format!("{day}-{hours:02}{minutes:02}{rest:02}.txt");
    let path = folder.join(name);
    let version = crate::flags::version();
    fs::write(&path, format!("mur-server {version}\n{story}\n"))?;
    let files = fs::read_dir(&folder)?.filter_map(|file| Some(file.ok()?.path()));
    let mut notes: Vec<PathBuf> = files
        .filter(|path| path.extension().is_some_and(|end| end == "txt"))
        .collect();
    notes.sort();
    let extra = notes.len().saturating_sub(KEPT);
    notes[..extra].iter().try_for_each(fs::remove_file)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn notes_about_errors_do_not_pile_up() {
        let folder = std::env::temp_dir().join(format!("mur-crash-{}", std::process::id()));
        let world = folder.join("Мурра.mgw");
        for n in 0..KEPT as i64 + 5 {
            let path = write(&world, 1_798_700_000 + n, "край: meadow").unwrap();
            assert!(fs::read_to_string(path).unwrap().contains("край: meadow"));
        }
        let notes = fs::read_dir(folder.join("Мурра.crashes")).unwrap();
        assert_eq!(notes.count(), KEPT);
        fs::remove_dir_all(folder).unwrap();
    }
}
