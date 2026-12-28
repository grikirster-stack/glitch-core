//! Рисунок котиков-ниндзя: маска, повязка, искорки чар и блеск на лапке (`NinjaCat._draw`). Самого
//! котика рисует [`cat`]. Здесь же звёздочки всех кланов (`Shuriken._draw`) и облачко дыма
//! (`CatMob.Puff`).

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    math::{round, sin, Vec2},
    terrain::Biome,
    worker,
};
use core::f64::consts::{FRAC_PI_2, TAU};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const MASK: Rgba = c(0x24202C);
/// Прорезь для глаз и зрачок: он цвета глюка и светится в темноте.
const EYE_SLIT: Rgba = c(0xF2ECE0);
const EYE_GLOW: Rgba = c(0x7FE6D2);
/// Искорки чар.
const SPELL: Rgba = c(0xB48CFF);
const SPELL_HI: Rgba = c(0xF0E6FF);
const HEART: Rgba = c(0xFF6A8A);
const STEEL: Rgba = c(0xC8CED8);
const STEEL_DARK: Rgba = c(0x7A8290);
const OUT: Rgba = c(0x2A1E24);
const GOLD: Rgba = c(0xFFD84A);
const SMOKE: Rgba = Rgba::rgb(0.82, 0.80, 0.86);
const SMOKE_CORE: Rgba = Rgba::rgb(0.92, 0.90, 0.95);
/// Бег ниндзя: от него раскладка берёт размах шага.
const STRIDE_SPEED: f64 = 150.0;

/// Чем бросается клан.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Blade {
    Steel,
    Snowflake,
    Spore,
    Rock,
    Fire,
    Sand,
    Cone,
}

impl Blade {
    /// Цвет звёздочки. Такой же блеск на лапке перед броском.
    fn color(self) -> Rgba {
        match self {
            Self::Steel => STEEL,
            Self::Snowflake => c(0xE6FAFF),
            Self::Spore => SPELL,
            Self::Rock => c(0x8E929C),
            Self::Fire => c(0xFF8A2A),
            Self::Sand => c(0xE0B868),
            Self::Cone => c(0x9A6A3E),
        }
    }
}

/// Клан края (`BiomeStyle.NINJA`).
#[derive(Clone, Copy, Debug)]
pub struct Clan {
    /// Имя после слова «клана».
    pub name: &'static str,
    look: Look,
    band: Rgba,
    pub blade: Blade,
    outfit: Outfit,
    /// Знает уступы домов и лезет за героем на крышу.
    pub roofs: bool,
}

impl Clan {
    pub fn of(biome: Biome) -> Self {
        let clan = |name, coat: u16, band, blade| Self {
            name,
            // Обычные ушки, ни шарфика, ни рюкзака.
            look: Look(coat | 4 << 4 | 2 << 8 | 3 << 12),
            band: c(band),
            blade,
            outfit: Outfit {
                mittens: biome == Biome::Snow,
                respirator: matches!(biome, Biome::Hell | Biome::Bones),
                ..Outfit::default()
            },
            roofs: biome == Biome::City,
        };
        match biome {
            Biome::Meadow => clan("Тени", 3, 0xD8283A, Blade::Steel),
            Biome::Snow => clan("Метели", 5, 0x4A90E8, Blade::Snowflake),
            Biome::Mushroom => clan("Спор", 9, 0x5CC870, Blade::Spore),
            Biome::City => clan("Крыш", 11, 0xE0C040, Blade::Steel),
            Biome::Mountains => clan("Скал", 4, 0x6E9A3A, Blade::Rock),
            Biome::Hell => clan("Пепла", 3, 0xFF8A2A, Blade::Fire),
            Biome::Forest => clan("Хвои", 7, 0x2F744C, Blade::Cone),
            Biome::Bones => clan("Ветра", 14, 0xC0502E, Blade::Sand),
        }
    }
}

impl Clan {
    /// Повязка клана на лбу и хвостики за спиной (`NinjaCat.draw_band`). Остаётся и на работнике.
    pub fn tie(&self, canvas: &mut Canvas, pose: &Pose) {
        let (head, color) = (cat::head(pose), self.band);
        canvas.rect(Rect { h: 2.0, ..head }, color);
        let shade = Rect::new(head.x, head.y + 1.0, head.w, 1.0);
        canvas.rect(shade, color.darkened(0.3));
        let right = pose.facing > 0;
        let back = if right { head.x - 2.0 } else { head.right() };
        let behind = if right { back - 2.0 } else { back + 2.0 };
        let flutter = round(sin(pose.breath * 9.0)) as f32;
        canvas.rect(Rect::new(back, head.y + 1.0 + flutter, 2.0, 1.0), color);
        canvas.rect(Rect::new(behind, head.y + 2.0 - flutter, 2.0, 1.0), color);
    }
}

/// Чары на котике.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Spell {
    /// Держатся: столько искорок над головой.
    Holds(u8),
    /// Спали столько секунд назад.
    Broken(f64),
}

/// Что видно у ниндзя в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Figure {
    pub facing: i32,
    /// Фаза шага и часы рисунка.
    pub stride: f64,
    pub breath: f64,
    /// Скорость вбок, пикселей в секунду.
    pub speed: f64,
    pub on_ground: bool,
    /// Замахнулся.
    pub aims: bool,
    /// Светлый после удара.
    pub hurt: bool,
    pub spell: Spell,
    /// Остаётся работать: номер имени. Шубка побелела, и на нём уже фартук.
    pub hired: Option<u8>,
}

impl Figure {
    fn pose(&self) -> Pose {
        Pose {
            facing: self.facing,
            walk: self.stride,
            breath: self.breath,
            speed: self.speed.abs() / STRIDE_SPEED,
            air: !self.on_ground,
            work: self.aims,
            crouch: false,
            stance: Stance::Free,
        }
    }
}

fn dot(x: f32, y: f32) -> Rect {
    Rect::new(x, y, 1.0, 1.0)
}

/// Рисует ниндзя вокруг начала координат. Зрачки поверх кладёт [`eyes`].
pub fn draw(canvas: &mut Canvas, figure: &Figure, clan: &Clan) {
    draw_stitched(canvas, figure, clan, None);
}

pub fn draw_stitched(
    canvas: &mut Canvas,
    figure: &Figure,
    clan: &Clan,
    cloth: Option<cat::patch::Stitch<'_>>,
) {
    let pose = figure.pose();
    if let Some(name) = figure.hired {
        worker::cat_stitched(canvas, &pose, name, Some(clan), cloth, 0.);
        if let Spell::Broken(ago) = figure.spell {
            heart(canvas, (-2.0, round(-26.0 - ago * 10.0) as f32));
        }
        return;
    }
    let mood = Mood {
        hurt: if figure.hurt { 1.0 } else { 0.0 },
        ..Mood::default()
    };
    cat::draw(canvas, clan.look, &pose, &mood, &clan.outfit);
    let sparks = match figure.spell {
        Spell::Holds(sparks) => sparks,
        Spell::Broken(ago) => return heart(canvas, (-2.0, round(-26.0 - ago * 10.0) as f32)),
    };
    for eye in cat::eyes(&pose) {
        let slit = Rect::new(eye.x, eye.y + 1.0, eye.w, eye.h - 1.0);
        canvas.rect(slit, EYE_SLIT);
    }
    let head = cat::head(&pose);
    if !clan.outfit.respirator {
        canvas.rect(Rect::new(head.x, head.y + 6.0, head.w, 3.0), MASK);
    }
    clan.tie(canvas, &pose);
    spell(canvas, head, figure.breath, sparks);
    if figure.aims {
        let Vec2 { x, y } = cat::paw(&pose);
        let glint = Rect::new(x - 1.0, y - 1.0, 3.0, 3.0);
        canvas.rect(glint, clan.blade.color());
        if (figure.breath * 12.0) as i64 % 2 == 0 {
            canvas.rect(Rect::new(x, y - 3.0, 1.0, 7.0), Rgba::WHITE);
            canvas.rect(Rect::new(x - 3.0, y, 7.0, 1.0), Rgba::WHITE);
        }
    }
}

/// Зрачки в прорези маски. Их кладут на слой, который светится в темноте.
pub fn eyes(canvas: &mut Canvas, figure: &Figure) {
    if matches!(figure.spell, Spell::Broken(_)) {
        return;
    }
    for eye in cat::eyes(&figure.pose()) {
        let x = if figure.facing > 0 {
            eye.right() - 1.0
        } else {
            eye.x
        };
        canvas.rect(Rect::new(x, eye.y + 1.0, 1.0, 2.0), EYE_GLOW);
    }
}

/// Искорки чар над головой покачиваются. После первого удара остаётся одна.
fn spell(canvas: &mut Canvas, head: Rect, breath: f64, sparks: u8) {
    let y = head.y - 11.0 + round(sin(breath * 4.0)) as f32;
    let middle = head.x + head.w * 0.5 - 1.0;
    let places = [middle - 4.0, middle + 4.0];
    let places = if sparks == 1 { &[middle][..] } else { &places };
    for &x in places {
        canvas.rect(Rect::new(x - 1.0, y, 3.0, 5.0), MASK);
        canvas.rect(Rect::new(x - 2.0, y + 1.0, 5.0, 3.0), MASK);
        canvas.rect(Rect::new(x, y + 1.0, 1.0, 3.0), SPELL);
        canvas.rect(Rect::new(x - 1.0, y + 2.0, 3.0, 1.0), SPELL);
        canvas.rect(dot(x, y + 2.0), SPELL_HI);
    }
}

/// Сердечко с верхним левым углом в этой точке (`CatMob._heart`).
pub(crate) fn heart(canvas: &mut Canvas, (left, top): (f32, f32)) {
    for (x, down, w, h) in [
        (0.0, 0.0, 2.0, 1.0),
        (3.0, 0.0, 2.0, 1.0),
        (-1.0, 1.0, 7.0, 2.0),
        (0.0, 3.0, 5.0, 1.0),
        (1.0, 4.0, 3.0, 1.0),
        (2.0, 5.0, 1.0, 1.0),
    ] {
        canvas.rect(Rect::new(left + x, top + down, w, h), HEART);
    }
}

/// Концы звёздочки: «плюс» и «крестик» по очереди, так она крутится.
const PLUS: [(f32, f32); 4] = [(0.0, -3.0), (0.0, 3.0), (-3.0, 0.0), (3.0, 0.0)];
const CROSS: [(f32, f32); 4] = [(-2.0, -2.0), (2.0, 2.0), (-2.0, 2.0), (2.0, -2.0)];

/// Рисует звёздочку вокруг начала координат. Золотую бросил герой или уже отбил. `near` — её пора
/// отбивать: вокруг мигают уголки.
pub fn star(canvas: &mut Canvas, blade: Blade, golden: bool, spin: f64, near: bool) {
    if near && !golden {
        corners(canvas, (spin * 0.5) as i64 % 2 == 0);
    }
    let turned = spin as i64 % 2 == 1;
    let tips = if turned { CROSS } else { PLUS };
    let color = if golden { GOLD } else { blade.color() };
    if golden || matches!(blade, Blade::Steel | Blade::Sand) {
        for (x, y) in tips {
            canvas.rect(Rect::new(x - 1.0, y - 1.0, 3.0, 3.0), OUT);
        }
        canvas.rect(Rect::new(-2.0, -2.0, 5.0, 5.0), OUT);
        for (x, y) in tips {
            canvas.rect(dot(x, y), color);
        }
        canvas.rect(Rect::new(-1.0, -1.0, 3.0, 3.0), color);
        return canvas.rect(dot(0.0, 0.0), STEEL_DARK);
    }
    match blade {
        Blade::Steel | Blade::Sand => {}
        Blade::Snowflake => snowflake(canvas, turned, color),
        Blade::Spore => {
            canvas.rect(Rect::new(-2.0, -2.0, 5.0, 5.0), OUT);
            canvas.rect(Rect::new(-1.0, -1.0, 3.0, 3.0), color);
            for (x, y) in tips {
                canvas.rect(dot(x, y), c(0xB5FF6A));
            }
        }
        Blade::Rock => {
            canvas.rect(Rect::new(-2.0, -2.0, 5.0, 4.0), OUT);
            canvas.rect(Rect::new(-1.0, -3.0, 3.0, 1.0), OUT);
            canvas.rect(Rect::new(-1.0, -1.0, 3.0, 2.0), color);
            canvas.rect(Rect::new(-1.0, -2.0, 2.0, 1.0), color.lightened(0.25));
            canvas.rect(dot(1.0, 0.0), color.darkened(0.3));
        }
        Blade::Cone => {
            let (w, h) = if turned { (5.0, 3.0) } else { (3.0, 5.0) };
            let cone = Rect::new(-w * 0.5, -h * 0.5, w, h);
            canvas.rect(cone.grow(1.0), OUT);
            canvas.rect(cone, color);
            let scale = if turned { (1.0, 0.0) } else { (0.0, 1.0) };
            for (x, y) in [(-1.0, -1.0), scale] {
                canvas.rect(dot(x, y), color.lightened(0.35));
            }
        }
        Blade::Fire => {
            let lick = if turned { -1.0 } else { 0.0 };
            canvas.rect(Rect::new(-2.0, -2.0, 5.0, 5.0), c(0x7A2418));
            canvas.rect(dot(-1.0 + lick, -3.0), color);
            canvas.rect(Rect::new(-1.0, -1.0, 3.0, 3.0), color);
            canvas.rect(dot(0.0, 0.0), c(0xFFE27A));
        }
    }
}

/// Шесть лучиков: крестик и косой крестик меняются местами.
fn snowflake(canvas: &mut Canvas, turned: bool, color: Rgba) {
    let line = (-3..4).flat_map(|k| {
        let k = k as f32;
        if turned {
            [(k, k), (k, -k)]
        } else {
            [(0.0, k), (k, 0.0)]
        }
    });
    let dots = if turned {
        [(0.0, -2.0), (0.0, 2.0), (-2.0, 0.0), (2.0, 0.0)]
    } else {
        CROSS
    };
    let points = line.chain(dots);
    for (x, y) in points.clone() {
        canvas.rect(Rect::new(x - 1.0, y - 1.0, 3.0, 3.0), c(0x4A90E8));
    }
    for (x, y) in points {
        canvas.rect(dot(x, y), color);
    }
    canvas.rect(dot(0.0, 0.0), Rgba::WHITE);
}

/// Уголки «отбей сейчас» мигают золотым и белым.
fn corners(canvas: &mut Canvas, golden: bool) {
    let color = if golden { GOLD } else { Rgba::WHITE };
    for x in [-6.0, 6.0] {
        for y in [-6.0, 6.0] {
            let (left, top) = (
                if x < 0.0 { x } else { x - 2.0 },
                if y < 0.0 { y } else { y - 2.0 },
            );
            canvas.rect(Rect::new(left, y, 3.0, 1.0), color);
            canvas.rect(Rect::new(x, top, 1.0, 3.0), color);
        }
    }
}

/// Облачко дыма: квадратики расходятся и тают. `share` — от 0 до 1.
pub fn puff(canvas: &mut Canvas, share: f64) {
    let (reach, alpha) = (4.0 + 16.0 * share, 1.0 - share);
    let size = round(5.0 - 3.0 * share) as f32;
    for i in 0..8 {
        let turn = TAU * f64::from(i) / 8.0;
        let way = Vec2::new(sin(turn + FRAC_PI_2), sin(turn) * 0.7) * reach;
        let Vec2 { x, y } = way.rounded();
        let square = Rect::new(x - size * 0.5, y - size * 0.5, size, size);
        canvas.rect(square, SMOKE.alpha(alpha));
    }
    let core = Rect::new(-4.0, -4.0, 8.0, 8.0);
    canvas.rect(core, SMOKE_CORE.alpha(alpha * 0.8));
}
