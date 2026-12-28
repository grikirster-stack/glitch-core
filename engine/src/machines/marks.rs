//! Знаки цвета на лучах (`ColorMarks` из scripts/ui/color_marks.gd).

use crate::{
    art::{pal::BEAM, SIZE},
    beams::{Beams, Cell, Device, BLUE, GREEN, RED, STEPS, WHITE},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    terrain::WIDTH,
    world::Work,
};
use alloc::{collections::BTreeSet, vec::Vec};

/// Бусины привязаны к сетке мира, чтобы не сдвигались при удлинении луча.
const STEP: i32 = 5;

/// В порядке отрезков и по ходу света. На перекрёстке разных цветов знака нет.
pub fn beads(beams: &Beams) -> Vec<(Cell, u8)> {
    let mut out = Vec::new();
    let mut taken = BTreeSet::new();
    let mut free = Vec::new();
    for s in beams.segments() {
        let mask = s.color & WHITE;
        if mask == 0 || s.air <= 0 {
            continue;
        }
        let (dx, dy) = STEPS[usize::from(s.dir & 7)];
        let mut place = |cell| {
            if taken.insert(cell) {
                out.push((cell, mask));
            }
        };
        free.clear();
        let mut placed = false;
        for k in 1..=s.air {
            let [x, y] = [s.from[0] + k * dx, s.from[1] + k * dy];
            let index = y as usize * WIDTH + x as usize;
            if beams
                .light()
                .get(&index)
                .is_some_and(|light| light.any & WHITE != mask)
            {
                continue;
            }
            let along = if dx == 0 { y } else { x };
            if along % STEP == 0 {
                // Даже если бусина уже стоит, ещё одна в середине не нужна.
                placed = true;
                place([x, y]);
            } else if !placed {
                free.push([x, y]);
            }
        }
        if !placed && !free.is_empty() {
            place(free[(free.len() - 1) / 2]);
        }
    }
    out
}

/// Сначала строки, затем столбцы. Красный даёт черту, зелёный — столбец, синий — углы.
pub fn glyph(mask: u8) -> [[bool; 3]; 3] {
    let edge = [BLUE, GREEN, BLUE];
    [edge, [RED, RED | GREEN, RED], edge].map(|row| row.map(|bits| mask & bits != 0))
}

/// Цвет луча, умноженный на ColorMarks.BG. Такой же фон у знака в плашке открытия.
pub fn background(ink: Rgba) -> Rgba {
    Rgba::rgb(ink.r * 0.2, ink.g * 0.17, ink.b * 0.24)
}

/// Бусина 8×8 посередине клетки.
pub fn draw(canvas: &mut Canvas, cell: Cell, mask: u8) {
    if !(1..=WHITE).contains(&mask) {
        return;
    }
    paint(canvas, cell, 0., mask, BEAM[usize::from(mask)]);
}

/// Стекло помечено и без луча. У защёлки и лампы знак есть, только пока они горят.
/// У лампы колба на две точки выше середины клетки.
pub fn machine(canvas: &mut Canvas, cell: Cell, device: &Device, work: &Work) {
    let (mask, lit, top) = match (device, work) {
        (Device::Glass { filter, passed }, _) => (*filter, passed.last != 0, 0.),
        (Device::Latch { on: true, out, .. }, _) => (out.color & WHITE, true, 0.),
        (_, Work::Lamp(color, ..)) => (color & WHITE, true, 2.),
        _ => return,
    };
    if !(1..=WHITE).contains(&mask) {
        return;
    }
    let color = BEAM[usize::from(mask)];
    let ink = if lit {
        color.lightened(0.2)
    } else {
        color.darkened(0.2)
    };
    paint(canvas, cell, top, mask, ink);
}

fn paint(canvas: &mut Canvas, cell: Cell, top: f32, mask: u8, ink: Rgba) {
    let [x, y] = cell.map(|c| (c * SIZE + SIZE / 2 - 4) as f32);
    let y = y - top;
    canvas.rect(Rect::new(x, y, 8., 8.), background(ink));
    for (dy, row) in (1..).step_by(2).zip(glyph(mask)) {
        for (dx, on) in (1..).step_by(2).zip(row) {
            if on {
                canvas.rect(Rect::new(x + dx as f32, y + dy as f32, 2., 2.), ink);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{beams::Signal, canvas::Draw, terrain::HEIGHT};

    #[test]
    fn glass_latch_and_lamp_use_their_own_light() {
        let mut canvas = Canvas::default();
        let latch = |on| Device::Latch {
            on,
            out: Signal {
                dir: 0,
                color: GREEN,
            },
            input: Default::default(),
        };
        let wall = Device::Wall { lit: 0 };
        let lamp = |color| Work::Lamp(color, None, Default::default());
        machine(&mut canvas, [0, 0], &wall, &lamp(0));
        machine(&mut canvas, [0, 0], &latch(false), &Work::Idle);
        assert!(canvas.list.is_empty());
        machine(&mut canvas, [0, 0], &wall, &lamp(BLUE));
        assert_eq!(
            canvas.list[1],
            Draw::Rect(Rect::new(5., 3., 2., 2.), BEAM[4].lightened(0.2))
        );
        canvas.clear();
        machine(&mut canvas, [0, 0], &latch(true), &Work::Idle);
        assert_eq!(
            canvas.list[1],
            Draw::Rect(Rect::new(7., 5., 2., 2.), BEAM[2].lightened(0.2))
        );
        canvas.clear();
        machine(&mut canvas, [0, 0], &Device::glass(RED), &Work::Idle);
        assert_eq!(
            canvas.list[1],
            Draw::Rect(Rect::new(5., 7., 2., 2.), BEAM[1].darkened(0.2))
        );
    }

    #[test]
    fn a_crossing_shares_one_mark_or_moves_both_to_free_cells() {
        let cross = |other| {
            let mut beams = Beams::default();
            let mut tiles = alloc::vec![0; WIDTH * HEIGHT];
            tiles[15 * WIDTH + 19] = 1;
            tiles[19 * WIDTH + 15] = 1;
            for (x, y, dir, color) in [(13, 15, 0, RED), (15, 13, 1, other)] {
                beams.place(y * WIDTH + x, dir, Device::Ember { color, on: true });
            }
            beams.rebuild(&tiles, &[false, true]);
            beads(&beams)
        };
        assert_eq!(cross(RED), [([15, 15], RED)]);
        // Свободны 14, 16, 17 и 18. Из двух средних берём первую по ходу луча.
        assert_eq!(cross(GREEN), [([16, 15], RED), ([15, 16], GREEN)]);
    }

    #[test]
    fn a_diagonal_follows_world_columns_in_ray_order() {
        let mut beams = Beams::default();
        beams.place(
            16 * WIDTH + 12,
            6,
            Device::Ember {
                color: BLUE,
                on: true,
            },
        );
        let mut tiles = alloc::vec![0; WIDTH * HEIGHT];
        tiles[8 * WIDTH + 4] = 1;
        beams.rebuild(&tiles, &[false, true]);
        assert_eq!(beads(&beams), [([10, 14], BLUE), ([5, 9], BLUE)]);
    }

    #[test]
    fn white_fills_all_nine_blocks_but_leaves_the_rim_dark() {
        let mut canvas = Canvas::default();
        draw(&mut canvas, [1, 2], 0);
        draw(&mut canvas, [1, 2], WHITE);
        let bg = Rgba::rgb(0.2, 0.17, 0.24);
        assert_eq!(canvas.list.len(), 10);
        assert_eq!(canvas.list[0], Draw::Rect(Rect::new(20., 36., 8., 8.), bg));
        assert_eq!(
            canvas.list[9],
            Draw::Rect(Rect::new(25., 41., 2., 2.), Rgba::WHITE)
        );
        assert_eq!(glyph(RED | GREEN)[0], [false, true, false]);
        assert_eq!(glyph(RED | GREEN)[1], [true; 3]);
    }
}
