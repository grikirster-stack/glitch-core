//! Свой котик впереди мира (ADR-041, § 2, п. 6). До гостя мир доходит с опозданием: через туннель — на треть секунды. Поэтому
//! на экране котик уже там, где окажется, когда мир дойдёт до последнего ввода, а блок, который он поставил или выкопал, уже
//! встал или исчез. Считают это те же ноги и те же лапы, что и в самом мире, только клетки у них — черновик, и мир о нём не
//! узнаёт.

use super::{Command, GameWorld, Input, STEP};
use crate::{
    body::cell_of,
    catalog::Item,
    cells::Cells,
    hero::{Feats, Hero, Keys},
    inventory::Inventory,
    paws::{Event, Paws},
    worldgen::Cell,
};
use alloc::{boxed::Box, vec::Vec};
use core::mem::{replace, swap};

/// Ввод, до которого мир ещё не дошёл.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pending {
    /// Который он по счёту, с единицы. По нему видно, что этого шага игроку ещё не показывали.
    pub number: u64,
    pub input: Input,
    /// Что игрок взял в лапу на том же шаге.
    pub held: Option<Grip>,
    /// Ноги этот шаг уже прошли: хозяин мира не дождался ввода и повторил за котика прежний. Лапам он ещё предстоит.
    pub is_walked: bool,
}

/// Вещь для лапы: ячейка быстрого ряда или такая вещь, где бы она ни лежала.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Grip {
    Slot(usize),
    Item(Item),
}

impl Grip {
    /// Меняет ли эта команда то, что в лапе.
    pub fn of(command: &Command) -> Option<Self> {
        match *command {
            Command::Select(slot) => Some(Self::Slot(slot)),
            Command::Grab(item) => Some(Self::Item(item)),
            _ => None,
        }
    }
}

/// Котик, показанный впереди мира. Пока он показан, мир годится только для глаз: играть, сверять и записывать его можно после
/// [`Foresight::recall`].
#[derive(Default)]
pub struct Foresight {
    /// Каким котика знает мир. Пусто — на экране он и есть.
    truth: Option<Truth>,
    /// Клетки и фон под лапами. Лапы их тронули — здесь ждут настоящие, а черновик лежит в мире.
    draft: Option<Box<Ground>>,
    /// Номер последнего шага, который игрок уже видел.
    seen: u64,
    /// Что лапы сделали на экране, а мир ещё не повторил, и сколько шагов назад.
    told: Vec<(Event, u32)>,
}

/// Столько шагов ждём, что мир повторит показанное. Не повторил — значит, вышло иначе.
const TOLD: u32 = 2 * 60;

struct Truth {
    hero: Hero,
    paws: Paws,
    bag: Inventory,
    is_drawn: bool,
}

struct Ground {
    cells: Cells,
    backs: Box<[u8]>,
}

impl Ground {
    fn swap(&mut self, world: &mut GameWorld) {
        swap(&mut self.cells, &mut world.cells);
        swap(&mut self.backs, &mut world.backs);
    }
}

impl Foresight {
    /// Прожить этот ввод одним котиком, чей ход. Мир при этом стоит, меняются только он сам, его рюкзак и клетки под лапами.
    /// В ответе — что лапы сделали такого, чего игрок ещё не видел.
    pub fn show<'a>(
        &mut self,
        world: &mut GameWorld,
        pending: impl IntoIterator<Item = &'a Pending>,
    ) -> Vec<Event> {
        self.recall(world);
        self.truth = Some(Truth {
            hero: world.hero,
            paws: world.paws.clone(),
            bag: world.bag.clone(),
            is_drawn: false,
        });
        let mut news = Vec::new();
        for next in pending {
            let Pending { input, held, .. } = next;
            // Дела хозяин мира делает сразу. Ввод бегущего котика ещё ждёт своей очереди, и вещь в лапе у него уже новая, а у
            // стоящего она сменится следом.
            let held = held.as_ref();
            if let Some(grip) = held.filter(|_| !next.is_walked) {
                world.take_up(grip);
            }
            if input.hands.dig || input.hands.place {
                self.draw(world);
            }
            // Бежать второй раз незачем, а падать он ещё будет: блока под ним, может, уже нет.
            if !next.is_walked || input.keys == Keys::default() {
                world.step_ahead(input);
            }
            world.rehearse(input);
            if let Some(grip) = held.filter(|_| next.is_walked) {
                world.take_up(grip);
            }
            for event in world.paws.events.iter().filter(|event| is_plain(event)) {
                // Ударов по клетке много, и новый узнают по шагу. А раскопают её один раз: связь могла сдвинуть этот шаг, и
                // звон пропал бы или прозвучал дважды.
                let is_new = match event {
                    Event::Struck { .. } => next.number > self.seen,
                    _ => self.told.iter().all(|(told, _)| told != event),
                };
                if is_new {
                    self.told.push((*event, 0));
                    news.push(*event);
                }
            }
            self.seen = self.seen.max(next.number);
        }
        // О последнем настоящем шаге рассказывают по этим событиям.
        if let Some(truth) = &self.truth {
            world.paws.events.clone_from(&truth.paws.events);
        }
        news
    }

    /// Мир сыграл ещё шаг, и лапы в нём сделали вот это. В ответе — что из этого игрок уже видел и слышал.
    pub fn recognize(&mut self, events: &[Event]) -> Vec<Event> {
        self.told.retain_mut(|(_, age)| {
            *age += 1;
            *age < TOLD
        });
        let known = events.iter().filter(|&event| {
            let place = self.told.iter().position(|(told, _)| told == event);
            place.map(|place| self.told.remove(place)).is_some()
        });
        known.copied().collect()
    }

    /// Вернуть миру котика и клетки, какими он их знает.
    pub fn recall(&mut self, world: &mut GameWorld) {
        let Some(truth) = self.truth.take() else {
            return;
        };
        (world.hero, world.paws, world.bag) = (truth.hero, truth.paws, truth.bag);
        if let Some(draft) = self.draft.as_mut().filter(|_| truth.is_drawn) {
            draft.swap(world);
            world.cells.wipe(&draft.cells);
        }
    }

    /// Положить под лапы черновик клеток. Память на него просим один раз за игру.
    fn draw(&mut self, world: &mut GameWorld) {
        let Some(truth) = &mut self.truth else { return };
        if replace(&mut truth.is_drawn, true) {
            return;
        }
        if let Some(draft) = &mut self.draft {
            draft.cells.redraw(&world.cells);
            draft.backs.copy_from_slice(&world.backs);
        }
        let draft = self.draft.get_or_insert_with(|| {
            Box::new(Ground {
                cells: world.cells.draft(),
                backs: world.backs.clone(),
            })
        });
        draft.swap(world);
    }
}

/// Это лапы делают сами. Об остальном — постройках, зельях, отказах — скажет мир.
fn is_plain(event: &Event) -> bool {
    matches!(
        event,
        Event::Struck { .. } | Event::Broken { .. } | Event::Stripped { .. } | Event::Used { .. }
    )
}

impl GameWorld {
    fn take_up(&mut self, grip: &Grip) {
        match *grip {
            Grip::Slot(slot) if slot < self.bag.hotbar() => self.bag.selected = slot,
            Grip::Slot(_) => {}
            Grip::Item(item) => self.bag.grab(item),
        }
    }

    /// Шаг одних ног.
    fn step_ahead(&mut self, input: &Input) {
        let mut hero = self.hero;
        hero.feats = Feats::default();
        hero.recover(&self.traits, STEP);
        self.stride(&mut hero, input);
        self.hero = hero;
    }

    /// Шаг одних лап. Об этом никто не узнает: ни звука, ни вещей на земле, ни счёта добычи.
    fn rehearse(&mut self, input: &Input) {
        let hero = self.hero;
        let is_away = hero.ride.is_some() || self.visit.is_some();
        let is_out = hero.is_dead() || hero.is_shaped() || hero.nap.is_some();
        if input.busy || is_away || is_out {
            self.paws.aim = None;
            self.paws.events.clear();
            return;
        }
        let mut hands = input.hands;
        let (x, y) = cell_of(hands.at);
        // Какой блок встанет в призрак и встанет ли, решает он сам.
        hands.place &= self.ghost_at(Cell { x, y }).is_none();
        let is_taken = self.has_prey(hands.at) || self.chop_target(hands.at).is_some();
        if hands.dig && is_taken {
            // Кого ударит лапа и сколько ещё рубить, знает мир.
            self.touch_land(|land, hero, _, paws, _| paws.strike(land, hero, hands.at, STEP));
        } else {
            self.touch_land(|land, hero, bag, paws, traits| {
                paws.step(land, hero, bag, traits, hands, STEP);
            });
        }
    }
}
