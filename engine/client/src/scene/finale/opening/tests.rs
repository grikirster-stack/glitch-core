//! Картинки перед главой: кому их показывают, чем закрывают, что на них написано и что слышно.
use super::*;
use crate::{
    scene::{bag::Wish, Trip},
    text::{clashes, labels},
    worlds, Button, Device,
};
use mur_glitch_core::{
    campaign::Chapter,
    daily::Date,
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, LETTER_COUNT},
    sound::Sound,
    terrain::Biome,
    world::GameWorld,
};
use std::collections::BTreeSet;

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
/// «Играть» в главном меню и «Начать главу» под картинками.
const PLAY: (i32, i32) = (471, 146);
const BEGIN: (i32, i32) = (320, 330);

fn comics() -> impl Iterator<Item = Comic> {
    let flights = Chapter::ALL.into_iter().map(Comic::Flight);
    let letters = (0..LETTER_COUNT).map(|land| Comic::Letter { land, home: 31337 });
    let whole = [Comic::Knock, Comic::Answer, Comic::Seven { home: 31337 }];
    flights.chain(whole).chain(letters)
}

/// Мир, в журнале которого всё уже прочитано.
fn well_read(trip: &Trip) -> GameWorld {
    let player = worlds::player(&trip.app.profile, trip.app.home);
    let mut data = GameWorld::new(31337, Biome::Meadow, player).save();
    let tech = data.get_mut("tech").unwrap();
    tech.set(
        "read_chapters",
        Variant::from_iter(Page::all().map(Page::number)),
    );
    GameWorld::open(LegacySave { data }, player).unwrap()
}

/// Открыть впервые то, перед чем стоят эти картинки.
fn open(trip: &mut Trip, comic: Comic) {
    match comic {
        Comic::Flight(chapter) => trip.app.open_flight(chapter),
        Comic::Knock => {
            trip.app.has_overture = true;
            let player = worlds::player(&trip.app.profile, trip.app.home);
            let world = GameWorld::new(31337, Biome::Meadow, player);
            trip.app.begin(world, None);
        }
        Comic::Answer => {
            let player = worlds::player(&trip.app.profile, trip.app.home);
            let world = GameWorld::new(31337, Biome::Bones, player);
            trip.app.start_world(world, None);
            trip.scene().open_answer();
        }
        Comic::Letter { land, .. } => {
            let world = well_read(trip);
            trip.app.start_world(world, None);
            trip.scene().show_letter(land);
        }
        Comic::Seven { .. } => {
            trip.app.fly(Chapter::Flank, false);
            trip.scene().show_seven();
        }
    }
    assert!(trip.scene().has_opening(), "{comic:?}");
}

fn opened(name: &str, home: Device, comic: Comic) -> Trip {
    let mut trip = Trip::new(name, home);
    open(&mut trip, comic);
    trip
}

fn chapter(trip: &mut Trip) -> Chapter {
    trip.scene().world.mission.as_ref().unwrap().chapter
}

fn dots(trip: &mut Trip) -> Vec<u32> {
    let (wide, tall) = trip.app.frame.size;
    let mut dots = vec![0; (wide * tall) as usize];
    trip.app.render(&mut dots);
    dots
}

/// Пока смотрят, глава ещё не началась: время стоит и рассказчик молчит. Закрыли — он говорит первые слова.
#[test]
fn a_chapter_waits_under_the_pictures() {
    let mut trip = Trip::new("comic-first", Device::Keys);
    trip.press(Action::Enter);
    let scene = trip.scene();
    assert!(scene.has_opening() && scene.is_still());
    let began = scene.world.clock.seconds;
    trip.live(20.);
    assert_eq!(trip.scene().world.clock.seconds, began);
    assert!(!trip.said("Глава 1."));
    trip.press(Action::Enter);
    assert!(!trip.scene().has_opening() && !trip.scene().is_still());
    trip.live(0.1);
    assert!(trip.said("Глава 1. Огонёк на скатерти"));
    assert!(trip.scene().world.clock.seconds > began);
}

/// Картинки видит тот, кто начинает главу впервые: продолжают и проходят ещё раз без них.
#[test]
fn only_the_first_time_has_pictures() {
    let mut trip = opened("comic-once", Device::Keys, Comic::Flight(Chapter::Cargo));
    trip.scene().close_opening();
    trip.live(0.1);
    trip.scene().touched = true;
    trip.app.leave();
    trip.app.open_flight(Chapter::Cargo);
    assert!(!trip.scene().has_opening(), "продолжили с журнала");
    trip.live(0.1);
    trip.finish();
    trip.live(1.5);
    // «Дальше» — уже следующая глава, и у неё свои картинки.
    trip.press(Action::Enter);
    assert_eq!(chapter(&mut trip), Chapter::Launch);
    assert!(trip.scene().has_opening());
    trip.app.grant(Some(Wish::Fly(Chapter::Cargo)));
    assert_eq!(chapter(&mut trip), Chapter::Cargo);
    assert!(!trip.scene().has_opening(), "её уже прошли");
}

/// Самый первый мир тоже начинается с картинок, а закрыли их — лента здоровается. У следующего их нет, как и у «Мира дня»: там
/// никто не стучит.
#[test]
fn the_very_first_world_opens_with_pictures_too() {
    let mut trip = opened("comic-home", Device::Keys, Comic::Knock);
    assert!(trip.app.summary().contains(" comic=1"));
    let began = trip.scene().world.clock.seconds;
    trip.live(3.);
    assert_eq!(trip.scene().world.clock.seconds, began);
    assert!(!trip.said("Мурра, планета котиков"));
    trip.press(Action::Enter);
    assert!(!trip.app.summary().contains("comic"));
    trip.live(0.1);
    assert!(trip.said("Мурра, планета котиков") && trip.said("пробел — прыжок"));
    trip.scene().touched = true;
    trip.app.leave();
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let next = GameWorld::new(7, Biome::Meadow, player);
    trip.app.begin(next, None);
    assert!(!trip.scene().has_opening(), "мир уже не первый");

    let mut trip = Trip::new("comic-day", Device::Keys);
    trip.app.has_overture = true;
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let today = Date::of_clock(20_802 * 86_400);
    trip.app.begin(GameWorld::of_day(today, player), None);
    assert!(!trip.scene().has_opening());
}

/// Палец ещё лежит на «Играть», а картинки уже открыты: главу он не начнёт, как и торопливый второй тап. Потом касание
/// мимо кнопки показывает остальные картинки, а следующее начинает главу.
#[test]
fn a_tap_shows_the_rest_and_the_next_one_begins() {
    let mut trip = Trip::new("comic-tap", Device::Touch);
    let (left, top) = trip.app.frame.stage();
    let hold = |trip: &mut Trip, down: bool| {
        trip.app.pointer(0, left + PLAY.0, top + PLAY.1, down);
    };
    hold(&mut trip, true);
    trip.live(1.);
    hold(&mut trip, false);
    trip.tap(PLAY);
    assert!(trip.scene().has_opening());
    trip.live(1.);
    let seen = |trip: &mut Trip| {
        let opening = trip.scene().opening();
        opening.map(|(opening, shown)| shown >= opening.whole_at())
    };
    assert_eq!(seen(&mut trip), Some(false));
    trip.tap((40, 200));
    assert_eq!(seen(&mut trip), Some(true));
    trip.tap((40, 200));
    assert_eq!(seen(&mut trip), None);
    assert!(!trip.app.in_menu());
}

/// Кнопка начинает главу, не дожидаясь остальных картинок.
#[test]
fn the_button_begins_at_once() {
    for home in [Device::Touch, Device::Keys] {
        let mut trip = opened("comic-button", home, Comic::Flight(Chapter::Postcard));
        trip.live(GUARD + 0.1);
        trip.tap(BEGIN);
        assert!(!trip.scene().has_opening(), "{home:?}");
    }
}

#[test]
fn familiar_keys_begin_and_the_others_wait() {
    let mut trip = opened("comic-keys", Device::Keys, Comic::Flight(Chapter::Postcard));
    trip.live(1.);
    for action in [Action::Journal, Action::Skills, Action::Left, Action::Dig] {
        trip.press(action);
        let scene = trip.scene();
        assert!(scene.has_opening() && scene.logbook.is_none(), "{action:?}");
        assert!(!scene.is_paused(), "{action:?}");
    }
    for action in [Action::Enter, Action::Jump, Action::Use, Action::Close] {
        trip.app.open_flight(Chapter::Postcard);
        trip.live(1.);
        trip.press(action);
        let scene = trip.scene();
        assert!(!scene.has_opening() && !scene.is_paused(), "{action:?}");
    }
    for button in [Button::A, Button::B] {
        trip.app.open_flight(Chapter::Postcard);
        trip.live(1.);
        trip.push(button);
        assert!(!trip.scene().has_opening(), "{button:?}");
    }
    // «Назад» телефона тоже: под картинками уже открыта глава.
    trip.app.open_flight(Chapter::Postcard);
    assert!(trip.app.back() && !trip.app.in_menu());
    assert!(!trip.scene().has_opening());
}

/// Имя главы и строки помещаются на своих местах, и все они на языке игрока.
#[test]
fn the_pictures_speak_every_language() {
    let is_russian = |line: &str| line.chars().any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё'));
    for home in [Device::Touch, Device::Keys] {
        let mut trip = Trip::new("comic-words", home);
        let codes = LANGUAGES.into_iter();
        for (code, comic) in codes.flat_map(|code| comics().map(move |comic| (code, comic))) {
            trip.app.profile.language = code.into();
            open(&mut trip, comic);
            trip.live(5.);
            let (head, words) = trip.scene().opening_words(&Strip::Drawn(comic));
            assert!(text::width(&head, 2) < STAGE.size.0 - 20, "{code}: {head}");
            for words in &words {
                let (size, rows) = text::settle(words, 2, ROOM);
                assert!(size == 2 && rows.concat().len() > 9, "{code}: {words}");
            }
            let size = trip.app.frame.size;
            let mut dots = vec![0; (size.0 * size.1) as usize];
            let start = dots.as_ptr() as usize;
            let labels = labels(|| trip.app.render(&mut dots));
            let wrong = clashes(&labels, start, size);
            assert!(wrong.is_empty(), "{code} {comic:?}: {wrong:?}");
            let mut lines = labels.iter().map(|label| &label.words);
            let russian = lines.find(|line| is_russian(line));
            assert!(code == "ru" || russian.is_none(), "{code}: {russian:?}");
        }
    }
}

#[test]
fn the_pictures_are_read_aloud() {
    for comic in comics() {
        let mut trip = opened("comic-aloud", Device::Touch, comic);
        trip.read_aloud();
        let heard = trip.listen().into_iter().map(|speech| speech.text);
        let heard = heard.collect::<Vec<_>>().join("\n");
        let (head, words) = trip.scene().opening_words(&Strip::Drawn(comic));
        for words in [head].iter().chain(&words) {
            // Кавычек голос не слышит.
            let words = words.replace(['«', '»'], "");
            assert!(heard.contains(&words), "{words}: {heard}");
        }
    }
}

/// У каждой картинки свой звук, а стук — тот самый: два коротких и длинный.
#[test]
fn every_picture_has_a_sound() {
    for comic in comics() {
        let opening = Opening::drawn(comic, Start::Flight(Vec::new()));
        let between = |from: f64, to: f64| opening.heard(from, to).len();
        for frame in 0..FRAMES {
            let at = starts(frame);
            assert!(between(at, at + NEXT) > 0, "{comic:?} {frame}");
        }
        assert_eq!(between(0., FIRST), 0);
        let knocks = opening.heard(0., 20.).into_iter();
        let knocks = knocks.filter(|cue| cue.sound == Sound::KnockDeep).count();
        let times = match comic {
            Comic::Knock | Comic::Answer => 1,
            Comic::Flight(Chapter::Snow | Chapter::Mine) => 1,
            // Фонарщик услышал стук дважды: сперва сам, а потом в ответ на маяк.
            Comic::Letter { land: 0, .. } | Comic::Seven { .. } => 2,
            Comic::Letter { land: 4 | 6, .. } => 1,
            _ => 0,
        };
        assert_eq!(knocks, 3 * times, "{comic:?}");
    }
}

/// Просили меньше мерцания — картинки стоят.
#[test]
fn the_pictures_rest_for_those_who_ask() {
    for calm in [false, true] {
        let mut trip = opened("comic-calm", Device::Keys, Comic::Flight(Chapter::Radio));
        trip.scene().less_glitch = calm;
        trip.live(4.);
        let mut seen = BTreeSet::new();
        for _ in 0..6 {
            trip.live(0.2);
            seen.insert(dots(&mut trip));
        }
        assert_eq!(seen.len() == 1, calm);
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_chapter_comics -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_chapter_comics() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for (home, code) in [(Device::Touch, "tr"), (Device::Keys, "ru")] {
        let mut trip = Trip::new("comic-frames", home);
        trip.app.profile.language = code.into();
        for (number, comic) in (1..).zip(comics()) {
            open(&mut trip, comic);
            for (name, seconds) in [("first", 1.), ("all", 3.5)] {
                trip.live(seconds);
                let bytes = dots(&mut trip).into_iter().flat_map(u32::to_le_bytes);
                let (wide, tall) = trip.app.frame.size;
                let file = format!("{home:?}_{code}_{number}_{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes.collect::<Vec<u8>>()).unwrap();
            }
        }
    }
}

/// Динамик в углу: нажал — и строки под картинками читают вслух, ещё раз — молчат. Картинки при этом остаются, а мимо него касание
/// закрывает их, как и раньше.
#[test]
fn the_speaker_in_the_corner_reads_the_captions() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = opened(&format!("comic-voice-{home:?}"), home, Comic::Knock);
        trip.live(5.);
        let ([x, y, wide, tall], _) = VOICE[usize::from(home == Device::Keys)];
        let at = (x + wide / 2, y + tall / 2);
        trip.tap(at);
        trip.live(0.1);
        assert!(trip.app.profile.aloud && trip.scene().has_opening());
        let heard = trip.listen().into_iter().map(|speech| speech.text);
        let heard: Vec<String> = heard.collect();
        assert_eq!(heard[0], "Мяу! Теперь я читаю вслух.");
        for words in comic::words(Comic::Knock) {
            assert!(heard.iter().any(|line| line == words), "{words}: {heard:?}");
        }
        trip.tap(at);
        trip.live(0.1);
        assert!(!trip.app.profile.aloud && trip.scene().has_opening());
        trip.tap((320, 200));
        trip.live(0.1);
        assert!(!trip.scene().has_opening());
    }
}
