//! Открытка: снимок, подпись, мелкие слова под ней, марка с котиком и штемпель дня. В мире её показывает окно открытки и альбома
//! (`scene/bag/postcard.rs`), в главном меню — альбом (`title/album.rs`), и она же, втрое крупнее, уходит другу.
use crate::{
    album::Snap,
    render::{blend, Canvas},
    scene::{Parcel, Photo},
    text, title,
    title::Rect,
    tr::Lang,
};
use mur_glitch_core::cat::{patch::Embroidery, Look};

/// Бумага, её край и чернила: чёрные и бледные.
pub(crate) const LEAF: u32 = 0xf6e9c8;
pub(crate) const RIM: u32 = 0xa08c78;
pub(crate) const INK: u32 = 0x33242e;
pub(crate) const PALE: u32 = 0x8a7565;

const NAME: &str = "Открытка";
/// Страница альбома, файл которой испорчен.
pub(crate) const TORN: &str = "Этот снимок не открылся";
pub(crate) const COPIED: &str = "Открытка скопирована. Вставь её в чат другу или в папку: Ctrl+V";

/// Размер открытки, снимок на ней и марка. Друг получит её втрое крупнее: пиксели останутся ровными.
pub(crate) const CARD: (i32, i32) = (430, 262);
const VIEW: Rect = (8, 8, 414, 196);
const STAMP: Rect = (364, 180, 54, 68);
const ZOOM: usize = 3;
/// Размер самого снимка.
pub(crate) const SNAPSHOT: (i32, i32) = (VIEW.2, VIEW.3);
/// Где подпись, сколько ей места и где под ней мелкие слова.
const LINE: (i32, i32) = (14, 210);
const ROOM: (i32, i32) = (344, 32);
const NOTE: i32 = 249;
/// Марка: бумага, небо на ней, зубчики и просвет между ними.
const SNOWY: u32 = 0xfffdf6;
const SKY: u32 = 0x9fd6ee;
const TOOTH: (i32, i32) = (4, 7);
/// Штемпель: середина, радиус, краска и насколько она густая из 256.
const MARK: (i32, i32) = (352, 196);
const ROUND: i32 = 16;
const STAIN: (u32, i32) = (0x2b3f78, 200);

/// Кто на марке: котик игрока и что у него вышито.
pub(crate) type Sitter<'a> = (Look, Embroidery<'a>);

/// Что на открытке напечатано.
pub(crate) struct Leaflet<'a> {
    pub view: &'a [u32],
    pub words: String,
    /// Мелким шрифтом под подписью.
    pub note: String,
    /// День на штемпеле.
    pub day: Option<i64>,
}

/// Чем открытка похвастается мелким шрифтом: игра и номер мира, чтобы друг мог заглянуть в такой же.
pub(crate) fn note(lang: Lang, seed: Option<i64>) -> String {
    let brand = lang.text("Мур-Глитч");
    match seed {
        Some(seed) => {
            let number = lang.fill("мир {n}", &[("n", &seed.to_string())]);
            format!("{brand} · {number}")
        }
        None => brand.into(),
    }
}

/// Рамка в точку толщиной.
fn frame(canvas: &mut Canvas, (x, y, wide, tall): Rect, color: u32) {
    canvas.rect(x, y, wide, 1, color);
    canvas.rect(x, y + tall - 1, wide, 1, color);
    canvas.rect(x, y, 1, tall, color);
    canvas.rect(x + wide - 1, y, 1, tall, color);
}

impl<'a> Leaflet<'a> {
    /// Страница альбома. `None` — файл испорчен. Снимок другого размера сделала не игра.
    pub fn of(snap: Option<&'a Snap>, lang: Lang) -> Self {
        match snap.filter(|snap| snap.wide == VIEW.2 as usize) {
            Some(snap) => Self {
                view: &snap.dots,
                words: lang.shown(&snap.words).into_owned(),
                note: note(lang, snap.seed),
                day: Some(snap.day),
            },
            None => Self {
                view: &[],
                words: lang.text(TORN).into(),
                note: note(lang, None),
                day: None,
            },
        }
    }

    /// Картинка для друга.
    pub fn parcel(&self, lang: Lang, sitter: Sitter) -> Parcel {
        let mut dots = vec![0; (CARD.0 * CARD.1) as usize];
        let mut canvas = Canvas::new(&mut dots, CARD);
        canvas.lang = lang;
        self.draw(&mut canvas, sitter);
        let (brand, name) = (lang.text("Мур-Глитч"), lang.text(NAME));
        Parcel::Card {
            photo: Photo {
                dots,
                wide: CARD.0 as usize,
                zoom: ZOOM,
            },
            name: format!("{brand} - {name}"),
        }
    }

    /// Сама открытка: она же ляжет в файл.
    pub fn draw(&self, canvas: &mut Canvas, sitter: Sitter) {
        let (wide, tall) = CARD;
        canvas.rect(0, 0, wide, tall, LEAF);
        frame(canvas, (0, 0, wide, tall), RIM);
        let (x, y, across, down) = VIEW;
        frame(canvas, (x - 1, y - 1, across + 2, down + 2), INK);
        let rows = self.view.chunks_exact(across as usize);
        for (v, row) in (y..y + down).zip(rows) {
            canvas.row(v)[x as usize..][..across as usize].copy_from_slice(row);
        }
        let (size, rows) = text::settle(&self.words, 3, ROOM);
        let high = rows.len() as i32 * (7 * size + 4) - 4;
        let top = LINE.1 + (ROOM.1 - high) / 2;
        canvas.rows((LINE.0, top), size, &rows, INK);
        canvas.label(LINE.0, NOTE, 1, &self.note, PALE);
        draw_stamp(canvas, sitter);
        if let Some(day) = self.day {
            cancel(canvas, day);
        }
    }
}

/// Марка с котиком игрока.
fn draw_stamp(canvas: &mut Canvas, (look, sewn): Sitter) {
    let (x, y, wide, tall) = STAMP;
    let (tooth, step) = TOOTH;
    canvas.rect(x + 2, y + 2, wide - 4, tall - 4, SNOWY);
    for at in (0..wide - tooth).step_by(step as usize) {
        canvas.rect(x + 1 + at, y, tooth, 2, SNOWY);
        canvas.rect(x + 1 + at, y + tall - 2, tooth, 2, SNOWY);
    }
    for at in (0..tall - tooth).step_by(step as usize) {
        canvas.rect(x, y + 2 + at, 2, tooth, SNOWY);
        canvas.rect(x + wide - 2, y + 2 + at, 2, tooth, SNOWY);
    }
    canvas.rect(x + 6, y + 6, wide - 12, tall - 22, SKY);
    let middle = x + wide / 2;
    title::kitty(canvas, (middle, y + tall - 33), look, Some(sewn));
    // Выпускает марки сама планета.
    let planet = canvas.lang.text("Мурра");
    let left = middle - (text::width(planet, 1) - 1) / 2;
    canvas.label(left, y + tall - 12, 1, planet, INK);
}

/// Штемпель дня: круг и три волны поперёк марки.
fn cancel(canvas: &mut Canvas, day: i64) {
    let (u, v) = MARK;
    let (stain, thick) = STAIN;
    let mut blot = |x: i32, y: i32| {
        let dot = &mut canvas.row(y)[x as usize];
        *dot = 0xff00_0000 | blend(*dot, stain, thick);
    };
    for y in -ROUND..=ROUND {
        for x in -ROUND..=ROUND {
            let away = x * x + y * y;
            if (ROUND * ROUND - ROUND..ROUND * ROUND + ROUND).contains(&away) {
                blot(u + x, v + y);
            }
        }
    }
    for wave in 0..3 {
        for x in 0..26 {
            let y = [0, 1, 1, 0, -1, -1][(x / 2 % 6) as usize];
            blot(u - ROUND - 30 + x, v - 7 + 7 * wave + y);
        }
    }
    let day = day.to_string();
    for (row, words) in (0..).zip([canvas.lang.text("День"), day.as_str()]) {
        let half = (text::width(words, 1) - 1) / 2;
        canvas.label(u - half, v - 8 + 10 * row, 1, words, stain);
    }
}
