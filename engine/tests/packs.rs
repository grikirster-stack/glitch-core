//! Миры сервера со своим файлом (docs/world-packs.md): наши пять открываются, а миры со своими рецептами и жителями
//! ждут.
use mur_glitch_core::{
    art::Pattern,
    body::center,
    catalog::{
        balance::{NIGHT_END, NIGHT_START, PLAY_CYCLE},
        Item, Machine, Rgba, Tile,
    },
    clockwork::Tape,
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::{Error, LegacySave},
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    weather,
    world::{
        save::{decode, encode},
        Console, GameWorld, Input, KnockStage, Player, Reply, WorldFile,
    },
    worldgen::Cell,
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

/// Новый мир по файлу: всё, что в нём названо, стоит, и сосед сразу берётся за дело.
#[test]
fn a_new_world_is_built_by_its_file() {
    for text in [MURGRAD, RUBBER, CLOCKWORK, GLADE, SPACE] {
        let file = WorldFile::read(text).unwrap();
        let title = file.title.clone();
        let mut world = file.found(file.seed.unwrap_or(31337), PLAYER);
        assert!(world.keeper().is_some(), "{title}");
        let rocket = world.voyage.rocket.as_ref().map(|rocket| rocket.cell);
        assert!(rocket.is_some() && world.voyage.board.is_some(), "{title}");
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
    // Со своими рецептами мира ещё нет.
    assert!(WorldFile::read(include_str!("../../worlds/star_garden.json")).is_none());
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
fn worlds_with_more_of_their_own_are_not_opened_yet() {
    for pack in [
        include_str!("../../worlds/star_garden.json"),
        "{}",
        "[]",
        "не файл мира",
        r#"{"format": "glitch-world/2"}"#,
        r#"{"format": "glitch-world/1", "rules": {"gravity": 0.5}}"#,
        r#"{"format": "glitch-world/1", "recipes": [1]}"#,
        r#"{"format": "glitch-world/1", "npcs": [{"i": 0}]}"#,
        r#"{"format": "glitch-world/1", "world": {"height": 60}}"#,
        r#"{"format": "glitch-world/1", "world": {"ores": {"coal": 2}}}"#,
        r#"{"format": "glitch-world/1", "world": {"plants": {"kinds": ["sakura"]}}}"#,
        r#"{"format": "glitch-world/1", "rules": {"gifts": false}}"#,
        r#"{"format": "glitch-world/1", "rules": {"starter_kit": [["ЧУЖОЕ", 1]]}}"#,
        r#"{"format": "glitch-world/1", "rules": {"starter_extra": [["ЧУЖОЕ", 1]]}}"#,
        r##"{"format": "glitch-world/1", "blocks": [{"key": "", "colors": ["#FFFFFF"]}]}"##,
        r#"{"format": "glitch-world/1", "blocks": [{"key": "ice", "colors": ["белый"]}]}"#,
        r##"{"format": "glitch-world/1", "blocks": [{"key": "ice", "colors": ["#FFFFFF"], "gen": {"where": "cave"}}]}"##,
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
