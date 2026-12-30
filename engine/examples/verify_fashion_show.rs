//! Показ в Мурграде и награды за него по tools/fashion_show_reference.gd.
use mur_glitch_core::{
    atelier::show::{praise, thanks_note, wears, world_note, Score, Show, MIN_CELLS, SEE},
    godot::{ConfigFile, Variant},
    world::NPCS,
};

/// Номер вне списка — первый или последний житель.
fn shown_name(index: i64) -> &'static str {
    NPCS[index.clamp(0, NPCS.len() as i64 - 1) as usize].name
}

fn samples(data: &Variant) {
    assert_eq!(MIN_CELLS as i64, data.int("min_cells", -1));
    assert_eq!(SEE, data.float("see", -1.));
    for key in ["wears", "audience", "praise", "worlds"] {
        assert!(!data.list(key).is_empty(), "Нет образцов {key}");
    }
    for sample in data.list("wears") {
        let dressed = sample.get("cells").unwrap().as_bytes().is_some_and(wears);
        assert_eq!(
            sample.get("wears"),
            Some(&Variant::Bool(dressed)),
            "{sample:?}"
        );
    }
    for sample in data.list("audience") {
        // В вектор жителей ядра попадают только живые узлы, которые остаются в мире.
        let all = sample
            .list("members")
            .iter()
            .filter(|v| v.as_int() == Some(1))
            .count();
        assert_eq!(all as i64, sample.int("count", -1), "{sample:?}");
    }
    for sample in data.list("praise") {
        let i = sample.get("index").unwrap().as_int().unwrap();
        assert_eq!(shown_name(i), sample.text("name", "?"), "житель {i}");
        assert_eq!(praise(i), sample.text("praise", "?"), "житель {i}");
    }
    for sample in data.list("worlds") {
        let biome = sample.get("biome").unwrap().as_str().unwrap();
        assert_eq!(
            world_note(biome, true),
            sample.text("fresh", "?"),
            "{biome}"
        );
        assert_eq!(
            world_note(biome, false),
            sample.text("again", "?"),
            "{biome}"
        );
    }
}

fn profile(case: &Variant) -> usize {
    let mut cfg = ConfigFile::default();
    for (k, v) in &case.get("initial").unwrap().as_dictionary().unwrap().0 {
        cfg.set("atelier", k.as_str().unwrap(), v.clone());
    }
    let mut score = Score::read(&cfg);
    let mut show = Show::default();
    let steps = case.list("steps");
    assert!(!steps.is_empty());
    for (index, step) in steps.iter().enumerate() {
        let op = step.list("op");
        let day = step.int("day", -1);
        let biome = step.text("biome", "?");
        let mut say = "";
        let mut notes = Vec::new();
        let mut fanfare = false;
        match op[0].as_str().unwrap() {
            "open" => {}
            "reset" => show = Show::default(),
            "add" => {
                score.add(op[1].as_int().unwrap());
            }
            "visit" => {
                let i = op[1].as_int().unwrap();
                let all: usize = step.int("all", -1).try_into().unwrap();
                let cells = step.get("cells").unwrap().as_bytes().unwrap();
                if show.notice(
                    i.try_into().unwrap(),
                    cells,
                    day,
                    step.float("distance", f64::NAN),
                    step.flag("inside", false),
                    step.flag("creative", false),
                ) {
                    say = praise(i);
                    score.add(1);
                    let seen = show.seen_on(day);
                    notes.push(Variant::String(thanks_note(shown_name(i), seen, all)));
                    if seen >= all {
                        fanfare = score.award(biome);
                        notes.push(Variant::String(world_note(biome, fanfare)));
                    }
                }
            }
            _ => panic!("Неизвестный шаг {op:?}"),
        }
        let label = format!("{biome}, смена {day}, шаг {index} {op:?}");
        assert_eq!(show.seen_on(day) as i64, step.int("seen", -1), "{label}");
        assert_eq!(
            show.seen_on(day - 1) as i64,
            step.int("previous", -1),
            "{label}"
        );
        assert_eq!(say, step.text("say", "?"), "{label}");
        assert_eq!(
            notes,
            step.get("notes").unwrap().as_array().unwrap(),
            "{label}"
        );
        assert_eq!(
            step.get("fanfare"),
            Some(&Variant::Bool(fanfare)),
            "{label}"
        );
        assert_eq!(score.thanks, step.int("thanks", -1), "{label}");
        let guides: Vec<_> = score
            .guides
            .biomes()
            .map(|b| Variant::String(b.into()))
            .collect();
        assert_eq!(
            guides,
            step.get("world_guides").unwrap().as_array().unwrap(),
            "{label}"
        );
        let mut saved = ConfigFile::default();
        score.write(&mut saved);
        let restored = Score::read(&saved);
        assert_eq!(restored.thanks, score.thanks, "{label}");
        assert_eq!(restored.guides, score.guides, "{label}");
    }
    steps.len()
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/fashion_show.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    samples(&data);
    let cases = data.list("cases");
    let steps: usize = cases.iter().map(profile).sum();
    assert_eq!(steps, 90);
    println!("Профилей {}, шагов показа {steps}", cases.len());
}
