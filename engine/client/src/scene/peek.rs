//! Что лежит в закрытом сундуке. Подсказка следует за той же целью, что и E
//! (`HUD.peek_rect`, `HUD._draw_peek`).
use super::{hud, Scene};
use crate::{render::Canvas, screen::Frame, text};
use mur_glitch_core::{art::SIZE, catalog::Item, world::ChestPeek};

const EDGE: u32 = 0x7fe6d2;
const GAP: i32 = 4;

struct Plate {
    x: i32,
    y: i32,
    wide: i32,
    tall: i32,
    pad: i32,
    icon: i32,
    font: i32,
}

impl Plate {
    fn above(
        frame: Frame,
        phone: bool,
        // Угол клетки сундука в кадре и её сторона.
        ((x, y), side): ((i32, i32), i32),
        key_top: i32,
        parts: &[(Item, String)],
    ) -> Self {
        let [left, top, right, _] = frame.insets;
        let room = frame.size.0 - left - right - 2 * GAP;
        let (tall, pad, icon) = if phone { (28, 6, 22) } else { (20, 4, 16) };
        let width = |font| {
            let mut wide = pad;
            for (item, words) in parts {
                if *item != Item::NONE {
                    wide += icon + 2;
                }
                wide += text::width(words, font) + pad;
            }
            wide
        };
        // На телефоне числа крупнее, пока все пять видов помещаются между вырезами.
        let font = if phone && width(2) <= room { 2 } else { 1 };
        let wide = width(font);
        let from = left + GAP;
        let x = (x + side / 2 - wide / 2).clamp(from, from + (room - wide).max(0));
        // Клавиша могла подняться выше соседней таблички. У верхнего края
        // переносим подсказку под сундук, чтобы текст не закрыли часы.
        let above = key_top.min(y) - GAP - tall;
        let safe = top + hud::DAY_BOTTOM + GAP;
        let y = if above < safe {
            (y + side + GAP).max(safe)
        } else {
            above
        };
        Self {
            x,
            y,
            wide,
            tall,
            pad,
            icon,
            font,
        }
    }
}

impl Scene {
    pub(super) fn draw_peek(
        &self,
        canvas: &mut Canvas,
        peek: &ChestPeek,
        at: (i32, i32),
        key_top: i32,
    ) {
        let mut parts = Vec::with_capacity(peek.items().len() + 1);
        for &(item, n) in peek.items() {
            parts.push((item, n.to_string()));
        }
        if parts.is_empty() {
            parts.push((Item::NONE, self.lang.text("пусто").into()));
        } else if peek.more > 0 {
            parts.push((Item::NONE, format!("+{}", peek.more)));
        }
        let Plate {
            x,
            y,
            wide,
            tall,
            pad,
            icon,
            font,
        } = Plate::above(
            self.shape,
            self.by_touch(),
            (at, self.grown(SIZE)),
            key_top,
            &parts,
        );
        canvas.rect(x, y, wide, tall, hud::PLATE);
        canvas.rect(x, y, wide, 2, EDGE);
        let mut left = x + pad;
        for (item, words) in parts {
            if item != Item::NONE {
                self.draw_icon(canvas, item, (left, y + (tall - icon) / 2 + 1), icon);
                left += icon + 2;
            }
            canvas.label(left, y + (tall - font * 7) / 2 + 1, font, &words, hud::LINE);
            left += text::width(&words, font) + pad;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::tests::terrace,
        screen::{Screen, STAGE},
        Action, HEIGHT, WIDTH,
    };
    use mur_glitch_core::{catalog::Machine, inventory::Stack, worldgen::Cell};

    #[test]
    fn fits_between_insets_above_the_key_or_below_the_chest() {
        let mut parts = vec![(Item::COAL, "120".to_owned()); 5];
        parts.push((Item::NONE, "+2".to_owned()));
        for size in [(1280, 720), (1600, 720), (1290, 600), (1280, 2844)] {
            let frame = Screen {
                size,
                dpi: 420,
                insets: [72, 36, 48, 20],
            }
            .frame();
            let [left, top, right, _] = frame.insets;
            let mid = frame.size.0 / 2;
            let desk = Plate::above(frame, false, ((mid, 150), SIZE), 105, &parts);
            assert!(desk.y + desk.tall <= 105 - GAP);
            assert_eq!(desk.x, mid + SIZE / 2 - desk.wide / 2);
            let high = Plate::above(frame, false, ((mid, top + 48), SIZE), top + 33, &parts);
            assert_eq!(high.y, top + 48 + SIZE + GAP);
            for x in [left, mid, frame.size.0 - right - SIZE] {
                let plate = Plate::above(frame, true, ((x, top + 20), SIZE), top + 5, &parts);
                assert!(
                    plate.x >= left + GAP && plate.x + plate.wide <= frame.size.0 - right - GAP
                );
                assert_eq!(plate.y, top + 20 + SIZE + GAP);
                assert!(plate.tall * 10 > desk.tall * 13);
            }
        }
    }

    #[test]
    fn follows_the_closed_chest_without_opening_it() {
        let mut scene = terrace();
        let cell = Cell { x: 102, y: 13 };
        scene.world.build(Machine::Chest, cell).unwrap();
        let i = scene.world.building_at(cell).unwrap();
        let (left, top) = scene.corner();
        scene.pointer = (cell.x * SIZE + 8 - left, cell.y * SIZE + 8 - top);
        assert_eq!(scene.target().unwrap().cell, cell);
        let width = |scene: &Scene| {
            let mut dots = vec![0; WIDTH * HEIGHT];
            scene.draw_hud(&mut Canvas::new(&mut dots, STAGE.size));
            let row = (cell.y * SIZE - top - 15 - GAP - 20) as usize;
            dots[row * WIDTH..(row + 1) * WIDTH]
                .iter()
                .filter(|&&dot| dot == 0xff000000 | EDGE)
                .count()
        };
        assert_eq!(width(&scene), 8 + text::width("пусто", 1) as usize);
        let slots = &mut scene.world.buildings[i].chest.as_mut().unwrap().slots;
        slots[0] = Stack::new(Item::COAL, 4);
        slots[1] = Stack::new(Item::COAL, 9);
        assert_eq!(width(&scene), 8 + 16 + 2 + text::width("13", 1) as usize);
        assert!(!scene.has_window());
        scene.choose(Action::Bag);
        assert!(scene.has_window());
        assert_eq!(width(&scene), 0);
    }
}
