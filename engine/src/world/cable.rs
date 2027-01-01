//! Канатка (scripts/world/cableway.gd): опоры, связанные канатами, и гондолы на них.
//!
//! К опоре идут не больше двух канатов, поэтому линия — цепочка без колец, и гондола на ней одна.
//! Что она берёт и отдаёт у опор, решает `work/freight.rs`.

mod edit;
pub(crate) use edit::CableEdit;

use super::{item, STEP};
use crate::{
    body::{Space, Walker, TILE},
    canvas::Rect,
    catalog::{
        balance::{
            CABIN_ARRIVE_WAIT, CABIN_AUTO_WAIT, CABIN_CARGO, CABIN_HALT_WAIT, CABIN_RIDE_WAIT,
            CABIN_SPEED, CABLE_RANGE,
        },
        Item,
    },
    godot::Variant,
    hero,
    inventory::Stack,
    math::{floor, move_toward, Vec2},
    sort::sort_custom,
    sound::{Cue, Sound},
    state::State,
    terrain::WIDTH,
    worldgen::{Cell, World},
};
use alloc::vec::Vec;

/// Кабинка уже клетки, чтобы лифту хватало шахты в одну клетку.
const WIDE: f64 = 14.;
const TALL: f64 = 36.;
/// Пол кабинки. Седок стоит на нём, а низ кабинки может чиркнуть о край склона.
const FLOOR: f64 = 3.;
/// Через столько пикселей проверяем, пройдёт ли гондола под канатом.
const CLEAR_STEP: f64 = 4.;
/// Ближе к станции гондоле можно задеть край, с которого уходит канат.
const STATION_SLACK: f64 = 24.;
/// Углы кабинки снизу могут чиркнуть о снег на столько пикселей.
const CORNER_SLACK: f64 = 8.;
/// Больше опор на линии не бывает. Предел бережёт от кольца в испорченном файле.
const LINE_MAX: usize = 4096;

/// Пол станции у опоры: середина низа её клетки. Там стоит гондола.
pub fn station(pylon: Cell) -> Vec2 {
    let [x, y] = [pylon.x, pylon.y].map(f64::from);
    Vec2::new(x * TILE + TILE * 0.5, (y + 1.) * TILE)
}

/// Почему канат между опорами не натянуть.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Snag {
    /// Эти опоры уже связаны.
    Tied,
    /// К одной из них уже идут два каната.
    Full,
    /// Обе и так на одном канате.
    Looped,
    Far,
    /// Под канатом земля или стена, гондола там не пройдёт.
    Blocked,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Cabin {
    pub id: i64,
    /// Опоры, между которыми она висит, и пройденная доля пути от первой.
    span: (Cell, Cell),
    share: f64,
    goal: Cell,
    pub is_moving: bool,
    /// Сколько секунд стоит. Меньше нуля — на конце линии стоянка дольше.
    wait: f64,
    /// Встала по пути. Постоит и поедет дальше, к той же цели. В файл это не попадает.
    halts: bool,
    /// Что везёт и чей это заказ.
    pub(super) cargo: Vec<(Stack, i64)>,
}

/// Гондола встала у опоры или тронулась.
pub(super) struct Halt {
    pub cabin: i64,
    pub cue: Cue,
    /// Опора, у которой она берёт и оставляет груз. `None` — она между опорами.
    pub pylon: Option<Cell>,
    /// Трогается: сперва погрузка, потом звук.
    pub leaves: bool,
}

impl Cabin {
    /// Опоры и доля пути от первой до второй для наброска канатки.
    pub(crate) fn span(&self) -> (Cell, Cell, f64) {
        (self.span.0, self.span.1, self.share)
    }

    /// Середина пола, пиксели мира.
    pub fn floor(&self) -> Vec2 {
        let (from, to) = self.span;
        station(from).lerp(station(to), self.share)
    }

    /// Где середина тела седока.
    pub fn seat(&self) -> Vec2 {
        self.floor().offset(0., -hero::SIZE.y() * 0.5 - FLOOR)
    }

    pub fn frame(&self) -> Rect {
        frame(self.floor())
    }

    pub(super) fn middle(&self) -> Vec2 {
        self.floor().offset(0., -TALL * 0.5)
    }

    /// Сколько вещей везёт.
    pub fn load(&self) -> u32 {
        self.cargo.iter().map(|(stack, _)| stack.count).sum()
    }

    /// Груз по порядку: вещи и сколько их.
    pub fn cargo(&self) -> impl Iterator<Item = Stack> + '_ {
        self.cargo.iter().map(|&(stack, _)| stack)
    }

    /// Висит ли она на линии с такими опорами.
    pub(super) fn hangs_on(&self, line: &[Cell]) -> bool {
        line.contains(&self.span.0)
    }

    /// Опора, к которой она едет или у которой стоит. Встала по пути — та, откуда ехала.
    pub(super) fn heading(&self) -> Cell {
        if self.is_moving {
            self.goal
        } else {
            self.stop().unwrap_or(self.span.0)
        }
    }

    /// Опора, у которой она висит. `None` — между опорами.
    pub(super) fn stop(&self) -> Option<Cell> {
        match self.share {
            ..=0.001 => Some(self.span.0),
            0.999.. => Some(self.span.1),
            _ => None,
        }
    }

    pub fn stands_at(&self, pylon: Cell) -> bool {
        !self.is_moving && self.stop() == Some(pylon)
    }

    /// Только что привезла седока на конец линии и ждёт, пока он выйдет.
    pub(super) fn has_arrived(&self) -> bool {
        !self.is_moving && !self.halts && self.wait < 0.
    }

    /// Поехала. Возвращает звук отправления.
    fn go(&mut self, goal: Cell) -> Cue {
        self.goal = goal;
        (self.is_moving, self.halts) = (true, false);
        self.wait = 0.;
        self.cue(Sound::GondolaGo, -8., 1.)
    }

    fn cue(&self, sound: Sound, volume: f32, pitch: f64) -> Cue {
        Cue {
            sound,
            at: Some(self.middle()),
            volume,
            pitch: pitch.into(),
        }
    }

    fn read(saved: &Variant) -> Option<Self> {
        let row = saved.as_array().filter(|row| row.len() >= 10)?;
        let int = |i: usize| row[i].as_int().unwrap_or(0);
        let float = |i: usize| row[i].as_float().unwrap_or(0.);
        let cell = |i| Cell {
            x: int(i) as i32,
            y: int(i + 1) as i32,
        };
        let mut room = CABIN_CARGO.into();
        let rows = row.get(10).and_then(Variant::as_array).unwrap_or_default();
        let cargo = rows.as_chunks().0.iter().filter_map(|[id, count, owner]| {
            let count = count.as_int()?.clamp(0, room);
            let stack = Stack::new(item(id.as_int()?), count as u32);
            let is_known = !stack.is_empty() && stack.item != Item::NONE;
            room -= if is_known { count } else { 0 };
            is_known.then_some((stack, owner.as_int()?))
        });
        let cargo = cargo.collect();
        Some(Self {
            id: int(0),
            span: (cell(1), cell(3)),
            share: float(5).clamp(0., 1.),
            goal: cell(6),
            is_moving: int(8) == 1,
            wait: float(9),
            halts: false,
            cargo,
        })
    }

    fn save(&self) -> Variant {
        let (from, to) = self.span;
        let cargo = self.cargo.iter().flat_map(|&(stack, owner)| {
            let count = stack.count.into();
            [stack.item.0.into(), count, owner]
        });
        let cells = [from.x, from.y, to.x, to.y].map(Variant::from);
        let goal = [self.goal.x, self.goal.y, self.is_moving.into()].map(Variant::from);
        let row = [self.id.into()].into_iter().chain(cells);
        let row = row.chain([self.share.into()]).chain(goal);
        row.chain([self.wait.into(), cargo.collect()]).collect()
    }
}

/// Кабинка с полом в этой точке.
fn frame(floor: Vec2) -> Rect {
    let corner = Vec2::new(floor.x() - WIDE * 0.5, floor.y() - TALL);
    Rect::new(corner.x, corner.y, WIDE as f32, TALL as f32)
}

/// Линия: опоры от конца до конца и путь до каждой от начала, пиксели.
struct Line {
    pylons: Vec<Cell>,
    way: Vec<f64>,
}

impl Line {
    fn find(&self, pylon: Cell) -> Option<usize> {
        self.pylons.iter().position(|&other| other == pylon)
    }

    /// Сколько от начала линии до гондолы.
    fn place(&self, cabin: &Cabin) -> f64 {
        let (from, to) = cabin.span;
        let (Some(from), Some(to)) = (self.find(from), self.find(to)) else {
            return 0.;
        };
        let low = from.min(to);
        let start = self.way[low];
        let span = self.way.get(low + 1).map_or(0., |end| end - start);
        let share = if from < to {
            cabin.share
        } else {
            1. - cabin.share
        };
        start + share * span
    }

    /// Поставить гондолу на линию в стольких пикселях от начала.
    fn put(&self, cabin: &mut Cabin, way: f64) {
        let last = self.pylons.len() - 2;
        let i = (0..last).find(|&i| way <= self.way[i + 1]).unwrap_or(last);
        let span = (self.way[i + 1] - self.way[i]).max(0.001);
        cabin.span = (self.pylons[i], self.pylons[i + 1]);
        cabin.share = ((way - self.way[i]) / span).clamp(0., 1.);
    }

    /// Ближайшая остановка по пути: опора, у которой есть куда выйти.
    fn halt(&self, here: f64, goal: f64, space: &Space) -> Option<usize> {
        let has_floor = |Cell { x, y }: Cell| (-1..=1).any(|dx| space.def(x + dx, y + 1).solid);
        let between = 1..self.pylons.len() - 1;
        let stops = between.filter(|&i| {
            let (gap, left) = (self.way[i] - here, goal - here);
            let passes = gap * left > 0. && gap.abs() <= left.abs();
            let is_apart = gap.abs() >= 0.5 && (self.way[i] - goal).abs() >= 0.5;
            passes && is_apart && has_floor(self.pylons[i])
        });
        let away = |i: &usize| (self.way[*i] - here).abs();
        stops.min_by(|a, b| away(a).total_cmp(&away(b)))
    }

    /// Шаг гондолы, которая едет. На остановке звенит колокольчик.
    fn drive(&self, cabin: &mut Cabin, space: &Space) -> Option<Halt> {
        let goal = self.find(cabin.goal).filter(|_| self.pylons.len() > 1);
        let Some(goal) = goal else {
            // Опору, к которой она ехала, сняли.
            cabin.is_moving = false;
            return None;
        };
        let (here, end) = (self.place(cabin), self.way[goal]);
        let halt = self.halt(here, end, space);
        let stop = halt.unwrap_or(goal);
        let to = self.way[stop];
        let now = move_toward(here, to, CABIN_SPEED * STEP);
        self.put(cabin, now);
        if (now - to).abs() >= 0.01 {
            return None;
        }
        cabin.is_moving = false;
        cabin.halts = halt.is_some();
        let rings = |cabin: &Cabin, cue| {
            Some(Halt {
                cabin: cabin.id,
                cue,
                pylon: Some(self.pylons[stop]),
                leaves: false,
            })
        };
        if cabin.halts {
            cabin.wait = 0.;
            return rings(cabin, cabin.cue(Sound::GondolaBell, -9., 1.15));
        }
        if goal == 0 {
            // Последний шаг мог не дойти на волосок. На другом конце игра его так и оставляет.
            cabin.share = 0.;
        }
        // На конце стоянка дольше: седок успевает выйти.
        cabin.wait = CABIN_RIDE_WAIT - CABIN_ARRIVE_WAIT;
        rings(cabin, cabin.cue(Sound::GondolaBell, -6., 1.))
    }
}

/// Канаты и гондолы мира.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Cableway {
    /// Опоры с канатами и их соседи. Порядок — как у словаря игры: новая опора встаёт последней.
    links: Vec<(Cell, Vec<Cell>)>,
    pub cabins: Vec<Cabin>,
    /// Номер следующей гондолы.
    next: i64,
}

impl Default for Cableway {
    fn default() -> Self {
        Self {
            links: Vec::new(),
            cabins: Vec::new(),
            next: 1,
        }
    }
}

impl Cableway {
    /// Канатка, с которой мир начинается: городская или курорта.
    pub(super) fn of(land: &World) -> Self {
        let mut cable = Self::default();
        for &(from, to) in &land.cables {
            cable.tie(from, to);
        }
        for &pylon in &land.cabins {
            cable.hang(pylon);
        }
        cable
    }

    /// Файл старше канатки её не помнит, и в таком мире её нет.
    pub(super) fn read(file: &Variant) -> Self {
        let mut cable = Self::default();
        for row in file.list("l") {
            let ends = row.as_array().unwrap_or_default().iter();
            let ends: Vec<i64> = ends.filter_map(Variant::as_int).collect();
            if let &[ax, ay, bx, by, ..] = &ends[..] {
                let cell = |x, y| Cell {
                    x: x as i32,
                    y: y as i32,
                };
                cable.tie(cell(ax, ay), cell(bx, by));
            }
        }
        cable.cabins = file.list("c").iter().filter_map(Cabin::read).collect();
        let used = cable.cabins.iter().map(|cabin| cabin.id + 1);
        cable.next = used.fold(file.int("n", 1).max(1), i64::max);
        cable
    }

    pub(super) fn save(&self, file: &mut Variant) {
        let rope = |(from, to): (Cell, Cell)| [from.x, from.y, to.x, to.y].into_iter().collect();
        file.set("l", self.ropes().map(rope).collect::<Vec<Variant>>());
        file.set(
            "c",
            self.cabins.iter().map(Cabin::save).collect::<Variant>(),
        );
        file.set("n", self.next);
    }

    /// Канаты в том порядке, в котором их рисует и пишет игра. Каждый начинается у той опоры,
    /// что выше, а из двух в одном ряду — у левой.
    pub fn ropes(&self) -> impl Iterator<Item = (Cell, Cell)> + '_ {
        let place = |Cell { x, y }: Cell| y * WIDTH as i32 + x;
        let links = self.links.iter();
        let ropes = links.flat_map(|(from, ends)| ends.iter().map(|&to| (*from, to)));
        ropes.filter(move |&(from, to)| place(from) < place(to))
    }

    // ------------------------------------------------------------------ КАНАТЫ

    /// К каким опорам идут канаты от этой.
    pub fn tied(&self, pylon: Cell) -> &[Cell] {
        let link = self.links.iter().find(|(cell, _)| *cell == pylon);
        link.map_or(&[], |(_, ends)| ends)
    }

    /// Опоры, к которым идёт хоть один канат.
    pub(super) fn stations(&self) -> impl Iterator<Item = Cell> + '_ {
        self.links.iter().map(|&(pylon, _)| pylon)
    }

    /// Опоры линии от конца до конца.
    pub(super) fn pylons(&self, pylon: Cell) -> Vec<Cell> {
        self.line(pylon).pylons
    }

    /// Опоры линии, на которой висит гондола.
    pub(super) fn line_of(&self, cabin: &Cabin) -> Vec<Cell> {
        self.pylons(cabin.span.0)
    }

    fn line(&self, pylon: Cell) -> Line {
        let walk = |from: Cell| {
            let step = |&(pylon, before): &(Cell, Option<Cell>)| {
                let mut ends = self.tied(pylon).iter();
                let next = ends.find(|&&end| Some(end) != before)?;
                Some((*next, Some(pylon)))
            };
            let pylons = core::iter::successors(Some((from, None)), step);
            pylons.map(|(pylon, _)| pylon).take(LINE_MAX)
        };
        let end = walk(pylon).last().unwrap_or(pylon);
        let pylons: Vec<Cell> = walk(end).collect();
        let mut way = Vec::with_capacity(pylons.len());
        way.push(0.);
        for pair in pylons.windows(2) {
            let span = station(pair[0]).distance_to(station(pair[1]));
            way.push(way[way.len() - 1] + span);
        }
        Line { pylons, way }
    }

    pub(super) fn tie(&mut self, from: Cell, to: Cell) {
        for (pylon, end) in [(from, to), (to, from)] {
            match self.links.iter_mut().find(|(cell, _)| *cell == pylon) {
                Some((_, ends)) => ends.push(end),
                None => self.links.push((pylon, [end].into())),
            }
        }
    }

    /// Снять все канаты опоры. Возвращает, сколько их было, и гондолы, которые на них висели.
    pub(crate) fn untie(&mut self, pylon: Cell) -> (u32, Vec<Cabin>) {
        let ends = self.tied(pylon).to_vec();
        for (cell, others) in &mut self.links {
            if ends.contains(cell) {
                others.retain(|&other| other != pylon);
            }
        }
        let is_bare = |(cell, others): &(Cell, Vec<Cell>)| *cell == pylon || others.is_empty();
        self.links.retain(|link| !is_bare(link));
        let hangs = |cabin: &Cabin| cabin.span.0 == pylon || cabin.span.1 == pylon;
        let cabins = core::mem::take(&mut self.cabins).into_iter();
        let (fallen, left): (Vec<_>, Vec<_>) = cabins.partition(hangs);
        self.cabins = left;
        (ends.len() as u32, fallen)
    }

    fn snag(&self, space: &Space, from: Cell, to: Cell) -> Option<Snag> {
        let is_full = |pylon| self.tied(pylon).len() >= 2;
        let away = station(from).distance_to(station(to));
        if self.tied(from).contains(&to) {
            Some(Snag::Tied)
        } else if is_full(from) || is_full(to) {
            Some(Snag::Full)
        } else if self.line(from).find(to).is_some() {
            Some(Snag::Looped)
        } else if away > CABLE_RANGE * TILE {
            Some(Snag::Far)
        } else {
            (!is_clear(space, from, to)).then_some(Snag::Blocked)
        }
    }

    /// Ближайшая из опор, к которой от этой натянется канат. Не вышло ни с одной — чем помешала
    /// ближняя, а `None` — опор рядом нет.
    pub(super) fn neighbor(
        &self,
        space: &Space,
        pylon: Cell,
        others: impl Iterator<Item = Cell>,
    ) -> Result<Cell, Option<Snag>> {
        let near = others.filter(|&other| other != pylon);
        let near = near.map(|other| (station(pylon).distance_to(station(other)), other));
        let near = near.filter(|&(away, _)| away <= CABLE_RANGE * TILE + 0.5);
        let mut near: Vec<_> = near.collect();
        sort_custom(&mut near, |(a, _), (b, _)| a < b);
        let mut why = None;
        for (_, other) in near {
            match self.snag(space, pylon, other) {
                None => return Ok(other),
                snag => why = why.or(snag),
            }
        }
        Err(why)
    }

    // ------------------------------------------------------------------ ГОНДОЛЫ

    pub fn cabin(&self, id: i64) -> Option<&Cabin> {
        self.cabins.iter().find(|cabin| cabin.id == id)
    }

    /// Гондола на линии этой опоры.
    pub fn cabin_on_line(&self, pylon: Cell) -> Option<&Cabin> {
        let line = self.line(pylon);
        let mut cabins = self.cabins.iter();
        cabins.find(|cabin| [cabin.span.0, cabin.span.1].map(|end| line.find(end)) != [None; 2])
    }

    /// Гондола, внутри которой точка или не дальше `margin` от неё. Из двух — та, что ближе.
    pub fn cabin_near(&self, at: Vec2, margin: f64) -> Option<&Cabin> {
        let near = self.cabins.iter().filter_map(|cabin| {
            let frame = cabin.frame().grow(margin as f32);
            let middle = Vec2 {
                x: frame.x + frame.w * 0.5,
                y: frame.y + frame.h * 0.5,
            };
            let is_near = frame.contains(at.x, at.y);
            is_near.then(|| (middle.distance_to(at), cabin))
        });
        let near = near.min_by(|(a, _), (b, _)| a.total_cmp(b));
        near.map(|(_, cabin)| cabin)
    }

    /// Повесить гондолу у опоры. `false` — опора без каната или гондола на линии уже есть.
    pub(crate) fn hang(&mut self, pylon: Cell) -> bool {
        let Some(&end) = self.tied(pylon).first() else {
            return false;
        };
        if self.cabin_on_line(pylon).is_some() {
            return false;
        }
        self.cabins.push(Cabin {
            id: self.next,
            span: (pylon, end),
            share: 0.,
            goal: pylon,
            is_moving: false,
            wait: 0.,
            halts: false,
            cargo: Vec::new(),
        });
        self.next += 1;
        true
    }

    pub(crate) fn take(&mut self, id: i64) -> Option<Cabin> {
        let i = self.cabins.iter().position(|cabin| cabin.id == id)?;
        Some(self.cabins.remove(i))
    }

    /// Отправить гондолу к опоре. Возвращает звук отправления.
    pub(super) fn call(&mut self, id: i64, pylon: Cell) -> Option<Cue> {
        let mut cabins = self.cabins.iter_mut();
        let cabin = cabins.find(|cabin| cabin.id == id)?;
        Some(cabin.go(pylon))
    }

    /// Шаг всех гондол: какие встали и какие тронулись. `lit` — опоры, в которые светит луч, `riders` —
    /// гондолы, где сидят котики.
    pub(super) fn step(&mut self, space: &Space, lit: &[Cell], riders: &[i64]) -> Vec<Halt> {
        let mut cabins = core::mem::take(&mut self.cabins);
        let halts = cabins.iter_mut();
        let halts = halts.filter_map(|cabin| self.run(cabin, space, lit, riders));
        let halts = halts.collect();
        self.cabins = cabins;
        halts
    }

    /// Гондола под лучом ходит сама, без него — только с седоком.
    fn run(&self, cabin: &mut Cabin, space: &Space, lit: &[Cell], riders: &[i64]) -> Option<Halt> {
        let line = self.line(cabin.span.0);
        if cabin.is_moving {
            return line.drive(cabin, space);
        }
        cabin.wait += STEP;
        let leave = |cabin: &mut Cabin, goal, pylon| Halt {
            cabin: cabin.id,
            cue: cabin.go(goal),
            pylon,
            leaves: true,
        };
        if cabin.halts {
            // У остановки по пути она уже взяла всё, что взяла.
            let goal = cabin.goal;
            return (cabin.wait >= CABIN_HALT_WAIT).then(|| leave(cabin, goal, None));
        }
        let is_auto = line.pylons.iter().any(|pylon| lit.contains(pylon));
        if !is_auto && !riders.contains(&cabin.id) {
            cabin.wait = 0.;
            return None;
        }
        let need = if is_auto {
            CABIN_AUTO_WAIT
        } else {
            CABIN_RIDE_WAIT
        };
        if cabin.wait < need || line.pylons.len() < 2 {
            return None;
        }
        // К дальнему концу.
        let last = line.pylons.len() - 1;
        let is_far = line.place(cabin) > line.way[last] * 0.5;
        // Заказ могли поставить, пока она стояла: перед рейсом она ещё раз смотрит в сундуки.
        let here = cabin.stop();
        let goal = line.pylons[if is_far { 0 } else { last }];
        Some(leave(cabin, goal, here))
    }

    /// Светит ли луч хоть в одну опору её линии.
    pub(super) fn is_lit(&self, cabin: &Cabin, lit: &[Cell]) -> bool {
        let line = self.line(cabin.span.0);
        line.pylons.iter().any(|pylon| lit.contains(pylon))
    }
}

/// Проходит ли гондола под канатом, не задевая землю и стены. Снежные горки — по их склону.
pub(super) fn is_clear(space: &Space, from: Cell, to: Cell) -> bool {
    let (from, to) = (station(from), station(to));
    let steps = (-floor(-from.distance_to(to) / CLEAR_STEP)).max(1);
    let is_solid = |x: f64, y: f32, wide: f64, tall: f64| {
        let corner = Vec2 { x: x as f32, y };
        space.blocked_from(Walker::Hero, corner, Vec2::new(wide, tall))
    };
    (0..=steps).all(|i| {
        let floor = from.lerp(to, f64::from(i) / f64::from(steps));
        let is_near = |end: Vec2| floor.distance_to(end) < STATION_SLACK;
        if 0 < i && i < steps && (is_near(from) || is_near(to)) {
            return true;
        }
        let Rect { x, y, .. } = frame(floor);
        // Середина с подвесом и седоком проходит до самого пола, края — чуть выше.
        !is_solid(floor.x() - 2., y, 4., TALL - FLOOR + 0.5)
            && !is_solid(x.into(), y, WIDE, TALL - CORNER_SLACK)
    })
}
