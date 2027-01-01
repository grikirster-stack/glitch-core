//! Писарь кладёт мир и кошелёк на диск в своём потоке, а игра тем временем идёт. Мир надо упаковать, дописать до самого
//! диска, прочесть и сверить: на телефоне кадр ждал этого каждый рассвет, после каждого дела главы и каждой рыбки.
//!
//! Порядок прежний: сперва кошелёк, потом мир, и всё под теми же замками. Но решать писарь ничего не берётся. Файл
//! изменило другое окно или кончилось место — он возвращается ни с чем, и игра пишет сама, со всеми своими правилами.

use super::{create_copy, flights, history, purse::Bill, set_fields, MapFile};
use mur_glitch_core::{
    godot::Variant,
    world::{save, GameWorld, ScreenNotes},
};
use std::{
    io,
    path::PathBuf,
    thread::{Builder, JoinHandle},
};

/// Копия мира из снимка разбирается не в главном потоке, а у прочих потоков стек в несколько раз меньше.
const STACK: usize = 8 * 1024 * 1024;

/// Что записать.
pub(crate) struct Writ {
    /// Папка миров этой версии и файл открытого мира.
    pub own: PathBuf,
    pub path: PathBuf,
    /// Кошелёк, если он изменился.
    pub bill: Option<Bill>,
    pub job: Job,
}

pub(crate) enum Job {
    /// Один кошелёк. Файл мира, с которым он связан, другое окно в это время не подменит.
    Purse(Option<MapFile>),
    /// Мир, а день — его рассвет: такая копия ляжет и в историю.
    World(Draft, Shelf, Option<i64>),
    /// Поля профиля: раздел, ключ и значение.
    Fields(Vec<Field>),
}

pub(crate) type Field = (&'static str, &'static str, Variant);

/// Мир в тот миг, когда его решили записать.
pub(crate) enum Draft {
    Tree(Variant),
    /// Снимок: копию для файла писарь соберёт сам.
    Shot(Vec<u8>, ScreenNotes),
}

/// Куда ляжет мир.
pub(crate) enum Shelf {
    /// В свой файл, если он такой, каким его оставили.
    Same(MapFile),
    /// В новый. Имя тем временем заняли — возьмём следующее.
    New,
    /// В путевой журнал главы, которого ещё нет.
    Journal,
}

/// Что теперь на диске.
#[derive(Default)]
pub(crate) struct Answer {
    pub bill: Option<Bill>,
    pub file: Option<MapFile>,
    /// Сделано ли всё.
    pub is_done: bool,
}

/// Мир из снимка, каким его кладут в файл: друзья ушли со всем, что держали, вещи из окон лежат в рюкзаке, а погибшие
/// проснулись.
pub(crate) fn copy(shot: &[u8]) -> Option<GameWorld> {
    let mut copy = GameWorld::from_snapshot(shot)?;
    // Стопка под курсором у друга в файл не попала бы.
    copy.close_to_friends();
    copy.close_bag();
    copy.wake_home();
    Some(copy)
}

impl Draft {
    fn pack(self) -> Option<Vec<u8>> {
        let tree = match self {
            Self::Tree(tree) => tree,
            Self::Shot(shot, notes) => {
                let mut tree = copy(&shot)?.save();
                notes.save(&mut tree);
                tree
            }
        };
        Some(save::encode(&tree))
    }
}

impl Writ {
    fn run(self) -> Answer {
        let mut answer = Answer::default();
        answer.is_done = self.write(&mut answer).is_ok();
        answer
    }

    fn write(self, answer: &mut Answer) -> io::Result<()> {
        let Self {
            own,
            path,
            bill,
            job,
        } = self;
        let changed = || io::Error::other("Мир изменился в другом окне");
        let pay = || -> io::Result<()> {
            if let Some(bill) = bill {
                bill.pay(&own)?;
                answer.bill = Some(bill);
            }
            Ok(())
        };
        match job {
            Job::Fields(fields) => set_fields(&own, fields),
            Job::Purse(file) => {
                let _guard = match &file {
                    Some(file) => Some(file.update(&own, &path)?.ok_or_else(changed)?),
                    None => None,
                };
                pay()
            }
            Job::World(draft, shelf, day) => {
                let bytes = draft.pack().ok_or_else(changed)?;
                let update = match &shelf {
                    Shelf::New => None,
                    Shelf::Same(file) => Some(file.update(&own, &path)?.ok_or_else(changed)?),
                    Shelf::Journal => Some(flights::first(&own, &path)?.ok_or_else(changed)?),
                };
                pay()?;
                let file = match update {
                    Some(update) => update.replace(bytes)?,
                    None => create_copy(&path, bytes)?,
                };
                if let Some(day) = day {
                    // Не вышло — одной копией меньше, мир уже записан.
                    let _ = history::dawn(&own, file.path(), day, file.bytes());
                }
                answer.file = Some(file);
                Ok(())
            }
        }
    }
}

/// Берёт по одному поручению.
pub(crate) struct Clerk {
    /// Пишет ли он в своём потоке. Проверки игры смотрят в файл сразу же, и там он всё делает на месте.
    pub(crate) is_apart: bool,
    work: Option<JoinHandle<Answer>>,
    answer: Option<Answer>,
    /// Медленный диск для проверок: поручение лежит, пока его не отпустят или не станут ждать.
    #[cfg(test)]
    pub(crate) is_slow: bool,
    #[cfg(test)]
    held: Option<Writ>,
}

impl Default for Clerk {
    fn default() -> Self {
        Self {
            is_apart: !cfg!(test),
            work: None,
            answer: None,
            #[cfg(test)]
            is_slow: false,
            #[cfg(test)]
            held: None,
        }
    }
}

impl Clerk {
    pub(crate) fn is_busy(&self) -> bool {
        #[cfg(test)]
        if self.held.is_some() {
            return true;
        }
        self.work.is_some() || self.answer.is_some()
    }

    /// Диск наконец ответил.
    #[cfg(test)]
    pub(crate) fn release(&mut self) {
        if let Some(writ) = self.held.take() {
            self.answer = Some(writ.run());
        }
    }

    pub(crate) fn take(&mut self, writ: Writ) {
        debug_assert!(!self.is_busy(), "поручение за раз одно");
        #[cfg(test)]
        if self.is_slow {
            self.held = Some(writ);
            return;
        }
        if !self.is_apart {
            self.answer = Some(writ.run());
            return;
        }
        let work = Builder::new().stack_size(STACK);
        match work.spawn(|| writ.run()) {
            Ok(work) => self.work = Some(work),
            // Потока не дали — игра запишет сама.
            Err(_) => self.answer = Some(Answer::default()),
        }
    }

    /// Ответ, если он готов.
    pub(crate) fn answer(&mut self) -> Option<Answer> {
        #[cfg(test)]
        if self.held.is_some() {
            return None;
        }
        let is_writing = self.work.as_ref().is_some_and(|work| !work.is_finished());
        if is_writing {
            return None;
        }
        self.wait()
    }

    /// Дождаться ответа. `None` — поручения и не было.
    pub(crate) fn wait(&mut self) -> Option<Answer> {
        #[cfg(test)]
        self.release();
        let work = self.work.take();
        // Сорвался на полуслове — значит, не сделал.
        let answer = work.map(|work| work.join().unwrap_or_default());
        answer.or_else(|| self.answer.take())
    }
}

impl Drop for Clerk {
    /// Игру закрывают: начатое он допишет.
    fn drop(&mut self) {
        self.wait();
    }
}
