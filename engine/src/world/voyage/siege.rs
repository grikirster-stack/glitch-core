//! Заправка котолёта и последняя ночь. Радужное ядро рядом наполняет бак, тени и ниндзя сбегаются
//! не пустить котика и точат щит, а крепость вокруг убавляет их отряд. Правила — раздел «Заправка и
//! крепость» в scripts/world/voyage.gd.

use super::{GameWorld, Port, VoyageEvent};
use crate::{
    body::center,
    catalog::{
        balance::{MP_SCALE_PLAYERS, NIGHT_START},
        Machine as Kind, Tile,
    },
    math::Vec2,
    night::Shadow,
    rng::Rng,
    sound::Sound,
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::{clock::STEP, ARCS},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Столько секунд наполняется бак, а к звезде — вот столько: котёнок Мурры знает, что котолёт вернётся, и
/// никто его не держит.
pub(super) const FILL: f64 = 90.0;
const SEND_OFF: f64 = 20.0;
/// Ядро заряжает котолёт не дальше стольких клеток от него.
pub(in crate::world) const CORE: i32 = 16;
/// Для рейса в знакомый край хватает трёх дуг, для нового нужны все.
const KNOWN: u32 = 3;
/// Полный щит. Каждый, кто подошёл ближе стольких клеток, точит его, а без врагов он отрастает.
pub(super) const SHIELD: f64 = 100.0;
const NEAR: i32 = 6;
/// Отошёл не дальше стольких клеток — гнать его всё ещё пора.
const SLACK: i32 = 5;
const GNAW: f64 = 4.0;
const HEAL: f64 = 6.0;
/// Сточенный щит держит заправку, пока не отрастёт до стольких.
pub(super) const ENOUGH: f64 = 40.0;
/// Крепость считают на столько клеток вокруг, раз в секунду.
const FORT: i32 = 12;
const COUNT: f64 = 1.0;
/// На каких долях бака приходят волны отряда.
const WAVES: [f64; 3] = [0.0, 0.35, 0.72];
/// Столбец из стольких блоков — башня.
const TOWER: i32 = 5;

/// Из этих блоков сложена крепость.
const WALLS: [Tile; 13] = [
    Tile::STONE,
    Tile::SAND,
    Tile::LOG,
    Tile::GLASS,
    Tile::STEEL_WALL,
    Tile::ROOM_PANEL,
    Tile::DOOR,
    Tile::DOOR_OPEN,
    Tile::COPPER_BLOCK,
    Tile::IRON_BLOCK,
    Tile::CRYSTAL_BLOCK,
    Tile::VENT_GRATE,
    Tile::ICE,
];

/// Какой крепостью стал двор и сколько врагов придёт к котолёту за ночь.
pub(super) struct Rank {
    from: i32,
    pub name: &'static str,
    ninjas: u32,
    shades: u32,
}

pub(super) const RANKS: [Rank; 4] = {
    const fn rank(from: i32, name: &'static str, ninjas: u32, shades: u32) -> Rank {
        Rank {
            from,
            name,
            ninjas,
            shades,
        }
    }
    [
        rank(0, "Палатка", 4, 4),
        rank(30, "Деревянный форт", 3, 2),
        rank(80, "Каменный замок", 2, 1),
        rank(150, "Хрустальная цитадель", 1, 0),
    ]
};

/// Часть отряда, которая придёт, когда бак дойдёт до этой доли.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Wave {
    at: f64,
    ninjas: u32,
    shades: u32,
}

/// Враг у котолёта и его номер.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(in crate::world) enum Foe {
    Ninja(u32),
    Shade(i64),
}

/// Заправка и всё, что ей мешает.
#[derive(Clone, Debug, Default, State)]
pub struct Siege {
    /// Бак наполняется, и стоит ли он сейчас.
    pub fuels: bool,
    pub paused: bool,
    /// Ядро рядом. Сколько дуг в нём горит и сколько нужно.
    pub core: bool,
    pub arcs: u32,
    pub need: u32,
    /// Сколько врагов у самого котолёта.
    pub foes: u32,
    /// Сила крепости и её место в списке [`RANKS`].
    pub fort: i32,
    pub rank: usize,
    waves: Vec<Wave>,
    /// Через сколько секунд снова мерить крепость.
    pub(super) wait: f64,
}

/// Отряд по волнам: ниндзя больше к концу ночи, теней — в начале. Заправку прервала загрузка —
/// прошедшие волны не повторяются, а последняя из них приходит сразу.
fn waves(ninjas: u32, shades: u32, from: f64) -> Vec<Wave> {
    let count = WAVES.len() as u32;
    let part = |all: u32, i: u32| (i + 1) * all / count - i * all / count;
    let mut list: Vec<Wave> = Vec::new();
    for i in 0..count {
        let (ninjas, shades) = (part(ninjas, i), part(shades, count - 1 - i));
        if ninjas + shades > 0 {
            let at = WAVES[list.len()];
            list.push(Wave { at, ninjas, shades });
        }
    }
    let passed = list.iter().rposition(|wave| wave.at <= from);
    list.drain(..passed.unwrap_or(0));
    if let Some(first) = list.first_mut() {
        first.at = first.at.max(from);
    }
    list
}

impl Siege {
    /// Бак дошёл до следующей волны. Второе — последняя ли она, а `None` — пришла в самом начале.
    fn next_wave(&mut self, fuel: f64) -> Option<(Wave, Option<bool>)> {
        // Так же нестрого доли сравнивает Godot (`is_equal_approx`).
        const SAME: f64 = 0.00001;
        let wave = *self.waves.first()?;
        if fuel < wave.at || fuel >= 1.0 {
            return None;
        }
        self.waves.remove(0);
        let first = (fuel - wave.at).abs() < SAME;
        Some((wave, (!first).then_some(self.waves.is_empty())))
    }
}

impl GameWorld {
    /// Шаг заправки (`_tick_fuel`).
    pub(super) fn tend_siege(&mut self) {
        let Some(place) = self.voyage.rocket.as_ref().map(|rocket| rocket.cell) else {
            return;
        };
        if self.is_story() && !self.is_launch_night() {
            return;
        }
        self.voyage.siege.wait -= STEP;
        if self.voyage.siege.wait <= 0.0 {
            let fort = self.fort(place);
            let rank = RANKS.iter().rposition(|rank| fort >= rank.from);
            let siege = &mut self.voyage.siege;
            (siege.wait, siege.fort, siege.rank) = (COUNT, fort, rank.unwrap_or(0));
        }
        if self.is_port() {
            // Котолёт порта заправлен всегда, и ночью никто к нему не бежит.
            if let Some(rocket) = &mut self.voyage.rocket {
                (rocket.fuel, rocket.hp) = (1.0, SHIELD);
            }
            let siege = &mut self.voyage.siege;
            (siege.fuels, siege.paused, siege.foes) = (false, false, 0);
            return;
        }
        if self.needs_no_fuel() {
            // В гости и домой летят без заправки. Бак ждёт рейса в край таким, какой он есть.
            let siege = &mut self.voyage.siege;
            (siege.fuels, siege.paused) = (false, false);
            return;
        }
        let to = self.course();
        // К звезде и в новый мир провожают без ночи и без врагов.
        let is_calm = matches!(to, Some(Port::Star(_) | Port::Cradle));
        let known = match to {
            Some(Port::Land(to)) => self.voyage.visited.contains(&to),
            // Рейс к соседям — как в знакомый край.
            Some(Port::World(_)) => true,
            _ => is_calm,
        };
        let core = self.rainbow.cell.is_some_and(|cell| {
            (cell.x - place.x).abs() <= CORE && (cell.y - place.y).abs() <= CORE
        });
        let foes = self.raiders(NEAR).count() as u32;
        let arcs = if core { self.rainbow.lit() } else { 0 };
        let dark = self.clock.is_night();
        let loaded = self.is_loaded();

        let voyage = &mut self.voyage;
        let (Some(rocket), siege) = (&mut voyage.rocket, &mut voyage.siege) else {
            return;
        };
        let need = if known { KNOWN } else { ARCS.len() as u32 };
        (siege.core, siege.arcs, siege.need, siege.foes) = (core, arcs, need, foes);
        rocket.hp = if foes > 0 {
            (rocket.hp - GNAW * f64::from(foes) * STEP).max(0.0)
        } else {
            (rocket.hp + HEAL * STEP).min(SHIELD)
        };
        if rocket.fuel >= 1.0 {
            siege.fuels = false;
            return;
        }
        let lit = core && arcs >= need;
        if !siege.fuels {
            // Без груза никто не улетает: дуги зажгли ради сигнала.
            if lit && rocket.build >= 1.0 && loaded {
                if is_calm {
                    (siege.fuels, siege.paused) = (true, false);
                    voyage.events.push(VoyageEvent::SendOff);
                    self.hear(Sound::Power, -6.0, 1.3);
                } else {
                    self.begin_siege();
                }
            }
            return;
        }
        let paused = siege.paused;
        siege.paused = !lit || rocket.hp <= 0.0 || paused && rocket.hp < ENOUGH;
        if siege.paused {
            if !paused {
                voyage.events.push(VoyageEvent::Paused(lit));
            }
            return;
        } else if paused {
            voyage.events.push(VoyageEvent::Resumed);
        }
        let fill = if is_calm { SEND_OFF } else { FILL };
        rocket.fuel = (rocket.fuel + STEP / fill).min(1.0);
        if !dark {
            // Рассвело — остальные разошлись.
            siege.waves.clear();
        }
        self.send_waves();
        if self.voyage.fuel() >= 1.0 {
            self.voyage.siege.fuels = false;
            self.voyage.events.push(VoyageEvent::Full);
            self.hear(Sound::Power, -4.0, 1.2);
        }
    }

    /// Последняя ночь наступает сразу, и первые враги уже бегут. В главе кампании их зовёт она сама, а
    /// тут выходит только первая тень: от полного отряда новичку не отбиться.
    fn begin_siege(&mut self) {
        if !self.clock.is_night() {
            self.clock.time = NIGHT_START + 0.005;
        }
        let from = self.voyage.fuel();
        let alive = self.cats().filter(|hero| !hero.is_dead()).count();
        let more = alive.clamp(1, MP_SCALE_PLAYERS as usize) as u32 - 1;
        let siege = &mut self.voyage.siege;
        (siege.fuels, siege.paused) = (true, false);
        if self.mission.is_some() {
            self.storm(more, 1 + more);
            self.voyage.events.push(VoyageEvent::FirstNight);
        } else {
            let Rank { ninjas, shades, .. } = RANKS[siege.rank];
            siege.waves = waves(ninjas + more, shades + more, from);
            self.send_waves();
            self.voyage.events.push(VoyageEvent::LastNight);
        }
        self.hear(Sound::Alarm, -6.0, 1.0);
    }

    fn send_waves(&mut self) {
        let fuel = self.voyage.fuel();
        while let Some((wave, last)) = self.voyage.siege.next_wave(fuel) {
            self.storm(wave.ninjas, wave.shades);
            if let Some(last) = last {
                self.voyage.events.push(VoyageEvent::Raid { last });
                self.hear(Sound::Alarm, -8.0, 1.0);
            }
        }
    }

    /// Ниндзя встают по краям площадки, тени — подальше, в темноте.
    pub(in crate::world) fn storm(&mut self, ninjas: u32, shades: u32) {
        let Some(base) = self.pad() else { return };
        let mut rng = Rng::new(self.land.seed ^ 0x5EED ^ self.voyage.flights);
        let far = |i: u32, from: f64, step: f64| {
            let far = from + f64::from(i) * step;
            if i % 2 == 0 {
                -far
            } else {
                far
            }
        };
        for i in 0..ninjas {
            let x = base.x() + far(i, 220.0, 30.0);
            self.post_ninja(rng.word(), x, base.y());
        }
        for i in 0..shades {
            let at = base.offset(far(i, 320.0, 40.0), -40.0);
            self.summon(Shadow::Echo, at);
        }
    }

    /// Середина клетки, на которой стоит котолёт.
    fn pad(&self) -> Option<Vec2> {
        let Cell { x, y } = self.voyage.rocket.as_ref()?.cell;
        Some(center((x, y)))
    }

    /// Кто из врагов не дальше стольких клеток от котолёта. Сначала ниндзя, как в игре.
    fn raiders(&self, cells: i32) -> impl Iterator<Item = (Foe, Vec2)> + '_ {
        let ninjas = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
        let ninjas = ninjas.map(|ninja| (Foe::Ninja(ninja.number), ninja.position));
        let shades = self.phantoms.iter().filter(|shade| shade.alive);
        let shades = shades.map(|shade| (Foe::Shade(shade.number), shade.position));
        let (pad, reach) = (self.pad(), f64::from(cells * 16));
        let near = move |at: Vec2| pad.is_some_and(|pad| at.distance_to(pad) <= reach);
        ninjas.chain(shades).filter(move |&(_, at)| near(at))
    }

    /// Сила крепости: блок выше земли — 1, башня — ещё 10, светильник — 5, но все вместе не больше
    /// 30, а крыша, под которой можно спрятаться, — 10.
    fn fort(&self, place: Cell) -> i32 {
        let tile = |x: i32, y: i32| Tile(self.cells.tile(x, y));
        let solid = |x: i32, y: i32| self.space().def(x, y).solid;
        let (mut strength, mut lamps, mut roof) = (0, 0, false);
        for x in (place.x - FORT).max(0)..=(place.x + FORT).min(WIDTH as i32 - 1) {
            let ground = i32::from(self.land.surface[x as usize]);
            let mut blocks = 0;
            for y in (place.y - FORT - 6).max(0)..ground.min(HEIGHT as i32) {
                let block = tile(x, y);
                if WALLS.contains(&block) {
                    blocks += 1;
                    let free = |down: i32| tile(x, y + down) == Tile::AIR;
                    roof |= y + 2 < ground
                        && (x - place.x).abs() > 1
                        && free(1)
                        && free(2)
                        && (3..6).any(|down| solid(x, y + down));
                } else if block == Tile::LIGHT_CRYSTAL && y < ground - 1 {
                    lamps += 1;
                }
            }
            strength += blocks + if blocks >= TOWER { 10 } else { 0 };
        }
        let near =
            |cell: Cell| (cell.x - place.x).abs() <= FORT && (cell.y - place.y).abs() <= FORT;
        let fires = self.buildings.iter();
        let fires = fires.filter(|b| matches!(b.kind, Kind::Burner | Kind::Pharos) && near(b.cell));
        lamps += fires.count() as i32;
        strength + (lamps * 5).min(30) + if roof { 10 } else { 0 }
    }

    /// Дымом к котолёту ниндзя не шагает: щит точат те, кто дошёл сам.
    pub(in crate::world) fn is_at_rocket(&self, at: Vec2) -> bool {
        let reach = f64::from((NEAR + 1) * 16);
        self.pad().is_some_and(|pad| at.distance_to(pad) <= reach)
    }
}

/// Строка о котолёте, пока он заправляется, — как карточка «Сейчас» в игре.
#[derive(Clone, Debug, PartialEq)]
pub struct Watch {
    pub text: &'static str,
    pub detail: String,
    /// Сколько набралось и сколько нужно: проценты бака, а для щита — его сила.
    pub have: i32,
    pub need: i32,
    /// Куда бежать: к врагу или к дверце.
    pub at: Vec2,
}

impl GameWorld {
    /// Кого гнать первым: ближайшего к котику врага у котолёта. Он отошёл недалеко — всё ещё его:
    /// ниндзя ходит по самой границе, и строка мигала бы.
    fn foe_to_chase(&mut self) -> Option<Vec2> {
        let hero = self.hero.position;
        let mut best: Option<(Foe, Vec2, f64)> = None;
        for (foe, at) in self.raiders(NEAR) {
            let far = at.distance_to(hero);
            if best.is_none_or(|(.., least)| far < least) {
                best = Some((foe, at, far));
            }
        }
        let chased = self.focus.chased;
        if best.is_none() {
            let mut around = self.raiders(NEAR + SLACK);
            if let Some((_, at)) = around.find(|&(foe, _)| chased == Some(foe)) {
                return Some(at);
            }
        }
        self.focus.chased = best.map(|(foe, ..)| foe);
        best.map(|(_, at, _)| at)
    }

    /// Что сейчас важно у котолёта. `None` — он не заправляется или в ядре погасли дуги.
    pub fn watch_rocket(&mut self) -> Option<Watch> {
        if !self.is_loaded() || !self.voyage.siege.fuels {
            return None;
        }
        let foe = self.foe_to_chase();
        let rocket = self.voyage.rocket.as_ref()?;
        let siege = &self.voyage.siege;
        let dark = !siege.core || siege.arcs < siege.need;
        if foe.is_none() && siege.paused && dark {
            return None;
        }
        let (tank, shield) = ((rocket.fuel * 100.0) as i32, rocket.hp as i32);
        let full = |detail: String| {
            let wait = if siege.paused { " — пауза!" } else { "" };
            format!("заправка {tank}%{wait} · {detail}")
        };
        let door = center((rocket.cell.x, rocket.cell.y)).offset(0.0, -8.0);
        let watch = |text, detail, have, need, at| Watch {
            text,
            detail,
            have,
            need,
            at,
        };
        Some(if let Some(at) = foe {
            // Щит точат те, кто рядом: бежать к ближайшему из них, а не к дверце.
            let detail = full(format!("щит {shield}/{SHIELD:.0}"));
            watch("Прогони всех от котолёта!", detail, tank, 100, at)
        } else if siege.paused {
            let detail = full("никого не подпускай".into());
            watch("Щит котолёта растёт", detail, shield, ENOUGH as i32, door)
        } else if !self.clock.is_night() && siege.foes == 0 {
            // Рассвело, отряд ушёл: защищать не от кого, осталось дождаться бака.
            let detail = format!("тени ушли — собирайся в путь · бак {tank}%");
            watch("Котолёт заправляется", detail, tank, 100, door)
        } else {
            let detail = full(self.voyage.fort_words());
            watch("Защищай котолёт!", detail, tank, 100, door)
        })
    }
}
