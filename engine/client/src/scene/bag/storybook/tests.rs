//! Своя сказка глазами игрока: картинки меняются стрелками, сказка помнится в профиле, идёт в театр и уходит к другу
//! картинкой.
use super::*;
use crate::{
    scene::{bag::clues::tests::tales, Trip},
    tr::Lang,
    Action,
};
use mur_glitch_core::world::{Speaker, REPLAY_HITCHES};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

/// Котик у доски улик, первую сказку звёзд он уже видел, и окно открыто.
fn book(name: &str, home: Device, code: &str) -> Trip {
    let mut trip = tales(name, home, code, 9, 1);
    trip.scene().open_storybook();
    trip
}

fn tap(trip: &mut Trip, spot: Spot) {
    let mut spots = trip.scene().storybook_spots().into_iter();
    let (_, area) = spots.find(|(other, _)| *other == spot).expect("есть где");
    trip.tap(area.middle());
}

/// Стрелка и сама сцена меняют картинку, кадр ленты выбирает строчку, а сказка ложится в профиль и ждёт там до другого раза.
#[test]
fn pictures_turn_and_the_tale_is_kept() {
    for home in [Device::Touch, Device::Keys] {
        let mut trip = book(&format!("tale-turn-{home:?}"), home, "ru");
        assert_eq!(trip.scene().own_tale, OwnTale::default());
        tap(&mut trip, Spot::Turn(1));
        tap(&mut trip, Spot::Step(3));
        assert_eq!(trip.scene().storybook.as_ref().unwrap().step, 3);
        tap(&mut trip, Spot::Stage);
        tap(&mut trip, Spot::Stage);
        tap(&mut trip, Spot::Step(6));
        tap(&mut trip, Spot::Turn(-1));
        let tale = OwnTale::default();
        let tale = tale.turned(0, 1).turned(3, 2).turned(6, -1);
        assert_eq!(trip.scene().own_tale, tale);
        assert_eq!(trip.app.profile.tale, tale, "помнит и профиль");
        tap(&mut trip, Spot::Lucky);
        let lucky = trip.scene().own_tale;
        assert_ne!(lucky, tale);
        tap(&mut trip, Spot::Close);
        assert!(!trip.scene().has_window());
        trip.scene().open_storybook();
        assert_eq!(trip.scene().own_tale, lucky);
    }
}

/// «Показать в театре»: окно закрылось, сказку рассказывает сам котик, и облачко висит над крышей, а не поверх сцены. Идёт уже
/// другая — окно говорит почему.
#[test]
fn the_tale_goes_to_the_theater() {
    for home in [Device::Touch, Device::Keys] {
        let mut trip = book(&format!("tale-show-{home:?}"), home, "ru");
        tap(&mut trip, Spot::Turn(1));
        let tale = trip.scene().own_tale;
        tap(&mut trip, Spot::Show);
        trip.live(0.2);
        let scene = trip.scene();
        assert!(!scene.has_window() && scene.world.afar.theater.is_on());
        assert_eq!(scene.world.playbill().unwrap().show, Show::Own(tale));
        while !matches!(
            trip.scene().world.afar.theater.speech(),
            Some((Speaker::Author, _))
        ) {
            trip.live(0.2);
        }
        let scene = trip.scene();
        let site = scene.world.aerial.site.unwrap();
        let (at, ..) = scene.theater_bubble(site, scene.frame()).expect("облачко");
        assert!(at.distance_to(scene.world.hero.position) < 20.);

        trip.scene().open_storybook();
        tap(&mut trip, Spot::Show);
        let book = trip.scene().storybook.as_ref().expect("окно на месте");
        assert_eq!(book.sending.told.unwrap().0, REPLAY_HITCHES[0]);
    }
}

/// Листок для друга — картинка из семи кадров. Пока он пишется, кнопка ждёт.
#[test]
fn the_tale_becomes_a_picture_for_a_friend() {
    let mut trip = book("tale-send", Device::Touch, "ru");
    // Забирает листок сама игра, поэтому просим его мимо неё.
    trip.scene().send_tale();
    let Some(Parcel::Card { photo, name }) = trip.scene().take_parcel() else {
        panic!("листок готов");
    };
    assert_eq!(name, "Мур-Глитч - Моя сказка");
    assert_eq!(photo.dots.len(), (SHEET.0 * SHEET.1) as usize);
    let mut colors = photo.dots.clone();
    colors.sort_unstable();
    colors.dedup();
    assert!(colors.len() > 40, "на листке нарисованы куклы");
    trip.scene().send_tale();
    assert!(trip.scene().take_parcel().is_none(), "он ещё пишется");
    trip.scene().parcel_sent(false);
    trip.scene().send_tale();
    assert!(trip.scene().take_parcel().is_some());
}

/// Крестовиной добираются до любого места окна. Сцена не в счёт: её листают стрелками.
#[test]
fn the_pad_reaches_every_spot() {
    for home in [Device::Gamepad, Device::Keys] {
        let mut trip = book(&format!("tale-pad-{home:?}"), home, "ru");
        let spots = trip.scene().storybook_spots().into_iter();
        let spots: Vec<_> = spots.filter(|(spot, _)| *spot != Spot::Stage).collect();
        let first = trip.scene().storybook_plan().photo(0);
        let mut reached = vec![(Spot::Step(0), first)];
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
        assert_eq!(reached.len(), spots.len(), "{reached:?}");
    }
    let mut trip = book("tale-pad-steps", Device::Gamepad, "ru");
    trip.push(crate::Button::Right);
    trip.push(crate::Button::Right);
    assert_eq!(trip.scene().storybook.as_ref().unwrap().step, 1);
}

/// Просили читать вслух — картинку сменили, и голос читает новую строчку.
#[test]
fn the_voice_reads_every_picture() {
    let mut trip = tales("tale-aloud", Device::Touch, "ru", 9, 1);
    // Сказка ложится в профиль, и настройки перечитывают вместе с ней.
    assert!(trip.app.set_setting("access", "aloud", true.into()));
    trip.read_aloud();
    trip.scene().open_storybook();
    let heard = |trip: &mut Trip| {
        let words = trip.listen().into_iter().map(|speech| speech.text);
        words.collect::<Vec<_>>().join(" ")
    };
    assert!(heard(&mut trip).contains("Жил-был котик"));
    tap(&mut trip, Spot::Turn(1));
    assert!(heard(&mut trip).contains("Жила-была мышка"));
    tap(&mut trip, Spot::Step(6));
    assert!(heard(&mut trip).contains("Пропажа нашлась"));
    assert_eq!(heard(&mut trip), "", "одно и то же не повторяет");
    trip.press(Action::Close);
    assert!(!trip.scene().has_window());
}

/// Каждая строчка на любом языке видна целиком: и в окне крупными буквами, и под кадром листка.
#[test]
fn every_line_speaks_every_language() {
    let is_russian = |letter: char| ('а'..='я').contains(&letter.to_lowercase().next().unwrap());
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        let mut words = vec![NAME, INVITE, SHOW, LUCKY, SEND, WRITES, COPIED];
        let mut lines = Vec::new();
        for step in 0..ROUND {
            for by in 0..OwnTale::choices(step) as i32 {
                let tale = OwnTale::default().turned(step, by);
                lines.push(tale.line(step));
                words.push(tale.title());
            }
        }
        for key in words.iter().chain(&lines) {
            let shown = lang.text(key);
            assert!(
                code == "ru" || !shown.chars().any(is_russian),
                "{code}: {key}"
            );
        }
        for line in lines {
            let line = lang.text(line);
            for plan in [&THUMBS, &DESK] {
                let (size, rows) = text::settle(line, 2, (plan.words.2, plan.words.3));
                assert!(size == 2 && rows.join(" ") == line, "{code}: {rows:?}");
            }
            let room = (SCENE.0 * LARGER, PITCH.1 - SCENE.1 * LARGER - 8);
            let (_, rows) = text::settle(line, 1, room);
            assert_eq!(rows.join(" "), line, "{code}: под кадром не влезло");
        }
        for plan in [&THUMBS, &DESK] {
            let fits = |words: &str, area: Area| {
                let wide = text::width(lang.text(words), plan.big);
                assert!(wide <= area.2 - 4, "{code}: {words}");
            };
            fits(SHOW, plan.show);
            fits(LUCKY, plan.lucky);
            fits(SEND, plan.send);
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_tales -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_tales() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    let keep = |name: String, dots: &[u32]| {
        let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        std::fs::write(folder.join(name), bytes).unwrap();
    };
    for home in [Device::Touch, Device::Keys] {
        let mut trip = book(&format!("tale-frames-{home:?}"), home, "ru");
        for number in 0..9 {
            let scene = trip.scene();
            // Первая — с картинки для документов: мышка, носок и синий глаз.
            let mouse = OwnTale::default().turned(0, 1).turned(1, 2).turned(3, 1);
            scene.own_tale = match number {
                0 => mouse,
                salt => OwnTale::shuffled(salt),
            };
            scene.storybook.as_mut().unwrap().step = (number as usize + 1) % ROUND;
            trip.live(0.7);
            let dots = trip.scene().shot();
            let wide = trip.scene().shape.size.0;
            keep(format!("tale_{home:?}_{number}-{wide}x360.bgra"), &dots);
            trip.scene().send_tale();
            let Some(Parcel::Card { photo, .. }) = trip.scene().take_parcel() else {
                panic!("листок готов");
            };
            trip.scene().parcel_sent(true);
            let (wide, tall) = (photo.wide, photo.dots.len() / photo.wide);
            keep(format!("comic_{number}-{wide}x{tall}.bgra"), &photo.dots);
        }
    }
}
