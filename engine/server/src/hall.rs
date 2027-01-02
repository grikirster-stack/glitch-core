//! Мир и сеть вместе: сервер играет ходы, пока есть кому играть. У [вселенной](universe) миров столько, сколько краёв и
//! звёзд открыли котики, а на сервере из созвездия — один.

mod fence;
mod universe;

pub use fence::{Fall, RAISED, STUMBLED};
pub use universe::Draft;

use crate::{
    head::{Thinker, Wish},
    links::Envelope,
};
use mur_glitch_core::{
    chat::{Line, Words},
    godot::Variant,
    keeper::Charter,
    world::{
        Arrival, Command, Common, Crossing, FarFriend, GameWorld, Input, KeeperPlan, KeeperSolo,
        Letter, Load, Outcome, Park, Pay, Port, Record, Sight, Sister, Trade, Turn, WorldId,
    },
};
use mur_glitch_net::{Caller, Host, Locks, Quota, Reason, Rebuff, Report, Traffic, Verdict};
use std::collections::{BTreeMap, VecDeque};

/// Шагов в секунде и секунд между записями: рассвета ждут до двадцати минут, а упасть сервер может и раньше.
const SECOND: u32 = 60;
const SAVE: u32 = 5 * 60 * SECOND;
/// Сколько последних реплик сервер помнит, чтобы сверить с ними жалобу, и скольких жалующихся.
const SAID: usize = 64;
const QUOTAS: usize = 256;
/// Мир простоял пустым столько секунд — и его сосед берётся за дело один.
pub const LONELY: i64 = 3 * 3600;
/// За шаг сервера он делает столько своих: пока никого нет, сервер просыпается двадцать раз в секунду.
const PACE: usize = 3;

/// Что случилось за шаг.
#[derive(Clone, Debug, PartialEq)]
pub enum News {
    /// Кто пришёл или вышел и сколько котиков теперь играет.
    Joined(String, u64, usize),
    Left(String, u64, usize),
    /// Мир снова идёт. Столько секунд он простоял без котиков, и столько из них прожил сам.
    Woke {
        slept: i64,
        lived: f64,
    },
    /// Все ушли, и мир встал.
    Slept,
    /// Пора записать мир, и по какому поводу.
    Save(&'static str),
    /// Котик с этим номером профиля сказал, и так его услышали все. `true` — готовой фразой. В журнал не идёт.
    Heard(i64, bool, String),
    /// Котик хочет сказать это своими словами. Пока не услышал никто: слово за [`crate::Moderation::ask`].
    Asks(i64, Line),
    /// Игрок пожаловался, и жалобу надо записать. Мир о ней не узнаёт.
    Report(Complaint),
    /// Котик вышел, и его дневник можно записать.
    Played(Box<Played>),
    /// Котик с этим номером профиля и ником улетел в соседний мир. Его игра уже стучится туда. `true` — рейс оплачен туда и
    /// обратно.
    Flew(i64, String, WorldId, bool),
    /// Котик с этим номером профиля прилетел: ник и как зовут мир, откуда он.
    Landed(i64, String, String),
    /// В тот мир летит груз, посылка или плата.
    Posted(WorldId, Load),
    /// Письмо из общей папки роздано: мир пора записать, а запись о нём — стереть.
    Opened(Envelope),
    /// Хозяин не вернулся в срок, и его хозяйство стало общим: как его зовут и сколько в нём построек.
    Freed(String, i64),
    /// Мир приехал из игры, и вошёл его хозяин: рюкзак и двор из файла теперь за ним.
    Settled(String),
    /// Что случилось в краях вселенной, словами для журнала.
    Universe(String),
    /// Край сломался, и его подняли из записи.
    Fell(Box<Fall>),
    /// Пока в мире никого не было, здешний сосед трудился один: как его зовут и чем это кончилось.
    Alone(String, KeeperSolo),
}

/// Сессия одного котика, от входа до выхода.
#[derive(Clone, Debug, PartialEq)]
pub struct Played {
    pub uid: i64,
    pub nick: String,
    /// Когда он пришёл и когда вышел, секунды Unix.
    pub from: i64,
    pub to: i64,
    /// Сколько секунд играл.
    pub seconds: i64,
    /// Чем занимался, где был и что сделал ([`Record::session`]).
    pub deeds: Variant,
    /// То же одной строкой.
    pub gist: String,
}

/// Жалоба, сверенная с тем, что слышал сервер.
#[derive(Clone, Debug, PartialEq)]
pub struct Complaint {
    pub from: i64,
    pub from_nick: String,
    pub on: i64,
    pub on_nick: String,
    pub reason: Reason,
    /// Его слова, на которые жалуются, как их слышали все, и номер реплики в окне разговора (ноль — неизвестен).
    /// `None` — таких слов сервер не слышал: жалоба на котика.
    pub said: Option<(u64, String)>,
}

/// Реплика, какой её услышали все.
#[derive(Clone)]
struct Said {
    uid: i64,
    nick: String,
    text: String,
    /// Её номер в окне разговора, ноль — неизвестен.
    n: u64,
}

/// Котик, который сейчас играет.
struct Visitor {
    uid: i64,
    /// Порядковый номер этого входа: в журнал не пишутся ни uid, ни адреса.
    peer: u64,
    nick: String,
    /// С какого часа он здесь, секунды Unix.
    since: i64,
    /// Что он делает. `None` — дневников не ведут или его первого хода ещё не было.
    record: Option<Record>,
    /// Он улетел к соседям, а связь с ним ещё не закрыта.
    flies: bool,
    /// В каком он мире.
    room: usize,
    /// Каков он собой: в других краях его котика рисуют рядом с ником.
    face: u16,
}

impl Visitor {
    fn played(self, unix: i64) -> Option<Played> {
        let record = self.record?;
        Some(Played {
            uid: self.uid,
            nick: self.nick,
            from: self.since,
            to: unix,
            seconds: record.seconds(),
            deeds: record.session(),
            gist: record.headline(),
        })
    }
}

/// Мир, в котором играют. Его номер тот же, что у [`Host`].
struct Room {
    world: GameWorld,
    /// С какого часа он спит, секунды Unix. `None` — в нём играют.
    slept: Option<i64>,
    day: i64,
    /// Шагов с последней записи.
    unsaved: u32,
    /// Сосед, который строит и своё.
    thinker: Option<Thinker>,
    /// Кто из других краёв здесь уже известен.
    far: Vec<FarFriend>,
    /// Когда его поднимали из записи, секунды Unix, и сколько ходов подряд он сломается нарочно, для проверки.
    falls: Vec<i64>,
    breaks: u32,
    /// Один он больше не трудится: в прошлый раз на этом сломался весь мир.
    is_tired: bool,
}

impl Room {
    fn new(world: GameWorld, since: i64) -> Self {
        Self {
            day: world.clock.day,
            world,
            slept: Some(since),
            unsaved: 0,
            thinker: None,
            far: Vec::new(),
            falls: Vec::new(),
            breaks: 0,
            is_tired: false,
        }
    }
}

pub struct Hall {
    /// Первый — дом: сюда входит новичок. Остальные бывают только у вселенной.
    rooms: Vec<Room>,
    host: Host,
    guests: Vec<Visitor>,
    /// Ведём ли дневники.
    has_diaries: bool,
    last_peer: u64,
    /// Края из файла игры, которые не открыты: гостям они ни к чему, а в файл вернутся.
    attic: Vec<Park>,
    /// Что у краёв вселенной одно и через сколько шагов снова спросить их об этом.
    common: Common,
    look: u32,
    /// Кто-то пришёл, вышел или улетел, и об этом ещё не сказали в других краях.
    is_stirred: bool,
    /// Края, которые строятся в стороне, пока туда летят.
    sites: Vec<universe::Site>,
    /// Последние реплики. Только в памяти.
    said: VecDeque<Said>,
    /// Счёт жалоб по номерам профилей. Перезаход его не обнуляет.
    quotas: VecDeque<(i64, Quota)>,
    /// Письма из других миров: те, что ждут своего хода, и те, что роздали без гостей.
    letters: VecDeque<Envelope>,
    opened: Vec<Envelope>,
    /// Как дом зовут в папке просьб. `None` — своего тут соседи не строят.
    folder: Option<String>,
    /// Откуда взять край, если он сломается.
    spare: Option<fence::Spare>,
}

impl Hall {
    /// `since` — с какого часа мир лежал в файле. У нового мира — нынешний.
    pub fn new(mut world: GameWorld, mut host: Host, since: i64) -> Self {
        host.describe(&world);
        let attic = world.take_parks();
        Self {
            rooms: vec![Room::new(world, since)],
            host,
            guests: Vec::new(),
            has_diaries: false,
            last_peer: 0,
            attic,
            common: Common::default(),
            look: 0,
            is_stirred: false,
            sites: Vec::new(),
            said: VecDeque::new(),
            quotas: VecDeque::new(),
            letters: VecDeque::new(),
            opened: Vec::new(),
            folder: None,
            spare: None,
        }
    }

    /// Что услышат из своего текста гостей, дальше решает модератор ([`Hall::obey`]). Без него текст идёт в ход
    /// сразу, и фильтрует его каждый мир сам.
    pub fn keep_text(&mut self) {
        self.host.keep_text();
    }

    /// Вести дневник каждого котика. Кончится сессия — он придёт новостью [`News::Played`].
    pub fn keep_diaries(&mut self) {
        self.has_diaries = true;
    }

    /// Прошёл шаг, `unix` — который сейчас час.
    pub fn step(&mut self, unix: i64) -> Vec<News> {
        let opened = std::mem::take(&mut self.opened).into_iter();
        let mut news: Vec<News> = opened.map(News::Opened).collect();
        self.send_outbox(&mut news);
        self.host.step(Input::default(), Vec::new(), unix);
        for room in 0..self.rooms.len() {
            if let Some(turn) = self.host.due_in(room) {
                self.play(room, &turn, unix, &mut news);
            }
        }
        for room in 0..self.rooms.len() {
            self.work_alone(room, unix, &mut news);
        }
        self.share_finds();
        self.share_friends();
        for room in &mut self.rooms {
            let freed = room.world.take_freed().into_iter();
            news.extend(freed.map(|(who, count)| News::Freed(who, count)));
        }
        let lines = self.host.take_lines().into_iter();
        news.extend(lines.map(|(uid, line)| News::Asks(uid, line)));
        for (from, report) in self.host.take_reports() {
            news.extend(self.check_report(from, report, unix).map(News::Report));
        }
        for (number, room) in self.rooms.iter_mut().enumerate() {
            let day = std::mem::replace(&mut room.day, room.world.clock.day);
            if self.host.is_idle(number) && room.slept.is_none() {
                room.slept = Some(unix);
                // Играют ещё где-то — назовём край, который опустел.
                news.push(match self.host.is_asleep() {
                    true => News::Slept,
                    false => News::Universe(universe::slept(&room.world)),
                });
                news.push(News::Save("последний котик вышел"));
            } else if day != room.day {
                news.push(News::Save("рассвет"));
            } else if room.unsaved > 0 && room.unsaved.is_multiple_of(SAVE) {
                news.push(News::Save("прошло пять минут"));
            }
        }
        news
    }

    fn play_turn(&mut self, number: usize, turn: &Turn, unix: i64, news: &mut Vec<News>) {
        self.wake(number, unix, news);
        self.note_crossings(number, &turn.crossings, unix, news);
        let Room { world, breaks, .. } = &mut self.rooms[number];
        let (mut said, mut echoes) = (Vec::new(), Vec::new());
        let is_awaited = world.keeps_settler();
        let deeds = world.take_turn(turn);
        if *breaks > 0 {
            *breaks -= 1;
            panic!("проверка: край сломался нарочно");
        }
        for (who, command, outcome) in deeds {
            if let (Command::Say(words), Outcome::Heard(Some(text))) = (command, outcome) {
                let uid = world.uid_of(who);
                echoes.push(match words {
                    Words::Phrase(number) => Crossing::FarPhrase(uid, number),
                    Words::Text(_) => Crossing::Say(uid, 0, text.clone()),
                });
                let is_phrase = matches!(words, Words::Phrase(_));
                let nick = world.nick_of(who).to_owned();
                news.push(News::Heard(uid, is_phrase, text.clone()));
                said.push(Said {
                    uid,
                    nick,
                    text,
                    n: 0,
                });
            }
        }
        if is_awaited && !world.keeps_settler() {
            news.push(News::Settled(world.settler_nick().into()));
            self.show_lobby();
        }
        said.into_iter().for_each(|said| self.remember(said));
        for echo in echoes {
            self.echo(number, &echo);
        }
        self.watch_guests(number);
        self.rooms[number].world.share_turn();
        self.prepare(number);
        self.watch_flights(number, unix, news);
        self.send_outbox(news);
        let room = &mut self.rooms[number];
        self.host.played_in(number, &mut room.world);
        room.unsaved += 1;
    }

    /// Первый гость пришёл, а мир за это время подрос, как в одиночной игре.
    fn wake(&mut self, number: usize, unix: i64, news: &mut Vec<News>) {
        let Some(since) = self.rooms[number].slept.take() else {
            return;
        };
        let far = self.far_from(number);
        let room = &mut self.rooms[number];
        room.world.far_friends.clone_from(&far);
        room.far = far;
        let slept = if since > 0 {
            unix.saturating_sub(since).max(0)
        } else {
            0
        };
        room.world.unix = unix;
        let home = room.world.come_back(slept as f64, false);
        let lived = home.map_or(0., |home| home.seconds);
        if room.world.is_universe {
            room.world.share_common(&self.common);
            news.push(News::Universe(universe::woke(&room.world, slept, lived)));
        } else {
            news.push(News::Woke { slept, lived });
        }
    }

    /// Мир давно пуст и стоит, а сосед трудится: чинит, что не успел, и строит одно новое, чтобы гостям было на что посмотреть.
    /// Ночей, теней и смен при этом нет.
    fn work_alone(&mut self, number: usize, unix: i64, news: &mut Vec<News>) {
        let room = &self.rooms[number];
        let is_long = |since: &i64| unix - since >= LONELY;
        let Some(since) = room.slept.filter(is_long).filter(|_| !room.is_tired) else {
            return;
        };
        let mut solo = None;
        for _ in 0..PACE {
            solo = self.labour(number, since, news);
            if solo != Some(KeeperSolo::Works) {
                break;
            }
        }
        let Some(solo) = solo else {
            return;
        };
        let room = &mut self.rooms[number];
        room.unsaved += 1;
        if solo == KeeperSolo::Works {
            return;
        }
        let keeper = room.world.charter();
        let keeper = keeper.map_or(String::new(), |charter| charter.name.clone());
        if number == 0 {
            // О новой постройке узнают и те, кто пока только спрашивает, кто тут.
            self.host.describe(&room.world);
        }
        news.push(News::Alone(keeper, solo));
        news.push(News::Save("сосед трудился один"));
    }

    /// Что за этот ход успел каждый. Мир о дневниках не знает, и у гостей он от них не разойдётся.
    fn watch_guests(&mut self, number: usize) {
        if !self.has_diaries {
            return;
        }
        let world = &mut self.rooms[number].world;
        for guest in self.guests.iter_mut().filter(|guest| guest.room == number) {
            let Some(seat) = world.seat_of(guest.uid) else {
                continue;
            };
            world.pass_turn(seat);
            match &mut guest.record {
                Some(record) => record.step(world, &Sight::default()),
                None => guest.record = Some(Record::brief(world)),
            }
        }
    }

    /// Кто за этот ход улетел к соседям или в другой край.
    fn watch_flights(&mut self, number: usize, unix: i64, news: &mut Vec<News>) {
        let world = &self.rooms[number].world;
        let mut travelers = Vec::new();
        for guest in self.guests.iter_mut().filter(|guest| guest.room == number) {
            let seat = world.seat_of(guest.uid);
            let flown = seat.and_then(|seat| world.departure_of(seat));
            match flown
                .filter(|_| !guest.flies)
                .map(|flown| (flown, flown.to))
            {
                Some((flown, Port::World(to))) => {
                    let (uid, nick) = (guest.uid, guest.nick.clone());
                    news.push(News::Flew(uid, nick, to, flown.is_paid));
                    if !flown.cargo.is_empty() {
                        let cargo = Load::Cargo(uid, flown.cargo.clone());
                        news.push(News::Posted(to, cargo));
                    }
                }
                // Летит к себе: где его дом, знает только его игра, и она сейчас отсюда выйдет.
                Some((_, Port::Home)) => {}
                Some(_) => {
                    travelers.push(guest.uid);
                    continue;
                }
                None => {}
            }
            guest.flies = flown.is_some();
        }
        for uid in travelers {
            self.carry(number, uid, unix, news);
        }
    }

    /// Что мир отправил в другие миры.
    fn send_outbox(&mut self, news: &mut Vec<News>) {
        let outbox = std::mem::take(&mut self.home_mut().outbox).into_iter();
        news.extend(outbox.map(|(to, load)| News::Posted(to, load)));
    }

    /// Рассказать миру, какие у него соседи. Пока в нём никого, он узнаёт это сразу, а гостям расскажет ход.
    pub fn show_worlds(&mut self, sisters: Vec<Sister>) {
        if self.world().sisters == sisters {
            return;
        }
        if self.host.is_asleep() {
            self.home_mut().sisters = sisters;
        } else {
            self.host.cross(Crossing::Worlds(sisters));
        }
    }

    /// Кто сейчас играет здесь и никуда не летит.
    pub fn at_home(&self) -> Vec<i64> {
        let guests = self.guests.iter().filter(|guest| !guest.flies);
        guests.map(|guest| guest.uid).collect()
    }

    /// Чего ждёт здешний сосед и чего у него в избытке. `None` — сейчас не видно.
    pub fn trade(&mut self) -> Option<Trade> {
        let is_asleep = self.host.is_asleep();
        self.home_mut().keeper_trade(is_asleep)
    }

    /// Есть ли письма в другие миры и оттуда, о которых новостью ещё не сказано.
    pub fn has_letters(&self) -> bool {
        let is_read = self.letters.is_empty() && self.opened.is_empty();
        !is_read || !self.world().outbox.is_empty()
    }

    /// Раздать письмо из другого мира. При гостях это делает ход, а без них — сразу.
    pub fn deliver(&mut self, envelope: Envelope) {
        if self.host.is_asleep() {
            self.home_mut().open_letter(&envelope.letter);
            self.opened.push(envelope);
        } else {
            let letter = envelope.letter.clone();
            self.host.cross(Crossing::Letter(letter));
            self.letters.push_back(envelope);
        }
    }

    /// В тот мир не улетело. Груз остаётся в трюме, а за посылку хозяин почты получит всю цену рыбками.
    pub fn take_back(&mut self, to: WorldId, load: Load) {
        let load = match load {
            Load::Cargo(..) => load,
            Load::Parcel { back, .. } => match back {
                Some((uid, barter)) => Load::Payment(uid, Pay::Fish(barter.fish)),
                None => return,
            },
            Load::Payment(..) => return,
        };
        let title = self.world().port_name(to.into());
        let letter = Letter {
            from: to,
            title,
            load,
        };
        self.deliver(letter.into());
    }

    /// Дальше тех, кто представился, впускает сервер: сперва он узнаёт, не прилетел ли гость котолётом.
    pub fn hold_door(&mut self) {
        self.host.hold_door();
    }

    pub fn take_callers(&mut self) -> Vec<Caller> {
        self.host.take_callers()
    }

    pub fn let_in(&mut self, caller: Caller, arrival: Option<Arrival>) {
        self.host.let_in(caller, arrival);
    }

    /// Сервер выключают: дневники тех, кто ещё играет.
    pub fn end_sessions(&mut self, unix: i64) -> Vec<Played> {
        let guests = self.guests.drain(..);
        guests.filter_map(|guest| guest.played(unix)).collect()
    }

    fn remember(&mut self, said: Said) {
        if self.said.len() >= SAID {
            self.said.pop_front();
        }
        self.said.push_back(said);
    }

    /// Кто сейчас играет: номер профиля и ник. Номер в журнал не пишут, он нужен модератору для метки.
    pub fn present(&self) -> Vec<(i64, String)> {
        self.guests
            .iter()
            .map(|guest| (guest.uid, guest.nick.clone()))
            .collect()
    }

    /// Жалобу пишем, если жалуется тот, кто играет, на другого котика, который тут играет или только что
    /// говорил, и не чаще, чем позволяет его счёт. Слова — те, что слышал сервер, а не те, что прислали.
    fn check_report(&mut self, from: i64, report: Report, unix: i64) -> Option<Complaint> {
        let playing = |uid: i64| {
            let guest = self.guests.iter().find(|guest| guest.uid == uid);
            guest.map(|guest| guest.nick.clone())
        };
        let from_nick = playing(from)?;
        let mut spoke = self.said.iter().rev().filter(|said| said.uid == report.on);
        let on_nick = match playing(report.on) {
            Some(nick) => nick,
            None => spoke.clone().next()?.nick.clone(),
        };
        let said = spoke.find(|said| said.text == report.words);
        let said = said.map(|said| (said.n, said.text.clone()));
        if report.on == from || self.quota(from).take(report.on, unix as f64) != Verdict::Fresh {
            return None;
        }
        Some(Complaint {
            from,
            from_nick,
            on: report.on,
            on_nick,
            reason: report.reason,
            said,
        })
    }

    fn quota(&mut self, uid: i64) -> &mut Quota {
        let known = self.quotas.iter().position(|(known, _)| *known == uid);
        let i = known.unwrap_or_else(|| {
            if self.quotas.len() >= QUOTAS {
                self.quotas.pop_front();
            }
            self.quotas.push_back((uid, Quota::default()));
            self.quotas.len() - 1
        });
        &mut self.quotas[i].1
    }

    /// Замки котиков для записи рядом с миром, если их прибавилось.
    pub fn take_locks(&mut self) -> Option<Locks> {
        self.host.take_locks()
    }

    pub fn set_locks(&mut self, locks: Locks) {
        self.host.set_locks(locks);
    }

    /// Владелец сервера закрыл вход: кто из них играет, того отключаем. В ответе — их номера профилей и ники.
    pub fn bar(&mut self, barred: impl Fn(i64) -> bool + Send + 'static) -> Vec<(i64, String)> {
        self.host.bar(barred)
    }

    /// Решения модератора — в ближайший ход. `is_closed` — свой текст закрыт: котикам об этом говорим, только когда это
    /// меняется.
    pub fn obey(&mut self, crossings: Vec<Crossing>, is_closed: bool) {
        for crossing in crossings {
            self.cross(crossing);
        }
        for (number, room) in self.rooms.iter().enumerate() {
            if room.world.is_text_resting() != is_closed {
                self.host.cross_in(number, Crossing::Rest(is_closed));
            }
        }
    }

    /// Соседи миров строят и своё, а рисунки просят у службы ([`crate::Heads`]). `folder` — как там зовут дом. В ответе —
    /// кто из соседей на это способен.
    pub fn open_heads(&mut self, folder: &str) -> Vec<String> {
        self.folder = Some(folder.into());
        (0..self.rooms.len()).for_each(|number| self.open_head(number));
        let inventors = self.rooms.iter().filter(|room| room.thinker.is_some());
        let names = inventors.filter_map(|room| Some(room.world.charter()?.name.clone()));
        names.collect()
    }

    fn open_head(&mut self, number: usize) {
        let room = &mut self.rooms[number];
        let does_invent = room.world.charter().is_some_and(Charter::invents);
        let Some(home) = self.folder.as_ref().filter(|_| does_invent) else {
            return;
        };
        let folder = match number {
            0 => home.clone(),
            _ => format!("{home}-{}", room.world.harbour().id()),
        };
        room.world.help_keeper();
        room.thinker = Some(Thinker::new(folder));
    }

    /// С чем соседи миров идут к службе и что из их затей записать в журнал. `clock` — часы сервера в секундах.
    pub fn wishes(&mut self, unix: i64, clock: f64) -> (Vec<Wish>, Vec<String>) {
        let (mut wishes, mut journal) = (Vec::new(), Vec::new());
        for (number, room) in self.rooms.iter_mut().enumerate() {
            let thinker = room.thinker.as_mut().filter(|_| room.slept.is_none());
            let Some(thinker) = thinker else {
                continue;
            };
            let (wish, lines) = thinker.step(number, &mut room.world, unix, clock);
            wishes.extend(wish);
            journal.extend(lines);
        }
        (wishes, journal)
    }

    /// Рисунок службы — в ближайший ход мира с этим номером.
    pub fn draw(&mut self, number: usize, plan: KeeperPlan, clock: f64) {
        let thinker = self.rooms[number].thinker.as_mut();
        if thinker.is_some_and(|thinker| thinker.meet(&plan, clock)) {
            self.host.cross_in(number, Crossing::Plan(plan.into()));
        }
    }

    /// Сказанное в одном краю слышно и в остальных, где сейчас играют.
    fn echo(&mut self, from: usize, crossing: &Crossing) {
        for number in (0..self.rooms.len()).filter(|&number| number != from) {
            self.host.cross_in(number, crossing.clone());
        }
    }

    /// Решение модератора — туда, где этот котик, а его слова и поправки к ним слышат все края.
    fn cross(&mut self, crossing: Crossing) {
        let uid = match &crossing {
            Crossing::Say(uid, ..) | Crossing::Tell(uid, _) => Some(*uid),
            _ => None,
        };
        let Some(uid) = uid else {
            for number in 0..self.rooms.len() {
                self.host.cross_in(number, crossing.clone());
            }
            return;
        };
        let guest = self.guests.iter().find(|guest| guest.uid == uid);
        let room = guest.map_or(0, |guest| guest.room);
        if matches!(crossing, Crossing::Say(..)) {
            self.echo(room, &crossing);
        }
        self.host.cross_in(room, crossing);
    }

    /// Ровно в порядке хода. Одинаковый ник после выхода — уже другой вход.
    fn note_crossings(
        &mut self,
        room: usize,
        crossings: &[Crossing],
        unix: i64,
        news: &mut Vec<News>,
    ) {
        for crossing in crossings {
            match crossing {
                Crossing::Join(guest) => {
                    self.last_peer += 1;
                    let nick = &guest.sower.nick;
                    self.guests.push(Visitor {
                        uid: guest.uid,
                        peer: self.last_peer,
                        nick: nick.clone(),
                        since: unix,
                        record: None,
                        flies: false,
                        room,
                        face: guest.look.unwrap_or(0),
                    });
                    self.is_stirred = true;
                    news.push(News::Joined(
                        nick.clone(),
                        self.last_peer,
                        self.guests.len(),
                    ));
                    self.see(guest.uid, room, unix);
                }
                Crossing::Part(uid) => {
                    // Кто улетел в другой край, тот не вышел: он уже там.
                    let is_him = |guest: &Visitor| guest.uid == *uid && guest.room == room;
                    self.see(*uid, room, unix);
                    if let Some(i) = self.guests.iter().position(is_him) {
                        let guest = self.guests.remove(i);
                        self.is_stirred = true;
                        let (nick, left) = (guest.nick.clone(), self.guests.len());
                        news.push(News::Left(nick, guest.peer, left));
                        let played = guest.played(unix).map(Box::new);
                        news.extend(played.map(News::Played));
                    }
                }
                Crossing::Say(uid, n, text) => {
                    // Слышат его все края, а запомнить реплику надо один раз.
                    let is_him = |guest: &&Visitor| guest.uid == *uid && guest.room == room;
                    let guest = self.guests.iter().find(is_him);
                    if let Some(Visitor { nick, .. }) = guest {
                        self.remember(Said {
                            uid: *uid,
                            nick: nick.clone(),
                            text: text.clone(),
                            n: *n,
                        });
                    }
                }
                // Пожаловаться могут и на прежние слова: их кто-то уже прочёл.
                Crossing::Mend(n, text) => {
                    let said = self.said.iter().rev().find(|said| said.n == *n).cloned();
                    if let Some(said) = said {
                        self.remember(Said {
                            text: text.clone(),
                            ..said
                        });
                    }
                }
                Crossing::Arrive(uid, arrival) => {
                    let guest = self.guests.iter().find(|guest| guest.uid == *uid);
                    let nick = guest.map(|guest| guest.nick.clone());
                    let from = arrival.name.clone();
                    news.extend(nick.map(|nick| News::Landed(*uid, nick, from)));
                }
                Crossing::Letter(_) => {
                    let envelope = self.letters.pop_front();
                    news.extend(envelope.map(News::Opened));
                }
                Crossing::Notice(_) | Crossing::Tell(..) => (),
                Crossing::Rest(_) | Crossing::Worlds(_) => (),
                Crossing::Land(_) | Crossing::Common(_) | Crossing::Seen(_) => (),
                Crossing::Plan(_) | Crossing::FarFriends(_) | Crossing::FarPhrase(..) => (),
            }
        }
    }

    /// Играли ли с последней записи.
    pub fn is_dirty(&self) -> bool {
        self.rooms.iter().any(|room| room.unsaved > 0)
    }

    pub fn is_asleep(&self) -> bool {
        self.rooms.iter().all(|room| room.slept.is_some())
    }

    /// Сказать всем, кто играет.
    pub fn announce(&mut self, words: &str) {
        self.host.announce(words);
    }

    /// Сервер сейчас выключат: предупредить всех и больше никого не пускать.
    pub fn warn(&mut self, words: &str) {
        self.announce(words);
        self.host.lock();
    }

    /// Стучалась ли с прошлого раза игра с другой версией.
    pub fn take_misfit(&mut self) -> bool {
        self.host.take_misfit()
    }

    /// Кто с прошлого раза стучался, а в мир не попал.
    pub fn take_rebuffs(&mut self) -> BTreeMap<Rebuff, u32> {
        self.host.take_rebuffs()
    }

    pub fn close(&mut self) {
        self.host.close();
    }

    /// Мир, который держит сервер. У вселенной — дом.
    pub fn world(&self) -> &GameWorld {
        &self.rooms[0].world
    }

    fn home_mut(&mut self) -> &mut GameWorld {
        &mut self.rooms[0].world
    }

    /// Все миры, дом первым.
    pub fn worlds(&self) -> impl Iterator<Item = &GameWorld> {
        self.rooms.iter().map(|room| &room.world)
    }

    pub fn players(&self) -> usize {
        self.guests.len()
    }

    pub fn traffic(&self) -> Traffic {
        self.host.traffic()
    }

    /// Сколько раз мир кого-то из гостей разошёлся с этим.
    pub fn repairs(&self) -> u32 {
        self.host.repairs()
    }
}
