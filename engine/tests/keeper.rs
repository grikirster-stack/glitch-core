//! Сосед мира (docs/adr/0009-living-universe.md): чинит свои постройки, возвращает котикам их вещи, здоровается, отвечает на
//! готовые фразы и одинаково живёт у хозяина мира, у гостя и после записи. Шаг в шаг с игрой его сверяют
//! tools/keeper_reference.gd и examples/verify_keeper.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::NIGHT_END, Item, Tile},
    chat::{Mode, PHRASES},
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::{Biome, HEIGHT},
    world::{
        save::{decode, encode},
        Command, GameWorld, Input, KeeperDuty, Notice, Outcome, Player, Slot,
    },
    worldgen::Cell,
};

#[path = "keeper/head.rs"]
mod head;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Поляна Попрыгуна: он держит беседку и батут.
const GLADE: &str = include_str!("../../worlds/keeper_glade.json");
const NAME: &str = "Попрыгун";

/// Поляна, где сосед уже поставил по рисункам файла и беседку, и батут, а в сундуке у него остался запас. Котик — у таблички.
/// Последнее — стекло крыши.
fn glade() -> (GameWorld, Cell, Vec<(i32, i32)>) {
    let (mut world, post) = meadow(GLADE);
    let old = glass(&world);
    live(&mut world, 120);
    let keeper = world.keeper().unwrap();
    assert_eq!((keeper.duty, &keeper.asks[..]), (KeeperDuty::Home, &[][..]));
    let mut roof = glass(&world);
    roof.retain(|cell| !old.contains(cell));
    assert_eq!(roof.len(), 14, "крыша из стекла");
    let stock = [(Item::GLASS, 24), (Item::LOG, 16), (Item::STONE, 24)];
    let slots = &mut chest_of(&mut world, post).slots;
    slots.fill(Stack::EMPTY);
    for (slot, (item, count)) in slots.iter_mut().zip(stock) {
        *slot = Stack::new(item, count);
    }
    world.sower.nick = "Пушок".into();
    world.hero.position = center((post.x - 1, post.y));
    (world, post, roof)
}

/// Луг без построек: в файле мира они уже есть, а поставит их сосед. Котика рядом нет.
fn meadow(pack: &str) -> (GameWorld, Cell) {
    let mut tree = GameWorld::new(31337, Biome::Meadow, PLAYER).save();
    let x = 346;
    let world = tree.get("world").unwrap();
    let Some(Variant::PackedInt32Array(surface)) = world.get("surface") else {
        panic!("нет высот земли");
    };
    let post = Cell {
        x,
        y: surface[x as usize] - 1,
    };
    let chest = Cell { x: x + 1, ..post };
    let machine = |kind: &str, cell: Cell| {
        let mut machine = Variant::Nil;
        machine.set("kind", kind);
        machine.set("cell", cell);
        machine.set("permanent", true);
        machine
    };
    let mut machines = tree.list("machines").to_vec();
    machines.extend([machine("KeeperPost", post), machine("Chest", chest)]);
    tree.set("machines", Variant::Array(machines));
    tree.set("world_pack", pack);
    // Как он отозвался на стук, котик уже слышал: об этом — tests/named.rs.
    let known: Variant = [Variant::from_iter([0, 3])].into_iter().collect();
    let mut game = tree.get("game").cloned().unwrap();
    game.set("named", known);
    tree.set("game", game);
    let mut world = GameWorld::open(decode(&encode(&tree)).unwrap(), PLAYER).unwrap();
    let stock = [
        (Item::GLASS, 14),
        (Item::LOG, 8),
        (Item::STONE, 13),
        (Item::RUBBER, 7),
    ];
    let slots = &mut chest_of(&mut world, post).slots;
    for (slot, (item, count)) in slots.iter_mut().zip(stock) {
        *slot = Stack::new(item, count);
    }
    (world, post)
}

fn chest_of(world: &mut GameWorld, post: Cell) -> &mut mur_glitch_core::world::Chest {
    let cell = Cell {
        x: post.x + 1,
        ..post
    };
    let i = world.building_at(cell).expect("сундук на месте");
    world.buildings[i].chest.as_mut().unwrap()
}

fn stock_of(world: &mut GameWorld, post: Cell, item: Item) -> u32 {
    let slots = chest_of(world, post).slots.iter();
    let same = slots.filter(|slot| slot.item == item);
    same.map(|slot| slot.count).sum()
}

/// Прожить столько секунд. Ответ — что сосед за это время написал в чат.
fn live(world: &mut GameWorld, seconds: u32) -> Vec<String> {
    let mut lines = Vec::new();
    for _ in 0..seconds * 60 {
        world.play(Input::default());
        let (keeper, charter) = (world.keeper().unwrap(), world.charter().unwrap());
        if keeper.voice().writes {
            lines.push(keeper.voice().words(charter));
        }
    }
    lines
}

/// Всё стекло там, где стоит беседка.
fn glass(world: &GameWorld) -> Vec<(i32, i32)> {
    let cells = (0..HEIGHT as i32).flat_map(|y| (350..370).map(move |x| (x, y)));
    let glass = cells.filter(|&(x, y)| Tile(world.cells.tile(x, y)) == Tile::GLASS);
    glass.collect()
}

/// Цела ли крыша.
fn is_whole(world: &GameWorld, roof: &[(i32, i32)]) -> bool {
    let glass = glass(world);
    roof.iter().all(|cell| glass.contains(cell))
}

fn dig(world: &mut GameWorld, cells: &[(i32, i32)]) {
    for &(x, y) in cells {
        world.set_tile(x, y, Tile::AIR.0);
    }
}

/// Прожить рассвет.
fn dawn(world: &mut GameWorld) {
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 1e-6;
    world.play(Input::default());
    assert_eq!(world.clock.day, day + 1);
}

fn phrase(words: &str) -> usize {
    PHRASES.iter().position(|&known| known == words).unwrap()
}

#[test]
fn he_mends_his_gazebo_and_the_chronicle_remembers_it() {
    let (mut world, post, roof) = glade();
    let before = world.keeper().unwrap().tally;
    dig(&mut world, &roof[..3]);
    live(&mut world, 30);
    assert!(is_whole(&world, &roof), "дырки заделаны");
    let keeper = world.keeper().unwrap();
    assert_eq!(keeper.duty, KeeperDuty::Home);
    assert_eq!(keeper.tally.fixed, before.fixed + 3);
    assert_eq!(stock_of(&mut world, post, Item::GLASS), 21);

    // Чужой блок на своей клетке он уносит в сундук и ставит нужный.
    let (x, y) = roof[5];
    world.set_tile(x, y, Tile::STONE.0);
    live(&mut world, 30);
    assert!(is_whole(&world, &roof));
    assert_eq!(world.keeper().unwrap().tally.tidied, before.tidied + 1);
    assert_eq!(stock_of(&mut world, post, Item::STONE), 25);

    dawn(&mut world);
    let pages: Vec<_> = world.chronicle.pages(NAME, false).collect();
    let (_, events) = &pages[pages.len() - 1];
    let about = events.iter().find(|line| line.contains(NAME));
    let all = (before.fixed + 4).to_string();
    assert!(about.is_some_and(|line| line.contains(&all)), "{events:?}");
}

#[test]
fn without_blocks_he_asks_for_them_and_a_gift_gets_into_the_chronicle() {
    let (mut world, post, roof) = glade();
    chest_of(&mut world, post).slots.fill(Stack::EMPTY);
    dig(&mut world, &roof[..2]);
    live(&mut world, 10);
    let keeper = world.keeper().unwrap();
    assert_eq!(keeper.duty, KeeperDuty::Waits);
    assert_eq!(keeper.asks, [(Item::GLASS, 2)]);
    let plate = world.keeper_plate().unwrap();
    assert_eq!(plate, "Попрыгун ждёт: Стекло ×2 — в сундук рядом");

    let chest = Cell {
        x: post.x + 1,
        ..post
    };
    assert_eq!(world.gifts_to_keeper(), 0);
    world.fulfil(Command::OpenBag(Some(chest)));
    world.bag.slots[0] = Stack::new(Item::GLASS, 2);
    world.fulfil(Command::Quick(Slot::Bag(0)));
    world.fulfil(Command::CloseBag);
    live(&mut world, 30);
    assert_eq!(world.gifts_to_keeper(), 2);
    assert!(is_whole(&world, &roof));
    assert!(world.keeper().unwrap().asks.is_empty());
    let pages: Vec<_> = world.chronicle.pages(NAME, false).collect();
    let (_, events) = &pages[0];
    assert!(
        events.iter().any(|line| line.contains("Пушок")),
        "{events:?}"
    );
}

#[test]
fn a_cat_takes_back_his_own_and_nothing_else() {
    let (mut world, post, _) = glade();
    let chest = Cell {
        x: post.x + 1,
        ..post
    };
    world.fulfil(Command::OpenBag(Some(chest)));
    assert!(world.opens_keeper_chest() && world.opens_foreign());
    let grab = Command::Click {
        slot: Slot::Chest(0),
        second: false,
    };
    let locked = Outcome::Notice(Some(Notice::Locked));
    assert_eq!(world.fulfil(grab.clone()), locked);
    assert_eq!(world.fulfil(Command::Quick(Slot::Chest(0))), locked);

    let give = |world: &mut GameWorld| {
        world.bag.slots[0] = Stack::new(Item::APPLE, 5);
        world.fulfil(Command::Quick(Slot::Bag(0)));
        assert!(world.bag.slots[0].is_empty());
    };
    give(&mut world);
    assert_eq!(world.own_in_keeper_chest(), [(Item::APPLE, 5)]);
    assert_eq!(world.own_in_slots()[..4], [0, 0, 0, 5]);
    // Своё возвращает кнопка, а не лапа.
    let click = Command::Quick(Slot::Chest(3));
    assert_eq!(world.fulfil(click), locked);
    let Outcome::Words(words) = world.fulfil(Command::EmptyChest) else {
        panic!("сосед промолчал");
    };
    assert!(words.starts_with("Твоё из сундука соседа: "), "{words}");
    assert_eq!(world.bag.count_of(Item::APPLE), 5);
    assert_eq!(world.own_in_slots(), [0; 24]);
    let Outcome::Words(words) = world.fulfil(Command::EmptyChest) else {
        panic!("сосед промолчал");
    };
    assert!(words.starts_with("Твоего тут нет"), "{words}");
    assert_eq!(stock_of(&mut world, post, Item::GLASS), 24);

    // Не забрал — сосед выставит к табличке то, что ему не пригодится.
    world.bag.slots.fill(Stack::EMPTY);
    give(&mut world);
    world.fulfil(Command::CloseBag);
    world.hero.position = center((post.x - 30, post.y - 20));
    world.hero.flying = true;
    live(&mut world, 25);
    assert!(world.own_in_keeper_chest().is_empty());
    let mut drops = world.drops.list.iter();
    let apples = drops.find(|drop| drop.stack.item == Item::APPLE).unwrap();
    assert_eq!(apples.stack.count, 5);
    let away = apples.position.distance_to(center((post.x, post.y)));
    assert!(away < 40., "{away}");
}

#[test]
fn he_greets_a_cat_by_name_once_and_answers_ready_phrases() {
    let (mut world, post, _) = glade();
    let hello = "Привет, Пушок! Я Попрыгун. Батут — мой, прыгай сколько хочешь.";
    assert_eq!(live(&mut world, 60), [hello]);
    world.keeper_hears(phrase("Спасибо!"));
    assert_eq!(live(&mut world, 1), [""; 0], "ответ он ещё набирает");
    assert_eq!(live(&mut world, 2), ["Мяу!"]);
    // Издалека не слышно.
    live(&mut world, 10);
    world.hero.position = center((post.x - 60, post.y - 40));
    world.keeper_hears(phrase("Спасибо!"));
    assert_eq!(live(&mut world, 3), [""; 0]);
}

#[test]
fn he_answers_in_a_shared_world_when_the_chat_is_on() {
    for (mode, answers) in [(Mode::Phrases, 1), (Mode::Off, 0)] {
        let (mut world, ..) = glade();
        world.open_to_friends(mode);
        world.keeper_hears(phrase("Где ты?"));
        let said = live(&mut world, 3);
        let said = said.iter().filter(|line| *line == "Я тут!").count();
        assert_eq!(said, answers, "{mode:?}");
        // Облачко видно и без чата.
        let words = world
            .keeper()
            .unwrap()
            .voice()
            .words(world.charter().unwrap());
        assert_eq!(words, "Я тут!");
    }
}

#[test]
fn he_lives_one_life_at_the_host_at_a_guest_and_after_a_save() {
    let (mut world, post, roof) = glade();
    dig(&mut world, &roof[..6]);
    let mut duties = Vec::new();
    for _ in 0..8 {
        live(&mut world, 1);
        duties.push(world.keeper().unwrap().duty);
        let mut guest = GameWorld::from_snapshot(&world.snapshot()).unwrap();
        assert_eq!(live(&mut guest, 1), live(&mut world, 1));
        assert_eq!(guest.digest(), world.digest());

        // Записали посреди дела: блоки из сумки снова в сундуке, ни один не пропал, и работу он закончит.
        let saved = decode(&encode(&world.save())).unwrap();
        let mut opened = GameWorld::open(saved, PLAYER).unwrap();
        live(&mut opened, 20);
        assert!(is_whole(&opened, &roof), "{duties:?}");
        assert_eq!(stock_of(&mut opened, post, Item::GLASS), 24 - 6);
    }
    for duty in [KeeperDuty::Goes, KeeperDuty::Works, KeeperDuty::Returns] {
        assert!(duties.contains(&duty), "{duties:?}");
    }
    assert!(is_whole(&world, &roof));
}
