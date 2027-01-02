//! История «Кто стучит?» (scripts/world/knock.gd): ответить на стук, прочитать дневник, взять подарок, посадить
//! росток света и довести его до цветка, а пока он растёт — спросить, кто стучит, в Мурграде. Раскрылся —
//! отнести лепесток к лапе в озере, а потом дать имена остальным местам за ним. Дальше стучат [звёзды](star). Каждая
//! часть начинается с [заглавия](heading), а важные минуты ложатся снимками в [альбом](album).

mod album;
mod choir;
pub(in crate::world::now) mod emblem;
mod heading;
mod page;
mod star;

pub use album::Moment;
pub use heading::Heading;
pub(in crate::world::now) use page::todo;
pub use page::StoryAct;

use super::{
    super::{
        light::{Miss, BEHIND},
        Card, Picto,
    },
    apart, middle, Step, STORY_TIMES,
};
use crate::{
    aerial::Voice,
    beams::RED,
    catalog::{balance::COAL_BURN, Item},
    echo::song::{Promise, Shape},
    letters::Envelope,
    math::Vec2,
    paws::covers,
    words::capital,
    world::{
        echo::any_petal, farm::flower::Bud, knock::Stage, petal, quests::ELDER, GameWorld, Port,
        Work, RAINBOW,
    },
    worldgen::{self, Cell},
    yard,
};
use alloc::{format, string::String, vec::Vec};

const TITLE: &str = "Кто стучит?";
const PAW: &str = "Кто там, в озере?";
const VOICES: &str = "Голоса за озером";
const MEETING: &str = "Точка сбора";
const NEW_WORLD: &str = "Новый мир";
/// Горелка дальше стольких клеток от ростка — чужая этому делу.
const NEAR: i32 = 8;
/// Место для ростка ищут не дальше стольких клеток, а рядом в том же ряду — столько свободных для горелки.
const SITE: (i32, i32) = (80, 3);
/// Ближе стольких клеток к котику места не показывают: рамку не видно за ним самим, а палец гладит котика.
const ASIDE: i32 = 2;
/// Показанное место не меняют, пока котик не ушёл от него дальше.
const KEEPS: i32 = 16;
/// Рядом с вентиляцией не сажают: оттуда лезут тени.
const VENT: i32 = 6;
/// Ближе стольких точек к двери домика росток не сажают: котик заходил бы в гости, вместо того чтобы сорвать лепестки.
const PORCH: f64 = 68.0;
/// Где ставить горелку, клетки от ростка: через одну слева, потом вплотную, а нет места — справа. Новая горелка
/// светит вправо, и луч попадает в росток сам.
const LAMPS: [i32; 6] = [-2, -1, -3, 2, 1, 3];
/// Дальше стольких клеток от лагеря карточка сундук не вспоминает: о тайнике далёкой руины котик ещё не
/// знает.
const CHEST: i32 = 40;
/// Столько угля просят для начала. Всё, чего не хватает до цветка, — когда росток уже потянулся к лучу.
const FIRST_COAL: i32 = 3;
/// Письма вожака и рудокопа прямо говорят, кто стучит.
const WHO_KNOCKS: [u8; 2] = [5, 6];
const IN_ROW: &str = "Луч идёт прямо или наискосок — поставь её в один ряд с ростком";
const SHOWN: &str = "Рамка показывает место: оттуда луч сам попадёт в росток";
const GROWS: &str = "Луч горелки растит росток света";
const KEEP: &str = "Возьми их с собой: в другом краю, у озера, их кто-то ждёт";
const LULLABY: &str = "Котёнок ждёт вечера: попроси там цветок спеть на ночь";
const DREAM: &str = "Котёнку снится кто-то без имени. Вечером попроси у него сказку";

/// К какой части истории ведёт шаг. Счёт [зовов](Tale) у каждой свой: на «ответь» не уйдут зовы к подарку и
/// ростку.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Part {
    /// Ответить на стук.
    Call,
    /// Прочитать, что про него знала Первая семёрка.
    Diary,
    /// Взять подарок и вырастить цветок.
    Gift,
    /// Починить росток.
    Mend,
    /// Спросить Бабушку Мурлыку.
    Ask,
    /// Показать первый лепесток лапе в озере.
    Paw,
    /// Дать имена остальным местам за озером.
    Names,
    Meeting,
    /// Ответить звезде, дать ей имя, выбрать к ней курс и повесить её колокольчик.
    StarCall,
    StarName,
    StarWay,
    StarBell,
    /// Досмотреть сказку в кукольном театре.
    StarShow,
    /// Принести письмо на доску улик.
    Clues,
    /// Слетать в новый мир, где растёт семечко.
    Cradle,
    /// Сказать хору у озера одно слово.
    Choir,
}

impl Part {
    const COUNT: usize = 16;
}

/// Зовы к части истории: сколько раз подряд звали, в какой день — последний раз и что тогда было сделано.
#[derive(Clone, Copy, Debug, Default)]
struct Calls {
    times: u8,
    day: i64,
    done: i32,
}

/// Что карточка помнит об истории.
#[derive(Debug, Default)]
pub(super) struct Tale {
    calls: [Calls; Part::COUNT],
    /// В какой день и при скольких именах впервые нашлось, что показать лапе: к ней зовут не раньше, чем
    /// назавтра, — сначала пусть котик вернётся сам.
    names: (i64, usize),
    /// Куда звали посадить росток: пока котик идёт, место не убегает.
    site: Option<Cell>,
}

impl Tale {
    /// К этой части ещё не звали.
    pub fn is_new(&self, part: Part) -> bool {
        self.calls[part as usize].times == 0
    }

    /// Позвали к шагу, где сделано `done`. Дело с прошлого зова сдвинулось — счёт заново.
    pub fn note(&mut self, part: Part, done: i32, day: i64) {
        let last = &mut self.calls[part as usize];
        let times = if done > last.done { 0 } else { last.times };
        *last = Calls {
            times: times + 1,
            day,
            done: last.done.max(done),
        };
    }

    /// Звали уже сколько можно, а дело стоит: мимо этой части — к следующей. Но не в день последнего зова:
    /// карточка ещё на экране.
    fn is_tired(&self, part: Part, done: i32, day: i64) -> bool {
        let last = &self.calls[part as usize];
        last.times >= STORY_TIMES && done <= last.done && last.day != day
    }
}

fn step(text: &str, icon: Item, at: Option<Vec2>, done: i32, detail: impl Into<String>) -> Step {
    Step::new(Card::new(text, icon, at).told(detail).titled(TITLE), done)
}

impl GameWorld {
    /// Вечер, снизу стучат: до рассвета карточка зовёт к колокольчику, а котика вдали от двора или в шахте — туда, где
    /// светится земля. Ответил — к терминалу, где про этот стук написано. Так же зовёт и звезда.
    pub(super) fn knock_card(&self) -> Option<Card> {
        let (knock, day) = (&self.knock, self.clock.day);
        if !self.hears_knock() || !self.feels_knock(&self.hero) {
            return None;
        }
        let is_called = knock.stage == Stage::Called && knock.said == day;
        let is_answered = knock.stage == Stage::Answered && knock.answered == day;
        let step = if is_called || knock.is_first_reply() {
            self.answer_step()
        } else if is_answered && self.is_awake_below() {
            self.diary_step()
        } else if let Some(step) = self.choir_step() {
            Some(step)
        } else if self.hopes_for_knock() && !self.star_bell_waits() {
            self.promise_step()
        } else {
            self.star_evening_step()
        };
        step.map(|step| step.card)
    }

    /// Следующий шаг истории. `None` — пока звать некуда.
    pub(super) fn story_step(&self, tale: &mut Tale) -> Option<(Part, Step)> {
        use Part::{Ask, Call, Clues, Cradle, Diary, Gift, Names, Paw, StarCall};
        let day = self.clock.day;
        // Хор зовёт всего несколько вечеров, и тогда он раньше всех: праздником кончается история о голосах.
        if let Some(step) = self.choir_step() {
            return Some((Part::Choir, step));
        }
        let meeting = self.meeting_step();
        if let Some(step) = meeting.filter(|step| !tale.is_tired(Part::Meeting, step.done, day)) {
            return Some((Part::Meeting, step));
        }
        let is_home = self.hears_knock();
        // К лапе зовут и того, кто на стук не ответил, а цветок вырастил, и в любом краю, где есть озеро. В день
        // ответа дневник первый: туда послал Пушок. Потом — после Бабушки.
        let parts: &[Part] = match self.knock.stage {
            _ if !is_home => &[Paw, Names],
            Stage::Quiet => &[Paw, Names],
            Stage::Called => &[Gift, Paw, Call, Names],
            Stage::Answered => &[Gift, Paw, Diary, Ask, Names],
            _ => &[StarCall, Clues, Cradle, Gift, Paw, Ask, Diary, Names],
        };
        parts.iter().find_map(|part| {
            let (part, step) = match part {
                Part::Choir | Part::Meeting => return None, // Уже проверили до пролога и двора.
                Call => (Call, self.answer_step()?),
                Diary => (Diary, self.diary_step()?),
                Ask => (Ask, self.ask_step()?),
                Paw => (Paw, self.paw_step()?),
                Names => (Names, self.names_step(&mut tale.names)?),
                Clues => (Clues, self.clues_step()?),
                Cradle => (Cradle, self.cradle_step()?),
                // Вместо подарка бывает и помятый росток.
                Gift | Part::Mend => self.gift_step(&mut tale.site)?,
                // Что нужно звезде сейчас, знает она сама.
                StarCall | Part::StarName | Part::StarWay | Part::StarBell | Part::StarShow => {
                    self.star_step()?
                }
            };
            (!tale.is_tired(part, step.done, day)).then_some((part, step))
        })
    }

    /// Под вечер — к ближайшей линзе. Раз цветок уже растёт, карточка больше не зовёт.
    fn meeting_step(&self) -> Option<Step> {
        if self.clock.until_night() > 80. || self.echo.song.gift != 0 || !self.can_visit_meeting() {
            return None;
        }
        let (at, text, picto) = self.lens_at_hand()?;
        let song = &self.echo.song;
        let name = crate::echo::song::title(&song.tune(song.color));
        let detail = format!("Коснись огоньков и лети к роще «{name}»");
        let step = step(text, Item::LENS, Some(at), 130, detail).drawn(picto);
        Some(step.titled(MEETING))
    }

    /// Дачи в новом мире стоят, а вечера там ещё не было.
    fn awaits_evening(&self) -> bool {
        let song = &self.echo.song;
        song.homes > 0 && song.promise == Promise::Unsaid
    }

    /// Вечера там уже бывают, котёнку из дома постучали, а у двойника всё ещё нет имени.
    fn awaits_name(&self) -> bool {
        let song = &self.echo.song;
        song.promise == Promise::Kept && song.twin.is_empty()
    }

    /// Семечко растёт, и в новый мир уже можно прилететь, а котик там ещё не был. Или был, но туда собирается друг со звезды,
    /// у которого там нет дачи, или там ждут первого вечера, или двойник ждёт имени. Курс выбран — груз и заправку дальше ведут
    /// обычные карточки котолёта.
    fn cradle_step(&self) -> Option<Step> {
        let song = &self.echo.song;
        let (friend, has_evening) = (self.awaited_friend(), self.awaits_evening());
        let has_dream = self.awaits_name();
        let is_news = !song.visited || friend.is_some() || has_evening || has_dream;
        let can_go = self.can_fly(Port::Cradle) && self.course() != Some(Port::Cradle);
        if !is_news || !can_go || self.is_loaded() {
            return None;
        }
        let (at, text, picto) = self.lens_at_hand()?;
        let step =
            |done, detail: String| step(text, Item::LENS, Some(at), done, detail).drawn(picto);
        let Some(name) = friend.filter(|_| song.visited) else {
            if has_evening {
                return Some(step(150, LULLABY.into()).titled(NEW_WORLD));
            } else if has_dream {
                return Some(step(160, DREAM.into()).titled(NEW_WORLD));
            }
            let detail = "Найди там новый мир и жми «Летим туда!»: в нём вырос твой цветок";
            return Some(step(140, detail.into()).titled(MEETING));
        };
        let detail = format!(
            "В новый мир собирается «{}». Лети и построй другу дачу!",
            name.title()
        );
        // Каждый друг — новый шаг: к седьмому зовут так же, как к первому.
        Some(step(141 + i32::from(song.homes), detail).titled(NEW_WORLD))
    }

    // ------------------------------------------------------------------ ЛАПА В ОЗЕРЕ

    /// Первый цветок раскрылся, и из озера тянется лапа: сорвать лепестки и отнести к воде. А где воды нет — взять их с
    /// собой: туда, где озеро есть, котик прилетит уже с подарком. В Godot цветок так и оставался в том краю.
    fn paw_step(&self) -> Option<Step> {
        if self.echo.song.color != 0 {
            return None;
        }
        let (title, words) = if self.has_paw() {
            let show = "Из воды тянется лапа: покажи ей цвет";
            (PAW, [show, "Цветок раскрылся: нажми E", show])
        } else if self.takes_petals_along() {
            // Лапы он ещё не видел, и спрашивать, кто там в озере, рано.
            (TITLE, [KEEP; 3])
        } else {
            return None;
        };
        let petals: Vec<Item> = (1..=RAINBOW).map(petal).collect();
        let step = self.petal_step(any_petal(&self.bag), &petals, 70, words)?;
        Some(step.titled(title))
    }

    /// Озера в этом краю нет, а лепестков первого цветка у котика с собой ещё нет.
    fn takes_petals_along(&self) -> bool {
        let has_none = self.echo.shore.is_none() && any_petal(&self.bag) == 0;
        has_none && self.has_bloomed() && self.has_saga() && !self.bell_only
    }

    /// Роща запела, а голосов за озером семь, и говорят об этом только у самой воды. Есть и лепесток, какого
    /// лапа ещё не видела, и новое дело двора, а котик к ней не идёт — карточка зовёт и туда.
    fn names_step(&self, met: &mut (i64, usize)) -> Option<Step> {
        let song = &self.echo.song;
        let shape = song.next_shape(Shape::Grove)?;
        let today = (self.clock.day, song.words.len());
        if song.color == 0 || *met == today || !self.has_paw() {
            return None;
        }
        let grows = format!("новое за рощей: {}", shape.name().to_lowercase());
        let show = format!("Возьми его в лапку и покажи лапе · {grows}");
        let unseen = format!("Такого цвета лапа ещё не видела · {grows}");
        let words = [show.as_str(), &unseen, &unseen];
        // Каждое имя — новый шаг: к седьмому зовут так же, как ко второму.
        let done = 120 + 10 * song.words.len() as i32;
        let step = self.petal_step(self.new_petal(), &self.fresh_petals(), done, words)?;
        if met.0 == 0 || met.1 != today.1 {
            *met = today;
            return None;
        }
        Some(step.titled(VOICES))
    }

    /// Дорога лепестка к лапе: `color` уже в рюкзаке — к озеру; сорвал, а рюкзак полон — подобрать; раскрылся
    /// цветок одного из `petals` — сорвать ближний; такой лепесток лежит в сундуке у дома — взять. `words` —
    /// подсказки: у озера, у цветка, у сундука.
    fn petal_step(&self, color: u8, petals: &[Item], done: i32, words: [&str; 3]) -> Option<Step> {
        let [at_lake, at_flower, at_chest] = words;
        if color != 0 {
            let bank = middle(self.echo.shore?.bank);
            let text = "Отнеси лепесток к озеру";
            let mut step = step(text, petal(color), Some(bank), done + 2, at_lake);
            step.card.paw = Some(petal(color));
            return Some(step);
        }
        if let Some(card) = self.lost_any(petals) {
            let is_full = self.bag.is_full();
            let card = if is_full { card } else { card.told(at_chest) };
            return Some(Step::new(card, done + 1));
        }
        let ripe = self
            .own_buds()
            .filter(|(_, bud)| bud.bloom != 0 && petals.contains(&petal(bud.bloom)));
        let away = |i: usize| self.away(self.buildings[i].cell);
        if let Some((i, bud)) = ripe.min_by(|a, b| away(a.0).total_cmp(&away(b.0))) {
            let (item, at) = (petal(bud.bloom), middle(self.buildings[i].cell));
            return Some(step("Сорви лепестки", item, Some(at), done, at_flower));
        }
        let card = self.stored_any(petals, at_chest)?;
        Some(Step::new(card, done + 1))
    }

    // ------------------------------------------------------------------ ПРОЛОГ

    /// Ответить на стук. Где колокольчика нет, отвечают вечером, пока светится земля: днём звать некуда.
    fn answer_step(&self) -> Option<Step> {
        let (at, detail, picto) = self.answer_place()?;
        Some(step("Ответь на стук", Item::GARLAND, at, 0, detail).drawn(picto))
    }

    /// Где отвечают на стук и как: у колокольчика, а вдали от двора — лапой.
    fn answer_place(&self) -> Option<(Option<Vec2>, &'static str, Picto)> {
        let bell = yard::bell_center(self.land.camp);
        let (at, detail) = match self.knock_spot() {
            Some(spot) => (Some(middle(spot)), "Постучи лапой там, где светится земля"),
            None if self.yard_stands() => {
                let detail = "Позвони в колокольчик под Большим деревом";
                return Some((Some(bell), detail, Picto::Bell));
            }
            None if self.is_awake_below() => {
                (None, "Выйди на ровное место: рядом засветится земля")
            }
            None => return None,
        };
        Some((at, detail, Picto::Knock))
    }

    /// В первый вечер нового мира котёнок пообещал отозваться, и вот дома стемнело. Стучат ему там же, где отвечали сами.
    fn promise_step(&self) -> Option<Step> {
        let (at, place, picto) = self.answer_place()?;
        let detail = if self.knock_spot().is_some() {
            "Он обещал отозваться. Постучи лапой там, где светится земля"
        } else if at.is_some() {
            "Он обещал отозваться. Позвони в колокольчик под Большим деревом"
        } else {
            place
        };
        let step = step("Постучи котёнку", Item::GARLAND, at, 0, detail);
        Some(step.drawn(picto).titled(NEW_WORLD))
    }

    fn diary_step(&self) -> Option<Step> {
        let at = Some(middle(self.diary_terminal()?));
        let is_today = self.knock.stage == Stage::Answered;
        let detail = "Там дневник Первой семёрки: они тоже слышали этот стук";
        let done = if is_today { 90 } else { 110 };
        let step = step("Прочитай терминал", Item::GARLAND, at, done, detail);
        Some(step.drawn(Picto::Terminal))
    }

    /// Письмо сложено, а Кир его ещё не видел: у антенны ждёт доска улик. Каждый снимок — новый шаг. Пока радисты
    /// говорят или показывают сказку, звать к ним незачем.
    fn clues_step(&self) -> Option<Step> {
        let is_busy = self.aerial.talks() || self.theater_round().is_some();
        let site = self.aerial.site.filter(|_| !is_busy)?;
        self.waiting_clue()?;
        let at = site.seat(Voice::Kir);
        let detail = "Кир ведёт дело «Кто стучит?»: на доске не хватает улики";
        let done = 10 * self.aerial.case.pins().len() as i32;
        let mut step = step(
            "Покажи письмо Тиму и Киру",
            Item::NONE,
            Some(at),
            done,
            detail,
        );
        step.card.letter = Some(Envelope::Lore);
        Some(step)
    }

    /// Письма семёрки уже сказали сами — спрашивать не о чем.
    fn ask_step(&self) -> Option<Step> {
        let is_known = WHO_KNOCKS.iter().any(|&land| self.diary.is_whole(land));
        if is_known || !self.can_ask_elder() {
            return None;
        }
        let home = Some(self.villagers[ELDER].home);
        let detail = "Бабушка Мурлыка живёт в Мурграде давно и слышала этот стук";
        let step = step("Спроси, кто стучит", Item::GARLAND, home, 100, detail);
        Some(step.drawn(Picto::Friend))
    }

    /// Подарок под колокольчиком или там, где отвечали, а взял — росток: пока в мире не раскрылся первый
    /// цветок.
    fn gift_step(&self, site: &mut Option<Cell>) -> Option<(Part, Step)> {
        let item = Item::LIGHT_BUD;
        match self.knock.stage {
            Stage::Gift => {
                let bell = yard::bell_center(self.land.camp);
                // Что там лежит, увидят на месте: рисунок говорит только, где искать.
                let (words, at, picto) = match self.gift_place() {
                    Some(place) => ("Загляни туда, где стучали", middle(place), Picto::Knock),
                    None if self.yard_stands() => ("Загляни под колокольчик", bell, Picto::Bell),
                    None => return None,
                };
                let step = step(words, item, Some(at), 10, "Там что-то светится");
                Some((Part::Gift, step.drawn(picto)))
            }
            Stage::Done if !self.has_bloomed() => self.light_step(site),
            _ => None,
        }
    }

    /// Раскрывался ли в этой игре хоть один цветок света. Лапа помнит о нём и в другом краю.
    pub(in crate::world) fn has_bloomed(&self) -> bool {
        self.blooms > 0 || self.echo.song.awake
    }

    /// Посадить росток, посветить на него и донести топлива до самого цветка. Горелка с углём — самый
    /// простой луч: четыре камня, две глины. `None` — растёт, и топлива хватит, или ростка больше нет.
    fn light_step(&self, site: &mut Option<Cell>) -> Option<(Part, Step)> {
        let gift = |step| Some((Part::Gift, step));
        let item = Item::LIGHT_BUD;
        let Some((i, bud)) = self.own_bud() else {
            if self.bag.count_of(item) > 0 {
                *site = self.bud_site(*site).filter(|_| !self.bell_only);
                let detail = if site.is_some() {
                    "Иди по стрелке: рамка покажет, куда сажать"
                } else {
                    "На траву или землю, над ростком — пустая клетка"
                };
                let at = site.map(middle);
                return gift(step("Посади росток света", item, at, 20, detail));
            }
            let found = self.lost(item).or_else(|| self.stored(item, GROWS))?;
            return gift(Step::new(found.titled(TITLE), 15));
        };
        let Cell { x, y } = self.buildings[i].cell;
        let at = middle(Cell { x, y });
        if self.buildings[i].broken {
            let detail = "Почини камнем или хламом";
            let mend = step("Почини росток света", item, Some(at), 25, detail);
            return Some((Part::Mend, mend));
        }
        if bud.lit != 0 {
            // Под коллектором, двумя горелками или другим цветом котик растит его по-своему: углём не
            // помогаем.
            let [burner] = *self.bud_feeders(i) else {
                return None;
            };
            let is_red = bud.lit == RED;
            return is_red
                .then(|| self.fuel_step(burner, bud))
                .flatten()
                .and_then(gift);
        }
        let burners = (0..self.buildings.len()).filter(|&i| self.burner(i).is_some());
        let far = |i: usize| apart(self.buildings[i].cell, Cell { x, y });
        let mut beside: Vec<usize> = burners
            .filter(|&i| !self.buildings[i].permanent && far(i) <= NEAR)
            .collect();
        crate::sort::sort_custom(&mut beside, |&a, &b| far(a) < far(b));
        let is_free = |&&i: &&usize| self.bud_of(i).is_none() && !self.serves_core(i);
        let own = self
            .grower(i)
            .or_else(|| beside.iter().find(is_free).copied());
        let Some(burner) = own else {
            let is_taken = beside.iter().any(|&i| self.serves_core(i));
            return gift(self.burner_step(Cell { x, y }, is_taken));
        };
        if self.color_in(burner) == 0 {
            return self.fuel_step(burner, bud).and_then(gift);
        }
        let place = Some(middle(self.buildings[burner].cell));
        if self.burner(burner).is_some_and(|burner| !burner.enabled) {
            let detail = "нажми E у горелки пустой лапой";
            return gift(step("Включи горелку", Item::BURNER, place, 54, detail));
        }
        let (words, done, detail) = match self.miss(Cell { x, y }, burner)? {
            Miss::Row => ("Переставь горелку", 55, IN_ROW),
            Miss::Turn => (
                "Поверни горелку к ростку",
                56,
                "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в росток",
            ),
            Miss::Building => ("Переставь горелку", 55, BEHIND),
            Miss::Blocks => (
                "Убери блоки перед лучом",
                57,
                "Между горелкой и ростком должно быть пусто",
            ),
        };
        gift(step(words, Item::BURNER, place, done, detail))
    }

    /// Ближнее место, где на верхней земле встанет росток, а рядом в том же ряду — горелка: лучше слева, тогда её не
    /// придётся поворачивать. Словами его не назвать: мягкую землю в одном краю зовут снегом, в другом — мицелием.
    /// `old` — куда звали до сих пор. В Godot карточка места не показывает.
    fn bud_site(&self, old: Option<Cell>) -> Option<Cell> {
        let here = self.here().x;
        let is_near = |site: &Cell| (site.x - here).abs() <= KEEPS;
        let stays = |site: &Cell| is_near(site) && !self.covers_cat(*site);
        let is_good = |site: &Cell| self.takes_bud(*site, -1) || self.takes_bud(*site, 1);
        if let Some(old) = old.filter(stays).filter(is_good) {
            return Some(old);
        }
        let find = |side: i32| {
            let columns = (ASIDE..=SITE.0).flat_map(|step| [here + step, here - step]);
            let mut sites = columns.map(|x| Cell {
                x,
                y: self.land.grass(x) - 1,
            });
            sites.find(|&site| self.takes_bud(site, side))
        };
        find(-1).or_else(|| find(1))
    }

    /// Встанет ли росток на верхнюю землю в этой клетке, а горелка — сбоку от него, на стороне `side`. Место открытое:
    /// ни дерева, ни указателя, ни радистов, ни забора Большого дерева, а вентиляция и двери домиков далеко.
    fn takes_bud(&self, site: Cell, side: i32) -> bool {
        let yard = worldgen::yard::area(self.land.camp);
        let is_in_yard = |x: i32| self.land.has_yard && (yard.x..yard.x + yard.w).contains(&x);
        let is_open = |cell: Cell| {
            self.land.grass(cell.x) - 1 == cell.y
                && !is_in_yard(cell.x)
                && !self.is_shaded(cell)
                && !self.is_by_aerial(cell)
                && !self.is_by_lodge(cell)
                && !self.is_by_door(cell, PORCH)
        };
        let has_row = || {
            (1..=SITE.1).all(|step| {
                let cell = Cell {
                    x: site.x + side * step,
                    ..site
                };
                self.fits(Item::BURNER, cell) && is_open(cell)
            })
        };
        let blows = |vent: &Cell| apart(*vent, site) < VENT;
        self.fits(Item::LIGHT_BUD, site)
            && is_open(site)
            && has_row()
            && !self.land.vents.iter().any(blows)
    }

    /// Клетка, откуда горелка посветит на росток: между ними пусто. `None` — в этом ряду места нет.
    fn lamp_site(&self, bud: Cell) -> Option<Cell> {
        let beside = |right: i32| Cell {
            x: bud.x + right,
            ..bud
        };
        let is_clear = |right: i32| {
            let mut between = (1..right.abs()).map(|step| beside(step * right.signum()));
            between.all(|cell| self.is_free(cell, (0, 0)))
        };
        let fits = |&right: &i32| {
            let cell = beside(right);
            is_clear(right) && self.fits(Item::BURNER, cell) && !self.covers_cat(cell)
        };
        LAMPS.into_iter().find(fits).map(beside)
    }

    /// Сидит ли котик в этой клетке: ничего поставить туда не выйдет.
    fn covers_cat(&self, Cell { x, y }: Cell) -> bool {
        covers((x, y), &self.hero)
    }

    /// Ведёт ли история к линзе: к семёрке, к звезде без имени или за курсом на неё.
    pub(in crate::world) fn calls_to_lens(&self) -> bool {
        let is_star = || {
            let step = self.star_step();
            step.is_some_and(|(part, _)| matches!(part, Part::StarName | Part::StarWay))
        };
        self.meeting_step().is_some() || is_star()
    }

    /// Куда карточка ведёт сама, не дожидаясь минуты и утра. Сперва это дорога первого подарка снизу: взять его, посадить,
    /// посветить, а раскрылся — отнести лепесток к озеру. А в конце — вечер, когда семёрка ждёт на поляне. `None` — росток
    /// тянется к лучу, или идти пока некуда, и к истории зовут как обычно. В Godot и сюда зовут только раз в день.
    pub(super) fn lead_step(&self, tale: &mut Tale) -> Option<Step> {
        if self.bell_only {
            return None;
        }
        let meeting = self.meeting_step();
        if meeting.is_some() {
            return meeting;
        }
        if self.knock.stage < Stage::Gift || !self.hears_knock() {
            return None;
        }
        if self.has_bloomed() {
            return self.paw_step();
        }
        let is_lit = self.own_bud().is_some_and(|(_, bud)| bud.lit != 0);
        let step = self.gift_step(&mut tale.site).filter(|_| !is_lit);
        step.map(|(_, step)| step)
    }

    /// Росток котика, который ещё не раскрылся: первым — под лучом, потом со своей горелкой, потом тот, что
    /// вырос больше, а из равных — ближний. Два ростка сажают часто: один дарят снизу, другой — Садовник.
    fn own_bud(&self) -> Option<(usize, &Bud)> {
        let growing = self.own_buds().filter(|(_, bud)| bud.bloom == 0);
        let ranked = growing.map(|(i, bud)| {
            let is_lit = if bud.lit != 0 { 2.0 } else { 0.0 };
            let has_burner = if self.grower(i).is_some() { 1.0 } else { 0.0 };
            let away = self.away(self.buildings[i].cell);
            ((i, bud), bud.grow + is_lit + has_burner, away)
        });
        let best = ranked.min_by(|a, b| b.1.total_cmp(&a.1).then(a.2.total_cmp(&b.2)));
        best.map(|(bud, ..)| bud)
    }

    /// Ростки и цветы света этого котика.
    fn own_buds(&self) -> impl Iterator<Item = (usize, &Bud)> {
        let buildings = self.buildings.iter().enumerate();
        buildings.filter_map(move |(i, building)| match &building.work {
            Work::Bud(bud) if self.owner(i).is_none_or(|owner| owner == self.uid) => Some((i, bud)),
            _ => None,
        })
    }

    /// Горелка, которая служит этому ростку. Из двух — та, что с топливом.
    fn grower(&self, bud: usize) -> Option<usize> {
        let burners = (0..self.buildings.len()).filter(|&i| self.burner(i).is_some());
        let serving = burners.filter(|&i| self.bud_of(i) == Some(bud));
        serving.reduce(
            |best, next| {
                if self.color_in(best) == 0 {
                    next
                } else {
                    best
                }
            },
        )
    }

    /// Горелки у ростка нет. `is_taken` — рядом стоит та, что зажигает дуги ядра. В Godot рамка стоит на самом
    /// ростке, и куда ставить горелку, ищут сами.
    fn burner_step(&self, bud: Cell, is_taken: bool) -> Step {
        let (item, count) = (Item::BURNER, |item| self.bag.count_of(item) as i32);
        if count(item) > 0 {
            let place = self.lamp_site(bud).filter(|_| !self.bell_only);
            let is_ready = place.is_some_and(|place| place.x < bud.x);
            let detail = if is_ready { SHOWN } else { IN_ROW };
            let at = Some(middle(place.unwrap_or(bud)));
            return step("Поставь горелку у ростка", item, at, 40, detail);
        }
        let why = if is_taken {
            "Горелка рядом — для ядра, ростку нужна своя"
        } else {
            GROWS
        };
        if let Some(card) = self.lost(item).or_else(|| self.stored(item, why)) {
            return Step::new(card.titled(TITLE), 30);
        }
        let card = Card {
            at: None,
            ..self.burner_card().told(why).titled(TITLE)
        };
        let done = 30 + count(Item::STONE).min(4) + count(Item::CLAY).min(2);
        Step::new(card, done)
    }

    /// Уголь горит недолго, а первому ростку нужно четыре минуты красного луча. Сначала просят немного —
    /// увидеть, как он тянется к свету, а дальше сразу всё до цветка: одна ходка в шахту вместо восьми.
    /// `None` — хватит того, что уже горит, лежит в топке и в сундуке вплотную.
    fn fuel_step(&self, burner: usize, bud: &Bud) -> Option<Step> {
        let item = Item::COAL;
        let is_first = bud.grow <= 0.0 && bud.lit == 0;
        let left = (self.red_needs(bud) - self.burns_in_all(burner)) / COAL_BURN;
        let need = crate::math::ceil(left);
        let need = if is_first { need.min(FIRST_COAL) } else { need };
        if need <= 0 {
            return None;
        }
        let have = self.bag.count_of(item) as i32;
        let least = if is_first { 52 } else { 69 };
        let done = least - (need - have).clamp(0, 11);
        let why = "Столько угля хватит до самого цветка";
        let place = self.buildings[burner].cell;
        if have >= need {
            let detail = if is_first {
                "Красный луч — будет красный цветок"
            } else {
                why
            };
            let at = Some(middle(place));
            return Some(step("Положи уголь в горелку", item, at, done, detail));
        }
        let counted = |card: Card| {
            let card = card.titled(TITLE).counted(have as u32, need as u32);
            Some(Step::new(card, done))
        };
        // Из сундука вплотную горелка берёт сама, и этот уголь уже посчитан.
        let detail = if is_first {
            "Топливо для горелки"
        } else {
            why
        };
        let is_apart = |card: &Card| {
            let chest = card.at.map(super::super::cell_at);
            chest.is_some_and(|Cell { x, y }| (x - place.x).abs() + (y - place.y).abs() > 1)
        };
        if let Some(card) = self.stored(item, detail).filter(is_apart) {
            return counted(card);
        }
        let why = if is_first || !self.sees_vein(item) {
            capital(&self.ore_words(item))
        } else {
            why.into()
        };
        counted(Card::new("Накопай уголь", item, self.ore_at(item)).told(why))
    }

    /// Вещь лежит в сундуке у дома — взять оттуда.
    fn stored(&self, item: Item, why: &str) -> Option<Card> {
        self.stored_any(&[item], why)
    }

    fn stored_any(&self, items: &[Item], why: &str) -> Option<Card> {
        let home = yard::bell_center(self.land.camp);
        let (chest, item) = self.chest_with_any(items, home)?;
        let cell = self.buildings[chest].cell;
        let text = format!("Возьми из сундука · {}", self.catalog.item_name(item));
        let card = Card::new(text, item, Some(middle(cell))).told(why);
        (apart(cell, self.land.camp) <= CHEST).then_some(card)
    }
}
