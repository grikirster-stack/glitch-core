//! Счёт смены, строка ленты и карточка утра по tools/day_recap_reference.gd.
use mur_glitch_core::{
    godot::Variant,
    world::recap::{goal, Marks, Report, Shift},
};

fn marks(value: &Variant) -> Marks {
    let number = |key| value.get(key).unwrap().as_int().unwrap();
    Marks {
        mined: number("mined"),
        ore: number("ore"),
        crafted: number("crafted"),
        kills: number("kills"),
        explored: number("explored"),
        placed: number("placed"),
        fish: number("fish"),
    }
}

fn check_counts(day: i64, stage: &str, got: Marks, expected: &Variant) {
    // В отличие от marks, словарь итогов содержит только положительные счётчики.
    let mut keys = 0;
    for (key, n) in [
        ("mined", got.mined),
        ("ore", got.ore),
        ("crafted", got.crafted),
        ("kills", got.kills),
        ("explored", got.explored),
        ("placed", got.placed),
        ("fish", got.fish),
    ] {
        assert_eq!(n, expected.int(key, 0), "день {day}, {stage}, {key}");
        keys += usize::from(n > 0);
    }
    assert_eq!(
        keys,
        expected.as_dictionary().unwrap().0.len(),
        "день {day}, {stage}"
    );
}

fn check_card(day: i64, report: Option<Report>, step: &Variant) {
    let expected = step.get("report").unwrap();
    let empty = expected.as_dictionary().unwrap().0.is_empty();
    assert_eq!(report.is_none(), empty, "день {day}, наличие карточки");
    let lines: [String; 5] = if let Some(report) = report {
        assert_eq!(report.day, expected.int("day", -1), "день {day}");
        assert_eq!(report.bonus, expected.int("bonus", -1), "день {day}");
        check_counts(
            day,
            "карточка",
            report.counts,
            expected.get("counts").unwrap(),
        );
        [
            report.line(),
            report.title(),
            report.reward(step.int("net", 0)),
            report.facts().join("  ·  "),
            goal(
                step.text("text", ""),
                step.int("have", 0),
                step.int("need", 0),
            ),
        ]
    } else {
        Default::default()
    };
    for (key, line) in ["line", "title", "reward", "facts", "goal"]
        .into_iter()
        .zip(lines)
    {
        assert_eq!(
            line,
            step.get(key).unwrap().as_str().unwrap(),
            "день {day}, {key}"
        );
    }
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/day_recap.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let steps = data.as_array().unwrap();
    assert_eq!(steps.len(), 15);
    let mut shift = Shift::default();
    let mut cards = 0;
    for step in steps {
        let day = step.get("day").unwrap().as_int().unwrap();
        let now = marks(step.get("marks").unwrap());
        check_counts(
            day,
            "до сброса",
            shift.counts(now),
            step.get("counts").unwrap(),
        );
        let report = match step.text("op", "") {
            "reset" => {
                shift.reset(now);
                None
            }
            "dawn" => {
                let enabled = !step.flag("mission", false) && !step.flag("creative", false);
                shift.finish(day, now, step.int("bonus", 0), enabled)
            }
            op => panic!("Неизвестный шаг {op:?}"),
        };
        cards += usize::from(report.is_some());
        check_card(day, report, step);
        let after = Marks {
            fish: 0,
            placed: 0,
            ..now
        };
        check_counts(
            day,
            "после сброса",
            shift.counts(after),
            step.get("after").unwrap(),
        );
    }
    println!("Шагов {}, карточек {cards}", steps.len());
}
