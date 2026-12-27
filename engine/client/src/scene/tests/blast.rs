//! Заряд в клиенте: подсказки, отсчёт над фитилём, вспышка и дрожь кадра.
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
fn place(scene: &mut Scene, cell: Cell) {
    let slot = scene.world.bag.selected;
    scene.world.bag.slots[slot] = Stack::new(Item::DYNAMITE, 2);
    scene.world.bag.seen.insert(Item::DYNAMITE);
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
    place(&mut scene, AT);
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
    place(&mut scene, Cell { x: 104, ..AT });
    assert!(noted(&scene, "Заряд стоит. Подойди: E - поджечь фитиль"));
}

#[test]
fn a_blast_flashes_and_shakes_but_spares_tired_eyes() {
    for tired in [false, true] {
        let mut scene = terrace();
        let mut profile = Profile::read(&ConfigFile::default());
        profile.less_glitch = tired;
        scene.obey(&profile);
        place(&mut scene, AT);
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
