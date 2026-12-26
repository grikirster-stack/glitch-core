//! Картинки декора: лишайник, завесы, трутовики, мешки и трубки глубин.
//! `paint` из scripts/world/decor.gd.
use super::{flora, pal, Picture, Rgba, SIZE};
use crate::{
    decor::{Kind, TEXTURES},
    rng::Rng,
};
use alloc::vec::Vec;

/// Все картинки подряд, у каждого вида две фактуры. Вторая зеркальная и с другим разбросом.
pub fn decor() -> Vec<Picture> {
    let look = |kind| (0..TEXTURES as i32).map(move |texture| paint(kind, texture));
    Kind::ALL.into_iter().flat_map(look).collect()
}

fn paint(kind: Kind, texture: i32) -> Picture {
    let mut t = Picture::new();
    let mut rng = Rng::new(7331 + kind as i64 * 101 + i64::from(texture) * 17);
    match kind {
        Kind::BubbleLow => bubbles_low(&mut t, texture),
        Kind::BubbleHigh => bubbles_high(&mut t, texture),
        Kind::Shelf => shelf(&mut t, texture),
        Kind::Puff => puff(&mut t, &mut rng),
        Kind::HyphaeTop | Kind::HyphaeLow | Kind::HyphaeShort => hyphae(&mut t, kind, texture),
        Kind::Polypore => polypore(&mut t, texture),
        Kind::Sacs => sacs(&mut t, texture),
        Kind::Tubes => tubes(&mut t, &mut rng),
        Kind::Stem => return flora::stem_below_cap(texture * 2 + 1),
    }
    if texture == 1 {
        t.flip();
    }
    t
}

/// Нити стоят в одних столбцах в обеих клетках, поэтому связка цельная.
const THREADS: [i32; 4] = [2, 6, 10, 13];

fn bubbles_low(t: &mut Picture, texture: i32) {
    for x in THREADS {
        t.rect(x, 0, 1, SIZE, pal::FL2_D);
    }
    let x = [9, 5][texture as usize];
    t.rect(x, 6, 4, 4, pal::FL2.alpha(0.9));
    t.rect(x, 6, 4, 1, pal::FL2.lightened(0.25));
    t.rect(x + 3, 7, 1, 3, pal::FL2_D);
}

fn bubbles_high(t: &mut Picture, texture: i32) {
    let tops = [[3, 9, 1, 6], [7, 2, 10, 4]][texture as usize];
    for (x, y) in THREADS.into_iter().zip(tops) {
        t.rect(x, y + 4, 1, SIZE - y - 4, pal::FL2_D);
        t.rect(x - 2, y, 5, 5, pal::FL2.alpha(0.9));
        t.rect(x - 2, y, 5, 1, pal::FL2.lightened(0.25));
        t.rect(x + 2, y + 1, 1, 4, pal::FL2_D);
        t.set(x - 1, y + 1, Rgba::WHITE.alpha(0.85));
    }
}

fn shelf(t: &mut Picture, texture: i32) {
    let (cap, light) = (pal::FL1, pal::FL1.lightened(0.2));
    t.rect(2, 12, 12, 2, pal::FL1_D);
    t.rect(4, 9, 8, 2, cap);
    t.rect(4, 9, 8, 1, light);
    let top = if texture == 1 {
        t.rect(5, 6, 6, 2, cap);
        t.rect(5, 6, 6, 1, light);
        6
    } else {
        9
    };
    t.rect(7, top, 2, SIZE - top, pal::FL3);
    t.rect(8, top, 1, SIZE - top, pal::FL3.darkened(0.18));
}

fn puff(t: &mut Picture, rng: &mut Rng) {
    let color = pal::FL3;
    for (size, x) in [(5, 2), (3, 8), (4, 11)] {
        let (x, y) = (x + rng.int(-1, 0), SIZE - size);
        t.rect(x, y, size, size, color);
        t.rect(x, y, size, 1, color.lightened(0.1));
        t.rect(x + size - 1, y + 1, 1, size - 1, color.darkened(0.2));
        t.rect(x, SIZE - 1, size, 1, pal::S_TOP.darkened(0.1));
        t.set(x + size / 2, y, pal::FL1_D);
    }
}

fn hyphae(t: &mut Picture, kind: Kind, texture: i32) {
    let thread = pal::M_HI.lerp(pal::M_GLOW, 0.25);
    // Нить от потолка до 28 точек. Нижняя клетка показывает то, что не вошло в верхнюю.
    let top = if kind == Kind::HyphaeLow { -SIZE } else { 0 };
    for k in 0..7 {
        let x = 1 + k * 2;
        let length = if kind == Kind::HyphaeShort {
            3 + (k * 5 + texture * 3 + 1) * 7 % 12
        } else {
            4 + (k * 7 + texture * 5 + 3) * 11 % 25
        };
        let tip = top + length;
        t.rect(x, top, 1, length, thread);
        t.set(x, tip - 1, pal::M_GLOW);
        let is_bright = (k + texture) % 3 == 0;
        t.set(x, tip, if is_bright { pal::BIO_CORE } else { pal::M_GLOW });
    }
}

/// Две полки на ножке, нижняя кромка каждой светится.
fn polypore(t: &mut Picture, texture: i32) {
    let top = 1 + texture;
    t.rect(7, top + 1, 2, SIZE - top - 1, pal::M_HI);
    t.rect(2, top + 5, 12, 2, pal::FL2_D);
    t.rect(4, top, 9, 2, pal::FL2);
    t.rect(4, top, 9, 1, pal::FL2.lightened(0.2));
    t.rect(4, top + 7, 8, 1, pal::M_GLOW);
    t.rect(5, top + 2, 7, 1, pal::M_GLOW);
}

/// Мешки на общем корне со светящимся ядром. Над большим — трубка со спорой.
fn sacs(t: &mut Picture, texture: i32) {
    t.rect(0, 14, SIZE, 2, pal::D_HI);
    let [small, big] = [[(1, 7, 6), (7, 2, 8)], [(0, 8, 5), (6, 3, 9)]][texture as usize];
    for (x, y, side) in [small, big] {
        t.rect(x + side / 2, y + side, 1, 14 - y - side, pal::D_HI);
        t.rect(x, y, side, side, pal::D_HI);
        t.rect(x + 1, y + 1, side - 2, side - 2, pal::SAC);
        t.rect(x + 1, y + 1, side - 2, 1, pal::SAC_HI);
        let core = (side / 3).max(2);
        let margin = (side - core) / 2;
        t.rect(x + margin, y + margin, core, core, pal::D_GLOW);
    }
    let (x, y, _) = big;
    t.rect(x + 2, y - 2, 1, 2, pal::D_HI);
    t.set(x + 2, (y - 3).max(0), pal::D_GLOW);
}

/// Столбики разной высоты, кончики тлеют, над некоторыми летит спора.
fn tubes(t: &mut Picture, rng: &mut Rng) {
    t.rect(1, 14, 14, 2, pal::D_HI);
    for k in 0..4 {
        let (x, top) = (2 + k * 3, 9 - rng.int(0, 7));
        let color = if k % 2 == 0 {
            pal::D_HI.darkened(0.1)
        } else {
            pal::D_HI
        };
        t.rect(x, top, 2, 14 - top, color);
        t.rect(x, top, 2, 1, pal::D_GLOW);
        if rng.chance(0.6) {
            let spore = top - 2 - rng.int(0, 2);
            t.set(x + k % 2, spore.max(0), pal::D_GLOW);
        }
    }
}
