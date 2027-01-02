//! Друзья на экране: котики с никами, метки на миникарте. Мир знает о друге всё, а походку и дрёму
//! помнит рисунок.
use super::{
    hud,
    paint::{bytes, Shown, SHADE},
    react::Gear,
    Scene,
};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    cat::{patch::Sewn, Gait, Look},
    catalog::Rgba,
    hero::Hero,
    math::Vec2,
    nap::Doze,
    reactions::Reactions,
    world::{FarFriend, GameWorld, Phantom, STEP},
};

/// Ник стоит на столько точек выше середины котика, над ушами и огоньком, и светлее его шёрстки на
/// такую долю.
const LIFT: i32 = 30;
const PALE: f64 = 0.55;
/// Котики стоят рядом — их ники встают друг над другом, столько рядов через столько точек.
const TIERS: i32 = 3;
const TIER: i32 = 12;
/// На тёмной плашке светлые буквы видно и на дневном небе.
const PLATE: Rgba = Rgba::rgb(0.13, 0.1, 0.13).alpha(0.6);

pub(super) struct Friend {
    pub uid: i64,
    pub nick: String,
    pub look: Look,
    pub hero: Hero,
    /// Какая доля сил у него осталась.
    pub health: f64,
    pub gear: Gear,
    /// Комната, в которой он сейчас. Чужую не видно.
    place: Place,
    gait: Gait,
    doze: Doze,
    reactions: Reactions,
}

/// В комнате ли котик и чей это дом.
type Place = (bool, Option<usize>);

fn place(world: &GameWorld) -> Place {
    (world.room().is_some(), world.guest_of())
}

impl Friend {
    fn new(uid: i64) -> Self {
        Self {
            uid,
            nick: String::new(),
            look: Look(0),
            hero: Hero::new(Vec2::default()),
            health: 1.,
            gear: Gear::default(),
            place: (false, None),
            gait: Gait::default(),
            doze: Doze::default(),
            reactions: Reactions::default(),
        }
    }

    /// Запомнить котика, которому сейчас достались поля мира. `calm` — игрок просил поменьше глитча.
    fn watch(&mut self, world: &GameWorld, calm: bool) {
        self.nick = world.sower.nick.clone();
        self.look = Look(world.statue_look.unwrap_or(0));
        self.hero = world.hero;
        self.health = world.hero.hp / world.traits.max_hp;
        self.gear = Gear::of(world);
        self.place = place(world);
        self.gait.step(&self.hero, STEP);
        self.doze.step(&self.hero, STEP);
        let swims = !self.place.0 && self.hero.is_in_water(&world.space());
        self.reactions.step(&self.hero, swims, calm, STEP);
    }

    fn shown(&self) -> Shown<'_> {
        Shown {
            hero: &self.hero,
            gait: &self.gait,
            doze: &self.doze,
            reactions: &self.reactions,
            look: self.look,
            gear: self.gear,
        }
    }
}

/// Где стоит ник: левый верхний угол букв и ширина.
type Tag = (i32, i32, i32);

/// Свободное место для ника над этим котиком. `None` — вокруг толпа, и ник закрыл бы чужие.
fn find_tag(at: Vec2, nick: &str, taken: &[Tag]) -> Option<Tag> {
    let Vec2 { x, y } = at.rounded();
    let wide = text::width(nick, 1);
    let (left, top) = (x as i32 - wide / 2, y as i32 - LIFT);
    let mut tiers = (0..TIERS).map(|tier| (left, top - tier * TIER, wide));
    tiers.find(|&(left, top, wide)| {
        let mut taken = taken.iter();
        taken.all(|&(x, y, w)| left + wide + 3 <= x || x + w + 3 <= left || (top - y).abs() >= TIER)
    })
}

/// Подпись над котиком, тон букв — его шёрстка.
fn draw_nick(sketch: &mut Canvas, (left, top, wide): Tag, nick: &str, look: Look) {
    let plate = Rect::new((left - 2) as f32, (top - 2) as f32, (wide + 3) as f32, 11.);
    sketch.rect(plate, PLATE);
    text::write(sketch, (left, top), nick, look.tag().lightened(PALE));
}

impl Scene {
    /// Мир прожил ход: посмотреть, что делают друзья. Свой котик после этого снова в полях мира.
    pub(super) fn meet_friends(&mut self) {
        let Some(party) = &mut self.party else { return };
        let world = &mut self.world;
        let own = world.seated();
        let mut known = std::mem::take(&mut party.friends);
        for who in (0..world.players()).filter(|&who| who != own) {
            world.pass_turn(who);
            let uid = world.uid_of(who);
            let old = known.iter().position(|friend| friend.uid == uid);
            let mut friend = old.map_or_else(|| Friend::new(uid), |old| known.swap_remove(old));
            friend.watch(world, self.less_glitch);
            party.friends.push(friend);
        }
        world.pass_turn(own);
    }

    /// Друзья с такими никами, которых в мире нет: окна проверяем и на полной команде.
    #[cfg(test)]
    pub(super) fn pretend_friends(&mut self, nicks: &[&str]) {
        let friends = nicks.iter().map(|&nick| Friend {
            nick: nick.into(),
            ..Friend::new(0)
        });
        self.party.as_mut().unwrap().friends = friends.collect();
    }

    pub(super) fn friend_nicks(&self) -> impl Iterator<Item = &str> {
        let friends = self.party.iter().flat_map(|party| &party.friends);
        friends.map(|friend| friend.nick.as_str())
    }

    /// Как зовётся край, где сейчас этот друг, на языке игрока: «Снег», «Мур-ви-лу».
    pub(super) fn far_place(&self, friend: &FarFriend) -> String {
        let name = self.world.port_name(friend.place);
        self.lang.shown(&name).into_owned()
    }

    /// Кто пришёл и вышел в других краях вселенной. Кто улетел отсюда или летит сюда, о том скажет его рейс.
    pub(super) fn meet_far_friends(&mut self, now: &[FarFriend], landing: &[i64]) {
        let world = &self.world;
        let is_new = |friend: &&FarFriend| {
            world.far_friend(friend.uid).is_none() && world.seat_of(friend.uid).is_none()
        };
        let is_gone = |friend: &&FarFriend| {
            let is_known = |known: &FarFriend| known.uid == friend.uid;
            !now.iter().any(is_known) && !landing.contains(&friend.uid)
        };
        let came = now.iter().filter(is_new).map(|friend| {
            let place = world.port_name(friend.place);
            format!("{} ({place}) теперь играет", friend.nick)
        });
        let left = world.far_friends.iter().filter(is_gone);
        let left = left.map(|friend| format!("{} выходит из игры", friend.nick));
        let news: Vec<String> = came.chain(left).collect();
        news.iter().for_each(|words| self.say(words));
    }

    /// Друзья, которые на той же улице или в той же комнате.
    pub(super) fn near_friends(&self) -> impl Iterator<Item = &Friend> {
        let here = place(&self.world);
        let friends = self.party.iter().flat_map(|party| &party.friends);
        friends.filter(move |friend| friend.place == here && !friend.hero.is_dead())
    }

    /// Вышивка своего котика. В общем мире — та, что пустил туда хозяин: без рисунков играют и без своего, иначе
    /// казалось бы, что его видят все.
    pub(super) fn own_sewn(&self) -> &Sewn {
        // В письме котик — не он сам, а тот, кто его написал: вышивки на нём нет.
        if self.is_shared() || self.world.is_letter() {
            &self.world.sewn
        } else {
            &self.sewn
        }
    }

    /// Вышивка другого котика. `None` — его здесь нет или игрок не хочет её видеть.
    pub(super) fn drawing_of(&self, uid: i64) -> Option<&Sewn> {
        let is_seen = self.shows_drawings && !self.hidden.contains_key(&uid);
        let seat = self
            .world
            .seat_of(uid)
            .filter(|_| self.is_shared() && is_seen);
        seat.map(|who| self.world.sewn_of(who))
    }

    /// Где сейчас виден этот котик. `None` — погиб или в другой комнате.
    pub(super) fn whereabouts(&self, uid: i64) -> Option<Vec2> {
        let hero = &self.world.hero;
        if self.world.uid_of(self.world.seated()) == uid {
            return (!hero.is_dead()).then_some(hero.position);
        }
        let mut friends = self.near_friends();
        let friend = friends.find(|friend| friend.uid == uid);
        friend.map(|friend| friend.hero.position)
    }

    /// Котики-птички. Их рисуют отдельно: перья светятся.
    pub(super) fn plumed(&self) -> Vec<Shown<'_>> {
        let own = self.editor_camera().is_none().then(|| self.own_cat());
        let friends = self.near_friends().map(Friend::shown);
        let cats = own.into_iter().chain(friends);
        cats.filter(Shown::is_plumed).collect()
    }

    /// `perched` — те, кто сидит с друзьями на крыше почты: там светло, и рисуют их отдельно.
    pub(super) fn draw_friends(&self, sketch: &mut Canvas, frame: Rect, perched: bool) {
        let near = frame.grow(SHADE);
        for friend in self.near_friends() {
            let at = friend.hero.position;
            if near.contains(at.x, at.y) && friend.hero.is_perched() == perched {
                sketch.move_to(Vec2::default());
                let stitch = self.drawing_of(friend.uid).map(Sewn::embroidery);
                self.draw_player(sketch, &friend.shown(), stitch, |_, _| {});
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// Ники не темнеют и ночью. У двойника он такой же: по нему его не узнать.
    pub(super) fn draw_nicks(&self, sketch: &mut Canvas, frame: Rect) {
        let near = frame.grow(SHADE);
        let friends = self.near_friends();
        let friends =
            friends.map(|friend| (friend.hero.position, friend.nick.as_str(), friend.look));
        let outside = self.indoors.is_none().then_some(&self.world.phantoms);
        let fakes = outside.into_iter().flatten().filter_map(|shade| {
            let (nick, look, _) = self.masked(shade)?;
            Some((shade.position, nick, look))
        });
        sketch.move_to(Vec2::default());
        let shown = friends.chain(fakes).chain(self.resident_nick());
        let mut shown: Vec<_> = shown.filter(|(at, ..)| near.contains(at.x, at.y)).collect();
        // Место достаётся тому, кто ближе.
        let here = self.world.hero.position;
        let gap = |at: Vec2| at.distance_squared_to(here);
        shown.sort_by(|(one, ..), (other, ..)| gap(*one).total_cmp(&gap(*other)));
        let mut taken = Vec::new();
        for (at, nick, look) in shown {
            if let Some(tag) = find_tag(at, nick, &taken) {
                draw_nick(sketch, tag, nick, look);
                taken.push(tag);
            }
        }
    }

    /// Чьим ником, видом и вышивкой прикрылся двойник. `None` — он один из котиков посёлка.
    pub(super) fn masked(&self, shade: &Phantom) -> Option<(&str, Look, Option<&Sewn>)> {
        let uid = shade.mask()?;
        let mut friends = self.party.as_ref()?.friends.iter();
        Some(match friends.find(|friend| friend.uid == uid) {
            Some(friend) => (&friend.nick, friend.look, self.drawing_of(uid)),
            None => (&self.world.sower.nick, self.look, Some(self.own_sewn())),
        })
    }

    /// Где на миникарте друзья и сосед мира и каким цветом. Кто зашёл в дом, того на карте нет.
    pub(super) fn beacons(&self) -> Vec<(Vec2, u32)> {
        let friends = self.party.iter().flat_map(|party| &party.friends);
        let outside = friends.filter(|friend| !friend.hero.is_dead() && !friend.hero.indoors);
        let outside = outside.map(|friend| (friend.hero.position, friend.look));
        let beacon = |(at, look): (Vec2, Look)| {
            let [r, g, b, _] = bytes(look.tag());
            (at, u32::from_be_bytes([0, r, g, b]))
        };
        let resident = self.resident_beacon();
        resident.into_iter().chain(outside).map(beacon).collect()
    }

    /// Плашка вверху кадра: хозяина мира не слышно.
    pub(super) fn draw_waiting(&self, canvas: &mut crate::render::Canvas) {
        let Some(words) = self.waiting_words() else {
            return;
        };
        let wide = text::width(&words, 1) + 12;
        let (x, y) = ((self.shape.size.0 - wide) / 2, self.shape.insets[1] + 44);
        canvas.rect(x, y, wide, 17, hud::PLATE);
        canvas.border(x, y, wide, 17, hud::DANGER);
        canvas.label(x + 6, y + 5, 1, &words, hud::LINE);
    }
}

#[test]
fn nicks_of_neighbours_stand_one_above_another() {
    let at = Vec2::new(100., 100.);
    let mut taken = Vec::new();
    for tier in 0..TIERS {
        let tag = find_tag(at, "Пушок", &taken).unwrap();
        assert_eq!(tag.1, 100 - LIFT - tier * TIER);
        taken.push(tag);
    }
    assert_eq!(
        find_tag(at, "Снежок", &taken),
        None,
        "толпа: ник закрыл бы чужие"
    );
    let aside = at.offset(f64::from(taken[0].2) + 20., 0.);
    assert_eq!(
        find_tag(aside, "Пушок", &taken).unwrap().1,
        taken[0].1,
        "в стороне места хватает"
    );
}
