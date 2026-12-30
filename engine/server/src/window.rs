//! Окно Windows, которое открылось вместе с сервером: владелец запустил его двойным щелчком.

/// Кроме сервера, в этом окне никого: закроется оно вместе с ним.
#[cfg(windows)]
fn is_own() -> bool {
    #[link(name = "kernel32")]
    extern "system" {
        fn GetConsoleProcessList(list: *mut u32, count: u32) -> u32;
    }
    let mut list = [0; 2];
    // SAFETY: система пишет в список не больше двух номеров, столько в нём и места.
    unsafe { GetConsoleProcessList(list.as_mut_ptr(), 2) == 1 }
}

#[cfg(not(windows))]
fn is_own() -> bool {
    false
}

/// Сервер не поднялся. Пусть владелец прочтёт почему, пока окно не закрылось.
pub fn wait_for_reader() {
    if is_own() {
        println!("\nНажмите Enter, чтобы закрыть окно.");
        let _ = std::io::stdin().read_line(&mut String::new());
    }
}
