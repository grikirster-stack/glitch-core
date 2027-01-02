//! Рисунок котика: окрас, раскладка частей и одёжка края
//! (`_cat_layout`, `_draw_cat` и `_draw_outfit` из scripts/core/avatar.gd).
//!
//! Нашивку ателье рисуем поверх окраса, под ремнём и бубенчиком.

pub mod patch;
pub mod waking;

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    hero::{Hero, SPEED},
    math::{ceil, Vec2},
    rng::Rng,
    state::State,
    terrain::{wave, Biome},
};
use alloc::{vec, vec::Vec};
use core::ops::Range;

/// Низ лапок от середины корпуса.
const FEET: f32 = 11.;

pub(crate) const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
pub(crate) const EYE: Rgba = Rgba::opaque(0x141018);
pub(crate) const PINK: Rgba = Rgba::opaque(0xFFAEC9);
const BELL: Rgba = Rgba::opaque(0xE3B341);
pub(crate) const HURT: Rgba = Rgba::rgb(1.0, 0.74, 0.64);
const HURT_LINE: Rgba = Rgba::rgb(1.0, 0.35, 0.32);
/// Глаза двойника и огонёк того, кто на перекличке молчит.
const DANGER: Rgba = Rgba::opaque(0xF0306A);
const ANSWERED: Rgba = Rgba::opaque(0x5CF08C);
const ANTENNA_TIP: Rgba = Rgba::opaque(0x7AD85A);
const ANTENNA_OFF: Rgba = Rgba::rgb(0.22, 0.18, 0.20);

const BAG: Rgba = Rgba::opaque(0x8E623E);
const BAG_FLAP: Rgba = Rgba::opaque(0xB08258);
const CAPE: Rgba = Rgba::opaque(0x6A4AA8);
const SCARF: Rgba = Rgba::opaque(0xD84A5A);
const BOW: Rgba = Rgba::opaque(0xE03A5A);
const GOGGLE_STRAP: Rgba = Rgba::opaque(0x5E6B78);
const GOGGLE_LENS: Rgba = Rgba::opaque(0x8CF0E0);
const MUSHROOM: Rgba = Rgba::opaque(0xE0483E);
const MUSHROOM_SPOT: Rgba = Rgba::opaque(0xFFF4EA);

const FUR: Rgba = Rgba::opaque(0x6B4A34);
const FUR_TRIM: Rgba = Rgba::opaque(0xEFE4CF);
const FUR_SHADE: Rgba = Rgba::opaque(0xCDBB9C);
const FISH_BADGE: Rgba = Rgba::opaque(0xFFD84A);
const MITTEN: Rgba = Rgba::opaque(0xD84A5A);
const MITTEN_CUFF: Rgba = Rgba::opaque(0xF4EEE6);
const VALENKI: Rgba = Rgba::opaque(0x8A8494);
const VALENKI_TOP: Rgba = Rgba::opaque(0xABA5B6);
const MINER: Rgba = Rgba::opaque(0xF2C230);
const MINER_SHADE: Rgba = Rgba::opaque(0xC0921E);
const LAMP: Rgba = Rgba::opaque(0xFFE7A0);
const FIRE_HELMET: Rgba = Rgba::opaque(0xD4D0C8);
const FIRE_SHADE: Rgba = Rgba::opaque(0x9A968E);
const FIRE_STRIPE: Rgba = Rgba::opaque(0xFF8A2A);
const RESPIRATOR: Rgba = Rgba::opaque(0x6E7884);
const RESPIRATOR_SHADE: Rgba = Rgba::opaque(0x3A3F48);
const SAND_LENS: Rgba = Rgba::opaque(0xF2B84A);
const SAND_STRAP: Rgba = Rgba::opaque(0x5E4430);
const CAP: Rgba = Rgba::opaque(0x3E6FB0);
const CAP_SHADE: Rgba = Rgba::opaque(0x2B4E80);
const FIR: Rgba = Rgba::opaque(0x3E8A4E);
const FIR_SHADE: Rgba = Rgba::opaque(0x2A6438);
const FIR_CONE: Rgba = Rgba::opaque(0x9A6A3E);

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Pattern {
    Plain,
    Spots,
    Stripes,
    /// Белая грудка и носочки.
    Tuxedo,
    /// Тёмные мордочка, лапки и хвост.
    Points,
    Stars,
}

/// Шёрстка, её тёмный и светлый тона и глаза.
pub(crate) struct Coat {
    pattern: Pattern,
    pub base: Rgba,
    pub dark: Rgba,
    pub light: Rgba,
    pub iris: Rgba,
}

impl Coat {
    /// Без пятен и полосок.
    pub fn is_plain(&self) -> bool {
        self.pattern == Pattern::Plain
    }
}

const fn coat(pattern: Pattern, base: u32, dark: u32, light: u32, iris: u32) -> Coat {
    Coat {
        pattern,
        base: Rgba::opaque(base),
        dark: Rgba::opaque(dark),
        light: Rgba::opaque(light),
        iris: Rgba::opaque(iris),
    }
}

const COATS: [Coat; 16] = {
    use Pattern::*;
    [
        coat(Spots, 0xFFFCF6, 0x7B4D33, 0xD3AD98, 0x00A2E8), // Пятныш
        coat(Stripes, 0xB5E61D, 0x22B14C, 0xFFF200, 0x22B14C), // Зелёнчик
        coat(Stripes, 0xF09A4A, 0xC0602A, 0xFFF2E0, 0xE0B030), // Рыжик
        coat(Tuxedo, 0x3A3238, 0x2A2228, 0xF4EEE6, 0xF2D24A), // Уголёк
        coat(Stripes, 0xA6A6B4, 0x74748A, 0xD8D8E2, 0x5CC870), // Дымок
        coat(Plain, 0xFFFFFF, 0xF2D6E0, 0xF2D6E0, 0x4A90E8), // Снежок
        coat(Spots, 0xFFFCF6, 0x2E2830, 0xE8954A, 0x5CC870), // Трёшка
        coat(Points, 0xF2E6CC, 0x5A3E2E, 0x8A6A52, 0x3A8AE8), // Сиамка
        coat(Stripes, 0xB08A5E, 0x5E4430, 0xE8D2B0, 0x7AB84A), // Полосатик
        coat(Stripes, 0xCDB6E6, 0x9070C0, 0xF0E6FA, 0x8A5AC8), // Лаванда
        coat(Spots, 0x9EE6CF, 0x3FB492, 0xE8FFF6, 0x2FA39A), // Мятка
        coat(Spots, 0xF6C6AE, 0xC47E78, 0xFFE6D6, 0xC05A7A), // Персик
        coat(Stars, 0x3A4A7A, 0x2A365C, 0xFFE7A0, 0xFFE7A0), // Звёздочка
        coat(Tuxedo, 0xF4B2CE, 0xE07AA8, 0xFFF0F6, 0x8A5AC8), // Розочка
        coat(Tuxedo, 0xD49A5E, 0x9A6234, 0xF6E2C4, 0x5CC870), // Карамелька
        coat(Stripes, 0x4E3F5C, 0x7FE6D2, 0x7FE6D2, 0x7FE6D2), // Глитч
    ]
};

/// Вид котика из профиля: окрас, голова, одёжка и рюкзак по четыре бита (`Profile.Look`).
/// Незнакомый номер из новой версии рисуется первым вариантом.
#[derive(Clone, Copy, Debug, PartialEq, Eq, State)]
pub struct Look(pub u16);

#[derive(Clone, Copy, PartialEq, Eq)]
enum Head {
    Ears,
    /// Антенны с шариками.
    Antennae,
    /// Кисточки, как у рыси.
    Tufts,
    Folded,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Wear {
    Scarf,
    Bow,
    Nothing,
    Goggles,
    Mushroom,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Pack {
    Backpack,
    Satchel,
    Cape,
    Nothing,
}

impl Look {
    /// Как зовут окрасы, головы, одёжки и то, что за спиной: по порядку номеров.
    pub const NAMES: [&'static [&'static str]; 4] = [
        &[
            "Пятныш",
            "Зелёнчик",
            "Рыжик",
            "Уголёк",
            "Дымок",
            "Снежок",
            "Трёшка",
            "Сиамка",
            "Полосатик",
            "Лаванда",
            "Мятка",
            "Персик",
            "Звёздочка",
            "Розочка",
            "Карамелька",
            "Глитч",
        ],
        &[
            "Котик: ушки",
            "Котик: усики",
            "Котик: кисточки",
            "Котик: вислоушки",
        ],
        &[
            "Шарфик",
            "Бантик",
            "Без одёжки",
            "Очки-гогглы",
            "Грибная шляпка",
        ],
        &["Рюкзачок", "Сумка", "Плащ", "Ничего"],
    ];

    fn part<T: Copy>(self, place: u32, variants: &[T]) -> T {
        let index = usize::from(self.0 >> (4 * place) & 15);
        variants.get(index).copied().unwrap_or(variants[0])
    }

    /// Случайный котик (`Avatar.random_cat_look`).
    pub(crate) fn random(rng: &mut Rng) -> Self {
        let parts = [(0, 15), (4, 7), (0, 4), (0, 3)];
        let place = |look: u16, (i, (from, to))| look | (rng.int(from, to) as u16) << (4 * i);
        Self((0..).zip(parts).fold(0, place))
    }

    /// Шёрстка, её тёмный тон и глаза.
    pub(crate) fn colors(self) -> [Rgba; 3] {
        let coat = self.coat();
        [coat.base, coat.dark, coat.iris]
    }

    pub(crate) fn coat(self) -> &'static Coat {
        &COATS[usize::from(self.0 & 15)]
    }

    /// Главный цвет шёрстки. Им же повязаны бантики питомцев.
    pub fn fur(self) -> Rgba {
        self.coat().base
    }

    /// Цвет подписей и метки на карте. Тёмный окрас светлеет, иначе на карте его не видно
    /// (`Avatar.tag_color`).
    pub fn tag(self) -> Rgba {
        let fur = self.fur();
        let bright = 0.2126 * fur.r + 0.7152 * fur.g + 0.0722 * fur.b;
        if bright < 0.35 {
            fur.lightened(0.4)
        } else {
            fur
        }
    }

    fn head(self) -> Head {
        use Head::*;
        // Первые четыре номера — шлемы скафандра, теперь это те же головы котика.
        self.part(
            1,
            &[Ears, Antennae, Tufts, Folded, Ears, Antennae, Tufts, Folded],
        )
    }

    fn wear(self) -> Wear {
        use Wear::*;
        self.part(2, &[Scarf, Bow, Nothing, Goggles, Mushroom])
    }

    fn pack(self) -> Pack {
        use Pack::*;
        self.part(3, &[Backpack, Satchel, Cape, Nothing])
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hat {
    Ushanka,
    Miner,
    Fire,
    Mushroom,
    Cap,
    Fir,
}

/// Одёжка края поверх своей (`BiomeStyle.OUTFITS`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Outfit {
    pub hat: Option<Hat>,
    pub mittens: bool,
    pub valenki: bool,
    pub respirator: bool,
    /// Очки от песка, подняты на лоб.
    pub goggles: bool,
    /// Фартук работника и его цвет.
    pub apron: Option<Rgba>,
}

impl Outfit {
    pub fn of(biome: Biome) -> Self {
        let hat = match biome {
            Biome::Meadow | Biome::Bones => None,
            Biome::Snow => Some(Hat::Ushanka),
            Biome::Mushroom => Some(Hat::Mushroom),
            Biome::City => Some(Hat::Cap),
            Biome::Mountains => Some(Hat::Miner),
            Biome::Hell => Some(Hat::Fire),
            Biome::Forest => Some(Hat::Fir),
        };
        Self {
            hat,
            mittens: matches!(biome, Biome::Snow | Biome::Mountains),
            valenki: biome == Biome::Snow,
            respirator: matches!(biome, Biome::Hell | Biome::Bones),
            goggles: biome == Biome::Bones,
            apron: None,
        }
    }
}

/// Как котик держится на лапах.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum Stance {
    /// Идёт, стоит или прыгает. Так же он стоит и на лыжах.
    #[default]
    Free,
    /// Сидит на санках, лапки вытянуты вперёд.
    Sled,
    /// Стоит на доске боком, колени согнуты.
    Board,
    /// То же на горке, которая идёт вниз по ходу или вверх: лапка ниже по склону длиннее.
    BoardDown,
    BoardUp,
    /// Сальто на доске: лапки поджаты, ближняя держит доску.
    Grab,
    /// «Ножницы» лыжника: одна лапка вперёд и выше, другая назад.
    Split,
    /// Сидит на траве, лапки вперёд.
    Sit,
    /// Съезжает по узкому колодцу: все четыре лапки упёрты в стенки.
    Brace,
}

/// Что котик делает. Отсюда берётся раскладка частей.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    /// 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Фаза шага.
    pub walk: f64,
    /// Фаза дыхания.
    pub breath: f64,
    /// Доля обычной скорости.
    pub speed: f64,
    pub air: bool,
    /// Лапка вытянута вперёд: копает или чинит.
    pub work: bool,
    /// Присел перед прыжком.
    pub crouch: bool,
    pub stance: Stance,
}

/// От чего меняются цвета.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Mood {
    /// Краснота после ушиба, от 1 до 0.
    pub hurt: f64,
    /// Подмешанный цвет и его доля.
    pub tint: Option<(Rgba, f64)>,
    /// Двойник. `true` — глаза вспыхнули.
    pub impostor: Option<bool>,
}

/// Секунды приседа после толчка и красноты после ушиба.
const CROUCH: f64 = 0.08;
const FLASH: f64 = 0.3;
/// Быстрее этого вверх уносит только прыжок или отскок, не лазание и не вода.
const LEAP: f64 = 150.;

/// Фазы рисунка, которые копятся между кадрами: шаг, дыхание, присед и краснота.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Gait {
    walk: f64,
    breath: f64,
    crouch: f64,
    flash: f64,
    leaping: bool,
    stands: bool,
    hp: f64,
}

impl Gait {
    /// Зовём после каждого шага героя.
    pub fn step(&mut self, hero: &Hero, dt: f64) {
        self.crouch = (self.crouch - dt).max(0.);
        self.flash = (self.flash - dt).max(0.);
        let leaping = !hero.flying && hero.velocity.y() < -LEAP;
        // На крыльях вверх несёт и без толчка, а с земли котика поднимает ракета.
        let pushes = hero.glide.is_none() || self.stands;
        if leaping && !self.leaping && pushes || hero.feats.launched {
            self.crouch = CROUCH;
        }
        self.stands = hero.on_ground;
        if hero.hp < self.hp {
            self.flash = FLASH;
        }
        (self.leaping, self.hp) = (leaping, hero.hp);
        let speed = hero.velocity.x().abs();
        if hero.gear.is_none() {
            // На санках, лыжах и доске лапы не шагают.
            self.walk += speed * dt * 0.08;
        }
        self.breath += dt * if speed > 10. { 2. } else { 1. };
    }

    pub fn pose(&self, hero: &Hero, stance: Stance) -> Pose {
        Pose {
            facing: hero.facing,
            walk: self.walk,
            breath: self.breath,
            speed: hero.velocity.x().abs() / SPEED,
            air: hero.flying
                || hero.glide.is_some()
                || !hero.on_ground && hero.velocity.y().abs() > 40.,
            work: false,
            crouch: self.crouch > 0.,
            stance,
        }
    }

    pub fn mood(&self) -> Mood {
        Mood {
            hurt: self.flash / FLASH,
            ..Mood::default()
        }
    }
}

/// Части котика от середины корпуса, лицом вправо.
struct Layout {
    /// Верх головы и тела.
    head: f32,
    body: f32,
    /// На столько точек ближнее ушко ниже дальнего.
    ear: f32,
    /// Грудка с бубенчиком видна. У того, кто свернулся калачиком, она под головой.
    shows_chest: bool,
    torso: Rect,
    tail: [Rect; 4],
    back_leg: Rect,
    back_paw: Rect,
    front_leg: Rect,
    front_paw: Rect,
    arm: Rect,
    glove: Rect,
    /// Ближняя лапка вытянута и видна поверх тела.
    reaches: bool,
    /// Дальняя лапка. Когда котик работает, её не видно.
    far_arm: Option<Rect>,
}

impl Layout {
    fn new(pose: &Pose) -> Self {
        use Stance::*;
        let speed = pose.speed.clamp(0., 1.);
        let swing = wave(pose.walk);
        // Верхом лапки не шагают и в полёте не болтаются.
        let is_free = pose.stance == Free;
        let air = pose.air && is_free;
        // Шаг и подъём корпуса идут целыми точками, иначе котик скользит.
        let stride = match swing * speed {
            _ if air || !is_free || speed <= 0.05 => 0.,
            forward if forward > 0.35 => 1.,
            back if back < -0.35 => -1.,
            _ => 0.,
        };
        let calm = (1. - speed * 2.8).clamp(0., 1.);
        let lifted = if is_free && speed > 0.3 {
            swing.abs() < 0.5
        } else {
            wave(pose.breath * 1.8) * calm > 0.5
        };
        let up = if lifted && !air { -1. } else { 0. };
        // Сидит на санках или присел на доске: всё, кроме лапок, ниже.
        let drop = match pose.stance {
            Free | Split | Brace => 0.,
            Sled => 3.,
            Board | BoardDown | BoardUp => 2.,
            Grab => 4.,
            Sit => 6.,
        };
        let head = -15. + up + drop;
        let body = head + 10.;
        let leg = 4. + drop;
        // Лапка от тела до ступни: где она, докуда достаёт и как длинна ступня.
        let limb = |x, sole: f32, paw| {
            [
                Rect::new(x, leg, 3., sole - leg),
                Rect::new(x, sole - 2., paw, 2.),
            ]
        };
        let ([back_leg, back_paw], [front_leg, front_paw]) = match pose.stance {
            Free if air => (limb(-4., FEET - 1., 4.), limb(1., FEET - 2., 4.)),
            Free => (
                limb(-3. - stride, FEET - f32::max(-stride, 0.), 4.),
                limb(stride, FEET - f32::max(stride, 0.), 4.),
            ),
            Sled => {
                let limb = |x, y| [Rect::new(x, y, 8., 3.), Rect::new(x + 6., y, 2., 3.)];
                (limb(1., leg - 3.), limb(0., leg - 2.))
            }
            Sit => {
                let limb = |x, y| [Rect::new(x, y, 7., 3.), Rect::new(x + 5., y, 2., 3.)];
                (limb(1., FEET - 4.), limb(0., FEET - 3.))
            }
            Board | Grab => (limb(-5., FEET, 3.), limb(2., FEET, 3.)),
            BoardDown => (limb(-5., FEET - 1., 3.), limb(2., FEET + 1., 3.)),
            BoardUp => (limb(-5., FEET + 1., 3.), limb(2., FEET - 1., 3.)),
            Split => (limb(-5., FEET, 4.), limb(2., FEET - 2., 4.)),
            Brace => {
                let limb = |x, paw| [Rect::new(x, leg, 4., 3.), Rect::new(paw, leg, 2., 4.)];
                (limb(-7., -8.), limb(3., 6.))
            }
        };
        let crouch = if pose.crouch { 1. } else { 0. };
        let swings = if air { -1. } else { stride };
        let (arm, glove) = match pose.stance {
            _ if pose.work => (
                Rect::new(2., body + 2., 5., 2.),
                Rect::new(7., body + 1., 2., 4.),
            ),
            Free | Sled | Sit => (
                Rect::new(4. + swings, body + 1., 3., 4.),
                Rect::new(4. + swings, body + 5., 3., 2.),
            ),
            Grab => (
                Rect::new(-1., body + 4., 3., FEET - 6. - body),
                Rect::new(-1., FEET - 2., 3., 2.),
            ),
            Board | BoardDown | BoardUp | Split => (
                Rect::new(3., body + 3., 4., 2.),
                Rect::new(7., body + 3., 2., 3.),
            ),
            Brace => (
                Rect::new(3., body + 1., 4., 2.),
                Rect::new(6., body - 1., 2., 4.),
            ),
        };
        let far_arm = match pose.stance {
            Brace => Rect::new(-8., body - 1., 4., 4.),
            _ => Rect::new(-7. - swings, body + 1., 3., 6.),
        };
        let tail = up + drop;
        Self {
            head,
            body,
            ear: 0.,
            shows_chest: true,
            torso: Rect::new(-4., body + crouch, 8., leg - body + 1. - crouch),
            tail: [
                Rect::new(-6., 1. + tail, 2., 2.),
                Rect::new(-8., -1. + tail, 2., 3.),
                Rect::new(-9., -4. + tail, 2., 3.),
                Rect::new(-8., -5. + tail, 2., 1.),
            ],
            back_leg,
            back_paw,
            front_leg,
            front_paw,
            arm,
            glove,
            reaches: pose.work || !matches!(pose.stance, Free | Sled | Sit),
            far_arm: (!pose.work).then_some(far_arm),
        }
    }
}

/// Что лапки делают вместо того, что велит поза: на это их зовёт реакция. Лицом вправо.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) enum Gesture {
    #[default]
    None,
    /// Тянется к вещи, от плеча до ладошки. К той, что за спиной, — дальней лапкой, из-за тела.
    Reach { from: Vec2, to: Vec2 },
    /// Обе вверх, на столько точек выше обычного.
    Cheer(f32),
    /// Прижаты к щекам.
    Gasp,
}

/// Лапка, которую подняла реакция: рукав с ладошкой одним силуэтом и подушечка.
struct Limb {
    parts: Vec<Rect>,
    hand: Rect,
    pad: Rect,
}

/// Поднятые лапки. Ближние рисуем поверх котика вместо его ближней, дальние — за телом вместо дальней.
#[derive(Default)]
struct Limbs {
    near: Option<Vec<Limb>>,
    far: Option<Vec<Limb>>,
}

impl Limb {
    fn new(sleeve: &[Rect], hand: Rect, pad: Rect) -> Self {
        let parts = sleeve.iter().copied().chain([hand]).collect();
        Self { parts, hand, pad }
    }

    /// Прямая, без локтя: он выгнулся бы не в ту сторону. `to` — целая точка.
    fn reach(from: Vec2, to: Vec2) -> Self {
        let steps = ceil(from.distance_to(to) / 1.5).max(1);
        let sleeve: Vec<Rect> = (0..=steps)
            .map(|i| {
                let share = f64::from(i) / f64::from(steps);
                let Vec2 { x, y } = from.lerp(to, share).rounded();
                Rect::new(x - 1., y - 1., 3., 3.)
            })
            .collect();
        let hand = Rect::new(to.x - 2., to.y - 2., 4., 4.);
        let tip = if to.x < from.x {
            hand.x
        } else {
            hand.right() - 1.
        };
        Self::new(&sleeve, hand, Rect::new(tip, hand.y + 1., 1., 2.))
    }
}

impl Layout {
    fn limbs(&self, gesture: Gesture) -> Limbs {
        let body = self.torso.y;
        match gesture {
            Gesture::None => Limbs::default(),
            Gesture::Reach { from, to } => {
                let limb = Some(vec![Limb::reach(from, to)]);
                let (near, far) = if from.x < 0. {
                    (None, limb)
                } else {
                    (limb, None)
                };
                Limbs { near, far }
            }
            Gesture::Cheer(up) => {
                let top = body - 3. - up;
                let limb = |shoulder, wrist| {
                    let sleeve = [
                        Rect::new(shoulder, body + 1., 8., 3.),
                        Rect::new(wrist, top, 3., 6. + up),
                    ];
                    let hand = Rect::new(wrist, top - 3., 3., 4.);
                    let pad = Rect::new(wrist + 1., top - 2., 1., 2.);
                    Some(vec![Limb::new(&sleeve, hand, pad)])
                };
                Limbs {
                    near: limb(4., 9.),
                    far: limb(-11., -12.),
                }
            }
            Gesture::Gasp => {
                let limb = |shoulder, long, cheek| {
                    let sleeve = Rect::new(shoulder, body + 1., long, 4.);
                    let hand = Rect::new(cheek, body - 4., 3., 5.);
                    Limb::new(&[sleeve], hand, Rect::new(cheek + 1., body, 2., 1.))
                };
                Limbs {
                    near: Some(vec![limb(4., 4., 5.), limb(-7., 3., -6.)]),
                    far: Some(Vec::new()),
                }
            }
        }
    }
}

/// Рамка котика в этой позе, от ушей до лапок.
pub fn frame(pose: &Pose) -> Rect {
    let top = Layout::new(pose).head - 4.;
    Rect::new(-6., top, 12., FEET - top)
}

/// Дальний глаз и ближний, лицом вправо. `head` — верх головы.
pub(crate) fn eyes_under(head: f32) -> [Rect; 2] {
    [
        Rect::new(-2., head + 3., 2., 4.),
        Rect::new(2., head + 3., 3., 4.),
    ]
}

/// Рот под той же головой.
pub(crate) fn mouth_under(head: f32) -> Rect {
    dot(6., head + 8.)
}

/// Верх головы и верх тела в этой позе.
pub(crate) fn tops(pose: &Pose) -> (f32, f32) {
    let layout = Layout::new(pose);
    (layout.head, layout.torso.y)
}

/// Голова котика в этой позе: на неё садится повязка ниндзя.
pub(crate) fn head(pose: &Pose) -> Rect {
    Rect::new(-7., Layout::new(pose).head + 1., 14., 9.)
}

/// Что у котика за спиной, лицом вправо: рюкзак, сумка у бедра, плащ или одна спина.
fn back(pack: Pack, body: f32) -> Rect {
    match pack {
        Pack::Backpack => Rect::new(-7., body + 1., 3., 5.),
        Pack::Satchel => Rect::new(-6., body + 5., 3., 3.),
        Pack::Cape => Rect::new(-6., body, 3., 9.),
        Pack::Nothing => Rect::new(-5., body + 1., 1., 4.),
    }
}

/// Откуда у котика растут крылья: верх того, что у него за спиной.
pub(crate) fn shoulders(look: Look, pose: &Pose) -> Vec2 {
    let back = back(look.pack(), Layout::new(pose).body);
    let middle = f64::from(back.x + back.w * 0.5);
    Vec2::new(middle * f64::from(pose.facing), f64::from(back.y + 1.))
}

/// Лапка в этой позе.
pub(crate) fn glove(pose: &Pose) -> Rect {
    let glove = Layout::new(pose).glove;
    let left = pose.facing < 0;
    Rect {
        x: if left { -glove.right() } else { glove.x },
        ..glove
    }
}

/// Её середина: из неё растут вещь, луч и кирка.
pub fn paw(pose: &Pose) -> Vec2 {
    let Rect { x, y, w, h } = glove(pose);
    Vec2::new((x + w * 0.5).into(), (y + h * 0.5).into())
}

/// Глаза котика в этой позе.
pub(crate) fn eyes(pose: &Pose) -> [Rect; 2] {
    let left = pose.facing < 0;
    eyes_under(Layout::new(pose).head).map(|eye| Rect {
        x: if left { -eye.right() } else { eye.x },
        ..eye
    })
}

/// Огонёк переклички на макушке, чуть за её серединой: зелёный — отозвался, красный — молчит
/// (`Avatar.draw_rollcall`).
pub(crate) fn draw_lamp(canvas: &mut Canvas, pose: &Pose, answered: bool) {
    let color = if answered { ANSWERED } else { DANGER };
    let back = if pose.facing < 0 { 0. } else { -2. };
    let lamp = Rect::new(back, Layout::new(pose).head - 2., 2., 2.);
    canvas.rect(lamp.grow(1.), color.alpha(0.28));
    canvas.rect(lamp, color);
}

/// Рисует котика вокруг начала координат, лапками на высоте 11.
pub fn draw(canvas: &mut Canvas, look: Look, pose: &Pose, mood: &Mood, outfit: &Outfit) {
    draw_stitched(canvas, look, pose, mood, outfit, None);
}

/// Два участка рисунка занимают до 56 и 32 команд до поворота героя.
/// Между ними остаются шерсть, глаза и одёжка. Третий — значок реакции над головой.
#[derive(Default)]
pub struct Highlights {
    chest: Band,
    hat: Band,
    sign: Range<usize>,
}

#[derive(Default)]
struct Band {
    start: usize,
    lit: u64,
}

impl Band {
    fn contains(&self, index: usize) -> bool {
        let n = index.wrapping_sub(self.start);
        n < 64 && self.lit & (1 << n) != 0
    }

    fn draw<const N: usize>(
        brush: &mut Brush<'_>,
        cloth: patch::Stitch<'_, N>,
        frame: Rect,
        hurt: f64,
        breath: f64,
    ) -> Self {
        let mut band = Self {
            start: brush.canvas.list.len(),
            lit: 0,
        };
        // Полоски уже отзеркалены. Участки голой ткани остаются под обычным освещением.
        cloth.draw(frame, brush.left, hurt, breath, |rect, color, lit| {
            if lit {
                band.lit |= 1 << (brush.canvas.list.len() - band.start);
            }
            brush.canvas.rect(rect, color);
        });
        band
    }
}

impl Highlights {
    pub fn is_empty(&self) -> bool {
        self.chest.lit == 0 && self.hat.lit == 0 && self.sign.is_empty()
    }

    pub fn contains(&self, index: usize) -> bool {
        self.chest.contains(index) || self.hat.contains(index) || self.sign.contains(&index)
    }

    /// Значок над головой виден и ночью.
    pub(crate) fn add_sign(&mut self, commands: Range<usize>) {
        self.sign = commands;
    }
}

/// Рисует героя в игре и на портрете. Для сцены отмечает светящиеся стежки.
pub fn draw_stitched(
    canvas: &mut Canvas,
    look: Look,
    pose: &Pose,
    mood: &Mood,
    outfit: &Outfit,
    stitch: Option<patch::Embroidery<'_>>,
) -> Highlights {
    let sewn = (stitch, None);
    draw_clothed(canvas, look, pose, mood, outfit, sewn, Gesture::None)
}

/// То же в фартуке с вышивкой или с лапками, которые подняла реакция.
pub(crate) fn draw_clothed(
    canvas: &mut Canvas,
    look: Look,
    pose: &Pose,
    mood: &Mood,
    outfit: &Outfit,
    sewn: Sewn<'_>,
    gesture: Gesture,
) -> Highlights {
    let layout = Layout::new(pose);
    let body = (&layout, &layout.limbs(gesture));
    let facing = (pose.facing < 0, pose.breath);
    paint(canvas, look, body, facing, mood, outfit, sewn)
}

/// Вышивка на грудке с шапкой и на фартуке.
type Sewn<'a> = (Option<patch::Embroidery<'a>>, Option<patch::Stitch<'a>>);

/// Котик по готовой раскладке. `left` — лицом влево, `breath` — фаза дыхания.
fn paint(
    canvas: &mut Canvas,
    look: Look,
    (layout, limbs): (&Layout, &Limbs),
    (left, breath): (bool, f64),
    mood: &Mood,
    outfit: &Outfit,
    (stitch, apron): Sewn<'_>,
) -> Highlights {
    use Pattern::*;
    let hat = stitch.and_then(|s| {
        s.hat
            .filter(|p| p.iter().any(|&v| v != 0))
            .map(|cells| s.stitch(cells))
    });
    let outfit = &Outfit {
        hat: if hat.is_some() { None } else { outfit.hat },
        ..*outfit
    };
    let coat = look.coat();
    let pattern = coat.pattern;
    let mut brush = Brush {
        canvas,
        left,
        outline: OUTLINE,
    };
    let Coat {
        mut base,
        mut dark,
        mut light,
        mut iris,
        ..
    } = *coat;
    if let Some((tint, share)) = mood.tint {
        base = base.lerp(tint, share);
        dark = dark.lerp(tint, share * 0.6);
        light = light.lerp(tint, share * 0.6);
    }
    if mood.hurt > 0. {
        base = base.lerp(HURT, mood.hurt * 0.6);
        brush.outline = brush.outline.lerp(HURT_LINE, mood.hurt);
    }
    if let Some(lit) = mood.impostor {
        iris = if lit {
            DANGER.lightened(0.15)
        } else {
            DANGER.darkened(0.45)
        };
    }
    let shade = base.darkened(0.12);
    let points = |other| if pattern == Points { dark } else { other };
    let (head, body) = (layout.head, layout.torso.y);
    let pack = look.pack();

    let load = back(pack, layout.body);
    if pack == Pack::Cape {
        let hem = Rect::new(-7., layout.body + 3., 1., 6.);
        brush.part(&[load, hem], CAPE);
    }
    let tail = layout.tail;
    brush.part(
        &tail,
        if pattern == Spots {
            light
        } else {
            points(base)
        },
    );
    match pattern {
        Spots => brush.fill(&tail[2..], dark),
        Stripes => brush.fill(&[top_row(tail[1]), top_row(tail[2])], dark),
        Tuxedo => brush.fill(&tail[3..], light),
        Plain | Points | Stars => (),
    }
    let lifted = |brush: &mut Brush, limb: &Limb, fur: Rgba, mitten: Rgba| {
        brush.part(&limb.parts, fur);
        if outfit.mittens {
            brush.fill(&[limb.hand], mitten);
        } else {
            brush.fill(&[limb.pad], PINK);
        }
    };
    if let Some(far) = &limbs.far {
        for limb in far {
            lifted(&mut brush, limb, points(shade), MITTEN.darkened(0.2));
        }
    } else if let Some(arm) = layout.far_arm {
        brush.part(&[arm], points(shade));
        if outfit.mittens {
            let cuff = Rect::new(arm.x, arm.bottom() - 2., arm.w, 2.);
            brush.fill(&[cuff], MITTEN.darkened(0.2));
        }
    }
    if pack == Pack::Backpack {
        brush.part(&[load], BAG);
        brush.fill(&[top_row(load)], BAG_FLAP);
    }
    let paw = |brush: &mut Brush, paw: Rect, back: bool| {
        match pattern {
            // Пятно всегда на левой половине лапки, оно не отражается.
            Spots => {
                let x = if brush.left { paw.right() - 2. } else { paw.x };
                let spot = Rect { x, w: 2., ..paw };
                brush.fill(&[spot], if back { dark } else { light });
            }
            Tuxedo => brush.fill(&[paw], light),
            Points => brush.fill(&[paw], dark),
            Plain | Stripes | Stars => (),
        }
        if outfit.valenki && back {
            brush.fill(&[paw], VALENKI.darkened(0.2));
        } else if outfit.valenki {
            brush.fill(&[paw], VALENKI);
            brush.fill(&[top_row(paw)], VALENKI_TOP);
        }
    };
    brush.part(&[layout.back_leg], shade);
    paw(&mut brush, layout.back_paw, true);

    // Опущенная лапка за телом, вытянутая — поверх всего.
    let arm = |brush: &mut Brush| {
        let glove = layout.glove;
        brush.part(&[layout.arm, glove], points(base));
        if outfit.mittens {
            brush.fill(&[glove], MITTEN);
            brush.fill(&[top_row(glove)], MITTEN_CUFF);
        } else {
            let pad = Rect::new(glove.right() - 2., glove.bottom() - 1., 2., 1.);
            brush.fill(&[pad], PINK);
        }
    };
    if !layout.reaches && limbs.near.is_none() {
        arm(&mut brush);
    }
    brush.part(&[layout.torso], base);
    match pattern {
        Spots if !layout.shows_chest => (),
        Spots => brush.fill(&[Rect::new(0., body, 4., 2.)], dark),
        Stripes => {
            brush.fill(&[Rect::new(-1., body + 3., 3., 4.)], light);
            let sides = [
                Rect::new(-4., body + 2., 2., 1.),
                Rect::new(-4., body + 5., 2., 1.),
            ];
            brush.fill(&sides, dark);
        }
        Tuxedo => brush.fill(&[Rect::new(0., body, 3., 6.)], light),
        Stars => brush.fill(&[dot(-2., body + 3.), dot(1., body + 6.)], light),
        Plain | Points => (),
    }
    let mut highlights = Highlights::default();
    if let Some(chest) = stitch.and_then(|s| s.chest.map(|cells| s.stitch(cells))) {
        highlights.chest = Band::draw(&mut brush, chest, layout.torso, mood.hurt, breath);
    }
    if pack == Pack::Satchel {
        let strap = [0., 1., 2., 3., 4., 5.].map(|i| dot(2. - i, body + i));
        brush.fill(&strap, BAG);
        brush.part(&[load], BAG);
        brush.fill(&[top_row(load)], BAG_FLAP);
    }
    if layout.shows_chest {
        brush.fill(&[dot(1., body)], BELL);
    }
    if let Some(color) = outfit.apron {
        brush.apron(body, color);
        if let Some(cloth) = apron {
            cloth.draw_apron(
                layout.torso,
                brush.left,
                mood.hurt,
                breath,
                |rect, color| {
                    brush.canvas.rect(rect, color);
                },
            );
        }
    }
    brush.part(&[layout.front_leg], base);
    paw(&mut brush, layout.front_paw, false);

    let head_kind = look.head();
    if !matches!(outfit.hat, Some(Hat::Ushanka | Hat::Miner | Hat::Fire)) {
        let front = if pattern == Spots { dark } else { points(base) };
        brush.ears(head_kind, (head, layout.ear), points(base), front);
    }
    if head_kind == Head::Antennae {
        let stems = [-2., 1.].map(|x| Rect::new(x, head - 3., 1., 3.));
        let color = if pattern == Stripes {
            dark
        } else {
            base.darkened(0.25)
        };
        brush.part(&stems, color);
        let tips = [-3., 1.].map(|x| Rect::new(x, head - 5., 2., 2.));
        let tip = if mood.impostor.is_some() {
            ANTENNA_OFF
        } else {
            ANTENNA_TIP
        };
        brush.part(&tips, tip);
    }
    // Голова — квадрат со срезанными углами и мордочкой вперёд.
    let skull = [
        Rect::new(-6., head, 12., 11.),
        Rect::new(-7., head + 1., 14., 9.),
        Rect::new(7., head + 5., 1., 4.),
    ];
    brush.part(&skull, base);
    match pattern {
        Spots => {
            let brown = [
                Rect::new(-2., head, 5., 2.),
                Rect::new(3., head, 3., 2.),
                Rect::new(-7., head + 6., 3., 2.),
            ];
            brush.fill(&brown, dark);
            let beige = [
                Rect::new(-2., head, 4., 2.),
                Rect::new(3., head + 7., 2., 2.),
            ];
            brush.fill(&beige, light);
        }
        Stripes => {
            let bars = [
                Rect::new(-2., head, 1., 2.),
                Rect::new(0., head, 1., 3.),
                Rect::new(2., head, 1., 2.),
                Rect::new(-7., head + 6., 2., 1.),
                Rect::new(-7., head + 8., 2., 1.),
                Rect::new(3., head + 8., 2., 1.),
            ];
            brush.fill(&bars, dark);
        }
        Points => brush.fill(&[Rect::new(3., head + 5., 5., 5.)], dark),
        Tuxedo => brush.fill(&[Rect::new(3., head + 7., 5., 3.)], light),
        Stars => {
            let stars = [dot(-5., head + 1.), dot(3., head + 1.), dot(-6., head + 8.)];
            brush.fill(&stars, light);
        }
        Plain => (),
    }
    if pattern == Spots && outfit.hat.is_none() && hat.is_none() {
        brush.part(&[dot(-1., head - 1.), dot(1., head - 1.)], light);
    }
    let pupil = if mood.impostor.is_some() {
        DANGER.darkened(0.55)
    } else {
        EYE
    };
    for eye in eyes_under(head) {
        brush.fill(&[eye], pupil);
        brush.fill(&[Rect::new(eye.right() - 1., eye.y + 2., 1., 2.)], iris);
        brush.fill(&[dot(eye.x, eye.y)], Rgba::WHITE);
    }
    brush.fill(&[Rect::new(6., head + 6., 2., 1.)], PINK);
    brush.fill(&[mouth_under(head)], brush.outline);

    // Под шапкой края своего головного убора не видно, шарфик виден всегда.
    match look.wear() {
        Wear::Scarf => {
            let scarf = [
                Rect::new(-5., body - 1., 10., 2.),
                Rect::new(-6., body, 2., 4.),
            ];
            brush.part(&scarf, SCARF);
        }
        _ if outfit.hat.is_some() => (),
        Wear::Bow | Wear::Mushroom if hat.is_some() => (),
        Wear::Bow => {
            let bow = [
                Rect::new(-8., head - 3., 2., 2.),
                Rect::new(-5., head - 3., 2., 2.),
                dot(-6., head - 2.),
            ];
            brush.part(&bow, BOW);
        }
        Wear::Goggles if !outfit.goggles => brush.goggles(head, GOGGLE_STRAP, GOGGLE_LENS),
        Wear::Mushroom => brush.mushroom_hat(head),
        Wear::Goggles | Wear::Nothing => (),
    }
    brush.outfit(outfit, head);
    if let Some(hat) = hat {
        let frame = Rect::new(-4., head - 6., 8., 7.);
        // Контур вокруг каждой полоски идёт перед всей шапкой. Его ночь гасит.
        for run in hat.runs() {
            brush
                .canvas
                .rect(run.rect(frame, brush.left).grow(1.), brush.outline);
        }
        highlights.hat = Band::draw(&mut brush, hat, frame, mood.hurt, breath);
    }
    if let Some(near) = &limbs.near {
        for limb in near {
            lifted(&mut brush, limb, points(base), MITTEN);
        }
    } else if layout.reaches {
        arm(&mut brush);
    }
    highlights
}

fn dot(x: f32, y: f32) -> Rect {
    Rect::new(x, y, 1., 1.)
}

fn top_row(rect: Rect) -> Rect {
    Rect { h: 1., ..rect }
}

/// Части задаём лицом вправо, влево котик отражается целиком.
struct Brush<'a> {
    canvas: &'a mut Canvas,
    left: bool,
    outline: Rgba,
}

impl Brush<'_> {
    fn rect(&mut self, rect: Rect, color: Rgba) {
        let x = if self.left { -rect.right() } else { rect.x };
        self.canvas.rect(Rect { x, ..rect }, color);
    }

    fn fill(&mut self, rects: &[Rect], color: Rgba) {
        for &rect in rects {
            self.rect(rect, color);
        }
    }

    /// Контур в точку вокруг всех прямоугольников, потом заливка: выходит один силуэт.
    fn part(&mut self, rects: &[Rect], color: Rgba) {
        for &rect in rects {
            self.rect(rect.grow(1.), self.outline);
        }
        self.fill(rects, color);
    }

    /// То же, но у каждого прямоугольника свой цвет.
    fn patchwork(&mut self, parts: &[(Rect, Rgba)]) {
        for &(rect, _) in parts {
            self.rect(rect.grow(1.), self.outline);
        }
        for &(rect, color) in parts {
            self.rect(rect, color);
        }
    }

    /// `head` — верх головы, `low` — на сколько ниже ближнее ушко.
    fn ears(&mut self, kind: Head, (head, low): (f32, f32), back: Rgba, front: Rgba) {
        if kind == Head::Folded {
            let ear = |x, side, top| [Rect::new(x, top, 4., 1.), Rect::new(side, top, 1., 4.)];
            self.part(&ear(-7., -8., head - 1.), back);
            self.part(&ear(3., 7., head - 1. + low), front);
            return;
        }
        // Ступеньки к кончику. Пятая — кисточка.
        let steps = if kind == Head::Tufts { 5 } else { 4 };
        let widths = [5., 4., 3., 2., 1.];
        let far = [1., 2., 3., 4., 5.].map(|n| Rect::new(-7., head - n, 6. - n, 1.));
        let mut near = far;
        for (step, width) in near.iter_mut().zip(widths) {
            step.x = 7. - width;
            step.y += low;
        }
        self.part(&far[..steps], back);
        self.part(&near[..steps], front);
    }

    fn goggles(&mut self, head: f32, strap: Rgba, lens: Rgba) {
        self.part(&[Rect::new(-6., head + 1., 12., 1.)], strap);
        let glasses = [Rect::new(-3., head, 3., 2.), Rect::new(2., head, 3., 2.)];
        self.part(&glasses, lens);
    }

    fn mushroom_hat(&mut self, head: f32) {
        let dome = [
            Rect::new(-7., head - 2., 14., 2.),
            Rect::new(-5., head - 4., 10., 2.),
            Rect::new(-3., head - 5., 6., 1.),
        ];
        self.part(&dome, MUSHROOM);
        let spots = [
            Rect::new(-4., head - 3., 2., 1.),
            Rect::new(1., head - 4., 2., 1.),
            dot(4., head - 2.),
        ];
        self.fill(&spots, MUSHROOM_SPOT);
    }

    /// Нагрудник с лямками, юбочка с кармашком, пояс и бантик завязки за спиной.
    fn apron(&mut self, body: f32, color: Rgba) {
        let dark = color.darkened(0.28);
        self.part(&[Rect::new(-6., body + 4., 2., 2.)], dark);
        let cloth = [
            Rect::new(-1., body + 1., 5., 3.),
            Rect::new(-3., body + 4., 7., 6.),
        ];
        self.fill(&cloth, color);
        let trim = [
            Rect::new(-4., body + 4., 8., 1.),
            Rect::new(0., body + 6., 3., 2.),
            dot(-1., body),
            dot(3., body),
        ];
        self.fill(&trim, dark);
        let edge = Rect::new(-1., body + 1., 5., 1.);
        self.fill(&[edge], color.lightened(0.25));
    }

    fn outfit(&mut self, outfit: &Outfit, head: f32) {
        match outfit.hat {
            Some(Hat::Ushanka) => {
                self.patchwork(&[
                    (Rect::new(-5., head - 5., 10., 1.), FUR),
                    (Rect::new(-6., head - 4., 12., 3.), FUR),
                    (Rect::new(-7., head - 1., 14., 2.), FUR_TRIM),
                    (Rect::new(-7., head + 1., 3., 5.), FUR_TRIM),
                ]);
                let tufts = [
                    dot(-5., head - 1.),
                    dot(0., head),
                    dot(-6., head + 3.),
                    dot(-3., head - 3.),
                    dot(2., head - 4.),
                ];
                self.fill(&tufts, FUR_SHADE);
                self.fill(&[Rect::new(-6., head + 6., 1., 2.)], FUR);
                self.fill(&[Rect::new(3., head - 1., 2., 2.)], FISH_BADGE);
            }
            Some(Hat::Miner) => self.patchwork(&[
                (Rect::new(-1., head - 5., 2., 1.), MINER_SHADE),
                (Rect::new(-5., head - 4., 10., 2.), MINER),
                (Rect::new(-6., head - 2., 12., 2.), MINER),
                (Rect::new(-7., head, 15., 1.), MINER_SHADE),
                (Rect::new(5., head - 4., 2., 2.), LAMP),
            ]),
            Some(Hat::Fire) => {
                self.patchwork(&[
                    (Rect::new(-5., head - 4., 10., 2.), FIRE_HELMET),
                    (Rect::new(-6., head - 2., 12., 2.), FIRE_HELMET),
                    (Rect::new(-8., head - 1., 3., 7.), FIRE_SHADE),
                    (Rect::new(-6., head, 14., 1.), FIRE_SHADE),
                ]);
                self.fill(&[Rect::new(-6., head - 2., 12., 1.)], FIRE_STRIPE);
            }
            Some(Hat::Mushroom) => self.mushroom_hat(head),
            Some(Hat::Cap) => {
                self.patchwork(&[
                    (Rect::new(-4., head - 4., 8., 2.), CAP),
                    (Rect::new(-5., head - 2., 10., 2.), CAP),
                    (Rect::new(3., head, 6., 1.), CAP_SHADE),
                ]);
                self.fill(&[Rect::new(-1., head - 5., 2., 1.)], CAP_SHADE);
            }
            Some(Hat::Fir) => {
                let tiers = [
                    Rect::new(-4., head - 3., 8., 2.),
                    Rect::new(-3., head - 5., 6., 2.),
                    Rect::new(-2., head - 7., 4., 2.),
                    Rect::new(-1., head - 9., 2., 2.),
                ];
                self.part(&tiers, FIR);
                let edges = [
                    Rect::new(-4., head - 2., 8., 1.),
                    Rect::new(-3., head - 4., 6., 1.),
                    Rect::new(-2., head - 6., 4., 1.),
                ];
                self.fill(&edges, FIR_SHADE);
                self.fill(&[Rect::new(-1., head - 10., 2., 1.)], FIR_CONE);
            }
            None => (),
        }
        if outfit.goggles {
            self.goggles(head, SAND_STRAP, SAND_LENS);
        }
        if outfit.respirator {
            self.part(&[Rect::new(-6., head + 8., 9., 1.)], RESPIRATOR_SHADE);
            self.patchwork(&[
                (Rect::new(3., head + 7., 5., 3.), RESPIRATOR),
                (Rect::new(7., head + 6., 2., 4.), RESPIRATOR_SHADE),
            ]);
            self.fill(&[Rect::new(7., head + 8., 2., 1.)], BELL);
        }
    }
}
