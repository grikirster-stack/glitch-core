//! Пока котика не было (docs/come-back.md): мир растёт и без игрока (scripts/core/away.gd). Закрыл игру,
//! вернулся — деревья подросли, плоды созрели, в бочках набралась вода, в озёрах прибавилось рыбы, в шахты
//! возвращается руда, ростки света выросли под горелками, а котики отработали свои смены.
//!
//! Ничего не вянет и не пропадает, тени не приходят, время суток и счёт смен стоят. Сколько длился отдых,
//! говорит тот, кто открыл мир: столько секунд прошло с записи файла.

mod ahead;
mod light;
mod words;

pub use light::Blooms;
pub(super) use words::news;
pub use words::News;

use super::{
    index, inside,
    plant::{Plant, GROWN},
    work::{Paper, Yield, TURN},
    GameWorld,
};
use crate::{
    catalog::{
        balance::{AWAY_MAX_DAYS, AWAY_MIN, DAY_LENGTH, NIGHT_END, NIGHT_START},
        Item,
    },
    math::floor,
};
use alloc::{collections::BTreeMap, vec::Vec};
use light::Garden;

/// Светлая часть смены, секунд.
const LIGHT: f64 = DAY_LENGTH * (NIGHT_START - NIGHT_END);
/// Рассветы без котика считаются от этого номера за сутками, в которые он ушёл: случай у них свой.
const KEYS: i64 = 1000;
const FIRST: i64 = 500;

/// Котик вернулся: что выросло, пока его не было.
#[derive(Clone, Debug, PartialEq)]
pub struct Homecoming {
    /// Столько секунд мир отдыхал и столько рассветов прошло.
    pub seconds: f64,
    pub dawns: i32,
    /// Он прилетел котолётом: край ждал, пока он был в другом.
    pub flew: bool,
    /// Сколько ростков выросло.
    pub grown: i32,
    /// Каких плодов прибавилось там, где котик уже бывал, вёдер в бочках и рыб в водоёмах.
    pub ripe: Vec<(Item, i64)>,
    pub water: i32,
    pub fish: i32,
    /// В шахтах подрастает руда.
    pub ore: bool,
    /// Что сделало хозяйство. `None` — нет ни работников, ни червей.
    pub farm: Option<Yield>,
    /// Что с ростками света. `None` — светить на них нечем.
    pub light: Option<Blooms>,
    /// Всё это словами, строка за строкой. Первая — приветствие.
    pub news: Vec<News>,
}

/// Когда посажено растение, прожившее отдых (`Away.planted_born`). Меньше нуля бывает только у диких и у
/// посаженных уже взрослыми, поэтому выросшее становится таким, а ростку время посадки ставят на ноль.
fn planted(born: f64, grows: f64, now: f64) -> f64 {
    if born >= 0. {
        born
    } else if now - born >= grows {
        GROWN
    } else {
        0.
    }
}

impl GameWorld {
    /// Котика не было столько секунд: дать миру их прожить. `flew` — всё это время он был в другом краю.
    /// `None` — он почти и не уходил или вернулся на звезду или в новый мир: хозяйства там нет.
    pub fn come_back(&mut self, away: f64, flew: bool) -> Option<Homecoming> {
        // Рейс туда и обратно короче десяти минут, а смена в другом краю проходит вся.
        let least = if flew { DAY_LENGTH } else { AWAY_MIN };
        if self.is_workshop() || self.is_story() || self.is_beyond() || away < least {
            return None;
        }
        let clock = self.clock;
        self.on_paper = true;
        let mut home = self.rest_for(away.min(f64::from(AWAY_MAX_DAYS) * DAY_LENGTH));
        self.on_paper = false;
        self.clock = clock;
        home.flew = flew;
        home.news = self.away_news(&home);
        if self.is_served() {
            // Хозяина у мира нет: что выросло, узнает первый вошедший, у кого тут хозяйство.
            self.woke = (self.unix, self.land_news(&home));
        }
        Some(home)
    }

    /// Отдых идёт сменами: светлая часть — шагами, чтобы котики успевали за плодами и рыбой, ночь и остаток
    /// — разом. Часы мира на это время уходят вперёд, а растения потом сажают настолько же раньше.
    fn rest_for(&mut self, seconds: f64) -> Homecoming {
        let start = self.clock.seconds;
        let dawns = floor(seconds / DAY_LENGTH);
        let key = self.clock.day * KEYS + FIRST;
        self.settle_waters();
        let before = |plant: &Plant| (plant.is_grown(start), plant.fruit);
        let before: Vec<_> = self.plants.iter().map(before).collect();
        let fish = self.count_fish();
        let mut farm = Paper::open(self);
        let mut garden = Garden::open(self);
        for dawn in 0..dawns {
            if farm.is_idle() {
                self.pass(DAY_LENGTH, &mut farm, &mut garden);
            } else {
                farm.dawn();
                let mut time = 0.;
                while time < LIGHT - 0.001 {
                    let turn = TURN.min(LIGHT - time);
                    self.pass(turn, &mut farm, &mut garden);
                    time += turn;
                    farm.work(self, time);
                }
                farm.dusk();
                self.pass(DAY_LENGTH - LIGHT, &mut farm, &mut garden);
            }
            let planted = self.plants.len();
            self.sow_meadow(key + i64::from(dawn));
            farm.adopt(self, planted);
        }
        let rest = seconds - f64::from(dawns) * DAY_LENGTH;
        self.pass(rest, &mut farm, &mut garden);
        let done = farm.close(self);
        let light = garden.close(self);
        self.ripen_wild(seconds, start, &farm);
        self.clock.seconds = start;
        let (grown, ripe) = self.count_growth(&before);
        Homecoming {
            seconds,
            dawns,
            flew: false,
            grown,
            ripe,
            water: self.rain_on_barrels(seconds),
            fish: floor(self.count_fish() - fish),
            ore: self.regrow_missed(dawns, key),
            farm: done,
            light,
            news: Vec::new(),
        }
    }

    /// Прошло столько секунд отдыха: зреют плоды у корзин, растут рыба и ростки света, черви ходят в рейсы.
    fn pass(&mut self, seconds: f64, farm: &mut Paper, garden: &mut Garden) {
        if seconds <= 0. {
            return;
        }
        self.clock.seconds += seconds;
        farm.ripen(self, seconds);
        self.pass_waters(seconds);
        if !garden.grows(self) {
            return farm.send_worms(self, seconds);
        }
        // Уголь, который принёс червь, горелка берёт вовремя.
        let mut time = 0.;
        while time < seconds - 0.0001 {
            let step = light::STEP.min(seconds - time);
            farm.send_worms(self, step);
            garden.advance(self, step);
            time += step;
        }
    }

    /// Плоды вдали от хозяйства созрели за весь отдых разом. Часы мира вернутся к началу отдыха, поэтому
    /// всё, что посажено, посажено теперь раньше.
    fn ripen_wild(&mut self, seconds: f64, start: f64, farm: &Paper) {
        let (now, regrow) = (self.clock.seconds, self.rules.regrow);
        for (i, plant) in self.plants.iter_mut().enumerate() {
            if !plant.alive {
                continue;
            }
            let breed = plant.kind.breed();
            if !farm.tends(i) && plant.is_grown(now) {
                let adult = if plant.born < 0. {
                    seconds
                } else {
                    (now - plant.born - breed.grows).clamp(0., seconds)
                };
                let room = i32::from(breed.full) - i32::from(plant.fruit);
                let more = floor(adult * regrow / breed.ripens.max(1.)).min(room);
                plant.fruit += more.max(0) as u8;
            }
            if plant.born >= 0. {
                plant.born = planted(plant.born - seconds, breed.grows, start);
            }
        }
    }

    /// Сколько ростков выросло и каких плодов прибавилось. Про сад за туманом котик не знает. `before` —
    /// выросло ли растение до отдыха и сколько на нём висело.
    fn count_growth(&self, before: &[(bool, u8)]) -> (i32, Vec<(Item, i64)>) {
        let now = self.clock.seconds;
        let mut grown = 0;
        let mut ripe = BTreeMap::new();
        for (i, plant) in self.plants.iter().enumerate().filter(|(_, p)| p.alive) {
            let (was_grown, fruit) = before.get(i).copied().unwrap_or((true, 0));
            grown += i32::from(!was_grown && plant.is_grown(now));
            let more = i64::from(plant.fruit) - i64::from(fruit);
            let (x, y) = plant.stands();
            if more > 0 && self.is_known(x, y - 1) {
                *ripe.entry(plant.kind.breed().fruit.0).or_insert(0) += more;
            }
        }
        let ripe = ripe.into_iter().map(|(item, count)| (Item(item), count));
        (grown, ripe.collect())
    }

    /// Разведана ли клетка.
    fn is_known(&self, x: i32, y: i32) -> bool {
        let cell = inside(x.into(), y.into());
        cell.is_some_and(|cell| self.explored[index(cell)] != 0)
    }
}
