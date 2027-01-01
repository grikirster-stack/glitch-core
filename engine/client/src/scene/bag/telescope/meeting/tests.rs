//! Весь путь через обычные органы управления, а не вызовы обработчика посадки.
use super::super::{
    answers::tests::{entry, lens, tap, PORTRAIT},
    NEWS,
};
use super::*;
use crate::{
    scene::{rocket::tests::PLAYER, Trip},
    tr::Lang,
    Action as Key, Button, Gamepad,
};
use mur_glitch_core::{
    catalog::balance::{NIGHT_END, NIGHT_START},
    echo::song::SCALE,
    telescope::meeting::PLACES,
    world::{save, GameWorld, Memo, Outcome, StoryStep},
};

fn state(trip: &mut Trip) -> &Meeting {
    &trip
        .scene()
        .lookout
        .as_ref()
        .unwrap()
        .meeting
        .as_ref()
        .unwrap()
        .state
}
fn controls(trip: &mut Trip) -> Page {
    let frame = trip.scene().shape;
    Page::new(frame, state(trip).x)
}
fn shot(trip: &mut Trip, name: &str) {
    trip.scene().settle();
    let (w, h) = trip.app.frame.size;
    let mut pixels = vec![0; (w * h) as usize];
    trip.app.render(&mut pixels);
    assert!(pixels.iter().any(|pixel| pixel & 0xffffff == title::GOLD));
    if let Some(dir) = std::env::var_os("MUR_MEETING_SHOTS") {
        let mut bytes = Vec::with_capacity(8 + pixels.len() * 3);
        bytes.extend((w as u32).to_le_bytes());
        bytes.extend((h as u32).to_le_bytes());
        for dot in pixels {
            bytes.extend_from_slice(&dot.to_be_bytes()[1..]);
        }
        std::fs::write(
            std::path::Path::new(&dir).join(format!("{name}.rgb")),
            bytes,
        )
        .unwrap();
    }
}
/// Из линзы — к голосам, а от них на поляну. Полёт начинается именно с кнопки внутри звёзд, а не с нажатия на
/// голос.
fn set_off(trip: &mut Trip) {
    let at = entry(trip);
    tap(trip, 0, at);
    let (w, h) = trip.app.frame.size;
    let [l, t, r, b] = trip.app.frame.insets;
    let column = ((w - l - r) / 2).min(h - t - b - 48 + 34);
    let board = (l + column / 2, t + 48 + (h - t - b - 48) / 2);
    tap(trip, 0, board);
    assert!(trip.scene().at_meeting());
}

#[test]
fn meeting_phone_can_choose_change_its_mind_and_plant_once_after_rotating() {
    let mut trip = lens("meeting-touch", Device::Touch, 0.85, 255);
    let route = trip.scene().world.destination();
    let bag = trip.scene().world.bag.slots.clone();
    set_off(&mut trip);
    let center = controls(&mut trip).action.middle();
    tap(&mut trip, 0, center);
    assert_eq!(
        state(&mut trip).chosen,
        None,
        "не проскакивает посадку корабля"
    );
    trip.live(2.3);
    shot(&mut trip, "01-phone");
    let at = controls(&mut trip).land.at(PLACES[3], -16.);
    tap(&mut trip, 0, (at.x as i32, at.y as i32));
    trip.live(0.8);
    assert_eq!(state(&mut trip).spot, Some(3));
    trip.app.fit(PORTRAIT);
    let button = controls(&mut trip).prev.middle();
    tap(&mut trip, 0, button);
    trip.live(1.2);
    assert_eq!(state(&mut trip).spot, Some(2));
    shot(&mut trip, "02-portrait");
    let center = controls(&mut trip).action.middle();
    tap(&mut trip, 0, center);
    tap(&mut trip, 0, center);
    assert_eq!(
        trip.scene().world.echo.song.gift,
        0,
        "на ходу сажать нельзя"
    );
    trip.live(1.3);
    assert_eq!(trip.scene().world.echo.song.gift, 0, "гряда ждёт согласия");
    tap(&mut trip, 0, center);
    assert_eq!(trip.scene().world.echo.song.gift, SCALE[2]);
    trip.live(9.);
    assert!(state(&mut trip).heard, "последние слова слышны и без дуэта");
    shot(&mut trip, "03-flower");
    let world = &mut trip.scene().world;
    assert_eq!(
        world.fulfil(Command::PlantMeetingSeed(SCALE[6])),
        Outcome::Is(false)
    );
    assert_eq!(world.echo.song.gift, SCALE[2]);
    assert_eq!(world.destination(), route);
    assert_eq!(world.bag.slots, bag);
    let loaded =
        GameWorld::open(save::decode(&save::encode(&world.save())).unwrap(), PLAYER).unwrap();
    assert_eq!(loaded.echo.song.gift, SCALE[2]);
    let back = controls(&mut trip).back.middle();
    tap(&mut trip, 0, back);
    assert!(!trip.scene().at_meeting());
    assert_eq!(trip.scene().lens_layer(), Some(true));
}

#[test]
fn meeting_keyboard_and_pad_keep_focus_and_back_out_without_sowing() {
    let mut trip = lens("meeting-pad", Device::Gamepad, 0.85, 255);
    trip.scene().lang = Lang::from_code("en");
    trip.push(Button::Up);
    trip.app.gamepad(Gamepad {
        buttons: Button::A.bit() | Button::Up.bit(),
        ..Default::default()
    });
    trip.live(2.3);
    assert!(trip.scene().at_meeting());
    assert_eq!(state(&mut trip).spot, None);
    trip.app.gamepad(Gamepad::default());
    trip.live(0.05);
    trip.push(Button::Right);
    trip.live(0.9);
    assert_eq!(state(&mut trip).spot, Some(3));
    trip.push(Button::A);
    trip.live(1.1);
    assert_eq!(state(&mut trip).spot, None);
    shot(&mut trip, "04-pad");
    trip.push(Button::B);
    assert_eq!(trip.scene().lens_layer(), Some(true));
    trip.push(Button::B);
    assert_eq!(trip.scene().lens_layer(), Some(false));
    assert_eq!(trip.scene().world.echo.song.gift, 0);
    trip.press(Key::Up);
    trip.press(Key::Up);
    assert!(trip.scene().at_meeting());
    trip.live(2.3);
    trip.app.select(6);
    trip.live(1.5);
    assert_eq!(state(&mut trip).spot, Some(6));
    trip.press(Key::Enter);
    trip.live(1.5);
    assert_eq!(trip.scene().world.echo.song.gift, 0);
    trip.press(Key::Use);
    assert_eq!(trip.scene().world.echo.song.gift, SCALE[6]);
}

/// Котик только сел на поляне, а уже рассвело, и мир записался. Семёрка ждёт, и семечко сажают утром: до следующей
/// ночи с ним не прогоняют.
#[test]
fn the_dawn_does_not_take_the_cat_away_from_the_seven() {
    let mut trip = lens("meeting-dawn", Device::Touch, 0.85, 255);
    (trip.app.file, trip.app.first_write) = (trip.app.worlds.join("dawn.mgw"), true);
    set_off(&mut trip);
    let scene = trip.scene();
    (scene.touched, scene.world.clock.time) = (true, NIGHT_END - 0.0001);
    trip.live(4.);
    assert!(!trip.scene().world.clock.is_night());
    assert!(trip.app.file.is_file(), "мир записан");
    assert!(trip.scene().at_meeting());
    // Выбрать гряду, дойти и посадить.
    let center = controls(&mut trip).action.middle();
    for _ in 0..3 {
        tap(&mut trip, 0, center);
        trip.live(2.);
    }
    assert_ne!(trip.scene().world.echo.song.gift, 0);
}

/// Карточка зовёт к линзе ещё засветло, а огоньки видно только ночью. Подождать просят словами, а стемнело — говорят
/// уже о них, и открывать линзу заново не нужно.
#[test]
fn before_dark_the_guide_waits_for_the_seven_with_the_cat() {
    let mut trip = lens("meeting-dusk", Device::Touch, NIGHT_START - 0.05, 255);
    let told = |trip: &mut Trip| {
        let lookout = trip.scene().lookout.as_ref().unwrap();
        lookout.told().unwrap_or_default().to_owned()
    };
    // Сперва — что нового на самой планете.
    assert_eq!(
        told(&mut trip),
        "Бип! У планеты ушки и хвост. Я не сломан: это кошка!"
    );
    trip.live(NEWS + 0.1);
    let waits = "Бип! Семь огоньков загорятся, как стемнеет. Я подожду с тобой.";
    assert_eq!(told(&mut trip), waits);
    trip.scene().world.clock.time = NIGHT_START;
    trip.live(0.1);
    let lights = "Бип! Новые огоньки в небе: 7 из 7. Первая семёрка на связи.";
    assert_eq!(told(&mut trip), lights);
}

/// Что сделали в линзе, узнаёт и «Запись прогона»: каждый шаг истории — один раз, пока линзу не откроют заново.
#[test]
fn the_record_learns_what_was_done_in_the_lens() {
    let mut trip = lens("lens-record", Device::Keys, 0.85, 255);
    let news = |trip: &mut Trip| {
        trip.scene().mark_lens();
        let memos = trip.scene().world.take_memos().into_iter();
        let steps = memos.filter_map(|memo| match memo {
            Memo::Story(step) => Some(step),
            _ => None,
        });
        steps.collect::<Vec<_>>()
    };
    let say = |trip: &mut Trip, voices: &[usize]| {
        for &voice in voices {
            trip.app.select(voice);
        }
    };
    let at = entry(&mut trip);
    tap(&mut trip, 0, at);
    assert_eq!(news(&mut trip), []);
    say(&mut trip, &[1, 0]);
    assert_eq!(news(&mut trip), [], "имя ещё не допели");
    say(&mut trip, &[1]);
    assert_eq!(news(&mut trip), [StoryStep::AnswerBack]);
    say(&mut trip, &[0, 0]);
    for voice in 2..7 {
        say(&mut trip, &[voice, voice - 1, voice]);
    }
    trip.live(2.3);
    assert_eq!(news(&mut trip), [StoryStep::AnswerWave]);
    trip.press(Key::Up);
    assert!(trip.scene().at_meeting());
    assert_eq!(news(&mut trip), [], "котик ещё летит");
    trip.live(2.3);
    assert_eq!(news(&mut trip), [StoryStep::MeetingPlace]);
    trip.live(1.);
    assert_eq!(news(&mut trip), []);
}

#[test]
fn meeting_is_gated_and_the_playtest_save_opens_at_the_observatory() {
    let mut trip = lens("meeting-gate", Device::Keys, 0.85, 127);
    let scene = trip.scene();
    scene.try_answers(true);
    scene.open_meeting();
    assert!(
        !scene.at_meeting(),
        "имена без ответа котёнка ещё не дают посадки"
    );
    let w = &mut scene.world;
    assert_eq!(
        w.fulfil(Command::PlantMeetingSeed(SCALE[0])),
        Outcome::Is(false)
    );
    w.rainbow.heard = 255;
    assert_eq!(w.fulfil(Command::PlantMeetingSeed(0)), Outcome::Is(false));
    // Это обычное сохранение; импорт должен дать самостоятельный мир, не затронув текущий слот.
    let mut game =
        GameWorld::open(save::decode(&save::encode(&w.save())).unwrap(), PLAYER).unwrap();
    let stars = game
        .land
        .houses
        .iter()
        .find(|lot| lot.house.kind == mur_glitch_core::worldgen::house::Kind::Stars)
        .unwrap();
    let door = Vec2::new(
        f64::from(stars.cell.x * 16) + stars.house.door + 11.,
        f64::from(stars.cell.y * 16 - 16),
    );
    game.title = "Точка сбора — игровой тест".into();
    game.sower.nick = "Кнопа".into();
    game.clock.time = 0.82;
    game.voyage.siege.fuels = false;
    game.hero.teleport(door);
    let bytes = save::encode(&game.save());
    let mut ready = GameWorld::open(save::decode(&bytes).unwrap(), PLAYER).unwrap();
    assert!(ready.room().is_none() && ready.can_visit_meeting());
    assert!(ready.hero.position.distance_to(door) < 2.);
    assert_eq!(
        ready.fulfil(Command::PlantMeetingSeed(SCALE[0])),
        Outcome::Is(false),
        "с улицы нельзя сажать"
    );
    assert_eq!(ready.echo.song.gift, 0);
    // Принять ровно эти байты на экране «Наши миры» и пройти через настоящую дверь.
    let mut player = Trip::new("meeting-import", Device::Keys);
    player.app.receive(&bytes, "Meeting.mgw");
    player.press(Key::Enter);
    player.live(0.2);
    assert!(player.scene().world.can_visit_meeting());
    player.press(Key::Use);
    assert_eq!(
        player.scene().world.visited().unwrap().kind,
        mur_glitch_core::worldgen::house::Kind::Stars
    );
    crate::scene::indoors::tests::approach(
        player.scene(),
        mur_glitch_core::room::Fixture::Telescope,
    );
    player.press(Key::Use);
    player.press(Key::Up);
    player.press(Key::Up);
    assert!(player.scene().at_meeting());
    if let Some(path) = std::env::var_os("MUR_MEETING_SAVE") {
        std::fs::write(path, bytes).unwrap();
    }
}

/// Посадил семечко — в альбоме снимок поляны: все семеро, роща и котик, без кнопок и слов. А посадил друг у своего
/// телескопа — у него и снимок.
#[test]
fn the_seven_pose_for_the_album() {
    let gather = |name: &str| {
        let mut trip = lens(name, Device::Touch, 0.85, 255);
        // Площадка котолёта для сверок молчит, как Godot.
        trip.scene().world.bell_only = false;
        trip.live(0.5);
        trip
    };
    let mut trip = gather("meeting-album");
    set_off(&mut trip);
    trip.live(2.4);
    let center = controls(&mut trip).action.middle();
    for _ in 0..3 {
        tap(&mut trip, 0, center);
        trip.live(2.);
    }
    assert_ne!(trip.scene().world.echo.song.gift, 0, "посажено");
    trip.live(1.);
    let snap = trip.scene().album.borrow_mut().snap(0);
    let snap = snap.expect("снимок поляны");
    assert_eq!(snap.words, "Точка сбора: все на месте!");
    assert_eq!((snap.wide, snap.dots.len()), (414, 414 * 196));
    let colors: std::collections::BTreeSet<_> = snap.dots.iter().collect();
    assert!(colors.len() > 60, "{}", colors.len());
    if let Some(folder) = std::env::var_os("MUR_FRAMES") {
        trip.scene().open_album();
        let (dots, (wide, tall)) = (trip.scene().shot(), trip.scene().shape.size);
        let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        let name = format!("phone_meeting_0-{wide}x{tall}.bgra");
        std::fs::write(std::path::Path::new(&folder).join(name), bytes).unwrap();
    }

    let mut trip = gather("meeting-friend");
    assert!(trip.scene().world.echo.song.plant(SCALE[1]));
    trip.live(3.);
    assert_eq!(trip.scene().album.borrow().count(), 0);
}
