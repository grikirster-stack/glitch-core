//! Встреча с Пушком, яблоко и дорога в Мурград по tools/yard_apple_reference.gd.
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Pace, Player, Purse},
    worldgen::Place,
    yard,
};
use std::collections::BTreeMap;

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/yard_apple.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/yard_apple_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let cases = data.as_array().unwrap();
    assert_eq!(cases.len(), 8, "Шесть дорог, мир без деревни и мастерская");
    let (mut steps, mut loads, mut waits, mut rewards) = (0, 0, 0, 0);
    for case in cases {
        let run = case.text("run", "");
        let receipt = format!("neighbour_{run}");
        let creative = case.flag("creative", false);
        let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
        route(&mut w, case);
        if creative {
            w.clock.pace = Pace::Workshop;
        }
        let purse = Purse {
            fish: Some(0),
            ..Purse::default()
        };
        w.take_purse(purse, run.parse().unwrap());
        w.hero.position = w.neighbour.pos;
        let mut files = BTreeMap::new();
        let mut bubble = String::new();
        for (i, step) in case.list("steps").iter().enumerate() {
            let (name, args) = step.list("op").split_first().unwrap();
            let op = name.as_str().unwrap();
            let at = format!("Забег {run}, шаг {i}, {op} {args:?}");
            let mut answer = None;
            match (op, args) {
                ("open", []) => assert!(i == 0 && yard::visible(&w), "{at}"),
                ("add", [Variant::Int(n)]) => {
                    let apples = Stack::new(Item::APPLE, (*n).try_into().unwrap());
                    assert!(w.bag.add(&w.catalog, apples).is_empty(), "{at}");
                }
                ("stands", [Variant::Bool(on)]) => {
                    w.land.has_yard = *on;
                    assert_eq!(yard::visible(&w), *on, "{at}");
                }
                ("talk", []) => answer = w.ask_neighbour(),
                ("press", [dt]) => {
                    let seat = yard::home(w.land.camp);
                    let stands = yard::visible(&w);
                    w.neighbour
                        .step(dt.as_float().unwrap(), w.hero.position, stands, || seat);
                    answer = w.press_neighbour();
                    if let Some(line) = &answer {
                        bubble.clone_from(line);
                    } else {
                        waits += 1;
                    }
                    assert_eq!(w.neighbour.say, bubble, "{at}, облачко");
                }
                ("save", [Variant::Int(slot)]) => {
                    let data = w.save();
                    let game = data.get("game").unwrap();
                    assert_eq!(game.text("fish_run", ""), run, "{at}");
                    assert_eq!(game.int("neighbour_state", -1), w.neighbour_state(), "{at}");
                    files.insert(*slot, (save::encode(&data), w.bag.clone()));
                }
                ("load", [Variant::Int(slot)]) => {
                    let (file, bag) = &files[slot];
                    // При откате мира расписка за яблоко остаётся в профиле.
                    let purse = std::mem::take(&mut w.purse);
                    w = GameWorld::open(save::decode(file).unwrap(), PLAYER).unwrap();
                    w.take_purse(purse, -1);
                    assert_eq!(&w.bag, bag, "{at}, рюкзак");
                    assert!(yard::visible(&w), "{at}, пропал двор");
                    route(&mut w, case);
                    loads += 1;
                }
                _ => panic!("Неизвестный шаг: {at}"),
            }
            let line = step.text("line", "?");
            let note = answer.as_deref().map(yard::note).unwrap_or_default();
            assert_eq!(
                answer.as_deref(),
                (!line.is_empty()).then_some(line),
                "{at}"
            );
            assert_eq!(note, step.text("note", "?"), "{at}, уведомление");
            assert_eq!(w.neighbour.say_t, step.float("say_t", -1.), "{at}, время");
            assert_eq!(w.neighbour_state(), step.int("state", -1), "{at}, задание");
            assert_eq!(
                w.neighbour_marker(),
                step.text("marker", "?"),
                "{at}, метка"
            );
            let apples = i64::from(w.bag.count_of(Item::APPLE));
            assert_eq!(apples, step.int("apples", -1), "{at}, яблоки");
            let fish = step.int("fish", -1);
            assert_eq!(w.purse.fish.is_none(), creative, "{at}, мастерская");
            assert_eq!(w.purse.fish.unwrap_or_default(), fish, "{at}, кошелёк");
            let paid = w.purse.paid.get(&receipt).copied();
            assert_eq!(paid, (fish > 0).then_some(1), "{at}, расписка");
            steps += 1;
        }
        rewards += usize::from(w.purse.paid.contains_key(&receipt));
    }
    assert_eq!((steps, loads, waits, rewards), (92, 2, 2, 7));
    println!("Яблоко для Пушка — шагов {steps}, загрузок {loads}, пауз {waits}, наград {rewards}");
}

/// Сохраняем настоящее крыльцо и ствол. Указанная в эталоне сторона деревни
/// отсчитывается от лагеря, а отрицательный столбец означает отсутствие деревни.
fn route(w: &mut GameWorld, case: &Variant) {
    let x = |key| match case.get(key) {
        Some(Variant::Vector2i([x, _])) => *x,
        _ => panic!("Нет клетки {key}"),
    };
    let village = x("village");
    if village < 0 {
        w.land.village = None;
        return;
    }
    let town = w.land.village.as_mut().unwrap();
    town.cell.x = w.land.camp.x + (village - x("camp"));
    town.place = match case.int("mode", -1) {
        0 => Place::Surface,
        1 => Place::Sky,
        2 => Place::Deep,
        mode => panic!("Неизвестное место деревни {mode}"),
    };
}
