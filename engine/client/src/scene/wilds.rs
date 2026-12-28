//! Дикий червь на экране: чем от него спастись, как угостить и как его нарисовать.
use super::Scene;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::{balance::PET_HEARTS, Item},
    math::Vec2,
    world::{Deed, Wild},
    worm::{self, Breed},
};

/// Червя, который ползёт к котику, плашка замечает за столько точек (`HUD.WORM_HINT_REACH`). Ближе `CLOSE`
/// он важнее всего, что под клавишей E.
const FAR: f64 = 160.;
const CLOSE: f64 = 56.;
/// Тело тянется от головы на столько точек.
const LONG: f32 = 90.;

impl Scene {
    /// Червь ползёт к котику или кусает: чем спастись.
    pub(super) fn escape_words(&self) -> Option<&'static str> {
        let gap = self.world.worm_threat().filter(|&gap| gap <= FAR)?;
        let deed = self.target().map(|target| target.deed);
        let is_idle = deed.is_none_or(|deed| deed == Deed::Pick);
        if deed == Some(Deed::Treat) || gap > CLOSE && !is_idle {
            return None;
        }
        let has_lamp = self.world.bag.count_of(Item::LAMP) > 0;
        Some(match (has_lamp, self.by_touch()) {
            (true, false) => "Червь боится света: возьми фонарь, ПКМ - поставить",
            (true, true) => "Поставь фонарь · червь боится света",
            (false, false) => "Червь кусается: ЛКМ по нему - бить. Или отойди!",
            (false, true) => "Тапай по червю · или отойди от него",
        })
    }

    /// Червь, которого угостит E.
    fn guest(&self) -> Option<&Wild> {
        self.target().filter(|target| target.deed == Deed::Treat)?;
        Some(&self.world.wilds[self.world.wild_at_hand()?])
    }

    /// Рядом дикий червь, а в лапе лакомство.
    pub(super) fn treat_words(&self) -> Option<String> {
        let hearts = self.guest()?.hearts;
        Some(format!(
            "E - угостить червя: сердечек {hearts} из {PET_HEARTS}"
        ))
    }

    /// Буква E едет над его головой, выше сердечек: где голова и на сколько точек выше буква.
    pub(super) fn over_guest(&self) -> Option<(Vec2, i32)> {
        let worm = self.guest()?;
        let up = if worm.hearts > 0 { 39 } else { 27 };
        Some((worm.position.rounded(), up))
    }

    fn wilds_in(&self, frame: Rect) -> impl Iterator<Item = &Wild> {
        let near = frame.grow(LONG);
        let wilds = self.world.wilds.iter();
        wilds.filter(move |worm| near.contains(worm.position.x, worm.position.y))
    }

    pub(super) fn draw_wilds(&self, sketch: &mut Canvas, frame: Rect) {
        let breed = Breed::of(self.world.land.biome);
        for worm in self.wilds_in(frame) {
            sketch.move_to(worm.position);
            worm::draw(sketch, &worm.figure(), &breed);
        }
        sketch.move_to(Vec2::default());
    }

    /// Пятнышки на колечках светятся в темноте.
    pub(super) fn draw_wild_spots(&self, sketch: &mut Canvas, frame: Rect) {
        let breed = Breed::of(self.world.land.biome);
        for worm in self.wilds_in(frame) {
            sketch.move_to(worm.position);
            worm::spots(sketch, &worm.figure(), &breed);
        }
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            crew::tests::{at, look, material_of, yard},
            light::Material,
        },
        screen::Device,
        Action,
    };
    use mur_glitch_core::{
        catalog::{Machine, Tile},
        inventory::Stack,
        world::wild::Doing,
    };

    /// Котик в небе, а в стольких точках справа от него охотится червь.
    fn meet(right: f64) -> Scene {
        let mut scene = yard(&[]);
        assert!(scene.world.send_wild(0, Some(3)));
        scene.world.said.clear();
        move_worm(&mut scene, right);
        scene
    }

    fn move_worm(scene: &mut Scene, right: f64) {
        let at = scene.world.hero.position.offset(right, 0.);
        let worm = &mut scene.world.wilds[0];
        (worm.position, worm.doing) = (at, Doing::Hunts);
    }

    fn words(scene: &Scene) -> Option<String> {
        scene.plate_words().map(|(lines, _)| lines.join("; "))
    }

    #[test]
    fn the_plate_tells_how_to_escape_a_hunting_worm() {
        let mut scene = meet(100.);
        scene.world.bag.slots.fill(Stack::EMPTY);
        let hit = "Червь кусается: ЛКМ по нему - бить. Или отойди!";
        assert_eq!(words(&scene).as_deref(), Some(hit));
        scene.fit(scene.shape, Device::Touch);
        let hit = "Тапай по червю · или отойди от него";
        assert_eq!(words(&scene).as_deref(), Some(hit));
        // Фонарь и в глубине рюкзака надёжнее когтей.
        scene.world.bag.slots[12] = Stack::new(Item::LAMP, 1);
        let lamp = "Поставь фонарь · червь боится света";
        assert_eq!(words(&scene).as_deref(), Some(lamp));
        scene.fit(scene.shape, Device::Keys);
        let lamp = "Червь боится света: возьми фонарь, ПКМ - поставить";
        assert_eq!(words(&scene).as_deref(), Some(lamp));

        move_worm(&mut scene, 170.);
        assert_eq!(words(&scene), None);
        move_worm(&mut scene, 100.);
        scene.world.wilds[0].doing = Doing::Wanders;
        assert_eq!(words(&scene), None, "гуляет, а не охотится");
        move_worm(&mut scene, 100.);
        let cell = at(1);
        let light = Tile::LIGHT_CRYSTAL.0;
        scene.world.set_tile(cell.x, cell.y - 1, light);
        assert_eq!(words(&scene), None, "котик уже в свету");
    }

    #[test]
    fn a_near_worm_outshouts_the_chest_and_a_far_one_does_not() {
        let mut scene = yard(&[(Machine::Chest, 1)]);
        assert!(scene.world.send_wild(0, Some(3)));
        let shouts = |scene: &mut Scene, right: f64| {
            move_worm(scene, right);
            words(scene).is_some_and(|words| words.starts_with("Червь"))
        };
        assert_eq!(
            [100., 50.].map(|right| shouts(&mut scene, right)),
            [false, true]
        );
    }

    #[test]
    fn a_treat_in_the_paw_makes_the_key_feed_the_worm() {
        let mut scene = meet(40.);
        scene.world.bag.slots[0] = Stack::new(Item::CHERRY, 3);
        assert_eq!(
            words(&scene).unwrap(),
            "E - угостить червя: сердечек 0 из 3"
        );
        let letter = |scene: &Scene| scene.marked().unwrap().1 .1;
        let low = letter(&scene);
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert_eq!(scene.world.wilds[0].hearts, 1);
        assert_eq!(scene.world.bag.count_of(Item::CHERRY), 2);
        assert!(words(&scene).unwrap().ends_with("сердечек 1 из 3"));
        assert!(letter(&scene) < low - 6, "буква уступила место сердечку");
        let notes = scene.notes.notes();
        assert!(notes.iter().any(|note| note.text.starts_with("Ням!")));

        // Сердечко видно над головой червя.
        let mut sketch = Canvas::default();
        let frame = scene.frame();
        scene.draw_wilds(&mut sketch, frame);
        let with_heart = sketch.list.len();
        scene.world.wilds[0].hearts = 0;
        sketch.clear();
        scene.draw_wilds(&mut sketch, frame);
        assert_eq!(with_heart - sketch.list.len(), 6);
    }

    #[test]
    fn night_dims_the_worm_but_not_his_spots() {
        let mut scene = meet(100.);
        scene.settle();
        let material = |draw: fn(&Scene, &mut Canvas, Rect)| {
            let mut sketch = Canvas::default();
            draw(&scene, &mut sketch, scene.frame());
            material_of(&scene, &sketch.list)
        };
        assert!(material(Scene::draw_wilds) == Material::Plain);
        assert!(material(Scene::draw_wild_spots) == Material::Lit);
    }

    #[test]
    fn worms_beyond_the_screen_are_not_drawn() {
        let mut scene = meet(100.);
        let drawn = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_wilds(&mut sketch, scene.frame());
            scene.draw_wild_spots(&mut sketch, scene.frame());
            sketch.list.len()
        };
        assert!(drawn(&scene) > 30);
        move_worm(&mut scene, 1500.);
        assert_eq!(drawn(&scene), 0);
    }
}
