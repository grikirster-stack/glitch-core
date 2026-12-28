//! Вражда: раунды, мир и сдача — и что узнаёт о них хозяин, которого не было в игре.

use super::{words, GameWorld};
use crate::fair::{
    Feud, Id, Lane, Outcome, Over, Parting, Phase, Yard, MAX_POINTS, MERCHANT, WINDOW,
};
use alloc::string::String;

impl GameWorld {
    /// Соперник-игрок, который враждует с этим двором.
    fn foe(&self, id: Id) -> Option<&Yard> {
        let rival = self.fair.yard(id)?.feud.rival;
        let foe = self.fair.yard(rival).filter(|_| rival > MERCHANT);
        foe.filter(|foe| foe.feud.rival == id)
    }

    /// Соперники расходятся. `None` — вражды ещё и не было (`_end_pair`).
    pub(super) fn end_pair(&mut self, id: Id, result: Option<Outcome>) {
        let day = self.clock.day;
        let feud = self.fair.yard(id).map(|yard| yard.feud);
        let Some(Feud {
            rival, is_drill, ..
        }) = feud.filter(|feud| feud.rival != 0)
        else {
            return;
        };
        if let Some(foe) = self.foe(id).map(|foe| foe.id) {
            let result = result.map(Outcome::opposite);
            self.fair.yard_mut(foe).finish(result, day);
        } else if rival <= MERCHANT {
            let neighbor = self.fair.yard_mut(rival);
            match result {
                // Флажок соседа висит на вывеске его двора.
                Some(Outcome::Lost) if !is_drill => neighbor.award(),
                // Проиграл — достроится на этом же рассвете.
                Some(Outcome::Won) => neighbor.is_beaten = true,
                _ => {}
            }
        }
        self.fair.yard_mut(id).finish(result, day);
    }

    /// Мир, когда ты не впереди, — это сдача: поражение и флажок сопернику. `left` — двор уходит с ярмарки, ему
    /// самому строка не нужна (`_forfeit`).
    pub(super) fn surrender(&mut self, id: Id, left: bool) {
        let Some(yard) = self.fair.yard(id) else {
            return;
        };
        let (nick, words) = (yard.nick.clone(), words::surrendered(yard));
        if !left {
            self.tell_yard(id, words);
        }
        self.part_ways(
            id,
            Parting {
                nick,
                left,
                is_won: true,
            },
        );
        self.end_pair(id, Some(Outcome::Lost));
    }

    /// Пару закрыл другой игрок: второму — строка, а если его нет, узнает, когда вернётся. О вызове ему потом не
    /// говорят (`_tell_parted`).
    pub(super) fn tell_parted(&mut self, id: Id, left: bool) {
        let Some(yard) = self.fair.yard(id) else {
            return;
        };
        let (nick, phase) = (yard.nick.clone(), yard.feud.phase);
        if phase >= Phase::Ready {
            let is_won = false;
            return self.part_ways(id, Parting { nick, left, is_won });
        }
        let Some(foe) = self.foe(id).map(|foe| foe.id) else {
            return;
        };
        let how = match phase {
            Phase::Sent => "отменён",
            _ => "отклонён",
        };
        self.tell_yard(foe, words::call_ended(how, &nick));
    }

    fn part_ways(&mut self, id: Id, parting: Parting) {
        let Some(foe) = self.foe(id).map(|foe| foe.id) else {
            return;
        };
        if self.is_yard_deserted(foe) {
            self.fair.yard_mut(foe).parting = Some(parting);
        } else {
            self.tell_yard(foe, words::parted(&parting));
        }
    }

    /// Вызов игроку остался без ответа до рассвета: тому, кто звал, — строка (`_tell_unanswered`).
    pub(super) fn tell_unanswered(&mut self, id: Id) {
        let (Some(yard), Some(foe)) = (self.fair.yard(id), self.foe(id)) else {
            return;
        };
        let (caller, asked) = if yard.feud.phase == Phase::Sent {
            (yard, foe)
        } else {
            (foe, yard)
        };
        if caller.feud.phase == Phase::Sent {
            let words = words::call_ended("остался без ответа", &asked.nick);
            self.tell_yard(caller.id, words);
        }
    }

    /// Обе смены закрыты — раунд сыгран. `quietly` — о пропущенных раундах говорят потом, одной строкой
    /// (`_round`).
    pub(super) fn play_round(&mut self, id: Id, quietly: bool) {
        const MOST: i32 = WINDOW as i32 * MAX_POINTS;
        let rival = self.fair.yard(id).map_or(0, |yard| yard.feud.rival);
        let last = |id| self.fair.yard(id).and_then(Yard::last);
        let (Some(ours), Some(theirs)) = (last(id), last(rival)) else {
            return;
        };
        let result = ours.compare(theirs);
        let feud = &mut self.fair.yard_mut(id).feud;
        if feud.rounds == 0 {
            feud.sum = Some([0; 2]);
        }
        if let Some([own, other]) = &mut feud.sum {
            *own = (*own + ours.score).min(MOST);
            *other = (*other + theirs.score).min(MOST);
        }
        feud.rounds += 1;
        feud.wins += i32::from(result.is_gt());
        feud.losses += i32::from(result.is_lt());
        let feud = *feud;
        let sides = [
            (id, [ours.score, theirs.score]),
            (rival, [theirs.score, ours.score]),
        ];
        // Книга соседа о вражде молчит.
        let sides = &sides[..1 + usize::from(rival > MERCHANT)];
        if rival > MERCHANT {
            let other = &mut self.fair.yard_mut(rival).feud;
            (other.rounds, other.wins, other.losses) = (feud.rounds, feud.losses, feud.wins);
            other.sum = feud.sum.map(|[own, other]| [other, own]);
        }
        if feud.rounds < WINDOW as i32 && feud.wins.max(feud.losses) < 2 {
            let winner = if result.is_gt() { ours } else { theirs };
            let is_even = ours.score == theirs.score && result.is_ne();
            let lane = winner.lane.filter(|_| is_even);
            for &(id, [ours, theirs]) in sides.iter().filter(|_| !quietly) {
                self.tell_round(id, ours, theirs, lane);
            }
            return;
        }
        let lead = match feud.wins - feud.losses {
            0 => feud.sum_lead().unwrap_or(0),
            lead => lead,
        };
        let sum = feud.sum.filter(|_| feud.wins == feud.losses && lead != 0);
        let outcome = match lead {
            1.. => Outcome::Won,
            0 => Outcome::Draw,
            _ => Outcome::Lost,
        };
        for (turn, &(id, scores)) in sides.iter().enumerate() {
            let (outcome, sum) = match turn {
                0 => (outcome, sum),
                _ => (outcome.opposite(), sum.map(|[own, other]| [other, own])),
            };
            self.tell_end(id, outcome, scores, sum);
        }
        self.end_pair(id, Some(outcome));
    }

    fn tell_round(&mut self, id: Id, ours: i32, theirs: i32, lane: Option<Lane>) {
        let words = self
            .fair
            .yard(id)
            .map(|yard| words::round(ours, theirs, lane, yard));
        self.tell_yard(id, words.unwrap_or_default());
    }

    /// Чем кончилась вражда и у кого флажок. Хозяина нет — узнает, когда вернётся (`_end_note`).
    fn tell_end(&mut self, id: Id, result: Outcome, scores: [i32; 2], sum: Option<[i32; 2]>) {
        let Some(yard) = self.fair.yard(id) else {
            return;
        };
        if !self.is_yard_deserted(id) {
            let words = words::end(result, scores, sum, yard);
            return self.tell_yard(id, words);
        }
        let Feud {
            rival,
            wins,
            losses,
            is_drill,
            ..
        } = yard.feud;
        // Тренировка флажка не даёт, и вспоминать о ней незачем.
        if !is_drill {
            let nick = self
                .fair
                .yard(rival)
                .map_or(String::new(), |yard| yard.nick.clone());
            let rival = if rival <= MERCHANT { rival } else { 0 };
            self.fair.yard_mut(id).over = Some(Over {
                result,
                wins,
                losses,
                sum: sum.unwrap_or_default(),
                rival,
                nick,
            });
        }
    }

    // ------------------------------------------------------------------ УШЁЛ И ВЕРНУЛСЯ

    /// Этот котик уходит из игры. Смены его двора идут и без него (`disconnect_hero`).
    pub(in crate::world) fn leave_yard(&mut self) {
        let day = self.clock.day;
        if let Some(id) = self.fair.id_of(self.uid) {
            self.fair.cancel_raids(id);
            let yard = self.fair.yard_mut(id);
            yard.gone = Some(day);
            yard.seen_rounds = Some(yard.feud.played());
        }
    }

    /// Игру закрыли при нём: он не уходил, а смены до его возвращения пойдут без него (`restore`).
    pub(in crate::world) fn note_absent(&mut self) {
        for id in self.fair.players() {
            if self.is_yard_deserted(id) {
                let yard = self.fair.yard_mut(id);
                yard.seen_rounds.get_or_insert(yard.feud.played());
            }
        }
    }

    /// Котик вернулся, и ему — всё, что случилось без него, по порядку: вражда идёт — её начал налёт, а мир был со
    /// старым соперником (`reconnect`).
    pub(in crate::world) fn return_to_yard(&mut self) {
        let Some(id) = self.fair.id_of(self.uid) else {
            return;
        };
        self.fair.cancel_raids(id);
        let nick = self.sower.nick.chars().take(crate::fair::NICK).collect();
        let yard = self.fair.yard_mut(id);
        yard.nick = nick;
        let is_at_war = yard.feud.phase >= Phase::Ready;
        let seen = yard.seen_rounds.take();
        let has_missed =
            yard.feud.phase == Phase::Play && seen.is_some_and(|seen| yard.feud.rounds > seen);
        let ended = yard.over.take().map(|over| words::over(&over));
        let ended = ended
            .into_iter()
            .chain(yard.parting.take().map(|parting| words::parted(&parting)));
        let raid = core::mem::take(&mut yard.raid.is_news);
        let raid = raid.then(|| words::raided(yard, is_at_war));
        let rounds = has_missed.then(|| words::rounds_missed(yard));
        let trap = core::mem::take(&mut yard.raid.is_trap_news);
        let trap = trap.then(|| words::trap(&yard.raid.trapped));
        if is_at_war {
            self.said.extend(ended.chain(raid));
        } else {
            self.said.extend(raid.into_iter().chain(ended));
        }
        self.said.extend(rounds.into_iter().chain(trap));
    }
}
