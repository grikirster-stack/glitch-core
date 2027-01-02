//! Хозяин мира: собирает ходы и рассылает их.

use crate::{
    code::{Meal, Move, Past, Press},
    cushion::Cushion,
    door::Gate,
    invite::{self, Invite},
    kind, lot,
    packet::{About, Packet, Refusal},
    pipe::Pipe,
    porch::Porch,
    read,
    rebuff::{Rebuff, Rebuffs},
    report::Report,
    squeeze::squeeze,
    wire::{is_home, Post, Traffic, Wire},
    write, Next, BUILD, CHECK, SEATS, SECOND,
};
use mur_glitch_core::{
    chat::{is_name, Line, Words},
    terrain::Biome,
    world::{Arrival, Bulletin, Command, Crossing, GameWorld, Guest, Input, Turn},
};
use std::{
    collections::{BTreeMap, VecDeque},
    hash::{BuildHasher, RandomState},
    mem::take,
    net::{Ipv4Addr, SocketAddr},
};

/// Столько шагов тишины — и друг отпускает кнопки, а потом выходит из игры. Кто постучался и молчит, того ждём
/// меньше.
const HUSH: u32 = SECOND;
const LOST: u32 = 10 * SECOND;
const SHY: u32 = 5 * SECOND;
/// Столько стоят в дверях разом. Остальные постучатся ещё.
const DOORSTEP: usize = 32;
/// Столько гостей бывает с одного чужого адреса: все места он не займёт.
const CROWD: usize = 12;
/// Снимок мира стоит десятков миллисекунд, поэтому чаще, чем раз в столько ходов, их не делаем. Кто вошёл вместе,
/// получит один на всех.
const WORLDS: u64 = 10;
/// Пакетов за шаг и дел одного друга за ход. Остальные подождут следующего.
const POST: usize = 256;
const DEEDS: usize = 16;
/// На бегу лишний ввод снимаем раз в столько ходов.
const STUMBLE: u32 = 4;
/// Больше стольких дел в очереди не бывает у честной игры.
const QUEUE: usize = 1024;
/// Ключ отпечатка тайны. Он открыт: прячет тайну сам хэш, а в файле сервера лежит отпечаток, не тайна.
const LOCK: [u64; 2] = [0x6d75_722d_6c6f_636b, 0x6b6f_7469_6b2d_6b65];

fn print(secret: u64) -> u64 {
    crate::sip(LOCK, &secret.to_le_bytes())
}

/// Жалоб от одного гостя за шаг, и столько на гостя ждут сервер.
const REPORTS: usize = 4;
/// Длиннее этого друг ничего не присылает. Самое длинное — расписки из его кошелька.
const LONGEST: usize = 1 << 18;
/// Ник не длиннее (`Net.NICK_MAX`).
const NICK: usize = 16;
/// Букв в названии постройки, о которой мир рассказывает за дверью.
pub(crate) const THING: usize = 32;
/// Столько неверных ключей — и мир глохнет. Раз в секунду он забывает по одному, поэтому перебирать все ключи
/// пришлось бы полтора суток.
const MISSES: u32 = 20;

/// Где друг сейчас.
#[derive(Clone, Copy, PartialEq)]
enum Stage {
    /// Постучался, но ещё не представился.
    Knocking,
    /// Представился и ждёт в дверях, пока сервер его впустит.
    Calling,
    /// С этим ходом входит: ему нужен мир.
    Entering,
    Playing,
}

struct Friend {
    session: u32,
    at: SocketAddr,
    pipe: Pipe,
    stage: Stage,
    uid: i64,
    nick: String,
    /// Ввод, который ещё не попал в ход, и последний из попавших.
    waiting: VecDeque<Press>,
    last: Press,
    /// Сколько ходов подряд ввода не было, и котик делал то же, что раньше.
    owed: usize,
    /// Сколько присланного потом ушло в счёт этих ходов и что в нём нажимали лапы.
    made_up: u64,
    taps: Press,
    /// Последний из присланных: следующий описывает перемены.
    heard: Press,
    cushion: Cushion,
    deeds: VecDeque<Command>,
    /// Шагов без его пакетов.
    silence: u32,
    /// До этого хода его мир больше не чиним: чаще, чем миры сверяются, разойтись нельзя.
    mended: u64,
    /// В каком он мире.
    table: usize,
    /// Сколько раз ему послали [мир, где всё заново](kind::LAND), а он ещё не ответил, что видит его.
    moves: u32,
}

impl Friend {
    fn new(session: u32, at: SocketAddr) -> Self {
        Self {
            session,
            at,
            pipe: Pipe::default(),
            stage: Stage::Knocking,
            uid: 0,
            nick: String::new(),
            waiting: VecDeque::new(),
            last: Press::default(),
            owed: 0,
            made_up: 0,
            taps: Press::default(),
            heard: Press::default(),
            cushion: Cushion::default(),
            deeds: VecDeque::new(),
            silence: 0,
            mended: 0,
            table: 0,
            moves: 0,
        }
    }

    /// С ближайшим ходом он получит мир, где для него всё начинается заново. Что он нажал в прежнем, уже не считается.
    fn start_over(&mut self) {
        self.stage = Stage::Entering;
        self.moves += 1;
        (self.last, self.cushion) = Default::default();
        (self.owed, self.made_up, self.taps) = Default::default();
        self.waiting.clear();
        self.deeds.clear();
    }

    /// Вошёл ли он.
    fn is_seated(&self) -> bool {
        matches!(self.stage, Stage::Entering | Stage::Playing)
    }

    /// Ввод на этот ход и что на него ушло. Опоздал — котик делает то же, что делал, а лапы берут и то, что уже пришло.
    fn act(&mut self) -> (Input, Meal) {
        /// Больше в запасе не держим: это он прислал разом после заминки. Лишнее уходит за десяток-другой ходов.
        const PILE: usize = 8;
        if self.silence > HUSH {
            (self.last, self.owed) = Default::default();
        }
        self.make_up();
        let Some(next) = self.waiting.pop_front() else {
            self.cushion.starve();
            self.owed += 1;
            let meal = Meal {
                eaten: take(&mut self.made_up),
                is_late: true,
            };
            return (self.last.with(take(&mut self.taps)).into(), meal);
        };
        let mut press = next.with(take(&mut self.taps));
        self.last = next;
        let left = self.waiting.len();
        let extra = match left {
            PILE.. => (left - 2).div_ceil(8),
            // Стоит — лишнее снимаем сразу, этого не видно. Бежит — понемногу, иначе он споткнётся.
            _ if next.keys() == 0 => self.cushion.spare(left, 0),
            _ => self.cushion.spare(left, STUMBLE),
        };
        for next in self.waiting.drain(..extra) {
            self.last = next;
            press = next.with(press);
        }
        let meal = Meal {
            eaten: take(&mut self.made_up) + 1 + extra as u64,
            is_late: false,
        };
        (press.into(), meal)
    }

    /// Пока ввода не было, котик делал то же, что раньше. Такой же ввод, который пришёл следом, уже сыгран: второй раз
    /// он только сдвинул бы котика. Гость считает так же ([`Visit::make_up`](crate::Visit)).
    fn make_up(&mut self) {
        while self.owed > 0 {
            match self.waiting.front() {
                Some(next) if next.keys() == self.last.keys() => {
                    self.taps = next.with(self.taps).paws();
                    self.last = *next;
                    self.waiting.pop_front();
                    self.owed -= 1;
                    self.made_up += 1;
                }
                Some(_) => self.owed = 0,
                None => break,
            }
        }
    }

    /// Разобрать, что он прислал. `None` — такого игра прислать не могла.
    fn hear(&mut self, checks: &VecDeque<(u64, u64)>) -> Option<Heard> {
        let mut news = Heard::default();
        for (kind, body) in self.pipe.heard(LONGEST)? {
            match kind {
                kind::HELLO if self.stage == Stage::Knocking => news.hello = Some(read(&body)?),
                kind::SETTLED if self.moves > 0 => self.moves -= 1,
                _ if self.stage != Stage::Playing && self.moves == 0 => return None,
                kind::INPUT if self.waiting.len() < QUEUE => {
                    let (&changed, mut body) = body.split_first().unwrap_or((&0, &[]));
                    self.heard = Press::read_after(self.heard, changed, &mut body)?;
                    // Пока нового мира он не видит, его кнопки и дела — о прежнем.
                    if self.moves == 0 {
                        self.waiting.push_back(self.heard);
                    }
                }
                // Когда он это говорил, новый мир был уже в пути.
                kind::LOST if self.moves > 0 => {}
                kind::LOST => self.start_over(),
                kind::DEED | kind::DIGEST if self.moves > 0 => {}
                kind::DEED if self.deeds.len() < QUEUE => self.deeds.push_back(read(&body)?),
                kind::DIGEST => {
                    let (turn, digest) = read::<(u64, u64)>(&body)?;
                    news.is_astray |= checks.iter().any(|&(at, own)| at == turn && own != digest);
                }
                // Жалоб за раз немного. Лишние не слушаем, но и не гоним: ребёнок мог нажать несколько раз.
                kind::REPORT => {
                    let report = read(&body)?;
                    if news.reports.len() < REPORTS {
                        news.reports.push(report);
                    }
                }
                _ => return None,
            }
        }
        Some(news)
    }
}

/// Гость, который представился, но ещё стоит в дверях.
pub struct Caller {
    session: u32,
    guest: Guest,
    secret: u64,
}

impl Caller {
    /// Номер его профиля.
    pub fn uid(&self) -> i64 {
        self.guest.uid
    }
}

#[derive(Default)]
struct Heard {
    /// Кто он и тайна его профиля.
    hello: Option<(Guest, u64)>,
    /// Его мир разошёлся с этим.
    is_astray: bool,
    reports: Vec<Report>,
}

/// Замки котиков: номер профиля → отпечаток тайны того, кто первым пришёл с этим номером. Номер видят все, а тайну
/// знает только его профиль, поэтому чужой номер не откроет чужого котика.
#[derive(Clone, Debug, PartialEq)]
pub struct Locks {
    /// Какой это мир. Профиль говорит каждому миру свою тайну, и хозяин одного не откроет ею котика в другом.
    pub realm: u64,
    pub prints: BTreeMap<i64, u64>,
}

impl Default for Locks {
    /// Новый мир, где замков ещё нет.
    fn default() -> Self {
        Self {
            realm: RandomState::new().hash_one(()),
            prints: BTreeMap::new(),
        }
    }
}

/// Мир за дверью: кто в нём сидит и какие ходы он сыграл. Почти всегда он один, а у вселенной свой у каждого края.
#[derive(Default)]
struct Table {
    /// Номера профилей по местам. Хозяин мира на нулевом, а на сервере все места у гостей.
    seats: Vec<i64>,
    crossings: Vec<Crossing>,
    past: Past,
    /// Сколько ходов сыграно.
    turn: u64,
    ready: Option<Turn>,
    /// Числа этого мира на последних сверках.
    checks: VecDeque<(u64, u64)>,
    /// Кому послать мир заново.
    astray: Vec<u32>,
    /// Следующий снимок мира — не раньше этого хода.
    fresh: u64,
}

pub struct Host {
    post: Post,
    about: About,
    porch: Porch,
    /// Мир на сервере: пускает всех, а хозяина в нём нет.
    is_public: bool,
    /// Сервер слышит и тех, кто пришёл из интернета: так решил его владелец.
    is_worldwide: bool,
    /// Сколько котиков помещается.
    room: usize,
    /// С этим ключом пускаем и чужих. У каждого открытого мира он свой.
    key: u32,
    misses: u32,
    /// Дверь в интернет открыта на этом роутере.
    router: Option<Ipv4Addr>,
    friends: Vec<Friend>,
    tables: Vec<Table>,
    /// В каком мире ждёт котик, по номеру профиля. Кого тут нет, тот входит в `lobby`.
    homes: BTreeMap<i64, usize>,
    lobby: usize,
    repairs: u32,
    /// Видно ли в этом мире, что котики вышили в Ателье.
    shows_drawings: bool,
    /// Жалобы гостей сервера: кто и что прислал. Дома жаловаться некому — взрослый рядом.
    reports: Vec<(i64, Report)>,
    /// Свой текст гостей идёт не в ход, а сюда: что из него услышат, решит сервер.
    keeps_text: bool,
    lines: Vec<(i64, Line)>,
    /// Кого владелец сервера не пускает, по номеру профиля. Решает человек, а не игра.
    barred: Box<dyn Fn(i64) -> bool + Send>,
    /// Впускает гостей сервер, и вот кто его ждёт.
    holds_door: bool,
    callers: Vec<Caller>,
    /// Кому отказали и почему: пакет с отказом мог потеряться, и тогда на следующий отвечаем тем же.
    refused: VecDeque<(u32, Refusal)>,
    /// Кто стучался, а в мир не попал.
    rebuffs: Rebuffs,
    locks: Locks,
    /// Замков прибавилось: серверу пора их записать.
    is_relocked: bool,
    /// Стучалась игра с другой версией: её или этот мир пора обновить.
    is_misfit: bool,
}

impl Host {
    /// Открыть мир на этом проводе. `title` — его название, `host` — ник хозяина. Сам мир перед этим
    /// открывают друзьям: `GameWorld::open_to_friends`.
    pub fn new(wire: Box<dyn Wire>, title: &str, host: &str) -> Self {
        Self {
            post: Post::new(wire),
            about: About {
                id: lot(),
                title: title.into(),
                host: polite(host, &[]),
                biome: Biome::Meadow,
                day: 1,
                players: 1,
                seats: SEATS as u8,
                news: Bulletin::default(),
            },
            porch: Porch::new(),
            is_public: false,
            is_worldwide: false,
            room: SEATS,
            key: invite::key(lot()),
            misses: 0,
            router: None,
            friends: Vec::new(),
            tables: vec![Table {
                seats: vec![0],
                past: Past::alone(),
                ..Table::default()
            }],
            homes: BTreeMap::new(),
            lobby: 0,
            repairs: 0,
            shows_drawings: true,
            reports: Vec::new(),
            keeps_text: false,
            lines: Vec::new(),
            barred: Box::new(|_| false),
            holds_door: false,
            callers: Vec::new(),
            refused: VecDeque::new(),
            rebuffs: Rebuffs::default(),
            locks: Locks::default(),
            is_relocked: false,
            is_misfit: false,
        }
    }

    /// Мир на сервере: `room` мест, пускаем всех. Сам мир перед этим открывают гостям:
    /// `GameWorld::open_to_guests`.
    pub fn serve(wire: Box<dyn Wire>, title: &str, room: usize) -> Self {
        let mut host = Self::new(wire, title, "");
        host.about.host.clear();
        host.is_public = true;
        host.room = room.clamp(1, crate::SERVER_SEATS);
        (host.about.players, host.about.seats) = (0, host.room as u8);
        host.tables = vec![Table::default()];
        host
    }

    /// Впускать не только из своей сети, но и из интернета. Спросить об этом надо владельца сервера: играть придут
    /// незнакомые (ADR-014).
    pub fn open_worldwide(&mut self) {
        self.is_worldwide = self.is_public;
    }

    /// Ещё один мир за этой же дверью. В ответе — его номер, а у первого мира он нулевой.
    pub fn add_world(&mut self) -> usize {
        let number = self.tables.len();
        // Ходы у мира свои. Считаем их не с нуля, чтобы сверки миров не пришлись на один шаг: каждая стоит миллисекунды.
        let turn = CHECK * number as u64 / Biome::ALL.len() as u64;
        self.tables.push(Table {
            turn,
            ..Table::default()
        });
        number
    }

    /// В этом мире ждёт котик с этим номером профиля: постучится — войдёт туда.
    pub fn settle(&mut self, uid: i64, world: usize) {
        self.homes.insert(uid, world);
    }

    /// Новички входят в этот мир, а не в первый.
    pub fn set_lobby(&mut self, world: usize) {
        self.lobby = world;
    }

    /// Перевести гостя в другой мир за этой же дверью. Стучаться заново ему не надо: в прежнем мире его место
    /// освободится, а новый он получит с ближайшим ходом. `crossing` — с чем он туда приходит.
    pub fn usher(&mut self, uid: i64, to: usize, crossing: Crossing) {
        self.settle(uid, to);
        let mut friends = self.friends.iter_mut();
        let Some(friend) = friends.find(|friend| uid != 0 && friend.uid == uid) else {
            return;
        };
        let old = &mut self.tables[friend.table];
        old.seats.retain(|&seat| seat != uid);
        old.crossings.push(Crossing::Part(uid));
        let new = &mut self.tables[to];
        new.seats.push(uid);
        new.crossings.push(crossing);
        friend.table = to;
        friend.start_over();
    }

    /// Мир под этим номером сломался, и его подняли заново. `seats` — кто в нём есть, номера профилей по местам: каждый получит его
    /// с этим ходом. Кого в нём не оказалось, тому стучаться снова.
    pub fn mend(&mut self, number: usize, seats: &[i64]) {
        let table = &self.tables[number];
        // Кто входит со следующим ходом, того в мире и не могло быть.
        let coming = table
            .crossings
            .iter()
            .filter_map(|crossing| match crossing {
                Crossing::Join(guest) => Some(guest.uid),
                Crossing::Land(traveler) => Some(traveler.uid),
                _ => None,
            });
        let seats: Vec<i64> = seats.iter().copied().chain(coming).collect();
        for i in (0..self.friends.len()).rev() {
            let friend = &self.friends[i];
            if friend.table == number && friend.is_seated() && !seats.contains(&friend.uid) {
                let Friend { session, at, .. } = *friend;
                self.post.send(at, &Packet::Bye { session });
                self.dismiss(i);
            }
        }
        // Прежний мир сломался и у них: ход у всех один. Поэтому и начинают все заново.
        let friends = self.friends.iter_mut();
        let here = |friend: &&mut Friend| friend.table == number && friend.stage == Stage::Playing;
        friends.filter(here).for_each(Friend::start_over);
        let table = &mut self.tables[number];
        table.seats = seats;
        (table.ready, table.fresh) = (None, 0);
        table.astray.clear();
        table.checks.clear();
    }

    /// Рисунков в этом мире не будет ни на ком: гости входят без вышивки.
    pub fn hide_drawings(&mut self) {
        self.shows_drawings = false;
    }

    /// На сервере никого, и никто не входит: мир стоит, а ходов нет.
    pub fn is_asleep(&self) -> bool {
        (0..self.tables.len()).all(|world| self.is_idle(world))
    }

    /// То же об одном из миров.
    pub fn is_idle(&self, world: usize) -> bool {
        let table = &self.tables[world];
        self.is_public && table.seats.is_empty() && table.crossings.is_empty()
    }

    /// Сколько котиков помещается.
    pub fn room(&self) -> usize {
        self.room
    }

    /// Ники тех, кто играет в гостях.
    pub fn guests(&self) -> impl Iterator<Item = &str> {
        let friends = self.friends.iter();
        let seated = friends.filter(|friend| friend.is_seated());
        seated.map(|friend| friend.nick.as_str())
    }

    /// Сказать всем, кто играет.
    pub fn announce(&mut self, words: &str) {
        for world in 0..self.tables.len() {
            // Мир без котиков от этих слов только проснулся бы.
            if !self.is_idle(world) {
                self.cross_in(world, Crossing::Notice(words.into()));
            }
        }
    }

    /// Стучалась ли с прошлого раза игра с другой версией.
    pub fn take_misfit(&mut self) -> bool {
        take(&mut self.is_misfit)
    }

    /// Кто с прошлого раза стучался, а в мир не попал: почему и сколько их.
    pub fn take_rebuffs(&mut self) -> BTreeMap<Rebuff, u32> {
        self.rebuffs.take()
    }

    /// Жалобы, пришедшие с прошлого раза: номер профиля того, кто жалуется, и сама жалоба.
    pub fn take_reports(&mut self) -> Vec<(i64, Report)> {
        core::mem::take(&mut self.reports)
    }

    /// Дальше свой текст гостей в ход не идёт: сервер берёт его в [`Host::take_lines`], решает, что услышат
    /// остальные, и говорит это событием [`Crossing::Say`]. Поэтому и переделанная игра чужого текста, каким его
    /// написали, не увидит. Готовые фразы идут как шли.
    pub fn keep_text(&mut self) {
        self.keeps_text = true;
    }

    /// Что гости написали с прошлого раза: номер профиля и строка.
    pub fn take_lines(&mut self) -> Vec<(i64, Line)> {
        take(&mut self.lines)
    }

    /// Владелец сервера решил, кому вход закрыт. Кто из них уже играет, того отключаем сразу, и он узнаёт
    /// почему. В ответе — их номера профилей и ники.
    pub fn bar(&mut self, barred: impl Fn(i64) -> bool + Send + 'static) -> Vec<(i64, String)> {
        self.barred = Box::new(barred);
        let mut gone = Vec::new();
        let mut i = 0;
        while i < self.friends.len() {
            let friend = &self.friends[i];
            if !self.is_public || friend.uid == 0 || !(self.barred)(friend.uid) {
                i += 1;
                continue;
            }
            let (session, at) = (friend.session, friend.at);
            gone.push((friend.uid, friend.nick.clone()));
            self.refuse(session, at, Refusal::Barred);
            self.dismiss(i);
        }
        gone
    }

    /// Дальше тех, кто представился, впускает сервер: берёт в [`Host::take_callers`], узнаёт, не прилетел ли гость
    /// котолётом от соседей, и зовёт [`Host::let_in`]. Сам гость сказать такого не может.
    pub fn hold_door(&mut self) {
        self.holds_door = true;
    }

    /// Кто представился с прошлого раза.
    pub fn take_callers(&mut self) -> Vec<Caller> {
        take(&mut self.callers)
    }

    /// Впустить того, кто ждёт в дверях, если он ещё там. `arrival` — откуда он прилетел.
    pub fn let_in(&mut self, caller: Caller, arrival: Option<Arrival>) {
        let is_he = |friend: &Friend| friend.session == caller.session && !friend.is_seated();
        if let Some(i) = self.friends.iter().position(is_he) {
            self.welcome(i, caller.guest, caller.secret, arrival);
        }
    }

    /// Событие сервера в ближайший ход: реплика, прошедшая цензора, слова одному котику. Пока все спят, ходов
    /// нет.
    pub fn cross(&mut self, crossing: Crossing) {
        self.cross_in(0, crossing);
    }

    /// То же в одном из миров.
    pub fn cross_in(&mut self, world: usize, crossing: Crossing) {
        if !self.is_idle(world) {
            self.tables[world].crossings.push(crossing);
        }
    }

    /// Больше никого не впускать: сервер вот-вот выключат.
    pub fn lock(&mut self) {
        self.room = 0;
        self.about.seats = 0;
    }

    /// Позвать через эту дверь друга из другого дома.
    pub fn invite(&mut self, gate: Gate) -> Invite {
        self.router = Some(gate.router);
        Invite {
            ip: *gate.at.ip(),
            port: gate.at.port(),
            key: self.key,
        }
    }

    /// Дома пускаем без ключа. А за адресом роутера может стоять весь интернет. На сервер можно всем.
    fn trusts(&self, from: SocketAddr) -> bool {
        self.is_public || is_home(from.ip()) && self.router.is_none_or(|router| from.ip() != router)
    }

    /// Подошёл ли ключ чужого.
    fn fits(&mut self, key: u32) -> bool {
        let fits = self.misses < MISSES && key == self.key;
        self.misses = (self.misses + u32::from(!fits)).min(MISSES);
        fits
    }

    /// Собрать ход и разослать его.
    pub fn step(&mut self, input: Input, deeds: Vec<Command>, unix: i64) {
        if self.tables[0].turn.is_multiple_of(SECOND.into()) {
            self.misses = self.misses.saturating_sub(1);
        }
        self.porch.step();
        self.listen();
        self.hear();
        let lost = |friend: &Friend| match friend.stage {
            Stage::Knocking => friend.silence > SHY,
            _ => friend.silence > LOST,
        };
        for i in (0..self.friends.len()).rev() {
            self.friends[i].silence += 1;
            if lost(&self.friends[i]) {
                // Кто уже играл, о том журнал скажет, что он вышел.
                if !self.friends[i].is_seated() {
                    let session = self.friends[i].session;
                    self.rebuffs.note(session, Rebuff::Vanished);
                }
                self.dismiss(i);
            }
        }
        // Дела хозяина — о его мире, а он первый.
        let mut deeds = deeds;
        for world in 0..self.tables.len() {
            if !self.is_idle(world) {
                self.gather(world, input, take(&mut deeds), unix);
            }
        }
        for friend in &mut self.friends {
            let (at, session) = (friend.at, friend.session);
            // Пока друг не представился, на пакет отвечаем пакетом: адрес мог быть и чужой.
            if friend.stage == Stage::Knocking && friend.silence > 1 {
                continue;
            }
            friend.pipe.step(|ack, from, bytes| {
                let packet = Packet::Data {
                    session,
                    ack,
                    from,
                    bytes,
                };
                self.post.send(at, &packet);
            });
        }
    }

    fn listen(&mut self) {
        for _ in 0..POST {
            let Some((from, bytes)) = self.post.receive() else {
                break;
            };
            let Some(packet) = Packet::unpack(&bytes) else {
                continue;
            };
            let known = |session| {
                let mut friends = self.friends.iter();
                friends.position(|friend| friend.session == session)
            };
            // Закрытый сервер — для своего устройства или доверенной домашней сети.
            if self.is_public && !self.is_worldwide && !is_home(from.ip()) {
                continue;
            }
            // Чужим без ключа не отвечаем вовсе: пусть не знают, что тут кто-то играет.
            let is_trusted = self.trusts(from);
            match packet {
                Packet::Ask { .. } if is_trusted => {
                    let here = Packet::Here {
                        build: BUILD,
                        about: Some(self.about.clone()),
                    };
                    // Чужому отвечаем не длиннее, чем он спросил.
                    if is_home(from.ip()) || here.pack().len() <= bytes.len() {
                        self.post.send(from, &here);
                    }
                }
                Packet::Knock {
                    session,
                    build,
                    key,
                    pass,
                } => {
                    let friend = known(session).map(|i| &self.friends[i]);
                    let is_new = friend.is_none();
                    if friend.is_some_and(|friend| {
                        friend.stage != Stage::Knocking || self.is_public && friend.at != from
                    }) || is_new && !is_trusted && !self.fits(key)
                    {
                        continue;
                    }
                    let count = |fits: &dyn Fn(&Friend) -> bool| {
                        self.friends.iter().filter(|friend| fits(friend)).count()
                    };
                    let shy = count(&|friend| !friend.is_seated());
                    let crowd = count(&|friend| friend.at.ip() == from.ip());
                    let is_crowded = !is_home(from.ip()) && crowd >= CROWD;
                    let answer = match () {
                        () if build != BUILD => Err(Refusal::Build),
                        () if is_new && (is_crowded || self.seated() >= self.room) => {
                            Err(Refusal::Full)
                        }
                        () => Ok(()),
                    };
                    if let Err(why) = answer {
                        self.is_misfit |= why == Refusal::Build;
                        self.rebuffs.note(session, Rebuff::Refused(why));
                        self.post.send(from, &Packet::No { session, why });
                        continue;
                    }
                    if is_new {
                        // Пока он не вернул пропуск, мы его не помним: адрес мог быть и чужой.
                        if !self.porch.fits(pass, from, session) {
                            let pass = self.porch.pass(from, session);
                            let realm = self.locks.realm;
                            let pass = Packet::Pass {
                                session,
                                pass,
                                realm,
                            };
                            self.post.send(from, &pass);
                            continue;
                        }
                        if shy >= DOORSTEP || !self.porch.lets_in(from.ip()) {
                            self.rebuffs.note(session, Rebuff::Crowd);
                            continue;
                        }
                        self.friends.push(Friend::new(session, from));
                    }
                    // «Слышу, заходи». Если этот пакет потеряется, он постучится ещё раз.
                    let heard = Packet::Data {
                        session,
                        ack: 0,
                        from: 0,
                        bytes: &[],
                    };
                    self.post.send(from, &heard);
                }
                Packet::Data {
                    session,
                    ack,
                    from: place,
                    bytes,
                } => {
                    let Some(i) = known(session) else {
                        if is_trusted {
                            let mut refused = self.refused.iter();
                            let why = refused.find(|&&(refused, _)| refused == session);
                            let why = why.map_or(Refusal::Gone, |&(_, why)| why);
                            self.post.send(from, &Packet::No { session, why });
                        }
                        continue;
                    };
                    let friend = &mut self.friends[i];
                    if self.is_public && friend.at != from {
                        continue;
                    }
                    // В игре по приглашению телефон мог перейти на другую сеть.
                    (friend.at, friend.silence) = (from, 0);
                    friend.pipe.accept(ack, place, bytes);
                }
                Packet::Bye { session } => {
                    if let Some(i) =
                        known(session).filter(|&i| !self.is_public || self.friends[i].at == from)
                    {
                        self.dismiss(i);
                    }
                }
                _ => {}
            }
        }
    }

    /// Сколько мест занято, вместе с хозяином.
    fn seated(&self) -> usize {
        let friends = self.friends.iter();
        let friends = friends.filter(|friend| friend.is_seated());
        friends.count() + usize::from(!self.is_public)
    }

    fn hear(&mut self) {
        let mut hellos = Vec::new();
        for i in (0..self.friends.len()).rev() {
            let friend = &mut self.friends[i];
            let table = &mut self.tables[friend.table];
            let Some(news) = friend.hear(&table.checks) else {
                self.rebuffs.note(friend.session, Rebuff::Garbled);
                self.dismiss(i);
                continue;
            };
            if news.is_astray && table.turn >= friend.mended {
                friend.mended = table.turn + CHECK / 2;
                table.astray.push(friend.session);
                self.repairs += 1;
            }
            if self.is_public {
                let uid = friend.uid;
                self.reports
                    .extend(news.reports.into_iter().map(|report| (uid, report)));
                let extra = self
                    .reports
                    .len()
                    .saturating_sub(REPORTS * crate::SERVER_SEATS);
                self.reports.drain(..extra);
            }
            let session = friend.session;
            hellos.extend(news.hello.map(|(guest, secret)| Caller {
                session,
                guest,
                secret,
            }));
        }
        // Место достаётся тому, кто постучался раньше.
        for caller in hellos.into_iter().rev() {
            // Чужому с этим номером искать нечего: рейс ждёт хозяина котика.
            if !self.holds_door || !self.opens(caller.uid(), caller.secret) {
                self.let_in(caller, None);
                continue;
            }
            let mut friends = self.friends.iter_mut();
            if let Some(friend) = friends.find(|friend| friend.session == caller.session) {
                friend.stage = Stage::Calling;
                self.callers.push(caller);
            }
        }
    }

    /// Друг представился: он войдёт с ближайшим ходом.
    fn welcome(&mut self, i: usize, mut guest: Guest, secret: u64, arrival: Option<Arrival>) {
        let uid = guest.uid;
        let mut friends = self.friends.iter();
        let why = match friends.position(|friend| uid != 0 && friend.uid == uid) {
            // Замок проверяем первым: чужой не оборвёт и прежнюю связь хозяина котика.
            _ if !self.opens(uid, secret) => Refusal::Stranger,
            // Он же вернулся после обрыва, а прежняя связь ещё не остыла.
            Some(twin) if self.friends[twin].silence > HUSH => {
                self.dismiss(twin);
                return self.welcome(i - usize::from(twin < i), guest, secret, arrival);
            }
            Some(_) => Refusal::Same,
            // Нулевой номер у хозяина мира.
            None if uid == 0 || self.is_public && uid < 0 => Refusal::Gone,
            None if self.is_public && (self.barred)(uid) => Refusal::Barred,
            // Пока он представлялся, место занял другой.
            None if self.seated() >= self.room => Refusal::Full,
            None => {
                if secret != 0 && !self.locks.prints.contains_key(&uid) {
                    self.locks.prints.insert(uid, print(secret));
                    self.is_relocked = true;
                }
                let own = [self.about.host.as_str()].into_iter();
                let friends = self.friends.iter().map(|friend| friend.nick.as_str());
                let nick = polite(&guest.sower.nick, &own.chain(friends).collect::<Vec<_>>());
                guest.sower.nick.clone_from(&nick);
                if !self.shows_drawings {
                    guest.sewn = Default::default();
                }
                let world = self.homes.get(&uid).copied().unwrap_or(self.lobby);
                let table = &mut self.tables[world];
                table.crossings.push(Crossing::Join(guest.into()));
                let arrival = arrival.map(|arrival| Crossing::Arrive(uid, arrival));
                table.crossings.extend(arrival);
                table.seats.push(uid);
                let friend = &mut self.friends[i];
                (friend.uid, friend.nick, friend.stage) = (uid, nick, Stage::Entering);
                friend.table = world;
                return;
            }
        };
        let Friend { session, at, .. } = self.friends.remove(i);
        self.rebuffs.note(session, Rebuff::Refused(why));
        self.refuse(session, at, why);
    }

    /// Открывает ли эта тайна котика с этим номером. Котика без замка открывает любой: первым пришёл — его и котик.
    fn opens(&self, uid: i64, secret: u64) -> bool {
        let lock = self.locks.prints.get(&uid);
        lock.is_none_or(|&lock| secret != 0 && lock == print(secret))
    }

    /// Замки для записи рядом с миром, если с прошлого раза их прибавилось.
    pub fn take_locks(&mut self) -> Option<Locks> {
        take(&mut self.is_relocked).then(|| self.locks.clone())
    }

    /// Замки, записанные раньше. Без них котика откроет тот, кто первым придёт с его номером.
    pub fn set_locks(&mut self, locks: Locks) {
        self.locks = locks;
    }

    /// Сказать, почему нельзя, и запомнить это.
    fn refuse(&mut self, session: u32, at: SocketAddr, why: Refusal) {
        /// Столько последних отказов помним.
        const REFUSED: usize = 64;
        self.post.send(at, &Packet::No { session, why });
        if self.refused.len() >= REFUSED {
            self.refused.pop_front();
        }
        self.refused.push_back((session, why));
    }

    /// Друг вышел или пропал.
    fn dismiss(&mut self, i: usize) {
        let Friend { uid, table, .. } = self.friends.remove(i);
        let table = &mut self.tables[table];
        let mut seats = table.seats.iter();
        // Номера ещё нет — значит, он только стоял в дверях.
        if let Some(seat) = seats.position(|&seat| uid != 0 && seat == uid) {
            table.seats.remove(seat);
            table.crossings.push(Crossing::Part(uid));
        }
    }

    /// Собрать ход этого мира из того, что прислали к этому шагу.
    fn gather(&mut self, world: usize, input: Input, deeds: Vec<Command>, unix: i64) {
        let table = &mut self.tables[world];
        let (mut inputs, mut meals) = (Vec::new(), Vec::new());
        let mut deeds: Vec<_> = if self.is_public {
            Vec::new()
        } else {
            deeds.into_iter().map(|deed| (0, deed)).collect()
        };
        for (seat, &uid) in table.seats.iter().enumerate() {
            if uid == 0 {
                inputs.push(input);
                meals.push(Meal::AT_HOME);
                continue;
            }
            let mut friends = self.friends.iter_mut();
            let friend = friends.find(|friend| friend.uid == uid);
            let friend = friend.expect("место занимает только тот, с кем есть связь");
            let (input, meal) = friend.act();
            inputs.push(input);
            meals.push(meal);
            let now = friend.deeds.len().min(DEEDS);
            for deed in friend.deeds.drain(..now) {
                match deed {
                    Command::Say(Words::Text(line)) if self.keeps_text => {
                        self.lines.push((uid, line));
                    }
                    deed => deeds.push((seat, deed)),
                }
            }
        }
        let turn = Turn {
            unix,
            crossings: take(&mut table.crossings),
            inputs,
            deeds,
        };
        let mut past = table.past.clone();
        let bytes = table.past.encode(&turn, &meals);
        let plays = |friend: &&mut Friend| friend.table == world && friend.stage == Stage::Playing;
        for friend in self.friends.iter_mut().filter(plays) {
            friend.pipe.tell(kind::TURN, &bytes);
        }
        // Играем то же, что разослали: прицел в дороге округлился.
        let Move { turn, .. } = past.decode(&bytes).expect("свой ход читается");
        table.ready = Some(turn);
    }

    pub fn due(&mut self) -> Option<Next> {
        self.due_in(0).map(Next::Turn)
    }

    /// Какой ход пора сыграть этому миру.
    pub fn due_in(&mut self, world: usize) -> Option<Turn> {
        self.tables[world].ready.take()
    }

    /// Что рассказать о мире тем, кто его ищет.
    pub fn describe(&mut self, world: &GameWorld) {
        self.about.biome = world.land.biome;
        self.about.day = world.clock.day;
        self.about.news = world.bulletin();
        // Ответ в интернет не длиннее вопроса, и длинное название в него не влезет.
        let thing = &mut self.about.news.thing;
        if let Some((end, _)) = thing.char_indices().nth(THING) {
            thing.truncate(end);
        }
        self.count_players();
    }

    fn count_players(&mut self) {
        let seats = self.tables.iter().map(|table| table.seats.len());
        self.about.players = seats.sum::<usize>() as u8;
    }

    /// Ход сыгран. Кто с ним вошёл или разошёлся с остальными, получит этот мир.
    pub fn played(&mut self, world: &mut GameWorld) {
        self.played_in(0, world);
    }

    /// То же об одном из миров. О первом узнают и те, кто ищет игру.
    pub fn played_in(&mut self, number: usize, world: &mut GameWorld) {
        match number {
            0 => self.describe(world),
            _ => self.count_players(),
        }
        let table = &mut self.tables[number];
        table.turn += 1;
        let astray = take(&mut table.astray);
        let wants = |friend: &&mut Friend| {
            let is_lost = friend.stage == Stage::Entering || astray.contains(&friend.session);
            friend.table == number && is_lost
        };
        let friends: Vec<_> = self.friends.iter_mut().filter(wants).collect();
        if friends.is_empty() {
            // Чинить уже некого.
        } else if table.turn < table.fresh {
            table.astray = astray;
        } else {
            table.fresh = table.turn + WORLDS;
            world.share_turn();
            let mut body = write(&(table.turn, table.past.clone()));
            body.extend(squeeze(&world.snapshot()));
            for friend in friends {
                friend.stage = Stage::Playing;
                let kind = match friend.moves {
                    0 => kind::WORLD,
                    _ => kind::LAND,
                };
                friend.pipe.tell(kind, &body);
            }
        }
        let is_shared = self.friends.iter().any(|friend| friend.table == number);
        if table.turn.is_multiple_of(CHECK) && is_shared {
            world.share_turn();
            table.checks.push_back((table.turn, world.digest()));
            if table.checks.len() > 4 {
                table.checks.pop_front();
            }
        }
    }

    /// Закрыть мир: друзья узнают об этом сразу.
    pub fn close(&mut self) {
        for i in (0..self.friends.len()).rev() {
            let Friend { session, at, .. } = self.friends[i];
            // Пакет может и потеряться.
            for _ in 0..3 {
                self.post.send(at, &Packet::Bye { session });
            }
            self.dismiss(i);
        }
    }

    /// Сколько раз мир кого-то из друзей разошёлся с этим и получил свежий снимок. Это ошибка ядра.
    pub fn repairs(&self) -> u32 {
        self.repairs
    }

    pub fn traffic(&self) -> Traffic {
        self.post.traffic
    }
}

/// Ник, который можно показать всем: без грубых слов и телефонов. Занятый получает номер
/// (`Net.unique_nick`).
fn polite(nick: &str, taken: &[&str]) -> String {
    let fits = |&letter: &char| letter.is_alphanumeric() || " _-.".contains(letter);
    let nick: String = nick.chars().filter(fits).take(NICK).collect();
    let nick = match nick.trim() {
        nick if !nick.is_empty() && is_name(nick) => nick,
        _ => "Котик",
    };
    let numbered = (2..).map(|number| {
        let tail = format!(" {number}");
        let head: String = nick.chars().take(NICK - tail.len()).collect();
        format!("{}{tail}", head.trim_end())
    });
    let is_free = |nick: &String| {
        let mut taken = taken.iter();
        !taken.any(|other| other.to_lowercase() == nick.to_lowercase())
    };
    let mut nicks = [nick.to_owned()].into_iter().chain(numbered);
    nicks.find(is_free).expect("номера не кончатся")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nicks_are_clean_and_different() {
        assert_eq!(polite("  Тимка \n<b>", &["Мура"]), "Тимка b");
        assert_eq!(polite("🐈", &[]), "Котик");
        assert_eq!(polite("Су_ка", &["Котик"]), "Котик 2");
        assert_eq!(polite("мура", &["Мура", "Мура 2"]), "мура 3");
        let long = "Котик-Великолепный";
        assert_eq!(polite(long, &[]), "Котик-Великолепн");
        assert_eq!(polite(long, &["Котик-Великолепн"]), "Котик-Великоле 2");
    }

    #[test]
    fn a_game_of_another_build_is_refused_and_remembered_once() {
        use crate::ether::Ether;
        let ether = Ether::new(Default::default());
        let mut server = Host::serve(ether.wire(1), "Мурград", 8);
        let mut game = ether.wire(2);
        assert!(!server.take_misfit());
        let knock = Packet::Knock {
            session: 7,
            build: !BUILD,
            key: 0,
            pass: 0,
        };
        game.send(Ether::address(1), &knock.pack());
        for _ in 0..10 {
            ether.tick();
            server.step(Input::default(), Vec::new(), 0);
        }
        let (_, answer) = game.receive().unwrap();
        let why = Refusal::Build;
        assert_eq!(
            Packet::unpack(&answer),
            Some(Packet::No { session: 7, why })
        );
        assert!(server.take_misfit());
        assert!(!server.take_misfit());
    }

    #[test]
    fn late_input_repeats_and_a_pile_is_merged() {
        let press = |held| {
            let mut input = Input::default();
            (input.keys.right, input.keys.jump) = (held & 1 != 0, held & 2 != 0);
            Press::from(&input)
        };
        let mut friend = Friend::new(1, ([10, 0, 0, 1], 1).into());
        friend.waiting.extend([press(1), press(3)]);
        let keys = |friend: &mut Friend| {
            let (input, meal) = friend.act();
            assert_eq!(meal.is_late, meal.eaten == 0);
            (input.keys.right, input.keys.jump, meal.eaten)
        };
        assert_eq!(keys(&mut friend), (true, false, 1));
        assert_eq!(keys(&mut friend), (true, true, 1));
        // Ввод опоздал на три хода. Из пришедшего следом два таких же уже сыграны.
        for _ in 0..3 {
            assert_eq!(keys(&mut friend), (true, true, 0));
        }
        friend.waiting.extend([press(3), press(3), press(1)]);
        assert_eq!(keys(&mut friend), (true, false, 3));
        assert_eq!((friend.owed, friend.made_up), (0, 0));
        // Прыжок в куче не потерялся, но и не залип.
        friend.waiting.push_back(press(2));
        friend.waiting.extend([press(0); 12]);
        assert_eq!(keys(&mut friend), (false, true, 3));
        assert_eq!(keys(&mut friend), (false, false, 2));
        while friend.waiting.len() > 8 {
            assert_eq!(keys(&mut friend), (false, false, 2));
        }
        assert_eq!(keys(&mut friend), (false, false, 1));
        // Лапа нажала E, пока котик бежал и так: этого не забываем, но и дважды не жмём.
        friend.waiting.clear();
        friend.last = press(1);
        assert_eq!(keys(&mut friend), (true, false, 0));
        let mut touch = Input::default();
        (touch.keys.right, touch.touch) = (true, true);
        let mut taps = Vec::new();
        for late in [vec![Press::from(&touch)], vec![press(1)], vec![press(1); 3]] {
            friend.waiting.extend(late);
            let (input, Meal { eaten, is_late }) = friend.act();
            taps.push((input.touch, eaten, is_late));
        }
        // Гость узнаёт об этом сразу, а не когда котик побежит иначе.
        assert_eq!(taps, [(true, 1, true), (false, 1, true), (false, 2, false)]);
        // Секунда тишины — и он стоит.
        friend.waiting.clear();
        friend.last = press(1);
        friend.silence = HUSH + 1;
        assert_eq!(keys(&mut friend), (false, false, 0));
    }
}
