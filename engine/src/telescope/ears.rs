//! Ушки Мурры в линзе. Она спит, но всё слышит: во сне поводит то одним ушком, то другим, а почесали её — мурлычет.
//! В Godot ушки стояли неподвижно, и этот рисунок свой.

use super::{Globe, Lens, View};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    globe::{dot, ear_at},
    math::{floor, Vec2},
};

/// Сама она поводит ушком раз в столько секунд.
const DREAMS: f64 = 7.0;
/// Когда ушко отведено: во сне — два коротких рывка, а под пальцем — сперва надолго.
const DREAMING: [(f64, f64); 2] = [(0.0, 0.1), (0.2, 0.3)];
const PETTED: [(f64, f64); 3] = [(0.0, 0.4), (0.55, 0.65), (0.75, 0.85)];
/// Сердечки: сколько их, через сколько секунд взлетает следующее, сколько летит и на сколько точек вверх. Взлетают они
/// не над ушком, где кольцо линзы, а ближе к макушке: от ушка на столько точек.
const HEARTS: usize = 3;
const EVERY: f64 = 0.28;
const RISES: f64 = 1.2;
const HIGH: f64 = 20.0;
const ASIDE: [f64; HEARTS] = [14.0, 32.0, 22.0];
/// Сердечко из точек планеты: `#` — розовое, `*` — блик, `o` — тёмный край.
const HEART: &str = ".oo.oo. o##o##o o#*###o o#####o .o###o. ..o#o.. ...o...";
const PINK: Rgba = Rgba::opaque(0xFF7A9C);
const GLINT: Rgba = Rgba::opaque(0xFFE1E8);
const EDGE: Rgba = Rgba::opaque(0x7A2A48);
/// Почёсанное ушко помнят столько секунд.
pub const PURRS: f64 = EVERY * (HEARTS - 1) as f64 + RISES;
/// До ушка палец достаёт с такого расстояния, в радиусах планеты.
const REACH: f64 = 0.27;

/// Ушко дрогнуло.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Flick {
    /// Левое — ноль, правое — один.
    pub ear: usize,
    /// Сколько секунд назад.
    pub age: f64,
    /// Его почесали.
    pub is_petted: bool,
}

impl Flick {
    /// Чем она шевелит во сне, если смотрят на неё уже столько секунд.
    pub fn dreaming(time: f64) -> Option<Self> {
        let turn = floor(time / DREAMS);
        (turn > 0).then(|| Self {
            ear: turn as usize % 2,
            age: time - DREAMS * f64::from(turn),
            is_petted: false,
        })
    }

    /// Какое ушко сейчас отведено.
    pub(super) fn bent(self) -> Option<usize> {
        let spans: &[(f64, f64)] = if self.is_petted { &PETTED } else { &DREAMING };
        let is_bent = |&(from, to): &(f64, f64)| (from..to).contains(&self.age);
        spans.iter().any(is_bent).then_some(self.ear)
    }
}

/// Середина ушка в кадре: на вдохе оно поднимается вместе с боком.
fn place(globe: Globe, ear: usize) -> Vec2 {
    let at = globe.center + ear_at(ear) * globe.radius;
    at.rounded().offset(0.0, -globe.breath)
}

/// Ближнее к пальцу ушко и далеко ли до него: ближе единицы — палец попал. `None` — ушек ещё не видно.
pub(super) fn nearest(lens: Lens, view: &View, at: Vec2) -> Option<(usize, f64)> {
    if !view.news.is_cat || view.star.is_some() {
        return None;
    }
    let globe = Globe::new(lens, view.time, view.news);
    let away = |ear: usize| place(globe, ear).distance_to(at) / (REACH * globe.radius);
    let ears = (0..2).map(|ear| (ear, away(ear)));
    ears.min_by(|(_, a), (_, b)| a.total_cmp(b))
}

/// Рядом с почёсанным ушком взлетают сердечки.
pub(super) fn hearts(canvas: &mut Canvas, globe: Globe, view: &View) {
    let Some(flick) = view.flick.filter(|flick| flick.is_petted) else {
        return;
    };
    let inwards = if flick.ear == 0 { 1.0 } else { -1.0 };
    let ear = place(globe, flick.ear);
    for (i, aside) in ASIDE.into_iter().enumerate() {
        let share = (flick.age - EVERY * i as f64) / RISES;
        if (0.0..1.0).contains(&share) {
            let at = ear.offset(inwards * aside, 6.0 - HIGH * share);
            canvas.faded(1.0 - share * share * share, |canvas| {
                heart(canvas, at, dot(globe.radius).into());
            });
        }
    }
}

/// Сердечко с серединой в этой точке, его точка — `dot` точек экрана.
fn heart(canvas: &mut Canvas, middle: Vec2, dot: f64) {
    let corner = middle.offset(-3.5 * dot, -3.5 * dot).rounded();
    for (y, row) in (0..).zip(HEART.split(' ')) {
        for (x, ink) in (0..).zip(row.bytes()) {
            let color = match ink {
                b'#' => PINK,
                b'*' => GLINT,
                b'o' => EDGE,
                _ => continue,
            };
            let at = corner.offset(f64::from(x) * dot, f64::from(y) * dot);
            canvas.rect(Rect::new(at.x, at.y, dot as f32, dot as f32), color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Во сне ушки шевелятся по очереди, дважды подряд и ненадолго.
    #[test]
    fn she_moves_her_ears_in_turn() {
        assert_eq!(Flick::dreaming(DREAMS - 0.1), None, "только что заснула");
        let bent = |time: f64| Flick::dreaming(time).and_then(Flick::bent);
        let first = [0.05, 0.15, 0.25, 0.35].map(|age| bent(DREAMS + age));
        assert_eq!(first, [Some(1), None, Some(1), None]);
        assert_eq!(bent(2.0 * DREAMS + 0.05), Some(0));
        assert_eq!(bent(2.5 * DREAMS), None);
    }

    /// Под пальцем ушко отводится надолго и ещё дважды вздрагивает, пока летят сердечки.
    #[test]
    fn a_petted_ear_stays_bent_under_the_finger() {
        let bent = |age: f64| {
            let flick = Flick {
                ear: 0,
                age,
                is_petted: true,
            };
            flick.bent()
        };
        assert_eq!(
            [0.0, 0.3, 0.5, 0.6, 0.7, 0.8].map(bent),
            [Some(0), Some(0), None, Some(0), None, Some(0)]
        );
        assert!((0.9..PURRS).contains(&1.5) && bent(1.5).is_none());
    }
}
