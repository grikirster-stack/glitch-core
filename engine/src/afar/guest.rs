//! Друг со звезды в гостях: чем он зовёт в рупор, что говорит дома у игрока и чему удивляется. У Мурры ему всё в
//! новинку, и каждую постройку он видит впервые. Когда он это говорит — в [`crate::world`]. Род игрока реплики не
//! называют, и ни одна не торопит.

use super::{Quirk, Temper};
use crate::catalog::Machine;

/// Первые слова на траве: первого гостя, а дальше по кругу.
const HELLO: [&str; 4] = [
    "Это я! А покажи, где ты живёшь? Я пойду за тобой!",
    "Вот и я! Веди меня: хочу посмотреть, что тут нового!",
    "Плюх! Мягкая посадка! Ну, куда пойдём?",
    "Сюрприз! Это я! Показывай, показывай!",
];

/// Что он говорит, когда зажглась его звезда.
const GOODBYE: [&str; 2] = [
    "Моя звезда уже зажглась, мне пора. Спасибо! У тебя так хорошо!",
    "Уже темнеет, и моя звезда зовёт домой. Я ещё позвоню!",
];

/// Что он вспоминает в гостях, если в новом мире у него есть дача (`world::cradle::homes`).
const COTTAGE: &str = "А дача моя стоит! Там всегда утро, и котёнок стучит ко мне в окошко.";

/// Что он отвечает, если с ним заговорили ещё раз. Первым идёт слово по его нраву.
const CHAT: [&str; 3] = [
    "Веди! А я хвостиком за тобой.",
    "Дома расскажу — не поверят!",
    "И ты ко мне прилетай! Я тебе лучшее место займу.",
];

impl Temper {
    /// Чем он зовёт в рупор, когда уже назвал себя.
    pub fn hail(self) -> &'static str {
        match self {
            Self::Digger => "Я докопался до кнопки «Позвонить»! Алло!",
            Self::Climber => "Я забрался повыше, чтобы лучше было слышно!",
            Self::Rascal => "Угадай, кто звонит? Хи-хи! Это я!",
            Self::Sweet => "Хрум-хрум… Ой, алло! Я тут завтракаю!",
            Self::Homebody => "Я звоню из коробки. Тут эхо: хо-хо-хо!",
            Self::Singer => "Мур-мур-мур! Это у меня такой звонок!",
            Self::Silent => "…Я долго думал, что сказать. Привет!",
        }
    }

    /// О чём он болтает в гостях.
    fn small_talk(self) -> &'static str {
        match self {
            Self::Digger => "А можно, я тут ямку выкопаю? Ма-а-аленькую!",
            Self::Climber => "А где тут самое высокое место? Я бы залез!",
            Self::Rascal => "Хи-хи! А я умею прятаться за твоим хвостом!",
            Self::Sweet => "А чем это так пахнет? Рыбкой? Рыбкой, да?",
            Self::Homebody => "Тут уютно! А лишней коробки не найдётся?",
            Self::Singer => "Мур-мур… Я сочиняю песенку про твой двор!",
            Self::Silent => "…Тут хорошо. Я бы весь день тут молчал.",
        }
    }
}

impl Quirk {
    /// Что ему у Мурры непривычно: дома у него всё наоборот. Так второй слог имени замечают ещё раз.
    pub fn wonder(self) -> &'static str {
        match self {
            Self::Light => "Ой, какой я тут тяжёлый! А дома я как пёрышко.",
            Self::Swift => "Странно: бегу-бегу, а быстрее не бежится!",
            Self::Rich => "А где кристаллы? У меня дома они под каждой лапкой.",
            Self::Sunny => "Ой, солнышко едет! А у меня оно стоит на месте.",
            Self::Soft => "Ай! Какая твёрдая земля! А у меня дома — как подушка.",
            Self::Starry => "Как светло! А куда вы днём складываете звёзды?",
            Self::Springy => "Прыг! И всё? А дома я до облаков допрыгиваю!",
        }
    }
}

/// С чем он слетает на траву. `visit` — который это гость, от нуля.
pub fn hello(visit: usize) -> &'static str {
    match visit {
        0 => HELLO[0],
        visit => HELLO[1 + (visit - 1) % (HELLO.len() - 1)],
    }
}

pub fn goodbye(visit: usize) -> &'static str {
    GOODBYE[visit % GOODBYE.len()]
}

/// Что он ответит, если заговорить с ним в `asked`-й раз, от нуля. `is_housed` — у него есть дача в новом мире.
pub fn chat(temper: Temper, is_housed: bool, asked: usize) -> &'static str {
    match asked % (1 + CHAT.len() + usize::from(is_housed)) {
        0 => temper.small_talk(),
        next => CHAT.get(next - 1).copied().unwrap_or(COTTAGE),
    }
}

/// Что во дворе его удивило.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Sight {
    /// Его колокольчик на Большом дереве.
    Bells,
    Rocket,
    Water,
    Crops,
    Apples,
    Cow,
    Chest,
    Bed,
    Oven,
    Bench,
    Core,
    Statue,
    Piano,
    Ball,
    Rays,
    Worm,
    Rod,
    Shop,
    Clockwork,
    Light,
    Flower,
    Garland,
    Sign,
    Door,
    /// Крыльцо Пушка.
    Porch,
    Fountain,
    /// Жители на улице.
    Folk,
    Cable,
    Mail,
    Screen,
    Button,
    Cart,
}

impl Sight {
    pub const ALL: [Self; 32] = [
        Self::Bells,
        Self::Rocket,
        Self::Water,
        Self::Crops,
        Self::Apples,
        Self::Cow,
        Self::Chest,
        Self::Bed,
        Self::Oven,
        Self::Bench,
        Self::Core,
        Self::Statue,
        Self::Piano,
        Self::Ball,
        Self::Rays,
        Self::Worm,
        Self::Rod,
        Self::Shop,
        Self::Clockwork,
        Self::Light,
        Self::Flower,
        Self::Garland,
        Self::Sign,
        Self::Door,
        Self::Porch,
        Self::Fountain,
        Self::Folk,
        Self::Cable,
        Self::Mail,
        Self::Screen,
        Self::Button,
        Self::Cart,
    ];

    /// На что похожа эта постройка. О взрывчатке и о проводке он не говорит.
    pub fn of(machine: Machine) -> Option<Self> {
        use Machine as Kind;
        Some(match machine {
            Kind::Chest | Kind::Storage | Kind::Barrel | Kind::Basket => Self::Chest,
            Kind::CatBed => Self::Bed,
            Kind::Oven | Kind::Burner | Kind::Cauldron => Self::Oven,
            Kind::Bench | Kind::Press | Kind::Lumber => Self::Bench,
            Kind::RainbowCore => Self::Core,
            Kind::SporeBed => Self::Crops,
            Kind::Statue => Self::Statue,
            Kind::Piano => Self::Piano,
            Kind::Goal | Kind::Hoop | Kind::Scoreboard => Self::Ball,
            Kind::Mirror
            | Kind::Mixer
            | Kind::Prism
            | Kind::Collector
            | Kind::Accumulator
            | Kind::ColorGlass => Self::Rays,
            Kind::WormBurrow | Kind::WormFeeder => Self::Worm,
            Kind::Rod => Self::Rod,
            Kind::Stall | Kind::Counter | Kind::OrderBox | Kind::RequestBox => Self::Shop,
            Kind::Clockwork => Self::Clockwork,
            Kind::Pharos | Kind::Ember | Kind::SignalLamp | Kind::FlowerLamp => Self::Light,
            Kind::LightBud => Self::Flower,
            Kind::Pylon => Self::Cable,
            Kind::Mail => Self::Mail,
            Kind::Screen => Self::Screen,
            Kind::Lever | Kind::Button | Kind::Plate => Self::Button,
            Kind::Cart => Self::Cart,
            _ => return None,
        })
    }

    /// Что он об этом скажет. На месте `{name}` — его имя.
    pub fn words(self) -> &'static str {
        match self {
            Self::Bells => "Гляди, тут мой колокольчик! Я его и дома слышу!",
            Self::Rocket => "Котолёт! Я его сразу узнал: он у меня на звезде стоял!",
            Self::Water => "Сколько воды! А рыбкам в ней не мокро?",
            Self::Crops => "Еда растёт прямо из земли?! А рыбки так умеют?",
            Self::Apples => "Яблочки висят! А почему они не улетают?",
            Self::Cow => "Она сказала «му»! А у нас говорят «мур».",
            Self::Chest => "А что там внутри? Я не открываю. Я только нюхаю!",
            Self::Bed => "Какая мягкая лежанка! Я только лапкой… Мур-р…",
            Self::Oven => "Тёплая! И пахнет вкусно. Можно, я тут посижу?",
            Self::Bench => "Сколько тут всяких штучек! А звезду из них собрать можно?",
            Self::Core => "Тс-с! Там внизу кто-то спит. Я потихоньку.",
            Self::Statue => "Какой важный котик! А почему он не моргает?",
            Self::Piano => "Можно понажимать? Ля-ля-мур!",
            Self::Ball => "А во что тут играют? Я тоже хочу мячик!",
            Self::Rays => "Ого! Солнечные зайчики тут ходят по струнке!",
            Self::Worm => "Тут живёт червячок? Большой? А он мурчит?",
            Self::Rod => "Рыбка на верёвочке! А если я чуть-чуть подёргаю?",
            Self::Shop => "Тут лавка? А за одно «мур» что-нибудь дадут?",
            Self::Clockwork => "Котик с ключиком! А меня тоже надо заводить?",
            Self::Light => "Огонёк! Так это он мигает мне по вечерам?",
            Self::Flower => "Цветок светится! Он тоже прилетел с неба?",
            Self::Garland => "Твои звёздочки висят низко-низко! До них лапкой достать можно!",
            Self::Sign => "Тут что-то написано. Наверное, «Привет, {name}!»",
            Self::Door => "Дверь! А за дверью — дом! Настоящий, не из коробки!",
            Self::Porch => "Наверху кто-то пушистый! Он тоже со звезды?",
            Self::Fountain => "Вода бежит вверх! Кто её научил?",
            Self::Folk => "Сколько тут котиков! И никто не прячется!",
            Self::Cable => "Ниточка в небе! А кто её так высоко привязал?",
            Self::Mail => "Отсюда письма улетают? А мне напишешь?",
            Self::Screen => "Картинки сами показываются! А меня покажут?",
            Self::Button => "Кнопка! А что будет, если… Нет, не буду. Ну, почти!",
            Self::Cart => "Тележка! А меня прокатишь?",
        }
    }

    /// Его бит в списке того, о чём уже сказано.
    pub fn bit(self) -> u32 {
        1 << self as u32
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::{collections::BTreeSet, vec::Vec};

    /// Всё, что он может сказать.
    fn lines() -> Vec<&'static str> {
        let tempers = Temper::ALL.into_iter();
        let sights = Sight::ALL.into_iter().map(Sight::words);
        tempers
            .flat_map(|temper| [temper.hail(), temper.small_talk()])
            .chain(Quirk::ALL.map(Quirk::wonder))
            .chain(HELLO)
            .chain(GOODBYE)
            .chain(CHAT)
            .chain(sights)
            .collect()
    }

    /// Облачко читают на телефоне, и одной и той же фразы дважды нет.
    #[test]
    fn every_line_is_short_and_new() {
        let lines = lines();
        for line in &lines {
            let long = line.chars().count();
            assert!((20..=66).contains(&long), "{long}: {line}");
        }
        let unique: BTreeSet<_> = lines.iter().collect();
        assert_eq!(unique.len(), lines.len());
    }

    /// Номера в списке — по порядку: по ним пишут, о чём уже сказано.
    #[test]
    fn every_sight_has_its_own_bit() {
        for (i, sight) in Sight::ALL.into_iter().enumerate() {
            assert_eq!(sight.bit(), 1 << i, "{sight:?}");
        }
    }

    #[test]
    fn the_first_hello_is_only_for_the_first_guest() {
        assert_eq!(hello(0), HELLO[0]);
        let others: Vec<_> = (1..7).map(hello).collect();
        assert!(!others.contains(&HELLO[0]));
        assert_eq!(others[0], others[3]);
        assert_eq!(chat(Temper::Silent, false, 0), Temper::Silent.small_talk());
        assert_eq!(
            chat(Temper::Silent, false, 1),
            chat(Temper::Digger, false, 5)
        );
        let told = |is_housed| (0..5).any(|asked| chat(Temper::Sweet, is_housed, asked) == COTTAGE);
        assert!(told(true) && !told(false), "о даче — тот, у кого она есть");
    }
}
