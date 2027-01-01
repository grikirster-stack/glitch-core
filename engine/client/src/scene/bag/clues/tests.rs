//! Доска улик глазами игрока: клавиши, палец и геймпад, слова на всех языках и кадры для глаз. Когда на доску вешают
//! снимок, проверяет ядро: tests/clues.rs.
use super::*;
use crate::{
    scene::{knock::tests::whole_song, Trip},
    tr::Lang,
    worlds, Action, Button,
};
use mur_glitch_core::{
    aerial::{case_talks, FIRST_GUESS, STAR_CASES},
    afar::{tales::TALES, Name},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    terrain::Biome,
    world::{Deed, GameWorld, KnockStage, REPLAY_HITCHES},
};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
const ALL: [u8; SHOTS] = [0, 1, 2, 3, 4, 5, 6];

/// Дом, где Кир уже открыл дело, эти снимки висят, а эти письма сложены. Котик стоит у доски.
fn case(name: &str, home: Device, code: &str, pins: &[u8], letters: &[u8]) -> Trip {
    board(name, (home, code), (pins, letters), (0, 0))
}

/// Дом, где дело о стуке раскрыто, на дереве столько колокольчиков, а в театре досмотрели столько сказок.
pub(in crate::scene::bag) fn tales(
    name: &str,
    home: Device,
    code: &str,
    friends: i64,
    shown: i64,
) -> Trip {
    board(name, (home, code), (&ALL, &ALL), (friends, shown))
}

fn board(
    name: &str,
    (home, code): (Device, &str),
    (pins, letters): (&[u8], &[u8]),
    (friends, shown): (i64, i64),
) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.clock.time = 0.4;
    world.knock.stage = KnockStage::Done;
    if friends > 0 {
        world.echo.song = whole_song();
    }
    let mut data = world.save();
    let mut aerial = Variant::Nil;
    aerial.set("played", 1);
    aerial.set("day", world.clock.day);
    aerial.set("case", if pins.len() == SHOTS { 2 } else { 1 });
    let pins = pins.iter().map(|&land| i64::from(land));
    aerial.set("pins", Variant::from_iter(pins));
    let mut afar = Variant::Nil;
    if friends > 0 {
        aerial.set("tales", (friends + ROUND as i64 - 1) / ROUND as i64);
        aerial.set("closed", shown);
        let names = (0..friends).map(|friend| friend * 47 % Name::COUNT);
        afar.set("friends", Variant::from_iter(names));
        afar.set("tales", shown);
        // Сегодня никто не звонит: у доски не отвлекают.
        let mut horn = Variant::Nil;
        horn.set("next", 99);
        afar.set("horn", horn);
    }
    let game = data.get_mut("game").unwrap();
    game.set("aerial", aerial);
    game.set("afar", afar);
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
        tap(&mut trip, |sheet| sheet.photo(0, 5));
        assert_eq!(chosen(&mut trip), 5);
        tap(&mut trip, |sheet| sheet.read);
        assert_eq!(chosen(&mut trip), 5);

        tap(&mut trip, |sheet| sheet.photo(0, 0));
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

/// Просили читать вслух: о каждом снимке рассказывают, как только его выбрали, а сказку звезды — её другом.
#[test]
fn a_chosen_photo_is_read_aloud() {
    let mut trip = case("clues-aloud", Device::Keys, "ru", &[0, 1], &[0, 1]);
    trip.read_aloud();
    let heard = |trip: &mut Trip| {
        let words = trip.listen().into_iter().map(|speech| speech.text);
        words.collect::<Vec<_>>()
    };
    heard(&mut trip);
    trip.press(Action::Use);
    let first = heard(&mut trip);
    let words = trip.scene().clue_words().into_iter();
    let bare = |words: &str| words.replace(['«', '»'], "");
    assert_eq!(first, words.map(|words| bare(&words)).collect::<Vec<_>>());
    assert_eq!(first.len(), 2);
    tap(&mut trip, |sheet| sheet.photo(0, 5));
    let other = heard(&mut trip);
    assert!(other.len() == 2 && other != first, "{other:?}");
    assert_eq!(heard(&mut trip), [""; 0]);

    let mut trip = tales("tales-aloud", Device::Keys, "ru", 2, 0);
    trip.read_aloud();
    trip.press(Action::Use);
    let tale = heard(&mut trip);
    assert!(tale.contains(&bare(TALES[0].lines[1])), "{tale:?}");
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

/// Дело одно — листать нечего. Подружился котик со звёздами — стрелки ведут от писем к сказкам и обратно, а окно
/// открывается на последнем деле и на последнем друге.
#[test]
fn the_arrows_turn_from_case_to_case() {
    let turns = |trip: &mut Trip| {
        let scene = trip.scene();
        let spots = scene.clue_spots(scene.clues.as_ref().unwrap());
        let mut spots = spots.into_iter().map(|(spot, _)| spot);
        spots.any(|spot| matches!(spot, Spot::Turn(_)))
    };
    for home in [Device::Keys, Device::Touch] {
        let mut trip = case(&format!("clues-one-{home:?}"), home, "ru", &ALL, &ALL);
        trip.scene().open_clues();
        assert!(!turns(&mut trip));

        let mut trip = tales(&format!("clues-turn-{home:?}"), home, "ru", 9, 1);
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(turns(&mut trip));
        let page = |trip: &mut Trip| {
            let clues = trip.scene().clues.as_ref().expect("окно открыто");
            (clues.page, clues.chosen)
        };
        assert_eq!(page(&mut trip), (2, 1));
        tap(&mut trip, |sheet| sheet.back);
        assert_eq!(page(&mut trip), (1, ROUND - 1));
        tap(&mut trip, |sheet| sheet.photo(1, 3));
        assert_eq!(page(&mut trip), (1, 3));
        tap(&mut trip, |sheet| sheet.back);
        assert_eq!(page(&mut trip), (0, SHOTS - 1));
        // Дальше первого — снова последнее.
        tap(&mut trip, |sheet| sheet.back);
        assert_eq!(page(&mut trip), (2, 1));
        tap(&mut trip, |sheet| sheet.next);
        assert_eq!(page(&mut trip), (0, SHOTS - 1));
    }
}

/// Дело закрыто — на снимке со сцены горит кнопка: нажал, и сказку показывают тут же, рядом с доской. А когда нельзя, на
/// месте строчки друга написано и прочитано вслух, почему.
#[test]
fn the_snapshot_brings_the_tale_back() {
    let replays = |trip: &mut Trip| {
        let scene = trip.scene();
        let spots = scene.clue_spots(scene.clues.as_ref().expect("окно открыто"));
        spots.iter().any(|(spot, _)| *spot == Spot::Replay)
    };
    for home in [Device::Keys, Device::Touch] {
        let mut trip = tales(&format!("clues-replay-{home:?}"), home, "ru", 9, 1);
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(!replays(&mut trip), "второе дело ещё открыто");
        tap(&mut trip, |sheet| sheet.back);
        assert!(replays(&mut trip));
        tap(&mut trip, |sheet| sheet.proof(0));
        trip.live(0.2);
        let scene = trip.scene();
        assert!(!scene.has_window() && scene.world.afar.theater.is_on());
        assert_eq!(scene.world.theater_round(), Some(0));

        trip.read_aloud();
        trip.scene().open_clues();
        tap(&mut trip, |sheet| sheet.back);
        trip.listen();
        tap(&mut trip, |sheet| sheet.proof(0));
        let words = [REPLAY, REPLAY_HITCHES[0]];
        assert_eq!(trip.scene().clue_words(), words);
        let heard = trip.listen().into_iter().map(|speech| speech.text);
        assert_eq!(heard.collect::<Vec<_>>(), words);
        tap(&mut trip, |sheet| sheet.photo(1, 3));
        assert_eq!(trip.scene().clue_words()[1], TALES[0].lines[3]);
        tap(&mut trip, |sheet| sheet.back);
        assert!(!replays(&mut trip), "у писем показывать нечего");
    }
}

/// Первую сказку досмотрели — под делом звёзд зовут сочинить свою. До этого и на странице писем кнопки нет.
#[test]
fn the_board_invites_to_make_a_tale() {
    let invites = |trip: &mut Trip| {
        let scene = trip.scene();
        let spots = scene.clue_spots(scene.clues.as_ref().expect("окно открыто"));
        spots.iter().any(|(spot, _)| *spot == Spot::Own)
    };
    for home in [Device::Keys, Device::Touch] {
        let mut trip = tales(&format!("clues-early-{home:?}"), home, "ru", 5, 0);
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(!invites(&mut trip));

        let mut trip = tales(&format!("clues-own-{home:?}"), home, "ru", 9, 1);
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(invites(&mut trip));
        tap(&mut trip, |sheet| sheet.next);
        assert!(!invites(&mut trip), "у писем её нет");
        tap(&mut trip, |sheet| sheet.back);
        tap(&mut trip, |sheet| sheet.own);
        let scene = trip.scene();
        assert!(scene.clues.is_none() && scene.storybook.is_some());
    }
}

/// Крестовиной добираются до любого места каждого дела: до портрета, стрелки, письма и крестика.
#[test]
fn the_pad_reaches_every_spot() {
    let mut trip = tales("clues-pad-reach", Device::Gamepad, "ru", 9, 1);
    trip.scene().open_clues();
    for page in 0..3 {
        let scene = trip.scene();
        scene.open_case(page);
        let spots = scene.clue_spots(scene.clues.as_ref().unwrap());
        let mut reached = vec![spots[0]];
        let mut next = 0;
        while let Some(&(_, from)) = reached.get(next) {
            for way in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                if let Some(spot) = nearest(from, way, spots.iter().copied()) {
                    if !reached.iter().any(|(known, _)| *known == spot.0) {
                        reached.push(spot);
                    }
                }
            }
            next += 1;
        }
        assert_eq!(reached.len(), spots.len(), "дело {page}: {reached:?}");
    }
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
    let hunches = STAR_CASES.iter().flat_map(|case| [case.guess, case.answer]);
    let facts = CLUES.iter().map(|clue| clue.fact).chain([MISSING, WAITS]);
    let heads = [NAME, SOLVED, GUESSES, GUESS, READ, REPLAY, "E - доска улик"];
    let talks = case_talks().flat_map(|talk| talk.iter());
    let words = talks.map(|line| line.words);
    let words = words
        .chain(guesses.clone())
        .chain(hunches.clone())
        .chain(facts.clone())
        .chain(UNTOLD)
        .chain(REPLAY_HITCHES)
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
            let is_whole = |words: &str, (size, rows): (i32, &[String])| {
                assert!(
                    size == sheet.big && rows.join(" ") == words,
                    "{code}: {rows:?}"
                );
            };
            let whole = |words: [&str; 2], page: usize| {
                let words = words.map(|words| lang.text(words).to_owned());
                let laid = sheet.lay_note(&words, page);
                for (words, (_, size, rows)) in words.iter().zip(&laid) {
                    is_whole(words, (*size, rows));
                }
            };
            for land in 0..SHOTS {
                for fact in [CLUES[land].fact, MISSING, WAITS] {
                    whole([letter_title(land as u8), fact], 0);
                }
            }
            // Строчку друга читают целиком, под именем его звезды.
            for line in TALES.iter().flat_map(|tale| tale.lines) {
                whole(["«Мур-мур-мур»", line], 1);
            }
            whole(UNTOLD, 1);
            for hitch in REPLAY_HITCHES {
                whole([REPLAY, hitch], 1);
            }
            let line = 7 * sheet.big + 4;
            for tale in &TALES {
                let question = lang.text(tale.title);
                let (size, rows) = text::settle(question, sheet.big, (wide, 3 * line - 4));
                is_whole(question, (size, &rows));
            }
            for guess in guesses.clone() {
                let words = format!("8. {}", lang.text(guess));
                assert!(text::width(&words, sheet.big) <= wide, "{code}: {words}");
            }
            for words in hunches.clone().chain([GUESS, GUESSES]) {
                let words = lang.text(words);
                assert!(text::width(words, sheet.big) <= wide, "{code}: {words}");
            }
            let room = sheet.back.0 - sheet.head.0 - 8;
            for head in [NAME, SOLVED] {
                let words = lang.text(head);
                assert!(text::width(words, sheet.big) <= room, "{code}: {words}");
            }
        }
        for way in [
            "ЛКМ по снимку - что узнали.",
            "ЛКМ по другу - его строчка.",
            "ЛКМ по снимку - сказка ещё раз.",
        ] {
            let way = lang.shown(&format!("{way} E - закрыть")).into_owned();
            let (_, rows) = text::settle(&way, 1, (DESK.note.2, 18));
            assert_eq!(rows.join(" "), way, "{code}");
        }
    }
}

/// Доска и версии не выходят из окна, а снимки не закрывают друг друга.
#[test]
fn everything_stays_inside_the_window() {
    for sheet in [&THUMBS, &DESK] {
        let frame = sheet.frame.rect();
        for page in 0..=TALES.len() {
            let photos: Vec<Area> = (0..SHOTS).map(|i| sheet.photo(page, i)).collect();
            for (i, photo) in photos.iter().enumerate() {
                assert!(frame.encloses(photo.rect()));
                let mut others = photos[..i].iter();
                assert!(others.all(|other| !other.rect().intersects(photo.rect())));
            }
            if let Some(round) = page.checked_sub(1) {
                let proof = sheet.proof(round).rect();
                assert!(frame.encloses(proof));
                assert!(photos.iter().all(|photo| !photo.rect().intersects(proof)));
            }
        }
        let Area(x, y, wide, tall) = sheet.guesses;
        let last = y + 7 * sheet.big + 6 + SHOTS as i32 * sheet.step + 7 * sheet.big;
        assert!(last <= y + tall, "{last}");
        assert!(frame.encloses(Area(x, y, wide, tall).rect()));
        let board = Area(sheet.board.0, sheet.board.1, BOARD.0 as i32, BOARD.1 as i32);
        assert!(frame.encloses(board.rect()));
        let sides = [sheet.note, sheet.read, sheet.guesses];
        let tops = [sheet.back, sheet.next, sheet.close];
        for side in sides.into_iter().chain(tops) {
            assert!(!board.rect().intersects(side.rect()), "{side:?}");
        }
        // У сказки под вопросом в три строки — счёт, «Версия Кира», она сама и ответ.
        let line = 7 * sheet.big + 4;
        assert!(7 * line + 5 * sheet.big <= sheet.guesses.3);
        assert!(sheet.back.0 + sheet.back.2 < sheet.next.0);
        assert!(sheet.next.0 + sheet.next.2 < sheet.close.0);
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test clue_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn clue_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let save = |trip: &mut Trip, name: &str| {
        let (wide, tall) = trip.app.frame.size;
        let mut pixels = vec![0u32; (wide * tall) as usize];
        trip.app.render(&mut pixels);
        let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        std::fs::write(folder.join(format!("{name}-{wide}x{tall}.bgra")), bytes).unwrap();
    };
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
            save(&mut trip, &format!("{name}-yard"));
            trip.scene().open_clues();
            trip.scene().clues.as_mut().unwrap().chosen = chosen;
            trip.live(0.1);
            save(&mut trip, &format!("{name}-window"));
        }
        // Дела звёзд: сколько друзей, сколько сказок досмотрели и чью строчку читают.
        for (friends, shown, chosen) in [
            (3, 0, 2),
            (7, 1, 0),
            (10, 1, 5),
            (21, 3, 6),
            (28, 4, 1),
            (35, 4, 4),
        ] {
            let name = format!("{code}-{home:?}-star{friends}");
            let mut trip = tales(&name, home, code, friends, shown);
            save(&mut trip, &format!("{name}-yard"));
            trip.scene().open_clues();
            trip.scene().clues.as_mut().unwrap().chosen = chosen;
            trip.live(0.1);
            save(&mut trip, &format!("{name}-window"));
        }
    }
}
