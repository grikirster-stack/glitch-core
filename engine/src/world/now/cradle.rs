//! Карточка в новом мире котёнка (docs/adr/0039-answer-me.md, глава 5): взять гостинцы, поздороваться с семёркой, дать
//! имена местам, построить дачу другу со звезды, позвать вечер, послушать сказку и дать имя двойнику. Дальше котик сам решает,
//! что строить, и карточка молчит.

use super::{middle, Card, Picto};
use crate::{
    catalog::{Item, Tile},
    cradle::{toy, voice, words::namesake},
    echo::song::{step_of, SCALE},
    math::Vec2,
    world::{CradleHour, GameWorld, Host},
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

pub(super) const TITLE: &str = "Новый мир";
const DRAWING: &str = "Дай имя рисунку котёнка";
const HOUSE: &str = "Построй другу дачу";
const EVENING: &str = "Попроси цветок спеть на ночь";
const WINDOW: &str = "Загляни к соседу на огонёк";
const TALE: &str = "Попроси у котёнка сказку";
const WHO: &str = "Кто там, в темноте?";
const TURN: &str = "Отвернись от него";
const NAME: &str = "Придумай двойнику имя";
const TWINS: &str = "Так уже зовут двойника";
/// Столько секунд друг радуется новой даче, и к цветку ещё не зовут.
const JOY: f64 = 8.0;
/// Отошли от сундука с гостинцами дальше — о них не напоминают, пиксели.
const BESIDE: f64 = 240.0;

impl GameWorld {
    pub(super) fn cradle_card(&mut self) -> Option<Card> {
        if self.is_in_flight() {
            let card = Card::new("Котолёт в полёте", Item::STORAGE, None).drawn(Picto::Rocket);
            return Some(card.told("Дождись посадки").titled(TITLE));
        } else if self.voyage.countdown.is_some() || self.is_aboard(self.seated()) {
            return Some(self.rocket_card());
        }
        self.cradle_todo()
    }

    /// Что тут ещё не сделано. `None` — у всего есть имя, никто не ждёт домика, а вечер и сказка тут уже бывали.
    pub(super) fn cradle_todo(&self) -> Option<Card> {
        // Котёнок ждёт у рисунка, а кубиков на имя уже хватает: остальные подождут.
        let is_ready = SCALE.len() - self.shy_hosts().len() >= 2;
        let drawing = self.kitten_isle().filter(|_| is_ready);
        // Двойник выходит ненадолго, а всё остальное дождётся и утра.
        let card = self.twin_card();
        let card = card.or_else(|| drawing.and_then(|_| self.isle_card()));
        let card = card.or_else(|| self.presents_card());
        let card = card.or_else(|| self.hosts_card());
        let card = card.or_else(|| self.isle_card());
        let card = card.or_else(|| self.window_card());
        let card = card.or_else(|| self.house_card());
        let card = card.or_else(|| self.evening_card());
        let card = card.or_else(|| self.tale_card())?;
        Some(card.titled(TITLE))
    }

    /// Вечер, у соседа уже были, а сказок здесь ещё не рассказывали. Или рассказывали, но того, кто ждёт имени, котёнок во сне
    /// ещё не видел.
    fn tale_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        let is_new = cradle.longs_for_tale();
        let has_dream = cradle.awaits_dream() && self.echo.song.twin.is_empty();
        let at = self.host_place(Host::Kitten).offset(0.0, -11.0);
        let card = Card::new(TALE, toy(0), Some(at)).drawn(Picto::Friend);
        let how = if is_new {
            "Вечером звёзды рассказывают: у каждой своя строчка"
        } else {
            "Он зевает: одна сказка — и уснёт"
        };
        (is_new || has_dream)
            .then(|| card.told(how))
            .filter(|_| !cradle.is_first_evening())
    }

    /// На поляну вышел двойник. Побежали к нему — прячется, и карточка подсказывает, как быть. Подошёл сам — просит имя.
    fn twin_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        let feet = self.host_place(Host::Twin);
        let at = feet.offset(0.0, -11.0);
        if let Some(given) = cradle.twin_asks() {
            let held = self.held_voice();
            let held = held.map(|_| self.bag.selected_stack().item);
            let mut toys = (0..SCALE.len()).map(toy);
            // Кубиков ещё нет — сперва за ними, к семёрке.
            let paw = held.or_else(|| toys.find(|&toy| self.bag.count_of(toy) > 0))?;
            let card = Card {
                counter: "Кубики",
                paw: Some(paw),
                ..Card::new(NAME, paw, Some(at))
            };
            let card = card.told("Возьми в лапу поющий кубик и нажми E рядом с ним");
            return Some(card.counted(given as u32, 2));
        } else if !cradle.twin_hides() {
            return None;
        }
        let (text, how) = if cradle.twin_is_shy() {
            (TURN, "Он боится, когда на него смотрят, и прячется")
        } else {
            (WHO, "Кто-то стоит на краю поляны. И он похож на тебя!")
        };
        // Рамка — над головой: в темноте она закрыла бы его самого.
        let at = feet.offset(0.0, -38.0);
        let card = Card::new(text, Item::NONE, Some(at)).drawn(Picto::Friend);
        Some(card.told(how))
    }

    /// Первая дача стоит, а вечера в новом мире ещё не было. Или был, но двойник, который выходит только в темноте, всё ещё без
    /// имени.
    fn evening_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        let is_settled = cradle.homes().iter().all(|home| home.cheer > JOY);
        let is_day = cradle.next_hour() == Some(CradleHour::Evening);
        let at = self.host_place(Host::Flower).offset(0.0, -22.0);
        let card = Card::new(EVENING, toy(0), Some(at)).drawn(Picto::Song);
        let card = if cradle.longs_for_evening() {
            card.told("Котёнок ещё не видел, как в окошках загорается свет")
        } else if self.echo.song.twin.is_empty() {
            card.told("Котёнку снится кто-то без имени. Стемнеет — и он придёт")
        } else {
            return None;
        };
        (is_settled && is_day).then_some(card)
    }

    /// Стемнело в первый раз: с поляны окошек не видно, и рамка ведёт к ближнему.
    fn window_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        let homes = (0..).zip(cradle.homes());
        let lit = homes.filter(|(_, home)| home.is_built && cradle.is_first_evening());
        let places = lit.map(|(i, _)| self.host_place(Host::Friend(i)).offset(0.0, -11.0));
        let away = |at: &Vec2| at.distance_to(self.hero.position);
        let at = places.min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let card = Card::new(WINDOW, toy(0), Some(at)).drawn(Picto::House);
        Some(card.told("Темно, а в окошке дачи горит свет: друг ещё не спит"))
    }

    /// Друг со звезды ждёт дачу. Рамка ведёт по пунктиру снизу вверх, к ближней клетке, где блока ещё нет.
    fn house_card(&self) -> Option<Card> {
        let homes = self.cradle.as_ref()?.homes();
        let home = homes.iter().find(|home| !home.is_built)?;
        let gaps = self.wall_gaps(home);
        let away = |cell: &Cell| middle(*cell).distance_to(self.hero.position);
        let lowest = gaps.first()?.y;
        let row = gaps.iter().filter(|cell| cell.y == lowest);
        let at = row.min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let paw = self.roof_block();
        let card = Card {
            counter: "Блоки",
            paw,
            ..Card::new(HOUSE, paw.unwrap_or(toy(0)), Some(middle(*at)))
        };
        let card = card.told(format!(
            "«{}» ждёт: клади на пунктир любые блоки",
            home.name.title()
        ));
        let count = home.walls().count();
        Some(card.counted((count - gaps.len()) as u32, count as u32))
    }

    /// Чей кубик котику ещё не подарили: места на поляне.
    fn shy_hosts(&self) -> Vec<u8> {
        let seats = 0..SCALE.len() as u8;
        seats
            .filter(|&seat| self.bag.count_of(toy(seat.into())) == 0)
            .collect()
    }

    /// Гостинцы ждут в сундуке у котолёта. Начал здороваться без них — больше о них не напоминают.
    fn presents_card(&self) -> Option<Card> {
        let gift = Item::APPLE;
        if self.bag.count_of(gift) > 0 || self.shy_hosts().len() < SCALE.len() {
            return None;
        }
        let chest = self.chest_with(gift, self.hero.position)?;
        let place = middle(self.buildings[chest].cell);
        let is_near = place.distance_to(self.hero.position) < BESIDE;
        let card = Card::new("Возьми гостинцы с собой", gift, Some(place));
        is_near.then(|| card.told("По яблоку каждому из семёрки: они в сундуке у котолёта"))
    }

    fn hosts_card(&self) -> Option<Card> {
        let shy = self.shy_hosts();
        let place = |seat: u8| self.host_place(Host::Seat(seat)).offset(0.0, -11.0);
        let away = |seat: &u8| place(*seat).distance_to(self.hero.position);
        let near = shy
            .iter()
            .copied()
            .min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let card = Card::new(
            "Поздоровайся с семёркой",
            toy(near.into()),
            Some(place(near)),
        );
        let card = card.told("У каждого для тебя поющий кубик со своим голосом");
        let met = SCALE.len() - shy.len();
        Some(Card {
            counter: "Кубики",
            ..card.counted(met as u32, SCALE.len() as u32)
        })
    }

    /// Ближнее место без имени. Пока одно растёт, к другому не зовут.
    fn isle_card(&self) -> Option<Card> {
        let cradle = self.cradle.as_ref()?;
        if cradle.growing().is_some() {
            return None;
        }
        let isles = self.land.isles.iter().zip(cradle.places());
        let nameless = isles.filter(|(_, place)| place.is_nameless());
        let away = |x: i32| (x - self.land.camp.x).abs();
        let (isle, place) = nameless.min_by_key(|(isle, _)| away(isle.cell.x))?;
        let is_own = place.model.is_own();
        let slots = isle.slots();
        let cubes = slots.map(|slot| voice(Tile(self.cells.tile(slot.x, slot.y))));
        let laid = cubes.iter().flatten().count() as u32;
        let free = cubes.iter().position(Option::is_none);
        // Имя придумывает котик: кубик, который он взял сам, и встанет. Другой — только если с этим вышел бы тёзка.
        let is_new = |seat: &usize| {
            let mut cubes = cubes;
            if let Some(free) = free {
                cubes[free] = Some(SCALE[*seat]);
            }
            let sung: Vec<u8> = cubes.into_iter().map_while(|cube| cube).collect();
            cradle.namesake(&sung).is_none() && !self.is_twin_name(&sung)
        };
        let toys = (0..SCALE.len()).filter(|&seat| self.bag.count_of(toy(seat)) > 0);
        let held = self.bag.selected_stack().item;
        let own = toys.clone().filter(|&seat| toy(seat) == held);
        let paw = own.chain(toys).find(is_new).map(toy);
        let last = cubes[cubes.len() - 1].and_then(step_of);
        let icon = paw.or(last.map(toy)).unwrap_or(toy(0));
        let at = slots[free.unwrap_or(slots.len() - 1)];
        let card = Card {
            counter: "Кубики",
            paw,
            ..Card::new(
                if is_own {
                    DRAWING
                } else {
                    "Дай имя месту"
                },
                icon,
                Some(middle(at)),
            )
        };
        let plate = self.plate(isle);
        let why = match cradle.namesake(&plate) {
            Some(other) => namesake(&cradle.places()[other]),
            None if self.is_twin_name(&plate) => TWINS.into(),
            None => {
                let card = card.told("Залезь по лиане и поставь на камень два поющих кубика");
                return Some(card.counted(laid.min(2), 2));
            }
        };
        let (text, how) = match free {
            Some(_) => (
                "Поставь третий кубик",
                "С другим голосом — и выйдет новое имя",
            ),
            None => ("Сломай крайний кубик", "И поставь вместо него другой"),
        };
        let card = Card {
            text: text.into(),
            ..card.told(format!("{how} · {why}"))
        };
        Some(card.counted(laid, slots.len() as u32))
    }
}
