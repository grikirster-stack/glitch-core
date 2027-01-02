//! Деревня знает, что у котика за история (docs/adr/0039-answer-me.md, пятьдесят третий проход). Роща за озером получила имя, письма
//! сложены, со звездой подружились — а жители молчали, будто ничего не было. Теперь к утру об этом знают все шестеро, и каждый,
//! мимо кого идёт котик, скажет об этом сам: один раз и по-своему.
//!
//! Дел тут не поручают: что дальше, говорит карточка. И не спрашивают, кто это сделал: имени, которое дал друг, рады так же.
//! На Godot жители об этом молчат, и сверки с ним включают [`GameWorld::bell_only`].

use super::{folk::Villager, knock::RETURNED, quests::NPCS, GameWorld, Memo, StoryStep};
use crate::{echo::song::title, sound::Sound};
use alloc::string::String;

/// Котик ближе стольких точек — с ним и говорят.
const BESIDE: f64 = 84.0;
/// Поля раздела игры: о чём деревня уже слышала, последняя новость с её днём и кто о ней уже сказал.
const KNOWN: &str = "town_known";
const NEWS: &str = "town_news";
const TOLD: &str = "town_told";
/// В первом поле за новостями стоит, скольких звёзд-друзей она знает, а во втором за номером новости — день. У новости о
/// мешке место своё: за остальными его уже нет.
const STARS: u32 = 8;
const KINDS: i64 = 16;
const NAME: &str = "{name}";

/// О чём говорит вся деревня. По порядку истории: случилось сразу несколько — говорят о последнем.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Tiding {
    /// За озером выросла роща с именем.
    Grove,
    /// Сложены все семь писем.
    Letters,
    /// На сигнал отозвались все семеро и котёнок.
    Replies,
    /// Котик побывал в новом мире.
    Cradle,
    /// На Большом дереве колокольчик новой звезды.
    Star,
    /// В театре досмотрели первую сказку.
    Theater,
    /// Там показали сказку, которую сочинил котик.
    OwnTale,
    /// Хор у озера спел слово на все миры. Слово, которое шепнули лапе, деревня не узнает.
    Luminara,
    /// Снизу котику вернули мешок. Случается это когда угодно, и любая другая новость важнее.
    Sack,
}

impl Tiding {
    pub const ALL: [Self; 9] = [
        Self::Grove,
        Self::Letters,
        Self::Replies,
        Self::Cradle,
        Self::Star,
        Self::Theater,
        Self::OwnTale,
        Self::Luminara,
        Self::Sack,
    ];

    /// Что скажет каждый житель, по порядку [`NPCS`]. На место `{name}` встаёт имя рощи, звезды, сказки или слово хора.
    pub fn lines(self) -> [&'static str; NPCS.len()] {
        match self {
            Self::Grove => [
                "За озером выросла роща «{name}»! Кто же дал ей имя? Ох, внучек, я догадываюсь.",
                "Клац! Целая роща за озером — и ни одного гвоздя! А светится ярче моего горна.",
                "Тс-с! Я подкрался к озеру послушать. Роща поёт! Вот так: «{name}».",
                "Мяу! Мои цветы растут неделю, а роща — за одно имя. Дам-ка имена и цветам!",
                "Мур! На горизонте новый огонёк. Пишу в книгу: роща «{name}».",
                "Бип-мяу! «{name}»! На моей звезде рощи тоже отзываются на имя.",
            ],
            Self::Letters => [
                "Так Мурра — кошка! То-то у меня в домике пол всегда тёплый.",
                "Клац… ой, тише! Теперь я стучу молотом через подушку: вдруг Мурра проснётся.",
                "Тс-с! Приложи ухо к полу в любой пещере. Слышишь? Мурлычет!",
                "Мяу! Выходит, мои грядки — у Мурры на спинке. Буду рыхлить понежнее.",
                "Мур! Всю жизнь смотрю на звёзды, а самая большая кошка была у меня под лапами!",
                "Бип! Спрошу у мамы: а моя звезда тоже кошка? Она иногда чихает.",
            ],
            Self::Replies => [
                "Отозвались все семеро! И восьмой, маленький. Ставлю тесто: пирогов надо на всех!",
                "Клац! Семь огоньков — и все мигают в ответ. Вот это дружба, крепче стали!",
                "Тс-с! Я считал огоньки: семь. А потом мигнул восьмой, снизу! Я чуть с крыши не упал.",
                "Мяу! Первая семёрка нашлась! Плету семь венков. И один совсем маленький.",
                "Мур! Я так обрадовалась огонькам, что пролила какао на звёздную карту.",
                "Бип-мяу! Все отозвались! Значит, и мне однажды ответят с моей звезды.",
            ],
            Self::Cradle => [
                "Новый мир, внучек! Совсем ещё котёнок. Пой ему на ночь, ладно?",
                "Клац! В новом мире дома растут из песенок? А гвозди куда? Вот чудеса!",
                "Тс-с! Говорят, в новом мире ещё нет ни одной пещеры. Будет что открывать!",
                "Мяу! Целый мир из одного семечка! А я-то гордилась своей клумбой.",
                "Мур! Пришлось дорисовать карту неба: на ней теперь новый мир!",
                "Бип! А котёнок в новом мире не боится темноты? Я сначала боялся.",
            ],
            Self::Star => [
                "Звезда «{name}»! Сколько лет на неё смотрю, а как зовут — не знала.",
                "Клац! Слушал я, как стучит звезда «{name}». Ровно, с душой! Взял бы её в подмастерья.",
                "Тс-с! Я ночью мигнул звезде «{name}» фонарём. Она мигнула в ответ!",
                "Мяу! На Большом дереве новый колокольчик. Ветер дунет — и звенит: «{name}»!",
                "Мур! Имя звезды «{name}» я записала золотыми чернилами.",
                "Бип-мяу! Мою звезду зовут так длинно, что сам не выговорю. «{name}» лучше!",
            ],
            Self::Theater => [
                "Была я в театре у дерева! Так хлопала, что очки упали.",
                "Клац! Ниточки у кукол в театре тоньше волоса, а держат. Мне бы такую сталь!",
                "Тс-с! Я знаю, кто дёргает кукол за ниточки. Но обещал молчать!",
                "Мяу! Теперь я рассказываю сказки цветам. Они от этого быстрее растут!",
                "Мур! Семь звёзд, одна сказка и нитка через всё небо. Я даже всплакнула!",
                "Бип! Я помахал кукле в театре, и она помахала мне. Она точно не живая?",
            ],
            Self::OwnTale => [
                "Сказку «{name}» я запомнила слово в слово, внучек. Вечером расскажу котятам!",
                "Клац! На сказке «{name}» я хлопал громче молота!",
                "Тс-с! Я угадал, чем кончится сказка «{name}». Ну… почти угадал.",
                "Мяу! У моей клумбы котята весь день играют в сказку «{name}»!",
                "Мур! Ищу на небе семь звёзд, которые расскажут «{name}».",
                "Бип-мяу! Я перевёл «{name}» на бип-язык. Теперь её знает вся моя звезда!",
            ],
            Self::Luminara => [
                "Небо пело «{name}»! Я и чайник с плиты сняла, чтобы не свистел.",
                "Клац! Семь голосов повторили «{name}», а мой молот — восьмым!",
                "Тс-с! Я сидел в камышах и тоже пел «{name}». Шёпотом, конечно!",
                "Мяу! Огоньки взлетели с озера, как лепестки. Один сел мне на нос!",
                "Мур! Картинку из огоньков я срисовала в атлас и подписала: «{name}».",
                "Бип-мяу! «{name}» слышали все миры. Даже мама на моей звезде!",
            ],
            Self::Sack => [
                "Снизу вернули твой мешок, внучек? Значит, там кто-то добрый.",
                "Клац! Мешок — сам, из-под земли, да ещё тёплый? У меня в кузне такого не бывало!",
                "Тс-с! Глубже меня никто не спускался, а мешков я там не видел. Кто же их находит?",
                "Мяу! Я думала, из-под земли растут только цветы. А там — мешки!",
                "Мур! Кто-то внизу нашёл, донёс и не потерял. Это дело — в книгу добрых дел!",
                "Бип! Так делают друзья. Скажи ему спасибо: вечером постучи в ответ!",
            ],
        }
    }
}

impl GameWorld {
    /// Случилось ли это уже и чьё имя тут назвать.
    fn name_in(&self, tiding: Tiding) -> Option<String> {
        let song = &self.echo.song;
        let named = |is_so: bool| is_so.then(String::new);
        match tiding {
            Tiding::Grove => (song.color != 0).then(|| title(&song.tune(song.color))),
            Tiding::Letters => named(self.letter_news().is_cat),
            Tiding::Replies => named(song.gift != 0 || self.can_visit_meeting()),
            Tiding::Cradle => named(song.visited),
            Tiding::Star => Some(self.afar.round().last()?.title()),
            Tiding::Theater => named(self.afar.theater.has_shown()),
            Tiding::OwnTale => Some(self.afar.theater.own_told()?.title().into()),
            Tiding::Luminara => Some(song.said.word?.title()),
            Tiding::Sack => named(self.tally(RETURNED) > 0),
        }
    }

    /// Случилось новое — к утру об этом знает вся деревня. О первой звезде говорят все, а о каждой следующей — кто-то один, по
    /// кругу.
    pub(super) fn gather_news(&mut self) {
        if !self.has_saga() || self.bell_only {
            return;
        }
        let known = self.tally(KNOWN);
        let (heard, stars) = (known & ((1 << STARS) - 1), known >> STARS);
        let kinds = (0..STARS).zip(Tiding::ALL);
        let now = kinds.filter(|&(_, tiding)| self.name_in(tiding).is_some());
        let now = now.fold(0, |all, (kind, _)| all | 1_i64 << kind);
        let friends = self.afar.count() as i64;
        let fresh = now & !heard;
        let (kind, told) = if fresh != 0 {
            (i64::from(fresh.ilog2()), 0)
        } else if friends > stars {
            let only = 1 << ((friends - 1) % NPCS.len() as i64);
            (Tiding::Star as i64, !only)
        } else if self.tally(RETURNED) == 1 && self.clock.day > self.tally(NEWS) / KINDS + 1 {
            // Прежнюю новость сначала договорят.
            self.set_game(RETURNED, 2_i64.into());
            (Tiding::Sack as i64, 0)
        } else {
            return;
        };
        self.set_game(KNOWN, (heard | now | friends << STARS).into());
        self.set_game(NEWS, (self.clock.day * KINDS + kind + 1).into());
        self.set_game(TOLD, (told & ((1 << NPCS.len()) - 1)).into());
    }

    /// Котик подошёл к жителю — тот заговорит о новости сам. Говорят по одному, не перебивая, и не тогда, когда рядом тень
    /// или котик кого-то слушает.
    pub(super) fn share_news(&mut self, npc: usize, villagers: &mut [Villager]) {
        let (news, told) = (self.tally(NEWS), self.tally(TOLD));
        let (day, kind) = (news / KINDS, news % KINDS);
        let is_due = kind > 0 && self.clock.day > day && told & 1 << npc == 0;
        if !is_due || self.bell_only || self.tale.locals[npc].is_own {
            return;
        }
        let at = villagers[npc].body.at;
        let is_quiet = villagers.iter().all(|other| other.body.speech.is_none());
        let is_calm = self.is_peaceful() && !self.is_listening() && !self.is_foe_by(at);
        let who = self.cat_near(at, |_| true).unwrap_or(0);
        let is_beside = self.cat(who).position.distance_to(at) < BESIDE;
        if !villagers[npc].is_silent() || !is_quiet || !is_calm || !is_beside {
            return;
        }
        let tiding = Tiding::ALL.get(kind as usize - 1).copied();
        let words = tiding.and_then(|tiding| {
            let name = self.name_in(tiding)?;
            Some(tiding.lines()[npc].replace(NAME, &name))
        });
        self.set_game(TOLD, (told | 1 << npc).into());
        if let Some(words) = words {
            villagers[npc].say(words);
            self.hear_from(at, Sound::CatMeow, -12.0, 1.1..=1.35);
            if told == 0 {
                self.as_cat(who, |world| world.jot(Memo::Story(StoryStep::TownNews)));
            }
        }
    }
}
