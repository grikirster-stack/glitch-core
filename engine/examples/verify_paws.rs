//! Повтор работы настоящих лап из tools/paws_reference.gd. После каждого кадра сравниваются
//! герой, копка, выпавшие вещи, отказы, рюкзак и все слои мира.
use mur_glitch_core::{
    catalog::{Catalog, Item, Place},
    cells::Cells,
    hero::{Ground, Hero, Keys, Traits},
    inventory::{Inventory, Stack},
    math::Vec2,
    paws::{Cell, Event, Hands, Land, Paws, Refusal},
    terrain::{Biome, HEIGHT, WIDTH},
};
use std::collections::{BTreeMap, BTreeSet};
use std::time::{Duration, Instant};

const AREA: usize = WIDTH * HEIGHT;
const LAYERS: [&str; 4] = ["клетки", "вода", "лава", "обшивка"];

struct Input<'a>(&'a [u8]);

impl<'a> Input<'a> {
    fn bytes(&mut self, count: usize) -> &'a [u8] {
        let (head, tail) = self.0.split_at(count);
        self.0 = tail;
        head
    }

    fn take<const N: usize>(&mut self) -> [u8; N] {
        self.bytes(N).try_into().unwrap()
    }

    fn u8(&mut self) -> u8 {
        self.take::<1>()[0]
    }

    fn u16(&mut self) -> u16 {
        u16::from_le_bytes(self.take())
    }

    fn i32(&mut self) -> i32 {
        i32::from_le_bytes(self.take())
    }

    fn f64(&mut self) -> f64 {
        f64::from_le_bytes(self.take())
    }

    fn vector(&mut self) -> Vec2 {
        Vec2 {
            x: f32::from_le_bytes(self.take()),
            y: f32::from_le_bytes(self.take()),
        }
    }

    fn cell(&mut self) -> Cell {
        (self.i32(), self.i32())
    }

    fn cells(&mut self) -> BTreeSet<i32> {
        (0..self.i32()).map(|_| self.i32()).collect()
    }
}

/// Мир, в котором кроме клеток есть только постройки.
struct Built<'a> {
    machines: &'a BTreeSet<i32>,
    workshop: bool,
}

impl Ground for Built<'_> {
    fn is_workshop(&self) -> bool {
        self.workshop
    }

    fn is_occupied(&self, x: i32, y: i32) -> bool {
        self.machines.contains(&index(x, y))
    }
}

/// `hash()` из GDScript для упакованных массивов — MurmurHash3 x86_32.
fn hash(data: &[u8]) -> i32 {
    let mix = |k: u32| {
        k.wrapping_mul(0xcc9e_2d51)
            .rotate_left(15)
            .wrapping_mul(0x1b87_3593)
    };
    let mut h: u32 = 0x07f0_7c65;
    let (words, tail) = data.as_chunks::<4>();
    assert!(tail.is_empty());
    for &word in words {
        h ^= mix(u32::from_le_bytes(word));
        h = h.rotate_left(13).wrapping_mul(5).wrapping_add(0xe654_6b64);
    }
    h ^= data.len() as u32;
    h = (h ^ (h >> 16)).wrapping_mul(0x85eb_ca6b);
    h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    (h ^ (h >> 16)) as i32
}

/// Всё, что видно после кадра. Отпечатки — рюкзак и четыре слоя мира.
#[derive(Debug, PartialEq)]
struct Look {
    hero: Vec2,
    hp: f64,
    target: Cell,
    progress: f64,
    blocked: bool,
    aim: Option<Cell>,
    denied: Option<(Cell, f64)>,
    refusals: Vec<u8>,
    drops: Vec<(u16, u16, Vec2)>,
    bag: i32,
    layers: [i32; 4],
}

fn read_look(input: &mut Input) -> Look {
    Look {
        hero: input.vector(),
        hp: input.f64(),
        target: input.cell(),
        progress: input.f64(),
        blocked: input.u8() == 1,
        aim: {
            let cell = input.cell();
            (cell.0 >= 0).then_some(cell)
        },
        denied: {
            let cell = input.cell();
            let time = input.f64();
            (cell.0 >= 0 && time > 0.).then_some((cell, time))
        },
        refusals: (0..input.u8()).map(|_| input.u8()).collect(),
        drops: (0..input.u8())
            .map(|_| (input.u16(), input.u16(), input.vector()))
            .collect(),
        bag: input.i32(),
        layers: [(); 4].map(|()| input.i32()),
    }
}

fn index(x: i32, y: i32) -> i32 {
    y * WIDTH as i32 + x
}

fn bag_hash(bag: &Inventory) -> i32 {
    let bytes = |stack: &Stack| {
        let [a, b] = [u32::from(stack.item.0), stack.count].map(u32::to_le_bytes);
        [a, b].concat()
    };
    hash(&bag.slots.iter().flat_map(bytes).collect::<Vec<u8>>())
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл paws.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let (maps, ticks) = (input.i32(), input.i32());
    let mut done: BTreeMap<String, u32> = BTreeMap::new();
    let (mut mined, mut ore, mut placed) = (0, 0, 0);
    let (mut workshops, mut broken, mut blocks, mut walls) = (0, 0, 0, 0);
    let mut marked = 0;
    let mut failures = 0;
    let mut spent = Duration::ZERO;
    for map in 0..maps {
        let catalog = Catalog::new(Biome::ALL[usize::from(input.u8())]);
        let workshop = input.u8() == 1;
        workshops += i32::from(workshop);
        let mut cells = Cells::new(&catalog, input.bytes(AREA).into());
        let mut sheath = input.bytes(AREA).to_vec();
        let (machines, vents) = (input.cells(), input.cells());
        let areas: Vec<[i32; 4]> = (0..input.i32())
            .map(|_| [(); 4].map(|()| input.i32()))
            .collect();
        let ground = Built {
            machines: &machines,
            workshop,
        };
        let built = |x: i32, y: i32| ground.is_occupied(x, y);
        let vent = |x: i32, y: i32| vents.contains(&index(x, y));
        let guarded = |x: i32, y: i32| {
            let mut areas = areas.iter();
            areas.any(|&[left, top, right, bottom]| {
                (left..right).contains(&x) && (top..bottom).contains(&y)
            })
        };
        let traits = Traits {
            dig: input.f64(),
            food: input.f64(),
            exhausted: input.u8() == 1,
            ..Traits::default()
        };
        let mut hero = Hero::new(input.vector());
        hero.safe = workshop;
        let mut bag = Inventory::new(input.u16().into());
        bag.set_open(input.u16().into());
        for slot in &mut bag.slots {
            *slot = Stack::new(Item(input.u16()), input.u16().into());
        }
        let mut paws = Paws::default();
        let mut lost = false;
        for tick in 0..ticks {
            let (bits, buttons) = (input.u8(), input.u8());
            let key = |i: u8| bits >> i & 1 == 1;
            let keys = Keys {
                left: key(0),
                right: key(1),
                up: key(2),
                down: key(3),
                jump: key(4),
                sprint: key(5),
            };
            bag.selected = input.u8().into();
            let hands = Hands {
                at: input.vector(),
                dig: buttons & 1 == 1,
                place: buttons >> 1 & 1 == 1,
            };
            hero.hp = input.f64();
            let mut land = Land {
                workshop,
                free: workshop,
                catalog: &catalog,
                cells: &mut cells,
                sheath: &mut sheath,
                built: &built,
                turns: &|_, _| false,
                guarded: &guarded,
                yard: &|_, _| false,
                vent: &vent,
                soiled: &|_, _| false,
                pond: &|_, _, _| false,
            };
            let dt = 1. / 60.;
            let start = Instant::now();
            hero.step(&land.space(), &ground, &traits, keys, dt);
            paws.step(&mut land, &mut hero, &mut bag, &traits, hands, dt);
            spent += start.elapsed();
            let mut refusals: Vec<u8> = Vec::new();
            let mut drops = Vec::new();
            let mut blocked = false;
            for &event in &paws.events {
                let name = match event {
                    Event::Struck { .. } => "удар".into(),
                    Event::Broken { .. } if workshop => {
                        broken += 1;
                        "разобрано в мастерской".into()
                    }
                    Event::Broken { tile, .. } => {
                        mined += 1;
                        let ores = [Item::COAL, Item::COPPER_ORE, Item::IRON_ORE, Item::CRYSTAL];
                        ore += i32::from(ores.contains(&catalog.drop(tile)));
                        "выкопано".into()
                    }
                    Event::Dropped { stack, at } => {
                        drops.push((stack.item.0, stack.count as u16, at));
                        let log = stack.item == Item::LOG;
                        if log { "бревно" } else { "выпало" }.into()
                    }
                    Event::Used { item, .. } => match catalog.item(item).place {
                        Place::Tile(_) => {
                            placed += 1;
                            blocks += i32::from(workshop);
                            "блок".into()
                        }
                        Place::Sheath(_) => {
                            placed += 1;
                            walls += i32::from(workshop);
                            "обшивка".into()
                        }
                        Place::None => "еда".into(),
                        place => format!("{place:?}"),
                    },
                    Event::Stripped { .. } => "обшивка снята".into(),
                    Event::Foreign { .. }
                    | Event::Turned { .. }
                    | Event::Clicked { .. }
                    | Event::Rinsed { .. } => panic!("Лапы не применяют {event:?}"),
                    Event::Refused { why, .. } => {
                        if why == Refusal::Blocked {
                            blocked = true;
                        } else {
                            refusals.push(why as u8);
                        }
                        format!("отказ {why:?}")
                    }
                };
                *done.entry(name).or_insert(0) += 1;
            }
            cells.step();
            let expected = read_look(&mut input);
            marked += i32::from(expected.denied.is_some());
            let actual = Look {
                hero: hero.position,
                hp: hero.hp,
                target: paws.target.unwrap_or((-1, -1)),
                progress: paws.progress,
                blocked,
                aim: paws.aim,
                denied: paws.denied(),
                refusals,
                drops,
                bag: bag_hash(&bag),
                layers: [cells.tiles(), cells.water(), cells.lava(), &sheath].map(hash),
            };
            if actual != expected && !lost {
                lost = true;
                failures += 1;
                eprintln!(
                    "Карта {map}, кадр {tick}, {hands:?}, в лапе {:?}\n  Godot {expected:?}\n  Rust  {actual:?}\n  события {:?}",
                    bag.selected_stack(),
                    paws.events
                );
            }
        }
        let totals = (input.i32(), input.i32(), input.i32());
        if !lost {
            assert_eq!(
                (mined, ore, placed),
                totals,
                "счёт добычи и стройки, карта {map}"
            );
        }
        (mined, ore, placed) = totals;
        for (name, layer) in
            LAYERS
                .iter()
                .zip([cells.tiles(), cells.water(), cells.lava(), &sheath])
        {
            let expected = input.bytes(AREA);
            if let Some(i) = (0..AREA).find(|&i| layer[i] != expected[i]) {
                if !lost {
                    failures += 1;
                    lost = true;
                }
                eprintln!(
                    "Карта {map}, {name}, клетка ({}, {}): Godot {}, Rust {}",
                    i % WIDTH,
                    i / WIDTH,
                    expected[i],
                    layer[i]
                );
            }
        }
    }
    let godot = Duration::from_micros(u64::from_le_bytes(input.take()));
    assert!(input.0.is_empty(), "В конце эталона остались данные");
    assert_eq!(failures, 0, "Карт с расхождениями из {maps}");
    let frames = maps * ticks;
    assert!(marked > 0, "В эталоне ни разу не появился крест отказа");
    assert!(workshops > 0 && maps - workshops >= 24, "Нужны оба режима");
    assert!(
        broken > 0 && blocks > 0 && walls > 0,
        "В мастерской не проверены копка и стройка"
    );
    println!(
        "Мастерских {workshops}, разобрано {broken}, поставлено блоков {blocks}, обшивки {walls}"
    );
    println!(
        "Лапы работают шаг в шаг с Godot. Карт {maps}, кадров {frames}, с крестом {marked}, {done:?}"
    );
    let each = |time: Duration| time.as_secs_f64() * 1e6 / f64::from(frames);
    println!(
        "Кадр героя с лапами — GDScript {:.0} мкс, Rust {:.2} мкс",
        each(godot),
        each(spent)
    );
}
