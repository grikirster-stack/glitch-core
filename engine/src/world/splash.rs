//! «Плюх» (scripts/entities/bird_splash.gd, ADR-025): котик-птичка роняет каплю, и там, куда она
//! упала, остаётся клякса. На жителе, коровке, вещи и постройке она едет вместе с ними, на земле
//! сохнет минуту, а вода её смывает. Тень-воровка от кляксы бросает рыбок, цветная лампа гаснет,
//! пока её не отмоют.

mod hit;

use super::{GameWorld, Phantom, STEP};
use crate::{
    body::cell_of,
    catalog::{balance::*, Machine as Kind},
    godot::Variant,
    math::Vec2,
    sound::Sound,
    splash::{Blot, BURST},
    state::State,
    worldgen::Cell,
};
use alloc::{format, vec::Vec};
use hit::{Hit, Surface};

/// Капель в воздухе и клякс вместе с ними больше не бывает.
const BLOBS: usize = 3;
const STAINS: usize = 192;
/// Столько секунд капля летит и столько помнит, кто под ней.
const FALL: f64 = 2.0;
const LOOK: f64 = 0.10;
const GRAVITY: f64 = 530.0;
/// Вбок капля летит вместе с птичкой, но не быстрее.
const DRIFT: f64 = 115.0;
/// Столько секунд птичка поджата, когда уронила каплю.
const TUCK: f64 = 0.16;
/// Сосед ворчит о кляксе на своей вывеске не чаще, чем раз в столько шагов.
const GULLS: u64 = 8 * 60;
/// Сдвиг в файле длиннее стольких точек — не с этой вещи.
const FAR: f64 = 64.0;

/// Капли и кляксы.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Splash {
    blobs: Vec<Blob>,
    /// Старые первыми.
    stains: Vec<Stain>,
    /// Сколько клякс уже было.
    count: u32,
    /// До этого шага соседи о кляксах молчат.
    calm: u64,
}

/// Капля в полёте.
#[derive(Clone, Debug, State)]
struct Blob {
    at: Vec2,
    velocity: Vec2,
    age: f64,
    /// Кто был рядом, когда она смотрела в последний раз, и через сколько секунд посмотрит снова.
    near: Vec<Target>,
    look: f64,
}

/// На ком клякса. Жителей и растения узнаём по номеру в списке, он не меняется, теней, ниндзя, червей,
/// вещи и мячики — по их собственному. Большой Мур и котёнок в мире одни.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Target {
    Building(Cell),
    Villager(usize),
    Citizen(usize),
    Giant,
    Kitten,
    Ninja(u32),
    Wild(u32),
    Cow(usize),
    Thing(u32),
    Ball(u32),
    Shade(i64),
}

#[derive(Clone, Copy, Debug, State)]
enum Place {
    /// Точка мира и клетка с тем, что в ней было. Клетка сменилась — кляксы нет. У крыши клетки нет.
    Ground(Vec2, Option<(Cell, u8)>),
    /// Сдвиг от середины цели, которая смотрит вправо.
    On(Target, Vec2),
}

#[derive(Clone, Copy, Debug, State)]
struct Stain {
    place: Place,
    angle: f64,
    size: f64,
    number: u32,
    age: f64,
    hit: Vec2,
}

impl Splash {
    /// Ни капель, ни клякс.
    pub fn is_idle(&self) -> bool {
        self.blobs.is_empty() && self.stains.is_empty()
    }

    /// Есть ли клякса на постройке в этой клетке.
    pub fn is_on(&self, building: Cell) -> bool {
        let target = Target::Building(building);
        self.stains.iter().any(|stain| stain.is_on(target))
    }

    fn add(&mut self, place: Place, angle: f64, size: f64, hit: Vec2, age: f64) {
        self.stains.push(Stain {
            place,
            angle,
            size,
            number: self.count,
            age,
            hit,
        });
        self.count += 1;
    }
}

impl Stain {
    fn is_on(&self, target: Target) -> bool {
        matches!(self.place, Place::On(other, _) if other == target)
    }
}

/// Клякса на вещи, мячике и постройке меньше, чем на котике.
fn size_on(target: Target) -> f64 {
    match target {
        Target::Building(_) | Target::Thing(_) | Target::Ball(_) => 0.66,
        _ => 0.80,
    }
}

impl GameWorld {
    /// Не горит ли лампа в этой клетке из-за кляксы. Забрать такую тоже нельзя.
    pub fn is_lamp_soiled(&self, cell: Cell) -> bool {
        let lamp = self.building_at(cell).map(|i| self.buildings[i].kind);
        lamp == Some(Kind::SignalLamp) && self.splash.is_on(cell)
    }

    /// Капли в воздухе.
    pub fn blobs(&self) -> impl Iterator<Item = Vec2> + '_ {
        self.splash.blobs.iter().map(|blob| blob.at)
    }

    /// Кляксы, которые сейчас видно, старые первыми.
    pub fn blots(&self) -> impl Iterator<Item = Blot> + '_ {
        self.splash.stains.iter().filter_map(|stain| {
            Some(Blot {
                at: self.stain_at(stain).filter(|_| self.is_shown(stain))?,
                angle: stain.angle,
                size: stain.size,
                number: stain.number,
                age: stain.age,
                on_ground: matches!(stain.place, Place::Ground(..)),
                hit: stain.hit,
            })
        })
    }

    /// Капли и кляксы в числах: по ним их сверяют с игрой.
    pub fn splash_numbers(&self) -> Vec<f64> {
        let Splash { blobs, stains, .. } = &self.splash;
        let mut numbers = Vec::from([blobs.len() as f64, stains.len() as f64]);
        for blob in blobs {
            let (at, velocity) = (blob.at, blob.velocity);
            numbers.extend([at.x(), at.y(), velocity.x(), velocity.y()]);
            numbers.extend([blob.age, blob.look]);
        }
        for stain in stains {
            let at = self.stain_at(stain).unwrap_or_default();
            let number = f64::from(stain.number);
            numbers.extend([at.x(), at.y(), stain.angle, stain.size, number, stain.age]);
        }
        numbers
    }

    /// Уронить каплю. Одно нажатие — одна.
    pub(super) fn drop_splash(&mut self) {
        let (hero, splash) = (&mut self.hero, &mut self.splash);
        let count = splash.blobs.len();
        if count >= BLOBS || count + splash.stains.len() >= STAINS {
            return;
        }
        let back = -f64::from(hero.facing) * 5.0;
        let (aside, down) = (hero.velocity.x(), hero.velocity.y());
        splash.blobs.push(Blob {
            at: hero.position + Vec2::new(back, 5.0),
            velocity: Vec2::new(aside.clamp(-DRIFT, DRIFT), (61.0 + down * 0.18).max(26.0)),
            age: 0.0,
            near: Vec::new(),
            look: 0.0,
        });
        (hero.reload, hero.tuck) = (BIRD_SPLASH_COOLDOWN, TUCK);
    }

    /// Кляксы стареют и едут, капли падают.
    pub(super) fn move_splash(&mut self) {
        for i in (0..self.splash.stains.len()).rev() {
            let stain = &mut self.splash.stains[i];
            // Мокро ли вокруг, клякса узнаёт восемь раз в секунду.
            let looks = (stain.age * 8.0) as i64 != ((stain.age + STEP) * 8.0) as i64;
            stain.age += STEP;
            let stain = *stain;
            let Some(at) = self.stain_at(&stain) else {
                self.wipe(i);
                continue;
            };
            if looks && self.is_washed(&stain, at) {
                self.wipe(i);
                self.hear_from(at.rounded(), Sound::BirdSplash, -18.0, 1.24);
            }
        }
        for i in (0..self.splash.blobs.len()).rev() {
            let mut blob = self.splash.blobs.remove(i);
            if self.fall(&mut blob) {
                self.splash.blobs.insert(i, blob);
            }
        }
    }

    /// Ход капли. `false` — её больше нет.
    fn fall(&mut self, blob: &mut Blob) -> bool {
        blob.age += STEP;
        if blob.age >= FALL {
            return false;
        }
        blob.look -= STEP;
        if blob.look <= 0.0 {
            blob.look = LOOK;
            blob.near = self.targets_near(blob.at);
        }
        let from = blob.at;
        let drop = Vec2::new(0.0, 0.5 * GRAVITY * STEP * STEP);
        let next = from + blob.velocity * STEP + drop;
        blob.velocity.y = (blob.velocity.y() + GRAVITY * STEP) as f32;
        let Some(hit) = self.trace(from, next, &blob.near) else {
            blob.at = next;
            return hit::is_over_land(next);
        };
        let at = from.lerp(next, hit.share);
        if self.is_flooded(at) {
            self.hear_from(at, Sound::BirdSplash, -19.0, 1.26);
        } else {
            self.stick(hit, at);
        }
        false
    }

    /// Капля шлёпнулась в этой точке.
    fn stick(&mut self, hit: Hit, at: Vec2) {
        let (place, size) = match hit.surface {
            Surface::Target(target) => {
                let Some(spot) = self.spot(target) else {
                    return;
                };
                // Прежнюю кляксу на той же цели закрывает новая.
                self.splash.stains.retain(|stain| !stain.is_on(target));
                (Place::On(target, spot.pin(at)), size_on(target))
            }
            Surface::Cell(cell) => {
                let tile = self.cells.tile(cell.x, cell.y);
                (Place::Ground(at, Some((cell, tile))), 1.0)
            }
            Surface::Roof => (Place::Ground(at, None), 1.0),
        };
        let pitch = 0.96 + f64::from(self.splash.count % 5) * 0.025;
        self.splash.add(place, hit.angle, size, at, 0.0);
        if let Surface::Target(target) = hit.surface {
            self.smear(target, at);
        }
        self.hear_from(at, Sound::BirdSplash, -12.0, pitch);
    }

    /// Что клякса делает с целью. В мастерской — ничего, кроме лампы.
    fn smear(&mut self, target: Target, at: Vec2) {
        match target {
            Target::Building(cell) => {
                self.receive_light();
                self.grumble(cell);
            }
            _ if self.is_workshop() => {}
            Target::Ninja(number) => {
                let mut squad = self.ninjas.iter_mut();
                if let Some(ninja) = squad.find(|ninja| ninja.number == number && ninja.hp > 1.0) {
                    ninja.hp = (ninja.hp - BIRD_SPLASH_DAMAGE).max(1.0);
                }
            }
            Target::Shade(number) => {
                let mut pack = core::mem::take(&mut self.phantoms);
                let mut shades = pack.iter_mut().filter(|shade| shade.number == number);
                let is_afraid = |shade: &&mut Phantom| shade.stolen() > 0 || shade.is_spy();
                if let Some(shade) = shades.next().filter(is_afraid) {
                    shade.drop_fish(self);
                    shade.scare(BIRD_SPLASH_FLEE, at);
                }
                self.phantoms = pack;
            }
            _ => {}
        }
    }

    /// Кляксу на вывеске двора сосед по ярмарке замечает. Ни очков, ни ссоры она не стоит (`_react`).
    fn grumble(&mut self, cell: Cell) {
        let step = self.threat.steps;
        let bot = self.sign_at(cell).filter(|_| !self.is_workshop());
        if let Some(bot) = bot.filter(|_| step >= self.splash.calm) {
            self.splash.calm = step + GULLS;
            self.tell_all(&format!("{}: «Опять чайки!»", bot.name()));
        }
    }

    /// Убрать кляксу под этим номером.
    fn wipe(&mut self, i: usize) {
        let stain = self.splash.stains.remove(i);
        if matches!(stain.place, Place::On(Target::Building(_), _)) {
            self.receive_light();
        }
    }

    /// Где клякса сейчас. `None` — того, на ком она была, больше нет, или она высохла.
    fn stain_at(&self, stain: &Stain) -> Option<Vec2> {
        match stain.place {
            Place::On(target, shift) => Some(self.spot(target)?.place(shift)),
            Place::Ground(at, tile) => {
                let same = |(Cell { x, y }, tile)| self.cells.tile(x, y) == tile;
                let stays = tile.is_none_or(same) && stain.age < BIRD_SPLASH_GROUND_TIME;
                stays.then_some(at)
            }
        }
    }

    fn is_shown(&self, stain: &Stain) -> bool {
        match stain.place {
            Place::On(target, _) => self.spot(target).is_some_and(|spot| spot.is_seen),
            Place::Ground(..) => true,
        }
    }

    fn is_washed(&self, stain: &Stain, at: Vec2) -> bool {
        let Place::On(target, _) = stain.place else {
            // Клякса лежит на самом краю клетки, а мочит её вода снаружи.
            return self.is_flooded(at + Vec2::new(0.0, -1.0).rotated(stain.angle) * 1.5);
        };
        if !self.is_shown(stain) {
            return false;
        } else if self.is_flooded(at) {
            return true;
        }
        // В клетку лампы вода не течёт, зато стоит у неё на макушке.
        let Target::Building(cell) = target else {
            return false;
        };
        let top = f64::from(cell.y * 16);
        let is_high = at.y() <= top + 4.0;
        is_high && self.is_lamp_soiled(cell) && self.is_flooded(Vec2::new(at.x(), top - 0.5))
    }

    // ------------------------------------------------------------------ ВЕДРО И ФАЙЛ

    /// Клетки, в которых клякса ждёт воды: своя, а за ней та, что над ней.
    fn soiled(&self) -> impl Iterator<Item = (usize, Cell)> + '_ {
        let stains = self.splash.stains.iter().enumerate();
        stains.filter_map(|(i, stain)| {
            let at = self.stain_at(stain).filter(|_| self.is_shown(stain))?;
            let cell = match stain.place {
                Place::On(Target::Building(cell), _) | Place::Ground(_, Some((cell, _))) => cell,
                _ => {
                    let (x, y) = cell_of(at);
                    Cell { x, y }
                }
            };
            Some((i, cell))
        })
    }

    /// Куда лить воду из ведра, чтобы смыть кляксу.
    pub(super) fn rinse_cells(&self) -> Vec<Cell> {
        let soiled = self.soiled();
        soiled
            .flat_map(|(_, cell)| {
                [
                    cell,
                    Cell {
                        y: cell.y - 1,
                        ..cell
                    },
                ]
            })
            .collect()
    }

    /// Смыть кляксу водой, вылитой в эту клетку: ту, что в ней самой, а нет её — ту, что под ней.
    pub(super) fn rinse(&mut self, cell: Cell) {
        let mut found = None;
        for (i, place) in self.soiled() {
            if place == cell {
                found = Some(i);
                break;
            } else if place
                == (Cell {
                    y: cell.y + 1,
                    ..cell
                })
            {
                found = Some(i);
            }
        }
        if let Some(i) = found {
            self.wipe(i);
        }
    }

    /// Клякса на постройке для файла.
    pub(super) fn save_splash(&self, building: Cell) -> Option<Vec2> {
        self.shift_on(Target::Building(building))
    }

    /// Клякса на вещи под этим номером для файла.
    pub(super) fn save_splash_on(&self, thing: u32) -> Option<Vec2> {
        self.shift_on(Target::Thing(thing))
    }

    /// Клякса на мячике под этим номером для файла.
    pub(super) fn save_splash_on_ball(&self, ball: u32) -> Option<Vec2> {
        self.shift_on(Target::Ball(ball))
    }

    fn shift_on(&self, target: Target) -> Option<Vec2> {
        self.splash
            .stains
            .iter()
            .find_map(|stain| match stain.place {
                Place::On(other, shift) if other == target => Some(shift),
                _ => None,
            })
    }

    /// Вернуть из файла кляксу на постройке.
    pub(super) fn restore_splash(&mut self, building: Cell, saved: Option<&Variant>) {
        self.restore_on(Target::Building(building), saved);
    }

    pub(super) fn restore_splash_on(&mut self, thing: u32, saved: Option<&Variant>) {
        self.restore_on(Target::Thing(thing), saved);
    }

    fn restore_on(&mut self, target: Target, saved: Option<&Variant>) {
        let Some(&Variant::Vector2([x, y])) = saved else {
            return;
        };
        let shift = Vec2 { x, y };
        let is_near = x.is_finite() && y.is_finite() && shift.length() <= FAR;
        if is_near && self.splash.stains.len() < STAINS {
            let place = Place::On(target, shift);
            let size = size_on(target);
            self.splash
                .add(place, 0.0, size, Vec2::default(), BURST + 0.01);
        }
    }
}
