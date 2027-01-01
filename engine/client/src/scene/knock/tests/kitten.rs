//! «Теперь отзовусь я» глазами игрока: к тому, кто постучал, слетает огонёк котёнка, мигает в такт и говорит облачком.
use super::*;
use crate::scene::now::crosses;
use mur_glitch_core::{
    cradle::{evening::REMINDS, reply as words},
    echo::song::Promise,
};

/// Двор, куда котик вернулся после первого вечера нового мира. Стемнело, и колокольчик уже поздоровался.
fn promised(name: &str, home: Device) -> Trip {
    let mut trip = starry_yard(name, home, 1, None);
    let world = &mut trip.scene().world;
    let song = &mut world.echo.song;
    assert!(song.finish(Shape::Beacon, &[1, 3]) && song.finish(Shape::Mill, &[2, 3]));
    (song.visited, song.homes, song.promise) = (true, 1, Promise::Given);
    world.clock.time = DUSK;
    trip.live(4.);
    trip
}

fn knock(trip: &mut Trip, taps: usize) {
    for _ in 0..taps {
        trip.press(Action::Use);
        trip.live(0.4);
    }
}

#[test]
fn a_wisp_flies_down_blinks_and_talks() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = promised(&format!("wisp-{home:?}"), home);
        assert_eq!(plate(&mut trip), ("E - постучать котёнку".into(), true));
        let empty = light(trip.scene());
        knock(&mut trip, 2);
        trip.live(1.);
        let scene = trip.scene();
        let flying = light(scene);
        assert!(flying > empty, "{home:?}: слетает, и за ним тянется хвост");
        scene.less_glitch = true;
        assert!(
            (empty + 1..flying).contains(&light(scene)),
            "спокойный огонёк горит на месте"
        );
        scene.less_glitch = false;
        assert!(
            scene.wisp_bubble(scene.frame()).is_none(),
            "сперва повторит"
        );

        // Облачко целиком в кадре, и плашки слов его не закрывают.
        trip.live(4.);
        let scene = trip.scene();
        let (at, bubble, room) = scene.wisp_bubble(scene.frame()).expect("говорит");
        let paper = bubble.place(at, room);
        let (x, y) = scene.onto((paper.x as i32, paper.y as i32));
        let area = [x, y, paper.w as i32, paper.h as i32];
        let (wide, tall) = scene.shape.size;
        assert!(
            x >= 0 && y >= 0 && x + area[2] <= wide && y + area[3] <= tall,
            "{area:?}"
        );
        let covers = |panel: &[i32; 4]| panel[1] < 90 && crosses(area, *panel);
        assert_eq!(
            scene.panels().iter().filter(|panel| covers(panel)).count(),
            0
        );
        trip.live(20.);
        assert!(trip.scene().world.wisp().is_none());
        assert_eq!(plate(&mut trip).0, "E - позвонить: котёнок отзовётся");
    }
}

/// Просили читать вслух — слова котёнка слышно, и каждое один раз.
#[test]
fn the_kitten_is_read_aloud() {
    let mut trip = promised("wisp-aloud", Device::Keys);
    trip.read_aloud();
    trip.listen();
    knock(&mut trip, 1);
    // Слушают по ходу, как настоящий голос: вечером звучат ещё и заглавие, и карточка.
    let heard: Vec<String> = (0..6)
        .flat_map(|_| trip.listen())
        .map(|speech| speech.text)
        .collect();
    for line in [words::FIRST, words::ALWAYS] {
        let start: String = line.chars().skip(5).take(14).collect();
        let times = heard.iter().filter(|said| said.contains(&start)).count();
        assert_eq!(times, 1, "{start}: {heard:?}");
    }
}

/// И слова котёнка, и то, что к ним ведёт, понятно на любом языке.
#[test]
fn the_kitten_answers_in_every_language() {
    let plain = [
        words::INVITES,
        words::FIRST,
        words::ALWAYS,
        words::STAR,
        words::NINJA,
        words::TIRED,
        words::FRIEND,
        REMINDS,
        "E - постучать котёнку",
        "E - постучать: котёнок отзовётся",
        "E - позвонить: котёнок отзовётся",
        "Постучи котёнку",
        "Он обещал отозваться. Постучи лапой там, где светится земля",
        "Он обещал отозваться. Позвони в колокольчик под Большим деревом",
        "Как стемнеет, позвони в колокольчик под Большим деревом: он обещал отозваться",
        "Котёнок ждёт вечера: попроси там цветок спеть на ночь",
    ];
    let mut left = Vec::new();
    for line in plain.into_iter().chain(words::TALK) {
        for code in LANGUAGES {
            let shown = Lang::from_code(code).shown(line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test wisp_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn wisp_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for home in [Device::Keys, Device::Touch] {
        for is_far in [false, true] {
            let place = if is_far { "far" } else { "bell" };
            let save = |name: &str, trip: &mut Trip| {
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{place}-{name}-{home:?}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            let mut trip = promised(&format!("wisp-frames-{place}-{home:?}"), home);
            if is_far {
                go_far(&mut trip);
            }
            save("0-card", &mut trip);
            knock(&mut trip, 3);
            trip.live(0.9);
            for step in 1..=9 {
                trip.live(0.3);
                save(&format!("{step}-wisp"), &mut trip);
            }
            trip.live(2.5);
            save("a-first", &mut trip);
            trip.live(6.);
            save("b-next", &mut trip);
            trip.live(12.);
            trip.scene().world.clock.time = 0.86;
            knock(&mut trip, 1);
            trip.live(5.5);
            save("c-night", &mut trip);
        }
    }
}
