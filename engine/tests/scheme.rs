//! Тетрадь схем: призрак ведёт лапу, его строят вместе, а в мастерской схема встаёт целиком. Покадрово то же
//! сверяет examples/verify_scheme.rs.
use mur_glitch_core::{
    beams::{Device, GREEN, RED},
    body::center,
    catalog::{Item, Machine, Tile},
    chat::Mode,
    hero::Keys,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    scheme::{Draft, Page, Scheme, PAGES, PREFIX},
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save, Command, Firework, GameWorld, Guest, Input, Omen, Outcome, Pace, Player, Purse,
        Sower, Tap, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 24;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Где в этой клетке стоит котик.
fn spot(right: i32) -> Vec2 {
    Vec2::new(center((HOME + right, 0)).x(), f64::from(FLOOR * 16 - 11))
}

fn yard() -> GameWorld {
    level(GameWorld::new(4242, Biome::Meadow, PLAYER))
}

/// Утро, ровный двор в небе, рюкзак пуст.
fn level(mut world: GameWorld) -> GameWorld {
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.clock.time = 0.3;
    world.hero.teleport(spot(0));
    world.hero.facing = 1;
    world.bag.slots.fill(Stack::EMPTY);
    world
}

fn page(title: &str) -> usize {
    let mut pages = PAGES.iter();
    pages
        .position(|page| page.title == title)
        .expect("такая страница есть")
}

fn begin(world: &mut GameWorld, title: &str) -> Vec<String> {
    match world.fulfil(Command::StartGhost(Draft::Page(page(title)))) {
        Outcome::Told(words) => words,
        other => panic!("{other:?}"),
    }
}

/// Блоки схемы — в рюкзак, начиная с этой ячейки.
fn pack(world: &mut GameWorld, page: &Page, from: usize) {
    let needs = page.scheme().needs(&world.catalog);
    for (slot, (item, count)) in (from..).zip(needs) {
        world.bag.slots[slot] = Stack::new(item, count);
    }
}

fn cells(world: &GameWorld) -> Vec<Cell> {
    let ghost = world.ghost_of(0).expect("призрак стоит");
    ghost.cells.iter().map(|spot| spot.cell).collect()
}

/// Прожить столько секунд с такими руками. Что сказано и сколько блоков встало в призрак.
fn live(world: &mut GameWorld, hands: Hands, seconds: f64) -> (Vec<String>, usize) {
    let input = Input {
        hands,
        ..Input::default()
    };
    let (mut said, mut fitted) = (Vec::new(), 0);
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[input]);
        said.append(&mut world.said.clone());
        let is_fitted = |omen: &&Omen| matches!(omen, Omen::Fitted { .. });
        fitted += world.omens.iter().filter(is_fitted).count();
    }
    (said, fitted)
}

/// Подойти к клетке, нажать на неё правой кнопкой и отпустить.
fn put(world: &mut GameWorld, cell: Cell) -> (Vec<String>, usize) {
    // С дальней от схемы стороны: в клетку, где стоит котик, блок не встанет.
    world
        .hero
        .teleport(Vec2::new(center((cell.x - 2, 0)).x(), spot(0).y()));
    let hands = Hands {
        at: center((cell.x, cell.y)),
        place: true,
        ..Hands::default()
    };
    let (mut said, mut fitted) = live(world, hands, 0.1);
    let (more, late) = live(world, Hands::default(), 0.3);
    said.extend(more);
    fitted += late;
    (said, fitted)
}

#[test]
fn a_lock_built_by_the_ghost_works() {
    let mut world = yard();
    let title = "Кодовый замок";
    pack(&mut world, &PAGES[page(title)], 0);
    let words = begin(&mut world, title);
    assert_eq!(words, [format!("Призрак схемы «{title}» — рядом с тобой. Нажимай на призраки: нужный блок встанет и настроится сам!")]);
    let cells = cells(&world);
    assert_eq!(cells.len(), 9);
    let mut fitted = 0;
    // В лапе не то: нужный блок призрак берёт сам.
    for (i, &cell) in cells.iter().enumerate() {
        let (said, more) = put(&mut world, cell);
        fitted += more;
        let done = format!("Схема «{title}» собрана! Включай и пробуй.");
        assert_eq!(said.contains(&done), i == 8, "{cell:?}: {said:?}");
    }
    assert_eq!(fitted, 9);
    assert!(world.bag.slots.iter().all(Stack::is_empty), "всё встало");
    let device = |world: &GameWorld, cell| {
        let i = world.building_at(cell).expect("блок стоит");
        let placed = &world.beams.placed()[i];
        (placed.dir, placed.device)
    };
    let ember = |world: &GameWorld, cell| match device(world, cell) {
        (dir, Device::Ember { color, .. }) => (dir, color),
        other => panic!("{other:?}"),
    };
    assert_eq!(ember(&world, cells[0]), (0, RED), "светит в дверь");
    assert_eq!(ember(&world, cells[5]), (1, GREEN), "светит вниз");
    for cell in &cells[1..=2] {
        let (_, shutter) = device(&world, *cell);
        assert!(matches!(shutter, Device::Shutter { yes: true, .. }), "«ДА»");
    }

    // Замок открывают оба рычага, а не один.
    let door = cells[3];
    let is_open = |world: &GameWorld| world.cells.tile(door.x, door.y) == Tile::LIGHT_DOOR_OPEN.0;
    for (lever, opens) in [(cells[6], false), (cells[8], true), (cells[6], false)] {
        world
            .hero
            .teleport(Vec2::new(center((lever.x, 0)).x(), spot(0).y()));
        live(&mut world, Hands::default(), 0.1);
        world.play_turn(&[Input {
            touch: true,
            hands: Hands {
                at: center((lever.x, lever.y)),
                ..Hands::default()
            },
            ..Input::default()
        }]);
        live(&mut world, Hands::default(), 0.4);
        assert_eq!(is_open(&world), opens, "рычаг {lever:?}");
    }
}

#[test]
fn a_block_that_is_not_drawn_does_not_get_into_the_ghost() {
    let mut world = yard();
    world.bag.slots[0] = Stack::new(Item::PLANKS, 9);
    let words = begin(&mut world, "Мигалка");
    assert_eq!(
        words.last().unwrap(),
        "Для схемы не хватает: огонёк, цветная лампа, мигалка"
    );
    let cells = cells(&world);
    let (said, fitted) = put(&mut world, cells[0]);
    assert_eq!(
        (said, fitted),
        (
            vec!["Сюда нужен блок «Огонёк» — в рюкзаке его нет".into()],
            0
        )
    );
    // Протащили доски через весь призрак — в нём по-прежнему пусто, а рядом они встали.
    let mut hands = Hands {
        place: true,
        ..Hands::default()
    };
    world.hero.teleport(spot(cells[0].x - HOME - 2));
    for x in cells[0].x - 1..=cells[1].x {
        hands.at = center((x, cells[0].y));
        live(&mut world, hands, 0.3);
    }
    assert_eq!(world.ghost_of(0).unwrap().pending(), 3);
    assert_eq!(world.cells.tile(cells[0].x, cells[0].y), Tile::AIR.0);
    assert_ne!(world.cells.tile(cells[0].x + 1, cells[0].y), Tile::AIR.0);
    // Готовый огонёк призрак крутить не даёт.
    world.bag.slots[5] = Stack::new(Item::EMBER, 1);
    live(&mut world, Hands::default(), 0.1);
    assert_eq!(put(&mut world, cells[0]).1, 1);
    let (said, _) = put(&mut world, cells[0]);
    assert_eq!(said, ["«Огонёк» уже стоит как на схеме — крутить не нужно"]);
}

#[test]
fn friends_build_one_scheme_together() {
    let mut world = yard();
    world.sower.nick = "Мура".into();
    let guest = Guest {
        uid: 77,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Пушок".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    assert_eq!(world.join(guest), 1);
    begin(&mut world, "Мигалка");
    let cells = cells(&world);
    world.pass_turn(1);
    pack(&mut world, &PAGES[page("Мигалка")], 0);
    let own: Vec<Cell> = world
        .ghost_of(0)
        .unwrap()
        .cells
        .iter()
        .map(|spot| spot.cell)
        .collect();
    assert_eq!(own, cells, "друг видит тот же призрак");
    assert!(world.ghost_of(1).is_none());
    world.share_turn();
    let mut told = [Vec::new(), Vec::new()];
    for cell in cells {
        for (place, steps) in [(true, 6), (false, 20)] {
            for _ in 0..steps {
                world.pass_turn(1);
                world
                    .hero
                    .teleport(Vec2::new(center((cell.x - 2, 0)).x(), spot(0).y()));
                world.share_turn();
                let hands = Hands {
                    at: center((cell.x, cell.y)),
                    place,
                    ..Hands::default()
                };
                let input = Input {
                    hands,
                    ..Input::default()
                };
                world.play_turn(&[Input::default(), input]);
                for (who, told) in told.iter_mut().enumerate() {
                    world.pass_turn(who);
                    told.append(&mut world.said.clone());
                    world.share_turn();
                }
            }
        }
    }
    let ghost = world.ghost_of(0).expect("ещё гаснет");
    assert!(ghost.done.is_some() && ghost.shown() < 1.);
    let [own, friend] = told;
    assert!(
        own.contains(&"Схема «Мигалка» собрана! Включай и пробуй.".into()),
        "{own:?}"
    );
    assert!(
        friend.contains(&"Схема «Мигалка» котика Мура собрана! Включай и пробуй.".into()),
        "{friend:?}"
    );
    assert!(
        world.bag.slots.iter().all(Stack::is_empty),
        "блоки были у друга"
    );
}

#[test]
fn the_ghost_fades_after_a_firework_and_can_be_dropped() {
    let mut world = yard();
    pack(&mut world, &PAGES[page("Мигалка")], 0);
    begin(&mut world, "Мигалка");
    for cell in cells(&world) {
        put(&mut world, cell);
    }
    let bursts = |world: &GameWorld| {
        let is_burst = |f: &&Firework| matches!(f, Firework::Burst { .. });
        world.fireworks.iter().filter(is_burst).count()
    };
    assert!(world.ghost_of(0).is_some());
    live(&mut world, Hands::default(), 1.7);
    assert!(world.ghost_of(0).is_none() && bursts(&world) == 0);

    begin(&mut world, "Автодверь");
    let Outcome::Told(words) = world.fulfil(Command::DropGhost) else {
        panic!("тетрадь молчит");
    };
    assert_eq!(words, ["Призрак убран."]);
    assert!(world.ghost_of(0).is_none());
    assert_eq!(world.fulfil(Command::DropGhost), Outcome::Told(Vec::new()));
}

/// Облачко с камнем и молотком заходит на клетку над помятой постройкой. Ждёт там блока призрак — щелчок
/// его, а чинят по самой постройке.
#[test]
fn a_ghost_cell_under_the_mend_cloud_still_waits_for_its_block() {
    let mut world = yard();
    begin(&mut world, "Мигалка");
    let above = cells(&world)[0];
    let ruin = Cell {
        y: above.y + 1,
        ..above
    };
    world.set_tile(ruin.x, ruin.y, Tile::AIR.0);
    world.build(Machine::Burner, ruin).unwrap();
    world.halt(world.building_at(ruin).unwrap());
    world.hero.teleport(spot(above.x - HOME - 1));
    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::STONE, 1);

    let tap = |world: &GameWorld, cell: Cell| world.tap(center((cell.x, cell.y)), true);
    let mend = Some(Tap::Mend(ruin));
    assert_eq!((tap(&world, ruin), tap(&world, above)), (mend, None));
    world.fulfil(Command::DropGhost);
    assert_eq!(tap(&world, above), mend, "призрака нет — облачко чинит");
}

#[test]
fn a_ghost_joins_the_bench_that_is_already_there() {
    let mut world = yard();
    world.build(Machine::Bench, at(-9)).unwrap();
    live(&mut world, Hands::default(), 0.1);
    let words = begin(&mut world, "Ночная смена");
    assert_eq!(words[0], "Призрак схемы «Ночная смена» встал к твоей постройке: Верстак — ← 9 клеток. Нажимай на призраки: блоки встанут и настроятся сами!");
    let bench = world.ghost_at(at(-9)).copied().expect("верстак в призраке");
    assert_eq!(bench.item, Item::WORKBENCH);
    live(&mut world, Hands::default(), 0.2);
    let ghost = world.ghost_of(0).unwrap();
    assert!(ghost.is_by_station() && ghost.pending() == 2);
    // Верстак уже есть, и второй схеме не нужен.
    let lack = world.scheme_lack(&PAGES[page("Ночная смена")].scheme());
    let lack: Vec<Item> = lack.into_iter().map(|(item, _)| item).collect();
    assert_eq!(lack, [Item::COLLECTOR, Item::ACCUMULATOR]);
}

#[test]
fn the_workshop_puts_the_whole_scheme_at_once() {
    let mut world = level(GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 1));
    let words = begin(&mut world, "Кодовый замок");
    assert!(words.is_empty(), "о готовой скажет сам призрак: {words:?}");
    let (said, fitted) = live(&mut world, Hands::default(), 0.1);
    assert_eq!(fitted, 9);
    assert_eq!(said, ["Схема «Кодовый замок» собрана! Включай и пробуй."]);
    let i = world.building_at(cells(&world)[0]).unwrap();
    let Work::Ember(ember) = &world.buildings[i].work else {
        panic!("это огонёк");
    };
    assert!(ember.coal > 0, "огоньки с углём");

    // Кругом порода: блоки встают, где пусто, а остальные ждут, пока для них расчистят место.
    world.fulfil(Command::DropGhost);
    world.hero.teleport(spot(-20));
    for x in -40..=-9 {
        for y in FLOOR - 8..FLOOR {
            if x != -20 || y < FLOOR - 2 {
                world.set_tile(HOME + x, y, Tile::STONE.0);
            }
        }
    }
    let words = begin(&mut world, "Мигалка");
    assert_eq!(words, ["Схема «Мигалка»: встало 2 блока, ждёт 1 блок. Освободи красные клетки и нажми на призрак — блок встанет сам."]);
    let ghost = world.ghost_of(0).unwrap();
    let mut busy = ghost.cells.iter().filter(|spot| world.is_blocked(spot));
    let cell = busy.next().unwrap().cell;
    world.set_tile(cell.x, cell.y, Tile::AIR.0);
    live(&mut world, Hands::default(), 0.2);
    world.hero.teleport(center((cell.x, cell.y - 3)));
    let hands = Hands {
        at: center((cell.x, cell.y)),
        place: true,
        ..Hands::default()
    };
    let (_, fitted) = live(&mut world, hands, 0.3);
    assert_eq!(fitted, 1, "в мастерской блок даром");
}

#[test]
fn a_ghost_travels_with_a_snapshot_and_does_not_stand_in_a_house() {
    let mut world = yard();
    begin(&mut world, "Автодверь");
    live(&mut world, Hands::default(), 0.5);
    let mut copy = GameWorld::from_snapshot(&world.snapshot()).expect("снимок читается");
    assert_eq!(copy.ghost_of(0), world.ghost_of(0));
    let input = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..Input::default()
    };
    for _ in 0..60 {
        world.play_turn(&[input]);
        copy.play_turn(&[input]);
    }
    assert!(copy.snapshot() == world.snapshot(), "миры разошлись");

    world.fulfil(Command::DropGhost);
    world.hero.indoors = true;
    let words = begin(&mut world, "Автодверь");
    assert!(words[0].starts_with("В домике схему не поставить"));
    assert!(world.ghost_of(0).is_none());
}

/// Двор мастерской, где эта схема уже собрана справа от котика.
fn built(scheme: Draft) -> GameWorld {
    let mut world = yard();
    world.clock.pace = Pace::Workshop;
    world.fulfil(Command::StartGhost(scheme));
    live(&mut world, Hands::default(), 0.5);
    let ghost = world.ghost_of(0);
    assert!(ghost.is_none_or(|ghost| ghost.pending() == 0));
    world.fulfil(Command::DropGhost);
    world
}

/// Блоки схемы без подписей, по порядку клеток. Уголёк и зажжённый рычаг в чертёж не идут.
fn plain(scheme: &Scheme) -> Vec<(i32, i32, Item, i64, i64)> {
    let left = scheme.parts.iter().map(|part| part.x).min().unwrap();
    let top = scheme.parts.iter().map(|part| part.y).min().unwrap();
    let parts = scheme.parts.iter();
    let mut parts: Vec<_> = parts
        .map(|part| (part.y - top, part.x - left, part.item, part.dir, part.mode))
        .collect();
    parts.sort_by_key(|&(y, x, ..)| (y, x));
    parts
}

/// Двадцать четыре кода из каталога docs/schemes: их пишет игра на Godot.
fn catalogue() -> Vec<Scheme> {
    let file = concat!(env!("CARGO_MANIFEST_DIR"), "/../docs/schemes/README.md");
    let file = std::fs::read_to_string(file).unwrap();
    let codes = file.split(['`', '\n']);
    let codes = codes.filter(|code| code.starts_with(PREFIX) && code.len() > 40);
    codes.map(|code| Scheme::decode(code).unwrap()).collect()
}

#[test]
fn a_scheme_from_the_catalogue_is_built_and_remembered_as_it_was_drawn() {
    let schemes = catalogue();
    assert_eq!(schemes.len(), 24);
    let mut remembered = 0;
    for scheme in schemes {
        let title = &scheme.title;
        // Наш код другой, а схема из него та же.
        assert_eq!(Scheme::decode(&scheme.code()).as_ref(), Ok(&scheme));
        let (columns, rows) = scheme.size();
        let world = built(Draft::Own(scheme.clone()));
        // Запоминаем двенадцать клеток в стороны и десять вверх: больше — уже не вся схема.
        if columns > 24 || rows > 10 {
            continue;
        }
        let middle = Cell {
            x: HOME + 1 + columns / 2,
            y: FLOOR - 1,
        };
        let ours = world.capture_scheme(middle, "Мурка").unwrap();
        assert_eq!(ours.by, "Мурка");
        assert_eq!(ours.parts.len(), scheme.parts.len(), "{title}");
        for (ours, theirs) in plain(&ours).iter().zip(plain(&scheme)) {
            let place = |part: &(i32, i32, Item, i64, i64)| (part.0, part.1, part.2);
            assert_eq!(place(ours), place(&theirs), "{title}");
            // Чего в чертеже нет, то при стройке осталось как было.
            let is_same = |ours: i64, theirs: i64| theirs < 0 || ours == theirs;
            let is_set = is_same(ours.3, theirs.3) && is_same(ours.4, theirs.4);
            assert!(is_set, "{title}: {ours:?}, а надо {theirs:?}");
        }
        remembered += 1;
    }
    assert!(remembered > 12, "{remembered}");
}

#[test]
fn the_world_book_goes_with_the_world_and_keeps_room_for_everyone() {
    let mut world = yard();
    let share = |world: &mut GameWorld, by: &str, title: &str, page: usize| {
        world.sower.nick = by.into();
        let scheme = Scheme {
            title: title.into(),
            ..PAGES[page].scheme()
        };
        world.fulfil(Command::ShareScheme(scheme));
    };
    let titles = |world: &GameWorld| -> Vec<String> {
        let schemes = world.schemes.iter();
        schemes.map(|scheme| scheme.title.clone()).collect()
    };
    for number in 1..=7 {
        share(&mut world, "Мурка", &format!("Дверь {number}"), number);
    }
    // От одного котика — шесть, и уходит самая старая его схема.
    assert_eq!(
        titles(&world),
        [2, 3, 4, 5, 6, 7].map(|n| format!("Дверь {n}"))
    );
    share(&mut world, "Барсик", "Дверь 2", 0);
    share(&mut world, "Мурка", "Дверь 3", 12);
    assert_eq!(world.schemes.len(), 7, "та же схема заменилась");
    assert_eq!(world.schemes[6].parts, PAGES[12].scheme().parts);
    share(&mut world, "Барсик", "Дебил", 1);
    let last = world.schemes.last().unwrap();
    assert!(!last.title.contains("ебил"), "{}", last.title);
    assert_eq!(last.by, "Барсик");

    let file = save::encode(&world.save());
    let again = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(again.schemes, world.schemes);
}

#[test]
fn letters_hide_where_friends_speak_only_phrases() {
    use mur_glitch_core::world::{Display, ScreenOp};
    let glyph = |letter| Display::index_of(letter).unwrap();
    let board = |world: &mut GameWorld| {
        for (right, letter) in (3..).zip("МУР♥".chars()) {
            world.build(Machine::Screen, at(right)).unwrap();
            assert!(world.edit_screen(at(right), ScreenOp::Character(glyph(letter))));
        }
    };
    let shown = |world: &GameWorld| -> Vec<Option<char>> {
        let screens = world.displays(at(3)).into_iter();
        screens.map(|screen| screen.letter()).collect()
    };
    let mut world = yard();
    board(&mut world);
    assert_eq!(shown(&world), "МУР♥".chars().map(Some).collect::<Vec<_>>());
    world.open_to_friends(Mode::Phrases);
    // Слова пропали, а рисунок остался. В чертёж они тоже не попадут.
    assert_eq!(shown(&world), [Some(' '), Some(' '), Some(' '), Some('♥')]);
    let scheme = world.capture_scheme(at(4), "Мурка").unwrap();
    assert_eq!(scheme.parts[0].dir, 0);
    assert_ne!(scheme.parts[3].dir, 0);
    let is_written = world.edit_screen(at(3), ScreenOp::Character(glyph('Я')));
    assert!(!is_written && world.said.last().unwrap().contains("только готовые фразы"));

    // Одному игроку его слова никто не меняет, а друзьям грубых не покажем.
    let mut world = yard();
    for (right, letter) in (3..).zip("ДЕБИЛ".chars()) {
        world.build(Machine::Screen, at(right)).unwrap();
        world.edit_screen(at(right), ScreenOp::Character(glyph(letter)));
    }
    assert_eq!(shown(&world), "ДЕБИЛ".chars().map(Some).collect::<Vec<_>>());
    world.open_to_friends(Mode::Text);
    assert_eq!(shown(&world), "МЯУ!!".chars().map(Some).collect::<Vec<_>>());
}
