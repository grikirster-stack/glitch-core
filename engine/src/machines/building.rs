//! Как выглядит постройка, которая стоит в мире: откуда рисунок берёт её состояние.

use super::*;
use crate::{
    art::{icon, Atlas},
    beams::{Device, STEPS},
    brew::GIFTS,
    catalog::balance::{ACCUMULATOR_CAP, BREW_PUFF, FUEL, PET_LEVEL_TRIPS, RENT_ITEM, ROD_REACH},
    godot::Variant,
    terrain::tile::{AIR, ICE, WATER},
    world::{GameWorld, PressState, Work, ARCS},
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
            (_, Work::Piano(piano), _) => self.piano(dir, passed, piano.flash),
            (_, Work::Launcher(launcher), _) => self.launcher(launcher.rest <= 0.),
            (_, Work::Dispenser(dispenser), _) => {
                self.dispenser(&Dispenser {
                    dir,
                    lit: lit != 0,
                    empty: dispenser.empty,
                    waits: dispenser.waits.is_some(),
                    gift: dispenser.gift,
                    flash: dispenser.flash,
                });
            }
            (Machine::Chest, ..) => {
                let locked = building.chest.as_ref().is_some_and(|chest| chest.locked);
                self.chest(if locked { Lock::Own } else { Lock::None });
            }
            (_, Work::Siren(siren), _) => self.siren(siren.charge, siren.charging),
            (Machine::RainbowCore, ..) => {
                // Слева направо, как в радуге. Белая дуга нужна только в главах.
                let rainbow = &world.rainbow;
                let arcs = [0, 3, 1, 4, 2, 5].map(|arc| (ARCS[arc], rainbow.is_lit(arc)));
                let relay = rainbow.hold.is_some() && rainbow.cell == Some(building.cell);
                self.rainbow_core(&arcs, relay);
            }
            (_, Work::SporeBed(bed), _) => {
                self.spore_bed(&SporeBed {
                    dir,
                    lit: bed.lit,
                    tray: bed.tray,
                    grow: bed.grow,
                });
            }
            (_, Work::Press(press), _) => {
                let stuck = matches!(press.state(), PressState::Full | PressState::WrongSide);
                self.press(&Press {
                    dir,
                    working: press.batch > 0,
                    queued: press.queued as usize,
                    output: press.panels as usize,
                    blocked: stuck && !building.broken,
                    progress: building.progress,
                    flash: press.flash,
                });
            }
            (Machine::Storage, ..) => {
                let voyage = &world.voyage;
                self.storage(match voyage.board {
                    Some(board) if board == building.cell => Storage::Active {
                        share: world.cargo_share(),
                        ready: voyage.ready,
                    },
                    Some(_) => Storage::Spare,
                    None => Storage::Idle,
                });
            }
            (Machine::CatBed, ..) => self.cat_bed(),
            (_, Work::Oven(oven), _) => {
                let look = Oven {
                    baking: oven.job.is_some(),
                    bake: oven.inside as u8,
                    sets: oven.sets(world.land.biome) as usize,
                    progress: building.progress,
                };
                self.oven(&look, false);
            }
            (_, Work::Cauldron(cauldron), _) => {
                let brewing = cauldron.job.is_some();
                let hits = cauldron.last.as_ref().map_or(0, |last| last.hits.into());
                let gifts = cauldron.pot.iter();
                let pot: Vec<_> = gifts.map(|&gift| world.catalog.item(gift).color).collect();
                let look = Cauldron {
                    brewing,
                    studs: match (world.secret.known, brewing) {
                        (true, _) => GIFTS,
                        (_, true) => 0,
                        _ => hits,
                    },
                    pot: &pot,
                    puff: (cauldron.puff > 0.).then_some((cauldron.puff / BREW_PUFF, hits)),
                };
                self.cauldron(&look, false);
            }
            (_, Work::Barrel(barrel), _) => self.barrel(barrel.buckets() as usize),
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
            (_, Work::Bud(bud), _) => {
                let open = bud.bloom != 0;
                let tint = if open { bud.bloom } else { bud.lead() };
                let look = Bud {
                    grow: bud.grow,
                    picked: bud.harvests > 0,
                    tint: Glow::of(tint),
                    open,
                    lit: bud.lit,
                };
                self.light_bud(&look, false);
            }
            (_, Work::FlowerLamp(lamp), _) => self.flower_lamp(Glow::of(lamp.petal), true),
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
            (Machine::Scoreboard, ..) => {
                self.scoreboard(world.records.is_fresh(world.clock.seconds));
            }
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

/// Дальше стольких клеток удочка не видит и через лёд (`WorkRod.ICE_REACH`).
const ICE_REACH: i32 = 7;

/// С какой стороны от удочки вода (`WorkRod._find_water`). Лёд, промёрзший до дна, не в счёт:
/// у берега замёрзшего озера лунка — за ним.
fn water_is_left(world: &GameWorld, cell: crate::worldgen::Cell) -> bool {
    let mut frozen = [0; 2];
    for reach in 1..=ICE_REACH {
        for (frozen, side) in frozen.iter_mut().zip([1, -1]) {
            if reach - *frozen > ROD_REACH {
                continue;
            }
            let mut ice = false;
            for down in 0..5 {
                match world.cells.tile(cell.x + side * reach, cell.y + down) {
                    WATER => return side < 0,
                    ICE => ice = true,
                    AIR => (),
                    _ => break,
                }
            }
            *frozen += i32::from(ice);
        }
    }
    false
}
