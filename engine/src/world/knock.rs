//! «Кто стучит?» — начало сквозной истории (scripts/world/knock.gd, docs/adr/0039-answer-me.md). В первые
//! сумерки колокольчик двора звонит сам: два раза коротко, один длинно. Ответил — снизу повторяют твой ритм,
//! у каждого жителя Мурграда своя версия, кто это, а утром под колокольчиком ждёт росток света.
//!
//! Кто стучит, эта часть истории не говорит. И никто не торопит: ответить можно в любой день, а словами
//! колокольчик зовёт три вечера и ещё один после загрузки. Живёт котик далеко от двора — вечером рядом с ним
//! светится земля, и в ответ стучат прямо здесь, лапой. А кто взрывает породу, того слышно и так: отгремело —
//! и снизу повторяют взрывы.
//!
//! Игру можно начать в любом краю, и история начинается там же. Двора с колокольчиком в нём нет: стучат прямо
//! из-под земли, а подарок ждёт там, где отвечали. Она летит с котиком ([`Knock::fly_along`]), и дома идёт
//! дальше с того же места.
//!
//! А когда история рассказана до первого вечера в новом мире, вечером отвечает уже сам котёнок ([`wisp`]). Мир, у которого
//! есть имя и хранитель, не стучит, а поёт ([`named`]).
//!
//! Как стук звучит и выглядит — в [`crate::knock`], шаги карточки «Сейчас» — в [`super::now`].

mod glow;
mod named;
mod parcel;
mod wisp;

use super::{
    afar,
    quests::{ELDER, SCOUT},
    GameWorld, Mark, Memo, Reply, StoryStep, Work, NPCS, STEP,
};
use crate::{
    body::{cell_of, center, TILE},
    campaign::Chapter,
    canvas::Canvas,
    catalog::{Item, Tile},
    cradle::reply,
    godot::Variant,
    hero::Hero,
    inventory::Stack,
    knock::{draw_spot, Caller, Chime, Hit, Listener, CALL, TAPS, UNDER},
    lore::{Page, CHAPTERS},
    math::Vec2,
    sound::{mixer::HEARING, Sound},
    state::State,
    terrain::Biome,
    worldgen::{self, Area, Cell},
    yard,
};
use alloc::{format, string::String, vec, vec::Vec};
use core::mem::{replace, take};
use glow::Glow;
use named::Named;
pub(super) use named::AT_HOME;
pub(super) use parcel::{Mishap, RETURNED};
use wisp::Hopes;
pub use wisp::Wisp;

/// Столько вечеров зовут словами.
const CALLS: i64 = 3;
/// Котик глубже стольких клеток под травой колокольчика не слышит: стук подождёт.
const DEEP: i32 = 6;
/// Шахта это или широкая яма, видно по стольким столбцам с каждой стороны.
const PIT: i32 = 4;
/// Глава дневника об этом стуке, «Звоночки». Её терминал стоит в лагере.
const DIARY: Page = Page::Chapter(1);
const TICK: f64 = 0.5;
/// Лампу, которая позвала, снизу видят не дальше стольких точек от котика: он тоже должен увидеть ответ.
const LAMP_NEAR: f64 = 34.0 * 16.0;
/// Замолчала она дольше стольких секунд — следующему зову ответят сразу.
const LAMP_GAP: f64 = 5.0;
/// На столько клеток вокруг котика, который живёт далеко от двора, фонарики мигают в такт: весь экран.
const AROUND: (i32, i32) = (34, 20);
/// Громкость и высота удара лапой по земле: глухо, но выше, чем стучат снизу.
const PAT: (f64, f64) = (-5.0, 2.0);
/// Сколько секунд тишины ждут после динамита и после атомной бомбы: на её воронку ещё смотрит камера.
const HUSHED: (f64, f64) = (1.5, 4.0);
/// Заряды, между которыми меньше стольких секунд, рвануло разом: это один «бум».
const BURST: f64 = 0.2;
/// До рассвета меньше стольких секунд — в первый раз уже не стучат: ответить котик не успеет.
const LATE: f64 = 40.0;
/// Ближе стольких точек к двери домика земля не светится: котик вошёл бы в гости, вместо того чтобы постучать.
const DOORSTEP: f64 = 44.0;

const FIRST: &str =
    "Колокольчик у Большого дерева зазвонил сам: два раза коротко, один длинно. Снизу кто-то стучит!";
/// То же тому, кто прошёл шестую главу кампании: колокольчик оттуда.
const FIRST_OWN: &str =
    "Колокольчик фонарщика зазвонил сам! Это снизу: два раза коротко, один длинно. Отзовись!";
const AGAIN: &str = "Снизу опять стучат: два раза коротко, один длинно. Ответь — позвони в колокольчик у Большого дерева!";
/// Те же слова тому, кто колокольчика не слышит: котик далеко от двора, или двора в этом краю нет.
const FIRST_HERE: &str =
    "Под лапами кто-то стучит: два раза коротко, один длинно. Прямо из-под земли!";
const AGAIN_HERE: &str = "Снизу опять стучат: два раза коротко, один длинно. Там ждут ответа!";
const REPLIED: &str = "Снизу повторили твой стук, а потом постучали по-своему. Тебя услышали!";
const NEIGHBOUR_CALLS: &str = "Это не я звонил, честно! Снизу кто-то стучит. Позвони ему в ответ!";
const NEIGHBOUR_HEARS: &str = "Он тебя услышал! Спроси в Мурграде, кто это: котики давно гадают.";
const NEIGHBOUR_READS: &str = "Он тебя услышал! Про этот стук написано в дневнике Первой семёрки. Ищи конверт над терминалом у лагеря!";
const NEIGHBOUR_WAITS: &str = "Днём внизу спят. Позвони вечером — отзовутся!";
const READS: &str =
    "Про этот стук написано в дневнике Первой семёрки. Ищи конверт над терминалом у лагеря!";
const ASKS: &str = "Спроси в Мурграде, кто это: котики давно гадают.";
const WAITS: &str = "Под колокольчиком у Большого дерева что-то светится. Загляни!";
const WAITS_HERE: &str = "Там, где вчера стучали, что-то светится. Загляни!";
const TAKEN: &str = "Подарок снизу — росток света! Кому-то там понравилось, как ты стучишь.";
const TAKEN_HERE: &str =
    "Подарок снизу — росток света! А громче всего стучат у Большого дерева: туда возит котолёт.";
const SPROUTS: &str = "Росток потянулся к лучу! Пусть свет не гаснет, пока он не раскроется.";
const LAMP_SEEN: &str = "Лампа мигнула — и снизу ответили: тук, тук, ту-у-ук. Там видят твой свет!";
const BOOM_REPLIED: &str =
    "Снизу повторили твой «бум», а потом постучали по-своему. Тебя услышали!";
const BOOM_HEARD: &str =
    "Бабахнуло — и снизу повторили, точь-в-точь в том же ритме. Там слышат твой «бум»!";
const BOOM_BY_DAY: &str = "Бабахнуло — и внизу сонно заворчали: днём там спят. Вечером отзовутся!";
const INVITES: &str = "Постучи лапой там, где светится земля: внизу услышат!";
/// Снизу отвечают, и не надо перебивать, — а потом слушают.
const HUSH: &str = "Тс-с… слушай!";
const MORE: &str = "[E] — стучи ещё, в любом ритме!";
/// Версии жителей по номерам [`NPCS`]. В каждой одна правдивая примета, а ответа нет ни в одной.
const THEORIES: [&str; NPCS.len()] = [
    "Две короткие, одна длинная — «Я здесь, отзовись!» Первая семёрка тоже его слышала. Улетели искать — и до сих пор ищут.",
    "Клац! Это трубы в кузне остывают, говорю тебе как мастер. Хотя… трубы ведь не мурчат.",
    "Тс-с! Я спускался так глубоко, что усы нагрелись. А стучит ещё глубже. Ровно, как сердце.",
    "Там кто-то маленький. По вечерам все мои цветы наклоняются к земле, будто слушают.",
    "В телескопе есть пустое место, и звёзды вокруг него ждут. Думаю, это стучится новый мир.",
    "Бип! Когда я летел один, я стучал так же: вдруг кто-нибудь отзовётся. Ему просто нужен друг.",
];
/// А это они говорят до первого стука, если спросить ещё раз: когда и где слушать. Кто стучит — ни слова.
const OMENS: [&str; NPCS.len()] = [
    "А вечером прислушайся: из-под земли кто-то стучит. Мы давно гадаем, кто это!",
    "Клац! Как стемнеет, снизу кто-то стучит. И это не я: молот-то вот он!",
    "Тс-с! Вечером не засиживайся в шахте: наверху слышно, как снизу кто-то стучит.",
    "Мяу! По вечерам мои цветы к чему-то прислушиваются. Прислушайся и ты!",
    "Мур! По вечерам кто-то стучит, и не со звёзд, а снизу. Как стемнеет — послушай!",
    "Бип! Каждый вечер снизу идёт сигнал: две короткие, одна длинная. Ответим ему сегодня?",
];
/// Уголёк — тому, кто нашёл его в последней главе кампании: там он мигал тем же сигналом.
const SCOUT_SAVED: &str = "Точка, точка, тире — так я мигал тебе из Снега, помнишь? А этот стучит глубже, чем я спускался. Ровно, как сердце.";
/// А это — тому, кто спускался в шахту под почтой.
const SCOUT_BELOW: &str = "Помнишь тёплую стенку в Снегу? Там он повторял за тобой, стук в стук. А теперь стучит тебе прямо домой!";
const ALL_TOLD: &str = "Шесть котиков — шесть ответов. А кто же прав?";

/// Чья это догадка о стуке, по самим словам: над ними в облачке стоит [картинка](crate::campaign::comic::draw_guess).
pub fn guess_of(words: &str) -> Option<usize> {
    if [SCOUT_SAVED, SCOUT_BELOW].contains(&words) {
        return Some(SCOUT);
    }
    THEORIES.iter().position(|&theory| theory == words)
}

/// Докуда дошла история.
#[derive(Clone, Copy, Debug, Default, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Stage {
    /// Ещё не стучали.
    #[default]
    Quiet,
    /// Стучат и ждут ответа.
    Called,
    /// Ответили, ждём утра.
    Answered,
    /// Под колокольчиком лежит росток, а где его нет — там, где отвечали.
    Gift,
    /// Росток у котика.
    Done,
}

const STAGES: [Stage; 5] = [
    Stage::Quiet,
    Stage::Called,
    Stage::Answered,
    Stage::Gift,
    Stage::Done,
];

/// Что об этом знает один котик и где он видит стук.
#[derive(Clone, Debug, Default, State)]
struct Witness {
    uid: i64,
    /// Чьи версии он слышал: бит — номер жителя.
    heard: i64,
    /// Кого из жителей он уже спрашивал до первого стука и кто успел сказать ему о вечере.
    asked: i64,
    warned: i64,
    /// В какой день у него на глазах снизу впервые ответили лампе. Ноль — ещё нет.
    lamp: i64,
    /// В какой день у него на глазах снизу впервые повторили взрыв. Ноль — ещё нет.
    boom: i64,
    /// Был ли он рядом, когда рвануло: под ним и ответят.
    felt: bool,
    /// Какие фонарики мигают у него в такт колокольчику и где под землёй толкается свет. `None` — этого
    /// стука ему не слышно.
    lanterns: Vec<Vec2>,
    pool: Option<Vec2>,
    /// Где рядом с ним светится земля: там снизу услышат и лапу.
    spot: Option<Cell>,
    /// В какой день ему об этом сказали.
    invited: i64,
}

/// Очередь ответов лампе. Схема зовёт весь вечер по кругу, и отвечают ей всё реже: через 5, 10, 20 секунд.
/// Зов после тишины — от лапы на рычаге, от котика, который вернулся, — слышат сразу.
#[derive(Clone, Copy, Debug, State)]
struct Turns {
    /// Когда звали в последний раз, с какой секунды ответят снова и сколько потом молчать.
    called: f64,
    next: f64,
    pause: f64,
}

impl Default for Turns {
    fn default() -> Self {
        Self {
            called: f64::NEG_INFINITY,
            next: 0.0,
            pause: LAMP_GAP,
        }
    }
}

impl Turns {
    /// Лампа позвала. `true` — ей ответят.
    fn take(&mut self, now: f64) -> bool {
        if (now - self.called).abs() >= LAMP_GAP {
            (self.next, self.pause) = (now, LAMP_GAP);
        }
        self.called = now;
        if now < self.next {
            return false;
        }
        self.next = now + self.pause;
        self.pause *= 2.0;
        true
    }
}

/// Взрывы, на которые снизу ещё не ответили: там ждут, пока отгремит.
#[derive(Clone, Debug, Default, State)]
struct Booms {
    /// Когда рвануло, секунды от первого взрыва. Паузы дольше тишины после динамита укорочены до неё.
    taps: Vec<f64>,
    /// Сколько секунд прошло с последнего и сколько ещё ждать тишины.
    since: f64,
    wait: f64,
    /// Кто поджёг первый, номер игрока.
    by: i64,
}

impl Booms {
    /// Рвануло. Взрыв ложится в ту же фразу, а лишние только продлевают ожидание.
    fn add(&mut self, by: i64, quiet: f64) {
        match self.taps.last() {
            None => (self.taps, self.since, self.by) = (vec![0.0], 0.0, by),
            Some(last) if self.since >= BURST && self.taps.len() < TAPS => {
                self.taps.push(last + self.since.min(HUSHED.0));
                self.since = 0.0;
            }
            _ => {}
        }
        self.wait = self.wait.max(quiet);
    }

    /// Прошёл шаг. Отгремело — вот что повторить.
    fn step(&mut self) -> Option<Self> {
        if self.taps.is_empty() {
            return None;
        }
        self.since += STEP;
        self.wait -= STEP;
        (self.wait <= 0.0).then(|| take(self))
    }
}

/// История одного мира.
#[derive(Clone, Debug, Default, State)]
pub struct Knock {
    pub stage: Stage,
    /// Дни: когда колокольчик в последний раз звонил сам, когда звали словами и когда ответил котик.
    rang: i64,
    pub(super) said: i64,
    pub(super) answered: i64,
    /// Сколько вечеров уже звали словами.
    calls: i64,
    /// Где котик ответил, если колокольчика здесь нет. Утром тут ждёт подарок.
    place: Option<Cell>,
    /// Мир подняли из файла, а на стук ещё не ответили: первый вечер снова зовёт словами.
    is_new_visit: bool,
    /// Кто из жителей рассказал свою версию и чьи версии знает тот, кто вошёл в игру позже остальных.
    told: i64,
    told_before: i64,
    /// Пушок уже сказал, что днём внизу спят, и оттуда на взрыв уже заворчали во сне.
    has_said_day: bool,
    has_grumbled: bool,
    /// Снизу отвечают в первый раз: пока не отзвучало, карточка не торопит дальше.
    is_replying: bool,
    turns: Turns,
    booms: Booms,
    /// Через сколько секунд снова посмотреть, не пора ли звонить.
    wait: f64,
    chime: Option<Chime>,
    /// Удары последнего шага.
    pub strikes: Vec<Hit>,
    witnesses: Vec<Witness>,
    /// Где в шахте [светло](glow) от земли, по которой стучат.
    glows: Vec<Glow>,
    /// Котёнок из нового мира: зовут ли постучать ему, кто постучал и огонёк, который прилетел в ответ.
    hopes: Hopes,
    host: i64,
    wisp: Option<Wisp>,
    /// Кто знаком с миром, у которого уже есть имя.
    named: Named,
}

impl Knock {
    pub(super) fn read(game: &Variant) -> Self {
        let named = Named::read(game);
        let Some(file) = game.get("knock") else {
            return Self {
                named,
                ..Self::default()
            };
        };
        let number = |key| file.int(key, 0).max(0);
        let stage = STAGES[number("state").min(STAGES.len() as i64 - 1) as usize];
        let told = number("told") & ((1 << NPCS.len()) - 1);
        let place = match file.get("place") {
            Some(&Variant::Vector2i([x, y])) => Some(Cell { x, y }),
            _ => None,
        };
        let host = Witness {
            heard: told,
            lamp: number("lamp"),
            boom: number("boom"),
            ..Witness::default()
        };
        Self {
            stage,
            rang: number("rang"),
            said: number("said"),
            answered: number("answered"),
            calls: number("calls"),
            place,
            is_new_visit: stage == Stage::Called,
            told,
            told_before: told,
            witnesses: [host].into(),
            hopes: Hopes {
                times: number("hopes"),
                ..Hopes::default()
            },
            named,
            ..Self::default()
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        self.named.save(game);
        let host = self.witnesses.iter().find(|witness| witness.uid == 0);
        let (lamp, boom) = host.map_or((0, 0), |host| (host.lamp, host.boom));
        if self.stage == Stage::Quiet && self.rang == 0 && lamp == 0 && boom == 0 {
            return game.set_or_drop("knock", None::<Variant>);
        }
        let mut file = Variant::Nil;
        file.set("state", self.stage as i64);
        file.set("rang", self.rang);
        file.set("said", self.said);
        file.set("answered", self.answered);
        file.set("calls", self.calls);
        file.set("told", self.told);
        file.set("lamp", lamp);
        file.set_or_drop("boom", (boom != 0).then_some(boom));
        let place = self.place.map(|Cell { x, y }| Variant::Vector2i([x, y]));
        file.set_or_drop("place", place);
        let hopes = self.hopes.times;
        file.set_or_drop("hopes", (hopes != 0).then_some(hopes));
        game.set("knock", file);
    }

    /// Дома котик ещё не был, и начатая история летит с ним. В новом краю стук ещё раз позовёт словами, а
    /// подарок, который не взяли, ждёт уже здесь: в Мурграде — под колокольчиком.
    pub(super) fn fly_along(self) -> Self {
        let is_called = self.stage == Stage::Called;
        let is_waiting = self.stage == Stage::Gift;
        let witnesses = self.witnesses.into_iter().map(|witness| Witness {
            uid: witness.uid,
            heard: witness.heard,
            lamp: witness.lamp,
            boom: witness.boom,
            ..Witness::default()
        });
        Self {
            stage: if is_waiting {
                Stage::Answered
            } else {
                self.stage
            },
            answered: self.answered,
            calls: self.calls,
            is_new_visit: is_called,
            told: self.told,
            told_before: self.told_before,
            witnesses: witnesses.collect(),
            ..Self::default()
        }
    }

    fn witness(&mut self, uid: i64) -> &mut Witness {
        let known = self.witnesses.iter().position(|witness| witness.uid == uid);
        let i = known.unwrap_or_else(|| {
            self.witnesses.push(Witness {
                uid,
                heard: self.told_before,
                ..Witness::default()
            });
            self.witnesses.len() - 1
        });
        &mut self.witnesses[i]
    }

    /// Колокольчик звенит сам или снизу отвечают: не перебиваем.
    fn is_busy(&self) -> bool {
        self.chime.as_ref().is_some_and(Chime::is_busy)
    }

    /// Котик звонит, а снизу слушают.
    fn listens(&self) -> bool {
        self.chime.as_ref().is_some_and(Chime::listens)
    }

    /// Как ярко мигает звезда: от нуля до единицы. Вспышки огонька — не её.
    pub(super) fn star(&self) -> f64 {
        let chime = self.chime.as_ref();
        chime
            .filter(|chime| !chime.is_for_kitten())
            .map_or(0.0, Chime::star)
    }

    /// Как ярко вспыхнул огонёк котёнка: на каждый удар, который он повторяет.
    fn wisp_light(&self) -> f64 {
        let chime = self.chime.as_ref();
        chime
            .filter(|chime| chime.is_for_kitten())
            .map_or(0.0, Chime::star)
    }

    /// Звучит ли звон: колокольчика или снизу.
    pub(super) fn is_ringing(&self) -> bool {
        self.chime.is_some()
    }

    /// Звучит ли то, на что ждут ответа. Песня колокольчиков после него не в счёт.
    fn is_calling(&self) -> bool {
        self.chime.as_ref().is_some_and(|chime| !chime.sings())
    }

    /// Ударили ли на последнем шаге в колокольчик двора. Когда по земле стучит лапа, он висит тихо, а в чужом
    /// краю его и нет.
    pub fn rings_bell(&self) -> bool {
        let caller = self.chime.as_ref().map(|chime| chime.caller);
        let is_own = |hit: &Hit| hit.rings && hit.bell == 0;
        let is_mute = matches!(caller, Some(Caller::Paw(_) | Caller::Ground | Caller::Deep));
        !is_mute && self.strikes.iter().any(is_own)
    }

    /// Отвечают ли сейчас лапе: новый удар перебил бы ответ.
    pub(super) fn is_answering(&self) -> bool {
        let chime = self.chime.as_ref();
        let chime = chime.filter(|chime| matches!(chime.caller, Caller::Paw(_)));
        chime.is_some_and(Chime::is_busy)
    }

    /// С какой силой сейчас толкаются снизу: от нуля до единицы.
    pub fn push(&self) -> f64 {
        self.chime.as_ref().map_or(0.0, Chime::push)
    }

    /// Снизу стучат, или свет от последнего удара ещё не погас: заслонять это нечем.
    pub fn is_shown(&self) -> bool {
        self.is_busy() || self.push() > 0.0
    }

    /// Какие колокольчики звёзд прозвенели на последнем шаге, от нуля, и каким голосом.
    pub fn star_strikes(&self) -> impl Iterator<Item = (usize, u8)> + '_ {
        let hits = self.strikes.iter().filter(|hit| hit.rings && hit.bell > 0);
        hits.map(|hit| (usize::from(hit.bell) - 1, hit.note))
    }

    /// Рассказал ли свою версию этот житель.
    pub(super) fn has_told(&self, npc: usize) -> bool {
        self.told >> npc & 1 == 1
    }

    /// Снизу отвечают в первый раз: дослушаем.
    pub(super) fn is_first_reply(&self) -> bool {
        self.is_replying && self.chime.is_some()
    }
}

impl GameWorld {
    /// Живёт ли здесь тот, кто стучит. В мастерской, в главе кампании, в нарисованном мире и в «Мире дня»
    /// его нет, на звезде стучат по-своему, а в новом мире все уже вместе.
    pub(super) fn has_saga(&self) -> bool {
        !self.is_drawn()
            && !self.is_story()
            && !self.is_beyond()
            && !self.on_paper
            && self.daily_date().is_none()
    }

    /// Идёт ли здесь начало истории: дома, на лугу. А игру начали в другом краю — то и там, пока котик не
    /// побывал дома. Где сервер возит к соседям, у каждого мира своя история, и она живёт на лугу.
    pub(super) fn has_prologue(&self) -> bool {
        let is_home = self.land.biome == Biome::Meadow;
        self.has_saga() && (is_home || self.longs_home() && !self.flies_out())
    }

    /// Слышно ли здесь стук. Нет двора или Большое дерево разобрали — стучат прямо из-под земли. В Godot без
    /// двора молчат.
    pub(super) fn hears_knock(&self) -> bool {
        self.has_prologue() && (!self.bell_only || self.yard_stands())
    }

    /// Своё на этот вечер колокольчик отзвенел. Где его не слышно, там и ждать нечего.
    pub(super) fn has_bell_sung(&self) -> bool {
        let is_over = self.knock.rang == self.clock.day && !self.knock.is_ringing();
        is_over || !self.hears_knock()
    }

    /// Внизу не спят: сумерки и ночь.
    pub(super) fn is_awake_below(&self) -> bool {
        self.clock.is_dusk() || self.clock.is_night()
    }

    /// Котик в шахте или погиб: колокольчика ему не слышно.
    pub(super) fn is_far_below(&self, hero: &Hero) -> bool {
        let (x, y) = cell_of(hero.position);
        hero.is_dead() || self.is_in_mine(Cell { x, y }, DEEP)
    }

    /// Доходит ли до этого котика стук. Пока под колокольчиком не взяли подарок, он слышен и в шахте: стучат-то ещё глубже.
    /// А дальше это вечерний звон, и в шахте тихо. В Godot тихо там было всегда: кто копал до рассвета, о стуке не
    /// узнавал, и история у него начиналась на день позже.
    pub(super) fn feels_knock(&self, hero: &Hero) -> bool {
        let is_new = !self.bell_only && self.knock.stage < Stage::Done;
        !self.is_far_below(hero) || is_new && !hero.is_dead()
    }

    /// Глубже ли эта клетка стольких под травой, и земля ли над ней. Широкая яма под небом — не шахта: котик срыл холм под
    /// двор и живёт там наверху. В Godot глубину мерили от травы, какой её застали в первый день.
    pub(super) fn is_in_mine(&self, Cell { x, y }: Cell, deep: i32) -> bool {
        let is_buried = |x: &i32| {
            let mut above = (0..y - deep).rev();
            above.any(|y| self.cells.solid(self.cells.tile(*x, y)))
        };
        let around = (x - PIT..=x + PIT).filter(is_buried);
        y - self.land.grass(x) > deep && (self.bell_only || around.count() > PIT as usize)
    }

    /// За компьютером никого. В игре с друзьями этого не узнать, и стук не ждёт.
    pub(super) fn is_abandoned(&self) -> bool {
        self.is_idle && !self.is_open_to_friends()
    }

    // ------------------------------------------------------------------ ВЕЧЕР И УТРО

    /// Сумерки — звонит колокольчик, утро после ответа — под ним росток. Никто не [слышит](Self::feels_knock), у игры
    /// никого или у Радужного ядра ещё поют — стук подождёт: до рассвета постучат, как только услышат.
    pub(super) fn tend_knock(&mut self) {
        self.knock.wait -= STEP;
        if self.knock.wait <= 0.0 {
            self.knock.wait = TICK;
            self.watch_evening();
            self.tend_spots();
            self.tend_glows();
        }
        if let Some(booms) = self.knock.booms.step() {
            self.answer_booms(booms);
        }
        self.step_chime();
        self.tend_wisp();
    }

    fn watch_evening(&mut self) {
        if self.sings_name() {
            return self.watch_named_evening();
        }
        let is_heard = self.cats().any(|hero| self.feels_knock(hero));
        if !self.hears_knock() || !is_heard || self.is_abandoned() {
            return;
        }
        let has_bell = self.yard_stands();
        if self.knock.stage == Stage::Gift && !has_bell {
            self.settle_gift();
        }
        self.hope_for_knock();
        let day = self.clock.day;
        let is_singing = self.is_choral() || self.new_year_at().is_some();
        let knock = &mut self.knock;
        if knock.stage == Stage::Answered && day > knock.answered && !self.clock.is_night() {
            knock.stage = Stage::Gift;
            self.recite_all(if has_bell { WAITS } else { WAITS_HERE });
        } else if knock.rang != day && self.is_awake_below() && !is_singing && !self.is_too_late() {
            self.ring_itself();
        }
    }

    /// На стук ещё не ответили, а вот-вот рассвет: внизу заснут раньше, чем котик добежит. Стук подождёт до вечера.
    /// В Godot стучат и перед самым рассветом.
    fn is_too_late(&self) -> bool {
        self.knock.stage <= Stage::Called && !self.bell_only && self.clock.until_dawn() < LATE
    }

    /// Звонит ли колокольчик двора и для этого котика. Нет — ему стучат прямо под лапами, и слова у него свои. В
    /// Godot колокольчик зовёт всех одинаково.
    fn hears_bell(&self, hero: &Hero) -> bool {
        let is_near = hero.position.distance_to(yard::bell_center(self.land.camp)) <= HEARING;
        self.bell_only || is_near && self.yard_stands() && !self.is_far_below(hero)
    }

    /// Сказать каждому котику своё: первые слова — тому, кто слышит колокольчик, вторые — остальным.
    fn tell_by_ear(&mut self, [by_bell, away]: [&str; 2]) {
        for who in 0..self.players() {
            let words = if self.hears_bell(self.cat(who)) {
                // Колокольчик фонарщика котик принёс сам.
                let is_own = self.as_cat(who, |world| world.has_passed(Chapter::Mine));
                if by_bell == FIRST && is_own {
                    FIRST_OWN
                } else {
                    by_bell
                }
            } else {
                away
            };
            if !words.is_empty() {
                self.recite_one(self.uid_of(who), words);
            }
        }
    }

    /// Подарку нужна свободная клетка на твёрдой земле. Там, где отвечали, теперь постройка или яма — он ждёт
    /// рядом, а нет места и там — у лагеря.
    fn settle_gift(&mut self) {
        let old = self.knock.place;
        if old.is_none_or(|cell| !self.takes_knock(cell)) {
            let near = old.and_then(|Cell { x, y }| self.knock_place(center((x, y))));
            self.knock.place = near.or_else(|| self.knock_place(self.spawn)).or(old);
        }
    }

    /// Пока не ответили, колокольчик ещё и зовёт словами, но не больше [`CALLS`] вечеров — и ещё один после
    /// каждой загрузки: пока не играли, забылось, что это звенит.
    fn ring_itself(&mut self) {
        let has_bell = self.yard_stands();
        let call = |is_soft| {
            let mut chime = Chime::call(is_soft);
            if !has_bell {
                chime.caller = Caller::Ground;
            }
            chime
        };
        let knock = &mut self.knock;
        knock.rang = self.clock.day;
        if knock.stage > Stage::Called {
            // История котёнка рассказана — теперь стучат звёзды, и звенит им колокольчик. А обещал котёнок отозваться или
            // зовёт хор у озера — это их вечер, и звезда подождёт до завтра.
            return if self.hopes_for_knock() {
                if has_bell {
                    self.start_chime(Chime::greeting());
                }
            } else if has_bell && self.hears_stars() && !self.is_choir_evening() {
                self.ring_from_afar();
            } else {
                self.start_chime(call(true));
            };
        }
        knock.stage = Stage::Called;
        let is_spoken = take(&mut knock.is_new_visit) || knock.calls < CALLS;
        if is_spoken {
            knock.calls = (knock.calls + 1).min(CALLS);
            knock.said = self.clock.day;
        }
        let is_first = knock.calls == 1;
        let words = if is_first {
            [FIRST, FIRST_HERE]
        } else {
            [AGAIN, AGAIN_HERE]
        };
        self.start_chime(call(false));
        if is_spoken {
            if is_first {
                self.jot_all(Memo::Story(StoryStep::Knock));
            }
            self.tell_by_ear(words);
            self.quote_neighbour(NEIGHBOUR_CALLS, "");
        }
    }

    /// Крыльцо Пушка высоко над колокольчиком, и облачко с земли легко не заметить: слова идут ещё и строкой. Кто от двора
    /// далеко, соседа не слышит: ему то же самое говорят словами `away`.
    pub(super) fn quote_neighbour(&mut self, words: &str, away: &str) {
        let quote = if yard::visible(self) {
            self.neighbour.speak(words.into(), None);
            yard::note(words)
        } else {
            String::new()
        };
        self.tell_by_ear([&quote, away]);
    }

    // ------------------------------------------------------------------ ЛАПОЙ ПО ЗЕМЛЕ

    /// Ждут ли стука: котёнок снизу, звезда или он же — из нового мира.
    fn awaits_answer(&self) -> bool {
        self.knock.stage == Stage::Called || self.star_calls() || self.hopes_for_knock()
    }

    /// Далеко от двора стучат прямо под котиком — значит, и лапу там услышат. Пока снизу ждут ответа, земля
    /// рядом с ним светится, а ответил — место остаётся до рассвета: повторят любой ритм. Со звездой так же.
    fn tend_spots(&mut self) {
        let (knock, day) = (&self.knock, self.clock.day);
        let is_met =
            knock.stage == Stage::Answered || self.star_answered() || knock.hopes.day == day;
        let is_open = (self.awaits_answer() || is_met) && knock.rang == day;
        if !is_open || self.bell_only || !self.hears_knock() || !self.is_awake_below() {
            let witnesses = self.knock.witnesses.iter_mut();
            return witnesses.for_each(|witness| witness.spot = None);
        }
        // Словами зовут в те же вечера, что и колокольчик, один раз и когда зов отзвучал.
        let (said, words) = if self.hopes_for_knock() {
            (day, reply::INVITES)
        } else if self.star_calls() {
            (self.afar.said, afar::INVITES)
        } else {
            (self.knock.said, INVITES)
        };
        let calls = self.awaits_answer() && said == day && !self.knock.is_calling();
        for who in 0..self.players() {
            let uid = self.uid_of(who);
            let old = self.knock.witness(uid).spot;
            let spot = self.spot_beside(self.cat(who), old);
            let witness = self.knock.witness(uid);
            witness.spot = spot;
            if calls && spot.is_some() && replace(&mut witness.invited, day) != day {
                self.recite_one(uid, words);
            }
        }
    }

    /// Где светиться земле у этого котика. `old` — где она светится сейчас: туда он и вернётся, если отошёл
    /// недалеко. А поднялся из шахты, не ответив, — в яму его обратно не зовут.
    fn spot_beside(&self, hero: &Hero, old: Option<Cell>) -> Option<Cell> {
        let at = hero.position;
        let is_left =
            |spot| self.awaits_answer() && self.is_in_mine(spot, DEEP) && !self.is_far_below(hero);
        let old = old.filter(|&spot| self.takes_knock(spot) && !is_left(spot));
        let is_beside = |Cell { x, y }: Cell| at.distance_to(center((x, y))) < HEARING;
        let stays = !self.awaits_answer() || hero.indoors || !self.feels_knock(hero);
        if stays || old.is_some_and(is_beside) {
            return old;
        }
        // Здесь слышно колокольчик: отвечают ему.
        if self.hears_bell(hero) {
            return None;
        }
        self.knock_place(at).or(old)
    }

    /// Свободная клетка на земле под этой точкой, а если там что-то стоит — чуть в стороне.
    fn knock_place(&self, at: Vec2) -> Option<Cell> {
        let (x, top) = cell_of(at);
        let is_floor = |y: &i32| self.cells.solid(self.cells.tile(x, y + 1));
        let y = (top..top + AROUND.1).find(is_floor)?;
        let cells = [0, 1, -1, 2, -2, 3, -3].map(|right| Cell { x: x + right, y });
        cells.into_iter().find(|&cell| self.takes_knock(cell))
    }

    /// Можно ли постучать по земле в этой клетке: в ней ничего не стоит и не растёт, под ней твердь, а рядом нет двери.
    fn takes_knock(&self, cell: Cell) -> bool {
        let Cell { x, y } = cell;
        self.is_free(cell, (0, 0))
            && self.cells.solid(self.cells.tile(x, y + 1))
            && !self.is_shaded(cell)
            && !self.is_by_door(cell, DOORSTEP)
    }

    /// Стоит ли в этой клетке то, что не постройка и не блок: дерево, куст, указатель, терминал. За ними не разглядеть
    /// ни света на земле, ни ростка, а клавиша E занята.
    pub(super) fn is_shaded(&self, cell: Cell) -> bool {
        let mut plants = self.plants.iter().filter(|plant| plant.alive);
        let mut terminals = self.land.terminals.iter();
        // Дерево записано клеткой земли, на которой стоит.
        plants.any(|plant| plant.stands() == (cell.x, cell.y + 1))
            || self.land.signs.iter().any(|sign| sign.cell == cell)
            || terminals.any(|terminal| terminal.cell == cell)
    }

    /// Где светится земля у котика, чей ход: здесь можно постучать в ответ лапой или взять подарок.
    pub fn knock_spot(&self) -> Option<Cell> {
        if self.is_story() {
            return self.wall_spot();
        } else if self.sings_name() {
            return self.name_spot();
        }
        if let Some(gift) = self.gift_place() {
            return Some(gift);
        }
        let mut witnesses = self.knock.witnesses.iter();
        let own = witnesses.find(|witness| witness.uid == self.uid)?;
        let spot = own.spot.filter(|_| self.has_prologue())?;
        self.takes_knock(spot).then_some(spot)
    }

    /// Где подарок ждёт, если колокольчика здесь нет.
    pub(super) fn gift_place(&self) -> Option<Cell> {
        let waits = self.knock.stage == Stage::Gift && !self.bell_only && self.has_prologue();
        self.knock.place.filter(|_| waits && !self.yard_stands())
    }

    /// Точка на земле, от которой идёт этот свет.
    pub(super) fn knock_floor(&self) -> Option<Vec2> {
        let Cell { x, y } = self.knock_spot()?;
        Some(center((x, y)).offset(0.0, 8.0))
    }

    /// E там, где светится земля. Дальше всё как с колокольчиком: снизу слушают, повторяют и подписываются.
    pub(super) fn knock_here(&mut self) {
        if self.is_story() {
            return self.tap_wall();
        } else if self.sings_name() {
            return self.knock_on_name();
        }
        let spot = self.knock_spot().filter(|_| !self.knock.is_busy());
        let Some(Cell { x, y }) = spot else {
            return;
        };
        if self.gift_place().is_some() {
            return self.take_light();
        }
        let caller = Caller::Paw(center((x, y)));
        if self.star_calls() && !self.owes_reply() {
            return self.answer_star(caller);
        }
        let is_first = self.knock.stage == Stage::Called;
        if is_first {
            self.note_answer();
        }
        self.strike_back(caller, is_first);
    }

    /// Что сделает E там, где светится земля.
    pub fn spot_hint(&self) -> &'static str {
        match self.knock.stage {
            _ if self.knock.is_busy() => HUSH,
            _ if self.gift_place().is_some() => "[E] — взять подарок снизу",
            _ if self.knock.listens() => MORE,
            _ if self.is_story() => "[E] — постучать по стенке",
            _ if self.sings_name() => "[E] — постучать: мир отзовётся",
            _ if self.owes_reply() => "[E] — постучать котёнку",
            _ if self.awaits_answer() => "[E] — постучать в ответ",
            _ if self.kitten_hears() => "[E] — постучать: котёнок отзовётся",
            _ => "[E] — постучать: снизу повторят",
        }
    }

    // ------------------------------------------------------------------ КОЛОКОЛЬЧИК

    /// E у колокольчика двора. Снизу стучат или ждёт подарок — нажатие забирает история, а обычный звон
    /// будит Пушка.
    pub(super) fn touch_bell(&mut self) -> Option<Reply> {
        if self.has_prologue() && self.knock.stage > Stage::Quiet {
            if self.knock.is_busy() {
                return None;
            }
            match self.knock.stage {
                _ if self.star_bell_waits() => {
                    self.hang_bell();
                    return None;
                }
                _ if self.owes_reply() => {
                    self.ring_back(false);
                    return None;
                }
                _ if self.star_calls() && self.is_awake_below() => {
                    self.neighbour.rings += 1;
                    self.answer_star(Caller::Bell);
                    return None;
                }
                // Звёздам отвечали здесь — и друга, который звонит в рупор, слышно отсюда же.
                _ if self.horn_calls() => {
                    self.neighbour.rings += 1;
                    self.hear(Sound::GondolaBell, -6.0, 1.05..=1.2);
                    self.answer_horn();
                    return None;
                }
                Stage::Gift => {
                    self.take_light();
                    return None;
                }
                Stage::Called => {
                    self.note_answer();
                    self.ring_back(true);
                    return None;
                }
                // Вечером и ночью снизу повторяют любой ритм.
                _ if self.knock.listens() || self.is_awake_below() => {
                    self.ring_back(false);
                    return None;
                }
                _ if !replace(&mut self.knock.has_said_day, true) => {
                    self.wait_for_evening();
                    return Some(Reply::Rang(false));
                }
                _ => {}
            }
        }
        self.hear(Sound::GondolaBell, -6.0, 1.05..=1.2);
        Some(Reply::Rang(self.neighbour.ring(true)))
    }

    /// Котик ответил на стук. Это помнит хроника.
    fn note_answer(&mut self) {
        if !self.bell_only && !self.yard_stands() {
            let at = self.hero.position;
            self.knock.place = self.knock_spot().or_else(|| self.knock_place(at));
        }
        self.knock.stage = Stage::Answered;
        let nick = self.sower.nick.clone();
        self.note("knock", &nick, 1);
        self.jot(Memo::Story(StoryStep::Answer));
    }

    /// Удар в колокольчик.
    fn ring_back(&mut self, is_first: bool) {
        self.neighbour.rings += 1;
        self.strike_back(Caller::Bell, is_first);
    }

    /// Удар котика: первый начинает фразу, остальные ложатся в неё. На первый ответ (`is_first`) снизу стучат
    /// ещё и по-своему.
    fn strike_back(&mut self, caller: Caller, is_first: bool) {
        let phrase = if is_first {
            Chime::phrase(true)
        } else if self.kitten_hears() {
            self.phrase_for_kitten()
        } else {
            Chime::phrase_for(self.knock_listener(), Vec::new())
        };
        if self.strike(caller, phrase) && is_first {
            self.await_reply();
        }
    }

    /// Удар ложится в фразу, которую слушают, а если её нет — начинает `phrase`. `true` — начал.
    pub(super) fn strike(&mut self, caller: Caller, mut phrase: Chime) -> bool {
        if let Some(chime) = self.knock.chime.as_mut().filter(|chime| chime.listens()) {
            chime.tap();
            return false;
        }
        phrase.caller = caller;
        self.start_chime(phrase);
        true
    }

    fn await_reply(&mut self) {
        self.knock.answered = self.clock.day;
        self.knock.is_replying = true;
    }

    /// Днём внизу спят. Пушок говорит об этом один раз тому, кто звонил.
    fn wait_for_evening(&mut self) {
        self.neighbour.rings += 1;
        self.hear(Sound::GondolaBell, -6.0, 1.0);
        if yard::visible(self) {
            self.neighbour.speak(NEIGHBOUR_WAITS.into(), None);
            self.recite(yard::note(NEIGHBOUR_WAITS));
        }
    }

    /// Подарок берёт один котик, а росток получает каждый, кто сейчас в игре.
    fn take_light(&mut self) {
        self.knock.stage = Stage::Done;
        self.knock.place = None;
        self.jot(Memo::Story(StoryStep::Gift));
        let nick = self.shown_nick();
        // Дальше история идёт дома: там стучат громче.
        let is_away = self.longs_home() && !self.is_alone();
        self.recite(if is_away { TAKEN_HERE } else { TAKEN });
        self.recite_friends(&format!(
            "{nick} раздаёт подарки снизу: росток света каждому!"
        ));
        // Рюкзак бывает полон до глубины, а росток сажают сразу: он ложится прямо в лапу. В Godot — куда придётся.
        self.each_cat(|world| {
            world.hand_over(Stack::new(Item::LIGHT_BUD, 1));
            if !world.bell_only {
                world.bag.grab(Item::LIGHT_BUD);
            }
        });
        self.hear(Sound::Pickup, -4.0, 1.4);
    }

    /// На подаренный росток впервые упал луч: пока в мире не раскрылся первый цветок, хозяину говорят, что всё верно и
    /// чего ждать дальше. В Godot росток тянется молча.
    pub(super) fn greet_sprout(&mut self, i: usize) {
        let is_gift = self.knock.stage == Stage::Done && self.has_saga();
        if self.bell_only || !is_gift || self.has_bloomed() {
            return;
        }
        let owner = self.owner(i).unwrap_or(self.uid);
        self.recite_one(owner, SPROUTS);
        self.hear_at(self.buildings[i].cell, Sound::Pickup, -10.0, 1.2);
    }

    /// История ждёт лапу: на стук ещё не ответили, звучит первый ответ или под колокольчиком подарок. Тогда E
    /// у него — ему, что бы ни стояло рядом, а там, где светится земля, — ей, если остальное дальше.
    pub fn knock_waits(&self) -> bool {
        if self.is_story() {
            return self.wall_at_hand().is_some();
        } else if self.sings_name() {
            return self.is_singing_hour() && !self.heard_name(self.uid);
        }
        let is_open = matches!(self.knock.stage, Stage::Called | Stage::Gift);
        let is_star = self.star_calls() && self.is_awake_below()
            || self.star_bell_waits()
            || self.is_star_replying()
            || self.horn_calls()
            || self.hopes_for_knock();
        self.has_prologue() && (is_open || is_star || self.knock.is_first_reply())
    }

    /// Что сделает E у колокольчика. `None` — обычный звон.
    pub fn bell_hint(&self) -> Option<&'static str> {
        if !self.has_prologue() {
            return None;
        }
        Some(match self.knock.stage {
            _ if self.knock.is_busy() => HUSH,
            _ if self.knock.listens() => MORE,
            _ if self.star_bell_waits() => "[E] — повесить колокольчик звезды",
            _ if self.owes_reply() => "[E] — постучать котёнку",
            _ if self.star_calls() && self.is_awake_below() => "[E] — ответить звезде",
            _ if self.horn_calls() => "[E] — ответить другу",
            Stage::Called => "[E] — ответить на стук",
            Stage::Gift => "[E] — взять подарок снизу",
            Stage::Answered | Stage::Done if self.is_awake_below() => {
                if self.kitten_hears() {
                    "[E] — позвонить: котёнок отзовётся"
                } else {
                    "[E] — позвонить: снизу повторят"
                }
            }
            _ => return None,
        })
    }

    /// Лежит ли здесь подарок снизу.
    pub fn has_knock_gift(&self) -> bool {
        self.knock_gift().is_some()
    }

    /// Точка на земле слева от подарка: во дворе он лежит под колокольчиком, а без двора — там, где отвечали.
    pub fn knock_gift(&self) -> Option<Vec2> {
        if self.knock.stage != Stage::Gift || !self.has_prologue() {
            None
        } else if self.yard_stands() {
            Some(yard::bell_pos(self.land.camp))
        } else {
            let Cell { x, y } = self.gift_place()?;
            Some(center((x, y)).offset(-6.0, 0.5 * TILE))
        }
    }

    // ------------------------------------------------------------------ ЗВОН

    /// Начать новый звон. Прежний, если ещё звучит, договаривает сразу: слова после него не теряются.
    pub(super) fn start_chime(&mut self, chime: Chime) {
        if let Some(old) = self.knock.chime.take() {
            self.finish_chime(&old);
        }
        let camp = self.land.camp;
        let bell = yard::bell_center(camp);
        // Лампе и лапе отвечают прямо под ними, и видят это все одинаково. Под лапой в такт мигает земля.
        let below = match chime.caller {
            Caller::Bell | Caller::Ground | Caller::Boom | Caller::Deep => None,
            Caller::Lamp(at) => Some((Vec::new(), self.floor_under(at, UNDER))),
            // Мешок уже у самой травы: там и светло.
            Caller::Parcel(at) => Some((Vec::new(), self.floor_under(at, 1))),
            Caller::Paw(at) => {
                let wall = self.mine_source(at);
                let pool = wall.unwrap_or_else(|| self.floor_under(at, UNDER));
                Some((vec![at], pool))
            }
        };
        // Зов слышит и тот, кто живёт далеко от двора: стучат прямо под ним. А где двора нет — под каждым.
        let is_call = !chime.is_soft && !chime.listens();
        let is_bare = matches!(chime.caller, Caller::Ground | Caller::Deep);
        for who in 0..self.players() {
            let at = self.cat(who).position;
            let uid = self.uid_of(who);
            // Взрыву отвечают прямо под теми, кто был рядом: на его месте теперь воронка.
            if chime.caller == Caller::Boom {
                let pool = self.floor_under(at, UNDER);
                let witness = self.knock.witness(uid);
                witness.lanterns.clear();
                witness.pool = witness.felt.then_some(pool);
                continue;
            }
            let (lanterns, pool) = if let Some(below) = &below {
                below.clone()
            } else if is_bare || is_call && !self.is_by_bell(self.cat(who), bell) {
                let (x, y) = cell_of(at);
                let (wide, tall) = AROUND;
                let around = Area {
                    x: x - wide,
                    y: y - tall,
                    w: 2 * wide,
                    h: 2 * tall,
                };
                let source = self.mine_source(at);
                let pool = source.unwrap_or_else(|| self.floor_under(at, UNDER));
                (self.lanterns(around), pool)
            } else {
                let pool = center((camp.x, camp.y + UNDER));
                (self.lanterns(worldgen::yard::area(camp)), pool)
            };
            let witness = self.knock.witness(uid);
            (witness.lanterns, witness.pool) = (lanterns, Some(pool));
        }
        self.knock.chime = Some(chime);
    }

    /// Рядом ли с колокольчиком этот котик. Из шахты под ним — нет: там стучат прямо под лапами.
    fn is_by_bell(&self, hero: &Hero, bell: Vec2) -> bool {
        let is_deep = !self.bell_only && !hero.is_dead() && self.is_far_below(hero);
        hero.position.distance_to(bell) <= HEARING && !is_deep
    }

    /// Середины фонариков и гирлянд. Снятый фонарик не мигает.
    pub(super) fn lanterns(&self, Area { x, y, w, h }: Area) -> Vec<Vec2> {
        let cells = (y..y + h).flat_map(|y| (x..x + w).map(move |x| (x, y)));
        let lit = cells.filter(|&(x, y)| {
            let tile = Tile(self.cells.tile(x, y));
            matches!(tile, Tile::GARLAND | Tile::LIGHT_CRYSTAL)
        });
        lit.map(center).collect()
    }

    /// Где под землёй толкнётся свет для того, кто в этой точке: на столько клеток ниже ближней тверди, хоть он
    /// на башне.
    fn floor_under(&self, at: Vec2, depth: i32) -> Vec2 {
        let (x, top) = cell_of(at);
        let is_solid = |y: &i32| self.cells.solid(self.cells.tile(x, y + 1));
        let y = (top..top + AROUND.1).find(is_solid);
        center((x, y.unwrap_or(top + AROUND.1) + depth))
    }

    /// Последняя глава кампании пройдена, и на сигнал маяка отвечают снизу. Чем выше площадка, тем ближе к
    /// снегу свет: из глубины он ушёл бы за край кадра.
    pub fn glow_below(&self) -> Vec2 {
        let (x, y) = cell_of(self.hero.position);
        let ground = self.land.grass(x) - 1;
        let depth = (UNDER - (ground - y).max(0)).max(1);
        self.floor_under(center((x, y.max(ground))), depth)
    }

    fn step_chime(&mut self) {
        self.knock.strikes.clear();
        let Some(chime) = &mut self.knock.chime else {
            return;
        };
        let (is_soft, caller) = (chime.is_soft, chime.caller);
        let (strikes, is_over) = chime.step(STEP);
        for &hit in &strikes {
            self.hear_strike(hit, is_soft, caller);
        }
        self.knock.strikes = strikes;
        if let Some(chime) = self.knock.chime.take_if(|_| is_over) {
            self.finish_chime(&chime);
        }
    }

    /// Удар слышно с места, а колокольчик далеко — глухо и ниоткуда. Тихий издалека не слышен. Лапу слышит
    /// только тот, кто рядом. А где колокольчика нет, звенеть нечему: слышно только стук под лапами.
    fn hear_strike(&mut self, hit: Hit, is_soft: bool, caller: Caller) {
        let bell = yard::bell_center(self.land.camp);
        let bell = self.star_bell_at(hit.bell).unwrap_or(bell);
        let quiet = if is_soft { 7.0 } else { 0.0 };
        let (wisp, own_voice) = self.wisp_voice();
        self.each_cat(|world| {
            let is_near = |at: Vec2| world.hero.position.distance_to(at) <= HEARING;
            let pool = world.knock.witnesses.iter();
            let pool = pool.filter(|witness| witness.uid == world.uid);
            let pool = pool
                .filter_map(|witness| witness.pool)
                .find(|&at| is_near(at));
            let is_bell_near = world.is_by_bell(&world.hero, bell);
            if let Some(Caller::Paw(at)) = hit.rings.then_some(caller) {
                if is_near(at) {
                    world.overhear(at, Sound::KnockDeep, PAT.0, PAT.1);
                }
            } else if hit.rings && !matches!(caller, Caller::Ground | Caller::Deep) {
                let sound = if hit.is_long {
                    Sound::KnockDong
                } else {
                    Sound::KnockDing
                };
                let voice = hit.voice();
                if is_bell_near {
                    world.overhear(bell, sound, -5.0 - quiet, voice);
                } else if !is_soft {
                    world.ear.hear(sound, -17.0, voice);
                }
            } else if let Some(at) = wisp.filter(|_| hit.shines) {
                world.overhear(at, Sound::KnockDing, -8.0, own_voice);
            } else if hit.shines && !world.is_far_below(&world.hero) {
                // Звезда отвечает тоненько и ниоткуда: до неё далеко.
                world.ear.hear(Sound::KnockDing, -13.0, 2.0 * hit.voice());
            }
            if let Some(pool) = pool.filter(|_| hit.knocks) {
                let sound = if hit.is_long {
                    Sound::KnockPurr
                } else {
                    Sound::KnockDeep
                };
                world.overhear(pool, sound, -1.0 - quiet, 1.0);
                // Мир поёт своё имя: у каждого слога своя нота.
                if hit.note != 0 && !hit.shines {
                    let bell = if hit.is_long {
                        Sound::KnockDong
                    } else {
                        Sound::KnockDing
                    };
                    world.overhear(pool, bell, -6.0 - quiet, hit.voice());
                }
            }
        });
    }

    /// Отзвучало. Отвечали лампе или взрыву — кто был рядом, один раз читает, что это было. Первый ответ слышат
    /// все, и Пушок посылает к дневнику или в Мурград.
    fn finish_chime(&mut self, chime: &Chime) {
        let (caller, is_soft) = (chime.caller, chime.is_soft);
        if chime.is_for_kitten() {
            self.speak_wisp();
        }
        if let Caller::Lamp(lamp) = caller {
            let day = self.clock.day;
            self.each_cat(|world| {
                let is_near = world.hero.position.distance_to(lamp) < LAMP_NEAR;
                let uid = world.uid;
                let witness = world.knock.witness(uid);
                if is_near && witness.lamp == 0 {
                    witness.lamp = day;
                    world.recite(LAMP_SEEN);
                    world.jot(Memo::Story(StoryStep::Lamp));
                }
            });
        }
        if caller == Caller::Boom {
            self.each_cat(|world| world.recognize_boom(is_soft));
        }
        if matches!(caller, Caller::Paw(_)) {
            self.hear_wall();
            self.finish_name(caller);
        }
        self.finish_star();
        if take(&mut self.knock.is_replying) {
            match caller {
                Caller::Lamp(_) | Caller::Deep | Caller::Parcel(_) => {}
                Caller::Boom => self.recite_all(BOOM_REPLIED),
                Caller::Bell | Caller::Ground | Caller::Paw(_) => self.recite_all(REPLIED),
            }
            let is_diary_near = self.diary_terminal().is_some();
            let (quote, away) = if is_diary_near {
                (NEIGHBOUR_READS, READS)
            } else {
                (NEIGHBOUR_HEARS, ASKS)
            };
            self.quote_neighbour(quote, away);
        }
    }

    /// Свет стука у котика, чей ход.
    pub fn draw_knock(&self, canvas: &mut Canvas, is_calm: bool) {
        let mut witnesses = self.knock.witnesses.iter();
        let own = witnesses.find(|witness| witness.uid == self.uid);
        let seen = own.and_then(|own| Some((&own.lanterns, own.pool?)));
        if let Some((chime, (lanterns, pool))) = self.knock.chime.as_ref().zip(seen) {
            chime.draw(canvas, lanterns, pool, is_calm);
        }
    }

    /// Место, где в ответ стучат лапой, у котика, чей ход. Пока стук звучит и когда на него уже ответили, свет
    /// не толкается, а горит ровно.
    pub fn draw_knock_spot(&self, canvas: &mut Canvas, is_calm: bool) {
        if let Some(floor) = self.knock_floor() {
            let waits = if self.sings_name() {
                !self.heard_name(self.uid)
            } else {
                self.knock.stage == Stage::Called
            };
            let calls = waits && !self.knock.is_ringing();
            draw_spot(canvas, floor, self.clock.seconds, is_calm || !calls);
        }
    }

    // ------------------------------------------------------------------ ОТВЕТ ЛАМПЕ

    /// Такт логики: не сложился ли свет ламп в позывной.
    pub(super) fn watch_lamps(&mut self) {
        let mut called = Vec::new();
        for i in 0..self.buildings.len() {
            let building = &mut self.buildings[i];
            let Work::Lamp(color, _, blinks) = &mut building.work else {
                continue;
            };
            if blinks.hear(*color != 0) {
                called.push(building.cell);
            }
            if blinks.is_fresh() {
                self.credit_deed(i);
            }
        }
        for Cell { x, y } in called {
            self.answer_lamp(center((x, y)));
        }
    }

    /// Лампа в этой точке мигнула позывным: вечером и ночью снизу отвечают и ей. Дома так можно ответить и
    /// на первый стук — вместо колокольчика. Пока у Радужного ядра поют, внизу слушают песню.
    fn answer_lamp(&mut self, at: Vec2) {
        let is_quiet = self.knock.chime.is_none() && !self.is_choral();
        if !is_quiet || self.is_abandoned() || !self.is_awake_below() || !self.sees_lamps() {
            return;
        }
        let is_near = |hero: &Hero| !hero.is_dead() && hero.position.distance_to(at) < LAMP_NEAR;
        let Some(who) = self.cat_near(at, is_near) else {
            return;
        };
        if !self.knock.turns.take(self.clock.seconds) {
            return;
        }
        if self.knock.stage == Stage::Called && self.has_prologue() {
            self.as_cat(who, Self::note_answer);
        }
        self.start_chime(Chime::below(at));
        if self.knock.stage == Stage::Answered && self.knock.answered == 0 {
            self.await_reply();
        }
    }

    /// Снизу видят лампы, а котику, чей ход, ещё ни разу не ответили лампе, и стук не ждёт колокольчика
    /// (`lamp_waits`): советник тетради зовёт мигнуть своей.
    pub(in crate::world) fn lamp_waits(&self) -> bool {
        let mut witnesses = self.knock.witnesses.iter();
        let lamp = witnesses.find(|witness| witness.uid == self.uid);
        let is_new = lamp.is_none_or(|witness| witness.lamp == 0);
        is_new && self.knock.stage != Stage::Called && self.sees_lamps()
    }

    /// Видят ли снизу лампы: дома — с первого стука, а в чужом краю — когда котик прочёл хоть кусочек его
    /// письма. Фонарщик пишет из Снега, что на его маяк ответили «из-под снега».
    fn sees_lamps(&self) -> bool {
        if self.has_prologue() {
            return self.knock.stage >= Stage::Called;
        }
        let letter = self.letter_land().filter(|_| self.has_saga());
        letter.is_some_and(|land| self.diary.parts(land) > 0)
    }

    // ------------------------------------------------------------------ ОТВЕТ НА ВЗРЫВ

    /// Рвануло, и волну слышно на `reach` точек вокруг. Кто поджёг — `by`. Слышат ли это снизу, решит тишина.
    pub(super) fn hear_boom(&mut self, at: Vec2, reach: f64, is_atomic: bool, by: i64) {
        if self.bell_only || !self.sees_lamps() {
            return;
        }
        let goes_on = !self.knock.booms.taps.is_empty();
        for who in 0..self.players() {
            let is_near = self.cat(who).position.distance_to(at) < reach.max(LAMP_NEAR);
            let uid = self.uid_of(who);
            let witness = self.knock.witness(uid);
            witness.felt = is_near || goes_on && witness.felt;
        }
        let quiet = if is_atomic { HUSHED.1 } else { HUSHED.0 };
        self.knock.booms.add(by, quiet);
    }

    /// Отгремело. Вечером и ночью снизу повторяют взрывы, а дома так можно ответить и на первый стук. Днём там
    /// спят: один раз за вход заворчат во сне, пока котик не услышал ответа. Занято — звонят, поют у Радужного
    /// ядра — ждать не станут: рванёт ещё раз — отзовутся.
    fn answer_booms(&mut self, booms: Booms) {
        let is_quiet = self.knock.chime.is_none() && !self.is_choral();
        if !is_quiet || self.is_abandoned() {
            return;
        }
        let hears = |who: &usize| {
            let mut witnesses = self.knock.witnesses.iter();
            let own = witnesses.find(|witness| witness.uid == self.uid_of(*who));
            own.is_some_and(|own| own.felt) && !self.cat(*who).is_dead()
        };
        let lighter = self.seat_of(booms.by).filter(hears);
        let Some(who) = lighter.or_else(|| (0..self.players()).find(hears)) else {
            return;
        };
        if !self.is_awake_below() {
            let uid = self.uid_of(who);
            let is_new = self.knock.witness(uid).boom == 0;
            if is_new && !replace(&mut self.knock.has_grumbled, true) {
                let mut grumble = Chime::boom(vec![0.0], Listener::Below, Vec::new());
                grumble.is_soft = true;
                self.start_chime(grumble);
            }
            return;
        }
        let is_first = self.knock.stage == Stage::Called && self.has_prologue();
        let sign = if is_first { CALL.to_vec() } else { Vec::new() };
        if is_first {
            self.as_cat(who, Self::note_answer);
        }
        self.start_chime(Chime::boom(booms.taps, self.knock_listener(), sign));
        if is_first {
            self.await_reply();
        }
    }

    /// Котик, чей ход, дослушал ответ на взрыв или, если стучали тихо, ворчание во сне. Словами — в первый раз.
    fn recognize_boom(&mut self, is_grumble: bool) {
        let (uid, day) = (self.uid, self.clock.day);
        let witness = self.knock.witness(uid);
        if witness.pool.is_none() || witness.boom != 0 {
            return;
        }
        if is_grumble {
            return self.recite(BOOM_BY_DAY);
        }
        witness.boom = day;
        self.jot(Memo::Story(StoryStep::Boom));
        // Первый ответ на стук расскажут всем.
        if !self.knock.is_replying {
            self.recite(BOOM_HEARD);
        }
    }

    // ------------------------------------------------------------------ ДНЕВНИК И ВЕРСИИ

    /// Терминал лагеря, где про этот стук написано, пока его не прочли: над ним висит конверт, и к нему
    /// ведёт карточка.
    pub fn diary_terminal(&self) -> Option<Cell> {
        let is_called = self.knock.stage >= Stage::Called && self.hears_knock();
        if !is_called || self.diary.has(DIARY) {
            return None;
        }
        let Page::Chapter(number) = DIARY else {
            return None;
        };
        let mut terminals = self.land.terminals.iter();
        let terminal = terminals.find(|terminal| terminal.chapter == Some(number))?;
        Some(terminal.cell)
    }

    /// «Звоночки» прочли, а глав в журнале ещё не все: каждый непрочитанный терминал дома отдаст новую.
    pub fn diary_goes_on(&self) -> bool {
        let chapters = self.diary.pages();
        let read = chapters.filter(|page| matches!(page, Page::Chapter(_)));
        self.knock.stage >= Stage::Called
            && self.has_prologue()
            && self.diary.has(DIARY)
            && read.count() < usize::from(CHAPTERS)
    }

    /// Версия этого жителя, кто стучит: от каждого по разу. С друзьями счёт общий, а послушать может каждый.
    /// `None` — разговор идёт как обычно. Принёс, что просили, — сначала задание.
    pub(super) fn guess(&mut self, npc: usize) -> Option<&'static str> {
        if self.knock.stage < Stage::Called || !self.has_prologue() {
            return None;
        }
        let (uid, bit) = (self.uid, 1 << npc);
        let own = self.knock.witness(uid).heard;
        let heard = if self.is_open_to_friends() {
            own
        } else {
            self.knock.told
        };
        if heard & bit != 0 || self.mark(npc) == Mark::Ready {
            return None;
        }
        let is_fresh = !self.knock.has_told(npc);
        self.knock.told |= bit;
        self.knock.witness(uid).heard = heard | bit;
        let words: String = match self.knock.told.count_ones() as usize {
            all if all == NPCS.len() => ALL_TOLD.into(),
            told => format!("Кто стучит? Версий собрано: {told} из {}.", NPCS.len()),
        };
        self.said.push(words.clone());
        if is_fresh {
            self.tell_friends(&words);
        }
        Some(match npc {
            SCOUT if self.has_passed(Chapter::Mine) => SCOUT_BELOW,
            SCOUT if self.has_passed(Chapter::Snow) => SCOUT_SAVED,
            _ => THEORIES[npc],
        })
    }

    /// Прошёл ли эту главу кампании котик, чей ход. Сверка с Godot о шестой не знает: там её нет.
    pub(super) fn has_passed(&self, chapter: Chapter) -> bool {
        let place = chapter.place();
        place.is_some_and(|place| self.laurels[place] > 0)
    }

    /// Котик пришёл к жителю ещё раз, а просьба всё та же. Пока снизу не стучали, тот вместо неё один раз скажет, что
    /// слушать надо вечером: сюжет ищут и у жителей. В Godot таких слов нет.
    pub(super) fn omen(&mut self, npc: usize) -> Option<&'static str> {
        let is_early = self.knock.stage == Stage::Quiet && !self.is_awake_below();
        if self.bell_only || !is_early || !self.hears_knock() {
            return None;
        }
        let (uid, bit) = (self.uid, 1 << npc);
        let witness = self.knock.witness(uid);
        let is_first = witness.asked & bit == 0;
        witness.asked |= bit;
        if is_first || witness.warned & bit != 0 {
            return None;
        }
        witness.warned |= bit;
        Some(OMENS[npc])
    }

    /// Рассказала ли уже Бабушка Мурлыка, что знает об этом стуке, и есть ли у кого спросить.
    pub(super) fn can_ask_elder(&self) -> bool {
        !self.knock.has_told(ELDER) && self.villagers.len() > ELDER
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// По словам догадки видно, чья она, а у других реплик картинки нет.
    #[test]
    fn a_guess_knows_who_told_it() {
        for (npc, words) in THEORIES.into_iter().enumerate() {
            assert_eq!(guess_of(words), Some(npc));
        }
        for words in [SCOUT_SAVED, SCOUT_BELOW] {
            assert_eq!(guess_of(words), Some(SCOUT));
        }
        assert!(OMENS.into_iter().all(|words| guess_of(words).is_none()));
    }
}
