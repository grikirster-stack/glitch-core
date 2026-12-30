//! Ратуша Города котиков (scripts/world/city_board.gd, docs/adr/0028-city-board.md). Каждую смену на
//! доске в её зале новая просьба: городскому мастеру нужно то, что растёт и копается в Городе, а казна
//! даёт взамен то, что в городе делают. Прочитать — у доски, сдать — у стола с печатью. Вечером того же
//! дня над ратушей салют. А на карнизе её башни, куда можно только прилететь, спрятаны рыбки.

use super::{clock::STEP, work::Tone, Firework, GameWorld};
use crate::{
    catalog::Item,
    daily::Goal,
    godot::Variant,
    houses::LEDGE_RISE,
    inventory::Stack,
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{house::Kind, Lot},
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

/// Поручение города на сегодня.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Errand {
    plea: &'static str,
    /// Что и сколько принести к столу с печатью и что за это дадут.
    pub ask: (Item, u32),
    pub give: (Item, u32),
    /// Сегодня его уже выполнили.
    pub is_done: bool,
}

const fn errand(plea: &'static str, ask: (Item, u32), give: (Item, u32)) -> Errand {
    Errand {
        plea,
        ask,
        give,
        is_done: false,
    }
}

impl Errand {
    /// Поручение мира с таким сидом в эту смену. Круг у каждого мира начинается со своего места.
    pub fn of(seed: i64, day: i64) -> Self {
        let all = ERRANDS.len() as i64;
        let turn = (seed % all).abs() + day - 1;
        ERRANDS[turn.rem_euclid(all) as usize]
    }
}

/// Поручения по кругу.
const ERRANDS: [Errand; 8] = [
    errand(
        "Фонарщику нужен уголь: фонари в переулках гаснут.",
        (Item::COAL, 9),
        (Item::LAMP, 2),
    ),
    errand(
        "Пекарю нужны колоски: мука кончается.",
        (Item::WHEAT, 10),
        (Item::PIE, 1),
    ),
    errand(
        "Садовнику нужны цветы: сквер готовят к празднику.",
        (Item::FLOWER, 8),
        (Item::FIREWORK, 6),
    ),
    errand(
        "Часовщику нужна медь: шестерёнки часов стёрлись.",
        (Item::COPPER_INGOT, 4),
        (Item::LAMP, 2),
    ),
    errand(
        "Плотнику нужны брёвна: он чинит скамейки на площади.",
        (Item::LOG, 11),
        (Item::PIE, 1),
    ),
    errand(
        "Стекольщику нужно стекло: в ратуше треснуло окно.",
        (Item::GLASS, 9),
        (Item::LAMP, 2),
    ),
    errand(
        "Кондитеру нужны вишни: он печёт пироги для горожан.",
        (Item::CHERRY, 8),
        (Item::PIE, 1),
    ),
    errand(
        "Каменщику нужен камень: мостовую размыло дождём.",
        (Item::STONE, 9),
        (Item::FIREWORK, 6),
    ),
];
/// С какого счёта поручений какое звание.
const RANKS: [(i64, &str); 3] = [
    (1, "гость города"),
    (5, "друг города"),
    (15, "почётный горожанин"),
];
/// Ракет в салюте, секунд между ними, на сколько точек над дверью и на сколько в стороны.
const SHOTS: i32 = 7;
const GAP: f64 = 0.3;
const LIFT: f64 = 2.0;
const SPREAD: f64 = 90.0;

/// Что ратуша помнит о поручениях.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct CityHall {
    /// Какое поручение выполнили последним и за какое уже был салют: сид мира и смена.
    done: String,
    saluted: String,
    /// Сколько их выполнено в этом мире.
    count: i64,
    /// Сколько ракет ещё пустить и через сколько секунд следующую.
    shots: i32,
    wait: f64,
}

impl CityHall {
    pub fn read(file: &Variant) -> Self {
        Self {
            done: file.text("city_board_key", "").to_owned(),
            saluted: file.text("city_salute_key", "").to_owned(),
            count: file.int("city_board_done", 0).max(0),
            ..Self::default()
        }
    }

    pub fn save(&self, file: &mut Variant) {
        file.set("city_board_key", self.done.as_str());
        file.set("city_board_done", self.count);
        file.set("city_salute_key", self.saluted.as_str());
    }
}

impl GameWorld {
    fn hall(&self) -> Option<&Lot> {
        let mut lots = self.land.houses.iter();
        lots.find(|lot| lot.house.kind == Kind::Hall)
    }

    /// Поручение этой смены этого мира, как его записывают в файл.
    fn errand_key(&self) -> String {
        format!("{}:{}", self.land.seed, self.clock.day)
    }

    /// Что сегодня просит город. `None` — ратуши тут нет, а в мастерской и в мире сервера на доске одни объявления.
    pub fn errand(&self) -> Option<Errand> {
        let is_plain = !self.is_workshop() && !self.is_hosted();
        self.hall().filter(|_| is_plain)?;
        Some(Errand {
            is_done: self.city.done == self.errand_key(),
            ..Errand::of(self.land.seed, self.clock.day)
        })
    }

    /// «уголь ×9» — что просят, если сегодня ещё не принесли.
    pub(super) fn wanted(&self) -> Option<String> {
        let (item, count) = self.errand().filter(|errand| !errand.is_done)?.ask;
        Some(self.pack_words(item, count))
    }

    /// О поручениях в карточке мира: что просит город и сколько для него уже сделали.
    pub(super) fn city_card(&self) -> Vec<(Tone, String)> {
        if self.errand().is_none() {
            return Vec::new();
        }
        let today = match self.wanted() {
            Some(ask) => {
                let words = format!("Поручение города: {ask} — к столу с печатью в ратуше");
                (Tone::Gold, words)
            }
            None => (Tone::Works, "Поручение города выполнено".into()),
        };
        let count = self.city.count;
        let rank = RANKS.iter().rfind(|(from, _)| *from <= count);
        let done = rank.map(|(_, rank)| {
            let words = format!("Поручений города выполнено: {count} — {rank}");
            (Tone::Works, words)
        });
        [today].into_iter().chain(done).collect()
    }

    /// Листок с поручением на доске.
    pub(super) fn errand_words(&self, errand: Errand) -> String {
        if errand.is_done {
            return "Поручение города выполнено — спасибо! Вечером над ратушей салют. Завтра на доске \
                    будет новое."
                .into();
        }
        let Errand {
            plea, ask, give, ..
        } = errand;
        let [ask, give] = [ask, give].map(|(item, count)| self.pack_words(item, count));
        format!("Поручение города. {plea} Принеси к столу с печатью: {ask}. Взамен — {give}.")
    }

    /// Сдать поручение у стола с печатью. Награда, которой нет места, ляжет за дверь ратуши, `door`.
    pub(super) fn hand_in(&mut self, errand: Errand, door: Vec2) -> String {
        if errand.is_done {
            return "Сегодня город уже получил, что просил. Завтра на доске будет новое поручение."
                .into();
        }
        let (item, need) = errand.ask;
        let have = self.bag.count_of(item);
        if have < need {
            let ask = self.pack_words(item, need);
            return format!(
                "Поручение города — {ask}, а у тебя {have}. Принеси — и поставим печать."
            );
        }
        self.bag.remove(item, need);
        let (gift, count) = errand.give;
        let left = self.bag.add(&self.catalog, Stack::new(gift, count));
        self.city.done = self.errand_key();
        self.city.count += 1;
        self.note_task(Goal::Errand);
        self.hear(Sound::Fanfare, -8.0, 1.0);
        let mut words = format!(
            "Шлёп! Печать ратуши: поручение выполнено. Тебе — {}. Вечером над ратушей будет салют!",
            self.pack_words(gift, count)
        );
        if !left.is_empty() {
            self.drops.toss(left, door);
            words += " Рюкзак полон: награда лежит за дверью ратуши.";
        }
        let rank = RANKS.iter().find(|(from, _)| *from == self.city.count);
        if let Some((_, rank)) = rank {
            words += &format!(" Теперь ты — {rank}!");
        }
        words
    }

    /// Вечером город благодарит за поручение: ракеты взлетают по одной, веером над дверью ратуши.
    pub(super) fn salute_hall(&mut self) {
        let city = &mut self.city;
        if city.shots > 0 {
            city.wait -= STEP;
            if city.wait <= 0.0 {
                city.wait = GAP;
                city.shots -= 1;
                let shot = SHOTS - 1 - city.shots;
                self.fire(shot);
            }
            return;
        }
        // Вечер — это ночь той же смены: и после заката, и под утро, пока не рассвело.
        if city.done.is_empty() || city.saluted == city.done || !self.clock.is_night() {
            return;
        }
        if self.city.done != self.errand_key() || self.hall().is_none() {
            return;
        }
        let city = &mut self.city;
        city.saluted.clone_from(&city.done);
        (city.shots, city.wait) = (SHOTS, 0.0);
        self.tell_all("Салют над ратушей! Город благодарит за выполненное поручение.");
    }

    fn fire(&mut self, shot: i32) {
        let Some(door) = self.hall().map(Lot::door) else {
            self.city.shots = 0;
            return;
        };
        let side = (f64::from(shot) / f64::from(SHOTS - 1) - 0.5) * 2.0;
        let at = door.offset(side * SPREAD, -LIFT);
        let look = self.land.seed + self.clock.day * 7 + i64::from(shot) * 3;
        self.firework(at, look, 0.9 + 0.04 * f64::from(shot % 3));
    }

    /// Ракета салюта взлетает из точки `at`. Сид выбирает цвета и узор (`Game.firework`).
    pub(super) fn firework(&mut self, at: Vec2, look: i64, pitch: f64) {
        let look = Some(look & 0xFF);
        self.fireworks.push(Firework::Salute { at, look });
        self.hear_from(at, Sound::FireworkWhoosh, -6.0, pitch);
    }

    // ------------------------------------------------------------------ БАШНЯ

    /// Карниз башни: его высота, левый и правый край.
    fn spire(&self) -> Option<(f64, f64, f64)> {
        let lot = self.hall()?;
        let wall = lot.house.blocks.iter().find(|block| block.tower)?.area();
        let at = lot.floor();
        let [left, right] = [wall.x, wall.right()].map(|x| at.x() + f64::from(x));
        let top = at.y() + f64::from(wall.y) - LEDGE_RISE;
        Some((top, left - 2.0, right + 2.0))
    }

    fn spire_key(&self) -> String {
        format!("{}_spire", self.land.seed)
    }

    /// На карнизе башни блестит: рыбок ещё никто не нашёл.
    pub fn spire_shines(&self) -> bool {
        self.hall().is_some() && !self.purse.has_found(&self.spire_key())
    }

    /// Котик встал на уступ. Если это карниз башни или шпиль над ним, секретик найден. Мастерская
    /// кошелька не трогает: там он дождётся обычной игры.
    pub(super) fn search_spire(&mut self) {
        let Some((top, left, right)) = self.spire().filter(|_| !self.is_workshop()) else {
            return;
        };
        let (at, size) = (self.hero.position, self.hero.size());
        let (feet, wide) = (at.y() + size.y() * 0.5, size.x());
        let above = feet <= top + 1.0 && (left - wide..=right + wide).contains(&at.x());
        if above && self.purse.find(&self.spire_key()) {
            self.hear(Sound::Pickup, -6.0, 1.6);
            self.said
                .push("Секретик! На башне ратуши спрятаны рыбки: +2".into());
        }
    }
}
