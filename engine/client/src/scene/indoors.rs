//! Кабина котолёта на экране: комната поверх мира, её приборы и слова о том, что сделает E. Правила —
//! engine/src/world/indoors.rs, рисунок — engine/src/cabin.rs.
use super::{light::Material, Scene};
use mur_glitch_core::{
    cabin::{Flash, Interior},
    math::Vec2,
    room::Room,
    world::Deed,
};

/// Мира за стенами комнаты не видно.
pub(super) const BACKDROP: [u8; 4] = [0x12, 0x0c, 0x16, 0xff];

/// Комната, в которой котик, и её вещи, которые ещё отзываются на лапу.
pub(super) struct Indoors {
    interior: Interior,
    flashes: Vec<Flash>,
}

impl Indoors {
    fn new(room: &Room) -> Self {
        Self {
            interior: Interior::new(room),
            flashes: Vec::new(),
        }
    }
}

impl Scene {
    /// Котик вошёл, вышел или тронул вещь. За порогом другая карта, и камера встаёт на место сразу.
    pub(super) fn step_room(&mut self) {
        let room = self.world.room();
        if room.is_some() != self.indoors.is_some() {
            self.indoors = room.map(Indoors::new);
            self.camera = self.aim();
        }
        let (Some(room), Some(indoors)) = (self.world.room(), &mut self.indoors) else {
            return;
        };
        indoors.flashes.retain_mut(Flash::step);
        let place = room.thing_near(self.world.hero.position);
        if let (Some(thing), Some((_, place))) = (self.world.handled, place) {
            self.touched = true;
            let flash = Flash::new(thing, place - room.corner);
            indoors.flashes.extend(flash);
        }
    }

    /// Кадр в комнате: стены, приборы и котик. `false` — он на улице.
    pub(super) fn settle_room(&mut self) -> bool {
        let (Some(room), Some(indoors)) = (self.world.room(), &self.indoors) else {
            return false;
        };
        let mut sketch = std::mem::take(&mut self.sketch);
        sketch.clear();
        sketch.move_to(room.corner);
        let dials = self.world.dials();
        indoors.interior.draw(&mut sketch, &dials, &indoors.flashes);
        sketch.move_to(Vec2::default());
        self.draw_hero(&mut sketch);
        self.seams = vec![(sketch.list.len(), Material::Plain)];
        self.sketch = sketch;
        true
    }

    /// Дверца котолёта рядом, а внутри — вещь или выход: что с ними сделает E.
    pub(super) fn room_words(&self) -> Option<String> {
        if self.indoors.is_some() {
            return Some(self.world.room_words()?.replace("[E]", "E"));
        }
        let enters = self.target()?.deed == Deed::Enter;
        enters.then(|| "E — сесть в котолёт".into())
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            rocket::tests::{launchpad, live},
            Press,
        },
        *,
    };
    use crate::{render::Canvas, screen::Device, Action};
    use mur_glitch_core::terrain::Biome;

    /// Заправленный котолёт, котик у дверцы, и ночь ему не грозит.
    fn beside_the_hatch() -> Scene {
        let mut scene = launchpad();
        let rocket = scene.world.voyage.rocket.as_mut().unwrap();
        rocket.fuel = 1.;
        let door = Room::cabin(rocket.cell).threshold();
        scene.world.hero.position = door;
        scene.world.clock.time = 0.3;
        live(&mut scene, 0.1);
        scene
    }

    fn plate(scene: &Scene) -> String {
        let (lines, is_button) = scene.plate_words().unwrap();
        assert!(is_button);
        lines.join("\n")
    }

    fn press(scene: &mut Scene, key: Action, seconds: f64) {
        for _ in 0..(seconds * 60.) as usize {
            scene.step(|action| action == key, Press::default());
        }
        live(scene, 0.05);
    }

    fn frame(scene: &mut Scene) -> Vec<u32> {
        scene.settle();
        let (wide, tall) = scene.shape.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        scene.draw(&mut Canvas::new(&mut pixels, (wide, tall)));
        pixels
    }

    #[test]
    fn red_button_carries_the_cat_to_a_fresh_land() {
        let mut scene = beside_the_hatch();
        let street = frame(&mut scene);
        assert_eq!(plate(&scene), "E — сесть в котолёт");
        press(&mut scene, Action::Use, 0.05);
        assert_eq!(plate(&scene), "E — выйти из котолёта");
        // За стенами комнаты вместо мира одна темнота.
        let row = 100 * scene.shape.size.0 as usize;
        let edge = |pixels: &[u32]| pixels[row..row + 60].to_vec();
        let inside = edge(&frame(&mut scene));
        assert!(inside.iter().all(|&dot| dot == inside[0]));
        assert_ne!(edge(&street), inside);

        // Клавиша посреди кабины, где трогать нечего, рюкзака не открывает.
        press(&mut scene, Action::Jump, 0.3);
        press(&mut scene, Action::Use, 0.05);
        assert!(!scene.has_window());
        live(&mut scene, 1.);

        press(&mut scene, Action::Right, 1.2);
        assert_eq!(plate(&scene), "E — красная кнопка: летим в «Снег»!");
        press(&mut scene, Action::Use, 0.05);
        assert_eq!(plate(&scene), "E — стоп! Отсчёт: 10");
        assert_eq!(scene.world.voyage.countdown.map(f64::ceil), Some(10.));
        live(&mut scene, 10.);
        assert!(scene.world.voyage.flight.is_some());
        scene.dawned();
        live(&mut scene, 2.7);
        assert!(!scene.dawned() && scene.indoors.is_some());
        live(&mut scene, 0.4);
        assert_eq!(scene.world.land.biome, Biome::Snow);
        assert!(scene.dawned(), "новый край записывают сразу");
        assert!(scene.indoors.is_none());
        live(&mut scene, 3.);
        assert_eq!(scene.world.voyage.flight, None);
        let landed = scene.notes.notes().iter().any(|note| {
            let words = note.original();
            words.starts_with("Посадка! Это «Снег»")
        });
        assert!(landed);
        assert_eq!(plate(&scene), "E — сесть в котолёт");
        assert_ne!(edge(&frame(&mut scene)), inside);
    }

    #[test]
    fn finger_on_the_plate_opens_the_hatch_and_not_the_store_behind_it() {
        let mut scene = beside_the_hatch();
        scene.fit(scene.shape, Device::Touch);
        // Последний раз палец трогал доску склада.
        let board = scene.world.buildings.iter();
        let board = board.map(|building| building.cell).next().unwrap();
        let at = mur_glitch_core::body::center((board.x, board.y));
        let (left, top) = scene.corner();
        scene.put_finger(0, (at.x as i32 - left, at.y as i32 - top));
        scene.lift_finger(0);
        live(&mut scene, 0.5);
        assert_eq!(scene.takeable(), None);
        let ([x, y, wide, tall], _) = scene.plate().unwrap();
        scene.put_finger(1, (x + wide / 2, y + tall / 2));
        scene.lift_finger(1);
        live(&mut scene, 0.2);
        assert!(scene.indoors.is_some());
        assert_eq!(plate(&scene), "E — выйти из котолёта");
        assert_eq!(scene.takeable(), None);
    }
}
