//! Кисть с постройкой и поворот по нажатию (`MapEditor.place_item`, `turn`).
use super::{cell, index, Draft, History, Layer, Step};
use crate::{
    catalog::{Machine, Tile},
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
    /// Поворот у ящика червя заменяет весь набор грузов одним образцом.
    asks: Option<u8>,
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
        let asks = world.request_at(i).map(|b| b.asks);
        if let Err(why) = world.turn(i) {
            self.turn_note = Some(turn_denial(kind, why));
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
                    asks,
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
        if kind == Machine::Pylon && !fresh {
            return false;
        }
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
                        self.deny(turn_denial(current, why));
                    }
                } else {
                    self.deny("Занято");
                }
            }
            return false;
        }
        if kind == Machine::Pylon {
            self.step.watch(world, cell);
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
                let words = match kind {
                    Machine::LightBud => {
                        "Посажено! Направь на росток луч: какого цвета луч — такого будет цветок."
                    }
                    Machine::Dynamite | Machine::AtomBomb => {
                        "Заряд стоит. Нажми на него — загорится фитиль. Взрыв можно отменить."
                    }
                    _ => return true,
                };
                if fresh {
                    self.deny(words);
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
        if self.cable.as_ref().is_some_and(|edit| !edit.fits(world)) {
            return false;
        }
        if let Some(blast) = &self.blast {
            return blast.fits(world);
        }
        if let Some(turn) = &self.turn {
            return world.building_at(turn.cell).is_some_and(|i| {
                let b = &world.buildings[i];
                b.kind == turn.kind
                    && b.placement == turn.placement
                    // Выбранный на прогулке другой набор не стираем.
                    && turn.asks.is_none_or(|asks| {
                        let expected = if undo {1u8 << turn.to} else {asks};
                        world.request_at(i).is_some_and(|b| b.asks == expected)
                    })
                    && world.can_turn_back(i, if undo { turn.from } else { turn.to })
            });
        }
        let (gone, born) = if undo {
            (&self.added, &self.removed)
        } else {
            (&self.removed, &self.added)
        };
        // На прогулке можно занять освободившуюся клетку и простой
        // плиткой. Не заделываем постройку в камень в обоих направлениях.
        let solid = |tile: Tile| tile != Tile::AIR && !tile.is_liquid();
        let leaving = |at| gone.iter().any(|g| g.cell == at);
        for change in &self.tiles {
            let (to, from) = if undo {
                (change.before, change.after)
            } else {
                (change.after, change.before)
            };
            if to.tile != from.tile && solid(to.tile) {
                let at = cell(change.index);
                if world.building_at(at).is_some() && !leaving(at) {
                    return false;
                }
            }
        }
        gone.iter().all(|b| {
            world.building_at(b.cell).is_some_and(|i| {
                world.buildings[i].kind == b.kind
                    && world.buildings[i].placement == b.placement
                    && world.check_eraser(i).is_ok()
            })
        }) && born.iter().all(|b| {
            let target = self
                .tiles
                .iter()
                .find(|t| t.index == index(b.cell))
                .map_or_else(
                    || Layer::at(world, b.cell),
                    |t| if undo { t.before } else { t.after },
                );
            !solid(target.tile) && (world.building_at(b.cell).is_none() || leaving(b.cell))
        })
    }

    pub(super) fn apply_turn(&self, world: &mut GameWorld, undo: bool) {
        if let Some(turn) = &self.turn {
            if let Some(i) = world.building_at(turn.cell) {
                if world.buildings[i].kind == turn.kind
                    && world.buildings[i].placement == turn.placement
                {
                    world.turn_back(i, if undo { turn.from } else { turn.to });
                    if let Some(asks) = turn.asks {
                        // Никаких копий сундука: пределы и привезённые вещи остаются на месте.
                        let restored = if undo { asks } else { 1u8 << turn.to };
                        world.buildings[i].record.set("asks", restored);
                    }
                }
            }
        }
    }
}

fn turn_denial(kind: Machine, why: Denial) -> &'static str {
    if matches!((kind, why), (Machine::Hoop, Denial::Cramped)) {
        return "Кольцу некуда повернуться: с той стороны наверху занято";
    }
    denial(kind, why)
}

fn denial(kind: Machine, why: Denial) -> &'static str {
    match why {
        Denial::Busy => "Занято",
        Denial::RentalLimit(cap) => crate::world::rental_limit_words(cap),
        Denial::Wet => "В воде и в лаве постройка не стоит: нужна сухая клетка.",
        Denial::Soil => "Росток света сажают на траву или землю",
        Denial::Cramped => match kind {
            Machine::Goal => "Воротам нужно место: клетка и ещё две над ней — пустые",
            Machine::Statue => "Памятнику нужно место: клетка и ещё три над ней — пустые",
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
