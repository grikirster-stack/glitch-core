//! Кнопка времени мастерской (`HUD._on_clock`, `TouchControls`).
use super::{hud, words, Device, Pace, Scene};
use crate::{
    pad::Round,
    render::Canvas,
    text,
    title::{self, MINT},
};

impl Scene {
    pub(super) fn day_label(&self) -> String {
        let clock = &self.world.clock;
        let hour = if self.world.is_cradle() {
            words::cradle_hour(clock)
        } else {
            words::hour(clock)
        };
        let lang = self.lang;
        if lang != Default::default() {
            let hour = lang.text(hour);
            let chapter = self.world.mission.as_ref().map(|mission| mission.chapter);
            let number = chapter.map_or(1, |chapter| chapter.number()).to_string();
            let day = clock.day.to_string();
            return match clock.pace {
                Pace::Story if self.world.is_letter() => {
                    lang.fill("Письмо - {hour}", &[("hour", hour)])
                }
                Pace::Story => lang.fill("Глава {n} - {hour}", &[("n", &number), ("hour", hour)]),
                Pace::Game if hour == lang.text("день") => {
                    lang.text("День %d").replace("%d", &day)
                }
                Pace::Game => lang.fill("День {day} - {hour}", &[("day", &day), ("hour", hour)]),
                Pace::Workshop => lang.fill("Мастерская — {hour}", &[("hour", hour)]),
                Pace::Stopped(_) => lang.fill("Мастерская — {hour} · стоит", &[("hour", hour)]),
            };
        }
        match clock.pace {
            // В главе день один, и считать дни незачем.
            Pace::Story if self.world.is_letter() => format!("Письмо - {hour}"),
            Pace::Story => {
                let chapter = self.world.mission.as_ref().map(|mission| mission.chapter);
                let number = chapter.map_or(1, |chapter| chapter.number());
                format!("Глава {number} - {hour}")
            }
            Pace::Game if hour == "день" => format!("День {}", clock.day),
            Pace::Game => format!("День {} - {hour}", clock.day),
            Pace::Workshop => format!("Мастерская — {hour}"),
            Pace::Stopped(_) => format!("Мастерская — {hour} · стоит"),
        }
    }

    pub(super) fn cycle_clock(&mut self) {
        let clock = &mut self.world.clock;
        if !clock.cycle_clock() {
            return;
        }
        // Если это единственная правка мира из Godot, при выходе нужна своя копия.
        self.touched = true;
        let hour = words::hour(clock);
        let notice = if clock.pace == Pace::Workshop {
            format!("Время: пошло само. Сейчас {hour}.")
        } else {
            format!("Время: {hour}, часы стоят.")
        };
        self.say(&notice);
    }

    /// Отступ от середины постоянный для всех надписей. Палец остаётся
    /// на той же кнопке, когда после «ночь» появляется «ночь · стоит».
    fn clock_button(&self) -> Round {
        let r = if self.by_touch() {
            (24. * self.shape.thumb).round() as i32
        } else {
            18.max(text::width(self.labels().key("T"), 1) / 2 + 3)
        };
        Round {
            x: self.shape.size.0 / 2 - 94 - r,
            y: self.shape.insets[1] + r + 4,
            r,
        }
    }

    pub fn on_workshop_clock(&self, (u, v): (i32, i32)) -> bool {
        if !self.world.is_workshop() || self.has_window() {
            return false;
        }
        let Round { x, y, r } = self.clock_button();
        let (dx, dy) = (u - x, v - y);
        if self.by_touch() {
            dx * dx + dy * dy <= r * r
        } else {
            (-r..r).contains(&dx) && (-r..r).contains(&dy)
        }
    }

    pub(super) fn draw_workshop_clock(&self, canvas: &mut Canvas) {
        let clock = &self.world.clock;
        let button @ Round { x, y, r } = self.clock_button();
        let stopped = matches!(clock.pace, Pace::Stopped(_));
        if self.by_touch() {
            canvas.circle(button, (hud::PLATE, 0.9), (MINT, 0.8));
        } else {
            let hot = self.device == Device::Keys && self.on_workshop_clock(self.pointer);
            title::control(canvas, (x - r, y - r, r * 2, r * 2), hot);
        }
        let label = match self.device {
            Device::Keys => self.labels().key("T"),
            Device::Touch if stopped => words::hour(clock),
            Device::Touch => "время",
            Device::Gamepad => "",
        };
        let caption = y + r - if self.by_touch() { 14 } else { 10 };
        canvas.label(x - text::width(label, 1) / 2, caption, 1, label, hud::LINE);
        let y = y - 5 - i32::from(stopped);
        let mut disk = |x, y, r, color| canvas.circle(Round { x, y, r }, (color, 1.), (color, 1.));
        if clock.is_night() {
            disk(x, y, 7, MINT);
            disk(x + 4, y - 3, 6, hud::PLATE);
        } else {
            disk(x, y, 4, MINT);
            for dx in [-1, 0, 1] {
                for dy in [-1, 0, 1] {
                    if dx == 0 && dy == 0 {
                        continue;
                    }
                    let d = if dx * dy == 0 { 8 } else { 6 };
                    canvas.rect(x + dx * d - 1, y + dy * d - 1, 2, 2, MINT);
                }
            }
        }
        if stopped {
            canvas.rect(x - 8, y + 10, 16, 2, MINT);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, Action, App, Screen, SECOND};
    use mur_glitch_core::catalog::balance::NIGHT_END;

    #[test]
    fn third_night_keeps_the_beam_alive_without_shadows() {
        use crate::scene::tests::live;
        use mur_glitch_core::{
            beams::RED,
            catalog::{Item, Machine},
            inventory::Stack,
            terrain::WIDTH,
            worldgen::Cell,
        };
        let mut scene = terrace();
        let at = Cell { x: 103, y: 13 };
        scene.world.build(Machine::Burner, at).unwrap();
        let i = scene.world.building_at(at).unwrap();
        assert_eq!(scene.world.feed(i, Stack::new(Item::COAL, 4)), 4);
        scene.world.clock.pace = Pace::Workshop;
        scene.world.clock.day = 3;
        for _ in 0..3 {
            scene.choose(Action::WorkshopClock);
        }
        live(&mut scene, 1.2);
        let world = &scene.world;
        assert_eq!((world.clock.day, world.clock.time), (3, 0.85));
        assert_eq!(world.danger(), 0.);
        // Сама ночь наступила, но очков на выход теней нет.
        assert!(world.night.active);
        assert_eq!(world.night.budget, 0.);
        assert!(world.night.pending.is_empty());
        assert!(world.phantoms.is_empty());
        assert_eq!(scene.discovery.seen, 0);
        for x in 104..=111 {
            assert_eq!(world.beams.light()[&(13 * WIDTH + x)].strong, RED);
        }
    }

    #[test]
    fn clock_key_does_not_repeat_or_reach_through_a_window() {
        let dir = std::env::temp_dir().join(format!("mur-sun-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap();
        app.scene = Some(Box::new(terrace()));
        let press = |app: &mut App, key| {
            app.key(key, true);
            app.key(key, true);
            app.key(key, false);
        };
        let before = app.scene.as_ref().unwrap().world.clock;
        press(&mut app, Action::WorkshopClock);
        let scene = app.scene.as_mut().unwrap();
        assert_eq!(scene.world.clock, before);
        assert!(!scene.touched);
        let Round { x, y, .. } = scene.clock_button();
        assert!(!scene.on_workshop_clock((x, y)));
        scene.world.clock.pace = Pace::Workshop;
        press(&mut app, Action::Bag);
        press(&mut app, Action::WorkshopClock);
        assert!(!app.scene.as_ref().unwrap().on_workshop_clock((x, y)));
        press(&mut app, Action::Bag);
        assert_eq!(app.scene.as_ref().unwrap().world.clock.pace, Pace::Workshop);
        for label in ["утро · стоит", "день · стоит", "ночь · стоит", "ночь"]
        {
            press(&mut app, Action::WorkshopClock);
            let scene = app.scene.as_ref().unwrap();
            assert_eq!(scene.day_label(), format!("Мастерская — {label}"));
            assert!(scene.touched);
            assert_eq!(scene.world.clock.day, before.day);
        }
        let scene = app.scene.as_mut().unwrap();
        let notes = scene.notes.notes();
        assert_eq!(notes[0].text, "Время: утро, часы стоят.");
        assert_eq!(
            notes.last().unwrap().text,
            "Время: пошло само. Сейчас ночь."
        );
        scene.world.clock.time = NIGHT_END - 0.00001;
        assert!(scene.world.clock.step());
        assert!(scene.dawned());
        assert!(!scene.dawned());
        assert_eq!(
            scene.notes.notes().last().unwrap().text,
            "Утро в мастерской."
        );
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn clock_tap_is_separate_from_meter_and_digging() {
        let dir = std::env::temp_dir().join(format!("mur-tap-sun-{}", std::process::id()));
        for (device, size) in [
            (Device::Keys, (1280, 720)),
            (Device::Touch, (2400, 1080)),
            (Device::Touch, (1080, 2400)),
        ] {
            let mut app = App::open(&dir).unwrap().with_device(device);
            let mut scene = terrace();
            scene.world.clock.pace = Pace::Workshop;
            app.scene = Some(Box::new(scene));
            let (w, _) = app.fit(Screen {
                size,
                dpi: 420,
                insets: [72, 36, 0, 0],
            });
            let scene = app.scene.as_ref().unwrap();
            let Round { x, y, r } = scene.clock_button();
            let top = scene.shape.insets[1];
            assert!(x - r > scene.shape.insets[0] + 102 && y - r >= top);
            assert!(!scene.on_clock((x, y)));
            app.pointer(SECOND, x, y, true);
            app.pointer(SECOND, x, y, false);
            app.pointer(0, x, y, true);
            app.pointer(0, x, y, true);
            app.pointer(0, 320, 180, true);
            app.pointer(0, 320, 180, false);
            let scene = app.scene.as_ref().unwrap();
            assert_eq!(scene.world.clock.pace.clock_mode(), 1);
            assert_eq!(app.taps, [0; 2]);
            assert!(!app.meter.borrow().shown);
            app.pointer(0, w as i32 / 2, top + 15, true);
            app.pointer(0, w as i32 / 2, top + 15, false);
            assert!(app.meter.borrow().shown);
            assert_eq!(app.scene.as_ref().unwrap().world.clock.pace.clock_mode(), 1);
        }
        std::fs::remove_dir_all(dir).unwrap();
    }
}
