//! Звук клиента. Игра шлёт заявки, а микшер живёт в потоке динамиков: ни один не ждёт другого.

use mur_glitch_core::{
    math::Vec2,
    sound::{
        mixer::{Hum, Mixer, STEP},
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
                Err(TryRecvError::Empty) => return true,
                Err(TryRecvError::Disconnected) => return false,
            }
        }
    }
}
