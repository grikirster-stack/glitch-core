//! Глава на экране: первые слова, стрелки, плашка о врагах и то, чего в главе не показывают.
use super::*;
use crate::{
    narrator::{Order, Report, Speech},
    Action, App, Button, Gamepad, Screen,
};
use mur_glitch_core::{
    campaign::Station,
    canvas::Canvas as Sketch,
    catalog::{balance::NIGHT_END, Item},
    inventory::Stack,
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

    /// «Играть» в меню. Картинки перед новой главой закрываются сразу.
    pub fn play(&mut self) {
        self.press(Action::Enter);
        if self.scene().has_opening() {
            self.app.back();
        }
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

    /// Включить «Читать вслух».
    pub fn read_aloud(&mut self) {
        self.app.profile.aloud = true;
        self.app.tune();
        if let Some(scene) = &mut self.app.scene {
            scene.obey(&self.app.profile);
        }
    }

    /// Всё, что сейчас прочтут вслух. Голос договаривает сразу: важно, что ему сказали, а не когда.
    pub fn listen(&mut self) -> Vec<Speech> {
        self.live(1.5);
        let mut heard = Vec::new();
        for _ in 0..40 {
            for is_busy in [true, false] {
                self.app.hear_voice(Report {
                    is_busy,
                    is_missing: false,
                });
            }
            self.live(0.05);
            while let Some(order) = self.app.asks_voice() {
                heard.extend(match order {
                    Order::Say(speech) => Some(speech),
                    Order::Hush => None,
                });
            }
        }
        heard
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
fn the_names_of_the_led_cats_never_run_together() {
    let names = ["УГОЛЁК", "ИВА", "ТИША"].map(String::from);
    for gap in [0., 9., 21., 60.] {
        let at = |i: usize| Vec2::new(500. - gap * i as f64, 300.);
        let cats = (0..).zip(&names).map(|(i, name)| (at(i), name.clone()));
        let shown = ladder(cats.collect());
        assert_eq!(shown[0].0, at(0), "первое имя на своём месте");
        let plates = shown.iter().map(|(at, name)| name_place(name).moved(*at));
        let plates: Vec<Rect> = plates.collect();
        for (i, plate) in plates.iter().enumerate() {
            assert!(shown[i].0.x() == at(i).x(), "над своим котиком");
            let mut rest = plates[..i].iter();
            assert!(
                !rest.any(|other| other.intersects(*plate)),
                "{gap}: {plates:?}"
            );
        }
        assert!(gap < 60. || shown.iter().all(|(at, _)| at.y() == 300.));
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

/// Дело на станции делают в окне, между шагами мира. Что из него вышло, рассказчик говорит вслух.
#[test]
fn the_storyteller_is_heard_after_a_deed_in_a_window() {
    let mut trip = Trip::new("teller", Device::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(0, &[Station::Table]);
    trip.come(Station::Shutter);
    trip.press(Action::Use);
    trip.live(1.);
    trip.press(Action::Use);
    trip.live(0.2);
    assert!(trip.has(Station::Shutter));
    assert!(trip.said("Рыжий свет погас. А белый огонёк всё мигает"));
}

/// Просили читать вслух: в главе звучат и слова рассказчика, и путевой журнал, и чем всё кончилось.
#[test]
fn a_chapter_is_read_aloud_from_the_first_words_to_the_totals() {
    fn told(trip: &mut Trip) -> String {
        let words = trip.listen().into_iter().map(|speech| speech.text);
        words.collect::<Vec<_>>().join("\n")
    }
    let mut trip = Trip::new("aloud", Device::Touch);
    trip.read_aloud();
    trip.app.begin_flight(Chapter::Postcard);
    let first = told(&mut trip);
    assert!(first.contains("Глава 1. Огонёк на скатерти"), "{first}");
    let card = trip.scene().now.card.as_ref().unwrap().text.to_string();
    assert!(first.contains(&card), "{card}: {first}");

    trip.scene().open_logbook();
    let log = told(&mut trip);
    assert!(log.contains(&card), "{card}: {log}");
    trip.scene().logbook = None;
    trip.finish();
    assert!(trip.scene().has_finale());
    let end = told(&mut trip);
    let outro = trip.scene().world.mission.as_ref().unwrap().outro();
    let last = outro.split('\n').next_back().unwrap();
    assert!(
        end.contains("Глава 1 пройдена") && end.contains(last),
        "{end}"
    );
}

/// В главе говорит она сама: рассказ о каждой новой вещи вытеснил бы её слова из ленты.
#[test]
fn a_chapter_tells_no_tales_about_every_thing() {
    let news = |trip: &mut Trip| {
        let feed = trip.scene().notes.notes().len();
        trip.scene().world.bag.slots[8] = Stack::new(Item::CRYSTAL, 3);
        trip.live(0.5);
        trip.scene().notes.notes().len() - feed
    };
    let mut trip = Trip::new("tales", Device::Keys);
    trip.app.begin_flight(Chapter::Radio);
    trip.live(0.5);
    assert_eq!(news(&mut trip), 0);
}

#[test]
fn every_letter_of_the_campaign_is_in_the_font() {
    let mut words: Vec<String> = Vec::new();
    for chapter in Chapter::every() {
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

/// Первые минуты кампании на каждом языке: лента, карточка, подсказка и слова Бабушки переведены, а её
/// дело ведёт к кузнице.
#[test]
fn the_first_minutes_speak_the_language_of_the_player() {
    let russian = |line: &str| {
        line.chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let feed = |trip: &mut Trip| -> Vec<String> {
        let notes = trip.scene().notes.notes();
        notes.iter().map(|note| note.text.clone()).collect()
    };
    for code in ["en", "es", "pt", "id", "tr"] {
        let mut trip = Trip::new(&format!("speaks-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        trip.app.begin_flight(Chapter::Postcard);
        trip.live(0.1);
        let lang = crate::tr::Lang::from_code(code);
        let said = feed(&mut trip);
        assert!(!said.is_empty(), "{code}");
        assert!(said.iter().all(|line| !russian(line)), "{code}: {said:?}");
        // Весь кадр: часы, карта, здоровье, импульс, карточка и лента.
        let (wide, tall) = trip.app.frame.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        let drawn = crate::text::shown(|| trip.app.render(&mut pixels));
        let left: Vec<_> = drawn.iter().filter(|line| russian(line)).collect();
        assert!(left.is_empty(), "{code}: {left:?}");
        let scene = trip.scene();
        let [task, step] = scene.card_words().unwrap();
        assert_eq!(task, lang.text("Поговори с Бабушкой Мурлыкой"), "{code}");
        assert!(!russian(&step), "{code}: {step}");
        let near = "Бабушка Мурлыка стоит рядом. Подойди к ней и нажми E.";
        assert_eq!(scene.hint_rows().join(" "), lang.text(near), "{code}");

        // E у стола — слова Бабушки, а «Понятно!» отправляет к кузнице.
        trip.come(Station::Table);
        let plate = trip.scene().stop_words().unwrap();
        assert!(
            plate.starts_with("E - ") && !russian(&plate),
            "{code}: {plate}"
        );
        trip.press(Action::Use);
        trip.live(0.1);
        trip.press(Action::Enter);
        // Карточка смотрит, что изменилось, четыре раза в секунду.
        trip.live(0.5);
        assert!(trip.has(Station::Table), "{code}");
        let scene = trip.scene();
        assert_eq!(
            scene.card_words().unwrap()[0],
            lang.text("Закрой ставню кузницы"),
            "{code}"
        );
        let shutter = "Иди за стрелкой к кузнице Рыжика. У окна со ставней нажми E.";
        assert_eq!(scene.hint_rows().join(" "), lang.text(shutter), "{code}");
        let said = feed(&mut trip);
        assert!(said.iter().all(|line| !russian(line)), "{code}: {said:?}");
    }
}

#[test]
fn a_gamepad_names_its_buttons_in_english_and_leaves_words_alone() {
    let mut trip = Trip::new("pad-speaks", Device::Keys);
    trip.app.profile.language = "en".into();
    trip.push(Button::Down);
    trip.app.begin_flight(Chapter::Postcard);
    trip.live(0.1);
    // «A» здесь и кнопка прыжка, и слово из названия главы.
    assert!(trip.said("← and → - walk, A - jump, X at a marker"));
    assert!(trip.said("Chapter 1. A Light on the Tablecloth"));
    let hint = trip.scene().hint_rows().join(" ");
    let press = "Granny Purr is standing nearby. Walk up to her and press X.";
    assert_eq!(hint, press);
}

/// Кадры для глаз человека: каждая станция до дела и после него. `MUR_FRAMES=папка cargo test station_frames --
/// --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn station_frames() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    fs::create_dir_all(&folder).unwrap();
    let save = |trip: &mut Trip, name: String| {
        let (wide, tall) = trip.app.canvas();
        let mut pixels = vec![0u32; wide * tall];
        trip.app.render(&mut pixels);
        let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        fs::write(folder.join(format!("{name}-{wide}x{tall}.bgra")), bytes).unwrap();
    };
    for chapter in Chapter::ALL {
        let mut trip = Trip::new(&format!("frames-{chapter:?}"), Device::Keys);
        trip.app.begin_flight(chapter);
        trip.live(0.1);
        trip.scene().world.explored.fill(1);
        let book = chapter.book();
        let mut found: Vec<Station> = Vec::new();
        for (number, spot) in book.spots.iter().enumerate() {
            let station = spot.station;
            let is_in = |episode: &mur_glitch_core::campaign::Episode| {
                let mut tasks = episode.tasks.iter();
                tasks.any(|task| task.contains(&station))
            };
            let stage = book.episodes.iter().position(is_in);
            for when in ["a", "b"] {
                let mission = trip.scene().world.mission.as_mut().unwrap();
                mission.stage = stage.unwrap_or(mission.stage).min(book.episodes.len() - 1);
                mission.found.clone_from(&found);
                let world = &mut trip.scene().world;
                let at = world.stop_place(Stop::Station(station)).unwrap();
                world.hero.teleport(at.offset(-36., -3.));
                // Камера догоняет котика.
                trip.live(2.5);
                save(
                    &mut trip,
                    format!("{}-{number:02}-{station:?}-{when}", chapter.number()),
                );
                found.push(station);
            }
            found.dedup();
        }
    }
}

/// Итоги главы и путевой журнал на каждом языке: в кадре нет русских надписей.
#[test]
fn the_logbook_and_the_totals_speak_the_language_of_the_player() {
    let russian = |line: &str| {
        line.chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let shown = |trip: &mut Trip| {
        let (wide, tall) = trip.app.frame.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        let drawn = crate::text::shown(|| trip.app.render(&mut pixels));
        drawn
            .into_iter()
            .filter(|line| russian(line))
            .collect::<Vec<_>>()
    };
    for code in ["en", "es", "pt", "id", "tr"] {
        for chapter in Chapter::ALL {
            let mut trip = Trip::new(&format!("totals-{code}-{chapter:?}"), Device::Keys);
            trip.app.profile.language = code.into();
            trip.app.begin_flight(chapter);
            trip.live(0.1);
            trip.scene().open_logbook();
            let left = shown(&mut trip);
            assert!(left.is_empty(), "{code} {chapter:?}, журнал: {left:?}");
            trip.scene().logbook = None;
            if chapter == Chapter::Launch {
                // Четвёртая глава кончается взлётом: итоги показывают уже в «Снегу».
                continue;
            }
            trip.finish();
            trip.live(0.5);
            assert!(trip.scene().story.finale.is_some(), "{code} {chapter:?}");
            let left = shown(&mut trip);
            assert!(left.is_empty(), "{code} {chapter:?}, итоги: {left:?}");
        }
    }
}
