//! Глава кампании на экране: здания за клетками мира, метки станций и котики у них, стрелки над тем, что
//! предстоит сделать, и плашка о врагах (scripts/campaign/flight_markers.gd, scripts/ui/hud.gd). Сами рисунки —
//! в engine/src/campaign.
#[cfg(test)]
pub(crate) mod tests;

use super::{
    finale::Finale,
    folk::{draw_name, name_place, pose},
    hud::{DANGER, LINE, PLATE, VEIL},
    knock::Answer,
    now::Area,
    Scene, STEP,
};
use crate::{
    narrator::Rank,
    render::{blend, Canvas},
    screen::Device,
    text::{self, wrap},
};
use mur_glitch_core::{
    campaign::{
        props::{self, Style},
        scenery, Chapter,
    },
    canvas::{self, Rect},
    cat::{self, Mood, Outfit},
    math::Vec2,
    rocket::Hold,
    terrain::Lands,
    worker,
    world::{look_of, name_of, Deed, Warning},
};

/// Котики в пути: за шаг в пиксель лапки проходят такую долю круга, а стоят они на столько пикселей выше
/// точки пути.
const GAIT: f64 = 0.08;
const PAWS: f64 = -3.;
/// Высота ступеньки, на которую встаёт имя над соседним.
const RUNG: f64 = 12.;
/// Стрелка с обводкой и качанием: столько точек в каждую сторону от острия и вверх.
const PIN: Rect = Rect::new(-7., -10., 14., 14.);
/// Высота строк плашки о врагах.
const TITLE: i32 = 18;
const ROW: i32 = 11;

/// Всё, что помнит экран главы.
#[derive(Default)]
pub(super) struct Story {
    /// Часы рисунков. Идут и тогда, когда мир стоит под итогом главы.
    pub age: f64,
    hold: Hold,
    pub finale: Option<Finale>,
    pub answer: Option<Answer>,
    /// Это последнее из семи писем: за его итогом покажут, где ждёт Первая семёрка.
    pub owes_seven: bool,
    /// И это посмотрели: пора туда, откуда в письмо вошли.
    pub goes_home: bool,
    /// В какие письма уже звали войти.
    pub invited: Lands,
    /// Где котики в пути были шаг назад, куда смотрят и как переставляют лапки.
    party: Vec<(f64, i32, f64)>,
}

impl Scene {
    pub(super) fn step_story(&mut self) {
        let Story { age, party, .. } = &mut self.story;
        *age += STEP;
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
            scenery::draw_balcony(behind, &self.world);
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
        let mut names = Vec::new();
        for cat in props::draw(sketch, &self.world, age, Style::Ours) {
            let walk = if cat.is_led { led.next() } else { None };
            let Some(look) = look_of(cat.station) else {
                continue;
            };
            let (facing, stride) = walk.map_or((1, 0.), |&(_, facing, stride)| (facing, stride));
            sketch.move_to(cat.at.offset(0., PAWS));
            worker::shadow(sketch);
            let pose = pose(facing, stride, age + cat.station as i32 as f64);
            cat::draw(sketch, look, &pose, &Mood::default(), &outfit);
            if let Some(name) = name_of(cat.station).filter(|_| cat.is_led) {
                let name = self.lang.shout(self.lang.text(name));
                names.push((cat.at.offset(0., PAWS), name));
            }
        }
        for (at, name) in ladder(names) {
            sketch.move_to(at);
            draw_name(sketch, &name);
        }
        sketch.move_to(Vec2::default());
    }

    /// Стрелки «иди сюда». На имя, метку и облачко того, кто стоит у станции, они не ложатся.
    pub(super) fn draw_pins(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        // К станции, у которой открыта полоса, уже пришли.
        if !self.world.is_story() || self.strip_top().is_some() {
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

    /// Что сделает E у станции: надпись на плашке.
    pub(super) fn stop_words(&self) -> Option<String> {
        let Deed::Operate(stop) = self.target()?.deed else {
            return None;
        };
        let label = self.world.mission.as_ref()?.label(stop);
        if self.lang != Default::default() {
            return Some(format!(
                "E - {}",
                self.lang.lower_first(self.lang.text(label))
            ));
        }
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
        let (title, words) = (self.lang.text(title), self.lang.text(words));
        let lines = wrap(words, 38);
        let widest = lines.iter().map(|line| text::width(line, 1)).max();
        let wide = widest.unwrap_or(0).max(text::width(title, 2)) + 16;
        let tall = TITLE + ROW * lines.len() as i32 + 10;
        let (all, _) = self.shape.size;
        let under = self.card_area().map_or(0, |[_, y, _, tall]| y + tall + 4);
        let top = under.max(self.shape.insets[1] + 46);
        Some(([(all - wide) / 2, top, wide, tall], title, lines))
    }

    /// То же для чтения вслух.
    pub(super) fn alarm_words(&self) -> Option<String> {
        let warning = self.alarm().filter(|warning| warning.is_shown())?;
        let words = [warning.alarm.title(), warning.alarm.words()];
        Some(words.map(|part| self.lang.text(part)).join(" · "))
    }

    pub(super) fn draw_alarm(&self, canvas: &mut Canvas) {
        let Some(([x, y, wide, tall], title, lines)) = self.alarm_plate() else {
            return;
        };
        let plate = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
        canvas.fill(plate, VEIL, (0, 0));
        // Рамка бьётся, как тревога, а с «Меньше глитча» просто горит.
        let beat = if self.less_glitch {
            1.
        } else {
            0.75 + 0.25 * (self.story.age * 10.).sin()
        };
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
                Device::Touch => "Джойстик — идти. У метки нажми на букву E",
                Device::Keys | Device::Gamepad => "A и D - идти, пробел - прыжок, E у метки",
            });
        }
        for line in said {
            match self.translated(&line) {
                // Перевод уже с кнопками этого устройства: лента его не переписывает.
                Some(_) => {
                    let shown = self.tell(&line);
                    self.recite(&shown, Some(Rank::Tale));
                    self.notify_shown(&shown, None);
                }
                None => {
                    let line = self.retell(&line);
                    self.say(&line);
                }
            }
        }
        self.now.look_again();
    }
}

/// Имена котиков в пути. Идут они вплотную, и в ряд имена слились бы в одно слово: тесно — следующее встаёт
/// ступенькой выше.
fn ladder(names: Vec<(Vec2, String)>) -> Vec<(Vec2, String)> {
    let plate = |(at, name): &(Vec2, String)| name_place(name).moved(*at);
    let mut rungs: Vec<(Vec2, String)> = Vec::new();
    for mut name in names {
        while rungs
            .iter()
            .any(|other| plate(other).grow(1.).intersects(plate(&name)))
        {
            name.0 = name.0.offset(0., -RUNG);
        }
        rungs.push(name);
    }
    rungs
}

/// Надпись станции посреди строки: с маленькой буквы.
fn lower(label: &str) -> String {
    let mut letters = label.chars();
    let first = letters.next().into_iter().flat_map(char::to_lowercase);
    first.chain(letters).collect()
}
