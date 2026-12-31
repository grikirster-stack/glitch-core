//! Голова соседа: отдохнул — и строит новое из блоков своего сундука. Рисует ему служба рядом с сервером, а нет её или она молчит —
//! он собирает постройку по заготовкам.

use super::{chest_of, meadow, stock_of, GLADE, NAME, PLAYER};
use mur_glitch_core::{
    catalog::{Item, Tile},
    inventory::Stack,
    terrain::{HEIGHT, WIDTH},
    world::{
        save::{decode, encode},
        Crossing, GameWorld, Input, KeeperIdea, KeeperPlan, Turn,
    },
    worldgen::Cell,
};
use std::ops::RangeInclusive;

/// Отдыхает он две минуты: меньше файл мира не разрешает.
const REST: u32 = 2 * 60 + 5;
/// Столько он ждёт рисунка.
const PATIENCE: u32 = 10 * 60 + 5;
/// Столько строит что угодно: до площадки ему идти двадцать секунд, а несёт он по восемь блоков.
const BUILDS: u32 = 9 * 60;
const ROWS: [&str; 4] = ["S.G.S", "S.G.S", "SSSSS", "L...L"];

/// Поляна, где у соседа есть место под новое, запас блоков, а чинить нечего.
fn yard() -> (GameWorld, Cell) {
    yard_with(r#""sites": [-40, 90]"#)
}

/// Та же поляна, а где на ней строить — `sites`.
fn yard_with(sites: &str) -> (GameWorld, Cell) {
    let head = r#""pace": 4.0, "palette": ["LOG", "STONE", "GLASS"], "rest": 2,
        "prompt": "Любит прыгать и строит повыше.","#;
    let pack = GLADE.replace(r#""pace": 2.0,"#, &format!("{head} {sites},"));
    let (mut world, post) = meadow(&pack);
    think(&mut world, 90);
    let stock = [(Item::GLASS, 60), (Item::LOG, 60), (Item::STONE, 120)];
    let slots = &mut chest_of(&mut world, post).slots;
    slots.fill(Stack::EMPTY);
    for (slot, (item, count)) in slots.iter_mut().zip(stock) {
        *slot = Stack::new(item, count);
    }
    world.sower.nick = "Пушок".into();
    (world, post)
}

/// Столько секунд живёт один сосед, а остальной мир стоит. Ответ — что стало с его затеями.
fn think(world: &mut GameWorld, seconds: u32) -> Vec<KeeperIdea> {
    let mut ideas = Vec::new();
    for _ in 0..seconds * 60 {
        world.step_keeper();
        ideas.extend(world.take_keeper_ideas());
    }
    ideas
}

fn drawing(seq: i64, rows: &[&str]) -> KeeperPlan {
    let legend = [("S", "stone"), ("G", "GLASS"), ("L", " Log ")];
    KeeperPlan {
        seq,
        name: "Качели".into(),
        rows: rows.iter().copied().map(String::from).collect(),
        legend: legend.map(|(sign, key)| (sign.into(), key.into())).into(),
    }
}

fn span(cells: &[usize]) -> RangeInclusive<usize> {
    *cells.iter().min().unwrap()..=*cells.iter().max().unwrap()
}

/// Столбцы и ряды, в которых что-то сменилось.
fn changed(before: &[u8], world: &GameWorld) -> (Vec<usize>, Vec<usize>) {
    let now = world.cells.tiles();
    let changed = (0..WIDTH * HEIGHT).filter(|&i| before[i] != now[i]);
    changed.map(|i| (i % WIDTH, i / WIDTH)).unzip()
}

/// Кусок мира, в котором что-то сменилось, рядами.
fn changes(before: &[u8], world: &GameWorld) -> Vec<String> {
    let now = world.cells.tiles();
    let (columns, rows) = changed(before, world);
    let sign = |i: usize| match Tile(now[i]) {
        Tile::AIR => '.',
        Tile::STONE => 'S',
        Tile::GLASS => 'G',
        Tile::LOG => 'L',
        _ => '?',
    };
    let row = |y: usize| span(&columns).map(|x| sign(y * WIDTH + x)).collect();
    span(&rows).map(row).collect()
}

#[test]
fn rested_he_builds_something_new_from_his_own_blocks() {
    let (mut world, post) = yard();
    let ideas = think(&mut world, 40 * 60);
    let mut names = Vec::new();
    for pair in ideas.chunks(2) {
        let [KeeperIdea::Begins(name, blocks), rest @ ..] = pair else {
            panic!("{ideas:?}");
        };
        assert!(!names.contains(name), "«{name}» уже есть: {names:?}");
        names.push(name.clone());
        if let [end] = rest {
            let end = end.clone();
            assert_eq!(
                end,
                KeeperIdea::Ends(name.clone(), *blocks),
                "построил всё, что задумал"
            );
        }
    }
    assert!(names.len() > 3, "{ideas:?}");
    // Заготовку назвали мы, а не модель: её имя хроника говорит и там, где своего текста нет.
    let built = format!("Придумано и построено: «{}»", names[0]);
    let pages: Vec<_> = world.chronicle.pages(NAME, false).collect();
    assert!(
        pages[0].1.iter().any(|line| line.contains(&built)),
        "{pages:?}"
    );
    assert_eq!(world.keeper().unwrap().invented(), names.len() as i64);
    assert_eq!(world.keeper_ask(), None, "просить ему некого");
    assert!(
        stock_of(&mut world, post, Item::GLASS) < 60,
        "блоки он берёт из своего сундука"
    );
}

#[test]
fn the_drawing_he_was_sent_stands_in_his_yard() {
    let (mut world, _) = yard();
    world.help_keeper();
    assert_eq!(think(&mut world, REST), [KeeperIdea::Asks(1, 0)]);
    let (seq, ask) = world.keeper_ask().expect("просит рисунок");
    assert_eq!(seq, 1);
    assert_eq!(world.keeper().unwrap().asked(), Some(1));
    let ask = ask.to_json();
    for known in [
        "Любит прыгать",
        r#""w":16"#,
        r#""h":10"#,
        r#""key":"STONE""#,
        r#""have":"#,
        "Беседка",
    ] {
        assert!(ask.contains(known), "{known}: {ask}");
    }
    assert!(!ask.contains("Пушок"), "ников в просьбе нет: {ask}");

    let before = world.cells.tiles().to_vec();
    world.answer_keeper(&drawing(7, &ROWS));
    assert_eq!(think(&mut world, 5), [], "это ответ не на его просьбу");
    world.answer_keeper(&drawing(1, &ROWS));
    let (name, blocks) = ("Качели".to_owned(), 13);
    let built = [
        KeeperIdea::Begins(name.clone(), blocks),
        KeeperIdea::Ends(name, blocks),
    ];
    assert_eq!(think(&mut world, BUILDS)[..2], built);
    // Стоит он посреди площадки, а ниже — засыпанная под ней яма.
    let rows = changes(&before, &world);
    assert_eq!(rows[..4], ROWS.map(|row| format!(".....{row}......")));

    // Построил — отдохнул, и следующая просьба уже другая.
    let (seq, ask) = world.keeper_ask().unwrap();
    assert_eq!(seq, 2);
    assert!(
        ask.to_json().contains("Качели"),
        "прежнее он называет, чтобы не повторяться"
    );
}

#[test]
fn a_wrong_drawing_goes_back_with_the_reason_and_the_third_one_ends_it() {
    let (mut world, _) = yard();
    world.help_keeper();
    think(&mut world, REST);
    let before = world.cells.tiles().to_vec();
    let wrong = [
        (
            vec!["SSSSSSSSSSSSSSSSS"],
            "в строке 17 символов — на площадке помещается 16",
        ),
        (vec!["S....", ".....", "SSSSS"], "висит в воздухе блоков: 1"),
        (vec!["SXS", "SSS"], "символы без legend: X"),
    ];
    for (number, (rows, why)) in (1..).zip(&wrong) {
        world.answer_keeper(&drawing(number, rows));
        let ideas = think(&mut world, 5);
        let KeeperIdea::Refuses(said) = &ideas[0] else {
            panic!("{ideas:?}");
        };
        assert!(said.starts_with(why), "{said}");
        if number < 3 {
            assert_eq!(ideas[1..], [KeeperIdea::Asks(number + 1, number)]);
            let (seq, ask) = world.keeper_ask().unwrap();
            assert_eq!(seq, number + 1);
            assert!(ask.to_json().contains(why));
        }
    }
    assert_eq!(
        world.keeper().unwrap().asked(),
        None,
        "передумал и отдыхает"
    );
    assert!(
        world.cells.tiles() == before,
        "ничего лишнего он не построил"
    );
    assert_eq!(think(&mut world, REST), [KeeperIdea::Asks(4, 0)]);
}

#[test]
fn nobody_answers_and_he_builds_it_himself() {
    let (mut world, _) = yard();
    world.help_keeper();
    assert_eq!(think(&mut world, REST), [KeeperIdea::Asks(1, 0)]);
    let ideas = think(&mut world, PATIENCE);
    assert!(
        matches!(ideas[..], [KeeperIdea::Begins(..), ..]),
        "{ideas:?}"
    );
}

#[test]
fn he_asks_and_builds_alike_at_the_server_at_a_guest_and_after_a_save() {
    let (mut world, _) = yard();
    world.help_keeper();
    think(&mut world, REST);
    world.share_turn();
    let mut guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    let saved = decode(&encode(&world.save())).unwrap();
    let mut opened = GameWorld::open(saved, PLAYER).unwrap();
    let asked = world.keeper_ask().unwrap();
    assert_eq!(
        guest.digest(),
        world.digest(),
        "вопрос сервера мира не меняет"
    );
    let again = opened
        .keeper_ask()
        .expect("после записи он ждёт того же рисунка");
    assert_eq!(again.0, asked.0);
    assert_eq!(again.1.get("palette"), asked.1.get("palette"));

    let turn = |crossings: Vec<Crossing>| Turn {
        unix: 1_800_000_000,
        crossings,
        inputs: vec![Input::default()],
        deeds: Vec::new(),
    };
    let answer = turn(vec![Crossing::Plan(drawing(1, &ROWS).into())]);
    let later = turn(Vec::new());
    for step in 0..20 * 60 {
        let turn = if step == 0 { &answer } else { &later };
        for world in [&mut world, &mut guest] {
            world.take_turn(turn);
        }
        if step % 60 == 0 {
            assert_eq!(guest.digest(), world.digest(), "секунда {}", step / 60);
        }
    }
    assert_eq!(world.keeper().unwrap().invented(), 1);
    opened.answer_keeper(&drawing(1, &ROWS));
    let ideas = think(&mut opened, BUILDS);
    assert!(
        matches!(
            ideas[..],
            [KeeperIdea::Begins(..), KeeperIdea::Ends(..), ..]
        ),
        "{ideas:?}"
    );
}

#[test]
fn without_named_yards_he_finds_a_glade_and_leaves_it_to_whoever_came_first() {
    let build = |lamp: Option<(usize, usize)>| {
        let (mut world, _) = yard_with(r#""auto_sites": 2, "site": [6, 4]"#);
        world.help_keeper();
        assert_eq!(think(&mut world, REST), [KeeperIdea::Asks(1, 0)]);
        // Пока он ждёт рисунка, на поляне ставят фонарь.
        if let Some((x, y)) = lamp {
            world.set_tile(x as i32, y as i32, Tile::STONE.0);
        }
        let before = world.cells.tiles().to_vec();
        world.answer_keeper(&drawing(1, &ROWS));
        let ideas = think(&mut world, BUILDS);
        assert!(
            matches!(ideas[..2], [KeeperIdea::Begins(..), KeeperIdea::Ends(..)]),
            "{ideas:?}"
        );
        let (columns, rows) = changed(&before, &world);
        (span(&columns), span(&rows))
    };
    let (columns, rows) = build(None);
    let lamp = columns.start() + 1;
    let (moved, _) = build(Some((lamp, *rows.start())));
    assert_eq!(moved.clone().count(), columns.count(), "постройка та же");
    assert!(!moved.contains(&lamp), "{lamp} и {moved:?}");
}
