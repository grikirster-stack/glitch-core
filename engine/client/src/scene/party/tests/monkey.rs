//! Две обезьянки на одном проводе: Мура открыла мир, Пушок у неё в гостях, и оба жмут всё подряд. Пакеты
//! теряются и опаздывают, провод рвётся, Пушок уходит и стучится снова, Мура закрывает мир и открывает его из
//! файла, а игра то у одного, то у обоих спотыкается. Мир у обоих обязан быть один: ни разу он не разойдётся.
//!
//! Настройки те же, что у остальных обезьянок: `MONKEY_SEED`, `MONKEY_RUNS` и `MONKEY_STEPS`.
#[path = "../../../../tests/monkey/paws.rs"]
mod paws;
#[path = "../../../../../tests/monkey/yard.rs"]
mod yard;
mod game {
    pub use crate::{Action, App, Button, Device, Gamepad, Screen, MIDDLE, SECOND};
}

use super::*;
use mur_glitch_core::world::FairRule;
use paws::Paws;
use std::net::Ipv4Addr;
use yard::{furnish_row, seeds, setting, Dice, Tale};

struct Two {
    dice: Dice,
    duo: Duo,
    paws: [Paws; 2],
    /// Сколько шагов Пушок ещё ждёт, что ему откроют.
    knocks: u32,
    tale: Tale,
}

/// Двор в небе, где есть что нажать, и полные рюкзаки.
fn yard(world: &mut GameWorld, dice: &mut Dice) {
    let spots = (62..138).filter(|x| *x != 100).map(|x| Cell { x, y: 13 });
    furnish_row(world, dice, spots);
    for slot in 10..30 {
        let item = dice.item();
        world.bag.slots[slot] = Stack::new(item, 1 + dice.roll(3));
        world.bag.seen.insert(item);
    }
    world.set_fair_rule(FairRule::Fair);
    (world.clock.day, world.clock.time) = (1 + i64::from(dice.roll(9)), 0.4);
}

impl Two {
    fn new(seed: u32) -> Self {
        let mut dice = Dice(seed.into());
        let mut duo = Duo::in_yard(&format!("monkey-{seed}"), |world| yard(world, &mut dice));
        let all = [Device::Keys, Device::Touch, Device::Gamepad];
        let devices = [all[seed as usize % 3], all[seed as usize / 3 % 3]];
        for (player, device) in [&mut duo.host, &mut duo.guest].into_iter().zip(devices) {
            (player.app.home, player.app.device) = (device, device);
        }
        let mut two = Self {
            dice,
            duo,
            paws: devices.map(|device| Paws::new(device, 20)),
            knocks: 0,
            tale: Tale::new(format!("MONKEY_SEED={seed}, {devices:?}")),
        };
        two.know_the_door();
        two
    }

    /// Дверь в интернет уже нашлась: настоящий роутер обезьянка не спрашивает.
    fn know_the_door(&mut self) {
        let gate = Gate::by_hand(Ipv4Addr::new(93, 184, 216, 34), PORT).unwrap();
        let host = self.duo.host.scene();
        host.open_door(|_| Door::known(Passage::Open(gate)));
    }

    fn live(&mut self, steps: u32) {
        for step in 1..=steps {
            self.tale.step = step;
            for side in [0, 1] {
                self.play(side);
                // Сразу же: без связи в меню паузы стоит «Позвать друзей», а она открыла бы настоящий порт.
                self.gather();
            }
            self.duo.live(1);
            self.gather();
            self.weather();
            self.stumble();
            assert_eq!(self.duo.repairs(), 0, "миры разошлись");
        }
    }

    fn play(&mut self, side: usize) {
        let Self {
            dice,
            duo,
            paws,
            tale,
            ..
        } = self;
        let player = [&mut duo.host, &mut duo.guest].into_iter().nth(side);
        let app = &mut player.unwrap().app;
        if app.scene.is_none() {
            return; // Пушок ещё стучится.
        }
        let count = tale.count();
        paws[side].act(app, dice, tale, &[]);
        if dice.once_in(150) {
            paws[side].disturb(app, dice, tale);
        }
        paws[side].answer(app, dice, tale);
        if tale.count() > count {
            tale.sign(["Мура", "Пушок"][side]);
        }
    }

    /// Снова собрать обоих в одном мире.
    fn gather(&mut self) {
        let Self { duo, tale, .. } = self;
        let app = &mut duo.host.app;
        if app.scene.is_none() {
            tale.note("Мура открывает мир из файла".into());
            app.find_worlds();
            app.page = Some(app.own_page(0));
            app.enter(None);
            let is_open = app.scene.is_some();
            assert!(is_open, "мир не открылся: {:?}", app.own);
        }
        if duo.host.scene().party.is_none() {
            tale.note("Мура зовёт друзей".into());
            duo.host.scene().invite(duo.ether.wire(1), PORT);
            self.know_the_door();
        }
        let guest = &mut self.duo.guest.app;
        self.knocks = self.knocks.saturating_sub(1);
        if guest.scene.is_some() {
            self.knocks = 0;
        } else if self.knocks == 0 {
            self.tale.note("Пушок стучится".into());
            self.knocks = 2000;
            guest.page = None;
            guest.knock_over(self.duo.ether.wire(2), Ether::address(1));
        }
    }

    /// Игра споткнулась у Муры, у Пушка или сразу у обоих. Мир поднимается, и оба остаются в нём.
    fn stumble(&mut self) {
        if !self.dice.once_in(400) || self.duo.guest.app.scene.is_none() {
            return;
        }
        let who = self.dice.roll(3);
        self.tale.note(format!("споткнулись: {who}"));
        let friends = self.duo.host.friends().len();
        for (side, player) in (0..).zip([&mut self.duo.host, &mut self.duo.guest]) {
            if who == side || who == 2 {
                player.app.falls.clear();
                player.app.stumble_for_tests();
            }
        }
        // Пушок ждёт свой мир и не стучится заново.
        self.knocks = 600;
        self.duo.live(1);
        assert_eq!(self.duo.host.friends().len(), friends, "друг ушёл");
    }

    /// Связь то хуже, то лучше, а порой пропадает совсем.
    fn weather(&mut self) {
        if self.dice.once_in(900) {
            let air = Air {
                delay: self.dice.roll(6),
                jitter: self.dice.roll(4),
                loss: self.dice.roll(12),
            };
            self.tale.note(format!("{air:?}"));
            self.duo.ether.set(air);
        }
        if self.dice.once_in(2500) {
            let steps = self.dice.pick(&[20, 90, 700]);
            self.tale.note(format!("провод выдернут на {steps} шагов"));
            self.duo.ether.cut(2, true);
            for _ in 0..steps {
                self.duo.live(1);
                self.gather();
            }
            self.duo.ether.cut(2, false);
        }
    }
}

#[test]
fn two_monkeys_share_one_world() {
    for seed in seeds(0, 1) {
        // Миры сверяют число раз в десять секунд, шестьсот шагов.
        Two::new(seed).live(setting("MONKEY_STEPS", 700));
    }
}
