//! Сверка окна рюкзака со свежей выгрузкой tools/bag_reference.gd: нажатия берутся из файла, а что
//! из них вышло, Rust считает сам.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{compare_save, player, tree};
use mur_glitch_core::{
    catalog::{Item, Section},
    craft::{Book, Line},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    terrain::WIDTH,
    world::{Building, GameWorld, Notice, Slot},
    worldgen::Cell,
};
use std::collections::BTreeMap;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/bag.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/bag_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let worlds = dump.list("worlds");
    let mut done: BTreeMap<String, u32> = BTreeMap::new();
    let (mut failures, mut steps) = (0, 0);
    let mut peeks = Peeks::default();
    let mut hints = Hints::default();
    let mut heard = sounds::Heard::default();
    for (number, case) in worlds.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        world.bell_only = true;
        world.drops.list.clear();
        let mut book = world.book();
        let before = failures;
        for (count, step) in case.list("steps").iter().enumerate() {
            let act = step.get("act").unwrap();
            let craft = (act.text("do", "") == "craft")
                .then(|| world_line(&world, act).output(&world.catalog).0);
            if let Some(item) = craft {
                hints.check(&world, item, act.get("before").unwrap());
            }
            // Открыли окно заново — и список в нём собран заново.
            let kept = !matches!(act.text("do", ""), "deal" | "open" | "stuff");
            let notice = play(&mut world, act);
            if kept {
                if !world.is_workshop() {
                    book.refresh(&world.catalog, &world.known());
                }
            } else {
                book = world.book();
            }
            if let Some(item) = craft {
                hints.check(&world, item, act.get("after").unwrap());
            }
            if act.text("do", "") == "deal" {
                let lines = book.listed(&world.catalog, None);
                let expected = step.list("hints");
                assert_eq!(lines.len(), expected.len());
                for (line, tip) in lines.into_iter().zip(expected) {
                    hints.check(&world, line.output(&world.catalog).0, tip);
                }
            }
            if let Some(notice) = notice {
                *done.entry(kind(notice)).or_insert(0) += 1;
            }
            let cue = notice.and_then(Notice::cue);
            let noise = sounds::rows(step.get("sounds").unwrap());
            if let Some(noise) = heard.compare(cue.as_slice(), noise) {
                failures += 1;
                eprintln!("Мир {number}, нажатие {count}, {noise}: {}", brief(act));
            }
            let mut parts = look(&mut world, &book, step, act, notice);
            let rows = step.list("peeks").iter().map(|row| peeks.row(&world, row));
            parts.push(("peeks", Variant::Array(rows.collect())));
            for (part, rust) in parts {
                let godot = step.get(part).expect(part);
                if *godot != rust {
                    failures += 1;
                    eprintln!("Мир {number}, нажатие {count}, {part}: {}", brief(act));
                    eprintln!("  Godot {}\n  Rust  {}", brief(godot), brief(&rust));
                }
            }
            steps += 1;
            if failures > before {
                break; // Дальше вещи лежат каждая по-своему.
            }
        }
        if failures == before {
            world.close_bag();
            world.drops.list.clear();
            let title = format!("Мир {number}");
            failures += compare_save(&title, tree(case, "lived"), &world, true);
            if !world.is_workshop() {
                hints.chain(&mut world, case.list("chain"));
            }
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    let Peeks {
        hidden,
        empty,
        filled,
        more,
    } = peeks;
    assert!(
        hidden > 0 && empty > 0 && filled > 0 && more > 0,
        "Не все виды плашек проверены"
    );
    let total = hidden + empty + filled;
    println!(
        "Сверок сундуков и ящиков {total}, скрыто {hidden}, пустых {empty}, с вещами {filled}, с продолжением {more}"
    );
    let Hints {
        single,
        group,
        empty,
        seen,
        free,
    } = hints;
    assert!(
        single > 0 && group > 0 && empty > 0 && seen > 0 && free > 0,
        "Не все виды подсказки «Откроет» проверены"
    );
    println!(
        "«Откроет» — один рецепт {single}, несколько {group}, без открытий {empty}, уже знакомо {seen}, мастерская {free}"
    );
    println!("Godot и Rust переложили вещи одинаково, нажатий {steps}. {done:?}");
    println!("Звуков {}: {:?}", heard.total(), heard.counts());
}

#[derive(Default)]
struct Hints {
    single: usize,
    group: usize,
    empty: usize,
    seen: usize,
    free: usize,
}

impl Hints {
    fn chain(&mut self, world: &mut GameWorld, rows: &[Variant]) {
        world.bag.seen = [Item::SAND, Item::COPPER_INGOT, Item::STONE]
            .into_iter()
            .collect();
        assert_eq!(rows.len(), 5);
        for row in rows {
            let [id, before, after] = row.as_array().unwrap() else {
                panic!("Ожидались предмет и две подсказки");
            };
            let item = Item(id.as_int().unwrap() as u16);
            self.check(world, item, before);
            world.bag.seen.insert(item);
            self.check(world, item, after);
        }
    }

    fn check(&mut self, world: &GameWorld, item: Item, expected: &Variant) {
        let hint = world.unlock_hint(item);
        let actual = hint.map_or(Variant::Nil, Variant::String);
        assert_eq!(&actual, expected, "Подсказка для {item:?}");
        match expected {
            Variant::String(text) if text.contains(" (+") => self.group += 1,
            Variant::String(_) => self.single += 1,
            _ if world.is_workshop() => self.free += 1,
            _ if world.bag.seen.contains(item) => self.seen += 1,
            _ => self.empty += 1,
        }
    }
}

#[derive(Default)]
struct Peeks {
    hidden: usize,
    empty: usize,
    filled: usize,
    more: usize,
}

impl Peeks {
    /// Из эталона берём лишь адрес. Как в Chest.peek_for, пустой сундук даёт пару
    /// [NONE, 0], лишние виды — [NONE, число], скрытый сундук не даёт ни одной пары.
    fn row(&mut self, world: &GameWorld, expected: &Variant) -> Variant {
        let Variant::PackedInt64Array(data) = expected else {
            panic!("Ожидалась плашка сундука")
        };
        let index = data[0] as i32;
        let cell = Cell {
            x: index % WIDTH as i32,
            y: index / WIDTH as i32,
        };
        let mut row = vec![data[0]];
        if let Some(peek) = world.chest_peek(cell) {
            let items = peek.items();
            self.empty += usize::from(items.is_empty());
            self.filled += usize::from(!items.is_empty());
            self.more += usize::from(peek.more > 0);
            for &(item, count) in items {
                row.extend([i64::from(item.0), count as i64]);
            }
            if items.is_empty() || peek.more > 0 {
                row.extend([i64::from(Item::NONE.0), peek.more as i64]);
            }
        } else {
            self.hidden += 1;
        }
        Variant::PackedInt64Array(row)
    }
}

fn brief(value: &Variant) -> String {
    format!("{value:?}").chars().take(600).collect()
}

/// Повторить нажатие.
fn play(world: &mut GameWorld, act: &Variant) -> Option<Notice> {
    let number = |key| act.int(key, 0) as usize;
    let second = act.flag("second", false);
    let slot = match act.text("kind", "") {
        "chest" => Slot::Chest(number("i")),
        _ => Slot::Bag(number("i")),
    };
    match act.text("do", "") {
        "deal" => {
            deal(world, act);
            None
        }
        "open" => {
            let cell = match act.get("cell") {
                Some(&Variant::Vector2i([x, y])) if x >= 0 => Some(Cell { x, y }),
                _ => None,
            };
            world.open_bag(cell);
            None
        }
        "click" => world.click(slot, second),
        "quick" => world.quick(slot),
        "empty" => world.empty_chest(),
        "fill" => world.fill_chest(),
        "sort" => Some(world.sort_bag()),
        "lock" => world.switch_lock(),
        "throw" => world.throw_hand(if second { 1 } else { u32::MAX }),
        "drop" => world.throw_from(slot, 1),
        "craft" => {
            let line = world_line(world, act);
            world.craft(line)
        }
        "find" => {
            let found = Stack::new(Item(number("item") as u16), 2);
            world.bag.add(&world.catalog, found);
            None
        }
        "stuff" => {
            let empty = world.bag.slots.iter_mut().filter(|slot| slot.is_empty());
            empty.for_each(|slot| *slot = Stack::new(Item::GLASS, 99));
            fill(
                std::slice::from_mut(&mut world.hand),
                act.get("hand").unwrap(),
            );
            world.open_bag(None);
            None
        }
        "wait" => None,
        other => panic!("неизвестное действие {other}"),
    }
}

/// Строка списка, на которую нажали.
fn world_line(world: &GameWorld, act: &Variant) -> Line {
    let made = act.int("made", 0) as usize;
    if world.is_workshop() {
        Line::Free(Item(made as u16))
    } else {
        Line::Recipe(made)
    }
}

/// Раздать вещи заново.
fn deal(world: &mut GameWorld, act: &Variant) {
    world.close_bag();
    let &Variant::Vector2([x, y]) = act.get("hero").unwrap() else {
        panic!("место героя")
    };
    world.hero.position = Vec2 { x, y };
    world.hero.facing = act.int("facing", 1) as i32;
    world.bag.selected = act.int("selected", 0) as usize;
    world.bag.seen = Default::default();
    fill(&mut world.bag.slots, act.get("bag").unwrap());
    let boxes = world.buildings.iter_mut().filter_map(|b| b.chest.as_mut());
    for (chest, saved) in boxes.zip(act.list("boxes")) {
        fill(&mut chest.slots, saved);
    }
    if act.flag("kit", false) {
        world.give_kit();
    }
    world.open_bag(None);
}

fn fill(slots: &mut [Stack], saved: &Variant) {
    let Variant::PackedInt64Array(numbers) = saved else {
        panic!("ячейки {saved:?}")
    };
    let (cells, _) = numbers.as_chunks::<4>();
    for (slot, &[item, count, dna, crop]) in slots.iter_mut().zip(cells) {
        *slot = Stack::with_dna(Item(item as u16), count as u32, dna);
        slot.crop = crop as u32;
    }
}

fn cells(slots: &[Stack]) -> Vec<i64> {
    let cell = |slot: &Stack| {
        [
            slot.item.0.into(),
            slot.count.into(),
            slot.dna,
            slot.crop.into(),
        ]
    };
    slots.iter().flat_map(cell).collect()
}

/// Всё, что видно после нажатия, как `_step` в инструменте.
fn look(
    world: &mut GameWorld,
    book: &Book,
    step: &Variant,
    act: &Variant,
    notice: Option<Notice>,
) -> Vec<(&'static str, Variant)> {
    let packed = |slots: &[Stack]| Variant::PackedInt64Array(cells(slots));
    let drops = world.drops.list.drain(..).map(|drop| {
        // Остальные подпрыгивают как придётся.
        let speed = if drop.thrown {
            drop.velocity
        } else {
            Vec2::default()
        };
        Variant::Array(vec![
            Variant::Int(drop.stack.item.0.into()),
            Variant::Int(drop.stack.count.into()),
            Variant::Int(drop.stack.dna),
            Variant::Vector2([drop.position.x, drop.position.y]),
            Variant::Vector2([speed.x, speed.y]),
            Variant::Float(drop.delay),
            Variant::Bool(!drop.keeps),
        ])
    });
    let drops = Variant::Array(drops.collect());
    let said = notice.map_or(String::new(), |notice| notice.words(world));
    let opened = world.opened().map(|i| &world.buildings[i]);
    let opened = opened.and_then(|building| building.chest.as_ref());
    let boxes = world.buildings.iter().filter_map(boxed);
    let boxes = format!("[{}]", boxes.collect::<Vec<_>>().join(", "));
    let id = |section: Option<Section>| section.map_or(0, |section| section as i64 + 1);
    let sections = book.sections(&world.catalog).into_iter();
    let sections = sections.map(|(section, count)| {
        Variant::Array(vec![Variant::Int(id(section)), Variant::Int(count as i64)])
    });
    let chosen = step.int("section", 0) as usize;
    let chosen = chosen.checked_sub(1).map(|number| Section::ALL[number]);
    let rows = book.listed(&world.catalog, chosen).into_iter();
    let rows = rows.map(|line| match line {
        Line::Recipe(number) => number as i32,
        Line::Free(item) => item.0.into(),
    });
    let homes = world.homes().into_iter().map(|i| {
        let Cell { x, y } = world.buildings[i].cell;
        y * WIDTH as i32 + x
    });
    let homes = Variant::PackedInt32Array(homes.collect());
    let goal = world.goal_words(book, Item(step.int("asked", 0) as u16));
    let mut parts = vec![
        ("homes", homes),
        ("goal", Variant::String(goal)),
        ("hand", packed(&[world.hand])),
        ("bag", packed(&world.bag.slots)),
        ("open", Variant::Int(world.bag.open() as i64)),
        ("box", packed(opened.map_or(&[], |chest| &chest.slots))),
        ("boxes", Variant::Int(hash(&boxes))),
        ("drops", drops),
        ("sections", Variant::Array(sections.collect())),
        ("rows", Variant::PackedInt32Array(rows.collect())),
    ];
    if let Some(Notice::Lack(recipe)) = notice {
        // Длинную строку игра показывает, если та влезает в окно.
        let words = world.lack_words(recipe).map(Variant::String);
        assert_eq!(act.list("lack"), words, "{act:?}");
    } else {
        parts.push(("said", Variant::String(said)));
    }
    parts
}

/// Сундук строкой, как его печатает Godot.
fn boxed(building: &Building) -> Option<String> {
    let chest = building.chest.as_ref()?;
    let numbers: Vec<_> = cells(&chest.slots).iter().map(i64::to_string).collect();
    Some(format!("[{}, [{}]]", chest.locked, numbers.join(", ")))
}

/// `String.hash()` из Godot.
fn hash(text: &str) -> i64 {
    let step = |h: u32, c: char| h.wrapping_mul(33).wrapping_add(c.into());
    text.chars().fold(5381, step).into()
}

/// Название ответа для счёта.
fn kind(notice: Notice) -> String {
    let name = format!("{notice:?}");
    let end = name.find(|c: char| !c.is_alphanumeric());
    name[..end.unwrap_or(name.len())].into()
}
