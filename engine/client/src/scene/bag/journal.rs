//! Журнал (scripts/ui/journal_panel.gd): главы дневника Первой семёрки, её письма и кто есть кто,
//! найденные записки, [«Находки»](finds), [«Хозяйство»](farm) и [«Мир»](world). Слева список, справа —
//! страница, которую в нём выбрали.
//! Сами слова — engine/src/lore, а что уже прочитано — engine/src/world/diary.rs.
pub(in crate::scene) mod farm;
mod finds;
#[cfg(test)]
mod tests;
mod world;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT},
    steer::nearest,
    Area, Grid, Scene, SWIPE, TOLD,
};
use crate::{
    keys::Labels,
    render::Canvas,
    screen::{Device, STAGE},
    text::{self, wrap},
};
use farm::Part;
use mur_glitch_core::{
    canvas,
    catalog::Item,
    lore::{letter_title, Page, Tales, LETTER_COUNT, PARTS, ROLES},
    math::Vec2,
    telescope,
    terrain::{Biome, Lands},
    world::{work::Deal, GameWorld},
};
use std::ops::Range;

pub(super) const GOLD: u32 = crate::title::GOLD;
const HEAD: u32 = crate::title::LIGHT;
pub(super) const FRAME: u32 = EDGE;
/// Письмо — на бумаге, а приписка двойника — его цветом.
const INK: u32 = 0x33242e;
const SHEET: u32 = 0xf6e9c8;
const TWIN: u32 = 0xc9a8f5;
/// Карточка находки: шаги, где взять и всё собранное.
const STEP: u32 = 0xdbebcc;
const FACT: u32 = 0xccd6e6;
const DONE: u32 = GOLD;
/// Чего котик ещё не читал.
const LOCKED: &str = "???";
/// Звёздочка ответившего автора: на сколько её середина отступает от правого края строки, и луч.
const STAR: (i32, i32) = (9, 4);
/// Колесо листает страницу по стольку строк.
const WHEEL: i32 = 3;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub(in crate::scene) enum Shelf {
    #[default]
    Diary,
    Letters,
    Notes,
    Finds,
    Farm,
    World,
}

impl Shelf {
    const ALL: [Self; 6] = [
        Self::Diary,
        Self::Letters,
        Self::Notes,
        Self::Finds,
        Self::Farm,
        Self::World,
    ];

    fn name(self) -> &'static str {
        match self {
            Self::Diary => "Главы",
            Self::Letters => "Письма",
            Self::Notes => "Записки",
            Self::Finds => "Находки",
            Self::Farm => "Хозяйство",
            Self::World => "Мир",
        }
    }
}

/// Строка «Кто есть кто» — последняя в списке писем.
const CREW: usize = LETTER_COUNT as usize;

/// Что нажимают в журнале.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Shelf(Shelf),
    /// Тетрадь схем — отдельное окно (`bag/schemes.rs`).
    Schemes,
    /// Глава или письмо из списка, вещь из находок, строка доски хозяйства.
    Row(usize),
    /// Дальше по странице, а с последней строки — в начало.
    Turn,
    Close,
}

/// Что листают.
#[derive(Clone, Copy)]
enum Pane {
    Page,
    /// Сетка находок.
    Cells,
}

/// Палец на окне.
struct Drag {
    pane: Pane,
    /// Где его прижали и на сколько строк он уже пролистал.
    from: i32,
    turned: i32,
    /// Вещь или строка доски под ним. Отпустили, не листая, — её и выбрали.
    row: Option<usize>,
    /// Что эта строка продавала: пока палец лежит, доска может смениться.
    deal: Option<Deal>,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Journal {
    tales: Tales,
    shelf: Shelf,
    /// Выбранная строка списка. `None` — читать пока нечего.
    row: Option<usize>,
    /// С какой строки видна страница.
    first: usize,
    /// С какого ряда видна сетка находок.
    top: usize,
    drag: Option<Drag>,
    /// Что ответили на покупку на доске и сколько секунд этому ещё висеть.
    told: Option<(String, f64)>,
}

impl Drag {
    fn new(pane: Pane, from: i32, row: Option<usize>) -> Self {
        Self {
            pane,
            from,
            turned: 0,
            row,
            deal: None,
        }
    }
}

impl Journal {
    /// Открывается на том, что прочли последним.
    fn new(world: &GameWorld) -> Self {
        let last = world.diary.pages().next_back();
        let mut journal = Self {
            tales: world.tales(),
            shelf: match last {
                Some(Page::Letter { .. }) => Shelf::Letters,
                _ => Shelf::Diary,
            },
            row: None,
            first: 0,
            top: 0,
            drag: None,
            told: None,
        };
        journal.choose_last(world);
        journal
    }

    /// Прошло столько секунд: ответ на покупку гаснет.
    pub(super) fn step(&mut self, seconds: f64) {
        if let Some((_, left)) = &mut self.told {
            *left -= seconds;
        }
        self.told.take_if(|(_, left)| *left <= 0.);
    }

    /// Какая строка стоит вверху страницы и какие из них видно: доску — только целыми строками.
    fn visible(&self, lines: &[Line], shown: usize) -> (usize, Range<usize>) {
        let first = self.first.min(lines.len().saturating_sub(shown));
        let last = (first + shown).min(lines.len());
        (first, farm::whole(lines, first..last))
    }

    /// Выбрать на этой полке то, что прочли последним, а в находках — вещь из лапы.
    fn choose_last(&mut self, world: &GameWorld) {
        let shelf = self.shelf;
        self.first = 0;
        self.row = match shelf {
            Shelf::Finds => Some(finds::first(world)),
            _ => world.diary.pages().rev().find_map(|page| match page {
                Page::Chapter(chapter) if shelf == Shelf::Diary => Some(chapter.into()),
                Page::Letter { land, .. } if shelf == Shelf::Letters => Some(land.into()),
                _ => None,
            }),
        };
    }
}

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Plan {
    big: i32,
    frame: Area,
    close: Area,
    /// Ряд вкладок: левый верхний угол, высота и поле вокруг слова.
    tabs: (i32, i32, i32, i32),
    /// Первая строка списка и шаг строк.
    row: Area,
    step: i32,
    /// Страница рядом со списком.
    page: Area,
    /// Кнопка «дальше»: ширина и высота.
    turn: (i32, i32),
    /// Сетка находок, сколько её рядов видно, карточка рядом с ней и значок в карточке.
    cells: Grid,
    rows: usize,
    card: Area,
    icon: i32,
}

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(598, 4, 34, 34),
    tabs: (8, 4, 34, 4),
    row: Area(8, 46, 236, 33),
    step: 34,
    page: Area(256, 48, 376, 304),
    turn: (110, 32),
    cells: Grid {
        corner: (8, 46),
        step: 36,
        columns: 7,
    },
    rows: 8,
    card: Area(270, 46, 362, 306),
    icon: 48,
};

/// Окно под мышь.
static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    tabs: (62, 32, 17, 9),
    row: Area(62, 58, 190, 20),
    step: 22,
    page: Area(266, 60, 312, 270),
    turn: (70, 15),
    cells: Grid {
        corner: (62, 58),
        step: 22,
        columns: 9,
    },
    rows: 12,
    card: Area(270, 60, 308, 270),
    icon: 32,
};

/// Строка страницы.
#[derive(Default)]
struct Line {
    words: String,
    ink: u32,
    /// Лежит на бумаге.
    is_sheet: bool,
    /// Вместо слов — вещи в ряд и собраны ли они.
    things: Vec<(Item, bool)>,
    /// Или птицы всех краёв: чьи уже в альбоме.
    birds: Option<Lands>,
    /// Строка доски хозяйства, в ней не только слова.
    part: Option<Part>,
}

/// Страница, которую складывают по строкам не длиннее стольких букв.
struct Leaf {
    lines: Vec<Line>,
    letters: usize,
    labels: Labels,
}

impl Leaf {
    fn add(&mut self, words: &str, ink: u32, is_sheet: bool) {
        let rows = wrap(&self.labels.line(words), self.letters);
        self.lines.extend(rows.into_iter().map(|words| Line {
            words,
            ink,
            is_sheet,
            ..Line::default()
        }));
    }

    fn say(&mut self, words: &str, ink: u32) {
        self.add(words, ink, false);
    }

    /// То же с отступом.
    fn inset(&mut self, words: &str, ink: u32) {
        let rows = wrap(&self.labels.line(words), self.letters - 2).into_iter();
        self.lines.extend(rows.map(|words| Line {
            words: format!("  {words}"),
            ink,
            ..Line::default()
        }));
    }

    fn gap(&mut self) {
        self.lines.push(Line::default());
    }

    /// Заголовок, под ним — кто писал и где. Не влезли в строку — место на следующей.
    fn head(&mut self, title: &str, who: &str, place: &str) {
        self.say(title, GOLD);
        let line = format!("{who} · {place}");
        if place.is_empty() || line.chars().count() > self.letters {
            self.say(who, DIM);
            self.say(place, DIM);
        } else {
            self.say(&line, DIM);
        }
        self.gap();
    }

    /// Читать пока нечего: чего нет и где это взять.
    fn blank(&mut self, title: &str, words: &str) {
        self.say(title, HEAD);
        self.gap();
        self.say(words, DIM);
    }
}

impl Plan {
    /// Высота строки.
    fn line(&self) -> i32 {
        7 * self.big + 4
    }

    /// Кнопка тетради схем. На телефоне её полное имя не влезет.
    fn schemes(&self) -> &'static str {
        if self.big > 1 {
            "Схемы"
        } else {
            "Тетрадь схем"
        }
    }

    /// Вкладки полок, а за ними — кнопка тетради схем.
    fn tabs(&self) -> Vec<(Spot, Area)> {
        let (mut x, y, tall, pad) = self.tabs;
        let shelves = Shelf::ALL.map(|shelf| (Spot::Shelf(shelf), shelf.name()));
        let tabs = shelves.into_iter().chain([(Spot::Schemes, self.schemes())]);
        let tabs = tabs.map(|(spot, name)| {
            let wide = text::width(name, self.big) - self.big + 2 * pad;
            let area = Area(x, y, wide, tall);
            x += wide + 4;
            (spot, area)
        });
        tabs.collect()
    }

    fn row(&self, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.row;
        Area(x, y + row as i32 * self.step, wide, tall)
    }

    /// Букв в строке списка. После последней пробела нет.
    fn letters(&self) -> usize {
        text::fit((self.row.2 - 8) / self.big + 1)
    }

    /// Строк в такой высоте. Под последней просвета нет.
    fn lines(&self, tall: i32) -> usize {
        ((tall + 4) / self.line()) as usize
    }

    /// Место под страницу: без списка — на всю ширину окна.
    fn page(&self, has_list: bool) -> Area {
        let Area(x, y, wide, tall) = self.page;
        let left = if has_list { x } else { self.row.0 + 4 };
        Area(left, y, x + wide - left, tall)
    }
}

impl Scene {
    fn shelves(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Журнал поверх игры. Окно одно за раз, поэтому остальные закрываются. В главе кампании он путевой.
    pub(in crate::scene) fn open_journal(&mut self) {
        if self.world.is_story() {
            return self.open_logbook();
        }
        self.resume();
        self.end_touch();
        self.journal = Some(Journal::new(&self.world));
        // Остальные полки открываются снова, а дневник — на том, что прочли последним.
        if matches!(self.shelf, Shelf::Finds | Shelf::Farm | Shelf::World) {
            self.open_shelf(self.shelf);
        }
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.steer_journal((0, 1));
        }
    }

    pub(in crate::scene) fn toggle_journal(&mut self) {
        let card = self.now.card.as_ref();
        if self.journal.is_some() || self.logbook.is_some() {
            self.close_window();
        } else if let Some(desk) = card.and_then(|card| card.desk) {
            self.open_desk(desk); // Карточка зовёт сюда: учить работника или на ярмарку.
        } else {
            self.open_journal();
        }
    }

    /// Строки списка и есть ли что по ним читать.
    fn journal_rows(&self, journal: &Journal) -> Vec<(String, bool)> {
        let diary = &self.world.diary;
        match journal.shelf {
            Shelf::Diary => {
                let chapters = (0..).zip(&journal.tales.chapters);
                let chapters = chapters.map(|(i, chapter)| {
                    let is_read = diary.has(Page::Chapter(i));
                    let title = if is_read { chapter.title } else { LOCKED };
                    (format!("{}. {title}", i + 1), is_read)
                });
                chapters.collect()
            }
            Shelf::Letters => {
                let lands = (0..LETTER_COUNT).map(|land| {
                    let place = letter_land(land);
                    match diary.parts(land) {
                        0 => (format!("{place} · {LOCKED}"), false),
                        // Автор уже отозвался у ядра: вместо счёта — его звёздочка.
                        _ if self.world.letter_star(land).is_some() => (place.into(), true),
                        found => (format!("{place} · {found}/{PARTS}"), true),
                    }
                });
                lands.chain([("Кто есть кто".into(), true)]).collect()
            }
            Shelf::Notes | Shelf::Finds | Shelf::Farm | Shelf::World => Vec::new(),
        }
    }

    fn journal_leaf(&self, journal: &Journal, letters: usize) -> Vec<Line> {
        let mut leaf = Leaf {
            lines: Vec::new(),
            letters,
            labels: self.labels(),
        };
        let (diary, tales) = (&self.world.diary, &journal.tales);
        match (journal.shelf, journal.row) {
            (Shelf::Diary, Some(row)) => {
                let chapter = &tales.chapters[row];
                let who = tales.crew()[chapter.author].full_name();
                let who = format!("{who}, {}", ROLES[chapter.author]);
                leaf.head(chapter.title, &who, &chapter.place);
                leaf.say(&chapter.text, TEXT);
            }
            (Shelf::Diary, None) => leaf.blank(
                "Страниц пока нет",
                "Семеро котиков первыми пришли на этот луг и оставили тебе дневник. Его главы \
                 хранят терминалы: два у лагеря и семь в старых мастерских под землёй. Держи E у \
                 терминала — прочитаешь главу.",
            ),
            (Shelf::Letters, Some(CREW)) => {
                leaf.say("Кто есть кто", GOLD);
                leaf.gap();
                for (cat, role) in tales.crew().iter().zip(ROLES) {
                    let words = format!("{} «{}» — {role}", cat.full_name(), cat.callsign);
                    leaf.say(&words, TEXT);
                }
            }
            (Shelf::Letters, Some(row)) => self.lay_letter(&mut leaf, tales, row as u8),
            (Shelf::Letters, None) => leaf.blank(
                "Писем пока нет",
                "За Мурградом котики семёрки искали того, кто стучит, и оставили по письму в каждом \
                 краю. Кусочки письма лежат в терминалах: над ними прыгают конверты.",
            ),
            (Shelf::Notes, _) if diary.notes().next().is_none() => leaf.blank(
                "Записок пока нет",
                "Их роняют тени в шкатулках, и одна лежит в небесном тайнике. А прочитаешь весь \
                 дневник — записки отдадут и терминалы.",
            ),
            (Shelf::Notes, _) => {
                for note in diary.notes().rev() {
                    leaf.say(&format!("«{note}»"), TEXT);
                    leaf.gap();
                }
            }
            (Shelf::Finds, find) => self.lay_find(&mut leaf, find.unwrap_or(0)),
            (Shelf::Farm, _) => self.lay_farm(&mut leaf),
            (Shelf::World, _) => self.lay_world(&mut leaf),
        }
        leaf.lines
    }

    /// Письмо края: найденные кусочки лежат на бумаге, вместо остальных — где их искать.
    fn lay_letter(&self, leaf: &mut Leaf, tales: &Tales, land: u8) {
        let diary = &self.world.diary;
        let author = tales.letter_author(land);
        let who = tales.crew()[author].full_name();
        leaf.head(letter_title(land), &format!("{who}, {}", ROLES[author]), "");
        let whole = diary.is_whole(land);
        let mut is_told = false;
        for part in 0..PARTS {
            if diary.has(Page::Letter { land, part }) {
                leaf.add(&tales.letter_part(land, part), INK, true);
            } else if is_told {
                leaf.say(LOCKED, DIM);
            } else {
                let place = letter_land(land);
                leaf.say(&format!("Этот кусочек — в терминале края «{place}»."), DIM);
                is_told = true;
            }
            if !whole {
                leaf.gap();
            }
        }
        if whole {
            leaf.gap();
            leaf.say(&tales.letter_sign(land), GOLD);
            if let Some(twin) = tales.letter_twin(land) {
                leaf.say(&twin, TWIN);
            }
        }
    }

    /// Страница, разложенная по окну: место, строки и сколько их видно.
    fn journal_page(&self, journal: &Journal) -> (Area, Vec<Line>, usize) {
        let plan = self.shelves();
        let area = match journal.shelf {
            Shelf::Finds => {
                let (Area(x, y, wide, tall), head) = (plan.card, self.find_head() + 6);
                Area(x, y + head, wide, tall - head)
            }
            shelf => plan.page(matches!(shelf, Shelf::Diary | Shelf::Letters)),
        };
        let Area(_, _, wide, tall) = area;
        let lines = self.journal_leaf(journal, text::fit(wide / plan.big));
        let room = plan.lines(tall);
        if lines.len() <= room {
            return (area, lines, room);
        }
        // Кнопка «дальше» стоит под последней строкой.
        (area, lines, plan.lines(tall - plan.turn.1 - 4))
    }

    /// Всё, что можно нажать, и где оно.
    fn journal_spots(&self, journal: &Journal) -> Vec<(Spot, Area)> {
        let plan = self.shelves();
        let mut spots = plan.tabs();
        let rows = self.journal_rows(journal);
        let rows = rows.iter().enumerate().filter(|(_, (_, is_open))| *is_open);
        spots.extend(rows.map(|(i, _)| (Spot::Row(i), plan.row(i))));
        if journal.shelf == Shelf::Finds {
            let cells = self.find_cells(journal).into_iter();
            spots.extend(cells.map(|(i, area)| (Spot::Row(i), area)));
        }
        if journal.shelf == Shelf::Farm {
            let rows = self.farm_spots(journal).into_iter();
            spots.extend(rows.map(|(i, area)| (Spot::Row(i), area)));
        }
        let (Area(x, y, wide, tall), lines, shown) = self.journal_page(journal);
        if lines.len() > shown {
            let (across, down) = plan.turn;
            let area = Area(x + wide - across, y + tall - down, across, down);
            spots.push((Spot::Turn, area));
        }
        spots.push((Spot::Close, plan.close));
        spots
    }

    fn journal_spot(&self, journal: &Journal) -> Option<Spot> {
        let at = self.cursor();
        let mut spots = self.journal_spots(journal).into_iter();
        spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot)
    }

    pub(super) fn press_journal(&mut self) {
        let at = self.cursor();
        let Some(mut journal) = self.journal.take() else {
            return;
        };
        let spot = self.journal_spot(&journal);
        let (page, lines, shown) = self.journal_page(&journal);
        match spot {
            Some(Spot::Close) => return self.chirp(0.9),
            Some(Spot::Shelf(shelf)) => {
                self.journal = Some(journal);
                self.open_shelf(shelf);
                return self.chirp(1.2);
            }
            Some(Spot::Schemes) => return self.open_schemes(),
            // Палец мог начать листать: вещь или строку выберем, когда его отпустят.
            Some(Spot::Row(row)) if matches!(journal.shelf, Shelf::Finds | Shelf::Farm) => {
                let (pane, deal) = match journal.shelf {
                    Shelf::Finds => (Pane::Cells, None),
                    _ => (Pane::Page, self.farm_row(row).and_then(|row| row.deal)),
                };
                journal.drag = Some(Drag {
                    deal,
                    ..Drag::new(pane, at.1, Some(row))
                });
                self.journal = Some(journal);
                return;
            }
            Some(Spot::Row(row)) => (journal.row, journal.first) = (Some(row), 0),
            Some(Spot::Turn) => {
                let last = lines.len() - shown;
                // Последняя строка остаётся первой: по ней видно, откуда читать дальше.
                let next = (journal.first + shown - 1).min(last);
                // Строку доски, которую обрезало, со следующей страницы видно целиком.
                let whole = farm::start(&lines, next);
                journal.first = match journal.first {
                    first if first == last => 0,
                    first if whole > first => whole,
                    _ => next,
                };
            }
            None if page.holds(at) => journal.drag = Some(Drag::new(Pane::Page, at.1, None)),
            None if !self.phone && !self.shelves().frame.holds(at) => return,
            None => (),
        }
        self.journal = Some(journal);
        if spot.is_some() {
            self.chirp(1.2);
        }
    }

    fn open_shelf(&mut self, shelf: Shelf) {
        let Some(journal) = &mut self.journal else {
            return;
        };
        journal.shelf = shelf;
        journal.choose_last(&self.world);
        self.shelf = shelf;
        match (shelf, journal.row) {
            (Shelf::Finds, Some(find)) => self.choose_find(find),
            (Shelf::Farm, _) => self.world.refresh_board(),
            _ => (),
        }
    }

    /// Палец ведёт страницу или сетку.
    pub(super) fn slide_journal(&mut self) {
        let (at, plan) = (self.cursor(), self.shelves());
        let Some(drag) = self.journal.as_mut().and_then(|j| j.drag.as_mut()) else {
            return;
        };
        let step = match drag.pane {
            Pane::Page => plan.line(),
            Pane::Cells => plan.cells.step,
        };
        let far = (drag.from - at.1).abs() >= SWIPE;
        let rows = if far { (drag.from - at.1) / step } else { 0 };
        let more = rows - std::mem::replace(&mut drag.turned, rows);
        match drag.pane {
            Pane::Page => self.scroll_page(more),
            Pane::Cells => self.scroll_finds(more),
        }
    }

    pub(super) fn release_journal(&mut self) {
        let drag = self.journal.as_mut().and_then(|j| j.drag.take());
        let y = self.cursor().1;
        let tap = drag.filter(|drag| drag.turned == 0 && (drag.from - y).abs() < SWIPE);
        let Some((row, deal)) = tap.and_then(|drag| Some((drag.row?, drag.deal))) else {
            return;
        };
        self.chirp(1.2);
        if self.shelf == Shelf::Finds {
            self.choose_find(row);
        } else {
            self.push_farm(row, deal);
        }
    }

    /// Колесо листает то, над чем стоит мышь.
    pub(super) fn scroll_journal(&mut self, steps: i32) {
        let at = self.cursor();
        let finds = self.journal.as_ref().map(|j| j.shelf) == Some(Shelf::Finds);
        if finds && self.find_grid().holds(at) {
            self.scroll_finds(steps);
        } else {
            self.scroll_page(steps * WHEEL);
        }
    }

    fn scroll_page(&mut self, rows: i32) {
        let Some(mut journal) = self.journal.take() else {
            return;
        };
        let (_, lines, shown) = self.journal_page(&journal);
        let last = lines.len().saturating_sub(shown);
        journal.first = journal.first.saturating_add_signed(rows as isize).min(last);
        self.journal = Some(journal);
    }

    /// Рамка на шаг: вкладки, строки списка, «дальше» и крестик. По находкам она ходит с карточкой.
    pub(super) fn steer_journal(&mut self, way: (i32, i32)) {
        let Some(journal) = &self.journal else {
            return;
        };
        let (shelf, open) = (journal.shelf, journal.row.map(Spot::Row));
        let finds = shelf == Shelf::Finds;
        let spots = self.journal_spots(journal);
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at)).copied();
        let next = match now.filter(|_| self.window.steered) {
            // Первое нажатие — на то, что открыто.
            None => {
                let find = |wanted| spots.iter().find(|(spot, _)| *spot == wanted).copied();
                open.and_then(find).or_else(|| find(Spot::Shelf(shelf)))
            }
            Some((Spot::Row(item), _)) if finds && self.step_finds(item, way) => return,
            Some((_, from)) => nearest(from, way, spots),
        };
        match next {
            Some((Spot::Row(item), _)) if finds => {
                self.choose_find(item);
                self.point_to_find();
            }
            Some((_, area)) => self.point_to(area),
            None => (),
        }
    }

    /// Соседняя полка, по кругу.
    pub(super) fn turn_shelf(&mut self, step: i32) {
        let Some(journal) = &self.journal else {
            return;
        };
        let all = Shelf::ALL;
        let next = journal.shelf as i32 + step;
        let shelf = all[next.rem_euclid(all.len() as i32) as usize];
        self.open_shelf(shelf);
        let mut tabs = self.shelves().tabs().into_iter();
        if let Some((_, area)) = tabs.find(|(spot, _)| *spot == Spot::Shelf(shelf)) {
            self.point_to(area);
        }
        self.chirp(1.2);
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_journal(&self, canvas: &mut Canvas, journal: &Journal) {
        let plan = self.shelves();
        let Area(x, y, wide, tall) = plan.frame;
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        if !self.phone {
            let title = match journal.shelf {
                Shelf::Finds => "Журнал котика",
                Shelf::Farm => "Доска хозяйства",
                Shelf::World => "Хроника мира",
                _ => "Дневник Первой семёрки",
            };
            canvas.label(x + 8, y + 10, 1, title, crate::title::MINT);
            let (count, ink) = match journal.shelf {
                Shelf::Farm => self.count_calls(),
                _ => (self.journal_count(journal), DIM),
            };
            let right = plan.close.0 - 10 - text::width(&count, 1);
            canvas.label(right, y + 10, 1, &count, ink);
            let way = match (self.device, journal.shelf) {
                // Это уже кнопки геймпада: менять их подписи незачем.
                (Device::Gamepad, _) => {
                    "Крестовина - выбрать. A - открыть. LB и RB - полки. B - закрыть".into()
                }
                (_, Shelf::Farm) => {
                    let way = "ЛКМ - показать дорогу. Колесо - листать. J - закрыть";
                    self.labels().line(way)
                }
                _ => {
                    let way = "ЛКМ - открыть. Колесо - листать. J - закрыть";
                    self.labels().line(way)
                }
            };
            canvas.label(x + 8, y + tall - 13, 1, &way, DIM);
        }
        let mouse = self.cursor();
        let is_hot = |area: Area| self.is_hot() && area.holds(mouse);
        let rows = self.journal_rows(journal);
        for (i, (words, is_open)) in rows.iter().enumerate() {
            let area = plan.row(i);
            let Area(x, y, _, tall) = area;
            self.draw_list_row(
                canvas,
                area,
                journal.row == Some(i),
                *is_open && is_hot(area),
            );
            let ink = if *is_open { TEXT } else { DIM };
            let line = y + (tall - 7 * plan.big) / 2;
            canvas.label(
                x + 6,
                line,
                plan.big,
                &text::cut(words, plan.letters()),
                ink,
            );
        }
        match journal.shelf {
            Shelf::Letters => self.draw_answered(canvas),
            Shelf::Finds => self.draw_finds(canvas, journal),
            Shelf::Farm => self.draw_farm(canvas, journal),
            _ => (),
        }
        self.draw_leaf(canvas, journal);
        for (spot, area) in self.journal_spots(journal) {
            let Area(x, y, wide, tall) = area;
            let words = match spot {
                Spot::Shelf(shelf) => {
                    let on = shelf == journal.shelf;
                    crate::title::toggle(canvas, (x, y, wide, tall), on, is_hot(area));
                    canvas.centred(area, plan.big, shelf.name(), TEXT);
                    if shelf == Shelf::Farm && !on && self.world.calls.count() > 0 {
                        let dot = 3 * plan.big;
                        canvas.rect(x + wide - dot - 2, y + 2, dot, dot, farm::ASKS);
                    }
                    None
                }
                Spot::Row(_) => None,
                Spot::Turn => {
                    let (_, lines, shown) = self.journal_page(journal);
                    let is_last = journal.first + shown >= lines.len();
                    Some(if is_last {
                        "В начало"
                    } else {
                        "Дальше"
                    })
                }
                Spot::Schemes => Some(plan.schemes()),
                Spot::Close => Some("×"),
            };
            if let Some(words) = words {
                self.draw_push(canvas, (area, plan.big), words, (CELL, EDGE), true);
            } else if self.window.steered && area.holds(mouse) {
                canvas.steered(area);
            }
        }
        self.draw_told(canvas, journal);
    }

    /// Кто из семёрки отозвался на сигнал ядра, видно в списке писем: у строки горит его звёздочка.
    fn draw_answered(&self, canvas: &mut Canvas) {
        let plan = self.shelves();
        let mut sketch = canvas::Canvas::default();
        for land in 0..LETTER_COUNT {
            if let Some(tone) = self.world.letter_star(land) {
                let Area(x, y, wide, tall) = plan.row(land.into());
                let (right, arm) = (STAR.0 * plan.big, STAR.1 * plan.big);
                let at = Vec2::new((x + wide - right).into(), (y + tall / 2).into());
                telescope::star(&mut sketch, at, tone, arm.into(), 1.);
            }
        }
        canvas.sketch(&sketch.list);
    }

    /// Счёт в шапке: пока писем нет, вместо них записки.
    fn journal_count(&self, journal: &Journal) -> String {
        match journal.shelf {
            Shelf::Finds => return self.count_finds().join(" · "),
            Shelf::World => return format!("День {}", self.world.clock.day),
            _ => (),
        }
        let diary = &self.world.diary;
        let chapters = diary.pages();
        let chapters = chapters.filter(|page| matches!(page, Page::Chapter(_)));
        let (read, all) = (chapters.count(), journal.tales.chapters.len());
        if diary.has_letters() {
            let whole = (0..LETTER_COUNT).filter(|&land| diary.is_whole(land));
            format!("Глав {read}/{all} · писем {}/{LETTER_COUNT}", whole.count())
        } else {
            format!("Глав {read}/{all} · записок {}", diary.notes().count())
        }
    }

    /// Видимые строки страницы. Письмо лежит на бумаге.
    fn draw_leaf(&self, canvas: &mut Canvas, journal: &Journal) {
        let plan = self.shelves();
        let (Area(x, y, wide, _), lines, shown) = self.journal_page(journal);
        let (first, visible) = journal.visible(&lines, shown);
        for i in visible {
            let (line, row) = (&lines[i], (i - first) as i32);
            let top = y + row * plan.line();
            if line.is_sheet {
                canvas.rect(x - 4, top - 2, wide + 8, plan.line(), SHEET);
            }
            if let Some(part) = line.part {
                self.draw_part(canvas, Area(x, top, wide, plan.line()), line, part);
                continue;
            }
            canvas.label(x, top, plan.big, &line.words, line.ink);
            // Ряд вещей выше строки: он виден, пока видна и пустая под ним.
            if row + 1 < shown as i32 {
                self.draw_things(canvas, (x, top), &line.things);
                if let Some(lands) = line.birds {
                    self.draw_find_birds(canvas, (x, top), lands);
                }
            }
        }
    }
}

/// Имя края, где лежит это письмо. Дома писем нет, поэтому края считают со второго.
fn letter_land(land: u8) -> &'static str {
    crate::atlas::name(Biome::ALL[usize::from(land) + 1])
}
