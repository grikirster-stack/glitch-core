//! Светопечать по tools/screen_print_reference.gd. Входы подают настоящие
//! огоньки у краёв табло. Между перестроениями идут только такты логики.
use mur_glitch_core::{
    beams::{Device, STEPS},
    catalog::{balance::LOGIC_HZ, Machine, Tile},
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{Command, GameWorld, Outcome, Player, ScreenOp},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    use Variant::{Array, Int, String as Text, Vector2i};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/screen_print.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/screen_print_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let mut cells = Vec::new();
    for at in data.list("cells") {
        let &Vector2i([x, y]) = at else {
            panic!("Не клетка: {at:?}")
        };
        w.set_tile(x, y, Tile::AIR.0);
        w.build(Machine::Screen, Cell { x, y }).unwrap();
        cells.push(Cell { x, y });
    }
    assert_eq!(cells.len(), 10);
    let mut lamps = Vec::new();
    let (mut tick, mut commands, mut loads) = (0, 0, 0);
    let steps = data.list("steps");
    w.clock_beams(0.);
    for (i, step) in steps.iter().enumerate() {
        let op = step.list("op");
        match op {
            [Text(name), Int(n), Array(rays)] if name == "tick" => {
                shine(&mut w, &cells, &mut lamps, rays);
                for _ in 0..*n {
                    tick += 1;
                    w.clock_beams(seconds(tick));
                }
            }
            [Text(name), Int(index), Int(act), Int(arg)] if name == "cmd" => {
                let cell = cells[*index as usize];
                let op = operation(*act, *arg);
                let result = w.fulfil(Command::Screen { cell, op });
                assert_eq!(result, Outcome::Is(true), "Шаг {i}, команда {act}, {arg}");
                commands += 1;
            }
            [Text(name)] if name == "load" => {
                let data = w.save();
                w = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
                w.clock_beams(seconds(tick));
                loads += 1;
            }
            _ => panic!("Шаг {i}, неизвестная команда {op:?}"),
        }
        let state = step.list("state");
        assert_eq!(state.len(), cells.len(), "Шаг {i}, число экранов");
        for (&cell, saved) in cells.iter().zip(state) {
            let d = w.display(cell).unwrap();
            let actual = [
                Variant::PackedByteArray(d.dots.to_vec()),
                d.color.into(),
                d.abc.into(),
                Int(d.cursor as i64),
                w.screen_first(cell).into(),
                w.screen_bar(cell).into(),
            ];
            assert_eq!(
                actual.as_slice(),
                saved.as_array().unwrap(),
                "Шаг {i}, такт {tick}, {cell:?}, {op:?}"
            );
        }
    }
    assert!(tick > 100 && commands > 0 && loads == 1);
    println!(
        "Светопечать совпала — шагов {}, тактов {tick}, команд {commands}",
        steps.len()
    );
}

fn seconds(tick: i64) -> f64 {
    (tick as f64 + 0.01) / f64::from(LOGIC_HZ)
}

fn shine(w: &mut GameWorld, cells: &[Cell], lamps: &mut Vec<usize>, rays: &[Variant]) {
    use Variant::Int;
    for index in lamps.drain(..) {
        let source = w.beams.at_mut(index).unwrap();
        source.device = Device::Ember {
            color: 1,
            on: false,
        };
    }
    for ray in rays {
        let [Int(i), Int(dir), Int(color)] = ray.as_array().unwrap() else {
            panic!("{ray:?}")
        };
        let target = cells[*i as usize];
        let (dx, dy) = STEPS[*dir as usize];
        let cell = Cell {
            x: target.x - dx,
            y: target.y - dy,
        };
        if w.building_at(cell).is_none() {
            w.set_tile(cell.x, cell.y, Tile::AIR.0);
            w.build(Machine::Ember, cell).unwrap();
        }
        let index = cell.y as usize * WIDTH + cell.x as usize;
        let source = w.beams.at_mut(index).unwrap();
        assert!(matches!(source.device, Device::Ember { .. }), "{cell:?}");
        source.dir = *dir as u8;
        source.device = Device::Ember {
            color: *color as u8,
            on: true,
        };
        lamps.push(index);
    }
    // Даже два пустых прохода подряд дают логике новый набор входов.
    w.beams.mark_dirty();
    w.settle_beams();
}

fn operation(act: i64, arg: i64) -> ScreenOp {
    match act {
        1 => ScreenOp::Character(arg as usize),
        2 => ScreenOp::Color {
            color: (arg & 7) as u8,
            all: arg & 8 != 0,
        },
        4 => ScreenOp::Clear(arg == 1),
        5 => ScreenOp::Alphabet(arg as u8),
        6 => ScreenOp::Cursor,
        _ => panic!("Неизвестная команда {act}"),
    }
}
