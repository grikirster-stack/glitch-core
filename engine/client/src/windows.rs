//! Win32/GDI: окно, ввод и кадр настольного клиента. Динамики — в `speakers.rs`.
mod clipboard;
mod console;
mod files;
mod narrator;
mod pads;
mod speakers;
mod startup;
mod tray;
pub mod web;

use super::{App, Client, Size, View};
use crate::desktop::{
    self,
    renew::{self, News, Place},
    Requests,
};
pub use console::show_server;
use mur_episode::{Device, Screen, HEIGHT, MIDDLE, SECOND, WIDTH};
use pads::Pads;
pub use startup::at_boot;
use std::{cell::RefCell, ffi::c_void, io, path::PathBuf, ptr::null_mut, time::Instant};
pub use tray::{hang, Tray};

type Handle = *mut c_void;
type WindowProc = unsafe extern "system" fn(Handle, u32, usize, isize) -> isize;

#[repr(C)]
struct WindowClass {
    style: u32,
    proc: WindowProc,
    class_extra: i32,
    window_extra: i32,
    instance: Handle,
    icon: Handle,
    cursor: Handle,
    background: Handle,
    menu: *const u16,
    name: *const u16,
}

#[repr(C)]
#[derive(Default)]
struct Rect {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

#[repr(C)]
struct Message {
    window: Handle,
    id: u32,
    key: usize,
    param: isize,
    time: u32,
    point: [i32; 2],
    private: u32,
}

#[repr(C)]
struct Paint {
    dc: Handle,
    erase: i32,
    rect: Rect,
    restore: i32,
    update: i32,
    reserved: [u8; 32],
}

#[repr(C)]
struct BitmapHeader {
    size: u32,
    width: i32,
    height: i32,
    planes: u16,
    bits: u16,
    // BI_RGB, несжатое изображение, без палитры и сведений о принтере.
    rest: [u32; 6],
}

#[link(name = "kernel32")]
extern "system" {
    fn GetUserDefaultLocaleName(name: *mut u16, size: i32) -> i32;
    fn GetModuleHandleW(name: *const u16) -> Handle;
    // Время — два 32-битных числа, младшее первым. Единица — десятая доля микросекунды.
    fn GetSystemTimeAsFileTime(time: *mut [u32; 2]);
    fn FileTimeToLocalFileTime(time: *const [u32; 2], local: *mut [u32; 2]) -> i32;
}

#[link(name = "user32")]
extern "system" {
    fn SetProcessDPIAware() -> i32;
    fn GetSystemMetrics(index: i32) -> i32;
    fn RegisterClassW(class: *const WindowClass) -> u16;
    fn LoadCursorW(instance: Handle, name: *const u16) -> Handle;
    fn LoadIconW(instance: Handle, name: *const u16) -> Handle;
    fn CreateWindowExW(
        ex_style: u32,
        class: *const u16,
        title: *const u16,
        style: u32,
        x: i32,
        y: i32,
        width: i32,
        height: i32,
        parent: Handle,
        menu: Handle,
        instance: Handle,
        param: Handle,
    ) -> Handle;
    fn AdjustWindowRect(rect: *mut Rect, style: u32, menu: i32) -> i32;
    fn ShowWindow(window: Handle, command: i32) -> i32;
    fn DefWindowProcW(window: Handle, msg: u32, wp: usize, lp: isize) -> isize;
    fn GetMessageW(msg: *mut Message, window: Handle, min: u32, max: u32) -> i32;
    fn TranslateMessage(msg: *const Message) -> i32;
    fn DispatchMessageW(msg: *const Message) -> isize;
    fn PostMessageW(window: Handle, msg: u32, wp: usize, lp: isize) -> i32;
    fn PostQuitMessage(code: i32);
    fn GetKeyState(key: i32) -> i16;
    fn SetTimer(window: Handle, id: usize, ms: u32, callback: *const c_void) -> usize;
    fn GetClientRect(window: Handle, rect: *mut Rect) -> i32;
    fn ScreenToClient(window: Handle, point: *mut [i32; 2]) -> i32;
    fn BeginPaint(window: Handle, paint: *mut Paint) -> Handle;
    fn EndPaint(window: Handle, paint: *const Paint) -> i32;
    fn InvalidateRect(window: Handle, rect: *const Rect, erase: i32) -> i32;
    fn SetCapture(window: Handle) -> Handle;
    fn GetCapture() -> Handle;
    fn ReleaseCapture() -> i32;
    fn ShowCursor(show: i32) -> i32;
    fn MessageBoxW(owner: Handle, text: *const u16, title: *const u16, flags: u32) -> i32;
}

#[link(name = "gdi32")]
extern "system" {
    fn PatBlt(dc: Handle, x: i32, y: i32, w: i32, h: i32, op: u32) -> i32;
    fn SetStretchBltMode(dc: Handle, mode: i32) -> i32;
    fn StretchDIBits(
        dc: Handle,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        sx: i32,
        sy: i32,
        sw: i32,
        sh: i32,
        bits: *const u32,
        info: *const BitmapHeader,
        usage: u32,
        op: u32,
    ) -> i32;
}

const WM_DESTROY: u32 = 2;
const WM_SETFOCUS: u32 = 7;
const WM_KILLFOCUS: u32 = 8;
const WM_PAINT: u32 = 15;
const WM_CLOSE: u32 = 16;
const WM_GETMINMAXINFO: u32 = 0x24;
const WM_KEYDOWN: u32 = 0x100;
const WM_KEYUP: u32 = 0x101;
const WM_CHAR: u32 = 0x102;
const WM_TIMER: u32 = 0x113;
const WM_MOUSEMOVE: u32 = 0x200;
const WM_LBUTTONDOWN: u32 = 0x201;
const WM_LBUTTONUP: u32 = 0x202;
const WM_RBUTTONDOWN: u32 = 0x204;
const WM_RBUTTONUP: u32 = 0x205;
const WM_MBUTTONDOWN: u32 = 0x207;
const WM_MBUTTONUP: u32 = 0x208;
const WM_MOUSEWHEEL: u32 = 0x20a;
const WM_CAPTURECHANGED: u32 = 0x215;
const WM_DROPFILES: u32 = 0x233;
const FOCUS_CHANGED: u32 = 0x8001;
const CAPTURE_LOST: u32 = 0x8002;
const CLOSE_REQUESTED: u32 = 0x8003;
const OVERLAPPED: u32 = 0x00cf0000;

// Процедура окна может вызываться также при перемещении и растягивании окна.
// Ей доступен лишь готовый кадр. Игра остаётся у одного владельца в цикле сообщений.
thread_local! {
    static FRAME: RefCell<Frame> = const {
        RefCell::new(Frame { pixels: Vec::new(), size: (0, 0), canvas: (0, 0) })
    };
}

struct Frame {
    pixels: Vec<u32>,
    size: Size,
    /// Точек в рисунке. Издалека он подробнее кадра.
    canvas: Size,
}

/// Нарисовать кадр под окно этого размера.
fn draw(client: &mut Client, size: (i32, i32)) {
    // У свёрнутого окна размера нет, и кадр остаётся прежним.
    if size.0 <= 0 || size.1 <= 0 {
        return;
    }
    let size = client.app.fit(Screen {
        size,
        ..Screen::default()
    });
    FRAME.with_borrow_mut(|shown| {
        (shown.size, shown.canvas) = (size, client.app.canvas());
        let (wide, tall) = shown.canvas;
        shown.pixels.resize(wide * tall, 0);
        client.app.render(&mut shown.pixels);
    });
}

unsafe fn client_size(window: Handle) -> Rect {
    let mut r = Rect::default();
    GetClientRect(window, &mut r);
    r
}

/// Размер окна вместе с рамкой и заголовком, если внутри нужно столько точек.
fn window_size((wide, tall): (i32, i32)) -> Option<(i32, i32)> {
    let mut r = Rect {
        right: wide,
        bottom: tall,
        ..Rect::default()
    };
    let is_known = unsafe { AdjustWindowRect(&mut r, OVERLAPPED, 0) } != 0;
    is_known.then_some((r.right - r.left, r.bottom - r.top))
}

/// Где в окне нарисован кадр.
fn view(client: &Rect) -> View {
    let size = FRAME.with_borrow(|frame| frame.size);
    View::fit(client.right, client.bottom, size)
}

unsafe fn paint(window: Handle) {
    let mut ps: Paint = std::mem::zeroed();
    let dc = BeginPaint(window, &mut ps);
    let r = client_size(window);
    let v = view(&r);
    const BLACKNESS: u32 = 0x42;
    const SRCCOPY: u32 = 0xcc0020;
    if v.w < r.right {
        PatBlt(dc, 0, 0, v.x, r.bottom, BLACKNESS);
        PatBlt(dc, v.x + v.w, 0, r.right - v.x - v.w, r.bottom, BLACKNESS);
    }
    if v.h < r.bottom {
        PatBlt(dc, 0, 0, r.right, v.y, BLACKNESS);
        PatBlt(dc, 0, v.y + v.h, r.right, r.bottom - v.y - v.h, BLACKNESS);
    }
    FRAME.with_borrow(|frame| {
        let info = BitmapHeader {
            size: std::mem::size_of::<BitmapHeader>() as u32,
            width: frame.canvas.0 as i32,
            height: -(frame.canvas.1 as i32), // Первая строка в памяти — верхняя.
            planes: 1,
            bits: 32,
            rest: [0; 6],
        };
        // Подробный рисунок бывает и больше окна. Тогда соседние точки смешиваем, а не выбрасываем через одну.
        const COLORONCOLOR: i32 = 3;
        const HALFTONE: i32 = 4;
        let shrinks = v.w < info.width || v.h < -info.height;
        SetStretchBltMode(dc, if shrinks { HALFTONE } else { COLORONCOLOR });
        StretchDIBits(
            dc,
            v.x,
            v.y,
            v.w,
            v.h,
            0,
            0,
            info.width,
            -info.height,
            frame.pixels.as_ptr(),
            &info,
            0,
            SRCCOPY,
        );
    });
    EndPaint(window, &ps);
}

unsafe extern "system" fn window_proc(window: Handle, msg: u32, wp: usize, lp: isize) -> isize {
    match msg {
        WM_PAINT => paint(window),
        WM_DESTROY => PostQuitMessage(0),
        // В том числе Alt+F4 и системное меню. Окно закроет владелец
        // игры, когда проверит запись вне оконной процедуры.
        WM_CLOSE => {
            PostMessageW(window, CLOSE_REQUESTED, 0, 0);
        }
        WM_SETFOCUS | WM_KILLFOCUS => {
            PostMessageW(window, FOCUS_CHANGED, usize::from(msg == WM_SETFOCUS), 0);
        }
        WM_CAPTURECHANGED => {
            PostMessageW(window, CAPTURE_LOST, 0, 0);
        }
        // Меньше обычного кадра окно не бывает: меню обрезалось бы по краям.
        WM_GETMINMAXINFO => {
            if let Some(least) = window_size((WIDTH as i32, HEIGHT as i32)) {
                // MINMAXINFO — пять точек, четвёртая из них — наименьший размер окна.
                let limits = lp as *mut [[i32; 2]; 5];
                (*limits)[3] = [least.0, least.1];
            }
        }
        _ => return DefWindowProcW(window, msg, wp, lp),
    }
    0
}

unsafe fn play(window: Handle, client: &mut Client, place: Option<&Place>) -> io::Result<()> {
    let mut msg: Message = std::mem::zeroed();
    let mut pads = Pads::new();
    let mut requests = Requests::default();
    let mut package = None;
    // Голос заводим, когда попросят читать в первый раз.
    let mut voice = None;
    let mut hidden = false;
    // Слушается игрока только окно впереди.
    let mut focused = client.last.is_some();
    loop {
        match GetMessageW(&mut msg, null_mut(), 0, 0) {
            -1 => return Err(io::Error::last_os_error()),
            0 => return client.pause(),
            _ => {}
        }
        if msg.window != window {
            DispatchMessageW(&msg);
            continue;
        }
        match msg.id {
            CLOSE_REQUESTED => {
                if client.app.close_requested()? {
                    DefWindowProcW(window, WM_CLOSE, 0, 0);
                    return Ok(());
                }
            }
            FOCUS_CHANGED if msg.key == 0 => {
                ReleaseCapture();
                if std::mem::take(&mut hidden) {
                    ShowCursor(1);
                }
                focused = false;
                // Мир с друзьями живёт и за чужим окном.
                client.last = client.last.filter(|_| client.app.has_friends());
                // Не записалось — игра всё равно цела в памяти, запишем при следующем случае.
                if let Err(error) = client.app.lost_focus() {
                    show_error(&error);
                }
            }
            FOCUS_CHANGED => {
                focused = true;
                client.last = Some(Instant::now());
                client.app.set_zone(zone());
            }
            WM_TIMER if msg.key == 1 && client.last.is_some() => {
                if focused {
                    client.app.gamepad(pads.read());
                }
                client.tick(Instant::now());
                // С геймпадом курсор только мешает: целится крестик у котика.
                if client.app.hides_mouse() != hidden {
                    hidden = !hidden;
                    ShowCursor(i32::from(!hidden));
                }
                let r = client_size(msg.window);
                draw(client, (r.right, r.bottom));
                InvalidateRect(msg.window, null_mut(), 0);
                while let Some(order) = client.app.asks_voice() {
                    voice.get_or_insert_with(narrator::start).obey(order);
                }
                if let Some(voice) = &voice {
                    client.app.hear_voice(voice.report());
                }
                if client.app.asks_quit() {
                    PostMessageW(window, WM_CLOSE, 0, 0);
                }
                if client.app.asks_paste() {
                    client.app.paste(&clipboard::read(window));
                }
                if let Some(letter) = client.app.asks_share() {
                    client.app.shared(clipboard::write(window, &letter));
                }
                if let Some(parcel) = client.app.asks_parcel() {
                    client
                        .app
                        .parcel_sent(clipboard::write_file(window, &parcel));
                }
                if client.app.asks_file() {
                    ReleaseCapture();
                    if let Some(path) = files::pick(window, client.app.file_words()) {
                        let (file, name) = desktop::read(&path).unwrap_or_default();
                        client.app.receive(&file, &name);
                    }
                    // Пока игрок выбирал, игра стояла.
                    client.last = client.last.map(|_| Instant::now());
                }
                if let Some(report) = client.app.asks_report() {
                    client.app.reported(clipboard::write(window, &report));
                }
                if let Some(address) = client.app.asks_web() {
                    requests.ask(address);
                }
                if let Some(body) = requests.answer() {
                    client.app.web_answered(body.as_deref());
                }
                if let Some(link) = client.app.asks_link() {
                    client.app.link_opened(web::open(window, &link));
                }
                if let Some((wanted, place)) = client.app.asks_package().zip(place) {
                    package = Some(renew::fetch(wanted, place.clone()));
                }
                for news in package.iter().flat_map(|news| news.try_iter()) {
                    match news {
                        News::Arrived(bytes) => client.app.package_arrived(bytes),
                        News::Ready(done) => client.app.package_ready(done),
                    }
                }
                if let Some(raise) = client.app.asks_server() {
                    let raised = desktop::door::open(place, &raise);
                    client.app.server_raised(raised.is_ok());
                }
                if let Some(on) = client.app.asks_at_boot() {
                    let done = desktop::door::at_boot(place, on);
                    client.app.at_boot_set(done.is_ok());
                }
                if client.app.asks_restart() && desktop::restart(client, place) {
                    PostMessageW(window, WM_CLOSE, 0, 0);
                }
            }
            WM_CHAR if client.app.writing_sign() => {
                if let Some(ch) = char::from_u32(msg.key as u32).filter(|ch| !ch.is_control()) {
                    client.app.type_sign(ch);
                }
            }
            WM_KEYDOWN if client.app.writing_sign() && !matches!(msg.key, 0x1b | 0x70..=0x7b) => {
                // Ctrl+H даёт тот же WM_CHAR, что и Backspace. Разбираем служебные
                // клавиши отдельно. Печатные знаки, в том числе с AltGr, даёт раскладка.
                let ctrl = GetKeyState(0x11) < 0;
                match msg.key {
                    0x25 if !ctrl => client.app.sign_arrow(-1, 0),
                    0x26 if !ctrl => client.app.sign_arrow(0, -1),
                    0x27 if !ctrl => client.app.sign_arrow(1, 0),
                    0x28 if !ctrl => client.app.sign_arrow(0, 1),
                    0x08 | 0x2e if !ctrl => client.app.type_sign('\u{8}'),
                    0x09 if !ctrl => client.app.type_sign('\t'),
                    0x0d if !ctrl => client.app.type_sign('\r'),
                    _ => {
                        TranslateMessage(&msg);
                    }
                }
            }
            WM_CHAR if client.app.naming() => {
                if let Some(ch) = char::from_u32(msg.key as u32) {
                    client.app.type_name(ch);
                }
            }
            // В окне имени карты Enter идёт через Client::key вместе с отпусканием.
            // Нельзя подтвердить замену с геймпада, пока Enter ещё зажат.
            WM_KEYDOWN if client.app.naming() && msg.key == 0x0d && msg.param & (1 << 30) != 0 => {}
            WM_KEYDOWN
                if client.app.naming()
                    && !matches!(msg.key, 0x1b | 0x25..=0x28)
                    && !(msg.key == 0x0d && client.app.has_name_box()) =>
            {
                // Символы даёт системная раскладка. WASD и цифры здесь не команды игры.
                TranslateMessage(&msg);
            }
            WM_KEYDOWN | WM_KEYUP => {
                let down = msg.id == WM_KEYDOWN;
                // Бит 30 отличает автоповтор от первого нажатия.
                if focused && (!down || msg.param & (1 << 30) == 0) {
                    client.key(msg.key as u8, GetKeyState(0x10) < 0, down);
                }
            }
            WM_MOUSEMOVE | WM_LBUTTONDOWN | WM_RBUTTONDOWN | WM_MBUTTONDOWN if focused => {
                let r = client_size(msg.window);
                let x = msg.param as i16 as i32;
                let y = (msg.param >> 16) as i16 as i32;
                let Some((x, y)) = view(&r).point(x, y) else {
                    continue;
                };
                if msg.id != WM_MOUSEMOVE {
                    SetCapture(msg.window);
                }
                // Младшие биты ключа — какие кнопки мыши сейчас держат.
                match (msg.id, msg.key & 3) {
                    (WM_MBUTTONDOWN, _) => client.app.pointer(MIDDLE, x, y, true),
                    (WM_MOUSEMOVE, _) if msg.key & 0x10 != 0 && client.app.editing() => {
                        client.app.pointer(MIDDLE, x, y, true);
                    }
                    (WM_LBUTTONDOWN, _) | (WM_MOUSEMOVE, 1 | 3) => {
                        client.app.pointer(0, x, y, true);
                    }
                    (WM_RBUTTONDOWN, _) | (_, 2) => client.app.pointer(SECOND, x, y, true),
                    _ => client.app.hover(x, y),
                }
            }
            WM_LBUTTONUP | WM_RBUTTONUP | WM_MBUTTONUP => {
                let id = match msg.id {
                    WM_LBUTTONUP => 0,
                    WM_MBUTTONUP => MIDDLE,
                    _ => SECOND,
                };
                let x = msg.param as i16 as i32;
                let y = (msg.param >> 16) as i16 as i32;
                if let Some((x, y)) = view(&client_size(msg.window)).point(x, y) {
                    client.app.pointer(id, x, y, false);
                } else {
                    client.app.cancel_pointer(id);
                }
                if msg.key & 0x13 == 0 {
                    ReleaseCapture();
                }
            }
            WM_MOUSEWHEEL if focused => {
                // Колесо от себя — к предыдущей ячейке.
                let mut point = [msg.param as i16 as i32, (msg.param >> 16) as i16 as i32];
                if client.app.editing() && ScreenToClient(msg.window, &mut point) != 0 {
                    if let Some((x, y)) = view(&client_size(msg.window)).point(point[0], point[1]) {
                        client.app.hover(x, y);
                    }
                }
                client.app.wheel(f64::from((msg.key >> 16) as i16) / 120.);
            }
            WM_DROPFILES => {
                let path = files::dropped(msg.key as Handle);
                let (file, name) = desktop::read(&path).unwrap_or_default();
                client.app.drop_file(&file, &name);
            }
            CAPTURE_LOST if GetCapture() != window => {
                for id in [0, SECOND, MIDDLE] {
                    client.app.cancel_pointer(id);
                }
            }
            _ => {
                DispatchMessageW(&msg);
            }
        }
    }
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}

/// На сколько секунд местные часы сейчас впереди гринвичских.
fn zone() -> i64 {
    let (mut time, mut local) = ([0; 2], [0; 2]);
    unsafe {
        GetSystemTimeAsFileTime(&mut time);
        if FileTimeToLocalFileTime(&time, &mut local) == 0 {
            return 0;
        }
    }
    let ticks = |[low, high]: [u32; 2]| i64::from(high) << 32 | i64::from(low);
    (ticks(local) - ticks(time)) / 10_000_000
}

#[test]
fn zones_are_whole_quarters_of_an_hour() {
    let zone = zone();
    assert!(zone.abs() <= 14 * 3600 && zone % 900 == 0, "{zone}");
}

const TITLE: &str = "Мур-Глитч";

pub fn show_error(error: &io::Error) {
    unsafe {
        MessageBoxW(
            null_mut(),
            wide(&error.to_string()).as_ptr(),
            wide(TITLE).as_ptr(),
            0x10,
        );
    }
}

/// Язык Windows: «en-US», «ru-RU». `None` — Windows не ответила.
pub fn system_language() -> Option<String> {
    // LOCALE_NAME_MAX_LENGTH.
    let mut name = [0u16; 85];
    let len = unsafe { GetUserDefaultLocaleName(name.as_mut_ptr(), name.len() as i32) };
    // Длина считает и завершающий ноль.
    let len = usize::try_from(len).ok()?.checked_sub(1)?;
    String::from_utf16(&name[..len]).ok()
}

/// Где игра держит своё.
pub fn own_folder() -> io::Result<PathBuf> {
    let root = std::env::var_os("LOCALAPPDATA")
        .ok_or_else(|| io::Error::other("Не найден каталог LOCALAPPDATA"))?;
    Ok(PathBuf::from(root).join("MurGlitchEpisode"))
}

/// `file` — файл мира, который перетащили на значок игры или открыли с её помощью.
pub fn run(
    file: Option<PathBuf>,
    device: Device,
    limit: Option<i32>,
    minutes: Option<i32>,
    less_glitch: bool,
) -> io::Result<()> {
    let folder = own_folder()?;
    mur_episode::watch_crashes(&folder);
    let app = App::game(&folder)?.with_device(device).with_fence();
    let mut app = app.with_server(mur_glitch_net::SERVER);
    app.set_zone(zone());
    if let Some(roaming) = std::env::var_os("APPDATA") {
        app = app.with_saves(PathBuf::from(roaming).join("Godot").join("app_userdata"));
    }
    let place = Place::find();
    if let Some(place) = &place {
        place.tidy();
        app = app.with_own_updates();
    }
    app = app
        .with_rentals(limit, minutes)
        .with_less_glitch(less_glitch)
        .at_menu();
    if let Some(path) = file {
        let (file, name) = desktop::read(&path)?;
        app.receive(&file, &name);
    }
    speakers::start(app.speaker());
    let mut client = Client::new(app);
    let result = window(&mut client, false, place.as_ref());
    desktop::settle(&client, place);
    result
}

pub fn window(client: &mut Client, hidden: bool, place: Option<&Place>) -> io::Result<()> {
    draw(client, (WIDTH as i32, HEIGHT as i32));
    // Строки живут до возврата из Win32, все дескрипторы обслуживает этот поток.
    unsafe {
        SetProcessDPIAware();
        let instance = GetModuleHandleW(null_mut());
        let class = wide("MurGlitchEpisode");
        let wc = WindowClass {
            style: 3, // CS_HREDRAW | CS_VREDRAW
            proc: window_proc,
            class_extra: 0,
            window_extra: 0,
            instance,
            // Тот же значок, что у файла игры (resources.rs).
            icon: LoadIconW(instance, 1 as *const u16),
            cursor: LoadCursorW(null_mut(), 32512 as *const u16), // IDC_ARROW
            background: null_mut(),
            menu: null_mut(),
            name: class.as_ptr(),
        };
        let size = View::fit(
            (GetSystemMetrics(0) - 32).clamp(WIDTH as i32, 2 * WIDTH as i32),
            (GetSystemMetrics(1) - 100).clamp(HEIGHT as i32, 2 * HEIGHT as i32),
            (WIDTH, HEIGHT),
        );
        let size = window_size((size.w, size.h)).filter(|_| RegisterClassW(&wc) != 0);
        let Some((wide_outside, tall_outside)) = size else {
            return Err(io::Error::last_os_error());
        };
        let window = CreateWindowExW(
            0,
            class.as_ptr(),
            wide(TITLE).as_ptr(),
            OVERLAPPED,
            i32::MIN,
            0,
            wide_outside,
            tall_outside,
            null_mut(),
            null_mut(),
            instance,
            null_mut(),
        );
        if window.is_null() {
            return Err(io::Error::last_os_error());
        }
        if hidden {
            // --smoke проверяет очередь и GDI без показа окна и перехвата ввода.
            client.last = Some(Instant::now() - std::time::Duration::from_millis(100));
            for (msg, key) in [
                (WM_KEYDOWN, b'A' as usize),
                (WM_TIMER, 1),
                (WM_PAINT, 0),
                (WM_KEYUP, b'A' as usize),
                (WM_CLOSE, 0),
            ] {
                if PostMessageW(window, msg, key, 0) == 0 {
                    return Err(io::Error::last_os_error());
                }
            }
        } else {
            if SetTimer(window, 1, 16, null_mut()) == 0 {
                return Err(io::Error::last_os_error());
            }
            files::accept(window);
            ShowWindow(window, 5);
        }
        let result = play(window, client, place);
        if result.is_err() {
            client.pause()?;
        }
        result
    }
}
