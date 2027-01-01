//! Окно без мыши: крестовина и стрелки ведут рамку туда, куда нажали, а кнопки щёлкают по тому, на
//! чём она стоит (`InventoryPanel._focus_step`). Рамка — это мышь, которая прыгает по серединам, и
//! подсказка со стопкой из лапы идут за ней сами.
use super::{Area, Scene, Slot, Spot, Wish};

impl Area {
    pub(super) fn middle(self) -> (i32, i32) {
        (self.0 + self.2 / 2, self.1 + self.3 / 2)
    }

    /// Насколько это место далеко от `from`, если идти в сторону `way`. `None` — оно не там. Мимо
    /// оси — вдвое дороже, и по сетке рамка идёт ряд за рядом.
    fn away(self, from: Self, (dx, dy): (i32, i32)) -> Option<i32> {
        // Начало и длина по оси шага и поперёк неё.
        let split = |Area(x, y, wide, tall): Area| match dx {
            0 => [(y, tall), (x, wide)],
            _ => [(x, wide), (y, tall)],
        };
        let [(from, long), (across, broad)] = split(from);
        let [(to, size), (side, width)] = split(self);
        let ahead = dx + dy > 0;
        let middle = 2 * to + size;
        let beyond = if ahead {
            middle > 2 * (from + long)
        } else {
            middle < 2 * from
        };
        let gap = if ahead {
            to - from - long
        } else {
            from - to - size
        };
        let past = across.max(side) - (across + broad).min(side + width);
        let off = (2 * side + width - 2 * across - broad).abs();
        beyond.then(|| 200 * gap.max(0) + 400 * past.max(0) + off)
    }
}

/// Ближайшее в сторону `way`.
pub(super) fn nearest<T>(
    from: Area,
    way: (i32, i32),
    places: impl IntoIterator<Item = (T, Area)>,
) -> Option<(T, Area)> {
    let ahead = places.into_iter();
    let ahead = ahead.filter_map(|(place, area)| Some((area.away(from, way)?, (place, area))));
    ahead.min_by_key(|(away, _)| *away).map(|(_, place)| place)
}

impl Scene {
    /// Ведут ли сейчас окно рамкой, а не мышью.
    pub fn is_steered(&self) -> bool {
        self.window.steered && self.has_window()
    }

    /// Мышь сдвинули: рамка гаснет.
    pub fn drop_steering(&mut self) {
        self.window.steered = false;
    }

    /// Точка кадра, на которую показывают.
    pub fn pointed_at(&self) -> (i32, i32) {
        self.pointer
    }

    /// Первая видимая строка рецептов.
    #[cfg(test)]
    pub(in crate::scene) fn first_line(&self) -> usize {
        self.window.first
    }

    /// Рамка встала на это место окна.
    pub(super) fn point_to(&mut self, area: Area) {
        let ((left, top), (x, y)) = (self.shape.stage(), area.middle());
        self.pointer = (left + x, top + y);
        self.window.steered = true;
    }

    /// Она встала на эту точку обычного кадра.
    pub(in crate::scene) fn point_at_stage(&mut self, (x, y): (i32, i32)) {
        let (left, top) = self.shape.stage();
        self.pointer = (left + x, top + y);
        self.window.steered = true;
    }

    /// Рамка на шаг в сторону `way`.
    pub fn steer(&mut self, way: (i32, i32)) {
        if self.is_paused() {
            return self.steer_pause(way);
        }
        if self.is_chatting() {
            return self.steer_chat(way);
        }
        if self.has_finale() {
            return self.steer_finale(way);
        }
        if self.station.is_some() {
            return self.steer_station(way);
        }
        if self.logbook.is_some() {
            return self.scroll_logbook(way.1 * 3);
        }
        if self.sample.is_some() {
            return self.steer_sample(way);
        }
        if self.neuron.is_some() {
            return self.steer_neuron(way);
        }
        if self.clockwork.is_some() {
            return self.steer_clockwork(way);
        }
        if self.display.is_some() {
            return self.steer_display(way);
        }
        if self.board.is_some() {
            return self.steer_board(way);
        }
        if self.clues.is_some() {
            return self.steer_clues(way);
        }
        if self.score.is_some() {
            return self.steer_score(way);
        }
        if self.postcard.is_some() {
            return self.steer_postcard(way);
        }
        if self.storybook.is_some() {
            return self.steer_storybook(way);
        }
        if self.chant.is_some() {
            return self.steer_chant(way);
        }
        if self.lookout.is_some() {
            return self.steer_telescope(way);
        }
        if self.journal.is_some() {
            return self.steer_journal(way);
        }
        if self.schemes.is_some() {
            return self.steer_schemes(way);
        }
        let spots = self.spots();
        let now = self.spot().filter(|_| self.window.steered);
        let now = spots.iter().find(|&&(spot, _)| Some(spot) == now).copied();
        let next = match now {
            None => self.first_spot(way, &spots),
            Some((Spot::Line(row), _)) if self.step_line(row, way.1) => None,
            Some((from, area)) => {
                let list = |spot: &Spot| matches!(spot, Spot::Line(_) | Spot::Section(_));
                let ahead = spots.into_iter().filter(|(spot, to)| match (from, spot) {
                    // Над списком — только разделы, а не сундук через всё окно.
                    (Spot::Line(_), spot) if way.1 < 0 => matches!(spot, Spot::Section(_)),
                    // Список стоит сбоку: вниз из рюкзака — это ниже по рюкзаку, а не в него.
                    (from, Spot::Line(_)) if way.1 != 0 && !list(&from) => {
                        (to.0..to.0 + to.2).contains(&area.middle().0)
                    }
                    _ => true,
                });
                nearest(area, way, ahead)
            }
        };
        if let Some((spot, area)) = next {
            self.point_to(area);
            if let Spot::Section(section) = spot {
                self.open_section(section);
            }
        }
    }

    /// Первое нажатие: влево — к ячейкам, иначе — к верхней строке рецептов.
    fn first_spot(&self, way: (i32, i32), spots: &[(Spot, Area)]) -> Option<(Spot, Area)> {
        let find = |spot: Spot| spots.iter().find(|(known, _)| *known == spot).copied();
        let recipe = find(Spot::Line(0)).filter(|_| way.0 >= 0);
        let chest = || find(Spot::Cell(Slot::Chest(0)));
        let held = || find(Spot::Cell(Slot::Bag(self.world.bag.selected)));
        recipe.or_else(chest).or_else(held)
    }

    /// Рецепты идут строка за строкой, за краем видимого список листается. `false` — шаг вбок или
    /// вверх с самой первой строки: дальше уже не список.
    fn step_line(&mut self, row: usize, down: i32) -> bool {
        let at = (self.window.first + row) as i32;
        if down == 0 || at + down < 0 {
            return false;
        }
        let listed = self.window.listed(&self.world).len();
        let next = ((at + down) as usize).min(listed.saturating_sub(1));
        let shown = self.plan().lines;
        let first = self
            .window
            .first
            .clamp((next + 1).saturating_sub(shown), next);
        self.window.first = first;
        self.point_to(self.plan().line(next - first));
        true
    }

    /// Щёлкнуть то, на чём рамка: `second` — как правой кнопкой, `quick` — как с Shift. Рамки ещё
    /// нет — сначала она встанет на рецепт.
    pub fn press_steered(&mut self, second: bool, quick: bool) -> Option<Wish> {
        if self.has_finale() && !self.is_paused() {
            return self.press_finale_steered();
        } else if self.station.is_some() {
            self.press_station_steered(second, quick);
        } else if self.chant.is_some() {
            self.confirm_chant();
        } else if self.lookout.is_some() {
            self.confirm_telescope();
        } else if !self.window.steered {
            self.steer((0, 1));
        } else if !quick || self.world.hand.is_empty() {
            let wish = self.press_window(self.pointer, second, quick);
            self.release_window();
            return wish;
        }
        None
    }

    /// Стоит ли рамка на ячейке: там у геймпада X и Y значат своё.
    pub fn is_on_cell(&self) -> bool {
        let steered = self.window.steered && self.window.open;
        let is_cell = steered && matches!(self.spot(), Some(Spot::Cell(_)));
        is_cell || self.is_at_scope() || self.is_on_tape()
    }

    /// Соседний раздел рецептов или полка журнала, по кругу, и соседняя страница тетради.
    pub fn turn_section(&mut self, step: i32) {
        if self.journal.is_some() {
            return self.turn_shelf(step);
        }
        if self.schemes.is_some() {
            return self.turn_scheme(step);
        }
        let spots = self.spots();
        let sections = spots.iter().filter_map(|&(spot, area)| match spot {
            Spot::Section(section) => Some((section, area)),
            _ => None,
        });
        let sections: Vec<_> = sections.collect();
        if !self.window.open || sections.len() < 2 {
            return;
        }
        let now = self.window.section;
        let now = sections.iter().position(|&(section, _)| section == now);
        let next = now.unwrap_or(0) as i32 + step;
        let (section, area) = sections[next.rem_euclid(sections.len() as i32) as usize];
        let was = self.spot().filter(|_| self.window.steered);
        self.open_section(section);
        match was {
            // Рамка стояла на значке — едет с ним, а не было её — встаёт на первый рецепт.
            Some(Spot::Section(_)) => self.point_to(area),
            None => self.point_to(self.plan().line(0)),
            Some(_) => (),
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::{
        scene::tests::terrace,
        screen::{Device, Screen},
    };
    use mur_glitch_core::{body::cell_of, catalog::Machine, worldgen::Cell};

    #[test]
    fn the_frame_reaches_every_place_of_every_window() {
        let phone = Screen {
            size: (2400, 1080),
            dpi: 420,
            ..Screen::default()
        };
        for (screen, device) in [(Screen::default(), Device::Keys), (phone, Device::Touch)] {
            for kind in [
                None,
                Some(Machine::Chest),
                Some(Machine::OrderBox),
                Some(Machine::RequestBox),
            ] {
                let mut scene = terrace();
                scene.fit(screen.frame(), device);
                let (x, y) = cell_of(scene.world.hero.position);
                let cell = Cell { x: x + 1, y };
                let chest = kind.map(|kind| {
                    scene.world.build(kind, cell).unwrap();
                    cell
                });
                scene.open_window(chest);
                scene.steer((0, 1));
                let places = scene.spots();
                let mut seen = vec![scene.spot().unwrap()];
                let mut i = 0;
                while i < seen.len() {
                    let from = places.iter().find(|(spot, _)| *spot == seen[i]);
                    let from = from.unwrap().1;
                    for way in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
                        scene.point_to(from);
                        scene.steer(way);
                        let to = scene.spot().unwrap();
                        if !seen.contains(&to) {
                            seen.push(to);
                        }
                    }
                    i += 1;
                }
                let lost = places.iter().filter(|(spot, _)| !seen.contains(spot));
                let lost: Vec<_> = lost.collect();
                assert!(lost.is_empty(), "{kind:?} {device:?}: {lost:?}");
            }
        }
    }
}
