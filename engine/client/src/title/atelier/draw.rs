//! Оба холста начинаются в одной точке. Вся клетка, включая край, принимает мазок.
use super::super::{centered, panel, portrait, Rect, BORDER, GOLD, INK, LIGHT, MINT, TEXT};
use super::{Editor, Purchase, Spot};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{
    atelier::Canvas::{Chest, Hat},
    cat::patch::{Glow, Stitch},
    dna::PALETTE,
    profile::Profile,
};
use Spot::*;

const COLORS: [&str; 16] = [
    "Ластик",
    "Белый",
    "Чёрный",
    "Серый",
    "Красный",
    "Оранжевый",
    "Жёлтый",
    "Салатовый",
    "Зелёный",
    "Бирюзовый",
    "Голубой",
    "Синий",
    "Фиолетовый",
    "Розовый",
    "Коричневый",
    "Персиковый",
];
pub(super) const CLOTH: u32 = 0x232b3e;
const NIGHT: u32 = 0x0c1424;

pub(super) fn button(c: &mut Canvas<'_>, area: Rect, name: &str, on: bool, hot: bool, fill: u32) {
    let name = c.lang.shown(name).into_owned();
    let edge = if hot {
        MINT
    } else if on {
        GOLD
    } else {
        BORDER
    };
    let fill = if hot {
        crate::title::shade(true, false)
    } else {
        fill
    };
    panel(c, area, edge, fill);
    let (x, y, w, h) = area;
    let ink = if on { GOLD } else { TEXT };
    centered(c, x + w / 2, y + (h - 7) / 2, 1, &name, ink);
}

/// Строка под холстом: что сейчас происходит или что делать дальше.
pub(super) fn note(c: &mut Canvas<'_>, words: &str, color: u32) {
    // Заметки ателье ядро и клиент пишут по-русски: здесь они на языке игрока.
    let words = c.lang.shown(words);
    panel(c, (306, 305, 310, 36), BORDER, INK);
    let lines = text::wrap(&words, 48);
    let y = 319 - 5 * (lines.len().min(3) as i32 - 1);
    for (i, line) in lines.iter().take(3).enumerate() {
        centered(c, 461, y + i as i32 * 10, 1, &text::cut(line, 48), color);
    }
}

impl Editor {
    pub(super) fn rect(&self, spot: Spot) -> Rect {
        let grid =
            |x, y, i: i32, cols, side| (x + i % cols * side, y + i / cols * side, side, side);
        match spot {
            Cell(i) => grid(24, 58, i as i32, 8, 34),
            Swatch(i) => grid(312, 84, i32::from(i), 4, 38),
            Tab(Chest) => (136, 16, 78, 35),
            Tab(Hat) => (218, 16, 78, 35),
            Patterns => (478, 16, 67, 35),
            Share => (549, 16, 67, 35),
            Wear(i) => (490 + i as i32 * 40, 218, 36, 36),
            Spool => (306, 267, 164, 34),
            Shine => (478, 267, 138, 34),
            Clear => (24, 304, 104, 37),
            Crew => (132, 304, 92, 37),
            Back | Leave => (228, 304, 68, 37),
            Tile(i) => self.tile(i),
            Accept => (24, 304, 124, 37),
            Forget => (152, 304, 72, 37),
        }
    }

    pub(in crate::title) fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        self.spots().into_iter().find(|&spot| {
            let (u, v, w, h) = self.rect(spot);
            (u..u + w).contains(&x) && (v..v + h).contains(&y)
        })
    }

    fn draw_tabs(&self, c: &mut Canvas<'_>, pointed: Option<Spot>) {
        let lang = c.lang;
        for (tab, label) in [(Chest, "Грудка"), (Hat, "Шапка")] {
            let spot = Tab(tab);
            let area @ (x, y, w, h) = self.rect(spot);
            crate::title::toggle(c, area, self.canvas == tab, pointed == Some(spot));
            centered(c, x + w / 2, y + (h - 7) / 2, 1, lang.text(label), TEXT);
        }
    }

    pub(in crate::title) fn draw(
        &self,
        c: &mut Canvas<'_>,
        profile: &Profile,
        tick: u64,
        pointed: Option<Spot>,
    ) {
        let lang = c.lang;
        panel(c, (12, 8, 616, 344), BORDER, crate::title::BACKGROUND);
        self.draw_tabs(c, pointed);
        if self.sheet {
            return self.draw_sheet(c, pointed);
        }
        c.symbol(25, 24, 2, &[127, 34, 62, 62, 62, 34, 127], 7, GOLD);
        c.rect(30, 29, 6, 4, MINT);
        // «Costurero» и «Terzihane» крупно заехали бы на вкладку.
        let (size, title) = text::squeeze(lang.text("Ателье"), 2, 84);
        c.label(48, 31 - 7 * size / 2, size, &title, MINT);
        let (free, total) = (self.state.free(), self.state.threads());
        let (free_count, all) = (free.to_string(), total.to_string());
        let slots = [("free", free_count.as_str()), ("total", all.as_str())];
        let count = lang.fill("Нитки: {free} из {total}", &slots);
        let ink = if free == 0 { GOLD } else { MINT };
        centered(c, 388, 17, 1, &text::cut(&count, 26), ink);
        let fish = lang.shown(&format!("Рыбки: {}", self.fish)).into_owned();
        centered(c, 388, 32, 1, &text::cut(&fish, 26), GOLD);
        c.rect(306, 47, 164, 4, BORDER);
        c.rect(
            306,
            47,
            (164. * free as f64 / total as f64).round() as i32,
            4,
            ink,
        );

        let button = |c: &mut Canvas<'_>, spot, name: &str, on, fill| {
            button(c, self.rect(spot), name, on, pointed == Some(spot), fill);
        };
        button(c, Patterns, "Узоры", self.guide.is_some(), INK);
        button(c, Share, "Отправить", false, INK);
        let cells = self.state.cells(self.canvas);
        let guide = self.guide.as_ref();
        let guide = guide.filter(|hint| hint.cells.len() == cells.len());
        for (i, &color) in cells.iter().enumerate() {
            let area @ (x, y, s, _) = self.rect(Cell(i));
            let edge = if pointed == Some(Cell(i)) {
                MINT
            } else {
                BORDER
            };
            c.rect(x, y, s, s, edge);
            c.rect(x + 1, y + 1, s - 2, s - 2, CLOTH);
            if color == 0 {
                c.rect(x + s / 2 - 1, y + s / 2 - 1, 2, 2, BORDER);
            } else {
                stitch(c, profile, area, false, color);
            }
            // На пустой ткани полупрозрачная точка. Ошибку отмечаем яркой точкой в рамке.
            let want = guide.map_or(0, |hint| hint.cells[i]);
            if want != 0 && want != color {
                let side = s * 3 / 10;
                let d = (s - side) / 2;
                let mut ink = rgb(want);
                if color == 0 {
                    ink = blend(CLOTH, ink, 159);
                } else {
                    c.rect(x + d - 2, y + d - 2, side + 4, side + 4, 0x0d0d14);
                }
                c.rect(x + d, y + d, side, side, ink);
            }
        }
        if self.canvas == Hat {
            centered(c, 160, 224, 1, lang.text("Шапка одна на все наряды."), GOLD);
            let shared = lang.text("Нитки общие с рисунком на грудке.");
            centered(c, 160, 242, 1, shared, LIGHT);
        }

        panel(c, (306, 58, 164, 204), BORDER, INK);
        centered(c, 388, 69, 1, lang.text("Палитра"), LIGHT);
        for i in 0..16 {
            let spot = Swatch(i);
            let area @ (x, y, s, _) = self.rect(spot);
            let edge = if pointed == Some(spot) {
                MINT
            } else if i == self.color {
                GOLD
            } else {
                INK
            };
            panel(c, (x, y, s, s), edge, edge);
            c.rect(x + 3, y + 3, s - 6, s - 6, NIGHT);
            if i == 0 {
                c.symbol(x + 12, y + 12, 2, &[65, 34, 20, 8, 20, 34, 65], 7, LIGHT);
            } else {
                stitch(c, profile, area, true, i);
            }
        }
        centered(c, 388, 244, 1, lang.text(COLORS[self.color as usize]), GOLD);

        panel(c, (478, 58, 138, 204), BORDER, NIGHT);
        c.rect(509, 188, 78, 3, INK);
        portrait::cat(c, (548, 136), profile, tick, false);
        centered(c, 548, 202, 1, lang.text("Наряд"), LIGHT);
        let outfits = self.state.outfits();
        for i in 0..outfits {
            button(
                c,
                Wear(i),
                ["1", "2", "3"][i],
                self.state.outfit() == i,
                INK,
            );
        }
        if outfits < 3 {
            button(
                c,
                Wear(outfits),
                "+",
                self.armed == Some(Purchase::Outfit),
                INK,
            );
        }
        if self.state.threads() < self.state.cap() {
            let price = self.state.spool_price();
            let shade = if price > self.fish {
                crate::title::BACKGROUND
            } else {
                INK
            };
            let price = price.to_string();
            let spool = lang.fill("+8 ниток за {price} рыбок", &[("price", &price)]);
            button(c, Spool, &spool, false, shade);
        } else {
            centered(c, 388, 281, 1, lang.text("Ниток хватает"), MINT);
        }
        let count = profile.shiny_threads.count_ones().to_string();
        button(
            c,
            Shine,
            &lang.fill("Блёстка  {count}/5", &[("count", &count)]),
            matches!(self.armed, Some(Purchase::Shine(_))),
            INK,
        );
        if self.confirm {
            crate::title::wide_button(
                c,
                self.rect(Clear),
                lang.text("Точно?"),
                pointed == Some(Clear),
                crate::title::CONFIRM,
            );
        } else {
            let clear = if self.failed {
                "Без сохранения"
            } else if self.canvas == Hat {
                "Распороть шапку"
            } else {
                "Распороть всё"
            };
            button(c, Clear, clear, false, INK);
        }
        let crew = if self.crew == 0 {
            "Хозяйству: нет".into()
        } else {
            format!("Хозяйству: {}", self.crew)
        };
        button(c, Crew, &crew, self.crew != 0, INK);
        crate::title::wide_button(
            c,
            self.rect(Back),
            lang.text("Готово"),
            true,
            crate::title::primary(pointed == Some(Back), false),
        );
        let progress;
        let (words, color) = if self.confirm {
            let warning = if self.failed {
                "Выйти без сохранения? «Готово» повторит запись"
            } else if self.canvas == Hat {
                "Рисунок на шапке исчезнет. Нитки вернутся"
            } else {
                "Рисунок на грудке исчезнет. Нитки вернутся"
            };
            (c.lang.text(warning), GOLD)
        } else if self.failed {
            (lang.text("Не записано. «Готово» — повторить"), 0xff9a94)
        } else if self.note.is_empty() {
            progress = self.guide_note().or_else(|| {
                if self.state.threads() < self.state.cap() && self.fish < self.state.spool_price() {
                    Some("Рыбки дают за задания котиков, птиц и ночи.".into())
                } else if self.thanks > 0 {
                    Some(format!("«Спасибо» за показы в Мурграде: {}", self.thanks))
                } else {
                    None
                }
            });
            (
                progress.as_deref().unwrap_or(
                    "Одна клетка — одна нитка. Перекрашивай даром. Крестик вернёт нитку.",
                ),
                LIGHT,
            )
        } else {
            (self.note.as_str(), GOLD)
        };
        note(c, words, color);
    }
}

pub(super) fn rgb(color: u8) -> u32 {
    let shade = PALETTE[color as usize];
    let [r, g, b] = [shade.r, shade.g, shade.b].map(|v| (v * 255.).round() as u8);
    u32::from_be_bytes([0, r, g, b])
}

/// Как у котика, у одного цвета могут быть и искра света, и блик блестящей нитки.
fn stitch(c: &mut Canvas<'_>, profile: &Profile, (x, y, w, _): Rect, big: bool, color: u8) {
    let pad = if big { 4 } else { 2 };
    c.rect(x + pad, y + pad, w - 2 * pad, w - 2 * pad, rgb(color));
    let sample = Stitch {
        cells: &[color],
        light: profile.light_threads,
        shine: profile.shiny_threads,
    };
    for run in sample.runs() {
        if run.glow != Glow::None {
            c.rect(x + w - 13, y + 8, 5, 5, NIGHT);
            c.rect(x + w - 12, y + 9, 3, 3, TEXT);
            if big {
                c.rect(x + w - 15, y + 10, 9, 1, TEXT);
                c.rect(x + w - 11, y + 6, 1, 9, TEXT);
            }
        }
        if run.shine != 0 {
            let length = if big { 8 } else { 5 };
            for i in 0..length {
                c.rect(x + pad + 3 + i, y + w - pad - 5 - i, 3, 3, NIGHT);
                c.rect(x + pad + 4 + i, y + w - pad - 4 - i, 1, 1, TEXT);
            }
        }
    }
}

#[test]
fn the_atelier_keeps_the_chosen_stripe_when_the_other_tab_is_hovered() {
    use crate::{App, HEIGHT, WIDTH};

    let dir = std::env::temp_dir().join(format!("mur-atelier-tabs-{}", std::process::id()));
    let mut app = App::game(&dir).unwrap().at_menu();
    app.open_atelier();
    let mut pixels = vec![0; WIDTH * HEIGHT];
    let area = |app: &App, tab| {
        let menu = app.menu.as_ref().unwrap();
        menu.atelier.as_ref().unwrap().rect(Tab(tab))
    };
    let mut stripe = |app: &App, tab| {
        app.render(&mut pixels);
        let (x, y, w, h) = area(app, tab);
        pixels[(y + h - 2) as usize * WIDTH + (x + w / 2) as usize] == 0xff000000 | MINT
    };
    let (x, y, w, h) = area(&app, Hat);
    let (x, y) = (x + w / 2, y + h / 2);
    app.hover(x, y);
    assert!(stripe(&app, Chest));
    assert!(!stripe(&app, Hat));
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
    assert!(!stripe(&app, Chest));
    assert!(stripe(&app, Hat));
    std::fs::remove_dir_all(dir).unwrap();
}
