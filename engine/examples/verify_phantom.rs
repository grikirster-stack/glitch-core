//! Повтор ночи из tools/phantom_reference.gd: те же миры и ввод, а тени, ниндзя и дикие черви
//! сверяются шаг за шагом.
#[path = "common/world.rs"]
mod look;
#[path = "common/sounds.rs"]
mod sounds;

use look::{
    beckon, compare, compare_save, floats, guest, happen, hero, meet, meet_ninjas, meet_wilds,
    numbers, player, relive, settle, sower, sweep_wrecks, things, tree,
};
use mur_glitch_core::{
    drops::Drop,
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    terrain::Biome,
    world::{Command, GameWorld, Input, Omen, Rocket},
    worldgen::Cell,
};
use std::collections::BTreeMap;
use std::time::{Duration, Instant};

const FRAMES: usize = 60;
/// Чисел на кадр: ввод и ответ каждого котика и броски случая.
const ASKED: usize = 5;
const TOLD: usize = 13;
const ROLLED: usize = 2;

fn main() {
    check("phantom", |_, _| Vec::new());
}

/// Что ещё сверить после кадра. Второе — счёт событий всех ночей.
pub type Extra = fn(&mut GameWorld, &mut BTreeMap<String, u32>) -> Vec<Variant>;

/// Повторить выгрузку `<system>_reference.gd`.
pub fn check(system: &str, extra: Extra) {
    let default = format!("{}/target/{system}.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(&path)
        .unwrap_or_else(|_| panic!("Выгрузки нет, сначала запустите tools/{system}_reference.gd"));
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let nights = dump.list("nights");
    let (mut failures, mut frames) = (0, 0);
    let (mut moves, mut dances, mut crawls) = (0, 0, 0);
    let (mut spent, mut slowest) = (Duration::ZERO, Duration::ZERO);
    let mut omens = BTreeMap::new();
    let mut heard = sounds::Heard::default();
    for (number, night) in nights.iter().enumerate() {
        let file = night.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(night)).expect("мир открывается");
        world.bell_only = true;
        world.sower = sower(night);
        for pal in night.list("pals") {
            world.join(guest(pal));
        }
        let cats = world.players();
        let title = format!("Ночь {number}, {}", world.land.biome.id());
        let before = failures;
        let [first, seconds @ ..] = night.list("seconds") else {
            panic!("ночь пуста");
        };
        world.roll_shadows(first.int("dice", 0));
        let mut calling = vec![false; cats];
        for (second, expected) in seconds.iter().enumerate() {
            if second % 5 == 2 {
                // Дальше живёт мир из снимка, и разницы никто не заметит.
                assert!(world.renew(&world.snapshot()), "снимок не читается");
            }
            world.said.clear();
            for order in expected.list("orders") {
                obey(&mut world, order.as_array().unwrap());
            }
            count_words(&world, &mut omens);
            let input = numbers(expected, "input");
            let answers = numbers(expected, "frames");
            let chances = ints(expected, "chances");
            let mut shades = floats(expected, "shades");
            let mut ninjas = numbers(expected, "ninjas");
            let mut wilds = numbers(expected, "wilds");
            let mut tosses = numbers(expected, "tosses").as_chunks().0.iter();
            let extras = expected.list("extras");
            for frame in 0..FRAMES {
                let rows = frame * cats..(frame + 1) * cats;
                let asked = rows.clone().zip(0..).map(|(row, who)| {
                    world.pass_turn(who);
                    read_input(&mut world, &input[row * ASKED..][..ASKED])
                });
                let asked: Vec<Input> = asked.collect();
                let start = Instant::now();
                world.play_turn(&asked);
                let time = start.elapsed();
                for (row, was) in rows.clone().zip(&mut calling) {
                    let calls = input[row * ASKED] as u32 >> 12 & 1 == 1;
                    if calls && !std::mem::replace(was, calls) {
                        world.pass_turn(row - rows.start);
                        world.fulfil(Command::RollCall);
                    }
                    *was = calls;
                }
                world.share_turn();
                spent += time;
                slowest = slowest.max(time);
                frames += 1;
                moves += world.phantoms.len();
                dances += world.ninjas.len();
                crawls += world.wilds.len();
                for omen in &world.omens {
                    *omens.entry(name(omen)).or_insert(0) += 1;
                }
                count_words(&world, &mut omens);
                sweep_wrecks(&mut world);
                // Звёздочку, которая воткнулась в стену, случай не подбрасывает.
                let is_fresh = |drop: &&mut Drop| drop.age == 0.0 && drop.pin.is_none();
                let fresh = world.drops.list.iter_mut().filter(is_fresh);
                fresh.for_each(|drop| settle(drop, tosses.next()));
                let more = extra(&mut world, &mut omens);
                let when = format!("{title}, кадр {}", second * FRAMES + frame);
                let told: Vec<f64> = look(&mut world).concat();
                let godot = &answers[rows.start * TOLD..rows.end * TOLD];
                let same = same(&when, "мир", godot, &told)
                    & same(
                        &when,
                        "случай",
                        &chances[frame * ROLLED..][..ROLLED],
                        &rolls(&world),
                    )
                    & meet(&when, &world, &mut shades)
                    & meet_ninjas(&when, &world, &mut ninjas)
                    & meet_wilds(&when, &mut world, &mut wilds)
                    & same(&when, "ещё", extras[frame].as_array().unwrap(), &more);
                // Чужие звуки в игре приходят по сети, здесь её нет.
                let noise = (cats == 1).then(|| heard.listen(&world.ear, expected, frame));
                let noise = noise.flatten();
                failures += usize::from(!same || noise.is_some());
                if let Some(noise) = noise {
                    eprintln!("{when}, {noise}");
                }
                if failures > before + 2 {
                    break;
                }
            }
            let when = format!("{title}, секунда {}", second + 1);
            if failures == before {
                failures += compare(&when, expected, state(&mut world));
            }
            if failures > before {
                break; // Дальше миры живут каждый по-своему.
            }
        }
        if failures == before {
            // В краю, куда только что прилетели, ядро пишет лишь то, что само умеет.
            let whole = world.rest.get("world").is_some();
            failures += compare_save(&title, tree(night, "lived"), &world, whole);
        }
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Godot и Rust прожили одинаково {} ночей: кадров {frames}, ходов теней {moves}, ниндзя \
         {dances}, диких червей {crawls}. {omens:?}",
        nights.len()
    );
    println!(
        "Звуков {}: {:?}. Вентиляции гудели {} кадров",
        heard.total(),
        heard.counts(),
        heard.hums()
    );
    println!(
        "Кадр с тенями — в среднем {:.0?}, самый долгий {slowest:.0?}",
        spent / frames as u32
    );
}

fn ints<'a>(case: &'a Variant, key: &str) -> &'a [i64] {
    match case.get(key) {
        Some(Variant::PackedInt64Array(numbers)) => numbers,
        other => panic!("{key} — не числа, а {other:?}"),
    }
}

/// Кража и возврат рыбок видны только в словах.
fn count_words(world: &GameWorld, omens: &mut BTreeMap<String, u32>) {
    for words in &world.said {
        let words = words.split(' ').take(3).collect::<Vec<_>>().join(" ");
        *omens.entry(words).or_insert(0) += 1;
    }
}

/// Что инструмент сделал с миром в начале секунды, `_order` в нём.
fn obey(world: &mut GameWorld, order: &[Variant]) {
    let Some(name) = order.first().and_then(Variant::as_str) else {
        return;
    };
    let int = |i: usize| order[i].as_int().unwrap();
    let float = |i: usize| order[i].as_float().unwrap();
    match name {
        "call" => beckon(world, order),
        "scare" => {
            let Variant::Vector2([x, y]) = order[1] else {
                panic!("место сирены {:?}", order[1]);
            };
            world.scare(Vec2 { x, y }, float(2), float(3));
        }
        "tile" => world.set_tile(int(1) as i32, int(2) as i32, int(3) as u8),
        "mark" => {
            let Variant::Vector2i([x, y]) = order[1] else {
                panic!("сундук {:?}", order[1]);
            };
            world.open_bag(Some(Cell { x, y }));
            world.mark_base();
            world.close_bag();
        }
        "squad" => world.send_squad(int(1)),
        "flock" => world.send_flock(int(1)),
        "wild" => _ = world.send_wild(world.seated(), Some(int(1))),
        "raid" => {
            let Variant::Vector2i([x, y]) = order[1] else {
                panic!("ящик червя {:?}", order[1]);
            };
            world.raid_box(Cell { x, y }, float(2));
        }
        "wound" => {
            let worm = &mut world.wilds[int(1) as usize];
            (worm.hp, worm.hearts) = (float(2), int(3) as u8);
        }
        "chest" | "break" => happen(world, &Variant::Array(order.to_vec())),
        "feather" => world.hero.bird = float(1),
        "clock" => world.clock.time = float(1),
        "pal" => {
            world.pass_turn(1);
            obey(world, order[1].as_array().unwrap());
            world.share_turn();
        }
        "arcs" => world.rainbow.arcs = int(1) as u8,
        "fuel" => rocket(world).fuel = float(1),
        "load" => {
            let to = Biome::ALL
                .into_iter()
                .find(|to| order[1].as_str() == Some(to.id()));
            let to = to.expect("край известен");
            world.set_course(to);
            rocket(world).hold = Some(to.into());
        }
        "shield" => rocket(world).hp = float(1),
        "rocket" => {
            let Variant::Vector2i([x, y]) = order[1] else {
                panic!("новое место котолёта {:?}", order[1]);
            };
            rocket(world).cell = Cell { x, y };
        }
        "move" => {
            let Variant::Vector2([x, y]) = order[1] else {
                panic!("новое место котика {:?}", order[1]);
            };
            world.hero.teleport(Vec2 { x, y });
        }
        "fill" => {
            let Variant::PackedInt32Array(cells) = &order[2] else {
                panic!("клетки {:?}", order[2]);
            };
            for &[x, y] in cells.as_chunks().0 {
                world.set_tile(x, y, int(1) as u8);
            }
        }
        name => panic!("что такое {name}"),
    }
}

fn rocket(world: &mut GameWorld) -> &mut Rocket {
    world.voyage.rocket.as_mut().expect("котолёт на месте")
}

fn read_input(world: &mut GameWorld, saved: &[f64]) -> Input {
    let &[bits, x, y, selected, hp] = saved else {
        unreachable!()
    };
    (world.hero.hp, world.bag.selected) = (hp, selected as usize);
    let on = |bit: u8| bits as u32 >> bit & 1 == 1;
    Input {
        keys: Keys {
            left: on(0),
            right: on(1),
            up: on(2),
            down: on(3),
            jump: on(4),
            sprint: on(5),
        },
        hands: Hands {
            at: Vec2::new(x, y),
            dig: on(6),
            place: on(8),
        },
        take: on(11),
        pulse: on(7),
        touch: on(9),
        rocket: on(10),
        ..Input::default()
    }
}

fn same<T: PartialEq + core::fmt::Debug>(when: &str, what: &str, godot: &[T], rust: &[T]) -> bool {
    let same = godot == rust;
    if !same {
        eprintln!("{when}, {what}\n  Godot {godot:?}\n  Rust  {rust:?}");
    }
    same
}

/// Дать ход каждому котику и собрать, что вышло.
fn each<T>(world: &mut GameWorld, look: impl Fn(&GameWorld) -> T) -> Vec<T> {
    let looks = (0..world.players()).map(|who| {
        world.pass_turn(who);
        look(world)
    });
    let looks = looks.collect();
    world.share_turn();
    looks
}

/// Кадр в числах, как в инструменте. Сказанное друзьям он слышит вперемешку.
fn look(world: &mut GameWorld) -> Vec<[f64; TOLD]> {
    let news = each(world, news)
        .into_iter()
        .fold(0, |all, bits| all | bits);
    each(world, |world| numbers_of(world, news))
}

fn numbers_of(world: &GameWorld, news: u8) -> [f64; TOLD] {
    let hero = &world.hero;
    let game = world.rest.get("game").unwrap();
    [
        hero.position.x(),
        hero.position.y(),
        hero.velocity.x(),
        hero.velocity.y(),
        hero.hp,
        hero.noise,
        hero.claws,
        hero.pulse,
        world.drops.list.len() as f64,
        world.buildings.len() as f64,
        game.int("stats_kills", 0) as f64,
        world.grates.len() as f64,
        news.into(),
    ]
}

/// Что игра сказала бы о ниндзя: бит из списка `NEWS` в инструменте.
fn news(world: &GameWorld) -> u8 {
    let omens = world.omens.iter().map(|omen| match omen {
        Omen::Ambush => 1,
        Omen::Cracked { tell: Some(_), .. } => 2,
        Omen::Stuck { teach: Some(_), .. } => 16,
        _ => 0,
    });
    // Остальное ядро говорит уже словами.
    let said = world.said.iter().map(|words| {
        if words.contains("появились корзина и тележка") {
            4
        } else if words.contains("Ниндзя: «Мяу, спасибо!") {
            8
        } else {
            0
        }
    });
    omens.chain(said).fold(0, |all, bit| all | bit)
}

fn rolls(world: &GameWorld) -> [i64; ROLLED] {
    [world.shadow_rolls(), world.night.rng_state()]
}

fn state(world: &mut GameWorld) -> Vec<(&'static str, Variant)> {
    let cats = each(world, hero).join("\n");
    let mut parts = relive(world);
    parts.retain(|(part, _)| matches!(*part, "tiles" | "buildings"));
    parts.push(("loot", things(world)));
    parts.push(("hero", Variant::String(cats)));
    parts
}

/// Название события без подробностей.
fn name(omen: &Omen) -> String {
    let text = format!("{omen:?}");
    text.split(' ').next().unwrap().into()
}
