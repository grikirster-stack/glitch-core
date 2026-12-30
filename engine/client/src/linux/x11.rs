//! Протокол X11: соединение с экраном, запросы, ответы и события. Своих библиотек у игры нет, поэтому она говорит с
//! сервером сама. На Wayland вместо него отвечает XWayland.
//!
//! Все числа — младшим байтом вперёд: так мы представились при знакомстве, и сервер подстраивается.
use std::{
    collections::VecDeque,
    env, fs,
    io::{self, BufWriter, Read, Write},
    net::TcpStream,
    os::{
        linux::net::SocketAddrExt,
        unix::net::{SocketAddr, UnixStream},
    },
    path::PathBuf,
    sync::mpsc::{channel, Receiver, RecvTimeoutError},
    thread,
    time::{Duration, Instant},
};

/// Номер окна, рисунка или имени у сервера.
pub type Id = u32;

/// Сколько ждём ответа. Сервер на этом же компьютере отвечает за доли миллисекунды.
const PATIENCE: Duration = Duration::from_secs(10);
/// Запрос длиннее сервер не примет без расширения, а кадр легко делится на полосы.
const LONGEST: usize = 65_535 * 4;

/// Имена, которые сервер раздал заранее.
pub const ATOM: Id = 4;
pub const CARDINAL: Id = 6;
pub const STRING: Id = 31;
const WM_CLASS: Id = 67;
const WM_NAME: Id = 39;
const WM_NORMAL_HINTS: Id = 40;
const WM_SIZE_HINTS: Id = 41;

/// События, которые нужны окну: клавиши, мышь, перерисовка, размер, фокус и чужие ответы буфера обмена.
const LISTENS: u32 = 0x1 | 0x2 | 0x4 | 0x8 | 0x40 | 0x8000 | 0x2_0000 | 0x20_0000 | 0x40_0000;

/// Что случилось с окном.
#[derive(Debug, PartialEq)]
pub enum Event {
    /// Номер клавиши на клавиатуре и что при этом держат: Shift, Ctrl и раскладка.
    Key {
        code: u8,
        state: u16,
        down: bool,
    },
    /// Кнопки мыши: 1 — левая, 2 — средняя, 3 — правая, 4 и 5 — колесо.
    Button {
        button: u8,
        at: (i32, i32),
        down: bool,
    },
    Motion {
        at: (i32, i32),
        state: u16,
    },
    Focus(bool),
    Resize(i32, i32),
    /// Часть окна открылась, и рисунка на ней нет.
    Exposed,
    /// Окно закрывают крестиком или Alt+F4.
    Close,
    /// Сменили раскладку клавиатуры.
    Layout,
    /// Скопировали в другой программе: наше из буфера обмена ушло.
    Lost,
    /// Другая программа вставляет то, что скопировали у нас.
    Asked(Request),
    /// Прошлый кадр уже на экране.
    Drawn,
}

/// Просьба отдать скопированное: кому, в каком виде и куда положить.
#[derive(Debug, PartialEq)]
pub struct Request {
    pub time: u32,
    pub window: Id,
    pub selection: Id,
    pub target: Id,
    pub property: Id,
}

/// Экран, на котором откроется окно.
#[derive(Clone, Copy, Debug, Default)]
pub struct Screen {
    root: Id,
    visual: Id,
    pub size: (i32, i32),
}

/// Как расширение RENDER называет точки наших кадров и точки окна.
#[derive(Clone, Copy)]
struct Formats {
    frame: Id,
    window: Id,
}

/// Кадр на стороне сервера. Растягивает его сам сервер: по сети и через память ходит только исходный рисунок.
struct Sheet {
    pixmap: Id,
    picture: Id,
    gc: Id,
    size: (usize, usize),
}

pub struct Display {
    out: BufWriter<Box<dyn Write>>,
    inbox: Receiver<Vec<u8>>,
    /// Пришло раньше ответа, которого мы ждали.
    early: VecDeque<Vec<u8>>,
    sent: u16,
    ids: std::ops::Range<Id>,
    step: Id,
    pub screen: Screen,
    codes: (u8, u8),
    render: u8,
    formats: Formats,
    pub window: Id,
    /// Окно глазами RENDER.
    canvas: Id,
    sheet: Option<Sheet>,
    /// Ответ на этот запрос скажет, что кадр нарисован.
    drawing: Option<u16>,
    protocols: Id,
    delete: Id,
    /// Когда в последний раз нажимали: этим временем подписывают скопированное.
    pub time: u32,
}

fn broken() -> io::Error {
    io::Error::new(
        io::ErrorKind::BrokenPipe,
        "Экран закрылся: сервер X11 больше не отвечает",
    )
}

/// Два числа по 16 бит в одном: сначала первое.
fn pair(a: i32, b: i32) -> u32 {
    u32::from(a as u16) | u32::from(b as u16) << 16
}

fn half(message: &[u8], at: usize) -> u16 {
    u16::from_le_bytes([message[at], message[at + 1]])
}

fn word(message: &[u8], at: usize) -> u32 {
    u32::from_le_bytes([
        message[at],
        message[at + 1],
        message[at + 2],
        message[at + 3],
    ])
}

/// Нажатие или отпускание клавиши, каким его шлёт сервер.
pub fn typing(code: u8, down: bool, window: Id) -> [u32; 8] {
    let kind = if down { 2 } else { 3 };
    const SAME_SCREEN: u32 = 1 << 16;
    [
        kind | u32::from(code) << 8,
        0,
        0,
        window,
        0,
        0,
        0,
        SAME_SCREEN,
    ]
}

fn point(message: &[u8], at: usize) -> (i32, i32) {
    let side = |at| i32::from(half(message, at) as i16);
    (side(at), side(at + 2))
}

/// `$DISPLAY` по частям: имя компьютера, номер экрана. Пустое имя — этот компьютер.
fn place(display: &str) -> Option<(&str, u16)> {
    let (host, number) = display.rsplit_once(':')?;
    let number = number.split('.').next()?;
    let host = if host == "unix" { "" } else { host };
    Some((host, number.parse().ok()?))
}

/// Пропуск к экрану из файла `.Xauthority`. Записей в нём несколько: берём свою, а нет её — подходящую по номеру.
fn pass(file: &[u8], host: &str, number: u16) -> Option<Vec<u8>> {
    const LOCAL: u16 = 256;
    const ANY: u16 = 0xffff;
    let mut rest = file;
    // Числа в этом файле — старшим байтом вперёд.
    let mut take = |count: usize| {
        let (part, tail) = rest.split_at_checked(count)?;
        rest = tail;
        Some(part)
    };
    let mut spare = None;
    loop {
        let Some(family) = take(2) else {
            return spare;
        };
        let family = u16::from_be_bytes([family[0], family[1]]);
        let mut field = || {
            let size = take(2)?;
            take(usize::from(u16::from_be_bytes([size[0], size[1]])))
        };
        let (address, shown, name, data) = (field()?, field()?, field()?, field()?);
        let is_ours = shown.is_empty() || shown == number.to_string().as_bytes();
        if !is_ours || name != b"MIT-MAGIC-COOKIE-1" {
            continue;
        }
        if family == ANY || family == LOCAL && address == host.as_bytes() {
            return Some(data.to_vec());
        }
        spare.get_or_insert_with(|| data.to_vec());
    }
}

/// Сказать серверу, кто мы. Ответ — всё, что он рассказал о себе.
fn greet(stream: &mut (impl Read + Write), pass: Option<Vec<u8>>) -> io::Result<Vec<u8>> {
    let name: &[u8] = if pass.is_some() {
        b"MIT-MAGIC-COOKIE-1"
    } else {
        b""
    };
    let data = pass.unwrap_or_default();
    let mut hello = vec![b'l', 0, 11, 0, 0, 0];
    hello.extend((name.len() as u16).to_le_bytes());
    hello.extend((data.len() as u16).to_le_bytes());
    hello.extend([0, 0]);
    for part in [name, &data[..]] {
        hello.extend(part);
        hello.resize(hello.len().next_multiple_of(4), 0);
    }
    stream.write_all(&hello)?;
    let mut head = [0; 8];
    stream.read_exact(&mut head)?;
    let mut answer = vec![0; usize::from(half(&head, 6)) * 4];
    stream.read_exact(&mut answer)?;
    if head[0] != 1 {
        let reason = &answer[..usize::from(head[1]).min(answer.len())];
        let reason = String::from_utf8_lossy(reason);
        return Err(io::Error::other(format!(
            "Экран не пустил игру. {}",
            reason.trim()
        )));
    }
    Ok(answer)
}

/// Что сервер рассказал о себе: номера для наших окон, клавиши и первый экран.
fn learn(answer: &[u8]) -> Option<(Id, Id, (u8, u8), Screen)> {
    let vendor = usize::from(half(answer, 16)).next_multiple_of(4);
    let formats = usize::from(answer[21]);
    let packs = (0..formats).map(|i| &answer[32 + vendor + i * 8..]);
    // Кадр шлём по четыре байта на точку, другой упаковки ни у кого давно нет.
    if packs
        .clone()
        .any(|format| format[0] == 24 && format[1] != 32)
    {
        return None;
    }
    let screen = &answer[32 + vendor + formats * 8..];
    let (wide, tall) = point(screen, 20);
    let screen = Screen {
        root: word(screen, 0),
        visual: word(screen, 32),
        size: (wide, tall),
    };
    Some((
        word(answer, 4),
        word(answer, 8),
        (answer[26], answer[27]),
        screen,
    ))
}

/// Имена точек из ответа RENDER: обычные 24-битные и те, что у окна.
fn formats(answer: &[u8], visual: Id) -> Option<Formats> {
    let [kinds, screens] = [8, 12].map(|at| word(answer, at));
    let kinds = kinds as usize;
    let is_plain = |kind: &&[u8]| {
        let shifts = [8, 12, 16].map(|at| half(kind, at));
        let masks = [10, 14, 18].map(|at| half(kind, at));
        kind[4] == 1 && kind[5] == 24 && shifts == [16, 8, 0] && masks == [255; 3]
    };
    let frame = (0..kinds)
        .map(|i| &answer[32 + i * 28..])
        .find(is_plain)
        .map(|kind| word(kind, 0))?;
    let mut at = 32 + kinds * 28;
    for _ in 0..screens {
        let depths = word(answer, at);
        at += 8;
        for _ in 0..depths {
            let visuals = usize::from(half(answer, at + 2));
            at += 8;
            let mut pairs = (0..visuals).map(|i| at + i * 8);
            if let Some(found) = pairs.find(|&at| word(answer, at) == visual) {
                let window = word(answer, found + 4);
                return Some(Formats { frame, window });
            }
            at += visuals * 8;
        }
    }
    None
}

/// Читает всё, что шлёт сервер, и раскладывает по одному: событие — 32 байта, ответ бывает длиннее.
fn listen(mut stream: impl Read + Send + 'static) -> Receiver<Vec<u8>> {
    let (post, inbox) = channel();
    thread::spawn(move || loop {
        let mut message = vec![0; 32];
        if stream.read_exact(&mut message).is_err() {
            return;
        }
        // Ответ и событие расширения несут за собой ещё столько слов.
        if matches!(message[0] & 0x7f, 1 | 35) {
            let more = word(&message, 4) as usize * 4;
            message.resize(32 + more, 0);
            if stream.read_exact(&mut message[32..]).is_err() {
                return;
            }
        }
        if post.send(message).is_err() {
            return;
        }
    });
    inbox
}

type Stream = (Box<dyn Write>, Receiver<Vec<u8>>, Vec<u8>);

/// Дойти до сервера: на этом компьютере — через сокет в файле или без него, до чужого — по сети.
fn connect() -> io::Result<Stream> {
    let display = env::var("DISPLAY").unwrap_or_default();
    let (host, number) = place(&display).ok_or_else(|| {
        io::Error::new(
            io::ErrorKind::NotFound,
            "Не нашёлся экран: переменная DISPLAY пуста. Игре нужен X11, а на Wayland — XWayland",
        )
    })?;
    let own = fs::read_to_string("/proc/sys/kernel/hostname").unwrap_or_default();
    let file = env::var_os("XAUTHORITY").map(PathBuf::from).or_else(|| {
        let home = env::var_os("HOME")?;
        Some(PathBuf::from(home).join(".Xauthority"))
    });
    let file = file.and_then(|path| fs::read(path).ok());
    let name = if host.is_empty() { own.trim() } else { host };
    let pass = file.and_then(|file| pass(&file, name, number));
    if !host.is_empty() {
        let mut stream = TcpStream::connect((host, 6000 + number))?;
        stream.set_nodelay(true)?;
        let answer = greet(&mut stream, pass)?;
        let inbox = listen(stream.try_clone()?);
        return Ok((Box::new(stream), inbox, answer));
    }
    let path = format!("/tmp/.X11-unix/X{number}");
    let mut stream = UnixStream::connect(&path).or_else(|error| {
        let hidden = SocketAddr::from_abstract_name(path.as_bytes())?;
        UnixStream::connect_addr(&hidden).map_err(|_| error)
    })?;
    let answer = greet(&mut stream, pass)?;
    let inbox = listen(stream.try_clone()?);
    Ok((Box::new(stream), inbox, answer))
}

impl Display {
    /// Открыть окно такого размера, пока спрятанное.
    pub fn open(title: &str, size: impl FnOnce(Screen) -> (i32, i32)) -> io::Result<Self> {
        let old = || {
            io::Error::other("Этот экран слишком старый: нужен цвет в 24 бита и расширение RENDER")
        };
        let (out, inbox, answer) = connect()?;
        let (base, mask, codes, screen) = learn(&answer).ok_or_else(old)?;
        let step = mask & mask.wrapping_neg();
        let mut display = Self {
            out: BufWriter::with_capacity(1 << 16, out),
            inbox,
            early: VecDeque::new(),
            sent: 0,
            ids: base..base + mask,
            step,
            screen,
            codes,
            render: 0,
            formats: Formats {
                frame: 0,
                window: 0,
            },
            window: 0,
            canvas: 0,
            sheet: None,
            drawing: None,
            protocols: 0,
            delete: 0,
            time: 0,
        };
        display.render = display.extension("RENDER")?.ok_or_else(old)?;
        // Прежде чем просить, у расширения спрашивают версию.
        let version = display.request(display.render, 0, &[0, 11], &[])?;
        display.reply(version)?;
        let kinds = display.request(display.render, 1, &[], &[])?;
        let kinds = display.reply(kinds)?;
        display.formats = formats(&kinds, screen.visual).ok_or_else(old)?;
        display.quiet_repeats()?;
        display.show(title, size(screen))?;
        Ok(display)
    }

    fn id(&mut self) -> Id {
        let id = self.ids.start;
        self.ids.start += self.step;
        id
    }

    /// Послать запрос: его номер, байт при нём, слова по 32 бита и хвост любой длины. Ответ — порядковый номер.
    fn request(&mut self, code: u8, data: u8, words: &[u32], tail: &[u8]) -> io::Result<u16> {
        let size = 4 + words.len() * 4 + tail.len();
        let length = size.div_ceil(4) as u16;
        self.out.write_all(&[code, data])?;
        self.out.write_all(&length.to_le_bytes())?;
        for word in words {
            self.out.write_all(&word.to_le_bytes())?;
        }
        self.out.write_all(tail)?;
        self.out
            .write_all(&[0; 3][..size.next_multiple_of(4) - size])?;
        self.sent = self.sent.wrapping_add(1);
        Ok(self.sent)
    }

    /// Дождаться ответа на запрос. События, которые пришли раньше него, подождут своей очереди.
    fn reply(&mut self, number: u16) -> io::Result<Vec<u8>> {
        self.out.flush()?;
        loop {
            let message = self.inbox.recv_timeout(PATIENCE).map_err(|_| broken())?;
            let is_ours = half(&message, 2) == number;
            match message[0] {
                0 if is_ours => {
                    let words = format!(
                        "Экран отказал в запросе {}: ошибка {}",
                        message[10], message[1]
                    );
                    return Err(io::Error::other(words));
                }
                1 if is_ours => return Ok(message),
                _ => self.early.push_back(message),
            }
        }
    }

    /// Номер запросов этого расширения. `None` — его нет.
    fn extension(&mut self, name: &str) -> io::Result<Option<u8>> {
        let asked = self.request(98, 0, &[name.len() as u32], name.as_bytes())?;
        let answer = self.reply(asked)?;
        Ok((answer[8] != 0).then_some(answer[9]))
    }

    /// Имя, под которым сервер знает это слово.
    pub fn atom(&mut self, name: &str) -> io::Result<Id> {
        let asked = self.request(16, 0, &[name.len() as u32], name.as_bytes())?;
        Ok(word(&self.reply(asked)?, 8))
    }

    /// Пока клавишу держат, X11 шлёт нажатия вперемешку с отпусканиями, которых не было. Просим только нажатия.
    fn quiet_repeats(&mut self) -> io::Result<()> {
        let Some(keyboard) = self.extension("XKEYBOARD")? else {
            return Ok(());
        };
        let used = self.request(keyboard, 0, &[pair(1, 0)], &[])?;
        self.reply(used)?;
        const CORE_KEYBOARD: u32 = 0x100;
        const DETECTABLE: u32 = 1;
        let words = [CORE_KEYBOARD, DETECTABLE, DETECTABLE, 0, 0, 0];
        let asked = self.request(keyboard, 21, &words, &[])?;
        self.reply(asked).map(|_| ())
    }

    fn show(&mut self, title: &str, (wide, tall): (i32, i32)) -> io::Result<()> {
        self.window = self.id();
        const NO_BACKGROUND: u32 = 1;
        const EVENTS: u32 = 0x800;
        let words = [
            self.window,
            self.screen.root,
            pair(0, 0),
            pair(wide, tall),
            pair(0, 1),
            self.screen.visual,
            NO_BACKGROUND | EVENTS,
            0,
            LISTENS,
        ];
        self.request(1, 0, &words, &[])?;
        self.canvas = self.id();
        let words = [self.canvas, self.window, self.formats.window, 0];
        self.request(self.render, 4, &words, &[])?;

        let utf8 = self.atom("UTF8_STRING")?;
        let name = self.atom("_NET_WM_NAME")?;
        self.protocols = self.atom("WM_PROTOCOLS")?;
        self.delete = self.atom("WM_DELETE_WINDOW")?;
        // Прежнее имя понимает только латиницу.
        self.put(self.window, WM_NAME, STRING, b"Mur-Glitch")?;
        self.put(self.window, name, utf8, title.as_bytes())?;
        self.put(self.window, WM_CLASS, STRING, b"mur-glitch\0Mur-Glitch\0")?;
        self.put_words(self.window, self.protocols, ATOM, &[self.delete])?;
        // Меньше обычного кадра окно не бывает.
        const SIZE: u32 = 8;
        const LEAST: u32 = 16;
        let mut hints = [0; 18];
        hints[0] = SIZE | LEAST;
        (hints[3], hints[4]) = (wide as u32, tall as u32);
        (hints[5], hints[6]) = (mur_episode::WIDTH as u32, mur_episode::HEIGHT as u32);
        self.put_words(self.window, WM_NORMAL_HINTS, WM_SIZE_HINTS, &hints)
    }

    /// Показать окно на экране.
    pub fn reveal(&mut self) -> io::Result<()> {
        self.request(8, 0, &[self.window], &[])?;
        self.out.flush()
    }

    /// Записать свойство окна байтами или словами.
    pub fn put(&mut self, window: Id, name: Id, kind: Id, bytes: &[u8]) -> io::Result<()> {
        let words = [window, name, kind, 8, bytes.len() as u32];
        self.request(18, 0, &words, bytes).map(|_| ())
    }

    pub fn put_words(&mut self, window: Id, name: Id, kind: Id, values: &[u32]) -> io::Result<()> {
        let head = [window, name, kind, 32, values.len() as u32];
        let words = [&head[..], values].concat();
        self.request(18, 0, &words, &[]).map(|_| ())
    }

    /// Прочитать свойство своего окна и стереть его: вид и байты, не больше `most`.
    pub fn take(&mut self, name: Id, most: usize) -> io::Result<(Id, Vec<u8>)> {
        const DELETE: u8 = 1;
        let words = [self.window, name, 0, 0, most.div_ceil(4) as u32];
        let asked = self.request(20, DELETE, &words, &[])?;
        let answer = self.reply(asked)?;
        let size = word(&answer, 16) as usize * usize::from(answer[1]) / 8;
        let bytes = answer[32..].iter().take(size.min(most)).copied().collect();
        Ok((word(&answer, 8), bytes))
    }

    /// Значок окна: ширина, высота и точки ARGB.
    pub fn set_icon(&mut self, icon: &[u32]) -> io::Result<()> {
        let name = self.atom("_NET_WM_ICON")?;
        self.put_words(self.window, name, CARDINAL, icon)
    }

    /// Спрятать стрелку мыши над окном или вернуть обычную.
    pub fn hide_mouse(&mut self, hide: bool) -> io::Result<()> {
        const CURSOR: u32 = 0x4000;
        let mut cursor = 0;
        if hide {
            // Пустой рисунок в одну точку: он и вид, и маска.
            let dot = self.id();
            self.request(53, 1, &[dot, self.window, pair(1, 1)], &[])?;
            let gc = self.id();
            const COLOR: u32 = 4;
            self.request(55, 0, &[gc, dot, COLOR, 0], &[])?;
            self.request(70, 0, &[dot, gc, pair(0, 0), pair(1, 1)], &[])?;
            cursor = self.id();
            self.request(93, 0, &[cursor, dot, dot, 0, 0, 0, 0], &[])?;
            self.request(60, 0, &[gc], &[])?;
            self.request(54, 0, &[dot], &[])?;
        }
        self.request(2, 0, &[self.window, CURSOR, cursor], &[])?;
        if hide {
            // Окно держит его само, номер больше не нужен.
            self.request(95, 0, &[cursor], &[])?;
        }
        Ok(())
    }

    /// Успел ли экран показать прошлый кадр. Не успел — новый только встал бы в очередь за ним.
    pub fn is_ready(&self) -> bool {
        self.drawing.is_none()
    }

    /// Показать кадр в этом месте окна: слева, сверху, ширина и высота. Вокруг него чёрные поля.
    pub fn draw(
        &mut self,
        pixels: &[u32],
        size: (usize, usize),
        place: [i32; 4],
        window: (i32, i32),
    ) -> io::Result<()> {
        let sheet = self.sheet(size)?;
        let (pixmap, gc, picture) = (sheet.pixmap, sheet.gc, sheet.picture);
        let (wide, tall) = size;
        const HEAD: usize = 24;
        let rows = (LONGEST - HEAD) / (wide * 4);
        const PACKED: u8 = 2;
        for (i, strip) in pixels[..wide * tall].chunks(rows * wide).enumerate() {
            let lines = (strip.len() / wide) as i32;
            let words = [
                pixmap,
                gc,
                pair(wide as i32, lines),
                pair(0, (i * rows) as i32),
                24 << 8,
            ];
            let bytes: Vec<u8> = strip.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            self.request(72, PACKED, &words, &bytes)?;
        }
        let [x, y, w, h] = place;
        // Какая точка рисунка попадёт в каждую точку окна: числа с шестнадцатью битами дроби.
        let step = |from: usize, to: i32| ((from as i64) << 16) as i64 / i64::from(to.max(1));
        let (across, down) = (step(wide, w) as u32, step(tall, h) as u32);
        let words = [picture, across, 0, 0, 0, down, 0, 0, 0, 1 << 16];
        self.request(self.render, 28, &words, &[])?;
        // Подробный рисунок бывает и больше окна. Тогда соседние точки смешиваем, а не выбрасываем через одну.
        let shrinks = w < wide as i32 || h < tall as i32;
        let filter: &[u8] = if shrinks { b"bilinear" } else { b"nearest" };
        self.request(self.render, 30, &[picture, filter.len() as u32], filter)?;
        const COPY: u32 = 1;
        let words = [COPY, picture, 0, self.canvas, 0, 0, pair(x, y), pair(w, h)];
        self.request(self.render, 8, &words, &[])?;
        let (right, bottom) = (window.0 - x - w, window.1 - y - h);
        let margins = [
            [0, 0, x, window.1],
            [x + w, 0, right, window.1],
            [0, 0, window.0, y],
            [0, y + h, window.0, bottom],
        ];
        let margins = margins.iter().filter(|[_, _, w, h]| *w > 0 && *h > 0);
        let black = [COPY, self.canvas, 0, 0xffff_0000];
        let words: Vec<u32> = black
            .into_iter()
            .chain(margins.flat_map(|&[x, y, w, h]| [pair(x, y), pair(w, h)]))
            .collect();
        if words.len() > black.len() {
            self.request(self.render, 26, &words, &[])?;
        }
        // Любой вопрос с ответом: придёт он, когда всё перед ним уже сделано.
        self.drawing = Some(self.request(43, 0, &[], &[])?);
        self.out.flush()
    }

    /// Место под рисунок такого размера.
    fn sheet(&mut self, size: (usize, usize)) -> io::Result<&Sheet> {
        if self.sheet.as_ref().is_none_or(|sheet| sheet.size != size) {
            if let Some(old) = self.sheet.take() {
                self.request(self.render, 7, &[old.picture], &[])?;
                self.request(60, 0, &[old.gc], &[])?;
                self.request(54, 0, &[old.pixmap], &[])?;
            }
            let [pixmap, picture, gc] = [(); 3].map(|()| self.id());
            let area = pair(size.0 as i32, size.1 as i32);
            self.request(53, 24, &[pixmap, self.window, area], &[])?;
            self.request(55, 0, &[gc, pixmap, 0], &[])?;
            let words = [picture, pixmap, self.formats.frame, 0];
            self.request(self.render, 4, &words, &[])?;
            self.sheet = Some(Sheet {
                pixmap,
                picture,
                gc,
                size,
            });
        }
        self.sheet.as_ref().ok_or_else(broken)
    }

    /// Точка окна, какой её видит экран. Нужна только проверке.
    pub fn dot(&mut self, (x, y): (i32, i32)) -> io::Result<u32> {
        const PACKED: u8 = 2;
        let words = [self.window, pair(x, y), pair(1, 1), u32::MAX];
        let asked = self.request(73, PACKED, &words, &[])?;
        Ok(word(&self.reply(asked)?, 32) & 0xff_ffff)
    }

    /// Какие буквы на клавишах: первый номер, сколько букв на каждой и сами буквы.
    pub fn letters(&mut self) -> io::Result<(u8, usize, Vec<u32>)> {
        let (first, last) = self.codes;
        let count = last - first + 1;
        let words = [u32::from(first) | u32::from(count) << 8];
        let asked = self.request(101, 0, &words, &[])?;
        let answer = self.reply(asked)?;
        let letters = answer[32..].chunks_exact(4).map(|four| word(four, 0));
        Ok((first, usize::from(answer[1]), letters.collect()))
    }

    /// Объявить, что в этом буфере теперь наше. `false` — другая программа успела раньше.
    pub fn own(&mut self, selection: Id) -> io::Result<bool> {
        self.request(22, 0, &[self.window, selection, self.time], &[])?;
        let asked = self.request(23, 0, &[selection], &[])?;
        Ok(word(&self.reply(asked)?, 8) == self.window)
    }

    /// Попросить скопированное в другой программе. Придёт оно в это свойство окна. `false` — отдавать нечего.
    pub fn ask(&mut self, selection: Id, target: Id, property: Id) -> io::Result<bool> {
        self.request(
            24,
            0,
            &[self.window, selection, target, property, self.time],
            &[],
        )?;
        self.out.flush()?;
        const SHORT: Duration = Duration::from_millis(700);
        let deadline = Instant::now() + SHORT;
        loop {
            match self
                .inbox
                .recv_timeout(deadline.saturating_duration_since(Instant::now()))
            {
                Ok(message) if message[0] & 0x7f == 31 => return Ok(word(&message, 20) != 0),
                Ok(message) => self.early.push_back(message),
                Err(RecvTimeoutError::Timeout) => return Ok(false),
                Err(RecvTimeoutError::Disconnected) => return Err(broken()),
            }
        }
    }

    /// Сказать программе, что скопированное лежит в её свойстве. Ноль вместо него — отдать не можем.
    pub fn answer(&mut self, request: &Request, property: Id) -> io::Result<()> {
        let Request {
            time,
            window,
            selection,
            target,
            ..
        } = *request;
        self.send(
            window,
            [31, time, window, selection, target, property, 0, 0],
        )
    }

    /// Послать событие окну: чужому — ответ, своему — нажатие при проверке.
    pub fn send(&mut self, window: Id, event: [u32; 8]) -> io::Result<()> {
        let words = [&[window, 0][..], &event].concat();
        self.request(25, 0, &words, &[])?;
        self.out.flush()
    }

    /// Просьба закрыть окно, какую шлёт рабочий стол.
    pub fn closing(&self) -> [u32; 8] {
        [
            33 | 32 << 8,
            self.window,
            self.protocols,
            self.delete,
            0,
            0,
            0,
            0,
        ]
    }

    /// Следующее событие. `None` — до этого времени ничего не случилось.
    pub fn event(&mut self, until: Instant) -> io::Result<Option<Event>> {
        self.out.flush()?;
        loop {
            let message = match self.early.pop_front() {
                Some(message) => message,
                None => match self
                    .inbox
                    .recv_timeout(until.saturating_duration_since(Instant::now()))
                {
                    Ok(message) => message,
                    Err(RecvTimeoutError::Timeout) => return Ok(None),
                    Err(RecvTimeoutError::Disconnected) => return Err(broken()),
                },
            };
            if let Some(event) = self.read(&message) {
                return Ok(Some(event));
            }
        }
    }

    fn read(&mut self, message: &[u8]) -> Option<Event> {
        let kind = message[0] & 0x7f;
        if matches!(kind, 2..=5) {
            self.time = word(message, 4);
        }
        Some(match kind {
            // Ошибка в кадре — тоже ответ: следующий кадр ждать её не должен.
            0 | 1 if self.drawing == Some(half(message, 2)) => {
                self.drawing = None;
                Event::Drawn
            }
            2 | 3 => Event::Key {
                code: message[1],
                state: half(message, 28),
                down: kind == 2,
            },
            4 | 5 => Event::Button {
                button: message[1],
                at: point(message, 24),
                down: kind == 4,
            },
            6 => Event::Motion {
                at: point(message, 24),
                state: half(message, 28),
            },
            // Пока держат чужое сочетание клавиш, фокус мигает, и под мышью — тоже: это не уход из окна.
            9 | 10 if matches!(message[8], 0 | 3) && message[1] != 5 => Event::Focus(kind == 9),
            // Открылось сразу несколько кусков: ждём последний, рисуем всё равно целиком.
            12 if half(message, 16) == 0 => Event::Exposed,
            22 => {
                let (wide, tall) = point(message, 20);
                Event::Resize(wide, tall)
            }
            29 => Event::Lost,
            30 => Event::Asked(Request {
                time: word(message, 4),
                window: word(message, 12),
                selection: word(message, 16),
                target: word(message, 20),
                property: word(message, 24),
            }),
            33 if word(message, 8) == self.protocols && word(message, 12) == self.delete => {
                Event::Close
            }
            34 if message[4] != 2 => Event::Layout,
            _ => return None,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_display_name_is_split_like_x11_does() {
        assert_eq!(place(":0"), Some(("", 0)));
        assert_eq!(place(":12.1"), Some(("", 12)));
        assert_eq!(place("unix:3"), Some(("", 3)));
        assert_eq!(place("den:10.0"), Some(("den", 10)));
        assert_eq!(place(""), None);
        assert_eq!(place("wayland-0"), None);
    }

    /// Запись файла `.Xauthority`: чья она, номер экрана, вид пропуска и он сам.
    fn entry(family: u16, address: &str, number: &str, name: &str, data: &[u8]) -> Vec<u8> {
        let mut bytes = family.to_be_bytes().to_vec();
        for field in [address.as_bytes(), number.as_bytes(), name.as_bytes(), data] {
            bytes.extend((field.len() as u16).to_be_bytes());
            bytes.extend(field);
        }
        bytes
    }

    #[test]
    fn the_pass_is_taken_for_this_computer_and_screen() {
        const COOKIE: &str = "MIT-MAGIC-COOKIE-1";
        let file = [
            entry(256, "den", "1", COOKIE, b"other screen"),
            entry(256, "old", "0", COOKIE, b"old name"),
            entry(256, "den", "0", "XDM-AUTHORIZATION-1", b"other kind"),
            entry(256, "den", "0", COOKIE, b"ours"),
        ]
        .concat();
        assert_eq!(pass(&file, "den", 0).unwrap(), b"ours");
        // Компьютер переименовали: годится и прежний пропуск к этому экрану.
        assert_eq!(pass(&file, "new", 0).unwrap(), b"old name");
        assert_eq!(pass(&file, "den", 2), None);
        let wild = entry(0xffff, "", "", COOKIE, b"any");
        assert_eq!(pass(&wild, "den", 7).unwrap(), b"any");
        assert_eq!(pass(&file[..20], "den", 0), None, "файл оборван");
    }

    #[test]
    fn numbers_are_packed_in_pairs() {
        assert_eq!(pair(1, 2), 0x0002_0001);
        assert_eq!(pair(-1, 0), 0x0000_ffff);
        let message = pair(-5, 640).to_le_bytes();
        assert_eq!(point(&message, 0), (-5, 640));
    }

    #[test]
    fn a_refusal_is_told_in_its_own_words() {
        struct Shut(Vec<u8>);
        impl Read for Shut {
            fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
                let count = out.len().min(self.0.len());
                out[..count].copy_from_slice(&self.0[..count]);
                self.0.drain(..count);
                Ok(count)
            }
        }
        impl Write for Shut {
            fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
                assert_eq!(&bytes[..4], [b'l', 0, 11, 0]);
                assert_eq!(bytes.len() % 4, 0);
                Ok(bytes.len())
            }
            fn flush(&mut self) -> io::Result<()> {
                Ok(())
            }
        }
        let mut answer = vec![0, 12, 11, 0, 0, 0, 4, 0];
        answer.extend(b"No protocol\n\0\0\0\0");
        let error = greet(&mut Shut(answer), Some(vec![7; 5])).unwrap_err();
        assert_eq!(error.to_string(), "Экран не пустил игру. No protocol");
    }
}
