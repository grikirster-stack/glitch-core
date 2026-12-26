//! Скелет мурозавра в пещере под уступами Костяного края и рёбра, которые торчат из земли
//! над ней (scripts/entities/murosaur.gd). Кости рисуют силуэтом, потом раскрашивают: верх
//! и лево светлее, низ и право в тени, вокруг контур.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{sin, Vec2},
    pixels::{Grid, Image, Sheet},
};
use alloc::rc::Rc;
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

pub struct Skeleton {
    body: Rc<Image>,
    ribs: Rc<Image>,
}

impl Default for Skeleton {
    fn default() -> Self {
        Self::new()
    }
}

impl Skeleton {
    /// Рамки рисунков. Скелет стоит на полу пещеры, рёбра уходят в землю на 8 точек.
    pub(super) const BODY: Rect = Rect::new(-162., -128., 300., 130.);
    pub(super) const RIBS: Rect = Rect::new(-80., -104., 160., 112.);

    pub fn new() -> Self {
        let [mut near, mut far, mut holes] = [Self::BODY; 3].map(Sheet::new);
        body(&mut near, &mut far, &mut holes);
        let mut ribs = Sheet::new(Self::RIBS);
        for (x, tall, lean) in [
            (-60., 76., 1.),
            (-32., 94., 1.),
            (32., 94., -1.),
            (60., 76., -1.),
        ] {
            rib(&mut ribs, x, tall, lean);
        }
        let none = Sheet::new(Self::RIBS);
        Self {
            body: Rc::new(painted(&near.image, &far.image, &holes.image)),
            ribs: Rc::new(painted(&ribs.image, &none.image, &none.image)),
        }
    }

    /// Начало координат — середина пола пещеры.
    pub fn draw_body(&self, canvas: &mut Canvas) {
        canvas.picture(
            &self.body,
            Vec2 {
                x: Self::BODY.x,
                y: Self::BODY.y,
            },
            Rgba::WHITE,
        );
    }

    /// Начало координат — земля под серединой рёбер.
    pub fn draw_ribs(&self, canvas: &mut Canvas) {
        canvas.picture(
            &self.ribs,
            Vec2 {
                x: Self::RIBS.x,
                y: Self::RIBS.y,
            },
            Rgba::WHITE,
        );
    }
}

const BONE: Rgba = Rgba::WHITE;

fn points<const N: usize>(places: [(f64, f64); N]) -> [Vec2; N] {
    places.map(|(x, y)| Vec2::new(x, y))
}

fn strokes(sheet: &mut Sheet, line: &[Vec2], width: i32) {
    for pair in line.windows(2) {
        sheet.line(pair[0], pair[1], BONE, width);
    }
}

fn rib(sheet: &mut Sheet, x: f64, tall: f64, lean: f64) {
    let line = points([
        (x, 6.),
        (x + lean * 3., -tall * 0.35),
        (x + lean * 10., -tall * 0.68),
        (x + lean * 22., -tall),
    ]);
    strokes(sheet, &line, 7);
    sheet.circle(line[3], 4.5, BONE);
}

/// Хребет чуть выгнут вверх посередине.
fn spine(x: f64) -> f64 {
    -74. - 5. * sin(PI * (x + 78.) / 150.)
}

/// Лапа: плечо, локоть, запястье и ступня с тремя пальцами. У задней ещё плюсна.
fn leg(sheet: &mut Sheet, joints: [(f64, f64); 3], paw: f64, is_back: bool) {
    let [hip, knee, ankle] = points(joints);
    sheet.line(hip, knee, BONE, 6);
    sheet.circle(knee, 4., BONE);
    sheet.line(knee, ankle, BONE, 5);
    if is_back {
        sheet.line(ankle, Vec2::new(ankle.x() - 2., -6.), BONE, 4);
    }
    sheet.bar(paw, -6., 18., 3., BONE);
    for toe in [2., 9., 16.] {
        sheet.circle(Vec2::new(paw + toe, -2.5), 3., BONE);
    }
}

fn body(near: &mut Sheet, far: &mut Sheet, holes: &mut Sheet) {
    leg(far, [(-62., -58.), (-68., -34.), (-62., -7.)], -74., false);
    leg(far, [(76., -62.), (62., -36.), (82., -14.)], 72., true);
    // Хвост загибается вверх, позвонки к кончику мельче.
    let tail = points([
        (76., -74.),
        (91., -77.),
        (104., -83.),
        (114., -92.),
        (120., -103.),
        (121., -113.),
        (117., -120.),
    ]);
    strokes(near, &tail, 4);
    for (i, &joint) in (0..).zip(&tail) {
        near.circle(joint, 5. - 0.4 * f64::from(i), BONE);
    }
    for k in 0..=15 {
        let x = -78. + 10. * f64::from(k);
        let y = spine(x);
        near.bar(x - 4.5, y - 4., 9., 8., BONE);
        near.line(Vec2::new(x, y - 4.), Vec2::new(x + 1., y - 7.), BONE, 3);
    }
    let back = [-78., 72.].map(|x| Vec2::new(x, spine(x)));
    near.line(back[0], back[1], BONE, 4);
    for joint in points([(-106., -84.), (-97., -81.), (-88., -78.)]) {
        near.circle(joint, 5., BONE);
    }
    // Лопатка и таз.
    near.polygon(
        &points([(-84., -76.), (-66., -79.), (-70., -54.), (-79., -54.)]),
        BONE,
    );
    let hips = [
        (48., -80.),
        (76., -77.),
        (78., -60.),
        (64., -54.),
        (54., -61.),
    ];
    near.polygon(&points(hips), BONE);
    // Рёбра дугой вниз, к хвосту короче.
    for k in 0..6 {
        let k = f64::from(k);
        let x = -70. + 13. * k;
        let (y, deep) = (spine(x) + 3., 42. - 4. * k);
        let line = [
            (x, y),
            (x + 6., y + deep * 0.4),
            (x + 8., y + deep * 0.75),
            (x + 5. + k, y + deep),
        ];
        strokes(near, &points(line), 3);
    }
    leg(near, [(-74., -58.), (-80., -34.), (-74., -7.)], -86., false);
    leg(near, [(64., -62.), (50., -36.), (70., -14.)], 60., true);
    // Череп: круглая коробка, короткая морда, гребни-ушки, челюсть и клыки.
    near.circle(Vec2::new(-126., -92.), 16., BONE);
    let muzzle = [
        (-138., -101.),
        (-154., -95.),
        (-157., -87.),
        (-150., -82.),
        (-130., -84.),
    ];
    near.polygon(&points(muzzle), BONE);
    near.polygon(
        &points([(-137., -104.), (-142., -121.), (-127., -108.)]),
        BONE,
    );
    near.polygon(
        &points([(-121., -107.), (-112., -121.), (-110., -100.)]),
        BONE,
    );
    near.polygon(
        &points([(-152., -79.), (-133., -72.), (-118., -78.), (-130., -80.)]),
        BONE,
    );
    near.polygon(&points([(-149., -83.), (-147., -75.), (-145., -83.)]), BONE);
    near.polygon(&points([(-141., -84.), (-139., -76.), (-137., -84.)]), BONE);
    // Глазница и нос.
    holes.circle(Vec2::new(-132., -95.), 6., BONE);
    holes.bar(-154., -92., 3., 3., BONE);
}

/// Силуэты в картинку: ближние кости со светом и тенью, дальние темнее, дыры тёмные.
fn painted(near: &Image, far: &Image, holes: &Image) -> Image {
    let mut image = Image::new(near.width, near.height);
    let is_on = |silhouette: &Image, x: i32, y: i32| silhouette.get(x, y).a > 0.;
    for y in 0..near.height {
        for x in 0..near.width {
            let beside = [(-1, 0), (1, 0), (0, -1), (0, 1)].map(|(dx, dy)| (x + dx, y + dy));
            let [left, right, above, below] = beside.map(|(x, y)| is_on(near, x, y));
            let touches_far = || beside.iter().any(|&(x, y)| is_on(far, x, y));
            let color = if is_on(near, x, y) {
                if is_on(holes, x, y) {
                    0x2A1C14
                } else if !below || !right {
                    0xC8B48E
                } else if !above || !left {
                    0xFAF4E4
                } else {
                    0xEDE2C8
                }
            } else if is_on(far, x, y) {
                if is_on(far, x, y + 1) {
                    0xA8946E
                } else {
                    0x8A7656
                }
            } else if left || right || above || below || touches_far() {
                0x4A3424
            } else {
                continue;
            };
            image.set(x, y, c(color));
        }
    }
    image
}
