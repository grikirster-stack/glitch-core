//! Песня из имён одним файлом: её просят в окне с нотами (`scene/bag/score.rs`) и отправляют другу звуком. Играть в игру для
//! этого другу не нужно. Пишет её свой поток: целая песня на телефоне складывается секунду-другую, и кадр её не ждёт.
use crate::{scene::Record, worlds::parcel, App};
use mur_glitch_core::sound::tune::band::record;
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    sync::mpsc::{channel, Receiver, TryRecvError},
    thread,
};

/// Отсчётов в секунде: верх у колокольчиков тихий, и половины обычного хватает.
const RATE: u32 = 22_050;

/// Писарь, который складывает песню: ответит, где она лежит.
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

fn write(own: &Path, Record { tune, name }: &Record) -> io::Result<PathBuf> {
    let path = parcel::place(own, name, "wav")?;
    fs::File::create(&path)?.write_all(&wave(&record(tune, RATE)))?;
    Ok(path)
}

impl App {
    /// Песня, которую пора отправить: её попросили, и писарь закончил.
    pub(crate) fn asks_song(&mut self) -> Option<PathBuf> {
        let scene = self.scene.as_mut()?;
        if let Some(record) = scene.take_record() {
            let (sender, receiver) = channel();
            let own = self.worlds.clone();
            thread::spawn(move || {
                // Окно могли закрыть: тогда ответа никто не ждёт.
                let _ = sender.send(write(&own, &record));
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
                scene.record_sent(false);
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
