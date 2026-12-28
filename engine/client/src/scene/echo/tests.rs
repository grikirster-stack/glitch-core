//! Озеро с лапой глазами игрока: плашка, тап по поющей голове, песенка на пианино и цвет слов.
use super::*;
use crate::{scene::Trip, screen::Device, worlds, Action};
use mur_glitch_core::{
    echo::song::Shape,
    inventory::Stack,
    math::Vec2,
    terrain::Biome,
    world::{petal, GameWorld},
    worldgen::Cell,
};

/// Полдень, лапа проснулась, а котик с пустым рюкзаком стоит у неё на берегу.
fn by_the_lake(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.clock.time = 0.4;
    world.echo.song.awake = true;
    world.bag.slots.fill(Stack::EMPTY);
    trip.app.start_world(world, None);
    trip.live(0.1);
    come(&mut trip, 32.);
    trip
}

/// Встать на берегу на таком расстоянии от ладони. Камера догоняет котика не сразу.
fn come(trip: &mut Trip, away: f64) {
    let world = &mut trip.scene().world;
    let shore = world.echo.shore.expect("у лагеря есть озеро");
    let away = if shore.is_right() { away } else { -away };
    let ground = f64::from(shore.palm.y * 16) - 11.;
    let at = Vec2::new(shore.at().x() + away, ground);
    world.hero.teleport(at);
    trip.live(1.5);
}

fn paw(trip: &mut Trip) -> Vec2 {
    trip.scene().world.echo.shore.unwrap().at()
}

fn hold(trip: &mut Trip, color: u8) {
    trip.scene().world.bag.slots[0] = Stack::new(petal(color), 1);
    trip.live(0.05);
}

/// Нажать E и отпустить.
fn press(trip: &mut Trip) {
    trip.press(Action::Use);
    trip.live(0.05);
}

/// Коснуться пальцем точки мира.
fn touch(trip: &mut Trip, at: Vec2) {
    let (left, top) = trip.scene().corner();
    let (x, y) = (at.x() as i32 - left, at.y() as i32 - top);
    for is_down in [true, false] {
        trip.app.pointer(0, x, y, is_down);
        trip.live(0.1);
    }
}

fn plate(trip: &mut Trip) -> (String, bool) {
    let (lines, is_button) = trip.scene().plate_words().expect("котик у лапы");
    (lines.join(" "), is_button)
}

#[test]
fn the_plate_leads_from_a_petal_to_a_name() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = by_the_lake(&format!("paw-plate-{home:?}"), home);
        assert_eq!(plate(&mut trip), ("Лапа ждёт лепесток света".into(), false));
        hold(&mut trip, 2);
        let words = "E - показать лепесток. Он останется у тебя";
        assert_eq!(plate(&mut trip), (words.into(), true));
        press(&mut trip);
        let words = "E - спеть «На-на-на». Шаг назад — два слога";
        assert_eq!(plate(&mut trip), (words.into(), true));
        press(&mut trip);
        assert!(trip.said("«На-на-на!» Смотри, за озером выросла роща"));
        assert_eq!(plate(&mut trip).0, "E - позвать рощу «На-на-на»");

        // Лапа и так на виду: ни буквы, ни рамки над водой нет, а слова — цвета лепестка.
        let scene = trip.scene();
        assert!(scene.marked().is_none());
        let notes = scene.notes.notes().iter();
        let mut notes = notes.filter(|note| note.text.contains("выросла роща"));
        let green = scene.paw_ink("Озеро «Лу»! Голосов теперь 2 из 7.");
        assert!(green.is_some());
        assert_eq!(notes.next().unwrap().ink, green);
    }
}

#[test]
fn a_finger_picks_a_singing_head() {
    let mut trip = by_the_lake("paw-head", Device::Touch);
    let song = &mut trip.scene().world.echo.song;
    (song.color, song.beats) = (2, 2);
    song.remember(Shape::Lake);
    hold(&mut trip, 1);
    press(&mut trip);
    let paw = paw(&mut trip);
    let palm = paw.offset(0., -30.);
    let hint = |trip: &mut Trip| trip.scene().world.paw_hint(palm);
    assert!(hint(&mut trip).starts_with("[E] Озеро «Лу-на-лу»"));
    // Голов две: роща слева, новый голос справа.
    touch(&mut trip, paw.offset(16., -85.));
    let words = hint(&mut trip);
    assert!(words.starts_with("[E] Озеро «Лу-лу-лу»"), "{words}");
    touch(&mut trip, palm);
    assert!(trip.said("Озеро «Лу-лу-лу»! Голосов теперь 2 из 7."));
}

#[test]
fn a_piano_knows_the_tune_of_its_note() {
    let mut trip = by_the_lake("paw-piano", Device::Keys);
    let world = &mut trip.scene().world;
    let shore = world.echo.shore.unwrap();
    let away = if shore.is_right() { 6 } else { -6 };
    let cell = Cell {
        x: shore.bank.x + away,
        y: shore.bank.y - 1,
    };
    world.build(Machine::Piano, cell).unwrap();
    let i = world.building_at(cell).unwrap();
    assert_eq!(piano(world, i).unwrap(), "Нота ДО");
    let song = &mut world.echo.song;
    (song.color, song.beats) = (2, 2);
    assert_eq!(piano(world, i).unwrap(), "Нота ДО. Песенка «На-на»: РЕ-РЕ");
    song_with_lake(world);
    assert_eq!(piano(world, i).unwrap(), "Нота ДО. Песенка «Лу-на»: ДО-РЕ");
    let bed = world.building_at(shore.bank);
    assert!(bed.is_none_or(|i| piano(world, i).is_none()));
}

fn song_with_lake(world: &mut GameWorld) {
    let song = &mut world.echo.song;
    song.remember(Shape::Lake);
    assert!(song.learn(Shape::Lake, 1, &[1, 2]));
}
