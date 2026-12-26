//! «Играть на этой карте» (`Creative.play_map`, ADR-011).
use super::{Error, GameWorld, LegacySave, Player, Variant, START_TIME};

/// Почему не получилось начать игру на копии карты.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PlayMapError {
    NotWorkshop,
    Save(Error),
}

impl GameWorld {
    /// Начать обычную игру на копии мастерской. Имя и слот выбирает клиент.
    pub fn play_map(&self, player: Player) -> Result<Self, PlayMapError> {
        if !self.is_workshop() {
            return Err(PlayMapError::NotWorkshop);
        }

        // Сутки начинаются заново, но возраст мира, построек и растений остаётся.
        let mut data = self.save();
        data.set_or_drop("title", None::<&str>);
        let mut game = data.take("game");
        game.set("creative", false);
        game.set("handmade", true);
        game.set("clock_mode", 0);
        game.set("day_number", 1);
        game.set("time_of_day", START_TIME);
        game.set("nights_survived", 0);
        game.set("wave", 0);
        game.set_or_drop("editor", None::<Variant>);
        data.set("game", game);

        // Остаются положение и история находок. Без этих полей загрузка даст пустой
        // рюкзак и полное здоровье с учётом навыков. Полёт в файл не попадает.
        let mut hero = data.take("player");
        for key in ["inv", "selected", "hp"] {
            hero.set_or_drop(key, None::<Variant>);
        }
        data.set("player", hero);
        let mut world = Self::open(LegacySave { data }, player).map_err(PlayMapError::Save)?;
        world.tires = self.tires;
        world.give_starter_items();

        // Threat.reset оставляет счёт стай и ГСЧ. В остатке раздела мог лежать налёт.
        world.night = world.night.forget();
        world.threat.spawned = 0;
        let mut raid = Variant::Nil;
        raid.set("raid_entrance", Variant::Vector2i([-1, -1]));
        raid.set("raid_section", Variant::Vector2i([-1, -1]));
        raid.set("raid_unit", Variant::Dictionary(Default::default()));
        raid.set("last_raid_day", 0);
        raid.set("raid_side", "");
        raid.set("raid_section_t", 0.0);
        world.rest.set("threat", raid);
        Ok(world)
    }
}
