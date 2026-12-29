//! Рассвет на ярмарке (`NeighborFair.dawn`): смена закрыта, раунды сыграны, соседи подросли и зовут на вражду.
//! Пока хозяева были в другом краю, рассветы шли без них, и такие смены закрывают, когда они вернулись.

use super::{words, Bot, FairRule, GameWorld};
use crate::{
    catalog::Machine as Kind,
    fair::{Cash, Id, Lane, Phase, RaidMode, Yard, ANGLER, FOCUS_MIN, MERCHANT, WINDOW},
    math::round,
    world::work::{Rod, Share},
};
use alloc::{string::String, vec::Vec};

/// Столько закрытых смен подряд двор игрока впереди соседа — и тот достраивается.
const GROW_AFTER: i32 = 2;
/// Сосед зовёт двор, чей средний счёт не дальше стольких очков от его собственного, и не чаще раза в
/// столько смен.
const CALL_GAP: i32 = 3;
const CALL_EVERY: i64 = 3;
/// Пропущенных смен закрывают не больше: начатую дома и полное окно.
const MOST_MISSED: i64 = WINDOW as i64 + 1;

/// Чем закрыть смену вместо книги двора, пока хозяева были в другом краю. `None` — эта смена у него не в счёт, а
/// двора, которого тут нет, судят по книге.
type Guess = Vec<(Id, Option<i32>)>;

/// Смена двора закрыта.
struct Closed {
    id: Id,
    score: i32,
    /// В счёт пошёл итог, с которым её уже доигрывали.
    is_repeat: bool,
    /// Рекорд, который она побила.
    record: Option<i32>,
    /// Книга смены: по ней хозяину говорят, почему очков нет.
    cash: Cash,
    /// Она была раундом вражды, и о раунде уже сказано.
    is_round: bool,
}

impl GameWorld {
    /// Рассвет. `is_whole` — ночь прожили на лапах. Проспали её после гибели — смена всё равно в счёт, а защита
    /// после налёта и включение налётов ждут целой ночи.
    pub(in crate::world) fn close_fair_shift(&mut self, is_whole: bool) {
        self.close_fair_shift_of(self.clock.day, is_whole, None);
    }

    fn close_fair_shift_of(
        &mut self,
        day: i64,
        is_whole: bool,
        guess: Option<&Guess>,
    ) -> Vec<Closed> {
        if self.on_paper || day <= self.fair.day {
            return Vec::new();
        }
        let is_next = day == self.fair.day + 1 && self.has_fair();
        let first = self.first_run().filter(|_| is_next);
        self.fair.turn_page(day);
        // Постройки соседей живут и без ярмарки.
        self.tend_yards();
        if self.fair.is_empty() {
            return Vec::new();
        }
        // Дело на новую смену Ириска выбирает раньше, чем вернётся ракета.
        let lane = if self.expects_mail() {
            Lane::Mail
        } else {
            Lane::Stall
        };
        self.fair.yard_mut(MERCHANT).next = lane;
        let host = self.fair.id_of(0);
        let is_open = self.has_fair();
        let mut closed = Vec::new();
        for yard in &mut self.fair.yards {
            let place = match Bot::of(yard.id) {
                Some(bot) => Some(1 + bot as usize),
                None => Some(0).filter(|_| Some(yard.id) == host),
            };
            let known = place.and_then(|place| first?[place]);
            let guess = guess.and_then(|guess| guess.iter().find(|(id, _)| *id == yard.id));
            let guess = guess.map(|&(_, score)| score);
            if is_next && yard.is_ready && (known.is_some() || guess != Some(None)) {
                let now = known.unwrap_or(yard.now());
                let guess = guess.flatten().filter(|_| known.is_none());
                if guess.is_none() {
                    yard.last_focus = now.lane;
                }
                let score = guess.unwrap_or(now.score);
                yard.close(score);
                closed.push(Closed {
                    id: yard.id,
                    score,
                    is_repeat: known.is_some(),
                    record: yard.note_record(),
                    cash: yard.cash,
                    is_round: false,
                });
                // Смена, в которую был налёт, уже шла: под защитой следующая полная.
                yard.raid.rests &= !is_whole || day <= yard.raid.day + 1;
            }
            if is_next && is_whole && yard.raid.mode == RaidMode::Queued {
                yard.raid.mode = RaidMode::On;
            }
            yard.is_ready = is_open;
            yard.cash = Cash::default();
            yard.focus = yard.next;
        }
        if first.is_none() {
            let run = [host, Some(ANGLER), Some(MERCHANT)].map(|id| {
                let done = closed.iter().find(|done| Some(done.id) == id)?;
                self.fair.yard(done.id)?.last()
            });
            self.keep_first_run(day, run);
        }
        // Раунды сравнивают, когда закрыты обе книги.
        let started = self.play_feuds(&mut closed, guess.is_some());
        for id in self.fair.players() {
            let done = closed.iter().find(|done| done.id == id);
            let words = done.and_then(|done| self.shift_words(done, guess.is_some()));
            if let Some(words) = words {
                self.tell_yard(id, words);
            }
            if let Some(&(_, rival)) = started.iter().find(|(ours, _)| *ours == id) {
                let words = words::begins(&self.yard_name(rival));
                self.tell_yard(id, words);
            }
        }
        self.grow_rivals(&closed);
        for id in self.fair.players() {
            let feud = self.fair.yard(id).map(|yard| yard.feud);
            let feud = feud.filter(|feud| feud.phase == Phase::Play);
            if let Some(bot) = feud.and_then(|feud| Bot::of(feud.rival)) {
                self.build_lock(bot);
            }
        }
        // Вызов на давно прошедшую смену сгорел бы без ответа.
        if day == self.clock.day {
            self.call_rivals(day, &closed);
        }
        closed
    }

    /// Вражда каждой пары: вызов без ответа сгорел, принятый начал её, а идёт она — сыгран раунд. Возвращает, у кого
    /// и с кем она началась.
    fn play_feuds(&mut self, closed: &mut [Closed], quietly: bool) -> Vec<(Id, Id)> {
        let mut started = Vec::new();
        for id in self.fair.players() {
            let Some(feud) = self.fair.yard(id).map(|yard| yard.feud) else {
                continue;
            };
            let rival = feud.rival;
            let is_human = rival > MERCHANT;
            if rival == 0 || is_human && id > rival {
                continue;
            }
            match feud.phase {
                Phase::Free => {}
                Phase::Sent | Phase::Offer => {
                    self.tell_unanswered(id);
                    self.end_pair(id, None);
                }
                Phase::Ready => {
                    let pair = [(id, rival), (rival, id)];
                    for (own, other) in pair.into_iter().take(1 + usize::from(is_human)) {
                        self.fair.yard_mut(own).feud.phase = Phase::Play;
                        started.push((own, other));
                    }
                }
                Phase::Play => {
                    let is_ours = |done: &Closed| done.id == id || done.id == rival;
                    if closed.iter().filter(|done| is_ours(done)).count() == 2 {
                        for done in closed.iter_mut().filter(|done| is_ours(done)) {
                            done.is_round = true;
                        }
                        self.play_round(id, quietly);
                    }
                }
            }
        }
        started
    }

    /// Что сказать хозяину о закрытой смене. О пропущенных скажут потом, одной строкой.
    fn shift_words(&self, done: &Closed, quietly: bool) -> Option<String> {
        let yard = self.fair.yard(done.id)?;
        match done.record {
            _ if done.is_repeat && !quietly => Some(words::repeated(done.score)),
            Some(before) => Some(words::record(yard.best, before)),
            None if quietly || done.is_round => None,
            None if done.score == 0 => Some(self.zero_words(self.fair.owner(done.id)?, &done.cash)),
            None => Some(words::closed(done.score)),
        }
    }

    /// Смена без очков: почему так вышло и с чего начать. Причина одна, первая по порядку (`zero_line`).
    fn zero_words(&self, owner: i64, cash: &Cash) -> String {
        let counted = cash.tally(Lane::Pond).counted;
        if counted > 0 {
            return words::wages_ate(counted, cash.wages);
        }
        let ours = |i: &usize| self.owner(*i) == Some(owner);
        let mine: Vec<usize> = (0..self.buildings.len()).filter(ours).collect();
        let is = |kind| mine.iter().any(|&i| self.buildings[i].kind == kind);
        let rods = mine.iter().filter_map(|&i| Some((i, self.rod(i)?)));
        let has_rods = rods.clone().next().is_some();
        let fishers =
            rods.filter(|&(i, _)| self.workplace(i).is_some_and(|rod| rod.worker.is_some()));
        let fishers: Vec<&Rod> = fishers.map(|(_, rod)| rod).collect();
        let (has_shop, has_mail) = (is(Kind::Stall), is(Kind::Mail));
        let [_, sold] = self.earned_yesterday(owner);
        let why = if has_shop && sold > 0 {
            return words::sold_by_hand(sold);
        } else if !fishers.is_empty() && fishers.iter().all(|rod| rod.has_pond() && rod.fish < 1) {
            "в воде нет рыбы. Подойди к удочке и выпусти двух рыбок из копилки."
        } else if has_shop && fishers.is_empty() {
            "прилавок ничего не продал. Положи заказ в сундук рядом с ним."
        } else if has_shop || has_mail || !fishers.is_empty() {
            "рыбок не пришло. Что мешает — строки с «?» в журнале хозяйства."
        } else if has_rods && self.has_guests() {
            "у удочки нет рыбака. Котик придёт к ней на рассвете — и будет ловить сам."
        } else if has_rods {
            "у удочки нет рыбака. Расколдуй ночью котика — он будет ловить сам."
        } else if self.has_pond_weather() {
            "зачёт дают рыбки с пруда, прилавка и почты. Начни с удочки у пруда и копилки рядом."
        } else {
            "зачёт дают рыбки с прилавка и почты. Начни с них."
        };
        words::no_score(why)
    }

    // ------------------------------------------------------------------ СОСЕДИ

    /// Соперник растёт: двор игрока две закрытые смены подряд впереди него по среднему счёту или выиграл у него
    /// вражду. Построить негде — попробует на следующем рассвете (`_grow_rivals`).
    fn grow_rivals(&mut self, closed: &[Closed]) {
        let is_closed = |id| closed.iter().any(|done| done.id == id);
        for bot in Bot::ALL {
            let step = self.yard_level(bot);
            if !is_closed(bot.id()) || step == bot.levels() {
                continue;
            }
            let score = self.fair.yard(bot.id()).map_or(0, Yard::rating);
            let mut players = self.fair.yards.iter().filter(|yard| !yard.is_neighbor());
            let is_behind = players.any(|yard| is_closed(yard.id) && yard.rating() > score);
            let yard = self.fair.yard_mut(bot.id());
            yard.behind = if is_behind { yard.behind + 1 } else { 0 };
            let is_due = yard.behind >= GROW_AFTER || yard.is_beaten;
            if !is_due || !self.grow_yard(bot, step) {
                continue;
            }
            let yard = self.fair.yard_mut(bot.id());
            (yard.behind, yard.is_beaten) = (0, false);
            for id in self.fair.players() {
                self.tell_yard(id, bot.growth(step).into());
            }
        }
    }

    /// Сосед сам зовёт на вражду двор, который ему ровня: чей счёт ближе, а при равенстве — сильнейший. Сразу после
    /// вражды или отказа не зовёт (`_bot_calls`).
    fn call_rivals(&mut self, day: i64, closed: &[Closed]) {
        for id in self.fair.players() {
            let Some(yard) = self.fair.yard(id) else {
                continue;
            };
            let is_calm = yard.feud.calm.is_some_and(|calm| day < calm + CALL_EVERY);
            if self.is_yard_deserted(id)
                || !closed.iter().any(|done| done.id == id)
                || yard.feud.phase != Phase::Free
                || yard.history.len() < WINDOW
                || is_calm
            {
                continue;
            }
            let mine = yard.rating();
            let ready = Bot::ALL.into_iter().filter_map(|bot| {
                let yard = self.fair.yard(bot.id())?;
                let score = yard.rating();
                let gap = (score - mine).abs();
                let fits = yard.history.len() >= WINDOW && gap <= CALL_GAP;
                fits.then_some((gap, core::cmp::Reverse(score), bot))
            });
            let Some((.., bot)) = ready.min_by_key(|&(gap, score, _)| (gap, score)) else {
                continue;
            };
            let words = if yard.feud.beaten == bot.id() {
                words::rematch(bot.name())
            } else {
                words::call(bot.name())
            };
            let yard = self.fair.yard_mut(id);
            yard.offer(bot.id(), Phase::Offer);
            (yard.feud.is_called, yard.feud.calm) = (true, Some(day));
            self.tell_yard(id, words);
        }
    }

    // ------------------------------------------------------------------ ПРИГЛАШЕНИЕ

    /// Двор впервые сам принёс за смену три рыбки — хозяину строка о ярмарке, одна за игру. Где она правило мира,
    /// он в неё сразу и входит, и начавшаяся смена уже в счёт (`invite_line`).
    pub(in crate::world) fn invite_to_fair(&mut self) -> Option<String> {
        let [earned, _] = self.earned_yesterday(self.uid);
        let is_new = self
            .household(self.uid)
            .is_some_and(|farm| !farm.is_invited);
        if !is_new
            || !self.has_fair()
            || self.fair.id_of(self.uid).is_some()
            || earned < FOCUS_MIN.into()
        {
            return None;
        }
        let is_rule = self.fair_rule() == FairRule::Fair;
        if is_rule {
            if !self.make_room() || !self.found_fair() {
                return None;
            }
            self.enter_fair();
            for yard in &mut self.fair.yards {
                yard.is_ready = true;
            }
        }
        self.household_mut(self.uid).is_invited = true;
        let words = if is_rule {
            words::ENTERED
        } else {
            words::INVITED
        };
        Some(words.into())
    }

    // ------------------------------------------------------------------ КОТОЛЁТ

    /// Хозяева вернулись, а рассветы прошли без них. Смена, начатая дома, закрывается всегда: во вражде — и с
    /// нулём. Следующие закрывает двор, который заработал без хозяина, а нет — эти смены не в счёт, и вражда ждёт.
    /// Соседи приносят столько, сколько обычно (`catch_up`). `shares` — что дворы заработали за `dawns` рассветов.
    pub(in crate::world) fn catch_up(&mut self, shares: &[Share], dawns: i32) {
        let today = self.clock.day;
        if today <= self.fair.day {
            return;
        }
        if self.fair.is_empty() || !self.has_fair() {
            self.fair.day = today;
            return;
        }
        let per_shift = |count: i32| round(f64::from(count) / f64::from(dawns.max(1)));
        let players = self.fair.players();
        let rounds = |world: &Self| -> Vec<i32> {
            let rounds = |id: &Id| world.fair.yard(*id).map_or(0, |yard| yard.feud.played());
            players.iter().map(rounds).collect()
        };
        let before = rounds(self);
        let shifts = (today - self.fair.day).min(MOST_MISSED);
        self.fair.day = today - shifts;
        let mut missed: Vec<Closed> = Vec::new();
        for shift in 0..shifts {
            let mut guess = Guess::new();
            for yard in &mut self.fair.yards {
                if yard.is_neighbor() {
                    let usual = yard.rating().max(yard.now().score);
                    let is_known = usual > 0 || !yard.history.is_empty();
                    guess.push((yard.id, is_known.then_some(usual)));
                    continue;
                }
                let owner = self.fair.members.iter().find(|&&(_, id)| id == yard.id);
                let ours = |share: &&Share| owner.is_some_and(|&(uid, _)| uid == share.owner);
                // Смену, начатую дома, не удваиваем: в счёт идёт большее из книги и смены на бумаге.
                if let Some(share) = shares.iter().find(ours) {
                    let catch = &mut yard.cash.income[Lane::Pond as usize];
                    *catch = (*catch).max(per_shift(share.caught));
                    yard.cash.wages = yard.cash.wages.max(per_shift(share.pay));
                }
                let is_due = shift == 0 && yard.feud.phase == Phase::Play;
                if !is_due && yard.now().score == 0 {
                    guess.push((yard.id, None));
                }
            }
            missed.extend(self.close_fair_shift_of(self.fair.day + 1, false, Some(&guess)));
        }
        let after = rounds(self);
        for (i, id) in self.fair.players().into_iter().enumerate() {
            let scores = missed.iter().filter(|done| done.id == id);
            let scores: Vec<i32> = scores.map(|done| done.score).collect();
            if !scores.is_empty() {
                self.tell_yard(id, words::missed(&scores));
            }
            if after[i] > before[i] {
                let words = self.fair.yard(id).map(words::rounds_missed);
                self.tell_yard(id, words.unwrap_or_default());
            }
        }
    }
}
