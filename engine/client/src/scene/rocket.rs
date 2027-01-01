//! Котолёт на площадке: что о нём и о складе слышно, пар вокруг него и он сам. Правила —
//! engine/src/world/voyage.rs, рисунок — engine/src/rocket.rs, окно склада — `bag/board.rs`, а как
//! идёт заправка, говорит карточка «Сейчас» в `now.rs`.
use super::Scene;
use crate::narrator::Rank;
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas,
    math::Vec2,
    rocket::{self, Look, Steam},
    world::{VoyageEvent, FLIGHT, STEP},
    worldgen::Cell,
};

impl Scene {
    /// Что случилось со складом и котолётом, вслух и словами.
    pub(super) fn hear_store(&mut self) {
        self.cues.append(&mut self.world.ear.cues);
        for event in std::mem::take(&mut self.world.voyage.events) {
            self.touched = true;
            if event == VoyageEvent::Landed {
                self.steam.land();
                // На сервере о посадке говорят только тем, кто летал. А кто улетел к соседям, тому скажет их мир.
                let is_aboard = self.world.is_aboard(self.world.seated());
                if self.world.flies_out() || self.world.takes_riders() && !is_aboard {
                    continue;
                }
            }
            let words = event.words(&self.world).replace("[E]", "E");
            self.say_aloud(&words, None, Some(Rank::Tale));
        }
    }

    /// Каким котолёт стоит на площадке. `None` — его нет.
    fn rocket_look(&self) -> Option<Look> {
        let voyage = &self.world.voyage;
        Some(Look {
            build: voyage.rocket.as_ref()?.build,
            countdown: voyage.countdown,
            // С облёта и из порта котолёт возвращается на ту же площадку: с земли видно и взлёт, и посадку.
            flight: voyage
                .flight
                .map(|time| match self.world.laps() || self.world.is_port() {
                    true => time.min(FLIGHT - time),
                    false => time,
                }),
            time: self.world.clock.seconds,
        })
    }

    pub(super) fn step_rocket(&mut self) {
        match self.rocket_look() {
            Some(look) => self.steam.step(&look),
            None => self.steam = Steam::new(0),
        }
        if let Some(time) = self.descent.map(|time| time + STEP) {
            self.descent = Some(time).filter(|time| *time < FLIGHT);
            if self.descent.is_none() {
                self.greet_landed();
            }
        }
    }

    pub(super) fn draw_rocket(&self, sketch: &mut canvas::Canvas) {
        let (Some(look), Some(rocket)) = (self.rocket_look(), &self.world.voyage.rocket) else {
            return;
        };
        let Cell { x, y } = rocket.cell;
        sketch.move_to(center((x, y)).offset(0., f64::from(SIZE / 2)));
        rocket::draw(sketch, &look, &self.steam);
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::{now::SHIELD, paint::Gallery, Press},
        *,
    };
    use mur_glitch_core::{
        cat,
        catalog::{Machine, Tile},
        inventory::Stack,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Player},
    };
    use std::rc::Rc;

    pub(in crate::scene) const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    const HOME: i32 = 300;

    /// Загруженный котолёт на ровном дворе, рядом ядро со всеми дугами, котик у корпуса.
    pub(in crate::scene) fn launchpad() -> Scene {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        // Двор с Большим деревом срыт, и в ту же ночь стучали бы из-под земли. Сценарий не о стуке.
        world.bell_only = true;
        let floor = i32::from(world.land.surface[HOME as usize]);
        for x in HOME - 30..=HOME + 30 {
            for y in 0..floor {
                world.set_tile(x, y, Tile::AIR.0);
            }
            world.set_tile(x, floor, Tile::STEEL.0);
        }
        let ground = |x| Cell { x, y: floor - 1 };
        world.build(Machine::Storage, ground(HOME)).unwrap();
        world.build(Machine::Chest, ground(HOME - 1)).unwrap();
        let place = Some((HOME + 2, floor - 1));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, cat::Look(0), place);
        live(&mut scene, 0.5);
        let chest = scene.world.store_chests()[0];
        let slots = &mut scene.world.buildings[chest].chest.as_mut().unwrap().slots;
        for (slot, line) in slots.iter_mut().zip(&scene.world.voyage.cargo) {
            *slot = Stack::new(line.item, line.need);
        }
        assert_eq!(scene.world.build_rocket(), None);
        live(&mut scene, 4.1);
        let core = Cell {
            x: HOME + 9,
            y: floor - 1,
        };
        scene.world.build(Machine::RainbowCore, core).unwrap();
        scene.world.rainbow.arcs = 0x3F;
        scene
    }

    pub(in crate::scene) fn live(scene: &mut Scene, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            scene.world.hero.hp = scene.world.traits.max_hp;
            scene.step(|_| false, Press::default());
        }
    }

    #[test]
    fn last_night_is_announced_and_watched() {
        let mut scene = launchpad();
        live(&mut scene, 0.3);
        let night = "Последняя ночь! Котолёт заправляется 90 с, и тени бегут к нему: «Не улетай!» \
                     Крепость «Палатка» держит их!";
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(said.any(|words| words == night));
        let card = scene.now.card.clone().unwrap();
        assert_eq!(card.text, "Защищай котолёт!");
        assert_eq!(card.title, "Котолёт → «Снег»");
        assert_eq!(card.detail, "заправка 0% · крепость 0 — Палатка");

        // Полоски бака и щита видны на карточке, а когда бак полон, их нет.
        const BAR: u32 = 0xff00_0000 | SHIELD;
        assert!(scene.shot().iter().filter(|&&dot| dot == BAR).count() >= 100);
        scene.world.voyage.rocket.as_mut().unwrap().fuel = 1.;
        scene.world.clock.time = 0.3;
        live(&mut scene, 0.3);
        assert!(!scene.shot().contains(&BAR));
        let card = scene.now.card.clone().unwrap();
        assert_eq!(card.text, "Садись в котолёт");
    }

    #[test]
    fn a_dark_arc_is_the_next_task_while_the_fuel_waits() {
        let mut scene = launchpad();
        live(&mut scene, 0.1);
        let card = |scene: &mut Scene| {
            scene.world.phantoms.clear();
            scene.world.ninjas.clear();
            live(scene, 0.3);
            scene.now.card.clone().unwrap()
        };
        // Без горелки красную дугу не зажечь, а горелку делают из камня и глины.
        scene.world.rainbow.arcs = 0b11_1110;
        let dark = card(&mut scene);
        assert_eq!((dark.text.as_str(), dark.need), ("Накопай 4 камня", 4));
        assert_eq!(dark.title, "Котолёт → «Снег»");
        let core = scene.world.rainbow.cell.unwrap();
        let core = scene.world.building_at(core).unwrap();
        scene.world.pick_up(core).unwrap();
        let bare = card(&mut scene);
        assert!(
            ["Поставь ядро у котолёта", "Подбери вещь с земли"].contains(&&*bare.text),
            "{bare:?}"
        );
    }
}
