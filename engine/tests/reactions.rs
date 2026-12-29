//! Мордочка котика, луч копки и фонарик глазами игрока. Сам рисунок сверяет examples/verify_nap.rs.
use mur_glitch_core::{
    body::center,
    canvas::{Canvas, Draw},
    cat::{Look, Mood, Outfit, Pose, Stance},
    catalog::{Item, Machine, Rgba, Tile},
    hero::{Hero, Hurt, Keys, Landing, Nap, Soft},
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

fn calm_pose() -> Pose {
    Pose {
        facing: 1,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    }
}

fn drawn(world: &GameWorld, reactions: Option<Reactions>, held: Option<Held>) -> Canvas {
    lit(world, reactions, held).0
}

/// Рисунок и номера команд, которые ночь не гасит.
fn lit(
    world: &GameWorld,
    reactions: Option<Reactions>,
    held: Option<Held>,
) -> (Canvas, Vec<(usize, bool)>) {
    let kit = Kit {
        reactions,
        held,
        ..Kit::from(Ride::new(&Stand::default(), &world.catalog))
    };
    let pose = calm_pose();
    let (mood, outfit) = (Mood::default(), Outfit::default());
    let mut canvas = Canvas::default();
    let body = (&Doze::default(), &kit);
    let drawing = (&pose, &mood, &outfit);
    let mut seams = Vec::new();
    nap::draw_stitched(
        &mut canvas,
        Vec2::default(),
        body,
        Look(0),
        drawing,
        None,
        |canvas, lit| seams.push((canvas.list.len(), lit)),
    );
    (canvas, seams)
}

/// Левый, правый и нижний край рисунка.
fn edges(canvas: &Canvas) -> [f32; 3] {
    let rects = canvas.list.iter().filter_map(|draw| match draw {
        Draw::Rect(rect, _) => Some(*rect),
        _ => None,
    });
    rects.fold([0.; 3], |[left, right, low], rect| {
        [
            left.min(rect.x),
            right.max(rect.right()),
            low.max(rect.bottom()),
        ]
    })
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

/// Упал и ушибся — вокруг головы кружат звёздочки: чем больнее, тем дольше. Бежать они не мешают, а от прыжка с
/// небольшой высоты их нет.
#[test]
fn a_hard_fall_makes_the_head_spin() {
    let mut spells = Vec::new();
    for height in [90., 130., 300.] {
        let mut cat = Watched::new();
        let was = cat.world.hero.hp;
        cat.world.hero.teleport(at(0).offset(0., -height));
        cat.live(Input::default(), STEP);
        while !cat.world.hero.on_ground {
            assert!(!cat.reactions.is_dizzy());
            cat.live(Input::default(), STEP);
        }
        assert_eq!(cat.reactions.is_dizzy(), cat.world.hero.hp < was);
        let mut steps = 0;
        while cat.reactions.is_dizzy() {
            assert!(cat.marks() > 35, "звёздочки, а под ними мордочка");
            let keys = Keys {
                right: steps < 60,
                left: steps >= 60,
                ..Keys::default()
            };
            let input = Input {
                keys,
                ..Input::default()
            };
            cat.live(input, STEP);
            steps += 1;
            if steps == 30 {
                assert!(cat.world.hero.velocity.x() > 160., "и он уже бежит");
            }
        }
        assert_eq!(cat.marks(), 0);
        spells.push(f64::from(steps) * STEP);
    }
    let [soft, hard, hardest] = spells[..] else {
        unreachable!()
    };
    assert_eq!(soft, 0., "с пяти клеток не больно");
    assert!((1.6..2.).contains(&hard), "{hard}");
    assert!(hardest > hard + 0.5 && hardest <= 3., "{hardest}");
}

/// С большой высоты на мягкое — ни царапинки, но голова всё равно немного кружится.
#[test]
fn a_soft_landing_from_high_above_makes_the_head_spin_a_little() {
    let spell = |landing: Landing| {
        let mut cat = Watched::new();
        cat.world.hero.feats.landed = Some(landing);
        let mut steps = 0;
        loop {
            cat.reactions.step(&cat.world.hero, false, false, STEP);
            cat.world.hero.feats = Default::default();
            if !cat.reactions.is_dizzy() {
                return f64::from(steps) * STEP;
            }
            steps += 1;
        }
    };
    let hurt = spell(Landing::Hurt(8, 12));
    for soft in [
        Landing::Soft(Soft::Leaves),
        Landing::Rubber(20),
        Landing::Cap,
        Landing::Pads(8),
    ] {
        let soft = spell(soft);
        assert!((1. ..hurt).contains(&soft), "{soft} {hurt}");
    }
}

/// Ближние звёздочки проплывают перед ушками, дальние — за ними, а глаза бегут по кругу. Кто просил поменьше глитча,
/// видит те же звёздочки, но они стоят.
#[test]
fn the_stars_go_round_unless_the_player_wants_less_glitch() {
    for calm in [false, true] {
        let mut cat = Watched::new();
        cat.world.hero.feats.landed = Some(Landing::Hurt(12, 36));
        cat.reactions.step(&cat.world.hero, false, calm, STEP);
        cat.world.hero.feats = Default::default();
        let mut views = Vec::new();
        for _ in 0..60 {
            cat.reactions.step(&cat.world.hero, false, calm, STEP);
            let canvas = drawn(&cat.world, Some(cat.reactions), None);
            views.push(format!("{:?}", canvas.list));
        }
        assert!(cat.reactions.is_dizzy() && cat.marks() > 35);
        views.dedup();
        if calm {
            assert_eq!(views.len(), 1, "ничего не мелькает");
        } else {
            assert!(views.len() > 40, "{}", views.len());
        }
    }
}

/// Устал или едет на санках — звёздочки видны всё равно. Спящему и зверю из котла не до них.
#[test]
fn a_tired_rider_sees_stars_too() {
    let mut cat = Watched::new();
    cat.world.hero.feats.landed = Some(Landing::Hurt(12, 36));
    cat.reactions.step(&cat.world.hero, false, false, STEP);
    let dizzy = cat.reactions;
    let gold = Rgba::opaque(0xFFE45C);
    let stars = |gear: Option<Item>, tired: bool, reactions: Reactions| {
        let stand = Stand {
            gear,
            on_ground: true,
            ..Stand::default()
        };
        let kit = Kit {
            reactions: Some(reactions),
            ..Kit::from(Ride::new(&stand, &cat.world.catalog))
        };
        let doze = Doze {
            tired,
            ..Doze::default()
        };
        let mut canvas = Canvas::default();
        let looks = (&calm_pose(), &Mood::default(), &Outfit::default());
        nap::draw(&mut canvas, Vec2::default(), (&doze, &kit), Look(0), looks);
        let is_gold = |draw: &&Draw| {
            let color = match draw {
                Draw::Rect(_, color) | Draw::Triangle(_, color) => *color,
                _ => return false,
            };
            color.alpha(1.) == gold
        };
        canvas.list.iter().filter(is_gold).count()
    };
    for (gear, tired) in [(None, true), (Some(Item::SLED), false)] {
        assert_eq!(stars(gear, tired, Reactions::default()), 0);
        assert!(stars(gear, tired, dizzy) >= 15, "{gear:?}");
    }
    cat.world.hero.nap = Some(Nap::Floor);
    cat.reactions.step(&cat.world.hero, false, false, STEP);
    assert!(!cat.reactions.is_dizzy());
}

#[test]
fn a_bite_brings_stars() {
    let mut cat = Watched::new();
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

/// Лапка тянется к рычагу: к тому, что впереди, — вперёд, к тому, что за спиной, — назад.
#[test]
fn the_paw_stretches_to_what_the_cat_touches() {
    let mut cat = Watched::new();
    for right in [-2, 2] {
        let cell = Cell {
            x: HERE.x + right,
            ..HERE
        };
        cat.world.build(Machine::Lever, cell).unwrap();
    }
    let [left, right, _] = edges(&drawn(&cat.world, None, None));
    let press = |right| Input {
        touch: true,
        hands: Hands {
            at: at(right),
            ..Hands::default()
        },
        ..Input::default()
    };
    cat.live(press(2), 0.1);
    let ahead = edges(&drawn(&cat.world, Some(cat.reactions), None));
    assert!(ahead[0] == left && ahead[1] > right + 5., "{ahead:?}");
    let light = Flashlight::of(&cat.world.hero, Item::FLASHLIGHT, 1., Rgba::WHITE);
    let busy = light.map(Held::Flashlight);
    let shines = |reactions| drawn(&cat.world, reactions, busy).list.len();
    assert_eq!(
        shines(Some(cat.reactions)),
        shines(None),
        "лапка занята фонариком"
    );
    cat.live(Input::default(), 0.3);
    assert_eq!(cat.marks(), 0, "и прячется");

    cat.live(press(-2), 0.1);
    let behind = edges(&drawn(&cat.world, Some(cat.reactions), None));
    assert!(behind[0] < left - 5. && behind[1] == right, "{behind:?}");
}

/// Стену ставят блок за блоком, и лапка между ними не дёргается.
#[test]
fn the_paw_stays_out_while_a_wall_goes_up() {
    let mut cat = Watched::new();
    let [_, right, _] = edges(&drawn(&cat.world, None, None));
    cat.world.bag.slots[0] = Stack::new(Item::PLANKS, 5);
    let build = |up: i32| Input {
        hands: Hands {
            at: at(2).offset(0., f64::from(-16 * up)),
            place: true,
            ..Hands::default()
        },
        ..Input::default()
    };
    cat.live(build(0), STEP);
    assert!(cat.world.hero.feats.reached.is_some(), "блок встал");
    let mut reaches = Vec::new();
    for _ in 0..12 {
        cat.live(build(1), STEP);
        reaches.push(edges(&drawn(&cat.world, Some(cat.reactions), None))[1]);
    }
    assert_eq!(cat.world.bag.slots[0].count, 3, "и второй тоже");
    assert!(
        reaches[2..].iter().all(|&reach| reach > right + 5.),
        "{right}: {reaches:?}"
    );
}

/// Обрадовался или вздрогнул — подскакивает, если стоит. Значок над головой виден и ночью.
#[test]
fn joy_and_fright_lift_a_standing_cat_and_the_night_does_not_dim_their_signs() {
    let cat = Watched::new();
    let [.., floor] = edges(&drawn(&cat.world, None, None));
    let feel = |on_ground: bool, set: fn(&mut Hero)| {
        let (mut reactions, mut hero) = (Reactions::default(), cat.world.hero);
        hero.on_ground = on_ground;
        set(&mut hero);
        reactions.step(&hero, false, false, STEP);
        hero.feats = Default::default();
        for _ in 0..6 {
            reactions.step(&hero, false, false, STEP);
        }
        reactions
    };
    let moods: [fn(&mut Hero); 2] = [
        |hero| hero.feats.cheered = true,
        |hero| hero.feats.startled = true,
    ];
    for set in moods {
        let (canvas, seams) = lit(&cat.world, Some(feel(true, set)), None);
        assert!(edges(&canvas)[2] < floor - 1., "подскочил");
        let [(from, false), (to, true)] = seams[..] else {
            panic!("светится один кусок: {seams:?}")
        };
        assert!(from < to && to == canvas.list.len(), "и это значок");
        let falls = drawn(&cat.world, Some(feel(false, set)), None);
        assert_eq!(edges(&falls)[2], floor, "в воздухе не от чего оттолкнуться");
    }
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
