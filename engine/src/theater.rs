//! Кукольный театр: чем кончается каждая сказка о звёздах (docs/adr/0039-answer-me.md, глава 6). На Большом дереве
//! висят все семь колокольчиков — и Тим с Киром накрывают антенну балаганчиком, а на траву садятся семеро котят.
//! Каждый говорит свою строчку, а куклы её показывают.
//!
//! Здесь балаганчик, куклы и сцены. Когда театр приходит и кто в зале — в [`crate::world::Theater`]. Новая сказка — это
//! ещё семь сцен, чаще всего из тех же кукол. Зрители-котята и сама затея — из шортсов студии
//! (docs/video_lenin_shorts.md, «Жил-был кот!»).

mod art;
mod own;
mod plays;
mod puppets;

pub use art::{snapshot, Booth, SNAPSHOT};
pub use own::OwnTale;

use crate::{afar::ROUND, math::Vec2};

/// Где под балаганчиком середина и на сколько он в обе стороны, пиксели от мачты. По бокам стоят Тим и Кир.
pub const MIDDLE: f64 = -10.0;
pub const HALF: f64 = 28.0;
/// Где на траве сидят гости, вправо от мачты.
pub const SEATS: [f64; ROUND] = [-55.0, -43.0, -31.0, -19.0, -6.0, 8.0, 22.0];
/// Место самого котика — с краю: посередине он заслонил бы сцену. А начинается там склон или обрыв — среди гостей, у
/// самого края сцены.
pub const SEAT: f64 = -72.0;
pub const INNER: f64 = -50.0;

/// Чью сказку показывают.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Show {
    /// Сказку звёзд этого хоровода.
    Stars(usize),
    /// Ту, что сочинил игрок.
    Own(OwnTale),
}

/// Что сейчас на сцене.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Act {
    /// Занавес закрыт.
    Closed,
    /// Объявили сказку, и он открывается.
    Opens,
    /// Строчка с этим номером.
    Line(usize),
    /// Сказка кончилась: на сцене картинка, которую нарисовала нитка.
    Picture,
}

/// Кукла на палочке или вещь из сказки. Начало координат у каждой — её середина.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Puppet {
    /// Красный клубок.
    Ball,
    /// Огромная лапа из-за кулисы.
    Paw,
    /// Закрытые глаза того, кто играет во сне.
    Asleep,
    /// Звёздочка с узелком нитки.
    Star,
    /// Картинка сказки, по которой прошло столько точек нитки.
    Thread(usize),
    /// Рыбий скелет.
    Fish,
    /// Он же на мачте: это антенна.
    Antenna,
    /// Искорка на железе.
    Glint,
    Tim,
    Kir,
    /// Ящик с ручкой настройки.
    Radio,
    /// Волны: слышно, как рыба пищит.
    Waves,
    /// Котёнок с этой звезды.
    Kitten(usize),
    /// Полосатый носок. Левый смотрит носом влево, правый — вправо.
    Sock(Side),
    /// Горка.
    Hill,
    /// Мурра спит клубком, а из-под бока торчат носки.
    Murra,
    /// «Мур» и «хр-р» — значками.
    Purr,
    Snore,
    /// Большой синий глаз. Глядит он вот так.
    Eye(Glance),
    /// Его зрачок посреди картинки.
    Pupil,
    /// Башня, а на ней тот же глаз.
    Tower,
    Moon,
    /// Имя звезды этого котёнка: табличка с тремя нотами.
    Tag(usize),
    /// Телескоп на треноге, а в нём тот же глаз.
    Telescope,
    /// Котик того, кто смотрит сказку.
    You,
    /// Кольцо из семи поющих мордочек.
    Choir(Voices),
    /// Нота этого голоса летит вверх.
    Note(usize),
    /// Большое дерево с семью колокольчиками.
    Tree,
    /// Кувшин на боку: из него льётся молоко.
    Jug,
    /// Белая дорожка через всё небо.
    Trail(Trail),
    /// Следы маленьких лапок на ней.
    Prints,
    Pebble,
    /// Кружка молока, которое не светится.
    Mug,
    /// Капли, и каждая мигает по-своему.
    Drops,
    /// Луна без одного бочка.
    Slice(Slice),
    /// Луна целая, а солнце стоит то слева, то справа от неё.
    Sunny,
    /// Солнце обходит луну кругом.
    Phases,
    Cheese,
    Mouse,
    /// Фонарик с лучом.
    Torch,
    /// Герой своей сказки и тот, кого он встретил. Начало координат — у них под лапками.
    Hero,
    Mate,
    /// Пропажа, а в облачке мыслей — она же: о ней думают.
    Lost,
    Thought,
    /// Записка с печатью.
    Letter,
    /// Большая звезда, которая чихает.
    Spark,
}

/// Из чего дорожка.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Trail {
    Milk,
    /// Оно же вблизи: видно, что на нём.
    Near,
    /// Ночью она светится.
    Glows,
    Stars,
}

/// Сколько осталось от луны.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Slice {
    /// Откусили бочок.
    Bitten,
    /// Рожок.
    Horn,
    /// Тоненькая, как коготок.
    Nail,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Glance {
    Ahead,
    Left,
    Right,
    /// Ищет: туда-сюда.
    Around,
    Winks,
}

/// Кого в кольце видно. В темноте белеют одни рты.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Voices {
    Nobody,
    Everybody,
    /// Только мордочку с этим голосом.
    One(usize),
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Side {
    Left,
    Right,
}

/// Как кукла движется.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Moves {
    Still,
    /// Качается на палочке.
    Sways,
    /// Подпрыгивает.
    Hops,
    /// Катится туда и обратно, столько точек в секунду.
    Rolls(f64),
    /// Лапа толкает и ждёт, а клубок откатывается и возвращается.
    Pushes,
    Pushed,
    /// Опускается сверху.
    Falls,
    /// Лапа подбрасывает, а носок летит вверх и падает.
    Tosses,
    Tossed,
    /// Летит дугой через всю сцену. Число — на какой доле пути начинает.
    Flies(f64),
    /// Съезжает с горки.
    Slides,
    /// Поднимается и тает: значок из динамика или из сна.
    Rises,
    /// Дышит во сне.
    Breathes,
}

/// Кукла в сцене: где она держится — вправо от середины сцены и вверх от края ширмы — и что делает.
#[derive(Clone, Copy, Debug)]
struct Prop {
    what: Puppet,
    at: (i8, i8),
    moves: Moves,
}

const fn prop(what: Puppet, right: i8, up: i8, moves: Moves) -> Prop {
    Prop {
        what,
        at: (right, up),
        moves,
    }
}

/// Одна строчка сказки на сцене.
type Scene = &'static [Prop];

impl Moves {
    /// Где кукла через `t` секунд от начала строчки — от своего места — и на сколько повернулась.
    fn at(self, t: f64) -> (Vec2, f64) {
        use crate::math::{floor, sin};
        use core::f64::consts::PI;
        /// Лапа бьёт раз в столько секунд.
        const BEAT: f64 = 2.4;
        /// На столько клубок откатывается от удара и на столько взлетает носок.
        const KICK: f64 = 17.0;
        const TOSS: f64 = 13.0;
        /// Докуда катятся и летают.
        const REACH: f64 = 14.0;
        let still = Vec2::default();
        let beat = (t % BEAT) / BEAT;
        // Удар короткий, а назад — не спеша.
        let hit = (beat / 0.14).min(1.0);
        match self {
            Self::Still => (still, 0.0),
            Self::Sways => (Vec2::new(1.5 * sin(t * 2.6), 0.0), 0.0),
            Self::Hops => (Vec2::new(0.0, -3.0 * sin(t * 5.2).abs()), 0.0),
            Self::Rolls(speed) => {
                let way = t * speed % (4.0 * REACH);
                let x = if way < 2.0 * REACH {
                    way - REACH
                } else {
                    3.0 * REACH - way
                };
                (Vec2::new(x, 0.0), x / 7.0)
            }
            Self::Pushes => {
                let back = ((beat - 0.3) / 0.3).clamp(0.0, 1.0);
                (Vec2::new(-9.0 * (hit - back), 0.0), 0.0)
            }
            Self::Pushed => {
                let goes = ((beat - 0.12) / 0.35).clamp(0.0, 1.0);
                let comes = ((beat - 0.55) / 0.45).clamp(0.0, 1.0);
                let x = -KICK * (goes * (2.0 - goes) - comes);
                (Vec2::new(x, 0.0), x / 7.0)
            }
            Self::Falls => {
                let left = (1.0 - t / 1.4).clamp(0.0, 1.0);
                let sway = if left > 0.0 { 6.0 } else { 1.0 };
                // Начинает из-под крыши: над ней его было бы видно.
                (Vec2::new(sway * sin(t * 4.0), -24.0 * left * left), 0.0)
            }
            Self::Tosses => {
                let back = ((beat - 0.2) / 0.3).clamp(0.0, 1.0);
                (Vec2::new(0.0, -5.0 * (hit - back)), 0.0)
            }
            Self::Tossed => {
                let share = ((beat - 0.1) / 0.75).clamp(0.0, 1.0);
                (Vec2::new(0.0, -TOSS * sin(PI * share)), 0.0)
            }
            Self::Flies(phase) => {
                let share = t / 2.6 + phase;
                let share = share - f64::from(floor(share));
                let x = REACH * 1.2 * (2.0 * share - 1.0);
                (Vec2::new(x, 14.0 - 24.0 * sin(PI * share)), 0.0)
            }
            Self::Slides => {
                let share = (t % 2.2 / 1.5).min(1.0);
                let x = 26.0 * share;
                (Vec2::new(x, 13.0 * share), 0.0)
            }
            Self::Rises => {
                let share = t % 1.8 / 1.8;
                (Vec2::new(2.0 * sin(t * 3.0), -8.0 * share), 0.0)
            }
            Self::Breathes => (Vec2::new(0.0, -0.9 * (sin(t * 1.6) + 1.0) * 0.5), 0.0),
        }
    }
}

/// Кто сейчас на сцене. Сказки звёзд идут по кругу так же, как их строчки: [`crate::afar::tales::tale`].
fn scene(show: Show, act: Act) -> Scene {
    let play = |round: usize| &plays::PLAYS[round % plays::PLAYS.len()];
    match (show, act) {
        (_, Act::Closed | Act::Opens) => &[],
        (Show::Stars(round), Act::Line(line)) => play(round).lines[line % ROUND],
        (Show::Stars(round), Act::Picture) => play(round).picture,
        (Show::Own(tale), Act::Line(line)) => tale.scene(line),
        (Show::Own(_), Act::Picture) => own::BOW,
    }
}
