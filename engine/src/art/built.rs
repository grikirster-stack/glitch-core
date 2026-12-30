//! Блоки построек, снег, лёд и свои блоки миров сервера.
use super::{
    brush, chance,
    ground::{felt, pebbles, wander},
    pal,
    pal::id,
    sin, Picture, Rgba, SIZE,
};
use crate::{rng::Rng, state::State};

const LAST: i32 = SIZE - 1;

/// Узор своего блока из `DB.CUSTOM_PATTERNS`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, State)]
pub enum Pattern {
    Plain,
    Bricks,
    Stone,
    Planks,
    Crystal,
    Metal,
    Glow,
    Dots,
    Stripes,
    Tiles,
}

impl Pattern {
    /// Как узоры зовут в файле мира.
    pub(crate) const NAMES: [&str; 10] = [
        "plain", "bricks", "stone", "planks", "crystal", "metal", "glow", "dots", "stripes",
        "tiles",
    ];

    /// Узор по имени из файла мира. Незнакомый — ровный.
    pub(crate) fn named(name: &str) -> Self {
        match name {
            "bricks" => Self::Bricks,
            "stone" => Self::Stone,
            "planks" => Self::Planks,
            "crystal" => Self::Crystal,
            "metal" => Self::Metal,
            "glow" => Self::Glow,
            "dots" => Self::Dots,
            "stripes" => Self::Stripes,
            "tiles" => Self::Tiles,
            _ => Self::Plain,
        }
    }
}

/// Вид своего блока: узор и три цвета (основа, тень, блик).
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Style {
    pub pattern: Pattern,
    pub colors: [Rgba; 3],
}

impl Default for Style {
    fn default() -> Self {
        Self {
            pattern: Pattern::Plain,
            colors: [0x9A92A6, 0x6E667A, 0xC2BACE].map(Rgba::opaque),
        }
    }
}

/// Фонарь Мурграда: o — контур, d, m, l — рама, g — стекло, y, Y, w — огонёк.
const LANTERN: [&str; 16] = [
    "....ooo....",
    "...o...o...",
    "....ooo....",
    ".....o.....",
    "..ooooooo..",
    ".omllllldo.",
    "ooooooooooo",
    ".odgdgdgdo.",
    ".odyYdYydo.",
    ".odYwdwYdo.",
    ".odYwwwYdo.",
    ".odyYwYydo.",
    ".odgyyygdo.",
    "ooooooooooo",
    ".ommmmmmmo.",
    "..ooooooo..",
];

pub(super) fn tile(t: &mut Picture, tile: u8, styles: &[Style; 8], rng: &mut Rng) {
    use pal::*;
    match tile {
        id::BEDROCK => bedrock(t, rng),
        id::LOG => logs(t, rng),
        id::ICE => ice(t, rng),
        id::SNOW | id::SNOW_RAMP_R | id::SNOW_RAMP_L | id::SNOW_HALF => snow(t, tile, rng),
        id::MUSH_CAP => mushroom_cap(t, rng),
        id::RUBBER => rubber(t, rng),
        id::PLANKS => {
            let style = Style {
                pattern: Pattern::Planks,
                colors: YARD_PLANK,
            };
            custom(t, &style, rng);
        }
        id::ROOF => shingles(t),
        id::GEL => gel(t, rng),
        id::OBSIDIAN => obsidian(t, rng),
        id::ATOM_GLASS => atom_glass(t, rng),
        id::CUSTOM_0..=id::CUSTOM_7 => {
            custom(t, &styles[usize::from(tile - id::CUSTOM_0)], rng);
        }
        id::STEEL => {
            // Настил мастерской: две доски, шов, стык и медные гвоздики.
            let plank = METAL.lerp(HAZARD, 0.16);
            let seam = METAL_D.lerp(PLANK_SEAM, 0.35);
            t.rect(0, 0, 16, 16, plank);
            t.rect(0, 0, 16, 1, METAL_HI);
            t.rect(0, 7, 16, 1, seam);
            t.rect(0, 8, 16, 1, plank.lightened(0.35));
            t.rect(0, 15, 16, 1, seam);
            t.rect(5, 1, 1, 6, seam);
            t.dots(&[(2, 3), (8, 3), (13, 3), (3, 11), (12, 11)], PLANK_NAIL);
            t.dots(&[(10, 5), (11, 5), (6, 13), (7, 13)], plank.darkened(0.08));
        }
        id::PANEL => {
            t.rect(0, 0, 16, 16, METAL_D);
            for x in [1, 5, 9, 13] {
                t.rect(x, 0, 2, 16, METAL);
            }
            t.rect(0, 0, 16, 1, METAL_HI);
            t.rect(0, 15, 16, 1, FRAME);
        }
        id::STEEL_WALL => {
            block(t, FRAME, rng);
            t.rect(0, 8, 16, 1, FRAME.darkened(0.3));
            t.dots(&[(2, 2), (13, 2), (2, 13), (13, 13)], METAL_HI);
        }
        id::TERMINAL => terminal(t, rng),
        id::RELAY_CORE => {
            t.rect(0, 0, 16, 16, FRAME);
            t.rect(1, 1, 14, 14, METAL_D);
            t.rect(4, 4, 8, 8, BIO);
            t.rect(6, 6, 4, 4, Rgba::WHITE);
        }
        id::GLASS => {
            t.rect(0, 0, 16, 16, WATER_HI.alpha(0.3));
            frame(t, FRAME, 1);
            for k in 0..4 {
                t.set(3 + k, 9 - k, Rgba::WHITE.alpha(0.7));
                t.set(4 + k, 12 - k, Rgba::WHITE.alpha(0.45));
            }
        }
        id::LIGHT_CRYSTAL => lantern(t),
        id::COPPER_BLOCK => {
            block(t, COPPER.darkened(0.08), rng);
            for k in 0..5 {
                t.set(4 + k, 9 - k, COPPER.lightened(0.3));
            }
        }
        id::IRON_BLOCK => {
            block(t, IRON_METAL.lerp(METAL, 0.25), rng);
            t.rect(3, 3, 4, 3, IRON_METAL.lerp(METAL_HI, 0.5));
        }
        id::CRYSTAL_BLOCK => {
            block(t, CRYSTAL_D, rng);
            for v in 0..3 {
                t.rect(3 + v * 4, 3 + v, 2, 10 - v, CRYSTAL);
                t.set(3 + v * 4, 3 + v, Rgba::WHITE);
            }
        }
        id::AIRLOCK => {
            block(t, METAL_D.darkened(0.25), rng);
            for x in [0, 8] {
                t.rect(x, 7, 4, 2, HAZARD);
                t.rect(x + 4, 7, 4, 2, FRAME.darkened(0.4));
            }
        }
        id::AIRLOCK_OPEN => {
            frame(t, METAL_D.darkened(0.25), 2);
            t.rect(2, 1, 12, 1, HAZARD);
        }
        id::VENT_GRATE => {
            t.rect(0, 0, 16, 16, Rgba::rgb(0.10, 0.08, 0.10).alpha(0.85));
            for y in [0, 4, 8, 12] {
                t.rect(0, y, 16, 1, METAL);
                t.rect(0, y + 1, 16, 1, METAL_D);
            }
        }
        id::ROOM_PANEL => {
            t.rect(0, 0, 16, 16, METAL);
            t.rect(0, 0, 16, 1, METAL_HI);
            t.rect(0, 15, 16, 1, METAL_D);
            t.rect(0, 0, 1, 16, METAL_HI);
            t.rect(15, 0, 1, 16, METAL_D);
            t.rect(7, 2, 2, 12, METAL_D);
            t.rect(2, 7, 12, 2, METAL_D);
        }
        id::DOOR => {
            block(t, DOOR_WOOD, rng);
            t.rect(6, 2, 4, 12, Rgba::rgb(0.62, 0.46, 0.24));
            t.rect(11, 8, 2, 2, HAZARD);
        }
        id::DOOR_OPEN => {
            t.rect(0, 0, 3, 16, DOOR_WOOD);
            t.rect(13, 0, 3, 16, DOOR_WOOD);
            t.rect(0, 0, 16, 2, DOOR_WOOD);
            t.rect(0, 14, 16, 2, DOOR_WOOD);
            t.rect(11, 7, 2, 2, HAZARD);
        }
        id::LIGHT_DOOR => {
            t.rect(0, 0, 16, 16, FRAME);
            t.rect(1, 1, 14, 14, METAL_D);
            t.rect(2, 2, 12, 12, METAL);
            t.rect(2, 2, 12, 1, METAL_HI);
            t.rect(7, 1, 2, 14, METAL_D);
            t.rect(5, 5, 6, 6, FRAME);
            t.rect(6, 6, 4, 4, SCREEN);
            t.rect(6, 6, 2, 1, BIO.darkened(0.45));
        }
        id::LIGHT_DOOR_OPEN => {
            t.rect(0, 0, 3, 16, FRAME);
            t.rect(13, 0, 3, 16, FRAME);
            t.rect(1, 1, 1, 14, METAL);
            t.rect(14, 1, 1, 14, METAL);
            t.rect(0, 0, 16, 2, FRAME);
            t.rect(0, 14, 16, 2, FRAME);
            t.rect(6, 0, 4, 2, BIO);
        }
        _ => (),
    }
}

const DOOR_WOOD: Rgba = Rgba::rgb(0.42, 0.32, 0.18);

/// Накладка на верх, когда над тайлом пусто: корка лавы, иней, блик или лишайник.
pub(super) fn top(tile: u8) -> Picture {
    use pal::*;
    let mut t = Picture::new();
    let mut rng = brush(tile, 0, 0, 7);
    match tile {
        id::LAVA | id::ICE => {
            let (first, second, share) = if tile == id::LAVA {
                (LAVA_HI, LAVA_HI, 0.6)
            } else {
                (SNOW_HI, SNOW, 0.5)
            };
            for x in 0..SIZE {
                t.set(x, 0, first);
                if chance(&mut rng, share) {
                    t.set(x, 1, second);
                }
            }
        }
        id::MUSH_CAP => {
            t.rect(0, 0, SIZE, 1, CAP_HI.lightened(0.2));
            t.rect(3, 1, 6, 1, CAP_HI.lightened(0.35));
        }
        id::RUBBER => {
            t.rect(0, 0, SIZE, 1, RUBBER_GLOSS);
            t.rect(0, 1, SIZE, 1, RUBBER_HI.lightened(0.12));
            t.rect(3, 1, 5, 1, RUBBER_GLOSS.lightened(0.45));
            t.set(10, 1, RUBBER_GLOSS.lightened(0.45));
        }
        _ => {
            let share = if tile == id::STEEL { 0.38 } else { 0.25 };
            for x in 0..SIZE {
                if chance(&mut rng, share) {
                    t.rect(x, 0, 1, rng.int(1, 3), S_TOP);
                    if chance(&mut rng, 0.5) {
                        t.set(x, 0, S_TOP2);
                    }
                }
            }
        }
    }
    t
}

/// Дощатая стенка домика — фон клетки, а не тайл.
pub fn plank_wall() -> Picture {
    let mut t = Picture::new();
    let [base, dark, hi] = pal::YARD_WALL;
    for x in 0..SIZE {
        let color = match x % 4 {
            0 => hi,
            3 => dark,
            _ => base,
        };
        t.rect(x, 0, 1, SIZE, color);
    }
    let knots = [(1, 3), (5, 11), (9, 6), (13, 13), (2, 14), (10, 1)];
    t.dots(&knots, base.lerp(dark, 0.55));
    t
}

/// Дупло: тёмная кора изнутри, фон арки под стволом.
pub fn hollow() -> Picture {
    let mut t = Picture::new();
    let mut rng = Rng::new(0x4455_5045);
    let base = pal::YARD_BARK[1].darkened(0.28);
    for x in 0..SIZE {
        let shade = f64::from(rng.range(0.0, 0.12));
        t.rect(x, 0, 1, SIZE, base.darkened(shade));
    }
    for x in [4, 11] {
        let from = rng.int(0, 3);
        let to = rng.int(9, SIZE);
        t.rect(x, from, 1, to - from, base.darkened(0.3));
    }
    t
}

fn frame(t: &mut Picture, color: Rgba, width: i32) {
    t.rect(0, 0, SIZE, width, color);
    t.rect(0, SIZE - width, SIZE, width, color);
    t.rect(0, 0, width, SIZE, color);
    t.rect(SIZE - width, 0, width, SIZE, color);
}

/// Блок с фаской: верх и лево светлее, низ и право темнее.
fn block(t: &mut Picture, base: Rgba, rng: &mut Rng) {
    for y in 0..SIZE {
        for x in 0..SIZE {
            let mut color = base.lightened(f64::from(rng.range(-0.04, 0.04)));
            if x == 0 || y == 0 {
                color = color.lightened(0.2);
            }
            if x == LAST || y == LAST {
                color = color.darkened(0.25);
            }
            t.set(x, y, color);
        }
    }
}

fn bedrock(t: &mut Picture, rng: &mut Rng) {
    let blobs: [f32; 16] = core::array::from_fn(|_| rng.randf());
    for y in 0..SIZE {
        for x in 0..SIZE {
            let light = f64::from(blobs[((y >> 2) * 4 + (x >> 2)) as usize]) > 0.68;
            t.set(
                x,
                y,
                if light {
                    pal::BED.lightened(0.07)
                } else {
                    pal::BED
                },
            );
        }
    }
    t.rect(0, 0, SIZE, 1, pal::BED.lightened(0.1));
    for _ in 0..3 {
        let (x, y) = (rng.int(1, 14), rng.int(2, 14));
        t.set(x, y, pal::D_DARK);
    }
}

fn logs(t: &mut Picture, rng: &mut Rng) {
    use pal::{WOOD, WOOD_D, WOOD_HI, WOOD_OUT};
    for y in [0, 8] {
        for x in 0..SIZE {
            for k in 0..8 {
                let color = match k {
                    0 => WOOD_HI,
                    6 => WOOD_D,
                    7 => WOOD_OUT,
                    _ if chance(rng, 0.16) => WOOD_D.lerp(WOOD, 0.4),
                    _ => WOOD,
                };
                t.set(x, y + k, color);
            }
        }
        let x = rng.int(2, 12); // Сучок.
        t.set(x, y + 3, WOOD_OUT);
        t.set(x + 1, y + 3, WOOD_D);
        t.set(x, y + 4, WOOD_D);
        t.set(x + 1, y + 2, WOOD_HI);
    }
}

fn ice(t: &mut Picture, rng: &mut Rng) {
    for y in 0..SIZE {
        for x in 0..SIZE {
            let color = if (x + y) % 9 < 2 {
                pal::ICE_HI
            } else if chance(rng, 0.05) {
                pal::ICE_D
            } else {
                pal::ICE
            };
            t.set(x, y, color);
        }
    }
    let mut x = rng.int(3, 12);
    for y in 4..14 {
        if chance(rng, 0.4) {
            x = wander(x, rng);
        }
        t.set(x, y, pal::ICE_D);
    }
}

/// Снежный блок, горки и полублок. Над склоном горки пусто.
fn snow(t: &mut Picture, tile: u8, rng: &mut Rng) {
    use pal::{SNOW, SNOW_BLUE, SNOW_D, SNOW_HI};
    let surface = |x: i32| match tile {
        id::SNOW_RAMP_R => LAST - x,
        id::SNOW_RAMP_L => x,
        id::SNOW_HALF => SIZE / 2,
        _ => 0,
    };
    let steep = if tile == id::SNOW_RAMP_L { 0 } else { LAST };
    for x in 0..SIZE {
        let top = surface(x);
        for y in top..SIZE {
            let depth = y - top;
            let color = if depth == 0 {
                SNOW_HI
            } else if y == LAST {
                SNOW_BLUE
            } else if (y % 5 == 4 && depth > 2) || x == steep {
                SNOW_D
            } else {
                let r = f64::from(rng.randf());
                if r < 0.06 {
                    SNOW_D
                } else if r > 0.95 {
                    SNOW_HI
                } else {
                    SNOW
                }
            };
            t.set(x, y, color);
        }
    }
    for _ in 0..2 {
        let x = rng.int(2, SIZE - 3);
        let y = surface(x) + 2;
        if y < LAST {
            t.set(x, y, SNOW_BLUE);
        }
    }
}

fn mushroom_cap(t: &mut Picture, rng: &mut Rng) {
    use pal::{CAP, CAP_D, CAP_HI, CAP_SPOT};
    for y in 0..SIZE {
        for x in 0..SIZE {
            let color = if y < 3 {
                CAP_HI
            } else if y >= 13 {
                if x % 2 == 0 {
                    CAP_D
                } else {
                    CAP_D.darkened(0.15)
                }
            } else if chance(rng, 0.06) {
                CAP_D
            } else {
                CAP
            };
            t.set(x, y, color);
        }
    }
    for (x, y) in [(3, 4), (10, 2), (8, 8)] {
        let (x, y) = (x + rng.int(-1, 1), y + rng.int(0, 1));
        t.rect(x, y, 3, 2, CAP_SPOT);
    }
}

fn rubber(t: &mut Picture, rng: &mut Rng) {
    use pal::{RUBBER, RUBBER_D, RUBBER_HI};
    for y in 0..SIZE {
        for x in 0..SIZE {
            let color = if y < 2 || x == 0 {
                RUBBER_HI
            } else if y >= 14 || x == LAST {
                RUBBER_D
            } else if chance(rng, 0.05) {
                RUBBER.lerp(RUBBER_HI, 0.4)
            } else {
                RUBBER
            };
            t.set(x, y, color);
        }
    }
    for row in [4, 9] {
        for x in 1..LAST {
            let zig = ((x + 2) % 6 - 3).abs();
            t.set(x, row + zig, RUBBER_D);
            let under = if zig == 0 { RUBBER } else { RUBBER_HI };
            t.set(x, row + zig + 1, under);
        }
    }
}

fn shingles(t: &mut Picture) {
    let [base, dark, hi] = pal::YARD_ROOF;
    for row in 0..4 {
        let y = row * 4;
        for x in 0..SIZE {
            let k = (x - row % 2 * 4).rem_euclid(8);
            let seam = k == 7;
            let round = seam || k == 0 || k == 6;
            t.set(x, y, if seam { dark } else { hi });
            t.set(x, y + 1, if seam { dark } else { base });
            t.set(x, y + 2, if round { dark } else { base.lerp(dark, 0.18) });
            t.set(x, y + 3, if round { dark.darkened(0.12) } else { dark });
        }
    }
}

fn gel(t: &mut Picture, rng: &mut Rng) {
    let [base, dark, hi, seed] = pal::GEL;
    for y in 0..SIZE {
        for x in 0..SIZE {
            let color = if y >= SIZE - 2 || x == LAST {
                dark
            } else if y == 0 || x == 0 {
                base.lerp(hi, 0.5)
            } else if chance(rng, 0.05) {
                base.lerp(dark, 0.3)
            } else if y < 4 {
                base.lerp(hi, 0.22)
            } else {
                base
            };
            t.set(x, y, color);
        }
    }
    for (x, y) in [(3, 3), (11, 4), (4, 11)] {
        let (x, y) = (x + rng.int(-1, 1), y + rng.int(-1, 1));
        t.rect(x, y, 2, 2, base.lerp(hi, 0.6));
        t.set(x, y, hi);
    }
    // Зёрнышко, из которого прорастёт порода.
    t.rect(7, 7, 3, 3, seed);
    t.set(7, 7, seed.lightened(0.35));
    t.set(10, 8, seed.lerp(base, 0.5));
}

fn obsidian(t: &mut Picture, rng: &mut Rng) {
    use pal::*;
    for y in 0..SIZE {
        for x in 0..SIZE {
            let facet = if x + y < 11 {
                OBS_FACET
            } else if x - y > 6 || y - x > 7 {
                OBS_D
            } else {
                OBS
            };
            t.set(x, y, if chance(rng, 0.04) { OBS_HI } else { facet });
        }
    }
    for (mut x, mut y, step) in [(2, 12, 1), (9, 3, -1)] {
        for k in 0..5 {
            t.set(x, y, OBS_DEEP);
            x += step;
            if k % 2 == 0 {
                y -= step;
            }
        }
    }
    for k in 0..4 {
        t.set(4 + k, 6 - k, OBS_GLINT);
    }
    t.set(7, 3, OBS_SPARK);
    t.set(12, 10, OBS_GLINT);
    t.set(11, 11, OBS_HI);
    rim(t, OBS_HI, OBS_DEEP);
}

fn atom_glass(t: &mut Picture, rng: &mut Rng) {
    use pal::*;
    for y in 0..SIZE {
        for x in 0..SIZE {
            let (fx, fy) = (f64::from(x), f64::from(y));
            let wave = sin(fx * 0.9 + fy * 0.35) + sin(fy * 0.7 - fx * 0.2);
            let flow = if wave > 0.9 {
                ATOM_HI
            } else if wave < -0.9 {
                ATOM_D
            } else {
                ATOM
            };
            t.set(x, y, if chance(rng, 0.03) { ATOM_HI } else { flow });
        }
    }
    for (x, y) in [(4, 4), (11, 6), (6, 11)] {
        t.dots(&[(x, y - 1), (x + 1, y), (x, y + 1), (x - 1, y)], ATOM_D);
        t.set(x, y, ATOM_HI);
    }
    t.dots(&[(3, 3), (10, 5), (12, 12)], ATOM_SPARK);
    rim(t, ATOM_HI, ATOM_DEEP);
}

/// Кромка стекла: верх и лево светлые, низ и право в тени.
fn rim(t: &mut Picture, light: Rgba, shade: Rgba) {
    for i in 0..SIZE {
        t.set(i, 0, light);
        if i < LAST {
            t.set(0, i, light);
        }
        t.set(i, LAST, shade);
        t.set(LAST, i, shade);
    }
}

fn terminal(t: &mut Picture, rng: &mut Rng) {
    use pal::*;
    t.rect(0, 0, 16, 4, TERMINAL_BACK);
    for x in [1, 10] {
        t.rect(x, 2, 5, 2, METAL_HI);
        t.rect(x + 1, 1, 3, 1, METAL_HI);
        t.rect(x + 2, 0, 1, 1, METAL_HI);
        t.rect(x + 2, 1, 1, 3, TERMINAL_EAR);
    }
    t.rect(0, 4, 16, 12, METAL_D);
    t.rect(0, 4, 16, 1, METAL_HI);
    t.rect(2, 6, 12, 5, SCREEN);
    for line in [7, 9] {
        t.rect(3, line, rng.int(4, 9), 1, SCREEN_HI);
    }
    t.rect(3, 13, 3, 2, HAZARD); // Лапка: подушечка и три пальчика.
    t.dots(&[(2, 12), (4, 12), (6, 12)], HAZARD);
    t.rect(9, 13, 2, 2, FRAME);
    t.rect(12, 13, 2, 2, FRAME);
}

fn lantern(t: &mut Picture) {
    for (y, row) in (0..).zip(LANTERN) {
        for (x, ch) in (2..).zip(row.bytes()) {
            let color = match ch {
                b'o' => 0x2E2018,
                b'd' => 0x5A4030,
                b'm' => 0x7A5A40,
                b'l' => 0x9A7656,
                b'g' => 0xB8741E,
                b'y' => 0xFF9A5C,
                b'Y' => 0xFFD86E,
                b'w' => 0xFFFFFF,
                _ => continue,
            };
            t.set(x, y, Rgba::opaque(color));
        }
    }
}

fn custom(t: &mut Picture, style: &Style, rng: &mut Rng) {
    let [base, dark, hi] = style.colors;
    match style.pattern {
        Pattern::Bricks => {
            t.rect(0, 0, 16, 16, base);
            for row in 0..4 {
                let y = row * 4;
                t.rect(0, y + 3, 16, 1, dark);
                for brick in [0, 8] {
                    let x = brick + row % 2 * 4;
                    t.rect((x + 7) % 16, y, 1, 3, dark);
                    for k in 0..6 {
                        t.set((x + k) % 16, y, hi);
                    }
                }
            }
        }
        Pattern::Stone => {
            felt(t, [base, dark, hi], rng, 0.7);
            pebbles(t, dark, hi, rng, 2);
        }
        Pattern::Planks => {
            for y in 0..SIZE {
                for x in 0..SIZE {
                    let color = match y % 4 {
                        0 => hi,
                        3 => dark,
                        _ if chance(rng, 0.12) => base.lerp(dark, 0.5),
                        _ => base,
                    };
                    t.set(x, y, color);
                }
            }
            t.dots(&[(2, 1), (13, 5), (2, 9), (13, 13)], dark);
        }
        Pattern::Crystal => {
            t.rect(0, 0, 16, 16, dark);
            for v in 0..3 {
                let (x, top) = (2 + v * 5, 2 + v * 5 % 4);
                t.rect(x, top, 3, 14 - top, base);
                t.rect(x, top, 1, 14 - top, hi);
                t.set(x + 1, top, Rgba::WHITE);
            }
        }
        Pattern::Metal => {
            t.rect(0, 0, 16, 16, base);
            t.rect(0, 0, 16, 1, hi);
            t.rect(0, 0, 1, 16, hi);
            t.rect(0, LAST, 16, 1, dark);
            t.rect(LAST, 0, 1, 16, dark);
            for (x, y) in [(2, 2), (13, 2), (2, 13), (13, 13)] {
                t.set(x, y, dark);
                t.set(x - 1, y - 1, hi);
            }
        }
        Pattern::Glow => {
            t.rect(0, 0, 16, 16, dark);
            t.rect(3, 3, 10, 10, base);
            t.rect(5, 5, 6, 6, hi);
            t.rect(7, 7, 2, 2, Rgba::WHITE);
        }
        Pattern::Dots => {
            felt(
                t,
                [base, base.lerp(dark, 0.4), base.lerp(hi, 0.3)],
                rng,
                0.5,
            );
            for (x, y) in [(3, 3), (10, 2), (7, 8), (2, 11), (12, 11)] {
                t.rect(x, y, 2, 2, hi);
            }
        }
        Pattern::Stripes => {
            for y in 0..SIZE {
                for x in 0..SIZE {
                    t.set(x, y, if (x + y) / 4 % 2 == 0 { hi } else { base });
                }
            }
            t.rect(0, LAST, 16, 1, dark);
        }
        Pattern::Tiles => {
            t.rect(0, 0, 16, 16, dark);
            for (x, y) in [(0, 0), (8, 0), (0, 8), (8, 8)] {
                t.rect(x, y, 7, 7, base);
                t.rect(x, y, 7, 1, hi);
                t.rect(x, y, 1, 7, hi);
                t.set(x + 2, y + 2, Rgba::WHITE);
            }
        }
        Pattern::Plain => {
            felt(
                t,
                [base, base.lerp(dark, 0.5), base.lerp(hi, 0.5)],
                rng,
                0.4,
            );
            t.rect(0, 0, 16, 1, hi);
            t.rect(0, LAST, 16, 1, dark);
        }
    }
}
