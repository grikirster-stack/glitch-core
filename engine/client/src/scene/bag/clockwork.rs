//! Окно пульта заводного котика: лента с курсором, палитра команд, пуск и стоп, образец груза и перфокарты
//! (scripts/ui/clockwork_panel.gd). Ленту и котика меняет мир, окно только просит.
mod cards;
mod draw;
mod layout;
#[cfg(test)]
mod tests;

use super::{pause::Wish, press, steer::nearest, Area, Scene};
use layout::{Key, Layout};
use mur_glitch_core::{
    body::center,
    catalog::Item,
    clockwork::{tasks::Solved, Cmd, FEWEST, LONG, MOST},
    world::{Command, Console, ConsoleOp, STEP},
    worldgen::Cell,
};

/// Котик дальше стольких точек от пульта — окно закрывается само.
const REACH: f64 = 90.;
/// Сколько секунд держится ответ.
const TOLD: f64 = 6.;
/// Столько секунд после своей правки лента по сети ещё старая: курсор под неё не подгоняем, а можно ли поставить
/// команду, решает мир.
const FRESH: f64 = 1.;

/// Что открыто поверх окна.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
enum Over {
    #[default]
    Nothing,
    /// Вещи, которые можно показать котику.
    Things,
    /// Перфокарты: свои или этого мира, и какая выбрана.
    Cards { world: bool, chosen: Option<usize> },
}

pub(in crate::scene) struct ClockworkPanel {
    cell: Cell,
    /// Новая команда встанет перед этой клеткой ленты.
    caret: usize,
    over: Over,
    note: String,
    /// Сколько секунд ответу ещё висеть и сколько прошло с последней правки.
    left: f64,
    edited: f64,
    /// Повторы, которые выбрали последними: клетка, число и сколько секунд назад. Следующее нажатие считает от
    /// них, а не от ленты, которая ещё старая.
    rounds: (usize, u8, f64),
}

impl ClockworkPanel {
    fn say(&mut self, words: impl Into<String>) {
        let words = words.into();
        if !words.is_empty() {
            (self.note, self.left) = (words, TOLD);
        }
    }

    /// Ленту правят отсюда: курсор встаёт сразу, не дожидаясь мира.
    fn edit(&mut self, caret: usize) {
        (self.caret, self.edited) = (caret, 0.);
    }
}

impl Scene {
    pub(in crate::scene) fn open_clockwork(&mut self, cell: Cell) {
        let Some(caret) = self.console(cell).map(|console| console.tape.len()) else {
            return;
        };
        self.end_touch();
        if self.editor.is_some() {
            self.chirp_at(-12., 1.2);
        }
        self.clockwork = Some(ClockworkPanel {
            cell,
            caret,
            over: Over::Nothing,
            note: String::new(),
            left: 0.,
            edited: f64::INFINITY,
            rounds: (LONG, FEWEST, f64::INFINITY),
        });
    }

    fn console(&self, cell: Cell) -> Option<&Console> {
        self.world.console(self.world.building_at(cell)?)
    }

    pub(in crate::scene) fn step_clockwork(&mut self) {
        let Some(cell) = self.clockwork.as_ref().map(|panel| panel.cell) else {
            return;
        };
        let away = center((cell.x, cell.y)).distance_to(self.world.hero.position);
        let count = self.console(cell).map(|console| console.tape.len());
        let is_near = self.editor.is_some() || away <= REACH;
        let (Some(count), Some(panel)) = (count.filter(|_| is_near), &mut self.clockwork) else {
            self.clockwork = None;
            return;
        };
        panel.edited += STEP;
        panel.rounds.2 += STEP;
        if panel.edited > FRESH {
            panel.caret = panel.caret.min(count);
        }
        if panel.left > 0. {
            panel.left -= STEP;
            if panel.left <= 0. {
                panel.note.clear();
            }
        }
    }

    /// Закрыть то, что поверх окна. `false` — там ничего нет.
    pub(super) fn fold_clockwork(&mut self) -> bool {
        let panel = self.clockwork.as_mut();
        panel.is_some_and(|panel| std::mem::take(&mut panel.over) != Over::Nothing)
    }

    /// Что сейчас нажимают и рамка списка, если он открыт.
    fn clockwork_keys(&self) -> Option<(Vec<(Key, Area)>, Option<Area>)> {
        let panel = self.clockwork.as_ref()?;
        let layout = Layout::new(self.shape);
        let sheet = match panel.over {
            Over::Nothing => return Some((layout.keys, None)),
            Over::Things => {
                let console = self.console(panel.cell)?;
                layout.things(&self.world.console_choices(console))
            }
            Over::Cards { world, .. } => layout.deck(self.deck(world).len()),
        };
        Some((sheet.keys, Some(sheet.frame)))
    }

    /// Правая кнопка ставит курсор перед клеткой ленты: рамкой в её левую половину не попасть.
    pub(super) fn clockwork_under(&self) -> Option<press::Button> {
        press::button_at(self.pointer, self.clockwork_keys()?.0)
    }

    pub(super) fn press_clockwork(&mut self, second: bool) -> Option<Wish> {
        let Some((keys, sheet)) = self.clockwork_keys() else {
            self.clockwork = None;
            return None;
        };
        let mut keys = keys.into_iter();
        let pressed = keys.find(|(_, area)| area.holds(self.pointer));
        match pressed {
            Some((Key::Slot(i), area)) => {
                let is_before = second || !self.window.steered && self.pointer.0 < area.middle().0;
                self.press_slot(i, is_before);
            }
            _ if second => {}
            Some((key, _)) => return self.press_console(key),
            // Мимо списка — он закрылся, а окно осталось.
            None if sheet.is_some_and(|frame| !frame.holds(self.pointer)) => {
                self.fold_clockwork();
            }
            None => {}
        }
        None
    }

    /// Клетка ленты: курсор — перед ней или после. Он уже стоит за «повтори» — кругов становится больше.
    fn press_slot(&mut self, i: usize, is_before: bool) {
        let Some(cell) = self.clockwork.as_ref().map(|panel| panel.cell) else {
            return;
        };
        let Some(console) = self.console(cell) else {
            return;
        };
        let (cmd, rounds, count) = (
            console.tape.get(i),
            console.tape.times(i),
            console.tape.len(),
        );
        let Some(panel) = &mut self.clockwork else {
            return;
        };
        if let (Some(rounds), false, true) = (rounds, is_before, panel.caret == i + 1) {
            let (last, chosen, ago) = panel.rounds;
            let now = if last == i && ago < FRESH {
                chosen
            } else {
                rounds
            };
            let next = if now >= MOST { FEWEST } else { now + 1 };
            panel.rounds = (i, next, 0.);
            panel.say(format!(
                "Повторов — {next}. Нажми на клетку ещё раз — станет больше."
            ));
            self.wind(ConsoleOp::Repeat(i, next));
            return self.chirp_at(-14., 0.9 + 0.06 * f64::from(next));
        }
        panel.caret = (i + usize::from(!is_before)).min(count);
        panel.edited = f64::INFINITY;
        panel.say(cmd.map(Cmd::help).unwrap_or_default());
    }

    fn press_console(&mut self, key: Key) -> Option<Wish> {
        let panel = self.clockwork.as_mut()?;
        let (cell, caret, edited) = (panel.cell, panel.caret, panel.edited);
        let console = self.console(cell)?;
        let (volume, pitch) = match key {
            Key::Close => {
                self.clockwork = None;
                return None;
            }
            Key::Things | Key::Cards => {
                let next = match key {
                    Key::Things => Over::Things,
                    _ => Over::Cards {
                        world: false,
                        chosen: None,
                    },
                };
                self.clockwork.as_mut()?.over = next;
                self.window.steered = false;
                (-14., if key == Key::Things { 1.1 } else { 1.15 })
            }
            Key::Thing(item) => {
                // Показанной раньше вещи в рюкзаке может уже не быть: о ней котик и так помнит.
                let is_here = item == Item::NONE || self.world.bag.count_of(item) > 0;
                self.fold_clockwork();
                if is_here {
                    self.wind(ConsoleOp::Want(item));
                }
                (-12., 1.25)
            }
            Key::Cmd(cmd) => {
                let is_known = self.party.is_none() || edited > FRESH;
                let refusal = console.tape.admits(caret, cmd).err().filter(|_| is_known);
                let panel = self.clockwork.as_mut()?;
                if let Some(words) = refusal {
                    panel.say(words);
                    return None;
                }
                panel.say(cmd.help());
                panel.edit((caret + 1).min(LONG));
                self.wind(ConsoleOp::Add(caret, cmd));
                (-14., 1.2)
            }
            Key::Erase => {
                if console.tape.is_empty() && edited > FRESH {
                    return None;
                }
                let at = caret.saturating_sub(1);
                // Заголовок блока и его «конец» уходят вместе: курсор — туда, где была клетка.
                let bound = console.tape.bound(at);
                let before = bound.into_iter().filter(|&gone| gone < at).count();
                self.clockwork.as_mut()?.edit(at - before);
                self.wind(ConsoleOp::Erase(at));
                (-14., 0.9)
            }
            Key::Clear => {
                self.clockwork.as_mut()?.edit(0);
                self.wind(ConsoleOp::Clear);
                (-12., 0.7)
            }
            Key::Run => {
                self.wind(ConsoleOp::Run);
                (-10., 1.35)
            }
            Key::Stop => {
                self.wind(ConsoleOp::Stop);
                (-12., 0.85)
            }
            Key::Home => {
                self.wind(ConsoleOp::Home);
                (-12., 1.)
            }
            Key::Slow => {
                let slow = !console.slow;
                self.wind(ConsoleOp::Slow(slow));
                (-14., 1.1)
            }
            _ => {
                let wish = self.press_deck(key);
                self.chirp_at(-14., 1.15);
                return wish;
            }
        };
        self.chirp_at(volume, pitch);
        None
    }

    /// Попросить мир о деле для этого пульта.
    fn wind(&mut self, op: ConsoleOp) {
        if let Some(cell) = self.clockwork.as_ref().map(|panel| panel.cell) {
            self.ask(Command::Console { cell, op });
        }
    }

    /// Мир ответил. Пусто — вышло без слов, и после «пуска» окно закрывается: котика видно в мире.
    pub(in crate::scene) fn tell_clockwork(&mut self, cell: Cell, op: ConsoleOp, said: String) {
        self.touched = true;
        self.cues.append(&mut self.world.ear.cues);
        let Some(panel) = self.clockwork.as_mut().filter(|panel| panel.cell == cell) else {
            return;
        };
        match op {
            ConsoleOp::Run if said.is_empty() => {
                self.clockwork = None;
                return;
            }
            // Мир команду не поставил — курсор возвращается.
            ConsoleOp::Add(at, _) if !said.is_empty() => panel.caret = at,
            _ => {}
        }
        panel.say(said);
    }

    pub(super) fn steer_clockwork(&mut self, way: (i32, i32)) {
        let Some((keys, _)) = self.clockwork_keys() else {
            return;
        };
        let now = keys.iter().find(|(_, area)| area.holds(self.pointer));
        let target = match now.filter(|_| self.window.steered) {
            Some(&(_, from)) => nearest(from, way, keys.iter().copied()).map(|(_, area)| area),
            // Первой рамка встаёт на палитру, а в списке — на вещь или карту.
            None => {
                let is_first =
                    |key: &Key| matches!(key, Key::Cmd(Cmd::Step) | Key::Thing(_) | Key::Card(0));
                let first = keys.iter().find(|(key, _)| is_first(key));
                first.or(keys.first()).map(|&(_, area)| area)
            }
        };
        if let Some(area) = target {
            self.pointer = area.middle();
            self.window.steered = true;
        }
    }

    /// Стоит ли рамка на клетке ленты: X у геймпада ставит курсор перед ней.
    pub(super) fn is_on_tape(&self) -> bool {
        let keys = self.clockwork_keys().filter(|_| self.window.steered);
        let is_slot =
            |&(key, area): &(Key, Area)| matches!(key, Key::Slot(_)) && area.holds(self.pointer);
        keys.is_some_and(|(keys, _)| keys.iter().any(is_slot))
    }

    /// Котик решил задачки: новые запомнить и рассказать о них.
    pub(in crate::scene) fn hear_clockwork(&mut self, solved: Solved) {
        for line in self.solved.note(solved) {
            self.announce(line);
        }
    }
}
