//! Карта мастерской с полным разрезом мира и метками построек.
use super::{screen, Area, Canvas, Scene};
use crate::title;
use mur_glitch_core::{
    editor::map::{self, HEIGHT, WIDTH},
    terrain,
};

impl Scene {
    pub(super) fn move_on_map(&mut self, point: (i32, i32)) {
        let [x, y, w, h] = self.map_area();
        let target = map::jump(screen(point), screen((x, y)), screen((w, h)));
        self.editor.as_mut().unwrap().camera.jump_to(target);
    }

    pub(super) fn draw_editor_map(&self, canvas: &mut Canvas, [x, y, w, h]: Area) {
        let map = &self.editor.as_ref().unwrap().map;
        title::panel(
            canvas,
            (x - 2, y - 2, w + 4, h + 4),
            title::BORDER,
            title::BACKGROUND,
        );
        for dy in 0..h {
            let py = (2 * dy + 1) as usize * HEIGHT / (2 * h as usize);
            let line = &mut canvas.row(y + dy)[x as usize..(x + w) as usize];
            for (dx, pixel) in line.iter_mut().enumerate() {
                let px = (2 * dx + 1) * WIDTH / (2 * w as usize);
                *pixel = 0xff000000 | map.pixels()[py * WIDTH + px];
            }
        }
        // Как в EditorPanel._draw_map, постройки не ждут следующего круга.
        const BUILT: u32 = 0xe3ddcd; // HUD.C_MAP_BUILT
        for b in &self.world.buildings {
            let mx = b.cell.x * w / terrain::WIDTH as i32;
            let my = b.cell.y * h / terrain::HEIGHT as i32;
            canvas.rect(x + mx - 1, y + my - 1, 2, 2, BUILT);
        }
    }
}
