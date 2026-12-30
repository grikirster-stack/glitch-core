//! Сводка: на какой цели он застрял, на что ушло время, что сделал и откуда у него рыбки. Стоит она в конце
//! файла, сколько бы прогон ни длился.

use super::{
    super::{Afar, GameWorld, KnockStage as Stage, StarPhase},
    clock,
    goals::Goal,
    many,
    words::{CELLS, TIMES},
    Busy, Chore, Day, Record, Run, Sum, SECOND, WALKED,
};
use crate::{afar::Name, echo::song::EXTRA, lore::LETTER_COUNT, words::capital};
use alloc::{format, string::String, vec::Vec};
use core::cmp::Reverse;

/// Столько целей и столько имён каждого дела помещается в сводку.
const GOALS: usize = 12;
const NAMES: usize = 8;

/// Раздел сводки. Пустого в ней нет.
fn section(title: &str, rows: Vec<String>) -> Option<String> {
    (!rows.is_empty()).then(|| format!("{title}\n\n{}", rows.join("\n")))
}

/// Таблица: шапка «| занятие | время |» и строки под ней.
fn table(head: &str, rows: Vec<String>) -> Vec<String> {
    if rows.is_empty() {
        return rows;
    }
    let columns = head.matches('|').count() - 1;
    let rule = "|---".repeat(columns) + "|";
    [head.into(), rule].into_iter().chain(rows).collect()
}

/// На чём остановилось знакомство со звездой, которая стучит сейчас. `is_there` — котик уже прилетел к ней.
fn star_words(afar: &Afar, is_there: bool) -> Option<String> {
    let name = afar.name().map(Name::title).unwrap_or_default();
    Some(match afar.phase {
        StarPhase::Quiet => return None,
        StarPhase::Calls => "звезда стучит и ждёт ответа".into(),
        StarPhase::Hears => "звезда ждёт имени".into(),
        StarPhase::Named if is_there => format!("с котёнком звезды «{name}» ещё не подружился"),
        StarPhase::Named => format!("звезда «{name}» ждёт в гости"),
        StarPhase::Found => format!("колокольчик «{name}» ещё не на дереве"),
    })
}

/// Сколько это процентов.
fn share(part: i64, all: i64) -> i64 {
    (100 * part + all / 2) / all.max(1)
}

impl Record {
    /// Что за мир и как в нём играют: две строки шапки файла.
    pub fn head(world: &GameWorld) -> [String; 2] {
        let (name, day) = (world.harbour_words(), world.clock.day);
        let mode = match &world.mission {
            Some(mission) => format!("глава «{}»", mission.chapter.book().title),
            None if world.is_workshop() => "мастерская (всё есть, целей и налётов нет)".into(),
            None => "свободная игра".into(),
        };
        // Номер — тот же, что в карточке мира: у дальнего края и у звезды он от дома.
        let number = world.home;
        [format!("мир: {name}, день {day}, номер {number}"), mode]
    }

    /// Докуда он дошёл в истории «Отзовись!»: «росток взят, цветок раскрылся, имён за озером 2 из 7».
    /// `None` — здесь никто не стучит: это мастерская, глава или «Мир дня». Так же и в дальнем краю, если
    /// котик дома уже бывал, но ничего оттуда не принёс.
    pub fn tale(world: &GameWorld) -> Option<String> {
        if !world.has_saga() && !world.is_star() {
            return None;
        }
        let knock = match world.knock.stage {
            Stage::Quiet => "снизу ещё не стучали",
            Stage::Called => "на стук ещё не ответил",
            Stage::Answered => "на стук ответил",
            Stage::Gift => "росток ждёт под колокольчиком",
            Stage::Done => "росток взят",
        };
        let song = &world.echo.song;
        let names = (song.color != 0).then(|| song.words.len() + 1);
        let whole = |&land: &u8| world.diary.is_whole(land);
        let letters = Some((0..LETTER_COUNT).filter(whole).count()).filter(|&count| count > 0);
        let (friends, name) = (world.afar.count(), world.afar.name());
        let is_there = name.is_some() && world.star_name() == name;
        let parts = [
            // Стучат снизу только дома, и помнят об этом там же.
            world.has_prologue().then(|| knock.into()),
            world
                .longs_home()
                .then(|| "ждёт в Мурграде, а котик там ещё не был".into()),
            world.has_bloomed().then(|| "цветок раскрылся".into()),
            names.map(|count| format!("имён за озером {count} из {}", EXTRA + 1)),
            letters.map(|count| format!("писем семёрки {count} из {LETTER_COUNT}")),
            world.heard_eighth().then(|| "восьмой на перекличке".into()),
            (song.gift != 0).then(|| "семечко у рощи посажено".into()),
            (friends > 0).then(|| format!("друзей среди звёзд {friends}")),
            world
                .has_premiere()
                .then(|| "сказка ждёт в кукольном театре".into()),
            star_words(&world.afar, is_there),
        ];
        let parts: Vec<String> = parts.into_iter().flatten().collect();
        (!parts.is_empty()).then(|| parts.join(", "))
    }

    /// Всё, что было до сих пор.
    pub fn summary(&self, world: &GameWorld) -> String {
        let finds = self.finds.iter();
        let finds = finds.map(|(at, name)| format!("{} {name}", clock(*at)));
        let finds = Some(finds.collect::<Vec<_>>().join(" · "));
        let finds = finds.filter(|finds| !finds.is_empty());
        let deaths = self.deaths.iter();
        let deaths = deaths.map(|(_, words)| format!("- {words}"));
        let gist = self.gist().map(|words| capital(&words) + ".");
        let parts = [
            Some(self.outcome()),
            Self::tale(world).map(|words| format!("История: {words}.")),
            section("## Сколько висела каждая цель", self.goal_rows()),
            section("## Что ребёнок делал", gist.into_iter().collect()),
            section("### На что ушло время", self.time_rows()),
            section("### Что делал", self.deed_rows()),
            section("### Рыбки", self.fish_rows(world)),
            section("### Где был", self.place_rows()),
            section("### Гибели", deaths.collect()),
            section("### Впервые в лапах", finds.into_iter().collect()),
        ];
        let parts: Vec<String> = parts.into_iter().flatten().collect();
        parts.join("\n\n")
    }

    fn outcome(&self) -> String {
        let (goals, rest) = (self.goals.all.len(), self.rest);
        let mut words = format!("Итог: {} игры, целей {goals}", clock(self.now));
        words += &format!(", простоев от 20 с — {}", rest.count);
        if rest.count > 0 {
            words += &format!(" (самый долгий {})", clock(rest.most));
        }
        words += &format!(", гибелей {}", self.deaths.len());
        if self.away.count > 0 {
            let times = many(self.away.count, TIMES);
            words += &format!(", окно в фоне {times} ({})", clock(self.away.steps));
        }
        words + "."
    }

    /// Дольше всего висевшие — первыми: на них он и застрял.
    fn goal_rows(&self) -> Vec<String> {
        let goals = self.goals.all.iter().filter(|goal| goal.steps >= SECOND);
        let mut goals: Vec<&Goal> = goals.collect();
        goals.sort_by_key(|goal| Reverse(goal.steps));
        let row = |goal: &&Goal| {
            let times = (goal.times > 1).then(|| format!(" ({})", many(goal.times, TIMES)));
            let (text, held) = (&goal.text, clock(goal.steps));
            format!("- «{text}» — {held}{}", times.unwrap_or_default())
        };
        let more = goals.len().saturating_sub(GOALS);
        let more = (more > 0).then(|| format!("- и ещё целей: {more}"));
        let rows = goals.iter().take(GOALS).map(row);
        rows.chain(more).collect()
    }

    /// На что ушло время, самое долгое первым: занятие и его секунды.
    pub(super) fn busy(&self) -> Vec<(Busy, i64)> {
        let busy = Busy::ALL.map(|busy| (busy, self.spent[busy as usize]));
        let mut busy = Vec::from(busy);
        busy.retain(|&(_, seconds)| seconds > 0);
        busy.sort_by_key(|&(_, seconds)| Reverse(seconds));
        busy
    }

    /// «больше всего — копал (45 %) и ходил (30 %); дольше всего подряд — копал 1:20 (с 3:05)».
    /// `None` — он только стоял.
    pub(super) fn gist(&self) -> Option<String> {
        let all = self.spent.iter().sum();
        let busy = self.busy().into_iter();
        let busy = busy.filter(|&(busy, _)| busy != Busy::Stood).take(2);
        let word =
            |(busy, seconds): (Busy, i64)| format!("{} ({} %)", busy.word(), share(seconds, all));
        let most = busy.map(word).collect::<Vec<_>>().join(" и ");
        let Run {
            busy,
            seconds,
            since,
        } = self.longest;
        let (word, held, since) = (busy.word(), clock(seconds * SECOND), clock(since));
        (!most.is_empty()).then(|| {
            format!("больше всего — {most}; дольше всего подряд — {word} {held} (с {since})")
        })
    }

    fn time_rows(&self) -> Vec<String> {
        let all = self.spent.iter().sum();
        let row = |(busy, seconds): (Busy, i64)| {
            let (word, held) = (busy.word(), clock(seconds * SECOND));
            format!("| {word} | {held} | {} % |", share(seconds, all))
        };
        let rows = self.busy().into_iter().map(row);
        table("| занятие | время | доля |", rows.collect())
    }

    fn deed_rows(&self) -> Vec<String> {
        let mut rows = self.total.words(&Chore::TOTAL, NAMES);
        let mut windows = self.windows.clone();
        if let Some((name, since)) = self.window {
            windows.add(name, self.now - since);
        }
        let windows = windows.ranked().into_iter();
        let windows = windows.map(|(name, steps)| format!("{name} {}", clock(steps)));
        let windows = windows.collect::<Vec<_>>().join(", ");
        if !windows.is_empty() {
            rows.push(format!("окна: {windows}"));
        }
        if self.path >= 1.0 {
            rows.push(format!("прошёл {}", many(self.path as i64, WALKED)));
        }
        rows.iter().map(|row| format!("- {row}")).collect()
    }

    /// Откуда рыбки, на что ушли и как было по дням. Переложенные из копилки — не доход.
    fn fish_rows(&self, world: &GameWorld) -> Vec<String> {
        let Some(today) = self.day(world, world.clock.day) else {
            return Vec::new();
        };
        let paid = |sum: &Sum| match sum.is_empty() {
            true => "0".into(),
            false => sum.paid(),
        };
        let total = |chore| self.total.of(chore);
        let mut rows = Vec::from([
            format!("- заработал {}", paid(total(Chore::Earn))),
            format!("- потратил {}", paid(total(Chore::Spend))),
        ]);
        let moved = self.total.words(&[Chore::Move], NAMES);
        rows.extend(moved.iter().map(|words| format!("- {words}")));
        rows.push(String::new());
        let row = |day: &Day, note: &str| {
            let (number, purse) = (day.number, day.purse);
            let (came, gone) = (day.came.total(), day.gone.total());
            let farm = day.farm.as_deref().unwrap_or("—");
            format!("| {number}{note} | {came} | {gone} | {purse} | {farm} |")
        };
        let days = self.days.iter().map(|day| row(day, ""));
        let days = days.chain([row(&today, " (не кончен)")]);
        let head = "| день | пришло | ушло | в кошельке | хозяйство |";
        rows.extend(table(head, days.collect()));
        rows
    }

    fn place_rows(&self) -> Vec<String> {
        let places = self.places.ranked().into_iter();
        let row =
            |(place, seconds): (&str, i64)| format!("| {place} | {} |", clock(seconds * SECOND));
        let mut rows = table("| место | время |", places.map(row).collect());
        if self.deepest > 0 {
            let depth = many(self.deepest.into(), CELLS);
            rows.push(String::new());
            rows.push(format!("Глубже всего — {depth} под травой."));
        }
        rows
    }
}
