//! Постройки в лапах и под ударом: поставить, повернуть, забрать, починить, сломать.
//! Правила — `_do_place`, `_try_pickup` и `_repair` из scripts/entities/player.gd, `take_damage`,
//! `destroy` и `dismantle` из scripts/machines.

use super::{
    building, index, petal, rainbow, stack_of, Barren, Building, GameWorld, Haven, Memo, Omen,
    Pharos, Work,
};
use crate::{
    beams::GREEN,
    body::center,
    catalog::{
        balance::{BOMB_WIDE_RADIUS, DYNAMITE_RADIUS, LIGHT_BUD_PETALS, REPAIR_PER_SCRAP},
        Item, Machine as Kind, Place, Tile,
    },
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{Cell, PlantKind},
};
use alloc::{string::String, vec, vec::Vec};

/// С таким шансом от сломанной постройки остаётся её предмет (`DESTROY_DROP_CHANCE`).
const SPARED: f64 = 0.5;
/// Прочность постройки, которую остановил налёт, не выше этой.
const HALTED_HP: f64 = 20.0;
/// Положение датчика «ГОНКА»: оно только у тех, кто на ярмарке.
const RACE: u8 = 6;
/// Высыпанное ложится чуть выше середины клетки.
const OVER: Shift = (0.0, -4.0);

/// Сдвиг от середины постройки, пиксели.
type Shift = (f64, f64);

/// Почему постройка или растение не даются. Слова для игрока подбирает клиент.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Denial {
    Busy,
    /// В воде и в лаве постройка не стоит.
    Wet,
    /// Наверху или сбоку занято, а постройка выше клетки.
    Cramped,
    /// Сколько домиков проката разрешено на карте.
    RentalLimit(i32),
    /// Росток света сажают на траву или землю.
    Soil,
    /// Постройка базы или главы.
    Permanent,
    /// Её держит сосед по миру. Крутить можно, забрать нельзя.
    Kept,
    /// В сундуке вещи.
    NotEmpty,
    /// Доска порта общая.
    Shared,
    /// Рабочее место с работником или копилка другого котика.
    Foreign,
    /// Постройка котика с этим номером: на сервере её снимает только он.
    Barred(i64),
    /// Ящик котика с этим номером: на сервере его настраивает только он.
    Settings(i64),
    /// В норе живёт червь с кличкой под этим номером ([`Worm::name_of`]).
    Inhabited(u8),
    /// Табличка соседа: её ставит только файл мира, и забрать её нельзя.
    Post,
    /// На лампе клякса. Сначала её отмывают.
    Soiled,
    /// Здесь взрывать нельзя, поэтому заряд и не ставят.
    Blast(Haven),
    /// Фитиль горит. Сначала его тушат.
    Fused,
    /// Семечко здесь не прорастёт.
    Barren(Barren),
    /// Дерево держит лиану, его не рубят.
    Anchor,
    /// Гнездо, коровку и грибницу не рубят, с них только собирают.
    Fixed(PlantKind),
    /// Сад соседей по ярмарке.
    Orchard,
}

/// Что вышло, когда постройку забрали.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Taken {
    pub item: Item,
    /// Выросшая копилка возвращается вместе с копилками, которые в неё вложили.
    pub count: u32,
    /// Маяк отдал и линзу.
    pub lens: bool,
    /// Рюкзак полон, постройка лежит под ногами.
    pub dropped: bool,
}

impl GameWorld {
    /// Номер постройки в клетке, он же номер её записи в `beams`. Годится, пока ни одну
    /// постройку не сняли.
    pub fn building_at(&self, cell: Cell) -> Option<usize> {
        self.buildings.iter().position(|b| b.cell == cell)
    }

    /// Поставить постройку из лапы. Дотянется ли герой и не стоит ли он сам в этой клетке,
    /// проверяют лапы.
    pub fn build_held(&mut self, cell: Cell) -> Result<(), Denial> {
        let held = self.bag.selected_stack().item;
        if let Place::Machine(kind) = self.catalog.item(held).place {
            self.build(kind, cell)?;
            self.recap.placed += 1;
            self.jot(Memo::Built(held));
            self.note_effort();
            self.reach_for(cell);
            self.spend_placed();
            self.hear(Sound::PlaceMachine, -8.0, 1.0);
            match kind {
                Kind::Pylon => self.raise_pylon(cell),
                Kind::OrderBox => self.note_station(cell),
                Kind::Burner => self.face_new_burner(cell),
                _ => {}
            }
        }
        Ok(())
    }

    /// Поставить новую постройку героя.
    pub fn build(&mut self, kind: Kind, cell: Cell) -> Result<(), Denial> {
        self.check_site(kind, cell)?;
        // Хозяина помнят не все (`Player._stamp_placed`).
        let farm = matches!(
            kind,
            Kind::Basket
                | Kind::Bench
                | Kind::Cart
                | Kind::Guard
                | Kind::Lumber
                | Kind::Mail
                | Kind::Pail
                | Kind::Rod
                | Kind::Stall
        );
        let signed = farm
            || matches!(
                kind,
                Kind::LightBud | Kind::SkiRental | Kind::Statue | Kind::WormBurrow
            );
        let owned = signed || matches!(kind, Kind::Chest | Kind::OrderBox | Kind::RequestBox);
        let mut own = Vec::new();
        if owned {
            own.push(("owner_uid", Variant::Int(self.uid)));
        }
        if signed {
            own.push(("owner_nick", self.sower.nick.as_str().into()));
        }
        if kind == Kind::Statue {
            let left = self.hero.position.x() < center((cell.x, cell.y)).x();
            own.push(("dir", Variant::Int(if left { 2 } else { 0 })));
            own.push(("look", self.statue_look.unwrap_or(0x0240).into()));
        }
        if kind == Kind::WormBurrow {
            own.push(("coat", Variant::Int(self.sower.coat.into())));
        }
        // Чья это работа, помнит любая постройка, но хозяина мира в файле не подписывают.
        if self.uid > 0 {
            own.push(("by", Variant::Int(self.uid)));
        }
        let i = self.erect(kind, cell, own)?;
        match kind {
            Kind::Mail | Kind::Pail => {}
            Kind::Chest => self.open_new_chest(i),
            Kind::Stall => self.open_stall(i),
            _ if farm => self.settle_waiting(i),
            _ => {}
        }
        Ok(())
    }

    /// Поставить постройку без хозяина: так мастерская ставит блоки схемы. Возвращает её номер.
    pub(super) fn build_unowned(&mut self, kind: Kind, cell: Cell) -> Result<usize, Denial> {
        self.check_site(kind, cell)?;
        self.erect(kind, cell, Vec::new())
    }

    /// Сосед ставит машину своей постройки: крутить и настраивать её можно, забрать нельзя (`World.pack_machine_put`).
    /// `false` — клетка занята.
    pub(super) fn build_kept(
        &mut self,
        kind: Kind,
        cell: Cell,
        settings: &[(String, Variant)],
    ) -> bool {
        let flags = ["permanent", "turn_free", "kept"].map(|flag| (flag, true.into()));
        let settings = settings
            .iter()
            .map(|(key, value)| (&key[..], value.clone()));
        let own = flags.into_iter().chain(settings).collect();
        self.is_free(cell, (0, 0)) && self.erect(kind, cell, own).is_ok()
    }

    /// Вернуть машине соседа поворот и настройки. Заводной котик после этого стоит у пульта, и лента начнётся с первой клетки
    /// (`World.pack_machine_apply`).
    pub(super) fn retune(&mut self, cell: Cell, settings: &[(String, Variant)]) {
        let Some(i) = self.building_at(cell) else {
            return;
        };
        let old = &self.buildings[i];
        let mut record = old.save(&self.beams.placed()[i], self.clock.day);
        for (key, value) in settings {
            record.set(key, value.clone());
        }
        let building = Building::read(record, &self.catalog, |cell| self.is_open(cell));
        let Some(mut building) = building else {
            return;
        };
        building.placement = old.placement;
        let sunny = self.clock.is_sunny() && self.is_open(cell);
        let (dir, device) = (building.dir(), building.device(sunny));
        if let Some(placed) = self.beams.at_mut(index(cell)) {
            (placed.dir, placed.device) = (dir, device);
        }
        let mut old = core::mem::replace(&mut self.buildings[i], building);
        if let Some(light) = old.work.take_light() {
            self.lights.remove(light);
        }
        self.turn_console(i);
    }

    fn erect(
        &mut self,
        kind: Kind,
        cell: Cell,
        own: Vec<(&str, Variant)>,
    ) -> Result<usize, Denial> {
        let mut record = match kind {
            Kind::RainbowCore => rainbow::record(cell),
            _ => building::record(kind, cell, Vec::new()),
        };
        for (key, value) in own {
            record.set(key, value);
        }
        let building = Building::read(record, &self.catalog, |cell| self.is_open(cell));
        let mut building = building.ok_or(Denial::Busy)?;
        if self.is_workshop() {
            self.placement += 1;
            building.placement = self.placement;
        }
        self.install(building);
        if kind == Kind::RainbowCore {
            self.rainbow.cell = Some(cell);
        }
        Ok(self.buildings.len() - 1)
    }

    /// Поставить готовую постройку и её запись в лучах.
    pub(super) fn install(&mut self, building: Building) {
        let cell = building.cell;
        let sunny = self.clock.is_sunny() && self.is_open(cell);
        let device = building.device(sunny);
        self.beams.place(index(cell), building.dir(), device);
        self.buildings.push(building);
    }

    /// Встанет ли сюда постройка из этой вещи.
    pub fn fits(&self, item: Item, at: Cell) -> bool {
        match self.catalog.item(item).place {
            Place::Machine(kind) => self.check_site(kind, at).is_ok(),
            _ => false,
        }
    }

    fn check_site(&self, kind: Kind, at: Cell) -> Result<(), Denial> {
        let tile = |down| Tile(self.cells.tile(at.x, at.y + down));
        let rooted = matches!(tile(1), Tile::GRASS | Tile::DIRT | Tile::MOSS);
        let fits = match (kind, kind.height()) {
            // Цветок вырастет выше клетки.
            (Kind::LightBud, _) => at.y == 0 || self.is_free(at, (0, -1)),
            (_, 1) => true,
            (_, tall) => (0..tall).all(|up| self.is_free(at, (0, -up))),
        };
        let fits = fits && (kind != Kind::Hoop || self.ring_fits(at, 1));
        let wet = tile(0).is_liquid();
        if kind == Kind::KeeperPost {
            Err(Denial::Post)
        } else if self.building_at(at).is_some() || !wet && !self.is_free(at, (0, 0)) {
            Err(Denial::Busy)
        } else if kind == Kind::LightBud && !rooted {
            Err(Denial::Soil)
        } else if !fits {
            Err(Denial::Cramped)
        } else if kind == Kind::SkiRental {
            self.check_rental_limit()
        } else if let Some(haven) =
            blast_radius(kind).and_then(|radius| self.haven(at, radius, self.uid))
        {
            Err(Denial::Blast(haven))
        } else if wet {
            Err(Denial::Wet)
        } else {
            Ok(())
        }
    }

    /// Свободна ли клетка рядом с `at`: воздух без построек.
    pub(super) fn is_free(&self, at: Cell, (right, down): (i32, i32)) -> bool {
        let (x, y) = (at.x + right, at.y + down);
        super::inside(x.into(), y.into()).is_some_and(|cell| {
            self.cells.tile(x, y) == Tile::AIR.0 && self.building_at(cell).is_none()
        })
    }

    /// Повиснет ли кольцо с этой стороны стойки.
    pub(super) fn ring_fits(&self, at: Cell, side: i32) -> bool {
        (2..=3).all(|up| self.is_free(at, (side, -up)))
    }

    /// Повернуть постройку или переключить её настройку на следующую.
    pub fn turn(&mut self, i: usize) -> Result<(), Denial> {
        self.check_turn(i)?;
        self.hear_turn();
        let Building { kind, cell, .. } = self.buildings[i];
        // Кольцо перекидывается на другую сторону щита.
        let side = i32::from(self.beams.placed()[i].dir) * 2 - 1;
        if kind == Kind::Hoop && !self.ring_fits(cell, side) {
            return Err(Denial::Cramped);
        }
        self.rotate(i);
        if kind == Kind::RequestBox {
            self.note_request_gear(i);
        }
        Ok(())
    }

    /// Даётся ли постройка лапам, если её крутить.
    pub(super) fn check_turn(&self, i: usize) -> Result<(), Denial> {
        let building = &self.buildings[i];
        if building.permanent && !building.turn_free {
            Err(Denial::Permanent)
        } else if let Some(owner) = self.box_master(i) {
            Err(Denial::Settings(owner))
        } else {
            Ok(())
        }
    }

    /// Следующее положение без оглядки на то, чья это постройка.
    pub(super) fn rotate(&mut self, i: usize) {
        let Building { kind, cell, .. } = self.buildings[i];
        let positions = self.buildings[i].positions();
        let skip_race = kind == Kind::Sensor && !self.takes_part(self.buildings[i].builder);
        if let Some(placed) = self.beams.at_mut(index(cell)) {
            placed.turn(positions);
            if skip_race && placed.dir == RACE {
                placed.turn(positions);
            }
        }
        self.settle_turn(i);
    }

    /// Поставить постройку в это положение.
    pub(super) fn face(&mut self, i: usize, dir: u8) {
        if self.beams.placed()[i].dir == dir {
            return;
        }
        if let Some(placed) = self.beams.at_mut(index(self.buildings[i].cell)) {
            placed.face(dir);
        }
        self.settle_turn(i);
    }

    /// Положение сменилось — постройка начинает своё дело заново.
    fn settle_turn(&mut self, i: usize) {
        let building = &mut self.buildings[i];
        if building.kind == Kind::RequestBox {
            let asks = 1u8 << self.beams.placed()[i].dir;
            building.record.set("asks", asks);
        }
        match &mut building.work {
            Work::Sensor(wait) => *wait = 0.0,
            Work::Goal(score) | Work::Hoop(score) => score.turn(),
            Work::Console(_) => self.turn_console(i),
            _ => {}
        }
    }

    /// Можно ли забрать постройку и какой вещью она вернётся.
    pub(super) fn check_pickup(&self, i: usize) -> Result<Item, Denial> {
        let building = &self.buildings[i];
        if building.kind == Kind::KeeperPost {
            return Err(Denial::Post);
        } else if building.permanent && building.kept {
            return Err(Denial::Kept);
        } else if building.permanent {
            return Err(Denial::Permanent);
        }
        let item = building.kind.item().ok_or(Denial::Permanent)?;
        let chest = building.chest.as_ref();
        if chest.is_some_and(|chest| !chest.slots.iter().all(Stack::is_empty)) {
            return Err(Denial::NotEmpty);
        } else if building.is_shared() {
            return Err(Denial::Shared);
        } else if self.is_strangers(i)
            || self
                .statue(i)
                .is_some_and(|s| s.owner_uid >= 0 && !s.is_of(self.uid))
        {
            return Err(Denial::Foreign);
        } else if let Some(name) = self.lodger(i) {
            return Err(Denial::Inhabited(name));
        } else if self.is_lamp_soiled(building.cell) {
            return Err(Denial::Soiled);
        } else if self.is_fused(i) {
            return Err(Denial::Fused);
        } else if let Some(owner) = self.barred_by(i) {
            return Err(Denial::Barred(owner));
        }
        Ok(item)
    }

    /// Дастся ли постройка в лапы, если нажать X.
    pub fn can_take(&self, i: usize) -> bool {
        self.check_pickup(i).is_ok()
    }

    /// Забрать постройку в рюкзак. То, что было внутри, высыпается на землю. В новом мире за неё ничего не отдавали, и в
    /// лапах её не прибавится.
    pub fn pick_up(&mut self, i: usize) -> Result<Taken, Denial> {
        let item = self.check_pickup(i)?;
        let lens = match &mut self.buildings[i].work {
            Work::Pharos(pharos) => core::mem::take(&mut pharos.lens),
            _ => false,
        };
        let count = self.pail(i).map_or(1, |pail| pail.level.into());
        self.loot_pail(i);
        if item == Item::STATUE {
            self.melt_statue(i);
        }
        self.remove(i, false);
        let paid = count - u32::from(self.is_cradle());
        let dropped = !self.hand_over(Stack::new(item, paid));
        if !dropped {
            self.bag.hold(item);
        }
        if lens {
            self.hand_over(Stack::new(Item::LENS, 1));
        }
        self.hear(Sound::Pickup, -10.0, 1.1);
        Ok(Taken {
            item,
            count,
            lens,
            dropped,
        })
    }

    /// Положить вещи в рюкзак, а чему нет места — под ноги. `true` — влезли все.
    pub(super) fn hand_over(&mut self, parcel: Stack) -> bool {
        self.hand_over_at(parcel, self.hero.position)
    }

    /// В обзоре лишнее выпадает у постройки, на прогулке — у котика.
    pub(super) fn hand_over_at(&mut self, parcel: Stack, at: Vec2) -> bool {
        let left = self.bag.add(&self.catalog, parcel);
        self.spill(left, at, false);
        left.is_empty()
    }

    /// Починить постройку камнем или хламом из лапы. `false` — нечем или незачем.
    pub fn repair_held(&mut self, i: usize) -> bool {
        let building = &mut self.buildings[i];
        if !building.mends_with(self.bag.selected_stack().item) {
            return false;
        }
        building.hp = (building.hp + REPAIR_PER_SCRAP).min(building.max_hp);
        building.broken = false;
        self.bag.spend_held();
        self.hear(Sound::Place, -10.0, 1.2);
        self.rekindle(i);
        true
    }

    /// Налёт остановил постройку. Она стоит, пока её не починят.
    pub fn halt(&mut self, i: usize) {
        let building = &mut self.buildings[i];
        building.broken = true;
        building.hp = building.hp.min(HALTED_HP);
        self.rekindle(i);
    }

    /// Удар по постройке. `luck` — случайное число от 0 до 1: по нему решается, останется ли
    /// от сломанной её предмет. `true` — сломалась.
    pub fn damage(&mut self, i: usize, amount: f64, luck: f64) -> bool {
        let broken = self.wound(i, amount);
        if broken {
            self.wreck(i, luck);
        }
        broken
    }

    /// Ранить постройку. `true` — прочности больше нет, пора ломать.
    pub(super) fn wound(&mut self, i: usize, amount: f64) -> bool {
        let building = &self.buildings[i];
        let (kind, cell) = (building.kind, building.cell);
        let green = matches!(&building.work, Work::Pharos(pharos) if pharos.color == GREEN);
        if amount <= 0.0
            || green
            || kind == Kind::KeeperPost
            || building.is_shared()
            || self.lodger(i).is_some()
            || self.statue(i).is_some_and(|s| s.level > 0)
            || building.permanent && self.yard_at(cell).is_some()
        {
            return false;
        }
        if let Some(pharos) = self.dome_over(cell) {
            pharos.absorb(amount);
            return false;
        }
        let hp = &mut self.buildings[i].hp;
        *hp = (*hp - amount).max(0.0);
        *hp <= 0.0
    }

    /// Сломать постройку: из неё всё высыплется, а если повезёт, останется и предмет.
    pub(super) fn wreck(&mut self, i: usize, luck: f64) {
        let Building { kind, cell, .. } = self.buildings[i];
        self.remove(i, true);
        self.hear(Sound::Break, -6.0, 0.8);
        if let Some(item) = kind.item().filter(|_| luck < SPARED && !self.is_cradle()) {
            self.spill(Stack::new(item, 1), beside(cell, OVER), true);
        }
    }

    /// Маяк, чей купол накрывает клетку. Из нескольких — тот, что посинел раньше.
    fn dome_over(&mut self, at: Cell) -> Option<&mut Pharos> {
        let domes = self.buildings.iter_mut().filter_map(|building| {
            let away = (building.cell.x - at.x).abs() + (building.cell.y - at.y).abs();
            match &mut building.work {
                Work::Pharos(pharos) if pharos.shelters(away) => Some(pharos),
                _ => None,
            }
        });
        domes.min_by_key(|pharos| pharos.since)
    }

    /// Убрать постройку из мира и высыпать то, что в ней лежало.
    pub(super) fn remove(&mut self, i: usize, broken: bool) {
        self.as_owner(i, |world| match world.buildings[i].work {
            Work::Place(_) => world.clear_place(i),
            Work::Pail(_) => world.empty_pail(i),
            Work::Mail(_) => world.close_pad(i),
            Work::Console(_) => world.close_console(i),
            _ => {}
        });
        let mut building = self.buildings.remove(i);
        let Building { kind, cell, .. } = building;
        self.omens.push(Omen::Wrecked { cell, kind });
        self.threat.gone.push(cell);
        self.beams.remove(index(cell));
        if let Some(light) = building.work.take_light() {
            self.lights.remove(light);
        }
        if kind == Kind::Pylon {
            self.drop_ropes(cell);
        }
        self.settle_core();
        // Высыпанное ждёт хозяина, но не уголь огонька и не топливо снятой горелки.
        let keeps = match building.work {
            Work::Ember(_) => false,
            Work::Burner(_) => broken,
            _ => true,
        };
        for (stack, shift) in building.contents() {
            self.spill(stack, beside(building.cell, shift), keeps);
        }
    }

    /// Положить вещь на землю. `keeps` — она ждёт без срока.
    pub(super) fn spill(&mut self, stack: Stack, at: Vec2, keeps: bool) {
        if !stack.is_empty() {
            self.drops.spill(stack, at, keeps);
        }
    }
}

fn beside(Cell { x, y }: Cell, (right, down): Shift) -> Vec2 {
    center((x, y)).offset(right, down)
}

/// Какой взрыв устроит эта постройка.
fn blast_radius(kind: Kind) -> Option<i32> {
    match kind {
        Kind::Dynamite => Some(DYNAMITE_RADIUS),
        Kind::AtomBomb => Some(BOMB_WIDE_RADIUS),
        _ => None,
    }
}

impl Building {
    /// Пора ли её чинить и годится ли для этого вещь.
    pub(super) fn mends_with(&self, item: Item) -> bool {
        (self.hp < self.max_hp || self.broken) && item.mends()
    }

    /// Доска порта: без неё из мира не улететь.
    fn is_shared(&self) -> bool {
        self.kind == Kind::Storage && self.record.get("port").is_some()
    }

    /// Что лежит внутри и где окажется на земле.
    fn contents(&self) -> Vec<(Stack, Shift)> {
        let some = |item: Item, count: i64| stack_of(item.0.into(), count, 0);
        let over = |stack| (stack, OVER);
        let petals = |color, count: i32| {
            let petals = (color != 0).then(|| some(petal(color), count.into()));
            petals.into_iter().map(over).collect()
        };
        match (&self.work, self.kind) {
            (Work::Burner(burner), _) => burner.fuel.iter().copied().map(over).collect(),
            (Work::Ember(ember), _) => vec![over(some(Item::COAL, ember.coal.into()))],
            (Work::Pharos(pharos), _) => vec![(some(Item::LENS, pharos.lens.into()), (0.0, -6.0))],
            (_, Kind::Chest | Kind::OrderBox | Kind::RequestBox) => {
                let slots = self.chest.iter().flat_map(|chest| chest.slots);
                // Семечко из разбитого сундука забывает своё дерево: так и в игре.
                let slots = slots.map(|slot| Stack::new(slot.item, slot.count));
                slots.map(over).collect()
            }
            (Work::SporeBed(bed), _) => vec![over(some(Item::SPORE_FIBER, bed.tray.into()))],
            (Work::Press(press), _) => vec![
                (some(Item::SPORE_FIBER, press.fiber()), (-4.0, -4.0)),
                (some(Item::PANEL, press.panels.into()), (4.0, -4.0)),
            ],
            (Work::Dispenser(dispenser), _) => {
                vec![over(some(Item::FLOWER, dispenser.gift.into()))]
            }
            (Work::FlowerLamp(lamp), _) => petals(lamp.petal, 1),
            (Work::Bud(bud), _) => petals(bud.bloom, LIGHT_BUD_PETALS),
            (Work::Oven(oven), _) => oven.contents().map(over).collect(),
            (Work::Cauldron(cauldron), _) => {
                let gifts = cauldron.pot.iter();
                gifts.map(|&gift| over(Stack::new(gift, 1))).collect()
            }
            (Work::Feeder(feeder), _) => {
                let treats = feeder.stock.iter();
                treats.map(|&treat| over(Stack::new(treat, 1))).collect()
            }
            (Work::Burrow(home), _) => vec![over(some(Item::WORM_SCALE, home.decor.into()))],
            _ => Vec::new(),
        }
    }
}
