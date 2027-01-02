//! Чем кончается письмо Первой семёрки, в которое вошли: листок с его последним кусочком и подписью, а рядом — тот, кто его
//! написал. Звёзд за письмо не дают, и время не считают: в него входят не ради них.

use super::{center, Scene, STAGE};
use crate::{
    leaflet::{INK, LEAF, PALE, RIM},
    render::Canvas,
    text,
    title::MINT,
};
use mur_glitch_core::{
    campaign::Chapter,
    canvas,
    lore::PARTS,
    math::Vec2,
    world::Author,
};

/// Листок и место, где на нём стоит автор: середина лап.
const SHEET: (i32, i32, i32, i32) = (40, 44, 560, 246);
const FEET: (i32, i32) = (98, 204);
const ZOOM: f64 = 4.;
/// Где начинается письмо, сколько ему места и просвет между кусочком и подписью.
const WORDS: (i32, i32) = (172, 62);
const ROOM: (i32, i32) = (404, 150);
const SIGN: i32 = 222;

/// Письмо, которое прожили.
pub(super) struct Told {
    pub letter: Chapter,
    author: Author,
    /// Последний кусочек и подпись, на языке игрока.
    words: String,
    sign: String,
}

impl Scene {
    /// Письмо прожито: вот его последние слова.
    pub(super) fn told_letter(&self, letter: Chapter) -> Option<Told> {
        let land = letter.letter()? as u8 - 1;
        let tales = self.letter_tales();
        Some(Told {
            letter,
            author: self.world.author()?,
            words: tales.letter_part(land, PARTS - 1),
            sign: tales.letter_sign(land),
        })
    }

    /// Имя письма и его слова: их же прочтут вслух.
    pub(super) fn letter_told(&self, told: &Told) -> Vec<String> {
        let head = self.lang.text(told.letter.book().title).to_owned();
        vec![head, told.words.clone(), told.sign.clone()]
    }

    pub(super) fn draw_last_words(&self, canvas: &mut Canvas, told: &Told, shown: f64) {
        let middle = STAGE.size.0 / 2;
        let (size, head) = text::squeeze(self.lang.text(told.letter.book().title), 3, 600);
        center(canvas, middle, 14, size, &head, MINT);
        let (x, y, wide, tall) = SHEET;
        canvas.rect(x, y, wide, tall, LEAF);
        canvas.border(x, y, wide, tall, RIM);
        canvas.rect(WORDS.0 - 14, y + 14, 1, tall - 28, RIM);
        let mut sketch = canvas::Canvas::default();
        let feet = Vec2::new(FEET.0.into(), FEET.1.into());
        let calm = self.less_glitch;
        told.author.draw(&mut sketch, feet, ZOOM, shown, calm);
        canvas.sketch(&sketch.list);
        let Author { cat, role, .. } = told.author;
        let narrow = WORDS.0 - 18 - x;
        let name = self.lang.quote(self.lang.text(cat.callsign));
        let (size, name) = text::squeeze(&name, 2, narrow);
        center(canvas, FEET.0, FEET.1 + 16, size, &name, INK);
        center(canvas, FEET.0, FEET.1 + 36, 1, self.lang.text(role), PALE);
        let (size, rows) = text::settle(&told.words, 2, ROOM);
        canvas.rows(WORDS, size, &rows, INK);
        let (size, rows) = text::settle(&told.sign, 2, (ROOM.0, y + tall - SIGN - 8));
        canvas.rows((WORDS.0, SIGN), size, &rows, PALE);
    }
}
