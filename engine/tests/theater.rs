//! Театр в конце сказки: когда он приходит, как идёт и что после него меняется. Куклы в кадре и не вылезают из
//! балаганчика — тоже здесь.
use mur_glitch_core::{
    aerial::Site,
    canvas::Canvas,
    catalog::Rgba,
    math::Vec2,
    theater::{Act, Booth},
    worldgen::Cell,
};

const FLAT: Site = Site {
    mast: Cell { x: 0, y: 0 },
    desk: 0,
    kir: 0,
};

/// Картинка для глаз человека: команды по порядку, как их положил бы клиент.
struct Sheet {
    wide: usize,
    tall: usize,
    dots: Vec<Rgba>,
}

impl Sheet {
    fn new(wide: usize, tall: usize, color: Rgba) -> Self {
        Self {
            wide,
            tall,
            dots: vec![color; wide * tall],
        }
    }

    fn lay(&mut self, canvas: &Canvas) {
        for draw in &canvas.list {
            let around = draw.bounds();
            let clip = |from: f32, to: f32, most: usize| {
                let from = (from.floor() - 1.).max(0.) as usize;
                from..((to.ceil() + 1.).max(0.) as usize).min(most)
            };
            for y in clip(around.y, around.bottom(), self.tall) {
                for x in clip(around.x, around.right(), self.wide) {
                    if let Some(ink) = draw.ink(x as f32 + 0.5, y as f32 + 0.5) {
                        let under = &mut self.dots[y * self.wide + x];
                        let mix = |over: f32, under: f32| under + (over - under) * ink.a;
                        *under = Rgba {
                            r: mix(ink.r, under.r),
                            g: mix(ink.g, under.g),
                            b: mix(ink.b, under.b),
                            a: 1.,
                        };
                    }
                }
            }
        }
    }

    fn bytes(&self) -> Vec<u8> {
        let part = |share: f32| (share.clamp(0., 1.) * 255.).round() as u8;
        let dots = self.dots.iter();
        dots.flat_map(|dot| [part(dot.b), part(dot.g), part(dot.r), 255])
            .collect()
    }
}

/// `cargo test --test theater -- --ignored theater_sheet` с MUR_FRAMES: все сцены на одном листе.
#[test]
#[ignore = "пишет картинку на диск для глаз человека"]
fn theater_sheet() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let (wide, tall) = (74, 78);
    for (name, age) in [("early", 0.5), ("late", 1.7)] {
        let mut sheet = Sheet::new(wide * 9, tall * 3, Rgba::opaque(0x8FB8E8));
        for round in 0..3 {
            for column in 0..9 {
                let act = match column {
                    0 => Act::Opens,
                    8 => Act::Picture,
                    line => Act::Line(line - 1),
                };
                let booth = Booth {
                    site: FLAT,
                    round,
                    act,
                    age,
                    time: age,
                    calm: false,
                };
                let mut canvas = Canvas::default();
                canvas.move_to(Vec2::new(
                    (wide * column + 47) as f64,
                    (tall * round + tall - 6) as f64,
                ));
                booth.draw(&mut canvas);
                sheet.lay(&canvas);
            }
        }
        let file = format!("theater-{name}-{}x{}.bgra", sheet.wide, sheet.tall);
        std::fs::write(folder.join(file), sheet.bytes()).unwrap();
    }
}
