//! Сверка построек в лапах и под ударом со свежей выгрузкой tools/registry_reference.gd.
//! Действия берутся из файла, а что из них вышло, Rust считает сам.
#[path = "common/sounds.rs"]
mod sounds;

use mur_glitch_core::{
    beams::Device,
    body::center,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    hero::Traits,
    inventory::{Inventory, Stack},
    legacy_save::LegacySave,
    math::Vec2,
    paws::{Event, Hands, Land, Paws},
    skills::Skills,
    terrain::{Lands, WIDTH},
    world::{
        Denial, GameWorld, Key, Player, PressState, RainbowEvent, Reply, Taken, Tap, Work, STEP,
    },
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
    let mut heard = sounds::Heard::default();
    for (number, case) in cases.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
        // Уголь из рюкзака в пустую топку котик кладёт только в этой версии.
        world.bell_only = true;
        world.drops.list.clear();
        // Рюкзак в этой выгрузке открыт весь.
        world.bag.set_open(Inventory::SIZE);
        pack(&mut world.bag, case.get("bag").unwrap());
        world.book = Lands(case.int("book", 0) as u8);
        for (count, step) in case.list("steps").iter().enumerate() {
            let action = step.get("act").unwrap();
            world.ear.cues.clear();
            let mut said = act(&mut world, action);
            for word in &said {
                let name = format!("{} {word}", action.text("do", ""));
                *done.entry(name).or_insert(0) += 1;
            }
            world.settle_beams();
            let lit = |event| matches!(event, RainbowEvent::Lit(..)).then(|| "Lit".to_owned());
            said.extend(world.rainbow.events.drain(..).filter_map(lit));
            let wrong: Vec<_> = look(&mut world, action, said)
                .into_iter()
                .filter(|(part, rust)| step.get(part).unwrap() != rust)
                .collect();
            for (part, rust) in &wrong {
                eprintln!("Мир {number}, действие {count}, {part}: {action:?}");
                eprintln!("  Godot {:?}\n  Rust  {rust:?}", step.get(part).unwrap());
            }
            let noise = heard.compare(&world.ear.cues, sounds::rows(step.get("sounds").unwrap()));
            if let Some(noise) = &noise {
                eprintln!("Мир {number}, действие {count}, {noise}: {action:?}");
            }
            if !wrong.is_empty() || noise.is_some() {
                // Дальше миры расходятся всё сильнее, смотреть там не на что.
                failures += 1;
                break;
            }
        }
    }
    assert_eq!(failures, 0, "Миров с расхождениями");
    let steps: usize = cases.iter().map(|case| case.list("steps").len()).sum();
    println!("Godot и Rust: постройки совпали, {steps} действий. {done:?}");
    println!("Звуков {}: {:?}", heard.total(), heard.counts());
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
    let place = cell(action, "cell");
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
            return world.pick_up(found.unwrap()).map_or_else(denied, took);
        }
        "use" => {
            hold(world, action);
            return use_key(world, action);
        }
        "tap" => {
            hold(world, action);
            let placing = action.flag("placing", false);
            let expected = action.text("tap", "");
            let actual = match world.tap(point(action, "at"), placing) {
                None => String::new(),
                Some(Tap::Mend(_)) => "Mend".to_owned(),
                Some(Tap::Arm(_)) => "Arm".to_owned(),
                Some(tap) => format!("{tap:?}"),
            };
            // Далеко ли целая постройка, игра спрашивает только у правой кнопки.
            let silent = !placing && expected.is_empty() && actual == "Far";
            assert!(
                silent || actual == expected,
                "{actual}, а в игре {expected}: {action:?}"
            );
        }
        "halt" => world.halt(found.unwrap()),
        "arcs" => {
            world.rainbow.arcs = action.int("arcs", 0) as u8;
            world.rainbow.hold = action.flag("relay", false).then_some(50.0);
        }
        "flame" => {
            let color = action.int("color", 0) as u8;
            let place = place.y as usize * WIDTH + place.x as usize;
            let placed = world.beams.at_mut(place).unwrap();
            if let Device::Burner { flame, .. } = &mut placed.device {
                *flame = color;
            }
            if let Work::Burner(burner) = &mut world.buildings[found.unwrap()].work {
                burner.color = color;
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

fn cell(action: &Variant, key: &str) -> Cell {
    match action.get(key) {
        Some(&Variant::Vector2i([x, y])) => Cell { x, y },
        other => panic!("клетка {other:?}"),
    }
}

fn point(action: &Variant, key: &str) -> Vec2 {
    match action.get(key) {
        Some(&Variant::Vector2([x, y])) => Vec2 { x, y },
        other => panic!("точка {key}: {other:?}"),
    }
}

/// Герой встаёт на место из выгрузки и берёт вещь в лапу.
fn hold(world: &mut GameWorld, action: &Variant) {
    world.hero.position = point(action, "hero");
    let number = |key| action.int(key, 0);
    world.bag.selected = number("slot") as usize;
    let stack = Stack::new(Item(number("item") as u16), number("count") as u32);
    world.bag.slots[world.bag.selected] = stack;
}

/// Клавиша E. На каждом шаге сверяется, кому она достанется и сколько осталось держать.
fn use_key(world: &mut GameWorld, action: &Variant) -> Vec<String> {
    world.key = Key::default();
    let mut said = Vec::new();
    for (number, step) in action.list("steps").iter().enumerate() {
        let aim = cell(step, "aim");
        let target = world.target(aim);
        let deed = target.map_or(String::new(), |target| format!("{:?}", target.deed));
        let place = target.map_or(Cell { x: -1, y: -1 }, |target| target.cell);
        let expected = (step.text("deed", ""), cell(step, "cell"));
        let actual = (deed.as_str(), place);
        assert_eq!(actual, expected, "цель E, шаг {number}, {action:?}");
        let Some(progress) = step.get("progress") else {
            break;
        };
        let told = said.contains(&"Status".to_owned());
        said.extend(match world.touch(aim, true) {
            None | Some(Reply::Switched(_)) => Vec::new(),
            Some(Reply::Loaded(cell)) => {
                let i = world.building_at(cell).unwrap();
                match &world.buildings[i].work {
                    Work::Cauldron(pot) if pot.job.is_some() => vec!["Boiled".into()],
                    Work::Cauldron(_) => vec!["Added".into()],
                    _ => Vec::new(),
                }
            }
            Some(Reply::Stocked(_, swapped)) => {
                vec![if swapped { "Swapped" } else { "Stocked" }.into()]
            }
            Some(Reply::Returned(_)) => vec!["Returned".into()],
            Some(Reply::Blocked(_)) => vec!["Hero".into()],
            Some(Reply::Full(_)) => vec!["Full".into()],
            Some(Reply::Unfit(_)) => vec!["Unfit".into()],
            Some(Reply::Lacking(_)) => vec!["Lacking".into()],
            Some(Reply::Repeated(_)) => vec!["Repeated".into()],
            Some(Reply::Repaired(_)) => vec!["Repaired".into()],
            Some(Reply::Taken(taken)) => took(taken),
            Some(Reply::Status(_)) if told => Vec::new(),
            Some(Reply::Status(_)) => vec!["Status".into()],
            Some(Reply::Collected(_)) => vec!["Taken".into()],
            Some(Reply::Plucked(flower)) if flower.found.is_none() => vec!["Plucked".into()],
            Some(Reply::Plucked(_)) => vec!["Plucked".into(), "Herbarium".into()],
            Some(Reply::Tied(tied)) => vec![if tied { "Tied" } else { "Untied" }.into()],
            Some(Reply::Dim) => vec!["Dim".into()],
            Some(reply) => panic!("чужое дело: {reply:?}, {action:?}"),
        });
        let held = Variant::Float(world.key.progress());
        assert_eq!(&held, progress, "E держат, шаг {number}, {action:?}");
    }
    said
}

fn took(Taken { lens, dropped, .. }: Taken) -> Vec<String> {
    let word = if dropped { "Dropped" } else { "Taken" };
    let lens = lens.then_some("Lens");
    [word].into_iter().chain(lens).map(String::from).collect()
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
        workshop: world.is_workshop(),
        free: world.is_workshop(),
        catalog: &world.catalog,
        cells: &mut world.cells,
        sheath: &mut world.backs,
        built: &|x, y| at(x, y).is_some(),
        turns: &|x, y| at(x, y).is_some_and(|building| building.turns()),
        guarded: &|_, _| false,
        yard: &|_, _| false,
        vent: &|_, _| false,
        soiled: &|_, _| false,
        pond: &|_, _, _| false,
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
    let place = cell(action, "cell");
    let touched = world.building_at(place);
    let touched = touched.map_or(String::new(), |i| buildings[i].clone());
    let rays = world.beams.segments().iter().flat_map(|s| {
        let ends = [s.from[0], s.from[1], s.to[0], s.to[1]];
        let [dir, color, thin] = [s.dir, s.color, s.thin.into()].map(i32::from);
        ends.into_iter().chain([dir, color, s.air, thin])
    });
    let doors = world.cells.tiles().iter();
    let doors = doors.filter(|&&tile| tile == Tile::DOOR_OPEN.0).count();
    let said = said.into_iter().map(Variant::String).collect();
    vec![
        ("said", Variant::Array(said)),
        ("drops", drops),
        ("bag", Variant::PackedInt64Array(bag)),
        ("building", Variant::String(touched)),
        ("buildings", number(hash(&buildings.join("\n")))),
        ("rays", Variant::PackedInt32Array(rays.collect())),
        ("core", core(world)),
        ("light", Variant::Float(world.lights.at(place.x, place.y))),
        ("doors", number(doors as i64)),
    ]
}

/// Какие дуги горят и какое ядро слушается.
fn core(world: &GameWorld) -> Variant {
    let Cell { x, y } = world.rainbow.cell.unwrap_or(Cell { x: -1, y: -1 });
    let arcs = Variant::Int(world.rainbow.arcs.into());
    Variant::Array(vec![arcs, Variant::Vector2i([x, y])])
}

/// То же, что `_building` в инструменте.
fn building(world: &GameWorld, i: usize) -> String {
    let m = &world.buildings[i];
    let placed = &world.beams.placed()[i];
    let line = format!(
        "{} {} {}, {}, {:?} of {:?}, {} {} {} {}",
        m.kind.key(),
        m.cell.x,
        m.cell.y,
        placed.dir,
        m.hp,
        m.max_hp,
        m.permanent,
        m.turn_free,
        m.kept,
        m.broken
    );
    let own = match (&m.work, &placed.device) {
        (Work::Burner(burner), _) => {
            let fuel = burner.fuel.iter();
            let fuel: Vec<_> = fuel.map(|s| [s.item.0.into(), s.count]).collect();
            let (left, color) = (burner.left, burner.color);
            format!("{fuel:?} {left:?} {color} {}", burner.enabled)
        }
        (Work::Pharos(pharos), _) => format!(
            "{} {} {} {:?} {}",
            pharos.color, pharos.lens, pharos.dome_up, pharos.dome_hp, pharos.lamp_off
        ),
        (Work::Ember(ember), Device::Ember { color, .. }) => format!("{} {color}", ember.coal),
        (Work::Button(left), Device::Gate { open, .. }) => format!("{open} {left:?}"),
        (Work::Barrel(barrel), _) => format!("{:?}", barrel.water),
        (Work::Dispenser(dispenser), _) => dispenser.gift.to_string(),
        (Work::FlowerLamp(lamp), _) => lamp.petal.to_string(),
        (Work::Bud(bud), _) => format!(
            "{:?} {} {} {} {}",
            m.progress,
            bud.bloom,
            bud.lit,
            bud.lead(),
            bud.harvests
        ),
        (Work::Press(press), _) => {
            let state = match press.state() {
                _ if m.broken => "сломан",
                PressState::Idle => "Ждёт волокно",
                PressState::Working => "Прессует",
                PressState::Full => "Выход полон",
                PressState::WrongSide => "Не та сторона",
            };
            let (batch, queued, panels) = (press.batch, press.queued, press.panels);
            format!("{batch} {queued} {:?} {panels} {state}", m.progress)
        }
        (Work::Siren(siren), _) => format!("{:?} {}", siren.charge, siren.charging),
        (Work::Oven(oven), _) => {
            let rows = |stock: &[Stack]| -> Vec<[u32; 2]> {
                let rows = stock.iter();
                rows.map(|s| [s.item.0.into(), s.count]).collect()
            };
            let (stock, in_work) = (rows(&oven.stock), rows(&oven.in_work));
            let (bake, inside) = (oven.bake as u8, oven.inside as u8);
            let (baking, job) = (oven.job.is_some(), oven.job.unwrap_or(0.0));
            let progress = m.progress;
            format!("{stock:?} {in_work:?}, {bake} {inside}, {baking} {job:?}, {progress:?}")
        }
        (Work::Cauldron(cauldron), _) => {
            let ids = |gifts: &[Item]| gifts.iter().map(|gift| gift.0).collect::<Vec<_>>();
            let (pot, job) = (ids(&cauldron.pot), cauldron.job.unwrap_or(0.0));
            let last = cauldron.last.as_ref();
            let hits = last.map_or(-1, |last| i32::from(last.hits));
            let last = last.map_or(Vec::new(), |last| ids(&last.pot));
            format!(
                "{pot:?} {} {job:?}, {last:?} {hits}",
                cauldron.job.is_some()
            )
        }
        (Work::SporeBed(bed), _) => {
            format!("{} {:?} {:?} {}", bed.tray, bed.grow, m.progress, bed.lit)
        }
        (_, Device::Accumulator(store)) => {
            let (color, giving) = (store.color, u8::from(store.giving));
            format!("{color} {giving} {:?}", store.stored)
        }
        (_, Device::Glass { filter, .. }) => filter.to_string(),
        (_, Device::Counter { value, .. }) => value.to_string(),
        (_, Device::Latch { on, .. }) => on.to_string(),
        (_, Device::Gate { open, .. }) if m.kind == Machine::Lever => open.to_string(),
        (_, Device::Mirror { split }) => split.to_string(),
        (_, Device::Shutter { yes, .. }) => u8::from(*yes).to_string(),
        _ if m.kind == Machine::Chest => {
            let owner = m.chest.as_ref().and_then(|chest| chest.owner);
            format!("owner {}", owner.unwrap_or(-1))
        }
        _ => return line,
    };
    format!("{line}, {own}")
}

/// `String.hash()` из Godot.
fn hash(text: &str) -> i64 {
    let step = |h: u32, c: char| h.wrapping_mul(33).wrapping_add(c.into());
    text.chars().fold(5381, step).into()
}
