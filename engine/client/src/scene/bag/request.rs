//! Восемь грузов в рюкзаке у ящика червя (InventoryPanel._draw_asks и pick_ask).
use super::{
    draw::{CHEST, GOOD, HEAD, STORY, TEXT, WARN},
    Area, Finger, Scene, Spot, TOLD,
};
use crate::{render::Canvas, screen::Device, title};
use mur_glitch_core::{
    sound::{Cue, Sound},
    world::{Command, RequestBox, RequestOp},
};

impl Scene {
    pub(super) fn opened_request(&self) -> Option<RequestBox<'_>> {
        self.world.request_at(self.world.opened()?)
    }

    pub(super) fn request_spots(&self) -> Vec<(Spot, Area)> {
        let plan = self.plan();
        let Area(x, _, w, h) = plan.order;
        let y = if self.phone { plan.order.1 } else { 138 };
        let items = (0..RequestBox::CARGO.len())
            .map(|k| (Spot::Cargo(k), Area(x + (w + 2) * k as i32, y, w, h)));
        let (left, step, width) = if self.phone {
            (538, 49, 45)
        } else {
            (249, 16, 15)
        };
        items
            .chain([
                (Spot::Less, Area(left, y, width, h)),
                (Spot::More, Area(left + step, y, width, h)),
            ])
            .collect()
    }

    /// Без явного выбора следим за червём. Текущий груз может быть уже снят, пока червь в пути.
    fn cargo_focus(&self, b: RequestBox<'_>) -> usize {
        self.window
            .cargo
            .filter(|&k| b.asked(k))
            .unwrap_or_else(|| {
                (0..8)
                    .map(|k| (b.dir + k) % 8)
                    .find(|&k| b.asked(k))
                    .unwrap_or(b.dir)
            })
    }

    pub(super) fn press_cargo(&mut self, k: usize) {
        if std::mem::take(&mut self.window.finger) == Finger::Look {
            self.window.shown = Some(Spot::Cargo(k));
            return;
        }
        let Some(b) = self.opened_request() else {
            return;
        };
        let was = b.asked(k);
        if was && k != self.cargo_focus(b) {
            let name = self.world.catalog.item_name(RequestBox::CARGO[k]);
            let caption = format!(
                "{name}: держать {}. Число меняют «-» и «+», ещё раз - снять.",
                b.keep_text(k)
            );
            self.window.told = (caption, TEXT, TOLD);
            self.window.cargo = Some(k);
            self.cues.push(Cue {
                sound: Sound::Pickup,
                at: None,
                volume: -16.,
                pitch: 1.1.into(),
            });
            return;
        }
        let cell = b.cell;
        self.ask(Command::Request {
            cell,
            op: RequestOp::Ask(k),
        });
        if !was && self.opened_request().is_some_and(|b| b.asked(k)) {
            self.window.cargo = Some(k);
        }
    }

    pub(super) fn step_keep(&mut self, up: bool) {
        let Some(b) = self.opened_request() else {
            return;
        };
        let cargo = self.cargo_focus(b);
        self.ask(Command::Request {
            cell: b.cell,
            op: RequestOp::Keep { cargo, up },
        });
    }

    pub(super) fn can_step_keep(&self, up: bool) -> bool {
        self.opened_request().is_some_and(|b| {
            let n = b.keep_of(self.cargo_focus(b));
            if up {
                n < *RequestBox::KEEP_STEPS.last().unwrap()
            } else {
                n > 0
            }
        })
    }

    pub(super) fn draw_request_caption(&self, canvas: &mut Canvas, b: RequestBox<'_>) {
        let k = self.cargo_focus(b);
        let name = self.world.catalog.item_name(RequestBox::CARGO[k]);
        let caption = format!("{name} - держать {}", b.keep_text(k));
        if self.phone {
            let plan = self.plan();
            let Area(x, y, w, _) = plan.note;
            let head = self.lang.text("Что носить червю");
            let top = plan.order.1 - plan.tall() - 3;
            canvas.label(x, top, plan.big, head, CHEST);
            canvas.say((x, y), plan.big, w, &caption, TEXT);
        } else {
            canvas.say((62, 129), 1, 218, &caption, CHEST);
        }
    }

    pub(super) fn draw_request_cargo(
        &self,
        canvas: &mut Canvas,
        b: RequestBox<'_>,
        k: usize,
        area: Area,
        hot: bool,
    ) {
        let Area(x, y, w, h) = area;
        let on = b.asked(k);
        title::toggle(canvas, (x, y, w, h), on, hot);
        let icon = self.plan().icon();
        self.draw_icon(
            canvas,
            RequestBox::CARGO[k],
            (x + (w - icon) / 2, y + (h - icon) / 2),
            icon,
        );
        if !on && b.gear_missing_for(k) > 0 {
            canvas.fill(
                Area(x + 1, y + 1, w - 2, h - 2).rect(),
                [0x09, 0x0b, 0x11, 160],
                (0, 0),
            );
            let (u, v) = (x + w - 10, y + h - 8);
            canvas.border(u + 1, v - 4, 5, 6, WARN);
            canvas.rect(u, v, 7, 5, WARN);
            canvas.rect(u + 3, v + 1, 1, 3, title::BACKGROUND);
        }
        if !on {
            return;
        }
        if self.cargo_focus(b) == k {
            canvas.border(x - 1, y - 1, w + 2, h + 2, TEXT);
        }
        if b.ask_count() > 1 && b.dir == k {
            canvas.rect(x + 1, y + 1, 6, 2, CHEST);
            canvas.rect(x + 1, y + 1, 2, 6, CHEST);
        }
        let n = b.keep_of(k);
        if n > 0 {
            canvas.outlined(x + 2, y + h - 9, &n.to_string(), TEXT);
        }
        // На мыши три цифры занимают весь низ ячейки. Галочку тогда поднимаем наверх.
        let (u, v) = (
            x + w - 9,
            if n > 0 && !self.phone {
                y + 1
            } else {
                y + h - 8
            },
        );
        canvas.rect(u, v, 8, 7, title::BACKGROUND);
        for (dx, dy) in [(1, 3), (3, 4), (4, 2), (5, 1)] {
            canvas.rect(u + dx, v + dy, 2, 2, GOOD);
        }
    }

    pub(super) fn cargo_tip(&self, k: usize) -> Vec<(String, u32)> {
        let Some(b) = self
            .opened_request()
            .and_then(|b| self.world.request_box(b.cell))
        else {
            return vec![];
        };
        let name = self.world.catalog.item_name(RequestBox::CARGO[k]);
        let locked = b.gear_missing_for(k) > 0;
        let mut lines = vec![
            (name.to_owned(), TEXT),
            (b.cargo_hint(k), if locked { WARN } else { STORY }),
        ];
        let key = match self.device {
            Device::Touch => "Тап",
            Device::Gamepad => "A",
            Device::Keys if self.window.steered => "Enter",
            Device::Keys => "Клик",
        };
        if b.asked(k) {
            lines.push((format!("Держать {}", b.keep_text(k)), TEXT));
            let act = if k != self.cargo_focus(b) {
                format!("{key} - выделить, «-» и «+» меняют число")
            } else if b.ask_count() > 1 {
                format!("Выбрано. {key} - снять")
            } else {
                "Один груз остаётся всегда. Сначала выбери другой".to_owned()
            };
            lines.push((act, HEAD));
        } else if !locked {
            lines.push((
                format!("{key} - пусть носит и это. Несколько грузов носит по очереди"),
                HEAD,
            ));
        }
        lines
    }

    pub(super) fn keep_tip(&self, b: RequestBox<'_>, up: bool) -> Vec<(String, u32)> {
        let k = self.cargo_focus(b);
        let name = self.world.catalog.item_name(RequestBox::CARGO[k]);
        let how = if up {
            "Больше"
        } else {
            "Меньше. После 10 - без предела"
        };
        vec![
            (format!("{name}: держать {}", b.keep_text(k)), TEXT),
            (how.into(), HEAD),
        ]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, screen::Screen};
    use mur_glitch_core::{body::cell_of, catalog::Machine, worldgen::Cell};

    fn opened(device: Device) -> Scene {
        let mut scene = terrace();
        let size = if device == Device::Touch {
            (2400, 1080)
        } else {
            (1280, 720)
        };
        scene.fit(
            Screen {
                size,
                dpi: 420,
                ..Screen::default()
            }
            .frame(),
            device,
        );
        let (x, y) = cell_of(scene.world.hero.position);
        let cell = Cell { x: x + 1, y };
        scene.world.build(Machine::RequestBox, cell).unwrap();
        scene.open_window(Some(cell));
        scene
    }

    fn press(scene: &mut Scene, want: Spot) {
        let Area(x, y, w, h) = scene
            .spots()
            .into_iter()
            .find(|&(s, _)| s == want)
            .unwrap()
            .1;
        let (left, top) = scene.shape.stage();
        scene.press_window((left + x + w / 2, top + y + h / 2), false, false);
    }

    #[test]
    fn tap_to_add_focus_then_remove_and_keep_the_limit() {
        for device in [Device::Keys, Device::Touch] {
            let mut s = opened(device);
            let coal = Spot::Cargo(0);
            let copper = Spot::Cargo(1);
            let iron = Spot::Cargo(5);
            let original = s.world.bag.clone();
            let hand = s.world.hand;
            let controls = s.spots();
            let asks = s.request_spots();
            assert_eq!(asks.len(), 10);
            for (spot, Area(x, y, w, h)) in asks {
                for &(sibling, Area(a, b, l, t)) in &controls {
                    assert!(
                        spot == sibling || x + w <= a || a + l <= x || y + h <= b || b + t <= y,
                        "{spot:?} {sibling:?} {device:?}"
                    );
                }
            }
            if device == Device::Touch {
                press(&mut s, Spot::Look);
                press(&mut s, copper);
                assert_eq!(s.window.shown, Some(copper));
                assert_eq!(s.opened_request().unwrap().asks, 1);
            }
            press(&mut s, Spot::More);
            press(&mut s, copper);
            press(&mut s, Spot::More);
            press(&mut s, Spot::More);
            press(&mut s, iron);
            assert_eq!(s.window.told.1, WARN);
            let b = s.opened_request().unwrap();
            assert_eq!(b.asks, 3);
            assert_eq!(s.cargo_focus(b), 1);
            assert_eq!(&b.keeps[..2], &[10, 20]);
            press(&mut s, coal);
            let b = s.opened_request().unwrap();
            assert_eq!(s.cargo_focus(b), 0);
            assert_eq!(b.asks, 3);
            press(&mut s, coal);
            press(&mut s, Spot::Less);
            let b = s.opened_request().unwrap();
            assert_eq!(s.cargo_focus(b), 1);
            assert_eq!(b.asks, 2);
            assert_eq!(&b.keeps[..2], &[10, 10]);
            press(&mut s, copper);
            assert_eq!(s.window.told.1, WARN);
            assert_eq!(s.opened_request().unwrap().asks, 2);
            press(&mut s, coal);
            assert_eq!(s.opened_request().unwrap().keep_of(0), 10);
            assert_eq!(s.world.hand, hand);
            assert_eq!(s.world.bag, original);
            let cell = s.opened_request().unwrap().cell;
            s.close_window();
            s.open_window(Some(cell));
            assert_eq!(s.cargo_focus(s.opened_request().unwrap()), 1);
        }
    }

    /// Ящик желаний на языке игрока: грузы, сколько держать, подсказки и ответы.
    #[test]
    fn the_request_box_speaks_every_language() {
        use crate::scene::tests::proof::{proofread, Proof};
        let begin = || opened(Device::Keys);
        proofread(Proof::new("request"), begin, |scene, look| {
            look(scene, "open");
            for (step, spot) in [
                Spot::More,
                Spot::Cargo(1),
                Spot::More,
                Spot::Cargo(5),
                Spot::Cargo(1),
                Spot::Less,
                Spot::Cargo(0),
            ]
            .into_iter()
            .enumerate()
            {
                press(scene, spot);
                look(scene, &format!("press{step}"));
            }
            for k in 0..RequestBox::CARGO.len() {
                scene.window.shown = Some(Spot::Cargo(k));
                look(scene, &format!("tip{k}"));
            }
            for (spot, step) in [(Spot::More, "tip-more"), (Spot::Less, "tip-less")] {
                scene.window.shown = Some(spot);
                look(scene, step);
            }
        });
    }
}
