//! Котик на склоне, на санках, лыжах и сноуборде: поза, наклон рисунка и то, что под лапами
//! (`ride_stance`, `ride_xform` и `_draw_ski_gear` из scripts/entities/player.gd).

use crate::{
    body::{cell_of, Space, TILE},
    canvas::{Canvas, Rect},
    cat::Stance,
    catalog::{Catalog, Item, Rgba, Slope},
    hero::{Hero, SIZE},
    math::{round, Vec2},
    tilt::Tilt,
};
use core::f64::consts::TAU;

const FEET: f64 = SIZE.y as f64 * 0.5;
/// «Ножницы» лыжника: лыжи разведены на столько радиан.
const SPLIT: f64 = 0.6;
const SHADOW: Rgba = Rgba::rgb(0., 0., 0.).alpha(0.28);

const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const LEGS: Rgba = Rgba::opaque(0x5E6B78);
const STEEL: Rgba = Rgba::opaque(0x7E8CA4);
const STRIPE: Rgba = Rgba::opaque(0xFFD86E);

/// Где и на чём стоит котик. От этого зависят его поза и наклон.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Stand {
    /// Санки, лыжи или доска под лапами.
    pub gear: Option<Item>,
    /// Куда котик смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub on_ground: bool,
    /// Куда спускается горка под лапами: 1 — вправо, −1 — влево, 0 — под ними ровно.
    pub down: i32,
    /// На сколько опускается снежный скат крыши за точку хода вправо.
    pub roof: f64,
    /// На сколько точек поверхность горки ниже ступней: тело стоит на ней углом коробки.
    pub sink: f64,
    /// Доля трюка в полёте.
    pub trick: Option<f64>,
    /// Съезжает по узкому колодцу, распирая стенки.
    pub braced: bool,
}

impl Stand {
    pub fn of(hero: &Hero, space: &Space) -> Self {
        let on_ground = hero.on_ground;
        Self {
            gear: hero.gear,
            facing: hero.facing,
            on_ground,
            down: if on_ground { hero.downhill(space) } else { 0 },
            roof: hero.snowy_roof().unwrap_or(0.),
            sink: if on_ground { sink(hero, space) } else { 0. },
            trick: hero.trick(),
            braced: hero.is_braced(),
        }
    }
}

/// Насколько глубже ступней лежит снег (`World.slope_sink`), целыми точками.
fn sink(hero: &Hero, space: &Space) -> f64 {
    let foot = hero.position.offset(0., hero.size().y() * 0.5);
    let mut under = [1., 7.].map(|dy| cell_of(foot.offset(0., dy))).into_iter();
    let Some((x, y)) = under.find(|&(x, y)| space.def(x, y).solid) else {
        return 0.;
    };
    let slope = space.def(x, y).slope;
    if !matches!(slope, Slope::Right | Slope::Left) {
        return 0.;
    }
    let snow = f64::from(y + 1) * TILE - slope.height(foot.x() - f64::from(x) * TILE);
    round((snow - foot.y()).clamp(0., 8.)).into()
}

/// Как рисунок котика стоит на склоне или едет по нему.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ride {
    /// Снаряжение под лапами и его цвет.
    gear: Option<(Item, Rgba)>,
    pub stance: Stance,
    /// Поворот и сдвиг всего рисунка.
    pub(crate) tilt: Tilt,
    /// Наклон снаряжения относительно котика.
    slant: Tilt,
    on_ground: bool,
}

impl Ride {
    pub fn new(stand: &Stand, catalog: &Catalog) -> Self {
        // Горка мира — 45°.
        let slope = match stand.down {
            0 => stand.roof,
            down => down.into(),
        };
        let (slope, feet) = (Tilt::along(slope), Vec2::new(0., FEET));
        // Лыжник и пеший стоят прямо, а на санках и доске котик клонится вместе с ними, но
        // вполовину: с большой головой полный наклон читается как падение носом вниз.
        let (upright, leaning) = (
            (Tilt::NONE, slope),
            (slope.half().around(feet), slope.half()),
        );
        let (stance, (tilt, slant)) = match (stand.gear, stand.trick) {
            (Some(Item::SLED), _) => (Stance::Sled, leaning),
            (Some(Item::SNOWBOARD), Some(share)) => {
                // Сальто — вокруг середины тела.
                let flip = Tilt::by(-f64::from(stand.facing) * TAU * share);
                (Stance::Grab, (flip, slope))
            }
            (Some(Item::SNOWBOARD), None) => {
                let stance = match stand.down * stand.facing {
                    0 => Stance::Board,
                    1 => Stance::BoardDown,
                    _ => Stance::BoardUp,
                };
                (stance, leaning)
            }
            (Some(Item::SKIS), Some(_)) => (Stance::Split, upright),
            _ if stand.braced => (Stance::Brace, upright),
            _ => (Stance::Free, upright),
        };
        Self {
            gear: stand.gear.map(|gear| (gear, catalog.item(gear).color)),
            stance,
            tilt: tilt.lowered(stand.sink),
            slant,
            on_ground: stand.on_ground,
        }
    }

    /// Под лапами санки, лыжи или доска.
    pub(crate) fn has_gear(&self) -> bool {
        self.gear.is_some()
    }

    /// Рисунок сдвинут склоном или ездой, и тень наклонена вместе с ним. Иначе она лежит на земле.
    pub fn has_own_shadow(&self) -> bool {
        self.on_ground && self.tilt != Tilt::NONE
    }

    /// Тень ложится под котика, до него.
    pub(crate) fn draw_shadow(&self, canvas: &mut Canvas) {
        if self.has_own_shadow() {
            let feet = FEET as f32;
            canvas.rect(Rect::new(-7., feet, 14., 1.), SHADOW);
            canvas.rect(Rect::new(-5., feet + 1., 10., 1.), SHADOW);
        }
    }

    /// Санки, лыжи или доска поверх лапок. `side` — куда котик смотрит.
    pub(crate) fn draw_gear(&self, canvas: &mut Canvas, side: f64) {
        let Some((gear, color)) = self.gear else {
            return;
        };
        let (dark, light) = (color.darkened(0.35), color.lightened(0.3));
        // Части лежат по ходу от крепления, `up` — на сколько оно выше ступней.
        let mut put = |(ahead, up): (f64, f64), slant: Tilt, parts: &[([f32; 4], Rgba)]| {
            let first = canvas.list.len();
            for &([x, y, w, h], color) in parts {
                let x = if side < 0. { -(x + w) } else { x };
                canvas.rect(Rect::new(x, y, w, h), color);
            }
            slant.at(ahead * side, FEET - up).apply(canvas, first);
        };
        let far_ski = [([-10., -1., 19., 1.], dark), ([9., -2., 1., 1.], dark)];
        let near_ski = [
            ([-9., 0., 20., 1.], color),
            ([11., -1., 1., 1.], color),
            ([12., -2., 1., 1.], light),
            ([-2., -1., 3., 1.], OUTLINE),
        ];
        match gear {
            Item::SLED => {
                let parts = [
                    ([-8., -3., 15., 1.], light),
                    ([-8., -2., 15., 1.], color),
                    ([-8., -1., 15., 1.], dark),
                    ([-6., 0., 1., 2.], LEGS),
                    ([4., 0., 1., 2.], LEGS),
                    ([-9., 2., 18., 1.], STEEL),
                    ([9., 0., 1., 2.], STEEL),
                    ([8., -1., 1., 1.], STEEL),
                ];
                put((0., 0.), self.slant, &parts);
            }
            Item::SNOWBOARD => {
                let parts = [
                    ([-8., 0., 16., 2.], color),
                    ([-9., 0., 1., 1.], color),
                    ([8., 0., 1., 1.], color),
                    ([-8., 0., 16., 1.], light),
                    ([-1., 0., 2., 2.], STRIPE),
                    ([-5., -1., 3., 1.], OUTLINE),
                    ([2., -1., 3., 1.], OUTLINE),
                ];
                put((0., 0.), self.slant, &parts);
            }
            _ if self.stance == Stance::Split => {
                put((-3.5, 0.), Tilt::by(SPLIT * side), &far_ski);
                put((3.5, 2.), Tilt::by(-SPLIT * side), &near_ski);
            }
            _ => {
                put((0., 0.), self.slant, &far_ski);
                put((0., 0.), self.slant, &near_ski);
            }
        }
    }
}
