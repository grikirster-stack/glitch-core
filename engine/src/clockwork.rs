//! Лента заводного котика (scripts/machines/clockwork_console.gd): команды, блоки на ней, правка из окна
//! пульта и слова о них. Как он ходит и носит грузы — в [`crate::world::Console`], перфокарты —
//! в [`cards`], задачки — в [`tasks`].

pub mod art;
pub mod cards;
pub mod tasks;

use crate::{
    catalog::balance::{CLOCKWORK_CARRY, CLOCKWORK_DROP, CLOCKWORK_KICK_CELLS, CLOCKWORK_TAPE},
    state::State,
};
use alloc::{format, string::String, vec::Vec};

/// Клеток на ленте.
pub const LONG: usize = CLOCKWORK_TAPE as usize;
/// От скольких до скольких раз повторяет «повтори». Новый — столько, сколько меньше всего.
pub const FEWEST: u8 = 2;
pub const MOST: u8 = 9;
/// Блок в блоке — можно, глубже — нет.
pub const NEST: usize = 2;

/// Команда ленты.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Cmd {
    Step,
    Turn,
    Wait,
    Up,
    Down,
    Take,
    Put,
    /// Блок, который идёт столько раз.
    Repeat(u8),
    /// Идёт, пока впереди свободно.
    While,
    /// Идёт, когда впереди стена.
    If,
    /// А эти команды «если» — когда свободно.
    Else,
    End,
    Paint,
    Place,
    Dig,
    Kick,
    Delve,
}

use Cmd::{
    Delve, Dig, Down, Else, End, If, Kick, Paint, Place, Put, Repeat, Step, Take, Turn, Up, Wait,
    While,
};

impl Cmd {
    /// Команды палитры по порядку: пять — как ходить и ждать, остальные — что делать.
    pub const DEEDS: [Self; 12] = [
        Step, Turn, Up, Down, Wait, Take, Put, Paint, Place, Dig, Delve, Kick,
    ];
    /// Блоки палитры. «Конец» отдельно не ставят, он приходит вместе с заголовком.
    pub const BLOCKS: [Self; 4] = [Repeat(FEWEST), While, If, Else];
    /// По порядку номеров игры, с единицы.
    const ALL: [Self; 17] = [
        Step,
        Turn,
        Wait,
        Up,
        Down,
        Take,
        Put,
        Repeat(FEWEST),
        While,
        If,
        Else,
        End,
        Paint,
        Place,
        Dig,
        Kick,
        Delve,
    ];

    /// Команда по номеру игры, с единицы. «Повтори» — столько раз, сколько меньше всего.
    pub fn numbered(number: i64) -> Option<Self> {
        let place = usize::try_from(number.checked_sub(1)?).ok()?;
        Self::ALL.get(place).copied()
    }

    fn number(self) -> u8 {
        let kind = core::mem::discriminant(&self);
        let place = Self::ALL
            .iter()
            .position(|cmd| core::mem::discriminant(cmd) == kind);
        place.map_or(0, |place| place as u8 + 1)
    }

    /// Байт клетки в файле и в коде карты (`byte_of`, `rep`). Первые пятнадцать команд — номером в младших
    /// битах, у «повтори» в старших — сколько раз. Остальные две — своим номером в старших.
    pub fn byte(self) -> u8 {
        match (self, self.number()) {
            (Repeat(times), number) => number | times.clamp(FEWEST, MOST) << 4,
            (_, number @ ..=15) => number,
            (_, number) => (number - 15) << 4,
        }
    }

    /// Команда по байту клетки (`cell_byte`). Пустая клетка и чужой байт — `None`.
    pub fn read(byte: i64) -> Option<Self> {
        let high = byte >> 4 & 15;
        let number = match byte & 15 {
            0 if byte == 0 => return None,
            0 => 15 + high,
            low => low,
        };
        Some(match Self::numbered(number)? {
            Repeat(_) => Repeat((high as u8).clamp(FEWEST, MOST)),
            cmd => cmd,
        })
    }

    /// Клетка блока: заголовок, «иначе» или «конец». Такта она не занимает.
    pub fn is_block(self) -> bool {
        self.opens() || matches!(self, Else | End)
    }

    /// Заголовок блока.
    pub fn opens(self) -> bool {
        matches!(self, Repeat(_) | While | If)
    }

    /// Команда словом, как её пишут на кнопке.
    pub fn word(self) -> &'static str {
        match self {
            Step => "шаг",
            Turn => "кругом",
            Wait => "жди",
            Up => "вверх",
            Down => "вниз",
            Take => "возьми",
            Put => "положи",
            Repeat(_) => "повтори",
            While => "пока",
            If => "если",
            Else => "иначе",
            End => "конец",
            Paint => "покрась",
            Place => "поставь",
            Dig => "копай",
            Kick => "пни",
            Delve => "рой",
        }
    }

    /// Все слова, из которых складывают ленту: «шаг, кругом, …, повтори N, …» (`words_text`).
    pub fn known() -> String {
        let word = |cmd: Self| match cmd {
            Repeat(_) => format!("{} N", cmd.word()),
            _ => cmd.word().into(),
        };
        let words: Vec<String> = Self::ALL.into_iter().map(word).collect();
        words.join(", ")
    }

    /// Клетка ленты словом: у «повтори» и число (`cell_text`).
    pub fn text(self) -> String {
        match self {
            Repeat(times) => format!("{} {times}", self.word()),
            _ => self.word().into(),
        }
    }

    /// Что она делает (`cmd_help`).
    pub fn help(self) -> String {
        let words = match self {
            Step => "Шаг — на клетку вперёд. Стена или обрыв — котик встанет.",
            Turn => "Кругом — котик поворачивается в другую сторону.",
            Wait => "Жди — котик пропускает такт.",
            Up => "Вверх — на ступеньку высотой в один блок.",
            Down => {
                return format!("Вниз — с уступа на пол ниже, не глубже {CLOCKWORK_DROP} клеток.");
            }
            Take => {
                return format!("Возьми — до {CLOCKWORK_CARRY} вещей из сундука перед котиком.");
            }
            Put => "Положи — груз в сундук или постройку перед котиком.",
            Repeat(_) => "Повтори — команды до «конец» идут несколько раз.",
            While => "Пока — команды до «конец» идут, пока впереди свободно.",
            If => "Если — команды до «иначе» идут, когда впереди стена.",
            Else => "Иначе — что делать, когда впереди свободно.",
            End => "Конец закрывает блок «повтори», «пока» или «если».",
            Paint => "Покрась — котик красит пол под собой. «На место» сотрёт.",
            Place => "Поставь — блок из сундука у пульта встаёт перед котиком.",
            Dig => "Копай — блок перед котиком уходит в сундук у пульта.",
            Kick => {
                return format!(
                    "Пни — мячик перед котиком катится и ложится в {CLOCKWORK_KICK_CELLS} клетках."
                );
            }
            Delve => "Рой — блок под котиком уходит в сундук, котик — вниз.",
        };
        words.into()
    }
}

/// Почему котик встал.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Why {
    Wall,
    Cliff,
    Leash,
    NoStep,
    High,
    Ceiling,
    NoDrop,
    Deep,
    NoBox,
    Empty,
    Bare,
    Nowhere,
    NoSuch,
    /// Дальше четыре причины, по которым он ленты не понял: блоки не сходятся.
    Open,
    StrayEnd,
    StrayElse,
    Nested,
    NoBlock,
    Busy,
    Nothing,
    Hard,
    Full,
    NoBall,
    /// Копилка соседа по ярмарке: её замок горит или заперт. Ярмарки в ядре ещё нет.
    Red,
    Shut,
}

impl Why {
    const ALL: [Self; 25] = [
        Self::Wall,
        Self::Cliff,
        Self::Leash,
        Self::NoStep,
        Self::High,
        Self::Ceiling,
        Self::NoDrop,
        Self::Deep,
        Self::NoBox,
        Self::Empty,
        Self::Bare,
        Self::Nowhere,
        Self::NoSuch,
        Self::Open,
        Self::StrayEnd,
        Self::StrayElse,
        Self::Nested,
        Self::NoBlock,
        Self::Busy,
        Self::Nothing,
        Self::Hard,
        Self::Full,
        Self::NoBall,
        Self::Red,
        Self::Shut,
    ];

    /// Причина по номеру из файла. Ноль — её нет, номера за последним в игре значат последнюю.
    pub fn read(number: i64) -> Option<Self> {
        let place = number.clamp(0, Self::ALL.len() as i64);
        Self::ALL.get(usize::try_from(place - 1).ok()?).copied()
    }

    pub fn number(self) -> u8 {
        self as u8 + 1
    }

    /// Котик ленты не понял, а не «не смог» выполнить команду.
    pub fn is_syntax(self) -> bool {
        matches!(
            self,
            Self::Open | Self::StrayEnd | Self::StrayElse | Self::Nested
        )
    }

    pub fn words(self) -> &'static str {
        match self {
            Self::Wall => "стена",
            Self::Cliff => "обрыв",
            Self::Leash => "далеко от пульта",
            Self::NoStep => "нет ступеньки",
            Self::High => "высоко",
            Self::Ceiling => "потолок",
            Self::NoDrop => "нет спуска",
            Self::Deep => "глубоко",
            Self::NoBox => "нет сундука",
            Self::Empty => "сундук пуст",
            Self::Bare => "лапы пусты",
            Self::Nowhere => "некуда положить",
            Self::NoSuch => "нет такой вещи",
            Self::Open => "нет «конец»",
            Self::StrayEnd => "лишний «конец»",
            Self::StrayElse => "нет «если»",
            Self::Nested => "много блоков",
            Self::NoBlock => "нет блоков",
            Self::Busy => "клетка занята",
            Self::Nothing => "впереди пусто",
            Self::Hard => "блок не копается",
            Self::Full => "сундук полон",
            Self::NoBall => "нет мячика",
            Self::Red => "замок горит",
            Self::Shut => "копилка заперта",
        }
    }

    /// Как починить ленту, которую котик не понял.
    pub fn fix(self) -> &'static str {
        match self {
            Self::Open => "У блока нет «конец»: поставь его после команд блока.",
            Self::StrayEnd => "Этот «конец» ничего не закрывает: убери его.",
            Self::StrayElse => "«Иначе» ставят внутри «если» — и только один раз.",
            Self::Nested => "Блок в блоке — можно, третий внутрь — нельзя.",
            _ => "Поправь ленту.",
        }
    }

    /// «не могу» или «не понимаю».
    pub fn refusal(self) -> &'static str {
        if self.is_syntax() {
            "не понимаю"
        } else {
            "не могу"
        }
    }
}

/// Блоки ленты (`parse`). Номера — клетки.
#[derive(Clone, Debug, Default)]
pub struct Blocks {
    /// Первая ошибка и её клетка. Нет её — блоки сходятся.
    pub flaw: Option<(Why, usize)>,
    /// Заголовок блока, в котором стоит клетка. Сам заголовок, «иначе» и «конец» — в своём.
    pub head: [Option<usize>; LONG],
    /// Заголовок блока, в который вложен блок с заголовком в этой клетке.
    pub parent: [Option<usize>; LONG],
    /// «Конец» и «иначе» блока с заголовком в этой клетке.
    pub close: [Option<usize>; LONG],
    pub middle: [Option<usize>; LONG],
    /// Сколько блоков обнимают клетку.
    pub depth: [usize; LONG],
}

/// Чем не годится лента словами.
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Flaw {
    /// Такого слова котик не знает.
    Unknown(String),
    /// Столько команд на ленту не поместится.
    Long(usize),
    /// Блоки не сходятся, и в какой клетке.
    Blocks(Why, usize),
}

/// Команды по порядку, не больше [`LONG`].
#[derive(Clone, Debug, Default, Eq, PartialEq, State)]
pub struct Tape(Vec<Cmd>);

/// Готовые ленты (`STARTERS`): их ставит призрак схемы. Номер ленты записан в схеме, поэтому новые дописывают
/// в конец. Первой стоит команда, на которой котик может встать: по следующему лучу он попробует снова, а не
/// уйдёт с места.
const STARTERS: [&[Cmd]; 4] = [
    // Подвоз: сундук перед котиком, приёмник с другой стороны пульта.
    &[Take, Turn, Step, Put, Turn, Step],
    // Сторож: четыре шага туда и обратно.
    &[Repeat(9), Repeat(4), Step, End, Turn, End],
    // Лазутчик снимает из копилки соседа по рыбке раз в четыре секунды: столько замок погашен.
    &[While, Step, End, Repeat(5), Take, Repeat(7), Wait, End, End],
    // Шахтёр: на клетку вниз, кругом и целый ряд. Дальше его пустит мигалка.
    &[Delve, Turn, Repeat(9), If, Dig, End, Step, End],
];

const FULL: &str = "Лента полна: на ней 16 команд.";
const NO_ROOM: &str = "Блоку нужны две клетки: ему и его «конец». На ленте места нет.";
const END_ALONE: &str = "«Конец» встаёт сам — вместе со своим блоком.";

impl Tape {
    /// Лента из этих команд. Лишние не помещаются.
    pub fn new(cmds: impl IntoIterator<Item = Cmd>) -> Self {
        Self(cmds.into_iter().take(LONG).collect())
    }

    /// Лента из слов. `None` — котик такой не поймёт или слов нет вовсе.
    pub fn from_words(text: &str) -> Option<Self> {
        Self::read_words(text).ok().filter(|tape| !tape.is_empty())
    }

    /// Лента из слов, как её пишут в файле мира: «повтори 3 шаг конец». Между словами — пробелы или запятые, число
    /// «повтори» можно писать и слитно. Пустая — тоже лента (`words_to_tape`).
    pub fn read_words(text: &str) -> Result<Self, Flaw> {
        let mut cmds: Vec<Cmd> = Vec::new();
        // «Повтори» пришло без числа: оно может идти следом.
        let mut is_bare = false;
        let times = |digits: &str| digits.parse().ok().filter(|n| (FEWEST..=MOST).contains(n));
        let text = text.to_lowercase();
        for word in text.split([' ', ',']).filter(|word| !word.is_empty()) {
            let name = word.trim_end_matches(|letter: char| letter.is_ascii_digit());
            let digits = &word[name.len()..];
            let is_count = name.is_empty() && is_bare;
            if is_count {
                cmds.pop();
            }
            let cmd = Cmd::ALL.into_iter().find(|cmd| cmd.word() == name);
            let cmd = match cmd {
                Some(Repeat(_)) if !digits.is_empty() => times(digits).map(Repeat),
                None if is_count => times(digits).map(Repeat),
                cmd => cmd.filter(|_| digits.is_empty()),
            };
            cmds.push(cmd.ok_or_else(|| Flaw::Unknown(word.into()))?);
            is_bare = name == Repeat(FEWEST).word() && digits.is_empty();
        }
        if cmds.len() > LONG {
            return Err(Flaw::Long(cmds.len()));
        }
        let tape = Self(cmds);
        match tape.blocks().flaw {
            Some((why, cell)) => Err(Flaw::Blocks(why, cell)),
            None => Ok(tape),
        }
    }

    /// Готовая лента под этим номером.
    pub fn starter(number: i64) -> Option<Self> {
        let cmds = STARTERS.get(usize::try_from(number).ok()?)?;
        Some(Self::new(cmds.iter().copied()))
    }

    /// Под каким номером эта лента среди готовых.
    pub fn starter_number(&self) -> Option<usize> {
        STARTERS.iter().position(|cmds| *cmds == self.0)
    }

    /// Лента перфокарты из её байтов, после команд — нули. `None` — котик такой не поймёт.
    pub fn from_bytes(bytes: &[u8; LONG]) -> Option<Self> {
        let cells = bytes.iter().take_while(|&&byte| byte != 0);
        let cmds: Option<Vec<Cmd>> = cells.map(|&byte| Cmd::read(byte.into())).collect();
        let tape = cmds.map(Self).filter(|tape| !tape.is_empty())?;
        tape.blocks().flaw.is_none().then_some(tape)
    }

    pub fn bytes(&self) -> [u8; LONG] {
        let mut bytes = [0; LONG];
        for (byte, cmd) in bytes.iter_mut().zip(&self.0) {
            *byte = cmd.byte();
        }
        bytes
    }

    /// Байты команд, как их хранит постройка в файле мира.
    pub fn numbers(&self) -> impl Iterator<Item = i64> + '_ {
        self.0.iter().map(|cmd| cmd.byte().into())
    }

    pub fn cmds(&self) -> &[Cmd] {
        &self.0
    }

    pub fn len(&self) -> usize {
        self.0.len()
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    pub fn get(&self, i: usize) -> Option<Cmd> {
        self.0.get(i).copied()
    }

    /// Сколько раз повторяет «повтори» в этой клетке.
    pub fn times(&self, i: usize) -> Option<u8> {
        match self.get(i)? {
            Repeat(times) => Some(times),
            _ => None,
        }
    }

    /// Лента словами: «шаг, повтори 3, …» (`tape_text`).
    pub fn text(&self) -> String {
        let words: Vec<String> = self.0.iter().map(|cmd| cmd.text()).collect();
        words.join(", ")
    }

    pub fn has(&self, cmd: Cmd) -> bool {
        self.0.contains(&cmd)
    }

    pub fn blocks(&self) -> Blocks {
        let mut blocks = Blocks::default();
        let mut open: Vec<usize> = Vec::new();
        for (i, &cmd) in self.0.iter().enumerate() {
            let top = open.last().copied();
            blocks.head[i] = top;
            match cmd {
                Repeat(_) | While | If => {
                    if open.len() >= NEST {
                        blocks.flaw.get_or_insert((Why::Nested, i));
                    }
                    (blocks.parent[i], blocks.head[i]) = (top, Some(i));
                    open.push(i);
                }
                Else => match top {
                    Some(head) if self.0[head] == If && blocks.middle[head].is_none() => {
                        blocks.middle[head] = Some(i);
                    }
                    _ => _ = blocks.flaw.get_or_insert((Why::StrayElse, i)),
                },
                End => {
                    blocks.depth[i] = open.len();
                    match open.pop() {
                        Some(head) => blocks.close[head] = Some(i),
                        None => _ = blocks.flaw.get_or_insert((Why::StrayEnd, i)),
                    }
                    continue;
                }
                _ => {}
            }
            blocks.depth[i] = open.len();
        }
        if let Some(&last) = open.last() {
            blocks.flaw.get_or_insert((Why::Open, last));
        }
        blocks
    }

    /// Заголовки «повтори», которые обнимают клетку, внешний — первым (`rep_heads`).
    pub fn loops(&self, i: usize) -> Vec<usize> {
        let blocks = self.blocks();
        let mut heads = Vec::new();
        let mut head = blocks.head.get(i).copied().flatten();
        while let Some(at) = head.filter(|_| i < self.len() && heads.len() < NEST) {
            if self.times(at).is_some() {
                heads.insert(0, at);
            }
            head = blocks.parent[at];
        }
        heads
    }

    // ------------------------------------------------------------------ ПРАВКА

    /// Заголовки блоков, внутрь которых встанет команда перед этой клеткой, внешний — первым (`blocks_at`).
    fn around(&self, at: usize) -> Vec<usize> {
        let blocks = self.blocks();
        let heads = (0..at.min(self.len())).filter(|&head| self.0[head].opens());
        let holds = |&head: &usize| blocks.close[head].is_none_or(|end| end >= at);
        heads.filter(holds).collect()
    }

    /// Можно ли поставить команду перед этой клеткой, а нет — что скажет окно (`can_add`).
    pub fn admits(&self, at: usize, cmd: Cmd) -> Result<(), &'static str> {
        let around = self.around(at.min(self.len()));
        match cmd {
            End => return Err(END_ALONE),
            cmd if cmd.opens() => {
                if around.len() >= NEST {
                    return Err(Why::Nested.fix());
                }
                return if self.len() + 2 > LONG {
                    Err(NO_ROOM)
                } else {
                    Ok(())
                };
            }
            Else => {
                let blocks = self.blocks();
                let fits = |&head: &usize| self.0[head] == If && blocks.middle[head].is_none();
                if !around.last().is_some_and(fits) {
                    return Err(Why::StrayElse.fix());
                }
            }
            _ => {}
        }
        if self.len() >= LONG {
            Err(FULL)
        } else {
            Ok(())
        }
    }

    /// Поставить команду перед этой клеткой. Заголовок встаёт вместе со своим «конец» (`add_cmd`).
    pub fn add(&mut self, at: usize, cmd: Cmd) -> Result<(), &'static str> {
        self.admits(at, cmd)?;
        let at = at.min(self.len());
        self.0.insert(at, cmd);
        if cmd.opens() {
            self.0.insert(at + 1, End);
        }
        Ok(())
    }

    /// Какие клетки уйдут вместе с этой: заголовок, «иначе» и «конец» уносят друг друга, команды блока
    /// остаются (`erase_list`).
    pub fn bound(&self, at: usize) -> Vec<usize> {
        let Some(cmd) = self.get(at) else {
            return Vec::new();
        };
        let blocks = self.blocks();
        let whole = cmd.opens() || cmd == End;
        let Some(head) = blocks.head[at].filter(|_| whole) else {
            return Vec::from([at]);
        };
        let parts = [Some(head), blocks.middle[head], blocks.close[head]];
        parts.into_iter().flatten().collect()
    }

    /// Убрать клетку. `false` — такой нет.
    pub fn erase(&mut self, at: usize) -> bool {
        let gone = self.bound(at);
        let mut place = 0..;
        self.0
            .retain(|_| !gone.contains(&place.next().unwrap_or(0)));
        !gone.is_empty()
    }

    /// Сколько раз повторять «повтори» в этой клетке. `false` — ничего не поменялось.
    pub fn repeat(&mut self, at: usize, times: u8) -> bool {
        match self.0.get_mut(at) {
            Some(Repeat(old)) if *old != times && (FEWEST..=MOST).contains(&times) => {
                *old = times;
                true
            }
            _ => false,
        }
    }

    pub fn clear(&mut self) {
        self.0.clear();
    }
}
