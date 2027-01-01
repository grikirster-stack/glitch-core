//! Что слышно в мире. Чем звучит, как громко и каким тоном — числа из вызовов `Sfx` в
//! scripts/entities/player.gd, scripts/autoload/world.gd и scripts/machines. Играет клиент.

use super::{threat::MUZZLE, Building, GameWorld, LockNews, Notice, Omen, Work, STEP};
use crate::{
    beams::Device,
    body::center,
    catalog::{Bucket, Form, Machine as Kind, Place, Tile},
    hero::{Feats, Hero, Voice},
    inventory::Moved,
    math::Vec2,
    night::{vents_near, Night},
    paws::Event,
    sound::{
        mixer::{Hum, HEARING},
        Cue, Pitch, Sound,
    },
    state::State,
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;
use core::f64::consts::PI;

/// Медленнее этого котик стоит, а чаще не топает и на бегу.
const MOVING: f64 = 12.0;
const STEP_GAP: f64 = 0.26;
/// Быстрее этого снег под санками шуршит, раз в столько пикселей пути.
const SWISHES: f64 = 110.0;
const SWISH_WAY: f64 = 44.0;
/// За столько шагов мира вслух остывают не больше стольких клеток лавы.
const HISS_STEPS: u32 = 9;
const HISS_BURST: u32 = 3;
/// Как громко гудит вентиляция, откуда сейчас выйдет тень, и как — просто в сумерках.
const WARNING: f32 = -14.0;
const DUSK: f32 = -20.0;

/// Звуки последнего шага и то, что для них надо помнить.
#[derive(Clone, Debug, Default, State)]
pub struct Ear {
    pub cues: Vec<Cue>,
    /// Фаза шага, как у рисунка котика, и сколько секунд лапам ещё молчать.
    stride: f64,
    pause: f64,
    /// Сколько котик проехал с прошлого шороха снега.
    glide: f64,
    /// Сколько клеток прошипело и через сколько шагов их счёт начнётся заново.
    hissed: u32,
    hiss_rest: u32,
    /// Гудят вентиляции: откуда вот-вот выйдет тень и три ближайшие в сумерках.
    warned: Vec<Hum>,
    dusk: Vec<Hum>,
    /// Сколько раз вентиляции начинали гудеть.
    hummed: u32,
}

impl Ear {
    /// Вентиляции, которые гудят сейчас.
    pub fn hums(&self) -> Vec<Hum> {
        [&self.dusk[..], &self.warned].concat()
    }

    fn hum(&mut self, Cell { x, y }: Cell, volume: f32) -> Hum {
        self.hummed += 1;
        Hum {
            id: self.hummed,
            at: center((x, y)),
            volume,
        }
    }

    /// Что слышно тому, кто только что пришёл: вентиляции, откуда вот-вот выйдут тени. Называет их сама очередь ночи:
    /// последний котик улетел, и слушать их здесь было некому.
    pub(super) fn of_guest(&self, night: &Night) -> Self {
        let mut ear = Self {
            hummed: self.hummed,
            ..Self::default()
        };
        for (place, exit) in night.pending.iter().enumerate() {
            let Cell { x, y } = exit.cell;
            let known = self.warned.get(place);
            match known.filter(|hum| hum.at == center((x, y))) {
                Some(&hum) => ear.warned.push(hum),
                None => ear.warn(exit.cell),
            }
        }
        ear
    }

    /// Котик улетел в другой край: прежних вентиляций не слышно, а гудят тамошние.
    pub(super) fn move_to(&mut self, there: &Self) {
        self.dusk.clear();
        self.warned.clear();
        for hum in &there.warned {
            self.hummed += 1;
            let id = self.hummed;
            self.warned.push(Hum { id, ..*hum });
        }
    }

    /// Из этой вентиляции скоро выйдет тень.
    pub(super) fn warn(&mut self, vent: Cell) {
        let hum = self.hum(vent, WARNING);
        self.warned.push(hum);
    }

    /// Тень, которая ждала своей очереди на этом месте, уже не выйдет.
    pub(super) fn hush(&mut self, place: usize) {
        if place < self.warned.len() {
            self.warned.remove(place);
        }
    }

    /// Замолчать вентиляциям, откуда тени уже вышли. Ждут ещё `left`, и выходят они по очереди.
    pub(super) fn quiet(&mut self, left: usize) {
        let gone = self.warned.len().saturating_sub(left);
        self.warned.drain(..gone);
    }

    /// Звук без места, который слышит только этот котик.
    pub(super) fn hear(&mut self, sound: Sound, volume: f64, pitch: impl Into<Pitch>) {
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
            // О них котик говорит словами, звук у них — от удара или отскока.
            landed: _,
            scorched: _,
            tramp: _,
            launched,
            eased: _,
            tossed: _,
            cushioned: _,
            leapt,
            raced: _,
            unfurled,
            folded,
            plume,
            hopped,
            bumped,
            dived,
            // Об этом скажут импульс, удар, рыбка и пианино.
            pulsed: _,
            struck: _,
            fished: _,
            sang: _,
            // Врезался — складываются крылья, а над головой кружат звёздочки.
            crashed: _,
            // Эти видно по лапкам, звук у них свой.
            reached: _,
            cheered: _,
            startled: _,
        } = hero.feats;
        if unfurled {
            self.hear_wings(true);
        }
        if folded {
            self.hear_wings(false);
        }
        if plume.is_some() {
            // Перо погасло. Взмах звучит сам, уже после хода.
            self.hear(Sound::Place, -12.0, 0.8);
        }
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
        for _ in 0..bumped {
            self.hear(Sound::Boing, -13.0, 1.2);
        }
        if let Some(power) = hopped {
            self.hear(Sound::Boing, -15.0 + 6.0 * power, 1.35 - 0.45 * power);
        }
        if dived {
            self.hear(Sound::Mine, -12.0, 1.5);
        }
        match fell {
            Some(true) => self.hear(Sound::Hit, -8.0, 0.8),
            Some(false) => self.hear(Sound::Hit, -4.0, 0.7),
            None => {}
        }
        if launched {
            self.hear(Sound::SkiJump, -4.0, 0.95..=1.08);
        }
        if matches!(leapt, Some((_, false))) {
            self.hear(Sound::SkiLand, -6.0, 0.9..=1.1);
        }
        self.pause = (self.pause - STEP).max(0.0);
        let speed = hero.velocity.x().abs();
        if hero.gear.is_some() {
            // На санках и лыжах лапы не топают, под ними шуршит снег.
            self.swish(hero.on_ground, speed);
            return;
        }
        self.glide = 0.0;
        // Топает каждая половина фазы шага, и в прыжке тоже: так в игре.
        let paw = |stride: f64| (stride / PI) as i64;
        let before = paw(self.stride);
        self.stride += speed * STEP * 0.08;
        // Мячик не топает — скачет.
        let is_afoot = !hero.flying && hero.glide.is_none() && !hero.is(Form::Ball);
        if !is_afoot || speed <= MOVING || paw(self.stride) == before || self.pause > 0.0 {
            return;
        }
        self.pause = STEP_GAP;
        if sprint {
            self.hear(Sound::Step, -11.0, 1.10..=1.24);
        } else {
            self.hear(Sound::Step, -19.0, 0.86..=1.00);
        }
    }

    /// Крылья раскрылись или сложились.
    pub(super) fn hear_wings(&mut self, open: bool) {
        if open {
            self.hear(Sound::Pickup, -9.0, 0.55);
        } else {
            self.hear(Sound::Place, -16.0, 0.7);
        }
    }

    /// Чем быстрее едет, тем чаще и громче.
    fn swish(&mut self, on_snow: bool, speed: f64) {
        if !on_snow || speed < SWISHES {
            self.glide = 0.0;
            return;
        }
        self.glide += speed * STEP;
        if self.glide >= SWISH_WAY {
            self.glide = 0.0;
            self.hear(Sound::SkiSwish, -15.0 + (speed / 50.0).min(9.0), 0.9..=1.15);
        }
    }
}

impl GameWorld {
    /// Уши всех, кто играет.
    pub(super) fn ears(&mut self) -> impl Iterator<Item = &mut Ear> {
        let own = self.seated();
        let mates = self.mates.iter_mut().enumerate();
        let mates = mates.filter(move |(who, _)| *who != own);
        core::iter::once(&mut self.ear).chain(mates.map(|(_, mate)| &mut mate.ear))
    }

    /// Прозвучало здесь или, без места, у котика, чей ход.
    pub(super) fn ring(&mut self, cue: Cue) {
        self.ear.cues.push(cue);
        self.echo(1);
    }

    /// Последние `count` звуков слышат и друзья: те, что без места, — оттуда, где стоит котик. Из комнаты на
    /// улицу он не слышен. В общий ход звук без места у всех одинаковый.
    fn echo(&mut self, count: usize) {
        if self.mates.is_empty() {
            return;
        }
        let own = self.seated();
        let from = self.turn.map(|_| self.hero.position);
        let room = self.turn.and(self.visit.as_ref());
        let cues = &self.ear.cues[self.ear.cues.len() - count..];
        for (who, mate) in self.mates.iter_mut().enumerate() {
            let hears = room.is_none_or(|room| room.is_shared(mate.visit.as_ref()));
            if who == own {
                continue;
            }
            let heard = cues.iter().filter(|cue| hears || cue.at.is_some());
            mate.ear.cues.extend(heard.map(|cue| Cue {
                at: cue.at.or(from),
                ..*cue
            }));
        }
    }

    /// Звук котика: сам он слышит его одинаково, куда бы ни смотрела камера.
    pub(super) fn hear(&mut self, sound: Sound, volume: f64, pitch: impl Into<Pitch>) {
        self.ear.hear(sound, volume, pitch);
        self.echo(1);
    }

    /// Звук из точки мира, который слышит только котик, чей ход: друзьям он слышен свой.
    pub(super) fn overhear(&mut self, at: Vec2, sound: Sound, volume: f64, pitch: f64) {
        self.ear.cues.push(Cue {
            sound,
            at: Some(at),
            volume: volume as f32,
            pitch: pitch.into(),
        });
    }

    /// Котик прошёл свой шаг.
    pub(super) fn hear_steps(&mut self, sprint: bool) {
        let before = self.ear.cues.len();
        self.ear.follow(&self.hero, sprint);
        self.echo(self.ear.cues.len() - before);
    }

    pub(super) fn hear_wings(&mut self, open: bool) {
        self.ear.hear_wings(open);
        self.echo(1);
    }

    /// Звук из клетки мира.
    pub(super) fn hear_at(
        &mut self,
        Cell { x, y }: Cell,
        sound: Sound,
        volume: f64,
        pitch: impl Into<Pitch>,
    ) {
        self.hear_from(center((x, y)), sound, volume, pitch);
    }

    /// Звук из точки мира. Пока котика нет, слушать некому.
    pub(super) fn hear_from(
        &mut self,
        at: Vec2,
        sound: Sound,
        volume: f64,
        pitch: impl Into<Pitch>,
    ) {
        if self.on_paper {
            return;
        }
        self.ring(Cue {
            sound,
            at: Some(at),
            volume: volume as f32,
            pitch: pitch.into(),
        });
    }

    /// Звуки лап. Постройка и семечко звучат сами, когда встали.
    pub(super) fn hear_paws(&mut self) {
        for i in 0..self.paws.events.len() {
            let event = self.paws.events[i];
            if let Event::Clicked { cell: (x, y) } = event {
                let building = self.building_at(Cell { x, y });
                if building.is_some_and(|i| self.check_turn(i).is_ok()) {
                    self.hear_turn();
                }
            } else if let Some(cue) = self.paws_cue(&event) {
                self.ear.cues.push(cue);
                self.echo(1);
            }
        }
    }

    /// Чем звучит то, что сделали лапы.
    pub fn paws_cue(&self, event: &Event) -> Option<Cue> {
        let (sound, volume, pitch): (_, _, Pitch) = match *event {
            Event::Struck { .. } => (Sound::Mine, -14.0, (0.85..=1.2).into()),
            Event::Broken { .. } => (Sound::Break, -8.0, (0.9..=1.15).into()),
            Event::Stripped { .. } => (Sound::Break, -10.0, 1.2.into()),
            Event::Rinsed { .. } => (Sound::Place, -10.0, 0.85.into()),
            Event::Used { item, .. } => {
                let item = self.catalog.item(item);
                let (sound, volume, pitch) = match item.place {
                    _ if item.food > 0.0 => (Sound::Pickup, -6.0, 1.5),
                    Place::Sheath(_) => (Sound::Place, -12.0, 1.2),
                    Place::Shaper => (Sound::Place, -12.0, 1.5),
                    Place::Bucket(Bucket::Empty) => (Sound::Pickup, -10.0, 0.8),
                    Place::Bucket(Bucket::Water) => (Sound::Place, -10.0, 0.7),
                    Place::Flask => (Sound::Pickup, -10.0, 1.3),
                    _ => (Sound::Place, -10.0, 1.0),
                };
                (sound, volume, pitch.into())
            }
            Event::Dropped { .. }
            | Event::Foreign { .. }
            | Event::Turned { .. }
            | Event::Clicked { .. }
            | Event::Refused { .. } => return None,
        };
        Some(Cue {
            sound,
            at: None,
            volume,
            pitch,
        })
    }

    pub(super) fn hear_turn(&mut self) {
        self.hear(Sound::Place, -14.0, 1.3);
    }

    /// Что слышно ночью. Удар тени по котику, сирена и сломанная постройка звучат сами. Своё котик слышит
    /// без места, а когда их несколько, взмахи и шёпот звучат там, где были.
    pub(super) fn hear_omens(&mut self) {
        let middle = |Cell { x, y }: Cell| Some(center((x, y)));
        let alone = self.players() == 1;
        let whose = |at: Vec2| (!alone).then_some(at);
        for i in 0..self.omens.len() {
            let (sound, at, volume, pitch) = match self.omens[i] {
                Omen::Whisper { at } => (Sound::DoppelWhisper, whose(at), -10.0, Pitch::from(1.0)),
                Omen::Buzz { at, pitch } => (Sound::Swarm, Some(at), -10.0, pitch.into()),
                Omen::Slash { at } => (Sound::Hit, whose(at), -6.0, 1.4.into()),
                Omen::Kicked { at } => (Sound::Hit, Some(at), -9.0, 1.5.into()),
                Omen::Pulse { at } => (Sound::Power, whose(at), -8.0, 1.0.into()),
                Omen::Voiced {
                    at, voice, by_hero, ..
                } => {
                    let (sound, volume, pitch) = match voice {
                        Voice::Roar if by_hero => (Sound::TrexRoar, -3.0, 1.0),
                        Voice::Roar => (Sound::TrexRoar, -5.0, 1.25),
                        Voice::Fire => (Sound::MixSneeze, -3.0, 0.95),
                        Voice::Ice => (Sound::MixSneeze, -3.0, 1.2),
                    };
                    (sound, Some(at), volume, pitch.into())
                }
                Omen::Shattered { at, .. } => (Sound::Glass, Some(at), -4.0, (0.92..=1.08).into()),
                Omen::Dispelled { .. } => (Sound::Craft, None, -6.0, 0.8.into()),
                Omen::Dug {
                    cell,
                    tile: Tile::VENT_GRATE,
                } => (Sound::Break, middle(cell), -8.0, 0.7.into()),
                Omen::Dug { cell, .. } => (Sound::Mine, middle(cell), -12.0, 0.6.into()),
                Omen::Rumble { cell, .. } => (Sound::Break, middle(cell), -10.0, 0.5.into()),
                Omen::Zap { from, .. } => {
                    let pharos = from.offset(0.0, MUZZLE);
                    (Sound::TurretZap, Some(pharos), -8.0, (0.92..=1.08).into())
                }
                Omen::Smoke { to, .. } => (Sound::Power, Some(to), -14.0, 1.8.into()),
                Omen::WindUp { at } => (Sound::TurretZap, Some(at), -12.0, 2.4.into()),
                Omen::Threw { at } => (Sound::Hit, Some(at), -10.0, 2.6.into()),
                Omen::Freed { at, .. } => (Sound::CatMeow, Some(at), -6.0, 1.3.into()),
                Omen::Parried { at } => (Sound::Hit, whose(at), -4.0, 2.4.into()),
                Omen::Rebound { at } => (Sound::Boing, Some(at), -10.0, 1.5.into()),
                Omen::Scratched { at } => (Sound::Hit, Some(at), -12.0, 1.8.into()),
                Omen::Stuck { at, .. } => (Sound::Place, Some(at), -14.0, 2.2.into()),
                Omen::Downed { at, .. } => (Sound::Hit, Some(at), -4.0, 1.7.into()),
                Omen::Netted { at, .. } => (Sound::Pickup, Some(at), -4.0, 1.5.into()),
                Omen::Steam { .. }
                | Omen::Arrived { .. }
                | Omen::Reborn { .. }
                | Omen::Bite { .. }
                | Omen::Smashed { .. }
                | Omen::Wrecked { .. }
                | Omen::Fitted { .. }
                | Omen::Blare { .. }
                | Omen::Blast { .. }
                | Omen::Frost { .. }
                | Omen::Ambush
                | Omen::Puff { .. }
                | Omen::Cracked { .. }
                | Omen::Pricked { .. }
                | Omen::Flock
                | Omen::Fountain(_) => continue,
            };
            self.ring(Cue {
                sound,
                at,
                volume,
                pitch,
            });
        }
    }

    /// В сумерках гудят три ближайшие вентиляции: оттуда ночью и придут тени.
    pub(super) fn hear_dusk(&mut self) {
        let dusk = self.clock.is_dusk() && self.danger() > 0.0;
        if !dusk {
            self.ear.dusk.clear();
        } else if self.ear.dusk.is_empty() {
            for vent in vents_near(self.open_vents(), self.hero.position) {
                let hum = self.ear.hum(vent, DUSK);
                self.ear.dusk.push(hum);
            }
        }
    }

    /// Вещи с земли попали в рюкзак.
    pub(super) fn hear_loot(&mut self) {
        for _ in 0..self.picked().count() {
            self.hear(Sound::Pickup, -16.0, 0.95..=1.15);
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
        if self.on_paper {
            return;
        }
        let at = center((cell.x, cell.y));
        self.each_cat(|world| {
            let ear = &mut world.ear;
            if world.hero.position.distance_to(at) > HEARING {
                return;
            }
            if ear.hiss_rest == 0 {
                (ear.hissed, ear.hiss_rest) = (0, HISS_STEPS);
            }
            ear.hissed += 1;
            if ear.hissed <= HISS_BURST {
                ear.cues.push(Cue {
                    sound: Sound::LavaHiss,
                    at: Some(at),
                    volume: -6.0,
                    pitch: (0.9..=1.12).into(),
                });
            }
        });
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
            Self::Signs(LockNews::Hung | LockNews::Removed) => (Sound::Pickup, -12.0),
            Self::Signs(LockNews::Right) => (Sound::Coin, -8.0),
            Self::Signs(LockNews::Wrong) => (Sound::Power, -14.0),
            Self::Signs(_) => return None,
            Self::Made(..) | Self::Given { .. } => (Sound::Craft, -6.0),
            Self::Shut | Self::Rented | Self::Sorted(None) | Self::Lack(_) => return None,
            Self::Locked | Self::Marked | Self::Unmarked(_) => return None,
        };
        let pitch = if sound == Sound::Power { 0.7 } else { 1.0 };
        Some(Cue {
            sound,
            at: None,
            volume,
            pitch: pitch.into(),
        })
    }
}
