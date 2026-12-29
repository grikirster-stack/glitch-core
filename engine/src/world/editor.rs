//! Прогулка котиком и возврат в редактор карты (MapEditor, Player.set_editing).
mod interact;

use super::{
    cell, index, inside, point, registry::is_waiting, Barren, Building, Cell, Denial, GameWorld,
    Input, Plant, PlantKind, GROWN,
};
use crate::{
    body::{cell_of, center, Walker, TILE},
    catalog::{Machine, Slope},
    godot::Variant,
    hero::{Hero, MAX_AIR, SIZE},
    math::Vec2,
    sound::Sound,
    terrain::WIDTH,
};

/// Пока работает редактор, котик вне досягаемости плиток и датчиков.
const GHOST_Y: f64 = -480.;

impl GameWorld {
    /// Вставлять можно лишь то, что получится снять при отмене.
    pub(crate) fn sketch_machine(kind: Machine) -> bool {
        !is_waiting(kind) && kind.item().is_some()
    }

    pub(crate) fn paste_furniture(&mut self, saved: Variant) -> Option<u64> {
        let n = self.buildings.len();
        let placement = self.placement + 1;
        self.restore_furniture(saved, false, placement);
        if self.buildings.len() == n {
            return None;
        }
        self.placement = placement;
        Some(placement)
    }

    /// MapEditor.plant. Проверяем место для семечка до замены вида
    /// по биому. На карте сразу стоит взрослое растение с плодами.
    pub(crate) fn paint_plant(
        &mut self,
        c: Cell,
        kind: PlantKind,
        signed: bool,
    ) -> Result<usize, Barren> {
        self.can_sow(kind, c)?;
        let mut plant = Plant::new(self.land.native(kind), Cell { y: c.y + 1, ..c });
        plant.born = GROWN;
        if signed && plant.kind.takes_dna() {
            plant.dna = self.sower.dna;
            plant.by.clone_from(&self.sower.nick);
        }
        let index = self.plants.len();
        self.plants.push(plant);
        Ok(index)
    }

    /// В таблице MapEditor._plant_at за обеими клетками ствола закреплён
    /// последний номер даже после отмены повторной посадки на том же месте.
    pub(crate) fn editor_trunk(&self, c: Cell) -> Option<usize> {
        let i = self.plants.iter().rposition(|p| {
            let (x, y) = p.stands();
            x == c.x && matches!(y - c.y, 1 | 2)
        })?;
        self.plants[i].alive.then_some(i)
    }

    /// Рамка MapEditor._item_fits. Она проверяет только клетку под
    /// курсором. Место для высокой постройки проверяет сама установка.
    pub fn editor_machine_fits(&self, c: Cell) -> bool {
        self.building_at(c)
            .is_some_and(|i| self.buildings[i].turns())
            || self.is_free(c, (0, 0))
    }

    /// Player.edit_place даёт на время одну вещь из палитры. Класть
    /// её в рюкзак и проверять, дотянется ли котик, не требуется.
    pub(crate) fn paint_machine(&mut self, c: Cell, kind: Machine) -> Result<u64, Denial> {
        self.build(kind, c)?;
        self.hear(Sound::PlaceMachine, -8., 1.);
        if kind == Machine::OrderBox {
            self.note_station(c);
        }
        Ok(self.placement)
    }

    pub(crate) fn can_turn_back(&self, i: usize, dir: u8) -> bool {
        let b = &self.buildings[i];
        self.check_turn(i).is_ok()
            && (b.kind != Machine::Hoop || self.ring_fits(b.cell, 1 - 2 * i32::from(dir)))
    }

    /// При отмене поворота восстанавливаем только направление.
    /// Топливо горелки и содержимое станка могли уже измениться.
    pub(crate) fn turn_back(&mut self, i: usize, dir: u8) {
        for _ in 0..self.buildings[i].positions() {
            if self.beams.placed()[i].dir == dir {
                break;
            }
            self.rotate(i);
        }
    }

    pub(crate) fn check_eraser(&self, i: usize) -> Result<(), &'static str> {
        let b = &self.buildings[i];
        let camp = Some(b.cell) == self.camp_chest();
        if b.permanent && !camp && b.kind != Machine::CatBed {
            return Err("Эту постройку редактор не стирает: тайник или пост — часть мира.");
        }
        // В том числе на границе мазка после прогулки. Червь мог
        // поселиться в пустой норе и даже уйти с грузом в рейс.
        if self.lodger(i).is_some() {
            return Err("В этой норе живёт червь. Сначала пересели его.");
        }
        if b.kind == Machine::Pylon && !self.can_cut_pylon(b.cell) {
            return Err(
                "На этом канате гондола с грузом или пассажиром. Дождись, пока она освободится.",
            );
        }
        if !Self::sketch_machine(b.kind) {
            return Err("Ластик пока не снимает эту постройку.");
        }
        // Ноша в пути не входит в запись постройки. Не теряем её
        // при отмене и не выдаём второй раз после восстановления.
        if self
            .workplace(i)
            .is_some_and(|p| !p.cargo().is_empty() || p.has_catch())
        {
            return Err("Дай работнику отнести ношу.");
        }
        Ok(())
    }

    /// MapEditor._remove_machine убирает постройку целиком. Вещи
    /// остаются внутри, без добычи, выплаты из копилки и тревоги.
    pub(crate) fn erase_furniture(&mut self, i: usize) -> Result<Variant, &'static str> {
        self.check_eraser(i)?;
        // У прилавка clear_place распустит очередь и сбросит серию.
        // Покупателей запоминаем до этого, как MapEditor._remove_machine.
        let stall = self.stall(i).map(|_| {
            let mut record = self.buildings[i].save(&self.beams.placed()[i], self.clock.day);
            record.set_or_drop("seller", None::<Variant>);
            record
        });
        // Как при разборе лапами, работник уходит на свободное место
        // или в очередь. Не сохраняем его ещё и внутри снятой постройки.
        if self.bench(i).is_some() {
            // Снимаем обещание с заказа, оставляя припасы в снимке.
            self.drop_craft(i);
            self.rehome_worker(i);
        } else if self.workplace(i).is_some() {
            let before = self.drops.list.len();
            self.clear_place(i);
            self.drops.list.truncate(before);
        }
        let b = &self.buildings[i];
        let camp = Some(b.cell) == self.camp_chest();
        let saved = stall.unwrap_or_else(|| b.save(&self.beams.placed()[i], self.clock.day));
        let mut b = self.buildings.remove(i);
        self.beams.remove(index(b.cell));
        if let Some(light) = b.work.take_light() {
            self.lights.remove(light);
        }
        if b.kind == Machine::RainbowCore {
            self.settle_core();
        }
        if camp {
            self.mark_camp_chest(Cell { x: -1, y: -1 });
        }
        Ok(saved)
    }

    /// Восстанавливаем как запись из файла. Вода, натёкшая под сундук,
    /// не мешает отмене. Чужую постройку на том же месте не заменяем.
    pub(crate) fn restore_furniture(&mut self, saved: Variant, camp: bool, placement: u64) {
        let Some(mut b) = Building::read(saved, &self.catalog, |cell| self.is_open(cell)) else {
            return;
        };
        if self.building_at(b.cell).is_some() {
            return;
        }
        let sunny = self.clock.is_sunny() && self.is_open(b.cell);
        self.beams.place(index(b.cell), b.dir(), b.device(sunny));
        if camp {
            self.mark_camp_chest(b.cell);
        }
        if b.kind == Machine::RainbowCore {
            self.rainbow.cell = Some(b.cell);
        }
        b.placement = placement;
        let i = self.buildings.len();
        self.buildings.push(b);
        if self.workplace(i).is_some_and(|p| p.worker.is_none()) {
            self.settle_waiting(i);
        }
    }

    fn mark_camp_chest(&mut self, at: Cell) {
        let mut world = self.rest.take("world");
        world.set("camp_chest_cell", at);
        self.rest.set("world", world);
    }

    /// Метка хранится отдельно от блоков, поэтому не мешает проходу.
    pub fn start_cell(&self) -> Option<Cell> {
        self.rest.get("world")?.get("start_cell").and_then(cell)
    }

    /// В старых мирах без метки исходная точка записана только в spawn_point.
    pub fn camp_spawn(&self) -> Vec2 {
        self.rest
            .get("world")
            .and_then(|w| point(w, "camp_spawn"))
            .unwrap_or(self.spawn)
    }

    /// Game._stand_free проверяет тело целиком. Под лапами нужна
    /// полноценная опора, без ската и полублока.
    pub fn start_fits(&self, at: Cell) -> bool {
        if inside(at.x.into(), at.y.into()).is_none() || self.building_at(at).is_some() {
            return false;
        }
        let space = self.space();
        let floor = space.def(at.x, at.y + 1);
        floor.solid
            && floor.slope == Slope::Full
            && !space.blocked(Walker::Thing, standing(at), SIZE)
    }

    /// При отмене флаг возвращается и тогда, когда вокруг уже появился блок.
    pub(crate) fn set_start(&mut self, at: Option<Cell>) {
        let camp = self.camp_spawn();
        let mut world = self.rest.take("world");
        world.set("camp_spawn", camp);
        world.set("start_cell", at.unwrap_or(Cell { x: -1, y: -1 }));
        self.rest.set("world", world);
        self.spawn = at.map(standing).unwrap_or(camp);
    }

    /// Как MapEditor.stand_near: первое кольцо с полом, шаг по высоте стоит двух
    /// по горизонтали. Если пола нет, годится первая свободная клетка, даже в воде.
    pub fn stand_near(&self, point: Vec2) -> Vec2 {
        let (cx, cy) = cell_of(point);
        let space = self.space();
        let mut loose = None;
        for r in 0..=13_i32 {
            let mut best = None;
            let mut cost = i32::MAX;
            for dy in -r..=r {
                let step = if dy.abs() == r { 1 } else { 2 * r };
                let y = i64::from(cy) + i64::from(dy);
                for dx in (-r..=r).step_by(step as usize) {
                    let Some(cell) = inside(i64::from(cx) + i64::from(dx), y) else {
                        continue;
                    };
                    let at = standing(cell);
                    if self.building_at(cell).is_some() || space.blocked(Walker::Thing, at, SIZE) {
                        continue;
                    }
                    loose.get_or_insert(at);
                    let floor = space.def(cell.x, cell.y + 1);
                    let distance = dx.abs() + 2 * dy.abs();
                    if floor.solid && floor.slope == Slope::Full && distance < cost {
                        best = Some(at);
                        cost = distance;
                    }
                }
            }
            if let Some(at) = best {
                return at;
            }
        }
        loose.unwrap_or(point)
    }

    /// Выходим из кабины и гондолы, заканчиваем сон, полёт и движение. Положение
    /// на улице остаётся у героя: в файл должно попасть именно оно.
    pub fn begin_editing(&mut self) {
        self.end_potion();
        if self.room().is_some() {
            self.leave_room();
        }
        let mut old = self.hero;
        let cabin = old.ride.and_then(|id| self.cable.cabin(id));
        if let Some(cabin) = cabin.filter(|cabin| !cabin.is_moving) {
            old.alight(&self.space(), cabin.floor());
        }
        // У нового движения нет зажатого прыжка, второго нажатия для полёта
        // и высоты падения. Время до следующего удара в редакторе не идёт.
        let mut hero = Hero::new(old.position);
        hero.safe = old.safe;
        hero.facing = old.facing;
        hero.hp = self.traits.max_hp;
        hero.air = MAX_AIR * self.traits.air;
        hero.invuln = old.invuln;
        hero.regen = old.regen;
        hero.claws = old.claws;
        hero.pulse = old.pulse;
        self.hero = hero;
        self.clear_editor_input();
    }

    /// Мир живёт, пока котик висит над ним. Между шагами его можно сохранять.
    pub fn step_editing(&mut self, center: Vec2) {
        let home = self.hero.position;
        self.hero.position = Vec2::new(center.x().clamp(0., WIDTH as f64 * TILE), GHOST_Y);
        let input = Input {
            busy: true,
            ..Input::default()
        };
        self.play_step(&[input], true, |_| {});
        self.hero.position = home;
    }

    /// На прогулке котик появляется возле середины вида редактора.
    pub fn walk_from_editor(&mut self, point: Vec2) {
        self.clear_editor_input();
        let at = self.stand_near(point);
        self.hero.teleport(at);
        self.hero.on_ground = false;
        self.distracted = false;
    }

    fn clear_editor_input(&mut self) {
        self.close_bag();
        self.paws = Default::default();
        self.key = Default::default();
        (self.taking, self.pulsing) = (false, false);
        self.chopping = None;
        self.reply = None;
        self.handled = None;
        self.lift = None;
        self.plight = None;
    }
}

fn standing(c: Cell) -> Vec2 {
    center((c.x, c.y)).offset(0., -4.)
}
