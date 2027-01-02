//! Карточка «Сейчас»: что делать дальше, зачем и куда идти. Дело на ней одно. Сперва [зов](calls)
//! хозяйства, мешок погибшего котика, потом склад и котолёт, а если лететь некуда — сигнал Радужного ядра
//! (`HUD._compute_tracker` из scripts/ui/hud.gd, `Voyage.card` из scripts/world/voyage.gd).
//!
//! Рядом со складом и грузом она ведёт [двор](farm): кого нанять, чего ему не хватает и что построить
//! дальше. Оттуда же зовёт к истории, к письмам и к схемам автоматики.
//!
//! Кнопка «?» рядом с ней включает помощь [световой мастерской](guide): тогда карточка учит строить
//! комнату со споровой грядкой, пока игрок её не свернёт.

mod bake;
mod calls;
mod cradle;
mod daily;
mod errand;
mod farm;
mod guide;
mod light;
mod lodgers;
mod mail;
mod make;
mod named;
mod ore;
mod signal;
mod spare;
mod spot;
mod star;
mod store;
mod token;

pub use calls::Calls;
pub use farm::{Heading, Moment, StoryAct};
pub use guide::{Help, ScreenNotes, WORKSHOP_DONE};
pub use token::{Picto, Token};

use super::{knock::Mishap, mission::Picture, voyage::siege::Foe, Chest, GameWorld};
use crate::{
    body::{cell_of, center, TILE},
    catalog::{Item, Machine as Kind},
    drops::MAGNET,
    inventory::Stack,
    letters::Envelope,
    math::Vec2,
    sort,
    worldgen::{walled, Cell},
};
use alloc::{format, string::String, vec::Vec};
use spare::CRAMMED;

/// Больше слов в первую строку карточки не берут.
const WORDS: usize = 6;
/// С этих слов начинаются дела, для которых вещь с рисунка берут в лапу.
const PUTS: [&str; 4] = ["Поставь ", "Посади ", "Положи ", "Закрой "];
/// А с этих — те, ради которых вещь с рисунка добывают.
const GATHERS: [&str; 3] = ["Собери ", "Добудь ", "Накопай "];
/// После гибели карточка столько секунд ведёт к мешку. Он лежит не дальше стольких точек от места
/// гибели: мог упасть в шахту.
const SACK: f64 = 300.0;
const FAR: f64 = 60.0 * 16.0;
/// Котик с полным рюкзаком подошёл к мешку так близко, а взять его не может.
const NEAR: f64 = 3.0 * 16.0;
/// Нужное, что не влезло в рюкзак, карточка видит на земле не дальше стольких точек, а камень и глину, которых вокруг и так
/// полно, — только рядом: за одним камнем на дно шахты не ходят. За чем уже послала, то видит вдвое дальше: обходя стену,
/// котик отходит от вещи, и карточка его не дёргает.
const GROUND: f64 = 24.0 * TILE;
const CLOSE: f64 = 8.0 * TILE;
const HELD: f64 = 2.0;
const LIFT: &str = "Подбери вещь с земли";
/// Под землёй к месту не дальше стольких клеток роют прямо, а не идут в обход.
const DUG: i32 = 24;
/// Ближе стольких точек к краю магнита вещь ещё может прилететь сама.
const MISSED: f64 = 4.0;

/// За недостающим своим сундуком карточка ведёт не дальше стольких клеток, а за частью от десяти
/// штук — только к ближнему: ради трёх камней через весь мир не ходят.
const CHEST: i32 = 150;
const PART: (u32, i32) = (10, 40);

/// Одно дело и дорога к нему.
#[derive(Clone, Debug, PartialEq)]
pub struct Card {
    /// Что сделать.
    pub text: String,
    /// Ради чего: «Котолёт → «Снег»».
    pub title: String,
    /// Как: где взять, чем зажечь, что открыть.
    pub detail: String,
    /// Что считают. Пусто — просто штуки.
    pub counter: &'static str,
    pub have: u32,
    pub need: u32,
    /// [`Item::NONE`] — у дела нет своего рисунка.
    pub icon: Item,
    /// Вместо рисунка вещи — конверт: карточка ведёт к письму.
    pub letter: Option<Envelope>,
    /// А это главнее их обоих: вещь о деле говорит мало, и рисуют колокольчик, телескоп или того, с кем говорить. В Godot
    /// такого нет, и там у всей истории одна картинка — гирлянда.
    pub picto: Option<Picto>,
    /// Куда идти, точка мира. `None` — никуда.
    pub at: Option<Vec2>,
    /// Рецепт этой вещи открывает нажатие на карточку.
    pub make: Option<Item>,
    /// Что для этого нужно в лапе. Вещь уже в рюкзаке: нажатие на карточку достаёт её, где бы она ни лежала.
    pub paw: Option<Item>,
    /// В точке `at` стоит сундук, из которого груз уедет на склад.
    pub send: bool,
    /// Ради какой постройки всё это: её рецепт рюкзак тоже покажет первым.
    pub aim: Option<Item>,
    /// Нажатие на карточку открывает доску хозяйства на этой строке.
    pub desk: Option<Desk>,
    /// Нажатие на карточку открывает эту страницу тетради схем.
    pub scheme: Option<usize>,
    /// Нажатие на карточку бросает эту стопку: рюкзак полон, а её не жаль ([`GameWorld::spare`]).
    pub spare: Option<Stack>,
}

/// Куда на доске хозяйства ведёт карточка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Desk {
    /// К строке «Научить».
    Lesson,
    /// К кнопке «Включить ярмарку».
    Fair,
}

impl Card {
    fn new(text: impl Into<String>, icon: Item, at: Option<Vec2>) -> Self {
        Self {
            text: text.into(),
            title: String::new(),
            detail: String::new(),
            counter: "",
            have: 0,
            need: 1,
            icon,
            letter: None,
            picto: None,
            at,
            make: None,
            paw: None,
            send: false,
            aim: None,
            desk: None,
            scheme: None,
            spare: None,
        }
    }

    /// Сделать вещь лапками.
    fn craft(text: impl Into<String>, item: Item) -> Self {
        Self {
            make: Some(item),
            ..Self::new(text, item, None).told("Открой рецепт на карточке")
        }
    }

    fn told(self, detail: impl Into<String>) -> Self {
        Self {
            detail: detail.into(),
            ..self
        }
    }

    fn titled(self, title: &str) -> Self {
        Self {
            title: title.into(),
            ..self
        }
    }

    fn counted(self, have: u32, need: u32) -> Self {
        Self { have, need, ..self }
    }

    fn drawn(self, picto: Picto) -> Self {
        Self {
            picto: Some(picto),
            ..self
        }
    }

    /// Дело то же, а сначала — вещь, что лежит на земле, или грядка, на которой нужное вырастет.
    fn after(self, lost: Self) -> Self {
        Self {
            text: lost.text,
            detail: lost.detail,
            icon: lost.icon,
            picto: lost.picto,
            at: lost.at,
            paw: lost.paw,
            ..self
        }
    }
}

/// Что карточка помнит между взглядами.
#[derive(Debug, Default)]
pub(super) struct Focus {
    /// Играют пальцами: о кнопках говорят иначе.
    touch: bool,
    /// Где и когда котик погиб. Забрал мешок — забыли.
    fell: Option<(Vec2, f64)>,
    /// А эту беду помнят и потом: попадёт в неё второй раз подряд — мешок ему вернут домой.
    pub(super) mishap: Option<Mishap>,
    /// Подошёл к мешку, а рюкзак полон: сперва освободить место.
    crammed: bool,
    /// За какой вещью на земле карточка послала его в прошлый раз.
    lost: Option<Item>,
    /// Послала разгрузиться в сундук: пока идёт, с полдороги не зовут назад.
    unloads: bool,
    /// Копает топливо в шахте под ядром.
    mines: bool,
    cargo: store::Memory,
    daily: daily::Memory,
    farm: farm::Memory,
    guide: guide::Memory,
    signal: signal::Memory,
    star: star::Memory,
    /// За каким врагом у котолёта котика послали в прошлый раз.
    pub(super) chased: Option<Foe>,
}

impl GameWorld {
    /// Что котику делать сейчас. `touch` — играют пальцами. `None` — в мастерской и в новом мире, где всё названо: там он
    /// сам решает, что строить. И пока у Большого дерева идёт сказка, а у ядра поёт семёрка.
    pub fn now(&mut self, touch: bool) -> Option<Card> {
        if self.is_workshop() || self.watches_show() || self.hears_song() {
            return None;
        }
        if self.is_story() {
            return self.story_card().map(|card| self.short(card));
        }
        self.focus.touch = touch;
        if self.is_star() {
            let card = self.sack_card().or_else(|| self.star_card());
            return card.map(|card| self.short(self.offer_spare(card)));
        } else if self.is_cradle() {
            return self.cradle_card().map(|card| self.short(card));
        }
        self.focus.mines = self.rainbow.cell.is_some_and(|core| self.is_below(core));
        // Шаг помощи световой мастерской готовит экран заранее (`note_guide`).
        if let Some(card) = self.guide_card() {
            return Some(self.short(card));
        }
        let card = match self.lead_card().or_else(|| self.sack_card()) {
            Some(card) => card,
            None => match self
                .daily_step()
                .or_else(|| self.mail_card())
                .or_else(|| self.lodgers_card())
                .or_else(|| self.named_card())
                .or_else(|| self.voyage_card())
            {
                Some(card) => Card {
                    detail: self.way_detail(&card),
                    ..card
                },
                None => self.signal_card(),
            },
        };
        let card = self.offer_spare(self.make_space(self.pick_up_first(card)));
        self.focus.lost = [LIFT, CRAMMED]
            .contains(&card.text.as_str())
            .then_some(card.icon);
        self.focus.unloads = card.detail.ends_with(spare::UNLOADS);
        Some(self.short(self.show_soil(card)))
    }

    /// Карточка для экрана: первые слова дела и первый шаг по дороге к нему. Точка между словами — не слово:
    /// «Возьми из сундука · Дверь на луче» видно целиком.
    fn short(&self, card: Card) -> Card {
        let mut count = 0;
        let words = card.text.split_whitespace().take_while(|&word| {
            count += usize::from(word != "·");
            count <= WORDS
        });
        // Глава сама знает, что нужно лапе: «Закрой ставню кузницы» — не про фонарь с рисунка.
        let puts = !self.is_story() && PUTS.iter().any(|word| card.text.starts_with(word));
        // Просят поставить — рамка там, где вещь встанет. Урок мастерской и свою вещь, и место назвал сам, а сверки с
        // Godot ждут саму постройку.
        let puts_here = puts && card.paw.is_none() && card.text.starts_with(PUTS[0]);
        let at = card.at.map(|at| {
            let step = self.step_to(at);
            if puts_here && !self.bell_only && step == at {
                self.spot_for(at, card.icon)
            } else {
                step
            }
        });
        // Рамка у начала дороги ничего не ждёт: вещь поставят, когда дойдут.
        let is_way = card.at.is_some_and(|goal| self.step_to(goal) != goal);
        let paw = card.paw.or(puts.then_some(card.icon));
        let paw = paw.filter(|_| self.bell_only || self.is_story() || !is_way);
        Card {
            text: words.collect::<Vec<_>>().join(" "),
            at,
            paw: paw.filter(|&item| item != Item::NONE && self.bag.count_of(item) > 0),
            ..card
        }
    }

    /// Первая невыполненная задача этапа, а в пройденной главе — что дальше (`HUD._compute_mission`).
    fn story_card(&self) -> Option<Card> {
        let mission = self.mission.as_ref()?;
        if !mission.is_running() {
            let (words, title) = match mission.chapter.next() {
                _ if self.is_letter() => ("Твой мир ждёт тебя".into(), "Письмо прожито!"),
                Some(next) => (
                    format!("Дальше — глава {}", next.number()),
                    "Глава пройдена!",
                ),
                None => {
                    let words = "Дальше — свободная игра в меню".into();
                    (words, "Все главы пройдены!")
                }
            };
            return Some(Card::new(&words, Item::RAINBOW_CORE, None).titled(title));
        }
        let tasks = self.tasks();
        let first = tasks.iter().position(|task| !task.is_done()).unwrap_or(0);
        let (task, way) = (tasks.get(first)?, mission.episode()?.tasks[first]);
        let stages = mission.chapter.book().episodes.len();
        let title = format!("Шаг {} из {stages}", mission.stage + 1);
        let make = self.story_craft(way);
        // Есть из чего сделать — делают тут же, в рюкзаке, и к сундуку с медью не зовут.
        let at = task.at.filter(|_| make.is_none());
        let at = at.map(|at| {
            let goal = cell_at(at);
            let step = self.land.way_to_star(self.here(), goal);
            let step = step.or_else(|| self.way_upstairs(goal));
            step.map_or(at, middle)
        });
        let picture = self.story_picture(way);
        let icon = match picture {
            Some(Picture::Thing(item)) => item,
            _ => task.icon,
        };
        let card = Card {
            make,
            paw: self.story_paw(way),
            letter: (picture == Some(Picture::Letter)).then_some(Envelope::Lore),
            ..Card::new(task.text, icon, at).titled(&title)
        };
        let (have, need) = (task.have.max(0) as u32, task.need.max(0) as u32);
        Some(card.told(self.story_hint()).counted(have, need))
    }

    /// Клетка, в которой стоит котик.
    fn here(&self) -> Cell {
        cell_at(self.hero.position)
    }

    /// К этой клетке роют прямо, без лиан и колодцев: фундамент её не загораживает, а она рядом под землёй, вровень с
    /// котиком или это жила, которую он видит. В Godot жила у пещеры Мурграда гоняла его по колодцу вверх и вниз.
    fn is_dug_to(&self, goal: Cell) -> bool {
        let here = self.here();
        let is_under = |cell: Cell| cell.y > self.land.grass(cell.x);
        let is_near = is_under(goal) && apart(here, goal) <= DUG;
        !self.bell_only
            && (is_under(here) && (is_near || goal.y == here.y) || self.is_lode(goal))
            && self.land.way_down(here).is_none()
            && !walled(&self.land.protected, here, goal)
    }

    /// Первый шаг по дороге к точке: к лиане или колодцу, а из-под улицы — в обход фундамента.
    fn step_to(&self, at: Vec2) -> Vec2 {
        let (here, goal) = (self.here(), cell_at(at));
        if self.is_dug_to(goal) {
            return at;
        }
        let step = self.land.around(here, self.land.way_to(here, goal));
        if step == goal {
            return at;
        }
        // Из ямы к делу на траве — до самой травы. В Godot звали только до ряда, где стоит цель: она чуть выше ямы, и стрелка
        // висела у котика над ушами.
        let grass = self.land.grass(here.x) - 1;
        let is_lift = step.x == here.x && (grass..here.y).contains(&step.y);
        let is_over = goal.y <= self.land.grass(goal.x);
        if is_lift && is_over && !self.bell_only {
            middle(Cell {
                x: here.x,
                y: grass,
            })
        } else {
            middle(step)
        }
    }

    /// Чем начинается дорога на остров, в пещеру или оттуда. Пусто — идти прямо.
    fn way_words(&self, at: Vec2) -> &'static str {
        let (here, goal) = (self.here(), cell_at(at));
        let land = &self.land;
        let step = land.way_to(here, goal);
        if step == goal || self.is_dug_to(goal) {
            ""
        } else if land.way_down(here) == Some(step) {
            "Вниз по лиане"
        } else if land.way_from_mine(here) {
            "Наверх, к лиане"
        } else if land.way_up(here) {
            "Вверх по лиане"
        } else {
            "Вниз по лиане"
        }
    }

    /// Подробности дела, а перед ними — дорога.
    fn way_detail(&self, card: &Card) -> String {
        let way = card.at.map_or("", |at| self.way_words(at));
        let detail = card.detail.as_str();
        if way.is_empty() || detail.starts_with(way) {
            detail.into()
        } else if detail.is_empty() {
            way.into()
        } else {
            format!("{way} · {detail}")
        }
    }

    // ------------------------------------------------------------------ МЕШОК

    /// Котик погиб, и мешок с его вещами лежит здесь.
    pub fn mark_fall(&mut self) {
        self.note_mishap();
        self.mark_sack(Some(self.hero.position));
    }

    /// Мешок лежит здесь. `None` — его несут домой, и карточка о нём молчит.
    pub(super) fn mark_sack(&mut self, at: Option<Vec2>) {
        self.focus.fell = at.map(|at| (at, self.clock.seconds));
    }

    /// Пока котолёт заправляется, не до мешка. Из гостей к нему тоже не зовут.
    fn sack_card(&mut self) -> Option<Card> {
        let (spot, when) = self.focus.fell?;
        if !self.hero.is_outside() || self.voyage.siege.fuels {
            return None;
        }
        let known = self.clock.seconds - when < SACK;
        let mut best = None;
        let mut least = FAR * FAR;
        for loot in self.loot.iter().filter(|_| known) {
            let away = spot.distance_squared_to(loot.drop.position);
            let is_mine = loot.bag_owner.is_none_or(|owner| owner == self.uid);
            if !loot.bag.is_empty() && is_mine && away <= least {
                (best, least) = (Some(loot), away);
            }
        }
        let Some(loot) = best else {
            (self.focus.fell, self.focus.crammed) = (None, false);
            return None;
        };
        let at = loot.drop.position;
        let mut things: Vec<Stack> = loot.bag.clone();
        sort::sort_custom(&mut things, |a, b| a.count > b.count);
        let named = things.iter().take(2).map(|thing| {
            let name = self.catalog.item_name(thing.item);
            format!("{name} ×{}", thing.count)
        });
        let named = named.collect::<Vec<_>>().join(", ");
        let title = match things.len() {
            0..=2 => named,
            count => format!("{named} и ещё {}", count - 2),
        };
        // Полный рюкзак относят к сундуку, и у самого мешка карточка о нём ещё молчит: иначе она гоняла котика туда-сюда.
        let is_near = self.hero.position.distance_to(at) <= NEAR;
        let held = self.focus.crammed && !self.bell_only;
        self.focus.crammed = self.bag.is_full() && (is_near || held);
        let text = if self.focus.crammed {
            CRAMMED
        } else {
            "Забери свой мешок"
        };
        let detail = if self.focus.crammed {
            ""
        } else {
            self.sack_words()
        };
        let card = Card::new(text, things[0].item, Some(at));
        Some(card.titled(&title).told(detail))
    }

    // ------------------------------------------------------------------ ГДЕ ЛЕЖИТ

    /// Нужная вещь лежит на земле рядом.
    fn lost(&self, item: Item) -> Option<Card> {
        self.lost_any(&[item])
    }

    /// Одна из этих вещей лежит на земле рядом: ближайшая.
    fn lost_any(&self, items: &[Item]) -> Option<Card> {
        self.lost_by(self.hero.position, items)
    }

    /// То же, но рядом с этим местом, а не с котиком.
    fn lost_by(&self, place: Vec2, items: &[Item]) -> Option<Card> {
        self.lost_beyond(place, items, 0.0)
    }

    /// И не ближе стольких точек.
    fn lost_beyond(&self, place: Vec2, items: &[Item], beyond: f64) -> Option<Card> {
        let mut best = None;
        let mut least = f64::INFINITY;
        let drops = self.drops.list.iter();
        let drops = drops.filter(|drop| items.contains(&drop.stack.item) && !self.is_kept(drop));
        // Что котик сам выбросил, в лапы не пойдёт, пока он не отойдёт: звать за этим рано.
        let drops = drops.filter(|drop| self.bell_only || !drop.shuns(self.uid));
        let held = self.focus.lost.filter(|_| !self.bell_only);
        for drop in drops {
            let (item, away) = (drop.stack.item, place.distance_to(drop.position));
            let reach = if self.bell_only || !spare::is_plain(item) {
                GROUND
            } else {
                CLOSE
            };
            let reach = if held == Some(item) {
                HELD * reach
            } else {
                reach
            };
            if away >= beyond && away <= reach.min(least) {
                (best, least) = (Some((drop.position, item)), away);
            }
        }
        let (text, detail) = if !self.bag.is_full() {
            (LIFT, "Готовое лежит на земле — забери его")
        } else if self.focus.touch {
            let detail = "Нужное лежит на земле · лишнее возьми в рюкзаке и жми «бросить»";
            (CRAMMED, detail)
        } else {
            let detail = "Нужное лежит на земле · лишнее возьми в рюкзаке и жми Q";
            (CRAMMED, detail)
        };
        best.map(|(at, item)| Card::new(text, item, Some(at)).told(detail))
    }

    /// Нужное уже добыто и лежит рядом, но дальше, чем дотянется магнит: сперва поднять его, а не бежать за новым. А не
    /// влезло оно в рюкзак — освободить место: в Godot у дуг ядра карточка об этом молчала, и добытое копилось под лапами.
    fn pick_up_first(&self, card: Card) -> Card {
        let gathers = GATHERS.iter().any(|word| card.text.starts_with(word));
        if !gathers || self.bell_only {
            return card;
        }
        if let Some(spilled) = self.spilled(card.icon) {
            return card.after(spilled);
        }
        if self.bag.is_full() {
            return card;
        }
        // Послала за вещью — ведёт, пока та не полетит в лапы. Раньше котик топтался у самого края круга: шаг вперёд — и дело
        // сменилось, шаг назад — вернулось.
        let is_led = self.focus.lost == Some(card.icon);
        let edge = if is_led { -TILE } else { MISSED };
        let near = MAGNET * self.traits.magnet + edge;
        // Что выпало под самыми лапами, магнит притянет сам, и дальней вещи оно не заслоняет.
        match self.lost_beyond(self.hero.position, &[card.icon], near) {
            Some(lost) => card.after(lost),
            None => card,
        }
    }

    /// Вещь лежит на земле, потому что в рюкзаке ей нет места.
    fn spilled(&self, item: Item) -> Option<Card> {
        self.lacks_room(item).then(|| self.lost(item)).flatten()
    }

    /// В рюкзаке нет места тому, за чем идут. Рядом свой сундук — сперва разгрузиться, а далеко до него — освободить
    /// место, когда вещь уже лежит под лапами.
    fn crammed(&self, item: Item) -> Option<Card> {
        self.unload_card(item).or_else(|| self.spilled(item))
    }

    /// Такой вещи в рюкзаке места нет.
    fn lacks_room(&self, item: Item) -> bool {
        let most = u32::from(self.catalog.item(item).stack);
        let mut open = self.bag.slots.iter().take(self.bag.open());
        let fits = open.any(|slot| slot.item == item && slot.count < most);
        self.bag.is_full() && !fits
    }

    /// Из сундука берут в рюкзак, а он полон: сперва сложить лишнее, туда же. В Godot карточка звала брать дальше.
    fn make_space(&self, card: Card) -> Card {
        let takes = card.text.starts_with("Возьми ") && !card.send;
        if self.bell_only || !takes || !self.lacks_room(card.icon) {
            return card;
        }
        Card {
            text: CRAMMED.into(),
            ..card.told("Рюкзак полон: сложи лишнее в этот сундук")
        }
    }

    /// Добывать дальше незачем, если добытому нет места: сначала освободить его.
    fn gather(&self, card: Card) -> Card {
        match self.crammed(card.icon) {
            Some(first) => card.after(first),
            None => card,
        }
    }

    /// Сундук, к которому можно звать за вещью: свой или ничей. Ящики заказов служат своим
    /// делам, а о тайнике узнают, только открыв его.
    fn calls_to(&self, i: usize) -> Option<&Chest> {
        let building = &self.buildings[i];
        let chest = building.chest.as_ref()?;
        let own = chest.owner.is_none_or(|owner| owner == self.uid);
        let calls = building.kind == Kind::Chest && own && !self.is_treasure(building.cell);
        calls.then_some(chest)
    }

    /// Ближайший к точке сундук, где лежит вещь.
    fn chest_with(&self, item: Item, from: Vec2) -> Option<usize> {
        self.chest_with_any(&[item], from).map(|(chest, _)| chest)
    }

    /// То же для любой из этих вещей: сундук и что в нём нашлось.
    fn chest_with_any(&self, items: &[Item], from: Vec2) -> Option<(usize, Item)> {
        let found = |i: usize| {
            let mut slots = self.calls_to(i)?.slots.iter();
            let slot = slots.find(|slot| slot.count > 0 && items.contains(&slot.item))?;
            Some((i, slot.item))
        };
        let away =
            |(i, _): &(usize, Item)| middle(self.buildings[*i].cell).distance_squared_to(from);
        let chests = (0..self.buildings.len()).filter_map(found);
        chests.min_by(|a, b| away(a).total_cmp(&away(b)))
    }

    /// Свой сундук, где лежит вещь, которой не хватает `left` штук, и сколько её там. Склад не
    /// в счёт: на нём уже груз.
    fn own_chest(&self, item: Item, left: u32) -> Option<(usize, u32)> {
        let here = self.here();
        let mut best = None;
        let mut least = CHEST + 1;
        for (i, building) in self.buildings.iter().enumerate() {
            let chest = self.calls_to(i).filter(|chest| chest.owner.is_some());
            let away = apart(building.cell, here);
            let chest = chest.filter(|_| away < least && !self.is_stored(building.cell));
            let count = chest.map_or(0, |chest| chest.count_of(item));
            let (part, near) = PART;
            if left > 0 && (count >= left || count >= part && away <= near) {
                (best, least) = (Some((i, count)), away);
            }
        }
        best
    }

    /// Взять из своего сундука, а не добывать заново. Счёт допишет тот, кто спросил.
    fn chest_card(&self, item: Item, left: u32) -> Option<Card> {
        let (chest, count) = self.own_chest(item, left)?;
        let at = middle(self.buildings[chest].cell);
        let text = format!("Возьми из сундука · {}", self.catalog.item_name(item));
        let detail = format!("Лежит в твоём сундуке: {count}");
        Some(Card::new(text, item, Some(at)).told(detail))
    }
}

fn cell_at(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell { x, y }
}

fn middle(Cell { x, y }: Cell) -> Vec2 {
    center((x, y))
}

/// Сколько клеток между двумя, считая по большей стороне.
fn apart(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs().max((a.y - b.y).abs())
}
