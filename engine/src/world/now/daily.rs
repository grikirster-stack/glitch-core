//! Задание мира дня: пока оно ждёт, карточка ведёт к нему по шагам. Цель называла одна строка в начале мира, и «найди
//! Большого Мура» ребёнок искал наугад. Чего сейчас не сделать — до ночи тени не придут, а котёнок к ночи слез с крыши
//! сам, — о том карточка молчит и ведёт, как в любом мире. Как задание считают — в `world/daily.rs`. Карточка версии на
//! Godot о нём не говорит вовсе.

use super::{make::trunk, middle, Card, Picto};
use crate::{
    body::TILE,
    catalog::Item,
    daily::Goal,
    math::Vec2,
    room::Fixture,
    terrain::{tile::LAVA, HEIGHT, WIDTH},
    words::capital,
    world::{index, GameWorld, PlantKind, Trouble},
    worldgen::{house::Kind, Cell, Lot},
};
use alloc::vec::Vec;

const TITLE: &str = "Задание дня";
/// Секретик в комнате сперва ищут сами, а через столько секунд его покажет рамка.
const HINT: f64 = 20.0;
/// Столько секунд днём карточка говорит, что задание ждёт ночи, а потом ведёт, как в любом мире.
const PLAN: f64 = 25.0;
/// Столбец для шахты вниз ищут не дальше стольких клеток, а из-под земли роют до него вбок не дальше стольких.
const SHAFTS: i32 = 200;
const TUNNEL: i32 = 12;
/// Он не ближе стольких клеток к метке базы, и падать в шахте не выше стольких.
const YARD: i32 = 16;
const FALL: usize = 5;
/// Столько клеток под самым дном тоже проверены: котик не остановится клетка в клетку.
const SPARE: i32 = 6;
/// Тень видна отсюда.
const SIGHT: f64 = 40.0 * TILE;
/// Что считают рудой там, где копают первым делом.
const ORES: [Item; 4] = [Item::COAL, Item::COPPER_ORE, Item::IRON_ORE, Item::CRYSTAL];

#[derive(Debug, Default)]
pub(super) struct Memory {
    /// В каком доме ищут секретик и с какой секунды.
    search: Option<(usize, f64)>,
    /// С какой секунды говорят о ночном задании.
    told: Option<f64>,
}

impl GameWorld {
    /// Что сделать для задания дня прямо сейчас.
    pub(super) fn daily_step(&mut self) -> Option<Card> {
        let (task, have) = self.open_task().filter(|_| !self.bell_only)?;
        let card = match task.goal {
            Goal::Night => self.shelter_step(),
            Goal::Ore => Some(self.any_ore_step()),
            Goal::Quest => self.favor_card(TITLE),
            Goal::Seeds => self.seed_step(),
            Goal::Roof => self.chimney_step(),
            Goal::Shades => self.shade_step(),
            Goal::Kitten => self.kitten_step(),
            Goal::Deep => self.deep_step(),
            Goal::Scope => self.scope_step(),
            Goal::Mur => self.giant_step(),
            Goal::Secret => self.secret_step(),
            Goal::Errand => self.town_step(),
        }?;
        let card = card.titled(TITLE);
        let need = task.need as u32;
        Some(if need > 1 {
            card.counted(have, need)
        } else {
            card
        })
    }

    /// Вещь комнаты, к которой ведёт задание дня: E достаётся ей, а не горшкам и не хозяину рядом.
    pub(in crate::world) fn daily_fixture(&self) -> Option<Fixture> {
        let (task, _) = self.open_task()?;
        match task.goal {
            Goal::Scope => Some(Fixture::Telescope),
            Goal::Secret => Some(Fixture::Secret),
            Goal::Errand => {
                let (item, need) = self.town_ask()?;
                (self.bag.count_of(item) >= need).then_some(Fixture::Desk)
            }
            _ => None,
        }
    }

    /// Дом такого хозяина.
    fn house_of(&self, kind: Kind) -> Option<&Lot> {
        let mut houses = self.land.houses.iter();
        houses.find(|lot| lot.house.kind == kind)
    }

    /// Днём ночного задания не сделать. Карточка говорит об этом, пока мир только открыли, и отпускает заниматься своим.
    fn night_plan(&mut self, how: &str) -> Option<Card> {
        let now = self.clock.seconds;
        let since = *self.focus.daily.told.get_or_insert(now);
        let card = Card::new("Дождись ночи", Item::LAMP, None).drawn(Picto::Moon);
        (now - since < PLAN).then(|| card.told(how))
    }

    /// Ночь пережидают в своём домике, а где его нет — у лагеря.
    fn shelter_step(&mut self) -> Option<Card> {
        if !self.clock.is_dusk() && !self.clock.is_night() {
            return self.night_plan("Спрячешься в домике, а пока займись двором");
        }
        Some(if !self.hero.is_outside() {
            Card::new("Дождись рассвета", Item::CAT_BED, None).told("Сюда тени не войдут")
        } else if let Some(home) = self.house_of(Kind::Hero) {
            Card::new("Спрячься в своём домике", Item::DOOR, Some(home.door()))
                .told("Туда тени не войдут")
        } else {
            let camp = middle(self.land.camp);
            Card::new("Держись у огня", Item::BURNER, Some(camp)).told("Тени боятся света")
        })
    }

    /// Любая руда: та, которую уже видно, а нет — до которой ближе копать.
    fn any_ore_step(&self) -> Card {
        let here = self.here().x;
        let seen = ORES.into_iter().find(|&item| self.sees_vein(item));
        let near = || {
            ORES.into_iter()
                .min_by_key(|&item| self.ore_depth(item, here))
        };
        let item = seen.or_else(near).unwrap_or(Item::COAL);
        Card::new("Добудь руду", item, self.ore_at(item)).told(capital(&self.ore_words(item)))
    }

    /// Семечко — в рюкзаке, на земле или в дереве, которое срубят.
    fn seed_step(&self) -> Option<Card> {
        let slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        let mut seeds =
            slots.filter_map(|slot| Some((slot.item, PlantKind::from_seed(slot.item)?)));
        let sown = seeds.find_map(|(seed, kind)| Some((seed, self.sow_place(kind)?)));
        if let Some((seed, at)) = sown {
            let card = Card::new("Посади семечко", seed, Some(at));
            return Some(Card {
                paw: Some(seed),
                ..card.told("Где рамка, там оно взойдёт")
            });
        }
        let tree = &self.plants[self.near_tree()?];
        let seed = tree.kind.breed().seed;
        let lost = self.lost(seed);
        lost.or_else(|| {
            let card = Card::new("Сруби дерево", Item::LOG, Some(trunk(tree)));
            Some(card.told("Из него выпадет семечко"))
        })
    }

    fn chimney_step(&self) -> Option<Card> {
        let home = self.house_of(Kind::Hero)?;
        let (top, chimney) = (home.chimney_top()?, home.house.chimney.as_ref()?);
        let x = home.floor().x() + chimney.x + chimney.width * 0.5;
        let card = Card::new(
            "Заберись на трубу своего дома",
            Item::ROOF,
            Some(Vec2::new(x, top - TILE * 0.5)),
        );
        Some(card.told("Прыгай и держи W: окно, скат, труба"))
    }

    /// Тени приходят ночью сами.
    fn shade_step(&mut self) -> Option<Card> {
        if self.clock.is_dusk() {
            let card = Card::new("Скоро придут тени", Item::LAMP, None);
            return Some(card.told("Встреть их у лагеря"));
        } else if !self.clock.is_night() {
            return self.night_plan("Тени придут к тебе сами, а пока займись двором");
        } else if !self.hero.is_outside() {
            return Some(Card::new("Выйди к теням", Item::LAMP, None).told("Они бродят снаружи"));
        }
        let hero = self.hero.position;
        let away = |at: &Vec2| at.distance_squared_to(hero);
        let shades = self.phantoms.iter().filter(|shade| shade.alive);
        let near = shades.map(|shade| shade.position);
        let near = near.min_by(|a, b| away(a).total_cmp(&away(b)));
        Some(match near.filter(|at| away(at) <= SIGHT * SIGHT) {
            Some(at) => {
                Card::new("Рассей тень", Item::LAMP, Some(at)).told("Щёлкай по ней — бей лапой")
            }
            None => {
                let camp = middle(self.land.camp);
                Card::new("Дождись теней у лагеря", Item::LAMP, Some(camp)).told("Они придут сами")
            }
        })
    }

    /// Малыш залезает на крышу днём, со второй смены.
    fn kitten_step(&self) -> Option<Card> {
        let kitten = self.kitten.as_ref()?;
        match kitten.trouble {
            Trouble::Stuck => {
                let at = Some(kitten.body.position);
                let card = Card::new("Сними котёнка с крыши", Item::ROOF, at);
                Some(card.told("Прыгай и держи W: окно, скат, крыша"))
            }
            Trouble::Waits => {
                let at = Some(kitten.body.position);
                let card = Card::new("Забери котёнка", Item::ROOF, at).drawn(Picto::Friend);
                Some(card.told("Он ждёт там, где слез"))
            }
            Trouble::Rides(uid) if uid == self.uid => {
                let card = Card::new("Отнеси котёнка домой", Item::DOOR, self.kitten_home());
                Some(card.told("Хозяин ждёт у дома"))
            }
            Trouble::Rides(_) | Trouble::Home(_) => None,
        }
    }

    /// Вниз — там, где нет ни воды, ни лавы, ни фундамента, ни пещеры, в которую больно падать.
    fn deep_step(&self) -> Option<Card> {
        let (task, _) = self.open_task()?;
        let (here, deep) = (self.here(), task.need as i32);
        let is_under = here.y > self.land.grass(here.x);
        let far = if is_under { TUNNEL } else { SHAFTS };
        let columns = (0..=far).flat_map(|step| [here.x + step, here.x - step]);
        let mut columns = columns.filter(|x| (2..WIDTH as i32 - 2).contains(x));
        let x = columns.find(|&x| self.is_safe_shaft(here, x, deep))?;
        let top = self.land.grass(x);
        let (y, how) = if x == here.x {
            (top + deep, "Ступеньками: так легче вернуться")
        } else if is_under {
            (here.y, "Сперва вбок, по стрелке: там безопасно")
        } else {
            (top - 1, "Иди по стрелке: там безопасно")
        };
        let at = middle(Cell { x, y });
        Some(Card::new("Копай вглубь", Item::CLAW_PICK, Some(at)).told(how))
    }

    /// Можно ли копать в этом столбце до такой глубины. Котик уже под землёй — с той высоты, где он стоит.
    fn is_safe_shaft(&self, here: Cell, x: i32, deep: i32) -> bool {
        let top = self.land.grass(x);
        let is_under = here.y > self.land.grass(here.x);
        let from = if is_under { here.y.max(top) } else { top };
        let to = (top + deep + SPARE).min(HEIGHT as i32 - 2);
        let is_yard = !is_under && (x - self.base_mark().x).abs() <= YARD;
        if is_yard || from >= to || !self.is_unwalled(x, from, to - from) {
            return false;
        }
        let around = |y: i32| [x - 1, x, x + 1].map(|x| Cell { x, y });
        let is_bad = |cell: Cell| {
            self.cells.water()[index(cell)] > 0 || self.cells.tile(cell.x, cell.y) == LAVA
        };
        if (from - 1..=to).any(|y| around(y).into_iter().any(is_bad)) {
            return false;
        }
        let floor = (to + FALL as i32 + 1).min(HEIGHT as i32);
        let solid: Vec<bool> = (from..floor)
            .map(|y| self.cells.solid(self.cells.tile(x, y)))
            .collect();
        !solid.windows(FALL + 1).any(|cells| !cells.contains(&true))
    }

    fn scope_step(&self) -> Option<Card> {
        let inside = self.place_in_room(Fixture::Telescope);
        let door = || self.house_of(Kind::Stars).map(Lot::door);
        let at = inside.or_else(door)?;
        let card = Card::new("Загляни в телескоп Звёздочки", Item::LENS, Some(at));
        let card = card.drawn(Picto::Telescope);
        Some(card.told("Он в домике с куполом"))
    }

    fn giant_step(&self) -> Option<Card> {
        let giant = self.giant.as_ref()?;
        let at = Some(giant.body.position);
        Some(if giant.is_angry() {
            Card::new("Угости Большого Мура", Item::CHERRY, at)
                .told("Он сердится: дай ему вишню или яблоко")
        } else {
            Card::new("Погладь Большого Мура", Item::CAT_BED, at)
                .drawn(Picto::Friend)
                .told("Он гуляет за Мурградом и не кусается")
        })
    }

    /// Тайник есть почти в каждом домике.
    fn secret_step(&mut self) -> Option<Card> {
        const KEEPERS: [Kind; 5] = [
            Kind::Hero,
            Kind::Elder,
            Kind::Smith,
            Kind::Garden,
            Kind::Stars,
        ];
        let now = self.clock.seconds;
        let place = self.place_in_room(Fixture::Secret);
        if let Some((house, place)) = self.guest_of().zip(place) {
            let known = self.focus.daily.search.filter(|(known, _)| *known == house);
            let (_, since) = *self
                .focus
                .daily
                .search
                .insert(known.unwrap_or((house, now)));
            let at = (now - since >= HINT).then_some(place);
            let card = Card::new("Найди секретик в комнате", Item::PETAL_Y, at);
            return Some(card.told("Он блестит: подойди и нажми E"));
        }
        let hero = self.hero.position;
        let away = |at: &Vec2| at.distance_squared_to(hero);
        let houses = self.land.houses.iter();
        let houses = houses.filter(|lot| KEEPERS.contains(&lot.house.kind));
        let doors = houses.map(Lot::door);
        let door = doors.min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let card = Card::new("Зайди в домик Мурграда", Item::DOOR, Some(door));
        Some(card.told("Внутри спрятан секретик"))
    }

    /// Чего и сколько город ещё ждёт.
    fn town_ask(&self) -> Option<(Item, u32)> {
        let errand = self.errand().filter(|errand| !errand.is_done)?;
        Some(errand.ask)
    }

    /// Поручение города: собрать и отдать у стола с печатью.
    fn town_step(&self) -> Option<Card> {
        let (item, need) = self.town_ask()?;
        let have = self.bag.count_of(item);
        let name = self.catalog.item_name(item);
        if have < need {
            let card = Card::new(alloc::format!("Собери припасы · {name}"), item, None);
            let tail = ["Для стола с печатью в ратуше".into()];
            return Some(self.find(card.counted(have, need), &tail, false));
        }
        let inside = self.place_in_room(Fixture::Desk);
        let door = || self.house_of(Kind::Hall).map(Lot::door);
        let at = inside.or_else(door)?;
        let text = alloc::format!("Отнеси в ратушу · {name} ×{need}");
        Some(Card::new(text, item, Some(at)).told("Отдай у стола с печатью"))
    }
}
