//! Дневник и письма Первой семёрки там, где их читают (scripts/world/letter_marks.gd): конверт над
//! терминалом и листки с тем, что только что прочли. В журнал заглядывают на секунды, поэтому
//! страницу показывают сразу. Тот же конверт стоит на карточке «Сейчас» и у стрелки, которая ведёт к письму.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    lore::{letter_title, Page, Tales, PARTS},
    math::{pow, round, sin, Vec2},
    notes::sentences,
};
use alloc::{format, string::String, vec, vec::Vec};
use core::f64::consts::PI;

const PAPER: Rgba = Rgba::hex(0xF6E9C8FF);
const EDGE: Rgba = Rgba::hex(0x4A3524FF);
const FOLD: Rgba = Rgba::hex(0xD9C08EFF);
const SEAL: Rgba = Rgba::hex(0xE0483EFF);
/// Низ конверта на столько выше середины терминала: под ним видна буква E.
pub const LIFT: f64 = 25.0;
/// Стучат раз в столько секунд. Прыжки конверта: начало, длина, высота — два коротких и длинный.
const KNOCK_EVERY: f64 = 3.0;
const KNOCKS: [(f64, f64, f64); 3] = [(0.0, 0.18, 2.0), (0.3, 0.18, 2.0), (0.6, 0.5, 4.0)];
/// Букв на листке не больше: столько в самом длинном кусочке письма.
const LETTERS: usize = 140;
/// Букв в секунду читает ребёнок и сколько секунд листок висит.
const SPEED: f64 = 12.0;
const TIME: (f64, f64) = (5.0, 14.0);

/// На сколько точек подпрыгнул конверт. Прыгает он так, как стучит тот, кого ищут.
fn hop(time: f64) -> f64 {
    let t = time % KNOCK_EVERY;
    let knocks = KNOCKS.iter();
    let mut knocks = knocks.filter(|&&(from, long, _)| (from..from + long).contains(&t));
    knocks.next().map_or(0.0, |&(from, long, high)| {
        // Быстрый взлёт и плавная посадка (`Motion.pop`).
        round(sin(PI * pow((t - from) / long, 0.63)) * high).into()
    })
}

/// Конверт над терминалом, середина которого — в начале координат.
pub fn envelope(canvas: &mut Canvas, time: f64) {
    draw(canvas, -6.0, (-LIFT - hop(time) - 9.0) as f32);
}

/// Он же на месте картинки вещи: клетка с углом в начале координат.
pub fn icon(canvas: &mut Canvas) {
    draw(canvas, 1.0, 3.0);
}

/// Бумага, клапан уголком и красная печать.
fn draw(canvas: &mut Canvas, x: f32, y: f32) {
    canvas.rect(Rect::new(x - 1.0, y - 1.0, 15.0, 11.0), EDGE);
    canvas.rect(Rect::new(x, y, 13.0, 9.0), PAPER);
    for k in 0..5u8 {
        let k = f32::from(k);
        canvas.rect(Rect::new(x + k, y + k, 1.0, 1.0), FOLD);
        canvas.rect(Rect::new(x + 12.0 - k, y + k, 1.0, 1.0), FOLD);
    }
    canvas.rect(Rect::new(x + 5.0, y + 4.0, 3.0, 3.0), SEAL);
}

/// Листок поверх экрана.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Sheet {
    /// Пусто — листок продолжает прошлый.
    pub title: String,
    pub text: String,
    /// Приписка двойника. Он тень, и листок у него теневой.
    pub is_twin: bool,
}

impl Sheet {
    fn new(title: impl Into<String>, text: impl Into<String>) -> Self {
        Self {
            title: title.into(),
            text: text.into(),
            is_twin: false,
        }
    }

    /// Сколько секунд его читают.
    pub fn time(&self) -> f64 {
        let letters = self.text.chars().count() as f64;
        (letters / SPEED).clamp(TIME.0, TIME.1)
    }
}

/// Листки прочитанной страницы: глава по одному-два предложения, а кусочек письма целиком. Письмо
/// сложилось (`whole`) — следом подпись и приписка двойника.
pub fn sheets(tales: &Tales, page: Page, whole: bool) -> Vec<Sheet> {
    match page {
        Page::Chapter(number) => {
            let chapter = &tales.chapters[usize::from(number)];
            let mut sheets: Vec<Sheet> = Vec::new();
            for sentence in sentences(&chapter.text) {
                let length = |text: &str| text.chars().count();
                match sheets.last_mut() {
                    Some(sheet) if length(&sheet.text) + 1 + length(sentence) <= LETTERS => {
                        sheet.text.push(' ');
                        sheet.text.push_str(sentence);
                    }
                    _ => sheets.push(Sheet::new("", sentence)),
                }
            }
            sheets[0].title = format!("Глава {}. {}", number + 1, chapter.title);
            sheets
        }
        Page::Letter { land, part } => {
            let title = format!("{} · {}/{PARTS}", letter_title(land), part + 1);
            let mut sheets = vec![Sheet::new(title, tales.letter_part(land, part))];
            if whole {
                sheets.push(Sheet::new("", tales.letter_sign(land)));
                sheets.extend(tales.letter_twin(land).map(|text| Sheet {
                    is_twin: true,
                    ..Sheet::new("", text)
                }));
            }
            sheets
        }
    }
}

/// Место листка в мире: над серединой терминала, чтобы не закрыть голову котика рядом.
pub fn above(terminal: Vec2) -> Vec2 {
    terminal.offset(0.0, -LIFT - 3.0)
}
