//! Голос системы в своём потоке. Он грузится долю секунды, а замолкает не сразу, и кадр его не ждёт.

use super::{Order, Report, Speech};
use std::{
    sync::{
        atomic::{AtomicBool, AtomicUsize, Ordering},
        mpsc::{channel, Receiver, RecvTimeoutError, Sender},
        Arc,
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

/// Как часто спрашиваем, не договорил ли.
const POLL: Duration = Duration::from_millis(40);
/// Игру закрывают — столько ждём, чтобы голос не договаривал без неё.
const FAREWELL: Duration = Duration::from_millis(300);

/// Голос, который говорит сам. Его только просят.
pub trait Speaker {
    /// Начать говорить. Прежние слова уже сказаны или прерваны.
    fn say(&mut self, speech: &Speech);
    /// Замолчать на полуслове.
    fn hush(&mut self);
    fn report(&mut self) -> Report;
}

/// Что видно со стороны игры.
#[derive(Default)]
struct State {
    /// Сколько просьб голос ещё не разобрал: пока они есть, он занят.
    waits: AtomicUsize,
    is_busy: AtomicBool,
    is_missing: AtomicBool,
}

/// Сторона игры.
pub struct Voice {
    /// Пусто — игру закрывают.
    orders: Option<Sender<Order>>,
    state: Arc<State>,
    thread: JoinHandle<()>,
}

impl Voice {
    /// Голос заводят уже в его потоке. `None` — в системе его нет.
    pub fn start<S: Speaker + 'static>(make: impl FnOnce() -> Option<S> + Send + 'static) -> Self {
        let (orders, inbox) = channel();
        let state = Arc::new(State::default());
        let told = state.clone();
        let thread = thread::spawn(move || speak(make(), &inbox, &told));
        Self {
            orders: Some(orders),
            state,
            thread,
        }
    }

    pub fn obey(&self, order: Order) {
        self.state.waits.fetch_add(1, Ordering::AcqRel);
        if let Some(orders) = &self.orders {
            let _ = orders.send(order);
        }
    }

    pub fn report(&self) -> Report {
        // Порядок важен: разобранная просьба уже записала, занят ли голос.
        let waits = self.state.waits.load(Ordering::Acquire) > 0;
        let is_busy = waits || self.state.is_busy.load(Ordering::Acquire);
        Report {
            is_busy,
            // Пока просьбы ждут, известно только о прежнем языке.
            is_missing: !is_busy && self.state.is_missing.load(Ordering::Acquire),
        }
    }
}

impl Drop for Voice {
    fn drop(&mut self) {
        self.orders = None;
        let from = Instant::now();
        while !self.thread.is_finished() && from.elapsed() < FAREWELL {
            thread::sleep(Duration::from_millis(5));
        }
    }
}

fn speak<S: Speaker>(mut speaker: Option<S>, orders: &Receiver<Order>, state: &State) {
    let mut is_busy = false;
    loop {
        let order = if is_busy {
            orders.recv_timeout(POLL)
        } else {
            orders.recv().map_err(RecvTimeoutError::from)
        };
        match (&mut speaker, &order) {
            (Some(speaker), Ok(Order::Say(speech))) => speaker.say(speech),
            (Some(speaker), Ok(Order::Hush) | Err(RecvTimeoutError::Disconnected)) => {
                speaker.hush();
            }
            _ => {}
        }
        if order == Err(RecvTimeoutError::Disconnected) {
            break;
        }
        let report = match &mut speaker {
            Some(speaker) => speaker.report(),
            None => Report {
                is_busy: false,
                is_missing: true,
            },
        };
        is_busy = report.is_busy;
        state.is_busy.store(is_busy, Ordering::Release);
        state.is_missing.store(report.is_missing, Ordering::Release);
        if order.is_ok() {
            state.waits.fetch_sub(1, Ordering::AcqRel);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    /// Говорит по пять миллисекунд на букву и записывает всё, о чём просили.
    struct Fake {
        told: Arc<Mutex<Vec<String>>>,
        until: Option<Instant>,
        knows: bool,
    }

    impl Speaker for Fake {
        fn say(&mut self, speech: &Speech) {
            self.told.lock().unwrap().push(speech.text.clone());
            self.knows = speech.lang == "ru";
            let long = Duration::from_millis(5 * speech.text.len() as u64);
            self.until = self.knows.then(|| Instant::now() + long);
        }

        fn hush(&mut self) {
            // Голос замолкает не сразу.
            thread::sleep(Duration::from_millis(30));
            self.told.lock().unwrap().push("тише".into());
            self.until = None;
        }

        fn report(&mut self) -> Report {
            Report {
                is_busy: self.until.is_some_and(|until| Instant::now() < until),
                is_missing: !self.knows,
            }
        }
    }

    fn say(text: &str, lang: &'static str) -> Order {
        Order::Say(Speech {
            text: text.into(),
            lang,
            tone: 0,
            loud: 0,
        })
    }

    fn wait(voice: &Voice) -> Duration {
        let from = Instant::now();
        while voice.report().is_busy {
            thread::sleep(Duration::from_millis(1));
        }
        from.elapsed()
    }

    #[test]
    fn the_voice_is_busy_from_the_order_to_the_last_word() {
        let told = Arc::new(Mutex::new(Vec::new()));
        let heard = told.clone();
        let voice = Voice::start(move || {
            // Пока голос грузится, он уже занят.
            thread::sleep(Duration::from_millis(50));
            Some(Fake {
                told: heard,
                until: None,
                knows: true,
            })
        });
        assert_eq!(voice.report(), Report::default());
        voice.obey(say("meow meow meow", "ru"));
        assert!(voice.report().is_busy);
        assert!(wait(&voice) >= Duration::from_millis(100));
        // Прервали и сразу сказали другое. Между ними голос ни на миг не свободен.
        voice.obey(say(&"meow ".repeat(1000), "ru"));
        thread::sleep(Duration::from_millis(20));
        voice.obey(Order::Hush);
        voice.obey(say("purr purr purr purr", "ru"));
        assert!(wait(&voice) >= Duration::from_millis(100));
        assert!(!voice.report().is_missing);
        voice.obey(say("nuqneH", "tlh"));
        wait(&voice);
        assert!(voice.report().is_missing);
        // Игру закрыли посреди слова: договаривать некому.
        voice.obey(say(&"meow ".repeat(1000), "ru"));
        drop(voice);
        let from = Instant::now();
        while told.lock().unwrap().len() < 7 && from.elapsed() < Duration::from_secs(5) {
            thread::sleep(Duration::from_millis(5));
        }
        let told = told.lock().unwrap();
        let sizes: Vec<_> = told.iter().map(String::len).collect();
        assert_eq!(sizes, [14, 5000, 8, 19, 6, 5000, 8]);
    }

    #[test]
    fn a_system_without_a_voice_says_so() {
        let voice = Voice::start(|| None::<Fake>);
        voice.obey(say("meow", "ru"));
        wait(&voice);
        assert!(voice.report().is_missing);
        voice.obey(Order::Hush);
        wait(&voice);
    }
}
