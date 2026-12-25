//! Герой глазами игрока. Покадровую сверку с Godot делает examples/verify_hero.rs.
use mur_glitch_core::{
    body::{Ray, Space, TILE},
    catalog::{balance, Catalog, Tile},
    hero::{Hero, Hurt, Keys, Traits, MAX_HP, SIZE},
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
            self.hero
                .step(&space, |_, _| false, &self.traits, keys, 1. / 60.);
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
