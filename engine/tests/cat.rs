//! Котик и его тень без Godot: отпечаток сверенного рисунка и то, что видит игрок.
use mur_glitch_core::{
    body::Space,
    canvas::{Canvas, Draw, Rect},
    cat::{self, Gait, Look, Mood, Outfit, Pose, Stance},
    catalog::{Catalog, Rgba},
    hero::{Hero, Keys, Traits},
    math::Vec2,
    shadow,
    terrain::{tile::*, Biome, HEIGHT, WIDTH},
};

const STEP: f64 = 1. / 60.;

fn pose(facing: i32) -> Pose {
    Pose {
        facing,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    }
}

/// Котик и тень сложены из одних прямоугольников.
fn rects(canvas: &Canvas) -> impl Iterator<Item = (Rect, Rgba)> + '_ {
    canvas.list.iter().map(|draw| match *draw {
        Draw::Rect(rect, color) => (rect, color),
        _ => panic!("котик нарисован не прямоугольником"),
    })
}

fn drawn(look: u16, pose: &Pose, outfit: &Outfit) -> Vec<Rect> {
    let mut canvas = Canvas::default();
    cat::draw(&mut canvas, Look(look), pose, &Mood::default(), outfit);
    rects(&canvas).map(|(rect, _)| rect).collect()
}

#[test]
fn drawing_keeps_the_commands_checked_against_godot() {
    // Отпечаток снят, когда verify_cat совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте его с Godot, потом обновите число.
    let mut canvas = Canvas::default();
    for look in (0..=u16::MAX).step_by(257) {
        for biome in Biome::ALL {
            let (mood, outfit) = (Mood::default(), Outfit::of(biome));
            cat::draw(&mut canvas, Look(look), &pose(1), &mood, &outfit);
        }
    }
    let bits = rects(&canvas).flat_map(|(rect, color)| {
        let Rect { x, y, w, h } = rect;
        [x, y, w, h, color.r, color.g, color.b, color.a]
    });
    let hash = bits.fold(0xcbf2_9ce4_8422_2325_u64, |hash, value| {
        (hash ^ u64::from(value.to_bits())).wrapping_mul(0x0100_0000_01b3)
    });
    assert_eq!((canvas.list.len(), hash), FINGERPRINT);
}

const FINGERPRINT: (usize, u64) = (148_800, 0x9d68_4878_bd68_f6dd);

#[test]
fn cat_turned_left_is_a_mirror_image() {
    // У пятнистых окрасов пятно на лапке не отражается, поэтому берём Рыжика.
    let look = 0x0242;
    let right = drawn(look, &pose(1), &Outfit::of(Biome::Snow));
    let left = drawn(look, &pose(-1), &Outfit::of(Biome::Snow));
    let mirrored: Vec<Rect> = right
        .iter()
        .map(|rect| Rect {
            x: -rect.right(),
            ..*rect
        })
        .collect();
    assert_eq!(left, mirrored);
}

#[test]
fn cat_crouches_on_takeoff_and_blushes_when_hurt() {
    let catalog = Catalog::new(Biome::Meadow);
    let mut tiles = vec![AIR; WIDTH * HEIGHT];
    tiles[100 * WIDTH..].fill(STONE);
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let mut hero = Hero::new(Vec2::new(5000., 1589.));
    let mut gait = Gait::default();
    let mut live = |hero: &mut Hero, keys: Keys, steps: u32| {
        for _ in 0..steps {
            hero.step(&space, &(), &Traits::default(), keys, STEP);
            gait.step(hero, STEP);
        }
        (gait.pose(hero, Stance::Free), gait.mood())
    };
    let (standing, calm) = live(&mut hero, Keys::default(), 30);
    assert!(!standing.air && !standing.crouch && calm.hurt == 0.);
    let jump = Keys {
        jump: true,
        ..Keys::default()
    };
    let (takeoff, _) = live(&mut hero, jump, 2);
    assert!(takeoff.crouch && takeoff.air);
    let (flying, _) = live(&mut hero, jump, 5);
    assert!(!flying.crouch && flying.air);

    hero.position = Vec2::new(5000., 1000.);
    let (_, mood) = live(&mut hero, Keys::default(), 120);
    assert!(hero.hp < 100. && hero.on_ground, "упал без ушиба");
    let (_, faded) = live(&mut hero, Keys::default(), 30);
    assert!(mood.hurt > faded.hurt || faded.hurt == 0.);
}

#[test]
fn shadow_stays_on_the_ground_shrinks_and_stops_at_the_ledge() {
    let catalog = Catalog::new(Biome::Meadow);
    let mut tiles = vec![AIR; WIDTH * HEIGHT];
    // Уступ кончается на столбце 20, его верх — точка 1600.
    tiles[100 * WIDTH..100 * WIDTH + 20].fill(STONE);
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let strips = |x: f64, y: f64, grounded: bool| -> Vec<Rect> {
        let mut canvas = Canvas::default();
        shadow::draw(&mut canvas, &space, Vec2::new(x, y), grounded, shadow::CAT);
        rects(&canvas).map(|(rect, _)| rect).collect()
    };
    let standing = strips(200., 1600., true);
    assert_eq!(standing[0], Rect::new(193., 1600., 14., 1.));
    assert_eq!(standing[1], Rect::new(195., 1601., 10., 1.));
    let jumping = strips(200., 1560., false);
    assert_eq!(jumping[0].y, 1600.);
    assert!(jumping[0].w < standing[0].w);
    assert!(strips(200., 1480., false).is_empty(), "слишком высоко");
    let edge = strips(318., 1600., true);
    assert_eq!(edge[0].right(), 320., "тень висит над обрывом");
}
