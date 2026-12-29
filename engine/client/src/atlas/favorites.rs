//! Звёздочки влияют только на порядок страниц. Сам список миров остаётся
//! в порядке записи для «Продолжить», мира дня и выбора точного файла копии.
use super::{Canvas, Page, CHOICE};
use crate::{keys::Labels, screen::Device, title, worlds, App};
use std::path::{Path, PathBuf};

pub(super) const ERROR: &str = "Не удалось изменить избранное";

#[derive(Default)]
pub(crate) struct Order {
    slots: Vec<usize>,
    marked: usize,
}

impl Order {
    pub(crate) fn new(own: &Path, godot: Option<&Path>, files: &[PathBuf]) -> Self {
        let stars = worlds::Favorites::read(own, godot);
        let (mut slots, tail): (Vec<_>, Vec<_>) =
            (0..files.len()).partition(|&number| stars.has(&files[number]));
        let marked = slots.len();
        slots.extend(tail);
        Self { slots, marked }
    }

    pub(crate) fn at(&self, place: usize) -> usize {
        self.slots[place]
    }

    pub(super) fn find(&self, number: usize) -> (usize, bool) {
        let place = self
            .slots
            .iter()
            .position(|&slot| slot == number)
            .expect("мир из списка");
        (place, place < self.marked)
    }
}

impl App {
    pub(crate) fn first_in_atlas(&self) -> Option<usize> {
        let player = worlds::player(&self.profile, self.home);
        self.order
            .slots
            .iter()
            .copied()
            .find(|&i| worlds::open(&self.own[i], player).is_ok())
    }

    pub(crate) fn offers_favorite(&self) -> bool {
        self.history.is_none()
            && self.workshop.is_none()
            && !self.marks.open()
            && matches!(self.page, Some(Page::Own(_)))
    }

    pub(crate) fn toggle_favorite(&mut self) {
        let Some(Page::Own(own)) = &self.page else {
            return;
        };
        let path = self.own[own.number].clone();
        let result =
            worlds::Favorites::set(&self.worlds, self.saves.as_deref(), &path, !own.marked);
        self.find_worlds();
        self.page = Some(match self.own.iter().position(|p| *p == path) {
            Some(number) => self.own_page(number),
            None => self.first_page(),
        });
        self.refusal = result.err().map(|_| ERROR);
    }

    pub(crate) fn draw_favorite(&self, c: &mut Canvas<'_>) {
        let Some(Page::Own(own)) = &self.page else {
            return;
        };
        let area @ (x, y, w, _) = CHOICE;
        let middle = x + w / 2;
        title::toggle(c, area, own.marked, self.atlas_pointer().over(area));
        let (star, ink, label) = if own.marked {
            ([8, 28, 127, 62, 62, 54, 34], title::GOLD, "В избранном")
        } else {
            ([8, 20, 99, 34, 20, 42, 34], title::LIGHT, "В избранное")
        };
        c.symbol(middle - 7, y + 6, 2, &star, 7, ink);
        let label = c.lang.text(label);
        title::centered(c, middle, y + 27, 1, label, title::TEXT);
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        match self.device {
            Device::Keys => title::centered(c, middle, y - 15, 1, &labels.key("J"), title::LIGHT),
            Device::Gamepad => title::centered(c, middle, y - 15, 1, "Back", title::LIGHT),
            Device::Touch => (),
        }
    }
}
