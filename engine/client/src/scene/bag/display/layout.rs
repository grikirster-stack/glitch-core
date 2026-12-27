use super::Area;
use crate::screen::Frame;
use mur_glitch_core::world::Display;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Button {
    Close,
    Draw(bool),
    Color(u8),
    Paint,
    Clear,
    Alphabet,
    Erase,
    Letter(usize),
}

/// Кнопки и табло в точках кадра. Размер места на табло кратен восьми,
/// чтобы все точки были целые. У длинной строки виден кусок вокруг курсора.
pub(super) struct Layout {
    pub group: Vec<Display>,
    pub place: usize,
    pub drawing: bool,
    pub abc: u8,
    pub frame: Area,
    pub view: Area,
    pub pad: Area,
    tools: (i32, i32),
    first: (i32, i32),
    side: i32,
}

impl Layout {
    pub fn new(
        shape: Frame,
        group: Vec<Display>,
        place: usize,
        drawing: bool,
        abc: u8,
    ) -> Option<Self> {
        let place = place.min(group.len().checked_sub(1)?);
        let (w, h) = shape.size;
        let [l, t, r, b] = shape.insets;
        let tall = h - t - b >= 574;
        let (width, height) = if tall { (472, 574) } else { (610, 344) };
        let x = ((w + l - r - width) / 2).clamp(0, w - width);
        let y = ((h + t - b - height) / 2).clamp(0, h - height);
        let frame = Area(x, y, width, height);
        let (view, tools, pad) = if tall {
            (
                Area(x + 10, y + 42, 452, 94),
                (x + 91, y + 142),
                Area(x + 100, y + 286, 272, 272),
            )
        } else {
            (
                Area(x + 10, y + 42, 290, 130),
                (x + 10, y + 178),
                Area(x + 312, y + 44, 288, 288),
            )
        };
        let xs = group.iter().map(|s| s.cell.x);
        let ys = group.iter().map(|s| s.cell.y);
        let (left, top) = (xs.clone().min()?, ys.clone().min()?);
        let (cols, rows) = (xs.max()? - left + 1, ys.max()? - top + 1);
        let side = ((view.2 / cols).min(view.3 / rows) / 8 * 8).clamp(16, 96);
        let offset = |start: i32, room: i32, n: i32, low: i32, selected: i32| {
            let spare = room - n * side;
            let position = if spare >= 0 {
                spare / 2
            } else {
                (room / 2 - (selected - low) * side - side / 2).clamp(spare, 0)
            };
            start + position - low * side
        };
        let cell = group[place].cell;
        let first = (
            offset(view.0, view.2, cols, left, cell.x),
            offset(view.1, view.3, rows, top, cell.y),
        );
        Some(Self {
            group,
            place,
            drawing,
            abc,
            frame,
            view,
            pad,
            tools,
            first,
            side,
        })
    }

    pub fn visible(&self, i: usize) -> Option<Area> {
        let c = self.group[i].cell;
        let d = self.side;
        let (x, y) = (self.first.0 + c.x * d, self.first.1 + c.y * d);
        (self.view.holds((x, y)) && self.view.holds((x + d - 1, y + d - 1)))
            .then_some(Area(x, y, d, d))
    }

    pub fn key(&self, i: usize) -> Area {
        let d = self.pad.2 / 8;
        Area(
            self.pad.0 + i as i32 % 8 * d,
            self.pad.1 + i as i32 / 8 * d,
            d,
            d,
        )
    }

    pub fn dot_at(&self, (x, y): (i32, i32)) -> Option<(usize, usize)> {
        let read = |Area(a, b, w, _): Area| ((y - b) * 8 / w * 8 + (x - a) * 8 / w) as usize;
        if self.drawing && self.pad.holds((x, y)) {
            return Some((self.place, read(self.pad)));
        }
        if !self.view.holds((x, y)) {
            return None;
        }
        (0..self.group.len()).find_map(|i| {
            let area = self.visible(i)?;
            area.holds((x, y)).then(|| (i, read(area)))
        })
    }

    pub fn buttons(&self) -> Vec<(Button, Area)> {
        use Button::*;
        let Area(a, b, w, _) = self.frame;
        let (x, y) = self.tools;
        let mut keys = vec![
            (Close, Area(a + w - 56, b + 5, 48, 32)),
            (Draw(false), Area(x, y, 143, 32)),
            (Draw(true), Area(x + 147, y, 143, 32)),
            (Paint, Area(x, y + 72, 143, 32)),
            (Clear, Area(x + 147, y + 72, 143, 32)),
            (Alphabet, Area(x, y + 108, 143, 32)),
            (Erase, Area(x + 147, y + 108, 143, 32)),
        ];
        for i in 0..7 {
            keys.push((Color(i + 1), Area(x + 42 * i32::from(i), y + 36, 38, 32)));
        }
        if !self.drawing {
            for (i, ch) in Display::TABLES[usize::from(self.abc)].chars().enumerate() {
                let area = self.key(9 + i % 7 + i / 7 * 8);
                keys.push((Letter(Display::index_of(ch).unwrap()), area));
            }
        }
        keys
    }
}
