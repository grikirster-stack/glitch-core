//! Письма, в которые вошли, на экране: маяк и ответ из-под снега, чай с тенью — и листок в конце.
use super::*;
use crate::{scene::Trip, screen::Device, worlds::flights, Action};
use std::path::{Path, PathBuf};

const EVERYWHERE: Rect = Rect::new(-1e6, -1e6, 2e6, 2e6);

/// Котик только что вошёл в это письмо.
fn open(name: &str, device: Device, lang: &str, letter: Chapter) -> Trip {
    let mut trip = Trip::new(name, device);
    trip.app.profile.language = lang.into();
    trip.app.profile.letters.home = 4242;
    trip.app.fly(letter, false);
    trip.live(0.2);
    trip
}

/// Подержать E столько секунд и отпустить.
fn hold(trip: &mut Trip, seconds: f64) {
    trip.app.key(Action::Use, true);
    trip.live(seconds);
    trip.app.key(Action::Use, false);
    trip.live(0.3);
}

fn count(draw: impl Fn(&mut Canvas)) -> usize {
    let mut canvas = Canvas::default();
    draw(&mut canvas);
    canvas.list.len()
}

fn layers(trip: &mut Trip) -> [usize; 3] {
    let scene = trip.scene();
    [Layer::Front, Layer::Hand, Layer::Lights]
        .map(|layer| count(|sketch| scene.draw_letter_layer(sketch, layer)))
}

/// Три нажатия — маяк вырос, четвёртое — лампа горит.
fn raise(trip: &mut Trip) {
    trip.come(Station::Tower);
    for _ in 0..4 {
        hold(trip, 0.1);
        trip.live(0.5);
    }
    assert!(trip.has(Station::Lantern));
}

/// Пока держат E, маяк светит вовсю, а над верёвкой видно, какие вспышки уже были. Кадр приподнят: фонарь помещается и на
/// телефоне.
#[test]
fn the_lighthouse_shines_while_the_key_is_held() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = open(
            &format!("letter-blink-{device:?}"),
            device,
            "ru",
            Chapter::Blink,
        );
        let dark = layers(&mut trip)[2];
        raise(&mut trip);
        let lit = layers(&mut trip)[2];
        assert!(lit > dark, "{device:?}: лампа горит");
        trip.app.key(Action::Use, true);
        trip.live(0.2);
        assert!(layers(&mut trip)[2] > lit, "{device:?}: и мигает");
        trip.app.key(Action::Use, false);
        trip.live(0.5);
        let scene = trip.scene();
        let tower = scene.world.mission.as_ref().unwrap().place(Station::Tower);
        let (_, top) = scene.onto((0, (tower.unwrap().y() - TALL + 30.) as i32));
        assert!(top >= 0, "{device:?}: фонарь видно, {top}");
        let (_, feet) = scene.onto((0, scene.world.hero.position.y() as i32));
        assert!(feet < scene.shape.size.1 - 40, "{device:?}: и котика тоже");
    }
}

/// Чашка в лапе — поверх котика, а слова тени висят над ней и отвечают тем же.
#[test]
fn the_shade_answers_from_her_own_bubble() {
    let mut trip = open("letter-tea", Device::Keys, "ru", Chapter::Tea);
    let mission = trip.scene().world.mission.as_mut().unwrap();
    mission.found = vec![Station::Herbs, Station::Kettle];
    trip.live(7.);
    trip.come(Station::Sip);
    assert_eq!(layers(&mut trip)[1], 0);
    hold(&mut trip, 0.1);
    assert!(layers(&mut trip)[1] > 0, "пьёт");
    let mission = trip.scene().world.mission.as_mut().unwrap();
    mission.found.extend([Station::Sip, Station::Mirror]);
    trip.live(1.);
    trip.come(Station::Riddle);
    hold(&mut trip, 0.1);
    let scene = trip.scene();
    let asked = scene.letter_bubble(EVERYWHERE).expect("котик спросил").0;
    assert!(asked.distance_to(scene.world.hero.position) < 1.);
    trip.live(3.);
    let scene = trip.scene();
    let answered = scene.letter_bubble(EVERYWHERE).expect("тень отвечает").0;
    assert!(answered.distance_to(scene.world.hero.position) > 20.);
    assert!(count(|sketch| scene.draw_letter_speech(sketch, EVERYWHERE)) > 0);
}

/// Письмо прожито: в профиле, в альбоме и на листке — его последние слова. Оттуда можно войти ещё раз, а снимок один.
#[test]
fn the_last_sheet_says_what_the_letter_said() {
    let mut trip = open("letter-end", Device::Keys, "ru", Chapter::Blink);
    for round in 0..2 {
        let mission = trip.scene().world.mission.as_mut().unwrap();
        mission.stage = 2;
        mission.found = vec![Station::Glint, Station::Crust];
        trip.live(8.);
        let scene = trip.scene();
        assert!(scene.has_finale(), "{round}");
        let words = scene.finale_words();
        let tales = scene.letter_tales();
        assert_eq!(words[0], "Письмо из Снега");
        assert_eq!(words[1], tales.letter_part(0, 2));
        assert_eq!(words[2], tales.letter_sign(0));
        assert!(trip.app.profile.has_passed(Chapter::Blink));
        assert!(!flights::path(&trip.app.worlds, Chapter::Blink).exists());
        assert_eq!(trip.scene().album.borrow().count(), 1);
        trip.live(1.5);
        assert_eq!(trip.scene().world.mission.as_ref().unwrap().stage, 3);
        trip.app.grant(Some(crate::Wish::Fly(Chapter::Blink)));
        trip.live(0.1);
        assert_eq!(trip.scene().world.mission.as_ref().unwrap().stage, 0);
    }
}

/// Прожить письмо до конца одним махом: что в нём делают, проверяет ядро.
fn finish(trip: &mut Trip, letter: Chapter) {
    let mission = trip.scene().world.mission.as_mut().unwrap();
    assert_eq!(mission.chapter, letter);
    let spots = letter.book().spots.iter();
    mission.found = spots.map(|spot| spot.station).collect();
    trip.live(3.);
    assert!(trip.scene().has_finale(), "{letter:?}");
}

/// Из меню в письмо ведут три его картинки, а со страницы журнала, где они и так перед глазами, — сразу.
#[test]
fn the_pictures_come_first_from_the_menu() {
    let mut trip = Trip::new("letter-pictures", Device::Keys);
    trip.app.fly(Chapter::Heart, true);
    assert!(trip.scene().has_opening());
    trip.live(3.);
    assert_eq!(trip.scene().world.clock.seconds, 0., "письмо ждёт");
    trip.press(Action::Enter);
    assert!(!trip.scene().has_opening());
    trip.live(4.);
    assert!(trip.scene().heading_told().is_some(), "видно, чьё оно");
}

/// Всё в письме — на языке игрока: карточка, метки, рассказчик и облачка, и на компьютере, и на телефоне.
#[test]
fn every_letter_speaks_the_language_of_the_player() {
    let russian = |line: &str| {
        let mut letters = line.chars();
        letters.any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let shown = |trip: &mut Trip| {
        let (wide, tall) = trip.app.frame.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        crate::text::shown(|| trip.app.render(&mut pixels))
    };
    let codes = ["en", "es", "pt", "id", "tr"].into_iter();
    let screens = codes.flat_map(|code| [Device::Keys, Device::Touch].map(|home| (code, home)));
    for (code, device) in screens {
        let mut trip = Trip::new(&format!("letter-words-{code}-{device:?}"), device);
        trip.app.profile.language = code.into();
        for letter in Chapter::LETTERS {
            trip.app.fly(letter, false);
            trip.live(0.3);
            let book = letter.book();
            let mut words = vec![book.title, book.brief, book.teaches, book.outro];
            for spot in book.spots {
                words.extend([spot.label, spot.text, spot.station.after()]);
            }
            for episode in book.episodes {
                words.extend([episode.title, episode.line]);
            }
            for line in words {
                let told = trip.scene().tell(line);
                assert!(!russian(&told), "{code} {letter:?}: {told}");
            }
            let mut done = Vec::new();
            for (stage, episode) in book.episodes.iter().enumerate() {
                for task in episode.tasks {
                    trip.skip_to(stage, &done);
                    trip.come(task[0]);
                    trip.live(0.3);
                    let lines = shown(&mut trip);
                    let left: Vec<_> = lines.iter().filter(|line| russian(line)).collect();
                    assert!(left.is_empty(), "{code} {letter:?} {task:?}: {left:?}");
                    done.push(task[0]);
                }
            }
        }
    }
}

/// Промахнулся мимо метки или задел не ту клавишу — сцена остаётся сценой, рюкзак и журнал её не закроют. Паузу открыть можно.
#[test]
fn no_window_opens_over_the_stage() {
    let mut trip = open("letter-keys", Device::Keys, "ru", Chapter::Brood);
    trip.live(1.);
    for action in [
        Action::Use,
        Action::Bag,
        Action::Journal,
        Action::Schemes,
        Action::Skills,
        Action::Gift,
        Action::Chat,
        Action::Place,
        Action::Pulse,
    ] {
        trip.press(action);
        trip.live(0.1);
        assert!(!trip.scene().has_window(), "{action:?}");
    }
    trip.push(crate::Button::Y);
    assert!(!trip.scene().has_window(), "и с геймпада");
    trip.press(Action::Close);
    assert!(trip.scene().is_paused());
    trip.press(Action::Close);
    assert!(!trip.scene().is_paused());
}

/// Последнее из семи писем кончается тремя картинками обо всех семерых, а с них — домой. Второй раз их не покажут.
#[test]
fn the_seventh_letter_ends_with_all_seven() {
    let mut trip = Trip::new("letter-seven", Device::Keys);
    for (number, letter) in Chapter::LETTERS.into_iter().enumerate() {
        trip.app.fly(letter, false);
        finish(&mut trip, letter);
        trip.press(Action::Enter);
        trip.live(0.2);
        let is_last = number + 1 == Chapter::LETTERS.len();
        assert_eq!(trip.app.scene.is_some(), is_last, "{letter:?}");
    }
    assert!(trip.scene().has_opening());
    let saved = crate::worlds::profile(&trip.app.worlds, None);
    assert!(saved.met_seven, "и на диске");
    trip.live(1.);
    trip.press(Action::Enter);
    trip.live(0.2);
    assert!(trip.app.scene.is_none(), "а с картинок — домой");
    trip.app.fly(Chapter::Flank, false);
    finish(&mut trip, Chapter::Flank);
    trip.press(Action::Enter);
    trip.live(0.2);
    assert!(trip.app.scene.is_none());
}

// ------------------------------------------------------------------ ДЛЯ ГЛАЗ

fn keep_frame(folder: &Path, name: &str, trip: &mut Trip) {
    let scene = trip.scene();
    let (wide, tall) = scene.shape.size;
    let dots = scene.shot();
    let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
    let file = format!("{name}-{wide}x{tall}.bgra");
    std::fs::write(folder.join(file), bytes).unwrap();
}

/// Кадры каждого письма: `MUR_FRAMES=папка cargo test frames_of_letters -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_letters() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    let lang = std::env::var("MUR_LANG").unwrap_or("ru".into());
    std::fs::create_dir_all(&folder).unwrap();
    for device in [Device::Keys, Device::Touch] {
        let tag = format!("{device:?}").to_lowercase();
        let keep = |trip: &mut Trip, name: &str| {
            keep_frame(&folder, &format!("{name}-{tag}"), trip);
        };
        let mut trip = open(
            &format!("letter-frames-1-{tag}"),
            device,
            &lang,
            Chapter::Blink,
        );
        trip.live(2.5);
        keep(&mut trip, "blink-1-заглавие");
        trip.live(7.);
        trip.come(Station::Tower);
        for part in 0..3 {
            hold(&mut trip, 0.05);
            keep(&mut trip, &format!("blink-2-часть-{part}"));
            trip.live(0.5);
        }
        hold(&mut trip, 0.1);
        trip.live(1.);
        keep(&mut trip, "blink-3-лампа");
        hold(&mut trip, 0.1);
        trip.app.key(Action::Use, true);
        trip.live(0.3);
        keep(&mut trip, "blink-4-вспышка");
        trip.app.key(Action::Use, false);
        trip.live(3.);
        for held in [0.1, 0.1, 0.8] {
            hold(&mut trip, held);
        }
        trip.live(1.);
        keep(&mut trip, "blink-5-тишина");
        trip.come(Station::Glint);
        let scene = trip.scene();
        let at = scene.world.hero.position;
        scene.world.hero.teleport(at.offset(70., 0.));
        for frame in 0..6 {
            trip.live(0.7);
            keep(&mut trip, &format!("blink-6-ответ-{frame}"));
        }
        let mission = trip.scene().world.mission.as_mut().unwrap();
        mission.found.extend([Station::Glint, Station::Crust]);
        let (x, y) = mur_glitch_core::body::cell_of(mission.place(Station::Crust).unwrap());
        for row in y - 2..=y {
            for x in x - 1..=x + 1 {
                trip.scene().world.set_tile(x, row, 0);
            }
        }
        for frame in 0..4 {
            trip.live(0.6);
            keep(&mut trip, &format!("blink-7-свет-{frame}"));
        }
        trip.live(6.);
        keep(&mut trip, "blink-8-листок");

        let mut trip = open(
            &format!("letter-frames-2-{tag}"),
            device,
            &lang,
            Chapter::Tea,
        );
        trip.live(2.5);
        keep(&mut trip, "tea-1-заглавие");
        trip.live(7.);
        keep(&mut trip, "tea-2-травы");
        for station in [Station::Herbs, Station::Kettle] {
            let mission = trip.scene().world.mission.as_mut().unwrap();
            mission.found.push(station);
        }
        trip.live(2.);
        keep(&mut trip, "tea-3-гостья-идёт");
        trip.live(5.);
        trip.come(Station::Sip);
        keep(&mut trip, "tea-4-за-столом");
        hold(&mut trip, 0.1);
        keep(&mut trip, "tea-5-котик-пьёт");
        trip.live(0.7);
        keep(&mut trip, "tea-6-и-она");
        let mission = trip.scene().world.mission.as_mut().unwrap();
        mission.found.push(Station::Sip);
        trip.live(0.5);
        trip.app.key(Action::Left, true);
        trip.live(0.6);
        trip.app.key(Action::Jump, true);
        trip.live(0.25);
        trip.app.key(Action::Jump, false);
        trip.app.key(Action::Left, false);
        trip.live(0.5);
        keep(&mut trip, "tea-7-прыг");
        let mission = trip.scene().world.mission.as_mut().unwrap();
        mission.found.push(Station::Mirror);
        trip.live(1.5);
        trip.come(Station::Riddle);
        trip.live(1.);
        hold(&mut trip, 0.1);
        trip.live(0.6);
        keep(&mut trip, "tea-8-вопрос");
        trip.live(2.8);
        keep(&mut trip, "tea-9-ответ");
        for _ in 0..2 {
            trip.live(4.);
            hold(&mut trip, 0.1);
        }
        trip.live(12.);
        keep(&mut trip, "tea-91-листок");
    }
}

/// Сделать вид, что эти дела уже сделаны: кадру важно, что на сцене, а не как до этого дошли.
fn skip(trip: &mut Trip, done: &[Station]) {
    let mission = trip.scene().world.mission.as_mut().unwrap();
    mission.found.extend(done);
    trip.live(0.6);
}

/// Кадры остальных пяти писем.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_other_letters() {
    use Station::*;
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    let lang = std::env::var("MUR_LANG").unwrap_or("ru".into());
    let only = std::env::var("MUR_ONLY").unwrap_or_default();
    std::fs::create_dir_all(&folder).unwrap();
    for device in [Device::Keys, Device::Touch] {
        let tag = format!("{device:?}").to_lowercase();
        let keep = |trip: &mut Trip, name: &str| {
            keep_frame(&folder, &format!("{name}-{tag}"), trip);
        };
        let start = |letter: Chapter| {
            let name = format!("letter-frames-{letter:?}-{tag}");
            let mut trip = open(&name, device, &lang, letter);
            trip.app.fly(letter, true);
            trip.live(5.);
            keep(&mut trip, &format!("{letter:?}-0-картинки").to_lowercase());
            trip.scene().close_opening();
            trip.live(4.);
            keep(&mut trip, &format!("{letter:?}-0-заглавие").to_lowercase());
            trip.live(7.);
            trip
        };
        if only.is_empty() || only == "street" {
            let mut trip = start(Chapter::Street);
            trip.come(HouseOne);
            for shape in 0..4 {
                trip.live(1.2);
                keep(&mut trip, &format!("street-1-выбор-{shape}"));
            }
            for hit in 0..3 {
                hold(&mut trip, 0.1);
                trip.live(0.2);
                keep(&mut trip, &format!("street-2-удар-{hit}"));
            }
            trip.live(2.5);
            for (place, station) in [HouseTwo, HouseThree].into_iter().enumerate() {
                trip.come(station);
                trip.live(1.3);
                for _ in 0..3 {
                    hold(&mut trip, 0.1);
                    trip.live(0.3);
                }
                trip.live(1.5);
                keep(&mut trip, &format!("street-3-дом-{place}"));
            }
            trip.live(4.);
            trip.come(Plate);
            hold(&mut trip, 0.1);
            trip.live(2.);
            keep(&mut trip, "street-4-табличка");
            trip.live(9.);
            keep(&mut trip, "street-5-листок");
        }
        if only.is_empty() || only == "peak" {
            let mut trip = start(Chapter::Peak);
            keep(&mut trip, "peak-1-снизу");
            let at = trip
                .scene()
                .world
                .mission
                .as_ref()
                .unwrap()
                .place(Gust)
                .unwrap();
            trip.scene().world.hero.teleport(at.offset(-80., 90.));
            trip.live(0.7);
            keep(&mut trip, "peak-2-ветер");
            for (place, station) in [Gust, Cloud].into_iter().enumerate() {
                let at = trip
                    .scene()
                    .world
                    .mission
                    .as_ref()
                    .unwrap()
                    .place(station)
                    .unwrap();
                trip.scene().world.hero.teleport(at);
                trip.live(1.5);
                keep(&mut trip, &format!("peak-3-пещерка-{place}"));
            }
            let at = trip
                .scene()
                .world
                .mission
                .as_ref()
                .unwrap()
                .place(Crest)
                .unwrap();
            trip.scene().world.hero.teleport(at);
            trip.live(3.);
            keep(&mut trip, "peak-4-вершина");
            hold(&mut trip, 0.1);
            trip.live(0.3);
            keep(&mut trip, "peak-5-расходятся");
            trip.live(2.);
            keep(&mut trip, "peak-6-мурра");
            trip.live(3.);
            keep(&mut trip, "peak-7-дышит");
            trip.live(10.);
            keep(&mut trip, "peak-8-тихо");
        }
        if only.is_empty() || only == "heart" {
            let mut trip = start(Chapter::Heart);
            keep(&mut trip, "heart-1-сверху");
            trip.come(Descend);
            trip.live(1.);
            trip.come(Shell);
            let at = trip.scene().world.hero.position;
            trip.scene().world.hero.teleport(at.offset(-44., 0.));
            trip.live(1.);
            hold(&mut trip, 0.1);
            keep(&mut trip, "heart-2-звенит");
            for _ in 0..2 {
                trip.live(0.4);
                hold(&mut trip, 0.1);
            }
            trip.live(1.);
            trip.app.key(Action::Use, true);
            trip.live(1.6);
            keep(&mut trip, "heart-3-ухо");
            trip.live(2.);
            trip.app.key(Action::Use, false);
            trip.live(1.);
            hold(&mut trip, 0.1);
            trip.live(0.6);
            keep(&mut trip, "heart-4-ты-кто");
            trip.live(1.6);
            keep(&mut trip, "heart-5-эхо");
            trip.live(4.);
            keep(&mut trip, "heart-6-подплыл");
        }
        if only.is_empty() || only == "brood" {
            let mut trip = start(Chapter::Brood);
            keep(&mut trip, "brood-1-прятки");
            for (place, aside) in [-7_i32, -14, -21, 8, 15, 22].into_iter().enumerate() {
                let camp = trip.scene().world.land.camp;
                let at = mur_glitch_core::body::center((camp.x + aside, camp.y));
                let here = trip.scene().world.hero.position;
                // Бежит сам: хвостику нужен след.
                let way = if at.x() > here.x() {
                    Action::Right
                } else {
                    Action::Left
                };
                trip.app.key(way, true);
                let mut left = 400;
                while (trip.scene().world.hero.position.x() - at.x()).abs() > 8. && left > 0 {
                    trip.live(1. / 30.);
                    left -= 1;
                }
                trip.app.key(way, false);
                if place == 3 {
                    keep(&mut trip, "brood-2-хвостик");
                }
            }
            trip.live(1.5);
            keep(&mut trip, "brood-3-семеро");
            hold(&mut trip, 0.1);
            for moment in 0..3 {
                trip.live(0.9);
                keep(&mut trip, &format!("brood-4-зевают-{moment}"));
            }
            trip.live(4.);
            trip.come(Nest);
            trip.live(5.);
            keep(&mut trip, "brood-5-лежанка");
            trip.app.key(Action::Use, true);
            trip.live(1.7);
            keep(&mut trip, "brood-6-мурлычет");
            trip.live(2.);
            trip.app.key(Action::Use, false);
            trip.live(1.);
            keep(&mut trip, "brood-7-тает");
            trip.live(2.5);
            keep(&mut trip, "brood-8-спят");
        }
        if only.is_empty() || only == "flank" {
            let mut trip = start(Chapter::Flank);
            keep(&mut trip, "flank-1-кости");
            trip.come(Pit);
            let camp = trip.scene().world.land.camp;
            for row in 0..9 {
                for x in 8..=10 {
                    trip.scene().world.set_tile(camp.x + x, camp.y + 1 + row, 0);
                }
                if row == 5 {
                    trip.live(0.5);
                    keep(&mut trip, "flank-2-копает");
                }
            }
            trip.live(2.5);
            keep(&mut trip, "flank-3-мех");
            trip.app.key(Action::Use, true);
            trip.live(1.5);
            keep(&mut trip, "flank-4-гладит");
            trip.live(2.);
            trip.app.key(Action::Use, false);
            trip.live(1.2);
            keep(&mut trip, "flank-5-несёт");
            trip.app.key(Action::Right, true);
            trip.live(0.8);
            trip.app.key(Action::Right, false);
            for moment in 0..3 {
                trip.live(1.3);
                keep(&mut trip, &format!("flank-6-уши-{moment}"));
            }
            trip.live(1.5);
            keep(&mut trip, "flank-7-смотрит");
        }
        skip(&mut start(Chapter::Blink), &[Tower]);
    }
}
