//! Мешок, который вернули снизу (docs/adr/0039-answer-me.md, «Мешок вернули снизу»). Где котик погиб, там и лежит его быстрый ряд,
//! и за ним идут. А новичок попадал в ту же беду снова и снова: семь раз нырял за мешком в одно озеро, девять раз падал в одну
//! шахту. Поэтому второй раз подряд за мешком не ходят: котик просыпается дома, из-под земли стучат, и мешок вылетает рядом с
//! ним.
//!
//! Кто его вернул, никто не говорит, но мешок тёплый: это ещё одна примета того, кто стучит. Когда история рассказана, его
//! приносит огонёк котёнка. А где её нет, мешок просто находится дома. В Godot он всегда ждёт там, где упал.

use super::{Chime, GameWorld, Memo, StoryStep, STEP};
use crate::{
    body::{cell_of, center},
    hero::Hurt,
    math::Vec2,
    sound::Sound,
    world::Loot,
    worldgen::Cell,
};

/// Ближе стольких точек и не позже стольких секунд — это та же самая беда.
const SAME: f64 = 24.0 * 16.0;
const SOON: f64 = 600.0;
/// Мешок ищут не дальше стольких точек от места гибели: он мог упасть в шахту.
const FALLS: f64 = 60.0 * 16.0;
/// Ближе стольких точек к беде карточка за рудой пока не зовёт.
const AROUND: f64 = 10.0 * 16.0;
/// Столько секунд стучат, прежде чем мешок вылетит, и столько он летит, пока не дастся в лапы.
const KNOCKS: f64 = 1.3;
const FLIES: f64 = 1.0;
/// С какой скоростью он вылетает. Мешков бывает несколько, и летят они в разные стороны.
const TOSS: f32 = -240.0;
const APART: [f32; 5] = [0.0, 30.0, -30.0, 60.0, -60.0];
/// В скольких столбцах от котика он вылетит, ближние к нему последними, и на сколько клеток ниже или выше.
const ASIDE: [i32; 6] = [2, -2, 3, -3, 1, -1];
const STEEP: i32 = 3;

const FROM_BELOW: &str =
    "Тук, тук, ту-у-ук — и из-под земли вылетел твой мешок! Он тёплый: кто-то нёс его снизу.";
const BY_KITTEN: &str = "Огонёк котёнка принёс твой мешок домой!";
const KITTEN_SAYS: &str = "Твой мешок! Я его нашёл и сам донёс.";
const FOUND: &str = "Твой мешок нашёлся: он уже дома, рядом с тобой!";

/// Поле раздела игры: возвращали ли котику мешок снизу и знает ли об этом деревня.
pub(in crate::world) const RETURNED: &str = "sack_returned";

/// Беда, в которую котик попал в последний раз.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(in crate::world) struct Mishap {
    at: Vec2,
    when: f64,
    hurt: Option<Hurt>,
    /// Второй раз подряд здесь же.
    is_again: bool,
    /// Мешок уже несут: через столько секунд он вылетит в этой точке.
    parcel: Option<(f64, Vec2)>,
}

/// Кто возвращает мешок.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Finder {
    /// Тот, кто стучит.
    Below,
    /// Котёнок из нового мира.
    Kitten,
    Nobody,
}

/// Мешок ли это того, чей номер `uid`, и из той ли он беды.
fn is_from(loot: &Loot, uid: i64, mishap: Vec2) -> bool {
    let is_own = loot.bag_owner.is_none_or(|owner| owner == uid);
    is_own && loot.drop.position.distance_to(mishap) <= FALLS
}

impl GameWorld {
    /// Котик погиб здесь. Та же ли это беда, что и в прошлый раз?
    pub(in crate::world) fn note_mishap(&mut self) {
        let (at, when) = (self.hero.position, self.clock.seconds);
        let is_same = |old: Mishap| old.at.distance_to(at) < SAME && when - old.when < SOON;
        self.focus.mishap = Some(Mishap {
            at,
            when,
            hurt: self.hero.hurt,
            is_again: !self.bell_only && self.focus.mishap.is_some_and(is_same),
            parcel: None,
        });
    }

    /// Здесь котик погиб дважды подряд: пока карточка сюда не зовёт.
    pub(in crate::world) fn is_mishap(&self, Cell { x, y }: Cell) -> bool {
        self.focus.mishap.is_some_and(|mishap| {
            let is_fresh = self.clock.seconds - mishap.when < SOON;
            let away = mishap.at.distance_to(center((x, y)));
            mishap.is_again && is_fresh && away < AROUND
        })
    }

    /// Чего беречься по дороге к мешку.
    pub(in crate::world) fn sack_words(&self) -> &'static str {
        let mishap = self.focus.mishap.filter(|_| !self.bell_only);
        match mishap.and_then(|mishap| mishap.hurt) {
            Some(Hurt::Fall) => "Спускайся по стенке, а не прыгай",
            Some(Hurt::Drown) => "Он под водой: вдохни — и ныряй ненадолго",
            Some(Hurt::Lava) => "Там лава: подходи тихонько",
            Some(Hurt::Shadow) => "Там бродят тени: возьми фонарь, света они боятся",
            Some(Hurt::Ninja) => "Там ниндзя: отбивай его звёздочки",
            Some(Hurt::Worm) if self.worm_rests() => "Червь спит до рассвета: иди спокойно",
            Some(Hurt::Worm) => "Там Большой червь: копай тихо, он идёт на шум",
            Some(Hurt::Giant) => "Там Большой Мур: обойди его стороной",
            None => "",
        }
    }

    fn finder(&self) -> Finder {
        if self.kitten_hears() {
            Finder::Kitten
        } else if self.sings_name() || self.sees_lamps() {
            Finder::Below
        } else {
            Finder::Nobody
        }
    }

    /// Котик проснулся дома после той же беды: мешок ему уже несут. `false` — идти за ним самому.
    pub(in crate::world) fn send_parcel(&mut self) -> bool {
        let mishap = self.focus.mishap.filter(|mishap| mishap.is_again);
        let Some(mishap) = mishap else {
            return false;
        };
        if !self
            .loot
            .iter()
            .any(|loot| is_from(loot, self.uid, mishap.at))
        {
            return false;
        }
        let at = self.sack_exit();
        self.focus.mishap = Some(Mishap {
            parcel: Some((KNOCKS, at)),
            ..mishap
        });
        self.mark_sack(None);
        match self.finder() {
            Finder::Below => {
                let mut chime = Chime::parcel(at);
                // Днём внизу спят и стучат сквозь сон.
                chime.is_soft = !self.is_awake_below();
                self.start_chime(chime);
            }
            Finder::Kitten => {
                self.knock.host = self.uid;
                self.call_wisp();
            }
            Finder::Nobody => {}
        }
        true
    }

    /// Шаг посылки: отстучали — и мешок вылетает.
    pub(in crate::world) fn step_parcel(&mut self) {
        let Some(mishap) = &mut self.focus.mishap else {
            return;
        };
        let Some((left, at)) = &mut mishap.parcel else {
            return;
        };
        *left -= STEP;
        if *left <= 0.0 {
            let (from, to) = (mishap.at, *at);
            mishap.parcel = None;
            self.toss_parcel(from, to);
        }
    }

    fn toss_parcel(&mut self, from: Vec2, to: Vec2) {
        let uid = self.uid;
        let sacks = self.loot.iter_mut();
        let sacks = sacks.filter(|loot| is_from(loot, uid, from));
        for (sack, &aside) in sacks.zip(APART.iter().cycle()) {
            sack.drop.fling(to, Vec2 { x: aside, y: TOSS }, FLIES);
        }
        self.mark_sack(Some(to));
        self.hear_from(to, Sound::Pickup, -6.0, 0.75);
        match self.finder() {
            Finder::Below => {
                self.recite(FROM_BELOW);
                self.jot(Memo::Story(StoryStep::SackBack));
                if self.tally(RETURNED) == 0 {
                    self.set_game(RETURNED, 1_i64.into());
                }
            }
            Finder::Kitten => {
                self.recite(BY_KITTEN);
                if let Some(wisp) = &mut self.knock.wisp {
                    wisp.say([KITTEN_SAYS.into()].into());
                }
            }
            Finder::Nobody => self.said.push(FOUND.into()),
        }
    }

    /// Где мешок вылетит: рядом с котиком, на свободной клетке с твёрдой землёй.
    fn sack_exit(&self) -> Vec2 {
        let (x, y) = cell_of(self.hero.position);
        let spot = ASIDE.into_iter().find_map(|right| {
            let mut rows = (y - STEEP..=y + STEEP).map(|y| Cell { x: x + right, y });
            rows.find(|&cell| self.takes_knock(cell))
        });
        spot.map_or(self.hero.position, |Cell { x, y }| {
            center((x, y)).offset(0.0, 4.0)
        })
    }
}
