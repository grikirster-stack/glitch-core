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
    assert_eq!(beside(Name, (0, -1)), Language);
    assert_ne!(beside(Language, (0, 1)), Language);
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
    }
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
        trip.app.open_chapters();
        save(&trip.app, "chapters");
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
