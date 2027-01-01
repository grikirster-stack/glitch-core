//! Друг в открытом мире: шлёт свой ввод и играет те же ходы, что и хозяин.

use crate::{
    code::{Meal, Move, Past, Press},
    cushion::Cushion,
    kind, lot,
    packet::{Packet, Refusal},
    pipe::Pipe,
    report::Report,
    squeeze::unsqueeze,
    state::State,
    wire::{Post, Traffic, Wire},
    write, Next, BUILD, CHECK, SECOND,
};
use mur_glitch_core::{
    hero::Keys,
    world::{Command, GameWorld, Grip, Guest, Input, Pending},
};
use std::{collections::VecDeque, mem::replace, net::SocketAddr};

/// Стучимся раз в столько шагов и ждём ответа не дольше стольких.
const KNOCK: u32 = 15;
const ANSWER: u32 = 5 * SECOND;
/// Столько шагов хозяина не слышно — связь пропала.
const LOST: u32 = 10 * SECOND;
/// Больше стольких байт мир в дороге не занимает.
const LONGEST: usize = 1 << 24;
/// Дальше стольких шагов своего котика не угадываем: связь прервалась, пусть подождёт. Туннель домой отвечает за 20–27 шагов,
/// и ещё несколько ввод ждёт своей очереди у сервера.
const AHEAD: usize = 45;

/// Как идут дела.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Status {
    /// Хозяин ещё не ответил.
    Knocking,
    /// Мир в дороге: доля от нуля до единицы.
    Loading(f64),
    Playing,
    /// Хозяина не слышно столько секунд.
    Waiting(f64),
    Over(End),
}

/// Почему игра кончилась.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum End {
    /// Не ответил или пропал.
    Silent,
    /// Хозяин закрыл мир.
    Closed,
    Refused(Refusal),
}

#[derive(Clone, Copy, PartialEq)]
enum Stage {
    Knocking,
    Loading,
    Playing,
    Over(End),
}

enum Arrival {
    /// Номер последнего хода, который этот мир уже сыграл. `true` — [начинаем заново](kind::LAND).
    World(u64, Vec<u8>, bool),
    Turn(Move),
}

pub struct Visit {
    post: Post,
    host: SocketAddr,
    key: u32,
    me: Guest,
    /// Тайна профиля. Самой её не видит никто: каждый мир узнаёт только [свою](own_secret).
    secret: u64,
    session: u32,
    /// Пропуск на крыльце хозяина и какой это мир. Ноль — их ещё не дали.
    pass: u64,
    realm: u64,
    stage: Stage,
    /// Прежний мир сломался. Всё, что пришло для него, пропускаем: ждём тот, где всё начинается заново.
    is_lost: bool,
    /// Шагов без ответа.
    silence: u32,
    pipe: Pipe,
    past: Past,
    last: Press,
    /// Свой ввод, о котором хозяин ещё не сказал, что сыграл его. Первые `early` ноги уже прошли: хозяин не дождался их и
    /// повторил за котика сам.
    ahead: VecDeque<Pending>,
    early: usize,
    /// Сколько своего ввода уже отдано хозяину.
    told: u64,
    /// Что пришло, но ещё не сыграно, по порядку.
    line: VecDeque<Arrival>,
    /// Сколько ходов сыграть на этом шаге.
    due: usize,
    cushion: Cushion,
    /// Сколько ходов сыграл мир, и что ушло на последний.
    turn: u64,
    meals: Option<Vec<Meal>>,
    /// Что держит котик у хозяина и сколько ходов подряд тот повторял это, не дождавшись нового ввода.
    keys: Keys,
    owed: usize,
}

/// Ушёл, не попрощавшись, — хозяин ждал бы его ещё десять секунд.
impl Drop for Visit {
    fn drop(&mut self) {
        if matches!(self.stage, Stage::Loading | Stage::Playing) {
            self.leave();
        }
    }
}

/// Провод, на котором никого нет.
struct Silence;

impl Wire for Silence {
    fn send(&mut self, _: SocketAddr, _: &[u8]) {}

    fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
        None
    }
}

/// Тайна профиля для мира `realm`. По ней не узнать ни саму тайну, ни ту, что для другого мира.
fn own_secret(secret: u64, realm: u64) -> u64 {
    /// Ключ открыт: прячет не он, а сама тайна.
    const REALM: u64 = 0x6d75_722d_7265_616c;
    match secret {
        // У профиля тайны ещё нет.
        0 => 0,
        _ => crate::sip([secret, REALM], &realm.to_le_bytes()).max(1),
    }
}

impl Visit {
    /// Постучаться в мир по этому адресу.
    pub fn new(wire: Box<dyn Wire>, host: SocketAddr, me: Guest) -> Self {
        Self {
            post: Post::new(wire),
            host,
            key: 0,
            me,
            secret: 0,
            session: lot(),
            pass: 0,
            realm: 0,
            stage: Stage::Knocking,
            is_lost: false,
            silence: 0,
            pipe: Pipe::default(),
            past: Past::default(),
            last: Press::default(),
            ahead: VecDeque::new(),
            early: 0,
            told: 0,
            line: VecDeque::new(),
            due: 0,
            cushion: Cushion::default(),
            turn: 0,
            meals: None,
            keys: Keys::default(),
            owed: 0,
        }
    }

    /// Ключ из приглашения: без него в чужой дом не пускают.
    pub fn with_key(mut self, key: u32) -> Self {
        self.key = key;
        self
    }

    /// Тайна профиля. Без неё котика с этим номером откроет тот, кто придёт с ним первым.
    pub fn with_secret(mut self, secret: u64) -> Self {
        self.secret = secret;
        self
    }

    /// Постучаться снова, когда связь прервалась. Котик ждёт там, где стоял.
    pub fn again(&mut self, me: Guest) {
        (self.me, self.session, self.stage) = (me, lot(), Stage::Knocking);
        (self.pass, self.is_lost) = (0, false);
        (self.silence, self.due, self.turn) = (0, 0, 0);
        (self.pipe, self.past, self.last) = Default::default();
        (self.ahead, self.line) = Default::default();
        (self.cushion, self.meals) = Default::default();
        (self.keys, self.owed, self.early) = Default::default();
    }

    /// Мир сломался, и верить ему больше нельзя: пусть хозяин пришлёт свой. Связь та же, но дальше её ведёт тот, кто мира
    /// дождётся, а здесь она кончилась. `None` — играли не сейчас, и просить не о чем.
    pub fn lose_world(&mut self) -> Option<Self> {
        if self.stage != Stage::Playing {
            return None;
        }
        let silent = Self::new(Box::new(Silence), self.host, self.me.clone());
        let mut waiting = replace(self, silent);
        self.stage = Stage::Over(End::Closed);
        (waiting.stage, waiting.is_lost, waiting.due) = (Stage::Loading, true, 0);
        waiting.pipe.tell(kind::LOST, &[]);
        Some(waiting)
    }

    pub fn step(&mut self, input: Input, deeds: Vec<Command>) {
        if matches!(self.stage, Stage::Over(_)) {
            return;
        }
        self.listen();
        if self.hear().is_none() {
            self.stage = Stage::Over(End::Silent);
        }
        match self.stage {
            Stage::Over(_) => return,
            Stage::Knocking => {
                if self.silence.is_multiple_of(KNOCK) {
                    self.knock();
                }
            }
            Stage::Loading => {}
            Stage::Playing => {
                self.tell(input, deeds);
                self.due = self.pace();
            }
        }
        self.silence += 1;
        let patience = match self.stage {
            Stage::Knocking => ANSWER,
            _ => LOST,
        };
        if self.silence > patience {
            self.stage = Stage::Over(End::Silent);
        } else if self.stage != Stage::Knocking {
            let session = self.session;
            self.pipe.step(|ack, from, bytes| {
                let packet = Packet::Data {
                    session,
                    ack,
                    from,
                    bytes,
                };
                self.post.send(self.host, &packet);
            });
        }
    }

    fn knock(&mut self) {
        let knock = Packet::Knock {
            session: self.session,
            build: BUILD,
            key: self.key,
            pass: self.pass,
        };
        self.post.send(self.host, &knock);
    }

    fn listen(&mut self) {
        /// Пакетов за шаг.
        const POST: usize = 256;
        for _ in 0..POST {
            // Попрощались — дальше слушать нечего.
            if matches!(self.stage, Stage::Over(_)) {
                break;
            }
            let Some((_, packet)) = self.post.receive() else {
                break;
            };
            match Packet::unpack(&packet) {
                Some(Packet::Data {
                    session,
                    ack,
                    from,
                    bytes,
                }) if session == self.session => {
                    self.silence = 0;
                    if self.stage == Stage::Knocking {
                        self.stage = Stage::Loading;
                        let hello = (self.me.clone(), own_secret(self.secret, self.realm));
                        self.pipe.tell(kind::HELLO, &write(&hello));
                    }
                    self.pipe.accept(ack, from, bytes);
                }
                // Тот же пропуск ещё раз — это ответ на прежний стук, второй раз из-за него не стучимся.
                Some(Packet::Pass {
                    session,
                    pass,
                    realm,
                }) if session == self.session
                    && self.stage == Stage::Knocking
                    && self.pass != pass =>
                {
                    (self.pass, self.realm) = (pass, realm);
                    self.knock();
                }
                Some(Packet::No { session, why }) if session == self.session => {
                    self.stage = Stage::Over(End::Refused(why));
                }
                Some(Packet::Bye { session }) if session == self.session => {
                    self.stage = Stage::Over(End::Closed);
                }
                _ => {}
            }
        }
    }

    /// Разобрать, что пришло целиком. `None` — поток испорчен.
    fn hear(&mut self) -> Option<()> {
        for (kind, body) in self.pipe.heard(LONGEST)? {
            let arrival = match kind {
                kind::TURN => Arrival::Turn(self.past.decode(&body)?),
                kind::WORLD | kind::LAND => {
                    let mut body = &body[..];
                    let turn = u64::read(&mut body)?;
                    self.past = Past::read(&mut body)?;
                    Arrival::World(turn, unsqueeze(body)?, kind == kind::LAND)
                }
                _ => return None,
            };
            self.line.push_back(arrival);
        }
        Some(())
    }

    fn tell(&mut self, input: Input, deeds: Vec<Command>) {
        let press = Press::from(&input);
        let mut body = vec![0];
        body[0] = press.write_after(self.last, &mut body);
        if body[0] == 0 {
            body.clear();
        }
        self.pipe.tell(kind::INPUT, &body);
        let held = deeds.iter().rev().find_map(Grip::of);
        for deed in deeds {
            self.pipe.tell(kind::DEED, &write(&deed));
        }
        self.last = press;
        self.told += 1;
        self.ahead.push_back(Pending {
            number: self.told,
            input: press.into(),
            held,
            is_walked: false,
        });
        self.make_up();
    }

    /// Хозяин не дождался ввода, и котик делал то же, что раньше. Такой же ввод, который придёт следом, он сочтёт
    /// сыгранным ([`Friend::act`](crate::host)), поэтому второй раз ноги его не играют. А лапам он ещё предстоит.
    fn make_up(&mut self) {
        while self.owed > 0 {
            match self.ahead.get_mut(self.early) {
                Some(next) if next.input.keys == self.keys => {
                    next.is_walked = true;
                    self.owed -= 1;
                    self.early += 1;
                }
                Some(_) => self.owed = 0,
                None => break,
            }
        }
    }

    /// Пожаловаться серверу. Пока мира нет, жаловаться не на что.
    pub fn report(&mut self, report: &Report) {
        if self.stage == Stage::Playing {
            self.pipe.tell(kind::REPORT, &write(report));
        }
    }

    /// Сколько ходов сыграть сейчас. Обычно один, а отстал — догоняем.
    fn pace(&mut self) -> usize {
        let turns = |arrival: &&Arrival| matches!(arrival, Arrival::Turn(_));
        let waiting = self.line.iter().filter(turns).count();
        let Some(left) = waiting.checked_sub(1) else {
            self.cushion.starve();
            return 0;
        };
        1 + match left {
            40.. => 7,
            // Меньше оставить — и на слабом Wi-Fi мир замирал бы трижды в секунду.
            10.. => 1,
            _ => self.cushion.spare(left, 1),
        }
    }

    pub fn due(&mut self) -> Option<Next> {
        while self.is_lost && !matches!(self.line.front()?, Arrival::World(.., true)) {
            self.line.pop_front();
        }
        if matches!(self.line.front()?, Arrival::Turn(_)) && self.due == 0 {
            return None;
        }
        Some(match self.line.pop_front()? {
            Arrival::World(turn, bytes, is_moved) => {
                (self.turn, self.stage, self.is_lost) = (turn, Stage::Playing, false);
                if is_moved {
                    // Что нажато в прежнем мире, хозяин выбросил. Новое он ждёт с этого места.
                    (self.meals, self.cushion) = Default::default();
                    (self.keys, self.owed, self.early) = Default::default();
                    self.ahead.clear();
                    self.pipe.tell(kind::SETTLED, &[]);
                }
                Next::World(bytes)
            }
            Arrival::Turn(Move { turn, meals }) => {
                self.due -= 1;
                self.turn += 1;
                self.meals = Some(meals);
                Next::Turn(turn)
            }
        })
    }

    pub fn played(&mut self, world: &mut GameWorld) {
        let Some(meals) = self.meals.take() else {
            return;
        };
        let seat = world.seat_of(self.me.uid);
        let meal = seat.and_then(|seat| meals.get(seat)).copied();
        let Meal { eaten, is_late } = meal.unwrap_or(Meal::AT_HOME);
        self.owed = if is_late { self.owed + 1 } else { 0 };
        let eaten = usize::try_from(eaten).unwrap_or(usize::MAX);
        let eaten = eaten.min(self.ahead.len());
        if let Some(last) = self.ahead.drain(..eaten).next_back() {
            self.keys = last.input.keys;
        }
        self.early = self.early.saturating_sub(eaten);
        self.make_up();
        if self.turn.is_multiple_of(CHECK) {
            world.share_turn();
            let check = (self.turn, world.digest());
            self.pipe.tell(kind::DIGEST, &write(&check));
        }
    }

    pub fn ahead(&self) -> impl Iterator<Item = &Pending> {
        self.ahead.iter().take(self.early + AHEAD)
    }

    pub fn uid(&self) -> i64 {
        self.me.uid
    }

    pub fn host(&self) -> SocketAddr {
        self.host
    }

    pub fn status(&self) -> Status {
        match self.stage {
            Stage::Knocking => Status::Knocking,
            Stage::Loading => Status::Loading(self.pipe.progress().min(1.)),
            Stage::Playing if self.silence > SECOND => {
                Status::Waiting(f64::from(self.silence) / f64::from(SECOND))
            }
            Stage::Playing => Status::Playing,
            Stage::Over(end) => Status::Over(end),
        }
    }

    /// Сколько секунд идёт пакет туда и обратно.
    pub fn lag(&self) -> f64 {
        self.pipe.lag / f64::from(SECOND)
    }

    pub fn leave(&mut self) {
        let session = self.session;
        // Пакет может и потеряться.
        for _ in 0..3 {
            self.post.send(self.host, &Packet::Bye { session });
        }
        self.stage = Stage::Over(End::Closed);
    }

    pub fn traffic(&self) -> Traffic {
        self.post.traffic
    }
}
