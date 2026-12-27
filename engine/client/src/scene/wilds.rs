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
            (true, true) => "Поставь фонарь: червь боится света",
            (false, false) => "Червь кусается: ЛКМ по нему - бить. Или отойди!",
            (false, true) => "Тапай по червю или отойди от него",
        })
    }

    /// Рядом дикий червь, а в лапе лакомство.
    pub(super) fn treat_words(&self) -> Option<String> {
        self.target().filter(|target| target.deed == Deed::Treat)?;
        let hearts = self.world.wilds[self.world.wild_at_hand()?].hearts;
        Some(format!(
            "E - угостить червя: сердечек {hearts} из {PET_HEARTS}"
        ))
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
