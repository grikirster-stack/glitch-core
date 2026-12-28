//! Рисунки построек без Godot. Полная сверка с игрой — examples/verify_machines.rs.
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    catalog::{Catalog, Item, Machine, Place},
    godot::{Dictionary, Variant},
    legacy_save::LegacySave,
    machines::{Album, Burner, Clockwork, Eyes, Lock, Pen},
    skills::Skills,
    terrain::{tile, Biome, HEIGHT, WIDTH},
    world::{GameWorld, Player},
    worldgen::{self, World},
};

fn table(fields: &[(&str, Variant)]) -> Variant {
    let fields = fields.iter();
    let text = |value: &str| Variant::String(value.into());
    let fields = fields.map(|(key, value)| (text(key), value.clone()));
    Variant::Dictionary(Dictionary(fields.collect()))
}

/// Вид постройки и то, что о ней записано в файле.
type Saved<'a> = (&'a str, &'a [(&'a str, Variant)]);

/// Мир, где в небе стоят только эти постройки.
fn world(machines: &[Saved]) -> GameWorld {
    let land = World::generate_at(4242, Biome::Meadow, worldgen::Place::Surface);
    let empty = Variant::PackedByteArray(vec![0; WIDTH * HEIGHT]);
    let record = |(i, (kind, own)): (usize, &Saved)| {
        let mut fields = own.to_vec();
        fields.push(("kind", Variant::String((*kind).into())));
        fields.push(("cell", Variant::Vector2i([40 + i as i32 * 4, 4])));
        table(&fields)
    };
    let machines = machines.iter().enumerate().map(record).collect();
    let layers = [
        ("w", Variant::Int(WIDTH as i64)),
        ("h", Variant::Int(HEIGHT as i64)),
        ("village_mode", Variant::Int(0)),
        ("village_way", Variant::Int(1)),
        ("ski_arches", Variant::Int(1)),
        ("fluid", empty.clone()),
        ("explored", empty),
        ("tiles", Variant::PackedByteArray(land.tiles.into())),
    ];
    let data = [
        ("version", Variant::Int(3)),
        ("seed", Variant::Int(4242)),
        ("biome", Variant::String("meadow".into())),
        ("world", table(&layers)),
        ("machines", Variant::Array(machines)),
        ("player", table(&[])),
        ("game", table(&[])),
    ];
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    GameWorld::open(LegacySave { data: table(&data) }, player).unwrap()
}

fn album() -> Album {
    let atlas = Atlas::new(&[Style::default(); 8]);
    Album::new(&atlas, &Catalog::new(Biome::Meadow))
}

/// Что нарисовано на месте постройки `i`.
fn drawn(world: &GameWorld, i: usize, album: &Album) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    let cell = world.buildings[i].cell;
    Pen::new(&mut canvas, (cell.x, cell.y), 0.).building(world, i, album);
    canvas.list
}

/// То же, но сразу кистью.
fn by_hand(world: &GameWorld, i: usize, draw: impl Fn(&mut Pen)) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    let cell = world.buildings[i].cell;
    draw(&mut Pen::new(&mut canvas, (cell.x, cell.y), 0.));
    canvas.list
}

#[test]
fn every_building_of_the_catalog_is_drawn_in_the_world() {
    let catalog = Catalog::new(Biome::Meadow);
    let mut kinds: Vec<&str> = (0..Item::COUNT as u16)
        .filter_map(|id| match catalog.item(Item(id)).place {
            Place::Machine(kind) => Some(kind.key()),
            _ => None,
        })
        .collect();
    kinds.push(Machine::KeeperPost.key());
    assert_eq!(kinds.len(), 59);
    let machines: Vec<_> = kinds.iter().map(|&kind| (kind, &[][..])).collect();
    let (world, album) = (world(&machines), album());
    assert_eq!(world.buildings.len(), kinds.len());
    for (i, kind) in kinds.iter().enumerate() {
        assert!(drawn(&world, i, &album).len() >= 5, "{kind}");
    }
}

#[test]
fn a_building_looks_the_way_its_record_says() {
    let coal = i64::from(Item::COAL.0);
    let stack = Variant::Array(vec![Variant::Int(coal), Variant::Int(3)]);
    let fire = [
        ("color", Variant::Int(1)),
        ("burn_left", Variant::Float(11.)),
        ("fuel", Variant::Array(vec![stack])),
        ("dir", Variant::Int(6)),
    ];
    let world = world(&[
        ("Burner", &fire),
        ("Chest", &[("stash", Variant::Bool(true))]),
        ("Lever", &[("on", Variant::Bool(true))]),
        ("Barrel", &[("water", Variant::Float(2.))]),
        (
            "Clockwork",
            &[
                ("run", Variant::Int(3)),
                ("why", Variant::Int(1)),
                ("dir", Variant::Int(1)),
            ],
        ),
    ]);
    let album = album();
    let burner = Burner {
        dir: 6,
        color: 1,
        off: false,
        burn: 0.5,
        stock: 3,
    };
    let hands: [&dyn Fn(&mut Pen); 5] = [
        &|pen| pen.burner(&burner),
        &|pen| pen.chest(Lock::Own),
        &|pen| pen.lever(true, false),
        &|pen| pen.barrel(2),
        &|pen| {
            pen.clockwork(true, Clockwork::Stuck);
            // Пола рядом нет, и котик стоит у самого пульта.
            pen.clockwork_cat((0., 8.), true, false, Eyes::Stuck);
        },
    ];
    for (i, draw) in hands.into_iter().enumerate() {
        let kind = world.buildings[i].kind;
        assert_eq!(
            drawn(&world, i, &album),
            by_hand(&world, i, draw),
            "{kind:?}"
        );
    }
}

#[test]
fn a_rod_leans_to_the_hole_past_the_ice_frozen_to_the_bottom() {
    let mut world = world(&[("Rod", &[])]);
    let album = album();
    let cell = world.buildings[0].cell;
    // На воду удочка смотрит раз в две секунды.
    let look = |world: &mut GameWorld| {
        (0..=120).for_each(|_| world.step());
        world.rod(0).unwrap().water
    };
    // Слева у берега четыре столбца льда до дна, лунка — за ними, на пятой клетке.
    for reach in 1..=6 {
        world.set_tile(cell.x - reach, cell.y + 1, tile::ICE);
        world.set_tile(cell.x - reach, cell.y + 2, tile::STONE);
        world.set_tile(cell.x - reach, cell.y + 3, tile::STONE);
    }
    assert_eq!(look(&mut world), (0, 0), "воды рядом нет");
    assert_eq!(
        drawn(&world, 0, &album),
        by_hand(&world, 0, |pen| pen.rod(false, true))
    );
    world.set_tile(cell.x - 5, cell.y + 2, tile::WATER);
    assert_eq!(look(&mut world), (-5, 2), "лунка слева");
    let leans = by_hand(&world, 0, |pen| pen.rod(true, true));
    assert!(drawn(&world, 0, &album).starts_with(&leans));
    // Земля у берега в счёт идёт: за четырьмя клетками земли воды не видно.
    for reach in 1..=4 {
        world.set_tile(cell.x - reach, cell.y + 1, tile::STONE);
    }
    assert_eq!(look(&mut world), (0, 0), "вода далеко");
}
