//! «Что нового»: после обновления игра сама рассказывает, что в ней появилось. Кнопка стоит в том же углу меню, откуда
//! звала обновиться, и пропадает, когда страницу открыли. Новому игроку новое всё, его не зовём. А перечитать страницу
//! можно всегда: она есть и в «Об игре».
//!
//! Вышло что-то для игроков — строка в конец [`NEWS`], а перевод — в `i18n/menu.tsv`.

use super::{centered, panel, shade, Rect, BORDER, GOLD, INK, LIGHT, MINT, SPEAKS, TEXT};
use crate::{render::Canvas, scene::Gallery, text, tr::Lang};
use mur_glitch_core::catalog::Item;

/// Чем показать новинку: значок вещи или рисунок семь на восемь точек и его цвет.
enum Picture {
    Thing(Item),
    Sign([u8; 7], u32),
}
use Picture::{Sign, Thing};

const STAR: [u8; 7] = [0x10, 0x10, 0xfe, 0x7c, 0x38, 0x6c, 0x44];
const MOON: [u8; 7] = [0x38, 0x70, 0xe0, 0xe0, 0xe2, 0x7e, 0x3c];
const SHIELD: [u8; 7] = [0xfe, 0xee, 0xc6, 0xee, 0x7c, 0x38, 0x10];
const SUN: [u8; 7] = [0x92, 0x54, 0x38, 0xfe, 0x38, 0x54, 0x92];
const PLAY: [u8; 7] = [0x40, 0x60, 0x70, 0x78, 0x70, 0x60, 0x40];
const HEART: [u8; 7] = [0x6c, 0xfe, 0xfe, 0xfe, 0x7c, 0x38, 0x10];
const TREE: [u8; 7] = [0x38, 0x7c, 0xfe, 0xfe, 0x7c, 0x10, 0x38];
const PHONE: [u8; 7] = [0x3c, 0xa5, 0xa5, 0xa5, 0xa5, 0xbd, 0x3c];
const NOTES: [u8; 7] = [0x3e, 0x22, 0x22, 0x22, 0x66, 0xee, 0x44];
const SHEET: [u8; 7] = [0xfe, 0x82, 0xba, 0x82, 0xba, 0x82, 0xfe];
const LEAF: u32 = 0xf6e9c8;
const CARD: [u8; 7] = [0xff, 0x81, 0xbd, 0xa5, 0x81, 0xe3, 0xff];
const PINK: u32 = 0xff8fa8;
const GREEN: u32 = 0x8fd66a;
const HOUSE: [u8; 7] = [0x10, 0x38, 0x7c, 0xfe, 0x7c, 0x6c, 0x6c];
const DOOR: [u8; 7] = [0x7c, 0x44, 0x44, 0x4c, 0x44, 0x44, 0xfe];
const WINDOW: [u8; 7] = [0xfe, 0x92, 0x92, 0xfe, 0x92, 0x92, 0xfe];
const BELL: [u8; 7] = [0x10, 0x38, 0x38, 0x7c, 0x7c, 0xfe, 0x10];
const KITTEN: [u8; 7] = [0x42, 0x66, 0x7e, 0xdb, 0xff, 0x7e, 0x3c];
const SKY: u32 = 0x9cc8ff;
const ENVELOPE: [u8; 7] = [0x00, 0xfe, 0xc6, 0xaa, 0x92, 0x82, 0xfe];
const STAMP: [u8; 7] = [0xaa, 0x7c, 0xc6, 0x54, 0xc6, 0x7c, 0xaa];
const BOOTH: [u8; 7] = [0xff, 0xb5, 0xff, 0xc3, 0xc3, 0x81, 0xff];
const ROCKET: [u8; 7] = [0x24, 0x3c, 0x24, 0x3c, 0x7e, 0xdb, 0x99];
const BUBBLE: [u8; 7] = [0x7e, 0x81, 0xbd, 0x81, 0x7e, 0x18, 0x10];
const CAMERA: [u8; 7] = [0x18, 0x7e, 0xc3, 0x99, 0x99, 0xc3, 0x7e];
const FLAG: [u8; 7] = [0x40, 0x7c, 0x7f, 0x7c, 0x40, 0x40, 0x40];
const COMIC: [u8; 7] = [0xff, 0x81, 0xa1, 0x89, 0x9d, 0xbf, 0xff];
const LAMP: [u8; 7] = [0x10, 0x38, 0x7c, 0x6c, 0x7c, 0x38, 0x10];
const SPARK: [u8; 7] = [0x10, 0x92, 0x54, 0xee, 0x54, 0x92, 0x10];
const PAW: [u8; 7] = [0x66, 0x66, 0xc3, 0xdb, 0x3c, 0x7e, 0x66];
const SACK: [u8; 7] = [0x24, 0x18, 0x3c, 0x7e, 0xff, 0xff, 0x7e];
const RED: u32 = 0xff6a6a;

/// Новинка: картинка, имя и что с ней делать.
struct News {
    icon: Picture,
    title: &'static str,
    words: &'static str,
}

const fn news(icon: Picture, title: &'static str, words: &'static str) -> News {
    News { icon, title, words }
}

/// От старых к свежим. Профиль помнит, сколько строк игрок уже видел, поэтому новая ложится в конец, а порядок не
/// меняется.
const NEWS: [News; 59] = [
    news(
        Thing(Item::RAINBOW_CORE),
        "Игра стала новой внутри",
        "Быстрее, легче и обновляется сама. Миры, котик и рыбки остались твоими.",
    ),
    news(
        Sign(STAR, GOLD),
        "Звёзды стучат",
        "Дай звезде имя, слетай туда и подружись с её котёнком.",
    ),
    news(
        Thing(Item::LENS),
        "Кир ищет, кто стучит",
        "У антенны стоит доска улик. Неси на неё письма — сложится разгадка.",
    ),
    news(
        Thing(Item::FIREWORK),
        "Новый год во дворе",
        "С 31 декабря по 14 января в сумерках бьёт двенадцать. Смотри на небо!",
    ),
    news(
        Thing(Item::SCREEN),
        "Сервер у себя дома",
        "Мир ждёт всех, кто дома, даже когда его хозяин ушёл спать. Ставит взрослый.",
    ),
    news(
        Thing(Item::COLOR_GLASS),
        "Новый мир котёнка",
        "Посади семечко у рощи и садись в котолёт. Имена там — из кубиков!",
    ),
    news(
        Thing(Item::PIE),
        "Пора печь пироги",
        "Печка, мука, вишни и уголь. Карточка слева вверху подскажет, что куда.",
    ),
    news(
        Sign(SPEAKS, MINT),
        "Игра читает вслух",
        "Нажми на динамик в главном меню — письма, котики и главы заговорят.",
    ),
    news(
        Thing(Item::GONDOLA),
        "Второй круг по планете",
        "Облетел все края? Котолёт зовёт дальше, из края в следующий край.",
    ),
    news(
        Thing(Item::PLANKS),
        "Котёнок строит сам",
        "Построй дома что-нибудь — и в новом мире он повторит твой домик.",
    ),
    news(
        Thing(Item::PETAL_R),
        "История с любого края",
        "Начни где хочешь: стучат теперь везде. Нет озера — бери лепестки с собой.",
    ),
    news(
        Sign(MOON, GOLD),
        "Сказок у звёзд теперь семь",
        "Кто пролил молоко? Кто откусил луну? Семь друзей на звёздах — одна сказка.",
    ),
    news(
        Sign(STAR, MINT),
        "Звёздам отвечают сразу",
        "Стучит новая звезда — звони в ответ. Друзья подождут с песней.",
    ),
    news(
        Thing(Item::CHEST),
        "Общее хозяйство",
        "Поделись один раз — и друг откроет твой сундук в любом краю домашнего сервера.",
    ),
    news(
        Sign(SHIELD, MINT),
        "Ошибка игру не закроет",
        "Игра споткнётся, тут же встанет — и всё на месте: мир, вещи и рыбки.",
    ),
    news(
        Sign(SUN, GOLD),
        "Карточка знает задание дня",
        "Открой «Мир дня» — она шаг за шагом приведёт тебя к цели.",
    ),
    news(
        Sign(PLAY, GOLD),
        "Сказку покажут ещё раз",
        "На доске улик у разгаданной сказки — кнопка. Нажми и смотри снова!",
    ),
    news(
        Sign(HEART, PINK),
        "Погладь планету",
        "Все семь писем сложены? Наведи телескоп на Мурру и погладь её!",
    ),
    news(
        Sign(TREE, GREEN),
        "Деревья кланяются",
        "Все семь писем сложены? Однажды утром деревья поклонятся. Кто это?",
    ),
    news(
        Sign(HOUSE, GOLD),
        "Новоселье у друзей со звёзд",
        "Друзья прилетают в новый мир. Положи блоки на пунктир — и домик готов!",
    ),
    news(
        Sign(DOOR, GOLD),
        "Дверь друзьям",
        "На компьютере мир ждёт друзей и без тебя. Смотри в «Играть вместе»!",
    ),
    news(
        Sign(PHONE, PINK),
        "Стук чувствуется в ладонях",
        "Телефон вздрагивает в такт и мурлычет. Выключить — в настройках.",
    ),
    news(
        Sign(NOTES, GOLD),
        "Имена стали музыкой",
        "Имена, которые ты даёшь, теперь поют. Семь имён — целая песня!",
    ),
    news(
        Sign(WINDOW, GOLD),
        "В новом мире бывает вечер",
        "Построй дачу и попроси цветок спеть: в окошках загорится свет.",
    ),
    news(
        Sign(SHEET, LEAF),
        "Ноты твоей песни",
        "Ищи в журнале, на странице «История». И отправь песню другу!",
    ),
    news(
        Sign(BELL, GOLD),
        "Глава 6: стук из-под снега",
        "Спустись в старую шахту и постучи по тёплой стенке. Тебе ответят!",
    ),
    news(
        Sign(KITTEN, SKY),
        "Котёнок отзывается",
        "Стемнело дома? Позвони в колокольчик — и к тебе слетит огонёк.",
    ),
    news(
        Sign(NOTES, MINT),
        "Котик напевает твою песню",
        "Дай имена тем, кто за озером, — и он запоёт прямо в меню.",
    ),
    news(
        Sign(MOON, SKY),
        "Сказка на ночь",
        "Вечером в новом мире попроси её у котёнка: звёзды расскажут сами.",
    ),
    news(
        Sign(ENVELOPE, LEAF),
        "Ива и Тиша помнят тебя",
        "Прилети в Снег: у печки почты ждут друзья из глав. И подарят карту!",
    ),
    news(
        Sign(CARD, PINK),
        "Открытка другу",
        "Ищи в журнале, на странице «Мир». На марке — твой котик!",
    ),
    news(
        Sign(STAMP, SKY),
        "Стань почтальоном Снега",
        "Возьми у Ивы письмо, а кому оно — покажет голубой конверт.",
    ),
    news(
        Sign(BOOTH, GOLD),
        "Сочини свою сказку",
        "Выбери картинки — и куклы сыграют твою сказку в театре у дерева.",
    ),
    news(
        Sign(ROCKET, MINT),
        "Наши миры снова открыты",
        "«Играть вместе» → «Наши миры»: Мурград и ещё три ждут в гости!",
    ),
    news(
        Sign(BELL, MINT),
        "Миры поют своё имя",
        "Вечером в «Наших мирах» светится земля. Спроси соседа почему — и постучи!",
    ),
    news(
        Sign(BUBBLE, GOLD),
        "Сосед всё помнит",
        "Загляни к нему назавтра: расскажет, кто приходил и что построено.",
    ),
    news(
        Sign(NOTES, PINK),
        "Мир споёт твоё имя",
        "Постучи вечером у таблички соседа в «Наших мирах» — и слушай песню!",
    ),
    news(
        Sign(KITTEN, MINT),
        "Имя для двойника",
        "Вечером в новом мире попроси сказку — и не гонись за тем, кто выйдет!",
    ),
    news(
        Sign(CAMERA, LEAF),
        "Альбом истории",
        "Важные минуты игра снимает сама. Ищи альбом в журнале: «История»!",
    ),
    news(
        Thing(Item::MUSHROOM_POTION),
        "Друг в каждом краю",
        "У каждого лагеря кто-то живёт. Заглядывай к ним — подарят зелье!",
    ),
    news(
        Sign(COMIC, GOLD),
        "Главы начинаются с картинок",
        "Три картинки покажут, что случилось и кому помочь. Жми «Играть»!",
    ),
    news(
        Sign(LAMP, GOLD),
        "Луминара",
        "Дай имена семи местам за озером — и вечером скажи хору одно слово!",
    ),
    news(
        Sign(COMIC, SKY),
        "Кто же стучит?",
        "Сложи письмо из Костяного края — и три картинки всё покажут!",
    ),
    news(
        Sign(FLAG, PINK),
        "Дальняя почта",
        "Собери в Снегу все марки — дадут письма в шесть краёв. И друзья прилетят!",
    ),
    news(
        Sign(SPARK, GOLD),
        "Твоё слово в чужом небе",
        "Спой с хором у озера — и оно загорится в «Наших мирах» и останется там!",
    ),
    news(
        Sign(CAMERA, MINT),
        "На чём остановились",
        "Вернёшься назавтра — игра покажет, что было в прошлый раз и что дальше.",
    ),
    news(
        Sign(ENVELOPE, LEAF),
        "Письма и дневник картинками",
        "У каждой страницы Первой семёрки теперь своя картинка. Открой журнал!",
    ),
    news(
        Sign(KITTEN, MINT),
        "Знакомься: Первая семёрка",
        "Открой журнал, «Кто есть кто». Тронь котика — он помашет и звякнет!",
    ),
    news(
        Sign(HEART, RED),
        "Привет от соседа",
        "Постучи в «Наших мирах» — и сосед передаст с тобой привет в другой мир!",
    ),
    news(
        Sign(ENVELOPE, GOLD),
        "Войди в письмо",
        "Сложи письмо — и побудь тем, кто его написал: «Главы», а там «Письма»!",
    ),
    news(
        Sign(SHEET, LEAF),
        "Записки и сказки картинками",
        "Найдёшь записку — вылетит рисунок. А у сказки звёзд каждая строчка — сценка!",
    ),
    news(
        Sign(SPEAKS, GOLD),
        "Динамик у каждого листка",
        "Коснись его у письма, в журнале или у картинок — и игра прочтёт вслух!",
    ),
    news(
        Sign(BELL, GOLD),
        "Картинка у каждого дела",
        "На карточке слева вверху нарисовано, что делать: звонить, стучать, лететь!",
    ),
    news(
        Thing(Item::APPLE),
        "В гости прямо из дома",
        "Доска котолёта зовёт и к соседям. Возьми три яблока — и лети в гости!",
    ),
    news(
        Sign(BUBBLE, GOLD),
        "Просьбы картинками",
        "Котик просит — и в облачке нарисовано, что принести и сколько!",
    ),
    news(
        Sign(MOON, MINT),
        "Котику снятся сны",
        "Уложи его на лежанку: приснится то, что он узнал, и то, что дальше!",
    ),
    news(
        Sign(PAW, GOLD),
        "Первый час стал мягче",
        "В узкой шахте котик тормозит лапками, а стук снизу слышно и под землёй.",
    ),
    news(
        Sign(SACK, GOLD),
        "Мешок вернут снизу",
        "Дважды не повезло в одном месте? Мешок вылетит из-под земли! Кто его нёс?",
    ),
    news(
        Sign(STAMP, SKY),
        "Открытка от соседа",
        "Пока тебя нет, соседи строят новое — и пишут тебе: прилетай посмотреть!",
    ),
];
/// Сколько новинок всего: это число и помнит профиль. Убрали из списка старую — здесь прибавляется единица.
pub(super) const ALL: usize = NEWS.len();
/// Столько новинок на листе.
const ROWS: usize = 3;
pub(super) const SHEETS: usize = NEWS.len().div_ceil(ROWS);

/// Первая строка листа и расстояние между ними.
const TOP: i32 = 56;
const STEP: i32 = 82;
const PICTURE: i32 = 64;
const LEFT: i32 = 44;
/// Где начинаются слова и сколько букв в их строке: крупно и мелко.
const WORDS: i32 = 122;
const LETTERS: (usize, usize) = (39, 78);

/// Сколько новинок игрок ещё не видел. `seen` — что помнит профиль; пусто — он играл, когда этой страницы не было.
pub(super) fn unseen(seen: Option<i64>) -> usize {
    let seen = usize::try_from(seen.unwrap_or(0)).unwrap_or(0);
    ALL.saturating_sub(seen)
}

/// Новинки листа, свежие первыми, и какая это по счёту от конца.
fn on(sheet: usize) -> impl Iterator<Item = (usize, &'static News)> {
    let fresh = NEWS.iter().rev().enumerate();
    fresh.skip(sheet * ROWS).take(ROWS)
}

/// Что прочтёт голос: сперва название страницы и первая новинка, потом остальные.
pub(super) fn spoken(lang: Lang, sheet: usize) -> Vec<String> {
    let whole = |news: &News| {
        let title = lang.text(news.title);
        let stop = if title.ends_with(['?', '!']) { "" } else { "." };
        format!("{title}{stop} {}", lang.text(news.words))
    };
    let mut lines: Vec<String> = on(sheet).map(|(_, news)| whole(news)).collect();
    if let Some(first) = lines.first_mut().filter(|_| sheet == 0) {
        *first = format!("{}. {first}", lang.text(TITLE));
    }
    lines
}

/// И кнопка в меню, и страница.
pub(super) const TITLE: &str = "Что нового";

/// Строки новинки: крупно, если хватает двух, иначе мелко.
fn rows(words: &str) -> (i32, Vec<String>) {
    let big = text::wrap(words, LETTERS.0);
    if big.len() <= 2 {
        (2, big)
    } else {
        (1, text::wrap(words, LETTERS.1))
    }
}

/// Лист страницы. `fresh` — сколько новинок с конца игрок видит впервые: у них золотая рамка.
pub(super) fn draw(c: &mut Canvas<'_>, gallery: Option<&Gallery>, sheet: usize, fresh: usize) {
    let lang = c.lang;
    for (row, (age, news)) in (0..).zip(on(sheet)) {
        let top = TOP + row * STEP;
        let edge = if age < fresh { GOLD } else { BORDER };
        panel(c, (LEFT, top, PICTURE, PICTURE), edge, INK);
        let side = PICTURE - 16;
        match (&news.icon, gallery) {
            (Thing(item), Some(gallery)) => gallery.show(c, *item, (LEFT + 8, top + 8), side),
            (Sign(rows, ink), _) => c.symbol(LEFT + 9, top + 11, side / 8, rows, 8, *ink),
            (Thing(_), None) => {}
        }
        let title = lang.text(news.title);
        let big = if text::width(title, 2) <= 640 - WORDS - LEFT {
            2
        } else {
            1
        };
        c.label(WORDS, top + 2, big, title, MINT);
        let (big, rows) = rows(lang.text(news.words));
        for (i, row) in (0..).zip(&rows) {
            c.label(WORDS, top + 24 + i * (7 * big + 4), big, row, TEXT);
        }
    }
    let count = format!("{} / {SHEETS}", sheet + 1);
    c.label(560, 32, 1, &count, LIGHT);
}

/// Кнопка в углу меню: такая же, как «Обновить», только спокойная.
pub(super) fn draw_button(c: &mut Canvas<'_>, rect: Rect, on: bool, held: bool) {
    panel(c, rect, if on { TEXT } else { GOLD }, shade(on, held));
    let (x, y, wide, tall) = rect;
    let words = c.lang.text(TITLE);
    centered(c, x + wide / 2, y + (tall - 7) / 2, 1, words, TEXT);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::Trip,
        title::{
            languages::{drawn, russian, LANGUAGES},
            Pick, ITEMS,
        },
        worlds, Action, App, Device,
    };
    use mur_glitch_core::godot::Variant;

    /// Кнопка в углу меню, если она там есть.
    fn corner(app: &App) -> bool {
        drawn(app).iter().any(|line| line == TITLE)
    }

    /// Игрок, который играл в версию без этой страницы, снова открыл игру.
    fn old_friend(name: &str) -> Trip {
        let mut trip = Trip::new(name, Device::Keys);
        worlds::set(&trip.app.worlds, "ui", "language", "ru".into()).unwrap();
        trip.app = App::game(&trip.folder).unwrap().at_menu();
        trip
    }

    #[test]
    fn a_new_player_hears_only_of_what_comes_after_him() {
        let mut trip = Trip::new("news-newcomer", Device::Keys);
        assert!(!corner(&trip.app), "новое для него всё");
        trip.app.menu_pick(Pick::Free, 1);
        assert_eq!(trip.app.profile.news, Some(ALL as i64));
        trip.app = App::game(&trip.folder).unwrap().at_menu();
        assert!(!corner(&trip.app), "и назавтра тоже");
        // Игра обновилась, и в ней появилось две новинки.
        let seen = Variant::from(ALL as i64 - 2);
        worlds::set(&trip.app.worlds, "ui", "news", seen).unwrap();
        trip.app = App::game(&trip.folder).unwrap().at_menu();
        assert!(corner(&trip.app));
        trip.app.menu_pick(Pick::Update, 1);
        let page = trip.app.menu.as_ref().unwrap().about.as_ref().unwrap();
        assert_eq!(page.fresh, 2);
    }

    /// На русском компьютере файла настроек нет, пока в них ничего не меняли. Кто записал мир, тот уже не новичок.
    #[test]
    fn a_world_on_the_disk_is_enough_to_be_an_old_friend() {
        let mut trip = Trip::new("news-wanderer", Device::Keys);
        std::fs::create_dir_all(&trip.app.worlds).unwrap();
        std::fs::write(trip.app.worlds.join("meadow_31337.mgw"), "").unwrap();
        trip.app = App::game(&trip.folder).unwrap().at_menu();
        assert!(corner(&trip.app));
    }

    #[test]
    fn the_button_waits_until_the_page_is_opened_and_then_is_gone() {
        let mut trip = old_friend("news-friend");
        assert!(corner(&trip.app));
        // Рамка доходит до кнопки, Enter открывает страницу, а листает её та же клавиша.
        for action in [Action::Up, Action::Up, Action::Up, Action::Up] {
            trip.app.menu_key(action);
        }
        trip.app.menu_key(Action::Right);
        trip.app.menu_key(Action::Enter);
        let mut seen = Vec::new();
        for sheet in 0..SHEETS {
            let lines = drawn(&trip.app);
            seen.extend(on(sheet).map(|(_, news)| news.title));
            for (_, news) in on(sheet) {
                assert!(lines.iter().any(|line| line == news.title), "{lines:?}");
            }
            // На последнем листе рамка стоит на «Назад».
            trip.app.menu_key(Action::Enter);
        }
        assert!(trip.app.menu.as_ref().unwrap().about.is_none());
        let fresh = NEWS.iter().rev().map(|news| news.title);
        assert_eq!(
            seen,
            Vec::from_iter(fresh),
            "свежие первыми, и каждая один раз"
        );
        assert!(!corner(&trip.app));
        trip.app = App::game(&trip.folder).unwrap().at_menu();
        assert!(!corner(&trip.app), "прочитано раз и навсегда");
        // А перечитать можно из «Об игре», и «Назад» возвращает туда же.
        trip.app.menu_pick(Pick::About, 1);
        trip.app.menu_key(Action::Up);
        trip.app.menu_key(Action::Enter);
        assert!(drawn(&trip.app)
            .iter()
            .any(|line| line == NEWS[ALL - 1].title));
        trip.app.menu_key(Action::Close);
        assert!(drawn(&trip.app).iter().any(|line| line == "Об игре"));
    }

    #[test]
    fn a_newer_version_takes_the_corner() {
        let mut trip = old_friend("news-update");
        trip.app.updates = crate::update::Updates::of("0.94.0", "windows");
        assert!(trip.app.asks_web().is_some());
        assert!(corner(&trip.app));
        let news = crate::update::channel("9.0.0");
        trip.app.web_answered(Some(news.as_bytes()));
        assert!(!corner(&trip.app));
        let (_, (x, y, wide, tall)) = ITEMS
            .into_iter()
            .find(|item| item.0 == Pick::Update)
            .unwrap();
        let (left, top) = trip.app.frame.stage();
        let at = (left + x + wide / 2, top + y + tall / 2);
        trip.app.pointer(0, at.0, at.1, true);
        trip.app.pointer(0, at.0, at.1, false);
        assert!(trip.app.menu.as_ref().unwrap().about.is_none());
    }

    #[test]
    fn the_voice_reads_the_page_and_stops_when_it_is_closed() {
        let mut trip = old_friend("news-aloud");
        assert!(trip.app.set_setting("access", "aloud", true.into()));
        trip.app.narrator.hush();
        while trip.app.asks_voice().is_some() {}
        trip.app.menu_pick(Pick::Update, 1);
        trip.app.advance(16);
        let mut said = Vec::new();
        while let Some(order) = trip.app.asks_voice() {
            if let crate::narrator::Order::Say(speech) = order {
                said.push(speech.text);
            }
        }
        let newest = NEWS[ALL - 1].title;
        assert!(
            said.iter()
                .any(|text| text.starts_with(TITLE) && text.contains(newest)),
            "{said:?}"
        );
        assert!(trip.app.narrator.speaks());
        trip.app.menu_key(Action::Close);
        assert!(!trip.app.narrator.speaks());
    }

    #[test]
    fn every_line_is_translated_and_fits() {
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let lang = Lang::from_code(code);
            for news in &NEWS {
                let (title, words) = (lang.text(news.title), lang.text(news.words));
                assert_eq!(
                    (russian(title), russian(words)),
                    (code == "ru", code == "ru"),
                    "{code}: {title}"
                );
                assert!(
                    text::width(title, 2) <= 640 - WORDS - LEFT,
                    "{code}: {title}"
                );
                let (big, rows) = rows(words);
                assert!(big == 2, "{code}: длинно для двух крупных строк: {words}");
                assert!(
                    rows.iter()
                        .all(|row| text::width(row, big) <= 640 - WORDS - 20),
                    "{code}: {rows:?}"
                );
            }
            let mut trip = Trip::new(&format!("news-{code}"), Device::Touch);
            trip.app.profile.language = code.into();
            trip.app.menu.as_mut().unwrap().about = Some(crate::title::about::Page::news(lang));
            trip.app.read_news();
            let left: Vec<_> = drawn(&trip.app)
                .into_iter()
                .filter(|line| russian(line))
                .collect();
            assert_eq!(left.is_empty(), code != "ru", "{code}: {left:?}");
        }
    }

    /// Листы на каждом языке для глаз: `MUR_FRAMES=папка cargo test frames_of_news -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_news() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        std::fs::create_dir_all(&folder).unwrap();
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let mut trip = old_friend(&format!("news-frames-{code}"));
            trip.app.profile.language = code.into();
            let save = |app: &App, name: &str| {
                let (wide, tall) = app.frame.size;
                let mut dots = vec![0u32; (wide * tall) as usize];
                app.render(&mut dots);
                let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                std::fs::write(
                    folder.join(format!("{code}-{name}-{wide}x{tall}.bgra")),
                    bytes,
                )
                .unwrap();
            };
            save(&trip.app, "menu");
            trip.app.menu_pick(Pick::Update, 1);
            for sheet in 0..SHEETS {
                save(&trip.app, &format!("news-{sheet}"));
                trip.app.menu_key(Action::Enter);
            }
            trip.app.menu_pick(Pick::About, 1);
            save(&trip.app, "about");
        }
    }
}
