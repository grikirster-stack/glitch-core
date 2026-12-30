//! Кнопка «Обновить до X» и страница «Новая версия» (`_open_update` и `show_update_steps` в
//! scripts/ui/main_menu.gd). Игра качает новую версию сама, и страница показывает, сколько осталось, а потом зовёт
//! перезапустить или, на телефоне, установить. Там, где файл качает браузер, она говорит по шагам, что с ним сделать: архив сам себя не ставит,
//! и новая игра уже оставалась в «Загрузках» нераспакованной, пока рядом ждала старая папка.
use super::{
    centered, page, panel, primary, shade,
    waiting::{self, Awaited},
    wide_button, Rect, GOLD, LIGHT, NOT_OPEN, TEXT,
};
use crate::{
    render::Canvas,
    text,
    tr::Lang,
    update::{self, Load, Updates},
    Action, App,
};

/// Кнопка в правом верхнем углу меню, напротив языка: янтарная, другой такой в меню нет.
pub(super) const PLACE: Rect = (448, 6, 184, 38);
const AMBER: [u32; 3] = [0x6b4a14, 0x855c1a, 0x523810];
/// Программа версии на Godot: её называет общий перевод.
const GODOT_PROGRAM: &str = "glitch-core.exe";

const TOP: i32 = 62;
const BOTTOM: i32 = 268;
/// Букв в строке: крупно и мелко.
const LETTERS: (usize, usize) = (43, 86);
/// Полоска загрузки. Над ней просыпается котик.
const BAR: Rect = (60, 240, 520, 18);
const LEFT: Rect = (60, 312, 150, 34);
const MIDDLE: Rect = (222, 312, 216, 34);
const RIGHT: Rect = (450, 312, 130, 34);
/// Вторая кнопка из двух: слова на ней длинные.
const WIDE: Rect = (222, 312, 358, 34);

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Back,
    /// «Скачать ещё раз» у браузера, «Ещё раз» у своей загрузки.
    Again,
    /// Пока старая игра открыта, её папку не удалить. На телефоне новая ставится поверх, и выхода нет.
    Quit,
    /// Своя загрузка не идёт или не нравится: пусть качает браузер.
    Browser,
    /// Новая игра на месте: закрыть эту и открыть её. На телефоне — позвать установщика.
    Restart,
}

/// Что сейчас на странице.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Sheet {
    /// Файл качает браузер: что с ним делать, по шагам.
    Steps,
    /// Качаем сами: пришло столько байт из стольких.
    Loading(usize, usize),
    Ready,
    Trouble,
}

pub(super) struct Page {
    lang: Lang,
    version: String,
    system: &'static str,
    /// Куда игрок сам поставил рамку.
    focus: Option<Spot>,
    /// Браузер не открылся.
    pub failed: bool,
}

impl Page {
    fn new(lang: Lang, version: &str, system: &'static str) -> Self {
        Self {
            lang,
            version: version.into(),
            system,
            focus: None,
            failed: false,
        }
    }

    fn is_phone(&self) -> bool {
        self.system == "android"
    }

    fn sheet(updates: &Updates) -> Sheet {
        match updates.load() {
            _ if updates.is_by_browser() => Sheet::Steps,
            Load::Idle => Sheet::Loading(0, 1),
            Load::Going(got, size) => Sheet::Loading(got, size),
            Load::Ready => Sheet::Ready,
            Load::Failed => Sheet::Trouble,
        }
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
        let program = update::program(self.system);
        let words = |step: &str| self.lang.text(step).replace(GODOT_PROGRAM, program);
        steps.into_iter().map(words).collect()
    }

    /// Абзацы страницы на языке игрока.
    fn paragraphs(&self, sheet: Sheet) -> Vec<String> {
        let words = match sheet {
            Sheet::Steps => {
                let numbered = (1..).zip(self.steps());
                return numbered.map(|(n, step)| format!("{n}. {step}")).collect();
            }
            Sheet::Loading(..) => {
                "Новая игра качается сама. Подожди здесь или вернись в меню: она всё равно докачается."
            }
            Sheet::Ready if self.is_phone() => {
                "Новая игра скачана! Нажми «Установить», а когда телефон спросит — «Обновить». Твои миры и котик останутся."
            }
            Sheet::Ready => {
                "Новая игра готова! Нажми «Перезапустить», и откроется уже она. Твои миры и котик останутся."
            }
            Sheet::Trouble => {
                "Не получилось: новая игра не скачалась или не встала на место. Попробуй ещё раз или скачай её через браузер."
            }
        };
        vec![self.lang.text(words).into()]
    }

    fn note(&self, sheet: Sheet) -> &'static str {
        match sheet {
            Sheet::Steps if self.failed => {
                "Браузер не открылся. Позови взрослого: новая игра лежит на странице"
            }
            Sheet::Steps if self.is_phone() => "Не получается — позови взрослого.",
            // Удалять папки ребёнка одного не зовём.
            Sheet::Steps => "Не получается — позови взрослого. Вместе удалите и папку старой игры.",
            Sheet::Trouble => "Не получается — позови взрослого.",
            Sheet::Ready if self.is_phone() => {
                "Если телефон попросит разрешить установку из этой игры, позови взрослого."
            }
            Sheet::Loading(..) | Sheet::Ready => "",
        }
    }

    /// Абзацы крупно, если влезают на страницу, иначе мелко. Ответ — размер букв и строки; между абзацами пусто.
    fn lines(&self, sheet: Sheet) -> (i32, Vec<String>) {
        let low = if matches!(sheet, Sheet::Loading(..)) {
            BAR.1 - waiting::ROOM
        } else {
            BOTTOM
        };
        let fit = |big: i32, letters: usize| {
            let mut rows = Vec::new();
            for words in self.paragraphs(sheet) {
                rows.extend(text::wrap(&words, letters));
                rows.push(String::new());
            }
            rows.pop();
            (rows.len() as i32 * Self::row(big) <= low - TOP).then_some((big, rows))
        };
        let small = || fit(1, LETTERS.1).unwrap_or_default();
        fit(2, LETTERS.0).unwrap_or_else(small)
    }

    fn row(big: i32) -> i32 {
        7 * big + 4
    }

    /// Кнопки внизу. Первая — та, на которой рамка стоит сначала.
    fn spots(&self, sheet: Sheet) -> Vec<(Spot, Rect, &'static str)> {
        let back = (Spot::Back, LEFT, "Назад");
        match sheet {
            Sheet::Steps => {
                let mut spots = vec![back, (Spot::Again, MIDDLE, "Скачать ещё раз")];
                if !self.is_phone() {
                    spots.push((Spot::Quit, RIGHT, "Выход"));
                }
                spots
            }
            Sheet::Loading(..) => vec![back, (Spot::Browser, MIDDLE, "Через браузер")],
            Sheet::Ready if self.is_phone() => vec![(Spot::Restart, WIDE, "Установить"), back],
            Sheet::Ready => vec![(Spot::Restart, WIDE, "Перезапустить"), back],
            Sheet::Trouble => vec![
                (Spot::Again, MIDDLE, "Ещё раз"),
                back,
                (Spot::Browser, RIGHT, "Браузер"),
            ],
        }
    }

    fn focused(&self, sheet: Sheet) -> Spot {
        let spots = self.spots(sheet);
        let kept = self
            .focus
            .filter(|focus| spots.iter().any(|spot| spot.0 == *focus));
        kept.unwrap_or(spots[0].0)
    }

    pub fn hit(&self, updates: &Updates, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots(Self::sheet(updates)).into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall), _)| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, ..)| spot)
    }

    /// Клавиши и геймпад: рамка ходит по кнопкам внизу. Ответ — что нажали.
    pub fn key(&mut self, updates: &Updates, action: Action) -> Option<Spot> {
        let sheet = Self::sheet(updates);
        let mut spots = self.spots(sheet);
        spots.sort_by_key(|&(_, (left, ..), _)| left);
        let focus = self.focused(sheet);
        let now = spots.iter().position(|spot| spot.0 == focus).unwrap_or(0);
        let next = match action {
            Action::Close => return Some(Spot::Back),
            Action::Enter | Action::Jump | Action::Use => return Some(focus),
            Action::Left | Action::Up => now.saturating_sub(1),
            Action::Right | Action::Down | Action::Save => (now + 1).min(spots.len() - 1),
            _ => now,
        };
        self.focus = Some(spots[next].0);
        None
    }

    pub fn draw(
        &self,
        c: &mut Canvas<'_>,
        updates: &Updates,
        steered: bool,
        pointed: Option<Spot>,
        held: bool,
    ) {
        let (lang, sheet) = (self.lang, Self::sheet(updates));
        let title = lang.text("Новая версия %s").replace("%s", &self.version);
        page(c, &title, 3);
        let (big, rows) = self.lines(sheet);
        for (i, row) in (0..).zip(&rows) {
            c.label(60, TOP + i * Self::row(big), big, row, TEXT);
        }
        let failed = self.failed && sheet == Sheet::Steps;
        let mut notes = text::wrap(lang.text(self.note(sheet)), LETTERS.1);
        if failed {
            notes.push("github.com/grikirster-stack/glitch-core/releases".into());
        }
        for (i, row) in (0..).zip(&notes) {
            let ink = if failed { GOLD } else { LIGHT };
            c.label(60, BOTTOM + 8 + i * Self::row(1), 1, row, ink);
        }
        for (spot, rect, words) in self.spots(sheet) {
            let on = if steered {
                spot == self.focused(sheet)
            } else {
                pointed == Some(spot)
            };
            let words = if spot == Spot::Again && updates.is_busy() {
                "Проверяю версию…"
            } else {
                words
            };
            let fill = if spot == Spot::Restart {
                primary(on, held)
            } else {
                shade(on, held)
            };
            wide_button(c, rect, lang.text(words), on, fill);
        }
    }

    /// Новая версия качается: полоска и «3,2 из 7,9 МБ» под ней.
    pub fn awaited(&self, updates: &Updates) -> Option<Awaited> {
        let Sheet::Loading(got, size) = Self::sheet(updates) else {
            return None;
        };
        let millions = |bytes: usize| self.lang.decimal(&format!("{:.1}", bytes as f64 / 1e6));
        let words = self.lang.fill(
            "{got} из {all} МБ",
            &[("got", &millions(got)), ("all", &millions(size))],
        );
        Some(Awaited {
            bar: BAR,
            done: got as f64 / size.max(1) as f64,
            words,
            slow: None,
        })
    }
}

/// Слова на кнопке в меню: «Обновить до 0.94.1», а дальше — как идут дела.
fn button_words(lang: Lang, updates: &Updates) -> String {
    let version = updates.found().map_or("", |found| &found.version);
    match updates.load() {
        _ if updates.is_busy() => lang.text("Проверяю версию…").into(),
        Load::Going(got, size) => {
            let part = got * 100 / size.max(1);
            lang.fill("Качаю новую версию: {n}%", &[("n", &part.to_string())])
        }
        Load::Ready => lang.text("Новая версия готова!").into(),
        Load::Idle | Load::Failed => lang.text("Обновить до %s").replace("%s", version),
    }
}

/// Кнопка в меню.
pub(super) fn draw_button(c: &mut Canvas<'_>, updates: &Updates, on: bool, held: bool) {
    let fill = AMBER[if on { 1 + usize::from(held) } else { 0 }];
    panel(c, PLACE, if on { TEXT } else { GOLD }, fill);
    let (x, y, wide, tall) = PLACE;
    let words = button_words(c.lang, updates);
    centered(c, x + wide / 2, y + (tall - 7) / 2, 1, &words, TEXT);
}

impl App {
    /// Нажали «Обновить», «Скачать ещё раз» или «Ещё раз». Пакет уже качается или готов — сразу показываем, как он.
    pub(super) fn press_update(&mut self) {
        let is_begun = matches!(self.updates.load(), Load::Going(..) | Load::Ready);
        if is_begun && !self.updates.is_by_browser() {
            self.show_update();
        } else {
            self.updates.press();
        }
    }

    /// Ответ на вопрос о версии пришёл или ждать его хватит: забрать новую версию и рассказать, что с ней делать.
    /// Игрок уже ушёл в мир или на другую страницу — не мешаем, кнопка его дождётся.
    pub(crate) fn launch_update(&mut self) {
        if self.in_menu() && self.menu.as_ref().is_some_and(|menu| menu.is_plain()) {
            self.updates.launch();
            self.show_update();
        } else {
            self.updates.cancel();
        }
    }

    /// Страница «Новая версия». Файла для этой системы нет — браузер откроет страницу выпуска, и говорить не о чем.
    fn show_update(&mut self) {
        let Some(menu) = &mut self.menu else { return };
        let failed = menu.update.as_ref().is_some_and(|page| page.failed);
        let found = self.updates.found().filter(|found| found.has_file());
        menu.update = found.map(|found| {
            let lang = Lang::from_code(&self.profile.language);
            let mut page = Page::new(lang, &found.version, self.updates.system());
            page.failed = failed;
            page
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
            Some(Spot::Browser) => self.updates.browse(),
            Some(Spot::Restart) => self.updates.restart(),
            Some(Spot::Quit) => self.quitting = true,
        }
    }

    /// Открылся ли браузер или папка, которую просили с листа «Запись прогона».
    pub(crate) fn menu_link_opened(&mut self, done: bool) {
        let Some(menu) = &mut self.menu else { return };
        if let Some(about) = &mut menu.about {
            about.told = if done { "" } else { NOT_OPEN };
            return;
        }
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
        update::channel,
        Device,
    };

    const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

    /// Игра версии 0.94.0 в главном меню. `newer` — что уже ответил канал.
    fn game(name: &str, system: &'static str, newer: Option<&str>) -> Trip {
        let mut trip = Trip::new(name, Device::Keys);
        trip.app.updates = Updates::of("0.94.0", system);
        assert!(trip.app.asks_web().is_some());
        answer(&mut trip.app, newer);
        trip
    }

    /// Канал ответил, что последняя версия такая, или не ответил.
    fn answer(app: &mut App, version: Option<&str>) {
        let news = version.map(channel);
        app.web_answered(news.as_ref().map(|text| text.as_bytes()));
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

    fn words(app: &App) -> String {
        drawn(app).join(" ")
    }

    #[test]
    fn the_button_appears_only_with_a_newer_version() {
        for (name, newer) in [
            ("none", None),
            ("same", Some("0.94.0")),
            ("old", Some("0.93.9")),
        ] {
            let mut trip = game(&format!("update-{name}"), "windows", newer);
            assert!(words(&trip.app).contains("версия 0.94.0"));
            assert!(!words(&trip.app).contains("Обновить"));
            assert!(!trip.app.summary().contains("update"));
            // На её месте нажимать нечего.
            tap(&mut trip.app, PLACE);
            assert!(trip.app.asks_web().is_none() && page(&trip.app).is_none());
        }
        let mut trip = game("update-new", "windows", Some("0.94.1"));
        assert!(words(&trip.app).contains("Обновить до 0.94.1"));
        assert!(trip.app.summary().ends_with(" update=1"));
        // Сам по себе браузер не откроется, и в мире кнопка не мешает.
        assert_eq!(trip.app.asks_link(), None);
        trip.app.menu_pick(Pick::Free, 1);
        trip.live(0.2);
        assert!(!words(&trip.app).contains("Обновить"));
    }

    #[test]
    fn a_press_asks_again_then_opens_the_file_and_tells_what_to_do() {
        let systems = [
            (
                "windows",
                "windows-update.zip",
                3,
                "запусти mur-glitch.exe.",
            ),
            ("linux", "linux.zip", 3, "запусти mur-glitch."),
            ("android", "android-beside.apk", 2, "нажми «Обновить»"),
        ];
        for (system, end, last, deed) in systems {
            let mut trip = game(&format!("update-press-{system}"), system, Some("0.94.1"));
            let app = &mut trip.app;
            tap(app, PLACE);
            assert!(words(app).contains("Проверяю версию…"));
            assert!(app.asks_web().is_some() && app.asks_link().is_none());
            // Пока меню стояло открытым, вышла версия ещё свежее.
            answer(app, Some("0.94.2"));
            let link = app.asks_link().unwrap();
            let file = format!("v0.94.2/mur-glitch-v0.94.2-{end}");
            assert!(link.ends_with(&file), "{link}");
            app.link_opened(true);
            assert!(app.summary().ends_with(" update=2"));
            let said = words(app);
            assert!(said.contains("Новая версия 0.94.2") && !said.contains("Обновить до"));
            assert!(said.contains(&format!("{last}. ")));
            assert!(!said.contains(&format!("{}. ", last + 1)));
            let steps = page(app).unwrap().steps().join(" ");
            assert!(steps.contains("Твои миры и котик останутся"), "{steps}");
            assert!(!steps.contains("glitch-core"), "{steps}");
            assert!(steps.contains(deed), "{steps}");
            assert_eq!(said.contains("Выход"), system != "android");
            // «Скачать ещё раз»: сети уже нет, но ссылку игра помнит.
            tap(app, MIDDLE);
            assert!(app.asks_web().is_some());
            answer(app, None);
            assert_eq!(app.asks_link(), Some(link));
            // «Назад» телефона закрывает страницу, а кнопка остаётся.
            assert!(app.back());
            assert!(page(app).is_none() && app.summary().ends_with(" update=1"));
        }
    }

    /// Полоска растёт, готовую игру зовут открыть, а в меню видно, как идут дела.
    #[test]
    fn the_game_downloads_its_new_version_and_offers_to_restart() {
        let mut trip = game("update-own", "windows", Some("0.94.1"));
        trip.app.updates.installs();
        let app = &mut trip.app;
        tap(app, PLACE);
        app.asks_web();
        answer(app, None);
        assert_eq!(app.asks_link(), None, "браузер не нужен");
        let package = app.asks_package().expect("пакет ждёт загрузки");
        app.package_arrived(package.size / 2);
        assert!(words(app).contains("Новая игра качается сама"));
        assert!(words(app).contains("0,0 из 0,0 МБ") && words(app).contains("Через браузер"));
        // Вернулись в меню: загрузка идёт, кнопка ведёт обратно на ту же страницу и ничего не спрашивает.
        app.menu_key(Action::Close);
        let part = package.size / 2 * 100 / package.size;
        assert!(words(app).contains(&format!("Качаю новую версию: {part}%")));
        tap(app, PLACE);
        assert!(page(app).is_some());
        assert!(app.asks_web().is_none() && app.asks_package().is_none());
        app.package_ready(true);
        assert!(app.has_package());
        assert!(words(app).contains("Новая игра готова!") && !words(app).contains("Через браузер"));
        // Можно и уйти: готовое подождёт. А рамка сразу стоит на главной кнопке.
        tap(app, LEFT);
        assert!(!app.asks_restart() && words(app).contains("Новая версия готова!"));
        app.menu_pick(Pick::Update, 1);
        app.menu_key(Action::Enter);
        assert!(app.asks_restart() && !app.asks_restart());
    }

    /// Котик на полоске просыпается вместе с загрузкой. Ушли со страницы — в другой раз он снова спит.
    #[test]
    fn a_cat_wakes_up_while_the_game_downloads() {
        let mut trip = game("update-cat", "windows", Some("0.94.1"));
        trip.app.updates.installs();
        let app = &mut trip.app;
        let frame = |app: &App| {
            let (wide, tall) = app.frame.size;
            let mut pixels = vec![0; (wide * tall) as usize];
            app.render(&mut pixels);
            pixels
        };
        tap(app, PLACE);
        app.asks_web();
        answer(app, None);
        let size = app.asks_package().unwrap().size;
        let asleep = frame(app);
        for part in 1..=4 {
            app.package_arrived(size * part / 4);
            let still = frame(app);
            (0..8).for_each(|_| app.advance(250));
            assert!(frame(app) != still, "{part}: котик замер");
        }
        app.menu_key(Action::Close);
        app.advance(16);
        app.package_arrived(0);
        tap(app, PLACE);
        assert!(frame(app) == asleep);
    }

    /// На телефоне новую игру ставит он сам: игра её скачала и зовёт установщика, сколько бы раз он ни понадобился.
    #[test]
    fn a_phone_hands_the_new_version_to_the_installer() {
        let mut trip = game("update-phone", "android", Some("0.94.1"));
        trip.app.updates.installs();
        let app = &mut trip.app;
        tap(app, PLACE);
        app.asks_web();
        answer(app, None);
        let package = app.asks_package().expect("APK ждёт загрузки");
        assert!(package.url.ends_with("v0.94.1-android-beside.apk"));
        assert_eq!(package.sum().len(), 64);
        assert!(app.asks_link().is_none() && words(app).contains("Через браузер"));
        app.package_ready(true);
        let said = words(app);
        assert!(said.contains("Новая игра скачана!") && said.contains("позови взрослого"));
        assert!(!said.contains("Перезапустить"), "{said}");
        for _ in 0..2 {
            // Игрок передумал в окне телефона и вернулся: кнопка на месте.
            tap(app, WIDE);
            assert!(app.asks_restart() && page(app).is_some());
        }
        // Установщика нет — остаётся браузер.
        app.package_ready(false);
        tap(app, RIGHT);
        assert!(app.asks_link().unwrap().ends_with("android-beside.apk"));
        app.link_opened(true);
        assert!(words(app).contains("Открой скачанный файл"));
    }

    #[test]
    fn a_broken_download_can_be_repeated_or_left_to_the_browser() {
        let mut trip = game("update-broken", "windows", Some("0.94.1"));
        trip.app.updates.installs();
        let app = &mut trip.app;
        app.menu_pick(Pick::Update, 1);
        app.asks_web();
        answer(app, None);
        assert!(app.asks_package().is_some());
        app.package_ready(false);
        assert!(words(app).contains("Не получилось") && !app.has_package());
        // «Ещё раз» снова спрашивает, какая версия последняя, и качает уже её.
        tap(app, MIDDLE);
        assert!(app.asks_web().is_some());
        answer(app, Some("0.94.2"));
        assert!(app.asks_package().unwrap().url.contains("0.94.2"));
        assert!(words(app).contains("Новая версия 0.94.2"));
        app.package_ready(false);
        // «Браузер»: дальше всё как там, где игра сама себя не ставит.
        tap(app, RIGHT);
        let link = app.asks_link().unwrap();
        assert!(link.ends_with("v0.94.2-windows-update.zip"));
        app.link_opened(true);
        assert!(words(app).contains("«Извлечь"));
        tap(app, MIDDLE);
        assert!(app.asks_web().is_some());
        answer(app, None);
        assert_eq!(app.asks_link(), Some(link));
        assert!(app.asks_package().is_none());
        // Закрыли страницу — в следующий раз игра снова попробует сама.
        app.menu_key(Action::Close);
        app.menu_pick(Pick::Update, 1);
        app.asks_web();
        answer(app, None);
        assert!(app.asks_package().is_some() && app.asks_link().is_none());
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
        assert!(words(app).contains("Браузер не открылся"));
        assert!(words(app).contains("github.com/grikirster-stack/glitch-core/releases"));
        // Рамка ходит по кнопкам слева направо, «Выход» закрывает игру.
        app.menu_key(Action::Right);
        app.menu_key(Action::Right);
        app.menu_key(Action::Enter);
        assert!(app.asks_quit());
    }

    #[test]
    fn a_player_who_left_the_menu_is_not_pulled_out_of_the_game() {
        for pick in [Pick::Free, Pick::About, Pick::Chapters, Pick::Together] {
            let mut trip = game(&format!("update-left-{pick:?}"), "windows", Some("0.94.1"));
            trip.app.updates.installs();
            let app = &mut trip.app;
            app.menu_pick(Pick::Update, 1);
            assert!(app.asks_web().is_some());
            app.menu_pick(pick, 1);
            answer(app, Some("0.94.1"));
            assert!(
                app.asks_link().is_none() && app.asks_package().is_none(),
                "{pick:?}"
            );
            assert!(page(app).is_none() && !app.updates.is_busy());
        }
    }

    /// Выпуск без файла для этой системы: браузер откроет его страницу, а шагов о файле нет.
    #[test]
    fn without_a_file_the_page_of_the_release_opens() {
        let mut trip = game("update-page", "macos", Some("0.94.1"));
        let app = &mut trip.app;
        app.menu_pick(Pick::Update, 1);
        app.asks_web();
        answer(app, None);
        assert!(app.asks_link().unwrap().ends_with("/releases/tag/v0.94.1"));
        assert!(page(app).is_none());
        app.link_opened(false);
        assert!(words(app).contains("Браузер не открылся"));
    }

    /// Слова не заходят ни на полоску, ни на заметку, ни на кнопки.
    fn fits(page: &Page, sheet: Sheet, code: &str) {
        let (big, rows) = page.lines(sheet);
        assert!(!rows.is_empty(), "{code} {sheet:?}: слова не влезли");
        assert!(
            rows.iter().all(|row| text::width(row, big) <= 520),
            "{code}"
        );
        let notes = text::wrap(page.lang.text(page.note(sheet)), LETTERS.1).len();
        let low = BOTTOM + 8 + (notes as i32 + i32::from(page.failed)) * Page::row(1);
        assert!(low <= LEFT.1, "{code} {sheet:?}: заметка заходит на кнопки");
        for (spot, (.., wide, _), words) in page.spots(sheet) {
            let words = page.lang.text(words);
            assert!(
                text::width(words, 1) <= wide - 8,
                "{code} {spot:?}: {words}"
            );
        }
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
            let left = |app: &App| {
                let words = drawn(app).into_iter();
                let left = words.filter(|line| code != "ru" && russian(line));
                left.collect::<Vec<_>>()
            };
            let title = lang.text("Новая версия %s").replace("%s", "0.94.10");
            assert!(text::width(&title, 3) <= 620, "{code}: {title}");
            for words in [
                lang.text("Обновить до %s").replace("%s", "10.94.10"),
                lang.text("Проверяю версию…").into(),
            ] {
                assert!(text::width(&words, 1) <= PLACE.2 - 8, "{code}: {words}");
            }
            assert_eq!(left(&trip.app), Vec::<String>::new(), "{code}, меню");
            for (system, failed) in [
                ("windows", false),
                ("windows", true),
                ("linux", false),
                ("android", false),
                ("android", true),
            ] {
                let mut page = Page::new(lang, "0.94.10", system);
                page.failed = failed;
                fits(&page, Sheet::Steps, code);
                trip.app.menu.as_mut().unwrap().update = Some(page);
                assert_eq!(left(&trip.app), Vec::<String>::new(), "{code} {system}");
            }
            // Своя загрузка: идёт, готова, не вышла. И кнопка в меню при этом.
            trip.app.updates.installs();
            trip.app.updates.launch();
            let package = trip.app.asks_package().unwrap();
            for (load, sheet) in [
                (None, Sheet::Loading(12_000_000, 99_000_000)),
                (Some(true), Sheet::Ready),
                (Some(false), Sheet::Trouble),
            ] {
                match load {
                    None => trip.app.package_arrived(package.size),
                    Some(done) => trip.app.package_ready(done),
                }
                let words = button_words(lang, &trip.app.updates);
                assert!(text::width(&words, 1) <= PLACE.2 - 8, "{code}: {words}");
                trip.app.menu.as_mut().unwrap().update = None;
                assert_eq!(
                    left(&trip.app),
                    Vec::<String>::new(),
                    "{code} {sheet:?}, меню"
                );
                fits(&Page::new(lang, "0.94.10", "android"), sheet, code);
                let page = Page::new(lang, "0.94.10", "windows");
                fits(&page, sheet, code);
                trip.app.menu.as_mut().unwrap().update = Some(page);
                assert_eq!(left(&trip.app), Vec::<String>::new(), "{code} {sheet:?}");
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
