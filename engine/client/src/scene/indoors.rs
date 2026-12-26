//! Комната на экране: домик или кабина котолёта поверх мира, хозяин и слова о том, что сделает E.
//! Правила — engine/src/world/indoors.rs, рисунки — engine/src/interior.rs и engine/src/cabin.rs.
use super::{light::Material, Scene};
use mur_glitch_core::{
    cabin::{Flash, Interior},
    interior::Home,
    math::Vec2,
    room::{Room, Thing},
    world::{Deed, GameWorld},
};

/// Мира за стенами комнаты не видно.
pub(super) const BACKDROP: [u8; 4] = [0x12, 0x0c, 0x16, 0xff];

/// Комната, в которой котик, вместе с вещами, которые ещё отзываются на лапу.
pub(super) enum Indoors {
    Cabin(Interior, Vec<Flash>),
    Home(Box<Home>),
}

impl Indoors {
    fn new(world: &GameWorld, room: &Room) -> Self {
        match world.visited() {
            Some(house) => Self::Home(Box::new(Home::new(house, world.land.biome, room))),
            None => Self::Cabin(Interior::new(room), Vec::new()),
        }
    }

    fn step(&mut self) {
        match self {
            Self::Cabin(_, flashes) => flashes.retain_mut(Flash::step),
            Self::Home(home) => home.step(),
        }
    }

    fn touch(&mut self, room: &Room, thing: &Thing, works: bool) {
        match self {
            Self::Cabin(_, flashes) => flashes.extend(Flash::new(room, thing)),
            Self::Home(home) => home.touch(thing, works),
        }
    }
}

impl Scene {
    /// Котик вошёл, вышел или тронул вещь. За порогом другая карта, и камера встаёт на место сразу.
    pub(super) fn step_room(&mut self) {
        let room = self.world.room();
        if room.is_some() != self.indoors.is_some() {
            self.indoors = room.map(|room| Indoors::new(&self.world, room));
            self.camera = self.aim();
        }
        let (Some(room), Some(indoors)) = (self.world.room(), &mut self.indoors) else {
            return;
        };
        indoors.step();
        if let Some((thing, works)) = self.world.handled {
            self.touched = true;
            indoors.touch(room, &thing, works);
        }
    }

    /// Кадр в комнате: стены, вещи, хозяин и котик. `false` — он на улице.
    pub(super) fn settle_room(&mut self) -> bool {
        let (Some(room), Some(indoors)) = (self.world.room(), &self.indoors) else {
            return false;
        };
        let mut sketch = std::mem::take(&mut self.sketch);
        sketch.clear();
        sketch.move_to(room.corner);
        match indoors {
            Indoors::Cabin(interior, flashes) => {
                interior.draw(&mut sketch, &self.world.dials(), flashes);
            }
            Indoors::Home(home) => home.draw(&mut sketch, &self.world.clock, &self.gallery.album),
        }
        sketch.move_to(Vec2::default());
        let frame = self.frame();
        self.draw_folk(&mut sketch, frame);
        self.draw_hero(&mut sketch);
        let plain = sketch.list.len();
        self.draw_speech(&mut sketch, frame);
        let lit = sketch.list.len();
        self.seams = vec![(plain, Material::Plain), (lit, Material::Lit)];
        self.sketch = sketch;
        true
    }

    /// Дверь рядом, а внутри — вещь, лесенка или выход: что с ними сделает E.
    pub(super) fn room_words(&self) -> Option<String> {
        const LADDER: &str = "W / S";
        let words = if self.indoors.is_some() {
            self.world.room_words()?
        } else if self.target()?.deed == Deed::Enter {
            self.world.door_words()
        } else {
            return None;
        };
        Some(if self.by_touch() && words.starts_with(LADDER) {
            words.replace(LADDER, "Джойстик вверх и вниз")
        } else {
            words.replace("[E]", "E")
        })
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
