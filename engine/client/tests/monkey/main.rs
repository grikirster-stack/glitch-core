//! Обезьянка у экрана: клавиши, мышь, пальцы, геймпад, буквы, файлы и сама система — всё подряд, в меню,
//! атласе, мире, окнах и мастерской. На диске лежат миры, где у лагеря стоит всё, что можно нажать. Ошибка —
//! паника или мир, который потом не открывается. Что при этом творится в самом мире, сторожит обезьянка ядра.
//!
//! Повторить упавший прогон: `MONKEY_SEED=17 cargo test --test monkey -- --nocapture`, долгий —
//! `MONKEY_RUNS=20 MONKEY_STEPS=20000 cargo test --release --test monkey`.
mod paws;
#[path = "../../../tests/monkey/yard.rs"]
mod yard;
mod game {
    pub use mur_episode::*;
}

use game::{App, Device};
use mur_glitch_core::{
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, FairRule, GameWorld, Player},
};
use paws::Paws;
use std::{
    env, fs,
    path::{Path, PathBuf},
    sync::atomic::{AtomicU32, Ordering::Relaxed},
};
use yard::{furnish, seeds, setting, Dice, Tale};

/// Кнопки меню: играть, мир дня, свободная игра, продолжить, главы и «Начать» под ними, миры и мастерская,
/// «Настройки» и кнопки на их странице, «Обновить до X» и кнопки на странице «Новая версия».
const DOORS: [(i32, i32); 18] = [
    (471, 146),
    (471, 193),
    (384, 268),
    (372, 300),
    (372, 300),
    (372, 300),
    (469, 300),
    (165, 329),
    (568, 300),
    (469, 332),
    (62, 279),
    (172, 68),
    (468, 68),
    (468, 170),
    (172, 235),
    (540, 25),
    (540, 25),
    (330, 329),
];

/// Кадр рисуем раз в столько дел.
const PAINTS: u32 = 5;

struct Monkey {
    dice: Dice,
    app: App,
    paws: Paws,
    device: Device,
    /// Открыто ли меню: там есть куда нажать.
    in_menu: bool,
    /// Игра то и дело спотыкается сама.
    stumbles: bool,
    folder: PathBuf,
    tale: Tale,
}

impl Drop for Monkey {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.folder);
    }
}

/// Миры, которые ждут на диске: игра и мастерская.
fn fill(folder: &Path, dice: &mut Dice) {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let worlds = folder.join("worlds");
    fs::create_dir_all(&worlds).unwrap();
    for name in ["двор", "мастерская"] {
        let (seed, biome) = (i64::from(dice.roll(1 << 30)), dice.pick(&Biome::ALL));
        let mut world = if name == "двор" {
            let mut world = GameWorld::new(seed, biome, player);
            world.give_kit();
            world.set_fair_rule(FairRule::Fair);
            (world.clock.day, world.clock.time) = (1 + i64::from(dice.roll(9)), 0.2);
            world
        } else {
            GameWorld::new_workshop(seed, biome, player, 1)
        };
        furnish(&mut world, dice);
        for slot in 10..30 {
            let item = dice.item();
            world.bag.slots[slot] = Stack::new(item, 1);
            world.bag.seen.insert(item);
        }
        world.title = name.into();
        let file = worlds.join(format!("{name}.mgw"));
        fs::write(file, save::encode(&world.save())).unwrap();
    }
}

fn open(folder: &Path, device: Device) -> App {
    let app = App::game(folder).unwrap();
    let app = app.with_saves(folder.join("app_userdata"));
    app.with_device(device).at_menu()
}

impl Monkey {
    fn new(seed: u32, device: Device) -> Self {
        // Проверки идут разом, и зёрна у них бывают одинаковые, а папка у каждой обезьянки своя: в чужой мир меняла бы
        // соседка, и игра приняла бы её за другое окно.
        static COUNT: AtomicU32 = AtomicU32::new(0);
        let (number, process) = (COUNT.fetch_add(1, Relaxed), std::process::id());
        let mut dice = Dice(seed.into());
        let folder = env::temp_dir().join(format!("mur-monkey-{seed}-{number}-{process}"));
        let _ = fs::remove_dir_all(&folder);
        fill(&folder, &mut dice);
        Self {
            dice,
            app: open(&folder, device),
            paws: Paws::new(device, PAINTS),
            device,
            in_menu: true,
            stumbles: false,
            folder,
            tale: Tale::new(format!("MONKEY_SEED={seed}, {device:?}")),
        }
    }

    fn live(&mut self, steps: u32) {
        for step in 1..=steps {
            self.tale.step = step;
            let Self {
                dice,
                app,
                paws,
                in_menu,
                tale,
                ..
            } = self;
            if step.is_multiple_of(16) {
                *in_menu = app.summary().starts_with("menu");
            }
            paws.act(app, dice, tale, if *in_menu { &DOORS } else { &[] });
            if dice.once_in(130) {
                paws.disturb(app, dice, tale);
            }
            if self.stumbles && dice.once_in(60) {
                tale.note("игра споткнулась".into());
                app.stumble_for_tests();
            }
            if dice.once_in(500) {
                self.restart();
            }
            let ms = self.dice.pick(&[17, 17, 17, 17, 17, 17, 33, 100, 250, 0]);
            self.app.advance(ms);
            self.answer();
        }
    }

    /// Игру закрыли посреди всего и открыли снова или дали ей чужой битый файл.
    fn restart(&mut self) {
        if self.dice.once_in(3) {
            self.tale.note("принят битый файл".into());
            let garbage: Vec<u8> = (0..200).map(|_| self.dice.roll(256) as u8).collect();
            return self.app.receive(&garbage, "чужой.mgw");
        }
        self.tale.note("игру закрыли и открыли снова".into());
        self.app.pause().unwrap();
        self.app = open(&self.folder, self.device);
        self.paws = Paws::new(self.device, PAINTS);
    }

    fn answer(&mut self) {
        let Self {
            dice,
            app,
            paws,
            tale,
            ..
        } = self;
        paws.answer(app, dice, tale);
        if app.asks_file() {
            let files = fs::read_dir(self.folder.join("worlds")).unwrap();
            let files = files.map(|file| file.unwrap().path());
            let mut worlds = files.filter(|file| file.extension().is_some_and(|end| end == "mgw"));
            if let Some(file) = worlds.next() {
                tale.note(format!("отдан файл {file:?}"));
                app.receive(&fs::read(file).unwrap(), "друг.mgw");
            }
        }
    }
}

fn runs(device: Device) {
    // Настоящих портов обезьянка не открывает и роутер не спрашивает.
    env::set_var("MUR_NO_NET", "1");
    // У сборки без номера кнопки «Обновить» не бывает.
    game::set_launch_version("0.0.1");
    for seed in seeds(device as u32, 3) {
        Monkey::new(seed, device).live(setting("MONKEY_STEPS", 300));
    }
}

#[test]
fn fingers() {
    runs(Device::Touch);
}

#[test]
fn keys_and_mouse() {
    runs(Device::Keys);
}

#[test]
fn a_gamepad_in_charge() {
    runs(Device::Gamepad);
}

/// Мир поднимается из чего угодно: с открытым окном, в полёте, в главе и в мастерской. А ошибку самого подъёма здесь видно.
#[test]
fn a_game_that_stumbles_goes_on() {
    env::set_var("MUR_NO_NET", "1");
    let devices = [Device::Keys, Device::Touch, Device::Gamepad];
    for seed in seeds(3, 4) {
        let mut monkey = Monkey::new(seed, devices[(seed / 4 % 3) as usize]);
        monkey.stumbles = true;
        monkey.live(setting("MONKEY_STEPS", 300));
    }
}
