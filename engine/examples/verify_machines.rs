//! Сверка рисунков построек с Godot по свежей выгрузке tools/machines_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{icon, Atlas, Style},
    beams::Signal,
    canvas::Canvas,
    cat::Look,
    catalog::{balance::PRESS_QUEUE, Catalog, Item, Machine},
    machines::*,
    pixels::Image,
    terrain::Biome,
    world::Bot,
};
use std::rc::Rc;

/// Числа состояния по порядку из `_look` в tools/machines_reference.gd.
struct State<'a>(&'a mut Recording);

impl State<'_> {
    fn number(&mut self) -> f64 {
        self.0.f64()
    }

    fn byte(&mut self) -> u8 {
        self.number() as u8
    }

    fn count(&mut self) -> usize {
        self.number() as usize
    }

    fn flag(&mut self) -> bool {
        self.number() != 0.
    }

    /// Поля, которые нужны только игре.
    fn skip(&mut self, count: usize) {
        for _ in 0..count {
            self.number();
        }
    }
}

fn main() {
    let mut recording = Recording::open();
    let catalog = Catalog::new(Biome::Meadow);
    let atlas = Atlas::new(&[Style::default(); 8]);
    let picture = |item: Item| {
        let icon = icon(&atlas, &catalog, item).expect("у вещи есть значок");
        Rc::new(Image::from(&icon))
    };
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let kinds = recording.u16();
    for _ in 0..kinds {
        let name = recording.text();
        let kind = Machine::from_key(&name).unwrap_or_else(|| panic!("нет постройки {name}"));
        for look in 0..recording.u16() {
            let mut state = State(&mut recording);
            let cell = (state.number() as i32, state.number() as i32);
            let time = state.number();
            canvas.clear();
            let mut pen = Pen::new(&mut canvas, cell, time);
            draw(&mut pen, kind, &mut state, &catalog, &picture);
            commands += recording.check(&canvas, (kind, look, cell, time));
        }
        let ours = portrait(kind, &catalog, &picture(Item::COAL));
        commands += recording.check(&ours, (kind, "значок"));
    }
    for bot in Bot::ALL {
        for wins in 0..=5 {
            canvas.clear();
            Pen::new(&mut canvas, (0, 0), 0.).fair_sign(bot);
            Wins::on_sign(bot, wins).draw(&mut canvas);
            commands += recording.check(&canvas, ("вывеска", bot, wins));
        }
    }
    recording.finish();
    println!("Godot и Rust совпали. Построек {kinds}, команд рисования {commands}");
}

fn draw(
    pen: &mut Pen,
    kind: Machine,
    state: &mut State,
    catalog: &Catalog,
    picture: &impl Fn(Item) -> Rc<Image>,
) {
    let lock = |own: bool, foreign: bool| match (foreign, own) {
        (true, _) => Lock::Foreign,
        (_, true) => Lock::Own,
        _ => Lock::None,
    };
    match kind {
        Machine::Chest => {
            let own = state.flag();
            pen.chest(lock(own, state.flag()));
        }
        Machine::KeeperPost => pen.keeper_post(),
        Machine::Burner => {
            let (dir, color) = (state.byte(), state.byte());
            let (enabled, stopped) = (state.flag(), state.flag());
            pen.burner(&Burner {
                dir,
                color,
                off: !enabled || stopped,
                burn: state.number(),
                stock: state.count(),
            });
        }
        Machine::Pharos => pen.pharos(state.byte(), state.flag(), state.flag()),
        Machine::Mirror => pen.mirror(state.byte(), state.flag()),
        Machine::Mixer => pen.mixer(state.byte(), state.byte()),
        Machine::Prism => pen.prism(state.byte()),
        Machine::Collector => pen.collector(state.byte(), state.flag()),
        Machine::Accumulator => {
            let (dir, color, stored) = (state.byte(), state.byte(), state.number());
            pen.accumulator(dir, color, stored, state.flag(), state.flag());
        }
        Machine::Siren => pen.siren(state.number(), state.flag()),
        Machine::RainbowCore => {
            let arcs: Vec<(u8, bool)> = (0..state.count())
                .map(|_| (state.byte(), state.flag()))
                .collect();
            pen.rainbow_core(&arcs, state.flag());
        }
        Machine::SporeBed => pen.spore_bed(&SporeBed {
            dir: state.byte(),
            lit: state.flag(),
            tray: state.number() as i32,
            grow: state.number(),
        }),
        Machine::Press => pen.press(&Press {
            dir: state.byte(),
            working: state.flag(),
            queued: state.count().min(PRESS_QUEUE as usize),
            output: state.count(),
            blocked: state.flag(),
            progress: state.number(),
            flash: state.number(),
        }),
        Machine::Storage => pen.storage(match state.byte() {
            0 => Storage::Idle,
            1 => {
                state.skip(2);
                Storage::Spare
            }
            _ => Storage::Active {
                share: state.number(),
                ready: state.flag(),
            },
        }),
        Machine::CatBed => {
            pen.cat_bed();
            pen.cat_bed_front();
        }
        Machine::Ember => pen.ember(&Ember {
            dir: state.byte(),
            color: state.byte(),
            coal: state.count(),
            sunny: state.flag(),
            on: state.flag(),
        }),
        Machine::ColorGlass => pen.color_glass(state.byte(), state.flag()),
        Machine::Shutter => pen.shutter(state.byte(), state.flag(), state.flag(), state.flag()),
        Machine::Lever => pen.lever(state.flag(), state.flag()),
        Machine::Button => pen.button(state.flag()),
        Machine::Plate => pen.plate(state.flag()),
        Machine::Pylon => pen.pylon(state.flag()),
        Machine::Scoreboard => pen.scoreboard(state.flag()),
        Machine::SkiRental => {
            state.skip(1);
            pen.rental(&picture(Item(state.number() as u16)));
        }
        Machine::Goal => pen.goal(state.flag()),
        Machine::Hoop => pen.hoop(state.flag(), state.number()),
        Machine::Sensor => pen.sensor(state.byte(), state.flag()),
        Machine::SignalLamp => pen.signal_lamp(state.byte(), true),
        Machine::Piano => pen.piano(state.byte(), state.flag(), state.number()),
        Machine::Launcher => pen.launcher(!state.flag()),
        Machine::Latch => {
            let on = state.flag();
            pen.latch(on, signal(state));
        }
        Machine::Delay => pen.delay(state.byte(), state.byte()),
        Machine::Blinker => pen.blinker(state.byte(), state.flag(), state.flag()),
        Machine::Dispenser => pen.dispenser(&Dispenser {
            dir: state.byte(),
            lit: state.flag(),
            empty: state.flag(),
            waits: state.flag(),
            gift: state.flag(),
            flash: state.number(),
        }),
        Machine::Neuron => {
            let dir = state.byte();
            let weights = std::array::from_fn(|_| state.number() as i8);
            let (firing, input) = (state.flag(), state.byte());
            pen.neuron(&Neuron {
                dir,
                weights,
                firing,
                lit: std::array::from_fn(|side| input >> side & 1 == 1),
            });
        }
        Machine::WormBurrow => {
            let biome = Biome::ALL[state.count()];
            let bow = Look(state.byte().into()).fur();
            let (decor, inside, worm_state) = (state.byte(), state.flag(), state.byte());
            state.skip(1);
            let worm = Worm {
                level: state.byte(),
                gear: state.byte(),
                fed: state.flag(),
                hissing: state.flag(),
                asleep: worm_state == 3,
            };
            let way = state.number();
            let gone = worm_state == 2;
            let (worm, away) = match (inside, gone) {
                (true, true) => (None, Some(way)),
                (true, false) => (Some(&worm), None),
                _ => (None, None),
            };
            pen.burrow(biome, bow, decor, worm, away);
        }
        Machine::WormFeeder => {
            let pies: Vec<bool> = (0..state.count()).map(|_| state.flag()).collect();
            pen.feeder(&pies);
        }
        Machine::RequestBox => {
            state.skip(2);
            let cargo = picture(Item(state.number() as u16));
            pen.request_box(&cargo, state.count() > 1, state.flag());
        }
        Machine::OrderBox => pen.order_box(state.flag()),
        Machine::Basket => pen.basket(state.flag()),
        Machine::Lumber => pen.lumber(state.flag()),
        Machine::Cart => {
            let (dir, full) = (state.byte(), state.flag());
            let cargo = catalog.item(Item(state.number() as u16)).color;
            let cargo = full.then_some(cargo);
            pen.cart(&Cart {
                dir,
                at: Cart::PARKED,
                cargo,
            });
        }
        Machine::Pail => {
            let (level, fish, locked) = (state.byte(), state.count(), state.flag());
            pen.pail(level, fish, locked, state.byte().into());
        }
        Machine::Stall => {
            state.skip(1);
            pen.stall(state.byte(), state.flag(), false);
        }
        Machine::Rod => pen.rod(state.flag(), true),
        Machine::Barrel => pen.barrel((state.number() + 0.0001) as usize),
        Machine::Mail => pen.mail(state.flag()),
        Machine::Bench => pen.bench(),
        Machine::Guard => pen.guard(state.flag(), true),
        Machine::Oven => {
            let look = Oven {
                baking: state.flag(),
                bake: state.byte(),
                sets: state.count(),
                progress: state.number(),
            };
            pen.oven(&look, false);
        }
        Machine::Counter => {
            let (base, value, carry) = (state.byte(), state.byte(), state.flag());
            let out = signal(state);
            pen.counter(value, base, carry.then_some(out));
        }
        Machine::Clockwork => {
            let (left, phase, eyes) = (state.flag(), state.count(), state.count());
            let phase = [
                Clockwork::Idle,
                Clockwork::Running,
                Clockwork::Done,
                Clockwork::Stuck,
            ][phase];
            let eyes = [
                Eyes::Open,
                Eyes::Shut,
                Eyes::Left,
                Eyes::Right,
                Eyes::Glad,
                Eyes::Stuck,
            ][eyes];
            pen.clockwork(left, phase);
            let x = if left { -16. } else { 16. };
            pen.clockwork_cat((x, 8.), left, phase == Clockwork::Running, eyes);
        }
        Machine::LightBud => {
            let look = Bud {
                grow: state.number(),
                picked: state.flag(),
                open: state.flag(),
                tint: Glow::of(state.byte()),
                lit: state.byte(),
            };
            pen.light_bud(&look, false);
        }
        Machine::FlowerLamp => pen.flower_lamp(Glow::of(state.byte()), true),
        Machine::Cauldron => {
            let (brewing, hits, known) = (state.flag(), state.number(), state.flag());
            let pot: Vec<_> = (0..state.count())
                .map(|_| catalog.item(Item(state.number() as u16)).color)
                .collect();
            let (left, right) = (state.number(), state.count());
            let look = Cauldron {
                brewing,
                studs: match (known, brewing) {
                    (true, _) => 3,
                    (_, true) => 0,
                    _ => hits.max(0.) as usize,
                },
                pot: &pot,
                puff: (left > 0.).then_some((left, right)),
            };
            pen.cauldron(&look, false);
        }
        Machine::Dynamite => pen.dynamite(Some(state.number()).filter(|&left| left > 0.)),
        Machine::AtomBomb => pen.atom_bomb(Some(state.number()).filter(|&left| left > 0.)),
        Machine::Screen => {
            let dots = std::array::from_fn(|_| state.byte());
            let (color, joined) = (state.byte(), state.byte());
            let look = Screen {
                dots,
                color,
                joined: std::array::from_fn(|side| joined >> side & 1 == 1),
                first: state.byte(),
            };
            pen.screen(&Rc::new(screen_back()), &look);
        }
        Machine::Statue => pen.statue(state.byte()),
    }
}

fn signal(state: &mut State) -> Signal {
    let color = state.byte();
    Signal {
        color,
        dir: state.byte(),
    }
}
