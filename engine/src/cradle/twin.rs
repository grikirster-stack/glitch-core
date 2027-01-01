//! Двойник, у которого не было имени (docs/adr/0039-answer-me.md, глава 5, «Имя для двойника»): что он говорит, что бормочет во
//! сне котёнок и как двойник выглядит, когда он уже сам по себе. За раз — не длиннее ста сорока знаков, а перевод — в
//! engine/client/i18n/story.tsv. Правила — в `world::cradle::twin`, а как он гостит дома — в `world::twin`.

use super::art::Figure;
use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Look, Outfit, Pose},
    catalog::Rgba,
    math::Vec2,
    reactions::Face,
    telescope::clearing::actor,
};
use alloc::{format, string::String};

/// Котёнок бормочет во сне: пока двойник прячется, пока он ждёт имени и когда имя уже есть.
pub const MUMBLES: [&str; 3] = [
    "Хр-р… Кто-то ходит… Мой самый старый сон… Не гонись за ним, он пугливый…",
    "Мур… Это он за всеми повторял… Своего-то имени нет… Хр-р…",
    "Хр-р… Слышу: его позвали по имени… Какой хороший сон…",
];
/// За двойником погнались в первый раз.
pub const SCARED: &str = "Он тебя боится! Отвернись — и он подойдёт сам.";

/// Двойник осмелел и подошёл.
pub const HELLO: &str = "…Мяу? Ты за мной не гонишься?";
/// И что он говорит, пока имени у него нет, по кругу.
pub const ASKS: [&str; 3] = [
    "Я двойник. Помнишь, в письме: «Имени у меня нет. Придумаешь?» Это я дописал!",
    "Своего у меня ничего нет. Вот я и повторяю: за котиками, за тобой, за всеми.",
    "Возьми в лапу поющий кубик и дай мне. Два кубика — и будет имя!",
];

/// Ему дали первый слог.
pub fn first(syllable: &str) -> String {
    format!("«{syllable}…» Ой, щекотно! А дальше?")
}

/// Такое имя уже кто-то носит.
pub fn taken(name: &str) -> String {
    format!("«{name}»? Так уже кого-то зовут. А чужих имён с меня хватит! Давай другое.")
}

/// Имя сложили.
pub fn named(name: &str) -> String {
    format!("«{name}»… «{name}»! Это же я! Не чей-то двойник, а сам!")
}

/// О том же — лента.
pub fn told(name: &str) -> String {
    format!("Двойника теперь зовут «{name}»! Ночью он больше не кусается, а на перекличке отзовётся сам.")
}

/// Тот из семёрки, чей карандаш он таскал.
pub fn pencil(name: &str) -> String {
    format!("Карандаш оставь себе, «{name}». Теперь пиши от себя!")
}

/// Его именем хотели назвать островок.
pub fn mine(name: &str) -> String {
    format!("«{name}» — это же двойник! Придумай этому месту другое имя.")
}

/// Что он говорит, когда имя уже есть. Первое — с именем, остальные по кругу.
pub fn glad(name: &str) -> String {
    format!("«{name}»! Позови ещё раз. Ну пожалуйста!")
}
pub const TALK: [&str; 4] = [
    "Раньше я повторял, потому что боялся говорить сам. А теперь — просто для смеха!",
    "Ночью загляну к тебе домой. Увидишь меня в темноте — не пугайся, это я!",
    "Пошлёшь сигнал от ядра — я отзовусь. Сам, первый раз в жизни!",
    "Другие тени ещё спят. Я им шепчу, что бояться нечего, а они не слышат.",
];

/// Он пришёл ночью домой. Каждую ночь — другими словами.
pub fn visits(name: &str, night: usize) -> String {
    match night % 4 {
        0 => format!("Это я, «{name}»! Не пугайся. Я просто постою рядом."),
        1 => format!("«{name}» пришёл! Ты смотришь — я замираю. Такая игра!"),
        2 => "А у тебя и ночью уютно. Можно, я похожу хвостиком?".into(),
        _ => "Другие тени меня не слушают: они ещё спят. А я уже проснулся!".into(),
    }
}
/// И уходит на рассвете.
pub const DAWN: &str = "Светает. Мне пора, до ночи!";

/// Его позвали на перекличку — одни котики или вся семёрка.
pub fn answers(name: &str) -> String {
    format!("А я — {name}!")
}

/// Шёрстка «Глитч», ушки и шарфик, а за спиной ничего.
pub const LOOK: Look = Look(15 | 4 << 4 | 3 << 12);
/// Глаза того, у кого имени ещё нет: в темноте видно только их.
const EYES: Rgba = Rgba::opaque(0xF0306A);

/// Двойник с именем. Точка ноль — под лапками, `color` — голос первого слога: им светится значок на шарфике.
pub fn draw(canvas: &mut Canvas, color: Rgba, show: Figure, walks: bool) {
    actor(
        canvas,
        Vec2::default(),
        1.0,
        LOOK,
        Outfit::default(),
        Some(color),
        None,
        show.facing,
        walks,
        show.speaks,
        show.speaks.then_some(Face::Happy),
        0.0,
        show.time,
        show.is_calm,
    );
}

/// Глаза в темноте. Точка ноль — середина тела.
pub fn draw_eyes(canvas: &mut Canvas, pose: &Pose, facing: i32, light: f64) {
    let pose = Pose { facing, ..*pose };
    for eye in cat::eyes(&pose) {
        canvas.rect(eye.grow(1.0), EYES.alpha(0.25 * light));
        canvas.rect(
            Rect::new(eye.x, eye.y + 1.0, eye.w, eye.h - 2.0),
            EYES.alpha(light),
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::echo::song::title;
    use alloc::vec::Vec;

    /// Самое длинное имя: «Мур-мур-мур».
    #[test]
    fn nobody_talks_too_long() {
        let name = title(&[6, 6, 6]);
        let fixed = [SCARED, HELLO, DAWN].into_iter();
        let fixed = fixed.chain(MUMBLES).chain(ASKS).chain(TALK);
        let mut all: Vec<String> = fixed.map(String::from).collect();
        all.extend([first("Мур"), taken(&name), named(&name), told(&name)]);
        all.extend([pencil(&name), mine(&name), glad(&name), answers(&name)]);
        all.extend((0..4).map(|night| visits(&name, night)));
        for line in all {
            assert!(line.chars().count() <= 140, "{line}");
        }
    }
}
