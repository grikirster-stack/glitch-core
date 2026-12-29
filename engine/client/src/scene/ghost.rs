//! Призрак схемы в мире (`_draw` из scripts/world/ghost_plan.gd): прозрачные блоки там, где им стоять, и подпись,
//! сколько их ещё осталось. Что он умеет — engine/src/world/ghost.rs.
use super::Scene;
use crate::{screen::Device, text, tr::Lang};
use mur_glitch_core::{
    art::SIZE,
    beams::STEPS,
    body::{cell_of, center},
    canvas::{Canvas, Rect},
    catalog::{Item, Rgba},
    math::Vec2,
    paws::REACH,
    world::{Ghost, GhostCell},
    worldgen::Cell,
};

/// Свой призрак голубой, друга — золотистый, а клетка, которую надо освободить, — красная.
const OWN: Rgba = Rgba::rgb(0.7, 0.95, 1.);
const MATE: Rgba = Rgba::rgb(1., 0.86, 0.5);
const BUSY: Rgba = Rgba::rgb(1., 0.45, 0.4);
/// Подложка: без неё прозрачный значок теряется на светлом небе.
const SHEET: Rgba = Rgba::rgb(0.04, 0.1, 0.18);
const BUSY_SHEET: Rgba = Rgba::rgb(0.35, 0.05, 0.05);
/// Точка с той стороны, куда блок смотрит.
const NOSE: Rgba = Rgba::rgb(1., 0.86, 0.45);
const WORDS: Rgba = Rgba::rgb(0.85, 0.97, 1.);
const PLATE: Rgba = Rgba::rgb(0.03, 0.06, 0.1);
/// Просвет между подписью и крайней клеткой и шаг её строк.
const GAP: i32 = 4;
const LINE: i32 = 9;

impl Scene {
    /// Какой блок ждёт клетка призрака под прицелом. Прицела у пальца нет, и ему называем ближнюю.
    pub(super) fn ghost_words(&self) -> Option<String> {
        let world = &self.world;
        let away = |spot: &GhostCell| {
            let Cell { x, y } = spot.cell;
            center((x, y)).distance_to(world.hero.position)
        };
        let waits =
            |spot: &&GhostCell| !spot.is_done && away(spot) <= REACH && !world.is_blocked(spot);
        let name = |spot: &GhostCell| world.catalog.item_name(spot.item);
        if self.device == Device::Touch {
            let ghost = world.ghost_of(world.seated())?;
            let spots = ghost.cells.iter().filter(waits);
            let near = spots.min_by(|a, b| away(a).total_cmp(&away(b)))?;
            return Some(format!("Тапни призрак: {}", name(near)));
        }
        let (x, y) = cell_of(self.aimed());
        let spot = world.ghost_at(Cell { x, y }).filter(waits)?;
        Some(format!("ПКМ — поставить по схеме: {}", name(spot)))
    }

    /// Призраки всех, кто играет: схему друга можно достроить вместе с ним.
    pub(super) fn draw_ghosts(&self, sketch: &mut Canvas, frame: Rect) {
        for who in 0..self.world.players() {
            if let Some(ghost) = self.world.ghost_of(who) {
                self.draw_ghost(sketch, frame, ghost, who);
            }
        }
        sketch.move_to(Vec2::default());
    }

    fn draw_ghost(&self, sketch: &mut Canvas, frame: Rect, ghost: &Ghost, who: usize) {
        let tint = if who == self.world.seated() {
            OWN
        } else {
            MATE
        };
        let near = frame.grow(SIZE as f32);
        let mut busy = 0;
        for spot in ghost.cells.iter().filter(|spot| !spot.is_done) {
            let is_busy = self.world.is_blocked(spot);
            busy += usize::from(is_busy);
            let at = center((spot.cell.x, spot.cell.y));
            if near.contains(at.x, at.y) {
                sketch.move_to(at);
                self.draw_ghost_cell(sketch, spot, is_busy, tint);
            }
        }
        if ghost.done.is_some() {
            return;
        }
        // Название готовой схемы и слова подписи — на языке игрока, своё название друга — как есть.
        let lang = self.lang;
        let mut rows = vec![lang.shown(&ghost.title).into_owned()];
        if who != self.world.seated() {
            let title = self.shown_words(&ghost.title, ghost.cells.len());
            rows[0] = lang.shown(&title).into_owned();
            // Ставить в него можно всем, но строит его друг.
            let nick = match self.world.nick_of(who) {
                "" => lang.text("Котик"),
                nick => nick,
            };
            rows.insert(0, lang.fill("{nick} строит", &[("nick", nick)]));
        }
        let pending = ghost.pending().to_string();
        let mut left = lang.fill("осталось {n}", &[("n", &pending)]);
        if busy > 0 {
            let busy = busy.to_string();
            left += " · ";
            left += &lang.fill("занято {n}", &[("n", &busy)]);
        }
        rows.push(left);
        draw_words(sketch, lang, ghost, &rows);
    }

    fn draw_ghost_cell(&self, sketch: &mut Canvas, spot: &GhostCell, is_busy: bool, tint: Rgba) {
        let share = 0.72 + 0.14 * (self.world.clock.seconds * 4.).sin();
        let (edge, sheet, seen) = if is_busy {
            (BUSY.alpha(0.95), BUSY_SHEET.alpha(0.4), 0.35)
        } else {
            (tint.alpha(share + 0.2), SHEET.alpha(0.42), share)
        };
        let half = SIZE as f32 / 2.;
        sketch.rect(Rect::new(-half, -half, 2. * half, 2. * half), sheet);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let to = Rect::new(-6., -6., 12., 12.);
        let icon = self.gallery.album.icon(spot.item);
        sketch.region(icon, to, whole, Rgba::WHITE.alpha(seen));
        // Рамка пунктиром: две точки есть, двух нет.
        for from in [-8., -4., 0., 4.] {
            for side in [-half, half - 1.] {
                sketch.rect(Rect::new(from, side, 2., 1.), edge);
                sketch.rect(Rect::new(side, from, 1., 2.), edge);
            }
        }
        let has_nose = matches!(spot.item, Item::EMBER | Item::DISPENSER | Item::NEURON);
        if has_nose && spot.dir >= 0 {
            let (right, down) = STEPS[spot.dir as usize & 3];
            let (x, y) = (6 * right - 1, 6 * down - 1);
            let nose = Rect::new(x as f32, y as f32, 2., 2.);
            sketch.rect(nose, NOSE.alpha(share + 0.2));
        }
    }
}

/// Подпись у схемы: чья, как называется и сколько блоков осталось.
fn draw_words(sketch: &mut Canvas, lang: Lang, ghost: &Ghost, rows: &[String]) {
    let cells = || ghost.cells.iter().map(|spot| spot.cell);
    let (Some(x), Some(top), Some(low)) = (
        cells().map(|Cell { x, .. }| x).min(),
        cells().map(|Cell { y, .. }| y).min(),
        cells().map(|Cell { y, .. }| y).max(),
    ) else {
        return;
    };
    let tall = rows.len() as i32 * LINE;
    let left = x * SIZE + 2;
    // Над рабочим местом стоит имя работника, и подпись уходит вниз.
    let y = if ghost.is_by_station() {
        (low + 1) * SIZE + GAP
    } else {
        top * SIZE - GAP - tall
    };
    sketch.move_to(Vec2::default());
    let wide = rows
        .iter()
        .map(|row| text::width(row, 1))
        .max()
        .unwrap_or(0);
    let plate = [left - 2, y - 2, wide + 3, tall + 2].map(|side| side as f32);
    let [u, v, w, h] = plate;
    sketch.rect(Rect::new(u, v, w, h), PLATE.alpha(0.6));
    for (i, row) in (0..).zip(rows) {
        text::write_in(sketch, lang, (left, y + i * LINE), row, WORDS);
    }
}
