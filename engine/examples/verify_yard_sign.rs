//! Дощечки, рисунок и плавное появление надписей по tools/yard_sign_reference.gd.
use mur_glitch_core::{
    body::cell_of,
    canvas::{Canvas, Draw, Rect},
    catalog::{Rgba, Tile},
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::{Cell, Lake, Place},
    yard_sign::{board_label, boards_for, draw, position, visible, Board, Fade},
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/yard_sign.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/yard_sign_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let cases = data.as_array().unwrap();
    assert!(
        cases.len() >= 10,
        "Проверены не все сочетания деревни и озёр"
    );
    let visibility = yard();
    let mut sizes = BTreeSet::new();
    let mut marks = BTreeSet::new();
    let (mut frames, mut commands, mut boundary, mut hidden) = (0, 0, false, false);
    for (n, case) in cases.iter().enumerate() {
        let at = position(cell(case, "camp"));
        assert_eq!(at, point(case, "at"), "Указатель {n}, место");
        let village = cell(case, "village").x;
        let mode = match case.int("mode", -1) {
            0 => Place::Surface,
            1 => Place::Sky,
            2 => Place::Deep,
            other => panic!("Неизвестный вид деревни {other}"),
        };
        let village = (village >= 0).then_some((village, mode));
        let lakes: Vec<_> = case.list("lakes").iter().map(lake).collect();
        let boards = boards_for(cell_of(at).0, village, &lakes);
        sizes.insert(boards.len());
        assert_eq!(boards.len(), case.list("boards").len(), "Указатель {n}");
        assert_eq!(boards.len(), case.list("lines").len(), "Указатель {n}");
        for (i, board) in boards.iter().enumerate() {
            let raw = &case.list("boards")[i];
            let line = case.list("lines")[i].as_str().unwrap();
            let mark = raw.text("mark", "?");
            marks.insert(mark);
            let dir = if board.to_right { 1 } else { -1 };
            assert_eq!(dir, raw.int("dir", 0), "Указатель {n}, {i}");
            assert_eq!(board.text, line, "Указатель {n}, {i}");
            assert!(line.contains(raw.text("text", "?")) && line.contains(mark));
        }
        let mut fade = Fade::default();
        assert!(
            case.list("steps").len() >= 12,
            "Указатель {n}, не все кадры"
        );
        for (i, step) in case.list("steps").iter().enumerate() {
            let id = format!("Указатель {n}, кадр {i}");
            let eye = point(step, "eye");
            let show = visibility[usize::from(step.flag("stands", false))];
            assert_eq!(step.get("visible"), Some(&Variant::Bool(show)), "{id}");
            fade.step(step.float("dt", f64::NAN), eye, at, show);
            let alpha = step.float("alpha", f64::NAN);
            let actual = fade.alpha();
            assert!(
                (actual - alpha).abs() < 1e-12,
                "{id}, непрозрачность {actual} вместо {alpha}"
            );
            let expected = step.get("draw").unwrap().as_array().unwrap();
            let ours = if show {
                picture(&boards, &fade)
            } else {
                Vec::new()
            };
            assert_eq!(ours.len(), expected.len(), "{id}, число команд");
            for (k, command) in ours.iter().enumerate() {
                assert_eq!(*command, expected[k], "{id}, команда {k}");
            }
            boundary |= show && eye.distance_to(at) == 140.;
            hidden |= !show && actual > 0.;
            frames += 1;
            commands += ours.len();
        }
    }
    assert_eq!(sizes, BTreeSet::from([0, 1, 2]));
    assert_eq!(marks, BTreeSet::from(["", "↑", "↓"]));
    assert!(
        boundary && hidden,
        "Нужны граница 140 и исчезновение дерева"
    );
    let count = cases.len();
    println!("Указатель совпал — вариантов {count}, кадров {frames}, команд {commands}");
}

/// Проверяем обе видимости на настоящем лугу до и после разборки дерева.
fn yard() -> [bool; 2] {
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new(31337, Biome::Meadow, player);
    let before = visible(&w);
    let camp = w.land.camp;
    for y in camp.y - 22..=camp.y {
        for x in camp.x - 15..=camp.x + 15 {
            w.set_tile(x, y, Tile::AIR.0);
        }
    }
    let shown = [visible(&w), before];
    assert_eq!(shown, [false, true]);
    shown
}

fn cell(case: &Variant, key: &str) -> Cell {
    let Some(&Variant::Vector2i([x, y])) = case.get(key) else {
        panic!("Нет клетки {key}");
    };
    Cell { x, y }
}

fn point(case: &Variant, key: &str) -> Vec2 {
    let Some(&Variant::Vector2([x, y])) = case.get(key) else {
        panic!("Нет точки {key}");
    };
    Vec2 { x, y }
}

fn lake(value: &Variant) -> Lake {
    let row = value.as_array().unwrap();
    let number = |v: &Variant| v.as_int().unwrap() as i32;
    Lake {
        x: number(&row[0]),
        w: number(&row[1]),
        y: number(&row[2]),
        depth: number(&row[3]),
        fish: row.get(4).map(number),
    }
}

fn picture(boards: &[Board], fade: &Fade) -> Vec<Variant> {
    let point = |p: Vec2| Variant::Vector2([p.x, p.y]);
    let ink = |c: Rgba| Variant::Color([c.r, c.g, c.b, c.a]);
    let rect = |r: Rect, c| {
        let bounds = Variant::Rect2([r.x, r.y, r.w, r.h]);
        Variant::Array(vec!["rect".into(), bounds, ink(c)])
    };
    let mut canvas = Canvas::default();
    draw(&mut canvas, boards);
    let mut out = Vec::new();
    for command in canvas.list {
        out.push(match command {
            Draw::Rect(r, c) => rect(r, c),
            Draw::Triangle([a, b, d], c) => {
                Variant::Array(vec!["tri".into(), point(a), point(b), point(d), ink(c)])
            }
            other => panic!("Лишняя команда указателя {other:?}"),
        });
    }
    if fade.readable() {
        for (i, board) in boards.iter().enumerate() {
            // Эталон заменяет метрику системного шрифта шестью точками на знак.
            let width = board.text.chars().count() as f32 * 6.;
            let (r, bg, at, fg) = board_label(i, boards.len(), width, fade.alpha());
            out.push(rect(r, bg));
            let line = Variant::String(board.text.clone());
            out.push(Variant::Array(vec![
                "text".into(),
                point(at),
                line,
                ink(fg),
            ]));
        }
    }
    out
}
