//! Письма, в которые вошли, на экране: маяк и ответ из-под снега, чай с тенью — и листок в конце.
use super::*;
use crate::{render, scene::Trip, screen::Device, worlds::flights, Action};
use std::path::{Path, PathBuf};

const EVERYWHERE: Rect = Rect::new(-1e6, -1e6, 2e6, 2e6);

/// Котик только что вошёл в это письмо.
fn open(name: &str, device: Device, lang: &str, letter: Chapter) -> Trip {
    let mut trip = Trip::new(name, device);
    trip.app.profile.language = lang.into();
    trip.app.profile.letters.home = 4242;
    trip.app.fly(letter, true);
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
        let mut trip = open(&format!("letter-blink-{device:?}"), device, "ru", Chapter::Blink);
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
        let mut trip = open(&format!("letter-frames-1-{tag}"), device, &lang, Chapter::Blink);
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

        let mut trip = open(&format!("letter-frames-2-{tag}"), device, &lang, Chapter::Tea);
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
