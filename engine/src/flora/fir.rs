//! Ель, по которой лазает котик-белка: ярусы, на которых она стоит, и докуда долезет по стволу
//! (`PixelFlora.fir_tiers` и `fir_climb_top`, ADR-029 § 21). Размеры те же, что у картинок.

use super::tree::{Tiers, Tree, SPRUCE_TIERS};
use crate::{math::Vec2, terrain::Biome, worldgen::PlantKind};

/// Взрослая ель или снежная ёлочка.
pub struct Fir {
    /// Номер растения.
    pub number: usize,
    /// Точка на земле под стволом.
    pub root: Vec2,
    tiers: Tiers,
}

impl Fir {
    pub(crate) fn new(number: usize, root: Vec2, biome: Biome) -> Self {
        let tiers = match Tree::variant(PlantKind::Spruce, number, biome) {
            Tree::Spruce => SPRUCE_TIERS,
            fir => fir.fir_shape(),
        };
        Self {
            number,
            root,
            tiers,
        }
    }

    /// Лапы ярусов снизу вверх: на какой высоте стоят ступни и полуширина яруса.
    pub(crate) fn boughs(&self) -> impl Iterator<Item = (f64, f64)> + '_ {
        let Tiers {
            trunk,
            step,
            half,
            taper,
            ..
        } = self.tiers;
        (0..self.tiers.count).map(move |k| {
            let up = -f64::from(trunk + k * step) - 1.;
            (self.root.y() + up, half - f64::from(k) * taper)
        })
    }

    /// Выше ступням не подняться: здесь середина верхнего яруса, у шпиля.
    pub(crate) fn top(&self) -> f64 {
        let Tiers {
            trunk,
            count,
            step,
            height,
            ..
        } = self.tiers;
        let up = -f64::from(trunk + (count - 1) * step) - f64::from(height) * 0.5;
        self.root.y() + up
    }
}
