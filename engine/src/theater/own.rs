//! Своя сказка (docs/adr/0039-answer-me.md, «Моя сказка»): каждую из семи строчек игрок выбирает картинкой, а играют их те же
//! куклы, что и сказки звёзд. Буквы он не набирает, поэтому читать такую сказку можно и на общем сервере.
//!
//! Складно выходит из любых картинок. Герой первой строчки — «наш герой» во всех остальных, встречный четвёртой идёт с ним
//! дальше, а пропажа второй находится в седьмой: как и у звёзд, сказка — это вопрос и ответ.

use super::{
    prop, Glance,
    Moves::{Breathes, Falls, Flies, Hops, Pushes, Rises, Rolls, Slides, Still, Sways},
    Puppet::{
        Ball, Choir, Drops, Eye, Glint, Hero, Hill, Kir, Kitten, Letter, Lost, Mate, Mouse, Mug,
        Murra, Note, Paw, Prints, Purr, Radio, Snore, Sock, Spark, Star, Telescope, Thought, Torch,
        Tower, Trail, Tree, Waves,
    },
    Scene,
    Side::{Left, Right},
    Trail as Look, Voices,
};
use crate::{afar::ROUND, state::State};
#[cfg(test)]
use alloc::vec::Vec;

/// Кто герой, что пропало и кого он встретил — по картинкам первой, второй и четвёртой строчки.
const HERO: usize = 0;
const QUEST: usize = 1;
const MEETS: usize = 3;
/// Столько бит занимает выбор в одной строчке.
const BITS: usize = 3;

/// Картинка на выбор: что говорит рассказчик и что показывают куклы.
struct Leaf {
    words: &'static str,
    scene: Scene,
}

const fn leaf(words: &'static str, scene: Scene) -> Leaf {
    Leaf { words, scene }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Who {
    You,
    Mouse,
    Kitten,
    Sock,
    Ball,
    Pebble,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum What {
    Moon,
    Cheese,
    Sock,
    Song,
    Milk,
    Star,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Friend {
    Paw,
    Eye,
    Kir,
    Singer,
    Sock,
}

/// Сказка, которую сложили из картинок: по три бита на строчку, первая — в младших.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct OwnTale(u32);

impl OwnTale {
    /// Сказка под этим номером. Чужих номеров не бывает: лишнее ходит по кругу.
    pub fn numbered(number: i64) -> Self {
        let bits = number.rem_euclid(1 << (BITS * ROUND)) as u32;
        let mut tale = Self::default();
        for step in 0..ROUND {
            tale = tale.with(step, Self(bits).pick(step));
        }
        tale
    }

    pub fn number(self) -> i64 {
        self.0.into()
    }

    /// Сколько картинок на выбор у этой строчки.
    pub fn choices(step: usize) -> usize {
        LEAVES[step % ROUND].len()
    }

    /// Какая картинка выбрана.
    pub fn pick(self, step: usize) -> usize {
        let bits = self.0 >> (BITS * (step % ROUND)) & ((1 << BITS) - 1);
        bits as usize % Self::choices(step)
    }

    fn with(self, step: usize, pick: usize) -> Self {
        let place = BITS * (step % ROUND);
        let mask = ((1 << BITS) - 1) << place;
        Self(self.0 & !mask | (pick as u32) << place)
    }

    /// Та же сказка, где у этой строчки другая картинка: следующая или прежняя.
    pub fn turned(self, step: usize, by: i32) -> Self {
        let count = Self::choices(step) as i32;
        let pick = (self.pick(step) as i32 + by).rem_euclid(count);
        self.with(step, pick as usize)
    }

    /// Сказка наугад: каждое число — своя.
    pub fn shuffled(mut salt: u64) -> Self {
        let mut tale = Self::default();
        for step in 0..ROUND {
            salt = salt.wrapping_mul(6_364_136_223_846_793_005);
            salt = salt.wrapping_add(1_442_695_040_888_963_407);
            tale = tale.with(step, (salt >> 33) as usize % Self::choices(step));
        }
        tale
    }

    /// Вопрос, которым сказка называется: что пропало.
    pub fn title(self) -> &'static str {
        TITLES[self.pick(QUEST)]
    }

    pub fn line(self, step: usize) -> &'static str {
        self.leaf(step).words
    }

    pub(super) fn scene(self, step: usize) -> Scene {
        self.leaf(step).scene
    }

    fn leaf(self, step: usize) -> &'static Leaf {
        &LEAVES[step % ROUND][self.pick(step)]
    }

    pub(super) fn hero(self) -> Who {
        use Who::{Ball, Kitten, Mouse, Pebble, Sock, You};
        [You, Mouse, Kitten, Sock, Ball, Pebble][self.pick(HERO)]
    }

    pub(super) fn quest(self) -> What {
        use What::{Cheese, Milk, Moon, Sock, Song, Star};
        [Moon, Cheese, Sock, Song, Milk, Star][self.pick(QUEST)]
    }

    pub(super) fn friend(self) -> Friend {
        use Friend::{Eye, Kir, Paw, Singer, Sock};
        [Paw, Eye, Kir, Singer, Sock][self.pick(MEETS)]
    }
}

/// Сказка кончилась: герой и тот, кого он встретил, кланяются.
pub(super) const BOW: Scene = &[
    prop(Star, -15, 20, Still),
    prop(Star, 16, 19, Still),
    prop(Hero, -9, 0, Hops),
    prop(Mate, 9, 0, Hops),
];

/// Названия — по тому, что пропало.
const TITLES: [&str; 6] = [
    "Куда пропала луна?",
    "Куда пропал сыр?",
    "Куда пропал второй носок?",
    "Куда пропала песенка?",
    "Куда пропало молоко?",
    "Куда пропала звёздочка?",
];

/// Жил-был герой.
const HEROES: [Leaf; 6] = [
    leaf(
        "Жил-был котик. Угадай, кто? Это же я!",
        &[
            prop(Star, -14, 21, Still),
            prop(Star, 14, 18, Still),
            prop(Hero, 0, 0, Hops),
        ],
    ),
    leaf(
        "Жила-была мышка. Маленькая, зато никого не боялась!",
        &[
            prop(Star, -15, 18, Still),
            prop(Star, 12, 21, Still),
            prop(Hero, 0, 0, Hops),
        ],
    ),
    leaf(
        "Жил-был котёнок на далёкой звезде. Он любил стучать.",
        &[
            prop(Star, -14, 20, Still),
            prop(Waves, 13, 6, Still),
            prop(Hero, 0, 0, Hops),
        ],
    ),
    leaf(
        "Жил-был полосатый носок. Он мечтал увидеть мир.",
        &[
            prop(Star, -14, 19, Still),
            prop(Star, 15, 21, Still),
            prop(Hero, 0, 0, Hops),
        ],
    ),
    leaf(
        "Жил-был красный клубок. Погладишь — замурлычет!",
        &[
            prop(Star, -15, 21, Still),
            prop(Purr, 12, 16, Rises),
            prop(Hero, 0, 0, Sways),
        ],
    ),
    leaf(
        "Жил-был камешек. Он ещё ни разу нигде не был.",
        &[
            prop(Star, -12, 21, Still),
            prop(Star, 15, 17, Still),
            prop(Hero, 0, 0, Sways),
        ],
    ),
];

/// Глядь — а чего-то нет. Герой о нём думает.
const QUESTS: [Leaf; 6] = [
    leaf("Глянул наш герой на небо, а луны нет! Кто её взял?", MISSES),
    leaf("Открыл наш герой буфет, а сыра нет! Кто его взял?", MISSES),
    leaf(
        "Стал наш герой обуваться, а второго носка нет! Где же он?",
        MISSES,
    ),
    leaf(
        "Хотел наш герой спеть, а песенки нет! Куда она убежала?",
        MISSES,
    ),
    leaf("Взял наш герой кружку, а молока нет! Ни капельки.", MISSES),
    leaf(
        "Стал наш герой считать звёзды, а одной нет! Самой маленькой.",
        MISSES,
    ),
];
const MISSES: Scene = &[prop(Hero, -14, 0, Sways), prop(Thought, 6, 15, Breathes)];

/// Какой дорогой пошли искать.
const ROADS: [Leaf; 5] = [
    leaf(
        "Пошёл наш герой искать. Прямо по Млечному Пути!",
        &[
            prop(Trail(Look::Stars), 0, 9, Still),
            prop(Hero, 0, 10, Hops),
        ],
    ),
    leaf(
        "Пошёл наш герой искать. Вверх на горку, а вниз — вжух!",
        &[prop(Hill, 0, 0, Still), prop(Hero, -12, 11, Slides)],
    ),
    leaf(
        "Пошёл наш герой искать. Темно! Хорошо, что есть фонарик.",
        &[prop(Torch, -4, 7, Sways), prop(Hero, -14, 0, Hops)],
    ),
    leaf(
        "Пошёл наш герой искать. По следам маленьких лапок.",
        &[
            prop(Trail(Look::Near), 0, 9, Still),
            prop(Prints, 0, 9, Still),
            prop(Hero, 13, 8, Hops),
        ],
    ),
    leaf(
        "Поглядел наш герой в телескоп: не там… И не там… Вон там!",
        &[prop(Telescope, 1, 0, Still), prop(Hero, 13, 0, Sways)],
    ),
];

/// Кто попался навстречу. Дальше он идёт вместе с героем.
const MEETINGS: [Leaf; 5] = [
    leaf(
        "А навстречу — лапа! Огромная, и хочет играть.",
        &[prop(Hero, -12, 0, Hops), prop(Paw, 15, 8, Pushes)],
    ),
    leaf(
        "А навстречу — синий глаз. Поглядел — и подмигнул!",
        &[
            prop(Eye(Glance::Winks), 7, 13, Still),
            prop(Hero, -14, 0, Hops),
        ],
    ),
    leaf(
        "А навстречу — Кир с антенной. Она пищит: пи-пи-пи!",
        &[
            prop(Radio, 4, 4, Still),
            prop(Waves, 11, 15, Still),
            prop(Kir, 15, 5, Hops),
            prop(Hero, -13, 0, Sways),
        ],
    ),
    leaf(
        "А навстречу — хор. Поёт сразу на семь голосов!",
        &[
            prop(Choir(Voices::Everybody), 7, 13, Still),
            prop(Hero, -15, 0, Hops),
        ],
    ),
    leaf(
        "А навстречу летят носки. Целая стая!",
        &[
            prop(Sock(Left), 0, 8, Flies(0.0)),
            prop(Sock(Right), 0, 8, Flies(0.36)),
            prop(Sock(Left), 0, 8, Flies(0.7)),
            prop(Hero, 0, 0, Hops),
        ],
    ),
];

/// Чем они занялись вместе.
const DEEDS: [Leaf; 5] = [
    leaf(
        "Стали они играть в мячик. Мячик убегал и хихикал.",
        &[
            prop(Ball, 0, 8, Rolls(24.0)),
            prop(Hero, -15, 0, Hops),
            prop(Mate, 15, 0, Hops),
        ],
    ),
    leaf(
        "Стали они петь. Так громко, что звёзды захлопали!",
        &[
            prop(Note(0), -5, 12, Still),
            prop(Note(2), 1, 14, Still),
            prop(Note(4), 7, 12, Still),
            prop(Hero, -14, 0, Hops),
            prop(Mate, 14, 0, Hops),
        ],
    ),
    leaf(
        "Сели они пить чай. С облаками вприкуску!",
        &[
            prop(Mug, 0, 5, Still),
            prop(Purr, 1, 15, Rises),
            prop(Hero, -14, 0, Sways),
            prop(Mate, 14, 0, Sways),
        ],
    ),
    leaf(
        "Построили они башню до самого неба. А она возьми и моргни!",
        &[
            prop(Tower, 0, 0, Still),
            prop(Hero, -14, 0, Hops),
            prop(Mate, 14, 0, Hops),
        ],
    ),
    leaf(
        "Легли они поспать: утром искать веселее.",
        &[
            prop(Hero, -9, 0, Breathes),
            prop(Mate, 9, 0, Breathes),
            prop(Snore, -2, 16, Rises),
            prop(Snore, 16, 17, Rises),
        ],
    ),
];

/// И вдруг…
const TWISTS: [Leaf; 5] = [
    leaf(
        "И вдруг земля тихонько замурлыкала!",
        &[
            prop(Purr, -2, 12, Rises),
            prop(Purr, 4, 17, Rises),
            prop(Hero, -13, 0, Hops),
            prop(Mate, 13, 0, Hops),
        ],
    ),
    leaf(
        "И вдруг пошёл дождь из молока! Все открыли рты.",
        &[
            prop(Drops, 0, 17, Still),
            prop(Hero, -12, 0, Hops),
            prop(Mate, 12, 0, Hops),
        ],
    ),
    leaf(
        "И вдруг звезда как чихнёт! Так искры и посыпались.",
        &[
            prop(Spark, 0, 16, Hops),
            prop(Glint, -7, 11, Falls),
            prop(Glint, 8, 9, Falls),
            prop(Hero, -14, 0, Sways),
            prop(Mate, 14, 0, Sways),
        ],
    ),
    leaf(
        "И вдруг стало темно. А в темноте кто-то хихикнул!",
        &[
            prop(Choir(Voices::Nobody), 6, 13, Still),
            prop(Hero, -15, 0, Sways),
        ],
    ),
    leaf(
        "И вдруг прибежала мышь. В записке у неё: «Не там ищете!»",
        &[
            prop(Mouse, 3, 4, Hops),
            prop(Letter, 2, 17, Hops),
            prop(Hero, -15, 0, Sways),
            prop(Mate, 16, 0, Sways),
        ],
    ),
];

/// Где пропажа была всё это время.
const ANSWERS: [Leaf; 5] = [
    leaf(
        "Пропажа нашлась! На ней спала Мурра: так теплее.",
        &[
            prop(Murra, 1, 0, Breathes),
            prop(Snore, 13, 19, Rises),
            prop(Lost, 13, 6, Breathes),
        ],
    ),
    leaf(
        "Пропажа нашлась! Её взял поиграть котёнок со звезды. И вернул!",
        &[
            prop(Hero, -13, 0, Hops),
            prop(Lost, 2, 8, Sways),
            prop(Kitten(6), 14, 5, Hops),
        ],
    ),
    leaf(
        "Пропажа нашлась! Она качалась на Большом дереве, среди колокольчиков.",
        &[prop(Tree, 0, 0, Still), prop(Lost, 0, 18, Sways)],
    ),
    leaf(
        "Пропажа нашлась! Она сама вернулась: соскучилась.",
        &[
            prop(Hero, -11, 0, Hops),
            prop(Purr, -1, 18, Rises),
            prop(Lost, 9, 6, Hops),
        ],
    ),
    leaf(
        "Пропажа нашлась! Наш герой всё это время на ней сидел.",
        &[
            prop(Star, -14, 20, Still),
            prop(Star, 15, 18, Still),
            prop(Lost, 0, 6, Still),
            prop(Hero, 0, 11, Hops),
        ],
    ),
];

static LEAVES: [&[Leaf]; ROUND] = [
    &HEROES, &QUESTS, &ROADS, &MEETINGS, &DEEDS, &TWISTS, &ANSWERS,
];

#[cfg(test)]
mod tests {
    use super::*;
    use crate::theater::Act;

    /// Строчку читают с облачка на телефоне, а с такого места на сцене кто-то есть всегда.
    #[test]
    fn every_line_is_short_and_played() {
        for leaves in LEAVES {
            assert!((2..=1 << BITS).contains(&leaves.len()));
            for Leaf { words, scene } in leaves {
                let long = words.chars().count();
                assert!((20..=100).contains(&long), "{long}: {words}");
                assert!((1..=7).contains(&scene.len()), "{words}");
            }
        }
        assert_eq!(TITLES.len(), QUESTS.len());
        assert!(TITLES.iter().all(|title| title.ends_with('?')));
    }

    /// Картинку меняют по кругу, и остальных это не касается.
    #[test]
    fn a_picture_turns_around_and_leaves_the_others() {
        for step in 0..ROUND {
            let start = OwnTale::shuffled(step as u64);
            let mut tale = start;
            let mut seen = Vec::new();
            for _ in 0..OwnTale::choices(step) {
                assert!(!seen.contains(&tale.line(step)), "картинки разные");
                seen.push(tale.line(step));
                let others = (0..ROUND).filter(|&other| other != step);
                assert!(others.clone().all(|i| tale.line(i) == start.line(i)));
                tale = tale.turned(step, 1);
            }
            assert_eq!(tale, start);
            assert_eq!(tale.turned(step, -1).turned(step, 1), tale);
        }
    }

    /// Сказка — это число: из профиля или по сети она приходит той же, а чужое число не уронит игру.
    #[test]
    fn a_tale_is_a_number() {
        for salt in 0..300 {
            let tale = OwnTale::shuffled(salt);
            assert_eq!(OwnTale::numbered(tale.number()), tale);
        }
        for number in [-1, i64::MIN, i64::MAX, 0o7_777_777, 0o1_234_567] {
            let tale = OwnTale::numbered(number);
            assert_eq!(OwnTale::numbered(tale.number()), tale);
            let raw = OwnTale(number as u32);
            for tale in [tale, raw] {
                let _ = (tale.title(), tale.hero(), tale.quest(), tale.friend());
                for act in (0..=ROUND).map(Act::Line).chain([Act::Picture]) {
                    assert!(!super::super::scene(super::super::Show::Own(tale), act).is_empty());
                }
            }
        }
        let tales: Vec<_> = (0..300)
            .map(|salt| OwnTale::shuffled(salt).number())
            .collect();
        let fresh = tales
            .iter()
            .enumerate()
            .filter(|(i, tale)| !tales[..*i].contains(tale));
        assert!(fresh.count() > 290, "наугад — каждый раз новая");
    }
}
