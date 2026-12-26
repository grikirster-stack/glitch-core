//! Окно «что возить»: образец груза выбирают из списка, без вещи в лапе. Открывает его клавиша E у
//! тележки (scripts/ui/sample_panel.gd).
use super::{
    draw::{CELL, DIM, EDGE, GOOD, HELD, PAPER, TEXT, TITLE, WARN},
    steer::nearest,
    Area, Scene, SWIPE,
};
use crate::{
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text::{self, wrap},
};
use mur_glitch_core::{
    art::SIZE,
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

const COLUMNS: usize = 3;
/// Сколько строк влезет над списком и под ним.
const LINES: (usize, usize) = (3, 2);

/// Раскладка окна в обычном кадре. В широком оно стоит посередине, как рюкзак.
struct Sheet {
    /// Во сколько раз крупнее буквы и значки.
    big: i32,
    frame: Area,
    close: Area,
    /// Первая клетка списка, шаг вбок и вниз, сколько рядов видно.
    first: Area,
    next: (i32, i32),
    rows: usize,
    /// Букв в строке и где начинается рассказ о тележке.
    letters: usize,
    story: i32,
}

/// Окно на весь экран телефона.
static THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    first: Area(8, 96, 204, 36),
    next: (208, 39),
    rows: 5,
    letters: 51,
    story: 40,
};

/// Окно под мышь.
static DESK: Sheet = Sheet {
    big: 1,
    frame: Area(130, 48, 380, 264),
    close: Area(487, 54, 15, 15),
    first: Area(138, 108, 119, 21),
    next: (122, 23),
    rows: 7,
    letters: 60,
    story: 24,
};

impl Sheet {
    /// Место вещи: столбец и ряд от первого видимого.
    fn place(&self, column: usize, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.first;
        let (right, down) = self.next;
        Area(x + column as i32 * right, y + row as i32 * down, wide, tall)
    }
}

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

impl Sample {
    fn rows(&self) -> usize {
        self.choices.len().div_ceil(COLUMNS)
    }

    fn scroll(&mut self, sheet: &Sheet, rows: i32) {
        let last = self.rows().saturating_sub(sheet.rows);
        self.first = self.first.saturating_add_signed(rows as isize).min(last);
    }

    /// Вещи на экране и где они.
    fn seen<'a>(&'a self, sheet: &'a Sheet) -> impl Iterator<Item = (Item, Area)> + 'a {
        let seen = self.choices.iter().skip(self.first * COLUMNS);
        let seen = seen.take(sheet.rows * COLUMNS).enumerate();
        seen.map(|(i, &item)| (item, sheet.place(i % COLUMNS, i / COLUMNS)))
    }

    fn item(&self, sheet: &Sheet, at: (i32, i32)) -> Option<Item> {
        let mut seen = self.seen(sheet);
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
    fn sheet(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Открыть список для тележки в этой клетке. Клавиша E гладила работника — окно гладит тоже.
    pub(in crate::scene) fn open_sample(&mut self, cell: Cell) {
        let Some(i) = self.world.building_at(cell) else {
            return;
        };
        self.end_touch();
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
        let sheet = self.sheet();
        let row = (row.unwrap_or(0) / COLUMNS) as i32;
        sample.scroll(sheet, row + 1 - sheet.rows as i32);
        self.sample = Some(sample);
    }

    /// Щелчок окна.
    pub(super) fn chirp(&mut self, pitch: f64) {
        self.cues.push(Cue {
            sound: Sound::Pickup,
            at: None,
            volume: -12.,
            pitch: pitch.into(),
        });
    }

    /// Прошёл шаг мира. Тележку сняли или котик от неё ушёл — окно закрывается само.
    pub(in crate::scene) fn step_sample(&mut self) {
        let sheet = self.sheet();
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
                sample.scroll(sheet, 0);
            }
            None => self.sample = None,
        }
    }

    pub(super) fn press_sample(&mut self) {
        let (sheet, at) = (self.sheet(), self.cursor());
        let Some(sample) = &mut self.sample else {
            return;
        };
        if sheet.close.holds(at) {
            self.sample = None;
        } else if self.device == Device::Touch {
            // Палец мог начать листать: вещь выберем, когда его отпустят.
            sample.drag = Some((at.1, 0));
        } else if let Some(item) = sample.item(sheet, at) {
            self.pick_sample(item);
        }
    }

    pub(super) fn slide_sample(&mut self) {
        let (sheet, at) = (self.sheet(), self.cursor());
        let Some(sample) = &mut self.sample else {
            return;
        };
        if let Some((start, turned)) = &mut sample.drag {
            let rows = (*start - at.1) / sheet.next.1;
            let more = rows - std::mem::replace(turned, rows);
            sample.scroll(sheet, more);
        }
    }

    pub(super) fn release_sample(&mut self) {
        let (sheet, at) = (self.sheet(), self.cursor());
        let Some(sample) = &mut self.sample else {
            return;
        };
        let tapped = sample.drag.take();
        let tapped = tapped.filter(|&(start, turned)| turned == 0 && (start - at.1).abs() < SWIPE);
        if let Some(item) = tapped.and_then(|_| sample.item(sheet, at)) {
            self.pick_sample(item);
        }
    }

    pub(super) fn scroll_sample(&mut self, rows: i32) {
        let sheet = self.sheet();
        if let Some(sample) = &mut self.sample {
            sample.scroll(sheet, rows);
        }
    }

    /// Рамка на шаг: по рядам и столбцам, за край видимого список листается сам.
    pub(super) fn steer_sample(&mut self, way: (i32, i32)) {
        let (sheet, at) = (self.sheet(), self.cursor());
        let Some(sample) = &mut self.sample else {
            return;
        };
        let list: Vec<Area> = sample.seen(sheet).map(|(_, area)| area).collect();
        let mut places = list.iter().chain([&sheet.close]);
        let now = places.find(|area| area.holds(at));
        let Some(&from) = now.filter(|_| self.window.steered) else {
            if let Some(&first) = list.first() {
                self.point_to(first);
            }
            return;
        };
        let near = |places: &[Area]| {
            let places = places.iter().map(|&area| ((), area));
            nearest(from, way, places).map(|(_, area)| area)
        };
        if let Some(next) = near(&list) {
            self.point_to(next);
            return;
        }
        let before = sample.first;
        sample.scroll(sheet, way.1);
        if sample.first == before {
            if let Some(close) = near(&[sheet.close]) {
                self.point_to(close);
            }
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
        let (world, sheet) = (&self.world, self.sheet());
        let (big, phone) = (sheet.big, self.phone);
        let Area(x, y, wide, tall) = sheet.frame;
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        canvas.label(x + 8, y + 10, big, "Тележка - что возить", TITLE);
        let Area(left, top, side, deep) = sheet.close;
        let hot = self.is_hot() && sheet.close.holds(self.cursor());
        canvas.rect(left, top, side, deep, if hot { 0x244257 } else { 0x1c2e3d });
        canvas.border(left, top, side, deep, EDGE);
        canvas.centred(sheet.close, big, if phone { "Закрыть" } else { "×" }, TEXT);
        let Some(i) = world.building_at(sample.cell) else {
            return;
        };
        let line = |canvas: &mut Canvas, down: i32, words: &str, most: usize, color| {
            let mut rows = wrap(words, sheet.letters);
            if rows.len() > most {
                rows.truncate(most);
                rows[most - 1] += "…";
            }
            for (row, words) in (0..).zip(rows) {
                canvas.label(x + 8, y + down + row * (7 * big + 4), big, &words, color);
            }
        };
        let status = world.place_status(i);
        line(canvas, sheet.story, &status, LINES.0, DIM);
        let now = world.workplace(i).map_or(Item::NONE, chosen);
        for (item, area) in sample.seen(sheet) {
            self.draw_choice(canvas, item, area, item == now);
        }
        let (told, left) = &sample.told;
        let list = sheet.rows as i32 * sheet.next.1;
        let foot = sheet.first.1 + list + 4 - y;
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
        if hot && self.window.steered {
            canvas.steered(sheet.close);
        }
        if !phone {
            let words = match self.device {
                Device::Gamepad => "Крестовина - листать. A - выбрать. B - закрыть".into(),
                _ => (self.labels()).line("ЛКМ - выбрать. Колесо - листать. E - закрыть"),
            };
            canvas.label(x + 8, y + tall - 13, 1, &words, DIM);
        }
        let rows = sample.rows();
        if rows > sheet.rows {
            // Полоска прокрутки у края окна.
            let tall = list - 2;
            let part = |n: usize| tall * n as i32 / rows as i32;
            let left = x + wide - 5;
            canvas.rect(left, sheet.first.1, 2, tall, CELL);
            let top = sheet.first.1 + part(sample.first);
            canvas.rect(left, top, 2, part(sheet.rows).max(4), DIM);
        }
    }

    fn draw_choice(&self, canvas: &mut Canvas, item: Item, area: Area, now: bool) {
        let Area(x, y, wide, tall) = area;
        let big = self.sheet().big;
        let icon = SIZE * big;
        let hot = self.is_hot() && area.holds(self.cursor());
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
                let at = (x + 3, y + (tall - icon) / 2);
                self.draw_icon(canvas, item, at, icon);
                self.world.catalog.item_name(item).to_lowercase()
            }
        };
        let left = x + icon + 6;
        let room = x + wide - left - 2;
        // Длинное название — мелкими буквами.
        let size = if text::width(&name, big) > room {
            1
        } else {
            big
        };
        let fits = (room / text::width("О", size)) as usize;
        let name: String = name.chars().take(fits).collect();
        let color = if now { GOOD } else { TEXT };
        canvas.label(left, y + (tall - 7 * size) / 2, size, &name, color);
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }
}
