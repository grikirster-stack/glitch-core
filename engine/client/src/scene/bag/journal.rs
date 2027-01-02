//! Журнал (scripts/ui/journal_panel.gd): главы дневника Первой семёрки, её письма и кто есть кто,
//! найденные записки, [«Находки»](finds), [«Хозяйство»](farm) и [«Мир»](world). Слева список, справа —
//! страница, которую в нём выбрали.
//! Сами слова — engine/src/lore, а что уже прочитано — engine/src/world/diary.rs.
//!
//! Первой в списке глав стоит «История»: что в ней делать сейчас (`GameWorld::story_page`). А у каждой главы и письма над словами —
//! [картинки](pictures), у записок — [листочки с рисунками](scraps). Ни того ни другого в Godot нет.
mod crew;
pub(in crate::scene) mod farm;
mod finds;
pub(in crate::scene) mod pictures;
mod scraps;
#[cfg(test)]
mod tests;
mod world;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT},
    pause::Wish,
    press,
    steer::nearest,
    Area, Grid, Scene, SWIPE, TOLD,
};
use crate::{
    album::NAME as ALBUM,
    keys::Labels,
    render::Canvas,
    scene::aloud,
    screen::{Device, STAGE},
    text::{self, wrap},
    tr::Lang,
};
use farm::Part;
use mur_glitch_core::{
    campaign::{comic::Scrap, Chapter},
    canvas,
    catalog::Item,
    lore::{letter_title, note_words, Page, Tales, CHAPTERS, LETTER_COUNT, PARTS, ROLES},
    math::Vec2,
    telescope,
    terrain::{Biome, Lands},
    world::{work::Deal, GameWorld, Heading, Picto, Token},
};
use pictures::Drawn;
use scraps::Pinned;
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
/// Открытка — на странице мира, а на странице истории — ноты и альбом. Между кнопками столько точек.
const CARD: &str = "Открытка";
/// А сложенное письмо можно прожить. В общем мире остальных ждать не заставишь: туда входят из меню.
const RELIVE: &str = "Войти в письмо";
const FROM_MENU: &str = "В это письмо можно войти из главного меню: «Главы», а там «Письма».";
const GAP: i32 = 6;
/// От картинки дела до его слов.
const TOKEN: i32 = 6;
/// Колесо листает страницу по стольку строк.
const WHEEL: i32 = 3;
/// Абзац целиком в одной строке: так страницу читают вслух.
const WHOLE: usize = 1 << 20;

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
/// Строка «История» стоит над главами, а номер у неё — за последней из них.
const TALE: usize = CHAPTERS as usize;
/// Ниже списка до края окна остаётся столько точек.
const FLOOR: i32 = 4;

/// Что нажимают в журнале.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Shelf(Shelf),
    /// Тетрадь схем — отдельное окно (`bag/schemes.rs`).
    Schemes,
    /// Глава, письмо или история из списка, вещь из находок, строка доски хозяйства.
    Row(usize),
    /// Дальше по странице, а с последней строки — в начало.
    Turn,
    /// Динамик: читать страницу вслух или замолчать.
    Voice,
    /// Ноты песни, которую складывают имена, и альбом со снимками: кнопки на странице истории.
    Song,
    Album,
    /// Открытка для друга: кнопка на странице мира.
    Card,
    /// Войти в сложенное письмо: кнопка на его странице.
    Relive(Chapter),
    /// Картинки письма: нажал — на весь экран.
    Pictures,
    /// Котик семёрки с этой ролью на странице «Кто есть кто».
    Friend(usize),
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
    /// Что под ним нажмётся, если он не начнёт листать: картинки письма или котик.
    tapped: Option<Spot>,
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
    /// Сколько секунд смотрят на эту страницу.
    age: f64,
    /// Кого на ней позвали последним и когда.
    called: Option<(usize, f64)>,
}

impl Drag {
    fn new(pane: Pane, from: i32, row: Option<usize>) -> Self {
        Self {
            pane,
            from,
            turned: 0,
            row,
            deal: None,
            tapped: None,
        }
    }
}

/// Строка списка слева.
struct Row {
    /// Что она открывает: номер главы или письма, [`TALE`] или [`CREW`].
    id: usize,
    words: String,
    /// Есть ли что по ней читать.
    is_open: bool,
}

impl Journal {
    /// Прибавились страницы — открывается на той, что прочли последней, а нового нет — на истории. Тексты семёрки — на
    /// языке игрока.
    fn new(world: &GameWorld, lang: Lang, is_news: bool) -> Self {
        let is_tale = !is_news && !world.story_page().is_empty();
        let last = world.diary.pages().next_back().filter(|_| !is_tale);
        let mut journal = Self {
            tales: world.tales_in(lang.tongue()),
            shelf: match last {
                Some(Page::Letter { .. }) => Shelf::Letters,
                _ => Shelf::Diary,
            },
            row: None,
            first: 0,
            top: 0,
            drag: None,
            told: None,
            age: 0.,
            called: None,
        };
        journal.choose_last(world);
        if is_tale {
            journal.row = Some(TALE);
        }
        journal
    }

    /// Прошло столько секунд: картинки живут, а ответ на покупку гаснет.
    pub(super) fn step(&mut self, seconds: f64) {
        self.age += seconds;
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

    /// Выбрать на этой полке то, что прочли последним, а в находках — вещь из лапы. Глав ещё не читали — на виду
    /// история.
    fn choose_last(&mut self, world: &GameWorld) {
        let shelf = self.shelf;
        (self.first, self.age) = (0, 0.);
        self.row = match shelf {
            Shelf::Finds => Some(finds::first(world)),
            _ => world.diary.pages().rev().find_map(|page| match page {
                Page::Chapter(chapter) if shelf == Shelf::Diary => Some(chapter.into()),
                Page::Letter { land, .. } if shelf == Shelf::Letters => Some(land.into()),
                _ => None,
            }),
        };
        if shelf == Shelf::Diary && self.row.is_none() && !world.story_page().is_empty() {
            self.row = Some(TALE);
        }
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
    /// Перед словами — картинка части истории.
    emblem: Option<Heading>,
    /// Слева от этой строки и следующей — картинка дела.
    token: Option<Token>,
    /// Отсюда вниз стоят картинки, им отданы и пустые строки под этой.
    is_drawn: bool,
    /// Слева от этой строки и тех, что под ней, стоит котик семёрки с этой ролью. И на сколько слова отступают.
    friend: Option<usize>,
    inset: i32,
    /// А у записки — листочек с рисунком.
    pinned: Option<Pinned>,
}

/// Страница, которую складывают по строкам не длиннее стольких букв.
struct Leaf {
    lines: Vec<Line>,
    letters: usize,
    labels: Labels,
    lang: Lang,
}

impl Leaf {
    /// Слова на языке игрока и с подписями его кнопок. Чего нет в словаре — как было.
    fn shown(&self, words: &str) -> String {
        match self.lang.say(words) {
            Some(shown) => self.labels.line_in(self.lang, words, &shown),
            None => self.labels.line(words),
        }
    }

    fn add(&mut self, words: &str, ink: u32, is_sheet: bool) {
        let rows = wrap(&self.shown(words), self.letters);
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
        let rows = wrap(&self.shown(words), self.letters - 2).into_iter();
        self.lines.extend(rows.map(|words| Line {
            words: format!("  {words}"),
            ink,
            ..Line::default()
        }));
    }

    /// Имя части истории. Картинка перед ним та же, что на заглавии.
    fn chapter(&mut self, title: &str, emblem: Option<Heading>) {
        let rows = wrap(&self.shown(title), self.letters - 4).into_iter();
        let first = self.lines.len();
        self.lines.extend(rows.map(|words| Line {
            words,
            ink: HEAD,
            ..Line::default()
        }));
        self.lines[first].emblem = emblem;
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
    fn schemes(&self, lang: Lang) -> &'static str {
        lang.text(if self.big > 1 {
            "Схемы"
        } else {
            "Тетрадь схем"
        })
    }

    /// Вкладки полок, а за ними — кнопка тетради схем, и каким размером их подписи. Длинный перевод
    /// не влез до крестика — подписи мельче.
    fn tabs(&self, lang: Lang) -> (Vec<(Spot, Area)>, i32) {
        let names = Shelf::ALL.map(|shelf| (Spot::Shelf(shelf), lang.text(shelf.name())));
        let names = names
            .into_iter()
            .chain([(Spot::Schemes, self.schemes(lang))]);
        let lay = |big: i32| {
            let (mut x, y, tall, pad) = self.tabs;
            let tabs = names.clone().map(|(spot, name)| {
                let wide = text::width(name, big) - big + 2 * pad;
                let area = Area(x, y, wide, tall);
                x += wide + 4;
                (spot, area)
            });
            tabs.collect::<Vec<_>>()
        };
        let tabs = lay(self.big);
        let fits = tabs
            .last()
            .is_none_or(|&(_, Area(x, _, wide, _))| x + wide <= self.close.0 - 4);
        if fits {
            (tabs, self.big)
        } else {
            (lay(1), 1)
        }
    }

    /// Строка списка на этом месте, а всего их столько. Все не влезли — они ниже и стоят теснее.
    fn row(&self, place: usize, count: usize) -> Area {
        let Area(x, y, wide, tall) = self.row;
        let gap = self.step - tall;
        let room = self.frame.1 + self.frame.3 - FLOOR - y + gap;
        let step = self.step.min(room / count as i32);
        Area(x, y + place as i32 * step, wide, step - gap)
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
        let read = self.world.diary.pages().count();
        let is_news = std::mem::replace(&mut self.read_pages, read) != read;
        self.journal = Some(Journal::new(&self.world, self.lang, is_news));
        // Остальные полки открываются снова, а дневник — на новой странице или на истории.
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

    /// Журнал на письме из этого края.
    pub(in crate::scene) fn open_letter(&mut self, land: u8) {
        self.shelf = Shelf::Letters;
        self.open_journal();
        if let Some(journal) = &mut self.journal {
            (journal.shelf, journal.row) = (Shelf::Letters, Some(land.into()));
        }
    }

    /// Журнал на странице мира.
    #[cfg(test)]
    pub(super) fn open_world_page(&mut self) {
        self.open_shelf(Shelf::World);
    }

    /// Журнал на странице истории.
    pub(in crate::scene) fn open_tale(&mut self) {
        self.shelf = Shelf::Diary;
        self.open_journal();
        if let Some(journal) = &mut self.journal {
            (journal.shelf, journal.row) = (Shelf::Diary, Some(TALE));
        }
    }

    /// Строки списка.
    fn journal_rows(&self, journal: &Journal) -> Vec<Row> {
        let diary = &self.world.diary;
        let row = |id, words, is_open| Row { id, words, is_open };
        match journal.shelf {
            Shelf::Diary => {
                let has_tale = !self.world.story_page().is_empty();
                let tale = has_tale.then(|| row(TALE, self.lang.text("История").into(), true));
                let chapters = (0..).zip(&journal.tales.chapters);
                let chapters = chapters.map(|(i, chapter)| {
                    let is_read = diary.has(Page::Chapter(i));
                    let title = if is_read {
                        self.lang.text(&chapter.title)
                    } else {
                        LOCKED
                    };
                    row(i.into(), format!("{}. {title}", i + 1), is_read)
                });
                tale.into_iter().chain(chapters).collect()
            }
            Shelf::Letters => {
                let lands = (0..LETTER_COUNT).map(|land| {
                    let place = land_word(self.lang, land);
                    let (words, is_open) = match diary.parts(land) {
                        0 => (format!("{place} · {LOCKED}"), false),
                        // Автор уже отозвался у ядра: вместо счёта — его звёздочка.
                        _ if self.world.letter_star(land).is_some() => (place, true),
                        found => (format!("{place} · {found}/{PARTS}"), true),
                    };
                    row(land.into(), words, is_open)
                });
                let crew = self.lang.text("Кто есть кто");
                lands.chain([row(CREW, crew.into(), true)]).collect()
            }
            Shelf::Notes | Shelf::Finds | Shelf::Farm | Shelf::World => Vec::new(),
        }
    }

    fn journal_leaf(&self, journal: &Journal, letters: usize) -> Vec<Line> {
        let lang = self.lang;
        let mut leaf = Leaf {
            lines: Vec::new(),
            letters,
            labels: self.labels(),
            lang,
        };
        let (diary, tales) = (&self.world.diary, &journal.tales);
        match (journal.shelf, journal.row) {
            (Shelf::Diary, Some(TALE)) => self.lay_tale(&mut leaf),
            (Shelf::Diary, Some(row)) => {
                let chapter = &tales.chapters[row];
                let who = self.signature(tales, chapter.author);
                leaf.head(lang.text(&chapter.title), &who, &chapter.place);
                self.lay_pictures(&mut leaf, Drawn::Chapter(row as u8));
                leaf.say(&chapter.text, TEXT);
            }
            (Shelf::Diary, None) => self.lay_blank(
                &mut leaf,
                "Страниц пока нет",
                "Семеро котиков первыми пришли на этот луг и оставили тебе дневник. Его главы \
                 хранят терминалы: два у лагеря и семь в старых мастерских под землёй. Держи E у \
                 терминала — прочитаешь главу.",
                Scrap::NoLetters,
            ),
            (Shelf::Letters, Some(CREW)) => {
                self.lay_crew(&mut leaf, tales);
            }
            (Shelf::Letters, Some(row)) => self.lay_letter(&mut leaf, tales, row as u8),
            // В мире на сервере и в мастерской писем не бывает, и ждать их там незачем.
            (Shelf::Letters, None) if !self.world.has_mail() => leaf.blank(
                "Здесь писем нет",
                "Первая семёрка оставила их в краях Мурры. Начни «Свободную игру»: вечером там постучат \
                 из-под земли, и над терминалами запрыгают конверты.",
            ),
            (Shelf::Letters, None) => self.lay_blank(
                &mut leaf,
                "Писем пока нет",
                "За Мурградом котики семёрки искали того, кто стучит, и оставили по письму в каждом \
                 краю. Кусочки письма лежат в терминалах: над ними прыгают конверты.",
                Scrap::NoLetters,
            ),
            (Shelf::Notes, _) if diary.notes().next().is_none() => self.lay_blank(
                &mut leaf,
                "Записок пока нет",
                "Их роняют тени в шкатулках, и одна лежит в небесном тайнике. А прочитаешь весь \
                 дневник — записки отдадут и терминалы.",
                Scrap::NoNotes,
            ),
            (Shelf::Notes, _) => {
                // На другом языке записку собирают заново по числам, с которыми её записали.
                for saved in self.own_notes() {
                    let note = if lang == Lang::default() {
                        note_words(saved).into()
                    } else {
                        tales.read_note(saved)
                    };
                    let scrap = Scrap::Note(tales.note_gist(saved));
                    self.lay_scrap(&mut leaf, &lang.quote(&note), scrap);
                }
            }
            (Shelf::Finds, find) => self.lay_find(&mut leaf, find.unwrap_or(0)),
            (Shelf::Farm, _) => self.lay_farm(&mut leaf),
            (Shelf::World, _) => self.lay_world(&mut leaf),
        }
        leaf.lines
    }

    /// Какую страницу дневника, писем или записок открыли. На других полках — вещи и счёт: слушать там нечего.
    pub(in crate::scene) fn journal_place(&self) -> Option<(usize, Option<usize>)> {
        let journal = self.journal.as_ref()?;
        let is_told = matches!(journal.shelf, Shelf::Diary | Shelf::Letters | Shelf::Notes);
        is_told.then_some((journal.shelf as usize, journal.row))
    }

    /// Она же по абзацам, и каким тоном их читают: письмо — нотой автора, а приписку — голосом тени.
    pub(in crate::scene) fn journal_words(&self) -> Vec<(String, i8)> {
        let Some(journal) = &self.journal else {
            return Vec::new();
        };
        let tone = match (journal.shelf, journal.row) {
            (Shelf::Letters, Some(land)) if land != CREW => aloud::seat_tone(land),
            _ => 0,
        };
        let lines = self.journal_leaf(journal, WHOLE).into_iter();
        let told = lines.map(|line| {
            let is_twin = line.ink == TWIN;
            (line.words, if is_twin { aloud::TWIN } else { tone })
        });
        told.collect()
    }

    /// Страница истории: что делать сейчас, а ниже — главы, которые уже позади.
    fn lay_tale(&self, leaf: &mut Leaf) {
        leaf.say("История «Отзовись!»", GOLD);
        leaf.gap();
        let mut past = Vec::new();
        for act in self.world.story_page() {
            if act.todos.is_empty() {
                past.push(act.title);
                continue;
            }
            let title = match act.count {
                Some((done, all)) => format!("{} · {done}/{all}", act.title),
                None => act.title.into(),
            };
            leaf.chapter(&title, act.heading);
            for todo in act.todos {
                self.lay_todo(leaf, todo.token, [&todo.text, &todo.detail]);
            }
            leaf.gap();
        }
        if !past.is_empty() {
            leaf.say("Уже позади", DIM);
        }
        for title in past {
            leaf.inset(&format!("✓ {title}"), DIM);
        }
    }

    /// Дело истории: слева его картинка, справа — что сделать и как. Вслух картинки нет.
    fn lay_todo(&self, leaf: &mut Leaf, token: Token, [text, detail]: [&str; 2]) {
        if leaf.letters == WHOLE {
            leaf.say(text, STEP);
            leaf.say(detail, FACT);
            return;
        }
        let big = self.shelves().big;
        let inset = Picto::CELLS * big + TOKEN;
        let letters = leaf.letters - (inset as usize).div_ceil(6 * big as usize);
        let first = leaf.lines.len();
        for (words, ink) in [(text, STEP), (detail, FACT)] {
            let rows = wrap(&leaf.shown(words), letters).into_iter();
            leaf.lines.extend(rows.map(|words| Line {
                words,
                ink,
                inset,
                ..Line::default()
            }));
        }
        leaf.lines[first].token = Some(token);
    }

    /// Подпись автора: кличка, фамилия и роль на языке игрока.
    fn signature(&self, tales: &Tales, author: usize) -> String {
        let who = tales.crew()[author].full_name_in(self.lang.tongue());
        format!("{who}, {}", self.lang.text(ROLES[author]))
    }

    /// Письмо края: найденные кусочки лежат на бумаге, вместо остальных — где их искать.
    fn lay_letter(&self, leaf: &mut Leaf, tales: &Tales, land: u8) {
        let diary = &self.world.diary;
        let who = self.signature(tales, tales.letter_author(land));
        leaf.head(self.lang.text(letter_title(land)), &who, "");
        self.lay_pictures(leaf, Drawn::Letter(land));
        let whole = diary.is_whole(land);
        let mut is_told = false;
        for part in 0..PARTS {
            if diary.has(Page::Letter { land, part }) {
                leaf.add(&tales.letter_part(land, part), INK, true);
            } else if is_told {
                leaf.say(LOCKED, DIM);
            } else if self.world.is_alone() {
                // С сервера в другие края не летают, зато письмо приходит само, на любом рейсе.
                let words = "Это письмо само залетит в окно котолёта. Собери груз и лети!";
                leaf.say(self.lang.text(words), DIM);
                is_told = true;
            } else {
                let place = self.lang.quote(&land_word(self.lang, land));
                let words = "Этот кусочек — в терминале края {place}.";
                leaf.say(&self.lang.fill(words, &[("place", &place)]), DIM);
                is_told = true;
            }
            if !whole {
                leaf.gap();
            }
        }
        if whole {
            leaf.gap();
            leaf.say(&tales.letter_sign(land), GOLD);
            // Дали ему имя — и приписка уже другая.
            let twin = match self.twin_name() {
                Some(name) => tales.letter_thanks(land, &name),
                None => tales.letter_twin(land),
            };
            if let Some(twin) = twin {
                leaf.say(&twin, TWIN);
            }
            if self.is_shared() && self.letter_to_live(land.into()).is_some() {
                leaf.gap();
                leaf.say(self.lang.text(FROM_MENU), DIM);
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
        let has_gift = !self.gift_buttons(journal).is_empty();
        if lines.len() <= room && !has_gift {
            return (area, lines, room);
        }
        // Динамик и кнопки «дальше», «Моя песня», «Альбом» и «Открытка» стоят под последней строкой.
        (area, lines, plan.lines(tall - plan.turn.1 - 4))
    }

    /// Что стоит слева под страницей. Там, где читают, первым — динамик. С истории можно отправить другу песню, если в этом краю есть кого
    /// петь, и снимки из альбома, если они уже есть, а со страницы мира — открытку. Страницу «Кто есть кто» занимают котики.
    fn gift_buttons(&self, journal: &Journal) -> Vec<(Spot, Area)> {
        let has_album = self.album.borrow().count() > 0;
        let voice = [(Spot::Voice, "")].into_iter();
        let (offers, has_list): (Vec<_>, _) = match (journal.shelf, journal.row) {
            (Shelf::Letters, Some(CREW)) => return Vec::new(),
            (Shelf::Diary, Some(TALE)) => {
                let album = has_album.then_some((Spot::Album, ALBUM));
                let song = self.score_label().map(|words| (Spot::Song, words));
                (voice.chain(song).chain(album).collect(), true)
            }
            (Shelf::World, _) => (vec![(Spot::Card, CARD)], false),
            (Shelf::Letters, Some(row)) => {
                let letter = self.letter_to_live(row).filter(|_| !self.is_shared());
                let button = letter.map(|letter| (Spot::Relive(letter), RELIVE));
                (voice.chain(button).collect(), true)
            }
            (Shelf::Diary | Shelf::Letters, _) => (voice.collect(), true),
            (Shelf::Notes, _) => (voice.collect(), false),
            _ => return Vec::new(),
        };
        let plan = self.shelves();
        let Area(x, y, wide, tall) = plan.page(has_list);
        let (next, down) = plan.turn;
        // Динамик без слов и квадратный.
        let natural = |words| match words {
            "" => down,
            words => text::width(self.lang.text(words), plan.big) + 8 * plan.big,
        };
        let sizes: Vec<_> = offers.iter().map(|&(_, words)| natural(words)).collect();
        // Справа место для «Дальше». Вместе не поместились — уступает кнопка, чьё название бывает длинным.
        let taken: i32 = sizes.iter().map(|size| size + GAP).sum();
        let over = (taken + next - wide).max(0);
        let mut left = x;
        let places = offers.into_iter().zip(sizes).map(|((spot, _), size)| {
            let yields = matches!(spot, Spot::Song | Spot::Relive(_));
            let size = size - if yields { over } else { 0 };
            let area = Area(left, y + tall - down, size, down);
            left += size + GAP;
            (spot, area)
        });
        places.collect()
    }

    /// Всё, что можно нажать, и где оно.
    fn journal_spots(&self, journal: &Journal) -> Vec<(Spot, Area)> {
        let plan = self.shelves();
        let mut spots = plan.tabs(self.lang).0;
        let rows = self.journal_rows(journal);
        let count = rows.len();
        let rows = rows.iter().enumerate().filter(|(_, row)| row.is_open);
        spots.extend(rows.map(|(i, row)| (Spot::Row(row.id), plan.row(i, count))));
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
        spots.extend(self.gift_buttons(journal));
        let pictures = self.picture_area(journal);
        spots.extend(pictures.map(|area| (Spot::Pictures, area)));
        spots.extend(self.crew_spots(journal));
        spots.push((Spot::Close, plan.close));
        spots
    }

    /// Где на открытой странице кнопка альбома.
    #[cfg(test)]
    pub(super) fn album_key(&self) -> Option<(i32, i32)> {
        let spots = self.journal_spots(self.journal.as_ref()?);
        let button = spots.into_iter().find(|(spot, _)| *spot == Spot::Album);
        button.map(|(_, area)| area.middle())
    }

    fn journal_spot(&self, journal: &Journal) -> Option<Spot> {
        let at = self.cursor();
        let mut spots = self.journal_spots(journal).into_iter();
        spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot)
    }

    pub(super) fn journal_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.journal_spots(self.journal.as_ref()?))
    }

    /// Письмо в этой строке списка, если оно сложено и в него уже можно войти.
    fn letter_to_live(&self, row: usize) -> Option<Chapter> {
        let is_whole = row < CREW && self.world.diary.is_whole(row as u8);
        let land = Biome::ALL.get(row + 1).filter(|_| is_whole)?;
        Chapter::of_letter(*land)
    }

    /// Нажали в журнале. Ответ — просьба войти в письмо.
    pub(super) fn press_journal(&mut self) -> Option<Wish> {
        let journal = self.journal.as_ref()?;
        if let Some(Spot::Relive(letter)) = self.journal_spot(journal) {
            self.journal = None;
            self.chirp(1.2);
            return Some(Wish::Relive(letter));
        }
        self.leaf_journal();
        None
    }

    fn leaf_journal(&mut self) {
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
            Some(Spot::Song) => return self.open_score(),
            Some(Spot::Album) => return self.open_album(),
            Some(Spot::Card) => return self.open_postcard(),
            Some(Spot::Voice) => self.learnt = Some(self.flip_voice()),
            // О нём просят игру: [`Self::press_journal`].
            Some(Spot::Relive(_)) => (),
            Some(Spot::Pictures | Spot::Friend(_)) => {
                // Палец мог начать листать: нажмётся, когда его отпустят.
                journal.drag = Some(Drag {
                    tapped: spot,
                    ..Drag::new(Pane::Page, at.1, None)
                });
                self.journal = Some(journal);
                return;
            }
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
            Some(Spot::Row(row)) => {
                (journal.row, journal.first, journal.age) = (Some(row), 0, 0.);
            }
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
        match tap.as_ref().and_then(|drag| drag.tapped) {
            Some(Spot::Friend(role)) => return self.ring_friend(role),
            Some(_) => {
                if let Some(journal) = self.journal.take() {
                    self.open_pictures(&journal);
                }
                return;
            }
            None => (),
        }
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
        let mut tabs = self.shelves().tabs(self.lang).0.into_iter();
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
                Shelf::Diary if journal.row == Some(TALE) => "Журнал котика",
                _ => "Дневник Первой семёрки",
            };
            canvas.label(x + 8, y + 10, 1, self.lang.text(title), crate::title::MINT);
            let (count, ink) = match journal.shelf {
                Shelf::Farm => self.count_calls(),
                _ => (self.journal_count(journal), DIM),
            };
            let right = plan.close.0 - 10 - text::width(&count, 1);
            canvas.label(right, y + 10, 1, &count, ink);
            let way = match (self.device, journal.shelf) {
                // Это уже кнопки геймпада: менять их подписи незачем.
                (Device::Gamepad, _) => {
                    let way = "Крестовина - выбрать. A - открыть. LB и RB - полки. B - закрыть";
                    self.lang.text(way).into()
                }
                (_, Shelf::Farm) => {
                    self.tell("ЛКМ - показать дорогу. Колесо - листать. J - закрыть")
                }
                _ => self.tell("ЛКМ - открыть. Колесо - листать. J - закрыть"),
            };
            canvas.label(x + 8, y + tall - 13, 1, &way, DIM);
        }
        let mouse = self.cursor();
        let is_hot = |area: Area| self.is_hot() && area.holds(mouse);
        let rows = self.journal_rows(journal);
        for (i, row) in rows.iter().enumerate() {
            let area = plan.row(i, rows.len());
            let Area(x, y, _, tall) = area;
            self.draw_list_row(
                canvas,
                area,
                journal.row == Some(row.id),
                row.is_open && is_hot(area),
            );
            let ink = match row.id {
                TALE if journal.shelf == Shelf::Diary => GOLD,
                _ if row.is_open => TEXT,
                _ => DIM,
            };
            let line = y + (tall - 7 * plan.big) / 2;
            canvas.label(
                x + 6,
                line,
                plan.big,
                &text::cut_words(&row.words, plan.letters()),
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
        let (_, tab_big) = plan.tabs(self.lang);
        for (spot, area) in self.journal_spots(journal) {
            let Area(x, y, wide, tall) = area;
            let words = match spot {
                Spot::Shelf(shelf) => {
                    let on = shelf == journal.shelf;
                    crate::title::toggle(canvas, (x, y, wide, tall), on, is_hot(area));
                    canvas.centred(area, tab_big, self.lang.text(shelf.name()), TEXT);
                    if shelf == Shelf::Farm && !on && self.world.calls.count() > 0 {
                        let dot = 3 * plan.big;
                        canvas.rect(x + wide - dot - 2, y + 2, dot, dot, farm::ASKS);
                    }
                    None
                }
                Spot::Row(_) | Spot::Pictures | Spot::Friend(_) => None,
                Spot::Voice => {
                    self.draw_push(canvas, (area, 1), "", (CELL, EDGE), true);
                    let place = ([x, y, wide, tall], plan.big * 3 / 2);
                    let inks = [crate::title::MINT, TEXT];
                    self.draw_voice_sign(canvas, place, inks);
                    None
                }
                Spot::Turn => {
                    let (_, lines, shown) = self.journal_page(journal);
                    let is_last = journal.first + shown >= lines.len();
                    Some(self.lang.text(if is_last {
                        "В начало"
                    } else {
                        "Дальше"
                    }))
                }
                Spot::Schemes => Some(plan.schemes(self.lang)),
                Spot::Song => self.score_label().map(|words| self.lang.text(words)),
                Spot::Album => Some(self.lang.text(ALBUM)),
                Spot::Card => Some(self.lang.text(CARD)),
                Spot::Relive(_) => Some(self.lang.text(RELIVE)),
                Spot::Close => Some("×"),
            };
            if let Some(words) = words {
                let (big, words) = match spot {
                    Spot::Schemes => (tab_big, words.into()),
                    // «To the start» длиннее, чем «В начало».
                    _ => text::squeeze(words, plan.big, wide - 4),
                };
                self.draw_push(canvas, (area, big), &words, (CELL, EDGE), true);
            } else if self.window.steered && area.holds(mouse) {
                canvas.steered(area);
            } else if spot == Spot::Pictures && is_hot(area) {
                // Их тоже нажимают.
                canvas.border(x - 1, y - 1, wide + 2, tall + 2, crate::title::MINT);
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
                let Area(x, y, wide, tall) = plan.row(land.into(), CREW + 1);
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
            Shelf::World => {
                let day = self.world.clock.day.to_string();
                return self.lang.fill("День {n}", &[("n", &day)]);
            }
            _ => (),
        }
        let diary = &self.world.diary;
        let chapters = diary.pages();
        let chapters = chapters.filter(|page| matches!(page, Page::Chapter(_)));
        let (read, all) = (chapters.count(), journal.tales.chapters.len());
        let (read, all) = (read.to_string(), all.to_string());
        if diary.has_letters() {
            let whole = (0..LETTER_COUNT).filter(|&land| diary.is_whole(land));
            let (whole, letters) = (whole.count().to_string(), LETTER_COUNT.to_string());
            let words = "Глав {read}/{all} · писем {whole}/{letters}";
            let slots = [
                ("read", &read),
                ("all", &all),
                ("whole", &whole),
                ("letters", &letters),
            ];
            self.lang
                .fill(words, &slots.map(|(name, value)| (name, value.as_str())))
        } else {
            let notes = self.own_notes().len().to_string();
            let words = "Глав {read}/{all} · записок {notes}";
            let slots = [("read", &read), ("all", &all), ("notes", &notes)];
            self.lang
                .fill(words, &slots.map(|(name, value)| (name, value.as_str())))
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
            let mut left = x + line.inset;
            if let Some(heading) = line.emblem {
                let side = Heading::CELLS;
                let corner = Vec2::new(x.into(), (top + (7 * plan.big - side) / 2).into());
                let mut sketch = canvas::Canvas::default();
                heading.draw(&mut sketch, corner, 1.);
                canvas.sketch(&sketch.list);
                left += side + 4;
            }
            canvas.label(left, top, plan.big, &line.words, line.ink);
            // Ряд вещей и картинка дела выше строки: их видно, пока видна и следующая.
            if row + 1 < shown as i32 {
                if let Some(token) = line.token {
                    self.draw_token(canvas, token, (x, top), plan.big);
                }
                self.draw_things(canvas, (x, top), &line.things);
                if let Some(lands) = line.birds {
                    self.draw_find_birds(canvas, (x, top), lands);
                }
            }
        }
        self.draw_pictures(canvas, journal);
        self.draw_crew(canvas, journal);
        self.draw_scraps(canvas, journal);
    }
}

/// Имя края, где лежит это письмо. Дома писем нет, поэтому края считают со второго.
fn letter_land(land: u8) -> &'static str {
    crate::atlas::name(Biome::ALL[usize::from(land) + 1])
}

/// То же на языке игрока. На карте имя пишут заглавными, а словарь знает его, как в предложении:
/// «Грибной лес».
fn land_word(lang: Lang, land: u8) -> String {
    if lang == Lang::default() {
        return letter_land(land).into();
    }
    let name = letter_land(land).to_lowercase();
    let mut letters = name.chars();
    let first = letters.next().into_iter().flat_map(char::to_uppercase);
    let key: String = first.chain(letters).collect();
    lang.text(&key).into()
}
