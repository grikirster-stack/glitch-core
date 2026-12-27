//! Зелья котла (ADR-029): котик пьёт их из лапы и на полминуты становится зверем, а второе зелье
//! достаётся телу или голове (`_drink_potion`, `_drink_mix`, `mix_in` и `_prank_tick` из
//! scripts/entities/player.gd). Облитый из склянки заколдован, и лечит его «Расколдунчик». Как зверь
//! ходит — в [`crate::hero`], а здесь ещё и его чутьё: крот чует руду, ящерица — кости, белка — шишки
//! и грибы.

pub mod words;

use super::{power::ORES, GameWorld, Plant, STEP};
use crate::{
    body::cell_of,
    catalog::{balance::*, Form, Item, Tile},
    godot::Variant,
    hero::{Ending, Shape, Voice},
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{Cell, PlantKind},
};
use alloc::{string::String, vec::Vec};

/// Искорки вспыхивают над столькими находками, а не над каждой.
const SPARKS: usize = 4;

/// Звери по номерам, под которыми их знает файл мира (`PotionMix`): в каком поле срок и в каком —
/// что срок вышел, а котиком пока не стать.
const BEASTS: [(Form, &str, Option<&str>); 8] = [
    (Form::Mouse, "mouse", Some("mouse_tight")),
    (Form::Salamander, "fire", Some("fire_hot")),
    (Form::Penguin, "ice", Some("ice_wet")),
    (Form::Mole, "mole", None),
    (Form::Snail, "snail", None),
    (Form::Ball, "ball", None),
    (Form::Squirrel, "squirrel", None),
    (Form::Lizard, "sand", Some("sand_in")),
];
/// Из чего делают «Расколдунчик» (`PotionMix.CURES`).
const CURES: [Item; 4] = [Item::CLAY, Item::STONE, Item::SAND, Item::SNOW];

/// Кем был котик, когда мир записали.
pub(super) fn read(saved: &Variant) -> Shape {
    let is_cursed = saved.flag("prank", false);
    let most = if is_cursed { PRANK_TIME } else { POTION_TIME };
    let body = BEASTS.iter().find_map(|&(form, key, stuck)| {
        let left = saved.float(key, 0.0).clamp(0.0, most);
        let waits = stuck.is_some_and(|key| saved.flag(key, false));
        (left > 0.0 || waits).then_some((form, left))
    });
    let Some((body, left)) = body else {
        return Shape::default();
    };
    let head = usize::try_from(saved.int("mix", 0) - 1).ok();
    let head = head.and_then(|number| BEASTS.get(number)).map(|row| row.0);
    let cure = CURES
        .iter()
        .find(|item| i64::from(item.0) == saved.int("cure", 0));
    let curse = is_cursed.then(|| cure.copied().unwrap_or(Item::STONE));
    Shape::restore(body, head, left, curse)
}

/// То, что прочтёт [`read`].
pub(super) fn save(shape: &Shape, file: &mut Variant) {
    for (form, key, stuck) in BEASTS {
        let is_it = shape.body == Some(form);
        file.set(key, if is_it { shape.left } else { 0.0 });
        if let Some(key) = stuck {
            file.set(key, is_it && shape.left <= 0.0);
        }
    }
    let number = |head| BEASTS.iter().position(|row| row.0 == head);
    let head = shape
        .head
        .and_then(number)
        .map_or(0, |number| number as i64 + 1);
    file.set("mix", head);
    file.set("prank", shape.curse.is_some());
    file.set("cure", i64::from(shape.curse.unwrap_or(Item::NONE).0));
}

/// Что вышло с зельем на последнем шаге.
#[derive(Clone, Debug, Eq, PartialEq, State)]
pub enum Potion {
    /// Выпил и стал этим зверем.
    Drunk(Form),
    /// Второе зелье смешалось с первым: чьё теперь тело и чья голова.
    Mixed { body: Form, head: Form },
    /// Это зелье на нём уже действует.
    Same(Form),
    /// Смешать здесь нельзя: котику тесно или кругом лава.
    Tight(Form),
    /// Перо с этим зельем не смешать.
    Feather(Form),
    /// Снова котик.
    Over(Form),
    /// Срок вышел, но зверем он ещё побудет: [`Ending::Stuck`].
    Stuck(Form),
    /// Сколько клеток с рудой, костями или мест с едой зверь нашёл за это зелье.
    Found(Form, u32),
    /// Над этой клеткой вспыхнули искорки: зверь её только что учуял.
    Smelled(Form, Cell),
    /// Брызги склянки его заколдовали: кем он стал и как зовут того, кто её бросил. Пусто — неизвестно.
    Pranked {
        body: Form,
        head: Option<Form>,
        by: String,
    },
    /// «Расколдунчик» ему сделают из этой породы.
    Cursed(Item),
    /// Съел его — чары рассеялись.
    Cured,
    /// Посреди лавы его не съесть: она не жжётся, только пока у котика чужая голова.
    CureWaits,
}

/// Когда зверь снова принюхается и сколько он уже нашёл.
#[derive(Clone, Copy, Debug, Default, State)]
struct Scent {
    wait: f64,
    found: u32,
}

/// Чутьё зверей.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Nose {
    mole: Scent,
    lizard: Scent,
    squirrel: Scent,
    /// Растения, которые белка за это зелье уже замечала, и те, что видит сейчас, ближние первыми.
    known: Vec<usize>,
    seen: Vec<usize>,
}

impl Nose {
    fn scent(&mut self, form: Form) -> Option<&mut Scent> {
        match form {
            Form::Mole => Some(&mut self.mole),
            Form::Lizard => Some(&mut self.lizard),
            Form::Squirrel => Some(&mut self.squirrel),
            _ => None,
        }
    }
}

/// Кем станет котик с таким телом и такой головой от второго зелья (`PotionMix.ways`). Оно достаётся
/// телу или голове, а знакомое меняет их местами. Пусто — это зелье уже действует.
pub(super) fn ways(body: Form, head: Option<Form>, kind: Form) -> Vec<(Form, Form)> {
    match head {
        None if kind == body => Vec::new(),
        None => [(body, kind), (kind, body)].into(),
        Some(head) if kind == body || kind == head => [(head, body)].into(),
        Some(head) => [(body, kind), (kind, head)].into(),
    }
}

/// Номер вида в `PotionMix`, ноль — никакого.
pub(super) fn number_of(form: Option<Form>) -> f64 {
    let place = BEASTS.iter().position(|row| Some(row.0) == form);
    place.map_or(0.0, |place| place as f64 + 1.0)
}

/// Как громко и каким тоном мяукает смесь: тирекс — басом.
pub(super) fn meow(is_trex: bool) -> (f64, f64) {
    if is_trex {
        (-3.0, 0.5)
    } else {
        (-8.0, 1.7)
    }
}

/// Растение, на котором белка замечает еду (`Player.SQUIRREL_FOOD`).
fn food(kind: PlantKind) -> Option<Item> {
    match kind {
        PlantKind::Spruce => Some(Item::SEED_SPRUCE),
        PlantKind::Boletus | PlantKind::Mushroom => Some(Item::MUSHROOM),
        _ => None,
    }
}

impl GameWorld {
    /// Начало шага: зелье действует ещё немного, а зверь принюхивается.
    pub(super) fn hold_potion(&mut self) {
        let shape = self.hero.shape;
        let Some(body) = shape.body.filter(|_| !self.hero.is_dead()) else {
            return;
        };
        let is_ending = shape.left > 0.0 && shape.left < MIX_LAVA_HOLD;
        let has_fire = shape.head == Some(Form::Salamander);
        if is_ending && has_fire && self.hero.touches_lava(&self.space()) {
            // Посреди лавы чужая голова ждёт берега: котик сам очутился бы в ней.
            self.turn_beast(body, MIX_LAVA_HOLD);
        }
        self.sniff(body);
        let mut hero = self.hero;
        let ending = hero.hold_shape(&self.space(), self, &self.traits, STEP);
        self.hero = hero;
        self.note_ending(ending);
        if self.hero.shape.left > 0.0 {
            if let Some(head) = self.hero.shape.head {
                self.sniff(head);
            }
        }
        self.settle_beast();
    }

    /// Рассказать, чем кончилось зелье и сколько зверь за него нашёл.
    fn note_ending(&mut self, ending: Option<Ending>) {
        match ending {
            None => {}
            Some(Ending::Stuck(form)) => self.potions.push(Potion::Stuck(form)),
            Some(Ending::Cat(form)) => {
                self.hear(Sound::Place, -12.0, 0.8);
                self.potions.push(Potion::Over(form));
                let found = self.nose.scent(form).map_or(0, |scent| scent.found);
                if found > 0 {
                    self.potions.push(Potion::Found(form, found));
                }
            }
        }
    }

    /// Погиб или попал в редактор — и сразу снова котик.
    pub(super) fn end_potion(&mut self) {
        if self.hero.shape.body.is_some() {
            self.hero.reset_shape();
            self.settle_beast();
        }
    }

    /// Кончилось тело — кончается и чужая голова, а с белкой гаснут её метки.
    fn settle_beast(&mut self) {
        self.hero.lose_head(&self.traits);
        let shape = self.hero.shape;
        if ![shape.body, shape.head].contains(&Some(Form::Squirrel)) {
            self.nose.seen.clear();
        }
    }

    /// Стать этим зверем на столько секунд. Принюхается он сразу.
    fn turn_beast(&mut self, form: Form, seconds: f64) {
        let is_new = !self.hero.is(form);
        if let Some(scent) = self.nose.scent(form) {
            scent.wait = 0.0;
            if is_new {
                scent.found = 0;
            }
        }
        if is_new && form == Form::Squirrel {
            self.nose.known.clear();
        }
        if self.hero.turn_into(form, seconds, &self.traits) {
            self.ear.hear_wings(false);
        }
    }

    /// Выпить зелье из лапы.
    pub(super) fn drink(&mut self, form: Form) {
        if self.hero.is_bird() {
            return;
        }
        if self.hero.shape.body.is_some() {
            self.blend(form);
        } else {
            self.brew_up(form);
        }
        self.remount();
    }

    /// Пингвин на снегу тут же ложится на пузо, а кто им быть перестал — встаёт.
    fn remount(&mut self) {
        let mut hero = self.hero;
        let gear = hero.rides_on(self.bag.selected_stack().item.ski_gear());
        hero.gear = hero.mount(&self.space(), gear);
        self.hero = hero;
    }

    /// Котик становится зверем.
    fn brew_up(&mut self, form: Form) {
        self.spend_placed();
        self.turn_beast(form, POTION_TIME);
        let (sound, volume, pitch) = match form {
            Form::Bird => return,
            Form::Mouse => (Sound::CatMeow, -8.0, 2.4),
            Form::Salamander => (Sound::FireworkWhoosh, -8.0, 0.7),
            Form::Penguin => (Sound::SkiSwish, -6.0, 0.8),
            Form::Mole => (Sound::Mine, -6.0, 0.7),
            Form::Snail => (Sound::Place, -8.0, 1.6),
            Form::Ball => (Sound::Boing, -6.0, 1.3),
            Form::Squirrel => (Sound::Pickup, -6.0, 1.4),
            Form::Lizard => (Sound::Mine, -6.0, 1.3),
        };
        self.hear(sound, volume, pitch);
        self.potions.push(Potion::Drunk(form));
    }

    /// Второе зелье поверх первого.
    fn blend(&mut self, kind: Form) {
        let shape = self.hero.shape;
        let Some(was) = shape.body else { return };
        if ways(was, shape.head, kind).is_empty() {
            self.potions.push(Potion::Same(kind));
            return;
        }
        let is_cursed = shape.curse.is_some();
        let seconds = if is_cursed { PRANK_TIME } else { POTION_TIME };
        let Some((body, head)) = self.mix_in(kind, seconds) else {
            self.potions.push(Potion::Tight(kind));
            return;
        };
        self.spend_placed();
        self.hear_blend();
        self.potions.push(Potion::Mixed { body, head });
    }

    /// Второе зелье достаётся телу или голове, как решит случай (`Player.mix_in`). `None` — такое на
    /// нём уже действует, или здесь негде.
    fn mix_in(&mut self, kind: Form, seconds: f64) -> Option<(Form, Form)> {
        let shape = self.hero.shape;
        let was = shape.body?;
        let (fits, burns) = {
            let space = self.space();
            (
                self.hero.fits_as_cat(&space),
                self.hero.touches_lava(&space),
            )
        };
        // Новое тело — только где есть место, а в лаве одна из половин обязана быть саламандрой.
        let can = |&(body, head): &(Form, Form)| {
            let is_fire = [body, head].contains(&Form::Salamander);
            (body == was || fits) && (!burns || is_fire)
        };
        let ways = ways(was, shape.head, kind);
        let ways: Vec<_> = ways.into_iter().filter(can).collect();
        let pick = match self.mix_pick {
            _ if ways.is_empty() => return None,
            Some(pick) => pick.min(ways.len() - 1),
            None => self.rng.pick(ways.len()),
        };
        let (body, head) = ways[pick];
        if body != was {
            self.hero.reset_shape();
            self.nose.seen.clear();
        }
        if head == Form::Squirrel && shape.head != Some(head) {
            self.nose.known.clear();
            self.nose.squirrel.wait = 0.0;
        }
        self.hero.shape.head = Some(head);
        self.turn_beast(body, seconds);
        if body != was {
            // Улитка на стене или мячик в прыжке сменили тело — сядут мягко.
            self.hero.soften_landing();
        }
        self.settle_beast();
        Some((body, head))
    }

    /// Смесь слышно: тирекс рычит басом, остальные мяукают чужим голосом.
    fn hear_blend(&mut self) {
        let is_trex = self.hero.voice() == Some(Voice::Roar);
        if is_trex {
            self.hero.open_mouth(Voice::Roar);
        }
        let (volume, pitch) = meow(is_trex);
        self.hear(Sound::CatMeow, volume, pitch);
    }

    // ------------------------------------------------------------------ РОЗЫГРЫШ

    /// Брызги склянки задели котика: он заколдован, пока не съест «Расколдунчик» или не выйдет срок
    /// (`Player.splashed`). Птичку, спящего, едущего и гостя они не берут. `by` — как зовут того, кто
    /// её бросил. `false` — ничего не вышло.
    pub fn douse(&mut self, form: Form, by: &str) -> bool {
        let hero = &self.hero;
        let is_away = hero.nap.is_some() || hero.ride.is_some() || hero.indoors;
        if is_away || hero.is_dead() || hero.is_bird() {
            return false;
        }
        let is_fresh = hero.shape.curse.is_none();
        let (body, head) = if hero.shape.body.is_none() {
            self.turn_beast(form, PRANK_TIME);
            (form, None)
        } else if let Some((body, head)) = self.mix_in(form, PRANK_TIME) {
            self.hear_blend();
            (body, Some(head))
        } else {
            return false;
        };
        let by = by.into();
        self.potions.push(Potion::Pranked { body, head, by });
        if is_fresh {
            let choices = self.cure_choices();
            let cure = choices[self.rng.pick(choices.len())];
            self.hero.shape.curse = Some(cure);
            self.potions.push(Potion::Cursed(cure));
        }
        self.remount();
        true
    }

    /// Из чего заколдованному сделать «Расколдунчик» (`Player._pick_cure`): порода, которая лежит рядом
    /// и которой в рюкзаке не хватает, — сбегать и накопать. Нет такой — любая рядом, нет и её — та, что
    /// уже есть, а то и камень.
    pub fn cure_choices(&self) -> Vec<Item> {
        let (x, y) = cell_of(self.hero.position);
        let mut found = [0; CURES.len()];
        for y in y - CURE_REACH..=y + CURE_REACH {
            for x in x - CURE_REACH..=x + CURE_REACH {
                let item = self.catalog.drop(self.space().tile(x, y));
                let Some(cure) = CURES.iter().position(|&cure| cure == item) else {
                    continue;
                };
                if self.is_uncovered(Cell { x, y }) && !self.land.is_protected(x, y) {
                    found[cure] += 1;
                }
            }
        }
        let has = |item: &Item| self.bag.count_of(*item) >= CURE_PARTS as u32;
        let near = CURES.into_iter().zip(found);
        let near = near.filter(|&(_, count)| count >= CURE_PARTS);
        let near: Vec<Item> = near.map(|(item, _)| item).collect();
        let lacking = near.iter().copied().filter(|item| !has(item)).collect();
        let bagged = CURES.into_iter().filter(has).collect();
        let mut groups = [lacking, near, bagged].into_iter();
        let some = groups.find(|group: &Vec<Item>| !group.is_empty());
        some.unwrap_or_else(|| [Item::STONE].into())
    }

    /// Съесть «Расколдунчик»: чары спадают сразу, даже если котик сыт.
    pub(super) fn eat_cure(&mut self) {
        let by_head = self.hero.is_fireproof() && !self.hero.is(Form::Salamander);
        if by_head && self.hero.touches_lava(&self.space()) {
            // Без чужой головы котик очутился бы в лаве.
            self.potions.push(Potion::CureWaits);
            return;
        }
        self.bag.spend_held();
        self.hear(Sound::Pickup, -6.0, 1.5);
        self.potions.push(Potion::Cured);
        let mut hero = self.hero;
        let ending = hero.end_shape(&self.space(), self, &self.traits);
        self.hero = hero;
        self.note_ending(ending);
        self.settle_beast();
        self.remount();
    }

    // ------------------------------------------------------------------ ЧУТЬЁ

    fn sniff(&mut self, form: Form) {
        let period = match form {
            Form::Mole => MOLE_SENSE_PERIOD,
            Form::Lizard => LIZARD_SENSE_PERIOD,
            _ => SQUIRREL_SENSE_PERIOD,
        };
        let Some(scent) = self.nose.scent(form) else {
            return;
        };
        scent.wait -= STEP;
        if scent.wait > 0.0 {
            return;
        }
        scent.wait = period;
        // В комнате у него своя карта, а мира под ней не чует.
        let (cells, pitch) = match form {
            _ if self.hero.indoors => (Vec::new(), 1.0),
            Form::Mole => (self.smell_rock(&ORES, MOLE_SENSE_RADIUS), 1.6),
            Form::Lizard => (self.smell_rock(&[Tile::FOSSIL], LIZARD_SENSE_RADIUS), 1.2),
            _ => (self.spot_food(), 1.8),
        };
        if cells.is_empty() {
            return;
        }
        if let Some(scent) = self.nose.scent(form) {
            scent.found += cells.len() as u32;
        }
        self.hear(Sound::Pickup, -14.0, pitch);
        let sparks = cells.into_iter().take(SPARKS);
        self.potions
            .extend(sparks.map(|cell| Potion::Smelled(form, cell)));
    }

    /// Клетки такой породы в круге проступают в тумане. Камень вокруг них остаётся тёмным.
    fn smell_rock(&mut self, rock: &[Tile], radius: i32) -> Vec<Cell> {
        let (x, y) = cell_of(self.hero.position);
        let mut found = Vec::new();
        for dy in -radius..=radius {
            for dx in -radius..=radius {
                let cell = Cell {
                    x: x + dx,
                    y: y + dy,
                };
                let is_near = dx * dx + dy * dy <= radius * radius + radius;
                let is_rock = rock.contains(&self.space().tile(cell.x, cell.y));
                if is_near && is_rock && self.uncover(cell) {
                    found.push(cell);
                }
            }
        }
        found
    }

    /// Ели с шишками и грибы, которые белка видит дальше края экрана. Возвращает новые за это зелье.
    fn spot_food(&mut self) -> Vec<Cell> {
        let (at, seconds) = (self.hero.position, self.clock.seconds);
        let reach = f64::from(SQUIRREL_SENSE_RADIUS * 16);
        let mut near: Vec<(f64, usize)> = Vec::new();
        for (number, plant) in self.plants.iter().enumerate() {
            let is_ripe = plant.is_grown(seconds) && plant.fruit > 0;
            let far = plant.root.distance_to(at);
            if food(plant.kind).is_some() && is_ripe && far <= reach {
                near.push((far, number));
            }
        }
        let mut fresh = Vec::new();
        for &(_, number) in &near {
            if !self.nose.known.contains(&number) {
                self.nose.known.push(number);
                let (x, y) = cell_of(self.mark_over(number, &self.plants[number]));
                fresh.push(Cell { x, y });
            }
        }
        near.sort_by(|(a, _), (b, _)| a.total_cmp(b));
        self.nose.seen = near.into_iter().map(|(_, number)| number).collect();
        fresh
    }

    /// Где над растением висит метка белки: над макушкой, а у гигантского гриба — у ножки, там растут
    /// грибочки.
    fn mark_over(&self, number: usize, plant: &Plant) -> Vec2 {
        if plant.kind == PlantKind::Mushroom {
            return plant.root.offset(0.0, -26.0);
        }
        let top = plant.top(number, self.land.biome, self.clock.seconds);
        Vec2::new(plant.root.x(), top - 8.0)
    }

    /// Что белка замечает сейчас, ближнее первым: место метки и чья еда.
    pub fn squirrel_marks(&self) -> impl Iterator<Item = (Vec2, Item)> + '_ {
        self.nose.seen.iter().filter_map(|&number| {
            let plant = &self.plants[number];
            Some((self.mark_over(number, plant), food(plant.kind)?))
        })
    }

    /// Какой исход смеси взять вместо случайного (`Player.mix_pick`): этим сверяют её с Godot.
    pub fn rig_mix(&mut self, way: Option<usize>) {
        self.mix_pick = way;
    }

    /// Зверь и его чутьё в числах, для сверки.
    pub fn potion_numbers(&self) -> Vec<f64> {
        let shape = &self.hero.shape;
        let mut out: Vec<f64> = [number_of(shape.body), number_of(shape.head)].into();
        out.extend(self.hero.beast_numbers());
        let Nose {
            mole,
            lizard,
            squirrel,
            ..
        } = &self.nose;
        for scent in [mole, lizard, squirrel] {
            out.extend([scent.wait, scent.found.into()]);
        }
        out.extend(self.nose.seen.iter().map(|&number| number as f64));
        out
    }
}
