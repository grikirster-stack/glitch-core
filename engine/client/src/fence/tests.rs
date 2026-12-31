//! Мир ломается посреди шага, а игра не закрывается: котик стоит там же, с теми же вещами.
use super::*;
use crate::{scene::Trip, Action, Device, Page};
use mur_glitch_core::{campaign::Chapter, catalog::Tile, terrain::Biome, world::Pace};

/// Новая игра под оградой. Котик постоял, поставил блок и выбросил одну вещь.
fn begin(name: &str, device: Device) -> Trip {
    let mut trip = Trip::new(name, device);
    trip.app.has_fence = true;
    trip.app.page = Some(Page::new(31337, Biome::Meadow));
    trip.app.enter(None);
    trip.live(1.);
    let camp = trip.scene().world().land.camp;
    let world = trip.scene().world_mut_for_tests();
    world.set_tile(camp.x + 3, camp.y - 9, Tile::PLANKS.0);
    trip.scene().touched = true;
    trip
}

fn has_block(trip: &mut Trip) -> bool {
    let world = trip.scene().world();
    let camp = world.land.camp;
    Tile(world.cells.tile(camp.x + 3, camp.y - 9)) == Tile::PLANKS
}

fn break_step(trip: &mut Trip) {
    trip.scene().breaks.0 = true;
    trip.live(0.05);
    draw(trip);
}

/// Кадр прямо сейчас, как в настоящем окне: и сразу после падения.
fn draw(trip: &mut Trip) {
    let (wide, tall) = trip.app.canvas();
    let mut pixels = vec![0; wide * tall];
    trip.app.render(&mut pixels);
    assert!(!trip.app.torn.get());
}

fn break_frame(trip: &mut Trip) {
    trip.scene().breaks.1.set(true);
    let (wide, tall) = trip.app.canvas();
    let mut pixels = vec![0; wide * tall];
    trip.app.render(&mut pixels);
    assert!(trip.app.torn.get());
    trip.live(0.05);
    draw(trip);
}

#[test]
fn a_broken_world_stands_up_and_nothing_is_lost() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = begin(&format!("fence-{device:?}"), device);
        trip.live(1.);
        let world = trip.scene().world();
        let (at, bag) = (world.hero.position, world.bag.clone());
        let (time, purse) = (world.clock.time, world.purse.fish);
        break_step(&mut trip);
        assert!(trip.said(STUMBLED) && has_block(&mut trip));
        let world = trip.scene().world();
        assert!(world.hero.position.distance_to(at) < 4. && world.bag == bag);
        assert!(world.clock.time >= time && world.purse.fish == purse);
        // Дальше мир живёт и пишется, как всегда.
        trip.app.key(Action::Right, true);
        trip.live(0.6);
        trip.app.key(Action::Right, false);
        assert!(trip.scene().world().hero.position.x > at.x + 8.);
        trip.app.pause().unwrap();
        assert!(trip.app.file.exists() && !trip.app.first_write);
        let player = worlds::player(&trip.app.profile, device);
        let kept = worlds::open_file(&trip.app.file, player, None);
        let (kept, _) = kept.ok().expect("файл читается");
        let camp = kept.land.camp;
        assert_eq!(Tile(kept.cells.tile(camp.x + 3, camp.y - 9)), Tile::PLANKS);
    }
}

#[test]
fn a_frame_that_cannot_be_drawn_is_mended_too() {
    let mut trip = begin("fence-frame", Device::Keys);
    break_frame(&mut trip);
    assert!(trip.said(STUMBLED) && has_block(&mut trip));
    trip.live(0.1);
    draw(&mut trip);
    assert_eq!(trip.app.falls.len(), 1);
}

/// Окно исполняет нажатие сразу, не дожидаясь шага, и споткнуться можно и на нём.
#[test]
fn a_press_that_breaks_the_world_is_mended_too() {
    let mut trip = begin("fence-press", Device::Keys);
    let broken = |_: &mut App| -> bool {
        panic!("проверка: окно сломалось нарочно")
    };
    assert!(!trip.app.feel(broken));
    assert_eq!(trip.app.feel(|_| 7), 0, "сломанный мир никто не трогает");
    trip.live(0.05);
    assert!(trip.said(STUMBLED) && has_block(&mut trip));
    assert_eq!(trip.app.feel(|_| 7), 7);
}

/// Игру закрывают, а мир ломается на самой записи: следующего кадра может не быть, и он поднимается сразу.
#[test]
fn a_world_that_breaks_on_its_way_to_the_disk_is_still_written() {
    let mut trip = begin("fence-close", Device::Keys);
    trip.app
        .insist(|app| {
            assert!(!app.falls.is_empty(), "проверка: запись сломалась нарочно");
            app.put_aside()
        })
        .unwrap();
    assert!(trip.app.file.exists() && !trip.app.first_write);
    assert!(trip.said(STUMBLED) && has_block(&mut trip));
    let hopeless = trip.app.insist(|_| -> io::Result<()> {
        panic!("проверка: запись ломается всегда")
    });
    assert!(hopeless.is_err());
}

/// Рыбки этого шага на диск ещё не легли. Они остаются у котика и записываются, как всегда.
#[test]
fn fish_of_a_broken_step_are_not_lost() {
    let mut trip = begin("fence-fish", Device::Keys);
    let fish = trip.scene().world().purse.fish.unwrap();
    trip.scene().world_mut_for_tests().purse.fish = Some(fish + 7);
    break_step(&mut trip);
    assert_eq!(trip.scene().world().purse.fish, Some(fish + 7));
    trip.live(0.5);
    trip.app.settle();
    let kept = worlds::Wallet::default().open(&trip.app.worlds, &trip.app.profile);
    assert_eq!(kept.fish, Some(fish + 7));
}

/// Поверх меню всё закрывается. Споткнулось оно снова и снова — игра закроется, как раньше.
#[test]
fn a_broken_menu_opens_at_its_first_page() {
    let mut trip = Trip::new("fence-menu", Device::Keys);
    trip.app.has_fence = true;
    for _ in 0..MENU_FALLS {
        trip.app.open_lobby(None);
        assert!(trip.app.back() && trip.app.is_fenced());
        trip.app.open_lobby(None);
        trip.app.feel(|_| -> bool {
            panic!("проверка: меню сломалось нарочно")
        });
        trip.live(0.05);
        assert!(trip.app.in_menu() && !trip.app.back(), "страница закрылась");
    }
    assert!(!trip.app.is_fenced());
}

/// Мастерскую открыли издалека, и рисунок ломается. В первый раз всё, как было, а во второй камера обычная и обзора нет:
/// так игра закрывалась до #2416.
#[test]
fn the_second_time_the_view_is_plain() {
    let mut trip = begin("fence-view", Device::Keys);
    trip.scene().world_mut_for_tests().clock.pace = Pace::Workshop;
    for key in [
        Action::ZoomOut,
        Action::ZoomIn,
        Action::ZoomIn,
        Action::Editor,
    ] {
        trip.app.key(key, true);
        trip.app.key(key, false);
        trip.live(0.5);
    }
    let zoom = trip.app.profile.zoom;
    assert!(trip.app.editing() && zoom > 0.);
    break_frame(&mut trip);
    assert!(trip.app.editing() && trip.app.profile.zoom == zoom);
    break_frame(&mut trip);
    assert!(!trip.app.editing() && trip.app.profile.zoom == 0.);
    assert!(trip.said(STUMBLED) && has_block(&mut trip));
}

/// Не помогло дважды — мир из файла, а в четвёртый раз игра уходит в меню, и мир ждёт в списке.
#[test]
fn a_world_that_breaks_again_is_taken_from_the_file() {
    let mut trip = begin("fence-again", Device::Keys);
    trip.app.pause().unwrap();
    let camp = trip.scene().world().land.camp;
    trip.scene()
        .world_mut_for_tests()
        .set_tile(camp.x + 3, camp.y - 9, Tile::AIR.0);
    for _ in 0..2 {
        break_step(&mut trip);
        assert!(trip.said(STUMBLED) && !has_block(&mut trip));
    }
    break_step(&mut trip);
    assert!(
        trip.said(RAISED) && has_block(&mut trip),
        "блок был в записи"
    );
    break_step(&mut trip);
    assert!(trip.app.scene.is_none() && trip.app.in_menu());
    assert_eq!((trip.app.own.len(), trip.app.refusal), (1, Some(LOST)));
}

/// Мир ещё не записывали, и поднимать его не из чего.
#[test]
fn a_world_without_a_file_ends_in_the_menu() {
    let mut trip = begin("fence-new", Device::Keys);
    trip.scene().touched = false;
    for _ in 0..2 {
        break_step(&mut trip);
        assert!(trip.said(STUMBLED));
    }
    break_step(&mut trip);
    assert!(trip.app.scene.is_none() && trip.app.in_menu());
    assert_eq!(trip.app.refusal, Some(UNSAVED));
}

/// В главе всё так же, а не помогло — она начинается с последнего дела.
#[test]
fn a_broken_chapter_goes_on() {
    let mut trip = Trip::new("fence-chapter", Device::Keys);
    trip.app.has_fence = true;
    trip.app.begin_flight(Chapter::ALL[0]);
    trip.live(1.);
    for words in [STUMBLED, STUMBLED, RAISED] {
        break_step(&mut trip);
        assert!(trip.said(words), "{words}");
        let mission = trip.scene().world().mission.as_ref();
        assert_eq!(
            mission.map(|mission| mission.chapter),
            Some(Chapter::ALL[0])
        );
    }
}

/// Без ограды ошибка видна сразу: проверки на это и рассчитывают.
#[test]
#[should_panic(expected = "мир сломался нарочно")]
fn without_the_fence_an_error_is_an_error() {
    let mut trip = begin("fence-off", Device::Keys);
    trip.app.has_fence = false;
    break_step(&mut trip);
}

#[test]
fn the_words_are_known_in_every_language() {
    for words in [STUMBLED, RAISED, LOST, UNSAVED, AGAIN] {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = crate::tr::Lang::from_code(code).text(words);
            assert_ne!(shown, words, "{code}");
        }
    }
}
