//! Имена за озером: слоги, песни и дела двора, за которые вырастают новые места
//! (scripts/world/star_echo_song.gd, docs/adr/0038-star-seed.md). Имя одно на всю игру и не помнит ни ростка,
//! ни озера: оба можно потерять при перестройке двора и смене края.

use super::lumin::Said;
use crate::{godot::Variant, math::pow, state::State, world::RAINBOW, worldgen::Cell};
use alloc::{string::String, vec::Vec};

/// Цвета лепестков по ступеням мяу-пианино, от «до» до «си» (`Herbarium.ORDER`).
pub const SCALE: [u8; 7] = [1, 2, 4, 3, 6, 5, 7];
/// На сколько полутонов каждая нота пианино выше первой. Восьмая — «до» следующей октавы.
pub const SEMITONES: [f64; 8] = [0.0, 2.0, 4.0, 5.0, 7.0, 9.0, 11.0, 12.0];
/// Слог каждой ступени.
pub const SYLLABLES: [&str; 7] = ["Лу", "На", "Ми", "Ра", "Мур", "Ля", "Ви"];
/// Столько имён можно дать кроме имени рощи, а потом ещё столько — уже в самом новом мире.
pub const EXTRA: usize = 6;
const LATE: usize = Shape::ALL.len() - 1 - EXTRA;
/// Столько островков в новом мире занимает котёнок своими рисунками.
pub const DRAWINGS: usize = 7;
/// После скольких имён прилетает Гость: число вместе с рощей.
const DREAMS: [i64; 3] = [3, 5, 7];

/// Что вырастает за озером. Номера стабильны в файле, а роща хранится в нём отдельно.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Shape {
    #[default]
    Grove,
    Lake,
    Cottage,
    Market,
    Mountain,
    Bridge,
    Gate,
    Beacon,
    Mill,
}

impl Shape {
    pub const ALL: [Self; 9] = [
        Self::Grove,
        Self::Lake,
        Self::Cottage,
        Self::Market,
        Self::Mountain,
        Self::Bridge,
        Self::Gate,
        Self::Beacon,
        Self::Mill,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Grove => "Роща",
            Self::Lake => "Озеро",
            Self::Cottage => "Домик",
            Self::Market => "Базар",
            Self::Mountain => "Гора",
            Self::Bridge => "Мост",
            Self::Gate => "Врата",
            Self::Beacon => "Маяк",
            Self::Mill => "Мельница",
        }
    }

    fn numbered(number: i64) -> Option<Self> {
        let number = usize::try_from(number).ok()?;
        Self::ALL.get(number).copied()
    }

    fn bit(self) -> i64 {
        1 << self as i64
    }
}

/// Место за озером, которому дали имя.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Word {
    pub shape: Shape,
    /// Каким лепестком его назвали: с этого голоса имя и начинается.
    pub color: u8,
    /// Песенка по цветам лепестков.
    pub notes: Vec<u8>,
}

/// «Если у тебя дома станет темно — постучи. Теперь отзовусь я!»
#[derive(Clone, Copy, Debug, Default, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Promise {
    /// Вечера в новом мире ещё не было.
    #[default]
    Unsaid,
    /// Котёнок пообещал, а из дома ему ещё не стучали.
    Given,
    /// Постучали, и он отозвался.
    Kept,
}

/// Всё, чему научили того, кто живёт в озере.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Song {
    /// Звёздочка упала в озеро.
    pub fallen: bool,
    /// Раскрылся первый цветок света, и лапа тянется из воды.
    pub awake: bool,
    /// Цвет рощи и сколько слогов в её имени. Ноль — рощи ещё нет.
    pub color: u8,
    pub beats: u8,
    /// Какие дела двора уже были: бит — номер [`Shape`].
    worked: i64,
    pub words: Vec<Word>,
    /// Цвет семечка в новом мире. Ноль — его ещё не сажали.
    pub gift: u8,
    /// Туда уже летали. В Godot такой дороги нет.
    pub visited: bool,
    /// Имена, которые последним местам дали уже там.
    pub late: Vec<Word>,
    /// Что там нарисовал котёнок сам, по порядку: угол уголка двора или номер сна ([`crate::cradle::drawing::Drawing::sign`]).
    pub drawn: Vec<Cell>,
    /// Сколько там дач у друзей со звёзд.
    pub homes: u8,
    /// Что котёнок пообещал там в первый вечер.
    pub promise: Promise,
    /// Как там назвали двойника, голосами кубиков. Пусто — имени у него ещё нет.
    pub twin: Vec<u8>,
    /// Слова, которые хор уже повторял за котиком: одно — на все миры, другое — шёпотом.
    pub said: Said,
}

/// Радужный лепесток хранит все голоса сразу и начинает с красного.
pub fn voice(color: u8) -> u8 {
    if color == RAINBOW {
        1
    } else {
        color
    }
}

/// Ступень гаммы, на которой поёт этот цвет.
pub fn step_of(color: u8) -> Option<usize> {
    SCALE.iter().position(|&voice| voice == color)
}

/// Во сколько раз голос этого цвета выше первого.
pub fn pitch(color: u8) -> f64 {
    let step = step_of(color.clamp(1, 7)).unwrap_or(0);
    pow(2.0, SEMITONES[step] / 12.0)
}

/// Имя по слогам: «Лу-лу».
pub fn title(notes: &[u8]) -> String {
    let mut name = String::new();
    for &color in notes {
        let syllable = step_of(color).map_or("", |step| SYLLABLES[step]);
        if name.is_empty() {
            name.push_str(syllable);
        } else {
            name.push('-');
            name.push_str(&syllable.to_lowercase());
        }
    }
    name
}

/// Имя рощи этого цвета из стольких слогов.
pub fn grove_title(color: u8, beats: u8) -> String {
    title(&[color].repeat(beats.into()))
}

/// Первый слог всегда новый, поэтому тёзок у имён нет, и пианино сразу знает, какую песенку играют. Второй
/// выбирают из уже знакомых голосов.
pub fn compose(color: u8, second: u8, size: usize) -> Vec<u8> {
    let mut notes = [color, second].to_vec();
    // Имена «ми-на», «ра-на» и «ви-на» — уже слова, поэтому их допевают.
    if size == 3 || second == 2 && [4, 3, 7].contains(&color) {
        notes.push(color);
    }
    notes
}

impl Song {
    /// `bloomed` — в этой игре уже раскрывался цветок света. В старом файле об этом сказано только так.
    pub fn read(file: Option<&Variant>, bloomed: bool) -> Self {
        let mut song = Self {
            awake: bloomed,
            ..Self::default()
        };
        let Some(file) = file else {
            return song;
        };
        song.awake |= file.flag("awake", false);
        song.fallen = file.flag("fallen", false);
        let all: i64 = Shape::ALL[1..].iter().map(|shape| shape.bit()).sum();
        let worked = file.int("worked", 0);
        song.worked = if worked & !all == 0 { worked } else { 0 };
        let (color, beats) = (file.int("color", 0), file.int("beats", 0));
        if !(1..=7).contains(&color) || !(2..=3).contains(&beats) {
            return song;
        }
        (song.color, song.beats) = (color as u8, beats as u8);
        (song.awake, song.fallen) = (true, true);
        for word in file.list("words").iter().take(EXTRA) {
            let word = Word::read(word);
            word.map(|word| song.learn(word.shape, word.color, &word.notes));
        }
        // Как в Godot: true, строки и числа с дробной точкой не считаются цветом семечка.
        if let Some(Variant::Int(gift)) = file.get("gift") {
            if let Ok(mask) = u8::try_from(*gift) {
                song.plant(mask);
            }
        }
        song.visited = song.gift != 0 && file.flag("visited", false);
        for word in file.list("late").iter().take(LATE) {
            let word = Word::read(word);
            word.map(|word| song.finish(word.shape, &word.notes));
        }
        for sign in file.list("drawn") {
            if let Variant::Vector2i([x, y]) = *sign {
                song.draw(Cell { x, y });
            }
        }
        if song.visited {
            song.homes = u8::try_from(file.int("homes", 0)).unwrap_or(0);
            song.promise = match file.int("promise", 0) {
                1 => Promise::Given,
                2 => Promise::Kept,
                _ => Promise::Unsaid,
            };
            let twin = file.list("twin").iter();
            let twin = twin.map(|note| u8::try_from(note.as_int()?).ok());
            let twin: Option<Vec<u8>> = twin.collect();
            twin.map(|notes| song.name_twin(&notes));
        }
        if song.is_whole() {
            song.said = Said::read(file);
        }
        song
    }

    /// Какой сон с Гостем котик уже видел: после трёх имён, пяти или семи.
    pub fn read_dream(&self, file: Option<&Variant>) -> i64 {
        let dream = file.map_or(0, |file| file.int("dream", 0));
        let is_earned = DREAMS.contains(&dream) && dream <= self.words.len() as i64 + 1;
        if is_earned {
            dream
        } else {
            0
        }
    }

    /// `bloomed` — цветение уже записано в самом мире, и второй раз о нём не пишут. `None` — писать не о чем.
    pub fn save(&self, dream: i64, bloomed: bool) -> Option<Variant> {
        let is_news = self.awake && !bloomed;
        if !self.fallen && !is_news && self.color == 0 && self.worked == 0 {
            return None;
        }
        let mut file = Variant::Nil;
        file.set("fallen", self.fallen);
        file.set("awake", self.awake);
        file.set("color", self.color);
        file.set("beats", self.beats);
        if self.worked != 0 {
            file.set("worked", self.worked);
        }
        if !self.words.is_empty() {
            file.set(
                "words",
                self.words.iter().map(Word::save).collect::<Variant>(),
            );
        }
        if dream > 0 {
            file.set("dream", dream);
        }
        if self.gift != 0 {
            file.set("gift", self.gift);
        }
        if self.visited {
            file.set("visited", true);
        }
        if !self.late.is_empty() {
            let late = self.late.iter().map(Word::save);
            file.set("late", late.collect::<Variant>());
        }
        if !self.drawn.is_empty() {
            let drawn = self.drawn.iter().map(|&sign| Variant::from(sign));
            file.set("drawn", drawn.collect::<Variant>());
        }
        if self.homes != 0 {
            file.set("homes", self.homes);
        }
        if self.promise != Promise::Unsaid {
            file.set("promise", self.promise as i64);
        }
        if !self.twin.is_empty() {
            let notes = self.twin.iter().map(|&note| i64::from(note));
            file.set("twin", notes.collect::<Variant>());
        }
        self.said.save(&mut file);
        Some(file)
    }

    /// Во дворе впервые сделали дело, за которое вырастет это место. `false` — о нём уже знали.
    pub fn remember(&mut self, shape: Shape) -> bool {
        let is_news = !self.knows(shape) && shape != Shape::Grove;
        if is_news {
            self.worked |= shape.bit();
        }
        is_news
    }

    /// Было ли уже такое дело двора.
    pub fn knows(&self, shape: Shape) -> bool {
        self.worked & shape.bit() != 0
    }

    /// Что за озером поёт этим голосом.
    pub fn shape_of(&self, color: u8) -> Option<Shape> {
        if color != 0 && color == self.color {
            return Some(Shape::Grove);
        }
        let mut words = self.words.iter();
        words
            .find(|word| word.color == color)
            .map(|word| word.shape)
    }

    /// Каким местам двор уже заработал имя, а его ещё не дали.
    fn is_open(&self, shape: Shape) -> bool {
        let is_named = self.words.iter().any(|word| word.shape == shape);
        self.words.len() < EXTRA && self.knows(shape) && !is_named
    }

    /// Следующее место после этого, которому можно дать имя. За последним снова идёт первое.
    pub fn next_shape(&self, after: Shape) -> Option<Shape> {
        let count = Shape::ALL.len() - 1;
        let mut shapes = (0..count).map(|i| Shape::ALL[(after as usize + i) % count + 1]);
        shapes.find(|&shape| self.is_open(shape))
    }

    /// Песенка места, которое поёт этим голосом. Пусто — такого ещё нет.
    pub fn tune(&self, color: u8) -> Vec<u8> {
        if color != 0 && color == self.color {
            return [color].repeat(self.beats.into());
        }
        let mut words = self.words.iter();
        let word = words.find(|word| word.color == color);
        word.map(|word| word.notes.clone()).unwrap_or_default()
    }

    /// Все голоса по порядку: роща первая.
    pub fn voices(&self) -> impl Iterator<Item = u8> + '_ {
        let grove = Some(self.color).filter(|&color| color != 0);
        grove
            .into_iter()
            .chain(self.words.iter().map(|word| word.color))
    }

    /// Выучить имя. `false` — такого не бывает или голос с местом уже заняты.
    pub fn learn(&mut self, shape: Shape, color: u8, notes: &[u8]) -> bool {
        let &[first, second, ..] = notes else {
            return false;
        };
        let is_new = (1..=7).contains(&color) && self.shape_of(color).is_none();
        let is_known = second == color || self.shape_of(second).is_some();
        let is_song = first == color && notes == compose(color, second, notes.len());
        let fits = self.color != 0 && self.is_open(shape) && is_new && is_known && is_song;
        if fits {
            self.words.push(Word {
                shape,
                color,
                notes: notes.to_vec(),
            });
        }
        fits
    }

    /// Дали ли уже все имена: тогда котёнок запевает сам.
    pub fn is_whole(&self) -> bool {
        self.color != 0 && self.words.len() == EXTRA
    }

    /// Сложить с именами из другого края вселенной (`Universe._merge_song`): где их больше, там и новее. Дела двора
    /// открывают места всем краям сразу, а семечко не теряется, где бы его ни посадили. Дали имена в двух краях
    /// разом — в Godot одно из них пропадало, а здесь остаются оба, если не заняли один голос.
    pub fn absorb(&mut self, other: &Self) {
        let named = |song: &Self| song.words.len() + usize::from(song.color != 0);
        let mine = self.clone();
        let late = match named(other) >= named(self) {
            true => {
                self.clone_from(other);
                &mine
            }
            false => other,
        };
        self.worked = mine.worked | other.worked;
        self.fallen = mine.fallen || other.fallen;
        self.awake = mine.awake || other.awake;
        self.gift = mine.gift.max(other.gift);
        self.visited = mine.visited || other.visited;
        for word in &late.words {
            self.learn(word.shape, word.color, &word.notes);
        }
        for word in mine.late.iter().chain(&other.late) {
            self.finish(word.shape, &word.notes);
        }
        let drawn = mine.drawn.iter().chain(&other.drawn);
        drawn.for_each(|&sign| self.draw(sign));
        self.homes = mine.homes.max(other.homes);
        self.promise = mine.promise.max(other.promise);
        // Назвали двойника и тут и там — остаётся здешнее имя.
        self.twin = if mine.twin.is_empty() {
            other.twin.clone()
        } else {
            mine.twin
        };
        self.said = mine.said;
        self.said.absorb(&other.said);
    }

    /// Дать имя двойнику, тоже в самом новом мире. `false` — имя у него уже есть или его носит кто-то другой.
    pub fn name_twin(&mut self, notes: &[u8]) -> bool {
        let is_sung = (2..=3).contains(&notes.len()) && notes.iter().all(|n| SCALE.contains(n));
        let mut named = self.words.iter().chain(&self.late);
        let is_taken = self.tune(self.color) == notes || named.any(|word| word.notes == notes);
        let fits = self.visited && self.twin.is_empty() && is_sung && !is_taken;
        if fits {
            self.twin = notes.to_vec();
        }
        fits
    }

    /// Как зовут двойника. `None` — пока никак.
    pub fn twin_title(&self) -> Option<String> {
        (!self.twin.is_empty()).then(|| title(&self.twin))
    }

    /// Котёнок нарисовал в новом мире что-то сам. Туда уже летали: рисует он к возвращению гостя.
    pub fn draw(&mut self, sign: Cell) {
        if self.visited && self.drawn.len() < DRAWINGS && !self.drawn.contains(&sign) {
            self.drawn.push(sign);
        }
    }

    /// Дать имя одному из последних мест, уже в самом новом мире: голоса тут повторяются, а имя целиком — нет.
    /// `false` — место или имя заняты.
    pub fn finish(&mut self, shape: Shape, notes: &[u8]) -> bool {
        let is_sung = (2..=3).contains(&notes.len()) && notes.iter().all(|n| SCALE.contains(n));
        let is_grove = shape == Shape::Grove || self.tune(self.color) == notes;
        let mut named = self.words.iter().chain(&self.late);
        let is_taken = named.any(|word| word.shape == shape || word.notes == notes);
        let fits = self.gift != 0 && is_sung && !is_grove && !is_taken;
        if fits {
            self.late.push(Word {
                shape,
                color: notes[0],
                notes: notes.to_vec(),
            });
        }
        fits
    }

    /// Посадить в новом мире семечко этого цвета. Оно одно на всю игру.
    pub fn plant(&mut self, color: u8) -> bool {
        let fits = self.gift == 0 && self.is_whole() && self.shape_of(color).is_some();
        if fits {
            self.gift = color;
        }
        fits
    }
}

impl Word {
    fn read(file: &Variant) -> Option<Self> {
        let notes = file.get("notes")?.as_array()?.iter();
        let notes = notes.map(|note| u8::try_from(note.as_int()?).ok());
        Some(Self {
            shape: Shape::numbered(file.get("shape")?.as_int()?)?,
            color: u8::try_from(file.get("color")?.as_int()?).ok()?,
            notes: notes.collect::<Option<_>>()?,
        })
    }

    fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("shape", self.shape as i64);
        file.set("color", self.color);
        file.set(
            "notes",
            self.notes
                .iter()
                .map(|&note| i64::from(note))
                .collect::<Variant>(),
        );
        file
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Роща красного цвета из двух слогов, а двор уже сделал все дела.
    fn grove() -> Song {
        let mut song = Song {
            color: 1,
            beats: 2,
            awake: true,
            fallen: true,
            ..Song::default()
        };
        for shape in Shape::ALL {
            song.remember(shape);
        }
        song
    }

    #[test]
    fn names_are_sung_by_petals() {
        assert_eq!(title(&[1, 1]), "Лу-лу");
        assert_eq!(title(&[6, 1, 6]), "Мур-лу-мур");
        assert_eq!(grove_title(7, 3), "Ви-ви-ви");
        assert_eq!(compose(1, 2, 2), [1, 2]);
        assert_eq!(compose(4, 2, 2), [4, 2, 4], "«ми-на» — уже слово");
        assert_eq!((voice(RAINBOW), voice(5)), (1, 5));
        assert!((pitch(6) - 1.498).abs() < 0.001, "голубой поёт «соль»");
    }

    #[test]
    fn a_name_needs_a_new_voice_a_known_echo_and_a_deed() {
        let mut song = grove();
        assert!(
            !song.learn(Shape::Lake, 1, &[1, 1]),
            "этим голосом поёт роща"
        );
        assert!(
            !song.learn(Shape::Lake, 2, &[2, 5]),
            "второго голоса ещё нет"
        );
        assert!(!song.learn(Shape::Grove, 2, &[2, 1]));
        assert!(song.learn(Shape::Lake, 2, &[2, 1]));
        assert!(!song.learn(Shape::Lake, 3, &[3, 1]), "озеро уже названо");
        assert!(song.learn(Shape::Mill, 3, &[3, 2, 3]));
        assert_eq!(song.tune(3), [3, 2, 3]);
        assert_eq!(song.shape_of(2), Some(Shape::Lake));
        assert_eq!(song.voices().collect::<Vec<_>>(), [1, 2, 3]);
        assert_eq!(song.next_shape(Shape::Grove), Some(Shape::Cottage));
        assert_eq!(song.next_shape(Shape::Beacon), Some(Shape::Cottage));

        let mut idle = Song {
            color: 1,
            beats: 2,
            ..Song::default()
        };
        assert_eq!(idle.next_shape(Shape::Grove), None);
        assert!(
            !idle.learn(Shape::Lake, 2, &[2, 1]),
            "двор ещё ничего не сделал"
        );
    }

    #[test]
    fn the_file_keeps_only_what_could_be_sung() {
        let mut song = grove();
        song.learn(Shape::Lake, 2, &[2, 1]);
        song.learn(Shape::Bridge, 5, &[5, 2, 5]);
        let file = song.save(3, false).unwrap();
        assert_eq!(Song::read(Some(&file), false), song);
        assert_eq!(song.read_dream(Some(&file)), 3);
        assert_eq!(
            Song::default().read_dream(Some(&file)),
            0,
            "этого сна ещё не было"
        );

        let mut torn = file.clone();
        torn.set("worked", 1 << 9);
        let torn = Song::read(Some(&torn), false);
        assert!(torn.words.is_empty(), "без дел двора имён не бывает");
        assert_eq!(torn.color, 1);
        assert!(Song::read(None, true).awake);
        assert_eq!(Song::read(None, true).save(0, true), None);
        assert!(Song::read(None, true).save(0, false).is_some());
    }

    #[test]
    fn names_given_in_two_lands_at_once_are_both_kept() {
        let mut home = grove();
        let mut snow = grove();
        assert!(home.learn(Shape::Lake, 2, &[2, 1]));
        assert!(snow.learn(Shape::Mill, 3, &[3, 1]));
        let mut all = Song::default();
        all.absorb(&home);
        all.absorb(&snow);
        for land in [&mut home, &mut snow] {
            land.absorb(&all);
            assert_eq!(*land, all);
            assert_eq!(land.shape_of(2), Some(Shape::Lake));
            assert_eq!(land.shape_of(3), Some(Shape::Mill));
        }
        // Один голос на двоих: имя даст тот, кто был раньше на слуху, а место останется открытым.
        let mut hell = grove();
        assert!(hell.learn(Shape::Market, 2, &[2, 1]));
        all.absorb(&hell);
        assert_eq!(all.shape_of(2), Some(Shape::Lake));
        assert_eq!(all.words.len(), 2);
    }

    /// Двум последним местам имена дают уже в новом мире. Летят они вместе с остальными и складываются так же.
    #[test]
    fn the_last_places_are_named_after_the_seed() {
        let mut song = grove();
        for (shape, color) in Shape::ALL[1..].iter().zip([2, 3, 4, 5, 6, 7]) {
            assert!(song.learn(*shape, color, &[color, 1, color]));
        }
        let [beacon, mill] = [Shape::Beacon, Shape::Mill];
        assert!(!song.finish(beacon, &[5, 5]), "сперва семечко");
        assert!(song.plant(4));
        assert!(!song.finish(Shape::Lake, &[5, 5]), "озеро уже названо");
        assert!(!song.finish(beacon, &[2, 1, 2]) && !song.finish(beacon, &[1, 1]));
        assert!(!song.finish(beacon, &[5]) && !song.finish(beacon, &[5, 9]));
        assert!(song.finish(beacon, &[5, 5]) && !song.finish(beacon, &[6, 6]));
        let mut other = song.clone();
        other.late.clear();
        assert!(!song.finish(mill, &[5, 5]) && other.finish(mill, &[7, 5]));
        song.absorb(&other);
        assert_eq!(song.late.len(), 2);
        assert!(song.is_whole() && song.words.len() == EXTRA);
        let file = song.save(0, false).unwrap();
        assert_eq!(Song::read(Some(&file), false), song);
    }

    #[test]
    fn a_seed_is_planted_once_and_after_the_seventh_name() {
        let mut song = grove();
        for (shape, color) in Shape::ALL[1..].iter().zip([2, 3, 4, 5, 6, 7]) {
            assert!(!song.plant(1));
            assert!(song.learn(*shape, color, &compose(color, 1, 2)));
        }
        assert_eq!(song.next_shape(Shape::Grove), None, "голоса кончились");
        assert!(!song.plant(8));
        assert!(song.plant(4) && !song.plant(5));
        assert_eq!(song.gift, 4);
    }
}
