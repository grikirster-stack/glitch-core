//! Вечер в новом мире глазами игрока: что обещает цветок, который час и как это выглядит.
use super::{
    homes::{await_friend, stand_by, with_friends},
    *,
};
use mur_glitch_core::{afar::Temper, cradle::evening as words};

/// Новый мир, где построено столько дач.
pub(in crate::scene) fn village(player: Player, count: usize) -> GameWorld {
    let mut world = with_friends(player, count);
    for _ in 0..count {
        let home = await_friend(&mut world);
        for Cell { x, y } in home.walls().collect::<Vec<_>>() {
            let is_roof = y < home.cell.y - 2;
            let tile = if is_roof { Tile::ROOF } else { Tile::PLANKS };
            world.set_tile(x, y, tile.0);
        }
        (0..900).for_each(|_| world.play(Input::default()));
    }
    world
}

/// Встать на траву поляны, на столько клеток от её середины.
pub(in crate::scene) fn stand_on_glade(world: &mut GameWorld, aside: i32) {
    let Cell { x, y } = world.land.camp;
    world.hero.teleport(center((x + aside, y)).offset(0., -3.));
}

#[test]
fn the_flower_says_what_it_will_bring() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = Trip::new(&format!("evening-{device:?}"), device);
        let player = worlds::player(&trip.app.profile, device);
        let mut world = village(player, 1);
        stand_on_glade(&mut world, 0);
        trip.app.start_world(world, None);
        trip.live(0.6);
        let asks = |trip: &mut Trip| trip.scene().plate_words().unwrap().0;
        assert_eq!(asks(&mut trip), ["E - спеть на ночь"]);
        assert!(trip.scene().day_label().ends_with("утро"));
        trip.press(Action::Use);
        trip.live(1.);
        assert!(trip.said("в новом мире впервые темнеет"));
        assert_eq!(asks(&mut trip), ["E - послушать"]);
        trip.live(14.);
        assert_eq!(asks(&mut trip), ["E - позвать утро"]);
        assert!(trip.scene().day_label().ends_with("вечер"));
    }
}

/// Всё, что говорят вечером, понятно на любом языке.
#[test]
fn the_evening_speaks_every_language() {
    let told = (0..words::TOLD).flat_map(|said| [1, 4].map(|homes| words::first(homes, said)));
    let friends = Temper::ALL.map(Temper::good_night);
    let interface = [
        "E - спеть на ночь",
        "E - позвать утро",
        "Попроси цветок спеть на ночь",
        "Котёнок ещё не видел, как в окошках загорается свет",
        "Загляни к соседу на огонёк",
        "Темно, а в окошке дачи горит свет: друг ещё не спит",
        "День 3 - вечер",
        "День 3 - утро",
    ];
    let plain = [words::FIRST, words::DUSK, words::DAWN, words::ASKS];
    let lines = plain.into_iter().chain(told).chain(words::KITTEN);
    let lines = lines.chain(words::SEVEN).chain(friends).chain(interface);
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in lines {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).shown(line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test evening_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn evening_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (device, count) in [(Device::Keys, 7), (Device::Touch, 1)] {
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}-{device:?}-ru-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = Trip::new(&format!("evening-frames-{device:?}"), device);
        let player = worlds::player(&trip.app.profile, device);
        trip.app.start_world(village(player, count), None);
        stand_on_glade(&mut trip.scene().world, 0);
        trip.live(1.5);
        save("evening0", &mut trip);
        trip.press(Action::Use);
        for n in 1..=6 {
            trip.live(2.);
            save(&format!("evening{n}"), &mut trip);
        }
        trip.live(3.5);
        save("evening7", &mut trip);
        trip.live(6.);
        save("evening8", &mut trip);
        trip.live(8.);
        trip.press(Action::Use);
        for n in 1..=3 {
            trip.live(1.8);
            save(&format!("morning{n}"), &mut trip);
        }
        trip.live(12.);
        trip.press(Action::Use);
        trip.live(14.);
        let homes = trip.scene().world.cradle.as_ref().unwrap().homes().to_vec();
        for (i, home) in homes.iter().enumerate() {
            stand_by(&mut trip.scene().world, home, 1);
            trip.live(1.2);
            trip.press(Action::Use);
            trip.live(0.8);
            save(&format!("night-home{i}"), &mut trip);
        }
    }
}
