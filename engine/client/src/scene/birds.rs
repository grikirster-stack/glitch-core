//! Ночные птицы и котик-птичка на экране: слова о них, подсказки и рисунок. Правила —
//! engine/src/world/birds.rs и engine/src/hero/bird.rs, сам рисунок — engine/src/bird.rs.
use super::{words::birds as words, Scene};
use crate::render::Canvas;
use mur_glitch_core::{
    bird::{self, Plumage},
    canvas::{self, Rect},
    catalog::{Form, Item, Place, Rgba},
    hero,
    math::{round, sin, Vec2},
    shadow, splash,
    terrain::{Biome, Lands},
    world::{Flight, Omen},
};

/// Птица не выходит дальше за свою точку.
const WINGS: f32 = 12.;
/// Котик-птичка вдвое крупнее ночной птицы — ростом с себя (`BIRD_ZOOM`).
const ZOOM: f64 = 2.;
/// Клякса с брызгами не выходит дальше за свою точку.
const SPLAT: f32 = 32.;
/// Взмахов в секунду, в радианах.
const BEAT: f64 = 12.;

impl Scene {
    /// Что сказать о птицах и пере после этого шага.
    pub(super) fn bird_news(&self) -> Vec<String> {
        let (world, touch) = (&self.world, self.by_touch());
        let mut news = Vec::new();
        let mine = world.seated();
        for omen in &world.omens {
            let teaches = match *omen {
                Omen::Flock => {
                    news.push(words::FLOCK.into());
                    false
                }
                Omen::Downed {
                    elytra, teach, by, ..
                } if by == mine => {
                    let words = if elytra { words::WINGS } else { words::FEATHER };
                    news.push(words.into());
                    teach
                }
                Omen::Netted { teach, by, .. } if by == mine => {
                    news.push(words::netted(world.land.biome));
                    teach
                }
                _ => false,
            };
            news.extend(teaches.then(|| words::how(touch).into()));
        }
        let plume = world.hero.feats.plume;
        news.extend(plume.map(|plume| words::plume(plume, self.device).into()));
        news
    }

    /// В птичьем альбоме новая птица.
    pub(super) fn tell_of_album(&mut self) {
        let (album, land) = (self.world.album, self.world.land.biome);
        let (name, known, all) = (bird::name(land), album.count(), Biome::ALL.len());
        self.announce(format!(
            "В птичьем альбоме новая птичка: {name}, {known} из {all}"
        ));
        if album.is_full() {
            self.announce(words::ALBUM.into());
        }
    }

    /// Пока котик птичка, плашка считает секунды: двери и вещи молчат.
    pub(super) fn feather_words(&self) -> Option<String> {
        let hero = &self.world.hero;
        let left = hero.bird.ceil();
        let words = || format!("Ты птичка — лети! Ещё {left} с");
        hero.is_bird().then(words)
    }

    /// В лапе перо или сачок.
    pub(super) fn plumage_words(&self) -> Option<&'static str> {
        let held = self.world.bag.selected_stack().item;
        let place = self.world.catalog.item(held).place;
        if place == Place::Wave(Form::Bird) {
            Some(words::wave(self.by_touch()))
        } else {
            (held == Item::NET).then(|| words::net(self.by_touch()))
        }
    }

    /// Птицы не темнеют ночью, как и радужный кот.
    pub(super) fn draw_birds(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let plumage = Plumage::of(self.world.land.biome);
        let near = frame.grow(WINGS);
        for bird in &self.world.birds {
            if near.contains(bird.position.x, bird.position.y) {
                let pose = bird::Pose {
                    facing: bird.facing,
                    flap: bird.flap,
                    dives: bird.flight == Flight::Swoop,
                    hurt: bird.hurt > 0.,
                };
                plumage.draw(sketch, bird.position, &pose, 1.);
            }
        }
    }

    /// «Плюх»: капли и кляксы. Они поверх котиков, построек и лучей, и темнота их не гасит.
    pub(super) fn draw_splash(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let near = frame.grow(SPLAT);
        let is_near = |at: Vec2| near.contains(at.x, at.y);
        for at in self.world.blobs().filter(|&at| is_near(at)) {
            splash::draw_blob(sketch, at);
        }
        for blot in self.world.blots().filter(|blot| is_near(blot.at)) {
            blot.draw(sketch);
        }
    }

    /// Рисуют ли сейчас птичку вместо котика. Перед концом рисунок мигает.
    pub(super) fn is_plumed(&self) -> bool {
        let hero = &self.world.hero;
        hero.is_bird() && !hero.blinks() && self.editor_camera().is_none()
    }

    /// Котик-птичка. Перья светятся и ночью не темнеют, в отличие от контура.
    pub(super) fn draw_plumed_hero(&self, sketch: &mut canvas::Canvas) {
        let (world, hero) = (&self.world, &self.world.hero);
        let feet = hero.position.offset(0., hero::SIZE.y() * 0.5);
        shadow::draw(sketch, &self.space(), feet, false, shadow::CAT);
        let mut plumage = Plumage::of_cat(world.land.biome, self.look.fur());
        let (night, edge) = (self.sky.hour().ambient, plumage.edge);
        plumage.edge = Rgba {
            r: edge.r * night.r,
            g: edge.g * night.g,
            b: edge.b * night.b,
            ..edge
        };
        let flap = world.clock.seconds * BEAT;
        let hover = f64::from(round(sin(flap * 0.5) * 1.5)) - 2.;
        let pose = bird::Pose {
            facing: hero.facing,
            flap,
            dives: hero.tuck > 0.,
            hurt: self.gait.mood().hurt > 0.,
        };
        let at = hero.position.offset(0., hover);
        plumage.draw(sketch, at, &pose, ZOOM);
    }

    /// Полоска альбома в карточке пера: знакомые птицы — в своих цветах, остальные — силуэтом.
    /// `cell` — сторона клетки, `zoom` — во сколько раз птица крупнее своих точек.
    pub(super) fn draw_album(
        &self,
        canvas: &mut Canvas,
        (x, y): (i32, i32),
        (cell, zoom): (i32, i32),
        lands: Lands,
        [bright, dark, shade]: [u32; 3],
    ) {
        let mut sketch = canvas::Canvas::default();
        for (i, land) in (0..).zip(Biome::ALL) {
            let left = x + i * (cell + 2);
            let is_got = lands.has(land);
            canvas.rect(left, y, cell, cell, if is_got { bright } else { dark });
            let plumage = if is_got {
                Plumage::of(land)
            } else {
                Plumage::shade(land, Rgba::opaque(shade))
            };
            let pose = bird::Pose {
                facing: 1,
                flap: 0.6,
                ..bird::Pose::default()
            };
            let half = f64::from(cell) * 0.5;
            let middle = Vec2::new(f64::from(left) + half, f64::from(y) + half);
            let at = middle.offset(0., 1.5 * f64::from(zoom));
            plumage.draw(&mut sketch, at, &pose, zoom.into());
        }
        canvas.sketch(&sketch.list);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{live, terrace},
        *,
    };
    use crate::{
        pad::Key,
        screen::{Device, Screen},
        Action, App, Press,
    };
    use mur_glitch_core::{
        art::SIZE, body::center, catalog::Machine, inventory::Stack, world::Goal, worldgen::Cell,
    };
    use std::rc::Rc;

    const PHONE: Screen = Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    };

    fn hold(scene: &mut Scene, item: Item, count: u32) {
        scene.world.bag.selected = 1;
        scene.world.bag.slots[1] = Stack::new(item, count);
    }

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn wave(scene: &mut Scene) {
        let press = Press {
            at: (500, 60),
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
    }

    #[test]
    fn plate_teaches_to_wave_and_counts_the_seconds() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        hold(&mut scene, Item::NET, 1);
        assert_eq!(plate(&scene), words::net(false));
        hold(&mut scene, Item::FEATHER, 2);
        assert_eq!(plate(&scene), words::wave(false));
        wave(&mut scene);
        assert!(scene.world.hero.is_bird());
        assert_eq!(plate(&scene), "Ты птичка — лети! Ещё 20 с");
        let said = scene.notes.notes();
        let told = |words: &str| said.iter().any(|note| note.text.contains(words));
        assert!(told("Ты птичка!") && told("новая птичка: ночная птица, 1 из 8"));
        assert!(!told("Полёт!"), "слова полёта в мастерской — не о птичке");
        live(&mut scene, 3.1);
        assert_eq!(plate(&scene), "Ты птичка — лети! Ещё 17 с");
    }

    #[test]
    fn phone_buttons_know_about_the_feather() {
        let mut scene = terrace();
        scene.fit(PHONE.frame(), Device::Touch);
        hold(&mut scene, Item::FEATHER, 1);
        scene.world.bag.slots[2] = Stack::new(Item::FIREWORK, 1);
        live(&mut scene, 0.2);
        assert_eq!(plate(&scene), words::wave(true));
        assert!(scene.has_key(Key::Pulse) && scene.has_key(Key::Rocket));
        scene.world.hero.bird = 5.;
        assert!(scene.has_key(Key::Pulse) && !scene.has_key(Key::Rocket));
    }

    #[test]
    fn a_plumed_cat_soils_a_lamp_and_the_plate_tells_to_wash_it() {
        let mut scene = terrace();
        let lamp = Cell { x: 102, y: 13 };
        scene.world.build(Machine::SignalLamp, lamp).unwrap();
        hold(&mut scene, Item::FEATHER, 1);
        wave(&mut scene);
        let above = center((lamp.x, lamp.y)).offset(5., -44.);
        scene.world.hero.teleport(above);
        assert_eq!(scene.world.charge(), 1.);
        scene.step(|key| key == Action::Pulse, Press::default());
        assert!(scene.world.blobs().count() == 1 && scene.world.charge() < 0.1);
        live(&mut scene, 0.6);
        assert!(scene.world.is_lamp_soiled(lamp));
        scene.world.hero.bird = 0.01;
        scene.world.hero.teleport(center((lamp.x - 1, lamp.y)));
        live(&mut scene, 0.2);
        let (left, top) = scene.corner();
        let at = (lamp.x * SIZE + 8 - left, lamp.y * SIZE + 8 - top);
        let look = Press {
            at,
            ..Press::default()
        };
        scene.step(|_| false, look);
        assert_eq!(plate(&scene), words::SOILED);
        hold(&mut scene, Item::BUCKET_WATER, 1);
        let pour = Press {
            second: true,
            ..look
        };
        scene.step(|_| false, pour);
        let said = scene.notes.notes();
        assert!(said.iter().any(|note| note.text == words::RINSED));
        scene.step(|_| false, look);
        assert!(plate(&scene).ends_with("X - забрать"), "{}", plate(&scene));
    }

    #[test]
    fn a_finger_beside_a_bird_strikes_it() {
        let mut scene = terrace();
        let world = &mut scene.world;
        world.clock.time = 0.7;
        world.send_flock(3);
        world.birds.truncate(1);
        let at = world.hero.position.offset(30., -30.);
        world.birds[0].position = at;
        let aim = world.aim_to_dig(at.offset(20., 0.), true).unwrap();
        assert_eq!((aim.at, aim.goal), (at, Goal::Foe));
    }

    #[test]
    fn a_plumed_cat_does_not_darken_at_night() {
        let mut scene = terrace();
        scene.world.clock.time = 0.75;
        hold(&mut scene, Item::FEATHER, 1);
        wave(&mut scene);
        live(&mut scene, 1.);
        let Rgba { r, g, b, .. } = scene.look.fur();
        let fur = [0., r, g, b].map(|part| (part * 255.).round() as u8);
        let fur = 0xff000000 | u32::from_be_bytes(fur);
        let (wide, tall) = scene.shape.size;
        let mut frame = || {
            scene.settle();
            let mut dots = vec![0; (wide * tall) as usize];
            scene.draw(&mut Canvas::new(&mut dots, scene.shape.size));
            dots
        };
        let seen = frame().iter().filter(|&&dot| dot == fur).count();
        assert!(seen > 40, "{seen} точек цвета {fur:x}");
    }

    #[test]
    fn a_new_bird_stays_in_the_album() {
        let dir = std::env::temp_dir().join(format!("mur-album-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap();
        app.gallery = Some(Rc::new(super::super::Gallery::new()));
        let mut scene = terrace();
        hold(&mut scene, Item::FEATHER, 1);
        wave(&mut scene);
        assert!(scene.world.album.has(Biome::Meadow));
        app.scene = Some(Box::new(scene));
        app.advance(17);
        let kept = App::open(&dir).unwrap().profile;
        assert_eq!((kept.album.count(), kept.book.count()), (1, 0));
        assert!(kept.album.has(Biome::Meadow));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
