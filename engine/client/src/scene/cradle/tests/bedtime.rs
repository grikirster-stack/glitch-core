//! Сказка на ночь глазами игрока: огоньки над поляной, облачко каждой звезды, плашка и спящий котёнок.
use super::{evening::village, *};
use crate::scene::{now::crosses, pages::tests::poke};
use mur_glitch_core::{afar::tales::TALES, cradle::bedtime as words};

/// Вечер на поляне, котик рядом с котёнком, а дач построено столько.
pub(super) fn evening(name: &str, device: Device, homes: usize) -> Trip {
    let mut trip = Trip::new(name, device);
    let player = worlds::player(&trip.app.profile, device);
    trip.app.start_world(village(player, homes), None);
    stand_by(&mut trip, Host::Flower);
    trip.live(0.6);
    trip.press(Action::Use);
    trip.live(12.);
    stand_by(&mut trip, Host::Kitten);
    trip.live(40.);
    trip
}

pub(super) fn stand_by(trip: &mut Trip, who: Host) {
    let world = &mut trip.scene().world;
    let at = world.host_place(who);
    world.hero.teleport(at.offset(-6., -11.));
}

fn plate(trip: &mut Trip) -> Vec<String> {
    trip.scene().plate_words().expect("котёнок под рукой").0
}

fn lights(scene: &Scene) -> usize {
    let mut shine = Canvas::default();
    scene.world.draw_tale_lights(&mut shine, scene.less_glitch);
    shine.list.len()
}

#[test]
fn stars_tell_the_tale_above_the_glade() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = evening(&format!("bedtime-{device:?}"), device, 1);
        assert_eq!(plate(&mut trip), ["E - попросить сказку"]);
        assert_eq!(lights(trip.scene()), 0);
        trip.press(Action::Use);
        trip.live(0.6);
        assert!(trip.said("Сказка на ночь: «Куда укатился красный клубок?»"));
        assert_eq!(plate(&mut trip), ["E - дальше"]);
        // Листают и пальцем, по самому облачку.
        poke(&mut trip);
        trip.live(2.);
        let scene = trip.scene();
        let (star, _, speech) = scene.world.tale_speech().expect("первая звезда");
        assert_eq!((star, speech.text.as_str()), (0, TALES[0].lines[0]));
        assert!(lights(scene) > 0 && scene.world.tale_teller().is_some());

        // Слова висят под травой: ни звёзд, ни плашек они не закрывают.
        let (at, bubble, room) = scene.tale_bubble(scene.frame()).unwrap();
        let paper = bubble.place(at, room);
        let (x, y) = scene.onto((paper.x as i32, paper.y as i32));
        let area = [x, y, paper.w as i32, paper.h as i32];
        assert!(x >= 0 && x + area[2] <= scene.shape.size.0 && y > scene.shape.size.1 / 2);
        let covered = scene
            .panels()
            .into_iter()
            .filter(|&panel| crosses(area, panel));
        assert_eq!(covered.count(), 0, "{area:?}: {:?}", scene.panels());
        // Слева от слов — сцена, которую потом сыграют в театре: плашка от неё шире.
        let plain = scene.bubble(&speech, 34, 0).place(at, room);
        assert!(paper.w > plain.w + 60., "{paper:?} {plain:?}");
        let mut sketch = Canvas::default();
        scene.draw_tale_speech(&mut sketch, scene.frame());
        assert!(!sketch.list.is_empty());
        trip.press(Action::Use);
        trip.live(0.5);
        assert!(words::GOES_ON.iter().any(|line| {
            let speech = trip.scene().world.cradle.as_ref().unwrap().speech();
            speech.is_some_and(|(_, speech)| speech.text == *line)
        }));
        trip.live(12.);
        assert_eq!(lights(trip.scene()), 0);
        assert_eq!(plate(&mut trip), ["E - поговорить"]);
    }
}

/// Любая строчка на любом языке помещается под травой вместе со сценой: ни плашки, ни быстрого ряда она не закрывает.
#[test]
fn every_line_and_its_scene_fit_under_the_grass() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = evening(&format!("bedtime-lines-{device:?}"), device, 1);
        trip.press(Action::Use);
        trip.live(3.);
        let scene = trip.scene();
        let (at, room) = (scene.world.tale_foot(), scene.frame());
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            scene.lang = Lang::from_code(code);
            for text in TALES.iter().flat_map(|tale| tale.lines) {
                let speech = Speech {
                    text: text.into(),
                    age: 2.,
                    left: 6.,
                };
                let paper = scene.star_bubble(&speech).place(at, room);
                let (x, y) = scene.onto((paper.x as i32, paper.y as i32));
                let area = [x, y, paper.w as i32, paper.h as i32];
                let covered = scene
                    .panels()
                    .into_iter()
                    .find(|&panel| crosses(area, panel));
                assert_eq!(covered, None, "{device:?} {code}: {text} {area:?}");
                let mut sketch = Canvas::default();
                sketch.move_to(at);
                scene.star_bubble(&speech).draw(&mut sketch, at, room);
                let out = sketch.list.iter().map(Draw::bounds).filter(|part| {
                    // Хвостик показывает вверх, на звёзды.
                    let is_tail = part.w <= 3. && part.bottom() <= paper.y + 2.;
                    !is_tail && !paper.grow(1.6).encloses(*part)
                });
                assert_eq!(out.collect::<Vec<_>>(), [], "{code}: {text}");
            }
        }
    }
}

#[test]
fn a_bedtime_tale_is_read_aloud_line_by_line() {
    let mut trip = evening("bedtime-aloud", Device::Keys, 2);
    trip.read_aloud();
    trip.listen();
    trip.press(Action::Use);
    trip.live(32.);
    let heard: Vec<String> = trip
        .listen()
        .into_iter()
        .map(|speech| speech.text)
        .collect();
    for line in &TALES[0].lines[..2] {
        let start: String = line.chars().take(14).collect();
        let times = heard.iter().filter(|said| said.contains(&start)).count();
        assert_eq!(times, 1, "{start}: {heard:?}");
    }
}

#[test]
fn the_bedtime_speaks_every_language() {
    let plain = [
        words::WAKES,
        "E - попросить сказку",
        "Попроси у котёнка сказку",
        "Вечером звёзды рассказывают: у каждой своя строчка",
    ];
    let lines = words::LISTENS
        .iter()
        .chain(&words::GOES_ON)
        .chain(&words::SLEEPS);
    let mut lines: Vec<String> = lines.chain(&plain).map(|line| line.to_string()).collect();
    for tale in &TALES {
        lines.push(format!("Сказка на ночь: «{}»", tale.title));
        lines.extend(tale.lines.map(String::from));
    }
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in &lines {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).shown(line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test bedtime_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn bedtime_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (device, homes) in [(Device::Keys, 7), (Device::Touch, 3)] {
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}-{device:?}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = evening(&format!("bedtime-frames-{device:?}"), device, homes);
        save("0-ask", &mut trip);
        trip.press(Action::Use);
        trip.live(1.);
        save("1-listens", &mut trip);
        trip.live(5.5);
        for star in 0..homes {
            trip.live(1.8);
            save(&format!("2-star{star}"), &mut trip);
            trip.press(Action::Use);
        }
        trip.live(1.5);
        save("3-whole", &mut trip);
        trip.live(5.5);
        save("4-sleeps", &mut trip);
        trip.live(7.);
        save("5-snores", &mut trip);
    }
}
