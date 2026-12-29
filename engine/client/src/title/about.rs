//! «Об игре» и «Взрослым» (`_build_about_screen` и `_build_net_adults_screen` в scripts/ui/main_menu.gd): какая это
//! сборка, что игра делает и чего не делает, и чьи части кода в ней — лицензии (ADR-014, слой 8; ADR-017, § 3.6).
use super::{centered, page, shade, wide_button as button, Rect, GOLD, LIGHT, TEXT};
use crate::{problem, render::Canvas, text, tr::Lang, Action};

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
const BACK: Rect = (450, 312, 130, 34);

/// Какой лист открыт.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Sheet {
    About,
    Adults,
    /// Лицензии, лист с этим номером.
    Licenses(usize),
}

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Adults,
    Licenses,
    /// Скопировать адреса правил и политики данных.
    Copy,
    Next,
    Back,
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    Copy(String),
}

pub(super) struct Page {
    lang: Lang,
    sheet: Sheet,
    /// С какого листа пришли: «Назад» вернёт туда.
    from: Option<Sheet>,
    focus: Spot,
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

    fn open(lang: Lang, sheet: Sheet) -> Self {
        let mut page = Self {
            lang,
            sheet,
            from: None,
            focus: Spot::Back,
            told: "",
        };
        page.focus = page.spots()[0].0;
        page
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
            Sheet::Licenses(_) => Vec::new(),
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
            let tall = rows.len() as i32 * (7 * big + 4);
            (tall <= BOTTOM - TOP - 40).then_some(rows)
        };
        match fit(2, LETTERS.0) {
            Some(rows) => (2, rows),
            None => (1, fit(1, LETTERS.1).unwrap_or_default()),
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
                (Spot::Adults, LEFT),
                (Spot::Licenses, MIDDLE),
                (Spot::Back, BACK),
            ],
            Sheet::Adults => vec![(Spot::Copy, (60, 312, 378, 34)), (Spot::Back, BACK)],
            Sheet::Licenses(_) if Self::licenses().len() > 1 => {
                vec![(Spot::Next, LEFT), (Spot::Back, BACK)]
            }
            Sheet::Licenses(_) => vec![(Spot::Back, BACK)],
        }
    }

    fn label(&self, spot: Spot) -> &'static str {
        match (spot, self.sheet) {
            (Spot::Adults, _) => "Взрослым",
            (Spot::Licenses, _) => "Лицензии",
            (Spot::Copy, _) => "Скопировать адреса",
            (Spot::Next, Sheet::Licenses(i)) if i + 1 == Self::licenses().len() => "К началу",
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
            page.from = Some(page.sheet);
            page.sheet = sheet;
            page.focus = page.spots()[0].0;
        };
        match spot {
            Spot::Adults => turn(self, Sheet::Adults),
            Spot::Licenses => turn(self, Sheet::Licenses(0)),
            Spot::Next => {
                if let Sheet::Licenses(i) = self.sheet {
                    self.sheet = Sheet::Licenses((i + 1) % Self::licenses().len());
                }
            }
            Spot::Copy => return Some(Plea::Copy(self.addresses())),
            Spot::Back => match self.from.take() {
                Some(sheet) => {
                    self.sheet = sheet;
                    self.focus = self.spots()[0].0;
                }
                None => return Some(Plea::Close),
            },
        }
        None
    }

    /// Клавиши и геймпад: рамка ходит по кнопкам внизу.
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
            Sheet::Licenses(_) => "Лицензии",
        };
        page(c, lang.text(title), 3);
        let mut y = TOP;
        match self.sheet {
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
            }
        }
        centered(c, 320, 298, 1, lang.text(self.told), GOLD);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            button(c, rect, lang.text(self.label(spot)), on, shade(on, held));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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

    #[test]
    fn every_sheet_speaks_the_language_and_fits_the_page() {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for page in [Page::about(lang), Page::adults(lang)] {
                let (big, rows) = page.lines();
                let tall = rows.len() as i32 * (7 * big + 4);
                assert!(tall <= BOTTOM - TOP - 40, "{code} {:?}", page.sheet);
                for (row, _) in &rows {
                    assert!(text::width(row, big) <= 520, "{code}: {row}");
                    let russian = row.chars().any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё'));
                    assert!(code == "ru" || !russian, "{code}: {row}");
                }
                let russian = page
                    .build()
                    .chars()
                    .any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё'));
                assert_eq!(russian, code == "ru", "{code}: {}", page.build());
                for (spot, (_, _, wide, _)) in page.spots() {
                    let label = lang.text(page.label(spot));
                    assert!(text::width(label, 1) < wide - 6, "{code}: {label}");
                }
            }
        }
    }
}
