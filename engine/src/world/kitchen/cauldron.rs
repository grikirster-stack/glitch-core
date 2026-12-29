//! Котёл варит зелье края из трёх разных даров (ADR-029). Какие три — секрет этого мира.
//! Правила — scripts/machines/cauldron.gd.

use super::super::{Building, FarmEvent, GameWorld, Pace, Reply, Work, STEP};
use crate::{
    body::center,
    brew::{self, GIFTS},
    catalog::{
        balance::{BREW_PUFF, BREW_TIME},
        Item,
    },
    godot::Variant,
    inventory::Stack,
    sound::Sound,
    state::State,
    terrain::{Biome, Lands},
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

/// Что мир знает о своём рецепте. Одно на все его котлы.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Secret {
    /// Рецепт нашли, и его показывает любой котёл.
    pub known: bool,
    /// Садовница назвала первый дар.
    pub hinted: bool,
}

/// Прошлая варка: что было в котле и сколько даров оказались верными.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Attempt {
    pub pot: Vec<Item>,
    pub hits: u8,
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Cauldron {
    /// Дары в том порядке, в котором их положили. Все разные, не больше трёх.
    pub pot: Vec<Item>,
    /// Сколько секунд он уже варит. `None` — ждёт дары.
    pub job: Option<f64>,
    pub last: Option<Attempt>,
    /// Облачко итога над котлом: сколько секунд ему ещё висеть.
    pub puff: f64,
    brews: i64,
    /// Кто положил третий дар: зелье и слова — ему. После загрузки мира этого уже не помнят.
    cook: Option<i64>,
    /// Книга рецептов того, кто варит: по ней выйдет и зелье другого края.
    book: Lands,
}

/// Варка кончилась.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Brewed {
    pub cell: Cell,
    /// Чьё зелье вышло. `None` — дары пропали.
    pub land: Option<Biome>,
    /// Сколько даров были верными.
    pub hits: u8,
    /// Мир узнал свой рецепт только что.
    pub first: bool,
    /// Кто варил. `None` — его уже нет в игре.
    pub cook: Option<i64>,
}

/// Дары из файла: чужих вещей и повторов в котле не бывает.
fn read_gifts(saved: &Variant, key: &str) -> Vec<Item> {
    let mut gifts = Vec::new();
    for id in saved.list(key).iter().filter_map(Variant::as_int) {
        let item = u16::try_from(id).map_or(Item::NONE, Item);
        if gifts.len() < GIFTS && brew::is_gift(item) && !gifts.contains(&item) {
            gifts.push(item);
        }
    }
    gifts
}

fn save_gifts(gifts: &[Item]) -> Option<Variant> {
    let ids = gifts.iter().map(|gift| gift.0);
    (!gifts.is_empty()).then(|| ids.collect())
}

impl Secret {
    pub(in crate::world) fn read(game: &Variant) -> Self {
        let bits = game.int("brew_state", 0);
        Self {
            known: bits & 1 != 0,
            hinted: bits & 2 != 0,
        }
    }

    pub(in crate::world) fn bits(self) -> i64 {
        i64::from(self.known) | i64::from(self.hinted) << 1
    }
}

impl Cauldron {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let pot = read_gifts(saved, "pot");
        let brewing = saved.flag("brewing", false) && pot.len() == GIFTS;
        let last = read_gifts(saved, "last");
        let hits = saved.int("last_hits", -1).min(GIFTS as i64);
        let tried = hits >= 0 && !last.is_empty();
        Self {
            job: brewing.then(|| saved.float("job", 0.0).clamp(0.0, BREW_TIME)),
            pot,
            last: tried.then_some(Attempt {
                pot: last,
                hits: hits as u8,
            }),
            puff: 0.0,
            brews: saved.int("brews", 0).max(0),
            cook: None,
            book: if brewing {
                Lands(saved.int("cook_book", 0) as u8)
            } else {
                Lands::default()
            },
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        let book = Some(self.book.0).filter(|&book| book != 0);
        let last = self.last.as_ref();
        file.set_or_drop("pot", save_gifts(&self.pot));
        file.set_or_drop("brewing", self.job.map(|_| true));
        file.set_or_drop("job", self.job);
        file.set_or_drop("cook_book", self.job.and(book));
        file.set_or_drop("last", last.and_then(|last| save_gifts(&last.pot)));
        file.set_or_drop("last_hits", last.map(|last| last.hits));
        file.set_or_drop("brews", Some(self.brews).filter(|&brews| brews > 0));
    }

    /// Доля готовности. Пока котёл не варит — ноль, а начатое помнит её само.
    pub(in crate::world) fn progress(&self) -> Option<f64> {
        self.job.is_none().then_some(0.0)
    }
}

impl GameWorld {
    /// Секретный рецепт этого мира.
    pub fn recipe(&self) -> [Item; GIFTS] {
        brew::recipe_of(self.land.seed, self.land.biome, &self.land.wild)
    }

    /// Дары этого мира.
    pub fn larder(&self) -> Vec<Item> {
        brew::larder_of(self.land.biome, &self.land.wild)
    }

    /// Рецепт края в игре, которая началась в том же мире, что эта. По нему здесь варят из
    /// привезённых даров.
    pub fn land_recipe(&self, land: Biome) -> [Item; GIFTS] {
        brew::recipe(land.seed(self.home), land)
    }

    /// Другие края из книги рецептов: их зелья котёл варит и здесь.
    fn lands(&self, book: Lands) -> impl Iterator<Item = Biome> + '_ {
        let away = move |land: &Biome| *land != self.land.biome && book.has(*land);
        let lands = Biome::ALL.into_iter().filter(away);
        lands.filter(|_| self.home >= 0)
    }

    /// Берёт ли котёл такую вещь у этого котика.
    pub fn is_gift(&self, item: Item) -> bool {
        let grows = |land: Biome| brew::larder(land).contains(&item);
        self.larder().contains(&item) || self.lands(self.book).any(grows)
    }

    /// Клавиша E у котла: положить дар из лапы, а пустой лапой — забрать последний.
    pub(in crate::world) fn tend_cauldron(&mut self, i: usize) -> Reply {
        let Building { cell, broken, .. } = self.buildings[i];
        let held = self.bag.selected_stack();
        let fits = self.is_gift(held.item);
        let building = &mut self.buildings[i];
        let Work::Cauldron(cauldron) = &mut building.work else {
            return Reply::Foreign(cell);
        };
        if broken || cauldron.job.is_some() {
            return Reply::Status(cell);
        } else if held.is_empty() {
            let Some(gift) = cauldron.pot.pop() else {
                return Reply::Status(cell);
            };
            self.hand_over(Stack::new(gift, 1));
            self.hear_at(cell, Sound::Pickup, -10.0, 1.1);
            return Reply::Returned(gift);
        } else if !fits {
            return Reply::Unfit(cell);
        } else if cauldron.pot.contains(&held.item) {
            return Reply::Repeated(cell);
        }
        cauldron.pot.push(held.item);
        let boils = cauldron.pot.len() >= GIFTS;
        if boils {
            cauldron.job = Some(0.0);
            (cauldron.cook, cauldron.book) = (Some(self.uid), self.book);
            building.progress = 0.0;
        }
        self.spend(1);
        self.hear_at(cell, Sound::Place, -8.0, 0.75);
        if boils {
            self.hear_at(cell, Sound::Craft, -10.0, 0.7);
        }
        Reply::Loaded(cell)
    }

    pub(in crate::world) fn run_cauldron(&mut self, i: usize, cauldron: &mut Cauldron) {
        cauldron.puff = (cauldron.puff - STEP).max(0.0);
        let building = &mut self.buildings[i];
        let Some(job) = cauldron.job.as_mut().filter(|_| !building.broken) else {
            return;
        };
        *job += STEP;
        building.progress = (*job / BREW_TIME).clamp(0.0, 1.0);
        if *job >= BREW_TIME {
            building.progress = 0.0;
            let cell = building.cell;
            match cauldron.cook.and_then(|uid| self.seat_of(uid)) {
                Some(who) => self.as_cat(who, |world| world.finish_brew(cell, cauldron, true)),
                None => self.finish_brew(cell, cauldron, false),
            }
        }
    }

    /// Вышло зелье — его получает тот, кто варил. Не вышло — дары пропали, а искорки над котлом
    /// говорят, сколько было верных. `own` — он ещё в игре, и ход его.
    fn finish_brew(&mut self, cell: Cell, cauldron: &mut Cauldron, own: bool) {
        let pot = core::mem::take(&mut cauldron.pot);
        let book = cauldron.book;
        let here = self.land.biome;
        let home = brew::hits(&self.recipe(), &pot);
        let abroad = |land: Biome| brew::hits(&self.land_recipe(land), &pot);
        let land = if home == GIFTS {
            Some(here)
        } else {
            self.lands(book).find(|&land| abroad(land) == GIFTS)
        };
        let larder = self.larder();
        let hits = if land.is_some() {
            GIFTS
        } else if pot.iter().all(|gift| larder.contains(gift)) {
            home
        } else {
            // Привезённые дары меряют рецептами из книги: чужих секретов искорки не выдают.
            self.lands(book).map(abroad).max().unwrap_or(0)
        };
        *cauldron = Cauldron {
            last: Some(Attempt {
                pot,
                hits: hits as u8,
            }),
            puff: BREW_PUFF,
            brews: cauldron.brews + 1,
            ..Cauldron::default()
        };
        let first = land == Some(here) && !self.secret.known;
        if land.is_some() {
            self.hear_at(cell, Sound::Fanfare, -8.0, 1.2);
        } else {
            self.hear_at(cell, Sound::Break, -8.0, 0.6);
        }
        if let Some(land) = land {
            let mut potion = Stack::new(brew::potion(land), 1);
            if own {
                potion = self.bag.add(&self.catalog, potion);
            }
            self.spill(potion, center((cell.x, cell.y)).offset(0.0, -8.0), false);
        }
        if first {
            let nick = if own {
                self.sower.nick.clone()
            } else {
                String::new()
            };
            self.note("brew", &nick, 1);
        }
        if land == Some(here) {
            self.secret.known = true;
            // Мастерская книгу не пополняет.
            if own && self.clock.pace == Pace::Game {
                self.book.note(here);
            }
        }
        self.events.push(FarmEvent::Brewed(Brewed {
            cell,
            land,
            hits: hits as u8,
            first,
            cook: own.then_some(self.uid),
        }));
    }
}
