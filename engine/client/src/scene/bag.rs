//! Окно рюкзака, сундука и рецептов. Где что лежит, решает [`Scene::spots`]: по ней окно и
//! рисуют, и нажимают. Что из нажатия выходит — `engine/src/world/bag.rs`, как окно выглядит —
//! в `bag/draw.rs`.
mod board;
mod chat;
mod clockwork;
mod clues;
mod display;
mod draw;
pub(super) mod journal;
mod logbook;
mod neuron;
mod orders;
mod pause;
mod postcard;
mod press;
mod progress;
mod request;
mod sample;
mod schemes;
mod score;
mod sending;
mod signs;
mod station;
mod steer;
mod storybook;
mod telescope;

use super::Scene;
use crate::{
    screen::{Device, STAGE},
    text,
};
use mur_glitch_core::{
    art::SIZE,
    canvas::Rect,
    catalog::{Item, ItemSet, Section},
    craft::{Book, Line},
    world::{Chest, Command, GameWorld, Notice, Reply, Slot, STEP},
    worldgen::Cell,
};

pub(super) use board::Board;
pub(super) use chat::ChatPanel;
pub(super) use clockwork::ClockworkPanel;
pub(super) use clues::Clues;
pub(super) use display::ScreenPanel;
pub(super) use journal::{farm::ASKS, Journal, Shelf};
pub(super) use logbook::Logbook;
pub(super) use neuron::NeuronPanel;
pub(crate) use pause::Wish;
pub(super) use pause::{Pause, Surprise};
pub(super) use postcard::Postcard;
pub(super) use press::Pressed;
pub(super) use sample::Sample;
pub(super) use schemes::{Advisor, Page as SchemePage, SchemeBook};
pub(super) use score::Score;
pub(crate) use sending::{Parcel, Photo, Sending, SEND, WRITES};
pub(super) use station::Station;
pub(super) use storybook::Storybook;
pub(super) use telescope::{Chant, Heard, Lookout, Whom};

/// Сколько секунд держится ответ окна и вспышка строки.
const TOLD: f64 = 4.5;
const FLASH: f64 = 0.7;
/// Столько горит строка, на которую привела карточка «Сейчас».
const FOCUS: f64 = 2.2;
/// Палец уехал дальше — он листает список, а не выбирает строку.
const SWIPE: i32 = 9;

/// Прямоугольник кадра: левый верхний угол, ширина и высота.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Area(i32, i32, i32, i32);

impl Area {
    fn holds(self, (u, v): (i32, i32)) -> bool {
        let Self(x, y, wide, tall) = self;
        (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
    }

    fn rect(self) -> Rect {
        let [x, y, wide, tall] = [self.0, self.1, self.2, self.3].map(|n| n as f32);
        Rect::new(x, y, wide, tall)
    }
}

impl From<Area> for (i32, i32, i32, i32) {
    fn from(Area(x, y, wide, tall): Area) -> Self {
        (x, y, wide, tall)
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

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Plan {
    /// Во сколько раз крупнее буквы и значки: под палец они вдвое больше.
    big: i32,
    frame: Area,
    bag: Grid,
    /// Насколько быстрый ряд отставлен от остальных.
    gap: i32,
    chest: Grid,
    take: Area,
    put: Area,
    lock: Area,
    send: Area,
    mark: Area,
    sort: Area,
    close: Area,
    /// У ящика заказа: первая строка, рассказ о выбранной и кнопки её числа.
    order: Area,
    note: Area,
    less: Area,
    more: Area,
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

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    bag: Grid {
        corner: (8, 54),
        step: 37,
        columns: 6,
    },
    gap: 0,
    chest: Grid {
        corner: (240, 54),
        step: 37,
        columns: 6,
    },
    take: Area(470, 54, 162, 34),
    put: Area(470, 91, 162, 34),
    lock: Area(470, 128, 162, 34),
    send: Area(470, 165, 162, 34),
    mark: Area(470, 202, 162, 34),
    sort: Area(8, 280, 220, 32),
    close: Area(542, 4, 90, 34),
    order: Area(240, 224, 35, 35),
    note: Area(240, 266, 392, 14),
    less: Area(470, 224, 79, 35),
    more: Area(553, 224, 79, 35),
    shift: Area(312, 4, 128, 34),
    look: Area(446, 4, 90, 34),
    section: Area(240, 44, 40, 34),
    line: Area(240, 84, 392, 34),
    step: 37,
    lines: 6,
};

/// Окно под мышь.
static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 8, 532, 344),
    bag: Grid {
        corner: (62, 169),
        step: 22,
        columns: 10,
    },
    gap: 3,
    chest: Grid {
        corner: (62, 44),
        step: 23,
        columns: 8,
    },
    take: Area(62, 114, 90, 14),
    put: Area(154, 114, 90, 14),
    lock: Area(62, 129, 90, 14),
    send: Area(154, 129, 90, 14),
    mark: Area(62, 144, 182, 14),
    sort: Area(62, 265, 218, 15),
    close: Area(563, 14, 15, 15),
    order: Area(62, 135, 21, 21),
    note: Area(157, 135, 90, 21),
    less: Area(249, 135, 15, 21),
    more: Area(265, 135, 15, 21),
    shift: Area(0, 0, 0, 0),
    look: Area(0, 0, 0, 0),
    section: Area(292, 56, 24, 20),
    line: Area(292, 80, 286, 21),
    step: 23,
    lines: 10,
};

impl Plan {
    /// Сторона значка.
    fn icon(&self) -> i32 {
        SIZE * self.big
    }

    /// Высота букв.
    fn tall(&self) -> i32 {
        7 * self.big
    }

    fn bag(&self, hotbar: usize, i: usize) -> Area {
        let columns = self.bag.columns;
        // Без просвета ячейки идут подряд: быстрый ряд телефона — шесть первых.
        let past = i.checked_sub(hotbar).filter(|_| self.gap > 0);
        let (row, gap) = past.map_or((i / columns, 0), |past| (1 + past / columns, self.gap));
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
    /// Сделать этот сундук меткой базы.
    Mark,
    /// Замок со значками: кнопка хозяина, место замка с этим номером и что с ним сделать.
    Signs,
    Sign(usize),
    TrySigns,
    HangSigns,
    KeepSigns,
    Sort,
    /// Строка заказа и кнопки её числа.
    Order(usize),
    /// Один из восьми грузов червя.
    Cargo(usize),
    Less,
    More,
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
    /// Окно водят рамкой: стрелками или крестовиной.
    steered: bool,
    book: Book,
    /// Выбранная строка заказа.
    row: usize,
    /// Груз, который выбрали явно. Иначе выделен груз следующего рейса.
    cargo: Option<usize>,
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
    signs: signs::Picker,
    /// Кнопка «Груз на склад» появилась. Она остаётся до закрытия сундука, чтобы под второй
    /// щелчок не попало другое.
    sends: bool,
    /// Сундук попросили открыть, а мир друга ещё не ответил.
    pub waits: bool,
}

impl Window {
    fn listed(&self, world: &GameWorld) -> Vec<Line> {
        self.book.listed(&world.catalog, self.section)
    }
}

impl Scene {
    pub fn has_window(&self) -> bool {
        let other = self.sample.is_some() || self.board.is_some() || self.clues.is_some();
        let other = other || self.lookout.is_some() || self.chant.is_some();
        let other = other || self.score.is_some() || self.postcard.is_some();
        let other = other || self.storybook.is_some();
        let story = self.station.is_some() || self.logbook.is_some() || self.has_finale();
        self.window.open
            || self.is_naming()
            || other
            || story
            || self.neuron.is_some()
            || self.clockwork.is_some()
            || self.display.is_some()
            || self.is_chatting()
            || self.journal.is_some()
            || self.schemes.is_some()
            || self.is_paused()
    }

    fn plan(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Точка окна под мышью или пальцем.
    fn cursor(&self) -> (i32, i32) {
        let (left, top) = self.shape.stage();
        (self.pointer.0 - left, self.pointer.1 - top)
    }

    /// Касание, которое открыло окно, на этом кончается: иначе сундук открылся бы снова, едва
    /// его закроют.
    pub(super) fn end_touch(&mut self) {
        self.drop_fingers();
        self.tapped = Default::default();
        self.window.steered = false;
    }

    /// Открыть рюкзак, а с клеткой — и сундук в ней. Рецепты, о которых просит карточка «Сейчас»,
    /// встают первыми.
    pub(super) fn open_window(&mut self, chest: Option<Cell>) {
        self.end_touch();
        self.ask(Command::OpenBag(chest));
        let Window { section, first, .. } = std::mem::take(&mut self.window);
        let goals = self.goals();
        let mut book = self.world.book();
        book.lead(&self.world.catalog, &goals);
        self.window = Window {
            open: true,
            book,
            section,
            first,
            waits: chest.is_some() && self.is_visiting(),
            ..Window::default()
        };
        self.lead_list(goals);
        self.scroll_window(0);
        self.show_orders();
    }

    /// Вещи, которые карточка просит сделать: сначала та, что на ней, потом та, ради которой всё.
    /// Заколдованному раньше всех нужен «Расколдунчик».
    pub(super) fn goals(&self) -> Vec<Item> {
        let curse = self.world.hero.shape.curse;
        let mut goals: Vec<_> = curse.map(|_| Item::CURE_CANDY).into_iter().collect();
        if let Some(card) = &self.now.card {
            let bag = &self.world.bag;
            let aim = card.aim.filter(|&aim| bag.count_of(aim) == 0);
            goals.extend(card.make.into_iter().chain(aim));
        }
        goals.dedup();
        goals
    }

    /// Цель сменилась с прошлого раза — список с начала и там, где её рецепт видно. Прежняя —
    /// раздел и прокрутка остаются, какими их выбрал игрок.
    fn lead_list(&mut self, goals: Vec<Item>) {
        if self.now.led == goals {
            return;
        }
        if let Some(&goal) = goals.first() {
            self.window.first = 0;
            self.show_line(goal);
        }
        self.now.led = goals;
    }

    #[cfg(test)]
    pub(super) fn listed(&self) -> Vec<Line> {
        self.window.listed(&self.world)
    }

    /// Строка этой вещи и сколько строк над ней. Если выбран другой раздел, список покажет все.
    fn show_line(&mut self, item: Item) -> Option<(usize, Line)> {
        let place = |window: &Window, world: &GameWorld| {
            let mut listed = window.listed(world).into_iter().enumerate();
            listed.find(|(_, line)| line.output(&world.catalog).0 == item)
        };
        place(&self.window, &self.world).or_else(|| {
            self.window.section = None;
            place(&self.window, &self.world)
        })
    }

    /// Открыть рюкзак на рецепте вещи, и строка вспыхнет. Не хватает того, что тоже делают лапками
    /// и уже есть из чего, — сначала покажем его.
    pub(super) fn open_recipe(&mut self, item: Item) {
        self.open_window(None);
        let lines = self.window.book.listed(&self.world.catalog, None);
        let line = |item| {
            let mut lines = lines.iter().copied();
            lines.find(|line| line.output(&self.world.catalog).0 == item)
        };
        let is_ready = |&item: &Item| {
            let needs = line(item).map(|line| self.needs(line));
            needs.is_some_and(|needs| needs.iter().all(|&(_, need, have)| have >= need))
        };
        let needs = line(item).map_or(Vec::new(), |line| self.needs(line));
        let lacking = needs.into_iter().filter(|&(_, need, have)| have < need);
        let part = lacking.map(|(part, ..)| part).find(is_ready);
        if let Some((place, line)) = self.show_line(part.unwrap_or(item)) {
            self.window.first = place.saturating_sub(1);
            self.window.flash = Some((line, true, FOCUS));
            self.scroll_window(0);
        }
    }

    /// Закрыть верхнее окно: у списка вещей для заказа внизу остаётся окно ящика, у карт и вещей
    /// пульта — его лента, а у страницы паузы — меню.
    pub fn step_back(&mut self) {
        if self.is_paused() {
            return self.turn_back();
        }
        if self.has_opening() {
            return self.close_opening();
        }
        if self.has_finale() {
            return; // Куда дальше, решают кнопками итога.
        }
        if self.fold_answers() || self.fold_clockwork() || self.fold_schemes() {
            return;
        }
        self.heed_talk();
        let list = self.sample.take_if(|sample| sample.is_over_box());
        if list.is_none() {
            self.close_window();
        }
    }

    /// Перед записью пробы стопка под курсором ложится в рюкзак: в файле ей места нет. Обычный мир пишут копией
    /// ([`Scene::shot_to_save`]), и окно остаётся открытым.
    pub fn empty_hand(&mut self) {
        if !self.world.hand.is_empty() {
            self.close_window();
        }
    }

    pub fn close_window(&mut self) {
        (self.sample, self.board, self.clues) = (None, None, None);
        (self.lookout, self.chant) = (None, None);
        (self.station, self.logbook) = (None, None);
        (self.journal, self.schemes) = (None, None);
        (self.score, self.postcard, self.storybook) = (None, None, None);
        (self.neuron, self.clockwork) = (None, None);
        self.display = None;
        self.chat_panel = None;
        if std::mem::take(&mut self.window.open) {
            self.ask(Command::CloseBag);
        }
    }

    /// Всё, что можно нажать, и где оно.
    fn spots(&self) -> Vec<(Spot, Area)> {
        let (world, window, plan) = (&self.world, &self.window, self.plan());
        let bag = &world.bag;
        let mut spots: Vec<_> = (0..bag.slots.len())
            .map(|i| (Spot::Cell(Slot::Bag(i)), plan.bag(bag.hotbar(), i)))
            .collect();
        spots.push((Spot::Close, plan.close));
        if self.phone {
            spots.push((Spot::Look, plan.look));
        }
        if world.opened().is_some() {
            let cells = (0..Chest::SIZE).map(|i| (Spot::Cell(Slot::Chest(i)), plan.chest(i)));
            spots.extend(cells);
            spots.extend([(Spot::Take, plan.take), (Spot::Put, plan.put)]);
            let shows_signs = self.shows_signs();
            if shows_signs {
                spots.extend(self.sign_spots());
            } else if world.can_lock() {
                spots.push((Spot::Lock, plan.lock));
            }
            if self.opened_box().is_some() {
                spots.extend(self.order_spots());
            } else if self.opened_request().is_some() {
                spots.extend(self.request_spots());
            }
            if window.sends && !shows_signs {
                spots.push((Spot::Send, plan.send));
            }
            if world.can_hang_signs() && !shows_signs {
                let (mark, signs) = self.beside_mark(plan.mark);
                spots.extend([(Spot::Mark, mark), (Spot::Signs, signs)]);
            } else if world.marking().is_some() && !shows_signs {
                spots.push((Spot::Mark, plan.mark));
            }
            if self.phone {
                // Списку рядом с сундуком места нет.
                spots.push((Spot::Shift, plan.shift));
                return spots;
            }
        } else if !world.is_workshop() && !world.homes().is_empty() {
            spots.push((Spot::Sort, plan.sort));
        }
        let sections = window.book.sections(&world.catalog).into_iter().enumerate();
        spots.extend(sections.map(|(i, (section, _))| (Spot::Section(section), plan.section(i))));
        let shown = plan.lines.min(window.listed(world).len());
        spots.extend((0..shown).map(|row| (Spot::Line(row), plan.line(row))));
        spots
    }

    /// Что под мышью или пальцем.
    fn spot(&self) -> Option<Spot> {
        let at = self.cursor();
        if !self.plan().frame.holds(at) {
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

    /// Нажали мышью или пальцем. `quick` — с Shift. Ответ — просьба меню паузы.
    pub fn press_window(&mut self, at: (i32, i32), second: bool, quick: bool) -> Option<Wish> {
        self.pointer = at;
        self.light(|scene| scene.push(second, quick))
    }

    fn push(&mut self, second: bool, quick: bool) -> Option<Wish> {
        if self.is_paused() {
            return self.press_pause();
        }
        if self.is_chatting() {
            return self.press_chat();
        }
        if self.has_finale() {
            return self.press_finale();
        }
        if self.station.is_some() {
            self.press_station();
        } else if self.logbook.is_some() {
            self.press_logbook();
        } else if self.sample.is_some() {
            self.press_sample();
        } else if self.neuron.is_some() {
            if !second {
                self.press_neuron();
            }
        } else if self.clockwork.is_some() {
            return self.press_clockwork(second);
        } else if self.display.is_some() {
            if !second {
                self.press_display();
            }
        } else if self.board.is_some() {
            self.press_board();
        } else if self.clues.is_some() {
            self.press_clues();
        } else if self.score.is_some() {
            self.press_score();
        } else if self.postcard.is_some() {
            self.press_postcard();
        } else if self.storybook.is_some() {
            return self.press_storybook();
        } else if self.chant.is_some() {
            if !second {
                self.press_chant();
            }
        } else if self.lookout.is_some() {
            if !second {
                self.press_telescope();
            }
        } else if self.journal.is_some() {
            return self.press_journal();
        } else if self.schemes.is_some() {
            return self.press_schemes();
        } else {
            self.press_bag(self.pointer, second, quick);
        }
        None
    }

    fn press_bag(&mut self, at: (i32, i32), second: bool, quick: bool) {
        self.window.shown = None;
        let touch = self.device == Device::Touch;
        match self.spot() {
            Some(Spot::Close) => self.close_window(),
            Some(Spot::Send) => self.send_cargo(),
            // Палец мог начать листать: строку нажмём, когда его отпустят.
            Some(Spot::Line(_)) if touch => self.window.drag = Some((at.1, 0)),
            Some(Spot::Section(section)) => self.open_section(section),
            Some(Spot::Look) if self.world.hand.is_empty() => self.point(Finger::Look),
            Some(Spot::Shift) => self.point(Finger::Move),
            Some(Spot::Order(row)) => self.press_order(row),
            Some(Spot::Cargo(k)) => self.press_cargo(k),
            Some(spot @ (Spot::Less | Spot::More)) if self.opened_request().is_some() => {
                self.step_keep(spot == Spot::More)
            }
            Some(spot @ (Spot::Less | Spot::More)) => self.step_order(spot == Spot::More),
            Some(
                spot @ (Spot::Signs
                | Spot::Sign(_)
                | Spot::TrySigns
                | Spot::HangSigns
                | Spot::KeepSigns),
            ) => self.press_signs(spot, second),
            Some(spot) => self.press_spot(spot, second, quick),
            None => {}
        }
    }

    fn open_section(&mut self, section: Option<Section>) {
        if std::mem::replace(&mut self.window.section, section) != section {
            self.window.first = 0;
        }
    }

    /// Палец выбрал, что сделает его следующее касание, или передумал.
    fn point(&mut self, finger: Finger) {
        let same = self.window.finger == finger;
        self.window.finger = if same { Finger::Take } else { finger };
    }

    fn press_spot(&mut self, spot: Spot, second: bool, quick: bool) {
        let command = match spot {
            Spot::Cell(slot) => {
                let finger = std::mem::take(&mut self.window.finger);
                let quick = quick || finger == Finger::Move;
                if finger == Finger::Look {
                    self.window.shown = Some(spot);
                    return;
                } else if quick && !second && self.world.hand.is_empty() {
                    Command::Quick(slot)
                } else {
                    Command::Click { slot, second }
                }
            }
            Spot::Line(row) => {
                if std::mem::take(&mut self.window.finger) == Finger::Look {
                    self.window.shown = Some(spot);
                    return;
                }
                let Some(line) = self.line(row) else {
                    return;
                };
                Command::Craft(line)
            }
            Spot::Take => Command::EmptyChest,
            Spot::Put => Command::FillChest,
            Spot::Lock => Command::SwitchLock,
            Spot::Mark => Command::MarkBase,
            Spot::Sort => Command::SortBag,
            Spot::Look | Spot::Outside => Command::ThrowHand(if second { 1 } else { u32::MAX }),
            Spot::Section(_)
            | Spot::Order(_)
            | Spot::Cargo(_)
            | Spot::Less
            | Spot::More
            | Spot::Shift
            | Spot::Send
            | Spot::Signs
            | Spot::Sign(_)
            | Spot::TrySigns
            | Spot::HangSigns
            | Spot::KeepSigns
            | Spot::Close => return,
        };
        self.ask(command);
    }

    /// Рецепт сделан или чего-то не хватило: строка вспыхнет. `None` — он ещё закрыт.
    pub(in crate::scene) fn tell_craft(&mut self, line: Line, notice: Option<Notice>) {
        if let Some(notice) = notice {
            let done = !matches!(notice, Notice::Lack(_));
            self.window.flash = Some((line, done, FLASH));
        }
        self.tell_bag(notice);
    }

    /// Показать, чем рюкзак ответил.
    pub(in crate::scene) fn tell_bag(&mut self, notice: Option<Notice>) {
        let Some(notice) = notice else {
            return;
        };
        if let Notice::Signs(news) = notice {
            self.heed_signs(news);
        }
        let world = &self.world;
        self.touched |= matches!(notice, Notice::Lock(_) | Notice::Marked);
        self.cues.extend(notice.cue());
        let mut words = notice.words(world);
        if let Notice::Lack(recipe) = notice {
            // Как добыть первое недостающее, договариваем, если строка влезет в окно.
            let [_, full] = world.lack_words(recipe);
            if !full.is_empty() && text::width(&full, 1) <= self.plan().frame.2 - 16 {
                words = full;
            }
        }
        self.window.told = (words, draw::tone(notice), TOLD);
    }

    /// Рассказать о вещах не из `seen`: что это и зачем, а потом — какие рецепты они открыли.
    /// Рецепты сразу встают в список.
    pub(super) fn discover(&mut self, seen: ItemSet) {
        let (world, catalog) = (&self.world, &self.world.catalog);
        let known = world.known();
        if known.seen == seen || world.is_workshop() {
            return;
        }
        if self.window.open {
            self.window.book.refresh(catalog, &known);
        }
        // В главе говорит она сама: рассказ о каждой вещи вытеснил бы её слова из ленты.
        if world.is_story() {
            return;
        }
        let fresh = known.seen.iter().filter(|&item| !seen.contains(item));
        let fresh: Vec<Item> = fresh.collect();
        // Шкатулка тут же открывается и говорит сама.
        let new = fresh.iter().filter(|&&item| {
            // LightBud.interact сообщает о первой находке прямо во время сбора.
            // Новые рецепты всё равно нужны.
            let reported = matches!(world.reply, Some(Reply::Plucked(flower))
                if (item == flower.item && flower.found.is_some())
                || (item == Item::FIREWORK && flower.first_rocket));
            item != Item::BLACK_BOX && !reported
        });
        let new = new.flat_map(|&item| {
            let lesson = self.wing_lesson(item);
            lesson.unwrap_or_else(|| vec![catalog.first_line(item)])
        });
        let mut news: Vec<String> = new.filter(|line| !line.is_empty()).collect();
        let opened = fresh
            .iter()
            .flat_map(|&item| catalog.opened_by(item, &known));
        let names = world.unlock_names(opened);
        news.extend(names.map(|names| format!("Теперь можно сделать: {names}")));
        for line in news {
            self.announce(line);
        }
    }

    /// Мышь или палец едут, не отрываясь.
    pub fn slide_window(&mut self, at: (i32, i32)) {
        self.pointer = at;
        self.slip();
        self.slide_display();
        self.slide_sample();
        self.slide_journal();
        self.slide_logbook();
        self.slide_schemes();
        let step = self.plan().step;
        if let Some((start, turned)) = &mut self.window.drag {
            let rows = (*start - at.1) / step;
            let more = rows - std::mem::replace(turned, rows);
            self.scroll_window(more);
        }
    }

    /// Палец отпустили. Если он не листал список, это нажатие на строку. Ответ — просьба окна.
    pub fn release_window(&mut self) -> Option<Wish> {
        self.dim(Self::release)
    }

    fn release(&mut self) -> Option<Wish> {
        self.release_display();
        self.release_sample();
        self.release_journal();
        self.release_logbook();
        let wish = self.release_schemes();
        if let Some((start, turned)) = self.window.drag.take() {
            let spot = self.spot();
            let is_tap = turned == 0 && (start - self.pointer.1).abs() < SWIPE;
            if let Some(spot) = spot.filter(|_| is_tap) {
                self.press_spot(spot, false, false);
            }
        }
        wish
    }

    pub(super) fn scroll_window(&mut self, rows: i32) {
        if self.sample.is_some() {
            self.scroll_sample(rows);
            return;
        }
        if self.journal.is_some() {
            return self.scroll_journal(rows);
        }
        if self.logbook.is_some() {
            return self.scroll_logbook(rows);
        }
        if self.schemes.is_some() {
            return self.scroll_schemes(rows);
        }
        if !self.window.open {
            return;
        }
        let last = self.window.listed(&self.world).len();
        let last = last.saturating_sub(self.plan().lines);
        self.window.first = self
            .window
            .first
            .saturating_add_signed(rows as isize)
            .min(last);
    }

    /// Клавиша Q: бросить стопку из лапы, а с пустой — одну вещь из-под курсора.
    pub(super) fn throw_from_window(&mut self) {
        if !self.window.open || self.sample.is_some() {
            return;
        }
        self.ask(match self.spot() {
            _ if !self.world.hand.is_empty() => Command::ThrowHand(u32::MAX),
            Some(Spot::Cell(slot)) => Command::ThrowFrom(slot, 1),
            _ => return,
        });
    }

    /// Лежит ли в открытом сундуке то, чего ждёт склад.
    fn has_cargo(&self) -> bool {
        let opened = self.world.opened().filter(|_| self.window.open);
        opened.is_some_and(|i| !self.world.packed_words(Some(i)).is_empty())
    }

    /// Прошёл шаг мира: строки и вспышки гаснут.
    pub(super) fn step_window(&mut self) {
        if let Some(journal) = &mut self.journal {
            journal.step(STEP);
        }
        if let Some(book) = &mut self.schemes {
            book.step(STEP);
            self.follow_scheme();
        }
        let sends = self.has_cargo();
        let window = &mut self.window;
        window.sends |= sends;
        window.told.2 -= STEP;
        window.signs.click -= STEP;
        if let Some((_, _, left)) = &mut window.flash {
            *left -= STEP;
        }
        window.flash = window.flash.filter(|&(_, _, left)| left > 0.);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::tests::terrace;
    use mur_glitch_core::{body::cell_of, catalog::Machine, inventory::Stack};

    #[test]
    fn a_button_makes_the_chest_the_base_mark() {
        for device in [Device::Keys, Device::Touch] {
            let mut scene = terrace();
            scene.fit(STAGE, device);
            let (x, y) = cell_of(scene.world.hero.position);
            let cell = Cell { x: x + 1, y };
            scene.world.build(Machine::Chest, cell).unwrap();
            scene.open_window(Some(cell));
            let Area(x, y, wide, tall) = scene.plan().mark;
            let (left, top) = scene.shape.stage();
            let at = (left + x + wide / 2, top + y + tall / 2);
            scene.touched = false;
            scene.press_window(at, false, false);
            assert_eq!(scene.world.marked_chest(), Some(cell));
            assert!(scene.touched, "мир изменился, и его пора записать");
            assert_eq!(scene.window.told.0, "Метка базы перенесена на этот сундук.");
            // Теперь кнопка только объясняет, почему не нажимается.
            scene.press_window(at, false, false);
            assert_eq!(scene.window.told.0, "Это метка базы");
        }
    }

    #[test]
    fn the_chest_of_the_neighbour_gives_back_only_your_own() {
        use crate::scene::keeper::tests as resident;
        for device in [Device::Keys, Device::Touch] {
            let mut scene = resident::scene();
            scene.fit(STAGE, device);
            scene.open_window(Some(resident::chest(&scene.world)));
            let tap = |scene: &mut Scene, spot: Spot, quick: bool| {
                let mut spots = scene.spots().into_iter();
                let (_, area) = spots.find(|(known, _)| *known == spot).unwrap();
                let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
                scene.press_window((left + x, top + y), false, quick);
            };
            tap(&mut scene, Spot::Take, false);
            assert!(scene.window.told.0.starts_with("Твоего тут нет"));
            assert_eq!(scene.window.told.1, draw::WARN);

            let slot = scene.world.bag.hotbar();
            scene.world.bag.slots[slot] = Stack::new(Item::APPLE, 5);
            tap(&mut scene, Spot::Cell(Slot::Bag(slot)), true);
            let words = |scene: &Scene, i: usize| -> Vec<String> {
                let lines = scene.tip(Spot::Cell(Slot::Chest(i))).into_iter();
                lines.map(|(words, _)| words).collect()
            };
            let own = "Твоё: 5 шт. Вернёт кнопка «Забрать своё».".to_owned();
            assert!(words(&scene, 2).contains(&own));
            assert!(!words(&scene, 0).contains(&own), "запас соседа");

            scene.touched = false;
            tap(&mut scene, Spot::Take, false);
            let (told, tone, _) = &scene.window.told;
            assert!(told.starts_with("Твоё из сундука соседа"), "{told}");
            assert_eq!((*tone, scene.touched), (draw::GOOD, true));
            assert_eq!(scene.world.bag.count_of(Item::APPLE), 5);
        }
    }
}
