//! Краски и наряд дома: чьи стены, какая крыша, что стоит у порога (`_palette`, `_dress_cabin`).
//! Чертёж от них не зависит: у наряда свои случайные числа от того же сида.

use super::{
    ledges::{plan_ladder, Ladder},
    DOOR,
};
use crate::{
    canvas::Rect,
    cat,
    catalog::Rgba,
    math::{round, Vec2},
    rng::Rng,
    terrain::Biome,
    worldgen::house::{Block, House, Kind, Roof, Window},
};
use alloc::vec::Vec;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Краски профессии: стены, швы кирпича, дверь и крыши на выбор (`STYLES`).
struct Paint {
    wall: Rgba,
    line: Rgba,
    door: Rgba,
    roofs: &'static [u32],
}

const fn paint([wall, line, door]: [u32; 3], roofs: &'static [u32]) -> Paint {
    Paint {
        wall: c(wall),
        line: c(line),
        door: c(door),
        roofs,
    }
}

const PAINTS: [Paint; 11] = [
    paint(
        [0xDCCDEA, 0xB89CD8, 0xB89CD8],
        &[0xA88CCB, 0x8E9AD8, 0xC78CB8],
    ),
    paint(
        [0xE3A07E, 0xB8634A, 0x7A4A34],
        &[0x8E4A3A, 0x5E5A66, 0xA0603A],
    ),
    paint([0xE6CCDA, 0xF2A7C8, 0xF7B8D6], &[0xFBC4DE]),
    paint(
        [0xD6F0E2, 0x9ED8BC, 0x5CB88A],
        &[0x6CC494, 0xE8A050, 0xD86A5A],
    ),
    paint([0xB5E61D, 0x22B14C, 0x22B14C], &[0x8CF0E0, 0xB8A0F8]),
    paint([0x8A7E8E, 0x6A5E6E, 0x6A4A3A], &[0x5D4A68]),
    paint([0x56669A, 0x3A4A7A, 0x2A365C], &[0x8A9AD0, 0xB0A0E0]),
    paint(
        [0xF2E2C4, 0xD8B88E, 0x4A6EA0],
        &[0x5E8EC8, 0xD86A5A, 0x6CC494],
    ),
    paint(
        [0xC8E0F0, 0x94B8D4, 0xC07A30],
        &[0xE8A050, 0xA88CCB, 0x8E4A3A],
    ),
    paint(
        [0xF4C8C8, 0xD89A9A, 0x6A3E5A],
        &[0x8E5A7A, 0x5E6B78, 0x6CC494],
    ),
    paint([0xF6E6C0, 0xD8B878, 0x8E5A34], &[0xC0603A]),
];

/// Из каких цветов выбирают крышу дома этого стиля в этом краю.
pub(crate) fn roofs(style: u8, biome: Biome) -> &'static [u32] {
    const HERO: u8 = 2;
    match biome {
        Biome::Mushroom => &[0xE0483E, 0xA880E0, 0xF2A03A],
        Biome::Mountains if style != HERO => &[0x5E6B78, 0x4E5A6A, 0x6E5A50],
        Biome::Hell if style != HERO => &[0x6A5A5E, 0x7A5040, 0x4E4A56],
        Biome::Bones if style != HERO => &[0xB0704A, 0x9A6040, 0xC08A5A],
        _ => PAINTS[usize::from(style)].roofs,
    }
}

/// Материал, фактуру которого берут у тайлов мира (`PixelCanvas.material`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Fabric {
    Brick,
    Plank,
    Shingle,
    Panel,
    Leaf,
    Stalk,
    Stone,
    /// Брёвна сруба, их рисуют сами.
    Logs,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Season {
    Summer,
    Winter,
    /// Горы: снег на крыше, а плюща и сосулек нет.
    Alpine,
}

/// Чем крыта крыша сруба.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Roofing {
    Boards,
    Scales,
    Slate,
    Sod,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Door {
    Plank,
    Painted,
    Window,
    Iron,
    Star,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Ridge {
    Cat,
    Vane,
}

/// Пристройка по ремеслу хозяина.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Wing {
    Forge,
    Greenhouse,
}

/// Вещь у стены: по ней видно, кто тут живёт.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Prop {
    Bench,
    Yarn,
    Lantern,
    Pots,
    Anvil,
    Barrel,
    Coal,
    Horseshoe,
    Mailbox,
    Ball,
    Can,
    Pumpkin,
    Crate,
    Sled,
    Skis,
    Shovel,
    Woodstack,
    Scope,
}

impl Prop {
    fn size(self) -> (f32, f32) {
        match self {
            Self::Bench => (22., 12.),
            Self::Yarn => (12., 11.),
            Self::Lantern => (5., 10.),
            Self::Pots => (21., 12.),
            Self::Anvil => (17., 13.),
            Self::Barrel => (13., 15.),
            Self::Coal => (14., 6.),
            Self::Horseshoe => (9., 30.),
            Self::Mailbox => (12., 19.),
            Self::Ball => (7., 7.),
            Self::Can => (12., 8.),
            Self::Pumpkin => (9., 8.),
            Self::Crate => (13., 12.),
            Self::Sled => (20., 7.),
            Self::Skis => (8., 26.),
            Self::Shovel => (6., 24.),
            Self::Woodstack => (17., 11.),
            Self::Scope => (15., 20.),
        }
    }
}

/// Из чего собирают наряд сруба этого хозяина (`CABIN_LOOKS`).
struct Habit {
    woods: &'static [u32],
    /// Пусто — крыша остаётся цвета профессии.
    roofs: &'static [u32],
    roofing: Roofing,
    trim: u32,
    doors: &'static [Door],
    props: &'static [Prop],
    winter_props: &'static [Prop],
    porch: f64,
    balcony: f64,
    ridges: &'static [Option<Ridge>],
}

fn habit(kind: Kind) -> Habit {
    use Prop::*;
    match kind {
        Kind::Elder => Habit {
            woods: &[0x6E4A3A, 0x7A6258, 0x84563C],
            roofs: &[0x6B4A7A, 0x5A4C82, 0x7C4A66],
            roofing: Roofing::Scales,
            trim: 0xC9AEE6,
            doors: &[Door::Window, Door::Painted],
            props: &[Bench, Yarn, Lantern, Pots],
            winter_props: &[Bench, Lantern, Sled, Woodstack],
            porch: 0.75,
            balcony: 0.7,
            ridges: &[Some(Ridge::Vane), Some(Ridge::Vane), Some(Ridge::Cat)],
        },
        Kind::Smith => Habit {
            woods: &[0x8E5238, 0x6A4636, 0x9A5E40],
            roofs: &[0x585A64, 0x4C505E, 0x66606C],
            roofing: Roofing::Slate,
            trim: 0xD8603E,
            doors: &[Door::Iron],
            props: &[Anvil, Barrel, Coal, Horseshoe],
            winter_props: &[Anvil, Barrel, Coal, Horseshoe],
            porch: 0.,
            balcony: 0.3,
            ridges: &[None],
        },
        Kind::Garden => Habit {
            woods: &[0xB08A5A, 0xA9743F, 0xBC9466],
            roofs: &[0x5E8A3E, 0x4E7C4E, 0x74903A],
            roofing: Roofing::Sod,
            trim: 0xA6E0BC,
            doors: &[Door::Painted, Door::Window],
            props: &[Pots, Can, Pumpkin, Crate],
            winter_props: &[Crate, Sled, Shovel, Woodstack],
            porch: 0.5,
            balcony: 0.4,
            ridges: &[Some(Ridge::Cat), None, None],
        },
        Kind::Stars => Habit {
            woods: &[0x6E6478, 0x7A6C72],
            roofs: &[],
            roofing: Roofing::Boards,
            trim: 0x9FB0E8,
            doors: &[Door::Star],
            props: &[Scope, Lantern],
            winter_props: &[Scope, Lantern],
            porch: 0.,
            balcony: 0.,
            ridges: &[None],
        },
        _ => Habit {
            woods: &[0x8A5636],
            roofs: &[0x5A3624, 0x6A3A2A],
            roofing: Roofing::Boards,
            trim: 0xF2A7C8,
            doors: &[Door::Plank],
            props: &[Mailbox, Ball, Pots],
            winter_props: &[Mailbox, Sled, Skis],
            porch: 0.,
            balcony: 0.,
            ridges: &[Some(Ridge::Cat), Some(Ridge::Cat), None],
        },
    }
}

/// Краски дома, которые видно и изнутри.
pub(crate) struct Inside {
    pub wall: Rgba,
    /// Швы кирпича.
    pub line: Rgba,
    pub roof: Rgba,
    pub door: Rgba,
    /// Рамы сруба. У прочих домов они тёмные, и сами стены не из брёвен.
    pub bar: Option<Rgba>,
}

impl Inside {
    pub fn new(house: &House, biome: Biome) -> Self {
        let look = Look::new(house, biome);
        Self {
            wall: look.wall,
            line: look.line,
            roof: look.roof,
            door: look.door,
            bar: look.cabin.as_ref().map(Cabin::bar),
        }
    }
}

pub(super) struct Look {
    pub biome: Biome,
    pub wall: Rgba,
    /// Швы кирпича. Снаружи их рисует фактура, а внутри они видны.
    line: Rgba,
    pub fabric: Fabric,
    pub roof: Rgba,
    pub door: Rgba,
    pub window: Rgba,
    /// Наряд сруба, у прочих домов его нет.
    pub cabin: Option<Cabin>,
    pub kitten: Option<Kitten>,
    pub ladder: Option<Ladder>,
}

pub(super) struct Cabin {
    pub season: Season,
    pub roofing: Roofing,
    /// Краска наличников, ставен и рам.
    pub trim: Rgba,
    pub door: Door,
    pub porch: bool,
    pub balcony: bool,
    pub ridge: Option<Ridge>,
    pub wing: Option<Wing>,
    pub shutters: Vec<Rect>,
    /// Вещь и её левый край.
    pub props: Vec<(Prop, i32)>,
}

impl Cabin {
    /// Перекрестье рамы и подоконник темнее наличника.
    pub fn bar(&self) -> Rgba {
        self.trim.darkened(0.42)
    }
}

/// Котёнок в окне городского дома.
pub(super) struct Kitten {
    pub window: usize,
    pub coat: cat::Look,
    /// Сидит в правом нижнем стекле, а не в левом.
    pub on_right: bool,
}

/// Случайные числа наряда, у каждой затеи свои (`_look_rng`).
pub(super) fn dice(seed: i64, salt: i64) -> Rng {
    Rng::new(seed ^ 0x4C4F_4F4B ^ (salt * 0x9E37_79B1))
}

fn choose<T: Copy>(rng: &mut Rng, list: &[T]) -> T {
    list[rng.int(0, list.len() as i32 - 1) as usize]
}

impl Look {
    pub fn new(house: &House, biome: Biome) -> Self {
        let mut rng = Rng::new(house.seed);
        let roof = choose(&mut rng, roofs(house.style, biome));
        let paint = &PAINTS[usize::from(house.style)];
        let mut look = Self {
            biome,
            wall: paint.wall,
            line: paint.line,
            fabric: match house.kind {
                Kind::Garden => Fabric::Plank,
                Kind::Alien | Kind::Stars => Fabric::Panel,
                Kind::Scout => Fabric::Stone,
                _ => Fabric::Brick,
            },
            roof: c(roof),
            door: paint.door,
            window: c(if biome == Biome::Hell {
                0xFFB060
            } else {
                0xFFE9A0
            }),
            cabin: None,
            kitten: None,
            ladder: None,
        };
        if house.kind != Kind::Hero {
            look.wall = look.wall.toned(rng.between(-0.07, 0.07));
        }
        if house.is_cabin(biome) {
            look.dress(house);
        } else if house.kind != Kind::Scout {
            look.blend_in(house.kind);
        }
        if house.kind == Kind::Town {
            look.kitten = kitten(house);
        }
        look.ladder = plan_ladder(house, &look);
        look
    }

    /// Стены сдвигаются к цвету края, у дома героя вдвое меньше (`BIOME_LOOK`).
    fn blend_in(&mut self, kind: Kind) {
        let (tint, share, fabric) = match self.biome {
            Biome::Snow => (0xA8724A, 0.55, Fabric::Plank),
            Biome::Mountains => (0x9C9AA6, 0.55, Fabric::Stone),
            Biome::Hell => (0x4E3038, 0.65, Fabric::Stone),
            Biome::Mushroom => (0xF4EBCF, 0.5, Fabric::Stalk),
            Biome::Bones => (0xD8B88A, 0.6, Fabric::Stone),
            _ => return,
        };
        if kind != Kind::Alien {
            self.fabric = fabric;
        }
        let share = if kind == Kind::Hero {
            share * 0.5
        } else {
            share
        };
        self.wall = self.wall.lerp(c(tint), share);
        self.line = self.line.lerp(c(tint).darkened(0.2), share);
    }

    /// Наряд сруба: краски, крыльцо, балкон, флюгер, ставни и вещи у стены.
    fn dress(&mut self, house: &House) {
        let habit = habit(house.kind);
        let mut rng = dice(house.seed, 0);
        self.wall = c(choose(&mut rng, habit.woods));
        self.line = self.wall.darkened(0.3);
        self.fabric = Fabric::Logs;
        if !habit.roofs.is_empty() {
            self.roof = c(choose(&mut rng, habit.roofs));
        }
        let trim = c(habit.trim);
        let door = choose(&mut rng, habit.doors);
        self.door = match door {
            Door::Painted | Door::Star => trim.darkened(0.38),
            _ => c(0x56331F),
        };

        let mut rng = dice(house.seed, 1);
        let (top, ground) = (house.top(), house.ground());
        let porch = rng.chance(habit.porch);
        let is_flush = top != ground && ground.roof == Roof::None;
        let balcony = is_flush && rng.chance(habit.balcony);
        let ridge = choose(&mut rng, habit.ridges);
        let is_steep = matches!(top.roof, Roof::Gable | Roof::Steep) && top.rise > 26.;
        let mut cabin = Cabin {
            season: match self.biome {
                Biome::Snow => Season::Winter,
                Biome::Mountains => Season::Alpine,
                _ => Season::Summer,
            },
            roofing: habit.roofing,
            trim,
            door,
            porch,
            balcony,
            ridge: ridge.filter(|_| is_steep),
            wing: house.wing().and(match house.kind {
                Kind::Smith => Some(Wing::Forge),
                Kind::Garden => Some(Wing::Greenhouse),
                _ => None,
            }),
            shutters: Vec::new(),
            props: Vec::new(),
        };
        let busy = busy(house, &cabin);
        cabin.shutters = shutters(house, &cabin, &busy, &mut rng);
        cabin.props = props(house, &cabin, &habit, &busy, &mut rng);
        self.cabin = Some(cabin);
    }

    pub fn season(&self) -> Option<Season> {
        self.cabin.as_ref().map(|cabin| cabin.season)
    }

    /// Окно в пристройке, которую рисуют по-своему.
    pub fn hides(&self, house: &House, window: &Window) -> bool {
        self.cabin
            .as_ref()
            .is_some_and(|cabin| hides(house, cabin, window))
    }

    /// На скатах лежит снег.
    pub fn is_snowy(&self) -> bool {
        self.biome == Biome::Snow || self.season() == Some(Season::Alpine)
    }

    /// Толщина полосы крыши: у сруба тоньше.
    pub fn thickness(&self) -> f64 {
        if self.cabin.is_some() {
            12.
        } else {
            16.
        }
    }

    /// Железо городских балкончиков: краска крыши, только темнее.
    pub fn iron(&self) -> Rgba {
        self.roof.darkened(0.35)
    }

    /// Фактура крыши.
    pub fn shingles(&self) -> Fabric {
        match &self.cabin {
            Some(cabin) => match cabin.roofing {
                Roofing::Sod => Fabric::Leaf,
                Roofing::Slate => Fabric::Panel,
                _ => Fabric::Shingle,
            },
            None if self.biome == Biome::Hell => Fabric::Panel,
            None => Fabric::Shingle,
        }
    }
}

/// Арочное окно сруба на 4 точки выше места, которое ему отвёл чертёж.
pub(super) fn arch(window: &Window) -> Rect {
    let size = window.size as f32;
    Rect::new(window.x, window.y - 4., size, size + 4.)
}

/// Рамка круглого окна с полями.
fn around(window: &Window, margin: f32) -> Rect {
    let reach = window.size as f32 + margin;
    Rect::new(window.x - reach, window.y - reach, reach * 2., reach * 2.)
}

fn hides(house: &House, cabin: &Cabin, window: &Window) -> bool {
    let half = if window.round { 0. } else { window.size * 0.5 };
    let x = f64::from(window.x) + half;
    let wing = house.wing().filter(|_| cabin.wing.is_some());
    wing.is_some_and(|wing| (wing.left()..=wing.left() + wing.width()).contains(&x))
}

/// Что занято на фасаде: окна, дверь с крыльцом, ящики с цветами и табличка кузнеца.
fn busy(house: &House, cabin: &Cabin) -> Vec<Rect> {
    let shown = house.windows.iter().filter(|w| !hides(house, cabin, w));
    let mut list: Vec<Rect> = shown
        .map(|window| {
            if window.round {
                around(window, 3.)
            } else {
                arch(window).grow(3.)
            }
        })
        .collect();
    let margin = if cabin.porch { 9. } else { 3. };
    let (left, height) = (house.door as f32, house.door_height() as f32);
    list.push(Rect::new(
        left - margin,
        -height - 14.,
        DOOR as f32 + margin * 2.,
        height + 14.,
    ));
    let boxes = house.flower_boxes.iter();
    list.extend(boxes.map(|&(x, y, w)| Rect::new(x, y, w as f32, 7.).grow(1.)));
    if house.kind == Kind::Smith {
        let at = anvil_sign(house, true);
        list.push(Rect::new(at.x - 9., at.y - 7., 18., 12.).grow(1.));
    }
    list
}

/// Где висит табличка кузнеца: справа от двери, а если там край стены или окно — слева.
/// У сруба без места по бокам — над дверью.
pub(super) fn anvil_sign(house: &House, is_cabin: bool) -> Vec2 {
    let wall = house.ground().area();
    let (right, left) = (house.door + DOOR + 14., house.door - 14.);
    if !is_cabin {
        let fits = right <= f64::from(wall.right()) - 12.;
        return Vec2::new(if fits { right } else { left }, -40.);
    }
    let is_free = |x: f64| {
        let sign = Rect::new(x as f32 - 10., -48., 20., 14.);
        let mut frames = house.windows.iter().map(|window| {
            if window.round {
                around(window, 2.)
            } else {
                arch(window).grow(2.)
            }
        });
        sign.x >= wall.x + 2.
            && sign.right() <= wall.right() - 2.
            && !frames.any(|frame| frame.intersects(sign))
    };
    match [right, left].into_iter().find(|&x| is_free(x)) {
        Some(x) => Vec2::new(x, -40.),
        None => Vec2::new(house.door + DOOR * 0.5, -house.door_height() - 10.),
    }
}

/// Ставни у арочных окон, где сбоку есть место.
fn shutters(house: &House, cabin: &Cabin, busy: &[Rect], rng: &mut Rng) -> Vec<Rect> {
    let mut list = Vec::new();
    if !rng.chance(0.8) {
        return list;
    }
    for window in &house.windows {
        if window.round || hides(house, cabin, window) {
            continue;
        }
        let frame = arch(window);
        let (middle, sill) = (frame.x + frame.w * 0.5, frame.bottom() - 2.);
        let areas = house.blocks.iter().map(Block::area);
        let Some(wall) = areas.clone().find(|area| area.contains(middle, sill)) else {
            continue;
        };
        for x in [frame.x - 9., frame.right() + 3.] {
            let shutter = Rect::new(x, frame.y + 6., 6., frame.h - 6.);
            let fits = x >= wall.x + 2. && shutter.right() <= wall.right() - 2.;
            let meets = |other: &&Rect| other.intersects(shutter.grow(1.));
            if fits
                && !busy
                    .iter()
                    .filter(meets)
                    .any(|other| !other.encloses(frame))
            {
                list.push(shutter);
            }
        }
    }
    list
}

/// От одной до трёх вещей у стен первого этажа, каждая на своём месте.
fn props(
    house: &House,
    cabin: &Cabin,
    habit: &Habit,
    busy: &[Rect],
    rng: &mut Rng,
) -> Vec<(Prop, i32)> {
    let mut names = match cabin.season {
        Season::Summer => habit.props,
        _ => habit.winter_props,
    }
    .to_vec();
    rng.shuffle(&mut names);
    let wanted = rng.int(1, 3) as usize;
    let mut placed = Vec::new();
    let mut taken: Vec<Rect> = Vec::new();
    for prop in names {
        if placed.len() == wanted {
            break;
        }
        let (w, h) = prop.size();
        let mut spots = Vec::new();
        for block in &house.blocks {
            if block.rows.0 != 0 || block.wing && cabin.wing.is_some() {
                continue;
            }
            let wall = block.area();
            let mut x = wall.x + 4.;
            while x + w <= wall.right() - 4. {
                let place = Rect::new(x, -h, w, h);
                let clear = |list: &[Rect], gap: f32| {
                    let place = place.grow(gap);
                    !list.iter().any(|other| other.intersects(place))
                };
                if clear(busy, 1.) && clear(&taken, 3.) {
                    spots.push(x);
                }
                x += 3.;
            }
        }
        if spots.is_empty() {
            continue;
        }
        let x = choose(rng, &spots);
        placed.push((prop, round(x.into())));
        taken.push(Rect::new(x, -h, w, h));
    }
    placed
}

/// Котёнок сидит в окне верхнего этажа, где его не закроют перила балкончика.
fn kitten(house: &House) -> Option<Kitten> {
    let mut rng = Rng::new(house.seed ^ 0x5349_4C4C);
    if !rng.chance(0.45) {
        return None;
    }
    let is_railed = |glass: Rect| {
        let mut rails = house.balconies.iter();
        rails.any(|&(x, y)| Rect::new(x, y, 34., 10.).intersects(glass))
    };
    let free: Vec<usize> = (0..house.windows.len())
        .filter(|&i| {
            let window = &house.windows[i];
            let size = window.size as f32;
            let glass = Rect::new(window.x, window.y, size, size);
            !window.round && window.y <= -64. && !is_railed(glass)
        })
        .collect();
    if free.is_empty() {
        return None;
    }
    Some(Kitten {
        window: choose(&mut rng, &free),
        coat: cat::Look::random(&mut rng),
        on_right: rng.int(0, 1) == 1,
    })
}
