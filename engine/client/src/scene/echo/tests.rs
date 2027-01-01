//! Озеро с лапой глазами игрока: плашка, тап по поющей голове, песенка на пианино и цвет слов.
use super::*;
use crate::{scene::Trip, screen::Device, worlds, Action, Button};
use mur_glitch_core::{
    echo::song::Shape,
    inventory::Stack,
    math::Vec2,
    terrain::Biome,
    world::{petal, GameWorld},
    worldgen::Cell,
};

/// Полдень, лапа проснулась, а котик с пустым рюкзаком стоит у неё на берегу.
pub(in crate::scene) fn by_the_lake(name: &str, home: Device) -> Trip {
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

pub(in crate::scene) fn hold(trip: &mut Trip, color: u8) {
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
    touch_screen(trip, at.x() as i32 - left, at.y() as i32 - top);
}

fn touch_screen(trip: &mut Trip, x: i32, y: i32) {
    for is_down in [true, false] {
        trip.app.pointer(0, x, y, is_down);
        trip.live(0.1);
    }
}

fn touch_plate(trip: &mut Trip) {
    let scene = trip.scene();
    let ([x, y, w, h], _) = scene.plate().unwrap();
    assert!(h >= 36);
    assert!(scene.on_plate((x + 1, y + h - 2)));
    assert!(!scene.on_plate((x + 1, y + h)));
    touch_screen(trip, x + w / 2, y + h - 2);
}

fn plate(trip: &mut Trip) -> (String, bool) {
    let (lines, is_button) = trip.scene().plate_words().expect("котик у лапы");
    (lines.join(" "), is_button)
}

#[test]
fn the_plate_leads_from_a_petal_to_a_name() {
    for home in [Device::Keys, Device::Touch, Device::Gamepad] {
        let mut trip = by_the_lake(&format!("paw-plate-{home:?}"), home);
        let act = |trip: &mut Trip| match home {
            Device::Keys => press(trip),
            Device::Touch => touch_plate(trip),
            Device::Gamepad => {
                let (_, shown) = trip.scene().plate().unwrap();
                assert!(shown[0].starts_with("X - "));
                trip.push(Button::X);
            }
        };
        assert_eq!(plate(&mut trip), ("Лапа ждёт лепесток света".into(), false));
        hold(&mut trip, 2);
        let words = "E - показать лепесток. Он останется у тебя";
        assert_eq!(plate(&mut trip), (words.into(), true));
        act(&mut trip);
        let words = "E - спеть «На-на-на». Шаг назад — два слога";
        assert_eq!(plate(&mut trip), (words.into(), true));
        act(&mut trip);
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
fn a_finger_picks_a_petal_a_voice_and_a_shape_then_sings_from_the_plate() {
    let mut trip = by_the_lake("paw-touch-song", Device::Touch);
    let world = &mut trip.scene().world;
    let song = &mut world.echo.song;
    (song.color, song.beats) = (2, 2);
    song.remember(Shape::Lake);
    song.remember(Shape::Cottage);
    let petal = Stack::new(petal(1), 1);
    world.bag.slots[1] = petal;
    world.bag.selected = 0;
    trip.live(0.1);

    // Только пальцем: из быстрого ряда, без E с клавиатуры и без телепортации прицела.
    let scene = trip.scene();
    let y = scene.shape.size.1 - 12;
    let x = (0..scene.shape.size.0)
        .find(|&x| scene.slot_at((x, y)) == Some(1))
        .unwrap();
    touch_screen(&mut trip, x + 8, y);
    assert_eq!(trip.scene().world.bag.selected, 1);
    touch_plate(&mut trip);
    assert_eq!(plate(&mut trip).0, "Спеть «Лу-на-лу» · Озеро");
    let paw = paw(&mut trip);
    touch(&mut trip, paw.offset(16., -85.));
    assert_eq!(plate(&mut trip).0, "Спеть «Лу-лу-лу» · Озеро");
    touch(&mut trip, paw.offset(-51., -42.));
    assert_eq!(plate(&mut trip).0, "Спеть «Лу-лу-лу» · Домик");
    assert_eq!(trip.scene().world.echo.song.shape_of(1), None);
    touch_plate(&mut trip);
    let world = &trip.scene().world;
    assert_eq!(world.echo.song.shape_of(1), Some(Shape::Cottage));
    assert_eq!(world.echo.song.tune(1), vec![1, 1, 1]);
    assert_eq!(world.bag.slots[1], petal);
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
