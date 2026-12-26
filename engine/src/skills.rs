//! Что меняют в котике навыки за рыбки (scripts/core/skills.gd) и подарки рассвета
//! (scripts/core/perks.gd).

use crate::catalog::balance::FALL_SAFE_TILES;
use crate::hero::{Traits, MAX_HP};

/// Навыки по порядку Skills.LIST.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Skill {
    /// «Острые коготки»: копка быстрее.
    Dig,
    /// «Быстрые лапки».
    Run,
    /// «Крепкий котик»: здоровья больше.
    Health,
    /// «Бодрый котик»: устаёт медленнее.
    Vigor,
    /// «Котячья удача»: вторая руда.
    Luck,
    /// «Заряд Зелёнчика».
    Pulse,
    /// «Большой рюкзак»: ещё ряд ячеек.
    Bag,
    /// «Мастер червей».
    Worms,
}

/// Уровни навыков от 0 до 3, по два бита на навык (`Skills.pack`). Лежат в профиле, поэтому
/// у игрока одни на все миры.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Skills(pub i64);

impl Skills {
    pub fn level(self, skill: Skill) -> u8 {
        (self.0 >> (2 * skill as u32) & 3) as u8
    }

    /// Открытых ячеек рюкзака вместе с хотбаром.
    pub fn bag_slots(self) -> usize {
        18 + 6 * usize::from(self.level(Skill::Bag))
    }
}

/// Подарки рассвета по порядку Perks.LIST.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Perk {
    /// «Пружинные лапки»: прыжок выше.
    Spring,
    /// «Мягкие подушечки»: падать можно с десяти клеток.
    Pads,
    /// «Магнитный хвост».
    Magnet,
    /// «Рыбий хвост»: воздуха больше, плывёт быстрее.
    Fishtail,
    /// «Сытый животик»: еда лечит сильнее.
    Belly,
    /// «Ночные глаза»: под землёй видно дальше.
    Eyes,
    /// «Девять жизней».
    Lives,
    /// «Огнеупорные усы»: лава жжёт слабее.
    Fireproof,
}

/// Подарки, которые котик сейчас носит, по биту на подарок. Лежат в мире.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Perks(pub i64);

impl Perks {
    pub fn has(self, perk: Perk) -> bool {
        self.0 >> perk as u32 & 1 == 1
    }
}

impl Traits {
    pub fn of(skills: Skills, perks: Perks) -> Self {
        let level = |skill| f64::from(skills.level(skill));
        let gift = |perk, times| if perks.has(perk) { times } else { 1. };
        Self {
            speed: 1. + 0.06 * level(Skill::Run),
            jump: gift(Perk::Spring, 1.16),
            swim: gift(Perk::Fishtail, 1.4),
            air: gift(Perk::Fishtail, 2.),
            lava: gift(Perk::Fireproof, 0.5),
            dig: 1. + 0.15 * level(Skill::Dig),
            luck: 0.1 * level(Skill::Luck),
            food: gift(Perk::Belly, 1.5),
            magnet: gift(Perk::Magnet, 2.),
            pulse: 1. - 0.15 * level(Skill::Pulse),
            weariness: 1. - 0.15 * level(Skill::Vigor),
            max_hp: MAX_HP + 15. * level(Skill::Health),
            sight: if perks.has(Perk::Eyes) { 4 } else { 0 },
            lives: perks.has(Perk::Lives),
            safe_fall: if perks.has(Perk::Pads) {
                FALL_SAFE_TILES.max(10.)
            } else {
                FALL_SAFE_TILES
            },
            ..Self::default()
        }
    }
}
