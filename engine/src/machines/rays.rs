//! Лучи на экране: линии по центрам клеток и белые кресты там, где свет оборвался
//! (`WorldFX._draw_beams` из scripts/ui/world_fx.gd).

use crate::{
    art::pal::BEAM,
    beams::{Beams, Cell, Segment, STEPS},
    canvas::Canvas,
    catalog::Rgba,
    math::Vec2,
};

/// Крест на экране всегда одного размера, как бы близко ни стояла камера.
const CROSS: f64 = 10.;

/// Рисует все лучи. `solid` — твёрдая ли клетка, `zoom` — во сколько раз увеличен мир.
/// Лучи лежат поверх героя, менять рисунок надо вместе с [`Beams::changed`].
pub fn rays(canvas: &mut Canvas, beams: &Beams, solid: impl Fn(Cell) -> bool, zoom: f64) {
    let breaks = |cell, wall| {
        beams
            .breaks()
            .iter()
            .any(|b| b.cell == cell && b.wall == wall)
    };
    let in_wall = |s: &Segment| solid(s.to) && (s.thin || breaks(s.to, true));
    let end = |s: &Segment| {
        // У стены и у постройки луч кончается на грани. Кончилась длина — в центре клетки.
        let ahead = ahead(s);
        let built = || beams.placed().iter().any(|placed| placed.at() == ahead);
        let reach = if in_wall(s) {
            -8.
        } else if built() && !breaks(ahead, false) {
            8.
        } else {
            0.
        };
        let (dx, dy) = step(s);
        center(s.to).offset(dx * reach, dy * reach)
    };
    for s in beams.segments() {
        // Луч огонька — тонкая ниточка: это сигнал, а не свет.
        let width = if s.thin { 2. } else { 4. };
        let color = BEAM[usize::from(s.color)];
        canvas.stroke(center(s.from), end(s), width, color);
    }
    let find = |test: &dyn Fn(&Segment) -> bool| beams.segments().iter().find(|s| test(s));
    for b in beams.breaks() {
        let came = |s: &Segment| s.to == b.cell;
        let faced = |s: &Segment| ahead(s) == b.cell;
        let last = find(&|s| came(s) && (!b.wall || in_wall(s)));
        let last = last.or_else(|| find(&|s| !b.wall && faced(s)));
        let at = last.map_or(center(b.cell), end);
        let (dx, dy) = find(&came).or_else(|| find(&faced)).map_or((1., 0.), step);
        let arm = CROSS / zoom;
        for (x, y, long) in [(-dy, dx, 0.5), (dx, dy, 0.35)] {
            // Vector2 в игре умножается в f32.
            let [x, y] = [x, y].map(|part| part as f32 * arm as f32 * long as f32);
            let [from, to] = [-1., 1.].map(|side| Vec2 {
                x: at.x + x * side,
                y: at.y + y * side,
            });
            canvas.stroke(from, to, 3., Rgba::WHITE);
        }
    }
}

fn center([x, y]: Cell) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8))
}

fn step(s: &Segment) -> (f64, f64) {
    let (dx, dy) = STEPS[usize::from(s.dir)];
    (dx.into(), dy.into())
}

/// Клетка сразу за концом отрезка.
fn ahead(s: &Segment) -> Cell {
    let (dx, dy) = STEPS[usize::from(s.dir)];
    [s.to[0] + dx, s.to[1] + dy]
}
