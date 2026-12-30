//! Ателье в главном меню. Как в AtelierEditor, сохраняем весь мазок при отпускании.
mod draw;
mod patterns;
#[cfg(test)]
pub(super) mod tests;

use super::{Action, App, Pick};
use crate::worlds::atelier;
use mur_glitch_core::{
    atelier::{
        gifts::Gift,
        guides::WorldGuides,
        shop::{self, Purchase},
        Atelier,
        Canvas::{self, Chest, Hat},
    },
    profile::Profile,
};
use patterns::Hint;
use std::io;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Spot {
    Cell(usize),
    Swatch(u8),
    /// Открыть лист «Узоры».
    Patterns,
    /// Отправить рисунок другу.
    Share,
    /// Узор на листе. Нулевая плитка — без точек.
    Tile(usize),
    /// Принять узор друга, убрать лишний, закрыть лист.
    Accept,
    Forget,
    Leave,
    Crew,
    Spool,
    Shine,
    Tab(Canvas),
    Wear(usize),
    Clear,
    Back,
}
use Spot::*;

pub(super) struct Editor {
    saved: Atelier,
    state: Atelier,
    canvas: Canvas,
    guides: WorldGuides,
    /// Узоры, которые прислали друзья.
    gifts: Vec<Gift>,
    /// Открыт ли лист «Узоры».
    sheet: bool,
    guide: Option<Hint>,
    thanks: i64,
    crew: usize,
    color: u8,
    stroke: Option<u8>,
    last: Option<usize>,
    confirm: bool,
    failed: bool,
    note: String,
    armed: Option<Purchase>,
    fish: i64,
    pub(super) focus: Spot,
    pub(super) preview: Profile,
}

impl Editor {
    fn new(state: Atelier, profile: &Profile, guides: WorldGuides, crew: usize) -> Self {
        let mut editor = Self {
            saved: state.clone(),
            state,
            canvas: Chest,
            guides,
            gifts: Vec::new(),
            sheet: false,
            guide: None,
            thanks: 0,
            crew,
            color: 4,
            stroke: None,
            last: None,
            confirm: false,
            failed: false,
            note: String::new(),
            armed: None,
            fish: profile.fish,
            focus: Cell(0),
            preview: profile.clone(),
        };
        editor.refresh();
        editor
    }

    fn refresh(&mut self) {
        self.preview.crew_patch = self.state.crew_cells(self.crew).copied();
        let chest = self.state.chest();
        let hat = self.state.hat();
        self.preview.chest = chest.iter().any(|&v| v != 0).then_some(*chest);
        self.preview.hat = hat.iter().any(|&v| v != 0).then_some(*hat);
    }

    fn spots(&self) -> Vec<Spot> {
        let mut spots = vec![Tab(Chest), Tab(Hat)];
        if self.sheet {
            spots.extend(self.sheet_spots());
            return spots;
        }
        let n = self.state.outfits();
        spots.extend([Clear, Back, Shine, Patterns, Share, Crew]);
        spots.extend((0..self.state.cells(self.canvas).len()).map(Cell));
        spots.extend((0..16).map(Swatch));
        spots.extend((0..(n + 1).min(3)).map(Wear));
        spots.extend((self.state.threads() < self.state.cap()).then_some(Spool));
        spots
    }

    /// Для стрелок и крестовины берём ближайшую кнопку в этом направлении.
    fn steer(&mut self, dx: i32, dy: i32) {
        let center = |s| {
            let (x, y, w, h) = self.rect(s);
            (x + w / 2, y + h / 2)
        };
        let (x, y) = center(self.focus);
        let nearest = self
            .spots()
            .into_iter()
            .filter_map(|s| {
                let (a, b) = center(s);
                let d = (a - x) * dx + (b - y) * dy;
                let side = ((a - x) * dy - (b - y) * dx).abs();
                (d > 0).then_some((d + 2 * side, s))
            })
            .min_by_key(|v| v.0);
        if let Some((_, spot)) = nearest {
            self.focus = spot;
        }
    }

    fn stitch(&mut self, index: usize, color: u8) {
        self.confirm = false;
        self.armed = None;
        self.focus = Cell(index);
        self.note = self
            .state
            .paint(self.canvas, index, color)
            .err()
            .unwrap_or("")
            .into();
    }

    fn drag(&mut self, next: Option<usize>) {
        let Some(color) = self.stroke else { return };
        let last = core::mem::replace(&mut self.last, next);
        // Выйдя за край, не тянем линию поперёк рисунка при возвращении.
        let Some(to) = next else { return };
        if let Some(from) = last {
            line(from, to, |cell| self.stitch(cell, color));
        } else {
            self.stitch(to, color);
        }
        self.refresh();
    }
}

/// Линия Брезенхема из AtelierEditor.line_cells. Начальная клетка уже вышита.
fn line(from: usize, to: usize, mut sew: impl FnMut(usize)) {
    let point = |index: usize| ((index % 8) as i32, (index / 8) as i32);
    let (mut x, mut y) = point(from);
    let (a, b) = point(to);
    let (dx, dy) = ((a - x).abs(), -(b - y).abs());
    let (sx, sy) = ((a - x).signum(), (b - y).signum());
    let mut err = dx + dy;
    while (x, y) != (a, b) {
        let twice = 2 * err;
        if twice >= dy {
            err += dy;
            x += sx;
        }
        if twice <= dx {
            err += dx;
            y += sy;
        }
        sew((y * 8 + x) as usize);
    }
}

impl App {
    pub(super) fn open_atelier(&mut self) {
        self.retry_show();
        match atelier::for_editor(&self.worlds, self.saves.as_deref()) {
            Ok(room) => {
                self.read_profile();
                let menu = self.menu.as_mut().unwrap();
                menu.fish = crate::worlds::Wallet::default()
                    .open(&self.worlds, &self.profile)
                    .fish
                    .unwrap_or(0);
                let guides = room.score.guides;
                let mut editor = Editor::new(room.state, &self.profile, guides, room.crew);
                editor.thanks = room.score.thanks;
                editor.gifts = room.gifts;
                editor.fish = menu.fish;
                menu.atelier = Some(Box::new(editor));
                self.change_screen();
            }
            Err(_) => self.menu.as_mut().unwrap().warning = Some("Не прочитать вышивку"),
        }
    }

    pub(crate) fn start_stitch(&mut self, x: i32, y: i32, erase: bool) -> bool {
        let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) else {
            return false;
        };
        let Some(Cell(i)) = ed.hit(x, y) else {
            return false;
        };
        ed.stroke = Some(if erase { 0 } else { ed.color });
        ed.last = None;
        ed.drag(Some(i));
        true
    }

    pub(crate) fn drag_stitch(&mut self, x: i32, y: i32) {
        if let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) {
            let next = if let Some(Cell(i)) = ed.hit(x, y) {
                Some(i)
            } else {
                None
            };
            ed.drag(next);
        }
    }

    pub(crate) fn stitch_failed(&self) -> bool {
        self.menu
            .as_ref()
            .and_then(|menu| menu.atelier.as_ref())
            .is_some_and(|ed| ed.failed)
    }

    pub(crate) fn finish_stitch(&mut self) -> io::Result<()> {
        let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) else {
            return Ok(());
        };
        ed.stroke = None;
        ed.last = None;
        ed.failed = false;
        if ed.state != ed.saved {
            if let Err(e) = atelier::save(&self.worlds, self.saves.as_deref(), &ed.saved, &ed.state)
            {
                ed.failed = true;
                return Err(e);
            }
            ed.saved.clone_from(&ed.state);
        }
        self.profile.crew_patch = ed.preview.crew_patch;
        self.profile.chest = ed.preview.chest;
        self.profile.hat = ed.preview.hat;
        Ok(())
    }

    pub(super) fn atelier_key(&mut self, key: Action) {
        let ed = self.menu.as_mut().unwrap().atelier.as_mut().unwrap();
        if key == Action::Close {
            // Esc и системный возврат отменяют вопрос. Видимая «Готово»
            // по-прежнему повторяет запись, если она не удалась.
            if ed.confirm || ed.armed.is_some() {
                ed.confirm = false;
                ed.armed = None;
                ed.note.clear();
                return;
            }
            let spot = if ed.sheet { Leave } else { Back };
            return self.atelier_press(spot);
        }
        if ed.stroke.is_some() {
            return;
        }
        let spot = ed.focus;
        match key {
            Action::Up => ed.steer(0, -1),
            Action::Down | Action::Save => ed.steer(0, 1),
            Action::Right => ed.steer(1, 0),
            Action::Left => ed.steer(-1, 0),
            Action::Enter | Action::Jump | Action::Use => self.atelier_press(spot),
            Action::Place | Action::Take => {
                if let Cell(index) = spot {
                    ed.stitch(index, 0);
                    ed.refresh();
                    let _ = self.finish_stitch();
                }
            }
            _ => (),
        }
    }

    fn atelier_buy(&mut self, item: Purchase) {
        if self.finish_stitch().is_err() {
            return;
        }
        let menu = self.menu.as_mut().unwrap();
        let ed = menu.atelier.as_mut().unwrap();
        ed.confirm = false;
        let confirm = ed.armed.take() == Some(item);
        if item == Purchase::Shine(0) {
            ed.note = "Выбери цвет нитки на палитре.".into();
            return;
        }
        let shine = ed.preview.shiny_threads;
        let price = match ed.state.price(item, shine) {
            Ok(price) => price,
            Err(why) => {
                ed.note = why;
                return;
            }
        };
        if ed.fish < price {
            ed.note = format!("Нужно {price} рыбок, а у тебя {}", ed.fish);
            return;
        }
        // Цена катушки написана на кнопке. У наряда и блёстки сперва спрашиваем.
        if !confirm && item != Purchase::Spool {
            ed.armed = Some(item);
            ed.note = match item {
                Purchase::Outfit => {
                    format!("Ещё наряд — {price} рыбок. Нажми «+» ещё раз — и он твой.")
                }
                Purchase::Shine(k) => format!(
                    "{} нитка — {price} рыбок. Нажми «Блёстка» ещё раз.",
                    shop::name(k).unwrap()
                ),
                _ => unreachable!(),
            };
            return;
        }
        let deal = match atelier::buy(&self.worlds, self.saves.as_deref(), &ed.state, shine, item) {
            Ok(deal) => deal,
            Err(why) => {
                ed.note = why;
                return;
            }
        };
        ed.saved = deal.state;
        ed.state.clone_from(&ed.saved);
        ed.fish = deal.fish;
        menu.fish = deal.fish;
        // Перед началом игры кошелёк применит дельты к той же базе, что и при оплате.
        self.profile.fish = deal.profile.fish;
        self.profile.maps = deal.profile.maps;
        self.profile.paid = deal.profile.paid;
        self.profile.shiny_threads = deal.shine;
        ed.preview.shiny_threads = deal.shine;
        ed.note = match item {
            Purchase::Outfit => {
                ed.state.wear(ed.state.outfits() - 1);
                "Новый наряд твой! Вышивай — нитки общие на все наряды.".into()
            }
            Purchase::Spool => {
                if ed.state.threads() >= ed.state.cap() {
                    ed.focus = Shine;
                }
                "Катушка твоя: +8 ниток.".into()
            }
            Purchase::Shine(k) => format!("{} нитка твоя!", shop::name(k).unwrap()),
        };
        ed.refresh();
        let _ = self.finish_stitch();
    }

    fn change_crew(&mut self) {
        if self.finish_stitch().is_err() {
            return;
        }
        let ed = self.menu.as_mut().unwrap().atelier.as_mut().unwrap();
        let Ok(next) = atelier::next_crew(&self.worlds, self.saves.as_deref(), &ed.state, ed.crew)
        else {
            ed.note = "Не удалось сменить наряд. Открой ателье ещё раз.".into();
            return;
        };
        ed.crew = next;
        ed.refresh();
        self.profile.crew_patch = ed.preview.crew_patch;
        ed.note = if next == 0 {
            "Хозяйство без наряда: фартуки работников простые, над копилкой флага нет.".into()
        } else if ed.preview.crew_patch.is_none() {
            format!("Наряд {next} пока пустой — вышей его, и он появится на фартуках работников и на флаге.")
        } else {
            format!("Наряд хозяйства — {next}: вышивка на фартуках работников и флаг над копилкой.")
        };
    }

    pub(super) fn atelier_press(&mut self, spot: Spot) {
        let ed = self.menu.as_mut().unwrap().atelier.as_mut().unwrap();
        ed.focus = spot;
        let buy = match spot {
            Wear(i) if i == ed.state.outfits() => Some(Purchase::Outfit),
            Spool => Some(Purchase::Spool),
            Shine => Some(Purchase::Shine(shop::shine_of_color(ed.color))),
            _ => None,
        };
        if let Some(item) = buy {
            return self.atelier_buy(item);
        }
        if let (Swatch(color), Some(Purchase::Shine(kind))) = (spot, ed.armed) {
            if shop::shine_of_color(color) == kind {
                ed.color = color;
                return;
            }
        }
        ed.armed = None;
        ed.note.clear();
        let confirmed = core::mem::replace(&mut ed.confirm, false);
        let mut discard = false;
        match spot {
            Cell(i) => ed.stitch(i, ed.color),
            Swatch(color) => {
                ed.color = color;
                return;
            }
            Crew => return self.change_crew(),
            Patterns => return ed.open_sheet(),
            Leave => return ed.close_sheet(),
            Tile(i) if confirmed => return self.forget_pattern(i),
            Tile(i) => return ed.choose(i),
            Forget => {
                ed.confirm = !confirmed;
                return;
            }
            Accept => {
                self.pasting = true;
                return;
            }
            Share => return self.share_pattern(),
            Tab(canvas) => {
                if canvas != ed.canvas {
                    ed.canvas = canvas;
                    ed.guide = None;
                }
            }
            Wear(k) => {
                ed.state.wear(k);
            }
            Clear if !confirmed => {
                ed.confirm = true;
                return;
            }
            Clear if ed.failed => discard = true,
            Clear => ed.state.clear(ed.canvas),
            Back => (),
            Spool | Shine => unreachable!(),
        }
        ed.refresh();
        if !discard && self.finish_stitch().is_err() {
            return;
        }
        if discard || spot == Back {
            let menu = self.menu.as_mut().unwrap();
            menu.atelier = None;
            menu.focus = Pick::Sew;
            if discard {
                self.read_profile();
            }
            self.change_screen();
        }
    }
}
