//! Общий цикл настольного и мобильного клиентов эпизода ADR-037.

#[cfg(target_os = "android")]
mod android;
mod atlas;
mod render;
mod scene;
mod worlds;

use atlas::Page;
use mur_glitch_core::episode::{World, CELL, DIRT, SEED};
use mur_glitch_core::inventory::Inventory;
use mur_glitch_core::terrain::Biome;
use mur_glitch_core::world::GameWorld;
use scene::{Gallery, Scene};
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::rc::Rc;

pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 360;
const SEEDS: [i64; 3] = [SEED as i64, 4242, 12345];
/// Ячеек в быстром ряду: на телефоне шесть, на ПК десять.
const HOTBAR: usize = Inventory::HOTBARS[if cfg!(target_os = "android") { 0 } else { 1 }];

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
    Up,
    Down,
    Sprint,
    Enter,
}

const ACTIONS: usize = Action::Enter as usize + 1;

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
    // После перехода между экранами ждём отпускания этого пальца.
    Blocked,
}

pub struct App {
    world: World,
    /// Открытая страница атласа.
    page: Option<Page>,
    /// Где Godot держит данные игры и какие миры игрока там нашлись.
    saves: Option<PathBuf>,
    own: Vec<PathBuf>,
    /// Мир, открытый с карты атласа. Закроется — вернёмся к той же карте.
    scene: Option<Box<Scene>>,
    /// Рисуется один раз, при первом входе в мир.
    gallery: Option<Rc<Gallery>>,
    slot: PathBuf,
    keys: [bool; ACTIONS],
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
            page: None,
            saves: None,
            own: Vec::new(),
            scene: None,
            gallery: None,
            slot,
            keys: [false; ACTIONS],
            touches: BTreeMap::new(),
            jump: false,
            remainder: 0,
            notice: None,
        })
    }

    /// Показывать в атласе миры из версии на Godot. `folder` — её `app_userdata`.
    pub fn with_saves(self, folder: PathBuf) -> Self {
        Self {
            saves: Some(folder),
            ..self
        }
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

    /// Новый экран ждёт, пока отпустят всё, что держали на прежнем.
    fn change_screen(&mut self) {
        self.keys.fill(false);
        for touch in self.touches.values_mut() {
            *touch = Touch::Blocked;
        }
        self.jump = false;
        self.remainder = 0;
    }

    /// Открывает мир со страницы атласа. В новом крае герой встаёт у этой клетки карты, а без
    /// неё — в лагере. В своём мире он там, где его оставили.
    fn enter(&mut self, cell: Option<(i32, i32)>) {
        let (world, cell) = match &self.page {
            Some(Page::New(map)) => (GameWorld::new(map.seed, map.biome, HOTBAR), cell),
            Some(Page::Own(own)) => match worlds::open(&self.own[own.number]) {
                Ok(world) => (world, None),
                Err(_) => return,
            },
            None => return,
        };
        let gallery = self.gallery.get_or_insert_with(|| Rc::new(Gallery::new()));
        self.scene = Some(Box::new(Scene::new(gallery.clone(), world, cell)));
        self.change_screen();
    }

    fn toggle_atlas(&mut self) {
        self.change_screen();
        if self.page.take().is_none() {
            self.own = self.saves.as_deref().map(worlds::list).unwrap_or_default();
            self.page = Some(self.first_page());
        }
    }

    /// Атлас открывается на последнем мире игрока, а когда их нет — на первом крае.
    fn first_page(&self) -> Page {
        if self.own.is_empty() {
            Page::new(SEEDS[0], Biome::Meadow)
        } else {
            Page::own(&self.own, 0)
        }
    }

    /// Стрелки листают края этого сида или миры игрока, «Сид» — сиды, а за последним свои миры.
    fn turn_page(&self, action: Action) -> Option<Page> {
        let step = match action {
            Action::Left => -1,
            Action::Right => 1,
            Action::Place => 0,
            _ => return None,
        };
        let turn = |at: usize, count: usize| (at as i32 + step).rem_euclid(count as i32) as usize;
        Some(match (self.page.as_ref()?, step) {
            (Page::Own(_), 0) => Page::new(SEEDS[0], Biome::Meadow),
            (Page::Own(own), _) => Page::own(&self.own, turn(own.number, self.own.len())),
            (Page::New(map), 0) => {
                let next = SEEDS.iter().skip_while(|&&seed| seed != map.seed).nth(1);
                match next {
                    Some(&seed) => Page::new(seed, map.biome),
                    None if self.own.is_empty() => Page::new(SEEDS[0], map.biome),
                    None => Page::own(&self.own, 0),
                }
            }
            (Page::New(map), _) => {
                let all = Biome::ALL;
                Page::new(map.seed, all[turn(map.biome as usize, all.len())])
            }
        })
    }

    fn trigger(&mut self, action: Action) {
        if let Some(scene) = &mut self.scene {
            if action == Action::Atlas {
                self.scene = None;
                self.change_screen();
            } else {
                scene.choose(action);
            }
            return;
        }
        if self.page.is_some() {
            match action {
                Action::Atlas | Action::Jump => self.toggle_atlas(),
                Action::Enter => self.enter(None),
                _ => self.page = self.turn_page(action).or(self.page.take()),
            }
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
            Action::Left
            | Action::Right
            | Action::Up
            | Action::Down
            | Action::Sprint
            | Action::Enter => (),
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
        if self.touches.get(&id) == Some(&Touch::Blocked) {
            return;
        }
        let in_view = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        let button = BUTTONS
            .iter()
            .filter(|(action, _, _)| match action {
                Action::Left | Action::Right | Action::Place | Action::Jump => true,
                Action::Dig | Action::Atlas => self.page.is_none() || self.scene.is_some(),
                _ => self.page.is_none(),
            })
            .find(|(_, bx, by)| in_view && (x - bx).pow(2) + (y - by).pow(2) <= 26 * 26)
            .map_or(Touch::Field, |b| Touch::Button(b.0));
        let previous = self.touches.insert(id, button);
        if let Touch::Button(action) = button {
            if previous != Some(button) && (action != Action::Atlas || previous.is_none()) {
                self.trigger(action);
            }
        } else if let Some(scene) = &mut self.scene {
            // Палец, который ведут по миру, не копает цепочку клеток.
            if in_view && previous.is_none() {
                scene.tap(x, y);
            }
        } else if let Some(row) = atlas::row_at(y).filter(|_| self.page.is_some() && in_view) {
            self.enter(Some((x, row)));
        } else if self.page.is_none() && in_view && previous.is_none() {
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
        if self.page.is_some() && self.scene.is_none() {
            return;
        }
        self.remainder += elapsed_ms.min(250) * 60;
        if let Some(mut scene) = self.scene.take() {
            while self.remainder >= 1000 {
                self.remainder -= 1000;
                scene.step(|action| self.pressed(action));
            }
            scene.settle();
            self.scene = Some(scene);
            return;
        }
        let direction =
            i32::from(self.pressed(Action::Right)) - i32::from(self.pressed(Action::Left));
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            self.world.step(direction, std::mem::take(&mut self.jump));
        }
    }

    pub fn render(&self, pixels: &mut [u32]) {
        if let Some(scene) = &self.scene {
            scene.draw(pixels, |action| self.pressed(action));
            return;
        }
        if let Some(page) = &self.page {
            atlas::draw(pixels, page, self.own.len());
            return;
        }
        let message = self
            .notice
            .filter(|&(_, end)| self.world.tick < end)
            .map(|(s, _)| s);
        render::draw(pixels, &self.world, |a| self.pressed(a), message);
    }

    pub fn summary(&self) -> String {
        if let Some(scene) = &self.scene {
            return scene.summary();
        }
        if let Some(page) = &self.page {
            return page.summary();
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
