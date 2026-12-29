//! Что ярмарка говорит в ленте (`_notify`).

use super::{Bot, GameWorld};
use crate::{
    fair::{Id, Lane, Mark, Outcome, Over, Parting, Yard, LIGHT_POINTS},
    world::work::words::fishes,
};
use alloc::{borrow::ToOwned, format, string::String};

pub(super) const ACCEPTED: &str = "Вызов принят! Первая смена вражды начнётся на рассвете.";
/// Двор впервые сам заработал. В мире с ярмаркой он в неё уже вошёл, в остальных его зовут.
pub(super) const ENTERED: &str =
    "Твой двор зарабатывает сам и вошёл в ярмарку! Соседи и очки — в журнале (J → «Хозяйство»).";
pub(super) const INVITED: &str =
    "Твой двор зарабатывает сам! Посоревнуйся с соседями (J → «Хозяйство» → «Включить \
                                  ярмарку»).";

impl Bot {
    pub fn name(self) -> &'static str {
        match self {
            Self::Angler => "Снежок",
            Self::Merchant => "Ириска",
        }
    }

    /// Что он строит, когда его обогнали: по шагу за раз, и хозяевам об этом говорят.
    fn steps(self) -> &'static [&'static str] {
        match self {
            Self::Angler => &[
                "Снежок не сдаётся: углубил пруд и посадил вторую яблоню — теперь его рыбак ловит больше.",
                "Снежок не сдаётся: поставил почту — сам носит урожай в сундук, а ракета возит его по заказам.",
                "Снежок не сдаётся: нанял второго рыбака и собрал схему «Пруд дышит» — сходи подсмотри!",
            ],
            Self::Merchant => &[
                "Ириска не сдаётся: посадила у корзины дерево и цветочный куст — теперь в её лавке больше товаров.",
                "Ириска не сдаётся: завела пекарню с заводным котиком — сходи подсмотри!",
            ],
        }
    }

    /// Столько раз он может вырасти.
    pub(super) fn levels(self) -> usize {
        self.steps().len()
    }

    /// Что сказать, когда он вырос с этого шага.
    pub(super) fn growth(self, step: usize) -> &'static str {
        self.steps()[step]
    }
}

/// Чем решён спор при равных очках.
fn beats(lane: Lane) -> &'static str {
    match lane {
        Lane::Pond => "пруд побеждает прилавок",
        Lane::Stall => "прилавок побеждает почту",
        Lane::Mail => "почта побеждает пруд",
    }
}

pub(super) fn automation() -> String {
    format!(
        "Ярмарка · двор работает сам! Автоматика: +{LIGHT_POINTS} очка, если смена выйдет в плюс."
    )
}

pub(super) fn call(name: &str) -> String {
    format!("{name} вызывает тебя на вражду! Ответь в журнале хозяйства до рассвета.")
}

pub(super) fn rematch(name: &str) -> String {
    format!("Реванш! {name} снова вызывает тебя на вражду. Ответь в журнале хозяйства до рассвета.")
}

// ------------------------------------------------------------------ РАССВЕТ

pub(super) fn repeated(score: i32) -> String {
    format!("Ярмарка · эта смена уже была сыграна. В счёт — первый итог: {score} очк.")
}

pub(super) fn will_repeat(score: i32) -> String {
    format!("Ярмарка · эта смена уже была сыграна. В счёт пойдёт первый итог: {score} очк.")
}

pub(super) fn record(best: i32, before: i32) -> String {
    format!("Ярмарка · новый рекорд двора: {best} очк. в среднем за три смены. Было {before}.")
}

pub(super) fn closed(score: i32) -> String {
    format!("Ярмарка · за смену {score} очк. Итоги и вызовы в журнале хозяйства.")
}

/// Почему смена принесла ноль очков.
pub(super) fn no_score(why: &str) -> String {
    format!("Ярмарка · 0 очк. за смену: {why}")
}

pub(super) fn wages_ate(counted: i32, wages: i32) -> String {
    no_score(&format!(
        "рыбок в зачёт — {counted}, а зарплат — {wages}. Очки дают за то, что осталось."
    ))
}

pub(super) fn sold_by_hand(fish: i64) -> String {
    no_score(&format!(
        "рыбок с прилавка — {fish}, но проданы из лап. Клади товар в сундук рядом."
    ))
}

pub(super) fn missed(scores: &[i32]) -> String {
    let list: alloc::vec::Vec<String> = scores.iter().map(|score| format!("{score}")).collect();
    let (count, list) = (scores.len(), list.join(", "));
    format!("Ярмарка · пока тебя не было: смен в зачёт — {count}, очки — {list}.")
}

pub(super) fn begins(name: &str) -> String {
    format!("Вражда началась · {name}. Первый раунд — сегодняшняя смена: сравним очки на рассвете.")
}

// ------------------------------------------------------------------ ВРАЖДА

/// Раунд сыгран. `lane` — дело, которое решило спор при равных очках.
pub(super) fn round(ours: i32, theirs: i32, lane: Option<Lane>, yard: &Yard) -> String {
    let why = lane.map_or(String::new(), |lane| format!(", но {}", beats(lane)));
    let (wins, losses) = (yard.feud.wins, yard.feud.losses);
    format!(
        "Вражда · очки {ours}–{theirs}{why} · победы {wins}–{losses}. Выбери дело на завтра в журнале."
    )
}

/// Вражда кончилась (`_end_note`). `sum` — победы поровну, и решила сумма очков.
pub(super) fn end(
    outcome: Outcome,
    [ours, theirs]: [i32; 2],
    sum: Option<[i32; 2]>,
    yard: &Yard,
) -> String {
    let (wins, losses) = (yard.feud.wins, yard.feud.losses);
    if let Some([ours, theirs]) = sum.filter(|_| !yard.feud.is_drill) {
        let score = format!("по сумме очков: {ours}–{theirs} при победах {wins}–{losses}");
        return if outcome == Outcome::Won {
            format!("Вражда выиграна {score}. Флажок — тебе.")
        } else {
            format!("Вражда проиграна {score}. Флажок — сопернику.")
        };
    }
    let score = format!("чки {ours}–{theirs}, победы {wins}–{losses}");
    match (yard.feud.is_drill, outcome) {
        (true, Outcome::Won) => {
            format!("Тренировка выиграна: о{score}. Флажка нет: соперник намного слабее.")
        }
        (true, Outcome::Lost) => format!("Тренировка проиграна: о{score}. Флажок никому."),
        (false, Outcome::Won) => format!("Вражда выиграна! О{score}. Флажок — тебе."),
        (false, Outcome::Lost) => format!("Вражда проиграна: о{score}. Флажок — сопернику."),
        _ => format!("Вражда вничью: о{score}. Флажок никому."),
    }
}

pub(super) fn surrendered(yard: &Yard) -> String {
    let (wins, losses) = (yard.feud.wins, yard.feud.losses);
    format!("Вражда проиграна: сдача при победах {wins}–{losses}. Флажок — сопернику.")
}

/// Соперник закончил вражду сам.
pub(super) fn parted(Parting { nick, left, is_won }: &Parting) -> String {
    match (is_won, left) {
        (true, true) => {
            format!("Вражда выиграна · {nick} больше не на ярмарке. Флажок — тебе.")
        }
        (true, false) => format!("Вражда выиграна · {nick} сдаётся. Флажок — тебе."),
        (false, true) => {
            format!("Вражда окончена · {nick} больше не на ярмарке. Флажок никому.")
        }
        (false, false) => format!("Вражда окончена миром · {nick}. Флажок никому."),
    }
}

/// Вызов кончился ничем: его отменили, отклонили или на него не ответили.
pub(super) fn call_ended(how: &str, nick: &str) -> String {
    format!("Вызов {how} · {nick}.")
}

// ------------------------------------------------------------------ ПОКА ХОЗЯИНА НЕ БЫЛО

/// Вражду доиграли без него (`_tell_over`).
pub(super) fn over(over: &Over) -> String {
    let who = match Bot::of(over.rival) {
        Some(bot) => bot.name(),
        None => &over.nick,
    };
    let (wins, losses, [ours, theirs]) = (over.wins, over.losses, over.sum);
    let mut score = format!("победы {wins}–{losses}");
    if ours + theirs > 0 {
        score += &format!(", по сумме очков {ours}–{theirs}");
    }
    let (how, flag) = match over.result {
        Outcome::Won => ("выиграна", "Флажок — тебе!"),
        Outcome::Lost => ("проиграна", "Флажок — сопернику."),
        _ => ("вничью", "Флажок никому."),
    };
    format!("Пока тебя не было — вражда {how} · {who} · {score}. {flag}")
}

/// Вражда идёт, а раунды сыграны без него.
pub(super) fn rounds_missed(yard: &Yard) -> String {
    let (wins, losses) = (yard.feud.wins, yard.feud.losses);
    format!("Вражда · пока тебя не было: победы {wins}–{losses}. Выбери дело на завтра в журнале.")
}

pub(super) fn raided(yard: &Yard, is_at_war: bool) -> String {
    let (raider, taken) = (&yard.raid.raider, yard.raid.taken);
    let next = if is_at_war {
        "Идёт вражда — выбери дело на завтра в журнале хозяйства."
    } else {
        "Подробности — в журнале хозяйства."
    };
    format!("Пока тебя не было — налёт · {raider} · из копилки унесено {taken}. {next}")
}

pub(super) fn trap(nick: &str) -> String {
    format!("Пока тебя не было — ловушка сработала · {nick} · налёт сорван.")
}

// ------------------------------------------------------------------ НОЧЬ ВРАЖДЫ

pub(super) const SPY_FAILED: &str = "Лазутчик ушёл ни с чем";
pub(super) const SPY_LOCKED_OUT: &str = "Замок выручил: лазутчик ушёл ни с чем";
pub(super) const SPY_STOLE: &str = "Лазутчик стащил рыбку! Догони его — он бежит медленнее тебя.";
pub(super) const HEIST_HUSH: &str = "Тише! Подожди, пока замок загорится и снова погаснет.";

impl Mark {
    pub fn name(self) -> &'static str {
        match self {
            Self::Catch => "Ловец лазутчиков",
            Self::Light => "Световой капкан",
            Self::Paws => "Тихие лапы",
            Self::Toy => "Железные лапы",
        }
    }

    /// За что его дают.
    pub fn how(self) -> &'static str {
        match self {
            Self::Catch => "поймай лазутчика соседа",
            Self::Light => "пусть лазутчика поймает замок, который захлопнулся сам",
            Self::Paws => "обчисти копилку, где на замке пять крючков",
            Self::Toy => "пусть рыбок у соседа снимет заводной котик",
        }
    }
}

pub(super) fn new_mark(mark: Mark) -> String {
    format!("Новый значок: {}!", mark.name())
}

pub(super) fn spy_comes(rival: Bot) -> String {
    let name = rival.name();
    format!("Лазутчик соседа крадётся к твоей копилке · {name}. Коснись его, пока не скрылся!")
}

pub(super) fn spy_left(why: &str, rival: Bot) -> String {
    format!("{why} · {}.", rival.name())
}

pub(super) fn spy_escaped(rival: Bot) -> String {
    let name = rival.name();
    format!("Лазутчик скрылся с рыбкой · {name}. Поможет красный луч, сторож или сирена.")
}

pub(super) fn spy_caught(rival: Bot, paid: i32) -> String {
    ransom("Лазутчик пойман", rival, paid)
}

pub(super) fn spy_run_over(rival: Bot, paid: i32) -> String {
    ransom("Заводной котик поймал лазутчика", rival, paid)
}

pub(super) fn spy_trapped(rival: Bot, paid: i32) -> String {
    ransom("Световой капкан захлопнулся", rival, paid)
}

fn ransom(what: &str, rival: Bot, paid: i32) -> String {
    let name = rival.name();
    match paid {
        0 => format!("{what} · {name}. Твои рыбки на месте."),
        _ => format!("{what}! {name} откупается: тебе {}.", fishes(paid)),
    }
}

pub(super) fn heist_calls(rival: Bot, steps: i32) -> String {
    let (name, side) = (
        rival.name(),
        if steps < 0 {
            "влево"
        } else {
            "вправо"
        },
    );
    let steps = steps.abs();
    format!(
        "Ночная вылазка! Копилка соседа · {name} · шагов {side}: {steps}. Снимай рыбок, пока красный замок погас."
    )
}

pub(super) fn only_wages(rival: Bot) -> String {
    let name = rival.name();
    format!("В копилке соседа только зарплаты · {name}. Загляни позже.")
}

pub(super) fn hooked(count: i32, hooks: i32, by_toy: bool) -> String {
    if by_toy {
        format!("Заводной котик снял рыбку с крючка: {count} из {hooks}.")
    } else {
        format!("Есть! {count} из {hooks}. Замок загорится — замри и жди темноты.")
    }
}

pub(super) fn heist_won(rival: Bot, fish: i32) -> String {
    let (name, fish) = (rival.name(), fishes(fish));
    format!("Вылазка удалась! Из копилки соседа · {name} — тебе {fish}.")
}

pub(super) fn grew_wise(hooks: i32, prize: i32) -> String {
    format!("Сосед поумнел: теперь на замке крючков — {hooks}, зато и рыбок — {prize}.")
}

pub(super) fn heist_failed(rival: Bot, paid: i32) -> String {
    let how = match paid {
        0 => "Приходи следующей ночью".into(),
        _ => format!("Из твоей копилки ушло: {}", fishes(paid)),
    };
    let name = rival.name();
    format!("Мяу! Замок горел, и тебя заметили · {name}. {how}.")
}

pub(super) fn toy_scared(left: i32) -> String {
    format!("Замок горел! Поправь ленту и пусти котика снова · попыток: {left}.")
}

pub(super) fn toy_failed(rival: Bot) -> String {
    let name = rival.name();
    format!("Заводной котик разбудил соседа · {name}. Приходи следующей ночью.")
}

impl GameWorld {
    /// Имя соперника: сосед зовётся по-своему, игрок — ником (`_rival_name`).
    pub(in crate::world) fn yard_name(&self, id: Id) -> String {
        match Bot::of(id) {
            Some(bot) => bot.name().to_owned(),
            None => self
                .fair
                .yard(id)
                .map_or(String::new(), |yard| yard.nick.clone()),
        }
    }

    /// «Ты впереди!»: при равных очках сказать, почему, — без причины это читается как ошибка.
    pub(super) fn lead_words(&self, yard: &Yard) -> String {
        let ours = yard.now().score;
        let theirs = self.fair.yard(yard.feud.rival).and_then(Yard::last);
        let theirs = theirs.map_or(0, |last| last.score);
        if ours == theirs {
            let why = beats(yard.focus);
            return format!(
                "Вражда · ты впереди! Очков поровну, по {ours}, но {why}. Удержи до рассвета."
            );
        }
        let name = self.yard_name(yard.feud.rival);
        format!(
            "Вражда · ты впереди! {name} в прошлой смене — {theirs} очк., у тебя уже {ours}. Удержи до рассвета."
        )
    }
}
