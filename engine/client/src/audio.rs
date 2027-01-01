//! Звук клиента. Игра шлёт заявки, а микшер живёт в потоке динамиков: ни один не ждёт другого.

use mur_glitch_core::{
    math::Vec2,
    sound::{
        mixer::{Hum, Mixer, STEP},
        tune::Note,
        Cue,
    },
};
use std::sync::mpsc::{channel, Receiver, Sender, TryRecvError};
use std::time::Instant;

/// Пар отсчётов в секунду. Под свои динамики их подгонит система.
pub const RATE: u32 = 44_100;
/// Отсчётов в одной порции: левый и правый по очереди.
pub const BLOCK: usize = STEP * 2;

enum Order {
    Play(Cue),
    /// Вентиляции, которые сейчас гудят.
    Hum(Vec<Hum>),
    /// Середина экрана и сколько мира видно в ширину.
    Listen(Vec2, f64),
    /// Уровень «Звук» из настроек.
    Level(u8),
    /// Начать песню из этих нот. Без нот песня смолкает.
    Song(Vec<Note>),
    /// Песня отступает на столько секунд.
    Yield(f64),
}

/// Сторона игры. Пока динамиков нет, заявки пропадают.
#[derive(Default)]
pub struct Voice(Option<Sender<Order>>);

impl Voice {
    /// Подключить динамики. Прежние замолкают.
    pub fn speaker(&mut self) -> Speaker {
        let (sender, orders) = channel();
        self.0 = Some(sender);
        Speaker {
            orders,
            mixer: Mixer::new(RATE.into()),
            born: Instant::now(),
        }
    }

    pub fn play(&self, cue: Cue) {
        self.send(Order::Play(cue));
    }

    /// Прочие вентиляции замолчат.
    pub fn hum(&self, hums: Vec<Hum>) {
        self.send(Order::Hum(hums));
    }

    pub fn listen(&self, ear: Vec2, width: f64) {
        self.send(Order::Listen(ear, width));
    }

    pub fn set_level(&self, level: u8) {
        self.send(Order::Level(level));
    }

    /// Начать песню. Без нот та, что звучит, смолкает.
    pub fn sing(&self, notes: Vec<Note>) {
        self.send(Order::Song(notes));
    }

    /// Песня отступает: столько секунд звучит важное.
    pub fn yield_for(&self, seconds: f64) {
        self.send(Order::Yield(seconds));
    }

    /// Подслушать, что игра просит сыграть. В ответе — чем звучало с прошлого раза.
    #[cfg(test)]
    pub fn overhear(&mut self) -> impl Fn() -> Vec<Cue> {
        let (sender, orders) = channel();
        self.0 = Some(sender);
        let played = |order| match order {
            Order::Play(cue) => Some(cue),
            _ => None,
        };
        move || orders.try_iter().filter_map(played).collect()
    }

    fn send(&self, order: Order) {
        if let Some(sender) = &self.0 {
            // Динамики могли закрыться, игре это не мешает.
            let _ = sender.send(order);
        }
    }
}

/// Сторона динамиков.
pub struct Speaker {
    orders: Receiver<Order>,
    mixer: Mixer,
    born: Instant,
}

impl Speaker {
    /// Смешать следующую порцию. `false` — игра закрылась, играть больше нечего.
    pub fn fill(&mut self, out: &mut [i16; BLOCK]) -> bool {
        let open = self.obey();
        // Звуки готовятся по одному за порцию, чтобы ни одна не опоздала.
        self.mixer.warm();
        for (pair, mixed) in out.as_chunks_mut().0.iter_mut().zip(self.mixer.mix()) {
            *pair = mixed.map(|value| (value * f32::from(i16::MAX)) as i16);
        }
        open
    }

    /// Выполнить заявки. Зовут и без динамиков, чтобы старые не прозвучали потом разом.
    pub fn obey(&mut self) -> bool {
        loop {
            match self.orders.try_recv() {
                Ok(Order::Play(cue)) => {
                    let now = self.born.elapsed().as_millis() as u64;
                    self.mixer.play(cue, now);
                }
                Ok(Order::Hum(hums)) => self.mixer.set_hums(&hums),
                Ok(Order::Listen(ear, width)) => self.mixer.listen(ear, width),
                Ok(Order::Level(level)) => self.mixer.set_level(level),
                Ok(Order::Song(notes)) if notes.is_empty() => self.mixer.band.hush(),
                Ok(Order::Song(notes)) => self.mixer.band.play(notes),
                Ok(Order::Yield(seconds)) => self.mixer.band.yield_for(seconds),
                Err(TryRecvError::Empty) => return true,
                Err(TryRecvError::Disconnected) => return false,
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::sound::tune::{Mood, Name, Tune};

    /// Самый громкий отсчёт за столько порций.
    fn loudest(speaker: &mut Speaker, blocks: usize) -> u16 {
        let block = |_| {
            let mut out = [0; BLOCK];
            assert!(speaker.fill(&mut out));
            out.into_iter().map(i16::unsigned_abs).max().unwrap()
        };
        (0..blocks).map(block).max().unwrap()
    }

    /// Песня доходит до динамиков. Попросили смолкнуть — через секунду тихо, а без звука её и не слышно.
    #[test]
    fn a_song_reaches_the_speakers_and_stops_when_asked() {
        let mut voice = Voice::default();
        let mut speaker = voice.speaker();
        assert_eq!(loudest(&mut speaker, 20), 0);
        let mood = Mood {
            beat: 0.7,
            is_minor: false,
            is_night: false,
        };
        let names = [
            Name::sung(&[1, 2]).unwrap(),
            Name::sung(&[4, 1, 4]).unwrap(),
        ];
        let notes = Tune::of(&names, mood, 0).unwrap().notes;
        voice.sing(notes.clone());
        assert!(loudest(&mut speaker, 400) > 1500);
        voice.sing(Vec::new());
        loudest(&mut speaker, 100);
        assert_eq!(loudest(&mut speaker, 20), 0);
        voice.set_level(0);
        voice.sing(notes);
        loudest(&mut speaker, 1);
        assert_eq!(loudest(&mut speaker, 400), 0);
    }
}
