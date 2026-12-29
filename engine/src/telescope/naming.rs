//! Имя для звезды (docs/adr/0039-answer-me.md, глава 6): его складывают из трёх голосов в той же ночной линзе,
//! где отвечают семёрке. Состояние принадлежит открытому окну: пока не нажали «Назвать», звезда об имени не знает.

use super::{
    answer_sky::{voice, AnswerSky, Orbit, Voice},
    Beacon, BeaconArt,
};
use crate::{
    afar::{Name, Temper, SYLLABLES},
    canvas::{Canvas, Rect},
    echo::{
        song::{pitch, SCALE},
        tone,
    },
    knock::{Chime, Hit},
    seven::BELL_DO,
    sound::{Cue, Sound},
};
use alloc::vec::Vec;

/// Через сколько секунд после третьего слога звезда поёт своё имя.
const SINGS: f64 = 0.8;

/// Голоса, которые уже выбрали, и то, как звезда поёт из них имя.
pub struct Naming {
    steps: Vec<u8>,
    temper: Temper,
    /// На каком голосе рамка крестовины.
    pub cursor: Option<usize>,
    sounding: Option<usize>,
    pulse: f64,
    /// Звезда поёт своё имя, и сколько слогов уже спела.
    song: Option<Chime>,
    sung: usize,
}

impl Naming {
    /// Имя для звезды с таким нравом: петь его она будет в своём ритме.
    pub fn new(temper: Temper) -> Self {
        Self {
            steps: Vec::new(),
            temper,
            cursor: None,
            sounding: None,
            pulse: 0.0,
            song: None,
            sung: 0,
        }
    }

    /// Ступени выбранных слогов.
    pub fn steps(&self) -> &[u8] {
        &self.steps
    }

    /// Имя, когда в нём все три слога.
    pub fn name(&self) -> Option<Name> {
        let steps = <[u8; SYLLABLES]>::try_from(self.steps.as_slice()).ok()?;
        Name::new(steps)
    }

    /// Выбрать голос. Имя уже сложено — с этого слога начинается другое.
    pub fn press(&mut self, seat: usize) -> Option<Cue> {
        let &color = SCALE.get(seat)?;
        self.cursor = None;
        if self.steps.len() == SYLLABLES {
            self.steps.clear();
        }
        self.steps.push(seat as u8);
        self.song = self.name().map(|name| {
            let score = self.temper.score(Some(name.notes()), SINGS);
            let shines = score.map(|hit| Hit {
                shines: true,
                ..hit
            });
            Chime::of(shines.to_vec(), false)
        });
        self.sung = 0;
        Some(self.ding(seat, BELL_DO * pitch(color)))
    }

    pub fn move_cursor(&mut self, step: i32) {
        let last = self.steps.last().map_or(0, |&step| usize::from(step));
        self.cursor = Some(match self.cursor {
            None => last,
            Some(seat) => (seat as i32 + step.signum()).rem_euclid(SCALE.len() as i32) as usize,
        });
    }

    /// Спеть голос под рамкой. Рамка остаётся на месте: имя бывает и «Лу-лу-лу».
    pub fn sing(&mut self) -> Option<Cue> {
        let seat = self.cursor.unwrap_or(0);
        let cue = self.press(seat);
        self.cursor = Some(seat);
        cue
    }

    /// Убрать последний слог. `false` — убирать нечего.
    pub fn undo(&mut self) -> bool {
        self.song = None;
        self.steps.pop().is_some()
    }

    fn ding(&mut self, seat: usize, pitch: f64) -> Cue {
        (self.sounding, self.pulse) = (Some(seat), 1.0);
        Cue {
            sound: Sound::KnockDing,
            at: None,
            volume: -5.0,
            pitch: pitch.into(),
        }
    }

    /// Прошло столько секунд. Звезда поёт своё имя сама.
    pub fn tick(&mut self, dt: f64) -> Option<Cue> {
        self.pulse = (self.pulse - 2.5 * dt).max(0.0);
        let (strikes, is_over) = self.song.as_mut()?.step(dt);
        if is_over {
            self.song = None;
        }
        let hit = strikes.first()?;
        let seat = usize::from(*self.steps.get(self.sung)?);
        self.sung += 1;
        let cue = self.ding(seat, 2.0 * hit.voice());
        Some(cue)
    }

    /// Поёт ли она сейчас.
    pub fn is_singing(&self) -> bool {
        self.song.is_some()
    }

    /// Как ярко звезда мигает, пока поёт.
    pub fn light(&self) -> f64 {
        self.song.as_ref().map_or(0.0, Chime::star)
    }
}

/// Небо, на котором складывают имя.
#[derive(Default)]
pub struct NamingSky {
    sky: AnswerSky,
    star: BeaconArt,
}

impl NamingSky {
    pub fn draw(
        &mut self,
        canvas: &mut Canvas,
        room: Rect,
        orbit: Orbit,
        naming: &Naming,
        time: f64,
        calm: bool,
    ) {
        let time = if calm { 0.0 } else { time };
        self.sky.backdrop(canvas, room, orbit, time);
        // От звезды к голосам, из которых сложено имя.
        for &step in &naming.steps {
            let seat = usize::from(step);
            let ray = tone(SCALE[seat]).alpha(0.55);
            canvas.stroke(orbit.center, orbit.spot(seat), 2.0, ray);
        }
        let first = naming
            .steps
            .first()
            .map_or(0, |&step| SCALE[usize::from(step)]);
        let star = Beacon {
            color: first,
            light: naming.light(),
        };
        self.star
            .draw(canvas, orbit.center, orbit.radius * 0.36, star, time);
        for i in 0..SCALE.len() {
            let is_sounding = naming.sounding == Some(i) && !calm;
            let look = Voice {
                bright: true,
                selected: naming.steps.iter().any(|&step| usize::from(step) == i),
                cursor: naming.cursor == Some(i),
                pulse: if is_sounding { naming.pulse } else { 0.0 },
                ..Voice::default()
            };
            voice(canvas, orbit, i, look);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const DT: f64 = 1.0 / 60.0;

    fn listen(naming: &mut Naming, seconds: f64) -> Vec<(i32, f32)> {
        let frames = (seconds / DT) as i32;
        let heard = (0..frames).filter_map(|frame| {
            let cue = naming.tick(DT)?;
            Some((frame, cue.pitch.low))
        });
        heard.collect()
    }

    #[test]
    fn three_voices_make_a_name_and_the_star_sings_it() {
        let mut naming = Naming::new(Temper::Climber);
        for (count, seat) in [4, 6].into_iter().enumerate() {
            assert!(naming.press(seat).is_some());
            assert_eq!((naming.steps().len(), naming.name()), (count + 1, None));
        }
        assert_eq!(listen(&mut naming, 3.0), [], "имя ещё не сложено");
        naming.press(0);
        assert_eq!(naming.name(), Name::new([4, 6, 0]));
        let heard = listen(&mut naming, 5.0);
        assert_eq!(heard.len(), 3);
        // Ритм — верхолаза: длинный удар, а за ним два коротких.
        let gaps = [heard[1].0 - heard[0].0, heard[2].0 - heard[1].0];
        assert!(gaps[0] > gaps[1] + 15, "{gaps:?}");
        assert!(
            heard[1].1 > heard[0].1 && heard[0].1 > heard[2].1,
            "и ноты те же"
        );
        assert_eq!(listen(&mut naming, 5.0), [], "спела один раз");
    }

    #[test]
    fn a_name_can_be_undone_and_started_over() {
        let mut naming = Naming::new(Temper::Digger);
        assert!(!naming.undo(), "убирать нечего");
        for seat in [1, 1, 1] {
            naming.press(seat);
        }
        assert_eq!(
            naming.name(),
            Name::new([1, 1, 1]),
            "слоги бывают и одинаковые"
        );
        assert!(naming.undo());
        assert_eq!((naming.steps(), naming.name()), (&[1, 1][..], None));
        naming.press(5);
        naming.press(3);
        assert_eq!(
            naming.steps(),
            [3],
            "с четвёртого голоса начинается другое имя"
        );
        assert_eq!(naming.press(7), None, "голосов только семь");
    }

    #[test]
    fn the_cross_walks_the_ring_and_stays_where_it_sang() {
        let mut naming = Naming::new(Temper::Digger);
        naming.move_cursor(1);
        assert_eq!(naming.cursor, Some(0));
        naming.move_cursor(-1);
        assert_eq!(naming.cursor, Some(6));
        naming.sing();
        naming.sing();
        assert_eq!((naming.steps(), naming.cursor), (&[6, 6][..], Some(6)));
    }
}
