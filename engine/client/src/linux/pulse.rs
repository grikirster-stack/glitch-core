//! Динамики Linux по протоколу PulseAudio. Его понимает и PipeWire, так что звук есть на любом нынешнем рабочем столе.
//! Нет ни того, ни другого — играет `aplay`, он пишет прямо в ALSA.
//!
//! Числа в протоколе — старшим байтом вперёд, перед каждым стоит буква: что это такое.
use mur_episode::audio::{Speaker, BLOCK, RATE};
use std::{
    env,
    ffi::c_int,
    fs,
    io::{self, Read, Write},
    os::{fd::AsRawFd, unix::net::UnixStream},
    path::PathBuf,
    process::{Command, Stdio},
    sync::mpsc::{channel, Receiver, RecvTimeoutError},
    thread,
    time::Duration,
};

extern "C" {
    fn fcntl(file: c_int, command: c_int, ...) -> c_int;
}

/// Порций в очереди: 70 мс. Две из них сервер держит на дорогу, остальное делит с динамиками пополам.
/// Меньше — слышны щелчки, больше — звук отстаёт от картинки.
const QUEUE: u32 = 6;
/// Байт в порции.
const SIZE: u32 = BLOCK as u32 * 2;

/// Версия протокола: с неё у звука есть название и просьба о короткой очереди. Новее нам ничего не нужно.
const VERSION: u32 = 13;
/// Команды.
const REFUSED: u32 = 0;
const REPLY: u32 = 2;
const PLAYBACK: u32 = 3;
const AUTH: u32 = 8;
const NAME: u32 = 9;
const REQUEST: u32 = 61;
const KILLED: u32 = 64;
/// «Не знаю» и «выбери сам».
const NONE: u32 = u32::MAX;

/// Играть в своём потоке, пока игра открыта. Динамиков может ещё не быть — ждём их.
pub fn start(mut speaker: Speaker) {
    thread::spawn(move || {
        while speaker.obey() {
            if play(&mut speaker).is_err() {
                let _ = play_plain(&mut speaker);
            }
            thread::sleep(Duration::from_millis(500));
        }
    });
}

/// Просьба, которую собираем по словам.
struct Order(Vec<u8>);

impl Order {
    fn new(command: u32, number: u32) -> Self {
        Self(Vec::new()).number(command).number(number)
    }

    fn put(mut self, mark: u8, bytes: &[u8]) -> Self {
        self.0.push(mark);
        self.0.extend_from_slice(bytes);
        self
    }

    fn number(self, value: u32) -> Self {
        self.put(b'L', &value.to_be_bytes())
    }

    fn flag(self, on: bool) -> Self {
        self.put(if on { b'1' } else { b'0' }, &[])
    }

    fn word(self, word: &str) -> Self {
        self.put(b't', word.as_bytes()).end()
    }

    fn end(mut self) -> Self {
        self.0.push(0);
        self
    }

    fn bytes(self, bytes: &[u8]) -> Self {
        self.put(b'x', &(bytes.len() as u32).to_be_bytes())
            .raw(bytes)
    }

    fn raw(mut self, bytes: &[u8]) -> Self {
        self.0.extend_from_slice(bytes);
        self
    }

    /// Свойства: имя и слова парами, в конце пустое место.
    fn about(self, pairs: &[(&str, &str)]) -> Self {
        let order = pairs
            .iter()
            .fold(self.put(b'P', &[]), |order, (name, words)| {
                let words = [words.as_bytes(), &[0]].concat();
                order.word(name).number(words.len() as u32).bytes(&words)
            });
        order.put(b'N', &[])
    }

    fn send(&self, stream: &mut impl Write) -> io::Result<()> {
        send(stream, NONE, &self.0)
    }
}

/// Пакет: длина, канал, место и пометки, потом сами байты.
fn send(stream: &mut impl Write, channel: u32, bytes: &[u8]) -> io::Result<()> {
    let head = [bytes.len() as u32, channel, 0, 0, 0]
        .map(u32::to_be_bytes)
        .concat();
    stream.write_all(&[&head[..], bytes].concat())
}

/// Следующий пакет: канал и байты.
fn receive(stream: &mut impl Read) -> io::Result<(u32, Vec<u8>)> {
    let mut head = [0; 20];
    stream.read_exact(&mut head)?;
    let word = |at: usize| u32::from_be_bytes([head[at], head[at + 1], head[at + 2], head[at + 3]]);
    const LONGEST: u32 = 1 << 20;
    if word(0) > LONGEST {
        return Err(io::Error::other("Сервер звука прислал не то"));
    }
    let mut bytes = vec![0; word(0) as usize];
    stream.read_exact(&mut bytes)?;
    Ok((word(4), bytes))
}

/// Числа в начале пакета, пока они идут подряд.
fn numbers(bytes: &[u8]) -> Vec<u32> {
    let numbers = bytes.chunks_exact(5).map_while(|part| match part {
        [b'L', value @ ..] => value.first_chunk().map(|four| u32::from_be_bytes(*four)),
        _ => None,
    });
    numbers.collect()
}

/// Ответ на просьбу с этим номером. То, что пришло между делом, пропускаем.
fn reply(stream: &mut impl Read, number: u32) -> io::Result<Vec<u32>> {
    loop {
        let (channel, bytes) = receive(stream)?;
        if channel != NONE {
            continue;
        }
        match numbers(&bytes)[..] {
            [REPLY, to, ref rest @ ..] if to == number => return Ok(rest.to_vec()),
            [REFUSED, to, ..] if to == number => {
                return Err(io::Error::other("Сервер звука отказал"));
            }
            _ => {}
        }
    }
}

/// Где может ждать сервер звука: сначала там, куда показывает рабочий стол.
fn places() -> Vec<PathBuf> {
    let named = env::var("PULSE_SERVER").unwrap_or_default();
    let named = named.split_whitespace().filter_map(|place| {
        // Перед адресом бывает имя компьютера в фигурных скобках.
        let place = place.rsplit_once('}').map_or(place, |(_, place)| place);
        place.strip_prefix("unix:").map(PathBuf::from)
    });
    let folder = |name: &str| env::var_os(name).map(PathBuf::from);
    let usual = [
        folder("PULSE_RUNTIME_PATH").map(|path| path.join("native")),
        folder("XDG_RUNTIME_DIR").map(|path| path.join("pulse/native")),
    ];
    named.chain(usual.into_iter().flatten()).collect()
}

/// Пропуск к серверу звука. Свой сервер на этом компьютере чаще всего пускает и без него.
fn cookie() -> Vec<u8> {
    let folder = |name: &str| env::var_os(name).map(PathBuf::from);
    let home = folder("HOME").unwrap_or_default();
    let settings = folder("XDG_CONFIG_HOME").unwrap_or_else(|| home.join(".config"));
    let places = [
        folder("PULSE_COOKIE").unwrap_or_default(),
        settings.join("pulse/cookie"),
        home.join(".pulse-cookie"),
    ];
    let mut cookie = places
        .iter()
        .find_map(|path| fs::read(path).ok())
        .unwrap_or_default();
    cookie.resize(256, 0);
    cookie
}

/// Открыть звук: канал и сколько байт сервер просит сразу.
fn open(stream: &mut (impl Read + Write)) -> io::Result<(u32, u32)> {
    let about = [
        ("application.name", "Мур-Глитч"),
        ("application.icon_name", "applications-games"),
        ("media.role", "game"),
        ("media.name", "Мур-Глитч"),
    ];
    Order::new(AUTH, 0)
        .number(VERSION)
        .bytes(&cookie())
        .send(stream)?;
    reply(stream, 0)?;
    Order::new(NAME, 1).about(&about).send(stream)?;
    reply(stream, 1)?;
    const S16_LE: u8 = 3;
    const LEFT: u8 = 1;
    const RIGHT: u8 = 2;
    const FULL: u32 = 0x1_0000;
    let sample = [&[S16_LE, 2], &RATE.to_be_bytes()[..]].concat();
    let volume = [&[2], &FULL.to_be_bytes()[..], &FULL.to_be_bytes()].concat();
    let mut order = Order::new(PLAYBACK, 2)
        .put(b'a', &sample)
        .put(b'm', &[2, LEFT, RIGHT])
        // Динамики — какие выбраны в системе.
        .number(NONE)
        .put(b'N', &[])
        .number(NONE)
        .flag(false)
        // Сколько держать в очереди, с чего начать и какими порциями просить.
        .number(SIZE * QUEUE)
        .number(SIZE * QUEUE)
        .number(SIZE)
        .number(0)
        .put(b'v', &volume);
    // Семь просьб не трогать звук: ни одна не нужна. Дальше — «без звука» и «укороти очередь».
    for on in [false, false, false, false, false, false, false, false, true] {
        order = order.flag(on);
    }
    order.about(&about).send(stream)?;
    match reply(stream, 2)?[..] {
        [channel, _, wanted, ..] => Ok((channel, wanted)),
        _ => Err(io::Error::other("Сервер звука ответил не то")),
    }
}

/// Слушает сервер и передаёт, сколько байт он просит. Звук закрыли — замолкает.
fn listen(mut stream: UnixStream) -> Receiver<u32> {
    let (post, wanted) = channel();
    thread::spawn(move || {
        while let Ok((_, bytes)) = receive(&mut stream) {
            let sent = match numbers(&bytes)[..] {
                [REQUEST, _, _, count, ..] => post.send(count).is_ok(),
                [REFUSED | KILLED, ..] => false,
                _ => true,
            };
            if !sent {
                return;
            }
        }
    });
    wanted
}

/// Играет, пока сервер звука на месте и игра открыта.
fn play(speaker: &mut Speaker) -> io::Result<()> {
    let mut streams = places()
        .into_iter()
        .filter_map(|path| UnixStream::connect(path).ok());
    let mut stream = streams.next().ok_or(io::ErrorKind::NotFound)?;
    let (channel, mut wanted) = open(&mut stream)?;
    let requests = listen(stream.try_clone()?);
    let mut block = [0; BLOCK];
    loop {
        while wanted >= SIZE {
            if !speaker.fill(&mut block) {
                return Ok(());
            }
            let bytes: Vec<u8> = block
                .iter()
                .flat_map(|sample| sample.to_le_bytes())
                .collect();
            send(&mut stream, channel, &bytes)?;
            wanted -= SIZE;
        }
        match requests.recv_timeout(Duration::from_millis(500)) {
            Ok(more) => wanted += more,
            // Динамики уснули: заявки всё равно разбираем, чтобы старые не прозвучали потом разом.
            Err(RecvTimeoutError::Timeout) if speaker.obey() => {}
            Err(_) => return Ok(()),
        }
    }
}

/// Играет через `aplay`: он ждёт, пока освободится место, и мы вместе с ним.
fn play_plain(speaker: &mut Speaker) -> io::Result<()> {
    let mut player = Command::new("aplay")
        .args([
            "-q",
            "-t",
            "raw",
            "-f",
            "S16_LE",
            "-c",
            "2",
            "-r",
            &RATE.to_string(),
        ])
        .args(["--buffer-time=50000", "-"])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()?;
    let mut pipe = player.stdin.take().ok_or(io::ErrorKind::BrokenPipe)?;
    // Обычная труба вмещает треть секунды звука. Нам хватит самой короткой.
    const SET_PIPE_SIZE: c_int = 1031;
    unsafe { fcntl(pipe.as_raw_fd(), SET_PIPE_SIZE, 4096 as c_int) };
    let mut block = [0; BLOCK];
    while speaker.fill(&mut block) {
        let bytes: Vec<u8> = block
            .iter()
            .flat_map(|sample| sample.to_le_bytes())
            .collect();
        if pipe.write_all(&bytes).is_err() {
            break;
        }
    }
    drop(pipe);
    player.wait().map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_order_is_written_letter_by_letter() {
        let order = Order::new(NAME, 7).about(&[("media.role", "game")]);
        let expected = [
            &b"L\0\0\0\x09L\0\0\0\x07P"[..],
            b"tmedia.role\0",
            b"L\0\0\0\x05x\0\0\0\x05game\0",
            b"N",
        ]
        .concat();
        assert_eq!(order.0, expected);
        let mut packet = Vec::new();
        order.send(&mut packet).unwrap();
        assert_eq!(
            packet[..8],
            [0, 0, 0, expected.len() as u8, 255, 255, 255, 255]
        );
        assert_eq!(receive(&mut &packet[..]).unwrap(), (NONE, expected));
    }

    #[test]
    fn an_answer_is_found_among_other_news() {
        let packet = |numbers: &[u32]| {
            let order = numbers
                .iter()
                .fold(Order(Vec::new()), |order, number| order.number(*number));
            let mut bytes = Vec::new();
            order.flag(true).send(&mut bytes).unwrap();
            bytes
        };
        let news = [
            packet(&[REQUEST, NONE, 0, 96]),
            packet(&[REPLY, 2, 5, 9, 4096]),
        ]
        .concat();
        assert_eq!(reply(&mut &news[..], 2).unwrap(), [5, 9, 4096]);
        assert!(reply(&mut &packet(&[REFUSED, 2, 1])[..], 2).is_err());
        assert!(reply(&mut &news[..10], 2).is_err(), "связь оборвалась");
    }

    /// Настоящий сервер звука этого компьютера, если он есть. В CI его нет.
    #[test]
    #[ignore = "нужен PulseAudio или PipeWire"]
    fn a_real_server_asks_for_sound() {
        let mut stream = places()
            .into_iter()
            .find_map(|path| UnixStream::connect(path).ok())
            .expect("сервера звука нет");
        let (channel, wanted) = open(&mut stream).unwrap();
        assert!(channel != NONE && wanted >= SIZE, "{channel} {wanted}");
        let requests = listen(stream.try_clone().unwrap());
        send(&mut stream, channel, &vec![0; wanted as usize]).unwrap();
        let more = requests.recv_timeout(Duration::from_secs(3)).unwrap();
        assert!(more > 0);
    }
}
