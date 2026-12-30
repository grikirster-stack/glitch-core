//! Команда на экране: плашка под миникартой и перекличка (scripts/net/net_team.gd и раздел «СЕТЬ: КОМАНДА» из
//! scripts/ui/hud.gd). Кто отозвался, у того на макушке и в плашке зелёный огонёк, кто молчит — у того красный.
use super::{friends::Friend, hud, minimap::BIO, now::Area, paint::bytes, Scene};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{math::ceil, world::Command};

/// Высота шапки плашки и строки друга.
const HEAD: i32 = 13;
const ROW: i32 = 11;
/// Строк в плашке: на сервере котиков бывает и тридцать, а нужны те, кто рядом (`TEAM_MAX`).
const SHOWN: usize = 3;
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
        let rows = self.friend_nicks().count().min(SHOWN) as i32;
        let [left, top, wide, tall] = self.map_area();
        let shown = rows > 0 && !self.by_touch();
        shown.then_some([left, top + tall + 3, wide, HEAD + rows * ROW])
    }

    /// Друзья для плашки — ближайшие, но в том порядке, в каком вошли: пока все рядом, строки не прыгают. И сколько
    /// друзей не влезло.
    fn mates(&self) -> (Vec<&Friend>, usize) {
        let friends = self.party.iter().flat_map(|party| &party.friends);
        let friends: Vec<&Friend> = friends.collect();
        let here = self.world.hero.position;
        let gap = |i: usize| friends[i].hero.position.distance_squared_to(here);
        let mut near: Vec<usize> = (0..friends.len()).collect();
        near.sort_by(|&one, &other| gap(one).total_cmp(&gap(other)));
        near.truncate(SHOWN);
        near.sort();
        let more = friends.len() - near.len();
        (near.into_iter().map(|i| friends[i]).collect(), more)
    }

    pub(super) fn draw_team(&self, canvas: &mut Canvas) {
        let Some([left, top, wide, tall]) = self.team_area() else {
            return;
        };
        canvas.rect(left, top, wide, tall, hud::PLATE);
        canvas.border(left, top, wide, tall, blend(hud::PLATE, hud::LINE, 64));
        let (words, color) = match ceil(self.world.roll_call) {
            0 => ("Команда".into(), blend(hud::PLATE, hud::LINE, 154)),
            left if self.is_called() => (format!("Перекличка: {left} с. G - я тут"), BIO),
            left => (format!("Перекличка: {left} с"), BIO),
        };
        let words = self.tell(&words);
        let (friends, more) = self.mates();
        let tail = if more > 0 {
            format!(" +{more}")
        } else {
            String::new()
        };
        let room = text::fit(wide - 8 - text::width(&tail, 1));
        let words = text::cut(&words, room) + &tail;
        canvas.label(left + 4, top + 3, 1, &words, color);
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
                let asleep = self.lang.text("спит");
                let bar = bar.min(left + wide - 4 - text::width(asleep, 1));
                canvas.label(bar, y + 1, 1, asleep, hud::DANGER);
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::party::tests::Duo;

    #[test]
    fn the_plate_keeps_the_nearest_friends_in_the_order_they_came() {
        let mut duo = Duo::new("crowd");
        let scene = duo.host.scene();
        scene.pretend_friends(&["Пушок", "Снежок", "Клёпа", "Ириска", "Мята"]);
        let here = scene.world.hero.position;
        let friends = &mut scene.party.as_mut().unwrap().friends;
        for (friend, gap) in friends.iter_mut().zip([500., 20., 900., 10., 30.]) {
            friend.hero.position = here.offset(gap, 0.);
        }
        let (mates, more) = scene.mates();
        let nicks: Vec<&str> = mates.iter().map(|mate| &*mate.nick).collect();
        assert_eq!((nicks, more), (vec!["Снежок", "Ириска", "Мята"], 2));
        let [_, _, _, tall] = scene.team_area().unwrap();
        assert_eq!(tall, HEAD + SHOWN as i32 * ROW);
        duo.host.app.render(&mut vec![0; 640 * 360]);
    }
}
