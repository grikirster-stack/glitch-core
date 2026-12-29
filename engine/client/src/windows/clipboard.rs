//! Буфер обмена: туда уходят код и файл мира для друга, оттуда приходит письмо с кодом.
use super::{wide, Handle};
use std::{
    os::windows::ffi::OsStrExt, path::Path, ptr::null, slice::from_raw_parts, thread::sleep,
    time::Duration,
};

#[link(name = "user32")]
extern "system" {
    fn OpenClipboard(window: Handle) -> i32;
    fn CloseClipboard() -> i32;
    fn EmptyClipboard() -> i32;
    fn GetClipboardData(format: u32) -> Handle;
    fn SetClipboardData(format: u32, data: Handle) -> Handle;
}

#[link(name = "kernel32")]
extern "system" {
    fn GlobalAlloc(flags: u32, size: usize) -> Handle;
    fn GlobalFree(data: Handle) -> Handle;
    fn GlobalLock(data: Handle) -> *mut u16;
    fn GlobalUnlock(data: Handle) -> i32;
    fn GlobalSize(data: Handle) -> usize;
}

const UNICODE_TEXT: u32 = 13;
/// Список файлов: его вставляют и в папку, и в чат.
const FILES: u32 = 15;
const MOVEABLE: u32 = 2;
/// Письмо с кодом длиннее не бывает, а скопировать могли и целую книгу.
const LONGEST: usize = 10_000;

/// Открыть буфер. Другая программа отпускает его за миллисекунды.
unsafe fn open(window: Handle) -> bool {
    (0..10).any(|_| {
        let is_open = OpenClipboard(window) != 0;
        if !is_open {
            sleep(Duration::from_millis(5));
        }
        is_open
    })
}

/// Скопированные слова. Пусто, если там не слова.
pub fn read(window: Handle) -> String {
    let mut text = String::new();
    unsafe {
        if !open(window) {
            return text;
        }
        let data = GetClipboardData(UNICODE_TEXT);
        let letters = if data.is_null() {
            null()
        } else {
            GlobalLock(data).cast_const()
        };
        if !letters.is_null() {
            let count = (GlobalSize(data) / 2).min(LONGEST);
            let letters = from_raw_parts(letters, count).split(|&letter| letter == 0);
            text = String::from_utf16_lossy(letters.into_iter().next().unwrap_or(&[]));
            GlobalUnlock(data);
        }
        CloseClipboard();
    }
    text
}

/// Скопировать слова. `false` — не вышло.
pub fn write(window: Handle, text: &str) -> bool {
    put(window, UNICODE_TEXT, &wide(text))
}

/// Скопировать файл, как это делает Проводник.
pub fn write_file(window: Handle, path: &Path) -> bool {
    // DROPFILES: через сколько байтов начинаются пути, точка на экране (две половины по 32 бита), где она и что
    // буквы двухбайтные. Дальше сами пути, после последнего ещё один ноль.
    let mut data: Vec<u16> = [20u32, 0, 0, 0, 1]
        .into_iter()
        .flat_map(|number| [number as u16, (number >> 16) as u16])
        .collect();
    data.extend(path.as_os_str().encode_wide().chain([0, 0]));
    put(window, FILES, &data)
}

fn put(window: Handle, format: u32, letters: &[u16]) -> bool {
    unsafe {
        if !open(window) {
            return false;
        }
        EmptyClipboard();
        let data = GlobalAlloc(MOVEABLE, letters.len() * 2);
        let place = if data.is_null() {
            std::ptr::null_mut()
        } else {
            GlobalLock(data)
        };
        let mut done = false;
        if !place.is_null() {
            place.copy_from_nonoverlapping(letters.as_ptr(), letters.len());
            GlobalUnlock(data);
            // Удалось — память теперь у системы.
            done = !SetClipboardData(format, data).is_null();
        }
        if !done && !data.is_null() {
            GlobalFree(data);
        }
        CloseClipboard();
        done
    }
}
