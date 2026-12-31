//! Мурра потягивается глазами игрока: деревья кланяются по порядку, земля приподнимается, колокольчики звенят, а на паузе
//! стоит и волна. С «Меньше глитча» земля лежит спокойно. Когда это случается, проверяет ядро: tests/stretch.rs.
use super::*;
use crate::{
    scene::{knock::tests::starry_yard, Trip},
    screen::Device,
    tr::Lang,
};
use mur_glitch_core::world::stretch::words;

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
/// Кадр экрана: столько он длится.
const TICK: f64 = 1. / 60.;

/// Двор, на дереве которого звенят трое друзей, и Мурра как раз начала потягиваться.
fn yard(name: &str) -> Trip {
    let mut trip = starry_yard(name, Device::Keys, 3, None);
    trip.scene().cues.clear();
    trip.scene().world.murra.stretch = Some(0.);
    trip
}

/// Прошло столько секунд её часов.
fn pass(trip: &mut Trip, seconds: f64) {
    let scene = trip.scene();
    for _ in 0..(seconds / TICK).round() as usize {
        let age = scene.world.murra.stretch.unwrap();
        scene.world.murra.stretch = Some(age + TICK);
        scene.step_effects(TICK);
    }
}

/// Дерево, до которого волна добежала, поклонилось и роняет лепестки, а то, что дальше, ещё стоит.
#[test]
fn trees_bow_one_after_another() {
    let mut trip = yard("stretch-trees");
    pass(&mut trip, 0.1);
    let wave = trip.scene().wave.expect("волна бежит");
    let frame = trip.scene().frame();
    let (left, right) = (f64::from(frame.x) + 40., f64::from(frame.right()) - 40.);
    assert_eq!(
        (wave.bow(left), wave.bow(right)),
        (0., 0.),
        "ещё не добежала"
    );
    pass(&mut trip, 0.6);
    let wave = trip.scene().wave.unwrap();
    assert!(wave.bow(left) > 2. && wave.bow(right) == 0.);
    pass(&mut trip, 2.2);
    let wave = trip.scene().wave.unwrap();
    assert!(wave.bow(left) == 0. && wave.bow(right) > 2.);
    // Весь кадр она пробегает вместе с бугорком и пропадает.
    pass(&mut trip, 1.9);
    let wave = trip.scene().wave.unwrap();
    let columns = (0..frame.w as i32).map(|x| f64::from(frame.x) + f64::from(x));
    assert!(columns.into_iter().all(|x| wave.lift(x) == 0));
    trip.scene().world.murra.stretch = None;
    trip.scene().step_effects(TICK);
    assert!(trip.scene().wave.is_none());
}

/// Волна звенит звонком двора и каждым колокольчиком на дереве, по одному разу.
#[test]
fn the_wave_rings_every_bell_once() {
    let mut trip = yard("stretch-bells");
    pass(&mut trip, 4.8);
    let scene = trip.scene();
    let dings = scene
        .cues
        .iter()
        .filter(|cue| cue.sound == Sound::KnockDing);
    let seen = |x: f64| scene.frame().contains(x as f32, scene.frame().y + 1.);
    let bells = scene.world.star_bells();
    assert!(bells.len() == 3 && bells.iter().all(|bell| seen(bell.at.x())));
    assert_eq!(dings.count(), 1 + bells.len());
}

/// На паузе часы мира стоят, и волна вместе с ними.
#[test]
fn the_wave_stands_on_pause() {
    let mut trip = yard("stretch-pause");
    pass(&mut trip, 0.8);
    let scene = trip.scene();
    let front = scene.wave.unwrap().front();
    (0..30).for_each(|_| scene.step_effects(TICK));
    assert_eq!(scene.wave.unwrap().front(), front);
}

/// Готовый кадр выгибается только над волной, и только у того, кто не просил «Меньше глитча».
#[test]
fn the_ground_rises_over_the_wave() {
    let mut trip = yard("stretch-ground");
    pass(&mut trip, 1.4);
    let scene = trip.scene();
    let (wide, tall) = scene.field();
    // В каждой точке — номер её ряда.
    let rows = |scene: &Scene| {
        let mut dots: Vec<u32> = (0..wide * tall).map(|i| (i / wide) as u32).collect();
        scene.swell(&mut render::Canvas::new(&mut dots, (wide, tall)));
        dots
    };
    let dots = rows(scene);
    let lift = |i: i32| dots[i as usize] as i32 - i / wide;
    let row = |y: i32| (0..wide).map(move |x| y * wide + x);
    let middle: Vec<i32> = row(tall / 2).map(lift).collect();
    let most = *middle.iter().max().unwrap();
    assert_eq!(most, HILL.1 as i32, "бугорок");
    assert!(middle.iter().all(|&lift| lift >= 0));
    assert!(middle.windows(2).all(|pair| (pair[0] - pair[1]).abs() <= 1));
    let flat = middle.iter().filter(|&&lift| lift == 0).count() as i32;
    assert!(flat > wide / 2, "остальное лежит, как лежало");
    assert!(
        row(tall - 1).map(lift).all(|lift| lift == 0),
        "дыр внизу нет"
    );

    scene.less_glitch = true;
    let calm = rows(scene);
    assert!(calm
        .iter()
        .enumerate()
        .all(|(i, &row)| row as usize == i / wide as usize));
}

#[test]
fn every_word_is_translated() {
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for key in words() {
            let shown = lang.text(key);
            let is_russian = shown.chars().any(|letter| ('а'..='я').contains(&letter));
            assert_eq!(is_russian, code == "ru", "{code}: {key}");
        }
    }
}
