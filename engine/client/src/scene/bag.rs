//! Окно рюкзака, сундука и рецептов. Где что лежит, решает [`Scene::spots`]: по ней окно и
//! рисуют, и нажимают. Что из нажатия выходит — `engine/src/world/bag.rs`, как окно выглядит —
//! в `bag/draw.rs`.
mod draw;

pub(super) use draw::{BIG, TALL};

use super::{Scene, FRAME};
use crate::{text, PHONE};
use mur_glitch_core::{
    canvas::Rect,
    catalog::{ItemSet, Section},
    craft::{Book, Line},
    world::{Chest, GameWorld, Notice, Slot, STEP},
    worldgen::Cell,
};

/// Сколько секунд держится ответ окна и вспышка строки.
const TOLD: f64 = 4.5;
const FLASH: f64 = 0.7;
/// Палец уехал дальше — он листает список, а не выбирает строку.
const SWIPE: i32 = 9;

/// Прямоугольник кадра: левый верхний угол, ширина и высота.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Area(pub i32, pub i32, pub i32, pub i32);

impl Area {
    pub fn holds(self, (u, v): (i32, i32)) -> bool {
        let Self(x, y, wide, tall) = self;
        (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
    }

    fn rect(self) -> Rect {
        let [x, y, wide, tall] = [self.0, self.1, self.2, self.3].map(|n| n as f32);
        Rect::new(x, y, wide, tall)
    }
}

/// Сетка ячеек.
struct Grid {
    corner: (i32, i32),
    step: i32,
    columns: usize,
}

impl Grid {
    fn area(&self, column: usize, row: usize) -> Area {
        let (x, y) = self.corner;
        let at = |place: usize| place as i32 * self.step;
        Area(x + at(column), y + at(row), self.step - 2, self.step - 2)
    }
}

/// Раскладка окна.
struct Plan {
    frame: Area,
    bag: Grid,
    chest: Grid,
    take: Area,
    put: Area,
    lock: Area,
    send: Area,
    sort: Area,
    close: Area,
    /// Кнопки, которые пальцу заменяют Shift и наведение.
    shift: Area,
    look: Area,
    /// Первый значок раздела.
    section: Area,
    /// Первая строка списка, шаг строк и сколько их видно.
    line: Area,
    step: i32,
    lines: usize,
}

const PLAN: Plan = if PHONE {
    Plan {
        frame: Area(0, 0, FRAME.0, FRAME.1),
        bag: Grid {
            corner: (8, 54),
            step: 37,
            columns: 6,
        },
        chest: Grid {
            corner: (240, 54),
            step: 37,
            columns: 6,
        },
        take: Area(470, 54, 162, 34),
        put: Area(470, 91, 162, 34),
        lock: Area(470, 128, 162, 34),
        send: Area(470, 165, 162, 34),
        sort: Area(8, 280, 220, 32),
        close: Area(542, 4, 90, 34),
        shift: Area(312, 4, 128, 34),
        look: Area(446, 4, 90, 34),
        section: Area(240, 44, 40, 34),
        line: Area(240, 84, 392, 34),
        step: 37,
        lines: 6,
    }
} else {
    Plan {
        frame: Area(54, 8, 532, 344),
        bag: Grid {
            corner: (62, 169),
            step: 22,
            columns: 10,
        },
        chest: Grid {
            corner: (62, 44),
            step: 23,
            columns: 8,
        },
        take: Area(62, 116, 90, 15),
        put: Area(154, 116, 90, 15),
        lock: Area(62, 134, 90, 15),
        send: Area(154, 134, 90, 15),
        sort: Area(62, 265, 218, 15),
        close: Area(563, 14, 15, 15),
        shift: Area(0, 0, 0, 0),
        look: Area(0, 0, 0, 0),
        section: Area(292, 56, 24, 20),
        line: Area(292, 80, 286, 21),
        step: 23,
        lines: 10,
    }
};
/// Быстрый ряд на ПК стоит чуть отдельно.
const GAP: i32 = 3;

impl Plan {
    fn bag(&self, hotbar: usize, i: usize) -> Area {
        let columns = self.bag.columns;
        let past = i.checked_sub(hotbar).filter(|_| !PHONE);
        let (row, gap) = past.map_or((i / columns, 0), |past| (1 + past / columns, GAP));
        let Area(x, y, wide, tall) = self.bag.area(past.unwrap_or(i) % columns, row);
        Area(x, y + gap, wide, tall)
    }

    fn chest(&self, i: usize) -> Area {
        self.chest
            .area(i % self.chest.columns, i / self.chest.columns)
    }

    fn line(&self, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.line;
        Area(x, y + row as i32 * self.step, wide, tall)
    }

    fn section(&self, number: usize) -> Area {
        let Area(x, y, wide, tall) = self.section;
        Area(x + number as i32 * (wide + 2), y, wide, tall)
    }
}

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Spot {
    Cell(Slot),
    /// Строка списка, считая от первой видимой.
    Line(usize),
    Section(Option<Section>),
    Take,
    Put,
    Lock,
    /// Груз котолёта уезжает на склад прямо из этого сундука.
    Send,
    Sort,
    Shift,
    Look,
    Close,
    /// Мимо окна: стопку из лапы бросают. Пальцу для этого есть кнопка.
    Outside,
}

/// Что сделает касание ячейки. У мыши для этого есть Shift и наведение.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
enum Finger {
    #[default]
    Take,
    Move,
    Look,
}

#[derive(Default)]
pub(super) struct Window {
    pub open: bool,
    book: Book,
    /// Раздел и прокрутку окно помнит, пока мир открыт.
    section: Option<Section>,
    first: usize,
    /// Строка внизу, её цвет и сколько секунд ей ещё висеть.
    told: (String, u32, f64),
    /// Строка списка, которую нажали: вышло ли и сколько ей ещё гореть.
    flash: Option<(Line, bool, f64)>,
    finger: Finger,
    /// Про что рассказывает «Осмотр».
    shown: Option<Spot>,
    /// Палец на списке: где его прижали и на сколько строк он уже пролистал.
    drag: Option<(i32, i32)>,
    /// Кнопка «Груз на склад» появилась. Она остаётся до закрытия сундука, чтобы под второй
    /// щелчок не попало другое.
    sends: bool,
}

impl Window {
    fn listed(&self, world: &GameWorld) -> Vec<Line> {
        self.book.listed(&world.catalog, self.section)
    }
}

impl Scene {
    pub fn has_window(&self) -> bool {
        self.window.open || self.board.is_some()
    }

    /// Открыть рюкзак, а с клеткой — и сундук в ней.
    pub(super) fn open_window(&mut self, chest: Option<Cell>) {
        self.world.open_bag(chest);
        let Window { section, first, .. } = std::mem::take(&mut self.window);
        self.window = Window {
            open: true,
            book: self.world.book(),
            section,
            first,
            ..Window::default()
        };
        self.scroll_window(0);
    }

    pub fn close_window(&mut self) {
        self.board = None;
        if std::mem::take(&mut self.window.open) {
            self.world.close_bag();
        }
    }

    /// Всё, что можно нажать, и где оно.
    fn spots(&self) -> Vec<(Spot, Area)> {
        let (world, window) = (&self.world, &self.window);
        let bag = &world.bag;
        let mut spots: Vec<_> = (0..bag.slots.len())
            .map(|i| (Spot::Cell(Slot::Bag(i)), PLAN.bag(bag.hotbar(), i)))
            .collect();
        spots.push((Spot::Close, PLAN.close));
        if PHONE {
            spots.push((Spot::Look, PLAN.look));
        }
        if world.opened().is_some() {
            let cells = (0..Chest::SIZE).map(|i| (Spot::Cell(Slot::Chest(i)), PLAN.chest(i)));
            spots.extend(cells);
            spots.extend([(Spot::Take, PLAN.take), (Spot::Put, PLAN.put)]);
            if world.can_lock() {
                spots.push((Spot::Lock, PLAN.lock));
            }
            if window.sends {
                spots.push((Spot::Send, PLAN.send));
            }
            if PHONE {
                // Списку рядом с сундуком места нет.
                spots.push((Spot::Shift, PLAN.shift));
                return spots;
            }
        } else if !world.is_workshop() && !world.homes().is_empty() {
            spots.push((Spot::Sort, PLAN.sort));
        }
        let sections = window.book.sections(&world.catalog).into_iter().enumerate();
        spots.extend(sections.map(|(i, (section, _))| (Spot::Section(section), PLAN.section(i))));
        let shown = PLAN.lines.min(window.listed(world).len());
        spots.extend((0..shown).map(|row| (Spot::Line(row), PLAN.line(row))));
        spots
    }

    fn spot(&self, at: (i32, i32)) -> Option<Spot> {
        if !PLAN.frame.holds(at) {
            return Some(Spot::Outside);
        }
        let mut spots = self.spots().into_iter();
        spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot)
    }

    /// Строка списка, которая сейчас стоит в этом ряду окна.
    fn line(&self, row: usize) -> Option<Line> {
        let listed = self.window.listed(&self.world);
        listed.get(self.window.first + row).copied()
    }

    /// Нажали мышью или пальцем. `quick` — с Shift.
    pub fn press_window(&mut self, at: (i32, i32), second: bool, quick: bool) {
        if self.board.is_some() {
            return self.press_board(at);
        }
        self.pointer = at;
        self.window.shown = None;
        match self.spot(at) {
            Some(Spot::Close) => self.close_window(),
            Some(Spot::Send) => {
                let words = self.send_cargo();
                let words = words.unwrap_or_else(|| "Всё нужное складу отсюда уже уехало.".into());
                self.window.told = (words, draw::HEAD, TOLD);
            }
            // Палец мог начать листать: строку нажмём, когда его отпустят.
            Some(Spot::Line(_)) if PHONE => self.window.drag = Some((at.1, 0)),
            Some(Spot::Section(section)) => {
                (self.window.section, self.window.first) = (section, 0);
            }
            Some(Spot::Look) if self.world.hand.is_empty() => self.point(Finger::Look),
            Some(Spot::Shift) => self.point(Finger::Move),
            spot => self.act(|scene| scene.press_spot(spot, second, quick)),
        }
    }

    /// Палец выбрал, что сделает его следующее касание, или передумал.
    fn point(&mut self, finger: Finger) {
        let same = self.window.finger == finger;
        self.window.finger = if same { Finger::Take } else { finger };
    }

    fn press_spot(&mut self, spot: Option<Spot>, second: bool, quick: bool) -> Option<Notice> {
        let world = &mut self.world;
        match spot? {
            Spot::Cell(slot) => {
                let finger = std::mem::take(&mut self.window.finger);
                let quick = quick || finger == Finger::Move;
                if finger == Finger::Look {
                    self.window.shown = spot;
                    None
                } else if quick && !second && world.hand.is_empty() {
                    world.quick(slot)
                } else {
                    world.click(slot, second)
                }
            }
            Spot::Line(row) => {
                if std::mem::take(&mut self.window.finger) == Finger::Look {
                    self.window.shown = spot;
                    return None;
                }
                let line = self.line(row)?;
                let notice = self.world.craft(line)?;
                let done = !matches!(notice, Notice::Lack(_));
                self.window.flash = Some((line, done, FLASH));
                Some(notice)
            }
            Spot::Take => world.empty_chest(),
            Spot::Put => world.fill_chest(),
            Spot::Lock => world.switch_lock(),
            Spot::Sort => Some(world.sort_bag()),
            Spot::Look | Spot::Outside => world.throw_hand(if second { 1 } else { u32::MAX }),
            Spot::Section(_) | Spot::Shift | Spot::Send | Spot::Close => None,
        }
    }

    /// Сделать что-то с вещами и показать, что окно на это ответило.
    fn act(&mut self, deed: impl FnOnce(&mut Self) -> Option<Notice>) {
        let (bag, hand) = (self.world.bag.clone(), self.world.hand);
        let notice = deed(self);
        let world = &self.world;
        let locked = matches!(notice, Some(Notice::Lock(_)));
        self.touched |= locked || world.hand != hand || world.bag != bag;
        if let Some(notice) = notice {
            self.cues.extend(notice.cue());
            let mut words = notice.words(world);
            if let Notice::Lack(recipe) = notice {
                // Как добыть первое недостающее, договариваем, если строка влезет в окно.
                let [_, full] = world.lack_words(recipe);
                if !full.is_empty() && text::width(&full, 1) <= PLAN.frame.2 - 16 {
                    words = full;
                }
            }
            self.window.told = (words, draw::tone(notice), TOLD);
        }
        self.discover(bag.seen);
    }

    /// Дописать в список и назвать рецепты, которые открыли вещи не из `seen`.
    pub(super) fn discover(&mut self, seen: ItemSet) {
        let world = &self.world;
        let known = world.known();
        if known.seen == seen || world.is_workshop() {
            return;
        }
        if self.window.open {
            self.window.book.refresh(&world.catalog, &known);
        }
        let fresh = known.seen.iter().filter(|&item| !seen.contains(item));
        let opened = fresh.flat_map(|item| world.catalog.opened_by(item, &known));
        let opened: Vec<_> = opened.collect();
        if let Some(&first) = opened.first() {
            let item = world.catalog.recipes()[first].out;
            let mut words = format!("Теперь можно сделать: {}", world.catalog.item_name(item));
            if opened.len() > 1 {
                words += &format!(" (+{})", opened.len() - 1);
            }
            self.announce(words);
        }
    }

    /// Мышь или палец едут, не отрываясь.
    pub fn slide_window(&mut self, at: (i32, i32)) {
        self.pointer = at;
        if let Some((start, turned)) = &mut self.window.drag {
            let rows = (*start - at.1) / PLAN.step;
            let more = rows - std::mem::replace(turned, rows);
            self.scroll_window(more);
        }
    }

    /// Палец отпустили. Если он не листал список, это нажатие на строку.
    pub fn release_window(&mut self) {
        let Some((start, turned)) = self.window.drag.take() else {
            return;
        };
        if turned == 0 && (start - self.pointer.1).abs() < SWIPE {
            let spot = self.spot(self.pointer);
            self.act(|scene| scene.press_spot(spot, false, false));
        }
    }

    pub(super) fn scroll_window(&mut self, rows: i32) {
        let last = self.window.listed(&self.world).len();
        let last = last.saturating_sub(PLAN.lines);
        self.window.first = self
            .window
            .first
            .saturating_add_signed(rows as isize)
            .min(last);
    }

    /// Клавиша Q: бросить стопку из лапы, а с пустой — одну вещь из-под курсора.
    pub(super) fn throw_from_window(&mut self) {
        if self.board.is_some() {
            return;
        }
        let spot = self.spot(self.pointer);
        self.act(|scene| match spot {
            _ if !scene.world.hand.is_empty() => scene.world.throw_hand(u32::MAX),
            Some(Spot::Cell(slot)) => scene.world.throw_from(slot, 1),
            _ => None,
        });
    }

    /// Лежит ли в открытом сундуке то, чего ждёт склад.
    fn cargo_ready_to_go(&self) -> bool {
        let opened = self.world.opened().filter(|_| self.window.open);
        opened.is_some_and(|i| !self.world.packed_words(Some(i)).is_empty())
    }

    /// Прошёл шаг мира: строки и вспышки гаснут.
    pub(super) fn step_window(&mut self) {
        let sends = self.cargo_ready_to_go();
        let window = &mut self.window;
        window.sends |= sends;
        window.told.2 -= STEP;
        if let Some((_, _, left)) = &mut window.flash {
            *left -= STEP;
        }
        window.flash = window.flash.filter(|&(_, _, left)| left > 0.);
    }
}
