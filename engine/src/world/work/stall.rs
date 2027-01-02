//! Прилавок и продавец (scripts/machines/stall.gd, scripts/machines/work_seller.gd). Днём по одному
//! приходят покупатели и просят то, что записано в плане дня. Лежит заказ в сундуках рядом — берут сами,
//! а нет — ждут, пока хозяин принесёт. Работник хозяина встаёт за прилавок, когда пришёл покупатель, и
//! торгует без него: тогда приходят только за тем, что уже есть.

mod harvest;
mod lane;
mod trade;
mod words;

use super::{
    gap, held_in,
    market::{self, Shelf, Ware},
    Cell, Duty, GameWorld, Job, Variant, Workplace, RED,
};
use crate::{
    body::{center, TILE},
    catalog::{
        balance::{
            STALL_ARRIVE, STALL_AT_CELLS, STALL_EVERY, STALL_FIRST, STALL_LEAVE, STALL_PATIENCE,
            STALL_QUEUE, STALL_REACH, STALL_SELF_CELLS, WORKER_SWITCH_CELLS,
        },
        Item,
    },
    hash,
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
    world::{power::tick, Plant, STEP},
    worldgen::PlantKind,
};
use alloc::vec::Vec;
use core::mem::replace;
pub use lane::{Lane, Spot};
pub(super) use words::FAR;
pub use words::GUESTS;

const SLOTS: usize = STALL_QUEUE as usize;
/// Раз в столько секунд прилавок оглядывается, и раз в столько покупатели берут товар из сундука.
const LOOKS: f64 = 0.5;
/// Столько секунд продавец ждёт покупателя, который ещё подходит.
const MEETS: f64 = 0.25;
/// Каучук просят, когда у хозяина растёт столько взрослых деревьев: своих, а чужих — не дальше
/// стольких клеток от прилавка.
const GROVE: usize = 2;
const GROVE_REACH: i32 = 40;

/// Приходят ли к прилавку сейчас (`Stall.Why`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Trade {
    Open,
    Night,
    /// Сегодняшние уже все были.
    Done,
    /// Хозяин далеко, а за прилавок встать некому.
    Far,
    /// Торгует другой прилавок хозяина.
    Spare,
    /// Прилавок ничей или только что поставлен.
    #[default]
    Nobody,
    /// На него светит красный луч.
    Closed,
}

/// Чем занят покупатель (`Stall.Cs`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Step {
    Comes = 1,
    Waits,
    /// Уходит с покупкой и сердечком, просто с покупкой или ни с чем.
    Pleased,
    Paid,
    Upset,
}

/// Покупатель в очереди.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Guest {
    /// Номер имени и окраса.
    pub who: u8,
    pub step: Step,
    pub ware: Ware,
    /// Сколько секунд он ещё подождёт и сколько ждал бы всего.
    pub patience: f64,
    pub full: f64,
    pub timer: f64,
    /// Сколько рыбок заплатил.
    pub paid: i32,
    /// Далеко ли от прилавка, точек. `None` — ещё не показался.
    pub away: Option<f64>,
    /// Хозяина у прилавка не было: он шёл за товаром из сундука.
    pub alone: bool,
    /// Его заказ лежит в сундуках рядом.
    pub ready: bool,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Stall {
    pub trade: Trade,
    /// С какой стороны очередь: −1 — слева, 1 — справа.
    pub side: i32,
    pub queue: Vec<Guest>,
    /// Что показывают над прилавком: сердечки, серия и о чём спросят завтра.
    pub hearts: i64,
    pub streak: i64,
    pub forecast: Vec<Item>,
    pub(super) has_chest: bool,
    /// Хозяин далеко: торгует только продавец.
    remote: bool,
    /// Хозяин не у прилавка: приходят только те, чей заказ уже лежит в сундуках.
    away: bool,
    /// Очередь пуста, а оставшихся встречать некому.
    pub(super) calls: bool,
    /// На какую смену и о каком покупателе хозяину уже сказали.
    told: Option<(i64, usize)>,
    pub lane: Lane,
    /// Сколько секунд до следующего покупателя.
    pub next: f64,
    look: f64,
    serve: f64,
    rng: Rng,
    /// Кого продавец обслуживает и что подаёт.
    pub serving: Option<(u8, Item)>,
}

impl Guest {
    /// Стоит в очереди или идёт к ней.
    pub fn is_queued(&self) -> bool {
        matches!(self.step, Step::Comes | Step::Waits)
    }

    /// Доля терпения.
    pub fn share(&self) -> f64 {
        (self.patience / self.full.max(1.)).clamp(0., 1.)
    }

    /// Терпение стоит: отдать ему нечего, и не его вина, что товар забрали или хозяин ушёл.
    fn is_held(&self, remote: bool) -> bool {
        (remote || self.alone) && !self.ready
    }

    fn leave(&mut self, step: Step) {
        (self.step, self.timer) = (step, STALL_LEAVE);
    }

    fn read(row: &[Variant]) -> Option<Self> {
        let int = |i: usize| row.get(i).and_then(Variant::as_int);
        let float = |i: usize| row.get(i).and_then(Variant::as_float).unwrap_or(0.);
        let paid = int(8)?.clamp(0, 255) as i32;
        let item = super::super::item(int(2)?);
        (item != Item::NONE).then(|| Self {
            who: int(1).unwrap_or(0).rem_euclid(GUESTS.len() as i64) as u8,
            step: match int(0).unwrap_or(0) {
                ..=1 => Step::Comes,
                2 => Step::Waits,
                3 => Step::Pleased,
                4 => Step::Paid,
                _ => Step::Upset,
            },
            ware: Ware {
                item,
                count: int(3).unwrap_or(1).clamp(1, 99) as u32,
                price: int(4).unwrap_or(1).clamp(1, 9) as i32,
            },
            patience: float(5).max(0.),
            full: float(6).max(1.),
            timer: float(7).max(0.),
            paid,
            away: None,
            alone: int(9).unwrap_or(0) != 0,
            ready: true,
        })
    }

    fn save(&self) -> Variant {
        let int = |number: i64| Variant::Int(number);
        Variant::Array(Vec::from([
            int(self.step as i64),
            int(self.who.into()),
            int(self.ware.item.0.into()),
            int(self.ware.count.into()),
            int(self.ware.price.into()),
            self.patience.into(),
            self.full.into(),
            self.timer.into(),
            int(self.paid.into()),
            int(self.alone.into()),
        ]))
    }
}

impl Stall {
    pub(super) fn read(saved: &Variant) -> Self {
        let queue = saved.list("queue").iter().filter_map(Variant::as_array);
        let next = saved.float("next_t", 0.).max(0.);
        Self {
            trade: Trade::default(),
            side: if saved.int("side", -1) > 0 { 1 } else { -1 },
            queue: queue.filter_map(Guest::read).take(SLOTS).collect(),
            hearts: 0,
            streak: 0,
            forecast: Vec::new(),
            has_chest: false,
            remote: false,
            away: false,
            calls: false,
            told: None,
            lane: Lane::default(),
            next,
            look: 0.,
            serve: 0.,
            // В игре после загрузки случай у каждого запуска свой.
            rng: Rng::new(next.to_bits() as i64),
            serving: None,
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("side", self.side);
        file.set("next_t", self.next);
        let queue = self.queue.iter().map(Guest::save);
        file.set("queue", queue.collect::<Vec<_>>());
    }

    /// Прилавок в числах: по ним его сверяют с игрой.
    pub(super) fn numbers(&self) -> Vec<i64> {
        let bits = |number: f64| number.to_bits() as i64;
        let head = [
            self.trade as i64,
            self.side.into(),
            self.hearts,
            self.streak,
            self.has_chest.into(),
            self.remote.into(),
            self.away.into(),
            self.calls.into(),
            bits(self.next),
            bits(self.look),
            bits(self.serve),
            self.rng.state(),
            self.serving.map_or(-1, |(who, _)| who.into()),
        ];
        let guests = self.queue.iter().flat_map(|guest| {
            [
                guest.step as i64,
                guest.who.into(),
                guest.ware.item.0.into(),
                guest.ware.count.into(),
                guest.ware.price.into(),
                bits(guest.patience),
                bits(guest.full),
                bits(guest.timer),
                guest.paid.into(),
                bits(guest.away.unwrap_or(-1.)),
                guest.alone.into(),
                guest.ready.into(),
            ]
        });
        let forecast = self.forecast.iter().map(|item| item.0.into());
        head.into_iter().chain(guests).chain(forecast).collect()
    }

    /// Первый, кто ещё ждёт или подходит.
    pub fn waiting(&self) -> Option<&Guest> {
        self.queue.iter().find(|guest| guest.is_queued())
    }

    /// Встанет ли за прилавок работник: у запасного и ничейного стоять незачем.
    pub(super) fn is_hiring(&self) -> bool {
        !matches!(self.trade, Trade::Spare | Trade::Nobody)
    }

    /// Где лапки продавца: за стойкой, с другой стороны от очереди.
    pub(super) fn counter(&self) -> Vec2 {
        Vec2 {
            x: -24. * self.side as f32,
            y: 8.,
        }
    }

    /// Дело тут не ждёт: хозяин далеко, а терпение покупателя идёт.
    pub(super) fn is_urgent(&self) -> bool {
        self.remote
    }

    /// Что продавец подаёт.
    pub fn parcel(&self) -> Option<Item> {
        self.serving.map(|(_, item)| item)
    }

    /// Сколько уже обещано тем, кто стоит в очереди.
    fn promised(&self, item: Item) -> i64 {
        let queued = self.queue.iter().filter(|guest| guest.is_queued());
        let same = queued.filter(|guest| guest.ware.item == item);
        same.map(|guest| i64::from(guest.ware.count)).sum()
    }
}

impl GameWorld {
    pub(super) fn fields(&self) -> market::Fields {
        market::Fields {
            fruits: self.fruits(),
            rubber: self.land.grows_rubber(),
        }
    }

    pub fn stall(&self, i: usize) -> Option<&Stall> {
        match &self.workplace(i)?.job {
            Job::Stall(stall) => Some(stall),
            _ => None,
        }
    }

    fn stall_mut(&mut self, i: usize) -> &mut Stall {
        match &mut self.place_mut(i).job {
            Job::Stall(stall) => stall,
            other => unreachable!("не прилавок: {other:?}"),
        }
    }

    // ------------------------------------------------------------------ ХОЗЯИН И ТОВАР

    /// Хозяин ближе стольких клеток.
    fn has_owner_within(&self, i: usize, cells: i32) -> bool {
        let Cell { x, y } = self.buildings[i].cell;
        let gap = self.hero.position - center((x, y));
        let reach = f64::from(cells) * TILE;
        self.place(i).owner == Some(self.uid) && gap.x().abs() <= reach && gap.y().abs() <= reach
    }

    /// Поторгуют ли без хозяина: продавец есть или придёт, когда появится покупатель.
    fn is_staffed(&self, i: usize) -> bool {
        let owner = self.place(i).owner;
        let cell = self.buildings[i].cell;
        let is_free = |(n, place): (usize, &Workplace)| {
            place.worker.is_some()
                && place.owner == owner
                && self.joins_pool(n)
                && matches!(place.duty, Duty::Idle | Duty::Works | Duty::Comes)
                && gap(self.buildings[n].cell, cell) <= WORKER_SWITCH_CELLS
        };
        let is_open = owner == Some(self.uid) || owner.is_some_and(|uid| self.runs_shop(uid));
        is_open && (self.has_seller(i) || self.places().any(is_free))
    }

    /// Торгует один прилавок хозяина — тот, что поставлен первым.
    fn claims_trade(&mut self, i: usize, owner: i64) -> bool {
        let cell = self.buildings[i].cell;
        let known = self.household_mut(owner).stall;
        let other = known.filter(|&known| known != cell);
        let other = other.and_then(|known| self.building_at(known));
        let is_taken = other.is_some_and(|other| {
            self.stall(other).is_some() && self.place(other).owner == Some(owner)
        });
        if !is_taken {
            self.household_mut(owner).stall = Some(cell);
        }
        !is_taken
    }

    /// Сколько такой вещи на продажу во всех сундуках рядом.
    fn goods_near(&self, i: usize, item: Item) -> i64 {
        self.count_for_sale(&self.shelves(i), item)
    }

    fn has_ready(&self, i: usize, ware: &Ware) -> bool {
        self.goods_near(i, ware.item) >= ware.count.into()
    }

    /// Забрать заказ из сундуков рядом, ближние первыми. `false` — его там нет.
    fn take_goods(&mut self, i: usize, ware: &Ware) -> bool {
        if !self.has_ready(i, ware) {
            return false;
        }
        self.take_for_sale(&self.shelves(i), ware.item, ware.count);
        true
    }

    fn shelf(&self, i: usize) -> Shelf {
        let mut shelf = Shelf::default();
        for n in self.shelves(i) {
            let slots = self.buildings[n]
                .chest
                .iter()
                .flat_map(|chest| &chest.slots);
            for slot in slots.filter(|slot| !slot.is_empty()) {
                shelf.add(slot.item, slot.count.into());
            }
            for line in &self.voyage.cargo {
                let held = held_in(&self.held_cargo(line.item), n);
                if held > 0 {
                    shelf.add(line.item, -i64::from(held));
                }
            }
        }
        shelf
    }

    /// Редкие товары, которые хозяину уже под силу: каучук, когда растёт роща.
    fn known_goods(&self, i: usize) -> Vec<Item> {
        let cell = self.buildings[i].cell;
        let is_owner = self.place(i).owner == Some(self.uid);
        let nick = self.sower.nick.as_str();
        let counts = |plant: &&Plant| {
            let (x, y) = plant.stands();
            let is_near = gap(Cell { x, y }, cell) <= GROVE_REACH;
            let is_grown = plant.alive && plant.growth(self.clock.seconds) >= 1.;
            let is_mine = is_owner && !nick.is_empty() && plant.by == nick;
            plant.kind == PlantKind::Rubber
                && is_grown
                && (is_mine || !plant.by.is_empty() && is_near)
        };
        let grove = self.land.grows_rubber() && self.plants.iter().filter(counts).count() >= GROVE;
        if grove {
            Vec::from([Item::LATEX])
        } else {
            Vec::new()
        }
    }

    /// Номер первого из этих заказов, который уже лежит в сундуках рядом. Обещанное очереди не в счёт:
    /// вдвоём за одними углями не придут.
    fn stocked(&self, i: usize, orders: &[Ware]) -> Option<usize> {
        let stall = self.stall(i)?;
        orders.iter().position(|ware| {
            let need = i64::from(ware.count) + stall.promised(ware.item);
            self.goods_near(i, ware.item) >= need
        })
    }

    /// Кому можно отдать заказ из сундука. `coming` — и тому, кто ещё подходит.
    fn servable(&self, i: usize, coming: bool) -> Option<usize> {
        let ready = |guest: &Guest| match guest.step {
            Step::Waits => self.has_ready(i, &guest.ware),
            Step::Comes => coming && self.has_ready(i, &guest.ware),
            _ => false,
        };
        self.stall(i)?.queue.iter().position(ready)
    }

    /// Датчику рядом: покупатель ждёт, а его заказа в сундуках нет.
    pub(in crate::world) fn is_stall_low(&self, i: usize) -> bool {
        let waits = self.stall(i).is_some_and(|stall| stall.waiting().is_some());
        waits && self.servable(i, true).is_none()
    }

    // ------------------------------------------------------------------ ДЕНЬ

    /// Прилавок только что поставили: первый покупатель придёт не сразу, а работник снятого места
    /// встанет за стойку.
    pub(in crate::world) fn open_stall(&mut self, i: usize) {
        self.roll_guests(i);
        let Some(owner) = self.place(i).owner else {
            return;
        };
        if !self.claims_trade(i, owner) {
            return;
        }
        self.settle_waiting(i);
        let is_new = self.household(owner).is_some_and(|farm| farm.sold == 0);
        if is_new && !replace(&mut self.lessons.farm.stall, true) {
            let is_night = self.clock.is_night();
            self.tell(Some(owner), words::first_day(is_night).into());
        }
    }

    /// Кто и когда сегодня придёт — случай этого прилавка и этой смены.
    fn roll_guests(&mut self, i: usize) {
        let Cell { x, y } = self.buildings[i].cell;
        let numbers = [self.clock.day, self.land.seed].map(hash::int);
        let seed = hash::list([hash::vector2i(x, y)].into_iter().chain(numbers));
        let stall = self.stall_mut(i);
        stall.rng = Rng::new(seed.into());
        stall.next = stall.rng.span(STALL_FIRST);
    }

    /// Шаг прилавка (`Stall._process`).
    pub(super) fn run_stall(&mut self, i: usize) {
        self.walk_queue(i);
        if tick(&mut self.stall_mut(i).look, LOOKS) {
            self.look_around(i);
        }
        let trade = self.stall_mut(i).trade;
        let is_shut = matches!(trade, Trade::Far | Trade::Spare | Trade::Nobody);
        if let Some(owner) = self.place(i).owner.filter(|_| !is_shut) {
            self.tend_queue(i, owner);
            self.await_guest(i, owner);
        }
    }

    /// Открыт ли прилавок, не новая ли смена и что показать над ним (`Stall._refresh`).
    fn look_around(&mut self, i: usize) {
        let cell = self.buildings[i].cell;
        self.stall_mut(i).has_chest = !self.chests_near(cell).is_empty();
        let Some(owner) = self.place(i).owner else {
            self.stall_mut(i).trade = Trade::Nobody;
            return;
        };
        let staffed = self.is_staffed(i);
        let remote = !self.has_owner_within(i, STALL_REACH);
        // С продавцом «у прилавка» — это у самой стойки: хозяин, который чинит верстак по соседству,
        // торговлю не ведёт.
        let near = if staffed {
            STALL_SELF_CELLS
        } else {
            STALL_AT_CELLS
        };
        let away = remote || !self.has_owner_within(i, near);
        let trade = if !self.claims_trade(i, owner) {
            Trade::Spare
        } else if remote && !staffed {
            Trade::Far
        } else {
            self.start_shift(i, owner);
            let is_red = self.order(i) & RED != 0;
            match self.household(owner) {
                _ if self.clock.is_night() => Trade::Night,
                Some(farm) if farm.waiting().is_empty() => Trade::Done,
                _ if is_red => Trade::Closed,
                _ => Trade::Open,
            }
        };
        let farm = self.household_mut(owner);
        let (hearts, streak, key) = (farm.hearts, farm.streak, (farm.day, farm.came));
        let rest = farm.waiting().to_vec();
        let is_empty = self.stall_mut(i).queue.is_empty();
        let calls = trade == Trade::Open && away && is_empty && !rest.is_empty();
        let calls = calls && self.stocked(i, &rest).is_none();
        let shows = match trade {
            Trade::Night | Trade::Done => true,
            Trade::Open | Trade::Closed => self.clock.is_dusk(),
            _ => false,
        };
        let forecast = if shows {
            self.foretell(i, owner)
        } else {
            Vec::new()
        };
        let mut queue = core::mem::take(&mut self.stall_mut(i).queue);
        for guest in &mut queue {
            guest.ready = !guest.is_queued() || self.has_ready(i, &guest.ware);
        }
        let stall = self.stall_mut(i);
        (stall.trade, stall.remote, stall.away) = (trade, remote, away);
        (stall.hearts, stall.streak) = (hearts, streak);
        (stall.calls, stall.forecast, stall.queue) = (calls, forecast, queue);
        // Хозяин в двух шагах — зовём словами. Ушёл далеко — не дёргаем.
        if calls && !remote && owner == self.uid && self.stall_mut(i).told != Some(key) {
            self.stall_mut(i).told = Some(key);
            let taught = replace(&mut self.lessons.farm.wait, true);
            let words = self.call_words(&rest, taught);
            self.said.push(words);
        }
    }

    /// Новая смена: заказы дня и свой случай.
    fn start_shift(&mut self, i: usize, owner: i64) {
        let today = self.clock.day;
        let farm = self.household_mut(owner);
        if farm.day == today {
            return;
        }
        let drawn = (!farm.has_promised(today)).then_some(farm.stars());
        let plan = drawn.map(|stars| self.draw_orders(i, owner, today, stars));
        self.household_mut(owner).open_day(today, plan);
        self.roll_guests(i);
    }

    /// Что спросят завтра. Завтрашний план составляют, когда о нём спросили впервые.
    fn foretell(&mut self, i: usize, owner: i64) -> Vec<Item> {
        let farm = self.household_mut(owner);
        let tomorrow = farm.day + 1;
        if !farm.has_promised(tomorrow) {
            let stars = farm.stars();
            let plan = self.draw_orders(i, owner, tomorrow, stars);
            self.household_mut(owner).promise(tomorrow, plan);
        }
        self.household_mut(owner).forecast()
    }

    /// Заказы дня по тому, что лежит у прилавка. Сид — мир, хозяин и день: тот же день — те же заказы.
    fn draw_orders(&self, i: usize, owner: i64, day: i64, stars: usize) -> Vec<Ware> {
        let numbers = [self.land.seed, owner, day].map(hash::int);
        let seed = hash::list(numbers.into_iter().chain([hash::text("stall")]));
        let (shelf, known) = (self.shelf(i), self.known_goods(i));
        market::plan(seed.into(), stars, self.fields(), &shelf, &known)
    }

    // ------------------------------------------------------------------ ОЧЕРЕДЬ

    fn tend_queue(&mut self, i: usize, owner: i64) {
        let is_night = self.clock.is_night();
        for n in 0..self.stall_mut(i).queue.len() {
            let stall = self.stall_mut(i);
            let remote = stall.remote;
            let guest = &mut stall.queue[n];
            match guest.step {
                Step::Comes => {
                    guest.timer -= STEP;
                    if guest.timer <= 0. {
                        (guest.step, guest.timer) = (Step::Waits, 0.);
                    }
                }
                Step::Waits => {
                    guest.timer += STEP;
                    if guest.is_held(remote) {
                        // К ночи он идёт домой, но без обид.
                        if is_night {
                            guest.leave(Step::Upset);
                        }
                        continue;
                    }
                    guest.patience -= STEP;
                    if guest.patience <= 0. {
                        self.lose_guest(i, owner, n);
                    }
                }
                _ => guest.timer -= STEP,
            }
        }
        let stall = self.stall_mut(i);
        stall
            .queue
            .retain(|guest| guest.is_queued() || guest.timer > 0.);
        if tick(&mut stall.serve, LOOKS) {
            self.serve_from_chest(i, owner);
        }
    }

    /// Не дождался: серии конец.
    fn lose_guest(&mut self, i: usize, owner: i64, n: usize) {
        let guest = self.stall_mut(i).queue[n];
        let farm = self.household_mut(owner);
        let (streak, hurt) = farm.disappoint(guest.ware);
        let hearts = farm.hearts;
        let stall = self.stall_mut(i);
        stall.queue[n].leave(Step::Upset);
        stall.queue[n].patience = 0.;
        (stall.hearts, stall.streak) = (hearts, 0);
        self.hear_place(i, Sound::CatMeow, -12., 0.75);
        let words = self.loss_words(&guest, streak, hurt);
        self.tell(Some(owner), words);
    }

    /// Пора ли прийти следующему (`Stall._tick_arrivals`).
    fn await_guest(&mut self, i: usize, owner: i64) {
        let stall = self.stall_mut(i);
        if stall.trade != Trade::Open || stall.queue.len() >= SLOTS {
            return;
        }
        stall.next -= STEP;
        if stall.next > 0. {
            return;
        }
        let away = stall.away;
        let farm = self.household_mut(owner);
        let (k, rest) = (farm.came, farm.waiting().to_vec());
        let is_first = farm.sold == 0;
        if rest.is_empty() {
            return;
        }
        if away {
            // Хозяина рядом нет — первым зовём того, чей заказ уже лежит в сундуках.
            let Some(j) = self.stocked(i, &rest) else {
                self.stall_mut(i).next = 1.;
                return;
            };
            self.household_mut(owner).plan[k..=k + j].rotate_right(1);
        } else if is_first {
            self.ask_for_carried(i, owner);
        }
        let farm = self.household_mut(owner);
        farm.came = k + 1;
        let ware = farm.plan[k];
        let stall = self.stall_mut(i);
        stall.next = stall.rng.span(STALL_EVERY);
        self.welcome(i, owner, ware);
    }

    /// Пока не продано ничего, просят то, что у хозяина уже в рюкзаке: первая продажа удаётся сразу.
    fn ask_for_carried(&mut self, i: usize, owner: i64) {
        let Some(stall) = self.stall(i).filter(|_| owner == self.uid) else {
            return;
        };
        let spare = |item| i64::from(self.bag.count_of(item)) - stall.promised(item);
        let farm = self.household(owner);
        let Some((k, ware, stars)) =
            farm.map(|farm| (farm.came, farm.plan[farm.came], farm.stars()))
        else {
            return;
        };
        if spare(ware.item) >= ware.count.into() || self.stocked(i, &[ware]).is_some() {
            return;
        }
        let known = self.known_goods(i);
        let order = market::carried(self.fields(), stars, ware.price, spare, &known);
        if let Some(order) = order {
            self.household_mut(owner).plan[k] = order;
        }
    }

    /// Пришёл покупатель: встаёт в конец очереди.
    fn welcome(&mut self, i: usize, owner: i64, ware: Ware) {
        let side = self.free_side(i);
        let ready = self.has_ready(i, &ware);
        let stall = self.stall_mut(i);
        if stall.queue.is_empty() {
            stall.side = side;
        }
        let mut who = stall.rng.pick(GUESTS.len()) as u8;
        while stall.queue.iter().any(|guest| guest.who == who) {
            who = (who + 1) % GUESTS.len() as u8;
        }
        let full = stall.rng.span(STALL_PATIENCE);
        let guest = Guest {
            who,
            step: Step::Comes,
            ware,
            patience: full,
            full,
            timer: STALL_ARRIVE,
            paid: 0,
            away: None,
            alone: stall.away,
            ready,
        };
        stall.queue.push(guest);
        let pitch = stall.rng.span([1.15, 1.45]);
        self.hear_place(i, Sound::CatMeow, -13., pitch);
        if !ready {
            let words = self.arrival_words(owner, &guest);
            self.tell(Some(owner), words);
        }
    }

    /// Прилавок снимают: покупатели расходятся, а серия начнётся заново, чтобы его не снимали ради неё.
    pub(super) fn close_stall(&mut self, i: usize) {
        let owner = self.place(i).owner;
        let stall = self.stall_mut(i);
        let had_guests = stall.waiting().is_some();
        stall.queue.clear();
        if let Some(owner) = owner.filter(|_| had_guests) {
            self.household_mut(owner).break_streak();
        }
    }
}
