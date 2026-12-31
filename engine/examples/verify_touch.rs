//! Куда попадёт палец и куда смотрит стик: ответы TouchControls и GamePad из
//! tools/touch_reference.gd и прицел ядра. Миры те же, котик стоит там же, вокруг него те же клетки,
//! постройки и враги.
use mur_glitch_core::{
    catalog::{Item, Machine},
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    skills::Skills,
    terrain::Biome,
    world::{Aim, GameWorld, Goal, Ninja, Phantom, Player},
    worldgen::Cell,
};

const BUILDINGS: [Machine; 7] = [
    Machine::Lever,
    Machine::Mirror,
    Machine::Chest,
    Machine::SignalLamp,
    Machine::Prism,
    Machine::Burner,
    Machine::Sensor,
];

struct Input<'a>(&'a [u8]);

impl Input<'_> {
    fn take<const N: usize>(&mut self) -> [u8; N] {
        let (head, tail) = self.0.split_at(N);
        self.0 = tail;
        head.try_into().unwrap()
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

    fn vector(&mut self) -> Vec2 {
        Vec2 {
            x: f32::from_le_bytes(self.take()),
            y: f32::from_le_bytes(self.take()),
        }
    }

    fn cell(&mut self) -> Cell {
        Cell {
            x: self.i32(),
            y: self.i32(),
        }
    }

    /// `store_pascal_string`.
    fn text(&mut self) -> String {
        let length = self.i32() as usize;
        let (head, tail) = self.0.split_at(length);
        self.0 = tail;
        String::from_utf8(head.to_vec()).unwrap()
    }

    /// Что нашёл палец в игре.
    fn aim(&mut self) -> Option<Aim> {
        let goal = self.u8();
        if goal == 3 {
            return None;
        }
        let (cell, at) = (self.cell(), self.vector());
        let goal = match goal {
            0 => Goal::Cell,
            1 => Goal::Foe,
            _ => Goal::Plant(self.u16().into()),
        };
        Some(Aim { cell, at, goal })
    }
}

fn world(biome: Biome, seed: i64) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(seed, biome, player);
    // Здесь клетка фундамента рядом с пальцем — тоже цель, как в Godot. В самой игре лапа её обходит.
    world.bell_only = true;
    world
}

/// Тень и отряд заколдованных ниндзя, которых можно поставить куда угодно.
fn foes() -> (Phantom, Vec<Ninja>) {
    let mut night = world(Biome::Meadow, 31337);
    let Cell { x, y } = night.land.camp;
    night.beckon(Cell { x: x + 6, y }, Shadow::Burrower);
    (night.clock.day, night.clock.time) = (2, 0.7);
    for _ in 0..180 {
        night.step();
    }
    night.ninjas.clear();
    night.send_squad(7);
    assert!(night.ninjas.len() > 1, "в отряде хватит на обоих");
    (night.phantoms.remove(0), night.ninjas)
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл touch.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let [worlds, spots, taps, tilts] = [(); 4].map(|()| input.u16());
    let (shade, mut squad) = foes();
    let mut found = [0; 4];
    let (mut sights, mut helped, mut lost) = (0, 0, 0);
    for _ in 0..worlds {
        let name = input.text();
        let biome = Biome::ALL.into_iter().find(|biome| biome.id() == name);
        let seed = i64::from_le_bytes(input.take());
        let mut world = world(biome.expect("незнакомый край"), seed);
        for spot in 0..spots {
            world.hero.position = input.vector();
            for _ in 0..input.u8() {
                let Cell { x, y } = input.cell();
                world.set_tile(x, y, input.u8());
            }
            for _ in 0..input.u8() {
                let kind = BUILDINGS[usize::from(input.u8())];
                world.build(kind, input.cell()).expect("место свободно");
            }
            world.phantoms.clear();
            for _ in 0..input.u8() {
                let mut shade = shade.clone();
                shade.position = input.vector();
                world.phantoms.push(shade);
            }
            squad.append(&mut world.ninjas);
            for _ in 0..input.u8() {
                let mut ninja = squad.pop().expect("ниндзя хватит");
                ninja.position = input.vector();
                world.ninjas.push(ninja);
            }
            for tap in 0..taps {
                let held = Item(input.u16());
                let selected = world.bag.selected;
                world.bag.slots[selected] = Stack::new(held, u32::from(held != Item::NONE));
                let at = input.vector();
                let loose = input.u8() == 1;
                let asked = [input.aim(), input.aim()];
                let aims = [world.aim_to_dig(at, loose), world.aim_to_place(at)];
                for (way, (asked, aim)) in ["копать", "ставить"].iter().zip(asked.iter().zip(&aims))
                {
                    let kind = match asked.map(|aim| aim.goal) {
                        Some(Goal::Cell) => 0,
                        Some(Goal::Foe) => 1,
                        Some(Goal::Plant(_)) => 2,
                        None => 3,
                    };
                    found[kind] += 1;
                    if asked == aim {
                        continue;
                    }
                    lost += 1;
                    if lost <= 10 {
                        let hero = world.hero.position;
                        eprintln!(
                            "{name} {seed}, место {spot}, касание {tap}: {way}, в лапе {held:?}, \
                             котик {hero:?}, палец {at:?}, loose {loose}\n  Godot {asked:?}\n  Rust  {aim:?}"
                        );
                    }
                }
            }
            for tilt in 0..tilts {
                let (look, strikes) = (input.vector(), input.u8() == 1);
                world.hero.facing = if input.u8() == 1 { 1 } else { -1 };
                let (asked, at) = (input.vector(), world.aim_with_stick(look, strikes));
                sights += 1;
                helped += u32::from(at != world.aim_with_stick(look, false));
                if asked != at {
                    lost += 1;
                    if lost <= 10 {
                        eprintln!(
                            "{name} {seed}, место {spot}, стик {tilt}: {look:?}, бьёт {strikes}\n  \
                             Godot {asked:?}\n  Rust  {at:?}"
                        );
                    }
                }
            }
        }
        squad.append(&mut world.ninjas);
    }
    assert!(input.0.is_empty(), "в конце эталона остались данные");
    let [cells, foes, plants, missed] = found;
    println!("Палец попал: клеток {cells}, врагов {foes}, растений {plants}, мимо {missed}");
    println!("Стик наклонили {sights} раз, тень взяли в прицел {helped}");
    println!(
        "Разошлось: {lost} из {}",
        found.iter().sum::<u32>() + sights
    );
    assert_eq!(lost, 0);
}
