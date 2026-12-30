//! Помехи от сигналов угрозы (scripts/ui/glitch_fx.gd). События мира живут
//! один шаг физики, а взгляд на двойников проверяется один раз за кадр.
use super::Scene;
use mur_glitch_core::{
    body::center,
    glitch::{Frame, Glitch, Kind, View},
    math::Vec2,
    night::Shadow,
    world::{Omen, RainbowEvent},
};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const STRIKE_PX: f64 = 34.;

pub(super) struct Signals {
    fx: Glitch,
    since: Instant,
    reached_hold: bool,
    reminder: bool,
    revealed: Vec<i64>,
    hp: Option<f64>,
}

impl Default for Signals {
    fn default() -> Self {
        // Узор случаен и не расходует случайные числа мира.
        let seed = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
        Self {
            fx: Glitch::new(seed.as_nanos() as u64),
            since: Instant::now(),
            reached_hold: false,
            reminder: false,
            revealed: Vec::new(),
            hp: None,
        }
    }
}

impl Signals {
    fn fire(&mut self, kind: Kind, at: Vec2, calm: bool, view: View) {
        let now = self.since.elapsed().as_millis() as f64 * 0.001;
        self.fx.fire(kind, at, now, calm, view);
    }
}

impl Scene {
    pub(super) fn stop_glitch(&mut self) {
        self.interference.fx.stop();
    }

    pub(super) fn reset_glitch(&mut self) {
        let signals = &mut self.interference;
        signals.fx.reset();
        signals.reached_hold = self.world.reached_hold();
        signals.reminder = false;
        signals.revealed.clear();
        signals.hp = None;
    }

    /// Координаты холста Godot до уменьшения под кадр клиента.
    fn glitch_view(&self) -> View {
        if let Some(camera) = self.editor_camera() {
            return View {
                size: camera.size(),
                origin: camera.world_to_screen(Vec2::default()),
                zoom: camera.zoom() as f32,
            };
        }
        let (w, h) = self.shape.size;
        let (left, top) = self.corner();
        let zoom = 2. * self.scale();
        View {
            size: Vec2::new(w.into(), h.into()) * 2.,
            origin: Vec2::new(left.into(), top.into()) * -zoom,
            zoom: zoom as f32,
        }
    }

    pub(super) fn glitch_frame(&self) -> Option<Frame> {
        self.interference.fx.frame(self.glitch_view())
    }

    fn relay_at(&self) -> Vec2 {
        let cell = self.world.rainbow.cell.unwrap_or(self.world.land.camp);
        center((cell.x, cell.y))
    }

    pub(super) fn notice_glitch(&mut self) {
        let calm = self.less_glitch;
        for &omen in &self.world.omens {
            if let Omen::Steam { cell, .. } = omen {
                let at = center((cell.x, cell.y));
                self.interference
                    .fire(Kind::Vent, at, calm, self.glitch_view());
            }
        }
        let rainbow = &self.world.rainbow;
        // Срабатывает именно смена этапа цели при уже запущенном отсчёте.
        if !self.interference.reached_hold && rainbow.hold.is_some() && self.world.reached_hold() {
            self.interference.reached_hold = true;
            self.interference
                .fire(Kind::RelayStart, self.relay_at(), calm, self.glitch_view());
        }
        // Пересечение отметки могло быть на первом из нескольких шагов кадра.
        self.interference.reminder |= rainbow
            .events
            .iter()
            .any(|e| matches!(e, RainbowEvent::Left(_)));
    }

    pub(super) fn step_glitch(&mut self, dt: f64) {
        self.interference.fx.step(dt);
        let (hero, calm) = (&self.world.hero, self.less_glitch);
        let mut hurt = self
            .interference
            .hp
            .is_some_and(|hp| hero.hp >= 0. && hero.hp < hp);
        let doppels = self
            .world
            .phantoms
            .iter()
            .rev()
            .filter(|d| d.kind == Shadow::Doppel);
        let shown = &mut self.interference.revealed;
        shown.retain(|number| doppels.clone().any(|d| d.number() == *number));
        self.interference.hp = None;
        for d in doppels {
            self.interference.hp = Some(hero.hp);
            let id = d.number();
            let kind = if d.frozen && !self.interference.revealed.contains(&id) {
                // Даже за краем экрана впервые раскрыть двойника можно лишь раз.
                self.interference.revealed.push(id);
                Kind::DoppelReveal
            } else if hurt && hero.position.distance_to(d.position) < STRIKE_PX {
                hurt = false;
                Kind::DoppelStrike
            } else {
                continue;
            };
            self.interference
                .fire(kind, d.position, calm, self.glitch_view());
        }
        if std::mem::take(&mut self.interference.reminder) && self.world.rainbow.hold.is_some() {
            self.interference
                .fire(Kind::RelaySignal, self.relay_at(), calm, self.glitch_view());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            tests::{live, terrace},
            Press,
        },
        Action,
    };
    use mur_glitch_core::{catalog::Machine, hero::Hurt, worldgen::Cell};

    #[test]
    fn steam_and_the_first_glance_at_a_doppel() {
        let mut scene = terrace();
        let cell = Cell { x: 106, y: 13 };
        scene.world.beckon(cell, Shadow::Doppel);
        scene.notice_glitch();
        let vent = scene.glitch_frame().unwrap();
        let (left, top) = scene.corner();
        let origin = Vec2::new(left.into(), top.into());
        assert_eq!(vent.kind, Kind::Vent);
        assert_eq!(vent.center, (center((cell.x, cell.y)) - origin) * 2.);
        scene.less_glitch = true;
        scene.stop_glitch();
        assert!(scene.glitch_frame().is_none());
        scene.world.hero.facing = 1;
        live(&mut scene, 2.1);
        scene.step_effects(0.1);
        let reveal = scene.glitch_frame().unwrap();
        assert_eq!(reveal.kind, Kind::DoppelReveal);
        assert!(reveal.calm);

        // Уберём и саму вспышку, и её паузу. Повторный взгляд не раскрывает
        // того же двойника заново.
        scene.interference.fx.reset();
        scene.less_glitch = false;
        for facing in [-1, 1] {
            scene.world.hero.facing = facing;
            scene.step(|_| false, Press::default());
            scene.step_effects(0.02);
            assert_eq!(scene.world.phantoms[0].frozen, facing == 1);
            assert!(scene.glitch_frame().is_none());
        }

        // GlitchFx замечает потерю здоровья рядом с двойником даже без Omen::Bite.
        let hero = &mut scene.world.hero;
        scene.world.phantoms[0].position = hero.position.offset(28., 0.);
        assert!(hero.strike(1., Vec2::default(), Hurt::Shadow));
        scene.step_effects(0.02);
        assert_eq!(scene.glitch_frame().unwrap().kind, Kind::DoppelStrike);
    }

    #[test]
    fn a_relay_reminder_reaches_the_workshop_camera() {
        let mut scene = terrace();
        let cell = Cell { x: 102, y: 13 };
        scene.world.build(Machine::RainbowCore, cell).unwrap();
        scene.world.clock.pace = mur_glitch_core::world::Pace::Workshop;
        scene.world.rainbow.hold = Some(30.005);
        assert!(scene.toggle_editor());
        live(&mut scene, 0.05);
        scene.step_effects(0.05);
        let signal = scene.glitch_frame().unwrap();
        assert_eq!(signal.kind, Kind::RelaySignal);
        let camera = scene.editor_camera().unwrap();
        let at = camera.world_to_screen(center((cell.x, cell.y)));
        assert!(signal.center.distance_to(at) < 0.001);
    }

    #[test]
    fn launch_and_reminder_survive_more_than_one_physics_step() {
        let mut scene = terrace();
        let cell = Cell { x: 102, y: 13 };
        scene.world.build(Machine::RainbowCore, cell).unwrap();
        scene.world.rainbow.arcs = 0x3f;
        let (left, top) = scene.corner();
        let press = Press {
            at: (cell.x * 16 + 8 - left, cell.y * 16 + 8 - top),
            ..Press::default()
        };
        let launch = |scene: &mut Scene| {
            for _ in 0..182 {
                scene.step(|action| action == Action::Use, press);
            }
            assert!(scene.world.rainbow.hold.is_some());
        };
        launch(&mut scene);
        assert_eq!(scene.glitch_frame().unwrap().kind, Kind::RelayStart);
        scene.step_effects(0.5);
        scene.world.rainbow.hold = Some(60.005);
        live(&mut scene, 0.05);
        scene.step_effects(0.05);
        assert_eq!(scene.glitch_frame().unwrap().kind, Kind::RelaySignal);

        // Загрузили мир в ходе отсчёта и после отправки запустили ядро ещё раз.
        scene.reset_glitch();
        scene.world.rainbow.hold = Some(0.005);
        live(&mut scene, 0.05);
        assert!(scene.world.rainbow.sent);
        // Песню дослушали: раньше её конца ядро второй раз не запускается.
        scene.world.rainbow.concert = None;
        launch(&mut scene);
        assert!(scene.glitch_frame().is_none());
    }
}
