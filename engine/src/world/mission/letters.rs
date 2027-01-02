//! Письма Первой семёрки, в которые можно войти (docs/adr/0039-answer-me.md, шестьдесят четвёртый проход). Сложил письмо — и на три
//! минуты стал тем, кто его написал. Это та же глава, только маленькая: её дела и слова — в [`crate::campaign`], земля — в
//! [`crate::worldgen`], а здесь — что происходит на сцене. Ничего, чего в письме нет, она не рассказывает.

mod blink;
mod brood;
mod flank;
mod heart;
mod peak;
mod street;
mod tea;

pub(crate) use blink::{DRIFT_ROWS, FIRE, PARTS};
pub use brood::Cub;
pub(crate) use brood::{CAMPFIRE, HIDES, SHADE, YAWN};
pub(crate) use flank::RISES;
pub(crate) use heart::CORE;
pub(crate) use peak::{BREATH, WIND};
pub use street::House;
pub(crate) use street::{HITS, SHAPES};
pub use tea::Visitor;
pub(crate) use tea::{HERBS, KETTLE, TABLE};

use super::{Mission, Stop, REACH, SLACK};
use crate::{
    body::{cell_of, center},
    campaign::{
        Chapter, Device,
        Station::{self, *},
    },
    canvas::Canvas,
    cat::{Look, Outfit},
    echo::{song::SCALE, tone},
    knock::{Caller, Chime},
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    lore::{self, letter_author},
    math::Vec2,
    seven::LANDS,
    state::State,
    telescope::clearing::{actor, member},
    terrain::Biome,
    world::{GameWorld, Speech, STEP},
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};
use core::mem::take;

/// Столько секунд висит облачко.
const SPOKEN: f64 = 2.6;

/// Кто на сцене говорит.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Role {
    /// Тот, кто написал письмо: сам котик.
    Author,
    /// Тень, которая зашла на чай.
    Shade,
    /// Эхо из Ядра.
    Core,
}

/// Реплика, которую скажут через `wait` секунд.
#[derive(Clone, Debug, PartialEq, State)]
struct Line {
    who: Role,
    speech: Speech,
    wait: f64,
}

/// Что сейчас на сцене письма. В журнал это не пишут: дело, которое бросили посередине, начинают сначала.
#[derive(Clone, Debug, Default, State)]
pub struct Act {
    /// Сколько секунд идёт нынешнее дело и сколько раз в нём уже получилось.
    pub time: f64,
    pub count: u8,
    /// Сколько секунд держат E у метки: пока держат, маяк светит. И сколько её уже не трогают.
    pub held: f64,
    quiet: f64,
    /// Сколько секунд E держали за всё это дело: отпустил — прежние не пропали.
    warm: f64,
    /// Какие вспышки уже были: длинные — `true`. Сколько раз вышло не то.
    pub tape: Vec<bool>,
    misses: u8,
    /// Сколько секунд идёт нынешний этап: снизу отвечают, а тень подходит к столу.
    pub since: f64,
    /// Сколько ждать, пока снизу снова постучат.
    wait: f64,
    lines: Vec<Line>,
    pub tea: tea::Party,
    pub street: street::Street,
    pub peak: peak::Peak,
    pub ember: heart::Ember,
    pub brood: brood::Brood,
    /// Какой свет горит на сцене: ночью он настоящий.
    lit: Vec<Light>,
    lamps: Vec<LightId>,
}

impl Act {
    /// Дело сделано, началось следующее.
    pub(super) fn next_deed(&mut self) {
        (self.time, self.count, self.held, self.quiet) = (0.0, 0, 0.0, 0.0);
        (self.warm, self.misses) = (0.0, 0);
        self.tape.clear();
    }

    /// Начался следующий этап.
    pub(super) fn next_stage(&mut self) {
        self.next_deed();
        self.since = 0.0;
    }

    fn say(&mut self, who: Role, text: &str, wait: f64) {
        let speech = Speech {
            text: text.into(),
            age: 0.0,
            left: SPOKEN,
        };
        self.lines.push(Line { who, speech, wait });
    }

    /// Кто сейчас говорит и что.
    pub fn speech(&self) -> Option<(Role, &Speech)> {
        let spoken = self.lines.iter().rev().find(|line| line.wait <= 0.0);
        spoken.map(|line| (line.who, &line.speech))
    }

    /// Молчат ли на сцене и не собираются ли заговорить.
    fn is_silent(&self) -> bool {
        self.lines.is_empty()
    }

    fn step(&mut self) {
        self.time += STEP;
        self.since += STEP;
        for line in &mut self.lines {
            if line.wait > 0.0 {
                line.wait -= STEP;
            } else {
                line.speech.age += STEP;
                line.speech.left -= STEP;
            }
        }
        self.lines.retain(|line| line.speech.left > 0.0);
    }
}

/// Тот, кто написал письмо: сегодня это сам котик.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Author {
    pub cat: lore::Cat,
    /// Кто он в семёрке, словами: «фонарщик».
    pub role: &'static str,
    pub look: Look,
    /// Его место в гамме: цвет и нота.
    pub seat: usize,
}

impl Author {
    /// Он сам, в одёжке своего края, с огоньком своего цвета на груди. `feet` — где он стоит, `zoom` — во сколько раз крупнее
    /// обычного.
    pub fn draw(&self, canvas: &mut Canvas, feet: Vec2, zoom: f64, time: f64, calm: bool) {
        let outfit = Outfit::of(LANDS[self.seat]);
        let hue = Some(tone(SCALE[self.seat]));
        let (facing, phase, waves) = (1, 0.0, time % 5.0 < 1.6);
        actor(
            canvas, feet, zoom, self.look, outfit, hue, None, facing, false, waves, None, phase,
            time, calm,
        );
    }
}

/// Кто из семёрки этого дома написал письмо из этого края.
pub fn author(home: i64, crew: &[lore::Cat; 7], land: Biome) -> Option<Author> {
    let seat = LANDS.iter().position(|&own| own == land)?;
    let who = letter_author(land as u8 - 1);
    Some(Author {
        cat: crew[who],
        role: lore::ROLES[who],
        look: member(home, seat),
        seat,
    })
}

impl Mission {
    /// Место станции сменилось: травы собирают по одной, а зевнуть можно там, где нашёлся последний котёнок.
    fn lead_to(&mut self, station: Station, cell: Cell) {
        if let Some(place) = self.places.iter_mut().find(|(own, _)| *own == station) {
            place.1 = cell;
        }
    }

    fn lead_to_point(&mut self, station: Station, at: Vec2) {
        let (x, y) = cell_of(at);
        self.lead_to(station, Cell { x, y });
    }

    /// Середина клетки в стольких столбцах от середины сцены: она вся ровная.
    fn on_stage(&self, aside: i32) -> Vec2 {
        let Cell { x, y } = self.middle;
        center((x + aside, y))
    }
}

impl GameWorld {
    /// В чьё письмо вошли. `None` — это не письмо.
    pub fn author(&self) -> Option<Author> {
        let land = self.mission.as_ref()?.chapter.letter()?;
        author(self.home, &self.land.lore.crew, land)
    }

    /// Идёт ли сейчас письмо Первой семёрки, в которое вошли.
    pub fn is_letter(&self) -> bool {
        let mission = self.mission.as_ref();
        mission.is_some_and(|mission| mission.chapter.letter().is_some())
    }

    /// Кто сейчас говорит на сцене, что и где он.
    pub fn act_speech(&self) -> Option<(Role, &Speech, Vec2)> {
        let act = &self.mission.as_ref()?.act;
        let (who, speech) = act.speech()?;
        let at = match who {
            Role::Author => self.hero.position,
            Role::Shade => act.tea.shade.as_ref()?.at,
            Role::Core => self.mission.as_ref()?.core()?,
        };
        Some((who, speech, at))
    }

    // ------------------------------------------------------------------ ШАГ

    pub(super) fn tend_letter(&mut self) {
        let is_held = self.key.is_held() && !self.hero.is_dead();
        // Это история, а не испытание: упасть с горы или обжечься в ней нельзя.
        self.hero.safe = true;
        let Some(mission) = &mut self.mission else {
            return;
        };
        mission.act.step();
        // Отпустили — дело решает письмо: какой вышла вспышка.
        let released = match mission.act.held {
            0.0 => None,
            held if is_held => {
                mission.act.held = held + STEP;
                None
            }
            held => {
                mission.act.held = 0.0;
                Some(held)
            }
        };
        mission.act.quiet = if mission.act.held > 0.0 {
            0.0
        } else {
            mission.act.quiet + STEP
        };
        match mission.chapter {
            Chapter::Blink => return self.tend_blink(released),
            Chapter::Tea => self.tend_tea(),
            Chapter::Street => self.tend_street(),
            Chapter::Peak => self.tend_peak(),
            Chapter::Heart => self.tend_heart(),
            Chapter::Brood => self.tend_brood(),
            Chapter::Flank => self.tend_flank(),
            _ => {}
        }
        self.await_knock();
    }

    /// Через столько секунд снизу постучат.
    fn wait_for_knock(&mut self, seconds: f64) {
        if let Some(mission) = &mut self.mission {
            mission.act.wait = seconds;
        }
    }

    fn await_knock(&mut self) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        let wait = &mut mission.act.wait;
        let is_time = *wait > 0.0 && *wait <= STEP;
        *wait = (*wait - STEP).max(0.0);
        if is_time {
            self.knock_from_below();
        }
    }

    /// Снизу стучат: тук, тук, ту-у-ук.
    fn knock_from_below(&mut self) {
        let mut chime = Chime::call(false);
        chime.caller = Caller::Deep;
        self.start_chime(chime);
    }

    fn is_waiting(&self, station: Station) -> bool {
        let mission = self.running();
        mission.is_some_and(|mission| mission.is_open(station))
    }

    /// Ещё раз вышло. Столько, сколько нужно, — и дело сделано.
    fn count_deed(&mut self, station: Station, need: u8) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(station)) else {
            return;
        };
        mission.act.count += 1;
        if mission.act.count >= need {
            self.complete(station);
        }
    }

    /// E у этой станции держат: каждую секунду — ещё один шаг из `need`. Который он, столько и вернёт.
    fn hold_deed(&mut self, station: Station, need: u8) -> Option<u8> {
        let is_near = self.stands_at(station, 3);
        let mission = self.mission.as_mut().filter(|own| own.is_open(station))?;
        let act = &mut mission.act;
        if act.held <= 0.0 || !is_near {
            return None;
        }
        act.warm += STEP;
        let beat = act.count + 1;
        if act.warm < f64::from(beat) {
            return None;
        }
        self.count_deed(station, need);
        Some(beat)
    }

    /// E у метки: у письма окон нет, дело делают сразу. `false` — у этой остановки свой прибор.
    pub(in crate::world) fn do_deed(&mut self, stop: Stop) -> bool {
        let Stop::Station(station) = stop else {
            return false;
        };
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(station)) else {
            return false;
        };
        if mission.device(stop) != Device::Act {
            return false;
        }
        mission.act.held = STEP;
        match station {
            Tower => self.raise_tower(),
            Lantern => self.light_lantern(),
            Flash => {}
            Kettle => self.brew_tea(),
            Sip => self.sip_tea(),
            Riddle => self.ask_name(),
            HouseOne | HouseTwo | HouseThree => self.hammer(station),
            Plate => self.hang_plate(),
            Vista => self.part_clouds(),
            Shell => self.tap_core(),
            Shout => self.shout(),
            Yawn => self.yawn(),
            // Эти дела делают, пока держат E: считает их `hold_deed`.
            _ => {}
        }
        true
    }

    /// Свет на сцене: где и как ярко. Сменился — прежний гаснет.
    fn light_stage(&mut self, spots: impl IntoIterator<Item = (Vec2, f64)>) {
        let light = |(Vec2 { x, y }, power): (Vec2, f64)| Light {
            x,
            y,
            radius: RADIUS + RADIUS_PER_POWER * power,
            power,
        };
        let lights: Vec<Light> = spots.into_iter().map(light).collect();
        let Some(mission) = &mut self.mission else {
            return;
        };
        if mission.act.lit == lights {
            return;
        }
        let old = take(&mut mission.act.lamps);
        old.into_iter().for_each(|lamp| self.lights.remove(lamp));
        let lamps = lights.iter().map(|&light| self.lights.add(light));
        let lamps = lamps.collect();
        if let Some(mission) = &mut self.mission {
            (mission.act.lit, mission.act.lamps) = (lights, lamps);
        }
    }

    /// Стоит ли котик у этой станции, не дальше стольких клеток вбок.
    fn stands_at(&self, station: Station, cells: i32) -> bool {
        let mission = self.mission.as_ref();
        let at = mission.and_then(|mission| mission.place(station));
        at.is_some_and(|at| {
            let away = at - self.hero.position;
            away.x().abs() <= 16.0 * f64::from(cells) && away.y().abs() <= REACH + SLACK
        })
    }

    /// Сколько в этом деле сделано и сколько нужно. `None` — оно одно.
    pub(super) fn letter_progress(
        &self,
        mission: &Mission,
        station: Station,
    ) -> Option<(i32, i32)> {
        mission.chapter.letter()?;
        // Счёт один, и он у того дела, которое делают сейчас.
        let is_going = mission.is_open(station);
        let count = if is_going {
            mission.act.count.into()
        } else {
            0
        };
        let (have, need) = match station {
            Tower => (count, PARTS.into()),
            Crust => self.drift_dug(mission)?,
            Herbs => (mission.act.tea.picked(), HERBS.len() as i32),
            Sip => (count, tea::SIPS.into()),
            Mirror => (count, tea::JUMPS.into()),
            Riddle => (count, tea::ASKS.len() as i32),
            HouseOne | HouseTwo | HouseThree => (count, HITS.into()),
            Breath => (count, peak::BREATHS.into()),
            Shell => (count, heart::TAPS.into()),
            Ear => (count, heart::HEARS.into()),
            Litter => (mission.act.brood.found(), HIDES.len() as i32),
            Lull => (count, brood::PURRS.into()),
            Pit => self.pit_dug(mission),
            Fur => (count, flank::STROKES.into()),
            _ => return None,
        };
        Some((if mission.has(station) { need } else { have }, need))
    }

    /// Подсказка о том, что происходит прямо сейчас. `None` — хватит слов самой задачи.
    pub(super) fn letter_hint(&self, mission: &Mission) -> Option<String> {
        let words = match mission.chapter {
            Chapter::Blink => mission.blink_hint()?,
            Chapter::Tea => mission.tea_hint()?,
            _ => return None,
        };
        Some(words.into())
    }

    /// Откуда сейчас стучат: из-под сугроба, из-под домика или из Ядра.
    pub(in crate::world) fn letter_source(&self) -> Option<Vec2> {
        let mission = self.mission.as_ref()?;
        match mission.chapter {
            Chapter::Blink => mission.glint(),
            Chapter::Street => mission.street_source(),
            Chapter::Heart => mission.core(),
            _ => None,
        }
    }
}
