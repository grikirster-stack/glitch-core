//! Метки станций в мире: сани, ящики, доска заказов, ворота, печка — и стрелки над тем, что предстоит сделать
//! (scripts/campaign/flight_markers.gd). Котиков у меток рисует тот, у кого есть их рисунки.

use super::{
    picture::blinks,
    sketch::{Pen, INK, PAPER, STONE_DARK, WOOD, WOOD_DARK},
    things, Chapter, Device, Station, TRIO,
};
use crate::{
    body::TILE,
    canvas::Canvas,
    catalog::Rgba,
    math::{sin, Vec2},
    terrain::Biome,
    world::{GameWorld, Mission, Stop},
};
use alloc::{vec, vec::Vec};

const AMBER: Rgba = Rgba::opaque(0xFFD178);
const LIGHT: Rgba = Rgba::opaque(0x88E4D1);
const IRON: Rgba = Rgba::opaque(0x55505C);
/// Острие стрелки на столько пикселей выше станции, а над двором с зеркалами — ещё выше.
const TIP: f64 = -28.0;
const HIGH_TIP: f64 = -58.0;
/// На столько клеток левее Рыжика метка у окна его кузницы. В Godot и метка, и окно стояли прямо на нём.
pub const WINDOW: i32 = 2;
/// Само окно висит на стене, чуть левее и выше метки.
const SMITHY: (f64, f64) = (-3.0, -10.0);

/// Где у печки греются Уголёк, Ива и Тиша. Саму её не закрывает никто.
pub const WARM: [f64; 3] = [-24.0, -12.0, 15.0];

/// Как рисовать: по-своему или точь-в-точь как в Godot. Второе нужно сверке рисунков.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Style {
    Ours,
    Godot,
}

/// Котик главы: у метки, в пути или уже дома.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Extra {
    pub station: Station,
    pub at: Vec2,
    /// В пути над ним его имя.
    pub is_led: bool,
}

/// Метка одной станции вокруг начала координат.
pub struct Prop<'a> {
    pub chapter: Chapter,
    pub station: Station,
    pub device: Device,
    pub found: &'a [Station],
    pub age: f64,
}

/// Дело делают в самом мире, метки у него нет.
fn is_bare(station: Station) -> bool {
    use Station::*;
    matches!(station, Arcs | Land | Fuel | Defend | Home)
}

/// Двор с зеркалами сам себе метка.
fn is_yard(chapter: Chapter, station: Station) -> bool {
    use Station::*;
    chapter == Chapter::Radio && matches!(station, Eaves | Workshop | Receive)
}

/// Идёт ли глава и видны ли её метки: в «Снегу» четвёртой главы их нет.
fn stage(world: &GameWorld) -> Option<&Mission> {
    let mission = world
        .mission
        .as_ref()
        .filter(|mission| mission.is_running())?;
    let has_landed = mission.chapter == Chapter::Launch && world.land.biome == Biome::Snow;
    (!has_landed).then_some(mission)
}

/// Все метки главы. Ответ — котики, которых надо поставить рядом с метками.
pub fn draw(canvas: &mut Canvas, world: &GameWorld, age: f64, style: Style) -> Vec<Extra> {
    if style == Style::Ours {
        draw_warm_post(canvas, world, age);
    }
    let Some(mission) = stage(world) else {
        return at_home(world, style);
    };
    let chapter = mission.chapter;
    let mut cats = Vec::new();
    for spot in chapter.book().spots {
        let station = spot.station;
        let stays = matches!(station, Station::Shutter | Station::Puddle);
        let is_seen = stays || mission.has(station) || mission.is_open(station);
        let place = mission.place(station);
        let place = place.filter(|_| is_seen && !is_bare(station) && !is_yard(chapter, station));
        let Some(at) = place else {
            continue;
        };
        let follows = TRIO.contains(&station.actor()) && !mission.party.is_empty();
        if spot.device == Device::Cat && !follows && !world.is_played(station) {
            let is_led = false;
            cats.push(Extra {
                station,
                at,
                is_led,
            });
        }
        let prop = Prop {
            chapter,
            station,
            device: spot.device,
            found: &mission.found,
            age,
        };
        let (right, down) = match (station, style) {
            (Station::Shutter, Style::Ours) => SMITHY,
            (Station::Shutter, Style::Godot) => (f64::from(WINDOW) * TILE, 0.0),
            _ => (0.0, 0.0),
        };
        let at = at.offset(right, down);
        canvas.aside(at, |canvas| prop.draw(canvas, style));
    }
    if let Some(at) = world
        .stop_place(Stop::Crate)
        .filter(|_| world.can_swap_crate())
    {
        canvas.aside(at, |canvas| crate_at(&mut Pen(canvas), (0.0, 0.0)));
    }
    if chapter == Chapter::Cargo {
        for &at in &mission.party {
            canvas.aside(at, |canvas| {
                sled(canvas, &mission.found, mission.braked, style);
            });
        }
        return cats;
    }
    let party = TRIO.into_iter().zip(&mission.party);
    let is_led = true;
    cats.extend(party.map(|(station, &at)| Extra {
        station,
        at,
        is_led,
    }));
    cats
}

/// Печка почты в шестой главе давно горит, а по трубе под крыльцом бегут дужки, когда стучат.
fn draw_warm_post(canvas: &mut Canvas, world: &GameWorld, age: f64) {
    let mission = world.mission.as_ref();
    let Some(mission) = mission.filter(|mission| mission.chapter == Chapter::Mine) else {
        return;
    };
    if let Some(at) = mission.place(Station::Pipe) {
        let rings = world.knock.push() > 0.2;
        canvas.aside(at, |canvas| draw_pipe(canvas, rings));
    }
    if let Some(at) = mission.place(Station::Stove) {
        canvas.aside(at, |canvas| draw_stove(canvas, age));
    }
}

/// Печка почты, которая топится. Начало координат — середина клетки, как у всех меток.
pub(crate) fn draw_stove(canvas: &mut Canvas, age: f64) {
    stove(&mut Pen(canvas), true, age);
}

/// Один её огонь: его темнота не гасит.
pub(crate) fn draw_fire(canvas: &mut Canvas, age: f64) {
    fire(&mut Pen(canvas), age);
}

/// Труба под её крыльцом. `rings` — по ней стучат.
pub(crate) fn draw_pipe(canvas: &mut Canvas, rings: bool) {
    things::pipe(&mut Pen(canvas), rings);
}

/// Глава в «Снегу» пройдена. В пятой все трое греются у печки, а в шестой остались там, где были.
fn at_home(world: &GameWorld, style: Style) -> Vec<Extra> {
    let mission = world
        .mission
        .as_ref()
        .filter(|mission| !mission.is_running());
    if let Some(mission) = mission.filter(|mission| mission.chapter == Chapter::Mine) {
        let party = TRIO.into_iter().zip(&mission.party);
        let is_led = true;
        let cats = party.map(|(station, &at)| Extra {
            station,
            at,
            is_led,
        });
        return cats.collect();
    }
    let snowy = mission.filter(|mission| mission.chapter == Chapter::Snow);
    let Some(stove) = snowy.and_then(|mission| mission.place(Station::Stove)) else {
        return Vec::new();
    };
    let places = match style {
        Style::Ours => WARM,
        Style::Godot => [-21.0, 0.0, 21.0],
    };
    let places = TRIO.into_iter().zip(places);
    let cats = places.map(|(station, x)| Extra {
        station,
        at: stove.offset(x, 0.0),
        is_led: false,
    });
    cats.collect()
}

/// Над какими станциями качаются стрелки «иди сюда» и на какой высоте их острие. Третий ящик у котолёта
/// меняют по желанию, стрелки над ним нет.
pub fn pins(world: &GameWorld) -> Vec<(Vec2, f64)> {
    let Some(mission) = stage(world) else {
        return Vec::new();
    };
    let spots = mission.chapter.book().spots.iter();
    let waits = |station: Station| mission.is_open(station) && !mission.has(station);
    // Дела в самом мире показывает рамка карточки: она знает, какой блок копать и к какой опоре идти.
    let spots = spots.filter(|spot| spot.device != Device::Bare);
    let stations = spots.map(|spot| spot.station);
    let stations = stations.filter(|&station| waits(station) && !is_bare(station));
    let pins = stations.filter_map(|station| {
        let tip = if is_yard(mission.chapter, station) {
            HIGH_TIP
        } else {
            TIP
        };
        Some((mission.place(station)?, tip))
    });
    pins.collect()
}

/// Стрелка с обводкой, чтобы её было видно и на снегу. `at` — станция, `tip` — высота острия.
pub fn pin(canvas: &mut Canvas, at: Vec2, tip: f64, age: f64) {
    let tip = at.offset(0.0, tip + sin(age * 3.0) * 2.0);
    canvas.aside(tip, |canvas| {
        let mut pen = Pen(canvas);
        pen.shape(&[(0.0, 2.0), (-7.0, -8.0), (7.0, -8.0)], INK);
        pen.shape(&[(0.0, 0.0), (-5.0, -7.0), (5.0, -7.0)], AMBER);
    });
}

pub(super) fn crate_at(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.rect((x - 7.0, y - 7.0, 14.0, 11.0), WOOD);
    pen.rect((x - 2.0, y - 7.0, 3.0, 11.0), AMBER);
    pen.frame((x - 7.0, y - 7.0, 14.0, 11.0), 1.0, INK);
}

/// Сани с грузом: он едет до ангара.
fn sled(canvas: &mut Canvas, found: &[Station], braked: bool, style: Style) {
    let mut pen = Pen(canvas);
    pen.line((-14.0, 6.0), (13.0, 6.0), 2.0, LIGHT);
    pen.line((13.0, 6.0), (17.0, 2.0), 2.0, LIGHT);
    pen.rect((-12.0, 0.0, 24.0, 5.0), WOOD);
    if !found.contains(&Station::Unload) {
        for (station, x) in [(Station::Coal, -7.0), (Station::Lens, 7.0)] {
            match style {
                _ if !found.contains(&station) => {}
                Style::Ours => things::marked_crate(&mut pen, (x, -4.0), station),
                Style::Godot => crate_at(&mut pen, (x, -3.0)),
            }
        }
    }
    if braked {
        pen.line((-11.0, 2.0), (-14.0, 9.0), 2.0, AMBER);
    }
}

impl Prop<'_> {
    fn has(&self, station: Station) -> bool {
        self.found.contains(&station)
    }

    /// Котика здесь нет: у метки с котиком рисуем только то, что стоит рядом с ним.
    pub fn draw(&self, canvas: &mut Canvas, style: Style) {
        use Station::*;
        let mut pen = Pen(canvas);
        if style == Style::Ours && things::draw(&mut pen, self) {
            return;
        }
        let is_done = self.has(self.station);
        match (self.chapter, self.station, self.device) {
            // Маяк — сам фонарь на башне, он за клетками мира.
            (Chapter::Snow, Beacon, _) => {}
            (Chapter::Snow, Stove, _) => stove(&mut pen, is_done, self.age),
            (Chapter::Snow, Reply, _) => telescope(&mut pen),
            (Chapter::Cargo, Order, _) => board(&mut pen),
            (Chapter::Cargo, Timber, _) => canopy(&mut pen, is_done),
            (Chapter::Cargo, Gate, _) => gate(&mut pen, is_done),
            (Chapter::Cargo, Tracks, _) => shelf(&mut pen),
            (_, Table, Device::Cat) => table(&mut pen),
            (_, _, Device::Cat) => {}
            (_, _, Device::Shutter) => shutter(&mut pen, is_done),
            (_, station, Device::Load) => self.cargo(&mut pen, station),
            (_, _, Device::Kit | Device::Order | Device::Glass | Device::Forge | Device::Hull) => {
                crate_at(&mut pen, (0.0, 0.0));
            }
            (_, _, Device::Scope | Device::Bearing | Device::Cross) => telescope(&mut pen),
            (_, _, device) if device.is_ray() => telescope(&mut pen),
            (_, _, Device::Observe) => {
                pen.line((-12.0, 5.0), (10.0, 5.0), 2.0, LIGHT);
                if blinks(self.age) {
                    pen.line((-4.0, 3.0), (6.0, 3.0), 2.0, AMBER);
                }
            }
            (_, _, Device::Bare | Device::Act) => {}
            _ => {
                pen.rect((-2.0, -10.0, 4.0, 17.0), WOOD);
                pen.rect((-9.0, -14.0, 18.0, 10.0), INK);
                pen.line((-6.0, -9.0), (5.0, -9.0), 1.0, LIGHT);
            }
        }
    }

    /// Ящики там, где груз сейчас: погрузили — у станции пусто, а разгрузили — оба у ангара, пока их не
    /// убрали в котолёт. До разгрузки у ангара поддон.
    fn cargo(&self, pen: &mut Pen, station: Station) {
        let is_done = self.has(station);
        let crates = match (station, is_done) {
            (Station::Unload, true) if self.has(Station::Hull) => vec![],
            (Station::Unload, true) => vec![(-7.0, 0.0), (8.0, 0.0)],
            (Station::Unload, false) => {
                pen.rect((-11.0, 4.0, 22.0, 3.0), WOOD);
                pen.frame((-11.0, 4.0, 22.0, 3.0), 1.0, INK);
                vec![]
            }
            (_, true) => vec![],
            (_, false) => vec![(0.0, 0.0)],
        };
        for place in crates {
            crate_at(pen, place);
        }
    }
}

/// Стол с пирогом у Бабушки.
fn table(pen: &mut Pen) {
    pen.rect((5.0, -3.0, 17.0, 2.0), WOOD);
    pen.rect((7.0, -1.0, 2.0, 8.0), WOOD);
    pen.rect((18.0, -1.0, 2.0, 8.0), WOOD);
    pen.rect((9.0, -4.0, 9.0, 5.0), Rgba::opaque(0xD59A91));
    pen.rect((11.0, -7.0, 3.0, 3.0), AMBER);
}

/// Окно кузницы: светит, пока не закрыли ставню.
fn shutter(pen: &mut Pen, is_shut: bool) {
    pen.rect((-9.0, -18.0, 18.0, 18.0), WOOD);
    pen.rect((-6.0, -15.0, 12.0, 12.0), if is_shut { INK } else { AMBER });
    if is_shut {
        for y in [-14.0, -10.0, -6.0] {
            pen.line((-6.0, y), (6.0, y), 2.0, WOOD);
        }
    }
}

pub(super) fn telescope(pen: &mut Pen) {
    pen.line((0.0, -7.0), (-6.0, 6.0), 2.0, WOOD);
    pen.line((0.0, -7.0), (6.0, 6.0), 2.0, WOOD);
    pen.line((-8.0, -4.0), (9.0, -13.0), 5.0, INK);
    pen.disk((9.0, -13.0), 3.0, LIGHT);
}

/// Доска заказов на двух столбиках, на ней три листка — заказы с кнопок окна.
fn board(pen: &mut Pen) {
    pen.rect((-14.0, -4.0, 3.0, 12.0), WOOD_DARK);
    pen.rect((11.0, -4.0, 3.0, 12.0), WOOD_DARK);
    pen.rect((-17.0, -19.0, 34.0, 16.0), WOOD);
    pen.frame((-17.0, -19.0, 34.0, 16.0), 1.0, INK);
    for x in [-14.0, -4.0, 6.0] {
        pen.rect((x, -17.0, 8.0, 11.0), PAPER);
        pen.rect((x + 3.0, -18.0, 2.0, 2.0), Rgba::opaque(0xD0574E));
    }
}

/// Навес на двух столбах; под ним две балки, пока их не взяли.
fn canopy(pen: &mut Pen, is_taken: bool) {
    pen.line((-15.0, 8.0), (-15.0, -15.0), 2.0, WOOD_DARK);
    pen.line((15.0, 8.0), (15.0, -11.0), 2.0, WOOD_DARK);
    let roof = [(-19.0, -18.0), (19.0, -13.0), (19.0, -10.0), (-19.0, -15.0)];
    pen.shape(&roof, Rgba::opaque(0x6A4F3F));
    if is_taken {
        return;
    }
    for beam in [(-12.0, 3.0, 24.0, 4.0), (-10.0, -1.0, 20.0, 4.0)] {
        pen.rect(beam, WOOD);
        pen.frame(beam, 1.0, INK);
    }
}

/// Ворота в каменной стене: решётка опущена, пока воду не спустили.
fn gate(pen: &mut Pen, is_open: bool) {
    pen.rect((-18.0, -16.0, 36.0, 24.0), STONE_DARK);
    pen.line((-18.0, -8.0), (18.0, -8.0), 1.0, INK);
    pen.line((-18.0, 0.0), (18.0, 0.0), 1.0, INK);
    pen.rect((-8.0, -10.0, 16.0, 18.0), Rgba::opaque(0x1F2733));
    let low = if is_open { -6.0 } else { 8.0 };
    for x in [-6.0, -2.0, 2.0, 6.0] {
        pen.line((x, -10.0), (x, low), 2.0, AMBER);
    }
    pen.line((-8.0, low - 3.0), (8.0, low - 3.0), 2.0, AMBER);
}

/// Пустая полка, и от неё по земле уходит след колёс.
fn shelf(pen: &mut Pen) {
    const RUT: Rgba = Rgba::opaque(0x3A2E2A);
    pen.rect((-18.0, -12.0, 16.0, 3.0), WOOD);
    pen.line((-16.0, -9.0), (-13.0, -5.0), 2.0, WOOD_DARK);
    pen.line((-6.0, -9.0), (-3.0, -5.0), 2.0, WOOD_DARK);
    for x in [-2.0, 4.0, 10.0, 16.0] {
        pen.line((x, 5.0), (x + 4.0, 5.0), 2.0, RUT);
        pen.line((x + 2.0, 8.0), (x + 6.0, 8.0), 2.0, RUT);
    }
}

/// Огонь за дверцей печки.
const FIREBOX: (f64, f64, f64, f64) = (-5.0, -2.0, 10.0, 7.0);

fn fire(pen: &mut Pen, age: f64) {
    pen.rect(FIREBOX, AMBER);
    let glow = 6.0 * (1.0 + 0.25 * sin(age * 9.0));
    pen.disk((0.0, 1.0), glow, Rgba::rgb(1.0, 0.7, 0.3).alpha(0.3));
}

/// Печка почты Снега; разожгли — за дверцей огонь.
fn stove(pen: &mut Pen, is_lit: bool, age: f64) {
    pen.rect((-9.0, -6.0, 18.0, 14.0), INK);
    pen.rect((-10.0, -8.0, 20.0, 3.0), IRON);
    pen.rect((-4.0, -22.0, 5.0, 15.0), IRON);
    if is_lit {
        fire(pen, age);
    } else {
        pen.rect(FIREBOX, Rgba::opaque(0x2A262E));
    }
    pen.rect((-8.0, 8.0, 3.0, 2.0), INK);
    pen.rect((5.0, 8.0, 3.0, 2.0), INK);
}
