//! Склянки, чары, «Расколдунчик», рык и чих глазами игрока. Покадрово всё это сверяет
//! examples/verify_flask.rs.
use mur_glitch_core::{
    beast::Beast,
    body::{center, TILE},
    catalog::{
        balance::{CURE_PARTS, NPC_SPELL_TIME, ROAR_TIME},
        Form, Item, Machine, Tile,
    },
    hero::Voice,
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Mood, Notice, Omen, Player, Potion, Reply, Spell, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол под пустым небом, в стороне от лагеря и домов. Котик стоит посередине и смотрит вправо.
const HERE: Cell = Cell { x: 450, y: 25 };
const HALF: i32 = 20;

/// Клетка пола, столько клеток вправо от котика.
fn floor(right: i32) -> Cell {
    Cell {
        x: HERE.x + right,
        y: HERE.y + 1,
    }
}

/// Клетка над ним.
fn above(right: i32) -> Cell {
    let Cell { x, y } = floor(right);
    Cell { x, y: y - 1 }
}

fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

fn set(world: &mut GameWorld, Cell { x, y }: Cell, tile: Tile) {
    world.set_tile(x, y, tile.0);
}

fn tile(world: &GameWorld, Cell { x, y }: Cell) -> Tile {
    Tile(world.cells.tile(x, y))
}

fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for right in -HALF..=HALF {
        for y in 0..=HERE.y {
            world.set_tile(HERE.x + right, y, Tile::AIR.0);
        }
        for deep in 0..4 {
            let Cell { x, y } = floor(right);
            world.set_tile(x, y + deep, Tile::STEEL.0);
        }
    }
    (world.clock.day, world.clock.time) = (2, 0.4);
    let ground = f64::from(floor(0).y) * TILE;
    let place = Vec2::new(middle(HERE).x(), ground - 11.01);
    world.hero.teleport(place);
    live(&mut world, 0.2);
    world
}

/// Прожить столько секунд. Ответ — что за это время случилось и что сказали о зельях.
fn live(world: &mut GameWorld, seconds: f64) -> (Vec<Omen>, Vec<Potion>) {
    let (mut omens, mut potions) = (Vec::new(), Vec::new());
    for _ in 0..(seconds / STEP).round() as i32 {
        world.play(Input::default());
        omens.append(&mut world.omens.clone());
        potions.append(&mut world.potions.clone());
    }
    (omens, potions)
}

/// Правая кнопка с этой вещью в лапе, один раз. Ответ — что сказали о зельях.
fn apply(world: &mut GameWorld, item: Item, at: Vec2) -> Vec<Potion> {
    world.bag.selected = 0;
    world.bag.slots[0] = Stack::new(item, 3);
    let hands = Hands {
        at,
        place: true,
        ..Hands::default()
    };
    world.play(Input {
        hands,
        ..Input::default()
    });
    let told = world.potions.clone();
    world.play(Input::default());
    told
}

/// Клавиша Q. Ответ — что вышло с фитилями.
fn shout(world: &mut GameWorld) -> Option<Reply> {
    world.hero.pulse = 0.;
    world.play(Input {
        pulse: true,
        ..Input::default()
    });
    let voiced = world.omens.iter().any(|omen| {
        matches!(omen, Omen::Voiced { by_hero: true, voice, .. } if Some(*voice) == world.hero.voice())
    });
    assert_eq!(voiced, world.hero.voice().is_some());
    world.reply
}

/// Превратить котика в смесь с таким телом и такой головой.
fn blend(world: &mut GameWorld, body: Form, head: Form) {
    // Первый исход: тело остаётся, а голова — от второго зелья.
    world.rig_mix(Some(0));
    let aside = world.hero.position.offset(300., -200.);
    for form in [body, head] {
        apply(world, form.potion(), aside);
    }
    world.rig_mix(None);
    let shape = &world.hero.shape;
    assert_eq!((shape.body, shape.head), (Some(body), Some(head)));
}

#[test]
fn water_thrown_from_afar_turns_lava_into_stone() {
    let mut world = yard();
    let pool = 9..=12;
    for right in pool.clone() {
        set(&mut world, floor(right), Tile::LAVA);
    }
    apply(&mut world, Item::FLASK_WATER, middle(above(10)));
    assert_eq!(
        (world.flasks.len(), world.bag.count_of(Item::FLASK_WATER)),
        (1, 2)
    );
    let (omens, _) = live(&mut world, 3.);
    let broke = |omen: &&Omen| matches!(omen, Omen::Shattered { potion: None, .. });
    assert_eq!(
        (omens.iter().filter(broke).count(), world.flasks.len()),
        (1, 0)
    );
    let stones = pool.filter(|&right| tile(&world, floor(right)) == Tile::STONE);
    assert_eq!(stones.count(), 2, "четыре порции воды — две клетки камня");
}

#[test]
fn a_flask_lands_where_the_cat_points_unless_it_is_too_far() {
    for (aim, lands) in [(9, 8.0..10.0), (18, 10.0..14.0)] {
        let mut world = yard();
        apply(&mut world, Item::FLASK_MOUSE, middle(above(aim)));
        let (omens, _) = live(&mut world, 3.1);
        let fell = omens.iter().find_map(|omen| match omen {
            Omen::Shattered { at, .. } => Some(at.x() - middle(HERE).x()),
            _ => None,
        });
        let tiles = fell.expect("разбилась") / TILE;
        assert!(lands.contains(&tiles), "{aim}: {tiles}");
    }
}

/// Житель, к которому подошёл котик.
fn visit(world: &mut GameWorld) -> (usize, Vec2) {
    let at = world.villagers[0].body.at;
    world.hero.teleport(at.offset(-20., 0.));
    live(world, 0.1);
    (0, world.villagers[0].body.at)
}

fn spell(world: &GameWorld, npc: usize) -> Option<Spell> {
    world.villagers[npc].body.spell
}

#[test]
fn a_potion_flask_turns_a_villager_into_a_beast_for_a_while() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.4);
    let (npc, at) = visit(&mut world);
    assert!(world.is_cat_aimed(at) && !world.is_cat_aimed(at.offset(0., -60.)));
    apply(&mut world, Item::FLASK_MOUSE, at);
    live(&mut world, 1.);
    let spelled = spell(&world, npc).expect("брызги попали");
    assert_eq!((spelled.body, spelled.head), (Form::Mouse, None));
    let words = world.villagers[npc].body.speech.clone().unwrap().text;
    assert!(words.contains("мышка"), "{words}");
    let (beast, place) = Beast::of_walker(&world.villagers[npc].body).unwrap();
    assert_eq!(beast.body, Form::Mouse);
    assert!(place.y > world.villagers[npc].body.at.y, "мышка ниже");

    // Второе зелье смешалось с первым, и срок начался заново.
    let at = world.villagers[npc].body.at;
    apply(&mut world, Item::FLASK_ICE, at);
    live(&mut world, 1.);
    let mixed = spell(&world, npc).unwrap();
    let halves = [Some(mixed.body), mixed.head];
    assert!(halves.contains(&Some(Form::Mouse)) && halves.contains(&Some(Form::Penguin)));
    assert!(mixed.left > spelled.left - 0.5);

    // Чары в файл не идут, а в снимке остаются.
    let copy = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!(spell(&copy, npc), Some(mixed));
    let (omens, _) = live(&mut world, NPC_SPELL_TIME);
    assert_eq!(spell(&world, npc), None);
    assert!(omens.iter().any(|omen| matches!(omen, Omen::Puff { .. })));
}

#[test]
fn shades_run_from_a_roar_and_villagers_answer_it() {
    let mut world = yard();
    blend(&mut world, Form::Mouse, Form::Lizard);
    assert_eq!(world.hero.voice(), Some(Voice::Roar));
    world.beckon(above(12), Shadow::Echo);
    live(&mut world, 2.1);
    assert_eq!(world.phantoms.len(), 1);
    world.phantoms[0].position = world.hero.position.offset(180., 0.);
    assert_eq!(shout(&mut world), None);
    assert_eq!(
        world.phantoms[0].mood,
        Mood::Flee,
        "рык слышно дальше импульса"
    );
    assert!(world.hero.roar > 0.);
    live(&mut world, ROAR_TIME + 0.2);
    assert!(world.phantoms.iter().all(|shade| shade.mood != Mood::Flee));

    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.4);
    let (npc, _) = visit(&mut world);
    blend(&mut world, Form::Mouse, Form::Lizard);
    world
        .villagers
        .iter_mut()
        .for_each(|cat| cat.body.speech = None);
    shout(&mut world);
    let speech = world.villagers[npc].body.speech.as_ref();
    assert!(speech.is_some(), "ближний житель что-то сказал");
}

#[test]
fn a_fiery_sneeze_melts_ice_and_lights_fuses_ahead() {
    let mut world = yard();
    for right in [3, -3] {
        set(&mut world, floor(right), Tile::ICE);
    }
    let charge = above(5);
    world.build(Machine::Dynamite, charge).unwrap();
    blend(&mut world, Form::Mouse, Form::Salamander);
    world.hero.facing = 1;
    assert_eq!(shout(&mut world), Some(Reply::Fused(charge)));
    assert_eq!(tile(&world, floor(3)), Tile::WATER);
    assert_eq!(tile(&world, floor(-3)), Tile::ICE, "за спиной лёд цел");
}

#[test]
fn an_icy_sneeze_freezes_water_chills_lava_and_puts_fuses_out() {
    let mut world = yard();
    set(&mut world, floor(2), Tile::WATER);
    set(&mut world, floor(4), Tile::LAVA);
    let charge = above(5);
    world.build(Machine::Dynamite, charge).unwrap();
    world.hero.facing = 1;
    blend(&mut world, Form::Mouse, Form::Salamander);
    assert_eq!(shout(&mut world), Some(Reply::Fused(charge)));
    world.hero.shape.head = Some(Form::Penguin);
    assert_eq!(shout(&mut world), Some(Reply::Snuffed(charge)));
    assert_eq!(tile(&world, floor(2)), Tile::ICE);
    assert_eq!(tile(&world, floor(4)), Tile::STONE);

    // Пруд, где хозяин развёл рыбу, не замерзает: ей нужна вода.
    let mut world = yard();
    for right in 2..=9 {
        for deep in 0..3 {
            let Cell { x, y } = floor(right);
            world.set_tile(x, y + deep, Tile::WATER.0);
        }
    }
    world.build(Machine::Rod, above(1)).unwrap();
    live(&mut world, 0.1);
    let mut waters = world.waters.list.iter_mut();
    let pond = waters.find(|water| water.lake.is_none()).expect("пруд");
    (pond.fish, pond.owner) = (4., Some(7));
    blend(&mut world, Form::Mouse, Form::Penguin);
    world.hero.facing = 1;
    shout(&mut world);
    assert_eq!(tile(&world, floor(3)), Tile::WATER);
}

#[test]
fn a_doused_cat_digs_a_rock_and_eats_the_cure() {
    let mut world = yard();
    for right in [4, 5, 6] {
        set(&mut world, floor(right), Tile::DIRT);
    }
    world.bag.slots.fill(Stack::EMPTY);
    let cure = |world: &GameWorld| world.known().cure;
    let recipe = |world: &GameWorld| {
        let lines = world.book().listed(&world.catalog, None).into_iter();
        let mut lines = lines.filter(|line| line.output(&world.catalog).0 == Item::CURE_CANDY);
        lines.next()
    };
    assert!(cure(&world).is_none() && recipe(&world).is_none());
    assert!(world.douse(Form::Penguin, "Пушок"));
    let pranked = Potion::Pranked {
        body: Form::Penguin,
        head: None,
        by: "Пушок".into(),
    };
    assert_eq!(world.potions, [pranked, Potion::Cursed(Item::CLAY)]);
    assert_eq!(cure(&world), Some(Item::CLAY));
    let line = recipe(&world).expect("рецепт открылся");
    world.bag.slots[1] = Stack::new(Item::CLAY, CURE_PARTS as u32);
    assert!(matches!(
        world.craft(line),
        Some(Notice::Made(Item::CURE_CANDY, 1, _))
    ));

    // Второй раз облили — и лап нет, а «Расколдунчик» всё равно съесть можно, куда ни покажи.
    world.rig_mix(Some(1));
    assert!(world.douse(Form::Mouse, "Пушок") && world.hero.is(Form::Mouse));
    let aside = world.hero.position.offset(300., -200.);
    let told = apply(&mut world, Item::CURE_CANDY, aside);
    assert!(told.contains(&Potion::Cured), "{told:?}");
    assert!(!world.hero.is_transformed() && cure(&world).is_none());
    assert!(recipe(&world).is_none());

    // Без чар это обычный леденец: сытому котику он ни к чему.
    let told = apply(&mut world, Item::CURE_CANDY, middle(above(1)));
    assert_eq!((told, world.bag.slots[0].count), (vec![], 3));
}

#[test]
fn a_flask_in_flight_survives_a_snapshot() {
    let mut world = yard();
    apply(&mut world, Item::FLASK_FIRE, middle(above(12)));
    live(&mut world, 0.1);
    let mut copy = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!((copy.flasks.len(), &copy.flasks), (1, &world.flasks));
    let (one, other) = (live(&mut world, 2.).0, live(&mut copy, 2.).0);
    assert_eq!(format!("{one:?}"), format!("{other:?}"));
}
