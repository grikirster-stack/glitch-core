//! Повтор tools/pack_reference.gd: файл мира, с которым поднимают сервер. Сверяем, какой мир по нему построен, что встаёт в
//! мире, где уже живут, и когда файл живому миру не подходит.
#[path = "common/world.rs"]
mod look;

use look::{compare_part, player};
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    terrain::WIDTH,
    world::{GameWorld, WorldFile},
    worldgen::Cell,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/pack.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/pack_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let mut failures = 0;
    for case in dump.list("fresh") {
        let title = format!(
            "новый {}, сид {}",
            case.text("pack", ""),
            case.int("seed", 0)
        );
        let file = WorldFile::read(case.text("text", "")).expect("файл мира читается");
        assert_eq!(file.seed.unwrap_or(-1), case.int("named", -2), "{title}");
        failures += compare(&title, case, &file.found(case.int("seed", 0), player(case)));
    }
    let mut settled = 0;
    for case in dump.list("late") {
        let title = format!("живой {}", case.text("pack", ""));
        let file = WorldFile::read(case.text("text", "")).expect("файл мира читается");
        let saved = case.get("file").and_then(Variant::as_bytes).unwrap();
        let mut save = LegacySave::read(saved).expect("сохранение читается");
        assert_eq!(file.refresh(&mut save), Ok(true), "{title}");
        assert_eq!(case.text("note", ""), "file", "{title}");
        let before = save.data.list("machines").len();
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        world.count_cargo();
        settled += world.buildings.len() - before;
        failures += compare(&title, case, &world);
    }
    for (n, answer) in dump.list("answers").iter().enumerate() {
        let [old, new, why] = answer.as_array().unwrap() else {
            panic!("ответ из трёх частей");
        };
        failures += usize::from(!agrees(n, old, new, why.as_str().unwrap()));
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Файлы миров поняты одинаково: новых миров {}, живых {} (в них прибавилось построек {settled}), ответов {}",
        dump.list("fresh").len(),
        dump.list("late").len(),
        dump.list("answers").len()
    );
}

/// Пустят ли новый файл в мир с прежним, и что скажут, если нет.
fn agrees(n: usize, old: &Variant, new: &Variant, why: &str) -> bool {
    let mut save = LegacySave { data: Variant::Nil };
    save.data.set("world_pack", old.clone());
    let rust = match WorldFile::read(new.as_str().unwrap()) {
        Some(file) => file.refresh(&mut save).err().unwrap_or_default(),
        None => "в файле мира ошибки",
    };
    if rust != why {
        eprintln!("Ответ {n}\n  Godot «{why}»\n  Rust  «{rust}»");
    }
    rust == why
}

/// Постройки, клетки, котолёт и рассказ автора.
fn compare(title: &str, case: &Variant, world: &GameWorld) -> usize {
    let tree = world.save();
    let by_cell = |machines: &[Variant]| {
        let mut machines = machines.to_vec();
        machines.sort_by_key(|machine| format!("{:?}", machine.get("cell")));
        Variant::Array(machines)
    };
    let machines = [case, &tree].map(|tree| by_cell(tree.list("machines")));
    let mut failures = compare_part(&format!("{title}, постройки"), &machines[0], &machines[1]);
    let tiles = case.get("tiles").and_then(Variant::as_bytes).unwrap();
    let wrong: Vec<_> = tiles
        .iter()
        .zip(world.cells.tiles())
        .zip(0..)
        .filter(|((godot, rust), _)| godot != rust)
        .map(|((godot, rust), i)| (i % WIDTH, i / WIDTH, godot, rust))
        .collect();
    if !wrong.is_empty() {
        let some = &wrong[..wrong.len().min(8)];
        eprintln!("{title}, клеток {}: {some:?}", wrong.len());
        failures += 1;
    }
    let rocket = world.voyage.rocket.as_ref().map(|rocket| rocket.cell);
    let rocket = rocket.unwrap_or(Cell { x: -1, y: -1 });
    if case.get("rocket") != Some(&rocket.into()) {
        eprintln!(
            "{title}, котолёт\n  Godot {:?}\n  Rust  {rocket:?}",
            case.get("rocket")
        );
        failures += 1;
    }
    let (godot, rust) = (case.text("told", ""), told(world));
    let lines = godot.lines().zip(rust.lines());
    let wrong = lines.filter(|(godot, rust)| godot != rust);
    let wrong = wrong.inspect(|(godot, rust)| {
        eprintln!("{title}, рассказ\n  Godot {godot}\n  Rust  {rust}");
    });
    let lines = [godot, &rust].map(|told| told.lines().count());
    failures + wrong.count() + usize::from(lines[0] != lines[1])
}

/// `_told` в инструменте: вступление, имена и вид жителей, свои рецепты и журнал.
fn told(world: &GameWorld) -> String {
    let (title, intro) = world.host_intro().expect("автор рассказал о мире");
    let mut told = vec![title.to_owned()];
    told.extend(intro.iter().cloned());
    let villagers = world.villagers.iter().enumerate();
    told.extend(villagers.map(|(npc, villager)| {
        let look = villager.body.look.0;
        format!("житель {}, {look}", world.npc_name(npc))
    }));
    let usual = GameWorld::new(1, world.land.biome, player(&Variant::Nil));
    let own = &world.catalog.recipes()[usual.catalog.recipes().len()..];
    told.extend(own.iter().map(|recipe| {
        let parts = recipe.inputs().iter();
        let parts: Vec<_> = parts
            .map(|(item, count)| format!("{}×{count}", item.0))
            .collect();
        format!(
            "рецепт {}×{}: {}",
            recipe.out.0,
            recipe.amount,
            parts.join(" ")
        )
    }));
    let chapters = world.tales().chapters;
    let chapters = chapters.iter();
    told.extend(chapters.map(|chapter| format!("глава {}: {}", chapter.title, chapter.text)));
    told.join("\n")
}
