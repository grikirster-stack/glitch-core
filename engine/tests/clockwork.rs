//! Заводной котик: ходит по ленте, носит груз, ставит и копает блоки, слушается луча и не помогает ленте,
//! которую не понял.
use mur_glitch_core::{
    art::pal::SCREEN,
    beams::WHITE,
    body::center,
    canvas::{Canvas, Draw},
    catalog::{Item, Machine, Rgba, Tile},
    clockwork::{
        cards::{self, Card},
        tasks::{Solved, Task},
        Cmd, Tape, Why,
    },
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    machines::Pen,
    skills::Skills,
    terrain::Biome,
    world::{Command, Console, ConsoleOp, GameWorld, Input, Outcome, Phase, Player, STEP},
    worldgen::Cell,
};
use Cmd::*;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32, up: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1 - up,
    }
}

/// Ровный двор в небе. Посередине пульт, котик смотрит вправо, а герой стоит поодаль.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.teleport(center((HOME - 20, FLOOR - 1)));
    world.clock.time = 0.2;
    world.build(Machine::Clockwork, at(0, 0)).unwrap();
    world
}

fn ask(world: &mut GameWorld, op: ConsoleOp) -> String {
    let cell = at(0, 0);
    match world.fulfil(Command::Console { cell, op }) {
        Outcome::Words(words) => words,
        other => panic!("{other:?}"),
    }
}

fn load(world: &mut GameWorld, cmds: &[Cmd]) {
    let tape = Tape::new(cmds.iter().copied());
    assert!(tape.blocks().flaw.is_none(), "{}", tape.text());
    assert_eq!(ask(world, ConsoleOp::Load(tape.bytes())), "");
}

fn console(world: &GameWorld) -> &Console {
    let i = world.building_at(at(0, 0)).expect("пульт на месте");
    world.console(i).expect("это пульт")
}

/// Клетка котика от пульта и куда он смотрит.
fn cat(world: &GameWorld) -> (i32, i32, i32) {
    let numbers = console(world).numbers();
    let i = world.building_at(at(0, 0)).unwrap();
    let (feet, facing) = world.clockwork_cat(i).unwrap();
    if numbers[4] == 1.0 {
        let (right, down) = (feet.x() / 16.0, (feet.y() - 8.0) / 16.0);
        return (right as i32, -down as i32, facing);
    }
    (numbers[5] as i32, -numbers[6] as i32, facing)
}

fn play(world: &mut GameWorld, seconds: f64) -> Solved {
    let mut solved = Solved::default();
    for _ in 0..(seconds * 60.0) as u32 {
        world.play(Input::default());
        solved.add(world.solved);
    }
    solved
}

/// Пустить ленту и дождаться, пока котик встанет.
fn run(world: &mut GameWorld, cmds: &[Cmd]) -> Solved {
    load(world, cmds);
    assert_eq!(ask(world, ConsoleOp::Run), "");
    let mut solved = Solved::default();
    for _ in 0..600 {
        solved.add(play(world, 0.2));
        if console(world).phase != Phase::Runs {
            return solved;
        }
    }
    panic!("котик всё идёт");
}

fn put(world: &mut GameWorld, cell: Cell, stacks: &[(Item, u32)]) -> usize {
    world.build(Machine::Chest, cell).unwrap();
    let chest = world.building_at(cell).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, &(item, count)) in slots.iter_mut().zip(stacks) {
        *slot = Stack::new(item, count);
    }
    chest
}

fn count(world: &GameWorld, cell: Cell, item: Item) -> u32 {
    world.buildings[world.building_at(cell).unwrap()].count_of(item)
}

#[test]
fn the_cat_walks_as_the_tape_says_and_stops_at_a_wall() {
    let mut world = yard();
    assert_eq!(cat(&world), (1, 0, 1), "котик стоит сбоку от пульта");
    let solved = run(&mut world, &[Step, Step, Turn, Step, Step]);
    assert_eq!(console(&world).phase, Phase::Done);
    assert_eq!(cat(&world), (1, 0, -1));
    assert!(solved.has(Task::First) && solved.has(Task::ThereAndBack));
    assert!(!solved.has(Task::Beam) && !solved.has(Task::Card));

    // «Пуск» — оттуда, где стоит. Дальше стена, и встаёт он на той команде, которую не выполнил.
    world.set_tile(HOME - 1, FLOOR - 1, Tile::STONE.0);
    run(&mut world, &[Step, Step, Step]);
    assert_eq!(console(&world).phase, Phase::Stuck(Why::Wall));
    assert_eq!((console(&world).now, cat(&world)), (Some(1), (0, 0, -1)));
    assert_eq!(console(&world).cloud().unwrap(), "Не могу: стена");
    assert_eq!(
        console(&world).status(),
        "не могу: стена (команда 2 — «шаг»)"
    );

    ask(&mut world, ConsoleOp::Home);
    assert_eq!(console(&world).phase, Phase::Idle);
    play(&mut world, 0.4);
    assert_eq!(cat(&world), (1, 0, 1), "приехал к пульту");
    // Пульт повернули — котик с другой стороны, но там теперь камень: стоит у самого пульта.
    let i = world.building_at(at(0, 0)).unwrap();
    world.turn(i).unwrap();
    play(&mut world, 0.4);
    assert_eq!(cat(&world), (0, 0, -1));
}

#[test]
fn steps_ledges_and_the_leash_have_their_own_words() {
    let mut world = yard();
    for (x, height) in [(3, 1), (4, 2), (5, 2)] {
        for up in 0..height {
            world.set_tile(HOME + x, FLOOR - 1 - up, Tile::STONE.0);
        }
    }
    let solved = run(&mut world, &[Step, Up, Up, Step, Down]);
    assert_eq!(
        (console(&world).phase, cat(&world)),
        (Phase::Done, (6, 0, 1))
    );
    assert!(solved.has(Task::Stairs));

    run(&mut world, &[Up]);
    assert_eq!(console(&world).why(), Some(Why::NoStep));
    run(&mut world, &[Down]);
    assert_eq!(console(&world).why(), Some(Why::NoDrop));
    run(&mut world, &[Turn, Repeat(2), Up, End]);
    assert_eq!(
        console(&world).why(),
        Some(Why::High),
        "в два блока не залезть"
    );
    run(&mut world, &[Turn, While, Step, End, Step]);
    assert_eq!(
        (console(&world).why(), cat(&world).0),
        (Some(Why::Leash), 12)
    );

    // Яма: шагать некуда, а спрыгнуть можно не глубже трёх клеток.
    let mut world = yard();
    for down in 0..5 {
        world.set_tile(HOME + 2, FLOOR + down, Tile::AIR.0);
    }
    run(&mut world, &[Step]);
    assert_eq!(console(&world).why(), Some(Why::Cliff));
    run(&mut world, &[Down]);
    assert_eq!(console(&world).why(), Some(Why::Deep));
    world.set_tile(HOME + 2, FLOOR + 3, Tile::STONE.0);
    run(&mut world, &[Down]);
    assert_eq!(
        (console(&world).phase, cat(&world)),
        (Phase::Done, (2, -3, 1))
    );
}

#[test]
fn blocks_go_round_and_an_empty_loop_does_not_hang() {
    let mut world = yard();
    let solved = run(&mut world, &[Repeat(3), Step, Turn, Step, Turn, End]);
    assert_eq!(cat(&world), (1, 0, 1));
    assert!(solved.has(Task::Repeat));

    // Впереди свободно — «иначе», а у стены — первая ветка.
    world.set_tile(HOME + 5, FLOOR - 1, Tile::STONE.0);
    let solved = run(
        &mut world,
        &[Repeat(6), If, Turn, Else, Step, End, End, While, Step, End],
    );
    assert_eq!(console(&world).phase, Phase::Done);
    assert!(solved.has(Task::Fork) && solved.has(Task::While));
    assert_eq!(cat(&world).0, -12, "«пока» довело его до конца поводка");

    ask(&mut world, ConsoleOp::Home);
    load(&mut world, &[While, End]);
    ask(&mut world, ConsoleOp::Run);
    play(&mut world, 5.0);
    assert_eq!(
        console(&world).phase,
        Phase::Runs,
        "ждёт, пока впереди свободно"
    );
    world.set_tile(HOME + 2, FLOOR - 1, Tile::STONE.0);
    play(&mut world, 1.0);
    assert_eq!(console(&world).phase, Phase::Done);
}

#[test]
fn cargo_goes_from_chest_to_chest_and_comes_back_home() {
    let mut world = yard();
    put(&mut world, at(3, 0), &[(Item::SAND, 2), (Item::COAL, 9)]);
    put(&mut world, at(-3, 0), &[]);
    let carry = [Step, Take, Turn, Step, Step, Step, Step, Put, Turn];
    let solved = run(&mut world, &carry);
    assert_eq!(console(&world).phase, Phase::Done);
    assert!(solved.has(Task::Courier));
    assert_eq!(
        count(&world, at(-3, 0), Item::SAND),
        2,
        "взял то, что лежит первым"
    );

    // Показали уголь — песок больше не берёт.
    let words = ask(&mut world, ConsoleOp::Want(Item::COAL));
    assert_eq!(words, "В этой ячейке рюкзака пусто.");
    world.bag.slots[5] = Stack::new(Item::COAL, 1);
    let words = ask(&mut world, ConsoleOp::Want(Item::COAL));
    assert_eq!(words, "Котик берёт только: уголь.");
    ask(&mut world, ConsoleOp::Home);
    run(&mut world, &[Step, Take]);
    assert_eq!(console(&world).cargo, Stack::new(Item::COAL, 4));
    assert_eq!(count(&world, at(3, 0), Item::COAL), 5);
    run(&mut world, &[Turn, Put]);
    assert_eq!(console(&world).why(), Some(Why::Nowhere));
    ask(&mut world, ConsoleOp::Home);
    assert_eq!(
        count(&world, at(3, 0), Item::COAL),
        9,
        "груз вернулся туда, откуда взят"
    );

    run(&mut world, &[Put]);
    assert_eq!(console(&world).why(), Some(Why::Bare));
    run(&mut world, &[Take]);
    assert_eq!(console(&world).why(), Some(Why::NoBox));
    world.bag.slots[6] = Stack::new(Item::GLASS, 1);
    ask(&mut world, ConsoleOp::Want(Item::GLASS));
    run(&mut world, &[Step, Take]);
    assert_eq!(console(&world).why(), Some(Why::NoSuch));

    // Пульт забрали — груз снова в сундуке.
    ask(&mut world, ConsoleOp::Want(Item::NONE));
    ask(&mut world, ConsoleOp::Home);
    run(&mut world, &[Step, Take]);
    assert_eq!(count(&world, at(3, 0), Item::COAL), 5);
    let i = world.building_at(at(0, 0)).unwrap();
    world.pick_up(i).unwrap();
    assert_eq!(count(&world, at(3, 0), Item::COAL), 9);
}

#[test]
fn blocks_come_from_the_chest_by_the_console_and_go_there() {
    let mut world = yard();
    run(&mut world, &[Dig]);
    assert_eq!(console(&world).why(), Some(Why::NoBox));
    put(&mut world, at(-1, 0), &[(Item::COAL, 1), (Item::STONE, 3)]);
    // Лестница: поставил блок и поднялся на него.
    let solved = run(&mut world, &[Repeat(3), Place, Up, End]);
    assert_eq!(
        (console(&world).phase, cat(&world)),
        (Phase::Done, (4, 3, 1))
    );
    assert!(solved.has(Task::Fence) && solved.has(Task::Stairs));
    assert_eq!(count(&world, at(-1, 0), Item::STONE), 0);
    for up in 0..3 {
        let Cell { x, y } = at(2 + up, up);
        assert_eq!(world.cells.tile(x, y), Tile::STONE.0, "{up}");
    }
    run(&mut world, &[Place]);
    assert_eq!(console(&world).why(), Some(Why::NoBlock), "уголь не блок");

    ask(&mut world, ConsoleOp::Home);
    run(&mut world, &[Place]);
    assert_eq!(console(&world).why(), Some(Why::Busy));
    let solved = run(&mut world, &[Dig, Step]);
    assert_eq!((console(&world).phase, cat(&world).0), (Phase::Done, 2));
    assert!(!solved.has(Task::Tunnel), "одного блока для тоннеля мало");
    assert_eq!(count(&world, at(-1, 0), Item::STONE), 1);
    run(&mut world, &[Dig]);
    assert_eq!(console(&world).why(), Some(Why::Nothing));
}

#[test]
fn the_miner_goes_down_and_calls_when_the_ore_waits() {
    let mut world = yard();
    for x in HOME..HOME + 8 {
        for y in FLOOR..FLOOR + 4 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
        for y in FLOOR + 4..FLOOR + 6 {
            world.set_tile(x, y, Tile::BEDROCK.0);
        }
    }
    let chest = put(&mut world, at(-1, 0), &[]);
    world.build(Machine::Sensor, at(-2, 0)).unwrap();
    let sensor = world.building_at(at(-2, 0)).unwrap();
    for _ in 0..3 {
        world.turn(sensor).unwrap(); // «ЯЩИК»
    }
    // Под пультом и рядом со стеной: «рой» роняет котика в вырытое.
    let solved = run(&mut world, &[Repeat(3), Delve, End]);
    assert_eq!(
        (console(&world).phase, cat(&world)),
        (Phase::Done, (1, -3, 1))
    );
    assert!(solved.has(Task::Tunnel));
    let clay = world.catalog.drop(Tile::DIRT);
    assert_eq!(world.buildings[chest].count_of(clay), 3);
    let is_lit = |world: &GameWorld| {
        let device = format!("{:?}", world.beams.placed()[sensor].device);
        device.contains("open: true")
    };
    assert!(!is_lit(&world), "только что встал");
    play(&mut world, 5.5);
    assert!(is_lit(&world), "котик докопал и ждёт, что руду заберут");
    run(&mut world, &[Delve, Delve]);
    assert_eq!(
        console(&world).why(),
        Some(Why::Hard),
        "коренную породу не берёт и он"
    );

    // Сундук полон — блок остаётся на месте. Рядом с пультом теперь яма, и котик ждёт у него самого.
    ask(&mut world, ConsoleOp::Home);
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots.fill(Stack::new(Item::COAL, 99));
    world.set_tile(HOME + 1, FLOOR - 1, Tile::STONE.0);
    run(&mut world, &[Dig]);
    assert_eq!(console(&world).why(), Some(Why::Full));
    assert_eq!(world.cells.tile(HOME + 1, FLOOR - 1), Tile::STONE.0);
}

#[test]
fn paint_stays_until_the_cat_goes_home() {
    let mut world = yard();
    let solved = run(&mut world, &[Repeat(5), Paint, Step, End]);
    assert!(solved.has(Task::Paint));
    let painted = vec![(1, 0), (2, 0), (3, 0), (4, 0), (5, 0)];
    assert_eq!(console(&world).paint, painted);
    ask(&mut world, ConsoleOp::Stop);
    assert_eq!(console(&world).paint.len(), 5);
    ask(&mut world, ConsoleOp::Home);
    assert!(console(&world).paint.is_empty());
}

#[test]
fn a_beam_starts_the_cat_once_and_a_stuck_one_tries_at_once() {
    let mut world = yard();
    load(&mut world, &[Take]);
    put(&mut world, at(2, 0), &[]);
    // Луч падает на пульт сверху: огонёк с углём за рычагом.
    let (ember, lever) = (at(0, 4), at(0, 2));
    world.build(Machine::Lever, lever).unwrap();
    world.build(Machine::Ember, ember).unwrap();
    let i = world.building_at(ember).unwrap();
    world.turn(i).unwrap(); // вниз
    if let mur_glitch_core::world::Work::Ember(ember) = &mut world.buildings[i].work {
        ember.coal = 8;
    }
    let lever = world.building_at(lever).unwrap();
    play(&mut world, 1.0);
    assert_eq!(console(&world).phase, Phase::Idle, "рычаг луч не пускает");
    world.flip(lever);
    play(&mut world, 1.0);
    assert_eq!(console(&world).phase, Phase::Stuck(Why::Empty));
    let heard = |world: &mut GameWorld| {
        let mut heard = 0;
        for _ in 0..40 {
            world.play(Input::default());
            heard += world
                .ear
                .cues
                .iter()
                .filter(|cue| cue.volume == -12.0)
                .count();
        }
        heard
    };
    // Тот же отказ на том же месте второй раз не звучит, а луч, который горит дальше, не пускает.
    world.flip(lever);
    play(&mut world, 0.5);
    world.flip(lever);
    assert_eq!(heard(&mut world), 0);
    assert_eq!(console(&world).phase, Phase::Stuck(Why::Empty));

    let chest = world.building_at(at(2, 0)).unwrap();
    world.buildings[chest].chest.as_mut().unwrap().slots[0] = Stack::new(Item::SAND, 3);
    play(&mut world, 2.0);
    assert!(console(&world).cargo.is_empty(), "луч и так горел");
    world.flip(lever);
    play(&mut world, 0.5);
    world.flip(lever);
    play(&mut world, 0.4);
    assert_eq!(
        console(&world).cargo.count,
        3,
        "первую команду пробует сразу"
    );
    assert_ne!(world.beams.light().len(), 0);
    let _ = WHITE;
}

#[test]
fn a_console_from_a_file_in_a_lit_beam_waits_for_a_new_one() {
    let mut world = yard();
    load(&mut world, &[Repeat(9), Wait, End]);
    play(&mut world, 0.5);
    world.build(Machine::Ember, at(0, 4)).unwrap();
    let ember = world.building_at(at(0, 4)).unwrap();
    world.turn(ember).unwrap();
    if let mur_glitch_core::world::Work::Ember(ember) = &mut world.buildings[ember].work {
        ember.coal = 8;
    }
    play(&mut world, 2.0);
    assert_eq!(
        console(&world).phase,
        Phase::Runs,
        "луч загорелся уже при нём"
    );
    play(&mut world, 1.0);
    let file = LegacySave { data: world.save() };
    let mut again = GameWorld::open(file, PLAYER).unwrap();
    assert_eq!(
        console(&again).numbers(),
        console(&world).numbers(),
        "ленту помнит файл"
    );
    ask(&mut again, ConsoleOp::Stop);
    play(&mut again, 2.0);
    assert_eq!(console(&again).phase, Phase::Idle);
}

#[test]
fn the_cat_presses_a_plate() {
    let mut world = yard();
    world.build(Machine::Plate, at(3, 0)).unwrap();
    let plate = world.building_at(at(3, 0)).unwrap();
    let is_pressed = |world: &GameWorld| {
        let device = format!("{:?}", world.beams.placed()[plate].device);
        device.contains("open: true")
    };
    run(&mut world, &[Step]);
    assert!(!is_pressed(&world));
    run(&mut world, &[Step, Wait]);
    assert!(is_pressed(&world));
    run(&mut world, &[Step, Wait]);
    assert!(!is_pressed(&world));
}

#[test]
fn a_kick_rolls_the_ball_into_the_goal() {
    let mut world = yard();
    run(&mut world, &[Kick]);
    assert_eq!(console(&world).why(), Some(Why::NoBall));
    world.hero.teleport(center((HOME + 2, FLOOR - 1)));
    world.bag.slots[0] = Stack::new(Item::BALL, 1);
    let mut throw = Input::default();
    throw.hands.at = center((HOME + 2, FLOOR + 3));
    throw.hands.place = true;
    world.play(throw);
    world.hero.teleport(center((HOME - 20, FLOOR - 1)));
    play(&mut world, 4.0);
    let ball = world.balls.list[0].position;
    assert!((ball.x() / 16.0 - f64::from(HOME)).abs() < 5.0, "{ball:?}");
    world.balls.list[0].position = center((HOME + 2, FLOOR - 1));
    world.build(Machine::Goal, at(6, 0)).unwrap();
    let goal = world.building_at(at(6, 0)).unwrap();
    world.turn(goal).unwrap();
    world.hero.teleport(center((HOME + 9, FLOOR - 1)));
    load(&mut world, &[Kick]);
    ask(&mut world, ConsoleOp::Run);
    let mut said = Vec::new();
    let mut solved = Solved::default();
    for _ in 0..400 {
        world.play(Input::default());
        said.append(&mut world.said);
        solved.add(world.solved);
    }
    assert_eq!(said, ["Гол! Удар — заводной котик. В этих воротах уже 1."]);
    assert!(solved.has(Task::Goal));
}

#[test]
fn a_tape_with_a_loose_block_is_not_understood() {
    let mut world = yard();
    assert_eq!(
        ask(&mut world, ConsoleOp::Run),
        "Лента пуста: сначала собери команды."
    );
    assert_eq!(
        ask(&mut world, ConsoleOp::Add(0, End)),
        "«Конец» встаёт сам — вместе со своим блоком."
    );
    ask(&mut world, ConsoleOp::Add(0, Repeat(2)));
    ask(&mut world, ConsoleOp::Add(1, Step));
    ask(&mut world, ConsoleOp::Repeat(0, 5));
    assert_eq!(console(&world).tape.text(), "повтори 5, шаг, конец");
    assert_eq!(console(&world).rounds_shown(0), Some(5));
    ask(&mut world, ConsoleOp::Erase(2));
    assert_eq!(
        console(&world).tape.text(),
        "шаг",
        "заголовок и «конец» уходят вместе"
    );

    // Такую ленту оставляет только файл.
    let mut file = world.save();
    let machines = file.get_mut("machines").unwrap();
    let Variant::Array(machines) = machines else {
        panic!()
    };
    let saved = machines
        .iter_mut()
        .find(|saved| saved.text("kind", "") == "Clockwork")
        .unwrap();
    saved.set("tape", Variant::from_iter([i64::from(If.byte()), 1]));
    let mut world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    let words = ask(&mut world, ConsoleOp::Run);
    assert_eq!(
        words,
        "Не понимаю: нет «конец». У блока нет «конец»: поставь его после команд блока."
    );
    assert_eq!(console(&world).phase, Phase::Stuck(Why::Open));
    assert_eq!(cat(&world), (1, 0, 1), "и с места не трогается");
}

#[test]
fn cards_go_to_the_world_and_to_a_friend() {
    let mut world = yard();
    let tape = Tape::new([Repeat(9), If, Up, Else, Step, End, End]);
    let card = Card::new(&tape, "Мурка").unwrap();
    let code = card.code();
    assert!(code.starts_with("murcard1:"));
    let read = Card::decode(&format!("Держи карту {code} — она про лестницу")).unwrap();
    assert_eq!(read.tape, tape);
    assert!(Card::decode("murcard1:AAAA").is_err());
    assert!(Card::decode("просто слова")
        .unwrap_err()
        .starts_with("это не код карты"));

    world.sower.nick = "Рыжик".into();
    for step in 1..=9 {
        let tape = Tape::new([Repeat(step.clamp(2, 9)), Step, End]);
        ask(&mut world, ConsoleOp::Share(tape.bytes()));
    }
    assert_eq!(world.cards.len(), cards::SHARED);
    assert!(world.cards.iter().all(|card| card.by == "Рыжик"));
    let again = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    assert_eq!(again.cards, world.cards);
}

#[test]
fn the_farm_board_calls_only_for_those_who_need_a_paw() {
    let mut world = yard();
    let row = |world: &GameWorld| {
        let board = world.farm_board();
        let mut sections = board.sections.into_iter();
        let section = sections.find(|section| section.title == "ЗАВОДНЫЕ КОТИКИ")?;
        Some((
            section.note,
            section.rows[0].text.clone(),
            section.rows[0].mark,
        ))
    };
    assert_eq!(row(&world), None, "пульт без ленты на доску не идёт");
    use mur_glitch_core::world::work::Mark;
    load(&mut world, &[Step, Take]);
    let (_, text, mark) = row(&world).unwrap();
    assert_eq!(
        (text.as_str(), mark),
        ("ждёт пуска: команд на ленте — 2", Mark::Waits)
    );
    ask(&mut world, ConsoleOp::Run);
    let (note, text, mark) = row(&world).unwrap();
    assert_eq!(
        (note.as_str(), text.as_str(), mark),
        ("идут: 1", "идёт: команда 1 из 2", Mark::Works)
    );
    play(&mut world, 2.0);
    let (_, text, mark) = row(&world).unwrap();
    assert_eq!(
        (text.as_str(), mark),
        (
            "встал на команде 2 — нет сундука: поправь ленту",
            Mark::Asks
        )
    );
    put(&mut world, at(3, 0), &[]);
    run(&mut world, &[Take]);
    let (_, text, mark) = row(&world).unwrap();
    assert_eq!(
        (text.as_str(), mark),
        ("ждёт груз: сундук пуст", Mark::Waits)
    );
}

/// Глаза котика точками, ряды с третьего по пятый, и цвет значка над ним, если он есть. `time` — секунды мира.
fn face(world: &GameWorld, time: f64) -> (String, Option<Rgba>) {
    let i = world.building_at(at(0, 0)).unwrap();
    let (feet, _) = world.clockwork_cat(i).unwrap();
    let mut canvas = Canvas::default();
    Pen::new(&mut canvas, (0, 0), time).robot_eyes(world, i);
    let mut rows = [[b'.'; 7]; 3];
    for dot in &canvas.list {
        if let Draw::Rect(rect, SCREEN) = dot {
            let (x, y) = (rect.x - feet.x + 2., rect.y - feet.y + 9.);
            rows[y as usize][x as usize] = b'#';
        }
    }
    let rows = rows.map(|row| String::from_utf8(row.to_vec()).unwrap());
    canvas.clear();
    Pen::new(&mut canvas, (0, 0), time).robot_sign(world, i);
    let sign = canvas.list.last().map(|dot| match dot {
        Draw::Rect(_, color) => color.alpha(1.),
        other => panic!("{other:?}"),
    });
    (rows.join(" "), sign)
}

/// Издали видно, чем он занят: без ленты спит, ждёт — оглядывается, дошёл до конца — рад, упёрся — зажмурился.
#[test]
fn a_face_and_a_sign_tell_what_the_cat_is_up_to() {
    const OPEN: &str = "....... .#...#. .#...#.";
    const SHUT: &str = "....... ....... ##...##";
    const GLAD: &str = ".#...#. #.#.#.# .......";
    let (snore, star) = (Rgba::rgb(0.88, 0.92, 1.0), Rgba::opaque(0xFFE45C));
    let mut world = yard();
    assert_eq!(face(&world, 1.2), (SHUT.into(), Some(snore)));
    load(&mut world, &[Wait, Step]);
    assert_eq!(face(&world, 1.2), (OPEN.into(), None));
    assert_eq!(face(&world, 3.15).0, SHUT, "моргнул");

    ask(&mut world, ConsoleOp::Run);
    play(&mut world, 0.3);
    assert_eq!(face(&world, 1.2).0, "....... #...#.. #...#..");
    assert_eq!(face(&world, 0.65).0, "....... ..#...# ..#...#");
    while console(&world).phase == Phase::Runs {
        play(&mut world, STEP);
    }
    assert_eq!(face(&world, 1.2), (GLAD.into(), Some(star)));
    play(&mut world, 1.5);
    assert_eq!(face(&world, 1.2), (GLAD.into(), None));
    play(&mut world, 2.);
    assert_eq!(face(&world, 1.2), (OPEN.into(), None), "отпраздновал");

    world.set_tile(HOME + 3, FLOOR - 1, Tile::STONE.0);
    run(&mut world, &[Step, Step]);
    assert!(matches!(console(&world).phase, Phase::Stuck(_)));
    assert_eq!(face(&world, 1.2), ("#.....# .#...#. #.....#".into(), None));
}
