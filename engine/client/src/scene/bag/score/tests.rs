//! «Моя песня» глазами игрока: кнопка в журнале, ноты, послушать, остановить и отправить.
use super::*;
use crate::{
    scene::{
        knock::tests::starry_yard, tests::language::is_russian, tune::tests::sung_world, Order,
        Trip,
    },
    text::{clashes, labels},
    worlds, Action,
};
use mur_glitch_core::{terrain::Biome, world::GameWorld};
use std::{fs, time::Duration};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];

/// Нажать кнопку окна.
fn press(trip: &mut Trip, spot: Spot) {
    let mut spots = trip.scene().score_spots().into_iter();
    let (_, area) = spots
        .find(|(known, _)| *known == spot)
        .expect("кнопка на месте");
    trip.tap(area.middle());
}

fn title(trip: &mut Trip) -> &'static str {
    let scene = trip.scene();
    let choir = scene.score_choir(scene.score.as_ref().expect("окно открыто"));
    scene.score_title(&choir)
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

/// Из журнала — к нотам: своя песня, а по стрелке — песня звёзд. Пока имён нет, нет и кнопки.
#[test]
fn the_journal_leads_to_the_notes() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = starry_yard(&format!("score-open-{home:?}"), home, 3, None);
        trip.scene().open_tale();
        assert!(
            read(&mut trip).0.contains(&OWN.into()),
            "кнопка на странице истории"
        );
        trip.scene().open_score();
        assert_eq!(title(&mut trip), OWN);
        press(&mut trip, Spot::Turn(1));
        assert_eq!(title(&mut trip), STARS);
        press(&mut trip, Spot::Turn(1));
        assert_eq!(title(&mut trip), OWN, "по кругу");
        press(&mut trip, Spot::Close);
        assert!(!trip.scene().has_window());
    }
    let mut trip = Trip::new("score-none", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let world = GameWorld::new(31337, Biome::Meadow, player);
    trip.app.start_world(world, None);
    trip.scene().open_tale();
    let label = trip.scene().score_label();
    assert!(label.is_none() && !read(&mut trip).0.contains(&OWN.into()));
}

/// В мире, у которого уже есть имя, на странице истории — «Песня мира»: он сам, сосед и те, кто стучал у таблички. Имена мира и
/// соседа переведены, а ники — нет.
#[test]
fn a_world_with_a_name_has_its_own_song() {
    for code in LANGUAGES {
        let mut trip = Trip::new(&format!("score-world-{code}"), Device::Touch);
        let player = worlds::player(&trip.app.profile, Device::Touch);
        let guests = [(77, "Пушок"), (78, "Kira"), (79, "Тим")];
        trip.app.profile.language = code.into();
        trip.app.start_world(sung_world(player, &guests), None);
        let scene = trip.scene();
        scene.lang = crate::tr::Lang::from_code(code);
        scene.open_tale();
        let label = scene.lang.text(WORLD);
        assert!(is_russian(label) == (code == "ru"));
        let (words, _) = read(&mut trip);
        assert!(words.iter().any(|line| line == label), "{code}: {words:?}");
        trip.scene().open_score();
        assert_eq!(title(&mut trip), WORLD);
        trip.live(0.1);
        let (words, wrong) = read(&mut trip);
        assert!(wrong.is_empty(), "{code}: {wrong:?}");
        let lang = trip.scene().lang;
        for name in ["Мурград", "Пончик"] {
            let name = lang.text(name);
            assert!(words.iter().any(|line| line == name), "{code}: {words:?}");
        }
        for (_, nick) in guests {
            assert!(words.iter().any(|line| line == nick), "{code}: {words:?}");
        }
    }
}

/// Попросили спеть — песня звучит сразу, даже если «Музыка» выключена, и слоги светятся. Нажали ещё раз — смолкла.
#[test]
fn the_song_is_sung_when_asked() {
    let mut trip = starry_yard("score-listen", Device::Keys, 3, None);
    trip.scene().open_score();
    trip.scene().listen_score();
    let scene = trip.scene();
    scene.cues.clear();
    let orders = scene.step_music(0.05, false);
    assert!(matches!(&orders[..], [Order::Sing(notes)] if !notes.is_empty()));
    let heard = (0..60).filter_map(|_| {
        scene.step_music(0.05, false);
        scene.music.syllable()
    });
    assert!(heard.count() > 10);
    scene.listen_score();
    assert_eq!(scene.step_music(0.05, false), [Order::Sing(Vec::new())]);
    scene.sound = 0;
    scene.listen_score();
    let sending = &scene.score.as_ref().unwrap().sending;
    assert_eq!(sending.told.unwrap().0, MUTED);
}

/// Песня уходит другу звуковым файлом: пишет её писарь, а кнопка пока ждёт.
#[test]
fn the_song_becomes_a_file_for_a_friend() {
    let mut trip = starry_yard("score-send", Device::Keys, 1, None);
    trip.scene().open_score();
    assert_eq!(trip.app.asks_parcel(), None);
    press(&mut trip, Spot::Send);
    let mut path = None;
    for _ in 0..600 {
        path = trip.app.asks_parcel();
        if path.is_some() {
            break;
        }
        assert!(trip.scene().score.as_ref().unwrap().sending.is_writing);
        std::thread::sleep(Duration::from_millis(50));
    }
    let path = path.expect("песня записана");
    assert_eq!(path.extension().unwrap(), "wav");
    let file = fs::read(&path).unwrap();
    // Около минуты, моно, 22 050 отсчётов в секунду, и самое громкое место слышно хорошо.
    assert!(
        (1_500_000..4_500_000).contains(&file.len()),
        "{}",
        file.len()
    );
    let sound = file[44..].chunks_exact(2);
    let sound = sound.map(|pair| i16::from_le_bytes([pair[0], pair[1]]).unsigned_abs());
    assert!((24_000..28_000).contains(&sound.max().unwrap()));
    trip.app.parcel_sent(true);
    let sending = &trip.scene().score.as_ref().unwrap().sending;
    assert!(!sending.is_writing && sending.told.unwrap().0 == COPIED);
}

/// Рамка геймпада доходит до каждой кнопки, а B закрывает окно.
#[test]
fn the_frame_walks_over_the_buttons() {
    let mut trip = starry_yard("score-pad", Device::Gamepad, 3, None);
    trip.scene().open_score();
    let mut seen = Vec::new();
    for way in [(0, 1), (1, 0), (0, -1), (1, 0), (1, 0)] {
        let scene = trip.scene();
        scene.steer_score(way);
        let at = scene.cursor();
        let mut spots = scene.score_spots().into_iter();
        seen.extend(spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot));
    }
    for (spot, _) in trip.scene().score_spots() {
        assert!(seen.contains(&spot), "{spot:?}: {seen:?}");
    }
    trip.press(Action::Close);
    assert!(!trip.scene().has_window());
}

/// Слова переведены, не вылезают за край и не ложатся друг на друга ни на одном языке: ни в своей песне, ни в песне звёзд.
#[test]
fn the_page_speaks_every_language() {
    for home in [Device::Keys, Device::Touch] {
        for code in LANGUAGES {
            let mut trip = starry_yard(&format!("score-{code}-{home:?}"), home, 7, None);
            trip.app.profile.language = code.into();
            trip.scene().lang = crate::tr::Lang::from_code(code);
            trip.scene().open_score();
            trip.live(0.1);
            for page in 0..2 {
                let (words, wrong) = read(&mut trip);
                let wrong: Vec<_> = wrong
                    .iter()
                    .filter(|line| home == Device::Touch || line.contains("за краем"))
                    .collect();
                assert!(wrong.is_empty(), "{code} {home:?} {page}: {wrong:?}");
                if home == Device::Touch {
                    let strange: Vec<_> = words.iter().filter(|words| is_russian(words)).collect();
                    assert!(code == "ru" || strange.is_empty(), "{code}: {strange:?}");
                }
                press(&mut trip, Spot::Turn(1));
            }
        }
    }
}
