//! Скелет мурозавра в пещере Костяного края (`Game._tick_murosaur`). Кто дошёл до него первым, того помнит
//! хроника мира, а над рёбрами, что торчат из земли, взлетает салют.

use super::{Firework, GameWorld};
use crate::{
    body::{cell_of, TILE},
    godot::Variant,
    math::Vec2,
    sound::Sound,
    worldgen::{Area, Murosaur},
};
use alloc::{format, string::String};

/// Ракеты взлетают на столько точек выше рёбер и в стольких точках друг от друга.
const LIFT: f64 = 24.0;
const GAP: f64 = 40.0;
/// Что услышат друзья того, кто нашёл его первым.
const SKELETON: &str =
    "скелет мурозавра — древнего кота-великана! Пещера — под огромными рёбрами, что \
     торчат из земли.";

/// Левый верхний угол клетки.
fn corner(x: i32, y: i32) -> Vec2 {
    Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE)
}

impl GameWorld {
    /// Котик зашёл в пещеру: игра говорит ему, что это, и дарит рыбок. Каждому котику — один раз.
    pub(super) fn find_skeleton(&mut self) {
        let murosaur = self.land.murosaur.filter(|_| !self.is_workshop());
        let Some(murosaur) = murosaur.filter(|_| !self.hero.is_dead()) else {
            return;
        };
        let Area { x, y, w, h } = murosaur.cave;
        let room = Area {
            x: x - 1,
            y: y - 1,
            w: w + 2,
            h: h + 2,
        };
        let (x, y) = cell_of(self.hero.position);
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let seen = game.list("muro_seen");
        if !room.contains(x, y) || seen.iter().any(|cat| cat.as_int() == Some(self.uid)) {
            return;
        }
        let mut seen = seen.to_vec();
        seen.push(self.uid.into());
        let is_first = !game.flag("muro_found", false);
        let words: String = match game.text("muro_by", "") {
            _ if is_first => {
                "Это же скелет мурозавра — древнего кота-великана! Находка твоя: о ней теперь пишет \
                 хроника мира."
                    .into()
            }
            "" => "Скелет мурозавра — древнего кота-великана! Его уже находили до тебя.".into(),
            nick => {
                format!("Скелет мурозавра — древнего кота-великана! Первым его нашёл котик {nick}.")
            }
        };
        self.said.push(words);
        self.set_game("muro_seen", Variant::Array(seen));
        if is_first {
            self.celebrate(murosaur);
            self.tell_friends(&match self.sower.nick.as_str() {
                "" => format!("Найден {SKELETON}"),
                nick => format!("Котик {nick} нашёл {SKELETON}"),
            });
        }
        self.pay_skeleton();
    }

    fn celebrate(&mut self, Murosaur { cave, mark }: Murosaur) {
        let nick = self.sower.nick.clone();
        self.set_game("muro_found", true.into());
        self.set_game("muro_by", nick.as_str().into());
        self.note("muro", &nick, 1);
        for i in 0..3 {
            let at = corner(mark.x, mark.y).offset(f64::from(i - 1) * GAP, -LIFT);
            let look = Some((self.land.seed + i64::from(i) * 5) & 0xFF);
            self.fireworks.push(Firework::Salute { at, look });
        }
        let floor = corner(cave.x + cave.w / 2, cave.y + cave.h);
        self.hear_from(floor, Sound::Fanfare, -6.0, 1.0);
    }
}
