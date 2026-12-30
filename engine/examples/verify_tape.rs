//! Повтор tools/tape_reference.gd: лента заводного котика, правка из окна, слова о программе, перфокарты
//! и задачки.
use mur_glitch_core::{
    catalog::Catalog,
    clockwork::{
        cards::{self, Card},
        tasks::{Run, Solved},
        Cmd, Tape, Why,
    },
    godot::Variant,
    terrain::Biome,
    world::Console,
};
use std::fmt::Debug;

/// Карту без названия зовут по месту в списке.
const PLACE: usize = 7;

fn main() {
    let default = format!("{}/target/tape.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(path).expect("Сначала запустите tools/tape_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let mut check = Check::default();
    let catalog = Catalog::new(Biome::Meadow);
    for (i, asked) in dump.list("tapes").iter().enumerate() {
        check.tape(&format!("лента {i}"), asked, &catalog);
    }
    let mut edits = 0;
    for (i, steps) in dump.list("edits").iter().enumerate() {
        let mut tape = Tape::default();
        for (step, asked) in items(steps).iter().enumerate() {
            check.edit(&format!("правка {i}, шаг {step}"), asked, &mut tape);
            edits += 1;
        }
    }
    let mut list = Vec::new();
    for (i, asked) in dump.list("cards").iter().enumerate() {
        check.card(&format!("карта {i}"), asked, &mut list);
    }
    for (i, asked) in dump.list("runs").iter().enumerate() {
        check.run(&format!("пуск {i}"), asked);
    }
    let mut solved = Solved::default();
    for (i, asked) in dump.list("notes").iter().enumerate() {
        let [step, mask, lines] = items(asked) else {
            panic!("не запись о задачках: {asked:?}");
        };
        if step.as_int() == Some(0) {
            solved = Solved::default();
        }
        let told = solved.note(Solved(int(mask) as u16));
        check.same(&format!("задачки {i}"), words(lines), told);
    }
    assert_eq!(check.failures, 0, "Количество расхождений");
    let count = |key| dump.list(key).len();
    println!(
        "Лента котика у Godot и Rust одна: лент {}, правок {edits}, карт {}, пусков {}, решений {}",
        count("tapes"),
        count("cards"),
        count("runs"),
        count("notes"),
    );
}

#[derive(Default)]
struct Check {
    failures: usize,
}

impl Check {
    fn same<T: Debug + PartialEq>(&mut self, what: &str, godot: T, rust: T) {
        if godot != rust {
            self.failures += 1;
            if self.failures <= 10 {
                eprintln!("{what}\n  Godot {godot:?}\n  Rust  {rust:?}");
            }
        }
    }

    /// Запись пульта: что в ней прочли, что записали обратно, блоки и слова.
    fn tape(&mut self, what: &str, asked: &Variant, catalog: &Catalog) {
        let console = Console::read(asked.get("record").unwrap(), catalog);
        let mut saved = Variant::Dictionary(Default::default());
        console.save(&mut saved);
        let godot = asked.get("saved").unwrap().clone();
        self.same(&format!("{what}, запись"), godot.sorted(), saved.sorted());
        let tape = &console.tape;
        self.same(
            &format!("{what}, слова"),
            asked.text("text", "?"),
            &tape.text(),
        );

        let blocks = tape.blocks();
        let (why, at) = blocks
            .flaw
            .map_or((0, -1), |(why, at)| (Why::number(why).into(), at as i64));
        self.same(
            &format!("{what}, ошибка"),
            ints(asked.get("flaw").unwrap()),
            [why, at].into(),
        );
        let place = |cell: Option<usize>| cell.map_or(-1, |cell| cell as i64);
        let per_cell = |key: &str| -> Vec<Vec<i64>> { asked.list(key).iter().map(ints).collect() };
        let ours = (0..tape.len()).map(|i| {
            let depth = blocks.depth[i] as i64;
            [
                blocks.head[i],
                blocks.parent[i],
                blocks.close[i],
                blocks.middle[i],
            ]
            .map(place)
            .into_iter()
            .chain([depth])
            .collect()
        });
        self.same(
            &format!("{what}, блоки"),
            per_cell("blocks"),
            ours.collect(),
        );
        let numbers = |cells: Vec<usize>| cells.into_iter().map(|cell| cell as i64).collect();
        let ours = (0..tape.len()).map(|i| numbers(tape.loops(i)));
        self.same(&format!("{what}, круги"), per_cell("loops"), ours.collect());
        let ours = (0..tape.len()).map(|i| numbers(tape.bound(i)));
        self.same(
            &format!("{what}, что уйдёт"),
            per_cell("bound"),
            ours.collect(),
        );
        let ours = (0..tape.len()).map(|i| console.rounds_shown(i).map_or(-1, i64::from));
        self.same(
            &format!("{what}, числа"),
            ints(asked.get("rounds").unwrap()),
            ours.collect(),
        );
        for add in asked.list("adds") {
            let [at, cmd, godot] = items(add) else {
                panic!("не команда: {add:?}");
            };
            let ours = tape.admits(int(at) as usize, command(int(cmd)));
            let what = format!("{what}, {add:?}");
            self.same(
                &what,
                godot.as_str().unwrap(),
                ours.err().unwrap_or_default(),
            );
        }

        let (plate, deed) = console.plate();
        let ours = vec![
            console.status(),
            format!("{plate} · [E] — {deed}"),
            console.story(catalog, asked.int("caret", 0) as usize),
            console.cloud().unwrap_or_default(),
        ];
        self.same(
            &format!("{what}, окно"),
            words(asked.get("words").unwrap()),
            ours,
        );
    }

    /// Одна правка из окна: что ответили и какой стала лента.
    fn edit(&mut self, what: &str, asked: &Variant, tape: &mut Tape) {
        let [deed, at, number, said, text] = items(asked) else {
            panic!("не правка: {asked:?}");
        };
        let (place, number) = (int(at) as usize, int(number));
        let told = match int(deed) {
            0..7 => tape
                .add(place, command(number))
                .err()
                .unwrap_or_default()
                .into(),
            7 => tape.erase(place).to_string(),
            8 => {
                // Окно спрашивает только годное число: игра на прежнее отвечает «да», ядро — «не поменялось».
                let is_same = tape.times(place).map(i64::from) == Some(number);
                (tape.repeat(place, number as u8) || is_same).to_string()
            }
            9 => {
                tape.clear();
                String::new()
            }
            _ => String::new(),
        };
        self.same(
            what,
            (said.as_str(), text.as_str()),
            (Some(&told), Some(&tape.text())),
        );
    }

    /// Карта в списке, её код и карта, которую прочли из письма друга.
    fn card(&mut self, what: &str, asked: &Variant, list: &mut Vec<Card>) {
        let part = |key: &str| asked.get(key).unwrap().clone().sorted();
        let nothing = || Variant::Dictionary(Default::default());
        let saved = |card: Option<&Card>| card.map_or_else(nothing, |card| card.save().sorted());
        let card = Card::read(asked.get("saved").unwrap());
        self.same(
            &format!("{what}, карта"),
            part("card"),
            saved(card.as_ref()),
        );
        let told = card.as_ref().map_or_else(
            || [format!("Карта {PLACE}"), String::new(), String::new()],
            |card| [card.title(PLACE), card.tape.text(), card.code()],
        );
        let [title, text, code] = ["title", "text", "code"].map(|key| asked.text(key, "?").into());
        self.same(&format!("{what}, слова"), [title, text, code], told);

        let place = card.map_or(-1, |card| {
            cards::put(list, card, asked.int("most", 0) as usize) as i64
        });
        self.same(&format!("{what}, место"), asked.int("place", -2), place);
        let ours: Variant = list.iter().map(|card| card.save()).collect();
        self.same(&format!("{what}, список"), part("list"), ours.sorted());

        let read = Card::decode(asked.text("letter", ""));
        let (card, error) = match read {
            Ok(card) => (Some(card), String::new()),
            Err(words) => (None, words),
        };
        self.same(
            &format!("{what}, письмо"),
            part("read"),
            saved(card.as_ref()),
        );
        self.same(&format!("{what}, отказ"), asked.text("error", "?"), &error);
    }

    /// Счёт пуска и что он решает.
    fn run(&mut self, what: &str, asked: &Variant) {
        let [stats, mask] = items(asked) else {
            panic!("не пуск: {asked:?}");
        };
        let count = |key: &str| stats.int(key, 0) as u32;
        let run = Run {
            beam: stats.flag("beam", false),
            moves: count("moves"),
            ups: count("ups"),
            carried: count("carried"),
            paints: count("paints"),
            places: count("places"),
            digs: count("digs"),
            rounds: count("rounds"),
            whiles: count("whiles"),
            yes: count("if_yes"),
            no: count("if_no"),
            ..Run::default()
        };
        let solved = Solved::by(&run, count("cmds"), stats.flag("back", false));
        self.same(&format!("{what}, {stats:?}"), int(mask), solved.0.into());
    }
}

fn command(number: i64) -> Cmd {
    Cmd::numbered(number).expect("команда есть")
}

fn items(list: &Variant) -> &[Variant] {
    list.as_array().expect("список")
}

fn int(number: &Variant) -> i64 {
    number.as_int().expect("число")
}

fn ints(list: &Variant) -> Vec<i64> {
    items(list).iter().map(int).collect()
}

fn words(list: &Variant) -> Vec<String> {
    let words = items(list)
        .iter()
        .map(|words| words.as_str().unwrap().into());
    words.collect()
}
