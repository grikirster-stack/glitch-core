//! Герой глазами игрока. Покадровую сверку с Godot делает examples/verify_hero.rs.
use mur_glitch_core::{
    body::{Ray, Space, TILE},
    catalog::{balance, Catalog, Tile},
    hero::{Hero, Hurt, Keys, Landing, Soft, Traits, MAX_HP, SIZE},
    math::Vec2,
    terrain::{Biome, HEIGHT, WIDTH},
};

const FLOOR: i32 = 100;
const RIGHT: Keys = Keys {
    right: true,
    left: false,
    up: false,
    down: false,
    jump: false,
    sprint: false,
};
const JUMP: Keys = Keys {
    right: false,
    jump: true,
    ..RIGHT
};
const NOTHING: Keys = Keys {
    right: false,
    ..RIGHT
};

/// Ровный каменный пол и герой на нём.
struct Yard {
    catalog: Catalog,
    tiles: Vec<u8>,
    traits: Traits,
    hero: Hero,
}

impl Yard {
    fn new() -> Self {
        let mut yard = Self {
            catalog: Catalog::new(Biome::Meadow),
            tiles: vec![Tile::AIR.0; WIDTH * HEIGHT],
            traits: Traits::default(),
            hero: Hero::new(Vec2::default()),
        };
        yard.fill(0..WIDTH as i32, FLOOR..HEIGHT as i32, Tile::STONE);
        yard.drop_from(0);
        yard
    }

    fn fill(&mut self, xs: std::ops::Range<i32>, ys: std::ops::Range<i32>, tile: Tile) {
        for y in ys {
            for x in xs.clone() {
                self.tiles[y as usize * WIDTH + x as usize] = tile.0;
            }
        }
    }

    /// Ставит нового героя на столько клеток выше пола и ждёт, пока он приземлится.
    fn drop_from(&mut self, cells: i32) {
        let feet = f64::from(FLOOR - cells) * TILE;
        self.hero = Hero::new(Vec2::new(100.5 * TILE, feet - SIZE.y() * 0.5 - 0.1));
        self.play(NOTHING, 1);
        while !self.hero.on_ground {
            self.play(NOTHING, 1);
        }
    }

    fn play(&mut self, keys: Keys, steps: usize) {
        let space = Space {
            catalog: &self.catalog,
            tiles: &self.tiles,
        };
        for _ in 0..steps {
            self.hero.step(&space, &(), &self.traits, keys, 1. / 60.);
        }
    }

    /// На сколько клеток ступни выше пола.
    fn height(&self) -> f64 {
        f64::from(FLOOR) - (self.hero.position.y() + SIZE.y() * 0.5) / TILE
    }

    fn highest_jump(&mut self, steps: usize) -> f64 {
        self.play(JUMP, 1);
        let mut top = self.height();
        for _ in 0..steps {
            self.play(NOTHING, 1);
            top = top.max(self.height());
        }
        top
    }
}

#[test]
fn jump_clears_three_cells_but_not_four() {
    let mut yard = Yard::new();
    let top = yard.highest_jump(60);
    assert!((3. ..3.5).contains(&top), "{top}");
    assert!(yard.hero.on_ground);
}

#[test]
fn jump_still_works_a_moment_after_the_edge_and_a_moment_before_the_floor() {
    let mut yard = Yard::new();
    yard.fill(0..WIDTH as i32, FLOOR - 5..FLOOR - 4, Tile::STONE);
    yard.fill(103..WIDTH as i32, FLOOR - 5..FLOOR - 4, Tile::AIR);
    yard.drop_from(5);
    while yard.hero.on_ground {
        yard.play(RIGHT, 1);
    }
    let edge = yard.hero;
    yard.play(RIGHT, 4);
    yard.play(JUMP, 1);
    assert!(yard.hero.velocity.y < 0., "койот-тайм");
    yard.hero = edge;
    yard.play(RIGHT, 7);
    yard.play(JUMP, 1);
    assert!(yard.hero.velocity.y > 0., "прыжок из воздуха");
}

#[test]
fn suckers_carry_the_hero_out_of_a_deep_hole() {
    let mut yard = Yard::new();
    yard.fill(98..104, FLOOR..FLOOR + 12, Tile::AIR);
    yard.drop_from(0);
    assert!(yard.height() < -11.);
    let climb = Keys {
        jump: true,
        ..RIGHT
    };
    yard.play(climb, 200);
    assert!(yard.height() > -0.1, "{}", yard.height());
}

#[test]
fn falls_hurt_from_seven_cells_and_soft_floors_forgive() {
    let mut yard = Yard::new();
    yard.drop_from(6);
    assert_eq!(yard.hero.hp, MAX_HP);
    yard.drop_from(12);
    assert_eq!(
        (yard.hero.hp, yard.hero.hurt),
        (MAX_HP - 36., Some(Hurt::Fall))
    );
    // Три слоя резины смягчают, шляпка гриба прощает совсем.
    yard.fill(90..110, FLOOR..FLOOR + 3, Tile::RUBBER);
    yard.drop_from(24);
    assert_eq!(yard.hero.hp, MAX_HP);
    yard.fill(90..110, FLOOR..FLOOR + 1, Tile::MUSH_CAP);
    yard.drop_from(40);
    assert_eq!(yard.hero.hp, MAX_HP);
}

/// Что ядро говорило о падениях, пока котик падал, отскакивал и вставал, — по порядку.
fn landings(yard: &mut Yard, cells: i32) -> Vec<Landing> {
    landings_holding(yard, cells, NOTHING)
}

fn landings_holding(yard: &mut Yard, cells: i32, keys: Keys) -> Vec<Landing> {
    let feet = f64::from(FLOOR - cells) * TILE;
    yard.hero = Hero::new(Vec2::new(100.5 * TILE, feet - SIZE.y() * 0.5 - 0.1));
    let mut said = Vec::new();
    for _ in 0..600 {
        yard.play(keys, 1);
        said.extend(yard.hero.feats.landed);
    }
    said
}

/// Котику есть что сказать о каждом падении камнем: почему не больно или сколько здоровья ушло. Урон тот же.
#[test]
fn every_fall_says_how_it_ended() {
    let mut yard = Yard::new();
    assert_eq!(landings(&mut yard, 6), []);
    assert_eq!(landings(&mut yard, 12), [Landing::Hurt(12, 36)]);
    // «Мягкие подушечки» держат до десяти клеток: без них было бы больно.
    yard.traits.safe_fall = 10.;
    assert_eq!(landings(&mut yard, 9), [Landing::Pads(9)]);
    yard.traits.safe_fall = balance::FALL_SAFE_TILES;
    // Толстая резина принимает целиком и хвалится один раз, а не на каждом отскоке.
    yard.fill(90..110, FLOOR..FLOOR + 3, Tile::RUBBER);
    assert_eq!(landings(&mut yard, 24), [Landing::Rubber(24)]);
    assert_eq!(yard.hero.hp, MAX_HP);
    // Тонкая смягчает: урон меньше, и сказано, сколько было бы без неё.
    yard.fill(90..110, FLOOR + 1..FLOOR + 3, Tile::STONE);
    let soft =
        (20. - balance::RUBBER_SAFE_TILES[0]) * balance::FALL_DMG_PER_TILE * balance::RUBBER_FALL_K;
    let plain = (20. - balance::FALL_SAFE_TILES) * balance::FALL_DMG_PER_TILE;
    // Отскок с такой высоты подбросит снова, и следующая посадка тоже может ушибить, но слабее.
    let said = landings(&mut yard, 20);
    assert_eq!(
        said[0],
        Landing::Softened(20, soft as i32, plain as i32),
        "{said:?}"
    );
    // Шляпка гриба с такой высоты подбрасывает, а падение просто забывается. Сесть на неё — «вниз».
    yard.fill(90..110, FLOOR..FLOOR + 1, Tile::MUSH_CAP);
    assert_eq!(landings(&mut yard, 40), []);
    let sit = Keys {
        down: true,
        ..NOTHING
    };
    assert_eq!(landings_holding(&mut yard, 40, sit), [Landing::Cap]);
    assert_eq!(yard.hero.hp, MAX_HP);
}

/// В колодце шириной в клетку котик распирает стенки лапками и съезжает целым, с зажатым «вниз» — быстрее. В колодце
/// пошире до стенок не достать, и он падает камнем.
#[test]
fn a_narrow_shaft_is_slid_down_on_the_paws() {
    let mut yard = Yard::new();
    yard.traits.braces = true;
    let mut fall = |wide: i32, deep: i32, keys: Keys| {
        yard.fill(98..104, FLOOR..FLOOR + 50, Tile::STONE);
        yard.fill(100..100 + wide, FLOOR..FLOOR + deep, Tile::AIR);
        let said = landings_holding(&mut yard, 0, keys);
        (said, yard.hero.hp)
    };
    let down = Keys {
        down: true,
        ..NOTHING
    };
    let slid = (vec![Landing::Shaft(40)], MAX_HP);
    assert_eq!(fall(1, 40, NOTHING), slid);
    assert_eq!(fall(1, 40, down), slid);
    assert_eq!(fall(1, 6, NOTHING), (vec![], MAX_HP), "яма, а не колодец");
    assert!(fall(2, 40, NOTHING).1 <= 0.);

    let mut times = [NOTHING, down].map(|keys| {
        let mut yard = Yard::new();
        yard.traits.braces = true;
        yard.fill(100..101, FLOOR..FLOOR + 40, Tile::AIR);
        yard.hero = Hero::new(Vec2::new(100.5 * TILE, f64::from(FLOOR) * TILE));
        let steps = (0..600).take_while(|_| {
            yard.play(keys, 1);
            !yard.hero.on_ground
        });
        steps.count()
    });
    assert!(times[0] < 240 && times[1] < 130, "{times:?}");
    times.sort_unstable();
    assert!(times[0] * 3 < times[1] * 2, "{times:?}");
}

/// Мох и листва — свойство мира, не клетки: о них ядро спрашивает мир под лапами.
#[test]
fn soft_ground_is_named_by_the_world_under_the_paws() {
    struct Leaves;
    impl mur_glitch_core::hero::Ground for Leaves {
        fn softness(&self, _x: i32, _y: i32) -> Option<Soft> {
            Some(Soft::Leaves)
        }
    }
    let mut yard = Yard::new();
    let feet = f64::from(FLOOR - 15) * TILE;
    yard.hero = Hero::new(Vec2::new(100.5 * TILE, feet - SIZE.y() * 0.5 - 0.1));
    let space = Space {
        catalog: &yard.catalog,
        tiles: &yard.tiles,
    };
    let mut said = Vec::new();
    for _ in 0..300 {
        yard.hero
            .step(&space, &Leaves, &yard.traits, NOTHING, 1. / 60.);
        said.extend(yard.hero.feats.landed);
    }
    assert_eq!(said, [Landing::Soft(Soft::Leaves)]);
    assert_eq!(yard.hero.hp, MAX_HP);
}

/// Серия прыжков на батуте кончается, когда котик встал, и ядро называет её лучший прыжок.
#[test]
fn a_trampoline_series_ends_on_the_ground_with_its_best_jump() {
    let mut yard = Yard::new();
    yard.fill(90..110, FLOOR..FLOOR + 1, Tile::RUBBER);
    yard.drop_from(0);
    let mut ends = Vec::new();
    let mut top: f64 = 0.;
    yard.play(JUMP, 1);
    for step in 0..900 {
        // Держим прыжок полторы секунды — резина раскачивает, потом котик успокаивается.
        yard.play(if step < 90 { JUMP } else { NOTHING }, 1);
        top = top.max(yard.height());
        ends.extend(yard.hero.feats.tramp);
    }
    assert!(yard.hero.on_ground);
    assert_eq!(ends.len(), 1, "{ends:?}");
    let (cells, thin) = ends[0];
    assert!(thin, "резина в один слой");
    assert!(
        cells >= 3 && f64::from(cells) <= top,
        "{cells} при высоте {top}"
    );
}

#[test]
fn thicker_rubber_throws_higher() {
    let jumps = [1, 2, 3].map(|layers| {
        let mut yard = Yard::new();
        yard.fill(90..110, FLOOR..FLOOR + layers, Tile::RUBBER);
        yard.drop_from(0);
        yard.play(NOTHING, 120);
        yard.highest_jump(90)
    });
    assert!(
        jumps[0] > 6. && jumps[1] > jumps[0] && jumps[2] > jumps[1],
        "{jumps:?}"
    );
}

#[test]
fn hero_walks_up_snow_ramps_and_half_blocks_without_jumping() {
    let mut yard = Yard::new();
    yard.fill(103..104, FLOOR - 1..FLOOR, Tile::SNOW_HALF);
    yard.fill(106..107, FLOOR - 1..FLOOR, Tile::SNOW_RAMP_R);
    yard.fill(107..120, FLOOR - 1..FLOOR, Tile::SNOW);
    yard.play(RIGHT, 60);
    assert!((yard.height() - 1.).abs() < 0.01 && yard.hero.on_ground);
}

#[test]
fn phone_hero_hops_onto_a_step_but_not_into_lava() {
    let mut yard = Yard::new();
    yard.fill(104..130, FLOOR - 1..FLOOR, Tile::STONE);
    yard.play(RIGHT, 90);
    assert!(
        yard.height() < 0.01,
        "на компьютере ступенька останавливает"
    );
    yard.traits.auto_step = true;
    yard.play(RIGHT, 30);
    assert!(yard.height() > 0.9);

    yard.fill(105..107, FLOOR - 1..FLOOR + 1, Tile::LAVA);
    yard.drop_from(0);
    yard.play(RIGHT, 120);
    assert!(yard.height() < 0.01, "за ступенькой лава");
}

#[test]
fn water_takes_air_and_lava_bites_in_portions() {
    let mut yard = Yard::new();
    yard.fill(90..110, FLOOR - 9..FLOOR, Tile::WATER);
    yard.drop_from(0);
    yard.play(NOTHING, 60 * 10);
    assert_eq!((yard.hero.air, yard.hero.hp), (0., MAX_HP));
    while yard.hero.hurt.is_none() {
        yard.play(NOTHING, 1);
    }
    assert_eq!(
        (yard.hero.hp, yard.hero.hurt),
        (MAX_HP - 6., Some(Hurt::Drown))
    );
    // Как в Godot: отдых копится и при полном здоровье, поэтому первый ушиб
    // после шести спокойных секунд сразу лечится на шесть.
    yard.play(NOTHING, 1);
    assert_eq!(yard.hero.hp, MAX_HP);

    let mut yard = Yard::new();
    yard.fill(90..110, FLOOR - 3..FLOOR, Tile::LAVA);
    yard.play(NOTHING, 1);
    assert_eq!(yard.hero.hp, MAX_HP - balance::LAVA_BITE);
    yard.play(NOTHING, 60);
    assert_eq!(yard.hero.hp, MAX_HP - 2. * balance::LAVA_BITE);
}

#[test]
fn hero_under_a_landslide_gets_out_by_himself() {
    let mut yard = Yard::new();
    yard.fill(90..110, FLOOR - 4..FLOOR, Tile::STONE);
    yard.play(NOTHING, 60);
    assert!(yard.height() < 0.1);
    yard.play(NOTHING, 60);
    assert!((yard.height() - 4.).abs() < 0.1 && yard.hero.hp == MAX_HP);
}

#[test]
fn digging_ray_stops_at_a_trunk_and_sight_does_not() {
    let mut yard = Yard::new();
    yard.fill(103..104, FLOOR - 3..FLOOR, Tile::TREE);
    let space = Space {
        catalog: &yard.catalog,
        tiles: &yard.tiles,
    };
    let from = yard.hero.position;
    let to = from.offset(5. * TILE, 0.);
    let row = FLOOR - 1;
    let none = |_: i32, _: i32| false;
    assert_eq!(
        space.first_on_ray(Ray::Dig, from, to, none),
        Some((103, row))
    );
    assert_eq!(space.first_on_ray(Ray::Sight, from, to, none), None);
    let chest = |x: i32, y: i32| (x, y) == (102, row);
    assert_eq!(
        space.first_on_ray(Ray::Sight, from, to, chest),
        Some((102, row))
    );
}
