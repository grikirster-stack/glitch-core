//! Повтор прогулок настоящего героя из tools/hero_reference.gd. Каждый кадр
//! сравниваются положение, скорость, здоровье, воздух, опора под лапами, езда и звуки.
#[path = "common/sounds.rs"]
mod sounds;

use mur_glitch_core::{
    body::{Moved, Ray, Space, Walker},
    catalog::{Catalog, Item},
    hero::{Hero, Keys, Traits, SIZE},
    math::Vec2,
    terrain::{Biome, HEIGHT, WIDTH},
    world::Ear,
};
use sounds::Heard;
use std::collections::BTreeSet;
use std::io::{self, Read};

/// Снаряжение по номерам из записи.
const GEAR: [Option<Item>; 4] = [
    None,
    Some(Item::SLED),
    Some(Item::SKIS),
    Some(Item::SNOWBOARD),
];

struct Input<'a>(&'a [u8]);

impl Input<'_> {
    fn take<const N: usize>(&mut self) -> io::Result<[u8; N]> {
        let mut bytes = [0; N];
        self.0.read_exact(&mut bytes)?;
        Ok(bytes)
    }

    fn byte(&mut self) -> io::Result<u8> {
        self.take().map(|[byte]| byte)
    }

    fn vector(&mut self) -> io::Result<Vec2> {
        let x = f32::from_le_bytes(self.take()?);
        let y = f32::from_le_bytes(self.take()?);
        Ok(Vec2 { x, y })
    }

    fn moved(&mut self) -> io::Result<String> {
        let position = self.vector()?;
        let flags = self.byte()?;
        Ok(look(Moved {
            position,
            hit_x: flags & 1 == 1,
            hit_y: flags >> 1 & 1 == 1,
            on_ground: flags >> 2 & 1 == 1,
        }))
    }

    fn double(&mut self) -> io::Result<f64> {
        self.take().map(f64::from_le_bytes)
    }
}

/// Всё, что видно о герое после кадра.
#[derive(Debug, PartialEq)]
struct Look {
    position: Vec2,
    velocity: Vec2,
    on_ground: bool,
    climbing: bool,
    right: bool,
    hp: f64,
    air: f64,
    launched: bool,
    eased: bool,
    gear: Option<Item>,
    trick: f64,
}

/// Ходы, лучи и свободные места из случайных точек, в том числе внутри горок.
fn questions(input: &mut Input, catalog: &Catalog) -> io::Result<[u32; 4]> {
    let maps = u32::from_le_bytes(input.take()?);
    let count = u32::from_le_bytes(input.take()?);
    let mut wrong = [0; 4];
    for _ in 0..maps {
        let mut tiles = vec![0; WIDTH * HEIGHT];
        input.0.read_exact(&mut tiles)?;
        let space = Space {
            catalog,
            tiles: &tiles,
        };
        let mut machines = BTreeSet::new();
        for _ in 0..u32::from_le_bytes(input.take()?) {
            machines.insert(i32::from_le_bytes(input.take()?));
        }
        let occupied = |x: i32, y: i32| machines.contains(&(y * WIDTH as i32 + x));
        for n in 0..count {
            let kind = usize::from(input.byte()?);
            let from = input.vector()?;
            let (expected, actual) = match kind {
                0 => {
                    let (motion, size) = (input.vector()?, input.vector()?);
                    let who = [Walker::Thing, Walker::Phantom][usize::from(input.byte()?)];
                    let moved = space.move_body(who, from, motion, size);
                    (input.moved()?, look(moved))
                }
                1 => {
                    let (motion, grounded) = (input.vector()?, input.byte()? == 1);
                    let moved = space.move_hero(from, motion, SIZE, grounded);
                    (input.moved()?, look(moved))
                }
                2 => {
                    let (from, to, flags) = (input.vector()?, input.vector()?, input.byte()?);
                    let ray = [Ray::Sight, Ray::Dig][usize::from(flags >> 1)];
                    let blocks = |x: i32, y: i32| flags & 1 == 1 && occupied(x, y);
                    let hit = space.first_on_ray(ray, from, to, blocks);
                    let x = i32::from_le_bytes(input.take()?);
                    let y = i32::from_le_bytes(input.take()?);
                    (
                        format!("{:?}", (x, y)),
                        format!("{:?}", hit.unwrap_or((-1, -1))),
                    )
                }
                _ => {
                    let spot = space.free_spot(from, SIZE, 6, occupied).unwrap_or(from);
                    (format!("{:?}", input.vector()?), format!("{spot:?}"))
                }
            };
            if expected != actual {
                wrong[kind] += 1;
                if wrong[kind] <= 3 {
                    eprintln!(
                        "Вопрос {n} вида {kind} из {from:?}\n  Godot {expected}\n  Rust  {actual}"
                    );
                }
            }
        }
    }
    Ok(wrong)
}

fn look(moved: Moved) -> String {
    let flags = [moved.hit_x, moved.hit_y, moved.on_ground];
    format!("{:?} {flags:?}", moved.position)
}

fn main() -> io::Result<()> {
    let path = std::env::args_os().nth(1).expect("Укажите файл hero.bin");
    let bytes = std::fs::read(path)?;
    let mut input = Input(&bytes);
    let walks = u32::from_le_bytes(input.take()?);
    let ticks = u32::from_le_bytes(input.take()?);
    let catalog = Catalog::new(Biome::Meadow);
    let mut failures = 0;
    let mut climbed = 0;
    let mut hurt = 0;
    let [mut slid, mut launched, mut eased] = [0; 3];
    let mut heard = Heard::default();
    for walk in 0..walks {
        let mut tiles = vec![0; WIDTH * HEIGHT];
        input.0.read_exact(&mut tiles)?;
        let space = Space {
            catalog: &catalog,
            tiles: &tiles,
        };
        let mut traits = Traits {
            auto_step: input.byte()? == 1,
            ..Traits::default()
        };
        let mut hero = Hero::new(input.vector()?);
        let mut ear = Ear::default();
        let mut lost = None;
        for tick in 0..ticks {
            let bits = input.byte()?;
            let key = |i: u8| bits >> i & 1 == 1;
            let keys = Keys {
                left: key(0),
                right: key(1),
                up: key(2),
                down: key(3),
                jump: key(4),
                sprint: key(5),
            };
            traits.gear = GEAR[usize::from(input.byte()?)];
            hero.hp = input.double()?;
            let before = hero;
            let (position, velocity, flags) = (input.vector()?, input.vector()?, input.byte()?);
            let expected = Look {
                position,
                velocity,
                on_ground: flags & 1 == 1,
                climbing: flags >> 1 & 1 == 1,
                right: flags >> 2 & 1 == 1,
                launched: flags >> 3 & 1 == 1,
                eased: flags >> 4 & 1 == 1,
                hp: input.double()?,
                air: input.double()?,
                gear: GEAR[usize::from(input.byte()?)],
                trick: input.double()?,
            };
            hero.step(&space, &(), &traits, keys, 1. / 60.);
            let actual = Look {
                position: hero.position,
                velocity: hero.velocity,
                on_ground: hero.on_ground,
                climbing: hero.climbing,
                right: hero.facing > 0,
                hp: hero.hp,
                air: hero.air,
                launched: hero.feats.launched,
                eased: hero.feats.eased.is_some(),
                gear: hero.gear,
                trick: hero.trick().unwrap_or(0.),
            };
            climbed += u32::from(actual.climbing);
            hurt += u32::from(actual.hp < before.hp);
            slid += u32::from(actual.gear.is_some());
            launched += u32::from(actual.launched);
            eased += u32::from(actual.eased);
            let mut numbers = [0.0; 5 * 8];
            let count = usize::from(input.byte()?);
            for number in &mut numbers[..count] {
                *number = input.double()?;
            }
            ear.cues.clear();
            ear.follow(&hero, keys.sprint);
            let noise = heard.compare(&ear.cues, numbers[..count].as_chunks().0);
            if (actual != expected || noise.is_some()) && lost.is_none() {
                lost = Some(tick);
                failures += 1;
                eprintln!("Прогулка {walk}, кадр {tick}, {keys:?}\n  было  {before:?}\n  Godot {expected:?}\n  Rust  {actual:?}\n  {}", noise.unwrap_or_default());
            }
        }
    }
    let wrong = questions(&mut input, &catalog)?;
    assert!(input.0.is_empty(), "В конце эталона остались данные");
    assert_eq!(
        wrong, [0; 4],
        "Расхождений в ходах вещей, героя, лучах и свободных местах"
    );
    assert_eq!(failures, 0, "Прогулок с расхождениями из {walks}");
    println!(
        "Герой прошёл {walks} прогулок шаг в шаг с Godot. Кадров {}, на стене {climbed}, ушибов {hurt}, ехал {slid}, взлетел с трамплина {launched}, мягко сел {eased}, звуков {} {:?}",
        walks * ticks,
        heard.total(),
        heard.counts()
    );
    Ok(())
}
