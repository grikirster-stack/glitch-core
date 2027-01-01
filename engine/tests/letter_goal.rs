//! Карточка «Сейчас» ведёт к ненайденному письму глазами игрока: когда зовёт, к какому терминалу и когда
//! молчит. Слово в слово её сверяют examples/verify_now.rs и examples/verify_knock.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::WORM_DEPTH, Machine, Tile},
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Input, Player, STEP},
    worldgen::{Cell, Terminal},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Через столько секунд карточка зовёт — и столько же ведёт того, кто стоит на месте.
const MINUTE: f64 = 61.0;

/// Утром котик прилетел в «Снег» из Мурграда.
fn snow() -> GameWorld {
    let mut world = GameWorld::new(12345, Biome::Snow, PLAYER);
    world.give_kit();
    world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    world.clock.time = 0.3;
    world
}

/// Карточка, если она о письме.
fn letter(world: &mut GameWorld) -> Option<Card> {
    world.now(false).filter(|card| card.letter.is_some())
}

/// Она же через столько секунд. Котик всё это время стоял.
fn after(world: &mut GameWorld, seconds: f64) -> Option<Card> {
    letter(world);
    world.clock.seconds += seconds;
    letter(world)
}

/// Терминал, к которому она ведёт.
fn goal(world: &GameWorld, card: &Card) -> Terminal {
    let middle = |terminal: &Terminal| center((terminal.cell.x, terminal.cell.y));
    let mut terminals = world.land.terminals.iter();
    let goal = terminals.find(|terminal| card.at == Some(middle(terminal)));
    *goal.expect("стрелка ведёт к терминалу")
}

fn is_camp(terminal: Terminal) -> bool {
    terminal.chapter.is_some_and(|chapter| chapter < 2)
}

/// Ряд травы в столбце.
fn grass(world: &GameWorld, x: i32) -> i32 {
    world.land.surface[x as usize].into()
}

/// На сколько клеток терминал ниже травы.
fn depth(world: &GameWorld, Terminal { cell, .. }: Terminal) -> i32 {
    cell.y - grass(world, cell.x)
}

fn play(world: &mut GameWorld, seconds: f64, input: Input) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(input);
    }
}

/// Подойти к терминалу и держать E, пока он не прочитан.
fn read(world: &mut GameWorld, Terminal { cell, .. }: Terminal) {
    let at = center((cell.x, cell.y));
    world.hero.teleport(at.offset(10.0, -3.0));
    let hands = Hands {
        at,
        ..Hands::default()
    };
    let hold = Input {
        hands,
        touch: true,
        ..Input::default()
    };
    play(world, 2.3, hold);
    play(world, STEP, Input::default());
    let mut left = world.land.terminals.iter();
    assert!(left.all(|terminal| terminal.cell != cell));
}

/// Котик стоит на траве.
fn stand(world: &mut GameWorld, x: i32) {
    world.hero.teleport(center((x, grass(world, x) - 1)));
}

/// Край, где оба терминала лагеря прочитаны, а котик вернулся в лагерь.
fn last_piece() -> GameWorld {
    let mut world = snow();
    for terminal in world.land.terminals.clone() {
        if is_camp(terminal) {
            read(&mut world, terminal);
        }
    }
    assert_eq!(world.diary.parts(0), 2);
    let camp = world.land.camp.x;
    stand(&mut world, camp);
    world
}

#[test]
fn the_card_leads_from_the_camp_to_the_workshop_until_the_letter_is_whole() {
    let mut world = snow();
    assert_eq!(letter(&mut world), None, "котик осматривается");
    let first = after(&mut world, MINUTE).expect("прошла минута");
    assert_eq!(first.text, "Прочитай терминал");
    assert_eq!(
        (first.title.as_str(), first.have, first.need),
        ("Письмо из Снега", 0, 3)
    );
    assert_eq!(
        first.detail,
        "Письмо Первой семёрки · над терминалом — конверт"
    );
    let terminal = goal(&world, &first);
    assert!(is_camp(terminal));
    read(&mut world, terminal);

    let second = letter(&mut world).expect("сразу к соседнему");
    let terminal = goal(&world, &second);
    assert!(is_camp(terminal) && second.have == 1);
    read(&mut world, terminal);

    let last = letter(&mut world).expect("и под землю");
    assert_eq!((last.text.as_str(), last.have), ("Найди кусочек письма", 2));
    let terminal = goal(&world, &last);
    let deep = depth(&world, terminal);
    assert!(
        !is_camp(terminal) && deep <= WORM_DEPTH,
        "мелкая ближе глубокой: {deep}"
    );
    let detail = format!("Старая мастерская под землёй, глубина {deep} · ищи конверт");
    assert_eq!(last.detail, detail);
    read(&mut world, terminal);
    assert!(world.diary.is_whole(0));
    assert_eq!(letter(&mut world), None, "письмо сложено");
    world.clock.day += 1;
    assert_eq!(after(&mut world, MINUTE), None);
}

#[test]
fn a_walking_cat_is_led_on_and_a_standing_one_is_let_go() {
    let mut world = last_piece();
    let card = after(&mut world, MINUTE).unwrap();
    let Cell { x: far, .. } = goal(&world, &card).cell;
    let mut x = world.land.camp.x;
    let side = (far - x).signum();
    for minute in 1..=4 {
        world.clock.seconds += MINUTE - 11.0;
        x += side * 20;
        stand(&mut world, x);
        let card = letter(&mut world).unwrap_or_else(|| panic!("минута {minute}: ещё идёт"));
        assert_eq!(goal(&world, &card).cell.x, far);
    }
    assert_eq!(after(&mut world, MINUTE), None, "встал");
}

#[test]
fn one_piece_is_called_for_once_a_day_and_five_days_at_most() {
    let mut world = last_piece();
    let mut days = Vec::new();
    for _ in 0..7 {
        days.push(after(&mut world, MINUTE).is_some());
        for _ in 0..3 {
            assert_eq!(after(&mut world, MINUTE), None, "сегодня уже звали");
        }
        world.clock.day += 1;
    }
    assert_eq!(days, [true, true, true, true, true, false, false]);
}

#[test]
fn a_ready_rocket_waits_for_the_letter() {
    let mut world = last_piece();
    let home = world.land.camp.x;
    let floor = grass(&world, home);
    for x in home - 40..=home + 40 {
        for y in 0..floor {
            world.set_tile(x, y, Tile::AIR.0);
        }
        for y in floor..floor + 4 {
            world.set_tile(x, y, Tile::DIRT.0);
        }
    }
    let ground = |x| Cell { x, y: floor - 1 };
    world.build(Machine::Storage, ground(home)).unwrap();
    world.build(Machine::Chest, ground(home + 1)).unwrap();
    world.set_course(Biome::Meadow);
    play(&mut world, 0.5, Input::default());
    let chest = world.building_at(ground(home + 1)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, line) in slots.iter_mut().zip(&world.voyage.cargo) {
        *slot = Stack::new(line.item, line.need);
    }
    play(&mut world, 0.5, Input::default());
    assert_eq!(world.build_rocket(), None);
    play(&mut world, 4.1, Input::default());
    world.voyage.rocket.as_mut().unwrap().fuel = 1.0;

    let board = world.now(false).unwrap();
    assert_eq!(board.text, "Садись в котолёт");
    let card = after(&mut world, MINUTE).expect("вернуться за письмом — целый рейс");
    assert!(!is_camp(goal(&world, &card)));
}

#[test]
fn a_digging_cat_is_led_to_the_workshop_beside_it() {
    let mut world = last_piece();
    let shallow = after(&mut world, MINUTE).unwrap();
    let deep = |terminal: &&Terminal| depth(&world, **terminal) > WORM_DEPTH;
    let beside = *world.land.terminals.iter().find(deep).unwrap();
    assert_ne!(goal(&world, &shallow), beside);
    let Cell { x, y } = beside.cell;
    world.hero.teleport(center((x + 8, y)));
    let card = letter(&mut world).unwrap();
    assert_eq!(goal(&world, &card), beside);
}

#[test]
fn there_is_no_letter_at_home_nor_in_a_game_that_began_elsewhere() {
    let mut home = GameWorld::new(12345, Biome::Meadow, PLAYER);
    home.clock.time = 0.3;
    assert_eq!(after(&mut home, MINUTE), None);
    let mut world = snow();
    world.voyage.visited = vec![Biome::Snow];
    assert_eq!(after(&mut world, MINUTE), None);
}
