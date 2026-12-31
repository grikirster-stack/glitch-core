//! Доска улик глазами игрока: клавиши, палец и геймпад, слова на всех языках и кадры для глаз. Когда на доску вешают
//! снимок, проверяет ядро: tests/clues.rs.
use super::*;
use crate::{scene::Trip, tr::Lang, worlds, Action, Button};
use mur_glitch_core::{
    aerial::{CASE_TALKS, FIRST_GUESS},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    terrain::Biome,
    world::{Deed, GameWorld, KnockStage},
};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

/// Дом, где Кир уже открыл дело, эти снимки висят, а эти письма сложены. Котик стоит у доски.
fn case(name: &str, home: Device, code: &str, pins: &[u8], letters: &[u8]) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.clock.time = 0.4;
    world.knock.stage = KnockStage::Done;
    let mut data = world.save();
    let mut aerial = Variant::Nil;
    aerial.set("played", 1);
    aerial.set("day", world.clock.day);
    aerial.set("case", if pins.len() == SHOTS { 2 } else { 1 });
    let pins = pins.iter().map(|&land| i64::from(land));
    aerial.set("pins", Variant::from_iter(pins));
    data.get_mut("game").unwrap().set("aerial", aerial);
    let parts = |&land: &u8| (0..PARTS).map(move |part| Page::Letter { land, part });
    let pages = letters.iter().flat_map(parts).map(Page::number);
    let diary = data.get_mut("tech").unwrap();
    diary.set("read_chapters", Variant::from_iter(pages));
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    world.step();
    let (at, _) = world.clue_board().expect("доска стоит");
    world.hero.teleport(at.offset(8., -12.));
    trip.app.start_world(world, None);
    trip.live(0.3);
    trip
}

fn chosen(trip: &mut Trip) -> usize {
    trip.scene().clues.as_ref().expect("окно открыто").chosen
}

fn tap(trip: &mut Trip, area: fn(&Sheet) -> Area) {
    let at = area(trip.scene().clue_sheet()).middle();
    trip.tap(at);
}

/// Клавишей или пальцем по плашке: доска, снимок, письмо в журнале. E и крестик закрывают.
#[test]
fn the_board_opens_and_leads_to_the_letter() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = case(&format!("clues-{home:?}"), home, "ru", &[0, 1], &[0, 1]);
        let scene = trip.scene();
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Clues);
        let (plate, is_button) = scene.plate_words().unwrap();
        assert_eq!(plate, ["E - доска улик"]);
        assert!(is_button, "на телефоне плашка — кнопка");
        trip.press(Action::Use);
        trip.live(0.1);
        assert_eq!(chosen(&mut trip), 1, "открыта на последнем снимке");

        // Этого письма ещё нет: читать нечего.
        tap(&mut trip, |sheet| sheet.photo(5));
        assert_eq!(chosen(&mut trip), 5);
        tap(&mut trip, |sheet| sheet.read);
        assert_eq!(chosen(&mut trip), 5);

        tap(&mut trip, |sheet| sheet.photo(0));
        tap(&mut trip, |sheet| sheet.read);
        let scene = trip.scene();
        assert!(
            scene.clues.is_none() && scene.journal.is_some(),
            "само письмо — в журнале"
        );
        scene.close_window();
        scene.open_clues();
        tap(&mut trip, |sheet| sheet.close);
        assert!(!trip.scene().has_window());
    }
}

/// Рамка геймпада ходит по снимкам: какой под ней, о том и рассказывают.
#[test]
fn the_pad_walks_from_photo_to_photo() {
    let mut trip = case("clues-pad", Device::Gamepad, "ru", &[0, 1, 2], &[0, 1, 2]);
    trip.push(Button::X);
    assert_eq!(chosen(&mut trip), 2);
    trip.push(Button::Right);
    trip.push(Button::Right);
    assert_eq!(chosen(&mut trip), 3);
    trip.push(Button::Left);
    trip.push(Button::Left);
    assert_eq!(chosen(&mut trip), 1);
    trip.push(Button::B);
    assert!(!trip.scene().has_window());
}

/// Котик ушёл или с доской что-то случилось — окно закрывается само.
#[test]
fn the_window_closes_when_the_cat_walks_away() {
    let mut trip = case("clues-away", Device::Keys, "ru", &[0], &[0]);
    trip.scene().open_clues();
    trip.live(0.1);
    assert!(trip.scene().clues.is_some());
    let scene = trip.scene();
    let away = scene.world.hero.position.offset(REACH + 40., 0.);
    scene.world.hero.teleport(away);
    trip.live(0.1);
    assert!(trip.scene().clues.is_none());
}

/// Каждое слово у доски переведено, и улика с версиями влезает в своё место на любом языке и на любом экране.
#[test]
fn every_word_is_translated_and_fits() {
    let guesses = CLUES.iter().map(|clue| clue.guess).chain([FIRST_GUESS]);
    let facts = CLUES.iter().map(|clue| clue.fact).chain([MISSING, WAITS]);
    let heads = [NAME, SOLVED, GUESSES, READ, "E - доска улик"];
    let talks = CASE_TALKS.iter().flat_map(|talk| talk.iter());
    let words = talks.map(|line| line.words);
    let words = words
        .chain(guesses.clone())
        .chain(facts.clone())
        .chain(heads);
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for key in words.clone() {
            let shown = lang.text(key);
            let is_russian =
                |letter: char| ('а'..='я').contains(&letter.to_lowercase().next().unwrap());
            assert!(
                code == "ru" || !shown.chars().any(is_russian),
                "{code}: {key}"
            );
        }
        for sheet in [&THUMBS, &DESK] {
            let wide = sheet.note.2;
            for land in 0..SHOTS {
                for fact in [CLUES[land].fact, MISSING, WAITS] {
                    let words = [letter_title(land as u8), fact];
                    let words = words.map(|words| lang.text(words).to_owned());
                    for (_, size, rows) in sheet.lay_note(&words) {
                        assert_eq!(size, sheet.big, "{code}: {words:?}");
                        let is_cut = rows.iter().any(|row| row.ends_with('…'));
                        assert!(!is_cut, "{code}: {words:?}");
                    }
                }
            }
            for guess in guesses.clone() {
                let words = format!("8. {}", lang.text(guess));
                assert!(text::width(&words, sheet.big) <= wide, "{code}: {words}");
            }
        }
    }
}

/// Доска и версии не выходят из окна, а снимки не закрывают друг друга.
#[test]
fn everything_stays_inside_the_window() {
    for sheet in [&THUMBS, &DESK] {
        let frame = sheet.frame.rect();
        let photos: Vec<Area> = (0..SHOTS).map(|land| sheet.photo(land)).collect();
        for (i, photo) in photos.iter().enumerate() {
            assert!(frame.encloses(photo.rect()));
            assert!(photos[..i]
                .iter()
                .all(|other| !other.rect().intersects(photo.rect())));
        }
        let Area(x, y, wide, tall) = sheet.guesses;
        let last = y + 7 * sheet.big + 6 + SHOTS as i32 * sheet.step + 7 * sheet.big;
        assert!(last <= y + tall, "{last}");
        assert!(frame.encloses(Area(x, y, wide, tall).rect()));
        let board = Area(sheet.board.0, sheet.board.1, BOARD.0 as i32, BOARD.1 as i32);
        assert!(frame.encloses(board.rect()));
        for side in [sheet.note, sheet.read, sheet.guesses, sheet.close] {
            assert!(!board.rect().intersects(side.rect()), "{side:?}");
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test clue_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn clue_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [
        (Device::Keys, "ru"),
        (Device::Touch, "ru"),
        (Device::Touch, "es"),
        (Device::Keys, "en"),
    ] {
        for (count, chosen) in [(0, 0), (3, 2), (4, 5), (7, 6)] {
            let all: Vec<u8> = (0..count).collect();
            let name = format!("{code}-{home:?}-{count}");
            let mut trip = case(&name, home, code, &all, &all);
            let save = |trip: &mut Trip, part: &str| {
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{name}-{part}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            save(&mut trip, "yard");
            trip.scene().open_clues();
            trip.scene().clues.as_mut().unwrap().chosen = chosen;
            trip.live(0.1);
            save(&mut trip, "window");
        }
    }
}
