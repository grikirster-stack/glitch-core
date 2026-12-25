//! Порода восьми поверхностей: камень, глина, песок, мох и кромки открытых сторон.
use super::{
    brush, chance, ore, pal, pal::id, round, sin, Picture, Rgba, BONES, FOREST, PAVED, SIZE,
};
use crate::rng::Rng;
use core::f64::consts::TAU;

const LAST: i32 = SIZE - 1;

pub(super) fn tile(tile: u8, ground: usize, texture: usize) -> Picture {
    let mut t = Picture::new();
    let mut rng = brush(tile, ground, texture, 0);
    match tile {
        id::DIRT => clay(&mut t, ground, &mut rng),
        id::GRASS => {
            // Земля под травой та же, что у глины этой фактуры.
            clay(&mut t, ground, &mut brush(id::DIRT, ground, texture, 0));
            match ground {
                3 => snow(&mut t, &mut rng),
                4 => mycelium(&mut t, &mut rng),
                PAVED => paving(&mut t, &mut rng),
                FOREST => forest_floor(&mut t, &mut rng),
                BONES => dry_ground(&mut t, &mut rng),
                _ => lichen(&mut t, ground, &mut rng),
            }
        }
        id::SAND | id::SANDSTONE => sand(&mut t, ground, tile == id::SANDSTONE, &mut rng),
        id::MOSS => moss(&mut t, ground, &mut rng),
        _ => {
            rock(
                &mut t,
                ground,
                texture,
                &mut brush(id::STONE, ground, texture, 0),
            );
            if tile != id::STONE {
                t.blend(&ore::pattern(tile, texture));
            }
        }
    }
    t
}

/// Основа, тень, блик и акцент поверхности.
fn colors(ground: usize) -> [Rgba; 4] {
    use pal::*;
    match ground {
        1 => [M_BASE, M_DARK, M_HI, M_GLOW],
        2 => [D_BASE, D_DARK, D_HI, D_GLOW],
        3 => [FROST, FROST_D, FROST_HI, SNOW],
        4 => [MYC, MYC_D, MYC_HI, MYC_TOP],
        PAVED => [C_BASE, C_DARK, C_HI, PAVE],
        FOREST => [F_BASE, F_DARK, F_HI, F_MOSS],
        BONES => [B_BASE, B_DARK, B_HI, B_GRASS],
        _ => [S_BASE, S_DARK, S_HI, S_TOP],
    }
}

/// «Войлок»: мягкие пятна 4 × 4 и крапины 2 × 2.
pub(super) fn felt(t: &mut Picture, [base, dark, hi]: [Rgba; 3], rng: &mut Rng, amp: f64) {
    let blobs: [f32; 16] = core::array::from_fn(|_| rng.randf());
    let specks: [f32; 64] = core::array::from_fn(|_| rng.randf());
    for y in 0..SIZE {
        for x in 0..SIZE {
            let n = f64::from(blobs[((y >> 2) * 4 + (x >> 2)) as usize]);
            let speck = f64::from(specks[((y >> 1) * 8 + (x >> 1)) as usize]);
            let color = if speck < 0.06 {
                dark
            } else if speck > 0.95 {
                hi
            } else {
                base.lerp(if n < 0.5 { dark } else { hi }, (n - 0.5).abs() * amp)
            };
            t.set(x, y, color);
        }
    }
}

/// Нити мицелия. Кривая периодична по ширине тайла, соседние клетки стыкуются.
fn threads(
    t: &mut Picture,
    color: Rgba,
    rng: &mut Rng,
    count: usize,
    density: f64,
    glow: Option<(Rgba, f64)>,
) {
    for _ in 0..count {
        let middle = rng.int(2, 13);
        let height = f64::from(rng.int(1, 2));
        let phase = f64::from(rng.randf()) * TAU;
        for x in 0..SIZE {
            if f64::from(rng.randf()) > density {
                continue;
            }
            let wave = sin(TAU * f64::from(x) / 16.0 + phase);
            let y = (middle + round(height * wave)).clamp(0, LAST);
            let lit = glow.filter(|&(_, share)| chance(rng, share));
            t.set(x, y, lit.map_or(color, |(glow, _)| glow));
        }
    }
}

/// Камешки в две строки с бликом в углу.
pub(super) fn pebbles(t: &mut Picture, dark: Rgba, hi: Rgba, rng: &mut Rng, count: usize) {
    for _ in 0..count {
        let w = rng.int(2, 3);
        let x = rng.int(1, LAST - w);
        let y = rng.int(1, SIZE - 3);
        t.rect(x, y, w, 2, dark);
        t.set(x, y, hi);
    }
}

fn rock(t: &mut Picture, ground: usize, texture: usize, rng: &mut Rng) {
    let [mut base, dark, mut hi, _] = colors(ground);
    let deep = matches!(ground, 1 | 2);
    if !deep {
        // На поверхности камень чуть темнее глины.
        (base, hi) = (base.lerp(dark, 0.25), base.lerp(hi, 0.5));
    }
    felt(t, [base, dark, hi], rng, 0.7);
    if !deep {
        // Пласт: горизонтальный шов с разрывами.
        let seam = rng.int(5, 11);
        for x in 0..SIZE {
            if chance(rng, 0.8) {
                t.set(x, seam, dark);
                if chance(rng, 0.3) {
                    t.set(x, seam - 1, base.lerp(dark, 0.5));
                }
            }
        }
        pebbles(t, dark, hi, rng, 2);
        threads(t, hi.lerp(base, 0.3), rng, 1, 0.45, None);
    } else if ground == 1 {
        pebbles(t, dark, hi, rng, 1);
        let faint = pal::M_GLOW.lerp(base, 0.6);
        let glow = Some((pal::M_GLOW, 0.18));
        threads(t, faint, rng, 1 + (texture & 1), 0.38, glow);
    } else {
        pebbles(t, dark, hi, rng, 2);
        if texture & 1 == 0 {
            // Светящаяся трещина: жар снизу.
            let mut x = rng.int(3, 12);
            for y in 0..SIZE {
                if chance(rng, 0.35) {
                    x = wander(x, rng);
                }
                t.set(x, y, pal::D_GLOW);
                t.set(x + 1, y, base.lerp(pal::D_GLOW, 0.25));
            }
        } else {
            for _ in 0..4 {
                let (x, y) = (rng.int(1, 14), rng.int(1, 14));
                t.set(x, y, pal::D_GLOW.lerp(base, 0.35));
            }
        }
    }
}

/// Трещина шагает на пиксель вправо или влево, не выходя к краям.
pub(super) fn wander(x: i32, rng: &mut Rng) -> i32 {
    let step = if f64::from(rng.randf()) > 0.5 { 1 } else { -1 };
    (x + step).clamp(1, SIZE - 2)
}

fn clay(t: &mut Picture, ground: usize, rng: &mut Rng) {
    let [dark, _, base, _] = colors(ground);
    felt(t, [base, dark, base.lightened(0.12)], rng, 0.8);
    threads(t, base.lightened(0.28), rng, 2, 0.65, None);
    if ground == 1 {
        threads(t, pal::M_GLOW, rng, 1, 0.3, None);
    }
    // Корешки: короткие тёмные чёрточки.
    for _ in 0..2 {
        let x = rng.int(1, 12);
        let y = rng.int(4, 14);
        t.rect(x, y, rng.int(2, 3), 1, dark.darkened(0.12));
    }
}

/// Мостовая города: два ряда камней со сдвигом, под рядом тёмная полоса.
fn paving(t: &mut Picture, rng: &mut Rng) {
    use pal::{PAVE, PAVE_D, PAVE_GAP, PAVE_HI};
    for row in 0..2 {
        let y = row * 4;
        let tones: [f32; 5] = core::array::from_fn(|_| rng.range(-0.07, 0.07));
        for x in 0..SIZE {
            let shifted = x + row * 2;
            if shifted % 4 == 3 {
                t.rect(x, y, 1, 3, PAVE_GAP);
                continue;
            }
            let body = PAVE.toned(f64::from(tones[(shifted / 4 % 5) as usize]));
            let shaded = shifted % 4 == 2 || row == 1;
            t.set(
                x,
                y,
                if row == 0 {
                    PAVE_HI
                } else {
                    body.lightened(0.12)
                },
            );
            t.set(x, y + 1, body);
            t.set(x, y + 2, if shaded { PAVE_D } else { body.darkened(0.1) });
        }
        let seam = if row == 0 {
            PAVE_GAP
        } else {
            PAVE_GAP.darkened(0.2)
        };
        t.rect(0, y + 3, SIZE, 1, seam);
    }
}

/// Мох Ёлочного леса с тёмным исподом и опавшей хвоей.
fn forest_floor(t: &mut Picture, rng: &mut Rng) {
    use pal::{F_MOSS, F_MOSS2, F_MOSS_D, F_NEEDLE, F_NEEDLE2};
    let mut depth = 4;
    for x in 0..SIZE {
        if x % 2 == 0 {
            depth = 3 + rng.int(0, 2);
        }
        for y in 0..depth {
            let moss = f64::from(rng.randf()) > 0.12;
            t.set(x, y, if moss { F_MOSS } else { F_MOSS_D });
        }
        t.set(x, depth, F_MOSS_D);
        if chance(rng, 0.2) {
            t.set(x, depth + 1, F_MOSS_D);
        }
        t.set(x, 0, if chance(rng, 0.5) { F_MOSS2 } else { F_MOSS });
    }
    for k in 0..4 {
        let (x, y) = (rng.int(0, SIZE - 3), rng.int(0, 3));
        let color = if k % 2 == 0 { F_NEEDLE } else { F_NEEDLE2 };
        t.set(x, y, color);
        t.set(x + 1, y + i32::from(k % 3 == 0), color);
        if k == 1 {
            t.set(x + 2, y + 1, color);
        }
    }
}

/// Выгоревшая трава Костяного края и трещины в глине под ней.
fn dry_ground(t: &mut Picture, rng: &mut Rng) {
    for x in 0..SIZE {
        let depth = 1 + i32::from(chance(rng, 0.45));
        t.rect(x, 0, 1, depth, pal::B_GRASS);
        if chance(rng, 0.35) {
            t.set(x, 0, pal::B_GRASS2);
        }
    }
    for _ in 0..2 {
        let from = rng.int(1, 13);
        let mut y = rng.int(5, 12);
        for x in from..from + 4 {
            if y >= 3 {
                t.set(x, y, pal::B_CRACK);
            }
            y += rng.int(-1, 1);
        }
    }
}

fn lichen(t: &mut Picture, ground: usize, rng: &mut Rng) {
    let (top, tip) = match ground {
        1 => (pal::M_HI.lerp(pal::M_GLOW, 0.35), pal::M_GLOW),
        2 => (pal::D_HI, pal::D_GLOW),
        _ => (pal::S_TOP, pal::S_TOP2),
    };
    let mut depth = 3;
    for x in 0..SIZE {
        if x % 2 == 0 {
            depth = 3 + rng.int(0, 2);
        }
        t.rect(x, 0, 1, depth, top);
        t.set(x, depth, top.darkened(0.3));
        if chance(rng, 0.18) {
            t.set(x, depth + 1, top); // Нить уходит в глину.
        }
        t.set(x, 0, if chance(rng, 0.45) { tip } else { top });
    }
}

/// Пушистый ковёр грибного леса с бирюзовыми огоньками.
fn mycelium(t: &mut Picture, rng: &mut Rng) {
    let (top, tip) = (pal::MYC_TOP, pal::MYC_TOP2);
    let mut depth = 4;
    for x in 0..SIZE {
        if x % 2 == 0 {
            depth = 3 + rng.int(0, 2);
        }
        for y in 0..depth {
            let plain = f64::from(rng.randf()) > 0.12;
            t.set(x, y, if plain { top } else { tip });
        }
        t.set(x, depth, top.darkened(0.3));
        if chance(rng, 0.3) {
            for k in 0..rng.int(1, 3) {
                t.set(x, depth + k, top.darkened(0.15));
            }
        }
        t.set(x, 0, if chance(rng, 0.5) { tip } else { top });
    }
    for _ in 0..2 {
        let (x, y) = (rng.int(1, 14), rng.int(0, 2));
        t.set(x, y, pal::M_GLOW);
    }
}

/// Снежная шапка с голубой тенью поверх мёрзлой глины.
fn snow(t: &mut Picture, rng: &mut Rng) {
    let mut depth = 6;
    for x in 0..SIZE {
        if x % 2 == 0 {
            depth = 5 + rng.int(0, 3);
        }
        for y in 0..depth {
            let r = f64::from(rng.randf());
            let color = if r < 0.08 {
                pal::SNOW_D
            } else if r > 0.94 {
                pal::SNOW_HI
            } else {
                pal::SNOW
            };
            t.set(x, y, color);
        }
        t.set(x, depth, pal::SNOW_BLUE);
        if chance(rng, 0.3) {
            t.set(x, depth + 1, pal::SNOW_D);
        }
        t.set(x, 0, pal::SNOW_HI);
    }
}

fn sand(t: &mut Picture, ground: usize, layered: bool, rng: &mut Rng) {
    let [shade, _, light, _] = colors(ground);
    let mix = if matches!(ground, 0 | PAVED) {
        0.0
    } else {
        0.55
    };
    let base = pal::SAND.lerp(light, mix);
    let dark = pal::SAND_D.lerp(shade, mix);
    let hi = pal::SAND_HI.lerp(light, mix);
    for y in 0..SIZE {
        for x in 0..SIZE {
            let r = f64::from(rng.randf());
            let color = if r < 0.12 {
                dark
            } else if r > 0.9 {
                hi
            } else {
                base
            };
            t.set(x, y, color);
        }
    }
    if layered {
        for y in [3, 7, 11, 15] {
            for x in 0..SIZE {
                if chance(rng, 0.85) {
                    t.set(x, y, dark.darkened(0.08));
                }
            }
        }
    }
}

fn moss(t: &mut Picture, ground: usize, rng: &mut Rng) {
    use pal::*;
    let (base, hi) = match ground {
        1 => (M_HI, M_GLOW),
        2 => (D_HI, D_GLOW),
        3 => (SNOW_D, SNOW_HI),
        4 => (MYC_TOP, MYC_TOP2),
        FOREST => (F_MOSS, F_MOSS2),
        BONES => (B_GRASS, B_GRASS2),
        _ => (S_TOP, S_TOP2),
    };
    let dark = base.darkened(0.32);
    felt(t, [base, dark, hi], rng, 0.8);
    for x in 0..SIZE {
        t.set(x, LAST, dark);
        if chance(rng, 0.5) {
            t.set(x, 0, hi);
        }
    }
}

/// Прозрачные накладки открытых сторон: верх, право, низ, лево.
pub(super) fn edges(tile: u8, ground: usize) -> [Picture; 4] {
    let [_, dark, light, _] = colors(ground);
    let mut rng = brush(tile, ground, 0, 5);
    let [mut top, mut right, mut bottom, mut left] = [const { Picture([[0; 4]; 256]) }; 4];
    right.rect(LAST, 0, 1, SIZE, dark);
    left.rect(0, 0, 1, SIZE, dark);
    for x in 0..SIZE {
        // Потолок пещеры: в средних пещерах свисают гифы со светящимися кончиками.
        bottom.set(x, LAST, dark);
        let r = f64::from(rng.randf());
        match ground {
            1 if r < 0.3 => {
                let length = rng.int(2, 6);
                bottom.rect(x, SIZE - length, 1, length, pal::M_HI);
                bottom.set(x, LAST, pal::M_GLOW);
            }
            2 if r < 0.18 => bottom.set(x, LAST, pal::D_GLOW),
            1 | 2 => (),
            _ if r < 0.25 => bottom.set(x, LAST - 1, dark),
            _ => (),
        }
    }
    let grown = matches!(tile, id::GRASS | id::MOSS);
    let rim = if tile == id::SAND {
        pal::SAND_HI
    } else {
        light
    };
    let dirt = tile == id::DIRT;
    for x in 0..SIZE {
        let r = f64::from(rng.randf());
        // Полоска растений по голому краю: пятно в пиксель, у половины — в два.
        let mut patch = |top: &mut Picture, share: f64, color: Rgba| {
            top.set(x, 0, rim);
            if r < share {
                top.set(x, 0, color);
                if chance(&mut rng, 0.5) {
                    top.set(x, 1, color);
                }
            }
        };
        match ground {
            0 if tile == id::GRASS => tips(&mut top, x, r < 0.4, pal::S_TOP2),
            0 if tile == id::MOSS => tips(&mut top, x, r < 0.3, pal::S_TOP2),
            0 => patch(&mut top, if dirt { 0.4 } else { 0.2 }, pal::S_TOP),
            1 => {
                top.set(x, 0, pal::M_HI);
                tips(&mut top, x, r < 0.14, pal::M_GLOW);
            }
            2 => {
                top.set(x, 0, pal::D_HI);
                tips(&mut top, x, r < 0.15, pal::D_GLOW);
            }
            3 => {
                // Снежная шапка на любом открытом верху.
                let depth = 2 + i32::from(r < 0.4);
                top.rect(x, 0, 1, depth, pal::SNOW);
                top.set(x, 0, pal::SNOW_HI);
                top.set(x, depth, pal::SNOW_BLUE);
            }
            4 => {
                if grown {
                    tips(&mut top, x, r < 0.35, pal::MYC_TOP2);
                } else {
                    patch(&mut top, if dirt { 0.45 } else { 0.25 }, pal::MYC_TOP);
                }
                tips(&mut top, x, r > 0.95, pal::M_GLOW);
            }
            FOREST if grown => tips(&mut top, x, r < 0.4, pal::F_MOSS2),
            FOREST => {
                patch(&mut top, if dirt { 0.45 } else { 0.25 }, pal::F_MOSS);
                tips(&mut top, x, r > 0.93, pal::F_NEEDLE);
            }
            BONES if grown => tips(&mut top, x, r < 0.3, pal::B_GRASS2),
            BONES => {
                top.set(x, 0, rim);
                tips(&mut top, x, r < 0.2, pal::B_GRASS);
            }
            _ if grown => (),
            _ => top.set(x, 0, rim),
        }
    }
    [top, right, bottom, left]
}

fn tips(top: &mut Picture, x: i32, grows: bool, color: Rgba) {
    if grows {
        top.set(x, 0, color);
    }
}
