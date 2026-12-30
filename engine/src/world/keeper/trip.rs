//! Ходка соседа: ближняя поломка и соседние с ней, блоки для них из сундука, дорога туда и обратно. Чинить нечем — он идёт
//! добывать: копает в своей шахте или рубит дерево.

use super::{
    add, count_of,
    rules::{Fault, Fix, Print},
    spend, Counts, Duty, Job, Keeper, Post, HOME,
};
use crate::{
    body::TILE,
    catalog::{balance::WORKER_STEP, Item, Place, Tile},
    dna,
    inventory::Stack,
    keeper::Case,
    math::Vec2,
    sound::Sound,
    world::{work::Ground, GameWorld},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::take;

/// С одного места он достаёт до стольких клеток.
pub(super) const REACH: i32 = 4;
/// Поломок за одну сверку разбирает не больше.
const SCANNED: usize = 96;
/// Клетку, в которой кто-то стоит, обходит столько раз, а потом оставляет до следующей ходки.
pub(super) const SKIPS: u32 = 3;
/// Блок он копает столько секунд на единицу твёрдости породы, но не быстрее.
const DIGS: f64 = 2.0;
const DIGS_LEAST: f64 = 0.4;
/// Чего он ждёт от игроков, называет не больше стольких вещей.
const ASKS: usize = 3;
/// О нехватке напоминает раз в столько секунд.
const NAGS: f64 = 30.0;
/// Каким блоком видна в лапках машина.
const MACHINE: Tile = Tile::STEEL;
/// Не дальше стольких клеток от таблички он ходит к ничьему сундуку.
const FARM: i32 = 120;

impl Keeper {
    /// Ещё раз обойти эту клетку. Какой раз — в ответе.
    pub(super) fn skip(&mut self, cell: Cell) -> u32 {
        let known = self.skips.iter().position(|&(known, _)| known == cell);
        let i = known.unwrap_or_else(|| {
            self.skips.push((cell, 0));
            self.skips.len() - 1
        });
        self.skips[i].1 += 1;
        self.skips[i].1
    }

    fn stay_home(&mut self, duty: Duty) {
        (self.duty, self.trip, self.progress) = (duty, (0, 0), 0.0);
        self.road.clear();
    }
}

impl GameWorld {
    /// Дома ли у него эта вещь, не считая чужого: сколько лежит в сундуке и сколько ещё не влезло из запаса.
    fn keeper_goods(&self, keeper: &Keeper, post: &Post) -> Counts {
        let mut goods = self.own_stock(keeper, post.cell);
        for &(item, count) in &keeper.kit_left {
            add(&mut goods, item, count);
        }
        goods
    }

    /// Сверка и план ходки (`_plan`).
    pub(super) fn plan_trip(&mut self, keeper: &mut Keeper, post: &Post) {
        keeper.head.news.clear();
        self.unpack_kit(keeper, post);
        self.roll_ball(keeper, post);
        let print = self.keeper_print(keeper, post);
        let faults = self.faults(&print, post.cell, SCANNED);
        keeper.short.clear();
        if faults.is_empty() {
            keeper.asks.clear();
            if keeper.duty == Duty::Waits {
                self.keeper_says(keeper, post, Case::Done);
            }
            keeper.stay_home(Duty::Home);
            if !self.open_library(keeper, post) && !keeper.library.is_busy {
                self.think_up(keeper, post);
            }
            if !keeper.library.is_busy && !keeper.is_waiting_for_plan() {
                self.go_sowing(keeper, post);
            }
            return;
        }
        let mut have = self.keeper_goods(keeper, post);
        let limit = post.charter.carry as usize;
        let mut target: Option<Cell> = None;
        let mut picked: Vec<Cell> = Vec::new();
        let mut parcel = Counts::new();
        let (mut mends, mut fuels) = (false, false);
        // Всё стоит, просят только угля: это не повод бросать стройку.
        let is_built = faults.len() < SCANNED && faults.iter().all(|fault| fault.fix == Fix::Fuel);
        for fault in self.free_first(faults) {
            let Fault {
                cell, want, item, ..
            } = fault;
            if item != Item::NONE && count_of(&have, item) == 0 {
                add(&mut keeper.short, item, 1);
                continue;
            }
            let is_near = target.is_none_or(|target| {
                (cell.x - target.x).abs() <= REACH && (cell.y - target.y).abs() <= REACH
            });
            if picked.len() >= limit || !is_near {
                continue;
            }
            if item != Item::NONE {
                spend(&mut have, item, 1);
                add(&mut parcel, item, 1);
            }
            let is_block = fault.fix == Fix::Block;
            fuels |= fault.fix == Fix::Fuel;
            mends |= fault.fix != Fix::Fuel && (want != Tile::AIR || !is_block);
            if target.is_none() {
                target = Some(cell);
                keeper.cargo = if is_block { want } else { MACHINE };
            }
            picked.push(cell);
        }
        keeper.asks = self.keeper_asks(keeper, post, &print);
        let Some(target) = target else {
            if is_built && self.open_library(keeper, post) {
                return;
            }
            // Чинить нечем. Что копается или растёт — добывает сам, остального ждёт.
            if self.go_gathering(keeper, post, &print) || self.go_sowing(keeper, post) {
                return;
            }
            keeper.stay_home(Duty::Waits);
            if keeper.voice.nags(NAGS) {
                self.keeper_says(keeper, post, Case::Wait);
            }
            // Пока ждёт, своё не бросает: недостроенное оставит как есть, новое придумает.
            if !keeper.library.is_busy {
                self.trim_works(keeper);
                self.think_up(keeper, post);
            }
            return;
        };
        keeper.stall = 0.0;
        let chest = self.keeper_chest(post.cell);
        for (item, count) in parcel {
            let spare = count_of(&keeper.kit_left, item).min(count);
            spend(&mut keeper.kit_left, item, spare);
            if let Some(chest) = chest.filter(|_| count > spare) {
                self.buildings[chest].take_out(Stack::new(item, count - spare));
            }
            add(&mut keeper.bag, item, count);
        }
        self.settle_debts(keeper, post);
        keeper.todo = picked;
        keeper.skips.clear();
        keeper.job = Job::Fix;
        self.set_keeper_out(keeper, post, target);
        // Строит своё — об этом он уже сказал, и «чиню» тут не к месту.
        if !keeper.is_inventing() {
            let case = match (mends, fuels) {
                (true, _) => Case::Fix,
                (_, true) => Case::Fuel,
                _ => Case::Tidy,
            };
            self.keeper_says(keeper, post, case);
        }
    }

    /// Клетки, где кто-то стоит, — в конце: один зритель посреди площадки не должен держать всю стройку.
    fn free_first(&self, faults: Vec<Fault>) -> Vec<Fault> {
        let is_free = |fault: &Fault| {
            let is_block = fault.want != Tile::AIR && self.cells.solid(fault.want.0);
            !is_block || !self.is_someone_in(fault.cell)
        };
        let (free, taken): (Vec<Fault>, Vec<Fault>) = faults.into_iter().partition(is_free);
        [free, taken].concat()
    }

    /// Чего не хватило и что ему самому не добыть: сначала то, чего нужно больше (`_asks_now`).
    fn keeper_asks(&self, keeper: &Keeper, post: &Post, print: &Print) -> Counts {
        let short = keeper.short.iter().copied();
        let has = |item| {
            self.can_gather(print, post, item) || self.free_chest_for(post.cell, item).is_some()
        };
        let mut asks: Counts = short
            .filter(|&(item, _)| !has(item))
            .map(|(item, count)| (item, count.clamp(1, 255)))
            .collect();
        asks.sort_by_key(|&(item, count)| (core::cmp::Reverse(count), item.0));
        asks.truncate(ASKS);
        asks
    }

    /// Выйти к этой клетке (`_set_out`).
    pub(super) fn set_keeper_out(&mut self, keeper: &mut Keeper, post: &Post, to: Cell) {
        let (right, down) = (to.x - post.cell.x, to.y - post.cell.y);
        keeper.trip = (right, down);
        keeper.road.clear();
        keeper.long = 0.0;
        let road = if keeper.trip == (0, 0) {
            Vec::new()
        } else {
            Ground(&self.cells).road(post.cell, to)
        };
        if road.len() > 1 {
            keeper.road.push(HOME);
            for Cell { x, y } in &road[1..] {
                let step = Vec2::new(
                    f64::from(x - post.cell.x) * TILE,
                    f64::from(y - post.cell.y) * TILE + HOME.y(),
                );
                keeper.long += step.distance_to(keeper.road[keeper.road.len() - 1]);
                keeper.road.push(step);
            }
        }
        let steps = match keeper.road.len() {
            // Дороги нет: идёт напрямик.
            0 | 1 => Vec2::new(right.into(), down.into()).length(),
            count => (count - 1) as f64,
        };
        keeper.span = (steps * WORKER_STEP).max(0.5);
        (keeper.timer, keeper.progress) = (keeper.span, 0.0);
        keeper.duty = Duty::Goes;
        keeper.tally.trips += 1;
    }

    // ------------------------------------------------------------------ РАБОТА

    /// Одно дело на месте. `false` — делать тут больше нечего.
    pub(super) fn do_job(&mut self, keeper: &mut Keeper, post: &Post) -> bool {
        let print = self.keeper_print(keeper, post);
        match keeper.job {
            Job::Fix => self.fix_one(keeper, &print),
            Job::Sow => self.sow_bed(keeper, &print),
            Job::Dig => self.dig_one(keeper, post, &print),
            Job::Chop => {
                self.chop_tree(keeper, post);
                false
            }
            Job::Take => {
                self.take_shared(keeper, post);
                false
            }
        }
    }

    /// Починить одну клетку (`_fix_one`).
    fn fix_one(&mut self, keeper: &mut Keeper, print: &Print) -> bool {
        while !keeper.todo.is_empty() {
            let cell = keeper.todo.remove(0);
            let want = print.cells.get(&cell);
            // Уже в порядке: кто-то починил раньше.
            let Some(fault) = want.and_then(|&want| self.fault_at(print, cell, want)) else {
                continue;
            };
            let Fault {
                want, have, item, ..
            } = fault;
            if fault.fix != Fix::Block {
                if self.fix_machine(keeper, print, fault) {
                    return !keeper.todo.is_empty();
                }
                continue;
            }
            // Блок в сумке кончился — в следующую ходку.
            if item != Item::NONE && count_of(&keeper.bag, item) == 0 {
                continue;
            }
            if want != Tile::AIR && self.cells.solid(want.0) && self.is_someone_in(cell) {
                if keeper.skip(cell) <= SKIPS {
                    keeper.todo.push(cell);
                    return true;
                }
                continue;
            }
            if !self.takes_tile(cell, want) {
                continue;
            }
            self.clear_block(keeper, fault);
            self.set_tile(cell.x, cell.y, want.0);
            spend(&mut keeper.bag, item, 1);
            keeper.tally.fixed += i64::from(want != Tile::AIR);
            keeper.cargo = want;
            self.chip_at(cell, if want == Tile::AIR { have } else { want }, 1.1);
            return !keeper.todo.is_empty();
        }
        false
    }

    /// Снять чужой блок: он ляжет в сумку.
    fn clear_block(&mut self, keeper: &mut Keeper, fault: Fault) {
        if fault.have != Tile::AIR {
            keeper.keep_find(fault.cell, fault.have, fault.find);
            keeper.tally.tidied += 1;
        }
    }

    /// Поставить машину, вернуть её настройки или подкинуть угля (`_fix_machine`). `false` — нечем.
    fn fix_machine(&mut self, keeper: &mut Keeper, print: &Print, fault: Fault) -> bool {
        let cell = fault.cell;
        let is_short = |keeper: &Keeper| count_of(&keeper.bag, fault.item) == 0;
        match fault.fix {
            Fix::Fuel => {
                let ember = self.building_at(cell).filter(|_| !is_short(keeper));
                if ember.is_none_or(|i| self.feed_ember(i, 1) == 0) {
                    return false;
                }
                spend(&mut keeper.bag, Item::COAL, 1);
                keeper.tally.fed += 1;
                keeper.cargo = Tile::COAL_ORE;
                self.hear_at(cell, Sound::Craft, -12.0, 1.0);
                return true;
            }
            Fix::Tune => self.retune(cell, &print.machines[fault.machine].1),
            Fix::Put | Fix::Block => {
                if is_short(keeper) {
                    return false;
                }
                self.clear_block(keeper, fault);
                if fault.have != Tile::AIR {
                    self.set_tile(cell.x, cell.y, Tile::AIR.0);
                }
                let (kind, settings) = &print.machines[fault.machine];
                if !self.build_kept(*kind, cell, settings) {
                    return false;
                }
                spend(&mut keeper.bag, fault.item, 1);
            }
        }
        keeper.tally.fixed += 1;
        keeper.cargo = MACHINE;
        self.chip_at(cell, MACHINE, 1.1);
        true
    }

    // ------------------------------------------------------------------ ДОБЫЧА

    /// Пойти за тем, чего не хватило. `false` — сам он такого не добудет (`_gather`).
    fn go_gathering(&mut self, keeper: &mut Keeper, post: &Post, print: &Print) -> bool {
        // Давно оставленное хозяйство не пустует зря: первым делом — его сундуки.
        let farm = keeper.short.iter().find_map(|&need| {
            let chest = self.free_chest_for(post.cell, need.0)?;
            Some((need, self.buildings[chest].cell))
        });
        if let Some((need, spot)) = farm {
            self.set_gathering(keeper, post, need, (Job::Take, spot, Case::Farm));
            return true;
        }
        for i in 0..keeper.short.len() {
            let (item, count) = keeper.short[i];
            let way = if let Some((spot, mine)) = self.mine_cell(print, post.cell, item) {
                keeper.mine = mine;
                let is_new = mine >= keeper.mines;
                if is_new {
                    // В прежних шахтах такой породы больше нет, и он открывает соседнюю.
                    keeper.mines = mine + 1;
                    self.note("mine", "", keeper.mines.into());
                }
                (Job::Dig, spot, if is_new { Case::Mine } else { Case::Dig })
            } else if let Some(tree) = self.tree_for(post.cell, &post.charter.name, item) {
                keeper.tree = tree;
                let (x, y) = self.plants[tree].stands();
                (Job::Chop, Cell { x, y: y - 1 }, Case::Dig)
            } else {
                continue;
            };
            self.set_gathering(keeper, post, (item, count), way);
            return true;
        }
        false
    }

    /// Идёт за этой вещью: каким делом, куда и что об этом скажет (`_gather_start`).
    fn set_gathering(
        &mut self,
        keeper: &mut Keeper,
        post: &Post,
        (item, count): (Item, u32),
        (job, spot, case): (Job, Cell, Case),
    ) {
        keeper.job = job;
        keeper.want = item;
        keeper.needs = count.clamp(1, post.charter.carry);
        (keeper.got, keeper.stall) = (0, 0.0);
        keeper.cargo = Tile::AIR;
        self.set_keeper_out(keeper, post, spot);
        self.keeper_says(keeper, post, case);
    }

    /// Ничей сундук, где это есть, — ближний к табличке. Сундуки хозяев, тайники руин и его собственный сюда не попадают
    /// (`free_chest_for`).
    pub(super) fn free_chest_for(&self, post: Cell, item: Item) -> Option<usize> {
        let own = self.keeper_chest(post);
        let gap = |i: usize| {
            let Cell { x, y } = self.buildings[i].cell;
            ((x - post.x).abs(), (y - post.y).abs())
        };
        let chests = self.shared_chests().filter(|&i| {
            let (right, down) = gap(i);
            let stock = self.buildings[i].chest.as_ref();
            Some(i) != own
                && right.max(down) <= FARM
                && stock.is_some_and(|stock| stock.count_of(item) > 0)
        });
        chests.min_by_key(|&i| {
            let (right, down) = gap(i);
            right + down
        })
    }

    /// Взять из ничьего сундука, сколько не хватает. Пока он шёл, сундук могли опустошить или забрать (`_take_one`).
    fn take_shared(&mut self, keeper: &mut Keeper, post: &Post) {
        let (right, down) = keeper.trip;
        let spot = Cell {
            x: post.cell.x + right,
            y: post.cell.y + down,
        };
        let chest = self
            .shared_chests()
            .find(|&i| self.buildings[i].cell == spot);
        let stock = |i: usize| self.buildings[i].chest.as_ref();
        let has = chest
            .and_then(stock)
            .map_or(0, |stock| stock.count_of(keeper.want));
        let count = has.min(keeper.needs.saturating_sub(keeper.got));
        let Some(chest) = chest.filter(|_| count > 0) else {
            return;
        };
        self.buildings[chest].take_out(Stack::new(keeper.want, count));
        add(&mut keeper.finds, keeper.want, count);
        keeper.got += count;
        keeper.cargo = match self.catalog.item(keeper.want).place {
            Place::Tile(tile) => tile,
            _ => MACHINE,
        };
        self.hear_at(spot, Sound::Pickup, -10.0, 0.9);
    }

    /// Выкопать один блок в шахте. Порода в ней кончилась посреди ходки — домой.
    fn dig_one(&mut self, keeper: &mut Keeper, post: &Post, print: &Print) -> bool {
        if keeper.got >= keeper.needs {
            return false;
        }
        let spot = self.mine_cell(print, post.cell, keeper.want);
        let Some((cell, _)) = spot.filter(|&(_, mine)| mine == keeper.mine) else {
            return false;
        };
        let tile = Tile(self.cells.tile(cell.x, cell.y));
        self.set_tile(cell.x, cell.y, Tile::AIR.0);
        keeper.note_dug(cell, tile.0);
        add(&mut keeper.finds, keeper.want, 1);
        keeper.got += 1;
        keeper.tally.dug += 1;
        keeper.cargo = tile;
        // Твёрдую породу он копает дольше, как и любой котик.
        keeper.beat = (self.catalog.tile(tile).hard * DIGS).max(DIGS_LEAST);
        self.chip_at(cell, tile, 0.8);
        keeper.got < keeper.needs
    }

    /// Срубить дерево и посадить на его месте своё — по своей нашивке и со своим именем.
    fn chop_tree(&mut self, keeper: &mut Keeper, post: &Post) {
        let number = keeper.tree;
        let seconds = self.clock.seconds;
        let plant = self.plants.get(number);
        if !plant.is_some_and(|plant| self.can_fell(plant) && plant.is_grown(seconds)) {
            return;
        }
        for parcel in self.cut_down(number) {
            add(&mut keeper.finds, parcel.item, parcel.count);
        }
        let coat = (post.charter.look.0 & 15) as u8;
        let dna = keeper.patch(post.charter);
        let dna = dna.map_or(0, |patch| dna::of(&patch, coat));
        let plant = &mut self.plants[number];
        if plant.kind.takes_dna() {
            (plant.dna, plant.by) = (dna::clean(dna), post.charter.name.clone());
        }
        keeper.tally.chopped += 1;
        keeper.cargo = Tile::LOG;
        let (right, down) = keeper.trip;
        let place = Cell {
            x: post.cell.x + right,
            y: post.cell.y + down,
        };
        self.hear_at(place, Sound::Place, -8.0, 0.7);
    }

    /// Вернулся: что ему пригодится — в сундук, остальное — к табличке, бери кто хочет (`_come_home`).
    pub(super) fn unload_keeper(&mut self, keeper: &mut Keeper, post: &Post) {
        let print = self.keeper_print(keeper, post);
        for (item, count) in take(&mut keeper.bag) {
            self.keeper_stows(post, item, count);
        }
        for (item, count) in take(&mut keeper.finds) {
            if print.wanted.contains(item) {
                self.keeper_stows(post, item, count);
            } else {
                self.lay_out(post, item, count, None);
            }
        }
        self.return_blocks(keeper, post, &print);
        self.settle_debts(keeper, post);
        keeper.todo.clear();
        let has_sown = keeper.job == Job::Sow;
        keeper.job = Job::Fix;
        keeper.cargo = Tile::AIR;
        keeper.stay_home(Duty::Home);
        keeper.scan = 0.4;
        if !has_sown && self.is_whole(&print) {
            self.keeper_says(keeper, post, Case::Done);
        }
    }
}
