//! Сказка на ночь в новом мире (docs/adr/0039-answer-me.md, глава 5): что котёнок говорит до неё и после, где над поляной
//! встают огоньки друзей и как между ними тянется красная нитка. Сами сказки — в [`crate::afar::tales`], кто и когда
//! рассказывает — в `world::cradle::bedtime`. Перевод слов — в engine/client/i18n/story.tsv.

use crate::{
    afar::{tales::Tale, ROUND},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
};

/// Котёнок рад сказке, по кругу.
pub const LISTENS: [&str; 3] = [
    "Сказку? Ура! Тс-с… Смотри вверх: звёзды сейчас сами расскажут!",
    "Ещё сказку! Только до самого конца. Я не усну, честно!",
    "Сказку на ночь! Мурра тоже слушает: гляди, ушки навострила.",
];
/// Друзей в этом хороводе ещё не семь, и сказка обрывается.
pub const GOES_ON: [&str; 2] = [
    "А дальше? Дальше знает следующая звезда! Слетаем к ней?",
    "Ой, на самом интересном! Найдём следующую звезду — и узнаем, что дальше.",
];
/// Дослушал до ответа.
pub const SLEEPS: [&str; 3] = [
    "Хорошая сказка… А я уже почти сплю. Хр-р…",
    "Так вот оно что! Теперь я спокоен. Спокойной ночи… Хр-р…",
    "Ещё одну… завтра. Глазки закрылись сами. Мур…",
];

/// Его тронули, пока он спал.
pub const WAKES: &str = "Мур?.. Я не сплю! Я слушал с закрытыми глазами.";

/// Одна единица картинки сказки — столько точек мира, а середина её — столько точек вправо и вверх от середины поляны.
const UNIT: f64 = 5.0;
const MIDDLE: (f64, f64) = (32.0, -110.0);
const THREAD: Rgba = Rgba::opaque(0xE8504A);
/// Через сколько точек нитка делает стежок и какой он длины.
const STITCH: (f64, f64) = (4.0, 2.0);

/// Где над поляной стоит огонёк этой звезды. `glade` — точка на траве посреди поляны.
pub fn place(tale: &Tale, star: usize, glade: Vec2) -> Vec2 {
    let (right, down) = tale.picture[star % ROUND];
    let (x, y) = (f64::from(right) * UNIT, f64::from(down) * UNIT);
    glade.offset(MIDDLE.0 + x, MIDDLE.1 + y)
}

/// Под картинкой, на краю травы: ниже пустая земля, и слова звёзд висят там.
pub fn foot(glade: Vec2) -> Vec2 {
    glade.offset(MIDDLE.0, 0.0)
}

/// Кусок нитки от одной звезды к другой. `share` — какую часть пути она уже прошла, `light` — насколько ярка.
pub fn draw_thread(canvas: &mut Canvas, [from, to]: [Vec2; 2], share: f64, light: f64) {
    let way = to - from;
    let long = from.distance_to(to);
    let count = (long * share / STITCH.0) as i32;
    for i in 0..count {
        let at = from + way * (f64::from(i) * STITCH.0 / long.max(1.0));
        let stitch = at.rounded();
        let size = STITCH.1 as f32;
        canvas.rect(
            Rect::new(stitch.x - size * 0.5, stitch.y - size * 0.5, size, size),
            THREAD.alpha(light),
        );
    }
}

/// Звезда, до которой ещё не долетели: место её в картинке уже видно.
pub fn draw_unknown(canvas: &mut Canvas, at: Vec2, light: f64) {
    let Vec2 { x, y } = at.rounded();
    let dim = Rgba::WHITE.alpha(0.7 * light);
    for (right, down) in [(-4.0, 0.0), (4.0, 0.0), (0.0, -4.0), (0.0, 4.0)] {
        canvas.rect(Rect::new(x + right - 0.5, y + down - 0.5, 1.0, 1.0), dim);
    }
    canvas.rect(Rect::new(x - 1.0, y - 1.0, 2.0, 2.0), dim);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::afar::tales::TALES;

    #[test]
    fn nobody_talks_too_long() {
        for line in LISTENS
            .iter()
            .chain(&GOES_ON)
            .chain(&SLEEPS)
            .chain([&WAKES])
        {
            assert!(line.chars().count() <= 140, "{line}");
        }
    }

    /// Картинка висит над головами, но ниже верхнего края кадра: до него от травы сто девяносто точек.
    #[test]
    fn every_picture_hangs_over_the_glade() {
        let glade = Vec2::new(1000.0, 500.0);
        for tale in &TALES {
            for star in 0..ROUND {
                let at = place(tale, star, glade);
                let up = f64::from(glade.y - at.y);
                assert!((60.0..=160.0).contains(&up), "{}: {up}", tale.title);
                assert!((at.x - glade.x).abs() < 100.0, "{}", tale.title);
            }
        }
    }
}
