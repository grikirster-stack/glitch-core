//! Альбом истории в главном меню (docs/adr/0039-answer-me.md, пятьдесят шестой проход). Рядом с котиком лежит карточка с
//! последним снимком: её узнает и тот, кто не читает. Нажал — и листай всё, что игра сняла за тебя, не входя ни в какой мир.
//! Пока снимков нет, нет и карточки.
#[cfg(test)]
mod tests;

use super::{
    button, page, panel, portrait::embroidery, primary, shade, wide_button, Rect, GOLD, LIGHT, MINT,
};
use crate::{
    album::{Snap, NAME},
    leaflet::{Leaflet, CARD, COPIED, INK, LEAF, RIM},
    narrator::{Line, Rank},
    render::Canvas,
    scene::{Parcel, Sending, SEND, WRITES},
    text, Action, App,
};
use mur_glitch_core::{
    cat::Look,
    profile::Profile,
    sound::{Cue, Sound},
};
use std::sync::Arc;

/// Карточка в меню и снимок на ней.
pub(super) const PLACE: Rect = (246, 122, 68, 50);
const PICTURE: (i32, i32) = (60, 28);
/// Открытка на странице и ряд кнопок под ней.
const LEAFLET: (i32, i32) = (105, 46);
const BACK: Rect = (20, 316, 110, 36);
const PREVIOUS: Rect = (142, 316, 46, 36);
const NEXT: Rect = (244, 316, 46, 36);
const SHARE: Rect = (302, 316, 318, 36);

/// Что нажимают на странице.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Back,
    /// Прежний снимок и следующий.
    Turn(i32),
    Share,
}

pub(crate) struct Page {
    number: usize,
    count: usize,
    /// `None` — файл испорчен.
    snap: Option<Arc<Snap>>,
    pub(crate) sending: Sending,
}

impl Page {
    fn spots(&self) -> Vec<(Spot, Rect)> {
        let turns = [(Spot::Turn(-1), PREVIOUS), (Spot::Turn(1), NEXT)];
        let turns = turns.into_iter().filter(|_| self.count > 1);
        let spots = [(Spot::Back, BACK)].into_iter().chain(turns);
        spots.chain([(Spot::Share, SHARE)]).collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall))| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, _)| spot)
    }

    /// Стрелками снимки листают, а Enter отправляет тот, что открыт.
    fn key(action: Action) -> Option<Spot> {
        match action {
            Action::Close => Some(Spot::Back),
            Action::Left => Some(Spot::Turn(-1)),
            Action::Right => Some(Spot::Turn(1)),
            Action::Enter | Action::Jump | Action::Use => Some(Spot::Share),
            _ => None,
        }
    }

    pub fn draw(
        &self,
        c: &mut Canvas<'_>,
        profile: &Profile,
        steered: bool,
        pointed: Option<Spot>,
        held: bool,
    ) {
        let lang = c.lang;
        page(c, lang.text(NAME), 2);
        if let Some((told, _)) = self.sending.told {
            c.rect(0, 8, 640, 36, super::BACKGROUND);
            let (size, rows) = text::settle(lang.text(told), 1, (600, 20));
            c.rows((20, 16), size, &rows, GOLD);
        }
        let sitter = (Look(profile.look), embroidery(profile));
        Leaflet::of(self.snap.as_deref(), lang).draw(&mut c.part(LEAFLET, CARD), sitter);
        for (spot, rect) in self.spots() {
            let on = if steered {
                spot == Spot::Share
            } else {
                pointed == Some(spot)
            };
            let words = match spot {
                Spot::Back => "Назад",
                Spot::Turn(-1) => "←",
                Spot::Turn(_) => "→",
                Spot::Share if self.sending.is_writing => WRITES,
                Spot::Share => SEND,
            };
            let fill = if spot == Spot::Share {
                primary(on, held)
            } else {
                shade(on, held)
            };
            wide_button(c, rect, lang.text(words), on, fill);
        }
        if self.count > 1 {
            let middle = (PREVIOUS.0 + PREVIOUS.2 + NEXT.0) / 2;
            let words = format!("{}/{}", self.number + 1, self.count);
            let (size, words) = text::squeeze(&words, 2, NEXT.0 - PREVIOUS.0 - PREVIOUS.2 - 4);
            let left = middle - (text::width(&words, size) - size) / 2;
            c.label(left, NEXT.1 + (NEXT.3 - 7 * size) / 2, size, &words, LIGHT);
        }
    }
}

/// Карточка рядом с котиком: маленький снимок на бумаге.
fn draw_card(c: &mut Canvas<'_>, cover: &[u32], on: bool, held: bool) {
    let (x, y, wide, tall) = PLACE;
    let paper = if held { 0xffffff } else { LEAF };
    panel(c, PLACE, if on { MINT } else { RIM }, paper);
    let (across, down) = PICTURE;
    let left = x + (wide - across) / 2;
    c.rect(left - 1, y + 3, across + 2, down + 2, INK);
    for (v, row) in (y + 4..).zip(cover.chunks_exact(across as usize)) {
        c.row(v)[left as usize..][..across as usize].copy_from_slice(row);
    }
    let words = c.lang.text(NAME);
    let (_, words) = text::squeeze(words, 1, wide - 6);
    super::centered(c, x + wide / 2, y + tall - 11, 1, &words, INK);
}

impl App {
    /// Есть ли что листать. Снимки добавляет мир, поэтому спрашиваем каждый раз.
    pub(super) fn has_album(&self) -> bool {
        self.album.borrow().count() > 0
    }

    /// Кнопка альбома в меню. Снимок не открылся — на ней только слово.
    pub(super) fn draw_album_card(&self, c: &mut Canvas<'_>, on: bool, held: bool) {
        let size = (PICTURE.0 as usize, PICTURE.1 as usize);
        match self.album.borrow_mut().cover(size) {
            Some(cover) => draw_card(c, &cover, on, held),
            None => button(c, PLACE, c.lang.text(NAME), on, shade(on, held)),
        }
    }

    /// Открыть альбом на последнем снимке.
    pub(super) fn open_album_page(&mut self) {
        let count = self.album.borrow().count();
        if let Some(last) = count.checked_sub(1) {
            let page = Page {
                number: last,
                count,
                snap: None,
                sending: Sending::new(COPIED),
            };
            if let Some(menu) = &mut self.menu {
                menu.album = Some(page);
            }
            self.show_snap(last);
        }
    }

    /// Показать этот снимок и прочесть его подпись, если просили читать вслух.
    fn show_snap(&mut self, number: usize) {
        let snap = self.album.borrow_mut().snap(number);
        let lang = crate::tr::Lang::from_code(&self.profile.language);
        let text = Leaflet::of(snap.as_deref(), lang).words;
        let Some(page) = self.menu.as_mut().and_then(|menu| menu.album.as_mut()) else {
            return;
        };
        (page.number, page.snap) = (number, snap);
        self.narrator.hush();
        self.narrator.tell(Line {
            rank: Rank::Page,
            text,
            tone: 0,
        });
    }

    pub(super) fn album_key(&mut self, action: Action) {
        if let Some(spot) = Page::key(action) {
            self.press_album(spot);
        }
    }

    pub(super) fn press_album(&mut self, spot: Spot) {
        let Some(page) = self.menu.as_mut().and_then(|menu| menu.album.as_mut()) else {
            return;
        };
        match spot {
            Spot::Back => {
                self.menu.as_mut().unwrap().album = None;
                self.narrator.hush();
            }
            Spot::Turn(step) if page.count > 1 => {
                let next = (page.number as i32 + step).rem_euclid(page.count as i32);
                self.show_snap(next as usize);
                self.voice.play(Cue {
                    sound: Sound::Pickup,
                    at: None,
                    volume: -14.,
                    pitch: 1.2.into(),
                });
            }
            Spot::Turn(_) => {}
            Spot::Share if page.sending.is_writing => {}
            Spot::Share => {
                let parcel = self.album_parcel();
                let page = self.menu.as_mut().and_then(|menu| menu.album.as_mut());
                if let Some(page) = page {
                    page.sending.ask(parcel);
                }
            }
        }
    }

    /// Открытый снимок картинкой для друга.
    fn album_parcel(&self) -> Option<Parcel> {
        let page = self.menu.as_ref()?.album.as_ref()?;
        let lang = crate::tr::Lang::from_code(&self.profile.language);
        let sitter = (Look(self.profile.look), embroidery(&self.profile));
        let snap = page.snap.as_deref()?;
        Some(Leaflet::of(Some(snap), lang).parcel(lang, sitter))
    }
}
