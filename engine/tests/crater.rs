//! Атомная бомба глазами игрока: воронка под открытым небом, что она обходит, склад бомб и фитиль из старого
//! файла. Клетка в клетку её сверяет examples/verify_crater.rs.
use mur_glitch_core::{
    catalog::{
        balance::{BLAST_CHAIN_BOMBS, BOMB_FUSE, BOMB_RADIUS, BOMB_WIDE_RADIUS},
        Item, Machine, Tile,
    },
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Omen, Player, Reply, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn top(world: &GameWorld, x: i32) -> i32 {
    world.land.surface[x as usize].into()
}

fn tile(world: &GameWorld, x: i32, y: i32) -> Tile {
    Tile(world.cells.tile(x, y))
}

/// Карта мастерской: взрывать в ней можно и у домов. Котик далеко слева.
fn workshop() -> GameWorld {
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    world.hero.teleport(mur_glitch_core::body::center((20, 4)));
    world
}

/// Ставит бомбу на землю или в воздух и поджигает.
fn arm(world: &mut GameWorld, cell: Cell) {
    world.build(Machine::AtomBomb, cell).unwrap();
    let i = world.building_at(cell).unwrap();
    assert_eq!(world.tend_fuse(i), Some(Reply::Fused(cell)));
}

/// Прожить столько секунд. Возвращает взрывы: на каком шаге и какая волна.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<(usize, i32)> {
    let mut bangs = Vec::new();
    for step in 0..(seconds / STEP).round() as usize {
        world.play(Input::default());
        bangs.extend(world.omens.iter().filter_map(|omen| match *omen {
            Omen::Blast { radius, .. } => Some((step, radius)),
            _ => None,
        }));
    }
    bangs
}

fn reopen(data: Variant) -> GameWorld {
    GameWorld::open(LegacySave { data }, PLAYER).unwrap()
}

#[test]
fn a_bomb_digs_a_crater_and_spares_what_was_built() {
    let mut world = workshop();
    let x = 450;
    let bomb = Cell {
        x,
        y: top(&world, x) - 1,
    };
    let chest = Cell {
        x: x + 12,
        y: top(&world, x + 12) - 1,
    };
    for Cell { x, y } in [bomb, chest] {
        world.set_tile(x, y, Tile::AIR.0);
        world.set_tile(x, y + 1, Tile::GRASS.0);
    }
    world.build(Machine::Chest, chest).unwrap();
    let hp = world.hero.hp;
    let blocks = |world: &GameWorld| {
        let tiles = world.cells.tiles().iter();
        tiles.filter(|&&tile| tile != Tile::AIR.0).count()
    };
    let before = blocks(&world);
    arm(&mut world, bomb);
    assert_eq!(live(&mut world, BOMB_FUSE - 0.1), []);
    assert_eq!(live(&mut world, 0.2).len(), 1);

    assert!(world.building_at(bomb).is_none(), "бомба потрачена");
    assert!(world.building_at(chest).is_some());
    let Cell { x: right, y } = chest;
    assert!(
        world.cells.solid(world.cells.tile(right, y + 1)),
        "сундук на опоре"
    );
    let depth = (1..12).take_while(|down| tile(&world, bomb.x, bomb.y + down) == Tile::AIR);
    assert!(depth.count() >= 4, "под бомбой воронка");
    assert!(blocks(&world) < before);
    let is_rubble = |item| matches!(item, Item::STONE | Item::SAND);
    let mut fallen = world.drops.list.iter();
    assert!(
        !fallen.any(|drop| is_rubble(drop.stack.item)),
        "воронка вещей не даёт"
    );
    assert_eq!(world.hero.hp, hp);

    // Над воронкой открылось небо, и файл это помнит.
    let open = |world: &GameWorld| {
        let columns = world.walls.iter().zip(&world.land.surface);
        columns.filter(|(wall, surface)| wall > surface).count()
    };
    assert!(open(&world) >= 10, "{}", open(&world));
    assert!(world.scenery.is_none(), "снимок сцены живёт один шаг");
    let again = reopen(world.save());
    assert_eq!(again.walls, world.walls);
    assert!(again.cells.tiles() == world.cells.tiles());
}

#[test]
fn a_store_blows_by_turns_and_the_spare_bombs_just_burn() {
    let mut world = workshop();
    let row = (0..14).map(|k| Cell {
        x: 300 + k * 3,
        y: 9,
    });
    for cell in row.clone().skip(1) {
        world.set_tile(cell.x, cell.y, Tile::AIR.0);
        world.build(Machine::AtomBomb, cell).unwrap();
    }
    arm(&mut world, Cell { x: 300, y: 9 });
    let bangs = live(&mut world, BOMB_FUSE + 8.);
    assert_eq!(bangs.len(), 1 + BLAST_CHAIN_BOMBS as usize);
    let gaps = bangs.windows(2).map(|pair| pair[1].0 - pair[0].0);
    assert!(gaps.min() >= Some(20), "вспышки не сливаются: {bangs:?}");
    let left = world.buildings.iter();
    assert_eq!(left.filter(|b| b.kind == Machine::AtomBomb).count(), 0);
}

/// Бомба, которую подожгли до широкой волны, догорает со своей прежней.
#[test]
fn a_fuse_from_an_old_file_keeps_its_small_wave() {
    let mut world = workshop();
    let cell = Cell { x: 500, y: 9 };
    arm(&mut world, cell);
    let left = live(&mut world, 1.0);
    assert!(left.is_empty());
    let mut old = world.save();
    let Some(Variant::Array(machines)) = old.get_mut("machines") else {
        panic!("в файле нет построек");
    };
    let is_bomb = |machine: &&mut Variant| machine.text("kind", "") == "AtomBomb";
    let bomb = machines.iter_mut().find(is_bomb).unwrap();
    assert!(bomb.flag("wide_fuse", false));
    bomb.set_or_drop("wide_fuse", None::<bool>);
    let waves = |data| {
        let bangs = live(&mut reopen(data), BOMB_FUSE);
        bangs
            .into_iter()
            .map(|(_, radius)| radius)
            .collect::<Vec<_>>()
    };
    assert_eq!(waves(world.save()), [BOMB_WIDE_RADIUS]);
    assert_eq!(waves(old), [BOMB_RADIUS]);
}
