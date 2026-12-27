//! Лепестки при рубке и сборе плодов, граница видимости и цветение.
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    catalog::{Item, Tile},
    dna,
    flora::{Flora, Petals},
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{GameWorld, Input, Player, Stage, STEP},
    worldgen::Cell,
};

/// Дерево на травяной площадке над лугом. Рядом никого, E и топор достают до ствола.
fn grove(seed: Item) -> (GameWorld, Flora, usize) {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new(4242, Biome::Meadow, player);
    for x in 96..=104 {
        for y in 0..10 {
            w.set_tile(x, y, Tile::AIR.0);
        }
        w.set_tile(x, 10, Tile::GRASS.0);
    }
    let n = w.plants.len();
    w.bag.slots[w.bag.selected] = Stack::new(seed, 1);
    w.sow_held(Cell { x: 100, y: 9 }).unwrap();
    let tree = &mut w.plants[n];
    w.hero.teleport(tree.root.offset(-24., -11.));
    w.clock.seconds += tree.kind.breed().grows;
    tree.fruit = tree.kind.breed().full;
    let flora = Flora::new(&Atlas::new(&[Style::default(); 8]));
    (w, flora, n)
}

fn picture(p: &Petals) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    p.draw(&mut canvas);
    canvas.list
}

#[test]
fn each_axe_strike_sheds_one_burst_and_felling_clears_the_air() {
    let (mut w, flora, n) = grove(Item::SEED_SAKURA);
    let at = w.plants[n].root.offset(0., -16.);
    assert_eq!(w.chop_target(at), Some(n));
    let hands = Hands {
        at,
        dig: true,
        place: false,
    };
    let mut p = Petals::new(n);
    let mut hits = Vec::new();
    let mut count = 0;
    for frame in 1..=105 {
        w.play(Input {
            hands,
            ..Input::default()
        });
        let tree = &w.plants[n];
        p.step(
            &flora,
            tree,
            w.land.biome,
            w.clock.seconds,
            w.hero.position,
            STEP,
        );
        let now = picture(&p).len();
        if !tree.alive {
            assert_eq!(now, 0);
            break;
        }
        // За первую секунду лепестки ещё не долетели до земли. Кроме удара,
        // за кадр может осыпаться один лепесток, пока их меньше 24.
        if frame <= 60 {
            let hit = w
                .ear
                .cues
                .iter()
                .any(|c| c.sound == Sound::Mine && c.at.is_none());
            if hit {
                hits.push(frame);
            }
            let expected = count + if hit { 18 } else { 0 };
            assert!(
                (expected..=expected + usize::from(expected < 24)).contains(&now),
                "шаг {frame}, было {count}, стало {now}, удар {hit}"
            );
        }
        count = now;
    }
    for frame in [18, 36, 54] {
        assert!(hits.contains(&frame), "удары: {hits:?}");
    }
    assert!(!w.plants[n].alive);
}

#[test]
fn harvest_at_the_edge_of_sight_shakes_once_when_the_tree_returns() {
    let (mut w, flora, n) = grove(Item::SEED_SAKURA);
    let (mut p, mut nearby) = (Petals::new(n), Petals::new(n));
    let root = w.plants[n].root;
    let step = |p: &mut Petals, w: &GameWorld, distance| {
        let eye = root.offset(distance, 0.);
        p.step(
            &flora,
            &w.plants[n],
            w.land.biome,
            w.clock.seconds,
            eye,
            STEP,
        );
    };
    step(&mut p, &w, 899.);
    step(&mut nearby, &w, 899.);
    let before = picture(&p).len();
    let pick = || Input {
        touch: true,
        ..Input::default()
    };
    w.play(pick());
    assert_eq!(w.plants[n].fruit, 3);
    for _ in 0..30 {
        step(&mut p, &w, 900.);
    }
    assert_eq!(p.time(), STEP);
    step(&mut p, &w, 899.);
    step(&mut nearby, &w, 899.);
    assert_eq!(picture(&p), picture(&nearby));
    assert_eq!(p.sway(), 2.);
    let after = picture(&p).len();
    assert!((before + 18..=before + 19).contains(&after));
    // Удержание E не срывает новую пару. Старое покачивание тоже не даёт нового вихря.
    w.play(pick());
    step(&mut p, &w, 899.);
    assert!(picture(&p).len() <= after + 1);
    // Вторая встряска выходит за предел 24. Сама по себе крона в этот кадр не осыпается.
    w.play(Input::default());
    step(&mut p, &w, 899.);
    let before = picture(&p).len();
    w.play(pick());
    step(&mut p, &w, 899.);
    assert_eq!(w.plants[n].fruit, 1);
    assert_eq!(picture(&p).len(), before + 18);
}

#[test]
fn rubber_only_sheds_as_an_adult_with_the_planters_colors() {
    let (mut w, flora, n) = grove(Item::SEED_RUBBER);
    let tree = &mut w.plants[n];
    let mut p = Petals::new(n);
    let grown = w.clock.seconds;
    let young = grown - tree.kind.breed().grows * 0.25;
    assert_eq!(tree.stage(young), Stage::Young(0.5));
    // Секунды достаточно для гарантированного осыпания, если оно разрешено.
    p.step(&flora, tree, Biome::Meadow, grown, tree.root, 1.);
    assert!(picture(&p).is_empty());
    tree.dna = dna::of(&[5; 56], 4);
    p.step(&flora, tree, Biome::Meadow, young, tree.root, 1.);
    assert!(picture(&p).is_empty());
    p.step(&flora, tree, Biome::Meadow, grown, tree.root, 1.);
    let colors = dna::petals(tree.dna);
    assert!(matches!(picture(&p).as_slice(), [Draw::Rect(_, color)] if colors.contains(color)));
}
