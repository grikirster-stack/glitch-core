//! «Об игре» и «Взрослым» (`_build_about_screen` и `_build_net_adults_screen` в scripts/ui/main_menu.gd): какая это
//! сборка, что игра делает и чего не делает, и чьи части кода в ней — лицензии (ADR-014, слой 8; ADR-017, § 3.6).
//! Отсюда же взрослый включает «Запись прогона» и забирает записи, а игрок перечитывает «Что нового».
use super::{
    centered, news, page,
    settings::{draw_setting, drawings_words, holds},
    shade, wide_button as button, Rect, GOLD, LIGHT, TEXT,
};
use crate::{problem, record::Records, render::Canvas, scene::Gallery, text, tr::Lang, Action};
use std::rc::Rc;

/// Тексты лицензий: тот же файл лежит рядом с игрой на Windows. В APK его нет, а здесь он есть всегда.
const LICENSES: &str = include_str!("../../../THIRD_PARTY.txt");
/// Правила и политика данных целиком — на сайте, по-русски и по-английски (`MainMenu.rules_url`).
const SITE: &str = "https://grikirster-stack.github.io/glitch-core/";
/// Первая строка текста страницы и её нижний край: под ним кнопки.
const TOP: i32 = 62;
const BOTTOM: i32 = 300;
/// Букв в строке: крупно и мелко.
const LETTERS: (usize, usize) = (43, 86);
const LEFT: Rect = (60, 312, 180, 34);
const MIDDLE: Rect = (252, 312, 186, 34);
/// Одна кнопка на месте этих двух.
const BOTH: Rect = (60, 312, 378, 34);
const BACK: Rect = (450, 312, 130, 34);
/// «Об игре»: к новинкам.
const NEWS: Rect = (60, 262, 520, 32);
/// «Взрослым»: к записям прогона и видна ли чужая вышивка. На листе записей: вести ли их.
const RECORD: Rect = (60, 208, 520, 34);
const DRAWINGS: Rect = (60, 250, 520, 34);
const SWITCH: Rect = (60, 200, 520, 34);

/// Какой лист открыт.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Sheet {
    About,
    Adults,
    /// «Запись прогона».
    Record,
    /// Лицензии, лист с этим номером.
    Licenses(usize),
    /// «Что нового», лист с этим номером.
    News(usize),
}

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    News,
    Adults,
    Licenses,
    /// Скопировать адреса правил и политики данных.
    Copy,
    /// К листу «Запись прогона».
    Record,
    /// Показывать ли рисунки других котиков.
    Drawings,
    /// Вести ли записи.
    Switch,
    /// Показать записи.
    Files,
    Next,
    Back,
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    Copy(String),
    /// Запомнить в профиле: поле раздела `[access]` и значение.
    Set(&'static str, bool),
    /// Показать записи.
    Files,
    /// Открылся другой лист «Что нового», или с него ушли: голосу есть что прочесть или пора замолчать.
    Read,
}

pub(super) struct Page {
    lang: Lang,
    sheet: Sheet,
    /// Через какие листы пришли: «Назад» ведёт обратно по одному.
    from: Vec<Sheet>,
    focus: Spot,
    pub(super) records: Records,
    /// Видны ли рисунки других котиков.
    pub(super) drawings: bool,
    /// Значки новинок и сколько из них игрок видит впервые.
    pub(super) gallery: Option<Rc<Gallery>>,
    pub(super) fresh: usize,
    /// Ответ на последнее нажатие.
    pub(super) told: &'static str,
}

impl Page {
    pub fn about(lang: Lang) -> Self {
        Self::open(lang, Sheet::About)
    }

    /// Сразу «Взрослым»: со страницы правил игры по сети.
    pub fn adults(lang: Lang) -> Self {
        Self::open(lang, Sheet::Adults)
    }

    /// Сразу «Что нового»: из угла меню.
    pub fn news(lang: Lang) -> Self {
        Self::open(lang, Sheet::News(0))
    }

    fn open(lang: Lang, sheet: Sheet) -> Self {
        let mut page = Self {
            lang,
            sheet,
            from: Vec::new(),
            focus: Spot::Back,
            records: Records::default(),
            drawings: true,
            gallery: None,
            fresh: 0,
            told: "",
        };
        page.focus = page.first();
        page
    }

    /// Что прочесть вслух на этом листе. Пусто — это не «Что нового».
    pub fn spoken(&self) -> Vec<String> {
        match self.sheet {
            Sheet::News(i) => news::spoken(self.lang, i),
            _ => Vec::new(),
        }
    }

    /// На какой кнопке рамка стоит сначала.
    fn first(&self) -> Spot {
        match self.sheet {
            Sheet::About => Spot::Adults,
            // Последний лист: дальше только назад.
            Sheet::News(i) if i + 1 == news::SHEETS => Spot::Back,
            _ => self.spots()[0].0,
        }
    }

    #[cfg(test)]
    pub fn sheet(&self) -> Sheet {
        self.sheet
    }

    /// Листы лицензий: строки мелким шрифтом, столько, сколько их влезает на страницу.
    fn licenses() -> Vec<Vec<String>> {
        let rows = ((BOTTOM - TOP) / 11) as usize;
        let lines: Vec<String> = LICENSES
            .lines()
            .flat_map(|line| {
                let wrapped = text::wrap(line, LETTERS.1);
                if wrapped.is_empty() {
                    vec![String::new()]
                } else {
                    wrapped
                }
            })
            .collect();
        lines.chunks(rows).map(<[String]>::to_vec).collect()
    }

    /// Строки листа на языке игрока: крупно, если влезают, иначе мелко. Ответ — размер букв и строки.
    fn lines(&self) -> (i32, Vec<(String, u32)>) {
        let lang = self.lang;
        let paragraphs: Vec<(String, u32)> = match self.sheet {
            Sheet::About => vec![
                (
                    lang.text("Игра не спрашивает настоящее имя, почту и телефон. Рекламы и покупок за деньги в ней нет.").into(),
                    TEXT,
                ),
                (
                    lang.text("Часть кода перенесена из FastNoiseLite и Godot Engine. Их лицензии — в «Лицензиях».").into(),
                    TEXT,
                ),
            ],
            Sheet::Adults => vec![
                (
                    lang.text("В игре по сети есть чат, и в нём встречаются незнакомые люди. Грубые слова, телефоны и ссылки чат заменяет на «мяу». Игрока можно не слушать, на него можно пожаловаться.").into(),
                    TEXT,
                ),
                (
                    lang.text("Чат выключается в «Настройках»: в главном меню и в паузе. Можно оставить только готовые фразы.").into(),
                    TEXT,
                ),
                (
                    lang.text("Игра не спрашивает настоящее имя, почту и телефон. Рекламы и покупок за деньги в ней нет.").into(),
                    TEXT,
                ),
            ],
            Sheet::Record => vec![
                (
                    lang.text("Для взрослого: игра запишет, где ребёнок застрял и что делал.").into(),
                    TEXT,
                ),
                (
                    lang.text("Запись остаётся на этом устройстве, игра никуда её не отправляет. Ника и слов чата в ней нет.").into(),
                    TEXT,
                ),
            ],
            Sheet::Licenses(_) | Sheet::News(_) => Vec::new(),
        };
        let fit = |big: i32, letters: usize| {
            let mut rows = Vec::new();
            for (words, ink) in &paragraphs {
                rows.extend(
                    text::wrap(words, letters)
                        .into_iter()
                        .map(|row| (row, *ink)),
                );
                rows.push((String::new(), *ink));
            }
            // Пустая строка в конце нужна только «Взрослым»: под ней адреса.
            if self.sheet != Sheet::Adults {
                rows.pop();
            }
            let tall = rows.len() as i32 * (7 * big + 4);
            (tall <= self.room()).then_some(rows)
        };
        match fit(2, LETTERS.0) {
            Some(rows) => (2, rows),
            None => (1, fit(1, LETTERS.1).unwrap_or_default()),
        }
    }

    /// Сколько точек по высоте отдано строкам. Под ними «Взрослым» пишет адреса, а дальше идут кнопки.
    fn room(&self) -> i32 {
        match self.sheet {
            Sheet::Adults => RECORD.1 - TOP - 36,
            Sheet::Record => SWITCH.1 - TOP,
            _ => BOTTOM - TOP - 40,
        }
    }

    /// Какая это сборка. Название игры по-русски только у русской игры, номер и коммит — как есть.
    fn build(&self) -> String {
        if self.lang == Lang::default() {
            return format!("Мур-Глитч на Rust · {}", problem::version());
        }
        let (release, commit) = problem::build();
        let parts = ["Mur-Glitch", "Rust", release, commit];
        let parts: Vec<_> = parts.into_iter().filter(|part| !part.is_empty()).collect();
        parts.join(" · ")
    }

    /// Адреса правил и политики данных: на языке игрока — его страницы, иначе английские.
    fn addresses(&self) -> String {
        let en = if self.lang == Lang::default() {
            ""
        } else {
            "en/"
        };
        format!("{SITE}{en}rules/\n{SITE}{en}privacy/")
    }

    /// Все кнопки листа и их места.
    fn spots(&self) -> Vec<(Spot, Rect)> {
        match self.sheet {
            Sheet::About => vec![
                (Spot::News, NEWS),
                (Spot::Adults, LEFT),
                (Spot::Licenses, MIDDLE),
                (Spot::Back, BACK),
            ],
            Sheet::Adults => vec![
                (Spot::Record, RECORD),
                (Spot::Drawings, DRAWINGS),
                (Spot::Copy, BOTH),
                (Spot::Back, BACK),
            ],
            // Записей ещё нет — и показывать нечего.
            Sheet::Record if self.records.last.is_none() => {
                vec![(Spot::Switch, SWITCH), (Spot::Back, BACK)]
            }
            Sheet::Record => vec![
                (Spot::Switch, SWITCH),
                (Spot::Files, BOTH),
                (Spot::Back, BACK),
            ],
            Sheet::Licenses(_) if Self::licenses().len() > 1 => {
                vec![(Spot::Next, LEFT), (Spot::Back, BACK)]
            }
            Sheet::Licenses(_) => vec![(Spot::Back, BACK)],
            Sheet::News(_) => vec![(Spot::Next, LEFT), (Spot::Back, BACK)],
        }
    }

    fn label(&self, spot: Spot) -> &'static str {
        match (spot, self.sheet) {
            (Spot::News, _) => news::TITLE,
            (Spot::Adults, _) => "Взрослым",
            (Spot::Licenses, _) => "Лицензии",
            (Spot::Copy, _) => "Скопировать адреса",
            (Spot::Record, _) => "Запись прогона",
            (Spot::Drawings, _) => drawings_words(self.drawings),
            (Spot::Switch, _) if self.records.is_on => "Запись прогона: да",
            (Spot::Switch, _) => "Запись прогона: нет",
            (Spot::Files, _) if self.records.is_phone => "Отправить последнюю запись",
            (Spot::Files, _) => "Открыть папку записей",
            (Spot::Next, Sheet::Licenses(i)) if i + 1 == Self::licenses().len() => "К началу",
            (Spot::Next, Sheet::News(i)) if i + 1 == news::SHEETS => "К началу",
            (Spot::Next, _) => "Дальше",
            (Spot::Back, _) => "Назад",
        }
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall))| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, _)| spot)
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        self.told = "";
        let turn = |page: &mut Self, sheet: Sheet| {
            page.from.push(page.sheet);
            page.sheet = sheet;
            page.focus = page.first();
        };
        match spot {
            Spot::News => {
                turn(self, Sheet::News(0));
                return Some(Plea::Read);
            }
            Spot::Adults => turn(self, Sheet::Adults),
            Spot::Licenses => turn(self, Sheet::Licenses(0)),
            Spot::Record => turn(self, Sheet::Record),
            Spot::Drawings => return Some(Plea::Set("patterns", !self.drawings)),
            Spot::Switch => return Some(Plea::Set("playtest", !self.records.is_on)),
            Spot::Files => return Some(Plea::Files),
            Spot::Next => match self.sheet {
                Sheet::News(i) => {
                    self.sheet = Sheet::News((i + 1) % news::SHEETS);
                    self.focus = self.first();
                    return Some(Plea::Read);
                }
                Sheet::Licenses(i) => {
                    self.sheet = Sheet::Licenses((i + 1) % Self::licenses().len());
                }
                _ => {}
            },
            Spot::Copy => return Some(Plea::Copy(self.addresses())),
            Spot::Back => match self.from.pop() {
                Some(sheet) => {
                    let left = std::mem::replace(&mut self.sheet, sheet);
                    self.focus = self.first();
                    if matches!(left, Sheet::News(_)) {
                        return Some(Plea::Read);
                    }
                }
                None => return Some(Plea::Close),
            },
        }
        None
    }

    /// Клавиши и геймпад: рамка ходит по кнопкам.
    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let spots = self.spots();
        let now = spots.iter().position(|&(spot, _)| spot == self.focus);
        let now = now.unwrap_or(0);
        let next = match action {
            Action::Close => return self.press(Spot::Back),
            Action::Enter | Action::Jump | Action::Use => return self.press(self.focus),
            Action::Left | Action::Up => now.saturating_sub(1),
            Action::Right | Action::Down | Action::Save => (now + 1).min(spots.len() - 1),
            _ => now,
        };
        self.focus = spots[next].0;
        None
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        let lang = self.lang;
        let title = match self.sheet {
            Sheet::About => "Об игре",
            Sheet::Adults => "Взрослым",
            Sheet::Record => "Запись прогона",
            Sheet::Licenses(_) => "Лицензии",
            Sheet::News(_) => news::TITLE,
        };
        page(c, lang.text(title), 3);
        let mut y = TOP;
        match self.sheet {
            Sheet::News(i) => news::draw(c, self.gallery.as_deref(), i, self.fresh),
            Sheet::Licenses(i) => {
                let sheets = Self::licenses();
                let sheet = &sheets[i.min(sheets.len() - 1)];
                // Лицензии — как их написали авторы, без перевода.
                let plain = Lang::default();
                let lang = std::mem::replace(&mut c.lang, plain);
                for row in sheet {
                    c.label(60, y, 1, row, TEXT);
                    y += 11;
                }
                c.lang = lang;
                if sheets.len() > 1 {
                    let count = format!("{} / {}", i + 1, sheets.len());
                    c.label(543, 32, 1, &count, LIGHT);
                }
            }
            _ => {
                if self.sheet == Sheet::About {
                    centered(c, 320, 45, 1, &self.build(), LIGHT);
                }
                let (big, rows) = self.lines();
                for (row, ink) in rows {
                    c.label(60, y, big, &row, ink);
                    y += 7 * big + 4;
                }
                if self.sheet == Sheet::Adults {
                    c.label(
                        60,
                        y,
                        1,
                        lang.text("Правила и политика данных целиком:"),
                        LIGHT,
                    );
                    for address in self.addresses().lines() {
                        y += 11;
                        c.label(60, y, 1, address, LIGHT);
                    }
                }
                if self.sheet == Sheet::Record {
                    let last = match &self.records.last {
                        Some(name) => lang.fill("Последняя запись: {name}", &[("name", name)]),
                        None => lang.text("Записей пока нет").into(),
                    };
                    c.label(60, SWITCH.1 + SWITCH.3 + 8, 1, &last, LIGHT);
                }
            }
        }
        centered(c, 320, 298, 1, lang.text(self.told), GOLD);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            let label = lang.shown(self.label(spot));
            if matches!(spot, Spot::Drawings | Spot::Switch) {
                let size = 1 + i32::from(holds(rect, &label, 2));
                draw_setting(c, rect, &label, size, (on, held));
            } else {
                button(c, rect, &label, on, shade(on, held));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::Trip,
        title::{
            languages::{drawn, russian},
            Pick,
        },
        App, Device,
    };

    #[test]
    fn about_leads_to_adults_and_licenses_and_back() {
        let mut page = Page::about(Lang::default());
        assert_eq!(page.press(Spot::Adults), None);
        assert_eq!(page.sheet(), Sheet::Adults);
        let Some(Plea::Copy(addresses)) = page.press(Spot::Copy) else {
            panic!("адреса копируются");
        };
        assert!(addresses.contains("/rules/") && addresses.contains("/privacy/"));
        assert!(!addresses.contains("/en/"));
        assert_eq!(page.press(Spot::Back), None);
        assert_eq!(page.sheet(), Sheet::About);
        assert_eq!(page.press(Spot::Licenses), None);
        let sheets = Page::licenses();
        assert!(sheets.concat().join("\n").contains("FastNoiseLite"));
        for _ in 0..sheets.len() {
            assert_eq!(page.press(Spot::Next), None);
        }
        assert_eq!(page.sheet(), Sheet::Licenses(0));
        assert_eq!(page.key(Action::Close), None);
        assert_eq!(page.key(Action::Close), Some(Plea::Close));
        // Со страницы правил «Взрослым» открывается сразу, и «Назад» возвращает к правилам.
        let mut adults = Page::adults(Lang::from_code("en"));
        let Some(Plea::Copy(addresses)) = adults.press(Spot::Copy) else {
            panic!("адреса копируются");
        };
        assert!(addresses.contains("/en/rules/"));
        assert_eq!(adults.press(Spot::Back), Some(Plea::Close));
    }

    fn middle((x, y, wide, tall): Rect) -> (i32, i32) {
        (x + wide / 2, y + tall / 2)
    }

    /// Взрослый включает «Запись прогона» мышью или пальцем, ребёнок играет, и на том же листе появляются записи.
    #[test]
    fn an_adult_turns_the_record_on_and_takes_it_away() {
        for home in [Device::Keys, Device::Touch] {
            let mut trip = Trip::new(&format!("about-record-{home:?}"), home);
            let has = |trip: &Trip, words: &str| drawn(&trip.app).iter().any(|row| row == words);
            let visit = |trip: &mut Trip| {
                trip.app.menu.as_mut().unwrap().clear();
                trip.app.menu_pick(Pick::About, 1);
                trip.tap(middle(LEFT));
                assert!(has(trip, "Взрослым"));
                trip.tap(middle(RECORD));
                assert!(has(trip, "Запись прогона"));
            };
            visit(&mut trip);
            assert!(has(&trip, "нет") && has(&trip, "Записей пока нет"));
            // Показывать нечего, и кнопки нет.
            trip.tap(middle(BOTH));
            assert_eq!((trip.app.asks_link(), trip.app.asks_share()), (None, None));
            trip.tap(middle(SWITCH));
            assert!(has(&trip, "да"));
            let again = App::game(&trip.folder).unwrap();
            assert!(again.profile.playtest, "и в следующий раз тоже");

            trip.app.menu_pick(Pick::Free, 1);
            trip.live(2.);
            trip.app.leave();
            visit(&mut trip);
            let last = trip.app.records().last.expect("запись есть");
            assert!(has(&trip, &format!("Последняя запись: {last}")));
            trip.tap(middle(BOTH));
            if home == Device::Touch {
                let words = trip.app.asks_share().expect("запись уходит письмом");
                assert!(words.starts_with("# Прогон "), "{words}");
                // Запись стёрли, пока лист был открыт.
                let folder = trip.folder.join("playtest");
                std::fs::remove_dir_all(folder).unwrap();
                trip.tap(middle(BOTH));
                assert_eq!(trip.app.asks_share(), None);
                assert!(has(&trip, "Не открылось. Нажми ещё раз"));
                assert!(has(&trip, "Записей пока нет"));
            } else {
                assert!(trip.app.asks_link().unwrap().ends_with("playtest"));
                trip.app.link_opened(false);
                assert!(has(&trip, "Не открылось. Нажми ещё раз"));
                trip.app.link_opened(true);
                assert!(!has(&trip, "Не открылось. Нажми ещё раз"));
            }
            trip.tap(middle(SWITCH));
            assert!(!trip.app.profile.playtest && has(&trip, "нет"));
        }
    }

    /// Пока ребёнок ещё не в сети, взрослый решает, видны ли ему рисунки других котиков.
    #[test]
    fn an_adult_hides_drawings_before_the_first_game() {
        let mut trip = Trip::new("about-drawings", Device::Touch);
        trip.app.menu.as_mut().unwrap().clear();
        trip.app.menu_pick(Pick::About, 1);
        trip.tap(middle(LEFT));
        for (is_seen, words) in [(false, "скрыты"), (true, "видны")] {
            trip.tap(middle(DRAWINGS));
            assert!(drawn(&trip.app).iter().any(|row| row == words), "{words}");
            let again = App::game(&trip.folder).unwrap();
            assert_eq!(again.profile.drawings, is_seen);
        }
    }

    /// То же клавишами и геймпадом: рамка ходит по всем кнопкам, а «Назад» возвращает по одному листу.
    #[test]
    fn the_frame_walks_over_the_record_sheet() {
        let mut page = Page::about(Lang::default());
        assert_eq!(page.key(Action::Enter), None);
        assert_eq!(page.key(Action::Enter), None);
        assert_eq!(page.sheet(), Sheet::Record);
        assert_eq!(page.key(Action::Enter), Some(Plea::Set("playtest", true)));
        page.records.is_on = true;
        assert_eq!(page.key(Action::Enter), Some(Plea::Set("playtest", false)));
        assert_eq!(page.key(Action::Down), None);
        assert_eq!(page.focus, Spot::Back, "записей ещё нет");
        page.records.last = Some("2026-12-29_18-02-11.md".into());
        assert_eq!(page.key(Action::Up), None);
        assert_eq!(page.key(Action::Enter), Some(Plea::Files));
        for sheet in [Sheet::Adults, Sheet::About] {
            assert_eq!(page.key(Action::Close), None);
            assert_eq!(page.sheet(), sheet);
        }
        assert_eq!(page.key(Action::Close), Some(Plea::Close));
    }

    /// Все листы на этом языке; у «Записи прогона» — оба положения переключателя и обе кнопки записей.
    fn sheets(lang: Lang) -> Vec<Page> {
        let record = |is_phone: bool| {
            let last = Some("2026-12-29_18-02-11_12.md".into());
            let is_on = is_phone;
            let records = Records {
                is_on,
                last,
                is_phone,
            };
            Page {
                records,
                ..Page::open(lang, Sheet::Record)
            }
        };
        let hidden = Page {
            drawings: false,
            ..Page::adults(lang)
        };
        vec![
            Page::about(lang),
            Page::adults(lang),
            hidden,
            Page::open(lang, Sheet::Record),
            record(false),
            record(true),
        ]
    }

    #[test]
    fn every_sheet_speaks_the_language_and_fits_the_page() {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for page in sheets(lang) {
                let (big, rows) = page.lines();
                assert!(!rows.is_empty(), "{code} {:?}", page.sheet);
                // «Запись прогона» короткая, и мелких букв на ней нет ни в одном языке.
                assert!(big == 2 || page.sheet != Sheet::Record, "{code}");
                let tall = rows.len() as i32 * (7 * big + 4);
                assert!(tall <= page.room(), "{code} {:?}", page.sheet);
                for (row, _) in &rows {
                    assert!(text::width(row, big) <= 520, "{code}: {row}");
                    assert!(code == "ru" || !russian(row), "{code}: {row}");
                }
                let build = page.build();
                assert_eq!(russian(&build), code == "ru", "{code}: {build}");
                for (spot, rect) in page.spots() {
                    let label = lang.shown(page.label(spot));
                    let fits = match spot {
                        Spot::Drawings | Spot::Switch => holds(rect, &label, 2),
                        Spot::Record | Spot::Files => text::width(&label, 2) < rect.2 - 6,
                        _ => text::width(&label, 1) < rect.2 - 6,
                    };
                    assert!(
                        fits && (code == "ru" || !russian(&label)),
                        "{code}: {label}"
                    );
                }
            }
        }
    }
}
