//! Сверка улицы и двора со свежей выгрузкой tools/street_reference.gd: таблички, указатель,
//! колокольчик, мачты, скелет мурозавра, фонтан, канатка, стойки курорта, обломок в небе и конверт
//! над терминалом. И что где стоит в готовых мирах.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Rect},
    catalog::{Catalog, Item},
    letters,
    machines::{Album, Plate},
    math::Vec2,
    skills::Skills,
    street::{self, Board, CabinLook, Fountain, Skeleton, Street, Thing, Wreck},
    terrain::Biome,
    world::{station, FountainReply, GameWorld, Player, Present},
    worldgen::{Cell, World},
};

/// Что показывает фонтан, по номерам из выгрузки: ничего, а дальше как в `VillageFountain.Ev`.
const FOUNTAIN: [Option<FountainReply>; 5] = [
    None,
    Some(FountainReply::Drank),
    Some(FountainReply::Splashed),
    Some(FountainReply::Granted(Present::Fish(2))),
    Some(FountainReply::Granted(Present::Fish(5))),
];

fn main() {
    let mut recording = Recording::open();
    let mut commands = 0;
    let mut check = |recording: &mut Recording, what: &str, draw: &dyn Fn(&mut Canvas)| {
        let mut canvas = Canvas::default();
        draw(&mut canvas);
        commands += recording.check(&canvas, what);
    };
    check(&mut recording, "табличка", &street::sign);
    for _ in 0..5 {
        let ways: Vec<_> = (0..recording.u8()).map(|_| recording.u8() != 0).collect();
        let board = |to_right| Board {
            to_right,
            ..Board::default()
        };
        let boards: Vec<_> = ways.iter().copied().map(board).collect();
        let name = format!("указатель {ways:?}");
        check(&mut recording, &name, &|canvas| {
            street::signpost(canvas, &boards);
        });
    }
    check(&mut recording, "колокольчик", &street::bell);
    for _ in 0..40 {
        let (height, is_lift) = (recording.f64(), recording.u8() != 0);
        let mast = if is_lift { street::lift } else { street::mast };
        let name = format!("мачта {height}, лифт {is_lift}");
        check(&mut recording, &name, &|canvas| mast(canvas, height));
    }
    for _ in 0..60 {
        let time = recording.f64();
        check(
            &mut recording,
            &format!("конверт, {time} с"),
            &|canvas| {
                letters::envelope(canvas, time);
            },
        );
    }
    let bones = Skeleton::new();
    check(&mut recording, "скелет", &|canvas| {
        bones.draw_body(canvas)
    });
    check(&mut recording, "рёбра", &|canvas| {
        bones.draw_ribs(canvas)
    });
    for _ in 0..200 {
        let (time, flowers) = (recording.f64(), recording.u8().into());
        let reply = FOUNTAIN[usize::from(recording.u8())];
        let mut fountain = Fountain::new();
        fountain.flowers = flowers;
        if let Some(reply) = reply {
            fountain.play(reply, time);
        }
        for _ in 0..recording.u8() {
            fountain.step(recording.f64());
        }
        let time = recording.f64();
        let name = format!("фонтан, {time} с, цветов {flowers}, {reply:?}");
        check(&mut recording, &name, &|canvas| {
            fountain.draw(canvas, time);
        });
        check(&mut recording, &format!("{name}, ночь"), &|canvas| {
            fountain.draw_lit(canvas, time, true);
        });
    }
    let atlas = Atlas::new(&[Style::default(); 8]);
    let album = Album::new(&atlas, &Catalog::new(Biome::Meadow));
    for _ in 0..40 {
        let [x, y, to_x, to_y] = std::array::from_fn(|_| recording.i32());
        let look = CabinLook {
            is_automatic: recording.u8() != 0,
            is_moving: recording.u8() != 0,
            load: recording.u8().into(),
        };
        let share = recording.f64();
        let (from, to) = (Cell { x, y }, Cell { x: to_x, y: to_y });
        // Игра тянет трос от опоры, которая выше и левее.
        let ends = if (y, x) < (to_y, to_x) {
            (from, to)
        } else {
            (to, from)
        };
        let name = format!("канатка {from:?} — {to:?}, {look:?}");
        let floor = station(from).lerp(station(to), share).rounded();
        check(&mut recording, &name, &|canvas| {
            street::rope(canvas, ends.0, ends.1);
            canvas.move_to(floor);
            street::cabin(canvas, look);
        });
        check(
            &mut recording,
            &format!("{name}, спереди"),
            &|canvas| {
                canvas.move_to(floor);
                street::cabin_front(canvas);
                if let Some(plate) = Plate::cargo(Item::COAL, look.load) {
                    plate.draw(canvas, album.icon(plate.item), 0.);
                }
            },
        );
    }
    commands += ski_posts(&mut recording);
    let mut things = 0;
    for _ in 0..recording.u8() {
        let land = land(&mut recording);
        things += places(&mut recording, &land, &atlas);
        commands += wreck(&mut recording, &land);
    }
    recording.finish();
    println!("Улица Godot и Rust совпала: команд {commands}, вещей в мирах {things}");
}

/// Стойки пропадают и возвращаются, пока под курортом копают и строят.
fn ski_posts(recording: &mut Recording) -> usize {
    let seed = i64::from_le_bytes(recording.bytes());
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(seed, Biome::Snow, player);
    world.bell_only = true;
    let resort = world.land.resort.expect("в Снежном краю есть курорт");
    let everywhere = Rect::new(0., 0., 1e5, 1e5);
    let edits = 0..recording.u8();
    edits
        .map(|i| {
            let [x, y, tile] = std::array::from_fn(|_| recording.i32());
            world.set_tile(x, y, tile as u8);
            let tile = |x: i32, y: i32| world.cells.tile(x, y);
            let solid = |x: i32, y: i32| world.cells.solid(tile(x, y));
            let mut canvas = Canvas::default();
            street::ski_posts(&mut canvas, &resort, everywhere, tile, solid);
            recording.check(&canvas, format!("стойки, правка {i}"))
        })
        .sum()
}

fn land(recording: &mut Recording) -> World {
    let name = recording.text();
    let biome = Biome::ALL.into_iter().find(|biome| biome.id() == name);
    let seed = i64::from_le_bytes(recording.bytes());
    World::generate(seed, biome.expect("незнакомый край"))
}

/// Дома, фонари и мачты сверяем в том порядке, в каком их поставили: крыша заходит на фонарь.
/// Остальное не пересекается, порядок у него любой.
fn places(recording: &mut Recording, land: &World, atlas: &Atlas) -> usize {
    let street = Street::new(land, atlas);
    let (mut row, mut other) = (Vec::new(), Vec::new());
    for &(thing, at) in &street.things {
        let words = match thing {
            Thing::Bones => "скелет".to_owned(),
            Thing::Ribs => "рёбра".to_owned(),
            Thing::House(_) => "дом".to_owned(),
            Thing::Lamp(side) => format!("фонарь {side}"),
            Thing::Lid => "крышка".to_owned(),
            Thing::Mast(height) => format!("мачта {height}"),
            Thing::Lift(height) => format!("лифт {height}"),
            Thing::Sign(number) => {
                let sign = &street.signs[number];
                format!("табличка {} | {}", sign.title, sign.notice)
            }
            Thing::Fountain => "фонтан".to_owned(),
            Thing::Signpost => {
                let lines: Vec<_> = street.boards.iter().map(|b| b.text.as_str()).collect();
                format!("указатель {}", lines.join(", "))
            }
            Thing::Bell => "колокольчик".to_owned(),
        };
        let list = if thing.layer() == 1 && thing != Thing::Lid {
            &mut row
        } else {
            &mut other
        };
        list.push(format!("{} {} слой {}: {words}", at.x, at.y, thing.layer()));
    }
    if let Some(cache) = &land.sky_cache {
        let wreck = Wreck::new(cache);
        let (x, y) = (wreck.area.x, wreck.area.y);
        other.push(format!("{x} {y} слой 4: обломок {}", wreck.title));
    }
    other.sort();
    let ours: Vec<_> = row.into_iter().chain(other).collect();
    let game = recording.text();
    let game: Vec<_> = game.lines().collect();
    let place = format!("{}, сид {}", land.biome.id(), land.seed);
    for i in 0..game.len().max(ours.len()) {
        let (game, ours) = (game.get(i), ours.get(i).map(String::as_str));
        assert_eq!(game.copied(), ours, "{place}: Godot слева, Rust справа");
    }
    game.len()
}

/// Котик ходит вокруг обломка, силуэт то светлеет, то темнеет.
fn wreck(recording: &mut Recording, land: &World) -> usize {
    let cache = land.sky_cache.as_ref().expect("в небе есть тайник");
    let mut wreck = Wreck::new(cache);
    (0..40)
        .map(|i| {
            let [x, y, step] = std::array::from_fn(|_| recording.f64());
            wreck.step(Vec2::new(x, y), step);
            let mut canvas = Canvas::default();
            wreck.draw(&mut canvas);
            recording.check(&canvas, format!("обломок, шаг {i}"))
        })
        .sum()
}
