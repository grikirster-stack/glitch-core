//! Лучи света — трассировка по клеткам (ADR-005) и такты логики (docs/logic.md).
//! Правила — scripts/world/beams.gd, постройки на пути луча — в [`device`].

mod device;
mod doors;
mod garlands;

pub use device::{Accumulator, Delay, Device, Placed, Printer, Pulse, Seen, Signal};
pub(crate) use doors::leaf;
pub use doors::Doors;
pub use garlands::Garland;

use crate::{
    catalog::{balance::LOGIC_HZ, Tile},
    state::State,
    terrain::{HEIGHT, WIDTH},
};
use alloc::{collections::BTreeMap, vec, vec::Vec};

/// Цвет луча — сумма каналов: красный и зелёный дают жёлтый, все три — белый.
pub const RED: u8 = 1;
pub const GREEN: u8 = 2;
pub const BLUE: u8 = 4;
pub const WHITE: u8 = 7;

/// Стороны: вправо, вниз, влево, вверх, затем диагонали вправо-вниз, влево-вниз,
/// влево-вверх, вправо-вверх. Шаг наискосок стоит одну клетку, как и прямой.
pub const STEPS: [(i32, i32); 8] = [
    (1, 0),
    (0, 1),
    (-1, 0),
    (0, -1),
    (1, 1),
    (-1, 1),
    (-1, -1),
    (1, -1),
];

/// Носик нейрона — выход. Даже если его бит остался в памяти старого мира,
/// вес на этой стороне не участвует ни в такте логики, ни в уроке.
pub(crate) fn neuron_inputs(dir: usize, mask: u8) -> u8 {
    mask & 15 & !(1 << (dir & 3))
}

pub(crate) fn neuron_sum(weights: [i32; 4], lit: u8) -> i32 {
    (0..4)
        .filter(|i| lit & (1 << i) != 0)
        .map(|i| weights[i])
        .sum()
}

const DOOR: u8 = Tile::LIGHT_DOOR.0;
const DOOR_OPEN: u8 = Tile::LIGHT_DOOR_OPEN.0;

/// Страховка от безумной постройки, не правило игры.
const RAYS_MAX: usize = 2048;
const STEPS_MAX: usize = 65536;
/// Каждый уровень схемы — ещё проход, поэтому двух мало.
const PASSES_MAX: usize = 12;

/// Больше стольких тактов за кадр не догоняем.
const CATCH_UP: usize = 3;

pub type Cell = [i32; 2];

/// Прямой участок луча от источника или постройки до следующей преграды.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Segment {
    pub from: Cell,
    /// Последняя освещённая клетка или стена, в которую луч упёрся.
    pub to: Cell,
    pub dir: u8,
    pub color: u8,
    /// Сколько клеток воздуха освещено.
    pub air: i32,
    /// Ниточка огонька: логика её видит, но она не светит.
    pub thin: bool,
}

impl Segment {
    fn cells(&self) -> impl Iterator<Item = usize> {
        let (dx, dy) = STEPS[usize::from(self.dir)];
        let [x, y] = self.from;
        (1..=self.air).map(move |i| index([x + dx * i, y + dy * i]))
    }
}

/// Где луч оборвался.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Break {
    pub cell: Cell,
    pub color: u8,
    /// Упёрся в стену. Иначе кончилась длина.
    pub wall: bool,
    /// Сколько клеток ещё прошёл бы белый луч сквозь стену, по сторонам.
    pub reach: [Option<i32>; 8],
}

/// Цвет света в клетке.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Light {
    pub any: u8,
    /// Без ниточек огонька: только этот свет освещает мир.
    pub strong: u8,
}

/// Встреча луча с постройкой или дверью. По ним видно, что схема ещё не успокоилась:
/// у соседних построек отрезка между ними нет.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
struct Hit {
    cell: usize,
    dir: u8,
    color: u8,
    thin: bool,
}

/// Итог прохода по всем лучам.
#[derive(Clone, Debug, Default, State)]
struct Pass {
    segments: Vec<Segment>,
    breaks: Vec<Break>,
    hits: Vec<Hit>,
    doors: Vec<usize>,
    /// Кто в них светит: клетка двери и номер источника.
    openers: Vec<(usize, usize)>,
    /// Цвет, дошедший до глухой постройки вплотную, и источники её света.
    walls: BTreeMap<usize, (u8, Vec<usize>)>,
}

impl Pass {
    fn same(&self, other: &Self) -> bool {
        self.segments == other.segments && self.breaks == other.breaks && self.hits == other.hits
    }

    fn close(&mut self, ray: &Ray, to: Cell, air: i32) {
        if air > 0 {
            let Signal { dir, color } = ray.out;
            self.segments.push(Segment {
                from: ray.at,
                to,
                dir,
                color,
                air,
                thin: ray.thin,
            });
        }
    }

    fn reach_door(&mut self, cell: usize, ray: &Ray) {
        self.doors.push(cell);
        self.openers.push((cell, ray.source));
    }

    fn reach_wall(&mut self, cell: usize, ray: &Ray) {
        let (color, sources) = self.walls.entry(cell).or_default();
        *color |= ray.out.color;
        if !sources.contains(&ray.source) {
            sources.push(ray.source);
        }
    }

    /// Ниточка огонька кончается в воздухе по своей природе, для неё обрыва нет.
    fn snap(&mut self, ray: &Ray, cell: Cell, wall: bool, reach: Option<i32>) {
        if ray.thin {
            return;
        }
        let Signal { dir, color } = ray.out;
        let known = |b: &Break| b.cell == cell && b.color == color && b.wall == wall;
        let number = self
            .breaks
            .iter()
            .position(known)
            .unwrap_or(self.breaks.len());
        if number == self.breaks.len() {
            self.breaks.push(Break {
                cell,
                color,
                wall,
                reach: [None; 8],
            });
        }
        if color == WHITE {
            let side = &mut self.breaks[number].reach[usize::from(dir)];
            *side = reach.max(*side);
        }
    }
}

#[derive(Clone, Copy)]
struct Ray {
    at: Cell,
    out: Signal,
    /// Сколько клеток осталось и сколько было у источника.
    left: i32,
    budget: i32,
    thin: bool,
    /// Источник в списке построек. Луч помнит его после зеркал, призм и смесителей.
    source: usize,
}

/// Лучи мира: постройки, через которые они идут, и последняя картина света.
#[derive(Default, State)]
pub struct Beams {
    /// Порядок постройки: по нему идут источники.
    placed: Vec<Placed>,
    picture: Pass,
    light: BTreeMap<usize, Light>,
    /// Растёт, когда картина сменилась.
    changed: u64,
    dirty: bool,
    late: bool,
    tick: Option<i64>,
    garlands: garlands::Garlands,
    /// Кому за последнее перестроение сменили приказ. Хозяйство узнаёт об этом сразу после него.
    #[state(skip)]
    told: Vec<usize>,
    /// Номер постройки в клетке плюс один. Память живёт между перестроениями, и сейчас в ней пусто.
    #[state(skip)]
    at: Vec<u32>,
}

impl Beams {
    pub fn placed(&self) -> &[Placed] {
        &self.placed
    }

    /// Постройка в клетке для изменения. Карту лучей после этого надо перестроить.
    pub fn at_mut(&mut self, cell: usize) -> Option<&mut Placed> {
        self.dirty = true;
        self.placed.iter_mut().find(|placed| placed.cell == cell)
    }

    /// Своего луча у постройки сейчас нет.
    pub(crate) fn is_dark(&self, number: usize) -> bool {
        self.placed[number].shine().is_none()
    }

    /// Поправить постройку по номеру. Лучи перестроятся, если `change` ответит `true`.
    pub(crate) fn tune(&mut self, number: usize, change: impl FnOnce(&mut Device) -> bool) {
        self.dirty |= change(&mut self.placed[number].device);
    }

    /// То же, но перестроиться лучи соберутся только после [`Beams::notice`]. Если они
    /// перестроятся раньше по другой причине, увидят постройку уже новой.
    pub(crate) fn tune_late(&mut self, number: usize, change: impl FnOnce(&mut Device)) {
        change(&mut self.placed[number].device);
        self.late = true;
    }

    /// Та же схема для пробы: что будет, если что-нибудь в ней переключить.
    pub(crate) fn sketch(&self) -> Self {
        Self {
            placed: self.placed.clone(),
            ..Self::default()
        }
    }

    /// Переключить рычаг.
    pub(crate) fn flip(&mut self, number: usize) {
        if let Device::Gate { open, .. } = &mut self.placed[number].device {
            *open = !*open;
        }
    }

    /// Постройки отработали свой шаг и заметили, что с ними сделали.
    pub(crate) fn notice(&mut self) {
        self.dirty |= core::mem::take(&mut self.late);
    }

    pub fn place(&mut self, cell: usize, dir: u8, device: Device) {
        self.placed.push(Placed { cell, dir, device });
        self.dirty = true;
    }

    pub fn remove(&mut self, cell: usize) {
        self.placed.retain(|placed| placed.cell != cell);
        self.dirty = true;
    }

    /// Изменилась клетка мира или источник.
    pub fn mark_dirty(&mut self) {
        self.dirty = true;
    }

    pub fn is_dirty(&self) -> bool {
        self.dirty
    }

    pub fn changed(&self) -> u64 {
        self.changed
    }

    pub fn segments(&self) -> &[Segment] {
        &self.picture.segments
    }

    pub fn breaks(&self) -> &[Break] {
        &self.picture.breaks
    }

    /// Двери на луче, в которые он попал: закрытая упёрлась, открытая пропустила.
    pub fn lit_doors(&self) -> &[usize] {
        &self.picture.doors
    }

    /// Чей луч в них попал: клетка двери и номер источника.
    pub(crate) fn openers(&self) -> &[(usize, usize)] {
        &self.picture.openers
    }

    pub fn light(&self) -> &BTreeMap<usize, Light> {
        &self.light
    }

    /// Цвет луча в этой клетке, вместе с ниточками огонька. Ноль — темно.
    pub(crate) fn color_at(&self, cell: usize) -> u8 {
        self.light.get(&cell).map_or(0, |light| light.any)
    }

    /// Номера источников, чей сильный луч кончается в глухой постройке этой клетки.
    pub(crate) fn sources_of(&self, cell: usize) -> &[usize] {
        let wall = self.picture.walls.get(&cell);
        wall.map_or(&[], |(_, sources)| sources)
    }

    /// Номера построек, которым за последнее перестроение сменили приказ.
    pub(crate) fn take_told(&mut self) -> Vec<usize> {
        core::mem::take(&mut self.told)
    }

    /// Клетки глухих построек, в которых кончается сильный луч, и номера его источников.
    pub fn sources(&self) -> impl Iterator<Item = (usize, &[usize])> {
        self.picture
            .walls
            .iter()
            .map(|(&cell, (_, sources))| (cell, sources.as_slice()))
    }

    /// Гирлянды, по которым бегут огоньки, по клетке левого фонарика.
    pub fn garlands(&self) -> &BTreeMap<usize, Garland> {
        &self.garlands.lines
    }

    /// Довести логику до времени забега. Первый вызов, загрузка и большой скачок ставят
    /// часы сразу. Небольшой шаг назад (поправка по сети) просто ждём. `true` — был такт.
    pub fn clock(&mut self, seconds: f64, tiles: &[u8]) -> bool {
        self.ticks(seconds, tiles).is_some()
    }

    /// От первого до последнего выполненного такта. Пропущенные при скачке времени не входят.
    pub(crate) fn ticks(
        &mut self,
        seconds: f64,
        tiles: &[u8],
    ) -> Option<core::ops::RangeInclusive<i64>> {
        // Округление вниз без libm.
        let ticks = seconds * f64::from(LOGIC_HZ);
        let want = ticks as i64 - i64::from(ticks as i64 as f64 > ticks);
        let Some(mut tick) = self.tick.filter(|now| (now - 2..=now + 40).contains(&want)) else {
            self.tick = Some(want);
            return None;
        };
        let before = tick;
        for _ in 0..CATCH_UP {
            if tick >= want {
                break;
            }
            tick += 1;
            for placed in &mut self.placed {
                self.dirty |= placed.step(tick);
            }
            self.garlands.step(tick, &self.light, self.changed, tiles);
        }
        self.tick = Some(tick.max(want));
        (tick > before).then(|| before + 1..=tick)
    }

    /// Время построек, которые копят свет.
    pub fn advance(&mut self, seconds: f64) {
        for placed in &mut self.placed {
            if let Device::Accumulator(store) = &mut placed.device {
                self.dirty |= store.advance(seconds);
            }
        }
    }

    /// Перестроить карту света. `solid` — твёрдость по номеру клетки, как у `Cells`.
    pub fn rebuild(&mut self, tiles: &[u8], solid: &[bool]) {
        self.dirty = false;
        self.told.clear();
        let mut at = core::mem::take(&mut self.at);
        at.resize(WIDTH * HEIGHT, 0);
        for (i, placed) in self.placed.iter().enumerate() {
            at[placed.cell] = i as u32 + 1;
        }
        let next = self.settle(tiles, solid, &at);
        let changed = !next.same(&self.picture);
        // Номера источников у стен и дверей могут смениться даже при прежнем рисунке лучей.
        self.picture = next;
        if changed {
            self.changed += 1;
            self.collect_light();
            self.deliver(tiles, solid, &at);
        }
        for placed in &self.placed {
            at[placed.cell] = 0;
        }
        self.at = at;
    }

    /// Повторять проход, пока схема не успокоится.
    fn settle(&mut self, tiles: &[u8], solid: &[bool], at: &[u32]) -> Pass {
        let repeat = self
            .placed
            .iter()
            .any(|placed| placed.device.needs_passes());
        let mut last = self.trace(tiles, solid, at);
        for _ in 1..if repeat { PASSES_MAX } else { 1 } {
            let pass = self.trace(tiles, solid, at);
            let settled = pass.same(&last);
            last = pass;
            if settled {
                break;
            }
        }
        last
    }

    fn collect_light(&mut self) {
        self.light.clear();
        for segment in &self.picture.segments {
            for cell in segment.cells() {
                let light = self.light.entry(cell).or_default();
                light.any |= segment.color;
                if !segment.thin {
                    light.strong |= segment.color;
                }
            }
        }
    }

    fn trace(&mut self, tiles: &[u8], solid: &[bool], at: &[u32]) -> Pass {
        for (number, placed) in self.placed.iter_mut().enumerate() {
            if placed.next_pass() {
                self.told.push(number);
            }
        }
        let is_solid = |cell: Cell| solid[usize::from(tiles[index(cell)])];
        let mut pass = Pass::default();
        let mut queue = Vec::new();
        for (source, placed) in self.placed.iter().enumerate() {
            if let Some(shine) = placed.shine().filter(|_| queue.len() < RAYS_MAX) {
                queue.push(Ray {
                    at: cell(placed.cell),
                    out: shine.out,
                    left: shine.length,
                    budget: shine.length,
                    thin: shine.thin,
                    source,
                });
            }
        }
        // Такой же луч не длиннее прежнего ничего нового не осветит: кольца кончаются сами.
        let mut seen = BTreeMap::new();
        let mut steps = 0;
        let mut next = 0;
        while next < queue.len() && steps < STEPS_MAX {
            let ray: Ray = queue[next];
            next += 1;
            let (dx, dy) = STEPS[usize::from(ray.out.dir)];
            let mut now = ray.at;
            let mut air = 0;
            let mut left = ray.left;
            while left > 0 && steps < STEPS_MAX {
                steps += 1;
                let [x, y] = now;
                let ahead = [x + dx, y + dy];
                // Сквозь угол двух стен луч не идёт, одной стены на углу мало.
                let corner =
                    || dx != 0 && dy != 0 && is_solid([x + dx, y]) && is_solid([x, y + dy]);
                if !inside(ahead) || corner() {
                    if air > 0 {
                        pass.snap(&ray, now, true, None);
                    }
                    pass.close(&ray, now, air);
                    break;
                }
                let cell = index(ahead);
                let hit = Hit {
                    cell,
                    dir: ray.out.dir,
                    color: ray.out.color,
                    thin: ray.thin,
                };
                if let Some(number) = (at[cell] as usize).checked_sub(1) {
                    pass.close(&ray, now, air);
                    let placed = &mut self.placed[number];
                    if !placed.device.takes_light() {
                        if !ray.thin {
                            pass.hits.push(hit);
                            pass.reach_wall(cell, &ray);
                        }
                        break;
                    }
                    if queue.len() >= RAYS_MAX || ray.thin && !placed.device.takes_thin() {
                        break;
                    }
                    pass.hits.push(hit);
                    let outs = placed.pass(ray.out, ray.thin);
                    let (left, budget) = placed.budget(left, ray.budget, ray.thin);
                    if left <= 0 {
                        pass.snap(&ray, ahead, false, None);
                        break;
                    }
                    for out in outs.into_iter().filter(|out| out.color != 0) {
                        let key = (cell, out.dir, out.color, ray.thin, ray.source);
                        let known = seen.entry(key).or_insert(0);
                        if *known < left && queue.len() < RAYS_MAX {
                            *known = left;
                            queue.push(Ray {
                                at: ahead,
                                out,
                                left,
                                budget,
                                ..ray
                            });
                        }
                    }
                    break;
                }
                if is_solid(ahead) {
                    if tiles[cell] == DOOR {
                        pass.reach_door(cell, &ray);
                        // Дверь открывает любой луч, смена цвета для неё не новость.
                        pass.hits.push(Hit {
                            color: 0,
                            thin: false,
                            ..hit
                        });
                    } else {
                        pass.snap(&ray, ahead, true, Some(left - 1));
                    }
                    pass.close(&ray, ahead, air);
                    break;
                }
                if tiles[cell] == DOOR_OPEN {
                    pass.reach_door(cell, &ray);
                }
                now = ahead;
                left -= 1;
                air += 1;
            }
            if air > 0 && left <= 0 {
                pass.snap(&ray, now, false, None);
                pass.close(&ray, now, air);
            }
        }
        pass.doors.sort_unstable();
        pass.doors.dedup();
        pass.openers.sort_unstable();
        pass.openers.dedup();
        pass
    }

    /// Сообщить глухим постройкам цвет, который в них упёрся.
    fn deliver(&mut self, tiles: &[u8], solid: &[bool], at: &[u32]) {
        let mut colors = vec![0; self.placed.len()];
        let mut add = |cell: usize, color: u8| {
            if let Some(number) = (at[cell] as usize).checked_sub(1) {
                colors[number] |= color;
            }
        };
        for segment in self.picture.segments.iter().filter(|segment| !segment.thin) {
            // Конец отрезка в стене: до постройки за ней свет не дошёл.
            if solid[usize::from(tiles[index(segment.to)])] {
                continue;
            }
            let (dx, dy) = STEPS[usize::from(segment.dir)];
            let ahead = [segment.to[0] + dx, segment.to[1] + dy];
            if inside(ahead) {
                add(index(ahead), segment.color);
            }
        }
        for (&cell, (color, _)) in &self.picture.walls {
            add(cell, *color);
        }
        for (placed, color) in self.placed.iter_mut().zip(colors) {
            if let Device::Wall { lit } = &mut placed.device {
                *lit = color;
            }
        }
    }
}

fn inside([x, y]: Cell) -> bool {
    (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y)
}

fn index([x, y]: Cell) -> usize {
    y as usize * WIDTH + x as usize
}

fn cell(index: usize) -> Cell {
    [(index % WIDTH) as i32, (index / WIDTH) as i32]
}

#[test]
fn the_same_beam_credits_the_door_to_its_renumbered_source() {
    let mut beams = Beams::default();
    let other = index([4, 4]);
    let source = index([8, 8]);
    let door = index([11, 8]);
    let mut tiles = vec![0; WIDTH * HEIGHT];
    tiles[door] = DOOR_OPEN;
    let solid = [false; 256];
    beams.place(other, 0, Device::gate(false));
    beams.place(
        source,
        0,
        Device::Ember {
            color: RED,
            on: true,
        },
    );
    beams.rebuild(&tiles, &solid);
    let picture = beams.changed();
    assert_eq!(beams.openers(), &[(door, 1)]);

    beams.remove(other);
    beams.rebuild(&tiles, &solid);
    assert_eq!(beams.changed(), picture);
    assert_eq!(beams.openers(), &[(door, 0)]);
}
