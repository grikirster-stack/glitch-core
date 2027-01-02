//! Вид в телескоп: в круглой линзе Мурра, маршрут котолёта, звёзды ночью и облачка днём
//! (scripts/ui/telescope_view.gd). Планету печёт [`crate::globe`], а где стоит линза и что под ней
//! написано, решает клиент.

pub mod answer;
pub mod answer_sky;
pub mod clearing;
pub mod ears;
pub mod meeting;
pub mod naming;
pub mod stars;

use crate::{
    art::pal::BEAM,
    canvas::{Canvas, Rect},
    catalog::Rgba,
    globe::{self, land_at, Sight, LAND},
    math::{cos, floor, round, sin, sqrt, Vec2},
    pixels::Image,
    rng::Rng,
    terrain::Biome,
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::{PI, TAU};
use ears::Flick;
use stars::{Speck, CLEW_SIZE, SEATS};

const NIGHT: [Rgba; 2] = [Rgba::opaque(0x0B0E24), Rgba::opaque(0x23285A)];
const DAY: [Rgba; 2] = [Rgba::opaque(0x6FA8E0), Rgba::opaque(0xCFE6F7)];
const FRAME: Rgba = Rgba::opaque(0x2A1E24);
const BRASS: Rgba = Rgba::opaque(0xC89A4A);
const BRASS_HI: Rgba = Rgba::opaque(0xF0C878);
const ROUTE: Rgba = Rgba::rgb(1.0, 0.9, 0.55);
const POLE: Rgba = Rgba::rgb(0.96, 0.93, 0.85);
const FLAG: Rgba = Rgba::opaque(0xE8483A);
/// Радиус Мурры и на сколько её середина ниже середины линзы, в радиусах линзы: сверху место ушкам.
const GLOBE: f64 = 0.76;
const SINK: f64 = 0.05;
/// На вдохе верхний бок поднимается на столько радиусов планеты, вдох и выдох — столько секунд.
const BREATH: f64 = 0.035;
const BREATH_TIME: f64 = 5.0;
/// Пустое место в небе и круг из семи звёзд вокруг него. Места идут по гамме мяу-пианино
/// (`Herbarium.ORDER`): каким светом горит голос того, кто там стоит.
const GAP: Vec2 = Vec2 {
    x: -0.876,
    y: 0.123,
};
const GAP_RADIUS: f64 = 0.075;
const VOICES: [usize; 7] = [1, 2, 4, 3, 6, 5, 7];
/// Новый мир в пустом месте: радиус в радиусах линзы и знак вопроса из точек. Посадили там семечко —
/// вместо знака тюльпан.
const NEWBORN: f64 = 0.035;
const ASK: [(f64, f64); 5] = [(0.0, 0.0), (1.0, 0.0), (2.0, 1.0), (1.0, 2.0), (1.0, 4.0)];
const STEM: [(f64, f64); 3] = [(2.0, 3.0), (3.0, 3.0), (2.0, 4.0)];
const PETALS: [(f64, f64); 10] = [
    (0.0, 0.0),
    (2.0, 0.0),
    (4.0, 0.0),
    (0.0, 1.0),
    (1.0, 1.0),
    (3.0, 1.0),
    (4.0, 1.0),
    (1.0, 2.0),
    (2.0, 2.0),
    (3.0, 2.0),
];
const HEART: [(f64, f64); 1] = [(2.0, 1.0)];
const STEM_TONE: Rgba = Rgba::opaque(0x7ECB59);
const HEART_TONE: Rgba = Rgba::opaque(0xFFE7A0);
/// Ободок звёздочки (`StarEchoArt.INK`).
const INK: Rgba = Rgba::opaque(0x1E2440);
/// Радиус звезды в радиусах линзы, сколько у неё лучей и какая она, пока имени нет.
const STAR: f64 = 0.42;
const RAYS: i32 = 8;
const NAMELESS: Rgba = Rgba::opaque(0xF2D9A0);
/// Огонёк в серединке стучит: когда вспыхивает, на сколько секунд, и через сколько всё сначала.
const KNOCKS: [(f64, f64); 3] = [(0.0, 0.18), (0.3, 0.18), (0.6, 0.5)];
const KNOCK_EVERY: f64 = 3.0;
/// Столько секунд падает звезда.
const FALL: f64 = 0.9;
/// Первой ждут столько секунд, а каждой следующей — от и до.
const FIRST: f64 = 1.6;
const NEXT: [f32; 2] = [4.0, 7.0];

/// Место линзы в кадре.
#[derive(Clone, Copy, Debug)]
pub struct Lens {
    pub center: Vec2,
    pub radius: f64,
}

/// Падающая звезда: откуда, куда — в радиусах линзы — и сколько секунд она уже летит.
#[derive(Clone, Copy, Debug)]
pub struct Shot {
    pub from: Vec2,
    pub to: Vec2,
    pub age: f64,
}

/// Кто следит за небом, пока смотрят в телескоп: ночью в нём падают звёзды.
pub struct Falls {
    wait: f64,
    shot: Option<Shot>,
    dice: Rng,
}

impl Falls {
    pub fn new(seed: i64) -> Self {
        Self {
            wait: FIRST,
            shot: None,
            dice: Rng::new(seed),
        }
    }

    /// Первая звезда подождёт столько секунд.
    pub fn hold(&mut self, seconds: f64) {
        self.wait = seconds;
    }

    /// Реплика в линзе не ускоряет уже запланированную звезду.
    pub fn wait_at_least(&mut self, seconds: f64) {
        self.wait = self.wait.max(seconds);
    }

    /// Звезда, которая сейчас летит.
    pub fn shot(&self) -> Option<Shot> {
        self.shot
    }

    /// Прошло столько секунд. `true` — сорвалась новая звезда.
    pub fn step(&mut self, seconds: f64, is_night: bool) -> bool {
        if is_night {
            self.wait -= seconds;
        }
        let falls = is_night && self.wait <= 0.0 && self.shot.is_none();
        if falls {
            let mut roll = |[low, high]: [f32; 2]| self.dice.range(low, high);
            self.wait = roll(NEXT).into();
            let [x, y] = [[-0.7, 0.2], [-0.8, -0.4]].map(&mut roll);
            let from = Vec2 { x, y };
            let [x, y] = [[0.4, 0.7], [0.15, 0.35]].map(&mut roll);
            let to = from + Vec2 { x, y };
            self.shot = Some(Shot { from, to, age: 0.0 });
        }
        if let Some(shot) = &mut self.shot {
            shot.age += seconds;
        }
        self.shot = self.shot.filter(|shot| shot.age < FALL);
        falls
    }
}

/// Что рассказали о Мурре письма Первой семёрки: она дышит, внутри мигает огонёк, она кошка.
#[derive(Clone, Copy, Debug, Default)]
pub struct News {
    pub breathes: bool,
    pub knocks: bool,
    pub is_cat: bool,
}

/// Кто из Первой семёрки отозвался на сигнал ядра (scripts/world/roll_call.gd).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Choir {
    /// Бит на каждого, по местам в кругу. Первое — наверху, дальше по часовой стрелке.
    pub voices: u8,
    /// Отозвались все, и котёнок запел сам: каким светом горит его голос.
    pub newborn: Option<u8>,
    /// В новом мире посадили семечко: каким светом горит цветок.
    pub planted: Option<u8>,
}

/// Новый мир на карте полётов: он там с тех пор, как в нём посадили семечко.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Cradle {
    /// Котолёт стоит там.
    pub is_here: bool,
    /// На него сейчас смотрят.
    pub is_chosen: bool,
    /// Туда полетит котолёт.
    pub is_target: bool,
}

/// Звезда в линзе вместо Мурры.
#[derive(Clone, Copy, Debug)]
pub struct Beacon {
    /// Цвет первого слога её имени. Ноль — имени ещё нет.
    pub color: u8,
    /// Как ярко мигает огонёк в её серединке: от нуля до единицы.
    pub light: f64,
}

impl Beacon {
    fn tone(self) -> Rgba {
        if self.color == 0 {
            NAMELESS
        } else {
            BEAM[usize::from(self.color)]
        }
    }
}

/// Что видно в линзе. Списки — по порядку [`Biome::ALL`].
#[derive(Clone, Copy, Debug)]
pub struct View {
    /// Часы рисунка.
    pub time: f64,
    pub is_night: bool,
    /// Край, где стоит котолёт. `None` — он у звезды или в новом мире.
    pub here: Option<Biome>,
    pub target: Option<Biome>,
    /// Край, который разглядывают.
    pub chosen: Option<Biome>,
    /// Или звезда.
    pub star: Option<Beacon>,
    /// Звёзды вокруг Мурры, у каждой своё место. Днём их не видно.
    pub specks: [Option<Speck>; SEATS],
    /// Где уже были, что можно разглядеть и куда летают.
    pub visited: [bool; 8],
    pub known: [bool; 8],
    pub open: [bool; 8],
    pub news: News,
    pub choir: Choir,
    /// Дорога в новый мир. `None` — её ещё нет.
    pub cradle: Option<Cradle>,
    /// Меньше мерцания: огонёк горит ровно.
    pub is_calm: bool,
    pub shot: Option<Shot>,
    /// Ушко Мурры дрогнуло.
    pub flick: Option<Flick>,
}

/// Телескоп помнит своё небо и последние картинки планеты и звезды: печь их каждый кадр незачем.
pub struct Telescope {
    /// Место в радиусах линзы и яркость.
    stars: Vec<(Vec2, f64)>,
    /// Планета такого радиуса и что на ней видно, а картинок три: ушки стоят, дрогнуло левое, дрогнуло правое.
    globe: Option<(f64, Sight, [Option<Rc<Image>>; 3])>,
    beacon: BeaconArt,
    /// Мурра издалека и её радиус в точках.
    clew: Option<(i32, Rc<Image>)>,
}

impl Default for Telescope {
    fn default() -> Self {
        let mut dice = Rng::new(4242);
        let scattered = (0..140).map(|_| {
            let (x, y) = (dice.range(-1.0, 1.0), dice.range(-1.0, 1.0));
            (Vec2 { x, y }, dice.between(0.3, 1.0))
        });
        let mut stars: Vec<_> = scattered.collect();
        stars.retain(|(at, _)| at.distance_to(GAP) > GAP_RADIUS * 1.5);
        let ring = (0..VOICES.len()).map(|i| (GAP + seat(i) * GAP_RADIUS, f64::from(0.95_f32)));
        stars.extend(ring);
        Self {
            stars,
            globe: None,
            beacon: BeaconArt::default(),
            clew: None,
        }
    }
}

/// Планета в линзе: где её серединка, радиус и на сколько точек поднят верхний бок.
#[derive(Clone, Copy)]
struct Globe {
    center: Vec2,
    radius: f64,
    breath: f64,
}

impl Globe {
    fn new(lens: Lens, time: f64, news: News) -> Self {
        let radius = f64::from(round(lens.radius * GLOBE));
        let breath = if news.breathes {
            let share = 0.5 - 0.5 * cos(time / BREATH_TIME * TAU);
            round(radius * BREATH * share)
        } else {
            0
        };
        Self {
            center: lens.center.offset(0.0, lens.radius * SINK).rounded(),
            radius,
            breath: breath.into(),
        }
    }

    /// Середина края. Верхние поднимаются вместе с боком.
    fn land(&self, i: usize) -> Vec2 {
        let at = land_at(i);
        let up = if at.y < 0.0 { self.breath } else { 0.0 };
        (self.center + at * self.radius).rounded().offset(0.0, -up)
    }

    /// Радиус пятна.
    fn spot(&self) -> f64 {
        round(self.radius * LAND).into()
    }
}

fn number(land: Biome) -> usize {
    land as usize
}

/// Где в кругу стоит это место.
pub fn seat(i: usize) -> Vec2 {
    Vec2::from_angle(TAU * i as f64 / VOICES.len() as f64 - PI * 0.5)
}

/// Круг семерых слева от Мурры можно коснуться, если под ним нет другого края.
pub fn in_choir(lens: Lens, at: Vec2) -> bool {
    at.distance_to(lens.center + GAP * lens.radius) <= (GAP_RADIUS * lens.radius + 6.).max(21.)
}

/// Прямоугольник из чисел GDScript.
fn area(x: f64, y: f64, w: f64, h: f64) -> Rect {
    let [x, y, w, h] = [x, y, w, h].map(|side| side as f32);
    Rect::new(x, y, w, h)
}

/// Край под пальцем: ближний, если он не дальше шести точек от пятна.
pub fn land_near(lens: Lens, view: &View, at: Vec2) -> Option<Biome> {
    let (land, away) = nearest_land(lens, view, at);
    (away < 1.0).then_some(land)
}

/// Ближний край и далеко ли до него: ближе единицы — палец попал.
fn nearest_land(lens: Lens, view: &View, at: Vec2) -> (Biome, f64) {
    let globe = Globe::new(lens, view.time, view.news);
    let away = |i: usize| globe.land(i).distance_to(at) / (globe.spot() + 6.0);
    let near = (0..8).map(|i| (Biome::ALL[i], away(i)));
    let nearest = near.min_by(|(_, a), (_, b)| a.total_cmp(b));
    nearest.unwrap_or((Biome::Meadow, f64::INFINITY))
}

impl Telescope {
    pub fn draw(&mut self, canvas: &mut Canvas, lens: Lens, view: &View) {
        let globe = Globe::new(lens, view.time, view.news);
        self.sky(canvas, lens, view);
        stars::draw(canvas, lens, view);
        if let Some(star) = view.star {
            self.murra(canvas, lens);
            let still = if view.is_calm { 0.0 } else { view.time };
            let radius = lens.radius * STAR;
            // Днём её едва видно.
            let share = if view.is_night { 1.0 } else { 0.35 };
            canvas.faded(share, |canvas| {
                self.beacon.draw(canvas, lens.center, radius, star, still);
            });
        } else {
            self.planet(canvas, globe, view);
            route(canvas, globe, view);
            markers(canvas, globe, view);
            ears::hearts(canvas, globe, view);
        }
        if let Some(cradle) = view.cradle {
            newborn_marks(canvas, lens, globe, view, cradle);
        }
        stars::course(canvas, lens, globe, view);
        if let Some(shot) = view.shot {
            let share = shot.age / FALL;
            let (from, to) = (
                lens.center + shot.from * lens.radius,
                lens.center + shot.to * lens.radius,
            );
            let head = from.lerp(to, share);
            let tail = from.lerp(to, (share - 0.3).max(0.0));
            let light = Rgba::rgb(1.0, 1.0, 0.9);
            canvas.stroke(tail, head, 2.0, light.alpha(0.8 * (1.0 - share)));
            let head = head.rounded();
            let spark = Rect::new(head.x - 1.0, head.y - 1.0, 3.0, 3.0);
            canvas.rect(spark, light.alpha(1.0 - share * 0.5));
        }
        // Труба: латунное кольцо вокруг линзы.
        let Lens { center, radius } = lens;
        let whole = (0.0, TAU);
        canvas.arc(center, radius + 3.0, whole, 96, 6.0, BRASS);
        let glint = (PI * 1.1, PI * 1.6);
        canvas.arc(center, radius + 0.5, glint, 24, 2.0, BRASS_HI);
        canvas.arc(center, radius + 7.0, whole, 96, 2.0, FRAME);
    }

    /// Небо полосами по четыре точки, ночью звёзды, днём облачка.
    fn sky(&self, canvas: &mut Canvas, Lens { center, radius }: Lens, view: &View) {
        let [top, bottom] = if view.is_night { NIGHT } else { DAY };
        let mut y = -radius;
        while y < radius {
            let half = sqrt((radius * radius - (y + 2.0) * (y + 2.0)).max(0.0));
            let depth = f64::from(floor((y + radius) / (2.0 * radius) * 8.0)) / 8.0;
            let corner = Vec2::new(center.x() - half, center.y() + y).rounded();
            let strip = area(corner.x(), corner.y(), half * 2.0, 4.0);
            canvas.rect(strip, top.lerp(bottom, depth));
            y += 4.0;
        }
        if view.is_night {
            for &(place, bright) in &self.stars {
                let at = center + place * radius * 0.97;
                if at.distance_to(center) > radius - 3.0 {
                    continue;
                }
                let twinkle = sin(view.time * (1.0 + bright * 2.0) + place.x() * 40.0);
                let alpha = bright * (0.45 + 0.55 * (0.5 + 0.5 * twinkle));
                let side = if bright > 0.85 { 2.0 } else { 1.0 };
                let at = at.rounded();
                let star = Rect::new(at.x, at.y, side, side);
                canvas.rect(star, Rgba::rgb(1.0, 0.97, 0.85).alpha(alpha));
            }
            choir(canvas, center, radius * 0.97, view);
            return;
        }
        if view.cradle.is_some() {
            // Дорога туда есть и днём, а без огоньков вокруг он похож на утреннюю луну.
            canvas.faded(0.8, |canvas| newborn(canvas, center, radius * 0.97, view));
        }
        for i in 0..3 {
            let i = f64::from(i);
            let drift = (view.time * 6.0 + i * 170.0) % (radius * 2.0) - radius;
            let at = center + Vec2::new(drift, -radius * 0.55 + i * radius * 0.45);
            if at.distance_to(center) < radius - 30.0 {
                let white = Rgba::WHITE.alpha(0.55);
                let (low, high) = (at.rounded(), at.offset(8.0, -4.0).rounded());
                canvas.rect(Rect::new(low.x, low.y, 34.0, 6.0), white);
                canvas.rect(Rect::new(high.x, high.y, 16.0, 4.0), white);
            }
        }
    }

    /// Мурра со звезды — клубочек: тронешь его, и линза вернётся к планете.
    fn murra(&mut self, canvas: &mut Canvas, lens: Lens) {
        let radius = round(lens.radius * CLEW_SIZE).max(8);
        let known = self.clew.take().filter(|(known, _)| *known == radius);
        let paint = || (radius, Rc::new(globe::paint_murra(radius)));
        let (_, picture) = self.clew.insert(known.unwrap_or_else(paint));
        curl(canvas, picture, stars::clew(lens), 1.0, 0.0);
    }

    /// Планета. На вдохе верхняя половина приподнимается, и щель закрывает её же нижняя строка.
    fn planet(&mut self, canvas: &mut Canvas, globe: Globe, view: &View) {
        let sight = Sight {
            seen: view.known,
            open: core::array::from_fn(|i| {
                view.visited[i] || view.open[i] || view.here.map(number) == Some(i)
            }),
            is_cat: view.news.is_cat,
        };
        let known = self.globe.take();
        let known = known.filter(|(radius, old, _)| (*radius, *old) == (globe.radius, sight));
        let known = known.unwrap_or_else(|| (globe.radius, sight, [const { None }; 3]));
        let bent = view.flick.filter(|_| sight.is_cat).and_then(Flick::bent);
        let (.., pictures) = self.globe.insert(known);
        let picture = pictures[bent.map_or(0, |ear| 1 + ear)]
            .get_or_insert_with(|| Rc::new(globe::paint(globe.radius, &sight, bent)));
        let dot = f64::from(globe::dot(globe.radius));
        let Globe { center, breath, .. } = globe;
        curl(canvas, picture, center, dot, breath);
        if view.news.knocks {
            let time = view.time % KNOCK_EVERY;
            let knocks = |(from, long): (f64, f64)| time >= from && time < from + long;
            let is_lit = view.is_calm || KNOCKS.into_iter().any(knocks);
            let at = center.offset(0.0, -breath * 0.5).rounded();
            ember(canvas, at, dot, if is_lit { 1.0 } else { 0.3 });
        }
    }
}

/// Спящая кошка-клубок. Точка картинки — `dot` точек экрана. На вдохе верхняя половина приподнимается, и щель
/// закрывает её же нижняя строка.
pub(crate) fn curl(canvas: &mut Canvas, picture: &Rc<Image>, center: Vec2, dot: f64, breath: f64) {
    let side = f64::from(picture.width);
    let half = side * 0.5;
    let (left, wide, tall) = (center.x() - half * dot, side * dot, half * dot);
    let mut part = |y: f64, high: f64, from: f64, rows: f64| {
        let to = area(left, y, wide, high);
        canvas.region(picture, to, area(0.0, from, side, rows), Rgba::WHITE);
    };
    part(center.y(), tall, half, half);
    if breath > 0.0 {
        part(center.y() - breath, breath, half - 1.0, 1.0);
    }
    part(center.y() - breath - tall, tall, 0.0, half);
}

/// Звезда вблизи — такая же спящая кошка, как Мурра, только светится: у неё своя шубка, лучи и огонёк в
/// серединке. Картинка печётся заново, лишь когда меняется цвет или размер.
#[derive(Default)]
pub(crate) struct BeaconArt {
    picture: Option<((i32, u8), Rc<Image>)>,
}

impl BeaconArt {
    pub(crate) fn draw(
        &mut self,
        canvas: &mut Canvas,
        center: Vec2,
        radius: f64,
        star: Beacon,
        time: f64,
    ) {
        let tone = star.tone();
        for k in 0..5 {
            let halo = radius * (1.75 - 0.15 * f64::from(k) + 0.15 * star.light);
            canvas.disk(center, halo, tone.alpha(0.05 + 0.05 * star.light));
        }
        for i in 0..RAYS {
            let way = Vec2::from_angle(TAU * f64::from(i) / f64::from(RAYS) + time * 0.06);
            let long = if i % 2 == 0 { 1.62 } else { 1.42 };
            let long = radius * (long + 0.12 * star.light);
            let ray = tone.lightened(0.3).alpha(0.5 + 0.4 * star.light);
            canvas.stroke(center + way * (radius * 1.2), center + way * long, 2.0, ray);
        }
        let dot = f64::from(globe::dot(radius).max(2));
        let key = (round(radius / dot).max(8), star.color);
        let known = self.picture.take().filter(|(known, _)| *known == key);
        let (_, picture) = self
            .picture
            .insert(known.unwrap_or_else(|| (key, Rc::new(globe::paint_star(key.0, tone)))));
        let share = 0.5 - 0.5 * cos(time / BREATH_TIME * TAU);
        let breath = f64::from(round(radius * BREATH * 1.4 * share));
        let center = center.rounded();
        curl(canvas, picture, center, dot, breath);
        let heart = center.offset(0.0, -breath * 0.5).rounded();
        ember(canvas, heart, dot, 0.3 + 0.7 * star.light);
    }
}

/// Кто отозвался на сигнал, горит в кругу цветом своего голоса. Собрались все — посередине светится
/// новый мир.
fn choir(canvas: &mut Canvas, center: Vec2, radius: f64, view: &View) {
    for (i, light) in VOICES.into_iter().enumerate() {
        if view.choir.voices >> i & 1 == 0 {
            continue;
        }
        let at = center + (GAP + seat(i) * GAP_RADIUS) * radius;
        let beat = if view.is_calm {
            0.5
        } else {
            0.5 + 0.5 * sin(view.time * 1.8 + i as f64 * 1.3)
        };
        canvas.disk(at.rounded(), 5.0 + beat, BEAM[light].alpha(0.2));
        spark(canvas, at.rounded(), BEAM[light], 2.6 + beat);
    }
    newborn(canvas, center, radius, view);
}

/// Новый мир: под знаком вопроса или под цветком.
fn newborn(canvas: &mut Canvas, center: Vec2, radius: f64, view: &View) {
    let Some(light) = view.choir.newborn else {
        return;
    };
    let (middle, tone) = ((center + GAP * radius).rounded(), BEAM[usize::from(light)]);
    let ball = f64::from(round(radius * NEWBORN)).max(5.0);
    canvas.disk(middle, ball + 3.0, tone.alpha(0.22));
    canvas.disk(middle, ball, tone.darkened(0.25));
    let dot = f64::from(floor(ball / 4.0));
    let side = |cells: f64| f64::from(floor(cells * dot));
    let mut dots = |spots: &[(f64, f64)], wide: f64, tone: Rgba| {
        let corner = middle.offset(-side(wide), -side(2.5));
        for (x, y) in spots {
            let at = corner.offset(x * dot, y * dot);
            canvas.rect(Rect::new(at.x, at.y, dot as f32, dot as f32), tone);
        }
    };
    let Some(flower) = view.choir.planted else {
        dots(&ASK, 1.5, Rgba::WHITE);
        return;
    };
    dots(&STEM, 2.5, STEM_TONE);
    dots(&PETALS, 2.5, BEAM[usize::from(flower)].lightened(0.4));
    dots(&HEART, 2.5, HEART_TONE);
}

fn spark(canvas: &mut Canvas, at: Vec2, tone: Rgba, arm: f64) {
    star(canvas, at, tone, arm, 1.0);
}

/// Звёздочка с четырьмя лучами такой длины (`RollCallFx.star`): над ядром, в линзе и в журнале.
pub fn star(canvas: &mut Canvas, at: Vec2, tone: Rgba, arm: f64, light: f64) {
    let long = f64::from(round(arm)).max(1.0);
    let core = f64::from(round(arm * 0.4)).max(0.0);
    let edge = INK.alpha(0.55);
    let parts = [
        (long + 1.0, 1.0, edge),
        (1.0, long + 1.0, edge),
        (long, 0.0, tone),
        (0.0, long, tone),
        (core, core, tone.lightened(0.35)),
        (0.0, 0.0, Rgba::WHITE),
    ];
    for (x, y, color) in parts {
        let corner = at.offset(-x, -y);
        let (wide, tall) = ((x * 2.0 + 1.0) as f32, (y * 2.0 + 1.0) as f32);
        canvas.rect(
            Rect::new(corner.x, corner.y, wide, tall),
            color.alpha(f64::from(color.a) * light),
        );
    }
}

/// Огонёк в серединке, там тот, кто стучит. `glow` — как ярко он сейчас горит.
fn ember(canvas: &mut Canvas, at: Vec2, dot: f64, glow: f64) {
    let is_lit = glow > 0.6;
    for (radius, alpha) in [(8.0, 0.10), (5.5, 0.16), (3.5, 0.28)] {
        let halo = Rgba::rgb(1.0, 0.74, 0.36).alpha(alpha * glow);
        canvas.disk(at, radius * dot, halo);
    }
    let core = Rgba::opaque(if is_lit { 0xFFE9A8 } else { 0xC98A4A });
    let rays = core.darkened(0.12);
    for (x, y, color) in [(2.5, 0.5, rays), (0.5, 2.5, rays), (1.5, 1.5, core)] {
        let corner = at - Vec2::new(x, y) * dot;
        let size = Vec2::new(x * 2.0, y * 2.0) * dot;
        canvas.rect(Rect::new(corner.x, corner.y, size.x, size.y), color);
    }
}

/// Пунктир от края к краю по цепочке перелётов. Пройденный ярче, значков он не перечёркивает.
fn route(canvas: &mut Canvas, globe: Globe, view: &View) {
    let skip = globe.spot() * 0.62;
    for i in 0..7 {
        let (from, to) = (globe.land(i), globe.land(i + 1));
        let alpha = match (view.visited[i + 1], view.known[i + 1]) {
            (true, _) => 0.9,
            (_, true) => 0.6,
            _ => 0.25,
        };
        let long = from.distance_to(to);
        let mut way = skip;
        while way < long - skip {
            let at = from.lerp(to, way / long).rounded();
            let dash = Rect::new(at.x, at.y, 2.0, 2.0);
            canvas.rect(dash, ROUTE.alpha(alpha));
            way += 6.0;
        }
    }
}

/// Флажок «мы здесь», кольцо у цели, котолёт на пути к ней и уголки вокруг выбранного края.
fn markers(canvas: &mut Canvas, globe: Globe, view: &View) {
    let spot = globe.spot();
    let here = view.here.map(|here| globe.land(number(here)));
    if let Some(here) = here {
        flag(canvas, here.offset(0.0, -spot - 2.0));
    }
    if let Some(target) = view.target.filter(|&target| view.here != Some(target)) {
        let at = globe.land(number(target));
        ring(canvas, at, spot + 3.0, view.time);
        if let Some(here) = here {
            fly_over(canvas, globe, (here, at), view.time);
        }
    }
    if let Some(chosen) = view.chosen {
        frame(canvas, globe.land(number(chosen)), spot + 7.0);
    }
}

/// Кольцо вокруг места, куда летит котолёт.
fn ring(canvas: &mut Canvas, at: Vec2, radius: f64, time: f64) {
    let pulse = 0.5 + 0.5 * sin(time * 4.0);
    let color = ROUTE.alpha(0.7 + 0.3 * pulse);
    canvas.arc(at, radius + pulse * 2.0, (0.0, TAU), 32, 2.0, color);
}

/// Уголки вокруг того, на что смотрит линза.
fn frame(canvas: &mut Canvas, at: Vec2, side: f64) {
    let white = Rgba::WHITE.alpha(0.9);
    for (x, y) in [(-1.0, -1.0), (-1.0, 1.0), (1.0, -1.0), (1.0, 1.0)] {
        let corner = at + Vec2::new(x, y) * side;
        canvas.stroke(corner, corner.offset(-x * 6.0, 0.0), 2.0, white);
        canvas.stroke(corner, corner.offset(0.0, -y * 6.0), 2.0, white);
    }
}

/// Где в линзе новый мир.
fn newborn_at(lens: Lens) -> Vec2 {
    (lens.center + GAP * (0.97 * lens.radius)).rounded()
}

/// Флажок, кольцо и уголки у нового мира — такие же, как у краёв, и котолёт на пути туда или обратно.
fn newborn_marks(canvas: &mut Canvas, lens: Lens, globe: Globe, view: &View, cradle: Cradle) {
    let at = newborn_at(lens);
    if cradle.is_here {
        flag(canvas, at.offset(0.0, -9.0));
        if let Some(target) = view.target.filter(|_| view.star.is_none()) {
            fly_over(canvas, globe, (at, globe.land(number(target))), view.time);
        }
    }
    if cradle.is_target {
        ring(canvas, at, 9.0, view.time);
        if let Some(here) = view.here.filter(|_| view.star.is_none()) {
            fly_over(canvas, globe, (globe.land(number(here)), at), view.time);
        }
    }
    if cradle.is_chosen {
        frame(canvas, at, 13.0);
    }
}

/// Флажок «мы здесь» на палочке, которая растёт из этой точки.
fn flag(canvas: &mut Canvas, top: Vec2) {
    canvas.stroke(top, top.offset(0.0, -14.0), 2.0, POLE);
    let flag = [(1.0, -14.0), (11.0, -11.0), (1.0, -8.0)];
    canvas.triangle(flag.map(|(x, y)| top.offset(x, y)), FLAG);
}

/// Котолёт летит над Муррой дугой наружу, а не сквозь серединку.
fn fly_over(canvas: &mut Canvas, globe: Globe, (from, to): (Vec2, Vec2), time: f64) {
    let away = (from + to) * 0.5 - globe.center;
    let aside = to - from;
    let out = if away.length() > 4.0 {
        away.normalized()
    } else {
        let aside = Vec2 {
            x: aside.y,
            y: -aside.x,
        };
        aside.normalized()
    };
    let lift = globe.radius * 0.3;
    let share = 0.1 + 0.8 * (time * 0.25 % 1.0);
    let at = from.lerp(to, share) + out * sin(PI * share) * lift;
    let way = to - from + out * cos(PI * share) * PI * lift;
    // Оси крошечного корабля на сетке 1/1024, как в TelescopeView._draw_rocket.
    // Держим касательную, чтобы не потерять точность на переходе через угол.
    let Vec2 { x: cos, y: sin } = (way.normalized() * 1024.).rounded() / 1024.;
    let at = at.rounded();
    let mut part = |x: f32, y: f32, w: f32, h: f32, color: u32| {
        let turned = |x: f32, y: f32| Vec2 {
            x: cos * x - sin * y + at.x,
            y: sin * x + cos * y + at.y,
        };
        let corners = [
            turned(x, y),
            turned(x + w, y),
            turned(x + w, y + h),
            turned(x, y + h),
        ];
        let [a, b, c, d] = corners;
        canvas.triangle([a, b, c], Rgba::opaque(color));
        canvas.triangle([a, c, d], Rgba::opaque(color));
    };
    let flame = if time * 8.0 % 1.0 < 0.5 {
        0xFFD24A
    } else {
        0xFF7A2A
    };
    part(-9.0, -1.0, 3.0, 2.0, flame);
    part(-8.0, -2.0, 2.0, 4.0, flame);
    part(-8.0, -1.0, 2.0, 2.0, 0xFFF2D6);
    // Корпус с поясом и соплом.
    part(-6.0, -2.0, 11.0, 4.0, 0x4A3A44);
    part(-5.0, -3.0, 10.0, 6.0, 0x4A3A44);
    part(-6.0, -1.0, 1.0, 2.0, 0x5E5A66);
    part(-5.0, -2.0, 9.0, 4.0, 0xF2994A);
    part(-5.0, -2.0, 9.0, 1.0, 0xFFC27A);
    part(-5.0, 1.0, 9.0, 1.0, 0xD0763A);
    part(-2.0, -2.0, 1.0, 4.0, 0xFFF2D6);
    // Стабилизаторы.
    part(-6.0, -3.0, 2.0, 1.0, 0xE8483A);
    part(-5.0, -2.0, 2.0, 1.0, 0xFF8563);
    part(-6.0, 2.0, 2.0, 1.0, 0xB8302A);
    part(-5.0, 1.0, 2.0, 1.0, 0xE8483A);
    // Иллюминатор в тёмной раме.
    part(-1.0, -1.0, 4.0, 2.0, 0x4A3A44);
    part(0.0, -2.0, 2.0, 4.0, 0x4A3A44);
    part(0.0, -1.0, 2.0, 2.0, 0x408AB3);
    part(0.0, -1.0, 2.0, 1.0, 0x9EDCF2);
    part(0.0, -1.0, 1.0, 1.0, 0xFFF2D6);
    // Красный нос и два ушка.
    part(3.0, -2.0, 2.0, 4.0, 0xE8483A);
    part(4.0, -3.0, 3.0, 1.0, 0xE8483A);
    part(4.0, 2.0, 3.0, 1.0, 0xB8302A);
    part(5.0, -3.0, 1.0, 2.0, 0xFFAEC9);
    part(5.0, 1.0, 1.0, 2.0, 0xFFAEC9);
}
