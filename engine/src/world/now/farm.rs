//! Хозяйство на карточке «Сейчас» (scripts/world/farm_goal.gd): чего не хватает двору, что в нём построить
//! дальше, что починить после налёта, как нанять первого работника и на что потратить рыбок. Об одном
//! карточка говорит не дольше [`KEEP`] секунд: не заинтересовало — вернётся к складу и грузу, дело
//! сдвинулось — счёт времени заново. Сюда же она зовёт ради [истории](story) и [писем](letter).
//!
//! А построенному карточка предлагает [схему](scheme) автоматики и ведёт за её деталями.

mod build;
mod letter;
mod pond;
mod scheme;
mod story;

pub(super) use story::{emblem, todo};
pub use story::{Heading, Moment, StoryAct};

use super::{apart, middle, Card, Picto};
use crate::{
    body::TILE,
    catalog::{
        balance::{WORKER_HIRE_CELLS, WORK_CHEST_CELLS},
        Item,
    },
    fair::FOCUS_MIN,
    lore::PARTS,
    math::Vec2,
    terrain::Biome,
    world::{
        work::{words::plural, Household, Lack, Need},
        FairRule, GameWorld, Port,
    },
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use build::{near_crops, Offer, TO_CROPS};
use core::mem::{replace, take};

/// Столько секунд карточка ведёт к одному шагу, если он стоит на месте.
const KEEP: f64 = 300.0;
/// На учёбу, к прилавку и к памятнику зовут и того, кто занят: через столько секунд и на столько
/// же. Глубже стольких клеток не зовут.
const WAITS: f64 = 60.0;
const CALLS: f64 = 60.0;
const DEEP: i32 = 6;
/// Подошёл к месту зова ещё на столько точек — он туда идёт, и минута пошла заново.
const STRIDE: f64 = 16.0 * TILE;
/// Сколько раз с загрузки мира можно звать к памятнику вне очереди.
const STATUE_TIMES: u8 = 3;
/// И сколько — чинить помятое. Починил всё — счёт заново.
const MEND_TIMES: u8 = 3;
/// И к кусочку письма, и к шагу истории, пока он стоит на месте. Началась новая часть — зовут в тот же день.
const STORY_TIMES: u8 = 5;
/// Встречать ниндзя у рабочего места зовут не больше стольких вечеров, а ночью — пока он не дальше
/// стольких точек.
const EVENINGS: u32 = 3;
const NEAR: f64 = 60.0 * TILE;
/// Повели его к месту — ведут, пока он не зайдёт за край ещё на столько клеток.
const WORKER_HIRE_SLACK: i32 = 8;

/// Дело, рядом с которым карточка ведёт хозяйство. Рейс делится на ступени: на каждой следующей она снова сперва
/// ведёт к котолёту.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Main {
    /// Поручения: за ними откроется этот край.
    Errands(Biome),
    /// Груз на рейс туда.
    Cargo(Port),
    /// Груз собран: построить котолёт у доски.
    Build(Port),
    /// Котолёт стоит: загрузить его.
    Load(Port),
    /// Груз в трюме: ядро и дуги.
    Fuel(Port),
    /// Котолёт заправлен и ждёт котика.
    Ready(Port),
}

impl Main {
    /// Груз и поручения собирают понемногу, и только что нанятый работник ждать не будет.
    fn is_gathering(self) -> bool {
        matches!(self, Self::Errands(_) | Self::Cargo(_))
    }
}

/// К чему зовут вне очереди.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Call {
    /// Новый голос на сигнал Радужного ядра.
    Signal,
    /// К следующему кусочку письма этого края.
    Letter,
    /// К следующему шагу истории.
    Story,
    /// Починить то, что помяли тени.
    Mend,
    School,
    /// Прилавок не видит урожая: перенести его. Или лежит в рюкзаке, пока урожай копится.
    Shop,
    /// На ярмарку соседей.
    Fair,
    Statue,
}

/// Чего не хватает и где.
type Key = (Cell, Lack);

/// Шаг дела. `done` — сколько в нём уже сделано: растёт — дело идёт.
struct Step {
    card: Card,
    done: i32,
}

/// Давно ли дело стоит на месте: с какого времени игры и сколько тогда было сделано.
#[derive(Clone, Copy, Debug, Default)]
struct Wait(Option<(f64, i32)>);

impl Wait {
    /// Стоит ли оно уже [`KEEP`] секунд. Помнит лучший счёт, а не последний: строитель то рубит, то
    /// тратит те же брёвна, и это не шаг вперёд.
    fn is_over(&mut self, now: f64, done: i32) -> bool {
        match self.0 {
            Some((since, best)) if done <= best && now >= since => now - since >= KEEP,
            _ => {
                self.0 = Some((now, done));
                false
            }
        }
    }
}

/// Что карточка помнит о хозяйстве.
#[derive(Debug, Default)]
pub(super) struct Memory {
    /// Чего не хватало двору, когда на него смотрели в последний раз.
    shown: Vec<(Key, Wait)>,
    /// Давно ли стоит склад, до доски которого дело не дошло.
    store: Wait,
    /// Что предложено построить, давно ли и с какого места очереди искать следующее.
    offer: Option<Offer>,
    offered: Wait,
    turn: usize,
    scheme: scheme::Plan,
    /// Рядом с каким делом ведут хозяйство, давно ли оно стоит, дошла ли очередь до двора и чего ему не
    /// хватает.
    main: Option<Main>,
    stuck: Wait,
    is_yard: bool,
    lack: Option<Key>,
    /// Доходила ли до двора очередь хоть раз за это дело.
    has_waited: bool,
    /// Зов вне очереди, с какого времени он ждёт или стоит и сколько в нём сделано.
    call: Option<Call>,
    since: Option<f64>,
    done: i32,
    /// Куда по нему идти и сколько оставалось, когда минута в последний раз пошла заново.
    trail: Option<(Vec2, f64)>,
    /// В какой день звали в прошлый раз. Зовы к письму — по числу найденных кусочков.
    signal: Option<i64>,
    /// Сколько раз звали к каждому составу. Одно новое письмо — новый состав, даже сегодня.
    signal_calls: Vec<(u8, u8)>,
    letter: Option<i64>,
    letter_calls: [u8; PARTS as usize],
    story: Option<i64>,
    tale: story::Tale,
    /// Давно ли стоит дело с первым подарком снизу: к нему карточка ведёт сама.
    led: Wait,
    mend: Option<i64>,
    mend_calls: u8,
    school: Option<i64>,
    shop: Option<i64>,
    statue: Option<i64>,
    statue_calls: u8,
    /// Где лежит урожай, которого не видит прилавок, и снят ли прилавок.
    crops: Option<Vec2>,
    is_taken: bool,
    /// Карточка только что позвала на ярмарку. Сколько раз звала, помнит хозяйство: об этом миру скажет команда.
    has_invited: bool,
    /// В какой день ниндзя ждали в прошлый раз и сколько вечеров.
    evening: Option<i64>,
    evenings: u32,
    /// Ниндзя ещё далеко от места, и его ведут туда.
    leads: bool,
}

impl Step {
    fn new(card: Card, done: i32) -> Self {
        Self { card, done }
    }

    fn titled(self, title: &str) -> Self {
        let card = self.card.titled(title);
        Self { card, ..self }
    }

    fn drawn(self, picto: Picto) -> Self {
        let card = self.card.drawn(picto);
        Self { card, ..self }
    }

    /// Всё это ради такой вещи.
    fn toward(self, item: Item, title: &str) -> Self {
        let card = Card {
            aim: Some(item),
            ..self.card.titled(title)
        };
        Self { card, ..self }
    }
}

impl Memory {
    // ------------------------------------------------------------------ НАЧАТЫЙ ДВОР

    /// Чего не хватает двору: первое, о чём карточка ещё не наговорилась. `only` — спросить лишь об этом,
    /// `hired` — лишь о том, без чего стоит нанятый работник.
    fn yard_step(
        &mut self,
        world: &GameWorld,
        only: Option<Key>,
        hired: bool,
    ) -> Option<(Key, Card)> {
        let key = |need: &Need| (world.buildings[need.place].cell, need.lack);
        let shown = &self.shown;
        let is_led = |cell| shown.iter().any(|(known, _)| *known == (cell, Lack::Fry));
        let needs = world.farm_needs(is_led);
        // Сундук поставили или место сняли: понадобится снова — это новый шаг, со своим временем.
        self.shown
            .retain(|(known, _)| needs.iter().any(|need| key(need) == *known));
        // О чём карточка наговорилась, то не вернётся ради другой вещи: и на сундук, и на копилку нужна
        // одна и та же медная руда.
        let mut stale: Vec<String> = Vec::new();
        for need in &needs {
            let key = key(need);
            if only.is_some_and(|only| only != key) || hired && !need.is_hired {
                continue;
            }
            let Some(Step { card, done }) = world.need_step(need) else {
                continue;
            };
            if stale.contains(&card.text) {
                continue;
            } else if !self.is_told(key, world.clock.seconds, done) {
                return Some((key, card));
            }
            stale.push(card.text);
        }
        None
    }

    /// Наговорилась ли карточка об этом. Слитки ушли на другое — новая руда после этого снова шаг вперёд.
    fn is_told(&mut self, key: Key, now: f64, done: i32) -> bool {
        let known = self.shown.iter().position(|(known, _)| *known == key);
        let i = known.unwrap_or(self.shown.len());
        if known.is_none() {
            self.shown.push((key, Wait::default()));
        }
        let wait = &mut self.shown[i].1;
        let is_told = wait.is_over(now, done);
        if let Some((_, last)) = &mut wait.0 {
            *last = done;
        }
        is_told
    }

    // ------------------------------------------------------------------ СЛЕДУЮЩАЯ ПОСТРОЙКА

    /// Шаг к предложенной постройке. Поставил или не заинтересовало — карточка вернётся к своему делу, а
    /// в следующий раз предложит другую.
    fn offer_card(&mut self, world: &GameWorld) -> Option<Card> {
        let offer = self.offer?;
        let step = self.offer_step(world, offer);
        let step = step.filter(|step| !self.offered.is_over(world.clock.seconds, step.done));
        if step.is_none() {
            self.turn = offer.place() + 1;
            self.offer = None;
        }
        step.map(|step| step.card)
    }

    fn make_offer(&mut self, world: &GameWorld) {
        self.offer = self.pick_offer(world);
        self.has_invited |= self.offer == Some(Offer::Fair);
        if self.offer == Some(Offer::Scheme) {
            self.scheme.offer(world);
        }
        self.offered = Wait::default();
    }

    /// Шаг к доске склада стоит: предложить постройку, которой во дворе ещё нет.
    fn first(&mut self, world: &GameWorld) -> Option<Card> {
        let (now, item) = (world.clock.seconds, Item::STORAGE);
        // Доска уже сделана — остаётся поставить.
        if world.bag.count_of(item) > 0 {
            self.offer = None;
            return None;
        }
        let done = world.gathered(item);
        // Брёвна и медь нужны и удочке, и складу: пока карточка ведёт к удочке, их прибавка — её шаг, а не
        // повод звать назад.
        if self.offer.is_none() {
            if !self.store.is_over(now, done) {
                return None;
            }
            self.make_offer(world);
        }
        let card = self.offer_card(world);
        if card.is_none() {
            self.store = Wait(Some((now, done)));
        }
        card
    }

    /// Дело `main` идёт, а рядом карточка ведёт двор. Нанятый работник стоит без сундука или копилки — сразу: его
    /// только что позвали. Остальное — когда дело встало: чего не хватает двору или следующая постройка, и снова
    /// дело. А собран груз — сперва котолёт. `done` — сколько в деле сделано.
    fn beside(&mut self, world: &GameWorld, main: Main, done: i32) -> Option<Card> {
        let now = world.clock.seconds;
        if self.main != Some(main) {
            (self.main, self.has_waited) = (Some(main), false);
            self.leave_yard();
        }
        if self.is_yard || main.is_gathering() {
            if let Some((_, card)) = self.yard_step(world, None, true) {
                return Some(card);
            }
        }
        if !self.is_yard {
            if !self.stuck.is_over(now, done) {
                return None;
            }
            (self.is_yard, self.lack, self.offer) = (true, None, None);
            self.has_waited = true;
        }
        let mut card = None;
        if self.offer.is_none() {
            let step = self.yard_step(world, self.lack, false);
            if let Some((key, step)) = step {
                (self.lack, card) = (Some(key), Some(step));
            } else if self.lack.is_none() {
                self.make_offer(world);
            }
        }
        if self.offer.is_some() {
            card = self.offer_card(world);
        }
        if card.is_none() {
            self.leave_yard();
            self.stuck = Wait(Some((now, done)));
        }
        card
    }

    fn leave_yard(&mut self) {
        (self.stuck, self.is_yard, self.lack) = (Wait::default(), false, None);
    }

    /// Котолёт на рейс `to` заправлен и ждёт. Сперва карточка зовёт в него, а не сел котик за [`KEEP`] секунд —
    /// значит, остаётся дома: дальше двор и котолёт идут по очереди. В записи прогона 19.12.2026 «Загрузи котолёт у
    /// доски» висело два с лишним часа: про котолёт котик и так знал, а строил дом.
    fn waits(&mut self, world: &GameWorld, to: Port) -> Option<Card> {
        let main = Main::Ready(to);
        let stays = self.main == Some(main) && self.has_waited;
        let card = if stays {
            let hire = self.hire(world);
            hire.or_else(|| self.scheme.ghost_card(world))
        } else {
            None
        };
        card.or_else(|| self.early(world, !stays))
            .or_else(|| self.beside(world, main, 0))
    }

    // ------------------------------------------------------------------ ВНЕ ОЧЕРЕДИ

    /// Позвать к письму, к шагу истории, чинить помятое, на учёбу или к прилавку, который не видит урожая, не
    /// дожидаясь, пока дело встанет: у занятого котика оно не стоит. Раз в день каждое и на минуту, но не ночью и
    /// не под землёй. Дело сдвинулось или котик идёт, куда позвали, — минута заново. `bound` — котолёт только что готов
    /// и ждёт. Двор тогда молчит, но письмо, новый голос и историю котик увезёт с собой недосказанными: к ним зовут
    /// и тут.
    fn early(&mut self, world: &GameWorld, bound: bool) -> Option<Card> {
        let first = world.knock_card().or_else(|| self.lead(world));
        if first.is_some() {
            return first;
        }
        let (now, day) = (world.clock.seconds, world.clock.day);
        if let Some(call) = self.call {
            let shown = |since| (0.0..CALLS).contains(&(now - since));
            let is_shown = self.since.is_some_and(shown);
            // Даже у готового котолёта снимаем приглашение, если рыбки уже потрачены или в ярмарку вступили.
            let is_moot =
                matches!(call, Call::Fair | Call::Statue) && self.call_step(world, call).is_none();
            let is_tale = matches!(call, Call::Signal | Call::Letter | Call::Story);
            if is_shown && bound && !is_moot && !is_tale {
                return None;
            }
            let step = is_shown.then(|| self.call_step(world, call)).flatten();
            let Some(Step { card, done }) = step else {
                (self.call, self.since) = (None, None);
                return None;
            };
            if self.is_coming(card.at, world.hero.position) || done > self.done {
                (self.done, self.since) = (done.max(self.done), Some(now));
            }
            return Some(card);
        }
        let Some(call) = self.pick_call(world, bound) else {
            self.since = None;
            return None;
        };
        let since = self.since.filter(|&since| since <= now).unwrap_or(now);
        self.since = Some(since);
        let is_deep = || world.is_in_mine(world.here(), DEEP);
        if now - since < WAITS || world.clock.is_night() || is_deep() {
            return None;
        }
        (self.call, self.since) = (Some(call), Some(now));
        match call {
            Call::Signal => {
                self.signal = Some(day);
                let bits = world.fresh_voices();
                if let Some((_, n)) = self
                    .signal_calls
                    .iter_mut()
                    .find(|(known, _)| *known == bits)
                {
                    *n += 1;
                } else {
                    self.signal_calls.push((bits, 1));
                }
            }
            Call::Letter => {
                self.letter = Some(day);
                if let Some(step) = world.letter_step() {
                    self.letter_calls[step.card.have as usize] += 1;
                }
            }
            Call::Story => {
                self.story = Some(day);
                if let Some((part, step)) = world.story_step(&mut self.tale) {
                    self.tale.note(part, step.done, day);
                }
            }
            Call::Mend => {
                self.mend = Some(day);
                self.mend_calls += 1;
            }
            Call::School => self.school = Some(day),
            Call::Shop => self.shop = Some(day),
            Call::Fair => self.has_invited = true,
            Call::Statue => {
                self.statue = Some(day);
                self.statue_calls += 1;
            }
        }
        let step = self.call_step(world, call)?;
        (self.done, self.trail) = (step.done, None);
        self.is_coming(step.card.at, world.hero.position); // Отсюда он и пойдёт.
        Some(step.card)
    }

    /// Снизу подарили росток, и лента тут же говорит: «Загляни!» Карточка ведёт туда же, а не к удочке: до подарка, до
    /// мягкой земли, до первого луча, а раскрылся цветок — до озера, где ждёт лапа. Так же и к семёрке: она зовёт
    /// ночью, а ночь коротка. Дело стоит [`KEEP`] секунд — котик занят своим, и дальше к нему зовут раз в день.
    fn lead(&mut self, world: &GameWorld) -> Option<Card> {
        let Step { card, done } = world.lead_step(&mut self.tale)?;
        let is_told = self.led.is_over(world.clock.seconds, done);
        (!is_told).then_some(card)
    }

    /// Идёт ли котик туда, куда позвали: стал ближе ещё на [`STRIDE`]. Дорога бывает длиннее минуты, а карточка
    /// погаснет на полпути — забудет, куда шёл.
    fn is_coming(&mut self, at: Option<Vec2>, hero: Vec2) -> bool {
        let Some(at) = at else {
            return false;
        };
        let left = at.distance_to(hero);
        let is_same = self.trail.filter(|(known, _)| *known == at);
        let is_closer = is_same.is_some_and(|(_, last)| left <= last - STRIDE);
        if is_same.is_none() || is_closer {
            self.trail = Some((at, left));
        }
        is_closer
    }

    fn pick_call(&mut self, world: &GameWorld, bound: bool) -> Option<Call> {
        let day = Some(world.clock.day);
        let is_due = |calls, last| calls == 0 || last != day && calls < STORY_TIMES;
        if let Some((bits, _)) = world.calls_from_core() {
            let calls = self
                .signal_calls
                .iter()
                .find(|(known, _)| *known == bits)
                .map_or(0, |(_, n)| *n);
            if is_due(calls, self.signal) {
                return Some(Call::Signal);
            }
        }
        let found = world.letter_step().map(|step| step.card.have as usize);
        // Ради письма и летели: оно первое.
        if found.is_some_and(|found| is_due(self.letter_calls[found], self.letter)) {
            return Some(Call::Letter);
        }
        let story = world.story_step(&mut self.tale).map(|(part, _)| part);
        if story.is_some_and(|part| self.tale.is_new(part) || self.story != day) {
            return Some(Call::Story);
        } else if bound {
            return None;
        }
        let is_whole = world.ruins().is_empty();
        if is_whole {
            self.mend_calls = 0;
        }
        if !is_whole && self.mend != day && self.mend_calls < MEND_TIMES {
            Some(Call::Mend)
        } else if self.shop != day && self.shop_step(world).is_some() {
            Some(Call::Shop)
        } else if world.is_fair_card_due() {
            Some(Call::Fair)
        } else if self.school != day && world.school_step().is_some() {
            Some(Call::School)
        } else if self.statue != day
            && self.statue_calls < STATUE_TIMES
            && world.statue_step(true).is_some()
        {
            Some(Call::Statue)
        } else {
            None
        }
    }

    fn call_step(&mut self, world: &GameWorld, call: Call) -> Option<Step> {
        match call {
            Call::Signal => world.signal_step(),
            Call::Letter => world.letter_step(),
            Call::Story => world.story_step(&mut self.tale).map(|(_, step)| step),
            Call::Mend => world.mend_step(),
            Call::School => world.school_step(),
            Call::Shop => self.shop_step(world),
            Call::Fair => world.fair_step(),
            Call::Statue => world.statue_step(false),
        }
    }

    /// Снять прилавок, который далеко от урожая, и поставить его у ящика. А если он так и лежит в рюкзаке,
    /// пока урожай копится, — достать.
    fn shop_step(&mut self, world: &GameWorld) -> Option<Step> {
        let step = |title, text, at, detail: String, done| {
            let card = Card::new(text, Item::STALL, Some(at)).told(detail);
            Some(Step::new(card.titled(title), done))
        };
        let blind = "Прилавок не видит урожай";
        if let Some((shop, chest)) = world.open_shop() {
            let cell = |i: usize| world.buildings[i].cell;
            self.is_taken = false;
            self.crops = chest.map(|chest| middle(cell(chest)));
            let away = apart(cell(shop), cell(chest?));
            let cells = plural(away.into(), ["клетка", "клетки", "клеток"]);
            let detail = format!(
                "До урожая {away} {cells}, а прилавок достаёт на {WORK_CHEST_CELLS}. Перенеси его к ящику"
            );
            return step(blind, "Сними прилавок", middle(cell(shop)), detail, 0);
        }
        if world.bag.count_of(Item::STALL) == 0 {
            return None;
        }
        if let Some(at) = self.crops.filter(|_| self.call == Some(Call::Shop)) {
            if !replace(&mut self.is_taken, true) {
                self.since = Some(world.clock.seconds); // Снял — минута заново.
            }
            return step(blind, TO_CROPS, at, near_crops(), 1);
        }
        self.crops = None; // Прошлый переезд так и не кончился: где урожай теперь, покажут ящики.
        let at = middle(world.buildings[world.idle_harvest()?].cell);
        step("Прилавок лежит в рюкзаке", TO_CROPS, at, near_crops(), 1)
    }

    /// Место ждёт первого работника. Вечером, если ночью придут ниндзя, карточка зовёт к месту, а ночью
    /// ведёт к ближайшему ниндзя. Он идёт за котиком, а расколдованный далеко от места не останется.
    fn hire(&mut self, world: &GameWorld) -> Option<Card> {
        let (clock, hero) = (&world.clock, world.hero.position);
        let is_dusk = clock.is_dusk();
        if !(is_dusk || clock.is_night()) || !world.waits_first(world.uid) {
            return None;
        }
        let card = |text, at, detail: String| {
            let card = Card::new(text, Item::NINJA_STAR, Some(at)).told(detail);
            Some(card.titled("Место ждёт работника"))
        };
        if is_dusk {
            if !world.awaits_ninjas() {
                return None;
            } else if self.evening != Some(clock.day) {
                if self.evenings >= EVENINGS {
                    return None;
                }
                self.evening = Some(clock.day);
                self.evenings += 1;
            }
            let detail = "Ночью придут котики-ниндзя. Расколдуешь — котик останется работать";
            let at = world.vacancy(hero)?;
            return card("Жди ниндзя у рабочего места", at, detail.into());
        }
        let away = |at: &Vec2| at.distance_to(hero);
        let spelled = world.ninjas.iter().filter(|ninja| ninja.is_spelled());
        let near = spelled
            .map(|ninja| ninja.position)
            .filter(|at| away(at) < NEAR);
        let ninja = near.min_by(|a, b| away(a).total_cmp(&away(b)))?;
        let place = world.vacancy(ninja)?;
        // На самом краю он прыгает туда-сюда, и слова менялись бы с каждым прыжком: ведут, пока он не зайдёт за край.
        let slack = if self.leads && !world.bell_only {
            WORKER_HIRE_SLACK
        } else {
            0
        };
        let reach = f64::from(WORKER_HIRE_CELLS - slack) * TILE;
        self.leads = place.distance_to(ninja) > reach;
        if self.leads {
            let detail = format!(
                "Он идёт за тобой. Расколдуй его не дальше {WORKER_HIRE_CELLS} клеток от места"
            );
            return card("Веди ниндзя к рабочему месту", place, detail);
        }
        let detail = "Отбей звёздочку или ударь дважды — котик останется работать";
        card("Расколдуй котика-ниндзя", ninja, detail.into())
    }
}

/// Столько раз за игру карточка зовёт на ярмарку, и не чаще раза в день.
const FAIR_TIMES: i64 = 3;

impl GameWorld {
    /// Можно ли звать котика на ярмарку: туда вступают по желанию, двор за прошлую смену сам принёс, сколько нужно,
    /// а хозяин ещё не вошёл (`_fair_calls`).
    fn calls_to_fair(&self) -> bool {
        let [earned, _] = self.earned_yesterday(self.uid);
        self.has_fair()
            && self.fair_rule() == FairRule::Open
            && self.my_yard().is_none()
            && earned >= FOCUS_MIN.into()
    }

    fn is_fair_card_due(&self) -> bool {
        let farm = self.household(self.uid);
        let is_due =
            |farm: &Household| farm.fair_calls < FAIR_TIMES && farm.fair_day != self.clock.day;
        farm.is_some_and(is_due) && self.calls_to_fair()
    }

    /// Позвала ли карточка только что на ярмарку. Клиент скажет об этом миру командой.
    pub fn take_fair_call(&mut self) -> bool {
        take(&mut self.focus.farm.has_invited)
    }

    /// Карточка позвала на ярмарку. Приглашение прочитали — больше не зовём, решение за хозяином (`fair_opened`).
    pub(in crate::world) fn note_fair_call(&mut self, is_read: bool) {
        let day = self.clock.day;
        if self.household(self.uid).is_none() {
            return;
        }
        let farm = self.household_mut(self.uid);
        if !is_read {
            (farm.fair_calls, farm.fair_day) = (farm.fair_calls + 1, day);
            return;
        }
        farm.fair_calls = FAIR_TIMES;
        let memory = &mut self.focus.farm;
        if memory.offer == Some(Offer::Fair) {
            memory.turn = Offer::Fair.place() + 1;
            memory.offer = None;
        }
        if memory.call == Some(Call::Fair) {
            (memory.call, memory.since) = (None, None);
        }
    }

    fn ask_farm(&mut self, ask: impl FnOnce(&mut Memory, &Self) -> Option<Card>) -> Option<Card> {
        self.settle_waters();
        let mut memory = take(&mut self.focus.farm);
        let card = ask(&mut memory, self);
        self.focus.farm = memory;
        card
    }

    /// Как нанять первого работника, пока ниндзя рядом или вот-вот придут.
    pub(super) fn hire_card(&mut self) -> Option<Card> {
        self.ask_farm(Memory::hire)
    }

    /// Детали схемы, призрак которой котик уже поставил.
    pub(super) fn ghost_card(&mut self) -> Option<Card> {
        self.ask_farm(|memory, world| memory.scheme.ghost_card(world))
    }

    /// Предлагала ли карточка эту страницу тетради: ленте повторять незачем.
    pub fn has_offered_scheme(&self, page: usize) -> bool {
        self.focus.farm.scheme.has_offered(page)
    }

    /// Зов на минуту раз в день, чем бы котик ни был занят.
    pub(super) fn early_card(&mut self) -> Option<Card> {
        self.ask_farm(|memory, world| memory.early(world, false))
    }

    /// Зов или двор, пока заправленный котолёт ждёт. `None` — пора садиться.
    pub(super) fn waiting_card(&mut self, to: Port) -> Option<Card> {
        self.ask_farm(|memory, world| memory.waits(world, to))
    }

    /// Двор рядом с делом `main`, в котором уже сделано `done`.
    pub(super) fn beside_card(&mut self, main: Main, done: i32) -> Option<Card> {
        self.ask_farm(|memory, world| memory.beside(world, main, done))
    }

    /// Двор, пока до склада дело не дошло.
    pub(super) fn yard_card(&mut self) -> Option<Card> {
        self.ask_farm(|memory, world| {
            let step = memory.yard_step(world, None, false);
            step.map(|(_, card)| card).or_else(|| memory.first(world))
        })
    }
}
