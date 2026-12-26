//! Окно «что возить»: образец груза выбирают из списка, без вещи в лапе. Открывает его клавиша E у
//! тележки (scripts/ui/sample_panel.gd).
use super::{
    draw::{BIG, CELL, DIM, EDGE, GOOD, HELD, ICON, PAPER, TALL, TEXT, TITLE, WARN},
    Area, Scene, FRAME, SWIPE,
};
use crate::{
    render::{blend, Canvas},
    text::{self, wrap},
    PHONE,
};
use mur_glitch_core::{
    body::center,
    catalog::Item,
    sound::{Cue, Sound},
    world::{
        work::{Job, Workplace},
        STEP,
    },
    worldgen::Cell,
};

/// Котик отошёл от тележки дальше стольких точек — окно закрывается само.
const REACH: f64 = 100.;
/// Сколько секунд держится ответ на выбор.
const TOLD: f64 = 6.;

const WINDOW: Area = if PHONE {
    Area(0, 0, FRAME.0, FRAME.1)
} else {
    Area(130, 48, 380, 264)
};
const CLOSE: Area = if PHONE {
    Area(542, 4, 90, 34)
} else {
    Area(487, 54, 15, 15)
};
/// Первая клетка списка, шаг вбок и вниз. Столбцов и рядов на экране — столько.
const FIRST: Area = if PHONE {
    Area(8, 96, 204, 36)
} else {
    Area(138, 108, 119, 21)
};
const NEXT: (i32, i32) = if PHONE { (208, 39) } else { (122, 23) };
const COLUMNS: usize = 3;
const ROWS: usize = if PHONE { 5 } else { 7 };
/// Букв в строке окна и сколько строк влезет над списком и под ним.
const LETTERS: usize = if PHONE { 51 } else { 60 };
const LINES: (usize, usize) = (3, 2);

pub(in crate::scene) struct Sample {
    /// Где стоит тележка.
    cell: Cell,
    choices: Vec<Item>,
    /// Первый видимый ряд.
    first: usize,
    /// Ответ на выбор и сколько секунд ему ещё висеть.
    told: (String, f64),
    /// Палец на списке: где его прижали и на сколько рядов он уже пролистал.
    drag: Option<(i32, i32)>,
}

/// Место вещи в окне: столбец и ряд от первого видимого.
fn place(column: usize, row: usize) -> Area {
    let Area(x, y, wide, tall) = FIRST;
    Area(
        x + column as i32 * NEXT.0,
        y + row as i32 * NEXT.1,
        wide,
        tall,
    )
}

impl Sample {
    fn rows(&self) -> usize {
        self.choices.len().div_ceil(COLUMNS)
    }

    fn scroll(&mut self, rows: i32) {
        let last = self.rows().saturating_sub(ROWS);
        self.first = self.first.saturating_add_signed(rows as isize).min(last);
    }

    /// Вещи на экране и где они.
    fn seen(&self) -> impl Iterator<Item = (Item, Area)> + '_ {
        let seen = self.choices.iter().skip(self.first * COLUMNS);
        let seen = seen.take(ROWS * COLUMNS).enumerate();
        seen.map(|(i, &item)| (item, place(i % COLUMNS, i / COLUMNS)))
    }

    fn item(&self, at: (i32, i32)) -> Option<Item> {
        let mut seen = self.seen();
        seen.find(|(_, area)| area.holds(at)).map(|(item, _)| item)
    }
}

/// Что тележка возит теперь.
fn chosen(place: &Workplace) -> Item {
    match place.job {
        Job::Cart(cart) => cart.only,
        _ => Item::NONE,
    }
}

impl Scene {
    /// Открыть список для тележки в этой клетке. Клавиша E гладила работника — окно гладит тоже.
    pub(in crate::scene) fn open_sample(&mut self, cell: Cell) {
        let Some(i) = self.world.building_at(cell) else {
            return;
        };
        self.world.greet(i);
        self.cues.append(&mut self.world.ear.cues);
        self.chirp(1.2);
        let choices = self.world.sample_choices(i);
        let now = self.world.workplace(i).map_or(Item::NONE, chosen);
        let mut sample = Sample {
            cell,
            choices,
            first: 0,
            told: (String::new(), 0.),
            drag: None,
        };
        let row = sample.choices.iter().position(|&item| item == now);
        sample.scroll((row.unwrap_or(0) / COLUMNS) as i32 + 1 - ROWS as i32);
        self.sample = Some(sample);
    }

    /// Щелчок окна.
    fn chirp(&mut self, pitch: f64) {
        self.cues.push(Cue {
            sound: Sound::Pickup,
            at: None,
            volume: -12.,
            pitch: pitch.into(),
        });
    }

    /// Прошёл шаг мира. Тележку сняли или котик от неё ушёл — окно закрывается само.
    pub(in crate::scene) fn step_sample(&mut self) {
        let Some(sample) = &mut self.sample else {
            return;
        };
        sample.told.1 -= STEP;
        let Cell { x, y } = sample.cell;
        let away = center((x, y)).distance_to(self.world.hero.position);
        let i = self.world.building_at(sample.cell);
        let place = i.and_then(|i| self.world.workplace(i));
        let ours = place.is_some_and(|place| matches!(place.job, Job::Cart(_)) && place.is_ours());
        match i.filter(|_| ours && away <= REACH) {
            // Сундук за тележкой и рюкзак меняются.
            Some(i) => {
                sample.choices = self.world.sample_choices(i);
                sample.scroll(0);
            }
            None => self.sample = None,
        }
    }

    pub(super) fn press_sample(&mut self, at: (i32, i32)) {
        let Some(sample) = &mut self.sample else {
            return;
        };
        if CLOSE.holds(at) {
            self.sample = None;
        } else if PHONE {
            // Палец мог начать листать: вещь выберем, когда его отпустят.
            sample.drag = Some((at.1, 0));
        } else if let Some(item) = sample.item(at) {
            self.pick_sample(item);
        }
    }

    pub(super) fn slide_sample(&mut self, at: (i32, i32)) {
        let Some(sample) = &mut self.sample else {
            return;
        };
        if let Some((start, turned)) = &mut sample.drag {
            let rows = (*start - at.1) / NEXT.1;
            let more = rows - std::mem::replace(turned, rows);
            sample.scroll(more);
        }
    }

    pub(super) fn release_sample(&mut self) {
        let Some(sample) = &mut self.sample else {
            return;
        };
        let tapped = sample.drag.take();
        let tapped =
            tapped.filter(|&(start, turned)| turned == 0 && (start - self.pointer.1).abs() < SWIPE);
        if let Some(item) = tapped.and_then(|_| sample.item(self.pointer)) {
            self.pick_sample(item);
        }
    }

    pub(super) fn scroll_sample(&mut self, rows: i32) {
        if let Some(sample) = &mut self.sample {
            sample.scroll(rows);
        }
    }

    fn pick_sample(&mut self, item: Item) {
        let Some(sample) = &mut self.sample else {
            return;
        };
        if let Some(i) = self.world.building_at(sample.cell) {
            sample.told = (self.world.choose_sample(i, item), TOLD);
            self.touched = true;
        }
        self.cues.append(&mut self.world.ear.cues);
        self.chirp(1.25);
    }

    pub(super) fn draw_sample(&self, canvas: &mut Canvas, sample: &Sample) {
        let world = &self.world;
        let Area(x, y, wide, tall) = WINDOW;
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        canvas.label(x + 8, y + 10, BIG, "Тележка - что возить", TITLE);
        let Area(left, top, side, deep) = CLOSE;
        let hot = !PHONE && CLOSE.holds(self.pointer);
        canvas.rect(left, top, side, deep, if hot { 0x244257 } else { 0x1c2e3d });
        canvas.border(left, top, side, deep, EDGE);
        canvas.centred(CLOSE, if PHONE { "Закрыть" } else { "×" }, TEXT);
        let Some(i) = world.building_at(sample.cell) else {
            return;
        };
        let line = |canvas: &mut Canvas, down: i32, words: &str, most: usize, color| {
            let mut rows = wrap(words, LETTERS);
            if rows.len() > most {
                rows.truncate(most);
                rows[most - 1] += "…";
            }
            for (row, words) in (0..).zip(rows) {
                canvas.label(x + 8, y + down + row * (TALL + 4), BIG, &words, color);
            }
        };
        let status = world.place_status(i);
        line(canvas, if PHONE { 40 } else { 24 }, &status, LINES.0, DIM);
        let now = world.workplace(i).map_or(Item::NONE, chosen);
        for (item, area) in sample.seen() {
            self.draw_choice(canvas, item, area, item == now);
        }
        let (told, left) = &sample.told;
        let foot = FIRST.1 + ROWS as i32 * NEXT.1 + 4 - y;
        if *left > 0. {
            line(canvas, foot, told, LINES.1, WARN);
        } else {
            let words = match now {
                Item::NONE => "Сейчас тележка возит всё подряд.".to_owned(),
                item => {
                    let name = world.catalog.item_name(item).to_lowercase();
                    format!("Сейчас тележка возит только: {name}.")
                }
            };
            line(canvas, foot, &words, LINES.1, TEXT);
        }
        if !PHONE {
            let keys = "ЛКМ - выбрать. Колесо - листать. E - закрыть";
            canvas.label(x + 8, y + tall - 13, 1, keys, DIM);
        }
        let rows = sample.rows();
        if rows > ROWS {
            // Полоска прокрутки у края окна.
            let tall = ROWS as i32 * NEXT.1 - 2;
            let part = |n: usize| tall * n as i32 / rows as i32;
            let left = x + wide - 5;
            canvas.rect(left, FIRST.1, 2, tall, CELL);
            let top = FIRST.1 + part(sample.first);
            canvas.rect(left, top, 2, part(ROWS).max(4), DIM);
        }
    }

    fn draw_choice(&self, canvas: &mut Canvas, item: Item, area: Area, now: bool) {
        let Area(x, y, wide, tall) = area;
        let hot = !PHONE && area.holds(self.pointer);
        let paper = blend(CELL, 0xffffff, if hot { 24 } else { 0 });
        canvas.rect(x, y, wide, tall, paper);
        let edge = if now {
            HELD
        } else {
            blend(paper, 0xffffff, 46)
        };
        canvas.border(x, y, wide, tall, edge);
        let name = match item {
            Item::NONE => "всё подряд".to_owned(),
            item => {
                let at = (x + 3, y + (tall - ICON) / 2);
                self.draw_icon(canvas, item, at, ICON);
                self.world.catalog.item_name(item).to_lowercase()
            }
        };
        let left = x + ICON + 6;
        let room = x + wide - left - 2;
        // Длинное название — мелкими буквами.
        let size = if text::width(&name, BIG) > room {
            1
        } else {
            BIG
        };
        let fits = (room / text::width("О", size)) as usize;
        let name: String = name.chars().take(fits).collect();
        let color = if now { GOOD } else { TEXT };
        canvas.label(left, y + (tall - 7 * size) / 2, size, &name, color);
    }
}
