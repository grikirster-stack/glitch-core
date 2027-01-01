//! Открытка глазами игрока: кнопка в журнале, подписи по кругу, снимок без плашек и файл для друга.
use super::*;
use crate::{
    album::NAME as ALBUM,
    leaflet::TORN,
    scene::{knock::tests::starry_yard, tests::language::is_russian, Parcel, Trip},
    text::{clashes, labels},
    tr::Lang,
    Action,
};
use std::{fs, time::Duration};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

/// Нажать кнопку окна.
fn press(trip: &mut Trip, spot: Spot) {
    let mut spots = trip.scene().postcard_spots().into_iter();
    let (_, area) = spots
        .find(|(known, _)| *known == spot)
        .expect("кнопка на месте");
    trip.tap(area.middle());
}

/// Слова кадра и то, чем они мешают друг другу.
fn read(trip: &mut Trip) -> (Vec<String>, Vec<String>) {
    let size = trip.app.frame.size;
    let mut dots = vec![0; (size.0 * size.1) as usize];
    let start = dots.as_ptr() as usize;
    let labels = labels(|| trip.app.render(&mut dots));
    let wrong = clashes(&labels, start, size);
    let words = labels.into_iter().map(|label| label.words);
    (words.filter(|words| !words.is_empty()).collect(), wrong)
}

/// Со страницы «Мир» — к открытке. Подписи идут по кругу, и среди них — позывной истории.
#[test]
fn the_world_page_leads_to_the_postcard() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = starry_yard(&format!("card-open-{home:?}"), home, 1, None);
        trip.scene().open_journal();
        trip.scene().open_world_page();
        assert!(
            read(&mut trip).0.contains(&NAME.into()),
            "кнопка на странице"
        );
        trip.scene().open_postcard();
        let words = trip.scene().postcard_words();
        assert_eq!(words[0], "Привет из Мурграда!");
        assert!(words.contains(&"Я здесь, отзовись!".into()));
        for line in &words {
            assert!(read(&mut trip).0.contains(line), "{line}");
            press(&mut trip, Spot::Turn(1));
        }
        assert_eq!(trip.scene().postcard.as_ref().unwrap().page, 0, "по кругу");
        press(&mut trip, Spot::Turn(-1));
        let last = words.len() - 1;
        assert_eq!(trip.scene().postcard.as_ref().unwrap().page, last);
        press(&mut trip, Spot::Close);
        assert!(!trip.scene().has_window());
    }
}

/// На снимке — мир, а не окно и не плашки: у двух кадров с разными плашками он одинаковый.
#[test]
fn the_picture_shows_the_world_and_nothing_else() {
    let mut trip = starry_yard("card-view", Device::Touch, 1, None);
    trip.live(1.);
    let words = labels(|| {
        trip.scene().snapshot();
    });
    let plates = ["ИМПУЛЬС", "Импульс", "меню", "День 1"];
    let has_plate = words.iter().any(|label| plates.contains(&&*label.words));
    assert!(
        !has_plate,
        "{:?}",
        words.iter().map(|it| &it.words).collect::<Vec<_>>()
    );
    let bare = trip.scene().snapshot();
    trip.scene().open_journal();
    assert_eq!(trip.scene().snapshot(), bare);
    let colors: std::collections::BTreeSet<_> = bare.iter().collect();
    assert!(colors.len() > 50, "{}", colors.len());
}

/// Открытка уходит другу картинкой втрое крупнее, и имени игрока на ней нет.
#[test]
fn the_postcard_becomes_a_picture_for_a_friend() {
    let mut trip = starry_yard("card-send", Device::Keys, 1, None);
    trip.app.profile.nick = Some("Тайна".into());
    trip.scene().open_postcard();
    let (words, _) = read(&mut trip);
    assert!(
        !words.iter().any(|line| line.contains("Тайна")),
        "{words:?}"
    );
    assert!(
        words.iter().any(|line| line == "Мур-Глитч · мир 31337"),
        "{words:?}"
    );
    press(&mut trip, Spot::Send);
    let mut path = None;
    for _ in 0..600 {
        path = trip.app.asks_parcel();
        if path.is_some() {
            break;
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    let path = path.expect("открытка записана");
    assert_eq!(path.extension().unwrap(), "png");
    let file = fs::read(&path).unwrap();
    assert!(file.starts_with(b"\x89PNG"));
    let number = |at: usize| u32::from_be_bytes(file[at..at + 4].try_into().unwrap());
    assert_eq!((number(16), number(20)), (430 * 3, 262 * 3));
    assert!((20_000..900_000).contains(&file.len()), "{}", file.len());
    trip.app.parcel_sent(true);
    let card = trip.scene().postcard.as_ref().unwrap();
    assert!(!card.sending.is_writing && card.sending.told.unwrap().0 == COPIED);
}

/// Рамка геймпада доходит до каждой кнопки, а B закрывает окно.
#[test]
fn the_frame_walks_over_the_buttons() {
    let mut trip = starry_yard("card-pad", Device::Gamepad, 1, None);
    trip.scene().open_postcard();
    let mut seen = Vec::new();
    for way in [(0, 1), (0, -1), (1, 0), (1, 0), (-1, 0), (-1, 0)] {
        let scene = trip.scene();
        scene.steer_postcard(way);
        let at = scene.cursor();
        let mut spots = scene.postcard_spots().into_iter();
        seen.extend(spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot));
    }
    for (spot, _) in trip.scene().postcard_spots() {
        assert!(seen.contains(&spot), "{spot:?}: {seen:?}");
    }
    trip.press(Action::Close);
    assert!(!trip.scene().has_window());
}

/// Слова переведены, не вылезают за край и не ложатся друг на друга ни на одном языке.
#[test]
fn the_postcard_speaks_every_language() {
    for home in [Device::Keys, Device::Touch] {
        for code in LANGUAGES {
            let mut trip = starry_yard(&format!("card-{code}-{home:?}"), home, 1, None);
            trip.app.profile.language = code.into();
            trip.scene().lang = Lang::from_code(code);
            trip.scene().new_year = Some((2027, 31337));
            trip.scene().open_postcard();
            trip.live(0.1);
            for _ in 0..trip.scene().postcard_words().len() {
                let (words, wrong) = read(&mut trip);
                let wrong: Vec<_> = wrong
                    .iter()
                    .filter(|line| home == Device::Touch || line.contains("за краем"))
                    .collect();
                assert!(wrong.is_empty(), "{code} {home:?}: {wrong:?}");
                if home == Device::Touch {
                    let strange: Vec<_> = words.iter().filter(|words| is_russian(words)).collect();
                    assert!(code == "ru" || strange.is_empty(), "{code}: {strange:?}");
                }
                press(&mut trip, Spot::Turn(1));
            }
        }
    }
}

/// Открытки из каждого края для глаз: `MUR_FRAMES=папка cargo test frames_of_postcards -- --ignored`.
#[test]
#[ignore = "пишет картинки на диск для глаз человека"]
fn frames_of_postcards() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    fs::create_dir_all(&folder).unwrap();
    for land in Biome::ALL {
        let mut trip = Trip::new(&format!("card-frames-{land:?}"), Device::Touch);
        let player = crate::worlds::player(&trip.app.profile, Device::Touch);
        let mut world = mur_glitch_core::world::GameWorld::new(31337, land, player);
        world.clock.time = 0.4;
        trip.app.start_world(world, None);
        trip.live(3.);
        trip.scene().open_postcard();
        trip.scene().send_postcard();
        let Some(Parcel::Card { photo, .. }) = trip.scene().take_parcel() else {
            panic!("открытка готова");
        };
        let file = mur_glitch_core::png::photo(&photo.dots, photo.wide, photo.zoom);
        fs::write(folder.join(format!("{land:?}.png")), file).unwrap();
    }
}

/// Со страницы «История» — к альбому, на последний снимок. Листают его по кругу, а подпись у каждого снимка своя, на языке
/// игрока. Кнопки на странице друг другу не мешают.
#[test]
fn the_story_page_opens_the_album() {
    let captions = [
        "Мне постучали в ответ!",
        "Новое имя: Мельница «Ля-мур-ля»",
        "Письмо из Города котиков",
        "Сказка «Куда укатился красный клубок?»",
        "Мир «Мурград» поёт моё имя!",
        "Мой друг со звезды «Лу-ля-ви»",
    ];
    for home in [Device::Keys, Device::Touch] {
        for code in LANGUAGES {
            let mut trip = starry_yard(&format!("album-{code}-{home:?}"), home, 3, None);
            trip.app.profile.language = code.into();
            trip.scene().lang = Lang::from_code(code);
            trip.scene().open_tale();
            let album = trip.scene().lang.text(ALBUM);
            assert!(!read(&mut trip).0.iter().any(|words| words == album));
            trip.scene().close_window();
            for (day, words) in (1..).zip(captions) {
                let dots = trip.scene().snapshot();
                trip.scene().album.borrow_mut().add(Snap {
                    words: words.into(),
                    day,
                    seed: Some(31337),
                    wide: SNAPSHOT.0 as usize,
                    dots,
                });
            }
            trip.scene().open_tale();
            let (words, wrong) = read(&mut trip);
            assert!(
                words.iter().any(|words| words == album),
                "{code}: {words:?}"
            );
            assert!(wrong.is_empty(), "{code} {home:?}: {wrong:?}");
            let button = trip.scene().album_key().expect("кнопка на странице");
            trip.tap(button);
            let card = trip.scene().postcard.as_ref().unwrap();
            assert!(card.is_album() && card.page == captions.len() - 1);
            for number in (0..captions.len()).rev() {
                let shown = trip.scene().album_words().unwrap();
                assert_eq!(code == "ru", shown == captions[number], "{shown}");
                assert!(code == "ru" || !is_russian(&shown), "{code}: {shown}");
                let (words, wrong) = read(&mut trip);
                let line = words.iter().any(|words| shown.starts_with(words.as_str()));
                assert!(line, "{shown}: {words:?}");
                let wrong: Vec<_> = wrong
                    .iter()
                    .filter(|line| home == Device::Touch || line.contains("за краем"))
                    .collect();
                assert!(wrong.is_empty(), "{code} {home:?}: {wrong:?}");
                press(&mut trip, Spot::Turn(-1));
            }
            let card = trip.scene().postcard.as_ref().unwrap();
            assert_eq!(card.page, captions.len() - 1, "по кругу");
            press(&mut trip, Spot::Close);
            assert!(!trip.scene().has_window());
        }
    }
}

/// Подпись под снимком читают вслух, когда на нём остановились. А испорченный файл альбома не роняет игру.
#[test]
fn the_album_is_read_aloud_and_survives_a_torn_page() {
    let mut trip = starry_yard("album-aloud", Device::Touch, 1, None);
    trip.read_aloud();
    let _ = trip.listen();
    let dots = trip.scene().snapshot();
    for (day, words) in [
        (1, "Мне постучали в ответ!"),
        (2, "Мой первый цветок света"),
    ] {
        let wide = if day == 1 { 7 } else { SNAPSHOT.0 as usize };
        trip.scene().album.borrow_mut().add(Snap {
            words: words.into(),
            day,
            seed: None,
            wide,
            dots: dots.clone(),
        });
    }
    trip.scene().open_album();
    let heard: Vec<_> = trip
        .listen()
        .into_iter()
        .map(|speech| speech.text)
        .collect();
    assert!(
        heard
            .iter()
            .any(|words| words.contains("первый цветок света")),
        "{heard:?}"
    );
    press(&mut trip, Spot::Turn(1));
    let (words, _) = read(&mut trip);
    assert!(words.contains(&TORN.into()), "{words:?}");
    press(&mut trip, Spot::Send);
    assert!(trip.scene().postcard.is_some());
}
