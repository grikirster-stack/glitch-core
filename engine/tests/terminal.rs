//! Терминалы, журнал и шкатулки теней глазами игрока. Слово в слово их сверяет
//! examples/verify_terminal.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    drops::Drop,
    godot::Variant,
    inventory::Stack,
    lore::Page,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Deed, GameWorld, Input, Player, Reply, Told, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Котик стоит у первого терминала лагеря.
fn camp(biome: Biome) -> (GameWorld, Cell) {
    let mut world = GameWorld::new(12345, biome, PLAYER);
    let first = world.land.terminals.iter();
    let first = first.filter(|terminal| terminal.chapter == Some(0));
    let cell = first.map(|terminal| terminal.cell).next().unwrap();
    stand(&mut world, cell);
    (world, cell)
}

fn stand(world: &mut GameWorld, cell: Cell) {
    world.hero.position = center((cell.x, cell.y)).offset(10.0, -3.0);
    world.hero.velocity = Vec2::default();
}

/// E держат столько секунд. Возвращает, что из этого вышло, и что сказала игра.
fn hold(world: &mut GameWorld, cell: Cell, seconds: f64) -> (Option<Reply>, Vec<String>) {
    let input = Input {
        hands: Hands {
            at: center((cell.x, cell.y)),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    };
    let (mut reply, mut said) = (None, Vec::new());
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(input);
        reply = reply.or(world.reply);
        said.append(&mut world.said);
    }
    world.play(Input::default());
    (reply, said)
}

fn told(reply: Option<Reply>) -> Told {
    match reply {
        Some(Reply::Read(_, told)) => told,
        other => panic!("терминал не прочитан: {other:?}"),
    }
}

/// Мир, в журнале которого уже столько первых страниц.
fn with_pages(world: &GameWorld, pages: std::ops::Range<i64>) -> GameWorld {
    let mut file = decode(&encode(&world.save())).unwrap();
    let mut journal = Variant::Dictionary(Default::default());
    journal.set(
        "read_chapters",
        pages.map(Variant::from).collect::<Variant>(),
    );
    file.data.set("tech", journal);
    GameWorld::open(file, PLAYER).unwrap()
}

#[test]
fn a_held_key_reads_the_diary() {
    let (mut world, cell) = camp(Biome::Meadow);
    let target = world.target(cell).unwrap();
    assert_eq!((target.cell, target.deed), (cell, Deed::Read));
    // Отпустили раньше — всё сначала.
    assert_eq!(hold(&mut world, cell, 2.0).0, None);
    assert_eq!(hold(&mut world, cell, 2.0).0, None);

    let (reply, said) = hold(&mut world, cell, 2.3);
    let page = Page::Chapter(0);
    assert_eq!(told(reply), Told::Page(page));
    assert!(world.diary.pages().eq([page]));
    let title = &world.tales().chapters[0].title;
    assert_eq!(said[0], "Задание выполнено! (1/9)");
    assert_eq!(said[1], format!("Журнал: глава «{title}» (J)"));
    assert!(said[2].starts_with("Чертёж: "), "{said:?}");
    assert_eq!(
        said[3],
        "Терминал «Старый лагерь»: глава журнала, чертёж и подарок."
    );
    assert!(said[4].starts_with("Подарок: "));
    // На его месте панель, подарок лежит у лап, а новый чертёж открыл рецепт.
    assert_eq!(world.cells.tile(cell.x, cell.y), Tile::PANEL.0);
    assert!(world.drops.list.len() >= 2);
    assert_eq!(world.team.blueprints.iter().count(), 1);
    assert!(world.land.terminals.iter().all(|other| other.cell != cell));
    assert_ne!(
        world.target(cell).map(|target| target.deed),
        Some(Deed::Read)
    );
}

#[test]
fn one_press_reads_one_terminal() {
    let (mut world, cell) = camp(Biome::Meadow);
    let beside = Cell {
        x: cell.x + 1,
        ..cell
    };
    world.land.terminals[0].cell = beside;
    let (_, said) = hold(&mut world, cell, 9.0);
    let read = said.iter().filter(|words| words.starts_with("Задание"));
    assert_eq!(read.count(), 1, "до отпускания E второй не читают");
    assert!(matches!(
        hold(&mut world, beside, 2.3).0,
        Some(Reply::Read(..))
    ));
}

#[test]
fn a_building_in_its_place_takes_the_key() {
    let (mut world, cell) = camp(Biome::Meadow);
    world.set_tile(cell.x, cell.y, Tile::AIR.0);
    world.build(Machine::Chest, cell).unwrap();
    let deed = world.target(cell).unwrap().deed;
    assert_ne!(deed, Deed::Read);
    assert!(!matches!(
        hold(&mut world, cell, 2.3).0,
        Some(Reply::Read(..))
    ));
}

#[test]
fn far_lands_give_their_letter_first() {
    let (mut world, _) = camp(Biome::Snow);
    // Игра началась не в Мурграде: писем тут нет.
    assert_eq!(world.next_letter(), None);
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    let desks: Vec<Cell> = world.land.terminals.iter().map(|desk| desk.cell).collect();
    let mut news = Vec::new();
    for (part, &cell) in desks.iter().take(3).enumerate() {
        stand(&mut world, cell);
        let (reply, said) = hold(&mut world, cell, 2.3);
        let part = part as u8;
        assert_eq!(told(reply), Told::Page(Page::Letter { land: 0, part }));
        // У глубокого терминала котика встречает ещё и дикий червь.
        let letters = said.into_iter().filter(|words| words.starts_with("Письмо"));
        news.extend(letters);
    }
    assert_eq!(
        news,
        [
            "Письмо из Снега: кусочек 1 из 3 (J)",
            "Письмо из Снега: кусочек 2 из 3 (J)",
            "Письмо из Снега — сложено! Прочитай в журнале (J)",
        ]
    );
    assert!(world.diary.is_whole(0) && world.next_letter().is_none());
    // Письмо сложено, и терминалы читают дневник.
    stand(&mut world, desks[3]);
    let next = told(hold(&mut world, desks[3], 2.3).0);
    assert!(matches!(next, Told::Page(Page::Chapter(_))));
}

#[test]
fn a_known_chapter_gives_way_to_a_new_one_and_then_to_a_note() {
    let (world, cell) = camp(Biome::Meadow);
    let mut knows = with_pages(&world, 0..5);
    stand(&mut knows, cell);
    let next = told(hold(&mut knows, cell, 2.3).0);
    assert_eq!(next, Told::Page(Page::Chapter(5)), "первую уже читали");

    let mut whole = with_pages(&world, 0..9);
    stand(&mut whole, cell);
    let (reply, said) = hold(&mut whole, cell, 2.3);
    assert_eq!(told(reply), Told::Note);
    let note = whole.diary.notes().next().unwrap().to_owned();
    assert!(said.contains(&format!("Записка: «{note}»")), "{said:?}");
    // Записка из файла — та же, без чисел, из которых её собрали.
    let file = decode(&encode(&whole.save())).unwrap();
    let again = GameWorld::open(file, PLAYER).unwrap();
    assert_eq!(again.diary, whole.diary);
    assert!(again.diary.notes().eq([note.as_str()]));
}

#[test]
fn a_shadow_box_opens_in_the_bag() {
    let (mut world, _) = camp(Biome::Meadow);
    let boxes = Stack::new(Item::BLACK_BOX, 2);
    let mut drop = Drop::new(boxes, world.hero.position);
    drop.delay = 0.0;
    world.drops.list.push(drop);
    let mut said = Vec::new();
    for _ in 0..30 {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    assert_eq!(said.len(), 2, "{said:?}");
    assert!(said[0].starts_with("Шкатулка: +2 кристалла (в рюкзак). Записка: «"));
    assert_eq!(world.bag.count_of(Item::BLACK_BOX), 0);
    assert_eq!(world.bag.count_of(Item::CRYSTAL), 4);
    assert_eq!(world.diary.notes().count(), 2);
}

#[test]
fn the_attic_keeps_one_note() {
    let (mut world, _) = camp(Biome::Meadow);
    let chest = world.land.sky_cache.as_ref().unwrap().chest;
    for told in [true, false] {
        world.open_bag(Some(chest));
        world.play(Input::default());
        let words = "Шкатулка: внутри записка для дневника (J).";
        assert_eq!(world.said.iter().any(|said| said == words), told);
        world.close_bag();
    }
    assert_eq!(world.diary.notes().count(), 1);
}
