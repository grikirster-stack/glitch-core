//! Проба тумана на рельефе нового края. Карту игрока и её сохранение не меняет.
use super::{blend, Canvas, Page, Terrain, GOLD, MINT, TEXT, TOP};
use mur_glitch_core::{
    fog::Fog,
    terrain::{HEIGHT, WIDTH},
    world::explore::{radius_at, Survey},
};

#[derive(Default)]
pub(crate) struct Preview {
    survey: Survey,
    cell: (i32, i32),
    facing: i32,
}

impl Page {
    pub fn fog_button(&self, x: i32, y: i32) -> bool {
        let [left, top, w, h] = super::FOG_OR_COPIES;
        matches!(self, Self::New(..))
            && (left..left + w).contains(&x)
            && (top..top + h).contains(&y)
    }

    pub fn toggle_fog(&mut self) {
        if let Self::New(map, view) = self {
            if view.take().is_none() {
                let land = &map.land;
                let mut start = Preview::default();
                let x = WIDTH / 2;
                start.visit(land, (x as i32, i32::from(land.surface[x]) - 1));
                *view = Some(start);
            }
        }
    }
}

impl Preview {
    pub fn visit(&mut self, map: &Terrain, cell: (i32, i32)) {
        self.facing = match cell.0 - self.cell.0 {
            0 if self.cell == cell => -self.facing,
            0 => self.facing,
            dx => dx.signum(),
        };
        self.cell = cell;
        self.survey.visit(&map.surface, cell, self.facing);
    }

    pub fn drag(&mut self, map: &Terrain, x: i32, y: i32) {
        // Между двумя событиями мыши или касания могло пройти несколько клеток.
        let (x0, y0) = self.cell;
        let (dx, dy) = (x - x0, y - y0);
        let steps = dx.abs().max(dy.abs());
        for i in 1..=steps {
            self.visit(map, (x0 + i * dx / steps, y0 + i * dy / steps));
        }
    }

    pub(super) fn draw(&self, c: &mut Canvas<'_>, map: &Terrain) {
        let (cx, cy) = self.cell;
        let radius = radius_at(&map.surface, self.cell, 0);
        let beam = self.survey.beam_direction();
        for (y, seen) in (0..).zip(self.survey.mask().chunks(WIDTH)) {
            let row = c.row(TOP as i32 + y).iter_mut();
            for (x, (pixel, &seen)) in (0..).zip(row.zip(seen)) {
                *pixel = if seen == 0 {
                    0xff000000
                } else {
                    let dim = Fog::atlas_shade(x - cx, y - cy, radius, beam);
                    0xff000000 | blend(*pixel, 0, (dim * 256.).round() as i32)
                };
            }
        }
        c.rect(cx, TOP as i32 + cy, 1, 1, GOLD);
        // Вместо легенды показываем участок вокруг указателя с увеличением в четыре раза.
        c.rect(141, 280, 168, 72, crate::title::BORDER);
        c.rect(143, 282, 164, 68, 0);
        for dy in -8..=8 {
            for dx in -20..=20 {
                let (x, y) = ((cx + dx) as usize, (cy + dy) as usize);
                if x < WIDTH && y < HEIGHT {
                    let color = c.row((y + TOP) as i32)[x];
                    c.rect(223 + dx * 4, 314 + dy * 4, 4, 4, color);
                }
            }
        }
        let lang = c.lang;
        c.label(330, 284, 2, lang.text("ВЕДИ ПО КАРТЕ"), MINT);
        c.label(330, 309, 2, lang.text("КОСНИСЬ СНОВА"), TEXT);
        c.label(330, 330, 2, lang.text("ДЛЯ ПОВОРОТА"), GOLD);
    }
}
