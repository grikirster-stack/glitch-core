//! Радужное ядро. Луч чистого цвета зажигает в нём дугу, шесть дуг запускают сигнал, сигнал надо
//! удержать, а ночью из ядра вылетает радужный [`cat`]. Правила — scripts/machines/rainbow_core.gd,
//! `core_*`, `respawn_point`, `_tick_relay` и `_tick_cat` из scripts/autoload/game.gd.

mod cat;
pub(super) mod seven;

pub use cat::RainbowCat;

use super::{building, clock::STEP, inside, GameWorld, Reply};
use crate::{
    beams::{Device, BLUE, GREEN, RED},
    body::{center, Walker, TILE},
    catalog::{
        balance::{CAT_RECHARGE, CORE_HP, MP_RELAY_HOLD_RADIUS_TILES, RELAY_TIME},
        Machine as Kind,
    },
    godot::Variant,
    hero::{Hero, SIZE},
    light::{Light, LightId},
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Цвета дуг по порядку их битов.
pub const ARCS: [u8; 6] = [RED, GREEN, BLUE, RED | GREEN, GREEN | BLUE, RED | BLUE];
/// В этом порядке зажигать их проще: уголь и медь лежат у поверхности, кристалл — глубоко.
const EASY: [usize; ARCS.len()] = [0, 1, 3, 2, 4, 5];
/// До ядра E достаёт дальше, чем до остальных построек.
pub(super) const REACH: f64 = 56.0;
/// Столько секунд держат E, чтобы запустить сигнал.
pub(super) const LAUNCH: f64 = 3.0;
/// Когда до отправки остаётся столько секунд, об этом говорят.
const REMINDERS: [f64; 3] = [60.0, 30.0, 10.0];
/// Не дальше стольких клеток от ядра ищут место, где котику проснуться.
const AROUND: i32 = 7;
/// Свет в каждой клетке белого столба над ядром.
const COLUMN: (f64, f64) = (24.0, 1.5);

/// Что случилось с ядром на последнем шаге.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum RainbowEvent {
    /// Зажглась дуга этого цвета, всего их теперь столько.
    Lit(u8, u32),
    Launched,
    /// До отправки осталось столько секунд.
    Left(i64),
    /// Сигнал ушёл, и в который раз.
    Sent(i64),
    /// Радужный кот вылетел, вернулся в ядро, напился света.
    CatOut,
    CatHome,
    CatReady,
}

/// Ядро, сигнал и кот одного мира.
#[derive(Debug, State)]
pub struct Rainbow {
    /// Бит на дугу. Горят они в мире, а не в самом ядре: снять его и перенести можно.
    pub arcs: u8,
    /// Ядро, которое слушается, — поставленное последним.
    pub cell: Option<Cell>,
    /// Сколько секунд ещё держать сигнал.
    pub hold: Option<f64>,
    /// У ядра никого, и отсчёт стоит.
    pub lonely: bool,
    /// Во сколько раз быстрее идёт отсчёт. В игре — ни во сколько.
    pace: f64,
    /// Сигнал уже уходил, и сколько раз.
    pub sent: bool,
    pub sends: i64,
    /// Какие места уже слышали. Старший бит — котёнок запел сам.
    pub heard: u8,
    pub concert: Option<crate::seven::Concert>,
    /// Свет живого круга, не часть файла мира.
    choir_light: Option<LightId>,
    pub cat: Option<RainbowCat>,
    /// Сколько секунд света кот уже выпил. Вылетает только сытый.
    pub charge: f64,
    /// Уже вылетал, пока держат этот сигнал и этой ночью.
    held: bool,
    tonight: bool,
    /// Через сколько секунд снова посмотреть, до какого этапа дошли.
    pub(super) look: f64,
    /// Свет столба.
    column: Vec<LightId>,
    pub events: Vec<RainbowEvent>,
}

impl Default for Rainbow {
    fn default() -> Self {
        Self {
            arcs: 0,
            cell: None,
            hold: None,
            lonely: false,
            pace: 1.0,
            sent: false,
            sends: 0,
            heard: 0,
            concert: None,
            choir_light: None,
            cat: None,
            charge: CAT_RECHARGE,
            held: false,
            tonight: false,
            look: 0.0,
            column: Vec::new(),
            events: Vec::new(),
        }
    }
}

impl Rainbow {
    /// Из раздела `game`. Какое ядро слушается, скажет [`GameWorld::settle_core`].
    pub(super) fn read(game: &Variant) -> Self {
        let left = game.float("relay_timer", 0.0);
        Self {
            arcs: (game.int("core_arcs", 0) & 0x7F) as u8,
            cell: game.get("core_cell").and_then(super::cell),
            hold: game.flag("relay_active", false).then_some(left),
            pace: game.float("relay_speed", 1.0),
            sent: game.flag("signal_sent", false),
            sends: game.int("signal_sends", 0),
            heard: (game.int("signal_heard", 0).max(0) & 255) as u8,
            ..Self::default()
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        const NOWHERE: Cell = Cell { x: -1, y: -1 };
        game.set("core_arcs", self.arcs);
        game.set("core_cell", self.cell.unwrap_or(NOWHERE));
        game.set("relay_active", self.hold.is_some());
        game.set("relay_timer", self.hold.unwrap_or(0.0));
        game.set("relay_speed", self.pace);
        game.set("signal_sent", self.sent);
        game.set("signal_sends", self.sends);
        game.set("signal_heard", self.heard);
    }

    pub fn is_lit(&self, arc: usize) -> bool {
        self.arcs >> arc & 1 == 1
    }

    /// Сколько дуг горит.
    pub fn lit(&self) -> u32 {
        (0..ARCS.len()).filter(|&arc| self.is_lit(arc)).count() as u32
    }

    /// Какую дугу зажигать следующей. `None` — горят все.
    pub fn next_arc(&self) -> Option<usize> {
        EASY.into_iter().find(|&arc| !self.is_lit(arc))
    }

    /// Луч попал в ядро. Дуга зажигается раз и навсегда. Белый луч — не дуга.
    fn feed(&mut self, color: u8) {
        let arc = ARCS.iter().position(|&known| known == color);
        if let Some(arc) = arc.filter(|&arc| !self.is_lit(arc)) {
            self.arcs |= 1 << arc;
            self.events.push(RainbowEvent::Lit(color, self.lit()));
        }
    }

    /// Кот в ядре пьёт свет любого цвета.
    fn drink(&mut self) {
        if self.cat.is_some() || self.charge >= CAT_RECHARGE {
            return;
        }
        self.charge = (self.charge + STEP).min(CAT_RECHARGE);
        if self.charge >= CAT_RECHARGE {
            self.events.push(RainbowEvent::CatReady);
        }
    }

    /// Рассвело: следующей ночью кот вылетит снова.
    pub(super) fn rest(&mut self) {
        self.tonight = false;
    }
}

/// Запись нового ядра.
pub(super) fn record(cell: Cell) -> Variant {
    let hp = Variant::Float(CORE_HP);
    let own = vec![("hp", hp.clone()), ("max_hp", hp)];
    building::record(Kind::RainbowCore, cell, own)
}

impl GameWorld {
    fn cores(&self) -> impl Iterator<Item = Cell> + '_ {
        let cores = self.buildings.iter();
        let cores = cores.filter(|building| building.kind == Kind::RainbowCore);
        cores.map(|building| building.cell)
    }

    /// Слушается ядро из файла, а если его там нет или его сняли — поставленное последним.
    pub(super) fn settle_core(&mut self) {
        let known = self.rainbow.cell;
        let stands = |cell: &Cell| self.cores().any(|core| core == *cell);
        self.rainbow.cell = known.filter(stands).or_else(|| self.cores().last());
    }

    /// Лучи перестроились: каждое ядро узнаёт цвет, который в него упёрся.
    pub(super) fn feed_cores(&mut self) {
        let before = self.rainbow.arcs;
        for (building, placed) in self.buildings.iter().zip(self.beams.placed()) {
            let Device::Wall { lit } = placed.device else {
                continue;
            };
            if building.kind == Kind::RainbowCore && lit != 0 {
                self.rainbow.feed(lit);
                self.rainbow.drink();
            }
        }
        if self.rainbow.arcs != before {
            self.advance_signal();
        }
    }

    /// Цвет луча, который бьёт в ядро.
    fn core_light(&self) -> u8 {
        let core = self.rainbow.cell.and_then(|cell| self.building_at(cell));
        match core.map(|i| &self.beams.placed()[i].device) {
            Some(Device::Wall { lit }) => *lit,
            _ => 0,
        }
    }

    /// Ждёт ли ядро клавишу E: пока идёт отсчёт, запускать нечего, а пока поёт семёрка, её слушают.
    pub fn core_waits(&self) -> bool {
        self.rainbow.hold.is_none() && (self.rainbow.concert.is_none() || self.bell_only)
    }

    /// E продержали три секунды: пошёл отсчёт.
    pub(super) fn launch(&mut self) -> Option<Reply> {
        if self.rainbow.hold.is_some() {
            return Some(Reply::Counting);
        }
        self.rainbow.hold = Some(RELAY_TIME);
        (self.rainbow.held, self.rainbow.lonely) = (false, false);
        self.rainbow.events.push(RainbowEvent::Launched);
        self.hear(Sound::Power, -2.0, 1.0);
        self.advance_signal();
        None
    }

    /// Кот пьёт свет, а сытый после первого сигнала вылетает каждую ночь.
    pub(super) fn wake_cat(&mut self) {
        if self.rainbow.cat.is_some() {
            return;
        }
        if self.rainbow.charge < CAT_RECHARGE {
            if self.core_light() != 0 {
                self.rainbow.drink();
            }
        } else if self.rainbow.sent && self.clock.is_night() && !self.rainbow.tonight {
            self.rainbow.tonight = true;
            self.hatch_cat();
        }
    }

    /// Отсчёт до отправки. Если за это время наступает ночь, кот вылетает помочь.
    pub(super) fn hold_signal(&mut self) {
        if self.rainbow.hold.is_none() {
            return;
        }
        let ready = self.rainbow.cat.is_none() && self.rainbow.charge >= CAT_RECHARGE;
        if !self.rainbow.held && self.clock.is_night() && self.rainbow.cell.is_some() && ready {
            self.rainbow.held = true;
            self.hatch_cat();
        }
        if !self.is_attended() {
            return;
        }
        let Rainbow {
            hold: Some(left),
            pace,
            events,
            ..
        } = &mut self.rainbow
        else {
            return;
        };
        let before = *left;
        *left -= STEP * *pace;
        let now = *left;
        let passed = |mark: &f64| before > *mark && now <= *mark && now > 0.0;
        let marks = REMINDERS.into_iter().filter(passed);
        events.extend(marks.map(|mark| RainbowEvent::Left(mark as i64)));
        if now <= 0.0 {
            self.send_signal();
        }
    }

    /// Когда играют вместе, отсчёт идёт, только пока у ядра есть хоть один котик, а иначе стоит и ждёт.
    fn is_attended(&mut self) -> bool {
        if !self.is_open_to_friends() {
            return true;
        }
        let Cell { x, y } = self.rainbow.cell.unwrap_or(self.land.camp);
        let (core, reach) = (center((x, y)), MP_RELAY_HOLD_RADIUS_TILES * TILE);
        let is_near = |hero: &Hero| hero.is_outside() && hero.position.distance_to(core) < reach;
        let attended = self.cats().any(is_near);
        if core::mem::replace(&mut self.rainbow.lonely, !attended) == attended {
            self.recite_all(if attended {
                "Сигнал снова под присмотром — отсчёт идёт."
            } else {
                "Сигнал без присмотра: у ядра никого — отсчёт стоит."
            });
        }
        attended
    }

    fn send_signal(&mut self) {
        let rainbow = &mut self.rainbow;
        rainbow.hold = None;
        rainbow.sent = true;
        rainbow.sends += 1;
        let sends = rainbow.sends;
        rainbow.events.push(RainbowEvent::Sent(sends));
        self.note("signal", "", sends);
        self.each_cat(|world| world.hero.feats.cheered = true);
        self.begin_seven();
    }

    fn hatch_cat(&mut self) {
        let Cell { x, y } = self.rainbow.cell.unwrap_or(self.land.camp);
        let at = center((x, y));
        self.rainbow.cat = Some(RainbowCat::new(at));
        self.rainbow.events.push(RainbowEvent::CatOut);
        self.hear_from(at, Sound::CatMeow, -4.0, 1.15);
    }

    /// Белый столб от ядра до верха мира светит, пока держат сигнал.
    pub(super) fn light_column(&mut self) {
        let core = self.rainbow.cell.filter(|_| self.rainbow.hold.is_some());
        if core.is_some() != self.rainbow.column.is_empty() {
            return;
        }
        for light in self.rainbow.column.drain(..) {
            self.lights.remove(light);
        }
        let Some(Cell { x, y }) = core else { return };
        let (radius, power) = COLUMN;
        for y in 0..=y {
            let light = self.lights.add(Light::in_cell(x, y, radius, power));
            self.rainbow.column.push(light);
        }
    }

    /// Где котик просыпается после гибели, если в мире стоит ядро: над ним или рядом.
    pub(super) fn beside_core(&self) -> Option<Vec2> {
        let core = self.rainbow.cell?;
        let near = |dx: i32, dy: i32| {
            inside((core.x + dx).into(), (core.y + dy).into()).filter(|&cell| self.fits_hero(cell))
        };
        let place = |Cell { x, y }| center((x, y)).offset(0.0, -4.0);
        if let Some(above) = near(0, -1) {
            return Some(place(above));
        }
        (1..=AROUND).find_map(|r| {
            let ring = (-r..=r).flat_map(|dy| (-r..=r).map(move |dx| (dx, dy)));
            let ring = ring.filter(|(dx, dy)| dx.abs().max(dy.abs()) == r);
            let free = ring.filter_map(|(dx, dy)| Some((dx.abs() + dy.abs(), near(dx, dy)?)));
            // Из равных — первая сверху, потом слева.
            let best = free.min_by_key(|&(far, _)| far)?;
            Some(place(best.1))
        })
    }

    /// Встанет ли котик в эту клетку: не в стену и не в постройку.
    fn fits_hero(&self, cell: Cell) -> bool {
        let at = center((cell.x, cell.y)).offset(0.0, -4.0);
        self.building_at(cell).is_none() && !self.space().blocked(Walker::Thing, at, SIZE)
    }
}
