//! Рекорды курорта: самый длинный прыжок и самая большая скорость. Их показывает табло и помнит
//! хроника мира (`note_jump` и `note_speed` из scripts/world/cableway.gd).

use super::GameWorld;
use crate::{
    body::{center, TILE},
    catalog::Machine as Kind,
    godot::Variant,
    hero::Feats,
    math::{floor, round},
    sound::{Cue, Sound},
    state::State,
};
use alloc::{string::String, vec, vec::Vec};

/// Столько миллисекунд после рекорда табло мигает.
const FRESH: i64 = 8000;
/// Столько после рекорда последним на табло остаётся прыжок, хотя заезд кончился уже после него.
const HOLD: i64 = 3000;
/// Длина ника на табло.
const NICK: usize = 10;

/// Чем кончился заезд.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Run {
    /// Прыжком во столько клеток.
    Jump(f64),
    /// Прыжком, после которого котик разбился.
    Crash(f64),
    /// Остановкой. Лучшая скорость, км/ч.
    Speed(i32),
}

/// Рекорд, поставленный на последнем шаге: клетки или км/ч.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Best {
    Jump(i32),
    Speed(i32),
}

/// Что помнит табло. Рядом с каждым числом — ник.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Records {
    /// Самый длинный прыжок, клетки. Ноль — никто ещё не прыгал.
    pub jump: (f64, String),
    /// Самая большая скорость, км/ч.
    pub speed: (i32, String),
    pub last: Option<(Run, String)>,
    /// Когда поставили рекорд, миллисекунды часов мира.
    since: i64,
}

impl Default for Records {
    fn default() -> Self {
        Self {
            jump: (0., String::new()),
            speed: (0, String::new()),
            last: None,
            since: -FRESH,
        }
    }
}

impl Records {
    /// `now` — часы мира, секунды.
    pub(super) fn read(file: &Variant, now: f64) -> Self {
        let text = |value: &Variant| value.as_str().unwrap_or_default().into();
        let mut records = Self::default();
        if let [tiles, nick] = file.list("rj") {
            records.jump = (tiles.as_float().unwrap_or(0.), text(nick));
        }
        if let [speed, nick] = file.list("rs") {
            let speed = speed.as_int().unwrap_or(0);
            records.speed = (i32::try_from(speed).unwrap_or(0), text(nick));
        }
        if let [kind, number, nick, crashed] = file.list("rl") {
            let number = number.as_float().unwrap_or(0.);
            let run = match kind.as_str() {
                Some("jump") if *crashed == Variant::Bool(true) => Some(Run::Crash(number)),
                Some("jump") => Some(Run::Jump(number)),
                Some("speed") => Some(Run::Speed(number as i32)),
                _ => None,
            };
            records.last = run.map(|run| (run, text(nick)));
        }
        let left = file.int("rt", 0).clamp(0, FRESH);
        records.since = millis(now).saturating_sub(FRESH - left);
        records
    }

    pub(super) fn save(&self, file: &mut Variant, now: f64) {
        let (kind, number, crashed) = match self.last {
            Some((Run::Jump(tiles), _)) => ("jump", tiles, false),
            Some((Run::Crash(tiles), _)) => ("jump", tiles, true),
            Some((Run::Speed(speed), _)) => ("speed", speed.into(), false),
            None => ("", 0., false),
        };
        let nick = self.last.as_ref().map_or("", |(_, nick)| nick);
        let row = |cells| Variant::Array(cells);
        let (tiles, jumper) = &self.jump;
        file.set("rj", row(vec![(*tiles).into(), jumper.as_str().into()]));
        let (speed, racer) = &self.speed;
        let speed = i64::from(*speed);
        file.set("rs", row(vec![speed.into(), racer.as_str().into()]));
        let last = vec![kind.into(), number.into(), nick.into(), crashed.into()];
        file.set("rl", row(last));
        file.set("rt", (FRESH - self.age(now)).max(0));
    }

    fn age(&self, now: f64) -> i64 {
        millis(now).saturating_sub(self.since)
    }

    /// Рекорд только что поставили, табло мигает.
    pub fn is_fresh(&self, now: f64) -> bool {
        self.age(now) < FRESH
    }

    fn add_jump(&mut self, tiles: f64, crashed: bool, nick: &str) -> Option<Best> {
        // На табло — десятые доли клетки.
        let shown = f64::from(floor(tiles / 0.1 + 0.5)) * 0.1;
        let run = if crashed { Run::Crash } else { Run::Jump };
        self.last = Some((run(shown), nick.into()));
        let is_best = !crashed && tiles > self.jump.0 + 0.05;
        is_best.then(|| {
            self.jump = (shown, nick.into());
            Best::Jump(round(tiles))
        })
    }

    fn add_run(&mut self, speed: i32, nick: &str, now: f64) -> Option<Best> {
        let is_leap = matches!(self.last, Some((Run::Jump(_) | Run::Crash(_), _)));
        if !is_leap || self.age(now) > HOLD {
            self.last = Some((Run::Speed(speed), nick.into()));
        }
        (speed > self.speed.0).then(|| {
            self.speed = (speed, nick.into());
            Best::Speed(speed)
        })
    }
}

fn millis(seconds: f64) -> i64 {
    (seconds * 1000.) as i64
}

impl GameWorld {
    /// Котик допрыгнул или доехал: табло запоминает, а рекорд ещё и трубит фанфарами.
    pub(super) fn score(&mut self) {
        let Feats { leapt, raced, .. } = self.hero.feats;
        let now = self.clock.seconds;
        let nick: String = match self.sower.nick.as_str() {
            "" => "Котик".into(),
            nick => nick.chars().take(NICK).collect(),
        };
        let jump = leapt.and_then(|(tiles, crashed)| self.records.add_jump(tiles, crashed, &nick));
        if let Some(best) = jump {
            self.praise(best, &nick);
        }
        // Клетка — метр.
        let speed = raced.map(|speed| round(speed / TILE * 3.6));
        let run = speed.and_then(|speed| self.records.add_run(speed, &nick, now));
        if let Some(best) = run {
            self.praise(best, &nick);
        }
    }

    fn praise(&mut self, best: Best, nick: &str) {
        self.records.since = millis(self.clock.seconds);
        self.bests.push(best);
        let (kind, number) = match best {
            Best::Jump(tiles) => ("jump", tiles),
            Best::Speed(speed) => ("speed", speed),
        };
        self.note(kind, nick, number.into());
        let boards = self.buildings.iter().filter(|b| b.kind == Kind::Scoreboard);
        let cues: Vec<Cue> = boards
            .map(|board| Cue {
                sound: Sound::Fanfare,
                at: Some(center((board.cell.x, board.cell.y)).offset(0., -24.)),
                volume: -4.,
                pitch: 1.0.into(),
            })
            .collect();
        cues.into_iter().for_each(|cue| self.ring(cue));
    }
}
