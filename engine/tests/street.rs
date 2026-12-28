//! Улица без Godot: отпечаток сверенных рисунков и то, что видно в кадре.
//! Места вещей и сотни рисунков со своими данными сверяет examples/verify_street.rs.
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw, Rect},
    houses::Moment,
    math::Vec2,
    street::{self, CabinLook, Fountain, Skeleton, Street, Thing, Wreck},
    terrain::Biome,
    worldgen::{Cell, World},
};

fn street(land: &World) -> Street {
    Street::new(land, &Atlas::new(&[Style::default(); 8]))
}

fn drawn(street: &Street, layer: i32, frame: Rect, has_yard: bool) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    street.draw(&mut canvas, layer, frame, Moment::default(), has_yard, None);
    canvas.list
}

/// Середина рамки команды.
fn middle(draw: &Draw) -> (f32, f32) {
    let area = draw.bounds();
    (area.x + area.w * 0.5, area.y + area.h * 0.5)
}

const EVERYTHING: Rect = Rect::new(-1e4, -1e4, 4e4, 4e4);

#[test]
fn pictures_keep_the_bytes_checked_against_godot() {
    // Отпечаток снят, когда verify_street совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте его с Godot, потом обновите число.
    let mut canvas = Canvas::default();
    street::sign(&mut canvas);
    street::signpost(
        &mut canvas,
        &street(&World::generate(3, Biome::Meadow)).boards,
    );
    street::bell(&mut canvas);
    street::mast(&mut canvas, 336.);
    street::lift(&mut canvas, 336.);
    Skeleton::new().draw_body(&mut canvas);
    Skeleton::new().draw_ribs(&mut canvas);
    let mut fountain = Fountain::new();
    fountain.flowers = 6;
    fountain.draw(&mut canvas, 12.3);
    fountain.draw_lit(&mut canvas, 12.3, true);
    street::rope(&mut canvas, Cell { x: 40, y: 30 }, Cell { x: 80, y: 20 });
    let look = CabinLook {
        is_automatic: true,
        ..CabinLook::default()
    };
    street::cabin(&mut canvas, look);
    street::cabin_front(&mut canvas);
    let mut hash = 0xcbf2_9ce4_8422_2325_u64;
    let mut write = |bytes: &[u8]| {
        for &byte in bytes {
            hash = (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3);
        }
    };
    for draw in &canvas.list {
        match draw {
            Draw::Picture { image, to, .. } => {
                write(image.pixels.as_flattened());
                write(format!("{to:?}").as_bytes());
            }
            draw => write(format!("{draw:?}").as_bytes()),
        }
    }
    assert_eq!((canvas.list.len(), hash), (269, 0x53cd2e55a2bce0f2));
}

#[test]
fn nothing_pops_up_at_the_edge_of_the_frame() {
    for biome in [Biome::Meadow, Biome::City, Biome::Bones] {
        let street = street(&World::generate(31337, biome));
        for layer in [-1, 1, 2, 3] {
            let all = drawn(&street, layer, EVERYTHING, true);
            for draw in all.iter().step_by(7) {
                // Кадр в точку: в нём должны быть все команды, которые её накрывают.
                let (x, y) = middle(draw);
                let frame = Rect::new(x, y, 1., 1.);
                let seen = drawn(&street, layer, frame, true);
                let covers = |draw: &&Draw| draw.bounds().intersects(frame);
                let expected = all.iter().filter(covers).count();
                assert_eq!(
                    seen.iter().filter(covers).count(),
                    expected,
                    "{biome:?}, слой {layer}, точка {x} {y}"
                );
            }
        }
    }
}

#[test]
fn yard_goes_away_with_its_tree() {
    let street = street(&World::generate(31337, Biome::Meadow));
    let is_yard = |thing: &Thing| matches!(thing, Thing::Signpost | Thing::Bell);
    let things = street.things.iter();
    assert_eq!(things.filter(|(thing, _)| is_yard(thing)).count(), 2);
    let count = |layer, has_yard| drawn(&street, layer, EVERYTHING, has_yard).len();
    assert!(count(2, false) < count(2, true));
    assert_eq!(count(3, false), 0);
    assert_ne!(count(3, true), 0);
}

#[test]
fn signpost_tells_where_the_village_hides() {
    // Кампания начинается у деревни на траве, на других сидах она бывает и под землёй.
    let line = |seed| {
        street(&World::generate(seed, Biome::Meadow)).boards[0]
            .text
            .clone()
    };
    assert_eq!(line(31337), "Мурград →");
    assert_eq!(line(3), "← Мурград ↓");
}

#[test]
fn wreck_brightens_beside_the_cat() {
    let land = World::generate(31337, Biome::Meadow);
    let mut wreck = Wreck::new(&land.sky_cache.unwrap());
    let haze = |wreck: &Wreck| {
        let mut canvas = Canvas::default();
        wreck.draw(&mut canvas);
        match canvas.list.last() {
            Some(Draw::Rect(_, color)) => color.a,
            other => panic!("последним рисуется силуэт, а не {other:?}"),
        }
    };
    let (Rect { x, y, .. }, dark) = (wreck.area, haze(&wreck));
    let beside = |gap: f32| Vec2 { x: x - gap, y };
    assert!(!wreck.step(beside(97.), 1.));
    assert_eq!(haze(&wreck), dark);
    assert!(wreck.step(beside(95.), 0.1));
    assert!(haze(&wreck) < dark && haze(&wreck) > 0.);
    assert!(wreck.step(beside(95.), 1.));
    assert_eq!(haze(&wreck), 0.);
    assert!(!wreck.step(beside(97.), 1.));
    assert_eq!(haze(&wreck), dark);
}
