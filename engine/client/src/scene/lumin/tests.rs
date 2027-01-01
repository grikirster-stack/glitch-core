//! Луминара глазами игрока: что написано на плашке и в облачке, куда жмёт палец и что видно на экране.
use crate::{scene::Trip, screen::Device, worlds, Action};
use mur_glitch_core::{
    afar::Name,
    catalog::balance::DUSK_START,
    echo::{
        lumin::VOICES,
        song::{Shape, SCALE},
    },
    inventory::Stack,
    math::Vec2,
    terrain::Biome,
    world::{GameWorld, KnockStage},
};

/// Куда показывают от ладони: на саму лапу и на хор над ней.
const PALM: (f64, f64) = (0., -30.);
const CHOIR: (f64, f64) = (0., -88.);

/// Сумерки, имена есть у всех семи голосов, и котик стоит на берегу.
fn by_the_choir(name: &str, device: Device) -> Trip {
    let mut trip = Trip::new(name, device);
    let player = worlds::player(&trip.app.profile, device);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    (world.clock.day, world.clock.time) = (5, DUSK_START + 0.004);
    world.knock.stage = KnockStage::Done;
    world.bag.slots.fill(Stack::EMPTY);
    let song = &mut world.echo.song;
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(VOICES).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    trip.app.start_world(world, None);
    trip.live(0.1);
    come(&mut trip, 40.);
    trip.live(3.);
    trip
}

fn come(trip: &mut Trip, away: f64) {
    let world = &mut trip.scene().world;
    let shore = world.echo.shore.expect("у лагеря есть озеро");
    let away = if shore.is_right() { away } else { -away };
    let ground = f64::from(shore.palm.y * 16) - 11.;
    let at = Vec2::new(shore.at().x() + away, ground);
    world.hero.teleport(at);
    trip.live(1.5);
}

fn paw(trip: &mut Trip, (x, y): (f64, f64)) -> Vec2 {
    trip.scene().world.echo.shore.unwrap().at().offset(x, y)
}

/// Навести мышь на точку мира.
fn hover(trip: &mut Trip, at: Vec2) {
    let (left, top) = trip.scene().corner();
    trip.app.hover(at.x() as i32 - left, at.y() as i32 - top);
    trip.live(0.05);
}

/// Дождаться, когда этот голос выйдет вперёд.
fn wait_for(trip: &mut Trip, step: u8) {
    for _ in 0..600 {
        trip.live(1. / 60.);
        let circle = trip.scene().world.circle();
        if circle.and_then(|circle| circle.front()) == Some(step) {
            return trip.live(0.15);
        }
    }
    panic!("голос {step} не вышел вперёд");
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test lumin_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn lumin_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let words = [[4, 6, 0], [5, 2, 6], [0, 1, 3], [3, 3, 5]];
    for (device, steps) in [Device::Keys, Device::Touch, Device::Keys, Device::Keys]
        .into_iter()
        .zip(words)
    {
        let word = Name::new(steps).unwrap().title();
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{word}-{name}-{device:?}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = by_the_choir(&format!("lumin-frames-{word}"), device);
        trip.scene().world.explored.fill(1);
        save("0-heading", &mut trip);
        trip.live(8.);
        trip.scene().world.clock.time = DUSK_START + 0.004;
        trip.live(0.1);
        save("0-waits", &mut trip);
        trip.press(Action::Use);
        trip.live(0.4);
        save("1-gathers", &mut trip);
        trip.live(1.6);
        save("2-circle", &mut trip);
        for (i, step) in steps.into_iter().enumerate() {
            wait_for(&mut trip, step);
            trip.press(Action::Use);
            trip.live(0.1);
            save(&format!("3-caught-{i}"), &mut trip);
            trip.live(0.3);
        }
        trip.live(2.6);
        save("4-whom", &mut trip);
        if device == Device::Keys {
            let palm = paw(&mut trip, PALM);
            hover(&mut trip, palm);
            save("4-whom-paw", &mut trip);
            let choir = paw(&mut trip, CHOIR);
            hover(&mut trip, choir);
        }
        trip.press(Action::Use);
        if trip.scene().world.lumin().is_none() {
            panic!("хор не запел: {:?}", trip.scene().plate_words());
        }
        for second in [1, 4, 7, 9, 11, 13, 16, 18, 20, 22] {
            while trip.scene().world.lumin().is_some_and(|show| show.time < f64::from(second)) {
                trip.live(1. / 30.);
            }
            save(&format!("5-show-{second:02}"), &mut trip);
        }
        trip.live(6.);
        save("6-after", &mut trip);
    }
}
