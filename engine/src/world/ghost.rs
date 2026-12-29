//! Призрак схемы (scripts/world/ghost_plan.gd, docs/logic.md, «Построить по схеме»): полупрозрачные блоки
//! показывают, что куда поставить. Нужный блок в своей клетке сам поворачивается и настраивается, как на
//! чертеже, а когда готовы все — салют.
//!
//! Призрак у каждого котика свой, а ставят в него все, кто играет: схему строят вместе.

mod advice;
mod berth;
mod capture;
mod hand;
mod kit;
mod setup;

pub use advice::Advice;
pub(super) use hand::Lead;

use super::{power::tick, work::words::plural, Firework, GameWorld, Omen, STEP};
use crate::{
    body::{cell_of, center, TILE},
    catalog::{balance::EMBER_FUEL_MAX, Catalog, Item, Tile},
    math::Vec2,
    scheme::{blocks, Block, Scheme},
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::{format, string::String, vec, vec::Vec};

/// Через столько секунд призрак снова смотрит, что уже стоит.
const CHECK: f64 = 0.15;
/// Собранный гаснет за столько секунд. Про уголь огонькам говорит чуть раньше: последний блок только что
/// встал и ещё не знает, светит ли на него солнце.
const LINGER: f64 = 1.6;
const TIP_AFTER: f64 = 0.6;
/// Салют вспыхивает на столько точек выше первой клетки схемы.
const OVER: f64 = 48.0;
/// Постройка не дальше стольких столбцов от котика — «рядом».
const BESIDE: i32 = 6;

#[derive(Clone, Debug, PartialEq, State)]
pub struct Ghost {
    pub title: String,
    pub cells: Vec<GhostCell>,
    wait: f64,
    /// Сколько секунд назад схему собрали.
    pub done: Option<f64>,
    is_tipped: bool,
}

/// Клетка призрака: какой блок здесь нужен и как он встанет.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct GhostCell {
    pub cell: Cell,
    pub item: Item,
    /// Как в [`Part`](crate::scheme::Part).
    pub dir: i64,
    pub mode: i64,
    /// Блок уже встал.
    pub is_done: bool,
}

impl Ghost {
    /// `corner` — где левый нижний угол схемы.
    fn new(catalog: &Catalog, scheme: &Scheme, corner: Cell) -> Self {
        let blocks = scheme.laid(corner);
        let blocks = blocks.filter(|(_, part)| Block::of(catalog, part.item).is_some());
        let cells = blocks.map(|(cell, part)| GhostCell {
            cell,
            item: part.item,
            dir: part.dir,
            mode: part.mode,
            is_done: false,
        });
        Self {
            title: scheme.title.clone(),
            cells: cells.collect(),
            wait: 0.0,
            done: None,
            is_tipped: false,
        }
    }

    /// Сколько клеток ещё ждут блока.
    pub fn pending(&self) -> usize {
        self.cells.iter().filter(|cell| !cell.is_done).count()
    }

    /// Стоит ли в нём готовое рабочее место: над ним — имя работника, и подпись призрака уходит вниз.
    pub fn is_by_station(&self) -> bool {
        let mut done = self.cells.iter().filter(|cell| cell.is_done);
        done.any(|cell| berth::JOIN.contains(&cell.item))
    }

    /// Насколько призрак виден: собранный гаснет.
    pub fn shown(&self) -> f64 {
        (1.0 - self.done.unwrap_or(0.0) / LINGER).max(0.0)
    }
}

impl GameWorld {
    /// Призрак котика на этом месте.
    pub fn ghost_of(&self, who: usize) -> Option<&Ghost> {
        if who == self.seated() {
            self.ghost.as_ref()
        } else {
            self.mates[who].ghost.as_ref()
        }
    }

    /// Клетка призрака: своего, а если её там нет — чужого.
    pub fn ghost_at(&self, at: Cell) -> Option<&GhostCell> {
        let mates = (0..self.players()).filter(|&who| who != self.seated());
        let ghosts = core::iter::once(self.seated()).chain(mates);
        let mut cells = ghosts
            .filter_map(|who| self.ghost_of(who))
            .flat_map(|ghost| &ghost.cells);
        cells.find(|spot| spot.cell == at)
    }

    /// Стоит ли в клетке то, что нужно.
    pub(super) fn is_fitted(&self, spot: &GhostCell) -> bool {
        let Cell { x, y } = spot.cell;
        match Block::of(&self.catalog, spot.item) {
            Some(Block::Door) => Tile(self.cells.tile(x, y)).is_beam_door(),
            Some(Block::Machine(kind)) => {
                let building = self.building_at(spot.cell);
                building.is_some_and(|i| self.buildings[i].kind == kind)
            }
            None => false,
        }
    }

    /// Занята ли клетка чужим: сначала её надо освободить. Вода и лава не мешают.
    pub fn is_blocked(&self, spot: &GhostCell) -> bool {
        if self.building_at(spot.cell).is_some() {
            return !self.is_fitted(spot);
        }
        let Cell { x, y } = spot.cell;
        let tile = Tile(self.cells.tile(x, y));
        tile != Tile::AIR && !tile.is_liquid() && spot.item != Item::LIGHT_DOOR
    }

    /// Каких блоков схемы не хватает в рюкзаке. Те, что уже стоят в клетках призрака, не в счёт.
    pub fn scheme_lack(&self, scheme: &Scheme) -> Vec<(Item, u32)> {
        let spots = self.ghost.iter().flat_map(|ghost| &ghost.cells);
        let ready: Vec<Item> = spots
            .filter(|spot| spot.is_done || self.is_fitted(spot))
            .map(|spot| spot.item)
            .collect();
        let needs = scheme.needs(&self.catalog).into_iter();
        let lack = needs.map(|(item, need)| {
            let stands = ready.iter().filter(|&&other| other == item).count();
            let have = stands as u32 + self.bag.count_of(item);
            (item, need.saturating_sub(have))
        });
        lack.filter(|&(_, count)| count > 0).collect()
    }

    /// «Огонёк: сделай лапками: уголь, стекло» — первый блок, которого схеме не хватает, и где его взять. Рецепт
    /// закрыт — чем он откроется (`SchemeBook.lack_how`). `None` — всё есть или сказать нечего.
    pub fn scheme_tip(&self, scheme: &Scheme) -> Option<String> {
        self.scheme_tip_beside(scheme, None)
    }

    /// То же, а `has` уже стоит во дворе — постройка, к которой схема встанет по совету тетради: второй такой не нужно.
    pub fn scheme_tip_beside(&self, scheme: &Scheme, has: Option<Item>) -> Option<String> {
        if self.is_workshop() {
            return None;
        }
        let lack = self.scheme_lack(scheme);
        let mut items = scheme.parts.iter().map(|part| part.item);
        let is_short =
            |item: Item| Some(item) != has && lack.iter().any(|&(other, _)| other == item);
        let item = items.find(|&item| is_short(item))?;
        let (catalog, known) = (&self.catalog, self.known());
        let recipe = catalog.recipe_of(item, &known);
        let is_shut = recipe.is_some_and(|recipe| !catalog.unlocked(recipe, &known));
        let shut = is_shut.then(|| catalog.ways(item, &known).into_iter().next());
        let way = shut
            .flatten()
            .unwrap_or_else(|| catalog.how_to_get(item, &known));
        (!way.is_empty()).then(|| format!("{}: {way}", catalog.item_name(item)))
    }

    /// Поставить призрак рядом с котиком или к его постройке, а в мастерской — сразу всю схему. Возвращает,
    /// что об этом сказать.
    pub(super) fn start_ghost(&mut self, scheme: &Scheme) -> Vec<String> {
        self.put_ghost(scheme, true)
    }

    /// То же. `tells_lack` — сказать, каких блоков не хватает: за деталями к кузнецу об этом не говорят.
    fn put_ghost(&mut self, scheme: &Scheme, tells_lack: bool) -> Vec<String> {
        if self.hero.indoors {
            // В игре на Godot призрак вставал в комнате, где его не видно.
            return vec![
                "В домике схему не поставить: выйди на улицу и открой тетрадь снова.".into(),
            ];
        }
        let prefer = self.advice_for(scheme).and_then(|advice| advice.cell);
        let berth = self.berth(scheme, prefer);
        let ghost = Ghost::new(&self.catalog, &berth.scheme, berth.corner);
        let title = &scheme.title;
        if self.is_workshop() {
            let built = self.raise(&ghost);
            let left = ghost.cells.iter();
            let left = left.filter(|spot| !self.is_fitted(spot)).count();
            self.ghost = Some(ghost);
            // О схеме, которая встала целиком, скажет сам призрак.
            let words = (left > 0).then(|| {
                let (built, left) = (blocks(built), blocks(left));
                format!("Схема «{title}»: встало {built}, ждёт {left}. Освободи красные клетки и нажми на призрак — блок встанет сам.")
            });
            return words.into_iter().collect();
        }
        let mut words = Vec::new();
        words.push(match berth.station {
            Some(station) => {
                let (name, way) = (self.station_name(station), self.way_to(station));
                format!("Призрак схемы «{title}» встал к твоей постройке: {name} — {way}. Нажимай на призраки: блоки встанут и настроятся сами!")
            }
            None => format!("Призрак схемы «{title}» — рядом с тобой. Нажимай на призраки: нужный блок встанет и настроится сам!"),
        });
        let busy = ghost.cells.iter();
        let busy = busy.filter(|spot| self.is_blocked(spot)).count();
        self.ghost = Some(ghost);
        let lack = self.scheme_lack(scheme);
        if tells_lack && !lack.is_empty() {
            words.push(format!("Для схемы не хватает: {}", self.lack_list(lack)));
        }
        if busy > 0 {
            words.push(format!("Призраку тесно: красные клетки заняты ({busy}). Освободи их или встань на свободное место"));
        }
        words
    }

    /// Убрать свой призрак.
    pub(super) fn drop_ghost(&mut self) -> Vec<String> {
        let ghost = self.ghost.take();
        let words = ghost.map(|_| "Призрак убран.".into());
        words.into_iter().collect()
    }

    /// «пианино ×2, задержка».
    fn lack_list(&self, mut lack: Vec<(Item, u32)>) -> String {
        lack.sort_unstable();
        let names = lack.into_iter().map(|(item, count)| {
            let name = self.catalog.item_name(item).to_lowercase();
            match count {
                1 => name,
                _ => format!("{name} ×{count}"),
            }
        });
        names.collect::<Vec<_>>().join(", ")
    }

    pub(super) fn station_name(&self, station: Cell) -> &str {
        let building = self.building_at(station);
        let item = building.and_then(|i| self.buildings[i].kind.item());
        self.catalog.item_name(item.unwrap_or(Item::NONE))
    }

    /// Где она от котика: «рядом», «12 клеток →», «← 12 клеток».
    fn way_to(&self, at: Cell) -> String {
        let (x, _) = cell_of(self.hero.position);
        let away = (at.x - x).abs();
        let cells = plural(away.into(), ["клетка", "клетки", "клеток"]);
        match at.x > x {
            _ if away <= BESIDE => "рядом".into(),
            true => format!("{away} {cells} →"),
            false => format!("← {away} {cells}"),
        }
    }

    /// Поставить в мастерской всё, что встаёт: блоки даром, огоньки с углём. Занятые клетки и та, где стоит сам
    /// котик, подождут. Возвращает, сколько блоков встало.
    fn raise(&mut self, ghost: &Ghost) -> usize {
        let mut built = 0;
        for spot in &ghost.cells {
            let Cell { x, y } = spot.cell;
            let corner = Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE);
            let waits = self.is_fitted(spot)
                || self.is_blocked(spot)
                || self.hero.touches(corner, TILE as f32);
            if waits {
                continue;
            }
            match Block::of(&self.catalog, spot.item) {
                Some(Block::Door) => self.set_tile(x, y, Tile::LIGHT_DOOR.0),
                Some(Block::Machine(kind)) => match self.build_unowned(kind, spot.cell) {
                    Ok(i) => _ = self.feed_ember(i, EMBER_FUEL_MAX as u32),
                    Err(_) => continue,
                },
                None => continue,
            }
            built += 1;
        }
        built
    }

    /// Прожить шаг призракам всех, кто играет.
    pub(super) fn step_ghosts(&mut self) {
        self.each_cat(|world| {
            if let Some(mut ghost) = world.ghost.take() {
                if world.step_ghost(&mut ghost) {
                    world.ghost = Some(ghost);
                }
            }
        });
    }

    /// `false` — призрак погас.
    fn step_ghost(&mut self, ghost: &mut Ghost) -> bool {
        let Some(age) = &mut ghost.done else {
            if tick(&mut ghost.wait, CHECK) {
                self.check_ghost(ghost);
            }
            return true;
        };
        *age += STEP;
        let age = *age;
        if age > TIP_AFTER && !core::mem::replace(&mut ghost.is_tipped, true) {
            self.said.extend(self.fuel_tip(ghost).map(String::from));
        }
        age <= LINGER
    }

    /// Блок встал — настроить его и погасить клетку. Готовы все — праздник.
    fn check_ghost(&mut self, ghost: &mut Ghost) {
        for spot in &mut ghost.cells {
            if spot.is_done || !self.is_fitted(spot) {
                continue;
            }
            spot.is_done = true;
            let cell = spot.cell;
            if let Some(i) = self.building_at(cell) {
                self.set_up(i, spot.dir, spot.mode);
            }
            self.omens.push(Omen::Fitted { cell });
        }
        let Some(first) = ghost.cells.first().filter(|_| ghost.pending() == 0) else {
            return;
        };
        let Cell { x, y } = first.cell;
        ghost.done = Some(0.0);
        self.hero.feats.cheered = true;
        let title = &ghost.title;
        self.said
            .push(format!("Схема «{title}» собрана! Включай и пробуй."));
        let nick = self.shown_nick();
        self.tell_friends(&format!(
            "Схема «{title}» котика {nick} собрана! Включай и пробуй."
        ));
        for (who, ear) in self.ears().enumerate() {
            let volume = if who == 0 { -6.0 } else { -10.0 };
            ear.hear(Sound::Fanfare, volume, 1.0);
        }
        let at = center((x, y)).offset(0.0, -OVER);
        let look = self.rng.pick(256) as i64;
        self.fireworks.push(Firework::Burst { at, look });
    }
}
