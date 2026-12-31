//! Звёзды, которые стучат: шестая глава сквозной истории (docs/adr/0039-answer-me.md). Каждая звезда — спящая
//! кошка, только далеко, а в серединке у неё свой котёнок. Он стучит, и три удара ждут трёх слогов.
//!
//! Здесь имя, его мир и нрав котёнка. Когда звезда стучит и что с ней делают дома — в [`crate::world`]. На
//! Godot этой главы нет.

pub mod art;
pub mod guest;
pub mod pal;
pub mod tales;

use crate::{
    echo::song::{self, SCALE},
    hash,
    knock::Hit,
    rng::Rng,
    seven::LANDS,
    state::State,
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};

/// Слогов в имени.
pub const SYLLABLES: usize = 3;
/// Звёзд в хороводе: у каждого нрава по одной.
pub const ROUND: usize = 7;
/// Через сколько секунд после короткого удара и после длинного звучит следующий.
const GAPS: (f64, f64) = (0.46, 0.82);

/// Имя звезды — три ступени гаммы, от «до» до «си». Из него и получается её мир: у тёзки он такой же.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct Name([u8; SYLLABLES]);

impl State for Name {
    fn write(&self, out: &mut Vec<u8>) {
        self.0.write(out);
    }

    /// По сети может прийти и ступень, которой в гамме нет: такое имя не читается, и игра на нём не споткнётся.
    fn read(input: &mut &[u8]) -> Option<Self> {
        Self::new(State::read(input)?)
    }
}

impl Name {
    /// Столько разных имён можно составить.
    pub const COUNT: i64 = 343;

    /// `None` — таких ступеней в гамме нет.
    pub fn new(steps: [u8; SYLLABLES]) -> Option<Self> {
        let is_sung = steps.iter().all(|&step| usize::from(step) < SCALE.len());
        is_sung.then_some(Self(steps))
    }

    /// Имя по его номеру, от нуля до [`Name::COUNT`].
    pub fn numbered(number: i64) -> Option<Self> {
        let is_known = (0..Self::COUNT).contains(&number);
        is_known.then(|| Self([49, 7, 1].map(|share| (number / share % 7) as u8)))
    }

    pub fn number(self) -> i64 {
        self.0
            .iter()
            .fold(0, |number, &step| number * 7 + i64::from(step))
    }

    /// Ступени его слогов.
    pub fn steps(self) -> [usize; SYLLABLES] {
        self.0.map(usize::from)
    }

    /// Песенка имени — цвета его слогов.
    pub fn notes(self) -> [u8; SYLLABLES] {
        self.steps().map(|step| SCALE[step])
    }

    /// «Мур-ви-лу».
    pub fn title(self) -> String {
        song::title(&self.notes())
    }

    /// Первый слог — край: им поёт тот из семёрки, кто там побывал.
    pub fn land(self) -> Biome {
        LANDS[self.steps()[0]]
    }

    /// Второй слог — причуда.
    pub fn quirk(self) -> Quirk {
        Quirk::ALL[self.steps()[1]]
    }

    /// Третий слог — что котёнок бережёт.
    pub fn keepsake(self) -> Keepsake {
        Keepsake::ALL[self.steps()[2]]
    }

    /// Сид мира. От дома он не зависит: друг набрал то же имя и прилетел туда же.
    pub fn seed(self) -> i64 {
        i64::from(hash::text(&format!("star/{}", self.number()))) % 2_000_000_000
    }
}

/// Что на звезде не так, как на Мурре. Что это значит в имени, игра не объясняет: облетел пару миров — понял.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Quirk {
    /// Всё лёгкое: прыгаешь долго, а падаешь, как пёрышко.
    Light,
    /// Лапки сами бегут.
    Swift,
    /// В земле полно кристаллов.
    Rich,
    /// Солнце не садится.
    Sunny,
    /// Земля мягкая: с любой высоты не больно.
    Soft,
    /// Всегда ночь, и небо в звёздах.
    Starry,
    /// Прыгаешь выше.
    Springy,
}

impl Quirk {
    /// По ступеням гаммы.
    pub const ALL: [Self; 7] = [
        Self::Light,
        Self::Swift,
        Self::Rich,
        Self::Sunny,
        Self::Soft,
        Self::Starry,
        Self::Springy,
    ];

    /// Что замечают после посадки.
    pub fn words(self) -> &'static str {
        match self {
            Self::Light => "Всё здесь лёгкое, как пёрышко!",
            Self::Swift => "Лапки здесь сами бегут!",
            Self::Rich => "Под лапами что-то сверкает: сколько кристаллов!",
            Self::Sunny => "Солнце здесь не садится!",
            Self::Soft => "Земля здесь мягкая: падать не больно!",
            Self::Starry => "Здесь всегда ночь, и всё небо в звёздах!",
            Self::Springy => "Ух, как высоко здесь прыгается!",
        }
    }
}

/// Что котёнок бережёт. Подружились — он вешает это на свой колокольчик.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Keepsake {
    Ember,
    Leaf,
    Crystal,
    Lantern,
    Feather,
    Berry,
    Snowflake,
}

impl Keepsake {
    /// По ступеням гаммы: к голосам семёрки они подходят и цветом.
    pub const ALL: [Self; 7] = [
        Self::Ember,
        Self::Leaf,
        Self::Crystal,
        Self::Lantern,
        Self::Feather,
        Self::Berry,
        Self::Snowflake,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Ember => "уголёк",
            Self::Leaf => "листик",
            Self::Crystal => "кристаллик",
            Self::Lantern => "фонарик",
            Self::Feather => "пёрышко",
            Self::Berry => "ягодка",
            Self::Snowflake => "снежинка",
        }
    }
}

/// Какой у котёнка нрав. Семёрка искала своего семью способами, и с каждым из этих дружат одним из них.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Temper {
    /// Прячется под землёй: до него докапываются, как рудокоп.
    Digger,
    /// Забирается повыше: к нему лезут, как летун.
    Climber,
    /// Убегает и хихикает: его догоняют.
    Rascal,
    /// Хрустит: его угощают, как лекарь угостил тень.
    Sweet,
    /// Ему нужна крыша над головой, как у мастера.
    Homebody,
    /// Мурлычет: ему поют его имя, как звонарь.
    Singer,
    /// Молчит и мигает: ему светят, как фонарщик.
    Silent,
}

impl Temper {
    pub const ALL: [Self; ROUND] = [
        Self::Digger,
        Self::Climber,
        Self::Rascal,
        Self::Sweet,
        Self::Homebody,
        Self::Singer,
        Self::Silent,
    ];
    /// С этими подружиться проще всего: с одного из них начинается первый хоровод.
    const EASY: [Self; 3] = [Self::Rascal, Self::Digger, Self::Sweet];

    /// Каким стуком он зовёт: `true` — длинный удар. «Коротко, коротко, длинно» — это котёнок Мурры, и такого
    /// у звёзд нет.
    pub fn rhythm(self) -> [bool; SYLLABLES] {
        match self {
            Self::Digger => [true, true, true],
            Self::Climber => [true, false, false],
            Self::Rascal => [false, false, false],
            Self::Sweet => [false, true, false],
            Self::Homebody => [false, true, true],
            Self::Singer => [true, false, true],
            Self::Silent => [true, true, false],
        }
    }

    /// «Ту-у-ук, тук, тук».
    pub fn sound(self) -> String {
        let hits = self
            .rhythm()
            .map(|is_long| if is_long { "ту-у-ук" } else { "тук" });
        crate::words::capital(&hits.join(", "))
    }

    /// Его стук по нотам `notes`: пока имени нет, нот тоже нет. Первый удар — через `from` секунд.
    pub fn score(self, notes: Option<[u8; SYLLABLES]>, from: f64) -> [Hit; SYLLABLES] {
        let rhythm = self.rhythm();
        let notes = notes.unwrap_or_default();
        let gap = |is_long| if is_long { GAPS.1 } else { GAPS.0 };
        core::array::from_fn(|i| Hit {
            at: from + rhythm[..i].iter().map(|&is_long| gap(is_long)).sum::<f64>(),
            is_long: rhythm[i],
            note: notes[i],
            ..Hit::default()
        })
    }

    /// Что о соседе расскажет котёнок со звезды рядом.
    pub fn rumour(self) -> &'static str {
        match self {
            Self::Digger => "А рядом со мной кто-то всё копает и копает!",
            Self::Climber => "А рядом со мной кто-то живёт высоко-высоко!",
            Self::Rascal => "А рядом со мной кто-то всё время хихикает!",
            Self::Sweet => "А рядом со мной кто-то всё время хрустит!",
            Self::Homebody => "А рядом со мной кто-то скребётся, как в дверь!",
            Self::Singer => "А рядом со мной кто-то мурлычет песенку!",
            Self::Silent => "А рядом со мной кто-то мигает и молчит…",
        }
    }
}

/// Нрав звезды с этим номером, считая от нуля. В хороводе из семи каждый встречается один раз, а порядок у
/// каждого дома свой.
pub fn temper(home: i64, number: usize) -> Temper {
    let round = number / ROUND;
    let mut order = Temper::ALL;
    let salt = hash::text(&format!("{home}/stars/{round}"));
    Rng::new(salt.into()).shuffle(&mut order);
    if round == 0 {
        // Первая звезда учит, как со всеми остальными дружить.
        let easy = order
            .iter()
            .position(|temper| Temper::EASY.contains(temper));
        order.swap(0, easy.unwrap_or(0));
    }
    order[number % ROUND]
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::knock::CALL;
    use alloc::{collections::BTreeSet, vec::Vec};

    fn name(steps: [u8; 3]) -> Name {
        Name::new(steps).unwrap()
    }

    #[test]
    fn a_name_tells_the_land_the_quirk_and_the_keepsake() {
        let star = name([4, 6, 0]);
        assert_eq!(star.title(), "Мур-ви-лу");
        assert_eq!(star.land(), Biome::Mountains);
        assert_eq!(
            (star.quirk(), star.keepsake()),
            (Quirk::Springy, Keepsake::Ember)
        );
        assert_eq!(star.notes(), [6, 7, 1]);
        assert_eq!(Name::new([0, 7, 0]), None);
    }

    #[test]
    fn every_name_has_its_number_and_its_own_world() {
        let names: Vec<Name> = (0..Name::COUNT).filter_map(Name::numbered).collect();
        assert_eq!(names.len(), 343);
        for (number, star) in (0..).zip(&names) {
            assert_eq!(star.number(), number);
        }
        let seeds: BTreeSet<i64> = names.iter().map(|star| star.seed()).collect();
        assert_eq!(seeds.len(), names.len(), "двух одинаковых миров нет");
        assert!(seeds.iter().all(|seed| (0..2_000_000_000).contains(seed)));
        assert_eq!(
            (Name::numbered(-1), Name::numbered(Name::COUNT)),
            (None, None)
        );
    }

    #[test]
    fn every_temper_knocks_in_its_own_way() {
        let rhythms: BTreeSet<_> = Temper::ALL.iter().map(|temper| temper.rhythm()).collect();
        assert_eq!(rhythms.len(), ROUND);
        assert!(
            !rhythms.contains(&CALL.map(|hit| hit.is_long)),
            "так стучит котёнок Мурры"
        );
        let score = Temper::Climber.score(Some([6, 7, 1]), 0.5);
        let gaps = [score[1].at - score[0].at, score[2].at - score[1].at];
        assert_eq!(score[0].at, 0.5);
        assert!((gaps[0] - 0.82).abs() < 1e-9 && (gaps[1] - 0.46).abs() < 1e-9);
        assert_eq!(score.map(|hit| hit.note), [6, 7, 1]);
        assert_eq!(Temper::Climber.sound(), "Ту-у-ук, тук, тук");
    }

    #[test]
    fn a_round_has_every_temper_once() {
        let mut orders = BTreeSet::new();
        for home in 0..40 {
            for round in 0..3 {
                let round = (0..ROUND).map(|i| temper(home, round * ROUND + i));
                let round: Vec<Temper> = round.collect();
                let tempers: BTreeSet<Temper> = round.iter().copied().collect();
                assert_eq!(tempers.len(), ROUND);
                orders.insert(round);
            }
            assert!(Temper::EASY.contains(&temper(home, 0)));
        }
        assert!(orders.len() > 100, "порядок у всех разный");
    }
}
