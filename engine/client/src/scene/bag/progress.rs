//! Шесть дуг ядра, кот и заряд в окне рюкзака (InventoryPanel._draw_goal).
use super::{
    draw::{DIM, GOOD, WARN},
    Scene,
};
use crate::{render::Canvas, scene::paint::bytes};
use mur_glitch_core::{art::pal::BEAM, catalog::balance::CAT_RECHARGE, world::ARCS};

const DARK: u32 = 0x595e66;
const ASLEEP: u32 = 0x8c8f94;
const OUT: u32 = 0xd9b3ff;
const BAR: u32 = 0x292e38;
const WIDTH: i32 = 40;
/// Где на телефоне начинается строка дуг: заголовок окна должен кончиться левее.
pub(super) const PHONE_ARCS: i32 = 184;

impl Scene {
    pub(super) fn draw_progress(&self, canvas: &mut Canvas) {
        if self.world.is_workshop() || self.world.team.in_mission {
            return;
        }
        let core = &self.world.rainbow;
        let (lit, all) = (core.lit().to_string(), ARCS.len().to_string());
        let label = self
            .lang
            .fill("Дуги {lit}/{all}", &[("lit", &lit), ("all", &all)]);
        // Под «Разложить» на ПК. На телефоне нижняя строка занята ответом,
        // поэтому дуги стоят между заголовком и кнопками, в два ряда.
        let (x, y, arcs, top, gap, size, cat) = if self.phone {
            (PHONE_ARCS, 8, 186, 21, 20, 12, 245)
        } else {
            (62, 296, 122, 294, 14, 10, 222)
        };
        canvas.label(x, y, 1, &label, DIM);
        for (i, color) in ARCS.into_iter().enumerate() {
            let ink = if core.is_lit(i) {
                u32::from_be_bytes(bytes(BEAM[usize::from(color)])) >> 8
            } else {
                DARK
            };
            canvas.rect(arcs + i as i32 * gap, top, size, size, ink);
        }
        let ink = if core.cat.is_some() { OUT } else { ASLEEP };
        canvas.rect(cat + 2, y, 8, 6, ink);
        canvas.rect(cat + 2, y - 3, 3, 3, ink);
        canvas.rect(cat + 7, y - 3, 3, 3, ink);
        let fraction = (core.charge / CAT_RECHARGE).clamp(0., 1.);
        let fill = (f64::from(WIDTH) * fraction).round() as i32;
        let color = if fraction >= 1. { GOOD } else { WARN };
        canvas.rect(cat + 16, y, WIDTH, 6, BAR);
        canvas.rect(cat + 16, y, fill, 6, color);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            bag::Spot,
            tests::{live, terrace},
        },
        screen::{Device, STAGE},
    };
    use mur_glitch_core::{
        catalog::{Item, Machine},
        world::Pace,
        worldgen::Cell,
    };

    fn progress(scene: &Scene) -> Vec<u32> {
        let mut pixels = vec![0; 640 * 360];
        scene.draw_progress(&mut Canvas::new(&mut pixels, STAGE.size));
        pixels
    }

    #[test]
    fn six_arcs_even_before_placing_the_core_and_with_a_white_bit() {
        let mut scene = terrace();
        assert_eq!(scene.world.rainbow.cell, None);
        for (device, x, y, step) in [(Device::Keys, 122, 294, 14), (Device::Touch, 186, 21, 20)] {
            scene.fit(STAGE, device);
            for mask in 0..64 {
                scene.world.rainbow.arcs = mask;
                let image = progress(&scene);
                for (i, color) in [0xff5a52, 0x5be07a, 0x4d9bff, 0xffe14d, 0x5cf2f2, 0xf06be8]
                    .into_iter()
                    .enumerate()
                {
                    let expected = if mask & (1 << i) != 0 { color } else { DARK };
                    assert_eq!(
                        image[y * 640 + x + i * step],
                        0xff000000 | expected,
                        "{device:?} {mask} {i}"
                    );
                }
                scene.world.rainbow.arcs |= 64;
                assert_eq!(image, progress(&scene));
            }
        }
        scene.world.team.in_mission = true;
        assert!(progress(&scene).iter().all(|&dot| dot == 0));
        scene.world.team.in_mission = false;
        scene.world.clock.pace = Pace::Workshop;
        assert!(progress(&scene).iter().all(|&dot| dot == 0));
    }

    #[test]
    fn time_in_the_light_and_a_cat_in_flight() {
        let mut scene = terrace();
        for (charge, lit, color) in [
            (-1., 0, WARN),
            (0., 0, WARN),
            (CAT_RECHARGE * 0.5, 20, WARN),
            (CAT_RECHARGE, 40, GOOD),
            (CAT_RECHARGE + 1., 40, GOOD),
        ] {
            scene.world.rainbow.charge = charge;
            let image = progress(&scene);
            let start = 640 * 296 + 238;
            for x in 0..40 {
                let want = if x < lit { color } else { BAR };
                assert_eq!(image[start + x], want | 0xff000000);
            }
            assert_eq!(image[start - 14], ASLEEP | 0xff000000);
        }
        scene.world.rainbow.sent = true;
        scene.world.clock.time = 0.85;
        live(&mut scene, 0.1);
        assert!(scene.world.rainbow.cat.is_some());
        assert_eq!(progress(&scene)[640 * 296 + 224], OUT | 0xff000000);
    }

    #[test]
    fn a_chest_buttons_and_messages_do_not_paint_over_progress() {
        let mut scene = terrace();
        let cell = Cell { x: 102, y: 13 };
        scene.world.build(Machine::Chest, cell).unwrap();
        for device in [Device::Keys, Device::Touch] {
            scene.fit(STAGE, device);
            scene.play_with(device);
            scene.world.rainbow.arcs = 0b101101;
            for chest in [None, Some(cell)] {
                scene.open_window(chest);
                assert_eq!(scene.world.opened().is_some(), chest.is_some());
                scene.window.told = ("Нужно ещё немного камня. ".repeat(4), WARN, 1.);
                let mut pixels = vec![0; 640 * 360];
                scene.draw_panel(&mut Canvas::new(&mut pixels, STAGE.size));
                let progress = progress(&scene);
                scene.world.team.in_mission = true;
                let mut empty = vec![0; 640 * 360];
                scene.draw_panel(&mut Canvas::new(&mut empty, STAGE.size));
                scene.world.team.in_mission = false;
                for (i, dot) in progress
                    .into_iter()
                    .enumerate()
                    .filter(|(_, dot)| *dot != 0)
                {
                    assert_eq!(
                        empty[i],
                        super::super::draw::PAPER | 0xff000000,
                        "{device:?} {i}"
                    );
                    assert_eq!(pixels[i], dot);
                }
                scene.close_window();
            }
        }
    }

    #[test]
    fn the_recipe_predicts_the_first_discovery_then_falls_silent() {
        let mut scene = terrace();
        let world = &mut scene.world;
        world.bag.seen = [Item::STONE, Item::CLAY].into_iter().collect();
        let hint = world.unlock_hint(Item::BURNER).unwrap();
        assert!(
            hint.starts_with("Откроет: ") && hint.ends_with(" (+6)"),
            "{hint}"
        );
        scene.open_window(None);
        let row = scene
            .window
            .listed(&scene.world)
            .into_iter()
            .position(|line| line.output(&scene.world.catalog).0 == Item::BURNER)
            .unwrap();
        let visible = |scene: &Scene| {
            scene
                .tip(Spot::Line(row))
                .into_iter()
                .any(|(s, _)| s == hint)
        };
        assert!(visible(&scene));
        scene.world.bag.seen.insert(Item::BURNER);
        assert!(!visible(&scene));
        let lever = scene.world.unlock_hint(Item::LEVER).unwrap();
        assert!(lever.ends_with(" (+5)"), "{lever}");
        scene.world.bag.seen.insert(Item::LEVER);
        assert!(scene.world.unlock_hint(Item::BUTTON).is_none());
        assert!(scene.world.unlock_hint(Item::SENSOR).is_some());
        scene.world.clock.pace = Pace::Workshop;
        assert!(scene.world.unlock_hint(Item::SENSOR).is_none());
    }
}
