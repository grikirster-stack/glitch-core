//! Повтор лазанья настоящего героя из tools/climb_reference.gd: лианы, карнизы и крыши десяти
//! миров, в том числе на санках и лыжах. Каждый кадр сравниваются положение, скорость, здоровье,
//! за что держатся лапы и что слышно.
#[path = "common/sounds.rs"]
mod sounds;

use mur_glitch_core::{
    catalog::Item,
    hero::{Hero, Keys, Nap, Traits},
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{Ear, GameWorld, Player},
};

/// Снаряжение по номерам из записи.
const GEAR: [Option<Item>; 4] = [
    None,
    Some(Item::SLED),
    Some(Item::SKIS),
    Some(Item::SNOWBOARD),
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

    fn u16(&mut self) -> usize {
        u16::from_le_bytes(self.take()).into()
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

    /// `store_pascal_string`.
    fn text(&mut self) -> String {
        let length = u32::from_le_bytes(self.take()) as usize;
        let (head, tail) = self.0.split_at(length);
        self.0 = tail;
        String::from_utf8(head.to_vec()).unwrap()
    }
}

/// Всё, что видно о герое после кадра.
#[derive(Debug, PartialEq)]
struct Look {
    position: Vec2,
    velocity: Vec2,
    hp: f64,
    on_ground: bool,
    climbing: bool,
    to_right: bool,
    on_liana: bool,
    on_ledge: bool,
    on_slope: bool,
    on_snow: bool,
    rides: bool,
}

impl Look {
    fn read(input: &mut Input) -> Self {
        let (position, velocity) = (input.vector(), input.vector());
        let flags = input.u8();
        let flag = |i: u8| flags >> i & 1 == 1;
        Self {
            position,
            velocity,
            hp: input.f64(),
            on_ground: flag(0),
            climbing: flag(1),
            to_right: flag(2),
            on_liana: flag(3),
            on_ledge: flag(4),
            on_slope: flag(5),
            on_snow: flag(6),
            rides: flag(7),
        }
    }

    fn of(hero: &Hero) -> Self {
        Self {
            position: hero.position,
            velocity: hero.velocity,
            hp: hero.hp,
            on_ground: hero.on_ground,
            climbing: hero.climbing,
            to_right: hero.facing > 0,
            on_liana: hero.on_liana,
            on_ledge: hero.ledge.is_some(),
            on_slope: hero.ledge.is_some_and(|ledge| ledge.slope.is_some()),
            on_snow: hero.ledge.is_some_and(|ledge| ledge.is_snowy),
            rides: hero.gear.is_some(),
        }
    }
}

fn world(input: &mut Input) -> GameWorld {
    let name = input.text();
    let biome = Biome::ALL.into_iter().find(|biome| biome.id() == name);
    let seed = i64::from_le_bytes(input.take());
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(seed, biome.expect("незнакомый край"), player);
    world.bell_only = true;
    for _ in 0..input.u16() {
        let tree = world.land.lianas[input.u16()].anchor;
        world.plants[tree.expect("у лианы есть дерево")].alive = false;
    }
    for _ in 0..input.u16() {
        let (x, y) = (input.u16() as i32, input.u16() as i16);
        world.set_tile(x, y.into(), input.u8());
    }
    world
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл climb.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let [worlds, starts, ticks] = std::array::from_fn(|_| input.u16());
    let (mut lost, mut frames) = (0, 0);
    let mut held = [0; 6];
    let mut heard = sounds::Heard::default();
    for _ in 0..worlds {
        let world = world(&mut input);
        for start in 0..starts {
            let traits = Traits {
                auto_step: input.u8() == 1,
                gear: GEAR[usize::from(input.u8())],
                ..Traits::default()
            };
            let mut hero = Hero::new(input.vector());
            let mut ear = Ear::default();
            let mut is_lost = false;
            for tick in 0..ticks {
                let bits = input.u8();
                let key = |i: u8| bits >> i & 1 == 1;
                let keys = Keys {
                    left: key(0),
                    right: key(1),
                    up: key(2),
                    down: key(3),
                    jump: key(4),
                    sprint: key(5),
                };
                hero.hp = input.f64();
                match (key(6), hero.nap) {
                    (true, None) => hero.sleep(Nap::Floor),
                    (false, Some(_)) => hero.nap = None,
                    _ => (),
                }
                let before = hero;
                let expected = Look::read(&mut input);
                let numbers: Vec<_> = (0..input.u8()).map(|_| input.f64()).collect();
                hero.step(&world.space(), &world, &traits, keys, 1. / 60.);
                ear.cues.clear();
                ear.follow(&hero, keys.sprint);
                let noise = heard.compare(&ear.cues, numbers.as_chunks().0);
                let actual = Look::of(&hero);
                frames += 1;
                let marks = [
                    actual.on_liana,
                    actual.on_ledge,
                    actual.on_slope,
                    hero.has_dropped(),
                    actual.on_ledge && hero.nap.is_some(),
                    actual.rides && actual.on_slope,
                ];
                for (count, is_held) in held.iter_mut().zip(marks) {
                    *count += u32::from(is_held);
                }
                if (actual != expected || noise.is_some()) && !is_lost {
                    is_lost = true;
                    lost += 1;
                    if lost <= 6 {
                        let place = (world.land.biome.id(), world.land.seed);
                        eprintln!(
                            "{place:?}, выход {start}, кадр {tick}, {keys:?}\n  было {:?}\n  Godot {expected:?}\n  Rust  {actual:?}\n  {}",
                            Look::of(&before),
                            noise.unwrap_or_default()
                        );
                    }
                }
            }
        }
    }
    assert!(input.0.is_empty(), "в конце эталона остались данные");
    let [liana, ledge, slope, drops, asleep, slid] = held;
    println!("Кадров {frames}: на лиане {liana}, на уступах {ledge}, из них на скатах {slope}, ехал по ним {slid}, спал {asleep}");
    println!("Спрыгивал с уступов {drops} раз");
    println!("Звуков {}: {:?}", heard.total(), heard.counts());
    println!("Разошлись выходов: {lost} из {}", worlds * starts);
    assert_eq!(lost, 0);
}
