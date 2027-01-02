//! Где взять вещь, которой не хватает, и из чего её сделать (`Voyage._make_step`, `_with_make`,
//! `_source_words` из scripts/world/voyage.gd).

use super::{middle, ore::vein, Card};
use crate::{
    catalog::Item,
    math::Vec2,
    terrain::WIDTH,
    words::{capital, small},
    world::{harvest::waiting, GameWorld, Plant},
    worldgen::{Cell, PlantKind},
};
use alloc::{format, string::String, vec, vec::Vec};

/// Столько шагов рецепта карточка разбирает: панель из слитка, слиток из руды.
pub(super) const DEPTH: u32 = 2;
/// Дальше стольких шагов до ближнего дерева карточка напомнит о семечке в рюкзаке: срубленная
/// роща сама не вернётся.
const FAR: i32 = 100;

/// Столько ростков сажают, когда деревьев не осталось, и не ближе стольких столбцов к лагерю.
const GROVE: usize = 3;
const YARD: i32 = 20;

/// Ближайшее действие ради вещи, которую делают лапками.
pub(super) struct Step {
    pub(super) deed: Deed,
    /// Всё это ради грядки или коллектора, на которых вырастет волокно.
    pub(super) aim: Option<Item>,
    /// Грядка уже стоит, но в темноте.
    pub(super) dark: bool,
}

pub(super) enum Deed {
    /// Всё есть, выйдет столько штук.
    Make(Item, u32),
    /// Не хватает сырья. Может, оно лежит в своём сундуке, и вот сколько его там.
    Fetch {
        item: Item,
        have: u32,
        need: u32,
        chest: Option<(usize, u32)>,
    },
}

impl GameWorld {
    /// Что сделать ради `left` штук этой вещи. `keep` — сырьё, которое само нужно для груза,
    /// не тратить. `None` — вещь растёт, копается или ждёт чертежа.
    pub(super) fn make_step(&self, item: Item, left: u32, depth: u32, keep: bool) -> Option<Step> {
        if item == Item::SPORE_FIBER {
            let bed = self.near_bed();
            let dark = bed.is_some_and(|bed| self.wants_collector(bed));
            let part = match bed {
                None if self.bag.count_of(Item::SPORE_BED) == 0 => Some(Item::SPORE_BED),
                _ if dark => Some(Item::COLLECTOR),
                _ => None,
            };
            if let Some(part) = part {
                let step = self.make_step(part, 1, depth, false)?;
                return Some(Step {
                    aim: Some(part),
                    dark: dark || step.dark,
                    ..step
                });
            }
        }
        let known = self.known();
        let recipe = self.catalog.recipe_of(item, &known)?;
        if left == 0 || vein(item).is_some() || !known.has_blueprint(item) {
            return None;
        }
        let amount = u32::from(recipe.amount.max(1));
        let times = left.div_ceil(amount);
        let mut best = None;
        let mut least = i32::MAX;
        for &(input, count) in recipe.inputs() {
            let kept = if keep { self.short_cargo(input) } else { 0 };
            let need = u32::from(count) * times + kept;
            let have = self.bag.count_of(input);
            if have >= need {
                continue;
            }
            let chest = self.own_chest(input, need - have);
            let raw = Step {
                deed: Deed::Fetch {
                    item: input,
                    have,
                    need,
                    chest,
                },
                aim: None,
                dark: false,
            };
            if chest.is_some() {
                return Some(raw);
            }
            let deeper =
                (depth < DEPTH).then(|| self.make_step(input, need - have, depth + 1, keep));
            let step = deeper.flatten().unwrap_or(raw);
            // Сначала то, что ближе к траве: уголь — по дороге к кристаллу.
            let deep = match step.deed {
                Deed::Make(..) => -1,
                Deed::Fetch { item, .. } if vein(item).is_none() => 0,
                Deed::Fetch { item, .. } => self.ore_depth(item, self.here().x),
            };
            if deep < least {
                (best, least) = (Some(step), deep);
            }
        }
        best.or(Some(Step {
            deed: Deed::Make(item, times * amount),
            aim: None,
            dark: false,
        }))
    }

    /// За чем идут прямо сейчас ради `left` штук этого груза: за ним самим, за сырьём или за частью.
    pub(super) fn next_piece(&self, item: Item, left: u32) -> Item {
        if self.source_plant(item).is_some() {
            return item;
        }
        match self.make_step(item, left, 0, true).map(|step| step.deed) {
            Some(Deed::Make(part, _) | Deed::Fetch { item: part, .. }) => part,
            None => item,
        }
    }

    /// Где взять вещь, о которой карточка: счёт на ней уже есть. Чего не найти готовым, то
    /// делают лапками. `tail` — чем закончить строку, `keep` — как у [`Self::make_step`].
    pub(super) fn find(&self, card: Card, tail: &[String], keep: bool) -> Card {
        let item = card.icon;
        if let Some(put) = self.light_card(item) {
            return card.after(put);
        } else if let Some(baked) = self.bake_card(&card, tail) {
            return baked;
        }
        if let Some(sow) = self.sow_card().filter(|_| item == Item::LOG) {
            return card.after(sow);
        }
        let plant = self.source_plant(item);
        let left = card.need.saturating_sub(card.have);
        let step = match plant {
            None => self.make_step(item, left, 0, keep),
            Some(_) => None,
        };
        let at = self.source_at(item, plant);
        let card = Card { at, ..card };
        let Some(step) = step else {
            let how = self.source_words(item, plant);
            let how = Some(how).filter(|how| !how.is_empty());
            let words: Vec<String> = how.into_iter().chain(tail.iter().cloned()).collect();
            return self.gather(card.told(words.join(" · ")));
        };
        self.take_step(card, step, tail)
    }

    /// Этот шаг на карточке о вещи: рецепт или сырьё и дорога к нему.
    pub(super) fn take_step(&self, mut card: Card, step: Step, tail: &[String]) -> Card {
        let item = card.icon;
        let Step { deed, aim, dark } = step;
        let mut words = match deed {
            Deed::Make(part, count) => {
                // Сделанное не влезло в рюкзак и легло под лапы: сырьё на второе такое карточка собирать не зовёт.
                let spilled = self.spilled(part).filter(|_| !self.bell_only);
                if let Some(spilled) = spilled {
                    return card.after(spilled);
                }
                card.make = Some(part);
                let name = self.catalog.item_name(part).to_lowercase();
                vec![if part == item {
                    "Открой рецепт на карточке".into()
                } else {
                    format!("Сделай лапками: {name} ×{count}")
                }]
            }
            Deed::Fetch {
                item: raw,
                have,
                need,
                chest,
            } => {
                let sow = || self.sow_card().filter(|_| raw == Item::LOG);
                let first = self.crammed(raw).or_else(|| self.light_card(raw));
                let first = first.or_else(sow);
                if let Some(first) = first {
                    return card.after(first);
                }
                let mut words = vec![format!("{} {have}/{need}", self.catalog.item_name(raw))];
                let how = match chest {
                    Some((chest, count)) => {
                        card.at = Some(middle(self.buildings[chest].cell));
                        format!("Лежит в твоём сундуке: {count}")
                    }
                    None => {
                        let bush = self.source_plant(raw);
                        card.at = self.source_at(raw, bush);
                        self.source_words(raw, bush)
                    }
                };
                words.extend(Some(how).filter(|how| !how.is_empty()));
                words
            }
        };
        if dark {
            words.push("Нет белого луча".into());
        }
        words.extend_from_slice(tail);
        if let Some(aim) = aim.filter(|_| card.make != aim) {
            let name = self.catalog.item_name(aim);
            words[0] = format!("{name}: {}", small(&words[0]));
        }
        card.told(words.join(" · "))
    }

    /// Как добыть вещь: на растении, в жиле, лапками.
    fn source_words(&self, item: Item, plant: Option<usize>) -> String {
        if let Some((words, _)) = self.treeless().filter(|_| item == Item::LOG) {
            return words.into();
        }
        if item == Item::LOG && self.is_grove_far(plant) {
            return "Деревья далеко · посади семечко".into();
        }
        let known = self.known();
        if item == Item::SPORE_FIBER {
            let Some(bed) = self.near_bed() else {
                let bed = Item::SPORE_BED;
                let name = self.catalog.item_name(bed);
                let how = if self.bag.count_of(bed) > 0 {
                    bed.note().about.into()
                } else {
                    self.catalog.how_to_get(bed, &known)
                };
                return format!("{name}: {}", how.to_lowercase());
            };
            return self.bed_words(bed).0;
        }
        let hint = plant.and_then(|plant| hint(self.plants[plant].kind));
        if let Some(hint) = hint {
            hint.into()
        } else if vein(item).is_some() {
            capital(&self.ore_words(item))
        } else if let Some(unripe) = self.unripe_plant(item) {
            let waits = waiting(self.plants[unripe].kind);
            format!("{} · Подожди рядом", capital(waits))
        } else {
            capital(&self.catalog.how_to_get(item, &known))
        }
    }

    /// Куда идти за вещью: к растению, к жиле или никуда.
    fn source_at(&self, item: Item, plant: Option<usize>) -> Option<Vec2> {
        if item == Item::SPORE_FIBER {
            return self.near_bed().map(|bed| self.bed_words(bed).1);
        } else if let Some((_, at)) = self.treeless().filter(|_| item == Item::LOG) {
            return at;
        }
        match plant.or_else(|| self.unripe_plant(item)) {
            Some(plant) => Some(trunk(&self.plants[plant])),
            None => self.ore_at(item),
        }
    }

    // ------------------------------------------------------------------ РАСТЕНИЯ

    /// Ближайшее по дороге растение, которое подходит. В сад соседей по ярмарке карточка не зовёт: там ничего не отдадут, а
    /// в Godot она звала.
    fn near_plant(&self, fits: impl Fn(usize, &Plant) -> bool) -> Option<usize> {
        let here = self.here();
        let steps = |plant: &Plant| {
            let (x, y) = plant.stands();
            self.land.way_steps(here, Cell { x, y })
        };
        let ours = |plant: &Plant| self.bell_only || self.orchard_of(plant).is_none();
        let all = self.plants.iter().enumerate();
        let grown = all.filter(|(_, plant)| plant.is_grown(self.clock.seconds) && ours(plant));
        let fits = grown.filter(|&(i, plant)| fits(i, plant));
        let near = fits.map(|(i, plant)| (i, steps(plant)));
        near.min_by_key(|&(_, steps)| steps).map(|(i, _)| i)
    }

    /// Дерево, с которого падают брёвна. Яблоню двора карточка рубить не зовёт: ею угощают Пушка. А дерево у самого крыльца
    /// друзей — только когда других нет. Сам котик может срубить любое.
    pub(super) fn near_tree(&self) -> Option<usize> {
        let own = self.yard_apple;
        let falls =
            |i: usize, plant: &Plant| plant.kind.is_tree() && !plant.anchor && Some(i) != own;
        let is_apart = |plant: &Plant| {
            let (x, y) = plant.stands();
            !self.is_by_lodge(Cell { x, y })
        };
        let apart = self.near_plant(|i, plant| falls(i, plant) && is_apart(plant));
        apart.or_else(|| self.near_plant(falls))
    }

    /// Деревья, которые дадут брёвна, когда подрастут, и те, что уже выросли.
    fn trees(&self) -> impl Iterator<Item = &Plant> {
        let own = self.yard_apple;
        let all = self.plants.iter().enumerate();
        let all = all.filter(move |&(i, plant)| plant.alive && !plant.anchor && Some(i) != own);
        let all = all
            .map(|(_, plant)| plant)
            .filter(|plant| logs(plant.kind) > 0);
        all.filter(|plant| self.orchard_of(plant).is_none())
    }

    /// Рубить нечего: слова об этом и росток, у которого ждать. `None` — деревья есть. В Адском и Костяном краю их считаные,
    /// и в Godot карточка без стрелки звала рубить дерево, которого нет.
    pub(super) fn treeless(&self) -> Option<(&'static str, Option<Vec2>)> {
        if self.bell_only || self.near_tree().is_some() {
            return None;
        }
        let here = self.hero.position;
        let far = |plant: &&Plant| plant.root.distance_squared_to(here);
        let young = self.trees().min_by(|a, b| far(a).total_cmp(&far(b)));
        Some(match young {
            Some(plant) => ("Дерево ещё растёт · Подожди рядом", Some(trunk(plant))),
            None if self.has_tree_seed() => ("Деревьев не осталось · Посади семечко", None),
            None => ("Деревьев не осталось · Новые взойдут на рассвете", None),
        })
    }

    /// Рубить нечего, а в рюкзаке семечко дерева: где его посадить. Роща — из трёх ростков, дальше их ждут.
    pub(super) fn sow_card(&self) -> Option<Card> {
        self.treeless().filter(|_| self.trees().count() < GROVE)?;
        let slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        let mut seeds =
            slots.filter_map(|slot| Some((slot.item, PlantKind::from_seed(slot.item)?)));
        let (seed, kind) = seeds.find(|&(_, kind)| logs(kind) > 0)?;
        let card = Card::new("Посади семечко", seed, Some(self.sow_place(kind)?));
        Some(Card {
            paw: Some(seed),
            ..card.told("Деревьев не осталось: из него вырастет новое")
        })
    }

    /// Ближнее место для такого семечка: ростку нужны трава или земля и небо над ним, а двору — ровное место под
    /// котолёт.
    pub(super) fn sow_place(&self, kind: PlantKind) -> Option<Vec2> {
        let here = self.here().x;
        let camp = self.land.camp.x;
        let fits = |&cell: &Cell| {
            (cell.x - camp).abs() > YARD
                && self.can_sow(kind, cell).is_ok()
                && self.is_nobodys(cell)
                && !self.land.beside_village(cell.x, 1)
        };
        let columns = (0..=FAR).flat_map(|step| [here + step, here - step]);
        let columns = columns.filter(|x| (2..WIDTH as i32 - 2).contains(x));
        let mut cells = columns.map(|x| Cell {
            x,
            y: self.land.grass(x) - 1,
        });
        cells.find(fits).map(middle)
    }

    /// Хватит ли в этом краю брёвен ещё на столько, если сперва отложить на склад и груз.
    pub(super) fn spares_logs(&self, count: u32) -> bool {
        let voyage = &self.voyage;
        let board = match voyage.board {
            None => self.input(Item::STORAGE, Item::LOG),
            Some(_) => 0,
        };
        let cargo = voyage.cargo.iter().filter(|line| line.item == Item::LOG);
        let cargo: u32 = cargo.map(|line| line.short()).sum();
        let standing: u32 = self.trees().map(|plant| logs(plant.kind)).sum();
        self.bell_only || self.bag.count_of(Item::LOG) + standing >= count + board + cargo
    }

    /// Растение, с которого берут вещь: брёвна — с любого дерева, плоды — где они созрели,
    /// семечко — с того, что рубят.
    pub(super) fn source_plant(&self, item: Item) -> Option<usize> {
        if item == Item::LOG {
            return self.near_tree();
        }
        // Колосок и шишка — и плод, и семечко: в Godot стрелка вела и к незрелым, рубить их.
        let is_picked = !self.bell_only && PlantKind::bears(item);
        self.near_plant(|_, plant| {
            let breed = plant.kind.breed();
            let ripe = breed.fruit == item && plant.fruit > 0;
            ripe || !is_picked && breed.seed == item && !plant.anchor
        })
    }

    /// Всё обобрано, а новое ещё зреет: ближнее растение, которое его даст. В Godot стрелка пропадала, и карточка звала
    /// срезать колоски, которых нет.
    fn unripe_plant(&self, item: Item) -> Option<usize> {
        if self.bell_only || self.source_plant(item).is_some() {
            return None;
        }
        self.near_plant(|_, plant| plant.kind.breed().fruit == item)
    }

    /// Растёт ли в этом краю то, с чего берут вещь. Спелое ли, не спрашиваем: обобранный куст
    /// скоро снова в цвету, и карточка не должна прыгать туда и обратно.
    pub(super) fn grows_here(&self, item: Item) -> bool {
        let alive = self.plants.iter().filter(|plant| plant.alive);
        alive.into_iter().any(|plant| {
            let breed = plant.kind.breed();
            let felled = breed.seed == item || item == Item::LOG && plant.kind.is_tree();
            breed.fruit == item || felled && !plant.anchor
        })
    }

    /// Сколько брёвен дадут молодые деревья у склада, когда вырастут.
    pub(super) fn growing_logs(&self, from: Cell) -> u32 {
        let seconds = self.clock.seconds;
        let young = self.plants.iter().filter(|plant| {
            let near = (plant.stands().0 - from.x).abs() <= FAR;
            plant.alive && !plant.is_grown(seconds) && !plant.anchor && near
        });
        young.map(|plant| logs(plant.kind)).sum()
    }

    /// Рядом всё вырублено, а в рюкзаке лежит семечко дерева.
    fn is_grove_far(&self, tree: Option<usize>) -> bool {
        let near = tree.is_some_and(|tree| {
            let (x, y) = self.plants[tree].stands();
            self.land.way_steps(self.here(), Cell { x, y }) <= FAR
        });
        !near && self.has_tree_seed()
    }

    /// В рюкзаке лежит семечко дерева.
    fn has_tree_seed(&self) -> bool {
        let slots = self.bag.slots.iter().filter(|slot| !slot.is_empty());
        let mut kinds = slots.filter_map(|slot| PlantKind::from_seed(slot.item));
        kinds.any(|kind| logs(kind) > 0)
    }
}

/// Сколько брёвен падает со взрослого дерева. У гриба это ножка, а не шляпка.
fn logs(kind: PlantKind) -> u32 {
    let wood = kind.breed().wood.iter();
    let logs = wood.filter(|(item, _)| *item == Item::LOG);
    logs.map(|&(_, count)| count).sum()
}

/// Где у растения ствол, у которого сработает E.
pub(super) fn trunk(plant: &Plant) -> Vec2 {
    plant.root.offset(0.0, -10.0)
}

/// Что сделать у низкого растения.
fn hint(kind: PlantKind) -> Option<&'static str> {
    Some(match kind {
        PlantKind::Wheat => "Срезать колоски",
        PlantKind::Nest => "Взять яйца",
        PlantKind::Cow => "Подоить коровку",
        PlantKind::Boletus => "Собрать грибы",
        _ => return None,
    })
}
