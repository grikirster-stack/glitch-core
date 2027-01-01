//! Двойник на экране: на поляне нового мира и ночью дома. Пока имени у него нет, он — твоя копия, а в темноте видно одни глаза. С
//! именем у него своя шёрстка и шарфик. Где он и что говорит, решает мир (`world::cradle::twin` и `world::twin`).
use super::{folk, pages::Said, Scene};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    cat::Pose,
    cradle::{
        art::Figure,
        twin::{draw, draw_eyes},
    },
    echo::tone,
    math::Vec2,
    night::Shadow,
    shades::{self, Shade},
    world::{Cradle, Host, TwinShow},
};

/// Котик и его облачко за эти рамки не выходят.
const AROUND: Rect = Rect::new(-40., -80., 80., 90.);
const REACH: Rect = Rect::new(-190., -170., 380., 280.);
/// Букв в строке облачка и его низ над лапками.
const COLUMNS: usize = 26;
pub(super) const LOW: i32 = -36;
/// Середина тела выше лапок.
const MIDDLE: f64 = 11.;
/// С именем он светится и ночью: насколько виден сам и какие круги вокруг.
const GLOW: f64 = 0.85;
const HALO: [(f32, f64); 2] = [(25., 0.08), (17., 0.14)];

impl Scene {
    /// Как его зовут, слогами языка игрока. `None` — имени ещё нет.
    pub(super) fn twin_name(&self) -> Option<String> {
        let name = self.world.echo.song.twin_title()?;
        Some(self.lang.song(&name).unwrap_or(name))
    }

    /// Двойник, если он в кадре.
    fn twin_in(&self, frame: Rect) -> Option<TwinShow> {
        let show = self.world.twin().filter(|_| !self.world.hero.indoors)?;
        AROUND.moved(show.at).intersects(frame).then_some(show)
    }

    /// `pose` — поза своего котика: без имени двойник повторяет и её.
    pub(super) fn draw_twin(&self, sketch: &mut Canvas, frame: Rect, pose: &Pose) {
        let Some(show) = self.twin_in(frame) else {
            return;
        };
        if let Some(&color) = self.world.echo.song.twin.first() {
            sketch.move_to(show.at);
            sketch.faded(show.share, |sketch| {
                draw(sketch, tone(color), self.twin_figure(&show), show.walks);
            });
        } else {
            let middle = show.at.offset(0., -MIDDLE);
            let (space, biome) = (self.world.space(), self.world.land.biome);
            sketch.move_to(Vec2::default());
            sketch.faded(show.share, |sketch| {
                shades::ground(sketch, &space, Shadow::Doppel, middle, true);
            });
            sketch.move_to(middle);
            let shade = Shade {
                kind: Shadow::Doppel,
                chases: false,
                facing: show.facing,
                walks: show.walks,
                stunned: false,
                frozen: show.is_frozen,
                phase: show.time,
                life: 1.,
                called: false,
                listens: false,
                scarf: None,
            };
            let hero = (self.look, pose, Some(self.own_sewn().embroidery()));
            sketch.faded(show.share, |sketch| {
                shades::draw_with_calm(sketch, &shade, biome, hero, self.less_glitch);
            });
        }
        sketch.move_to(Vec2::default());
    }

    fn twin_figure(&self, show: &TwinShow) -> Figure {
        Figure {
            facing: show.facing,
            speaks: show.speaks,
            sleeps: false,
            time: show.time,
            // Под взглядом он замирает: не дышит и не моргает.
            is_calm: show.is_frozen || self.less_glitch,
        }
    }

    /// Темнота его не прячет: без имени видно глаза, а с именем он светится весь.
    pub(super) fn draw_twin_light(&self, sketch: &mut Canvas, frame: Rect, pose: &Pose) {
        let Some(show) = self.twin_in(frame) else {
            return;
        };
        if let Some(&color) = self.world.echo.song.twin.first() {
            sketch.move_to(show.at);
            for (radius, light) in HALO {
                let halo = tone(color).alpha(light * show.share);
                sketch.disk(Vec2::new(0., -MIDDLE), radius.into(), halo);
            }
            sketch.faded(GLOW * show.share, |sketch| {
                draw(sketch, tone(color), self.twin_figure(&show), show.walks);
            });
        } else {
            sketch.move_to(show.at.offset(0., -MIDDLE));
            draw_eyes(sketch, pose, show.facing, show.share);
        }
        sketch.move_to(Vec2::default());
    }

    /// Над головой у него имя, а говорит он — облачко. На поляне облачко рисуют вместе с остальными.
    pub(super) fn draw_twin_words(&self, sketch: &mut Canvas, frame: Rect) {
        let speech = self.world.cradle.as_ref().and_then(Cradle::speech);
        let is_talking = speech.is_some_and(|(who, _)| who == Host::Twin);
        if let Some((at, bubble, room)) = self.twin_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
        } else if let Some((name, show)) = self.twin_name().zip(self.twin_in(frame)) {
            if show.share >= 1. && !is_talking {
                sketch.move_to(show.at.offset(0., -MIDDLE));
                folk::draw_name(sketch, &self.lang.shout(&name));
            }
        }
        sketch.move_to(Vec2::default());
    }

    pub(super) fn twin_bubble(&self, frame: Rect) -> Option<Said> {
        let (at, speech) = self.world.twin_speech()?;
        let is_seen = !self.world.hero.indoors && REACH.moved(at).intersects(frame);
        let bubble = is_seen.then(|| self.bubble(&speech, COLUMNS, LOW))?;
        Some(self.unveiled((at, bubble, frame)))
    }
}
