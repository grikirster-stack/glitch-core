//! Команда на экране: плашка под миникартой и перекличка (scripts/net/net_team.gd и раздел «СЕТЬ: КОМАНДА» из
//! scripts/ui/hud.gd). Кто отозвался, у того на макушке и в плашке зелёный огонёк, кто молчит — у того красный.
use super::{friends::Friend, hud, minimap::BIO, now::Area, paint::bytes, Scene};
use crate::{
    render::{blend, Canvas},
    text,
};
use mur_glitch_core::{
    cat::Look,
    math::ceil,
    world::{Command, FarFriend},
};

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

    /// Есть ли кого звать: перекличка слышна только в этом краю.
    pub(super) fn has_company(&self) -> bool {
        self.friend_nicks().next().is_some()
    }

    /// Есть ли кому сказать: чат слышат и в других краях вселенной.
    pub(super) fn has_listeners(&self) -> bool {
        self.has_company() || self.is_shared() && !self.world.far_friends.is_empty()
    }

    /// Место плашки в кадре. На телефоне под миникартой кнопки, и плашки там нет.
    pub(super) fn team_area(&self) -> Option<Area> {
        let (near, far, _) = self.mates();
        let rows = (near.len() + far.len()) as i32;
        let [left, top, wide, tall] = self.map_area();
        let shown = rows > 0 && !self.by_touch();
        shown.then_some([left, top + tall + 3, wide, HEAD + rows * ROW])
    }

    /// Друзья для плашки — ближайшие, но в том порядке, в каком вошли: пока все рядом, строки не прыгают. Осталось
    /// место — за ними те, кто в других краях. Третье — сколько друзей не влезло.
    fn mates(&self) -> (Vec<&Friend>, &[FarFriend], usize) {
        let friends = self.party.iter().flat_map(|party| &party.friends);
        let friends: Vec<&Friend> = friends.collect();
        let here = self.world.hero.position;
        let gap = |i: usize| friends[i].hero.position.distance_squared_to(here);
        let mut near: Vec<usize> = (0..friends.len()).collect();
        near.sort_by(|&one, &other| gap(one).total_cmp(&gap(other)));
        near.truncate(SHOWN);
        near.sort();
        let far = &self.world.far_friends;
        let room = far.len().min(SHOWN - near.len());
        let more = friends.len() + far.len() - near.len() - room;
        let near = near.into_iter().map(|i| friends[i]);
        (near.collect(), &far[..room], more)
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
        let (friends, far, more) = self.mates();
        let tail = if more > 0 {
            format!(" +{more}")
        } else {
            String::new()
        };
        let room = text::fit(wide - 8 - text::width(&tail, 1));
        let words = text::cut(&words, room) + &tail;
        canvas.label(left + 4, top + 3, 1, &words, color);
        let here = friends.len() as i32;
        for (row, friend) in (here..).zip(far) {
            let y = top + HEAD + row * ROW;
            let place = text::cut(&self.far_place(friend), text::fit(wide / 2));
            let right = left + wide - 4 - text::width(&place, 1);
            draw_tag(canvas, (left, y), Look(friend.face), &friend.nick, right);
            canvas.label(right, y + 1, 1, &place, blend(hud::PLATE, hud::LINE, 154));
        }
        for (row, friend) in (0..).zip(friends) {
            let y = top + HEAD + row * ROW;
            let (from, long, thick) = HEALTH;
            let bar = left + wide - from;
            draw_tag(canvas, (left, y), friend.look, &friend.nick, bar);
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

/// Начало строки: квадратик цвета шёрстки и ник. Правее `right` он не заходит.
fn draw_tag(canvas: &mut Canvas, (left, y): (i32, i32), look: Look, nick: &str, right: i32) {
    let [r, g, b, _] = bytes(look.tag());
    let coat = u32::from_be_bytes([0, r, g, b]);
    canvas.rect(left + 4, y + 1, 6, 6, hud::LINE);
    canvas.rect(left + 5, y + 2, 4, 4, coat);
    let nick = text::cut(nick, text::fit(right - left - 18));
    canvas.label(left + 14, y + 1, 1, &nick, blend(coat, 0xffffff, 140));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::party::tests::Duo;
    use mur_glitch_core::{terrain::Biome, world::Port};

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
        let nicks = |scene: &Scene| {
            let (near, far, more) = scene.mates();
            let near = near.iter().map(|friend| friend.nick.clone());
            let far = far.iter().map(|friend| friend.nick.to_uppercase());
            (near.chain(far).collect::<Vec<_>>(), more)
        };
        let names = |names: &[&str]| names.iter().map(ToString::to_string).collect::<Vec<_>>();
        assert_eq!(nicks(scene), (names(&["Снежок", "Ириска", "Мята"]), 2));
        let [_, _, _, tall] = scene.team_area().unwrap();
        assert_eq!(tall, HEAD + SHOWN as i32 * ROW);

        // Кто в другом краю, тот в плашке после ближних. Рядом никого — она о нём одном.
        let far = |uid, nick: &str, place| FarFriend {
            uid,
            nick: nick.into(),
            face: 7,
            place: Port::Land(place),
        };
        scene.world.far_friends = vec![far(5, "Клёпа", Biome::Snow), far(6, "Рыжик", Biome::City)];
        assert_eq!(nicks(scene), (names(&["Снежок", "Ириска", "Мята"]), 4));
        scene.pretend_friends(&["Пушок"]);
        assert_eq!(nicks(scene), (names(&["Пушок", "КЛЁПА", "РЫЖИК"]), 0));
        scene.pretend_friends(&[]);
        assert_eq!(nicks(scene), (names(&["КЛЁПА", "РЫЖИК"]), 0));
        assert!(scene.has_listeners() && !scene.has_company());
        let [_, _, _, tall] = scene.team_area().unwrap();
        assert_eq!(tall, HEAD + 2 * ROW);
        duo.host.app.render(&mut vec![0; 640 * 360]);
    }
}
