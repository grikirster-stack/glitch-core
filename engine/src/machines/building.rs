//! Как выглядит постройка, которая стоит в мире: откуда рисунок берёт её состояние.

use super::*;
use crate::{
    art::{icon, Atlas},
    beams::{Device, STEPS},
    catalog::balance::{ACCUMULATOR_CAP, FUEL, PET_LEVEL_TRIPS, RENT_ITEM, ROD_REACH},
    godot::Variant,
    terrain::tile::{AIR, ICE, WATER},
    world::{GameWorld, Work},
};
use alloc::vec::Vec;

/// Груз, который ящик червя просит принести (`WormPets.CARGO`).
const CARGO: [Item; 8] = [
    Item::COAL,
    Item::COPPER_ORE,
    Item::STONE,
    Item::CLAY,
    Item::SAND,
    Item::IRON_ORE,
    Item::CRYSTAL,
    Item::SULFUR,
];

/// Картинки, которые вклеены в рисунки: значки предметов и погасшая матрица экрана.
pub struct Album {
    icons: Vec<Rc<Image>>,
    screen: Rc<Image>,
}

impl Album {
    pub fn new(atlas: &Atlas, catalog: &Catalog) -> Self {
        let picture = |id| {
            let icon = icon(atlas, catalog, Item(id));
            Rc::new(icon.map_or(Image::new(16, 16), |icon| Image::from(&icon)))
        };
        Self {
            icons: (0..Item::COUNT as u16).map(picture).collect(),
            screen: Rc::new(screen_back()),
        }
    }

    /// Значок 16 × 16. У снятых вещей он пустой.
    pub fn icon(&self, item: Item) -> &Rc<Image> {
        self.icons
            .get(usize::from(item.0))
            .unwrap_or(&self.icons[0])
    }
}

impl Pen<'_> {
    /// Постройка мира под номером `i`. Общее о ней лежит в `buildings`, свет — в `beams`,
    /// а у видов, чья система ещё не перенесена, остальное — в записи из файла.
    pub fn building(&mut self, world: &GameWorld, i: usize, album: &Album) {
        let building = &world.buildings[i];
        let placed = &world.beams.placed()[i];
        let (kind, dir, saved) = (building.kind, placed.dir, &building.record);
        let count = |key| saved.int(key, 0).max(0) as usize;
        let color = |item: &Variant| {
            let item = item.as_int().and_then(|id| u16::try_from(id).ok());
            world.catalog.item(Item(item.unwrap_or(0))).color
        };
        let game = world.rest.get("game").unwrap_or(&Variant::Nil);
        // Открыт ли проход и прошёл ли сквозь постройку луч.
        let (open, passed) = match placed.device {
            Device::Gate { open, passed } | Device::Blinker { open, passed } => {
                (open, passed.last != 0)
            }
            Device::Glass { passed, .. } | Device::Shutter { passed, .. } => {
                (false, passed.last != 0)
            }
            _ => (false, false),
        };
        // Цвет луча, который в неё упёрся.
        let lit = match placed.device {
            Device::Wall { lit } => lit,
            Device::Eye(seen) => seen.last,
            _ => 0,
        };
        match (kind, &building.work, placed.device) {
            (Machine::Burner, Work::Burner(burner), Device::Burner { stopped, .. }) => {
                let fuel = match burner.color {
                    2 => Item::COPPER_ORE,
                    4 => Item::CRYSTAL,
                    _ => Item::COAL,
                };
                let full = FUEL.iter().find(|(item, _)| *item == fuel);
                self.burner(&Burner {
                    dir,
                    color: burner.color,
                    off: !burner.enabled || stopped,
                    burn: burner.left / full.map_or(1., |&(_, time)| time),
                    stock: burner.fuel.iter().map(|stack| stack.count as usize).sum(),
                });
            }
            (Machine::Ember, Work::Ember(ember), Device::Ember { color, on }) => {
                self.ember(&Ember {
                    dir,
                    color,
                    on,
                    sunny: on && ember.coal == 0 && ember.left <= 0.,
                    coal: ember.coal.max(0) as usize,
                });
            }
            (_, _, Device::Collector { on }) => self.collector(dir, on),
            (_, _, Device::Accumulator(store)) => {
                let shines = store.emitting && store.stored > 0. && store.color != 0;
                let share = store.stored / ACCUMULATOR_CAP;
                self.accumulator(dir, store.color, share, store.giving, shines);
            }
            (_, _, Device::Mirror { split }) => self.mirror(dir, split),
            (_, _, Device::Prism) => self.prism(dir),
            (_, _, Device::Mixer { colors, .. }) => self.mixer(dir, colors.last),
            (_, _, Device::Glass { filter, .. }) => self.color_glass(filter, passed),
            (_, _, Device::Shutter { yes, side, .. }) => {
                self.shutter(dir, yes, side.last != 0, passed);
            }
            (_, _, Device::Blinker { .. }) => self.blinker(dir, open, passed),
            (_, _, Device::Delay(delay)) => self.delay(dir, delay.out.map_or(0, |out| out.color)),
            (_, _, Device::Latch { on, out, .. }) => self.latch(on, out),
            (
                _,
                _,
                Device::Counter {
                    value, carry, out, ..
                },
            ) => self.counter(value, dir, carry.map(|_| out)),
            (
                _,
                _,
                Device::Neuron {
                    weights,
                    firing,
                    sides,
                    ..
                },
            ) => {
                self.neuron(&Neuron {
                    dir,
                    weights,
                    firing,
                    lit: [0, 1, 2, 3].map(|side| sides.last >> side & 1 == 1),
                });
            }
            (_, Work::Pharos(pharos), _) => self.pharos(pharos.color, pharos.lens, false),
            (_, &Work::Lamp(color, _), _) => self.signal_lamp(color, true),
            (Machine::Lever, ..) => self.lever(open, passed),
            (Machine::Button, ..) => self.button(open),
            (Machine::Plate, ..) => self.plate(open),
            (Machine::Sensor, ..) => self.sensor(dir, open),
            (Machine::Piano, ..) => self.piano(dir, passed, 0.),
            (Machine::Launcher, ..) => self.launcher(true),
            (Machine::Dispenser, ..) => {
                self.dispenser(&Dispenser {
                    dir,
                    lit: lit != 0,
                    empty: false,
                    waits: false,
                    gift: saved.flag("gift", false),
                    flash: 0.,
                });
            }
            (Machine::Chest, ..) => {
                let locked = building.chest.as_ref().is_some_and(|chest| chest.locked);
                self.chest(if locked { Lock::Own } else { Lock::None });
            }
            (Machine::Siren, ..) => {
                self.siren(saved.float("charge", 0.), saved.flag("charging", false));
            }
            (Machine::RainbowCore, ..) => {
                // Цвет дуги и её бит в `core_arcs`. Белая нужна только в главах.
                let arcs = game.int("core_arcs", 0);
                let order = [(1, 0), (3, 3), (2, 1), (6, 4), (4, 2), (5, 5)];
                self.rainbow_core(
                    &order.map(|(color, bit)| (color, arcs >> bit & 1 == 1)),
                    false,
                );
            }
            (Machine::SporeBed, ..) => {
                self.spore_bed(&SporeBed {
                    dir,
                    lit: lit == 7,
                    tray: saved.int("tray", 0).max(0) as i32,
                    grow: saved.float("grow", 0.).max(0.),
                });
            }
            (Machine::Press, ..) => {
                self.press(&Press {
                    dir,
                    working: count("batch") > 0,
                    queued: count("queued"),
                    output: count("out_buf"),
                    blocked: false,
                    progress: building.progress,
                    flash: 0.,
                });
            }
            (Machine::Storage, ..) => self.storage(Storage::Idle),
            (Machine::CatBed, ..) => self.cat_bed(),
            (Machine::Oven, ..) => {
                let look = Oven {
                    baking: saved.flag("baking", false),
                    bake: saved.int("in_oven", 0).clamp(0, 4) as u8,
                    sets: 0,
                    progress: building.progress,
                };
                self.oven(&look, false);
            }
            (Machine::Cauldron, ..) => {
                let brewing = saved.flag("brewing", false);
                let studs = match (game.int("brew_state", 0) & 1, brewing) {
                    (1, _) => 3,
                    (_, true) => 0,
                    _ => count("last_hits"),
                };
                let pot: Vec<Rgba> = saved.list("pot").iter().map(color).collect();
                let look = Cauldron {
                    brewing,
                    studs,
                    pot: &pot,
                    puff: None,
                };
                self.cauldron(&look, false);
            }
            (Machine::Barrel, ..) => {
                self.barrel((saved.float("water", 0.).max(0.) + 0.0001) as usize);
            }
            (Machine::RequestBox, ..) => {
                let cargo = album.icon(CARGO[usize::from(dir & 7)]);
                let asks = saved.int("asks", 1) & 0xff;
                self.request_box(cargo, asks.count_ones() > 1, false);
            }
            (Machine::OrderBox, ..) => self.order_box(false),
            (Machine::WormFeeder, ..) => {
                let stock = saved.list("stock").iter();
                let pie = i64::from(Item::PIE.0);
                let pies: Vec<bool> = stock.map(|item| item.as_int() == Some(pie)).collect();
                self.feeder(&pies);
            }
            (Machine::WormBurrow, ..) => self.saved_burrow(world.land.biome, saved),
            (Machine::Basket, ..) => self.basket(moved(saved)),
            (Machine::Lumber, ..) => self.lumber(moved(saved)),
            (Machine::Cart, ..) => self.cart(&Cart { dir, cargo: None }, false),
            (Machine::Bench, ..) => self.bench(),
            (Machine::Guard, ..) => self.guard(false, false),
            (Machine::Rod, ..) => self.rod(water_is_left(world, building.cell)),
            (Machine::Pail, ..) => {
                let level = saved.int("level", 1).clamp(1, 3) as u8;
                self.pail(level, count("fish"), lit & 1 != 0, 0);
            }
            (Machine::Stall, ..) => {
                let owner = saved.int("owner_uid", -1);
                let farms = game.get("farm").and_then(Variant::as_dictionary);
                let own = farms.and_then(|farms| {
                    let mut farms = farms.0.iter();
                    farms.find(|(uid, _)| uid.as_int() == Some(owner))
                });
                let hearts = own.map_or(0, |(_, farm)| farm.int("hearts", 0));
                let stars = [0, 4, 12, 24, 40].iter().filter(|&&need| hearts >= need);
                self.stall(stars.count().max(1) as u8, false, false);
            }
            (Machine::Mail, ..) => self.mail(false),
            (Machine::KeeperPost, ..) => self.keeper_post(),
            (Machine::Clockwork, ..) => {
                let left = dir == 1;
                let state = match saved.int("run", 0) {
                    1 => Clockwork::Running,
                    2 => Clockwork::Done,
                    3 => Clockwork::Stuck,
                    _ => Clockwork::Idle,
                };
                self.clockwork(left, state);
            }
            (Machine::LightBud, ..) => {
                let bloom = saved.int("bloom", 0).clamp(0, 8) as u8;
                self.light_bud(
                    &Bud {
                        grow: saved.float("grow", 0.),
                        picked: count("harvests") > 0,
                        tint: Glow::of(if bloom == 0 {
                            leader(saved, lit)
                        } else {
                            bloom
                        }),
                        open: bloom != 0,
                        lit,
                    },
                    false,
                );
            }
            (Machine::FlowerLamp, ..) => {
                self.flower_lamp(Glow::of(saved.int("petal", 0).clamp(0, 8) as u8), true);
            }
            (Machine::Dynamite, ..) => self.dynamite(saved.get("fuse").and_then(Variant::as_float)),
            (Machine::AtomBomb, ..) => {
                self.atom_bomb(saved.get("fuse").and_then(Variant::as_float));
            }
            (Machine::Screen, ..) => {
                let dots = saved.list("dots");
                let row = |y: usize| dots.get(y).and_then(Variant::as_int).unwrap_or(0) as u8;
                let joined = [0, 1, 2, 3].map(|side: usize| {
                    let (dx, dy) = STEPS[side];
                    let cell = (building.cell.x + dx, building.cell.y + dy);
                    world
                        .buildings
                        .iter()
                        .any(|other| other.kind == kind && (other.cell.x, other.cell.y) == cell)
                });
                let look = Screen {
                    dots: [0, 1, 2, 3, 4, 5, 6, 7].map(row),
                    color: (saved.int("color", 7) & 7) as u8,
                    joined,
                    first: 0,
                };
                self.screen(&album.screen, &look);
            }
            (Machine::Statue, ..) => self.statue(saved.int("level", 0).clamp(0, 4) as u8),
            (Machine::Pylon, ..) => self.pylon(lit != 0),
            (Machine::Scoreboard, ..) => self.scoreboard(false),
            (Machine::SkiRental, ..) => {
                self.rental(album.icon(RENT_ITEM[usize::from(dir % 3)].0));
            }
            (Machine::Goal, ..) => self.goal(dir == 1),
            (Machine::Hoop, ..) => self.hoop(dir == 1, 0.),
            // Свет и работа этих видов всегда лежат на своих местах.
            _ => unreachable!("{kind:?} без своей записи"),
        }
    }

    fn saved_burrow(&mut self, biome: crate::terrain::Biome, saved: &Variant) {
        let bow = cat::Look(saved.int("coat", 0).clamp(0, 15) as u16).fur();
        let decor = saved.int("decor", 0).clamp(0, 4) as u8;
        let Some(home) = saved.get("worm") else {
            self.burrow(biome, bow, decor, None, None);
            return;
        };
        if home.int("state", 1) == 2 {
            let way = home.float("timer", 0.) / home.float("trip", 1.).max(1.);
            self.burrow(biome, bow, decor, None, Some(way.clamp(0., 1.)));
            return;
        }
        let trips = home.int("trips", 0);
        let grown = PET_LEVEL_TRIPS.iter().filter(|&&need| trips >= need.into());
        let worm = Worm {
            level: 1 + grown.count() as u8,
            gear: home.int("gear", 0).clamp(0, 2) as u8,
            asleep: home.int("state", 1) == 3,
            hissing: false,
            fed: home.int("boost", 0) > 0,
        };
        self.burrow(biome, bow, decor, Some(&worm), None);
    }
}

impl Glow {
    /// Маска цвета из файла: 0 — нет, 8 — радуга.
    pub fn of(mask: u8) -> Self {
        match mask {
            0 => Self::None,
            8 => Self::Rainbow,
            color => Self::Beam(color & 7),
        }
    }
}

/// Работник здесь уже что-то принёс.
fn moved(saved: &Variant) -> bool {
    let worker = saved.get("worker");
    worker.is_some_and(|worker| worker.int("moved", 0) > 0)
}

/// Какого цвета света росток получил больше всего. При ничьей — того, что светит сейчас.
fn leader(saved: &Variant, lit: u8) -> u8 {
    let mut best = (0, 0.);
    for (mask, share) in (0..).zip(saved.list("share")).skip(1) {
        let share = share.as_float().unwrap_or(0.);
        let tie = share > 0. && (share - best.1).abs() <= 0.00001 && mask == lit;
        if share > best.1 + 0.00001 || tie {
            best = (mask, share);
        }
    }
    best.0
}

/// С какой стороны от удочки вода (`WorkRod._find_water`).
fn water_is_left(world: &GameWorld, cell: crate::worldgen::Cell) -> bool {
    for reach in 1..=ROD_REACH {
        for side in [1, -1] {
            for down in 0..5 {
                match world.cells.tile(cell.x + side * reach, cell.y + down) {
                    WATER => return side < 0,
                    AIR | ICE => (),
                    _ => break,
                }
            }
        }
    }
    false
}
