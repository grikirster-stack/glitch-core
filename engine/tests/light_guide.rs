//! Помощь световой мастерской глазами новичка: «?» у цели ведёт от первой панели до закрытой комнаты со
//! споровой грядкой (`HUD._note_guide_facts` и `_fill_guide` из scripts/ui/hud.gd).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Help, Input, Player, SporeBed, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;
const TITLE: &str = "Световая мастерская";
const FOLDED: &str = "Подсказка свёрнута, стройка подождёт. Вернуть — «?» у цели.";

/// Клетка над полом, столько клеток вправо от сундука-метки.
fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Полдень, ровный двор в небе, посередине сундук — метка базы. Чертежи новичка есть, рюкзак пуст.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.is_idle = true;
    for x in HOME - 60..=HOME + 60 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.give_kit();
    world.bag.slots.fill(Stack::EMPTY);
    world.hero.teleport(center((HOME - 20, FLOOR - 1)));
    world.clock.time = 0.42;
    world.build(Machine::Chest, at(0)).unwrap();
    world.open_bag(Some(at(0)));
    world.mark_base().unwrap();
    world.close_bag();
    world
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
        world.phantoms.clear();
        world.ninjas.clear();
        world.birds.clear();
    }
}

/// Экран смотрит, чему учить, и показывает карточку — так клиент делает раз в четверть секунды.
fn look(world: &mut GameWorld, touch: bool) -> Card {
    assert_eq!(world.note_guide(touch), None);
    world.now(touch).unwrap()
}

/// Карточка — шаг помощи.
fn guide(world: &mut GameWorld) -> Card {
    let card = look(world, false);
    assert_eq!(card.title, TITLE, "{card:?}");
    card
}

/// Дело и как его сделать.
fn step(world: &mut GameWorld) -> (String, String) {
    let card = guide(world);
    (card.text, card.detail)
}

fn put(world: &mut GameWorld, cells: &[(i32, i32)], tile: Tile) {
    for &(right, up) in cells {
        let Cell { x, y } = at(right);
        world.set_tile(x, y - up, tile.0);
    }
}

/// Файл мира, каким его кладёт на диск клиент: вместе с тем, что помнит экран.
fn on_disk(world: &GameWorld) -> Variant {
    let mut file = world.save();
    world.save_screen(&mut file);
    file
}

/// Раздел игры в файле мира.
fn game(file: &mut Variant) -> &mut Variant {
    file.get_mut("game").unwrap()
}

fn bed(world: &mut GameWorld, i: usize) -> &mut SporeBed {
    match &mut world.buildings[i].work {
        Work::SporeBed(bed) => bed,
        _ => panic!("это грядка"),
    }
}

/// Сундук-метка, коллектор, грядка и сундук у её выхода в ряд, над грядкой крыша, справа стена.
#[test]
fn the_question_mark_leads_from_the_first_panel_to_a_closed_room() {
    let mut world = yard();
    let usual = look(&mut world, false);
    assert_ne!(
        usual.title, TITLE,
        "пока не нажали «?», карточка ведёт к своему делу"
    );
    assert_eq!(world.help(), Help::Folded);

    world.show_help(true);
    let first = guide(&mut world);
    assert_eq!(world.help(), Help::Shown);
    assert_eq!(
        (first.text.as_str(), first.detail.as_str()),
        (
            "Поставь панель у лагеря",
            "Выбери панель для стены · ПКМ у лагеря"
        )
    );
    assert_eq!(
        (first.counter, first.have, first.need, first.icon),
        ("Шаг", 1, 7, Item::PANEL)
    );
    assert!(first.at.is_some(), "стрелка ведёт к лагерю");
    let touch = look(&mut world, true);
    assert_eq!(touch.detail, "Выбери панель для стены · тап у лагеря");

    let roof: Vec<_> = (3..=7).map(|right| (right, 3)).collect();
    put(&mut world, &roof, Tile::ROOM_PANEL);
    put(&mut world, &[(8, 0), (8, 1), (8, 2)], Tile::ROOM_PANEL);
    assert_eq!(
        step(&mut world),
        (
            "Поставь дверь".into(),
            "Выбери дверь · ПКМ рядом с панелью".into()
        )
    );

    // Дверь пока в стороне от будущей грядки: комната вокруг неё не закрыта.
    put(&mut world, &[(-10, 0), (-10, 1)], Tile::DOOR);
    let craft = guide(&mut world);
    assert_eq!(craft.text, "Сделай споровую грядку");
    assert_eq!(
        (craft.make, craft.icon),
        (Some(Item::SPORE_BED), Item::SPORE_BED)
    );
    world.bag.slots[0] = Stack::new(Item::SPORE_BED, 1);
    assert_eq!(
        step(&mut world),
        (
            "Поставь грядку".into(),
            "Выбери грядку · ПКМ у стены".into()
        )
    );

    world.bag.slots[0] = Stack::EMPTY;
    world.build(Machine::SporeBed, at(4)).unwrap();
    let spore = world.building_at(at(4)).unwrap();
    let collector = guide(&mut world);
    assert_eq!(
        (collector.text.as_str(), collector.make, collector.have),
        ("Сделай коллектор", Some(Item::COLLECTOR), 4)
    );
    world.bag.slots[0] = Stack::new(Item::COLLECTOR, 1);
    assert_eq!(
        step(&mut world),
        (
            "Поставь коллектор у грядки".into(),
            "На уровне грядки, под открытым небом".into()
        )
    );

    world.bag.slots[0] = Stack::EMPTY;
    world.build(Machine::Collector, at(1)).unwrap();
    for _ in 0..(5.0 / STEP) as usize {
        if bed(&mut world, spore).lit {
            break;
        }
        live(&mut world, STEP);
    }
    assert!(bed(&mut world, spore).lit, "коллектор светит в грядку");
    assert_eq!(
        step(&mut world),
        (
            "Дождись первого волокна".into(),
            "Грядка растёт под белым лучом".into()
        )
    );

    bed(&mut world, spore).grow = 11.9;
    live(&mut world, 0.5);
    assert_eq!(bed(&mut world, spore).tray, 1);
    assert_eq!(
        step(&mut world),
        (
            "Забери волокно".into(),
            "Забери волокно: [E] у грядки".into()
        )
    );
    // Волокно в рюкзаке шаг не закрывает, а взятое с этой грядки — закрывает.
    world.bag.slots[0] = Stack::new(Item::SPORE_FIBER, 3);
    assert_eq!(guide(&mut world).text, "Забери волокно");
    bed(&mut world, spore).tray = 0;
    assert_eq!(
        step(&mut world),
        (
            "Поставь сундук у выхода".into(),
            "Поставь сундук у выхода грядки".into()
        )
    );

    world.build(Machine::Chest, at(5)).unwrap();
    let room = guide(&mut world);
    assert_eq!(
        (room.text.as_str(), room.detail.as_str(), room.icon),
        (
            "Закрой комнату дверью",
            "Закрой комнату дверью: панели и дверь",
            Item::DOOR
        )
    );
    assert_eq!((room.have, room.need), (7, 7));

    put(&mut world, &[(7, 0), (7, 1)], Tile::DOOR);
    let done = look(&mut world, false);
    assert_ne!(done.title, TITLE, "комната закрыта — учить больше нечему");
    assert_eq!(world.help(), Help::None);
    // Защёлка не возвращает к пройденному: дверь открыли — комната всё равно построена.
    put(&mut world, &[(7, 0), (7, 1)], Tile::DOOR_OPEN);
    look(&mut world, false);
    assert_eq!(world.help(), Help::None);
}

/// Шаг простоял пять минут игры — помощь свернулась сама и сказала, как её вернуть.
#[test]
fn the_help_folds_itself_after_five_minutes_on_one_step() {
    let mut world = yard();
    world.show_help(true);
    assert_eq!(guide(&mut world).text, "Поставь панель у лагеря");
    world.clock.seconds += 299.0;
    assert_eq!(guide(&mut world).text, "Поставь панель у лагеря");
    world.clock.seconds += 2.0;
    assert_eq!(world.note_guide(false), Some(FOLDED));
    assert_ne!(world.now(false).unwrap().title, TITLE);
    assert_eq!(world.help(), Help::Folded);
    // «?» возвращает помощь, и время на шаг идёт заново.
    world.show_help(true);
    world.clock.seconds += 200.0;
    assert_eq!(guide(&mut world).text, "Поставь панель у лагеря");

    // Пока котолёт взлетает, учить некогда.
    world.voyage.countdown = Some(5.0);
    assert_ne!(look(&mut world, false).title, TITLE);
    assert_eq!(world.help(), Help::None);
}

/// Что включено и что уже сделано, остаётся в файле, как в Godot. Прежние файлы включали помощь сами.
#[test]
fn the_help_and_its_steps_live_in_the_world_file() {
    let mut world = yard();
    world.show_help(true);
    look(&mut world, false);
    // Сам мир о помощи молчит: у друга в сетевой игре экран свой, а мир один на двоих.
    let bare = world.save();
    assert!(bare.get("game").unwrap().get("workshop_help").is_none());
    let file = on_disk(&world);
    let reopened = |file: &Variant| {
        let mut world = GameWorld::open(LegacySave { data: file.clone() }, PLAYER).unwrap();
        world.note_guide(false);
        world.help()
    };
    assert_eq!(reopened(&file), Help::Shown);
    world.show_help(false);
    assert_eq!(reopened(&on_disk(&world)), Help::Folded);

    let mut old = on_disk(&world);
    game(&mut old).set_or_drop("workshop_help", None::<Variant>);
    game(&mut old).set("guide_latch", 3);
    assert_eq!(reopened(&old), Help::Shown, "начатая мастерская");
    game(&mut old).set("help_hidden", true);
    assert_eq!(reopened(&old), Help::Folded, "игрок её спрятал");

    // Комната давно готова, а налёт помял постройку: помощь зовёт чинить.
    let mut mended = on_disk(&world);
    game(&mut mended).set("guide_latch", 8);
    game(&mut mended).set("workshop_help", true);
    game(&mut mended).set("raid_damage", "device");
    let mut world = GameWorld::open(
        LegacySave {
            data: mended.clone(),
        },
        PLAYER,
    )
    .unwrap();
    let card = guide(&mut world);
    assert_eq!(
        (card.text.as_str(), card.detail.as_str(), card.need),
        (
            "Почини после налёта",
            "Почини: камень или хлам на устройство",
            1
        )
    );
    game(&mut mended).set("raid_damage", "section");
    let mut world = GameWorld::open(LegacySave { data: mended }, PLAYER).unwrap();
    assert_eq!(guide(&mut world).detail, "Почини участок: дождись суток");
}
