//! «В прошлый раз»: назавтра история напоминает, на чём остановились, — снимками из альбома и тем, что дальше.
use super::*;
use crate::{
    album::Snap,
    leaflet::SNAPSHOT,
    scene::Trip,
    text::{clashes, labels},
    worlds, Action, Device,
};
use mur_glitch_core::{
    echo::song::SCALE,
    world::{GameWorld, KnockStage},
};
use std::{
    fs::File,
    time::{Duration, SystemTime},
};

const HOUR: u64 = 3600;
const ANSWER: &str = "Мне постучали в ответ!";
const GROVE: &str = "У рощи есть имя: «Лу-лу»";

/// Снимок с такой подписью: слева синий, справа зелёный, а котик посередине красный.
fn snap(words: &str, day: i64, seed: Option<i64>) -> Snap {
    let (wide, tall) = SNAPSHOT;
    let dot = |x: i32| match x - wide / 2 {
        -12..12 => 0xffe8_5d5d,
        ..0 => 0xff2d_4a8a,
        _ => 0xff4a_8a44,
    };
    Snap {
        words: words.into(),
        day,
        seed,
        dots: (0..tall).flat_map(|_| (0..wide).map(dot)).collect(),
        wide: wide as usize,
    }
}

/// Свой мир, где внизу уже ответили, а роща получила имя. Котик поиграл и закрыл его.
fn played(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    (world.clock.day, world.clock.time) = (4, 0.35);
    world.knock.stage = KnockStage::Done;
    let song = &mut world.echo.song;
    (song.color, song.beats, song.awake) = (SCALE[0], 2, true);
    trip.app.begin(world, None);
    trip.scene().touched = true;
    trip.app.leave();
    trip
}

fn keep(trip: &Trip, snaps: impl IntoIterator<Item = Snap>) {
    let mut album = trip.app.album.borrow_mut();
    snaps.into_iter().for_each(|snap| album.add(snap));
}

/// Открыть этот мир, как будто его не открывали столько часов. Карточку «С возвращением!» сразу закрыть.
fn return_after(trip: &mut Trip, hours: u64) {
    let file = File::options().append(true).open(&trip.app.own[0]).unwrap();
    let then = SystemTime::now() - Duration::from_secs(hours * HOUR);
    file.set_modified(then).unwrap();
    assert!(trip.app.reopen(0));
    if trip.scene().is_paused() {
        trip.live(5.);
        trip.app.back();
    }
    trip.live(0.1);
}

/// Строки под картинками, если их показывают.
fn shown(trip: &mut Trip) -> Vec<String> {
    trip.scene().opening_told().unwrap_or_default()
}

#[test]
fn the_next_day_begins_with_where_the_story_stopped() {
    let mut trip = played("lately", Device::Touch);
    let ours = [ANSWER, GROVE].map(|words| snap(words, 2, Some(31337)));
    keep(&trip, ours);
    return_after(&mut trip, 20);
    let told = shown(&mut trip);
    assert_eq!(told.len(), 4, "{told:?}");
    assert_eq!(told[..3], ["В прошлый раз", ANSWER, GROVE]);
    let acts = trip.scene().world.story_page();
    let deeds = acts.iter().flat_map(|act| &act.todos);
    assert!(
        deeds.map(|todo| &todo.text).any(|text| *text == told[3]),
        "{told:?}"
    );
    // Под карточкой картинки ждали: первая проявляется только теперь.
    assert!(trip.scene().is_still());
    trip.live(5.);
    let kept = |trip: &Trip| worlds::profile(&trip.app.worlds, None).lately;
    assert_eq!(kept(&trip), 0, "ещё не досмотрел");
    trip.press(Action::Enter);
    assert!(shown(&mut trip).is_empty() && !trip.app.in_menu());
    trip.live(0.5);
    assert_eq!(kept(&trip), 2);
    trip.app.leave();

    // Ничего нового — и напоминать нечего. А прибавился снимок — рядом с ним встанет и прежний.
    return_after(&mut trip, 20);
    assert!(shown(&mut trip).is_empty());
    trip.app.leave();
    keep(&trip, [snap("Подарок от того, кто стучал", 4, Some(31337))]);
    return_after(&mut trip, 2);
    assert!(shown(&mut trip).is_empty(), "только что играли");
    trip.app.leave();
    return_after(&mut trip, 7);
    assert_eq!(
        shown(&mut trip)[1..3],
        [GROVE, "Подарок от того, кто стучал"]
    );
}

/// Чужой мир, глава, завтрашний день, которого здесь не было, и то, чего в этом мире не случалось, — не его история.
#[test]
fn a_story_shows_only_its_own_pictures() {
    let mut trip = played("lately-others", Device::Keys);
    keep(
        &trip,
        [
            snap(ANSWER, 2, Some(7)),
            snap("Глава 1. Огонёк на скатерти", 1, None),
            snap("Мой первый цветок света", 9, Some(31337)),
            snap("Котёнок мне отозвался!", 2, Some(31337)),
        ],
    );
    return_after(&mut trip, 20);
    assert!(shown(&mut trip).is_empty());
    assert_eq!(trip.app.profile.lately, 0);
    trip.app.leave();

    // Одного своего снимка хватит: рядом с ним — только то, что дальше. Котик на снимке остаётся посередине.
    keep(&trip, [snap(GROVE, 3, Some(31337))]);
    return_after(&mut trip, 20);
    let told = shown(&mut trip);
    assert_eq!((told.len(), told[1].as_str()), (3, GROVE));
    trip.live(4.);
    let (wide, tall) = trip.app.frame.size;
    let mut dots = vec![0; (wide * tall) as usize];
    trip.app.render(&mut dots);
    let row = &dots[(120 * wide) as usize..][..wide as usize];
    let red: Vec<usize> = (0..row.len()).filter(|&x| row[x] == 0xffe8_5d5d).collect();
    let blue = row.iter().filter(|&&dot| dot == 0xff2d_4a8a).count();
    assert!(red.len() > 8 && blue > 60, "{red:?} {blue}");
}

/// Подписи и дело читаются на каждом языке и ни на что не налезают.
#[test]
fn the_reminder_speaks_every_language() {
    let is_russian = |line: &str| line.chars().any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё'));
    for home in [Device::Touch, Device::Keys] {
        let mut trip = played(&format!("lately-words-{home:?}"), home);
        for (day, code) in (1..).zip(["ru", "en", "es", "pt", "id", "tr"]) {
            trip.app.profile.language = code.into();
            keep(
                &trip,
                [
                    snap(ANSWER, day.min(4), Some(31337)),
                    snap(GROVE, 4, Some(31337)),
                ],
            );
            return_after(&mut trip, 20);
            trip.live(5.);
            assert_eq!(shown(&mut trip).len(), 4, "{code}");
            let size = trip.app.frame.size;
            let mut dots = vec![0; (size.0 * size.1) as usize];
            let start = dots.as_ptr() as usize;
            let labels = labels(|| trip.app.render(&mut dots));
            let wrong = clashes(&labels, start, size);
            assert!(wrong.is_empty(), "{code}: {wrong:?}");
            let mut lines = labels.iter().map(|label| &label.words);
            let russian = lines.find(|line| is_russian(line));
            assert!(code == "ru" || russian.is_none(), "{code}: {russian:?}");
            trip.app.leave();
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_last_time -- --ignored`. Снимки делает сама игра: вечером снизу
/// ответили, а утром под колокольчиком светится подарок.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_last_time() {
    use mur_glitch_core::yard;
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for (home, code) in [(Device::Keys, "ru"), (Device::Touch, "es")] {
        let mut trip = Trip::new(&format!("lately-frames-{home:?}"), home);
        let player = worlds::player(&trip.app.profile, home);
        let mut world = GameWorld::new(31337, Biome::Meadow, player);
        let bell = yard::bell_center(world.land.camp);
        world.hero.teleport(bell.offset(0., -3.));
        world.clock.time = 0.86;
        trip.app.begin(world, None);
        trip.live(0.5);
        trip.scene().world.knock.stage = KnockStage::Answered;
        trip.live(4.);
        let world = &mut trip.scene().world;
        (world.clock.day, world.clock.time) = (2, 0.33);
        trip.live(4.);
        trip.scene().touched = true;
        trip.app.leave();
        trip.app.profile.language = code.into();
        return_after(&mut trip, 20);
        for (name, seconds) in [("first", 1.), ("all", 3.)] {
            trip.live(seconds);
            let (wide, tall) = trip.app.frame.size;
            let mut dots = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut dots);
            let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{home:?}_{code}_{name}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        }
    }
}
