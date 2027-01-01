//! Паспорт котика в игре: штамп за прилёт в один из «Наших миров» и звёздочка за помощь его соседу. Правила и слова — в
//! ядре (`mur_glitch_core::passport`), карточки со штемпелями — на странице «Наши миры».
use crate::{scene::Scene, title::our_worlds, worlds, App};
use mur_glitch_core::passport::{arrival, thanks, SECTION};

/// Мир, где котик ещё может заработать звёздочку: штамп есть, а соседу он тут не помогал.
pub(crate) struct Chance {
    world: String,
    title: String,
    /// Сколько блоков хроника уже записала за этим ником. Прежние мог принести и другой котик с таким же.
    gifts: i64,
}

impl App {
    /// Котик в чужом мире. Если это один из «Наших» и котик тут впервые — в паспорте новый штамп.
    pub(super) fn stamp_passport(&mut self) {
        let Some(scene) = &mut self.scene else {
            return;
        };
        let worlds = our_worlds(&self.worlds);
        let id = scene.world().pack_id();
        let Some((world, title)) = worlds.iter().find(|(world, _)| Some(world) == id.as_ref())
        else {
            return;
        };
        let passport = &mut self.profile.passport;
        let is_new = passport.stamp(world, worlds::unix_now());
        if is_new {
            let have = passport.count(worlds.iter().map(|(world, _)| world.as_str()));
            scene.celebrate(&arrival(title, have, worlds.len()));
        }
        if !passport.has_star(world) {
            self.chance = Some(Chance {
                world: world.clone(),
                title: title.clone(),
                gifts: scene.world().gifts_to_keeper(),
            });
        }
        if is_new {
            self.keep_passport();
        }
    }

    /// Хроника мира записала помощь соседу — на штампе звёздочка.
    pub(super) fn thank_helper(&mut self, scene: &mut Scene) {
        let Some(chance) = &mut self.chance else {
            return;
        };
        let gifts = scene.world().gifts_to_keeper();
        if gifts <= chance.gifts {
            // Забрал своё назад — это не помощь, и считать её сначала.
            chance.gifts = gifts;
            return;
        }
        let Chance { world, title, .. } = self.chance.take().unwrap();
        if self.profile.passport.help(&world, worlds::unix_now()) {
            scene.celebrate(&thanks(&title));
            self.keep_passport();
        }
    }

    /// Не записался — штамп останется до конца игры, а в следующий прилёт его поставят снова.
    fn keep_passport(&self) {
        for (key, value) in self.profile.passport.fields() {
            let _ = worlds::set(&self.worlds, SECTION, key, value);
        }
    }
}
