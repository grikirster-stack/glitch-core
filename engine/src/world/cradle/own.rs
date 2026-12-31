//! Что котёнок рисует сам (docs/adr/0039-answer-me.md, глава 5, «Котёнок строит сам»). У всех мест есть имя, котик слетал домой и
//! вернулся — а на краю нового мира висит ещё один островок с пунктиром. Котёнок повторил на нём уголок двора, каким увидел его
//! у котика дома, или нарисовал свой сон. Имя рисунку даёт котик, как и всему остальному.
//!
//! Рисунки — в [`crate::cradle::drawing`].

use super::*;
use crate::{cradle::drawing::Stuff, world::Port};
use alloc::collections::BTreeSet;

/// Мастер: он строил котёнку дом за домом, а теперь тот строит сам. Место в гамме.
pub(super) const MASTER: u8 = 3;

/// Рисунок и клетка его островка из файла.
pub(super) fn read(saved: &Variant) -> Option<(Site, Cell)> {
    let cell = |key: &str| match saved.get(key) {
        Some(&Variant::Vector2i([x, y])) => Some(Cell { x, y }),
        _ => None,
    };
    let drawing = if saved.get("dream").is_some() {
        let night = u8::try_from(saved.int("dream", 0)).ok();
        Drawing::Dream(night.filter(|&night| usize::from(night) < NIGHTS)?)
    } else {
        let rows = saved.list("rows").iter();
        let rows: Option<Vec<String>> = rows.map(|row| Some(row.as_str()?.into())).collect();
        Drawing::Corner(Corner::read(cell("from")?, rows?)?)
    };
    let site = Site {
        model: Model::Own(drawing),
        notes: read_notes(saved)?,
    };
    Some((site, cell("cell")?))
}

pub(super) fn save(site: &Site, cell: Cell) -> Variant {
    let mut file = Variant::Nil;
    file.set("cell", cell);
    file.set("notes", save_notes(site));
    match &site.model {
        Model::Own(Drawing::Corner(corner)) => {
            file.set("from", corner.from);
            let rows = corner.rows.iter().map(|row| Variant::from(row.as_str()));
            file.set("rows", rows.collect::<Variant>());
        }
        Model::Own(Drawing::Dream(night)) => file.set("dream", *night),
        Model::Known(_) => {}
    }
    file
}

impl Cradle {
    /// Рисунок, у которого сейчас стоит котёнок: ещё без имени или только что выросший.
    fn shown_at(&self) -> Option<usize> {
        let mut places = self.places.iter();
        let waits = places.position(|site| site.model.is_own() && site.is_nameless());
        waits.or(self.proud)
    }

    pub(super) fn shown(&self) -> Option<&Site> {
        self.places.get(self.shown_at()?)
    }
}

impl GameWorld {
    /// Островок, на котором котёнок ждёт у своего рисунка.
    pub(in crate::world) fn kitten_isle(&self) -> Option<&Isle> {
        self.land.isles.get(self.cradle.as_ref()?.shown_at()?)
    }

    /// Что котёнок увидит у котика дома, если тот летит отсюда в новый мир.
    pub(in crate::world) fn corner_for(&self, to: Port) -> Option<Corner> {
        let is_open = to == Port::Cradle && self.echo.song.drawn.len() < DRAWINGS;
        is_open.then(|| self.best_corner())?
    }

    /// Уголок двора, который котёнок повторит: котик построил его, а не генератор.
    fn best_corner(&self) -> Option<Corner> {
        let backs = self.land.backs.iter().map(|&(cell, _)| cell);
        let backs: BTreeSet<_> = backs.map(|Cell { x, y }| (y, x)).collect();
        let untouched = self.land.untouched_tiles(self.home);
        let cells = (0..).zip(self.cells.tiles().iter().zip(untouched.iter()));
        let built = cells.filter_map(|(i, (&tile, &was)): (usize, _)| {
            let cell = Cell {
                x: (i % WIDTH) as i32,
                y: (i / WIDTH) as i32,
            };
            let is_open = cell.y < self.land.surface[i % WIDTH].into() && was == Tile::AIR.0;
            let is_wall = tile != was && is_made(Tile(tile), is_open);
            let has_back = self.backs[i] != 0 && !backs.contains(&(cell.y, cell.x));
            let stuff = if is_wall {
                Some(Stuff::Tile(Tile(tile)))
            } else {
                has_back.then_some(Stuff::Back)
            };
            Some((cell, stuff?))
        });
        let built: Vec<_> = built.collect();
        Corner::find(&built, &self.echo.song.drawn, self.land.camp.x)
    }

    /// Котик вернулся, а имена тут есть у всего: за это время котёнок нарисовал что-то сам. `seen` — уголок двора, который он
    /// увидел дома у котика.
    pub(in crate::world) fn draw_next(&mut self, seen: Option<Corner>) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        cradle.proud = None;
        if cradle.places.iter().any(Site::is_nameless) || cradle.own.len() >= DRAWINGS {
            return;
        }
        // Дома повторять нечего — рисует следующий сон.
        let mut dreams = (0..NIGHTS as u8).map(Drawing::Dream);
        let is_told = |dream: &Drawing| {
            let mut places = cradle.places.iter();
            let is_here = places.any(|site| site.model == Model::Own(dream.clone()));
            is_here || self.echo.song.drawn.contains(&dream.sign())
        };
        let dream = || dreams.find(|dream| !is_told(dream));
        let Some(drawing) = seen.map(Drawing::Corner).or_else(dream) else {
            return;
        };
        let is_free = |x: i32, y: i32| {
            let cell = Cell { x, y };
            Tile(self.cells.tile(x, y)) == Tile::AIR && self.building_at(cell).is_none()
        };
        let Some(cell) = self.land.own_spot(is_free) else {
            return;
        };
        let site = Site {
            model: Model::Own(drawing.clone()),
            notes: Vec::new(),
        };
        self.raise_drawing(site, cell);
        self.echo.song.draw(drawing.sign());
    }

    /// Островок появляется и в мире, и в его земле: из файла она вырастет уже с ним.
    fn raise_drawing(&mut self, site: Site, cell: Cell) {
        // Своих клеток у земли живого мира нет: островок поднимаем на том, что тут стоит сейчас.
        self.land.tiles = self.cells.tiles().into();
        self.land.raise_own(&site, cell);
        let raised = core::mem::take(&mut self.land.tiles);
        for (i, &tile) in raised.iter().enumerate() {
            let (x, y) = ((i % WIDTH) as i32, (i / WIDTH) as i32);
            if tile != self.cells.tile(x, y) {
                self.set_tile(x, y, tile);
            }
        }
        if let Some(cradle) = &mut self.cradle {
            cradle.places.push(site);
            cradle.own.push(cell);
        }
    }
}

/// Поставил ли это котик. Деревья и трава растут сами, песок осыпается, вода течёт, а землю и камень считаем, только если под
/// открытым небом тут ничего не было.
fn is_made(tile: Tile, is_open: bool) -> bool {
    match tile {
        Tile::AIR | Tile::WATER | Tile::LAVA | Tile::BEDROCK | Tile::MOSS | Tile::GEL => false,
        Tile::TREE | Tile::FOLIAGE | Tile::LEAVES | Tile::BARK | Tile::RELAY_CORE => false,
        Tile::STONE | Tile::DIRT | Tile::GRASS | Tile::SAND | Tile::SANDSTONE => is_open,
        _ => true,
    }
}
