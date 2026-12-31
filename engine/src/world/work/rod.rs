//! Удочка (scripts/machines/work_rod.gd): рогулька с удилищем на берегу. Свободная — для героя: E —
//! закинуть, поплавок нырнул — сразу E. Рано — леска смотана, поздно — сорвалась. С работником рыбачит
//! он: ловит из запаса водоёма и носит рыбки в копилку, из которой ему же и платят.

use super::{household, Cell, Duty, GameWorld, Job, Variant, Why};
use crate::{
    body::{center, TILE},
    catalog::{
        balance::{
            DAY_LENGTH, FISH_RESTOCK, NIGHT_END, NIGHT_START, PLAY_LIGHT, POND_FEED_TIME,
            POND_MIN_CELLS, ROD_BITE_WINDOW, ROD_HERO_CELLS, ROD_REACH,
        },
        Item, Machine as Kind, Tile,
    },
    fair::Lane,
    inventory::Stack,
    math::floor,
    sound::Sound,
    state::State,
    world::{
        building::is_fair_neighbor,
        fish::{bite_time, stock, worker_trip, Water},
        Cause, Pace, STEP,
    },
};
use alloc::{format, string::String};
use core::mem::{replace, take};

/// Дальше стольких клеток поплавок не забросить и через лёд, а глубже — не достать.
const FAR: i32 = 7;
const DEEP: i32 = 5;
/// На воду удочка смотрит раз в столько секунд.
const LOOKS: f64 = 2.;
/// Столько секунд виден всплеск.
pub const SPLASH: f64 = 0.6;
/// Чем кормят рыбу из лапы (`WormPets.TREATS`) и из сундука: сначала то, что дешевле.
const TREATS: [Item; 5] = [
    Item::APPLE,
    Item::CHERRY,
    Item::COCONUT,
    Item::MUSHROOM,
    Item::SEED_SPRUCE,
];
const FEED: [Item; 5] = [
    Item::SEED_SPRUCE,
    Item::MUSHROOM,
    Item::COCONUT,
    Item::CHERRY,
    Item::APPLE,
];
/// Положение датчика «ПУСТО» (`BeamSensor.MODE_LOW`).
const LOW: u8 = 5;

/// Заброс героя.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub enum Cast {
    /// Леска смотана.
    #[default]
    Idle,
    /// Поплавок на воде, клюнет через столько секунд.
    Waits(f64),
    /// Клюёт, и столько секунд ещё можно тянуть.
    Bites(f64),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Rod {
    pub cast: Cast,
    /// Номер котика, который её закинул.
    angler: i64,
    /// Где поплавок, в клетках от удочки. Ноль — воды рядом нет.
    pub water: (i32, i32),
    /// Сколько рыбы в водоёме и сколько её там живёт самое большее. Ноль — мелко.
    pub fish: i32,
    pub cap: i32,
    /// Клетка, по которой узнают водоём: у двух удочек на одном берегу она одна.
    pub(super) pond: Option<Cell>,
    /// Рыба сыта: растёт вдвое быстрее.
    pub is_fed: bool,
    /// Рыбка уже в лапках у рыбака.
    pub carries: bool,
    /// Сколько секунд ещё виден всплеск.
    pub splash: f64,
    look: f64,
    /// Хозяин уже знает, что рыбак сам берёт корм из сундука.
    told: bool,
}

impl Rod {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            carries: saved.get("caught") == Some(&Variant::Bool(true)),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set_or_drop("caught", self.carries.then_some(true));
    }

    pub(super) fn numbers(&self) -> [i64; 10] {
        let (cast, left) = match self.cast {
            Cast::Idle => (0, 0.),
            Cast::Waits(left) => (1, left),
            Cast::Bites(left) => (2, left),
        };
        let bits = |seconds: f64| seconds.to_bits() as i64;
        [
            bits(left),
            bits(self.splash),
            bits(self.look),
            cast,
            self.water.0.into(),
            self.water.1.into(),
            self.fish.into(),
            self.cap.into(),
            self.is_fed.into(),
            self.carries.into(),
        ]
    }

    /// Рядом вода, где рыбе есть где жить, а рыбы нет: сама она там не заведётся.
    pub(super) fn is_barren(&self) -> bool {
        self.cast == Cast::Idle && self.has_pond() && self.fish < 1
    }

    pub(in crate::world) fn has_pond(&self) -> bool {
        self.water != (0, 0) && self.cap > 0
    }

    /// Кормят ли рыбу у неё такой вещью из лапы.
    pub fn eats(&self, item: Item) -> bool {
        self.cast == Cast::Idle && TREATS.contains(&item)
    }

    /// Датчику рядом: рыбы почти предел. По такому лучу удочка отдыхает.
    pub fn is_full(&self) -> bool {
        self.cap > 0 && self.fish * 10 >= self.cap * 9
    }

    /// И рыбы меньше половины: при половине она прирастает быстрее всего.
    pub fn is_low(&self) -> bool {
        self.cap > 0 && self.fish * 2 < self.cap
    }

    /// Учёный рыбак спешит, только пока рыбы больше половины: дальше он вычерпал бы пруд.
    pub(super) fn may_hurry(&self) -> bool {
        self.fish * 2 > self.cap
    }

    /// Что скажет о рыбе подсказка.
    pub(super) fn stock(&self) -> String {
        stock(self.fish, self.cap)
    }
}

impl GameWorld {
    pub fn rod(&self, i: usize) -> Option<&Rod> {
        match &self.workplace(i)?.job {
            Job::Rod(rod) => Some(rod),
            _ => None,
        }
    }

    fn rod_mut(&mut self, i: usize) -> &mut Rod {
        match &mut self.place_mut(i).job {
            Job::Rod(rod) => rod,
            other => unreachable!("не удочка: {other:?}"),
        }
    }

    /// Ближайшая вода не дальше трёх клеток вбок. Смотрим сверху вниз сквозь воздух и лёд: в снегу
    /// рыбачат из лунки. У берега озеро промерзает до дна, и такие столбцы льда не в счёт: лунка за
    /// ними. Ноль — воды рядом нет.
    pub(in crate::world) fn find_water(&self, Cell { x, y }: Cell) -> (i32, i32) {
        let mut frozen = [0; 2];
        for reach in 1..=FAR {
            for (frozen, side) in frozen.iter_mut().zip([1, -1]) {
                if reach - *frozen > ROD_REACH {
                    continue;
                }
                let mut is_ice = false;
                for down in 0..DEEP {
                    match Tile(self.cells.tile(x + side * reach, y + down)) {
                        Tile::WATER => return (side * reach, down),
                        Tile::ICE => is_ice = true,
                        Tile::AIR => {}
                        _ => break,
                    }
                }
                *frozen += i32::from(is_ice);
            }
        }
        (0, 0)
    }

    /// Место в [`Waters::list`](crate::world::fish::Waters::list) у водоёма, где стоит поплавок. `None` — рядом сухо
    /// или это лужица.
    fn rod_water(&mut self, i: usize) -> Option<usize> {
        let water = self.rod(i)?.water;
        if water == (0, 0) {
            return None;
        }
        let Cell { x, y } = self.buildings[i].cell;
        self.water_body(Cell {
            x: x + water.0,
            y: y + water.1,
        })
    }

    fn rod_pond(&mut self, i: usize) -> Option<&mut Water> {
        let n = self.rod_water(i)?;
        Some(&mut self.waters.list[n])
    }

    /// Чей это пруд, если он закрыт для этого рыбака.
    fn rod_keeper(&mut self, i: usize, fisher: Option<i64>) -> Option<i64> {
        let pond = *self.rod_pond(i)?;
        self.pond_keeper(&pond, fisher)
    }

    /// Где вода и сколько в ней рыбы.
    pub(super) fn look_at_water(&mut self, i: usize) {
        self.rod_mut(i).water = self.find_water(self.buildings[i].cell);
        let pond = self.rod_pond(i);
        let seen = pond.map_or((0, 0, false, None), |pond| {
            (pond.count(), pond.cap, pond.fed > 0., Some(pond.cell))
        });
        let rod = self.rod_mut(i);
        (rod.fish, rod.cap, rod.is_fed, rod.pond) = seen;
    }

    // ------------------------------------------------------------------ РАБОТНИК

    /// Дело есть, когда у удочки вода, в ней клюёт, а в казне есть место. Пока удочку закинул герой,
    /// рыбаку тут делать нечего.
    pub(super) fn rod_why(&mut self, i: usize) -> Option<Why> {
        self.look_at_water(i);
        let rod = *self.rod(i)?;
        if !rod.has_pond() {
            return Some(Why::NoSource);
        }
        let owner = self.place(i).owner;
        let bites = self.rod_pond(i).is_some_and(|pond| pond.bites());
        if self.rod_keeper(i, owner).is_some() {
            Some(Why::Locked)
        } else if rod.cast != Cast::Idle || !bites {
            Some(Why::Nothing)
        } else if self.linked_pail(i).is_none() {
            Some(Why::NoChest)
        } else if self.pails(owner).all(|(_, pail)| pail.room() == 0) {
            Some(Why::ChestFull)
        } else {
            None
        }
    }

    pub(super) fn go_fishing(&mut self, i: usize) {
        if let Some(why) = self.rod_why(i) {
            return self.turn_to(i, Duty::Idle, Some(why));
        }
        self.bank_catch(i); // прошлую ходку могли прервать
        self.feed_from_chest(i);
        let fish = self.rod_pond(i).map_or(0., |pond| pond.fish);
        let mut seconds = worker_trip(fish);
        if self.clock.pace == Pace::Game && !self.on_paper {
            seconds *= PLAY_LIGHT / (DAY_LENGTH * (NIGHT_START - NIGHT_END));
        }
        let water = self.rod_mut(i).water;
        let place = self.place_mut(i);
        place.trip = water;
        place.road.clear();
        self.leave(i, seconds);
    }

    /// Клюнуло: рыбка в лапках у рыбака.
    pub(super) fn hook_fish(&mut self, i: usize) {
        let owner = self.place(i).owner;
        if self.rod(i).is_some_and(|rod| rod.carries) {
            return;
        }
        let is_shut = self.rod_keeper(i, owner).is_some();
        if is_shut || !self.rod_pond(i).is_some_and(Water::catch) {
            return;
        }
        let rod = self.rod_mut(i);
        (rod.carries, rod.splash) = (true, SPLASH);
        self.hear_place(i, Sound::Pickup, -12., 1.6);
        self.look_at_water(i);
    }

    /// Улов — в казну: в копилку рядом, а полна — в другую копилку хозяина. Полны все или копилку
    /// сняли — хозяину в кошелёк.
    pub(super) fn bank_catch(&mut self, i: usize) {
        if !take(&mut self.rod_mut(i).carries) {
            return;
        }
        let owner = self.place(i).owner;
        let left = self.bank(self.linked_pail(i), owner, 1, false);
        let is_ours = owner == Some(self.uid);
        if is_ours {
            self.purse.earn(left, Cause::Fisher);
        }
        self.note_fish(owner, household::CATCH, 1);
        self.count_moved(i, 1);
        // В зачёт ярмарки идёт то, что дошло до копилки или до хозяина.
        self.note_income(owner, Lane::Pond, if is_ours { 1 } else { 1 - left });
    }

    /// Вытащенная рыбка уже хозяйская. Ходку прервали ночь, приказ света или новая смена — она всё
    /// равно ляжет в казну.
    pub(super) fn save_catch(&mut self, i: usize) {
        let is_at_work = self.place(i).duty == Duty::Works;
        let goes_on = is_at_work && !self.sleeps(i) && self.is_paid(i);
        if !goes_on && self.rod(i).is_some_and(|rod| rod.carries) {
            self.bank_catch(i);
        }
    }

    /// Рыбак сам кормит рыбу плодом из сундука рядом, пока ей есть куда расти. Последний плод не
    /// трогает. У соседей по ярмарке пруд растёт по своим правилам, а без хозяина рыбак не кормит.
    fn feed_from_chest(&mut self, i: usize) {
        let owner = self.place(i).owner;
        let is_neighbor = owner.is_some_and(is_fair_neighbor);
        let hungry = |pond: &mut Water| {
            pond.cap > 0 && pond.fed <= 0. && pond.fish < f64::from(pond.cap) * 0.9
        };
        if self.on_paper || is_neighbor || !self.rod_pond(i).is_some_and(hungry) {
            return;
        }
        let near = self.shelves(i).into_iter();
        let mut stores = near.flat_map(|n| FEED.map(|item| (n, item)));
        let Some((n, item)) = stores.find(|&(n, item)| self.buildings[n].count_of(item) >= 2)
        else {
            return;
        };
        self.buildings[n].take_out(Stack::new(item, 1));
        if let Some(pond) = self.rod_pond(i) {
            pond.fed = POND_FEED_TIME;
        }
        if !replace(&mut self.rod_mut(i).told, true) {
            let name = self.catalog.item_name(item);
            let words = format!("Рыбак кормит рыбу из сундука: {name}. Рыба растёт вдвое быстрее.");
            self.tell(owner, words);
        }
    }

    /// Датчик «ПУСТО» вплотную: по его лучу удочка ждёт, пока рыба подрастёт.
    pub(super) fn low_sensor(&self, i: usize) -> Option<usize> {
        let Cell { x, y } = self.buildings[i].cell;
        let around = [(1, 0), (0, 1), (-1, 0), (0, -1)].into_iter();
        let mut beside = around.filter_map(|(dx, dy)| {
            self.building_at(Cell {
                x: x + dx,
                y: y + dy,
            })
        });
        beside
            .find(|&n| self.buildings[n].kind == Kind::Sensor && self.beams.placed()[n].dir == LOW)
    }

    /// Рыбы осталась треть, и схема её не бережёт.
    pub(in crate::world) fn is_overfished(&self, i: usize) -> bool {
        let scarce = |rod: &Rod| rod.has_pond() && rod.fish >= 1 && rod.fish * 3 <= rod.cap;
        self.rod(i).is_some_and(scarce) && !self.told_stop(i) && self.low_sensor(i).is_none()
    }

    // ------------------------------------------------------------------ ГЕРОЙ

    /// Часы удочки: всплеск, взгляд на воду и поплавок героя.
    pub(super) fn watch_float(&mut self, i: usize) {
        let rod = self.rod_mut(i);
        rod.splash = (rod.splash - STEP).max(0.);
        rod.look -= STEP;
        if rod.look <= 0. {
            rod.look = LOOKS;
            self.look_at_water(i);
        }
        if self.rod(i).is_none_or(|rod| rod.cast == Cast::Idle) {
            return;
        }
        let Cell { x, y } = self.buildings[i].cell;
        let angler = self.rod(i).map(|rod| rod.angler);
        let hero = angler.and_then(|uid| self.seat_of(uid));
        let is_near = hero.map(|who| self.cat(who)).is_some_and(|hero| {
            let away = hero.position.distance_to(center((x, y)));
            !hero.is_dead() && away <= f64::from(ROD_HERO_CELLS) * TILE
        });
        let is_hired = self.place(i).worker.is_some();
        let rod = self.rod_mut(i);
        let left = match &mut rod.cast {
            Cast::Idle => return,
            Cast::Waits(left) | Cast::Bites(left) => left,
        };
        // Наняли работника или герой отошёл — леска смотана.
        if is_hired || !is_near {
            rod.cast = Cast::Idle;
            return;
        }
        *left -= STEP;
        if *left > 0. {
            return;
        }
        if let Cast::Waits(_) = rod.cast {
            rod.cast = Cast::Bites(ROD_BITE_WINDOW);
            self.hear_place(i, Sound::Pickup, -6., 1.7);
        } else {
            rod.cast = Cast::Idle;
            let words = "Сорвалась! Жми [E] сразу, как поплавок нырнёт.";
            self.tell(angler, words.into());
        }
    }

    /// E у удочки: покормить рыбу плодом из лапы, погладить рыбака, а у свободной — закинуть и
    /// тянуть.
    pub(super) fn visit_rod(&mut self, i: usize, held: Item) {
        if self.rod(i).is_some_and(|rod| rod.eats(held)) {
            let words = self.feed_fish(i, held);
            return self.said.push(words);
        }
        if self.place(i).worker.is_some() {
            self.visit_place(i, held);
            self.look_at_water(i);
            // Рыбак у пустой воды ждал бы вечно.
            if self
                .rod(i)
                .is_some_and(|rod| rod.has_pond() && rod.fish < 1)
            {
                let words = self.restock(i);
                self.said.push(words);
            }
            return;
        }
        self.look_at_water(i);
        let words = self.use_rod(i, held);
        self.said.extend(words);
    }

    fn use_rod(&mut self, i: usize, held: Item) -> Option<String> {
        let rod = *self.rod(i)?;
        if rod.water == (0, 0) {
            return Some(format!(
                "Удочке нужна вода не дальше {ROD_REACH} клеток: поставь её на берегу."
            ));
        } else if rod.cap <= 0 {
            return Some(format!(
                "Тут мелко: рыбе нужно хотя бы {POND_MIN_CELLS} клеток воды."
            ));
        }
        if rod.cast != Cast::Idle && rod.angler != self.uid {
            return Some("Удочка занята: рыбачит другой котик.".into());
        }
        let pond = *self.rod_pond(i)?;
        let keeper = self.pond_keeper(&pond, Some(self.uid));
        match rod.cast {
            Cast::Waits(_) => {
                self.rod_mut(i).cast = Cast::Idle;
                Some("Рано! Леска смотана. Закинь снова и жди, пока поплавок нырнёт.".into())
            }
            Cast::Bites(_) => {
                self.rod_mut(i).cast = Cast::Idle;
                if keeper.is_some() {
                    return Some(self.pond_words(keeper));
                }
                let is_caught = self.rod_pond(i).is_some_and(Water::catch);
                self.look_at_water(i);
                Some(if is_caught {
                    self.land_fish(i, held)
                } else {
                    "Сорвалась!".into()
                })
            }
            Cast::Idle if keeper.is_some() => Some(self.pond_words(keeper)),
            Cast::Idle if rod.fish < 1 => Some(self.restock(i)),
            Cast::Idle if !pond.bites() => Some(format!(
                "Не клюёт: {}. Дай ей подрасти — рыба размножается сама, а в пустом озере некому.",
                rod.stock()
            )),
            Cast::Idle => {
                let luck = self.rng.randf().into();
                let cast = Cast::Waits(bite_time(pond.fish, luck));
                let angler = self.uid;
                let rod = self.rod_mut(i);
                (rod.cast, rod.angler) = (cast, angler);
                self.hear_place(i, Sound::Place, -10., 1.3);
                let is_new = !replace(&mut self.lessons.farm.rod, true);
                let words = "Удочка заброшена! Жди: поплавок нырнёт — сразу жми [E].";
                is_new.then(|| words.into())
            }
        }
    }

    /// Рыбка на берегу: в кошелёк, а с ведром воды в лапе — живой в него.
    fn land_fish(&mut self, i: usize, held: Item) -> String {
        self.rod_mut(i).splash = SPLASH;
        self.hear_place(i, Sound::Coin, -8., 1.2);
        if held == Item::BUCKET_WATER {
            self.bag.spend_held();
            self.hand_over(Stack::new(Item::BUCKET_FISH, 1));
            return "Рыбка — в ведре с водой! Выпусти её в свой пруд: двух хватит, чтобы он ожил."
                .into();
        }
        self.purse.earn(1, Cause::Rod);
        self.note_fish(Some(self.uid), household::CATCH, 1);
        let left = self.rod(i).map_or(String::new(), Rod::stock);
        format!("Рыбка поймана! В воде осталось: {left}.")
    }

    /// Выпустить в пустую воду двух рыбок — из копилки, а нет — из кошелька. Ловить их обратно
    /// невыгодно: последние не клюют.
    fn restock(&mut self, i: usize) -> String {
        let keeper = self.rod_keeper(i, Some(self.uid));
        if keeper.is_some() {
            return self.pond_words(keeper);
        }
        let owner = self.place(i).owner.filter(|&owner| owner == self.uid);
        let pail = owner.and_then(|_| self.linked_pail(i));
        let from_pail = pail.is_some_and(|pail| self.pay(pail, owner, FISH_RESTOCK));
        if !from_pail && !self.purse.spend(FISH_RESTOCK, Cause::Pond) {
            return STOCK_HOW.into();
        }
        if let Some(n) = self.rod_water(i) {
            self.waters.list[n].release(FISH_RESTOCK);
            self.claim_pond(n);
        }
        self.rod_mut(i).splash = SPLASH;
        self.hear_place(i, Sound::Place, -8., 1.3);
        self.look_at_water(i);
        let words = if from_pail {
            "Две рыбки из копилки — в воде! Дай им подрасти: скоро расплодятся, и рыбак примется за \
             дело."
        } else {
            "Две твои рыбки — в воде! Дай им подрасти: скоро расплодятся, и удочка заработает."
        };
        words.into()
    }

    /// Покормить рыбу плодом из лапы: день она растёт вдвое быстрее.
    fn feed_fish(&mut self, i: usize, treat: Item) -> String {
        self.look_at_water(i);
        let Some(pond) = self.rod_pond(i).filter(|pond| pond.count() > 0) else {
            return "Кормить некого: в воде у удочки рыбы нет.".into();
        };
        if pond.fed > 0. {
            let left = -floor(-pond.fed);
            return format!("Рыба сыта: корма хватит ещё на {left} с.");
        }
        pond.fed = POND_FEED_TIME;
        self.bag.spend_held();
        self.look_at_water(i);
        self.hear_place(i, Sound::Pickup, -10., 1.1);
        let name = self.catalog.item_name(treat);
        format!("{name} — рыбе: день она растёт вдвое быстрее.")
    }

    // ------------------------------------------------------------------ СЛОВА

    /// Чего удочке не хватает, чтобы на ней рыбачил работник.
    pub(super) fn rod_setup(&self, i: usize) -> Option<&'static str> {
        let rod = self.rod(i)?;
        if rod.water == (0, 0) {
            Some("нужна вода рядом")
        } else if rod.cap <= 0 {
            Some("тут мелко для рыбы")
        } else {
            self.linked_pail(i)
                .is_none()
                .then_some("поставь копилку рядом")
        }
    }

    /// Чего рыбак ждёт: двумя словами над ним и строкой в подсказке. `None` — того же, что и все.
    pub(super) fn rod_waits(&self, i: usize) -> Option<(&'static str, &'static str)> {
        let rod = self.rod(i)?;
        let place = self.place(i);
        let has_several = || self.pails(place.owner).nth(1).is_some();
        Some(match place.why? {
            Why::NoSource => ("нет воды", "ждёт: рядом нет воды"),
            Why::Nothing if rod.fish < 1 => ("в пруду нет рыбы", "ждёт: в пруду нет рыбы"),
            Why::Nothing => ("рыбы мало", "ждёт: рыбы мало"),
            Why::NoChest => ("нет копилки", "ждёт: поставь копилку рядом"),
            Why::ChestFull if has_several() => ("копилки полны", "ждёт: копилки полны"),
            Why::ChestFull => ("копилка полна", "ждёт: копилка полна"),
            Why::Locked => ("пруд чужой", "ждёт: пруд чужой"),
            _ => return None,
        })
    }
}

/// Как завести рыбу в пустой воде, когда рыбок для неё нет.
const STOCK_HOW: &str =
    "Рыбы в воде нет. Положи в копилку рядом две рыбки и нажми [E] у удочки: они \
                         уйдут в воду и расплодятся. Или принеси рыбку в ведре с водой.";
