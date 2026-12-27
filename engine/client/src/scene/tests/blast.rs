//! Заряд в клиенте: подсказки, отсчёт над фитилём, вспышка и дрожь кадра, гриб и карта за фронтом волны.
use super::*;

const AT: Cell = Cell { x: 102, y: 13 };

fn plate(scene: &Scene) -> String {
    scene
        .plate()
        .map_or_else(String::new, |(_, lines)| lines.join("; "))
}

fn noted(scene: &Scene, words: &str) -> bool {
    scene.visible_notes().any(|note| note.starts_with(words))
}

/// Котик поставил заряд правой кнопкой.
fn place(scene: &mut Scene, item: Item, cell: Cell) {
    let slot = scene.world.bag.selected;
    scene.world.bag.slots[slot] = Stack::new(item, 2);
    scene.world.bag.seen.insert(item);
    let (left, top) = scene.corner();
    let half = SIZE / 2;
    let press = Press {
        at: (cell.x * SIZE + half - left, cell.y * SIZE + half - top),
        second: true,
        ..Press::default()
    };
    scene.step(|_| false, press);
    scene.world.bag.slots[slot] = Stack::EMPTY;
    let away = Press {
        at: (10, 10),
        ..Press::default()
    };
    scene.step(|_| false, away);
}

#[test]
fn a_charge_tells_how_to_light_it_and_how_long_is_left() {
    let mut scene = terrace();
    place(&mut scene, Item::DYNAMITE, AT);
    assert!(noted(&scene, "Заряд стоит. E - поджечь фитиль"));
    let idle = "Взрыв через 3 с. Фитиль зажжёт и луч; E - поджечь, X - забрать";
    assert_eq!(plate(&scene), idle);

    scene.step(|a| a == Action::Use, Press::default());
    assert!(noted(&scene, "Фитиль горит! Отбеги: взрыв через 3 с"));
    live(&mut scene, 1.);
    assert_eq!(plate(&scene), "Фитиль горит: 2 с; E - потушить");
    // Буква E стоит над табличкой с отсчётом.
    brightness(&mut scene);
    let (_, (_, key)) = scene.marked().unwrap();
    assert!(key + 14 <= AT.y * SIZE + SIZE / 2 - 25 - scene.corner().1);
    scene.step(|a| a == Action::Use, Press::default());
    assert!(noted(&scene, "Фитиль потушен"));
    assert_eq!(plate(&scene), idle);

    // Дальше, чем достаёт E, игра зовёт подойти.
    place(&mut scene, Item::DYNAMITE, Cell { x: 104, ..AT });
    assert!(noted(&scene, "Заряд стоит. Подойди: E - поджечь фитиль"));
}

#[test]
fn a_bomb_warns_how_far_it_reaches() {
    let mut scene = terrace();
    place(&mut scene, Item::ATOM_BOMB, AT);
    assert!(noted(&scene, "Заряд стоит. E - поджечь фитиль"));
    let idle = "Взрыв через 6 с. Фитиль зажжёт и луч; E - поджечь, X - забрать";
    assert_eq!(plate(&scene), idle);
    scene.step(|a| a == Action::Use, Press::default());
    assert!(noted(
        &scene,
        "Осторожно: волна до 159 клеток. Взрыв через 6 с"
    ));
    live(&mut scene, 1.);
    assert_eq!(plate(&scene), "Фитиль горит: 5 с; E - потушить");
}

/// Под грибом карта меняется за фронтом волны, а камера смотрит на воронку и возвращается к котику.
#[test]
fn a_bomb_grows_a_mushroom_behind_the_front() {
    for tired in [false, true] {
        let mut scene = terrace();
        let mut profile = Profile::read(&ConfigFile::default());
        profile.less_glitch = tired;
        scene.obey(&profile);
        // Луг в стороне от домов.
        let world = &mut scene.world;
        let ground = |world: &GameWorld, x: usize| i32::from(world.land.surface[x]);
        let y = ground(world, 206) * SIZE - 11;
        world
            .hero
            .teleport(Vec2::new(206.5 * f64::from(SIZE), y.into()));
        let bomb = Cell {
            x: 217,
            y: ground(world, 217) - 1,
        };
        world.set_tile(bomb.x, bomb.y, Tile::AIR.0);
        world.build(Machine::AtomBomb, bomb).unwrap();
        world.tend_fuse(world.building_at(bomb).unwrap());
        while scene.world.building_at(bomb).is_some() {
            scene.cues.clear();
            scene.step(|_| false, Press::default());
        }
        let waits = |scene: &Scene| {
            let rows = 0..terrain::HEIGHT as i32;
            let cells = rows.flat_map(|y| (138..=296).map(move |x| (x, y)));
            cells
                .filter(|&(x, y)| scene.atoms.slot(x, y).is_some())
                .count()
        };
        let smoke = |scene: &Scene| {
            let mut canvas = mur_glitch_core::canvas::Canvas::default();
            scene.atoms.draw(&mut canvas, scene.frame(), tired);
            let blobs = canvas
                .list
                .iter()
                .filter(|draw| matches!(draw, Draw::Blob(..)));
            blobs.count()
        };
        let glance = |scene: &Scene| {
            let shift = scene.atoms.shift(scene.world.hero.position, scene.half());
            shift.x()
        };
        let far = waits(&scene);
        assert!(far > 500, "фронт только вышел: {far}");
        live(&mut scene, 0.6);
        assert!((1..far * 9 / 10).contains(&waits(&scene)));
        assert!(smoke(&scene) > 5);
        assert_eq!(glance(&scene) > 40., !tired);
        live(&mut scene, 0.7);
        assert_eq!(waits(&scene), 0);
        live(&mut scene, 4.);
        assert_eq!((smoke(&scene), glance(&scene)), (0, 0.));
        let count = |sound| scene.cues.iter().filter(|cue| cue.sound == sound).count();
        assert_eq!([Sound::Blast, Sound::AtomRumble].map(count), [1, 1]);
    }
}

#[test]
fn a_blast_flashes_and_shakes_but_spares_tired_eyes() {
    for tired in [false, true] {
        let mut scene = terrace();
        let mut profile = Profile::read(&ConfigFile::default());
        profile.less_glitch = tired;
        scene.obey(&profile);
        place(&mut scene, Item::DYNAMITE, AT);
        scene.step(|a| a == Action::Use, Press::default());
        live(&mut scene, 2.9);
        assert_eq!(scene.shake, 0.);
        scene.cues.clear();
        let hp = scene.world.hero.hp;
        live(&mut scene, 0.15);
        assert_eq!((scene.shake > 0., scene.flash), (!tired, 0.));
        assert_eq!(scene.world.hero.hp, hp);
        let thunder = scene.cues.iter().filter(|cue| cue.sound == Sound::Blast);
        assert_eq!(thunder.count(), 1);
        let mut canvas = mur_glitch_core::canvas::Canvas::default();
        let view = scene.frame();
        scene.sparks.draw(&mut canvas, &scene.world, view);
        let flash = |draw: &&Draw| matches!(draw, Draw::Circle { radius, .. } if *radius > 30.);
        assert_eq!(
            canvas.list.iter().filter(flash).count(),
            usize::from(!tired)
        );
    }
}
