//! Зов на телефон: включили — спросили разрешение, свернули игру — поставили уведомление, вернулись — сняли. Звучит оно
//! словами игрока и не о чужом.
use super::*;
use crate::{scene::Trip, Device};
use mur_glitch_core::{
    catalog::{Item, Machine},
    godot::ConfigFile,
    world::{Work, Worm},
    worldgen::Cell,
};
use std::fs;

const EIGHT_HOURS: i64 = 8 * 3600;
/// Кнопки главного меню.
const FREE: (i32, i32) = (384, 268);
const SETTINGS: (i32, i32) = (62, 279);

/// Телефон, который умеет звать. Игра открыта на главном меню.
fn phone(name: &str) -> Trip {
    let mut trip = Trip::new(&format!("calls-{name}"), Device::Touch);
    trip.app.calls = Some(Calls::open(&trip.app));
    trip
}

/// Новый мир, в нём нора с червём, кормушка на пять яблок и ящик. И он уже записан.
fn farm(trip: &mut Trip) {
    trip.tap(FREE);
    let world = trip.scene().world_mut_for_tests();
    for (kind, x) in [
        (Machine::WormBurrow, 200),
        (Machine::WormFeeder, 202),
        (Machine::RequestBox, 198),
    ] {
        world.build(kind, Cell { x, y: 12 }).unwrap();
    }
    for building in &mut world.buildings {
        match &mut building.work {
            Work::Burrow(home) => home.worm = Some(Worm::new(0)),
            Work::Feeder(feeder) => feeder.stock = vec![Item::APPLE; 5],
            _ => {}
        }
    }
    trip.app.save_world();
}

/// Свернуть игру. Ответ — что она попросила у телефона.
fn hide(trip: &mut Trip) -> Option<Errand> {
    trip.app.pause().unwrap();
    trip.app.asks_bell()
}

fn rings(errand: Option<Errand>) -> (i64, String) {
    match errand {
        Some(Errand::Ring { at, words, .. }) => (at, words),
        other => panic!("{other:?}"),
    }
}

#[test]
fn the_phone_rings_about_the_farm_and_hushes_when_the_cat_is_back() {
    let mut trip = phone("ring");
    farm(&mut trip);
    assert_eq!(hide(&mut trip), None, "зов выключен, пока его не включили");
    trip.app.shown();
    assert!(trip.app.switch_calls(true));
    assert_eq!(trip.app.asks_bell(), Some(Errand::Ask));

    let now = worlds::unix_now();
    let (at, words) = rings(hide(&mut trip));
    assert!((now + EIGHT_HOURS..now + 3 * 86_400).contains(&at));
    assert_eq!(words, "Буся сходил в 5 рейсов и ждёт лакомств.");
    // Игру могли закрыть совсем: что поставлено, помнит профиль.
    let kept = worlds::calls(&trip.app.worlds, None);
    assert_eq!(kept.plan.as_ref().map(|call| call.at), Some(at));
    trip.app.calls = Some(Calls::open(&trip.app));
    trip.app.shown();
    assert_eq!(trip.app.asks_bell(), Some(Errand::Hush));
    assert_eq!(trip.app.calls.as_ref().unwrap().memory.told.len(), 0);

    // Вернулся после зова: о том же второй раз не зовём.
    rings(hide(&mut trip));
    let calls = trip.app.calls.as_mut().unwrap();
    calls.memory.plan.as_mut().unwrap().at = now - 60;
    trip.app.shown();
    assert_eq!(trip.app.asks_bell(), Some(Errand::Hush));
    assert_eq!(hide(&mut trip), None);
    trip.app.shown();
    assert_eq!(trip.app.asks_bell(), None, "снимать нечего");
}

#[test]
fn the_phone_rings_from_the_menu_too_but_only_about_a_saved_world_of_ones_own() {
    let mut trip = phone("menu");
    farm(&mut trip);
    trip.app.leave();
    assert!(trip.app.scene.is_none());
    // Включили уже в меню, когда вышли из мира.
    assert!(trip.app.switch_calls(true));
    trip.app.asks_bell();
    let (_, words) = rings(hide(&mut trip));
    assert!(words.starts_with("Буся "), "{words}");
    trip.app.shown();
    trip.app.asks_bell();
    // Открыли другой мир — о прежнем уже не зовём. А мир, где только погуляли, не записан и без игрока не живёт.
    trip.tap(FREE);
    assert_eq!(hide(&mut trip), None);
    trip.app.leave();
    assert_eq!(hide(&mut trip), None);
}

#[test]
fn the_card_asks_once_and_the_settings_change_the_answer() {
    let mut trip = phone("ask");
    farm(&mut trip);
    let home = trip.scene().world_mut_for_tests().come_back(2880., false);
    let home = home.unwrap();
    let question = trip.app.call_question(&home).unwrap();
    assert_eq!(question, "Позвать тебя, когда Буся вернётся из рейсов?");
    trip.scene().greet(&home, Some(question));
    trip.click("Не звать");
    assert_eq!(trip.app.asks_bell(), Some(Errand::Hush));
    assert_eq!(trip.app.call_question(&home), None, "второй раз не спросит");
    // На компьютере спрашивать не о чем.
    trip.app.calls = None;
    assert_eq!(trip.app.call_question(&home), None);

    trip.app.calls = Some(Calls::open(&trip.app));
    trip.app.leave();
    trip.tap(SETTINGS);
    // Кнопка «Звать на телефон» — в нижнем ряду, между «Читать вслух» и «Назад».
    trip.tap((260, 324));
    assert_eq!(trip.app.is_called(), Some(true));
    assert_eq!(trip.app.asks_bell(), Some(Errand::Ask));
    // Телефон запретил — выключатель честно говорит «нет».
    trip.app.bell_allowed(true);
    assert_eq!(trip.app.is_called(), Some(true));
    trip.app.bell_allowed(false);
    assert_eq!(trip.app.is_called(), Some(false));
    assert!(!worlds::calls(&trip.app.worlds, None).is_on);
}

#[test]
fn the_words_are_in_the_players_language() {
    let deed = |event, who| Deed {
        event,
        key: String::new(),
        who,
        trips: 2,
    };
    let call = |event, text, more: usize| Call {
        at: 0,
        event,
        text,
        keys: vec![String::new(); 1 + more],
    };
    let say =
        |lang, event, who, text, more| words(lang, &call(event, text, more), &deed(event, who));
    let russian = Lang::default();
    assert_eq!(
        say(russian, Event::Treats, "Буся", 0, 2),
        "Буся сходил в 2 рейса и ждёт лакомств. И ещё 2 дела ждут."
    );
    assert_eq!(
        say(russian, Event::Bloom, "", 1, 1),
        "Росток света раскрылся: лепестки готовы. И ещё 1 дело ждёт."
    );
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for event in Event::ALL {
            for text in 0..TEXTS {
                for more in 0..3 {
                    let line = say(lang, event, "Буся", text, more);
                    let whole = !is_russian(&line) && !line.contains(['{', '#', '|']);
                    assert!(whole, "{code}: {line}");
                }
            }
        }
        for line in [DENIED, "Зов хозяйства", "Когда твоё дело ждёт тебя"]
        {
            assert!(!is_russian(lang.text(line)), "{code}: {line}");
        }
    }
}

#[test]
fn the_choice_made_in_the_godot_version_stays() {
    let mut trip = phone("godot");
    let godot = trip.folder.join("godot");
    let path = godot.join("Мур-Глитч/profile.cfg");
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(
        &path,
        "[calls]\non=true\nasked=true\ntold=[\"bloom:3:4:0\"]\n",
    )
    .unwrap();
    trip.app.saves = Some(godot);
    trip.app.calls = Some(Calls::open(&trip.app));
    assert_eq!(trip.app.is_called(), Some(true));
    assert!(trip.app.switch_calls(false));
    let kept = worlds::calls(&trip.app.worlds, trip.app.saves.as_deref());
    assert!(!kept.is_on && kept.told == ["bloom:3:4:0"]);
    let original = ConfigFile::parse(&fs::read(&path).unwrap()).unwrap();
    assert!(Memory::read(&original).is_on, "профиль Godot не тронут");
}
