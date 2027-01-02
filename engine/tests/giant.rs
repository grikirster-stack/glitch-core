//! Большой Мур глазами игрока. Покадрово его сверяет examples/verify_mur.rs.
use mur_glitch_core::{
    ball::RADIUS,
    body::center,
    catalog::{
        balance::{GIANT_PAW_DMG, GIANT_PET_HEAL, GIANT_SMASH_TRIES, GIANT_WANDER},
        Item, Tile,
    },
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{Deed, GameWorld, Giant, Guest, Input, Mood, Player, Purse, Sower, Temper, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;

fn mur(world: &GameWorld) -> &Giant {
    world.giant.as_ref().expect("Мур на месте")
}

/// Утро на лугу у дома Мура. Котик стоит на столько точек правее.
fn meadow(right: f64) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.3);
    world.play(Input::default());
    let home = mur(&world).body.position;
    world.hero.teleport(home.offset(right, 10.));
    world.play(Input::default());
    world
}

/// То же, а рядом с хозяином мира стоит друг.
fn with_friend(right: f64, other: f64) -> GameWorld {
    let mut world = meadow(right);
    let guest = Guest {
        uid: FRIEND,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    world.join(guest);
    let home = mur(&world).body.position;
    as_cat(&mut world, 1, |world| {
        world.hero.teleport(home.offset(other, 10.))
    });
    world.play_turn(&[]);
    world
}

fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

/// Котик на этом месте один раз делает своё, остальные стоят. Ответ — что ему сказали.
fn once(world: &mut GameWorld, who: usize, input: Input) -> Vec<String> {
    let mut inputs = vec![Input::default(); world.players()];
    inputs[who] = input;
    world.play_turn(&inputs);
    let said = as_cat(world, who, |world| world.said.clone());
    world.play_turn(&[]);
    said
}

fn pet() -> Input {
    Input {
        touch: true,
        ..Input::default()
    }
}

fn slash(at: Vec2) -> Input {
    Input {
        hands: Hands {
            at,
            dig: true,
            place: false,
        },
        ..Input::default()
    }
}

fn wait(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[]);
        said.append(&mut world.said.clone());
    }
    said
}

/// Стена в столько клеток высотой перед Муром, между ним и котиком.
fn wall(world: &mut GameWorld, right: i32, tile: Tile) -> Vec<Cell> {
    let x = (mur(world).body.position.x() / 16.) as i32 + right;
    let ground = i32::from(world.land.surface[x as usize]);
    let cells: Vec<Cell> = (1..=4).map(|up| Cell { x, y: ground - up }).collect();
    for cell in &cells {
        world.set_tile(cell.x, cell.y, tile.0);
    }
    cells
}

fn is_whole(world: &GameWorld, cells: &[Cell], tile: Tile) -> bool {
    let mut cells = cells.iter();
    cells.all(|cell| world.cells.tile(cell.x, cell.y) == tile.0)
}

#[test]
fn a_calm_giant_strolls_near_his_home_and_naps_at_night() {
    let mut world = meadow(4000.);
    let home = mur(&world).body.position.x();
    let mut naps = 0;
    for _ in 0..90 {
        wait(&mut world, 1.);
        let giant = mur(&world);
        assert!((giant.body.position.x() - home).abs() <= GIANT_WANDER + 20.);
        assert!(!giant.is_angry());
        naps += usize::from(giant.temper == Temper::Naps);
        if world.clock.time < 0.6 {
            world.clock.time = 0.75;
        }
    }
    assert!(naps > 45, "{naps}");
}

#[test]
fn he_heals_every_cat_but_not_too_often() {
    let mut world = with_friend(24., -24.);
    for who in [0, 1] {
        as_cat(&mut world, who, |world| world.hero.hp = 30.);
        let said = once(&mut world, who, pet());
        assert!(said[0].ends_with("+25 здоровья"), "{said:?}");
        let said = once(&mut world, who, pet());
        assert!(said[0].contains("уже доволен"), "{said:?}");
        assert!((world.cat(who).hp - 30. - GIANT_PET_HEAL).abs() < 1.);
    }
}

#[test]
fn an_offended_giant_hits_and_forgives_for_an_apple() {
    let mut world = meadow(26.);
    let at = mur(&world).body.position;
    let said = once(&mut world, 0, slash(at));
    assert!(said[0].starts_with("ШШШ!") && mur(&world).is_angry());
    let hp = world.hero.hp;
    wait(&mut world, 1.);
    assert!(
        (hp - world.hero.hp - GIANT_PAW_DMG).abs() < 1.,
        "ударил лапой"
    );
    wait(&mut world, 1.);

    // Рядом стоит яблоня: в споре за E сердитый Мур с яблоком в лапе важнее.
    let near = mur(&world).body.position.offset(20., 10.);
    world.hero.teleport(near);
    let said = once(&mut world, 0, pet());
    assert!(said[0].contains("Угости его"), "{said:?}");
    world.bag.slots[0] = Stack::new(Item::APPLE, 2);
    let far = Cell { x: 5, y: 5 };
    assert_eq!(world.target(far).unwrap().deed, Deed::Giant);
    let said = once(&mut world, 0, pet());
    assert!(said[0].starts_with("Ням-ням!"), "{said:?}");
    assert_eq!(world.bag.count_of(Item::APPLE), 1);
    assert!(!mur(&world).is_angry());
}

#[test]
fn he_goes_after_the_one_who_hit_him() {
    let mut world = with_friend(-30., 60.);
    let at = mur(&world).body.position;
    let said = once(&mut world, 1, slash(at));
    assert!(said[0].starts_with("ШШШ!"));
    as_cat(&mut world, 1, |world| {
        world.hero.teleport(at.offset(200., 0.))
    });
    wait(&mut world, 1.5);
    let giant = mur(&world);
    assert!(giant.body.position.x() > at.x() + 40., "мимо хозяина мира");
    assert_eq!(world.cat(0).hp, 100.);
}

#[test]
fn a_wall_breaks_and_bedrock_holds() {
    for (tile, breaks) in [(Tile::DIRT, true), (Tile::BEDROCK, false)] {
        let mut world = meadow(26.);
        let at = mur(&world).body.position;
        once(&mut world, 0, slash(at));
        world.hero.teleport(at.offset(100., 0.));
        let cells = wall(&mut world, 3, tile);
        let said = wait(&mut world, 3.);
        assert_eq!(is_whole(&world, &cells, tile), !breaks, "{tile:?}");
        if breaks {
            let bangs = said.iter().filter(|words| words.starts_with("БАМ!"));
            assert_eq!(bangs.count(), 1, "{said:?}");
            let earth = world.catalog.drop(tile);
            let fallen = world
                .drops
                .list
                .iter()
                .filter(|drop| drop.stack.item == earth);
            assert_eq!(fallen.map(|drop| drop.stack.count).sum::<u32>(), 3);
        } else {
            wait(&mut world, 1.4 * f64::from(GIANT_SMASH_TRIES));
            assert!(!mur(&world).is_angry(), "сдался и пошёл домой");
        }
    }
}

#[test]
fn a_calm_giant_leaves_walls_alone() {
    let mut world = meadow(4000.);
    let right = wall(&mut world, 3, Tile::STONE);
    wait(&mut world, 40.);
    assert!(is_whole(&world, &right, Tile::STONE));
    // А заперли с двух сторон — выйдет.
    let left = wall(&mut world, -2, Tile::DIRT);
    let right = wall(&mut world, 2, Tile::DIRT);
    wait(&mut world, 60.);
    assert!(!is_whole(&world, &left, Tile::DIRT) || !is_whole(&world, &right, Tile::DIRT));
}

#[test]
fn a_ball_comes_back_and_a_swing_at_it_does_not_offend() {
    let mut world = meadow(120.);
    world.bag.slots[0] = Stack::new(Item::BALL, 1);
    let throw = Input {
        hands: Hands {
            at: world.hero.position.offset(0., -60.),
            dig: false,
            place: true,
        },
        ..Input::default()
    };
    once(&mut world, 0, throw);
    let paws = mur(&world).body.position.offset(16., 21. - RADIUS);
    let ball = &mut world.balls.list[0];
    (ball.position, ball.velocity) = (paws, Vec2::default());
    world.hero.teleport(paws.offset(18., -6.));
    once(&mut world, 0, slash(paws));
    assert!(!mur(&world).is_angry(), "взмах был по мячику");

    world.hero.teleport(paws.offset(110., -8.));
    let ball = &mut world.balls.list[0];
    (ball.position, ball.velocity) = (paws, Vec2::default());
    let said = wait(&mut world, 2.);
    assert!(
        said.iter()
            .any(|words| words.contains("играет с тобой в пас")),
        "{said:?}"
    );
    assert!(world.balls.list[0].position.x() > paws.x() + 40.);
}

#[test]
fn shades_run_from_him() {
    let mut world = meadow(4000.);
    world.clock.time = 0.75;
    let near = mur(&world).body.position.offset(60., 0.);
    let (x, y) = mur_glitch_core::body::cell_of(near);
    world.beckon(Cell { x, y }, Shadow::Echo);
    for _ in 0..600 {
        world.play(Input::default());
        if let Some(shade) = world.phantoms.first() {
            if shade.mood == Mood::Flee {
                assert!(center((x, y)).distance_to(shade.position) < 60.);
                return;
            }
        }
    }
    panic!("тень не испугалась");
}
