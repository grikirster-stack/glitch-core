//! «Имя для двойника» глазами игрока: в темноте видно его глаза, вблизи — твою копию, а с именем он уже сам по себе.
use super::{
    bedtime::{evening, stand_by},
    *,
};
use mur_glitch_core::{
    catalog::balance::NIGHT_START, cradle::twin as words, echo::song::title, world::TwinShow,
};

fn twin(trip: &mut Trip) -> Option<TwinShow> {
    trip.scene().world.twin()
}

fn step(trip: &mut Trip, is_right: bool) {
    let way = if is_right {
        Action::Right
    } else {
        Action::Left
    };
    trip.press(way);
}

/// Сказка кончилась, котёнок уснул, и на поляну кто-то вышел.
fn dreaming(name: &str, device: Device, homes: usize) -> Trip {
    let mut trip = evening(name, device, homes);
    trip.press(Action::Use);
    for _ in 0..200 {
        trip.live(0.4);
        if trip.scene().world.cradle.as_ref().unwrap().tells_tale() {
            trip.press(Action::Use);
        } else if twin(&mut trip).is_some() {
            return trip;
        }
    }
    panic!("двойник не вышел");
}

/// Отвернуться и подождать, пока он подойдёт.
fn befriend(trip: &mut Trip) {
    for _ in 0..200 {
        let Some(show) = twin(trip) else {
            panic!("он растаял");
        };
        let world = &trip.scene().world;
        if world.cradle.as_ref().unwrap().twin_asks().is_some() {
            return;
        }
        let is_right = show.at.x > world.hero.position.x;
        if (world.hero.facing > 0) == is_right {
            step(trip, !is_right);
        }
        trip.live(0.2);
    }
    panic!("он не подошёл");
}

fn hold(trip: &mut Trip, seat: usize) {
    let world = &mut trip.scene().world;
    if world.bag.count_of(toy(seat)) == 0 {
        let stack = mur_glitch_core::inventory::Stack::new(toy(seat), 1);
        world.bag.add(&world.catalog, stack);
    }
    world.bag.hold(toy(seat));
}

fn beside(trip: &mut Trip) {
    stand_by(trip, Host::Twin);
    trip.live(0.7);
}

#[test]
fn a_stranger_in_the_dark_gets_a_name() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = dreaming(&format!("twin-{device:?}"), device, 1);
        trip.live(1.);
        let scene = trip.scene();
        let show = scene.world.twin().unwrap();
        let pose = scene.draw_hero(&mut Canvas::default(), |_, _| {});
        let eyes = drawn(|sketch| scene.draw_twin_light(sketch, EVERYWHERE, &pose));
        assert!((2..=6).contains(&eyes.len()), "в темноте видно одни глаза");
        assert!(scene.twin_name().is_none());
        let body = drawn(|sketch| scene.draw_twin(sketch, EVERYWHERE, &pose));
        assert!(body.len() > 20, "а вблизи — целый котик");
        let far = Rect::new(show.at.x + 500., show.at.y, 100., 100.);
        assert!(drawn(|sketch| scene.draw_twin(sketch, far, &pose)).is_empty());

        befriend(&mut trip);
        trip.live(4.);
        trip.scene().world.bag.selected = 9;
        beside(&mut trip);
        assert_eq!(trip.scene().plate_words().unwrap().0, ["E - поговорить"]);
        hold(&mut trip, 5);
        assert_eq!(
            trip.scene().plate_words().unwrap().0,
            ["E - дать слог «Ля»"]
        );
        trip.press(Action::Use);
        trip.live(0.7);
        hold(&mut trip, 4);
        trip.press(Action::Use);
        trip.live(0.2);
        let name = title(&[SCALE[5], SCALE[4]]);
        assert!(trip.said(&words::told(&name)));
        let scene = trip.scene();
        assert_eq!(scene.twin_name(), Some(name));
        let lit = drawn(|sketch| scene.draw_twin_light(sketch, EVERYWHERE, &pose));
        assert!(lit.len() > 20, "с именем он светится весь");
        // Имя над головой уступает место облачку.
        let tag = |trip: &mut Trip| {
            let scene = trip.scene();
            drawn(|sketch| scene.draw_twin_words(sketch, EVERYWHERE)).len()
        };
        assert_eq!(tag(&mut trip), 0);
        trip.live(7.);
        assert!(tag(&mut trip) > 0);
    }
}

/// Дома ночью он говорит облачком, и его слова читают вслух его голосом.
#[test]
fn at_home_his_words_are_read_aloud() {
    let mut trip = at_night("twin-aloud", Device::Keys, 14);
    trip.read_aloud();
    let heard: Vec<String> = trip
        .listen()
        .into_iter()
        .chain({
            trip.live(8.);
            trip.listen()
        })
        .map(|speech| speech.text)
        .collect();
    let said = heard.iter().any(|line| line.contains("похожу хвостиком"));
    assert!(said, "{heard:?}");
}

/// Ночь дома, а у двойника уже есть имя.
fn at_night(name: &str, device: Device, day: i64) -> Trip {
    let mut trip = Trip::new(name, device);
    let player = worlds::player(&trip.app.profile, device);
    let mut world = home(player, false);
    world.echo.song.visited = true;
    assert!(world.echo.song.name_twin(&[SCALE[5], SCALE[4]]));
    (world.clock.day, world.clock.time) = (day, NIGHT_START + 0.02);
    trip.app.start_world(world, None);
    trip
}

#[test]
fn the_twin_speaks_every_language() {
    let name = title(&[SCALE[5], SCALE[4]]);
    let plain = [
        words::SCARED,
        words::HELLO,
        words::DAWN,
        "Кто там, в темноте?",
        "Кто-то стоит на краю поляны. И он похож на тебя!",
        "Отвернись от него",
        "Он боится, когда на него смотрят, и прячется",
        "Придумай двойнику имя",
        "Возьми в лапу поющий кубик и нажми E рядом с ним",
        "Так уже зовут двойника",
        "Он зевает: одна сказка — и уснёт",
        "Котёнку снится кто-то без имени. Вечером попроси у него сказку",
        "Котёнку снится кто-то без имени. Стемнеет — и он придёт",
        "P.S. Это уже я, «{двойник}»! Теперь у меня своё имя и свой карандаш. Спасибо!",
    ];
    let plain = plain.into_iter().chain(words::MUMBLES);
    let plain = plain.chain(words::ASKS).chain(words::TALK);
    let mut lines: Vec<String> = plain.map(String::from).collect();
    lines.extend([words::first("Ля"), words::taken(&name), words::named(&name)]);
    lines.extend([words::told(&name), words::pencil(&name), words::mine(&name)]);
    lines.push(words::glad(&name));
    lines.extend((0..4).map(|night| words::visits(&name, night)));
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in &lines {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).shown(line).into_owned();
            if is_russian(&shown.replace("{двойник}", "")) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test twin_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn twin_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for device in [Device::Keys, Device::Touch] {
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}-{device:?}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = dreaming(&format!("twin-frames-{device:?}"), device, 3);
        trip.live(1.2);
        save("0-eyes", &mut trip);
        // Бежим к нему, и он прячется.
        let is_right = twin(&mut trip).unwrap().at.x > trip.scene().world.hero.position.x;
        let way = if is_right {
            Action::Right
        } else {
            Action::Left
        };
        trip.app.key(way, true);
        for _ in 0..200 {
            trip.live(0.05);
            if trip.scene().world.cradle.as_ref().unwrap().twin_is_shy() {
                break;
            }
        }
        trip.app.key(way, false);
        trip.live(0.15);
        save("1-scared", &mut trip);
        trip.live(2.);
        save("2-other-side", &mut trip);
        // Теперь он справа от того, кто смотрел влево: смотрим на него, а потом отворачиваемся.
        step(&mut trip, !is_right);
        trip.live(1.);
        save("2-stares", &mut trip);
        step(&mut trip, is_right);
        trip.live(1.6);
        save("2-tiptoes", &mut trip);
        befriend(&mut trip);
        trip.live(0.4);
        save("3-hello", &mut trip);
        trip.live(4.);
        trip.scene().world.bag.selected = 9;
        beside(&mut trip);
        trip.press(Action::Use);
        trip.live(0.5);
        save("4-asks", &mut trip);
        trip.live(6.);
        hold(&mut trip, 5);
        beside(&mut trip);
        save("5-cube", &mut trip);
        trip.press(Action::Use);
        trip.live(0.5);
        save("6-first", &mut trip);
        hold(&mut trip, 4);
        trip.live(0.4);
        trip.press(Action::Use);
        trip.live(0.6);
        save("7-named", &mut trip);
        trip.live(7.);
        save("8-goes", &mut trip);
        for _ in 0..80 {
            trip.live(0.25);
            let speech = trip.scene().world.cradle.as_ref().unwrap().speech();
            if speech.is_some_and(|(who, _)| matches!(who, Host::Seat(_))) {
                break;
            }
        }
        stand_by(&mut trip, Host::Twin);
        trip.live(0.6);
        save("9-pencil", &mut trip);

        let mut trip = at_night(&format!("twin-home-frames-{device:?}"), device, 1);
        trip.live(8.);
        save("a-night", &mut trip);
        trip.live(8.);
        let x = trip.scene().world.hero.position.x - 70.;
        trip.scene().world.hero.position.x = x;
        trip.live(2.5);
        save("b-visits", &mut trip);
        trip.scene().world.clock.time = 0.3;
        trip.live(0.5);
        save("c-dawn", &mut trip);
    }
}
