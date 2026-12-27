//! Сверка комнат домика со свежей выгрузкой tools/interior_reference.gd: карта с этажами, лесенкой и
//! кладовкой, вещи и окна по местам, картинка стен и мебели до байта и всё, что на ней шевелится.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    catalog::{Catalog, Item},
    interior::Home,
    machines::Album,
    math::Vec2,
    pixels::Image,
    room::{Fixture, Room, Shop, Spot, Thing},
    terrain::Biome,
    world::{Clock, Errand},
    worldgen::house::House,
};
use std::rc::Rc;

fn main() {
    let mut recording = Recording::open();
    let atlas = Atlas::new(&[Style::default(); 8]);
    let album = Album::new(&atlas, &Catalog::new(Biome::Meadow));
    let count = recording.u16();
    let (mut wrong, mut commands, mut things) = (0, 0, 0);
    for number in 0..count {
        let [biome, style, hall, budget] = recording.bytes();
        let seed = i64::from_le_bytes(recording.bytes());
        let biome = Biome::ALL[usize::from(biome)];
        let house = House::draft(style, hall != 0, seed, budget.into(), biome);
        let name = format!("дом {number}: {:?}, {}, сид {seed}", house.kind, biome.id());
        let room = Room::house(&house, biome, Vec2::default());
        same_plan(&name, &mut recording, &room);
        things += room.things.len();

        let world = i64::from_le_bytes(recording.bytes());
        let is_done = recording.u8() != 0;
        let clock = Clock {
            day: recording.u8().into(),
            time: recording.f64(),
            ..Clock::default()
        };
        let mut errand = Errand::of(world, clock.day);
        errand.is_done = is_done;
        let mut home = Home::new(&house, biome, &room);
        home.time = recording.f64();
        for _ in 0..recording.u8() {
            home.touch(&room.things[usize::from(recording.u8())], true);
            for _ in 0..recording.u8() {
                home.step();
            }
            // Что при этом говорит игра, сверяет verify_rooms.
            recording.text();
        }
        let mut canvas = Canvas::default();
        home.draw(&mut canvas, &clock, Some(errand), &album);
        pin_badges(&mut canvas, &album);
        wrong += usize::from(!same_picture(&name, &recording.images, &mut canvas));
        commands += recording.check(&canvas, name);
    }
    recording.finish();
    assert_eq!(wrong, 0, "картинок с расхождением");
    println!(
        "Комнаты Godot и Rust совпали: домов {count}, вещей {things}, команд рисунка {commands}"
    );
}

/// Значков построек в эталоне нет: вместо каждого значка там картинка с номером предмета.
fn pin_badges(canvas: &mut Canvas, album: &Album) {
    for draw in &mut canvas.list {
        let Draw::Picture { image, .. } = draw else {
            continue;
        };
        let icon = |id: &u16| Rc::ptr_eq(album.icon(Item(*id)), image);
        if let Some(id) = (0..Item::COUNT as u16).find(icon) {
            let [low, high] = id.to_le_bytes();
            let mut badge = Image::new(16, 16);
            badge.pixels.fill([low, high, 7, 255]);
            *image = badge.into();
        }
    }
}

fn same_plan(name: &str, recording: &mut Recording, room: &Room) {
    let [columns, rows] = recording.bytes().map(i32::from);
    assert_eq!((columns, rows), (room.columns, room.rows), "{name}: размер");
    let spots = [Spot::Air, Spot::Wall, Spot::Ladder, Spot::Hatch, Spot::Void];
    for row in 1 - rows..=0 {
        for column in 0..columns {
            let godot = spots[usize::from(recording.u8())];
            let rust = room.spot(column, row);
            assert_eq!(godot, rust, "{name}: столбец {column}, ряд {row}");
        }
    }
    let [door, ladder, store_from, store_to, host, storeys] =
        recording.bytes().map(|byte: u8| i32::from(byte as i8));
    let store = room.store.unwrap_or((-1, -1));
    assert_eq!(
        (door, ladder, (store_from, store_to), host, storeys),
        (
            room.door,
            room.ladder.unwrap_or(-1),
            store,
            room.host,
            room.spans.len() as i32
        ),
        "{name}: дверь, лесенка, кладовка, хозяин и этажи"
    );
    for (floor, &span) in room.spans.iter().enumerate() {
        let [from, to] = recording.bytes().map(|byte: u8| i32::from(byte as i8));
        assert_eq!((from, to), span, "{name}: этаж {floor}");
    }
    assert_eq!(recording.f32(), room.corner.x, "{name}: место карты");
    let count = usize::from(recording.u8());
    let godot: Vec<Thing> = (0..count)
        .map(|_| {
            let kind = fixture(&recording.text());
            let [column, width, floor] = recording.bytes().map(i32::from);
            Thing {
                kind,
                column,
                width,
                floor,
            }
        })
        .collect();
    assert_eq!(godot, room.things, "{name}: вещи");
    let count = usize::from(recording.u8());
    assert_eq!(count, room.windows.len(), "{name}: окон");
    for (i, window) in room.windows.iter().enumerate() {
        let godot: [f32; 4] = std::array::from_fn(|_| recording.f32());
        let rust = [window.x, window.y, window.w, window.h];
        assert_eq!(godot, rust, "{name}: окно {i}");
    }
}

/// Как вещь называется в игре.
fn fixture(name: &str) -> Fixture {
    match name {
        "bed" => Fixture::Bed,
        "bowl" => Fixture::Bowl,
        "secret" => Fixture::Secret,
        "shelf" => Fixture::Shelf,
        "chair" => Fixture::Chair,
        "yarn" => Fixture::Yarn,
        "anvil" => Fixture::Anvil,
        "forge" => Fixture::Forge,
        "chest" => Fixture::Chest,
        "easel" => Fixture::Easel,
        "pots" => Fixture::Pots,
        "console" => Fixture::Console,
        "map" => Fixture::Chart,
        "backpack" => Fixture::Backpack,
        "telescope" => Fixture::Telescope,
        "globe" => Fixture::Globe,
        "oven" => Fixture::Oven,
        "stove" => Fixture::Stove,
        "picks" => Fixture::Picks,
        "fan" => Fixture::Fan,
        "lava_lamp" => Fixture::LavaLamp,
        "glowcaps" => Fixture::Glowcaps,
        "clock" => Fixture::Clock,
        "picture" => Fixture::Picture,
        "counter_fish" => Fixture::Counter(Shop::Fish),
        "counter_green" => Fixture::Counter(Shop::Green),
        "counter_toys" => Fixture::Counter(Shop::Toys),
        "counter_pie" => Fixture::Counter(Shop::Pie),
        "counter_snow" => Fixture::Counter(Shop::Snow),
        "counter_home" => Fixture::Counter(Shop::Home),
        "crates" => Fixture::Crates,
        "aquarium" => Fixture::Aquarium,
        "barrel" => Fixture::Barrel,
        "teller" => Fixture::Teller,
        "safe" => Fixture::Safe,
        "coins" => Fixture::Coins,
        "toy_shelf" => Fixture::ToyShelf,
        "flour" => Fixture::Flour,
        "desk" => Fixture::Desk,
        "board" => Fixture::Board,
        "flagpole" => Fixture::Flagpole,
        "gears" => Fixture::Gears,
        other => panic!("незнакомая вещь: {other}"),
    }
}

/// Сверяет стены и мебель точка за точкой. Разошлись — показывает, где, и кладёт на холст чужую
/// картинку, чтобы проверить остальное.
fn same_picture(name: &str, images: &[Rc<Image>], canvas: &mut Canvas) -> bool {
    let Some(Draw::Picture { image, .. }) = canvas.list.first_mut() else {
        panic!("{name}: первым рисуются не стены")
    };
    if images.contains(image) {
        return true;
    }
    let size = |image: &Image| (image.width, image.height);
    let apart = |godot: &Rc<Image>| {
        let pairs = godot.pixels.iter().zip(&image.pixels);
        pairs.filter(|(godot, rust)| godot != rust).count()
    };
    let same_size = images.iter().filter(|godot| size(godot) == size(image));
    let Some(godot) = same_size.min_by_key(|godot| apart(godot)) else {
        panic!("{name}: в игре нет картинки такого размера")
    };
    let wrong: Vec<_> = (0..godot.pixels.len())
        .filter(|&i| godot.pixels[i] != image.pixels[i])
        .map(|i| (i as i32 % godot.width, i as i32 / godot.width, i))
        .collect();
    let (x, y, i) = wrong[0];
    let left = wrong.iter().map(|&(x, ..)| x).min().unwrap();
    let right = wrong.iter().map(|&(x, ..)| x).max().unwrap();
    println!(
        "{name}: точек {} в столбцах {left}..{right}, рядах {y}..{}; ({x}, {y}) — Godot {:?}, Rust {:?}",
        wrong.len(),
        wrong[wrong.len() - 1].1,
        godot.pixels[i],
        image.pixels[i]
    );
    *image = godot.clone();
    false
}
