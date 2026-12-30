//! Повтор вещей на земле из tools/drops_reference.gd: после каждого кадра сравниваются
//! все вещи и рюкзак.
use mur_glitch_core::{
    catalog::{Catalog, Item},
    cells::Cells,
    drops::{Drop, Drops, Event, Taker},
    hero::{Hero, Traits},
    inventory::{Inventory, Stack},
    math::Vec2,
    terrain::{Biome, HEIGHT, WIDTH},
};
use std::collections::BTreeMap;

const AREA: usize = WIDTH * HEIGHT;
/// Байт на вещь в снимке.
const ROW: usize = 40;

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

    fn u32(&mut self) -> u32 {
        u32::from_le_bytes(self.take())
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
}

/// `hash()` из GDScript для упакованных массивов — MurmurHash3 x86_32.
fn hash(data: &[u8]) -> u32 {
    if data.is_empty() {
        return 0;
    }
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
    h ^ (h >> 16)
}

/// Вещи тем же порядком байт, что пишет инструмент Godot.
fn rows(drops: &Drops) -> Vec<u8> {
    let row = |drop: &Drop| {
        let mut out = Vec::with_capacity(ROW);
        out.extend(u32::from(drop.stack.item.0).to_le_bytes());
        out.extend(drop.stack.count.to_le_bytes());
        for value in [drop.position, drop.velocity] {
            out.extend(value.x.to_le_bytes());
            out.extend(value.y.to_le_bytes());
        }
        out.extend(drop.age.to_le_bytes());
        let flags = [drop.grounded, drop.is_pulled(), drop.keeps, drop.thrown];
        let bits = flags
            .iter()
            .rev()
            .fold(0, |bits, &f| bits << 1 | u32::from(f));
        out.extend(bits.to_le_bytes());
        out.extend((drop.stack.dna as u32).to_le_bytes());
        out
    };
    drops.list.iter().flat_map(row).collect()
}

fn bag_bytes(bag: &Inventory) -> Vec<u8> {
    let slot = |s: &Stack| [u32::from(s.item.0), s.count, s.dna as u32].map(u32::to_le_bytes);
    bag.slots.iter().flat_map(slot).flatten().collect()
}

fn read_bag(input: &mut Input, bag: &mut Inventory) {
    for slot in &mut bag.slots {
        let [item, count, dna] = [input.u32(), input.u32(), input.u32()];
        *slot = Stack::with_dna(Item(item as u16), count, dna.into());
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл drops.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let (maps, ticks, snapshot) = (input.u32(), input.u32(), input.u32());
    let catalog = Catalog::new(Biome::Meadow);
    let mut done: BTreeMap<&str, u32> = BTreeMap::new();
    let mut failures = 0;
    for map in 0..maps {
        let mut cells = Cells::new(&catalog, input.bytes(AREA).into());
        let traits = Traits {
            magnet: input.f64(),
            ..Traits::default()
        };
        let mut bag = Inventory::new(input.u16().into());
        bag.set_open(input.u16().into());
        read_bag(&mut input, &mut bag);
        let mut hero = Hero::new(Vec2::default());
        let mut drops = Drops::new(0);
        let mut lost = None;
        for tick in 0..ticks {
            hero.position = input.vector();
            hero.facing = if input.u8() == 1 { 1 } else { -1 };
            if input.u8() == 1 {
                let (x, y) = (i32::from(input.u16()), i32::from(input.u16()));
                cells.set_tile(x, y, input.u8());
                *done.entry("клеток изменено").or_default() += 1;
            }
            let born = input.u8();
            for _ in 0..born {
                let (item, count) = (Item(input.u16()), input.u16());
                let stack = Stack::with_dna(item, count.into(), i64::from_le_bytes(input.take()));
                let (position, velocity) = (input.vector(), input.vector());
                let (age, delay, flags) = (input.f64(), input.f64(), input.u8());
                let slot = usize::from(input.u8());
                let thrown = flags >> 1 & 1 == 1;
                let mut drop = Drop::new(stack, position);
                (drop.velocity, drop.age, drop.delay) = (velocity, age, delay);
                (drop.keeps, drop.thrown) = (flags & 1 == 1, thrown);
                if thrown {
                    let taken = bag.slots[slot].take(stack.count);
                    assert_eq!(taken, stack, "из рюкзака");
                    drops.throw(0, &hero, stack);
                    // Номер вещи свой у каждого мира, его бросок ещё не знает.
                    let flight = |drop: &Drop| {
                        let place = (drop.position, drop.velocity, drop.keeps, drop.thrown);
                        (drop.stack, place, drop.age, drop.delay)
                    };
                    let thrown = drops.list.last().map(flight);
                    assert_eq!(thrown, Some(flight(&drop)), "бросок");
                    *done.entry("брошено").or_default() += 1;
                } else {
                    drops.restore(drop);
                }
            }
            let before = drops.list.len();
            let taker = Taker {
                uid: 0,
                hero: &hero,
                bag: &mut bag,
                traits: &traits,
            };
            drops.step(&catalog, &cells, &mut [taker], &[], 1. / 60.);
            let mut gone = 0;
            for event in &drops.events {
                let name = match event {
                    Event::Taken(..) => "подобрано",
                    Event::Full(..) => "рюкзак полон",
                    Event::Crumbled(_) => "рассыпалось",
                };
                gone += usize::from(!matches!(event, Event::Full(..)));
                *done.entry(name).or_default() += 1;
            }
            let merged = (before - drops.list.len()).saturating_sub(gone);
            *done.entry("сложилось в кучки").or_default() += merged as u32;
            let (count, things) = (usize::from(input.u16()), input.u32());
            let bag_print = input.u32();
            let actual = rows(&drops);
            let same = drops.list.len() == count && hash(&actual) == things;
            if (!same || hash(&bag_bytes(&bag)) != bag_print) && lost.is_none() {
                lost = Some(tick);
                failures += 1;
                eprintln!(
                    "Карта {map}, кадр {tick}: вещей в Godot {count}, в Rust {}, вещи {}, рюкзак {}",
                    drops.list.len(),
                    if same { "те же" } else { "другие" },
                    if hash(&bag_bytes(&bag)) == bag_print { "тот же" } else { "другой" },
                );
            }
            if tick % snapshot == snapshot - 1 {
                let size = input.u32() as usize;
                let expected = input.bytes(size);
                if lost.is_some_and(|first| first + snapshot > tick) {
                    show(expected, &actual);
                }
            }
        }
    }
    assert!(input.0.is_empty(), "В конце эталона остались данные");
    assert_eq!(failures, 0, "Карт с расхождениями из {maps}");
    println!(
        "Вещи на земле совпали с Godot. Карт {maps}, кадров {}, {done:?}",
        maps * ticks
    );
}

/// Первая вещь, с которой снимки разошлись.
fn show(expected: &[u8], actual: &[u8]) {
    let name = |row: Option<&[u8]>| match row {
        None => "нет".into(),
        Some(row) => {
            let word = |i: usize| u32::from_le_bytes(row[i..i + 4].try_into().unwrap());
            let real = |i: usize| f32::from_bits(word(i));
            let age = f64::from_le_bytes(row[24..32].try_into().unwrap());
            format!(
                "предмет {} ×{}, место ({}, {}), скорость ({}, {}), возраст {age}, признаки {:04b}, память {}",
                word(0), word(4), real(8), real(12), real(16), real(20), word(32), word(36)
            )
        }
    };
    let (mut godot, mut rust) = (expected.chunks(ROW), actual.chunks(ROW));
    for n in 0.. {
        let (a, b) = (godot.next(), rust.next());
        if a.is_none() && b.is_none() {
            break;
        }
        if a != b {
            eprintln!("  вещь {n}\n    Godot {}\n    Rust  {}", name(a), name(b));
            break;
        }
    }
}
