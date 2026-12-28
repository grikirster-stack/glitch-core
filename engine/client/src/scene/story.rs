//! Глава кампании на экране: здания за клетками мира, метки станций и котики у них, стрелки над тем, что
//! предстоит сделать, и плашка о врагах (scripts/campaign/flight_markers.gd, scripts/ui/hud.gd). Сами рисунки —
//! в engine/src/campaign.
#[cfg(test)]
pub(crate) mod tests;

use super::{
    finale::Finale,
    folk::{draw_name, pose},
    hud::{DANGER, LINE, PLATE, VEIL},
    now::Area,
    Scene, STEP,
};
use crate::{
    render::{blend, Canvas},
    screen::Device,
    text::{self, wrap},
};
use mur_glitch_core::{
    campaign::{props, scenery, Chapter, Station},
    canvas::{self, Rect},
    cat::{self, Mood, Outfit},
    catalog::Rgba,
    math::Vec2,
    rocket::Hold,
    worker,
    world::{look_of, Deed, Warning},
};

/// Котики в пути: за шаг в пиксель лапки проходят такую долю круга, а стоят они на столько пикселей выше
/// точки пути.
const GAIT: f64 = 0.08;
const PAWS: f64 = -3.;
/// Стрелка с обводкой и качанием: столько точек в каждую сторону от острия и вверх.
const PIN: Rect = Rect::new(-7., -10., 14., 14.);
/// Высота строк плашки о врагах.
const TITLE: i32 = 18;
const ROW: i32 = 11;
/// На столько пикселей ниже котика светит тот, кто стучит снизу, и радиус пятна.
const UNDER: f64 = 80.;
const POOL: f64 = 104.;
const WARM: Rgba = Rgba::rgb(1., 0.62, 0.5);

/// Всё, что помнит экран главы.
#[derive(Default)]
pub(super) struct Story {
    /// Часы рисунков. Идут и тогда, когда мир стоит под итогом главы.
    pub age: f64,
    hold: Hold,
    pub finale: Option<Finale>,
    /// Свет под снегом, когда снизу стучат, от 1 до 0.
    pub glow: f64,
    /// Где котики в пути были шаг назад, куда смотрят и как переставляют лапки.
    party: Vec<(f64, i32, f64)>,
}

fn name(station: Station) -> &'static str {
    match station {
        Station::Ember => "Уголёк",
        Station::Iva => "Ива",
        _ => "Тиша",
    }
}

impl Scene {
    pub(super) fn step_story(&mut self) {
        let Story {
            age, glow, party, ..
        } = &mut self.story;
        *age += STEP;
        *glow = (*glow - STEP / 1.1).max(0.);
        let Some(mission) = &self.world.mission else {
            return;
        };
        party.truncate(mission.party.len());
        for (i, at) in mission.party.iter().enumerate() {
            let Some((before, facing, stride)) = party.get_mut(i) else {
                party.push((at.x(), 1, 0.));
                continue;
            };
            let step = at.x() - std::mem::replace(before, at.x());
            if step.abs() > 0.01 {
                *facing = if step > 0. { 1 } else { -1 };
                *stride += step.abs() * GAIT;
            } else {
                *stride = 0.;
            }
        }
    }

    /// Здания главы за клетками мира.
    pub(super) fn draw_scenery(&self, behind: &mut canvas::Canvas) {
        if self.world.is_story() {
            let Story { age, hold, .. } = &self.story;
            scenery::draw(behind, &self.world, hold, *age);
        }
    }

    /// Метки станций, сани и котики, которых нет среди жителей деревни.
    pub(super) fn draw_props(&self, sketch: &mut canvas::Canvas) {
        if !self.world.is_story() {
            return;
        }
        let age = self.story.age;
        let outfit = Outfit::of(self.world.land.biome);
        sketch.move_to(Vec2::default());
        let mut led = self.story.party.iter();
        for cat in props::draw(sketch, &self.world, age) {
            let walk = if cat.is_led { led.next() } else { None };
            let Some(look) = look_of(cat.station) else {
                continue;
            };
            let (facing, stride) = walk.map_or((1, 0.), |&(_, facing, stride)| (facing, stride));
            sketch.move_to(cat.at.offset(0., PAWS));
            worker::shadow(sketch);
            let pose = pose(facing, stride, age + cat.station as i32 as f64);
            cat::draw(sketch, look, &pose, &Mood::default(), &outfit);
            if cat.is_led {
                draw_name(sketch, name(cat.station));
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// Стрелки «иди сюда». На имя, метку и облачко того, кто стоит у станции, они не ложатся.
    pub(super) fn draw_pins(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        if !self.world.is_story() {
            return;
        }
        let busy = self.headrooms(frame);
        for (at, tip) in props::pins(&self.world) {
            if !frame.grow(80.).contains(at.x, at.y) {
                continue;
            }
            let mut tip = tip;
            for _ in 0..3 {
                let place = PIN.moved(at.offset(0., tip));
                let over = busy.iter().find(|label| label.intersects(place));
                let Some(label) = over else { break };
                tip = f64::from(label.y - at.y) - 5.;
            }
            props::pin(sketch, at, tip, self.story.age);
        }
    }

    /// Снизу ответили: под снегом толкается тёплый свет.
    pub(super) fn draw_knock(&self, shine: &mut canvas::Canvas) {
        let glow = self.story.glow;
        if glow <= 0. {
            return;
        }
        let at = self.world.hero.position.offset(0., UNDER);
        let calm = if self.less_glitch { 0.5 } else { 1. };
        for ring in 1..=4 {
            let share = f64::from(ring) / 4.;
            shine.disk(at, POOL * share, WARM.alpha(0.11 * glow * calm));
        }
        if !self.less_glitch {
            let wide = POOL * (1.2 - glow);
            let sweep = (0., std::f64::consts::TAU);
            shine.arc(at, wide.max(2.), sweep, 28, 2., WARM.alpha(0.5 * glow));
        }
    }

    /// Что сделает E у станции: надпись на плашке.
    pub(super) fn stop_words(&self) -> Option<String> {
        let Deed::Operate(stop) = self.target()?.deed else {
            return None;
        };
        let label = self.world.mission.as_ref()?.label(stop);
        Some(format!("E - {}", lower(label)))
    }

    /// Враги, о которых сейчас предупреждают.
    fn alarm(&self) -> Option<&Warning> {
        let warning = self.world.mission.as_ref()?.warning.as_ref();
        warning.filter(|_| !self.has_window())
    }

    /// Откуда они идут.
    pub(super) fn alarm_at(&self) -> Option<Vec2> {
        self.alarm().map(|warning| warning.at)
    }

    /// Плашка о врагах: место в кадре, заголовок и строки под ним.
    pub(super) fn alarm_plate(&self) -> Option<(Area, &'static str, Vec<String>)> {
        let warning = self.alarm().filter(|warning| warning.is_shown())?;
        let (title, words) = (warning.alarm.title(), warning.alarm.words());
        let lines = wrap(words, 38);
        let widest = lines.iter().map(|line| text::width(line, 1)).max();
        let wide = widest.unwrap_or(0).max(text::width(title, 2)) + 16;
        let tall = TITLE + ROW * lines.len() as i32 + 10;
        let (all, _) = self.shape.size;
        let under = self.card_area().map_or(0, |[_, y, _, tall]| y + tall + 4);
        let top = under.max(self.shape.insets[1] + 46);
        Some(([(all - wide) / 2, top, wide, tall], title, lines))
    }

    pub(super) fn draw_alarm(&self, canvas: &mut Canvas) {
        let Some(([x, y, wide, tall], title, lines)) = self.alarm_plate() else {
            return;
        };
        let plate = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
        canvas.fill(plate, VEIL, (0, 0));
        // Рамка бьётся, как тревога.
        let beat = 0.75 + 0.25 * (self.story.age * 10.).sin();
        let edge = blend(PLATE, DANGER, (beat * 256.) as i32);
        canvas.border(x, y, wide, tall, edge);
        canvas.border(x + 1, y + 1, wide - 2, tall - 2, edge);
        let center = |canvas: &mut Canvas, y: i32, size: i32, words: &str, ink: u32| {
            let left = x + (wide - text::width(words, size) + size) / 2;
            canvas.label(left, y, size, words, ink);
        };
        center(canvas, y + 6, 2, title, blend(DANGER, LINE, 90));
        for (row, line) in (0..).zip(&lines) {
            center(canvas, y + 6 + TITLE + row * ROW, 1, line, LINE);
        }
    }

    /// Глава пройдена, и по её миру гуляют просто так.
    pub fn is_story_over(&self) -> bool {
        let mission = self.world.mission.as_ref();
        mission.is_some_and(|mission| !mission.is_running())
    }

    /// Первые слова главы: что сказал рассказчик, а в самой первой — ещё и чем управляют.
    pub fn begin_story(&mut self, said: Vec<String>) {
        let chapter = self.world.mission.as_ref().map(|mission| mission.chapter);
        let is_new = self
            .world
            .mission
            .as_ref()
            .is_some_and(|m| m.found.is_empty());
        if chapter == Some(Chapter::Postcard) && is_new {
            self.say(match self.device {
                Device::Touch => {
                    "Джойстик ведёт котика, «прыжок» — справа. У метки нажми на букву E или на плашку"
                }
                Device::Keys | Device::Gamepad => {
                    "A и D - идти, пробел - прыжок. У метки нажми E"
                }
            });
        }
        for line in said {
            let line = self.retell(&line);
            self.say(&line);
        }
        self.now.look_again();
    }
}

/// Надпись станции посреди строки: с маленькой буквы.
fn lower(label: &str) -> String {
    let mut letters = label.chars();
    let first = letters.next().into_iter().flat_map(char::to_lowercase);
    first.chain(letters).collect()
}
