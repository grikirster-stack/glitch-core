//! Окно Windows, которое открылось вместе с сервером: владелец запустил его двойным щелчком.

#[cfg(windows)]
mod console {
    /// Поток ввода и что в нём включают: выделение мышью и право его менять.
    pub const INPUT: u32 = -10_i32 as u32;
    pub const SELECT: u32 = 0x40;
    pub const EXTENDED: u32 = 0x80;

    #[link(name = "kernel32")]
    extern "system" {
        pub fn GetConsoleProcessList(list: *mut u32, count: u32) -> u32;
        pub fn GetStdHandle(stream: u32) -> isize;
        pub fn GetConsoleMode(handle: isize, mode: *mut u32) -> i32;
        pub fn SetConsoleMode(handle: isize, mode: u32) -> i32;
    }
}

/// Кроме сервера, в этом окне никого: закроется оно вместе с ним.
#[cfg(windows)]
fn is_own() -> bool {
    let mut list = [0; 2];
    // SAFETY: система пишет в список не больше двух номеров, столько в нём и места.
    unsafe { console::GetConsoleProcessList(list.as_mut_ptr(), 2) == 1 }
}

#[cfg(not(windows))]
fn is_own() -> bool {
    false
}

/// Щелчок по окну выделяет в нём текст, и до Enter программа ничего не напишет: замер бы и мир. Выделение выключаем.
#[cfg(windows)]
pub fn keep_going() {
    let mut mode = 0;
    // SAFETY: у окна без ввода система вернёт ноль, и менять тогда нечего.
    unsafe {
        let input = console::GetStdHandle(console::INPUT);
        if is_own() && console::GetConsoleMode(input, &mut mode) != 0 {
            let mode = mode & !console::SELECT | console::EXTENDED;
            console::SetConsoleMode(input, mode);
        }
    }
}

#[cfg(not(windows))]
pub fn keep_going() {}

/// Сервер не поднялся. Пусть владелец прочтёт почему, пока окно не закрылось.
pub fn wait_for_reader() {
    if is_own() {
        println!("\nНажмите Enter, чтобы закрыть окно.");
        let _ = std::io::stdin().read_line(&mut String::new());
    }
}
