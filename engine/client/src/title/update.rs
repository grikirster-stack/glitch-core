//! Кнопка «Обновить до X» и страница «Новая версия» (`_open_update` и `show_update_steps` в
//! scripts/ui/main_menu.gd). Файл качает браузер, а страница говорит по шагам, что с ним сделать: архив сам себя не
//! ставит, и новая игра уже оставалась в «Загрузках» нераспакованной, пока рядом ждала старая папка.
use super::{centered, page, panel, shade, wide_button, Rect, GOLD, LIGHT, TEXT};
use crate::{render::Canvas, text, tr::Lang, Action, App};

/// Кнопка в правом верхнем углу меню, напротив языка: янтарная, другой такой в меню нет.
pub(super) const PLACE: Rect = (448, 6, 184, 38);
const AMBER: [u32; 3] = [0x6b4a14, 0x855c1a, 0x523810];
/// Как зовут программу в архиве для Windows (`engine/release/release.py`). В общем переводе стоит имя версии на Godot.
const PROGRAM: [&str; 2] = ["glitch-core.exe", "mur-glitch.exe"];

const TOP: i32 = 62;
const BOTTOM: i32 = 268;
/// Букв в строке: крупно и мелко.
const LETTERS: (usize, usize) = (43, 86);
const BACK: Rect = (60, 312, 150, 34);
const AGAIN: Rect = (222, 312, 216, 34);
const QUIT: Rect = (450, 312, 130, 34);

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Back,
    /// «Скачать ещё раз».
    Again,
    /// Пока старая игра открыта, её папку не удалить. На телефоне новая ставится поверх, и выхода нет.
    Quit,
}

pub(super) struct Page {
    lang: Lang,
    version: String,
    system: &'static str,
    focus: Spot,
    /// Браузер не открылся.
    pub failed: bool,
}

impl Page {
    fn new(lang: Lang, version: &str, system: &'static str) -> Self {
        Self {
            lang,
            version: version.into(),
            system,
            focus: Spot::Back,
            failed: false,
        }
    }

    fn is_phone(&self) -> bool {
        self.system == "android"
    }

    /// Что делать со скачанным файлом, по порядку.
    fn steps(&self) -> Vec<String> {
        let mut steps = vec!["Новая игра уже качается в браузере. Подожди, пока докачается."];
        if self.is_phone() {
            steps.push("Открой скачанный файл и нажми «Обновить» или «Установить». Твои миры и котик останутся.");
        } else {
            steps.push("Открой скачанный архив, нажми «Извлечь все» и в новой папке запусти glitch-core.exe.");
            steps.push("Старую игру закрой и больше не открывай. Твои миры и котик останутся: они лежат отдельно.");
        }
        let words = |step: &str| self.lang.text(step).replace(PROGRAM[0], PROGRAM[1]);
        steps.into_iter().map(words).collect()
    }

    fn note(&self) -> &'static str {
        if self.failed {
            "Браузер не открылся. Позови взрослого: новая игра лежит на странице"
        } else if self.is_phone() {
            "Не получается — позови взрослого."
        } else {
            // Удалять папки ребёнка одного не зовём.
            "Не получается — позови взрослого. Вместе удалите и папку старой игры."
        }
    }

    /// Шаги крупно, если влезают на страницу, иначе мелко. Ответ — размер букв и строки; между шагами пусто.
    fn lines(&self) -> (i32, Vec<String>) {
        let fit = |big: i32, letters: usize| {
            let mut rows = Vec::new();
            for (number, step) in (1..).zip(self.steps()) {
                rows.extend(text::wrap(&format!("{number}. {step}"), letters));
                rows.push(String::new());
            }
            rows.pop();
            (rows.len() as i32 * Self::row(big) <= BOTTOM - TOP).then_some((big, rows))
        };
        let small = || fit(1, LETTERS.1).unwrap_or_default();
        fit(2, LETTERS.0).unwrap_or_else(small)
    }

    fn row(big: i32) -> i32 {
        7 * big + 4
    }

    fn spots(&self) -> Vec<(Spot, Rect, &'static str)> {
        let mut spots = vec![
            (Spot::Back, BACK, "Назад"),
            (Spot::Again, AGAIN, "Скачать ещё раз"),
        ];
        if !self.is_phone() {
            spots.push((Spot::Quit, QUIT, "Выход"));
        }
        spots
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall), _)| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, ..)| spot)
    }

    /// Клавиши и геймпад: рамка ходит по кнопкам внизу. Ответ — что нажали.
    pub fn key(&mut self, action: Action) -> Option<Spot> {
        let spots = self.spots();
        let now = spots.iter().position(|&(spot, ..)| spot == self.focus);
        let now = now.unwrap_or(0);
        let next = match action {
            Action::Close => return Some(Spot::Back),
            Action::Enter | Action::Jump | Action::Use => return Some(self.focus),
            Action::Left | Action::Up => now.saturating_sub(1),
            Action::Right | Action::Down | Action::Save => (now + 1).min(spots.len() - 1),
            _ => now,
        };
        self.focus = spots[next].0;
        None
    }

    /// `busy` — «Скачать ещё раз» нажали, и игра спрашивает, нет ли версии свежее.
    pub fn draw(
        &self,
        c: &mut Canvas<'_>,
        busy: bool,
        steered: bool,
        pointed: Option<Spot>,
        held: bool,
    ) {
        let lang = self.lang;
        let title = lang.text("Новая версия %s").replace("%s", &self.version);
        page(c, &title, 3);
        let (big, rows) = self.lines();
        for (i, row) in (0..).zip(&rows) {
            c.label(60, TOP + i * Self::row(big), big, row, TEXT);
        }
        let ink = if self.failed { GOLD } else { LIGHT };
        let mut notes = text::wrap(lang.text(self.note()), LETTERS.1);
        if self.failed {
            notes.push("github.com/grikirster-stack/glitch-core/releases".into());
        }
        for (i, row) in (0..).zip(&notes) {
            c.label(60, BOTTOM + 8 + i * Self::row(1), 1, row, ink);
        }
        for (spot, rect, words) in self.spots() {
            let on = if steered {
                spot == self.focus
            } else {
                pointed == Some(spot)
            };
            let words = if spot == Spot::Again && busy {
                "Проверяю версию…"
            } else {
                words
            };
            wide_button(c, rect, lang.text(words), on, shade(on, held));
        }
    }
}

/// Кнопка в меню: «Обновить до 0.94.1».
pub(super) fn draw_button(c: &mut Canvas<'_>, version: &str, busy: bool, on: bool, held: bool) {
    let fill = AMBER[if on { 1 + usize::from(held) } else { 0 }];
    panel(c, PLACE, if on { TEXT } else { GOLD }, fill);
    let (x, y, wide, tall) = PLACE;
    let words = if busy {
        c.lang.text("Проверяю версию…").to_owned()
    } else {
        c.lang.text("Обновить до %s").replace("%s", version)
    };
    centered(c, x + wide / 2, y + (tall - 7) / 2, 1, &words, TEXT);
}

impl App {
    /// Нажали «Обновить» или «Скачать ещё раз».
    pub(super) fn press_update(&mut self) {
        self.updates.press();
    }

    /// Ответ на вопрос о версии пришёл или ждать его хватит: открыть файл и рассказать, что с ним делать. Игрок уже
    /// ушёл в мир или на другую страницу — не мешаем, кнопка его дождётся.
    pub(crate) fn launch_update(&mut self) {
        let in_menu = self.in_menu();
        let Some(menu) = self.menu.as_mut().filter(|menu| in_menu && menu.is_plain()) else {
            return self.updates.cancel();
        };
        self.updates.launch();
        // Файла для этой системы нет — браузер откроет страницу выпуска, и шаги о файле ни к чему.
        let found = self.updates.found().filter(|found| found.has_file());
        menu.update = found.map(|found| {
            let lang = Lang::from_code(&self.profile.language);
            Page::new(lang, &found.version, self.updates.system())
        });
    }

    /// Сделать то, что нажали на странице «Новая версия».
    pub(super) fn heed_update(&mut self, spot: Option<Spot>) {
        match spot {
            None => {}
            Some(Spot::Back) => {
                self.updates.cancel();
                self.menu.as_mut().unwrap().update = None;
            }
            Some(Spot::Again) => self.press_update(),
            Some(Spot::Quit) => self.quitting = true,
        }
    }

    /// Открылся ли браузер.
    pub(crate) fn menu_link_opened(&mut self, done: bool) {
        let Some(menu) = &mut self.menu else { return };
        match &mut menu.update {
            Some(page) => page.failed = !done,
            // Файла для этой системы не было, и страницы с шагами нет.
            None if !done => menu.warning = Some("Браузер не открылся"),
            None => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::Trip,
        title::{languages::drawn, languages::russian, Pick, Target, ITEMS},
        update::{channel, Updates},
        Device,
    };

    const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

    /// Игра версии 0.94.0 в главном меню. `newer` — что уже ответил канал.
    fn game(name: &str, system: &'static str, newer: Option<&str>) -> Trip {
        let mut trip = Trip::new(name, Device::Keys);
        trip.app.updates = Updates::of("0.94.0", system);
        assert!(trip.app.asks_web().is_some());
        trip.app
            .web_answered(newer.map(channel).as_ref().map(|text| text.as_bytes()));
        trip
    }

    fn tap(app: &mut App, (x, y, wide, tall): Rect) {
        let (left, top) = app.frame.stage();
        let at = (left + x + wide / 2, top + y + tall / 2);
        app.pointer(0, at.0, at.1, true);
        app.pointer(0, at.0, at.1, false);
    }

    fn page(app: &App) -> Option<&Page> {
        app.menu.as_ref().unwrap().update.as_ref()
    }

    #[test]
    fn the_button_appears_only_with_a_newer_version() {
        for (name, answer) in [
            ("none", None),
            ("same", Some("0.94.0")),
            ("old", Some("0.93.9")),
        ] {
            let mut trip = game(&format!("update-{name}"), "windows", answer);
            let words = drawn(&trip.app);
            assert!(words.contains(&"версия 0.94.0".into()), "{words:?}");
            assert!(!words.iter().any(|line| line.starts_with("Обновить")));
            assert!(!trip.app.summary().contains("update"));
            // На её месте нажимать нечего.
            tap(&mut trip.app, PLACE);
            assert!(trip.app.asks_web().is_none() && page(&trip.app).is_none());
        }
        let mut trip = game("update-new", "windows", Some("0.94.1"));
        assert!(drawn(&trip.app).contains(&"Обновить до 0.94.1".into()));
        assert!(trip.app.summary().ends_with(" update=1"));
        // Сам по себе браузер не откроется, и в мире кнопка не мешает.
        assert_eq!(trip.app.asks_link(), None);
        trip.app.menu_pick(Pick::Free, 1);
        trip.live(0.2);
        assert!(!drawn(&trip.app)
            .iter()
            .any(|line| line.starts_with("Обновить")));
    }

    #[test]
    fn a_press_asks_again_then_opens_the_file_and_tells_what_to_do() {
        for (system, end, last) in [
            ("windows", "windows-x86_64.zip", 3),
            ("android", "android.apk", 2),
        ] {
            let mut trip = game(&format!("update-press-{system}"), system, Some("0.94.1"));
            let app = &mut trip.app;
            tap(app, PLACE);
            assert!(drawn(app).contains(&"Проверяю версию…".into()));
            assert!(app.asks_web().is_some() && app.asks_link().is_none());
            // Пока меню стояло открытым, вышла версия ещё свежее.
            app.web_answered(Some(channel("0.94.2").as_bytes()));
            let link = app.asks_link().unwrap();
            assert!(link.ends_with(&format!("rust-v0.94.2/mur-glitch-rust-v0.94.2-{end}")));
            app.link_opened(true);
            assert!(app.summary().ends_with(" update=2"));
            let words = drawn(app).join(" ");
            assert!(words.contains("Новая версия 0.94.2") && !words.contains("Обновить до"));
            assert!(
                words.contains(&format!("{last}. ")) && !words.contains(&format!("{}. ", last + 1))
            );
            let steps = page(app).unwrap().steps().join(" ");
            assert!(steps.contains("Твои миры и котик останутся"), "{steps}");
            assert!(!steps.contains("glitch-core"), "{steps}");
            assert_eq!(
                steps.contains("запусти mur-glitch.exe"),
                system == "windows"
            );
            assert_eq!(words.contains("Выход"), system == "windows");
            // «Скачать ещё раз»: сети уже нет, но ссылку игра помнит.
            tap(app, AGAIN);
            assert!(app.asks_web().is_some());
            app.web_answered(None);
            assert_eq!(app.asks_link(), Some(link));
            // «Назад» телефона закрывает страницу, а кнопка остаётся.
            assert!(app.back());
            assert!(page(app).is_none() && app.summary().ends_with(" update=1"));
        }
    }

    #[test]
    fn a_silent_net_does_not_hold_the_download() {
        let mut trip = game("update-silent", "windows", Some("0.94.1"));
        let app = &mut trip.app;
        app.menu_pick(Pick::Update, 1);
        assert!(app.asks_web().is_some());
        for _ in 0..19 {
            app.advance(250);
        }
        assert_eq!(app.asks_link(), None);
        app.advance(250);
        assert!(app.asks_link().is_some() && page(app).is_some());
        // Браузер не открылся: страница говорит об этом и показывает адрес.
        app.link_opened(false);
        let words = drawn(app).join(" ");
        assert!(words.contains("Браузер не открылся"), "{words}");
        assert!(words.contains("github.com/grikirster-stack/glitch-core/releases"));
        // Рамка ходит по кнопкам, «Выход» закрывает игру.
        app.menu_key(Action::Right);
        app.menu_key(Action::Right);
        app.menu_key(Action::Enter);
        assert!(app.asks_quit());
    }

    #[test]
    fn a_player_who_left_the_menu_is_not_pulled_out_of_the_game() {
        for pick in [Pick::Free, Pick::About, Pick::Chapters, Pick::Together] {
            let mut trip = game(&format!("update-left-{pick:?}"), "windows", Some("0.94.1"));
            let app = &mut trip.app;
            app.menu_pick(Pick::Update, 1);
            assert!(app.asks_web().is_some());
            app.menu_pick(pick, 1);
            app.web_answered(Some(channel("0.94.1").as_bytes()));
            assert!(app.asks_link().is_none() && page(app).is_none(), "{pick:?}");
            assert!(!app.updates.is_busy());
        }
    }

    /// Выпуск без файла для этой системы: браузер откроет его страницу, а шагов о файле нет.
    #[test]
    fn without_a_file_the_page_of_the_release_opens() {
        let mut trip = game("update-page", "linux", Some("0.94.1"));
        let app = &mut trip.app;
        app.menu_pick(Pick::Update, 1);
        app.asks_web();
        app.web_answered(None);
        assert!(app
            .asks_link()
            .unwrap()
            .ends_with("/releases/tag/rust-v0.94.1"));
        assert!(page(app).is_none());
        app.link_opened(false);
        assert!(drawn(app).contains(&"Браузер не открылся".into()));
    }

    #[test]
    fn the_button_and_the_page_read_and_fit_in_every_language() {
        let quiet = ITEMS.iter().filter(|item| item.0 != Pick::Update);
        for &(_, (x, y, wide, tall)) in quiet {
            let (left, top, w, h) = PLACE;
            assert!(x >= left + w || x + wide <= left || y >= top + h || y + tall <= top);
        }
        for code in LANGUAGES {
            let mut trip = game(&format!("update-{code}"), "windows", Some("0.94.10"));
            trip.app.profile.language = code.into();
            let lang = Lang::from_code(code);
            for words in [
                lang.text("Обновить до %s").replace("%s", "10.94.10"),
                lang.text("Проверяю версию…").into(),
            ] {
                assert!(text::width(&words, 1) <= PLACE.2 - 8, "{code}: {words}");
            }
            let left = |app: &App| {
                let words = drawn(app).into_iter();
                words
                    .filter(|line| code != "ru" && russian(line))
                    .collect::<Vec<_>>()
            };
            assert_eq!(left(&trip.app), Vec::<String>::new(), "{code}, меню");
            for system in ["windows", "android"] {
                for failed in [false, true] {
                    let mut page = Page::new(lang, "0.94.10", system);
                    page.failed = failed;
                    let title = lang.text("Новая версия %s").replace("%s", "0.94.10");
                    assert!(text::width(&title, 3) <= 620, "{code}: {title}");
                    let (big, rows) = page.lines();
                    assert!(rows.len() > 2, "{code} {system}: шаги не влезли");
                    assert!(
                        rows.iter().all(|row| text::width(row, big) <= 520),
                        "{code}"
                    );
                    let notes = text::wrap(lang.text(page.note()), LETTERS.1).len();
                    let low = BOTTOM + 8 + (notes as i32 + i32::from(failed)) * Page::row(1);
                    assert!(low <= BACK.1, "{code} {system}: заметка заходит на кнопки");
                    for (spot, (.., wide, _), words) in page.spots() {
                        let words = lang.text(words);
                        assert!(
                            text::width(words, 1) <= wide - 8,
                            "{code} {spot:?}: {words}"
                        );
                    }
                    trip.app.menu.as_mut().unwrap().update = Some(page);
                    assert_eq!(left(&trip.app), Vec::<String>::new(), "{code} {system}");
                }
            }
        }
        // Палец попадает и в кнопку меню, и в кнопки страницы.
        let mut trip = game("update-hit", "windows", Some("0.94.1"));
        let at = (PLACE.0 + 5, PLACE.1 + 5);
        assert!(trip.app.menu_target(at) == Some(Target::Item(Pick::Update, 0)));
        let page = Page::new(Lang::default(), "0.94.1", "windows");
        trip.app.menu.as_mut().unwrap().update = Some(page);
        assert!(trip.app.menu_target((230, 320)) == Some(Target::Update(Spot::Again)));
        assert!(trip.app.menu_target(at).is_none());
    }
}
