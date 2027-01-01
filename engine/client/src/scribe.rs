//! Писарь: складывает в файл то, что игрок отправляет другу, — песню звуком (`scene/bag/score.rs`), открытку и снимок из альбома
//! картинкой (`scene/bag/postcard.rs`, `title/album.rs`). Игра для этого другу не нужна. Пишет он в своём потоке: на телефоне это секунда-другая,
//! и кадр его не ждёт.
use crate::{scene::Parcel, worlds::parcel, App};
use mur_glitch_core::{png, sound::tune::band::record};
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    sync::mpsc::{channel, Receiver, TryRecvError},
    thread,
};

/// Отсчётов в секунде: верх у колокольчиков тихий, и половины обычного хватает.
const RATE: u32 = 22_050;

/// Писарь за делом: ответит, где лежит файл.
pub(crate) type Scribe = Receiver<io::Result<PathBuf>>;

/// Звук без сжатия, моно, 16 бит: его понимает любая программа.
fn wave(sound: &[i16]) -> Vec<u8> {
    let size = (sound.len() * 2) as u32;
    let mut file = Vec::with_capacity(44 + sound.len() * 2);
    let mut put = |bytes: &[u8]| file.extend_from_slice(bytes);
    put(b"RIFF");
    put(&(36 + size).to_le_bytes());
    put(b"WAVEfmt ");
    put(&16_u32.to_le_bytes());
    put(&1_u16.to_le_bytes());
    put(&1_u16.to_le_bytes());
    put(&RATE.to_le_bytes());
    put(&(RATE * 2).to_le_bytes());
    put(&2_u16.to_le_bytes());
    put(&16_u16.to_le_bytes());
    put(b"data");
    put(&size.to_le_bytes());
    sound.iter().for_each(|value| put(&value.to_le_bytes()));
    file
}

fn write(own: &Path, what: &Parcel) -> io::Result<PathBuf> {
    let (name, kind, file) = match what {
        Parcel::Song { tune, name } => (name, "wav", wave(&record(tune, RATE))),
        Parcel::Card { photo, name } => {
            let file = png::photo(&photo.dots, photo.wide, photo.zoom);
            (name, "png", file)
        }
    };
    let path = parcel::place(own, name, kind)?;
    fs::File::create(&path)?.write_all(&file)?;
    Ok(path)
}

impl App {
    /// Что попросили записать: в мире — открытое окно, а в главном меню — альбом.
    fn take_parcel(&mut self) -> Option<Parcel> {
        match &mut self.scene {
            Some(scene) => scene.take_parcel(),
            None => self.menu.as_mut()?.album.as_mut()?.sending.take(),
        }
    }

    /// Файл, который пора отправить: его попросили, и писарь закончил.
    pub(crate) fn asks_scribe(&mut self) -> Option<PathBuf> {
        if let Some(what) = self.take_parcel() {
            let (sender, receiver) = channel();
            let own = self.worlds.clone();
            thread::spawn(move || {
                // Окно могли закрыть: тогда ответа никто не ждёт.
                let _ = sender.send(write(&own, &what));
            });
            self.scribe = Some(receiver);
        }
        match self.scribe.as_ref()?.try_recv() {
            Err(TryRecvError::Empty) => None,
            Ok(Ok(path)) => {
                self.scribe = None;
                Some(path)
            }
            Ok(Err(_)) | Err(TryRecvError::Disconnected) => {
                self.scribe = None;
                self.parcel_sent(false);
                None
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Заголовок говорит правду: сколько отсчётов, с какой частотой и что это моно.
    #[test]
    fn the_file_says_how_to_play_it() {
        let file = wave(&[1, -2, 300]);
        assert_eq!((&file[..4], &file[8..16]), (&b"RIFF"[..], &b"WAVEfmt "[..]));
        let number = |at: usize| u32::from_le_bytes(file[at..at + 4].try_into().unwrap());
        assert_eq!(
            (file.len(), number(4), number(24), number(40)),
            (50, 42, RATE, 6)
        );
        assert_eq!(file[44..], [1, 0, 254, 255, 44, 1]);
    }
}
