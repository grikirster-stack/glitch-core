//! Что слышно в мире. Чем звучит, как громко и каким тоном — числа из вызовов `Sfx` в
//! scripts/entities/player.gd, scripts/autoload/world.gd и scripts/machines. Играет клиент.

use super::{Building, GameWorld, Notice, Work, STEP};
use crate::{
    beams::Device,
    body::center,
    catalog::{Bucket, Machine as Kind, Place, Tile},
    drops,
    hero::{Feats, Hero},
    inventory::Moved,
    paws::Event,
    sound::{mixer::HEARING, Cue, Pitch, Sound},
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;
use core::f64::consts::PI;

/// Медленнее этого котик стоит, а чаще не топает и на бегу.
const MOVING: f64 = 12.0;
const STEP_GAP: f64 = 0.26;
/// За столько шагов мира вслух остывают не больше стольких клеток лавы.
const HISS_STEPS: u32 = 9;
const HISS_BURST: u32 = 3;

/// Звуки последнего шага и то, что для них надо помнить.
#[derive(Clone, Debug, Default)]
pub struct Ear {
    pub cues: Vec<Cue>,
    /// Фаза шага, как у рисунка котика, и сколько секунд лапам ещё молчать.
    stride: f64,
    pause: f64,
    /// Сколько клеток прошипело и через сколько шагов их счёт начнётся заново.
    hissed: u32,
    hiss_rest: u32,
}

impl Ear {
    fn hear(&mut self, sound: Sound, volume: f64, pitch: impl Into<Pitch>) {
        self.cues.push(Cue {
            sound,
            at: None,
            volume: volume as f32,
            pitch: pitch.into(),
        });
    }

    /// Котик прошёл свой шаг: полез по стене, отскочил, ушибся, топнул. `sprint` — бежит.
    pub fn follow(&mut self, hero: &Hero, sprint: bool) {
        let Feats {
            climbed,
            sprang,
            bounced,
            off_wall,
            off_ceiling,
            fell,
        } = hero.feats;
        if climbed {
            self.hear(Sound::Step, -16.0, 1.35);
        }
        let rubber = [
            off_ceiling.then_some(0.3),
            off_wall.then_some(0.45),
            bounced,
        ];
        for power in rubber.into_iter().flatten() {
            let power = power.clamp(0.0, 1.0);
            self.hear(Sound::Boing, -9.0 + 5.0 * power, 1.25 - 0.4 * power);
        }
        if sprang {
            self.hear(Sound::Step, -8.0, 1.6);
        }
        match fell {
            Some(true) => self.hear(Sound::Hit, -8.0, 0.8),
            Some(false) => self.hear(Sound::Hit, -4.0, 0.7),
            None => {}
        }
        // Топает каждая половина фазы шага, и в прыжке тоже: так в игре.
        let speed = hero.velocity.x().abs();
        let paw = |stride: f64| (stride / PI) as i64;
        let before = paw(self.stride);
        self.stride += speed * STEP * 0.08;
        self.pause = (self.pause - STEP).max(0.0);
        if speed <= MOVING || paw(self.stride) == before || self.pause > 0.0 {
            return;
        }
        self.pause = STEP_GAP;
        if sprint {
            self.hear(Sound::Step, -11.0, 1.10..=1.24);
        } else {
            self.hear(Sound::Step, -19.0, 0.86..=1.00);
        }
    }
}

impl GameWorld {
    /// Звук котика: он слышен одинаково, куда бы ни смотрела камера.
    pub(super) fn hear(&mut self, sound: Sound, volume: f64, pitch: impl Into<Pitch>) {
        self.ear.hear(sound, volume, pitch);
    }

    /// Звук из клетки мира.
    pub(super) fn hear_at(
        &mut self,
        Cell { x, y }: Cell,
        sound: Sound,
        volume: f64,
        pitch: impl Into<Pitch>,
    ) {
        self.ear.cues.push(Cue {
            sound,
            at: Some(center((x, y))),
            volume: volume as f32,
            pitch: pitch.into(),
        });
    }

    pub(super) fn hear_body(&mut self, sprint: bool) {
        if !self.hero.is_dead() {
            self.ear.follow(&self.hero, sprint);
        }
    }

    /// Звуки лап. Постройка и семечко звучат сами, когда встали.
    pub(super) fn hear_paws(&mut self) {
        for i in 0..self.paws.events.len() {
            let item = match self.paws.events[i] {
                Event::Struck { .. } => {
                    self.hear(Sound::Mine, -14.0, 0.85..=1.2);
                    continue;
                }
                Event::Broken { .. } => {
                    self.hear(Sound::Break, -8.0, 0.9..=1.15);
                    continue;
                }
                Event::Stripped { .. } => {
                    self.hear(Sound::Break, -10.0, 1.2);
                    continue;
                }
                Event::Clicked { cell: (x, y) } => {
                    let building = self.building_at(Cell { x, y });
                    if building.is_some_and(|i| self.check_turn(i).is_ok()) {
                        self.hear_turn();
                    }
                    continue;
                }
                Event::Used { item, .. } => self.catalog.item(item),
                Event::Dropped { .. }
                | Event::Foreign { .. }
                | Event::Turned { .. }
                | Event::Refused { .. } => continue,
            };
            let (sound, volume, pitch) = match item.place {
                _ if item.food > 0.0 => (Sound::Pickup, -6.0, 1.5),
                Place::Sheath(_) => (Sound::Place, -12.0, 1.2),
                Place::Shaper => (Sound::Place, -12.0, 1.5),
                Place::Bucket(Bucket::Empty) => (Sound::Pickup, -10.0, 0.8),
                Place::Bucket(Bucket::Water) => (Sound::Place, -10.0, 0.7),
                Place::Flask => (Sound::Pickup, -10.0, 1.3),
                _ => (Sound::Place, -10.0, 1.0),
            };
            self.hear(sound, volume, pitch);
        }
    }

    pub(super) fn hear_turn(&mut self) {
        self.hear(Sound::Place, -14.0, 1.3);
    }

    /// Вещи с земли попали в рюкзак.
    pub(super) fn hear_loot(&mut self) {
        for i in 0..self.drops.events.len() {
            if matches!(self.drops.events[i], drops::Event::Taken(_)) {
                self.hear(Sound::Pickup, -16.0, 0.95..=1.15);
            }
        }
    }

    /// Собрали то, что созрело. Коровка отвечает басом.
    pub(super) fn hear_pick(&mut self, plant: usize) {
        if self.plants[plant].kind == PlantKind::Cow {
            self.hear(Sound::CatMeow, -8.0, 0.55);
        } else {
            self.hear(Sound::Pickup, -8.0, 1.2);
        }
    }

    /// Щелчок постройки, которую переключили клавишей E.
    pub(super) fn hear_switch(&mut self, i: usize) {
        let Building {
            kind,
            cell,
            ref work,
            ..
        } = self.buildings[i];
        let pick = |on: bool, high: f64, low: f64| if on { high } else { low };
        let (sound, volume, pitch) = match (kind, work, self.beams.placed()[i].device) {
            (Kind::Button, ..) => (Sound::Power, -10.0, 1.4),
            (Kind::Blinker, ..) => (Sound::Power, -12.0, 1.3),
            (Kind::Delay | Kind::Sensor, ..) => (Sound::Power, -12.0, 1.2),
            (Kind::Dispenser, ..) => (Sound::Power, -12.0, 1.1),
            (_, Work::Burner(burner), _) => (Sound::Power, -10.0, pick(burner.enabled, 1.0, 0.7)),
            (.., Device::Gate { open, .. }) => (Sound::Power, -10.0, pick(open, 1.1, 0.8)),
            (.., Device::Counter { .. }) => (Sound::Power, -10.0, 0.8),
            (.., Device::Latch { on, .. }) => (Sound::Power, -10.0, pick(on, 1.15, 0.8)),
            (.., Device::Accumulator(store)) => (Sound::Power, -10.0, pick(store.giving, 1.0, 0.7)),
            (.., Device::Shutter { yes, .. }) => (Sound::Power, -12.0, pick(yes, 1.0, 0.75)),
            (.., Device::Ember { .. }) => (Sound::Power, -12.0, 1.3),
            (.., Device::Mirror { split }) => (Sound::Place, -12.0, pick(split, 1.6, 1.2)),
            (.., Device::Glass { .. }) => (Sound::Place, -12.0, 1.4),
            _ => return,
        };
        self.hear_at(cell, sound, volume, pitch);
    }

    /// Створка двери: её открыли лапой или лучом.
    pub(super) fn hear_door(&mut self, cell: Cell, tile: Tile) {
        match tile {
            Tile::DOOR_OPEN => self.hear(Sound::Place, -16.0, 0.7),
            Tile::DOOR => self.hear(Sound::Place, -16.0, 0.55),
            Tile::LIGHT_DOOR_OPEN => self.hear_at(cell, Sound::Place, -14.0, 1.5),
            _ => self.hear_at(cell, Sound::Place, -14.0, 0.8),
        }
    }

    /// Лава в клетке остыла. Море, которое твердеет разом, не шипит сотней голосов.
    pub(super) fn hear_lava(&mut self, cell: Cell) {
        let Cell { x, y } = cell;
        if self.hero.position.distance_to(center((x, y))) > HEARING {
            return;
        }
        let ear = &mut self.ear;
        if ear.hiss_rest == 0 {
            (ear.hissed, ear.hiss_rest) = (0, HISS_STEPS);
        }
        ear.hissed += 1;
        if ear.hissed <= HISS_BURST {
            self.hear_at(cell, Sound::LavaHiss, -6.0, 0.9..=1.12);
        }
    }

    /// Начался новый шаг, прежние звуки уже сыграны.
    pub(super) fn hush(&mut self) {
        self.ear.cues.clear();
        self.ear.hiss_rest = self.ear.hiss_rest.saturating_sub(1);
    }
}

impl Notice {
    /// Чем окно рюкзака отвечает на слух.
    pub fn cue(self) -> Option<Cue> {
        let moved = |count: u32, volume: f32| (count > 0).then_some((Sound::Pickup, volume));
        let (sound, volume) = match self {
            Self::Grabbed(_, count) | Self::Moved(_, count, _) => moved(count, -14.0)?,
            Self::Emptied(Moved { count, .. })
            | Self::Filled(Moved { count, .. })
            | Self::Sorted(Some(Moved { count, .. }))
            | Self::Thrown(_, count) => moved(count, -12.0)?,
            Self::Returned(_) | Self::Lock(_) => (Sound::Pickup, -12.0),
            Self::Made(..) | Self::Given { .. } => (Sound::Craft, -6.0),
            Self::Shut | Self::Rented | Self::Sorted(None) | Self::Lack(_) => return None,
        };
        Some(Cue {
            sound,
            at: None,
            volume,
            pitch: 1.0.into(),
        })
    }
}
