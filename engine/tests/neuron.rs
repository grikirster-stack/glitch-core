//! Нейрон за пределами окна: команды, сохранение и настоящий луч между постройками.
use mur_glitch_core::{
    beams::GREEN,
    catalog::Machine,
    godot::Variant,
    skills::Skills,
    state::State,
    terrain::{Biome, WIDTH},
    world::{save, Command, GameWorld, NeuronOp, Outcome, Player},
    worldgen::Cell,
};
use NeuronOp::{Reset, Teach, Threshold, Weight};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const AT: Cell = Cell { x: 101, y: 9 };
const SOURCE: Cell = Cell { x: 98, y: 9 };
const OUTPUT: usize = AT.y as usize * WIDTH + AT.x as usize + 1;

fn lab() -> GameWorld {
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    w.build(Machine::Neuron, AT).unwrap();
    w.settle_beams();
    w
}

fn reopen(tree: &Variant) -> GameWorld {
    GameWorld::open(save::decode(&save::encode(tree)).unwrap(), PLAYER).unwrap()
}

fn press(w: &mut GameWorld, op: NeuronOp) -> String {
    let command = Command::Neuron { cell: AT, op };
    let mut bytes = Vec::new();
    command.write(&mut bytes);
    let mut input = &bytes[..];
    let read = Command::read(&mut input).unwrap();
    assert!(input.is_empty());
    assert_eq!(read, command);
    let Outcome::Words(words) = w.fulfil(read) else {
        panic!("нет ответа для {op:?}");
    };
    words
}

#[test]
fn old_lesson_reaches_neither_the_same_index_nor_the_replacement() {
    let mut w = lab();
    let i = w.building_at(AT).unwrap();
    w.build(Machine::Neuron, SOURCE).unwrap();
    w.pick_up(i).unwrap();
    // Строку постройки занял другой нейрон, а её клетку потом займёт зеркало.
    assert_eq!(w.building_at(SOURCE), Some(i));
    let before = w.digest();
    assert!(press(&mut w, Teach(true)).is_empty());
    assert_eq!(w.digest(), before);
    w.build(Machine::Mirror, AT).unwrap();
    let before = w.digest();
    assert_eq!(w.neuron(AT), None);
    assert_eq!(w.adjust_neuron(AT, Reset), None);
    assert!(press(&mut w, Teach(true)).is_empty());
    assert_eq!(w.digest(), before);
}

#[test]
fn crossing_the_threshold_switches_the_beam_without_a_logic_tick() {
    let mut w = lab();
    assert!(press(&mut w, Weight(2, -1)).is_empty());
    assert!(!w.beams.is_dirty());
    assert!(press(&mut w, Threshold(-1)).is_empty());
    assert!(w.neuron(AT).unwrap().firing);
    assert!(w.beams.is_dirty());
    w.settle_beams();
    let light = w.beams.light()[&OUTPUT];
    assert_eq!((light.any, light.strong), (GREEN, 0));
    assert!(press(&mut w, Threshold(1)).is_empty());
    assert!(!w.neuron(AT).unwrap().firing);
    w.settle_beams();
    assert!(!w.beams.light().contains_key(&OUTPUT));
    assert!(!press(&mut w, Reset).is_empty());
    assert_eq!(w.neuron(AT).unwrap().weights, [0; 4]);
}

#[test]
fn loaded_neuron_keeps_its_lessons_and_reconsiders_before_teaching() {
    let mut w = lab();
    w.build(Machine::Neuron, SOURCE).unwrap();
    w.adjust_neuron(SOURCE, Threshold(-1)).unwrap();
    w.settle_beams();
    assert!(w.neuron(AT).unwrap().input_lit(2));
    assert!(!press(&mut w, Teach(true)).is_empty());
    assert!(!press(&mut w, Teach(true)).is_empty());
    // При пороге 1 именно левый вход держит выход включённым.
    assert!(press(&mut w, Threshold(1)).is_empty());
    w.settle_beams();
    let trained = w.neuron(AT).unwrap();
    assert_eq!((trained.lessons, trained.mistakes), (2, 1));
    assert_eq!(
        (trained.total, trained.threshold, trained.firing),
        (1, 1, true)
    );

    let mut loaded = reopen(&w.save());
    assert_eq!(loaded.neuron(AT), Some(trained));
    assert_eq!(loaded.beams.light()[&OUTPUT].any, GREEN);
    loaded.adjust_neuron(SOURCE, Threshold(1)).unwrap();
    loaded.settle_beams();
    let stale = loaded.neuron(AT).unwrap();
    assert_eq!((stale.lit, stale.total, stale.firing), (0, 0, true));
    // Такта ещё не было. Урок сначала гасит выход, затем исправляет ошибку.
    assert!(!press(&mut loaded, Teach(true)).is_empty());
    let after = loaded.neuron(AT).unwrap();
    assert_eq!((after.lessons, after.mistakes), (3, 2));
    assert_eq!((after.threshold, after.firing), (0, true));
    assert_eq!(after.weights, trained.weights);
    assert!(loaded.beams.is_dirty());
}

#[test]
fn bad_weight_count_discards_all_weights_and_negative_counts_stay_zero() {
    let w = lab();
    let i = w.building_at(AT).unwrap();
    let mut tree = w.save();
    for (weights, expected) in [
        (vec![1, 2, 3], [0; 4]),
        (vec![1, 2, 3, 4, 5], [0; 4]),
        (vec![-99, 99, -2, 4], [-5, 5, -2, 4]),
    ] {
        let Variant::Array(machines) = tree.get_mut("machines").unwrap() else {
            unreachable!();
        };
        let row = &mut machines[i];
        row.set("weights", Variant::from_iter(weights));
        row.set("threshold", 88);
        row.set("lessons", -8);
        row.set("mistakes", -4);
        let loaded = reopen(&tree);
        let n = loaded.neuron(AT).unwrap();
        assert_eq!(n.weights, expected);
        assert_eq!((n.threshold, n.lessons, n.mistakes), (9, 0, 0));
        let saved = loaded.save();
        let fixed = &saved.list("machines")[loaded.building_at(AT).unwrap()];
        assert_eq!(fixed.int("lessons", -1), 0);
        assert_eq!(fixed.int("mistakes", -1), 0);
    }
}
