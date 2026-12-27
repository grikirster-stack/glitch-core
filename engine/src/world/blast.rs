//! Взрывы (ADR-035): заряд с фитилём из scripts/machines/dynamite.gd и то, что взрыв делает с миром, из
//! scripts/world/blast.gd. Он никого не ранит и построек не ломает: динамит выбивает мягкие блоки в
//! круге, котика подбрасывает и мягко опускает, тени разгоняет, а соседним зарядам поджигает фитили.

use super::{index, Building, GameWorld, Omen, Reply, Work, STEP};
use crate::{
    body::{center, TILE},
    catalog::{
        balance::{
            BLAST_CHAIN_FUSE, BLAST_FLEE_REACH, BLAST_FLEE_TIME, BLAST_GUARD, BLAST_HARD_MAX,
            BLAST_SOFT_TIME, BLAST_TOSS_REACH, DYNAMITE_DROP_EVERY, DYNAMITE_FUSE, DYNAMITE_RADIUS,
            DYNAMITE_TOSS,
        },
        Item, Tile,
    },
    godot::Variant,
    hash,
    inventory::Stack,
    math::{floor, sqrt},
    paws,
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::{yard, Area, Cell},
};
use alloc::{vec, vec::Vec};

/// Горящий фитиль шипит раз в столько секунд.
const HISS: f64 = 0.45;
/// Догоревший фитиль, чья очередь ещё не подошла, тлеет до следующего шага.
const SMOULDER: f64 = 0.001;
/// Столько секунд после загрузки заряд ждёт, пока сложатся лучи: тот, что светил в него и до записи,
/// фитиль уже поджигал.
const SETTLE: f64 = 1.0;
/// Длиннее фитиля в файле не бывает.
const LONGEST: f64 = 25.5;
/// Соль порядка клеток, «BLST».
const SALT: i64 = 0x424C_5354;

/// Рядом с чем не взрывают.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Haven {
    /// Дома котиков.
    Homes,
    /// Большое дерево.
    Tree,
}

/// Заряд: пока фитиль горит, его можно потушить.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Charge {
    /// Сколько секунд осталось до взрыва. Ноль — фитиль не горит.
    pub fuse: f64,
    /// Кто поджёг, номер игрока.
    lit_by: i64,
    /// Фитиль поджёг луч, а не лапа.
    by_beam: bool,
    /// Светил ли в заряд луч на прошлом шаге: фитиль поджигает тот, который только что зажёгся.
    was_lit: bool,
    settle: f64,
    hiss: f64,
}

impl Charge {
    pub(super) fn read(saved: &Variant) -> Self {
        let fuse = saved.float("fuse", 0.0).clamp(0.0, LONGEST);
        let burns = fuse > 0.0;
        Self {
            fuse,
            lit_by: if burns { saved.int("lit_by", 0) } else { 0 },
            by_beam: burns && saved.flag("by_beam", false),
            settle: if saved.flag("beam", false) {
                SETTLE
            } else {
                0.0
            },
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        let burns = self.burns();
        file.set_or_drop("fuse", burns.then_some(self.fuse));
        file.set_or_drop("lit_by", burns.then_some(self.lit_by));
        file.set_or_drop("by_beam", (burns && self.by_beam).then_some(true));
    }

    /// Горит ли фитиль.
    pub fn burns(&self) -> bool {
        self.fuse > 0.0
    }

    fn ignite(&mut self, seconds: f64, by: i64) {
        (self.fuse, self.lit_by) = (seconds, by);
        (self.by_beam, self.hiss) = (false, 0.0);
    }

    fn snuff(&mut self) {
        (self.fuse, self.lit_by, self.by_beam) = (0.0, 0, false);
    }
}

/// Клетки, которые взрыв не трогает, в рамке вокруг него.
pub(super) struct Guard {
    area: Area,
    kept: Vec<bool>,
}

impl Guard {
    fn new(area: Area) -> Self {
        let kept = vec![false; (area.w * area.h) as usize];
        Self { area, kept }
    }

    fn place(&self, Cell { x, y }: Cell) -> Option<usize> {
        let Area {
            x: left, y: top, w, ..
        } = self.area;
        let inside = self.area.contains(x, y);
        inside.then(|| ((y - top) * w + x - left) as usize)
    }

    fn keep(&mut self, cell: Cell) {
        if let Some(place) = self.place(cell) {
            self.kept[place] = true;
        }
    }

    pub(super) fn keeps(&self, cell: Cell) -> bool {
        self.place(cell).is_some_and(|place| self.kept[place])
    }
}

/// Рамка на столько клеток во все стороны.
fn around(Cell { x, y }: Cell, reach: i32) -> Area {
    let side = reach * 2 + 1;
    Area {
        x: x - reach,
        y: y - reach,
        w: side,
        h: side,
    }
}

/// Круг без шипов по осям: строки сверху вниз, в строке слева направо.
fn disc(Cell { x, y }: Cell, radius: i32) -> impl Iterator<Item = Cell> {
    let square = radius * (radius + 1);
    (-radius..=radius).flat_map(move |down| {
        let half = floor(sqrt(f64::from(square - down * down))).min(radius);
        (-half..=half).map(move |right| Cell {
            x: x + right,
            y: y + down,
        })
    })
}

fn is_inside(Cell { x, y }: Cell, middle: Cell, radius: i32) -> bool {
    let (right, down) = (x - middle.x, y - middle.y);
    right.abs() <= radius
        && down.abs() <= radius
        && right * right + down * down <= radius * (radius + 1)
}

/// Порядок находок: число своё у каждой клетки, а клетки с одинаковым идут по столбцам.
fn mix(Cell { x, y }: Cell) -> (u32, i32, i32) {
    (hash::vector3i(x, y, SALT) % 1_000_003, x, y)
}

/// Докуда волна подбрасывает котика, пиксели.
fn toss_reach(radius: i32) -> f64 {
    (f64::from(radius) + 0.5) * TILE * BLAST_TOSS_REACH
}

impl GameWorld {
    /// Заряд под этим номером постройки.
    pub fn charge_at(&self, i: usize) -> Option<&Charge> {
        match &self.buildings.get(i)?.work {
            Work::Charge(charge) => Some(charge),
            _ => None,
        }
    }

    fn charge_at_mut(&mut self, i: usize) -> Option<&mut Charge> {
        match &mut self.buildings[i].work {
            Work::Charge(charge) => Some(charge),
            _ => None,
        }
    }

    /// Горит ли у этой постройки фитиль.
    pub fn is_fused(&self, i: usize) -> bool {
        self.charge_at(i).is_some_and(Charge::burns)
    }

    /// Номера построек с зарядом.
    pub(crate) fn charges(&self) -> impl Iterator<Item = usize> + '_ {
        (0..self.buildings.len()).filter(|&i| self.charge_at(i).is_some())
    }

    /// Догорит ли на следующем шаге хоть один фитиль.
    pub(crate) fn blast_is_near(&self) -> bool {
        let ends = |charge: &Charge| charge.burns() && charge.fuse <= STEP;
        self.charges().any(|i| self.charge_at(i).is_some_and(ends))
    }

    pub(crate) fn cool_charge(&mut self, i: usize) {
        if let Some(charge) = self.charge_at_mut(i) {
            charge.snuff();
        }
    }

    /// Запись заряда с погашенным фитилём.
    pub(crate) fn cold_charge(&self, i: usize) -> Variant {
        let mut saved = self.buildings[i].save(&self.beams.placed()[i], self.clock.day);
        Charge::default().save(&mut saved);
        saved
    }

    /// Рядом с чем взорвался бы заряд такого радиуса. В мастерской взрывать можно везде.
    pub(super) fn haven(&self, at: Cell, radius: i32) -> Option<Haven> {
        if self.is_workshop() {
            return None;
        }
        let near = around(at, radius + 1 + BLAST_GUARD);
        if self
            .land
            .protected
            .iter()
            .any(|home| home.intersects(&near))
        {
            return Some(Haven::Homes);
        }
        let tree = self.land.biome == Biome::Meadow
            && yard::area(self.land.camp).intersects(&near)
            && self.yard_stands();
        tree.then_some(Haven::Tree)
    }

    // ------------------------------------------------------------------ ФИТИЛЬ

    /// Клавиша E: поджечь фитиль, а горящий потушить.
    pub fn tend_fuse(&mut self, i: usize) -> Option<Reply> {
        let cell = self.buildings[i].cell;
        if self.is_fused(i) {
            self.charge_at_mut(i)?.snuff();
            self.hear_at(cell, Sound::Place, -10.0, 0.7);
            return Some(Reply::Snuffed(cell));
        }
        Some(match self.light_fuse(i, DYNAMITE_FUSE, self.uid) {
            Ok(()) => Reply::Fused(cell),
            Err(haven) => Reply::Unsafe(haven),
        })
    }

    /// Поджечь фитиль на столько секунд.
    pub(super) fn light_fuse(&mut self, i: usize, seconds: f64, by: i64) -> Result<(), Haven> {
        if let Some(haven) = self.haven(self.buildings[i].cell, DYNAMITE_RADIUS) {
            return Err(haven);
        }
        if let Some(charge) = self.charge_at_mut(i) {
            charge.ignite(seconds, by);
        }
        Ok(())
    }

    /// Шаг заряда. `turns` — скольким ещё можно взорваться на этом шаге. `true` — взорвался этот, и
    /// под его номером уже следующая постройка.
    pub(super) fn run_charge(&mut self, i: usize, turns: &mut i32) -> bool {
        let lit = self.is_lit(i);
        let Building { cell, builder, .. } = self.buildings[i];
        let Some(charge) = self.charge_at_mut(i) else {
            return false;
        };
        let mut hisses = false;
        if charge.burns() {
            charge.hiss -= STEP;
            hisses = charge.hiss <= 0.0;
            if hisses {
                charge.hiss = HISS;
            }
        }
        if charge.settle > 0.0 {
            charge.settle -= STEP;
            if lit {
                (charge.was_lit, charge.settle) = (true, 0.0);
            }
        }
        let was_lit = core::mem::replace(&mut charge.was_lit, lit);
        let catches = lit && !was_lit && !charge.burns();
        if hisses {
            self.hear_at(cell, Sound::Fuse, -12.0, 0.92..=1.1);
        }
        // За луч отвечает тот, кто поставил заряд.
        let caught = catches && self.light_fuse(i, DYNAMITE_FUSE, builder).is_ok();
        let Some(charge) = self.charge_at_mut(i) else {
            return false;
        };
        charge.by_beam |= caught;
        if !charge.burns() {
            return false;
        }
        charge.fuse -= STEP;
        if charge.burns() {
            return false;
        }
        if *turns == 0 {
            charge.fuse = SMOULDER;
            return false;
        }
        *turns -= 1;
        self.explode(i)
    }

    /// Фитиль догорел. Пока он горел, рядом могли поставить дом, тогда он просто гаснет.
    fn explode(&mut self, i: usize) -> bool {
        let cell = self.buildings[i].cell;
        let Some(charge) = self.charge_at_mut(i) else {
            return false;
        };
        let by = charge.lit_by;
        charge.snuff();
        if self.haven(cell, DYNAMITE_RADIUS).is_some() {
            return false;
        }
        // Заряд уходит раньше взрыва: клетка под ним — такая же порода, как остальные.
        self.buildings.remove(i);
        self.beams.remove(index(cell));
        self.threat.gone.push(cell);
        self.blast(cell, DYNAMITE_RADIUS, by);
        true
    }

    // ------------------------------------------------------------------ ВЗРЫВ

    /// Мягкое в круге выбито, и с каждой третьей клетки падает вещь.
    fn blast(&mut self, at: Cell, radius: i32, by: i64) {
        let guard = self.guard(around(at, radius + 2));
        let hit = disc(at, radius).filter(|&cell| self.blasts(cell, &guard));
        let tile = |cell: Cell| Tile(self.cells.tile(cell.x, cell.y));
        let mut hit: Vec<_> = hit.map(|cell| (cell, tile(cell))).collect();
        for &(Cell { x, y }, _) in &hit {
            self.cells.set_tile(x, y, Tile::AIR.0);
        }
        self.notice();
        if !self.is_workshop() {
            hit.sort_unstable_by_key(|&(cell, _)| mix(cell));
            self.drop_rubble(at, &hit);
        }
        for (x, y) in paws::floating(&self.space(), (at.x, at.y)) {
            self.cells.set_tile(x, y, Tile::AIR.0);
        }
        self.notice();
        self.light_fuses(at, radius, by);
        self.spread_wave(at, radius);
    }

    /// Клетки, которые взрыв обходит, что бы в них ни стояло: опоры построек, земля под растениями и
    /// могилками.
    pub(super) fn guard(&self, area: Area) -> Guard {
        let mut guard = Guard::new(area);
        let under = |Cell { x, y }: Cell| Cell { x, y: y + 1 };
        for building in &self.buildings {
            guard.keep(under(building.cell));
        }
        for plant in self.plants.iter().filter(|plant| plant.alive) {
            // Коровка со своей клетки может уйти.
            let (x, y) = plant.stands();
            guard.keep(plant.ground);
            guard.keep(Cell { x, y });
        }
        for grave in self.graves.iter().filter(|grave| !grave.carried) {
            guard.keep(under(grave.cell));
        }
        guard
    }

    /// Выбьет ли взрыв эту клетку. Фундаменты домов он обходит, а в мастерской берёт и их.
    fn blasts(&self, cell @ Cell { x, y }: Cell, guard: &Guard) -> bool {
        let is_soft = |tile: Tile| {
            tile != Tile::AIR && !tile.is_liquid() && self.catalog.tile(tile).hard < BLAST_HARD_MAX
        };
        super::inside(x.into(), y.into()).is_some()
            && !guard.keeps(cell)
            && is_soft(Tile(self.cells.tile(x, y)))
            && (self.is_workshop() || !self.land.is_protected(x, y))
    }

    /// Одинаковые находки складываются в стопку на месте заряда.
    fn drop_rubble(&mut self, at: Cell, hit: &[(Cell, Tile)]) {
        let every = DYNAMITE_DROP_EVERY as usize;
        let mut finds: Vec<Stack> = Vec::new();
        for &(_, tile) in hit.iter().skip(every - 1).step_by(every) {
            let item = self.catalog.drop(tile);
            if item == Item::NONE {
                continue;
            }
            match finds.iter_mut().find(|find| find.item == item) {
                Some(find) => find.count += 1,
                None => finds.push(Stack::new(item, 1)),
            }
        }
        for find in finds {
            self.drops.toss(find, center((at.x, at.y)));
        }
    }

    /// Заряды в круге загораются коротким фитилём, а горящие догорают быстрее: ряд хлопает по очереди.
    fn light_fuses(&mut self, at: Cell, radius: i32, by: i64) {
        for i in 0..self.buildings.len() {
            if !is_inside(self.buildings[i].cell, at, radius) {
                continue;
            }
            match self.charge_at_mut(i) {
                Some(charge) if charge.burns() => charge.fuse = charge.fuse.min(BLAST_CHAIN_FUSE),
                // Рядом с домами он не загорится.
                Some(_) => drop(self.light_fuse(i, BLAST_CHAIN_FUSE, by)),
                None => {}
            }
        }
    }

    /// Котиков рядом подбрасывает, и садятся они мягко, а тени разбегаются от грохота.
    fn spread_wave(&mut self, cell: Cell, radius: i32) {
        let (at, reach) = (center((cell.x, cell.y)), toss_reach(radius));
        self.each_cat(|world| world.hero.soften(at, reach, BLAST_SOFT_TIME));
        let flee = f64::from(radius) * TILE * BLAST_FLEE_REACH;
        self.scare(at, flee, BLAST_FLEE_TIME);
        self.omens.push(Omen::Blast { cell, radius });
        self.each_cat(|world| world.hero.toss(at, reach, DYNAMITE_TOSS));
        self.hear_from(at, Sound::Blast, -2.0, 1.0);
    }
}
