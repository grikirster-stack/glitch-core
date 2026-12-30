//! Журнал сервера: строки, которые читает владелец. Пишет их свой поток. Файл, куда направили вывод, ждёт диска, а окно
//! Windows, пока в нём выделен текст, — самого владельца. Мир не ждёт ни того ни другого.

use std::{
    io::Write,
    sync::mpsc::{channel, Sender},
    thread::{self, JoinHandle},
};

pub struct Journal {
    lines: Option<Sender<String>>,
    writer: Option<JoinHandle<()>>,
}

impl Journal {
    pub fn new(mut out: impl Write + Send + 'static) -> Self {
        let (lines, inbox) = channel::<String>();
        let writer = thread::spawn(move || {
            for line in inbox {
                // Писать некуда: кончилось место, журнал закрыли. Мир живёт дальше, а `println` уронил бы его.
                let _ = writeln!(out, "{line}");
            }
        });
        Self {
            lines: Some(lines),
            writer: Some(writer),
        }
    }

    pub fn say(&self, lines: impl IntoIterator<Item = String>) {
        let Some(journal) = &self.lines else { return };
        for line in lines {
            let _ = journal.send(line);
        }
    }
}

impl Drop for Journal {
    /// Дописать всё, что сказано.
    fn drop(&mut self) {
        self.lines = None;
        let _ = self.writer.take().map(JoinHandle::join);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io,
        sync::{Arc, Mutex},
        time::{Duration, Instant},
    };

    /// Каждую строку диск пишет по четверти секунды, а одну и вовсе не берёт.
    struct Slow(Arc<Mutex<Vec<String>>>);

    impl Write for Slow {
        fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
            let text = String::from_utf8(bytes.to_vec()).unwrap();
            if text.contains("места нет") {
                return Err(io::ErrorKind::StorageFull.into());
            }
            if text != "\n" {
                thread::sleep(Duration::from_millis(250));
                self.0.lock().unwrap().push(text);
            }
            Ok(bytes.len())
        }

        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

    #[test]
    fn a_slow_journal_does_not_hold_the_world_and_loses_nothing() {
        let written = Arc::default();
        let journal = Journal::new(Slow(Arc::clone(&written)));
        let began = Instant::now();
        journal.say(["вошла Мура", "места нет", "вышла Мура"].map(String::from));
        assert!(began.elapsed() < Duration::from_millis(200));
        drop(journal);
        assert_eq!(*written.lock().unwrap(), ["вошла Мура", "вышла Мура"]);
    }
}
