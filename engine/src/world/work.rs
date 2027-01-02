//! Рабочие места хозяйства (docs/workers.md): расколдованный котик остаётся жить у постройки и работает
//! (scripts/machines/workplace.gd, scripts/world/workers.gd). Дело задаёт сама постройка, рыбку за смену
//! котик берёт из копилки, ночью спит. Нет дела — уходит на свободное место, где оно есть.

mod basket;
mod bench;
mod board;
mod cart;
mod chain;
mod crew;
mod freight;
mod guard;
mod household;
pub mod links;
mod lumber;
mod mail;
mod market;
mod needs;
mod orders;
mod pail;
mod paper;
mod path;
mod rod;
mod sample;
mod school;
mod stall;
pub mod words;

pub use basket::Basket;
pub use bench::Bench;
pub use board::{Board, Deal, Entry, Mark, Rank, Row, Section, Stamp, Tone};
pub(super) use cart::takes_cargo;
pub use cart::Cart;
pub use crew::Crew;
pub(super) use crew::Taught;
pub use guard::{Guard, RING};
pub use household::Household;
pub use lumber::Lumber;
pub use mail::{Address, Offer, Pad, Parcel, Service};
pub use market::{halves, stars, Ware, STARS};
pub(super) use needs::{Lack, Need};
pub use orders::{Order, Orders};
pub use pail::{Pail, Zone};
pub use paper::{Outing, Share, Yield};
pub(super) use paper::{Paper, TURN};
pub(super) use path::Ground;
pub use rod::{Cast, Rod, SPLASH};
pub(super) use school::Feast;
pub use stall::{Guest, Lane, Spot, Stall, Step, Trade, GUESTS};

use super::{Building, Cell, GameWorld, Work, STEP};
use crate::{
    beams::{Device, BLUE, GREEN, RED},
    body::{cell_of, center, TILE},
    canvas::Rect,
    catalog::{
        balance::{
            WORKER_NIGHT_PAY, WORKER_PAY, WORKER_PAY_CHECK, WORKER_SKILL_PRICE, WORKER_SKILL_SPEED,
            WORKER_STEP, WORKER_SWITCH_WAIT, WORK_CHEST_CELLS, WORK_SHORT_JOB,
        },
        Catalog, Item, Machine as Kind,
    },
    godot::Variant,
    inventory::{self, Stack},
    math::{round, Vec2},
    sound::Sound,
    state::State,
};
use alloc::{format, string::String, vec::Vec};
use core::mem::replace;

/// Имён у работников столько.
const NAMES: usize = words::NAMES.len();
/// Звёзд у мастера.
const MASTER: u8 = WORKER_SKILL_PRICE.len() as u8;
/// Где работник стоит у своего места: ноги, точек от середины клетки. Мастер — чуть дальше, лицом к
/// верстаку.
const HOME: Vec2 = Vec2 { x: -11., y: 8. };
const BY_BENCH: Vec2 = Vec2 { x: -15., y: 8. };
/// Рамка котика от его ног: по ней на него показывают.
const BODY: Rect = Rect::new(-8., -30., 16., 30.);
/// Столько букв ника помнит постройка.
const NICK: usize = 24;
/// Пока работник не простоял на смене столько секунд, о простое судить рано.
const SHIFT_MIN: f64 = 20.;

/// Чем работник занят (`Workplace.St`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Duty {
    /// Места никто не занял.
    #[default]
    Vacant,
    /// Стоит у места: переводит дух между ходками или ждёт, и вот чего.
    Idle,
    /// Ушёл за делом.
    Works,
    /// Ждёт рыбку за смену.
    Hungry,
    Sleeps,
    /// Идёт сюда с прежнего места.
    Comes,
}

/// Почему работник стоит (`Workplace.Why`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Why {
    /// Нет рыбки за смену.
    NoPay,
    NoChest,
    ChestFull,
    NoTarget,
    NoSource,
    Nothing,
    /// Заказано в ящике рядом, и там этого уже столько, сколько просили.
    Done,
    /// Сундук чужой.
    Locked,
    /// Светит красный луч.
    Stop,
}

/// Котик на рабочем месте. Имя, звёзды и оплаченная смена ходят с ним с места на место.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Worker {
    /// Номер имени.
    pub name: u8,
    /// Звёзды учёбы: с каждой ходка быстрее, а мастер ночью под белым лучом работает даром.
    pub stars: u8,
    /// Смена, за которую он уже получил рыбку, и смена, чья ночь оплачена.
    paid: i64,
    night: i64,
}

/// Где работник сейчас и как стоит. Это видно в кадре.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Stand {
    /// Ноги, точек от середины места.
    pub at: Vec2,
    pub facing: i32,
    pub walks: bool,
    /// Дороги нет: он идёт напрямик, сквозь камень — «дымовым шагом».
    pub smokes: bool,
    /// Лезет по стене.
    pub climbs: bool,
    /// Цель позади: идёт обратно, с добычей или с пустой тележкой.
    pub returns: bool,
}

const AT_HOME: Stand = Stand {
    at: HOME,
    facing: 1,
    walks: false,
    smokes: false,
    climbs: false,
    returns: false,
};

/// Дело места.
#[derive(Clone, Debug, PartialEq, State)]
pub enum Job {
    Basket(Basket),
    Cart(Cart),
    Bench(Bench),
    Lumber(Lumber),
    /// Носильщик при ящике заказа.
    Box(Orders),
    Rod(Rod),
    Guard(Guard),
    /// Продавец за прилавком.
    Stall(Stall),
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Workplace {
    /// Кто поставил. `None` — место ничьё.
    pub owner: Option<i64>,
    pub nick: String,
    pub worker: Option<Worker>,
    pub duty: Duty,
    pub why: Option<Why>,
    /// Сколько вещей он перенёс за смену и за какую.
    pub moved: i64,
    moved_day: i64,
    pub job: Job,
    pub stand: Stand,
    /// Куда смотрел, когда последний раз шёл вбок: по стене он лезет так же.
    face: i32,
    /// Сердечко над котиком, секунд.
    pub joy: f64,
    /// Куда он идёт: клетка от места, дорога туда и длина её по точкам.
    trip: (i32, i32),
    road: Vec<Cell>,
    /// Сколько секунд осталось до конца ходки и сколько она длится.
    timer: f64,
    span: f64,
    /// Половина ходки пройдена, цель позади.
    turned: bool,
    /// Когда снова заглянет в копилку.
    pay_wait: f64,
    /// Чего месту не хватает, пока хозяин этого не поставит: за такую смену рыбку не берут.
    lacks: Option<Why>,
    /// В какую смену он уже просил рыбку.
    begged: i64,
    /// Сколько секунд у работника нет дела и сколько он тут уже стоит.
    idle: f64,
    watch: f64,
    /// Сколько секунд дело ждёт работника и когда проверить снова.
    want: f64,
    want_wait: f64,
    /// Почему ночью под белым лучом всё равно спят.
    night_why: Option<Why>,
    shift: Shift,
}

/// Сколько секунд этой смены у места был работник и сколько из них он простоял без дела.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Shift {
    day: i64,
    awake: f64,
    idle: f64,
}

/// Хозяин из записи постройки. `None` — ничья.
pub(super) fn owner_of(saved: &Variant) -> Option<i64> {
    Some(saved.int("owner_uid", -1)).filter(|&owner| owner >= 0)
}

fn nick_of(saved: &Variant) -> String {
    saved.text("owner_nick", "").chars().take(NICK).collect()
}

/// Слова файла о постройке, у которой есть хозяин.
fn save_owner(file: &mut Variant, owner: Option<i64>, nick: &str) {
    file.set_or_drop("owner_uid", owner);
    file.set("owner_nick", nick);
}

impl Worker {
    fn new(name: i64, paid: i64, stars: i64) -> Self {
        Self {
            name: name.rem_euclid(NAMES as i64) as u8,
            stars: stars.clamp(0, MASTER.into()) as u8,
            paid,
            night: -1,
        }
    }

    pub fn is_master(&self) -> bool {
        self.stars >= MASTER
    }
}

impl Workplace {
    /// `None` — постройка не рабочее место.
    pub(super) fn read(kind: Kind, saved: &Variant, catalog: &Catalog) -> Option<Self> {
        let job = match kind {
            Kind::Basket => Job::Basket(Basket::default()),
            Kind::Cart => Job::Cart(Cart::read(saved)),
            Kind::Bench => Job::Bench(Bench::read(saved)),
            Kind::Lumber => Job::Lumber(Lumber::default()),
            Kind::OrderBox => Job::Box(Orders::read(saved, catalog)),
            Kind::Rod => Job::Rod(Rod::read(saved)),
            Kind::Guard => Job::Guard(Guard::default()),
            Kind::Stall => Job::Stall(Stall::read(saved)),
            _ => return None,
        };
        let known = saved.get(who(&job));
        let known = known.filter(|worker| worker.as_dictionary().is_some());
        let worker = known.map(|saved| Worker {
            night: saved.int("night", -1),
            ..Worker::new(
                saved.int("name", 0),
                saved.int("paid", -1),
                saved.int("skill", 0),
            )
        });
        let count = |key, other| known.map_or(other, |saved| saved.int(key, other));
        let mut place = Self {
            owner: owner_of(saved),
            nick: nick_of(saved),
            worker,
            duty: if worker.is_some() {
                Duty::Idle
            } else {
                Duty::Vacant
            },
            why: None,
            moved: count("moved", 0).clamp(0, 9999),
            moved_day: count("day", -1),
            job,
            stand: AT_HOME,
            face: 1,
            joy: 0.,
            trip: (0, 0),
            road: Vec::new(),
            timer: 0.,
            span: 1.,
            turned: false,
            pay_wait: 0.,
            lacks: None,
            begged: -1,
            idle: 0.,
            watch: 0.,
            want: 0.,
            want_wait: 0.,
            night_why: None,
            shift: Shift::default(),
        };
        if place.has_catch() {
            place.timer = 1.;
        }
        Some(place)
    }

    /// Рыбак из файла держит рыбку: прежней ходки больше нет, и сначала он отнесёт улов.
    pub(super) fn has_catch(&self) -> bool {
        self.worker.is_some() && matches!(&self.job, Job::Rod(rod) if rod.carries)
    }

    pub(super) fn save(&self, file: &mut Variant, day: i64) {
        let is_box = matches!(self.job, Job::Box(_));
        if !is_box {
            save_owner(file, self.owner, &self.nick);
        }
        let worker = self.worker.map(|worker| {
            let mut saved = Variant::Nil;
            saved.set("name", worker.name);
            saved.set("paid", worker.paid);
            saved.set("moved", self.moved);
            saved.set("day", self.moved_day);
            saved.set("skill", worker.stars);
            // Оплаченную ночь носильщика игра не пишет, а продавец ночью не работает.
            let is_day = is_box || matches!(self.job, Job::Stall(_));
            let night = Some(worker.night).filter(|&night| night == day && !is_day);
            saved.set_or_drop("night", night);
            saved
        });
        file.set_or_drop(who(&self.job), worker);
        match &self.job {
            Job::Cart(cart) => cart.save(file),
            Job::Bench(bench) => bench.save(file),
            Job::Box(orders) => orders.save(file),
            Job::Rod(rod) => rod.save(file),
            Job::Stall(stall) => stall.save(file),
            Job::Basket(_) | Job::Lumber(_) | Job::Guard(_) => {}
        }
    }

    /// Рабочее место в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> [f64; 23] {
        let why = |why: Option<Why>| why.map_or(0, |why| why as u8 + 1).into();
        let day = |day: i64| day as f64;
        let cargo = self.cargo();
        let only = match &self.job {
            Job::Cart(cart) => cart.only.0,
            Job::Bench(bench) => bench.sample.0,
            _ => 0,
        };
        let worker = self.worker.as_ref();
        [
            f64::from(self.duty as u8),
            why(self.why),
            day(self.moved),
            day(self.moved_day),
            self.trip.0.into(),
            self.trip.1.into(),
            self.timer,
            self.span,
            u8::from(self.turned).into(),
            self.pay_wait,
            why(self.lacks),
            day(self.begged),
            self.idle,
            self.watch,
            self.want,
            self.want_wait,
            why(self.night_why),
            self.joy,
            cargo.item.0.into(),
            cargo.count.into(),
            only.into(),
            day(worker.map_or(-1, |worker| worker.paid)),
            day(worker.map_or(-1, |worker| worker.night)),
        ]
    }

    /// Своё у верстака, пенька, ящика заказа, удочки, поста и прилавка: по этим числам их тоже сверяют с
    /// игрой.
    pub fn details(&self) -> Vec<i64> {
        match &self.job {
            Job::Bench(bench) => bench.numbers(),
            Job::Lumber(lumber) => {
                let row = |parcel: &Stack| [parcel.item.0.into(), parcel.count.into()];
                lumber.cargo.iter().flat_map(row).collect()
            }
            Job::Box(orders) => orders.numbers(),
            Job::Rod(rod) => rod.numbers().to_vec(),
            Job::Guard(guard) => guard.numbers().to_vec(),
            Job::Stall(stall) => stall.numbers(),
            Job::Basket(_) | Job::Cart(_) => Vec::new(),
        }
    }

    /// Слушается ли место игрока с этим номером: своё или ничьё.
    pub fn is_ours(&self, uid: i64) -> bool {
        self.owner.is_none_or(|owner| owner == uid)
    }

    /// Во сколько раз быстрее ходит учёный котик.
    fn haste(&self) -> f64 {
        let stars = match &self.job {
            Job::Rod(rod) if !rod.may_hurry() => 0,
            _ => self.worker.map_or(0, |worker| worker.stars),
        };
        1. + WORKER_SKILL_SPEED * f64::from(stars)
    }

    /// Сколько процентов смены работник простоял без дела. `None` — судить рано. О стороже, носильщике
    /// и продавце так не судят: ждать — их работа.
    fn idle_share(&self, day: i64) -> Option<i32> {
        let Shift { awake, idle, .. } = self.shift;
        let is_known = self.worker.is_some() && self.shift.day == day && awake >= SHIFT_MIN;
        is_known.then(|| round(100. * idle / awake).clamp(0, 100))
    }

    /// Доля ходки.
    fn share(&self) -> f64 {
        (1. - self.timer / self.span.max(0.1)).clamp(0., 1.)
    }

    /// Что у котика в лапах.
    pub fn cargo(&self) -> Stack {
        match &self.job {
            Job::Basket(basket) => basket.cargo,
            Job::Cart(cart) => cart.cargo,
            Job::Lumber(lumber) => lumber.cargo.first().copied().unwrap_or_default(),
            Job::Box(orders) => orders.cargo,
            Job::Bench(_) | Job::Guard(_) | Job::Rod(_) | Job::Stall(_) => Stack::EMPTY,
        }
    }

    /// Берут ли сюда котика (`Workplace.open_for_hire`). Носильщику нужен ящик хозяина с заказом.
    fn is_hiring(&self) -> bool {
        match &self.job {
            Job::Box(orders) => self.owner.is_some() && !orders.is_empty(),
            Job::Stall(stall) => self.owner.is_some() && stall.is_hiring(),
            _ => true,
        }
    }

    /// Где его ноги, точек от середины места. Дорога кончается у стоянки, а мастер встаёт к верстаку, и
    /// рыбак — за удочку, со стороны берега.
    pub fn feet(&self) -> Vec2 {
        match self.job {
            Job::Bench(_) if !self.stand.walks => BY_BENCH,
            Job::Rod(rod) if !self.stand.walks => Vec2 {
                x: if rod.water.0 < 0 { 12. } else { -12. },
                ..HOME
            },
            _ => self.stand.at,
        }
    }

    /// Стоит ли работник у места: ждёт, отдыхает, спит или рыбачит.
    fn is_home(&self) -> bool {
        self.worker.is_some() && self.duty != Duty::Comes && !self.is_away()
    }

    /// В ходке ли он. Мастер, рыбак и продавец от места не отходят.
    fn is_away(&self) -> bool {
        let stays = matches!(self.job, Job::Bench(_) | Job::Rod(_) | Job::Stall(_));
        self.duty == Duty::Works && self.trip != (0, 0) && !stays
    }

    /// Где работник и как он там стоит (`Workplace.worker_spot`).
    fn place_worker(&mut self) -> Stand {
        let stand = self.follow_road();
        let Job::Stall(stall) = &self.job else {
            return stand;
        };
        let counter = stall.counter();
        if stand.walks {
            // Дорога кончается у стоянки, а продавцу надо за стойку: последние шаги — туда.
            let at = stand.at + (counter - HOME) * self.share();
            Stand {
                at: at.rounded(),
                ..stand
            }
        } else {
            Stand {
                at: counter,
                facing: stall.side,
                ..stand
            }
        }
    }

    /// Точка дороги, до которой он дошёл.
    fn follow_road(&mut self) -> Stand {
        let home = Stand {
            returns: self.duty == Duty::Works && self.share() >= 0.5,
            ..AT_HOME
        };
        let away = match self.duty {
            Duty::Works if self.is_away() => 1. - (self.share() * 2. - 1.).abs(),
            Duty::Comes => 1. - self.share(),
            _ => return home,
        };
        let turn = if self.duty == Duty::Comes || home.returns {
            -1
        } else {
            1
        };
        let point = |cell: &Cell| {
            Vec2::new(
                f64::from(cell.x) * TILE,
                f64::from(cell.y) * TILE + HOME.y(),
            )
        };
        // Дорога в клетках от места, а начинается она от стоянки.
        let mut points: Vec<Vec2> = self.road.iter().map(point).collect();
        if let Some(first) = points.first_mut() {
            *first = HOME;
        }
        let length: f64 = points
            .windows(2)
            .map(|leg| leg[1].distance_to(leg[0]))
            .sum();
        if points.len() < 2 || length <= 0. {
            let (x, y) = self.trip;
            let far = Vec2::new(x.into(), y.into()) * TILE * away;
            return Stand {
                at: (HOME + far).rounded(),
                facing: if x == 0 { 1 } else { x.signum() } * turn,
                walks: true,
                smokes: true,
                ..home
            };
        }
        let want = length * away.clamp(0., 1.);
        let mut run = 0.;
        let mut stand = Stand {
            at: *points.last().unwrap_or(&HOME),
            facing: self.face,
            walks: true,
            ..home
        };
        let last = points.len() - 1;
        for (i, leg) in points.windows(2).enumerate() {
            let step = leg[1].distance_to(leg[0]);
            if run + step >= want || i + 1 == last {
                stand.at = leg[0].lerp(leg[1], ((want - run) / step.max(0.001)).clamp(0., 1.));
                let ahead = leg[1].x() - leg[0].x();
                stand.climbs = ahead.abs() <= 0.5;
                if !stand.climbs {
                    self.face = if ahead > 0. { turn } else { -turn };
                    stand.facing = self.face;
                }
                break;
            }
            run += step;
        }
        stand.at = stand.at.rounded();
        stand
    }
}

/// Сколько груза котолёта придержано в этом сундуке.
fn held_in(held: &[(usize, u32)], chest: usize) -> u32 {
    let mut held = held.iter().filter(|(n, _)| *n == chest);
    held.next().map_or(0, |&(_, count)| count)
}

/// Сколько клеток между постройками по дальней оси.
fn gap(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs().max((a.y - b.y).abs())
}

/// Под каким именем в файле лежит работник.
fn who(job: &Job) -> &'static str {
    match job {
        Job::Box(_) => "carrier",
        Job::Stall(_) => "seller",
        _ => "worker",
    }
}

impl GameWorld {
    /// Рабочее место под этим номером постройки.
    pub fn workplace(&self, i: usize) -> Option<&Workplace> {
        match &self.buildings.get(i)?.work {
            Work::Place(place) => Some(place),
            _ => None,
        }
    }

    /// Клетка, на которую показывают. Точка на работнике — это его место: котик крупнее и заметнее
    /// самой корзины (`Player._aim_cell`).
    pub fn aim_cell(&self, at: Vec2) -> Cell {
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        if self.building_at(cell).is_some() {
            return cell;
        }
        let around = (y - 1..=y + 2).flat_map(|y| (x - 2..=x + 2).map(move |x| Cell { x, y }));
        let mut near = around.filter(|&cell| self.building_at(cell).is_some());
        let stands = |&Cell { x, y }: &Cell| {
            let place = self.building_at(Cell { x, y });
            let place = place.and_then(|i| self.workplace(i));
            place.is_some_and(|place| {
                let from = at - (center((x, y)) + place.feet());
                place.is_home() && BODY.contains(from.x, from.y)
            })
        };
        near.find(stands).unwrap_or(cell)
    }

    /// В камне ли работник. Дороги нет — он идёт к цели напрямик, «дымовым шагом», а у верстака
    /// бывает стена там, где мастер встаёт. Дверь домика — не стена: её он открывает.
    pub fn is_worker_inside(&self, i: usize) -> bool {
        let busy = |place: &&Workplace| matches!(place.duty, Duty::Works | Duty::Comes);
        let Some(place) = self.workplace(i).filter(busy) else {
            return false;
        };
        let Cell { x, y } = self.buildings[i].cell;
        let (x, y) = cell_of((center((x, y)) + place.feet()).offset(0., -6.));
        !Ground(&self.cells).is_open(Cell { x, y })
    }

    /// Рабочее место с работником или копилка другого котика: такую постройку не забрать.
    pub(super) fn is_strangers(&self, i: usize) -> bool {
        let stranger = |owner: Option<i64>| owner.is_some_and(|owner| owner != self.uid);
        match &self.buildings[i].work {
            Work::Place(place) if matches!(place.job, Job::Box(_)) => false,
            Work::Place(place) if matches!(place.job, Job::Stall(_)) => stranger(place.owner),
            Work::Place(place) => place.worker.is_some() && stranger(place.owner),
            Work::Pail(pail) => stranger(pail.owner),
            Work::Mail(pad) => stranger(pad.owner),
            _ => self.rental_boss(i).is_some_and(|who| who != self.seated()),
        }
    }

    fn place_mut(&mut self, i: usize) -> &mut Workplace {
        match &mut self.buildings[i].work {
            Work::Place(place) => place,
            other => unreachable!("не рабочее место: {other:?}"),
        }
    }

    fn place(&self, i: usize) -> &Workplace {
        self.workplace(i).expect("рабочее место")
    }

    fn is_hiring(&self, i: usize) -> bool {
        self.workplace(i).is_some_and(Workplace::is_hiring)
    }

    /// Доля ходки на постройке. У ящика заказа и прилавка она своя, работник её не трогает.
    fn show_progress(&mut self, i: usize, share: f64) {
        if !matches!(self.place(i).job, Job::Box(_) | Job::Stall(_)) {
            self.buildings[i].progress = share;
        }
    }

    /// Сказать хозяину. Он не в игре — говорить некому.
    pub(super) fn tell(&mut self, owner: Option<i64>, words: String) {
        if let Some(who) = owner.and_then(|uid| self.seat_of(uid)) {
            self.as_cat(who, |world| world.said.push(words));
        }
    }

    /// Нанять сюда соседа по ярмарке с таким именем. За эту смену он рыбку ещё не брал (`FairYards._hire`).
    pub(super) fn staff(&mut self, i: usize, name: i64) {
        let paid = self.clock.day - 1;
        self.place_mut(i).worker = Some(Worker::new(name, paid, 0));
        self.settle(i);
    }

    // ------------------------------------------------------------------ СВЕТ

    /// Приказ луча (ADR-036): [`RED`] — «стой», [`GREEN`] — «сюда», [`BLUE`] — сильный белый,
    /// ночная смена.
    pub fn order(&self, i: usize) -> u8 {
        let heard = match self.buildings[i].kind {
            Kind::Guard => 0,
            // Покупатели ночью спят, и ночной смены за прилавком нет.
            Kind::Stall => RED | GREEN,
            _ => RED | GREEN | BLUE,
        };
        match self.beams.placed()[i].device {
            Device::Order(seen) => seen.last & heard,
            _ => 0,
        }
    }

    /// Продавец очередь не бросит: красный луч закрывает прилавок только для новых.
    fn told_stop(&self, i: usize) -> bool {
        let has_queue = self.stall(i).is_some_and(|stall| stall.waiting().is_some());
        self.order(i) & RED != 0 && !has_queue
    }

    fn told_call(&self, i: usize) -> bool {
        self.order(i) & (GREEN | RED) == GREEN
    }

    fn told_night(&self, i: usize) -> bool {
        self.order(i) & (BLUE | RED) == BLUE
    }

    /// Не может ли дело тут подождать: сюда велел светом хозяин, или у покупателя без него кончается
    /// терпение.
    fn is_urgent(&self, i: usize) -> bool {
        self.told_call(i) || self.stall(i).is_some_and(Stall::is_urgent)
    }

    // ------------------------------------------------------------------ РАБОТНИК

    /// Шаг рабочего места (`Workplace._process`).
    pub(super) fn run_place(&mut self, i: usize) {
        match self.place(i).job {
            Job::Bench(_) => self.return_parts(i),
            Job::Box(_) => self.run_box(i),
            Job::Rod(_) => self.save_catch(i),
            Job::Stall(_) => self.run_stall(i),
            _ => {}
        }
        self.run_worker(i);
        match self.place(i).job {
            Job::Rod(_) => self.watch_float(i),
            Job::Guard(_) => self.tend_lantern(i),
            _ => {}
        }
    }

    fn run_worker(&mut self, i: usize) {
        let day = self.clock.day;
        self.buildings[i].work_time += STEP;
        let place = self.place_mut(i);
        place.joy = (place.joy - STEP).max(0.);
        if place.worker.is_none() {
            return self.watch_vacancy(i);
        }
        if place.moved_day != day {
            (place.moved_day, place.moved) = (day, 0);
        }
        if self.sleeps(i) {
            self.try_night(i);
        }
        if self.sleeps(i) {
            let shown = self.told_night(i);
            let place = self.place_mut(i);
            let why = place.night_why.filter(|_| shown);
            if place.duty != Duty::Sleeps {
                place.trip = (0, 0);
                self.show_progress(i, 0.);
            }
            return self.turn_to(i, Duty::Sleeps, why);
        }
        self.note_shift(i);
        if !self.is_paid(i) && !self.ask_pay(i) {
            return;
        }
        if matches!(self.place(i).duty, Duty::Sleeps | Duty::Hungry) {
            self.settle(i);
        }
        let place = self.place_mut(i);
        place.timer -= STEP;
        let (share, over) = (place.share(), place.timer <= 0.);
        if place.duty == Duty::Comes {
            self.show_progress(i, share);
            if over {
                self.settle(i);
                self.place_mut(i).timer = 0.2;
            }
            return;
        }
        place.watch += STEP;
        if place.duty == Duty::Works {
            let arrives = !place.turned && share >= 0.5;
            place.turned |= arrives;
            self.show_progress(i, share);
            if arrives {
                self.arrive(i);
            }
            if over {
                self.bring_home(i);
                self.settle(i);
                self.place_mut(i).idle = 0.;
                self.after_trip(i);
            }
        } else if over {
            place.timer = 1.;
            self.look_for_work(i);
        }
    }

    /// Время работника в счёт простоя. Ходка и дорога сюда — дело, а красный луч — воля хозяина.
    fn note_shift(&mut self, i: usize) {
        let day = self.clock.day;
        let waits = matches!(
            self.place(i).job,
            Job::Box(_) | Job::Guard(_) | Job::Stall(_)
        );
        if waits || self.clock.is_night() || self.told_stop(i) {
            return;
        }
        let place = self.place_mut(i);
        if place.shift.day != day {
            place.shift = Shift {
                day,
                ..Shift::default()
            };
        }
        place.shift.awake += STEP;
        if place.duty == Duty::Hungry || place.duty == Duty::Idle && place.why.is_some() {
            place.shift.idle += STEP;
        }
    }

    /// Секунда передышки прошла: за дело, а нет его — подождать и уйти туда, где оно есть.
    fn look_for_work(&mut self, i: usize) {
        if self.told_stop(i) {
            self.turn_to(i, Duty::Idle, Some(Why::Stop));
        } else {
            self.start_trip(i);
        }
        let place = self.place_mut(i);
        if place.duty != Duty::Idle || place.why.is_none() {
            place.idle = 0.;
            return;
        }
        place.idle += 1.;
        let bored = place.idle >= WORKER_SWITCH_WAIT;
        if self.answer_call(i) || bored && self.reassign(i, 0.) {
            self.place_mut(i).idle = 0.;
        }
    }

    /// Свободное место раз в секунду смотрит, ждёт ли тут дело работника.
    fn watch_vacancy(&mut self, i: usize) {
        if self.place(i).owner.is_none() || !self.joins_pool(i) {
            return;
        }
        let place = self.place_mut(i);
        place.want_wait -= STEP;
        if place.want_wait > 0. {
            return;
        }
        place.want_wait = 1.;
        let waits = self.job_why(i).is_none();
        let place = self.place_mut(i);
        place.want = if waits { place.want + 1. } else { 0. };
    }

    fn turn_to(&mut self, i: usize, duty: Duty, why: Option<Why>) {
        let place = self.place(i);
        if place.duty == Duty::Works && duty != Duty::Works {
            // Ходку прервали закат или погасший луч: ноша не пропадает.
            match place.job {
                Job::Bench(_) => self.drop_craft(i),
                Job::Box(_) => self.drop_errand(i, false),
                _ if place.cargo().is_empty() => {}
                _ => self.bring_home(i),
            }
        }
        let place = self.place_mut(i);
        (place.duty, place.why) = (duty, why);
    }

    /// Встал у места, через секунду возьмётся за дело.
    fn settle(&mut self, i: usize) {
        self.show_progress(i, 0.);
        let place = self.place_mut(i);
        place.timer = 1.;
        place.trip = (0, 0);
        place.road.clear();
        self.turn_to(i, Duty::Idle, None);
    }

    /// Уйти к клетке в стольких клетках отсюда. Возвращает, сколько клеток в дороге, 0 — её нет.
    fn set_out(&mut self, i: usize, trip: (i32, i32)) -> usize {
        let from @ Cell { x, y } = self.buildings[i].cell;
        let to = Cell {
            x: x + trip.0,
            y: y + trip.1,
        };
        let road = Ground(&self.cells).road(from, to).into_iter();
        let road = road.map(|cell| Cell {
            x: cell.x - x,
            y: cell.y - y,
        });
        let road = if trip == (0, 0) {
            Vec::new()
        } else {
            road.collect()
        };
        let place = self.place_mut(i);
        place.trip = trip;
        place.road = road;
        place.road.len().saturating_sub(1)
    }

    /// Сколько длится дело, которое при игроке идёт столько секунд. Без него смена короче, а наработать
    /// котики должны не меньше.
    fn long_job(&self, seconds: f64) -> f64 {
        if self.on_paper {
            WORK_SHORT_JOB
        } else {
            seconds
        }
    }

    /// Ходка займёт столько секунд, у учёного — меньше.
    fn leave(&mut self, i: usize, seconds: f64) {
        self.show_progress(i, 0.);
        let place = self.place_mut(i);
        place.span = (seconds / place.haste()).max(0.5);
        place.timer = place.span;
        place.turned = false;
        self.turn_to(i, Duty::Works, None);
    }

    /// Спит ли работник: сторож — днём, остальные — ночью, кроме тех, кому за неё уплачено.
    fn sleeps(&self, i: usize) -> bool {
        let is_night = self.clock.is_night();
        if let Job::Guard(_) = self.place(i).job {
            return !is_night;
        }
        let night = self.place(i).worker.map(|worker| worker.night);
        let on = night == Some(self.clock.day) && self.told_night(i);
        is_night && !on
    }

    // ------------------------------------------------------------------ РЫБКА ЗА СМЕНУ

    pub(super) fn is_paid(&self, i: usize) -> bool {
        let paid = self.place(i).worker.map(|worker| worker.paid);
        paid == Some(self.clock.day)
    }

    /// Заглянуть в копилку. `false` — рыбки за смену нет или она не нужна, пока тут нечего делать.
    fn ask_pay(&mut self, i: usize) -> bool {
        let place = self.place_mut(i);
        place.pay_wait -= STEP;
        if place.pay_wait <= 0. {
            place.pay_wait = WORKER_PAY_CHECK;
            if self.leave_zoneless(i) {
                return false;
            }
            let lacks = if self.told_stop(i) {
                Some(Why::Stop)
            } else {
                self.setup_missing(i)
            };
            self.place_mut(i).lacks = lacks;
            if lacks.is_none() {
                self.try_pay(i);
            } else if self.reassign(i, 0.) {
                return false;
            }
        }
        if self.is_paid(i) {
            return true;
        }
        self.show_progress(i, 0.);
        let place = self.place_mut(i);
        place.trip = (0, 0);
        match place.lacks {
            None => self.turn_to(i, Duty::Hungry, Some(Why::NoPay)),
            lacks => self.turn_to(i, Duty::Idle, lacks),
        }
        false
    }

    fn try_pay(&mut self, i: usize) {
        let day = self.clock.day;
        let owner = self.place(i).owner;
        let pail = self.linked_pail(i);
        if pail.is_some_and(|pail| self.pay(pail, owner, WORKER_PAY)) {
            if let Some(worker) = &mut self.place_mut(i).worker {
                worker.paid = day;
            }
            self.note_pay(i, WORKER_PAY);
            self.tip_school(i);
            return;
        }
        let place = self.place_mut(i);
        if core::mem::replace(&mut place.begged, day) == day {
            return;
        }
        let ask = match pail {
            Some(_) => "положи рыбки в копилку",
            // В казне рыбки могут и лежать: до места не дотянулась зона.
            None if self.treasury(owner) >= WORKER_PAY => {
                "место вне зон копилок — поставь копилку ближе или открой к ней проход"
            }
            None => "поставь рядом копилку и положи в неё рыбки",
        };
        let who = self.worker_name(i);
        self.tell(owner, format!("{who} ждёт рыбку за смену: {ask}."));
    }

    /// Рыбка уплачена: в книгу хозяйства, сердечко и звук.
    fn note_pay(&mut self, i: usize, count: i32) {
        let owner = self.place(i).owner;
        self.note_fish(owner, household::PAY, count);
        self.place_mut(i).joy = 1.;
        self.hear_place(i, Sound::Pickup, -12., 1.5);
    }

    /// Работник без рыбки, чьё место стоит вне зон копилок, уходит на свободное место в зоне.
    fn leave_zoneless(&mut self, i: usize) -> bool {
        if !self.is_zoneless(i) {
            return false;
        }
        let Some(to) = self.spare_place(i) else {
            return false;
        };
        let who = self.worker_name(i);
        let was = words::place(self.buildings[i].kind);
        let owner = self.place(i).owner;
        self.send_worker(i, to);
        let job = words::job(self.buildings[to].kind);
        self.tell(
            owner,
            format!("{who} ушёл: {was} стоит вне зон копилок. Теперь {job}."),
        );
        true
    }

    /// Ночь, а на место светит сильный белый луч: есть дело и рыбка сверх тех, что нужны на
    /// рассвете, — встаёт. Мастер встаёт даром.
    fn try_night(&mut self, i: usize) {
        let day = self.clock.day;
        let told = self.told_night(i);
        let place = self.place_mut(i);
        let Some(worker) = place.worker.filter(|worker| told && worker.night != day) else {
            return;
        };
        place.pay_wait -= STEP;
        if place.pay_wait > 0. {
            return;
        }
        place.pay_wait = WORKER_PAY_CHECK;
        let owner = place.owner;
        let why = if worker.paid < day {
            Some(Why::NoPay)
        } else {
            self.job_why(i)
        };
        let dawn = self.pool_size(owner) * WORKER_PAY;
        let rich = |world: &Self| world.treasury(owner) >= dawn + WORKER_NIGHT_PAY;
        let paid = why.is_none()
            && (worker.is_master() || {
                let pail = self.linked_pail(i).filter(|_| rich(self));
                pail.is_some_and(|pail| self.pay(pail, owner, WORKER_NIGHT_PAY))
            });
        let place = self.place_mut(i);
        place.night_why = why.or((!paid).then_some(Why::NoPay));
        if !paid {
            return;
        }
        place.worker = Some(Worker {
            night: day,
            ..worker
        });
        if worker.is_master() {
            place.joy = 1.;
            self.hear_place(i, Sound::Pickup, -12., 1.5);
        } else {
            self.note_pay(i, WORKER_NIGHT_PAY);
        }
        if owner == Some(self.uid) && !replace(&mut self.lessons.farm.night, true) {
            let who = self.worker_name(i);
            let price = if worker.is_master() {
                "Мастер ночью работает даром."
            } else {
                "За ночь — ещё рыбка из копилки."
            };
            let words = format!("{who} вышел в ночную смену: белый луч светит на место. {price}");
            self.tell(owner, words);
        }
    }

    // ------------------------------------------------------------------ ДЕЛО

    /// Почему прямо сейчас тут нечего делать, что бы ни говорил свет. `None` — дело есть.
    fn work_why(&mut self, i: usize) -> Option<Why> {
        self.note_strangers(i);
        match self.place(i).job {
            Job::Basket(_) => self.basket_why(i),
            Job::Cart(_) => self.cart_plan(i).err(),
            Job::Bench(_) => self.bench_why(i),
            Job::Lumber(_) => self.lumber_why(i),
            Job::Box(_) => self.find_errand(i).err(),
            Job::Rod(_) => self.rod_why(i),
            Job::Guard(_) => None,
            Job::Stall(_) => self.seller_why(i),
        }
    }

    /// То же с учётом света: под красным лучом дела нет.
    fn job_why(&mut self, i: usize) -> Option<Why> {
        if self.told_stop(i) {
            Some(Why::Stop)
        } else {
            self.work_why(i)
        }
    }

    /// Чего месту не хватает, пока хозяин этого не поставит. Рыбку за такую смену не берут.
    fn setup_missing(&mut self, i: usize) -> Option<Why> {
        self.work_why(i).filter(|why| match why {
            Why::NoSource | Why::NoTarget | Why::NoChest | Why::Locked => true,
            // Рядом одни ящики заказа, и такого в них не заказано: само оно туда не ляжет никогда.
            Why::ChestFull => self.has_only_orders(i) && self.is_unordered(i),
            // И рыба в пустом пруду сама не заведётся.
            Why::Nothing => self.rod(i).is_some_and(Rod::is_barren),
            _ => false,
        })
    }

    /// Место, которое работает с сундуками, пока хозяина нет, обходит чужие: пусть их хозяева об этом знают.
    fn note_strangers(&mut self, i: usize) {
        if !matches!(self.place(i).job, Job::Cart(_) | Job::Guard(_)) {
            self.tell_skipped(i, |world| world.chests_near(world.buildings[i].cell));
        }
    }

    fn start_trip(&mut self, i: usize) {
        self.note_strangers(i);
        match self.place(i).job {
            Job::Basket(_) => self.go_picking(i),
            Job::Cart(_) => self.go_carting(i),
            Job::Bench(_) => self.go_crafting(i),
            Job::Lumber(_) => self.go_felling(i),
            Job::Box(_) => self.go_fetching(i),
            Job::Rod(_) => self.go_fishing(i),
            Job::Guard(_) => self.go_patrolling(i),
            Job::Stall(_) => self.go_selling(i),
        }
    }

    /// Дошёл до цели.
    fn arrive(&mut self, i: usize) {
        match self.place(i).job {
            Job::Basket(_) => self.pick_fruit(i),
            Job::Cart(_) => self.hand_cargo(i),
            Job::Bench(_) => self.turn_craft(i),
            Job::Lumber(_) => self.fell_tree(i),
            Job::Box(_) => self.take_errand(i),
            Job::Rod(_) => self.hook_fish(i),
            Job::Guard(_) => self.ring_bell(i),
            Job::Stall(_) => {}
        }
    }

    /// Вернулся: принесённое — в сундук.
    fn bring_home(&mut self, i: usize) {
        match self.place(i).job {
            Job::Basket(_) => self.store_fruit(i, false),
            Job::Cart(_) => self.return_cargo(i),
            Job::Bench(_) => self.store_craft(i),
            Job::Lumber(_) => self.store_wood(i),
            Job::Box(_) => self.deliver(i),
            Job::Rod(_) => self.bank_catch(i),
            Job::Stall(_) => self.finish_sale(i),
            Job::Guard(_) => {}
        }
    }

    fn count_moved(&mut self, i: usize, count: u32) {
        let place = self.place_mut(i);
        place.moved = (place.moved + i64::from(count)).min(9999);
        if count > 0 {
            self.credit_deed(i);
        }
    }

    // ------------------------------------------------------------------ СУНДУКИ РЯДОМ

    /// Сундуки не дальше шести клеток, ближние первыми. Сундук с замочком и ящик червя хозяйство
    /// не трогает.
    pub(super) fn chests_near(&self, cell: Cell) -> Vec<usize> {
        let mut near = self.stores_near(cell);
        near.retain(|&n| self.buildings[n].kind != Kind::RequestBox);
        near
    }

    /// Те же сундуки вместе с ящиками червя: из них берут мастер и гондола.
    fn stores_near(&self, Cell { x, y }: Cell) -> Vec<usize> {
        let near = |building: &Building| {
            let (dx, dy) = (building.cell.x - x, building.cell.y - y);
            let inside = dx.abs() <= WORK_CHEST_CELLS && dy.abs() <= WORK_CHEST_CELLS;
            let open = building.chest.as_ref().is_some_and(|chest| !chest.locked);
            (inside && open).then_some((dx * dx + dy * dy, dx, dy))
        };
        let found = self.buildings.iter().enumerate();
        let mut found: Vec<_> = found.filter_map(|(n, b)| Some((near(b)?, n))).collect();
        found.sort_unstable();
        found.into_iter().map(|(_, n)| n).collect()
    }

    /// Из них — те, что отдают вещи постройкам этого хозяина: запас соседа по миру закрыт.
    fn open_stores(&self, cell: Cell, owner: i64) -> Vec<usize> {
        let mut near = self.stores_near(cell);
        near.retain(|&n| !self.is_neighbors(&self.buildings[n]) && self.gives_to(n, owner));
        near
    }

    /// Сколько такой вещи во всех этих сундуках.
    fn count_in(&self, chests: &[usize], item: Item) -> i64 {
        let count = |&n: &usize| i64::from(self.buildings[n].count_of(item));
        chests.iter().map(count).sum()
    }

    /// Забрать вещи из этих сундуков по порядку. Хватает ли их, уже проверили.
    fn draw_from(&mut self, chests: &[usize], item: Item, count: u32) {
        chests.iter().fold(count, |left, &n| {
            left - self.buildings[n].take_out(Stack::new(item, left)).count
        });
    }

    /// Сколько такой вещи из этих сундуков двор может продать или отослать: [груз котолёта](Self::held_cargo) не его.
    fn count_for_sale(&self, chests: &[usize], item: Item) -> i64 {
        let held = self.held_cargo(item);
        let free = |&n: &usize| i64::from(self.buildings[n].count_of(item) - held_in(&held, n));
        chests.iter().map(free).sum()
    }

    /// Забрать это по порядку. Хватает ли, уже проверили.
    fn take_for_sale(&mut self, chests: &[usize], item: Item, count: u32) {
        let held = self.held_cargo(item);
        chests.iter().fold(count, |left, &n| {
            let free = self.buildings[n].count_of(item) - held_in(&held, n);
            let wanted = Stack::new(item, left.min(free));
            left - self.buildings[n].take_out(wanted).count
        });
    }

    /// Разложить по этим сундукам. Возвращает то, чему не хватило места.
    pub(super) fn stow_into(&mut self, chests: Vec<usize>, parcel: Stack) -> Stack {
        chests.into_iter().fold(parcel, |left, n| {
            self.buildings[n].stow(&self.catalog, left)
        })
    }

    /// Сундуки, с которыми работает место: запас соседа по миру для него закрыт, у соседей по ярмарке они свои, а
    /// хозяйство ушедшего обходит чужие.
    fn own_chests(&self, i: usize) -> Vec<usize> {
        let owner = self.place(i).owner.unwrap_or(0);
        let mut near = self.chests_near(self.buildings[i].cell);
        near.retain(|&n| {
            let building = &self.buildings[n];
            let chest = building.chest.as_ref();
            !self.is_neighbors(building)
                && chest.is_some_and(|chest| chest.shares_yard(owner))
                && !self.is_stranger(i, n)
        });
        near
    }

    /// Из них — те, откуда место ещё и берёт: из запертого чужого только кладут.
    fn shelves(&self, i: usize) -> Vec<usize> {
        let mut near = self.own_chests(i);
        near.retain(|&n| self.gives_to(n, self.keeper_of(i)));
        near
    }

    /// Сундук соседа по миру: он стоит справа от его таблички.
    pub(super) fn is_neighbors(&self, building: &Building) -> bool {
        let Cell { x, y } = building.cell;
        let post = self.building_at(Cell { x: x - 1, y });
        building.permanent && post.is_some_and(|i| self.buildings[i].kind == Kind::KeeperPost)
    }

    /// Те же сундуки в том порядке, в котором в них кладут: ящики заказа раньше обычных.
    fn stow_order(&self, i: usize) -> Vec<usize> {
        let near = self.own_chests(i).into_iter();
        let (orders, plain): (Vec<_>, Vec<_>) =
            near.partition(|&n| self.buildings[n].kind == Kind::OrderBox);
        [orders, plain].concat()
    }

    /// Есть ли в сундуке место под вещь. Ящик заказа берёт только заказанное и пока его мало.
    pub(super) fn takes_item(&self, n: usize, item: Item) -> bool {
        let building = &self.buildings[n];
        if building.kind == Kind::OrderBox && building.wanted(item) == 0 {
            return false;
        }
        let limit = self.catalog.item(item).stack.into();
        building.chest.as_ref().is_some_and(|chest| {
            let fits = |slot: &Stack| slot.is_empty() || slot.item == item && slot.count < limit;
            chest.slots.iter().any(fits)
        })
    }

    /// Куда рядом ляжет эта вещь.
    fn chest_for(&self, i: usize, item: Item) -> Option<usize> {
        let mut chests = self.stow_order(i).into_iter();
        chests.find(|&n| self.takes_item(n, item))
    }

    /// Вернуть в сундук то, что из него взяли, — хотя бы и в ящик заказа сверх числа.
    pub(super) fn put_back(&mut self, n: usize, parcel: Stack) -> Stack {
        let chest = self.buildings[n].chest.as_mut();
        chest.map_or(parcel, |chest| {
            inventory::stow(&self.catalog, &mut chest.slots, parcel)
        })
    }

    /// Положить на землю у места. Место снимают — вещь ждёт хозяина без срока.
    pub(super) fn put_out(&mut self, i: usize, parcel: Stack, removed: bool) {
        self.put_out_of(i, None, parcel, removed);
    }

    /// То же с вещью из сундука `from`: она его хозяина.
    pub(super) fn put_out_of(
        &mut self,
        i: usize,
        from: Option<usize>,
        parcel: Stack,
        removed: bool,
    ) {
        let Cell { x, y } = self.buildings[i].cell;
        self.set_down(i, from, parcel, center((x, y)).offset(0., -6.), removed);
    }

    /// Место снимают: ноша — в сундук или на землю, работник — на другое место.
    pub(super) fn clear_place(&mut self, i: usize) {
        match self.place(i).job {
            Job::Basket(_) => self.store_fruit(i, true),
            Job::Cart(cart) => self.put_out_of(i, self.cart_source(i), cart.cargo, true),
            Job::Bench(_) => self.spill_craft(i),
            Job::Lumber(_) => self.spill_wood(i),
            Job::Box(_) => self.drop_errand(i, true),
            Job::Rod(_) => self.bank_catch(i),
            Job::Stall(_) => self.close_stall(i),
            Job::Guard(_) => {}
        }
        self.rehome_worker(i);
    }

    fn has_only_orders(&self, i: usize) -> bool {
        let near = self.own_chests(i);
        let mut plain = near
            .iter()
            .filter(|&&n| self.buildings[n].kind != Kind::OrderBox);
        !near.is_empty() && plain.next().is_none()
    }

    /// Ящики заказа рядом, где эту вещь держат, ближние первыми.
    fn order_boxes(&self, i: usize, item: Item) -> Vec<usize> {
        let mut near = self.own_chests(i);
        near.retain(|&n| self.buildings[n].is_ordered(item));
        near
    }

    /// Сколько ещё таких вещей ждут ящики заказа рядом. `None` — её никто не заказывал.
    fn order_left(&self, i: usize, item: Item) -> Option<u32> {
        let boxes = self.order_boxes(i, item).into_iter();
        let wants = boxes.map(|n| self.buildings[n].wanted(item));
        wants.reduce(|a, b| a + b)
    }

    /// Не заказывал ли рядом никто того, что принёс бы работник.
    fn is_unordered(&self, i: usize) -> bool {
        match &self.place(i).job {
            Job::Basket(basket) => basket.found.is_some_and(|plant| {
                let fruit = self.plants[plant].kind.breed().fruit;
                self.order_left(i, fruit).is_none()
            }),
            Job::Lumber(lumber) => self.is_wood_unordered(i, lumber),
            Job::Bench(bench) => {
                let sample = bench.sample;
                sample != Item::NONE && self.orders_left(i, sample).is_none()
            }
            _ => false,
        }
    }

    fn hear_place(&mut self, i: usize, sound: Sound, volume: f64, pitch: f64) {
        self.hear_at(self.buildings[i].cell, sound, volume, pitch);
    }

    /// Куда встали работники к концу шага.
    pub(super) fn place_workers(&mut self) {
        for building in &mut self.buildings {
            if let Work::Place(place) = &mut building.work {
                if place.worker.is_some() {
                    place.stand = place.place_worker();
                }
            }
        }
    }
}

/// Сколько секунд идти столько клеток.
fn walk(cells: i32) -> f64 {
    f64::from(cells) * WORKER_STEP
}
