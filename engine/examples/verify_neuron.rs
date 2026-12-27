//! Уроки, повороты и загрузка нейрона по tools/neuron_reference.gd.
//! На входы светят четыре огонька. Окно отвечает до следующего такта логики.
use mur_glitch_core::{
    beams::{Device, STEPS},
    catalog::{balance::LOGIC_HZ, Machine, Tile},
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{Command, GameWorld, NeuronOp, Outcome, Player, Work},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    use Variant::{Int, String as Text};
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/neuron.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/neuron_reference.gd");
    let dump = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let steps = dump.as_array().unwrap();
    let Some(&Variant::Vector2i([x, y])) = steps[0].get("save").unwrap().get("cell") else {
        panic!("Нет клетки нейрона");
    };
    let cell = Cell { x, y };
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let mut masks = BTreeSet::new();
    let mut keys = BTreeSet::new();
    let (mut tick, mut lessons, mut loads) = (0, 0, 0);
    for (i, frame) in steps.iter().enumerate() {
        let (op, args) = frame.list("op").split_first().unwrap();
        let op = op.as_str().unwrap();
        let at = format!("Шаг {i}, {op} {args:?}");
        let mut note = String::new();
        match (op, args) {
            ("open", []) if i == 0 => {
                for (dx, dy) in STEPS[..4].iter().copied() {
                    for d in 0..=2 {
                        w.set_tile(x + dx * d, y + dy * d, Tile::AIR.0);
                    }
                    w.build(Machine::Ember, lamp(cell, dx, dy)).unwrap();
                }
                w.build(Machine::Neuron, cell).unwrap();
                w.beams.clock(0., w.cells.tiles());
            }
            ("input", [Int(mask)]) => {
                let mask = u8::try_from(*mask).unwrap();
                assert!(mask < 16);
                masks.insert((w.neuron(cell).unwrap().dir, mask));
                light(&mut w, cell, mask);
                tick += 1;
                let seconds = (f64::from(tick) + 0.5) / f64::from(LOGIC_HZ);
                assert!(w.beams.clock(seconds, w.cells.tiles()), "{at}");
            }
            ("press", [Text(key)]) => {
                keys.insert(key.as_str());
                lessons += usize::from(matches!(key.as_str(), "yes" | "no"));
                let Outcome::Words(reply) = w.fulfil(Command::Neuron {
                    cell,
                    op: button(key),
                }) else {
                    panic!("{at}, нет ответа на команду");
                };
                note = reply;
            }
            ("turn", []) => {
                w.turn(w.building_at(cell).unwrap()).unwrap();
                // После поворота Godot сбрасывает оба прохода входов.
                light(&mut w, cell, 0);
            }
            ("load", [record]) => {
                let mut data = w.save();
                let Some(Variant::Array(machines)) = data.get_mut("machines") else {
                    panic!("{at}, нет построек");
                };
                let machine = &mut machines[w.building_at(cell).unwrap()];
                if loads == 0 {
                    // Первая загрузка — только что выученный нейрон. Затем запись с выбросами.
                    check_save(machine, record, &at);
                }
                *machine = record.clone();
                w = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
                tick = 0;
                w.beams.clock(0., w.cells.tiles());
                loads += 1;
            }
            _ => panic!("Неизвестная команда: {at}"),
        }
        w.settle_beams();
        assert_eq!(
            frame.get("note"),
            Some(&Variant::String(note)),
            "{at}, ответ"
        );
        check(&w, cell, frame, &at);
        if matches!(op, "open" | "load" | "turn") || i + 1 == steps.len() {
            let file = w.save();
            let machine = &file.list("machines")[w.building_at(cell).unwrap()];
            check_save(machine, frame.get("save").unwrap(), &at);
        }
    }
    assert_eq!(masks.len(), 4 * 16);
    assert_eq!(loads, 2);
    assert_eq!(keys.len(), 13, "Кнопки: {keys:?}");
    println!(
        "Нейрон совпал — шагов {}, уроков {lessons}, загрузок {loads}",
        steps.len()
    );
}

fn lamp(cell: Cell, dx: i32, dy: i32) -> Cell {
    Cell {
        x: cell.x + 2 * dx,
        y: cell.y + 2 * dy,
    }
}

/// Уголь нужен и в сохранении: при загрузке лучи строятся заново.
fn light(w: &mut GameWorld, cell: Cell, mask: u8) {
    for (side, &(dx, dy)) in STEPS[..4].iter().enumerate() {
        let i = w.building_at(lamp(cell, dx, dy)).unwrap();
        let Work::Ember(ember) = &mut w.buildings[i].work else {
            panic!()
        };
        let on = mask & (1 << side) != 0;
        ember.coal = i32::from(on);
        let index = w.beams.placed()[i].cell;
        let source = w.beams.at_mut(index).unwrap();
        source.dir = (side as u8 + 2) % 4;
        source.device = Device::Ember {
            color: side as u8 + 1,
            on,
        };
    }
    w.settle_beams();
}

fn button(key: &str) -> NeuronOp {
    match key {
        "yes" => NeuronOp::Teach(true),
        "no" => NeuronOp::Teach(false),
        "reset" => NeuronOp::Reset,
        "t+" => NeuronOp::Threshold(1),
        "t-" => NeuronOp::Threshold(-1),
        _ => match key.as_bytes() {
            [b'w', sign @ (b'+' | b'-'), b':', side @ b'0'..=b'3'] => NeuronOp::Weight(
                usize::from(*side - b'0'),
                if *sign == b'+' { 1 } else { -1 },
            ),
            _ => panic!("Неизвестная кнопка {key}"),
        },
    }
}

fn check(w: &GameWorld, cell: Cell, frame: &Variant, at: &str) {
    let n = w.neuron(cell).unwrap();
    let beam = w
        .beams
        .segments()
        .iter()
        .find(|s| s.from == [cell.x, cell.y]);
    let color = beam.map_or(0, |s| {
        assert!(s.thin && usize::from(s.dir) == n.dir, "{at}, выход");
        s.color
    });
    for (key, value) in [
        ("dir", Variant::Int(n.dir as i64)),
        ("mask", n.lit.into()),
        (
            "sides",
            Variant::from_iter(n.input_sides().map(|side| side as i64)),
        ),
        ("weights", Variant::from_iter(n.weights)),
        ("threshold", n.threshold.into()),
        ("sum", n.total.into()),
        ("firing", n.firing.into()),
        ("color", color.into()),
        ("lessons", n.lessons.into()),
        ("mistakes", n.mistakes.into()),
    ] {
        assert_eq!(frame.get(key), Some(&value), "{at}, {key}");
    }
}

fn check_save(machine: &Variant, saved: &Variant, at: &str) {
    for key in [
        "cell",
        "kind",
        "dir",
        "weights",
        "threshold",
        "lessons",
        "mistakes",
        "beam_memory",
    ] {
        assert_eq!(machine.get(key), saved.get(key), "{at}, запись {key}");
    }
}
