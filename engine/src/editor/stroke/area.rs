//! Заливка и очистка рамки мастерской (MapEditor.area).
use super::{index, Brush, History, Tools};
use crate::{
    catalog::{Item, Place, Tile},
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
    worldgen::{Cell, PlantKind},
};
use alloc::{format, string::String};

const AREA_MAX: i32 = 12_000;
const FILL_ITEMS_MAX: usize = 200;
pub(super) const PLANT_TIER: i32 = 10;

/// `[x, y, ширина, высота]`. Входят обе крайние клетки. Когда рамка слишком
/// велика, отрезаем лишние ряды с дальнего от начала жеста края.
pub fn area_rect(a: Cell, b: Cell) -> [i32; 4] {
    let x = |v: i32| v.clamp(0, WIDTH as i32 - 1);
    let y = |v: i32| v.clamp(0, HEIGHT as i32 - 1);
    let (left, right) = (x(a.x.min(b.x)), x(a.x.max(b.x)));
    let (top, bottom) = (y(a.y.min(b.y)), y(a.y.max(b.y)));
    let w = (right - left + 1).min(AREA_MAX);
    let h = (bottom - top + 1).min(AREA_MAX / w);
    let x = if a.x > b.x { right - w + 1 } else { left };
    let y = if a.y > b.y { bottom - h + 1 } else { top };
    [x, y, w, h]
}

fn cells([x, y, w, h]: [i32; 4]) -> impl Iterator<Item = Cell> {
    (y..y + h).flat_map(move |y| (x..x + w).map(move |x| Cell { x, y }))
}

/// Почему у этой кисти кнопка «Залить» тусклая. Очищать можно любой кистью.
pub fn fill_denial(brush: Option<Brush>, touch: bool) -> Option<&'static str> {
    Some(match brush {
        None => "Кисть пуста: выбери в палитре, чем залить рамку.",
        Some(Brush::Start) => "Старт на карте один — его ставит кисть.",
        Some(Brush::Worker) => "Котика-работника сажает кисть — на рабочее место.",
        Some(Brush::Sketch(_)) if touch => "Набросок ставит кисть: тапни по карте.",
        Some(Brush::Sketch(_)) => "Набросок ставит кисть: кликни по карте.",
        _ => return None,
    })
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct AreaResult {
    /// При очистке каждый снятый слой считается отдельно.
    pub changed: usize,
    /// Последняя строка ленты, если она была.
    pub note: Option<String>,
    /// Были ли отказы. Часть рамки при этом могла измениться.
    pub denied: bool,
    // Например, сначала попался тайник, потом сняли старт и сменили строку.
    earlier: Option<&'static str>,
}

impl AreaResult {
    fn deny(why: impl Into<String>) -> Self {
        Self {
            denied: true,
            note: Some(why.into()),
            ..Self::default()
        }
    }

    fn filled(changed: usize, note: String) -> Self {
        Self {
            changed,
            note: Some(note),
            ..Self::default()
        }
    }

    /// Как MapEditor.last_deny, даже если за отказом пришла другая строка.
    pub fn last_deny(&self) -> &str {
        match self.earlier {
            Some(why) => why,
            None if self.denied => self.note.as_deref().unwrap_or_default(),
            None => "",
        }
    }
}

impl History {
    /// Одна рамка — один шаг истории. Пустая операция сохраняет повтор.
    pub fn area(
        &mut self,
        world: &mut GameWorld,
        tools: &Tools,
        a: Cell,
        b: Cell,
        clear: bool,
        touch: bool,
    ) -> AreaResult {
        self.lift = None;
        self.fragments.clear();
        if !world.is_workshop() {
            return AreaResult::default();
        }
        let brush = tools.brush();
        if !clear {
            if let Some(why) = fill_denial(brush, touch) {
                return AreaResult::deny(why);
            }
        }
        self.finish(world);
        let rect = area_rect(a, b);
        let result = match brush {
            _ if clear => self.clear_area(world, rect),
            Some(Brush::Tile(tile)) => {
                let changed = cells(rect)
                    .filter(|&c| self.active.paint(world, c, tile))
                    .count();
                AreaResult {
                    changed,
                    ..self.active.denied.map(AreaResult::deny).unwrap_or_default()
                }
            }
            Some(b) if b.sheath(&world.catalog) != 0 => {
                let code = b.sheath(&world.catalog);
                let changed = cells(rect)
                    .filter(|&c| self.active.sheath(world, c, code))
                    .count();
                AreaResult {
                    changed,
                    ..AreaResult::default()
                }
            }
            Some(Brush::Item(item) | Brush::SeedDna(item)) => {
                if let Some(kind) = PlantKind::from_seed(item) {
                    let signed = matches!(brush, Some(Brush::SeedDna(_)));
                    self.fill_plants(world, rect, item, kind, signed)
                } else if item == Item::GONDOLA
                    || matches!(world.catalog.item(item).place, Place::Machine(_))
                {
                    self.fill_items(world, rect, item)
                } else {
                    AreaResult::deny("Эту кисть ещё не перенесли.")
                }
            }
            _ => unreachable!("кисть проверена в fill_denial"),
        };
        if clear {
            self.erased += result.changed as u64;
        } else {
            self.painted += result.changed as u64;
        }
        if brush != Some(Brush::Item(Item::GONDOLA)) {
            self.lift = None;
        }
        self.finish(world);
        result
    }

    fn clear_area(&mut self, world: &mut GameWorld, rect: [i32; 4]) -> AreaResult {
        let start = world.start_cell();
        let mut changed = 0;
        let (mut last, mut note) = (None, None);
        for c in cells(rect) {
            for layer in 0..6 {
                // У ластика защита от повторного прохода по одной клетке.
                self.active.seen.remove(&index(c));
                if !self
                    .active
                    .erase(world, c, &mut self.garden, &mut self.fragments)
                {
                    if let Some(why) = self.active.denied.take() {
                        if last != Some(why) {
                            last = Some(why);
                            note = last;
                        }
                    }
                    break;
                }
                if layer == 0 && start == Some(c) {
                    note = Some("Старт убран: котик начнёт игру у лагеря.");
                }
                changed += 1;
            }
        }
        AreaResult {
            changed,
            note: note.map(String::from),
            denied: last.is_some(),
            earlier: last,
        }
    }

    /// Снизу вверх: нижний ряд может стать опорой для верхнего.
    fn fill_items(
        &mut self,
        world: &mut GameWorld,
        [x, y, w, h]: [i32; 4],
        item: Item,
    ) -> AreaResult {
        let mut n = 0;
        for y in (y..y + h).rev() {
            for x in x..x + w {
                let c = Cell { x, y };
                let tile = Tile(world.cells.tile(x, y));
                if world.building_at(c).is_some() || tile != Tile::AIR && !tile.is_liquid() {
                    continue;
                }
                // Ровно 200 свободных клеток — успех. Лимит виден лишь на следующей.
                if n == FILL_ITEMS_MAX {
                    return AreaResult::filled(
                        n,
                        format!("Встало {n} — больше за раз не ставится."),
                    );
                }
                if item == Item::GONDOLA {
                    // Подвес меняет канатку, но не добавляет постройку в счётчик.
                    let answer = self.hang(world, c);
                    self.lift.get_or_insert(answer);
                } else if let Place::Machine(kind) = world.catalog.item(item).place {
                    if self.place(world, c, kind, true) {
                        n += 1;
                    }
                }
            }
        }
        // Вместо ленты по клетке — один итог. Первый отказ важен, если не встало ничего.
        let name = world.catalog.item_name(item);
        if n > 0 {
            AreaResult::filled(n, format!("Залито: {name} × {n}."))
        } else if let Some(why) = self.active.denied {
            AreaResult::deny(why)
        } else {
            AreaResult::deny(format!(
                "В рамке нет места, где {} встанет.",
                name.to_lowercase()
            ))
        }
    }

    /// По одному растению на столбец. Сначала ищем почву под рощу, а потом
    /// сажаем как кистью. Если там постройка, выше в столбце уже не ищем.
    fn fill_plants(
        &mut self,
        world: &mut GameWorld,
        [x, y, w, h]: [i32; 4],
        item: Item,
        kind: PlantKind,
        signed: bool,
    ) -> AreaResult {
        let mut n = 0;
        for x in x..x + w {
            for y in (y..y + h).rev() {
                let c = Cell { x, y };
                if world.check_grove(kind, c, PLANT_TIER).is_err() {
                    continue;
                }
                if world.building_at(c).is_none() {
                    if let Ok(i) = world.paint_plant(c, kind, signed) {
                        self.active.step.planted.push(i);
                        n += 1;
                    }
                }
                break;
            }
        }
        if n == 0 {
            AreaResult::deny("Тут не посадить: семечку нужна трава или земля и место над ней, а растениям — три клетки друг от друга.")
        } else {
            let name = world.catalog.item_name(item);
            AreaResult::filled(n, format!("Посажено: {name} × {n}."))
        }
    }
}
