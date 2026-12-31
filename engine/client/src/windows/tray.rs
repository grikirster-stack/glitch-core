//! Значок у часов, пока мир за открытой дверью держит сервер без окна: взрослый видит, что за программа работает, и может закрыть
//! дверь отсюда. Сюда же Windows сообщает, что выключается, и мир успевает записаться.
use super::{
    wide, CreateWindowExW, DefWindowProcW, DispatchMessageW, GetMessageW, GetModuleHandleW, Handle,
    LoadIconW, Message, PostMessageW, PostQuitMessage, RegisterClassW, ShowWindow, WindowClass,
    WM_CLOSE, WM_DESTROY, WM_LBUTTONUP, WM_RBUTTONUP,
};
use mur_server::signals;
use std::{
    cell::RefCell,
    env,
    process::Command,
    ptr::null_mut,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc::{channel, Sender},
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

#[repr(C)]
struct IconData {
    size: u32,
    window: Handle,
    id: u32,
    flags: u32,
    message: u32,
    icon: Handle,
    tip: [u16; 128],
    state: [u32; 2],
    info: [u16; 256],
    version: u32,
    info_title: [u16; 64],
    info_flags: u32,
    guid: [u32; 4],
    balloon: Handle,
}

#[link(name = "shell32")]
extern "system" {
    fn Shell_NotifyIconW(what: u32, data: *const IconData) -> i32;
}

#[link(name = "user32")]
extern "system" {
    fn RegisterWindowMessageW(name: *const u16) -> u32;
    fn DestroyWindow(window: Handle) -> i32;
    fn CreatePopupMenu() -> Handle;
    fn AppendMenuW(menu: Handle, flags: u32, id: usize, words: *const u16) -> i32;
    fn TrackPopupMenu(
        menu: Handle,
        flags: u32,
        x: i32,
        y: i32,
        reserved: i32,
        window: Handle,
        area: *const u8,
    ) -> i32;
    fn DestroyMenu(menu: Handle) -> i32;
    fn GetCursorPos(point: *mut [i32; 2]) -> i32;
    fn SetForegroundWindow(window: Handle) -> i32;
    fn FindWindowW(class: *const u16, title: *const u16) -> Handle;
    fn IsIconic(window: Handle) -> i32;
}

const WM_QUERYENDSESSION: u32 = 0x11;
const WM_ENDSESSION: u32 = 0x16;
const WM_COMMAND: u32 = 0x111;
/// Значок тронули мышью.
const TOUCHED: u32 = 0x8001;
const ADD: u32 = 0;
const REMOVE: u32 = 2;
const OPEN: usize = 1;
const SHUT: usize = 2;
/// Столько Windows даёт программе, прежде чем закрыть её силой.
const LAST: Duration = Duration::from_secs(8);

/// Что значок говорит и что сделает «Закрыть дверь».
struct Sign {
    /// Подсказка, «Открыть игру» и «Закрыть дверь» на языке игрока.
    words: [String; 3],
    shut: Box<dyn Fn()>,
    /// Панель задач перезапустилась: значок вешают заново.
    restarted: u32,
}

thread_local! {
    static SIGN: RefCell<Option<Sign>> = const { RefCell::new(None) };
}

/// Сервер своё закончил, и ждать его больше незачем.
static IS_OVER: AtomicBool = AtomicBool::new(false);

/// Повешенный значок. Уходит вместе с тем, кто его повесил.
pub struct Tray {
    window: usize,
    work: Option<JoinHandle<()>>,
}

impl Drop for Tray {
    fn drop(&mut self) {
        IS_OVER.store(true, Ordering::Relaxed);
        // SAFETY: окно живёт, пока не получит это сообщение, а потом поток кончается.
        unsafe { PostMessageW(self.window as Handle, WM_CLOSE, 0, 0) };
        if let Some(work) = self.work.take() {
            let _ = work.join();
        }
    }
}

/// Повесить значок. `None` — не вышло, но серверу он не нужен.
pub fn hang(words: [String; 3], shut: impl Fn() + Send + 'static) -> Option<Tray> {
    let (ready, window) = channel();
    let work = thread::Builder::new().name("tray".into());
    // SAFETY: окно, его сообщения и значок целиком принадлежат этому потоку.
    let work = work.spawn(move || unsafe { watch(words, Box::new(shut), ready) });
    let window = window.recv().ok()?;
    Some(Tray {
        window,
        work: work.ok(),
    })
}

unsafe fn watch(words: [String; 3], shut: Box<dyn Fn()>, ready: Sender<usize>) {
    let instance = GetModuleHandleW(null_mut());
    let class = wide("MurGlitchDoor");
    let window_class = WindowClass {
        style: 0,
        proc: sign_proc,
        class_extra: 0,
        window_extra: 0,
        instance,
        icon: null_mut(),
        cursor: null_mut(),
        background: null_mut(),
        menu: null_mut(),
        name: class.as_ptr(),
    };
    RegisterClassW(&window_class);
    // Окно обычное, только его не показывают: «окну для сообщений» Windows не сказала бы, что выключается.
    let title = wide(&words[0]);
    let window = CreateWindowExW(
        0,
        class.as_ptr(),
        title.as_ptr(),
        0,
        0,
        0,
        0,
        0,
        null_mut(),
        null_mut(),
        instance,
        null_mut(),
    );
    if window.is_null() {
        return;
    }
    let restarted = RegisterWindowMessageW(wide("TaskbarCreated").as_ptr());
    SIGN.set(Some(Sign {
        words,
        shut,
        restarted,
    }));
    notify(window, ADD);
    let _ = ready.send(window as usize);
    let mut message: Message = std::mem::zeroed();
    while GetMessageW(&mut message, null_mut(), 0, 0) > 0 {
        DispatchMessageW(&message);
    }
}

/// Повесить значок или снять его.
unsafe fn notify(window: Handle, what: u32) {
    /// Есть сообщение, картинка и подсказка.
    const FILLED: u32 = 1 | 2 | 4;
    let mut data: IconData = std::mem::zeroed();
    data.size = std::mem::size_of::<IconData>() as u32;
    (data.window, data.id) = (window, 1);
    (data.flags, data.message) = (FILLED, TOUCHED);
    data.icon = LoadIconW(GetModuleHandleW(null_mut()), 1 as *const u16);
    SIGN.with_borrow(|sign| {
        let tip = sign.iter().flat_map(|sign| sign.words[0].encode_utf16());
        // Последнее место — за нулём.
        let room = data.tip.len() - 1;
        for (place, letter) in data.tip[..room].iter_mut().zip(tip) {
            *place = letter;
        }
    });
    Shell_NotifyIconW(what, &data);
}

/// Меню у значка.
unsafe fn offer(window: Handle) {
    /// Правая кнопка тоже выбирает. О выбранном окну скажет WM_COMMAND.
    const RIGHT: u32 = 2;
    let menu = CreatePopupMenu();
    let words = SIGN.with_borrow(|sign| sign.as_ref().map(|sign| sign.words.clone()));
    let [_, open, shut] = words.unwrap_or_default();
    AppendMenuW(menu, 0, OPEN, wide(&open).as_ptr());
    AppendMenuW(menu, 0, SHUT, wide(&shut).as_ptr());
    let mut at = [0; 2];
    GetCursorPos(&mut at);
    // Иначе меню не закроется от щелчка мимо него.
    SetForegroundWindow(window);
    TrackPopupMenu(menu, RIGHT, at[0], at[1], 0, window, null_mut());
    DestroyMenu(menu);
}

/// Показать открытую игру, а нет её — открыть.
unsafe fn open_game() {
    const RESTORE: i32 = 9;
    let game = FindWindowW(wide("MurGlitchEpisode").as_ptr(), null_mut());
    if !game.is_null() {
        if IsIconic(game) != 0 {
            ShowWindow(game, RESTORE);
        }
        SetForegroundWindow(game);
        return;
    }
    if let Ok(program) = env::current_exe() {
        let _ = Command::new(program).spawn();
    }
}

unsafe extern "system" fn sign_proc(window: Handle, id: u32, wp: usize, lp: isize) -> isize {
    match id {
        TOUCHED => {
            if [WM_LBUTTONUP, WM_RBUTTONUP].contains(&(lp as u32 & 0xffff)) {
                offer(window);
            }
        }
        WM_COMMAND => match wp & 0xffff {
            OPEN => open_game(),
            SHUT => SIGN.with_borrow(|sign| sign.iter().for_each(|sign| (sign.shut)())),
            _ => {}
        },
        WM_QUERYENDSESSION => return 1,
        WM_ENDSESSION if wp != 0 => {
            // Вернёмся отсюда — и программу могут закрыть. Пусть мир запишется раньше.
            signals::ask();
            let began = Instant::now();
            while began.elapsed() < LAST && !IS_OVER.load(Ordering::Relaxed) {
                thread::sleep(Duration::from_millis(50));
            }
        }
        WM_CLOSE => {
            notify(window, REMOVE);
            DestroyWindow(window);
        }
        WM_DESTROY => PostQuitMessage(0),
        _ if SIGN.with_borrow(|sign| sign.as_ref().is_some_and(|sign| sign.restarted == id)) => {
            notify(window, ADD);
        }
        _ => return DefWindowProcW(window, id, wp, lp),
    }
    0
}
