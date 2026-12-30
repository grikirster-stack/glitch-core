//! Миры сервера со своим файлом (docs/world-packs.md): все шесть наших открываются, а у «Звёздного сада» ещё и свои
//! рецепты, жители, главы журнала и слабая тяжесть.
use mur_glitch_core::{
    art::Pattern,
    body::center,
    cat::Look,
    catalog::{
        balance::{NIGHT_END, NIGHT_START, PLAY_CYCLE},
        Item, Machine, Recipe, Rgba, Tile,
    },
    clockwork::Tape,
    craft::Line,
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::{Error, LegacySave},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, WIDTH},
    weather,
    world::{
        save::{decode, encode},
        Bake, Console, GameWorld, Input, KnockStage, Player, Purse, Reply, WorldFile, NPCS,
    },
    worldgen::{Cell, PlantKind},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURGRAD: &str = include_str!("../../worlds/murgrad.json");
const RUBBER: &str = include_str!("../../worlds/rubber_forest.json");
const CLOCKWORK: &str = include_str!("../../worlds/clockwork_yard.json");
const GLADE: &str = include_str!("../../worlds/keeper_glade.json");
const SPACE: &str = include_str!("../../worlds/kosmosklon.json");
const GARDEN: &str = include_str!("../../worlds/star_garden.json");

/// Сохранение края с этим файлом мира.
fn land(pack: &str, biome: Biome) -> Variant {
    let mut tree = GameWorld::new(31337, biome, PLAYER).save();
    tree.set("world_pack", pack);
    tree
}

fn open(pack: &str, biome: Biome) -> GameWorld {
    let saved = decode(&encode(&land(pack, biome))).unwrap();
    GameWorld::open(saved, PLAYER).unwrap()
}

/// Прожить полсекунды.
fn live(world: &mut GameWorld) {
    for _ in 0..30 {
        world.play(Input::default());
    }
}

fn dawn(world: &mut GameWorld) -> Vec<String> {
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 1e-6;
    world.play(Input::default());
    assert_eq!(world.clock.day, day + 1);
    world.said.clone()
}

/// Сохранение луга с этим файлом мира. Правее лагеря, как у Мурграда, табличка соседа и его сундук.
fn save(pack: &str) -> LegacySave {
    let mut tree = land(pack, Biome::Meadow);
    let at = post(&tree);
    let mut machines = tree.list("machines").to_vec();
    machines.extend(
        ["KeeperPost", "Chest"]
            .into_iter()
            .zip(0..)
            .map(|(kind, dx)| {
                let mut machine = Variant::Nil;
                machine.set("kind", kind);
                machine.set("cell", Cell { x: at.x + dx, ..at });
                machine.set("permanent", true);
                machine
            }),
    );
    tree.set("machines", Variant::Array(machines));
    decode(&encode(&tree)).unwrap()
}

/// Свободная клетка над травой.
fn post(tree: &Variant) -> Cell {
    let world = tree.get("world").unwrap();
    let Some(Variant::PackedInt32Array(surface)) = world.get("surface") else {
        panic!("нет высот земли");
    };
    let x = 346;
    Cell {
        x,
        y: surface[x as usize] - 1,
    }
}

#[test]
fn murgrad_opens_as_an_ordinary_meadow_where_its_neighbor_lives() {
    let saved = save(MURGRAD);
    let at = post(&saved.data);
    let mut world = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(world.charter().unwrap().name, "Пончик");
    assert!(world.keeper().is_some() && world.is_keeper_post(at));
    // Ни двора у лагеря, ни того, кто стучит снизу, в наших мирах нет.
    assert!(!world.land.has_yard && world.next_letter().is_none());
    assert!(GameWorld::new(31337, Biome::Meadow, PLAYER).land.has_yard);

    // Запас соседа заперт: положить можно, взять — нет.
    let chest = world.building_at(Cell { x: at.x + 1, ..at }).unwrap();
    assert!(world.is_foreign_chest(chest));
    assert!(!world.has_signs(chest));
    let is_foreign = |i: &usize| world.is_foreign_chest(*i);
    let chests = (0..world.buildings.len()).filter(|&i| world.buildings[i].chest.is_some());
    assert_eq!(
        chests.filter(is_foreign).count(),
        1,
        "остальные сундуки открыты"
    );

    world.hero.position = center((at.x, at.y));
    let press = Input {
        touch: true,
        hands: Hands {
            at: center((at.x, at.y)),
            ..Hands::default()
        },
        ..Input::default()
    };
    world.play(press);
    assert_eq!(world.reply, Some(Reply::Foreign(at)), "журнал мира");
    // Держать E не значит открывать его каждый шаг, и табличку этим не снять.
    for _ in 0..180 {
        world.play(press);
        assert_eq!(world.reply, None);
    }
    assert_eq!(
        world.building_at(at).map(|i| world.buildings[i].kind),
        Some(Machine::KeeperPost)
    );

    // Прожил и записался — файл мира на месте.
    for _ in 0..600 {
        world.play(Input {
            keys: Keys {
                right: true,
                ..Keys::default()
            },
            ..Input::default()
        });
    }
    assert_eq!(world.knock.stage, KnockStage::default());
    assert_eq!(world.save().text("world_pack", ""), MURGRAD);
    // Сосед после записи начинает дорогу от таблички, поэтому сверяем вторую запись с третьей.
    let reopen = |world: &GameWorld| {
        let saved = decode(&encode(&world.save())).unwrap();
        GameWorld::open(saved, PLAYER).unwrap()
    };
    let opened = reopen(&world);
    assert!(reopen(&opened).save() == opened.save(), "запись не сошлась");
}

/// Новый мир по файлу: всё, что в нём названо, стоит, и сосед сразу берётся за дело. В саду соседа и порта нет.
#[test]
fn a_new_world_is_built_by_its_file() {
    for text in [MURGRAD, RUBBER, CLOCKWORK, GLADE, SPACE, GARDEN] {
        let has_keeper = text != GARDEN;
        let file = WorldFile::read(text).unwrap();
        let title = file.title.clone();
        let mut world = file.found(file.seed.unwrap_or(31337), PLAYER);
        assert_eq!(world.keeper().is_some(), has_keeper, "{title}");
        let rocket = world.voyage.rocket.as_ref().map(|rocket| rocket.cell);
        let port = [rocket.is_some(), world.voyage.board.is_some()];
        assert_eq!(port, [has_keeper; 2], "{title}");
        assert_eq!(world.save().text("world_pack", ""), text);
        for _ in 0..600 {
            world.play(Input::default());
        }
        // Файл знает, что в нём записано: второй раз его не дают.
        let mut saved = decode(&encode(&world.save())).unwrap();
        assert_eq!(file.refresh(&mut saved), Ok(false), "{title}");
        let back = GameWorld::open(saved, PLAYER).unwrap();
        assert_eq!(back.rules(), world.rules(), "{title}");
        assert_eq!(back.buildings.len(), world.buildings.len(), "{title}");
        let landed = back.voyage.rocket.as_ref().map(|rocket| rocket.cell);
        assert_eq!(landed, rocket, "{title}");
    }
}

/// Соседа дают миру, в котором уже живут: что построили котики, остаётся, а он находит себе место сам.
#[test]
fn a_living_world_takes_the_file_and_keeps_what_was_built() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let wanted = post(&world.save());
    // Как раз там, где встал бы сосед, стоит чей-то сундук.
    world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    world.build_held(wanted).unwrap();
    let mut saved = decode(&encode(&world.save())).unwrap();
    let file = WorldFile::read(MURGRAD).unwrap();
    assert_eq!(file.refresh(&mut saved), Ok(true));
    let world = GameWorld::open(saved, PLAYER).unwrap();
    assert_eq!(world.charter().unwrap().name, "Пончик");
    let kind = |at| world.building_at(at).map(|i| world.buildings[i].kind);
    assert_eq!(kind(wanted), Some(Machine::Chest));
    let posts = world.buildings.iter();
    let mut posts = posts.filter(|building| building.kind == Machine::KeeperPost);
    let at = posts.next().expect("сосед поселился").cell;
    assert!(posts.next().is_none() && (at.x - wanted.x).abs() < 40);
    assert_eq!(kind(Cell { x: at.x + 1, ..at }), Some(Machine::Chest));

    // Карта у них разная — мир остаётся при своём.
    let space = WorldFile::read(SPACE).unwrap();
    let mut saved = decode(&encode(&world.save())).unwrap();
    let why = space.refresh(&mut saved).unwrap_err();
    assert!(why.contains("раздел world"), "{why}");
    assert_eq!(saved.data.text("world_pack", ""), MURGRAD);
}

#[test]
fn nights_are_calm_where_the_world_says_so() {
    for (pack, biome, fall, has_giant) in [
        (RUBBER, Biome::Mushroom, 0.3, true),
        (CLOCKWORK, Biome::Mountains, 0.5, false),
        (GLADE, Biome::Meadow, 0.5, true),
    ] {
        let mut world = open(pack, biome);
        assert_eq!((world.danger(), world.traits.world_fall_damage), (0., fall));
        assert!(world.is_night_calm());
        // Ночь за ночью: ни теней, ни птиц, ни отряда ниндзя, ни червя в глубине.
        for day in 4..24 {
            (world.clock.day, world.clock.time) = (day, NIGHT_START + 0.05);
            live(&mut world);
            let foes = [
                world.phantoms.len(),
                world.birds.len(),
                world.ninjas.len(),
                world.wilds.len(),
            ];
            assert_eq!(foes, [0; 4], "{biome:?}, ночь {day}");
        }
        assert_eq!(world.giant.is_some(), has_giant);
        // Правила остаются и после записи.
        let back = decode(&encode(&world.save())).unwrap();
        assert_eq!(
            GameWorld::open(back, PLAYER).unwrap().rules(),
            world.rules()
        );
    }
    let mut usual = open(MURGRAD, Biome::Meadow);
    assert!(!usual.is_night_calm() && usual.traits.world_fall_damage == 1.);
    let flocks = (4..24).filter(|&day| {
        (usual.clock.day, usual.clock.time) = (day, NIGHT_START + 0.05);
        live(&mut usual);
        !usual.birds.is_empty()
    });
    assert!(flocks.count() > 0);
}

#[test]
fn a_worker_comes_by_himself_where_there_are_no_ninjas() {
    let mut world = open(RUBBER, Biome::Mushroom);
    let basket = Item::WORK_BASKET;
    assert!(world.has_guests() && !world.bag.seen.contains(basket));
    // Заметки и доска хозяйства не зовут расколдовывать того, кого здесь нет.
    let known = world.known();
    let ways = world.catalog.ways(basket, &known);
    let guest = "Рецепт откроет котик, который заглянет к тебе на рассвете";
    assert!(ways.iter().any(|way| way == guest), "{ways:?}");
    let about = "Рабочее место: котик трясёт деревья и носит плоды в сундук";
    assert_eq!(world.catalog.about(basket), about);
    let board = world.farm_board();
    let titles: Vec<&str> = board.sections.iter().map(|part| &part.title[..]).collect();
    assert!(titles.contains(&"РАБОТНИКИ") && !titles.contains(&"ЧЕРВИ"));

    let first = "Утром заглянул котик: «Мур! Ищу работу». В рецептах появились корзина и тележка: \
                 поставь — и завтра он останется.";
    assert!(dawn(&mut world).iter().any(|said| said == first));
    assert!(world.bag.seen.contains(basket));
    assert!(!dawn(&mut world).iter().any(|said| said.contains("Утром")));

    // Место есть — и он остаётся, хотя хозяин далеко.
    let x = world.land.camp.x + 60;
    let at = Cell {
        x,
        y: i32::from(world.land.surface[x as usize]) - 1,
    };
    let mut tree = world.save();
    let mut place = Variant::Nil;
    place.set("kind", "Basket");
    place.set("cell", at);
    place.set("owner_uid", world.uid);
    place.set("owner_nick", "Кот");
    let mut machines = tree.list("machines").to_vec();
    machines.push(place);
    tree.set("machines", Variant::Array(machines));
    let mut world = GameWorld::open(decode(&encode(&tree)).unwrap(), PLAYER).unwrap();
    let place = world.building_at(at).unwrap();
    let words = "Корзина: место свободно. На рассвете придёт котик и останется работать.";
    let status = world.place_status(place);
    assert!(status.starts_with(words), "{status}");
    let said = dawn(&mut world);
    let hello = said
        .iter()
        .find(|said| said.starts_with("Утром пришёл котик: «Мур! Помогу?» "));
    assert!(
        hello.is_some_and(|said| said.contains("остался работать")),
        "{said:?}"
    );
    assert!(world.workplace(place).unwrap().worker.is_some());

    // В обычном мире работника ждут ночью.
    let mut usual = open(MURGRAD, Biome::Meadow);
    assert!(!usual.has_guests());
    assert!(!dawn(&mut usual)
        .iter()
        .any(|said| said.starts_with("Утром")));
}

#[test]
fn newcomers_get_what_the_world_gives() {
    let mut world = open(CLOCKWORK, Biome::Mountains);
    world.give_kit();
    let held: Vec<(Item, u32)> = world.bag.slots[..7]
        .iter()
        .map(|slot| (slot.item, slot.count))
        .collect();
    assert_eq!(
        held,
        [
            (Item::CLOCKWORK, 1),
            (Item::EMBER, 2),
            (Item::PLATE, 2),
            (Item::SIGNAL_LAMP, 1),
            // Уголь лежит и в добавке, и в обычном наборе.
            (Item::COAL, 10),
            (Item::LAMP, 3),
            (Item::STONE, 4),
        ]
    );
}

#[test]
fn the_neighbor_leaves_his_cards_and_his_weather() {
    let world = open(CLOCKWORK, Biome::Mountains);
    let cards = &world.host_cards;
    assert_eq!(cards.len(), 4);
    assert!(cards
        .iter()
        .all(|card| card.by == "Винтик" && !card.name.is_empty()));
    assert!(open(RUBBER, Biome::Mushroom).host_cards.is_empty());
    assert_eq!(world.land.weather, weather::Mode::Clear);
    let mountains = GameWorld::new(1, Biome::Mountains, PLAYER);
    assert_eq!(mountains.land.weather, weather::Mode::Flurry);

    let tape = |words| Tape::from_words(words).map(|tape| tape.text());
    let patrol = "повтори 3, шаг, конец, кругом";
    assert_eq!(tape("Повтори3 шаг, конец кругом").as_deref(), Some(patrol));
    assert_eq!(tape("повтори 3 шаг конец кругом").as_deref(), Some(patrol));
    assert_eq!(
        tape("повтори шаг конец").as_deref(),
        Some("повтори 2, шаг, конец")
    );
    for wrong in [
        "",
        "прыг",
        "шаг 3",
        "шаг3",
        "повтори 1 шаг конец",
        "повтори 3 шаг",
        "конец",
    ] {
        assert_eq!(tape(wrong), None, "{wrong}");
    }
}

#[test]
fn a_world_brings_its_own_blocks_sky_and_kit() {
    let world = open(SPACE, Biome::Snow);
    let (violet, gold, lattice) = (Tile::CUSTOM_0, Tile::CUSTOM_2, Tile::CUSTOM_4);
    let named = |world: &GameWorld| {
        [violet, gold, lattice].map(|tile| world.catalog.tile_name(tile).to_owned())
    };
    let names = ["Аметистовое стекло", "Золотой фонарь", "Опора канатки"];
    assert_eq!(named(&world), names);
    assert_eq!(world.catalog.item_name(Item::CUSTOM_2), names[1]);
    assert_eq!(world.catalog.tile(gold).light, 0.85);
    assert!(world.catalog.tile(violet).solid && !world.catalog.tile(lattice).solid);
    let styles = world.catalog.styles();
    assert_eq!(styles[0].pattern, Pattern::Tiles);
    assert_eq!(styles[0].colors[0], Rgba::opaque(0x835dc6));
    let dome = world.land.dome.unwrap();
    assert_eq!(dome.hours[0], [0x304078, 0xdabbe9].map(Rgba::opaque));
    assert_eq!(dome.far, [0xa37faf, 0x605495].map(Rgba::opaque));
    assert_eq!(world.land.weather, weather::Mode::Snow);
    assert!(world.is_night_calm());

    // Всё это остаётся после записи и доходит до гостя.
    let back = decode(&encode(&world.save())).unwrap();
    let back = GameWorld::open(back, PLAYER).unwrap();
    let guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    for world in [&back, &guest] {
        assert_eq!(named(world), names);
        assert_eq!(world.land.dome, Some(dome));
        assert_eq!(world.catalog.styles(), styles);
    }
    let plain = GameWorld::new(1, Biome::Snow, PLAYER);
    assert_eq!(
        (plain.land.dome, plain.catalog.styles()[0]),
        (None, Default::default())
    );

    // Набор хозяина мира — вместо обычного, а не вместе с ним.
    let mut world = world;
    world.give_kit();
    let held: Vec<(Item, u32)> = world
        .bag
        .slots
        .iter()
        .filter(|slot| !slot.is_empty())
        .map(|slot| (slot.item, slot.count))
        .collect();
    assert_eq!(
        held,
        [
            (Item::SKIS, 1),
            (Item::SNOWBOARD, 1),
            (Item::SLED, 1),
            (Item::SHAPER, 1),
            (Item::SNOW, 32),
            (Item::LAMP, 4),
            (Item::COAL, 12),
            (Item::PANEL, 12),
            (Item::ELYTRA, 1),
            (Item::FIREWORK, 12),
        ]
    );
}

#[test]
fn own_blocks_are_dug_and_placed_like_any_other() {
    let mut world = open(SPACE, Biome::Snow);
    let at = {
        let x = world.land.camp.x + 40;
        (x, i32::from(world.land.surface[x as usize]))
    };
    world.hero.position = center((at.0, at.1 - 1));
    live(&mut world);
    world.cells.set_tile(at.0 + 1, at.1 - 1, Tile::CUSTOM_1.0);
    let hands = |dig| Input {
        hands: Hands {
            at: center((at.0 + 1, at.1 - 1)),
            dig,
            place: !dig,
        },
        ..Input::default()
    };
    for _ in 0..90 {
        world.play(hands(true));
    }
    assert_eq!(world.cells.tile(at.0 + 1, at.1 - 1), Tile::AIR.0);
    // Блок падает и сам прыгает в лапы.
    for _ in 0..120 {
        world.play(Input::default());
    }
    assert_eq!(world.bag.count_of(Item::CUSTOM_1), 1);
    let mut slots = world.bag.slots.iter();
    world.bag.selected = slots.position(|slot| slot.item == Item::CUSTOM_1).unwrap();
    world.play(hands(false));
    assert_eq!(world.cells.tile(at.0 + 1, at.1 - 1), Tile::CUSTOM_1.0);
    assert_eq!(world.bag.count_of(Item::CUSTOM_1), 0);
}

/// Котику за пультом показали свой блок мира. В другом мире за этим номером ничего нет.
#[test]
fn own_blocks_of_one_world_mean_nothing_in_another() {
    let mut saved = Variant::Nil;
    saved.set("want", i64::from(Item::CUSTOM_1.0));
    let want = |world: &GameWorld| Console::read(&saved, &world.catalog).want;
    assert_eq!(want(&open(SPACE, Biome::Snow)), Item::CUSTOM_1);
    assert_eq!(want(&open(MURGRAD, Biome::Meadow)), Item::NONE);
}

#[test]
fn a_day_is_as_long_as_the_world_says() {
    let mut world = open(SPACE, Biome::Snow);
    let usual = open(MURGRAD, Biome::Meadow);
    assert_eq!(
        (usual.clock.cycle(), world.clock.cycle()),
        (PLAY_CYCLE, PLAY_CYCLE * 1.1)
    );
    world.clock.time = NIGHT_END;
    let whole = world.clock.until_dawn();
    assert!((whole - PLAY_CYCLE * 1.1).abs() < 1e-9);
    // Часы идут ровно настолько медленнее, и до рассвета остаётся столько, сколько обещано.
    let mut clock = world.clock;
    let steps = (1..).find(|_| clock.step()).unwrap();
    assert!((f64::from(steps) / 60. - whole).abs() < 0.05, "{steps}");
    // Секунды игры не растягиваются: деревья растут как везде.
    assert!((clock.seconds - world.clock.seconds - whole).abs() < 0.05);
}

/// Сохранение, с которого Космосклон начинался на сервере ребят. Его записала старая версия игры.
#[test]
fn the_ski_resort_opens_with_everything_that_stands_on_it() {
    let saved = LegacySave::read(include_bytes!("../../worlds/save_kosmosklon.sav")).unwrap();
    let was = saved.grid().unwrap().tiles.to_vec();
    let cable = saved.data.get("world").and_then(|world| world.get("cable"));
    let cabins = cable.unwrap().list("c").len();
    let mut world = GameWorld::open(saved, PLAYER).unwrap();
    let own = |tile: u8| (Tile::CUSTOM_0.0..=Tile::CUSTOM_7.0).contains(&tile);
    let is_same = |world: &GameWorld| {
        let cells = world.cells.tiles().iter().zip(&was);
        cells
            .filter(|(_, was)| own(**was))
            .all(|(now, was)| now == was)
    };
    assert_eq!(was.iter().filter(|&&tile| own(tile)).count(), 421);
    assert!(is_same(&world));
    assert_eq!(world.catalog.tile_name(Tile::CUSTOM_3), "Лунное стекло");
    assert_eq!((cabins, world.cable.cabins.len()), (10, 10));
    for _ in 0..600 {
        world.play(Input::default());
    }
    assert!(is_same(&world));
    let back = decode(&encode(&world.save())).unwrap();
    assert!(is_same(&GameWorld::open(back, PLAYER).unwrap()));
}

#[test]
fn a_block_goes_by_the_key_its_world_gave_it() {
    let pack = |more: &str| {
        format!(
            r##"{{"format": "glitch-world/1", "blocks": [{{"key": "Sea Glass", "colors": ["#5FC8E8"]}}], {more}}}"##
        )
    };
    let build = |tile: &str| {
        format!(r#""structures": [{{"x": 60, "rows": ["aa"], "legend": {{"a": "{tile}"}}}}]"#)
    };
    let world = open(&pack(&build("custom:sea_glass")), Biome::Meadow);
    assert_eq!(world.catalog.tile_name(Tile::CUSTOM_0), "sea_glass");
    let kit = r#""rules": {"starter_kit": [["custom:sea_glass", 5]]}"#;
    let mut world = open(&pack(kit), Biome::Meadow);
    world.give_kit();
    assert_eq!(world.bag.count_of(Item::CUSTOM_0), 5);
    assert_eq!(world.bag.count_of(Item::LAMP), 0);
    // Тень и блик, которых автор не назвал, выходят из основы.
    let [base, shade, shine] = world.catalog.styles()[0].colors;
    assert_eq!((shade, shine), (base.darkened(0.3), base.lightened(0.3)));

    for wrong in [
        pack(&build("custom:other")),
        pack(&build("CUSTOM_0")),
        pack(r#""rules": {"starter_kit": [["custom:other", 1]]}"#),
    ] {
        let opened = GameWorld::open(save(&wrong), PLAYER);
        assert_eq!(opened.err(), Some(Error::Pack), "{wrong}");
    }
}

#[test]
fn a_file_with_a_mistake_is_not_opened() {
    for pack in [
        "{}",
        "[]",
        "не файл мира",
        r#"{"format": "glitch-world/2"}"#,
        r#"{"format": "glitch-world/1", "recipes": [1]}"#,
        r#"{"format": "glitch-world/1", "recipes": [{"out": "LAMP", "in": []}]}"#,
        r#"{"format": "glitch-world/1", "recipes": [{"out": "LAMP", "in": [["ЧУЖОЕ", 1]]}]}"#,
        r#"{"format": "glitch-world/1", "npcs": [{"i": 6}]}"#,
        r#"{"format": "glitch-world/1", "npcs": [{"i": 0, "quests": [["ЧУЖОЕ", 1]]}]}"#,
        r#"{"format": "glitch-world/1", "rules": {"starter_kit": [["ЧУЖОЕ", 1]]}}"#,
        r#"{"format": "glitch-world/1", "rules": {"starter_extra": [["ЧУЖОЕ", 1]]}}"#,
        r##"{"format": "glitch-world/1", "blocks": [{"key": "", "colors": ["#FFFFFF"]}]}"##,
        r#"{"format": "glitch-world/1", "blocks": [{"key": "ice", "colors": ["белый"]}]}"#,
        r#"{"format": "glitch-world/1", "structures": [{"rows": ["?"]}]}"#,
        r#"{"format": "glitch-world/1", "keeper": {"name": "Мур", "keeps": ["Нет такой"]}}"#,
        r#"{"format": "glitch-world/1", "cards": [{"name": "Танец", "tape": "прыг"}]}"#,
    ] {
        let opened = GameWorld::open(save(pack), PLAYER);
        assert_eq!(opened.err(), Some(Error::Pack), "{pack:.60}");
    }
    let plain = r#"{"format": "glitch-world/1", "rules": {}, "blocks": [], "keeper": {}}"#;
    let world = GameWorld::open(save(plain), PLAYER).unwrap();
    assert!(world.keeper().is_none() && world.charter().is_none());
}

/// Автор посадил в Снегу яблони и сакуры: яблоки и вишни там теперь свои, и просят их, а не шишки.
#[test]
fn trees_planted_by_the_file_bear_their_own_fruit() {
    let pack = r#"{"format": "glitch-world/1", "title": "Снежный сад",
        "world": {"biome": "snow", "plants": {"kinds": ["apple", "sakura", "spruce"]}}}"#;
    let orchard = WorldFile::read(pack).unwrap().found(31337, PLAYER);
    let snow = GameWorld::new(31337, Biome::Snow, PLAYER);
    let grows = |world: &GameWorld, kind| world.plants.iter().any(|plant| plant.kind == kind);
    assert!(grows(&orchard, PlantKind::Apple) && grows(&orchard, PlantKind::Sakura));
    let [apple, cherry] = [(GARDENER, 1), (ELDER, 1)];
    let asks = |world: &GameWorld| [apple, cherry].map(|(npc, level)| world.quest(npc, level).0);
    assert_eq!(asks(&orchard), [Item::APPLE, Item::CHERRY]);
    assert_eq!(asks(&snow), [Item::SEED_SPRUCE; 2]);
    // И в пирог идёт вишня, а не шишка с привозной вишней.
    let filling = |world: &GameWorld| Bake::Pie.parts(world.fruits())[2].any;
    assert_eq!(filling(&orchard), [Item::CHERRY]);
    assert_eq!(filling(&snow), [Item::SEED_SPRUCE, Item::CHERRY]);
    // Пальм автор не сажал: кокос здесь по-прежнему чужой. А в край за этим миром его сад не переезжает.
    assert_eq!(filling(&open(pack, Biome::Snow)), [Item::CHERRY]);
    assert_eq!(
        filling(&GameWorld::new(1, Biome::Bones, PLAYER))[0],
        Item::COCONUT
    );
}

const ELDER: usize = 0;
const SCOUT: usize = 2;
const GARDENER: usize = 3;
/// Чем в саду просят и благодарят.
const PINK: Item = Item::CUSTOM_0;
const DUST: Item = Item::CUSTOM_6;

/// «Звёздный сад». Котик без рыбок стоит рядом с этим жителем.
fn garden(npc: usize) -> GameWorld {
    let mut world = WorldFile::read(GARDEN).unwrap().found(31337, PLAYER);
    world.hero.position = world.villagers[npc].home.offset(-20., 0.);
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    world.take_purse(purse, 1);
    world
}

/// Что житель ответил на E.
fn ask(world: &mut GameWorld, npc: usize) -> String {
    for _ in 0..240 {
        world.move_folk();
    }
    world.talk_to(npc).unwrap();
    world.villagers[npc].body.speech.clone().unwrap().text
}

fn give(world: &mut GameWorld, item: Item, count: u32) {
    let left = world.bag.add(&world.catalog, Stack::new(item, count));
    assert!(left.is_empty());
}

fn reopen(world: &GameWorld) -> GameWorld {
    GameWorld::open(decode(&encode(&world.save())).unwrap(), PLAYER).unwrap()
}

#[test]
fn villagers_speak_ask_and_thank_as_their_author_wrote() {
    let mut world = garden(ELDER);
    let names = [ELDER, GARDENER].map(|npc| world.npc_name(npc).to_owned());
    // О садовнице автор ничего не написал, и она как везде.
    assert_eq!(names, ["Настоятельница Мурлыка", NPCS[GARDENER].name]);
    let monk = Look(2 | 4 << 4 | 2 << 8 | 2 << 12);
    assert_eq!(world.villagers[ELDER].body.look, monk);

    let words = ask(&mut world, ELDER);
    assert!(words.starts_with("Тише, котёнок… Мур-Луна спит."));
    assert!(words.ends_with("Принеси: Звёздная пыль × 8"), "{words}");
    give(&mut world, DUST, 8);
    assert_eq!(
        ask(&mut world, ELDER),
        "Луна улыбается во сне. Держи — это от всего сада. Фонарь × 3. Новое задание — Принеси: Цветок × 6"
    );
    let paid = (world.bag.count_of(Item::LAMP), world.purse.fish);
    assert_eq!(paid, (3, Some(5)));
    // Имя, слова и просьбы остаются после записи и доходят до гостя.
    let guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    for mut world in [reopen(&world), guest] {
        assert_eq!(world.npc_name(ELDER), names[ELDER]);
        assert_eq!(world.villagers[ELDER].body.look, monk);
        world.hero.position = world.villagers[ELDER].home.offset(-20., 0.);
        let words = ask(&mut world, ELDER);
        assert!(words.ends_with("Принеси: Цветок × 6"), "{words}");
    }

    // Разведчику автор дал имя и приветствие, а просит он, как везде, кристаллы.
    world.hero.position = world.villagers[SCOUT].home.offset(-20., 0.);
    let words = ask(&mut world, SCOUT);
    assert!(words.starts_with("Мы, коты в оранжевых плащах, бережём сад."));
    assert!(words.ends_with("Принеси: Кристалл глитча × 3"), "{words}");
    // Чужих слов о сигнале он не говорит.
    world.rainbow.sent = true;
    assert!(ask(&mut world, SCOUT).starts_with("Мы, коты"));
}

/// Просьбы и награды идут каждая по своему кругу. Садовница со своими просьбами росток света не дарит.
#[test]
fn wishes_and_rewards_go_round_on_their_own() {
    let pack = r#"{"format": "glitch-world/1", "npcs": [{"i": 3, "quests": [["STONE", 3]],
        "rewards": [["LAMP", 1], ["COAL", 2]], "thanks": "Мур!"}]}"#;
    let mut world = open(pack, Biome::Mushroom);
    world.hero.position = world.villagers[GARDENER].home.offset(-20., 0.);
    let grove = world.plants.len();
    let told = [3, 5, 6].map(|count| {
        give(&mut world, Item::STONE, count);
        ask(&mut world, GARDENER)
    });
    assert_eq!(
        told,
        [
            "Мур! Фонарь × 1. Новое задание — Принеси: Камень × 5",
            "Мур! Уголь × 2. Новое задание — Принеси: Камень × 6",
            "Мур! Фонарь × 1. Новое задание — Принеси: Камень × 8",
        ]
    );
    assert_eq!(world.bag.count_of(Item::LIGHT_BUD), 0);
    assert_eq!(world.plants.len(), grove, "и грибного сада не просит");
}

#[test]
fn recipes_of_a_world_are_open_from_the_start() {
    let mut world = garden(ELDER);
    let usual = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let first = usual.catalog.recipes().len();
    let own = |world: &GameWorld| world.catalog.recipes()[first..].to_vec();
    let recipes: Vec<Recipe> = own(&world);
    assert_eq!(recipes.len(), 6);
    let known = world.known();
    assert!(recipes
        .iter()
        .all(|recipe| world.catalog.unlocked(recipe, &known)));
    assert_eq!(recipes[5].out, Item::CRYSTAL);
    assert_eq!(recipes[5].inputs(), [(DUST, 4)]);

    // Из двух камней и песка — четыре розовых кафеля.
    give(&mut world, Item::STONE, 2);
    give(&mut world, Item::SAND, 1);
    world.craft(Line::Recipe(first)).unwrap();
    assert_eq!(
        [PINK, Item::STONE].map(|item| world.bag.count_of(item)),
        [4, 0]
    );

    let guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    for world in [&reopen(&world), &guest] {
        assert_eq!(own(world), recipes);
    }
}

/// Кафель лежит вместо травы, желе — на ней, звёздная пыль и лунный камень — в глубине. Рядом с лагерем чисто.
#[test]
fn own_blocks_lie_where_the_file_scatters_them() {
    // Постройки автора из тех же блоков, поэтому берём сад без них.
    let (wild, _) = GARDEN.split_once(r#""structures""#).unwrap();
    let wild = format!(r#"{wild}"structures": []}}"#);
    let world = WorldFile::read(&wild).unwrap().found(31337, PLAYER);
    let camp = world.land.camp.x;
    // От какой до какой глубины под травой лежит этот блок.
    let depths = |tile: Tile| {
        let cells = world.cells.tiles().iter().zip(0..);
        let own = cells.filter(|(cell, _)| **cell == tile.0);
        let depths = own.map(|(_, i)| {
            let (x, y) = (i % WIDTH, i / WIDTH);
            assert!((x as i32 - camp).abs() > 22, "{tile:?} у лагеря");
            y as i32 - i32::from(world.land.surface[x])
        });
        let depths: Vec<i32> = depths.collect();
        let ends = (depths.iter().min(), depths.iter().max());
        (*ends.0.unwrap(), *ends.1.unwrap())
    };
    assert_eq!(depths(Tile::CUSTOM_0), (0, 0), "кафель");
    assert_eq!(depths(Tile::CUSTOM_4), (-1, -1), "желе");
    let (dust, moon) = (depths(Tile::CUSTOM_6), depths(Tile::CUSTOM_5));
    assert!(
        dust.0 >= 3 && moon.0 > dust.0 && moon.1 > dust.1,
        "{dust:?}, {moon:?}"
    );
    // Белый кафель и фонари автор не рассыпает.
    let count = |tile: Tile| {
        world
            .cells
            .tiles()
            .iter()
            .filter(|&&cell| cell == tile.0)
            .count()
    };
    assert_eq!(
        [Tile::CUSTOM_1, Tile::CUSTOM_2, Tile::CUSTOM_3].map(count),
        [0; 3]
    );
}

/// На сколько котик подпрыгивает на ровном полу.
fn rise(mut world: GameWorld) -> f64 {
    let floor = 24;
    for x in 90..110 {
        for y in 0..floor {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, floor, Tile::STEEL.0);
    }
    let feet = f64::from(floor * 16 - 11);
    world.hero.position = Vec2::new(center((100, 0)).x(), feet);
    world.play(Input::default());
    let jump = Keys {
        jump: true,
        ..Keys::default()
    };
    let tops = (0..90).map(|_| {
        world.play(Input {
            keys: jump,
            ..Input::default()
        });
        world.hero.position.y()
    });
    feet - tops.fold(feet, f64::min)
}

#[test]
fn it_is_easy_to_jump_in_the_star_garden() {
    let world = garden(ELDER);
    let traits = world.traits;
    assert_eq!(traits.world_gravity, 0.6);
    assert_eq!((traits.world_jump, traits.world_fall_damage), (1., 0.));
    assert_eq!(reopen(&world).traits, traits);
    let (light, usual) = (rise(world), rise(open(MURGRAD, Biome::Meadow)));
    assert!(light > usual * 1.5, "{light} против {usual}");
}

#[test]
fn the_journal_keeps_the_chapters_of_the_author() {
    let world = garden(ELDER);
    let chapters = world.tales().chapters;
    assert_eq!(chapters[0].title, "Колыбельная Луны");
    assert!(chapters[8].text.starts_with("Тени в саду редкие"));
    let (title, told) = world.host_intro().unwrap();
    assert_eq!((title, told.len()), ("Звёздный сад", 4));
    assert!(told[2].starts_with("Гравитация тут слабая"));

    // Винтик написал две главы, остальные — дневник Первой семёрки.
    let usual = GameWorld::new(31337, Biome::Mountains, PLAYER);
    let (usual, own) = (usual.tales().chapters, open(CLOCKWORK, Biome::Mountains));
    assert_eq!(own.host_intro().unwrap().0, "Заводной двор");
    let own = own.tales().chapters;
    let same = usual
        .iter()
        .zip(&own)
        .map(|(usual, own)| usual.text == own.text);
    assert_eq!(
        same.collect::<Vec<_>>(),
        [vec![false; 2], vec![true; 7]].concat()
    );
    let plain = GameWorld::new(31337, Biome::Meadow, PLAYER);
    assert!(plain.host_intro().is_none());
}

#[test]
fn an_author_turns_off_gifts_and_fatigue_and_hurries_the_fruit() {
    let pack =
        r#"{"format": "glitch-world/1", "rules": {"gifts": false, "fatigue": 0, "regrow": 4}}"#;
    let (mut quick, mut usual) = (open(pack, Biome::Meadow), open(MURGRAD, Biome::Meadow));
    let ripened = [&mut quick, &mut usual].map(|world| {
        world.tires = true;
        world.hero.fatigue = 50.;
        let plant = world.plants.iter().position(|plant| plant.kind.is_tree());
        let plant = plant.unwrap();
        let ripens = world.plants[plant].kind.breed().ripens;
        world.plants[plant].fruit = 0;
        world.plants[plant].ripe = (ripens / 4. - 0.25) as f32;
        live(world);
        dawn(world);
        world.plants[plant].fruit
    });
    assert_eq!(ripened, [1, 0]);
    assert_eq!((quick.fatigue_on(), usual.fatigue_on()), (false, true));
    assert_eq!((quick.hero.fatigue, usual.hero.fatigue > 50.), (0., true));
    assert_eq!((quick.has_gifts(), usual.has_gifts()), (false, true));
    assert!(quick.gift_news.is_empty() && !quick.gifts.waits);
    assert!(usual.gifts.waits);
}
