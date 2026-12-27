//! Журнал (scripts/ui/journal_panel.gd): главы дневника Первой семёрки, её письма, найденные
//! записки, полученные чертежи и кто есть кто. Слева список, справа — страница, которую в нём
//! выбрали. Сами слова — engine/src/lore, а что уже прочитано — engine/src/world/diary.rs.
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, HELD, PAPER, TEXT},
    steer::nearest,
    Area, Scene, SWIPE,
};
use crate::{
    keys::Labels,
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text::{self, wrap},
};
use mur_glitch_core::{
    art::SIZE,
    lore::{letter_title, Page, Tales, LETTER_COUNT, PARTS, ROLES},
    terrain::Biome,
    world::{Diary, GameWorld},
};

const GOLD: u32 = 0xf2e6b8;
const HEAD: u32 = 0xd9cc99;
const FRAME: u32 = 0x8a7d52;
const CHOSEN: u32 = 0x3d3620;
const HOVER: u32 = 0x24241c;
/// Письмо — на бумаге, а приписка двойника — его цветом.
const INK: u32 = 0x33242e;
const SHEET: u32 = 0xf6e9c8;
const TWIN: u32 = 0xc9a8f5;
/// Чего котик ещё не читал.
const LOCKED: &str = "???";
/// Колесо листает страницу по стольку строк.
const WHEEL: i32 = 3;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
enum Shelf {
    #[default]
    Diary,
    Letters,
    Notes,
    Plans,
    Seven,
}

impl Shelf {
    const ALL: [(Self, &'static str); 5] = [
        (Self::Diary, "Главы"),
        (Self::Letters, "Письма"),
        (Self::Notes, "Записки"),
        (Self::Plans, "Чертежи"),
        (Self::Seven, "Семёрка"),
    ];
}

/// Что нажимают в журнале.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Shelf(Shelf),
    /// Глава или письмо из списка.
    Row(usize),
    /// Дальше по странице, а с последней строки — в начало.
    Turn,
    Close,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Journal {
    tales: Tales,
    shelf: Shelf,
    /// Выбранная строка списка. `None` — читать пока нечего.
    row: Option<usize>,
    /// С какой строки видна страница.
    first: usize,
    /// Палец на странице: где его прижали и на сколько строк он уже пролистал.
    drag: Option<(i32, i32)>,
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
            drag: None,
        };
        journal.choose_last(&world.diary);
        journal
    }

    /// Выбрать на этой полке то, что прочли последним.
    fn choose_last(&mut self, diary: &Diary) {
        let shelf = self.shelf;
        self.first = 0;
        self.row = diary.pages().rev().find_map(|page| match page {
            Page::Chapter(chapter) if shelf == Shelf::Diary => Some(chapter.into()),
            Page::Letter { land, .. } if shelf == Shelf::Letters => Some(land.into()),
            _ => None,
        });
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
}

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    tabs: (8, 4, 34, 7),
    row: Area(8, 46, 236, 33),
    step: 34,
    page: Area(256, 48, 376, 304),
    turn: (110, 32),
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
};

/// Строка страницы, её цвет и лежит ли она на бумаге.
struct Line {
    words: String,
    ink: u32,
    is_sheet: bool,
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
        }));
    }

    fn say(&mut self, words: &str, ink: u32) {
        self.add(words, ink, false);
    }

    fn gap(&mut self) {
        self.lines.push(Line {
            words: String::new(),
            ink: DIM,
            is_sheet: false,
        });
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

    fn tab(&self, shelf: Shelf) -> Area {
        let (mut x, y, tall, pad) = self.tabs;
        for (other, name) in Shelf::ALL {
            let wide = text::width(name, self.big) - self.big + 2 * pad;
            if other == shelf {
                return Area(x, y, wide, tall);
            }
            x += wide + 4;
        }
        unreachable!("все полки в списке")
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

    /// Журнал поверх игры. Окно одно за раз, поэтому остальные закрываются.
    pub(in crate::scene) fn open_journal(&mut self) {
        self.resume();
        self.end_touch();
        self.journal = Some(Journal::new(&self.world));
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.steer_journal((0, 1));
        }
    }

    pub(in crate::scene) fn toggle_journal(&mut self) {
        if self.journal.is_some() {
            self.close_window();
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
                        found => (format!("{place} · {found}/{PARTS}"), true),
                    }
                });
                lands.collect()
            }
            Shelf::Notes | Shelf::Plans | Shelf::Seven => Vec::new(),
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
            (Shelf::Plans, _) if self.world.team.blueprints.iter().next().is_none() => {
                let words = "Читай терминалы (держи E) — они дают чертежи.";
                leaf.blank("Чертежей пока нет", words);
            }
            // Чертежи — это значки, их рисует `draw_plans`.
            (Shelf::Plans, _) => (),
            (Shelf::Seven, _) => {
                for (cat, role) in tales.crew().iter().zip(ROLES) {
                    let words = format!("{} «{}» — {role}", cat.full_name(), cat.callsign);
                    leaf.say(&words, TEXT);
                }
            }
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
        let has_list = matches!(journal.shelf, Shelf::Diary | Shelf::Letters);
        let area @ Area(_, _, wide, tall) = plan.page(has_list);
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
        let tabs = Shelf::ALL.into_iter();
        let mut spots: Vec<_> = tabs
            .map(|(shelf, _)| (Spot::Shelf(shelf), plan.tab(shelf)))
            .collect();
        let rows = self.journal_rows(journal);
        let rows = rows.iter().enumerate().filter(|(_, (_, is_open))| *is_open);
        spots.extend(rows.map(|(i, _)| (Spot::Row(i), plan.row(i))));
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
                journal.shelf = shelf;
                journal.choose_last(&self.world.diary);
            }
            Some(Spot::Row(row)) => (journal.row, journal.first) = (Some(row), 0),
            Some(Spot::Turn) => {
                let last = lines.len() - shown;
                // Последняя строка остаётся первой: по ней видно, откуда читать дальше.
                let next = (journal.first + shown - 1).min(last);
                journal.first = if journal.first == last { 0 } else { next };
            }
            None if page.holds(at) => journal.drag = Some((at.1, 0)),
            None if !self.phone && !self.shelves().frame.holds(at) => return,
            None => (),
        }
        self.journal = Some(journal);
        if spot.is_some() {
            self.chirp(1.2);
        }
    }

    /// Палец ведёт страницу.
    pub(super) fn slide_journal(&mut self) {
        let (at, line) = (self.cursor(), self.shelves().line());
        let Some((start, turned)) = self.journal.as_mut().and_then(|j| j.drag.as_mut()) else {
            return;
        };
        let far = (*start - at.1).abs() >= SWIPE;
        let rows = if far { (*start - at.1) / line } else { 0 };
        let more = rows - std::mem::replace(turned, rows);
        self.scroll_page(more);
    }

    pub(super) fn release_journal(&mut self) {
        if let Some(journal) = &mut self.journal {
            journal.drag = None;
        }
    }

    pub(super) fn scroll_journal(&mut self, steps: i32) {
        self.scroll_page(steps * WHEEL);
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

    /// Рамка на шаг: вкладки, строки списка, «дальше» и крестик.
    pub(super) fn steer_journal(&mut self, way: (i32, i32)) {
        let Some(journal) = &self.journal else {
            return;
        };
        let spots = self.journal_spots(journal);
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at));
        let next = match now.filter(|_| self.window.steered) {
            // Первое нажатие — на то, что открыто.
            None => {
                let open = journal.row.map(Spot::Row);
                let open = open.unwrap_or(Spot::Shelf(journal.shelf));
                spots.iter().find(|(spot, _)| *spot == open).copied()
            }
            Some(&(_, from)) => nearest(from, way, spots),
        };
        if let Some((_, area)) = next {
            self.point_to(area);
        }
    }

    /// Соседняя полка, по кругу.
    pub(super) fn turn_shelf(&mut self, step: i32) {
        let Some(journal) = &mut self.journal else {
            return;
        };
        let all = Shelf::ALL.map(|(shelf, _)| shelf);
        let now = all.iter().position(|&shelf| shelf == journal.shelf);
        let next = now.unwrap_or(0) as i32 + step;
        journal.shelf = all[next.rem_euclid(all.len() as i32) as usize];
        journal.choose_last(&self.world.diary);
        let shelf = journal.shelf;
        self.point_to(self.shelves().tab(shelf));
        self.chirp(1.2);
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_journal(&self, canvas: &mut Canvas, journal: &Journal) {
        let plan = self.shelves();
        let Area(x, y, wide, tall) = plan.frame;
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        if !self.phone {
            canvas.label(x + 8, y + 10, 1, "Дневник Первой семёрки", GOLD);
            let count = self.journal_count(journal);
            let right = plan.close.0 - 10 - text::width(&count, 1);
            canvas.label(right, y + 10, 1, &count, DIM);
            let way = match self.device {
                Device::Gamepad => {
                    "Крестовина - выбрать. A - открыть. LB и RB - полки. B - закрыть"
                }
                _ => "ЛКМ - открыть. Колесо - листать. J - закрыть",
            };
            let way = self.labels().line(way);
            canvas.label(x + 8, y + tall - 13, 1, &way, DIM);
        }
        let mouse = self.cursor();
        let is_hot = |area: Area| self.is_hot() && area.holds(mouse);
        let rows = self.journal_rows(journal);
        for (i, (words, is_open)) in rows.iter().enumerate() {
            let area = plan.row(i);
            let Area(x, y, wide, tall) = area;
            if journal.row == Some(i) {
                canvas.rect(x, y, wide, tall, CHOSEN);
                canvas.rect(x, y, 2 * plan.big, tall, HELD);
            } else if *is_open && is_hot(area) {
                canvas.rect(x, y, wide, tall, HOVER);
            }
            let ink = if *is_open { GOLD } else { DIM };
            let line = y + (tall - 7 * plan.big) / 2;
            canvas.label(
                x + 6,
                line,
                plan.big,
                &text::cut(words, plan.letters()),
                ink,
            );
        }
        self.draw_leaf(canvas, journal);
        for (spot, area) in self.journal_spots(journal) {
            let Area(x, y, wide, tall) = area;
            let words = match spot {
                Spot::Shelf(shelf) => {
                    let on = shelf == journal.shelf;
                    let paper = match (on, is_hot(area)) {
                        (true, _) => CHOSEN,
                        (false, true) => HOVER,
                        (false, false) => CELL,
                    };
                    canvas.rect(x, y, wide, tall, paper);
                    canvas.border(x, y, wide, tall, if on { GOLD } else { FRAME });
                    let names = Shelf::ALL.into_iter();
                    let name = names
                        .filter(|&(other, _)| other == shelf)
                        .map(|(_, name)| name);
                    canvas.centred(area, plan.big, name.last().unwrap_or(""), GOLD);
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
                Spot::Close => Some(if self.phone { "Закрыть" } else { "×" }),
            };
            if let Some(words) = words {
                self.draw_push(canvas, (area, plan.big), words, (CELL, GOLD), true);
            } else if self.window.steered && area.holds(mouse) {
                canvas.steered(area);
            }
        }
    }

    /// Счёт в шапке: пока писем нет, вместо них записки.
    fn journal_count(&self, journal: &Journal) -> String {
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
        let last = lines.len().saturating_sub(shown);
        let visible = lines.iter().skip(journal.first.min(last)).take(shown);
        for (row, line) in (0..).zip(visible) {
            let top = y + row * plan.line();
            if line.is_sheet {
                canvas.rect(x - 4, top - 2, wide + 8, plan.line(), SHEET);
            }
            canvas.label(x, top, plan.big, &line.words, line.ink);
        }
        if journal.shelf == Shelf::Plans {
            self.draw_plans(canvas);
        }
    }

    /// Чертежи в два столбца: значок и имя.
    fn draw_plans(&self, canvas: &mut Canvas) {
        let plan = self.shelves();
        let Area(x, y, wide, _) = plan.page(false);
        let (icon, step) = (SIZE * plan.big, SIZE * plan.big + 6);
        let half = wide / 2;
        for (i, item) in (0..).zip(self.world.team.blueprints.iter()) {
            let (left, top) = (x + i % 2 * half, y + i / 2 * step);
            canvas.rect(left, top, icon + 2, icon + 2, blend(CELL, 0xffffff, 10));
            self.draw_icon(canvas, item, (left + 1, top + 1), icon);
            let name = self.world.catalog.item_name(item);
            let room = text::fit((half - icon - 12) / plan.big);
            let line = top + (icon + 2 - 7 * plan.big) / 2;
            canvas.label(
                left + icon + 8,
                line,
                plan.big,
                &text::cut(name, room),
                TEXT,
            );
        }
    }
}

/// Имя края, где лежит это письмо. Дома писем нет, поэтому края считают со второго.
fn letter_land(land: u8) -> &'static str {
    crate::atlas::name(Biome::ALL[usize::from(land) + 1])
}
