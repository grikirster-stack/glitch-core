//! Небо, вода, трава и две неназванные формы за озером (scripts/ui/meeting_sky.gd).
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{
        song::{Shape, Song},
        tone, Art,
    },
    math::{ceil, round, sin, smoothstep, Vec2},
    pixels::Image,
    rng::Rng,
    telescope::star,
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::TAU;

fn fill(img: &mut Image, x: i32, y: i32, width: i32, height: i32, rgb: Rgba) {
    let left = x.max(0);
    let right = (x + width).min(img.width);
    if right <= left {
        return;
    }
    let ink = rgb.bytes();
    for row in y.max(0)..(y + height).min(img.height) {
        let i = (row * img.width + left) as usize;
        img.pixels[i..i + (right - left) as usize].fill(ink);
    }
}

fn sky(dice: &mut Rng) -> Image {
    let mut img = Image::new(512, 200);
    let c = Rgba::opaque;
    for y in 0..200 {
        let h = f64::from(y);
        let mut color = c(0x10102d)
            .lerp(c(0x554889), smoothstep(0., 94., h))
            .lerp(c(0xffb779), smoothstep(73., 147., h));
        if y >= 142 {
            color = c(0xd67e91).lerp(c(0x315890), smoothstep(142., 175., h));
        }
        fill(&mut img, 0, y, 512, 1, color);
    }
    for i in 0..315 {
        img.set(
            dice.int(0, 511),
            dice.int(0, 108),
            c(if i % 4 == 0 { 0xffeed6 } else { 0xada1d7 }),
        );
    }
    for _ in 0..23 {
        let (x, y) = (dice.int(0, 508), dice.int(87, 130));
        let col = c(0xffcca3).lerp(c(0xa475ac), (f64::from(134 - y) / 48.).clamp(0., 1.));
        for p in 0..5 {
            fill(&mut img, x - p * 6, y + p, 12 + dice.int(0, 32), 1, col);
        }
        fill(&mut img, x - 24, y + 7, 45, 1, col);
    }
    for l in 0..3 {
        let color = c(0xb46390).lerp(c(0x423c79), f64::from(l) * 0.47);
        for x in 0..512 {
            let u = f64::from(x);
            let h = sin(u * 0.043 + f64::from(l) * 2.4) * 6.
                + sin(u * 0.104 + f64::from(l)) * 2.
                + (u - 256.).abs() * 0.051;
            let height = (round(h + 14. - 5. * f64::from(l)) + dice.int(0, 1)).max(1);
            fill(&mut img, x, 143 - height, 1, height, color);
        }
    }
    for _ in 0..235 {
        let (x, y) = (dice.int(0, 511), dice.int(143, 191));
        let light = c(if (x - 256).abs() < 38 + y - 142 {
            0xffde97
        } else {
            0x9982bd
        });
        fill(&mut img, x, y, dice.int(2, 15), 1, light);
    }
    img
}
fn grass(dice: &mut Rng) -> Image {
    let mut img = Image::new(512, 96);
    let c = Rgba::opaque;
    for x in 0..512 {
        let top = dice.int(8, 11);
        let deep = round(33. + 3. * sin(f64::from(x) * 0.05)) + dice.int(-1, 2);
        for (y, h, col) in [
            (top, 96 - top, 0x251e42),
            (top, deep - top, 0x245968),
            (top, 5, 0x73c577),
            (top, 2, 0xc7e879),
            (deep, dice.int(1, 8), 0x263b59),
        ] {
            fill(&mut img, x, y, 1, h, c(col));
        }
    }
    for i in 0..720 {
        let (x, y, w) = (dice.int(0, 511), dice.int(12, 31), dice.int(1, 6));
        fill(
            &mut img,
            x,
            y,
            w,
            1,
            c(if i % 3 != 0 { 0x418673 } else { 0x253559 }),
        );
    }
    for i in 0..89 {
        let x = dice.int(1, 510);
        let y = if i % 2 != 0 {
            dice.int(2, 10)
        } else {
            dice.int(27, 35)
        };
        fill(&mut img, x, y, 1, 7, c(0x6fa359));
        fill(&mut img, x - 1, y + 3, 3, 1, c(0xaddc66));
        fill(
            &mut img,
            x - 1,
            y,
            3,
            2,
            c(if i % 3 != 0 { 0xffb090 } else { 0xffe989 }),
        );
        img.set(x, y - 1, c(0xfffbe3));
    }
    img
}
fn outline(img: &Image) -> Image {
    let mut edge = Image::new(img.width, img.height);
    for y in 0..img.height {
        for x in 0..img.width {
            if img.get(x, y).a == 0. || (x + y) % 4 >= 2 {
                continue;
            }
            if [(-1, 0), (1, 0), (0, -1), (0, 1)]
                .into_iter()
                .any(|(dx, dy)| img.get(x + dx, y + dy).a == 0.)
            {
                edge.set(x, y, Rgba::opaque(0xffe3b8));
            }
        }
    }
    edge
}

pub(super) struct Sky {
    clouds: Rc<Image>,
    meadow: Rc<Image>,
    islands: Vec<(Option<u8>, Rc<Image>)>,
}

impl Sky {
    pub fn new(seed: i64, song: &Song, art: &Art) -> Self {
        let mut rng = Rng::new(seed);
        let (clouds, meadow) = (Rc::new(sky(&mut rng)), Rc::new(grass(&mut rng)));
        let known = core::iter::once((Shape::Grove, song.color))
            .chain(song.words.iter().map(|w| (w.shape, w.color)));
        let mut islands: Vec<_> = known
            .map(|(shape, mask)| (Some(mask), art.icon(shape, mask).clone()))
            .collect();
        // Двум последним местам имя дают уже в самом новом мире, а до того видно только контур.
        for shape in Shape::ALL.into_iter().skip(1) {
            if song.words.iter().any(|w| w.shape == shape) {
                continue;
            }
            islands.push(match song.late.iter().find(|w| w.shape == shape) {
                Some(word) => (Some(word.color), art.icon(shape, word.color).clone()),
                None => (None, Rc::new(outline(art.icon(shape, 7)))),
            });
        }
        Self {
            clouds,
            meadow,
            islands,
        }
    }
    pub fn draw(
        &self,
        c: &mut Canvas,
        room: Rect,
        ground: f64,
        z: f64,
        mask: u8,
        t: f64,
        reply: f64,
        calm: bool,
    ) {
        let ink = Rgba::opaque;
        let (width, top) = (f64::from(room.w), f64::from(room.y));
        let mid = f64::from(room.x) + width * 0.5;
        let space = ground - top;
        c.rect(room, ink(0x251e42));
        let put = |c: &mut Canvas, im: &Rc<Image>, to: Rect| {
            c.region(
                im,
                to,
                Rect::new(0., 0., im.width as f32, im.height as f32),
                Rgba::WHITE,
            )
        };
        put(
            c,
            &self.clouds,
            Rect::new(room.x, room.y, room.w, space as f32),
        );
        let grass_w = width.max(512. * z);
        put(
            c,
            &self.meadow,
            Rect::new(
                (mid - grass_w / 2.) as f32,
                (ground - 23. * z) as f32,
                grass_w as f32,
                (96. * z) as f32,
            ),
        );
        let low = room.h < 380.;
        let k = (width / if low { 618. } else { 431. }).min(space / if low { 192. } else { 160. });
        for (i, (color, im)) in self.islands.iter().enumerate() {
            let ix = i.div_ceil(2) as f64 * if i % 2 == 0 { 1. } else { -1. };
            let dx = if i == 0 {
                0.
            } else if low {
                ix * 61. + ix.signum() * 44.
            } else {
                ix * 45. + ix.signum() * 17.
            };
            let height = match (low, i == 0) {
                (true, true) => 0.41,
                (false, true) => 0.32,
                (true, false) => 0.46 - 0.061 * sin(i as f64 * 1.65),
                (false, false) => 0.41 - 0.11 * sin(i as f64 * 1.65),
            };
            let at = Vec2::new(
                mid + dx * k,
                top + space * height + sin(t * 1.7 + i as f64) * 1.6 * k,
            )
            .rounded();
            if *color == Some(mask) || color.is_none() && reply > 0. {
                let hue = if color.is_none() {
                    ink(0xffdb96)
                } else {
                    tone(mask).lightened(0.35)
                };
                if color.is_none() {
                    star(c, at, hue, k * if calm { 6. } else { 7. + 7. * reply }, 1.);
                }
                for j in 0..6 {
                    c.disk(at, k * f64::from(37 - 4 * j), hue.alpha(0.055));
                    let p = at
                        + Vec2::new(0., -1.).rotated(TAU * f64::from(j) / 6. + t * 0.16)
                            * k
                            * if i == 0 { 36. } else { 23. };
                    star(c, p, ink(0xffec9b), k * 1.65, 1.);
                }
            }
            if i != 0 {
                let base = at.offset(0., 14. * k);
                for j in 0..5 {
                    let half = f64::from(17 - 3 * j) * k;
                    c.rect(
                        Rect::new(
                            base.x - half as f32,
                            base.y + (f64::from(j) * 2. * k) as f32,
                            (2. * half) as f32,
                            ceil(2. * k) as f32,
                        ),
                        ink(if j == 0 { 0xffc381 } else { 0x544073 }),
                    );
                }
            }
            let (w, h) = (f64::from(im.width) * k, f64::from(im.height) * k);
            let p = at.offset(-0.5 * w, -0.5 * h).rounded();
            put(c, im, Rect::new(p.x, p.y, w as f32, h as f32));
        }
        for i in 0..29 {
            let u = (0.348 * f64::from(i) + t * 0.004) % 1.;
            let p = Vec2::new(
                f64::from(room.x) + width * u,
                ground - z * (13. + f64::from(i * 23 % 55) + 2. * sin(t + f64::from(i))),
            );
            c.disk(
                p,
                0.74 * z,
                ink(0xffe895).alpha(0.62 + 0.29 * sin(t * 2. + f64::from(i))),
            );
        }
    }
}
