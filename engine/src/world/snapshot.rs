//! Снимок мира до последнего бита ([`State`]). Файл сохранения помнит не всё: тени в нём снова ждут у
//! вентиляции, вещи лежат, случай другой. А кто входит в сетевую игру посреди ночи, должен получить
//! ровно тот мир, в котором уже играют, — и дальше считать его сам (ADR-041).

use super::GameWorld;
use crate::state::State;
use alloc::vec::Vec;

impl GameWorld {
    /// Мир байтами. Прочтёт их только та же сборка игры. Снимают его в общий ход: иначе у каждого игрока
    /// он был бы свой.
    pub fn snapshot(&self) -> Vec<u8> {
        debug_assert!(self.turn.is_none(), "сначала share_turn");
        let mut out = Vec::new();
        self.write(&mut out);
        out
    }

    /// Мир из снимка. `None` — байты испорчены или сборка другая.
    pub fn from_snapshot(mut bytes: &[u8]) -> Option<Self> {
        let world = Self::read(&mut bytes)?;
        bytes.is_empty().then_some(world)
    }

    /// Число, по которому сверяют миры: разошлись хоть на бит — другое и оно. FNV-1a от снимка.
    pub fn digest(&self) -> u64 {
        self.snapshot()
            .iter()
            .fold(0xCBF2_9CE4_8422_2325, |sum, &byte| {
                (sum ^ u64::from(byte)).wrapping_mul(0x0000_0100_0000_01B3)
            })
    }
}
