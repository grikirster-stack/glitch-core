//! Что клиент пишет своим шрифтом во дворах соседей по ярмарке: название на вывеске, число побед и имя над
//! лазутчиком. Сами вывески и флажки рисует engine/src/machines/sign.rs.
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    machines::{Wins, PLATE},
    shades,
    world::{GameWorld, Phantom, Work},
};

const TITLE: Rgba = Rgba::opaque(0xFFF4D5);
const COUNT: Rgba = Rgba::opaque(0xF4F0E6);
/// Высота букв.
const TALL: i32 = 7;

/// Слова у копилки: название двора и сколько побед, если флажками их уже не показать. Начало координат —
/// середина копилки.
pub(super) fn draw_words(sketch: &mut Canvas, world: &GameWorld, i: usize) {
    let building = &world.buildings[i];
    let Work::Pail(pail) = &building.work else {
        return;
    };
    let count = pail.owner.map_or(0, |owner| world.fair.flags_of(owner));
    let wins = match world.sign_at(building.cell) {
        Some(bot) => {
            let left = bot.side() as i32 - text::width(bot.name(), 1) / 2;
            text::write(sketch, (left, -72), bot.name(), TITLE);
            Wins::on_sign(bot, count)
        }
        None => Wins::over_pail(count),
    };
    if let Some((label, spot)) = wins.label() {
        let (left, top) = (spot.x as i32, spot.y as i32 - TALL);
        let plate = [left - 2, top - 1, text::width(&label, 1) + 3, TALL + 2];
        let [x, y, w, h] = plate.map(|side| side as f32);
        sketch.rect(Rect::new(x, y, w, h), PLATE);
        text::write(sketch, (left, top), &label, COUNT);
    }
}

/// Что у тени-воровки и у лазутчика светится ночью. Над лазутчиком — имя соседа: видно, с кем вражда.
pub(super) fn draw_signs(sketch: &mut Canvas, shade: &Phantom) {
    shades::signs(sketch, &shade.shade(), shade.stolen() > 0);
    if let Some(bot) = shade.spies_for() {
        let left = -text::width(bot.name(), 1) / 2;
        text::write(sketch, (left, -21), bot.name(), bot.scarf());
    }
}
