//! Повтор игры из tools/keeper_reference.gd: сосед мира сервера живёт шесть смен, пока остальной мир стоит, а котик рядом
//! ломает и дарит. Сверяем, чем сосед занят, что говорит, где стоит, какие клетки сменил, о какой постройке просит, его
//! запись, сундук и хронику.
#[path = "common/world.rs"]
mod look;

use look::{compare_part, player, sower};
use mur_glitch_core::{
    catalog::{Item, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Event,
    terrain::WIDTH,
    world::{
        Barter, Command, GameWorld, KeeperPlan, Letter, Load, Outcome, Pay, Slot, Trade, WorldId,
    },
    worldgen::{Cell, PlantKind},
};
use std::time::{Duration, Instant};

/// Сколько строк перед расхождением показать.
const BEFORE: usize = 6;
/// Раз в столько шагов сверяем, где он стоит.
const LOOKS: usize = 15;
const STEPS: usize = 1200;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/keeper.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/keeper_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let (mut failures, mut lines, mut spent) = (0, 0, Duration::ZERO);
    let cases = dump.list("worlds");
    let mut lived = Vec::new();
    for case in cases {
        let start = Instant::now();
        let (wrong, count, world) = replay(case);
        spent += start.elapsed();
        failures += wrong;
        lines += count;
        lived.push(world);
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let sum = |count: fn(&GameWorld) -> i64| lived.iter().map(count).sum::<i64>();
    println!(
        "Соседи прожили одинаково: миров {}, строк {lines}, {spent:.0?}",
        cases.len()
    );
    println!(
        "Поставили {}, убрали {}, выкопали {}, срубили {}, посеяли {}, взяли из ничьих сундуков {}, подкинули угля {}, \
         построили на вырост {}, придумали {}, с табличками помощников {}",
        sum(|world| world.keeper().unwrap().tally.fixed),
        sum(|world| world.keeper().unwrap().tally.tidied),
        sum(|world| world.keeper().unwrap().tally.dug),
        sum(|world| world.keeper().unwrap().tally.chopped),
        sum(|world| world.keeper().unwrap().tally.sown),
        cases.iter().map(|case| case.int("taken", 0)).sum::<i64>(),
        sum(|world| world.keeper().unwrap().tally.fed),
        sum(|world| world.keeper().unwrap().numbers()[9]),
        sum(|world| world.keeper().unwrap().invented()),
        sum(|world| world.plaques().len() as i64),
    );
}

/// Прожить один мир. Сколько вышло расхождений и сверенных строк и каким он стал.
fn replay(case: &Variant) -> (usize, usize, GameWorld) {
    let title = case.text("pack", "");
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
    // Как сосед отозвался на стук, он рассказывает только у нас.
    world.bell_only = true;
    world.sower = sower(case);
    world.help_keeper();
    let mut lines = 0;
    for (number, scene) in case.list("life").iter().enumerate() {
        let when = format!("{title}, сцена {number}");
        let day = scene.int("day", 1);
        if day > world.clock.day {
            world.clock.day = day;
            world.close_chronicle(day - 1);
        }
        world.clock.seconds = scene.float("time", 0.0);
        for deed in scene.list("deeds") {
            if let Err(wrong) = act(&mut world, deed.as_array().unwrap()) {
                eprintln!("{when}, {deed:?}\n  {wrong}");
                return (1, lines, world);
            }
        }
        let (rust, asks) = live(&mut world, scene.list("plans"));
        let godot: Vec<&str> = scene.text("log", "").split('\n').collect();
        lines += godot.len();
        if !agree(&when, &godot, &rust, scene) || !agree_on_asks(&when, scene.list("asks"), &asks) {
            return (1, lines, world);
        }
        let failures = compare_scene(&when, scene, &world)
            + compare_farm(&when, case.list("farm"), scene, &world)
            + compare_trade(&when, scene, &mut world);
        if failures > 0 {
            return (failures, lines, world);
        }
    }
    (compare_world(title, case, &world), lines, world)
}

/// Дело котика.
fn act(world: &mut GameWorld, deed: &[Variant]) -> Result<(), String> {
    let number = |i: usize| deed[i].as_int().unwrap();
    let cells = |i: usize| deed[i].as_array().unwrap().iter().map(cell);
    let building = |world: &GameWorld| {
        world
            .building_at(cell(&deed[1]))
            .expect("постройка на месте")
    };
    world.said.clear();
    match deed[0].as_str().unwrap() {
        "walk" => {
            let Variant::Vector2([x, y]) = deed[1] else {
                panic!("места котика нет");
            };
            world.hero.position = Vec2 { x, y };
        }
        "break" => {
            for Cell { x, y } in cells(1) {
                world.set_tile(x, y, Tile::AIR.0);
            }
        }
        "cover" => {
            let item = Item(number(1) as u16);
            for Cell { x, y } in cells(3) {
                world.set_tile(x, y, number(2) as u8);
                if item != Item::NONE {
                    // Лапы сказали бы об этом сами.
                    world.paws.events = vec![Event::Used { cell: (x, y), item }];
                    world.note_blocks();
                }
            }
        }
        "turn" => {
            let i = building(world);
            let Cell { x, y } = world.buildings[i].cell;
            let placed = world.beams.at_mut(y as usize * WIDTH + x as usize);
            placed.unwrap().dir = number(2) as u8;
        }
        "smash" => {
            let i = building(world);
            assert!(world.damage(i, 1e6, 1.0));
        }
        "give" => {
            open(world);
            world.bag.slots[9] = Stack::new(Item(number(1) as u16), number(2) as u32);
            world.fulfil(Command::Quick(Slot::Bag(9)));
            world.bag.slots[9] = Stack::EMPTY;
            open(world);
            return same(deed[3].as_str(), world.said.last().map(String::as_str));
        }
        "take" => {
            open(world);
            let Outcome::Words(words) = world.fulfil(Command::EmptyChest) else {
                return Err("сосед промолчал".into());
            };
            world.bag.slots.fill(Stack::EMPTY);
            return same(deed[1].as_str(), Some(&words));
        }
        "phrase" => world.keeper_hears(number(1) as usize),
        "rob" => {
            let chest = chest(world);
            let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
            for i in deed[1].as_array().unwrap() {
                slots[i.as_int().unwrap() as usize] = Stack::EMPTY;
            }
        }
        "parcel" => {
            let from = WorldId::named("glade").unwrap();
            let barter = Barter {
                item: Item(number(3) as u16),
                count: number(4) as u32,
                fish: number(5) as i32,
            };
            let load = Load::Parcel {
                nick: "Мура".into(),
                goods: (Item(number(1) as u16), number(2) as u32),
                back: Some((5, barter)),
            };
            let title = "Полянка".into();
            world.open_letter(&Letter { from, title, load });
            let paid = match number(8) {
                0 => Pay::Goods(Item(number(6) as u16), number(7) as u32),
                fish => Pay::Fish(fish as i32),
            };
            let sent = std::mem::take(&mut world.outbox);
            if sent != [(from, Load::Payment(5, paid))] {
                return Err(format!("Godot {paid:?}\n  Rust  {sent:?}"));
            }
        }
        "idle" => {}
        other => panic!("такого дела нет: {other}"),
    }
    Ok(())
}

fn same(godot: Option<&str>, rust: Option<&str>) -> Result<(), String> {
    if godot == rust {
        Ok(())
    } else {
        Err(format!("Godot {godot:?}\n  Rust  {rust:?}"))
    }
}

fn cell(saved: &Variant) -> Cell {
    match *saved {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("не клетка: {other:?}"),
    }
}

/// Его сундук справа от таблички.
fn chest(world: &GameWorld) -> usize {
    let posts = world.buildings.iter().map(|building| building.cell);
    let mut posts = posts.filter(|&cell| world.is_keeper_post(cell));
    let Cell { x, y } = posts.next().expect("табличка на месте");
    world
        .building_at(Cell { x: x + 1, y })
        .expect("сундук на месте")
}

fn open(world: &mut GameWorld) {
    let chest = world.buildings[chest(world)].cell;
    world.fulfil(Command::CloseBag);
    world.said.clear();
    world.fulfil(Command::OpenBag(Some(chest)));
}

fn number(saved: &Variant) -> f64 {
    saved.as_float().expect("число")
}

/// Сцена: строка — раз, когда у соседа что-то сменилось. Второе — о чём и на каком шаге он попросил.
fn live(world: &mut GameWorld, plans: &[Variant]) -> (Vec<String>, Vec<(usize, Variant)>) {
    let charter = world.charter().unwrap().clone();
    let mut asks = Vec::new();
    let mut asked = world.keeper_ask().map(|(seq, _)| seq);
    let mut log = Vec::new();
    let mut last = String::new();
    let words = |world: &GameWorld| world.keeper().unwrap().voice().words(&charter);
    let mut said = words(world);
    let mut tiles = world.cells.tiles().to_vec();
    for step in 0..STEPS {
        world.said.clear();
        world.step_keeper();
        if let Some((seq, ask)) = world.keeper_ask().filter(|(seq, _)| Some(*seq) != asked) {
            asked = Some(seq);
            asks.push((step, ask));
        }
        let mut plans = plans.iter().filter_map(Variant::as_array);
        if let Some(saved) = plans.find(|saved| number(&saved[0]) as usize == step) {
            world.answer_keeper(&KeeperPlan::read(&saved[1]).expect("рисунок"));
        }
        log.extend(world.said.iter().map(|line| format!("{step} > {line}")));
        let keeper = world.keeper().unwrap();
        if keeper.voice().writes {
            log.push(format!("{step} > {}: {}", charter.name, words(world)));
        }
        if words(world) != said {
            said = words(world);
            log.push(format!("{step} - {said}"));
        }
        let now = world.cells.tiles();
        if now != &tiles[..] {
            let pairs = tiles.iter().zip(now).enumerate();
            for (i, (_, tile)) in pairs.filter(|(_, (old, new))| old != new) {
                log.push(format!("{step} # {} {} {tile}", i % WIDTH, i / WIDTH));
            }
            tiles = now.to_vec();
        }
        let numbers = keeper.numbers();
        let line: Vec<String> = numbers.iter().map(i64::to_string).collect();
        let line = line.join(" ");
        if line != last {
            log.push(format!("{step} = {line}"));
            last = line;
        }
        if step % LOOKS == 0 {
            let spot = keeper.stance();
            let (x, y) = (spot.at.x() as i64, spot.at.y() as i64);
            let (walks, smoke) = (spot.walks, spot.is_smoke);
            log.push(format!("{step} @ {x} {y} {} {walks} {smoke}", spot.facing));
        }
    }
    (log, asks)
}

/// Просьба без того, что у игры и ядра разное: час, имя мира в папке, а знаки примеров заменены блоками.
fn plain(ask: &Variant) -> Variant {
    let mut ask = ask.clone();
    ask.set_or_drop("t", None::<Variant>);
    let world = ask.get_mut("world").unwrap();
    world.set_or_drop("id", None::<Variant>);
    let examples = ask.list("examples").iter().map(|example| {
        let legend = example.get("legend").unwrap();
        let block = |sign: char| legend.text(&sign.to_string(), ".").to_owned();
        let row = |row: &Variant| row.as_str().unwrap().chars().map(block).collect::<Vec<_>>();
        let rows = example.list("rows").iter().map(|line| row(line).join(" "));
        let rows = rows.map(|row| Variant::from(row.as_str()));
        let mut plain = Variant::Nil;
        plain.set("name", example.text("name", ""));
        plain.set("rows", rows.collect::<Variant>());
        plain
    });
    let examples: Variant = examples.collect();
    ask.set("examples", examples);
    ask
}

/// Числа из JSON все с точкой. Целые пусть будут целыми, а ключи — по порядку.
fn whole(saved: &Variant) -> Variant {
    match saved {
        Variant::Float(number) if *number == f64::from(*number as i32) => {
            Variant::Int(*number as i64)
        }
        Variant::Array(list) => list.iter().map(whole).collect(),
        Variant::Dictionary(fields) => {
            let mut fields = fields.clone();
            fields
                .0
                .iter_mut()
                .for_each(|(_, value)| *value = whole(value));
            fields.0.sort_by_key(|(key, _)| format!("{key:?}"));
            Variant::Dictionary(fields)
        }
        other => other.clone(),
    }
}

/// О том же ли и на том же ли шаге он просит.
fn agree_on_asks(when: &str, godot: &[Variant], rust: &[(usize, Variant)]) -> bool {
    let steps = |asks: &mut dyn Iterator<Item = usize>| asks.collect::<Vec<_>>();
    let godot = godot.iter().filter_map(Variant::as_array);
    let one = steps(&mut godot.clone().map(|saved| number(&saved[0]) as usize));
    let other = steps(&mut rust.iter().map(|(step, _)| *step));
    if one != other {
        eprintln!("{when}, просьбы на шагах\n  Godot {one:?}\n  Rust  {other:?}");
        return false;
    }
    let wrong = godot.zip(rust).map(|(saved, (step, ask))| {
        let [godot, rust] = [&saved[1], ask].map(|ask| whole(&plain(ask)));
        compare_part(&format!("{when}, просьба на шаге {step}"), &godot, &rust)
    });
    wrong.sum::<usize>() == 0
}

/// Совпали ли строки. Дальше первой чужой сверять нечего: всё пойдёт по-другому.
fn agree(when: &str, godot: &[&str], rust: &[String], scene: &Variant) -> bool {
    let count = godot.len().max(rust.len());
    let line = |i: usize| (godot.get(i).copied(), rust.get(i).map(String::as_str));
    let Some(wrong) = (0..count).find(|&i| line(i).0 != line(i).1) else {
        return true;
    };
    eprintln!("{when}: {:?}", scene.list("deeds"));
    for line in &godot[wrong.saturating_sub(BEFORE)..wrong] {
        eprintln!("        {line}");
    }
    for i in wrong..(wrong + 4).min(count) {
        eprintln!("  Godot {:?}\n  Rust  {:?}", line(i).0, line(i).1);
    }
    false
}

/// Запись таблички. Семечко в придачу к брёвнам даёт случай, а он у игры и ядра разный.
fn record(record: &Variant) -> Variant {
    let mut record = record.clone();
    if let Some(Variant::Dictionary(bag)) = record.get_mut("bag") {
        let is_seed = |item: &Variant| {
            let item = Item(item.as_int().unwrap() as u16);
            PlantKind::from_seed(item).is_some()
        };
        bag.0.retain(|(item, _)| !is_seed(item));
        if bag.0.is_empty() {
            record.set_or_drop("bag", None::<Variant>);
        }
    }
    record
}

fn compare_scene(when: &str, scene: &Variant, world: &GameWorld) -> usize {
    let tree = world.save();
    let mut machines = tree.list("machines").iter();
    let post = machines.find(|machine| machine.text("kind", "") == "KeeperPost");
    let godot = record(scene.get("record").unwrap());
    compare_part(when, &godot, &record(post.unwrap()))
        + compare_stock(when, scene.get("chest").unwrap(), world, chest(world))
}

/// Ничьи сундуки, из которых сосед берёт блоки.
fn compare_farm(when: &str, farm: &[Variant], scene: &Variant, world: &GameWorld) -> usize {
    let chests = farm.iter().zip(scene.list("farm"));
    let wrong = chests.map(|(at, stock)| {
        let chest = world.building_at(cell(at)).expect("сундук на месте");
        compare_stock(when, stock, world, chest)
    });
    wrong.sum()
}

fn compare_stock(when: &str, stock: &Variant, world: &GameWorld, chest: usize) -> usize {
    let slots = world.buildings[chest].chest.as_ref().unwrap().slots;
    let slots = slots.iter().filter(|slot| !slot.is_empty());
    let slots: Vec<i32> = slots
        .flat_map(|slot| [slot.item.0.into(), slot.count as i32])
        .collect();
    let Variant::PackedInt32Array(stock) = stock else {
        panic!("запаса нет");
    };
    let godot = stock.as_chunks::<2>().0.iter();
    let godot = godot.filter(|[_, count]| *count > 0);
    let godot: Vec<i32> = godot.flatten().copied().collect();
    let is_same = godot == slots;
    if !is_same {
        let at = world.buildings[chest].cell;
        eprintln!("{when}, сундук в клетке {at:?}\n  Godot {godot:?}\n  Rust  {slots:?}");
    }
    usize::from(!is_same)
}

/// Чего он ждёт от других миров и чего у него в избытке.
fn compare_trade(when: &str, scene: &Variant, world: &mut GameWorld) -> usize {
    let Trade { asks, gives, .. } = world.keeper_trade(false).unwrap();
    let rows = |goods: Vec<(Item, u32)>| -> Variant {
        let row = |(item, count): (Item, u32)| -> Variant {
            let row = [i64::from(item.0), count.into()];
            row.into_iter().map(Variant::Int).collect()
        };
        goods.into_iter().map(row).collect()
    };
    let (godot, rust) = (scene.list("trade"), [rows(asks), rows(gives)]);
    if godot != rust {
        eprintln!("{when}, торговля\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    usize::from(godot != rust)
}

/// Все машины мира, хроника и таблички помощников.
fn compare_world(title: &str, case: &Variant, world: &GameWorld) -> usize {
    let tree = world.save();
    let by_cell = |machines: &[Variant]| {
        let mut machines: Vec<Variant> = machines.iter().map(record).collect();
        machines.sort_by_key(|machine| format!("{:?}", machine.get("cell")));
        Variant::Array(machines)
    };
    let machines = [case, &tree].map(|tree| by_cell(tree.list("machines")));
    let chronicle = tree.get("game").and_then(|game| game.get("chronicle"));
    let plaques = world.plaques().into_iter().map(|(at, nicks)| {
        let words = format!("Помогали строить: {}", nicks.join(", "));
        Variant::Array(vec![Variant::Vector2([at.x, at.y]), words.as_str().into()])
    });
    let plaques: Variant = plaques.collect();
    compare_part(&format!("{title}, машины"), &machines[0], &machines[1])
        + compare_part(
            &format!("{title}, хроника"),
            case.get("chronicle").unwrap(),
            chronicle.unwrap(),
        )
        + compare_part(
            &format!("{title}, таблички"),
            case.get("plaques").unwrap(),
            &plaques,
        )
}
