//! Советы своему котику, с которыми игра приходит сама: где Мурград (`_tick_village_hint` и `_tick_village_warmth` из
//! scripts/autoload/game.gd), кто остался без света, когда луч не дошёл (`_note_beam_breaks` из
//! scripts/autoload/world.gd). Каждый экран считает свои: у друга другая дорога и другая схема.
#[cfg(test)]
mod tests;

use super::Scene;
use mur_glitch_core::{
    beams::Break,
    body::center,
    catalog::{Machine, Tile},
    terrain::WIDTH,
    world::{Warmth, STEP},
    worldgen::Cell,
};
use std::collections::BTreeSet;

/// Столько секунд котик осматривается, и только потом ему показывают дорогу.
const LOOKS: f64 = 12.;
/// Столько секунд после входа в мир лучи ещё занимают свои места: об их обрывах молчим.
const SETTLES: f64 = 3.;
/// Одну и ту же строку о луче повторяем не раньше чем через столько секунд: зеркало крутят щелчок за щелчком.
const GAP: f64 = 12.;
/// В общем мире строка о луче дальше стольких точек ни к чему: это чужая схема.
const NEAR: f64 = 640.;

/// Что котику уже сказали о дороге.
#[derive(Default)]
pub(super) struct Way {
    /// Сколько секунд он в этом краю.
    time: f64,
    told: bool,
    felt: Option<Warmth>,
}

/// Первые ночи новенького в давнем мире сервера: пока тени и ниндзя его не замечают.
const NEWCOMER: &str = "Ты тут новенький: этой ночью тени и ниндзя тебя не заметят. Гуляй и строй!";
const SETTLED: &str = "Ты тут уже свой: теперь тени и ниндзя тебя замечают. Ночью держись у света.";

/// Что новенькому уже сказали о его тихих ночах.
#[derive(Default)]
pub(super) struct FirstNights {
    /// Сколько рассветов его не замечали на прошлом шаге.
    left: u8,
    /// Об этой ночи уже сказано.
    told: bool,
}

/// Где лучи уже обрывались. О новом обрыве говорим, о прежнем молчим: мигалка рвёт луч раз за разом.
#[derive(Default)]
pub(super) struct Cuts {
    time: f64,
    /// Номер картины света, которую уже посмотрели.
    seen: Option<u64>,
    known: BTreeSet<([i32; 2], u8, bool)>,
    /// Что сказали в последний раз и когда.
    last: Option<(String, f64)>,
    /// Говорили ли уже, что луч просто упёрся в стену и что он просто кончился.
    plain: [bool; 2],
}

impl Scene {
    /// Дорога к котикам и «горячо-холодно». В мастерской никуда не зовут, а в небе подсказка ждёт посадки.
    pub(super) fn hear_way(&mut self) {
        let world = &self.world;
        if world.is_workshop() || world.is_story() || world.voyage.flight.is_some() {
            return;
        }
        let way = &mut self.way;
        way.time += STEP;
        let mut news = Vec::new();
        if way.time >= LOOKS && !std::mem::replace(&mut way.told, true) {
            news.extend(world.village_way());
        }
        if let Some((warmth, words)) = world.village_warmth() {
            if way.felt < Some(warmth) {
                way.felt = Some(warmth);
                news.push(words);
            }
        }
        for words in news {
            self.say(&words);
        }
    }

    /// Новенькому в сумерках говорят, что бояться нечего, а когда тихие ночи кончились — что теперь пора беречься.
    pub(super) fn hear_first_nights(&mut self) {
        let (clock, quiet) = (&self.world.clock, self.world.hero.quiet);
        let is_dark = clock.is_dusk() || clock.is_night();
        let was_told = std::mem::replace(&mut self.nights.told, is_dark);
        let before = std::mem::replace(&mut self.nights.left, quiet);
        if quiet > 0 && is_dark && !was_told {
            self.say(NEWCOMER);
        } else if quiet == 0 && before > 0 {
            self.say(SETTLED);
        }
    }

    /// Луч не дошёл: почему и кто остался без света.
    pub(super) fn hear_cuts(&mut self) {
        let (beams, cuts) = (&self.world.beams, &mut self.cuts);
        cuts.time += STEP;
        if cuts.seen.replace(beams.changed()) == Some(beams.changed()) {
            return;
        }
        let is_new = |cut: &&Break| cuts.known.insert((cut.cell, cut.color, cut.wall));
        let fresh: Vec<Break> = beams.breaks().iter().filter(is_new).copied().collect();
        let now = cuts.time;
        if now < SETTLES || fresh.is_empty() {
            return;
        }
        let Some(words) = self.cut_words(&fresh) else {
            return;
        };
        let last = &mut self.cuts.last;
        if last
            .as_ref()
            .is_some_and(|(said, when)| *said == words && now - when < GAP)
        {
            return;
        }
        *last = Some((words.clone(), now));
        self.say(&words);
    }

    /// Что сказать о новых обрывах. Рядом приёмник — говорим каждый раз, а просто о стене и о длине луча — по разу.
    fn cut_words(&mut self, cuts: &[Break]) -> Option<String> {
        let world = &self.world;
        let hero = world.hero.position;
        let is_near = |cut: &&Break| {
            let [x, y] = cut.cell;
            world.players() == 1 || center((x, y)).distance_to(hero) <= NEAR
        };
        let (mut ends, mut sink) = ([false; 2], None);
        for cut in cuts.iter().filter(is_near) {
            let receiver = self.receiver(cut.cell);
            // Светили в воду: стены там нет, луч кончился на дне.
            if cut.wall && receiver.is_none() && self.is_under_water(cut.cell) {
                continue;
            }
            ends[usize::from(!cut.wall)] = true;
            sink = sink.or(receiver);
        }
        let end = usize::from(!ends[0]);
        if !ends[end] {
            return None;
        }
        let what = ["Луч упёрся в стену", "Свет не дотянулся"][end];
        match sink {
            Some(name) => Some(format!("{what}. {name} теряет свет")),
            // Луч почты и ядра в главе доводят по карточке: пока не довели, он всегда куда-нибудь да упёрся.
            None if world.is_story() => None,
            None if std::mem::replace(&mut self.cuts.plain[end], true) => None,
            None => Some(what.into()),
        }
    }

    /// Кто ждёт света в этой клетке или вплотную к ней.
    fn receiver(&self, [x, y]: [i32; 2]) -> Option<&'static str> {
        let around = [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)];
        around.into_iter().find_map(|(dx, dy)| {
            let cell = Cell {
                x: x + dx,
                y: y + dy,
            };
            let i = self.world.building_at(cell)?;
            match self.world.buildings[i].kind {
                Machine::Pharos => Some("Маяк"),
                Machine::Siren => Some("Сирена"),
                Machine::RainbowCore => Some("Ядро"),
                Machine::LightBud | Machine::SporeBed => Some("Приёмник"),
                _ => None,
            }
        })
    }

    /// Пришёл ли луч в эту клетку по воде.
    fn is_under_water(&self, [x, y]: [i32; 2]) -> bool {
        let world = &self.world;
        let around = [(1, 0), (-1, 0), (0, 1), (0, -1)];
        around.into_iter().any(|(dx, dy)| {
            let (x, y) = (x - dx, y - dy);
            let is_lit = x >= 0 && y >= 0 && {
                let cell = y as usize * WIDTH + x as usize;
                world.beams.light().contains_key(&cell)
            };
            is_lit && Tile(world.cells.tile(x, y)).is_liquid()
        })
    }
}
