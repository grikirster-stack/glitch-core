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
    assert_eq!(beside(Name, (0, -1), false), Language);
    assert_ne!(beside(Language, (0, 1), false), Language);
}

#[test]
fn the_menu_has_no_russian_left_in_any_language() {
    for code in LANGUAGES {
        let mut trip = Trip::new(&format!("menu-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        assert_eq!(left_in_russian(&trip.app), Vec::<String>::new(), "{code}");
        // Каждый край, окрас, ушки, одёжка и рюкзак.
        let mut turns = vec![Land; Biome::ALL.len()];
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

/// Какие строки из файла `MUR_LINES` (по одной в строке) словарь не переводит на язык `MUR_LANG`:
/// `MUR_LINES=lines.txt MUR_LANG=en cargo test lines_left_untranslated -- --ignored --nocapture`.
#[test]
#[ignore = "отчёт для перевода, а не проверка"]
fn lines_left_untranslated() {
    let Ok(path) = std::env::var("MUR_LINES") else {
        return;
    };
    let code = std::env::var("MUR_LANG").unwrap_or_else(|_| "en".into());
    let lang = Lang::from_code(&code);
    for line in std::fs::read_to_string(path).unwrap().lines() {
        let shown = lang.say(line);
        if shown.as_deref().map_or(true, russian) {
            println!("НЕТ\t{line}\t{shown:?}");
        }
    }
}
