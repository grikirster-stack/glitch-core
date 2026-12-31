//! Что игра говорит котику, когда он вернулся, и что обещает в паузе, пока он не ушёл: `lines`,
//! `ore_line` и `preview` из scripts/core/away.gd.

use super::{super::work::Yield, Blooms, GameWorld, Homecoming};
use crate::{
    catalog::{
        balance::{AWAY_MAX_DAYS, BARREL_CAP, DAY_LENGTH, WORKER_PAY},
        Item, Tile,
    },
    math::round,
    state::State,
    world::{
        worm::{Lack, Mood},
        Work, Worm,
    },
};
use alloc::{format, string::String, vec, vec::Vec};

/// Больше видов плодов и вещей строка не называет.
const SHOWN: usize = 3;

/// Строка возвращения и предмет, чей значок стоит рядом. [`Item::NONE`] — значка нет.
#[derive(Clone, Debug, Eq, PartialEq, State)]
pub struct News {
    pub words: String,
    pub icon: Item,
}

pub(in crate::world) fn news(icon: Item, words: impl Into<String>) -> News {
    News {
        words: words.into(),
        icon,
    }
}

impl Homecoming {
    /// Столько строк, кроме приветствия, влезает в карточку на телефоне.
    pub const ROWS: usize = 7;

    /// Строки карточки «С возвращением!». Хозяйство — первым: ради него и уходили.
    pub fn card(&self) -> &[News] {
        &self.news[..self.news.len().min(Self::ROWS + 1)]
    }
}

impl GameWorld {
    /// Всё, что выросло, строка за строкой.
    pub(super) fn away_news(&self, home: &Homecoming) -> Vec<News> {
        let days = round(home.seconds / DAY_LENGTH).max(1);
        let hello = if home.flew {
            "Пока тебя не было, этот край отдохнул."
        } else {
            "С возвращением! Пока тебя не было, мир отдохнул."
        };
        let mut lines = vec![news(Item::NONE, format!("{hello} Дней прошло: {days}."))];
        if let Some(farm) = &home.farm {
            lines.extend(self.farm_news(farm, home.dawns));
        }
        lines.extend(home.light.iter().flat_map(bloom_news));
        lines.extend(self.land_news(home));
        if lines.len() == 1 {
            lines.push(news(Item::NONE, "Всё на месте и ждёт тебя."));
        }
        lines
    }

    /// Что сделало хозяйство и на чём оно встало: такая строка говорит, что сделать, чтобы оно пошло дальше.
    fn farm_news(&self, farm: &Yield, dawns: i32) -> Vec<News> {
        let mut lines = Vec::new();
        if let Some((goods, most)) = self.list_goods(&farm.goods) {
            lines.push(news(most, format!("В сундуках прибавилось: {goods}.")));
        }
        let Yield {
            crew,
            shifts,
            caught,
            pay,
            ..
        } = *farm;
        if shifts > 0 {
            let all = shifts.max(crew * dawns);
            let words = format!("Котики ({crew}) отработали смен: {shifts} из {all}.");
            lines.push(news(Item::WORK_BASKET, words));
        }
        // Что принесли черви, уже названо: их ящик — тоже сундук.
        let mut busy = farm.worms.iter().filter(|worm| worm.trips > 0);
        let trips = farm.worm_trips;
        if trips > 0 {
            let words = match (busy.next(), busy.next()) {
                (Some(worm), None) => format!("{} сходил в рейсы: {trips}.", worm.name),
                _ => format!("Черви сходили в рейсы: {trips}."),
            };
            lines.push(news(Item::WORM_BURROW, words));
        }
        if caught > 0 && pay > 0 {
            let words = format!("Копилка: улов рыбаков +{caught}, зарплата −{pay}.");
            lines.push(news(Item::FISH_PAIL, words));
        } else if pay > 0 {
            let words = format!("На зарплату из копилки ушло рыбок: {pay}.");
            lines.push(news(Item::FISH_PAIL, words));
        }
        let mut worms = farm.worms.iter();
        if let Some(worm) = worms.clone().find(|worm| worm.lack == Some(Lack::Food)) {
            let words = format!(
                "{} проголодался и уснул — положи лакомства в кормушку.",
                worm.name
            );
            lines.push(news(Item::WORM_FEEDER, words));
        }
        if worms.clone().any(|worm| worm.lack == Some(Lack::Room)) {
            let words = "Ящик червя полон — разгрузи его.";
            lines.push(news(Item::REQUEST_BOX, words));
        }
        if let Some(worm) = worms.find(|worm| worm.grew) {
            let words = format!("{} подрос — теперь носит больше!", worm.name);
            lines.push(news(Item::WORM_SCALE, words));
        }
        if farm.idle > 0 {
            let words = "В копилке кончились рыбки — положи ещё, и котики продолжат.";
            lines.push(news(Item::FISH_PAIL, words));
        }
        if farm.is_full {
            lines.push(news(Item::CHEST, "Сундуки полны — поставь ещё сундук."));
        }
        if farm.is_pail_full {
            lines.push(news(Item::FISH_PAIL, "Копилки полны — забери рыбки."));
        }
        if farm.short != Item::NONE {
            let part = self.small_name(farm.short);
            lines.push(news(farm.short, format!("Мастеру не хватило: {part}.")));
        }
        if farm.is_done {
            let words = "Заказы в ящиках набраны — котики ждут новых.";
            lines.push(news(Item::ORDER_BOX, words));
        }
        lines
    }

    /// Что выросло в самом мире.
    pub(in crate::world) fn land_news(&self, home: &Homecoming) -> Vec<News> {
        let mut lines = Vec::new();
        if home.grown > 0 {
            let words = format!("Выросло растений: {}.", home.grown);
            lines.push(news(Item::SEED_APPLE, words));
        }
        if let Some((ripe, most)) = self.list_goods(&home.ripe) {
            lines.push(news(most, format!("Созрело: {ripe}.")));
        }
        if home.water > 0 {
            let words = format!("Дождь налил в бочки вёдер: {}.", home.water);
            lines.push(news(Item::BUCKET_WATER, words));
        }
        if home.fish > 0 {
            let words = format!("В озёрах прибавилось рыбы: {}.", home.fish);
            lines.push(news(Item::BUCKET_FISH, words));
        }
        if home.ore {
            let words = "В шахтах подрастает руда — загляни.";
            lines.push(news(Item::CLAW_PICK, words));
        }
        lines
    }

    fn small_name(&self, item: Item) -> String {
        self.catalog.item_name(item).to_lowercase()
    }

    /// «яблоко × 20, вишня × 20, колосок × 12, и ещё»: чего больше, то раньше. И предмет, которого больше
    /// всего.
    pub(in crate::world) fn list_goods(&self, goods: &[(Item, i64)]) -> Option<(String, Item)> {
        let mut goods = goods.to_vec();
        goods.sort_unstable_by_key(|&(item, count)| (-count, item.0));
        let &(most, _) = goods.first()?;
        let shown = goods.iter().take(SHOWN);
        let shown = shown.map(|&(item, count)| format!("{} × {count}", self.small_name(item)));
        let more = (goods.len() > SHOWN).then(|| "и ещё".into());
        let shown: Vec<String> = shown.chain(more).collect();
        Some((shown.join(", "), most))
    }

    /// Руда доросла: сколько клеток какой.
    pub(in crate::world) fn grown_ore(
        &self,
        grown: impl Iterator<Item = (u8, i64)>,
    ) -> Option<String> {
        let name = |ore| self.catalog.tile_name(Tile(ore)).to_lowercase();
        let ores = grown.map(|(ore, count)| format!("{} + {count}", name(ore)));
        let ores: Vec<String> = ores.collect();
        let words = || format!("Пока тебя не было, в шахтах подросло: {}.", ores.join(", "));
        (!ores.is_empty()).then(words)
    }

    // ------------------------------------------------------------------ ПОКА ОН НЕ УШЁЛ

    /// Что вырастет и кто поработает без котика, — строка паузы. Обещаем только то, что и правда случится.
    /// Пусто — расти нечему.
    pub fn away_promise(&self) -> String {
        if self.is_workshop() || self.is_story() || self.is_beyond() {
            return String::new();
        }
        let crew = self.paper_places().into_iter();
        let crew: Vec<_> = crew.filter(|&i| !self.is_neighbors_place(i)).collect();
        let work = self.crew_promise(&crew);
        let is_fed = work.is_some();
        let now = self.clock.seconds;
        let mut alive = self.plants.iter().filter(|plant| plant.alive);
        let saplings = alive.clone().filter(|plant| !plant.is_grown(now)).count();
        let unripe = alive.any(|p| p.is_grown(now) && p.fruit < p.kind.breed().full);
        let rains = self.rain() > 0.;
        let mut buildings = self.buildings.iter();
        let fills = buildings.any(|building| match &building.work {
            Work::Barrel(barrel) => barrel.open && rains && barrel.water < BARREL_CAP.into(),
            _ => false,
        });
        let mut waters = self.waters.list.iter();
        let breeds = waters.any(|water| water.fish >= 1. && water.fish < f64::from(water.cap) - 1.);
        let is_lit = self.closed_buds().any(|i| !self.bud_feeders(i).is_empty());
        let homes = self.worm_homes();
        let trips = self.worm_promise(&homes);
        let has_trips = trips.is_some();
        let promises = [
            work,
            trips,
            (saplings > 0).then(|| format!("подрастут саженцы ({saplings})")),
            unripe.then(|| "созреют плоды".into()),
            fills.then(|| "наберётся вода в бочках".into()),
            breeds.then(|| "прибавится рыбы в озёрах".into()),
            self.lacks_ore().then(|| "вернётся руда в шахтах".into()),
            is_lit.then(|| "подрастут ростки света, пока в горелке есть топливо".into()),
        ];
        let promises: Vec<String> = promises.into_iter().flatten().collect();
        let mut lines = Vec::new();
        if !promises.is_empty() {
            let all = promises.join(", ");
            lines.push(format!("Пока тебя нет, мир не замрёт: {all}."));
        }
        // Одна просьба за раз.
        let is_dark = |i: usize| matches!(&self.buildings[i].work, Work::Bud(bud) if bud.lit == 0);
        let sleeper = homes.iter().filter(|_| !has_trips).find_map(|&i| {
            let worm = self.burrow(i)?.worm.as_ref();
            let hungry = |worm: &&Worm| (worm.mood, worm.lack) == (Mood::Sleeps, Some(Lack::Food));
            worm.filter(hungry).map(Worm::nick)
        });
        if !crew.is_empty() && !is_fed {
            let ask = "Копилка пуста: положи рыбок — и котики будут работать без тебя.";
            lines.push(ask.into());
        } else if let Some(nick) = sleeper {
            lines.push(format!(
                "Кормушка пуста: положи лакомства — и {nick} будет ходить в рейсы без тебя."
            ));
        } else if !is_lit && self.closed_buds().any(is_dark) {
            let ask =
                "Росток света в темноте: посвети на него горелкой — и он будет расти без тебя.";
            lines.push(ask.into());
        }
        lines.join(" ")
    }

    /// Сходят ли черви в рейсы и сколько лакомств их ждёт. Кто стоит не из-за еды, тому лакомства сейчас не
    /// помогут, и обещать нечего.
    fn worm_promise(&self, homes: &[usize]) -> Option<String> {
        let mut feeders = Vec::new();
        let mut names = Vec::new();
        for &i in homes {
            let worm = self.burrow(i)?.worm.as_ref()?;
            let feeder = self.worm_feeder(i);
            let feeder = feeder.filter(|_| worm.mood != Mood::Waits && self.worm_box(i).is_some());
            if let Some(feeder) = feeder {
                names.push(worm.nick());
                if !feeders.contains(&feeder) {
                    feeders.push(feeder);
                }
            }
        }
        let treats: i64 = feeders.into_iter().map(|n| self.feed_ahead(n)).sum();
        match names[..] {
            _ if treats == 0 => None,
            [nick] => Some(format!("{nick} сходит в рейсы (лакомств: {treats})")),
            _ => Some(format!("черви сходят в рейсы (лакомств: {treats})")),
        }
    }

    /// На сколько смен хватит рыбок. С рыбаком числа не называем: его улов тоже идёт в копилку. `None` —
    /// рыбок нет ни на одну или места стоят вне зон копилок.
    fn crew_promise(&self, crew: &[usize]) -> Option<String> {
        let fed = crew.iter().filter(|&&i| self.linked_pail(i).is_some());
        let fed: Vec<usize> = fed.copied().collect();
        let mut owners = Vec::new();
        for &i in &fed {
            let owner = self.workplace(i)?.owner;
            if !owners.contains(&owner) {
                owners.push(owner);
            }
        }
        let fish: i32 = owners.iter().map(|&owner| self.treasury(owner)).sum();
        if fed.is_empty() || fish < WORKER_PAY {
            return None;
        }
        let lasts = AWAY_MAX_DAYS.min(fish / (fed.len() as i32 * WORKER_PAY));
        let fishes = fed.iter().any(|&i| self.rod(i).is_some());
        Some(if fishes || lasts == 0 {
            "котики поработают за рыбки из копилки".into()
        } else {
            format!("котики поработают (рыбок хватит на {lasts} из {AWAY_MAX_DAYS} смен)")
        })
    }
}

/// Что стало с ростками света. Росток без луча не вянет, а ждёт.
fn bloom_news(blooms: &Blooms) -> Vec<News> {
    let mut lines = Vec::new();
    if blooms.opened > 0 {
        let words = format!(
            "Раскрылось цветков света: {} — сорви лепестки.",
            blooms.opened
        );
        lines.push(news(Item::LIGHT_BUD, words));
    }
    if blooms.starved > 0 {
        let words = "Росток света ждёт луч: в горелке кончилось топливо.";
        lines.push(news(Item::BURNER, words));
    }
    if lines.is_empty() && blooms.growing > 0 {
        let words = "Ростки света подросли под лучом.";
        lines.push(news(Item::LIGHT_BUD, words));
    }
    lines
}
