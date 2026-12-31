//! Просьба остановиться от системы: Ctrl+C, `systemctl stop`, `docker stop`. Сервер на Godot выходил от неё сразу и терял
//! всё с прошлого рассвета.

use std::sync::atomic::{AtomicBool, Ordering};

static ASKED: AtomicBool = AtomicBool::new(false);

/// Просят ли остановиться.
pub fn asked() -> bool {
    ASKED.load(Ordering::Relaxed)
}

/// Попросить: у сервера, которого подняла игра, своего окна нет, и о выключении он узнаёт от неё.
pub fn ask() {
    ASKED.store(true, Ordering::Relaxed);
}

#[cfg(unix)]
pub fn watch() {
    const INTERRUPT: i32 = 2;
    const TERMINATE: i32 = 15;
    extern "C" {
        fn signal(number: i32, handler: extern "C" fn(i32)) -> usize;
    }
    extern "C" fn note(_: i32) {
        ASKED.store(true, Ordering::Relaxed);
    }
    // SAFETY: `signal` из libc, с которой собрана std. Обработчик только ставит флаг, это в нём разрешено.
    unsafe {
        signal(INTERRUPT, note);
        signal(TERMINATE, note);
    }
}

#[cfg(windows)]
pub fn watch() {
    /// Окно закрывают: как только обработчик вернётся, процесса не станет.
    const CLOSE: u32 = 2;
    #[link(name = "kernel32")]
    extern "system" {
        fn SetConsoleCtrlHandler(handler: extern "system" fn(u32) -> i32, add: i32) -> i32;
    }
    extern "system" fn note(event: u32) -> i32 {
        ASKED.store(true, Ordering::Relaxed);
        if event >= CLOSE {
            std::thread::sleep(std::time::Duration::from_secs(10));
        }
        1
    }
    // SAFETY: обработчик с нужной подписью живёт столько же, сколько программа.
    unsafe {
        SetConsoleCtrlHandler(note, 1);
    }
}

#[cfg(not(any(unix, windows)))]
pub fn watch() {}
