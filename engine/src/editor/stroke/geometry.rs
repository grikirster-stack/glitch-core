//! Квадратная кисть и ластик из MapEditor. Линия включает конечную
//! клетку. Начальная уже нанесена предыдущим движением.
use crate::{
    math::round,
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};

/// Пересекаем проход по длинной оси с видимым диапазоном с запасом на
/// половину кисти. Даже далеко за картой указатель не задаёт миллиарды шагов.
pub(super) fn line(a: Cell, b: Cell, mut visit: impl FnMut(Cell)) {
    let dx = i64::from(b.x) - i64::from(a.x);
    let dy = i64::from(b.y) - i64::from(a.y);
    let (from, delta, bound) = if dx.abs() >= dy.abs() {
        (i64::from(a.x), dx, WIDTH)
    } else {
        (i64::from(a.y), dy, HEIGHT)
    };
    let n = delta.abs();
    let min = -4;
    let max = bound as i64 + 3;
    let (begin, end) = if delta > 0 {
        (min - from, max - from)
    } else {
        (from - max, from - min)
    };
    for step in begin.max(1)..=end.min(n) {
        let t = step as f64 / n as f64;
        visit(Cell {
            x: round(f64::from(a.x) + dx as f64 * t),
            y: round(f64::from(a.y) + dy as f64 * t),
        });
    }
}

/// В исходнике выход за край отсеивают paint_tile и erase_cell. Обрезаем
/// сразу весь квадрат, не затрагивая порядок оставшихся клеток.
pub(super) fn square(cell: Cell, size: i64) -> impl Iterator<Item = Cell> {
    let half = (size / 2) as i32;
    let between = move |p: i32, bound: usize| {
        p.saturating_sub(half).max(0)..=p.saturating_add(half).min(bound as i32 - 1)
    };
    between(cell.y, HEIGHT).flat_map(move |y| between(cell.x, WIDTH).map(move |x| Cell { x, y }))
}
