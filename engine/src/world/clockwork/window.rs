//! Окно пульта (scripts/ui/clockwork_panel.gd): что оно велит ленте и котику, что ему отвечают и какими
//! словами говорят о программе.

use super::{Console, Phase};
use crate::{
    catalog::{Catalog, Item},
    clockwork::{
        cards::{self, Card},
        Cmd, Tape, Why, LONG,
    },
    state::State,
    words::capital,
    world::GameWorld,
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Котику показывают не больше стольких вещей, считая «любое».
const CHOICES: usize = 16;

/// Команда окна (`net_cmd`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum ConsoleOp {
    /// Поставить команду перед этой клеткой ленты.
    Add(usize, Cmd),
    Erase(usize),
    Clear,
    /// Сколько раз повторяет «повтори» в этой клетке.
    Repeat(usize, u8),
    /// Поставить вместо ленты перфокарту: её клетки байтами.
    Load([u8; LONG]),
    Run,
    Stop,
    /// Котика — к пульту.
    Home,
    Slow(bool),
    /// Показать котику вещь из рюкзака: брать он будет только такие. [`Item::NONE`] — любые.
    Want(Item),
    /// Показать перфокарту всем, кто играет в этом мире.
    Share([u8; LONG]),
}

impl Console {
    /// Что с программой (`status_text`).
    pub fn status(&self) -> String {
        let count = self.tape.len();
        let number = self.now.map_or(1, |now| now + 1);
        match self.phase {
            Phase::Runs => format!("идёт: команда {number} из {count}"),
            Phase::Done => "готово: лента пройдена до конца".into(),
            Phase::Stuck(why) => {
                let cmd = self.now.and_then(|now| self.tape.get(now));
                let (word, cmd) = (why.refusal(), cmd.map_or("", Cmd::word));
                format!("{word}: {} (команда {number} — «{cmd}»)", why.words())
            }
            Phase::Idle if count == 0 => "лента пуста".into(),
            Phase::Idle => format!("команд на ленте — {count}"),
        }
    }

    /// Строка окна: что с программой, что делать дальше, что котик берёт и что у него в лапах. `caret` — клетка,
    /// перед которой встанет новая команда (`status_line`).
    pub fn story(&self, catalog: &Catalog, caret: usize) -> String {
        let name = |item| catalog.item_name(item).to_lowercase();
        let mut words = capital(&self.status());
        let rounds = caret.checked_sub(1).and_then(|last| self.tape.times(last));
        words += &match (self.phase, rounds) {
            (Phase::Stuck(why), _) if why.is_syntax() => format!(". {}", why.fix()),
            (Phase::Stuck(_), _) => ". Котик остановился: поправь ленту и нажми «пуск».".into(),
            (Phase::Done, _) => ". «Пуск» — ещё раз с того места, где котик стоит.".into(),
            (Phase::Runs, _) => ".".into(),
            _ if self.tape.is_empty() => {
                ". Нажимай команды — они встают в ленту по порядку.".into()
            }
            (_, Some(rounds)) => {
                format!(". Повторов — {rounds}: нажми на клетку «повтори» ещё раз — станет больше.")
            }
            _ => String::from(". «Пуск» — котик выполнит их по порядку."),
        };
        if self.want != Item::NONE {
            words += &format!(" Берёт только: {}.", name(self.want));
        }
        if !self.cargo.is_empty() {
            words += &format!(
                " В лапах: {} × {}.",
                name(self.cargo.item),
                self.cargo.count
            );
        }
        words
    }

    /// Плашка у пульта: что с ним и что даст клавиша E (`logic_hint`).
    pub fn plate(&self) -> (String, &'static str) {
        let (words, deed) = match self.phase {
            Phase::Runs => (self.status(), "лента"),
            // Какой блок не сходится, говорят облачко и окно.
            Phase::Stuck(why) if why.is_syntax() => ("не понимаю ленту".into(), "поправить"),
            Phase::Stuck(why) => (format!("не могу — {}", why.words()), "лента"),
            Phase::Done => ("готово".into(), "лента"),
            Phase::Idle if self.tape.is_empty() => ("лента пуста".into(), "собрать"),
            Phase::Idle => (self.status(), "лента и пуск"),
        };
        (format!("Пульт: {words}"), deed)
    }

    /// Что котик говорит, когда встал: «Не могу: стена» (`refusal_text`).
    pub fn cloud(&self) -> Option<String> {
        let why = self.why()?;
        Some(format!("{}: {}", capital(why.refusal()), why.words()))
    }
}

impl GameWorld {
    /// Выполнить команду окна. `None` — пульта в этой клетке уже нет, пустой ответ — вышло без слов.
    pub fn adjust_console(&mut self, cell: Cell, op: ConsoleOp) -> Option<String> {
        let i = self.building_at(cell)?;
        self.with_console(i, |world, console| world.follow_window(i, console, op))
    }

    /// Что можно показать котику этого пульта: «любое», показанное раньше, если его в рюкзаке уже нет, и каждый
    /// вид вещей оттуда (`choices`).
    pub fn console_choices(&self, console: &Console) -> Vec<Item> {
        let mut choices = Vec::from([Item::NONE]);
        let slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        let held = || {
            slots
                .clone()
                .map(|slot| slot.item)
                .filter(|&item| self.catalog.can_order(item))
        };
        if console.want != Item::NONE && !held().any(|item| item == console.want) {
            choices.push(console.want);
        }
        for item in held() {
            if choices.len() < CHOICES && !choices.contains(&item) {
                choices.push(item);
            }
        }
        choices
    }

    fn follow_window(&mut self, i: usize, console: &mut Console, op: ConsoleOp) -> String {
        let is_edited = match op {
            ConsoleOp::Add(at, cmd) => match console.tape.add(at, cmd) {
                Ok(()) => true,
                Err(words) => return words.into(),
            },
            ConsoleOp::Erase(at) => console.tape.erase(at),
            ConsoleOp::Repeat(at, times) => console.tape.repeat(at, times),
            ConsoleOp::Clear => {
                console.tape.clear();
                true
            }
            ConsoleOp::Load(card) => match Tape::from_bytes(&card) {
                Some(tape) => {
                    console.tape = tape;
                    true
                }
                None => false,
            },
            ConsoleOp::Stop => true,
            ConsoleOp::Want(item) => return self.show_thing(console, item),
            ConsoleOp::Run if console.tape.is_empty() => {
                return "Лента пуста: сначала собери команды.".into();
            }
            ConsoleOp::Run => {
                if !self.wind_up(i, console, Some(self.uid)) {
                    let words = |why| format!("Не понимаю: {}. {}", Why::words(why), why.fix());
                    return console.why().map_or_else(String::new, words);
                }
                false
            }
            ConsoleOp::Home => {
                self.send_home(i, console);
                false
            }
            ConsoleOp::Slow(on) => {
                console.slow = on;
                false
            }
            ConsoleOp::Share(card) => {
                self.share_card(&card);
                false
            }
        };
        if is_edited {
            console.halt();
        }
        String::new()
    }

    /// Показать котику вещь из рюкзака. Она остаётся у героя, котик её только запоминает (`_cmd_want`).
    fn show_thing(&self, console: &mut Console, item: Item) -> String {
        let is_here = self
            .bag
            .slots
            .iter()
            .any(|slot| !slot.is_empty() && slot.item == item);
        let words = match item {
            Item::NONE => "Котик берёт то, что лежит в сундуке первым.".into(),
            _ if !is_here => return "В этой ячейке рюкзака пусто.".into(),
            _ if !self.catalog.can_order(item) => return "Такую вещь котику не показать.".into(),
            _ => {
                let name = self.catalog.item_name(item).to_lowercase();
                format!("Котик берёт только: {name}.")
            }
        };
        if console.want != item {
            // Это правка программы.
            console.want = item;
            console.halt();
        }
        words
    }

    /// «В мир»: карту увидят все, кто здесь играет (`Game.share_card`).
    fn share_card(&mut self, card: &[u8; LONG]) {
        let nick = match self.sower.nick.as_str() {
            "" => "котик",
            nick => nick,
        };
        let card = Tape::from_bytes(card).and_then(|tape| Card::new(&tape, nick));
        if let Some(card) = card {
            cards::put(&mut self.cards, card, cards::SHARED);
        }
    }
}
