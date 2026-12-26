//! Сверка карточки «Сейчас» со свежей выгрузкой tools/now_reference.gd: те же дела в том же мире, и
//! карточка говорит то же самое.
#[path = "common/world.rs"]
mod look;

use look::{compare_save, player, tree};
use mur_glitch_core::{
    beams::Device,
    catalog::{Item, Known},
    drops::Drop,
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::{Biome, WIDTH},
    world::{Card, GameWorld, Loot, Work},
    worldgen::Cell,
};
use std::collections::BTreeMap;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/now.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/now_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let (mut failures, mut asked) = (0, 0);
    let mut told: BTreeMap<String, u32> = BTreeMap::new();
    for (number, case) in dump.list("worlds").iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        world.purse.fish = Some(60);
        let title = format!("Мир {number}, {}", world.land.biome.id());
        let before = failures;
        for (count, step) in case.list("deeds").iter().enumerate() {
            let [deed, wait, touch, card] = step.as_array().unwrap() else {
                panic!("{step:?}");
            };
            act(&mut world, case, deed.as_array().unwrap());
            for _ in 0..wait.as_int().unwrap() {
                world.step();
            }
            let godot = card.as_array().unwrap();
            let rust = world.now(*touch == Variant::Bool(true));
            let rust = rust.map(|card| shown(&world, card, godot.last().unwrap()));
            asked += 1;
            if rust.as_deref() != Some(godot) {
                failures += 1;
                eprintln!(
                    "{title}, вопрос {count} после {deed:?}, котик {:?}",
                    world.hero.position
                );
                eprintln!("  Godot {godot:?}\n  Rust  {rust:?}");
                break; // Память карточки дальше у каждого своя.
            }
            let words = godot[0].as_str().unwrap().split(" · ").next().unwrap();
            *told.entry(words.to_owned()).or_insert(0) += 1;
        }
        leave(&mut world);
        if failures == before {
            failures += compare_save(&title, tree(case, "lived"), &world, true);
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
fn shown(world: &GameWorld, card: Card, whose: &Variant) -> Vec<Variant> {
    let Card {
        text,
        title,
        detail,
        counter,
        have,
        need,
        icon,
        at,
        make,
        send,
        aim,
    } = card;
    let detail = if whose.as_str() == Some("котолёт") {
        detail
    } else {
        String::new()
    };
    let at = at.unwrap_or(Vec2::new(-1.0, -1.0));
    vec![
        Variant::String(text),
        have.into(),
        need.into(),
        icon.0.into(),
        at.into(),
        counter.into(),
        Variant::String(title),
        Variant::String(detail),
        make.unwrap_or(Item::NONE).0.into(),
        send.into(),
        aim.unwrap_or(Item::NONE).0.into(),
        world.rainbow.arcs.into(),
        world
            .rest
            .get("game")
            .unwrap()
            .int("objective_stage", 0)
            .into(),
        whose.clone(),
    ]
}

fn cell(saved: &Variant) -> Cell {
    match *saved {
        Variant::Vector2i([x, y]) => Cell { x, y },
        ref other => panic!("клетка {other:?}"),
    }
}

fn place(saved: &Variant) -> Vec2 {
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
fn leave(world: &mut GameWorld) {
    world.hero.indoors = false;
    (world.voyage.countdown, world.voyage.flight) = (None, None);
}

fn act(world: &mut GameWorld, case: &Variant, deed: &[Variant]) {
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
            let mut drop = Drop::new(stack(&deed[1]), place(&deed[2]));
            drop.grounded = true;
            world.drops.restore(drop);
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
            (rocket.fuel, rocket.hold) = (float(1), land(deed[2].as_str().unwrap()));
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
                bag_owner: 0,
                kept_for: 0,
            });
        }
        "rest" => (),
        other => panic!("{other} неизвестно"),
    }
}
