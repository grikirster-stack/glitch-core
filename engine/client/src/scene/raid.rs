//! Налёт теней на экране: строка под часами, красная стрелка к постройке, которой нет в кадре, столбик
//! метки базы, а под зубами тени постройка вздрагивает (scripts/ui/hud.gd и `BaseMark` из
//! scripts/main.gd). Сам налёт ведёт engine/src/world/raid.rs.
use super::{
    hud::{DANGER, DAY_BOTTOM, LINE, PLATE, VEIL},
    now::{crosses, Area},
    Scene,
};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas::{self, Draw, Rect},
    catalog::Rgba,
    math::Vec2,
    world::RaidStage,
};
use std::f64::consts::TAU;

/// Высота строки и поля вокруг них.
const ROW: i32 = 11;
const PAD: i32 = 4;
/// Уже этого строку не сужаем, и на сколько точек уже пробуем.
const NARROW: i32 = 150;
const NARROWER: usize = 6;
/// Стрелка: сторона её места в кадре, от середины до носа и до задних углов.
const SIGN: i32 = 20;
const NOSE: f64 = 10.;
const BACK: f64 = 8.;
/// Насколько задние углы отведены от носа.
const SPREAD: f64 = 2.4;
/// Столбик, флажок и черта над ними.
const POLE: Rgba = Rgba::rgb(0.55, 0.85, 1.).alpha(0.9);
const FLAG: Rgba = Rgba::rgb(0.35, 1., 0.7).alpha(0.95);
const TOP: Rgba = Rgba::rgb(0.7, 0.95, 1.).alpha(0.5);

fn turned(way: Vec2, angle: f64) -> Vec2 {
    let (sin, cos) = angle.sin_cos();
    let (x, y) = (way.x(), way.y());
    Vec2::new(x * cos - y * sin, x * sin + y * cos)
}

impl Scene {
    /// Строка о налёте: место в кадре и слова.
    pub(super) fn raid_plate(&self) -> Option<(Area, Vec<String>)> {
        Some(self.banner(&self.tell(&self.world.raid_words()?)))
    }

    /// Плашка под часами. Ночью там свободно, а во время сигнала идёт его отсчёт, и она встаёт ниже.
    /// Длинные слова сужает так, чтобы не задеть карточку «Сейчас», подарки и кнопки телефона, а если
    /// рядом с карточкой не встать — уходит под неё.
    fn banner(&self, words: &str) -> (Area, Vec<String>) {
        let (middle, top) = (self.shape.size.0 / 2, self.shape.insets[1]);
        let (bars, map, card) = (self.bars_area(), self.map_area(), self.card_area());
        let gifts = self.gift_strip().map(|(x, y, wide)| [x, y, wide, 22]);
        let busy = [Some(bars), Some(map), card, gifts];
        let is_clear = |area: Area| {
            let clear = !busy.iter().flatten().any(|&panel| crosses(area, panel));
            clear && (!self.by_touch() || self.pad.leaves(area, |_| true))
        };
        let place = |y: i32, room: i32| {
            let lines = text::wrap(words, text::fit(room - 2 * PAD));
            let wide = lines.iter().map(|line| text::width(line, 1)).max();
            let wide = wide.unwrap_or(0) + 2 * PAD;
            let tall = ROW * lines.len() as i32 + PAD;
            ([middle - wide / 2, y, wide, tall], lines)
        };
        let low = if self.world.rainbow.hold.is_some() {
            67
        } else {
            DAY_BOTTOM + 2
        };
        let under = card.map(|[_, y, _, tall]| y + tall + 2);
        let room = (middle - bars[0] - bars[2]).min(map[0] - middle) * 2 - PAD;
        for y in [Some(top + low), under].into_iter().flatten() {
            let widths = (NARROW..=room.max(NARROW)).rev().step_by(NARROWER);
            let mut places = widths.map(|room| place(y, room));
            if let Some(found) = places.find(|&(area, _)| is_clear(area)) {
                return found;
            }
        }
        place(top + low, NARROW)
    }

    pub(super) fn draw_raid(&self, canvas: &mut Canvas) {
        self.draw_raid_arrow(canvas);
        let Some(([x, y, wide, tall], lines)) = self.raid_plate() else {
            return;
        };
        let raid = &self.world.raid;
        let calm = matches!(raid.stage, RaidStage::Quiet | RaidStage::Over);
        // Пока тень грызёт, строка мигает.
        let hot = self.world.gnawed().is_some() && (self.world.clock.seconds * 4.) as i64 % 2 == 0;
        let (edge, ink) = match (calm, hot) {
            (true, _) => (blend(PLATE, LINE, 90), LINE),
            (_, true) => (DANGER, blend(DANGER, LINE, 230)),
            _ => (blend(PLATE, DANGER, 180), blend(DANGER, LINE, 120)),
        };
        let plate = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
        canvas.fill(plate, VEIL, (0, 0));
        canvas.border(x, y, wide, tall, edge);
        for (row, line) in (0..).zip(&lines) {
            let left = x + (wide - text::width(line, 1)) / 2;
            canvas.label(left, y + PAD + row * ROW, 1, line, ink);
        }
    }

    /// Где стоит стрелка к постройке или к месту, откуда идут враги главы, и куда ведёт. `None` — беды нет
    /// или её видно в кадре.
    fn raid_way(&self) -> Option<(Area, Vec2)> {
        let shown = self.indoors.is_none() && !self.has_window();
        let target = self
            .world
            .raid
            .target
            .map(|target| center((target.x, target.y)));
        let at = target.or_else(|| self.alarm_at()).filter(|_| shown)?;
        if self.seen_at(at).is_some() {
            return None;
        }
        self.sign_place(at, (SIGN, SIGN), self.card_way())
    }

    fn draw_raid_arrow(&self, canvas: &mut Canvas) {
        let Some(([x, y, wide, tall], way)) = self.raid_way() else {
            return;
        };
        let middle = Vec2::new((x + wide / 2).into(), (y + tall / 2).into());
        let back = |angle| middle + turned(way, angle) * BACK;
        let corners = [middle + way * NOSE, back(SPREAD), back(TAU - SPREAD)];
        canvas.over(&Draw::Triangle(corners, Rgba::opaque(DANGER)));
    }

    /// Столбик у метки базы: у сундука, который ею сделали, или в лагере.
    pub(super) fn draw_mark(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let mark = self.world.base_mark();
        let foot = center((mark.x, mark.y)).offset(0., -10.);
        if !frame.grow(SIZE as f32).contains(foot.x, foot.y) {
            return;
        }
        sketch.move_to(foot);
        sketch.rect(Rect::new(-1., -2., 2., 12.), POLE);
        let flag = [(0., -14.), (7., -8.), (0., -2.)];
        sketch.triangle(flag.map(|(x, y)| Vec2::new(x, y)), FLAG);
        sketch.rect(Rect::new(-8., -16., 16., 1.), TOP);
        sketch.move_to(Vec2::default());
    }

    /// На сколько точек сдвинуть постройку, которая вздрагивает под зубами.
    pub(super) fn shiver(&self) -> Option<((i32, i32), f64)> {
        let (cell, left) = self.world.gnawed()?;
        Some(((cell.x, cell.y), ((left * 40.).sin() * 1.5 * left).round()))
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            now::tests::screens,
            tests::{live, terrace},
        },
        *,
    };
    use mur_glitch_core::{
        body::cell_of,
        catalog::{Machine, Tile},
        worldgen::Cell,
    };

    /// Ночь третьего дня. В стольких клетках от котика — сундук, метка базы, к нему и придут.
    fn raided(mut scene: Scene, right: i32) -> (Scene, Cell) {
        let (x, y) = cell_of(scene.world.hero.position);
        let cell = Cell { x: x + right, y };
        let world = &mut scene.world;
        world.build(Machine::Chest, cell).unwrap();
        world.open_bag(Some(cell));
        world.mark_base();
        world.close_bag();
        (world.clock.day, world.clock.time) = (3, 0.7);
        live(&mut scene, 0.1);
        assert_eq!(scene.world.raid.target, Some(cell));
        (scene, cell)
    }

    #[test]
    fn plate_stands_under_the_clock_and_covers_nothing() {
        let advice = [
            "Дальше: закрой комнату дверью. Или поставь сундук у выхода.",
            "Почини: почтовая площадка. Возьми в лапу камень или хлам",
        ];
        let longest = advice.into_iter().max_by_key(|line| text::width(line, 1));
        let longest = longest.unwrap();
        for scene in screens() {
            let (mut scene, _) = raided(scene, 10);
            let (_, lines) = scene.raid_plate().unwrap();
            assert!(lines.join(" ").ends_with(", цель — сундук"));
            scene.world.gifts.waits = true;
            let mut wide = scene.now.card.clone().unwrap();
            wide.text = "Очень длинное дело, которому на карточке не хватает места".into();
            for card in [None, scene.now.card.clone(), Some(wide)] {
                scene.now.card = card;
                for hold in [None, Some(30.)] {
                    scene.world.rainbow.hold = hold;
                    let (area, lines) = scene.banner(longest);
                    let shape = scene.shape;
                    assert!(lines.len() <= 4, "{shape:?}: {lines:?}");
                    let mut panels = vec![scene.bars_area(), scene.map_area(), scene.clock_area()];
                    panels.extend(scene.card_area());
                    panels.extend(scene.gift_strip().map(|(x, y, wide)| [x, y, wide, 22]));
                    let clear = !panels.iter().any(|&panel| crosses(area, panel));
                    assert!(clear, "{shape:?}: {area:?}, {panels:?}");
                    assert!(scene.pad.leaves(area, |_| true), "{shape:?}: {area:?}");
                }
            }
        }
    }

    #[test]
    fn red_arrow_leads_to_a_far_target_and_stays_clear() {
        const RED: u32 = 0xff00_0000 | DANGER;
        for scene in screens() {
            let (mut scene, _) = raided(scene, 36);
            let (area, way) = scene.raid_way().unwrap();
            assert!(way.x() > 0.9);
            let taken = scene.panels().into_iter().chain(scene.card_way());
            assert!(!taken.into_iter().any(|panel| crosses(area, panel)));
            let ([x, y, wide, tall], width) = (area, scene.shape.size.0);
            let dots = scene.shot();
            let red =
                (y..y + tall).flat_map(|v| (x..x + wide).map(move |u| (v * width + u) as usize));
            assert!(red.filter(|&i| dots[i] == RED).count() > 50);
        }
        let (scene, _) = raided(terrace(), 5);
        assert!(scene.raid_way().is_none());
    }

    #[test]
    fn target_is_red_on_the_map_and_shivers_under_the_teeth() {
        let (mut scene, cell) = raided(terrace(), 15);
        let [left, top, wide, tall] = scene.map_area();
        let dot = |scene: &mut Scene| {
            let u = left + (2 * cell.x + 1) * wide / (2 * mur_glitch_core::terrain::WIDTH as i32);
            let v = top + (2 * cell.y + 1) * tall / (2 * mur_glitch_core::terrain::HEIGHT as i32);
            scene.shot()[(v * scene.shape.size.0 + u) as usize]
        };
        assert_eq!(dot(&mut scene), 0xff00_0000 | DANGER);
        let flag = |scene: &Scene| {
            let mut shapes = scene.sketch.list.iter();
            shapes.any(|shape| matches!(shape, Draw::Triangle(_, color) if *color == FLAG))
        };
        assert!(flag(&scene));

        // Котик закрыт в стальной коробке и не мешает.
        for up in 0..4 {
            for right in [-2, 2] {
                let (x, y) = cell_of(scene.world.hero.position);
                scene.world.set_tile(x + right, y - up, Tile::STEEL.0);
            }
        }
        let mut shifts = Vec::new();
        for _ in 0..45 * 60 {
            live(&mut scene, 1. / 60.);
            shifts.extend(scene.shiver().map(|(_, aside)| aside));
            if shifts.len() > 60 {
                break;
            }
        }
        assert!(shifts.contains(&1.) && shifts.contains(&-1.) && shifts.contains(&0.));
    }
}
