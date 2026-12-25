//! Повтор партий с рюкзаком из tools/inventory_reference.gd. После каждого действия
//! сравниваются ответ, все ячейки рюкзака и сундука, находки и размеры.
use mur_glitch_core::{
    catalog::{Catalog, Item},
    inventory::{stow, transfer, Inventory, Stack},
    terrain::Biome,
};
use std::collections::BTreeMap;

struct Game {
    world: Catalog,
    bag: Inventory,
    chest: Vec<Stack>,
}

impl Game {
    fn shift(&mut self, a: &[i64]) -> u32 {
        let [from, i, into, k, amount, swap] = a[..] else {
            panic!("Нужно шесть аргументов")
        };
        let (i, k, amount) = (i as usize, k as usize, amount as u32);
        let bag = &mut self.bag.slots[..];
        let chest = &mut self.chest[..];
        let pair = match (from, into) {
            (0, 0) => bag.get_disjoint_mut([i, k]).ok(),
            (1, 1) => chest.get_disjoint_mut([i, k]).ok(),
            (0, _) => bag.get_mut(i).zip(chest.get_mut(k)).map(<[_; 2]>::from),
            _ => chest.get_mut(i).zip(bag.get_mut(k)).map(<[_; 2]>::from),
        };
        pair.map_or(0, |[a, b]| transfer(&self.world, a, b, amount, swap == 1))
    }

    /// Выполняет действие и отвечает теми же словами, что и игра.
    fn play(&mut self, what: &str, a: &[i64]) -> String {
        let world = &self.world;
        let cell = |i: i64| i as usize;
        let item = |i: i64| Item(i as u16);
        match what {
            "add" => {
                let parcel = Stack::with_dna(item(a[0]), a[1] as u32, a[2]);
                self.bag.add(world, parcel).count
            }
            "remove" => self.bag.remove(item(a[0]), a[1] as u32).into(),
            "take" => match self.bag.slots.get_mut(cell(a[0])) {
                Some(slot) => slot.take(a[1] as u32).count,
                None => 0,
            },
            "swap" => {
                self.bag.swap(cell(a[0]), cell(a[1]));
                0
            }
            "move" => self.shift(a),
            "get" => match self.chest.get_mut(cell(a[0])) {
                Some(slot) => self.bag.take(world, std::slice::from_mut(slot)).count,
                None => 0,
            },
            "put" => {
                let moved = self.bag.put(world, cell(a[0]), &mut self.chest);
                moved.unwrap_or_default().count
            }
            "quick" => self.bag.quick_move(world, cell(a[0])).count,
            "get_all" => self.bag.take(world, &mut self.chest).count,
            "put_all" => self.bag.put_all(world, &mut self.chest).count,
            "crop" => {
                let picked = Stack {
                    crop: a[1] as u32,
                    ..Stack::new(item(a[0]), a[1] as u32)
                };
                stow(world, &mut self.chest, picked).count
            }
            "open" => {
                self.bag.set_open(cell(a[0]));
                self.bag.open() as u32
            }
            "craft" => {
                let recipe = world.recipes()[cell(a[0])];
                let enough = |&(item, n): &(Item, u16)| self.bag.count_of(item) >= n.into();
                if !recipe.inputs().iter().all(enough) {
                    return "missing".to_string();
                }
                self.bag.craft(world, &recipe).count
            }
            "hotbar" => {
                self.bag.selected = cell(a[0]);
                let spilled = self.bag.set_hotbar(world, cell(a[1]));
                let words = spilled
                    .iter()
                    .map(|s| format!("{}*{}*{}", s.item.0, s.count, s.dna));
                return words.collect::<Vec<_>>().join(" ");
            }
            _ => panic!("Незнакомое действие {what}"),
        }
        .to_string()
    }

    fn state(&self) -> String {
        let bag = &self.bag;
        let seen = (0..Item::COUNT as u16).filter(|&id| bag.seen.contains(Item(id)));
        format!(
            "{} {} {} {}\t{}\t{}\t{}",
            bag.hotbar(),
            bag.open(),
            bag.selected,
            u8::from(bag.is_full()),
            seen.map(|id| id.to_string()).collect::<Vec<_>>().join(","),
            cells(&bag.slots),
            cells(&self.chest)
        )
    }
}

fn cells(slots: &[Stack]) -> String {
    let filled = slots
        .iter()
        .enumerate()
        .filter(|(_, s)| **s != Stack::EMPTY);
    let words = filled.map(|(i, s)| format!("{i}:{}*{}*{}*{}", s.item.0, s.count, s.dna, s.crop));
    words.collect::<Vec<_>>().join(" ")
}

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл inventory.bin");
    let text = std::fs::read_to_string(path).unwrap();
    let mut rows: Vec<&str> = text.lines().collect();
    let end = rows.pop().unwrap_or_default();
    assert_eq!(end, format!("end\t{}", rows.len()), "Файл оборван");

    let mut game = None;
    let mut counts = BTreeMap::new();
    for (number, line) in rows.iter().enumerate() {
        let (what, rest) = line.split_once('\t').unwrap();
        let (asked, rest) = rest.split_once('\t').unwrap();
        let (reply, state) = rest.split_once('\t').unwrap();
        if what == "new" {
            game = Some(Game {
                world: Catalog::new(Biome::Meadow),
                bag: Inventory::new(asked.parse().unwrap()),
                chest: vec![Stack::EMPTY; reply.parse().unwrap()],
            });
            let open = state.split(' ').nth(1).unwrap().parse().unwrap();
            game.as_mut().unwrap().bag.set_open(open);
        } else {
            let numbers = asked.split(',').filter(|n| !n.is_empty());
            let numbers: Vec<i64> = numbers.map(|n| n.parse().unwrap()).collect();
            let answer = game.as_mut().unwrap().play(what, &numbers);
            assert_eq!(
                answer,
                reply,
                "Строка {}, ответ на {what} {asked}",
                number + 1
            );
        }
        let actual = game.as_ref().unwrap().state();
        assert_eq!(
            actual,
            state,
            "Строка {}, ячейки после {what} {asked}",
            number + 1
        );
        *counts.entry(what).or_insert(0) += 1;
    }
    assert_eq!(counts.len(), 15, "Проверены не все действия: {counts:?}");
    println!("Рюкзак и сундук совпали с Godot после каждого действия {counts:?}");
}
