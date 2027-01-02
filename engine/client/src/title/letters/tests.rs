//! Страница «Письма»: конверт открывается, когда письмо сложено, в него входят — и возвращаются туда, откуда пришли.
use super::*;
use crate::{scene::Trip, Device};
use mur_glitch_core::{
    godot::Variant,
    lore::{Page, PARTS},
    profile::Letters,
    terrain::{Biome, Lands},
    world::save::{decode, encode},
};

fn desk(trip: &Trip) -> &Desk {
    let menu = trip.app.menu.as_ref().unwrap();
    menu.letters.as_ref().expect("открыта страница «Письма»")
}

fn tap(trip: &mut Trip, (x, y, ..): Rect) {
    trip.tap((x + 5, y + 5));
}

fn give(trip: &mut Trip, lands: &[Biome]) {
    let mut found = Lands::default();
    lands.iter().for_each(|&land| found.note(land));
    trip.app.profile.letters = Letters {
        lands: found,
        home: 4242,
    };
}

/// Со страницы «Глав» — к письмам. Войти можно только в сложенное, а «Назад» возвращает к главам.
#[test]
fn only_a_whole_letter_opens() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = Trip::new(&format!("desk-{device:?}"), device);
        give(&mut trip, &[Biome::Mushroom]);
        trip.app.open_chapters();
        trip.tap((530, 25));
        assert_eq!(desk(&trip).row().letter, Chapter::Tea, "сложено только оно");
        let go = |trip: &Trip| desk(trip).spots().iter().any(|(spot, _)| *spot == Spot::Go);
        assert!(go(&trip));
        let snow = desk(&trip).card(0);
        tap(&mut trip, snow);
        assert_eq!(desk(&trip).row().letter, Chapter::Blink);
        assert!(!go(&trip), "а это — нет");
        tap(&mut trip, BACK);
        let menu = trip.app.menu.as_ref().unwrap();
        assert!(menu.letters.is_none() && menu.chapters.is_some());

        trip.app.open_letters();
        tap(&mut trip, GO);
        let world = trip.scene().world();
        assert_eq!(world.mission.as_ref().unwrap().chapter, Chapter::Tea);
        assert_eq!(world.home, 4242);
        assert!(trip.scene().has_opening(), "сперва — три картинки");
    }
}

/// С клавиатуры и геймпада: рамка идёт по конвертам, вниз — к кнопкам.
#[test]
fn the_frame_walks_over_the_envelopes() {
    let mut trip = Trip::new("desk-keys", Device::Keys);
    give(&mut trip, &[Biome::Snow, Biome::Mushroom]);
    trip.app.open_chapters();
    for _ in 0..Chapter::ALL.len() {
        trip.press(Action::Up);
    }
    trip.press(Action::Enter);
    assert_eq!(desk(&trip).focus, Spot::Letter(Chapter::Blink));
    trip.press(Action::Right);
    assert_eq!(desk(&trip).row().letter, Chapter::Tea);
    trip.press(Action::Down);
    assert_eq!(desk(&trip).focus, Spot::Go);
    trip.press(Action::Right);
    assert_eq!(desk(&trip).focus, Spot::Back);
    trip.press(Action::Left);
    trip.press(Action::Up);
    trip.press(Action::Enter);
    assert!(trip.scene().world().is_letter());
}

/// Письмо сложили в своём мире: о нём помнит профиль. Из журнала в него входят, проживают — и возвращаются в тот же мир, на то
/// же место.
#[test]
fn the_own_world_waits_while_the_cat_is_in_the_letter() {
    let mut trip = Trip::new("desk-home", Device::Keys);
    for chapter in Chapter::ALL {
        flights::pass(&trip.app.worlds, chapter, 1, None).unwrap();
    }
    trip.app.find_worlds();
    trip.press(Action::Enter);
    trip.app.back();
    trip.live(0.5);
    trip.app.scene.as_mut().unwrap().touched = true;
    trip.app.leave();
    let file = trip.app.own[0].clone();
    let mut data = decode(&std::fs::read(&file).unwrap()).unwrap().data;
    let pages = (0..PARTS).map(|part| Page::Letter { land: 0, part }.number());
    let diary = data.get_mut("tech").unwrap();
    diary.set("read_chapters", Variant::from_iter(pages));
    std::fs::write(&file, encode(&data)).unwrap();
    assert!(trip.app.reopen(0));
    trip.live(0.5);
    let world = trip.scene().world();
    let (home, day) = (world.home, world.clock.day);
    let here = world.hero.position;
    let known = trip.app.profile.letters;
    assert!(known.lands.has(Biome::Snow) && known.home == home);
    let saved = crate::worlds::profile(&trip.app.worlds, None);
    assert_eq!(saved.letters, known, "и на диске");

    trip.app.grant(Some(crate::Wish::Relive(Chapter::Blink)));
    let world = trip.scene().world();
    assert!(world.is_letter() && world.home == home);
    let look = world.author().unwrap().look;
    assert_ne!(look.0, trip.app.profile.look, "сегодня котик — фонарщик");
    trip.live(0.5);

    trip.app.grant(Some(crate::Wish::Home));
    let world = trip.scene().world();
    assert!(!world.is_letter() && world.home == home && world.clock.day == day);
    assert!(world.hero.position.distance_to(here) < 24.);
}

#[test]
fn every_letter_fits_the_page_in_every_language() {
    use crate::title::languages::{drawn, russian, LANGUAGES};
    for code in LANGUAGES {
        let mut trip = Trip::new(&format!("letters-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        let lands = Chapter::LETTERS.map(|letter| letter.letter().unwrap());
        for found in [&lands[..], &[]] {
            give(&mut trip, found);
            trip.app.open_letters();
            for number in 0..Chapter::LETTERS.len() {
                let desk = trip.app.menu.as_mut().unwrap().letters.as_mut().unwrap();
                desk.chosen = number;
                let lang = desk.lang;
                let lines = drawn(&trip.app);
                let left: Vec<_> = lines.iter().filter(|line| russian(line)).collect();
                assert!(left.is_empty(), "{code}: {left:?}");
                let brief = Chapter::LETTERS[number].book().brief;
                for words in [brief, CLOSED] {
                    let rows = wrap(lang.text(words), LETTERS).len() as i32;
                    assert!(ABOUT.1 + 24 + rows * 18 < TOLD, "{code}: {rows}");
                }
            }
        }
    }
    let widest = Chapter::LETTERS.len() as i32 * (CARD.0 + GAP);
    assert!(widest < 620 && TOP + CARD.1 < ABOUT.1 && FEET.1 + 40 < GO.1);
}
