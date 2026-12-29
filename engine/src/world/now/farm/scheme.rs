//! Схема автоматики на карточке «Сейчас» (scripts/world/scheme_goal.gd; docs/workers.md, § 4).
//!
//! Двору сейчас поможет страница тетради — карточка называет схему и причину, а нажатие открывает её. Призрак уже
//! стоит, значит, котик сам нажал «Построить по схеме», — карточка ведёт за деталями, за сырьём сразу на все и к
//! клеткам, куда их ставить.
//!
//! Игра ребёнка 23.12.2026: три удочки, корзина, копилки — и ни одного огонька за вечер. Строка ленты о схеме
//! мелькала раз за игру, а призрак сам не говорит, где взять датчик.

use super::{
    super::{
        apart,
        make::{self, Deed, DEPTH},
        middle,
        ore::vein,
        Card,
    },
    Step, Wait,
};
use crate::{
    catalog::{Item, Known},
    scheme::{kit, PAGES},
    world::{work::words::plural, GameWorld, Ghost, GhostCell},
    worldgen::Cell,
};
use alloc::{collections::BTreeMap, format, string::String, vec::Vec};

/// Дальше стольких клеток от постройки карточка сперва зовёт к ней: призрак встаёт рядом с котиком. И к клетке
/// призрака зовёт не дальше, пока собрано не всё.
const NEAR: i32 = 24;
/// Деталь и сырьё в сундуке вспоминает не дальше стольких клеток от призрака.
const CHEST: i32 = 40;
/// Сколько весят вставший блок и готовая деталь в счёте «дело сдвинулось»: деталь дороже своего сырья.
const PLACED: i32 = 10_000;
const PART: i32 = 500;

/// Что карточка помнит о схемах.
#[derive(Debug, Default)]
pub(super) struct Plan {
    /// Какую страницу тетради предлагает и какие уже предлагала: каждую — один раз за игру в этом мире.
    page: Option<usize>,
    offered: Vec<usize>,
    /// К какому призраку ведёт и давно ли дело стоит.
    ghost: Option<(String, Cell)>,
    wait: Wait,
}

impl Plan {
    /// Что предложить двору: первая схема советника, о которой карточка ещё не говорила. Пока стоит призрак — ничего:
    /// сперва достроить его.
    pub(super) fn next(&self, world: &GameWorld) -> Option<usize> {
        if world.ghost.is_some() {
            return None;
        }
        let mut advice = world.scheme_advice().into_iter();
        let fresh = advice.find(|advice| {
            advice.is_loud && advice.cell.is_some() && !self.offered.contains(&advice.page)
        });
        fresh.map(|advice| advice.page)
    }

    pub(super) fn offer(&mut self, world: &GameWorld) {
        self.page = self.next(world);
        self.offered.extend(self.page);
    }

    pub(super) fn step(&self, world: &GameWorld) -> Option<Step> {
        world.scheme_step(self.page?)
    }

    pub(super) fn has_offered(&self, page: usize) -> bool {
        self.offered.contains(&page)
    }

    /// Дело о своём призраке. `None` — его нет, он собран или слишком долго стоит без дела.
    pub(super) fn ghost_card(&mut self, world: &GameWorld) -> Option<Card> {
        let ghost = world.ghost.as_ref().filter(|ghost| ghost.pending() > 0);
        let mark = ghost.and_then(|ghost| Some((ghost.title.clone(), ghost.cells.first()?.cell)));
        if mark != self.ghost {
            (self.ghost, self.wait) = (mark, Wait::default());
        }
        let ghost = ghost?;
        // Стук вот-вот стихнет, а детали подождут.
        if world.knock_card().is_some() {
            return None;
        }
        let lack = world.ghost_lack();
        let wants = Wants::of(world, &lack);
        let done = done_of(ghost, &lack, &wants.raws);
        if self.wait.is_over(world.clock.seconds, done) {
            return None;
        }
        world.ghost_step(ghost, &lack, &wants)
    }
}

/// Сколько сделано: блоки, готовые детали, а недостающее сырьё — со знаком минус.
fn done_of(ghost: &Ghost, lack: &[(Item, u32)], raws: &[Raw]) -> i32 {
    let (all, left) = (ghost.cells.len() as i32, ghost.pending() as i32);
    let short: u32 = lack.iter().map(|&(_, count)| count).sum();
    let raws: u32 = raws.iter().map(|raw| raw.need - raw.have).sum();
    (all - left) * PLACED + (left - short as i32).max(0) * PART - raws as i32
}

/// Сырьё, которого не хватает.
struct Raw {
    item: Item,
    /// Для какой детали: первой, которой оно понадобилось.
    part: Item,
    have: u32,
    /// На все детали сразу, чтобы за медью спускаться один раз.
    need: u32,
}

/// Чего не хватает на детали призрака.
struct Wants<'a> {
    world: &'a GameWorld,
    known: Known,
    /// Что останется в рюкзаке, когда сделаны детали, которые уже посчитали.
    bag: BTreeMap<Item, u32>,
    /// Всё, чего нет в рюкзаке, от деталей к сырью, и для какой детали оно.
    all: Vec<(Item, Item)>,
    raws: Vec<Raw>,
}

impl<'a> Wants<'a> {
    fn of(world: &'a GameWorld, lack: &[(Item, u32)]) -> Self {
        let mut wants = Self {
            world,
            known: world.known(),
            bag: BTreeMap::new(),
            all: lack.iter().map(|&(part, _)| (part, part)).collect(),
            raws: Vec::new(),
        };
        for &(part, left) in lack {
            wants.expand(part, left, part, 0);
        }
        wants
    }

    /// Разобрать вещь по рецепту до сырья.
    fn expand(&mut self, item: Item, left: u32, part: Item, depth: u32) {
        let world = self.world;
        let is_raw = vein(item).is_some() || depth > DEPTH;
        let recipe = world.catalog.recipe_of(item, &self.known);
        let Some(recipe) = recipe.filter(|_| !is_raw) else {
            if let Some(raw) = self.raws.iter_mut().find(|raw| raw.item == item) {
                raw.need += left;
            } else {
                let have = world.bag.count_of(item);
                self.raws.push(Raw {
                    item,
                    part,
                    have,
                    need: have + left,
                });
            }
            return;
        };
        // Закрытая деталь сырья не просит: сперва её рецепт надо открыть. А рецепт слитка и стекла откроет само сырьё.
        if depth == 0 && !world.catalog.unlocked(recipe, &self.known) {
            return;
        }
        let times = left.div_ceil(u32::from(recipe.amount.max(1)));
        for &(input, count) in recipe.inputs() {
            let need = u32::from(count) * times;
            let bag = self.bag.entry(input);
            let free = bag.or_insert_with(|| world.bag.count_of(input));
            let short = need.saturating_sub(*free);
            *free -= need - short;
            if short == 0 {
                continue;
            }
            if !self.all.iter().any(|&(known, _)| known == input) {
                self.all.push((input, part));
            }
            self.expand(input, short, part, depth + 1);
        }
    }
}

impl GameWorld {
    /// Предложенная схема: издали — к постройке, которой она поможет, а рядом с ней — открыть страницу. `None` — двору
    /// она больше не нужна.
    fn scheme_step(&self, page: usize) -> Option<Step> {
        if self.ghost.is_some() {
            return None;
        }
        let advice = self.advice_of(page)?;
        let cell = advice.cell?;
        let text = format!("Схема «{}»", advice.title());
        let card = Card::new(text, Item::SENSOR, Some(middle(cell))).titled("Автоматика двора");
        let is_far = apart(cell, self.here()) > NEAR;
        let how = if is_far {
            format!("Иди к постройке: {}", self.station_name(cell))
        } else {
            "Открой схему на карточке".into()
        };
        let card = Card {
            scheme: (!is_far).then_some(page),
            ..card.told(format!("{how} · {}", advice.why))
        };
        Some(Step::new(card, 0))
    }

    /// Что сделать ради призрака: поставить блок, забрать деталь, сделать её или добыть сырьё.
    fn ghost_step(&self, ghost: &Ghost, lack: &[(Item, u32)], wants: &Wants) -> Option<Card> {
        let title = format!("Схема «{}»", ghost.title);
        let (all, left) = (ghost.cells.len() as u32, ghost.pending() as u32);
        let card = |text: String, item, at| {
            let card = Card::new(text, item, at).titled(&title);
            Card {
                counter: "Блоки",
                ..card.counted(all - left, all)
            }
        };
        let name = |item| self.catalog.item_name(item);
        let part = |item| {
            let card = card(format!("Деталь схемы · {}", name(item)), item, None);
            Card {
                aim: Some(item),
                ..card
            }
        };
        if let Some(spot) = self.ghost_spot(ghost, lack.is_empty()) {
            let (text, detail) = if self.is_blocked(spot) {
                let detail = "Убери то, что стоит в красной клетке";
                ("Освободи место для схемы", detail.into())
            } else {
                let detail = format!("Сюда встанет: {}", name(spot.item));
                ("Нажми на призрак", detail)
            };
            let at = Some(middle(spot.cell));
            return Some(card(text.into(), spot.item, at).told(detail));
        }
        // Деталь уже есть, а в рюкзак не влезла: так бывает и с заказом у кузнеца.
        let mut lost = lack.iter().filter_map(|&(item, _)| {
            let lost = self.lost(item)?;
            Some(part(item).after(lost))
        });
        if let Some(card) = lost.next() {
            return Some(card);
        }
        if let Some((chest, item, aim)) = self.ghost_chest(ghost.cells[0].cell, &wants.all) {
            let text = format!("Возьми из сундука · {}", name(item));
            let at = Some(middle(self.buildings[chest].cell));
            return Some(Card {
                aim: Some(aim),
                ..card(text, item, at).told("Пригодится для схемы")
            });
        }
        // Сперва то, что можно сделать сразу, потом — на что сырьё лежит в своём сундуке подальше.
        let open = lack.iter().filter(|&&(item, _)| self.can_craft(item));
        let steps = open.filter_map(|&(item, left)| {
            let step = self.make_step(item, left, 0, false)?;
            let place = match step.deed {
                Deed::Make(..) => 0,
                Deed::Fetch { chest: Some(_), .. } => 1,
                Deed::Fetch { chest: None, .. } => return None,
            };
            Some((place, item, step))
        });
        if let Some((_, item, step)) = steps.min_by_key(|&(place, ..)| place) {
            return Some(self.take_step(part(item), step, &[]));
        }
        // За деталями ещё идти, а рыбок на заказ у кузнеца хватает: нажатие на карточку откроет страницу схемы с
        // кнопкой «Детали за …».
        let order = self.ghost_order(lack, &ghost.title);
        // За сырьём — сперва туда, где оно ближе к траве.
        let depth = |raw: &&Raw| match vein(raw.item) {
            Some(_) => self.ore_depth(raw.item, self.here().x),
            None => 0,
        };
        if let Some(raw) = wants.raws.iter().min_by_key(depth) {
            let step = make::Step {
                deed: Deed::Fetch {
                    item: raw.item,
                    have: raw.have,
                    need: raw.need,
                    chest: None,
                },
                aim: None,
                dark: false,
            };
            // Оно уже лежит на земле — поднять, а не заказывать.
            let order = order.filter(|_| self.spilled(raw.item).is_none());
            let (page, price) = order.unzip();
            let price = price.map(|price| format!("или закажи за {price}"));
            let card = self.take_step(part(raw.part), step, price.as_slice());
            return Some(Card {
                scheme: page,
                ..card
            });
        }
        let shut = lack.iter().rev().map(|&(item, _)| item);
        let shut = shut.into_iter().find(|&item| !self.can_craft(item))?;
        let ways = self.catalog.ways(shut, &self.known());
        let way = ways.into_iter().next().unwrap_or_default();
        // Находок в списке много, а рыбки уже есть: заказ — в начале строки, её конец в кадр не влезает.
        let (page, price) = order.unzip();
        let how = match price {
            Some(price) => format!("Открой схему на карточке · Детали за {price} · {way}"),
            None => way,
        };
        Some(Card {
            aim: None,
            scheme: page,
            ..part(shut).told(how)
        })
    }

    /// Клетка призрака, куда пора ставить: деталь для неё в рюкзаке, а котик рядом или собрано уже всё (`is_ready`).
    /// Свободные раньше занятых, ближние раньше дальних.
    fn ghost_spot<'a>(&self, ghost: &'a Ghost, is_ready: bool) -> Option<&'a GhostCell> {
        let away = |spot: &GhostCell| apart(spot.cell, self.here());
        let spots = ghost.cells.iter().filter(|spot| {
            let waits = !spot.is_done && !self.is_fitted(spot);
            waits && self.bag.count_of(spot.item) > 0 && (is_ready || away(spot) <= NEAR)
        });
        spots.min_by_key(|spot| (self.is_blocked(spot), away(spot)))
    }

    /// Что из `all` лежит в своём или ничьём сундуке у призрака: сундук, вещь и для какой детали она. Готовая деталь
    /// раньше сырья, ближний сундук раньше дальнего. Груз на складе не в счёт: он улетит на котолёте.
    fn ghost_chest(&self, from: Cell, all: &[(Item, Item)]) -> Option<(usize, Item, Item)> {
        all.iter().find_map(|&(item, part)| {
            let is_cargo = self.voyage.cargo.iter().any(|line| line.item == item);
            let away = |&i: &usize| apart(self.buildings[i].cell, from);
            let chests = (0..self.buildings.len()).filter(|i| {
                let chest = self.calls_to(*i);
                let has = chest.is_some_and(|chest| chest.count_of(item) > 0);
                has && away(i) <= CHEST && !(is_cargo && self.is_stored(self.buildings[*i].cell))
            });
            Some((chests.min_by_key(away)?, item, part))
        })
    }

    /// Кузнец пришлёт всё, чего не хватает: страница этой схемы и цена словами. `None` — не хватает рыбок, сегодня он
    /// уже слал или схема не из тетради.
    fn ghost_order(&self, lack: &[(Item, u32)], title: &str) -> Option<(usize, String)> {
        let cost = kit::sum(&kit::parts(lack));
        let has_fish = self.purse.fish.unwrap_or(0) >= i64::from(cost);
        let can_order = (1..=kit::MOST).contains(&cost) && has_fish && self.can_take_kit();
        let page = PAGES.iter().position(|page| page.title == title);
        let fish = plural(cost.into(), ["рыбку", "рыбки", "рыбок"]);
        Some((page.filter(|_| can_order)?, format!("{cost} {fish}")))
    }
}
