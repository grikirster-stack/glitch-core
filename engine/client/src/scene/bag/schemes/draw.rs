//! Как выглядит тетрадь. Чертёж и слова — scripts/ui/scheme_book.gd.
use super::{
    super::{
        display::matrix,
        draw::{CELL, DIM, GOOD},
    },
    layout::{ink, toast, Key, Label, List, Sheet, LIST, STAR},
    Area, Page, Scene, SchemeBook,
};
use crate::{
    render::{blend, Canvas},
    screen::Device,
    text, title,
    tr::Lang,
};
use mur_glitch_core::{
    art::{pal, SIZE},
    catalog::{Item, Rgba},
    scheme::{unpack_screen, Part, Scheme, PAGES},
};

/// Чертёж: его бумага и подложка под значком.
const PLAN: u32 = 0x1a1f29;
const UNDER: u32 = 0x0f1217;
/// Значок на чертеже крупнее не бывает: во сколько раз и с каким полем.
const BIGGEST: i32 = 3;
const PAD: i32 = 4;
/// Подпись блока стоит под клеткой.
const TAG: i32 = 9;
/// Букв в строке под окном.
const FOOT: usize = 86;
/// Карандаш у своего названия: нажми и напиши другое.
const PENCIL: [u8; 9] = [2, 5, 9, 18, 36, 72, 144, 160, 192];

impl Scene {
    pub(in crate::scene::bag) fn draw_schemes(&self, canvas: &mut Canvas, book: &SchemeBook) {
        let sheet = self.scheme_sheet(book);
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), title::BORDER, title::BACKGROUND);
        if !self.phone {
            let list = self.lang.text(LIST);
            canvas.label(x + 8, y + 10, 1, list, title::MINT);
            let about = x + 8 + text::width(list, 1) + 12;
            let words = self.lang.text("Логика на лучах: что куда поставить");
            canvas.label(about, y + 10, 1, words, DIM);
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
        for &(key, area) in &sheet.keys {
            self.draw_scheme_key(canvas, &sheet, key, area);
        }
        // На телефоне строки внизу нет.
        if let Some((told, _)) = book.told.as_ref().filter(|_| self.phone) {
            let told = self.lang.shown(told);
            let (Area(x, y, wide, tall), words) = toast(self.shape, &told, self.lang);
            title::panel(canvas, (x, y, wide, tall), STAR, title::BACKGROUND);
            canvas.rows(words.at, words.big, &words.rows, words.ink);
        }
    }

    /// Ответ мира, а без него — чем тетрадь листают.
    fn draw_scheme_foot(&self, canvas: &mut Canvas, (x, y): (i32, i32), book: &SchemeBook) {
        if let Some((told, _)) = &book.told {
            let told = self.lang.shown(told);
            return canvas.label(x, y, 1, &text::cut(&told, FOOT), STAR);
        }
        let way = match self.device {
            Device::Gamepad => {
                let way = "Крестовина - выбрать. A - нажать. LB и RB - листать. B - закрыть";
                self.lang.text(way).into()
            }
            _ => self.tell("ЛКМ - открыть. ↑↓ - листать. N - закрыть. J - журнал"),
        };
        canvas.label(x, y, 1, &way, DIM);
    }

    fn draw_scheme_key(&self, canvas: &mut Canvas, sheet: &Sheet, key: Key, area: Area) {
        let big = if self.phone { 2 } else { 1 };
        let is_hot = self.is_hot() && area.holds(self.pointer);
        let words = match key {
            Key::Page(page) => return self.draw_scheme_row(canvas, page, area, false),
            Key::Advice(page) => {
                return self.draw_scheme_row(canvas, Page::Ready(page), area, true)
            }
            Key::Capture | Key::Paste => return self.draw_scheme_more(canvas, key, area),
            Key::Rename => return self.draw_scheme_pencil(canvas, area),
            Key::Close => "×",
            Key::Journal if self.phone => self.lang.text("Журнал"),
            Key::Journal => self.lang.text("← Журнал"),
            Key::List if self.is_listing() => self.lang.text("Назад"),
            Key::List => self.lang.text("Список"),
            Key::Back => "←",
            Key::Next => "→",
            _ => {
                let mut captions = sheet.captions.iter();
                captions
                    .find(|(known, _)| *known == key)
                    .map_or("", |known| known.1.as_str())
            }
        };
        let Area(x, y, wide, tall) = area;
        title::control(canvas, (x, y, wide, tall), is_hot);
        canvas.centred(area, big, words, title::TEXT);
        if is_hot && self.window.steered {
            canvas.steered(area);
        }
    }

    /// «Запомнить» и «Вставить» в начале списка.
    fn draw_scheme_more(&self, canvas: &mut Canvas, key: Key, area: Area) {
        let Area(x, y, wide, tall) = area;
        let is_hot = self.is_hot() && area.holds(self.pointer);
        let words = match key {
            Key::Capture => ["+ Запомнить мою схему", "+ Запомнить"],
            _ => ["+ Вставить схему по коду", "+ Вставить код"],
        }
        .map(|words| self.lang.text(words));
        let big = if self.phone { 2 } else { 1 };
        let is_wide = text::width(words[0], big) <= wide - 8;
        let border = if is_hot { title::MINT } else { title::BORDER };
        title::panel(
            canvas,
            (x, y, wide, tall),
            border,
            title::shade(is_hot, false),
        );
        let words = words[usize::from(!is_wide)];
        canvas.label(x + 6, y + (tall - 7 * big) / 2, big, words, GOOD);
        if is_hot && self.window.steered {
            canvas.steered(area);
        }
    }

    /// Карандаш справа от своего названия, а под курсором — рамка вокруг обоих.
    fn draw_scheme_pencil(&self, canvas: &mut Canvas, area: Area) {
        let Area(x, y, wide, tall) = area;
        let is_hot = self.is_hot() && area.holds(self.pointer);
        let big = if self.phone { 2 } else { 1 };
        let left = x + wide - 11 * big;
        let top = y + (tall - PENCIL.len() as i32 * big) / 2;
        let ink = if is_hot { title::MINT } else { DIM };
        canvas.symbol(left, top, big, &PENCIL, 8, ink);
        if is_hot && self.window.steered {
            canvas.steered(area);
        } else if is_hot {
            canvas.border(x, y, wide, tall, title::BORDER);
        }
    }

    /// Строка страницы в списке. Совет — без номера и цветом совета.
    fn draw_scheme_row(&self, canvas: &mut Canvas, page: Page, area: Area, is_advice: bool) {
        let big = if self.phone { 2 } else { 1 };
        let Area(x, y, wide, tall) = area;
        let is_hot = self.is_hot() && area.holds(self.pointer);
        self.draw_list_row(canvas, area, page == self.scheme_page, is_hot);
        let title = match page {
            Page::Ready(i) if is_advice => self.lang.text(PAGES[i].title).to_owned(),
            _ => self.scheme_title(page),
        };
        let ink = if is_advice || title.ends_with('★') {
            STAR
        } else {
            title::TEXT
        };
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
        let drawing = Drawing::new(area, scheme);
        let Drawing {
            top, cell, icon, ..
        } = drawing;
        let (columns, rows) = scheme.size();
        for row in top..rows {
            for column in 0..columns {
                let (u, v) = drawing.at((column, row));
                canvas.border(u, v, cell, cell, blend(PLAN, 0xffffff, 10));
            }
        }
        for ray in &scheme.beams {
            let [from, to] = [ray.from, ray.to].map(|end| {
                let (u, v) = drawing.at(end);
                (u + cell / 2, v + cell / 2)
            });
            let color = pal::BEAM[usize::from(ray.color) & 7];
            let wide = (cell as f32 * 0.18).max(4.);
            canvas.hud_line(from, to, wide, Rgba { a: 0.35, ..color });
            canvas.hud_line(from, to, 2., Rgba { a: 1., ..color });
        }
        let inset = (cell - icon) / 2;
        for part in &scheme.parts {
            let (u, v) = drawing.at((part.x, part.y));
            let shown = unpack_screen(part.dir, part.mode);
            let shown = shown.filter(|_| part.item == Item::SCREEN && cell >= 16);
            if let Some((dots, color, _)) = shown {
                // Экран — во всю клетку и с тем, что на нём написано: слово читают прямо в тетради.
                let side = cell / 8 * 8;
                let edge = (cell - side) / 2;
                canvas.rect(u, v, cell, cell, UNDER);
                matrix(canvas, Area(u + edge, v + edge, side, side), &dots, color);
                continue;
            }
            let (u, v) = (u + inset, v + inset);
            canvas.rect(u - 1, v - 1, icon + 2, icon + 2, UNDER);
            self.draw_icon(canvas, part.item, (u, v), icon);
        }
        for ((u, v), tag) in drawing.tags(scheme, self.lang) {
            canvas.outlined(u, v, &tag, STAR);
        }
    }
}

/// Чертёж в рамке: угол, сторона клетки и значка.
#[derive(Clone, Copy)]
pub(super) struct Drawing {
    frame: Area,
    corner: (i32, i32),
    /// Первый непустой ряд: пустые над схемой не рисуем, и блоки крупнее.
    top: i32,
    cell: i32,
    icon: i32,
}

impl Drawing {
    pub fn new(frame: Area, scheme: &Scheme) -> Self {
        let Area(x, y, wide, tall) = frame;
        let top = scheme.parts.iter().map(|part| part.y).min().unwrap_or(0);
        let (columns, rows) = scheme.size();
        let rows = rows - top;
        // Под нижним рядом остаётся место подписям.
        let room = ((wide - 8) / columns).min((tall - 4 - TAG) / rows);
        let zoom = ((room - PAD) / SIZE).clamp(1, BIGGEST);
        // У схемы на пол-экрана клетки мельче значка, и он сжимается вместе с ними.
        let icon = (SIZE * zoom).min(room - 2);
        let cell = room.min(icon + icon / 4 + PAD);
        let left = x + (wide - columns * cell) / 2;
        let high = y + (tall - TAG - rows * cell) / 2 + 1;
        Self {
            frame,
            corner: (left, high),
            top,
            cell,
            icon,
        }
    }

    /// Угол этой клетки схемы.
    fn at(&self, (column, row): (i32, i32)) -> (i32, i32) {
        let (left, high) = self.corner;
        (
            left + column * self.cell,
            high + (row - self.top) * self.cell,
        )
    }

    /// Подписи под клетками на языке игрока. Длинная не налезает на соседнюю: встаёт строкой ниже, если под
    /// блоком пусто.
    pub fn tags(&self, scheme: &Scheme, lang: Lang) -> Vec<((i32, i32), String)> {
        // В мелких клетках им не поместиться.
        if self.cell < SIZE + 2 {
            return Vec::new();
        }
        let tagged = scheme.parts.iter().filter(|part| !part.tag.is_empty());
        let mut tagged: Vec<&Part> = tagged.collect();
        tagged.sort_by_key(|part| (part.y, part.x));
        let low = self.frame.1 + self.frame.3;
        let mut tags: Vec<((i32, i32), String)> = Vec::new();
        for part in tagged {
            let tag = lang.text(&part.tag).to_owned();
            let under = (part.x, part.y + 1);
            let (left, y) = self.at(under);
            let x = left + (self.cell - text::width(&tag, 1)) / 2;
            let is_free = |y: i32| {
                let mut beside = tags.iter().filter(|((_, v), _)| *v == y);
                beside.all(|((u, _), tag)| u + text::width(tag, 1) < x)
            };
            let is_open = !scheme.parts.iter().any(|other| (other.x, other.y) == under);
            let has_room = is_open && y + 2 * TAG <= low;
            let is_lower = !is_free(y) && has_room && is_free(y + TAG);
            tags.push(((x, y + if is_lower { TAG } else { 0 }), tag));
        }
        tags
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
