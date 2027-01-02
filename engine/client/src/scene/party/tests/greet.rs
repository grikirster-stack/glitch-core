//! Привет от соседа (engine/src/world/greet.rs): слова на всех языках и кадры для глаз.
use super::{hop::found, *};
use crate::{scene::Trip, screen::Device, tr::Lang, worlds};
use mur_glitch_core::{
    body::center,
    chat::Mode,
    passport::{delivered, line},
    world::{Greets, Guest, KeeperPart, Sister, Trade, WorldId},
};

const MURGRAD: &str = include_str!("../../../../../../worlds/murgrad.json");
/// Соседние миры: имя, название, край и сосед.
const SISTERS: [(&str, &str, Biome, &str); 3] = [
    (
        "clockwork_yard",
        "Заводной двор",
        Biome::Mountains,
        "Винтик",
    ),
    ("kosmosklon", "Космосклон", Biome::Snow, "Иней"),
    (
        "rubber_forest",
        "Резиновый лес",
        Biome::Mushroom,
        "Попрыгун",
    ),
];

fn sisters() -> Vec<Sister> {
    let sister = |(id, name, biome, keeper): (&str, &str, Biome, &str)| Sister {
        id: WorldId::named(id).unwrap(),
        name: name.into(),
        biome,
        hosts: Vec::new(),
        port: 24642,
        players: 0,
        seats: 40,
        rests: None,
        trade: Trade {
            keeper: keeper.into(),
            ..Trade::default()
        },
        news: Default::default(),
    };
    SISTERS.map(sister).into()
}

fn is_russian(line: &str) -> bool {
    line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'))
}

#[test]
fn a_greeting_speaks_every_language() {
    let world = found(MURGRAD, "Мурград");
    let charter = world.charter().unwrap();
    let all = "«Заводной двор», «Космосклон», «Резиновый лес»";
    let lines = [
        format!("Ты везёшь привет! Его ждут в мирах: {all}."),
        "Ты везёшь привет! Его ждут в мирах: «Космосклон».".into(),
        "Передай привет соседу".into(),
        "Он из мира «Космосклон»".into(),
        "Передай привет другим соседям".into(),
        format!("Туда летает котолёт: {all}"),
        "Привет из мира «Заводной двор»".into(),
        "Привет из мира «Резиновый лес» — Mia".into(),
        "Привет облетел все миры".into(),
        "Привет облетел все миры — Mia".into(),
        "Мой привет облетел все наши миры!".into(),
        delivered("Космосклон", 2, 4),
        delivered("Мурград", 4, 4),
        line(4, 4, 2, 4),
        line(4, 4, 4, 4),
    ];
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for line in &lines {
            let shown = lang.shown(line).into_owned();
            assert!(!is_russian(&shown), "{code}: {line} → {shown}");
        }
        for part in KeeperPart::AFTER {
            let words = part.words(charter).to_owned();
            let shown = lang.text(&words);
            assert!(!is_russian(shown), "{code}: {words}");
            for slot in ["{nick}", "{thing}"] {
                assert_eq!(
                    shown.contains(slot),
                    words.contains(slot),
                    "{code}: {shown}"
                );
            }
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test greet_frames -- --ignored`. Привет вернулся в Мурград, и миры поют; потом
/// — ночь, когда в Космосклоне играют двое.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn greet_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (device, time) in [(Device::Keys, 0.62), (Device::Touch, 0.3)] {
        let mut trip = Trip::new(&format!("greet-frames-{device:?}"), device);
        let mut world = found(MURGRAD, "Мурград");
        world.open_to_guests(Mode::Text);
        world.sisters = sisters();
        let mut posts = world.buildings.iter().map(|building| building.cell);
        let post = posts.find(|&cell| world.is_keeper_post(cell)).unwrap();
        world.spawn = center((post.x - 3, post.y)).offset(0., -4.);
        let ids = SISTERS.map(|(id, ..)| WorldId::named(id).unwrap());
        let mut sower = worlds::sower(&trip.app.profile);
        sower.nick = "Мура".into();
        world.join(Guest {
            uid: 70,
            sower,
            greets: Greets {
                from: Some(ids[0]),
                given: ids.into(),
                is_sung: false,
                has_treat: false,
            },
            ..world.guest()
        });
        world.pass_turn(0);
        world.explored.fill(1);
        world.clock.time = time;
        trip.app.start_world(world, None);
        let shoot = |trip: &mut Trip, title: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{title}-{device:?}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        // Спасибо, рассказ новенькому и общая песня в конце.
        let mut sung = 0;
        for second in 0..90 {
            trip.live(1.);
            if second == 7 {
                shoot(&mut trip, "thanks");
            }
            if trip.scene().world.greets().is_sung {
                sung += 1;
                if [1, 3, 5, 7, 8, 9].contains(&sung) {
                    shoot(&mut trip, &format!("song-{sung}"));
                }
                if sung == 14 {
                    break;
                }
            }
        }
        assert!(sung > 9, "миры спели");
        trip.scene().world.sisters[1].players = 2;
        trip.scene().world.clock.time = 0.72;
        trip.scene().world.hero.invuln = 60.;
        for part in 0..4 {
            trip.live(0.6);
            shoot(&mut trip, &format!("night-{part}"));
        }
    }
}
