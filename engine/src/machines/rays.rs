//! Лучи на экране: линии по центрам клеток, огоньки гирлянд и белые кресты там, где свет
//! оборвался (`WorldFX._draw_beams` из scripts/ui/world_fx.gd).

use crate::{
    art::{pal::BEAM, LANTERN, SIZE},
    beams::{Beams, Cell, Segment, STEPS},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
    terrain::WIDTH,
};

/// Крест на экране всегда одного размера, как бы близко ни стояла камера.
const CROSS: f64 = 10.;
/// Бумага, свет и огонёк фонарика, до которого огонёк не добежал.
const DARK: [Rgba; 3] = [
    Rgba::opaque(0x4a3a33),
    Rgba::opaque(0x5a463c),
    Rgba::opaque(0x6b5547),
];

/// Рисует лучи поверх героя, а кресты — на своём холсте `crosses`: игра кладёт их поверх
/// тумана. `solid` — твёрдая ли клетка, `view` — угловые клетки кадра, лишнее за ним
/// пропускается, `zoom` — во сколько раз увеличен мир.
pub fn rays(
    canvas: &mut Canvas,
    crosses: &mut Canvas,
    beams: &Beams,
    solid: impl Fn(Cell) -> bool,
    view: [Cell; 2],
    zoom: f64,
) {
    let seen = |a: Cell, b: Cell| {
        let [low, high] = view;
        (0..2).all(|i| a[i].min(b[i]) <= high[i] + 1 && a[i].max(b[i]) >= low[i] - 1)
    };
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
    for s in beams.segments().iter().filter(|s| seen(s.from, s.to)) {
        // Луч огонька — тонкая ниточка: это сигнал, а не свет.
        let width = if s.thin { 2. } else { 4. };
        let color = BEAM[usize::from(s.color)];
        canvas.stroke(center(s.from), end(s), width, color);
    }
    for (&start, garland) in beams.garlands() {
        let row = (start / WIDTH) as i32;
        for (x, light) in ((start % WIDTH) as i32..).zip(garland.lit()) {
            if seen([x, row], [x, row]) {
                lantern(canvas, [x, row], light);
            }
        }
    }
    let find = |test: &dyn Fn(&Segment) -> bool| beams.segments().iter().find(|s| test(s));
    for b in beams.breaks().iter().filter(|b| seen(b.cell, b.cell)) {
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
            crosses.stroke(from, to, 3., Rgba::WHITE);
        }
    }
}

/// Фонарик гирлянды, по которой бегут огоньки (`Garlands.draw_lantern`). `light` — цвет
/// огонька, ноль — он ещё не добежал.
pub fn lantern(canvas: &mut Canvas, [x, y]: Cell, light: u8) {
    let [paper, glow, core] = match light {
        0 => DARK,
        _ => [
            BEAM[usize::from(light)],
            BEAM[usize::from(light)],
            Rgba::WHITE,
        ],
    };
    for (letter, color) in [(b'y', paper), (b'h', glow), (b'c', core)] {
        for (row, line) in (y * SIZE..).zip(LANTERN) {
            let mut left = x * SIZE;
            for run in line.as_bytes().chunk_by(|a, b| a == b) {
                let wide = run.len() as i32;
                if run[0] == letter {
                    let dash = Rect::new(left as f32, row as f32, wide as f32, 1.);
                    canvas.rect(dash, color);
                }
                left += wide;
            }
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
