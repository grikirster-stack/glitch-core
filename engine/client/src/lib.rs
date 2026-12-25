//! Общий цикл настольного и мобильного клиентов эпизода ADR-037.

#[cfg(target_os = "android")]
mod android;
mod render;

use mur_glitch_core::episode::{World, CELL, DIRT, SEED};
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 360;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Left,
    Right,
    Jump,
    Dig,
    Place,
    Save,
    Reset,
}

pub const BUTTONS: [(Action, i32, i32); 6] = [
    (Action::Left, 38, 325),
    (Action::Right, 98, 325),
    (Action::Jump, 602, 325),
    (Action::Dig, 482, 325),
    (Action::Place, 542, 325),
    (Action::Save, 605, 29),
];

pub struct App {
    world: World,
    slot: PathBuf,
    keys: [bool; 7],
    touches: BTreeMap<i32, Option<Action>>,
    jump: bool,
    remainder: u32,
    notice: Option<(&'static str, u64)>,
}

impl App {
    pub fn open(dir: &Path) -> io::Result<Self> {
        fs::create_dir_all(dir)?;
        let slot = dir.join("episode.sav");
        let world = match fs::read(&slot) {
            Ok(data) => World::decode(&data).ok_or_else(|| {
                io::Error::new(
                    io::ErrorKind::InvalidData,
                    "Файл эпизода повреждён или имеет другую версию",
                )
            })?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => World::start(),
            Err(e) => return Err(e),
        };
        Ok(Self {
            world,
            slot,
            keys: [false; 7],
            touches: BTreeMap::new(),
            jump: false,
            remainder: 0,
            notice: None,
        })
    }

    pub fn world(&self) -> &World {
        &self.world
    }

    fn save(&self) -> io::Result<()> {
        let temp = self.slot.with_extension("tmp");
        let mut file = fs::File::create(&temp)?;
        file.write_all(&self.world.encode())?;
        file.sync_all()?;
        drop(file);
        if World::decode(&fs::read(&temp)?).as_ref() != Some(&self.world) {
            return Err(io::Error::other("Ошибка проверки сохранения эпизода"));
        }
        fs::rename(temp, &self.slot)
    }

    pub fn pause(&mut self) -> io::Result<()> {
        self.keys.fill(false);
        self.touches.clear();
        self.jump = false;
        self.remainder = 0;
        self.save()
    }

    fn pressed(&self, action: Action) -> bool {
        self.keys[action as usize] || self.touches.values().any(|a| *a == Some(action))
    }

    fn trigger(&mut self, action: Action) {
        let (x, y) = self.world.target();
        match action {
            Action::Jump => self.jump = true,
            Action::Dig => {
                self.world.dig(x, y);
            }
            Action::Place => {
                self.world.place(x, y);
            }
            Action::Reset => {
                self.world = World::start();
                self.jump = false;
                self.notice = None;
            }
            Action::Save => {
                let status = if self.save().is_ok() { "OK" } else { "!" };
                self.notice = Some((status, self.world.tick.saturating_add(90)));
            }
            Action::Left | Action::Right => (),
        }
    }

    pub fn key(&mut self, action: Action, down: bool) {
        let held = &mut self.keys[action as usize];
        if *held == down {
            return;
        }
        *held = down;
        if down {
            self.trigger(action);
        }
    }

    pub fn pointer(&mut self, id: i32, x: i32, y: i32, down: bool) {
        if !down {
            self.touches.remove(&id);
            return;
        }
        let in_view = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        let button = BUTTONS
            .iter()
            .find(|(_, bx, by)| in_view && (x - bx).pow(2) + (y - by).pow(2) <= 26 * 26)
            .map(|b| b.0);
        let previous = self.touches.insert(id, button);
        if let Some(action) = button {
            if previous != Some(button) {
                self.trigger(action);
            }
        } else if in_view && previous.is_none() {
            // Перемещение пальца не копает цепочку клеток.
            let (cx, cy) = (x / CELL, y / CELL);
            if self.world.tile(cx, cy) == DIRT {
                self.world.dig(cx, cy);
            } else {
                self.world.place(cx, cy);
            }
        }
    }

    pub fn advance(&mut self, elapsed_ms: u32) {
        self.remainder += elapsed_ms.min(250) * 60;
        let direction =
            i32::from(self.pressed(Action::Right)) - i32::from(self.pressed(Action::Left));
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            self.world.step(direction, std::mem::take(&mut self.jump));
        }
    }

    pub fn render(&self, pixels: &mut [u32]) {
        let message = self
            .notice
            .filter(|&(_, end)| self.world.tick < end)
            .map(|(s, _)| s);
        render::draw(pixels, &self.world, |a| self.pressed(a), message);
    }

    pub fn summary(&self) -> String {
        let w = &self.world;
        format!(
            "seed={SEED} tick={} x={} y={} blocks={} gate={} water={}",
            w.tick,
            w.x,
            w.y,
            w.blocks,
            u8::from(w.tile(11, 11) != 0),
            w.water(10, 13)
        )
    }
}
