//! Мордочка котика, луч копки и фонарик глазами игрока. Сам рисунок сверяет examples/verify_nap.rs.
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    cat::{Look, Mood, Outfit, Pose, Stance},
    catalog::{Item, Machine, Rgba, Tile},
    hero::{Hurt, Nap},
    inventory::Stack,
    math::Vec2,
    nap::{self, Doze, Kit},
    paws::Hands,
    props::{Flashlight, Held},
    reactions::Reactions,
    skills::Skills,
    skis::{Ride, Stand},
    terrain::Biome,
    world::{GameWorld, Input, Player, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Стальной пол под пустым небом. Котик стоит посередине и смотрит вправо.
const HERE: Cell = Cell { x: 450, y: 25 };

/// Котик, на чью мордочку мы смотрим.
struct Watched {
    world: GameWorld,
    reactions: Reactions,
}

impl Watched {
    fn new() -> Self {
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        for x in HERE.x - 20..=HERE.x + 20 {
            for y in 0..=HERE.y {
                world.set_tile(x, y, Tile::AIR.0);
            }
            for y in HERE.y + 1..HERE.y + 4 {
                world.set_tile(x, y, Tile::STEEL.0);
            }
        }
        (world.clock.day, world.clock.time) = (2, 0.4);
        world.hero.teleport(at(0).offset(0., -3.01));
        let mut cat = Self {
            world,
            reactions: Reactions::default(),
        };
        cat.live(Input::default(), 0.2);
        cat
    }

    fn live(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as i32 {
            self.world.play(input);
            let hero = &self.world.hero;
            let swims = hero.is_in_water(&self.world.space());
            self.reactions.step(hero, swims, false, STEP);
        }
    }

    /// Сколько команд рисования реакции добавляют к котику. Сам по себе он сейчас не моргает.
    fn marks(&self) -> usize {
        let plain = drawn(&self.world, None, None);
        drawn(&self.world, Some(self.reactions), None).list.len() - plain.list.len()
    }
}

/// Середина клетки у пола, столько клеток вправо от котика.
fn at(right: i32) -> Vec2 {
    center((HERE.x + right, HERE.y))
}

fn drawn(world: &GameWorld, reactions: Option<Reactions>, held: Option<Held>) -> Canvas {
    let kit = Kit {
        reactions,
        held,
        ..Kit::from(Ride::new(&Stand::default(), &world.catalog))
    };
    let pose = Pose {
        facing: 1,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    };
    let (mood, outfit) = (Mood::default(), Outfit::default());
    let mut canvas = Canvas::default();
    let body = (&Doze::default(), &kit);
    let drawing = (&pose, &mood, &outfit);
    nap::draw(&mut canvas, Vec2::default(), body, Look(0), drawing);
    canvas
}

#[test]
fn the_fur_stands_on_end_after_a_pulse_and_settles_within_a_second() {
    let mut cat = Watched::new();
    assert_eq!(cat.marks(), 0, "стоит спокойно");
    let pulse = Input {
        pulse: true,
        ..Input::default()
    };
    cat.live(pulse, STEP);
    assert!(cat.marks() > 40, "восемь прядок, искры и круглые глаза");
    // Второй раз импульс ещё не заряжен, сколько ни держи клавишу.
    cat.live(pulse, 0.95);
    assert_eq!(cat.marks(), 0);

    cat.live(Input::default(), STEP);
    cat.world.hero.pulse = 0.;
    cat.live(pulse, STEP);
    cat.reactions.step(&cat.world.hero, false, true, STEP);
    assert_eq!(cat.marks(), 0, "просили поменьше глитча");
}

#[test]
fn a_bite_brings_stars_and_a_fall_does_not() {
    let mut cat = Watched::new();
    let was = cat.world.hero.hp;
    cat.world.hero.teleport(at(0).offset(0., -300.));
    cat.live(Input::default(), 2.);
    assert!(cat.world.hero.on_ground && cat.world.hero.hp < was);
    assert_eq!(cat.marks(), 0, "ушибся, но в глазах не темнеет");

    let push = Vec2::new(40., -40.);
    assert!(cat.world.hero.strike(5., push, Hurt::Shadow));
    cat.reactions.step(&cat.world.hero, false, false, STEP);
    let stars = cat.marks();
    assert!(stars > 30, "три звёздочки и зажмуренные глаза, {stars}");
    cat.live(Input::default(), 0.9);
    assert_eq!(cat.marks(), 0);
}

#[test]
fn a_bath_drips_and_a_quick_dip_does_not() {
    let mut cat = Watched::new();
    let pool = |cat: &mut Watched, tile: Tile| {
        cat.world.set_tile(HERE.x, HERE.y, tile.0);
    };
    for (seconds, drips) in [(0.1, false), (0.3, true)] {
        // Лужа в одну клетку, стенки не дают ей растечься.
        for right in [-1, 1] {
            cat.world.set_tile(HERE.x + right, HERE.y, Tile::STEEL.0);
        }
        pool(&mut cat, Tile::WATER);
        cat.live(Input::default(), seconds);
        assert_eq!(cat.marks(), 0, "в воде капель нет");
        pool(&mut cat, Tile::AIR);
        cat.live(Input::default(), STEP * 2.);
        assert_eq!(cat.marks() > 0, drips, "купался {seconds} с");
        cat.live(Input::default(), 1.4);
        assert_eq!(cat.marks(), 0, "обсох");
    }
}

#[test]
fn the_piano_brings_notes_and_a_fish_brings_a_heart() {
    let mut cat = Watched::new();
    let cell = Cell {
        x: HERE.x + 1,
        ..HERE
    };
    cat.world.build(Machine::Piano, cell).unwrap();
    let press = Input {
        touch: true,
        hands: Hands {
            at: at(1),
            ..Hands::default()
        },
        ..Input::default()
    };
    cat.live(press, STEP);
    assert!(cat.world.hero.feats.sang);
    assert!(cat.marks() > 0);
    cat.live(Input::default(), 0.5);
    let notes = cat.marks();
    // Поймал рыбку на полуслове: песня кончилась, над головой сердечко.
    cat.world.hero.feats.fished = true;
    cat.reactions.step(&cat.world.hero, false, false, STEP);
    assert_ne!(cat.marks(), notes);
    cat.live(Input::default(), 1.1);
    assert_eq!(cat.marks(), 0);
}

#[test]
fn the_paw_reaches_for_the_block_ahead_and_not_for_the_one_behind() {
    let mut cat = Watched::new();
    cat.world.set_tile(HERE.x + 2, HERE.y, Tile::STONE.0);
    let digs = |at: Vec2| Input {
        hands: Hands {
            at,
            dig: true,
            ..Hands::default()
        },
        ..Input::default()
    };
    cat.live(digs(at(2)), 0.2);
    let (cell, done) = cat.world.paws.digs().unwrap();
    assert_eq!(cell, (HERE.x + 2, HERE.y));
    assert!((0. ..1.).contains(&done) && cat.world.works_ahead());
    cat.world.hero.facing = -1;
    assert!(!cat.world.works_ahead(), "камень за спиной");
    cat.world.hero.facing = 1;
    cat.live(Input::default(), STEP);
    assert_eq!(cat.world.paws.digs(), None);
    assert!(!cat.world.works_ahead());
}

#[test]
fn the_flashlight_fades_with_distance_and_pales_by_day() {
    let mut cat = Watched::new();
    let night = Rgba::rgb(0.23, 0.19, 0.31);
    let hero = &cat.world.hero;
    assert_eq!(Flashlight::of(hero, Item::LAMP, 0., night), None);
    let shine = |daylight: f64| {
        let light = Flashlight::of(hero, Item::FLASHLIGHT, daylight, night).unwrap();
        let canvas = drawn(&cat.world, None, Some(Held::Flashlight(light)));
        let cone = canvas.list.iter().find_map(|draw| {
            let ink = |x: f32| draw.ink(x, 2.5).map(|ink| ink.a);
            // Котик и сам фонарик до этих точек не достают.
            Some([ink(15.)?, ink(50.)?, ink(90.)?])
        });
        cone.expect("луч бьёт вправо на 88 точек")
    };
    let [near, middle, far] = shine(0.);
    assert!(
        near > middle && middle > far && far > 0.,
        "{near} {middle} {far}"
    );
    let [day, ..] = shine(1.);
    assert!((day / near - 0.12).abs() < 0.01, "днём он почти не виден");

    // Вещь в лапе остаётся вещью и во сне, но светить ей некому.
    cat.world.bag.slots[0] = Stack::new(Item::FLASHLIGHT, 1);
    cat.world.hero.nap = Some(Nap::Bed);
    let hero = &cat.world.hero;
    assert_eq!(Flashlight::of(hero, Item::FLASHLIGHT, 0., night), None);
}
