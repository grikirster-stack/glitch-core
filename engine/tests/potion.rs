//! Зелья котла глазами игрока. Покадрово всё это сверяет examples/verify_potion.rs, а рисунок зверей —
//! examples/verify_nap.rs.
use mur_glitch_core::{
    beast::{Beast, Stance},
    body::{Space, TILE},
    cat::Gait,
    catalog::{
        balance::{POTION_TIME, SQUIRREL_CLIMB},
        Form, Item, Tile,
    },
    hero::{Keys, Side, Voice},
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{blend_name, save, GameWorld, Input, Player, Potion, STEP},
    worldgen::PlantKind,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол под пустым небом, котик — посередине.
const LEFT: i32 = 100;
const MIDDLE: i32 = LEFT + 40;
const FLOOR: i32 = 60;
/// Зелья по местам в быстром ряду.
const SHELF: [(Item, Form); 8] = [
    (Item::MOUSE_POTION, Form::Mouse),
    (Item::FIRE_POTION, Form::Salamander),
    (Item::ICE_POTION, Form::Penguin),
    (Item::MOUNTAIN_POTION, Form::Mole),
    (Item::MUSHROOM_POTION, Form::Snail),
    (Item::CITY_POTION, Form::Ball),
    (Item::FOREST_POTION, Form::Squirrel),
    (Item::SAND_POTION, Form::Lizard),
];
const NOTHING: Keys = Keys {
    left: false,
    right: false,
    up: false,
    down: false,
    jump: false,
    sprint: false,
};
const RIGHT: Keys = Keys {
    right: true,
    ..NOTHING
};
const DOWN: Keys = Keys {
    down: true,
    ..NOTHING
};
const JUMP: Keys = Keys {
    jump: true,
    ..NOTHING
};

/// Площадка и все зелья в рюкзаке.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    for x in LEFT..LEFT + 80 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        fill(&mut world, (x, x), (FLOOR, FLOOR + 30), Tile::STEEL);
    }
    (world.clock.day, world.clock.time) = (2, 0.4);
    stock(&mut world);
    let floor = f64::from(FLOOR) * TILE - 11.01;
    let middle = f64::from(MIDDLE) * TILE + 8.;
    world.hero.teleport(Vec2::new(middle, floor));
    live(&mut world, NOTHING, 0.2);
    world
}

fn stock(world: &mut GameWorld) {
    for (slot, (item, _)) in SHELF.into_iter().enumerate() {
        world.bag.slots[slot] = Stack::new(item, 5);
    }
}

/// Прямоугольник клеток вместе с краями.
fn fill(world: &mut GameWorld, (left, right): (i32, i32), (top, bottom): (i32, i32), tile: Tile) {
    for x in left..=right {
        for y in top..=bottom {
            world.set_tile(x, y, tile.0);
        }
    }
}

fn live(world: &mut GameWorld, keys: Keys, seconds: f64) -> Vec<Potion> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as i32 {
        world.play(Input {
            keys,
            ..Input::default()
        });
        told.append(&mut world.potions.clone());
    }
    told
}

/// Выпить зелье этого зверя: одно нажатие правой кнопки.
fn drink(world: &mut GameWorld, form: Form) -> Vec<Potion> {
    let slot = SHELF.iter().position(|row| row.1 == form).unwrap();
    world.bag.selected = slot;
    let aside = world.hero.position.offset(300., -200.);
    let hands = Hands {
        at: aside,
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

fn space(world: &GameWorld) -> Space<'_> {
    Space {
        catalog: &world.catalog,
        tiles: world.cells.tiles(),
    }
}

/// На сколько клеток ступни выше пола.
fn height(world: &GameWorld) -> f64 {
    let feet = world.hero.position.y() + world.hero.size().y() * 0.5;
    f64::from(FLOOR) - feet / TILE
}

#[test]
fn a_potion_turns_the_cat_for_half_a_minute() {
    for (item, form) in SHELF {
        let mut world = yard();
        assert_eq!(drink(&mut world, form), [Potion::Drunk(form)]);
        assert!(world.hero.is(form) && world.hero.is_transformed());
        assert_eq!(world.bag.count_of(item), 4);
        let told = live(&mut world, NOTHING, POTION_TIME - 0.1);
        assert!(!told.contains(&Potion::Over(form)), "{form:?} рано");
        let told = live(&mut world, NOTHING, 0.2);
        assert!(told.contains(&Potion::Over(form)), "{form:?} поздно");
        assert!(!world.hero.is_transformed());
        assert_eq!(world.hero.hp, world.traits.max_hp, "{form:?} ушибся");
    }
}

#[test]
fn one_press_drinks_one_potion() {
    let mut world = yard();
    world.bag.selected = 0;
    let held = Input {
        hands: Hands {
            place: true,
            ..Hands::default()
        },
        ..Input::default()
    };
    for _ in 0..90 {
        world.play(held);
    }
    assert_eq!(world.bag.count_of(Item::MOUSE_POTION), 4);
    // Отпустил и нажал снова: то же зелье уже действует и остаётся в рюкзаке.
    world.play(Input::default());
    assert_eq!(drink(&mut world, Form::Mouse), [Potion::Same(Form::Mouse)]);
    assert_eq!(world.bag.count_of(Item::MOUSE_POTION), 4);
}

#[test]
fn a_mouse_waits_in_its_burrow_for_room_to_grow() {
    let mut world = yard();
    // Нора в клетку высотой.
    let burrow = (MIDDLE + 2, MIDDLE + 12);
    fill(&mut world, burrow, (FLOOR - 6, FLOOR - 2), Tile::STEEL);
    live(&mut world, RIGHT, 1.);
    let cat = world.hero.position.x();
    assert!(cat < f64::from(burrow.0) * TILE, "котику туда не войти");
    drink(&mut world, Form::Mouse);
    assert!(world.hero.is_unseen());
    live(&mut world, RIGHT, 0.4);
    assert!(world.hero.position.x() > f64::from(burrow.0) * TILE);

    world.hero.shape.left = 0.05;
    let told = live(&mut world, NOTHING, 1.);
    assert_eq!(told, [Potion::Stuck(Form::Mouse)], "говорит один раз");
    assert!(world.hero.is(Form::Mouse) && !world.hero.is_unseen());
    let left = Keys {
        left: true,
        ..NOTHING
    };
    let feet = height(&world);
    let told = live(&mut world, left, 1.);
    assert_eq!(told, [Potion::Over(Form::Mouse)]);
    assert!((height(&world) - feet).abs() < 0.01, "ступни на месте");
}

#[test]
fn lava_and_water_belong_to_their_beasts() {
    for (form, tile) in [(Form::Salamander, Tile::LAVA), (Form::Penguin, Tile::WATER)] {
        let mut world = yard();
        let pool = (MIDDLE - 3, MIDDLE + 3);
        drink(&mut world, form);
        fill(&mut world, pool, (FLOOR, FLOOR + 8), tile);
        // Глубоко на дне, дольше, чем котику хватило бы воздуха.
        let bottom = f64::from(FLOOR + 8) * TILE;
        world
            .hero
            .teleport(Vec2::new(world.hero.position.x(), bottom));
        live(&mut world, DOWN, 14.);
        assert_eq!(world.hero.hp, world.traits.max_hp, "{form:?}");
        assert!(space(&world).tile_at(world.hero.position) == tile);

        // Срок вышел на дне: зверь всплывает сам, хоть и держат «вниз», и пока не обожжётся.
        world.hero.shape.left = 0.05;
        let told = live(&mut world, DOWN, 0.5);
        assert_eq!(told, [Potion::Stuck(form)]);
        assert!(world.hero.position.y() < bottom - 10.);
        let ashore = Keys {
            right: true,
            ..JUMP
        };
        let told = live(&mut world, ashore, 8.);
        assert!(told.contains(&Potion::Over(form)), "{form:?} не выбрался");
        assert_eq!(world.hero.hp, world.traits.max_hp);
    }
}

#[test]
fn a_mole_and_a_lizard_smell_through_stone() {
    for (form, rock) in [
        (Form::Mole, Tile::CRYSTAL_ORE),
        (Form::Lizard, Tile::FOSSIL),
    ] {
        let mut world = yard();
        world.explored.fill(0);
        let vein = (MIDDLE - 3, MIDDLE + 3);
        fill(&mut world, vein, (FLOOR + 4, FLOOR + 4), rock);
        // Принюхивается он сразу, со следующего шага.
        drink(&mut world, form);
        let sparks = world.potions.iter();
        let sparks = sparks.filter(|told| matches!(told, Potion::Smelled(..)));
        assert_eq!(sparks.count(), 4, "искорки не над каждой клеткой");
        let row = (FLOOR + 4) as usize * mur_glitch_core::terrain::WIDTH;
        let seen = |x: i32| world.explored[row + x as usize] > 0;
        assert!((vein.0..=vein.1).all(seen));
        assert!(!seen(vein.1 + 1), "камень рядом остаётся тёмным");
        world.hero.shape.left = 0.05;
        let told = live(&mut world, NOTHING, 0.2);
        assert_eq!(told, [Potion::Over(form), Potion::Found(form, 7)]);
    }
}

#[test]
fn a_snail_crawls_up_the_wall_and_along_the_ceiling() {
    let mut world = yard();
    fill(
        &mut world,
        (MIDDLE + 2, MIDDLE + 2),
        (FLOOR - 8, FLOOR - 1),
        Tile::STEEL,
    );
    fill(
        &mut world,
        (MIDDLE - 12, MIDDLE + 2),
        (FLOOR - 8, FLOOR - 8),
        Tile::STEEL,
    );
    drink(&mut world, Form::Snail);
    live(&mut world, RIGHT, 1.);
    assert_eq!(world.hero.clings(&space(&world)), Side::Wall(1));
    let gait = Gait::default();
    let beast = Beast::of(&world.hero, &space(&world), &gait).unwrap();
    assert_eq!(beast.stance, Stance::Clings(Side::Wall(1), true));
    assert!(beast.shadow().is_none(), "на стене тени нет");
    live(&mut world, RIGHT, 3.);
    assert_eq!(world.hero.clings(&space(&world)), Side::Ceiling);
    let corner = world.hero.position.x();
    let left = Keys {
        left: true,
        ..NOTHING
    };
    live(&mut world, left, 1.);
    assert_eq!(world.hero.clings(&space(&world)), Side::Ceiling);
    assert!(world.hero.position.x() < corner - 3. * TILE);

    // «Вниз» — отцепиться: домик смягчает падение с любой высоты.
    live(&mut world, DOWN, 1.);
    assert!(world.hero.on_ground);
    assert_eq!(world.hero.hp, world.traits.max_hp);
}

#[test]
fn a_ball_hops_by_itself_and_rolls_on_down() {
    let mut world = yard();
    drink(&mut world, Form::Ball);
    let mut top = |keys| {
        let mut top: f64 = 0.;
        for _ in 0..180 {
            live(&mut world, keys, STEP);
            top = top.max(height(&world));
        }
        top
    };
    let (alone, held) = (top(NOTHING), top(JUMP));
    assert!(alone > 0.8 && held > alone * 2., "{alone} и {held}");
    live(&mut world, DOWN, 3.);
    assert!(world.hero.on_ground, "катится");
    let roll = world.hero.bounce().roll;
    let along = Keys {
        right: true,
        ..DOWN
    };
    live(&mut world, along, 0.1);
    assert!(world.hero.on_ground && world.hero.bounce().roll != roll);
}

#[test]
fn a_squirrel_climbs_a_fir_and_sees_its_cones() {
    let mut world = GameWorld::new(31337, Biome::Forest, PLAYER);
    stock(&mut world);
    let seconds = world.clock.seconds;
    let is_fir = |plant: &&mur_glitch_core::world::Plant| {
        plant.kind == PlantKind::Spruce && plant.is_grown(seconds)
    };
    let root = world.plants.iter().find(is_fir).unwrap().root;
    world.hero.teleport(root.offset(0., -12.));
    live(&mut world, NOTHING, 0.3);
    drink(&mut world, Form::Squirrel);
    assert!(world.squirrel_marks().count() > 0, "ни одной метки");
    let up = Keys {
        up: true,
        ..NOTHING
    };
    live(&mut world, up, 0.5);
    assert!(world.hero.is_on_trunk());
    let climbed = root.y() - world.hero.position.y() - 12.;
    assert!((climbed - SQUIRREL_CLIMB * 0.5).abs() < 10., "{climbed}");
    let still = world.hero.position;
    live(&mut world, NOTHING, 1.);
    assert_eq!(world.hero.position, still, "держится");
    world.hero.shape.left = 0.05;
    live(&mut world, NOTHING, 3.);
    assert!(world.hero.on_ground && world.squirrel_marks().count() == 0);
    assert_eq!(world.hero.hp, world.traits.max_hp, "сел мягко");
}

#[test]
fn a_lizard_swims_through_sand_and_stops_at_stone() {
    let mut world = yard();
    let dune = (MIDDLE - 6, MIDDLE + 6);
    fill(&mut world, dune, (FLOOR, FLOOR + 5), Tile::SAND);
    drink(&mut world, Form::Lizard);
    live(&mut world, DOWN, 2.);
    assert!(world.hero.in_sand(&space(&world)));
    let depth = -height(&world);
    assert!((5.5..6.01).contains(&depth), "сталь её держит: {depth}");
    world.hero.shape.left = 0.05;
    let told = live(&mut world, NOTHING, 5.);
    // Срок вышел — дальше она всплывает сама.
    assert_eq!(told[0], Potion::Stuck(Form::Lizard));
    assert!(told.contains(&Potion::Over(Form::Lizard)));
    assert!(height(&world) > -0.1);
}

#[test]
fn two_potions_blend_and_a_third_changes_one_half() {
    let mut world = yard();
    drink(&mut world, Form::Penguin);
    world.rig_mix(Some(0));
    let mixed = |body, head| [Potion::Mixed { body, head }];
    assert_eq!(
        drink(&mut world, Form::Mouse),
        mixed(Form::Penguin, Form::Mouse)
    );
    assert_eq!(world.hero.shape.left.round(), POTION_TIME);
    assert!(world.hero.is_unseen() && world.hero.breathes_water());
    assert_eq!(blend_name(Form::Penguin, Form::Mouse), "мышкопингвин");
    // Знакомое зелье меняет половины местами.
    assert_eq!(
        drink(&mut world, Form::Mouse),
        mixed(Form::Mouse, Form::Penguin)
    );
    assert_eq!(world.hero.size().y, 10.);
    world.rig_mix(Some(1));
    assert_eq!(
        drink(&mut world, Form::Lizard),
        mixed(Form::Lizard, Form::Penguin)
    );
    assert_eq!(
        world.hero.voice(),
        Some(Voice::Roar),
        "песок в смеси — тирекс"
    );
    assert_eq!(blend_name(Form::Lizard, Form::Penguin), "пингвинотирекс");
    assert_eq!(world.bag.count_of(Item::MOUSE_POTION), 3);
    let told = live(&mut world, NOTHING, POTION_TIME + 0.1);
    assert!(told.contains(&Potion::Over(Form::Lizard)));
    assert!(world.hero.shape.head.is_none());
}

#[test]
fn a_feather_does_not_mix_with_a_potion() {
    let mut world = yard();
    drink(&mut world, Form::Mole);
    world.bag.slots[8] = Stack::new(Item::FEATHER, 1);
    world.bag.selected = 8;
    let hands = Hands {
        place: true,
        ..Hands::default()
    };
    world.play(Input {
        hands,
        ..Input::default()
    });
    assert_eq!(world.potions, [Potion::Feather(Form::Mole)]);
    assert!(!world.hero.is_bird());
    assert_eq!(world.bag.count_of(Item::FEATHER), 1);
}

#[test]
fn a_saved_beast_wakes_up_the_same() {
    let mut world = yard();
    drink(&mut world, Form::Snail);
    world.rig_mix(Some(0));
    drink(&mut world, Form::Ball);
    live(&mut world, NOTHING, 3.);
    let shape = world.hero.shape;
    let file = save::encode(&world.save());
    let saved = save::decode(&file).unwrap();
    let mut opened = GameWorld::open(saved, PLAYER).unwrap();
    let again = opened.hero.shape;
    assert_eq!(
        (again.body, again.head, again.left),
        (shape.body, shape.head, shape.left)
    );
    // Погиб — и сразу снова котик.
    opened.hero.hp = 0.;
    live(&mut opened, NOTHING, STEP);
    assert!(!opened.hero.is_transformed() && opened.hero.shape.head.is_none());
}
