//! Сверка карточки «Сейчас» со свежей выгрузкой tools/now_reference.gd: те же дела в том же мире, и
//! карточка говорит то же самое.
#[path = "common/world.rs"]
pub mod look;

use look::{compare_trees, player, settle, tree};
use mur_glitch_core::{
    beams::Device,
    catalog::{Item, Known, Machine},
    drops::Drop,
    godot::{Dictionary, Variant},
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::{Biome, WIDTH},
    world::{Card, Desk, GameWorld, Loot, Port, Work},
    worldgen::Cell,
};
use std::collections::BTreeMap;

fn main() {
    check("now");
}

pub fn dump(system: &str) -> Variant {
    let default = format!("{}/target/{system}.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(&path)
        .unwrap_or_else(|_| panic!("Выгрузки нет, сначала запустите tools/{system}_reference.gd"));
    Variant::decode(&file).expect("Выгрузка не читается")
}

/// Мир из выгрузки, с тем же кошельком.
pub fn open(case: &Variant) -> GameWorld {
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
    world.purse.fish = Some(60);
    world.bell_only = true;
    world
}

/// Сверить файл мира, в котором всё это случилось. Возвращает число расхождений.
pub fn close(title: &str, case: &Variant, world: &mut GameWorld) -> usize {
    leave(world);
    let game = world.rest.get_mut("game").unwrap();
    game.set("fish_draws", Variant::Dictionary(Dictionary::default()));
    let (godot, mut rust) = (tree(case, "lived"), world.save());
    turn_pages(&godot, &mut rust);
    compare_trees(title, godot, rust, true)
}

/// Советник схем в Godot, взглянув на копилку, сам открывает книгу рыбок на сегодня (`Farm.ledger_of`), а ядро её
/// только читает: страница в файле остаётся прежней. Перелистнула игра — перелистнём и здесь, а числа должны
/// сойтись.
fn turn_pages(godot: &Variant, rust: &mut Variant) {
    let farms = godot.get("game").and_then(|game| game.get("farm"));
    let ours = rust.get_mut("game").and_then(|game| game.get_mut("farm"));
    let (Some(Variant::Dictionary(farms)), Some(Variant::Dictionary(ours))) = (farms, ours) else {
        return;
    };
    let day = |farm: &Variant| farm.get("led")?.get("day")?.as_int();
    for (owner, farm) in &mut ours.0 {
        let same = farms.0.iter().find(|(other, _)| other == owner);
        let (kept, opened) = (day(farm), same.and_then(|(_, farm)| day(farm)));
        let Some(opened) = opened.filter(|&opened| kept < Some(opened)) else {
            continue;
        };
        let led = farm.get_mut("led").unwrap();
        let blank = Variant::from_iter([0_i64; 5]);
        let (mut was, mut raid) = (led.take("now"), led.take("raid_now"));
        if kept != Some(opened - 1) {
            (was, raid) = (blank.clone(), 0_i64.into());
        }
        led.set("was", was);
        led.set("raid_was", raid);
        led.set("now", blank);
        led.set("raid_now", 0_i64);
        led.set("day", opened);
    }
}

/// Повторить выгрузку `<system>_reference.gd`.
pub fn check(system: &str) {
    let dump = dump(system);
    let (mut failures, mut asked) = (0, 0);
    let mut told: BTreeMap<String, u32> = BTreeMap::new();
    for (number, case) in dump.list("worlds").iter().enumerate() {
        let mut world = open(case);
        let title = format!("Мир {number}, {}", world.land.biome.id());
        let before = failures;
        for (count, step) in case.list("deeds").iter().enumerate() {
            let [deed, wait, touch, card] = step.as_array().unwrap() else {
                panic!("{step:?}");
            };
            let deed = deed.as_array().unwrap();
            let fish = world.purse.fish;
            act(&mut world, case, deed);
            let is_purse = deed[0].as_str() == Some("purse");
            let fish = world.purse.fish.filter(|_| is_purse).or(fish);
            for _ in 0..wait.as_int().unwrap() {
                world.step();
            }
            // Рыбок сценарий игры в кошелёк не кладёт.
            world.purse.fish = fish;
            let godot = card.as_array().unwrap();
            let rust = world.now(*touch == Variant::Bool(true));
            let rust = rust.map(|card| shown(&world, card, godot.last().unwrap()));
            asked += 1;
            if rust.as_deref() != Some(godot) {
                failures += 1;
                eprintln!(
                    "{title}, вопрос {count} после {deed:?} и {wait:?} кадров, котик {:?}",
                    world.hero.position
                );
                eprintln!("  Godot {godot:?}\n  Rust  {rust:?}");
                break; // Память карточки дальше у каждого своя.
            }
            let words = godot[0].as_str().unwrap().split(" · ").next().unwrap();
            *told.entry(words.to_owned()).or_insert(0) += 1;
        }
        if failures == before {
            failures += close(&title, case, &mut world);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let worlds = dump.list("worlds").len();
    println!("Карточка «Сейчас» совпала: миров {worlds}, вопросов {asked}, дел:");
    for (words, count) in told {
        println!("  {words} — {count}");
    }
}

/// Карточка по порядку `_ask` в инструменте. `whose` — чьё на ней дело: о сигнале игра не говорит,
/// ради чего он и как, а под мешком — только что в нём.
pub fn shown(world: &GameWorld, card: Card, whose: &Variant) -> Vec<Variant> {
    let Card {
        text,
        title,
        detail,
        counter,
        have,
        need,
        icon,
        letter,
        // В Godot у всей истории одна картинка.
        picto: _,
        at,
        make,
        // Вещь в лапу карточка кладёт только в этой версии.
        paw: _,
        send,
        aim,
        desk,
        scheme,
        // В Godot карточка лишнего не называла.
        spare: _,
    } = card;
    let detail = if whose.as_str() == Some("котолёт") {
        detail
    } else {
        String::new()
    };
    let at = at.unwrap_or(Vec2::new(-1.0, -1.0));
    // Конверт в игре — свой номер картинки (`HUD.ICON_LETTER`).
    let icon = if letter.is_some() { -2 } else { i64::from(icon.0) };
    vec![
        Variant::String(text),
        have.into(),
        need.into(),
        icon.into(),
        at.into(),
        counter.into(),
        Variant::String(title),
        Variant::String(detail),
        make.unwrap_or(Item::NONE).0.into(),
        send.into(),
        match desk {
            Some(Desk::Lesson) => "teach",
            Some(Desk::Fair) => "fair",
            None => "",
        }
        .into(),
        aim.unwrap_or(Item::NONE).0.into(),
        world.rainbow.arcs.into(),
        world
            .rest
            .get("game")
            .unwrap()
            .int("objective_stage", 0)
            .into(),
        scheme.map_or(-1, |page| page as i64).into(),
        whose.clone(),
    ]
}

pub fn cell(saved: &Variant) -> Cell {
    match *saved {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("клетка {other:?}"),
    }
}

pub fn place(saved: &Variant) -> Vec2 {
    match *saved {
        Variant::Vector2([x, y]) => Vec2 { x, y },
        ref other => panic!("место {other:?}"),
    }
}

fn stack(saved: &Variant) -> Stack {
    let [item, count] = saved.as_array().unwrap() else {
        panic!("стопка {saved:?}");
    };
    Stack::new(
        Item(item.as_int().unwrap() as u16),
        count.as_int().unwrap() as u32,
    )
}

fn land(name: &str) -> Option<Biome> {
    Biome::ALL.into_iter().find(|land| land.id() == name)
}

/// Котик на улице, и котолёт никуда не летит.
pub fn leave(world: &mut GameWorld) {
    world.hero.indoors = false;
    (world.voyage.countdown, world.voyage.flight) = (None, None);
}

pub fn act(world: &mut GameWorld, case: &Variant, deed: &[Variant]) {
    leave(world);
    let int = |i: usize| deed[i].as_int().unwrap();
    let float = |i: usize| deed[i].as_float().unwrap();
    let flag = |i: usize| deed[i] == Variant::Bool(true);
    let list = |i: usize| deed[i].as_array().unwrap();
    let find = |world: &GameWorld, yard: &str, number: i64| {
        world
            .building_at(cell(&case.list(yard)[number as usize]))
            .unwrap()
    };
    match deed[0].as_str().unwrap() {
        "slot" => world.bag.slots[int(1) as usize] = stack(&deed[2]),
        "bag" => {
            for (slot, saved) in world.bag.slots.iter_mut().zip(list(1)) {
                *slot = stack(saved);
            }
        }
        "give" => {
            for given in list(1) {
                world.bag.add(&world.catalog, stack(given));
            }
        }
        "chest" => {
            let i = find(world, "boxes", int(1));
            let chest = world.buildings[i].chest.as_mut().unwrap();
            for (slot, saved) in chest.slots.iter_mut().zip(list(2)) {
                *slot = stack(saved);
            }
        }
        "move" => world.hero.position = place(&deed[1]),
        "drop" => {
            let drop = Drop::new(stack(&deed[1]), place(&deed[2]));
            world.drops.restore(drop);
            world.drops.list.last_mut().unwrap().grounded = true; // В кучку с такой же не ложится.
        }
        "sweep" => {
            world.drops.list.clear();
            world.loot.clear();
        }
        "burner" => {
            let i = find(world, "burners", int(1));
            let Work::Burner(burner) = &mut world.buildings[i].work else {
                panic!("здесь не горелка");
            };
            burner.fuel = list(2).iter().map(stack).collect();
            (burner.left, burner.color, burner.enabled) = (float(3), int(4) as u8, flag(5));
            let lit = burner.enabled && burner.left > 0.0;
            let color = if lit { burner.color } else { 0 };
            let Cell { x, y } = world.buildings[i].cell;
            let placed = world.beams.at_mut(y as usize * WIDTH + x as usize).unwrap();
            placed.dir = int(6) as u8;
            if let Device::Burner { flame, .. } = &mut placed.device {
                *flame = color;
            }
        }
        "arcs" => world.rainbow.arcs = int(1) as u8,
        "later" => world.clock.seconds += float(1),
        "clock" => world.clock.time = float(1),
        "help" => {
            for (favor, saved) in world.favors.iter_mut().zip(list(1)) {
                let saved = saved.as_array().unwrap();
                (favor.level, favor.brought) =
                    (saved[0].as_int().unwrap(), saved[1].as_int().unwrap());
            }
            world.team.helped_village = world.favors.iter().any(|favor| favor.level > 0);
        }
        "signal" => {
            let game = world.rest.get_mut("game").unwrap();
            for (i, key) in ["objective_stage", "stats_ore", "nights_survived"]
                .iter()
                .enumerate()
            {
                game.set(key, int(i + 1));
            }
            let plans = list(7).iter().map(|plan| plan.as_str().unwrap().to_owned());
            game.set("blueprints", Variant::PackedStringArray(plans.collect()));
            let plans = list(7)
                .iter()
                .filter_map(|plan| Known::blueprint(plan.as_str().unwrap()));
            world.team.blueprints = plans.collect();
            world.rainbow.sent = flag(4);
            world.rainbow.hold = flag(5).then(|| float(6));
        }
        "rocket" | "cabin" => {
            let voyage = &mut world.voyage;
            let rocket = voyage.rocket.as_mut().unwrap();
            let hold = land(deed[2].as_str().unwrap()).map(Port::Land);
            (rocket.fuel, rocket.hold) = (float(1), hold);
            voyage.siege.fuels = false;
            if let [_, _, _, countdown, flight] = deed {
                world.hero.indoors = true;
                let time = |time: &Variant| time.as_float().filter(|&time| time >= 0.0);
                (voyage.countdown, voyage.flight) = (time(countdown), time(flight));
            }
        }
        "purse" => {
            world.purse.fish = Some(int(1));
            world.voyage.bought = Some(int(2)).filter(|&day| day >= 0);
        }
        "tile" => {
            let Cell { x, y } = cell(&deed[1]);
            world.set_tile(x, y, int(2) as u8);
        }
        "fell" => {
            world.hero.position = place(&deed[1]);
            world.mark_fall();
            if flag(4) {
                world.clock.seconds += 300.0;
                return;
            }
            let bag: Vec<Stack> = list(3).iter().map(stack).collect();
            let mut drop = Drop::new(Stack::new(Item::LOOT_BAG, 1), place(&deed[2]));
            (drop.grounded, drop.keeps) = (true, true);
            world.loot.push(Loot {
                drop,
                bag,
                bag_owner: None,
            });
        }
        "day" => world.clock.day = int(1),
        "hire" => _ = world.hire(place(&deed[1])),
        "fish" => {
            let i = world.building_at(cell(&deed[1])).unwrap();
            let Work::Pail(pail) = &mut world.buildings[i].work else {
                panic!("здесь не копилка");
            };
            pail.fish = int(2) as i32;
        }
        "stock" => {
            world.waters.list[int(1) as usize].fish = float(2);
            let gone = world.bag.count_of(Item::BUCKET_FISH) - int(3) as u32;
            world.bag.remove(Item::BUCKET_FISH, gone);
        }
        "craft" => {
            let item = Item(int(1) as u16);
            let recipe = *world.catalog.recipe_for(item).unwrap();
            for &(part, count) in recipe.inputs() {
                world.bag.remove(part, count.into());
            }
            world.bag.add(&world.catalog, Stack::new(item, 1));
        }
        "trade" => {
            let [from, to] = [1, 2].map(|i| Item(int(i) as u16));
            world.bag.remove(from, 1);
            world.bag.add(&world.catalog, Stack::new(to, 1));
        }
        "read" => {
            let read = cell(&deed[1]);
            world
                .land
                .terminals
                .retain(|terminal| terminal.cell != read);
            let game = world.rest.get_mut("game").unwrap();
            game.set("tasks_done", int(2));
        }
        "raise" => {
            let kind = Machine::from_key(deed[1].as_str().unwrap()).unwrap();
            world
                .build(kind, cell(&deed[2]))
                .expect("постройка встала и в игре");
            world.bag.remove(Item(int(3) as u16), 1);
        }
        "take" => {
            let lying = world.drops.list.len();
            let i = world.building_at(cell(&deed[1])).unwrap();
            _ = world.pick_up(i);
            let Variant::PackedFloat64Array(tosses) = &deed[2] else {
                panic!("куда подпрыгнуло, не записано");
            };
            let mut tosses = tosses.as_chunks().0.iter();
            let fresh = world.drops.list[lying..].iter_mut();
            fresh.for_each(|drop| settle(drop, tosses.next()));
            assert_eq!(tosses.count(), 0, "в игре выпало больше вещей");
        }
        "mend" => {
            let i = world.building_at(cell(&deed[1])).unwrap();
            world.buildings[i].broken = false;
        }
        "rest" => (),
        other => panic!("{other} неизвестно"),
    }
}
