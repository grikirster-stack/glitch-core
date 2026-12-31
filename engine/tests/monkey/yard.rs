//! Общее у обезьянок ядра и клиента: случай, рассказ о последних делах и двор, где есть что нажать.
#![allow(dead_code)] // Каждой обезьянке нужно не всё.
use mur_glitch_core::{
    body::center,
    catalog::{Catalog, Item, Machine, Place},
    echo::song::Shape,
    inventory::Stack,
    terrain::Biome,
    world::GameWorld,
    worldgen::Cell,
};
use std::{collections::VecDeque, env, sync::LazyLock};

/// Свои блоки миров. Там, где их никто не нарисовал, взять такие негде: ни сделать, ни выкопать, ни получить в
/// подарок. Сколько их дала обезьянка, больше стать не может.
pub const RELICS: [Item; 4] = [
    Item::CUSTOM_1,
    Item::CUSTOM_2,
    Item::CUSTOM_3,
    Item::CUSTOM_4,
];

/// Чем обезьянка одаривает: всем, что есть в игре, кроме прокатного и мешка, — их в рюкзак кладёт только сама
/// игра. Вещей снятой фабрики в игре нет, и в мире из файла вместо них лежит сырьё (`world/refit/factory.rs`).
static GIFTS: LazyLock<Vec<Item>> = LazyLock::new(|| {
    let catalog = Catalog::new(Biome::Meadow);
    let own = Item::CUSTOM_0.0..=Item::CUSTOM_7.0;
    let is_ours = |item: Item| own.contains(&item.0) || !catalog.item(item).legacy;
    (1..Item::COUNT as u16)
        .map(Item)
        .filter(|&item| is_ours(item) && !item.is_rented() && item != Item::LOOT_BAG)
        .collect()
});
/// Столько последних дел покажет упавший прогон.
const TALE: usize = 24;

pub struct Dice(pub u64);

impl Dice {
    pub fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mixed = (self.0 ^ self.0 >> 30).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        let mixed = (mixed ^ mixed >> 27).wrapping_mul(0x94D0_49BB_1331_11EB);
        mixed ^ mixed >> 31
    }

    pub fn roll(&mut self, sides: u32) -> u32 {
        (self.next() % u64::from(sides)) as u32
    }

    /// Раз из стольких.
    pub fn once_in(&mut self, times: u32) -> bool {
        self.roll(times) == 0
    }

    pub fn between(&mut self, least: i32, most: i32) -> i32 {
        least + self.roll((most - least + 1) as u32) as i32
    }

    pub fn pick<T: Copy>(&mut self, list: &[T]) -> T {
        list[self.roll(list.len() as u32) as usize]
    }

    /// Номер до `most`, а изредка — какой попало.
    pub fn number(&mut self, most: usize) -> usize {
        match self.roll(40) {
            0 => u32::MAX as usize,
            1 => self.roll(1000) as usize,
            _ => self.roll(most as u32 + 1) as usize,
        }
    }

    /// Любая вещь из игры.
    pub fn item(&mut self) -> Item {
        self.pick(&GIFTS)
    }
}

/// Число из окружения.
pub fn setting(name: &str, default: u32) -> u32 {
    let known = env::var(name).ok();
    known.map_or(default, |known| known.parse().expect(name))
}

/// Повторяют ли один упавший прогон.
pub fn is_replay() -> bool {
    env::var("MONKEY_SEED").is_ok()
}

/// Сиды: `MONKEY_RUNS` штук, а ночью ещё и не с нуля, а с `MONKEY_FROM`. Края и устройства делят их между
/// собой, поэтому `MONKEY_SEED` достаётся одному из них.
pub fn seeds(kind: u32, kinds: u32) -> Vec<u32> {
    if is_replay() {
        let seed = setting("MONKEY_SEED", 0);
        return Vec::from_iter(Some(seed).filter(|seed| seed % kinds == kind));
    }
    let first = setting("MONKEY_FROM", 0);
    let runs = first..first + setting("MONKEY_RUNS", 1);
    runs.map(|run| run * kinds + kind).collect()
}

/// Что было в прогоне. Печатается, если он упал.
pub struct Tale {
    pub head: String,
    pub step: u32,
    lines: VecDeque<String>,
    told: usize,
}

impl Tale {
    pub fn new(head: String) -> Self {
        Self {
            head,
            step: 0,
            lines: VecDeque::new(),
            told: 0,
        }
    }

    pub fn note(&mut self, line: String) {
        if self.lines.len() == TALE {
            self.lines.pop_front();
        }
        self.lines.push_back(format!("{:>6}  {line}", self.step));
        self.told += 1;
    }

    /// Сколько дел записано с начала.
    pub fn count(&self) -> usize {
        self.told
    }

    /// Чьё последнее дело.
    pub fn sign(&mut self, who: &str) {
        if let Some(line) = self.lines.back_mut() {
            line.push_str(" — ");
            line.push_str(who);
        }
    }
}

impl Drop for Tale {
    fn drop(&mut self) {
        if std::thread::panicking() {
            println!("ОБЕЗЬЯНКА УПАЛА: {}, шаг {}", self.head, self.step);
            self.lines.iter().for_each(|line| println!("{line}"));
        }
    }
}

/// Поставить постройки всех видов в ряд от лагеря.
pub fn furnish(world: &mut GameWorld, dice: &mut Dice) {
    let (camp, surface) = (world.land.camp, world.land.surface);
    let steps = (0..120).map(|step| (3 + step / 2) * if step % 2 == 0 { 1 } else { -1 });
    let spots = steps.filter_map(|step| {
        let x = camp.x + step;
        let floor = surface.get(usize::try_from(x).ok()?)?;
        let y = i32::from(*floor) - 1;
        Some(Cell { x, y })
    });
    furnish_row(world, dice, spots);
}

/// Двор, где есть что нажать: на этих местах — постройки всех видов и сундуки с чем попало, а у лагеря —
/// работники, которым тут найдётся дело.
pub fn furnish_row(world: &mut GameWorld, dice: &mut Dice, spots: impl IntoIterator<Item = Cell>) {
    let places = (1..Item::COUNT as u16).map(|item| world.catalog.item(Item(item)).place);
    let mut kinds: Vec<_> = places
        .filter_map(|place| match place {
            Place::Machine(kind) => Some(kind),
            _ => None,
        })
        .collect();
    kinds.extend([Machine::Chest; 8]);
    kinds.extend([
        Machine::Screen,
        Machine::Clockwork,
        Machine::Cart,
        Machine::OrderBox,
    ]);
    for spot in spots {
        if kinds.is_empty() {
            break;
        }
        let kind = kinds.swap_remove(dice.roll(kinds.len() as u32) as usize);
        if world.build(kind, spot).is_err() {
            kinds.push(kind);
        }
    }
    for building in &mut world.buildings {
        let Some(chest) = &mut building.chest else {
            continue;
        };
        for slot in chest.slots.iter_mut().filter(|slot| slot.is_empty()) {
            let item = dice.item();
            if dice.once_in(2) && !RELICS.contains(&item) {
                let most = u32::from(world.catalog.item(item).stack);
                *slot = Stack::new(item, 1 + dice.roll(most));
            }
        }
    }
    let camp = world.land.camp;
    for _ in 0..5 {
        world.hire(center((camp.x, camp.y)));
    }
    // В каждом втором дворе роща за озером уже поёт: ей отвечают пианино, а у воды ждёт лапа.
    if dice.once_in(2) {
        let song = &mut world.echo.song;
        song.awake = true;
        (song.color, song.beats) = (1 + dice.roll(7) as u8, 2 + dice.roll(2) as u8);
        for shape in Shape::ALL {
            if dice.once_in(2) {
                song.remember(shape);
            }
        }
    }
}
