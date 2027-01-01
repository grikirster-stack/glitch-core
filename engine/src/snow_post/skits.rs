//! О чём говорят Ива и Тиша у печки. Первая сценка — встреча, потом — новости, каждая по разу, а между ними болтовня по кругу.

use super::{
    Act::{Cheers, Gasps, Taps},
    Line,
    Voice::{Iva, Tisha},
    MAIL,
};
use crate::state::State;

/// Что сегодня играют.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Skit {
    /// Прилетел тот, кто провёл их через метель и разжёг печку.
    Reunion,
    /// Прилетел тот, кто о них ещё не слышал.
    Hello,
    /// Он спускался в шахту фонарщика.
    Shaft,
    /// Письмо этого края ещё не сложено.
    Letter,
    /// А теперь сложено.
    Whole,
    /// Снизу постучали, и он ответил.
    Knock,
    /// Новый год, и салют ещё впереди.
    NewYear,
    /// Ночь: Тиша отвечает ложкой.
    Night,
    /// Ива даёт письмо под этим номером.
    Errand(u8),
    /// Его ещё не отдали.
    Waits,
    /// Его отдали, и на дощечку вешают марку.
    Stamp(u8),
    /// Болтовня под этим номером.
    Chat(u8),
}

impl Skit {
    /// О чём рассказывают по разу. Место в списке — бит, по которому это помнит мир.
    pub(crate) const NEWS: [Self; 4] = [Self::Shaft, Self::Whole, Self::Letter, Self::Knock];

    /// Все до одной.
    pub fn all() -> impl Iterator<Item = Self> {
        let own = [Self::Reunion, Self::Hello, Self::NewYear, Self::Night];
        let chats = (0..CHATS.len() as u8).map(Self::Chat);
        let mail =
            (0..MAIL.len() as u8).flat_map(|number| [Self::Errand(number), Self::Stamp(number)]);
        let talks = own.into_iter().chain(Self::NEWS).chain(chats);
        talks.chain(mail).chain([Self::Waits])
    }

    /// Болтовня по кругу: какая идёт после стольких уже сыгранных.
    pub(crate) fn chat(played: i64) -> Self {
        Self::Chat(played.rem_euclid(CHATS.len() as i64) as u8)
    }
}

/// Реплики по порядку.
pub fn skit(kind: Skit) -> &'static [Line] {
    match kind {
        Skit::Reunion => &REUNION,
        Skit::Hello => &HELLO,
        Skit::Shaft => &SHAFT,
        Skit::Letter => &LETTER,
        Skit::Whole => &WHOLE,
        Skit::Knock => &KNOCK,
        Skit::NewYear => &NEW_YEAR,
        Skit::Night => &NIGHT,
        Skit::Errand(number) => ERRANDS[usize::from(number) % MAIL.len()],
        Skit::Waits => &WAITS,
        Skit::Stamp(number) => STAMPS[usize::from(number) % MAIL.len()],
        Skit::Chat(number) => CHATS[usize::from(number) % CHATS.len()],
    }
}

const MAP: Line = Line::new(
    Iva,
    "Держи карту: я нарисовала всё вокруг почты. Не заблудись!",
);

const REUNION: [Line; 4] = [
    Line::new(Tisha, "Ива! Ива! Смотри, кто прилетел! Наш котик!").with(Cheers),
    Line::new(Iva, "Печка горит с того самого дня. И маяк светит!"),
    Line::new(Tisha, "А Уголёк живёт в Мурграде и шлёт нам открытки."),
    MAP,
];

const HELLO: [Line; 4] = [
    Line::new(Tisha, "Привет! Это почта Снега. Я Тиша, а это Ива!").with(Cheers),
    Line::new(
        Iva,
        "Однажды у нас погас маяк, и нас выручил котолёт из Мурграда.",
    ),
    Line::new(Tisha, "С тех пор печка не гаснет. Грейся сколько хочешь!"),
    MAP,
];

const SHAFT: [Line; 3] = [
    Line::new(
        Tisha,
        "Я каждый вечер спускаюсь в шахту. Стучу — и мне отвечают!",
    ),
    Line::new(Iva, "И кашу туда носит: вдруг там кто-то голодный."),
    Line::new(Tisha, "А колокольчик береги. Он сам тебя позовёт!"),
];

const LETTER: [Line; 4] = [
    Line::new(
        Iva,
        "Здесь жил фонарщик. Всё, что он узнал, лежит в терминалах.",
    ),
    Line::new(Tisha, "Ищи конверты: они над ними прыгают!"),
    Line::new(
        Iva,
        "Два кусочка письма рядом, а третий — в старой мастерской.",
    ),
    Line::new(Tisha, "Я туда ходил! До первой темноты.").with(Gasps),
];

const WHOLE: [Line; 3] = [
    Line::new(Iva, "Письмо фонарщика снова целое! Вот это почта!"),
    Line::new(Tisha, "Он мигал лампой, а ему ответили. Снизу, как и мне!").with(Cheers),
    Line::new(Iva, "Значит, там любят, когда с ними разговаривают."),
];

const KNOCK: [Line; 3] = [
    Line::new(
        Tisha,
        "Ночью весь снег гудел: тук, тук, ту-у-ук! Тебе тоже слышно?",
    ),
    Line::new(Iva, "Глубоко-глубоко, а стучит ровно, как сердце."),
    Line::new(Tisha, "Я так заслушался, что уронил ложку в сугроб!").with(Gasps),
];

const NEW_YEAR: [Line; 3] = [
    Line::new(Iva, "С Новым годом! Мы разнесли сто открыток."),
    Line::new(Tisha, "Сто одну! Одна прилипла ко мне на целый день.").with(Cheers),
    Line::new(Iva, "Как стемнеет, смотри на небо. Будет салют!"),
];

const NIGHT: [Line; 3] = [
    Line::new(Tisha, "Т-с-с… По ночам я отвечаю ему ложкой.").with(Taps),
    Line::new(Iva, "Сначала он стучал быстро-быстро. А теперь — спокойно."),
    Line::new(Tisha, "Наверно, понял, что мы дома."),
];

/// Письма, по порядку [`MAIL`].
const ERRANDS: [&[Line]; MAIL.len()] = [
    &[
        Line::new(
            Iva,
            "Почта пришла! Это Бабушке Мурлыке. Отнесёшь в посёлок?",
        ),
        Line::new(Tisha, "Это сюрприз! Я сам связал!").with(Cheers),
    ],
    &[
        Line::new(Iva, "Это Рыжику-кузнецу. Маяк просит его о помощи."),
        Line::new(Tisha, "Ночью он так скрипнул, что у меня каша подпрыгнула!").with(Gasps),
    ],
    &[
        Line::new(Iva, "Это Угольку-разведчику. Он живёт в норе под улицей."),
        Line::new(Tisha, "Только не тряси: там ложка каши!").with(Gasps),
    ],
    &[
        Line::new(
            Iva,
            "Мятке-садовнице — от коз. Они просят прощения за клумбу.",
        ),
        Line::new(Tisha, "Только уголок уже съели. Вкусное письмо!").with(Cheers),
    ],
    &[
        Line::new(
            Iva,
            "Письмо Зелёнчика вернулось. Он слал его домой, на звезду.",
        ),
        Line::new(Tisha, "Адрес: «Звезда, третья слева». Их там вон сколько!").with(Gasps),
    ],
    &[
        Line::new(Iva, "Последнее письмо — Звёздочке. Его никто не приносил!"),
        Line::new(Tisha, "Лежало в снегу у трубы. И знаешь что? Оно тёплое!").with(Gasps),
    ],
];

const WAITS: [Line; 2] = [
    Line::new(
        Iva,
        "Письмо ещё у тебя? Отдай тому, над кем прыгает голубой конверт.",
    ),
    Line::new(Tisha, "Можно не спешить. Письмо не каша, не остынет!"),
];

/// Марки за них.
const STAMPS: [&[Line]; MAIL.len()] = [
    &[
        Line::new(
            Iva,
            "Бабушка велела поцеловать тебя в нос. И вот первая марка!",
        ),
        Line::new(Tisha, "На ней моя варежка! Моя варежка на марке!").with(Cheers),
    ],
    &[
        Line::new(Tisha, "Слышишь? Вот и я не слышу. Маяк больше не скрипит!").with(Cheers),
        Line::new(Iva, "Он говорит тебе спасибо. Вот он, на марке!"),
    ],
    &[
        Line::new(Tisha, "Ложка вернулась! Чистая-чистая. Он её облизал!").with(Cheers),
        Line::new(Iva, "А это твоя марка, с ложкой. Вешаю на дощечку!"),
    ],
    &[
        Line::new(Iva, "Козы на радостях станцевали. Держи марку с цветком!"),
        Line::new(Tisha, "Повешу повыше, а то съедят."),
    ],
    &[
        Line::new(Tisha, "Зелёнчик уже написал новое! И адрес верный.").with(Cheers),
        Line::new(Iva, "А на марке — его звезда. Третья справа!"),
    ],
    &[
        Line::new(Iva, "Две точки и чёрточка? Такую марку я и нарисую."),
        Line::new(Tisha, "Тук, тук, ту-у-ук! Я знаю, как она звучит!").with(Taps),
        Line::new(Iva, "Все письма разнесены. Теперь ты почтальон Снега!").with(Cheers),
    ],
];

const CHATS: [&[Line]; 9] = [
    &[
        Line::new(
            Iva,
            "Видишь голубой ящик? Брось открытку — её получит твой друг.",
        ),
        Line::new(Tisha, "Я туда однажды сам залез. Тесно!").with(Gasps),
        Line::new(Iva, "Чуть не отправили его в Город котиков."),
    ],
    &[
        Line::new(
            Tisha,
            "У меня ложечная азбука! Дзынь — привет, дзынь-дзынь — обед.",
        ),
        Line::new(Iva, "А три раза?"),
        Line::new(Tisha, "Каша убежала!").with(Gasps),
    ],
    &[
        Line::new(Iva, "Рисую карту. Вот почта, вот маяк, вот большой сугроб."),
        Line::new(Tisha, "Сугроба уже нет. Я на нём съехал!").with(Cheers),
        Line::new(Iva, "Значит, это карта вчерашнего дня."),
    ],
    &[
        Line::new(Tisha, "Посылка: осторожно, пахнет рыбой! Кому бы это?"),
        Line::new(Iva, "Тебе. Ты же сам её себе и отправил."),
        Line::new(Tisha, "Какой я заботливый!").with(Cheers),
    ],
    &[
        Line::new(Iva, "Козы опять съели марки. Клей на них медовый."),
        Line::new(Tisha, "Давай клеить их на коз. Пусть сами письма носят!"),
        Line::new(Iva, "А ведь это мысль…"),
    ],
    &[
        Line::new(Tisha, "К маяку снежинки слетаются, как мотыльки!"),
        Line::new(Iva, "Мотыльки летят погреться. А снежинки?"),
        Line::new(Tisha, "А снежинки — посмотреть, кто там светит."),
    ],
    &[
        Line::new(Iva, "Уголёк пишет: у нас трава! А у вас?"),
        Line::new(Tisha, "Я ему снежок отправил. В конверте!").with(Cheers),
        Line::new(Iva, "Так вот почему сумка мокрая."),
    ],
    &[
        Line::new(Tisha, "Мне снилось, что письма летают сами, как птицы."),
        Line::new(Iva, "И что же мы тогда делали?"),
        Line::new(Tisha, "Кормили их крошками!").with(Cheers),
    ],
    &[
        Line::new(Iva, "Завтра обещают снег."),
        Line::new(Tisha, "А кто обещает?"),
        Line::new(Iva, "Окно."),
    ],
];
