//! Снимок мира до последнего бита ([`State`]). Файл сохранения помнит не всё: тени в нём снова ждут у
//! вентиляции, вещи лежат, случай другой. А кто входит в сетевую игру посреди ночи, должен получить
//! ровно тот мир, в котором уже играют, — и дальше считать его сам (ADR-041).

use super::GameWorld;
use crate::state::State;
use alloc::vec::Vec;
use core::mem::swap;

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

    /// Заменить мир снимком, пока в нём играют. Что помнит экран — карточка «Сейчас», зовы, — остаётся:
    /// для игрока это тот же мир. `false` — снимок не прочёлся, и мир прежний.
    pub fn renew(&mut self, bytes: &[u8]) -> bool {
        let Some(mut world) = Self::from_snapshot(bytes) else {
            return false;
        };
        self.share_turn();
        swap(&mut world.focus, &mut self.focus);
        swap(&mut world.calls, &mut self.calls);
        for mate in &mut world.mates {
            let mut olds = self.mates.iter_mut();
            if let Some(old) = olds.find(|old| old.uid == mate.uid) {
                swap(&mut mate.focus, &mut old.focus);
                swap(&mut mate.calls, &mut old.calls);
            }
        }
        *self = world;
        true
    }

    /// Число, по которому сверяют миры: разошлись хоть на бит — другое и оно. Это FNV-1a от снимка,
    /// только по восемь байт за раз: число берут прямо во время игры.
    pub fn digest(&self) -> u64 {
        let snapshot = self.snapshot();
        let start = 0xCBF2_9CE4_8422_2325 ^ snapshot.len() as u64;
        snapshot.chunks(8).fold(start, |sum, bytes| {
            let mut word = [0; 8];
            word[..bytes.len()].copy_from_slice(bytes);
            let mixed = (sum ^ u64::from_le_bytes(word)).wrapping_mul(0x0000_0100_0000_01B3);
            mixed ^ mixed >> 32
        })
    }
}
