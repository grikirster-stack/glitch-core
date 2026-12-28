//! Тетрадь схем (scripts/ui/scheme_book.gd): на странице чертёж «что куда ставить», шаги и нужные блоки. «Построить
//! по схеме» зовёт призрак, который ведёт лапу котика, — engine/src/world/ghost.rs. Сами страницы —
//! engine/src/scheme/pages.rs.
mod draw;
mod layout;
#[cfg(test)]
mod tests;

use super::{steer::nearest, Area, Scene, SWIPE, TOLD};
use crate::screen::Device;
use layout::{Key, Leaf, List, Sheet};
use mur_glitch_core::{
    scheme::{Scheme, PAGES},
    world::Command,
    worldgen::Cell,
};

/// Задание Звездочёта стоит в начале своей строки (`page_line`).
const ORDER: &str = "★ Задание Звездочёта: собери у обсерватории.";
/// Палец проехал вбок дальше — перевернул страницу.
const FLIP: i32 = 40;

/// Тетрадь, пока она открыта. Страницу [`Scene`] помнит и потом.
pub(in crate::scene) struct SchemeBook {
    scheme: Scheme,
    /// С какого ряда виден список.
    first: usize,
    /// На телефоне список открыт вместо страницы.
    is_listing: bool,
    drag: Option<Drag>,
    /// Что ответил мир и сколько секунд этому ещё висеть.
    told: Option<(String, f64)>,
}

/// Палец на тетради.
struct Drag {
    /// Где его прижали и на сколько рядов он уже пролистал.
    from: (i32, i32),
    turned: i32,
    /// Что под ним. Отпустили, не листая, — это и нажали.
    key: Option<Key>,
}

impl SchemeBook {
    /// Прошло столько секунд: ответ гаснет.
    pub(super) fn step(&mut self, seconds: f64) {
        if let Some((_, left)) = &mut self.told {
            *left -= seconds;
        }
        self.told.take_if(|(_, left)| *left <= 0.);
    }
}

/// Страница задания Звездочёта.
fn order_page() -> usize {
    PAGES.iter().position(|page| page.is_quest).unwrap_or(0)
}

impl Scene {
    pub(in crate::scene) fn toggle_schemes(&mut self) {
        if self.schemes.is_some() {
            self.close_window();
        } else {
            self.open_schemes();
        }
    }

    /// Открыть тетрадь там, где её закрыли. Пока Звездочёт ждёт кодовый замок — сразу на нём.
    pub(in crate::scene) fn open_schemes(&mut self) {
        if self.world.lock_order() == Some(false) {
            self.scheme_page = order_page();
        }
        self.show_schemes();
    }

    /// Подсмотреть схему, которая работает у соседа по ярмарке.
    pub(in crate::scene) fn peek_scheme(&mut self, cell: Cell) {
        if let Some(page) = self.world.neighbor_scheme(cell) {
            self.scheme_page = page;
            self.show_schemes();
        }
    }

    fn show_schemes(&mut self) {
        self.resume();
        self.end_touch();
        self.schemes = Some(SchemeBook {
            scheme: PAGES[self.scheme_page].scheme(),
            first: 0,
            is_listing: false,
            drag: None,
            told: None,
        });
        self.reveal_scheme(self.scheme_page);
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.steer_schemes((0, 0));
        }
    }

    /// Открыть эту страницу. Её строка в списке видна.
    fn show_scheme(&mut self, page: usize) {
        self.scheme_page = page;
        if let Some(book) = &mut self.schemes {
            book.scheme = PAGES[page].scheme();
        }
        self.reveal_scheme(page);
    }

    /// Соседняя страница. За первой и последней ничего нет.
    pub(super) fn turn_scheme(&mut self, step: i32) {
        let page = self.scheme_page as i32 + step;
        if let Some(page) = usize::try_from(page)
            .ok()
            .filter(|&page| page < PAGES.len())
        {
            self.show_scheme(page);
            self.chirp(1.2);
        }
    }

    /// Прокрутить список так, чтобы страница была в нём видна.
    fn reveal_scheme(&mut self, page: usize) {
        let Some(List { columns, shown, .. }) = self.scheme_list() else {
            return;
        };
        if let Some(book) = &mut self.schemes {
            let row = page / columns;
            book.first = book.first.clamp((row + 1).saturating_sub(shown), row);
        }
    }

    /// Закрыть список, открытый вместо страницы. `false` — его нет.
    pub(super) fn fold_schemes(&mut self) -> bool {
        let book = self.schemes.as_mut();
        book.is_some_and(|book| std::mem::take(&mut book.is_listing))
    }

    fn is_listing(&self) -> bool {
        self.schemes.as_ref().is_some_and(|book| book.is_listing)
    }

    fn scheme_list(&self) -> Option<List> {
        self.scheme_sheet(self.schemes.as_ref()?).list
    }

    /// Что написано на открытой странице.
    fn scheme_leaf(&self, book: &SchemeBook) -> Leaf {
        let (world, scheme) = (&self.world, &book.scheme);
        let is_asked = PAGES[self.scheme_page].is_quest && world.lock_order() == Some(false);
        let line = match (is_asked, self.phone) {
            (true, false) => format!("{ORDER} {}", scheme.line),
            // Пальцу буквы нужны крупные, и обе фразы не влезут.
            (true, true) => ORDER.into(),
            _ => scheme.line.clone(),
        };
        let needs = scheme.needs(&world.catalog).into_iter();
        let needs = needs.map(|(item, count)| {
            // В мастерской блоки даром.
            let is_enough = world.is_workshop() || world.bag.count_of(item) >= count;
            (item, count, is_enough)
        });
        let build = if world.is_workshop() {
            "Поставить схему"
        } else {
            "Построить по схеме"
        };
        let mut deeds = vec![(Key::Build, build)];
        if world.ghost_of(world.seated()).is_some() {
            deeds.push((Key::Drop, "Убрать призрак"));
        }
        let labels = self.labels();
        let title = match &book.told {
            // На телефоне строки внизу нет.
            Some((told, _)) if self.phone => told.clone(),
            _ => format!("{}. {}", self.scheme_page + 1, scheme.title),
        };
        Leaf {
            title,
            line: labels.line(&line),
            steps: scheme.steps.iter().map(|step| labels.line(step)).collect(),
            needs: needs.collect(),
            tip: labels.line(&world.scheme_tip(scheme).unwrap_or_default()),
            deeds,
        }
    }

    /// Тетрадь, разложенная по кадру.
    fn scheme_sheet(&self, book: &SchemeBook) -> Sheet {
        let (first, pages) = (book.first, PAGES.len());
        if !self.phone {
            Sheet::desk(self.shape, &self.scheme_leaf(book), first, pages)
        } else if book.is_listing {
            Sheet::listed(self.shape, first, pages)
        } else {
            Sheet::page(self.shape, &self.scheme_leaf(book))
        }
    }

    /// Что под мышью, пальцем или в рамке.
    fn scheme_key(&self) -> Option<(Key, Area)> {
        let sheet = self.scheme_sheet(self.schemes.as_ref()?);
        let mut keys = sheet.keys.into_iter();
        keys.find(|(_, area)| area.holds(self.pointer))
    }

    pub(super) fn press_schemes(&mut self) {
        let key = self.scheme_key().map(|(key, _)| key);
        if self.device != Device::Touch {
            let sheet = self.schemes.as_ref().map(|book| self.scheme_sheet(book));
            // Мимо окна — закрыть его.
            let is_aside = sheet.is_some_and(|sheet| !sheet.frame.holds(self.pointer));
            return self.push_scheme(key.or(is_aside.then_some(Key::Close)));
        }
        // Палец мог начать листать: нажмём, когда его отпустят.
        if let Some(book) = &mut self.schemes {
            book.drag = Some(Drag {
                from: self.pointer,
                turned: 0,
                key,
            });
        }
    }

    fn push_scheme(&mut self, key: Option<Key>) {
        let (Some(key), Some(book)) = (key, &mut self.schemes) else {
            return;
        };
        match key {
            Key::Close => {
                self.close_window();
                self.chirp(0.9);
            }
            Key::Journal => self.open_journal(),
            Key::List => {
                book.is_listing = !book.is_listing;
                self.reveal_scheme(self.scheme_page);
                self.chirp(1.2);
            }
            Key::Back => self.turn_scheme(-1),
            Key::Next => self.turn_scheme(1),
            Key::Page(page) => {
                book.is_listing = false;
                self.show_scheme(page);
                self.chirp(1.2);
            }
            Key::Build => {
                // Призрак видно в мире.
                self.close_window();
                self.ask(Command::StartGhost(self.scheme_page));
                self.chirp(1.35);
            }
            Key::Drop => {
                self.ask(Command::DropGhost);
                self.chirp(0.85);
            }
        }
    }

    /// Мир ответил. Окно ещё открыто — строка встаёт в него.
    pub(in crate::scene) fn tell_schemes(&mut self, command: &Command, lines: Vec<String>) {
        self.touched = true;
        match &mut self.schemes {
            Some(book) if *command == Command::DropGhost => {
                book.told = Some((lines.join(" "), TOLD));
            }
            _ => lines.into_iter().for_each(|line| self.announce(line)),
        }
    }

    pub(super) fn slide_schemes(&mut self) {
        let Some(list) = self.scheme_list() else {
            return;
        };
        let step = list.area.3 / list.shown as i32;
        let Some(drag) = self.schemes.as_mut().and_then(|book| book.drag.as_mut()) else {
            return;
        };
        let way = drag.from.1 - self.pointer.1;
        let rows = if way.abs() < SWIPE { 0 } else { way / step };
        let more = rows - std::mem::replace(&mut drag.turned, rows);
        self.scroll_scheme_list(more);
    }

    /// Палец отпустили: он нажал, перевернул страницу или просто листал список.
    pub(super) fn release_schemes(&mut self) {
        let Some(drag) = self.schemes.as_mut().and_then(|book| book.drag.take()) else {
            return;
        };
        let (right, down) = (self.pointer.0 - drag.from.0, self.pointer.1 - drag.from.1);
        let is_page = !self.is_listing();
        if drag.turned == 0 && right.abs().max(down.abs()) < SWIPE {
            self.push_scheme(drag.key);
        } else if is_page && right.abs() >= FLIP && right.abs() > 2 * down.abs() {
            self.turn_scheme(-right.signum());
        }
    }

    /// Колесо над списком листает его, а в стороне — страницы.
    pub(super) fn scroll_schemes(&mut self, rows: i32) {
        let list = self.scheme_list();
        if list.is_some_and(|list| list.area.holds(self.pointer)) {
            self.scroll_scheme_list(rows);
        } else {
            self.turn_scheme(rows.signum());
        }
    }

    fn scroll_scheme_list(&mut self, rows: i32) {
        let Some(list) = self.scheme_list() else {
            return;
        };
        if let Some(book) = &mut self.schemes {
            let last = list.all.saturating_sub(list.shown);
            book.first = book.first.saturating_add_signed(rows as isize).min(last);
        }
    }

    /// Рамка на шаг. По списку она ходит вместе со страницей, а за его краем список листается. `(0, 0)` — встать,
    /// где открыто.
    pub(super) fn steer_schemes(&mut self, (right, down): (i32, i32)) {
        let Some(book) = &self.schemes else {
            return;
        };
        let (sheet, is_listing) = (self.scheme_sheet(book), book.is_listing);
        let now = self.scheme_key().filter(|_| self.window.steered);
        let next = match (sheet.list, now) {
            (Some(_), None) => Some(self.scheme_page),
            (None, None) => return self.frame_scheme(sheet.area(Key::Build)),
            (Some(list), Some((Key::Page(page), _))) => {
                let columns = list.columns as i32;
                let is_inside = (0..columns).contains(&(page as i32 % columns + right));
                let next = page as i32 + right + down * columns;
                let next = usize::try_from(next).ok().filter(|_| is_inside);
                next.filter(|&next| next < PAGES.len())
            }
            _ => None,
        };
        if let Some(page) = next {
            if is_listing {
                self.reveal_scheme(page);
            } else if page != self.scheme_page {
                self.show_scheme(page);
                self.chirp(1.2);
            }
            let sheet = self.schemes.as_ref().map(|book| self.scheme_sheet(book));
            return self.frame_scheme(sheet.and_then(|sheet| sheet.area(Key::Page(page))));
        }
        let from = now.map(|(_, area)| area);
        // С краёв списка вверх и вниз идти некуда: рамка остаётся в нём.
        let is_edge = down != 0 && matches!(now, Some((Key::Page(_), _))) && !is_listing;
        let ahead = from.filter(|_| !is_edge);
        let ahead = ahead.and_then(|from| nearest(from, (right, down), sheet.keys));
        let ahead = match ahead {
            // В список возвращаются на открытую страницу.
            Some((Key::Page(_), _)) if !is_listing => {
                self.reveal_scheme(self.scheme_page);
                let sheet = self.schemes.as_ref().map(|book| self.scheme_sheet(book));
                sheet.and_then(|sheet| sheet.area(Key::Page(self.scheme_page)))
            }
            ahead => ahead.map(|(_, area)| area),
        };
        if ahead.is_some() {
            self.frame_scheme(ahead);
        }
    }

    fn frame_scheme(&mut self, area: Option<Area>) {
        if let Some(area) = area {
            self.pointer = area.middle();
            self.window.steered = true;
        }
    }

    /// Название страницы в списке: у задания Звездочёта — звезда, а сделал его — галочка.
    fn scheme_title(&self, page: usize) -> String {
        let mark = match self.world.lock_order().filter(|_| PAGES[page].is_quest) {
            Some(false) => " ★",
            Some(true) => " ✓",
            None => "",
        };
        format!("{}. {}{mark}", page + 1, PAGES[page].title)
    }
}
