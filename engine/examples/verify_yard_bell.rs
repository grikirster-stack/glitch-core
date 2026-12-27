//! Колокольчик и Пушок у Большого дерева по tools/yard_bell_reference.gd.
use mur_glitch_core::{
    canvas::{Canvas, Draw},
    godot::Variant,
    math::Vec2,
    street::Swing,
    worldgen::Cell,
    yard::{bell_center, bell_pos, home, near, perch, Neighbour, NAME},
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/yard_bell.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/yard_bell_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let steps = data.as_array().unwrap();
    let Some(&Variant::Vector2i([x, y])) = steps.first().and_then(|s| s.get("camp")) else {
        panic!("Нет лагеря");
    };
    let camp = Cell { x, y };
    let porch = home(camp);
    let mut n = Neighbour::new(camp);
    let mut swing = Swing::default();
    let (mut replies, mut commands) = (0, 0);
    let (mut boundary, mut hidden) = (false, false);
    let (mut above, mut below) = (false, false);
    for (i, step) in steps.iter().enumerate() {
        let hero = point(step.get("hero").unwrap());
        let dt = step.float("dt", f64::NAN);
        let stands = step.flag("stands", false);
        let solid = step.get("solid").unwrap().as_array().unwrap();
        let seat = perch(porch, |c| {
            c.x == porch.x && solid.contains(&Variant::from(c.y - porch.y))
        });
        n.step(dt, hero, stands, || seat);
        swing.step(dt);
        let close = near(camp, hero, stands);
        let replied = if step.flag("ring", false) {
            assert!(close, "Кадр {i}, герой не дотянулся до колокольчика");
            swing.sway();
            n.ring(stands)
        } else {
            false
        };
        for (key, value) in [
            ("camp", Variant::from(camp)),
            ("at", bell_pos(camp).into()),
            ("center", bell_center(camp).into()),
            ("near", close.into()),
            ("visible", stands.into()),
            ("replied", replied.into()),
            ("rings", n.rings.into()),
            ("home", porch.into()),
            ("perch", seat.into()),
            ("pos", n.pos.into()),
            ("shown", stands.into()),
            ("awake", n.awake.into()),
            ("show_name", n.show_name.into()),
            ("name", NAME.into()),
            ("facing", n.facing.into()),
            ("say", n.say.as_str().into()),
        ] {
            assert_eq!(Some(&value), step.get(key), "Кадр {i}, {key}");
        }
        for (key, value) in [
            ("swing", swing.remaining()),
            ("angle", swing.angle()),
            ("breath", n.breath),
            ("say_t", n.say_t),
        ] {
            let expected = step.float(key, f64::NAN);
            assert!(
                (value - expected).abs() < 1e-12,
                "Кадр {i}, {key} — {value} вместо {expected}"
            );
        }
        commands += check_draw(&swing, step, i);
        replies += u32::from(replied);
        boundary |= stands && hero.distance_to(bell_center(camp)) == 28.;
        hidden |= !stands && swing.remaining() > 0.;
        above |= seat.y == porch.y - 40;
        below |= seat.y == porch.y + 40;
    }
    assert!(boundary && hidden, "Нужны край досягаемости и скрытие");
    assert!(above && below, "Не проверены обе границы поиска опоры");
    let rings = n.rings;
    assert!(
        replies >= 2 && replies < rings,
        "Нужен повторный звон во время реплики и после неё"
    );
    let frames = steps.len();
    println!(
        "Двор совпал — кадров {frames}, звонков {rings}, ответов {replies}, команд {commands}"
    );
}

fn point(v: &Variant) -> Vec2 {
    let &Variant::Vector2([x, y]) = v else {
        panic!("Не точка: {v:?}");
    };
    Vec2 { x, y }
}

/// В покое одна полоса — прямоугольник. В движении её рисуют два треугольника.
/// Сверяем все четыре угла с результатом Transform2D в Godot, включая скрытые кадры.
fn check_draw(swing: &Swing, step: &Variant, frame: usize) -> usize {
    let mut canvas = Canvas::default();
    swing.draw(&mut canvas);
    let count = canvas.list.len();
    let mut commands = canvas.list.into_iter();
    let expected = step.list("draw");
    assert_eq!(expected.len(), 20, "Кадр {frame}, число полос");
    for (i, strip) in expected.iter().enumerate() {
        let at = format!("Кадр {frame}, полоса {i}");
        let (corners, color) = match commands.next() {
            Some(Draw::Rect(r, color)) => {
                let a = Vec2 { x: r.x, y: r.y };
                let b = Vec2 {
                    x: r.right(),
                    y: r.y,
                };
                let c = Vec2 {
                    x: r.right(),
                    y: r.bottom(),
                };
                let d = Vec2 {
                    x: r.x,
                    y: r.bottom(),
                };
                ([a, b, c, d], color)
            }
            Some(Draw::Triangle([a, b, c], color)) => {
                let Some(Draw::Triangle([p, q, d], other)) = commands.next() else {
                    panic!("{at}, нет второго треугольника");
                };
                assert_eq!((p, q, other), (a, c, color), "{at}, стык треугольников");
                ([a, b, c, d], color)
            }
            other => panic!("{at}, неожиданная команда {other:?}"),
        };
        if i == 5 {
            assert_eq!(
                corners[0],
                point(step.get("pivot").unwrap()),
                "{at}, подвес"
            );
        }
        let [a, b, c, d, ink] = strip.as_array().unwrap() else {
            panic!("{at}, неверная запись");
        };
        let actual = Variant::Color([color.r, color.g, color.b, color.a]);
        assert_eq!(actual, *ink, "{at}, цвет");
        for (p, q) in corners.into_iter().zip([a, b, c, d].map(point)) {
            assert!(p.distance_to(q) <= 0.00001, "{at}, {p:?} вместо {q:?}");
        }
    }
    assert!(commands.next().is_none(), "Кадр {frame}, лишние команды");
    count
}
