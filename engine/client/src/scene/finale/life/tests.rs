//! Одна жизнь от выбора на странице нового мира до итога: что лежит на диске и чего с таким миром не сделать.
use super::super::Choice;
use crate::{
    scene::{
        tests::{
            language::{is_russian, LANGUAGES},
            proof::{keep, proofread, Proof},
            terrace,
        },
        Scene, Trip,
    },
    text,
    tr::Lang,
    worlds, Action, Button, Device,
};
use mur_glitch_core::{
    godot::Variant,
    hero::Hurt,
    math::Vec2,
    terrain::Biome,
    world::{FairRule, GameWorld},
};

/// Середина кнопки «Одна жизнь» на странице нового мира.
const SWITCH: (i32, i32) = (173, 319);

/// Страница нового мира из меню.
fn page(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.toggle_atlas();
    assert!(trip.app.offers_rules() && !trip.app.one_life);
    trip
}

/// Игра, где у котика одна жизнь.
fn begin(name: &str, home: Device) -> Trip {
    let mut trip = page(name, home);
    trip.tap(SWITCH);
    assert!(trip.app.one_life);
    trip.press(Action::Enter);
    trip.live(0.1);
    trip
}

fn perish(world: &mut GameWorld) {
    world.hero.invuln = 0.;
    assert!(world.hero.strike(500., Vec2::default(), Hurt::Shadow));
}

fn buttons(scene: &Scene) -> Vec<Choice> {
    let finale = scene.story.finale.as_ref().expect("итог");
    let choices = scene.choices(finale).into_iter();
    choices.map(|(choice, _)| choice).collect()
}

#[test]
fn every_new_world_is_asked_again() {
    let mut trip = page("life-ask", Device::Keys);
    // Геймпад вверх и клавиша K — то же, что нажать на кнопку.
    trip.push(Button::Up);
    assert!(trip.app.one_life);
    trip.press(Action::Skills);
    assert!(!trip.app.one_life);
    trip.press(Action::Skills);
    // Ушёл в меню — выбор забыт, и «Новый мир» оттуда обычный.
    trip.press(Action::Close);
    assert!(trip.app.in_menu() && !trip.app.one_life);
    trip.app.toggle_atlas();
    trip.press(Action::Enter);
    assert!(trip.scene().world.one_life().is_none());
    assert!(!trip.said("Одна жизнь"));
}

/// Мир пишется, пока котик жив, а с последней жизнью уходит из списка. Рекорд и рыбки остаются у игрока.
#[test]
fn the_world_ends_with_the_only_life() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = begin(&format!("life-end-{home:?}"), home);
        assert!(trip.said("Одна жизнь"));
        assert!(!trip.app.one_life, "выбор был на один мир");
        let world = &mut trip.scene().world;
        assert_eq!(world.one_life(), Some(Biome::Meadow));
        world.clock.day = 5;
        world.purse.fish = Some(12);
        trip.scene().touched = true;
        trip.live(0.1);
        let (own, file) = (trip.app.worlds.clone(), trip.app.file.clone());
        assert!(file.is_file());
        // Звонок посреди игры её не съедает.
        trip.app.lost_focus().unwrap();
        trip.scene().resume();
        assert!(file.is_file());

        perish(&mut trip.scene().world);
        trip.live(0.1);
        assert!(trip.scene().has_finale() && trip.scene().is_still());
        assert!(!file.exists() && worlds::list(&own, None).is_empty());
        let profile = worlds::profile(&own, None);
        assert_eq!(profile.one_life_best, 5);
        assert_eq!(worlds::purse(&own, &profile).fish, Some(12));
        // Свернул игру или нажал «Назад» — мир не оживает и не пишется снова.
        trip.app.lost_focus().unwrap();
        trip.scene().resume();
        trip.app.back();
        trip.app.quick_save();
        trip.live(4.);
        assert!(trip.scene().has_finale() && trip.scene().world.hero.is_dead());
        assert!(worlds::list(&own, None).is_empty());
        assert_eq!(buttons(trip.scene()), [Choice::Again, Choice::Leave]);
    }
}

#[test]
fn once_more_is_the_same_world_from_the_beginning() {
    let mut trip = begin("life-again", Device::Keys);
    let world = &mut trip.scene().world;
    let seed = world.land.seed;
    world.set_fair_rule(FairRule::Off);
    world.clock.day = 3;
    perish(world);
    trip.live(0.1);
    // Первую секунду кнопки молчат: нажатие было ещё миру.
    trip.press(Action::Enter);
    assert!(trip.scene().has_finale());
    trip.live(1.5);
    trip.press(Action::Enter);
    let world = &trip.scene().world;
    assert_eq!((world.land.seed, world.clock.day), (seed, 1));
    assert_eq!(world.one_life(), Some(Biome::Meadow));
    assert!(!world.hero.is_dead() && !world.has_fair());
    assert!(trip.app.fair, "правило прежнего мира новым не достаётся");

    // А вторая кнопка ведёт в меню, и миров там не прибавилось.
    perish(&mut trip.scene().world);
    trip.live(1.5);
    trip.press(Action::Right);
    trip.press(Action::Right);
    trip.press(Action::Enter);
    assert!(trip.app.in_menu() && trip.app.own.is_empty());
}

/// Жизнь, которую начали в «Звёздном саду», и заново начинается в нём, а не на лугу.
#[test]
fn once_more_in_the_garden_is_the_garden() {
    let mut trip = page("life-garden", Device::Keys);
    trip.press(Action::Left);
    trip.tap(SWITCH);
    trip.press(Action::Enter);
    trip.live(0.1);
    assert!(trip.said("Одна жизнь") && trip.said("Мир «Звёздный сад»"));
    trip.scene().world.clock.day = 2;
    perish(&mut trip.scene().world);
    trip.live(1.5);
    trip.press(Action::Enter);
    trip.live(0.1);
    assert!(trip.said("Мир «Звёздный сад»"));
    let world = &trip.scene().world;
    assert_eq!((&*world.title, world.clock.day), ("Звёздный сад", 1));
    assert_eq!(world.host_title(), Some("Звёздный сад"));
    assert!(world.one_life().is_some() && !world.hero.is_dead());
}

/// Назад дороги нет: ни прежних копий, ни «Сохранить как», ни F9. И друзей в такой мир не зовут.
#[test]
fn there_is_no_way_back_and_no_friends() {
    let mut trip = begin("life-back", Device::Keys);
    trip.scene().touched = true;
    trip.scene().world.clock.day = 2;
    trip.live(0.1);
    trip.app.leave();
    let own = trip.app.worlds.clone();
    let files = worlds::list(&own, None);
    assert_eq!(files.len(), 1);
    assert!(trip.app.reopen(0));
    trip.live(0.1);
    assert!(trip.said("Одна жизнь") && trip.scene().world.one_life().is_some());
    trip.scene().world.clock.day = 3;
    trip.live(0.1);
    assert_eq!(worlds::history::count(&files[0]), 0);
    trip.app.reload_key(true);
    assert!(trip.said("вернуться назад нельзя"));

    trip.press(Action::Close);
    let words = text::shown(|| {
        let mut dots = vec![0; 640 * 360];
        trip.app.render(&mut dots);
    });
    let has = |piece: &str| words.iter().any(|line| line.contains(piece));
    assert!(has("Береги котика") && has("Сохранить"));
    assert!(!has("Сохранить как") && !has("Позвать друзей"), "{words:?}");
    trip.app.invite();
    assert!(!trip.scene().is_shared());
}

/// Страница нового мира, где выбрали одну жизнь, и страница начатого: слова на языке игрока, и ни одно не мешает
/// другому.
#[test]
fn the_pages_read_and_fit_in_every_language() {
    let mut wrong = Vec::new();
    for home in [Device::Keys, Device::Touch, Device::Gamepad] {
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let mut read = |trip: &Trip, page: &str| {
                let place = format!("{page}-{code}-{home:?}");
                let size @ (wide, tall) = trip.app.frame.size;
                let mut dots = vec![0; (wide * tall) as usize];
                let start = dots.as_ptr() as usize;
                let labels = text::labels(|| trip.app.render(&mut dots));
                keep(&place, &dots, size);
                let clashes = text::clashes(&labels, start, size).into_iter();
                wrong.extend(clashes.map(|clash| format!("{place}: {clash}")));
                let words: Vec<_> = labels.into_iter().map(|label| label.words).collect();
                let left = words.iter().filter(|line| is_russian(line) && code != "ru");
                wrong.extend(left.map(|line| format!("{place}: по-русски «{line}»")));
                words
            };
            let mut trip = Trip::new(&format!("life-pages-{code}-{home:?}"), home);
            let own = trip.app.worlds.clone();
            worlds::set(&own, "ui", "language", Variant::String(code.into())).unwrap();
            worlds::set(&own, "play", "one_life_best", 9.into()).unwrap();
            trip.app.toggle_atlas();
            trip.tap(SWITCH);
            assert!(trip.app.one_life);
            let words = read(&trip, "новый мир");
            assert!(words.iter().any(|line| line.contains('9')), "{words:?}");

            trip.press(Action::Enter);
            trip.live(0.1);
            trip.scene().touched = true;
            trip.app.leave();
            trip.app.toggle_atlas();
            let rule = Lang::from_code(code).text("Одна жизнь");
            let words = read(&trip, "свой мир");
            assert!(words.iter().any(|line| line.contains(rule)), "{words:?}");
        }
    }
    assert!(wrong.is_empty(), "\n{}", wrong.join("\n"));
}

#[test]
fn the_end_reads_and_fits_in_every_language() {
    let begin = || {
        let mut scene = terrace();
        scene.world.set_one_life();
        scene
    };
    // Обычная игра с рекордом, первый день первой игры и большие числа.
    let lives = [(12, 9, 1234), (1, 0, 0), (107, 230, 98_765)];
    proofread(Proof::new("одна жизнь"), begin, |scene, look| {
        scene.open_pause();
        look(scene, "пауза");
        scene.resume();
        for (day, best, count) in lives {
            let world = &mut scene.world;
            (world.clock.day, world.clock.seconds) = (day, day as f64 * 1200.);
            let tallies = [
                ("stats_mined", count),
                ("stats_crafted", count / 14),
                ("stats_kills", count / 27),
                ("tasks_done", count.min(6)),
            ];
            for (key, value) in tallies {
                world.rest.get_mut("game").unwrap().set(key, value);
            }
            scene.lived_best = best;
            scene.open_last();
            for _ in 0..120 {
                scene.step_finale();
            }
            look(scene, &format!("день {day}"));
        }
    });
}
