//! Здания глав за клетками мира: вышка и ива в первой, почта и мастерская во второй, ангар в третьей, почта
//! Снега и маяк в пятой (scripts/campaign/flight_backdrop.gd), а в шестой ещё и шахта. Это фон: котик ходит перед
//! ними, и они ему не мешают. Почта стоит и в свободной игре: [`crate::lodge`].

mod blink;
mod brood;
mod deep;
mod flank;
mod heart;
mod peak;
mod street;
mod tea;

use super::{
    sketch::{Pen, ROOF as RED_ROOF, WOOD_DARK as TIMBER},
    Chapter, Station,
};
use crate::{
    body::TILE,
    canvas::Canvas,
    catalog::Rgba,
    math::{cos, sin, Vec2},
    rocket::Hold,
    terrain::HEIGHT,
    world::{GameWorld, Mission},
    worldgen::Cell,
};
use core::f64::consts::PI;

const WALL: Rgba = Rgba::opaque(0x8A5A44);
const SEAM: Rgba = Rgba::opaque(0x6B4434);
const SNOW: Rgba = Rgba::opaque(0xEEF3F7);
const FRAME: Rgba = Rgba::opaque(0x2E2A33);
const COLD: Rgba = Rgba::opaque(0x3D4F66);
const WARM: Rgba = Rgba::opaque(0xFFCF6E);
/// Свет окон на стене вокруг них.
const HALO: Rgba = Rgba::rgb(1.0, 0.8, 0.4);
const BEAM: Rgba = Rgba::opaque(0x5A4F56);
const TOWER_RED: Rgba = Rgba::opaque(0xC4453C);
const TOWER_WHITE: Rgba = Rgba::opaque(0xE8E4DC);
/// Стёкла мастерской и приёмника.
const PANE: Rgba = Rgba::rgb(0.55, 0.75, 0.85).alpha(0.9);

/// Стены почты и крыша с выносом.
const POST_TALL: f64 = 72.0;
const ROOF: f64 = 30.0;
const EAVE: f64 = 10.0;
/// Почта начинается не ближе стольких клеток от середины котолёта, если он сел у её двери.
const ROCKET_HALF: i32 = 2;
/// Башня маяка: ширина у фонаря и у земли, высота полос. И сам фонарь.
const TOWER: (f64, f64) = (36.0, 52.0);
const BAND: f64 = 14.0;
const LANTERN: (f64, f64) = (44.0, 40.0);
/// Лампа на столько ниже купола.
const LAMP: f64 = 11.0;
/// На столько площадка маяка в свободной игре выше земли, и где там лампа.
const BEACON_TALL: f64 = 130.0;
pub(crate) const BEACON_LAMP: f64 = LAMP - BEACON_TALL - LANTERN.1;
/// Балкон под фонарём: ширина и толщина пола.
const BALCONY: (f64, f64) = (58.0, 4.0);
const RAY: f64 = 420.0;
/// Рядов у стен ангара и у его крыши.
const HANGAR: (i32, i32) = (8, 3);
/// Крыша вышки над площадкой.
const SHELTER: f64 = 44.0;
/// Двор луча: столько клеток влево от станции, всего в ширину и вверх от пола.
const YARD: (i32, i32, i32) = (3, 9, 5);

/// Левый верхний угол, ширина и высота в пикселях мира.
type Area = (f64, f64, f64, f64);

fn side(cells: i32) -> f64 {
    f64::from(cells) * TILE
}

fn grow((x, y, wide, tall): Area, by: f64) -> Area {
    (x - by, y - by, wide + 2.0 * by, tall + 2.0 * by)
}

fn lerp(from: f64, to: f64, share: f64) -> f64 {
    from + (to - from) * share
}

struct Site<'a> {
    world: &'a GameWorld,
    mission: &'a Mission,
    age: f64,
}

/// Здания этой главы в мировых координатах. `hold` — котолёт с открытым трюмом для ангара.
pub fn draw(canvas: &mut Canvas, world: &GameWorld, hold: &Hold, age: f64) {
    let Some(mission) = &world.mission else {
        return;
    };
    let site = Site {
        world,
        mission,
        age,
    };
    match mission.chapter {
        Chapter::Postcard => site.village(canvas),
        Chapter::Radio => site.mail(canvas),
        Chapter::Cargo => site.hangar(canvas, hold),
        Chapter::Launch => {}
        Chapter::Snow => site.snowy_post(canvas),
        Chapter::Mine => {
            site.snowy_post(canvas);
            site.mine(canvas);
        }
        Chapter::Blink => site.blink(canvas),
        Chapter::Tea => site.tea(canvas),
        Chapter::Street => site.street(canvas),
        Chapter::Peak => site.peak(canvas),
        Chapter::Heart => site.heart(canvas),
        Chapter::Brood => site.brood(canvas),
        Chapter::Flank => site.flank(canvas),
    }
}

/// Балкон маяка. Площадку станции под фонарь кладут, когда дошло дело до маяка, а до тех пор в Godot он висит в
/// воздухе. Здания из [`draw`] сверяют с Godot, поэтому балкон рисуют отдельно.
pub fn draw_balcony(canvas: &mut Canvas, world: &GameWorld) {
    let snow = world.mission.as_ref();
    let snow = snow.filter(|mission| matches!(mission.chapter, Chapter::Snow | Chapter::Mine));
    let Some(Cell { x, y }) = snow.and_then(|mission| mission.cell_of(Station::Beacon)) else {
        return;
    };
    balcony(&mut Pen(canvas), (side(x) + TILE * 0.5, side(y + 1)));
}

/// Сам балкон: шейка башни, два кронштейна и настил. Место — середина настила.
fn balcony(pen: &mut Pen, (middle, floor): (f64, f64)) {
    let (neck, (wide, thick)) = (TOWER.0 * 0.5, BALCONY);
    pen.rect((middle - neck, floor, TOWER.0, TILE), TOWER_WHITE);
    for way in [-1.0, 1.0] {
        let bracket = [
            (middle + way * neck, floor),
            (middle + way * wide * 0.5, floor),
            (middle + way * neck, floor + TILE - 2.0),
        ];
        pen.shape(&bracket, BEAM);
    }
    pen.rect((middle - wide * 0.5, floor, wide, thick), FRAME);
}

/// Слой сцены письма. В главах кампании этим заняты метки станций, а здания письма рисует [`draw`].
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Layer {
    /// Перед клетками мира: стол, чайник, гостья.
    Front,
    /// Поверх самого котика: то, что у него в лапе.
    Hand,
    /// Огни, которые темнота не гасит: фонарь маяка, очаг, травы и свет из-под снега.
    Lights,
    /// За клетками мира, и темнота это тоже не гасит: весь маяк, пока он мигает.
    Panes,
}

/// Нарисовать этот слой письма, в которое вошли. В главе кампании ничего не рисует.
pub fn draw_letter(canvas: &mut Canvas, world: &GameWorld, age: f64, layer: Layer) {
    let Some(mission) = &world.mission else {
        return;
    };
    let site = Site {
        world,
        mission,
        age,
    };
    match (mission.chapter, layer) {
        (Chapter::Blink, Layer::Lights) => site.blink_lights(canvas),
        (Chapter::Blink, Layer::Panes) => site.blink_panes(canvas),
        (Chapter::Tea, Layer::Front) => site.tea_table(canvas),
        (Chapter::Tea, Layer::Hand) => site.tea_cup(canvas),
        (Chapter::Tea, Layer::Lights) => site.tea_lights(canvas),
        (Chapter::Street, Layer::Panes) => site.street_panes(canvas),
        (Chapter::Street, Layer::Hand) => site.street_hammer(canvas),
        (Chapter::Peak, Layer::Front) => site.peak_wind(canvas),
        (Chapter::Heart, Layer::Lights) => site.heart_core(canvas),
        (Chapter::Heart, Layer::Hand) => site.heart_mallet(canvas),
        (Chapter::Brood, Layer::Front) => site.brood_front(canvas),
        (Chapter::Brood, Layer::Hand) => site.brood_paw(canvas),
        (Chapter::Brood, Layer::Lights) => site.brood_lights(canvas),
        (Chapter::Flank, Layer::Lights) => site.flank_fur(canvas),
        (Chapter::Flank, Layer::Hand) => site.flank_paw(canvas),
        _ => {}
    }
}

impl Site<'_> {
    fn cell(&self, station: Station) -> Option<Cell> {
        self.mission.cell_of(station)
    }

    /// Земля под серединой станции.
    fn foot(&self, station: Station) -> Option<Vec2> {
        let Cell { x, y } = self.cell(station)?;
        Some(Vec2::new(side(x) + TILE * 0.5, side(y + 1)))
    }

    /// Земля в стольких столбцах от середины сцены письма.
    fn ground(&self, aside: i32) -> Vec2 {
        let Cell { x, y } = self.world.land.camp;
        Vec2::new(side(x + aside) + TILE * 0.5, side(y + 1))
    }

    /// Сделано ли это дело. Печку и маяк, которые стоят здесь с прошлой главы, — давно.
    fn is_done(&self, station: Station) -> bool {
        let is_old = self.mission.chapter.book().spot(station).is_none();
        self.mission.has(station) || is_old || !self.mission.is_running()
    }

    /// Первая твёрдая клетка столбца, начиная с этого ряда.
    fn ground_below(&self, x: i32, y: i32) -> i32 {
        let last = HEIGHT as i32 - 1;
        let space = self.world.space();
        let mut rows = y..last;
        rows.find(|&row| space.def(x, row).solid).unwrap_or(last)
    }

    // ------------------------------------------------------------------ ГЛАВА 1

    fn village(&self, canvas: &mut Canvas) {
        let mut pen = Pen(canvas);
        if let Some(roof) = self.cell(Station::Roof) {
            self.watchtower(&mut pen, roof);
        }
        if let Some(creek) = self.cell(Station::Creek) {
            self.willow(&mut pen, creek);
        }
    }

    /// Вышка: ноги чуть врастопырку, между ними раскосы, а над площадкой крыша.
    fn watchtower(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let floor = side(y + 1);
        let low = side(self.ground_below(x, y + 2) + 1);
        let under = floor + TILE;
        let (left, right) = (side(x - 1) + 4.0, side(x + 2) - 4.0);
        let feet = (left - 6.0, right + 6.0);
        pen.line((left, under), (feet.0, low), 4.0, TIMBER);
        pen.line((right, under), (feet.1, low), 4.0, TIMBER);
        let mut y = under;
        while y + 28.0 < low {
            let next = y + 28.0;
            let share = |y: f64| (y - under) / (low - under).max(1.0);
            let leg = |y: f64| {
                let share = share(y);
                (lerp(left, feet.0, share), lerp(right, feet.1, share))
            };
            let ((l0, r0), (l1, r1)) = (leg(y), leg(next));
            pen.line((l0, y), (r1, next), 2.0, TIMBER);
            pen.line((r0, y), (l1, next), 2.0, TIMBER);
            pen.line((l1, next), (r1, next), 2.0, TIMBER);
            y = next;
        }
        let eave = floor - SHELTER;
        pen.line((left, floor), (left, eave), 3.0, TIMBER);
        pen.line((right, floor), (right, eave), 3.0, TIMBER);
        let (from, to) = ((left - 10.0, eave + 2.0), (right + 10.0, eave + 2.0));
        pen.shape(&[from, ((left + right) * 0.5, eave - 14.0), to], RED_ROOF);
        pen.line(from, to, 2.0, TIMBER);
        // Перила с дальней стороны площадки.
        pen.line((left, floor - 12.0), (right, floor - 12.0), 2.0, TIMBER);
    }

    /// Ива у заводи: ветки свисают над станцией и качаются.
    fn willow(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        const BARK: Rgba = Rgba::opaque(0x6B4F3F);
        const LEAF: Rgba = Rgba::opaque(0x8FBF6A);
        const DARK: Rgba = Rgba::opaque(0x6F9E52);
        let foot = (side(x) + TILE * 0.5, side(y + 1));
        let (left, top, wide, tall) = (foot.0 - 62.0, foot.1 - 96.0, 92.0, 60.0);
        let trunk = left + 18.0;
        let bark = [
            (trunk - 6.0, foot.1),
            (trunk + 6.0, foot.1),
            (trunk + 10.0, top + 12.0),
            (trunk, top + 10.0),
        ];
        pen.shape(&bark, BARK);
        pen.disk((trunk + 6.0, top + 6.0), 22.0, DARK);
        pen.disk((trunk + 34.0, top + 10.0), 22.0, LEAF);
        pen.disk((trunk + 58.0, top + 14.0), 18.0, DARK);
        for i in 0..15 {
            let x = left + 2.0 + f64::from(i) * 6.0;
            if x >= left + wide - 4.0 {
                break;
            }
            let sway = sin(self.age * 1.3 + f64::from(i) * 0.7) * 2.0;
            let long = tall - 8.0 - f64::from(i * 7 % 18);
            let ink = if i % 2 == 0 { LEAF } else { DARK };
            pen.line((x, top + 10.0), (x + sway, top + 10.0 + long), 3.0, ink);
        }
    }

    // ------------------------------------------------------------------ ГЛАВА 2

    fn mail(&self, canvas: &mut Canvas) {
        let mut pen = Pen(canvas);
        if let Some(eaves) = self.cell(Station::Eaves) {
            self.post_office(&mut pen, eaves);
        }
        if let Some(workshop) = self.cell(Station::Workshop) {
            workshop_wall(&mut pen, yard(workshop));
        }
        if let Some(receive) = self.cell(Station::Receive) {
            receiver_wall(&mut pen, yard(receive));
        }
    }

    /// Почта Мурграда: двор «вывески» — её плоская крыша, а под ним дом до самой низкой земли.
    fn post_office(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let (before, wide, _) = YARD;
        let columns = x - before..x - before + wide;
        let deepest = columns.map(|x| self.ground_below(x, y + 2)).max();
        let low = side(deepest.unwrap_or(y + 2).max(y + 2) + 1);
        let (left, top, wide) = (side(x - before), side(y + 2), side(wide));
        pen.rect((left, top, wide, low - top), WALL);
        let mut plank = top + 9.0;
        while plank < low {
            pen.line((left, plank), (left + wide, plank), 1.0, SEAM);
            plank += 9.0;
        }
        pen.rect((left - 4.0, top, wide + 8.0, 5.0), BEAM);
        let middle = left + wide * 0.5;
        let step = side(self.ground_below(x - before + YARD.1 / 2, y + 2));
        let (door, high) = (middle - 9.0, step - 30.0);
        mail_door(pen, (door, high));
        for side in [-1.0, 1.0] {
            let window = (middle + side * 40.0 - 10.0, high + 4.0, 20.0, 16.0);
            pen.rect(grow(window, 3.0), Rgba::rgb(1.0, 0.8, 0.4).alpha(0.18));
            pen.rect(window, WARM);
            pen.frame(window, 2.0, FRAME);
            let (x, y, wide, tall) = window;
            pen.line((x + wide * 0.5, y), (x + wide * 0.5, y + tall), 1.0, FRAME);
        }
    }

    // ------------------------------------------------------------------ ГЛАВА 3

    /// Ангар, а в нём котолёт с открытым трюмом, пока его грузят.
    fn hangar(&self, canvas: &mut Canvas, hold: &Hold) {
        const PANEL: Rgba = Rgba::opaque(0x4C5A6B);
        const RIB: Rgba = Rgba::opaque(0x3E4A5A);
        let Some(pad) = self.cell(Station::Hull) else {
            return;
        };
        let (walls, roof) = HANGAR;
        let floor = side(pad.y + 1);
        let (left, wide) = (side(pad.x - 5), side(14));
        let right = left + wide;
        let eave = floor - side(walls);
        let ridge = eave - side(roof);
        let mut pen = Pen(canvas);
        pen.rect((left, eave, wide, floor - eave), PANEL);
        let mut x = left + 6.0;
        while x < right {
            pen.line((x, eave), (x, floor), 2.0, RIB);
            x += 12.0;
        }
        let gable = [
            (left - EAVE, eave),
            (left + wide * 0.5, ridge),
            (right + EAVE, eave),
        ];
        pen.shape(&gable, RED_ROOF);
        pen.rect((left - 4.0, eave - 2.0, wide + 8.0, 6.0), BEAM);
        pen.rect((left, eave, 8.0, floor - eave), BEAM);
        pen.rect((right - 8.0, eave, 8.0, floor - eave), BEAM);
        for share in [0.25, 0.75] {
            let lamp = (left + wide * share, eave + 10.0);
            pen.line((lamp.0, eave + 4.0), lamp, 1.0, FRAME);
            let glow = Rgba::rgb(1.0, 0.85, 0.5).alpha(0.12);
            pen.disk((lamp.0, lamp.1 + 14.0), 16.0, glow);
            pen.disk(lamp, 3.0, WARM);
        }
        let rocket = self.world.voyage.rocket.as_ref();
        let stands = rocket.is_some_and(|rocket| rocket.cell == pad && rocket.build >= 1.0);
        if !self.mission.has(Station::Hull) && !stands {
            hold.draw(canvas, Vec2::new(side(pad.x) + TILE * 0.5, floor));
        }
    }

    // ------------------------------------------------------------------ ГЛАВА 5

    fn snowy_post(&self, canvas: &mut Canvas) {
        let mut pen = Pen(canvas);
        if let Some(beacon) = self.cell(Station::Beacon) {
            self.beacon(&mut pen, beacon);
        }
        if let Some(place) = self.post_place() {
            post(&mut pen, place, self.is_done(Station::Stove), self.age);
        }
    }

    /// Стены почты: от двери, а если у неё сел котолёт — правее его крыла, до трубы под крыльцом.
    fn post_place(&self) -> Option<Area> {
        let [home, stove] = [self.cell(Station::Home)?, self.cell(Station::Stove)?];
        let pipe = self.cell(Station::Pipe).map_or(stove.x + 3, |pipe| pipe.x);
        let rocket = self
            .world
            .voyage
            .rocket
            .as_ref()
            .map(|rocket| rocket.cell.x);
        let near = rocket.filter(|x| (x - home.x).abs() <= ROCKET_HALF * 4);
        let left = near.map_or(home.x, |x| home.x.max(x + ROCKET_HALF + 1));
        let right = pipe.max(stove.x + 2) + 1;
        let floor = side(stove.y + 1);
        Some((side(left), floor - POST_TALL, side(right - left), POST_TALL))
    }

    /// Маяк на своём холме. Починили — лампа горит и метёт лучом.
    fn beacon(&self, pen: &mut Pen, Cell { x, y }: Cell) {
        let is_lit = self.is_done(Station::Beacon);
        let middle = side(x) + TILE * 0.5;
        let low = side(self.ground_below(x, y + 2) + 1);
        tower(pen, middle, (side(y + 2), low), is_lit);
        let lamp = lantern(pen, (middle, side(y + 1)), is_lit);
        if is_lit {
            sweep(pen, lamp, self.age, Rgba::rgb(1.0, 0.92, 0.55).alpha(0.2));
            pen.disk(lamp, 11.0, Rgba::rgb(1.0, 0.9, 0.5).alpha(0.35));
        }
        bulb(
            pen,
            lamp,
            Rgba::opaque(if is_lit { 0xFFE08A } else { 0x4A4F5C }),
        );
    }
}

/// Башня маяка полосами, книзу шире: её верх и земля.
fn tower(pen: &mut Pen, middle: f64, (high, low): (f64, f64), is_lit: bool) {
    rings(pen, middle, (high, low), (high, low));
    if high + BAND * 1.5 + 12.0 < low - 4.0 {
        slot(pen, (middle, high), is_lit);
    }
}

/// Те её полосы, что начинаются между этими высотами: в письме фонарщика маяк ещё строят.
fn rings(pen: &mut Pen, middle: f64, (high, low): (f64, f64), (from, to): (f64, f64)) {
    let half = |at: f64| {
        let share = ((at - high) / (low - high).max(1.0)).clamp(0.0, 1.0);
        lerp(TOWER.0, TOWER.1, share) * 0.5
    };
    let (mut at, mut band) = (high, 0);
    while at < low {
        let next = (at + BAND).min(low);
        let (above, below) = (half(at), half(next));
        let ring = [
            (middle - above, at),
            (middle + above, at),
            (middle + below, next),
            (middle - below, next),
        ];
        let paint = [TOWER_WHITE, TOWER_RED][band % 2];
        if (from..to).contains(&at) {
            pen.shape(&ring, paint);
        }
        (at, band) = (next, band + 1);
    }
}

/// Окошко башни, у которой здесь верх.
fn slot(pen: &mut Pen, (middle, high): (f64, f64), is_lit: bool) {
    let window = (middle - 5.0, high + BAND * 1.5, 10.0, 12.0);
    pen.rect(window, if is_lit { WARM } else { COLD });
    pen.frame(window, 1.0, FRAME);
}

/// Фонарь над площадкой: стёкла, купол и место лампы, которое он и отдаёт.
fn lantern(pen: &mut Pen, (middle, floor): (f64, f64), is_lit: bool) -> (f64, f64) {
    let (wide, tall) = LANTERN;
    let (left, high) = (middle - wide * 0.5, floor - tall);
    let glass = if is_lit {
        WARM.alpha(0.35)
    } else {
        COLD.alpha(0.6)
    };
    pen.rect((left, high, wide, tall), glass);
    for bar in 0..4 {
        let x = left + wide * f64::from(bar) / 3.0;
        pen.line((x, high), (x, floor), 2.0, FRAME);
    }
    pen.frame((left, high, wide, tall), 2.0, FRAME);
    let dome = [
        (left - 4.0, high),
        (middle, high - 16.0),
        (left + wide + 4.0, high),
    ];
    pen.shape(&dome, TOWER_RED);
    pen.line((middle, high - 16.0), (middle, high - 24.0), 2.0, FRAME);
    pen.disk((middle, high - 25.0), 2.0, FRAME);
    (middle, high + LAMP)
}

fn bulb(pen: &mut Pen, lamp: (f64, f64), ink: Rgba) {
    pen.disk(lamp, 5.0, ink);
}

/// Два конуса света ходят по горизонту. Там, где луч уходит в склон, его закрывают клетки мира.
fn sweep(pen: &mut Pen, lamp: (f64, f64), age: f64, light: Rgba) {
    cones(pen, lamp, age, RAY, light);
}

fn cones(pen: &mut Pen, (x, y): (f64, f64), age: f64, ray: f64, light: Rgba) {
    let wide = 40.0 * ray / RAY;
    for turn in [0.0, PI] {
        let angle = age * 0.9 + turn;
        let way = Vec2::new(cos(angle), sin(angle) * 0.3).normalized();
        let edge = |far: f64, half: f64| {
            let (dx, dy) = (
                way.x() * far - way.y() * half,
                way.y() * far + way.x() * half,
            );
            (x + dx, y + dy)
        };
        let cone = [
            edge(0.0, 3.0),
            edge(ray, wide),
            edge(ray, -wide),
            edge(0.0, -3.0),
        ];
        pen.shape(&cone, light);
    }
}

/// Маяк у почты в свободной игре: начало координат — земля под серединой башни. Низ башни прячется за клетками мира.
pub(crate) fn draw_beacon(canvas: &mut Canvas) {
    let mut pen = Pen(canvas);
    let floor = -BEACON_TALL;
    tower(&mut pen, 0.0, (floor + TILE, TILE), true);
    balcony(&mut pen, (0.0, floor));
    let lamp = lantern(&mut pen, (0.0, floor), true);
    bulb(&mut pen, lamp, WARM);
}

/// Его лампа, окошко и лучи для слоя, который темнота не гасит. `dark` — как темно вокруг, 0..=1: днём лучей почти не
/// видно. Вдали луч тает: он сложен из коротких и длинных.
pub(crate) fn draw_beacon_light(canvas: &mut Canvas, age: f64, lamp: Rgba, dark: f64) {
    let mut pen = Pen(canvas);
    let at = (0.0, BEACON_LAMP);
    for share in [0.4, 0.6, 0.8, 1.0] {
        cones(
            &mut pen,
            at,
            age,
            RAY * share,
            lamp.alpha(0.01 + 0.05 * dark),
        );
    }
    pen.disk(at, 11.0, lamp.alpha(0.2 + 0.25 * dark));
    bulb(&mut pen, at, lamp);
    slot(&mut pen, (0.0, TILE - BEACON_TALL), true);
}

/// Где на башне висит лампочка гирлянды под этим номером: они идут вокруг неё сверху вниз.
pub(crate) fn beacon_bulb(number: usize) -> (f64, f64) {
    let y = -BEACON_TALL + 2.0 * TILE + number as f64 * 6.0;
    let share = (y + BEACON_TALL) / BEACON_TALL;
    let half = lerp(TOWER.0, TOWER.1, share) * 0.5 - 2.0;
    (half * sin(number as f64 * 0.9), y)
}

/// Стена за двором на земле: весь его воздух над полом.
fn yard(Cell { x, y }: Cell) -> Area {
    let (before, wide, rows) = YARD;
    (side(x - before), side(y + 1 - rows), side(wide), side(rows))
}

/// Дверь почты, над ней табличка с конвертом.
fn mail_door(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.rect((x, y, 18.0, 30.0), SEAM);
    pen.frame((x, y, 18.0, 30.0), 2.0, FRAME);
    pen.disk((x + 14.0, y + 16.0), 1.5, WARM);
    let (x, y) = (x - 2.0, y - 14.0);
    pen.rect((x, y, 22.0, 11.0), SNOW);
    pen.rect((x + 5.0, y + 2.0, 12.0, 7.0), Rgba::opaque(0xD9A441));
    pen.line((x + 5.0, y + 2.0), (x + 11.0, y + 6.0), 1.0, FRAME);
    pen.line((x + 17.0, y + 2.0), (x + 11.0, y + 6.0), 1.0, FRAME);
}

/// Дом с двумя трубами и тремя окнами, как на открытке. Разожгли печку — окна светятся, из труб дым.
fn post(pen: &mut Pen, (left, high, wide, tall): Area, is_lit: bool, age: f64) {
    const SLATE: Rgba = Rgba::opaque(0x5B3A4A);
    const BRICK: Rgba = Rgba::opaque(0x9C4F3F);
    let (right, low) = (left + wide, high + tall);
    pen.rect((left, high, wide, tall), WALL);
    let mut plank = high + 9.0;
    while plank < low {
        pen.line((left, plank), (right, plank), 1.0, SEAM);
        plank += 9.0;
    }
    let top = high - ROOF;
    let ridge = (left + wide * 0.18, right - wide * 0.18);
    let roof = [
        (left - EAVE, high),
        (ridge.0, top),
        (ridge.1, top),
        (right + EAVE, high),
    ];
    pen.shape(&roof, SLATE);
    pen.rect((ridge.0, top - 4.0, ridge.1 - ridge.0, 5.0), SNOW);
    pen.line(roof[0], roof[1], 3.0, SNOW);
    pen.line(roof[2], roof[3], 3.0, SNOW);
    for (share, phase) in [(0.32, 0.0), (0.68, 0.37)] {
        let x = left + wide * share;
        pen.rect((x - 6.0, top - 18.0, 12.0, 20.0), BRICK);
        pen.rect((x - 8.0, top - 21.0, 16.0, 4.0), SNOW);
        if is_lit {
            smoke(pen, (x, top - 22.0), phase, age);
        }
    }
    mail_door(pen, (left + 8.0, low - 30.0));
    for window in windows((left, high, wide, tall)) {
        if is_lit {
            pen.rect(grow(window, 4.0), HALO.alpha(0.22));
        }
        pane(pen, window, if is_lit { WARM } else { COLD });
        let (x, y, wide, tall) = window;
        pen.rect((x - 2.0, y + tall, wide + 4.0, 3.0), SNOW);
    }
}

/// Три окна почты.
fn windows((left, high, wide, _): Area) -> [Area; 3] {
    let span = wide - 44.0;
    [0.0, 1.0, 2.0].map(|i| {
        let middle = left + 40.0 + span * (i + 0.5) / 3.0;
        (middle - 10.0, high + 14.0, 20.0, 18.0)
    })
}

/// Стекло и переплёт.
fn pane(pen: &mut Pen, window: Area, glass: Rgba) {
    pen.rect(window, glass);
    pen.frame(window, 2.0, FRAME);
    let (x, y, wide, tall) = window;
    let (middle, half) = (x + wide * 0.5, y + tall * 0.5);
    pen.line((middle, y), (middle, y + tall), 1.0, FRAME);
    pen.line((x, half), (x + wide, half), 1.0, FRAME);
}

/// Дым из трубы: клубы поднимаются, растут и тают.
pub(crate) fn smoke(pen: &mut Pen, (x, y): (f64, f64), phase: f64, age: f64) {
    const SMOKE: Rgba = Rgba::rgb(0.86, 0.88, 0.92).alpha(0.6);
    for i in 0..4 {
        let share = (age * 0.5 + phase + f64::from(i) * 0.25) % 1.0;
        let drift = sin((share + phase) * 6.0) * 3.0 + share * 12.0;
        let ink = SMOKE.alpha(f64::from(SMOKE.a) * (1.0 - share));
        pen.disk((x + drift, y - share * 48.0), 3.0 + share * 6.0, ink);
    }
}

/// Та же почта в свободной игре: дом такой ширины, его левый нижний угол в начале координат. Печка в нём топится.
pub(crate) fn draw_post(canvas: &mut Canvas, wide: f64, age: f64) {
    let place = (0.0, -POST_TALL, wide, POST_TALL);
    post(&mut Pen(canvas), place, true, age);
}

/// Её окна ещё раз, для слоя, который темнота не гасит. Чем темнее вокруг (`dark`, 0..=1), тем заметнее свет от них на стене.
pub(crate) fn draw_post_windows(canvas: &mut Canvas, wide: f64, dark: f64) {
    for window in windows((0.0, -POST_TALL, wide, POST_TALL)) {
        lit_window(&mut Pen(canvas), window, dark);
    }
}

/// Одно такое окно.
pub(crate) fn lit_window(pen: &mut Pen, window: Area, dark: f64) {
    pen.rect(grow(window, 8.0), HALO.alpha(0.1 * dark));
    pen.rect(grow(window, 4.0), HALO.alpha(0.22 * dark));
    pane(pen, window, WARM);
}

/// Кирпичная стена мастерской: окно, под ним полка с молотком и ключом.
fn workshop_wall(pen: &mut Pen, (left, high, wide, tall): Area) {
    const BRICK: Rgba = Rgba::opaque(0x7C4D43);
    const JOINT: Rgba = Rgba::opaque(0x5E3832);
    const SHELF: Rgba = Rgba::opaque(0xA0764F);
    let (right, low) = (left + wide, high + tall);
    pen.rect((left, high, wide, tall), BRICK);
    let (mut y, mut row) = (high, 0);
    while y < low {
        pen.line((left, y), (right, y), 1.0, JOINT);
        let mut x = left + if row % 2 == 1 { 8.0 } else { 0.0 };
        while x < right {
            pen.line((x, y), (x, (y + 8.0).min(low)), 1.0, JOINT);
            x += 16.0;
        }
        (y, row) = (y + 8.0, row + 1);
    }
    let window = (left + wide * 0.5 - 14.0, high + 10.0, 28.0, 18.0);
    pen.rect(window, PANE);
    pen.frame(window, 2.0, FRAME);
    let shelf = high + 40.0;
    pen.rect((left + 18.0, shelf, 40.0, 3.0), SHELF);
    pen.rect((left + 24.0, shelf - 9.0, 3.0, 9.0), SHELF);
    pen.rect((left + 21.0, shelf - 11.0, 9.0, 4.0), FRAME);
    pen.line(
        (left + 42.0, shelf - 1.0),
        (left + 50.0, shelf - 10.0),
        2.0,
        FRAME,
    );
    pen.disk((left + 51.0, shelf - 11.0), 3.0, FRAME);
}

/// Дощатая стена приёмника и круглое окошко в ней.
fn receiver_wall(pen: &mut Pen, (left, high, wide, tall): Area) {
    pen.rect((left, high, wide, tall), WALL);
    let mut x = left + 8.0;
    while x < left + wide {
        pen.line((x, high), (x, high + tall), 1.0, SEAM);
        x += 12.0;
    }
    let (x, y) = (left + wide * 0.5, high + 22.0);
    pen.disk((x, y), 13.0, FRAME);
    pen.disk((x, y), 10.0, PANE);
    pen.line((x - 10.0, y), (x + 10.0, y), 1.0, FRAME);
    pen.line((x, y - 10.0), (x, y + 10.0), 1.0, FRAME);
}
