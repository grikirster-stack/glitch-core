//! Альбом в главном меню глазами игрока: карточка с последним снимком, страницы по кругу, голос и картинка для друга.
use super::*;
use crate::{
    leaflet::SNAPSHOT,
    scene::Trip,
    screen::Device,
    text::{clashes, labels},
    title::{
        languages::{drawn, russian, LANGUAGES},
        Pick, Target,
    },
    tr::Lang,
};
use std::time::Duration;

const CAPTIONS: [&str; 3] = [
    "Мне постучали в ответ!",
    "Сказка «Куда укатился красный клубок?»",
    "У рощи есть имя: «Лу-лу»",
];

/// Меню игрока, у которого в альбоме уже столько снимков.
fn menu(name: &str, home: Device, count: usize) -> Trip {
    let trip = Trip::new(name, home);
    for (i, words) in CAPTIONS.into_iter().enumerate().take(count) {
        let (wide, tall) = SNAPSHOT;
        let dot = |x: i32, y: i32| {
            let color = [0x3366aa, 0xaa6633, 0x66aa33][(i + (x / 60 + y / 40) as usize) % 3];
            0xff00_0000 | color
        };
        let dots = (0..tall).flat_map(|y| (0..wide).map(move |x| dot(x, y)));
        trip.app.album.borrow_mut().add(Snap {
            words: words.into(),
            day: i as i64 + 1,
            seed: Some(31337),
            dots: dots.collect(),
            wide: wide as usize,
        });
    }
    trip
}

fn page(trip: &Trip) -> Option<&Page> {
    trip.app.menu.as_ref()?.album.as_ref()
}

/// Середина кнопки в точках кадра.
fn middle(trip: &Trip, (x, y, wide, tall): Rect) -> (i32, i32) {
    let (left, top) = trip.app.frame.stage();
    (left + x + wide / 2, top + y + tall / 2)
}

/// Пока снимков нет, нет и карточки: нажимать там нечего, и слова «Альбом» в меню не видно.
#[test]
fn the_card_comes_with_the_first_picture() {
    let trip = menu("menu-album-empty", Device::Keys, 0);
    let at = middle(&trip, PLACE);
    assert!(trip.app.menu_target(at).is_none() && !drawn(&trip.app).contains(&NAME.into()));
    let trip = menu("menu-album-first", Device::Keys, 1);
    assert!(trip.app.menu_target(at) == Some(Target::Item(Pick::Album, 0)));
    assert!(drawn(&trip.app).contains(&NAME.into()));
}

/// Карточка открывает последний снимок, стрелки листают по кругу, «Назад» ведёт в меню, и рамка ждёт на карточке.
#[test]
fn the_card_opens_the_last_picture_and_the_pages_go_round() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = menu(&format!("menu-album-{home:?}"), home, 3);
        trip.tap((PLACE.0 + 20, PLACE.1 + 20));
        assert_eq!(page(&trip).unwrap().number, 2);
        let mut seen = Vec::new();
        for _ in 0..3 {
            seen.push(page(&trip).unwrap().number);
            let words = drawn(&trip.app);
            let first = CAPTIONS[page(&trip).unwrap().number]
                .split(' ')
                .next()
                .unwrap();
            assert!(
                words.iter().any(|line| line.starts_with(first)),
                "{words:?}"
            );
            trip.tap((NEXT.0 + 10, NEXT.1 + 10));
        }
        assert_eq!((seen, page(&trip).unwrap().number), (vec![2, 0, 1], 2));
        trip.app.menu_key(Action::Left);
        assert_eq!(page(&trip).unwrap().number, 1);
        trip.tap((BACK.0 + 10, BACK.1 + 10));
        assert!(page(&trip).is_none() && trip.app.menu.as_ref().unwrap().focus == Pick::Album);
        trip.app.menu_key(Action::Enter);
        assert!(page(&trip).is_some());
        assert!(trip.app.menu_back() && page(&trip).is_none());
    }
    // Один снимок листать некуда.
    let mut trip = menu("menu-album-one", Device::Keys, 1);
    trip.app.open_album_page();
    assert_eq!(page(&trip).unwrap().spots().len(), 2);
    trip.app.menu_key(Action::Right);
    assert_eq!(page(&trip).unwrap().number, 0);
}

/// Каждый снимок читают вслух, если просили, а закрыли альбом — голос молчит.
#[test]
fn the_pictures_are_read_aloud() {
    let mut trip = menu("menu-album-aloud", Device::Touch, 3);
    trip.read_aloud();
    let _ = trip.listen();
    trip.app.open_album_page();
    let heard = |trip: &mut Trip| {
        let speeches = trip.listen().into_iter();
        speeches.map(|speech| speech.text).collect::<Vec<_>>()
    };
    // Кавычки голосу не нужны.
    assert_eq!(heard(&mut trip), ["У рощи есть имя: Лу-лу"]);
    trip.app.press_album(Spot::Turn(1));
    assert_eq!(heard(&mut trip), ["Мне постучали в ответ!"]);
    trip.app.press_album(Spot::Back);
    assert_eq!(heard(&mut trip), Vec::<String>::new());
}

/// Снимок уходит другу открыткой втрое крупнее, как и из мира, а пока его пишут, кнопка ждёт.
#[test]
fn a_picture_goes_to_a_friend_from_the_menu() {
    let mut trip = menu("menu-album-send", Device::Keys, 2);
    trip.app.open_album_page();
    trip.app.menu_key(Action::Enter);
    let mut path = None;
    for _ in 0..600 {
        path = trip.app.asks_parcel();
        if path.is_some() {
            break;
        }
        assert!(page(&trip).unwrap().sending.is_writing);
        std::thread::sleep(Duration::from_millis(20));
    }
    let file = std::fs::read(path.expect("снимок записан")).unwrap();
    let number = |at: usize| u32::from_be_bytes(file[at..at + 4].try_into().unwrap());
    assert_eq!((number(16), number(20)), (430 * 3, 262 * 3));
    trip.app.parcel_sent(true);
    let sending = &page(&trip).unwrap().sending;
    assert!(!sending.is_writing && sending.told.unwrap().0 == COPIED);
    assert!(drawn(&trip.app)
        .iter()
        .any(|line| line.contains("Открытка скопирована")));
    trip.live(20.);
    assert!(page(&trip).unwrap().sending.told.is_none());
}

/// Карточка и страница на каждом языке: всё переведено и помещается.
#[test]
fn the_album_speaks_every_language() {
    for code in LANGUAGES.into_iter().chain(["ru"]) {
        let mut trip = menu(&format!("menu-album-{code}"), Device::Touch, 3);
        trip.app.profile.language = code.into();
        let album = Lang::from_code(code).text(NAME);
        assert!(text::width(album, 1) <= PLACE.2 - 6, "{album}");
        trip.app.open_album_page();
        for _ in 0..3 {
            let size = trip.app.frame.size;
            let mut dots = vec![0; (size.0 * size.1) as usize];
            let start = dots.as_ptr() as usize;
            let labels = labels(|| trip.app.render(&mut dots));
            let wrong = clashes(&labels, start, size);
            assert!(wrong.is_empty(), "{code}: {wrong:?}");
            let left = labels.iter().filter(|label| russian(&label.words));
            assert!(code == "ru" || left.count() == 0, "{code}");
            trip.app.press_album(Spot::Turn(1));
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_the_menu_album -- --ignored`. Снимки в альбоме делает сама
/// игра: котик прошёл две главы.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_menu_album() {
    use mur_glitch_core::campaign::{Chapter, Station};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for home in [Device::Touch, Device::Keys] {
        for code in ["ru", "tr"] {
            let mut trip = Trip::new(&format!("frames-menu-{code}-{home:?}"), home);
            trip.app.profile.language = code.into();
            for (chapter, last) in [
                (Chapter::Postcard, Station::Scope),
                (Chapter::Radio, Station::Manifest),
            ] {
                trip.app.begin_flight(chapter);
                trip.live(0.1);
                trip.come(last);
                trip.live(3.);
                trip.finish();
            }
            trip.app.scene = None;
            let save = |app: &App, name: &str| {
                let (wide, tall) = app.frame.size;
                let mut dots = vec![0u32; (wide * tall) as usize];
                app.render(&mut dots);
                let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{home:?}_{code}_{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            save(&trip.app, "menu");
            trip.app.open_album_page();
            save(&trip.app, "page");
        }
    }
}
