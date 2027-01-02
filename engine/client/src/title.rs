//! Главное меню. Сам по себе здесь читается только мир дня, сегодняшний и вчерашний, а остальные — по выбору
//! игрока. Старый шлюз не открывается.
mod about;
pub(crate) mod album;
mod atelier;
mod chapters;
mod company;
mod daily;
mod hum;
#[cfg(test)]
mod languages;
mod letters;
mod lobby;
pub(crate) mod name;
mod news;
mod portrait;
pub(crate) mod settings;
mod update;
pub(crate) mod visits;
mod waiting;

use crate::{
    atlas::{self, Start},
    calls::{Calls, DENIED},
    narrator::{Line, Rank},
    render::Canvas,
    scene::Gallery,
    screen::{Device, STAGE},
    text,
    tr::Lang,
    update::Updates,
    worlds, Action, App, Biome, Look, Page, SEEDS,
};
pub(crate) use company::badge;
pub(crate) use lobby::{our_worlds, postcard, refusal, remember_worlds, shown_title, POSTCARD};
use lobby::{Lobby, Plea};
use mur_glitch_core::{
    campaign::Chapter,
    catalog::Catalog,
    godot::Variant,
    profile::DEFAULT_NICK,
    sound::{tune::Name, Cue, Sound},
    world::tune::far_choir,
};
use mur_glitch_net::{End, Visit};
pub(crate) use portrait::kitty;
use std::net::SocketAddr;
use waiting::{Awaited, Waiting};

pub(crate) const BACKGROUND: u32 = 0x0b121e;
pub(crate) const PLAY_HOVER: u32 = 0x208771;
pub(crate) const CONFIRM: u32 = 0x713240;
pub(crate) const PLAY_FILL: u32 = 0x176858;
/// Заливка выбранной вкладки, строки списка и цвета.
pub(crate) const CHOSEN: u32 = 0x0d393e;
pub(crate) const MINT: u32 = 0x61f5d2;
pub(crate) const INK: u32 = 0x172135;
pub(crate) const BORDER: u32 = 0x405472;
pub(crate) const TEXT: u32 = 0xedf2ff;
pub(crate) const LIGHT: u32 = 0xb7c9e2;
pub(crate) const GOLD: u32 = 0xffd278;
/// Номер версии в углу: виден, но не зовёт.
const QUIET: u32 = 0x8c99b3;

pub(crate) type Rect = (i32, i32, i32, i32);

/// «Прежде чем играть по сети» (ADR-014, слой 3).
pub(crate) const RULES: [&str; 4] = [
    "В сети играют и те, кого ты не знаешь. Не называй своё имя, школу, адрес и телефон.",
    "Никуда не уходи из игры с незнакомым и ничего не скрывай от взрослых.",
    "Обидели — нажми «не слушать» в чате и расскажи взрослому.",
    "А грубые слова чат сам превращает в «мяу» и «мур».",
];

const PARTS: [&[&str]; 4] = Look::NAMES;

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub(super) enum Pick {
    /// Глава, до которой дошло дело. Когда пройдены все — свободная игра.
    Play,
    Daily,
    /// Новый мир и его край.
    Free,
    Land,
    Resume,
    Chapters,
    Worlds,
    Together,
    Workshop,
    Quit,
    Name,
    Random,
    Reset,
    Part(usize),
    Sew,
    Language,
    /// «Нашёл ошибку?»: отчёт о проблеме в буфер обмена.
    Report,
    /// «Об игре»: сборка, что игра делает и чего не делает, лицензии.
    About,
    /// Звук, чат, усталость и прочее — до входа в мир.
    Settings,
    /// «Вслух»: историю прочтёт голос. На виду, потому что нужен он тем, кто «Настройки» прочесть не может.
    Aloud,
    /// Правый верхний угол, [`Corner`]. Чаще всего там пусто.
    Update,
    /// Снимки, которые игра сделала сама. Пока их нет, нет и карточки.
    Album,
}
use Pick::*;

/// Что стоит в правом верхнем углу меню.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Corner {
    /// «Обновить до X»: вышла новая версия.
    Update,
    /// «Что нового»: игра обновилась, а страницу ещё не открывали.
    News,
}

/// Строка под названием: о чём игра, а потом по очереди — то, чего новички не находят сами.
const LINES: [&str; 4] = [
    "Мурра — планета котиков. Копай, строй и помогай Мурграду!",
    "В игре не знаешь, куда идти? Нажми на карточку слева вверху",
    GAMEPAD,
    "Что нажимать, подскажет «Управление» на паузе",
];
/// Геймпад уже в лапах — о нём молчим.
const GAMEPAD: &str = "Есть геймпад? Подключи — игра сама его увидит";
/// Столько миллисекунд стоит каждая.
const LINE: u64 = 8_000;

/// После падения игры главное меню зовёт рассказать о нём.
const CRASHED: &str = "В игре была ошибка: нажми «Нашёл ошибку?»";
const NOT_KEPT: &str = "Не записалось: мало места";
const NOT_OPEN: &str = "Не открылось. Нажми ещё раз";

const ITEMS: [(Pick, Rect); 25] = [
    (Play, (325, 130, 292, 32)),
    (Daily, (325, 180, 292, 26)),
    (Free, (325, 254, 118, 28)),
    (Land, (447, 254, 170, 28)),
    (Resume, (325, 286, 94, 28)),
    (Chapters, (423, 286, 92, 28)),
    (Worlds, (519, 286, 98, 28)),
    (Together, (325, 318, 94, 28)),
    (Workshop, (423, 318, 92, 28)),
    (Quit, (519, 318, 98, 28)),
    (Name, (325, 98, 292, 26)),
    (Random, (123, 182, 88, 26)),
    (Reset, (215, 182, 89, 26)),
    (Part(0), (123, 212, 181, 26)),
    (Part(1), (123, 242, 181, 26)),
    (Part(2), (123, 272, 181, 26)),
    (Part(3), (123, 302, 181, 26)),
    (Sew, (116, 113, 62, 30)),
    (Language, (8, 6, 184, 38)),
    (Report, (8, 330, 108, 26)),
    (About, (8, 298, 108, 26)),
    (Settings, (8, 266, 108, 26)),
    (Aloud, (8, 234, 108, 26)),
    (Update, update::PLACE),
    (Album, album::PLACE),
];

/// Динамик на кнопке «Вслух»: с волнами он говорит, с крестиком молчит. По картинке её узнает и тот, кто не читает.
pub(crate) const SPEAKS: [u8; 7] = [0x10, 0x32, 0xf1, 0xf5, 0xf1, 0x32, 0x10];
pub(crate) const SILENT: [u8; 7] = [0x10, 0x30, 0xf5, 0xf2, 0xf5, 0x30, 0x10];

impl Pick {
    /// Листают ли эту строку стрелками.
    fn turns(self) -> bool {
        matches!(self, Land | Part(_))
    }
}

/// Куда шагнёт рамка с этой кнопки. Из широкой она идёт в первую под ней. `hidden` — каких кнопок сейчас нет.
fn beside(from: Pick, (right, down): (i32, i32), hidden: &[Pick]) -> Pick {
    let gap =
        |(a, wide): (i32, i32), (b, other): (i32, i32)| (b - a - wide).max(a - b - other).max(0);
    let (_, (x, y, wide, tall)) = ITEMS[ITEMS.iter().position(|item| item.0 == from).unwrap_or(0)];
    let items = ITEMS.into_iter().filter(|item| !hidden.contains(&item.0));
    let ways = items.filter_map(|(pick, (left, top, w, h))| {
        let (across, along) = (2 * (left - x) + w - wide, 2 * (top - y) + h - tall);
        let ahead = across * right + along * down;
        let aside = if right != 0 {
            gap((y, tall), (top, h))
        } else {
            gap((x, wide), (left, w))
        };
        // Соседняя кнопка впереди, если её середина уже за краем этой.
        let edge = if right != 0 { wide } else { tall };
        (ahead >= edge).then_some((ahead + 8 * aside, pick))
    });
    ways.min_by_key(|way| way.0).map_or(from, |way| way.1)
}

/// Только видимые кнопки. Подпись между стрелками не меняет облик.
#[derive(Copy, Clone, PartialEq, Eq)]
pub(super) enum Target {
    Item(Pick, i32),
    Letter(usize, usize),
    Lobby(lobby::Spot),
    Atelier(atelier::Spot),
    Chapters(chapters::Spot),
    Letters(letters::Spot),
    About(about::Spot),
    Settings(settings::Spot),
    Update(update::Spot),
    Album(album::Spot),
}

fn hit(x: i32, y: i32) -> Option<Target> {
    for (pick, (l, t, w, h)) in ITEMS {
        if !(l..l + w).contains(&x) || !(t..t + h).contains(&y) {
            continue;
        }
        // Стрелки по краям такие же широкие, какая высокая строка.
        let side = if pick.turns() {
            if x < l + h {
                -1
            } else if x >= l + w - h {
                1
            } else {
                return None;
            }
        } else {
            0
        };
        return Some(Target::Item(pick, side));
    }
    None
}

pub(crate) struct Menu {
    focus: Pick,
    pub(super) steered: bool,
    /// Где начнётся «Свободная игра».
    start: Start,
    elapsed: u64,
    warning: Option<&'static str>,
    editor: Option<name::Editor>,
    /// Открытая страница «Играть вместе».
    lobby: Option<Lobby>,
    atelier: Option<Box<atelier::Editor>>,
    chapters: Option<chapters::List>,
    /// «Письма» Первой семёрки: страница поверх «Глав».
    letters: Option<letters::Desk>,
    /// «Об игре» или «Взрослым» — поверх меню и правил игры по сети.
    about: Option<about::Page>,
    settings: Option<settings::Page>,
    /// «Новая версия»: что делать со скачанным файлом.
    update: Option<update::Page>,
    /// Альбом истории, открытый на каком-то снимке.
    pub(crate) album: Option<album::Page>,
    /// Котик, который просыпается, пока идёт мир друга или новая версия.
    waiting: Waiting,
    /// Песня, которую котик напевает: она складывается из имён, что дал игрок.
    hum: hum::Hum,
    /// Что сегодня за мир дня.
    daily: daily::Card,
    /// Кто сейчас играет в наших мирах.
    company: company::Company,
    pub(super) fish: i64,
    /// Игру открыли впервые: новое в ней всё.
    pub(super) is_new: bool,
}

impl Menu {
    /// Котик летит домой мимо меню: «Играть вместе» за ним не открывать.
    pub(super) fn close_lobby(&mut self) {
        self.lobby = None;
    }

    pub fn advance(&mut self, ms: u32) {
        self.elapsed += u64::from(ms.min(250));
        if let Some(letters) = &mut self.letters {
            letters.advance(ms);
        }
    }
    /// Что сейчас написано под названием игры.
    fn line(&self, device: Device) -> &'static str {
        let is_held = device == Device::Gamepad;
        let lines = LINES.iter().filter(|&&line| !is_held || line != GAMEPAD);
        let count = lines.clone().count();
        let turn = (self.elapsed / LINE) as usize % count;
        lines.skip(turn).copied().next().unwrap()
    }
    /// Игрок в мире, и песню там ведёт сам мир. Вернётся — котик начнёт заново, а наши миры спросят снова.
    pub fn rest(&mut self) {
        self.hum = Default::default();
        self.company = Default::default();
    }

    /// Закрыть всё, что открыто поверх меню.
    pub fn clear(&mut self) {
        (self.editor, self.lobby) = (None, None);
        (self.atelier, self.chapters, self.letters) = (None, None, None);
        (self.about, self.settings) = (None, None);
        (self.update, self.album) = (None, None);
    }
    /// Поверх меню ничего не открыто. «Новая версия» не в счёт: её сменит другая такая же.
    fn is_plain(&self) -> bool {
        self.editor.is_none()
            && self.lobby.is_none()
            && self.atelier.is_none()
            && self.chapters.is_none()
            && self.letters.is_none()
            && self.about.is_none()
            && self.settings.is_none()
            && self.album.is_none()
    }
    /// Чего ждёт страница, которая сейчас на экране.
    fn awaited(&self, updates: &Updates, lang: Lang) -> Option<Awaited> {
        if self.about.is_some() || self.settings.is_some() {
            return None;
        }
        match (&self.update, &self.lobby) {
            (Some(page), _) => page.awaited(updates),
            (None, Some(lobby)) => lobby.awaited(lang),
            (None, None) => None,
        }
    }
}

fn part(look: u16, i: usize) -> usize {
    let n = usize::from((look >> (4 * i)) & 15);
    if i == 1 {
        n % 4
    } else if n < PARTS[i].len() {
        n
    } else {
        0
    }
}
/// «Шарфик  1/5». Не влезло — без номера, потом без «Котик:» перед названием, потом с многоточием.
fn part_label(name: &str, pos: usize, count: usize, room: i32) -> String {
    let full = format!("{name}  {}/{count}", pos + 1);
    if text::width(&full, 1) <= room {
        return full;
    }
    let name = match name.split_once(": ") {
        Some((_, short)) if text::width(name, 1) > room => short,
        _ => name,
    };
    text::cut(name, text::fit(room))
}

/// Атлас пишет ключ прописными. В общем каталоге тот же край начинается с заглавной.
pub(crate) fn land_name(lang: crate::tr::Lang, biome: Biome) -> String {
    let name = atlas::name(biome);
    if lang == Default::default() {
        return name.into();
    }
    lang.text(&land_key(biome)).into()
}

/// Край, как его пишет каталог: «Мурград», «Грибной лес».
pub(crate) fn land_key(biome: Biome) -> String {
    let mut letters = atlas::name(biome).chars();
    letters.next().unwrap().to_string() + &letters.as_str().to_lowercase()
}

fn dress(look: u16, i: usize, n: usize) -> u16 {
    (look & !(15 << (4 * i))) | (((n + if i == 1 { 4 } else { 0 }) as u16) << (4 * i))
}

pub(crate) fn sky(c: &mut Canvas<'_>) {
    portrait::sky(c, STAGE.size, 0);
}

fn box_color(c: &mut Canvas<'_>, (x, y, w, h): Rect, color: u32) {
    c.rect(x + 2, y, w - 4, h, color);
    c.rect(x + 1, y + 1, w - 2, h - 2, color);
    c.rect(x, y + 2, w, h - 4, color);
}

pub(crate) fn panel(c: &mut Canvas<'_>, rect: Rect, border: u32, fill: u32) {
    let (x, y, w, h) = rect;
    box_color(c, rect, border);
    box_color(c, (x + 1, y + 1, w - 2, h - 2), fill);
}

pub(crate) fn centered(
    c: &mut Canvas<'_>,
    center: i32,
    y: i32,
    size: i32,
    label: &str,
    color: u32,
) {
    c.label(center - text::width(label, size) / 2, y, size, label, color);
}

/// Общий экран меню, как _net_page в main_menu.gd.
pub(crate) fn page(c: &mut Canvas<'_>, title: &str, size: i32) {
    c.rect(0, 0, 640, 360, BACKGROUND);
    centered(c, 320, 20, size, title, MINT);
}

/// Одна и та же кнопка для меню и окон в игре. Значок или текст наносит само окно.
pub(crate) fn control(c: &mut Canvas<'_>, rect: Rect, hot: bool) {
    panel(c, rect, if hot { MINT } else { BORDER }, shade(hot, false));
}

/// Выбранная вкладка или инструмент остаётся заметной и при наведении на соседнюю.
/// Вторая полоса снизу отличает выбор от наведения даже без цвета.
pub(crate) fn toggle(c: &mut Canvas<'_>, rect: Rect, selected: bool, hot: bool) {
    if selected {
        let (x, y, w, h) = rect;
        panel(c, rect, if hot { TEXT } else { MINT }, CHOSEN);
        c.rect(x + 2, y + h - 2, w - 4, 1, MINT);
    } else {
        control(c, rect, hot);
    }
}

#[test]
fn the_hovered_tab_is_distinct_from_the_selected_one() {
    fn sample(selected: bool, hot: bool) -> [u32; 100] {
        let mut pixels = [0; 100];
        let mut canvas = Canvas::new(&mut pixels, (10, 10));
        toggle(&mut canvas, (0, 0, 10, 10), selected, hot);
        pixels
    }
    let idle = sample(false, false);
    let hover = sample(false, true);
    let chosen = sample(true, false);
    let pointing = sample(true, true);
    assert_ne!(idle[55], hover[55]);
    assert_ne!(hover[55], chosen[55]);
    assert_eq!(hover[85], hover[55]);
    assert_eq!(chosen[85], 0xff000000 | MINT);
    assert_eq!(pointing[85], chosen[85]);
    assert_ne!(pointing[5], chosen[5]);
}

/// «Об игре» открывается из меню, ведёт к «Взрослым» и копирует адреса правил; «Назад» возвращает по шагам.
#[test]
fn about_opens_from_the_menu_and_copies_the_addresses() {
    let dir = std::env::temp_dir().join(format!("mur-title-about-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut app = App::game(&dir).unwrap().at_menu();
    app.menu_pick(About, 1);
    let sheet = |app: &App| {
        app.menu
            .as_ref()
            .unwrap()
            .about
            .as_ref()
            .map(|page| page.sheet())
    };
    assert_eq!(sheet(&app), Some(about::Sheet::About));
    app.menu_key(Action::Enter);
    assert_eq!(sheet(&app), Some(about::Sheet::Adults));
    // Мимо «Записи прогона» и «Рисунков других котиков».
    app.menu_key(Action::Down);
    app.menu_key(Action::Down);
    app.menu_key(Action::Enter);
    let addresses = app.asks_share().expect("адреса ждут буфера обмена");
    assert!(
        addresses.contains("/rules/") && addresses.contains("/privacy/"),
        "{addresses}"
    );
    app.shared(true);
    let told = app.menu.as_ref().unwrap().about.as_ref().unwrap().told;
    assert_eq!(told, "Скопировано — вставьте в письмо или чат");
    app.menu_key(Action::Close);
    assert_eq!(sheet(&app), Some(about::Sheet::About));
    app.menu_key(Action::Close);
    assert_eq!(sheet(&app), None);
    let _ = std::fs::remove_dir_all(dir);
}

/// «Настройки» меню пишут в профиль сразу: их видно на странице, и новый запуск игры начинается с ними.
#[test]
fn settings_are_kept_from_the_menu_to_the_next_launch() {
    use mur_glitch_core::chat::Mode;
    let dir = std::env::temp_dir().join(format!("mur-title-settings-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut app = App::game(&dir)
        .unwrap()
        .with_device(crate::screen::Device::Keys)
        .at_menu();
    let is_open = |app: &App| app.menu.as_ref().unwrap().settings.is_some();
    app.menu_pick(Settings, 1);
    assert!(is_open(&app));
    let before = &app.profile;
    assert_eq!(
        (before.sound, before.rentals, before.chat),
        (3, 1, Mode::Text)
    );
    // Звук, глитч, знаки цвета, усталость, хотбар, прокаты, чат.
    for keys in [
        &[Action::Enter][..],
        &[Action::Right, Action::Right, Action::Enter],
        &[Action::Down, Action::Enter],
        &[Action::Left, Action::Enter],
        &[Action::Down, Action::Enter],
        &[Action::Down, Action::Enter],
        &[Action::Up, Action::Right, Action::Enter],
    ] {
        keys.iter().for_each(|&key| app.menu_key(key));
    }
    let shown = |profile: &mur_glitch_core::profile::Profile| {
        (
            profile.sound,
            profile.less_glitch,
            profile.color_marks,
            profile.fatigue,
            profile.hotbar,
            profile.rentals,
            profile.chat,
        )
    };
    let chosen = (2, true, true, false, 6, 2, Mode::Phrases);
    assert_eq!(shown(&app.profile), chosen);
    app.menu_key(Action::Close);
    assert!(!is_open(&app));
    let again = App::game(&dir).unwrap().at_menu();
    assert_eq!(shown(&again.profile), chosen);
    std::fs::remove_dir_all(dir).unwrap();
}

/// Динамик в меню: нажал — голос здоровается, а нет его — меню говорит об этом под «Играть».
#[test]
fn the_speaker_in_the_menu_turns_the_reading_on_and_off() {
    use crate::narrator::{Order, Report};
    let dir = std::env::temp_dir().join(format!("mur-title-aloud-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut app = App::game(&dir).unwrap().at_menu();
    let press = |app: &mut App| {
        app.menu_pick(Aloud, 1);
        app.advance(17);
        std::iter::from_fn(|| app.asks_voice()).collect::<Vec<_>>()
    };
    let told = press(&mut app);
    assert!(matches!(&told[..], [Order::Say(_)]), "{told:?}");
    assert!(App::game(&dir).unwrap().profile.aloud);
    app.hear_voice(Report {
        is_busy: false,
        is_missing: true,
    });
    let warning = |app: &App| app.menu.as_ref().unwrap().warning;
    assert!(warning(&app).unwrap().starts_with("На этом устройстве"));
    assert_eq!(press(&mut app), []);
    assert_eq!(warning(&app), None);
    assert!(!App::game(&dir).unwrap().profile.aloud);
    std::fs::remove_dir_all(dir).unwrap();
}

/// Помощь световой мастерской остаётся включённой и после перезапуска: сам мир о ней молчит, а в файл её
/// дописывает клиент.
#[test]
fn the_workshop_help_is_still_on_after_the_game_was_closed() {
    use mur_glitch_core::world::Help;
    let mut trip = crate::scene::Trip::new("help-file", crate::screen::Device::Keys);
    trip.app.menu_pick(Free, 1);
    trip.live(0.5);
    assert_eq!(trip.scene().world().help(), Help::Folded);
    trip.scene().world_mut_for_tests().show_help(true);
    trip.scene().touched = true;
    trip.app.store().unwrap();
    let mut again = App::game(&trip.folder).unwrap().at_menu();
    again.menu_pick(Resume, 1);
    for _ in 0..30 {
        again.advance(17);
    }
    assert_eq!(again.scene.unwrap().world().help(), Help::Shown);
}

/// Падение игры записано: меню зовёт рассказать о нём, отчёт его называет, а второй раз не зовёт.
#[test]
fn a_crash_is_offered_to_report_once() {
    let dir = std::env::temp_dir().join(format!("mur-title-crash-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    let crash = "panicked at src/scene.rs:1:1:\nне вышло";
    std::fs::write(dir.join(crate::problem::CRASH), crash).unwrap();
    let mut app = App::game(&dir).unwrap().at_menu();
    assert_eq!(app.menu.as_ref().unwrap().warning, Some(CRASHED));
    app.menu_pick(Report, 1);
    assert!(app.asks_share().is_none());
    let report = app.asks_report().expect("отчёт ждёт буфера обмена");
    assert!(app.asks_report().is_none());
    assert!(report.starts_with("Мур-Глитч на Rust · "), "{report}");
    assert!(
        report.contains(crash) && report.contains("кадр 640×360"),
        "{report}"
    );
    // Обычное письмо и неудача буфера не снимают напоминание о сбое.
    app.shared(true);
    assert!(app.has_crash());
    app.reported(false);
    assert_eq!(
        app.menu.as_ref().unwrap().warning,
        Some("Не скопировалось. Нажми ещё раз")
    );
    assert!(app.has_crash());
    let mut app = App::game(&dir).unwrap().at_menu();
    assert_eq!(app.menu.as_ref().unwrap().warning, Some(CRASHED));
    app.menu_pick(Report, 1);
    assert_eq!(app.asks_report().as_deref(), Some(report.as_str()));
    app.reported(true);
    let copied = Some("Скопировано — вставьте в письмо или чат");
    assert_eq!(app.menu.as_ref().unwrap().warning, copied);
    let again = App::game(&dir).unwrap().at_menu();
    assert_eq!(again.menu.as_ref().unwrap().warning, None);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_atelier_and_workshop_share_idle_hover_and_pressed_colors() {
    let dir = std::env::temp_dir().join(format!("mur-title-palette-{}", std::process::id()));
    let colors = |item: Pick| {
        let mut app = App::game(&dir).unwrap().at_menu();
        let (_, (x, y, w, h)) = ITEMS.into_iter().find(|&(key, _)| key == item).unwrap();
        let edge = (y as usize) * crate::WIDTH + (x as usize) + 6;
        let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
        let mut sample = |app: &App| {
            app.render(&mut pixels);
            (pixels[edge], pixels[edge + 4 * crate::WIDTH])
        };
        let (x, y) = (x + w / 2, y + h / 2);
        let idle = sample(&app);
        app.hover(x, y);
        let hot = sample(&app);
        app.pointer(0, x, y, true);
        let pressed = sample(&app);
        assert_ne!(idle, hot);
        assert_ne!(hot, pressed);
        [idle, hot, pressed]
    };
    assert_eq!(colors(Workshop), colors(Sew));
    std::fs::remove_dir_all(dir).unwrap();
}

/// Кнопка. Надпись тоже крупная, если влезает.
pub(crate) fn wide_button(c: &mut Canvas<'_>, rect: Rect, label: &str, chosen: bool, fill: u32) {
    panel(c, rect, if chosen { MINT } else { BORDER }, fill);
    wide_label(c, rect, label);
}

pub(crate) fn wide_label(c: &mut Canvas<'_>, rect: Rect, label: &str) {
    let (x, y, wide, tall) = rect;
    let size = if text::width(label, 2) < wide - 6 {
        2
    } else {
        1
    };
    centered(
        c,
        x + wide / 2,
        y + (tall - 7 * size) / 2,
        size,
        label,
        TEXT,
    );
}

/// Главная команда сохраняет зелёную заливку при наведении и нажатии.
pub(crate) const fn primary(on: bool, held: bool) -> u32 {
    match (on, held) {
        (true, true) => 0x34b496,
        (true, false) => PLAY_HOVER,
        (false, _) => PLAY_FILL,
    }
}

/// Цвет кнопки под рамкой и под пальцем: нажатая загорается, а не темнеет — край светлой из-под пальца виден.
pub(crate) const fn shade(on: bool, held: bool) -> u32 {
    match (on, held) {
        (true, true) => 0x30696a,
        (true, false) => 0x25445b,
        (false, _) => INK,
    }
}

fn button(c: &mut Canvas<'_>, rect: Rect, label: &str, selected: bool, fill: u32) {
    panel(c, rect, if selected { MINT } else { BORDER }, fill);
    let (x, y, w, h) = rect;
    centered(c, x + w / 2, y + (h - 7) / 2, 1, label, TEXT);
}

impl App {
    /// Интерактивная игра. Даже если последний файл от сервера или повреждён,
    /// «Играть» ведёт в главу, а «Свободная игра» — в лагерь нового мира.
    pub fn at_menu(mut self) -> Self {
        // Язык нового игрока сейчас запишется, и след на диске появится.
        let is_new = !worlds::has_player(&self.worlds, self.saves.as_deref());
        self.find_worlds();
        self.page = None;
        self.menu = Some(Menu {
            focus: Play,
            steered: false,
            start: Start::default(),
            elapsed: 0,
            warning: self.has_crash().then_some(CRASHED),
            editor: None,
            lobby: None,
            atelier: None,
            chapters: None,
            letters: None,
            about: None,
            settings: None,
            update: None,
            album: None,
            waiting: Waiting::default(),
            hum: Default::default(),
            daily: daily::Card::new(self.today(), &self.own),
            company: Default::default(),
            fish: worlds::Wallet::default()
                .open(&self.worlds, &self.profile)
                .fish
                .unwrap_or(0),
            is_new,
        });
        self
    }

    /// Сколько новинок игрок ещё не видел.
    fn fresh_news(&self) -> usize {
        let is_new = self.menu.as_ref().is_some_and(|menu| menu.is_new);
        if is_new && self.profile.news.is_none() {
            0
        } else {
            news::unseen(self.profile.news)
        }
    }

    /// Каких кнопок в меню сейчас нет.
    fn hidden(&self) -> Vec<Pick> {
        let corner = self.corner().is_none().then_some(Update);
        let album = (!self.has_album()).then_some(Album);
        corner.into_iter().chain(album).collect()
    }

    /// Кнопка в углу. Новая версия важнее: обновится игра — и новинок станет больше.
    fn corner(&self) -> Option<Corner> {
        if self.updates.found().is_some() {
            Some(Corner::Update)
        } else {
            (self.fresh_news() > 0).then_some(Corner::News)
        }
    }

    /// Больше об этих новинках не напоминать.
    pub(crate) fn see_news(&mut self) {
        let all = news::ALL as i64;
        if self.profile.news != Some(all) {
            self.profile.news = Some(all);
            // Не записалось — позовём ещё раз, когда игру откроют снова.
            let _ = worlds::set(&self.worlds, "ui", "news", all.into());
        }
    }

    /// Открылся лист «Что нового»: достать значки и прочесть его вслух. А ушли с него — голос молчит.
    fn read_news(&mut self) {
        self.narrator.hush();
        let fresh = self.fresh_news();
        let about = self.menu.as_mut().and_then(|menu| menu.about.as_mut());
        let Some(page) = about else { return };
        let lines = page.spoken();
        if lines.is_empty() {
            return;
        }
        if page.gallery.is_none() {
            let catalog = Catalog::new(Biome::Meadow);
            page.gallery = Some(Gallery::of(&catalog, &mut self.gallery));
            page.fresh = fresh;
        }
        for (i, text) in lines.into_iter().enumerate() {
            let rank = if i == 0 { Rank::Page } else { Rank::Letter };
            self.narrator.tell(Line {
                rank,
                text,
                tone: 0,
            });
        }
        self.see_news();
    }

    /// Сделать то, о чём просит «Об игре».
    fn heed_about(&mut self, plea: Option<about::Plea>) {
        let menu = self.menu.as_mut().unwrap();
        match plea {
            None => {}
            Some(about::Plea::Close) => {
                menu.about = None;
                self.narrator.hush();
            }
            Some(about::Plea::Read) => self.read_news(),
            Some(about::Plea::Copy(addresses)) => self.letter = Some(addresses),
            Some(about::Plea::Set(key, on)) => {
                let written = self.set_setting("access", key, on.into());
                self.tell_about(if written { "" } else { NOT_KEPT });
            }
            Some(about::Plea::Files) => {
                let is_ready = self.show_records();
                self.tell_about(if is_ready { "" } else { NOT_OPEN });
            }
        }
    }

    /// Ответить на открытой странице «Об игре» и показать, что теперь выбрано.
    fn tell_about(&mut self, words: &'static str) {
        let (records, drawings) = (self.records(), self.profile.drawings);
        let about = self.menu.as_mut().and_then(|menu| menu.about.as_mut());
        if let Some(about) = about {
            (about.told, about.records, about.drawings) = (words, records, drawings);
        }
    }

    /// Сделать то, о чём просят «Настройки».
    fn heed_settings(&mut self, plea: Option<settings::Plea>) {
        match plea {
            None => {}
            Some(settings::Plea::Close) => self.menu.as_mut().unwrap().settings = None,
            Some(settings::Plea::Set(section, key, value)) => {
                self.tell_settings("");
                if !self.set_setting(section, key, value) {
                    self.tell_settings(NOT_KEPT);
                }
                if key == "sound" {
                    // Сразу слышно, как стало.
                    self.voice.play(Cue {
                        sound: Sound::Pickup,
                        at: None,
                        volume: -6.,
                        pitch: 1.0.into(),
                    });
                }
            }
            Some(settings::Plea::Call(on)) => {
                let written = self.switch_calls(on);
                self.tell_settings(if written { "" } else { NOT_KEPT });
            }
        }
    }

    /// Ответить на открытой странице «Настройки».
    pub(crate) fn tell_settings(&mut self, words: &'static str) {
        let calls = self.is_called();
        let page = self.menu.as_mut().and_then(|menu| menu.settings.as_mut());
        if let Some(page) = page {
            (page.told, page.calls) = (words, calls);
        }
    }

    /// Сказать на открытых «Настройках», а закрыты они — под «Играть».
    pub(crate) fn menu_tells(&mut self, words: &'static str) {
        self.tell_settings(words);
        if let Some(menu) = self.menu.as_mut().filter(|menu| menu.settings.is_none()) {
            menu.warning = Some(words);
        }
    }

    /// Телефон не разрешил уведомления, и зов выключился сам.
    pub(crate) fn menu_calls_denied(&mut self) {
        self.menu_tells(DENIED);
    }

    /// Лёг ли в буфер обмена узор из ателье или адреса со страницы «Взрослым».
    pub(super) fn menu_shared(&mut self, done: bool) {
        if self.pattern_shared(done) {
            return;
        }
        let about = self.menu.as_mut().and_then(|menu| menu.about.as_mut());
        if let Some(about) = about {
            about.told = if done {
                "Скопировано — вставьте в письмо или чат"
            } else {
                "Не скопировалось. Нажми ещё раз"
            };
        }
    }

    /// Лёг ли отчёт о проблеме в буфер обмена: строка под «Играть» скажет.
    pub(super) fn menu_reported(&mut self, done: bool) {
        if let Some(menu) = &mut self.menu {
            menu.warning = Some(if done {
                "Скопировано — вставьте в письмо или чат"
            } else {
                "Не скопировалось. Нажми ещё раз"
            });
        }
    }

    pub(super) fn in_menu(&self) -> bool {
        self.menu.is_some() && self.scene.is_none() && self.page.is_none()
    }

    /// Набирают ли имя, номер мира, код или адрес друга.
    pub fn naming(&self) -> bool {
        let types = |menu: &Menu| {
            menu.editor.is_some() || menu.lobby.as_ref().is_some_and(Lobby::is_typing)
        };
        self.workshop_typing()
            || self.has_name_box()
            || self.in_menu() && self.menu.as_ref().is_some_and(types)
    }

    pub fn type_name(&mut self, ch: char) {
        self.feel(|app| app.heed_letter(ch));
    }

    fn heed_letter(&mut self, ch: char) {
        if self.workshop_char(ch) {
            return;
        }
        if self.has_name_box() {
            return self.name_char(ch);
        }
        let Some(menu) = &mut self.menu else { return };
        if let Some(editor) = &mut menu.editor {
            let result = editor.type_char(ch);
            self.edit_name(result);
        } else if let Some(lobby) = &mut menu.lobby {
            let plea = lobby.type_char(ch);
            self.heed_lobby(plea);
        }
    }

    pub(super) fn menu_key(&mut self, a: Action) {
        let menu = self.menu.as_mut().unwrap();
        menu.steered = true;
        if menu.atelier.is_some() {
            return self.atelier_key(a);
        }
        if let Some(editor) = &mut menu.editor {
            let result = editor.key(a);
            return self.edit_name(result);
        }
        if let Some(about) = &mut menu.about {
            let plea = about.key(a);
            return self.heed_about(plea);
        }
        if let Some(page) = &mut menu.settings {
            let plea = page.key(a, &self.profile);
            return self.heed_settings(plea);
        }
        if let Some(page) = &mut menu.update {
            let spot = page.key(&self.updates, a);
            return self.heed_update(spot);
        }
        if let Some(lobby) = &mut menu.lobby {
            let plea = lobby.key(a);
            return self.heed_lobby(plea);
        }
        if let Some(letters) = &mut menu.letters {
            let plea = letters.key(a);
            return self.heed_letters(plea);
        }
        if let Some(chapters) = &mut menu.chapters {
            let plea = chapters.key(a);
            return self.heed_chapters(plea);
        }
        if menu.album.is_some() {
            return self.album_key(a);
        }

        let pick = menu.focus;
        let way = match a {
            Action::Enter | Action::Jump | Action::Use => return self.menu_pick(pick, 1),
            Action::Left if pick.turns() => return self.menu_pick(pick, -1),
            Action::Right if pick.turns() => return self.menu_pick(pick, 1),
            Action::Left => (-1, 0),
            Action::Right => (1, 0),
            Action::Up => (0, -1),
            Action::Down | Action::Save => (0, 1),
            Action::Close => {
                menu.focus = Quit;
                return;
            }
            _ => return,
        };
        let hidden = self.hidden();
        let menu = self.menu.as_mut().unwrap();
        menu.focus = beside(pick, way, &hidden);
        menu.warning = None;
    }

    /// «Назад» телефона: закрыть верхнюю страницу. `false` — открыто само меню.
    pub(super) fn menu_back(&mut self) -> bool {
        let menu = self.menu.as_mut().unwrap();
        if menu.atelier.is_some() {
            self.atelier_key(Action::Close);
            return true;
        }
        if menu.editor.take().is_some() {
            return true;
        }
        if let Some(about) = &mut menu.about {
            let plea = about.key(Action::Close);
            self.heed_about(plea);
            return true;
        }
        if let Some(page) = &mut menu.settings {
            let plea = page.key(Action::Close, &self.profile);
            self.heed_settings(plea);
            return true;
        }
        if menu.update.is_some() {
            self.heed_update(Some(update::Spot::Back));
            return true;
        }
        if let Some(letters) = &mut menu.letters {
            let plea = letters.key(Action::Close);
            self.heed_letters(plea);
            return true;
        }
        if let Some(chapters) = &mut menu.chapters {
            let plea = chapters.key(Action::Close);
            self.heed_chapters(plea);
            return true;
        }
        if menu.album.is_some() {
            self.press_album(album::Spot::Back);
            return true;
        }
        let Some(lobby) = &mut menu.lobby else {
            return false;
        };
        let plea = lobby.key(Action::Close);
        self.heed_lobby(plea);
        true
    }

    pub(super) fn menu_target(&self, (x, y): (i32, i32)) -> Option<Target> {
        let (left, top) = self.frame.stage();
        let (x, y) = (x - left, y - top);
        let menu = self.menu.as_ref()?;
        if let Some(atelier) = &menu.atelier {
            return atelier.hit(x, y).map(Target::Atelier);
        }
        if let Some(editor) = &menu.editor {
            return editor.hit(x, y).map(|(row, col)| Target::Letter(row, col));
        }
        if let Some(about) = &menu.about {
            return about.hit(x, y).map(Target::About);
        }
        if let Some(page) = &menu.settings {
            return page.hit(&self.profile, x, y).map(Target::Settings);
        }
        if let Some(page) = &menu.update {
            return page.hit(&self.updates, x, y).map(Target::Update);
        }
        if let Some(lobby) = &menu.lobby {
            return lobby.hit(x, y).map(Target::Lobby);
        }
        if let Some(letters) = &menu.letters {
            return letters.hit(x, y).map(Target::Letters);
        }
        if let Some(chapters) = &menu.chapters {
            return chapters.hit(x, y).map(Target::Chapters);
        }
        if let Some(page) = &menu.album {
            return page.hit(x, y).map(Target::Album);
        }
        let hidden = self.hidden();
        hit(x, y).filter(|target| !matches!(target, Target::Item(pick, _) if hidden.contains(pick)))
    }

    pub(super) fn menu_release(&mut self, target: Target, at: (i32, i32)) {
        if !self.in_menu() || self.menu_target(at) != Some(target) {
            return;
        }
        match target {
            Target::Item(pick, side) => self.menu_pick(pick, side),
            Target::Atelier(spot) => self.atelier_press(spot),
            Target::Chapters(spot) => {
                let chapters = self.menu.as_mut().unwrap().chapters.as_mut().unwrap();
                let plea = chapters.press(spot);
                self.heed_chapters(plea);
            }
            Target::Letters(spot) => {
                let letters = self.menu.as_mut().unwrap().letters.as_mut().unwrap();
                let plea = letters.press(spot);
                self.heed_letters(plea);
            }
            Target::About(spot) => {
                let about = self.menu.as_mut().unwrap().about.as_mut().unwrap();
                let plea = about.press(spot);
                self.heed_about(plea);
            }
            Target::Settings(spot) => {
                let page = self.menu.as_mut().unwrap().settings.as_mut().unwrap();
                let plea = page.press(spot, &self.profile);
                self.heed_settings(plea);
            }
            Target::Update(spot) => self.heed_update(Some(spot)),
            Target::Album(spot) => self.press_album(spot),
            Target::Letter(row, col) => {
                let editor = self.menu.as_mut().unwrap().editor.as_mut().unwrap();
                let result = editor.tap(row, col);
                self.edit_name(result);
            }
            Target::Lobby(spot) => {
                let lobby = self.menu.as_mut().unwrap().lobby.as_mut().unwrap();
                let plea = lobby.press(spot);
                self.heed_lobby(plea);
            }
        }
    }

    /// Открыть «Играть вместе». С `end` — рассказать, чем кончилась прошлая игра.
    pub(super) fn open_lobby(&mut self, end: Option<End>) {
        let recent = self.profile.recent_ips.first().cloned();
        let mut lobby = Lobby::open(end, recent, &self.worlds);
        lobby.knows_rules = self.profile.knows_rules;
        lobby.pass.passport = self.profile.passport.clone();
        lobby.pass.zone = self.zone;
        lobby.has_hearth = self.server.can_raise() && !self.own.is_empty();
        if let Some(menu) = &mut self.menu {
            lobby.crowd = menu.company.players();
            (menu.lobby, menu.warning) = (Some(lobby), None);
        }
    }

    /// Открыть там дорогу в свой мир за открытой дверью.
    pub(super) fn go_home(&mut self, at: SocketAddr, title: &str) {
        let me = self.me();
        let menu = self.menu.as_mut();
        if let Some(lobby) = menu.and_then(|menu| menu.lobby.as_mut()) {
            lobby.secret = self.profile.secret as u64;
            lobby.go_home(at, title, me);
        }
    }

    /// Дороги туда нет, и почему.
    pub(super) fn tell_road(&mut self, words: &str) {
        let menu = self.menu.as_mut();
        if let Some(lobby) = menu.and_then(|menu| menu.lobby.as_mut()) {
            lobby.stop(words);
        }
    }

    /// Сказать на странице «Играть вместе», почему игра в гостях кончилась.
    pub(super) fn tell_lobby(&mut self, words: &str) {
        let menu = self.menu.as_mut();
        if let Some(lobby) = menu.and_then(|menu| menu.lobby.as_mut()) {
            lobby.say(words);
        }
    }

    /// Мир, в котором только что играли, сломался, и хозяин пришлёт его заново.
    pub(super) fn wait_for_world(&mut self, visit: Visit, is_home: bool) {
        let menu = self.menu.as_mut();
        if let Some(lobby) = menu.and_then(|menu| menu.lobby.as_mut()) {
            lobby.wait(visit, is_home);
        }
    }

    /// Правила игры по сети прочитаны.
    pub(super) fn learn_rules(&mut self) {
        if !std::mem::replace(&mut self.profile.knows_rules, true) {
            // Не записалось — покажем их и в следующий раз.
            let _ = worlds::set(&self.worlds, "net", "rules_seen", true.into());
        }
    }

    /// Сделать то, о чём просит эта страница.
    fn heed_lobby(&mut self, plea: Option<Plea>) {
        let menu = self.menu.as_mut().unwrap();
        match plea {
            None => {}
            Some(Plea::Close) => menu.lobby = None,
            Some(Plea::Agree) => self.learn_rules(),
            Some(Plea::Adults) => {
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                self.menu.as_mut().unwrap().about = Some(about::Page::adults(lang));
                self.tell_about("");
            }
            Some(Plea::Host) => {
                menu.lobby = None;
                let has_world = self.first_playable().is_some();
                self.menu_pick(if has_world { Resume } else { Free }, 1);
                self.invite();
            }
            Some(Plea::Hearth) => self.go_to_hearth(),
            Some(Plea::Knock(place, key)) => {
                let me = self.me();
                let secret = self.profile.secret as u64;
                let menu = self.menu.as_mut().unwrap();
                if let Some(lobby) = &mut menu.lobby {
                    lobby.secret = secret;
                    lobby.knock(place, key, me);
                }
            }
            Some(Plea::Paste) => self.pasting = true,
        }
    }

    /// Постучаться к другу по этому проводу.
    #[cfg(test)]
    pub(super) fn knock_over(&mut self, wire: Box<dyn mur_glitch_net::Wire>, at: SocketAddr) {
        let me = self.me();
        let mut lobby = Lobby::default();
        lobby.secret = self.profile.secret as u64;
        lobby.knock_over(wire, at, 0, me);
        self.menu.as_mut().unwrap().lobby = Some(lobby);
    }

    /// Кого напевает котик: места своей рощи, а за ними — миры, которые поют его самого.
    fn hum_names(&self) -> Vec<Name> {
        let grove = far_choir(&self.profile.grove).into_iter();
        let grove = grove.map(|(_, name)| name);
        grove.chain(self.singing_worlds()).collect()
    }

    /// В меню прошло столько миллисекунд.
    pub(super) fn advance_menu(&mut self, ms: u32) {
        self.check_midnight();
        let menu = self.menu.as_mut().unwrap();
        menu.advance(ms);
        let is_musical = self.profile.music && self.profile.sound > 0;
        let seconds = f64::from(ms.min(250)) / 1000.;
        let mut hum = std::mem::take(&mut menu.hum);
        if let Some(notes) = hum.step(seconds, || self.hum_names(), is_musical) {
            self.voice.sing(notes);
        }
        self.menu.as_mut().unwrap().hum = hum;
        if self.updates.advance(ms) {
            self.launch_update();
        }
        self.mind_hearth(ms);
        let menu = self.menu.as_mut().unwrap();
        if let Some(page) = &mut menu.album {
            page.sending.step(seconds);
        }
        if menu.is_plain() {
            self.server.look(ms);
            if self.profile.knows_rules {
                menu.company.advance(ms, &self.worlds);
            }
        }
        let came = menu.lobby.as_mut().and_then(|lobby| lobby.advance(ms));
        let mut lobby = menu.lobby.iter_mut();
        if lobby.any(|lobby| std::mem::take(&mut lobby.is_misfit)) {
            self.updates.hurry();
        }
        let mut lobby = menu.lobby.iter_mut();
        if lobby.any(|lobby| std::mem::take(&mut lobby.wants_heir)) {
            return self.replace_server();
        }
        if let Some((world, visit, is_back)) = came {
            let lobby = menu.lobby.take();
            let is_home = lobby.as_ref().is_some_and(|lobby| lobby.is_home);
            if is_back {
                self.come_back(world, visit);
            } else {
                let place = lobby.and_then(|lobby| lobby.place(visit.host()));
                self.visit(world, visit, place);
            }
            self.server.is_inside = is_home;
            return;
        }
        let awaited = menu.awaited(&self.updates, Lang::default());
        let done = awaited.map(|awaited| awaited.done);
        menu.waiting.step(done, self.profile.less_glitch, ms);
    }

    /// Что открыто, для проверки на эмуляторе. `typed` — сколько знаков кода уже набрали.
    pub(super) fn menu_summary(&self) -> String {
        let lobby = self.menu.as_ref().and_then(|menu| menu.lobby.as_ref());
        let typed = lobby.and_then(Lobby::typed);
        let typed = typed.map_or(String::new(), |count| format!(" typed={count}"));
        let chapters = self.menu.as_ref().and_then(|menu| menu.chapters.as_ref());
        let chosen = chapters.map_or(String::new(), |list| format!(" chapter={}", list.chosen()));
        // Один — вышла новая версия, два — открыта страница о ней.
        let is_open = self.menu.as_ref().is_some_and(|menu| menu.update.is_some());
        let update = match self.updates.found() {
            Some(_) => format!(" update={}", 1 + u8::from(is_open)),
            None => String::new(),
        };
        format!("menu=1 worlds={}{typed}{chosen}{update}", self.own.len())
    }

    /// Дать меню то, что игрок скопировал.
    pub(super) fn paste_code(&mut self, text: &str) {
        self.accept_pattern(text);
        let menu = self.menu.as_mut();
        if let Some(lobby) = menu.and_then(|menu| menu.lobby.as_mut()) {
            lobby.paste(text);
        }
    }

    fn edit_name(&mut self, result: name::Result) {
        let menu = self.menu.as_mut().unwrap();
        match result {
            name::Result::Stay => return,
            name::Result::Cancel => (),
            name::Result::Save(nick) => {
                if worlds::set(
                    &self.worlds,
                    "profile",
                    "nick",
                    Variant::String(nick.clone()),
                )
                .is_err()
                {
                    menu.warning = Some("Не удалось записать имя");
                } else {
                    self.profile.nick = Some(nick);
                }
            }
        }
        menu.editor = None;
        menu.focus = Play;
    }

    fn menu_pick(&mut self, pick: Pick, delta: i32) {
        let corner = self.corner();
        let menu = self.menu.as_mut().unwrap();
        menu.warning = None;
        menu.focus = Play;
        match pick {
            Play => match self.profile.next_chapter() {
                Some(chapter) => self.open_flight(chapter),
                None => self.menu_pick(Free, 1),
            },
            Free => {
                self.page = Some(Page::new(SEEDS[0], menu.start));
                self.enter(None);
            }
            Land => (menu.start, menu.focus) = (menu.start.turn(delta), pick),
            Chapters => self.open_chapters(),
            Resume if self.own.is_empty() => {
                menu.warning = Some("Своих миров пока нет");
            }
            Daily => self.enter_today(),
            Workshop => {
                self.page = Some(Page::new(SEEDS[0], menu.start));
                self.change_screen();
                self.open_workshop(true);
            }
            Resume | Worlds => {
                let start = menu.start;
                self.find_worlds();
                let last = if pick == Resume {
                    self.first_playable()
                } else {
                    self.first_in_atlas()
                };
                if pick == Resume && last.is_none() && !self.own.is_empty() {
                    self.menu.as_mut().unwrap().warning = Some("Нет доступных одиночных миров");
                    return;
                }
                self.change_screen();
                self.refusal = None;
                self.page = Some(match last {
                    Some(i) => self.own_page(i),
                    None => Page::new(SEEDS[0], start),
                });
                if pick == Resume && last.is_some() {
                    self.enter(None);
                }
            }
            Together => self.open_lobby(None),
            Sew => self.open_atelier(),
            Album => {
                menu.focus = Album;
                self.open_album_page();
            }
            Language => {
                let next = crate::tr::Lang::from_code(&self.profile.language).next();
                let code = next.code().to_owned();
                if worlds::set(
                    &self.worlds,
                    "ui",
                    "language",
                    Variant::String(code.clone()),
                )
                .is_ok()
                {
                    crate::tr::forget_launch_language();
                    self.profile.language = code;
                } else {
                    menu.warning = Some("Не удалось запомнить язык");
                }
                menu.focus = Language;
            }
            Quit => self.quitting = true,
            Report => {
                menu.focus = Report;
                self.ask_report();
            }
            About => {
                menu.focus = About;
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                self.menu.as_mut().unwrap().about = Some(about::Page::about(lang));
                self.tell_about("");
            }
            Settings => {
                menu.focus = Settings;
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                let calls = self.calls.as_ref().map(Calls::is_on);
                menu.settings = Some(settings::Page::new(lang, self.home, calls));
            }
            Aloud => {
                menu.focus = Aloud;
                let on = Variant::Bool(!self.profile.aloud);
                if !self.set_setting("access", "aloud", on) {
                    self.menu.as_mut().unwrap().warning = Some(NOT_KEPT);
                }
            }
            Update if corner == Some(Corner::News) => {
                // Закроют страницу — кнопки в углу уже не будет, и рамка ждёт на «Играть».
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                self.menu.as_mut().unwrap().about = Some(about::Page::news(lang));
                self.read_news();
            }
            Update => {
                menu.focus = Update;
                self.press_update();
            }
            Name => {
                let nick = self.profile.nick.as_deref().unwrap_or(DEFAULT_NICK);
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                menu.editor = Some(name::Editor::new(nick, lang));
            }
            Random | Reset | Part(_) => {
                let mut look = self.profile.look;
                match pick {
                    Reset => look = 0x0240,
                    Random => {
                        let mut n = menu.elapsed.wrapping_mul(2654435761) ^ u64::from(look);
                        for (i, names) in PARTS.iter().enumerate() {
                            look = dress(look, i, (n % names.len() as u64) as usize);
                            n = n.rotate_right(11).wrapping_add(17);
                        }
                    }
                    Part(i) => {
                        let pos = (part(look, i) as i32 + delta).rem_euclid(PARTS[i].len() as i32);
                        look = dress(look, i, pos as usize);
                        menu.focus = pick;
                    }
                    _ => unreachable!(),
                }
                if worlds::set(
                    &self.worlds,
                    "profile",
                    "look",
                    Variant::Int(i64::from(look)),
                )
                .is_ok()
                {
                    self.profile.look = look;
                } else {
                    menu.warning = Some("Не удалось записать облик");
                }
            }
        }
    }

    /// Страница чего-то ждёт: полоска и котик на ней.
    fn draw_waiting(&self, c: &mut Canvas<'_>) {
        let menu = self.menu.as_ref().unwrap();
        if let Some(awaited) = menu.awaited(&self.updates, c.lang) {
            let calm = self.profile.less_glitch;
            menu.waiting.draw(c, awaited, &self.profile, calm);
        }
    }

    pub(super) fn draw_menu(&self, canvas: &mut Canvas<'_>) {
        let menu = self.menu.as_ref().unwrap();
        let tick = if self.calm_at_start || self.profile.less_glitch {
            0
        } else {
            menu.elapsed * 60 / 1000
        };
        portrait::sky(canvas, self.frame.size, tick);
        let (left, top) = self.frame.stage();
        let c = &mut canvas.part((left, top), STAGE.size);
        if let Some(atelier) = &menu.atelier {
            let at = if menu.steered {
                Some(atelier.focus)
            } else {
                atelier.hit(self.cursor.0 - left, self.cursor.1 - top)
            };
            return atelier.draw(c, &atelier.preview, tick, at);
        }
        let lang = c.lang;
        // Название игры — имя собственное: латиницей и без турецкой точки над I.
        c.lang = Default::default();
        let brand = if lang == Default::default() {
            "МУР-ГЛИТЧ"
        } else {
            "MUR-GLITCH"
        };
        centered(c, 320, 20, 3, brand, MINT);
        c.lang = lang;
        // Друзья уже там: об этом стоит сказать раньше, чем о геймпаде. Сперва — о своём мире.
        let company = match self.server.players() {
            0 => menu.company.words(lang),
            count => {
                let slots = [("count", &*count.to_string())];
                Some(lang.fill("Дверь открыта: котиков в твоём мире — {count}", &slots))
            }
        };
        match company {
            Some(words) => centered(c, 320, 55, 1, &words, GOLD),
            None => centered(c, 320, 55, 1, lang.text(menu.line(self.device)), LIGHT),
        }
        let held = self.touches.values().find_map(|touch| match touch {
            crate::Touch::Menu(target) => Some(*target),
            _ => None,
        });
        let pointed = self
            .menu_target(self.cursor)
            .filter(|target| !menu.steered && held.is_none_or(|pressed| pressed == *target));
        if let Some(editor) = &menu.editor {
            let at = match pointed {
                Some(Target::Letter(row, col)) => Some((row, col)),
                _ => None,
            };
            return editor.draw(c, menu.steered, at, held.is_some());
        }
        if let Some(about) = &menu.about {
            let at = match pointed {
                Some(Target::About(spot)) => Some(spot),
                _ => None,
            };
            return about.draw(c, menu.steered, at, held.is_some());
        }
        if let Some(page) = &menu.settings {
            let at = match pointed {
                Some(Target::Settings(spot)) => Some(spot),
                _ => None,
            };
            return page.draw(c, &self.profile, menu.steered, at, held.is_some());
        }
        if let Some(page) = &menu.update {
            let at = match pointed {
                Some(Target::Update(spot)) => Some(spot),
                _ => None,
            };
            page.draw(c, &self.updates, menu.steered, at, held.is_some());
            return self.draw_waiting(c);
        }
        if let Some(lobby) = &menu.lobby {
            let at = match pointed {
                Some(Target::Lobby(spot)) => Some(spot),
                _ => None,
            };
            lobby.draw(c, menu.steered, at, held.is_some());
            return self.draw_waiting(c);
        }
        if let Some(letters) = &menu.letters {
            let at = match pointed {
                Some(Target::Letters(spot)) => Some(spot),
                _ => None,
            };
            return letters.draw(c, menu.steered, at, held.is_some());
        }
        if let Some(chapters) = &menu.chapters {
            let at = match pointed {
                Some(Target::Chapters(spot)) => Some(spot),
                _ => None,
            };
            return chapters.draw(c, menu.steered, at, held.is_some());
        }
        if let Some(page) = &menu.album {
            let at = match pointed {
                Some(Target::Album(spot)) => Some(spot),
                _ => None,
            };
            return page.draw(c, &self.profile, menu.steered, at, held.is_some());
        }
        let look = Look(self.profile.look);
        portrait::cat(c, (213, 128), &self.profile, tick, menu.hum.is_on());
        menu.hum
            .draw(c, self.calm_at_start || self.profile.less_glitch);
        c.label(325, 87, 1, lang.text("Как тебя зовут?"), MINT);
        for (pick, rect) in ITEMS {
            let active = |side| {
                if menu.steered {
                    menu.focus == pick
                } else {
                    pointed == Some(Target::Item(pick, side))
                }
            };
            let selected = active(0);
            let pressed = selected && held.is_some();
            let action = |c: &mut Canvas<'_>, rect, words: &str, on| {
                button(c, rect, lang.text(words), on, shade(on, held.is_some()));
            };
            let (x, y, w, h) = rect;
            match pick {
                Name => {
                    panel(c, rect, if selected { MINT } else { BORDER }, BACKGROUND);
                    let nick = self
                        .profile
                        .nick
                        .as_deref()
                        .filter(|s| !s.is_empty())
                        .unwrap_or_else(|| lang.text(DEFAULT_NICK));
                    c.label(x + 9, y + 9, 1, &text::cut(nick, 23), TEXT);
                    c.symbol(x + w - 16, y + 9, 1, &[3, 5, 10, 20, 40, 48, 0], 6, LIGHT);
                }
                Play => {
                    let fill = primary(selected, pressed);
                    panel(c, rect, MINT, fill);
                    if selected {
                        panel(c, (x + 1, y + 1, w - 2, h - 2), MINT, fill);
                    }
                    let next = self.profile.next_chapter();
                    let label = match next {
                        Some(chapter) => {
                            lang.fill("Играть: глава {n}", &[("n", &chapter.number().to_string())])
                        }
                        None => lang.text("Играть").into(),
                    };
                    let middle = x + w / 2;
                    let left = middle - text::width(&label, 2) / 2 - 10;
                    c.symbol(left, y + 9, 2, &[16, 24, 28, 31, 28, 24, 16], 5, TEXT);
                    c.label(left + 20, y + 9, 2, &label, TEXT);
                    let (note, ink) = match (menu.warning, next) {
                        (Some(why), _) => (lang.text(why).to_owned(), GOLD),
                        (None, Some(chapter)) => {
                            let (title, all) = (chapter.book().title, Chapter::ALL.len());
                            let number = chapter.number();
                            let title = lang.text(title);
                            let note = lang.fill(
                                "«{title}» · глава {n} из {all}",
                                &[
                                    ("title", title),
                                    ("n", &number.to_string()),
                                    ("all", &all.to_string()),
                                ],
                            );
                            // Длинному переводу хватит названия главы: номер уже на кнопке.
                            let note = if text::width(&note, 1) <= w {
                                note
                            } else {
                                lang.fill("«{title}»", &[("title", title)])
                            };
                            (note, LIGHT)
                        }
                        (None, None) => {
                            let words = "Все главы пройдены! Дальше — свободная игра";
                            (lang.text(words).to_owned(), LIGHT)
                        }
                    };
                    centered(c, middle, y + h + 5, 1, &note, ink);
                }
                Daily => menu.daily.draw(c, rect, selected, pressed),
                Free => action(c, rect, "Свободная игра", selected),
                Resume if self.own.is_empty() => {
                    panel(c, rect, BORDER, INK);
                    centered(
                        c,
                        x + w / 2,
                        y + (h - 7) / 2,
                        1,
                        lang.text("Продолжить"),
                        BORDER,
                    );
                }
                Resume => action(c, rect, "Продолжить", selected),
                Chapters => action(c, rect, "Главы", selected),
                Worlds => action(c, rect, "Выбрать мир", selected),
                Workshop => action(c, rect, "Мастерская", selected),
                Together => {
                    action(c, rect, "Играть вместе", selected);
                    company::badge(c, rect, menu.company.players());
                }
                Quit => action(c, rect, "Выход", selected),
                Random => action(c, rect, "Случайно", selected),
                Reset => action(c, rect, "Сбросить", selected),
                Sew => action(c, rect, "Ателье", selected),
                Album if self.has_album() => self.draw_album_card(c, selected, pressed),
                Album => {}
                // После падения кнопка золотая: о нём ещё не рассказали.
                Report if self.has_crash() => {
                    panel(c, rect, GOLD, shade(selected, held.is_some()));
                    let words = lang.text("Нашёл ошибку?");
                    centered(c, x + w / 2, y + (h - 7) / 2, 1, words, GOLD);
                }
                Report => action(c, rect, "Нашёл ошибку?", selected),
                About => action(c, rect, "Об игре", selected),
                Settings => action(c, rect, "Настройки", selected),
                Aloud => {
                    let is_on = self.profile.aloud;
                    let words = format!("Вслух: {}", if is_on { "да" } else { "нет" });
                    let words = lang.shown(&words);
                    // Длинному переводу хватит и маленького динамика.
                    let long = text::width(&words, 1);
                    let size = if long + 20 <= w - 6 { 2 } else { 1 };
                    let room = 8 * size + 4;
                    let left = x + (w - long - room) / 2;
                    let (rows, ink) = if is_on {
                        (&SPEAKS, MINT)
                    } else {
                        (&SILENT, LIGHT)
                    };
                    panel(
                        c,
                        rect,
                        if selected { MINT } else { BORDER },
                        shade(selected, pressed),
                    );
                    c.symbol(left, y + (h - 7 * size) / 2, size, rows, 8, ink);
                    c.label(left + room, y + 9, 1, &words, TEXT);
                }
                Update => match self.corner() {
                    Some(Corner::Update) => {
                        update::draw_button(c, &self.updates, selected, pressed);
                    }
                    Some(Corner::News) => news::draw_button(c, rect, selected, pressed),
                    None => {}
                },
                Language => {
                    control(c, rect, selected);
                    let caption = lang.text("Язык · Language: %s").replace("%s", lang.name());
                    // Слово «Language» остаётся всегда: по нему свой язык найдут и те, кто попал в чужой.
                    let caption = if text::width(&caption, 1) <= w - 8 {
                        caption
                    } else {
                        format!("Language: {}", lang.name())
                    };
                    let partial = lang != Default::default();
                    let mid = x + w / 2;
                    centered(c, mid, y + if partial { 8 } else { 15 }, 1, &caption, TEXT);
                    if partial {
                        centered(c, mid, y + 23, 1, lang.text("Перевод в работе"), LIGHT);
                    }
                }
                Land | Part(_) => {
                    action(c, (x, y, h, h), "←", active(-1));
                    action(c, (x + w - h, y, h, h), "→", active(1));
                    let label = if let Part(i) = pick {
                        let (choices, pos) = (PARTS[i], part(look.0, i));
                        // Между стрелками, а у окраса ещё и справа от образца цвета.
                        let room = if i == 0 { 102 } else { w - 2 * h - 4 };
                        part_label(lang.text(choices[pos]), pos, choices.len(), room)
                    } else {
                        menu.start.name(lang)
                    };
                    let middle = x + w / 2;
                    if pick == Land {
                        // Под названием сказано, когда там начнётся история.
                        let label = text::cut(&label, text::fit(w - 2 * h));
                        let tale = lang.text(menu.start.tale()[0]);
                        centered(c, middle, y + 6, 1, &label, TEXT);
                        centered(c, middle, y + 16, 1, tale, GOLD);
                    } else {
                        centered(c, middle, y + (h - 7) / 2, 1, &label, TEXT);
                    }
                    if pick == Part(0) {
                        let fur = look.fur();
                        let byte = |f: f32| (f * 255.).round() as u32;
                        c.rect(
                            x + 31,
                            y + 8,
                            9,
                            10,
                            (byte(fur.r) << 16) | (byte(fur.g) << 8) | byte(fur.b),
                        );
                    }
                }
            }
        }
        c.label(
            123,
            336,
            1,
            &lang.text("Рыбки: %d").replace("%d", &menu.fish.to_string()),
            GOLD,
        );
        if let Some(version) = self.updates.current() {
            let words = lang.text("версия %s").replace("%s", version);
            c.label(632 - text::width(&words, 1), 350, 1, &words, QUIET);
        }
    }
}
