//! Элитры в рюкзаке и фейерверк в лапах (`has_elytra`, `_firework_input` и `_salute` из
//! scripts/entities/player.gd). F или правая кнопка с фейерверком в лапе пускает ракету: с элитрами она
//! несёт котика вверх, а без них взлетает сама.

use super::{clock::STEP, GameWorld, Input};
use crate::{
    catalog::{balance::FIREWORK_COOLDOWN, Item},
    hero::SIZE,
    math::Vec2,
    sound::Sound,
    state::State,
};

/// Фейерверк, который взлетел на последнем шаге.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Firework {
    /// Салют из этой точки. Узор выбирает город, а у ракеты из лап он случайный.
    Salute { at: Vec2, look: Option<i64> },
    /// Хлопок прямо здесь, без ракеты: над воротами и кольцом.
    Burst { at: Vec2, look: i64 },
    /// Ракета за спиной у котика на этом месте.
    Boost(usize),
}

impl Firework {
    /// Откуда и какой салют взлетел.
    pub fn salute(self) -> Option<(Vec2, Option<i64>)> {
        match self {
            Self::Salute { at, look } => Some((at, look)),
            Self::Burst { .. } | Self::Boost(_) => None,
        }
    }
}

/// Что мир помнит о ракетах котика.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Fuse {
    /// Клавишу ещё не отпустили: одно нажатие — одна ракета.
    is_held: bool,
    /// Через сколько секунд можно пустить следующую.
    rest: f64,
}

impl GameWorld {
    /// С элитрами прыжок в воздухе раскрывает крылья. Лежать они могут в любой ячейке.
    pub fn has_wings(&self) -> bool {
        self.bag.count_of(Item::ELYTRA) > 0
    }

    pub(super) fn light_rocket(&mut self, input: Input) {
        self.fuse.rest = (self.fuse.rest - STEP).max(0.0);
        let in_hand = self.bag.selected_stack().item == Item::FIREWORK;
        let is_held = input.rocket || in_hand && input.hands.place;
        let was_held = core::mem::replace(&mut self.fuse.is_held, is_held);
        let waits = self.fuse.rest > 0.0 || self.hero.indoors || input.busy;
        if !is_held || was_held || waits {
            return;
        }
        let has_wings = self.has_wings();
        if self.bag.count_of(Item::FIREWORK) == 0 {
            if has_wings {
                self.said
                    .push("Фейерверков нет. Уголь + цветок — два фейерверка".into());
            }
            return;
        }
        self.fuse.rest = FIREWORK_COOLDOWN;
        if in_hand {
            self.bag.spend_held();
        } else {
            self.bag.remove(Item::FIREWORK, 1);
        }
        if !has_wings || !self.hero.can_glide(&self.space()) {
            let hero = &self.hero;
            let paws = Vec2::new(f64::from(hero.facing) * 4.0, -SIZE.y() * 0.5);
            let at = hero.position + paws;
            self.fireworks.push(Firework::Salute { at, look: None });
            self.hear(Sound::FireworkWhoosh, -6.0, 0.95);
            return;
        }
        self.hear(Sound::FireworkWhoosh, -4.0, 1.15);
        if self.hero.boost() {
            self.hear_wings(true);
        }
        self.fireworks.push(Firework::Boost(self.seated()));
    }
}
