//! Полка «Находки»: все вещи игры сеткой и карточка той, на которую показали. Что котик держал
//! в лапах, стоит своим значком, остальное — силуэтом. Вещь, на которую есть чертёж, тоже открыта:
//! чертёж её и назвал. Что в карточке — engine/src/world/finds.rs.
use super::{
    Journal, Leaf, Line, CELL, DIM, DONE, EDGE, FACT, FRAME, GOLD, HEAD, LOCKED, STEP, TEXT,
};
use crate::{
    render::{blend, Canvas},
    scene::{bag::Area, Scene},
    text, title,
};
use mur_glitch_core::{
    art::SIZE,
    catalog::{balance::BLUEPRINT_ORDER, Item},
    terrain::Lands,
    world::{FindLine, FindTone, GameWorld},
};

/// Клетка вещи, которой котик ещё не видел, и её силуэт.
const DARK: u32 = 0x12151c;
const SHADE: u32 = 0x2b313d;
/// Рамка вещи, которая известна только по чертежу.
const PLAN: u32 = 0x4a86ad;
/// Поле вокруг значка в карточке.
const PAD: i32 = 4;

/// С чего открыть полку: вещь в лапе, а нет её там — первая из найденных.
pub(super) fn first(world: &GameWorld) -> usize {
    let held = world.bag.selected_stack().item;
    let seen = &world.bag.seen;
    let mut all = Item::collection().iter();
    let place = all.clone().position(|&item| item == held);
    let place = place.or_else(|| all.position(|&item| seen.contains(item)));
    place.unwrap_or(0)
}

impl Scene {
    /// Знает ли котик, что это: держал в лапах или прочёл чертёж.
    fn knows(&self, item: Item) -> bool {
        self.world.bag.seen.contains(item) || self.world.team.blueprints.contains(item)
    }

    /// Видимые клетки: номер вещи и место.
    pub(super) fn find_cells(&self, journal: &Journal) -> Vec<(usize, Area)> {
        let plan = self.shelves();
        let columns = plan.cells.columns;
        let shown = (0..plan.rows * columns).map(|i| (journal.top * columns + i, i));
        let count = Item::collection().len();
        let shown = shown.take_while(|(item, _)| *item < count);
        let cells = shown.map(|(item, i)| (item, plan.cells.area(i % columns, i / columns)));
        cells.collect()
    }

    /// Дальше этого ряда сетка не листается.
    fn last_top(&self) -> usize {
        let plan = self.shelves();
        let rows = Item::collection().len().div_ceil(plan.cells.columns);
        rows.saturating_sub(plan.rows)
    }

    /// Где в окне сетка.
    pub(super) fn find_grid(&self) -> Area {
        let plan = self.shelves();
        let ((x, y), step) = (plan.cells.corner, plan.cells.step);
        Area(
            x,
            y,
            plan.cells.columns as i32 * step,
            plan.rows as i32 * step,
        )
    }

    pub(super) fn scroll_finds(&mut self, rows: i32) {
        let last = self.last_top();
        if let Some(journal) = &mut self.journal {
            journal.top = journal.top.saturating_add_signed(rows as isize).min(last);
        }
    }

    /// Показать карточку этой вещи. Её клетка видна.
    pub(super) fn choose_find(&mut self, item: usize) {
        let plan = self.shelves();
        let row = item / plan.cells.columns;
        let last = self.last_top();
        if let Some(journal) = &mut self.journal {
            journal.top = journal
                .top
                .clamp((row + 1).saturating_sub(plan.rows), row)
                .min(last);
            (journal.row, journal.first) = (Some(item), 0);
        }
    }

    /// Рамка на шаг по сетке, за её краем сетка листается. `false` — дальше уже не сетка.
    pub(super) fn step_finds(&mut self, item: usize, (right, down): (i32, i32)) -> bool {
        let columns = self.shelves().cells.columns as i32;
        let (count, item) = (Item::collection().len() as i32, item as i32);
        let mut next = item + right + down * columns;
        if down > 0 && next >= count && item / columns < (count - 1) / columns {
            // Последний ряд короче остальных.
            next = count - 1;
        }
        let same_row = right == 0 || next.div_euclid(columns) == item / columns;
        if !same_row || !(0..count).contains(&next) {
            return false;
        }
        self.choose_find(next as usize);
        self.point_to_find();
        true
    }

    /// Поставить рамку на выбранную вещь.
    pub(super) fn point_to_find(&mut self) {
        let Some(journal) = &self.journal else {
            return;
        };
        let cells = self.find_cells(journal);
        let chosen = cells
            .into_iter()
            .find(|(item, _)| Some(*item) == journal.row);
        if let Some((_, area)) = chosen {
            self.point_to(area);
        }
    }

    /// Карточка вещи, всё, кроме имени: оно стоит над ней и не листается.
    pub(super) fn lay_find(&self, leaf: &mut Leaf, item: usize) {
        let item = Item::collection()[item];
        for line in self.world.find_card(item, self.knows(item), self.solved) {
            match line {
                FindLine::Words(tone, words) => {
                    let ink = match tone {
                        FindTone::About => TEXT,
                        FindTone::Hidden => DIM,
                        FindTone::Head => HEAD,
                        FindTone::Step => STEP,
                        FindTone::Fact => FACT,
                        FindTone::Done => DONE,
                    };
                    if tone == FindTone::Head {
                        leaf.gap();
                    }
                    leaf.say(&words, ink);
                }
                // Значки выше строки: под ними ещё одна пустая.
                FindLine::Things(things) => {
                    leaf.lines.push(Line {
                        things,
                        ..Line::default()
                    });
                    leaf.gap();
                }
                FindLine::Birds(lands) => {
                    leaf.lines.push(Line {
                        birds: Some(lands),
                        ..Line::default()
                    });
                    leaf.gap();
                }
            }
        }
    }

    /// Сколько находок и чертежей уже есть.
    pub(super) fn count_finds(&self) -> [String; 2] {
        let (seen, plans) = (&self.world.bag.seen, &self.world.team.blueprints);
        let all = Item::collection();
        let found = all.iter().filter(|&&item| seen.contains(item)).count();
        let known = BLUEPRINT_ORDER.iter().filter(|&&item| plans.contains(item));
        let words = [
            format!("Найдено {found} из {}", all.len()),
            format!("чертежей {} из {}", known.count(), BLUEPRINT_ORDER.len()),
        ];
        words.map(|words| self.lang.shown(&words).into_owned())
    }

    pub(super) fn draw_finds(&self, canvas: &mut Canvas, journal: &Journal) {
        let (plan, mouse) = (self.shelves(), self.cursor());
        for (i, area) in self.find_cells(journal) {
            let item = Item::collection()[i];
            let Area(x, y, wide, tall) = area;
            let is_open = self.knows(item);
            let hot = self.is_hot() && area.holds(mouse);
            let tile = (x, y, wide, tall);
            let fill = if is_open {
                title::shade(hot, false)
            } else {
                DARK
            };
            if journal.row == Some(i) {
                title::panel(canvas, (x - 1, y - 1, wide + 2, tall + 2), GOLD, GOLD);
                title::panel(canvas, tile, GOLD, fill);
            } else if !is_open {
                let edge = if hot { FRAME } else { blend(DARK, FRAME, 40) };
                title::panel(canvas, tile, edge, fill);
            } else if !hot && !self.world.bag.seen.contains(item) {
                title::panel(canvas, tile, PLAN, fill);
            } else {
                title::control(canvas, tile, hot);
            }
            let icon = SIZE * plan.big;
            let at = (x + (wide - icon) / 2, y + (tall - icon) / 2);
            self.draw_thing(canvas, item, at, icon, (!is_open).then_some(SHADE));
        }
        let Area(x, y, wide, tall) = self.find_grid();
        let last = self.last_top();
        if last > 0 {
            let rows = last + plan.rows;
            let part = |row: usize| tall * row as i32 / rows as i32;
            canvas.rect(x + wide, y, 2, tall, CELL);
            canvas.rect(x + wide, y + part(journal.top), 2, part(plan.rows), DIM);
        }
        if self.phone {
            // Шапки у окна телефона нет, счёт стоит под сеткой.
            let [found, _] = self.count_finds();
            canvas.label(x, y + tall + 6, plan.big, &found, DIM);
        }
        if let Some(item) = journal.row {
            self.draw_find_name(canvas, Item::collection()[item]);
        }
    }

    /// Вещи в ряд: собранные — своими значками, остальные — силуэтом.
    pub(super) fn draw_things(
        &self,
        canvas: &mut Canvas,
        (x, y): (i32, i32),
        things: &[(Item, bool)],
    ) {
        let icon = SIZE * self.shelves().big;
        for (i, &(item, is_got)) in (0..).zip(things) {
            let left = x + i * (icon + 4);
            canvas.rect(
                left,
                y,
                icon + 2,
                icon + 2,
                if is_got { CELL } else { DARK },
            );
            let shade = (!is_got).then_some(SHADE);
            self.draw_thing(canvas, item, (left + 1, y + 1), icon, shade);
        }
    }

    /// Птицы всех краёв в ряд.
    pub(super) fn draw_find_birds(&self, canvas: &mut Canvas, at: (i32, i32), lands: Lands) {
        let zoom = self.shelves().big;
        let cell = (SIZE * zoom + 2, zoom);
        self.draw_album(canvas, at, cell, lands, [CELL, DARK, SHADE]);
    }

    /// Высота значка и имени над карточкой.
    pub(super) fn find_head(&self) -> i32 {
        self.shelves().icon + 2 * PAD
    }

    fn draw_find_name(&self, canvas: &mut Canvas, item: Item) {
        let (plan, side) = (self.shelves(), self.find_head());
        let Area(x, y, wide, _) = plan.card;
        let is_open = self.knows(item);
        canvas.rect(x, y, side, side, if is_open { CELL } else { DARK });
        canvas.border(x, y, side, side, EDGE);
        let at = (x + PAD, y + PAD);
        self.draw_thing(canvas, item, at, plan.icon, (!is_open).then_some(SHADE));
        let left = x + side + 2 * PAD;
        for (row, (words, ink)) in (0..).zip(self.find_name(item, x + wide - left)) {
            let top = y + 1 + row * plan.line();
            canvas.label(left, top, plan.big, &words, ink);
        }
    }

    /// Имя вещи по строкам не шире стольких точек, а под ним — как её ставят.
    pub(super) fn find_name(&self, item: Item, wide: i32) -> Vec<(String, u32)> {
        if !self.knows(item) {
            return vec![(LOCKED.into(), GOLD)];
        }
        let letters = text::fit(wide / self.shelves().big + 1);
        let name = self.lang.shown(self.world.catalog.item_name(item));
        let name = text::wrap(&name, letters);
        let place = self.world.place_words(item);
        let place = Some(place).filter(|place| !place.is_empty());
        let place = place.map(|place| text::cut(&self.lang.shown(place), letters));
        let name = name.into_iter().map(|row| (row, GOLD));
        name.chain(place.map(|place| (place, DIM))).collect()
    }
}
