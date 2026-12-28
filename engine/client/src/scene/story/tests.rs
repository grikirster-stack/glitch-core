//! Глава на экране: первые слова, стрелки, плашка о врагах и то, чего в главе не показывают.
use super::*;
use crate::{Action, App, Button, Gamepad, Screen};
use mur_glitch_core::{
    canvas::Canvas as Sketch,
    catalog::balance::NIGHT_END,
    world::{Alarm, Stop},
};
use std::{fs, path::PathBuf};

const PHONE: Screen = Screen {
    size: (2400, 1080),
    dpi: 420,
    insets: [96, 0, 0, 0],
};
const DESK: Screen = Screen {
    size: (1280, 720),
    dpi: 0,
    insets: [0; 4],
};

/// Игра в своей папке: она исчезнет вместе с игрой.
pub(crate) struct Trip {
    pub app: App,
    pub folder: PathBuf,
}

impl Drop for Trip {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.folder);
    }
}

impl Trip {
    /// Главное меню нового игрока.
    pub fn new(name: &str, home: Device) -> Self {
        let folder = std::env::temp_dir().join(format!("mur-trip-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        let mut trip = Self {
            app: Self::open(&folder, home),
            folder,
        };
        trip.app
            .fit(if home == Device::Touch { PHONE } else { DESK });
        trip
    }

    fn open(folder: &std::path::Path, home: Device) -> App {
        let app = App::game(folder).unwrap();
        app.with_device(home).at_menu()
    }

    pub fn scene(&mut self) -> &mut Scene {
        self.app.scene.as_mut().expect("мир открыт")
    }

    pub fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds * 60.).ceil() as usize {
            self.app.advance(17);
        }
    }

    /// Нажать клавишу. Держат её хоть немного: миру нужен один шаг, чтобы это заметить.
    pub fn press(&mut self, action: Action) {
        self.app.key(action, true);
        self.live(0.03);
        self.app.key(action, false);
    }

    /// Нажать кнопку геймпада.
    pub fn push(&mut self, button: Button) {
        let held = Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        };
        for pad in [held, Gamepad::default()] {
            self.app.gamepad(pad);
            self.live(0.05);
        }
    }

    /// Коснуться точки обычного кадра. На широком экране он стоит посередине.
    pub fn tap(&mut self, (x, y): (i32, i32)) {
        let (left, top) = self.app.frame.stage();
        self.app.pointer(0, left + x, top + y, true);
        self.app.pointer(0, left + x, top + y, false);
    }

    /// Прийти к станции.
    pub fn come(&mut self, station: Station) {
        let world = &mut self.scene().world;
        let at = world.stop_place(Stop::Station(station)).unwrap();
        world.hero.teleport(at.offset(0., -3.));
        self.live(0.1);
    }

    /// Представить, что глава дошла до этого этапа, а на станциях сделано вот это.
    pub fn skip_to(&mut self, stage: usize, found: &[Station]) {
        let mission = self.scene().world.mission.as_mut().unwrap();
        (mission.stage, mission.found) = (stage, found.to_vec());
    }

    /// И что осталось последнее дело, а сейчас сделали и его.
    pub fn finish(&mut self) {
        let mission = self.scene().world.mission.as_ref().unwrap();
        let episodes = mission.chapter.book().episodes;
        let last = episodes.last().unwrap();
        let found: Vec<_> = last.tasks.iter().map(|task| task[0]).collect();
        self.skip_to(episodes.len() - 1, &found);
        self.live(0.5);
    }

    pub fn has(&mut self, station: Station) -> bool {
        let mission = self.scene().world.mission.as_ref();
        mission.is_some_and(|mission| mission.has(station))
    }

    /// Щёлкнуть кнопку паузы с этими словами.
    pub fn click(&mut self, words: &str) {
        let at = self.scene().pause_button(words);
        self.tap(at);
    }

    pub fn said(&mut self, words: &str) -> bool {
        let notes = self.scene().notes.notes();
        notes.iter().any(|note| note.text.contains(words))
    }
}

#[test]
fn the_first_chapter_tells_how_to_walk_and_whom_to_meet() {
    for (home, how) in [(Device::Keys, "пробел"), (Device::Touch, "Джойстик")] {
        let mut trip = Trip::new(&format!("first-{home:?}"), home);
        trip.app.begin_flight(Chapter::Postcard);
        trip.live(0.1);
        assert!(trip.said(how) && trip.said("Глава 1. Огонёк на скатерти"));
        // Обычные слова нового мира тут ни к чему.
        assert!(!trip.said("Котолёт возит"));
        trip.app.begin_flight(Chapter::Radio);
        trip.live(0.1);
        assert!(!trip.said(how) && trip.said("Глава 2."));
    }
}

#[test]
fn a_pin_hangs_over_the_place_and_clears_the_name() {
    let mut trip = Trip::new("pins", Device::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.live(0.1);
    let scene = trip.scene();
    let frame = Rect::new(-1e5, -1e5, 2e5, 2e5);
    let mut pins = Sketch::default();
    scene.draw_pins(&mut pins, frame);
    assert!(!pins.list.is_empty());
    let table = scene
        .world
        .stop_place(Stop::Station(Station::Table))
        .unwrap();
    let names = scene.headrooms(frame);
    assert!(!names.is_empty(), "у стола стоит Бабушка");
    for draw in &pins.list {
        let canvas::Draw::Triangle(corners, _) = draw else {
            continue;
        };
        for corner in corners {
            let (x, y) = (corner.x, corner.y);
            assert!((f64::from(x) - table.x()).abs() < 12., "стрелка над столом");
            let covers = |name: &Rect| {
                (name.x..name.x + name.w).contains(&x) && (name.y..name.y + name.h).contains(&y)
            };
            assert!(!names.iter().any(covers), "и не на имени");
        }
    }
}

#[test]
fn the_alarm_plate_stays_between_the_card_and_the_hands() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = Trip::new(&format!("alarm-{home:?}"), home);
        trip.app.begin_flight(Chapter::Launch);
        trip.live(0.2);
        assert!(trip.scene().alarm_plate().is_none());
        trip.skip_to(1, &[Station::Defend]);
        trip.come(Station::Trial);
        let stop = Stop::Station(Station::Trial);
        trip.scene().open_station(stop);
        trip.press(Action::Enter);
        trip.live(0.1);
        let scene = trip.scene();
        let warning = scene.world.mission.as_ref().unwrap().warning.as_ref();
        assert_eq!(warning.map(|warning| warning.alarm), Some(Alarm::Trial));
        let ([x, y, wide, tall], title, lines) = scene.alarm_plate().expect("плашка");
        assert_eq!(title, "Пробная тень");
        assert!(!lines.is_empty() && scene.alarm_at().is_some());
        let (all, high) = scene.shape.size;
        assert!(
            x >= 0 && x + wide <= all && y + tall < high / 2,
            "{y} {tall}"
        );
        let card = scene.card_area().map_or(0, |[_, top, _, tall]| top + tall);
        assert!(y >= card);
        // Под окном её нет, а сама она гаснет.
        scene.open_pause();
        assert!(scene.alarm_plate().is_none());
        scene.resume();
        trip.live(5.);
        assert!(trip.scene().alarm_plate().is_none());
    }
}

#[test]
fn a_chapter_greets_the_morning_without_the_totals_of_the_day() {
    let mut trip = Trip::new("dawn", Device::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.live(0.1);
    let clock = &mut trip.scene().world.clock;
    let day = clock.day;
    clock.time = NIGHT_END - 1e-6;
    trip.live(0.1);
    assert_eq!(trip.scene().world.clock.day, day + 1);
    assert!(trip.said(&format!("День {}.", day + 1)) && !trip.said("За день"));
    let scene = trip.scene();
    assert!(scene.world.day_report().is_none() && scene.recap_area().is_none());
}

#[test]
fn every_letter_of_the_campaign_is_in_the_font() {
    let mut words: Vec<String> = Vec::new();
    for chapter in Chapter::ALL {
        let book = chapter.book();
        words.extend([book.title, book.brief, book.teaches, book.outro].map(Into::into));
        for spot in book.spots {
            words.extend([spot.label, spot.text, spot.station.after()].map(Into::into));
            words.extend(spot.device.options().iter().map(|&option| option.into()));
            words.push(spot.device.readout(&Default::default()));
        }
        for episode in book.episodes {
            words.extend([episode.title, episode.line].map(Into::into));
        }
    }
    for alarm in [Alarm::Trial, Alarm::Ninja, Alarm::Both] {
        words.extend([alarm.title(), alarm.words()].map(Into::into));
    }
    for word in words {
        for letter in word.chars().filter(|letter| !letter.is_whitespace()) {
            assert!(text::knows(letter), "«{letter}» в «{word}»");
        }
    }
}
