//! Что сосед строит сам: постройки файла «на вырост» — одну за другой, через столько-то смен, — и те, что придумал когда-то
//! на Godot. Здесь же запас, который даёт ему файл мира, и мячики, которые он выкатывает на площадки.

use super::{
    add, count_of,
    head::Idea,
    lot::is_template,
    rules::{cells_of, Want},
    Keeper, Library, Own, Post, SCAN,
};
use crate::{
    body::{center, TILE},
    catalog::{Item, Tile},
    chat::{is_name, tidy, Mode},
    inventory::Stack,
    keeper::Case,
    math::Vec2,
    sound::Sound,
    world::GameWorld,
    worldgen::{Area, Cell},
};
use alloc::{string::String, vec::Vec};
use core::mem::take;

/// Мячик он выкатывает, когда котик или мячик не дальше стольких клеток от площадки.
const NEAR: i32 = 10;
const LOB: f64 = -120.0;
/// Свою постройку, которую нечем достроить, он через столько секунд оставляет как есть.
const STALLS: f64 = 120.0;
/// Табличек построек «на вырост» он помнит не больше.
pub(super) const PLAQUES: usize = 12;
/// Букв в названии своей постройки и ников на табличке.
const NAME: usize = 24;
pub(super) const NAMED: usize = 3;

impl Keeper {
    /// Строит ли он сейчас своё (`head_busy`).
    pub(super) fn is_inventing(&self) -> bool {
        self.works.iter().any(|own| own.is_busy)
    }

    /// Какую постройку файла он строит или построил последней.
    pub(super) fn thing<'a>(&self, post: &Post<'a>) -> &'a str {
        let begun = self.library.begun.checked_sub(1);
        let name = begun.and_then(|number| post.charter.library.get(number));
        name.map_or("", String::as_str)
    }
}

impl GameWorld {
    /// Запас файла мира достаётся ему один раз, а вырос номер запаса — ещё раз. Что не влезло в сундук, ждёт места
    /// (`_kit_check`).
    pub(super) fn unpack_kit(&mut self, keeper: &mut Keeper, post: &Post) {
        if post.charter.kit > keeper.kit {
            keeper.kit = post.charter.kit;
            for parcel in &post.charter.stock {
                add(&mut keeper.kit_left, parcel.item, parcel.count);
            }
        }
        let Some(chest) = self.keeper_chest(post.cell) else {
            return;
        };
        let mut has_put = false;
        for (item, count) in take(&mut keeper.kit_left) {
            let left = self.buildings[chest].stow(&self.catalog, Stack::new(item, count));
            has_put |= left.count < count;
            if left.count > 0 {
                add(&mut keeper.kit_left, item, left.count);
            }
        }
        if has_put {
            self.settle_debts(keeper, post);
        }
    }

    /// Площадка с мячиком готова, котик рядом, а мячика нет — он выкатывает свой, раз в смену (`_ball_step`).
    pub(super) fn roll_ball(&mut self, keeper: &mut Keeper, post: &Post) {
        let day = self.clock.day;
        let builds = post.town.builds.list.iter().zip(&post.town.stood);
        for (build, &stood) in builds {
            let (Some(item), Some(area)) = (build.ball, stood) else {
                continue;
            };
            let is_rolled = keeper
                .balls
                .iter()
                .any(|(name, last)| *name == build.name && *last == day);
            let mut shelf = post.charter.library.iter();
            let shelf = shelf.position(|name| *name == build.name);
            let is_later = shelf.is_some_and(|number| number >= keeper.library.begun);
            let is_built = keeper.library.is_busy && keeper.thing(post) == build.name;
            if is_rolled || !post.charter.holds(&build.name) || is_later || is_built {
                continue;
            }
            let middle = Cell {
                x: area.x + area.w / 2,
                y: area.y + area.h / 2,
            };
            let at = center((middle.x, middle.y));
            let reach = f64::from(area.w / 2 + NEAR) * TILE;
            let has_player = self
                .cats()
                .any(|cat| !cat.is_dead() && cat.position.distance_to(at) <= reach);
            let own = self.own_stock(keeper, post.cell);
            if !has_player
                || self.on_paper
                || self.has_ball_near(at, reach)
                || count_of(&own, item) == 0
            {
                continue;
            }
            let Some(spot) = self.ball_spot(area, middle) else {
                continue;
            };
            if let Some(chest) = self.keeper_chest(post.cell) {
                self.buildings[chest].take_out(Stack::new(item, 1));
            }
            self.settle_debts(keeper, post);
            keeper.balls.retain(|(name, _)| *name != build.name);
            keeper.balls.push((build.name.clone(), day));
            let at = center((spot.x, spot.y));
            self.roll_ball_out(at, Vec2::new(0.0, LOB), item);
            self.hear_from(at, Sound::Boing, -10.0, 1.4);
            return;
        }
    }

    /// Лежит ли рядом мячик, на поле или вещью на земле.
    fn has_ball_near(&self, at: Vec2, reach: f64) -> bool {
        let is_ball = |item: Item| matches!(item, Item::BALL | Item::BASKETBALL);
        let lying = self.drops.list.iter();
        let kept = self.loot.iter().map(|loot| &loot.drop);
        let mut lying = lying.chain(kept).filter(|drop| is_ball(drop.stack.item));
        let mut balls = self.balls.list.iter();
        balls.any(|ball| ball.position.distance_to(at) < reach)
            || lying.any(|drop| drop.position.distance_to(at) <= reach)
    }

    /// Пустая клетка на полу, ближняя к середине площадки (`_ball_spot`).
    fn ball_spot(&self, area: Area, middle: Cell) -> Option<Cell> {
        let is_air = |x, y| self.cells.tile(x, y) == Tile::AIR.0;
        let fits = |cell: &Cell| {
            is_air(cell.x, cell.y)
                && is_air(cell.x, cell.y - 1)
                && self.building_at(*cell).is_none()
                && self.cells.solid(self.cells.tile(cell.x, cell.y + 1))
        };
        let columns = (0..area.w).flat_map(|far| [middle.x + far, middle.x - far]);
        let columns = columns.filter(|x| (area.x..area.x + area.w).contains(x));
        let mut cells = columns.flat_map(|x| {
            let rows = (area.y + 1..=area.y + area.h).rev();
            rows.map(move |y| Cell { x, y })
        });
        cells.find(fits)
    }

    // ------------------------------------------------------------------ НА ВЫРОСТ

    /// Всё в порядке, и с прошлой постройки прошло довольно смен: он берётся за следующую. `true` — взялся
    /// (`_library_step`).
    pub(super) fn open_library(&mut self, keeper: &mut Keeper, post: &Post) -> bool {
        let day = self.clock.day;
        if keeper.library.is_busy {
            // Поломок нет: стройка закончена.
            keeper.library.is_busy = false;
            keeper.library.day = day;
            let name = keeper.thing(post);
            self.note("lib", name, 1);
            keeper.finish_alone(name, self.on_paper);
            let helpers = keeper.name_helpers();
            if !helpers.is_empty() && !name.is_empty() && keeper.plaques.len() < PLAQUES {
                keeper.plaques.push((name.into(), helpers));
            }
            return false;
        }
        let Library {
            begun, day: last, ..
        } = keeper.library;
        // Без гостей смены не идут, и ждать следующей незачем.
        let is_alone = self.on_paper;
        if begun >= post.charter.library.len() || self.is_rested(keeper) {
            return false;
        } else if last <= 0 && !is_alone {
            // Его первый день в этом мире.
            keeper.library.day = day;
            return false;
        } else if day < last + post.charter.library_days && !is_alone {
            return false;
        }
        keeper.library.begun = begun + 1;
        keeper.library.is_busy = true;
        keeper.scan = 0.5;
        self.print = None;
        self.keeper_says(keeper, post, Case::New);
        true
    }

    // ------------------------------------------------------------------ СВОИ ПОСТРОЙКИ

    /// Клетки своей постройки: вся площадка — воздух, рисунок стоит на её полу посередине, а яма под ней засыпана
    /// (`KeeperHead.cells`).
    pub(super) fn own_cells(&self, own: &Own) -> Vec<(Cell, Want)> {
        let air = cells_of(own.area).map(|cell| (cell, Want::Tile(Tile::AIR)));
        let mut cells: Vec<(Cell, Want)> = air.collect();
        cells.extend(own.dots().filter_map(|(cell, sign)| {
            let tile = self.catalog.names().tile(own.block(sign)?)?;
            let is_inside = own.area.contains(cell.x, cell.y);
            (tile != Tile::AIR && is_inside).then_some((cell, Want::Tile(tile)))
        }));
        for &(x, depth) in &own.fill {
            let floor = own.area.y + own.area.h;
            let pit = (floor..floor + depth).map(|y| Cell { x, y });
            cells.extend(pit.map(|cell| (cell, Want::Tile(Tile::DIRT))));
        }
        cells
    }

    /// Постройка, в которой всё на месте, готова (`_work_done`).
    pub(super) fn finish_works(&mut self, keeper: &mut Keeper) {
        for i in 0..keeper.works.len() {
            let own = &keeper.works[i];
            let tiles = || self.own_tiles(own).into_iter();
            if !own.is_busy || !tiles().all(|(cell, tile)| self.is_in_place(cell, tile)) {
                continue;
            }
            let name = own.name.clone();
            let ends = Idea::Ends(name.clone(), own.size());
            keeper.head.news.push(ends);
            keeper.works[i].is_busy = false;
            (keeper.rest, keeper.stall) = (0.0, 0.0);
            let shown = self.shown_work(&name);
            self.note("own", &shown, 1);
            keeper.finish_alone(&shown, self.on_paper);
            let helpers = keeper.name_helpers();
            if !helpers.is_empty() {
                keeper.works[i].helpers = helpers;
            }
        }
    }

    /// Достроить нечем и добыть негде: через две минуты он оставляет постройку такой, какая вышла (`_head_stalled`).
    pub(super) fn trim_works(&mut self, keeper: &mut Keeper) {
        if !keeper.is_inventing() {
            keeper.stall = 0.0;
            return;
        }
        keeper.stall += SCAN;
        if keeper.stall < STALLS {
            return;
        }
        (keeper.stall, keeper.rest) = (0.0, 0.0);
        for i in 0..keeper.works.len() {
            if !keeper.works[i].is_busy {
                continue;
            }
            let own = &keeper.works[i];
            let stands: Vec<bool> = own
                .dots()
                .map(|(cell, sign)| {
                    let tile = own
                        .block(sign)
                        .and_then(|key| self.catalog.names().tile(key));
                    tile.is_some_and(|tile| self.cells.tile(cell.x, cell.y) == tile.0)
                })
                .collect();
            let name = own.name.clone();
            let mut stands_now = stands.iter().copied();
            let own = &mut keeper.works[i];
            for row in &mut own.rows {
                let kept = row.chars().map(|sign| match stands_now.next() {
                    Some(true) => sign,
                    _ => '.',
                });
                *row = kept.collect();
            }
            own.is_busy = false;
            let trims = Idea::Trims(name.clone(), own.size());
            keeper.head.news.push(trims);
            if stands.contains(&true) {
                let shown = self.shown_work(&name);
                self.note("own", &shown, 1);
                keeper.finish_alone(&shown, self.on_paper);
            }
        }
        self.print = None;
    }

    /// Название своей постройки придумала модель, а прочтут его дети. Поэтому с ним — как со своим текстом игрока: только
    /// там, где он разрешён, и только если такое имя пускает фильтр (`shown_name`). Названия заготовок известны заранее.
    fn shown_work(&self, name: &str) -> String {
        if is_template(name) {
            return name.into();
        }
        let name = tidy(name, NAME);
        let is_letter =
            |sign: char| matches!(sign, 'А'..='я' | 'Ё' | 'ё') || sign.is_ascii_alphabetic();
        let is_plain = |sign| is_letter(sign) || sign.is_ascii_digit() || matches!(sign, ' ' | '-');
        let letters = name.chars().filter(|&sign| is_letter(sign)).count();
        let is_fit = letters > 1 && name.chars().all(is_plain) && is_name(&name);
        if is_fit && self.chat_mode() == Mode::Text {
            name
        } else {
            String::new()
        }
    }
}

impl Own {
    /// Знаки рисунка и клетки под ними.
    fn dots(&self) -> impl Iterator<Item = (Cell, char)> + '_ {
        let wide = self.rows.iter().map(|row| row.chars().count()).max();
        let wide = wide.unwrap_or(0) as i32;
        let left = self.area.x + (self.area.w - wide) / 2;
        let top = self.area.y + self.area.h - self.rows.len() as i32;
        let rows = self.rows.iter().zip(top..);
        rows.flat_map(move |(row, y)| {
            row.chars()
                .zip(left..)
                .map(move |(sign, x)| (Cell { x, y }, sign))
        })
    }

    /// Какой блок стоит за этим знаком. Точка — воздух.
    fn block(&self, sign: char) -> Option<&str> {
        let mut legend = self.legend.iter().filter(|_| sign != '.');
        let known = legend.find(|(known, _)| known.chars().eq([sign]));
        known.map(|(_, key)| key.as_str())
    }
}

impl Keeper {
    /// Кто помогал блоками, пока он строил: больше всех — первым, не больше трёх. Счёт следующей стройки начинается заново
    /// (`_plaque_names`).
    fn name_helpers(&mut self) -> Vec<String> {
        let mut helpers = take(&mut self.build_help);
        helpers.retain(|&(_, count)| count > 0);
        helpers.sort_by(|(one, a), (other, b)| b.cmp(a).then_with(|| one.cmp(other)));
        helpers.truncate(NAMED);
        helpers.into_iter().map(|(nick, _)| nick).collect()
    }
}
