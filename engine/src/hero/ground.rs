//! За что ещё держатся лапы, кроме клеток мира: уступы домов, лианы, гондолы канатки и пол комнаты.

use crate::{flora::Fir, houses::Ledges, math::Vec2, room::Room};
use alloc::vec::Vec;

/// Мир вокруг героя, каким его не видно по клеткам. Пустой мир — `&()`.
pub trait Ground {
    /// В мастерской прыжок дважды подряд включает полёт.
    fn is_workshop(&self) -> bool {
        false
    }

    /// Постройка ходить не мешает, но выбраться из блоков в неё нельзя.
    fn is_built(&self, _x: i32, _y: i32) -> bool {
        false
    }

    /// На эту клетку не больно падать с любой высоты.
    fn is_soft(&self, _x: i32, _y: i32) -> bool {
        false
    }

    /// В клетке висит лиана.
    fn has_liana(&self, _x: i32, _y: i32) -> bool {
        false
    }

    /// Живые взрослые ели, стволы которых не дальше `reach` от этого столбца, по номерам растений.
    fn firs(&self, _x: f64, _reach: f64) -> Vec<Fir> {
        Vec::new()
    }

    /// Уступы домов, от первого поставленного дома к последнему.
    fn ledges(&self) -> &[Ledges] {
        &[]
    }

    /// Комната, в которую вошёл котик.
    fn room(&self) -> Option<&Room> {
        None
    }

    /// Где середина тела того, кто стоит в гондоле с этим номером. `None` — такой больше нет.
    fn seat(&self, _cabin: i64) -> Option<Vec2> {
        None
    }

    /// Номер гондолы, которая стоит над пустотой, если точка внутри неё.
    fn cabin_in_shaft(&self, _at: Vec2) -> Option<i64> {
        None
    }
}

impl Ground for () {}
