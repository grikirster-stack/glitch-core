//! Ссылка для браузера: её открывает кнопка «Обновить» и страница «Об игре».
use super::{wide, Handle};
use std::ptr::null;

#[link(name = "shell32")]
extern "system" {
    fn ShellExecuteW(
        window: Handle,
        verb: *const u16,
        file: *const u16,
        arguments: *const u16,
        folder: *const u16,
        show: i32,
    ) -> isize;
}

/// Открыть ссылку в браузере игрока. `false` — не вышло.
pub fn open(window: Handle, address: &str) -> bool {
    let (verb, address) = (wide("open"), wide(address));
    // Ответ больше 32 — программа для ссылок нашлась и открывается.
    unsafe {
        ShellExecuteW(
            window,
            verb.as_ptr(),
            address.as_ptr(),
            null(),
            null(),
            1, // SW_SHOWNORMAL
        ) > 32
    }
}
