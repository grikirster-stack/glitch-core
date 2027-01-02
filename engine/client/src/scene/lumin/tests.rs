//! Луминара глазами игрока: что написано на плашке и в облачке, куда жмёт палец и что видно на экране.
use super::spoken;
use crate::{scene::Trip, screen::Device, tr::Lang, worlds, Action, Button};
use mur_glitch_core::{
    afar::Name,
    catalog::balance::DUSK_START,
    cradle::words::password,
    echo::{
        lumin::{words, VOICES},
        song::{Shape, SCALE},
    },
    inventory::Stack,
    math::Vec2,
    terrain::Biome,
    world::{GameWorld, Heading, KnockStage},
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

fn plate(trip: &mut Trip) -> (String, bool) {
    let (lines, is_button) = trip.scene().plate_words().expect("котик у лапы");
    (lines.join(" "), is_button)
}

/// Нажать на плашку: клавишей, пальцем или кнопкой геймпада.
fn act(trip: &mut Trip, device: Device) {
    match device {
        Device::Keys => trip.press(Action::Use),
        Device::Touch => {
            let ([x, y, w, h], _) = trip.scene().plate().unwrap();
            for is_down in [true, false] {
                trip.app.pointer(0, x + w / 2, y + h - 2, is_down);
                trip.live(0.05);
            }
        }
        Device::Gamepad => trip.push(Button::X),
    }
    trip.live(0.05);
}

fn touch(trip: &mut Trip, at: Vec2) {
    let (left, top) = trip.scene().corner();
    for is_down in [true, false] {
        trip.app
            .pointer(0, at.x() as i32 - left, at.y() as i32 - top, is_down);
        trip.live(0.05);
    }
}

/// Одной кнопкой: плашка ведёт от первого голоса до песни, чем бы ни играли.
#[test]
fn one_button_sings_a_word_to_all_the_worlds() {
    for device in [Device::Keys, Device::Touch, Device::Gamepad] {
        let mut trip = by_the_choir(&format!("lumin-plate-{device:?}"), device);
        assert_eq!(
            plate(&mut trip),
            ("E - сказать хору одно слово".into(), true)
        );
        act(&mut trip, device);
        trip.live(1.);
        assert_eq!(plate(&mut trip).0, "E - поймать голос, который поёт");
        for (step, words) in [
            (5, "E - поймать ещё один голос · «Ля-…»"),
            (2, "E - поймать ещё один голос · «Ля-ми-…»"),
            (0, "Слушай: «Ля-ми-лу»!"),
        ] {
            wait_for(&mut trip, step);
            act(&mut trip, device);
            assert_eq!(plate(&mut trip).0, words, "{device:?}");
            trip.live(0.4);
        }
        assert!(!plate(&mut trip).1, "пока слово поют, нажимать нечего");
        trip.live(2.4);
        assert_eq!(
            plate(&mut trip).0,
            "E - спеть «Ля-ми-лу» на все миры",
            "{device:?}"
        );
        act(&mut trip, device);
        assert!(trip.scene().world.lumin().is_some(), "{device:?}");
        assert_eq!(plate(&mut trip), ("Тс-с… слушай!".into(), false));
        trip.live(18.);
        let word = Name::new([5, 2, 0]).unwrap();
        assert!(trip.said(&words::heard(word)), "{device:?}");
        // С этим словом котик теперь придёт и в гости: его помнит профиль.
        let saved = worlds::profile(&trip.app.worlds, None);
        assert_eq!([trip.app.profile.word(), saved.word()], [Some(word); 2]);
    }
}

/// Палец ловит голову там, где её видно, а слово для одной лапы шепчут самой лапе.
#[test]
fn a_finger_catches_heads_and_whispers_to_the_paw() {
    let mut trip = by_the_choir("lumin-finger", Device::Touch);
    let palm = paw(&mut trip, PALM);
    touch(&mut trip, palm);
    trip.live(1.);
    for count in 1..=3 {
        // Голова, которая сейчас не впереди.
        let shore = paw(&mut trip, (0., 0.));
        let circle = trip.scene().world.circle().unwrap().clone();
        let front = circle.front();
        let spots = (-80..=80).map(|x| Vec2::new(f64::from(x), -60.));
        let mut side = spots.filter(|&at| circle.pick(at, false).is_some_and(|k| Some(k) != front));
        let at = side.next().expect("сбоку кто-то есть");
        let step = circle.pick(at, false).unwrap();
        touch(&mut trip, shore + at);
        let notes = trip.scene().world.circle().unwrap().notes();
        assert_eq!(
            (notes.len(), notes.last()),
            (count, Some(&SCALE[usize::from(step)]))
        );
        trip.live(0.5);
    }
    trip.live(2.2);
    assert!(
        plate(&mut trip).0.starts_with("E - спеть «"),
        "палец был на хоре"
    );
    touch(&mut trip, palm);
    assert!(trip.scene().world.lumin().is_none());
    let secret = trip.scene().world.echo.song.said.secret;
    assert!(trip.said(&words::secret(secret.expect("слово у лапы"))));
}

/// Слова хора читают вслух, а слоги поют на языке игрока.
#[test]
fn the_choir_speaks_every_language() {
    let word = Name::new([4, 6, 0]).unwrap();
    let name = word.title();
    let keepsakes = (0..7).map(|step| words::heard(Name::new([4, 6, step]).unwrap()));
    let plain = [
        words::SAY_IT,
        words::WHOM,
        words::CALLED,
        words::MINE,
        words::CALLS,
        words::OPENS,
        words::TAIL,
        words::WAITS,
        words::CATCH,
        words::LISTEN,
        "Луминара",
        "Скажи хору одно слово",
        "Семь голосов у озера ждут одного слова: повторят — и услышат все миры",
        "Позови друга со звезды",
        Heading::Luminara.words(),
    ];
    let mut lines: Vec<String> = plain.map(String::from).into();
    lines.extend(keepsakes);
    lines.extend([words::friend(word, true), words::friend(word, false)]);
    lines.extend([
        words::twin(word),
        words::secret(word),
        words::invites("Mia"),
    ]);
    lines.extend([
        words::sing(&name),
        words::whisper(&name),
        words::catch_more("Мур-ви"),
    ]);
    lines.extend([0, 1].map(|turn| password(&name, turn)));
    lines.push(words::hear(&name));
    lines.push(format!("Моё слово на все миры: «{name}»"));
    lines.push(format!(
        "Вечером спой с хором его имя — «{name}». Он услышит и утром позвонит!"
    ));
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for line in &lines {
            let shown = lang.shown(line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
        for line in [
            "Мур…",
            "Мур-ви…",
            "Мур-ви-лу!",
            "…Мур-ви-лу…",
            "Лу-ми-на-ра!",
        ] {
            let shown = spoken(lang, line);
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
    assert_eq!(spoken(Lang::from_code("en"), "…Ля-ми-лу…"), "…La-mi-lu…");
}

#[test]
fn the_choir_is_read_aloud() {
    let mut trip = by_the_choir("lumin-aloud", Device::Keys);
    trip.read_aloud();
    trip.live(8.);
    trip.press(Action::Use);
    trip.live(1.);
    let heard: Vec<String> = trip
        .listen()
        .into_iter()
        .map(|speech| speech.text)
        .collect();
    let says = |words: &str| heard.iter().any(|line| line.contains(words));
    assert!(says("Скажи одно слово"), "{heard:?}");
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
            while trip
                .scene()
                .world
                .lumin()
                .is_some_and(|show| show.time < f64::from(second))
            {
                trip.live(1. / 30.);
            }
            save(&format!("5-show-{second:02}"), &mut trip);
        }
        trip.live(6.);
        save("6-after", &mut trip);
        // Снимок, который лёг в альбом.
        trip.scene().open_album();
        trip.live(0.5);
        save("7-album", &mut trip);
    }
}
