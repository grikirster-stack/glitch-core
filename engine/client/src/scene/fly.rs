//! Взлёт и посадка котика в мастерской (`Player.set_flying`).
use super::{Cue, Device, Scene, Sound};

impl Scene {
    /// Как у двойного прыжка, но срабатывает сразу, даже между двумя шагами игры.
    pub(super) fn toggle_flight(&mut self) {
        if self.world.set_flying(!self.world.hero.flying) {
            self.flight_changed();
        }
    }

    pub(super) fn flight_changed(&mut self) {
        let flying = self.world.hero.flying;
        self.cues.push(Cue {
            sound: Sound::Step,
            at: None,
            volume: if flying { -14. } else { -16. },
            pitch: if flying { 1.5 } else { 0.9 }.into(),
        });
        if flying && !self.fly_told {
            self.fly_told = true;
            self.say(match self.device {
                Device::Touch => "Полёт! Вверх и вниз — джойстиком. «Полёт» ещё раз — на землю.",
                Device::Keys => "Полёт! Вверх и вниз — W и S. Прыжок дважды — на землю.",
                Device::Gamepad => "Полёт! Вверх и вниз — левым стиком. Дважды A — на землю.",
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            tests::{live, terrace},
            Press,
        },
        Action,
    };
    use mur_glitch_core::world::Pace;

    #[test]
    fn two_jumps_lift_the_cat_without_footsteps_in_midair() {
        let mut scene = terrace();
        scene.world.clock.pace = Pace::Workshop;
        live(&mut scene, 0.2);
        let jump = |scene: &mut Scene| {
            scene.step(|key| key == Action::Jump, Press::default());
            live(scene, 0.08);
        };
        jump(&mut scene);
        scene.cues.clear();
        jump(&mut scene);
        assert!(scene.world.hero.flying);
        assert!(scene
            .notes
            .notes()
            .iter()
            .any(|note| note.text.contains("W и S")));
        for _ in 0..45 {
            scene.step(|key| key == Action::Right, Press::default());
        }
        live(&mut scene, 0.3);
        let steps = |scene: &Scene| {
            scene
                .cues
                .iter()
                .filter(|cue| cue.sound == Sound::Step)
                .map(|cue| (cue.volume, cue.pitch))
                .collect::<Vec<_>>()
        };
        assert_eq!(steps(&scene), vec![(-14., 1.5.into())]);
        for _ in 0..60 {
            scene.step(|key| key == Action::Down, Press::default());
        }
        assert!(scene.world.hero.on_ground && !scene.world.hero.flying);
        assert_eq!(steps(&scene).last(), Some(&(-16., 0.9.into())));
        scene.toggle_flight();
        assert!(scene.world.hero.flying);
        assert_eq!(
            scene
                .notes
                .notes()
                .iter()
                .filter(|n| n.text.starts_with("Полёт!"))
                .count(),
            1
        );
    }
}
