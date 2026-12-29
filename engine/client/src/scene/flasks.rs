//! Склянки, чары и голос смеси на экране: что о них говорят плашка и лента, как летит склянка и какое
//! слово всплывает над головой. Правила — engine/src/world/flask.rs, spell.rs и voice.rs, рисунки —
//! engine/src/flask.rs и engine/src/shout.rs.
use super::{words::flasks as words, Scene};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::{Item, Place, Throw},
    flask,
    hero::Voice,
    math::Vec2,
    world::Omen,
};

/// Склянка с пробкой не выходит за свою точку дальше.
const TALL: f32 = 8.;
/// Рык встряхивает кадр на столько секунд, чих — слабее (`TrexRoar.SHAKE`, `MixSneeze.SHAKE`), а
/// друг дальше стольких точек — никак.
const ROAR_SHAKE: f64 = 0.14;
const SNEEZE_SHAKE: f64 = 0.08;
const SHAKE_REACH: f64 = 160.;

impl Scene {
    fn held(&self) -> Item {
        self.world.bag.selected_stack().item
    }

    /// В лапе склянка: полную бросают, пустую наполняют.
    pub(super) fn flask_words(&self) -> Option<String> {
        let (held, touch) = (self.held(), self.by_touch());
        match self.world.catalog.item(held).place {
            Place::Throw(Throw::Flask) => Some(words::throw(held.flask_potion().is_some(), touch)),
            Place::Flask => Some(words::fill(touch).into()),
            _ => None,
        }
    }

    /// Зельем показали на кота: речь о броске, даже у самой двери. У пальца прицела нет, он остался там,
    /// где тапнули в прошлый раз.
    pub(super) fn prank_words(&self) -> Option<String> {
        let aims = !self.by_touch() && self.held().flask_potion().is_some();
        let aims = aims && self.world.is_cat_aimed(self.aimed());
        aims.then(|| words::throw(true, false))
    }

    /// Котик заколдован: что сделать, чтобы снова стать собой.
    pub(super) fn curse_words(&self) -> Option<String> {
        let rock = self.world.hero.shape.curse?;
        Some(words::cure(&self.world, rock, self.by_touch()))
    }

    /// Показывают ли прямо на то, что сделает клавиша E.
    pub(super) fn points_at_target(&self) -> bool {
        let aim = self.world.aim_cell(self.aimed());
        let target = self.target().is_some_and(|target| target.cell == aim);
        target || self.pointed().is_some()
    }

    /// Первая полная склянка: зачем котику вода в ней.
    pub(super) fn hear_flask(&mut self) {
        if self.has_used(Item::FLASK) && !std::mem::replace(&mut self.has_filled, true) {
            self.say(&words::filled());
        }
    }

    /// Что сделает клавиша Q.
    pub(super) fn pulse_name(&self) -> &'static str {
        let hero = &self.world.hero;
        match hero.voice() {
            _ if hero.is_bird() => "плюх",
            Some(Voice::Roar) => "рык",
            Some(Voice::Fire | Voice::Ice) => "чих",
            None => "импульс",
        }
    }

    /// На сколько секунд кадр встряхнул голос котика.
    pub(super) fn voice_shake(&self) -> f64 {
        let ears = self.world.hero.position;
        let shakes = self.world.omens.iter().map(|omen| match *omen {
            Omen::Voiced {
                at,
                voice,
                by_hero: true,
                ..
            } if at.distance_to(ears) <= SHAKE_REACH => match voice {
                Voice::Roar => ROAR_SHAKE,
                Voice::Fire | Voice::Ice => SNEEZE_SHAKE,
            },
            _ => 0.,
        });
        shakes.fold(0., f64::max)
    }

    /// Склянки в полёте.
    pub(super) fn draw_flasks(&self, sketch: &mut Canvas, frame: Rect) {
        let near = frame.grow(TALL);
        for flask in &self.world.flasks {
            let at = flask.position;
            if near.contains(at.x, at.y) {
                let liquid = flask::liquid(&self.world.catalog, flask.potion);
                flask::draw(sketch, at, flask.spin, liquid);
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// «РРРЫ!» и «АПЧХИ!» над головой, буквы обведены.
    pub(super) fn draw_voices(&self, sketch: &mut Canvas) {
        let lang = self.lang;
        for shout in &self.sparks.shouts {
            let word = shout.word();
            let said = lang.text(word.text);
            sketch.move_to(shout.at);
            let left = -text::width(said, 1) / 2;
            let top = -(word.up.round() as i32) - 7;
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                text::write_in(sketch, lang, (left + dx, top + dy), said, word.edge);
            }
            text::write_in(sketch, lang, (left, top), said, word.color);
        }
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            tests::{live, pier, terrace},
            Press,
        },
        Action,
    };
    use mur_glitch_core::{art::SIZE, catalog::Form, inventory::Stack, world::cure_name};

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn said(scene: &Scene, words: &str) -> bool {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.original().contains(words))
    }

    fn hold(scene: &mut Scene, item: Item) {
        scene.world.bag.selected = 0;
        scene.world.bag.slots[0] = Stack::new(item, 5);
    }

    /// Правая кнопка в этой точке мира, один раз.
    fn press(scene: &mut Scene, to: Vec2) {
        let (left, top) = scene.corner();
        let press = Press {
            at: (to.x as i32 - left, to.y as i32 - top),
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        scene.step(|_| false, Press::default());
    }

    fn cell(x: i32, y: i32) -> Vec2 {
        let middle = |cell: i32| f64::from(cell * SIZE + SIZE / 2);
        Vec2::new(middle(x), middle(y))
    }

    #[test]
    fn a_flask_tells_how_to_fill_it_and_where_to_throw() {
        let (mut scene, _) = pier(4.);
        hold(&mut scene, Item::FLASK);
        scene.world.hero.position.x -= 48.;
        live(&mut scene, 0.1);
        assert_eq!(plate(&scene), "ПКМ по воде — набрать склянку");
        press(&mut scene, cell(99, 14));
        assert!(said(&scene, "Склянку наполняют водой: наведи на воду"));
        scene.world.hero.position.x += 48.;
        live(&mut scene, 0.5);
        press(&mut scene, cell(104, 14));
        assert_eq!(scene.world.bag.count_of(Item::FLASK_WATER), 1);
        assert!(said(&scene, "2 клетки застынут камнем"));

        scene.world.hero.position.x -= 48.;
        hold(&mut scene, Item::FLASK_WATER);
        live(&mut scene, 0.5);
        let throws = "ПКМ — бросить склянку: разобьётся, вода остудит лаву";
        assert_eq!(plate(&scene), throws);
        let drawn = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_flasks(&mut sketch, scene.frame());
            sketch.list.into_iter().map(|draw| draw.bounds())
        };
        let sky = scene.world.hero.position.offset(-60., -80.);
        press(&mut scene, sky);
        assert_eq!(scene.world.flasks.len(), 1);
        let around = Rect::new(-TALL, -TALL, TALL * 2., TALL * 2.);
        let around = around.moved(scene.world.flasks[0].position);
        assert!(drawn(&scene).len() > 0 && drawn(&scene).all(|part| around.encloses(part)));
        assert!(!said(&scene, "не работает"));
        live(&mut scene, 3.1);
        assert_eq!((scene.world.flasks.len(), drawn(&scene).len()), (0, 0));
    }

    #[test]
    fn a_cursed_cat_reads_how_to_become_itself_again() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        let aside = scene.world.hero.position.offset(100., -100.);
        assert!(scene.world.douse(Form::Penguin, "Пушок"));
        let rock = scene.world.hero.shape.curse.unwrap();
        let dig = format!(
            "Чтобы расколдоваться, накопай: {} 0/3 · 90 с",
            cure_name(rock)
        );
        assert_eq!(plate(&scene), dig);
        assert_eq!(scene.goals().first(), Some(&Item::CURE_CANDY));
        scene.world.bag.slots[1] = Stack::new(rock, 3);
        let make = "Открой рюкзак и сделай «Расколдунчик»! · 90 с";
        assert_eq!(plate(&scene), make);
        hold(&mut scene, Item::CURE_CANDY);
        scene.world.bag.selected = 1;
        let take = "Возьми «Расколдунчик» в лапу и съешь! · 90 с";
        assert_eq!(plate(&scene), take);
        scene.world.bag.selected = 0;
        let eat = "ПКМ — съесть «Расколдунчик» и стать котиком";
        assert_eq!(plate(&scene), eat);
        press(&mut scene, aside);
        assert!(!scene.world.hero.is_transformed());
        assert!(!scene.goals().contains(&Item::CURE_CANDY));
        assert!(said(&scene, "Чары рассеялись") && !said(&scene, "не работает"));
    }

    #[test]
    fn a_blend_with_a_voice_shouts_a_word_and_shakes_the_frame() {
        let words = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_voices(&mut sketch);
            sketch.list.len()
        };
        for (head, name) in [(Form::Lizard, "рык"), (Form::Penguin, "чих")] {
            for tired in [false, true] {
                let mut scene = terrace();
                scene.less_glitch = tired;
                live(&mut scene, 0.2);
                assert_eq!(scene.pulse_name(), "импульс");
                scene.world.rig_mix(Some(0));
                assert!(scene.world.douse(head, "") && scene.world.douse(Form::Mouse, ""));
                assert_eq!(scene.pulse_name(), name);
                scene.choose(Action::Pulse);
                scene.step(|_| false, Press::default());
                assert_eq!(scene.shake > 0., !tired);
                assert!(words(&scene) > 100, "буквы с обводкой");
                live(&mut scene, 1.);
                assert_eq!((words(&scene), scene.shake), (0, 0.));
            }
        }
    }
}
