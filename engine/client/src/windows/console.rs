//! Окно для сервера, который подняла сама игра: у неё вывода нет, а ему есть что сказать взрослому.
use super::{wide, Handle};
use std::ptr::null_mut;

const INPUT: u32 = -10i32 as u32;
const OUTPUT: u32 = -11i32 as u32;
const ERRORS: u32 = -12i32 as u32;

#[link(name = "kernel32")]
extern "system" {
    fn GetStdHandle(which: u32) -> Handle;
    fn SetStdHandle(which: u32, handle: Handle) -> i32;
    fn GetFileType(file: Handle) -> u32;
    fn AttachConsole(process: u32) -> i32;
    fn AllocConsole() -> i32;
    fn SetConsoleTitleW(title: *const u16) -> i32;
    fn CreateFileW(
        name: *const u16,
        access: u32,
        share: u32,
        security: *const u8,
        how: u32,
        flags: u32,
        template: Handle,
    ) -> Handle;
}

/// Открыть окно с журналом. Вывод уже читает файл или другая программа — окно ни к чему.
pub fn show_server() {
    /// Файл, труба.
    const READ: [u32; 2] = [1, 3];
    /// Окно той программы, которая открыла эту: терминал или прежний сервер, вместо которого встал новый.
    const PARENT: u32 = u32::MAX;
    /// Читать и писать, открыть то, что есть, и никому не мешать.
    const BOTH: u32 = 0xc000_0000;
    const SHARED: u32 = 3;
    const EXISTING: u32 = 3;
    // SAFETY: указатели ведут на строки, которые живут до конца вызова, остальное — числа. Окно остаётся у программы до
    // самого конца, и рычаги его никто не закрывает.
    unsafe {
        if READ.contains(&GetFileType(GetStdHandle(OUTPUT))) {
            return;
        }
        if AttachConsole(PARENT) == 0 {
            if AllocConsole() == 0 {
                return;
            }
            SetConsoleTitleW(wide("Сервер «Мур-Глитч»").as_ptr());
        }
        let open = |name: &str| {
            let name = wide(name);
            CreateFileW(
                name.as_ptr(),
                BOTH,
                SHARED,
                null_mut(),
                EXISTING,
                0,
                null_mut(),
            )
        };
        SetStdHandle(INPUT, open("CONIN$"));
        let output = open("CONOUT$");
        SetStdHandle(OUTPUT, output);
        SetStdHandle(ERRORS, output);
    }
}
