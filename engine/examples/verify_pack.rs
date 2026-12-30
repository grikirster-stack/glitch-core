//! Повтор tools/pack_reference.gd: файл мира, с которым поднимают сервер. Сверяем, какой мир по нему построен, что встаёт в
//! мире, где уже живут, когда файл живому миру не подходит и что о мире и об ошибках в файле читает его автор.
#[path = "common/world.rs"]
mod look;

use look::{compare_part, player};
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    terrain::WIDTH,
    world::{GameWorld, Review, WorldFile},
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
        let mut world = file.found(case.int("seed", 0), player(case));
        failures += compare(&title, case, &world);
        failures += compare_wishes(&title, case, &world);
        let reports = [case.get("report").unwrap().clone(), file.report(&mut world)];
        let [godot, rust] = reports.map(sorted);
        failures += compare_part(&format!("{title}, сводка"), &godot, &rust);
        if let Some(map) = case.get("map").and_then(Variant::as_bytes) {
            failures += compare_map(&title, map, &file.picture(&mut world).pixels);
        }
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
    failures += dump
        .list("checks")
        .iter()
        .map(compare_review)
        .sum::<usize>();
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Файлы миров поняты одинаково: новых миров {}, живых {} (в них прибавилось построек {settled}), ответов {}, файлов с \
         ошибками {}",
        dump.list("fresh").len(),
        dump.list("late").len(),
        dump.list("answers").len(),
        dump.list("checks").len()
    );
}

/// Чего в сундуке соседа нет, ядро называет по номерам вещей, а Godot — как встретились.
fn sorted(mut report: Variant) -> Variant {
    if let Some(keeper) = report.get_mut("keeper") {
        for key in ["not_in_stock", "gathers"] {
            let mut items: Vec<String> = keeper
                .list(key)
                .iter()
                .filter_map(|item| Some(item.as_str()?.to_owned()))
                .collect();
            items.sort();
            if !items.is_empty() {
                keeper.set(key, items.iter().map(|item| &**item).collect::<Variant>());
            }
        }
    }
    report
}

/// О чём просят жители: где яблони посадил автор, там и просят яблоки.
fn compare_wishes(title: &str, case: &Variant, world: &GameWorld) -> usize {
    let wrong = case.list("wishes").iter().filter(|wish| {
        let wish: Vec<i64> = wish
            .as_array()
            .unwrap()
            .iter()
            .filter_map(Variant::as_int)
            .collect();
        let (item, need) = world.quest(wish[0] as usize, wish[1]);
        let is_same = (i64::from(item.0), need) == (wish[2], wish[3]);
        if !is_same {
            eprintln!("{title}, просьба\n  Godot {wish:?}\n  Rust  {item:?}, {need}");
        }
        !is_same
    });
    wrong.count()
}

/// Карта мира по точкам. На единицу краска расходится от округления.
fn compare_map(title: &str, godot: &[u8], rust: &[[u8; 4]]) -> usize {
    assert_eq!(godot.len(), rust.len() * 4, "{title}, размер карты");
    let dots = godot.chunks_exact(4).zip(rust).zip(0..);
    let far = |(one, other): (&u8, &u8)| one.abs_diff(*other) > 1;
    let wrong = dots.filter(|((godot, rust), _)| godot.iter().zip(*rust).any(far));
    let wrong: Vec<_> = wrong
        .map(|((godot, rust), i)| (i % (WIDTH * 2), i / (WIDTH * 2), godot, rust))
        .collect();
    if !wrong.is_empty() {
        let some = &wrong[..wrong.len().min(8)];
        eprintln!("{title}, точек карты {}: {some:?}", wrong.len());
    }
    usize::from(!wrong.is_empty())
}

/// «9.0» и «0.0..0.3» без лишних нулей: «9», «0..0.3».
fn plain(words: &str) -> String {
    let signs: Vec<char> = words.chars().collect();
    let is_digit = |i: usize| signs.get(i).is_some_and(char::is_ascii_digit);
    // Точка и ноль сразу после числа, а за ними числа уже нет.
    let is_tail = |i: usize| {
        signs[i..].starts_with(&['.', '0']) && i > 0 && is_digit(i - 1) && !is_digit(i + 2)
    };
    let kept = (0..signs.len()).filter(|&i| !is_tail(i) && !(i > 0 && is_tail(i - 1)));
    kept.map(|i| signs[i]).collect()
}

/// Что автор прочтёт о файле с ошибками. Целые числа Godot пишет с нулём после точки.
fn compare_review(check: &Variant) -> usize {
    let [text, errors, warnings] = check.as_array().unwrap() else {
        panic!("файл, ошибки и поправки");
    };
    let lines = |list: &Variant| -> Vec<String> {
        let list = list.as_array().unwrap().iter();
        list.map(|words| plain(words.as_str().unwrap())).collect()
    };
    let text = text.as_str().unwrap();
    let rust = Review::of(text);
    let parts = [
        ("ошибки", lines(errors), rust.errors),
        ("поправки", lines(warnings), rust.warnings),
    ];
    let wrong = parts.into_iter().filter(|(what, godot, rust)| {
        if godot != rust {
            eprintln!("{what} в {text:.120}\n  Godot {godot:#?}\n  Rust  {rust:#?}");
        }
        godot != rust
    });
    wrong.count()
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
