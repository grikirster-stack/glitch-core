//! Главное меню на каждом языке: каждое слово переведено и помещается, а кнопка языка помнит выбор.
use super::*;
use crate::{scene::Trip, text, tr::Lang, Device};
use mur_glitch_core::daily::Date;

pub(super) const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

pub(super) fn russian(line: &str) -> bool {
    line.chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Надписи одного кадра.
pub(super) fn drawn(app: &App) -> Vec<String> {
    let (wide, tall) = app.frame.size;
    let mut pixels = vec![0; (wide * tall) as usize];
    text::shown(|| app.render(&mut pixels))
}

fn left_in_russian(app: &App) -> Vec<String> {
    drawn(app)
        .into_iter()
        .filter(|line| russian(line))
        .collect()
}

#[test]
fn the_language_button_goes_round_and_the_choice_is_remembered() {
    let mut trip = Trip::new("language-button", Device::Keys);
    let mut codes = Vec::new();
    for _ in 0..6 {
        trip.app.menu_pick(Language, 1);
        codes.push(trip.app.profile.language.clone());
    }
    assert_eq!(codes, ["en", "es", "pt", "id", "tr", "ru"]);
    trip.app.menu_pick(Language, 1);
    let again = App::game(&trip.folder).unwrap().at_menu();
    assert_eq!(again.profile.language, "en");
    // Рамка доходит до кнопки и с неё возвращается к остальным.
    assert_eq!(beside(Name, (0, -1), &[Update, Album]), Language);
    assert_ne!(beside(Language, (0, 1), &[Update, Album]), Language);
}

#[test]
fn the_menu_has_no_russian_left_in_any_language() {
    for code in LANGUAGES {
        let mut trip = Trip::new(&format!("menu-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        assert_eq!(left_in_russian(&trip.app), Vec::<String>::new(), "{code}");
        // Каждый край и сад, окрас, ушки, одёжка и рюкзак.
        let mut turns = vec![Land; Biome::ALL.len() + 1];
        for (i, names) in PARTS.iter().enumerate() {
            turns.extend(std::iter::repeat_n(Part(i), names.len()));
        }
        for pick in turns {
            trip.app.menu_pick(pick, 1);
            trip.app.profile.language = code.into();
            assert_eq!(
                left_in_russian(&trip.app),
                Vec::<String>::new(),
                "{code} {:?}",
                trip.app.profile.look
            );
        }
        // Предупреждение под «Играть» и все главы.
        trip.app.menu_pick(Resume, 1);
        assert_eq!(left_in_russian(&trip.app), Vec::<String>::new(), "{code}");
        // «Настройки»: каждую кнопку нажали, и слова на ней сменились.
        let language = Variant::String(code.into());
        worlds::set(&trip.app.worlds, "ui", "language", language).unwrap();
        for device in [Device::Keys, Device::Touch] {
            let page = settings::Page::new(Lang::from_code(code), device, Some(false));
            trip.app.menu.as_mut().unwrap().settings = Some(page);
            for spot in settings::Spot::ALL {
                let page = trip.app.menu.as_mut().unwrap().settings.as_mut();
                let plea = page.unwrap().press(spot, &trip.app.profile);
                trip.app.heed_settings(plea);
                let left = left_in_russian(&trip.app);
                assert_eq!(left, Vec::<String>::new(), "{code} {device:?}, {spot:?}");
            }
        }
        // «Запись прогона»: ещё пустая, потом с записью, а папка не открылась.
        open_record(&mut trip.app);
        for is_phone in [false, true] {
            assert_eq!(left_in_russian(&trip.app), Vec::<String>::new(), "{code}");
            keep_record(&mut trip.app, is_phone);
        }
        assert_eq!(left_in_russian(&trip.app), Vec::<String>::new(), "{code}");
    }
}

/// «Об игре» → «Взрослым» → «Запись прогона».
fn open_record(app: &mut App) {
    app.menu.as_mut().unwrap().clear();
    app.menu_pick(About, 1);
    app.menu_key(Action::Enter);
    app.menu_key(Action::Enter);
}

/// Представить, что запись уже велась, а показать её не вышло.
fn keep_record(app: &mut App, is_phone: bool) {
    let page = app.menu.as_mut().unwrap().about.as_mut().unwrap();
    page.records = crate::record::Records {
        is_on: true,
        last: Some("2026-12-29_18-02-11.md".into()),
        is_phone,
    };
    page.told = NOT_OPEN;
}

#[test]
fn a_long_word_drops_its_count_and_then_its_prefix() {
    assert_eq!(part_label("Шарфик", 0, 5, 129), "Шарфик  1/5");
    assert_eq!(
        part_label("Kitty: floppy ears", 3, 4, 129),
        "Kitty: floppy ears"
    );
    assert_eq!(
        part_label("Gatinho: orelhas caídas", 3, 4, 129),
        "orelhas caídas"
    );
    assert!(text::width(&part_label("Bintang Kecil Sekali", 12, 16, 102), 1) <= 102);
}

#[test]
fn every_daily_card_reads_and_fits_in_every_language() {
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for day in 0..60 {
            let card = daily::Card::new(Date::of_clock((20_802 + day) * 86_400), &[]);
            for (line, _) in card.lines(lang) {
                assert!(!russian(&line), "{code}: {line}");
                assert!(text::width(&line, 1) <= 290, "{code}: {line}");
            }
        }
    }
}

#[test]
fn every_menu_button_holds_its_words_in_every_language() {
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        let labels = [
            (Free, "Свободная игра"),
            (Resume, "Продолжить"),
            (Chapters, "Главы"),
            (Worlds, "Выбрать мир"),
            (Workshop, "Мастерская"),
            (Together, "Играть вместе"),
            (Quit, "Выход"),
            (Random, "Случайно"),
            (Reset, "Сбросить"),
            (Sew, "Ателье"),
            (Report, "Нашёл ошибку?"),
            (About, "Об игре"),
            (Settings, "Настройки"),
        ];
        for (pick, key) in labels {
            let (_, (_, _, wide, _)) = ITEMS.into_iter().find(|item| item.0 == pick).unwrap();
            let words = lang.text(key);
            assert!(text::width(words, 1) <= wide - 6, "{code}: {words}");
        }
        // У «Вслух» слева от слов ещё и динамик.
        let (_, (_, _, wide, _)) = ITEMS.into_iter().find(|item| item.0 == Aloud).unwrap();
        for words in ["Вслух: да", "Вслух: нет"] {
            let words = lang.shown(words);
            assert!(!russian(&words), "{code}: {words}");
            assert!(text::width(&words, 1) + 12 <= wide - 6, "{code}: {words}");
        }
        let (_, (_, _, wide, _)) = ITEMS.into_iter().find(|item| item.0 == Language).unwrap();
        let caption = lang.text("Язык · Language: %s").replace("%s", lang.name());
        let short = format!("Language: {}", lang.name());
        assert!(
            text::width(&caption, 1) <= wide - 8 || text::width(&short, 1) <= wide - 8,
            "{code}"
        );
        assert!(
            text::width(lang.text("Перевод в работе"), 1) <= wide - 8,
            "{code}"
        );
    }
}

/// Между стрелками две строки: как зовётся место и когда там начнётся история.
#[test]
fn every_place_says_when_the_story_begins() {
    let (_, (_, _, wide, tall)) = ITEMS.into_iter().find(|item| item.0 == Land).unwrap();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let lang = Lang::from_code(code);
        let mut start = Start::default();
        for _ in 0..=Biome::ALL.len() {
            // Длинное название кончается многоточием, а эти слова видно целиком.
            let words = lang.text(start.tale()[0]);
            assert!(text::width(words, 1) <= wide - 2 * tall, "{code}: {words}");
            start = start.turn(1);
        }
    }
    let tales = [0, 1, 8].map(|step| Start::default().turn(step).tale()[0]);
    assert_eq!(
        tales,
        ["история — вечером", "история — вечером", "своя история"]
    );
}

/// Кадры меню и глав на каждом языке для вычитки: `MUR_FRAMES=папка cargo test frames_for_proofreading
/// -- --ignored`. В папке появятся `<язык>-<экран>.bgra` по 640 × 360 точек.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_for_proofreading() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let mut trip = Trip::new(&format!("frames-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        let save = |app: &App, name: &str| {
            let (wide, tall) = app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            std::fs::write(
                folder.join(format!("{code}-{name}-{wide}x{tall}.bgra")),
                bytes,
            )
            .unwrap();
        };
        save(&trip.app, "menu");
        for (step, name) in [(1, "menu-snow"), (-2, "menu-garden")] {
            trip.app.menu_pick(Land, step);
            save(&trip.app, name);
        }
        trip.app.menu_pick(Land, 1);
        // Вышла новая версия: кнопка в углу и страница, что делать с файлом.
        let news = crate::update::channel("0.94.10");
        for system in ["windows", "android"] {
            trip.app.updates = crate::update::Updates::of("0.94.0", system);
            trip.app.asks_web();
            trip.app.web_answered(Some(news.as_bytes()));
            save(&trip.app, "menu-update");
            trip.app.menu_pick(Update, 1);
            trip.app.asks_web();
            trip.app.web_answered(None);
            save(&trip.app, &format!("update-{system}"));
            trip.app.menu.as_mut().unwrap().clear();
        }
        trip.app.updates = Default::default();
        trip.app.open_chapters();
        save(&trip.app, "chapters");
        // «Об игре», «Взрослым», лицензии и правила игры по сети.
        trip.app.menu.as_mut().unwrap().clear();
        trip.app.menu_pick(About, 1);
        save(&trip.app, "about");
        trip.app.menu_key(Action::Enter);
        save(&trip.app, "adults");
        open_record(&mut trip.app);
        save(&trip.app, "record-empty");
        for (is_phone, name) in [(false, "record"), (true, "record-phone")] {
            keep_record(&mut trip.app, is_phone);
            save(&trip.app, name);
        }
        trip.app.menu_key(Action::Close);
        trip.app.menu_key(Action::Close);
        trip.app.menu_key(Action::Right);
        trip.app.menu_key(Action::Enter);
        save(&trip.app, "licenses");
        for (device, calls, name) in [
            (Device::Keys, None, "menu-settings"),
            (Device::Touch, Some(false), "menu-settings-touch"),
        ] {
            let page = settings::Page::new(Lang::from_code(code), device, calls);
            trip.app.menu.as_mut().unwrap().clear();
            trip.app.menu.as_mut().unwrap().settings = Some(page);
            save(&trip.app, name);
        }
        trip.app.menu.as_mut().unwrap().clear();
        trip.app.menu_pick(Sew, 1);
        // Ателье перечитало профиль с диска.
        trip.app.profile.language = code.into();
        atelier::tests::visit(&mut trip.app, save);
        trip.app.menu.as_mut().unwrap().clear();
        trip.app.open_lobby(None);
        save(&trip.app, "rules");
        // «Наши миры» с пустым паспортом, а потом со штампами и звёздочкой.
        trip.app.profile.knows_rules = true;
        for name in ["worlds", "worlds-stamped"] {
            trip.app.open_lobby(None);
            let lobby = trip.app.menu.as_mut().unwrap().lobby.as_mut().unwrap();
            lobby.press(lobby::Spot::OurWorlds);
            save(&trip.app, name);
            let passport = &mut trip.app.profile.passport;
            passport.stamp("murgrad", 1_798_400_000);
            passport.stamp("kosmosklon", 1_798_500_000);
            passport.help("kosmosklon", 1_798_600_000);
        }
        trip.app.menu.as_mut().unwrap().clear();
        // Первая глава: лента, карточка и подсказка, потом окно Бабушки.
        trip.app
            .begin_flight(mur_glitch_core::campaign::Chapter::Postcard);
        trip.live(0.5);
        save(&trip.app, "flight");
        trip.come(mur_glitch_core::campaign::Station::Table);
        trip.press(crate::Action::Use);
        trip.live(0.2);
        save(&trip.app, "granny");
        // Итоги главы и окно с картой из второй.
        trip.app
            .begin_flight(mur_glitch_core::campaign::Chapter::Radio);
        trip.finish();
        trip.live(1.5);
        save(&trip.app, "totals");
    }
}

/// Свободная игра глазами игрока: кадры первого дня для отчёта «что не так». `MUR_FRAMES=папка cargo
/// test first_day_frames -- --ignored`. В папке появятся `<язык>-<устройство>-<шаг>-<ширина>x<высота>.bgra`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn first_day_frames() {
    use mur_glitch_core::catalog::balance::{DUSK_START, NIGHT_END, NIGHT_START};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for home in [Device::Keys, Device::Touch] {
            let mut trip = Trip::new(&format!("day-{code}-{home:?}"), home);
            trip.app.profile.language = code.into();
            let save = |app: &App, name: &str| {
                let (wide, tall) = app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{code}-{home:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            trip.app.menu_pick(Free, 1);
            trip.live(1.0);
            save(&trip.app, "01-start");
            trip.live(20.0);
            save(&trip.app, "02-twenty-seconds");
            // «?» на карточке: помощь световой мастерской.
            let button = trip.scene().help_area();
            if let Some([x, y, wide, tall]) = button {
                trip.scene().press_help((x + wide / 2, y + tall / 2));
                trip.live(0.3);
                save(&trip.app, "02-workshop-help");
                trip.scene().world_mut_for_tests().show_help(false);
                trip.live(0.3);
            }
            for (action, name) in [
                (crate::Action::Bag, "03-bag"),
                (crate::Action::Journal, "04-journal"),
                (crate::Action::Schemes, "05-schemes"),
            ] {
                trip.press(action);
                trip.live(0.3);
                save(&trip.app, name);
                trip.press(crate::Action::Close);
                trip.live(0.3);
            }
            // Вечер: под него у Большого дерева стучат.
            trip.scene().world_mut_for_tests().clock.time = DUSK_START - 0.002;
            trip.live(12.0);
            save(&trip.app, "06-dusk");
            trip.live(20.0);
            save(&trip.app, "07-dusk-later");
            trip.scene().world_mut_for_tests().clock.time = NIGHT_START + 0.05;
            trip.live(8.0);
            save(&trip.app, "08-night");
            trip.scene().world_mut_for_tests().clock.time = 1.0 - 0.001;
            trip.live(1.0);
            trip.scene().world_mut_for_tests().clock.time = NIGHT_END - 0.001;
            trip.live(8.0);
            save(&trip.app, "09-morning");
            trip.press(crate::Action::Close);
            trip.live(0.3);
            save(&trip.app, "10-pause");
        }
    }
}

/// Окно рюкзака и итоги рассвета — на языке игрока с любой рукой: мышью, пальцем и геймпадом.
#[test]
fn the_backpack_and_the_dawn_report_speak_every_language() {
    use crate::Action;
    use mur_glitch_core::catalog::balance::NIGHT_END;
    for code in LANGUAGES {
        for home in [Device::Keys, Device::Touch, Device::Gamepad] {
            let mut trip = Trip::new(&format!("bag-{code}-{home:?}"), home);
            trip.app.profile.language = code.into();
            trip.app.menu_pick(Free, 1);
            trip.live(1.0);
            trip.press(Action::Bag);
            trip.live(0.3);
            for step in 0..4 {
                let left = left_in_russian(&trip.app);
                assert_eq!(left, Vec::<String>::new(), "{code} {home:?}, рюкзак {step}");
                trip.press(Action::Right);
                trip.live(0.2);
            }
            trip.press(Action::Close);
            trip.live(0.3);
            trip.scene().world_mut_for_tests().clock.time = 1.0 - 0.001;
            trip.live(1.0);
            trip.scene().world_mut_for_tests().clock.time = NIGHT_END - 0.001;
            trip.live(8.0);
            trip.press(Action::Close);
            trip.live(0.3);
            let left = left_in_russian(&trip.app);
            assert_eq!(left, Vec::<String>::new(), "{code} {home:?}, рассвет");
        }
    }
}

/// Что ещё по-русски в свободной игре на этом языке: первый день с мышью, пальцем и геймпадом, рюкзак,
/// журнал и тетрадь схем по страницам, сумерки, ночь, рассвет и пауза. Место и надпись.
fn russian_left(code: &str) -> std::collections::BTreeSet<String> {
    use crate::Action;
    use mur_glitch_core::catalog::balance::{DUSK_START, NIGHT_END, NIGHT_START};
    let mut left = std::collections::BTreeSet::new();
    for home in [Device::Keys, Device::Touch, Device::Gamepad] {
        let mut trip = Trip::new(&format!("left-{code}-{home:?}"), home);
        trip.app.profile.language = code.into();
        trip.app.menu_pick(Free, 1);
        trip.live(1.0);
        let mut look = |trip: &Trip, place: &str| {
            for line in drawn(&trip.app).into_iter().filter(|line| russian(line)) {
                left.insert(format!("{place}\t{line}"));
            }
        };
        look(&trip, "старт");
        trip.live(20.0);
        look(&trip, "20 с");
        let windows = [
            (Action::Bag, "рюкзак"),
            (Action::Journal, "журнал"),
            (Action::Schemes, "схемы"),
        ];
        for (action, name) in windows {
            trip.press(action);
            trip.live(0.3);
            look(&trip, name);
            for page in 1..4 {
                trip.press(Action::Right);
                trip.live(0.2);
                look(&trip, &format!("{name} {page}"));
            }
            trip.press(Action::Close);
            trip.live(0.3);
        }
        trip.scene().world_mut_for_tests().clock.time = DUSK_START - 0.002;
        trip.live(12.0);
        look(&trip, "сумерки");
        trip.live(20.0);
        look(&trip, "сумерки позже");
        trip.scene().world_mut_for_tests().clock.time = NIGHT_START + 0.05;
        trip.live(8.0);
        look(&trip, "ночь");
        trip.scene().world_mut_for_tests().clock.time = 1.0 - 0.001;
        trip.live(1.0);
        trip.scene().world_mut_for_tests().clock.time = NIGHT_END - 0.001;
        trip.live(8.0);
        look(&trip, "утро");
        trip.press(Action::Close);
        trip.live(0.3);
        look(&trip, "пауза");
    }
    left
}

/// Свободная игра на другом языке не показывает русских слов: ни плашки, ни окна, ни лента первого дня.
#[test]
fn free_play_has_no_russian_left_in_any_language() {
    for code in LANGUAGES {
        let left = russian_left(code);
        assert!(left.is_empty(), "{code}: {left:#?}");
    }
}

/// То же списком для перевода, на языке из `MUR_LANG`:
/// `MUR_LANG=tr cargo test russian_left_in_free_play -- --ignored --nocapture`.
#[test]
#[ignore = "отчёт для перевода, а не проверка"]
fn russian_left_in_free_play() {
    let code = std::env::var("MUR_LANG").unwrap_or_else(|_| "en".into());
    for line in russian_left(&code) {
        println!("{line}");
    }
}

/// Сколько длится вход в свободную игру, от кнопки до первого кадра:
/// `cargo test entering_a_world_is_measured -- --ignored --nocapture`.
#[test]
#[ignore = "замер, а не проверка"]
fn entering_a_world_is_measured() {
    for round in 0..3 {
        let mut trip = Trip::new(&format!("enter-{round}"), Device::Keys);
        let start = std::time::Instant::now();
        trip.app.menu_pick(Free, 1);
        let entered = start.elapsed();
        let start = std::time::Instant::now();
        let _ = drawn(&trip.app);
        println!("вход {entered:?}, первый кадр {:?}", start.elapsed());
    }
}

/// Что ещё по-русски в главах кампании на языке из `MUR_LANG`: начало, каждый этап и итоги главы.
/// `MUR_LANG=en cargo test russian_left_in_chapters -- --ignored --nocapture`.
#[test]
#[ignore = "отчёт для перевода, а не проверка"]
fn russian_left_in_chapters() {
    use mur_glitch_core::campaign::Chapter;
    let code = std::env::var("MUR_LANG").unwrap_or_else(|_| "en".into());
    let mut left = std::collections::BTreeSet::new();
    for home in [Device::Keys, Device::Touch] {
        for chapter in Chapter::ALL {
            let mut trip = Trip::new(&format!("chapters-{code}-{home:?}"), home);
            trip.app.profile.language = code.clone();
            trip.app.begin_flight(chapter);
            trip.live(1.0);
            let mut look = |trip: &Trip, place: &str| {
                for line in drawn(&trip.app).into_iter().filter(|line| russian(line)) {
                    left.insert(format!("{chapter:?} {place}\t{line}"));
                }
            };
            look(&trip, "начало");
            let episodes = chapter.book().episodes;
            for stage in 1..episodes.len() {
                trip.skip_to(stage, &[]);
                trip.live(0.6);
                look(&trip, &format!("этап {stage}"));
            }
            trip.finish();
            trip.live(1.5);
            look(&trip, "итоги");
        }
    }
    for line in &left {
        println!("{line}");
    }
}

/// Язык, записанный в профиль: выбор мира перечитывает профиль с диска.
fn speak(trip: &mut Trip, code: &str) {
    let language = Variant::String(code.into());
    crate::worlds::set(&trip.app.worlds, "ui", "language", language).unwrap();
    trip.app.profile.language = code.into();
}

/// Что ещё по-русски в выборе мира: новый мир, туман, знаки цвета, мастерская, свой мир и его копии, — с
/// мышью, пальцем и геймпадом. Место и надпись.
fn atlas_russian(code: &str) -> std::collections::BTreeSet<String> {
    use crate::Action;
    let mut left = std::collections::BTreeSet::new();
    for home in [Device::Keys, Device::Touch, Device::Gamepad] {
        let mut trip = Trip::new(&format!("atlas-{code}-{home:?}"), home);
        speak(&mut trip, code);
        let mut look = |trip: &Trip, place: &str| {
            for line in drawn(&trip.app).into_iter().filter(|line| russian(line)) {
                left.insert(format!("{home:?} {place}\t{line}"));
            }
        };
        trip.app.menu_pick(Worlds, 1);
        trip.live(0.1);
        look(&trip, "новый мир");
        trip.press(Action::Use);
        look(&trip, "туман");
        trip.press(Action::Use);
        trip.press(Action::Bag);
        look(&trip, "знаки");
        trip.press(Action::Close);
        trip.press(Action::WorkshopClock);
        trip.live(0.1);
        look(&trip, "мастерская");
        trip.press(Action::Close);
        trip.live(0.1);
        // Свой мир: сыграть, выйти и открыть его в выборе мира.
        trip.app.toggle_atlas();
        trip.app.menu_pick(Free, 1);
        trip.live(1.0);
        // Мир, где только погуляли, в список не просится: котик что-то сделал.
        trip.scene().touched = true;
        trip.app.leave();
        trip.live(0.1);
        speak(&mut trip, code);
        trip.app.menu_pick(Worlds, 1);
        trip.live(0.1);
        assert!(
            matches!(trip.app.page, Some(crate::atlas::Page::Own(_))),
            "{code} {home:?}: своих миров {}, сцена {}",
            trip.app.own.len(),
            trip.app.scene.is_some()
        );
        look(&trip, "свой мир");
        trip.press(Action::Use);
        trip.live(0.1);
        look(&trip, "копии");
        trip.press(Action::Close);
        trip.live(0.1);
    }
    left
}

/// Выбор мира на другом языке не показывает русских слов: новый и свой мир, туман, знаки, мастерская, копии.
#[test]
fn the_world_chooser_has_no_russian_left_in_any_language() {
    for code in LANGUAGES {
        let left = atlas_russian(code);
        assert!(left.is_empty(), "{code}: {left:#?}");
    }
}

/// То же списком для перевода, на языке из `MUR_LANG`:
/// `MUR_LANG=en cargo test russian_left_in_the_atlas -- --ignored --nocapture`.
#[test]
#[ignore = "отчёт для перевода, а не проверка"]
fn russian_left_in_the_atlas() {
    let code = std::env::var("MUR_LANG").unwrap_or_else(|_| "en".into());
    for line in atlas_russian(&code) {
        println!("{line}");
    }
}

/// Строки кода с номерами, без пояснений. `line` — номер первой строчки.
fn literals(code: &str, mut line: usize) -> Vec<(usize, String)> {
    let (mut found, mut last) = (Vec::new(), ' ');
    let mut signs = code.chars().peekable();
    while let Some(sign) = signs.next() {
        match sign {
            '\n' => line += 1,
            '/' if last == '/' => while signs.next_if(|&next| next != '\n').is_some() {},
            '"' if last != '\'' => {
                let (start, mut words) = (line, String::new());
                while let Some(sign) = signs.next().filter(|&sign| sign != '"') {
                    match sign {
                        '\\' => match signs.next() {
                            Some('n') => words.push('\n'),
                            // Строка продолжается на следующей, а отступ в неё не входит.
                            Some('\n') => {
                                line += 1;
                                while signs.next_if(|next| *next == ' ').is_some() {}
                            }
                            other => words.extend(other),
                        },
                        _ => {
                            line += usize::from(sign == '\n');
                            words.push(sign);
                        }
                    }
                }
                found.push((start, words));
            }
            _ => {}
        }
        last = sign;
    }
    found
}

/// Строка с примерами вместо вставок «{…}»: число, слово, имя, пусто, два слова.
fn examples(words: &str) -> Vec<String> {
    const SAMPLES: [&str; 6] = ["3", "уголь", "Уголь", "Бабушка Мурлыка", "", "сундук полон"];
    let (mut pieces, mut rest) = (Vec::new(), words);
    while let Some((before, tail)) = rest.split_once('{') {
        let Some((_, after)) = tail.split_once('}') else {
            break;
        };
        pieces.push(before);
        rest = after;
    }
    let slots = pieces.len() as u32;
    let kinds = (2..=SAMPLES.len()).rev();
    let many = { kinds }.find(|many| many.pow(slots) <= 216).unwrap_or(1);
    let example = |mut number: usize| {
        let mut line = String::new();
        for before in &pieces {
            line += before;
            line += SAMPLES[number % many];
            number /= many;
        }
        line + rest
    };
    (0..many.pow(slots)).map(example).collect()
}

#[test]
fn the_report_reads_the_code_like_the_compiler() {
    let code =
        "let a = \"Мяу\"; // \"не в счёт\"\nlet b = '\"';\nsay(\"Держи \\\n        {item}!\");\n";
    let found = literals(code, 1);
    assert_eq!(found, [(1, "Мяу".into()), (3, "Держи {item}!".into())]);
    let lines = examples(&found[1].1);
    assert_eq!(lines.len(), 6);
    assert_eq!(lines[1], "Держи уголь!");
    assert_eq!(examples("Мяу"), ["Мяу"]);
}

/// Каких слов игры ещё нет в словаре: русские строки ядра и клиента, где они и на каких языках их не хватает. Среди
/// них и куски строк, и то, чего игрок не видит. С `MUR_CHECKS=1` — строки из проверок: там фразы стоят целиком.
/// `cargo test words_without_a_translation -- --ignored --nocapture`.
#[test]
#[ignore = "отчёт для перевода, а не проверка"]
fn words_without_a_translation() {
    // Записи игры и отчёты о поломках игрок не читает, а письма и чат говорят по своим словарям.
    const APART: [&str; 8] = [
        "languages.rs",
        "record.rs",
        "problem.rs",
        "main.rs",
        "meter.rs",
        "playtest",
        "lore",
        "chat/",
    ];
    let checks = std::env::var_os("MUR_CHECKS").is_some();
    let engine = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
    let mut folders = Vec::from(["src", "client/src", "tests"].map(|name| engine.join(name)));
    let mut files = Vec::new();
    while let Some(folder) = folders.pop() {
        for entry in std::fs::read_dir(folder).unwrap() {
            let path = entry.unwrap().path();
            let name = path.to_string_lossy().replace('\\', "/");
            let name = name.rsplit("../").next().unwrap().to_owned();
            if path.is_dir() {
                folders.push(path);
            } else if !APART.iter().any(|apart| name.contains(apart)) {
                let source = std::fs::read_to_string(path).unwrap();
                let source = source.replace("\r\n", "\n");
                let seam = if name.contains("tests") {
                    0
                } else {
                    let tests = source.find("#[cfg(test)]\nmod ");
                    tests.unwrap_or(source.len())
                };
                let (code, tests) = source.split_at(seam);
                files.push((
                    name,
                    if checks {
                        literals(tests, 1 + code.matches('\n').count())
                    } else {
                        literals(code, 1)
                    },
                ));
            }
        }
    }
    files.sort();
    let silent = |code: &&str, line: &str| {
        let said = Lang::from_code(code).say(line);
        said.is_none_or(|said| russian(&said))
    };
    let report = |(name, found): &(String, Vec<(usize, String)>)| {
        let mut lines = Vec::new();
        for (number, words) in found.iter().filter(|(_, words)| russian(words)) {
            // Хватает одного примера, который перевёлся.
            let mut codes = Vec::from(LANGUAGES);
            for line in examples(words) {
                codes.retain(|code| silent(code, &line));
            }
            if !codes.is_empty() {
                lines.push(format!("{name}:{number}\t{}\t{words:?}", codes.join(" ")));
            }
        }
        lines
    };
    std::thread::scope(|scope| {
        let chunks = files.chunks(files.len().div_ceil(8));
        let work = |chunk| scope.spawn(move || Vec::from_iter(<[_]>::iter(chunk).flat_map(report)));
        for lines in Vec::from_iter(chunks.map(work)) {
            lines
                .join()
                .unwrap()
                .iter()
                .for_each(|line| println!("{line}"));
        }
    });
}
