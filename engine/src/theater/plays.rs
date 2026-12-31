//! Что куклы показывают в каждой строчке. Порядок сказок и строчек — как в [`crate::afar::tales::TALES`].

use super::{
    prop, Glance,
    Moves::{
        Breathes, Falls, Flies, Hops, Pushed, Pushes, Rises, Rolls, Slides, Still, Sways, Tossed,
        Tosses,
    },
    Puppet::{
        Antenna, Asleep, Ball, Cheese, Choir, Drops, Eye, Fish, Glint, Hill, Jug, Kir, Kitten,
        Moon, Mouse, Mug, Murra, Note, Paw, Pebble, Phases, Prints, Pupil, Purr, Radio, Slice,
        Snore, Sock, Star, Sunny, Tag, Telescope, Thread, Tim, Torch, Tower, Trail, Tree, Waves,
        You,
    },
    Scene,
    Side::{Left, Right},
    Slice as Rest, Trail as Look, Voices,
};
use crate::afar::ROUND;

/// Сказка на сцене: семь строчек и картинка, которую нитка нарисовала на небе.
pub(super) struct Play {
    pub lines: [Scene; ROUND],
    pub picture: Scene,
}

/// Кошка на небе спит, и глаза у неё закрыты.
const MURRA: Scene = &[
    prop(Thread(ROUND), 0, 13, Still),
    prop(Asleep, 0, 13, Still),
];
const PICTURE: Scene = &[prop(Thread(ROUND), 0, 13, Still)];

/// «Куда укатился красный клубок?»
const BALL: [Scene; ROUND] = [
    &[prop(Star, -14, 21, Still), prop(Ball, 0, 8, Rolls(17.0))],
    &[
        prop(Star, -14, 21, Still),
        prop(Star, 13, 20, Still),
        prop(Ball, 0, 8, Rolls(44.0)),
    ],
    &[prop(Ball, 0, 8, Sways), prop(Purr, 10, 17, Rises)],
    &[prop(Ball, 2, 8, Pushed), prop(Paw, 17, 8, Pushes)],
    &[
        prop(Asleep, -7, 19, Still),
        prop(Snore, 8, 20, Rises),
        prop(Ball, 2, 7, Pushed),
        prop(Paw, 17, 7, Pushes),
    ],
    &[prop(Thread(5), 0, 13, Still)],
    MURRA,
];

/// «Кто съел такую большую рыбу?»
const FISH: [Scene; ROUND] = [
    &[prop(Fish, 2, 13, Sways)],
    &[
        prop(Fish, 2, 13, Still),
        prop(Glint, -7, 19, Hops),
        prop(Glint, 9, 8, Hops),
    ],
    &[prop(Fish, 0, 13, Still), prop(Waves, 16, 13, Still)],
    &[
        prop(Fish, 2, 19, Still),
        prop(Tim, -13, 5, Sways),
        prop(Kir, 13, 5, Sways),
    ],
    &[
        prop(Fish, 2, 19, Still),
        prop(Radio, -3, 4, Still),
        prop(Tim, -13, 5, Still),
        prop(Kir, 13, 5, Hops),
    ],
    &[
        prop(Fish, 0, 17, Hops),
        prop(Waves, 16, 17, Still),
        prop(Kitten(5), 13, 5, Hops),
    ],
    &[
        prop(Antenna, 0, 0, Still),
        prop(Tim, -12, 5, Hops),
        prop(Kir, 12, 5, Hops),
    ],
];

/// «Где второй носок?»
const SOCK: [Scene; ROUND] = [
    &[prop(Star, 13, 21, Still), prop(Sock(Left), 0, 7, Falls)],
    &[
        prop(Kitten(1), 2, 13, Breathes),
        prop(Sock(Left), 0, 6, Still),
        prop(Snore, 12, 18, Rises),
    ],
    &[
        prop(Hill, 0, 0, Still),
        prop(Kitten(2), -11, 23, Slides),
        prop(Sock(Left), -13, 17, Slides),
    ],
    &[
        prop(Sock(Left), -13, 17, Sways),
        prop(Sock(Left), -4, 17, Sways),
        prop(Sock(Left), 5, 17, Sways),
        prop(Sock(Left), 14, 17, Sways),
        prop(Sock(Left), -9, 6, Sways),
        prop(Sock(Left), 0, 6, Sways),
        prop(Sock(Left), 9, 6, Sways),
    ],
    &[
        prop(Star, -12, 22, Still),
        prop(Star, 10, 19, Still),
        prop(Sock(Left), 0, 6, Flies(0.0)),
        prop(Sock(Right), 0, 6, Flies(0.36)),
        prop(Sock(Left), 0, 6, Flies(0.7)),
    ],
    &[prop(Sock(Right), 0, 9, Tossed), prop(Paw, 9, 2, Tosses)],
    &[
        prop(Murra, 1, 0, Breathes),
        prop(Snore, 12, 19, Rises),
        prop(Sock(Right), 2, 3, Still),
        prop(Sock(Right), 12, 3, Still),
    ],
];

/// «Чей это большой глаз?»
const EYE: [Scene; ROUND] = [
    &[
        prop(Star, -14, 21, Still),
        prop(Star, 15, 20, Still),
        prop(Eye(Glance::Ahead), 0, 13, Still),
    ],
    &[
        prop(Star, -13, 21, Still),
        prop(Star, 14, 19, Still),
        prop(Tower, 0, 0, Still),
    ],
    &[
        prop(Eye(Glance::Winks), -8, 13, Still),
        prop(Kitten(2), 13, 18, Sways),
        prop(Moon, 10, 10, Still),
    ],
    &[prop(Eye(Glance::Around), 0, 13, Still)],
    &[
        prop(Eye(Glance::Right), -8, 13, Still),
        prop(Kitten(4), 11, 6, Hops),
        prop(Tag(4), 10, 18, Still),
    ],
    &[
        prop(Eye(Glance::Left), 8, 13, Still),
        prop(Kitten(5), -10, 6, Hops),
        prop(Tag(5), -11, 18, Still),
    ],
    &[
        prop(Kitten(6), -12, 5, Hops),
        prop(Telescope, 1, 0, Still),
        prop(You, 12, 7, Sways),
    ],
];

/// «Кто поёт на семь голосов?»
const CHOIR: [Scene; ROUND] = [
    &[
        prop(Note(0), -15, 11, Still),
        prop(Note(1), -10, 11, Still),
        prop(Note(2), -5, 11, Still),
        prop(Note(3), 0, 11, Still),
        prop(Note(4), 5, 11, Still),
        prop(Note(5), 10, 11, Still),
        prop(Note(6), 15, 11, Still),
    ],
    &[prop(Choir(Voices::Nobody), 0, 13, Still)],
    &[prop(Choir(Voices::Everybody), 0, 13, Still)],
    &[
        prop(Kitten(3), -12, 6, Hops),
        prop(Note(3), -11, 17, Still),
        prop(Choir(Voices::Everybody), 6, 13, Still),
    ],
    &[
        prop(Kitten(4), -12, 6, Hops),
        prop(Note(1), -11, 17, Still),
        prop(Choir(Voices::One(1)), 6, 13, Still),
    ],
    &[
        prop(Kitten(5), -12, 6, Hops),
        prop(Kitten(1), 13, 6, Hops),
        prop(Note(5), -6, 13, Still),
        prop(Note(0), 1, 15, Still),
        prop(Note(1), 7, 13, Still),
    ],
    &[prop(Tree, 0, 0, Still)],
];

/// «Кто пролил молоко?»
const MILK: [Scene; ROUND] = [
    &[
        prop(Trail(Look::Milk), 0, 9, Still),
        prop(Jug, -13, 14, Sways),
    ],
    &[
        prop(Trail(Look::Milk), 0, 17, Still),
        prop(Kitten(1), 6, 4, Hops),
    ],
    &[
        prop(Trail(Look::Near), 0, 13, Still),
        prop(Prints, 0, 13, Still),
    ],
    &[
        prop(Trail(Look::Milk), 0, 16, Still),
        prop(Kitten(3), -13, 5, Still),
        prop(Pebble, 5, 3, Tossed),
        prop(Note(3), 13, 5, Still),
    ],
    &[
        prop(Trail(Look::Glows), 0, 16, Still),
        prop(Mug, -14, 5, Still),
        prop(Kitten(4), -2, 5, Sways),
    ],
    &[prop(Drops, 0, 13, Still)],
    &[
        prop(Trail(Look::Stars), 0, 13, Still),
        prop(Kitten(6), -15, 7, Sways),
        prop(Kitten(1), 15, 17, Hops),
    ],
];

/// «Кто откусил луну?»
const BITE: [Scene; ROUND] = [
    &[
        prop(Star, -15, 20, Still),
        prop(Star, 15, 8, Still),
        prop(Slice(Rest::Bitten), 0, 13, Still),
    ],
    &[prop(Cheese, 8, 14, Still), prop(Mouse, -11, 4, Hops)],
    &[
        prop(Star, 14, 20, Still),
        prop(Slice(Rest::Horn), 0, 13, Sways),
    ],
    &[prop(Kitten(3), -15, 5, Sways), prop(Torch, -5, 7, Sways)],
    &[
        prop(Slice(Rest::Nail), 4, 14, Still),
        prop(Kitten(4), -11, 5, Hops),
        prop(Star, 18, 21, Still),
    ],
    &[prop(Sunny, 0, 13, Still)],
    &[prop(Phases, 0, 14, Still)],
];

pub(super) static PLAYS: [Play; 7] = [
    Play {
        lines: BALL,
        picture: MURRA,
    },
    Play {
        lines: FISH,
        picture: PICTURE,
    },
    Play {
        lines: SOCK,
        picture: PICTURE,
    },
    Play {
        lines: EYE,
        picture: &[prop(Thread(ROUND), 0, 13, Still), prop(Pupil, 0, 13, Still)],
    },
    Play {
        lines: CHOIR,
        picture: PICTURE,
    },
    Play {
        lines: MILK,
        picture: PICTURE,
    },
    Play {
        lines: BITE,
        picture: PICTURE,
    },
];

#[cfg(test)]
mod tests {
    use super::*;
    use crate::afar::tales::TALES;

    /// У каждой сказки есть свои сцены, и в каждой строчке на сцене кто-то есть.
    #[test]
    fn every_line_of_every_tale_is_played() {
        assert_eq!(PLAYS.len(), TALES.len());
        for play in &PLAYS {
            let mut scenes = play.lines.iter().chain([&play.picture]);
            assert!(scenes.all(|scene| (1..=7).contains(&scene.len())));
        }
    }
}
