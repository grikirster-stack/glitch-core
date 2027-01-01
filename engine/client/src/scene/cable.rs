//! Канатка в кадре: канаты, гондолы и что с ними сделают клавиши.
use super::{words, Scene};
use mur_glitch_core::{
    art::SIZE,
    canvas::{self, Rect},
    machines::Plate,
    math::Vec2,
    street::{self, CabinLook},
    world::{Cabin, Lift},
};

/// Гондолу видно и немного за краем кадра.
const MARGIN: f32 = 3. * SIZE as f32;

impl Scene {
    /// Канаты и гондолы на них. Котик стоит внутри, а не перед ними.
    pub(super) fn draw_cable(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        sketch.move_to(Vec2::default());
        for (from, to) in self.world.cable.ropes() {
            street::rope(sketch, from, to);
        }
        for cabin in self.cabins(frame) {
            let look = CabinLook {
                is_automatic: self.world.is_automatic(cabin),
                is_moving: cabin.is_moving,
                load: cabin.load(),
            };
            sketch.move_to(cabin.floor().rounded());
            street::cabin(sketch, look);
        }
    }

    /// Передние стенки гондол — поверх седока, а над канатом табличка: что везёт и сколько.
    pub(super) fn draw_cabin_fronts(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        for cabin in self.cabins(frame) {
            sketch.move_to(cabin.floor().rounded());
            street::cabin_front(sketch);
            let first = cabin.cargo().next();
            if let Some(plate) = first.and_then(|first| Plate::cargo(first.item, cabin.load())) {
                plate.draw(sketch, self.gallery.album.icon(plate.item), 0.);
            }
        }
    }

    fn cabins(&self, frame: Rect) -> impl Iterator<Item = &Cabin> {
        let seen = frame.grow(MARGIN);
        let cabins = self.world.cable.cabins.iter();
        cabins.filter(move |cabin| {
            let Vec2 { x, y } = cabin.floor();
            seen.contains(x, y)
        })
    }

    /// Гондола рядом или та, в которой котик едет: что с ней сделает E. `true` — на телефоне
    /// это ещё и кнопка.
    pub(super) fn cabin_words(&self) -> Option<(&'static str, bool)> {
        let cabin = self.world.cabin_at_hand()?;
        let rides = self.world.hero.ride.is_some();
        let touch = self.by_touch();
        let words = match (rides, cabin.is_moving) {
            (false, false) => "Гондола. E - сесть",
            (false, true) => "Гондола едет, подожди её у опоры",
            (true, false) if touch => "E - выйти, прыжок - выпрыгнуть",
            (true, false) => "E - выйти, пробел - выпрыгнуть",
            (true, true) if touch => "Гондола едет. Прыжок - выпрыгнуть",
            (true, true) => "Гондола едет. Пробел - выпрыгнуть",
        };
        Some((words, !cabin.is_moving))
    }

    /// Что за шаг вышло с канаткой. Как ездить, говорим один раз.
    pub(super) fn hear_lift(&mut self) {
        let Some(lift) = self.world.lift else { return };
        let knows = lift == Lift::Boarded && std::mem::replace(&mut self.has_ridden, true);
        // В главе кампании о подъёмнике говорит рассказчик: второй раз то же самое ни к чему.
        let is_told = self.world.is_story()
            && matches!(lift, Lift::Boarded | Lift::Roped(..) | Lift::Hung(_));
        if !knows && !is_told {
            self.say(&words::cable::lift(lift, self.world.hero.ride.is_some()));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{super::Press, *};
    use crate::{screen::Device, worlds, Action};
    use mur_glitch_core::{
        body::cell_of, canvas::Draw, cat::Look, godot::ConfigFile, profile::Profile,
        terrain::Biome, world::GameWorld,
    };
    use std::rc::Rc;

    /// Котик стоит у гондолы на площади Города котиков.
    fn beside_the_cabin() -> Scene {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let world = GameWorld::new(31337, Biome::City, player);
        let place = cell_of(world.cable.cabins[0].seat());
        let gallery = Rc::new(super::super::Gallery::new());
        Scene::new(gallery, world, Look(0), Some(place))
    }

    fn plate(scene: &Scene) -> String {
        scene.plate_words().unwrap().0.join("\n")
    }

    #[test]
    fn plate_leads_into_the_cabin_and_out_of_it() {
        let mut scene = beside_the_cabin();
        assert_eq!(plate(&scene), "Гондола. E - сесть");
        let press = |scene: &mut Scene, key: Action| {
            scene.step(|action| action == key, Press::default());
            let ride = scene.world.hero.ride;
            scene.step(|_| false, Press::default());
            ride
        };
        assert!(press(&mut scene, Action::Use).is_some());
        assert_eq!(plate(&scene), "E - выйти, пробел - выпрыгнуть");
        assert!(scene
            .visible_notes()
            .any(|s| s == "Едет до конца каната, встаёт у площадок"));
        assert_eq!(press(&mut scene, Action::Use), None);
        press(&mut scene, Action::Use);
        while !scene.world.cable.cabins[0].is_moving {
            scene.step(|_| false, Press::default());
        }
        assert_eq!(plate(&scene), "Гондола едет. Пробел - выпрыгнуть");
        assert!(press(&mut scene, Action::Use).is_some(), "на ходу не выйти");
        assert!(scene
            .visible_notes()
            .any(|s| s == "Гондола едет, выйти можно у опоры"));
        assert_eq!(press(&mut scene, Action::Jump), None);
    }

    #[test]
    fn rider_is_inside_and_not_in_front() {
        let mut scene = beside_the_cabin();
        scene.step(|action| action == Action::Use, Press::default());
        scene.settle();
        // Жёлтая табличка на дверце — на груди у котика.
        let badge = scene.world.cable.cabins[0].floor().offset(0., -7.);
        let covers = |draw: &&Draw| match draw {
            Draw::Rect(rect, _) => rect.contains(badge.x, badge.y),
            _ => false,
        };
        let top = scene.sketch.list.iter().rfind(covers).unwrap();
        assert_eq!(top.bounds(), Rect::new(badge.x - 3., badge.y - 1., 6., 2.));
    }
}
