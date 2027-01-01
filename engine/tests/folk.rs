//! Жители и горожане глазами игрока: гуляют, просят, благодарят и не проваливаются в чужие ямы.
//! Полная сверка с Godot — examples/verify_folk.rs.
use mur_glitch_core::{
    beams::Device,
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Favor, GameWorld, Input, Plant, Player, Purse, Reply, Talk,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const ELDER: usize = 0;
const GARDENER: usize = 3;
const STARGAZER: usize = 4;
const GREENIE: usize = 5;

/// Утро, котик с пустым кошельком рядом с жителем. Здесь о поручениях, поэтому, как и в Godot, прислушаться к
/// вечеру никто не советует: об этом — tests/knock.rs.
fn visit(biome: Biome, npc: usize) -> GameWorld {
    let mut world = GameWorld::new(31337, biome, PLAYER);
    world.bell_only = true;
    world.hero.position = world.villagers[npc].home.offset(-20.0, 0.0);
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    world.take_purse(purse, 1);
    world
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds * 60.0) as usize {
        world.move_folk();
    }
}

fn talk(world: &mut GameWorld, npc: usize) -> Option<(String, Talk)> {
    let Reply::Talked(talk) = world.talk_to(npc)? else {
        panic!("житель ответил не словами");
    };
    let speech = world.villagers[npc].body.speech.clone();
    Some((speech.unwrap().text, talk))
}

fn hand(world: &mut GameWorld, item: Item, count: u32) {
    let free = world.bag.slots.iter_mut().find(|slot| slot.is_empty());
    *free.unwrap() = Stack::new(item, count);
}

#[test]
fn a_villager_takes_what_he_asked_for_and_pays() {
    let mut world = visit(Biome::Meadow, ELDER);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert!(words.starts_with("Мур-р, внучек!") && words.ends_with("Принеси: Камень × 20"));
    assert_eq!(talk(&mut world, ELDER), None, "ответ ещё читают");

    hand(&mut world, Item::STONE, 12);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert_eq!(words, "Спасибо! Принеси ещё: Камень × 8 (из 20)");
    assert!(!world.hero.feats.cheered);
    hand(&mut world, Item::STONE, 30);
    let (words, news) = talk(&mut world, ELDER).unwrap();
    assert!(world.hero.feats.cheered, "поручение сдано — ура!");
    assert!(words.contains("Фонарь × 4. Новое задание — Принеси: Вишня × 10"));
    assert!(news.welcomed && news.gift.is_none());
    let left = [Item::STONE, Item::LAMP].map(|item| world.bag.count_of(item));
    assert_eq!((left, world.purse.fish), ([22, 4], Some(5)));

    // Знакомому напоминают, чему здесь учат. Четыре задания — круг, на втором просят больше.
    live(&mut world, 4.0);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert!(words.contains("учу навыку «Крепкий котик»"), "{words}");
    world.favors[ELDER].level = 4;
    world.bag.slots.fill(Stack::EMPTY);
    live(&mut world, 4.0);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert!(words.ends_with("Принеси: Камень × 30"), "{words}");
    hand(&mut world, Item::STONE, 30);
    live(&mut world, 4.0);
    talk(&mut world, ELDER).unwrap();
    assert_eq!(world.purse.fish, Some(5 + 8), "и платят больше");

    let file = encode(&world.save());
    let again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(again.favors, world.favors);
}

/// С кем котик ещё не говорил, тот сначала здоровается, даже если часть нужного уже в рюкзаке. В Godot первым словом
/// нового знакомого бывало «Спасибо! Принеси ещё».
#[test]
fn a_new_face_says_hello_before_he_thanks() {
    let mut world = visit(Biome::Meadow, ELDER);
    world.bell_only = false;
    hand(&mut world, Item::STONE, 4);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert!(words.starts_with("Мур-р, внучек!"), "{words}");
    let thanks = "Спасибо! Принеси ещё: Камень × 16 (из 20)";
    assert!(words.ends_with(thanks), "{words}");
    hand(&mut world, Item::STONE, 2);
    live(&mut world, 4.0);
    let (words, _) = talk(&mut world, ELDER).unwrap();
    assert_eq!(words, "Спасибо! Принеси ещё: Камень × 14 (из 20)");
}

/// Сигнал ушёл к звёздам. Каждый житель радуется ему один раз, а Зелёнчик больше о нём не просит.
/// Нажать E, показав на эту точку.
fn press_at(world: &mut GameWorld, at: Vec2, points: bool) -> Option<Reply> {
    let hands = Hands {
        at,
        ..Hands::default()
    };
    let press = Input {
        hands,
        touch: true,
        points,
        ..Input::default()
    };
    world.play(press);
    let reply = world.reply;
    world.play(Input::default());
    reply
}

/// У дерева стоит житель, и E доставалась ему, сколько ни показывай на вишни. Теперь показали на крону — плоды, а на
/// самого жителя — разговор.
#[test]
fn a_tree_beside_a_villager_gives_its_fruit() {
    let (crown, face) = (-36.0, -12.0);
    let ask = |up, points, bell_only| {
        let mut world = visit(Biome::City, ELDER);
        let root = ripe_tree(&world).root;
        world.villagers[ELDER].body.at = root.offset(-6.0, face);
        world.hero.teleport(root.offset(10.0, face));
        world.bell_only = bell_only;
        press_at(&mut world, root.offset(-6.0, up), points)
    };
    let picks = |reply| matches!(reply, Some(Reply::Picked(..)));
    let talks = |reply| matches!(reply, Some(Reply::Talked(..)));
    assert!(picks(ask(crown, true, false)), "показали на крону");
    assert!(talks(ask(face, true, false)), "показали на жителя");
    assert!(
        talks(ask(crown, false, false)),
        "просто E — тому, кто рядом"
    );
    assert!(talks(ask(crown, true, true)), "в Godot — всегда ему");
}

fn ripe_tree(world: &GameWorld) -> &Plant {
    let mut plants = world.plants.iter();
    let is_ripe = |plant: &&Plant| plant.fruit > 0 && plant.kind.is_tree();
    plants.find(is_ripe).expect("в Городе есть вишни")
}

/// Вишня выросла у самого крыльца. Показали на ветку — плоды, на дверь — в гости.
#[test]
fn a_tree_at_the_door_gives_its_fruit() {
    let mut world = visit(Biome::City, ELDER);
    world.bell_only = false;
    let lot = &world.land.houses[0];
    let (left, floor) = (f64::from(lot.cell.x * 16), f64::from(lot.cell.y * 16));
    let door = Vec2::new(left + lot.house.door + 11.0, floor - 16.0);
    let ground = ripe_tree(&world).ground;
    let mut plants = world.plants.iter_mut();
    let tree = plants.find(|plant| plant.ground == ground).unwrap();
    tree.root = door.offset(0.0, 12.0);
    for villager in &mut world.villagers {
        villager.body.at = Vec2::new(100.0, 100.0);
    }
    world.hero.teleport(door);
    let branch = door.offset(16.0, -24.0);
    let reply = press_at(&mut world, branch, true);
    assert!(matches!(reply, Some(Reply::Picked(..))), "{reply:?}");
    assert!(world.room().is_none());
    press_at(&mut world, door, true);
    assert!(world.room().is_some(), "дверь открылась");
}

/// Горелка стоит у самого крыльца. Показали на неё пальцем — ей и E, а не показали — в гости, как и было.
#[test]
fn a_thing_at_the_door_answers_when_it_is_shown() {
    let porch = |shows: bool, is_godot: bool| {
        let mut world = visit(Biome::City, ELDER);
        world.bell_only = is_godot;
        let lot = &world.land.houses[0];
        let door = f64::from(lot.cell.x * 16) + lot.house.door + 11.0;
        let (x, y) = ((door / 16.0) as i32 + 1, lot.cell.y - 1);
        (y - 1..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
        world.set_tile(x, y + 1, Tile::STONE.0);
        world.build(Machine::Burner, Cell { x, y }).unwrap();
        for villager in &mut world.villagers {
            villager.body.at = Vec2::new(100.0, 100.0);
        }
        world
            .hero
            .teleport(Vec2::new(door, f64::from(y * 16) + 4.0));
        press_at(&mut world, center((x, y)), shows);
        world.room().is_some()
    };
    assert!(!porch(true, false), "горелка");
    assert!(porch(false, false), "дверь");
    assert!(porch(true, true), "в Godot дверь важнее всего");
}

#[test]
fn everyone_is_glad_about_the_signal_once() {
    let mut world = visit(Biome::Meadow, GREENIE);
    let ask = |world: &mut GameWorld, npc: usize| {
        live(world, 4.0);
        talk(world, npc).unwrap().0
    };
    assert!(ask(&mut world, GREENIE).contains("Хочу послать сигнал домой"));
    world.rainbow.sent = true;
    let words = ask(&mut world, GREENIE);
    assert!(words.starts_with("Бип-мяу! Сигнал ушёл к моей звезде!"));
    let words = ask(&mut world, GREENIE);
    assert!(words.contains("Сигнал домой уже ушёл"), "{words}");
    assert!(words.ends_with("Принеси: Кристалл глитча × 2"));

    // Принесли, что он просил, — сначала задание.
    hand(&mut world, Item::STONE, 5);
    assert!(ask(&mut world, ELDER).starts_with("Спасибо!"));
    assert!(ask(&mut world, ELDER).starts_with("Этот сигнал, внучек"));
    assert!(ask(&mut world, ELDER).starts_with("Мяу! Принеси ещё"));

    let file = encode(&world.save());
    let again = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(again.cheered, (1 << GREENIE) | (1 << ELDER));
}

#[test]
fn a_gardener_gives_a_bud_and_plants_a_mushroom_garden() {
    let mut world = visit(Biome::Mushroom, GARDENER);
    hand(&mut world, Item::SPORE, 6);
    let grove = world.plants.len();
    let (words, news) = talk(&mut world, GARDENER).unwrap();
    assert!(words.starts_with("Ура, споры!"), "{words}");
    assert_eq!(news.gift, Some(Item::LIGHT_BUD));
    assert_eq!(world.bag.count_of(Item::LIGHT_BUD), 1);
    assert_eq!(world.plants.len(), grove + 3);
}

/// Вынуть пол улицы между столбцами вокруг `x` или вернуть его.
fn pave(world: &mut GameWorld, (from, to): (f64, f64), floor: i32, tile: Tile) {
    let [from, to] = [from, to].map(|x| (x / 16.0) as i32);
    for x in from..=to {
        world.set_tile(x, floor, tile.0);
    }
}

#[test]
fn nobody_hangs_over_a_pit() {
    let mut world = visit(Biome::Meadow, ELDER);
    let home = world.villagers[ELDER].home;
    let (x, y) = cell_of(home.offset(0.0, 12.0));
    world.set_tile(x, y, Tile::AIR.0);
    world.set_tile(x + 1, y, Tile::AIR.0);
    live(&mut world, 0.1);
    let at = world.villagers[ELDER].body.at;
    assert!(at != home && at.distance_to(home) < 23.0, "{at:?}");

    // Горожанин с выкопанной улицы уходит домой, а как починят — возвращается. Ночью дома все.
    let mut world = GameWorld::new(31337, Biome::City, PLAYER);
    let city = world.land.city.as_ref().unwrap();
    let street = city.strolls.iter().position(|walk| walk.balcony.is_none());
    let number = street.unwrap();
    let walk = city.strolls[number].walk;
    let floor = ((city.strolls[number].y + 11.0) / 16.0) as i32;
    let outside = |world: &mut GameWorld| {
        live(world, 1.1);
        world.citizens[number].outside
    };
    assert!(outside(&mut world));
    pave(&mut world, walk, floor, Tile::AIR);
    assert!(!outside(&mut world));
    pave(&mut world, walk, floor, Tile::STONE);
    assert!(outside(&mut world));
    world.clock.time = 0.9;
    live(&mut world, 0.1);
    assert!(world.citizens.iter().all(|citizen| !citizen.outside));
}

#[test]
fn a_passerby_says_hello_once_in_a_while() {
    let mut world = GameWorld::new(31337, Biome::City, PLAYER);
    world.hero.position = world.citizens[0].body.at.offset(-20.0, 0.0);
    live(&mut world, 0.1);
    let speech = |world: &GameWorld| world.citizens[0].body.speech.is_some();
    assert!(speech(&world) && world.citizens[0].body.facing == -1);
    live(&mut world, 6.0);
    assert!(!speech(&world), "облачко погасло");
    live(&mut world, 38.7);
    assert!(!speech(&world), "и здороваться снова рано");
    live(&mut world, 0.4);
    assert!(speech(&world));
}

/// Поставить постройку носом в сторону `dir`. Возвращает её номер.
fn build(world: &mut GameWorld, kind: Machine, (x, y): (i32, i32), dir: u8) -> usize {
    let cell = Cell { x, y };
    world.build(kind, cell).unwrap();
    let number = world.building_at(cell).unwrap();
    while world.beams.placed()[number].dir != dir {
        world.turn(number).unwrap();
    }
    number
}

#[test]
fn a_villager_steps_on_the_plate_at_his_door() {
    let mut world = visit(Biome::Meadow, ELDER);
    let cell = cell_of(world.villagers[ELDER].home);
    let plate = build(&mut world, Machine::Plate, cell, 0);
    world.step();
    let device = &world.beams.placed()[plate].device;
    assert!(matches!(device, Device::Gate { open: true, .. }));
}

#[test]
fn the_stargazer_accepts_a_lock_with_two_levers() {
    let mut world = visit(Biome::Meadow, STARGAZER);
    let ask = |world: &mut GameWorld| {
        for _ in 0..60 {
            world.step();
        }
        world.villagers[STARGAZER].body.speech = None;
        talk(world, STARGAZER).unwrap().0
    };
    assert!(ask(&mut world).starts_with("Мур! В мой телескоп"));
    world.bag.seen.insert(Item::MIRROR);
    assert!(ask(&mut world).contains("кодовый замок"));

    let (x, y) = cell_of(world.villagers[STARGAZER].home);
    let (x, y) = (x + 6, y - 3);
    for x in x - 1..x + 9 {
        for y in y - 5..y + 2 {
            world.set_tile(x, y, Tile::AIR.0);
        }
    }
    assert!(ask(&mut world).starts_with("Я не вижу двери"));
    build(&mut world, Machine::Ember, (x, y), 0);
    world.set_tile(x + 6, y, Tile::LIGHT_DOOR.0);
    world.set_tile(x + 6, y - 1, Tile::LIGHT_DOOR.0);
    assert!(ask(&mut world).starts_with("Дверь открыта, но рычаги"));

    // Две заслонки «ДА», над каждой огонёк и рычаг.
    let levers = [x + 2, x + 4].map(|x| {
        let shutter = build(&mut world, Machine::Shutter, (x, y), 0);
        let cell = world.beams.placed()[shutter].cell;
        if let Device::Shutter { yes, .. } = &mut world.beams.at_mut(cell).unwrap().device {
            *yes = true;
        }
        build(&mut world, Machine::Ember, (x, y - 3), 1);
        build(&mut world, Machine::Lever, (x, y - 2), 0)
    });
    assert!(ask(&mut world).starts_with("Дверь закрыта"));
    world.flip(levers[0]);
    assert!(ask(&mut world).starts_with("Дверь закрыта"));
    world.flip(levers[1]);
    assert!(ask(&mut world).starts_with("Замок работает: 2 рычага"));
    let gifts = [Item::BLINKER, Item::DELAY, Item::NEURON];
    assert_eq!(gifts.map(|item| world.bag.count_of(item)), [1, 4, 1]);
    assert!(!ask(&mut world).contains("Замок"), "второй раз не дарит");
    assert_eq!(world.purse.fish, Some(12));
}

#[test]
fn a_broken_village_record_starts_over() {
    let mut world = visit(Biome::Meadow, ELDER);
    let favor = |level, brought| Favor { level, brought };
    world.favors[1] = favor(2, 3);
    let mut file = world.save();
    let game = file.get_mut("game").unwrap();
    let mut village = game.list("village").to_vec();
    village[0] = "друг".into();
    village.truncate(3);
    game.set("village", village);
    game.set("lock_quest", 9);
    let file = encode(&file);
    let world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(world.favors[..3], [favor(0, 0), favor(2, 3), favor(0, 0)]);
    assert_eq!((world.favors.len(), world.lock_quest), (6, 2));
}
