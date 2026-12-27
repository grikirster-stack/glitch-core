//! Блок «старт» в мастерской (MapEditor.place_start, World.set_start, ADR-011).
use mur_glitch_core::{
    body::center,
    catalog::{Machine, Tile},
    editor::{
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    hero::Hurt,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Input, Player, Plight},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const A: Cell = Cell { x: 100, y: 8 };
const B: Cell = Cell { x: 106, y: 8 };

fn workshop() -> (GameWorld, Tools, History) {
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    for x in A.x..=B.x {
        w.set_tile(x, A.y + 1, Tile::STEEL.0);
    }
    let palette = Palette::new(&w.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.pick(&palette, Brush::Start);
    (w, tools, History::default())
}

fn standing(c: Cell) -> Vec2 {
    center((c.x, c.y)).offset(0., -4.)
}

fn reopen(tree: &Variant) -> GameWorld {
    let file = save::encode(tree);
    GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap()
}

#[test]
fn a_single_start_moves_only_on_a_fresh_press_and_can_be_undone() {
    let (mut w, mut tools, mut h) = workshop();
    let (camp, hero) = (w.spawn, w.hero.position);
    tools.step_size(4);
    h.stroke_to(&mut w, &tools, A, false, true);
    h.stroke_to(&mut w, &tools, B, false, false);
    assert!(h.finish(&w));
    assert_eq!((w.start_cell(), w.spawn), (Some(A), standing(A)));
    assert_eq!((h.painted, w.hero.position), (1, hero));
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(!h.finish(&w));
    h.stroke_to(&mut w, &tools, B, false, true);
    h.cancel(&mut w);
    assert_eq!(w.start_cell(), Some(A));
    h.stroke_to(&mut w, &tools, B, false, true);
    assert!(h.finish(&w));
    assert_eq!((w.start_cell(), w.spawn), (Some(B), standing(B)));
    assert!(h.undo(&mut w));
    assert_eq!((w.start_cell(), w.spawn), (Some(A), standing(A)));
    assert!(h.undo(&mut w));
    assert_eq!((w.start_cell(), w.spawn), (None, camp));
    assert!(h.redo(&mut w) && h.redo(&mut w));
    assert_eq!((w.start_cell(), w.spawn), (Some(B), standing(B)));
}

#[test]
fn a_legacy_custom_camp_survives_saving_the_flag_and_removing_it() {
    let (w, tools, mut h) = workshop();
    let camp = Vec2::new(718.25, 143.5);
    let mut tree = w.save();
    let land = tree.get_mut("world").unwrap();
    land.set_or_drop("camp_spawn", None::<Variant>);
    land.set_or_drop("start_cell", None::<Variant>);
    land.set("spawn_point", camp);
    let mut w = reopen(&tree);
    assert_eq!((w.start_cell(), w.camp_spawn()), (None, camp));
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(h.finish(&w));
    let mut loaded = reopen(&w.save());
    assert_eq!(loaded.camp_spawn(), camp);
    assert_eq!((loaded.start_cell(), loaded.spawn), (Some(A), standing(A)));
    let mut history = History::default();
    history.stroke_to(&mut loaded, &tools, A, true, true);
    assert!(history.finish(&loaded));
    let tree = loaded.save();
    let land = tree.get("world").unwrap();
    assert_eq!(land.get("start_cell"), Some(&Variant::Vector2i([-1, -1])));
    let cleared = reopen(&tree);
    assert_eq!((cleared.start_cell(), cleared.spawn), (None, camp));
}

#[test]
fn refusals_leave_the_previous_flag_and_history_alone() {
    let (mut w, tools, mut h) = workshop();
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(h.finish(&w));
    w.set_tile(101, A.y + 1, Tile::AIR.0);
    w.set_tile(102, A.y + 1, Tile::SNOW_HALF.0);
    w.set_tile(103, A.y + 1, Tile::SNOW_RAMP_R.0);
    w.set_tile(104, A.y - 1, Tile::STONE.0); // Не хватает места для головы.
    w.set_tile(105, A.y, Tile::STONE.0);
    w.build(Machine::Chest, B).unwrap();
    for x in [i32::MIN, 101, 102, 103, 104, 105, 106, i32::MAX] {
        let at = Cell { x, ..A };
        assert!(!w.start_fits(at));
        assert_eq!(
            h.stroke_to(&mut w, &tools, at, false, true),
            Some("Старт ставят туда, где котик может стоять: в свободную клетку над полом.")
        );
        assert!(!h.finish(&w));
    }
    assert_eq!((h.undo_len(), h.painted, w.start_cell()), (1, 1, Some(A)));
}

#[test]
fn the_flag_stays_above_a_painted_block_and_the_eraser_stops_at_it() {
    let (mut w, mut tools, mut h) = workshop();
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(h.finish(&w));
    let palette = Palette::new(&w.catalog, vec![]);
    let stone = Brush::Tile(Tile::STONE);
    tools.pick(&palette, stone);
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(h.finish(&w));
    assert!(!w.start_fits(A));
    assert_eq!(w.pipette(A, &palette), Ok(Some(Brush::Start)));
    // Возвращение ластика в ту же клетку в одном мазке не стирает второй слой.
    h.stroke_to(&mut w, &tools, A, true, true);
    h.stroke_to(&mut w, &tools, A, true, true);
    assert!(h.finish(&w));
    assert_eq!((h.erased, w.start_cell()), (1, None));
    assert_eq!(w.pipette(A, &palette), Ok(Some(stone)));
    assert!(h.undo(&mut w));
    assert_eq!(w.pipette(A, &palette), Ok(Some(Brush::Start)));
    assert!(h.redo(&mut w));
    assert_eq!(w.cells.tile(A.x, A.y), Tile::STONE.0);
}

#[test]
fn play_starts_at_the_flag_but_the_core_takes_priority_after_death() {
    let (mut w, tools, mut h) = workshop();
    h.stroke_to(&mut w, &tools, A, false, true);
    assert!(h.finish(&w));
    w.walk_from_editor(w.spawn);
    let mut game = w.play_map(PLAYER).unwrap();
    assert_eq!((game.hero.position, game.spawn), (standing(A), standing(A)));
    let wake = |game: &mut GameWorld| {
        game.hero.invuln = 0.;
        assert!(game.hero.strike(500., Vec2::default(), Hurt::Shadow));
        game.play(Input::default());
        game.wake_home();
        assert_eq!(game.plight, Some(Plight::Home));
        game.hero.position
    };
    let camp = game.camp_spawn();
    game.hero.teleport(camp);
    assert_eq!(wake(&mut game), standing(A));
    game.build(Machine::RainbowCore, B).unwrap();
    assert_eq!(wake(&mut game), standing(Cell { y: B.y - 1, ..B }));
    assert_eq!(game.start_cell(), Some(A));
}
