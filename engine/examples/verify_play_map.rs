//! Переход из мастерской в обычную игру, по файлам tools/play_map_reference.gd.
#[path = "common/world.rs"]
mod look;

use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
};

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| concat!(env!("CARGO_MANIFEST_DIR"), "/target/play_map.bin").into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/play_map_reference.gd");
    let dump = Variant::decode(&bytes).unwrap();
    let cases = dump.as_array().unwrap();
    assert_eq!(cases.len(), 2 * Biome::ALL.len());
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut failures = 0;
    let mut landings = 0;
    for (i, case) in cases.iter().enumerate() {
        let pair = case.as_array().unwrap();
        let unpack = |v: &Variant| LegacySave::read(v.as_bytes().unwrap()).unwrap();
        let before = unpack(&pair[0]);
        let after = unpack(&pair[1]);
        assert!(before.summary().creative && !after.summary().creative);
        let workshop = GameWorld::open(before, player).unwrap();
        let mut game = workshop.play_map(player).unwrap();
        let biome = Biome::ALL[i % Biome::ALL.len()];
        assert_eq!(game.land.biome, biome);
        let flat = i >= Biome::ALL.len();
        assert_eq!(!after.data.text("world_pack", "").is_empty(), flat);
        let title = if i == 0 {
            "Моя карта".to_string()
        } else {
            format!("Моя карта {}", i + 1)
        };
        assert_eq!(after.summary().title, title);
        game.title = title;
        let when = format!("{} · {}", game.title, biome.id());
        let Variant::PackedVector2Array(points) = &pair[2] else {
            panic!("{when}: нет точек высадки");
        };
        // 8 точек по миру, 3 у сундука, 3 высоты в каждой из 3 колонок.
        assert_eq!(
            points.len(),
            2 * (8 + 3 + 3 * 3),
            "{when}: неполная высадка"
        );
        for &[[x, y], [u, v]] in points.as_chunks::<2>().0 {
            let point = Vec2 { x, y };
            let expected = Vec2 { x: u, y: v };
            assert_eq!(workshop.stand_near(point), expected, "{when}, {point:?}");
            landings += 1;
        }
        failures += look::compare_save(
            &format!("{when}, мастерская"),
            unpack(&pair[0]).data,
            &workshop,
            true,
        );
        failures += look::compare_save(&when, after.data, &game, true);
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Godot и Rust начали обычную игру в {} мастерских, сверено высадок {landings}",
        cases.len()
    );
}
