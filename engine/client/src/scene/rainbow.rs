//! Радужное ядро на экране: что о нём сказать, сколько ещё держать сигнал, кот и его след.
use super::{
    hud::{DANGER, LINE, VEIL},
    words::rainbow as words,
    Scene,
};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{
    canvas::{self, Rect},
    catalog::balance::RELAY_TIME,
    math::Vec2,
    rainbow,
    world::RainbowEvent,
};

/// Полоска отсчёта и цвет, которым она полнится.
const STRIP: i32 = 120;
const SIGNAL: u32 = 0x66ffcc;

impl Scene {
    /// Что случилось с ядром, сигналом и котом.
    pub(super) fn hear_core(&mut self) {
        for event in self.world.rainbow.events.clone() {
            self.touched = true;
            self.announce(words::event(event));
            if event == RainbowEvent::Launched && !self.world.rainbow.sent {
                self.announce(words::HOLD_ON.into());
            }
        }
    }

    /// Кот и лента за ним. Светят они сами, и лента видна сквозь туман.
    pub(super) fn draw_rainbow_cat(&self, sketch: &mut canvas::Canvas, shine: &mut canvas::Canvas) {
        let Some(cat) = &self.world.rainbow.cat else {
            return;
        };
        rainbow::trail(shine, cat.trail.iter().map(|dot| (dot.at, dot.age)));
        sketch.move_to(cat.position);
        rainbow::cat(sketch, cat.facing, cat.age);
        sketch.move_to(Vec2::default());
    }

    /// Отсчёт сигнала под часами.
    pub(super) fn draw_countdown(&self, canvas: &mut Canvas) {
        let Some(left) = self.world.rainbow.hold else {
            return;
        };
        let words = words::countdown(left);
        let wide = text::width(&words, 1).max(STRIP);
        let all = self.shape.size.0;
        let (x, y) = ((all - wide) / 2, self.shape.insets[1] + 48);
        let plate = Rect::new((x - 6) as f32, (y - 4) as f32, (wide + 12) as f32, 21.);
        canvas.fill(plate, VEIL, (0, 0));
        // Последние секунды мигают, как и ночь на подходе.
        let hot = left <= 10. && left as i64 % 2 == 1;
        let ink = if hot { blend(DANGER, LINE, 90) } else { LINE };
        canvas.label((all - text::width(&words, 1)) / 2, y, 1, &words, ink);
        let done = ((1. - left / RELAY_TIME).clamp(0., 1.) * f64::from(wide)) as i32;
        canvas.rect(x, y + 11, wide, 2, blend(0, LINE, 60));
        canvas.rect(x, y + 11, done, 2, SIGNAL);
    }
}

#[cfg(test)]
mod tests {
    use super::{super::paint::Gallery, *};
    use mur_glitch_core::{
        cat::Look,
        catalog::Machine,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Player, Reply, ARCS},
        worldgen::Cell,
    };
    use std::rc::Rc;

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    /// Котик у ядра в чистом поле, на ядро показывает курсор.
    fn beside_core(arcs: u8) -> Scene {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        let x = 300;
        let y = i32::from(world.land.surface[x as usize]);
        for (dx, dy) in (-4..=4).flat_map(|dx| (1..=5).map(move |dy| (dx, dy))) {
            world.set_tile(x + dx, y - dy, 0);
        }
        world
            .build(Machine::RainbowCore, Cell { x, y: y - 1 })
            .unwrap();
        world.rainbow.arcs = arcs;
        let look = Look(0);
        let place = Some((x + 2, y - 1));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, look, place);
        let (left, top) = scene.corner();
        scene.pointer = (x * 16 + 8 - left, (y - 1) * 16 + 8 - top);
        scene
    }

    #[test]
    fn plate_names_the_next_arc_and_then_the_launch() {
        let plate = |arcs| beside_core(arcs).plate_words().unwrap().0;
        assert_eq!(plate(0)[0], "Красная дуга: луч горелки с углём");
        assert_eq!(plate(0b1)[0], "Зелёная дуга: луч горелки с медной рудой");
        assert_eq!(plate(0b1011)[0], "Синяя дуга: луч горелки с кристаллом");
        assert_eq!(
            plate(0x3F),
            [
                "Радужное ядро: горят все дуги",
                "E - держать 3 с, запустить сигнал, X - забрать"
            ]
        );
    }

    #[test]
    fn held_key_launches_the_signal_and_the_clock_shows_it() {
        let mut scene = beside_core(0x3F);
        let press = super::super::Press {
            at: scene.pointer,
            ..Default::default()
        };
        let hold = |action| action == crate::Action::Use;
        for _ in 0..179 {
            scene.step(hold, press);
        }
        assert_eq!(scene.world.rainbow.hold, None);
        for _ in 0..3 {
            scene.step(hold, press);
        }
        assert!(scene.world.rainbow.hold.is_some());
        assert_eq!(scene.notice.0, "Ядро запущено! Держись 90 секунд");
        assert_eq!(scene.later, [words::HOLD_ON]);
        assert!(scene.touched);
        assert_eq!(words::countdown(89.2), "Держись у ядра 1:30");
        assert_eq!(words::countdown(-0.1), "Держись у ядра 0:00");
    }

    #[test]
    fn key_explains_how_to_light_the_missing_arc() {
        let mut scene = beside_core(0);
        let press = super::super::Press {
            at: scene.pointer,
            ..Default::default()
        };
        scene.step(|action| action == crate::Action::Use, press);
        assert_eq!(scene.world.reply, Some(Reply::Dim));
        let said = &scene.notice.0;
        assert!(said.starts_with("Дуг 0 из 6. Дальше красная: поставь рядом горелку"));
        assert!(said.ends_with("Зажжённая дуга не гаснет."));
    }

    #[test]
    fn every_arc_has_its_words() {
        for (number, color) in (1..).zip(ARCS) {
            let words = words::event(RainbowEvent::Lit(color, number));
            assert!(
                words.ends_with(&format!("зажглась: {number} из 6")),
                "{words}"
            );
            assert!(!words.starts_with(' '), "цвет {color} без имени");
        }
    }
}
