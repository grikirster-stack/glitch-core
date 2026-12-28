//! Как выглядит тетрадь. Цвета и слова — scripts/ui/scheme_book.gd.
use super::{
    super::{
        draw::{CELL, DIM, HELD, PAPER},
        journal::{CHOSEN, FRAME, GOLD, HOVER},
    },
    layout::{ink, Key, Label, List, Sheet, LIST, STAR},
    Area, Scene, SchemeBook,
};
use crate::{
    render::{blend, Canvas},
    screen::Device,
    text,
};
use mur_glitch_core::{
    art::{pal, SIZE},
    catalog::Rgba,
    scheme::Scheme,
};

/// Чертёж: его бумага и подложка под значком.
const PLAN: u32 = 0x1a1f29;
const UNDER: u32 = 0x0f1217;
/// «Построить» и её рамка.
const GO: (u32, u32) = (0x294d33, 0x8cf299);
/// Значок на чертеже крупнее не бывает: во сколько раз и с каким полем.
const BIGGEST: i32 = 3;
const PAD: i32 = 4;
/// Подпись блока стоит под клеткой.
const TAG: i32 = 9;

impl Scene {
    pub(in crate::scene::bag) fn draw_schemes(&self, canvas: &mut Canvas, book: &SchemeBook) {
        let sheet = self.scheme_sheet(book);
        let Area(x, y, wide, tall) = sheet.frame;
        canvas.rect(x, y, wide, tall, PAPER);
        if !self.phone {
            canvas.border(x, y, wide, tall, FRAME);
            canvas.label(x + 8, y + 10, 1, LIST, GOLD);
            let about = x + 8 + text::width(LIST, 1) + 12;
            canvas.label(about, y + 10, 1, "Логика на лучах: что куда поставить", DIM);
            self.draw_scheme_foot(canvas, (x + 8, y + tall - 13), book);
        }
        if let Some(list) = sheet.list {
            draw_scroll(canvas, list, book.first);
        }
        if let Some(plan) = sheet.plan {
            self.draw_scheme(canvas, plan, &book.scheme);
        }
        for words in &sheet.words {
            canvas.rows(words.at, words.big, &words.rows, words.ink);
        }
        self.draw_needs(canvas, &sheet);
        for (key, area) in sheet.keys {
            self.draw_scheme_key(canvas, key, area);
        }
    }

    /// Ответ мира, а без него — чем тетрадь листают.
    fn draw_scheme_foot(&self, canvas: &mut Canvas, (x, y): (i32, i32), book: &SchemeBook) {
        if let Some((told, _)) = &book.told {
            return canvas.label(x, y, 1, told, STAR);
        }
        let way = match self.device {
            Device::Gamepad => {
                "Крестовина - выбрать. A - нажать. LB и RB - листать. B - закрыть".into()
            }
            _ => {
                let way = "ЛКМ - открыть. ↑↓ - листать. N - закрыть. J - журнал";
                self.labels().line(way)
            }
        };
        canvas.label(x, y, 1, &way, DIM);
    }

    fn draw_scheme_key(&self, canvas: &mut Canvas, key: Key, area: Area) {
        let big = if self.phone { 2 } else { 1 };
        let is_hot = self.is_hot() && area.holds(self.pointer);
        let (paper, edge) = if key == Key::Build { GO } else { (CELL, FRAME) };
        let words = match key {
            Key::Page(page) => return self.draw_scheme_row(canvas, page, area),
            Key::Close => "×",
            Key::Journal if self.phone => "Журнал",
            Key::Journal => "← Журнал",
            Key::List if self.is_listing() => "Назад",
            Key::List => "Список",
            Key::Back => "←",
            Key::Next => "→",
            Key::Build if self.world.is_workshop() => "Поставить схему",
            Key::Build => "Построить по схеме",
            Key::Drop => "Убрать призрак",
        };
        let Area(x, y, wide, tall) = area;
        let paper = blend(paper, 0xffffff, if is_hot { 30 } else { 0 });
        canvas.rect(x, y, wide, tall, paper);
        canvas.border(x, y, wide, tall, blend(paper, edge, 160));
        canvas.centred(area, big, words, GOLD);
        if is_hot && self.window.steered {
            canvas.steered(area);
        }
    }

    fn draw_scheme_row(&self, canvas: &mut Canvas, page: usize, area: Area) {
        let big = if self.phone { 2 } else { 1 };
        let Area(x, y, wide, tall) = area;
        let is_hot = self.is_hot() && area.holds(self.pointer);
        if page == self.scheme_page {
            canvas.rect(x, y, wide, tall, CHOSEN);
            canvas.rect(x, y, 2 * big, tall, HELD);
        } else if is_hot {
            canvas.rect(x, y, wide, tall, HOVER);
        } else if self.phone {
            canvas.rect(x, y, wide, tall, CELL);
        }
        let title = self.scheme_title(page);
        let ink = if title.ends_with('★') { STAR } else { GOLD };
        let title = text::cut(&title, text::fit((wide - 8) / big + 1));
        canvas.label(x + 6, y + (tall - 7 * big) / 2, big, &title, ink);
        if is_hot && self.window.steered {
            canvas.steered(area);
        }
    }

    /// Блоки, которые нужны, и сколько их.
    fn draw_needs(&self, canvas: &mut Canvas, sheet: &Sheet) {
        for need in &sheet.needs {
            let Area(x, y, side, _) = need.icon;
            let (count, color) = (format!("×{}", need.count), ink(need.is_enough));
            self.draw_icon(canvas, need.item, (x, y), side);
            match need.label {
                Label::Beside(big) => {
                    canvas.label(x + side + 1, y + (side - 7 * big) / 2, big, &count, color);
                }
                Label::Over => {
                    let left = x + side + 1 - text::width(&count, 1);
                    canvas.outlined(left, y + side - 8, &count, color);
                }
            }
        }
    }

    /// Чертёж посередине рамки: сетка, лучи своих цветов, поверх — блоки и их подписи.
    fn draw_scheme(&self, canvas: &mut Canvas, area: Area, scheme: &Scheme) {
        let Area(x, y, wide, tall) = area;
        canvas.rect(x, y, wide, tall, PLAN);
        canvas.border(x, y, wide, tall, blend(PLAN, 0xffffff, 20));
        // Пустые ряды над схемой не рисуем: блоки станут крупнее.
        let top = scheme.parts.iter().map(|part| part.y).min().unwrap_or(0);
        let (columns, rows) = scheme.size();
        let Drawing { corner, cell, icon } = Drawing::new(area, (columns, rows - top));
        let at =
            |(column, row): (i32, i32)| (corner.0 + column * cell, corner.1 + (row - top) * cell);
        for row in top..rows {
            for column in 0..columns {
                let (u, v) = at((column, row));
                canvas.border(u, v, cell, cell, blend(PLAN, 0xffffff, 10));
            }
        }
        for ray in &scheme.beams {
            let [from, to] = [ray.from, ray.to].map(|end| {
                let (u, v) = at(end);
                (u + cell / 2, v + cell / 2)
            });
            let color = pal::BEAM[usize::from(ray.color) & 7];
            let wide = (cell as f32 * 0.18).max(4.);
            canvas.hud_line(from, to, wide, Rgba { a: 0.35, ..color });
            canvas.hud_line(from, to, 2., Rgba { a: 1., ..color });
        }
        let inset = (cell - icon) / 2;
        for part in &scheme.parts {
            let (u, v) = at((part.x, part.y));
            let (u, v) = (u + inset, v + inset);
            canvas.rect(u - 1, v - 1, icon + 2, icon + 2, UNDER);
            self.draw_icon(canvas, part.item, (u, v), icon);
        }
        for part in scheme.parts.iter().filter(|part| !part.tag.is_empty()) {
            let (u, v) = at((part.x, part.y + 1));
            let left = u + (cell - text::width(&part.tag, 1)) / 2;
            canvas.outlined(left, v, &part.tag, STAR);
        }
    }
}

/// Чертёж в рамке: угол, сторона клетки и значка.
struct Drawing {
    corner: (i32, i32),
    cell: i32,
    icon: i32,
}

impl Drawing {
    fn new(Area(x, y, wide, tall): Area, (columns, rows): (i32, i32)) -> Self {
        // Под нижним рядом остаётся место подписям.
        let room = ((wide - 8) / columns).min((tall - 4 - TAG) / rows);
        let zoom = ((room - PAD) / SIZE).clamp(1, BIGGEST);
        let icon = SIZE * zoom;
        let cell = room.min(icon + icon / 4 + PAD);
        let left = x + (wide - columns * cell) / 2;
        let top = y + (tall - TAG - rows * cell) / 2 + 1;
        Self {
            corner: (left, top),
            cell,
            icon,
        }
    }
}

/// Полоска прокрутки справа от списка.
fn draw_scroll(canvas: &mut Canvas, list: List, first: usize) {
    let List {
        area: Area(x, y, wide, tall),
        shown,
        all,
        ..
    } = list;
    if all <= shown {
        return;
    }
    let part = |rows: usize| tall * rows as i32 / all as i32;
    canvas.rect(x + wide + 2, y, 2, tall, CELL);
    canvas.rect(x + wide + 2, y + part(first), 2, part(shown), DIM);
}
