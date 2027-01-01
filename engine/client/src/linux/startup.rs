//! Что рабочий стол запускает сам, когда человек вошёл в систему: по файлу на программу (Desktop Application Autostart
//! Specification). Взрослый увидит дверь в настройках рабочего стола среди программ автозапуска.
use super::folder;
use std::{fs, io, path::Path};

const FILE: &str = "mur-glitch-door.desktop";

/// Открывать дверь вместе с компьютером или больше не открывать.
pub fn at_boot(program: &Path, on: bool) -> io::Result<()> {
    let settings = folder("XDG_CONFIG_HOME").or_else(|| Some(folder("HOME")?.join(".config")));
    let settings = settings.ok_or_else(|| io::Error::other("Не найдена домашняя папка"))?;
    write(&settings.join("autostart"), program, on)
}

fn write(list: &Path, program: &Path, on: bool) -> io::Result<()> {
    let file = list.join(FILE);
    if on {
        fs::create_dir_all(list)?;
        return fs::write(file, entry(program));
    }
    match fs::remove_file(file) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
        _ => Ok(()),
    }
}

fn entry(program: &Path) -> String {
    let program = quoted(&program.to_string_lossy());
    format!(
        "[Desktop Entry]\nType=Application\nName=Мур-Глитч\nExec={program} --door\nTerminal=false\n"
    )
}

/// Путь с пробелами стоит в кавычках. Перед особыми знаками внутри них — косая черта, а саму её удваивают ещё раз: сначала
/// файл читают построчно, а кавычки разбирают потом. Процент там значит своё, и он тоже двойной.
fn quoted(path: &str) -> String {
    let mut words = String::from("\"");
    for letter in path.chars() {
        match letter {
            '\\' => words.push_str(r"\\\\"),
            '"' | '`' | '$' => words.extend([r"\\".into(), letter.to_string()]),
            '%' => words.push_str("%%"),
            letter => words.push(letter),
        }
    }
    words + "\""
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_door_gets_its_file_and_loses_it() {
        let list =
            std::env::temp_dir().join(format!("mur-startup-{}/autostart", std::process::id()));
        let game = Path::new("/home/мур/Мои игры/mur-glitch");
        write(&list, game, false).expect("убирать нечего — и это не ошибка");
        write(&list, game, true).unwrap();
        let text = fs::read_to_string(list.join(FILE)).unwrap();
        let line = text.lines().find_map(|line| line.strip_prefix("Exec="));
        assert_eq!(line, Some(r#""/home/мур/Мои игры/mur-glitch" --door"#));
        assert!(text.starts_with("[Desktop Entry]\nType=Application\n"));
        write(&list, game, false).unwrap();
        assert!(!list.join(FILE).exists());
        fs::remove_dir_all(list.parent().unwrap()).unwrap();
    }

    #[test]
    fn a_strange_path_stays_one_word() {
        assert_eq!(quoted("/a b"), r#""/a b""#);
        assert_eq!(quoted("/50%/$x"), r#""/50%%/\\$x""#);
        assert_eq!(quoted(r"/a\b"), r#""/a\\\\b""#);
    }
}
