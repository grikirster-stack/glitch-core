//! Что меняют в котике навыки за рыбки (scripts/core/skills.gd) и подарки рассвета
//! (scripts/core/perks.gd).

use crate::catalog::{balance::FALL_SAFE_TILES, Item};
use crate::hero::{Traits, MAX_HP};
use crate::state::State;
use alloc::{format, string::String};

/// Навыки по порядку Skills.LIST.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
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

/// Навык словами: как зовётся, кто учит (номер жителя), сколько прибавляет уровень, что даёт
/// (число на месте скобок) и сколько рыбок стоят уровни.
struct Lesson(&'static str, usize, u32, &'static str, [u32; 3]);

impl Skill {
    pub const ALL: [Self; 8] = [
        Self::Dig,
        Self::Run,
        Self::Health,
        Self::Vigor,
        Self::Luck,
        Self::Pulse,
        Self::Bag,
        Self::Worms,
    ];
    /// Выше уровня нет.
    pub const TOP: u8 = 3;

    fn lesson(self) -> Lesson {
        const USUAL: [u32; 3] = [20, 40, 70];
        match self {
            Self::Dig => Lesson("Острые коготки", 1, 15, "копка быстрее на {} %", USUAL),
            Self::Run => Lesson(
                "Быстрые лапки",
                2,
                6,
                "ходит и бегает быстрее на {} %",
                USUAL,
            ),
            Self::Health => Lesson("Крепкий котик", 0, 15, "здоровье +{}", [25, 50, 80]),
            Self::Vigor => {
                let words = "усталость копится медленнее на {} %";
                Lesson("Бодрый котик", 3, 15, words, [15, 30, 50])
            }
            Self::Luck => Lesson(
                "Котячья удача",
                4,
                10,
                "шанс второй руды {} %",
                [25, 50, 90],
            ),
            Self::Pulse => {
                let words = "импульс заряжается быстрее на {} %";
                Lesson("Заряд Зелёнчика", 5, 15, words, USUAL)
            }
            Self::Bag => Lesson("Большой рюкзак", 2, 6, "рюкзак +{} ячеек", [20, 40, 60]),
            Self::Worms => Lesson("Мастер червей", 2, 0, "ручных червей: {}", [150, 400, 900]),
        }
    }

    pub fn name(self) -> &'static str {
        self.lesson().0
    }

    /// Номер жителя, который этому учит.
    pub fn teacher(self) -> usize {
        self.lesson().1
    }

    /// Что даёт навык, со скобками на месте числа: «копка быстрее на {} %». По ней перевод находит
    /// строку словаря.
    pub fn words(self) -> &'static str {
        self.lesson().3
    }

    /// Число в словах о навыке: проценты, здоровье, ячейки или черви.
    fn value(self, level: u8) -> u32 {
        match self {
            Self::Worms => [2, 3, 5][usize::from(level.clamp(1, Self::TOP)) - 1],
            _ => self.lesson().2 * u32::from(level),
        }
    }

    /// Что даёт уровень: «копка быстрее на 30 %».
    pub fn effect(self, level: u8) -> String {
        self.lesson()
            .3
            .replace("{}", &format!("{}", self.value(level)))
    }

    /// Что даст следующий уровень, а нынешний — через стрелку: «копка быстрее на 30 → 45 %».
    pub fn step(self, level: u8) -> String {
        if level == 0 {
            return self.effect(1);
        }
        let (now, next) = (self.value(level), self.value(level + 1));
        self.lesson().3.replace("{}", &format!("{now} → {next}"))
    }

    /// Сколько рейсов должны сделать свои черви, чтобы выучить уровень после `level`.
    pub fn trips(self, level: u8) -> u32 {
        const TRIPS: [u32; 3] = [40, 150, 400];
        match self {
            Self::Worms => TRIPS.get(usize::from(level)).copied().unwrap_or(0),
            _ => 0,
        }
    }
}

/// Уровни навыков от 0 до 3, по два бита на навык (`Skills.pack`). Лежат в профиле, поэтому
/// у игрока одни на все миры.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Skills(pub i64);

impl Skills {
    pub fn level(self, skill: Skill) -> u8 {
        (self.0 >> (2 * skill as u32) & 3) as u8
    }

    /// Уровень навыка стал таким.
    pub fn set(&mut self, skill: Skill, level: u8) {
        let place = 2 * skill as u32;
        self.0 = self.0 & !(3 << place) | i64::from(level.min(Skill::TOP)) << place;
    }

    /// Сколько рыбок стоит следующий уровень. `None` — выучен до конца.
    pub fn price(self, skill: Skill) -> Option<u32> {
        let prices = skill.lesson().4;
        prices.get(usize::from(self.level(skill))).copied()
    }

    /// Лучшее из двух: навыки, купленные в разных версиях игры, не пропадают.
    pub fn best(self, other: Self) -> Self {
        // Меняем только знакомые разряды. Остальные сохраняем из исходного
        // профиля, даже когда в этой версии пока нет таких навыков.
        let mut best = self;
        for skill in Skill::ALL {
            best.set(skill, self.level(skill).max(other.level(skill)));
        }
        best
    }

    /// Открытых ячеек рюкзака вместе с хотбаром.
    pub fn bag_slots(self) -> usize {
        18 + 6 * usize::from(self.level(Skill::Bag))
    }
}

/// Подарки рассвета по порядку Perks.LIST.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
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

impl Perk {
    pub const ALL: [Self; 8] = [
        Self::Spring,
        Self::Pads,
        Self::Magnet,
        Self::Fishtail,
        Self::Belly,
        Self::Eyes,
        Self::Lives,
        Self::Fireproof,
    ];

    pub fn name(self) -> &'static str {
        self.card().0
    }

    /// Что даёт.
    pub fn effect(self) -> &'static str {
        self.card().1
    }

    /// Вещь, чьей картинкой нарисован подарок.
    pub fn icon(self) -> Item {
        self.card().2
    }

    fn card(self) -> (&'static str, &'static str, Item) {
        match self {
            Self::Spring => ("Пружинные лапки", "прыгает на клетку выше", Item::RUBBER),
            Self::Pads => {
                let effect = "падает с 10 клеток и не ушибается";
                ("Мягкие подушечки", effect, Item::CAT_BED)
            }
            Self::Magnet => {
                let effect = "вещи летят в лапы издалека";
                ("Магнитный хвост", effect, Item::IRON_INGOT)
            }
            Self::Fishtail => {
                let effect = "под водой дышит вдвое дольше и плывёт быстрее";
                ("Рыбий хвост", effect, Item::BUCKET_FISH)
            }
            Self::Belly => {
                let effect = "еда лечит в полтора раза сильнее";
                ("Сытый животик", effect, Item::PIE)
            }
            Self::Eyes => ("Ночные глаза", "в пещере видит дальше", Item::LAMP),
            Self::Lives => {
                let effect = "раз в день встаёт на лапы после удара, который свалил бы";
                ("Девять жизней", effect, Item::RAINBOW_CORE)
            }
            Self::Fireproof => ("Огнеупорные усы", "лава жжёт вдвое слабее", Item::OVEN),
        }
    }
}

/// Подарки, которые котик сейчас носит, по биту на подарок. Лежат в мире.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Perks(pub i64);

impl Perks {
    pub fn has(self, perk: Perk) -> bool {
        self.0 >> perk as u32 & 1 == 1
    }

    pub fn set(&mut self, perk: Perk, worn: bool) {
        let bit = 1 << perk as u32;
        self.0 = if worn { self.0 | bit } else { self.0 & !bit };
    }

    /// Подарки на котике, по порядку.
    pub fn worn(self) -> impl Iterator<Item = Perk> {
        Perk::ALL.into_iter().filter(move |&perk| self.has(perk))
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
