//! Ряд «что держать» в окне ящика заказа (scripts/ui/inventory_panel.gd): ячейки заказов, число
//! выбранного и кнопки, которые его меняют.
use super::{
    draw::{CHEST, DIM, GOOD, HEAD, STORY, TEXT, WARN},
    Area, Finger, Plan, Scene, Spot, TOLD,
};
use crate::{
    render::Canvas,
    screen::Device,
    text::{self, wrap},
    title,
};
use mur_glitch_core::{
    catalog::Item,
    sound::{Cue, Sound},
    world::{
        work::{Order, Orders, Workplace},
        Command,
    },
};

/// Цвета заказа, который ящик дописал сам.
const AUTO: u32 = 0x122636;
const AUTO_INK: u32 = 0x8fd6ff;

impl Plan {
    fn order(&self, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.order;
        Area(x + row as i32 * (wide + 2), y, wide, tall)
    }
}

impl Scene {
    /// Номер открытого ящика заказа.
    pub(super) fn opened_box(&self) -> Option<usize> {
        let i = self.world.opened()?;
        self.world.buildings[i].orders().map(|_| i)
    }

    /// Заказ этой строки.
    pub(super) fn order(&self, row: usize) -> Option<Order> {
        let orders = self.world.buildings[self.opened_box()?].orders()?;
        orders.rows.get(row).copied().flatten()
    }

    /// Сколько заказанного уже лежит.
    fn lies(&self, order: Order) -> u32 {
        let building = self.opened_box().map(|i| &self.world.buildings[i]);
        building.map_or(0, |building| building.count_of(order.item))
    }

    pub(super) fn order_spots(&self) -> Vec<(Spot, Area)> {
        let plan = self.plan();
        let rows = (0..Orders::ROWS).map(|row| (Spot::Order(row), plan.order(row)));
        rows.chain([(Spot::Less, plan.less), (Spot::More, plan.more)])
            .collect()
    }

    /// Окно ящика открылось: выбрана строка, которой не хватает, и сразу видно, почему её не несут.
    pub(in crate::scene) fn show_orders(&mut self) {
        let Some(i) = self.opened_box() else { return };
        let row = self.world.buildings[i].shown_row();
        self.window.row = row.unwrap_or(0);
        let trouble = row.and_then(|row| self.world.row_trouble(i, row));
        let own = |place: &Workplace| place.owner.is_some() && place.is_ours(self.world.uid);
        let own = self.world.workplace(i).is_some_and(own);
        if let Some(why) = trouble.filter(|_| own) {
            self.window.told = (why, WARN, TOLD);
        }
    }

    /// Нажали строку. Вещь в лапе — образец заказа, она в лапе и остаётся. Пустой лапой строку
    /// выбирают, а у пустой и у выбранной открывают список вещей.
    pub(super) fn press_order(&mut self, row: usize) {
        if std::mem::take(&mut self.window.finger) == Finger::Look {
            self.window.shown = Some(Spot::Order(row));
            return;
        }
        let again = std::mem::replace(&mut self.window.row, row) == row;
        let held = self.world.hand.item;
        if held != Item::NONE {
            self.set_order(row, held);
            return;
        }
        let Some(order) = self.order(row).filter(|_| !again) else {
            self.open_order(row);
            return;
        };
        let name = self.world.catalog.item_name(order.item);
        let words = if order.auto {
            format!(
                "{name}: строку дописал сам ящик - мастеру рядом не хватает. «-» и «+» сделают её \
                 твоей."
            )
        } else {
            let (lies, count) = (self.lies(order), order.count);
            format!("{name}: есть {lies} из {count}. Число меняют «-» и «+».")
        };
        self.window.told = (words, TEXT, TOLD);
    }

    /// Заказать вещь в этой строке. [`Item::NONE`] — убрать заказ.
    pub(super) fn set_order(&mut self, row: usize, item: Item) {
        if let Some(i) = self.opened_box() {
            self.window.row = row;
            let chest = self.world.buildings[i].cell;
            self.ask(Command::ChooseOrder { chest, row, item });
        }
    }

    /// Больше или меньше держать того, что в выбранной строке.
    pub(super) fn step_order(&mut self, more: bool) {
        if let Some(i) = self.opened_box() {
            let (chest, row) = (self.world.buildings[i].cell, self.window.row);
            self.ask(Command::StepOrder { chest, row, more });
        }
    }

    /// Ящик ответил. Начало успешной строки своё у каждого ряда (InventoryPanel._row_said).
    pub(in crate::scene) fn tell_row(&mut self, said: String, prefix: &str) {
        if said.is_empty() {
            return;
        }
        let done = said.starts_with(prefix);
        let (sound, volume, pitch) = if done {
            (Sound::Pickup, -12., 1.)
        } else {
            (Sound::Power, -14., 0.7)
        };
        self.cues.push(Cue {
            sound,
            at: None,
            volume,
            pitch: pitch.into(),
        });
        self.touched |= done;
        self.window.told = (said, if done { GOOD } else { WARN }, TOLD);
    }

    /// Что в выбранной строке. Подпись над рядом влезает только на телефоне.
    pub(super) fn draw_orders(&self, canvas: &mut Canvas) {
        let plan = self.plan();
        let phone = self.phone;
        let Area(x, y, wide, _) = plan.note;
        let (first, second, color) = match self.order(self.window.row) {
            Some(order) => {
                let (lies, count) = (self.lies(order), order.count);
                let whose = if order.auto {
                    "мастеру"
                } else {
                    "есть"
                };
                let color = match order {
                    _ if lies >= count => GOOD,
                    Order { auto: true, .. } => AUTO_INK,
                    _ => DIM,
                };
                let name = self.world.catalog.item_name(order.item);
                (name, format!("{whose} {lies} из {count}"), color)
            }
            None if phone => ("Нажми на ячейку", "выбери вещь".into(), DIM),
            None => ("Нажми, выбери", "вещь".into(), DIM),
        };
        let (first, second) = (self.lang.shown(first), self.lang.shown(&second));
        if phone {
            let Area(left, top, ..) = plan.order;
            let head = self.lang.text("Что держать");
            canvas.label(left, top - plan.tall() - 3, plan.big, head, CHEST);
            canvas.say((x, y), plan.big, wide, &format!("{first}: {second}"), color);
            return;
        }
        let letters = (wide / text::width("О", 1)) as usize;
        let name = wrap(&first, letters).swap_remove(0);
        let name: String = name.chars().take(letters).collect();
        canvas.label(x, y + 2, 1, &name, TEXT);
        canvas.label(x, y + 13, 1, &text::cut(&second, letters), color);
    }

    pub(super) fn draw_order(&self, canvas: &mut Canvas, row: usize, area: Area, hot: bool) {
        let Area(x, y, wide, tall) = area;
        let rect = (x, y, wide, tall);
        let Some(order) = self.order(row) else {
            title::control(canvas, rect, hot);
            // Плюсик: сюда кладут образец.
            let (u, v) = (x + wide / 2, y + tall / 2);
            canvas.rect(u - 3, v, 7, 1, DIM);
            canvas.rect(u, v - 3, 1, 7, DIM);
            return;
        };
        let selected = row == self.window.row;
        if order.auto && !selected && !hot {
            title::panel(canvas, rect, title::BORDER, AUTO);
        } else {
            title::toggle(canvas, rect, selected, hot);
        }
        let icon = self.plan().icon();
        let at = (x + (wide - icon) / 2, y + (tall - icon) / 2);
        self.draw_icon(canvas, order.item, at, icon);
        let count = order.count.to_string();
        let color = match order {
            _ if self.lies(order) >= order.count => GOOD,
            Order { auto: true, .. } => AUTO_INK,
            _ => TEXT,
        };
        let left = x + wide - text::width(&count, 1) - 1;
        canvas.outlined(left, y + tall - 9, &count, color);
    }

    /// Подсказка о строке: что заказано и сколько уже лежит или как заказать.
    pub(super) fn order_tip(&self, row: usize) -> Vec<(String, u32)> {
        let act = match self.device {
            Device::Touch => "Тап",
            Device::Gamepad => "A",
            Device::Keys if !self.window.steered => "Клик",
            Device::Keys => "Enter",
        };
        let Some(order) = self.order(row) else {
            let how = "Возьми вещь из рюкзака и положи сюда: это образец. Вещь останется у тебя";
            return vec![
                ("Пустая ячейка заказа".into(), TEXT),
                (how.into(), STORY),
                (format!("{act} - выбрать вещь из списка"), HEAD),
            ];
        };
        let name = self.world.catalog.item_name(order.item);
        let (lies, count) = (self.lies(order), order.count);
        let mut lines = vec![(format!("{name}: есть {lies} из {count}"), TEXT)];
        if order.auto {
            let why = "Строку дописал сам ящик: мастеру рядом не хватает этого на заказ";
            lines.push((why.into(), STORY));
            lines.push(("«-» и «+» сделают строку твоей".into(), HEAD));
            return lines;
        }
        let trouble = self.opened_box();
        let trouble = trouble.and_then(|i| self.world.row_trouble(i, row));
        lines.push(trouble.map_or_else(
            || {
                let how = "Мастер, корзина и тележка рядом несут и делают, пока не станет столько";
                (how.to_owned(), STORY)
            },
            |why| (why, WARN),
        ));
        lines.push(if row == self.window.row {
            (format!("{act} - сменить вещь или убрать заказ"), HEAD)
        } else {
            (format!("{act} - выбрать; «-» и «+» меняют число"), HEAD)
        });
        lines
    }

    /// Подсказка кнопок числа.
    pub(super) fn step_tip(&self, more: bool) -> Vec<(String, u32)> {
        if let Some(b) = self.opened_request() {
            return self.keep_tip(b, more);
        }
        let Some(order) = self.order(self.window.row) else {
            let words = "Сначала положи в ячейку ряда вещь из рюкзака";
            return vec![(words.into(), TEXT)];
        };
        let name = self.world.catalog.item_name(order.item);
        let what = if more {
            "Больше"
        } else {
            "Меньше; на единице - снять заказ"
        };
        vec![
            (format!("{name}: держать {}", order.count), TEXT),
            (what.into(), HEAD),
        ]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::tests::{
        live,
        proof::{proofread, Proof},
        terrace,
    };
    use mur_glitch_core::{catalog::Machine, worldgen::Cell};

    fn press(scene: &mut Scene, wanted: Spot) {
        let mut spots = scene.spots().into_iter();
        let (_, area) = spots.find(|&(spot, _)| spot == wanted).unwrap();
        let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
        scene.press_window((left + x, top + y), false, false);
        scene.release_window();
    }

    /// Окно ящика заказа — на языке игрока: ряд, число, список вещей и ответы.
    #[test]
    fn the_order_box_speaks_every_language() {
        let place = Cell { x: 102, y: 13 };
        let begin = || {
            let mut scene = terrace();
            scene.world.build(Machine::OrderBox, place).unwrap();
            for item in Item::collection() {
                scene.world.bag.seen.insert(*item);
            }
            live(&mut scene, 0.2);
            scene
        };
        proofread(Proof::new("orders"), begin, |scene, look| {
            scene.open_window(Some(place));
            look(scene, "open");
            press(scene, Spot::Order(0));
            look(scene, "list");
            let near = scene.sample.as_ref().unwrap();
            assert!(near.is_over_box());
            scene.sample = None;
            scene.set_order(0, Item::COPPER_INGOT);
            look(scene, "ordered");
            press(scene, Spot::More);
            look(scene, "more");
            press(scene, Spot::Less);
            press(scene, Spot::Less);
            look(scene, "less");
            scene.set_order(1, Item::PETAL_RAINBOW);
            press(scene, Spot::Order(0));
            press(scene, Spot::Order(1));
            look(scene, "chosen");
            press(scene, Spot::Order(1));
            look(scene, "change");
            scene.sample = None;
            if scene.phone {
                return;
            }
            for (spot, step) in [
                (Spot::Order(0), "tip"),
                (Spot::Order(1), "tip-chosen"),
                (Spot::Order(2), "tip-empty"),
                (Spot::More, "tip-more"),
                (Spot::Less, "tip-less"),
            ] {
                scene.window.shown = Some(spot);
                look(scene, step);
            }
        });
    }
}
