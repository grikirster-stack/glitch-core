//! E у норы (`WormBurrow.interact`): погладить своего червя, надеть на него снаряжение, украсить нору
//! чешуйкой или позвать червя в пустую.

use super::{
    gear_item,
    words::{unlocked, DECOR},
    Lack, Mood, HUG,
};
use crate::{
    body::center,
    catalog::{
        balance::{PET_DECOR_MAX, PET_GEAR_LEVEL},
        Item,
    },
    inventory::Stack,
    sound::Sound,
    world::GameWorld,
};
use alloc::format;

/// Столько секунд видно сердечко, когда червя погладили или украсили его нору.
const PET: f64 = 1.2;
/// За столько секунд второе E переселит червя.
const CALL: f64 = 4.0;

impl GameWorld {
    pub(in crate::world) fn visit_burrow(&mut self, i: usize) {
        let Some(home) = self.burrow(i) else {
            return;
        };
        let is_own = home.is_of(self.uid);
        let Some(worm) = &home.worm else {
            if is_own || home.owner.is_none() {
                if !self.decorate_burrow(i) {
                    self.call_worm(i);
                }
            } else {
                let nick = match home.nick.as_str() {
                    "" => "".into(),
                    nick => format!(" — {nick}"),
                };
                self.said.push(format!("Это нора другого котика{nick}."));
            }
            return;
        };
        if !is_own {
            let nick = match home.nick.as_str() {
                "" => "по соседству",
                nick => nick,
            };
            let words = format!("Здесь живёт {} — червь котика {nick}.", worm.nick());
            return self.said.push(words);
        }
        if self.equip_worm(i) || self.decorate_burrow(i) {
            return;
        }
        let Some(home) = self.burrow_mut(i) else {
            return;
        };
        home.hug = PET;
        self.hear_at(self.buildings[i].cell, Sound::CatMeow, -12.0, 1.6);
        let Some(worm) = self.burrow(i).and_then(|home| home.worm.as_ref()) else {
            return;
        };
        if (worm.mood, worm.lack) == (Mood::Waits, Some(Lack::Gear)) {
            // Что это за снаряжение и что делать сейчас.
            let help = worm.gear_help(&self.catalog, self.worm_needs(i).max(1));
            return self.said.extend(help);
        }
        let status = self.worm_status(i);
        self.said.extend(status);
    }

    /// Позвать ближайшего своего червя, который дома. Нора могла ждать и нового: тогда переезд — по второму E.
    fn call_worm(&mut self, i: usize) {
        let at = |i: usize| {
            let cell = self.buildings[i].cell;
            center((cell.x, cell.y))
        };
        let count = self.own_worms().count();
        let away = |&(n, _): &(usize, _)| at(n).distance_to(at(i));
        let at_home = self.own_worms().filter(|(_, worm)| !worm.is_away());
        let near = at_home.min_by(|a, b| away(a).total_cmp(&away(b)));
        let Some((from, worm)) = near else {
            let nick = self.own_worms().next().map(|(_, worm)| worm.nick());
            let words = match nick {
                Some(nick) => format!("{nick} в рейсе. Позови его, когда вернётся."),
                None => {
                    "Нора пуста. Найди червя в глубине и угости его три раза — он поселится здесь."
                        .into()
                }
            };
            return self.said.push(words);
        };
        let nick = worm.nick();
        let has_room = count < self.worm_limit();
        let Some(home) = self.burrow_mut(i) else {
            return;
        };
        if has_room && home.call <= 0.0 {
            home.call = CALL;
            return self.said.push(format!(
                "Нора ждёт нового червя. Переселить сюда {nick} — нажми E ещё раз."
            ));
        }
        home.call = 0.0;
        self.move_worm(from, i);
        self.hear_at(self.buildings[i].cell, Sound::Pickup, -8.0, 1.2);
        self.said.push(format!("{nick} переехал в эту нору!"));
    }

    /// Червь переезжает с рейсами и снаряжением, украшения остаются норе.
    fn move_worm(&mut self, from: usize, to: usize) {
        let Some(old) = self.burrow_mut(from) else {
            return;
        };
        let (owner, nick, coat) = (old.owner, old.nick.clone(), old.coat);
        let Some(mut worm) = old.worm.take() else {
            return;
        };
        (worm.told_hunger, worm.told_gear, worm.cargo) = (false, 0, Item::NONE);
        worm.settle();
        if let Some(new) = self.burrow_mut(to) {
            (new.owner, new.nick, new.coat) = (owner, nick, coat);
            (new.worm, new.hug) = (Some(worm), HUG);
        }
        for i in [from, to] {
            self.buildings[i].progress = 0.0;
        }
    }

    /// Снаряжение из лапы. `true` — E занято им: червь его надел или не может, и вот почему.
    fn equip_worm(&mut self, i: usize) -> bool {
        let held = self.bag.selected_stack().item;
        let Some(layer) = (1..=2).find(|&layer| gear_item(layer) == held) else {
            return false;
        };
        let Some(worm) = self.burrow(i).and_then(|home| home.worm.as_ref()) else {
            return false;
        };
        let (nick, gear) = (worm.nick(), worm.gear);
        let name = |layer| self.catalog.item_name(gear_item(layer)).to_lowercase();
        let need = PET_GEAR_LEVEL[usize::from(layer)];
        let refusal = if gear >= layer {
            Some(format!("У {nick} уже есть {}.", name(gear)))
        } else if i32::from(worm.level()) < need {
            let left = worm.grows_in().unwrap_or(0);
            Some(format!("{nick} ещё мал для этого: {} впору червю {need}-го уровня. До роста рейсов: {left}.", name(layer)))
        } else if worm.is_away() {
            Some(format!("{nick} в рейсе. Надень, когда вернётся."))
        } else {
            None
        };
        if let Some(refusal) = refusal {
            self.said.push(refusal);
            return true;
        }
        let tool = name(layer);
        let goods = unlocked(&self.catalog, layer);
        self.spend(1);
        if gear > 0 {
            // Прежнее снаряжение возвращается хозяину.
            let left = self.bag.add(&self.catalog, Stack::new(gear_item(gear), 1));
            let cell = self.buildings[i].cell;
            self.spill(left, center((cell.x, cell.y)).offset(0., -6.), false);
        }
        if let Some(home) = self.burrow_mut(i) {
            home.hug = HUG;
            if let Some(worm) = &mut home.worm {
                (worm.gear, worm.told_gear) = (layer, 0);
            }
        }
        self.hear_at(self.buildings[i].cell, Sound::PlaceMachine, -8.0, 1.3);
        self.said.push(format!(
            "{nick} надел {tool}! Теперь в ящике червя можно выбрать: {goods}."
        ));
        true
    }

    /// Чешуйка из лапы — следующее украшение. `true` — E занято ею.
    fn decorate_burrow(&mut self, i: usize) -> bool {
        if self.bag.selected_stack().item != Item::WORM_SCALE {
            return false;
        }
        let Some(home) = self.burrow_mut(i) else {
            return false;
        };
        if i32::from(home.decor) >= PET_DECOR_MAX {
            self.said.push("Нора уже украшена целиком.".into());
            return true;
        }
        home.decor += 1;
        home.hug = PET;
        let count = home.decor;
        self.spend(1);
        self.hear_at(self.buildings[i].cell, Sound::Place, -10.0, 1.4);
        let name = DECOR[usize::from(count) - 1];
        self.said.push(format!(
            "Нора украшена: {name} ({count} из {PET_DECOR_MAX})."
        ));
        true
    }
}
