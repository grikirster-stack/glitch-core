//! Поверх мира: быстрый ряд, здоровье, воздух, прицел, плашка постройки и строка, которая
//! отвечает игроку.
//! Цвета — из scripts/ui/hud.gd.
use super::{Scene, FRAME};
use crate::{
    render::{blend, Canvas},
    text, PHONE,
};
use mur_glitch_core::{
    art::SIZE,
    canvas::Rect,
    catalog::Place,
    drops,
    hero::MAX_AIR,
    inventory::Stack,
    paws::{self, Refusal},
    world::{Denial, Taken},
};

const PLATE: u32 = 0x221a20;
const PLATE_HI: u32 = 0x3a2e34;
const LINE: u32 = 0xefe8d8;
const CHOSEN: u32 = 0xfff1a8;
const HEALTH: u32 = 0xe8743b;
const AIR: u32 = 0x5fc8f0;
const HAZARD: u32 = 0xe3b341;
/// Плашка чуть прозрачна.
const VEIL: [u8; 4] = [0x22, 0x1a, 0x20, 0xd1];

/// Почему ничего не вышло, словами игры. Длиннее 45 букв не влезет между кнопками.
pub(super) fn refusal(why: Refusal) -> &'static str {
    match why {
        Refusal::Far => "Далеко",
        Refusal::Busy => "Занято",
        Refusal::Hero => "Пересекается с героем",
        Refusal::Guarded => "Это фундамент Мурграда, копать нельзя",
        Refusal::NoVent => "Решётку ставят на вентиляцию",
        Refusal::NotSnow => "Шейпер лепит только снег",
        Refusal::NotWater => "Наведи на воду",
        Refusal::Lava => "Лаву не зачерпнуть: горячо!",
        Refusal::Shallow => "Воды тут на донышке",
        Refusal::NoRoom => "Сюда воду не вылить: клетка занята",
        Refusal::Full => "Котик сыт, здоровье полное",
        Refusal::Blocked => "",
    }
}

/// То же о постройке.
fn denial(why: Denial) -> &'static str {
    match why {
        Denial::Busy => "Сюда нельзя поставить",
        Denial::Wet => "В воде и в лаве постройка не стоит",
        Denial::Cramped => "Тут тесно: нужно пустое место",
        Denial::Soil => "Росток света сажают на траву или землю",
        Denial::Permanent => "Это постройка базы, её не трогают",
        Denial::Kept => "Это штука соседа, её можно только крутить",
        Denial::NotEmpty => "Сундук не пуст",
        Denial::Shared => "Доска порта общая, её не забрать",
        Denial::Unready => "Эта постройка пока не работает",
    }
}

impl Scene {
    /// Ячейка быстрого ряда: левый верхний угол и сторона. Шесть ячеек телефона — под палец.
    fn slot(&self, number: usize) -> (i32, i32, i32) {
        let count = self.world.bag.hotbar() as i32;
        let side = if count > 6 { 27 } else { 42 };
        let left = (FRAME.0 - count * side) / 2;
        (left + number as i32 * side, FRAME.1 - side - 4, side)
    }

    pub(super) fn slot_at(&self, (x, y): (i32, i32)) -> Option<usize> {
        (0..self.world.bag.hotbar()).find(|&number| {
            let (left, top, side) = self.slot(number);
            (left..left + side).contains(&x) && (top..top + side).contains(&y)
        })
    }

    /// Плашка постройки, на которую показывают: место в кадре и надпись. Её может нажать палец.
    fn plate(&self) -> Option<([i32; 4], String)> {
        let building = self.pointed().filter(|building| !building.permanent)?;
        let name = self.world.catalog.item_name(building.kind.item()?);
        let (words, tall) = if PHONE {
            (format!("Забрать: {name}"), 26)
        } else {
            (format!("{name}. X - забрать"), 13)
        };
        let (_, top, _) = self.slot(0);
        let wide = text::width(&words, 1) + tall;
        Some(([(FRAME.0 - wide) / 2, top - 17 - tall, wide, tall], words))
    }

    pub(super) fn on_plate(&self, (u, v): (i32, i32)) -> bool {
        self.plate().is_some_and(|([x, y, wide, tall], _)| {
            (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
        })
    }

    /// Что сказать игроку о прошедшем шаге.
    pub(super) fn news(&self) -> Option<String> {
        let world = &self.world;
        if let Some(Taken {
            item,
            lens,
            dropped,
        }) = world.taken
        {
            let name = world.catalog.item_name(item);
            let lens = if lens { " и линза" } else { "" };
            return Some(if dropped {
                format!("Рюкзак полон: {name}{lens} у ног")
            } else {
                format!("Забрано: {name}{lens}")
            });
        }
        let full = |event: &drops::Event| matches!(event, drops::Event::Full(_));
        let words = if let Some(why) = world.denied {
            denial(why)
        } else if world.drops.events.iter().any(full) {
            "Рюкзак полон"
        } else {
            world.paws.events.iter().find_map(|event| match *event {
                paws::Event::Refused { why, .. } => Some(refusal(why)),
                paws::Event::Foreign { item, .. } => {
                    let place = world.catalog.item(item).place;
                    (!matches!(place, Place::Machine(_))).then_some("Это пока не работает")
                }
                _ => None,
            })?
        };
        Some(words.to_owned()).filter(|words| !words.is_empty())
    }

    pub(super) fn draw_hud(&self, canvas: &mut Canvas) {
        self.draw_aim(canvas);
        self.draw_life(canvas);
        for number in 0..self.world.bag.hotbar() {
            self.draw_slot(canvas, number);
        }
        if let Some(([x, y, wide, tall], words)) = self.plate() {
            let area = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
            canvas.fill(area, VEIL, (0, 0));
            canvas.label(x + tall / 2, y + tall / 2 - 3, 1, &words, CHOSEN);
        }
        let (words, left) = &self.notice;
        if *left > 0. && !words.is_empty() {
            let (_, top, _) = self.slot(0);
            let width = text::width(words, 1);
            let (x, y) = ((FRAME.0 - width) / 2, top - 14);
            let plate = Rect::new((x - 4) as f32, (y - 3) as f32, (width + 7) as f32, 13.);
            canvas.fill(plate, VEIL, (0, 0));
            canvas.label(x, y, 1, words, LINE);
        }
    }

    /// Рамка на клетке, которую копнёт лапа, и сколько уже раскопано.
    fn draw_aim(&self, canvas: &mut Canvas) {
        let paws = &self.world.paws;
        let Some((x, y)) = paws.aim else { return };
        let (left, top) = self.corner();
        let (x, y) = (x * SIZE - left, y * SIZE - top);
        canvas.frame(x, y, SIZE, HAZARD);
        if paws.target == paws.aim && paws.progress > 0. {
            let done = (12. * paws.progress.min(1.)).round() as i32;
            canvas.rect(x + 2, y + SIZE - 5, 12, 3, PLATE);
            canvas.rect(x + 2, y + SIZE - 5, done, 3, CHOSEN);
        }
    }

    fn draw_life(&self, canvas: &mut Canvas) {
        let (hero, traits) = (&self.world.hero, &self.world.traits);
        let (wide, tall) = (92, 11);
        let part = |now: f64, most: f64| ((now / most).clamp(0., 1.) * f64::from(wide)) as i32;
        canvas.fill(Rect::new(6., 6., 96., 15.), VEIL, (0, 0));
        canvas.rect(8, 8, wide, tall, PLATE_HI);
        canvas.rect(8, 8, part(hero.hp, traits.max_hp), tall, HEALTH);
        let life = format!("{:.0} из {:.0}", hero.hp.max(0.).ceil(), traits.max_hp);
        let x = 8 + (wide - text::width(&life, 1)) / 2;
        canvas.outlined(x, 10, &life, LINE);
        let air = MAX_AIR * traits.air;
        if hero.air < air - 0.01 {
            canvas.fill(Rect::new(6., 22., 96., 8.), VEIL, (0, 0));
            canvas.rect(8, 24, part(hero.air, air), 4, AIR);
        }
    }

    fn draw_slot(&self, canvas: &mut Canvas, number: usize) {
        let bag = &self.world.bag;
        let (x, y, side) = self.slot(number);
        let chosen = bag.selected == number;
        let area = Rect::new(x as f32, y as f32, side as f32, side as f32);
        canvas.fill(area, VEIL, (0, 0));
        let edge = if chosen {
            CHOSEN
        } else {
            blend(PLATE, LINE, 56)
        };
        canvas.frame(x, y, side, edge);
        if chosen {
            canvas.frame(x + 1, y + 1, side - 2, edge);
        }
        let stack = bag.slots[number];
        if side < 40 {
            let digit = ((number + 1) % 10).to_string();
            canvas.label(x + 3, y + 3, 1, &digit, blend(PLATE, edge, 150));
        }
        if !stack.is_empty() {
            let size = side / 20 * SIZE;
            let at = (x + (side - size) / 2, y + (side - size) / 2);
            self.draw_item(canvas, stack, at, size);
        }
    }

    /// Значок вещи и сколько её.
    fn draw_item(&self, canvas: &mut Canvas, stack: Stack, (x, y): (i32, i32), size: i32) {
        let to = Rect::new(x as f32, y as f32, size as f32, size as f32);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let icon = self.gallery.album.icon(stack.item);
        canvas.picture(icon, to, whole, [255; 4], (0, 0));
        if stack.count > 1 {
            let count = stack.count.to_string();
            let right = x + size + 4 - text::width(&count, 1);
            canvas.outlined(right, y + size - 5, &count, LINE);
        }
    }
}

impl Canvas<'_> {
    fn frame(&mut self, x: i32, y: i32, side: i32, color: u32) {
        self.rect(x, y, side, 1, color);
        self.rect(x, y + side - 1, side, 1, color);
        self.rect(x, y, 1, side, color);
        self.rect(x + side - 1, y, 1, side, color);
    }

    /// Мелкая надпись с тёмной каймой: читается на любом фоне.
    fn outlined(&mut self, x: i32, y: i32, text: &str, color: u32) {
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            self.label(x + dx, y + dy, 1, text, PLATE);
        }
        self.label(x, y, 1, text, color);
    }
}
