//! Сеть для новой версии: файл канала и пакет. Ходит туда сама система — у Windows WinHTTP, у Linux `curl` или `wget`: своих
//! библиотек для шифрования у нас нет. На Android это делает телефон (client/src/android.rs).
#[cfg(target_os = "linux")]
mod linux;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
use linux::load;
#[cfg(windows)]
use windows::load;

/// Файл канала занимает меньше килобайта. Длиннее — это не он.
pub const LONGEST: usize = 1 << 16;
/// Так зовёт себя и версия на Godot. Больше в запросе ничего нет (docs/privacy.md).
pub const AGENT: &str = "glitch-core-update-check";

/// Файл канала. `None` — сети нет или ответ не тот.
pub fn get(address: &str) -> Option<Vec<u8>> {
    load(address, LONGEST, false, |_| {})
}

/// Пакет целиком. `arrived` узнаёт, сколько байт уже пришло.
pub fn download(address: &str, size: usize, arrived: impl FnMut(usize)) -> Option<Vec<u8>> {
    load(address, size, true, arrived)
}

/// Страница целиком. `None` — сети нет, ответ не «200» или он длиннее `most`.
#[cfg(not(any(windows, target_os = "linux")))]
fn load(_: &str, _: usize, _: bool, _: impl FnMut(usize)) -> Option<Vec<u8>> {
    None
}
