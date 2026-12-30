//! Что котик делает по командам ленты: ходит, берёт и кладёт груз, красит, ставит и копает блоки, пинает
//! мячик. Не вышло — отвечает почему.

use super::{is_beyond, is_far, Console, Post};
use crate::{
    body::center,
    canvas::Rect,
    catalog::{
        balance::{
            CLOCKWORK_CARRY, CLOCKWORK_DROP, CLOCKWORK_LEASH, CLOCKWORK_PAINT, HEIST_TOY_LEASH,
        },
        Item, Machine as Kind, Place, Tile,
    },
    clockwork::{Cmd, Why},
    inventory::Stack,
    math::Vec2,
    paws::{breaks, floating_near},
    world::{fair::Pick, inside, work::takes_cargo, Building, GameWorld, Omen, Work},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::replace;

/// Глубже котик за такт не опускается, когда пол из-под него убрали.
const FALL: i32 = 24;

impl GameWorld {
    /// Выполнить команду.
    pub(super) fn follow_tape(
        &mut self,
        i: usize,
        console: &mut Console,
        cmd: Cmd,
    ) -> Result<(), Why> {
        let post = self.post(i, console);
        match cmd {
            Cmd::Step => {
                self.check_step(i, post.ahead())?;
                self.walk_to(i, console, post.ahead());
            }
            Cmd::Up => {
                let ledge = self.find_ledge(i, post)?;
                self.walk_to(i, console, ledge);
                console.count(|run| run.ups += 1);
            }
            Cmd::Down => {
                let floor = self.find_floor(i, post)?;
                self.walk_to(i, console, floor);
            }
            Cmd::Turn => {
                console.away = Some(Post {
                    facing: -post.facing,
                    ..post
                });
            }
            Cmd::Take => self.take_ahead(i, console, post)?,
            Cmd::Put => self.put_cargo(i, console, post)?,
            Cmd::Paint => paint(console, post),
            Cmd::Place => {
                self.place_block(i, console, post.ahead())?;
                console.count(|run| run.places += 1);
            }
            Cmd::Dig => {
                self.dig_out(i, post.ahead())?;
                console.count(|run| run.digs += 1);
            }
            Cmd::Delve => {
                self.delve(i, console, post)?;
                console.count(|run| run.digs += 1);
            }
            Cmd::Kick => self.kick(i, post)?,
            _ => {}
        }
        Ok(())
    }

    // ------------------------------------------------------------------ ХОДЬБА

    fn walk_to(&self, i: usize, console: &mut Console, to: Post) {
        self.go(i, console, to);
        console.count(|run| run.moves += 1);
    }

    /// Почему котику не встать в эту клетку. Во дворе соседа поводок длиннее (`step_block`).
    fn check_step(&self, i: usize, to: Post) -> Result<(), Why> {
        let cell = self.cell_of_post(i, to);
        let extra = self.yard_at(cell).map_or(0, |_| HEIST_TOY_LEASH);
        let leash = CLOCKWORK_LEASH + extra;
        if !self.is_open_to_cat(i, to) {
            Err(Why::Wall)
        } else if !self.is_floor(i, to) {
            Err(Why::Cliff)
        } else if self.is_rival_bank(cell) {
            // Перед копилкой соседа он встаёт сам: «пока — шаг» доводит до неё с любого места.
            Err(Why::Wall)
        } else if is_beyond(to.at, leash) {
            Err(Why::Leash)
        } else {
            Ok(())
        }
    }

    /// Глаз котика: получится ли «шаг» оттуда, где он стоит (`ahead_free`).
    pub(super) fn sees_way(&self, i: usize, console: &Console) -> bool {
        self.check_step(i, self.post(i, console).ahead()).is_ok()
    }

    /// Ступенька в один блок, наискосок вперёд и вверх (`up_plan`).
    fn find_ledge(&self, i: usize, post: Post) -> Result<Post, Why> {
        let front = post.ahead();
        if self.is_open_to_cat(i, front) {
            return Err(Why::NoStep);
        } else if !self.is_open_to_cat(i, post.step(0, -1)) {
            return Err(Why::Ceiling);
        }
        let ledge = front.step(0, -1);
        if !self.is_open_to_cat(i, ledge) {
            return Err(Why::High);
        }
        self.check_step(i, ledge)?;
        Ok(ledge)
    }

    /// Пол под уступом, на который котик спрыгнет (`down_plan`).
    fn find_floor(&self, i: usize, post: Post) -> Result<Post, Why> {
        let mut at = post.ahead();
        if !self.is_open_to_cat(i, at) {
            return Err(Why::Wall);
        } else if self.is_floor(i, at) {
            return Err(Why::NoDrop);
        }
        for _ in 0..CLOCKWORK_DROP {
            at = at.step(0, 1);
            if !self.is_open_to_cat(i, at) {
                // Ниже не пол и не воздух, а лава.
                return Err(Why::Cliff);
            } else if self.is_floor(i, at) {
                self.check_step(i, at)?;
                return Ok(at);
            }
        }
        Err(Why::Deep)
    }

    /// Пол из-под котика убрали — он опускается на пол ниже (`_fall`).
    pub(super) fn sink_cat(&self, i: usize, console: &mut Console) {
        let post = self.post(i, console);
        let mut to = post;
        for _ in 0..FALL {
            let below = to.step(0, 1);
            if self.is_floor(i, to) || !self.is_open_to_cat(i, to) || !self.is_open_to_cat(i, below)
            {
                break;
            }
            to = below;
        }
        if to != post {
            self.go(i, console, to);
        }
    }

    // ------------------------------------------------------------------ ГРУЗ

    /// Постройка для дела: та, что перед котиком, а не годится — та, в чьей клетке он стоит. Сам пульт не в
    /// счёт (`_near`).
    fn beside_cat(&self, i: usize, post: Post, fits: fn(&Building) -> bool) -> Option<usize> {
        let near = [post.ahead(), post].map(|post| self.building_at(self.cell_of_post(i, post)));
        let mut near = near.into_iter().flatten();
        near.find(|&n| n != i && fits(&self.buildings[n]))
    }

    /// Даст ли сундук вещи этому пульту. Двор соседа по ярмарке и запас соседа по миру — чужие
    /// (`Chest.gives_to`).
    fn lends(&self, chest: usize, i: usize) -> bool {
        let (source, console) = (&self.buildings[chest], &self.buildings[i]);
        self.gives_to(chest, console.builder) && (console.kept || !self.is_neighbors(source))
    }

    /// «Возьми» у копилки соседа ночью вражды снимает рыбку с её замка, а в остальных местах берёт груз.
    fn take_ahead(&mut self, i: usize, console: &mut Console, post: Post) -> Result<(), Why> {
        let bank = self.cell_of_post(i, post.ahead());
        if !self.is_rival_bank(bank) {
            return self.grab_cargo(i, console, post);
        }
        match self.pick_lock(bank) {
            Pick::NotNow => return Err(Why::Shut),
            Pick::Red => return Err(Why::Red),
            Pick::Hooked => {}
            Pick::Won => console.next = console.tape.len() - 1,
        }
        Ok(())
    }

    /// «Возьми»: одинаковые вещи из сундука рядом, пока лапы не полны (`_take`).
    fn grab_cargo(&mut self, i: usize, console: &mut Console, post: Post) -> Result<(), Why> {
        let chest = self.beside_cat(i, post, |building| building.chest.is_some());
        let n = chest.ok_or(Why::NoBox)?;
        if !self.lends(n, i) {
            self.tell_refused(n, i);
            return Err(Why::Empty);
        }
        let slots = self.buildings[n]
            .chest
            .iter()
            .flat_map(|chest| &chest.slots);
        let first = slots.map(|slot| slot.item).find(|&item| item != Item::NONE);
        let first = first.ok_or(Why::Empty);
        let Stack {
            item: held, count, ..
        } = console.cargo;
        let item = match (count, console.want) {
            (0, Item::NONE) => first?,
            (0, want) => want,
            _ => held,
        };
        let room = CLOCKWORK_CARRY as u32 - count;
        let taken = self.buildings[n].take_out(Stack::new(item, room)).count;
        if count + taken == 0 {
            // Пуст ли сундук или в нём лежит не то, что показали.
            return Err(first.err().unwrap_or(Why::NoSuch));
        }
        console.cargo = Stack::new(item, count + taken);
        if taken > 0 {
            console.source = Some(self.buildings[n].cell);
        }
        Ok(())
    }

    /// «Положи»: в постройку рядом, которая берёт груз. Чего она не взяла, остаётся в лапах, и это не отказ:
    /// в следующий круг котик попробует снова (`_put`).
    fn put_cargo(&mut self, i: usize, console: &mut Console, post: Post) -> Result<(), Why> {
        if console.cargo.is_empty() {
            return Err(Why::Bare);
        }
        let n = self.beside_cat(i, post, takes_cargo).ok_or(Why::Nowhere)?;
        let source = console.source.and_then(|cell| self.building_at(cell));
        if source.is_some_and(|source| self.is_cargo_barred(source, n)) {
            return Err(Why::Nowhere);
        }
        let taken = self.receive_cargo(n, console.cargo);
        // Пустил луч, и груз принят в дело, а не просто переложен в сундук.
        let is_deed = !matches!(self.buildings[n].kind, Kind::Chest | Kind::RequestBox);
        if taken > 0 && is_deed && console.run.is_some_and(|run| run.beam) {
            self.note_automation(self.buildings[i].builder);
        }
        if let (Some(source), true) = (console.source, taken > 0) {
            let day = self.clock.day;
            if let Work::Feeder(feeder) = &mut self.buildings[n].work {
                feeder.feed_from(source, day);
            }
        }
        console.cargo.count -= taken;
        if console.cargo.is_empty() {
            (console.cargo, console.source) = (Stack::EMPTY, None);
        }
        console.count(|run| run.carried += taken);
        Ok(())
    }

    /// Лапы пустеют: груз — обратно в сундук, а что не влезло или сундука уже нет — на землю у пульта
    /// (`_unload`).
    pub(super) fn empty_paws(&mut self, i: usize, console: &mut Console) {
        let cargo = replace(&mut console.cargo, Stack::EMPTY);
        let chest = console
            .source
            .take()
            .and_then(|cell| self.building_at(cell));
        let left = chest.map_or(cargo, |chest| self.put_back(chest, cargo));
        self.put_out_of(i, chest, left, true);
    }

    // ------------------------------------------------------------------ БЛОКИ

    /// Сундук вплотную к пульту: из него «поставь» берёт блоки, в него «копай» складывает выкопанное. Из
    /// нескольких — тот, что с другой стороны от котика (`supply`).
    pub(in crate::world) fn console_chest(&self, i: usize) -> Option<usize> {
        let side = self.home_side(i);
        let mut near = [(-side, 0), (side, 0), (0, -1), (0, 1)].into_iter();
        near.find_map(|at| {
            let n = self.building_at(self.cell_of_post(i, Post { at, facing: side }))?;
            self.buildings[n].chest.is_some().then_some(n)
        })
    }

    /// «Поставь»: блок из сундука у пульта — в клетку перед котиком (`_place`).
    fn place_block(&mut self, i: usize, console: &Console, spot: Post) -> Result<(), Why> {
        let n = self.console_chest(i).ok_or(Why::NoBox)?;
        if is_far(spot.at) {
            return Err(Why::Leash);
        }
        let cell @ Cell { x, y } = self.cell_of_post(i, spot);
        let tile = Tile(self.cells.tile(x, y));
        let is_free =
            inside(x.into(), y.into()).is_some() && (tile == Tile::AIR || tile.is_liquid());
        let corner = Vec2::new(f64::from(x * 16), f64::from(y * 16));
        let is_taken =
            self.building_at(cell).is_some() || self.cats().any(|cat| cat.touches(corner, 16.0));
        if !is_free || is_taken {
            return Err(Why::Busy);
        } else if !self.lends(n, i) {
            return Err(Why::NoBlock);
        }
        let is_vent = self.land.vents.contains(&cell);
        let block = |slot: &Stack| match self.catalog.item(slot.item).place {
            _ if slot.is_empty() || ![Item::NONE, slot.item].contains(&console.want) => None,
            Place::Tile(tile) if tile != Tile::VENT_GRATE || is_vent => Some((slot.item, tile)),
            _ => None,
        };
        let mut slots = self.buildings[n]
            .chest
            .iter()
            .flat_map(|chest| &chest.slots);
        let (item, tile) = slots.find_map(block).ok_or(Why::NoBlock)?;
        self.buildings[n].take_out(Stack::new(item, 1));
        self.set_tile(x, y, tile.0);
        self.omens.push(Omen::Smashed { cell, tile });
        Ok(())
    }

    /// Выкопать клетку в сундук у пульта: то, что выкопал бы герой, а постройки — нет. Сундук полон — блок
    /// остаётся на месте (`_dig_at`).
    fn dig_out(&mut self, i: usize, spot: Post) -> Result<(), Why> {
        let n = self.console_chest(i).ok_or(Why::NoBox)?;
        if is_far(spot.at) {
            return Err(Why::Leash);
        }
        let cell @ Cell { x, y } = self.cell_of_post(i, spot);
        let tile = Tile(self.cells.tile(x, y));
        if self.building_at(cell).is_some() {
            return Err(Why::Hard);
        } else if inside(x.into(), y.into()).is_none() || tile == Tile::AIR || tile.is_liquid() {
            return Err(Why::Nothing);
        }
        let is_guarded = !self.is_workshop() && self.is_protected(x, y);
        if is_guarded || !breaks(&self.space(), (x, y)) {
            return Err(Why::Hard);
        }
        let loot = self.catalog.drop(tile);
        if loot != Item::NONE && !self.takes_item(n, loot) {
            return Err(Why::Full);
        }
        self.set_tile(x, y, Tile::AIR.0);
        self.omens.push(Omen::Smashed { cell, tile });
        self.keep(i, n, loot, (x, y));
        // Срубил ствол — крона без опоры падает, и брёвна из неё — туда же.
        let fallen = floating_near(&self.space(), (x, y), tile);
        let is_trunk = |&(x, y): &(i32, i32)| self.cells.tile(x, y) == Tile::TREE.0;
        let logs: Vec<(i32, i32)> = fallen.iter().copied().filter(is_trunk).collect();
        for (x, y) in fallen {
            self.set_tile(x, y, Tile::AIR.0);
        }
        for log in logs {
            self.keep(i, n, Item::LOG, log);
        }
        Ok(())
    }

    /// Выкопанное — в сундук, а чему нет места — на землю там, где выкопано (`_keep`).
    fn keep(&mut self, i: usize, chest: usize, item: Item, from: (i32, i32)) {
        if item != Item::NONE {
            let left = self.buildings[chest].stow(&self.catalog, Stack::new(item, 1));
            self.set_down(i, Some(chest), left, center(from), false);
        }
    }

    /// «Рой»: блок под котиком — в сундук, а сам он опускается в вырытое. Из-под постройки, в клетке
    /// которой он стоит, пол не уходит (`_delve`).
    fn delve(&mut self, i: usize, console: &mut Console, post: Post) -> Result<(), Why> {
        if self.building_at(self.cell_of_post(i, post)).is_some() {
            return Err(Why::Hard);
        }
        self.check_landing(i, post.step(0, 1))?;
        self.dig_out(i, post.step(0, 1))?;
        self.sink_cat(i, console);
        Ok(())
    }

    /// Опустится ли котик, если вырыть эту клетку: под ней пол, и он на поводке (`_landing`).
    fn check_landing(&self, i: usize, mut at: Post) -> Result<(), Why> {
        while !is_far(at.at) {
            let below = at.step(0, 1);
            let Cell { x, y } = self.cell_of_post(i, below);
            if self.cells.solid(self.cells.tile(x, y)) {
                return Ok(());
            } else if !self.is_open_to_cat(i, below) {
                return Err(Why::Cliff);
            }
            at = below;
        }
        Err(Why::Leash)
    }

    // ------------------------------------------------------------------ МЯЧИК

    /// «Пни»: ближайший мячик в клетке котика или перед ней летит вперёд и ложится в пяти клетках (`_kick`).
    fn kick(&mut self, i: usize, post: Post) -> Result<(), Why> {
        let cell @ Cell { x, y } = self.buildings[i].cell;
        let feet = center((x, y)) + post.feet();
        let side = f64::from(post.facing);
        let left = (feet.x() - side * 8.0).min(feet.x() + side * 24.0);
        let zone = Rect::new(left as f32, (feet.y() - 18.0) as f32, 32.0, 20.0);
        self.kick_from(zone, feet.x(), side, cell)
            .then_some(())
            .ok_or(Why::NoBall)
    }
}

/// «Покрась»: пол под котиком. Больше стольких клеток пульт не помнит, и самая старая стирается (`_paint`).
fn paint(console: &mut Console, Post { at, .. }: Post) {
    if console.paint.contains(&at) {
        return;
    }
    console.paint.push(at);
    let extra = console.paint.len().saturating_sub(CLOCKWORK_PAINT as usize);
    console.paint.drain(..extra);
    console.count(|run| run.paints += 1);
}
