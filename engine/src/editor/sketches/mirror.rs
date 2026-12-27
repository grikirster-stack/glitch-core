//! Горизонтальное отражение наброска (Sketches.mirrored).
use super::{integer, MAX_CELLS};
use crate::{
    catalog::Machine,
    godot::Variant,
    terrain::tile::{SNOW_RAMP_L, SNOW_RAMP_R},
};

const DIR: [i64; 8] = [2, 1, 0, 3, 5, 4, 7, 6];

fn number(value: &Variant) -> i64 {
    integer(value).unwrap_or_default()
}

/// В альбоме остаётся исходный набросок. Эту копию можно держать у курсора
/// и ставить несколько раз, пока не сменились кисть или содержимое альбома.
pub fn mirror(sketch: &Variant) -> Variant {
    let mut out = sketch.clone();
    let width = sketch.int("w", 0);
    if !(1..=MAX_CELLS as i64).contains(&width) {
        return out;
    }
    let last = width - 1;
    for key in ["tiles", "fluid", "sheath"] {
        if let Some(Variant::PackedByteArray(bytes)) = out.get_mut(key) {
            for row in bytes.chunks_exact_mut(width as usize) {
                row.reverse();
            }
            if key == "tiles" {
                for tile in bytes {
                    *tile = match *tile {
                        SNOW_RAMP_R => SNOW_RAMP_L,
                        SNOW_RAMP_L => SNOW_RAMP_R,
                        t => t,
                    };
                }
            }
        }
    }
    if let Some(Variant::Array(rows)) = out.get_mut("machines") {
        for machine in rows {
            reflect_machine(machine, last);
        }
    }
    // У каната две точки, у гондолы и дерева одна. ДНК и подпись идут за ней.
    for (key, points) in [("ropes", 2), ("cabins", 1), ("plants", 1)] {
        if let Some(Variant::Array(rows)) = out.get_mut(key) {
            for row in rows {
                if let Variant::Array(fields) = row {
                    for x in fields.iter_mut().step_by(2).take(points) {
                        *x = last.wrapping_sub(number(x)).into();
                    }
                }
            }
        }
    }
    out
}

fn reflect_machine(m: &mut Variant, last: i64) {
    use Machine::*;
    let kind = Machine::from_key(m.text("kind", ""));
    // У пульта (-1, -1) означает, что сундук остался за рамкой.
    for key in ["cell", "hold_from"] {
        if let Some(Variant::Vector2i([x, _])) = m.get_mut(key) {
            if key == "cell" || *x >= 0 {
                *x = (last as i32).wrapping_sub(*x);
            }
        }
    }
    if let [x, y, day, ..] = m.list("src") {
        let chest = [last.wrapping_sub(number(x)), number(y), number(day)];
        m.set("src", Variant::from_iter(chest));
    }
    if let Some(field) = m.get_mut("dir") {
        let d = number(field);
        let mirrored = match kind {
            // Здесь dir хранит настройку, например ноту или вид снаряжения.
            Some(Sensor | Piano | Counter | Delay | Blinker | RequestBox | SkiRental) => d,
            Some(Mirror | Goal | Hoop | Clockwork) => d ^ 1,
            _ if (0..8).contains(&d) => DIR[d as usize],
            _ => d,
        };
        *field = mirrored.into();
    }
    if let Some(out) = m.get_mut("out_dir") {
        *out = DIR[(number(out) & 7) as usize].into();
    }
    match kind {
        Some(Neuron) => {
            if let Some(Variant::Array(weights)) = m.get_mut("weights") {
                if weights.len() == 4 {
                    weights.swap(0, 2);
                }
            }
        }
        Some(Screen) => {
            if let Some(Variant::Array(rows)) = m.get_mut("dots") {
                for row in rows {
                    *row = (number(row) as u8).reverse_bits().into();
                }
            }
        }
        Some(Stall) => m.set("side", m.get("side").map_or(-1, number).wrapping_neg()),
        Some(Clockwork) => {
            m.set("face", m.get("face").map_or(1, number).wrapping_neg());
            // Котик и краска измерены от пульта, а не от края рамки.
            if let Some(Variant::Vector2i([x, _])) = m.get_mut("cat") {
                *x = x.wrapping_neg();
            }
            if let Some(Variant::Array(spots)) = m.get_mut("paint") {
                for dx in spots.iter_mut().step_by(2) {
                    *dx = number(dx).wrapping_neg().into();
                }
            }
        }
        _ => (),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        catalog::{Catalog, Item, Place},
        terrain::Biome,
    };
    use alloc::vec;

    fn building(kind: &str, dir: i64) -> Variant {
        let mut b = Variant::Nil;
        b.set("kind", kind);
        b.set("cell", [1, 0]);
        b.set("dir", dir);
        b
    }

    #[test]
    fn every_machine_faces_the_right_way_and_two_reflections_restore_it() {
        let book = Catalog::new(Biome::Meadow);
        let machines = (0..Item::COUNT).filter_map(|i| match book.item(Item(i as u16)).place {
            Place::Machine(kind) => Some(kind),
            _ => None,
        });
        for kind in machines.chain([Machine::KeeperPost]) {
            for d in -1..=8 {
                let mut m = building(kind.key(), d);
                let want = match kind.key() {
                    "Sensor" | "Piano" | "Counter" | "Delay" | "Blinker" | "RequestBox"
                    | "SkiRental" => d,
                    "Mirror" | "Goal" | "Hoop" | "Clockwork" => d ^ 1,
                    _ => match d {
                        0 => 2,
                        2 => 0,
                        4..=7 => d ^ 1,
                        _ => d,
                    },
                };
                match kind {
                    Machine::Stall => m.set("side", 1),
                    Machine::Clockwork => m.set("face", -1),
                    _ => (),
                }
                let original = m.clone();
                reflect_machine(&mut m, 4);
                assert_eq!(m.int("dir", 99), want, "{kind:?} {d}");
                assert_eq!(m.get("cell"), Some(&Variant::Vector2i([3, 0])));
                reflect_machine(&mut m, 4);
                assert_eq!(m, original);
            }
        }
    }

    #[test]
    fn ramps_change_slope_but_water_and_walls_only_change_position() {
        let mut s = Variant::Nil;
        s.set("w", 3);
        s.set("h", 2);
        s.set("tiles", vec![SNOW_RAMP_R, 0, 1, 2, SNOW_RAMP_L, 3]);
        s.set("fluid", vec![0u8, 1, 2, 3, 4, 5]);
        s.set("sheath", vec![SNOW_RAMP_L, 1, 2, 3, 4, 5]);
        s.set("ropes", vec![Variant::from_iter([0, 1, 2, 0])]);
        s.set("cabins", vec![Variant::from_iter([2, 0])]);
        let tree = |x: i32| {
            Variant::Array(vec![
                x.into(),
                2.into(),
                "apple".into(),
                17.into(),
                "Кот".into(),
            ])
        };
        s.set("plants", vec![tree(0)]);
        let m = mirror(&s);
        let bytes = |key| m.get(key).unwrap().as_bytes().unwrap();
        assert_eq!(bytes("tiles"), [1, 0, SNOW_RAMP_L, 3, SNOW_RAMP_R, 2]);
        assert_eq!(bytes("fluid"), [2, 1, 0, 5, 4, 3]);
        assert_eq!(bytes("sheath"), [2, 1, SNOW_RAMP_L, 5, 4, 3]);
        assert_eq!(m.list("ropes"), [Variant::from_iter([2, 1, 0, 0])]);
        assert_eq!(m.list("cabins"), [Variant::from_iter([0, 0])]);
        assert_eq!(m.list("plants"), [tree(2)]);
        assert_eq!(mirror(&m), s);
    }

    #[test]
    fn a_machine_can_remember_more_than_its_direction() {
        let mut s = Variant::Nil;
        s.set("w", 6);
        let mut neuron = building("Neuron", 0);
        neuron.set("weights", Variant::from_iter([-2, 1, 3, 0]));
        let mut screen = building("Screen", 0);
        screen.set(
            "dots",
            Variant::from_iter([1, 128, 0x31, 0x24, 0, 255, 0x80, 2]),
        );
        let mut latch = building("Latch", 0);
        latch.set("out_dir", 5);
        let mut stall = building("Stall", 2);
        stall.set("side", -1);
        let mut feeder = building("WormFeeder", 0);
        feeder.set("src", Variant::from_iter([3, 7, 42]));
        let mut console = building("Clockwork", 0);
        console.set("hold_from", [4, 2]);
        console.set("face", 1);
        console.set("cat", [2, -3]);
        console.set("paint", Variant::from_iter([1, -3, -4, 2]));
        console.set("tape", Variant::from_iter([1, 2]));
        s.set(
            "machines",
            vec![neuron, screen, latch, stall, feeder, console],
        );
        let flipped = mirror(&s);
        let m = flipped.list("machines");
        assert_eq!(
            m[0].get("weights"),
            Some(&Variant::from_iter([3, 1, -2, 0]))
        );
        assert_eq!(
            m[1].get("dots"),
            Some(&Variant::from_iter([128, 1, 0x8c, 0x24, 0, 255, 1, 64]))
        );
        assert_eq!(m[2].int("out_dir", -1), 4);
        assert_eq!(m[3].int("side", 0), 1);
        assert_eq!(m[4].get("src"), Some(&Variant::from_iter([2, 7, 42])));
        assert_eq!(m[5].get("hold_from"), Some(&Variant::Vector2i([1, 2])));
        assert_eq!(m[5].int("face", 0), -1);
        assert_eq!(m[5].get("cat"), Some(&Variant::Vector2i([-2, -3])));
        assert_eq!(m[5].get("paint"), Some(&Variant::from_iter([-1, -3, 4, 2])));
        assert_eq!(m[5].get("tape"), s.list("machines")[5].get("tape"));
        assert_eq!(mirror(&flipped), s);
    }

    #[test]
    fn old_records_keep_missing_references_and_use_original_defaults() {
        let mut m = building("Clockwork", 0);
        m.set("hold_from", [-1, -1]);
        reflect_machine(&mut m, 2);
        assert_eq!(m.get("hold_from"), Some(&Variant::Vector2i([-1, -1])));
        assert_eq!(m.int("face", 0), -1);
        let mut stall = building("Stall", 0);
        reflect_machine(&mut stall, 2);
        assert_eq!(stall.int("side", 0), 1);
        let mut unknown = Variant::Nil;
        unknown.set("kind", "Future");
        unknown.set("out_dir", 10);
        reflect_machine(&mut unknown, 2);
        assert!(unknown.get("dir").is_none());
        assert_eq!(unknown.int("out_dir", -1), 0);
    }
}
