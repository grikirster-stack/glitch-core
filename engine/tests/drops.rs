//! Вещи на земле глазами игрока. Покадровую сверку с Godot делает examples/verify_drops.rs.
use mur_glitch_core::{
    body::{center, TILE},
    catalog::{Catalog, Item, Tile},
    cells::Cells,
    drops::{Drop, Drops, Event, Taker, KEEP_MAX},
    hero::{Hero, Traits},
    inventory::{Inventory, Stack},
    math::Vec2,
    terrain::{Biome, HEIGHT, WIDTH},
};

const FLOOR: i32 = 100;
const HOME: i32 = 100;

/// Ровный камень, герой далеко, рюкзак пуст.
struct Yard {
    catalog: Catalog,
    cells: Cells,
    hero: Hero,
    bag: Inventory,
    traits: Traits,
    drops: Drops,
    log: Vec<Event>,
}

impl Yard {
    fn new() -> Self {
        let catalog = Catalog::new(Biome::Meadow);
        let mut tiles = vec![Tile::AIR.0; WIDTH * HEIGHT];
        tiles[FLOOR as usize * WIDTH..].fill(Tile::STONE.0);
        Self {
            cells: Cells::new(&catalog, tiles.into()),
            catalog,
            hero: Hero::new(center((HOME + 200, FLOOR - 1))),
            bag: Inventory::new(10),
            traits: Traits::default(),
            drops: Drops::new(7),
            log: Vec::new(),
        }
    }

    fn drop(&mut self, item: Item, count: u32, cell: (i32, i32)) {
        self.drops.toss(Stack::new(item, count), center(cell));
    }

    fn wait(&mut self, seconds: f64) {
        for _ in 0..(seconds * 60.) as usize {
            let taker = Taker {
                uid: 0,
                hero: &self.hero,
                bag: &mut self.bag,
                traits: &self.traits,
            };
            self.drops
                .step(&self.catalog, &self.cells, &mut [taker], &[], 1. / 60.);
            self.log.extend(&self.drops.events);
        }
    }

    fn piles(&self) -> Vec<(Item, u32)> {
        let list = self.drops.list.iter();
        list.map(|drop| (drop.stack.item, drop.stack.count))
            .collect()
    }
}

#[test]
fn stones_from_one_hole_gather_into_a_single_pile() {
    let mut yard = Yard::new();
    for _ in 0..20 {
        yard.drop(Item::STONE, 1, (HOME, FLOOR - 1));
    }
    yard.drop(Item::COAL, 1, (HOME, FLOOR - 1));
    yard.wait(3.);
    assert_eq!(yard.piles(), [(Item::STONE, 20), (Item::COAL, 1)]);
    let rest = yard.drops.list[0].rest();
    assert!((rest.y() - (f64::from(FLOOR) * TILE - 5.)).abs() < 0.02);
}

/// Вещи, которые ждут своих хозяев, складываются только между собой.
#[test]
fn piles_that_wait_for_different_cats_do_not_mix() {
    let mut yard = Yard::new();
    for owner in [0, 7, 8, 7, 0] {
        yard.drop(Item::APPLE, 1, (HOME, FLOOR - 1));
        let last = yard.drops.list.last_mut().unwrap();
        (last.kept_for, last.keeps) = (owner, owner != 0);
    }
    yard.wait(3.);
    let piles = yard.drops.list.iter();
    let piles: Vec<_> = piles
        .map(|drop| (drop.kept_for, drop.stack.count))
        .collect();
    assert_eq!(piles, [(0, 2), (7, 2), (8, 1)]);
}

#[test]
fn loot_flies_into_the_paws_of_a_near_hero_only() {
    let mut yard = Yard::new();
    yard.drop(Item::STONE, 5, (HOME, FLOOR - 1));
    yard.wait(3.);
    assert_eq!(yard.bag.count_of(Item::STONE), 0);
    yard.hero.position = center((HOME + 3, FLOOR - 1));
    yard.wait(1.);
    assert_eq!(yard.bag.count_of(Item::STONE), 5);
    assert_eq!(yard.log, [Event::Taken(0, Stack::new(Item::STONE, 5))]);
    assert!(yard.drops.list.is_empty());
}

#[test]
fn loot_that_does_not_fit_waits_without_a_deadline() {
    let mut yard = Yard::new();
    yard.bag.slots.fill(Stack::new(Item::COAL, 99));
    yard.hero.position = center((HOME, FLOOR - 1));
    yard.drop(Item::STONE, 3, (HOME + 1, FLOOR - 1));
    yard.wait(400.);
    assert_eq!(yard.piles(), [(Item::STONE, 3)]);
    yard.bag.slots[4] = Stack::EMPTY;
    yard.wait(2.);
    assert_eq!(yard.bag.count_of(Item::STONE), 3);
}

#[test]
fn forgotten_loot_blinks_and_crumbles_in_five_minutes() {
    let mut yard = Yard::new();
    yard.drop(Item::STONE, 3, (HOME, FLOOR - 1));
    yard.wait(269.);
    assert!(!yard.drops.list[0].is_fading());
    yard.wait(2.);
    assert!(yard.drops.list[0].is_fading());
    yard.wait(30.);
    assert!(yard.drops.list.is_empty());
    assert!(matches!(yard.log[..], [Event::Crumbled(_)]));
}

#[test]
fn a_thrown_thing_comes_back_only_after_the_hero_walks_away() {
    let mut yard = Yard::new();
    yard.hero.position = center((HOME, FLOOR - 1));
    yard.drops.throw(0, &yard.hero, Stack::new(Item::STONE, 2));
    yard.wait(1.);
    let landed = yard.drops.list[0].position;
    yard.hero.position = landed;
    yard.wait(5.);
    assert_eq!(
        yard.piles(),
        [(Item::STONE, 2)],
        "стоит над ней, но не берёт"
    );
    yard.hero.position = landed.offset(11. * TILE, 0.);
    yard.wait(1.);
    yard.hero.position = landed;
    yard.wait(1.);
    assert_eq!(yard.bag.count_of(Item::STONE), 2);
}

#[test]
fn a_pile_falls_when_its_floor_is_dug_out() {
    let mut yard = Yard::new();
    yard.drop(Item::STONE, 3, (HOME, FLOOR - 1));
    yard.wait(3.);
    let before = yard.drops.list[0].rest();
    let x = (before.x() / TILE) as i32;
    for column in x - 1..=x + 1 {
        for row in FLOOR..FLOOR + 4 {
            yard.cells.set_tile(column, row, Tile::AIR.0);
        }
    }
    yard.wait(2.);
    let fallen = yard.drops.list[0].rest().y() - before.y();
    assert!((fallen - 4. * TILE).abs() < 0.02, "{fallen}");
}

#[test]
fn a_seed_with_memory_lies_apart_from_ordinary_ones() {
    let mut yard = Yard::new();
    let at = center((HOME, FLOOR - 1));
    for dna in [0, 0, 77, 77] {
        let mut drop = Drop::new(Stack::with_dna(Item::SEED_APPLE, 1, dna), at);
        drop.velocity = Vec2::default();
        yard.drops.restore(drop);
    }
    yard.wait(2.);
    let counts: Vec<u32> = yard.piles().iter().map(|&(_, count)| count).collect();
    assert_eq!(counts, [2, 1, 1]);
}

#[test]
fn saved_piles_land_where_they_lay_and_merge_again() {
    let mut yard = Yard::new();
    for x in [0., 20.] {
        let at = center((HOME, FLOOR - 1)).offset(x, 2.99);
        let mut drop = Drop::new(Stack::new(Item::STONE, 4), at);
        drop.grounded = true;
        yard.drops.restore(drop);
    }
    yard.wait(0.1);
    assert_eq!(yard.piles(), [(Item::STONE, 8)]);
}

#[test]
fn the_oldest_of_too_many_waiting_piles_gets_a_deadline_again() {
    let mut yard = Yard::new();
    yard.bag.slots.fill(Stack::new(Item::COAL, 99));
    for n in 0..KEEP_MAX as i32 {
        let at = center((n * 2 + 1, FLOOR - 1)).offset(0., 2.99);
        let mut drop = Drop::new(Stack::with_dna(Item::SEED_APPLE, 1, 5), at);
        (drop.grounded, drop.keeps, drop.age) = (true, true, f64::from(n % 7));
        yard.drops.restore(drop);
    }
    yard.hero.position = center((500, FLOOR - 1));
    yard.drop(Item::STONE, 1, (501, FLOOR - 1));
    yard.wait(1.);
    let mortal: Vec<usize> = (0..KEEP_MAX)
        .filter(|&n| !yard.drops.list[n].keeps)
        .collect();
    assert_eq!(mortal, [6]);
}
