//! Рупор и гость глазами игрока: что гудит и кто говорит, что написано на плашке, как друг слетает с неба и как его имя и
//! слова звучат на других языках.
use super::*;
use crate::{
    scene::{
        knock::tests::{star, starry_yard},
        Trip,
    },
    screen::Device,
    tr::Lang,
    Action,
};
use mur_glitch_core::{
    aerial::{call, Site, Voice, CALLS},
    afar::{
        guest::{chat, goodbye, hello, Sight},
        Name, Quirk,
    },
    body::center,
    canvas::Draw,
    catalog::{
        balance::{DUSK_START, NIGHT_END},
        Item, Machine, Tile,
    },
    inventory::Stack,
    worldgen::Cell,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
/// Антенна от мачты: облачко рупора её не закрывает.
const AERIAL: Rect = Rect::new(-26., -57., 51., 57.);

/// Утро, на дереве колокольчики стольких друзей, в рупор звонят, а котик стоит рядом с Киром.
fn morning(name: &str, home: Device, friends: i64) -> Trip {
    let mut trip = starry_yard(name, home, friends, None);
    trip.scene().world.clock.day += 1;
    trip.scene().world.clock.time = NIGHT_END + 0.01;
    trip.live(0.5);
    let kir = site(&mut trip).seat(Voice::Kir);
    trip.scene().world.hero.teleport(kir.offset(12., -1.));
    trip.live(0.3);
    assert!(trip.scene().world.horn_calls());
    trip
}

fn site(trip: &mut Trip) -> Site {
    trip.scene().world.aerial.site.expect("радисты у дерева")
}

/// Ответили — и друг слетел на траву рядом.
fn visit(name: &str, home: Device) -> Trip {
    let mut trip = morning(name, home, 1);
    trip.press(Action::Use);
    for _ in 0..200 {
        trip.live(0.1);
        if trip.scene().world.afar.horn.guest.is_some() {
            return trip;
        }
    }
    panic!("гость не прилетел");
}

/// Дождаться, пока он договорит и подойдёт.
fn settle(trip: &mut Trip) {
    for _ in 0..200 {
        let guest = trip.scene().world.afar.horn.guest.as_ref().unwrap();
        if guest.speech().is_none() && !guest.walks && guest.landed > 1. {
            return;
        }
        trip.live(0.1);
    }
    panic!("гость не успокоился");
}

fn plate(trip: &mut Trip) -> Option<String> {
    let (lines, _) = trip.scene().plate_words()?;
    Some(lines.join(" "))
}

fn count(draw: impl FnOnce(&mut Canvas)) -> usize {
    let mut sketch = Canvas::default();
    draw(&mut sketch);
    sketch.list.len()
}

/// На каждый звонок отвечают одной клавишей, а потом ею же листают разговор.
#[test]
fn the_plate_says_how_to_answer() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = morning(&format!("horn-plate-{home:?}"), home, 1);
        assert!(trip.said("Гудит рупор у Большого дерева"));
        let (lines, is_button) = trip.scene().plate_words().unwrap();
        assert_eq!(lines, ["E - ответить другу"]);
        assert!(is_button, "на телефоне плашка — кнопка");
        trip.press(Action::Use);
        trip.live(0.1);
        assert_eq!(plate(&mut trip).as_deref(), Some("E - дальше"));
        for _ in 0..=call(0).len() {
            trip.live(0.5);
            trip.press(Action::Use);
        }
        trip.live(0.1);
        assert!(trip.scene().world.afar.horn.guest.is_some());
        assert!(trip.said("у тебя в гостях до сумерек!"));
    }
}

/// Облачко рупора висит над антенной и её не закрывает, а с экрана и под карточку не уходит — на любом языке.
#[test]
fn the_bubble_of_the_horn_leaves_the_aerial_in_sight() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = morning(&format!("horn-bubble-{home:?}"), home, 1);
        let mut seen = 0;
        for step in 0..12 {
            for code in LANGUAGES {
                let site = site(&mut trip);
                let scene = trip.scene();
                scene.lang = Lang::from_code(code);
                let frame = scene.frame();
                let Some((at, bubble, room)) = scene.aerial_bubble(site, frame) else {
                    continue;
                };
                seen += 1;
                let place = bubble.place(at, room).grow(1.);
                let shown = format!("{home:?} {code} {step}: {place:?}");
                assert!(!place.intersects(AERIAL.moved(site.root())), "{shown}");
                assert!(frame.encloses(place), "{shown} в {frame:?}");
                assert!((place.x..place.right()).contains(&at.x), "{shown}");
            }
            trip.scene().lang = Lang::from_code("ru");
            // Сперва гудит и называет себя, на втором гудке болтает, а потом — разговор.
            if step > 5 {
                trip.press(Action::Use);
                trip.live(0.6);
            } else {
                trip.live(2.);
            }
        }
        assert!(seen > 30, "{seen}");
    }
}

/// Гость рядом весь день: буква E стоит у его лапок, а плашка о нём уступает всем — и постройкам, и подсказке о вещи в
/// лапе, и делу с карточки.
#[test]
fn the_guest_never_takes_the_plate_from_the_player() {
    let mut trip = visit("guest-plate", Device::Keys);
    let x = site(&mut trip).mast.x + 24;
    let y = site(&mut trip).mast.y;
    let world = &mut trip.scene().world;
    for column in x - 6..=x + 6 {
        for row in y - 8..=y {
            world.set_tile(column, row, Tile::AIR.0);
        }
        world.set_tile(column, y + 1, Tile::STONE.0);
    }
    world.hero.teleport(center((x, y)));
    trip.live(3.);
    settle(&mut trip);
    let scene = trip.scene();
    let hand = scene.world.bag.selected;
    scene.world.bag.slots[hand] = Stack::EMPTY;
    assert_eq!(scene.marked().unwrap().0.deed, Deed::Guest);
    let (advice, _) = scene.advice().zip(scene.guest_words()).unwrap();
    assert_eq!(plate(&mut trip), Some(advice));
    trip.scene().now.card = None;
    assert_eq!(plate(&mut trip).as_deref(), Some("E - поговорить"));
    trip.press(Action::Use);
    trip.live(0.1);
    trip.scene().now.card = None;
    assert_eq!(plate(&mut trip).as_deref(), Some("E - дальше"));
    let scene = trip.scene();
    scene.world.bag.slots[hand] = Stack::new(Item::FLASK_WATER, 1);
    let held = plate(&mut trip).expect("о склянке в лапе есть что сказать");
    assert!(!held.starts_with("E - "), "{held}");
    let scene = trip.scene();
    scene.world.bag.slots[hand] = Stack::EMPTY;
    let chest = Cell { x: x + 1, y };
    scene.world.build(Machine::Chest, chest).unwrap();
    trip.live(0.1);
    assert_eq!(trip.scene().marked().unwrap().0.deed, Deed::Open);
}

/// Слетает он с неба, а вечером туда же и прыгает. С «Меньше глитча» он просто здесь, а потом просто дома.
#[test]
fn he_falls_from_the_sky_and_leaps_back() {
    let mut trip = visit("guest-sky", Device::Keys);
    let height = |scene: &Scene| {
        let guest = scene.world.afar.horn.guest.as_ref().unwrap();
        guest.at.y() - scene.guest_portrait(guest).0.y()
    };
    // Искры летят за ним высоко над землёй.
    let sparks = |scene: &Scene| {
        let mut shine = Canvas::default();
        scene.draw_guest_lights(&mut shine, EVERYWHERE);
        let guest = scene.world.afar.horn.guest.as_ref().unwrap();
        let high = guest.at.y - 100.;
        let is_spark = |draw: &&Draw| draw.bounds().bottom() < high;
        shine.list.iter().filter(is_spark).count()
    };
    let scene = trip.scene();
    assert!(sparks(scene) > 5);
    assert!(height(scene) > 60.);
    scene.less_glitch = true;
    assert_eq!(height(scene), 0.);
    scene.less_glitch = false;
    trip.live(1.);
    let scene = trip.scene();
    assert_eq!((height(scene), sparks(scene)), (0., 0));
    settle(&mut trip);
    trip.scene().world.clock.time = DUSK_START + 0.001;
    let mut highest = 0_f64;
    for _ in 0..400 {
        trip.live(0.05);
        if trip.scene().world.afar.horn.guest.is_none() {
            break;
        }
        highest = highest.max(height(trip.scene()));
    }
    assert!(highest > 100., "{highest}");
    assert!(trip.said("Гость уже дома"));
}

/// Из домика его не видно, а в тумане он не светится.
#[test]
fn walls_and_fog_hide_him() {
    let mut trip = visit("guest-fog", Device::Keys);
    trip.live(0.2);
    let scene = trip.scene();
    let lights = |scene: &Scene| count(|shine| scene.draw_guest_lights(shine, EVERYWHERE));
    assert!(lights(scene) > 0);
    scene.world.explored.fill(0);
    assert_eq!(lights(scene), 0);
    let shown = |scene: &Scene| count(|sketch| scene.draw_guest(sketch, EVERYWHERE));
    assert!(shown(scene) > 0);
    scene.world.hero.indoors = true;
    let speech = count(|sketch| scene.draw_guest_speech(sketch, EVERYWHERE));
    assert_eq!((shown(scene), speech), (0, 0));
}

/// Всё, что говорят про гостей и сами гости.
fn lines() -> Vec<String> {
    let name = star(3).title();
    let mut lines: Vec<String> = Vec::new();
    for temper in Temper::ALL {
        lines.push(temper.hail().into());
        lines.extend((0..4).map(|asked| chat(temper, asked).into()));
    }
    lines.extend(Quirk::ALL.map(|quirk| quirk.wonder().into()));
    lines.extend((0..5).map(|visit| hello(visit).into()));
    lines.extend((0..2).map(|visit| goodbye(visit).into()));
    let sights = Sight::ALL.into_iter();
    lines.extend(sights.map(|sight| sight.words().replace("{name}", &name)));
    for skit in CALLS {
        lines.extend(skit.iter().map(|line| line.words.into()));
    }
    for line in [
        "Алло! Это {}!",
        "Гудит рупор у Большого дерева: звонит «{}», твой друг со звезды!",
        "«{}» у тебя в гостях до сумерек! Покажи ему двор: он пойдёт за тобой.",
        "Гость уже дома: звезда «{}» мигнула тебе с неба.",
        "В гости прилетал друг со звезды «{}»",
        "Ответь другу со звезды",
        "Гудит рупор на мачте у Тима и Кира",
        "[E] — ответить другу",
        "E - ответить другу",
        "E - дальше",
        "E - поговорить",
        "А я у тебя в гостях был! Всем соседям рассказал, как у тебя хорошо!",
    ] {
        lines.push(line.replace("{}", &name));
    }
    lines
}

#[test]
fn guests_speak_every_language() {
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in lines() {
        for code in &LANGUAGES[1..] {
            let shown = Lang::from_code(code).shown(&line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test guest_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn guest_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [
        (Device::Keys, "ru"),
        (Device::Touch, "ru"),
        (Device::Keys, "en"),
    ] {
        let save = |trip: &mut Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{code}-{home:?}-{name}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = morning(&format!("guest-frames-{home:?}-{code}"), home, 3);
        trip.scene().lang = Lang::from_code(code);
        save(&mut trip, "00-calls");
        trip.live(7.6);
        save(&mut trip, "01-hail");
        trip.press(Action::Use);
        trip.live(0.4);
        save(&mut trip, "02-meow");
        for step in 0..call(0).len() {
            trip.live(1.);
            trip.press(Action::Use);
            trip.live(0.6);
            save(&mut trip, &format!("03-talk-{step}"));
        }
        trip.live(0.5);
        trip.press(Action::Use);
        trip.live(0.12);
        save(&mut trip, "04-falls");
        trip.live(0.7);
        save(&mut trip, "05-lands");
        trip.live(3.);
        save(&mut trip, "06-wonders");
        // Прогулка: сундук, котёл, лежанка.
        let Site { mast, .. } = site(&mut trip);
        let (x, y) = (mast.x + 22, mast.y);
        let world = &mut trip.scene().world;
        for column in x - 10..=x + 10 {
            for row in y - 9..=y {
                world.set_tile(column, row, Tile::AIR.0);
            }
            world.set_tile(column, y + 1, Tile::GRASS.0);
        }
        for (right, machine) in [
            (-6, Machine::Chest),
            (0, Machine::Oven),
            (6, Machine::Bench),
        ] {
            world.hero.teleport(center((x + right - 1, y)));
            let _ = world.build(machine, Cell { x: x + right, y });
        }
        for (step, right) in [-7, -1, 5].into_iter().enumerate() {
            trip.scene().world.hero.teleport(center((x + right, y)));
            for _ in 0..160 {
                trip.live(0.1);
                let guest = trip.scene().world.afar.horn.guest.as_ref();
                if guest.is_some_and(|guest| guest.speech().is_some_and(|speech| speech.age > 0.5))
                {
                    break;
                }
            }
            save(&mut trip, &format!("07-yard-{step}"));
            settle(&mut trip);
        }
        save(&mut trip, "08-name");
        trip.scene().world.clock.time = DUSK_START + 0.02;
        trip.live(0.8);
        save(&mut trip, "09-goodbye");
        for _ in 0..200 {
            trip.live(0.05);
            let guest = trip.scene().world.afar.horn.guest.as_ref();
            if guest.is_none_or(|guest| guest.leaps.is_some_and(|since| since > 0.2)) {
                break;
            }
        }
        save(&mut trip, "10-leaps");
        trip.live(1.);
        save(&mut trip, "11-home");
    }
}

/// Друзья-певуны и молчуны звонят по-разному, но имя у каждого своё, и на другом языке — тоже.
#[test]
fn his_name_is_sung_in_every_language() {
    let mut trip = visit("guest-name", Device::Keys);
    trip.live(1.);
    settle(&mut trip);
    let named: Name = trip.scene().world.afar.horn.guest.as_ref().unwrap().name;
    for code in &LANGUAGES[1..] {
        let shown = Lang::from_code(code).song(&named.title());
        assert!(shown.is_some_and(|name| name != named.title()), "{code}");
    }
}
