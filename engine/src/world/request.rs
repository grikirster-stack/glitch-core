//! Ящик червя (RequestBox): очередь рейсов, запасы и показания для датчика.
//! Сам груз лежит в обычных ячейках сундука, текущий образец — в положении постройки.

use super::{building::Chest, index, worm::gear_item, GameWorld, Worm};
use crate::{
    catalog::{Catalog, Item, Machine},
    godot::Variant,
    inventory::Stack,
    state::State,
    worldgen::Cell,
};
use alloc::{format, string::String, vec, vec::Vec};

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum RequestOp {
    Ask(usize),
    Keep { cargo: usize, up: bool },
}

/// Слой, затем груз за рейс на каждом из трёх уровней (WormPets.CARGO).
const LAYER: [u8; 8] = [0, 0, 0, 0, 0, 1, 2, 2];
const LOAD: [[u8; 3]; 8] = [
    [4, 5, 6],
    [3, 4, 5],
    [6, 8, 9],
    [10, 13, 15],
    [8, 11, 12],
    [3, 4, 5],
    [2, 2, 3],
    [2, 2, 3],
];

/// Текущее содержимое и настройки ящика.
#[derive(Clone, Copy, Debug)]
pub struct RequestBox<'a> {
    pub cell: Cell,
    pub dir: usize,
    pub asks: u8,
    pub keeps: [u8; 8],
    /// None — сюда не носит ни один червь. Нулевой слой — червь без снаряжения.
    pub gear: Option<u8>,
    slots: &'a [Stack],
    catalog: &'a Catalog,
    worm: Option<&'a Worm>,
}

/// Из какого слоя червь носит эту вещь и сколько за рейс на каждом уровне. `None` — не носит.
pub(super) fn cargo(item: Item) -> Option<(u8, [u8; 3])> {
    let i = RequestBox::CARGO.iter().position(|&id| id == item)?;
    Some((LAYER[i], LOAD[i]))
}

fn step_of(value: i64) -> usize {
    RequestBox::KEEP_STEPS
        .iter()
        .rposition(|&s| i64::from(s) <= value)
        .unwrap_or(0)
}

fn save_keeps(record: &mut Variant, keeps: [u8; 8]) {
    record.set_or_drop(
        "keeps",
        (keeps != [0; 8]).then(|| Variant::from_iter(keeps)),
    );
}

/// Миграция только при загрузке. Старое общее число ограничивали, но не округляли.
/// На лестницу попадают лишь значения уже из массива, в том числе при следующей загрузке.
pub(super) fn restore_request(record: &mut Variant) {
    let dir = record.int("dir", 0).rem_euclid(8);
    let asks = record.int("asks", 0) as u8 | (1 << dir);
    let mut keeps = [record.int("keep", 0).clamp(0, 240) as u8; 8];
    for (limit, value) in keeps.iter_mut().zip(record.list("keeps")) {
        *limit = RequestBox::KEEP_STEPS[step_of(value.as_int().unwrap_or(0))];
    }
    record.set("asks", asks);
    record.set_or_drop("keep", None::<i64>);
    save_keeps(record, keeps);
}

impl RequestBox<'_> {
    pub const CARGO: [Item; 8] = [
        Item::COAL,
        Item::COPPER_ORE,
        Item::STONE,
        Item::CLAY,
        Item::SAND,
        Item::IRON_ORE,
        Item::CRYSTAL,
        Item::SULFUR,
    ];
    pub const KEEP_STEPS: [u8; 10] = [0, 10, 20, 30, 40, 60, 80, 120, 160, 240];

    pub fn wanted(&self) -> Item {
        Self::CARGO[self.dir]
    }

    pub fn asked(&self, i: usize) -> bool {
        i < Self::CARGO.len() && self.asks & (1 << i) != 0
    }

    pub fn ask_count(&self) -> usize {
        self.asks.count_ones() as usize
    }

    pub fn ask_ids(&self) -> Vec<Item> {
        (0..8)
            .map(|k| (self.dir + k) % 8)
            .filter(|&i| self.asked(i))
            .map(|i| Self::CARGO[i])
            .collect()
    }

    pub fn asks_text(&self, catalog: &Catalog) -> String {
        names(catalog, self.ask_ids())
    }

    fn next(&self) -> usize {
        (1..=8)
            .map(|k| (self.dir + k) % 8)
            .find(|&i| self.asked(i))
            .unwrap_or(self.dir)
    }

    pub fn keep_of(&self, i: usize) -> u8 {
        self.keeps[i % 8]
    }

    pub fn keep_text(&self, i: usize) -> String {
        match self.keep_of(i) {
            0 => "без предела".into(),
            n => format!("до {n}"),
        }
    }

    pub fn gear_missing_for(&self, i: usize) -> u8 {
        let need = LAYER[i % 8];
        if self.gear.unwrap_or(0) < need {
            need
        } else {
            0
        }
    }

    /// В окне ящика показываем, чего не хватает для рейса, или какой будет добыча.
    pub fn cargo_hint(&self, i: usize) -> String {
        let need = self.gear_missing_for(i);
        if need != 0 {
            let name = self.catalog.item_name(gear_item(need)).to_lowercase();
            format!("Нужен {name}: надень на червя (E у норы)")
        } else if let Some(worm) = self.worm {
            let load = worm.load_of(Self::CARGO[i % 8], false);
            format!("{} принесёт за рейс {load}", worm.nick())
        } else {
            "Червь из норы рядом будет носить это сюда".into()
        }
    }

    /// Хоть один выбранный груз по зубам — червь не простаивает.
    pub fn missing_gear(&self) -> u8 {
        (0..8)
            .filter(|&i| self.asked(i))
            .map(|i| self.gear_missing_for(i))
            .min()
            .unwrap_or(0)
    }

    pub fn count_of(&self, item: Item) -> u32 {
        self.slots
            .iter()
            .filter(|s| !s.is_empty() && s.item == item)
            .map(|s| s.count)
            .fold(0, u32::saturating_add)
    }

    pub fn is_bare(&self) -> bool {
        self.slots.iter().all(Stack::is_empty)
    }

    pub fn is_empty(&self) -> bool {
        self.is_bare()
    }

    /// BeamSensor.full_box: если хотя бы один заказ без предела, важны пустые
    /// ячейки, даже когда в последней стопке есть место.
    pub fn sense_full(&self) -> bool {
        if self.asks != 0 && (0..8).all(|i| !self.asked(i) || self.keeps[i] > 0) {
            !self.sense_low()
        } else {
            self.slots.iter().all(|s| !s.is_empty())
        }
    }

    /// Датчик «ПУСТО» следит только за выбранными грузами с пределом.
    /// Если таких нет, он работает как у обычного сундука.
    pub fn sense_low(&self) -> bool {
        let mut limited = false;
        for (i, &limit) in self.keeps.iter().enumerate() {
            if self.asked(i) && limit > 0 {
                limited = true;
                if self.count_of(Self::CARGO[i]) < u32::from(limit) {
                    return true;
                }
            }
        }
        !limited && self.is_bare()
    }

    pub fn has_room(&self, item: Item, n: u32) -> bool {
        let top = u32::from(self.catalog.item(item).stack);
        let mut room = 0;
        for s in self.slots {
            if s.is_empty() {
                room += top;
            } else if s.item == item {
                room += top.saturating_sub(s.count);
            }
            if room >= n {
                return true;
            }
        }
        false
    }

    /// Полный рейс или никакого. Только в первый раз можно принести меньше полного груза.
    pub fn load_under_keep(&self, item: Item, load: u32, coming: u32) -> u32 {
        let Some(i) = Self::CARGO.iter().position(|&c| c == item) else {
            return load;
        };
        let limit = u32::from(self.keeps[i]);
        let lying = self.count_of(item).saturating_add(coming);
        if limit == 0 || limit.saturating_sub(lying) >= load {
            load
        } else if lying == 0 {
            limit.min(load)
        } else {
            0
        }
    }

    fn label(&self, catalog: &Catalog) -> String {
        let name = catalog.item_name(self.wanted()).to_lowercase();
        let more = self.ask_count().saturating_sub(1);
        if more == 0 {
            name
        } else {
            format!("{name} и ещё {more}")
        }
    }

    pub fn chest_hint(&self, catalog: &Catalog) -> String {
        let need = self.missing_gear();
        if need > 0 {
            let tool = catalog.item_name(gear_item(need)).to_lowercase();
            format!("Нужен {tool} · [E] — другой груз")
        } else {
            format!("[E] — выбрать груз · {}", self.label(catalog))
        }
    }

    pub fn touch_hint(&self, catalog: &Catalog) -> String {
        format!(
            "[E] — ящик червя: выбери груз в окне. Сейчас: {}",
            self.label(catalog)
        )
    }

    fn toggle(&mut self, i: usize) -> String {
        let bit = 1 << i;
        if self.asked(i) {
            if self.ask_count() <= 1 {
                return "Что-то червь носить должен: сначала выбери другой груз, потом сними этот."
                    .into();
            }
            self.asks &= !bit;
            if self.dir == i {
                self.dir = self.next();
            }
        } else {
            let need = self.gear_missing_for(i);
            if need > 0 {
                let name = self.catalog.item_name(Self::CARGO[i]).to_lowercase();
                let tool = self.catalog.item_name(gear_item(need)).to_lowercase();
                let mut note = format!("Груз «{name}» — для червя, у которого есть {tool}.");
                if let Some(worm) = self.worm {
                    note.push(' ');
                    note.push_str(&worm.gear_advice(self.catalog, need));
                }
                return note;
            }
            self.asks |= bit;
        }
        let order = if self.ask_count() > 1 {
            " По очереди, рейс за рейсом."
        } else {
            ""
        };
        format!("Червь носит: {}.{order}", self.asks_text(self.catalog))
    }

    fn step(&mut self, i: usize, up: bool) -> String {
        let now = self.keeps[i];
        let at = step_of(now.into());
        if up && at + 1 == Self::KEEP_STEPS.len() {
            return format!("Больше {now} — только без предела: нажми «−» до конца.");
        }
        let limit = Self::KEEP_STEPS[if up { at + 1 } else { at.saturating_sub(1) }];
        self.keeps[i] = limit;
        let name = self.catalog.item_name(Self::CARGO[i]).to_lowercase();
        if limit == 0 {
            format!("Червь носит: {name} — без предела, пока ящик не полон.")
        } else {
            format!("Червь носит: {name} — пока в ящике меньше {limit}. Набрал — отдыхает.")
        }
    }

    fn turned(&self) -> Vec<String> {
        let name = self.catalog.item_name(self.wanted()).to_lowercase();
        let need = self.missing_gear();
        if need > 0 {
            if let Some(worm) = self.worm {
                return worm.gear_help(self.catalog, need).into();
            }
            let tool = self.catalog.item_name(gear_item(need)).to_lowercase();
            return vec![format!(
                "Груз «{name}» — для червя, у которого есть {tool}. Пока выбери другой груз."
            )];
        }
        let note = if let Some(worm) = self.worm {
            let load = worm.load_of(self.wanted(), false);
            format!(
                "Ящик червя: {name}. {} принесёт за рейс {load}.",
                worm.nick()
            )
        } else {
            format!("Ящик червя: {name}. Червь из норы рядом будет носить этот груз сюда.")
        };
        vec![note]
    }
}

fn names(catalog: &Catalog, items: impl IntoIterator<Item = Item>) -> String {
    items
        .into_iter()
        .map(|item| catalog.item_name(item).to_lowercase())
        .collect::<Vec<_>>()
        .join(", ")
}

impl GameWorld {
    /// Нора с червём, который носит в этот ящик. Из нескольких — та, что построена раньше.
    fn home_of_box(&self, target: usize) -> Option<usize> {
        let mut homes = self.burrows().filter(|(_, home)| home.worm.is_some());
        homes.find_map(|(i, _)| (self.worm_box(i) == Some(target)).then_some(i))
    }

    fn request_worm(&self, cell: Cell) -> Option<&Worm> {
        let home = self.home_of_box(self.building_at(cell)?)?;
        self.burrow(home)?.worm.as_ref()
    }

    /// Ящик повернули, и хозяин уже прочёл, какого снаряжения не хватает червю: сам червь о том же не
    /// заговорит (`WormBurrow.gear_told`).
    pub(super) fn note_request_gear(&mut self, i: usize) {
        let request = self.request_box(self.buildings[i].cell);
        let need = request.map_or(0, |request| request.missing_gear());
        if let Some(home) = self.home_of_box(i).filter(|_| need > 0) {
            self.note_gear(home, need);
        }
    }

    /// Для датчика и рейса не нужно искать нору.
    pub fn request_at(&self, i: usize) -> Option<RequestBox<'_>> {
        let b = self.buildings.get(i)?;
        if b.kind != Machine::RequestBox {
            return None;
        }
        let mut keeps = [0; 8];
        for (limit, value) in keeps.iter_mut().zip(b.record.list("keeps")) {
            *limit = value.as_int().unwrap_or(0) as u8;
        }
        let dir = usize::from(self.beams.placed()[i].dir & 7);
        Some(RequestBox {
            cell: b.cell,
            dir,
            asks: b.record.int("asks", 1 << dir) as u8,
            keeps,
            slots: &b.chest.as_ref()?.slots,
            catalog: &self.catalog,
            gear: None,
            worm: None,
        })
    }

    pub(super) fn request_low(&self, i: usize) -> Option<bool> {
        Some(self.request_at(i)?.sense_low())
    }

    pub(super) fn request_full(&self, i: usize) -> Option<bool> {
        Some(self.request_at(i)?.sense_full())
    }

    pub fn request_box(&self, cell: Cell) -> Option<RequestBox<'_>> {
        let mut request = self.request_at(self.building_at(cell)?)?;
        request.worm = self.request_worm(cell);
        request.gear = request.worm.map(|w| w.gear);
        Some(request)
    }

    pub fn request_turned_note(&self, cell: Cell) -> Vec<String> {
        self.request_box(cell).map_or_else(Vec::new, |r| r.turned())
    }

    fn set_request_dir(&mut self, i: usize, dir: usize) {
        if self.beams.placed()[i].dir != dir as u8 {
            let cell = self.buildings[i].cell;
            if let Some(placed) = self.beams.at_mut(index(cell)) {
                placed.dir = dir as u8;
            }
        }
    }

    pub fn edit_request(&mut self, cell: Cell, op: RequestOp) -> Option<String> {
        let i = self.building_at(cell)?;
        let mut request = self.request_at(i)?;
        let old = (request.asks, request.keeps);
        let note = match op {
            RequestOp::Ask(k) if k < 8 => {
                if !request.asked(k) && LAYER[k] != 0 {
                    request.worm = self.request_worm(cell);
                    request.gear = request.worm.map(|w| w.gear);
                }
                request.toggle(k)
            }
            RequestOp::Keep { cargo, up } if cargo < 8 => request.step(cargo, up),
            _ => return Some(String::new()),
        };
        let (dir, asks, keeps) = (request.dir, request.asks, request.keeps);
        self.set_request_dir(i, dir);
        let record = &mut self.buildings[i].record;
        if asks != old.0 {
            record.set("asks", asks);
        }
        if keeps != old.1 {
            save_keeps(record, keeps);
        }
        Some(note)
    }

    /// Червь уже пошёл за этим грузом. Этикетка меняется, набор заказа остаётся.
    pub fn set_request_current(&mut self, cell: Cell, item: Item) -> bool {
        let Some(dir) = RequestBox::CARGO.iter().position(|&id| id == item) else {
            return false;
        };
        let Some(i) = self.building_at(cell) else {
            return false;
        };
        if self.buildings[i].kind != Machine::RequestBox {
            return false;
        }
        self.set_request_dir(i, dir);
        true
    }

    pub fn advance_request(&mut self, cell: Cell) -> bool {
        let Some(i) = self.building_at(cell) else {
            return false;
        };
        let Some(request) = self.request_at(i) else {
            return false;
        };
        let dir = request.next();
        self.set_request_dir(i, dir);
        true
    }

    /// Разгрузка рейса: как Chest.receive_item, берём первую подходящую ячейку,
    /// даже если она пустая, а за ней лежит начатая стопка. Возвращаем остаток.
    pub fn put_request(&mut self, cell: Cell, item: Item, mut count: u32) -> u32 {
        let Some(i) = self.building_at(cell) else {
            return count;
        };
        let b = &mut self.buildings[i];
        if b.kind != Machine::RequestBox {
            return count;
        }
        let Some(Chest { slots, .. }) = &mut b.chest else {
            return count;
        };
        let top = u32::from(self.catalog.item(item).stack);
        for slot in slots {
            if count == 0 {
                break;
            }
            if slot.is_empty() {
                *slot = Stack::new(item, count);
                return 0;
            }
            if slot.item == item {
                let take = count.min(top.saturating_sub(slot.count));
                slot.count += take;
                count -= take;
            }
        }
        count
    }
}
