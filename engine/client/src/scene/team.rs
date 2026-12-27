//! Команда на экране: плашка под миникартой и перекличка (scripts/net/net_team.gd и раздел «СЕТЬ: КОМАНДА» из
//! scripts/ui/hud.gd). Кто отозвался, у того на макушке и в плашке зелёный огонёк, кто молчит — у того красный.
use super::{hud, minimap::BIO, now::Area, paint::bytes, Scene};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{math::ceil, world::Command};

/// Высота шапки плашки и строки друга.
const HEAD: i32 = 13;
const ROW: i32 = 11;
/// Полоска здоровья: от правого края плашки, ширина и толщина. За ней огонёк.
const HEALTH: (i32, i32, i32) = (44, 32, 3);
const LAMP: i32 = 4;
const ANSWERED: u32 = 0x5cf08c;
/// Меньше такой доли здоровья — беда.
const WEAK: f64 = 0.35;

impl Scene {
    /// Клавиша G: позвать друзей, а если уже зовут — отозваться.
    pub(crate) fn call_friends(&mut self) {
        if self.is_shared() {
            self.ask(Command::RollCall);
        }
    }

    /// Зовут ли котика, пока он молчит.
    pub(crate) fn is_called(&self) -> bool {
        self.is_shared() && self.world.lamp() == Some(false)
    }

    /// Есть ли кого звать.
    pub(super) fn has_company(&self) -> bool {
        self.friend_nicks().next().is_some()
    }

    /// Место плашки в кадре. На телефоне под миникартой кнопки, и плашки там нет.
    pub(super) fn team_area(&self) -> Option<Area> {
        let rows = self.friend_nicks().count() as i32;
        let [left, top, wide, tall] = self.map_area();
        let shown = rows > 0 && !self.by_touch();
        shown.then_some([left, top + tall + 3, wide, HEAD + rows * ROW])
    }

    pub(super) fn draw_team(&self, canvas: &mut Canvas) {
        let Some([left, top, wide, tall]) = self.team_area() else {
            return;
        };
        canvas.rect(left, top, wide, tall, hud::PLATE);
        canvas.border(left, top, wide, tall, blend(hud::PLATE, hud::LINE, 64));
        let (words, color) = match ceil(self.world.roll_call) {
            0 => ("Команда".into(), blend(hud::PLATE, hud::LINE, 154)),
            left if self.is_called() => {
                let words = format!("Перекличка: {left} с. G - я тут");
                (self.labels().line(&words), BIO)
            }
            left => (format!("Перекличка: {left} с"), BIO),
        };
        canvas.label(left + 4, top + 3, 1, &words, color);
        let friends = self.party.iter().flat_map(|party| &party.friends);
        for (row, friend) in (0..).zip(friends) {
            let y = top + HEAD + row * ROW;
            let [r, g, b, _] = bytes(friend.look.tag());
            let coat = u32::from_be_bytes([0, r, g, b]);
            canvas.rect(left + 4, y + 1, 6, 6, hud::LINE);
            canvas.rect(left + 5, y + 2, 4, 4, coat);
            let (from, long, thick) = HEALTH;
            let bar = left + wide - from;
            let nick = text::cut(&friend.nick, text::fit(bar - left - 18));
            canvas.label(left + 14, y + 1, 1, &nick, blend(coat, 0xffffff, 140));
            if friend.hero.is_dead() {
                canvas.label(bar, y + 1, 1, "спит", hud::DANGER);
                continue;
            }
            let share = friend.health.clamp(0., 1.);
            let color = if share > WEAK {
                hud::HEALTH
            } else {
                hud::DANGER
            };
            canvas.rect(bar, y + 3, long, thick, hud::PLATE_HI);
            canvas.rect(
                bar,
                y + 3,
                (share * f64::from(long)).round() as i32,
                thick,
                color,
            );
            if let Some(answered) = friend.gear.lamp {
                let color = if answered { ANSWERED } else { hud::DANGER };
                canvas.rect(left + wide - LAMP - 4, y + 2, LAMP, LAMP, color);
            }
        }
    }
}
