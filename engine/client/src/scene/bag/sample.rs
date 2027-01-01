//! Окно со списком вещей: что возить тележке и что делать мастеру. Образец выбирают в нём, без вещи
//! в лапе. Открывает его клавиша E у тележки и у верстака, а у ящика заказа список встаёт поверх
//! его окна (scripts/ui/sample_panel.gd).
use super::{
    draw::{CELL, DIM, EDGE, GOOD, HELD, PAPER, TEXT, TITLE, WARN},
    press,
    steer::nearest,
    Area, Scene, SWIPE,
};
use crate::{
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    catalog::{Item, Machine},
    sound::{Cue, Sound},
    world::{
        work::{Bench, Job, Orders, Workplace},
        Command, GameWorld, STEP,
    },
    worldgen::Cell,
};

/// Котик отошёл от места дальше стольких точек — окно закрывается само.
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
    /// Букв в строке и где начинается рассказ о месте.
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
    /// Где стоит тележка, верстак или ящик заказа.
    cell: Cell,
    /// Строка ящика, для которой выбирают вещь. `None` — выбирают образец.
    row: Option<usize>,
    choices: Vec<Item>,
    /// Первый видимый ряд.
    first: usize,
    /// Ответ на выбор и сколько секунд ему ещё висеть.
    told: (String, f64),
    /// Палец на списке: где его прижали и на сколько рядов он уже пролистал.
    drag: Option<(i32, i32)>,
}

impl Sample {
    /// Стоит ли список поверх окна ящика заказа.
    pub(super) fn is_over_box(&self) -> bool {
        self.row.is_some()
    }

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

    /// Из чего выбирают у постройки `i`.
    fn offers(&self, world: &GameWorld, i: usize) -> Vec<Item> {
        match self.row {
            Some(row) => world.order_choices(i, row),
            None => world.sample_choices(i),
        }
    }

    /// Что выбрано сейчас.
    fn now(&self, world: &GameWorld, i: usize) -> Item {
        match (world.workplace(i).map(|place| &place.job), self.row) {
            (Some(Job::Box(orders)), Some(row)) => {
                orders.rows[row].map_or(Item::NONE, |order| order.item)
            }
            (Some(Job::Cart(cart)), None) => cart.only,
            (Some(Job::Bench(bench)), None) => bench.sample,
            _ => Item::NONE,
        }
    }

    /// Выбранное словами.
    fn words(&self, world: &GameWorld, i: usize) -> String {
        let name = |item: Item| world.catalog.item_name(item).to_lowercase();
        let item = self.now(world, i);
        match world.workplace(i).map(|place| &place.job) {
            Some(Job::Box(orders)) => match self.row.and_then(|row| orders.rows[row]) {
                Some(order) => {
                    let (name, count) = (name(item), order.count);
                    format!("В ячейке: {name} × {count}. Выбери другую вещь или убери заказ.")
                }
                None => format!(
                    "Ячейка пуста: выбери вещь - закажется {}, число поменяешь «-» и «+».",
                    Orders::USUAL
                ),
            },
            Some(Job::Bench(_)) if item == Item::NONE => {
                "Образца нет: мастер ждёт. Выбери, что ему делать.".into()
            }
            Some(Job::Bench(bench)) if bench.queue.len() > 1 => {
                let queue: Vec<String> = bench.queue.iter().map(|&item| name(item)).collect();
                format!("Очередь: {}. Сейчас: {}.", queue.join(", "), name(item))
            }
            Some(Job::Bench(_)) => {
                format!("Сейчас: {} - из: {}", name(item), world.needs_words(item))
            }
            _ if item == Item::NONE => "Сейчас тележка возит всё подряд.".into(),
            _ => format!("Сейчас тележка возит только: {}.", name(item)),
        }
    }
}

/// Заголовок окна и как в нём зовётся пустой выбор.
fn titles(kind: Machine) -> [&'static str; 2] {
    match kind {
        Machine::Bench => ["Верстак - что делать мастеру", "без образца"],
        Machine::OrderBox => ["Ящик заказа - что держать", "убрать заказ"],
        _ => ["Тележка - что возить", "всё подряд"],
    }
}

/// Который образец по счёту возьмёт мастер. У одного образца номера нет.
fn rank(bench: Option<&Bench>, item: Item) -> Option<usize> {
    let queue = bench.map_or(&[][..], |bench| &bench.queue);
    let place = queue.iter().position(|&other| other == item);
    place.filter(|_| queue.len() > 1).map(|place| place + 1)
}

impl Scene {
    fn sheet(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Открыть список образцов для тележки или верстака в этой клетке. Клавиша E гладила работника —
    /// окно гладит тоже.
    pub(in crate::scene) fn open_sample(&mut self, cell: Cell) {
        let Some(i) = self.world.building_at(cell) else {
            return;
        };
        self.end_touch();
        self.ask(Command::Greet(cell));
        self.chirp(1.2);
        self.offer(i, None);
    }

    /// Открыть список вещей для строки заказа поверх окна ящика.
    pub(super) fn open_order(&mut self, row: usize) {
        if let Some(i) = self.opened_box() {
            self.chirp_at(-16., 1.1);
            self.offer(i, Some(row));
        }
    }

    /// Показать список так, чтобы выбранное было на экране.
    fn offer(&mut self, i: usize, row: Option<usize>) {
        let mut sample = Sample {
            cell: self.world.buildings[i].cell,
            row,
            choices: Vec::new(),
            first: 0,
            told: (String::new(), 0.),
            drag: None,
        };
        sample.choices = sample.offers(&self.world, i);
        let now = sample.now(&self.world, i);
        let place = sample.choices.iter().position(|&item| item == now);
        let sheet = self.sheet();
        let row = (place.unwrap_or(0) / COLUMNS) as i32;
        sample.scroll(sheet, row + 1 - sheet.rows as i32);
        self.sample = Some(sample);
    }

    /// Щелчок окна.
    pub(in crate::scene) fn chirp(&mut self, pitch: f64) {
        self.chirp_at(-12., pitch);
    }

    pub(super) fn chirp_at(&mut self, volume: f32, pitch: f64) {
        self.cues.push(Cue {
            sound: Sound::Pickup,
            at: None,
            volume,
            pitch: pitch.into(),
        });
    }

    /// Прошёл шаг мира. Место сняли, котик от него ушёл или закрылось окно ящика — закрывается и
    /// список.
    pub(in crate::scene) fn step_sample(&mut self) {
        let (sheet, world) = (self.sheet(), &self.world);
        let Some(sample) = &mut self.sample else {
            return;
        };
        sample.told.1 -= STEP;
        let Cell { x, y } = sample.cell;
        let near = center((x, y)).distance_to(world.hero.position) <= REACH;
        let lives = |i: &usize| {
            let lives = |place: &Workplace| match place.job {
                Job::Box(_) => world.opened() == Some(*i),
                Job::Cart(_) | Job::Bench(_) => near && place.is_ours(self.world.uid),
                _ => false,
            };
            world.workplace(*i).is_some_and(lives)
        };
        match world.building_at(sample.cell).filter(lives) {
            // Сундуки и рюкзак меняются, и выбор вместе с ними.
            Some(i) => {
                sample.choices = sample.offers(world, i);
                sample.scroll(sheet, 0);
            }
            None => self.sample = None,
        }
    }

    pub(super) fn sample_under(&self) -> Option<press::Button> {
        let seen = self.sample.as_ref()?.seen(self.sheet());
        press::button_at(self.cursor(), seen)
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
        if let Some(row) = sample.row {
            // Выбрали — список закрылся, а отвечает уже окно ящика.
            self.sample = None;
            self.set_order(row, item);
            return;
        }
        let place = sample.cell;
        self.ask(Command::ChooseSample { place, item });
        self.chirp(1.25);
    }

    /// Место ответило, что теперь возит или мастерит.
    pub(in crate::scene) fn tell_sample(&mut self, said: String) {
        if let Some(sample) = &mut self.sample {
            sample.told = (said, TOLD);
        }
        self.touched = true;
        self.cues.append(&mut self.world.ear.cues);
    }

    pub(super) fn draw_sample(&self, canvas: &mut Canvas, sample: &Sample) {
        let (world, sheet) = (&self.world, self.sheet());
        let (big, phone) = (sheet.big, self.phone);
        let Some(i) = world.building_at(sample.cell) else {
            return;
        };
        let [title, nothing] = titles(world.buildings[i].kind);
        let bench = world.bench(i);
        let Area(x, y, wide, tall) = sheet.frame;
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        canvas.say((x + 8, y + 10), big, sheet.close.0 - x - 16, title, TITLE);
        let Area(left, top, side, deep) = sheet.close;
        let hot = self.is_hot() && sheet.close.holds(self.cursor());
        crate::title::control(canvas, (left, top, side, deep), hot);
        canvas.say_in(sheet.close, big, if phone { "Закрыть" } else { "×" }, TEXT);
        let line = |canvas: &mut Canvas, down: i32, words: &str, most: usize, color| {
            let place = (
                sheet.letters as i32 * text::PITCH * big,
                most as i32 * (7 * big + 4),
            );
            let (size, rows) = text::settle(&self.tell(words), big, place);
            canvas.rows((x + 8, y + down), size, &rows, color);
        };
        let status = if sample.is_over_box() {
            world.orders_line(i)
        } else {
            world.place_status(i)
        };
        line(canvas, sheet.story, &status, LINES.0, DIM);
        let now = sample.now(world, i);
        for (item, area) in sample.seen(sheet) {
            let name = match item {
                Item::NONE => self.lang.shown(nothing).into_owned(),
                item => {
                    let name = world.catalog.item_name(item).to_lowercase();
                    self.lang.shown(&name).into_owned()
                }
            };
            let place = Place {
                name,
                is_now: item == now,
                rank: rank(bench, item),
            };
            self.draw_choice(canvas, item, area, &place);
        }
        let (told, left) = &sample.told;
        let list = sheet.rows as i32 * sheet.next.1;
        let foot = sheet.first.1 + list + 4 - y;
        if *left > 0. {
            line(canvas, foot, told, LINES.1, WARN);
        } else {
            line(canvas, foot, &sample.words(world, i), LINES.1, TEXT);
        }
        if hot && self.window.steered {
            canvas.steered(sheet.close);
        }
        if !phone {
            let click = match bench {
                Some(_) => "в очередь или из неё",
                None => "выбрать",
            };
            let words = self.tell(&match self.device {
                Device::Gamepad => format!("Крестовина - листать. A - {click}. B - закрыть"),
                _ => format!("ЛКМ - {click}. Колесо - листать. E - закрыть"),
            });
            canvas.say((x + 8, y + tall - 13), 1, wide - 16, &words, DIM);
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

    fn draw_choice(&self, canvas: &mut Canvas, item: Item, area: Area, place: &Place) {
        let Area(x, y, wide, tall) = area;
        let big = self.sheet().big;
        let icon = SIZE * big;
        let hot = self.is_hot() && area.holds(self.cursor());
        let paper = crate::title::shade(hot, false);
        let edge = match place.rank {
            _ if place.is_now => HELD,
            Some(_) => blend(paper, HELD, 140),
            None if hot => crate::title::MINT,
            None => EDGE,
        };
        crate::title::panel(canvas, (x, y, wide, tall), edge, paper);
        let (left, top) = (x + 3, y + (tall - icon) / 2);
        if item != Item::NONE {
            self.draw_icon(canvas, item, (left, top), icon);
        } else {
            // Перечёркнутая рамка: выбрать ничего.
            let (pad, side) = (2 * big, icon - 4 * big);
            canvas.border(left + pad, top + pad, side, side, DIM);
            for step in (big..side - big).step_by(big as usize) {
                let (u, v) = (left + pad + side - big - step, top + pad + step);
                canvas.rect(u, v, big, big, DIM);
            }
        }
        if let Some(rank) = place.rank {
            // Номер в очереди — в углу значка.
            canvas.rect(x + 1, y + 1, 5 * big + 2, 7 * big + 2, HELD);
            canvas.label(x + 2, y + 2, big, &rank.to_string(), PAPER);
        }
        let left = x + icon + 6;
        let room = x + wide - left - 2;
        // Длинное название — мелкими буквами.
        let size = if text::width(&place.name, big) > room {
            1
        } else {
            big
        };
        let fits = (room / text::width("О", size)) as usize;
        let name = text::cut(&place.name, fits);
        let color = if place.is_now { GOOD } else { TEXT };
        canvas.label(left, y + (tall - 7 * size) / 2, size, &name, color);
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }
}

/// Клетка списка: как зовётся вещь, выбрана ли она и который она образец в очереди.
struct Place {
    name: String,
    is_now: bool,
    rank: Option<usize>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::tests::{
        live,
        proof::{proofread, Proof},
        terrace,
    };
    use mur_glitch_core::inventory::Stack;

    const PLACE: Cell = Cell { x: 102, y: 13 };

    /// Котик у этой постройки. Он уже видел всё подряд, а в рюкзаке у него вещи с самыми длинными названиями.
    fn worker(kind: Machine) -> Scene {
        let mut scene = terrace();
        scene.world.build(kind, PLACE).unwrap();
        let mut things = Item::collection().to_vec();
        for &thing in &things {
            scene.world.bag.seen.insert(thing);
        }
        things.sort_by_key(|&thing| {
            std::cmp::Reverse(scene.world.catalog.item_name(thing).chars().count())
        });
        for (slot, thing) in scene.world.bag.slots.iter_mut().zip(things) {
            *slot = Stack::new(thing, 1);
        }
        live(&mut scene, 0.2);
        scene
    }

    /// Списки образцов — на языке игрока, и самые длинные названия тоже.
    #[test]
    fn the_lists_of_samples_speak_every_language() {
        for (window, kind) in [("cart", Machine::Cart), ("bench", Machine::Bench)] {
            proofread(
                Proof::new(window),
                || worker(kind),
                |scene, look| {
                    scene.open_sample(PLACE);
                    look(scene, "open");
                    let last = scene.sample.as_ref().unwrap().choices.len() - 1;
                    for (step, number) in [1, last, last / 2].into_iter().enumerate() {
                        let item = scene.sample.as_ref().unwrap().choices[number];
                        scene.pick_sample(item);
                        look(scene, &format!("pick{step}"));
                        scene.sample.as_mut().unwrap().told.1 = 0.;
                        look(scene, &format!("told{step}"));
                        scene.scroll_sample(99);
                        look(scene, &format!("last{step}"));
                        scene.scroll_sample(-5);
                    }
                    let nothing = scene.sample.as_ref().unwrap().choices[0];
                    scene.pick_sample(nothing);
                    look(scene, "nothing");
                },
            );
        }
    }
}
