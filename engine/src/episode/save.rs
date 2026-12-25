//! Собственный слот прототипа. Версия формата входит в заголовок MGE1.
//! Все числа записываются младшим байтом вперёд, без привязки к ABI.

use super::{World, COUNT, DIRT, SCALE, SEED, STONE};

const PREFIX: &[u8] = b"MGE1";
const SIZE: usize = 4 + 4 + 8 + 6 * 4 + 1 + 2 + COUNT * 2 + 4;

// Контроль случайной порчи файла при записи и чтении.
fn checksum(data: &[u8]) -> u32 {
    data.iter().fold(0x811c9dc5, |h, b| {
        (h ^ u32::from(*b)).wrapping_mul(0x01000193)
    })
}

impl World {
    pub fn encode(&self) -> [u8; SIZE] {
        let mut bytes = [0; SIZE];
        bytes[..4].copy_from_slice(PREFIX);
        bytes[4..8].copy_from_slice(&SEED.to_le_bytes());
        bytes[8..16].copy_from_slice(&self.tick.to_le_bytes());
        let values = [self.x, self.y, self.vx, self.vy, self.rx, self.ry];
        for (dest, v) in bytes[16..40].as_chunks_mut::<4>().0.iter_mut().zip(values) {
            dest.copy_from_slice(&v.to_le_bytes());
        }
        bytes[40] = u8::from(self.facing > 0);
        bytes[41..43].copy_from_slice(&self.blocks.to_le_bytes());
        bytes[43..43 + COUNT].copy_from_slice(&self.tiles);
        bytes[43 + COUNT..SIZE - 4].copy_from_slice(&self.levels);
        let sum = checksum(&bytes[..SIZE - 4]);
        bytes[SIZE - 4..].copy_from_slice(&sum.to_le_bytes());
        bytes
    }

    pub fn decode(bytes: &[u8]) -> Option<Self> {
        if bytes.len() != SIZE
            || &bytes[..4] != PREFIX
            || bytes[4..8] != SEED.to_le_bytes()
            || bytes[SIZE - 4..] != checksum(&bytes[..SIZE - 4]).to_le_bytes()
        {
            return None;
        }
        let mut w = Self::start();
        let initial_blocks = w.tiles.iter().filter(|&&t| t == DIRT).count();
        let initial_water: u16 = w.levels.iter().map(|&v| u16::from(v)).sum();
        w.tick = u64::from_le_bytes(bytes[8..16].try_into().ok()?);
        let mut fields = bytes[16..40].as_chunks::<4>().0.iter();
        for value in [
            &mut w.x, &mut w.y, &mut w.vx, &mut w.vy, &mut w.rx, &mut w.ry,
        ] {
            *value = i32::from_le_bytes(*fields.next()?);
        }
        if w.tick == u64::MAX
            || w.vx.unsigned_abs() > 168
            || !(-305..=520).contains(&w.vy)
            || w.rx.unsigned_abs() >= SCALE as u32
            || w.ry.unsigned_abs() >= SCALE as u32
            || bytes[40] > 1
        {
            return None;
        }
        w.facing = if bytes[40] == 1 { 1 } else { -1 };
        w.blocks = u16::from_le_bytes(bytes[41..43].try_into().ok()?);
        let tiles = &bytes[43..43 + COUNT];
        let levels = &bytes[43 + COUNT..SIZE - 4];
        for i in 0..COUNT {
            if tiles[i] > DIRT
                || (tiles[i] == STONE) != (w.tiles[i] == STONE)
                || levels[i] > 8
                || (tiles[i] != 0 && levels[i] > 0)
            {
                return None;
            }
        }
        if tiles.iter().filter(|&&t| t == DIRT).count() + usize::from(w.blocks) != initial_blocks
            || levels.iter().map(|&v| u16::from(v)).sum::<u16>() != initial_water
        {
            return None;
        }
        w.tiles.copy_from_slice(tiles);
        w.levels.copy_from_slice(levels);
        if !w.fits(w.x, w.y) {
            return None;
        }
        w.grounded = !w.fits(w.x, w.y + 1);
        Some(w)
    }
}
