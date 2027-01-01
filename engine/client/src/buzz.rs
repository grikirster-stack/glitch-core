//! Стук в ладонях: телефон вздрагивает в такт, когда снизу стучат, и мурлычет, когда мурлычут рядом. Решают это те же
//! заявки, что и звук, поэтому пальцы не расходятся с ушами. А звук выключен — стук всё равно чувствуется.
//!
//! Здесь только узор: сколько миллисекунд и как сильно. Мотор крутит android/Episode.java. Выключается это кнопкой
//! «Вибрация», а общий выключатель вибрации телефон слушает сам.

use mur_glitch_core::{
    math::Vec2,
    sound::{mixer::HEARING, Cue, Sound},
};
use std::f64::consts::PI;

/// Сколько миллисекунд и с какой силой, до 255. Ноль — пауза.
pub type Pulse = (u16, u8);

/// Короткий удар снизу.
const KNOCK: u16 = 45;
/// Мурлыканье: толчок, пауза и сколько их подряд. Сила растёт и гаснет, как дыхание.
const PURR: (u16, u16, usize) = (22, 26, 28);
/// Слабее этой доли громкости пальцы не чувствуют, а самый слабый толчок, который ещё чувствуют, — такой силы.
const FAINT: f64 = 0.05;
const LEAST: f64 = 70.;

/// Что почувствуют ладони в этом кадре.
#[derive(Default)]
pub(crate) struct Buzz(Option<Vec<Pulse>>);

impl Buzz {
    /// Прозвучало в этом кадре. `ear` — середина экрана: далёкий стук слабее, как и на слух.
    pub fn feel(&mut self, cues: &[Cue], ear: Vec2) {
        let felt = cues.iter().filter_map(|cue| {
            let power = power(cue, ear);
            (power >= FAINT).then(|| Some((pattern(cue, power)?, power)))?
        });
        // Мотор один: из всего, что прозвучало разом, он повторит самое сильное.
        let strongest = felt.max_by(|(_, a), (_, b)| a.total_cmp(b));
        if let Some((pulses, _)) = strongest {
            self.0 = Some(pulses);
        }
    }

    /// Вибрацию включили: телефон мурлычет, и сразу понятно, какая она.
    pub fn greet(&mut self) {
        self.0 = Some(purr(1., 0.8));
    }

    /// Узор, который пора отдать мотору. Каждый — один раз.
    pub fn take(&mut self) -> Option<Vec<Pulse>> {
        self.0.take()
    }
}

/// Громкость заявки там, где котик, от нуля до единицы: так же её считает микшер.
fn power(cue: &Cue, ear: Vec2) -> f64 {
    let near = cue.at.map_or(1., |at| 1. - ear.distance_to(at) / HEARING);
    let loud = 10_f64.powf(f64::from(cue.volume) / 20.);
    (loud * near).clamp(0., 1.)
}

/// Узор звука. `None` — его только слышно.
fn pattern(cue: &Cue, power: f64) -> Option<Vec<Pulse>> {
    match cue.sound {
        Sound::KnockDeep => Some(vec![(KNOCK, strength(power))]),
        // Длинный удар снизу — тоже мурлыканье.
        Sound::KnockPurr => Some(purr(cue.pitch.low.into(), power)),
        _ => None,
    }
}

/// Чем ниже мурлычут, тем дольше.
fn purr(pitch: f64, power: f64) -> Vec<Pulse> {
    let (push, rest, count) = PURR;
    let count = (count as f64 / pitch.clamp(0.5, 1.5)).round() as usize;
    let breath = |i: usize| (PI * (i as f64 + 0.5) / count as f64).sin();
    let pulses = (0..count).flat_map(|i| [(push, strength(power * breath(i))), (rest, 0)]);
    pulses.collect()
}

fn strength(power: f64) -> u8 {
    (LEAST + (255. - LEAST) * power).round() as u8
}

#[cfg(test)]
mod tests {
    use super::*;

    const EAR: Vec2 = Vec2 { x: 100., y: 100. };

    fn cue(sound: Sound, volume: f32, at: Option<Vec2>) -> Cue {
        Cue {
            sound,
            at,
            volume,
            pitch: 1.0.into(),
        }
    }

    fn felt(cues: &[Cue]) -> Option<Vec<Pulse>> {
        let mut buzz = Buzz::default();
        buzz.feel(cues, EAR);
        buzz.take()
    }

    /// Рядом стучат сильно, издалека слабее, а за краем слуха не чувствуется ничего. Монеты и шаги только слышно.
    #[test]
    fn a_knock_is_stronger_when_it_is_near() {
        let knock = |away: f64| {
            let at = EAR.offset(away, 0.);
            felt(&[cue(Sound::KnockDeep, -1., Some(at))]).map(|pulses| pulses[0].1)
        };
        let (near, far) = (knock(20.).unwrap(), knock(500.).unwrap());
        assert!(
            near > 220 && far < near - 60 && far > LEAST as u8,
            "{near} {far}"
        );
        assert_eq!(knock(HEARING), None);
        for sound in Sound::ALL {
            let is_felt = matches!(sound, Sound::KnockDeep | Sound::KnockPurr);
            assert_eq!(
                felt(&[cue(sound, 0., None)]).is_some(),
                is_felt,
                "{sound:?}"
            );
        }
    }

    /// Мурлыкает телефон больше секунды, частыми слабыми толчками: посередине сильнее, чем по краям.
    #[test]
    fn a_purr_breathes_in_and_out() {
        let purr = felt(&[cue(Sound::KnockPurr, -2., None)]).unwrap();
        let long: u32 = purr.iter().map(|&(ms, _)| u32::from(ms)).sum();
        assert!((1000..1800).contains(&long), "{long}");
        let pushes: Vec<u8> = purr.iter().map(|&(_, power)| power).step_by(2).collect();
        let rests = purr.iter().skip(1).step_by(2);
        assert!(rests.into_iter().all(|&(_, power)| power == 0));
        let middle = pushes[pushes.len() / 2];
        assert!(middle > pushes[0] + 50 && middle > pushes[pushes.len() - 1] + 50);
        assert!(purr.iter().all(|&(ms, _)| (15..40).contains(&ms)));
        // Мурра и Большой Мур мурлычут ниже, а потому дольше.
        let mut deep = cue(Sound::KnockPurr, -2., None);
        deep.pitch = 0.6.into();
        assert!(felt(&[deep]).unwrap().len() > purr.len() * 3 / 2);
    }

    /// Вместе стукнули и замурлыкали — повторит то, что громче, и ровно один раз.
    #[test]
    fn the_loudest_wins_and_is_told_once() {
        let mut buzz = Buzz::default();
        let far = Some(EAR.offset(600., 0.));
        let cues = [
            cue(Sound::KnockPurr, -8., far),
            cue(Sound::KnockDeep, -1., None),
        ];
        buzz.feel(&cues, EAR);
        assert_eq!(buzz.take().unwrap().len(), 1);
        assert_eq!(buzz.take(), None);
        buzz.feel(&[], EAR);
        assert_eq!(buzz.take(), None);
    }
}
