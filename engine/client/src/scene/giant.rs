//! Большой Мур в кадре: сам великан, а над ним — имя, «z Z» во сне, «ШШШ!» и «БАМ!» (`_draw` из
//! scripts/entities/giant_cat.gd). Рисунок — engine/src/giant.rs, правила — engine/src/world/giant.rs.
use super::{folk, Scene};
use crate::{text, tr::Lang};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    cat::Outfit,
    catalog::Rgba,
    giant,
    math::Vec2,
    nap,
    world::Deed,
};

/// Ближе стольких точек к котику видно имя.
const NEAR: f64 = 90.;
/// Мур со всем, что над ним, не выходит за эту рамку (`GiantCat.DRAWN`).
const REACH: Rect = Rect::new(-90., -110., 180., 170.);
/// Низ букв над его головой и на сколько выше они, когда видно имя.
const TOP: i32 = -38;
const NAMED: i32 = 11;
/// Имя у котика ниже: голова Мура выше на столько.
const TALLER: f64 = 12.;
const RED: Rgba = Rgba::opaque(0xE83A3A);
const PAPER: Rgba = Rgba::rgb(1., 0.97, 0.9);
const BANG: Rgba = Rgba::rgb(1., 0.92, 0.55);
const BANG_INK: Rgba = Rgba::opaque(0x7A2418);
const SLEEP: Rgba = Rgba::rgb(0.85, 0.9, 1.);

impl Scene {
    /// Где стоит Мур, если E достанется ему.
    pub(super) fn giant_aimed(&self) -> Option<Vec2> {
        self.target().filter(|target| target.deed == Deed::Giant)?;
        Some(self.world.giant.as_ref()?.body.position)
    }

    /// Плашка: что сделает E у Большого Мура.
    pub(super) fn giant_words(&self) -> Option<String> {
        self.giant_aimed()?;
        let words = if !self.world.giant.as_ref()?.is_angry() {
            "E - погладить Большого Мура"
        } else if self.world.holds_treat() {
            "E - угостить Большого Мура: помириться"
        } else {
            "Мур сердится! Возьми вишню, яблоко или кокос - и E"
        };
        Some(words.into())
    }

    /// Мур в этом кадре и низ букв над его головой: рядом с котиком там ещё имя.
    fn giant_in(&self, frame: Rect) -> Option<(giant::Figure<'_>, i32)> {
        let hero = &self.world.hero;
        let figure = self.world.giant.as_ref()?.figure();
        let is_seen = !hero.indoors && REACH.moved(figure.at).intersects(frame);
        let is_near = hero.position.distance_to(figure.at) < NEAR;
        is_seen.then_some((figure, if is_near { TOP - NAMED } else { TOP }))
    }

    pub(super) fn draw_giant(&self, sketch: &mut Canvas, frame: Rect) {
        let Some((figure, low)) = self.giant_in(frame) else {
            return;
        };
        sketch.move_to(figure.at);
        giant::draw(sketch, &figure, &Outfit::of(self.world.land.biome));
        if low < TOP {
            let name = self.lang.shout(self.lang.text("Большой Мур"));
            sketch.aside(Vec2::new(0., -TALLER), |sketch| {
                folk::draw_name(sketch, &name);
            });
        }
        sketch.move_to(Vec2::default());
    }

    /// Его слова, сердечки и «z Z» — над блоками, которые он выбил из стены, и светлые даже ночью.
    pub(super) fn draw_giant_words(&self, sketch: &mut Canvas, frame: Rect) {
        let Some((figure, low)) = self.giant_in(frame) else {
            return;
        };
        sketch.move_to(figure.at);
        giant::hearts(sketch, &figure);
        if figure.naps {
            let age = figure.breath % 2.;
            for (right, up, side, fades) in [(14., 0., 5, 0.4), (20., 10., 6, 0.5)] {
                let at = Vec2::new(right, f64::from(low) - up - age * 6.);
                nap::draw_letter(sketch, at, side, SLEEP.alpha(1. - age * fades));
            }
        }
        let lang = self.lang;
        if figure.bangs {
            plate(
                sketch,
                lang,
                (figure.facing * 22, -12),
                "БАМ!",
                (BANG, BANG_INK),
            );
        }
        if figure.hisses {
            plate(sketch, lang, (0, low), "ШШШ!", (PAPER, RED));
        } else if figure.is_angry && (figure.breath * 3.) as i64 % 2 == 0 {
            sketch.aside(Vec2::new(0., low.into()), |sketch| {
                sketch.enlarged(2., |sketch| text::write(sketch, (-2, -7), "!", RED));
            });
        }
        sketch.move_to(Vec2::default());
    }
}

/// Слово на плашке на языке игрока: `middle` — его середина, `low` — низ букв.
pub(super) fn plate(
    sketch: &mut Canvas,
    lang: Lang,
    (middle, low): (i32, i32),
    words: &str,
    (paper, ink): (Rgba, Rgba),
) {
    let words = lang.text(words);
    let wide = text::width(words, 1) - 1;
    let (left, top) = (middle - wide / 2, low - 7);
    let area = [left - 3, top - 2, wide + 6, 11].map(|side| side as f32);
    let [x, y, w, h] = area;
    sketch.rect(Rect::new(x, y, w, h), paper);
    text::write_in(sketch, lang, (left, top), words, ink);
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            tests::{live, terrace},
            Press,
        },
        *,
    };
    use crate::{
        screen::{Device, STAGE},
        Action,
    };
    use mur_glitch_core::{catalog::Item, inventory::Stack};

    /// Котик на лугу у дома Большого Мура.
    fn visit() -> Scene {
        let mut scene = terrace();
        live(&mut scene, 0.1);
        let home = scene.world.giant.as_ref().unwrap().body.position;
        scene.world.hero.position = home.offset(-34., 9.);
        scene.camera = scene.aim();
        live(&mut scene, 0.1);
        scene
    }

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn said(scene: &Scene, words: &str) -> bool {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.original().contains(words))
    }

    fn press_e(scene: &mut Scene) {
        scene.step(|action| action == Action::Use, Press::default());
        scene.step(|_| false, Press::default());
    }

    /// Взмах по самому Муру.
    fn hit(scene: &mut Scene) {
        let at = scene.world.giant.as_ref().unwrap().body.position;
        let (left, top) = scene.corner();
        let press = Press {
            at: (at.x as i32 - left, at.y as i32 - top),
            main: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        scene.step(|_| false, Press::default());
    }

    fn drawn(scene: &Scene) -> usize {
        let mut sketch = Canvas::default();
        scene.draw_giant_words(&mut sketch, scene.frame());
        sketch.list.len()
    }

    #[test]
    fn a_giant_purrs_sulks_and_forgives_for_a_cherry() {
        let mut scene = visit();
        assert_eq!(plate(&scene), "E - погладить Большого Мура");
        scene.world.hero.hp = 50.;
        press_e(&mut scene);
        assert!(said(&scene, "+25 здоровья") && scene.world.hero.hp >= 75.);
        let hearts = drawn(&scene);
        assert!(hearts > 0);

        hit(&mut scene);
        assert!(said(&scene, "ШШШ! Большой Мур обиделся!"));
        assert!(drawn(&scene) > hearts, "над ним «ШШШ!»");
        assert!(
            plate(&scene).starts_with("Мур сердится!"),
            "{}",
            plate(&scene)
        );
        press_e(&mut scene);
        assert!(said(&scene, "Угости его"));

        scene.world.bag.selected = 1;
        scene.world.bag.slots[1] = Stack::new(Item::CHERRY, 1);
        assert_eq!(plate(&scene), "E - угостить Большого Мура: помириться");
        press_e(&mut scene);
        assert!(said(&scene, "Ням-ням!") && scene.world.bag.count_of(Item::CHERRY) == 0);
        assert!(!scene.world.giant.as_ref().unwrap().is_angry());
    }

    #[test]
    fn a_finger_on_a_giant_pets_him_and_never_hurts() {
        let mut scene = visit();
        scene.fit(STAGE, Device::Touch);
        let at = scene.world.giant.as_ref().unwrap().body.position;
        assert!(
            scene.world.aim_to_dig(at, false).is_none(),
            "мирного палец не бьёт"
        );
        let tap = scene.world.tap(at.offset(0., 18.), false);
        assert_eq!(tap, Some(mur_glitch_core::world::Tap::Use), "и по лапам");
        // Буква E стоит у его лап, а не на груди.
        let (_, (_, y)) = scene.marked().unwrap();
        assert!(y + scene.corner().1 >= at.y as i32 + 20);
    }

    #[test]
    fn every_word_over_a_giant_has_letters() {
        for words in ["Большой Мур", "ШШШ!", "БАМ!"] {
            let mut letters = words.chars().filter(|letter| !letter.is_whitespace());
            assert!(letters.all(text::knows), "{words}");
        }
    }
}
