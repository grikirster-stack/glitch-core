//! Паспорт котика в игре: штамп за прилёт в один из «Наших миров», звёздочка за помощь его соседу, нотка, когда мир запомнил
//! имя котика, и сердечко, когда сосед получил привет. Правила и слова — в ядре (`mur_glitch_core::passport`), карточки со
//! штемпелями — на странице «Наши миры». Он же помнит, какие новости соседей котик уже знает: об остальных приходят открытки.
use crate::{scene::Scene, title::our_worlds, worlds, App};
use mur_glitch_core::{
    passport::{arrival, delivered, remembered, thanks, SECTION},
    sound::tune::Name,
    world::{Bulletin, Sister},
};

/// Мир, где котик ещё может заработать звёздочку: штамп есть, а соседу он тут не помогал.
pub(crate) struct Chance {
    world: String,
    title: String,
    /// Сколько блоков хроника уже записала за этим ником. Прежние мог принести и другой котик с таким же.
    gifts: i64,
}

/// Мир, который имени котика ещё не поёт: его имя в файле и название.
pub(crate) struct Silent {
    world: String,
    title: String,
}

impl App {
    /// Котик в чужом мире. Если это один из «Наших» и котик тут впервые — в паспорте новый штамп.
    pub(super) fn stamp_passport(&mut self) {
        let Some(scene) = &mut self.scene else {
            return;
        };
        let worlds = our_worlds(&self.worlds);
        let id = scene.world().pack_id();
        let Some((world, title)) = worlds.iter().find(|(world, _)| Some(&**world) == id) else {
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
        self.silent = (!passport.has_note(world)).then(|| Silent {
            world: world.clone(),
            title: title.clone(),
        });
        if is_new {
            self.keep_passport();
        }
    }

    /// Мир запомнил имя котика и поёт его — на штампе нотка.
    pub(super) fn hear_own_name(&mut self, scene: &mut Scene) {
        let sings = |_: &mut Silent| scene.world().sings_me();
        let Some(Silent { world, title }) = self.silent.take_if(sings) else {
            return;
        };
        if self.profile.passport.sing(&world, worlds::unix_now()) {
            scene.celebrate(&remembered(&title));
            self.keep_passport();
        }
    }

    /// Имена миров, которые поют котика. Он напевает их в меню вместе со своими.
    pub(super) fn singing_worlds(&self) -> Vec<Name> {
        let worlds = our_worlds(&self.worlds).into_iter();
        let sung = worlds.filter(|(world, _)| self.profile.passport.has_note(world));
        sung.flat_map(|(_, title)| Name::called(&title)).collect()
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

    /// Чей привет котик везёт и кто его получил, решает мир, а помнит паспорт: в следующий мир он приедет с котиком.
    pub(super) fn follow_greetings(&mut self, scene: &mut Scene) {
        if !scene.is_visiting() {
            return;
        }
        let passport = &mut self.profile.passport;
        let (fresh, is_changed) = passport.follow(scene.world().greets(), worlds::unix_now());
        if !is_changed {
            return;
        }
        let worlds = our_worlds(&self.worlds);
        for (_, title) in worlds.iter().filter(|(world, _)| fresh.contains(world)) {
            let have = worlds.iter().filter(|(world, _)| passport.has_heart(world));
            scene.celebrate(&delivered(title, have.count(), worlds.len()));
        }
        self.keep_passport();
    }

    /// Что нового у соседа, у которого котик гостит: он видит это сам, и открытки об этом не будет.
    pub(super) fn follow_news(&mut self, scene: &Scene) {
        let world = scene.world();
        let Some(id) = world.pack_id().filter(|_| scene.is_visiting()) else {
            return;
        };
        if self.profile.passport.see(id, &world.bulletin()) {
            self.keep_passport();
        }
    }

    /// Кто сейчас в «Наших мирах» и что там нового. У доски котолёта игра спрашивает часто, а дома поглядывает сама: не пришла ли
    /// открытка. О том, что котик уже видел, ни доска, ни открытка не говорят.
    pub(super) fn ask_worlds(&mut self, ms: u32) {
        let Some(scene) = self.scene.as_mut().filter(|_| self.profile.knows_rules) else {
            return;
        };
        if let Some((world, news)) = scene.take_told() {
            self.profile.passport.tell(world.as_str(), &news);
            return self.keep_passport();
        }
        let is_near = scene.looks_for_worlds();
        if is_near || scene.awaits_card() {
            let worlds = self.visits.advance(ms, is_near, &self.worlds);
            worlds
                .into_iter()
                .for_each(|worlds| self.hear_worlds(worlds));
        }
    }

    /// Вот что известно о «Наших мирах» сейчас.
    pub(crate) fn hear_worlds(&mut self, mut worlds: Vec<Sister>) {
        let Some(scene) = &mut self.scene else {
            return;
        };
        let passport = &self.profile.passport;
        let mut cards = worlds.iter();
        let card = cards.find(|world| passport.awaits_card(world.id.as_str(), &world.news));
        if let Some(card) = card.filter(|_| scene.awaits_card() && self.visits.brings_card()) {
            scene.expect_card(card.clone());
        }
        for world in &mut worlds {
            if !passport.is_news(world.id.as_str(), &world.news) {
                world.news = Bulletin::default();
            }
        }
        scene.meet_worlds(worlds);
    }

    /// Не записался — штамп останется до конца игры, а в следующий прилёт его поставят снова.
    fn keep_passport(&self) {
        for (key, value) in self.profile.passport.fields() {
            let _ = worlds::set(&self.worlds, SECTION, key, value);
        }
    }
}
