//! Сверка счёта ярмарки со свежей выгрузкой tools/fair_book_reference.gd: смета смены, советы, сколько рыбок не
//! хватает, раунды и места — и книги дворов: какие из них ядро принимает, а какие, как и игра, нет.
use mur_glitch_core::{
    fair::{best_shift, is_drill, rating, shift_goal, with_shift, Cash, Lane, Plan, Shift, Yard},
    godot::{Dictionary, Variant},
};
use std::cmp::Ordering;

/// Сколько чисел о смене даёт инструмент, а остальное считает игра.
const GIVEN: usize = 18;

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let dump = Variant::decode(&file).expect("Эталон не читается");
    let Some(Variant::PackedInt32Array(shifts)) = dump.get("shifts") else {
        panic!("в эталоне нет смен");
    };
    let shifts = shifts.chunks(dump.int("width", 0) as usize);
    let count = shifts.len();
    for (i, row) in shifts.enumerate() {
        let (given, theirs) = row.split_at(GIVEN);
        assert_eq!(answer(given), theirs, "смена {i}: {given:?}");
    }
    let yards = dump.list("yards");
    let mut good = 0;
    for (i, case) in yards.iter().enumerate() {
        let [saved, is_good] = case.as_array().unwrap() else {
            panic!("книга {case:?}");
        };
        let yard = Yard::read(saved);
        assert_eq!(
            yard.is_some(),
            *is_good == true.into(),
            "книга {i}: {saved:?}"
        );
        if let Some(yard) = yard {
            assert_eq!(kept(saved), kept(&yard.save()), "книга {i} после записи");
            good += 1;
        }
    }
    println!(
        "Счёт ярмарки Godot и Rust совпал: смен {count}, книг дворов {}, из них целых {good}",
        yards.len()
    );
}

fn lane(number: i32) -> Option<Lane> {
    Lane::ALL.get(number as usize).copied()
}

fn added(added: Option<[i32; 3]>) -> [i32; 4] {
    added.map_or([0; 4], |[a, b, c]| [1, a, b, c])
}

fn answer(given: &[i32]) -> Vec<i32> {
    let &[pond, stall, mail, wages, light, focus, rival, rival_lane, open, hold, waiting, goal, shifts, ref history @ .., above, best] =
        given
    else {
        panic!("смена {given:?}");
    };
    let cash = Cash {
        income: [pond, stall, mail],
        wages,
        light,
    };
    let (focus, history) = (lane(focus).unwrap(), &history[..shifts as usize]);
    let open = [1, 2, 4].map(|bit| open & bit != 0);
    let rival = Shift {
        score: rival,
        lane: lane(rival_lane),
    };
    let tally = cash.tally(focus);
    let mut out = vec![
        tally.gross,
        tally.net,
        tally.counted,
        tally.bonus,
        tally.light,
        tally.score,
        tally.more.unwrap_or(-1),
    ];
    out.extend(added(cash.plan(focus, goal, open)));
    let plans = [
        cash.round_plan(focus, rival, open, hold == 1),
        cash.round_plan_with_mail(focus, rival, open, hold == 1, waiting),
    ];
    for plan in plans {
        let Plan { tie, mail, .. } = plan;
        out.extend(added(plan.added));
        out.extend([tie.into(), mail]);
    }
    let result = match cash.shift(focus).compare(rival) {
        Ordering::Greater => 1,
        Ordering::Equal => 0,
        Ordering::Less => -1,
    };
    let last = with_shift(history, tally.score);
    out.extend([
        result,
        rating(history),
        last.len() as i32,
        rating(&last),
        shift_goal(history, above),
        best_shift(history),
        is_drill(history, last.len(), best).into(),
    ]);
    out
}

/// Поля книги по именам, без пустых: их игра пишет не всегда. Вызов соседа помнят, пока на него не ответили, об
/// ушедшем сопернике — пока известен его ник, а о вражде без хозяина — пока есть её счёт.
fn kept(yard: &Variant) -> Variant {
    let Variant::Dictionary(Dictionary(mut fields)) = yard.clone().sorted() else {
        panic!("не книга: {yard:?}");
    };
    let is_empty = |value: &Variant| [0.into(), false.into(), "".into()].contains(value);
    fields.retain(|(_, value)| !is_empty(value));
    let has = |key: &str| yard.get(key).is_some_and(|value| !is_empty(value));
    let is_idle = |key: &str| match key {
        "called" => yard.int("phase", 0) != 2 || yard.int("target", 0) > 2,
        "peace_left" | "peace_won" => !has("peace_news"),
        "over_by" => !has("over"),
        _ => false,
    };
    fields.retain(|(key, _)| !is_idle(key.as_str().unwrap()));
    Variant::Dictionary(Dictionary(fields))
}
