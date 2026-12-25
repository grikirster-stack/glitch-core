//! Эпизод со шлюзом. Координаты героя — середина ступней в пикселях.
//! Один вызов step соответствует 1/60 секунды игрового времени.

mod flow;
mod save;

pub const COLS: i32 = 32;
pub const ROWS: i32 = 18;
pub const CELL: i32 = 20;
const COUNT: usize = (COLS * ROWS) as usize;
pub const SEED: u32 = 31337;
pub const AIR: u8 = 0;
pub const STONE: u8 = 1;
pub const DIRT: u8 = 2;
const HEIGHT: i32 = 28;
const HALF: i32 = 8;
// Единица скорости для шага — 1/48 пикселя. После пересчёта с 16 на 20
// пикселей на клетку при 60 Гц скорости из player.gd выражаются целыми.
const SCALE: i32 = 48;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct World {
    tiles: [u8; COUNT],
    levels: [u8; COUNT],
    pub tick: u64,
    pub x: i32,
    pub y: i32,
    pub facing: i32,
    pub grounded: bool,
    pub blocks: u16,
    vx: i32,
    vy: i32,
    rx: i32,
    ry: i32,
}

fn index(x: i32, y: i32) -> usize {
    (y * COLS + x) as usize
}

fn inside(x: i32, y: i32) -> bool {
    (0..COLS).contains(&x) && (0..ROWS).contains(&y)
}

impl World {
    pub fn start() -> Self {
        let mut lines = include_str!("../fixtures/episode.txt").lines();
        let mut header = lines.next().unwrap().split_whitespace();
        assert_eq!(header.next().unwrap().parse::<u32>(), Ok(SEED));
        let mut world = Self {
            tiles: [AIR; COUNT],
            levels: [0; COUNT],
            tick: 0,
            x: header.next().unwrap().parse().unwrap(),
            y: header.next().unwrap().parse().unwrap(),
            facing: 1,
            grounded: true,
            blocks: 0,
            vx: 0,
            vy: 0,
            rx: 0,
            ry: 0,
        };
        for y in 0..ROWS {
            let row = lines.next().unwrap();
            assert_eq!(row.len(), COLS as usize);
            for (x, ch) in row.bytes().enumerate() {
                let i = index(x as i32, y);
                match ch {
                    b'.' => (),
                    b'+' => world.tiles[i] = DIRT,
                    b'#' => world.tiles[i] = STONE,
                    b'1'..=b'8' => world.levels[i] = ch - b'0',
                    _ => panic!("Неизвестная клетка снимка"),
                }
            }
        }
        assert!(lines.next().is_none());
        world
    }

    pub fn tile(&self, x: i32, y: i32) -> u8 {
        if inside(x, y) {
            self.tiles[index(x, y)]
        } else if y < 0 {
            AIR
        } else {
            STONE
        }
    }

    pub fn water(&self, x: i32, y: i32) -> u8 {
        if inside(x, y) {
            self.levels[index(x, y)]
        } else {
            0
        }
    }

    fn fits(&self, x: i32, y: i32) -> bool {
        if !(HALF..=COLS * CELL - HALF).contains(&x) || !(HEIGHT..=ROWS * CELL).contains(&y) {
            return false;
        }
        for row in (y - HEIGHT) / CELL..=(y - 1) / CELL {
            for col in (x - HALF) / CELL..=(x + HALF - 1) / CELL {
                if self.tile(col, row) != AIR {
                    return false;
                }
            }
        }
        true
    }

    pub fn step(&mut self, direction: i32, jump: bool) {
        let dx = direction.signum();
        if dx != 0 {
            self.facing = dx;
        }
        let acceleration = if dx == 0 { 32 } else { 25 };
        self.vx += (168 * dx - self.vx).clamp(-acceleration, acceleration);
        if jump && self.grounded {
            self.vy = -305;
        }
        self.vy = (self.vy + 15).min(520);
        // По одной оси за раз. Остатки копятся между шагами, в том числе в сохранении.
        self.rx += self.vx;
        let mx = self.rx / SCALE;
        self.rx %= SCALE;
        for _ in 0..mx.abs() {
            if !self.fits(self.x + mx.signum(), self.y) {
                self.vx = 0;
                self.rx = 0;
                break;
            }
            self.x += mx.signum();
        }
        self.ry += self.vy;
        let my = self.ry / SCALE;
        self.ry %= SCALE;
        for _ in 0..my.abs() {
            if !self.fits(self.x, self.y + my.signum()) {
                self.vy = 0;
                self.ry = 0;
                break;
            }
            self.y += my.signum();
        }
        self.grounded = !self.fits(self.x, self.y + 1);
        self.tick = self.tick.wrapping_add(1);
        if self.tick % 3 == 0 {
            self.flow();
        }
    }

    /// Сначала ближайшая преграда, иначе дальняя клетка перед героем.
    pub fn target(&self) -> (i32, i32) {
        let col = self.x / CELL + self.facing;
        let row = (self.y - 1) / CELL;
        if self.tile(col, row) == AIR && inside(col + self.facing, row) {
            (col + self.facing, row)
        } else {
            (col, row)
        }
    }

    fn can_reach(&self, x: i32, y: i32) -> bool {
        if !inside(x, y) {
            return false;
        }
        let dx = x * CELL + CELL / 2 - self.x;
        let dy = y * CELL + CELL / 2 - (self.y - HEIGHT / 2);
        dx * dx + dy * dy <= 112 * 112
    }

    pub fn dig(&mut self, x: i32, y: i32) -> bool {
        if !self.can_reach(x, y) || self.tile(x, y) != DIRT {
            return false;
        }
        self.tiles[index(x, y)] = AIR;
        self.blocks += 1;
        self.grounded = !self.fits(self.x, self.y + 1);
        true
    }

    pub fn place(&mut self, x: i32, y: i32) -> bool {
        if self.blocks == 0 || !self.can_reach(x, y) || self.tile(x, y) != AIR {
            return false;
        }
        let i = index(x, y);
        self.tiles[i] = DIRT;
        if !self.fits(self.x, self.y) {
            self.tiles[i] = AIR;
            return false;
        }
        // Вытесняем воду наверх, только если она поместится целиком.
        let amount = self.levels[i];
        if amount > 0 {
            if y == 0 || self.tile(x, y - 1) != AIR || self.water(x, y - 1) + amount > 8 {
                self.tiles[i] = AIR;
                return false;
            }
            self.levels[index(x, y - 1)] += amount;
            self.levels[i] = 0;
        }
        self.blocks -= 1;
        self.grounded = !self.fits(self.x, self.y + 1);
        true
    }
}
