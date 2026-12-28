//! Сверка порядка, времени и смысла каждого удара с tools/seven_reference.gd.
use mur_glitch_core::seven::{score, Beat};
use std::{env, fs};

fn event(beat: Beat, sings: bool) -> (u8, u8) {
    use Beat::*;
    match beat {
        Call(long) => (0, long.into()),
        Seat(k) => (1, k),
        Twin(k) => (2, k),
        Echo(long) => (3, long.into()),
        Say => (4, sings.into()),
        Hush => (5, 0),
        Sing(i) => (6, i),
        Join(i) => (7, i),
        Ask => (8, 0),
        Eighth => (9, 0),
        Leave => (10, 0),
    }
}

fn main() {
    let bytes = fs::read(env::args_os().nth(1).expect("Укажите файл партитур"))
        .expect("Нет выгрузки Godot");
    let mut input = bytes.as_slice();
    let (mut cases, mut hits) = (0, 0);
    for mask in 0..=127 {
        for who in 0u8..=7 {
            let sizes: &[u8] = if mask == 127 { &[0, 2, 3] } else { &[0] };
            for &size in sizes {
                let &[bits, seat, notes, total] = input.split_off(..4).unwrap() else {
                    unreachable!()
                };
                assert_eq!(
                    (bits, seat, notes),
                    (mask, who, size),
                    "Состав круга {cases}"
                );
                let steps = score(bits, usize::from(notes), seat.checked_sub(1));
                assert_eq!(steps.len(), usize::from(total));
                for (t, beat) in steps {
                    let time =
                        f64::from_le_bytes(input.split_off(..8).unwrap().try_into().unwrap());
                    let &[kind, arg] = input.split_off(..2).unwrap() else {
                        unreachable!()
                    };
                    assert!(
                        (time - t).abs() < 1e-9,
                        "Партитура {cases}: {beat:?} в {t}, не {time}"
                    );
                    assert_eq!(event(beat, notes != 0), (kind, arg), "Партитура {cases}");
                    hits += 1;
                }
                cases += 1;
            }
        }
    }
    assert!(input.is_empty());
    println!("Совпали {cases} партитур и {hits} событий Godot: время, порядок, место, слог");
}
