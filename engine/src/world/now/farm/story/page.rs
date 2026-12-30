//! Страница истории в журнале (docs/adr/0039-answer-me.md, двадцать пятый проход): какие главы «Отзовись!» уже
//! позади и что делать сейчас. Карточка «Сейчас» зовёт к истории ненадолго: днём, пока внизу спят, она ведёт двор
//! и котолёт. А здесь ответ есть в любой час: и куда идти, и чего ждать. О главах, до которых не дошли, — ни слова.

use super::{middle, star, step, Stage, Step, MEETING, PAW, TITLE, VOICES};
use crate::{
    afar::ROUND,
    catalog::Item,
    echo::song::{Shape, SCALE},
    lore::LETTER_COUNT,
    terrain::Biome,
    world::{
        afar::Phase,
        finds::how_to_grow,
        voyage::{words::land, TASKS},
        GameWorld,
    },
};
use alloc::{format, string::String, vec::Vec};

const LETTERS: &str = "Письма Первой семёрки";
const ROLL_CALL: &str = "Кто отзовётся?";
/// Голосов за озером, писем семёрки и голосов у ядра — поровну.
const SEVEN: usize = LETTER_COUNT as usize;

const EVENING: &str = "Дождись вечера";
const HOME: &str = "Вернись в Мурград";
const UP: &str = "Поднимись наверх";

/// Глава истории на странице журнала.
#[derive(Clone, Debug, PartialEq)]
pub struct StoryAct {
    pub title: &'static str,
    /// Сколько в ней сделано и сколько всего. `None` — считать нечего.
    pub count: Option<(usize, usize)>,
    /// Что делать сейчас и как. `None` — глава уже позади.
    pub todo: Option<Todo>,
}

/// Дело, которое двинет главу дальше.
#[derive(Clone, Debug, PartialEq)]
pub struct Todo {
    pub text: String,
    pub detail: String,
}

fn todo(text: impl Into<String>, detail: impl Into<String>) -> Todo {
    Todo {
        text: text.into(),
        detail: detail.into(),
    }
}

/// Шаг карточки словами. Счёт карточка рисует сама, а здесь он стоит в строке.
fn told(step: Step) -> Todo {
    let card = step.card;
    todo(
        if card.need > 1 {
            format!("{} · {} из {}", card.text, card.have, card.need)
        } else {
            card.text
        },
        card.detail,
    )
}

impl GameWorld {
    /// История этой игры по главам: сперва те, что начались раньше. Пусто — здесь она не идёт: в мастерской, в главе
    /// кампании, в «Мире дня» и в мире из файла.
    pub fn story_page(&self) -> Vec<StoryAct> {
        if self.is_star() {
            return self.star_act().into_iter().collect();
        } else if !self.has_saga() {
            return Vec::new();
        }
        let acts = [
            self.knock_act(),
            self.paw_act(),
            self.voices_act(),
            self.letters_act(),
            self.roll_call_act(),
            self.meeting_act(),
            self.stars_act(),
        ];
        acts.into_iter().flatten().collect()
    }

    /// Пролог: стук, ответ, подарок и первый цветок.
    fn knock_act(&self) -> Option<StoryAct> {
        let is_over = self.knock.stage == Stage::Done && self.has_bloomed();
        Some(StoryAct {
            title: TITLE,
            count: None,
            todo: (!is_over).then(|| self.knock_todo()),
        })
    }

    fn knock_todo(&self) -> Todo {
        let stage = self.knock.stage;
        if !self.has_prologue() && stage != Stage::Done {
            return todo(HOME, "Там снизу стучат и ждут ответа");
        }
        let step = match stage {
            Stage::Quiet => None,
            Stage::Called => self.answer_step(),
            Stage::Answered => self.diary_step().or_else(|| self.ask_step()),
            Stage::Gift | Stage::Done => self.gift_step().map(|(_, step)| step),
        };
        if let Some(step) = step {
            return told(step);
        }
        let is_deep = self.is_far_below(&self.hero);
        let is_morning = self.clock.day > self.knock.answered && !self.clock.is_night();
        match stage {
            Stage::Quiet if is_deep && self.is_awake_below() => {
                todo(UP, "Снизу уже стучат, а глубоко в шахте этого не слышно")
            }
            Stage::Quiet => todo(
                EVENING,
                "Как стемнеет, кто-то постучит из-под земли. Глубоко в шахте этого не слышно",
            ),
            Stage::Called => todo(
                EVENING,
                "Снизу постучат опять, и рядом засветится земля. Постучи в ответ лапой",
            ),
            Stage::Answered if is_deep && is_morning => {
                todo(UP, "Там, где стучали, тебя ждёт подарок")
            }
            Stage::Answered | Stage::Gift => todo(
                "Дождись утра",
                "Тебя услышали! Утром загляни туда, где стучали",
            ),
            Stage::Done if self.own_bud().is_some() => todo(
                "Подожди, пока раскроется цветок",
                "Росток тянется к лучу и берёт его цвет",
            ),
            Stage::Done => todo(
                "Сделай новый росток света",
                "Его делают из двух цветков и фонаря",
            ),
        }
    }

    /// Первый лепесток — лапе, что тянется из озера.
    fn paw_act(&self) -> Option<StoryAct> {
        if !self.has_bloomed() {
            return None;
        }
        let is_over = self.echo.song.color != 0;
        let grow = || {
            todo(
                "Вырасти цветок света",
                "Лапа в озере ждёт лепесток любого цвета",
            )
        };
        Some(StoryAct {
            title: PAW,
            count: None,
            todo: (!is_over).then(|| self.lake_todo(self.paw_step(), grow)),
        })
    }

    /// Дело у озера. Нет воды — нет и лапы, а нечего ей показать — сперва `grow`.
    fn lake_todo(&self, step: Option<Step>, grow: impl FnOnce() -> Todo) -> Todo {
        if self.echo.shore.is_none() {
            return todo(
                "Поищи озеро в другом краю",
                "Из озера тянется лапа, а здесь ей негде жить",
            );
        }
        step.map_or_else(grow, told)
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
                return todo("Начни новое дело во дворе", self.paw_wants());
            }
            let mut colors = SCALE.into_iter();
            let fresh = colors.find(|&color| song.shape_of(color).is_none());
            let how = fresh.and_then(how_to_grow).unwrap_or_default();
            todo(
                "Вырасти цветок нового цвета",
                format!("Подсказка Мудреца: {how}"),
            )
        };
        // Здесь зовут сразу, а не назавтра, как карточка: страницу открыли сами.
        let step = || self.names_step(&mut (-1, named));
        Some(StoryAct {
            title: VOICES,
            count: Some((named + 1, SEVEN)),
            todo: (!song.is_whole()).then(|| self.lake_todo(step(), grow)),
        })
    }

    /// Письма семёрки: по одному в каждом краю. За ними зовут, когда подарок снизу уже в лапах.
    fn letters_act(&self) -> Option<StoryAct> {
        let whole = self.letters_whole();
        let is_begun = self.knock.stage == Stage::Done || self.diary.has_letters();
        // Где летают к соседним мирам, писем нет, а на сервере с облётами они есть, только если он живёт на лугу.
        let has_none = self.flies_out() || self.laps() && !self.has_mail();
        if !is_begun || has_none {
            return None;
        }
        let todo = if whole == SEVEN {
            None
        } else if let Some(step) = self.letter_step() {
            Some(told(step))
        } else if self.laps() {
            let fly = "Каждый облёт приносит письмо: оно залетает прямо в окно";
            Some(todo("Облети планету на котолёте", fly))
        } else if self.longs_home() {
            let fly = "Туда возит котолёт. Под Большим деревом стучат громче всего";
            Some(todo("Лети в Мурград", fly))
        } else {
            Some(self.flight_todo()?)
        };
        Some(StoryAct {
            title: LETTERS,
            count: Some((whole, SEVEN)),
            todo,
        })
    }

    fn letters_whole(&self) -> usize {
        let letters = 0..LETTER_COUNT;
        letters.filter(|&land| self.diary.is_whole(land)).count()
    }

    /// За следующим письмом: в первый по порядку край, где оно ещё не сложено.
    fn flight_todo(&self) -> Option<Todo> {
        let mut lands = Biome::ALL.into_iter().skip(1).zip(0..LETTER_COUNT);
        let is_next =
            |&(to, letter): &(Biome, u8)| to != self.land.biome && !self.diary.is_whole(letter);
        let (to, _) = lands.find(is_next)?;
        Some(if self.can_fly(to) {
            let why = "Туда возит котолёт. Семёрка искала того, кто стучит, и оставила там письмо";
            todo(format!("Лети в край «{}»", land(to)[0]), why)
        } else {
            let done = self.voyage.helped.min(TASKS);
            let how =
                format!("Новый край откроется, когда поможешь котикам: заданий {done} из {TASKS}.");
            todo("Помоги котикам этого края", how)
        })
    }

    /// Перекличка: на сигнал отзывается каждый, чьё письмо сложено. Ждать письма зовёт глава о письмах.
    fn roll_call_act(&self) -> Option<StoryAct> {
        let is_begun = self.rainbow.sends > 0 || self.letters_whole() > 0;
        if !is_begun || !self.has_seven() {
            return None;
        }
        let heard = self.heard_voices().count_ones() as usize;
        let todo = if self.heard_eighth() {
            None
        } else if let Some(step) = self.signal_step() {
            Some(told(step))
        } else if self.rainbow.cell.is_none() || self.rainbow.next_arc().is_some() {
            Some(todo(
                "Зажги шесть дуг у ядра",
                "Тогда ядро пошлёт сигнал тем, чьи письма сложены",
            ))
        } else if heard == SEVEN && !self.echo.song.is_whole() {
            Some(todo(
                "Дай имена всем голосам за озером",
                "Тогда у ядра запоёт и тот, кто стучит",
            ))
        } else {
            return None;
        };
        Some(StoryAct {
            title: ROLL_CALL,
            count: Some((heard, SEVEN)),
            todo,
        })
    }

    /// Ядро готово, и на сигнал отзовётся кто-то новый.
    pub(in crate::world::now::farm) fn signal_step(&self) -> Option<Step> {
        let (_, detail) = self.calls_from_core()?;
        let core = self.rainbow.cell.map(middle);
        Some(step("Пошли сигнал", Item::RAINBOW_CORE, core, 0, detail).titled(ROLL_CALL))
    }

    /// Прогулка в мир, который назвали сами.
    fn meeting_act(&self) -> Option<StoryAct> {
        let is_over = self.echo.song.gift != 0;
        if !is_over && !self.heard_eighth() {
            return None;
        }
        let wait = || {
            let look = "Как стемнеет, загляни в телескоп Звёздочки: там горят семь огоньков";
            todo(EVENING, look)
        };
        Some(StoryAct {
            title: MEETING,
            count: None,
            todo: (!is_over).then(|| self.meeting_step().map_or_else(wait, told)),
        })
    }

    /// Звёзды: сколько их в этой картинке уже горит ровно и что ждёт следующая. Конца у этой главы нет.
    fn stars_act(&self) -> Option<StoryAct> {
        let is_begun = self.echo.song.gift != 0 && self.knock.stage > Stage::Called;
        if !is_begun || self.is_served() {
            return None;
        }
        let todo = if !self.has_prologue() {
            todo(HOME, "Звёздам отвечает колокольчик под Большим деревом")
        } else if let Some((_, step)) = self.star_step() {
            told(step)
        } else {
            match (self.afar.phase, self.afar.name()) {
                (Phase::Hears, _) => todo(EVENING, "Звезда ждёт имени: сложи его из трёх голосов"),
                (Phase::Named, Some(name)) => todo(
                    format!("Лети к звезде «{}»", name.title()),
                    "Курс выбран: загрузи котолёт и садись",
                ),
                _ => todo(EVENING, "Мигнёт звезда — позвони ей в ответ"),
            }
        };
        Some(self.sky_act(todo))
    }

    /// Котик на звезде: здесь есть только она.
    fn star_act(&self) -> Option<StoryAct> {
        let card = self.pal_card()?;
        Some(self.sky_act(told(Step::new(card, 0))))
    }

    fn sky_act(&self, todo: Todo) -> StoryAct {
        let (_, shining) = self.afar.sky();
        StoryAct {
            title: star::TITLE,
            count: Some((shining.len(), ROUND)),
            todo: Some(todo),
        }
    }
}
