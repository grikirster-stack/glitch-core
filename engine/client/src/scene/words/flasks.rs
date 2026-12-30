//! Склянки и «Расколдунчик» на плашке и в ленте (`HUD.HINT_THROW_FLASK`, `HUD.HINT_CURE_DIG`,
//! `Player._fill_flask` и соседние строки). Что слышит облитый котик — в ядре,
//! engine/src/world/potion/words.rs.
use mur_glitch_core::{
    catalog::{
        balance::{CURE_PARTS, FLASK_WATER, LAVA_QUENCH_WATER},
        Item,
    },
    paws::Refusal,
    world::{cure_name, work::words::plural, GameWorld},
};

/// Полная склянка в лапе: с водой или с зельем.
pub(in crate::scene) fn throw(has_potion: bool, touch: bool) -> String {
    let aim = if has_potion {
        "облить друга или жителя"
    } else {
        "разобьётся, вода остудит лаву"
    };
    if touch {
        format!("Тапни — бросить склянку · {aim}")
    } else {
        format!("ПКМ — бросить склянку: {aim}")
    }
}

/// Пустая.
pub(in crate::scene) fn fill(touch: bool) -> &'static str {
    if touch {
        "Тапни воду — набрать склянку"
    } else {
        "ПКМ по воде — набрать склянку"
    }
}

/// Склянку наполнили впервые: зачем котику вода в ней.
pub(in crate::scene) fn filled() -> String {
    let count = FLASK_WATER / LAVA_QUENCH_WATER;
    let cells = plural(count.into(), ["клетка", "клетки", "клеток"]);
    format!("Склянка воды! Брось её на лаву издалека — {count} {cells} застынут камнем")
}

/// Почему пустая склянка не наполнилась.
pub(in crate::scene) fn refusal(why: Refusal) -> &'static str {
    match why {
        Refusal::Lava => "Лаву в склянку не набрать: горячо! Набери воды — и брось её на лаву",
        Refusal::NotWater => "Склянку наполняют водой: наведи на воду",
        Refusal::Shallow => "Воды тут на донышке — склянку не набрать",
        why => super::refusal(why),
    }
}

/// Как заколдованному снова стать котиком, следующий шаг: накопать породы, сделать «Расколдунчик»,
/// взять его в лапу, съесть.
pub(in crate::scene) fn cure(world: &GameWorld, rock: Item, touch: bool) -> String {
    let bag = &world.bag;
    if world.hero.is_cured_by(bag.selected_stack().item) {
        return if touch {
            "Тапни — съесть «Расколдунчик»".into()
        } else {
            "ПКМ — съесть «Расколдунчик» и стать котиком".into()
        };
    }
    let (left, have) = (world.hero.shape.left.ceil(), bag.count_of(rock));
    let step = if bag.count_of(Item::CURE_CANDY) > 0 {
        "Возьми «Расколдунчик» в лапу и съешь!".into()
    } else if have >= CURE_PARTS as u32 {
        "Открой рюкзак и сделай «Расколдунчик»!".into()
    } else {
        let rock = cure_name(rock);
        format!("Чтобы расколдоваться, накопай: {rock} {have}/{CURE_PARTS}")
    };
    format!("{step} · {left} с")
}
