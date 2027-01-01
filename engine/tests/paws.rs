//! Копка и стройка глазами игрока. Покадровую сверку с Godot делает examples/verify_paws.rs.
use mur_glitch_core::{
    body::{center, TILE},
    catalog::{Catalog, Item, Tile},
    cells::{Cells, WATER_FULL},
    hero::{Hero, Traits, SIZE},
    inventory::{Inventory, Stack},
    paws::{Cell, Event, Hands, Land, Paws, Refusal},
    terrain::{Biome, HEIGHT, WIDTH},
};

const FLOOR: i32 = 100;
/// Столбец, в котором стоит герой.
const HOME: i32 = 100;

/// Ровная глина, на ней герой с вещью в лапе.
struct Yard {
    catalog: Catalog,
    cells: Cells,
    sheath: Vec<u8>,
    /// Клетка с постройкой и клетка фундамента.
    built: Cell,
    guarded: Cell,
    hero: Hero,
    bag: Inventory,
    paws: Paws,
    log: Vec<Event>,
}

impl Yard {
    fn new(held: Item, count: u32) -> Self {
        let catalog = Catalog::new(Biome::Meadow);
        let mut tiles = vec![Tile::AIR.0; WIDTH * HEIGHT];
        tiles[FLOOR as usize * WIDTH..].fill(Tile::DIRT.0);
        let mut spot = center((HOME, FLOOR - 1));
        spot.y = (f64::from(FLOOR) * TILE - SIZE.y() * 0.5 - 0.01) as f32;
        let mut bag = Inventory::new(10);
        bag.slots[0] = Stack::new(held, count);
        Self {
            cells: Cells::new(&catalog, tiles.into()),
            catalog,
            sheath: vec![0; WIDTH * HEIGHT],
            built: (0, 0),
            guarded: (0, 0),
            hero: Hero::new(spot),
            bag,
            paws: Paws::default(),
            log: Vec::new(),
        }
    }

    fn tile(&self, cell: Cell) -> Tile {
        Tile(self.cells.tile(cell.0, cell.1))
    }

    fn set(&mut self, cell: Cell, tile: Tile) {
        self.cells.set_tile(cell.0, cell.1, tile.0);
    }

    fn work(&mut self, hands: Hands, steps: usize) {
        let (built, guarded) = (self.built, self.guarded);
        let mut land = Land {
            workshop: false,
            free: false,
            catalog: &self.catalog,
            cells: &mut self.cells,
            sheath: &mut self.sheath,
            built: &|x, y| (x, y) == built,
            turns: &|_, _| false,
            guarded: &|x, y| (x, y) == guarded,
            yard: &|_, _| false,
            vent: &|_, _| false,
            soiled: &|_, _| false,
            pond: &|_, _, _| false,
        };
        let traits = Traits::default();
        let (hero, bag) = (&mut self.hero, &mut self.bag);
        for _ in 0..steps {
            self.paws
                .step(&mut land, hero, bag, &traits, hands, 1. / 60.);
            self.log.extend(&self.paws.events);
        }
    }

    fn dig(&mut self, cell: Cell, steps: usize) {
        let at = center(cell);
        let (dig, place) = (true, false);
        self.work(Hands { at, dig, place }, steps);
    }

    /// Нажимает правую кнопку на столько шагов и отпускает.
    fn place(&mut self, cell: Cell, steps: usize) {
        let at = center(cell);
        let (dig, place) = (false, true);
        self.work(Hands { at, dig, place }, steps);
        let place = false;
        self.work(Hands { at, dig, place }, 1);
    }

    fn refusals(&self) -> Vec<Refusal> {
        let refused = |event: &Event| match event {
            Event::Refused { why, .. } => Some(*why),
            _ => None,
        };
        self.log.iter().filter_map(refused).collect()
    }

    fn dropped(&self) -> Vec<(Item, Cell)> {
        let dropped = |event: &Event| match event {
            Event::Dropped { stack, at } => Some((stack.item, mur_glitch_core::body::cell_of(*at))),
            _ => None,
        };
        self.log.iter().filter_map(dropped).collect()
    }
}

#[test]
fn clay_gives_way_in_half_a_second_and_a_better_pick_is_faster() {
    let cell = (HOME + 1, FLOOR);
    let mut yard = Yard::new(Item::NONE, 0);
    yard.dig(cell, 29);
    assert_eq!(yard.tile(cell), Tile::DIRT);
    yard.dig(cell, 2);
    assert_eq!(yard.tile(cell), Tile::AIR);
    assert_eq!(yard.dropped(), [(Item::CLAY, cell)]);

    let mut yard = Yard::new(Item::NONE, 0);
    yard.bag.slots[20] = Stack::new(Item::CLAW_PICK_CRYSTAL, 1);
    yard.dig(cell, 17);
    assert_eq!(yard.tile(cell), Tile::AIR, "кирка работает и из рюкзака");
}

#[test]
fn letting_go_of_the_button_loses_the_progress() {
    let cell = (HOME + 1, FLOOR);
    let mut yard = Yard::new(Item::NONE, 0);
    for _ in 0..3 {
        yard.dig(cell, 20);
        yard.place(cell, 1);
    }
    assert_eq!(yard.tile(cell), Tile::DIRT);
}

#[test]
fn walls_foundations_and_distance_stop_the_paws() {
    let mut yard = Yard::new(Item::NONE, 0);
    // Клетка под верхней: сначала копается верхняя.
    yard.dig((HOME, FLOOR + 1), 1);
    assert_eq!(yard.paws.target, Some((HOME, FLOOR)));
    assert_eq!(yard.refusals(), [Refusal::Blocked]);

    yard.guarded = (HOME + 1, FLOOR);
    yard.log.clear();
    yard.place((HOME, FLOOR), 1);
    yard.dig((HOME + 1, FLOOR), 120);
    assert_eq!(yard.tile((HOME + 1, FLOOR)), Tile::DIRT);
    assert!(yard.refusals().contains(&Refusal::Guarded));
    assert_eq!(yard.paws.aim, None);
    yard.dig((HOME + 6, FLOOR), 120);
    assert_eq!(yard.tile((HOME + 6, FLOOR)), Tile::DIRT);
}

#[test]
fn a_denied_dig_flashes_once_until_the_next_press() {
    let mut yard = Yard::new(Item::NONE, 0);
    let cell = (HOME + 7, FLOOR - 1);
    yard.set(cell, Tile::STONE);
    let hover = Hands {
        at: center(cell),
        ..Hands::default()
    };
    yard.work(hover, 1);
    assert_eq!(yard.paws.denied(), None);
    yard.dig(cell, 1);
    assert_eq!(yard.paws.denied(), Some((cell, 0.3)));
    yard.dig(cell, 17);
    let (marked, left) = yard.paws.denied().unwrap();
    assert_eq!(marked, cell);
    assert!((left - 1. / 60.).abs() < 1e-12);
    yard.dig(cell, 2);
    assert_eq!(yard.paws.denied(), None);
    let blocked = Event::Refused {
        cell,
        why: Refusal::Blocked,
    };
    assert_eq!(yard.log, [blocked]);

    yard.work(hover, 1);
    yard.dig(cell, 1);
    assert_eq!(yard.paws.denied(), Some((cell, 0.3)));
    assert_eq!(yard.log, [blocked, blocked]);
}

#[test]
fn only_a_new_denied_cell_restarts_the_flash_while_held() {
    let mut yard = Yard::new(Item::NONE, 0);
    let front = (HOME, FLOOR);
    let behind = (HOME, FLOOR + 1);
    let deeper = (HOME, FLOOR + 2);
    yard.dig(behind, 1);
    assert_eq!(yard.paws.target, Some(front));
    assert_eq!(yard.paws.denied(), Some((behind, 0.3)));
    // Возврат через доступную клетку не считается новым нажатием.
    yard.dig(front, 5);
    yard.dig(behind, 1);
    let (marked, left) = yard.paws.denied().unwrap();
    assert_eq!(marked, behind);
    assert!((left - 0.2).abs() < 1e-12);
    assert_eq!(yard.refusals(), [Refusal::Blocked]);
    yard.dig(deeper, 1);
    assert_eq!(yard.paws.denied(), Some((deeper, 0.3)));
    assert_eq!(yard.refusals(), [Refusal::Blocked, Refusal::Blocked]);
}

#[test]
fn held_button_builds_a_wall_until_the_stack_runs_out() {
    let mut yard = Yard::new(Item::STONE, 2);
    for up in 0..3 {
        yard.place((HOME + 2, FLOOR - 1 - up), 5);
    }
    let wall = [1, 2, 3].map(|up| yard.tile((HOME + 2, FLOOR - up)));
    assert_eq!(wall, [Tile::STONE, Tile::STONE, Tile::AIR]);
    assert!(yard.bag.selected_stack().is_empty());

    // Зажатая кнопка ставит следующий блок через 0,16 секунды.
    let mut yard = Yard::new(Item::STONE, 9);
    let place = |x: i32| Hands {
        at: center((HOME + x, FLOOR - 1)),
        dig: false,
        place: true,
    };
    yard.work(place(2), 1);
    yard.work(place(3), 9);
    assert_eq!(yard.tile((HOME + 3, FLOOR - 1)), Tile::AIR);
    yard.work(place(3), 1);
    assert_eq!(yard.tile((HOME + 3, FLOOR - 1)), Tile::STONE);
}

#[test]
fn a_block_never_lands_in_the_hero_a_machine_or_another_block() {
    let mut yard = Yard::new(Item::STONE, 9);
    yard.built = (HOME + 2, FLOOR - 1);
    yard.place((HOME, FLOOR - 1), 1);
    yard.place((HOME, FLOOR - 2), 1);
    yard.place(yard.built, 1);
    yard.place((HOME + 1, FLOOR), 1);
    yard.place((HOME + 6, FLOOR - 1), 1);
    let expected = [
        Refusal::Hero,
        Refusal::Hero,
        Refusal::Busy,
        Refusal::Busy,
        Refusal::Far,
    ];
    assert_eq!(yard.refusals(), expected);
    assert_eq!(yard.bag.selected_stack().count, 9);
}

#[test]
fn a_felled_tree_gives_a_log_for_every_piece_of_the_trunk() {
    let mut yard = Yard::new(Item::NONE, 0);
    let x = HOME + 2;
    for up in 1..=6 {
        yard.set((x, FLOOR - up), Tile::TREE);
    }
    for (side, up) in [(-1, 7), (0, 7), (1, 7), (0, 8)] {
        yard.set((x + side, FLOOR - up), Tile::LEAVES);
    }
    yard.dig((x, FLOOR - 1), 70);
    let logs = yard.dropped();
    assert_eq!(logs.len(), 6);
    assert!(logs.iter().all(|&(item, _)| item == Item::LOG));
    assert!((1..=8).all(|up| yard.tile((x, FLOOR - up)) == Tile::AIR));
}

#[test]
fn a_bucket_carries_exactly_one_cell_of_water() {
    let mut yard = Yard::new(Item::BUCKET, 1);
    for x in [2, 3] {
        yard.set((HOME + x, FLOOR), Tile::WATER);
    }
    let volume = |yard: &Yard| -> u32 { yard.cells.water().iter().map(|&n| u32::from(n)).sum() };
    let before = volume(&yard);
    yard.place((HOME + 2, FLOOR), 1);
    assert_eq!(volume(&yard), before - u32::from(WATER_FULL));
    assert_eq!(yard.bag.selected_stack().item, Item::BUCKET_WATER);
    yard.place((HOME - 2, FLOOR - 1), 1);
    assert_eq!(volume(&yard), before);
    assert_eq!(yard.bag.selected_stack().item, Item::BUCKET);
    yard.place((HOME - 2, FLOOR), 1);
    assert_eq!(yard.refusals(), [Refusal::NotWater]);
}

#[test]
fn a_full_bag_leaves_the_fresh_bucket_at_the_feet() {
    let mut yard = Yard::new(Item::BUCKET, 2);
    yard.set((HOME + 2, FLOOR), Tile::WATER);
    for slot in &mut yard.bag.slots[1..] {
        *slot = Stack::new(Item::STONE, 99);
    }
    yard.place((HOME + 2, FLOOR), 1);
    assert_eq!(yard.dropped(), [(Item::BUCKET_WATER, (HOME, FLOOR - 1))]);
    assert_eq!(yard.bag.selected_stack(), Stack::new(Item::BUCKET, 1));
}

#[test]
fn the_shaper_turns_snow_around_but_never_into_the_hero() {
    let mut yard = Yard::new(Item::SHAPER, 1);
    let cell = (HOME + 2, FLOOR - 1);
    yard.set(cell, Tile::SNOW);
    let mut shapes = Vec::new();
    for _ in 0..4 {
        yard.place(cell, 30);
        shapes.push(yard.tile(cell));
    }
    let ring = [
        Tile::SNOW_RAMP_R,
        Tile::SNOW_RAMP_L,
        Tile::SNOW_HALF,
        Tile::SNOW,
    ];
    assert_eq!(shapes, ring, "одно нажатие — одна форма");

    // Полублок у самых лап снова станет целым и застрял бы в герое.
    yard.set((HOME, FLOOR - 1), Tile::SNOW_HALF);
    yard.hero.position.y -= 8.;
    yard.place((HOME, FLOOR - 1), 1);
    assert_eq!(yard.tile((HOME, FLOOR - 1)), Tile::SNOW_HALF);
    assert_eq!(yard.refusals(), [Refusal::Hero]);
}

#[test]
fn an_empty_paw_peels_the_sheath_off() {
    let cell = (HOME + 1, FLOOR - 3);
    let mut yard = Yard::new(Item::PLANK_WALL, 1);
    yard.place(cell, 1);
    assert_eq!(yard.sheath.iter().max(), Some(&2));
    yard.dig(cell, 1);
    assert_eq!(yard.sheath.iter().max(), Some(&0));
    assert_eq!(yard.dropped(), [(Item::PLANK_WALL, cell)]);
}

#[test]
fn food_heals_the_hurt_and_waits_for_the_healthy() {
    let mut yard = Yard::new(Item::PIE, 3);
    yard.place((HOME, FLOOR), 60);
    assert_eq!(yard.refusals(), [Refusal::Full]);
    yard.hero.hp = 10.;
    yard.place((HOME, FLOOR), 60);
    let healed = 10. + yard.catalog.item(Item::PIE).food;
    assert_eq!((yard.hero.hp, yard.bag.count_of(Item::PIE)), (healed, 2));
}

#[test]
fn machines_and_throws_are_left_to_their_systems() {
    for (item, cell) in [
        (Item::CHEST, (HOME + 2, FLOOR - 1)),
        (Item::NINJA_STAR, (HOME + 30, FLOOR - 9)),
        (Item::SEED_APPLE, (HOME + 2, FLOOR - 1)),
    ] {
        let mut yard = Yard::new(item, 5);
        yard.place(cell, 60);
        assert_eq!(yard.log, [Event::Foreign { cell, item }]);
        assert_eq!(yard.bag.selected_stack().count, 5);
    }
}
