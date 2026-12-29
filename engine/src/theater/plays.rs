//! Что куклы показывают в каждой строчке. Порядок сказок и строчек — как в [`crate::afar::tales::TALES`].

use super::{
    prop,
    Moves::{
        Breathes, Falls, Flies, Hops, Pushed, Pushes, Rises, Rolls, Slides, Still, Sways, Tossed,
        Tosses,
    },
    Puppet::{
        Antenna, Asleep, Ball, Fish, Glint, Hill, Kir, Kitten, Murra, Paw, Purr, Radio, Snore,
        Sock, Star, Thread, Tim, Waves,
    },
    Scene,
    Side::{Left, Right},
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
        prop(Tim, -15, 5, Hops),
        prop(Kir, 15, 5, Hops),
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
        prop(Sock(Left), -16, 17, Sways),
        prop(Sock(Left), -5, 17, Sways),
        prop(Sock(Left), 6, 17, Sways),
        prop(Sock(Left), 17, 17, Sways),
        prop(Sock(Left), -11, 6, Sways),
        prop(Sock(Left), 0, 6, Sways),
        prop(Sock(Left), 11, 6, Sways),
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

pub(super) static PLAYS: [Play; 3] = [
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
