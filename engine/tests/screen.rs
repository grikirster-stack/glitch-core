//! Табло между командами окна, загрузкой и перестройкой стены.
use mur_glitch_core::{
    catalog::Machine,
    godot::Variant,
    skills::Skills,
    state::State,
    terrain::Biome,
    world::{save, Command, Display, GameWorld, Outcome, Player, ScreenOp},
    worldgen::Cell,
};
use ScreenOp::{Alphabet, Character, Clear, Color, Cursor, Dot, Row};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const LEFT: Cell = Cell { x: 99, y: 9 };
const MID: Cell = Cell { x: 100, y: 9 };
const RIGHT: Cell = Cell { x: 101, y: 9 };

fn wall(cells: &[Cell]) -> GameWorld {
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    for &cell in cells {
        w.build(Machine::Screen, cell).unwrap();
    }
    w
}

fn reopen(tree: &Variant) -> GameWorld {
    GameWorld::open(save::decode(&save::encode(tree)).unwrap(), PLAYER).unwrap()
}

fn press(w: &mut GameWorld, cell: Cell, op: ScreenOp) -> bool {
    let sent = Command::Screen { cell, op };
    let mut bytes = Vec::new();
    sent.write(&mut bytes);
    let mut input = &bytes[..];
    let read = Command::read(&mut input).unwrap();
    assert_eq!(sent, read);
    assert!(input.is_empty());
    let Outcome::Is(ok) = w.fulfil(read) else {
        panic!("нет ответа для {op:?}");
    };
    ok
}

#[test]
fn commands_and_save_keep_the_reading_order_ink_and_cursor() {
    let down = Cell { x: 99, y: 10 };
    let apart = Cell { x: 102, y: 10 }; // Только угол касается правого экрана.
    let mut w = wall(&[RIGHT, down, MID, LEFT, apart]);
    let isolated = w.display(apart).unwrap();
    assert!(press(
        &mut w,
        down,
        Color {
            color: 5,
            all: true
        }
    ));
    assert!(press(&mut w, MID, Alphabet(1)));
    assert!(press(
        &mut w,
        RIGHT,
        Color {
            color: 2,
            all: false
        }
    ));
    let letter = Character(Display::index_of('ж').unwrap());
    assert!(press(&mut w, LEFT, letter));
    assert!(press(&mut w, MID, Row(0, 0x83)));
    let dot = Dot { dot: 63, on: true };
    assert!(press(&mut w, MID, dot));
    assert!(press(&mut w, MID, dot));
    assert!(press(&mut w, down, Cursor));

    let board = w.displays(MID);
    let cells: Vec<_> = board.iter().map(|s| s.cell).collect();
    assert_eq!(cells, [LEFT, MID, RIGHT, down]);
    assert!(board.iter().all(|s| s.abc == 1));
    assert_eq!(board[0].letter(), Some('Ж'));
    assert_eq!(board[0].cursor, 3);
    assert_eq!(board[1].dots, [0x83, 0, 0, 0, 0, 0, 0, 1]);
    assert_eq!((board[1].color, board[2].color), (5, 2));
    let loaded = reopen(&w.save());
    assert_eq!(loaded.displays(down), board);
    assert_eq!(loaded.displays(apart), [isolated]);
}

#[test]
fn joining_then_removing_a_bridge_restores_the_other_heads_cursor() {
    let mut w = wall(&[RIGHT, LEFT]);
    assert!(press(&mut w, RIGHT, Character(0)));
    w.build(Machine::Screen, MID).unwrap();
    assert!(press(&mut w, RIGHT, Character(1)));
    assert!(press(&mut w, RIGHT, Clear(false)));
    assert_eq!(w.display(LEFT).unwrap().cursor, 3);
    assert!(press(&mut w, LEFT, Row(0, 0xff)));
    assert!(press(&mut w, MID, Clear(true)));
    assert_eq!(w.display(LEFT).unwrap().dots, [0; 8]);
    assert_eq!(w.display(LEFT).unwrap().cursor, 0);

    let mut loaded = reopen(&w.save());
    let i = loaded.building_at(MID).unwrap();
    loaded.pick_up(i).unwrap();
    let right = loaded.display(RIGHT).unwrap();
    assert_eq!(right.cursor, 1);
    assert!(press(&mut loaded, LEFT, Alphabet(1)));
    assert_eq!(loaded.displays(RIGHT), [right]);
    assert_eq!(loaded.display(LEFT).unwrap().abc, 1);
}

#[test]
fn bad_or_late_commands_leave_the_world_untouched() {
    let mut w = wall(&[MID, RIGHT]);
    let before = w.digest();
    assert!(!press(&mut w, MID, Character(usize::MAX)));
    assert!(!press(&mut w, MID, Row(8, 255)));
    assert_eq!(w.digest(), before);

    let i = w.building_at(MID).unwrap();
    w.pick_up(i).unwrap();
    assert_eq!(w.building_at(RIGHT), Some(i));
    assert!(w.displays(MID).is_empty());
    assert!(!press(&mut w, MID, Character(0)));
    w.build(Machine::Mirror, MID).unwrap();
    let before = w.digest();
    assert_eq!(w.display(MID), None);
    assert!(!press(&mut w, MID, Alphabet(1)));
    assert_eq!(w.digest(), before);
    assert_eq!(w.display(RIGHT).unwrap().dots, [0; 8]);
}

#[test]
fn loading_and_resaving_normalizes_the_screen_but_keeps_other_fields() {
    let w = wall(&[LEFT, RIGHT]);
    let mut tree = w.save();
    let Variant::Array(rows) = tree.get_mut("machines").unwrap() else {
        unreachable!();
    };
    let left = &mut rows[w.building_at(LEFT).unwrap()];
    left.set("dots", Variant::from_iter([-1, 257, 3, 4, 5, 6, 7, 8]));
    left.set("abc", -1);
    left.set("color", 9);
    left.set("cursor", 999);
    left.set("extension", 71);
    let right = &mut rows[w.building_at(RIGHT).unwrap()];
    right.set("dots", Variant::from_iter([1; 7]));
    right.set("color", 0);
    right.set("cursor", -2);

    let mut loaded = reopen(&tree);
    let s = loaded.display(LEFT).unwrap();
    assert_eq!(s.dots, [255, 1, 3, 4, 5, 6, 7, 8]);
    assert_eq!((s.color, s.abc, s.cursor), (7, 1, 128));
    assert!(press(&mut loaded, LEFT, Row(7, 9)));
    let saved = loaded.save();
    let rows = saved.list("machines");
    let left = &rows[loaded.building_at(LEFT).unwrap()];
    assert_eq!(left.int("extension", 0), 71);
    assert_eq!(left.int("cursor", -1), 128);
    let right = &rows[loaded.building_at(RIGHT).unwrap()];
    assert_eq!(right.get("dots"), Some(&Variant::from_iter([0; 8])));
    assert_eq!(right.int("color", -1), 1);
    assert_eq!(right.int("cursor", -1), 0);
}

#[test]
fn the_128th_panel_depends_on_the_start_and_direction_of_the_search() {
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    let at = |dx| Cell {
        x: MID.x + dx,
        y: MID.y,
    };
    for dx in -64..=64 {
        w.build(Machine::Screen, at(dx)).unwrap();
    }
    // От середины оба конца на одном расстоянии. Правый попадает в очередь первым.
    let group = w.displays(MID);
    assert_eq!(group.len(), 128);
    assert_eq!((group[0].cell, group[127].cell), (at(-63), at(64)));
    assert_eq!(w.displays(at(-64))[127].cell, at(63));
    assert!(press(&mut w, at(64), Character(0)));
    assert_eq!(w.display(at(-63)).unwrap().cursor, 128);
    assert_eq!(w.display(at(-64)).unwrap().cursor, 0);
}

// Огонёк слева от табло. Смену луча и такт разделяем, как в живом мире.
fn shine(w: &mut GameWorld, color: u8, tick: i64) {
    use mur_glitch_core::{beams::Device, catalog::balance::LOGIC_HZ, terrain::WIDTH};
    let from = MID.y as usize * WIDTH + MID.x as usize - 1;
    let source = w.beams.at_mut(from).unwrap();
    source.dir = 0;
    source.device = Device::Ember {
        color: color.max(1),
        on: color != 0,
    };
    w.settle_beams();
    w.clock_beams((tick as f64 + 0.01) / f64::from(LOGIC_HZ));
}

fn printer() -> GameWorld {
    let mut w = wall(&[MID, RIGHT]);
    w.build(Machine::Ember, LEFT).unwrap();
    shine(&mut w, 0, 0);
    shine(&mut w, 0, 1);
    w
}

#[test]
fn pulse_survives_rollback_but_not_loading_a_world_file() {
    let mut w = printer();
    shine(&mut w, 2, 2);
    shine(&mut w, 0, 3);
    assert_eq!(w.screen_bar(MID), 2);
    assert_eq!(w.screen_bar(RIGHT), 0);
    assert!(press(&mut w, RIGHT, Cursor));
    assert_eq!(w.screen_bar(RIGHT), 2);
    let reopened = reopen(&w.save());
    assert_eq!(reopened.screen_first(MID), 0);
    assert_eq!(reopened.screen_bar(RIGHT), 0);

    let mut back = GameWorld::from_snapshot(&w.snapshot()).unwrap();
    assert_eq!(back.screen_bar(RIGHT), 2);
    for game in [&mut w, &mut back] {
        shine(game, 1, 4);
        shine(game, 0, 5);
        assert_eq!(game.screen_first(MID), 0);
        assert_eq!(game.display(RIGHT).unwrap().letter(), Some('Ж'));
    }
    assert_eq!(w.digest(), back.digest());
}

#[test]
fn two_color_pulses_address_every_key_in_both_alphabets() {
    let mut w = printer();
    let mut tick = 1;
    for (abc, table) in Display::TABLES.into_iter().enumerate() {
        assert!(press(&mut w, MID, Alphabet(abc as u8)));
        for (i, ch) in table.chars().enumerate() {
            assert!(press(&mut w, MID, Cursor));
            for color in [i as u8 / 7 + 1, i as u8 % 7 + 1] {
                shine(&mut w, color, tick + 1);
                shine(&mut w, 0, tick + 2);
                tick += 2;
            }
            assert_eq!(
                w.display(MID).unwrap().dots,
                Display::glyph(Display::index_of(ch).unwrap()),
                "{ch}"
            );
            assert_eq!(w.display(MID).unwrap().cursor, 1);
            assert_eq!(w.screen_first(MID), 0);
        }
    }
}

// Та же схема из четырёх огоньков, что в сценарии Godot light_screen.
// Входы переключаем только рычагами. Всё остальное делает обычный ход игры.
#[test]
fn the_cat_can_print_scroll_and_clear_with_levers_alone() {
    use mur_glitch_core::world::Input;
    let cells = [99, 100, 101, 102, 103, 104].map(|x| Cell { x, y: 9 });
    let mut w = wall(&cells);
    let mut lamps = Vec::new();
    for (x, y, dir, ink) in [
        (96, 9, 0, 1),
        (100, 12, 3, 2),
        (102, 12, 3, 4),
        (101, 6, 1, 2),
    ] {
        let lamp = Cell { x, y };
        let (dx, dy) = mur_glitch_core::beams::STEPS[dir];
        let gate = Cell {
            x: x + dx,
            y: y + dy,
        };
        w.build(Machine::Ember, lamp).unwrap();
        w.build(Machine::Lever, gate).unwrap();
        lamps.push((lamp, gate, dir, ink));
    }
    let mut saved = w.save();
    let Variant::Array(rows) = saved.get_mut("machines").unwrap() else {
        panic!()
    };
    for &(lamp, _, dir, ink) in &lamps {
        let record = &mut rows[w.building_at(lamp).unwrap()];
        record.set("dir", dir as i64);
        record.set("color", ink);
        record.set("coal", 3);
    }
    let mut w = reopen(&saved);
    let wait = |w: &mut GameWorld, frames: usize| {
        for _ in 0..frames {
            w.play(Input::default());
        }
    };
    let change = |w: &mut GameWorld, bits: u8| {
        for (i, &(_, cell, _, _)) in lamps.iter().enumerate() {
            if bits & (1 << i) != 0 {
                w.flip(w.building_at(cell).unwrap());
            }
        }
        wait(w, 24);
    };
    let pulse = |w: &mut GameWorld, bits| {
        change(w, bits);
        change(w, bits);
    };
    let line = |w: &GameWorld| {
        w.displays(LEFT)
            .into_iter()
            .map(|d| d.letter().unwrap())
            .collect::<String>()
    };
    wait(&mut w, 36);
    for (text, expected) in [("МИР!", "МИР!  "), ("123", "ИР!123")] {
        for ch in text.chars() {
            let i = Display::TABLES[0].chars().position(|k| k == ch).unwrap() as u8;
            pulse(&mut w, i / 7 + 1);
            pulse(&mut w, i % 7 + 1);
        }
        assert_eq!(line(&w), expected);
    }
    pulse(&mut w, 1);
    assert_eq!(w.screen_bar(cells[5]), 1);
    wait(&mut w, 360);
    assert_eq!(w.screen_first(LEFT), 0);
    assert_eq!(line(&w), "ИР!123");
    pulse(&mut w, 8);
    assert_eq!(line(&w), "      ");
    assert_eq!(w.display(LEFT).unwrap().cursor, 0);
}
