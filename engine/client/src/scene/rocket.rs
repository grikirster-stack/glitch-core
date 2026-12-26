//! Котолёт на площадке: что о нём и о складе слышно, пар вокруг него, он сам и как идёт заправка.
//! Правила — engine/src/world/voyage.rs, рисунок — engine/src/rocket.rs, окно склада —
//! `bag/board.rs`.
use super::{
    hud::{LINE, VEIL},
    words::rocket as words,
    Scene,
};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas::{self, Rect},
    math::Vec2,
    rocket::{self, Look, Steam},
    world::VoyageEvent,
    worldgen::Cell,
};

/// Полоски бака и щита под словами о заправке.
const STRIP: i32 = 140;
const TANK: u32 = 0xf2994a;
const SHIELD: u32 = 0x66d9ff;
/// Враг или сам котолёт дальше стольких точек вбок — стрелка покажет, в какой стороне.
const ASIDE: f64 = 64.;

impl Scene {
    /// Что случилось со складом и котолётом, вслух и словами.
    pub(super) fn hear_store(&mut self) {
        self.cues.append(&mut self.world.ear.cues);
        for event in std::mem::take(&mut self.world.voyage.events) {
            self.touched |= !matches!(event, VoyageEvent::Enough(..));
            if event == VoyageEvent::Landed {
                self.steam.land();
            }
            self.announce(event.words(&self.world).replace("[E]", "E"));
        }
    }

    /// Каким котолёт стоит на площадке. `None` — его нет.
    fn rocket_look(&self) -> Option<Look> {
        let voyage = &self.world.voyage;
        Some(Look {
            build: voyage.rocket.as_ref()?.build,
            countdown: voyage.countdown,
            flight: voyage.flight,
            time: self.world.clock.seconds,
        })
    }

    pub(super) fn step_rocket(&mut self) {
        match self.rocket_look() {
            Some(look) => self.steam.step(&look),
            None => self.steam = Steam::new(0),
        }
        self.watch = self.world.watch_rocket();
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

    /// Что сейчас важно у котолёта и подробности. `None` — он не заправляется.
    fn siege_words(&self) -> Option<[String; 2]> {
        let Some(watch) = &self.watch else {
            // Дуги погасли, и прогонять некого.
            let siege = &self.world.voyage.siege;
            return (siege.fuels && siege.paused).then(|| words::dark(&self.world));
        };
        let away = watch.at.x() - self.world.hero.position.x();
        let text = match watch.text {
            text if away.abs() <= ASIDE => text.to_owned(),
            text if away < 0. => format!("← {text}"),
            text => format!("{text} →"),
        };
        Some([text, watch.detail.clone()])
    }

    /// Заправка под часами и миникартой, а пока держат сигнал ядра — под его отсчётом.
    pub(super) fn draw_siege(&self, canvas: &mut Canvas) {
        let (Some(words), Some(rocket)) = (self.siege_words(), &self.world.voyage.rocket) else {
            return;
        };
        let widths = words.each_ref().map(|words| text::width(words, 1));
        let wide = widths[0].max(widths[1]).max(STRIP);
        let all = self.shape.size.0;
        let [_, map, _, deep] = self.map_area();
        let clock = self.shape.insets[1]
            + if self.world.rainbow.hold.is_some() {
                74
            } else {
                48
            };
        let (x, y) = ((all - wide) / 2, clock.max(map + deep + 9));
        let plate = Rect::new((x - 6) as f32, (y - 4) as f32, (wide + 12) as f32, 39.);
        canvas.fill(plate, VEIL, (0, 0));
        let inks = [LINE, blend(0, LINE, 170)];
        for (row, ((words, width), ink)) in (0..).zip(words.iter().zip(widths).zip(inks)) {
            canvas.label((all - width) / 2, y + row * 11, 1, words, ink);
        }
        let bars = [(rocket.fuel, TANK), (rocket.hp / 100., SHIELD)];
        for (row, (share, ink)) in (0..).zip(bars) {
            let (top, done) = (y + 24 + row * 5, (share * f64::from(wide)) as i32);
            canvas.rect(x, top, wide, 3, blend(0, LINE, 60));
            canvas.rect(x, top, done, 3, ink);
        }
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::{paint::Gallery, Press},
        *,
    };
    use mur_glitch_core::{
        cat,
        catalog::{Machine, Tile},
        inventory::Stack,
        night::Shadow,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Player, STEP},
    };
    use std::rc::Rc;

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    const HOME: i32 = 300;

    /// Загруженный котолёт на ровном дворе, рядом ядро со всеми дугами, котик у корпуса.
    pub(in crate::scene) fn launchpad() -> Scene {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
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
        assert_eq!(scene.siege_words(), None);
        live(&mut scene, 0.1);
        let night = "Последняя ночь! Котолёт заправляется 90 с, и тени бегут к нему: «Не улетай!» \
                     Крепость «Палатка» держит их!";
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(said.any(|words| words == night));
        let [text, detail] = scene.siege_words().unwrap();
        assert_eq!(text, "Защищай котолёт!");
        assert_eq!(detail, "заправка 0% · крепость 0 — Палатка");

        // Полоски о заправке видны поверх мира, а когда бак полон, их нет.
        let frame = |scene: &mut Scene| {
            scene.settle();
            let (wide, tall) = scene.shape.size;
            let mut pixels = vec![0; (wide * tall) as usize];
            scene.draw(&mut Canvas::new(&mut pixels, (wide, tall)));
            pixels
        };
        const BAR: u32 = 0xff00_0000 | SHIELD;
        let busy = frame(&mut scene);
        assert!(busy.iter().filter(|&&pixel| pixel == BAR).count() >= 100);
        scene.world.voyage.rocket.as_mut().unwrap().fuel = 1.;
        live(&mut scene, 0.05);
        assert_eq!(scene.siege_words(), None);
        assert!(!frame(&mut scene).contains(&BAR));
    }

    #[test]
    fn arrow_shows_the_side_the_raider_came_from() {
        let mut scene = launchpad();
        live(&mut scene, 0.1);
        scene.world.phantoms.clear();
        scene.world.ninjas.clear();
        let pad = scene.world.voyage.rocket.as_ref().unwrap().cell;
        for (side, words) in [
            (-5, "← Прогони врагов от котолёта!"),
            (5, "Прогони врагов от котолёта! →"),
        ] {
            scene.world.beckon(
                Cell {
                    x: pad.x + side,
                    y: pad.y,
                },
                Shadow::Burrower,
            );
            // Котик стоит у самого корпуса: и слева, и справа от него враг далеко.
            while scene.world.phantoms.is_empty() {
                scene.world.hero.position.x = center((pad.x, 0)).x;
                live(&mut scene, STEP);
            }
            assert_eq!(scene.siege_words().unwrap()[0], words);
            scene.world.phantoms.clear();
        }
    }

    #[test]
    fn missing_arc_is_named_while_the_fuel_waits() {
        let mut scene = launchpad();
        live(&mut scene, 0.1);
        scene.world.phantoms.clear();
        scene.world.ninjas.clear();
        scene.world.rainbow.arcs = 0b11_1110;
        live(&mut scene, 0.05);
        let [text, detail] = scene.siege_words().unwrap();
        assert_eq!(text, "Заправка на паузе: дуг 5 из 6");
        assert_eq!(detail, "Красная дуга: луч горелки с углём");
        let core = scene.world.rainbow.cell.take();
        assert!(core.is_some());
        live(&mut scene, STEP);
        assert_eq!(
            scene.siege_words().unwrap()[1],
            "поставь Радужное ядро рядом с котолётом"
        );
    }
}
