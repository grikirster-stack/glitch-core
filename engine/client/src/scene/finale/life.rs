//! Итог игры с одной жизнью: котик выбился из сил, и мир закончился вместе с ней (`show_end` из
//! scripts/ui/end_screen.gd). Он свернулся клубочком и спит, а под ним — до какого дня дожил и что успел.
#[cfg(test)]
mod tests;

use super::{center, clock, About, Scene, STAGE, STEP};
use crate::{
    render::Canvas,
    text,
    title::{GOLD, LIGHT, MINT, TEXT},
};
use mur_glitch_core::{canvas, cat::waking::WakingCat, math::Vec2, world::Results};

/// Заголовок передышки: спокойный и тёплый.
const WARM: u32 = 0xffbd73;
/// Земля под спящим котиком и во сколько раз он крупнее, чем в мире. Огонёк над ним не долетает до слов.
const GROUND: i32 = 164;
const SCALE: f32 = 3.;

/// Шаг строк с итогами.
const ROW: i32 = 19;

pub(super) struct Life {
    results: Results,
    /// До какого дня он дожил в лучшей из прежних игр. Ноль — эта первая.
    best: i64,
    cat: WakingCat,
}

impl Life {
    /// Он спит и дышит.
    pub fn breathe(&mut self, calm: bool) {
        self.cat.step(0., calm, STEP);
    }

    /// Дожить до первого же вечера — ещё не рекорд.
    fn is_record(&self) -> bool {
        self.results.day > self.best.max(1)
    }
}

impl Scene {
    /// Единственная жизнь прожита: показать итог.
    pub(in crate::scene) fn open_last(&mut self) {
        self.conclude(About::Life(Life {
            results: self.world.results(),
            best: self.lived_best,
            cat: WakingCat::default(),
        }));
    }

    pub(super) fn draw_lived(&self, canvas: &mut Canvas, life: &Life) {
        let lang = self.lang;
        let (middle, room) = (STAGE.size.0 / 2, STAGE.size.0 - 40);
        let mut line = |y: i32, size: i32, words: &str, ink: u32| {
            let (size, words) = text::squeeze(words, size, room);
            center(canvas, middle, y, size, &words, ink);
        };
        line(8, 3, lang.text("Приключение окончено"), WARM);
        let rests = "Котик выбился из сил и свернулся клубочком.";
        line(36, 2, lang.text(rests), TEXT);

        let day = life.results.day.to_string();
        let day = lang.fill("День {day}", &[("day", &day)]);
        line(GROUND + 14, 4, &day, GOLD);
        if life.is_record() {
            line(GROUND + 48, 2, lang.text("Новый рекорд!"), MINT);
        } else if life.best > 0 {
            let best = life.best.to_string();
            let best = lang.fill("Рекорд: день {day}", &[("day", &best)]);
            line(GROUND + 48, 2, &best, LIGHT);
        }

        let mut sketch = canvas::Canvas::default();
        // Он спит слева от своей середины: голова у него справа.
        sketch.move_to(Vec2::new(f64::from(middle) + 18., GROUND.into()));
        let sewn = Some(self.own_sewn().embroidery());
        sketch.enlarged(SCALE, |sketch| {
            life.cat.draw(sketch, self.look, sewn, self.less_glitch);
        });
        canvas.sketch(&sketch.list);

        // Итоги в две колонки. Чего не делал, о том не напоминаем.
        let stats = self.life_stats(&life.results);
        let (rows, half) = (stats.len().div_ceil(2), STAGE.size.0 / 2);
        for (i, words) in stats.iter().enumerate() {
            let is_alone = i + 1 == stats.len() && i % 2 == 0;
            let x = if is_alone {
                middle
            } else {
                half / 2 + half * (i as i32 % 2)
            };
            let (size, words) = text::squeeze(words, 2, half - 12);
            let top = GROUND + 74 + (3 - rows as i32) * ROW / 2;
            center(canvas, x, top + i as i32 / 2 * ROW, size, &words, LIGHT);
        }
    }

    fn life_stats(&self, results: &Results) -> Vec<String> {
        let count = |key: &str, count: i64| {
            let words = self.lang.text(key).replacen("%d", &count.to_string(), 1);
            (count > 0).then_some(words)
        };
        let [done, all] = results.tasks;
        let tasks = count("Заданий: %d из %d", done);
        let time = self.lang.text("Время в игре: %d:%02d");
        let stats = [
            count("Добыто блоков: %d", results.mined),
            count("Сделано вещей: %d", results.crafted),
            count("Рассеяно теней: %d", results.shades),
            tasks.map(|words| words.replacen("%d", &all.to_string(), 1)),
            Some(time.replace("%d:%02d", &clock(results.seconds))),
        ];
        stats.into_iter().flatten().collect()
    }
}
