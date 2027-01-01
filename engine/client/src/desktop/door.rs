//! Открытая дверь (docs/home-server.md): игра поднимает свой мир сервером, а сервер — это она сама, только с флагом
//! `--server`. Игру закроют, а он останется ждать друзей.
use super::renew::Place;
use mur_episode::{App, Raise};
use mur_server::{
    renew::{hand_over, Shell},
    serve, signals, End,
};
use std::{
    env,
    ffi::OsString,
    fs::{self, File},
    io,
    path::{Path, PathBuf},
    process::{Command, ExitCode, Stdio},
};

/// Сервер подняла игра, а не взрослый: вот слова для значка у часов, на языке игрока.
const WORDS: &str = "MUR_DOOR_WORDS";

/// Флаги сервера, если программу открыли им. С `--visit=` её зовёт проба новой версии: зайти гостем в копию мира.
pub fn flags(arguments: impl Iterator<Item = OsString>) -> Option<Vec<String>> {
    let flags = arguments.map(|flag| flag.to_string_lossy().into_owned());
    let flags: Vec<String> = flags.collect();
    let is_server = |flag: &String| {
        flag == "--server" || flag.starts_with("--server=") || flag.starts_with("--visit=")
    };
    flags.iter().any(is_server).then_some(flags)
}

/// Работать сервером, пока не остановят.
pub fn stand(flags: Vec<String>) -> ExitCode {
    let words = env::var(WORDS).ok();
    // Проба новой версии — отдельные программы, и второй значок им ни к чему.
    env::remove_var(WORDS);
    let sign = words.as_deref().and_then(|words| sign(words, &flags));
    if words.is_none() {
        crate::system::show_server();
    }
    let end = serve(flags, Shell::Game);
    drop(sign);
    match end {
        End::Over(code) => code,
        End::Renewed(place) => {
            if let Some(words) = words {
                env::set_var(WORDS, words);
            }
            hand_over(&place)
        }
    }
}

/// Значок у часов. «Закрыть дверь» оставляет в папке мира записку, и мир вернётся в игру, когда её откроют.
fn sign(words: &str, flags: &[String]) -> Option<crate::system::Tray> {
    let mut words = words.split('\n').map(String::from);
    let words = [words.next()?, words.next()?, words.next()?];
    let folder = flags.iter().find_map(|flag| flag.strip_prefix("--folder="));
    let note = Path::new(folder?).join(mur_episode::CLOSED);
    crate::system::hang(words, move || {
        let _ = fs::write(&note, "");
        signals::ask();
    })
}

/// Программа игры. Она могла уже обновиться, поэтому берём ту, что лежит на своём месте сейчас.
fn program(place: Option<&Place>) -> io::Result<PathBuf> {
    let program = place.map(|place| place.program().to_owned());
    program.map_or_else(env::current_exe, Ok)
}

/// Открывать ли дверь, когда включают компьютер: система запустит игру с ключом `--door`, а та сделает [`wake`].
pub fn at_boot(place: Option<&Place>, on: bool) -> io::Result<()> {
    crate::system::at_boot(&program(place)?, on)
}

/// Компьютер включили. Окна никто не увидит: поднять сервер за открытой дверью и уйти. Двери уже нет или сама она больше не
/// открывается — пусть нас больше не будят.
pub fn wake() -> io::Result<()> {
    let place = Place::find();
    let mut app = App::game(&crate::system::own_folder()?)?.with_server(mur_glitch_net::SERVER);
    app.wake();
    if let Some(raise) = app.asks_server() {
        open(place.as_ref(), &raise)?;
    }
    match app.asks_at_boot() {
        Some(on) => at_boot(place.as_ref(), on),
        None => Ok(()),
    }
}

/// Поднять сервер этой же программой.
pub fn open(place: Option<&Place>, raise: &Raise) -> io::Result<()> {
    let journal = File::create(&raise.journal)?;
    let mut server = Command::new(program(place)?);
    server.args(&raise.flags).stdin(Stdio::null());
    server.env(WORDS, raise.words.join("\n"));
    server.stdout(journal.try_clone()?).stderr(journal);
    #[cfg(unix)]
    {
        // Закроют терминал, из которого открыли игру, а сервер останется.
        use std::os::unix::process::CommandExt;
        server.process_group(0);
    }
    let mut server = server.spawn()?;
    // Пока игра открыта, остановленный сервер не должен висеть в списке программ.
    std::thread::spawn(move || server.wait());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_server_is_called_by_its_flag_and_the_game_is_not() {
        let read = |line: &str| flags(line.split_whitespace().map(OsString::from));
        assert_eq!(read(""), None);
        assert_eq!(read("--lang=en мир.mgw --version=0.1.0"), None);
        assert_eq!(read("--serverless --visitor"), None);
        let own = ["--name=Мурград", "--server"].map(String::from);
        assert_eq!(read("--name=Мурград --server"), Some(own.to_vec()));
        assert!(read("--server=0 --folder=миры").is_some());
        assert!(read("--visit=127.0.0.1:24642").is_some());
    }
}
