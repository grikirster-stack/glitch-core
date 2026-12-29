//! Как выглядит постройка, которая стоит в мире: откуда рисунок берёт её состояние.

use super::*;
use crate::{
    art::{icon, Atlas},
    beams::Device,
    brew::GIFTS,
    catalog::balance::{ACCUMULATOR_CAP, BREW_PUFF, FUEL, RENT_ITEM},
    terrain::Biome,
    world::{worm::Mood, Burrow, GameWorld, PressState, RequestBox, Work, ARCS},
};
use alloc::vec::Vec;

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
        self.building_on(world, i, album, &mut None);
    }

    /// Для нескольких построек одного кадра индекс световых экранов нужен только один.
    pub fn building_on(
        &mut self,
        world: &GameWorld,
        i: usize,
        album: &Album,
        screens: &mut Option<crate::world::ScreenWall>,
    ) {
        let building = &world.buildings[i];
        let placed = &world.beams.placed()[i];
        let (kind, dir, saved) = (building.kind, placed.dir, &building.record);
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
            (_, &Work::Lamp(color, ..), _) => self.signal_lamp(color, true),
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
                let lock = match (world.is_foreign_chest(i), locked) {
                    (true, _) => Lock::Foreign,
                    (_, true) => Lock::Own,
                    _ => Lock::None,
                };
                self.chest(lock, world.has_signs(i));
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
                let cargo = album.icon(RequestBox::CARGO[usize::from(dir & 7)]);
                let asks = saved.int("asks", 1) & 0xff;
                let is_foreign = world.is_foreign_chest(i);
                self.request_box(cargo, asks.count_ones() > 1, is_foreign);
            }
            (Machine::OrderBox, Work::Place(place), _) => self.porter(world, i, place),
            (_, Work::Feeder(feeder), _) => {
                let pies = feeder.stock.iter().map(|&treat| treat == Item::PIE);
                self.feeder(&pies.collect::<Vec<bool>>());
            }
            (_, Work::Burrow(home), _) => self.lodge(world.land.biome, home, building.progress),
            (Machine::Basket, Work::Place(place), _) => self.picker(world, i, place),
            (Machine::Lumber, Work::Place(place), _) => self.feller(world, i, place),
            (Machine::Cart, Work::Place(place), _) => self.hauler(world, i, place),
            (Machine::Bench, Work::Place(place), _) => self.crafter(world, i, place),
            (Machine::Guard, Work::Place(place), _) => self.watchman(world, i, place),
            (Machine::Rod, Work::Place(place), _) => self.angler(world, i, place),
            (_, Work::Pail(pail), Device::Order(order)) => {
                let sign = world.sign_at(building.cell);
                let mut wins = pail.owner.map_or(0, |owner| world.fair.flags_of(owner));
                if let Some(bot) = sign {
                    self.fair_sign(bot);
                    Wins::on_sign(bot, core::mem::take(&mut wins)).draw(self.canvas);
                }
                let is_locked = order.last & 1 != 0;
                self.pail(pail.level, pail.fish as usize, is_locked, wins);
            }
            (Machine::Stall, Work::Place(place), _) => self.shop(world, album, i, place),
            (_, Work::Mail(pad), _) => self.postal(world, album, i, pad),
            (Machine::KeeperPost, ..) => self.keeper_post(),
            (_, Work::Console(console), _) => self.console(world, album, i, console),
            (_, Work::Bud(bud), _) => {
                let open = bud.bloom != 0;
                let tint = if open { bud.bloom } else { bud.lead() };
                let voices = world.far_grove().filter(|song| song.color == bud.bloom);
                let look = Bud {
                    grow: bud.grow,
                    picked: bud.harvests > 0,
                    tint: Glow::of(tint),
                    open,
                    // Помятый налётом на луч не отзывается.
                    lit: if building.broken { 0 } else { bud.lit },
                    voice: voices.map(|_| world.singer.echo().1),
                };
                self.light_bud(&look, false);
            }
            (_, Work::FlowerLamp(lamp), _) => self.flower_lamp(Glow::of(lamp.petal), true),
            (_, Work::Charge(charge), _) => {
                let fuse = charge.burns().then_some(charge.fuse);
                if charge.is_atomic() {
                    self.atom_bomb(fuse);
                } else {
                    self.dynamite(fuse);
                }
            }
            (Machine::Screen, ..) => {
                let display = world.shown_display(i);
                let wall = screens.get_or_insert_with(|| world.screen_wall());
                let look = Screen {
                    dots: display.dots,
                    color: display.color,
                    joined: wall.joined(building.cell),
                    first: wall.bar(world, i),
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
            (_, Work::Hoop(score), _) => self.hoop(dir == 1, score.swish),
            // Свет и работа этих видов всегда лежат на своих местах.
            _ => unreachable!("{kind:?} без своей записи"),
        }
    }

    /// Нора и её жилец. `progress` — какую часть рейса он прошёл.
    fn lodge(&mut self, biome: Biome, home: &Burrow, progress: f64) {
        let bow = cat::Look(home.coat.into()).fur();
        let Some(worm) = &home.worm else {
            return self.burrow(biome, bow, home.decor, None, None);
        };
        if worm.is_away() {
            return self.burrow(biome, bow, home.decor, None, Some(progress));
        }
        let look = Worm {
            level: worm.level(),
            gear: worm.gear,
            asleep: worm.mood == Mood::Sleeps,
            hissing: home.hiss > 0.,
            fed: worm.boost > 0,
        };
        self.burrow(biome, bow, home.decor, Some(&look), None);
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
