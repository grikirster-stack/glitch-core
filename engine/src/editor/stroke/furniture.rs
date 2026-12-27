//! Кисть с постройкой и поворот по нажатию (`MapEditor.place_item`, `turn`).
use super::{Draft, History, Step};
use crate::{
    catalog::Machine,
    godot::Variant,
    terrain::{HEIGHT, WIDTH},
    world::{Denial, GameWorld},
    worldgen::Cell,
};

pub(super) struct Furniture {
    pub cell: Cell,
    pub kind: Machine,
    pub placement: u64,
    pub camp: bool,
    /// Пока постройка на карте, вещи и настройки живут в ней самой.
    pub saved: Option<Variant>,
}

pub(super) struct Turn {
    cell: Cell,
    kind: Machine,
    placement: u64,
    from: u8,
    to: u8,
}

impl History {
    /// Щелчок по поворотной вещи забирает нажатие целиком. В историю
    /// попадает один поворот, а счётчик мазков не меняется.
    pub fn turn(&mut self, world: &mut GameWorld, cell: Cell) -> bool {
        self.turn_note = None;
        let Some(i) = world.building_at(cell) else {
            return false;
        };
        if !world.is_workshop() || !world.buildings[i].turns() {
            return false;
        }
        self.finish(world);
        let kind = world.buildings[i].kind;
        let from = world.beams.placed()[i].dir;
        if let Err(why) = world.turn(i) {
            self.turn_note = Some(denial(kind, why));
        }
        let to = world.beams.placed()[i].dir;
        if to != from {
            self.push(Step {
                turn: Some(Turn {
                    cell,
                    kind,
                    placement: world.buildings[i].placement,
                    from,
                    to,
                }),
                ..Step::default()
            });
        }
        true
    }

    pub fn take_turn_note(&mut self) -> Option<&'static str> {
        self.turn_note.take()
    }
}

impl Draft {
    pub(super) fn place(
        &mut self,
        world: &mut GameWorld,
        cell: Cell,
        kind: Machine,
        fresh: bool,
    ) -> bool {
        if cell.x as usize >= WIDTH || cell.y as usize >= HEIGHT {
            return false;
        }
        if let Some(i) = world.building_at(cell) {
            // Вдоль ряда пропускаем все занятые клетки молча, даже зеркала.
            if fresh {
                let b = &world.buildings[i];
                if b.turns() {
                    let current = b.kind;
                    if let Err(why) = world.turn(i) {
                        self.deny(denial(current, why));
                    }
                } else {
                    self.deny("Занято");
                }
            }
            return false;
        }
        match world.paint_machine(cell, kind) {
            Ok(placement) => {
                self.step.added.push(Furniture {
                    cell,
                    kind,
                    placement,
                    camp: false,
                    saved: None,
                });
                if fresh && kind == Machine::LightBud {
                    self.deny(
                        "Посажено! Направь на росток луч: какого цвета луч — такого будет цветок.",
                    );
                }
                true
            }
            Err(why) => {
                if fresh {
                    self.deny(denial(kind, why));
                }
                false
            }
        }
    }
}

impl Step {
    /// Проверяем весь ряд до первого изменения: после прогулки на месте
    /// сундука может стоять чужая постройка. Её нельзя ни снимать, ни замещать.
    pub(super) fn fits(&self, world: &GameWorld, undo: bool) -> bool {
        if let Some(turn) = &self.turn {
            return world.building_at(turn.cell).is_some_and(|i| {
                let b = &world.buildings[i];
                b.kind == turn.kind
                    && b.placement == turn.placement
                    && world.can_turn_back(i, if undo { turn.from } else { turn.to })
            });
        }
        let (gone, born) = if undo {
            (&self.added, &self.removed)
        } else {
            (&self.removed, &self.added)
        };
        gone.iter().all(|b| {
            world.building_at(b.cell).is_some_and(|i| {
                world.buildings[i].kind == b.kind
                    && world.buildings[i].placement == b.placement
                    && world.check_eraser(i).is_ok()
            })
        }) && born
            .iter()
            .all(|b| world.building_at(b.cell).is_none() || gone.iter().any(|g| g.cell == b.cell))
    }

    pub(super) fn apply_turn(&self, world: &mut GameWorld, undo: bool) {
        if let Some(turn) = &self.turn {
            if let Some(i) = world.building_at(turn.cell) {
                if world.buildings[i].kind == turn.kind
                    && world.buildings[i].placement == turn.placement
                {
                    world.turn_back(i, if undo { turn.from } else { turn.to });
                }
            }
        }
    }
}

fn denial(kind: Machine, why: Denial) -> &'static str {
    match why {
        Denial::Busy => "Занято",
        Denial::Wet => "В воде и в лаве постройка не стоит: нужна сухая клетка.",
        Denial::Soil => "Росток света сажают на траву или землю",
        Denial::Cramped => match kind {
            Machine::Goal => "Воротам нужно место: клетка и ещё две над ней — пустые",
            Machine::Hoop => {
                "Кольцу нужно место: клетка и три над ней — пустые, и сбоку наверху свободно"
            }
            Machine::LightBud => "Над ростком света нужна пустая клетка: цветок вырастет выше",
            _ => "Тут тесно: нужна клетка и пустое место над ней",
        },
        Denial::Permanent => "Это часть базы — её не поворачивают.",
        Denial::Unready => "Эту кисть ещё не перенесли.",
        _ => "Сюда нельзя поставить.",
    }
}
