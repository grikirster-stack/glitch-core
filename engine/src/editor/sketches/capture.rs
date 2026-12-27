//! Кусок карты из рамки мастерской (Sketches.capture).
use super::{integer, DROP_KEYS, MAX_CELLS, VERSION};
use crate::{
    catalog::Machine,
    godot::Variant,
    terrain::{
        tile::{AIR, WATER},
        HEIGHT, WIDTH,
    },
    world::GameWorld,
    worldgen::{Area, Cell},
};
use alloc::{collections::BTreeMap, vec, vec::Vec};

/// Сначала пересекаем с миром. Слишком большую рамку альбом отвергает целиком.
fn crop([x, y, w, h]: [i32; 4]) -> Option<Area> {
    let right = x.saturating_add(w).min(WIDTH as i32);
    let bottom = y.saturating_add(h).min(HEIGHT as i32);
    let (x, y) = (x.max(0), y.max(0));
    if right <= x || bottom <= y {
        return None;
    }
    let (w, h) = (right - x, bottom - y);
    ((w * h) as usize <= MAX_CELLS).then_some(Area { x, y, w, h })
}

fn local(r: Area, Cell { x, y }: Cell) -> Option<Cell> {
    r.contains(x, y).then(|| Cell {
        x: x - r.x,
        y: y - r.y,
    })
}

/// Пульт помнит, откуда взял груз. Кормушка при потере сундука найдёт другой.
fn machine(mut saved: Variant, r: Area, cell: Cell) -> Variant {
    // В Godot память лучей добавляет Save уже после MachineBase.save_state.
    if let Variant::Dictionary(fields) = &mut saved {
        fields.0.retain(|(key, _)| {
            !key.as_str()
                .is_some_and(|k| k == "beam_memory" || DROP_KEYS.contains(&k))
        });
    }
    if saved.get("output").is_none() {
        saved.set("output", Variant::Dictionary(Default::default()));
    }
    if let Some(&Variant::Vector2i([x, y])) = saved.get("hold_from") {
        let at = local(r, Cell { x, y }).unwrap_or(Cell { x: -1, y: -1 });
        saved.set("hold_from", at);
    }
    if let [x, y, day, ..] = saved.list("src") {
        let chest = Cell {
            x: integer(x).unwrap_or(0) as i32,
            y: integer(y).unwrap_or(0) as i32,
        };
        let supply = local(r, chest).map(|p| {
            Variant::from_iter([i64::from(p.x), i64::from(p.y), integer(day).unwrap_or(0)])
        });
        saved.set_or_drop("src", supply);
    }
    saved.set("cell", cell);
    saved
}

impl GameWorld {
    /// Рамка [x, y, ширина, высота] в клетках. Имя, номер и время добавит альбом.
    pub fn capture_sketch(&self, rect: [i32; 4]) -> Option<Variant> {
        let r = crop(rect)?;
        let layer = |src: &[u8]| {
            let mut out = Vec::with_capacity((r.w * r.h) as usize);
            for y in r.y..r.y + r.h {
                let start = y as usize * WIDTH + r.x as usize;
                out.extend_from_slice(&src[start..start + r.w as usize]);
            }
            out
        };
        let mut tiles = layer(self.cells.tiles());
        let mut fluid = layer(self.cells.water());
        let sheath = layer(&self.backs);
        for terminal in &self.land.terminals {
            if let Some(p) = local(r, terminal.cell) {
                tiles[(p.y * r.w + p.x) as usize] = AIR;
            }
        }
        for (&tile, water) in tiles.iter().zip(&mut fluid) {
            if !matches!(tile, AIR | WATER) {
                *water = 0;
            }
        }

        let mut machines = Vec::new();
        let mut taken = BTreeMap::new();
        let camp = self.camp_chest();
        for (b, placed) in self.buildings.iter().zip(self.beams.placed()) {
            let Some(cell) = local(r, b.cell) else {
                continue;
            };
            if b.kind == Machine::KeeperPost
                || b.permanent && Some(b.cell) != camp && b.kind != Machine::CatBed
            {
                continue;
            }
            machines.push(machine(b.save(placed, self.clock.day), r, cell));
            taken.insert(b.cell, cell);
        }
        // Переносится лишь канат с обеими опорами, а гондола — без груза у ближней.
        let ropes = self.cable.ropes().filter_map(|(a, b)| {
            let (a, b) = (taken.get(&a)?, taken.get(&b)?);
            Some(Variant::from_iter([a.x, a.y, b.x, b.y]))
        });
        let cabins = self.cable.cabins.iter().filter_map(|cab| {
            let (a, b, share) = cab.span();
            let (a, b) = (taken.get(&a)?, taken.get(&b)?);
            let stop = if share < 0.5 { a } else { b };
            Some(Variant::from_iter([stop.x, stop.y]))
        });

        let mut plants = Vec::new();
        for p in &self.plants {
            if !p.alive || p.kind.is_fixed() {
                continue;
            }
            // Выбирают по стволу. Земля под ним может оказаться на ряд ниже рамки.
            let Cell { x, y } = p.ground;
            if r.contains(x, y.saturating_sub(1)) {
                plants.push(Variant::Array(vec![
                    (x - r.x).into(),
                    (y - r.y).into(),
                    p.kind.breed().name.into(),
                    p.dna.into(),
                    p.by.as_str().into(),
                ]));
            }
        }
        if machines.is_empty()
            && plants.is_empty()
            && tiles.iter().all(|&tile| tile == AIR)
            && fluid.iter().chain(&sheath).all(|&v| v == 0)
        {
            return None;
        }
        let mut sketch = Variant::Nil;
        sketch.set("v", VERSION);
        sketch.set("title", "");
        sketch.set("w", r.w);
        sketch.set("h", r.h);
        sketch.set("tiles", tiles);
        sketch.set("fluid", fluid);
        sketch.set("sheath", sheath);
        sketch.set("machines", machines);
        sketch.set("ropes", ropes.collect::<Variant>());
        sketch.set("cabins", cabins.collect::<Variant>());
        sketch.set("plants", plants);
        Some(sketch)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn size_limit_applies_to_the_intersection() {
        let r = crop([-1, -1, 121, 101]).unwrap();
        assert_eq!((r.x, r.y, r.w, r.h), (0, 0, 120, 100));
        assert!(crop([0, 0, 120, 101]).is_none());
        assert!(crop([i32::MIN, 0, i32::MAX, 1]).is_none());
        let last = WIDTH as i32 - 1;
        assert_eq!(crop([last, 0, i32::MAX, 1]).unwrap().w, 1);
    }

    #[test]
    fn supply_and_return_use_the_same_origin_but_different_missing_values() {
        let mut saved = Variant::Nil;
        saved.set("hold_from", [12, 21]);
        saved.set("src", Variant::from_iter([12, 21, 7]));
        let here = Cell { x: 0, y: 0 };
        let inside = machine(saved.clone(), crop([10, 20, 3, 2]).unwrap(), here);
        assert_eq!(inside.get("hold_from"), Some(&Variant::Vector2i([2, 1])));
        assert_eq!(inside.get("src"), Some(&Variant::from_iter([2, 1, 7])));
        let outside = machine(saved, crop([10, 20, 2, 2]).unwrap(), here);
        assert_eq!(outside.get("hold_from"), Some(&Variant::Vector2i([-1, -1])));
        assert!(outside.get("src").is_none());
    }
}
