//! Дачи друзей глазами игрока: пунктир, друг у будущей двери, облачко, карточка и готовый домик.
use super::*;
use mur_glitch_core::{
    afar::{Name, Temper, ROUND},
    body::TILE,
    cradle::homes::{self as plans, Home},
};

/// Новый мир, где всё названо, а на Большом дереве у котика столько колокольчиков.
pub(in crate::scene) fn with_friends(player: Player, count: usize) -> GameWorld {
    let mut world = landed(player);
    for (isle, second) in [(2, SCALE[1]), (3, SCALE[2])] {
        lay(&mut world, isle, &[SCALE[0], second]);
        (0..400).for_each(|_| world.play(Input::default()));
    }
    for seat in 0..7 {
        let stack = mur_glitch_core::inventory::Stack::new(toy(seat), 1);
        world.bag.add(&world.catalog, stack);
    }
    let mut data = world.save();
    let numbers = (0..count as i64).map(|i| Variant::Int(47 * i + 5));
    let mut afar = Variant::Nil;
    afar.set("friends", numbers.collect::<Variant>());
    data.get_mut("game").unwrap().set("afar", afar);
    GameWorld::open(LegacySave { data }, player).unwrap()
}

/// Подождать, пока не слетит следующий друг.
pub(in crate::scene) fn await_friend(world: &mut GameWorld) -> Home {
    let known = world.cradle.as_ref().unwrap().homes().len();
    for _ in 0..3600 {
        world.play(Input::default());
        if let Some(home) = world.cradle.as_ref().unwrap().homes().get(known) {
            return home.clone();
        }
    }
    panic!("никто не прилетел");
}

/// Встать на траву у дачи, на столько клеток от двери.
pub(in crate::scene) fn stand_by(world: &mut GameWorld, home: &Home, away: i32) {
    let Cell { x, y } = home.seat();
    let side = if x < home.cell.x { -1 } else { 1 };
    let at = center((x + side * away, y));
    world.hero.teleport(at.offset(0., -3.));
}

fn slots(scene: &Scene) -> usize {
    let cradle = scene.world.cradle.as_ref().unwrap();
    let dashes = drawn(|sketch| scene.draw_homes(sketch, cradle, EVERYWHERE));
    let is_dash =
        |draw: &&Draw| matches!(draw, Draw::Rect(area, _) if area.w == 4. && area.h == 1.);
    // Две чёрточки сверху и две снизу.
    dashes.iter().filter(is_dash).count() / 4
}

#[test]
fn a_friend_waits_beside_the_dashes_and_moves_in() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = Trip::new(&format!("homes-{device:?}"), device);
        let player = worlds::player(&trip.app.profile, device);
        let mut world = with_friends(player, 1);
        let home = await_friend(&mut world);
        stand_by(&mut world, &home, 2);
        trip.app.start_world(world, None);
        trip.live(0.6);
        let walls: Vec<Cell> = home.walls().collect();
        let scene = trip.scene();
        assert_eq!(slots(scene), walls.len());
        assert_eq!(scene.plate_words().unwrap().0, ["E - поговорить"]);
        trip.press(Action::Use);
        trip.live(0.2);
        let speech = trip.scene().world.cradle.as_ref().unwrap().speech();
        let (who, speech) = speech.unwrap();
        assert_eq!(
            (who, speech.text),
            (Host::Friend(0), plans::advice(walls.len()))
        );
        // Слова не закрывают пунктир: видно, куда класть.
        let scene = trip.scene();
        let bubble = drawn(|sketch| scene.draw_cradle_speech(sketch, scene.frame()));
        let plan = f64::from(home.cell.x) * TILE;
        let plan = Rect::new(plan as f32, -1e5, (plans::WIDE * TILE as i32) as f32, 2e5);
        let covers = |draw: &Draw| matches!(draw, Draw::Rect(area, _) if area.intersects(plan));
        assert!(!bubble.is_empty() && !bubble.iter().any(covers));

        // Блок лёг — его пунктир погас.
        let world = &mut trip.scene().world;
        for &Cell { x, y } in &walls[1..] {
            world.set_tile(x, y, Tile::PLANKS.0);
        }
        assert_eq!(slots(trip.scene()), 1);
        let Cell { x, y } = walls[0];
        trip.scene().world.set_tile(x, y, Tile::PLANKS.0);
        trip.live(6.);
        assert!(trip.said("Новоселье! Теперь у «"));
        assert_eq!(slots(trip.scene()), 0);
        let world = &trip.scene().world;
        assert!(world.cradle.as_ref().unwrap().homes()[0].is_built);
    }
}

/// Слова о дачах, карточка и страница истории понятны на всех языках.
#[test]
fn the_houses_speak_every_language() {
    let name = Name::numbered(17).unwrap();
    let mut lines = vec![
        plans::arrives(name),
        plans::finishes(name),
        plans::settled(name),
        plans::advice(1),
        plans::advice(12),
        plans::HOUSEWARMING.into(),
    ];
    for temper in Temper::ALL {
        lines.extend([temper.dream_home(), temper.moves_in()].map(String::from));
        lines.extend((0..6).map(|turn| plans::chat(&[temper], turn).into()));
        lines.push(Home::new(name, temper, Cell { x: 0, y: 0 }).title());
    }
    for homes in [1, ROUND] {
        lines.extend([0, 1].map(|turn| plans::kitten(homes, turn).into()));
    }
    let mut tell = |world: &mut GameWorld| {
        if let Some(card) = world.now(false) {
            lines.extend([card.text, card.title, card.detail, card.counter.into()]);
        }
        for act in world.story_page() {
            let todos = act.todos.into_iter();
            lines.extend(todos.flat_map(|todo| [todo.text, todo.detail]));
        }
    };
    let mut world = with_friends(PLAYER, 1);
    await_friend(&mut world);
    tell(&mut world);
    // Дома: туда собирается друг, и в линзе видно, есть ли у него дача.
    take_off(&mut world);
    tell(&mut world);
    for homes in [0, 1] {
        world.echo.song.homes = homes;
        lines.push(world.sighting(SightSpot::Cradle).story);
    }
    lines.push("В новый мир собирается «Мур-ви-лу». Лети и построй другу дачу!".into());
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in lines.iter().filter(|line| !line.is_empty()) {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).shown(line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    left.sort();
    left.dedup();
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test homes_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn homes_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    // Стены и крыша у каждой дачи свои.
    let song = |step: u8| Tile(Tile::CUSTOM_0.0 + step);
    let blocks = [
        [Tile::PLANKS, Tile::ROOF],
        [Tile::STONE, song(3)],
        [Tile::PLANKS, song(1)],
        [Tile::PLANKS, Tile::ROOF],
        [song(4), song(5)],
        [Tile::PANEL, song(0)],
        [Tile::STONE, Tile::GRASS],
    ];
    let block = |number: usize, home: &Home, y: i32| {
        blocks[number % blocks.len()][usize::from(y < home.cell.y - 2)]
    };
    for device in [Device::Keys, Device::Touch] {
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}-{device:?}-ru-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = Trip::new(&format!("homes-frames-{device:?}"), device);
        let player = worlds::player(&trip.app.profile, device);
        let count = if device == Device::Keys { ROUND } else { 1 };
        trip.app.start_world(with_friends(player, count), None);
        for number in 0..count {
            let home = await_friend(&mut trip.scene().world);
            stand_by(&mut trip.scene().world, &home, 3);
            trip.live(1.2);
            save(&format!("home{number}-1"), &mut trip);
            let walls: Vec<Cell> = home.walls().collect();
            for &Cell { x, y } in &walls[walls.len() / 2..] {
                let tile = block(number, &home, y);
                trip.scene().world.set_tile(x, y, tile.0);
            }
            trip.live(1.);
            save(&format!("home{number}-2"), &mut trip);
            for &Cell { x, y } in &walls[..walls.len() / 2] {
                let tile = block(number, &home, y);
                trip.scene().world.set_tile(x, y, tile.0);
            }
            trip.live(1.6);
            save(&format!("home{number}-3"), &mut trip);
            trip.live(4.);
            let world = &mut trip.scene().world;
            stand_by(world, &home, -2);
            trip.live(0.6);
            save(&format!("home{number}-4"), &mut trip);
            stand_by(&mut trip.scene().world, &home, 2);
            trip.live(7.);
            save(&format!("home{number}-5"), &mut trip);
        }
    }
}
