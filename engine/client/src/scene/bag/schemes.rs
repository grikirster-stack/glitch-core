//! Тетрадь схем (scripts/ui/scheme_book.gd): на странице чертёж «что куда ставить», шаги и нужные блоки. «Построить
//! по схеме» зовёт призрак, который ведёт лапу котика, — engine/src/world/ghost.rs. Готовые страницы —
//! engine/src/scheme/pages.rs, за ними свои схемы (`own.rs`) и те, что котики положили в тетрадь этого мира.
mod advisor;
mod draw;
mod layout;
mod own;
#[cfg(test)]
mod tests;

use super::{press, steer::nearest, Area, Scene, Wish, SWIPE, TOLD};
use crate::{scene::name::Name, screen::Device};
pub(in crate::scene) use advisor::Advisor;
use layout::{Deed, Key, Leaf, List, Row, Sheet};
use mur_glitch_core::{
    scheme::{Draft, Scheme, PAGES},
    world::{work::words::plural, Advice, Command},
    worldgen::Cell,
};

/// Задание Звездочёта стоит в начале своей строки (`page_line`).
const ORDER: &str = "★ Задание Звездочёта: собери у обсерватории.";
/// Палец проехал вбок дальше — перевернул страницу.
const FLIP: i32 = 40;

/// Страница и которая она среди таких же: готовых, своих, из тетради этого мира. В таком порядке их и листают.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub(in crate::scene) enum Page {
    Ready(usize),
    Own(usize),
    Shared(usize),
}

impl Default for Page {
    fn default() -> Self {
        Self::Ready(0)
    }
}

impl Page {
    /// Страница, которую просит собрать Звездочёт.
    fn is_order(self) -> bool {
        matches!(self, Self::Ready(page) if PAGES[page].is_quest)
    }
}

/// Тетрадь, пока она открыта. Страницу [`Scene`] помнит и потом.
pub(in crate::scene) struct SchemeBook {
    scheme: Scheme,
    /// С какого ряда виден список.
    first: usize,
    /// На телефоне список открыт вместо страницы.
    is_listing: bool,
    drag: Option<Drag>,
    /// Что ответили мир или сама тетрадь и сколько секунд этому ещё висеть.
    told: Option<(String, f64)>,
    /// Имя, которое пишут своей схеме.
    pub(in crate::scene) name: Option<Name>,
    /// «Сейчас пригодится»: советы двору на миг, когда тетрадь открыли.
    advice: Vec<Advice>,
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

    /// Длинное висит дольше: его читают.
    fn say(&mut self, words: impl Into<String>) {
        let words = words.into();
        let seconds = TOLD.max(0.08 * words.chars().count() as f64);
        self.told = Some((words, seconds));
    }
}

impl Scene {
    pub(in crate::scene) fn toggle_schemes(&mut self) {
        if self.schemes.is_some() {
            self.close_window();
        } else {
            self.open_schemes();
        }
    }

    /// Открыть тетрадь там, где её закрыли. Пока Звездочёт ждёт кодовый замок — сразу на нём. Есть новый совет двору и
    /// призрака нет — на его странице: до «Пруд дышит» иначе двенадцать страниц. Сама она открывает совет один раз.
    pub(in crate::scene) fn open_schemes(&mut self) {
        let order = PAGES.iter().position(|page| page.is_quest);
        let first = self.world.scheme_advice().first().map(|advice| advice.page);
        let fresh = first.filter(|page| !self.has_ghost() && !self.scheme_advised.contains(page));
        if let (Some(false), Some(order)) = (self.world.lock_order(), order) {
            self.scheme_page = Page::Ready(order);
        } else if let Some(page) = fresh {
            self.scheme_page = Page::Ready(page);
        }
        if let Some(page) = first.filter(|&page| self.scheme_page == Page::Ready(page)) {
            if !self.scheme_advised.contains(&page) {
                self.scheme_advised.push(page);
            }
        }
        self.show_schemes();
    }

    /// Открыть страницу, на которую ведёт карточка «Сейчас». Если это и есть новый совет, сама тетрадь к нему больше не
    /// перелистнёт.
    pub(in crate::scene) fn open_scheme_page(&mut self, page: usize) {
        self.scheme_page = Page::Ready(page);
        if !self.scheme_advised.contains(&page) {
            self.scheme_advised.push(page);
        }
        self.show_schemes();
    }

    /// Подсмотреть схему, которая работает у соседа по ярмарке.
    pub(in crate::scene) fn peek_scheme(&mut self, cell: Cell) {
        if let Some(page) = self.world.neighbor_scheme(cell) {
            self.scheme_page = Page::Ready(page);
            self.show_schemes();
        }
    }

    fn show_schemes(&mut self) {
        self.resume();
        self.end_touch();
        self.schemes = Some(SchemeBook {
            scheme: Scheme::default(),
            first: 0,
            is_listing: false,
            drag: None,
            told: None,
            name: None,
            advice: self.world.scheme_advice(),
        });
        self.show_scheme(self.scheme_page);
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.steer_schemes((0, 0));
        }
    }

    /// Все страницы по порядку.
    fn scheme_pages(&self) -> Vec<Page> {
        let ready = (0..PAGES.len()).map(Page::Ready);
        let own = (0..self.own_schemes.len()).map(Page::Own);
        let shared = (0..self.world.schemes.len()).map(Page::Shared);
        ready.chain(own).chain(shared).collect()
    }

    /// Открыть эту страницу, а если её уже нет — ближайшую перед ней. Её строка в списке видна.
    fn show_scheme(&mut self, page: Page) {
        let mut pages = self.scheme_pages().into_iter().rev();
        let page = pages.find(|&known| known <= page).unwrap_or_default();
        let scheme = match page {
            Page::Ready(i) => PAGES[i].scheme(),
            Page::Own(i) => self.own_schemes[i].clone(),
            Page::Shared(i) if self.reads_words() => self.world.schemes[i].clone(),
            Page::Shared(i) => self.world.schemes[i].clone().tamed(false),
        };
        self.scheme_page = page;
        if let Some(book) = &mut self.schemes {
            book.scheme = scheme;
        }
        self.reveal_scheme(page);
    }

    /// Соседняя страница. За первой и последней ничего нет.
    pub(super) fn turn_scheme(&mut self, step: i32) {
        let pages = self.scheme_pages();
        let now = pages.iter().position(|&page| page == self.scheme_page);
        let next = now.and_then(|now| now.checked_add_signed(step as isize));
        if let Some(&page) = next.and_then(|next| pages.get(next)) {
            self.show_scheme(page);
            self.chirp(1.2);
        }
    }

    /// Ряды списка: сначала то, чем страниц прибавляют, потом они сами.
    fn scheme_rows(&self) -> Vec<Row> {
        let mut rows = Vec::new();
        let lang = self.lang;
        let mut lay = |head: Option<&'static str>, keys: Vec<Key>| {
            if !keys.is_empty() {
                rows.extend(head.map(|head| Row::Head(lang.text(head))));
                let keys = keys.chunks(layout::columns(self.phone));
                rows.extend(keys.map(|keys| Row::Keys(keys.into())));
            }
        };
        let pages = |page: fn(usize) -> Page, count: usize| -> Vec<Key> {
            (0..count).map(|i| Key::Page(page(i))).collect()
        };
        lay(None, vec![Key::Capture, Key::Paste]);
        let advice = self.schemes.iter().flat_map(|book| &book.advice);
        let advice: Vec<Key> = advice.map(|advice| Key::Advice(advice.page)).collect();
        let all = (!advice.is_empty()).then_some("Все схемы");
        lay(Some("Сейчас пригодится"), advice);
        lay(all, pages(Page::Ready, PAGES.len()));
        lay(Some("Мои схемы"), pages(Page::Own, self.own_schemes.len()));
        let shared = pages(Page::Shared, self.world.schemes.len());
        lay(Some("Схемы этого мира"), shared);
        rows
    }

    /// Прокрутить список так, чтобы страница была в нём видна.
    fn reveal_scheme(&mut self, page: Page) {
        self.reveal_row(self.row_of(page));
    }

    /// Строка страницы в списке. Её советуют — совет наверху.
    fn row_of(&self, page: Page) -> Key {
        let mut advice = self.schemes.iter().flat_map(|book| &book.advice);
        match page {
            Page::Ready(i) if advice.any(|advice| advice.page == i) => Key::Advice(i),
            page => Key::Page(page),
        }
    }

    /// Прокрутить список так, чтобы строка была в нём видна. «Запомнить», «Вставить» и советы стоят в самом верху: с
    /// советами виден и их раздел.
    fn reveal_row(&mut self, key: Key) {
        if matches!(key, Key::Advice(_) | Key::Capture | Key::Paste) {
            return self.scroll_scheme_list(i32::MIN);
        }
        let row = place(&self.scheme_rows(), key).map_or(0, |(row, _)| row);
        let Some(List { shown, .. }) = self.scheme_list() else {
            return;
        };
        if let Some(book) = &mut self.schemes {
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

    /// Кнопки под открытой страницей.
    fn scheme_deeds(&self, scheme: &Scheme) -> Vec<Deed> {
        let world = &self.world;
        let deed = |key, words: [&str; 2]| (key, words.map(|words| self.lang.shown(words).into()));
        let build = if world.is_workshop() {
            ["Поставить схему", "Поставить"]
        } else {
            ["Построить по схеме", "Построить"]
        };
        let mut deeds = vec![deed(Key::Build, build)];
        // Чего не хватает, Рыжик-кузнец пришлёт за рыбки.
        let fish = world.kit_cost(scheme);
        if fish > 0 {
            let price = format!(
                "{fish} {}",
                plural(fish.into(), ["рыбку", "рыбки", "рыбок"])
            );
            let price = self.lang.shown(&price);
            let price = ["Детали за {price}", "За {price}"]
                .map(|words| self.lang.fill(words, &[("price", &price)]));
            deeds.push((Key::Kit, price));
        }
        if world.ghost_of(world.seated()).is_some() {
            deeds.push(deed(Key::Drop, ["Убрать призрак", "Убрать"]));
        }
        deeds.push(deed(Key::Code, ["Код"; 2]));
        if matches!(self.scheme_page, Page::Own(_)) {
            deeds.extend([
                deed(Key::Share, ["В мир"; 2]),
                deed(Key::Delete, ["Удалить"; 2]),
            ]);
        }
        deeds
    }

    /// Что написано на открытой странице.
    fn scheme_leaf(&self, book: &SchemeBook) -> Leaf {
        let (world, scheme) = (&self.world, &book.scheme);
        let is_asked = self.scheme_page.is_order() && world.lock_order() == Some(false);
        let line = match (self.scheme_page, is_asked, self.phone) {
            (_, true, false) => format!("{ORDER} {}", scheme.line),
            // Пальцу буквы нужны крупные, и обе фразы не влезут.
            (_, true, true) => ORDER.into(),
            (Page::Shared(_), ..) if !scheme.by.is_empty() => {
                format!("Схема котика {} — из тетради этого мира.", scheme.by)
            }
            _ => scheme.line.clone(),
        };
        // Постройка, к которой схема встанет по совету, уже стоит: её считают, и где взять, не говорят.
        let advice = match self.scheme_page {
            Page::Ready(page) => book.advice.iter().find(|advice| advice.page == page),
            _ => None,
        };
        let standing = advice.and_then(|advice| world.standing(advice));
        let needs = scheme.needs(&world.catalog).into_iter();
        let needs = needs.map(|(item, count)| {
            let has = world.bag.count_of(item) + u32::from(Some(item) == standing);
            // В мастерской блоки даром.
            let is_enough = world.is_workshop() || has >= count;
            (item, count, is_enough)
        });
        // Название готовой страницы переводит словарь, а своё и чужое — как его назвал котик.
        let title = match self.scheme_page {
            Page::Ready(page) => format!("{}. {}", page + 1, self.lang.text(&scheme.title)),
            _ => scheme.title.clone(),
        };
        let tip = world.scheme_tip_beside(scheme, standing);
        Leaf {
            title,
            is_own: matches!(self.scheme_page, Page::Own(_)),
            line: self.tell(&line),
            why: advice.map_or_else(String::new, |advice| self.tell(&advice.why)),
            steps: scheme.steps.iter().map(|step| self.tell(step)).collect(),
            needs: needs.collect(),
            tip: tip.map_or_else(String::new, |tip| self.tell(&tip)),
            deeds: self.scheme_deeds(scheme),
        }
    }

    /// Тетрадь, разложенная по кадру.
    fn scheme_sheet(&self, book: &SchemeBook) -> Sheet {
        let (first, rows) = (book.first, self.scheme_rows());
        let lang = self.lang;
        if !self.phone {
            Sheet::desk(self.shape, &self.scheme_leaf(book), first, &rows, lang)
        } else if book.is_listing {
            Sheet::listed(self.shape, first, &rows, lang)
        } else {
            Sheet::page(self.shape, &self.scheme_leaf(book), lang)
        }
    }

    /// Что под мышью, пальцем или в рамке.
    fn scheme_key(&self) -> Option<(Key, Area)> {
        let sheet = self.scheme_sheet(self.schemes.as_ref()?);
        let mut keys = sheet.keys.into_iter();
        keys.find(|(_, area)| area.holds(self.pointer))
    }

    pub(super) fn scheme_under(&self) -> Option<press::Button> {
        press::button_at(self.pointer, self.scheme_key())
    }

    pub(super) fn press_schemes(&mut self) -> Option<Wish> {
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
        None
    }

    fn push_scheme(&mut self, key: Option<Key>) -> Option<Wish> {
        let (key, book) = (key?, self.schemes.as_mut()?);
        // На новое нажатие будет новый ответ.
        book.told = None;
        match key {
            Key::Close => {
                self.close_window();
                self.chirp(0.9);
            }
            Key::Journal => self.open_journal(),
            Key::List => {
                book.is_listing = !book.is_listing;
                self.reveal_scheme(self.scheme_page);
                self.reframe_schemes();
                self.chirp(1.2);
            }
            Key::Back => self.turn_scheme(-1),
            Key::Next => self.turn_scheme(1),
            Key::Page(page) => {
                self.leaf_schemes(page);
                self.chirp(1.2);
            }
            Key::Advice(page) => {
                self.leaf_schemes(Page::Ready(page));
                self.chirp(1.2);
            }
            Key::Build | Key::Kit => {
                let draft = match self.scheme_page {
                    Page::Ready(page) => Draft::Page(page),
                    _ => Draft::Own(book.scheme.clone()),
                };
                // Призрак видно в мире.
                self.close_window();
                self.ask(match key {
                    Key::Kit => Command::OrderKit(draft),
                    _ => Command::StartGhost(draft),
                });
                self.chirp(1.35);
            }
            Key::Drop => {
                self.ask(Command::DropGhost);
                self.chirp(0.85);
            }
            _ => {
                self.chirp(1.2);
                return self.push_own_scheme(key);
            }
        }
        None
    }

    /// Выбрать страницу: список на телефоне уступает ей место.
    fn leaf_schemes(&mut self, page: Page) {
        self.fold_schemes();
        self.show_scheme(page);
        self.reframe_schemes();
    }

    /// Мир ответил. Окно ещё открыто — строка встаёт в него.
    pub(in crate::scene) fn tell_schemes(&mut self, command: &Command, lines: Vec<String>) {
        self.touched = true;
        match &mut self.schemes {
            Some(book) if *command == Command::DropGhost => book.say(lines.join(" ")),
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
    pub(super) fn release_schemes(&mut self) -> Option<Wish> {
        let drag = self.schemes.as_mut()?.drag.take()?;
        let (right, down) = (self.pointer.0 - drag.from.0, self.pointer.1 - drag.from.1);
        let is_page = !self.is_listing();
        if drag.turned == 0 && right.abs().max(down.abs()) < SWIPE {
            return self.push_scheme(drag.key);
        }
        if is_page && right.abs() >= FLIP && right.abs() > 2 * down.abs() {
            self.turn_scheme(-right.signum());
        }
        None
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
    pub(super) fn steer_schemes(&mut self, way: (i32, i32)) {
        let Some(book) = &self.schemes else {
            return;
        };
        let (sheet, is_listing) = (self.scheme_sheet(book), book.is_listing);
        let rows = self.scheme_rows();
        let now = self.scheme_key().filter(|_| self.window.steered);
        let next = match now {
            None if sheet.list.is_none() => return self.frame_scheme(sheet.area(Key::Build)),
            None => Some(self.row_of(self.scheme_page)),
            Some((key, _)) => beside(&rows, key, way),
        };
        if let Some(key) = next {
            return self.frame_scheme_row(key);
        }
        // Рядом со страницей по списку вверх и вниз ходят только внутри него, а попадают в него вбок.
        let is_listed = |key| place(&rows, key).is_some();
        let is_free = |&(key, _): &(Key, Area)| way.1 == 0 || is_listing || !is_listed(key);
        let ahead = now.filter(is_free).and_then(|(_, from)| {
            let keys = sheet.keys.into_iter().filter(is_free);
            nearest(from, way, keys)
        });
        match ahead {
            // В список возвращаются на открытую страницу.
            Some((key, _)) if !is_listing && is_listed(key) => {
                self.frame_scheme_row(self.row_of(self.scheme_page));
            }
            ahead => self.frame_scheme(ahead.map(|(_, area)| area)),
        }
    }

    /// Рамка — на эту строку списка. Рядом со страницей она её сразу и открывает.
    fn frame_scheme_row(&mut self, key: Key) {
        let page = match key {
            Key::Page(page) => Some(page),
            Key::Advice(page) => Some(Page::Ready(page)),
            _ => None,
        };
        if let Some(page) = page.filter(|&page| page != self.scheme_page && !self.is_listing()) {
            self.show_scheme(page);
            self.chirp(1.2);
        }
        self.reveal_row(key);
        let sheet = self.schemes.as_ref().map(|book| self.scheme_sheet(book));
        self.frame_scheme(sheet.and_then(|sheet| sheet.area(key)));
    }

    fn frame_scheme(&mut self, area: Option<Area>) {
        if let Some(area) = area {
            self.pointer = area.middle();
            self.window.steered = true;
        }
    }

    /// Под рамкой теперь другое: она встаёт на открытую страницу или на её главную кнопку.
    fn reframe_schemes(&mut self) {
        if std::mem::take(&mut self.window.steered) {
            self.steer_schemes((0, 0));
        }
    }

    /// Стоит ли призрак схемы — свой или чужой.
    fn has_ghost(&self) -> bool {
        let world = &self.world;
        (0..world.players()).any(|who| world.ghost_of(who).is_some())
    }

    /// Название страницы в списке: у задания Звездочёта — звезда, а сделал его — галочка.
    fn scheme_title(&self, page: Page) -> String {
        let i = match page {
            Page::Ready(i) => i,
            Page::Own(i) => return self.own_schemes[i].title.clone(),
            Page::Shared(i) => return self.shown_title(&self.world.schemes[i]),
        };
        let mark = match self.world.lock_order().filter(|_| page.is_order()) {
            Some(false) => " ★",
            Some(true) => " ✓",
            None => "",
        };
        format!("{}. {}{mark}", i + 1, self.lang.text(PAGES[i].title))
    }
}

/// Где в списке стоит эта строка: ряд и столбец.
fn place(rows: &[Row], key: Key) -> Option<(usize, usize)> {
    let mut rows = rows.iter().enumerate();
    rows.find_map(|(i, row)| {
        let column = row.keys()?.iter().position(|&known| known == key)?;
        Some((i, column))
    })
}

/// Соседняя строка списка в эту сторону. Названия разделов перешагиваем.
fn beside(rows: &[Row], key: Key, (right, down): (i32, i32)) -> Option<Key> {
    let (row, column) = place(rows, key)?;
    if down == 0 {
        let column = column.checked_add_signed(right as isize)?;
        return rows[row].keys()?.get(column).copied();
    }
    let next = if down > 0 {
        rows[row + 1..].iter().find_map(Row::keys)
    } else {
        rows[..row].iter().rev().find_map(Row::keys)
    }?;
    Some(next[column.min(next.len() - 1)])
}
