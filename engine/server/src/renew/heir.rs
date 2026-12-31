//! Новая программа встаёт на место прежней и открывается вместо неё. Между ними — записка рядом с программой: какую версию
//! поставили. Поднялась — новая её стирает. Не поднялась — пишет об этом, возвращает прежнюю на место и открывает её.

use mur_renew::Place;
use std::{fs, io, path::PathBuf, process::ExitCode};

/// Так кончается записка о версии, которая не поднялась.
const FAILED: &str = " не поднялась";
/// Эти флаги — на один запуск.
const ONCE: [&str; 4] = ["--new-world", "--load", "--version", "--channel"];

/// Что сказано в записке.
#[derive(Debug, PartialEq)]
pub enum Note {
    /// Эту версию только что поставили, и это она сама.
    Fresh,
    /// Такая версия не поднялась, и работает снова прежняя.
    Failed(String),
}

impl Note {
    pub fn read(place: &Place) -> Option<Self> {
        let note = fs::read_to_string(path(place)).ok()?;
        let failed = note.strip_suffix(FAILED);
        Some(failed.map_or(Self::Fresh, |version| Self::Failed(version.into())))
    }

    /// Ставим эту версию.
    pub fn write(place: &Place, version: &str) -> io::Result<()> {
        fs::write(path(place), version)
    }

    pub fn erase(place: &Place) {
        let _ = fs::remove_file(path(place));
    }
}

fn path(place: &Place) -> PathBuf {
    place.program().with_extension("renew.txt")
}

/// Имя флага без значения.
pub(super) fn name(arg: &str) -> &str {
    arg.split_once('=').map_or(arg, |(name, _)| name)
}

/// Новая версия не поднялась: на её место встаёт прежняя. `false` — возвращать нечего.
pub fn give_back(place: &Place) -> bool {
    let version = fs::read_to_string(path(place)).unwrap_or_default();
    let is_back = place.restore().is_ok();
    if is_back {
        let _ = Note::write(place, &format!("{version}{FAILED}"));
    }
    is_back
}

/// Отдать мир программе, которая теперь на этом месте. На Unix она становится этим же процессом: ни служба, ни терминал
/// ничего не заметят.
#[cfg(unix)]
pub fn hand_over(place: &Place) -> ExitCode {
    use std::os::unix::process::CommandExt;
    loop {
        if crate::signals::asked() {
            return ExitCode::SUCCESS;
        }
        // Отсюда возвращаются, только если открыть её не вышло.
        let error = again(place).exec();
        eprintln!("ОБНОВЛЕНИЕ: программа не открылась: {error}");
        if !give_back(place) {
            return ExitCode::from(2);
        }
    }
}

/// Отдать мир программе, которая теперь на этом месте. Стать ею процесс в Windows не может, а с первой программой закрылось
/// бы и окно. Поэтому первая остаётся ждать, а каждая следующая просит её открыть новую.
#[cfg(not(unix))]
pub fn hand_over(place: &Place) -> ExitCode {
    /// Программу открыла другая и ждёт её.
    const HEIR: &str = "MUR_SERVER_HEIR";
    /// С таким кодом выходит та, вместо которой пора открыть новую.
    const AGAIN: u8 = 75;
    if std::env::var_os(HEIR).is_some() {
        return ExitCode::from(AGAIN);
    }
    loop {
        let mut heir = again(place);
        match heir.env(HEIR, "1").spawn().and_then(|mut heir| heir.wait()) {
            Ok(code) if code.code() == Some(AGAIN.into()) => {
                if crate::signals::asked() {
                    return ExitCode::SUCCESS;
                }
            }
            Ok(code) => {
                if !code.success() {
                    crate::window::wait_for_reader();
                }
                let code = code.code().and_then(|code| u8::try_from(code).ok());
                return ExitCode::from(code.unwrap_or(1));
            }
            Err(error) => {
                eprintln!("ОБНОВЛЕНИЕ: программа не открылась: {error}");
                if !give_back(place) {
                    return ExitCode::from(2);
                }
            }
        }
    }
}

fn again(place: &Place) -> std::process::Command {
    place.again(|arg| !ONCE.contains(&name(arg)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_note_tells_the_new_program_from_the_old_one() {
        let folder = std::env::temp_dir().join(format!("mur-heir-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let place = Place::at(folder.join("mur-server.exe"));
        fs::write(place.program(), "прежняя").unwrap();
        fs::write(place.fresh(), "новая").unwrap();
        assert_eq!(Note::read(&place), None);
        Note::write(&place, "0.94.15").unwrap();
        place.swap().unwrap();
        assert_eq!(Note::read(&place), Some(Note::Fresh));
        // Новая не поднялась.
        assert!(give_back(&place));
        assert_eq!(fs::read_to_string(place.program()).unwrap(), "прежняя");
        let failed = Note::Failed("0.94.15".into());
        assert_eq!(Note::read(&place), Some(failed));
        assert!(!give_back(&place), "прежняя уже на месте");
        Note::erase(&place);
        assert_eq!(Note::read(&place), None);
        fs::remove_dir_all(folder).unwrap();
    }
}
