//! Ночная птица каждого края (ADR-025): имя, где водится и рисунок (`Bird.paint` из
//! scripts/entities/bird.gd, `BiomeStyle.BIRDS` и `BirdAlbum`). Им же рисуют котика-птичку, вдвое
//! крупнее и в его окрасе.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, sin, Vec2},
    terrain::Biome,
};

/// Как зовут птицу этого края.
pub fn name(land: Biome) -> &'static str {
    match land {
        Biome::Meadow => "ночная птица",
        Biome::Snow => "снежная сова",
        Biome::Mushroom => "грибной мотылёк",
        Biome::City => "голубь",
        Biome::Mountains => "горный орёл",
        Biome::Hell => "огнептица",
        Biome::Forest => "филин",
        Biome::Bones => "гриф",
    }
}

/// Где её искать.
pub fn home(land: Biome) -> &'static str {
    match land {
        Biome::Meadow => "на лугах Мурграда",
        Biome::Snow => "в Снегу",
        Biome::Mushroom => "в Грибном лесу",
        Biome::City => "в Городе котиков",
        Biome::Mountains => "в Горах",
        Biome::Hell => "в Адском краю",
        Biome::Forest => "в Ёлочном лесу",
        Biome::Bones => "в Костяном краю",
    }
}

/// Что у птицы на голове.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Crest {
    None,
    /// Ушки-пёрышки, как у совы.
    Tufts,
    /// Хохолок-пламя огнептицы.
    Flame,
}

/// Цвета и приметы птицы.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Plumage {
    pub body: Rgba,
    pub edge: Rgba,
    /// Кончики крыльев.
    pub tip: Rgba,
    pub eye: Rgba,
    pub beak: Rgba,
    pub crest: Crest,
}

/// Как птица летит в этом кадре.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pose {
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Фаза взмаха крыльев.
    pub flap: f64,
    /// Крылья прижаты: нырок.
    pub dives: bool,
    /// Её только что ударили.
    pub hurt: bool,
}

impl Plumage {
    pub fn of(land: Biome) -> Self {
        let [body, edge, tip, eye, beak] = match land {
            Biome::Meadow => {
                return Self {
                    body: Rgba::rgb(0.86, 0.84, 0.96),
                    edge: Rgba::rgb(0.20, 0.16, 0.30),
                    tip: Rgba::rgb(0.55, 0.95, 0.92),
                    eye: Rgba::rgb(1.0, 0.85, 0.40),
                    beak: Rgba::rgb(1.0, 0.7, 0.3),
                    crest: Crest::None,
                };
            }
            Biome::Snow => [0xFFFFFF, 0x4A5A70, 0x9AB8D8, 0xFFC83A, 0x3A3238],
            Biome::Mushroom => [0xB48CFF, 0x3A2458, 0x7FE6D2, 0xB5FF6A, 0xE07AA8],
            Biome::City => [0x8A94A8, 0x2E3440, 0x5CC8B0, 0xFF8A5C, 0xE8C8B0],
            Biome::Mountains => [0x6A5040, 0x241A14, 0xF4EEE6, 0xFFE27A, 0xE0C040],
            Biome::Hell => [0xFF7A2A, 0x5A1A10, 0xFFE27A, 0xFFFFFF, 0xFFE27A],
            Biome::Forest => [0x8A6A4A, 0x2A1E16, 0xD8B888, 0xFF9A2A, 0x3A2E28],
            Biome::Bones => [0x9A7A5A, 0x2E2218, 0xE8D2B0, 0xF2B84A, 0xE8C8A0],
        }
        .map(Rgba::opaque);
        let crest = match land {
            Biome::Snow | Biome::Forest => Crest::Tufts,
            Biome::Hell => Crest::Flame,
            _ => Crest::None,
        };
        Self {
            body,
            edge,
            tip,
            eye,
            beak,
            crest,
        }
    }

    /// Одним цветом: в альбоме так стоят птицы, которых котик ещё не встретил.
    pub fn shade(land: Biome, color: Rgba) -> Self {
        Self {
            body: color,
            edge: color,
            tip: color,
            eye: color,
            beak: color,
            crest: Self::of(land).crest,
        }
    }

    /// Птица края в окрасе котика и с кошачьими ушками: себя узнаёт хозяин.
    pub fn of_cat(land: Biome, coat: Rgba) -> Self {
        let bird = Self::of(land);
        Self {
            body: coat,
            crest: match bird.crest {
                Crest::Flame => Crest::Flame,
                _ => Crest::Tufts,
            },
            ..bird
        }
    }

    /// Рисует птицу вокруг точки `at`. `zoom` — во сколько раз крупнее, целое число: пиксели остаются
    /// пикселями.
    pub fn draw(&self, canvas: &mut Canvas, at: Vec2, pose: &Pose, zoom: f64) {
        const HURT: Rgba = Rgba::rgb(1.0, 0.55, 0.55);
        let flip = if pose.facing < 0 { -1.0 } else { 1.0 };
        let point = |x: f64, y: f64| at + Vec2::new(x * flip * zoom, y * zoom);
        let area = |x: f32, y: f32, w: f32, h: f32| {
            let zoom = zoom as f32;
            let left = if flip < 0.0 { -x - w } else { x };
            Rect::new(left * zoom, y * zoom, w * zoom, h * zoom).moved(at)
        };
        let body = if pose.hurt { HURT } else { self.body };
        let beat = if pose.dives {
            3.0
        } else {
            f64::from(round(sin(pose.flap) * 4.0))
        };
        // Крылья — «галочка», машут вверх и вниз.
        let wings = [(-1.0, -7.0), (1.0, 5.0)];
        for (width, color) in [(3.0, self.edge), (1.0, body)] {
            for (root, tip) in wings {
                let (from, to) = (point(root, 0.0), point(tip, -1.0 - beat));
                canvas.stroke(from, to, width * zoom, color);
            }
        }
        for (_, tip) in wings {
            let feather = area(tip as f32 - 1.0, -2.0 - beat as f32, 2.0, 2.0);
            canvas.rect(feather, self.tip);
        }
        let mut dots = |x, y, w, h, color| canvas.rect(area(x, y, w, h), color);
        dots(-4.0, -2.0, 9.0, 5.0, self.edge);
        dots(-3.0, -1.0, 7.0, 3.0, body);
        dots(4.0, -1.0, 2.0, 2.0, body);
        dots(5.0, -1.0, 1.0, 1.0, self.eye);
        dots(6.0, 0.0, 1.0, 1.0, self.beak);
        match self.crest {
            Crest::None => {}
            Crest::Tufts => {
                dots(4.0, -3.0, 1.0, 2.0, self.edge);
                dots(3.0, -2.0, 1.0, 1.0, body);
            }
            Crest::Flame => {
                dots(4.0, -3.0, 1.0, 2.0, self.tip);
                dots(3.0, -4.0, 1.0, 2.0, body);
            }
        }
    }
}
