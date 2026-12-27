//! Извержение Адского края (scripts/world/volcano.gd). Гора живёт в worldgen,
//! расписание и последствия извержения — здесь. Случай игры оно не сдвигает.

mod crater;
mod rocks;

use super::{clock::elapsed, GameWorld};
use crate::{
    body::{cell_of, TILE},
    catalog::{
        balance::{
            LAVA_BITE, VOLCANO_AT, VOLCANO_BLAST_WARN, VOLCANO_COOL, VOLCANO_ERUPT, VOLCANO_EVERY,
            VOLCANO_REST, VOLCANO_WARN,
        },
        Form,
    },
    godot::Variant,
    hash,
    hero::{Hero, Hurt},
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{
        volcano::{POOL_TOP, RIM, SALT},
        Cell, Volcano,
    },
};
use alloc::vec::Vec;
pub use rocks::Rock;

const QUAKE_REACH: f64 = 90.0;
const FOUNTAIN_TALL: i32 = 9;
/// Радиус зарева в клетках.
pub const LIT: i32 = 40;
/// Сколько героев запоминает Game.volcano_seen (Game.MURO_SEEN_MAX).
const SEEN_MAX: usize = 256;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, State)]
pub enum VolcanoPhase {
    #[default]
    Sleep,
    Warn,
    Erupt,
    Cool,
}

#[derive(Default, State)]
pub struct Eruption {
    /// Проверяем, стоит ли ещё гора, раз в секунду и в конце извержения.
    pub alive: bool,
    /// Дым движется и в обзоре мастерской.
    pub clock: f64,
    /// Как сильно гора вздрогнула на этом шаге.
    quake: f64,
    quake_in: f64,
    rumble_in: f64,
    pub phase: VolcanoPhase,
    /// Ноль — тихо. Сразу после старта план уже есть, но первая фаза начнётся на следующем шаге.
    pub key: u32,
    /// От начала фонтана. Пока гора гудит, время отрицательное.
    pub age: f64,
    pub by_blast: bool,
    pub rocks: Vec<Rock>,
    /// Камни, которые на этом шаге разбились в пределах слышимости хоть одного котика.
    pub impacts: Vec<Vec2>,
    /// Ряды земли под лавой от кромки вправо и влево.
    pub flows: [Vec<i32>; 2],
    pub mouth_y: i32,
    last_day: i64,
    check: f64,
    rest: f64,
    repair: bool,
    visit_in: f64,
    /// Кто уже был у кромки, даже если в списке мира ему нет места.
    visited: Vec<i64>,
}

impl Eruption {
    /// Точка, откуда вылетают камни и поднимается дым.
    pub fn mouth(&self, v: Volcano) -> Vec2 {
        Vec2::new(f64::from(v.x) * TILE + 8.0, f64::from(self.mouth_y) * TILE)
    }

    pub fn warn_time(&self) -> f64 {
        if self.by_blast {
            VOLCANO_BLAST_WARN
        } else {
            VOLCANO_WARN
        }
    }

    /// Для искр, пепла и зарева в тумане.
    pub fn heat(&self) -> f64 {
        match self.phase {
            VolcanoPhase::Sleep => 0.0,
            VolcanoPhase::Warn => 0.4 * (1.0 + self.age / self.warn_time()).clamp(0.0, 1.0),
            VolcanoPhase::Erupt => 1.0,
            VolcanoPhase::Cool => 1.0 - ((self.age - VOLCANO_ERUPT) / VOLCANO_COOL).clamp(0.0, 1.0),
        }
    }

    /// Сколько столбцов склона уже под потоком.
    pub fn flow_len(&self, side: usize) -> usize {
        let all = self.flows[side].len();
        if self.phase == VolcanoPhase::Cool {
            all
        } else {
            all.min(((self.age - 1.0).max(0.0) * 1.4) as usize)
        }
    }

    /// Лампа для полутени тумана. Яркость в Godot меняется с шагом 0,05.
    pub(crate) fn light(&self, mountain: Option<Volcano>) -> Option<(Vec2, f32, f32)> {
        let power = crate::math::floor(self.heat() / 0.05 + 0.5) as f32 * 0.05;
        if power <= 0.0 {
            return None;
        }
        Some((self.mouth(mountain?), LIT as f32 * TILE as f32, power))
    }

    fn begin(&mut self, v: Volcano, key: u32, age: f64, blast: bool) {
        self.key = key.max(1);
        self.age = age;
        self.by_blast = blast;
        self.phase = VolcanoPhase::Sleep;
        self.rumble_in = 0.0;
        self.quake_in = 0.0;
        self.plan_rocks(v);
    }

    fn phase_at(age: f64) -> VolcanoPhase {
        if age < 0.0 {
            VolcanoPhase::Warn
        } else if age < VOLCANO_ERUPT {
            VolcanoPhase::Erupt
        } else if age < VOLCANO_ERUPT + VOLCANO_COOL {
            VolcanoPhase::Cool
        } else {
            VolcanoPhase::Sleep
        }
    }
}

impl GameWorld {
    pub(super) fn init_volcano(&mut self) {
        if let Some(v) = self.land.volcano {
            self.eruption.mouth_y = v.peak + POOL_TOP;
            self.check_volcano();
        }
    }

    fn check_volcano(&mut self) {
        self.eruption.alive = self.volcano_standing();
        self.eruption.check = 1.0;
    }

    /// Взрыв в кратере будит даже забитую гору. Обычный чинит стенку и во время
    /// отдыха, атомный достаёт издалека и оставляет пробоину.
    pub fn volcano_blast(&mut self, at: Cell, radius: i32, atomic: bool) {
        let Some(v) = self.land.volcano else { return };
        let e = &mut self.eruption;
        if !e.alive || e.key != 0 {
            return;
        }
        let r = if atomic { i64::from(radius.max(0)) } else { 0 };
        let dx = i64::from(at.x) - i64::from(v.x);
        let dy = i64::from(at.y) - i64::from(v.peak);
        if dx.abs() > i64::from(RIM + 1) + r || !(-3 - r..=10 + r).contains(&dy) {
            return;
        }
        e.repair |= !atomic;
        if e.rest > 0.0 {
            self.tell_all("Вулкан ещё не отдохнул после извержения. Попробуй чуть позже.");
            return;
        }
        let key = hash::vector3i(at.x, at.y, self.clock.day ^ SALT);
        e.begin(v, key, -VOLCANO_BLAST_WARN, true);
    }

    /// Отдельный шаг вулкана. При обычной игре вызывается из общего шага мира.
    pub fn step_volcano(&mut self, dt: f64, editing: bool) {
        let Some(v) = self.land.volcano else { return };
        self.eruption.clock += dt;
        self.eruption.impacts.clear();
        self.eruption.quake = 0.0;
        self.eruption.check -= dt;
        if self.eruption.check <= 0.0 {
            self.check_volcano();
        }
        if editing {
            return;
        }
        self.eruption.rest = (self.eruption.rest - dt).max(0.0);
        if core::mem::take(&mut self.eruption.repair) {
            self.mend(v);
        }
        self.advance_eruption(v, dt);
        self.eruption.visit_in -= dt;
        if self.eruption.visit_in <= 0.0 {
            self.eruption.visit_in = 0.5;
            self.each_cat(|world| world.visit_crater(v));
        }
    }

    fn climbers(&self) -> &[Variant] {
        self.rest
            .get("game")
            .unwrap_or(&Variant::Nil)
            .list("volcano_seen")
    }

    /// В старых мирах uid бывает дробным числом. Game.load_state приводит его
    /// к целому и убирает повторы до проверки предела.
    pub(super) fn restore_climbers(&mut self) {
        let mut seen = Vec::new();
        for id in self.climbers() {
            let uid = match *id {
                Variant::Int(n) => n,
                Variant::Float(n) => n as i64,
                _ => continue,
            };
            if !seen.contains(&Variant::Int(uid)) {
                seen.push(Variant::Int(uid));
                if seen.len() == SEEN_MAX {
                    break;
                }
            }
        }
        if self.climbers() != seen {
            self.set_game("volcano_seen", Variant::Array(seen));
        }
    }

    fn climbed(&self) -> bool {
        self.climbers().contains(&Variant::Int(self.uid))
    }

    /// Котику, чей ход, вулкан уже не в новинку: карточка о нём исчезает у самой кромки.
    pub fn volcano_visited(&self) -> bool {
        self.eruption.visited.contains(&self.uid) || self.climbed()
    }

    fn visit_crater(&mut self, v: Volcano) {
        if !self.eruption.alive || self.is_workshop() {
            return;
        }
        let (x, y) = cell_of(self.hero.position);
        if x.abs_diff(v.x) > (RIM + 2) as u32 || !(v.peak - 10..=v.peak + POOL_TOP).contains(&y) {
            return;
        }
        if !self.eruption.visited.contains(&self.uid) {
            self.eruption.visited.push(self.uid);
        }
        if self.hero.is_dead() || self.climbed() {
            return;
        }
        let seen = self.climbers();
        if seen.len() < SEEN_MAX {
            let mut seen = seen.to_vec();
            seen.push(self.uid.into());
            self.set_game("volcano_seen", Variant::Array(seen));
        }
        self.said.push(
            "Ты на вулкане! Динамит в кратере разбудит гору, а вода остудит лаву в камень.".into(),
        );
        self.pay_volcano();
    }

    fn advance_eruption(&mut self, v: Volcano, dt: f64) {
        let t = elapsed(self.clock.time) - VOLCANO_AT;
        let day = self.clock.day;
        if self.eruption.key == 0 {
            if self.eruption.alive
                && !self.is_workshop()
                && day > 0
                && day % i64::from(VOLCANO_EVERY) == 0
                && day != self.eruption.last_day
                && (-VOLCANO_WARN..VOLCANO_ERUPT).contains(&t)
            {
                // На сегодня попытка потрачена, даже если на месте озера камень.
                self.eruption.last_day = day;
                if !self.volcano_plugged() {
                    let key = hash::vector3i(self.land.seed as i32, day as i32, SALT);
                    self.eruption.begin(v, key, t, false);
                }
            }
            return;
        }
        // Сон до утра прерывает только плановое извержение. У взрыва свои часы.
        if self.eruption.by_blast {
            self.eruption.age += dt;
        } else if self.is_workshop()
            || day != self.eruption.last_day
            || (t - self.eruption.age).abs() > 20.0
        {
            self.end_eruption();
            return;
        } else {
            self.eruption.age = t;
        }
        let phase = Eruption::phase_at(self.eruption.age);
        if phase != self.eruption.phase {
            self.eruption.phase = phase;
            self.enter_phase(v, phase);
        }
        match phase {
            VolcanoPhase::Sleep => self.end_eruption(),
            VolcanoPhase::Warn => {}
            VolcanoPhase::Erupt | VolcanoPhase::Cool => {
                self.each_cat(Self::scorch);
                self.fly_rocks(v);
            }
        }
        if matches!(phase, VolcanoPhase::Warn | VolcanoPhase::Erupt) {
            self.rumble(dt);
        }
    }

    /// Котик в жару: саламандре он не страшен.
    fn scorch(&mut self) {
        let (x, y) = cell_of(self.hero.position);
        if !self.hero.is(Form::Salamander) && self.volcano_hot(Cell { x, y }) {
            self.volcano_hit(LAVA_BITE * self.traits.lava, Vec2::default());
        }
    }

    /// Урон приходит после шага героя. Проверяем пробуждение, «Девять жизней»
    /// и гибель сразу, как при укусе тени.
    fn volcano_hit(&mut self, damage: f64, push: Vec2) {
        if !self.hero.indoors && !self.is_workshop() && self.hero.strike(damage, push, Hurt::Lava) {
            self.check_life();
        }
    }

    fn rumble(&mut self, dt: f64) {
        let e = &mut self.eruption;
        let warning = e.phase == VolcanoPhase::Warn;
        e.quake_in -= dt;
        if e.quake_in <= 0.0 {
            e.quake_in = if warning { 2.6 } else { 1.3 };
            e.quake = if warning { 0.7 } else { 1.0 };
        }
        e.rumble_in -= dt;
        if e.rumble_in <= 0.0 {
            e.rumble_in = if warning { 3.2 } else { 2.4 };
            let near = if warning { -11.0 } else { -6.0 };
            self.hear_volcano(Sound::AtomRumble, near, 0.8);
        }
    }

    /// Доля обычного толчка камеры на этом шаге. В доме и спокойном режиме камера стоит.
    pub fn quake(&self) -> f64 {
        if self.feels_volcano(&self.hero) {
            self.eruption.quake
        } else {
            0.0
        }
    }

    /// Дошла ли до него дрожь горы.
    fn feels_volcano(&self, hero: &Hero) -> bool {
        self.volcano_gap(hero).is_some_and(|gap| gap <= QUAKE_REACH)
    }

    /// Сколько клеток от него до кратера.
    fn volcano_gap(&self, hero: &Hero) -> Option<f64> {
        let mouth = self.eruption.mouth(self.land.volcano?);
        Some(hero.position.distance_to(mouth) / TILE)
    }

    /// Гору слышно по всему краю, и чем дальше котик, тем тише.
    fn hear_volcano(&mut self, sound: Sound, volume: f64, pitch: f64) {
        self.each_cat(|world| {
            if let Some(gap) = world.volcano_gap(&world.hero) {
                world.ear.hear(sound, volume - (gap / 8.0).min(20.0), pitch);
            }
        });
    }

    fn end_eruption(&mut self) {
        let e = &mut self.eruption;
        e.key = 0;
        e.phase = VolcanoPhase::Sleep;
        e.rocks.clear();
        e.rest = VOLCANO_REST;
        e.by_blast = false;
        self.check_volcano();
    }

    fn enter_phase(&mut self, v: Volcano, phase: VolcanoPhase) {
        let line = match phase {
            VolcanoPhase::Sleep => return,
            VolcanoPhase::Warn if self.eruption.by_blast => {
                "Вулкан разбужен! Беги вниз — сейчас рванёт!"
            }
            VolcanoPhase::Warn => "Вулкан просыпается: гора гудит и дымит. Скоро извержение!",
            VolcanoPhase::Erupt => {
                self.plan_flows(v);
                if self.cats().any(|hero| self.feels_volcano(hero)) {
                    self.reveal_around(v.x, v.peak + 2, LIT);
                }
                self.fill(v);
                self.hear_volcano(Sound::Blast, -4.0, 0.55);
                "Извержение! Смотри на метки: туда падают огненные камни."
            }
            VolcanoPhase::Cool => {
                self.cool(v);
                "Вулкан затих. У горы остыли обсидиан, сера и кристаллы — собирай!"
            }
        };
        self.tell_all(line);
    }

    /// Фонтан и оба потока обжигают котика только во время извержения.
    pub fn volcano_hot(&self, c: Cell) -> bool {
        let Some(v) = self.land.volcano else {
            return false;
        };
        let e = &self.eruption;
        if e.phase != VolcanoPhase::Erupt {
            return false;
        }
        let d = c.x.abs_diff(v.x) as usize;
        if d <= 2 && (e.mouth_y - FOUNTAIN_TALL..=e.mouth_y).contains(&c.y) {
            return true;
        }
        let side = usize::from(c.x <= v.x);
        let Some(k) = d.checked_sub(RIM as usize) else {
            return false;
        };
        k < e.flow_len(side) && (e.flows[side][k] - 1..=e.flows[side][k]).contains(&c.y)
    }
}
