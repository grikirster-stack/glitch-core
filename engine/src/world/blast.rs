//! Взрывы (ADR-035): заряд с фитилём из scripts/machines/dynamite.gd и то, что взрыв делает с миром, из
//! scripts/world/blast.gd. Он никого не ранит и построек не ломает: динамит выбивает мягкие блоки в
//! круге, котика подбрасывает и мягко опускает, тени разгоняет, а соседним зарядам поджигает фитили.

mod atom;
mod bowl;
mod hop;
mod melt;
mod pond;
mod rift;
mod scene;
mod shake;
mod site;

pub use atom::Tally;
pub(super) use hop::hop_point;
pub use scene::{arrival, Flung, Scenery, Shore, WAVE};

use super::{fair::SEEN_SLACK, index, Building, GameWorld, Omen, Reply, Work, STEP};
use crate::{
    body::{center, TILE},
    catalog::{
        balance::{
            BLAST_CHAIN_BOMBS, BLAST_CHAIN_FUSE, BLAST_FLEE_REACH, BLAST_FLEE_TIME, BLAST_GUARD,
            BLAST_LOT_GUARD, BLAST_SOFT_TIME, BLAST_TOSS_REACH, BOMB_FUSE, BOMB_RADIUS, BOMB_TOSS,
            BOMB_WIDE_RADIUS, DYNAMITE_DROP_EVERY, DYNAMITE_FUSE, DYNAMITE_RADIUS, DYNAMITE_TOSS,
        },
        Item, Machine, Tile,
    },
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    paws,
    sound::Sound,
    state::State,
    terrain::{Biome, HEIGHT},
    worldgen::{yard, Cell},
};
use alloc::vec::Vec;
use site::{mix, nearness, Force, Oval, Puddles, Site};

/// Горящий фитиль шипит раз в столько секунд.
const HISS: f64 = 0.45;
/// Догоревший фитиль, чья очередь ещё не подошла, тлеет до следующего шага.
const SMOULDER: f64 = 0.001;
/// Столько секунд после загрузки заряд ждёт, пока сложатся лучи: тот, что светил в него и до записи,
/// фитиль уже поджигал.
const SETTLE: f64 = 1.0;
/// Длиннее фитиля в файле не бывает.
const LONGEST: f64 = 25.5;

/// Рядом с чем не взрывают.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Haven {
    /// Дома котиков.
    Homes,
    /// Большое дерево.
    Tree,
    /// Двор соседа по ярмарке.
    Yard,
    /// Постройки котика с этим номером: на сервере рядом с ними взрывает только он.
    Farm(i64),
}

/// Заряд: пока фитиль горит, его можно потушить.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Charge {
    /// Радиус взрыва в клетках.
    pub radius: i32,
    /// Сколько секунд осталось до взрыва. Ноль — фитиль не горит.
    pub fuse: f64,
    /// Кто поджёг, номер игрока.
    lit_by: i64,
    /// Фитиль поджёг луч, а не лапа.
    by_beam: bool,
    /// Когда его поджёг луч, по часам мира: с этой секунды датчики хозяина видели тех, кого спугнёт ловушка. В файл
    /// не пишут, как и в игре.
    beam_at: f64,
    /// Фитиль поджёг взрыв соседа.
    by_chain: bool,
    /// Светил ли в заряд луч на прошлом шаге: фитиль поджигает тот, который только что зажёгся.
    was_lit: bool,
    settle: f64,
    hiss: f64,
}

impl Charge {
    pub(super) fn read(kind: Machine, saved: &Variant) -> Self {
        let fuse = saved.float("fuse", 0.0).clamp(0.0, LONGEST);
        let burns = fuse > 0.0;
        let radius = match kind {
            // Бомба из старого файла горит с прежней, малой волной.
            Machine::AtomBomb if burns && !saved.flag("wide_fuse", false) => BOMB_RADIUS,
            Machine::AtomBomb => BOMB_WIDE_RADIUS,
            _ => DYNAMITE_RADIUS,
        };
        Self {
            radius,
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
        let is_wide = burns && self.radius == BOMB_WIDE_RADIUS;
        file.set_or_drop("fuse", burns.then_some(self.fuse));
        file.set_or_drop("lit_by", burns.then_some(self.lit_by));
        file.set_or_drop("by_beam", (burns && self.by_beam).then_some(true));
        file.set_or_drop("wide_fuse", is_wide.then_some(true));
    }

    /// Горит ли фитиль.
    pub fn burns(&self) -> bool {
        self.fuse > 0.0
    }

    /// Атомная ли это бомба.
    pub fn is_atomic(&self) -> bool {
        self.radius > DYNAMITE_RADIUS
    }

    /// Сколько секунд горит весь фитиль.
    pub fn full(&self) -> f64 {
        if self.is_atomic() {
            BOMB_FUSE
        } else {
            DYNAMITE_FUSE
        }
    }

    fn ignite(&mut self, seconds: f64, by: i64) {
        (self.fuse, self.lit_by, self.hiss) = (seconds, by, 0.0);
        (self.by_beam, self.by_chain) = (false, false);
    }

    fn snuff(&mut self) {
        (self.fuse, self.lit_by, self.by_beam) = (0.0, 0, false);
        if self.is_atomic() {
            self.radius = BOMB_WIDE_RADIUS;
        }
    }
}

/// На сколько клеток взрыв достаёт вверх и вниз. Широкая волна сплющена.
pub(crate) fn blast_depth(radius: i32) -> i32 {
    Force::of(radius).depth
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

    /// Атомная бомба, которая рванёт на следующем шаге: где стоит и докуда достанет волна.
    pub fn next_bomb(&self) -> Option<(Cell, i32)> {
        let ends = |charge: &&Charge| charge.is_atomic() && charge.burns() && charge.fuse <= STEP;
        self.charges().find_map(|i| {
            let charge = self.charge_at(i).filter(ends)?;
            Some((self.buildings[i].cell, charge.radius))
        })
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

    /// Рядом с чем взорвался бы заряд такого радиуса, который поджёг котик `by`. В мастерской взрывать можно везде.
    pub(super) fn haven(&self, at: Cell, radius: i32, by: i64) -> Option<Haven> {
        if self.is_workshop() {
            return None;
        }
        let oval = Oval::new(at, radius);
        // Клетки двора взрыв и так не трогает, поэтому запас у него меньше.
        if self.lots_touch(&oval.area(1 + BLAST_LOT_GUARD)) {
            return Some(Haven::Yard);
        }
        let near = oval.area(1 + BLAST_GUARD);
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
        if tree {
            return Some(Haven::Tree);
        }
        self.farm_within(&near, by).map(Haven::Farm)
    }

    // ------------------------------------------------------------------ ФИТИЛЬ

    /// Клавиша E: поджечь фитиль, а горящий потушить.
    pub fn tend_fuse(&mut self, i: usize) -> Option<Reply> {
        let cell = self.buildings[i].cell;
        if self.is_fused(i) {
            if self.is_trap_of_other(i) {
                return Some(Reply::Trap);
            }
            self.charge_at_mut(i)?.snuff();
            self.hear_at(cell, Sound::Place, -10.0, 0.7);
            return Some(Reply::Snuffed(cell));
        }
        Some(match self.light_fuse(i, self.uid) {
            Ok(()) => Reply::Fused(cell),
            Err(haven) => Reply::Unsafe(haven),
        })
    }

    /// Фитиль, который зажёг луч чужой ловушки (`Dynamite._may_snuff`): иначе налётчик тушил бы её одной лапой.
    pub(super) fn is_trap_of_other(&self, i: usize) -> bool {
        let owner = self.buildings[i].builder;
        let by_beam = self.charge_at(i).is_some_and(|charge| charge.by_beam);
        by_beam && self.is_open_to_friends() && owner > 0 && !self.may_take(owner, self.uid)
    }

    /// Поджечь весь фитиль.
    pub(super) fn light_fuse(&mut self, i: usize, by: i64) -> Result<(), Haven> {
        let full = self.charge_at(i).map_or(0.0, Charge::full);
        self.burn_fuse(i, full, by)
    }

    /// Поджечь фитиль на столько секунд.
    fn burn_fuse(&mut self, i: usize, seconds: f64, by: i64) -> Result<(), Haven> {
        let cell = self.buildings[i].cell;
        let radius = self.charge_at(i).map_or(0, |charge| charge.radius);
        if let Some(haven) = self.haven(cell, radius, by) {
            return Err(haven);
        }
        if let Some(charge) = self.charge_at_mut(i) {
            charge.ignite(seconds, by);
        }
        Ok(())
    }

    /// Шаг заряда. `turns` — скольким динамитам ещё можно взорваться на этом шаге. Возвращает, чья теперь
    /// очередь: от взрыва построек становится меньше.
    pub(super) fn run_charge(&mut self, i: usize, turns: &mut i32) -> usize {
        let next = i + 1;
        let lit = self.is_lit(i);
        let Building { cell, builder, .. } = self.buildings[i];
        let Some(charge) = self.charge_at_mut(i) else {
            return next;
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
        let caught = catches && self.light_fuse(i, builder).is_ok();
        let now = self.clock.seconds;
        let Some(charge) = self.charge_at_mut(i) else {
            return next;
        };
        charge.by_beam |= caught;
        if caught {
            charge.beam_at = now;
        }
        if !charge.burns() {
            return next;
        }
        charge.fuse -= STEP;
        if charge.burns() {
            return next;
        }
        if !charge.is_atomic() {
            if *turns == 0 {
                charge.fuse = SMOULDER;
                return next;
            }
            *turns -= 1;
        }
        self.explode(i)
    }

    /// Фитиль догорел. Пока он горел, рядом могли поставить дом, тогда он просто гаснет.
    fn explode(&mut self, i: usize) -> usize {
        let Building { cell, builder, .. } = self.buildings[i];
        let Some(charge) = self.charge_at_mut(i) else {
            return i + 1;
        };
        let Charge {
            radius,
            lit_by,
            by_beam,
            beam_at,
            by_chain,
            ..
        } = *charge;
        charge.snuff();
        if self.haven(cell, radius, lit_by).is_some() {
            return i + 1;
        }
        let falls = by_chain && radius > DYNAMITE_RADIUS;
        let middle = if falls {
            self.crater_floor(cell, radius, lit_by)
        } else {
            cell
        };
        // Заряд уходит раньше взрыва: клетка под ним — такая же порода, как остальные.
        self.remove_charge(i);
        // Ловушка у копилки: кого датчик «ЧУЖОЙ» хозяина видел, пока горел фитиль от луча, тому двор закрыт до
        // рассвета, достанет его волна или нет.
        if by_beam {
            self.trap_fired(builder, cell, beam_at - SEEN_SLACK);
        }
        let (_, burnt) = self.boom(middle, cell, radius, lit_by);
        i - burnt.into_iter().filter(|&burnt| burnt < i).count()
    }

    fn remove_charge(&mut self, i: usize) {
        let cell = self.buildings.remove(i).cell;
        self.beams.remove(index(cell));
        self.threat.gone.push(cell);
    }

    /// Где рванёт бомба, которую зажёг взрыв соседа: она падает на дно его воронки (`Blast.chain_floor`).
    fn crater_floor(&self, from: Cell, radius: i32, by: i64) -> Cell {
        let deep = Force::of(radius).depth;
        let lowest = (from.y + deep).min(HEIGHT as i32 - 1);
        let falls = |&y: &i32| self.cells.solid(self.cells.tile(from.x, y + 1));
        let y = (from.y..lowest).find(falls).unwrap_or(lowest);
        let floor = Cell { y, ..from };
        let is_safe = floor == from || self.haven(floor, radius, by).is_none();
        if is_safe {
            floor
        } else {
            from
        }
    }

    // ------------------------------------------------------------------ ВЗРЫВ

    /// Взорвать заряд с такой волной прямо здесь. `by` — кто поджёг.
    pub fn detonate(&mut self, at: Cell, radius: i32, by: i64) -> Tally {
        self.boom(at, at, radius, by).0
    }

    /// `stood` — где заряд стоял, оттуда он зажигает соседей. Возвращает ещё номера бомб, которые сгорели
    /// без взрыва.
    fn boom(&mut self, at: Cell, stood: Cell, radius: i32, by: i64) -> (Tally, Vec<usize>) {
        let is_atomic = radius > DYNAMITE_RADIUS;
        let tally = if is_atomic {
            self.crater(at, radius)
        } else {
            self.blow_out(at, radius);
            Tally::default()
        };
        if radius == BOMB_WIDE_RADIUS {
            // Широкая воронка видна вся, туман над ней уходит.
            for Cell { x, y } in Oval::new(at, radius).cells() {
                if let Some(cell) = super::inside(x.into(), y.into()) {
                    self.explored[index(cell)] = 1;
                }
            }
        }
        let burnt = self.light_fuses(Oval::new(stood, radius), by);
        if is_atomic {
            self.space_out();
        }
        self.spread_wave(at, radius);
        self.hear_boom(center((at.x, at.y)), toss_reach(radius), is_atomic, by);
        (tally, burnt)
    }

    /// Мягкое в круге выбито, и с каждой третьей клетки падает вещь.
    fn blow_out(&mut self, at: Cell, radius: i32) {
        let oval = Oval::new(at, radius);
        let guard = self.guard(oval.area(2));
        let puddles = Puddles::new(&self.cells, &oval);
        let site = Site::new(self, &guard, &puddles);
        let hit = oval.cells().filter(|&cell| site.breaks(cell));
        let mut hit: Vec<_> = hit.map(|cell| (cell, site.tile(cell))).collect();
        for &(Cell { x, y }, _) in &hit {
            self.cells.set_tile(x, y, Tile::AIR.0);
        }
        self.notice();
        if !self.builds_freely() {
            hit.sort_unstable_by_key(|&(cell, _)| (mix(cell), cell.x, cell.y));
            self.drop_rubble(at, &hit);
        }
        for (x, y) in paws::floating(&self.space(), (at.x, at.y)) {
            self.cells.set_tile(x, y, Tile::AIR.0);
        }
        self.notice();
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
    /// Большой склад бомб взрывается не весь: лишние сгорают без взрыва, и он возвращает их номера.
    fn light_fuses(&mut self, oval: Oval, by: i64) -> Vec<usize> {
        let mut bombs = Vec::new();
        for i in 0..self.buildings.len() {
            let cell = self.buildings[i].cell;
            if !oval.covers(cell) || self.charge_at(i).is_none() {
                continue;
            }
            if !self.is_fused(i) {
                // Рядом с домами он не загорится.
                let _ = self.burn_fuse(i, BLAST_CHAIN_FUSE, by);
            }
            if let Some(charge) = self.charge_at_mut(i).filter(|charge| charge.burns()) {
                charge.fuse = charge.fuse.min(BLAST_CHAIN_FUSE);
                charge.by_chain = true;
                if charge.is_atomic() {
                    bombs.push((i, cell));
                }
            }
        }
        // Оставшиеся стоят через равные промежутки: склад рвёт землю по всей своей длине.
        const MOST: usize = BLAST_CHAIN_BOMBS as usize;
        bombs.sort_by_key(|&(_, cell)| nearness(cell, oval.middle));
        let count = bombs.len();
        let stays = |k: usize| (k + 1) * MOST / count > k * MOST / count;
        let extra = bombs.iter().enumerate();
        let extra = extra.filter(|&(k, _)| count > MOST && !stays(k));
        let mut burnt: Vec<usize> = extra.map(|(_, &(i, _))| i).collect();
        burnt.sort_unstable();
        for &i in burnt.iter().rev() {
            self.remove_charge(i);
        }
        burnt
    }

    /// Бомба взорвалась: остальные горящие догорят не раньше чем через паузу, и вспышки не сливаются.
    fn space_out(&mut self) {
        for i in 0..self.buildings.len() {
            let charge = self.charge_at_mut(i);
            if let Some(charge) = charge.filter(|charge| charge.burns() && charge.is_atomic()) {
                charge.fuse = charge.fuse.max(BLAST_CHAIN_FUSE);
            }
        }
    }

    /// Котиков рядом подбрасывает, и садятся они мягко, а тени разбегаются от грохота.
    fn spread_wave(&mut self, cell: Cell, radius: i32) {
        let at = center((cell.x, cell.y));
        let reach = toss_reach(radius);
        let is_atomic = radius > DYNAMITE_RADIUS;
        self.each_cat(|world| {
            if world.wave_hits(at, radius) {
                world.hero.soften(at, reach, BLAST_SOFT_TIME);
            }
        });
        let flee = f64::from(radius.min(BOMB_RADIUS)) * TILE * BLAST_FLEE_REACH;
        self.scare(at, flee, BLAST_FLEE_TIME);
        self.omens.push(Omen::Blast { cell, radius });
        let power = if is_atomic { BOMB_TOSS } else { DYNAMITE_TOSS };
        self.each_cat(|world| {
            if world.wave_hits(at, radius) {
                world.hero.toss(at, reach, power);
            }
        });
        let (volume, pitch) = if is_atomic { (2.0, 0.62) } else { (-2.0, 1.0) };
        self.hear_from(at, Sound::Blast, volume, pitch);
    }

    /// Достаёт ли волна до котика: широкая сплющена по вертикали.
    fn wave_hits(&self, at: Vec2, radius: i32) -> bool {
        let way = self.hero.position - at;
        let aspect = f64::from(radius) / f64::from(Force::of(radius).depth);
        let way = Vec2::new(way.x(), way.y() * aspect);
        let reach = toss_reach(radius);
        radius != BOMB_WIDE_RADIUS || way.distance_squared_to(Vec2::default()) <= reach * reach
    }
}
