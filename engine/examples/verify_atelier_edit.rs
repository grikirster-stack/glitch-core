//! Реальные шаги AtelierEditor и чтение гардероба из tools/atelier_edit_reference.gd.
use mur_glitch_core::{
    atelier::{
        Atelier,
        Canvas::{self, Chest, Hat},
    },
    godot::{ConfigFile, Variant},
};

fn index(v: &Variant) -> usize {
    v.as_int().unwrap().try_into().unwrap_or(usize::MAX)
}

fn check(state: &Atelier, canvas: Canvas, note: &str, step: &Variant) {
    let used = state.cells(canvas).iter().filter(|&&c| c != 0).count() as i64;
    assert_eq!(canvas == Hat, step.flag("hat_mode", false));
    assert_eq!(note, step.text("note", "?"));
    assert_eq!(state.threads(), step.int("total", -1));
    assert_eq!(state.here(canvas), step.int("here", -1));
    assert_eq!(used, step.int("used", -1));
    assert_eq!(state.free(), step.int("free", -1));
    let saved = ConfigFile::parse(state.text().as_bytes()).unwrap();
    for field in ["chest", "hat", "wardrobe", "outfit", "outfits", "spools"] {
        assert_eq!(saved.get("atelier", field), step.get(field), "{field}");
    }
    assert_eq!(&Atelier::read(&saved), state);
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/atelier_edit.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let cases = data.list("cases");
    assert!(!cases.is_empty());
    let mut count = 0;
    let mut refused = 0;
    let mut painted = 0;
    for case in cases {
        let mut cfg = ConfigFile::default();
        let initial = case.get("initial").unwrap().as_dictionary().unwrap();
        for (k, v) in &initial.0 {
            cfg.set("atelier", k.as_str().unwrap(), v.clone());
        }
        let mut state = Atelier::read(&cfg);
        let mut canvas = Chest;
        let mut note = "";
        let steps = case.list("steps");
        assert!(!steps.is_empty());
        for step in steps {
            let op = step.list("op");
            match op[0].as_str().unwrap() {
                "open" => {
                    canvas = Chest;
                    note = "";
                }
                "hat" => {
                    let next = if op[1] == Variant::Bool(true) {
                        Hat
                    } else {
                        Chest
                    };
                    if canvas != next {
                        canvas = next;
                        note = "";
                    }
                }
                "wear" => {
                    state.wear(index(&op[1]));
                    note = "";
                }
                "paint" => {
                    let color = index(&op[2]).try_into().unwrap_or(u8::MAX);
                    let result = state.paint(canvas, index(&op[1]), color);
                    note = result.err().unwrap_or("");
                    painted += usize::from(result == Ok(true));
                    refused += usize::from(result.is_err());
                }
                "clear" => {
                    state.clear(canvas);
                    note = "";
                }
                _ => panic!("Неизвестный шаг {op:?}"),
            }
            count += 1;
            check(&state, canvas, note, step);
        }
    }
    println!(
        "Профилей {}, шагов {count}, изменений {painted}, отказов {refused}",
        cases.len()
    );
}
