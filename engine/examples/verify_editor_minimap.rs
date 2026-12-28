//! Пошаговая сверка карты мастерской с tools/editor_minimap_reference.gd.
use mur_glitch_core::{
    catalog::{Item, Tile},
    editor::{
        map::{self, Map, HEIGHT, WIDTH},
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    world::{GameWorld, Player},
    worldgen::Cell,
};
fn point(value: &Variant) -> Vec2 {
    let &Variant::Vector2([x, y]) = value else {
        panic!("Ожидался Vector2, получено {value:?}");
    };
    Vec2 { x, y }
}
fn cell(v: &Variant) -> Cell {
    let &Variant::Vector2i([x, y]) = v else {
        panic!("Не клетка: {v:?}");
    };
    Cell { x, y }
}

fn main() {
    use Variant::Int;
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_minimap.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_minimap_reference.gd");
    let dump = Variant::decode(&file).expect("Нет дампа");
    assert_eq!(dump.int("seed", -1), 31337);
    let save = LegacySave::read(dump.get("save").unwrap().as_bytes().unwrap()).unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).unwrap();
    assert!(world.is_workshop());
    world.begin_editing();
    let mut map = Map::default();
    let palette = Palette::new(&world.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    let mut history = History::default();
    let mut ticks = 0;
    let mut published = 0;
    let mut ready = map.pixels().to_vec();
    let frames = dump.list("frames");
    for (n, frame) in frames.iter().enumerate() {
        let (op, args) = frame.list("op").split_first().unwrap();
        let mut fresh = false;
        match (op.as_str().unwrap(), args) {
            ("tick", [Int(count)]) => {
                for _ in 0..*count {
                    fresh |= map.tick(&world);
                    ticks += 1;
                }
            }
            (op, [Int(x), Int(y), rest @ ..]) => {
                let at = Cell {
                    x: (*x).try_into().unwrap(),
                    y: (*y).try_into().unwrap(),
                };
                let erase = op == "erase" || matches!((op, rest), ("tile", [Int(0)]));
                match (op, rest) {
                    ("tile", [Int(0)]) => {}
                    ("tile", [Int(id)]) => {
                        tools.pick(&palette, Brush::Tile(Tile((*id).try_into().unwrap())))
                    }
                    ("place", [kind]) => tools.pick(
                        &palette,
                        Brush::Item(match kind.as_str() {
                            Some("Mirror") => Item::MIRROR,
                            Some("Chest") => Item::CHEST,
                            _ => panic!("{kind:?}"),
                        }),
                    ),
                    ("erase", []) => {}
                    _ => panic!("Кадр {n}, {op}"),
                }
                history.stroke_to(&mut world, &tools, at, erase, true);
                assert!(history.finish(&world), "Кадр {n}, {op} {args:?}");
            }
            _ => panic!("Кадр {n}, {op:?}"),
        }
        assert_eq!(map.column() as i64, frame.int("col", -1), "Кадр {n}");
        assert_eq!(fresh, frame.flag("fresh", !fresh), "Кадр {n}");
        let bytes = frame.get("rgba").unwrap().as_bytes().unwrap();
        assert_eq!(bytes.len(), WIDTH * HEIGHT * 4);
        for (i, pixel) in bytes.chunks_exact(4).enumerate() {
            let (x, y) = (i % WIDTH, i / WIDTH);
            let want = u32::from_be_bytes([0, pixel[0], pixel[1], pixel[2]]);
            assert_eq!(map.pending_pixel(x, y), want, "Кадр {n}, ({x},{y})");
            if fresh {
                ready[i] = want;
            }
            assert_eq!(map.pixels()[i], ready[i], "Кадр {n}, экран ({x},{y})");
        }
        published += usize::from(fresh);
        let cells = frame.list("cells");
        assert_eq!(world.buildings.len(), cells.len(), "Кадр {n}");
        for c in cells {
            assert!(world.building_at(cell(c)).is_some(), "Кадр {n}, {c:?}");
        }
    }
    assert_eq!((frames.len(), ticks, published), (20, 60, 3));
    let mut jumps = 0;
    let mut error = 0.0f64;
    for view in dump.list("views") {
        let mut camera = world
            .open_editor_camera(point(view.get("size").unwrap()))
            .unwrap();
        camera.jump_to(Vec2::new(0., 0.));
        let rect = view.list("rect");
        let (origin, size) = (point(&rect[0]), point(&rect[1]));
        let mut grab = false;
        for step in view.list("steps") {
            let (op, args) = step.list("op").split_first().unwrap();
            let mut used = false;
            match (op.as_str().unwrap(), args) {
                ("press" | "drag", [p]) => {
                    let at = point(p);
                    if op.as_str() == Some("press") {
                        let d = at - origin;
                        grab = d.x >= 0. && d.y >= 0. && d.x < size.x && d.y < size.y;
                        used = grab;
                    }
                    if grab {
                        camera.jump_to(map::jump(at, origin, size));
                    }
                }
                ("lift", []) => grab = false,
                _ => panic!("{op:?}"),
            }
            assert_eq!(step.flag("used", !used), used, "{jumps}");
            assert_eq!(step.flag("grab", !grab), grab, "{jumps}");
            let want = point(step.get("center").unwrap());
            error = error.max(camera.center().distance_to(want));
            assert!(
                error < 0.003,
                "Шаг {jumps}: {:?} вместо {want:?}",
                camera.center()
            );
            jumps += 1;
        }
    }
    assert_eq!(jumps, 42);
    println!(
        "Кадров {}, обновлений {published}, пикселей {}, действий {jumps}, ошибка {error}",
        frames.len(),
        WIDTH * HEIGHT * frames.len()
    );
}
