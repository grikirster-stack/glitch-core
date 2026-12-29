//! Доска хозяйства (`FarmBoard.build` из scripts/world/farm_board.gd): кто работает, кто стоит и почему,
//! чего ждут покупатели и другие края, сколько рыбок пришло за смену. Строки «?» зовут хозяина: без его лап
//! там дело не сдвинется. Сама доска ничего не считает, она читает постройки котика, его книгу рыбок и книгу
//! ярмарки.

mod clockwork;
mod crew;
mod fair;
mod goods;
mod raid;
mod trade;
mod water;
mod worms;

pub use fair::Rank;

use super::{
    household::Ledger,
    market::{self, hearts_left},
    words::{fishes, plural, shifts, steps},
    Cell, GameWorld, Stall, Work,
};
use crate::{body::cell_of, catalog::Item, state::State, terrain::Biome, world::FairAct};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

const START: &str = "Хозяйства пока нет. Это доска управляющего: когда появятся работники, прилавок или \
                     почта, здесь будет видно, кто чем занят, где затор и сколько рыбок принёс день.";
const FISHING: &str =
    "Удочка у воды ловит рыбки. Рыба в озере растёт сама, но выловишь всю — ждать \
                       придётся долго.";
/// Ближе стольких клеток зовущего и так видно.
const NEAR: i32 = 4;

/// Значок строки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Mark {
    Works,
    /// Ждёт своего часа, делать ничего не надо.
    Waits,
    Sleeps,
    /// Нужна лапа хозяина.
    Asks,
    /// Просто сведения.
    Tells,
}

/// Что делает строка-кнопка: покупает за рыбок из копилок или решает дела ярмарки.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Deal {
    /// Научить работника с таким именем до такой звезды. По имени, а не по месту: он мог перейти.
    Lesson {
        name: u8,
        stars: u8,
    },
    /// Праздник двора.
    Feast,
    Fair(FairAct),
}

/// Что знаком в книге товаров: товар или край.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Entry {
    Ware(Item),
    Land(Biome),
}

/// Отметка в книге товаров.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Stamp {
    /// Товар уже покупали, а краю улетала посылка.
    Done,
    Open,
    /// Откроется со звездой прилавка.
    Locked,
}

/// Строка доски.
#[derive(Clone, Debug, PartialEq)]
pub struct Row {
    pub icon: Option<Item>,
    pub name: String,
    pub text: String,
    pub mark: Mark,
    /// Число у правого края.
    pub count: String,
    /// Где постройка. `None` — места нет.
    pub cell: Option<Cell>,
    /// Как назвать постройку, когда строка не о ней самой, а о вещи.
    pub place: Option<String>,
    /// Почему зовёт, если в словах есть счёт: иначе каждая новая рыбка была бы новым зовом.
    pub why: Option<&'static str>,
    /// Звенит не чаще раза в день.
    pub is_daily: bool,
    pub deal: Option<Deal>,
    /// Ряд значков книги товаров.
    pub strip: Vec<(Entry, Stamp)>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Section {
    pub title: &'static str,
    pub note: String,
    pub rows: Vec<Row>,
}

/// Тон строки итога.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Tone {
    /// Рядом со звёздами прилавка.
    Stars,
    Plain,
    Works,
    Asks,
    Dim,
    Gold,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Board {
    /// Хозяйства ещё нет: вместо строк — с чего оно начинается.
    pub is_empty: bool,
    /// Звёзд у прилавка. Ноль — прилавка нет.
    pub stars: usize,
    pub summary: Vec<(Tone, String)>,
    /// Кнопка над разделами: вступить в ярмарку. `None` — двор уже на ней, или ярмарки тут не бывает.
    pub door: Option<Row>,
    pub sections: Vec<Section>,
}

/// Постройки котика слева направо.
struct Yard {
    /// Рабочие места. Прилавок и ящик заказа — когда за ними есть кому стоять.
    places: Vec<usize>,
    pails: Vec<usize>,
    boxes: Vec<usize>,
    homes: Vec<usize>,
    consoles: Vec<usize>,
    buds: Vec<usize>,
    /// Прилавок и площадка, которые работают, а нет таких — первые.
    stall: Option<usize>,
    pad: Option<usize>,
    /// Сколько мест с работником.
    hired: usize,
}

impl Row {
    fn new(icon: Item, name: impl Into<String>, text: impl Into<String>, mark: Mark) -> Self {
        Self {
            icon: Some(icon),
            name: name.into(),
            mark,
            ..Self::tip(text)
        }
    }

    /// Подсказка: ни о какой постройке.
    fn tip(text: impl Into<String>) -> Self {
        Self {
            icon: None,
            name: String::new(),
            text: text.into(),
            mark: Mark::Tells,
            count: String::new(),
            cell: None,
            place: None,
            why: None,
            is_daily: false,
            deal: None,
            strip: Vec::new(),
        }
    }

    /// Строка-кнопка, без значка вещи.
    fn button(name: String, text: String, deal: Option<Deal>) -> Self {
        Self {
            name,
            deal,
            ..Self::tip(text)
        }
    }

    fn at(self, cell: Cell) -> Self {
        Self {
            cell: Some(cell),
            ..self
        }
    }

    /// Говорит ли строка, в какой это стороне: так находят зовущего и двор соседа по ярмарке.
    pub fn shows_way(&self) -> bool {
        self.mark == Mark::Asks || self.icon.is_none() && self.cell.is_some()
    }

    /// Как назвать дорогу к ней: «Уголёк · корзина» — «Уголёк», «Горам» на почте — «Ракета».
    pub fn title(&self) -> &str {
        let name = || self.name.split(" · ").next().unwrap_or_default();
        self.place.as_deref().unwrap_or_else(name)
    }

    /// Кто зовёт и почему. От того, где котик, не зависит.
    pub fn call_key(&self) -> String {
        let Cell { x, y } = self.cell.unwrap_or(Cell { x: -1, y: -1 });
        let why = self.why.unwrap_or(&self.text);
        format!("{x},{y}|{}|{why}", self.name)
    }
}

impl Section {
    fn new(title: &'static str, note: impl Into<String>, rows: Vec<Row>) -> Self {
        Self {
            title,
            note: note.into(),
            rows,
        }
    }
}

impl Board {
    /// Кто зовёт хозяина: строки «?».
    pub fn calls(&self) -> impl Iterator<Item = &Row> {
        let rows = self.sections.iter().flat_map(|section| &section.rows);
        rows.filter(|row| row.mark == Mark::Asks)
    }
}

impl Yard {
    fn is_empty(&self) -> bool {
        let built = [
            &self.places,
            &self.pails,
            &self.boxes,
            &self.homes,
            &self.consoles,
            &self.buds,
        ];
        built.iter().all(|built| built.is_empty()) && self.stall.is_none() && self.pad.is_none()
    }
}

/// «+9 рыбок: прилавок 4, рыбалка 5 · зарплата −2 · потери в копилках −1».
fn fish_line([stall, mail, catch, pay, lost]: [i64; 5], raid: i64) -> String {
    let sources = [("прилавок", stall), ("почта", mail), ("рыбалка", catch)];
    let sources = sources.into_iter().filter(|(_, count)| *count > 0);
    let sources: Vec<String> = sources
        .map(|(from, count)| format!("{from} {count}"))
        .collect();
    let income = stall + mail + catch;
    let mut words = match income {
        1.. => format!("+{}: {}", fishes(income as i32), sources.join(", ")),
        _ => "рыбок не пришло".to_owned(),
    };
    if pay > 0 {
        words += &format!(" · зарплата −{pay}");
    }
    if lost + raid > 0 {
        words += &format!(" · потери в копилках −{}", lost + raid);
    }
    words
}

impl GameWorld {
    pub(in crate::world) fn is_mine(&self, i: usize) -> bool {
        let work = &self.buildings[i].work;
        let is_farm = matches!(
            work,
            Work::Place(_) | Work::Pail(_) | Work::Mail(_) | Work::Bud(_) | Work::Burrow(_)
        );
        is_farm && self.owner(i) == Some(self.uid)
    }

    /// Всё, что котик построил для хозяйства (`FarmBoard.own`).
    fn yard(&self) -> Yard {
        let mut built: Vec<usize> = (0..self.buildings.len())
            .filter(|&i| self.is_mine(i))
            .collect();
        built.sort_by_key(|&i| {
            let Cell { x, y } = self.buildings[i].cell;
            (x, y)
        });
        let pick = |fits: &dyn Fn(usize) -> bool| -> Vec<usize> {
            built.iter().copied().filter(|&i| fits(i)).collect()
        };
        let has_worker = |i: usize| {
            self.workplace(i)
                .is_some_and(|place| place.worker.is_some())
        };
        let is_counter = |i: usize| self.stall(i).is_some() || self.buildings[i].orders().is_some();
        let places = pick(&|i| self.workplace(i).is_some() && (has_worker(i) || !is_counter(i)));
        let stalls = pick(&|i| self.stall(i).is_some());
        let pads = pick(&|i| self.mail_pad(i).is_some());
        let opens = |&i: &usize| self.stall(i).is_some_and(Stall::is_hiring);
        let flies = |&i: &usize| self.mail_pad(i).is_some_and(|pad| pad.is_open());
        Yard {
            hired: places.iter().filter(|&&i| has_worker(i)).count(),
            places,
            pails: pick(&|i| self.pail(i).is_some()),
            boxes: pick(&|i| self.buildings[i].orders().is_some()),
            homes: pick(&|i| self.burrow(i).is_some()),
            consoles: self.known_consoles(),
            buds: pick(&|i| matches!(self.buildings[i].work, Work::Bud(_))),
            stall: stalls
                .iter()
                .copied()
                .find(opens)
                .or(stalls.first().copied()),
            pad: pads.iter().copied().find(flies).or(pads.first().copied()),
        }
    }

    /// Доска хозяйства такой, какая она сейчас.
    pub fn farm_board(&self) -> Board {
        let (yard, ruins) = (self.yard(), self.ruins_section());
        let fair = self.fair_section(&yard);
        if yard.is_empty() {
            let stall = self.stall_how();
            let start = [
                ("РАБОТНИКИ", self.crew_how()),
                ("ПРИЛАВОК", stall.as_str()),
                ("ПОЧТА", trade::MAIL_HOW),
                ("РЫБА", FISHING),
            ];
            // Где червей нет, приручать некого.
            let has_worms = self.is_workshop() || self.rules().worms;
            let worms = has_worms.then_some(("ЧЕРВИ", worms::HOW));
            let start = start.into_iter().chain(worms);
            let tips = start.map(|(title, how)| Section::new(title, "", vec![Row::tip(how)]));
            let ruins = Some(ruins).filter(|ruins| !ruins.rows.is_empty());
            return Board {
                is_empty: true,
                stars: 0,
                summary: vec![(Tone::Dim, START.to_owned())],
                door: self.fair_door(),
                sections: fair.into_iter().chain(ruins).chain(tips).collect(),
            };
        }
        let sections = [
            fair,
            Some(ruins),
            Some(self.crew_section(&yard)),
            (!yard.boxes.is_empty()).then(|| self.orders_section(&yard.boxes)),
            Some(self.cabins_section(&yard.boxes)),
            Some(self.stock_section()),
            Some(self.pails_section(&yard)),
            Some(self.stall_section(yard.stall)),
            Some(self.mail_section(yard.pad)),
            Some(self.book_section(&yard)),
            Some(self.waters_section(&yard.places)),
            Some(self.worms_section(&yard.homes)),
            Some(self.consoles_section(&yard.consoles)),
            Some(self.buds_section(&yard.buds)),
        ];
        let sections = sections.into_iter().flatten();
        let sections: Vec<Section> = sections
            .filter(|section| !section.rows.is_empty())
            .collect();
        let mut board = Board {
            is_empty: false,
            stars: yard
                .stall
                .and_then(|i| self.stall(i))
                .map_or(0, |stall| market::stars(stall.hearts)),
            summary: Vec::new(),
            door: self.fair_door(),
            sections,
        };
        board.summary = self.farm_summary(&yard, &board);
        board
    }

    /// Итог над разделами: звёзды, рыбки этой смены, где затор, копилки и прошлая смена.
    fn farm_summary(&self, yard: &Yard, board: &Board) -> Vec<(Tone, String)> {
        let mut out = Vec::new();
        if let Some(stall) = yard.stall.and_then(|i| self.stall(i)) {
            let words = hearts_left(stall.hearts).map_or(
                "все звёзды твои".to_owned(),
                |left| {
                    let hearts = plural(left, ["сердечко", "сердечка", "сердечек"]);
                    format!("ещё {left} {hearts}")
                },
            );
            out.push((Tone::Stars, words));
        }
        let farm = self.household(self.uid);
        let ledger = farm.map_or(Ledger::default(), |farm| farm.ledger_on(self.clock.day));
        let today = fish_line(ledger.now, ledger.raid_now);
        out.push((Tone::Plain, format!("Сегодня: {today}")));
        let calls: Vec<&Row> = board.calls().collect();
        if calls.is_empty() {
            let words = "Заторов нет: хозяйство работает само";
            out.push((Tone::Works, words.to_owned()));
        } else {
            out.push((Tone::Asks, format!("Нужна твоя лапа: {}", calls.len())));
            let names = calls.iter().map(|row| format!("? {}", row.name));
            out.extend(names.map(|name| (Tone::Asks, name)));
        }
        if let Some(&first) = yard.pails.first() {
            let kept = yard.pails.iter().filter_map(|&i| self.pail(i));
            let kept = fishes(kept.map(|pail| pail.fish).sum());
            let lasts = self.shifts_left(first).filter(|_| yard.hired > 0);
            let lasts = lasts.map_or(String::new(), |left| match left {
                0 => " — на смену работникам мало".to_owned(),
                _ => format!(" — работникам на {}", shifts(left)),
            });
            out.push((Tone::Plain, format!("В копилках {kept}{lasts}")));
        }
        let yesterday = fish_line(ledger.was, ledger.raid_was);
        out.push((Tone::Dim, format!("Вчера: {yesterday}")));
        if let Some(best) = farm.map(|farm| farm.best).filter(|&best| best > 0) {
            let best = fishes(best as i32);
            out.push((Tone::Gold, format!("Рекорд дня: +{best} после зарплат")));
        }
        out
    }

    /// Где зовущий, если смотреть от котика: «← 14 шагов», «рядом». `None` — места у строки нет.
    pub fn call_way(&self, row: &Row) -> Option<String> {
        let to = row.cell?;
        let (x, y) = cell_of(self.hero.position);
        let (dx, dy) = (to.x - x, to.y - y);
        if dx.abs().max(dy.abs()) < NEAR {
            return Some("рядом".to_owned());
        }
        let arrow = match (dx.abs() >= dy.abs(), dx < 0, dy < 0) {
            (true, true, _) => "←",
            (true, false, _) => "→",
            (false, _, true) => "↑",
            (false, _, false) => "↓",
        };
        Some(format!("{arrow} {}", steps(dx.abs() + dy.abs())))
    }
}
