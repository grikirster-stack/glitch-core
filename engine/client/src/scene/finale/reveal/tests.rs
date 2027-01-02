//! Письмо сказало, кто стучит, и то же говорят картинки: когда листок дочитан, по разу и только тому, кому пора.
use super::*;
use crate::{
    scene::{
        letters::tests::{read, terminal},
        Trip,
    },
    worlds, Action, Device,
};
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, LETTER_COUNT, PARTS},
    terrain::Biome,
};

/// Костяной край и его письмо, в котором уже столько кусочков.
fn bones(trip: &Trip, parts: u8) -> GameWorld {
    let player = worlds::player(&trip.app.profile, trip.app.home);
    let mut world = GameWorld::new(31337, Biome::Bones, player);
    world.clock.time = 0.4;
    world.voyage.visited = vec![Biome::Meadow, Biome::Bones];
    let mut data = world.save();
    let land = LETTER_COUNT - 1;
    let pages = (0..parts).map(|part| Page::Letter { land, part }.number());
    let tech = data.get_mut("tech").unwrap();
    tech.set("read_chapters", Variant::from_iter(pages));
    GameWorld::open(LegacySave { data }, player).unwrap()
}

/// Дождаться картинок. Ответ — через сколько секунд они открылись.
fn wait(trip: &mut Trip, most: f64) -> Option<f64> {
    let mut waited = 0.;
    while waited < most {
        if trip.scene().has_opening() {
            return Some(waited);
        }
        trip.live(0.5);
        waited += 0.5;
    }
    None
}

/// Последний кусочек прочитан, листок ушёл — и картинки открылись сами. Посмотрел, и игра идёт дальше.
#[test]
fn the_last_piece_of_the_letter_shows_who_is_knocking() {
    let mut trip = Trip::new("reveal-letter", Device::Keys);
    let world = bones(&trip, PARTS - 1);
    trip.app.start_world(world, None);
    trip.live(0.5);
    terminal(trip.scene(), 2);
    read(trip.scene());
    assert!(trip.scene().world.letter_news().is_cat);
    trip.live(1.);
    assert!(trip.scene().paper.is_some() && !trip.scene().has_opening());
    assert!(wait(&mut trip, 90.).is_some(), "{}", trip.app.summary());
    let scene = trip.scene();
    assert!(scene.paper.is_none() && scene.is_still());
    trip.live(1.);
    trip.press(Action::Enter);
    assert!(!trip.scene().has_opening() && !trip.app.in_menu());
    assert_eq!(wait(&mut trip, 10.), None, "один раз — и хватит");
}

/// Письмо сложили раньше, чем появились картинки: их покажут в первый же вечер дома. А запомнит это профиль, и в другом мире их
/// уже не будет.
#[test]
fn who_read_it_long_ago_sees_the_pictures_once() {
    let mut trip = Trip::new("reveal-home", Device::Touch);
    let world = bones(&trip, PARTS);
    trip.app.begin(world, None);
    trip.scene().touched = true;
    assert_eq!(wait(&mut trip, 10.), None, "у входа о тайне молчат");
    trip.app.leave();
    for is_first in [true, false] {
        assert!(trip.app.reopen(0));
        let seen = wait(&mut trip, 20.);
        assert_eq!(seen.is_some(), is_first, "{seen:?}");
        if is_first {
            assert!(trip.app.back());
        }
        trip.live(0.5);
        assert!(worlds::profile(&trip.app.worlds, None).knows_knocker);
        trip.app.leave();
    }
}
