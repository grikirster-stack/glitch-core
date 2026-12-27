//! Чертёж домика из VillageHouse.generate: блоки, крыша, окна, дверь, труба и садик.
//! Размеры в пикселях считаем от левого нижнего угла корпуса, вверх — минус.
//! Краски, вещи у стены и лестницу на крышу добавляет [`crate::houses`].

use super::plants::PlantKind;
use crate::canvas::Rect;
use crate::houses::roofs;
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::Biome;
use alloc::{format, string::String, vec, vec::Vec};

/// Клетка в пикселях.
const C: f64 = 16.0;
const FLOOR1: i32 = 4;
const FLOOR2: i32 = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Kind {
    Elder,
    Smith,
    Hero,
    Garden,
    Alien,
    Scout,
    Stars,
    Town,
    Hall,
    Bakery,
}

impl Kind {
    /// Номер жителя, чей это дом.
    pub(crate) fn owner(self) -> Option<usize> {
        match self {
            Self::Elder => Some(0),
            Self::Smith => Some(1),
            Self::Scout => Some(2),
            Self::Garden => Some(3),
            Self::Stars => Some(4),
            Self::Alien => Some(5),
            Self::Hero | Self::Town | Self::Hall | Self::Bakery => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Roof {
    Gable,
    Steep,
    ShedLeft,
    ShedRight,
    Flat,
    Dome,
    Observatory,
    /// Карниз под следующим этажом.
    Ledge,
    None,
}

/// Блок стен. Столбцы и ряды в клетках, правый и верхний края не входят.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Block {
    pub cols: (i32, i32),
    pub rows: (i32, i32),
    pub roof: Roof,
    pub rise: f64,
    /// Пристройка — не часть основного корпуса.
    pub wing: bool,
    pub tower: bool,
    pub crenel: bool,
}

impl Block {
    pub(crate) fn width(&self) -> f64 {
        f64::from(self.cols.1 - self.cols.0) * C
    }

    pub(crate) fn left(&self) -> f64 {
        f64::from(self.cols.0) * C
    }

    /// Стена без фронтона.
    pub(crate) fn area(&self) -> Rect {
        let side = |cells: i32| (cells * 16) as f32;
        let (w, h) = (self.cols.1 - self.cols.0, self.rows.1 - self.rows.0);
        Rect::new(side(self.cols.0), side(-self.rows.1), side(w), side(h))
    }

    fn eave(&self) -> f64 {
        f64::from(-self.rows.1) * C
    }

    /// Верх стены с фронтоном над x.
    pub(crate) fn roof_line(&self, x: f64) -> f64 {
        let f = ((x - self.left()) / self.width().max(1.0)).clamp(0.0, 1.0);
        let share = match self.roof {
            Roof::Gable | Roof::Steep => 1.0 - (f - 0.5).abs() * 2.0,
            Roof::ShedLeft => 1.0 - f,
            Roof::ShedRight => f,
            _ => 0.0,
        };
        self.eave() - self.rise * share
    }
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Window {
    pub x: f32,
    pub y: f32,
    pub round: bool,
    /// Сторона квадратного окна или радиус круглого.
    pub size: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Chimney {
    pub x: f64,
    pub width: f64,
    pub top: f64,
    pub base: f64,
}

/// Участок сбоку от дома. Столбцы считаем от левого края корпуса.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Garden {
    /// Слева -1, справа 1.
    pub side: i32,
    pub cols: (i32, i32),
    pub fence: bool,
    pub bush: Option<i32>,
    pub tree: Option<(PlantKind, i32)>,
    pub tulips: i32,
    pub tulip_seed: u32,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct House {
    pub kind: Kind,
    /// Номер в VillageHouse.STYLES, по нему выбираются краски.
    pub style: u8,
    pub seed: i64,
    /// Ширина корпуса с пристройкой, в клетках.
    pub cols: i32,
    pub blocks: Vec<Block>,
    pub windows: Vec<Window>,
    /// Левый верхний угол и ширина ящиков с цветами.
    pub flower_boxes: Vec<(f32, f32, f64)>,
    pub balconies: Vec<(f32, f32)>,
    pub door: f64,
    pub chimney: Option<Chimney>,
    pub garden: Option<Garden>,
    /// Большой куст у стены: -1 слева, 1 справа.
    pub big_bush: i32,
    pub sunflower: bool,
    /// Навес лавки, номер в VillageHouse.AWNINGS.
    pub awning: Option<usize>,
}

impl House {
    /// budget — ширина участка в клетках, в неё дом влезает вместе с садиком.
    /// Ратуша (hall) — городской дом любого из трёх окрасов.
    pub fn draft(style: u8, hall: bool, seed: i64, budget: i32, biome: Biome) -> Self {
        let kind = match style {
            0 => Kind::Elder,
            1 => Kind::Smith,
            2 => Kind::Hero,
            3 => Kind::Garden,
            4 => Kind::Alien,
            5 => Kind::Scout,
            6 => Kind::Stars,
            10 => Kind::Bakery,
            _ if hall => Kind::Hall,
            _ => Kind::Town,
        };
        let mut house = Self {
            kind,
            style,
            seed,
            cols: 0,
            blocks: Vec::new(),
            windows: Vec::new(),
            flower_boxes: Vec::new(),
            balconies: Vec::new(),
            door: 0.0,
            chimney: None,
            garden: None,
            big_bush: 0,
            sunflower: false,
            awning: None,
        };
        let mut rng = Rng::new(seed);
        // Краски выбираются первыми. Сами цвета здесь не нужны, но числа тратим.
        rng.int(0, roofs(style, biome).len() as i32 - 1);
        if kind != Kind::Hero {
            rng.randf();
        }
        match kind {
            Kind::Scout => {
                house.cols = 7;
                house.door = f64::from(house.cols) * C - 34.0;
            }
            Kind::Town | Kind::Hall => house.town(&mut rng, budget),
            _ => house.cottage(&mut rng, budget, biome),
        }
        house
    }

    /// Городской дом стоит стена к стене с соседями.
    pub(crate) fn is_town(&self) -> bool {
        matches!(self.kind, Kind::Town | Kind::Hall)
    }

    /// Дом жителя на лугу, в снегу, в горах и в лесу — сруб.
    pub(crate) fn is_cabin(&self, biome: Biome) -> bool {
        use Kind::*;
        matches!(self.kind, Elder | Smith | Hero | Garden | Stars)
            && matches!(
                biome,
                Biome::Meadow | Biome::Snow | Biome::Mountains | Biome::Forest
            )
    }

    pub(crate) fn width(&self) -> f64 {
        f64::from(self.cols) * C
    }

    pub(crate) fn door_height(&self) -> f64 {
        if self.kind == Kind::Smith {
            44.0
        } else {
            46.0
        }
    }

    /// Пристройка сбоку.
    pub(crate) fn wing(&self) -> Option<&Block> {
        self.blocks.iter().find(|block| block.wing)
    }

    /// Первый этаж основного корпуса.
    pub(crate) fn ground(&self) -> &Block {
        let mut main = self.blocks.iter().filter(|block| !block.wing);
        main.find(|block| block.rows.0 == 0)
            .unwrap_or(&self.blocks[0])
    }

    /// Верхний этаж основного корпуса, в доме без него — первый.
    pub(crate) fn top(&self) -> &Block {
        let main = self.blocks.iter().filter(|block| !block.wing);
        main.reduce(|top, block| {
            if block.rows.0 > top.rows.0 {
                block
            } else {
                top
            }
        })
        .unwrap_or(&self.blocks[0])
    }

    /// Отпечаток чертежа (`VillageHouse.signature`): в городе двух одинаковых домов рядом не бывает, а
    /// внутри по нему расставлены вещи.
    pub(crate) fn signature(&self) -> String {
        let mut out = String::new();
        for block in &self.blocks {
            let roof = match block.roof {
                Roof::Gable => "gable",
                Roof::Steep => "steep",
                Roof::ShedLeft => "shed_l",
                Roof::ShedRight => "shed_r",
                Roof::Flat => "flat",
                Roof::Ledge => "ledge",
                Roof::Dome => "dome",
                Roof::Observatory => "obs",
                Roof::None => "none",
            };
            let ((left, right), (low, high)) = (block.cols, block.rows);
            out += &format!("{left}-{right}/{low}-{high}:{roof} ");
        }
        let (windows, door, chimney) = (self.windows.len(), self.door, self.chimney.is_some());
        let garden = self
            .garden
            .map_or("-".into(), |garden| format!("{}", garden.cols.1));
        let tree = match self.garden.and_then(|garden| garden.tree) {
            Some((PlantKind::Apple, _)) => "apple",
            Some(_) => "sakura",
            None => "",
        };
        out + &format!("w{windows} d{door:.0} c{chimney} g{garden} t{tree}")
    }

    /// Столбцы, которые занимает дом: свес крыши, садик, куст и место хозяина справа.
    pub fn footprint(&self) -> (i32, i32) {
        if self.is_town() {
            return (0, self.cols);
        }
        let (mut left, mut right) = (-1, self.cols + 2);
        if self.big_bush < 0 {
            left = -2;
        }
        if let Some(garden) = self.garden {
            // Крона дерева шире его клетки ещё на две.
            let crown = if garden.tree.is_some() { 2 } else { 0 };
            if garden.side < 0 {
                left = left.min(garden.cols.0 - 1 - crown);
            } else {
                right = right.max(garden.cols.1 + 1 + crown);
            }
        }
        (left, right)
    }

    /// Хозяин стоит справа от дома.
    pub fn owner_col(&self) -> i32 {
        self.cols + 1
    }

    /// Куст у стены, куст и дерево садика со столбцами от левого края корпуса.
    pub fn plants(&self) -> Vec<(PlantKind, i32)> {
        let mut out = Vec::new();
        if self.big_bush != 0 {
            let col = if self.big_bush < 0 { -1 } else { self.cols };
            out.push((PlantKind::Bush, col));
        }
        if let Some(garden) = self.garden {
            out.extend(garden.bush.map(|col| (PlantKind::Bush, col)));
            out.extend(garden.tree);
        }
        out
    }

    fn cottage(&mut self, rng: &mut Rng, budget: i32, biome: Biome) {
        use Kind::*;
        let kind = self.kind;
        // Сруб — двускатный, без плоских крыш с зубцами.
        let cabin = self.is_cabin(biome);
        let mut room = (budget - 3).max(6);
        let chance = match kind {
            Garden => 1.0,
            Hero => 0.7,
            Elder => 0.5,
            Smith => 0.35,
            Alien => 0.45,
            _ => 0.0,
        };
        let mut garden = 0;
        if room >= 12 && rng.chance(chance) {
            garden = rng.int(3, (room - 9).min(5));
            room -= garden + 3;
        }
        let mut main = rng.int(6, room.min(9));
        match kind {
            Hero => main = 6,
            Stars | Alien => main = main.min(7),
            _ => (),
        }
        let spare = room - main;
        let chance = match kind {
            Smith => 0.75,
            Elder => 0.45,
            Garden => 0.4,
            Alien => 0.35,
            _ => 0.0,
        };
        let mut wing = 0;
        let mut wing_left = false;
        if spare >= 3 && rng.chance(chance) {
            wing = rng.int(3, spare.min(4));
            wing_left = rng.chance(0.5);
        }
        let start = if wing_left { wing } else { 0 };
        let end = start + main;
        self.cols = main + wing;
        if wing > 0 {
            let slope = if wing_left {
                Roof::ShedRight
            } else {
                Roof::ShedLeft
            };
            let flat = (kind == Smith && rng.chance(0.5)) || kind == Alien;
            let left = if wing_left { 0 } else { end };
            self.blocks.push(Block {
                cols: (left, left + wing),
                rows: (0, FLOOR2),
                roof: if flat && !cabin { Roof::Flat } else { slope },
                rise: f64::from(wing) * C * 0.45,
                wing: true,
                tower: false,
                crenel: rng.chance(0.5),
            });
        }

        let two = rng.chance(match kind {
            Elder => 1.0,
            Garden | Alien => 0.3,
            Smith => 0.15,
            _ => 0.0,
        });
        let mut roof = match kind {
            Hero => Roof::Gable,
            Alien => Roof::Dome,
            Stars => Roof::Observatory,
            Smith => {
                [Roof::Flat, Roof::Gable, Roof::ShedLeft, Roof::ShedRight][rng.int(0, 3) as usize]
            }
            Elder if rng.chance(0.6) => Roof::Steep,
            Elder => Roof::Gable,
            _ => [
                Roof::Gable,
                Roof::Gable,
                Roof::Steep,
                Roof::ShedLeft,
                Roof::ShedRight,
            ][rng.int(0, 4) as usize],
        };
        let low_gable = cabin && roof == Roof::Flat;
        if low_gable {
            roof = Roof::Gable;
        }
        let mut top = Block {
            cols: (start, end),
            rows: (0, FLOOR1),
            roof,
            rise: 0.0,
            wing: false,
            tower: false,
            crenel: rng.chance(0.6),
        };
        if two {
            let narrow = main >= 7 && rng.chance(0.55);
            let inset = i32::from(narrow);
            let trim = i32::from(narrow && main >= 8 && rng.chance(0.5));
            self.blocks.push(Block {
                roof: if narrow { Roof::Ledge } else { Roof::None },
                ..top
            });
            top.cols = (start + inset, end - inset - trim);
            top.rows = (FLOOR1, FLOOR1 + FLOOR2);
        }
        let width = top.width();
        top.rise = match top.roof {
            Roof::Gable => {
                let pitch = match kind {
                    Hero => 1.05,
                    _ if low_gable => 0.75,
                    _ => rng.between(0.6, 0.9),
                };
                width * 0.5 * pitch
            }
            Roof::Steep => width * 0.5 * rng.between(1.15, 1.35),
            Roof::ShedLeft | Roof::ShedRight => width * rng.between(0.3, 0.42),
            _ => 0.0,
        };
        self.blocks.push(top);

        let chance = match kind {
            Smith | Hero => 1.0,
            Alien | Stars => 0.0,
            _ => 0.8,
        };
        if rng.chance(chance) && !matches!(top.roof, Roof::Dome | Roof::Observatory) {
            let mut right = kind == Hero || rng.chance(0.5);
            match top.roof {
                Roof::ShedLeft => right = false,
                Roof::ShedRight => right = true,
                _ => (),
            }
            let wide = matches!(kind, Smith | Bakery);
            let chimney = if wide { 24.0 } else { 16.0 };
            let share = match (kind, right) {
                (Hero, _) => 0.68,
                (_, true) => 0.70,
                _ => 0.16,
            };
            let x = top.left() + width * share;
            let line = top.roof_line(x + chimney * 0.5);
            let peak = top.eave() - top.rise;
            let high = line - rng.between(1.6, 2.4) * C;
            self.chimney = Some(Chimney {
                x,
                width: chimney,
                top: high.min(peak + rng.between(2.0, 12.0)),
                base: line + 8.0,
            });
        }

        // Дверь занимает две клетки, окна первого этажа — такие же слоты мимо неё.
        let door = if kind == Hero {
            start + 3
        } else {
            rng.int(start + 1, end - 3)
        };
        self.door = f64::from(door) * C + 5.0;
        let mut slots = Vec::new();
        let mut col = start;
        while col + 2 <= end {
            if col + 2 <= door || col >= door + 2 {
                slots.push(col);
                col += 2;
            } else {
                col = door + 2;
            }
        }
        let count = if kind == Hero {
            slots = vec![start];
            1
        } else {
            rng.int(1, (slots.len() as i32).min(3))
        };
        let round = matches!(kind, Alien | Stars) || (kind == Smith && rng.chance(0.5));
        let chance = match kind {
            Garden => 1.0,
            Elder => 0.3,
            Hero => 0.0,
            _ => 0.15,
        };
        let sill = f64::from(-FLOOR1) * C;
        for slot in pick(slots, count, rng) {
            let x = f64::from(slot) * C + 3.0;
            if round {
                self.window(x + 13.0, sill + 26.0, true, 10.0);
            } else {
                self.window(x, sill + 12.0, false, 26.0);
                if rng.chance(chance) {
                    let corner = ((x - 3.0) as f32, (sill + 40.0) as f32);
                    self.flower_boxes.push((corner.0, corner.1, 32.0));
                }
            }
        }
        if two {
            let slots: Vec<i32> = (top.cols.0..top.cols.1 - 1).step_by(2).collect();
            let offset = (width - slots.len() as f64 * 2.0 * C) * 0.5;
            let count = rng.int(1, (slots.len() as i32).min(3));
            for slot in pick(slots, count, rng) {
                let x = f64::from(slot) * C + 4.0 + offset;
                if round {
                    self.window(x + 12.0, top.eave() + 22.0, true, 9.0);
                } else {
                    self.window(x, top.eave() + 10.0, false, 24.0);
                }
            }
        }
        if matches!(top.roof, Roof::Gable | Roof::Steep)
            && top.rise > 34.0
            && (kind == Elder || rng.chance(0.45))
        {
            self.gable_window(&top);
        }
        if let Some(wing) = self.blocks.iter().find(|b| b.wing).copied() {
            let middle = wing.left() + wing.width() * 0.5;
            if matches!(kind, Smith | Alien) || rng.chance(0.4) {
                self.window(middle, wing.eave() + 22.0, true, 8.0);
            } else {
                self.window(middle - 12.0, wing.eave() + 10.0, false, 24.0);
            }
        }
        self.sunflower = kind == Garden && rng.chance(0.6);
        if garden > 0 {
            self.garden = Some(self.plant_garden(garden, rng));
        }
        let side = self.garden.map_or(0, |g| g.side);
        let mut bush = match kind {
            Hero => -1,
            _ if rng.chance(0.5) => {
                if rng.chance(0.5) {
                    1
                } else {
                    -1
                }
            }
            _ => 0,
        };
        if side != 0 && bush == side {
            bush = -bush;
        }
        self.big_bush = bush;
    }

    fn plant_garden(&self, cols: i32, rng: &mut Rng) -> Garden {
        let left = rng.chance(0.5);
        let start = if left { -1 - cols } else { self.cols + 2 };
        let end = start + cols;
        let (near, far) = if left {
            (end - 1, start)
        } else {
            (start, end - 1)
        };
        let mut garden = Garden {
            side: if left { -1 } else { 1 },
            cols: (start, end),
            fence: rng.chance(0.75),
            bush: Some(near),
            tree: None,
            tulips: rng.int(2, 5),
            tulip_seed: rng.word(),
        };
        if rng.chance(if self.kind == Kind::Garden { 1.0 } else { 0.75 }) {
            let tree = if rng.chance(0.55) {
                PlantKind::Apple
            } else {
                PlantKind::Sakura
            };
            garden.tree = Some((tree, far));
            if cols <= 3 {
                garden.bush = None;
            }
        }
        garden
    }

    /// Городской дом во всю ширину участка, от двух до четырёх этажей.
    /// У ратуши два этажа с зубцами и башня с часами над входом.
    fn town(&mut self, rng: &mut Rng, budget: i32) {
        let hall = self.kind == Kind::Hall;
        let cols = if hall { 9 } else { budget.clamp(5, 8) };
        self.cols = cols;
        let mut levels = 2;
        let mut roof = Roof::Flat;
        if !hall {
            use Roof::*;
            levels = [2, 2, 3, 3, 3, 4][rng.int(0, 5) as usize];
            roof = [Flat, Flat, Gable, Gable, Steep, ShedLeft, ShedRight][rng.int(0, 6) as usize];
            // Выше башни ратуши дома не растут.
            if levels == 4 && roof == Steep {
                roof = Gable;
            }
        }
        let attic = levels >= 3
            && cols >= 6
            && matches!(roof, Roof::Gable | Roof::Steep)
            && rng.chance(0.4);
        for level in 0..levels {
            let last = level == levels - 1;
            let inset = i32::from(attic && last);
            let floor = if level == 0 {
                0
            } else {
                FLOOR1 + (level - 1) * FLOOR2
            };
            self.blocks.push(Block {
                cols: (inset, cols - inset),
                rows: (floor, FLOOR1 + level * FLOOR2),
                roof: if last { roof } else { Roof::Ledge },
                rise: 0.0,
                wing: false,
                tower: false,
                crenel: hall,
            });
        }
        let top = self.blocks.last_mut().unwrap();
        let width = top.width();
        top.rise = match roof {
            Roof::Gable => width * 0.5 * rng.between(0.6, 0.85),
            Roof::Steep => width * 0.5 * rng.between(1.1, 1.3),
            Roof::ShedLeft | Roof::ShedRight => width * rng.between(0.25, 0.36),
            _ => 0.0,
        };
        let top = *top;
        let door = if hall {
            (cols - 2) / 2
        } else {
            rng.int(1, cols - 3)
        };
        self.door = f64::from(door) * C + 5.0;
        if hall {
            let base = top.rows.1;
            self.blocks.push(Block {
                cols: (3, 6),
                rows: (base, base + 8),
                roof: Roof::Steep,
                rise: 3.0 * C * 0.5 * 1.7,
                wing: false,
                tower: true,
                crenel: false,
            });
            self.window(4.5 * C, -(f64::from(base) + 1.6) * C, true, 6.0);
        } else if rng.chance(0.7) {
            let right = match (rng.chance(0.5), roof) {
                (_, Roof::ShedLeft) => false,
                (_, Roof::ShedRight) => true,
                (right, _) => right,
            };
            let x = top.left() + width * if right { 0.72 } else { 0.14 };
            let line = top.roof_line(x + 8.0);
            self.chimney = Some(Chimney {
                x,
                width: 14.0,
                top: line - rng.between(1.2, 1.9) * C,
                base: line + 8.0,
            });
        }
        // Витрины во всех слотах мимо двери.
        let shop = !hall && rng.chance(0.5);
        let mut col = 0;
        while col + 2 <= cols {
            if col + 2 <= door || col >= door + 2 {
                let x = f64::from(col) * C + 3.0;
                self.window(x, f64::from(-FLOOR1) * C + 12.0, false, 26.0);
                col += 2;
            } else if col < door {
                col += 1;
            } else {
                col = door + 2;
            }
        }
        if shop {
            self.awning = Some(rng.int(0, 3) as usize);
        }
        for block in self.blocks.clone() {
            if block.rows.0 == 0 || block.tower {
                continue;
            }
            let slots = (block.cols.1 - block.cols.0) / 2;
            let offset = (block.width() - f64::from(slots) * 2.0 * C) * 0.5;
            let balcony = rng.chance(0.35);
            for k in 0..slots {
                let x = block.left() + offset + f64::from(k) * 2.0 * C + 4.0;
                let y = block.eave() + 10.0;
                self.window(x, y, false, 24.0);
                if balcony && (slots < 3 || k == slots / 2) {
                    self.balconies.push(((x - 5.0) as f32, (y + 17.0) as f32));
                } else if rng.chance(0.3) {
                    let corner = ((x - 3.0) as f32, (y + 25.0) as f32);
                    self.flower_boxes.push((corner.0, corner.1, 30.0));
                }
            }
        }
        if matches!(roof, Roof::Gable | Roof::Steep) && top.rise > 30.0 {
            self.gable_window(&top);
        }
    }

    fn window(&mut self, x: f64, y: f64, round: bool, size: f64) {
        self.windows.push(Window {
            x: x as f32,
            y: y as f32,
            round,
            size,
        });
    }

    /// Круглое окошко во фронтоне.
    fn gable_window(&mut self, top: &Block) {
        let middle = (f64::from(top.cols.0) + f64::from(top.cols.1)) * 0.5 * C;
        self.window(middle, top.eave() - top.rise * 0.42, true, 6.0);
    }
}

/// count слотов слева направо.
fn pick(mut slots: Vec<i32>, count: i32, rng: &mut Rng) -> Vec<i32> {
    let count = (count as usize).min(slots.len());
    let mut out: Vec<i32> = (0..count)
        .map(|_| slots.remove(rng.int(0, slots.len() as i32 - 1) as usize))
        .collect();
    out.sort_unstable();
    out
}
