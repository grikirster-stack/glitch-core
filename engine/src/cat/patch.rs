//! Вышивка на грудке, фартуке и шапке (Atelier.runs, Atelier.draw и Atelier.draw_hat).
use crate::{
    canvas::Rect,
    catalog::Rgba,
    dna::{self, Patch, PALETTE},
    math::{floor, sin},
    state::State,
};

/// Номер нитки для каждого цвета палитры. Нуль означает «нет своей нитки».
const LIGHT: [u8; 16] = [0, 7, 0, 7, 1, 1, 3, 2, 2, 6, 6, 4, 5, 5, 0, 3];
const TINT: [u32; 6] = [0xffffff, 0xfff0b0, 0xffffff, 0xffd2de, 0xd2ffe0, 0xd6e6ff];

/// Всё, что котик вышил в Ателье. В общем мире его рисунки видят и друзья.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Sewn {
    pub chest: Option<Patch>,
    /// Если вышита, носит её вместо шапки края.
    pub hat: Option<dna::HatPatch>,
    /// Рисунок на фартуках его работников и на флагах над копилками.
    pub crew: Option<Patch>,
    /// Нитки света и блестящие, по биту на каждую.
    pub light: u8,
    pub shine: u8,
}

fn is_drawn<const N: usize>(cells: &Option<[u8; N]>) -> bool {
    cells.iter().flatten().any(|&thread| thread != 0)
}

impl Sewn {
    /// Есть ли рисунок на самом котике.
    pub fn is_worn(&self) -> bool {
        is_drawn(&self.chest) || is_drawn(&self.hat)
    }

    /// Вышито ли хоть что-то: и рисунок работников тоже.
    pub fn is_any(&self) -> bool {
        self.is_worn() || is_drawn(&self.crew)
    }

    pub fn embroidery(&self) -> Embroidery<'_> {
        Embroidery {
            chest: self.chest.as_ref(),
            hat: self.hat.as_ref(),
            light: self.light,
            shine: self.shine,
        }
    }

    /// Рисунок работников. Нитки света остаются на самом котике.
    pub fn uniform(&self) -> Option<Stitch<'_>> {
        let cells = self.crew.as_ref()?;
        Some(Stitch {
            cells,
            light: 0,
            shine: self.shine,
        })
    }
}

#[derive(Clone, Copy)]
pub struct Embroidery<'a> {
    pub chest: Option<&'a Patch>,
    pub hat: Option<&'a dna::HatPatch>,
    pub light: u8,
    pub shine: u8,
}

impl<'a> Embroidery<'a> {
    pub(super) fn stitch<const N: usize>(self, cells: &'a [u8; N]) -> Stitch<'a, N> {
        Stitch {
            cells,
            light: self.light,
            shine: self.shine,
        }
    }
}

#[derive(Clone, Copy)]
pub struct Stitch<'a, const N: usize = 56> {
    pub cells: &'a [u8; N],
    pub light: u8,
    pub shine: u8,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Glow {
    None,
    Lit,
    Rainbow,
}

#[derive(Clone, Copy, Debug)]
pub struct Run {
    pub x: u8,
    pub y: u8,
    pub len: u8,
    pub color: u8,
    pub glow: Glow,
    pub shine: u8,
}

fn owns(bits: u8, thread: u8) -> bool {
    thread != 0 && bits & (1 << (thread - 1)) != 0
}

impl<'a, const N: usize> Stitch<'a, N> {
    /// Клетки одного цвета в одном ряду дышат вместе.
    pub fn runs(self) -> impl Iterator<Item = Run> + 'a {
        let mut i = 0;
        core::iter::from_fn(move || {
            while i < self.cells.len() {
                let start = i;
                let color = self.cells[i] & 15;
                i += 1;
                if color == 0 {
                    continue;
                }
                while i < N && i % 8 != 0 && self.cells[i] == color {
                    i += 1;
                }
                let glow = if owns(self.light, 8) {
                    Glow::Rainbow
                } else if owns(self.light, LIGHT[usize::from(color)]) {
                    Glow::Lit
                } else {
                    Glow::None
                };
                let thread = crate::atelier::shop::shine_of_color(color);
                return Some(Run {
                    x: (start % 8) as u8,
                    y: (start / 8) as u8,
                    len: (i - start) as u8,
                    color,
                    glow,
                    shine: if owns(self.shine, thread) { thread } else { 0 },
                });
            }
            None
        })
    }

    /// torso уже повёрнут. Светлые участки клиент кладёт в слой без затемнения.
    pub fn draw(
        self,
        torso: Rect,
        left: bool,
        flash: f64,
        t: f64,
        fill: impl FnMut(Rect, Rgba, bool),
    ) {
        Self::draw_runs(self.runs(), torso, left, flash, t, fill);
    }

    fn draw_runs(
        runs: impl Iterator<Item = Run>,
        torso: Rect,
        left: bool,
        flash: f64,
        t: f64,
        mut fill: impl FnMut(Rect, Rgba, bool),
    ) {
        let hurt = |c: Rgba| {
            if flash > 0. {
                c.lerp(super::HURT, flash * 0.6)
            } else {
                c
            }
        };
        for r in runs {
            let Rect { x, y, .. } = r.rect(torso, left);
            if y + 1. > torso.bottom() - 1. + 0.01 {
                break;
            }
            let lit = r.glow != Glow::None;
            let mut color = PALETTE[usize::from(r.color)];
            if r.glow == Glow::Lit {
                let phase = t * 2.6 + f64::from(r.x) * 0.9 + f64::from(r.y) * 0.6;
                color = color.lightened(0.16 * (0.5 + 0.5 * sin(phase)));
            }
            if r.glow != Glow::Rainbow && r.shine == 0 {
                fill(Rect::new(x, y, f32::from(r.len), 1.), hurt(color), lit);
                continue;
            }
            // Координаты в рисунке определяют блик даже у повёрнутого котика.
            for i in 0..r.len {
                let col = r.x + if left { r.len - 1 - i } else { i };
                let d = f64::from(col + r.y);
                let mut c = color;
                if r.glow == Glow::Rainbow {
                    let hue = cycle(d * 0.07 - t * 0.22);
                    c = c.lerp(dna::hsv(hue, 0.65, 1.), 0.42);
                }
                if r.shine != 0 {
                    c = glint(c, r.shine, col, r.y, t);
                }
                fill(Rect::new(x + f32::from(i), y, 1., 1.), hurt(c), lit);
            }
        }
    }
}

impl Stitch<'_> {
    /// Avatar.apron_rects в клетках холста до поворота. Блик остаётся
    /// на той же клетке, даже если с края полоски остался один стежок.
    pub(super) fn draw_apron(
        self,
        torso: Rect,
        left: bool,
        flash: f64,
        t: f64,
        mut fill: impl FnMut(Rect, Rgba),
    ) {
        let cloth = Self { light: 0, ..self };
        let runs = cloth.runs().filter_map(|run| {
            let first = match run.y {
                0 | 1 => 3,       // нагрудник
                2 => return None, // пояс
                _ => 1,           // полотнище
            };
            let x = run.x.max(first);
            let end = run.x + run.len;
            if x >= end {
                return None;
            }
            Some(Run {
                x,
                len: end - x,
                ..run
            })
        });
        Self::draw_runs(runs, torso, left, flash, t, |rect, color, _| {
            fill(rect, color)
        });
    }
}

impl Run {
    pub(super) fn rect(self, torso: Rect, left: bool) -> Rect {
        let x = if left {
            torso.right() - f32::from(self.x + self.len)
        } else {
            torso.x + f32::from(self.x)
        };
        Rect::new(x, torso.y + 2. + f32::from(self.y), f32::from(self.len), 1.)
    }
}

fn cycle(time: f64) -> f64 {
    time - f64::from(floor(time))
}

fn glint(color: Rgba, kind: u8, x: u8, y: u8, t: f64) -> Rgba {
    let grain = if (x + y) % 2 == 0 {
        color.lightened(0.1)
    } else {
        color.darkened(0.05)
    };
    let band = (t % 2.6) / (2.6 * 0.4) * (8. + 7. + 1.6 * 2.) - 1.6;
    let sweep = (1. - (f64::from(x + y) - band).abs() / 1.6).clamp(0., 1.);
    let phase = cycle(t * 0.4 + (f64::from(x) * 37. + f64::from(y) * 101.) * 0.618034);
    let spark = (1. - phase / 0.08).max(0.);
    let tint = Rgba::opaque(TINT[usize::from(kind)]);
    grain.lerp(tint, (sweep * 0.6).max(spark * 0.9))
}
