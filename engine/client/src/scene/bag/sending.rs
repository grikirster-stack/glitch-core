//! Отправка другу: песня звуком, открытка и своя сказка картинкой. Файл складывает писарь ([`crate::scribe`]), кнопка пока ждёт.
//! Потом телефон сам спросит, кому отправить, а на компьютере окно скажет, что файл лежит в буфере обмена. Так же отправляет
//! снимки альбом в главном меню.
use super::{Scene, TOLD};
use mur_glitch_core::sound::tune::Tune;

pub(crate) const SEND: &str = "Отправить другу";
pub(crate) const WRITES: &str = "Записываю…";
const FAILED: &str = "Не получилось. Попробуй ещё раз";

/// Снимок: точки ряд за рядом, сколько их в ряду и во сколько раз каждая станет крупнее.
pub(crate) struct Photo {
    pub dots: Vec<u32>,
    pub wide: usize,
    pub zoom: usize,
}

/// Что записать. Имя файла увидит друг.
pub(crate) enum Parcel {
    Song { tune: Tune, name: String },
    Card { photo: Photo, name: String },
}

/// Отправка из одного окна.
pub(crate) struct Sending {
    /// Это попросили записать. Забирает его [`App`](crate::App), и пока он пишет, кнопка ждёт.
    parcel: Option<Parcel>,
    pub is_writing: bool,
    /// Чем всё кончилось и сколько секунд этому ещё висеть.
    pub told: Option<(&'static str, f64)>,
    /// Что сказать, когда файл лёг в буфер обмена.
    copied: &'static str,
}

impl Sending {
    pub fn new(copied: &'static str) -> Self {
        Self {
            parcel: None,
            is_writing: false,
            told: None,
            copied,
        }
    }

    pub fn ask(&mut self, parcel: Option<Parcel>) {
        (self.parcel, self.told) = (parcel, None);
    }

    pub fn tell(&mut self, words: &'static str) {
        self.told = Some((words, TOLD));
    }

    /// Что пора записать. Пока пишут, кнопка ждёт.
    pub fn take(&mut self) -> Option<Parcel> {
        let parcel = self.parcel.take()?;
        self.is_writing = true;
        Some(parcel)
    }

    /// Файл записали и отправили, или не вышло. На телефоне дальше спрашивает он сам.
    pub fn sent(&mut self, done: bool, is_phone: bool) {
        self.is_writing = false;
        self.told = match done {
            true if is_phone => None,
            true => Some((self.copied, 2. * TOLD)),
            false => Some((FAILED, TOLD)),
        };
    }

    /// Ответ гаснет.
    pub fn step(&mut self, seconds: f64) {
        if let Some((_, left)) = &mut self.told {
            *left -= seconds;
        }
        self.told.take_if(|(_, left)| *left <= 0.);
    }
}

impl Scene {
    /// Отправка из открытого окна.
    fn sending(&mut self) -> Option<&mut Sending> {
        let song = self.score.as_mut().map(|score| &mut score.sending);
        let card = self.postcard.as_mut().map(|card| &mut card.sending);
        let tale = self.storybook.as_mut().map(|book| &mut book.sending);
        song.or(card).or(tale)
    }

    pub(crate) fn take_parcel(&mut self) -> Option<Parcel> {
        self.sending()?.take()
    }

    pub(crate) fn parcel_sent(&mut self, done: bool) {
        let is_phone = self.phone;
        if let Some(sending) = self.sending() {
            sending.sent(done, is_phone);
        }
    }

    /// Кадр окна: ответ на отправку гаснет.
    pub(crate) fn step_sending(&mut self, seconds: f64) {
        self.settle_score();
        if let Some(sending) = self.sending() {
            sending.step(seconds);
        }
    }
}
