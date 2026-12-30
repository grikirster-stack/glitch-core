//! Живность, которая у каждого экрана своя: козы у вершин Гор и странные существа — пыхтуны с надувашками
//! (scripts/entities/mountain_goats.gd и strange_folk.gd). Повадки и рисунок — engine/src/goats.rs и
//! engine/src/strange.rs.
use super::Scene;
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    goats::Goats,
    math::Vec2,
    sound::Cue,
    strange::Strange,
    world::GameWorld,
};

/// Коза и «Мее-у!» над ней не выходят за эту рамку.
const GOAT: Rect = Rect::new(-20., -34., 40., 36.);
const BLEAT: &str = "Мее-у!";
/// Верх букв над её ногами.
const TOP: i32 = -31;
const PAPER: Rgba = Rgba::rgb(1., 0.98, 0.9);
/// Длиннее этого их шаг не бывает. После заминки игры пыхтун за один шаг проваливался сквозь пол.
const STRIDE: f64 = 1. / 30.;

pub(super) struct Fauna {
    goats: Goats,
    strange: Strange,
}

impl Fauna {
    pub(super) fn new(world: &GameWorld) -> Self {
        // В каждый заход гости приходят по-своему.
        let luck = world.land.seed ^ world.clock.seconds.to_bits() as i64;
        Self {
            goats: Goats::new(world),
            strange: Strange::new(luck),
        }
    }

    fn step(&mut self, world: &GameWorld, hero: Option<Vec2>, dt: f64) -> Vec<Cue> {
        let parts = (dt / STRIDE).ceil().max(1.);
        let mut cues = Vec::new();
        for _ in 0..parts as usize {
            self.strange.step(world, hero, dt / parts);
            cues.append(&mut self.goats.step(world, hero, dt / parts));
        }
        cues
    }
}

impl Scene {
    /// Прошло столько секунд. `hero` — где котик, `None` — он спрятан над картой мастерской.
    pub(super) fn step_fauna(&mut self, hero: Option<Vec2>, dt: f64) {
        let mut bleats = self.fauna.step(&self.world, hero, dt);
        self.cues.append(&mut bleats);
    }

    pub(super) fn draw_goats(&self, sketch: &mut Canvas, frame: Rect) {
        for goat in &self.fauna.goats.list {
            let at = goat.at();
            if !GOAT.moved(at).intersects(frame) {
                continue;
            }
            sketch.move_to(at);
            goat.draw(sketch);
            if let Some(share) = goat.bleats() {
                let bleat = self.lang.text(BLEAT);
                let left = -text::width(bleat, 1) / 2;
                text::write_in(sketch, self.lang, (left, TOP), bleat, PAPER.alpha(share));
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// Те, кто вылезает или ныряет: их закрывает земля.
    pub(super) fn draw_burrowers(&self, behind: &mut Canvas) {
        self.fauna.strange.draw_under(behind);
    }

    pub(super) fn draw_strange(&self, sketch: &mut Canvas) {
        self.fauna.strange.draw(sketch);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{tests::terrace, Gallery},
        *,
    };
    use crate::{screen::Device, worlds};
    use mur_glitch_core::{
        cat::Look, godot::ConfigFile, profile::Profile, sound::Sound, terrain::Biome,
    };
    use std::rc::Rc;

    fn live(scene: &mut Scene, seconds: f64) {
        let frames = (seconds * 60.) as usize;
        (0..frames).for_each(|_| scene.step_effects(1. / 60.));
    }

    /// Сколько команд рисует это в кадре.
    fn count(draw: impl FnOnce(&mut Canvas)) -> usize {
        let mut sketch = Canvas::default();
        draw(&mut sketch);
        sketch.list.len()
    }

    #[test]
    fn a_goat_bleats_at_the_cat_and_hops_away() {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let world = GameWorld::new(31337, Biome::Mountains, player);
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), None);
        let goat = scene.fauna.goats.list[0].at();
        let hero = goat.offset(-30., -12.);
        scene.world.hero.teleport(hero);
        scene.camera = scene.aim();
        let goats = |scene: &Scene| count(|sketch| scene.draw_goats(sketch, scene.frame()));
        let silent = goats(&scene);
        assert!(silent > 0);
        scene.step_effects(1. / 60.);
        assert!(goats(&scene) > silent, "над козой — «Мее-у!»");
        assert!(scene.cues.iter().any(|cue| cue.sound == Sound::CatMeow));
        live(&mut scene, 1.);
        let goat = &scene.fauna.goats.list[0];
        assert!(goat.at().x > hero.x + 40., "коза скачет прочь");
        assert!(BLEAT.chars().all(text::knows));
    }

    #[test]
    fn a_puffer_rises_from_under_the_ground_and_dives_back() {
        let mut scene = terrace();
        let under = |scene: &Scene| count(|behind| scene.draw_burrowers(behind));
        let above = |scene: &Scene| count(|sketch| scene.draw_strange(sketch));
        live(&mut scene, 0.1);
        assert_eq!((under(&scene), above(&scene)), (0, 0));
        scene.fauna.strange.hurry();
        live(&mut scene, 0.4);
        assert!(under(&scene) > 0, "его ещё закрывает земля");
        live(&mut scene, 1.);
        assert_eq!(under(&scene), 0);
        assert!(above(&scene) > 0, "вылез и смотрит");
        // Игра запнулась на четверть секунды, а он всё там же.
        let stands = scene.fauna.strange.beings[0].at;
        scene.step_effects(0.25);
        assert_eq!(scene.fauna.strange.beings[0].at, stands);
        scene.world.hero.position = stands;
        live(&mut scene, 2.5);
        assert_eq!((under(&scene), above(&scene)), (0, 0), "испугался");
    }
}
