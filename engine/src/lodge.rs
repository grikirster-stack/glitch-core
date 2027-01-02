//! Друзья в каждом краю: домик у лагеря, очаг и двое, кто здесь живёт. Тут их слова и рисунок, а где домик стоит и когда они
//! говорят — в [`crate::world::Lodge`].
//!
//! В Снегу это почта из последних глав кампании, и Ива с Тишей помнят того, кто разжёг им печку (docs/adr/0039-answer-me.md). На
//! Godot домиков нет: там кампания и свободная игра — две разные планеты.

mod art;
mod bones;
mod city;
mod far;
mod forest;
mod hell;
mod mail;
mod mountains;
mod mushroom;
mod snow;

pub use art::Show;
pub use far::{FarMail, FAR};
pub(crate) use far::{GATHERS, TALES};
pub use mail::{Mail, MAIL};

use crate::{
    body::center,
    canvas::Rect,
    math::{pow, Vec2},
    state::State,
    terrain::Biome,
    worldgen::Cell,
};
use core::{iter, ops::Range};

/// Сколько клеток занимает фасад и сколько рядов над полом — стены. Сам домик клеток не занимает.
pub const WIDE: i32 = 14;
pub const WALLS: i32 = 5;
/// В каких столбцах фасада очаг и то, что у правой стены: на почте это труба.
const HEARTH: i32 = 10;
const PIPE: i32 = 13;
/// Почтовый ящик стоит между терминалом лагеря и заборчиком.
const BOX: i32 = 4;
/// Один котик между домиком и очагом, другой — между очагом и дальней стеной. В точках от середины очага.
const FIRST: f64 = -18.0;
const SECOND: f64 = 29.0;
/// Середина корпуса котика — на столько выше земли.
const BODY: f64 = 11.0;
/// Сколько дней подряд или вразбивку надо заглянуть, чтобы суп сварился, а скелет собрался.
pub const GROWS: u8 = 5;

/// Кто говорит: тот, кто между дверью и очагом, или тот, кто за очагом.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Voice {
    First,
    Second,
    /// Гость под этим номером: на вечер друзей к почте Снега прилетают по двое из каждого края ([`FAR`]).
    Guest(u8),
}

impl Voice {
    pub const BOTH: [Self; 2] = [Self::First, Self::Second];

    /// Все, кто сидит на крыше почты в вечер друзей.
    pub fn guests() -> impl Iterator<Item = Self> {
        (0..2 * FAR.len() as u8).map(Self::Guest)
    }
}

/// Что при этом видно, кроме облачка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Act {
    Talks,
    /// Обе лапки вверх.
    Cheers,
    /// Лапки у щёк, глаза круглые.
    Gasps,
    /// Занят своим делом. Тиша при этом стучит ложкой по трубе: точка, точка, тире.
    Works,
    /// Дрожит от холода.
    Shivers,
}

/// Одна реплика. Слова русские, они же ключ перевода.
#[derive(Clone, Copy, Debug)]
pub struct Line {
    pub who: Voice,
    pub words: &'static str,
    pub act: Act,
}

const fn first(words: &'static str) -> Line {
    Line {
        who: Voice::First,
        words,
        act: Act::Talks,
    }
}

const fn second(words: &'static str) -> Line {
    Line {
        who: Voice::Second,
        ..first(words)
    }
}

const fn guest(number: u8, words: &'static str) -> Line {
    Line {
        who: Voice::Guest(number),
        ..first(words)
    }
}

impl Line {
    const fn with(self, act: Act) -> Self {
        Self { act, ..self }
    }

    /// Сколько секунд она висит: успевает и тот, кто только учится читать.
    pub fn lasts(&self) -> f64 {
        crate::aerial::lasts(self.words)
    }
}

/// Что сегодня играют.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Skit {
    /// Прилетел тот, кто провёл Иву с Тишей через метель и разжёг печку.
    Reunion,
    /// Прилетел тот, кто о хозяевах ещё не слышал.
    Hello,
    /// Он спускался в шахту фонарщика.
    Shaft,
    /// Письмо этого края ещё не сложено.
    Letter,
    /// А теперь сложено.
    Whole,
    /// Снизу постучали, и он ответил. Кто там, здесь гадают — и ошибаются.
    Knock,
    /// Все письма сказали, кто это.
    Solved,
    /// Сюда заглядывали столько дней, что дело хозяев доделано.
    Ready,
    /// Новый год, и салют ещё впереди.
    NewYear,
    Night,
    /// Ива даёт письмо под этим номером.
    Errand(u8),
    /// Его ещё не отдали.
    Waits,
    /// Его отдали, и на дощечку вешают марку.
    Stamp(u8),
    /// Почтальону Снега дают сумку с дальней почтой, а в каждом краю он отдаёт своё письмо.
    FarBag,
    Far,
    /// За письмо под этим номером привезли флажок.
    Flag(u8),
    /// Все флажки на месте: зовут на вечер друзей. А это он сам.
    Invite,
    Gather(u8),
    /// Болтовня под этим номером.
    Chat(u8),
}

impl Skit {
    /// О чём рассказывают по разу. Место в списке — бит, по которому это помнит мир.
    pub(crate) const NEWS: [Self; 6] = [
        Self::Shaft,
        Self::Whole,
        Self::Letter,
        Self::Knock,
        Self::Solved,
        Self::Ready,
    ];
}

/// Сценки одного края. Пустой здесь не играют.
#[derive(Clone, Copy)]
struct Talks {
    reunion: &'static [Line],
    hello: &'static [Line],
    shaft: &'static [Line],
    letter: &'static [Line],
    whole: &'static [Line],
    knock: &'static [Line],
    solved: &'static [Line],
    ready: &'static [Line],
    new_year: &'static [Line],
    night: &'static [Line],
    errands: &'static [&'static [Line]],
    waits: &'static [Line],
    stamps: &'static [&'static [Line]],
    far_bag: &'static [Line],
    far: &'static [Line],
    flags: &'static [&'static [Line]],
    invite: &'static [Line],
    gathers: &'static [&'static [Line]],
    chats: &'static [&'static [Line]],
}

impl Talks {
    const NONE: Self = Self {
        reunion: &[],
        hello: &[],
        shaft: &[],
        letter: &[],
        whole: &[],
        knock: &[],
        solved: &[],
        ready: &[],
        new_year: &[],
        night: &[],
        errands: &[],
        waits: &[],
        stamps: &[],
        far_bag: &[],
        far: &[],
        flags: &[],
        invite: &[],
        gathers: &[],
        chats: &[],
    };
}

/// Хозяева домика: как их зовут, какие у них голоса и о чём они говорят.
pub struct Pair {
    /// Кто первый, а кто второй.
    pub names: [&'static str; 2],
    /// Оба сразу: к ним обращается клавиша E.
    pub both: &'static str,
    /// На сколько полутонов голос каждого выше обычного: и мяуканье, и чтение вслух.
    tones: [i8; 2],
    /// Что пишут в ленте тому, кто их увидел, и тому, кому дали карту.
    pub(crate) news: &'static str,
    pub(crate) gift: &'static str,
    /// И тому, кому досталось зелье края. Пусто — здесь его не дарят.
    pub(crate) treat: &'static str,
    talks: Talks,
    scene: art::Scene,
}

/// Кто живёт у лагеря в этом краю. Дома, в Мурграде, котика и так встречают.
pub fn pair(land: Biome) -> Option<&'static Pair> {
    Some(match land {
        Biome::Meadow => return None,
        Biome::Snow => &snow::PAIR,
        Biome::Mushroom => &mushroom::PAIR,
        Biome::City => &city::PAIR,
        Biome::Mountains => &mountains::PAIR,
        Biome::Hell => &hell::PAIR,
        Biome::Forest => &forest::PAIR,
        Biome::Bones => &bones::PAIR,
    })
}

impl Pair {
    /// Из какой он пары и который в ней: гость живёт в другом краю.
    fn place_of(&self, who: Voice) -> (&Self, usize) {
        match who {
            Voice::First => (self, 0),
            Voice::Second => (self, 1),
            Voice::Guest(number) => match far::guest(number) {
                Some((home, who)) => (home, usize::from(who == Voice::Second)),
                None => (self, 0),
            },
        }
    }

    pub fn name(&self, who: Voice) -> &'static str {
        let (home, number) = self.place_of(who);
        home.names[number]
    }

    pub fn tone(&self, who: Voice) -> i8 {
        let (home, number) = self.place_of(who);
        home.tones[number]
    }

    /// Во сколько раз он выше мяуканья из записи.
    pub(crate) fn pitch(&self, who: Voice) -> f64 {
        pow(2.0, f64::from(self.tone(who)) / 12.0)
    }

    /// Реплики по порядку. Пусто — такой сценки в этом краю нет.
    pub fn lines(&self, kind: Skit) -> &'static [Line] {
        let talks = &self.talks;
        let numbered = |list: &[&'static [Line]], number: u8| {
            let lines = list.get(usize::from(number));
            lines.copied().unwrap_or(&[])
        };
        match kind {
            Skit::Reunion => talks.reunion,
            Skit::Hello => talks.hello,
            Skit::Shaft => talks.shaft,
            Skit::Letter => talks.letter,
            Skit::Whole => talks.whole,
            Skit::Knock => talks.knock,
            Skit::Solved => talks.solved,
            Skit::Ready => talks.ready,
            Skit::NewYear => talks.new_year,
            Skit::Night => talks.night,
            Skit::Waits => talks.waits,
            Skit::Errand(number) => numbered(talks.errands, number),
            Skit::Stamp(number) => numbered(talks.stamps, number),
            Skit::FarBag => talks.far_bag,
            Skit::Far => talks.far,
            Skit::Flag(number) => numbered(talks.flags, number),
            Skit::Invite => talks.invite,
            Skit::Gather(number) => numbered(talks.gathers, number),
            Skit::Chat(number) => numbered(talks.chats, number),
        }
    }

    /// Болтовня по кругу: какая идёт после стольких уже сыгранных.
    pub(crate) fn chat(&self, played: i64) -> Skit {
        let count = self.talks.chats.len() as i64;
        Skit::Chat(played.rem_euclid(count) as u8)
    }

    /// Все сценки этого края.
    pub fn skits(&self) -> impl Iterator<Item = Skit> + '_ {
        let own = [
            Skit::Reunion,
            Skit::Hello,
            Skit::NewYear,
            Skit::Night,
            Skit::Waits,
            Skit::FarBag,
            Skit::Far,
            Skit::Invite,
        ];
        let many = (0..u8::MAX).flat_map(|i| {
            [
                Skit::Chat(i),
                Skit::Errand(i),
                Skit::Stamp(i),
                Skit::Flag(i),
                Skit::Gather(i),
            ]
        });
        let all = own.into_iter().chain(Skit::NEWS).chain(many);
        all.filter(|&kind| !self.lines(kind).is_empty())
    }

    /// Все слова этого края, которые переводят: имена, строчки в ленте и реплики.
    pub fn words(&self) -> impl Iterator<Item = &'static str> + '_ {
        let own = [self.both, self.news, self.gift, self.treat];
        let own = own.into_iter().filter(|words| !words.is_empty());
        let lines = self.skits().flat_map(|kind| self.lines(kind));
        iter::chain(own.chain(self.names), lines.map(|line| line.words))
    }
}

/// Где стоит домик: клетка над полом у его левой стены.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Site {
    pub corner: Cell,
    /// Дверь обычно слева, а очаг справа. А этот домик стоит по другую сторону котолёта, и у него всё наоборот.
    pub flips: bool,
}

impl Site {
    /// Столбцы фасада.
    pub fn columns(self) -> Range<i32> {
        self.corner.x..self.corner.x + WIDE
    }

    /// Столбцы, где очаг, оба котика и труба.
    pub fn porch(self) -> Range<i32> {
        let Range { start, end } = self.columns();
        let long = WIDE - HEARTH + 2;
        if self.flips {
            start..start + long
        } else {
            end - long..end
        }
    }

    /// Угол домика на земле у его двери: от него рисуют всё остальное.
    pub fn root(self) -> Vec2 {
        let Range { start, end } = self.columns();
        let x = if self.flips { end } else { start };
        center((x, self.corner.y)).offset(-8.0, 8.0)
    }

    /// Что он занимает вместе со свесом крыши, трубами и дымом.
    pub fn frame(self) -> Rect {
        let left = center((self.corner.x, self.corner.y)).offset(-8.0, 8.0);
        art::AROUND.moved(left)
    }

    /// Середина клетки над полом в этом столбце, если считать от двери.
    fn column(self, far: i32) -> Vec2 {
        let Range { start, end } = self.columns();
        let x = if self.flips {
            end - 1 - far
        } else {
            start + far
        };
        center((x, self.corner.y))
    }

    /// В какую сторону от двери очаг: 1 — вправо.
    pub fn way(self) -> i32 {
        if self.flips {
            -1
        } else {
            1
        }
    }

    /// Середина очага: печки, котелка или костра.
    pub fn hearth(self) -> Vec2 {
        self.column(HEARTH)
    }

    /// Труба, по которой стучит Тиша.
    pub fn pipe(self) -> Vec2 {
        self.column(PIPE)
    }

    /// Почтовый ящик: середина клетки, в которой он стоит.
    pub fn postbox(self) -> Vec2 {
        self.column(BOX)
    }

    /// Место на крыше для того, кто играет: середина его тела. Мест столько, сколько котиков бывает в мире у друзей.
    pub fn perch(self, number: usize) -> Option<Vec2> {
        let &(x, y) = far::FREE.get(number)?;
        Some(self.root().offset(x * f64::from(self.way()), y - BODY))
    }

    /// Середина тела котика.
    pub fn seat(self, who: Voice) -> Vec2 {
        let aside = match who {
            Voice::First => FIRST,
            Voice::Second => SECOND,
            Voice::Guest(number) => {
                let (x, y) = far::ROOF[usize::from(number) % far::ROOF.len()];
                return self.root().offset(x * f64::from(self.way()), y - BODY);
            }
        };
        let aside = aside * f64::from(self.way());
        self.hearth().offset(aside, 8.0 - BODY)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec::Vec;

    fn pairs() -> impl Iterator<Item = (Biome, &'static Pair)> {
        let lands = Biome::ALL.into_iter();
        lands.filter_map(|land| Some((land, pair(land)?)))
    }

    /// Реплику читают с облачка на телефоне: длинная закроет полэкрана. И говорят всегда оба.
    #[test]
    fn every_line_is_short_and_every_skit_is_a_talk() {
        for (land, pair) in pairs() {
            for kind in pair.skits() {
                let lines = pair.lines(kind);
                assert!((2..=5).contains(&lines.len()), "{land:?} {kind:?}");
                for line in lines {
                    let long = line.words.chars().count();
                    assert!((3..=72).contains(&long), "{long}: {}", line.words);
                }
                let speaks = |who| lines.iter().any(|line| line.who == who);
                if let Skit::Gather(_) = kind {
                    assert!(lines.len() > 2 && Voice::guests().any(speaks), "{kind:?}");
                    continue;
                }
                assert!(Voice::BOTH.into_iter().all(speaks), "{land:?} {kind:?}");
            }
        }
    }

    /// На вечере друзей слово есть у каждого, и зовут каждого так же, как дома.
    #[test]
    fn every_guest_has_a_word() {
        let post = pair(Biome::Snow).unwrap();
        let skits = post.skits().filter(|kind| matches!(kind, Skit::Gather(_)));
        let lines: Vec<&Line> = skits.flat_map(|kind| post.lines(kind)).collect();
        for who in Voice::guests() {
            assert!(lines.iter().any(|line| line.who == who), "{who:?}");
        }
        let hosts = far::FAR.iter().flat_map(|(land, _)| {
            let pair = pair(*land).unwrap();
            Voice::BOTH.map(|who| (pair.name(who), pair.tone(who)))
        });
        let guests = Voice::guests().map(|who| (post.name(who), post.tone(who)));
        assert!(guests.eq(hosts));
    }

    /// В каждом краю знакомятся, помогают с письмом, гадают о стуке, празднуют Новый год, сидят ночью у очага и болтают. И
    /// слова нигде не повторяются.
    #[test]
    fn every_land_has_its_own_talks() {
        let mut heard = Vec::new();
        for (land, pair) in pairs() {
            for kind in [
                Skit::Hello,
                Skit::Letter,
                Skit::Whole,
                Skit::Knock,
                Skit::Solved,
                Skit::NewYear,
                Skit::Night,
                Skit::Chat(4),
            ] {
                assert!(!pair.lines(kind).is_empty(), "{land:?} {kind:?}");
            }
            let is_snow = land == Biome::Snow;
            assert_eq!(pair.lines(Skit::Ready).is_empty(), is_snow, "{land:?}");
            assert_eq!(pair.treat.is_empty(), is_snow, "{land:?}");
            assert_eq!(pair.lines(Skit::Errand(0)).is_empty(), !is_snow);
            let lines = pair.skits().flat_map(|kind| pair.lines(kind));
            heard.extend(lines.map(|line| line.words));
        }
        let all = heard.len();
        heard.sort_unstable();
        heard.dedup();
        // Карту на почте Ива даёт и тому, кого узнала, и тому, с кем только что познакомилась.
        assert_eq!(heard.len() + 1, all);
    }

    /// Кто стучит снизу, не говорит никто, пока об этом не расскажут письма.
    #[test]
    fn nobody_tells_who_is_knocking() {
        for (land, pair) in pairs() {
            let before = pair.skits().filter(|&kind| kind != Skit::Solved);
            let lines = before.flat_map(|kind| pair.lines(kind));
            let words: Vec<&str> = lines.map(|line| line.words).collect();
            for word in ["котён", "Котён", "лапк", "мурлы", "Мурр"] {
                let told = words.iter().find(|line| line.contains(word));
                assert_eq!(told, None, "{land:?}: {word}");
            }
            let solved = pair.lines(Skit::Solved).iter();
            let solved: Vec<&str> = solved.map(|line| line.words).collect();
            let is_told = solved
                .iter()
                .any(|words| words.to_lowercase().contains("котён"));
            assert!(is_told, "{land:?}: {solved:?}");
        }
    }

    /// Двух котиков с одним именем нет, и голоса у друзей разные.
    #[test]
    fn everybody_has_a_name_and_a_voice() {
        let names = pairs().flat_map(|(_, pair)| pair.names);
        let mut names: Vec<&str> = names.collect();
        let all = names.len();
        names.sort_unstable();
        names.dedup();
        assert_eq!(names.len(), all);
        for (land, pair) in pairs() {
            let [low, high] = Voice::BOTH.map(|who| pair.tone(who));
            assert!(high - low >= 3, "{land:?}: {low} {high}");
            assert!((-8..=8).contains(&low) && (-8..=8).contains(&high));
        }
    }

    /// Очаг, оба котика и труба стоят у самого домика и друг друга не закрывают.
    #[test]
    fn everybody_fits_the_porch() {
        for flips in [false, true] {
            let corner = Cell { x: 100, y: 40 };
            let site = Site { corner, flips };
            let places = [
                site.seat(Voice::First).x(),
                site.hearth().x(),
                site.seat(Voice::Second).x(),
                site.pipe().x(),
            ];
            let way = f64::from(site.way());
            for pair in places.windows(2) {
                assert!((pair[1] - pair[0]) * way >= 16.0, "{places:?}");
            }
            let columns = places.map(|x| (x / 16.0) as i32);
            let porch = site.porch();
            assert!(
                columns.iter().all(|x| porch.contains(x)),
                "{columns:?} {porch:?}"
            );
            // Дверь и ящик — с другого края, до крыльца не достают.
            assert!(!porch.contains(&((site.postbox().x() / 16.0) as i32)));
            let (root, frame) = (site.root(), site.frame());
            assert!(frame.contains(root.x, root.y - 1.0));
            assert!((site.pipe().x() - root.x()) * way > 200.0);
        }
    }
}
