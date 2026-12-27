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
