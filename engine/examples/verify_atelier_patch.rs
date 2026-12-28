//! Полоски и цвет до затемнения из tools/atelier_patch_reference.gd.
use mur_glitch_core::{canvas::Rect, cat::patch::Stitch, godot::Variant};

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/atelier_patch.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).expect("Нет эталона Atelier")).unwrap();
    let steps = data.list("steps");
    let (mut runs, mut draws, mut bright) = (0, 0, 0);
    let mut peak = 0f32;
    for (n, step) in steps.iter().enumerate() {
        let patch: Stitch<'_> = Stitch {
            cells: step
                .get("cells")
                .unwrap()
                .as_bytes()
                .unwrap()
                .try_into()
                .unwrap(),
            light: step.int("light", -1).try_into().unwrap(),
            shine: step.int("shine", -1).try_into().unwrap(),
        };
        let expected = step.list("runs");
        assert_eq!(patch.runs().count(), expected.len());
        for (r, entry) in patch.runs().zip(expected) {
            let want: Vec<_> = entry
                .as_array()
                .unwrap()
                .iter()
                .map(|v| u8::try_from(v.as_int().unwrap()).unwrap())
                .collect();
            assert_eq!(
                want,
                [r.x, r.y, r.len, r.color, r.glow as u8, r.shine],
                "Полоска {n}"
            );
            runs += 1;
        }
        let Some(&Variant::Rect2([x, y, w, h])) = step.get("torso") else {
            panic!()
        };
        let mut ink = step.list("draw").iter();
        patch.draw(
            Rect::new(x, y, w, h),
            step.int("facing", 0) < 0,
            step.float("flash", 0.),
            step.float("t", 0.),
            |rect, c, lit| {
                let [Variant::Rect2(area), Variant::Color(rgba)] =
                    ink.next().unwrap().as_array().unwrap()
                else {
                    panic!()
                };
                assert_eq!([rect.x, rect.y, rect.w, rect.h], *area, "Поза {n}");
                for (have, &want) in [c.r, c.g, c.b, c.a].into_iter().zip(rgba) {
                    let error = (have - want).abs();
                    assert!(
                        error < 0.000002,
                        "Кадр {n}, прямоугольник {rect:?}, цвет {have} вместо {want}"
                    );
                    peak = peak.max(error);
                }
                draws += 1;
                bright += usize::from(lit);
            },
        );
        assert!(ink.next().is_none(), "Пропущен рисунок на шаге {n}");
    }
    assert_eq!(steps.len(), 434);
    println!(
        "Кадров {}, полосок {runs}, прямоугольников {draws}, со свечением {bright}, ошибка {peak}",
        steps.len()
    );
}
