//! Сверка «Пока тебя не было» со свежей выгрузкой tools/away_reference.gd: что обещала пауза, что выросло за
//! время отдыха и что о нём сказано, каким стал мир и сколько руды отросло потом.
#[path = "common/world.rs"]
mod look;

use look::{compare_trees, player, settle, tree};
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    legacy_save::LegacySave,
    world::{work::Outing, Blooms, GameWorld, Homecoming, News, Yield},
};
use std::time::{Duration, Instant};

/// Руда отросла: с этих слов начинается строка о ней.
const ORE: &str = "Пока тебя не было, в шахтах подросло";

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/away.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/away_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = dump.list("cases");
    let mut failures = 0;
    let (mut spent, mut longest) = (Duration::ZERO, Duration::ZERO);
    let mut total = [0; 18];
    let mut pets = 0;
    let mut lines = 0;
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        let title = format!("Двор {number}, {}", world.land.biome.id());
        let mut check = |what: &str, godot: &Variant, rust: Variant| {
            if *godot != rust {
                failures += 1;
                eprintln!("{title}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}");
            }
        };
        let part = |key: &str| case.get(key).expect("в выгрузке это есть");
        check(
            "обещание",
            part("promise"),
            world.away_promise().as_str().into(),
        );
        let lying = world.drops.list.len();
        let start = Instant::now();
        let home = world.come_back(case.int("rest", 0) as f64, case.flag("flew", false));
        let took = start.elapsed();
        (spent, longest) = (spent + took, longest.max(took));
        let home = home.expect("мир отдыхал");
        let Variant::PackedFloat64Array(tosses) = part("tosses") else {
            panic!("не числа");
        };
        let mut tosses = tosses.as_chunks().0.iter();
        let fresh = world.drops.list[lying..].iter_mut();
        fresh.for_each(|drop| settle(drop, tosses.next()));
        assert_eq!(tosses.count(), 0, "{title}: в игре на земле больше вещей");
        let numbers = numbers(&home);
        check("итог", part("numbers"), numbers.into_iter().collect());
        let goods = home.farm.as_ref().map_or(&[][..], |farm| &farm.goods);
        check("в сундуках", part("goods"), pairs(goods));
        check("созрело", part("ripe"), pairs(&home.ripe));
        let worms = home.farm.as_ref().map_or(&[][..], |farm| &farm.worms);
        pets += worms.len();
        check("черви", part("worms"), worms.iter().map(outing).collect());
        check(
            "карточка",
            part("report"),
            home.card().iter().map(row).collect(),
        );
        let news = home.news[1..].iter().map(row);
        lines += news.len();
        let quiet = "Всё на месте и ждёт тебя.";
        let news = news.filter(|row| row.as_array().unwrap()[0].as_str() != Some(quiet));
        check("новости", part("news"), news.collect());
        let timers = world.plants.iter().map(|plant| plant.ripe).collect();
        check("плоды", part("timers"), Variant::PackedFloat32Array(timers));
        check(
            "новое обещание",
            part("later"),
            world.away_promise().as_str().into(),
        );
        let (godot, rust) = (tidy(tree(case, "save")), tidy(world.save()));
        failures += compare_trees(&title, godot, rust, true);
        let mut said: Vec<[Variant; 2]> = Vec::new();
        for frame in 0..180_i64 {
            world.step();
            let ore = world.said.iter().filter(|words| words.starts_with(ORE));
            said.extend(ore.map(|words| [frame.into(), words.as_str().into()]));
        }
        let mut check = |what: &str, godot: &Variant, rust: Variant| {
            if *godot != rust {
                failures += 1;
                eprintln!("{title}, {what}: {}", look::differ(godot, &rust));
            }
        };
        let said = said
            .into_iter()
            .map(|line| line.into_iter().collect::<Variant>());
        check("руда", part("ore"), said.collect());
        let tiles = Variant::PackedByteArray(world.cells.tiles().to_vec());
        check("клетки", part("tiles"), tiles);
        let dawns = world.save();
        let dawns = dawns.get("world").unwrap().int("ore_regrow_dawns", -1);
        check("рассветы", part("dawns"), dawns.into());
        for (all, n) in total.iter_mut().zip(numbers) {
            *all += n;
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let [grown, water, fish, dawns, ores, crew, shifts, idle, pay, caught, ..] = total;
    let [.., full, pail_full, done, _, opened, starved, growing, trips] = total;
    println!(
        "Пока котика не было, {} дворов прожили в Godot и Rust одинаково {dawns} рассветов, в среднем \
         {:.0?} на двор, самый долгий {longest:.0?}, строк о них {lines}",
        cases.len(),
        spent / cases.len() as u32
    );
    println!(
        "Котиков {crew}, смен {shifts}, без рыбки {idle}, зарплата {pay}, улов {caught}; встали: сундуки \
         полны {full}, копилки полны {pail_full}, заказы набраны {done}"
    );
    println!(
        "Выросло {grown}, вёдер {water}, рыб {fish}, руда отрастала {ores} раз; цветков света раскрылось \
         {opened}, без луча {starved}, растут {growing}; червей {pets}, рейсов {trips}"
    );
}

/// Убрать из файла то, что сверять рано: звёздное эхо в ядро ещё не перенесли, а запись о пустом пруде, про
/// который спросила удочка, обе игры сотрут через две секунды.
fn tidy(mut file: Variant) -> Variant {
    let game = file.get_mut("game").unwrap();
    game.set_or_drop("star_echo", None::<Variant>);
    let lives = |water: &&Variant| water.int("wild", -1) >= 0 || water.float("fish", 0.) > 0.;
    let waters = game.list("waters").iter().filter(lives);
    let waters: Vec<Variant> = waters.cloned().collect();
    game.set("waters", waters);
    file
}

/// Как `_numbers_of` в инструменте.
fn numbers(home: &Homecoming) -> [i64; 18] {
    let Yield {
        crew,
        shifts,
        idle,
        caught,
        pay,
        is_full,
        is_pail_full,
        is_done,
        short,
        worm_trips,
        ..
    } = home.farm.clone().unwrap_or_default();
    let Blooms {
        opened,
        starved,
        growing,
    } = home.light.unwrap_or_default();
    [
        home.grown,
        home.water,
        home.fish,
        home.dawns,
        home.ore.into(),
        crew,
        shifts,
        idle,
        pay,
        caught,
        is_full.into(),
        is_pail_full.into(),
        is_done.into(),
        short.0.into(),
        opened,
        starved,
        growing,
        worm_trips,
    ]
    .map(i64::from)
}

fn outing(worm: &Outing) -> Variant {
    let numbers = [
        worm.trips,
        worm.grew.into(),
        worm.lack.map_or(0, |lack| lack as i64 + 1),
    ];
    let row: Vec<Variant> = vec![worm.name.into()];
    row.into_iter()
        .chain(numbers.into_iter().map(Variant::from))
        .collect()
}

fn pairs(counts: &[(Item, i64)]) -> Variant {
    let pair = |&(item, count): &(Item, i64)| Variant::from_iter([i64::from(item.0), count]);
    counts.iter().map(pair).collect()
}

fn row(News { words, icon }: &News) -> Variant {
    let row: Vec<Variant> = vec![words.as_str().into(), icon.0.into()];
    row.into()
}
