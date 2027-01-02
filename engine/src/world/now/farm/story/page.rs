//! Страница истории в журнале (docs/adr/0039-answer-me.md, двадцать пятый проход): какие главы «Отзовись!» уже
//! позади и что делать сейчас. Карточка «Сейчас» зовёт к истории ненадолго: днём, пока внизу спят, она ведёт двор
//! и котолёт. А здесь ответ есть в любой час: и куда идти, и чего ждать. О главах, до которых не дошли, — ни слова.
//!
//! У каждого дела есть [картинка](Token): его поймёт и тот, кто ещё не читает.

use super::{
    middle, star, step, Heading, Stage, Step, DREAM, LULLABY, MEETING, PAW, TITLE, VOICES,
};
use crate::{
    afar::ROUND,
    catalog::Item,
    echo::song::{Promise, Shape, DRAWINGS, SCALE},
    lore::LETTER_COUNT,
    terrain::Biome,
    world::{
        afar::Phase,
        finds::how_to_grow,
        now::{cradle, Picto, Token},
        petal,
        voyage::{words::land, TASKS},
        GameWorld, Port,
    },
};
use alloc::{format, string::String, vec, vec::Vec};

pub(super) const LETTERS: &str = "Письма Первой семёрки";
pub(super) const ROLL_CALL: &str = "Кто отзовётся?";
/// Голосов за озером, писем семёрки и голосов у ядра — поровну.
const SEVEN: usize = LETTER_COUNT as usize;

pub(super) const EVENING: &str = "Дождись вечера";
const HOME: &str = "Вернись в Мурград";
const UP: &str = "Поднимись наверх";
/// В этом краю нет озера.
pub(super) const LAKE: [&str; 2] = [
    "Поищи озеро в другом краю",
    "Из озера тянется лапа, а здесь ей негде жить",
];

/// Глава истории на странице журнала.
#[derive(Clone, Debug, PartialEq)]
pub struct StoryAct {
    pub title: &'static str,
    /// Чьей картинкой она отмечена. У нового мира своей нет.
    pub heading: Option<Heading>,
    /// Сколько в ней сделано и сколько всего. `None` — считать нечего.
    pub count: Option<(usize, usize)>,
    /// Что делать сейчас, главное — первым. Пусто — глава уже позади.
    pub todos: Vec<Todo>,
}

/// Дело, которое двинет главу дальше: что сделать и как.
#[derive(Clone, Debug, PartialEq)]
pub struct Todo {
    pub token: Token,
    pub text: String,
    pub detail: String,
}

pub(in crate::world::now) fn todo(
    token: impl Into<Token>,
    text: impl Into<String>,
    detail: impl Into<String>,
) -> Todo {
    Todo {
        token: token.into(),
        text: text.into(),
        detail: detail.into(),
    }
}

/// Ростка в этом мире больше нет: его делают заново.
fn new_bud() -> Todo {
    todo(
        Item::LIGHT_BUD,
        "Сделай новый росток света",
        "Его делают из двух цветков и фонаря",
    )
}

/// Шаг карточки словами. Счёт карточка рисует сама, а здесь он стоит в строке. Картинка та же, а нет её — зовёт она к кому-то.
fn told(step: Step) -> Todo {
    let card = step.card;
    todo(
        card.token().unwrap_or(Picto::Friend.into()),
        if card.need > 1 {
            format!("{} · {} из {}", card.text, card.have, card.need)
        } else {
            card.text
        },
        card.detail,
    )
}

impl GameWorld {
    /// История этой игры по главам: сперва те, что начались раньше. В мире с именем и хранителем — как тот отозвался. Пусто —
    /// здесь она не идёт: в мастерской, в главе кампании и в «Мире дня».
    pub fn story_page(&self) -> Vec<StoryAct> {
        if self.is_star() {
            return self.star_act().into_iter().collect();
        } else if self.is_cradle() {
            return self.cradle_act().into_iter().collect();
        } else if self.sings_name() {
            return self.named_page();
        } else if !self.has_saga() {
            return Vec::new();
        }
        let acts = [
            Some(self.knock_act()),
            self.paw_act(),
            self.voices_act(),
            self.choir_act(),
            self.letters_act(),
            self.roll_call_act(),
            self.meeting_act(),
            self.stars_act(),
        ];
        acts.into_iter().flatten().collect()
    }

    // ------------------------------------------------------------------ КТО СТУЧИТ

    /// Пролог: стук, ответ, подарок и первый цветок. Дневник и Бабушка Мурлыка ждут по пути: в вечер ответа они
    /// первые, а потом — после ростка. О домашнем стуке помнит только дом, и в другом краю о нём не спрашивают.
    fn knock_act(&self) -> StoryAct {
        let stage = self.knock.stage;
        let is_over = self.has_bloomed() && (stage == Stage::Done || !self.has_prologue());
        let next = (!is_over).then(|| self.knock_todo()).into_iter();
        let asks = match stage {
            Stage::Quiet | Stage::Called => [None, None],
            _ => [self.diary_step(), self.ask_step()],
        };
        let asks = asks.into_iter().flatten().map(told);
        StoryAct {
            title: TITLE,
            heading: Some(Heading::Knock),
            count: None,
            todos: if stage == Stage::Answered {
                asks.chain(next).collect()
            } else {
                next.chain(asks).collect()
            },
        }
    }

    fn knock_todo(&self) -> Todo {
        if !self.has_prologue() {
            let waits = || todo(Picto::Rocket, HOME, "История ждёт тебя у Большого дерева");
            return self.bud_todo().unwrap_or_else(waits);
        }
        let stage = self.knock.stage;
        let step = match stage {
            Stage::Called => self.answer_step(),
            Stage::Gift => self.gift_step(&mut None).map(|(_, step)| step),
            _ => None,
        };
        if let Some(step) = step {
            return told(step);
        }
        let is_deep = self.is_far_below(&self.hero);
        let is_morning = self.clock.day > self.knock.answered && !self.clock.is_night();
        match stage {
            Stage::Quiet if is_deep && self.is_awake_below() => todo(
                Picto::Up,
                UP,
                "Снизу уже стучат, а глубоко в шахте этого не слышно",
            ),
            Stage::Quiet => todo(
                Picto::Moon,
                EVENING,
                "Как стемнеет, кто-то постучит из-под земли. Глубоко в шахте этого не слышно",
            ),
            Stage::Called => todo(
                Picto::Moon,
                EVENING,
                "Снизу постучат опять, и рядом засветится земля. Постучи в ответ лапой",
            ),
            Stage::Answered if is_deep && is_morning => {
                todo(Picto::Up, UP, "Там, где стучали, тебя ждёт подарок")
            }
            Stage::Answered | Stage::Gift => todo(
                Picto::Sun,
                "Дождись утра",
                "Тебя услышали! Утром загляни туда, где стучали",
            ),
            Stage::Done => self.bud_todo().unwrap_or_else(new_bud),
        }
    }

    /// Что делать с ростком: посадить, посветить на него или подождать. `None` — ростка нет.
    fn bud_todo(&self) -> Option<Todo> {
        let step = self.light_step(&mut None).map(|(_, step)| told(step));
        step.or_else(|| {
            let grows = "Росток тянется к лучу и берёт его цвет";
            let wait = || todo(Item::LIGHT_BUD, "Подожди, пока раскроется цветок", grows);
            self.own_bud().map(|_| wait())
        })
    }

    // ------------------------------------------------------------------ ЛАПА И ГОЛОСА

    /// Первый лепесток — лапе, что тянется из озера.
    fn paw_act(&self) -> Option<StoryAct> {
        if !self.has_bloomed() {
            return None;
        }
        let is_over = self.echo.song.color != 0;
        let grow = || self.bud_todo().unwrap_or_else(new_bud);
        let next = (!is_over).then(|| self.lake_todo(self.paw_step(), grow));
        Some(StoryAct {
            title: PAW,
            heading: Some(Heading::Paw),
            count: None,
            todos: next.into_iter().collect(),
        })
    }

    /// Дело у озера. Нет воды — нет и лапы, а нечего ей показать — сперва `grow`.
    fn lake_todo(&self, step: Option<Step>, grow: impl FnOnce() -> Todo) -> Todo {
        match step {
            Some(step) => told(step),
            None if self.echo.shore.is_some() => grow(),
            None => todo(Picto::Paw, LAKE[0], LAKE[1]),
        }
    }

    /// Имена остальным местам за озером. Каждому нужны новый цвет и новое дело двора.
    fn voices_act(&self) -> Option<StoryAct> {
        let song = &self.echo.song;
        if song.color == 0 {
            return None;
        }
        let named = song.words.len();
        let grow = || {
            let has_petal = self
                .petal_step(self.new_petal(), &self.fresh_petals(), 0, [""; 3])
                .is_some();
            if has_petal && song.next_shape(Shape::Grove).is_none() {
                return todo(Picto::House, "Начни новое дело во дворе", self.paw_wants());
            } else if self.own_bud().is_none() {
                // Росток остался в том краю, где котик начинал, или его съели тени.
                return self.bud_todo().unwrap_or_else(new_bud);
            }
            let mut colors = SCALE.into_iter();
            let fresh = colors.find(|&color| song.shape_of(color).is_none());
            let how = fresh.and_then(how_to_grow).unwrap_or_default();
            todo(
                fresh.map_or(Item::LIGHT_BUD, petal),
                "Вырасти цветок нового цвета",
                format!("Подсказка Мудреца: {how}"),
            )
        };
        // Здесь зовут сразу, а не назавтра, как карточка: страницу открыли сами.
        let step = || self.names_step(&mut (-1, named));
        let next = (!song.is_whole()).then(|| self.lake_todo(step(), grow));
        Some(StoryAct {
            title: VOICES,
            heading: Some(Heading::Voices),
            count: Some((named + 1, SEVEN)),
            todos: next.into_iter().collect(),
        })
    }

    // ------------------------------------------------------------------ ПИСЬМА И ПЕРЕКЛИЧКА

    /// Письма семёрки: по одному в каждом краю, а на сервере они сами залетают в окно котолёта. За ними зовут, когда
    /// подарок снизу уже в лапах или котолёт уже летал.
    fn letters_act(&self) -> Option<StoryAct> {
        let whole = self.letters_whole();
        let has_flown = self.voyage.visited.len() > 1;
        let is_begun = self.knock.stage == Stage::Done || has_flown || self.diary.has_letters();
        if !is_begun {
            return None;
        }
        let next = if whole == SEVEN {
            None
        } else if let Some(step) = self.letter_step() {
            Some(told(step))
        } else if self.laps() {
            let fly = "Каждый облёт приносит письмо: оно залетает прямо в окно";
            Some(todo(Picto::Rocket, "Облети планету на котолёте", fly))
        } else if self.flies_out() {
            let fly = "Каждый рейс приносит письмо: оно залетает прямо в окно";
            Some(todo(Picto::Rocket, "Слетай на котолёте к соседям", fly))
        } else if self.longs_home() {
            let fly = "Туда возит котолёт. Под Большим деревом стучат громче всего";
            Some(todo(Picto::Rocket, "Лети в Мурград", fly))
        } else {
            Some(self.flight_todo()?)
        };
        // Дома письмо ждут ещё и у доски улик.
        let clue = self.clues_step().map(told);
        Some(StoryAct {
            title: LETTERS,
            heading: Some(Heading::Letters),
            count: Some((whole, SEVEN)),
            todos: clue.into_iter().chain(next).collect(),
        })
    }

    pub(super) fn letters_whole(&self) -> usize {
        let letters = 0..LETTER_COUNT;
        letters.filter(|&land| self.diary.is_whole(land)).count()
    }

    /// За следующим письмом: в первый по порядку край, где оно ещё не сложено. `None` — оно здесь, а дойти до него нельзя.
    fn flight_todo(&self) -> Option<Todo> {
        let lands = Biome::ALL.into_iter().skip(1).zip(0..LETTER_COUNT);
        let mut lands = lands.filter(|&(_, letter)| !self.diary.is_whole(letter));
        let (to, _) = lands.find(|&(to, _)| to != self.land.biome)?;
        Some(if self.can_fly(to) {
            let why = "Туда возит котолёт. Семёрка искала того, кто стучит, и оставила там письмо";
            let fly = format!("Лети в край «{}»", land(to)[0]);
            todo(Picto::Rocket, fly, why)
        } else {
            let done = self.voyage.helped.min(TASKS);
            let how =
                format!("Новый край откроется, когда поможешь котикам: заданий {done} из {TASKS}.");
            todo(Picto::Friend, "Помоги котикам этого края", how)
        })
    }

    /// Перекличка: на сигнал отзывается каждый, чьё письмо сложено. Ждать письма зовёт глава о письмах.
    fn roll_call_act(&self) -> Option<StoryAct> {
        let is_begun = self.rainbow.sends > 0 || self.letters_whole() > 0;
        if !is_begun || !self.has_seven() {
            return None;
        }
        let heard = self.heard_voices().count_ones() as usize;
        let todos = if self.heard_eighth() {
            Vec::new()
        } else if let Some(step) = self.signal_step() {
            vec![told(step)]
        } else if self.rainbow.cell.is_none() || self.rainbow.next_arc().is_some() {
            let why = "Тогда ядро пошлёт сигнал тем, чьи письма сложены";
            vec![todo(Item::RAINBOW_CORE, "Зажги шесть дуг у ядра", why)]
        } else if heard == SEVEN && !self.echo.song.is_whole() {
            let why = "Тогда у ядра запоёт и тот, кто стучит";
            vec![todo(Picto::Song, "Дай имена всем голосам за озером", why)]
        } else {
            return None;
        };
        Some(StoryAct {
            title: ROLL_CALL,
            heading: Some(Heading::RollCall),
            count: Some((heard, SEVEN)),
            todos,
        })
    }

    /// Ядро готово, и на сигнал отзовётся кто-то новый.
    pub(in crate::world::now::farm) fn signal_step(&self) -> Option<Step> {
        let (_, detail) = self.calls_from_core()?;
        let core = self.rainbow.cell.map(middle);
        Some(step("Пошли сигнал", Item::RAINBOW_CORE, core, 0, detail).titled(ROLL_CALL))
    }

    // ------------------------------------------------------------------ НОВЫЙ МИР И ЗВЁЗДЫ

    /// Прогулка в мир, который назвали сами: сперва через линзу, а посадил там семечко — и на котолёте.
    fn meeting_act(&self) -> Option<StoryAct> {
        let is_over = self.echo.song.gift != 0;
        if !is_over && !self.heard_eighth() {
            return None;
        }
        let wait = || {
            let look = "Как стемнеет, загляни в телескоп Звёздочки: там горят семь огоньков";
            todo(Picto::Moon, EVENING, look)
        };
        let next = if is_over {
            self.cradle_todo_at_home()
        } else {
            Some(self.meeting_step().map_or_else(wait, told))
        };
        Some(StoryAct {
            title: MEETING,
            heading: Some(Heading::Meeting),
            count: None,
            todos: next.into_iter().collect(),
        })
    }

    /// В новый мир уже можно прилететь. Ни счёта, ни срока у этого дела нет, а пока там есть место, котёнок повторяет то, что
    /// котик построил дома. Собрался туда друг со звезды — сперва к нему, потом первый вечер и имя двойнику, а пообещал котёнок
    /// отозваться — сперва постучать ему.
    fn cradle_todo_at_home(&self) -> Option<Todo> {
        let song = &self.echo.song;
        let friend = self.awaited_friend().filter(|_| song.visited);
        let (has_evening, has_dream) = (self.awaits_evening(), self.awaits_name());
        if song.promise == Promise::Given && self.has_prologue() {
            let how =
                "Как стемнеет, позвони в колокольчик под Большим деревом: он обещал отозваться";
            return Some(todo(Picto::Bell, "Постучи котёнку", how));
        } else if !self.can_fly(Port::Cradle) {
            return None;
        } else if song.visited && friend.is_none() && !has_evening && !has_dream {
            let how = "И слетай в новый мир: котёнок повторит это на своём островке";
            let has_room = song.drawn.len() < DRAWINGS;
            let build = || todo(Picto::House, "Построй дома что-нибудь новое", how);
            return has_room.then(build);
        }
        let fly = |how: String| todo(Picto::Rocket, "Лети в новый мир", how);
        if self.course() == Some(Port::Cradle) {
            return Some(fly("Курс выбран: загрузи котолёт и садись".into()));
        }
        let why = match friend {
            Some(name) => format!("Туда собирается «{}»: построй другу дачу", name.title()),
            None if has_evening => LULLABY.into(),
            None if has_dream => DREAM.into(),
            None => "Он на карте полётов: выбери его в котолёте".into(),
        };
        let step = self.cradle_step().map(told);
        Some(step.unwrap_or_else(|| fly(why)))
    }

    /// Котик в новом мире: у скольких мест тут уже есть имя и что осталось.
    fn cradle_act(&self) -> Option<StoryAct> {
        let places = self.cradle.as_ref()?.places();
        let named = places.iter().filter(|place| !place.is_nameless());
        let build = || {
            let how = "Блоки тут не кончаются, а котолёт готов домой в любую минуту";
            todo(Picto::House, "Строй что хочешь", how)
        };
        let next = self.cradle_todo().map(|card| told(Step::new(card, 0)));
        Some(StoryAct {
            title: cradle::TITLE,
            heading: None,
            count: Some((named.count(), places.len())),
            todos: vec![next.unwrap_or_else(build)],
        })
    }

    /// Звёзды: сколько их в этой картинке уже горит ровно и что ждёт следующая. Конца у этой главы нет.
    fn stars_act(&self) -> Option<StoryAct> {
        // Не ответил на самый первый стук — звёзд ещё не слышно.
        let is_deaf = self.has_prologue() && self.knock.stage <= Stage::Called;
        if self.echo.song.gift == 0 || is_deaf || !self.reaches_stars() {
            return None;
        }
        let next = if !self.has_prologue() {
            let how = "Звёздам отвечает колокольчик под Большим деревом";
            todo(Picto::Rocket, HOME, how)
        } else if let Some(step) = self.horn_step().or_else(|| Some(self.star_step()?.1)) {
            told(step)
        } else {
            match (self.afar.phase, self.afar.name()) {
                (Phase::Hears, _) => {
                    let how = "Звезда ждёт имени: сложи его из трёх голосов";
                    todo(Picto::Moon, EVENING, how)
                }
                (Phase::Named, Some(name)) => todo(
                    Picto::Rocket,
                    format!("Лети к звезде «{}»", name.title()),
                    "Курс выбран: загрузи котолёт и садись",
                ),
                _ => todo(Picto::Moon, EVENING, "Мигнёт звезда — позвони ей в ответ"),
            }
        };
        Some(self.sky_act(next))
    }

    /// Котик на звезде: здесь есть только она.
    fn star_act(&self) -> Option<StoryAct> {
        let card = self.pal_card()?;
        Some(self.sky_act(told(Step::new(card, 0))))
    }

    fn sky_act(&self, next: Todo) -> StoryAct {
        let (_, shining) = self.afar.sky();
        StoryAct {
            title: star::TITLE,
            heading: Some(Heading::Stars),
            count: Some((shining.len(), ROUND)),
            todos: vec![next],
        }
    }
}
