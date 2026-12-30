//! Вышивка из scripts/core/atelier.gd. Запас ниток один на все наряды и шапку.
pub mod gifts;
pub mod guides;
pub mod shop;
pub mod show;

use crate::{
    cat::patch::Stitch,
    dna::{self, HatPatch, Patch, PALETTE},
    godot::{ConfigFile, Variant},
};
use alloc::string::String;

const OUTFITS: usize = 3;
const GIFT: i64 = 8;
const SPOOL: i64 = 8;
const SECTION: &str = "atelier";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Canvas {
    Chest,
    Hat,
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Atelier {
    wardrobe: [Patch; OUTFITS],
    opened: usize,
    worn: usize,
    hat: HatPatch,
    spools: i64,
}

/// В одиночной игре даже у старых построек с другим номером игрока
/// фартуки местные. Ничейные места и дворы соседей по ярмарке без формы.
pub fn crew_for<'a>(
    owner: Option<i64>,
    online: bool,
    patterns: bool,
    me: i64,
    local: Option<Stitch<'a>>,
    peer: impl FnOnce(i64) -> Option<Stitch<'a>>,
) -> Option<Stitch<'a>> {
    let owner = owner.filter(|&id| id >= 0)?;
    let cloth = if !online {
        if crate::world::is_fair_neighbor(owner) {
            return None;
        }
        local
    } else if !patterns {
        None
    } else if owner == me {
        local
    } else {
        peer(owner)
    }?;
    (used(cloth.cells) != 0).then_some(Stitch { light: 0, ..cloth })
}

fn used(cells: &[u8]) -> i64 {
    cells.iter().filter(|&&c| c != 0).count() as i64
}

fn drawing(value: Option<&Variant>) -> Option<&str> {
    match value {
        Some(Variant::String(s)) => Some(s),
        _ => None,
    }
}

fn encode(cells: &[u8]) -> Variant {
    let text = if used(cells) == 0 {
        String::new()
    } else {
        cells
            .iter()
            .map(|&c| b"0123456789abcdef"[c as usize] as char)
            .collect()
    };
    Variant::String(text)
}

impl Atelier {
    pub fn read(config: &ConfigFile) -> Self {
        let field = |key| config.get(SECTION, key);
        let number = |key| match field(key) {
            Some(Variant::Int(n)) => *n,
            _ => 0,
        };
        let opened = number("outfits").clamp(1, OUTFITS as i64) as usize;
        let worn = number("outfit").clamp(0, opened as i64 - 1) as usize;
        let saved = field("wardrobe")
            .and_then(Variant::as_array)
            .unwrap_or_default();
        let mut wardrobe = [[0; 56]; OUTFITS];
        for (i, patch) in wardrobe[..opened].iter_mut().enumerate() {
            // Прежняя версия игры меняет только chest, даже если его стёрли.
            let value = if i == worn {
                field("chest")
            } else {
                saved.get(i)
            };
            if let Some(cells) = drawing(value).and_then(dna::patch) {
                *patch = cells;
            }
        }
        Self {
            wardrobe,
            opened,
            worn,
            hat: drawing(field("hat"))
                .and_then(dna::hat_patch)
                .unwrap_or_default(),
            spools: number("spools").max(0),
        }
    }

    /// Обновляем носимый наряд и его ячейку вместе. Пустая строка закрывает старый рисунок.
    pub fn write(&self, config: &mut ConfigFile) {
        let slots = self.wardrobe[..self.opened]
            .iter()
            .map(|cells| encode(cells))
            .collect();
        config.set(SECTION, "chest", encode(self.chest()));
        config.set(SECTION, "hat", encode(&self.hat));
        config.set(SECTION, "wardrobe", Variant::Array(slots));
        config.set(SECTION, "outfits", Variant::Int(self.opened as i64));
        config.set(SECTION, "outfit", Variant::Int(self.worn as i64));
        config.set(SECTION, "spools", Variant::Int(self.spools));
    }

    /// В отдельном файле ателье сохраняем в том числе массив рисунков.
    pub fn text(&self) -> String {
        let mut config = ConfigFile::default();
        self.write(&mut config);
        config.album_text()
    }

    /// Между запусками в прежней игре могли открыть наряд или купить катушки.
    pub fn keep_unlocks(&mut self, from: &Self) {
        self.spools = self.spools.max(from.spools);
        if self.opened < from.opened {
            let new = self.opened..from.opened;
            self.wardrobe[new.clone()].copy_from_slice(&from.wardrobe[new]);
            self.opened = from.opened;
        }
    }

    /// Номера нарядов хозяйства с единицы. Ноль оставляет фартуки простыми.
    pub fn crew(&self, config: &ConfigFile) -> usize {
        match config.get(SECTION, "crew") {
            Some(Variant::Int(k)) if (1..=self.opened as i64).contains(k) => *k as usize,
            _ => 0,
        }
    }

    pub fn set_crew(&self, config: &mut ConfigFile, number: i64) {
        config.set(
            SECTION,
            "crew",
            Variant::Int(number.clamp(0, self.opened as i64)),
        );
    }

    pub fn next_crew(&self, current: usize) -> usize {
        if current < self.opened {
            current + 1
        } else {
            0
        }
    }

    pub fn crew_cells(&self, number: usize) -> Option<&Patch> {
        self.wardrobe[..self.opened]
            .get(number.checked_sub(1)?)
            .filter(|cells| used(cells.as_slice()) != 0)
    }

    pub fn chest(&self) -> &Patch {
        &self.wardrobe[self.worn]
    }

    pub fn hat(&self) -> &HatPatch {
        &self.hat
    }

    pub fn cells(&self, canvas: Canvas) -> &[u8] {
        match canvas {
            Canvas::Chest => self.chest(),
            Canvas::Hat => self.hat(),
        }
    }

    fn cells_mut(&mut self, canvas: Canvas) -> &mut [u8] {
        match canvas {
            Canvas::Chest => &mut self.wardrobe[self.worn],
            Canvas::Hat => &mut self.hat,
        }
    }

    pub fn outfits(&self) -> usize {
        self.opened
    }

    pub fn outfit(&self) -> usize {
        self.worn
    }

    /// Возвращает, сменился ли наряд. Шапка остаётся на месте.
    pub fn wear(&mut self, index: usize) -> bool {
        if index >= self.opened || self.worn == index {
            return false;
        }
        self.worn = index;
        true
    }

    pub fn spools(&self) -> i64 {
        self.spools
    }

    pub fn threads(&self) -> i64 {
        GIFT.saturating_add(SPOOL.saturating_mul(self.spools))
    }

    fn spent(&self) -> i64 {
        used(&self.hat)
            + self.wardrobe[..self.opened]
                .iter()
                .map(|cells| used(cells))
                .sum::<i64>()
    }

    /// Нитки других рисунков нельзя потратить на этот холст.
    pub fn here(&self, canvas: Canvas) -> i64 {
        (self.threads() - (self.spent() - used(self.cells(canvas)))).max(0)
    }

    pub fn free(&self) -> i64 {
        (self.threads() - self.spent()).max(0)
    }

    /// Вышить клетку, перекрасить или распороть (цвет 0). Возвращает, изменилась ли она.
    pub fn paint(&mut self, canvas: Canvas, index: usize, color: u8) -> Result<bool, &'static str> {
        let cells = self.cells(canvas);
        if index >= cells.len() || usize::from(color) >= PALETTE.len() {
            return Err("Мимо холста");
        }
        if cells[index] == color {
            return Ok(false);
        }
        if cells[index] == 0 && self.free() == 0 {
            return Err("Нитки кончились: нужна катушка");
        }
        self.cells_mut(canvas)[index] = color;
        Ok(true)
    }

    pub fn clear(&mut self, canvas: Canvas) {
        self.cells_mut(canvas).fill(0);
    }
}
