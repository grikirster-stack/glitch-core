//! «Сообщить о проблеме»: короткий отчёт без имён и адресов — какая сборка, на чём играют, где котик и что было
//! в ленте. Отчёт игрок копирует сам и сам решает, кому его отправить: игра никуда его не шлёт.
use std::{fs, path::Path};

/// Сюда падение игры пишет, что случилось, а следующий запуск предлагает рассказать об этом.
pub(crate) const CRASH: &str = "crash.txt";
/// Об этом падении уже рассказали: второй раз не напоминаем, а файл остаётся.
const TOLD: &str = "crash-told.txt";
/// Столько букв о падении идёт в отчёт, остальное — в файле.
const CRASH_LETTERS: usize = 1500;
/// Куда взрослый вставит отчёт: форма «Что не так в Rust-версии».
const FORM: &str =
    "https://github.com/grikirster-stack/glitch-core/issues/new?template=rust-preview.yml";

/// Номер выпуска, если его дали при сборке («№415» у тестового релиза), и коммит. Пусто — не знаем.
pub(crate) fn build() -> (&'static str, &'static str) {
    (env!("MUR_RELEASE"), env!("MUR_COMMIT"))
}

/// Сборка словами для отчёта: номер тестового выпуска, если он есть, и коммит.
pub fn version() -> String {
    let (release, commit) = build();
    match (release.is_empty(), commit.is_empty()) {
        (false, true) => format!("тестовая сборка {release}"),
        (false, false) => format!("тестовая сборка {release}, коммит {commit}"),
        (true, false) => format!("коммит {commit}"),
        (true, true) => "сборка без номера".into(),
    }
}

/// Падение игры записывается рядом с мирами. Ставит это сама программа: в проверках паники — их дело.
pub fn watch_crashes(folder: &Path) {
    let file = folder.join(CRASH);
    let usual = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let words = format!("Мур-Глитч на Rust, {}\n{info}\n", version());
        let _ = fs::write(&file, words);
        usual(info);
    }));
}

/// Что записало прошлое падение. `None` — его не было или о нём уже рассказали.
pub(crate) fn last_crash(folder: &Path) -> Option<String> {
    let words = fs::read_to_string(folder.join(CRASH)).ok()?;
    let words: String = words.trim().chars().take(CRASH_LETTERS).collect();
    (!words.is_empty()).then_some(words)
}

/// Отчёт с падением скопировали: больше о нём не напоминаем.
pub(crate) fn crash_told(folder: &Path) {
    let _ = fs::rename(folder.join(CRASH), folder.join(TOLD));
}

/// Отчёт целиком: шапка, что происходит в мире, прошлое падение и место для слов игрока.
pub(crate) fn report(head: &[String], world: &[String], crash: Option<&str>) -> String {
    let mut lines = vec![format!("Мур-Глитч на Rust · {}", version())];
    lines.extend(head.iter().cloned());
    lines.extend(world.iter().cloned());
    if let Some(crash) = crash {
        lines.push("В прошлый раз в игре была ошибка:".into());
        lines.push(crash.into());
    }
    lines.push(format!("Форма для отчёта: {FORM}"));
    lines.push("Что случилось? Напиши здесь:".into());
    lines.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_crash_is_reported_once_and_kept_on_disk() {
        let folder = std::env::temp_dir().join(format!("mur-problem-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        fs::create_dir_all(&folder).unwrap();
        assert_eq!(last_crash(&folder), None);
        fs::write(
            folder.join(CRASH),
            "panicked at src/world.rs:1:1:\nбыло так\n",
        )
        .unwrap();
        let crash = last_crash(&folder).unwrap();
        let words = report(
            &["windows".into()],
            &["Мир: свободная игра".into()],
            Some(&crash),
        );
        assert!(words.starts_with("Мур-Глитч на Rust · "));
        assert!(words.contains("panicked at src/world.rs:1:1"));
        assert!(words.ends_with("Что случилось? Напиши здесь:"));
        crash_told(&folder);
        assert_eq!(last_crash(&folder), None);
        assert!(folder.join(TOLD).is_file());
        let _ = fs::remove_dir_all(&folder);
    }
}
