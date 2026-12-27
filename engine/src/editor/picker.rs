//! Пипетка и быстрый ряд мастерской (MapEditor).

use super::palette::{Brush, Palette, Tools};
use crate::{
    catalog::{Item, Tile},
    godot::Variant,
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
    worldgen::Cell,
};

impl GameWorld {
    /// Сверху вниз: метка старта, постройка, блок и фон. Недоступная
    /// постройка останавливает пипетку, даже если под ней есть фон.
    pub fn pipette(&self, cell: Cell, palette: &Palette) -> Result<Option<Brush>, &'static str> {
        let Cell { x, y } = cell;
        if !(0..WIDTH as i32).contains(&x) || !(0..HEIGHT as i32).contains(&y) {
            return Ok(None);
        }
        let start = self.rest.get("world").and_then(|w| w.get("start_cell"));
        if start == Some(&Variant::Vector2i([x, y])) {
            return Ok(Some(Brush::Start));
        }
        if let Some(i) = self.building_at(cell) {
            let brush = self.buildings[i].kind.item().map(Brush::Item);
            return brush
                .filter(|&b| palette.valid(b))
                .map(Some)
                .ok_or("Такую постройку ставит только мир — в палитре её нет.");
        }
        let tile = match Tile(self.cells.tile(x, y)) {
            Tile::DOOR_OPEN => Tile::DOOR,
            Tile::LIGHT_DOOR_OPEN => Tile::LIGHT_DOOR,
            Tile::AIRLOCK_OPEN => Tile::AIRLOCK,
            tile => tile,
        };
        if tile != Tile::AIR {
            return Ok(Some(Brush::Tile(tile)));
        }
        let item = match self.backs[y as usize * WIDTH + x as usize] {
            0 => return Ok(None),
            2 => Item::PLANK_WALL,
            3 => Item::BARK_HOLLOW,
            _ => Item::SHEATH,
        };
        Ok(Some(Brush::Item(item)))
    }

    pub fn open_editor_tools(&self, palette: &Palette) -> Tools {
        let editor = self.rest.get("game").and_then(|game| game.get("editor"));
        Tools::open(palette, editor.unwrap_or(&Variant::Nil))
    }

    pub fn save_editor_tools(&mut self, tools: &Tools, palette: &Palette) {
        if !self.is_workshop() {
            return;
        }
        let mut game = self.rest.take("game");
        let mut editor = game.take("editor");
        let old = editor.take("quick");
        tools.write(&mut editor);
        // Альбом принадлежит профилю. Если здесь наброска нет, оставляем его
        // запись на прежнем месте до явной замены кистью.
        if let (Variant::Array(old), Some(Variant::Array(quick))) = (old, editor.get_mut("quick")) {
            for (i, (pair, slot)) in old.into_iter().zip(quick).enumerate() {
                if tools.quick()[i].is_none() && missing_sketch(&pair, palette) {
                    *slot = pair;
                }
            }
        }
        game.set("editor", editor);
        self.rest.set("game", game);
    }
}

fn missing_sketch(pair: &Variant, palette: &Palette) -> bool {
    let Some([kind, id, ..]) = pair.as_array() else {
        return false;
    };
    kind.as_str() == Some("sketch")
        && id
            .as_int()
            .is_some_and(|id| id > 0 && !palette.valid(Brush::Sketch(id)))
}
