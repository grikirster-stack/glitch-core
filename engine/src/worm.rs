//! Дикий червь: какой он в каждом краю (`BiomeStyle.WORMS`) и как его рисуют (`GiantWorm._draw`). Живёт
//! и кусается он в [`crate::world::Wild`].

use crate::{
    canvas::{Canvas, Rect},
    catalog::{balance::WORM_SEGMENTS, Item, Rgba, Tile},
    math::{round, sin, Vec2},
    ninja,
    pixels::Grid,
    terrain::Biome,
};
use alloc::vec::Vec;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const OUT: Rgba = c(0x2A1E24);
const MOUTH: Rgba = c(0x3A1E2E);
const TOOTH: Rgba = c(0xFFF6E8);
/// Радиус головы и хвоста.
const THICK: f64 = 7.0;
const THIN: f64 = 4.0;
/// Колечки лежат на следу головы не ближе стольких пикселей друг от друга.
const GAP: f64 = 8.0;

/// Чем украшены колечки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Deco {
    None,
    Icicles,
    Caps,
    /// Мох и корешки.
    Moss,
    Plates,
    /// Между колечками тлеют трещинки.
    Embers,
    Bolts,
}

/// Червь края.
#[derive(Clone, Copy, Debug)]
pub struct Breed {
    pub name: &'static str,
    /// Любимое лакомство: за него сразу два сердечка.
    pub treat: Item,
    /// Тело, тёмное колечко, брюшко и светящиеся пятнышки.
    pub skin: [Rgba; 4],
    deco: Deco,
    /// Что он грызёт, кроме мягкой породы.
    pub digs: &'static [Tile],
    /// Плавает в лаве, и света её не боится.
    pub swims: bool,
    /// По чему котик замечает, что он рядом.
    pub tip: &'static str,
}

impl Breed {
    pub fn of(biome: Biome) -> Self {
        let breed = |name, treat, skin: [u32; 4], deco, tip| Self {
            name,
            treat,
            skin: skin.map(c),
            deco,
            digs: match biome {
                Biome::Snow => &[Tile::ICE],
                Biome::Mountains => &[Tile::STONE, Tile::SANDSTONE],
                Biome::Bones => &[Tile::SANDSTONE],
                _ => &[],
            },
            swims: biome == Biome::Hell,
            tip,
        };
        match biome {
            Biome::Meadow => breed(
                "Большой червь",
                Item::APPLE,
                [0xC9779E, 0x8E4A72, 0xE8A7C2, 0x7FE6D2],
                Deco::None,
                "Земля дрожит… рядом Большой червь! Он слепой и идёт на шум — копай тише, свети \
                 фонарём; каменную стену он не прогрызёт. После трёх ударов огрызается — отскочи!",
            ),
            Biome::Snow => breed(
                "Ледяной червь",
                Item::CHERRY,
                [0xBFDDF2, 0x7EA6CC, 0xF2FAFF, 0x8CF0FF],
                Deco::Icicles,
                "Лёд трещит… рядом Ледяной червь! Грызёт лёд и снег, идёт на шум; камень и свет \
                 фонаря его останавливают.",
            ),
            Biome::Mushroom => breed(
                "Грибной червь",
                Item::MUSHROOM,
                [0x9A72D0, 0x6A4AA8, 0xCDB6E6, 0xB5FF6A],
                Deco::Caps,
                "Грибница шевелится… рядом Грибной червь! Слепой, идёт на шум, боится света; камень \
                 не прогрызёт.",
            ),
            Biome::City => breed(
                "Трубный червь",
                Item::PIE,
                [0xA08C78, 0x6A5A4C, 0xCDBFA8, 0xFFE27A],
                Deco::Bolts,
                "Трубы гудят… рядом Трубный червь! Слепой, идёт на шум, боится света; камень не \
                 прогрызёт.",
            ),
            Biome::Mountains => breed(
                "Каменный червь",
                Item::COCONUT,
                [0x8E929C, 0x5C6068, 0xB8BCC4, 0x7FE6D2],
                Deco::Plates,
                "Скалы гудят… рядом Каменный червь! Грызёт даже камень — спасают стальная стена, \
                 руда и свет фонаря.",
            ),
            Biome::Hell => breed(
                "Огненный червь",
                Item::COAL,
                [0xC4482E, 0x7A2418, 0xFF9A5C, 0xFFE27A],
                Deco::Embers,
                "Лава булькает… рядом Огненный червь! Плавает в лаве, идёт на шум, боится света; \
                 камень не прогрызёт.",
            ),
            Biome::Forest => breed(
                "Корневой червь",
                Item::MUSHROOM,
                [0x9A7650, 0x6A4E34, 0xC8A880, 0x86B65A],
                Deco::Moss,
                "Корни шевелятся… рядом Корневой червь! Слепой, идёт на шум, боится света; камень \
                 не прогрызёт.",
            ),
            Biome::Bones => breed(
                "Костяной червь",
                Item::BONE,
                [0xE2D2AE, 0xA8906A, 0xF4EAD2, 0xF2B84A],
                Deco::Plates,
                "Кости стучат… рядом Костяной червь! Грызёт песчаник, идёт на шум; свет фонаря его \
                 отпугивает.",
            ),
        }
    }
}

/// Радиус колечка под этим номером, голова — нулевое. `shrink` — насколько червь сжался, уползая:
/// единица — почти исчез.
pub fn radius(ring: usize, shrink: f64) -> f64 {
    let far = ring as f64 / f64::from(WORM_SEGMENTS);
    round((THICK + (THIN - THICK) * far) * (1.0 - shrink * 0.8)).into()
}

/// Середины колечек, голова первая (`GiantWorm.segments`). Новые точки следа — в конце.
pub fn rings(head: Vec2, trail: &[Vec2]) -> Vec<Vec2> {
    let mut rings = Vec::with_capacity(WORM_SEGMENTS as usize);
    rings.push(head);
    let (mut gone, mut last) = (0.0, head);
    for &dot in trail.iter().rev() {
        if rings.len() >= WORM_SEGMENTS as usize {
            break;
        }
        gone += dot.distance_to(last);
        last = dot;
        if gone >= GAP {
            gone = 0.0;
            rings.push(dot);
        }
    }
    rings
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Mouth {
    Shut,
    /// Замахнулся: видны зубы.
    Bites,
    Chews,
}

/// Что видно у червя в этом кадре.
#[derive(Clone, Debug)]
pub struct Figure {
    /// Середины колечек от головы, точки мира.
    pub rings: Vec<Vec2>,
    /// Куда смотрит голова.
    pub dir: Vec2,
    pub clock: f64,
    pub mouth: Mouth,
    /// Светлый после удара.
    pub hurt: bool,
    pub shrink: f64,
    /// Сколько у котика сердечек.
    pub hearts: u8,
}

impl Figure {
    /// Середина колечка вокруг головы. Тело слегка волнуется.
    fn ring(&self, k: usize) -> Vec2 {
        let sway = round(sin(self.clock * 5.0 + k as f64));
        let place = self.rings[k] - self.rings[0];
        place.offset(0.0, sway.into()).rounded()
    }

    fn face(&self) -> Vec2 {
        if self.dir == Vec2::default() {
            Vec2::new(-1.0, 0.0)
        } else {
            self.dir
        }
    }

    /// Поперёк головы и насколько усики сейчас разведены.
    fn whiskers(&self) -> (Vec2, f64) {
        let Vec2 { x, y } = self.face();
        (Vec2 { x: -y, y: x }, 3.0 + sin(self.clock * 6.0))
    }
}

/// Рисует червя вокруг головы. Пятнышки поверх кладёт [`spots`].
pub fn draw(canvas: &mut Canvas, figure: &Figure, breed: &Breed) {
    let [body, dark, belly, _] = breed.skin;
    let body = if figure.hurt {
        body.lerp(Rgba::WHITE, 0.6)
    } else {
        body
    };
    let count = figure.rings.len();
    for k in (0..count).rev() {
        let (at, r) = (figure.ring(k), radius(k, figure.shrink));
        canvas.circle(at, r + 1.0, OUT);
        canvas.circle(at, r, body);
        canvas.circle(at.offset(0.0, r * 0.35), r * 0.55, belly);
        if k > 0 {
            canvas.bar(at.x() - r, at.y() - 1.0, r * 2.0, 1.0, dark);
            dress(canvas, breed.deco, at, r as f32, k);
        }
    }
    let face = figure.face();
    let lips = (face * 4.0).rounded();
    match figure.mouth {
        Mouth::Shut => canvas.bar(lips.x() - 2.0, lips.y(), 4.0, 1.0, MOUTH),
        Mouth::Bites => {
            canvas.circle(lips, 4.0, MOUTH);
            for (x, y) in [(-2.0, -3.0), (1.0, -3.0), (-2.0, 2.0), (1.0, 2.0)] {
                canvas.rect_at(lips, (x, y, 1.0, 1.0), TOOTH);
            }
        }
        Mouth::Chews => {
            let open = round(sin(figure.clock * 9.0).abs());
            canvas.circle(lips, f64::from(2 + open), MOUTH);
        }
    }
    let (side, spread) = figure.whiskers();
    for way in [-1.0, 1.0] {
        let root = (face * -2.0 + side * 3.0 * way).rounded();
        let tip = root - face * 4.0 + side * spread * way;
        canvas.line(root, tip.offset(0.0, -3.0).rounded(), OUT, 1);
    }
    for heart in 0..figure.hearts {
        let row = f32::from(figure.hearts - 1) * 4.0;
        let x = -3.0 - row + f32::from(heart) * 8.0;
        ninja::heart(canvas, (x, -22.0));
    }
}

/// Украшение колечка.
fn dress(canvas: &mut Canvas, deco: Deco, at: Vec2, r: f32, k: usize) {
    let mut bar = |x, y, w, h, color| canvas.rect_at(at, (x, y, w, h), color);
    match deco {
        Deco::None | Deco::Embers => {}
        Deco::Icicles => {
            if k % 2 == 0 {
                let long = 2.0 + (k % 3) as f32;
                bar(-1.0, r - 1.0, 2.0, long, c(0xF2FAFF));
                bar(0.0, r - 1.0 + long, 1.0, 1.0, c(0xBFE6F5));
            }
            // Иней на спине.
            bar(-2.0, -r, 4.0, 1.0, Rgba::WHITE);
        }
        Deco::Caps => {
            if k % 3 == 1 {
                let top = -r - 1.0;
                bar(-3.0, top - 2.0, 6.0, 2.0, c(0xE0483E));
                bar(-2.0, top - 3.0, 4.0, 1.0, c(0xE0483E));
                bar(-2.0, top - 2.0, 1.0, 1.0, c(0xFFF4EA));
                bar(1.0, top - 3.0, 1.0, 1.0, c(0xFFF4EA));
                bar(-1.0, top, 2.0, 1.0, c(0xF4E6D0));
            }
        }
        Deco::Moss => {
            // Колечко сжалось, и края полоски поменялись местами.
            let (left, right) = (2.0 - r, r - 2.0);
            bar(left.min(right), -r, (right - left).abs(), 1.0, c(0x4E8A3E));
            bar(-1.0, -r - 1.0, 3.0, 1.0, c(0x86B65A));
            if k % 2 == 1 {
                bar(1.0, r - 1.0, 1.0, 3.0, c(0x6A4E34));
            }
        }
        Deco::Plates => {
            bar(1.0 - r, -r, r * 2.0 - 2.0, 2.0, c(0x6E727C));
            bar(2.0 - r, -r, 2.0, 1.0, c(0xB8BCC4));
        }
        Deco::Bolts => {
            bar(1.0 - r, -1.0, 1.0, 1.0, c(0xE0D8C8));
            bar(r - 2.0, -1.0, 1.0, 1.0, c(0xE0D8C8));
        }
    }
}

/// Пятнышки на колечках и кончики усиков. Их кладут на слой, который светится в темноте.
pub fn spots(canvas: &mut Canvas, figure: &Figure, breed: &Breed) {
    let spot = breed.skin[3];
    for k in (0..figure.rings.len()).step_by(2) {
        let (at, r) = (figure.ring(k), radius(k, figure.shrink) as f32);
        canvas.rect_at(at, (-1.0, -r * 0.5, 2.0, 2.0), spot);
        if breed.deco == Deco::Embers {
            let flicker = 0.6 + 0.4 * sin(figure.clock * 9.0 + k as f64);
            let ember = Rgba::rgb(1.0, 0.55, 0.15).alpha(flicker);
            canvas.rect_at(at, (1.0 - r, 0.0, r * 2.0 - 2.0, 1.0), ember);
        }
    }
    let (face, (side, spread)) = (figure.face(), figure.whiskers());
    for way in [-1.0, 1.0] {
        let root = face * -2.0 + side * 3.0 * way;
        let tip = root - face * 4.0 + side * spread * way;
        let tip = tip.offset(0.0, -3.0).rounded();
        canvas.rect_at(tip, (-1.0, -1.0, 2.0, 2.0), spot);
    }
}

trait Around {
    fn rect_at(&mut self, at: Vec2, bar: (f32, f32, f32, f32), color: Rgba);
}

impl Around for Canvas {
    /// Прямоугольник рядом с точкой.
    fn rect_at(&mut self, Vec2 { x, y }: Vec2, bar: (f32, f32, f32, f32), color: Rgba) {
        let (dx, dy, w, h) = bar;
        Canvas::rect(self, Rect::new(x + dx, y + dy, w, h), color);
    }
}
