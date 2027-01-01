//! Гармония: какой аккорд поставить под каждое имя. Имена бывают любые, и аккорды подбираются под них: в каждом такте звучат
//! ноты самого имени, соседние такты идут друг за другом привычным ходом, а кончается песня дома.

use alloc::{vec, vec::Vec};

/// Трезвучия на ступенях гаммы: до, ре минор, ми минор, фа, соль и ля минор. На «си» оно тревожное, и его тут нет.
const ROOTS: usize = 6;
/// Насколько непривычно после аккорда в строке услышать аккорд в столбце.
const MOVES: [[f64; ROOTS]; ROOTS] = [
    [1.0, 0.5, 0.5, 0.2, 0.2, 0.2],
    [0.7, 1.0, 0.9, 0.5, 0.0, 0.5],
    [0.6, 0.9, 1.2, 0.2, 0.6, 0.0],
    [0.2, 0.4, 0.8, 1.0, 0.0, 0.5],
    [0.0, 1.0, 0.7, 0.8, 1.1, 0.3],
    [0.5, 0.2, 0.5, 0.0, 0.3, 1.1],
];
/// Начинается песня лучше тоже дома.
const AWAY: f64 = 0.5;
/// Нота, с которой такт начинается, слышнее прочих.
const ACCENT: f64 = 2.0;
/// Ноты имени важнее привычного хода.
const TUNE: f64 = 2.0;

/// Мажорные трезвучия.
fn is_major(root: usize) -> bool {
    matches!(root, 0 | 3 | 4)
}

/// Насколько нота этой ступени чужая аккорду.
pub fn strange(step: usize, root: usize) -> f64 {
    match (step + 7 - root) % 7 {
        0 | 2 => 0.0,
        4 => 0.2,
        6 => 1.0,
        // Над ми минором до неё полтона, над прочими она мягкая.
        1 if root == 2 => 6.0,
        1 => 1.2,
        3 if is_major(root) => 3.0,
        3 => 1.6,
        5 if is_major(root) => 1.0,
        _ => 3.0,
    }
}

/// Аккорды под такты. Такт — его ноты: ступень и сколько восьмых она звучит. `home` — ступень, на которой песня кончается.
pub fn chords(bars: &[Vec<(usize, u8)>], home: usize) -> Vec<usize> {
    let fits = |bar: &[(usize, u8)], root: usize| -> f64 {
        let cost = |(i, &(step, long)): (usize, &(usize, u8))| {
            let accent = if i == 0 { ACCENT } else { 1.0 };
            strange(step, root) * accent * f64::from(long) / 6.0
        };
        TUNE * bar.iter().enumerate().map(cost).sum::<f64>()
    };
    let last = bars.len().saturating_sub(1);
    // Самая дешёвая дорога до каждого аккорда этого такта и откуда она пришла.
    let mut costs = [0.0; ROOTS];
    let mut steps: Vec<[usize; ROOTS]> = Vec::new();
    for (i, bar) in bars.iter().enumerate() {
        let mut next = [f64::MAX; ROOTS];
        let mut from = [0; ROOTS];
        for root in 0..ROOTS {
            let here = fits(bar, root);
            if i == 0 {
                let away = if root == home { 0.0 } else { AWAY };
                next[root] = here + away;
                continue;
            }
            let roads = (0..ROOTS).map(|old| (old, costs[old] + MOVES[old][root]));
            let best = roads.min_by(|(_, a), (_, b)| a.total_cmp(b));
            if let Some((old, cost)) = best {
                (from[root], next[root]) = (old, cost + here);
            }
        }
        costs = next;
        steps.push(from);
    }
    let mut road = vec![home; bars.len()];
    for i in (1..=last).rev() {
        road[i - 1] = steps[i][road[i]];
    }
    road
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Каждая нота, с которой начинается такт, — своя в аккорде или мягко ложится сверху, какие бы имена ни дали.
    #[test]
    fn any_names_get_chords_that_agree_with_them() {
        for home in [0, 5] {
            for number in 0..7_usize.pow(4) {
                let step = |i: u32| number / 7_usize.pow(i) % 7;
                let bars = [
                    vec![(step(0), 4), (step(1), 2)],
                    vec![(step(2), 4), (step(3), 2)],
                    vec![(step(1), 2), (step(0), 2), (step(2), 2)],
                    vec![(home, 6)],
                ];
                let road = chords(&bars, home);
                assert_eq!((road.len(), road[3]), (4, home));
                for (bar, &root) in bars.iter().zip(&road) {
                    let first = strange(bar[0].0, root);
                    assert!(first <= 1.6, "{number}: {bar:?} на {root}");
                    let worst = bar.iter().map(|&(step, _)| strange(step, root));
                    assert!(
                        worst.fold(0.0, f64::max) < 3.1,
                        "{number}: {bar:?} на {root}"
                    );
                }
            }
        }
    }

    /// «Соль» после «фа», а дома — «до»: так кончаются почти все песни на свете.
    #[test]
    fn a_plain_line_walks_home_the_usual_way() {
        let bars = [
            vec![(0, 6)],
            vec![(3, 6)],
            vec![(6, 4), (4, 2)],
            vec![(0, 6)],
        ];
        assert_eq!(chords(&bars, 0), [0, 3, 4, 0]);
        assert!(chords(&[], 0).is_empty());
        assert_eq!(chords(&[vec![(5, 6)]], 5), [5]);
    }
}
