//! Отсчёт и полёт поверх игры: крупные цифры, «Поехали!» и экран в звёздах, за которым меняется мир
//! (scripts/ui/flight_fx.gd). Рисунок космоса — engine/src/space.rs.
use super::{
    hud::LINE,
    light::{Light, Material},
    look_over, Scene,
};
use crate::render::{blend, Canvas};
use mur_glitch_core::{
    canvas, firework::Fireworks, fog::Fog, math::Vec2, minimap::Minimap, sky::Sky, space,
    sparks::Sparks,
};

const GOLD: u32 = 0xffd959;
const SUNNY: u32 = 0xffe666;
const DARK: u32 = 0x05050d;
/// Цвет космоса.
const VOID: u32 = 0x0b0e24;
/// Столько секунд после старта видно «Поехали!».
const CHEER: f64 = 1.2;

impl Scene {
    /// Котолёт прилетел: всё, что нарисовано и посчитано по прежнему краю, строится заново.
    pub(super) fn arrive(&mut self) {
        self.close_window();
        self.fingers.drop_all();
        self.show.arrive();
        let (world, gallery) = (&self.world, &self.gallery);
        self.view = look_over(world);
        self.minimap = Minimap::new(world);
        let land = &world.land;
        self.sky = Sky::new(land.biome, land.dome, self.field(), &world.clock);
        self.sights = super::Sights::new(gallery, &world.land);
        self.stones = Default::default();
        self.beads = Default::default();
        self.climb = Default::default();
        self.skis = Default::default();
        self.zones = Default::default();
        self.bonds = Default::default();
        self.way = Default::default();
        self.cuts = Default::default();
        self.now = Default::default();
        self.paper = None;
        self.sparks = Sparks::new(0);
        self.atoms = Default::default();
        self.petals.clear();
        self.squirrels.clear();
        self.fauna = super::Fauna::new(&self.world);
        self.fireworks = Fireworks::new(0);
        self.fog = Fog::default();
        self.fog.step(&self.world, 0.);
        self.zoom.is_landing = true;
        self.camera = self.aim();
        self.reset_glitch();
    }

    /// Который миг полёта на экране: первое — свой котолёт летит, второе — звёзды видны и на посадке в гостях.
    fn space_time(&self) -> (Option<f64>, Option<f64>) {
        let flight = self.world.voyage.flight;
        let flight = flight.filter(|_| self.world.is_in_flight());
        (flight, flight.or(self.descent))
    }

    /// Насколько звёзды полёта закрыли мир: от нуля до единицы. Кнопкам телефона среди них делать нечего.
    pub(super) fn stars_over(&self) -> f64 {
        self.space_time().1.map_or(0., space::shade)
    }

    /// Отсчёт и полёт. Звёзды закрывают и мир, и всё, что нарисовано поверх него.
    pub(super) fn draw_voyage(&self, canvas: &mut Canvas, light: &mut Light) {
        let voyage = &self.world.voyage;
        let (wide, tall) = canvas.size;
        let base = tall * 28 / 100;
        let (flight, time) = self.space_time();
        if let Some(time) = time {
            let mut sketch = canvas::Canvas::default();
            let size = Vec2::new(wide.into(), tall.into());
            self.space.draw(&mut sketch, size, time);
            canvas.play(&sketch.list, (0, 0), light, Material::Lit);
            // Прозрачных букв нет: подпись гаснет, пока за звёздами ещё не видно слов нового мира.
            let ink = 4. * space::shade(time) - 3.;
            if ink > 0. {
                let ink = blend(VOID, LINE, (ink * 256.) as i32);
                let words = match flight {
                    Some(_) => self
                        .hop_words()
                        .unwrap_or_else(|| self.world.flight_words()),
                    None => "Садимся…".into(),
                };
                canvas.headline(tall * 85 / 100 - 14, 2, &words, ink);
            }
            if time < CHEER {
                canvas.headline(base - 28, 4, "Поехали!", SUNNY);
            }
        }
        let Some(left) = voyage.countdown else {
            return;
        };
        // В широкой кабине полоса и окна над головой. Секунды и курс ставим под полом, над словами мира.
        let below = wide >= tall && self.indoors.is_some();
        let (base, scale, gap) = if below {
            (tall * 66 / 100, 4, 6)
        } else {
            (base, 6, 10)
        };
        // Каждая секунда разгорается заново.
        let glow = 0.6 + 0.4 * (1. - left % 1.);
        let ink = blend(DARK, GOLD, (glow * 256.) as i32);
        canvas.headline(base - 7 * scale, scale, &left.ceil().to_string(), ink);
        let [course, _] = self.world.course_words();
        canvas.headline(base + gap, 2, &format!("{course}!"), LINE);
    }
}
