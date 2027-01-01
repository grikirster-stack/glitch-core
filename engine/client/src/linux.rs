//! Окно Linux: ввод, кадр и цикл игры. Протокол X11 — в `x11.rs`, динамики — в `pulse.rs`.
//!
//! Библиотек системы игра не ждёт: это один файл, собранный под musl, и запускается он на любом Linux. На Wayland его окно
//! показывает XWayland, он есть и в GNOME, и в KDE.
mod clipboard;
mod files;
mod icon;
mod keys;
mod narrator;
mod pads;
mod pulse;
mod startup;
pub mod web;
mod x11;

use super::{App, Client, Size, View};
use crate::desktop::{
    self,
    renew::{self, News, Place},
    Requests,
};
use clipboard::Clipboard;
use keys::{Layout, CTRL, SHIFT};
use mur_episode::{narrator::voice::Voice, Device, Screen, HEIGHT, MIDDLE, SECOND, WIDTH};
use pads::Pads;
pub use startup::at_boot;
use std::{
    env, io,
    path::PathBuf,
    process::{Command, Stdio},
    sync::mpsc::{Receiver, TryRecvError},
    thread,
    time::{Duration, Instant},
};
use x11::{Display, Event};

const TITLE: &str = "Мур-Глитч";
/// Кадр — раз в столько времени, как у таймера Windows.
const BEAT: Duration = Duration::from_millis(16);
/// За чужим окном игра стоит, и просыпаться часто ей незачем.
const DOZE: Duration = Duration::from_millis(250);
/// Кнопки мыши, которые держат, когда её ведут.
const HELD_LEFT: u16 = 0x100;
const HELD_MIDDLE: u16 = 0x200;
const HELD_RIGHT: u16 = 0x400;

/// Сервер, который открыли из терминала, говорит туда же: своего окна ему не нужно.
pub fn show_server() {}

/// Значка у часов на Linux нет: у каждого рабочего стола он свой, и рисуют его чужими библиотеками.
pub struct Tray;

pub fn hang(_: [String; 3], _: impl Fn() + Send + 'static) -> Option<Tray> {
    None
}

/// Окно и всё, что нужно ему между кадрами.
struct Stage {
    display: Display,
    layout: Layout,
    clipboard: Clipboard,
    /// Размер окна, кадра в нём и рисунка: издалека он подробнее кадра.
    size: (i32, i32),
    frame: Size,
    canvas: Size,
    pixels: Vec<u32>,
    /// Какие клавиши держат: повтор нажатия клавишей не считается.
    held: [bool; 256],
    /// Слушается игрока только окно впереди.
    focused: bool,
    hidden: bool,
    pads: Pads,
    requests: Requests,
    /// Голос заводим, когда попросят читать в первый раз.
    voice: Option<Voice>,
    package: Option<Receiver<News>>,
    choice: Option<files::Choice>,
}

impl Stage {
    fn open() -> io::Result<Self> {
        let mut size = (0, 0);
        let mut display = Display::open(TITLE, |screen| {
            let view = View::fit(
                (screen.size.0 - 32).clamp(WIDTH as i32, 2 * WIDTH as i32),
                (screen.size.1 - 100).clamp(HEIGHT as i32, 2 * HEIGHT as i32),
                (WIDTH, HEIGHT),
            );
            size = (view.w, view.h);
            size
        })?;
        display.set_icon(&icon::icon())?;
        let layout = Layout::new(display.letters()?);
        let clipboard = Clipboard::new(&mut display)?;
        Ok(Self {
            display,
            layout,
            clipboard,
            size,
            frame: (WIDTH, HEIGHT),
            canvas: (0, 0),
            pixels: Vec::new(),
            held: [false; 256],
            focused: false,
            hidden: false,
            pads: Pads::default(),
            requests: Requests::default(),
            voice: None,
            package: None,
            choice: None,
        })
    }

    fn view(&self) -> View {
        View::fit(self.size.0, self.size.1, self.frame)
    }

    /// Нарисовать кадр под окно и показать его.
    fn draw(&mut self, client: &mut Client) -> io::Result<()> {
        // Прошлый кадр ещё в пути: этот пропустим, а мир идёт дальше.
        if !self.display.is_ready() || self.size.0 <= 0 || self.size.1 <= 0 {
            return Ok(());
        }
        self.frame = client.app.fit(Screen {
            size: self.size,
            ..Screen::default()
        });
        self.canvas = client.app.canvas();
        self.pixels.resize(self.canvas.0 * self.canvas.1, 0);
        client.app.render(&mut self.pixels);
        self.show()
    }

    fn show(&mut self) -> io::Result<()> {
        let View { x, y, w, h, .. } = self.view();
        self.display
            .draw(&self.pixels, self.canvas, [x, y, w, h], self.size)
    }

    /// Что-то случилось с окном. `true` — игру закрыли.
    fn heed(&mut self, client: &mut Client, event: Event) -> io::Result<bool> {
        match event {
            Event::Key { code, state, down } => self.key(client, code, state, down),
            Event::Button { button, at, down } => self.button(client, button, at, down),
            Event::Motion { at, state } if self.focused => self.motion(client, at, state),
            Event::Motion { .. } | Event::Drawn => {}
            Event::Focus(true) => {
                self.focused = true;
                // Русский язык могли добавить в настройках, пока игра была за чужим окном. Сервер говорит о новой раскладке
                // только тем, кто просит об этом отдельно.
                self.layout = Layout::new(self.display.letters()?);
                client.last = Some(Instant::now());
                client.app.set_zone(zone());
            }
            Event::Focus(false) => {
                self.focused = false;
                self.held = [false; 256];
                // Мир с друзьями живёт и за чужим окном.
                client.last = client.last.filter(|_| client.app.has_friends());
                // Не записалось — игра всё равно цела в памяти, запишем при следующем случае.
                if let Err(error) = client.app.lost_focus() {
                    show_error(&error);
                }
            }
            Event::Resize(wide, tall) => self.size = (wide, tall),
            Event::Exposed if !self.pixels.is_empty() => self.show()?,
            Event::Exposed => {}
            Event::Close => return client.app.close_requested(),
            Event::Layout => self.layout = Layout::new(self.display.letters()?),
            Event::Lost => self.clipboard.lose(),
            Event::Asked(request) => self.clipboard.give(&mut self.display, &request)?,
        }
        Ok(false)
    }

    /// Порядок тот же, что у окна Windows: сначала табло и имена, где нужны буквы, потом сама игра.
    fn key(&mut self, client: &mut Client, code: u8, state: u16, down: bool) {
        let is_repeat = std::mem::replace(&mut self.held[usize::from(code)], down) && down;
        let key = self.layout.key(code);
        let letter = self.layout.text(code, state).filter(|_| down);
        let has_ctrl = state & CTRL != 0;
        let app = &mut client.app;
        if down && app.writing_sign() && !matches!(key, Some(0x1b | 0x70..=0x7b)) {
            match key.filter(|_| !has_ctrl) {
                Some(0x25) => app.sign_arrow(-1, 0),
                Some(0x26) => app.sign_arrow(0, -1),
                Some(0x27) => app.sign_arrow(1, 0),
                Some(0x28) => app.sign_arrow(0, 1),
                Some(0x08 | 0x2e) => app.type_sign('\u{8}'),
                Some(0x09) => app.type_sign('\t'),
                Some(0x0d) => app.type_sign('\r'),
                _ => {
                    if let Some(letter) = letter.filter(|letter| !letter.is_control()) {
                        app.type_sign(letter);
                    }
                }
            }
            return;
        }
        if down && app.naming() {
            let is_enter = key == Some(0x0d);
            // Нельзя подтвердить замену с геймпада, пока Enter ещё зажат.
            if is_enter && is_repeat {
                return;
            }
            let is_command = matches!(key, Some(0x1b | 0x25..=0x28));
            if !is_command && !(is_enter && app.has_name_box()) {
                if let Some(letter) = letter {
                    app.type_name(letter);
                }
                return;
            }
        }
        if let Some(key) = key.filter(|_| self.focused && !is_repeat) {
            client.key(key, state & SHIFT != 0, down);
        }
    }

    fn motion(&mut self, client: &mut Client, at: (i32, i32), state: u16) {
        let Some((x, y)) = self.view().point(at.0, at.1) else {
            return;
        };
        let held = |button: u16| state & button != 0;
        if held(HELD_MIDDLE) && client.app.editing() {
            client.app.pointer(MIDDLE, x, y, true);
        } else if held(HELD_LEFT) {
            client.app.pointer(0, x, y, true);
        } else if held(HELD_RIGHT) {
            client.app.pointer(SECOND, x, y, true);
        } else {
            client.app.hover(x, y);
        }
    }

    fn button(&mut self, client: &mut Client, button: u8, at: (i32, i32), down: bool) {
        let point = self.view().point(at.0, at.1);
        let id = match button {
            1 => 0,
            2 => MIDDLE,
            3 => SECOND,
            4 | 5 if down && self.focused => {
                if let Some((x, y)) = point.filter(|_| client.app.editing()) {
                    client.app.hover(x, y);
                }
                // Колесо от себя — к предыдущей ячейке.
                return client.app.wheel(if button == 4 { 1. } else { -1. });
            }
            _ => return,
        };
        match point {
            Some((x, y)) if !down || self.focused => client.app.pointer(id, x, y, down),
            None if !down => client.app.cancel_pointer(id),
            _ => {}
        }
    }

    /// Шаг игры, кадр и всё, о чём она просит систему. `true` — игру закрыли.
    fn beat(&mut self, client: &mut Client, place: Option<&Place>) -> io::Result<bool> {
        if self.focused {
            client.app.gamepad(self.pads.read());
        }
        client.tick(Instant::now());
        // С геймпадом курсор только мешает: целится крестик у котика.
        let hides = client.app.hides_mouse() && self.focused;
        if hides != self.hidden {
            self.hidden = hides;
            self.display.hide_mouse(hides)?;
        }
        self.draw(client)?;
        let app = &mut client.app;
        while let Some(order) = app.asks_voice() {
            self.voice.get_or_insert_with(narrator::start).obey(order);
        }
        if let Some(voice) = &self.voice {
            app.hear_voice(voice.report());
        }
        if app.asks_quit() && app.close_requested()? {
            return Ok(true);
        }
        if app.asks_paste() {
            app.paste(&self.clipboard.read(&mut self.display)?);
        }
        if let Some(letter) = app.asks_share() {
            app.shared(self.clipboard.write(&mut self.display, &letter)?);
        }
        if let Some(parcel) = app.asks_parcel() {
            app.parcel_sent(self.clipboard.write_file(&mut self.display, &parcel)?);
        }
        if let Some(report) = app.asks_report() {
            app.reported(self.clipboard.write(&mut self.display, &report)?);
        }
        if app.asks_file() {
            self.choice = Some(files::pick(app.file_words()));
        }
        match self.choice.as_ref().map(Receiver::try_recv) {
            Some(Ok(Some(path))) => {
                let (file, name) = desktop::read(&path).unwrap_or_default();
                app.receive(&file, &name);
                self.choice = None;
            }
            Some(Ok(None) | Err(TryRecvError::Disconnected)) => self.choice = None,
            Some(Err(TryRecvError::Empty)) | None => {}
        }
        if let Some(address) = app.asks_web() {
            self.requests.ask(address);
        }
        if let Some(body) = self.requests.answer() {
            app.web_answered(body.as_deref());
        }
        if let Some(link) = app.asks_link() {
            app.link_opened(web::open(&link));
        }
        if let Some((wanted, place)) = app.asks_package().zip(place) {
            self.package = Some(renew::fetch(wanted, place.clone()));
        }
        for news in self.package.iter().flat_map(|news| news.try_iter()) {
            match news {
                News::Arrived(bytes) => app.package_arrived(bytes),
                News::Ready(done) => app.package_ready(done),
            }
        }
        if let Some(raise) = app.asks_server() {
            app.server_raised(desktop::door::open(place, &raise).is_ok());
        }
        if let Some(on) = app.asks_at_boot() {
            app.at_boot_set(desktop::door::at_boot(place, on).is_ok());
        }
        if app.asks_restart() && desktop::restart(client, place) {
            return client.app.close_requested();
        }
        Ok(false)
    }

    /// Окно открыто, пока его не закроют.
    fn play(&mut self, client: &mut Client, place: Option<&Place>) -> io::Result<()> {
        let mut next = Instant::now();
        loop {
            // Мышь шлёт до тысячи событий в секунду. Кадр их всех не ждёт.
            while let Some(event) = self.display.event(next)? {
                if self.heed(client, event)? {
                    return Ok(());
                }
                if Instant::now() > next + BEAT {
                    break;
                }
            }
            if client.last.is_none() {
                next = Instant::now() + DOZE;
                continue;
            }
            // Игра только что проснулась — сразу за дело.
            next = (next.min(Instant::now()) + BEAT).max(Instant::now());
            if self.beat(client, place)? {
                return Ok(());
            }
        }
    }

    /// Прогон для `--smoke`: клавиша, кадр, буфер обмена и просьба закрыть окно идут через сервер, как настоящие.
    fn rehearse(&mut self, client: &mut Client) -> io::Result<()> {
        let patience = Instant::now() + Duration::from_secs(20);
        let wait = |stage: &mut Self, client: &mut Client, what: Event| loop {
            let Some(event) = stage.display.event(patience)? else {
                return Err(io::Error::other(format!("Окно не дождалось: {what:?}")));
            };
            let is_it = event == what;
            if stage.heed(client, event)? || is_it {
                return Ok(());
            }
        };
        wait(self, client, Event::Exposed)?;
        // Клавиша A стоит на этом месте у любой клавиатуры.
        const A: u8 = 38;
        self.focused = true;
        client.last = Some(Instant::now() - Duration::from_millis(100));
        for down in [true, false] {
            let window = self.display.window;
            self.display.send(window, x11::typing(A, down, window))?;
            let state = 0;
            wait(
                self,
                client,
                Event::Key {
                    code: A,
                    state,
                    down,
                },
            )?;
            if down {
                self.beat(client, None)?;
                wait(self, client, Event::Drawn)?;
            }
        }
        let View { x, y, w, h, .. } = self.view();
        let (wide, tall) = self.canvas;
        for (across, down) in [(1, 1), (1, 3), (3, 1), (2, 2)] {
            let dot = self.pixels[tall * down / 4 * wide + wide * across / 4] & 0xff_ffff;
            // Середина этой точки рисунка в окне.
            let place = |from: i32, side: i32, part: usize, count: usize| {
                let at = count * part / 4;
                from + ((2 * at + 1) as i32 * side) / (2 * count as i32)
            };
            let at = (place(x, w, across, wide), place(y, h, down, tall));
            let shown = self.display.dot(at)?;
            if shown != dot {
                return Err(io::Error::other(format!(
                    "В окне {shown:06x} вместо {dot:06x}"
                )));
            }
        }
        let words = "Скопировано: ёЁ №7";
        let done = self.clipboard.write(&mut self.display, words)?;
        if !done || self.clipboard.read(&mut self.display)? != words {
            return Err(io::Error::other("Буфер обмена не держит слова"));
        }
        let (window, closing) = (self.display.window, self.display.closing());
        self.display.send(window, closing)?;
        wait(self, client, Event::Close)
    }
}

/// Запустить программу и не ждать её. `false` — такой программы нет.
fn launch(command: &mut Command) -> bool {
    let command = command.stdin(Stdio::null()).stdout(Stdio::null());
    let Ok(mut child) = command.stderr(Stdio::null()).spawn() else {
        return false;
    };
    // Закончившую программу должен кто-то забрать, иначе она так и висит в списке.
    let _ = thread::Builder::new().spawn(move || child.wait());
    true
}

/// На сколько секунд местные часы сейчас впереди гринвичских: это знает `date`, она есть везде.
fn zone() -> i64 {
    let answer = Command::new("date").arg("+%z").output();
    let words = answer.map(|answer| answer.stdout).unwrap_or_default();
    seconds(String::from_utf8_lossy(&words).trim()).unwrap_or(0)
}

/// «+0530» — пять с половиной часов.
fn seconds(zone: &str) -> Option<i64> {
    let number: i64 = zone.parse().ok()?;
    (zone.len() == 5).then_some((number / 100 * 60 + number % 100) * 60)
}

pub fn show_error(error: &io::Error) {
    files::complain(TITLE, &error.to_string());
}

/// Язык рабочего стола: «ru-RU», «en-US». `None` — система его не назвала.
pub fn system_language() -> Option<String> {
    let names = ["LC_ALL", "LC_MESSAGES", "LANG"];
    let mut found = names.into_iter().filter_map(|name| env::var(name).ok());
    language(&found.find(|name| !name.is_empty())?)
}

/// «ru_RU.UTF-8» — это «ru-RU».
fn language(name: &str) -> Option<String> {
    let name = name.split(['.', '@']).next()?;
    (!matches!(name, "" | "C" | "POSIX")).then(|| name.replace('_', "-"))
}

/// Папка, которую назвала система. Неполный путь по её же правилам не считается.
fn folder(name: &str) -> Option<PathBuf> {
    let path = env::var_os(name).map(PathBuf::from);
    path.filter(|path| path.is_absolute())
}

/// Где программы держат своё.
fn data_folder() -> io::Result<PathBuf> {
    folder("XDG_DATA_HOME")
        .or_else(|| Some(folder("HOME")?.join(".local/share")))
        .ok_or_else(|| io::Error::other("Не найдена домашняя папка"))
}

/// Где игра держит своё.
pub fn own_folder() -> io::Result<PathBuf> {
    Ok(data_folder()?.join("MurGlitchEpisode"))
}

/// `file` — файл мира, который открыли с помощью игры.
pub fn run(
    file: Option<PathBuf>,
    device: Device,
    limit: Option<i32>,
    minutes: Option<i32>,
    less_glitch: bool,
) -> io::Result<()> {
    let own = own_folder()?;
    mur_episode::watch_crashes(&own);
    let mut app = App::game(&own)?
        .with_device(device)
        .with_saves(data_folder()?.join("godot/app_userdata"))
        .with_fence()
        .with_server(mur_glitch_net::SERVER);
    app.set_zone(zone());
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
    pulse::start(app.speaker());
    let mut client = Client::new(app);
    let result = window(&mut client, false, place.as_ref());
    desktop::settle(&client, place);
    result
}

/// `is_trial` — короткий прогон без игрока.
pub fn window(client: &mut Client, is_trial: bool, place: Option<&Place>) -> io::Result<()> {
    let mut stage = Stage::open()?;
    stage.draw(client)?;
    stage.display.reveal()?;
    let result = if is_trial {
        stage.rehearse(client)
    } else {
        stage.play(client, place)
    };
    // Экран закрылся сам: выключили компьютер или вышли из сеанса. Мир к этому часу уже должен лежать в файле.
    result.inspect_err(|_| {
        let _ = client.pause();
    })
}

#[test]
fn a_zone_is_read_with_its_sign_and_half_hours() {
    assert_eq!(seconds("+0300"), Some(3 * 3600));
    assert_eq!(seconds("-0330"), Some(-(3 * 3600 + 1800)));
    assert_eq!(seconds("+0545"), Some(5 * 3600 + 45 * 60));
    assert_eq!(seconds("UTC"), None);
    let zone = zone();
    assert!(zone.abs() <= 14 * 3600 && zone % 900 == 0, "{zone}");
}

#[test]
fn a_language_is_cut_to_its_code() {
    assert_eq!(language("ru_RU.UTF-8").as_deref(), Some("ru-RU"));
    assert_eq!(language("pt_BR@latin").as_deref(), Some("pt-BR"));
    assert_eq!(language("C.UTF-8"), None);
    assert_eq!(language("POSIX"), None);
}
