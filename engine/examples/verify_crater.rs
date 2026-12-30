//! Сверка атомных взрывов со свежей выгрузкой tools/crater_reference.gd: воронка до клетки, вода, сваленные
//! растения, коровки в прыжке, рыба и бросок котика. После каждого взрыва мир живёт ещё полсекунды.
#[path = "common/world.rs"]
mod look;

use look::{
    compare, compare_save, critters, describe, graves, numbers, player, settle, tree, waters,
};
use mur_glitch_core::{
    art::{Atlas, Style, VARIANTS},
    body::center,
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    view::View,
    world::{GameWorld, Scenery},
    worldgen::Cell,
};
use std::time::{Duration, Instant};

const AFTER: usize = 30;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/crater.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file =
        std::fs::read(&path).expect("Выгрузки нет, сначала запустите tools/crater_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let worlds = dump.list("worlds");
    let (mut failures, mut blasts) = (0, 0);
    let (mut spent, mut longest) = (Duration::ZERO, Duration::ZERO);
    let mut sum = [0_i64; 19];
    let atlas = Atlas::new(&[Style::default(); 8]);
    let (mut shores, mut rocks, mut eruptions) = (0, 0, 0);
    for (number, case) in worlds.iter().enumerate() {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("файл читается");
        let mut world = GameWorld::open(save, player(case)).expect("мир открывается");
        world.bell_only = true;
        let mut wrong = 0;
        for (i, blast) in case.list("blasts").iter().enumerate() {
            let &Variant::Vector2i([x, y]) = blast.get("cell").unwrap() else {
                panic!("нет клетки взрыва");
            };
            let &Variant::Vector2([hero_x, hero_y]) = blast.get("hero").unwrap() else {
                panic!("нет места героя");
            };
            let radius = blast.int("radius", 0) as i32;
            let biome = world.land.biome.id();
            let title = format!("Мир {number}, {biome}, взрыв {i} в {x} {y}, волна {radius}");
            world.hero.position = Vec2 {
                x: hero_x,
                y: hero_y,
            };
            world.hero.velocity = Vec2::default();
            let start = Instant::now();
            let at = Cell { x, y };
            let tally = world.detonate(at, radius, 0).numbers();
            let took = start.elapsed();
            (spent, longest) = (spent + took, longest.max(took));
            blasts += 1;
            // В шаге мира гору будит он сам, а здесь взрыв прошёл между шагами.
            let slept = world.eruption.key == 0;
            world.volcano_blast(at, radius, true);
            eruptions += i32::from(slept && world.eruption.key != 0);
            let Some(Variant::PackedInt32Array(godot)) = blast.get("tally") else {
                panic!("нет чисел взрыва");
            };
            if godot[..] != tally {
                wrong += 1;
                eprintln!("{title}, числа\n  Godot {godot:?}\n  Rust  {tally:?}");
            }
            for (sum, one) in sum.iter_mut().zip(tally) {
                *sum += i64::from(one);
            }
            let toss = [world.hero.velocity.x(), world.hero.velocity.y()];
            if numbers(blast, "toss") != toss {
                wrong += 1;
                eprintln!("{title}, бросок {:?} и {toss:?}", numbers(blast, "toss"));
            }
            wrong += compare(&title, blast, ground(&world));
            let mut view = View::new(world.land.biome, &world.land.surface, &world.cells);
            if let Some(city) = &world.land.city {
                view.pave(city.span);
            }
            let scenery = world.scenery.as_ref().expect("взрыв снят для экрана");
            wrong += compare_scenery(&title, blast, scenery, &atlas, &view);
            (shores, rocks) = (shores + scenery.shores.len(), rocks + scenery.flung.len());
            if wrong > 0 {
                break;
            }
            let mut tosses = numbers(blast, "tosses").as_chunks().0.iter();
            for _ in 0..AFTER {
                let lying = world.drops.list.len();
                world.step();
                let fresh = world.drops.list.iter_mut().skip(lying);
                let fresh = fresh.filter(|drop| drop.delay > 0.3);
                fresh.for_each(|drop| settle(drop, tosses.next()));
            }
            wrong += tosses.count();
            let when = format!("{title}, потом");
            wrong += compare(&when, blast.get("after").unwrap(), ground(&world));
            if wrong > 0 {
                break;
            }
        }
        if wrong == 0 {
            let title = format!("Мир {number}, прожит");
            wrong += compare_save(&title, tree(case, "lived"), &world, true);
        }
        failures += wrong;
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Воронки сошлись: миров {}, взрывов {blasts}, в среднем {:.1?}, самый долгий {longest:.1?}",
        worlds.len(),
        spent / blasts
    );
    println!("Числа взрывов вместе: {sum:?}, точек кромки {shores}, летящих блоков {rocks}");
    println!("Разбуженных вулканов {eruptions}");
}

/// То же, что `_scenery` в инструменте. Картинки блоков сверяем по местам в атласе.
fn compare_scenery(
    title: &str,
    blast: &Variant,
    ours: &Scenery,
    atlas: &Atlas,
    view: &View,
) -> usize {
    let place = |Cell { x, y }: Cell| {
        let at = center((x, y));
        [at.x(), at.y()]
    };
    let flag = |flag: bool| f64::from(u8::from(flag));
    let shores = ours.shores.iter().flat_map(|shore| {
        let marks = [flag(shore.is_wet), flag(shore.is_changed)];
        [
            shore.at.x(),
            shore.at.y(),
            shore.arrives,
            marks[0],
            marks[1],
            shore.seed,
        ]
    });
    let profile = ours.profile.iter().flat_map(|shore| {
        let at = shore.map(|shore| shore.at);
        at.map_or([-1., -1.], |at| [at.x(), at.y()])
    });
    let ways = ours.flung.iter().flat_map(|rock| {
        let ([from_x, from_y], [to_x, to_y]) = (place(rock.from), place(rock.to));
        [from_x, from_y, to_x, to_y, rock.arrives, rock.seed]
    });
    let (theirs, _) = numbers(blast, "rocks").as_chunks::<7>();
    let looks = theirs.iter().zip(&ours.flung).filter(|([.., look], rock)| {
        let (x, y) = (rock.from.x as usize, rock.from.y as usize);
        let slot = *look as usize;
        let theirs = atlas.slot((slot / VARIANTS) as u8, slot % VARIANTS);
        theirs != view.block(atlas, rock.tile.0, rock.sides, x, y)
    });
    let wrong = [
        (
            "кромка",
            shores.eq(numbers(blast, "shores").iter().copied()),
        ),
        (
            "кромка по столбцам",
            profile.eq(numbers(blast, "profile").iter().copied()),
        ),
        (
            "пути блоков",
            ways.eq(theirs.iter().flat_map(|rock| rock[..6].to_vec())),
        ),
        ("картинки блоков", looks.count() == 0),
        ("небо", blast.flag("open", false) == ours.is_open),
    ];
    let wrong = wrong.iter().filter(|(_, is_same)| !is_same);
    wrong
        .inspect(|(part, _)| eprintln!("{title}, сцена: {part}"))
        .count()
}

/// То же, что `_ground` в инструменте.
fn ground(world: &GameWorld) -> Vec<(&'static str, Variant)> {
    let mut parts = describe(world);
    parts.retain(|(part, _)| {
        matches!(
            *part,
            "tiles" | "fluid" | "lava" | "explored" | "walls" | "buildings" | "plants" | "loot"
        )
    });
    let volcano = &world.eruption;
    let volcano = [
        f64::from(volcano.key),
        volcano.age,
        f64::from(volcano.phase as u8),
    ];
    parts.extend([
        ("volcano", Variant::PackedFloat64Array(volcano.to_vec())),
        ("graves", graves(world)),
        ("waters", waters(world)),
        ("critters", critters(world)),
    ]);
    parts
}
