//! Дневник сессий для взрослого (docs/server.md, scripts/net/server_diary.gd). Котик вышел — в `diary/sessions.jsonl`
//! ложится строка о том, чем он был занят, где побывал и что сделал, а в журнал сервера — её суть. Записи со всех
//! серверов сводит tools/server/diary_report.py, и ему всё равно, на чём сервер написан.
//!
//! Слов из чата и номера профиля здесь нет: ник да метка, одна и та же у одного игрока (docs/privacy.md).

use crate::hall::Played;
use mur_glitch_core::{godot::Variant, world::Record};
use std::{
    fs::{self, OpenOptions},
    io::{self, Write},
    path::{Path, PathBuf},
};

const VERSION: i64 = 1;
/// Файл больше этого уходит в `.old`, и начинается новый.
const MOST: u64 = 2 * 1024 * 1024;
/// Кто заглянул на миг, тот ещё не играл, секунды.
const GLANCE: i64 = 30;

pub struct Diary {
    path: PathBuf,
    /// Как зовут мир.
    world: String,
}

impl Diary {
    pub fn new(folder: &Path, world: &str) -> Self {
        Self {
            path: folder.join("diary").join("sessions.jsonl"),
            world: world.into(),
        }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Записать сессию. В ответе — строка для журнала. `None` — игры ещё не было.
    pub fn write(&self, played: &Played) -> Option<String> {
        if played.seconds < GLANCE {
            return None;
        }
        let mut row = played.deeds.clone();
        row.set("v", VERSION);
        row.set("who", played.nick.as_str());
        row.set("key", &*Record::tag(played.uid));
        row.set("world", self.world.as_str());
        row.set("from", played.from);
        row.set("to", played.to);
        let (minutes, seconds) = (played.seconds / 60, played.seconds % 60);
        let mut line = format!(
            "ДНЕВНИК: {} — {minutes}:{seconds:02} · {}",
            played.nick, played.gist
        );
        if let Err(error) = self.append(&row) {
            line += &format!(". В файл не записалось: {error}");
        }
        Some(line)
    }

    fn append(&self, row: &Variant) -> io::Result<()> {
        if let Some(folder) = self.path.parent() {
            fs::create_dir_all(folder)?;
        }
        if fs::metadata(&self.path).is_ok_and(|file| file.len() > MOST) {
            fs::rename(&self.path, self.path.with_extension("jsonl.old"))?;
        }
        let file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.path);
        // Одним куском: сводку могут собрать в любой миг.
        file?.write_all(format!("{}\n", row.to_json()).as_bytes())
    }
}
