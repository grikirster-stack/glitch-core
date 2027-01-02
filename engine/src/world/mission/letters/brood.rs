//! Письмо из Ёлочного леса: «Тут тень ходит за мной хвостиком. Я зеваю — она зевает… Так учатся котята! Там, внутри, спит
//! котёнок. Во сне он играет с нами. Тени — это его сны». Вожак собирает шестерых котят, зевает — и седьмая зевает тоже.

use super::{super::Mission, Role};
use crate::{
    body::cell_of,
    campaign::Station::*,
    math::{floor, move_toward, Vec2},
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Где прячутся котята: столбцы от середины сцены. Чем их укрытия отличаются, решает рисунок.
pub(crate) const HIDES: [i32; 6] = [-21, -14, -7, 8, 15, 22];
/// Котёнка находят, подбежав не дальше стольких точек. А ближний к вожаку раз в столько секунд хихикает.
const FINDS: f64 = 17.0;
const GIGGLES: f64 = 3.2;
/// Котят столько, а следом за ними — тень.
pub(super) const CUBS: u8 = HIDES.len() as u8;
pub(crate) const SHADE: usize = HIDES.len();
/// Идут они след в след: через столько точек друг от друга и не быстрее стольких точек в секунду.
const GAP: f64 = 15.0;
const TRACK: f64 = 3.0;
const FAST: f64 = 250.0;
/// Зевают по очереди через столько секунд, тень — ещё позже. Зевок длится столько.
const WAVE: f64 = 0.35;
const LATE: f64 = 0.5;
pub(crate) const YAWN: f64 = 1.1;
/// У лежанки места по ширине столько точек на каждого. Улеглись все, кто ближе стольких точек к своему месту.
const BED: f64 = 13.0;
const LAID: f64 = 3.0;
pub(super) const PURRS: u8 = 3;
/// Тень тает столько секунд, и ещё столько смотрят на спящих.
const MELTS: f64 = 2.5;
const LISTEN: f64 = 6.0;
/// Вечереет, пока ищут: доля суток на каждом этапе и как быстро.
const HOURS: [f64; 3] = [0.5, 0.61, 0.68];
const PACE: f64 = 0.02;
const HEARTH: f64 = 0.7;
/// Костёр у лежанки: столбец от середины сцены.
pub(crate) const CAMPFIRE: i32 = 6;

/// Кто бежит хвостиком.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Cub {
    /// Который это котёнок. Последний номер — тень.
    pub who: u8,
    pub at: Vec2,
    pub facing: i32,
    /// Фаза шага: ноль — стоит.
    pub stride: f64,
    /// Сколько секунд ещё зевает.
    pub yawn: f64,
    pub is_asleep: bool,
}

/// Вожак и его хвостик.
#[derive(Clone, Debug, Default, State)]
pub struct Brood {
    /// Кого уже нашли, по порядку в хвостике.
    pub cubs: Vec<Cub>,
    /// Где пробегал вожак: по этим точкам идут остальные.
    track: Vec<Vec2>,
    /// Сколько секунд назад он зевнул и насколько растаяла тень.
    yawned: Option<f64>,
    pub melted: f64,
}

impl Brood {
    pub fn has(&self, who: usize) -> bool {
        self.cubs.iter().any(|cub| usize::from(cub.who) == who)
    }

    /// Сколько секунд вожак ещё зевает сам.
    pub fn yawn(&self) -> f64 {
        self.yawned.map_or(0.0, |ago| (YAWN - ago).max(0.0))
    }

    pub(super) fn found(&self) -> i32 {
        let kittens = self.cubs.iter().filter(|cub| cub.who < CUBS);
        kittens.count() as i32
    }

    /// Точка следа в стольких шагах от вожака.
    fn behind(&self, steps: f64) -> Option<Vec2> {
        let back = (steps / TRACK) as usize;
        let last = self.track.len().checked_sub(1)?;
        Some(self.track[last.saturating_sub(back)])
    }
}

impl Mission {
    /// Доля суток на этом этапе.
    pub(in crate::world::mission) fn brood_hour(&self) -> f64 {
        HOURS[self.stage.min(HOURS.len() - 1)]
    }
}

impl GameWorld {
    pub(super) fn yawn(&mut self) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        if mission.act.brood.yawned.is_some() {
            return;
        }
        mission.act.brood.yawned = Some(0.0);
        mission.act.say(Role::Author, "А-а-ах…", 0.0);
        self.hear(Sound::CatMeow, -8.0, 0.6);
    }

    pub(super) fn tend_brood(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let hour = mission.brood_hour();
        let (fire, nest) = (mission.on_stage(CAMPFIRE), mission.on_stage(0));
        let time = &mut self.clock.time;
        *time = move_toward(*time, hour, PACE * STEP);
        self.light_stage([(fire, HEARTH)]);
        self.find_cubs();
        self.regather();
        self.lead_brood(nest);
        self.pass_the_yawn();
        if let Some(beat) = self.hold_deed(Lull, PURRS) {
            self.hear(Sound::KnockPurr, -8.0, 1.0);
            self.put_to_sleep(beat);
        }
        let Some(mission) = &mut self.mission else {
            return;
        };
        if mission.has(Lull) {
            let melted = &mut mission.act.brood.melted;
            *melted = (*melted + STEP / MELTS).min(1.0);
        }
        if mission.is_open(Hush) && mission.act.time >= LISTEN {
            self.complete(Hush);
        }
    }

    /// Подбежал к укрытию — котёнок выпрыгнул и встал в хвостик.
    fn find_cubs(&mut self) {
        let here = self.hero.position;
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(Litter)) else {
            return;
        };
        let spots = HIDES.map(|aside| mission.on_stage(aside));
        let brood = &mission.act.brood;
        let left = spots.into_iter().enumerate();
        let mut left: Vec<(usize, Vec2)> = left.filter(|&(who, _)| !brood.has(who)).collect();
        let away = |at: Vec2| (at.x() - here.x()).abs();
        left.sort_by(|a, b| away(a.1).total_cmp(&away(b.1)));
        let near = left.first().copied();
        let near = near.filter(|&(_, at)| away(at) <= FINDS && (at - here).y().abs() <= 32.0);
        if let Some(&(_, at)) = left.get(usize::from(near.is_some())) {
            mission.lead_to_point(Litter, at);
        }
        let Some((who, at)) = near else {
            let since = mission.act.since;
            let is_time = floor(since / GIGGLES) > floor((since - STEP) / GIGGLES);
            if let Some(&(who, at)) = left.first().filter(|_| is_time) {
                let pitch = 1.8 + 0.06 * who as f64;
                self.hear_from(at.offset(0.0, -8.0), Sound::CatMeow, -15.0, pitch);
            }
            return;
        };
        mission.act.brood.cubs.push(Cub {
            who: who as u8,
            at,
            facing: 1,
            ..Cub::default()
        });
        let count = mission.act.brood.found();
        self.hear_from(at, Sound::CatMeow, -8.0, 1.5 + 0.08 * f64::from(count));
        if count == i32::from(CUBS) {
            self.bring_shade();
            self.complete(Litter);
        }
    }

    /// Письмо прервали и вошли снова: все, кого уже нашли, сидят рядом.
    fn regather(&mut self) {
        let here = self.hero.position;
        let Some(mission) = self.mission.as_mut().filter(|own| own.has(Litter)) else {
            return;
        };
        let is_late = mission.has(Lull);
        let brood = &mut mission.act.brood;
        if !brood.cubs.is_empty() {
            return;
        }
        let cub = |who: u8| Cub {
            who,
            at: here.offset(-GAP * (f64::from(who) + 1.0), 0.0),
            facing: 1,
            is_asleep: is_late,
            ..Cub::default()
        };
        brood.cubs = (0..CUBS).map(cub).collect();
        self.bring_shade();
    }

    /// Последней в хвостик встаёт та, кого никто не звал.
    fn bring_shade(&mut self) {
        let (column, _) = cell_of(self.hero.position);
        let Some(mission) = &mut self.mission else {
            return;
        };
        // Зевнуть можно прямо тут, где все собрались.
        let Cell { y, .. } = mission.middle;
        mission.lead_to(Yawn, Cell { x: column, y });
        let brood = &mut mission.act.brood;
        let Some(last) = brood.cubs.last().copied() else {
            return;
        };
        let aside = -40.0 * f64::from(last.facing);
        brood.cubs.push(Cub {
            who: SHADE as u8,
            at: last.at.offset(aside, 0.0),
            ..last
        });
    }

    /// Хвостик бежит след в след. А у лежанки каждый идёт на своё место.
    fn lead_brood(&mut self, nest: Vec2) {
        let here = self.hero.position;
        let Some(mission) = &mut self.mission else {
            return;
        };
        let goes_to_bed = mission.has(Nest) || !mission.is_running();
        let brood = &mut mission.act.brood;
        if brood
            .track
            .last()
            .is_none_or(|last| last.distance_to(here) >= TRACK)
        {
            brood.track.push(here);
            let most = (GAP / TRACK) as usize * (HIDES.len() + 2) + 2;
            if brood.track.len() > most {
                brood.track.remove(0);
            }
        }
        let count = brood.cubs.len();
        let goals: Vec<Vec2> = (0..count)
            .map(|place| {
                if goes_to_bed {
                    let aside = (place as f64 - (count as f64 - 1.0) * 0.5) * BED;
                    return nest.offset(aside, 0.0);
                }
                let steps = GAP * (place as f64 + 1.0);
                brood.behind(steps).unwrap_or(here)
            })
            .collect();
        for (cub, goal) in brood.cubs.iter_mut().zip(&goals) {
            let (from, to) = (cub.at, *goal);
            let step = from.distance_to(to).min(FAST * STEP);
            let way = (to - from).normalized();
            cub.at = if step < 0.5 { to } else { from + way * step };
            let moved = cub.at.x() - from.x();
            if moved.abs() > 0.2 {
                cub.facing = if moved > 0.0 { 1 } else { -1 };
                cub.stride += moved.abs() * 0.12;
            } else {
                cub.stride = 0.0;
            }
            cub.yawn = (cub.yawn - STEP).max(0.0);
        }
        let is_laid = brood.cubs.iter().zip(&goals);
        let is_laid = is_laid
            .map(|(cub, goal)| cub.at.distance_to(*goal))
            .all(|far| far < LAID);
        let is_home = (here.x() - nest.x()).abs() < 40.0;
        if mission.is_open(Nest) && is_home && is_laid {
            self.complete(Nest);
        }
    }

    /// Зевок бежит по хвостику, и тень зевает последней.
    fn pass_the_yawn(&mut self) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        let brood = &mut mission.act.brood;
        let Some(ago) = &mut brood.yawned else {
            return;
        };
        let before = *ago;
        *ago += STEP;
        let now = *ago;
        let mut heard = None;
        for (place, cub) in brood.cubs.iter_mut().enumerate() {
            let is_shade = usize::from(cub.who) == SHADE;
            let due = WAVE * (place as f64 + 1.0) + if is_shade { LATE } else { 0.0 };
            if (before..now).contains(&due) {
                cub.yawn = YAWN;
                heard = Some((cub.at, is_shade));
            }
        }
        let whole = WAVE * (HIDES.len() as f64 + 1.0) + LATE + YAWN;
        let is_over = now >= whole && mission.is_open(Yawn);
        if let Some((at, is_shade)) = heard {
            let (sound, pitch) = if is_shade {
                (Sound::DoppelWhisper, 0.8)
            } else {
                (Sound::CatMeow, 1.1)
            };
            self.hear_from(at, sound, -14.0, pitch);
        }
        if is_over {
            self.complete(Yawn);
        }
    }

    /// Засыпают по двое, последней — тень.
    fn put_to_sleep(&mut self, beat: u8) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        let cubs = &mut mission.act.brood.cubs;
        let asleep = cubs.len() * usize::from(beat) / usize::from(PURRS);
        for cub in &mut cubs[..asleep] {
            cub.is_asleep = true;
        }
    }
}
