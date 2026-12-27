//! Карточка «Сейчас» о памятнике. Проверяем и сами вопросы к HUD, чтобы при
//! пропавшем приглашении совпадение двух обычных карточек не скрыло ошибку.
#[allow(dead_code)]
#[path = "verify_now.rs"]
mod now;

use mur_glitch_core::{catalog::Item, godot::Variant};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/statue_goal.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/statue_goal_reference.gd");
    let dump = Variant::decode(&bytes).expect("Выгрузка не читается");
    let worlds = dump.list("worlds");
    assert_eq!(
        worlds.len(),
        6,
        "Чужой памятник, постамент и четыре отливки"
    );
    let mut total = 0;
    for (number, case) in worlds.iter().enumerate() {
        let deeds = case.list("deeds");
        let expected = case.list("expected");
        assert_eq!(deeds.len(), expected.len());
        let mut calls = [0, 0];
        for (i, step) in deeds.iter().enumerate() {
            let [deed, _, touch, card] = step.as_array().unwrap() else {
                panic!("{step:?}");
            };
            let card = card.as_array().unwrap();
            // У сбора сырья памятник в цели, у отливки — на самой иконке.
            let called = [3, 11]
                .iter()
                .any(|&j| card[j].as_int() == Some(i64::from(Item::STATUE.0)));
            assert_eq!(
                Variant::Bool(called),
                expected[i],
                "Мир {number}, вопрос {i} после {deed:?}, карточка Godot {card:?}"
            );
            if called {
                calls[usize::from(*touch == Variant::Bool(true))] += 1;
            }
        }
        assert_eq!(calls[0], calls[1], "Под мышку и под палец, мир {number}");
        assert_eq!(calls[0] > 0, number < 5, "Приглашения в мире {number}");
        total += calls[0] + calls[1];
    }
    now::check("statue_goal");
    println!("Напоминаний о памятнике совпало — {total}");
}
