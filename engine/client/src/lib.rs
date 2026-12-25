//! Общий цикл настольного и мобильного клиентов эпизода ADR-037.

#[cfg(target_os = "android")]
mod android;
mod atlas;
mod render;

use mur_glitch_core::episode::{World, CELL, DIRT, SEED};
use mur_glitch_core::terrain::Biome;
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 360;
const SEEDS: [i64; 3] = [SEED as i64, 4242, 12345];

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Left,
    Right,
    Jump,
    Dig,
    Place,
    Save,
    Reset,
    Atlas,
}

pub const BUTTONS: [(Action, i32, i32); 7] = [
    (Action::Left, 38, 325),
    (Action::Right, 98, 325),
    (Action::Jump, 602, 325),
    (Action::Dig, 482, 325),
    (Action::Place, 542, 325),
    (Action::Save, 605, 29),
    (Action::Atlas, 545, 29),
];

#[derive(Clone, Copy, PartialEq, Eq)]
enum Touch {
    Button(Action),
    Field,
    Explore,
    // После перехода между экранами ждём отпускания этого пальца.
    Blocked,
}

pub struct App {
    world: World,
    map: Option<atlas::Atlas>,
    slot: PathBuf,
    keys: [bool; 8],
    touches: BTreeMap<i32, Touch>,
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
            map: None,
            slot,
            keys: [false; 8],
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
        self.keys[action as usize] || self.touches.values().any(|a| *a == Touch::Button(action))
    }

    fn toggle_atlas(&mut self) {
        self.keys.fill(false);
        for touch in self.touches.values_mut() {
            *touch = Touch::Blocked;
        }
        self.jump = false;
        self.map = self
            .map
            .is_none()
            .then(|| atlas::Atlas::new(SEEDS[0], Biome::Meadow));
    }

    fn trigger(&mut self, action: Action) {
        if let Some(atlas) = &mut self.map {
            // Старая траектория не должна продолжиться на новой карте.
            if matches!(
                action,
                Action::Left | Action::Right | Action::Place | Action::Dig
            ) {
                for touch in self.touches.values_mut() {
                    if *touch == Touch::Explore {
                        *touch = Touch::Blocked;
                    }
                }
            }
            let map = &atlas.terrain;
            let all = Biome::ALL;
            let index = map.biome as usize;
            let (seed, biome) = match action {
                Action::Left => (map.seed, all[(index + all.len() - 1) % all.len()]),
                Action::Right => (map.seed, all[(index + 1) % all.len()]),
                Action::Place => {
                    let i = SEEDS.iter().position(|&s| s == map.seed).unwrap();
                    (SEEDS[(i + 1) % SEEDS.len()], map.biome)
                }
                Action::Dig => return atlas.toggle_fog(),
                Action::Atlas | Action::Jump => return self.toggle_atlas(),
                _ => return,
            };
            *atlas = atlas::Atlas::new(seed, biome);
            return;
        }
        let (x, y) = self.world.target();
        match action {
            Action::Atlas => self.toggle_atlas(),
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

    /// Перемещение указателя в атласе не задевает кнопки за краем карты.
    pub fn drag_atlas(&mut self, id: i32, x: i32, y: i32) -> bool {
        if self.touches.get(&id) != Some(&Touch::Explore) {
            return false;
        }
        if let Some(atlas) = &mut self.map {
            atlas.visit(x, y, true);
        }
        true
    }

    pub fn pointer(&mut self, id: i32, x: i32, y: i32, down: bool) {
        if !down {
            self.touches.remove(&id);
            return;
        }
        if self.touches.get(&id) == Some(&Touch::Blocked) || self.drag_atlas(id, x, y) {
            return;
        }
        let in_view = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        if let Some(atlas) = &mut self.map {
            if in_view && !self.touches.contains_key(&id) {
                if atlas::Atlas::switch_hit(x, y) {
                    self.touches.insert(id, Touch::Blocked);
                    self.trigger(Action::Dig);
                    return;
                }
                if atlas.field_hit(x, y) {
                    // Два пальца не должны открывать полосу между собой.
                    if self.touches.values().any(|t| *t == Touch::Explore) {
                        self.touches.insert(id, Touch::Blocked);
                    } else {
                        self.touches.insert(id, Touch::Explore);
                        atlas.visit(x, y, false);
                    }
                    return;
                }
            }
        }
        let button = BUTTONS
            .iter()
            .filter(|(action, _, _)| {
                self.map.is_none()
                    || matches!(
                        action,
                        Action::Left | Action::Right | Action::Place | Action::Jump
                    )
            })
            .find(|(_, bx, by)| in_view && (x - bx).pow(2) + (y - by).pow(2) <= 26 * 26)
            .map_or(Touch::Field, |b| Touch::Button(b.0));
        let previous = self.touches.insert(id, button);
        if let Touch::Button(action) = button {
            if previous != Some(button) && (action != Action::Atlas || previous.is_none()) {
                self.trigger(action);
            }
        } else if self.map.is_none() && in_view && previous.is_none() {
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
        if self.map.is_some() {
            return;
        }
        self.remainder += elapsed_ms.min(250) * 60;
        let direction =
            i32::from(self.pressed(Action::Right)) - i32::from(self.pressed(Action::Left));
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            self.world.step(direction, std::mem::take(&mut self.jump));
        }
    }

    pub fn render(&self, pixels: &mut [u32]) {
        if let Some(map) = &self.map {
            map.draw(pixels);
            return;
        }
        let message = self
            .notice
            .filter(|&(_, end)| self.world.tick < end)
            .map(|(s, _)| s);
        render::draw(pixels, &self.world, |a| self.pressed(a), message);
    }

    pub fn summary(&self) -> String {
        if let Some(map) = &self.map {
            return format!(
                "seed={} biome={}",
                map.terrain.seed, map.terrain.biome as usize
            );
        }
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
