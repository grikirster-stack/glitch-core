//! Правая кнопка мыши, левый курок и палец на вещи, у которой есть дело для E: клавишу за игрока
//! нажимает сцена. Правила — `use_target`, `take_to_mend` и `use_begin` в scripts/entities/player.gd.
#[cfg(test)]
mod tests;

use super::{words, Scene};
use crate::TAP;
use mur_glitch_core::{
    body::center,
    catalog::Item,
    math::Vec2,
    world::{Command, Tap},
    worldgen::Cell,
};

/// Столько шагов после починки щелчок туда же — ещё о ней: щёлкают очередью, и лишний щелчок не
/// открывает сундук, который только что починили (`MEND_KEEP`).
const KEEP: u8 = 60;
/// «Туда же» — не дальше стольких точек от прошлого щелчка (`MEND_SPOT`).
const SPOT: f64 = 12.;

/// Вещь, на которую нажали, и сколько ещё шагов держать на ней E.
#[derive(Default)]
pub(super) struct Tapped {
    at: Vec2,
    left: u8,
    mended: Option<Mended>,
}

/// Постройка, которую чинят щелчками.
struct Mended {
    cell: Cell,
    /// Куда щёлкнули: по самой постройке, по облачку или по букве над ней.
    spot: Vec2,
    /// Сколько ещё шагов щелчок туда же — о починке.
    left: u8,
    /// Камень ещё в рюкзаке. По сети он ложится в лапу с ходом хозяина, а до тех пор E открыла бы
    /// сундук.
    waits: bool,
}

impl Tapped {
    fn waits(&self) -> bool {
        self.mended.as_ref().is_some_and(|mended| mended.waits)
    }

    /// Прошёл шаг. `holds` — кнопку или палец ещё не отпустили, `armed` — в лапе есть чем чинить.
    /// Ответ — на что нажата E.
    fn step(&mut self, holds: bool, armed: bool) -> Option<Vec2> {
        let waits = self.waits();
        if waits && armed {
            self.left = TAP;
        } else if holds && !waits {
            self.left = self.left.max(1);
        }
        let presses = self.left > 0;
        self.left = self.left.saturating_sub(1);
        self.mended = self.mended.take().and_then(|mended| {
            let left = if holds || presses {
                KEEP
            } else {
                mended.left.checked_sub(1)?
            };
            let waits = waits && !armed;
            Some(Mended {
                left,
                waits,
                ..mended
            })
        });
        presses.then_some(self.at)
    }
}

impl Scene {
    /// Нажали на терминал, ядро или помятую постройку: E у них держат, пока не отпустят палец или
    /// кнопку мыши.
    pub fn is_holding(&self) -> bool {
        let target = || self.world.target(self.world.aim_cell(self.tapped.at));
        let is_held = || target().is_some_and(|target| words::is_held(&self.world, target.deed));
        self.tapped.waits() || self.tapped.left > 0 && is_held()
    }

    /// Прошёл шаг: точка мира, на которую нажата E, если её нажали не клавишей.
    pub(super) fn step_tap(&mut self, holds: bool) -> Option<Vec2> {
        let armed = self.world.bag.selected_stack().item.mends();
        self.tapped.step(holds, armed)
    }

    /// Только что чинили щелчками: следующий тап по плашке — ещё о починке.
    pub(super) fn has_mended(&self) -> bool {
        self.tapped.mended.is_some()
    }

    /// Нажали на точку мира. `placing` — нажатие несёт смысл правой кнопки. Ответ — где теперь
    /// прицел пальца, а `None` — это дело лап.
    pub(super) fn use_at(&mut self, at: Vec2, placing: bool) -> Option<Vec2> {
        // Облачко того, с кем говорят, — тоже кнопка. А с блоком в лапе строят и сквозь него.
        let lays = placing && self.world.can_apply();
        if let Some(talker) = self.talker_under(at).filter(|_| !lays) {
            return Some(self.press_use(talker));
        }
        let tap = match self.mends_again(at) {
            Some(cell) => {
                let stands = self.world.building_at(self.world.aim_cell(at)).is_some();
                let middle = center((cell.x, cell.y));
                let tap = self.world.tap(if stands { at } else { middle }, placing);
                // Уже цела или камни кончились, а щёлкают всё туда же.
                let Some(tap @ (Tap::Mend(_) | Tap::Far)) = tap else {
                    return Some(middle);
                };
                tap
            }
            None => self.world.tap(at, placing)?,
        };
        Some(match tap {
            Tap::Use => self.press_use(at),
            Tap::Mend(cell) => self.mend(cell, at),
            Tap::Arm(cell) => self.take_stone(cell, at),
            Tap::Far => {
                self.say("Подойди ближе");
                at
            }
            Tap::FarDoor => {
                self.say(words::FAR_DOOR);
                at
            }
        })
    }

    /// Нажать E на том, что стоит в этой точке мира.
    pub(super) fn press_use(&mut self, at: Vec2) -> Vec2 {
        self.tapped = Tapped {
            at,
            left: TAP,
            mended: None,
        };
        at
    }

    /// Чинить постройку в этой клетке. Щёлкнули в `spot`, а E нажмут на ней самой.
    pub(super) fn mend(&mut self, cell: Cell, spot: Vec2) -> Vec2 {
        let waits = !self.world.bag.selected_stack().item.mends();
        let at = center((cell.x, cell.y));
        self.tapped = Tapped {
            at,
            left: if waits { 0 } else { TAP },
            mended: Some(Mended {
                cell,
                spot,
                left: KEEP,
                waits,
            }),
        };
        at
    }

    /// Щёлкнули по облачку, а в лапе не камень: котик берёт его сам.
    fn take_stone(&mut self, cell: Cell, spot: Vec2) -> Vec2 {
        let bag = &self.world.bag;
        let stones = [Item::STONE, Item::SCRAP];
        let Some(item) = stones.into_iter().find(|&item| bag.count_of(item) > 0) else {
            self.say("Чинят камнем или хламом, а в рюкзаке их нет. Накопай камня!");
            return spot;
        };
        self.ask(Command::Grab(item));
        self.mend(cell, spot)
    }

    /// Постройка, которую только что чинили, если снова щёлкнули по ней или туда же.
    fn mends_again(&self, at: Vec2) -> Option<Cell> {
        let &Mended { cell, spot, .. } = self.tapped.mended.as_ref()?;
        let stands = self.indoors.is_none() && self.world.building_at(cell).is_some();
        let same = self.world.aim_cell(at) == cell || at.distance_to(spot) < SPOT;
        (stands && same).then_some(cell)
    }
}
