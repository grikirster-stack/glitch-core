//! Сверка самых старых миров со свежей выгрузкой tools/oldest_reference.gd.
#[path = "common/world.rs"]
mod look;

use look::{cell, compare, compare_light, compare_save, describe, player, tree};
use mur_glitch_core::{godot::Variant, legacy_save::LegacySave, world::GameWorld};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/oldest.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/oldest_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.list("worlds");
    let (mut failures, mut renewals) = (0, 0);
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let save_is_bare = save.data.get("game").unwrap().get("plants").is_none();
        let world = GameWorld::open(save, player(case)).expect("мир открывается");
        let when = format!("Старый мир {number}, {}", world.land.biome.id());
        let mut parts = describe(&world);
        let mut godot = tree(case, "save");
        // Игра сажает растения и туда, где в мире старше их порода, а ядро ищет им место.
        if save_is_bare {
            parts.retain(|(part, _)| *part != "plants");
            godot.get_mut("game").unwrap().set(
                "plants",
                world
                    .save()
                    .get("game")
                    .unwrap()
                    .get("plants")
                    .unwrap()
                    .clone(),
            );
        }
        parts.push(("signs", Variant::String(signs(&world))));
        let said: Vec<&str> = world.renewals.iter().map(|news| news.words()).collect();
        parts.push(("said", Variant::String(said.join("\n"))));
        renewals += said.len();
        failures += compare(&when, case, parts);
        failures += compare_save(&when, godot, &world, case.flag("whole", false));
        failures += compare_light(&when, case, &world);
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Godot и Rust открыли одинаково {} старых миров и достроили в них одно и то же: {renewals}",
        cases.len()
    );
}

/// Таблички руин с тайниками и дорожные таблички, `_all_signs` в инструменте. Две таблички у своих домов
/// игра держит отдельно и не двигает.
fn signs(world: &GameWorld) -> String {
    let ruins = world.land.ruins.iter().map(|ruin| {
        let sign = ruin.sign.map_or("-".to_owned(), cell);
        format!("ruin {sign}, {}", cell(ruin.chest))
    });
    let signs = world.land.signs.iter();
    let signs = signs.filter(|sign| !matches!(&*sign.title, "Мурград" | "Пекарня"));
    let signs = signs.map(|sign| format!("sign {} {}", cell(sign.cell), sign.title));
    ruins.chain(signs).collect::<Vec<_>>().join("\n")
}
