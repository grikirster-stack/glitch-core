//! Мастерские в атласе. Край и сид нужны только пустому слоту.
use super::{
    look,
    marks::{centered, panel},
    Canvas, GOLD, INK, IVORY, MINT,
};
use crate::{keys::Labels, worlds, Action, App, Device, Touch, SEEDS};
use mur_glitch_core::{terrain::Biome, world::GameWorld};
use std::path::PathBuf;

pub(super) const OPEN: [i32; 4] = [6, 3, 82, 81];
const CANVAS: [i32; 4] = [236, 262, 348, 50];
const SLOTS: [[i32; 4]; 3] = [[56, 117, 168, 98], [236, 117, 168, 98], [416, 117, 168, 98]];

fn play_area(index: usize) -> [i32; 4] {
    let [x, y, w, _] = SLOTS[index];
    [x, y + 60, w, 44]
}

pub(crate) struct Card {
    slots: [Option<PathBuf>; 3],
    selected: usize,
    error: Option<&'static str>,
    seed: i64,
    biome: Biome,
    flat: bool,
}

impl Card {
    fn can_create(&self) -> bool {
        self.slots.iter().any(Option::is_none)
    }

    fn slot_area(&self, index: usize) -> [i32; 4] {
        let mut area = SLOTS[index];
        if self.slots[index].is_some() {
            area[3] = 56;
        }
        area
    }

    fn back(&self) -> [i32; 4] {
        let x = if self.can_create() { 56 } else { 236 };
        [x, 262, 168, 50]
    }
}

impl App {
    pub(crate) fn choose_workshop(&mut self, action: Action) {
        let Some(card) = &mut self.workshop else {
            let Some(page) = &self.page else { return };
            let (seed, biome) = page
                .map()
                .map(|map| (map.seed, map.biome))
                .unwrap_or((SEEDS[0], Biome::Meadow));
            // Сняли палец с карты, но ждём отпускания клавиши, открывшей окно.
            self.controller.mute_all();
            self.touches
                .values_mut()
                .for_each(|touch| *touch = Touch::Blocked);
            self.refusal = None;
            self.workshop = Some(Card {
                slots: worlds::workshop_slots(&self.worlds, self.saves.as_deref()),
                selected: 0,
                error: None,
                seed,
                biome,
                flat: false,
            });
            return;
        };
        match action {
            Action::Close | Action::Atlas | Action::Jump | Action::WorkshopClock => {
                self.workshop = None;
            }
            Action::Left | Action::Right => {
                let step = if action == Action::Left { 2 } else { 1 };
                card.selected = (card.selected + step) % SLOTS.len();
                card.error = None;
            }
            Action::Use if card.can_create() => {
                card.flat = !card.flat;
                card.error = None;
            }
            Action::Enter | Action::Place => {
                let index = card.selected;
                let play = action == Action::Place;
                // «Играть» не создаёт новую мастерскую вместо пустой.
                if play && card.slots[index].is_none() {
                    return;
                }
                let player = worlds::player(&self.profile, self.home);
                let godot = self.saves.as_deref();
                let opened = match &card.slots[index] {
                    Some(path) => {
                        worlds::open_workshop(&self.worlds, godot, index + 1, path, player)
                    }
                    None => {
                        let world = if card.flat {
                            GameWorld::new_flat_workshop(card.seed, card.biome, player, index + 1)
                        } else {
                            GameWorld::new_workshop(card.seed, card.biome, player, index + 1)
                        };
                        worlds::create_workshop(&self.worlds, godot, index + 1, &world)
                            .map(|path| (path, world))
                            .map_err(|e| match e.kind() {
                                std::io::ErrorKind::AlreadyExists => "Место уже занято",
                                _ => "Мир не записался",
                            })
                    }
                };
                match opened {
                    Ok((path, world)) => {
                        self.file = path;
                        self.first_write = false;
                        self.start_world(world, None);
                        if play {
                            if let Err(why) = self.play_map() {
                                if let Some(scene) = &mut self.scene {
                                    scene.say_with_ink(
                                        &format!("Играть не вышло: {why}. Открыт редактор."),
                                        Some(0xff9966),
                                    );
                                }
                            }
                        } else {
                            self.welcome_to_workshop();
                        }
                    }
                    Err(why) => {
                        card.slots = worlds::workshop_slots(&self.worlds, godot);
                        card.error = Some(why);
                    }
                }
            }
            _ => {}
        }
    }

    pub(crate) fn welcome_to_workshop(&mut self) {
        let Some(scene) = self.scene.as_mut().filter(|s| s.editing()) else {
            return;
        };
        match self.device {
            Device::Keys => {
                scene.say("Редактор карты: выбери блок слева и рисуй.");
                scene.say("Колесо — масштаб, W A S D — камера.");
            }
            Device::Touch => {
                scene.say("Редактор карты: выбери блок и рисуй.");
                scene.say("Два пальца — двигать и масштаб.");
            }
            Device::Gamepad => {
                scene.say("Редактор карты: A — палитра, RT — рисовать.");
                scene.say("Левый стик — камера, LB и RB — масштаб.");
            }
        }
        scene.say("«Играть» — обычная игра на этой карте.");
        let land = &scene.world().land;
        scene.say(&format!(
            "Край: {} · мир № {}",
            look(land.biome).0,
            land.seed
        ));
    }

    pub(crate) fn tap_workshop(&mut self, x: i32, y: i32, fresh: bool) -> bool {
        let hit = |[u, v, w, h]: [i32; 4]| (u..u + w).contains(&x) && (v..v + h).contains(&y);
        if let Some(card) = &mut self.workshop {
            if fresh {
                if hit(card.back()) {
                    self.choose_workshop(Action::Close);
                } else if card.can_create() && hit(CANVAS) {
                    self.choose_workshop(Action::Use);
                } else if let Some(i) =
                    (0..SLOTS.len()).find(|&i| card.slots[i].is_some() && hit(play_area(i)))
                {
                    card.selected = i;
                    self.choose_workshop(Action::Place);
                } else if let Some(i) = (0..SLOTS.len()).find(|&i| hit(card.slot_area(i))) {
                    card.selected = i;
                    self.choose_workshop(Action::Enter);
                }
            }
            true
        } else if fresh && hit(OPEN) {
            self.choose_workshop(Action::WorkshopClock);
            true
        } else {
            false
        }
    }

    pub(crate) fn draw_workshop(&self, c: &mut Canvas) {
        if self.marks.open() {
            return;
        }
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let (key, back, hint) = match self.device {
            Device::Keys => (
                labels.key("T"),
                "Esc  Назад",
                labels.line("A и D — выбор, Enter — войти"),
            ),
            Device::Touch => ("", "Назад", "Коснись места, чтобы войти".into()),
            Device::Gamepad => ("L3", "B  Назад", "Стик — выбор, A — войти".into()),
        };
        centered(c, 47, 72, 1, "Мастерская", GOLD);
        if !key.is_empty() {
            let w = super::text::width(key, 1) + 6;
            c.rect(84 - w, 7, w, 11, INK);
            c.label(87 - w, 9, 1, key, IVORY);
        }
        let Some(card) = &self.workshop else { return };
        for y in 0..c.size.1 {
            for dot in c.row(y) {
                *dot = 0xff000000 | super::blend(*dot, 0x110e21, 182);
            }
        }
        panel(c, [32, 22, 576, 316], 0x9675a3, INK);
        centered(c, 320, 40, 3, "Мастерская", IVORY);
        let (name, tint) = look(card.biome);
        let label = format!("{}   Сид {}", name, card.seed);
        if card.can_create() {
            let terrain = if card.flat {
                "В новой мастерской ровная земля без пещер и руды"
            } else {
                "В новой мастерской обычный рельеф выбранного края"
            };
            centered(c, 320, 72, 1, terrain, GOLD);
            let scale = if super::text::width(&label, 2) <= 540 {
                2
            } else {
                1
            };
            centered(c, 320, 88, scale, &label, tint);
        } else {
            centered(c, 320, 84, 2, "Все три места заняты", GOLD);
        }
        for i in 0..SLOTS.len() {
            let area = card.slot_area(i);
            let x = area[0] + area[2] / 2;
            let (rim, fill) = if card.selected == i {
                (MINT, 0x22525b)
            } else {
                (0x92799e, 0x352843)
            };
            panel(c, area, rim, fill);
            if card.slots[i].is_some() {
                centered(c, x, 128, 2, &format!("Место {}", i + 1), GOLD);
                centered(c, x, 151, 2, "Редактор", IVORY);
                let play = play_area(i);
                panel(c, play, rim, 0x18424b);
                let label = match self.device {
                    Device::Keys if card.selected == i => format!("{}  Играть", labels.key("Q")),
                    Device::Gamepad if card.selected == i => "Y  Играть".to_owned(),
                    _ => "Играть".to_owned(),
                };
                let scale = if super::text::width(&label, 2) <= play[2] - 8 {
                    2
                } else {
                    1
                };
                centered(
                    c,
                    x,
                    play[1] + (play[3] - 7 * scale) / 2,
                    scale,
                    &label,
                    MINT,
                );
            } else {
                centered(c, x, 132, 4, &(i + 1).to_string(), GOLD);
                centered(c, x, 181, 2, "Создать", IVORY);
            }
        }
        let (line, color) = card.error.map_or((hint.as_str(), IVORY), |why| (why, GOLD));
        let scale = if super::text::width(line, 2) <= 540 {
            2
        } else {
            1
        };
        centered(c, 320, 231, scale, line, color);
        let area = card.back();
        panel(c, area, 0x92799e, 0x352843);
        centered(c, area[0] + area[2] / 2, 280, 2, back, IVORY);
        if card.can_create() {
            let canvas = if card.flat {
                "Ровный холст"
            } else {
                "Обычный холст"
            };
            let label = if self.device == Device::Touch {
                canvas.to_owned()
            } else {
                format!("{}  {canvas}", labels.key("E"))
            };
            panel(c, CANVAS, MINT, if card.flat { 0x22525b } else { INK });
            centered(c, 410, 280, 2, &label, MINT);
        }
    }
}
