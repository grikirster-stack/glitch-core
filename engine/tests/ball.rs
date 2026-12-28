//! Мячик, ворота, кольцо и соседи, которые с ними играют, глазами игрока. Покадрово всё это сверяет
//! examples/verify_toy.rs.
use mur_glitch_core::{
    ball::RADIUS,
    body::{center, TILE},
    catalog::{
        balance::{BALL_HEADER, BALL_MAX, GOAL_FLASH, GOAL_HOLD},
        Item, Machine, Tile,
    },
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Ball, Firework, GameWorld, Input, Omen, Player, Reply, Work, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол под пустым небом, в стороне от лагеря и домов. Котик стоит посередине.
const HERE: Cell = Cell { x: 450, y: 25 };
const HALF: i32 = 24;

/// Держат «вправо».
const RIGHT: Input = Input {
    keys: Keys {
        right: true,
        left: false,
        up: false,
        down: false,
        jump: false,
        sprint: false,
    },
    hands: Hands {
        at: Vec2 { x: 0., y: 0. },
        dig: false,
        place: false,
    },
    take: false,
    touch: false,
    points: false,
    pulse: false,
    rocket: false,
    busy: false,
};

/// Клетка над полом, столько клеток вправо от котика.
fn above(right: i32) -> Cell {
    Cell {
        x: HERE.x + right,
        ..HERE
    }
}

fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HERE.x - HALF..=HERE.x + HALF {
        for y in 0..=HERE.y {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, HERE.y + 1, Tile::STEEL.0);
    }
    (world.clock.day, world.clock.time) = (2, 0.4);
    stand(&mut world, 0);
    world
}

/// Котик стоит на полу, столько клеток вправо от середины.
fn stand(world: &mut GameWorld, right: i32) {
    let ground = f64::from(HERE.y + 1) * TILE;
    let place = Vec2::new(middle(above(right)).x(), ground - 11.01);
    world.hero.teleport(place);
    live(world, Input::default(), 0.1);
}

/// Прожить столько секунд. Ответ — что за это время сказали.
fn live(world: &mut GameWorld, input: Input, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as i32 {
        world.play(input);
        said.append(&mut world.said.clone());
    }
    said
}

fn wait(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    live(world, Input::default(), seconds)
}

fn hands(at: Vec2, dig: bool) -> Input {
    let place = !dig;
    Input {
        hands: Hands { at, dig, place },
        ..Input::default()
    }
}

/// Бросить такой мяч в эту точку.
fn throw(world: &mut GameWorld, item: Item, at: Vec2) {
    world.bag.selected = 0;
    if world.bag.selected_stack().item != item {
        world.bag.slots[0] = Stack::new(item, 9);
    }
    world.play(hands(at, false));
    world.play(Input::default());
}

/// Клавиша E, один раз.
fn touch(world: &mut GameWorld) -> Option<Reply> {
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    let reply = world.reply;
    world.play(Input::default());
    reply
}

/// Мячик, который лежит, столько точек вправо от котика.
fn lay(world: &mut GameWorld, right: f64) {
    let up = world.hero.position.offset(0., -60.);
    throw(world, Item::BALL, up);
    let ground = world.hero.position.y() + 11. - RADIUS;
    let ball = world.balls.list.last_mut().unwrap();
    ball.position = Vec2::new(world.hero.position.x() + right, ground - 1.);
    ball.velocity = Vec2::default();
    wait(world, 0.5);
}

fn ball(world: &GameWorld) -> &Ball {
    world.balls.list.last().unwrap()
}

fn count(world: &GameWorld, cell: Cell) -> i32 {
    let i = world.building_at(cell).unwrap();
    world.buildings[i].work.score().unwrap().count
}

#[test]
fn a_thrown_ball_bounces_rolls_stops_and_goes_back_into_the_bag() {
    let mut world = yard();
    let far = middle(above(6));
    throw(&mut world, Item::BALL, far);
    assert_eq!(
        (world.bag.count_of(Item::BALL), world.balls.list.len()),
        (8, 1)
    );
    let (mut bounces, mut last) = (0, ball(&world).velocity.y());
    for _ in 0..360 {
        world.play(Input::default());
        let fall = ball(&world).velocity.y();
        bounces += usize::from(last > 0. && fall < 0.);
        last = fall;
    }
    assert!(bounces >= 2, "{bounces}");
    let rests = ball(&world).clone();
    assert!(rests.grounded && rests.velocity == Vec2::default());
    assert!(rests.position.x() > world.hero.position.x() + 60. && rests.spin > 0.);

    assert_eq!(world.ball_beside(), None, "до него ещё идти");
    world.hero.position.x = rests.position.x - 12.;
    assert_eq!(touch(&mut world), Some(Reply::Caught(true)));
    assert_eq!(
        (world.bag.count_of(Item::BALL), world.balls.list.len()),
        (9, 0)
    );
}

#[test]
fn a_full_bag_leaves_the_ball_on_the_floor() {
    let mut world = yard();
    lay(&mut world, 14.);
    world.bag.slots.fill(Stack::new(Item::STONE, 50));
    assert_eq!(touch(&mut world), Some(Reply::Caught(false)));
    assert_eq!(world.balls.list.len(), 1);
}

#[test]
fn run_paw_and_head_send_the_ball_away() {
    // На бегу котик ведёт его перед собой.
    let mut world = yard();
    lay(&mut world, 24.);
    live(&mut world, RIGHT, 1.);
    assert!(ball(&world).position.x() > middle(above(5)).x());

    // Взмах бьёт туда, куда показывают.
    let mut world = yard();
    lay(&mut world, 20.);
    let at = ball(&world).position.offset(4., -4.);
    world.play(hands(at, true));
    assert!(world
        .omens
        .iter()
        .any(|omen| matches!(omen, Omen::Kicked { .. })));
    assert!(ball(&world).velocity.x() > 300.);

    // А головой подбрасывает.
    let mut world = yard();
    lay(&mut world, 60.);
    let mut said = Vec::new();
    for _ in 0..3 {
        let head = world.hero.position.offset(0., -30.);
        let ball = &mut world.balls.list[0];
        (ball.position, ball.velocity) = (head, Vec2::new(0., 50.));
        said.append(&mut wait(&mut world, 0.3));
        assert!(world.balls.list[0].velocity.y() < 0.);
    }
    assert!(said.is_empty() && ball(&world).juggles == 3, "{said:?}");
    world.balls.list[0].position.x += 40.;
    let said = wait(&mut world, 2.);
    assert_eq!(said, ["Мячик подлетел 3 раза подряд!"]);
    let up = f64::from((BALL_HEADER * BALL_HEADER / 1800.) as f32);
    assert!(up > 32., "выше котика: {up}");
}

#[test]
fn the_seventh_ball_turns_the_oldest_one_into_a_thing() {
    let mut world = yard();
    for right in 0..=BALL_MAX {
        lay(&mut world, 60. + 14. * f64::from(right));
    }
    assert_eq!(world.balls.list.len(), BALL_MAX as usize);
    let things: Vec<_> = world.drops.list.iter().map(|drop| drop.stack).collect();
    assert_eq!(things, [Stack::new(Item::BALL, 1)]);
}

#[test]
fn a_goal_counts_from_the_front_and_rolls_the_ball_back() {
    let mut world = yard();
    let goal = above(-6);
    world.build(Machine::Goal, goal).unwrap();
    throw(&mut world, Item::BALL, middle(goal));
    let (mut shots, mut said, mut cheers) = (Vec::new(), Vec::new(), 0);
    for _ in 0..90 {
        world.play(Input::default());
        shots.extend(world.fireworks.iter().copied());
        said.append(&mut world.said.clone());
        cheers += usize::from(world.hero.feats.cheered);
    }
    assert_eq!((count(&world, goal), shots.len(), cheers), (1, 1, 1));
    assert!(matches!(shots[0], Firework::Burst { at, .. } if at.y() < middle(goal).y() - 60.));
    assert!(
        said[0].starts_with("Гол!") && said[0].ends_with("В этих воротах уже 1."),
        "{said:?}"
    );
    wait(&mut world, GOAL_HOLD + 1.);
    assert!(
        ball(&world).position.x() > middle(goal).x() + 8.,
        "мячик снова на поле"
    );

    // Сзади его отбивает сетка.
    let behind = middle(goal).offset(-40., 0.);
    let ball = &mut world.balls.list[0];
    (ball.position, ball.velocity) = (behind, Vec2::new(300., -60.));
    wait(&mut world, 1.);
    assert_eq!(count(&world, goal), 1);
    assert!(self::ball(&world).position.x() < middle(goal).x());

    stand(&mut world, -5);
    let words = |world: &mut GameWorld| {
        touch(world);
        live(world, Input::default(), 0.);
        count(world, goal)
    };
    assert_eq!(words(&mut world), 0, "клавиша E обнуляет счёт");
}

#[test]
fn a_beam_passes_through_the_goal_while_it_celebrates() {
    let mut world = yard();
    let goal = above(-6);
    world.build(Machine::Goal, goal).unwrap();
    world.build(Machine::Ember, above(-8)).unwrap();
    let lamp = above(-4);
    world.build(Machine::SignalLamp, lamp).unwrap();
    wait(&mut world, 1.);
    let shines = |world: &GameWorld| {
        let i = world.building_at(lamp).unwrap();
        matches!(world.buildings[i].work, Work::Lamp(color, ..) if color != 0)
    };
    assert!(!shines(&world), "сетка луч не пускает");
    throw(&mut world, Item::BALL, middle(goal));
    wait(&mut world, 1.);
    assert!(count(&world, goal) == 1 && shines(&world));
    wait(&mut world, GOAL_FLASH);
    assert!(!shines(&world));
}

#[test]
fn a_ball_aimed_at_the_ring_falls_into_it() {
    for away in [4, 6, 9] {
        let mut world = yard();
        let hoop = above(-away);
        world.build(Machine::Hoop, hoop).unwrap();
        // Кольцо над клеткой, у щита справа. Показали чуть мимо.
        let ring = middle(hoop).offset(12.5, -38.);
        throw(&mut world, Item::BASKETBALL, ring.offset(6., 8.));
        let said = wait(&mut world, 1.5);
        assert_eq!(count(&world, hoop), 1, "за {away} клеток");
        assert!(said[0].starts_with("Попал!"), "{said:?}");
    }
}

#[test]
fn a_villager_runs_to_the_ball_and_passes_it_to_the_cat() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.4);
    let home = world.villagers[0].home;
    world.hero.teleport(home.offset(90., 0.));
    wait(&mut world, 0.2);
    lay(&mut world, -110.);
    let from = ball(&world).position;
    let mut calls = Vec::new();
    let mut is_kicked = false;
    for _ in 0..600 {
        world.play(Input::default());
        if world.villagers[0].body.swings() && !is_kicked {
            is_kicked = true;
            assert!(ball(&world).velocity.x() > 60., "к котику");
            let speech = world.villagers[0].body.speech.as_ref();
            calls.extend(speech.map(|speech| speech.text.clone()));
        }
    }
    assert!(is_kicked);
    assert_eq!(calls, ["Лови!"]);
    assert!(ball(&world).position.x() > from.x() + 40.);
}

#[test]
fn a_ball_is_saved_as_a_thing_and_kept_in_a_snapshot() {
    let mut world = yard();
    lay(&mut world, 60.);
    let at = ball(&world).position;
    let copy = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!(copy.balls.list, world.balls.list);

    let save = LegacySave { data: world.save() };
    let opened = GameWorld::open(save, PLAYER).unwrap();
    assert!(opened.balls.list.is_empty());
    let mut things = opened.drops.list.iter();
    let thing = things.find(|drop| drop.stack.item == Item::BALL).unwrap();
    assert!(thing.position.distance_to(at) < 2.);
}

#[test]
fn a_blot_rolls_with_the_ball_it_fell_on() {
    let mut world = yard();
    lay(&mut world, 80.);
    let at = ball(&world).position;
    world.bag.selected = 1;
    world.bag.slots[1] = Stack::new(Item::FEATHER, 1);
    let up = world.hero.position.offset(200., -200.);
    world.play(hands(up, false));
    world.play(Input::default());
    assert!(world.hero.is_bird());
    world.hero.teleport(at.offset(0., -50.));
    world.play(Input::default());
    world.play(Input {
        pulse: true,
        ..Input::default()
    });
    wait(&mut world, 1.);
    let place = |world: &GameWorld| {
        let blot = world.blots().next().expect("капля попала");
        blot.at.distance_to(ball(world).position)
    };
    assert!(place(&world) < RADIUS + 3.);
    // Птичка задела его на лету, и он покатился.
    world.hero.teleport(at.offset(-20., -7.));
    live(&mut world, RIGHT, 0.7);
    assert!(ball(&world).position.x() > at.x() + 40.);
    assert!(place(&world) < RADIUS + 3.);
}
