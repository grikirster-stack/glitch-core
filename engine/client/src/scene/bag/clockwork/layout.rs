//! Где что стоит в окне пульта: лёжа лента слева, пуск справа от неё и палитра в два ряда, стоя — всё столбиком.
use super::Area;
use crate::screen::Frame;
use mur_glitch_core::{
    catalog::Item,
    clockwork::{Cmd, LONG},
    machines::TAPE_ROW as ROW,
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Key {
    Close,
    /// Клетка ленты. Слева от её середины курсор встанет перед ней, справа — после.
    Slot(usize),
    Cmd(Cmd),
    Erase,
    Clear,
    Run,
    Stop,
    Home,
    Slow,
    /// Списки поверх окна: что показать котику и перфокарты.
    Things,
    Cards,
    Thing(Item),
    /// Закрыть карты, свои карты и карты этого мира.
    Fold,
    Mine,
    World,
    /// Записать ленту на карту и вставить карту кодом.
    Save,
    Paste,
    Card(usize),
    /// Что сделать с выбранной картой.
    Load,
    Share,
    Code,
    Delete,
}

pub(super) struct Layout {
    pub tall: bool,
    pub frame: Area,
    pub keys: Vec<(Key, Area)>,
    /// Строка состояния и ответ окна: где начинаются и сколько в них строк.
    pub status: (i32, i32),
    pub note: (i32, i32),
}

/// Список поверх окна.
pub(super) struct Sheet {
    pub frame: Area,
    pub keys: Vec<(Key, Area)>,
    /// Под картами — что на выбранной, а над вещами — вопрос.
    pub story: (i32, i32),
}

/// Кнопки команд: сначала как ходить и что делать, потом блоки.
fn palette() -> impl Iterator<Item = Key> {
    Cmd::DEEDS.into_iter().chain(Cmd::BLOCKS).map(Key::Cmd)
}

/// Кнопки в ряд от левого края: ширина каждой, просвет и высота.
fn row(from: (i32, i32), tall: i32, gap: i32, keys: &[(Key, i32)]) -> Vec<(Key, Area)> {
    let mut x = from.0;
    let place = |&(key, wide): &(Key, i32)| {
        let area = Area(x, from.1, wide, tall);
        x += wide + gap;
        (key, area)
    };
    keys.iter().map(place).collect()
}

/// Сетка: `columns` клеток в ряд, каждая `wide × tall`.
fn grid(
    from: (i32, i32),
    columns: usize,
    (wide, tall): (i32, i32),
    gap: i32,
    keys: impl IntoIterator<Item = Key>,
) -> Vec<(Key, Area)> {
    let keys = keys.into_iter().enumerate();
    let place = |(i, key)| {
        let (column, row) = ((i % columns) as i32, (i / columns) as i32);
        let (x, y) = (from.0 + column * (wide + gap), from.1 + row * (tall + gap));
        (key, Area(x, y, wide, tall))
    };
    keys.map(place).collect()
}

impl Layout {
    /// Кадр стоя выше стольких точек.
    const TALL: i32 = 578;

    pub fn new(shape: Frame) -> Self {
        let (w, h) = shape.size;
        let [l, t, r, b] = shape.insets;
        let tall = h - t - b >= Self::TALL;
        let (width, height) = if tall { (600, Self::TALL) } else { (624, 348) };
        let x = ((w + l - r - width) / 2).clamp(0, w - width);
        let y = ((h + t - b - height) / 2).clamp(0, h - height);
        let frame = Area(x, y, width, height);
        let close = (Key::Close, Area(x + width - 56, y + 5, 48, 32));
        if tall {
            Self::column(frame, close)
        } else {
            Self::wide(frame, close)
        }
    }

    fn wide(frame @ Area(x, y, ..): Area, close: (Key, Area)) -> Self {
        use Key::*;
        let mut keys = vec![close];
        keys.extend(row((x + 266, y + 5), 32, 6, &[(Cards, 104), (Things, 186)]));
        keys.extend(grid(
            (x + 12, y + 44),
            ROW,
            (40, 40),
            5,
            (0..LONG).map(Slot),
        ));
        keys.extend(row((x + 378, y + 44), 40, 6, &[(Run, 124), (Stop, 106)]));
        keys.extend(row((x + 378, y + 89), 40, 6, &[(Slow, 124), (Home, 106)]));
        let palette = palette().chain([Erase, Clear]);
        keys.extend(grid((x + 13, y + 137), 9, (62, 48), 5, palette));
        Self {
            tall: false,
            frame,
            keys,
            status: (y + 245, 3),
            note: (y + 299, 2),
        }
    }

    fn column(frame @ Area(x, y, ..): Area, close: (Key, Area)) -> Self {
        use Key::*;
        let mut keys = vec![close];
        keys.extend(grid(
            (x + 16, y + 44),
            ROW,
            (64, 64),
            8,
            (0..LONG).map(Slot),
        ));
        keys.extend(grid((x + 10, y + 188), 5, (112, 46), 5, palette()));
        // Последний ряд неполный: рядом с «иначе» — «убрать» и «очистить».
        keys.extend(row(
            (x + 127, y + 341),
            46,
            5,
            &[(Erase, 229), (Clear, 229)],
        ));
        keys.extend(row(
            (x + 10, y + 393),
            32,
            6,
            &[(Things, 400), (Cards, 174)],
        ));
        let run = [(Run, 160), (Stop, 130), (Slow, 148), (Home, 124)];
        keys.extend(row((x + 10, y + 431), 38, 6, &run));
        Self {
            tall: true,
            frame,
            keys,
            status: (y + 476, 3),
            note: (y + 530, 2),
        }
    }

    /// Рамка списка такой высоты: посередине окна.
    fn over(&self, tall: i32) -> Area {
        let Area(x, y, w, h) = self.frame;
        Area(x + 10, y + (h - tall) / 2, w - 20, tall)
    }

    /// Что показать котику: по клетке на вещь.
    pub fn things(&self, things: &[Item]) -> Sheet {
        let (columns, cell) = if self.tall {
            (4, (136, 84))
        } else {
            (8, (68, 74))
        };
        let rows = things.len().div_ceil(columns) as i32;
        let frame @ Area(x, y, ..) = self.over(46 + rows * (cell.1 + 5) + 5);
        let things = things.iter().map(|&thing| Key::Thing(thing));
        Sheet {
            frame,
            keys: grid((x + 10, y + 46), columns, cell, 5, things),
            story: (y + 9, 2),
        }
    }

    /// Столько перфокарт, вкладки над ними и дела под ними.
    pub fn deck(&self, cards: usize) -> Sheet {
        use Key::*;
        let frame @ Area(x, y, w, _) = self.over(if self.tall { 538 } else { 310 });
        let mut keys = vec![(Fold, Area(x + w - 48, y + 4, 40, 28))];
        let (columns, cell, top, side) = if self.tall {
            keys.extend(row((x + 10, y + 38), 34, 6, &[(Mine, 277), (World, 277)]));
            keys.extend(row((x + 10, y + 78), 34, 6, &[(Save, 277), (Paste, 277)]));
            (3, (182, 70), y + 118, 135)
        } else {
            let tabs = [(Mine, 72), (World, 140), (Save, 190), (Paste, 164)];
            keys.extend(row((x + 10, y + 38), 34, 6, &tabs));
            (6, (92, 60), y + 78, 141)
        };
        keys.extend(grid((x + 10, top), columns, cell, 6, (0..cards).map(Card)));
        let story = top + if self.tall { 304 } else { 129 };
        let deeds = [Load, Share, Code, Delete].map(|key| (key, side));
        keys.extend(row((x + 10, story + 57), 36, 6, &deeds));
        Sheet {
            frame,
            keys,
            story: (story, 3),
        }
    }
}
