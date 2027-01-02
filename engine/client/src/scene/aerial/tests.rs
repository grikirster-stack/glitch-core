//! Радисты глазами игрока: облачко над тем, кто говорит, плашка, буква E, туман и перевод.
use super::*;
use crate::{scene::Trip, screen::Device, tr::Lang, worlds, Action};
use mur_glitch_core::{
    aerial::{
        case_talks, Line, CALLS, CASE_TALKS, MURRA_TALKS, NAME_TALKS, SKITS, STAR_NOISE, STAR_TALKS,
    },
    canvas::Draw,
    catalog::balance::DUSK_START,
    terrain::Biome,
    world::{GameWorld, KnockStage},
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

/// Дом, где на стук уже ответили, и котик подошёл к этому радисту.
fn visit(name: &str, home: Device, code: &str, who: Voice) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.clock.time = 0.4;
    world.knock.stage = KnockStage::Done;
    world.step();
    let at = world.aerial.site.expect("радисты пришли").seat(who);
    world
        .hero
        .teleport(at.offset(if who == Voice::Tim { -14. } else { 16. }, -1.));
    trip.app.start_world(world, None);
    trip.live(0.5);
    trip
}

fn line(trip: &mut Trip) -> Option<Line> {
    trip.scene().world.aerial.line().map(|(line, _)| *line)
}

/// Облачка у антенны.
fn bubbles(scene: &Scene) -> Vec<Draw> {
    let mut sketch = Canvas::default();
    scene.draw_aerial_speech(&mut sketch, EVERYWHERE);
    sketch.list
}

#[test]
fn the_talk_starts_on_the_screen_and_the_key_goes_on() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("aerial-{home:?}"), home, "ru", Voice::Kir);
        let first = line(&mut trip).expect("знакомятся сами");
        assert_eq!(first.words, SKITS[0][0].words);
        assert!(trip.said("Тим и Кир тоже услышали стук"));
        let scene = trip.scene();
        let (plate, is_button) = scene.plate_words().unwrap();
        assert_eq!(plate, ["Тим и Кир. E - поговорить"]);
        assert!(is_button, "на телефоне плашка — кнопка");
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Aerial);
        // Облачко стоит над Киром, а антенну не закрывает.
        let site = scene.world.aerial.site.unwrap();
        let kir = site.seat(Voice::Kir);
        let [Draw::Rect(edge, _), ..] = bubbles(scene)[..] else {
            panic!("облачко есть");
        };
        assert!(edge.x < kir.x && kir.x < edge.right() && edge.bottom() < kir.y);
        assert!(edge.x >= site.root().x + 25., "{edge:?}");
        trip.live(0.2);
        trip.press(Action::Use);
        trip.live(0.1);
        assert_eq!(line(&mut trip).unwrap().words, SKITS[0][1].words);
    }
}

/// Кир говорит над доской улик, а не поверх неё: на ней как раз вешают снимок.
#[test]
fn the_bubble_hangs_above_the_board() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("aerial-board-{home:?}"), home, "ru", Voice::Kir);
        // Знакомство позади, и Кир открывает дело.
        while line(&mut trip).is_some_and(|line| line.words != CASE_TALKS[0][0].words) {
            trip.live(0.5);
            trip.press(Action::Use);
        }
        trip.live(1.5);
        trip.press(Action::Use);
        trip.live(0.5);
        assert_eq!(line(&mut trip).unwrap().words, CASE_TALKS[0][0].words);
        let scene = trip.scene();
        let (board, _) = scene.world.clue_board().expect("доска стоит");
        let bubble = bubbles(scene);
        let bottom = bubble.iter().map(|draw| draw.bounds().bottom());
        let bottom = bottom.fold(f32::NEG_INFINITY, f32::max);
        assert!(
            f64::from(bottom) <= board.y() - EASEL_TOP,
            "{bottom} и {board:?}"
        );
    }
}

/// Светится пост и ночью, но сквозь туман его не видно.
#[test]
fn lights_do_not_shine_through_the_fog() {
    let mut trip = visit("aerial-fog", Device::Keys, "ru", Voice::Tim);
    let lights = |scene: &Scene| {
        let mut shine = Canvas::default();
        scene.draw_aerial_lights(&mut shine, EVERYWHERE);
        shine.list.len()
    };
    let scene = trip.scene();
    assert!(lights(scene) > 0);
    scene.world.explored.fill(0);
    assert_eq!(lights(scene), 0);
    let mut sketch = Canvas::default();
    scene.world.hero.indoors = true;
    scene.draw_aerial(&mut sketch, EVERYWHERE);
    assert!(
        sketch.list.is_empty() && bubbles(scene).is_empty(),
        "из домика их не видно"
    );
}

/// Каждая реплика переведена, и ни в одном переводе не осталось русских букв.
#[test]
fn every_line_speaks_every_language() {
    let skits = SKITS.into_iter().chain(STAR_TALKS).chain(CALLS);
    let talks = case_talks().chain(MURRA_TALKS).chain(NAME_TALKS);
    let lines = skits.chain(talks).flatten();
    let words = lines.map(|line| line.words);
    for key in words.chain([NAMES, TIM_NAME, KIR_NAME]) {
        for code in LANGUAGES {
            let shown = Lang::from_code(code).text(key);
            let is_russian =
                |letter: char| ('а'..='я').contains(&letter.to_lowercase().next().unwrap());
            assert!(!shown.chars().any(is_russian), "{code}: {key}");
        }
    }
}

/// Кадры сценок для глаз человека: `MUR_FRAMES=папка cargo test aerial_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn aerial_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [
        (Device::Keys, "ru"),
        (Device::Touch, "ru"),
        (Device::Keys, "en"),
    ] {
        let mut trip = visit(
            &format!("aerial-frames-{home:?}-{code}"),
            home,
            code,
            Voice::Kir,
        );
        let save = |trip: &mut Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{code}-{home:?}-{name}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        for number in 1..=2 {
            save(&mut trip, &format!("0{number}-day"));
            trip.press(Action::Use);
            trip.live(1.0);
        }
        // Первая сценка кончилась. В первые сумерки Кир открывает дело, а во вторые слушают звёзды.
        trip.live(20.);
        let noise = SKITS[STAR_NOISE][0].words;
        for _ in 0..2 {
            let world = trip.scene().world_mut_for_tests();
            world.clock.day += 1;
            world.clock.time = DUSK_START + 0.01;
            while line(&mut trip).is_none() {
                trip.live(0.2);
            }
            if line(&mut trip).is_some_and(|line| line.words == noise) {
                break;
            }
            trip.live(30.);
        }
        trip.live(0.8);
        assert_eq!(line(&mut trip).unwrap().words, noise);
        save(&mut trip, "03-dusk");
        trip.press(Action::Use);
        trip.live(1.0);
        save(&mut trip, "04-dusk");
    }
}
