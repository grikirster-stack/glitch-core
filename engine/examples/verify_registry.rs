//! Сверка построек в лапах и под ударом со свежей выгрузкой tools/registry_reference.gd.
//! Действия берутся из файла, а что из них вышло, Rust считает сам.
use mur_glitch_core::{
    beams::Device,
    body::center,
    catalog::{Item, Machine},
    godot::Variant,
    hero::Traits,
    inventory::{Inventory, Stack},
    legacy_save::LegacySave,
    math::Vec2,
    paws::{Event, Hands, Land, Paws},
    skills::Skills,
    terrain::WIDTH,
    world::{Denial, GameWorld, Player, Taken, Work, STEP},
    worldgen::Cell,
};
use std::collections::BTreeMap;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/registry.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/registry_reference.gd");
    let cases = Variant::decode(&file).expect("Выгрузка не читается");
    let cases = cases.as_array().unwrap();
    let mut done: BTreeMap<String, u32> = BTreeMap::new();
    let mut failures = 0;
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
        world.drops.list.clear();
        // Рюкзак в этой выгрузке открыт весь.
        world.bag.set_open(Inventory::SIZE);
        pack(&mut world.bag, case.get("bag").unwrap());
        for (count, step) in case.list("steps").iter().enumerate() {
            let action = step.get("act").unwrap();
            let said = act(&mut world, action);
            for word in &said {
                let name = format!("{} {word}", action.text("do", ""));
                *done.entry(name).or_insert(0) += 1;
            }
            world.settle_beams();
            let wrong: Vec<_> = look(&mut world, action, said)
                .into_iter()
                .filter(|(part, rust)| step.get(part).unwrap() != rust)
                .collect();
            for (part, rust) in &wrong {
                eprintln!("Мир {number}, действие {count}, {part}: {action:?}");
                eprintln!("  Godot {:?}\n  Rust  {rust:?}", step.get(part).unwrap());
            }
            if !wrong.is_empty() {
                // Дальше миры расходятся всё сильнее, смотреть там не на что.
                failures += 1;
                break;
            }
        }
    }
    assert_eq!(failures, 0, "Миров с расхождениями");
    let steps: usize = cases.iter().map(|case| case.list("steps").len()).sum();
    println!("Godot и Rust: постройки совпали, {steps} действий. {done:?}");
}

/// Рюкзак одним списком: выбранная ячейка, потом предмет, сколько и память каждой.
fn pack(bag: &mut Inventory, saved: &Variant) {
    let Variant::PackedInt64Array(numbers) = saved else {
        panic!("рюкзак {saved:?}")
    };
    bag.selected = numbers[0] as usize;
    let (cells, _) = numbers[1..].as_chunks::<3>();
    for (slot, &[item, count, dna]) in bag.slots.iter_mut().zip(cells) {
        *slot = Stack::with_dna(Item(item as u16), count as u32, dna);
    }
}

/// Повторяет действие и отвечает теми же словами, что `WORDS` в инструменте.
fn act(world: &mut GameWorld, action: &Variant) -> Vec<String> {
    let place = cell(action);
    let found = world.building_at(place);
    let denied = |denial: Denial| vec![format!("{denial:?}")];
    match action.text("do", "") {
        "pack" => pack(&mut world.bag, action.get("bag").unwrap()),
        "hand" => {
            hold(world, action);
            return press(world, place);
        }
        "take" => {
            hold(world, action);
            return match world.pick_up(found.unwrap()) {
                Ok(Taken { lens, dropped, .. }) => {
                    let word = if dropped { "Dropped" } else { "Taken" };
                    let lens = lens.then_some("Lens");
                    [word].into_iter().chain(lens).map(String::from).collect()
                }
                Err(denial) => denied(denial),
            };
        }
        "mend" => {
            hold(world, action);
            world.repair_held(found.unwrap());
        }
        "halt" => world.halt(found.unwrap()),
        "flame" => {
            let color = action.int("color", 0) as u8;
            let place = place.y as usize * WIDTH + place.x as usize;
            let placed = world.beams.at_mut(place).unwrap();
            if let Device::Burner { flame, .. } = &mut placed.device {
                *flame = color;
            }
        }
        "hit" => {
            let luck = if action.flag("spared", false) {
                0.0
            } else {
                1.0
            };
            world.damage(found.unwrap(), action.float("amount", 0.0), luck);
        }
        other => panic!("неизвестное действие {other}"),
    }
    Vec::new()
}

fn cell(action: &Variant) -> Cell {
    match action.get("cell") {
        Some(&Variant::Vector2i([x, y])) => Cell { x, y },
        other => panic!("клетка {other:?}"),
    }
}

/// Герой встаёт на место из выгрузки и берёт вещь в лапу.
fn hold(world: &mut GameWorld, action: &Variant) {
    let Some(&Variant::Vector2([x, y])) = action.get("hero") else {
        panic!("место героя {action:?}")
    };
    world.hero.position = Vec2 { x, y };
    let number = |key| action.int(key, 0);
    world.bag.selected = number("slot") as usize;
    let stack = Stack::new(Item(number("item") as u16), number("count") as u32);
    world.bag.slots[world.bag.selected] = stack;
}

/// Правая кнопка: лапы решают, чья это работа, постройку ставит и крутит мир.
fn press(world: &mut GameWorld, place: Cell) -> Vec<String> {
    let mut paws = Paws::default();
    let hands = Hands {
        at: center((place.x, place.y)),
        dig: false,
        place: true,
    };
    let buildings = &world.buildings;
    let at = |x, y| buildings.iter().find(|b| b.cell == Cell { x, y });
    let mut land = Land {
        catalog: &world.catalog,
        cells: &mut world.cells,
        sheath: &mut world.backs,
        built: &|x, y| at(x, y).is_some(),
        turns: &|x, y| at(x, y).is_some_and(|building| building.turns()),
        guarded: &|_, _| false,
        vent: &|_, _| false,
    };
    let (hero, bag) = (&mut world.hero, &mut world.bag);
    paws.step(&mut land, hero, bag, &Traits::default(), hands, STEP);
    let mut said = Vec::new();
    for event in paws.events {
        let answer = match event {
            Event::Turned { .. } => world.turn(world.building_at(place).unwrap()),
            Event::Foreign { .. } => world.build_held(place),
            Event::Refused { why, .. } => {
                said.push(format!("{why:?}"));
                continue;
            }
            other => panic!("лапы сделали {other:?}"),
        };
        said.extend(answer.err().map(|denial| format!("{denial:?}")));
    }
    said
}

/// Всё, что видно после действия, в том же порядке, что `_step` в инструменте.
fn look(
    world: &mut GameWorld,
    action: &Variant,
    said: Vec<String>,
) -> Vec<(&'static str, Variant)> {
    let number = |n: i64| Variant::Int(n);
    let drops = world.drops.list.drain(..).map(|drop| {
        let Stack {
            item, count, dna, ..
        } = drop.stack;
        Variant::Array(vec![
            number(item.0.into()),
            number(count.into()),
            number(dna),
            Variant::Vector2([drop.position.x, drop.position.y]),
            Variant::Bool(drop.keeps),
        ])
    });
    let drops = Variant::Array(drops.collect());
    let mut bag = vec![world.bag.selected as i64];
    for slot in &world.bag.slots {
        bag.extend([slot.item.0.into(), slot.count.into(), slot.dna]);
    }
    let buildings: Vec<_> = (0..world.buildings.len())
        .map(|i| building(world, i))
        .collect();
    let touched = world.building_at(cell(action));
    let touched = touched.map_or(String::new(), |i| buildings[i].clone());
    let rays = world.beams.segments().iter().flat_map(|s| {
        let ends = [s.from[0], s.from[1], s.to[0], s.to[1]];
        let [dir, color, thin] = [s.dir, s.color, s.thin.into()].map(i32::from);
        ends.into_iter().chain([dir, color, s.air, thin])
    });
    let Cell { x, y } = cell(action);
    let said = said.into_iter().map(Variant::String).collect();
    vec![
        ("said", Variant::Array(said)),
        ("drops", drops),
        ("bag", Variant::PackedInt64Array(bag)),
        ("building", Variant::String(touched)),
        ("buildings", number(hash(&buildings.join("\n")))),
        ("rays", Variant::PackedInt32Array(rays.collect())),
        ("light", Variant::Float(world.lights.at(x, y))),
    ]
}

/// То же, что `_building` в инструменте.
fn building(world: &GameWorld, i: usize) -> String {
    let m = &world.buildings[i];
    let dir = world.beams.placed()[i].dir;
    let mut line = format!(
        "{} {} {}, {dir}, {:?} of {:?}, {} {} {} {}",
        m.kind.key(),
        m.cell.x,
        m.cell.y,
        m.hp,
        m.max_hp,
        m.permanent,
        m.turn_free,
        m.kept,
        m.broken
    );
    if let (Machine::Chest, Some(chest)) = (m.kind, &m.chest) {
        line += &format!(", owner {}", chest.owner.unwrap_or(-1));
    }
    if let Work::Pharos(pharos) = &m.work {
        let (color, lens) = (pharos.color, pharos.lens);
        line += &format!(", {color} {lens} {} {:?}", pharos.dome_up, pharos.dome_hp);
    }
    line
}

/// `String.hash()` из Godot.
fn hash(text: &str) -> i64 {
    let step = |h: u32, c: char| h.wrapping_mul(33).wrapping_add(c.into());
    text.chars().fold(5381, step).into()
}
