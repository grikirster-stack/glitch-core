//! Сверка свободной камеры с tools/editor_camera_reference.gd. Из выгрузки
//! повторяем только ввод, включая сохранение и повторное открытие мастерской.
use mur_glitch_core::{
    editor::Camera,
    godot::Variant,
    math::Vec2,
    world::{Clock, Pace},
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_camera.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_camera_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.as_array().expect("Ожидался массив сценариев");
    let mut seeds = BTreeSet::new();
    let mut done = BTreeSet::new();
    let mut steps = 0;
    let mut max_error = 0.0_f64;
    for case in cases {
        let seed = case.get("seed").unwrap().as_int().unwrap();
        seeds.insert(seed);
        let home = point(case.get("home").unwrap());
        let size = point(case.get("size").unwrap());
        let saved = case.get("saved").unwrap();
        let mut clock = Clock {
            pace: Pace::from_file(true, case.get("clock").unwrap().as_int().unwrap()),
            ..Clock::default()
        };
        let mut camera = Camera::open(size, home, saved, &mut clock);
        let actions = case.list("steps");
        assert!(!actions.is_empty(), "Сид {seed}: пустой сценарий");
        for (index, step) in actions.iter().enumerate() {
            let (name, args) = step.list("op").split_first().expect("Нет команды");
            let op = name.as_str().unwrap();
            let title = format!("Сид {seed}, шаг {index}, {op}");
            assert_eq!(op == "open", index == 0, "{title}: сначала нужна open");
            match (op, args) {
                ("open", []) => {}
                ("tick", [dt, dir, Variant::Bool(fast), Variant::Bool(ctrl)]) => {
                    camera.tick(dt.as_float().unwrap(), point(dir), *fast, *ctrl);
                }
                ("zoom", [n]) => camera.zoom_by(n.as_float().unwrap(), None),
                ("zoom", [n, at]) => camera.zoom_by(n.as_float().unwrap(), Some(point(at))),
                ("jump", [at]) => camera.jump_to(point(at)),
                ("size", [size]) => camera.resize(point(size)),
                ("restore", []) => {
                    let mut state = Variant::Nil;
                    camera.write(&mut state);
                    camera = Camera::open(camera.size(), home, &state, &mut clock);
                }
                ("drag", [delta]) => camera.drag(point(delta)),
                ("pan", [delta]) => camera.pan(point(delta)),
                ("pinch", [a, b]) => camera.begin_pinch(point(a), point(b)),
                ("move", [a, b]) => camera.pinch(point(a), point(b)),
                ("lift", []) => camera.end_pinch(),
                _ => panic!("{title}: неизвестная команда или аргументы {args:?}"),
            }
            done.insert(op);
            max_error = max_error.max(check(&camera, &clock, step, &title));
            steps += 1;
        }
    }
    assert!(steps > 0, "Камера не проверена");
    assert_eq!(seeds, BTreeSet::from([31337, 4242, 12345]));
    for op in [
        "open", "tick", "zoom", "jump", "size", "restore", "drag", "pan", "pinch", "move", "lift",
    ] {
        assert!(done.contains(op), "Не проверена команда {op}");
    }
    println!("Камера мастерской: {steps} шагов, наибольшее отклонение {max_error} пикс.");
}

fn point(value: &Variant) -> Vec2 {
    let &Variant::Vector2([x, y]) = value else {
        panic!("Ожидался Vector2, получено {value:?}");
    };
    Vec2 { x, y }
}

fn check(camera: &Camera, clock: &Clock, step: &Variant, title: &str) -> f64 {
    let get = |key| step.get(key).expect(key);
    assert_eq!(
        clock.pace.clock_mode(),
        get("clock").as_int().unwrap(),
        "{title}: часы"
    );
    for (field, actual) in [("zoom", camera.zoom()), ("target", camera.target())] {
        let expected = get(field).as_float().unwrap();
        assert!(
            (actual - expected).abs() <= 1e-12,
            "{title}, {field}: Rust {actual}, Godot {expected}"
        );
    }
    let &Variant::Rect2([x, y, w, h]) = get("rect") else {
        panic!("{title}: нет прямоугольника кадра");
    };
    let (origin, size) = camera.view_rect();
    let world = camera.screen_to_world(point(get("screen")));
    let back = camera.world_to_screen(world);
    let mut max_error = 0.0_f64;
    for (field, actual, expected) in [
        ("center", camera.center(), point(get("center"))),
        ("size", camera.size(), point(get("size"))),
        ("rect.position", origin, Vec2 { x, y }),
        ("rect.size", size, Vec2 { x: w, y: h }),
        ("world", world, point(get("world"))),
        ("back", back, point(get("back"))),
    ] {
        let error = actual.distance_to(expected);
        assert!(
            error <= 0.001,
            "{title}, {field}: Rust {actual:?}, Godot {expected:?}"
        );
        max_error = max_error.max(error);
    }
    max_error
}
