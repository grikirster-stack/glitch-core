//! Ночь в клиенте: импульс с клавиши и с кнопки, ушиб, подсказка о тени и её рисунок.
use super::{hud::HUNTED, *};
use crate::{worlds, App, BUTTONS};
use mur_glitch_core::{
    catalog::Tile, godot::ConfigFile, night::Shadow, profile::Profile, terrain::Biome,
};

/// Котик на стальной площадке в небе, вокруг ни растений, ни построек.
fn terrace() -> Scene {
    const FLOOR: i32 = 14;
    let player = worlds::player(&Profile::read(&ConfigFile::default()));
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    for x in 60..140 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = Vec2::new(1608., f64::from(FLOOR * SIZE - 11));
    Scene::new(Rc::new(Gallery::new()), world, Look(0), None)
}

fn live(scene: &mut Scene, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        scene.step(|_| false, Press::default());
    }
}

/// Тень выходит из пара столькими клетками правее котика.
fn call(scene: &mut Scene, right: i32, kind: Shadow) {
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.beckon(Cell { x: x + right, y }, kind);
    live(scene, 2.1);
    assert!(!scene.world.phantoms.is_empty());
}

#[test]
fn pulse_comes_from_the_key_the_button_and_a_short_tap() {
    let dir = std::env::temp_dir().join(format!("mur-pulse-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    app.toggle_atlas();
    app.enter(None);
    fn charge(app: &mut App) -> f64 {
        app.advance(17);
        app.scene.as_ref().unwrap().world.charge()
    }
    let recharge = |app: &mut App| {
        app.scene.as_mut().unwrap().world.hero.pulse = 0.;
        assert_eq!(charge(app), 1.);
    };
    recharge(&mut app);
    app.key(Action::Place, true);
    assert!(charge(&mut app) < 0.1, "клавиша Q");
    app.key(Action::Place, false);
    recharge(&mut app);
    let (_, x, y) = BUTTONS[9];
    // Палец коснулся и отпустил между кадрами.
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
    assert!(charge(&mut app) < 0.1, "кнопка на экране");
    recharge(&mut app);

    // Окно открыто: Q бросает вещь, а не пугает теней. Нажатую до него клавишу окно не слышит.
    app.key(Action::Bag, true);
    app.key(Action::Place, true);
    assert_eq!(charge(&mut app), 1.);
    app.key(Action::Bag, false);
    app.key(Action::Bag, true);
    assert_eq!(charge(&mut app), 1., "её нажали ещё в окне");
    app.key(Action::Place, false);
    assert!(!app.pressed(Action::Place) && !app.pressed(Action::Pulse));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_bite_reddens_and_shakes_the_screen_for_a_moment() {
    let mut scene = terrace();
    live(&mut scene, 0.1);
    let calm = scene.corner();
    let hp = scene.world.hero.hp;
    assert!(scene.world.hero.strike(12., Vec2::default(), Hurt::Shadow));
    scene.feel(hp);
    assert_eq!((scene.flash, scene.bitten), (1., BITTEN));
    let mut seen = Vec::new();
    while scene.shake > 0. {
        let (x, y) = scene.corner();
        assert!((x - calm.0).abs() <= 4 && (y - calm.1).abs() <= 4);
        seen.push((x, y));
        scene.feel(scene.world.hero.hp);
    }
    assert!(seen.len() == 14 && seen.iter().any(|&corner| corner != calm));
    assert_eq!(scene.corner(), calm);
    // У края мира камера трясётся внутрь, а не за край.
    scene.camera = (0., f64::from(EDGE.1));
    scene.shake = SHAKE;
    let (x, y) = scene.corner();
    assert!(x >= 0 && y <= EDGE.1);
    live(&mut scene, 0.5);
    assert_eq!(scene.flash, 0.);
}

#[test]
fn warning_keeps_the_doppel_a_secret_until_it_bites() {
    let mut scene = terrace();
    call(&mut scene, 6, Shadow::Doppel);
    assert!(scene.world.phantoms[0].hunts() && scene.warning().is_none());
    scene.bitten = BITTEN;
    assert!(scene.warning().is_some());

    let mut scene = terrace();
    assert!(scene.warning().is_none());
    call(&mut scene, 7, Shadow::Burrower);
    assert!(scene.warning().is_some());
    let at = scene.world.phantoms[0].position;
    let far = at.offset(HUNTED + 1., 0.);
    scene.world.hero.position = far;
    assert!(scene.warning().is_none(), "далеко — не страшно");
}

#[test]
fn shades_are_drawn_only_near_the_frame() {
    let mut scene = terrace();
    call(&mut scene, 6, Shadow::Doppel);
    let commands = |scene: &mut Scene| {
        scene.settle();
        scene.sketch.list.len()
    };
    let near = commands(&mut scene);
    let shade = scene.world.phantoms.remove(0);
    let empty = commands(&mut scene);
    // Сам двойник и имя над ним, точка за точкой.
    assert!(near > empty + 200, "{near} и {empty}");
    scene.world.phantoms.push(shade);
    scene.world.phantoms[0].position.x += 900.;
    assert_eq!(commands(&mut scene), empty);
}
