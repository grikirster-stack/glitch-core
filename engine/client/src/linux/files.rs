//! Окна, которые рисует рабочий стол: выбор файла и сообщение об ошибке. Своих у X11 нет, их показывает `zenity` из GNOME
//! или `kdialog` из KDE.
use std::{
    env,
    ffi::OsString,
    os::unix::ffi::OsStringExt,
    path::PathBuf,
    process::{Command, Output, Stdio},
    sync::mpsc::{channel, Receiver},
    thread,
};

const MASKS: &str = "*.mgw *.mursave *.sav";

/// Чем кончился выбор файла. `None` внутри — игрок передумал или окно показать нечем.
pub type Choice = Receiver<Option<PathBuf>>;

/// Показать окно и дождаться ответа. `None` — показать нечем.
fn show(zenity: &[&str], kdialog: &[&str]) -> Option<Output> {
    let window = |name: &str, words: &[&str]| {
        let mut window = Command::new(name);
        window.args(words).stderr(Stdio::null());
        window
    };
    // Язык из настроек бывает и не установлен. Русских слов zenity тогда не берёт, а с буквами, которые есть у любого
    // Linux, берёт.
    let mut again = window("zenity", zenity);
    again.env("LC_ALL", "C.UTF-8");
    let mut answers = [window("zenity", zenity), again, window("kdialog", kdialog)]
        .into_iter()
        .filter_map(|mut window| window.output().ok());
    // Ноль — «да», единица — «нет». С любым другим ответом окна и не было.
    answers.find(|answer| matches!(answer.status.code(), Some(0 | 1)))
}

/// Спросить у игрока файл мира. Слова окна — название, «Миры» и «Все файлы». Игра при этом не замирает.
pub fn pick([title, worlds, all]: [String; 3]) -> Choice {
    let (post, choice) = channel();
    let ask = move || {
        let home = env::var("HOME").unwrap_or_else(|_| "/".into());
        let worlds_only = format!("{worlds} | {MASKS}");
        let any = format!("{all} | *");
        let zenity = [
            "--file-selection",
            "--title",
            &title,
            "--file-filter",
            &worlds_only,
            "--file-filter",
            &any,
        ];
        let filters = format!("{MASKS}|{worlds}\n*|{all}");
        let kdialog = ["--title", &title, "--getopenfilename", &home, &filters];
        let chosen = show(&zenity, &kdialog).filter(|answer| answer.status.success());
        let path = chosen.map(|answer| {
            let mut path = answer.stdout;
            // После пути обе программы переводят строку.
            path.truncate(path.trim_ascii_end().len());
            PathBuf::from(OsString::from_vec(path))
        });
        let _ = post.send(path.filter(|path| !path.as_os_str().is_empty()));
    };
    let _ = thread::Builder::new().spawn(ask);
    choice
}

/// Сказать об ошибке окном, а в терминале — словами. Окна может и не быть, тогда останутся слова.
pub fn complain(title: &str, words: &str) {
    eprintln!("{title}: {words}");
    show(
        &["--error", "--no-markup", "--title", title, "--text", words],
        &["--title", title, "--error", words],
    );
}
