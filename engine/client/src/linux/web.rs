//! Ссылка для браузера: её открывает кнопка «Обновить» и страница «Об игре».
use std::process::Command;

/// Открыть ссылку в браузере игрока. `false` — не вышло.
pub fn open(address: &str) -> bool {
    super::launch(Command::new("xdg-open").arg(address))
}
