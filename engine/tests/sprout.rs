//! Первый росток света глазами игрока: где его посадить, куда поставить горелку, что взять в лапу и чем её растопить.
//! В Godot карточка мест не показывает, вещь для дела ищут в рюкзаке сами, а в пустой горелке щёлкает рубильник.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Input, KnockStage, Player, Reply, Work, STEP},
    worldgen::{Cell, Sign},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 40;
const HOME: i32 = 100;

/// Котик на ровном лугу вдали от лагеря. Подарок снизу он уже взял, а рюкзак у него пуст. Рядом — всё, что ему сказали.
struct Garden(GameWorld, Vec<String>);

impl Garden {
    fn new() -> Self {
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        for x in HOME - 70..=HOME + 90 {
            world.land.surface[x as usize] = FLOOR.try_into().unwrap();
            for y in 0..FLOOR {
                world.set_tile(x, y, Tile::AIR.0);
            }
            for y in FLOOR..FLOOR + 5 {
                world.set_tile(x, y, Tile::DIRT.0);
            }
        }
        world.plants.clear();
        world.bag.slots.fill(Stack::EMPTY);
        world.knock.stage = KnockStage::Done;
        (world.clock.day, world.clock.time) = (2, 0.3);
        let mut garden = Self(world, Vec::new());
        garden.stand(HOME);
        garden.live(0.5);
        garden
    }

    fn stand(&mut self, x: i32) {
        self.0.hero.teleport(at(x).offset(0., -3.));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.0.hero.hp = self.0.traits.max_hp;
            self.0.play(Input::default());
            self.1.append(&mut self.0.said);
        }
    }

    /// Вещь лежит в самой глубине рюкзака, а в лапе камень.
    fn hide(&mut self, item: Item, count: u32) {
        let bag = &mut self.0.bag;
        let deep = bag.open() - 1;
        (bag.selected, bag.slots[0]) = (0, Stack::new(Item::STONE, 1));
        bag.slots[deep] = Stack::new(item, count);
    }

    fn card(&mut self) -> Card {
        self.0.now(false).unwrap()
    }

    /// Дело и столбец, на который показывает рамка.
    fn asks(&mut self) -> (String, i32) {
        let card = self.card();
        let (x, y) = cell_of(card.at.unwrap());
        assert_eq!(y, FLOOR - 1, "{}", card.text);
        (card.text, x)
    }

    fn build(&mut self, kind: Machine, x: i32) -> usize {
        self.0.build(kind, cell(x)).unwrap();
        self.0.building_at(cell(x)).unwrap()
    }

    /// Нажать E у постройки.
    fn press(&mut self, i: usize) -> Option<Reply> {
        let cell = self.0.buildings[i].cell;
        let reply = self.0.touch(cell, true);
        self.0.touch(cell, false);
        reply
    }

    /// Сколько угля в топке и включена ли горелка.
    fn burner(&self, i: usize) -> (u32, bool) {
        let Work::Burner(burner) = &self.0.buildings[i].work else {
            panic!("это горелка");
        };
        let coal = burner.fuel.iter().map(|stack| stack.count).sum();
        (coal, burner.enabled)
    }
}

fn cell(x: i32) -> Cell {
    Cell { x, y: FLOOR - 1 }
}

fn at(x: i32) -> mur_glitch_core::math::Vec2 {
    center((x, FLOOR - 1))
}

/// Место показывают чуть в стороне от котика, и пока он идёт туда, оно не убегает. Встал прямо на него — под собой
/// росток не посадить, и рамка отходит.
#[test]
fn the_frame_waits_for_the_cat_and_steps_aside() {
    let mut garden = Garden::new();
    garden.hide(Item::LIGHT_BUD, 1);
    let site = HOME + 2;
    let plant = |x: i32| ("Посади росток света".to_owned(), x);
    assert_eq!(garden.asks(), plant(site));
    for x in [HOME - 5, HOME + 1] {
        garden.stand(x);
        assert_eq!(garden.asks(), plant(site), "котик в столбце {x}");
    }
    garden.stand(site);
    let (_, aside) = garden.asks();
    assert_eq!((aside - site).abs(), 2);
    // Ушёл далеко — место ищут рядом с ним.
    garden.stand(HOME + 60);
    assert_eq!(garden.asks(), plant(HOME + 62));
}

/// У Большого дерева ростку тесно: забор, указатель, радисты. Место зовут искать за ними, но недалеко.
#[test]
fn the_sprout_stands_clear_of_the_yard_and_the_aerial() {
    for seed in [1000, 1037, 1518] {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.bag.slots.fill(Stack::EMPTY);
        world.bag.slots[0] = Stack::new(Item::LIGHT_BUD, 1);
        world.knock.stage = KnockStage::Done;
        (world.clock.day, world.clock.time) = (2, 0.3);
        for _ in 0..(1. / STEP) as usize {
            world.play(Input::default());
        }
        let camp = world.land.camp.x;
        let mast = world.aerial.site.expect("радисты пришли").mast.x;
        let card = world.now(false).unwrap();
        assert_eq!(card.text, "Посади росток света");
        let (x, _) = cell_of(card.at.unwrap());
        assert!(
            (16..=60).contains(&(x - camp).abs()),
            "{seed}: {}",
            x - camp
        );
        assert!((x - mast).abs() >= 4, "{seed}: у антенны");
    }
}

/// За указателем ростка не видно, а из вентиляции лезут тени.
#[test]
fn the_sprout_needs_a_quiet_open_place() {
    let mut garden = Garden::new();
    garden.hide(Item::LIGHT_BUD, 1);
    garden.0.land.signs.push(Sign {
        cell: cell(HOME + 2),
        title: String::new(),
        notice: String::new(),
    });
    let (_, x) = garden.asks();
    assert_eq!(x, HOME - 2);
    garden.0.land.vents.push(cell(HOME - 2));
    let (_, x) = garden.asks();
    assert!((x - (HOME - 2)).abs() >= 6, "{x}");
}

/// Рамка стоит там, откуда луч попадает в росток сам: через клетку слева. Слева занято — справа, и тогда горелку
/// поворачивают.
#[test]
fn the_burner_stands_where_its_beam_finds_the_sprout() {
    let mut garden = Garden::new();
    let bud = garden.build(Machine::LightBud, HOME + 10);
    garden.0.bag.slots[0] = Stack::new(Item::BURNER, 1);
    let burner = |x: i32| ("Поставь горелку у ростка".to_owned(), x);
    assert_eq!(garden.asks(), burner(HOME + 8));
    // Котик стоит на этом месте — соседнее не хуже.
    garden.stand(HOME + 8);
    assert_eq!(garden.asks(), burner(HOME + 9));

    let own = garden.build(Machine::Burner, HOME + 8);
    garden.live(1.);
    let grows = |garden: &Garden| {
        let told = garden.1.iter();
        told.filter(|line| line.starts_with("Росток потянулся к лучу!"))
            .count()
    };
    assert_eq!(grows(&garden), 0);
    garden.0.feed(own, Stack::new(Item::COAL, 3));
    garden.live(3.);
    assert_eq!(grows(&garden), 1, "сказали один раз");
    let Work::Bud(sprout) = &garden.0.buildings[bud].work else {
        panic!("это росток");
    };
    assert!(sprout.lit != 0 && sprout.grow > 0., "луч попал сам");

    let mut garden = Garden::new();
    garden.build(Machine::LightBud, HOME + 10);
    garden.0.set_tile(HOME + 9, FLOOR - 1, Tile::STONE.0);
    garden.0.bag.slots[0] = Stack::new(Item::BURNER, 1);
    assert_eq!(garden.asks(), burner(HOME + 12));
    let own = garden.build(Machine::Burner, HOME + 12);
    garden.0.feed(own, Stack::new(Item::COAL, 3));
    assert_eq!(garden.asks().0, "Поверни горелку к ростку");
}

/// Просят посадить, поставить или положить — карточка помнит, что для этого взять в лапу. А накопать — нет.
#[test]
fn the_card_knows_what_the_paw_needs() {
    let mut garden = Garden::new();
    garden.hide(Item::LIGHT_BUD, 1);
    let asks = |garden: &mut Garden| {
        let card = garden.card();
        (card.text, card.paw)
    };
    let plant = ("Посади росток света".to_owned(), Some(Item::LIGHT_BUD));
    assert_eq!(asks(&mut garden), plant);
    garden.build(Machine::LightBud, HOME + 10);
    garden.hide(Item::STONE, 2);
    assert_eq!(asks(&mut garden), ("Накопай 4 камня".to_owned(), None));
    garden.hide(Item::BURNER, 1);
    let put = ("Поставь горелку у ростка".to_owned(), Some(Item::BURNER));
    assert_eq!(asks(&mut garden), put);
    garden.build(Machine::Burner, HOME + 8);
    garden.hide(Item::COAL, 5);
    let feed = ("Положи уголь в горелку".to_owned(), Some(Item::COAL));
    assert_eq!(asks(&mut garden), feed);
}

/// E у пустой горелки: котик достаёт уголь из рюкзака, что бы ни держал в лапе. Угля нет — горелка не гаснет молча, а
/// просит топлива.
#[test]
fn an_empty_burner_takes_coal_from_the_bag() {
    for paw in [Stack::EMPTY, Stack::new(Item::STONE, 1)] {
        let mut garden = Garden::new();
        let i = garden.build(Machine::Burner, HOME + 1);
        let wants = Some(Reply::Status(cell(HOME + 1)));
        garden.0.bag.slots[0] = paw;
        assert_eq!((garden.press(i), garden.burner(i)), (wants, (0, true)));

        garden.hide(Item::COAL, 5);
        garden.0.bag.slots[0] = paw;
        let loaded = Some(Reply::Loaded(cell(HOME + 1)));
        assert_eq!(garden.press(i), loaded);
        assert_eq!(garden.0.bag.count_of(Item::COAL), 0);
        garden.live(0.2);
        // Один уголёк уже горит.
        assert_eq!(garden.burner(i), (4, true));
        assert_eq!(garden.0.bag.selected_stack(), paw);
    }

    // Горит — E пустой лапой гасит её, как и раньше.
    let mut garden = Garden::new();
    let i = garden.build(Machine::Burner, HOME + 1);
    garden.0.feed(i, Stack::new(Item::COAL, 3));
    garden.0.bag.slots[4] = Stack::new(Item::COAL, 5);
    let switched = Some(Reply::Switched(cell(HOME + 1)));
    assert_eq!(garden.press(i), switched);
    assert!(!garden.burner(i).1);
    assert_eq!(garden.0.bag.count_of(Item::COAL), 5);

    // А в Godot рубильник щёлкает и в пустой.
    let mut godot = Garden::new();
    godot.0.bell_only = true;
    let i = godot.build(Machine::Burner, HOME + 1);
    godot.0.bag.slots[4] = Stack::new(Item::COAL, 5);
    assert_eq!((godot.press(i), godot.burner(i)), (switched, (0, false)));
}

/// Пустую горелку когда-то выключили. Уголь её зажигает — и из лапы, и со дна рюкзака: искать рубильник незачем. А с
/// топливом внутри её выключили нарочно, и она ждёт.
#[test]
fn coal_lights_a_burner_that_was_off_and_empty() {
    let loaded = Some(Reply::Loaded(cell(HOME + 1)));
    // Где уголь, сколько его уже в топке, игра ли это на Godot — и горит ли она потом.
    let cases = [
        (0, 0, false, true),
        (4, 0, false, true),
        (0, 2, false, false),
        (0, 0, true, false),
    ];
    for (slot, had, is_godot, burns) in cases {
        let mut garden = Garden::new();
        garden.0.bell_only = is_godot;
        let i = garden.build(Machine::Burner, HOME + 1);
        let Work::Burner(burner) = &mut garden.0.buildings[i].work else {
            panic!("это горелка");
        };
        burner.enabled = false;
        garden.0.feed(i, Stack::new(Item::COAL, had));
        garden.0.bag.slots[slot] = Stack::new(Item::COAL, 5);
        assert_eq!(garden.press(i), loaded);
        garden.live(0.2);
        // Один уголёк уже горит.
        let left = had + 5 - u32::from(burns);
        assert_eq!(garden.burner(i), (left, burns), "{slot} {had} {is_godot}");
    }
}
