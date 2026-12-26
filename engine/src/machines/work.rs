//! Места работников, прилавок, почта и копилка. Котика рисует его место, как и в игре.

use super::{plates, Pen, LAMP_OFF};
use crate::{
    art::pal::{BEAM, BIO, FRAME, HAZARD, METAL, METAL_D, METAL_HI, SCREEN, WOOD, WOOD_D, WOOD_HI},
    beams::{self, STEPS},
    canvas::{Canvas, Rect},
    catalog::{balance::GUARD_RADIUS, Item, Machine, Rgba},
    math::{round, sin, Vec2},
    ninja::Clan,
    pixels::Grid,
    terrain::tile::ICE,
    worker::{self, Act, Worker},
    world::{
        work::{Cast, Duty, Job, Rod, Why, Workplace, RING, SPLASH},
        GameWorld,
    },
};
use core::f64::consts::TAU;

/// Чем занят заводной котик.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Clockwork {
    Idle,
    Running,
    /// Лента дошла до конца.
    Done,
    /// Упёрся и ждёт помощи.
    Stuck,
}

/// Стоянка тележки и сама тележка.
#[derive(Clone, Copy, Debug)]
pub struct Cart {
    /// Куда возит.
    pub dir: u8,
    /// Где тележка: от середины клетки стоянки. `None` — в дыму вместе с котиком.
    pub at: Option<Vec2>,
    /// Цвет груза, если она не пуста.
    pub cargo: Option<Rgba>,
}

impl Cart {
    /// Без дела она стоит у столбика, а на значке ближе к нему, чтобы влезть в клетку.
    pub const PARKED: Option<Vec2> = Some(Vec2 { x: 7., y: 4. });
    pub const ICON: Option<Vec2> = Some(Vec2 { x: 1., y: 4. });
}

const APPLE: Rgba = Rgba::opaque(0xE03A3A);
const APPLE_HI: Rgba = Rgba::opaque(0xFF8A7A);
/// Светлое дерево верстака, пенька и прилавка.
const OAK: Rgba = Rgba::opaque(0xB07A48);
const OAK_D: Rgba = Rgba::opaque(0x7A5230);
const OAK_HI: Rgba = Rgba::opaque(0xD8A66C);
const IRON: Rgba = Rgba::opaque(0x6B7486);
const STEEL: Rgba = Rgba::opaque(0x9AA4B4);
const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const RED: Rgba = Rgba::opaque(0xE0483E);
const GOLD: Rgba = Rgba::opaque(0xFFD24A);
const FISH: Rgba = Rgba::opaque(0x6FB8E8);
const FISH_D: Rgba = Rgba::opaque(0x4E8FC0);
/// Леска.
const LINE: Rgba = Rgba {
    a: 0.9,
    ..Rgba::rgb(0.92, 0.92, 0.96)
};
/// Груз тележки, о котором ничего не известно.
const LOAD: Rgba = Rgba::opaque(0x8E9AA8);
/// Белая эмаль ракеты и копилки.
const HULL: Rgba = Rgba::opaque(0xF4EEE6);
const HULL_D: Rgba = Rgba::opaque(0xC9C3B5);

/// Работник, каким он стоит у места или идёт по дороге.
fn figure(place: &Workplace) -> Option<Worker> {
    let cat = place.worker?;
    Some(Worker {
        name: cat.name,
        facing: place.stand.facing,
        act: act(place),
        cargo: None,
        pushes: false,
        joy: place.joy,
    })
}

/// Чем работник занят в этом кадре.
fn act(place: &Workplace) -> Act {
    match place.duty {
        Duty::Sleeps => Act::Sleeps,
        Duty::Works | Duty::Comes => Act::Walks,
        Duty::Hungry => Act::Hungry,
        _ if place.why.is_some_and(|why| why != Why::Stop) => Act::Puzzled,
        _ => Act::Stands,
    }
}

/// Приказ луча — знаком в углу клетки: красный квадрат «стой», зелёная стрелка «сюда», белый
/// полумесяц «ночная смена». Форма у каждого своя: цвет различают не все (ADR-030). У ящика
/// заказа над углом табличка, и знак стоит на самом ящике.
pub fn order(canvas: &mut Canvas, kind: Machine, light: u8) {
    const STOP: Rgba = Rgba::opaque(0xFF5A5A);
    const CALL: Rgba = Rgba::opaque(0x6BE86B);
    const NIGHT: Rgba = Rgba::opaque(0xF4F0FF);
    let (color, sign): (Rgba, &[[i8; 4]]) = match light {
        light if light & beams::RED != 0 => (STOP, &[[1, 1, 4, 4]]),
        light if light & beams::GREEN != 0 => (CALL, &[[2, 0, 2, 6], [1, 1, 4, 1], [0, 2, 6, 1]]),
        light if light & beams::BLUE != 0 => (NIGHT, &[[1, 0, 3, 1], [0, 1, 2, 4], [1, 5, 3, 1]]),
        _ => return,
    };
    let (left, top) = match kind {
        Machine::OrderBox => (2., -6.),
        _ => (4., -11.),
    };
    let mut part = |[x, y, w, h]: [i8; 4], color| {
        let (x, y) = (left + f32::from(x), top + f32::from(y));
        canvas.rect(Rect::new(x, y, w.into(), h.into()), color);
    };
    part([-1, -1, 8, 8], OUTLINE);
    sign.iter().for_each(|&place| part(place, color));
}

impl Pen<'_> {
    /// Корзина и её сборщик: обратно он несёт плод.
    pub(super) fn picker(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        self.basket(place.moved > 0);
        let cargo = place.stand.returns.then_some(APPLE);
        let cat = figure(place).map(|cat| Worker { cargo, ..cat });
        self.worker(world, i, place.stand.at, cat);
    }

    /// Пенёк и лесоруб: обратно он несёт бревно.
    pub(super) fn feller(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        self.lumber(place.moved > 0);
        let cargo = place.stand.returns.then_some(OAK);
        let cat = figure(place).map(|cat| Worker { cargo, ..cat });
        self.worker(world, i, place.stand.at, cat);
    }

    /// Ящик заказа и носильщик: обратно он несёт свёрток с вещью.
    pub(super) fn porter(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        self.order_box(false);
        let cargo = match &place.job {
            Job::Box(orders) if place.stand.returns => Some(match orders.errand.item {
                Item::NONE => OAK_HI,
                item => world.catalog.item(item).color,
            }),
            _ => None,
        };
        let cat = figure(place).map(|cat| Worker { cargo, ..cat });
        self.worker(world, i, place.stand.at, cat);
    }

    /// Верстак и мастер: за работой он стоит и стучит молотком.
    pub(super) fn crafter(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        self.bench();
        let works = place.duty == Duty::Works;
        let knock = if works {
            round(sin(self.time * 9.).abs())
        } else {
            0
        };
        let cat = figure(place).map(|cat| Worker {
            act: if works { Act::Stands } else { cat.act },
            ..cat
        });
        let feet = place.feet().offset(0., -f64::from(knock));
        self.worker(world, i, feet, cat);
        if works && cat.is_some() {
            let y = -8 + knock as i8 * 4;
            self.parts(&[
                (IRON, [-3, y, 4, 3]),
                (STEEL, [-3, y, 4, 1]),
                (OAK_D, [-5, y + 1, 2, 1]),
            ]);
        }
    }

    /// Удочка и рыбак: он стоит за ней лицом к воде. Леска тянется к поплавку, над водой — табличка
    /// запаса.
    pub(super) fn angler(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        let Job::Rod(rod) = &place.job else { return };
        let left = rod.water.0 < 0;
        let share = world.buildings[i].progress;
        let fishes = place.worker.is_some() && place.duty == Duty::Works;
        let is_cast = fishes || rod.cast != Cast::Idle;
        let is_dry = rod.water == (0, 0);
        self.rod(left, is_dry || !is_cast);
        if !is_dry {
            let bites = fishes && (0.45..0.55).contains(&share);
            self.float(world, i, rod, is_cast, bites);
        }
        let cat = figure(place).filter(|_| place.duty == Duty::Comes);
        let cat = cat.or_else(|| {
            Some(Worker {
                facing: if left { -1 } else { 1 },
                act: if fishes { Act::Stands } else { act(place) },
                cargo: (fishes && share >= 0.55).then_some(FISH),
                ..figure(place)?
            })
        });
        self.worker(world, i, place.feet(), cat);
    }

    /// Всё, что удочка рисует над водой. `bites` — клюёт у рыбака.
    fn float(&mut self, world: &GameWorld, i: usize, rod: &Rod, is_cast: bool, bites: bool) {
        const LIGHT: Rgba = Rgba::opaque(0xFFF4EA);
        const DARK: Rgba = Rgba::opaque(0x1E4A6E);
        const CHIP: Rgba = Rgba::opaque(0xF2FBFF);
        const CRUMB: Rgba = Rgba::opaque(0xF2C84A);
        let side = if rod.water.0 < 0 { -1. } else { 1. };
        let cell = world.buildings[i].cell;
        let (across, down) = rod.water;
        // Подо льдом поплавок стоит в лунке.
        let is_ice = |up: &i32| world.cells.tile(cell.x + across, cell.y + down - up) == ICE;
        let ice = (1..=down).take_while(is_ice).count() as i32;
        let (x, y) = (f64::from(across * 16), f64::from((down - ice) * 16 - 8));
        let hero_bites = matches!(rod.cast, Cast::Bites(_));
        if ice > 0 {
            self.rect(x - 5., y, 11., 2., DARK);
            self.rect(x - 3., y + 2., 7., 1., DARK);
            self.rect(x - 7., y - 2., 3., 2., CHIP);
            self.rect(x + 5., y - 1., 3., 1., CHIP);
        }
        if is_cast {
            let bob = if bites || hero_bites {
                3
            } else {
                round(sin(self.time * 3.))
            };
            let float = y - 2. + f64::from(bob);
            let (tip, end) = (Vec2::new(7. * side, -7.), Vec2::new(x, float));
            Grid::line(self.canvas, tip, end, LINE, 1);
            self.rect(x - 1., float - 2., 3., 2., RED);
            self.rect(x - 1., float, 3., 2., LIGHT);
            // У героя клюёт: «!» над поплавком мигает.
            if hero_bites && self.time % 0.3 < 0.2 {
                plates::alarm(self.canvas, (x as f32 - 5., y as f32 - 22.));
            }
        }
        if rod.splash > 0. {
            let up = (SPLASH - rod.splash) * 20.;
            self.rect(x - 5., y - 2., 2., 2., LIGHT);
            self.rect(x + 4., y - 3., 2., 2., LIGHT);
            self.rect(x - 2., y - 6. - up, 5., 3., FISH);
            self.rect(x + 3., y - 7. - up, 2., 5., FISH_D);
        } else if rod.cap > 0 && !hero_bites {
            // Табличка сдвинута от берега: рыбака она не закроет.
            let at = Vec2::new(x + side * 12., y - 30.);
            plates::stock(self.canvas, at, rod.fish, rod.cap);
        }
        if rod.is_fed {
            for k in 0..3 {
                let ahead = side * (5. + f64::from(k) * 4.);
                self.rect(x + ahead, y + 1. + f64::from(k % 2), 2., 1., CRUMB);
            }
        }
    }

    /// Пост и сторож: на обходе он несёт фонарь, а от звона расходится круг.
    pub(super) fn watchman(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        const SOUND: Rgba = Rgba::rgb(1.0, 0.9, 0.5);
        self.guard(place.is_on_duty(), true);
        let cargo = (place.duty == Duty::Works).then_some(GOLD);
        let cat = figure(place).map(|cat| Worker { cargo, ..cat });
        self.worker(world, i, place.feet(), cat);
        let Job::Guard(guard) = &place.job else {
            return;
        };
        if guard.ring > 0. {
            let share = 1. - guard.ring / RING;
            let radius = f64::from(GUARD_RADIUS * 16) * share;
            let color = SOUND.alpha(0.35 * (1. - share));
            self.canvas
                .arc(Vec2::default(), radius, (0., TAU), 48, 1.5, color);
        }
    }

    /// Тележка и возчик. Котик катит её перед собой, а по стене несёт над головой. Берёт он её только
    /// в ходку: пока идёт сюда с прежнего места, она стоит.
    pub(super) fn hauler(&mut self, world: &GameWorld, i: usize, place: &Workplace) {
        let dir = world.beams.placed()[i].dir;
        let (stand, hauls) = (place.stand, place.stand.walks && place.duty == Duty::Works);
        let ahead = STEPS[usize::from(dir & 3)].0;
        let facing = if stand.walks || ahead == 0 {
            stand.facing
        } else {
            ahead
        };
        let load = match place.job {
            Job::Cart(cart) if place.duty == Duty::Works && !stand.returns => Some(cart.cargo),
            _ => None,
        };
        self.cart(&Cart {
            dir,
            at: match stand.at {
                _ if !hauls => Cart::PARKED,
                _ if world.is_worker_inside(i) => None,
                feet if stand.climbs => Some(feet.offset(0., -26.)),
                feet => Some(feet.offset(11. * f64::from(facing), -4.)),
            },
            cargo: load.map(|load| match load.item {
                Item::NONE => LOAD,
                item => world.catalog.item(item).color,
            }),
        });
        let cat = figure(place).map(|cat| Worker {
            facing,
            pushes: hauls,
            ..cat
        });
        self.worker(world, i, stand.at, cat);
    }

    /// Котик у места `i`, лапками в точке `at`. Там, где камень, вместо него дым.
    fn worker(&mut self, world: &GameWorld, i: usize, at: Vec2, cat: Option<Worker>) {
        let Some(cat) = cat else { return };
        if world.is_worker_inside(i) {
            worker::smoke(self.canvas, at, self.time);
        } else {
            let clan = Clan::of(world.land.biome);
            worker::draw(self.canvas, at, &cat, &clan, self.time);
        }
    }

    /// `full` — сборщик уже что-то принёс.
    pub fn basket(&mut self, full: bool) {
        const WICKER: Rgba = Rgba::opaque(0xC89A5A);
        const DARK: Rgba = Rgba::opaque(0x8E6636);
        self.parts(&[
            (DARK, [-6, 1, 12, 7]),
            (WICKER, [-5, 2, 10, 5]),
            (DARK, [-5, 2, 1, 5]),
            (DARK, [-1, 2, 1, 5]),
            (DARK, [3, 2, 1, 5]),
            (Rgba::opaque(0xE6C088), [-6, 1, 12, 1]),
            (DARK, [-5, -3, 1, 4]),
            (DARK, [4, -3, 1, 4]),
            (DARK, [-5, -4, 10, 1]),
        ]);
        if full {
            for x in [-4, -1, 2] {
                self.parts(&[(APPLE, [x, -1, 3, 3]), (APPLE_HI, [x, -1, 1, 1])]);
            }
        }
    }

    pub fn cart(&mut self, look: &Cart) {
        const ARROW: Rgba = Rgba::opaque(0xFFE070);
        const WHEEL: Rgba = Rgba::opaque(0x3A3340);
        self.parts(&[
            (WOOD_D, [-1, -2, 2, 10]),
            (WOOD, [-4, -6, 8, 5]),
            (WOOD_HI, [-4, -6, 8, 1]),
        ]);
        let (x, y) = STEPS[usize::from(look.dir & 3)];
        let (x, y) = (f64::from(x) * 2., f64::from(y) * 2. - 3.5);
        self.rect(x - 1., y - 1., 2., 2., ARROW);
        self.rect(-0.5, -4., 1., 1., ARROW);
        let Some(at) = look.at else { return };
        let (x, y) = (at.x(), at.y());
        self.rect(x - 6., y - 3., 12., 5., WOOD_D);
        self.rect(x - 5., y - 2., 10., 3., WOOD);
        self.rect(x - 6., y - 3., 12., 1., WOOD_HI);
        self.rect(x - 5., y + 2., 3., 2., WHEEL);
        self.rect(x + 2., y + 2., 3., 2., WHEEL);
        if let Some(cargo) = look.cargo {
            self.rect(x - 4., y - 6., 8., 3., cargo);
            self.rect(x - 4., y - 6., 8., 1., cargo.lightened(0.3));
        }
    }

    pub fn bench(&mut self) {
        self.parts(&[
            (OAK_D, [-7, 0, 14, 3]),
            (OAK_HI, [-7, 0, 14, 2]),
            (OAK, [-6, 3, 2, 5]),
            (OAK, [4, 3, 2, 5]),
            (OAK_D, [-6, 5, 12, 1]),
            (IRON, [-6, -3, 4, 3]),
            (STEEL, [-5, -3, 2, 2]),
            (IRON, [-7, -2, 1, 1]),
            (STEEL, [2, -2, 4, 2]),
            (OAK_D, [3, -1, 1, 1]),
            (OAK, [0, -1, 3, 1]),
        ]);
    }

    /// Пост сторожа. `halo` — свет вокруг фонаря, у значка его нет.
    pub fn guard(&mut self, lit: bool, halo: bool) {
        if lit && halo {
            let lantern = Vec2::new(3.5, -1.);
            let glow = |green: f32, blue: f32, a: f64| Rgba::rgb(1.0, green, blue).alpha(a);
            self.canvas.disk(lantern, 15., glow(0.85, 0.4, 0.10));
            self.canvas.disk(lantern, 9., glow(0.9, 0.5, 0.16));
        }
        let flame = if lit { GOLD } else { Rgba::opaque(0x8A7A5A) };
        self.parts(&[
            (OAK_D, [-5, -7, 2, 15]),
            (OAK, [-5, -7, 1, 15]),
            (OAK_D, [-7, 7, 6, 1]),
            (OAK_D, [-5, -8, 10, 1]),
            (IRON, [3, -7, 1, 2]),
            (IRON, [1, -5, 6, 1]),
            (flame, [2, -4, 4, 5]),
            (IRON, [1, 1, 6, 1]),
        ]);
        if lit {
            self.part([3, -3, 2, 3], Rgba::opaque(0xFFF4C8));
        }
        self.parts(&[
            (IRON, [-2, -7, 1, 1]),
            (Rgba::opaque(0xE8A848), [-3, -6, 3, 2]),
            (IRON, [-2, -4, 1, 1]),
        ]);
    }

    /// Пенёк с топором. `log` — рядом лежит полено.
    pub fn lumber(&mut self, log: bool) {
        const RING: Rgba = Rgba::opaque(0xE8C48A);
        const BLADE: Rgba = Rgba::opaque(0xC8D0DC);
        self.parts(&[
            (WOOD_D, [-6, 2, 12, 6]),
            (WOOD, [-5, 2, 10, 5]),
            (WOOD_D, [-7, 7, 3, 1]),
            (WOOD_D, [4, 7, 3, 1]),
            (WOOD_D, [-3, 3, 1, 4]),
            (WOOD_D, [2, 4, 1, 3]),
            (OAK_HI, [-6, 0, 12, 2]),
            (RING, [-4, 0, 8, 1]),
            (RING, [-2, 1, 4, 1]),
        ]);
        for k in 0..6 {
            self.part([k - 1, -1 - k, 2, 1], WOOD_D);
        }
        self.parts(&[
            (BLADE, [-4, -3, 4, 3]),
            (Rgba::opaque(0x7A8496), [-4, -1, 4, 1]),
            (BLADE, [-5, -2, 1, 2]),
        ]);
        if log {
            self.parts(&[(OAK, [5, 5, 3, 3]), (OAK_HI, [5, 5, 3, 1])]);
        }
    }

    /// Удочка. `left` — вода слева, `is_wound` — леска смотана, и поплавок висит у кончика.
    pub fn rod(&mut self, left: bool, is_wound: bool) {
        let side = if left { -1 } else { 1 };
        let hook = -3 * side;
        self.parts(&[
            (OAK_D, [hook - 1, 1, 2, 7]),
            (OAK_D, [hook - 2, 0, 1, 2]),
            (OAK_D, [hook + 1, 0, 1, 2]),
        ]);
        for i in 0..14 {
            let x = (i - 6) * side - i8::from(left);
            let color = if i < 9 { OAK_D } else { OAK };
            self.part([x, 6 - i, 1, if i < 6 { 2 } else { 1 }], color);
        }
        self.part([-5 * side - 1, 3, 2, 2], STEEL);
        if !is_wound {
            return;
        }
        let tip = 7 * side;
        self.parts(&[
            (LINE, [tip, -7, 1, 5]),
            (RED, [tip - 1, -2, 2, 2]),
            (Rgba::opaque(0xFFF4EA), [tip - 1, 0, 2, 1]),
        ]);
    }

    /// Прилавок. Навес и вывеска богаче с каждой звездой, `night` — фонарики горят ярче.
    pub fn stall(&mut self, stars: u8, night: bool, icon: bool) {
        const CLOTH: Rgba = Rgba::opaque(0xF4EAD8);
        self.parts(&[
            (OAK_D, [-7, -6, 1, 7]),
            (OAK_D, [6, -6, 1, 7]),
            (OAK_D, [-8, 1, 16, 7]),
            (OAK, [-7, 2, 14, 5]),
            (OAK_D, [-3, 2, 1, 5]),
            (OAK_D, [1, 2, 1, 5]),
            (OAK_D, [5, 2, 1, 5]),
            (OAK_HI, [-8, 0, 16, 2]),
            (APPLE, [-5, -2, 2, 2]),
            (FISH, [-1, -2, 3, 2]),
            (FISH_D, [2, -3, 1, 3]),
            (GOLD, [4, -3, 2, 3]),
            (CLOTH, [-8, -8, 16, 3]),
            (CLOTH.darkened(0.18), [-8, -6, 16, 1]),
        ]);
        if stars >= 2 {
            for x in [-8, -4, 0, 4] {
                self.parts(&[(RED, [x, -8, 2, 3]), (RED.darkened(0.2), [x, -5, 2, 1])]);
            }
        }
        if stars >= 5 {
            self.part([-8, -8, 16, 1], GOLD);
        }
        if icon {
            return;
        }
        if stars >= 3 {
            self.parts(&[
                (OAK_D, [-5, -14, 10, 6]),
                (if stars >= 5 { GOLD } else { OAK_HI }, [-4, -13, 8, 4]),
                (FISH, [-2, -12, 3, 2]),
                (FISH_D, [1, -13, 1, 4]),
            ]);
        }
        if stars >= 4 {
            let glow = if night { 1.0 } else { 0.75 };
            for (x, light) in [(-5, GOLD), (-1, Rgba::opaque(0xFF6A8A)), (3, FISH)] {
                self.part([x, -5, 2, 2], light.alpha(glow));
            }
        }
        let y = if stars >= 3 { -21 } else { -15 };
        for k in 0..5 {
            let color = if k < stars {
                GOLD
            } else {
                Rgba::rgb(0.16, 0.13, 0.17).alpha(0.85)
            };
            let x = -14 + k as i8 * 6;
            self.parts(&[
                (color, [x + 2, y, 1, 1]),
                (color, [x + 1, y + 1, 3, 1]),
                (color, [x, y + 2, 5, 1]),
                (color, [x + 1, y + 3, 3, 1]),
                (color, [x + 1, y + 4, 1, 1]),
                (color, [x + 3, y + 4, 1, 1]),
            ]);
        }
    }

    /// Площадка почтовой ракеты. `away` — ракета в пути.
    pub fn mail(&mut self, away: bool) {
        const PAD: Rgba = Rgba::opaque(0x4A5262);
        self.parts(&[(PAD, [-8, 4, 16, 4]), (IRON, [-8, 4, 16, 1])]);
        for x in [-7, -3, 1, 5] {
            self.part([x, 6, 2, 1], GOLD);
        }
        if away {
            return;
        }
        self.parts(&[
            (OUTLINE, [-4, -13, 8, 17]),
            (HULL, [-3, -12, 6, 15]),
            (HULL_D, [1, -12, 2, 15]),
            (OUTLINE, [-3, -16, 6, 4]),
            (RED, [-2, -15, 4, 3]),
            (RED, [-1, -17, 2, 2]),
            (OUTLINE, [-2, -8, 4, 4]),
            (FISH, [-1, -7, 2, 2]),
            (RED, [-6, -1, 3, 5]),
            (RED, [3, -1, 3, 5]),
            (Rgba::opaque(0xF4EAD8), [-2, -2, 4, 3]),
            (RED, [-1, -1, 2, 1]),
        ]);
    }

    /// Кошка-копилка. `level` — уровень, `fish` — сколько рыбок, `locked` — замок под красным
    /// лучом, `wins` — победы на ярмарке, до трёх флажков.
    pub fn pail(&mut self, level: u8, fish: usize, locked: bool, wins: u8) {
        const EAR: Rgba = Rgba::opaque(0xFF9AB0);
        for (x, tip) in [(-6, -5), (2, 4)] {
            self.parts(&[
                (HULL_D, [x, -5, 4, 2]),
                (HULL_D, [tip - 1, -6, 3, 1]),
                (HULL_D, [tip, -7, 1, 1]),
                (EAR, [tip, -6, 1, 2]),
            ]);
        }
        self.parts(&[
            (HULL_D, [-6, -3, 12, 11]),
            (HULL, [-5, -3, 10, 10]),
            (Rgba::WHITE, [-5, -3, 1, 10]),
            (OUTLINE, [-2, -3, 4, 1]),
            (OUTLINE, [-3, 0, 1, 2]),
            (OUTLINE, [2, 0, 1, 2]),
            (EAR, [-1, 2, 2, 1]),
            (RED, [-5, 4, 10, 1]),
        ]);
        let bells: &[i8] = match level {
            0 | 1 => &[-1],
            2 => &[-3, 1],
            _ => &[-4, -1, 2],
        };
        for &x in bells {
            self.part([x, 5, 2, 2], GOLD);
        }
        // Рыбий хвост из прорези: чем больше рыбок, тем выше.
        let tail = fish.div_ceil(8).min(4) as i8;
        if tail > 0 {
            let top = -3 - tail;
            self.parts(&[(FISH_D, [-2, top, 1, 1]), (FISH_D, [1, top, 1, 1])]);
            if tail > 1 {
                self.part([-2, top + 1, 4, tail - 1], FISH);
            }
        }
        if locked {
            self.parts(&[
                (OUTLINE, [-2, -2, 4, 1]),
                (OUTLINE, [-2, -1, 1, 1]),
                (OUTLINE, [1, -1, 1, 1]),
                (OUTLINE, [-3, 0, 6, 4]),
                (BEAM[1], [-2, 0, 4, 3]),
                (OUTLINE, [-1, 1, 2, 1]),
            ]);
        }
        // Больше трёх побед игра пишет числом у двух флажков, строк у ядра пока нет.
        let flags = if wins > 3 { 2 } else { wins as i8 };
        for i in 0..flags {
            let x = [-7, -11, -14][flags as usize - 1] + i * 7;
            self.parts(&[(POLE, [x, -18, 1, 9]), (GOLD, [x, -19, 1, 1])]);
            for (row, width) in (0..).zip([2, 4, 5, 4, 2]) {
                let color = if row < 2 { Rgba::opaque(0xFF7A5C) } else { RED };
                self.part([x + 1, -18 + row, width, 1], color);
            }
        }
    }

    /// Столбик хранителя мира с отпечатком лапы.
    pub fn keeper_post(&mut self) {
        const DARK: Rgba = Rgba::opaque(0x5E3F27);
        self.parts(&[
            (DARK, [-1, -2, 3, 10]),
            (POLE, [-1, -2, 2, 10]),
            (DARK, [-7, -8, 14, 9]),
            (Rgba::opaque(0xE9D7A8), [-6, -7, 12, 7]),
            (POLE, [-2, -3, 4, 2]),
            (POLE, [-4, -5, 2, 2]),
            (POLE, [-1, -6, 2, 2]),
            (POLE, [2, -5, 2, 2]),
        ]);
    }

    /// Пульт заводного котика. `left` — котик живёт слева от него.
    pub fn clockwork(&mut self, left: bool, state: Clockwork) {
        let light = match state {
            Clockwork::Idle => FRAME,
            Clockwork::Running => BIO,
            Clockwork::Done => HAZARD,
            Clockwork::Stuck => LAMP_OFF,
        };
        self.body([-5, -8, 10, 16], true, false);
        self.parts(&[
            (SCREEN, [-3, -6, 6, 5]),
            (light, [-1, -5, 2, 3]),
            (FRAME, [-3, 1, 6, 2]),
            (INK, [-2, 2, 4, 1]),
            (METAL_D, [-3, 5, 6, 1]),
        ]);
        // Ключик — с той стороны, где котика нет.
        let x = if left { 5 } else { -7 };
        if state == Clockwork::Running && self.time % 0.4 < 0.2 {
            self.part([x, -1, 2, 2], HAZARD);
        } else {
            self.part([x, -2, 2, 4], HAZARD);
        }
    }

    /// Заводной котик, `(x, y)` — где он стоит. `wound` — заведён: ключик крутится.
    pub fn clockwork_cat(&mut self, (x, y): (f64, f64), left: bool, wound: bool) {
        let bob = if wound && self.time % 0.25 < 0.125 {
            1.
        } else {
            0.
        };
        let turned = wound && self.time % 0.4 < 0.2;
        for (row, line) in CAT.iter().enumerate() {
            let line = match row {
                4..=6 if turned => KEY_TURNED[row - 4],
                _ => line,
            };
            for (column, letter) in line.bytes().enumerate() {
                let color = match letter {
                    b'o' => FRAME,
                    b'b' => METAL,
                    b'h' => METAL_HI,
                    b'd' => METAL_D,
                    b'e' | b'w' => SCREEN,
                    b'n' => Rgba::opaque(0xF2B8A0),
                    b'k' => HAZARD,
                    _ => continue,
                };
                let column = if left { 11 - column } else { column };
                let (x, y) = (x - 6. + column as f64, y - 12. - bob + row as f64);
                self.rect(x, y, 1., 1., color);
            }
        }
    }

    pub(super) fn clockwork_icon(&mut self) {
        self.body([-8, -8, 6, 16], true, false);
        self.parts(&[
            (SCREEN, [-7, -6, 4, 4]),
            (BIO, [-6, -5, 2, 2]),
            (INK, [-7, 1, 4, 1]),
        ]);
        self.clockwork_cat((3., 8.), false, false);
    }
}

const POLE: Rgba = Rgba::opaque(0x8E623E);
const INK: Rgba = Rgba::opaque(0xFFE7A0);

/// Заводной котик 12 × 12, смотрит вправо: рама, эмаль, блик, тень, глаз, нос, ключик, колёса.
const CAT: [&str; 12] = [
    "....o.....o.",
    "...obo...obo",
    "...obboooobo",
    "...obhhhhbbo",
    "k..obebbbebo",
    "kk.obbbnbbbo",
    "koooobbbbbo.",
    ".obhhbooooo.",
    ".obbbbbbbdo.",
    ".obbbbbbbdo.",
    "..owwoowwo..",
    "...ww..ww...",
];
/// Ряды 4–6, когда ключик повернулся.
const KEY_TURNED: [&str; 3] = ["...obebbbebo", "kkkobbbnbbbo", ".oooobbbbbo."];
