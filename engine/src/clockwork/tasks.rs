//! Задачки заводного котика (scripts/core/clockwork_tasks.gd): тринадцать целей для того, кто пишет ленты.
//! Решаются сами: котик прошёл ленту до конца, и за этот пуск случилось то, о чём задачка. «Перфокарту»
//! решает запись ленты на карту, «Гол программой» — гол мячиком, который он пнул. Решённое одно на все
//! миры, его хранит профиль.

use crate::state::State;
use alloc::{format, string::String, vec::Vec};

pub const ALL_SOLVED: &str = "Все задачки решены: котик слушается тебя с полуслова!";

/// Задачка. Порядок — ещё и номера битов в [`Solved`]: новые дописывать в конец.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Task {
    First,
    ThereAndBack,
    Stairs,
    Courier,
    Beam,
    Card,
    Repeat,
    While,
    Fork,
    Paint,
    Fence,
    Tunnel,
    Goal,
}

impl Task {
    pub const ALL: [Self; 13] = [
        Self::First,
        Self::ThereAndBack,
        Self::Stairs,
        Self::Courier,
        Self::Beam,
        Self::Card,
        Self::Repeat,
        Self::While,
        Self::Fork,
        Self::Paint,
        Self::Fence,
        Self::Tunnel,
        Self::Goal,
    ];

    /// Под каким именем решённая лежит в профиле.
    pub fn key(self) -> &'static str {
        match self {
            Self::First => "first",
            Self::ThereAndBack => "there_back",
            Self::Stairs => "stairs",
            Self::Courier => "courier",
            Self::Beam => "beam",
            Self::Card => "card",
            Self::Repeat => "repeat",
            Self::While => "while",
            Self::Fork => "if_else",
            Self::Paint => "paint",
            Self::Fence => "fence",
            Self::Tunnel => "tunnel",
            Self::Goal => "goal",
        }
    }

    /// Сколько нужно команд, шагов, ступенек, кругов, клеток или блоков.
    fn need(self) -> u32 {
        match self {
            Self::First | Self::Repeat | Self::While | Self::Fence | Self::Tunnel => 3,
            Self::ThereAndBack => 4,
            Self::Stairs => 2,
            Self::Paint => 5,
            _ => 1,
        }
    }

    pub fn title(self) -> &'static str {
        match self {
            Self::First => "Первая программа",
            Self::ThereAndBack => "Туда и обратно",
            Self::Stairs => "Лестница",
            Self::Courier => "Курьер",
            Self::Beam => "По сигналу",
            Self::Card => "Перфокарта",
            Self::Repeat => "Три круга",
            Self::While => "До упора",
            Self::Fork => "Развилка",
            Self::Paint => "Маляр",
            Self::Fence => "Забор",
            Self::Tunnel => "Тоннель",
            Self::Goal => "Гол программой",
        }
    }

    /// Что попробовать.
    pub fn hint(self) -> String {
        let n = self.need();
        match self {
            Self::First => {
                format!("Собери ленту из {n} команд — и пусть котик пройдёт её до конца.")
            }
            Self::ThereAndBack => {
                format!("{n} шага за один пуск — и котик снова там, где стоял. Поможет «кругом».")
            }
            Self::Stairs => {
                format!("Подними котика на {n} ступеньки за один пуск: команда «вверх».")
            }
            Self::Courier => {
                "«Возьми» из сундука, донеси и «положи» в другой сундук или в машину.".into()
            }
            Self::Beam => "Пусти котика лучом: поставь перед пультом огонёк и кнопку.".into(),
            Self::Card => "Запиши ленту на карту: кнопка «карты» в окне пульта.".into(),
            Self::Repeat => {
                format!("Блок «повтори»: пусть котик пройдёт его {n} раза за один пуск.")
            }
            Self::While => format!("Блок «пока»: {n} круга подряд, пока впереди свободно."),
            Self::Fork => "За один пуск пусть сработают и «если», и «иначе».".into(),
            Self::Paint => format!("Покрась {n} клеток пола за один пуск."),
            Self::Fence => format!("Поставь {n} блока за один пуск. Блоки — в сундуке у пульта."),
            Self::Tunnel => format!("Выкопай {n} блока за один пуск."),
            Self::Goal => "Пусть котик забьёт гол: «пни» мячик в ворота.".into(),
        }
    }
}

/// Счёт одного пуска: что котик успел от «пуска» до «готово» (`run_stats`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Run {
    /// Пустил луч, а не лапа.
    pub beam: bool,
    /// Откуда котик пошёл: клетка от пульта.
    pub from: (i32, i32),
    /// Шаги вместе со ступеньками, из них вверх.
    pub moves: u32,
    pub ups: u32,
    /// Сколько вещей положил и по скольким клеткам покрасил, поставил и выкопал.
    pub carried: u32,
    pub paints: u32,
    pub places: u32,
    pub digs: u32,
    /// Круги «повтори» и «пока» и сколько раз сработали «если» и «иначе».
    pub rounds: u32,
    pub whiles: u32,
    pub yes: u32,
    pub no: u32,
}

/// Какие задачки решены, бит на каждую.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Solved(pub u16);

impl Solved {
    /// Только эта задачка.
    pub fn just(task: Task) -> Self {
        Self(1 << task as u8)
    }

    pub fn add(&mut self, other: Self) {
        self.0 |= other.0;
    }

    pub fn has(self, task: Task) -> bool {
        self.0 >> task as u8 & 1 == 1
    }

    pub fn insert(&mut self, task: Task) {
        self.add(Self::just(task));
    }

    pub fn count(self) -> usize {
        Task::ALL.into_iter().filter(|&task| self.has(task)).count()
    }

    pub fn is_full(self) -> bool {
        self.count() == Task::ALL.len()
    }

    /// Что решает пройденная до конца лента: `cmds` — выполнено команд, `back` — котик вернулся туда,
    /// откуда пошёл (`solved_by`).
    pub fn by(run: &Run, cmds: u32, back: bool) -> Self {
        let mut solved = Self::default();
        // Пустой блок кругов не даёт: считаются круги, в которых котик что-то делал.
        let busy = |rounds: u32, task: Task| rounds.min(cmds) >= task.need();
        for task in Task::ALL {
            let need = task.need();
            let done = match task {
                Task::First => cmds >= need,
                Task::ThereAndBack => run.moves >= need && back,
                Task::Stairs => run.ups >= need,
                Task::Courier => run.carried >= need,
                Task::Beam => run.beam && cmds >= need,
                Task::Repeat => busy(run.rounds, task),
                Task::While => busy(run.whiles, task),
                Task::Fork => run.yes.min(run.no) >= need,
                Task::Paint => run.paints >= need,
                Task::Fence => run.places >= need,
                Task::Tunnel => run.digs >= need,
                Task::Card | Task::Goal => false,
            };
            if done {
                solved.insert(task);
            }
        }
        solved
    }

    /// Запомнить решённое и сказать о новом (`note_keys`).
    pub fn note(&mut self, solved: Self) -> Vec<String> {
        let mut lines = Vec::new();
        for task in Task::ALL {
            if !solved.has(task) || self.has(task) {
                continue;
            }
            self.insert(task);
            let (title, count, all) = (task.title(), self.count(), Task::ALL.len());
            lines.push(format!(
                "Задачка котика решена: «{title}». Решено {count} из {all}."
            ));
            if count == 1 {
                lines.push("Остальные задачки — в журнале: «Находки», карточка пульта.".into());
            }
            if self.is_full() {
                lines.push(ALL_SOLVED.into());
            }
        }
        lines
    }
}
