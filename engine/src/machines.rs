//! Рисунки построек: `_draw` из scripts/machines/*.gd.
//!
//! Кисть [`Pen`] получает только то, что видно снаружи: куда постройка повёрнута, горит ли,
//! сколько в ней лежит. Начало координат холста — середина клетки.

mod building;
mod clockwork;
mod home;
mod light;
mod logic;
mod mail;
pub mod marks;
mod plates;
mod rays;
mod robot;
mod sign;
mod stall;
mod toys;
mod work;

pub use building::Album;
pub use clockwork::{Clockwork, ROW as TAPE_ROW};
pub use home::{Cauldron, Lock, Oven, Press, SporeBed, Storage, Worm, LOCKED};
pub(crate) use light::RAINBOW;
pub use light::{screen_back, Bud, Burner, Ember, Glow, Screen};
pub(crate) use light::{LEAF, PALE, STEM, STEM_D};
pub(crate) use logic::DIGITS;
pub use logic::{Dispenser, Neuron};
pub use mail::land_mark;
pub use plates::{stock, Ladder, Plate};
pub use rays::{lantern, rays};
pub use sign::{Wins, PLATE};
pub use work::{order, Cart};

use crate::{
    art::pal::{
        BED as SOOT, BIO, FRAME, HAZARD, METAL, METAL_D, METAL_HI, S_TOP as LICHEN,
        S_TOP2 as LICHEN_HI,
    },
    beams::Signal,
    canvas::{Canvas, Rect},
    cat,
    catalog::{Catalog, Item, Machine, Rgba},
    hash,
    pixels::Image,
    world::{work::Job, GameWorld, Work},
};
use alloc::rc::Rc;

/// Лампа «выключено»: единственный красный у машин.
const LAMP_OFF: Rgba = Rgba::opaque(0xE0503C);
/// Корпус постройки, которая не работает.
const METAL_OFF: Rgba = Rgba::opaque(0xC9C3B5);
/// Корпус во всю клетку.
const BODY: Place = [-8, -8, 16, 16];

/// Место и размер прямоугольника.
type Place = [i8; 4];

pub struct Pen<'a> {
    canvas: &'a mut Canvas,
    crew: Option<cat::patch::Stitch<'a>>,
    /// Столбцы корпуса, где на верхней кромке пророс лишайник.
    moss: u16,
    /// Секунды: языки огня, пузыри, мигание.
    time: f64,
    /// Во сколько раз крупнее значки, которые читают: на телефоне вдвое.
    big: f32,
}

impl<'a> Pen<'a> {
    /// Рисуем постройку, которая стоит в клетке `(x, y)`: от клетки зависит узор лишайника.
    pub fn new(canvas: &'a mut Canvas, (x, y): (i32, i32), time: f64) -> Self {
        let seed = hash::vector2i(x, y) & 0x7fff_ffff;
        let grows = |k: &u32| seed >> k & 3 == 0 || (u64::from(seed) + u64::from(k * 7)) % 11 == 0;
        Self {
            canvas,
            crew: None,
            moss: (0..16).filter(grows).map(|k| 1 << k).sum(),
            time,
            big: 1.,
        }
    }

    /// Форма хозяина постройки. У значков на панели её нет.
    pub fn with_crew(self, crew: Option<cat::patch::Stitch<'a>>) -> Self {
        Self { crew, ..self }
    }

    /// Рисуем для телефона: лента заводного котика вдвое крупнее.
    pub fn for_phone(self, phone: bool) -> Self {
        Self {
            big: scale(phone),
            ..self
        }
    }

    fn rect(&mut self, x: f64, y: f64, w: f64, h: f64, color: Rgba) {
        let [x, y, w, h] = [x, y, w, h].map(|v| v as f32);
        self.canvas.rect(Rect::new(x, y, w, h), color);
    }

    fn part(&mut self, place: Place, color: Rgba) {
        let [x, y, w, h] = place.map(f32::from);
        self.canvas.rect(Rect::new(x, y, w, h), color);
    }

    /// Прямоугольники по порядку, последний сверху.
    fn parts(&mut self, parts: &[(Rgba, Place)]) {
        for &(color, place) in parts {
            self.part(place, color);
        }
    }

    /// Кремовый короб: тёмная кромка, блик сверху, жёлтая разметка внизу и лишайник.
    fn body(&mut self, place: Place, on: bool, hazard: bool) {
        let [x, y, w, h] = place;
        let enamel = if on { METAL } else { METAL_OFF };
        self.parts(&[
            (METAL_D, place),
            (enamel, inset(place)),
            (METAL_HI, [x + 1, y + 1, w - 2, 1]),
        ]);
        if hazard {
            let right = x + w - 1;
            for from in (x + 1..right).step_by(4) {
                self.part([from, y + h - 3, (right - from).min(2), 1], HAZARD);
            }
        }
        let moss = self.moss;
        for k in (0..w.min(16)).filter(|k| moss >> k & 1 == 1) {
            self.part([x + k, y - 1, 1, 2], LICHEN);
            if k % 3 == 0 {
                self.part([x + k, y - 2, 1, 1], LICHEN_HI);
            }
        }
    }

    /// Лампа состояния, `(x, y)` — её середина.
    fn lamp(&mut self, x: f64, y: f64, color: Rgba) {
        self.rect(x - 2., y - 2., 4., 4., FRAME);
        self.rect(x - 1., y - 1., 2., 2., color);
    }

    /// Полоска готовности.
    fn progress(&mut self, y: f64, share: f64) {
        self.rect(-6., y, 12., 2., SOOT.alpha(0.8));
        self.rect(-6., y, 12. * share, 2., BIO);
    }
}

/// Кто поверх кого: нажимная плитка под лапами, за ней лежанка и большие вывески, потом
/// остальные. Все они за спиной у героя (`z_index`).
pub fn layer(kind: Machine) -> u8 {
    match kind {
        Machine::Plate => 1,
        Machine::CatBed | Machine::Scoreboard | Machine::SkiRental => 2,
        _ => 3,
    }
}

/// Что висит над постройкой: звёзды прилавка, доска и ящик почты, лента заводного котика. Таблички и клавиша
/// E встают выше. Начало координат — середина клетки.
pub fn signs(world: &GameWorld, i: usize, phone: bool) -> impl Iterator<Item = Rect> {
    let signs = match &world.buildings[i].work {
        Work::Place(place) => match &place.job {
            Job::Stall(stall) => stall::signs(place, stall),
            _ => [None; 3],
        },
        Work::Mail(pad) => mail::signs(world, i, pad),
        Work::Console(console) => clockwork::signs(console, scale(phone)),
        Work::Charge(charge) if charge.burns() => [Some(toys::COUNTDOWN), None, None],
        _ => [None; 3],
    };
    signs.into_iter().flatten()
}

/// Что игра рисует на значке постройки: её саму в покое, а высокие — уменьшенными в клетку.
/// `coal` — значок угля, он наклеен на ящик червя.
pub fn portrait(kind: Machine, catalog: &Catalog, coal: &Rc<Image>) -> Canvas {
    let mut canvas = Canvas::default();
    let mut pen = Pen::new(&mut canvas, (0, 0), 0.);
    match kind {
        Machine::Chest => pen.chest(Lock::None, false),
        Machine::KeeperPost => pen.keeper_post(),
        Machine::Burner => pen.burner(&Burner {
            dir: 0,
            color: 0,
            off: false,
            burn: 0.,
            stock: 0,
        }),
        Machine::Pharos => pen.pharos(0, false, false),
        Machine::Mirror => pen.mirror(0, false),
        Machine::Mixer => pen.mixer(0, 0),
        Machine::Prism => pen.prism(0),
        // Игра снимает значки днём: солнце успевает зажечь коллектор, огонёк и датчик.
        Machine::Collector => pen.collector(0, true),
        // Пустой накопитель читался бы как дверь: на значке он жёлтый и заряжен на две трети.
        Machine::Accumulator => pen.accumulator(0, 3, 0.7, false, false),
        Machine::Siren => pen.siren(0., false),
        Machine::RainbowCore => pen.rainbow_core_icon(),
        Machine::SporeBed => pen.spore_bed(&SporeBed {
            dir: 0,
            lit: false,
            tray: 0,
            grow: 0.,
        }),
        Machine::Press => pen.press(&Press {
            dir: 0,
            working: false,
            queued: 0,
            output: 0,
            blocked: false,
            progress: 0.,
            flash: 0.,
        }),
        Machine::Storage => pen.storage(Storage::Idle),
        Machine::CatBed => {
            pen.cat_bed();
            pen.cat_bed_front();
        }
        Machine::Ember => pen.ember(&Ember {
            dir: 0,
            color: 1,
            on: true,
            sunny: true,
            coal: 0,
        }),
        Machine::ColorGlass => pen.color_glass(1, true),
        Machine::Shutter => pen.shutter(0, false, false, false),
        Machine::Lever => pen.lever(false, false),
        Machine::Button => pen.button(false),
        Machine::Pylon => pen.pylon_icon(),
        Machine::Scoreboard => pen.scoreboard_icon(),
        Machine::SkiRental => pen.rental_icon(),
        Machine::Goal => pen.goal_icon(),
        Machine::Hoop => pen.hoop_icon(),
        Machine::Plate => pen.plate_icon(),
        Machine::Sensor => pen.sensor(0, true),
        Machine::SignalLamp => pen.signal_lamp(3, false),
        Machine::Piano => pen.piano(0, false, 0.),
        Machine::Launcher => pen.launcher(true),
        Machine::Latch => pen.latch(false, Signal { dir: 0, color: 1 }),
        Machine::Delay => pen.delay(0, 0),
        Machine::Blinker => pen.blinker(0, true, false),
        Machine::Dispenser => pen.dispenser(&Dispenser {
            dir: 0,
            lit: false,
            empty: false,
            waits: false,
            gift: false,
            flash: 0.,
        }),
        Machine::Neuron => pen.neuron(&Neuron {
            dir: 0,
            weights: [0; 4],
            firing: false,
            lit: [false; 4],
        }),
        Machine::WormBurrow => pen.burrow_icon(cat::Look(0).fur()),
        Machine::WormFeeder => pen.feeder(&[false; 8]),
        Machine::RequestBox => pen.request_box(coal, false, false),
        Machine::Basket => pen.basket(true),
        Machine::Cart => {
            pen.cart(&Cart {
                dir: 0,
                at: Cart::ICON,
                cargo: Some(Rgba::opaque(0x8E9AA8)),
            });
        }
        Machine::Pail => pen.pail(1, 24, false, 0),
        Machine::Stall => pen.stall(2, false, true),
        Machine::Rod => pen.rod(false, true),
        Machine::Barrel => pen.barrel(2),
        Machine::Mail => pen.mail(false),
        Machine::Bench => pen.bench(),
        Machine::Guard => pen.guard(true, false),
        Machine::Oven => {
            let look = Oven {
                baking: false,
                bake: 0,
                sets: 2,
                progress: 0.,
            };
            pen.oven(&look, true);
        }
        Machine::OrderBox => pen.order_box(false),
        Machine::Counter => pen.counter(0, 0, None),
        Machine::Lumber => pen.lumber(true),
        Machine::Clockwork => pen.clockwork_icon(),
        Machine::LightBud => {
            let look = Bud {
                grow: 0.,
                picked: false,
                tint: Glow::None,
                open: false,
                lit: 0,
                voice: None,
            };
            pen.light_bud(&look, true);
        }
        Machine::FlowerLamp => pen.flower_lamp(Glow::Beam(3), false),
        Machine::Cauldron => {
            let look = Cauldron {
                brewing: false,
                studs: 0,
                pot: &[Item::FLOWER, Item::APPLE].map(|gift| catalog.item(gift).color),
                puff: None,
            };
            pen.cauldron(&look, true);
        }
        Machine::Dynamite => pen.dynamite(None),
        Machine::AtomBomb => pen.atom_bomb(None),
        Machine::Screen => pen.screen_icon(),
        Machine::Statue => pen.statue_icon(),
    }
    canvas
}

fn scale(phone: bool) -> f32 {
    if phone {
        2.
    } else {
        1.
    }
}

/// Прямоугольник на точку уже с каждой стороны.
fn inset([x, y, w, h]: Place) -> Place {
    [x + 1, y + 1, w - 2, h - 2]
}
