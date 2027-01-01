//! Итог главы: что ложится в профиль, что слушается нажатий и куда ведут кнопки, когда рядом друзья.
use super::*;
use crate::{
    scene::{
        party::tests::{said, Duo},
        Trip,
    },
    worlds::flights,
    Action, Button, Device,
};
use mur_glitch_core::{
    campaign::{Cargo, Device as Console, Dial, Station},
    terrain::Biome,
    world::{Command, Stop},
};
use std::collections::{BTreeSet, VecDeque};

/// Сколько звёзд прибавилось к лучшему результату главы.
fn fresh(scene: &Scene) -> u8 {
    match &scene.story.finale.as_ref().expect("итог").about {
        About::Chapter(passed) => passed.fresh,
        About::Life(_) | About::Opening(_) => panic!("это не итог главы"),
    }
}

/// Кнопки итога по порядку.
fn buttons(scene: &Scene) -> Vec<Choice> {
    let finale = scene.story.finale.as_ref().expect("итог");
    let choices = scene.choices(finale).into_iter();
    choices.map(|(choice, _)| choice).collect()
}

#[test]
fn the_journal_survives_until_the_result_is_written() {
    let mut trip = Trip::new("win-retry", Device::Keys);
    trip.app.begin_flight(Chapter::Cargo);
    trip.live(0.1);
    trip.scene().touched = true;
    trip.app.store().unwrap();
    let own = trip.app.worlds.clone();
    let journal = flights::path(&own, Chapter::Cargo);
    assert!(journal.is_file());
    let purse = || crate::worlds::purse(&own, &crate::worlds::profile(&own, None)).fish;
    let before = purse();
    let busy = own.join("settings.tmp");
    std::fs::create_dir(&busy).unwrap();
    trip.finish();
    assert!(trip.app.pending_pass);
    assert_eq!(purse(), before);
    assert!(!crate::worlds::profile(&own, None).has_passed(Chapter::Cargo));
    // До итога игра ещё записывает последние дела. Журнал должен
    // открываться на последнем этапе даже после перезапуска клиента.
    let player = crate::worlds::player(&trip.app.profile, Device::Keys);
    let (saved, _) = flights::resume(&own, Chapter::Cargo, player);
    let mission = saved.unwrap().mission.unwrap();
    assert_eq!(mission.stage + 1, Chapter::Cargo.book().episodes.len());
    assert!(trip.app.version.as_ref().unwrap().unchanged(&journal));
    // Сразу идём дальше, без сворачивания, которое само записало бы кошелёк.
    trip.live(1.5);
    trip.press(Action::Enter);
    assert!(trip.scene().has_finale());
    assert_eq!(purse(), before);
    std::fs::remove_dir(&busy).unwrap();
    trip.press(Action::Enter);
    let next = trip.scene().world.mission.as_ref().unwrap();
    assert_eq!(next.chapter, Chapter::Launch);
    assert!(crate::worlds::profile(&own, None).has_passed(Chapter::Cargo));
    assert!(purse() > before);
    assert!(!journal.exists());
}

#[test]
fn a_win_is_written_at_once_and_leads_on() {
    let mut trip = Trip::new("win", Device::Keys);
    trip.app.begin_flight(Chapter::Cargo);
    trip.scene().world.deaths = 1;
    trip.scene().world.mission.as_mut().unwrap().cargo = Cargo::Light;
    trip.live(0.1);
    trip.finish();
    assert!(trip.scene().has_finale() && trip.scene().is_still());
    let own = trip.app.worlds.clone();
    assert!(
        !flights::path(&own, Chapter::Cargo).exists(),
        "журнал больше не нужен"
    );
    // Другой запуск игры узнаёт об этом с диска.
    let profile = crate::worlds::profile(&own, None);
    assert!(profile.has_passed(Chapter::Cargo));
    assert_eq!(profile.laurels(), [0, 0, 2, 0, 0, 0]);
    assert_eq!(profile.cargo, Cargo::Light);
    assert_eq!(crate::worlds::purse(&own, &profile).fish, Some(10));

    // Первую секунду кнопки молчат: нажатие было ещё миру. А Esc решать за игрока не берётся.
    trip.press(Action::Enter);
    assert!(trip.scene().has_finale());
    trip.live(1.5);
    trip.press(Action::Close);
    assert!(trip.scene().has_finale() && !trip.scene().is_paused());
    assert_eq!(
        buttons(trip.scene()),
        [Choice::Next(Chapter::Launch), Choice::Again, Choice::Leave]
    );
    trip.press(Action::Enter);
    let mission = trip.scene().world.mission.as_ref().unwrap();
    assert_eq!((mission.chapter, mission.stage), (Chapter::Launch, 0));
    // Ящик, который выбрали в главе 3, летит и в главу 4.
    assert_eq!(mission.cargo, Cargo::Light);
}

/// Какие кнопки доведут прибор до дела.
fn solution(device: Console) -> Vec<usize> {
    let mut seen = BTreeSet::new();
    let mut ways = VecDeque::from([(Dial::default(), Vec::new())]);
    while let Some((dial, way)) = ways.pop_front() {
        for button in 0..device.options().len() {
            let (mut next, mut way) = (dial.clone(), way.clone());
            way.push(button);
            if next.press(device, button) {
                return way;
            }
            if seen.insert(format!("{:?}", next.hands)) {
                ways.push_back((next, way));
            }
        }
    }
    panic!("прибор {device:?} не решается");
}

/// Последнее дело главы — кнопка в окне станции: итог открывается так же, как после дела в самом мире.
#[test]
fn the_last_press_in_a_window_opens_the_totals() {
    for (chapter, last) in [
        (Chapter::Postcard, Station::Scope),
        (Chapter::Radio, Station::Manifest),
        (Chapter::Cargo, Station::Hull),
        (Chapter::Snow, Station::Reply),
        (Chapter::Mine, Station::Bell),
    ] {
        let mut trip = Trip::new(&format!("last-{}", chapter.id()), Device::Keys);
        trip.app.begin_flight(chapter);
        trip.live(0.1);
        let episodes = chapter.book().episodes;
        let tasks = episodes.last().unwrap().tasks.iter();
        let done: Vec<_> = tasks
            .map(|task| task[0])
            .filter(|&task| task != last)
            .collect();
        trip.skip_to(episodes.len() - 1, &done);
        trip.come(last);
        let stop = Stop::Station(last);
        trip.scene().open_station(stop);
        let device = trip.scene().world.mission.as_ref().unwrap().device(stop);
        for button in solution(device) {
            let scene = trip.scene();
            assert!(!scene.has_finale(), "{chapter:?}");
            let mission = scene.world.mission.as_ref().unwrap();
            scene.ask(Command::Operate {
                stop,
                button,
                version: mission.version(stop),
                stage: mission.stage,
            });
        }
        assert!(trip.scene().has_finale(), "{chapter:?}");
        assert!(trip.scene().station.is_none(), "{chapter:?}");
        trip.live(0.1);
        assert!(trip.has(last) && !trip.app.pending_pass, "{chapter:?}");
        let laurels = crate::worlds::profile(&trip.app.worlds, None).laurels();
        assert_eq!(laurels[chapter as usize], 3, "{chapter:?}");
    }
}

#[test]
fn a_frame_and_a_finger_choose_what_is_next() {
    let mut trip = Trip::new("choose", Device::Touch);
    trip.app.begin_flight(Chapter::Postcard);
    trip.live(0.1);
    trip.finish();
    trip.live(1.5);
    let scene = trip.scene();
    let finale = scene.story.finale.as_ref().unwrap();
    let places = scene.choices(finale);
    for (i, (_, [x, y, wide, tall])) in places.iter().enumerate() {
        assert!(*x >= 0 && x + wide <= STAGE.size.0 && y + tall <= STAGE.size.1);
        assert!(*tall >= 40, "под палец");
        let after = places.get(i + 1).map_or(STAGE.size.0, |(_, area)| area[0]);
        assert!(x + wide < after);
    }
    // Геймпад: вправо до «Ещё раз».
    trip.push(Button::Right);
    trip.push(Button::Right);
    trip.push(Button::A);
    let mission = trip.scene().world.mission.as_ref().unwrap();
    assert_eq!(
        (mission.chapter, mission.found.len()),
        (Chapter::Postcard, 0)
    );

    // Рекорд уже есть, и рыбок за него больше не дают.
    trip.live(0.1);
    trip.finish();
    trip.live(1.5);
    assert_eq!(trip.scene().world.purse.fish, Some(15));
    let scene = trip.scene();
    let finale = scene.story.finale.as_ref().unwrap();
    assert_eq!(fresh(scene), 0);
    let (_, [x, y, wide, tall]) = scene.choices(finale)[2];
    trip.tap((x + wide / 2, y + tall / 2));
    assert!(trip.app.in_menu());
}

/// Глава 4 кончается в другом краю: котолёт уносит туда и котика, и саму главу.
#[test]
fn the_rocket_carries_the_fourth_chapter_to_the_snow() {
    let mut trip = Trip::new("rocket", Device::Keys);
    trip.app.begin_flight(Chapter::Launch);
    trip.live(0.1);
    trip.skip_to(3, &[]);
    let world = trip.scene().map_to_save();
    let rocket = world.voyage.rocket.as_mut().unwrap();
    (rocket.build, rocket.fuel) = (1., 1.);
    world.hero.indoors = true;
    world.voyage.countdown = Some(0.5);
    trip.live(1.5);
    assert!(trip.scene().world.voyage.flight.is_some());
    // Свернули посреди полёта: журнал записался, а котолёт летит дальше.
    trip.app.lost_focus().unwrap();
    let own = trip.app.worlds.clone();
    assert!(flights::path(&own, Chapter::Launch).is_file());
    trip.live(8.);
    let scene = trip.scene();
    assert_eq!(scene.world.land.biome, Biome::Snow);
    assert!(scene.has_finale(), "{}", trip.app.summary());
    assert!(!flights::path(&own, Chapter::Launch).exists());
    assert!(crate::worlds::profile(&own, None).has_passed(Chapter::Launch));
    trip.live(1.5);
    trip.press(Action::Enter);
    let state = trip.app.summary();
    assert!(
        state.contains(" biome=1 ") && state.contains(" chapter=5 "),
        "{state}"
    );
}

/// На сигнал маяка отвечают снизу — и следующая глава ведёт туда. А после неё звенит ещё и колокольчик фонарщика, и можно
/// остаться на планете.
#[test]
fn after_the_snow_someone_knocks_and_the_planet_stays() {
    use Sound::{KnockDeep, KnockDing, KnockDong, KnockPurr};
    let mut trip = Trip::new("knock", Device::Keys);
    let listen = |trip: &mut Trip, chapter: Chapter| -> Vec<Sound> {
        trip.app.begin_flight(chapter);
        trip.live(0.1);
        trip.finish();
        trip.scene().cues.clear();
        let mut heard = Vec::new();
        for _ in 0..240 {
            // Клиент забирает звуки в тот же шаг, поэтому шагаем сценой.
            let scene = trip.scene();
            scene.step(|_| false, crate::scene::Press::default());
            heard.extend(scene.cues.drain(..).map(|cue| cue.sound));
        }
        heard.retain(|sound| matches!(sound, KnockDing | KnockDong | KnockDeep | KnockPurr));
        heard
    };
    let knocks = listen(&mut trip, Chapter::Snow);
    assert_eq!(knocks, [KnockDeep, KnockDeep, KnockPurr]);
    let choices = [Choice::Next(Chapter::Mine), Choice::Again, Choice::Leave];
    assert_eq!(buttons(trip.scene()), choices);

    let knocks = listen(&mut trip, Chapter::Mine);
    let [short, long] = [[KnockDing, KnockDeep], [KnockDong, KnockPurr]];
    assert_eq!(knocks, [short, short, long].concat());
    let choices = [Choice::Stay, Choice::Again, Choice::Leave];
    assert_eq!(buttons(trip.scene()), choices);
    trip.press(Action::Enter);
    assert!(!trip.scene().has_finale() && !trip.scene().is_still());
    // Глава пройдена, и её мир больше не пишется.
    trip.app.quick_save();
    let own = trip.app.worlds.clone();
    assert!(!flights::path(&own, Chapter::Mine).exists());
    trip.app.leave();
    assert!(trip.app.in_menu() && trip.app.own.is_empty());
}

#[test]
fn friends_win_together_and_each_keeps_own_stars() {
    let mut duo = Duo::with("story", |host| host.app.begin_flight(Chapter::Postcard));
    assert!(said(&mut duo.guest, "Глава 1"));
    assert!(!said(&mut duo.guest, "Котолёт возит"));
    let table = Station::Table;
    let place = |player: &mut crate::scene::party::tests::Player| {
        let world = &player.scene().world;
        world
            .stop_place(mur_glitch_core::world::Stop::Station(table))
            .unwrap()
    };
    // Гость разговаривает с Бабушкой, а стрелка у обоих переходит дальше.
    let at = place(&mut duo.host).offset(0., -3.);
    let host = &mut duo.host.scene().world;
    host.pass_turn(1);
    host.hero.teleport(at);
    host.pass_turn(0);
    duo.live(90);
    let stop = mur_glitch_core::world::Stop::Station(table);
    duo.guest.scene().open_station(stop);
    duo.guest.press(Action::Enter);
    duo.live(20);
    for player in [&mut duo.host, &mut duo.guest] {
        let mission = player.scene().world.mission.as_ref().unwrap();
        assert!(mission.has(table));
        assert!(player.scene().station.is_none());
    }
    // Последнее дело сделано у хозяина, и мир присылает победу обоим.
    let host = duo.host.scene();
    let mission = host.world.mission.as_mut().unwrap();
    let episodes = mission.chapter.book().episodes;
    mission.stage = episodes.len() - 1;
    mission.found = vec![Station::Scope];
    host.world.pass_turn(1);
    host.world.deaths = 1;
    host.world.pass_turn(0);
    // Мир изменили мимо ходов, поэтому гость увидит победу в починенном мире.
    duo.live(900);
    let stars = |player: &mut crate::scene::party::tests::Player| {
        let own = player.app.worlds.clone();
        crate::worlds::profile(&own, None).laurels()[0]
    };
    assert_eq!((stars(&mut duo.host), stars(&mut duo.guest)), (3, 2));
    for player in [&mut duo.host, &mut duo.guest] {
        assert_eq!(buttons(player.scene()), [Choice::Stay, Choice::Leave]);
        // С друзьями мир под итогом не стоит.
        assert!(!player.scene().is_still());
    }
    assert_eq!(duo.host.scene().world.land.biome, Biome::Meadow);
    duo.live(60);
    duo.guest.press(Action::Enter);
    assert!(!duo.guest.scene().has_finale());
    assert!(said(&mut duo.guest, "Следующую начинает"));
}
