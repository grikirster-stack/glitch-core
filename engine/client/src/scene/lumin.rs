//! Луминара на экране: круг голосов и огоньки рисует ядро, а здесь — слова хора, подпись голоса, который вышел вперёд, и нотки
//! у всех, кто слушает.
#[cfg(test)]
mod tests;

use super::{folk::Bubble, Scene};
use crate::{text, tr::Lang};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{
        song::{SCALE, SYLLABLES},
        tone,
    },
    hero,
    math::Vec2,
};

/// Букв в строке облачка.
const COLUMNS: usize = 24;
/// Слог голоса, который вышел вперёд, написан под ним, на ладони: где и на какой плашке.
const NAME: Vec2 = Vec2 { x: 0., y: -28. };
const PLATE: Rgba = Rgba::rgb(0.08, 0.09, 0.18);

/// Слова хора на языке игрока: целая реплика, имя по слогам или эхо из темноты.
fn spoken(lang: Lang, line: &str) -> String {
    let (tail, rest) = match line.strip_prefix('…') {
        Some(rest) => ("…", rest),
        None => ("", line),
    };
    for end in ['!', '…'] {
        let name = rest.strip_suffix(end).and_then(|name| lang.song(name));
        if let Some(name) = name {
            return format!("{tail}{name}{end}");
        }
    }
    lang.text(line).into()
}

impl Scene {
    pub(super) fn draw_lumin(&self, sketch: &mut Canvas, shine: &mut Canvas, frame: Rect) {
        let world = &self.world;
        if world.hero.indoors {
            return;
        }
        world.draw_lumin(sketch, shine, frame, self.less_glitch);
        if let Some(show) = world.lumin() {
            let cats = world.cats().filter(|hero| !hero.indoors);
            let cats = cats.map(|hero| hero.position.offset(0., -hero::SIZE.y() * 0.5));
            show.draw_notes(sketch, self.less_glitch, self.listeners().chain(cats));
        }
        self.draw_syllable(sketch);
        if let Some((at, speech)) = world.choir_speech() {
            let words = spoken(self.lang, &speech.text);
            let bubble = Bubble::told(&speech, &words, COLUMNS, 0, self.lang);
            let (at, bubble, frame) = self.unveiled((at, bubble, frame));
            sketch.aside(at, |sketch| bubble.draw(sketch, at, frame));
        }
    }

    /// Слог голоса, который вышел вперёд: кто не слышит нот, тот прочтёт.
    fn draw_syllable(&self, sketch: &mut Canvas) {
        let world = &self.world;
        let circle = world.circle().filter(|circle| circle.word().is_none());
        let front = circle.and_then(|circle| circle.front());
        let (Some(front), Some(shore)) = (front, world.echo.shore) else {
            return;
        };
        let step = usize::from(front);
        let name = SYLLABLES[step];
        let name = self.lang.song(name).unwrap_or_else(|| name.into());
        let (wide, tall) = (text::width(&name, 1), 7);
        let at = shore.at() + NAME;
        sketch.aside(at, |sketch| {
            let (left, top) = (-wide / 2, -tall / 2);
            let plate = Rect::new(left as f32, top as f32, wide as f32, tall as f32);
            sketch.rect(plate.grow(3.), PLATE.alpha(0.72));
            let ink = tone(SCALE[step]).lightened(0.25);
            text::write_in(sketch, self.lang, (left, top), &name, ink);
        });
    }

    /// Что сейчас говорит хор и сколько секунд: для голоса.
    pub(super) fn choir_told(&self) -> Option<(Vec2, String, f64)> {
        let (at, speech) = self.world.choir_speech()?;
        Some((at, spoken(self.lang, &speech.text), speech.age))
    }
}
