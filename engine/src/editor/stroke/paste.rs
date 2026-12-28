//! Вставка по нижнему центру, одним шагом истории (MapEditor.place_sketch).
use super::{index, Furniture, History, Layer};
use crate::{
    catalog::{Machine, Tile},
    editor::sketches::MAX_CELLS,
    godot::Variant,
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
    worldgen::{Cell, PlantKind},
};
use alloc::{collections::BTreeSet, vec::Vec};

const BROKEN: &str = "Не удалось прочитать набросок.";
const UNREADY: &str =
    "В наброске есть постройка, которую пока нельзя перенести. Карта не изменилась.";

/// Не сдвигать начало при обрезке. Иначе при движении за край
/// курсор перестанет указывать на середину нижнего ряда.
pub fn sketch_rect(sketch: &Variant, foot: Cell) -> Option<[i32; 4]> {
    let w = i32::try_from(sketch.int("w", 0)).ok()?;
    let h = i32::try_from(sketch.int("h", 0)).ok()?;
    if w <= 0 || h <= 0 || w.checked_mul(h)? > MAX_CELLS as i32 {
        return None;
    }
    let x = foot.x.checked_sub(w / 2)?;
    let y = foot.y.checked_sub(h - 1)?;
    x.checked_add(w)?;
    y.checked_add(h)?;
    Some([x, y, w, h])
}

fn inside(c: Cell) -> bool {
    (0..WIDTH as i32).contains(&c.x) && (0..HEIGHT as i32).contains(&c.y)
}

fn cells_to_world(data: &mut Variant, origin: Cell) {
    if let Some(Variant::Vector2i([x, y])) = data.get_mut("hold_from") {
        if *x >= 0 {
            *x = x.saturating_add(origin.x);
            *y = y.saturating_add(origin.y);
        }
    }
    if let Some(Variant::Array(src)) = data.get_mut("src") {
        if let [x, y, _, ..] = src.as_mut_slice() {
            *x = x
                .as_int()
                .unwrap_or(0)
                .saturating_add(i64::from(origin.x))
                .into();
            *y = y
                .as_int()
                .unwrap_or(0)
                .saturating_add(i64::from(origin.y))
                .into();
        }
    }
}

impl History {
    /// Замечания последней попытки. Защита тайника и пропуск дерева могут
    /// встретиться в одной вставке и не мешают перенести остальные клетки.
    pub fn sketch_notes(&self) -> &[&'static str] {
        &self.sketch_notes
    }

    pub fn place_sketch(
        &mut self,
        world: &mut GameWorld,
        sketch: &Variant,
        foot: Cell,
    ) -> Result<usize, &'static str> {
        self.fragments.clear();
        self.sketch_notes.clear();
        if !world.is_workshop() {
            return Ok(0);
        }
        let [left, top, w, h] = sketch_rect(sketch, foot).ok_or(BROKEN)?;
        if left + w <= 0 || top + h <= 0 || left >= WIDTH as i32 || top >= HEIGHT as i32 {
            return Ok(0);
        }
        let origin = Cell { x: left, y: top };
        let within = |c: Cell| (left..left + w).contains(&c.x) && (top..top + h).contains(&c.y);
        let layer = |key| {
            sketch
                .get(key)
                .and_then(Variant::as_bytes)
                .filter(|data| data.len() == (w * h) as usize)
                .ok_or(BROKEN)
        };
        let (tiles, fluid, sheath) = (layer("tiles")?, layer("fluid")?, layer("sheath")?);
        if tiles.iter().any(|&v| v as usize >= Tile::COUNT) {
            return Err(BROKEN);
        }

        // Все отказы — до первого изменения. В частности, груз работника
        // в пути не входит в снимок рабочего места.
        let mut kept = BTreeSet::new();
        let mut remove = Vec::new();
        let camp = world.camp_chest();
        for (i, b) in world.buildings.iter().enumerate() {
            if !within(b.cell) {
                continue;
            }
            if b.kind == Machine::KeeperPost
                || b.permanent && Some(b.cell) != camp && b.kind != Machine::CatBed
            {
                kept.insert(b.cell);
            } else {
                world.check_eraser(i)?;
                remove.push(b.cell);
            }
        }
        let mut add = Vec::new();
        for data in sketch.list("machines") {
            let Some(&Variant::Vector2i([x, y])) = data.get("cell") else {
                return Err(BROKEN);
            };
            if !(0..w).contains(&x) || !(0..h).contains(&y) {
                return Err(BROKEN);
            }
            let cell = Cell {
                x: left + x,
                y: top + y,
            };
            if !inside(cell) || kept.contains(&cell) {
                continue;
            }
            let kind = Machine::from_key(data.text("kind", "")).ok_or(UNREADY)?;
            // Питомца нельзя снять при отмене. Старые альбомы Godot
            // могут содержать и самого червя вместе с его грузом.
            if kind == Machine::WormBurrow
                && data.get("worm").and_then(Variant::as_dictionary).is_some()
            {
                return Err("В наброске есть нора с червём. Скопируй нору без жильца.");
            }
            if !GameWorld::sketch_machine(kind) {
                return Err(UNREADY);
            }
            let tile = Tile(tiles[(y * w + x) as usize]);
            if tile != Tile::AIR && !tile.is_liquid() {
                return Err(BROKEN);
            }
            add.push((data, kind, cell));
        }

        self.finish(world);
        let draft = &mut self.active;
        let mut n = 0;
        for &(_, kind, cell) in &add {
            if kind == Machine::Pylon {
                draft.step.watch(world, cell);
            }
        }
        for c in remove {
            if let Some(i) = world.building_at(c) {
                n += usize::from(draft.remove_furniture(world, i, &mut self.fragments));
            }
        }
        for i in 0..world.plants.len() {
            let p = &world.plants[i];
            if p.alive
                && !p.anchor
                && !p.kind.is_fixed()
                && within(Cell {
                    x: p.ground.x,
                    y: p.ground.y - 1,
                })
            {
                self.garden.set_alive(world, i, false);
                draft.step.uprooted.push(i);
                n += 1;
            }
        }
        if world.start_cell().is_some_and(within) {
            draft.set_start(world, None);
        }

        // Переносятся и нулевые значения. Обычный ластик снял бы
        // только верхний слой и задел бы навесные блоки по соседству.
        for y in top.max(0)..(top + h).min(HEIGHT as i32) {
            for x in left.max(0)..(left + w).min(WIDTH as i32) {
                let c = Cell { x, y };
                if kept.contains(&c) {
                    continue;
                }
                let i = ((y - top) * w + x - left) as usize;
                let tile = Tile(tiles[i]);
                draft.drop_terminal(world, c);
                n += usize::from(draft.set(world, c, tile));
                if matches!(tile, Tile::AIR | Tile::WATER) && world.cells.water_at(x, y) != fluid[i]
                {
                    draft.note(index(c), Layer::at(world, c));
                    world.cells.set_water(x, y, fluid[i]);
                    n += 1;
                }
                n += usize::from(draft.sheath(world, c, sheath[i]));
            }
        }

        let mut pylons = BTreeSet::new();
        for (data, kind, cell) in add {
            if world.building_at(cell).is_some() {
                continue;
            }
            let mut record = data.clone();
            record.set("cell", cell);
            cells_to_world(&mut record, origin);
            if let Some(placement) = world.paste_furniture(record) {
                if kind == Machine::Pylon {
                    pylons.insert(cell);
                }
                draft.step.added.push(Furniture {
                    cell,
                    kind,
                    placement,
                    camp: false,
                    saved: None,
                });
                n += 1;
            }
        }
        n += hang_cable(world, sketch, origin, &pylons);
        let mut missed = false;
        for row in sketch.list("plants") {
            let Some(i) = plant(world, row, origin, w, h) else {
                missed = true;
                continue;
            };
            draft.step.planted.push(i);
            n += 1;
        }
        self.painted += n as u64;
        self.sketches_placed += 1;
        self.finish(world);
        if !kept.is_empty() {
            self.sketch_notes
                .push("Тайник руин и пост соседа остались на месте — их клетки набросок обошёл.");
        }
        if missed {
            self.sketch_notes.push("Не все растения встали: им нужны своя почва, место сверху и свободная клетка до соседних деревьев.");
        }
        Ok(n)
    }
}

/// Обрезанная или подменённая запись не должна цепляться за существующую
/// опору рядом с наброском. Монтируем канат между новыми опорами.
fn hang_cable(
    world: &mut GameWorld,
    sketch: &Variant,
    origin: Cell,
    pylons: &BTreeSet<Cell>,
) -> usize {
    let stop = |x: &Variant, y: &Variant| {
        let c = Cell {
            x: origin.x.checked_add(i32::try_from(x.as_int()?).ok()?)?,
            y: origin.y.checked_add(i32::try_from(y.as_int()?).ok()?)?,
        };
        pylons.contains(&c).then_some(c)
    };
    let mut count = 0;
    for row in sketch.list("ropes") {
        if let Some([x, y, u, v]) = row.as_array() {
            if let (Some(a), Some(b)) = (stop(x, y), stop(u, v)) {
                count += usize::from(world.edit_link(a, b));
            }
        }
    }
    for row in sketch.list("cabins") {
        if let Some([x, y]) = row.as_array() {
            if let Some(at) = stop(x, y) {
                count += usize::from(world.cable.hang(at));
            }
        }
    }
    count
}

fn plant(world: &mut GameWorld, row: &Variant, origin: Cell, w: i32, h: i32) -> Option<usize> {
    let [x, y, kind, dna, by, ..] = row.as_array()? else {
        return None;
    };
    let (x, y) = (
        i32::try_from(x.as_int()?).ok()?,
        i32::try_from(y.as_int()?).ok()?,
    );
    if !(0..w).contains(&x) || !(1..=h).contains(&y) {
        return None;
    }
    let kind = PlantKind::from_name(kind.as_str()?)?;
    let cell = Cell {
        x: origin.x + x,
        y: origin.y + y - 1,
    };
    if kind.is_fixed() || !inside(cell) {
        return None;
    }
    let i = world.paint_plant(cell, kind, false).ok()?;
    let plant = &mut world.plants[i];
    if plant.kind.takes_dna() {
        plant.dna = dna.as_int().unwrap_or(0);
        plant.by = by.as_str().unwrap_or("").into();
    }
    Some(i)
}
