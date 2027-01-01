//! Что видно в новом мире кроме блоков: семеро и котёнок на поляне, цветок на грядке, пунктир там, где имени ещё нет, и
//! круги от кубиков, которые только что спели. У котиков и грядки точка ноль — под лапками, у остального — угол мира.

use super::voice;
use crate::{
    body::{center, TILE},
    canvas::{Canvas, Rect},
    cat::Outfit,
    catalog::Rgba,
    echo::{song::SCALE, tone},
    math::{sin, Vec2},
    reactions::Face,
    seven::LANDS,
    telescope::{
        clearing::{actor, bed, flower, member, NEWBORN},
        star,
    },
    world::{CubeRing, CUBE_RING},
    worldgen::{Cell, Isle},
};
use core::f64::consts::TAU;

/// Котёнок меньше взрослых, а цветок выше их всех.
const SMALL: f64 = 0.75;
const TALL: f32 = 2.0;
/// Пунктир: светлый, чтобы его было видно и на рассветном небе, и на блоках.
const DASH: Rgba = Rgba::rgb(1.0, 0.95, 0.8);
/// Штрихи на стороне клетки: откуда начинаются и какой длины.
const DASHES: [f64; 2] = [2.0, 10.0];
const LONG: f32 = 4.0;
/// Рядов в рисунке места не больше.
const ROWS: usize = 16;

/// Котик на поляне.
#[derive(Clone, Copy, Debug)]
pub struct Figure {
    /// Вправо он смотрит или влево.
    pub facing: i32,
    /// Говорит, и лапа поднята.
    pub speaks: bool,
    /// Спит: глаза закрыты, и над ушками плывёт «z».
    pub sleeps: bool,
    /// Часы рисунка.
    pub time: f64,
    /// Меньше мерцания: все стоят смирно.
    pub is_calm: bool,
}

/// Один из Первой семёрки, по порядку гаммы. `home` — номер дома: по нему шёрстка та же, что в линзе. Над головой —
/// огонёк его голоса, а пока кубик не подарен — сам кубик.
pub fn draw_member(canvas: &mut Canvas, home: i64, seat: usize, holds_gift: bool, show: Figure) {
    let color = tone(SCALE[seat]);
    let phase = (seat + 2) as f64 * 1.7;
    actor(
        canvas,
        Vec2::default(),
        1.0,
        member(home, seat),
        Outfit::of(LANDS[seat]),
        Some(color),
        None,
        show.facing,
        false,
        show.speaks,
        show.speaks.then_some(Face::Happy),
        phase,
        show.time,
        show.is_calm,
    );
    let light = overhead(seat, show);
    if !holds_gift {
        canvas.disk(light, 6.0, Rgba::opaque(0x0C0D24).alpha(0.4));
        star(canvas, light, color, 4.4, 1.0);
        return;
    }
    let side = |from: f32, wide: f32| Rect::new(light.x - from, light.y - from, wide, wide);
    canvas.disk(light, 11.0, color.alpha(0.25));
    canvas.rect(side(6.0, 12.0), color.darkened(0.45));
    canvas.rect(side(5.0, 10.0), color);
    canvas.rect(side(3.0, 6.0), color.lightened(0.45));
    canvas.rect(side(2.0, 2.0), Rgba::WHITE);
}

/// Вечером огонёк над каждым из семёрки светит вокруг.
pub fn draw_member_light(canvas: &mut Canvas, seat: usize, show: Figure) {
    let (light, color) = (overhead(seat, show), tone(SCALE[seat]));
    for (radius, share) in [(17.0, 0.12), (10.0, 0.2)] {
        canvas.disk(light, radius, color.alpha(share));
    }
    star(canvas, light, color, 4.4, 1.0);
}

/// Где у него над головой огонёк.
fn overhead(seat: usize, show: Figure) -> Vec2 {
    let sway = if show.is_calm {
        0.0
    } else {
        sin(show.time * 2.5 + seat as f64)
    };
    Vec2::new(0.0, -38.0 + sway).rounded()
}

pub fn draw_kitten(canvas: &mut Canvas, show: Figure) {
    let face = match show {
        Figure { speaks: true, .. } => Face::Sing,
        Figure { sleeps: true, .. } => Face::Blink,
        _ => Face::Happy,
    };
    let hops = !show.is_calm && !show.sleeps && show.time % 6.0 < 0.5;
    let up = if hops {
        sin(show.time % 6.0 / 0.5 * TAU * 0.5) * 6.0
    } else {
        0.0
    };
    actor(
        canvas,
        Vec2::new(0.0, -up),
        SMALL,
        NEWBORN,
        Outfit::default(),
        None,
        None,
        show.facing,
        false,
        show.speaks,
        Some(face),
        0.0,
        show.time,
        show.is_calm,
    );
}

/// «z» спящего котёнка: всплывают одна за другой, а с «Меньше глитча» висит одна.
pub fn draw_snore(canvas: &mut Canvas, time: f64, is_calm: bool) {
    /// Сколько секунд летит одна, куда и откуда, точки.
    const FLIES: f64 = 2.8;
    const WAY: (f64, f64) = (9.0, 20.0);
    const FROM: (f64, f64) = (7.0, -26.0);
    let letter = |canvas: &mut Canvas, share: f64, light: f64| {
        let sway = if is_calm { 0.0 } else { 1.5 * sin(share * TAU) };
        let at = Vec2::new(FROM.0 + WAY.0 * share + sway, FROM.1 - WAY.1 * share).rounded();
        let ink = Rgba::rgb(0.92, 0.95, 1.0).alpha(light);
        for (x, y, wide) in [
            (0.0, 0.0, 4.0),
            (2.0, 1.0, 1.0),
            (1.0, 2.0, 1.0),
            (0.0, 3.0, 4.0),
        ] {
            canvas.rect(Rect::new(at.x + x, at.y + y, wide, 1.0), ink);
        }
    };
    if is_calm {
        return letter(canvas, 0.35, 0.8);
    }
    for late in [0.0, 0.5] {
        let share = (time / FLIES + late) % 1.0;
        letter(canvas, share, 0.9 * (1.0 - share));
    }
}

/// Цветок из семечка. `sings` — какой голос сейчас звучит и насколько громко: он отзывается на песенки.
pub fn draw_flower(canvas: &mut Canvas, color: u8, sings: (u8, f64)) {
    canvas.enlarged(TALL, |canvas| {
        bed(canvas);
        let tip = flower(canvas, 1.0, tone(color));
        let (voice, pulse) = sings;
        if pulse > 0.0 {
            canvas.disk(tip, 10.0 + 6.0 * pulse, tone(voice).alpha(0.35 * pulse));
        }
    });
}

fn corner(Cell { x, y }: Cell) -> Vec2 {
    Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE)
}

/// Как дышит пунктир.
fn breath(time: f64, is_calm: bool) -> f64 {
    if is_calm {
        0.5
    } else {
        0.5 + 0.12 * sin(time * 1.6)
    }
}

/// Чего ещё нет: контур места, которому не дали имени.
pub fn draw_outline(canvas: &mut Canvas, isle: &Isle, time: f64, is_calm: bool) {
    let light = DASH.alpha(breath(time, is_calm));
    let above = || {
        isle.bricks()
            .map(|(cell, _)| cell)
            .filter(|cell| cell.y <= isle.cell.y)
    };
    // Ряд рисунка — число, клетка в нём — бит: соседей у каждой клетки спрашивают четыре раза в каждом кадре.
    let area = isle.area();
    let spot = |cell: Cell| {
        let (row, column) = (cell.y - area.y, cell.x - area.x);
        let fits = (0..ROWS as i32).contains(&row) && (0..32).contains(&column);
        fits.then(|| (row as usize, 1_u32 << column))
    };
    let mut rows = [0_u32; ROWS];
    for (row, bit) in above().filter_map(spot) {
        rows[row] |= bit;
    }
    let holds = |cell| spot(cell).is_some_and(|(row, bit)| rows[row] & bit != 0);
    for cell in above() {
        let at = corner(cell);
        canvas.rect(
            Rect::new(at.x, at.y, TILE as f32, TILE as f32),
            DASH.alpha(0.06),
        );
        for (dx, dy) in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
            let beside = Cell {
                x: cell.x + dx,
                y: cell.y + dy,
            };
            if holds(beside) || beside.y > isle.cell.y {
                continue;
            }
            let far = |way: i32| if way > 0 { TILE - 1.0 } else { 0.0 };
            for from in DASHES {
                let dash = if dy != 0 {
                    let at = at.offset(from, far(dy));
                    Rect::new(at.x, at.y, LONG, 1.0)
                } else {
                    let at = at.offset(far(dx), from);
                    Rect::new(at.x, at.y, 1.0, LONG)
                };
                canvas.rect(dash, light);
            }
        }
    }
}

/// Место для кубика на камне. Третий кубик класть не обязательно, и его место бледнее.
pub fn draw_slot(canvas: &mut Canvas, cell: Cell, is_needed: bool, time: f64, is_calm: bool) {
    let share = if is_needed { 1.4 } else { 0.7 };
    let light = DASH.alpha(breath(time, is_calm) * share);
    let at = corner(cell);
    for from in DASHES {
        for side in [1.0, TILE - 2.0] {
            let (row, column) = (at.offset(from, side), at.offset(side, from));
            canvas.rect(Rect::new(row.x, row.y, LONG, 1.0), light);
            canvas.rect(Rect::new(column.x, column.y, 1.0, LONG), light);
        }
    }
}

/// Клетка дачи, где блока ещё нет: пунктир и чуть светлее внутри, чтобы его было видно на любом небе.
pub fn draw_gap(canvas: &mut Canvas, cell: Cell, time: f64, is_calm: bool) {
    let at = corner(cell);
    let inside = Rect::new(at.x + 1.0, at.y + 1.0, TILE as f32 - 2.0, TILE as f32 - 2.0);
    canvas.rect(inside, DASH.alpha(0.2));
    draw_slot(canvas, cell, true, time, is_calm);
}

/// Дымок над трубой: печка топится.
pub fn draw_smoke(canvas: &mut Canvas, chimney: Vec2, time: f64, is_calm: bool) {
    const PUFFS: i32 = 4;
    for i in 0..PUFFS {
        let share = f64::from(i) / f64::from(PUFFS);
        let age = if is_calm {
            share
        } else {
            (share + time * 0.22) % 1.0
        };
        let drift = 5.0 * age + 2.0 * sin(age * TAU + f64::from(i));
        let at = chimney.offset(drift, -3.0 - 26.0 * age).rounded();
        canvas.disk(at, 2.0 + 4.0 * age, Rgba::WHITE.alpha(0.45 * (1.0 - age)));
    }
}

/// Кубик спел: круг его цвета расходится, а нотка улетает вверх.
pub fn draw_ring(canvas: &mut Canvas, ring: &CubeRing) {
    draw_note(
        canvas,
        center((ring.cell.x, ring.cell.y)),
        ring.color,
        ring.age,
    );
}

/// То же вокруг любой точки: голос `voice` прозвучал `age` секунд назад.
pub fn draw_note(canvas: &mut Canvas, at: Vec2, voice: u8, age: f64) {
    let share = (age / CUBE_RING).clamp(0.0, 1.0);
    let light = tone(voice).lightened(0.25).alpha(0.9 * (1.0 - share));
    canvas.arc(at, 8.0 + 20.0 * share, (0.0, TAU), 32, 2.0, light);
    let note = at.offset(3.0, -14.0 - 18.0 * share).rounded();
    let mut dot = |x: f32, y: f32, w: f32, h: f32| {
        canvas.rect(Rect::new(note.x + x, note.y + y, w, h), light);
    };
    dot(-3.0, 0.0, 4.0, 3.0);
    dot(0.0, -7.0, 1.0, 8.0);
    dot(1.0, -7.0, 2.0, 1.0);
    dot(3.0, -6.0, 1.0, 3.0);
}

/// Искры на ряду, который только что вырос.
pub fn draw_growth(canvas: &mut Canvas, isle: &Isle, row: i32, notes: &[u8], time: f64) {
    for (cell, brick) in isle.bricks().filter(|(cell, _)| cell.y == row + 1) {
        let color = brick.tile(notes).and_then(voice).map_or(DASH, tone);
        spark(canvas, cell, color, time);
    }
}

/// Искра на клетке, которую друг только что достроил.
pub fn draw_spark(canvas: &mut Canvas, cell: Cell, time: f64) {
    spark(canvas, cell, DASH, time);
}

fn spark(canvas: &mut Canvas, cell: Cell, color: Rgba, time: f64) {
    let beat = 0.5 + 0.5 * sin(time * 9.0 + f64::from(cell.x) * 1.9);
    let at = center((cell.x, cell.y));
    star(canvas, at, color, 2.0 + 3.0 * beat, 1.0);
}
