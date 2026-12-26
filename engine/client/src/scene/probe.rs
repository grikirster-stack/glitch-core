//! Щуп мастерской из HUD.probe_hint.
use super::{words, Scene};
use mur_glitch_core::{
    beams::{Light, WHITE},
    body::cell_of,
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};

impl Scene {
    /// Клетка ровно под мышью или последним касанием. Дальность лапы и
    /// автоприцел тут не нужны, схему можно разглядывать и издалека.
    pub(super) fn probe(&self) -> Option<Light> {
        if !self.world.is_workshop() || self.has_window() {
            return None;
        }
        let (x, y) = cell_of(self.aimed());
        if !(0..WIDTH as i32).contains(&x) || !(0..HEIGHT as i32).contains(&y) {
            return None;
        }
        let at = y as usize * WIDTH + x as usize;
        let light = *self.world.beams.light().get(&at)?;
        // У постройки своя подсказка, даже если на неё светят.
        (light.any & WHITE != 0 && self.world.building_at(Cell { x, y }).is_none()).then_some(light)
    }
}

/// На пересечении видны все цвета. Хватает одного сильного луча.
pub(super) fn hint(light: Light) -> String {
    let name = words::color(light.any & WHITE);
    if light.strong != 0 {
        format!("Щуп: {name} луч, сильный")
    } else {
        format!("Щуп: {name} луч, тонкий — только для схем")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::{
        tests::{live, terrace},
        Device, Pace, SIZE,
    };
    use crate::screen::Screen;
    use mur_glitch_core::{
        catalog::{Item, Machine},
        inventory::Stack,
    };

    fn workshop() -> Scene {
        let mut scene = terrace();
        scene.world.clock.pace = Pace::Workshop;
        scene.world.clock.time = 0.25;
        scene
            .world
            .build(Machine::Ember, Cell { x: 102, y: 13 })
            .unwrap();
        let top = Cell { x: 106, y: 10 };
        scene.world.build(Machine::Burner, top).unwrap();
        let i = scene.world.building_at(top).unwrap();
        scene.world.turn(i).unwrap();
        assert_eq!(scene.world.feed(i, Stack::new(Item::CRYSTAL, 9)), 9);
        live(&mut scene, 0.8);
        scene
    }

    fn over(scene: &Scene, x: i32, y: i32) -> (i32, i32) {
        let (left, top) = scene.corner();
        (x * SIZE + SIZE / 2 - left, y * SIZE + SIZE / 2 - top)
    }

    #[test]
    fn probe_follows_light_in_the_air_and_yields_to_the_building() {
        let mut scene = workshop();
        let (x, y) = over(&scene, 102, 13);
        scene.pointer = (x, y);
        assert!(scene.probe().is_none());
        assert!(scene.on_key((x, y - 15)));
        assert!(scene.plate_words().unwrap().1);
        for (u, v, expected) in [
            (104, 13, "Щуп: красный луч, тонкий — только для схем"),
            (106, 11, "Щуп: синий луч, сильный"),
            (106, 13, "Щуп: пурпурный луч, сильный"),
        ] {
            scene.pointer = over(&scene, u, v);
            assert_eq!(
                scene.plate_words(),
                Some((vec![expected.to_owned()], false))
            );
            assert!(!scene.on_key((x, y - 15)));
        }
        scene.pointer = over(&scene, 104, 11);
        assert!(scene.probe().is_none());
        assert!(scene.on_key((x, y - 15)));
    }

    #[test]
    fn only_a_workshop_with_no_window_has_a_probe() {
        let mut scene = workshop();
        scene.pointer = over(&scene, 106, 13);
        scene.world.clock.pace = Pace::Game;
        assert!(scene.probe().is_none());
        scene.world.clock.pace = Pace::from_file(true, 3);
        assert!(scene.probe().is_some());
        scene.open_window(None);
        assert!(scene.probe().is_none());
        scene.close_window();
        // За левым краем мира не должны находиться лучи из предыдущего ряда.
        scene.pointer = over(&scene, 106 - WIDTH as i32, 14);
        assert!(scene.probe().is_none());
    }

    #[test]
    fn beam_marks_follow_the_setting_and_moves_of_the_beam() {
        use mur_glitch_core::{
            art::pal::BEAM,
            canvas::{Draw, Rect},
            catalog::Tile,
            machines::marks,
        };
        let mut scene = workshop();
        let red = |x: i32| {
            Draw::Rect(
                Rect::new((x * SIZE + 4) as f32, (13 * SIZE + 4) as f32, 8., 8.),
                marks::background(BEAM[1]),
            )
        };
        scene.settle();
        assert!(!scene.sketch.list.contains(&red(105)));
        scene.color_marks = true;
        scene.settle();
        assert!(scene.sketch.list.contains(&red(105)));
        // Теперь огоньку осталась одна клетка до стены. Бусина переезжает туда.
        scene.world.set_tile(104, 13, Tile::STEEL.0);
        scene.world.settle_beams();
        scene.settle();
        assert!(!scene.sketch.list.contains(&red(105)));
        assert!(scene.sketch.list.contains(&red(103)));
    }

    #[test]
    fn phone_keeps_the_last_tap_and_the_hint_is_not_a_button() {
        let mut scene = workshop();
        let phone = Screen {
            size: (2400, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        };
        scene.fit(phone.frame(), Device::Touch);
        live(&mut scene, 0.1);
        let at = over(&scene, 104, 13);
        scene.put_finger(7, at);
        scene.lift_finger(7);
        live(&mut scene, 0.2);
        let ([x, y, w, h], lines) = scene.plate().unwrap();
        assert_eq!(
            lines.join(" "),
            "Щуп: красный луч, тонкий — только для схем"
        );
        assert!(!scene.on_plate((x + w / 2, y + h / 2)));
    }
}
