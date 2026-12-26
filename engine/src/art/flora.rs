//! Растения, которые занимают клетки: свечник, Большое дерево и гирлянда.
use super::{brush, ground::felt, pal, pal::id, Picture, Rgba, BOTTOM, LEFT, RIGHT, SIZE, TOP};

const LAST: i32 = SIZE - 1;
/// Высота шляпки свечника и место стебля в клетке.
const CAP: i32 = 9;
const STEM: i32 = 6;

/// На сколько пикселей вырезан край листвы в каждой точке.
const FRINGE: [i32; 16] = [2, 1, 0, 0, 1, 2, 1, 0, 1, 2, 2, 1, 0, 0, 1, 2];

/// Фонарик гирлянды: w — проволока, d — ободок, y — бумага, h — свет, c — огонёк, t — кисточка.
pub const LANTERN: [&str; 13] = [
    "................",
    "wwwwwwwwwwwwwwww",
    ".......ww.......",
    ".....dddddd.....",
    "....yyyyyyyy....",
    "...yyyhhhhyyy...",
    "...yyhhcchhyy...",
    "...yyhhcchhyy...",
    "...yyyhhhhyyy...",
    "....yyyyyyyy....",
    ".....dddddd.....",
    ".......tt.......",
    ".......tt.......",
];

pub(super) fn tile(tile: u8, texture: i32, mask: u8) -> Picture {
    let open = |side: u8| mask & side != 0;
    match tile {
        id::BARK => bark(texture, mask),
        id::FOLIAGE => foliage(texture, mask),
        id::GARLAND => {
            // Фонарик в кроне висит среди листьев, сам по себе — на прозрачном фоне.
            let mut t = if mask == 15 {
                Picture::new()
            } else {
                foliage(texture, mask)
            };
            garland(&mut t);
            t
        }
        id::TREE => {
            let mut t = Picture::new();
            stem(&mut t, texture);
            if open(TOP) {
                cap(&mut t, false);
            }
            t
        }
        _ => {
            let mut t = Picture::new();
            cap(&mut t, open(TOP));
            if open(BOTTOM) {
                for x in (1..SIZE).step_by(4) {
                    t.set(x, CAP + 1, pal::FL1_D.darkened(0.15));
                }
            }
            t
        }
    }
}

/// Стебель в просвете шляпки, ниже её плиты.
pub(super) fn stem_below_cap(texture: i32) -> Picture {
    let mut t = Picture::new();
    stem(&mut t, texture);
    t.rect(0, 0, SIZE, CAP, Rgba::hex(0));
    t
}

fn stem(t: &mut Picture, texture: i32) {
    let color = pal::FL3;
    let columns = [
        color.lightened(0.12),
        color,
        color.darkened(0.05),
        color.darkened(0.22),
    ];
    for (x, column) in (STEM..).zip(columns) {
        t.rect(x, 0, 1, SIZE, column);
    }
    if texture % 2 == 1 {
        t.rect(STEM, 3 + texture * 3, 4, 1, pal::FL1); // Кольцо роста.
    }
    let fibre = (5 + texture * 5) % SIZE;
    if fibre + 2 < SIZE {
        t.rect(STEM + 1, fibre, 1, 2, color.darkened(0.14));
    }
}

fn cap(t: &mut Picture, top: bool) {
    let (color, dark) = (pal::FL1, pal::FL1_D);
    t.rect(0, 0, SIZE, CAP, color);
    t.rect(0, 0, SIZE, 1, color.lightened(0.2));
    t.rect(0, CAP - 1, SIZE, 1, dark);
    for x in (0..SIZE).step_by(2) {
        t.set(x, CAP - 2, color.lerp(dark, 0.45));
        t.set(x, CAP, dark.darkened(0.15));
    }
    let spots: &[(i32, i32)] = if top {
        &[(2, 3), (7, 5), (12, 3)]
    } else {
        &[(6, 4)]
    };
    for &(x, y) in spots {
        t.rect(x, y, 2, 2, pal::FL3);
    }
    // Споры поверх всех пятен: ночью шейдер зажигает именно этот цвет.
    for &(x, y) in spots {
        t.set(x + 1, y + 1, pal::BIO);
    }
}

fn bark(texture: i32, mask: u8) -> Picture {
    let mut t = Picture::new();
    let mut rng = brush(id::BARK, 0, texture as usize, 0);
    let [base, dark, hi] = pal::YARD_BARK;
    for x in 0..SIZE {
        let tone = f64::from(rng.range(-0.07, 0.07));
        t.rect(x, 0, 1, SIZE, base.toned(tone));
    }
    for groove in 0..3 {
        let x = 2 + groove * 5 + (texture + groove) % 3;
        let from = rng.int(0, 4);
        let to = rng.int(10, SIZE);
        for y in from..to {
            t.set(x, y, dark);
            if y % 3 != 0 {
                t.set(x + 1, y, base.lerp(hi, 0.45));
            }
        }
    }
    if texture == 2 {
        t.rect(6, 6, 4, 3, dark); // Сучок.
        t.rect(7, 7, 2, 1, base.lerp(hi, 0.35));
    }
    if mask & LEFT != 0 {
        t.rect(0, 0, 1, SIZE, hi);
        t.rect(1, 0, 1, SIZE, base.lerp(hi, 0.5));
    }
    if mask & RIGHT != 0 {
        t.rect(LAST, 0, 1, SIZE, dark.darkened(0.15));
        t.rect(LAST - 1, 0, 1, SIZE, base.lerp(dark, 0.6));
    }
    if mask & TOP != 0 {
        t.rect(0, 0, SIZE, 1, hi);
        t.rect(0, 1, SIZE, 1, base.lerp(hi, 0.4));
        for x in (3..SIZE).step_by(4) {
            t.set(x, 1, dark);
        }
    }
    if mask & BOTTOM != 0 {
        t.rect(0, LAST, SIZE, 1, dark.darkened(0.2));
    }
    t
}

fn foliage(texture: i32, mask: u8) -> Picture {
    let mut t = Picture::new();
    let mut rng = brush(id::FOLIAGE, 0, texture as usize, 0);
    let [leaf, dark, hi] = pal::YARD_LEAF;
    let base = leaf.toned([0.0, 0.035, -0.03, -0.07][texture as usize]);
    let tones = [base, base.lerp(dark, 0.45), base.lerp(hi, 0.35)];
    felt(&mut t, tones, &mut rng, 0.5);
    for _ in 0..5 {
        let (x, y) = (rng.int(1, SIZE - 3), rng.int(1, SIZE - 3));
        t.set(x, y, hi);
        t.set(x + 1, y, base.lerp(hi, 0.5));
        t.set(x, y + 1, base.lerp(dark, 0.6));
    }
    for i in 0..[2, 1, 1, 0][texture as usize] {
        let (x, y) = (3 + i * 7 + texture, 4 + (i * 5 + texture * 3) % 8);
        t.rect(x, y, 2, 2, pal::YARD_BLOSSOM);
        t.set(x + 1, y + 1, pal::YARD_BLOSSOM.darkened(0.12));
    }
    if mask == 0 {
        return t;
    }
    let open = |side: u8| mask & side == side;
    let notch = |along: i32, shift: i32| FRINGE[((along + shift) % SIZE) as usize];
    for y in 0..SIZE {
        for x in 0..SIZE {
            let (from_right, from_bottom) = (LAST - x, LAST - y);
            let gone = (open(TOP) && y < notch(x, texture * 5))
                || (open(BOTTOM) && from_bottom < notch(x, 7 + texture * 3))
                || (open(LEFT) && x < notch(y, 3 + texture * 5))
                || (open(RIGHT) && from_right < notch(y, 11 + texture * 3))
                || (open(TOP | LEFT) && x + y < 4)
                || (open(TOP | RIGHT) && from_right + y < 4)
                || (open(BOTTOM | LEFT) && x + from_bottom < 4)
                || (open(BOTTOM | RIGHT) && from_right + from_bottom < 4);
            if gone {
                t.set(x, y, Rgba::rgb(0.0, 0.0, 0.0).alpha(0.0));
            }
        }
    }
    // Кромка: снизу и справа тёмная, сверху и слева светлая.
    let shape = t.clone();
    let bare = |x: i32, y: i32| {
        if y < 0 {
            open(TOP)
        } else if y > LAST {
            open(BOTTOM)
        } else if x < 0 {
            open(LEFT)
        } else if x > LAST {
            open(RIGHT)
        } else {
            shape.empty(x, y)
        }
    };
    for y in 0..SIZE {
        for x in 0..SIZE {
            if shape.empty(x, y) {
                continue;
            }
            if bare(x, y + 1) || bare(x + 1, y) {
                t.set(x, y, dark);
            } else if bare(x, y - 1) || bare(x - 1, y) {
                t.set(x, y, hi);
            }
        }
    }
    t
}

fn garland(t: &mut Picture) {
    let [paper, rim, light] = pal::YARD_GLOW;
    for (y, row) in (0..).zip(LANTERN) {
        for (x, ch) in (0..).zip(row.bytes()) {
            let color = match ch {
                b'w' => pal::YARD_WIRE,
                b'd' => rim,
                b'y' => paper,
                b'h' => light,
                b'c' => Rgba::WHITE,
                b't' => pal::YARD_TASSEL,
                _ => continue,
            };
            t.set(x, y, color);
        }
    }
}
