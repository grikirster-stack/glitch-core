//! Лист «Узоры»: картинки, по которым вышивают. У грудки и у шапки они свои, ещё один может прислать друг.
//! Выбранный узор ложится на ткань точками, рисунка и ниток он не трогает.
use super::{
    super::{centered, panel, primary, shade, Rect, BORDER, GOLD, INK, LIGHT, MINT, TEXT},
    draw, Editor,
    Spot::{self, *},
};
use crate::{render::Canvas, text, tr::Lang, worlds::atelier, App};
use mur_glitch_core::atelier::{
    gifts::{self, Gift, Taken},
    guides::guide_left,
};

/// На телефоне письмо уходит через «Поделиться», на компьютере ложится в буфер обмена.
const ANDROID: bool = cfg!(target_os = "android");
const LETTER: &str = "Вышей мой узор в «Мур-Глитче»! Скопируй это сообщение, открой «Ателье», нажми «Узоры» и «Принять от друга».";
pub(super) const SENT: &str = "Отправь другу. В ателье он нажмёт «Узоры» и «Принять от друга».";
pub(super) const COPIED: &str =
    "Скопировано: вставь в чат другу. В ателье он нажмёт «Узоры» и «Принять от друга».";
pub(super) const TIP: &str = "Выбери узор и вышивай по точкам. Друг прислал свой? Скопируй его сообщение и нажми «Принять от друга».";
pub(super) const FULL: &str = "Узоров от друзей уже 12. Нажми «Убрать», потом на лишний.";

/// Точки под вышивкой.
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Hint {
    /// Имя узора из игры. Узор друга приходит без имени.
    pub name: Option<&'static str>,
    pub cells: Vec<u8>,
}

impl From<&Gift> for Hint {
    fn from(gift: &Gift) -> Self {
        Self {
            name: None,
            cells: gift.cells().to_vec(),
        }
    }
}

/// Место плитки и клетка рисунка на ней. Узоров немного — они крупнее. Между плитками по четыре точки,
/// а крайние стоят вровень с кнопками.
fn tile(i: usize, count: usize) -> (Rect, i32) {
    let (columns, rows, side) = match count {
        ..=10 => (5, 2, 10),
        11..=18 => (6, 3, 7),
        _ => (8, 4, 5),
    };
    let left = |column| 24 + column * 596 / columns;
    let top = |row| 58 + row * 244 / rows;
    let (column, row) = (i as i32 % columns, i as i32 / columns);
    let (x, y) = (left(column), top(row));
    ((x, y, left(column + 1) - x - 4, top(row + 1) - y - 4), side)
}

impl Editor {
    /// Что лежит на листе: узоры из игры, за ними узоры друзей.
    pub(super) fn patterns(&self) -> Vec<Hint> {
        let ready = (0..).map_while(|i| self.guides.get(self.canvas, i));
        let ready = ready.map(|guide| Hint {
            name: Some(guide.name),
            cells: guide.cells(),
        });
        let gifts = self.gifts.iter();
        let gifts = gifts.filter(|gift| gift.canvas() == self.canvas);
        ready.chain(gifts.map(Hint::from)).collect()
    }

    pub(super) fn tile(&self, i: usize) -> Rect {
        tile(i, self.patterns().len() + 1).0
    }

    pub(super) fn sheet_spots(&self) -> Vec<Spot> {
        let patterns = self.patterns();
        let mut spots = vec![Accept, Leave];
        if patterns.iter().any(|hint| hint.name.is_none()) {
            spots.push(Forget);
        }
        spots.extend((0..=patterns.len()).map(Tile));
        spots
    }

    /// Плитка узора, который сейчас на ткани.
    fn chosen(&self) -> usize {
        let patterns = self.patterns();
        let place = |hint| patterns.iter().position(|other| other == hint);
        self.guide.as_ref().and_then(place).map_or(0, |i| i + 1)
    }

    pub(super) fn open_sheet(&mut self) {
        self.sheet = true;
        self.focus = Tile(self.chosen());
    }

    pub(super) fn close_sheet(&mut self) {
        self.sheet = false;
        self.confirm = false;
        self.focus = Patterns;
    }

    /// Положить узор на ткань. С крестовины вышивать начинают прямо с первой точки.
    pub(super) fn choose(&mut self, tile: usize) {
        let pattern = tile.checked_sub(1);
        self.lay(pattern.and_then(|i| self.patterns().into_iter().nth(i)));
    }

    fn lay(&mut self, hint: Option<Hint>) {
        self.close_sheet();
        let first = |hint: &Hint| hint.cells.iter().position(|&color| color != 0);
        self.focus = hint.as_ref().and_then(first).map_or(Patterns, Cell);
        self.guide = hint;
    }

    pub(super) fn guide_note(&self) -> Option<String> {
        let hint = self.guide.as_ref()?;
        let left = guide_left(self.state.cells(self.canvas), &hint.cells);
        Some(match hint.name {
            _ if left > 0 => format!("Вышивай по точкам: осталось {left}."),
            Some(name) => format!("Схема «{name}» вышита!"),
            None => "Узор друга вышит!".into(),
        })
    }

    pub(super) fn draw_sheet(&self, c: &mut Canvas<'_>, pointed: Option<Spot>) {
        let lang = c.lang;
        c.label(24, 24, 2, lang.text("Узоры"), MINT);
        let patterns = self.patterns();
        let chosen = self.chosen();
        for i in 0..=patterns.len() {
            let hint = i.checked_sub(1).map(|i| &patterns[i]);
            let name = match hint {
                None => "без точек",
                Some(Hint { name, .. }) => name.unwrap_or("от друга"),
            };
            // Пока спрашиваем, какой убрать, узоры из игры не в счёт.
            let is_off = self.confirm && hint.is_none_or(|hint| hint.name.is_some());
            let hot = pointed == Some(Tile(i));
            let (area, side) = tile(i, patterns.len() + 1);
            let edge = if hot {
                MINT
            } else if self.confirm && !is_off {
                crate::title::CONFIRM
            } else if i == chosen && !self.confirm {
                GOLD
            } else {
                BORDER
            };
            panel(c, area, edge, shade(hot, false));
            let (x, y, w, h) = area;
            let empty = vec![0; self.state.cells(self.canvas).len()];
            let cells = hint.map_or(&empty, |hint| &hint.cells);
            let tall = cells.len() as i32 / 8 * side;
            let (left, top) = (x + (w - 8 * side) / 2, y + (h - 12 - tall) / 2);
            c.rect(left - 1, top - 1, 8 * side + 1, tall + 1, draw::CLOTH);
            for (cell, &color) in cells.iter().enumerate().filter(|(_, color)| **color != 0) {
                let (a, b) = (cell as i32 % 8 * side, cell as i32 / 8 * side);
                c.rect(left + a, top + b, side - 1, side - 1, draw::rgb(color));
            }
            let ink = if is_off {
                LIGHT
            } else if i == chosen {
                GOLD
            } else {
                TEXT
            };
            let name = text::cut(lang.text(name), (w as usize - 4) / 6);
            centered(c, x + w / 2, y + h - 11, 1, &name, ink);
        }

        let button = |c: &mut Canvas<'_>, spot, name, on, fill| {
            let hot = pointed == Some(spot);
            draw::button(c, self.rect(spot), name, on, hot, fill);
        };
        button(c, Accept, "Принять от друга", false, INK);
        if patterns.iter().any(|hint| hint.name.is_none()) {
            button(c, Forget, "Убрать", self.confirm, INK);
        }
        let area @ (x, y, w, h) = self.rect(Leave);
        panel(c, area, MINT, primary(pointed == Some(Leave), false));
        let back = lang.text("Назад");
        centered(c, x + w / 2, y + (h - 7) / 2, 1, back, TEXT);
        let (note, color) = if self.confirm {
            ("Нажми на узор друга, который больше не нужен.", GOLD)
        } else if self.note.is_empty() {
            (TIP, LIGHT)
        } else {
            (self.note.as_str(), GOLD)
        };
        draw::note(c, note, color);
    }
}

impl App {
    fn editor(&mut self) -> Option<&mut Editor> {
        self.menu.as_mut()?.atelier.as_deref_mut()
    }

    /// Рисунок с холста уходит другу письмом.
    pub(super) fn share_pattern(&mut self) {
        let lang = Lang::from_code(&self.profile.language);
        let Some(ed) = self.editor() else { return };
        let Some(gift) = ed.state.gift(ed.canvas) else {
            ed.note = "Сначала вышей что-нибудь: отправлять пока нечего.".into();
            return;
        };
        ed.note = if ANDROID { SENT } else { COPIED }.into();
        // Код на своей строке и последним: так он не слипнется со словами.
        self.letter = Some(format!("{}\n{}", lang.text(LETTER), gift.code()));
    }

    /// Легло ли письмо в буфер обмена. `false` — открыто не ателье.
    pub(in crate::title) fn pattern_shared(&mut self, done: bool) -> bool {
        let Some(ed) = self.editor() else {
            return false;
        };
        if !done {
            ed.note = "Не скопировалось. Нажми ещё раз".into();
        }
        true
    }

    /// Сообщение друга пришло от системы. Узор из него сразу ложится на ткань.
    pub(in crate::title) fn accept_pattern(&mut self, message: &str) {
        if self.editor().is_none() {
            return;
        }
        let answer = Gift::decode(message);
        let answer = answer.map_err(String::from).and_then(|gift| {
            let take = |gifts: &mut Vec<Gift>| gifts::take(gifts, gift);
            let kept = atelier::change_gifts(&self.worlds, self.saves.as_deref(), take);
            let kept = kept.map_err(|_| "Узор не записался. Попробуй ещё раз.");
            Ok((gift, kept?))
        });
        let Some(ed) = self.editor() else { return };
        let (gift, (gifts, taken)) = match answer {
            Ok(answer) => answer,
            Err(why) => {
                ed.note = why;
                return;
            }
        };
        ed.gifts = gifts;
        if ed.canvas != gift.canvas() {
            ed.canvas = gift.canvas();
            ed.guide = None;
        }
        ed.note = match taken {
            Taken::Full => FULL,
            Taken::New => "Узор друга на ткани. Вышивай по точкам!",
            Taken::Known => "Такой узор уже есть. Вышивай по точкам!",
        }
        .into();
        if taken != Taken::Full {
            ed.lay(Some(Hint::from(&gift)));
        }
    }

    /// Убрать узор друга с листа. Вышитое по нему остаётся.
    pub(super) fn forget_pattern(&mut self, tile: usize) {
        let Some(ed) = self.editor() else { return };
        let canvas = ed.canvas;
        let hint = tile
            .checked_sub(1)
            .and_then(|i| ed.patterns().into_iter().nth(i));
        let Some(hint) = hint.filter(|hint| hint.name.is_none()) else {
            ed.confirm = true;
            return;
        };
        let left = atelier::change_gifts(&self.worlds, self.saves.as_deref(), |gifts| {
            gifts.retain(|gift| gift.canvas() != canvas || gift.cells() != hint.cells);
        });
        let Some(ed) = self.editor() else { return };
        let Ok((gifts, ())) = left else {
            ed.note = "Узор не убрался. Попробуй ещё раз.".into();
            return;
        };
        ed.gifts = gifts;
        if ed.guide.as_ref() == Some(&hint) {
            ed.guide = None;
        }
        ed.focus = Tile(tile.min(ed.patterns().len()));
        ed.note = "Узор убран. Твоя вышивка осталась.".into();
    }
}
