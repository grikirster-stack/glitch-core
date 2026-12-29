//! Ярмарка соседей на доске: как идёт смена, чего не хватает до обгона или до раунда, вражда, дело на завтра и
//! таблица дворов (`_fair_section` из scripts/world/farm_board.gd).

use super::{Deal, Mark, Row, Section, Yard};
use crate::{
    catalog::{
        balance::{FISH_MIN, WORKER_PAY},
        Item,
    },
    fair::{
        self, best_shift, is_drill, rating, shift_goal, with_shift, Cash, Feud, Id, Lane, Outcome,
        Phase, Plan, RaidMode, Shift, Tally, ALL_LANES, FOCUS_MIN, FOCUS_POINTS, INCOME_CAP,
        LIGHT_NEED, LIGHT_POINTS, MERCHANT, POINTS_PER_FISH, RAID_MOST, WINDOW,
    },
    world::{
        work::{
            mail::Service,
            stall::Trade,
            words::{fishes, signed},
            Duty, GameWorld, Why,
        },
        Bot, FairAct, FairRule,
    },
};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

const TITLE: &str = "ЯРМАРКА";
const PULL: &str = "К удочке";
const ROCKET: &str = "Ракета";

/// Двор в таблице ярмарки.
#[derive(Clone, Debug, PartialEq)]
pub struct Rank {
    pub id: Id,
    pub name: String,
    /// Место. Ноль — смен он ещё не закрывал или очков нет ни у кого.
    pub place: usize,
    /// Средний счёт за последние смены, сами смены и последняя из них.
    pub score: i32,
    pub history: Vec<i32>,
    pub last: Option<Shift>,
    pub is_own: bool,
    /// Уже враждует или вызван.
    pub is_busy: bool,
    /// Хозяин не в игре.
    pub is_away: bool,
}

/// Что в хозяйстве сейчас может принести рыбок до рассвета.
struct Chance<'a> {
    yard: &'a Yard,
    night: bool,
    /// Удочка, у которой ловит или может встать рыбак.
    rod: Option<usize>,
    /// Прилавок котика открыт, и продать с него есть кому.
    is_open: bool,
    sells: bool,
}

impl Lane {
    pub fn title(self) -> &'static str {
        match self {
            Self::Pond => "Пруд",
            Self::Stall => "Прилавок",
            Self::Mail => "Почта",
        }
    }

    fn icon(self) -> Item {
        match self {
            Self::Pond => Item::WORK_ROD,
            Self::Stall => Item::STALL,
            Self::Mail => Item::MAIL_PAD,
        }
    }
}

impl Rank {
    fn is_warming(&self) -> bool {
        self.history.is_empty()
    }
}

/// Строка-кнопка ярмарки.
fn action(title: &str, words: impl Into<String>, act: FairAct) -> Row {
    Row::button(title.to_owned(), words.into(), Some(Deal::Fair(act)))
}

/// «Пруд +2, Прилавок +1».
fn payouts(added: [i32; 3]) -> String {
    let lanes = Lane::ALL.into_iter().zip(added);
    let lanes = lanes.filter(|&(_, more)| more > 0);
    let lanes: Vec<String> = lanes
        .map(|(lane, more)| format!("{} +{more}", lane.title()))
        .collect();
    lanes.join(", ")
}

/// Сколько соперник приносит за смену и сколько ты: без этого вызов в первый же день был проигрышем
/// наверняка.
fn odds(rival: &Rank, ours: &[i32]) -> Option<String> {
    let (name, score) = (&rival.name, rival.score);
    if rival.is_warming() {
        None
    } else if ours.is_empty() {
        Some(format!(
            "{name}: {score} очк. за смену, у тебя смен ещё не было"
        ))
    } else {
        let mine = rating(ours);
        Some(format!("{name}: {score} очк. за смену, у тебя {mine}"))
    }
}

fn drill_ahead(name: &str) -> String {
    format!("{name} намного слабее. Такая вражда — тренировка: флажка за неё нет.")
}

impl GameWorld {
    /// Дворы ярмарки по местам, а кто смен ещё не закрывал — в конце. Очков поровну — и место одно.
    pub fn fair_ranks(&self) -> Vec<Rank> {
        let own = self.fair.id_of(self.uid);
        let nicks = self.fair.yards();
        let nicks = nicks.filter(|yard| yard.id > MERCHANT && Some(yard.id) != own);
        let nicks: Vec<&str> = nicks.map(|yard| yard.nick.as_str()).collect();
        let name = |yard: &fair::Yard| {
            let nick = yard.nick.as_str();
            let is_bots = |bot: Bot| bot.name() == nick;
            if Some(yard.id) == own {
                return "Ты".to_owned();
            } else if let Some(bot) = Bot::of(yard.id) {
                return bot.name().to_owned();
            }
            let same = nicks.iter().filter(|&&other| other == nick).count();
            if same > 1 || nick.is_empty() || Bot::ALL.into_iter().any(is_bots) {
                format!("{nick} #{}", yard.id)
            } else {
                nick.to_owned()
            }
        };
        let ranks = self.fair.yards().map(|yard| Rank {
            id: yard.id,
            name: name(yard),
            place: 0,
            score: yard.rating(),
            history: yard.history.clone(),
            last: yard.last(),
            is_own: Some(yard.id) == own,
            is_busy: !yard.feud.is_free(),
            is_away: self.is_yard_deserted(yard.id),
        });
        let mut ranks: Vec<Rank> = ranks.collect();
        ranks.sort_by_key(|rank| (rank.is_warming(), core::cmp::Reverse(rank.score), rank.id));
        let scored = ranks.iter().filter(|rank| !rank.is_warming()).count();
        let best = ranks.first().map_or(0, |rank| rank.score);
        for i in 0..scored {
            ranks[i].place = match i.checked_sub(1).map(|i| &ranks[i]) {
                _ if scored == 1 || best == 0 => 0,
                Some(above) if above.score == ranks[i].score => above.place,
                _ => i + 1,
            };
        }
        ranks
    }

    /// Текст для карточки рассвета (FarmBoard.recap_line). У гостя таблица
    /// может прийти уже после смены дня, поэтому берём её при показе карточки.
    pub fn fair_recap(&self) -> String {
        let Some(me) = self.my_yard().filter(|_| self.has_fair()) else {
            return String::new();
        };
        let ranks = self.fair_ranks();
        let Some(own) = ranks.iter().find(|row| row.is_own) else {
            return String::new();
        };
        let last = |row: &Rank| row.history.last().copied().unwrap_or(0);
        let feud = &me.feud;
        let (wins, losses) = (feud.wins, feud.losses);
        if let Some(rival) = ranks.iter().find(|row| !row.is_own && row.id == feud.rival) {
            let name = &rival.name;
            match feud.phase {
                Phase::Play if feud.rounds == 0 => {
                    return format!("Вражда началась · {name}. Сегодня первый раунд");
                }
                Phase::Play => {
                    return format!(
                        "Вражда · {name}: очки {}–{}, победы {wins}–{losses}",
                        last(own),
                        last(rival)
                    );
                }
                Phase::Offer if feud.is_called => {
                    return format!("{name} вызывает тебя на вражду — ответь в журнале");
                }
                _ => {}
            }
        }
        // После последнего раунда соперник уже убран из книги.
        if feud.phase == Phase::Free && feud.calm == Some(self.clock.day) {
            match feud.result {
                Some(Outcome::Won) => return format!("Вражда выиграна! Победы {wins}–{losses}"),
                Some(Outcome::Lost) => return format!("Вражда проиграна: победы {wins}–{losses}"),
                Some(Outcome::Draw) => return format!("Вражда вничью: победы {wins}–{losses}"),
                Some(Outcome::Peace) | None => {}
            }
        }
        if own.place == 0 {
            return String::new();
        }
        format!(
            "Ярмарка: место {} из {} · за смену {} очк.",
            own.place,
            ranks.len(),
            last(own)
        )
    }

    /// Вход на ярмарку. В мире, где она для всех, двор войдёт в неё и сам: кнопка — чтобы раньше.
    pub(super) fn fair_door(&self) -> Option<Row> {
        let (title, words) = if self.fair_rule() == FairRule::Fair {
            (
                "Вступить сейчас",
                "Принесёт двор 3 рыбки за смену — войдёт в ярмарку сам.",
            )
        } else {
            (
                "Включить ярмарку",
                "Кто больше рыбок за смену — ты или соседи? Вступают насовсем.",
            )
        };
        let is_out = self.has_fair() && self.my_yard().is_none();
        is_out.then(|| action(title, words, FairAct::Join))
    }

    /// Раздел ярмарки. `None` — двора котика на ней нет.
    pub(super) fn fair_section(&self, yard: &Yard) -> Option<Section> {
        let me = self.my_yard().filter(|_| self.has_fair())?;
        let ranks = self.fair_ranks();
        let feud = &me.feud;
        let rival = ranks.iter().find(|rank| rank.id == feud.rival);
        let first = self.first_run().and_then(|[own, ..]| own);
        let mut rows = self.shift_rows(me, first);
        let hint = match first {
            Some(_) => Vec::new(),
            None => self.round_rows(me, rival, yard),
        };
        if me.is_ready && hint.is_empty() && first.is_none() {
            rows.extend(self.rank_hint(me, &ranks, yard).map(Row::tip));
        }
        if self.is_open_to_friends() {
            rows.extend(self.raid_rows(me));
        }
        rows.extend(raid_words(&me.raid).into_iter().map(Row::tip));
        let is_at_war = feud.phase == Phase::Play;
        let night_feud = is_at_war && feud.rival <= MERCHANT && self.danger() > 0.0;
        if let Some(rival) = rival {
            self.feud_rows(me, rival, hint.clone(), night_feud, &mut rows);
        } else if let Some(result) = feud.result {
            rows.push(Row::tip(result_words(result, feud)));
        }
        rows.extend(self.mark_rows(me, night_feud).into_iter().map(Row::tip));
        rows.extend(self.focus_rows(me, rival, yard));
        let is_blind = hint.is_empty() || rival.is_none_or(Rank::is_warming);
        if me.focus == Lane::Pond && me.cash.income[0] < INCOME_CAP && is_blind {
            rows.push(self.pond_row(&yard.places));
        }
        if feud.phase < Phase::Ready && !self.fair.has_traded(self.uid) {
            let words = "2 пшеницы на яблоко у ярмарки · раз за смену";
            rows.push(action("Обменять", words, FairAct::Trade));
        }
        // Общие правила — тем, кто ещё выбирает: во вражде раздел и так длинный.
        if !is_at_war {
            rows.push(Row::tip(
                "Вражда до двух побед или трёх смен. Сравниваем очки каждой смены. На время вражды обмен закрыт. \
                 Приз — флажок.",
            ));
        }
        if feud.phase != Phase::Free {
            rows.push(Row::tip(
                "Если очки равны и оба получили бонус, пруд побеждает прилавок, прилавок — почту, а почта — пруд.",
            ));
        }
        for rank in &ranks {
            self.rank_rows(me, rank, &mut rows);
        }
        if !is_at_war {
            rows.push(Row::tip(format!(
                "Место — по среднему за три смены. С каждого дела в зачёт идут до {INCOME_CAP} рыбок. После зарплат \
                 каждая из них даёт {POINTS_PER_FISH} очка. Бонус выбранного дела: +{FOCUS_POINTS} за выручку от \
                 {FOCUS_MIN} рыбок при положительном зачёте."
            )));
            rows.push(Row::tip(format!(
                "Автоматика: +{LIGHT_POINTS} очка за смену в плюсе, если датчик «ЯЩИК» или «ПУСТО» сам сменил приказ \
                 котику или заводной котик по лучу довёз груз — всего {LIGHT_NEED} раза."
            )));
        }
        let note = format!("Флажки · {}", me.flags);
        Some(Section::new(TITLE, note, rows))
    }

    /// Книга смены и что она принесёт (`_fair_finances`).
    fn shift_rows(&self, me: &fair::Yard, first: Option<Shift>) -> Vec<Row> {
        let Cash { income, wages, .. } = me.cash;
        let [pond, stall, mail] = income;
        let tally = me.cash.tally(me.focus);
        let status = if me.is_ready {
            "Сегодня"
        } else {
            "Разминка до рассвета"
        };
        let mut rows = vec![Row::tip(format!(
            "{status} · пруд +{pond}, прилавок +{stall}, почта +{mail}, зарплаты −{wages}. Остаток: {}.",
            signed(tally.net)
        ))];
        if !me.is_ready {
            return rows;
        }
        if let Some(Shift { score, .. }) = first {
            rows.push(Row::tip(format!(
                "Эта смена уже была сыграна. В счёт пойдёт первый итог: {score} очк. Сегодня можно спокойно строить."
            )));
            return rows;
        }
        let Tally {
            score,
            counted,
            gross,
            bonus,
            light,
            more,
            ..
        } = tally;
        rows.push(Row::tip(format!(
            "Прогноз: {score} очк. · в зачёт {counted} из {gross} рыбок до зарплат · бонус +{bonus}."
        )));
        let runs = me.cash.light;
        if light > 0 {
            let words = format!("Двор работает сам · автоматика +{light} очка.");
            rows.push(Row::tip(words));
        } else if me.cash.light_points() > 0 {
            rows.push(Row::tip(format!(
                "Двор работает сам, но +{LIGHT_POINTS} очка дадут, только если смена выйдет в плюс."
            )));
        } else if runs > 0 {
            // Ни разу не сработала — молчим: что это такое, говорит правило внизу раздела.
            rows.push(Row::tip(format!(
                "Автоматика сработала {runs} из {LIGHT_NEED}. Ещё раз — и +{LIGHT_POINTS} очка."
            )));
        }
        match more {
            Some(0) => {}
            Some(more) => rows.push(Row::tip(format!(
                "Для бонуса: ещё {more} по делу «{}» при тех же зарплатах.",
                me.focus.title()
            ))),
            None => rows.push(Row::tip(
                "Для бонуса нужно покрыть зарплаты. Проверь другие дела или расходы.",
            )),
        }
        rows
    }

    // ------------------------------------------------------------------ РАУНД

    /// Чего не хватает, чтобы взять раунд, если соперник повторит прошлую смену (`_fair_round_hint`).
    fn round_rows(&self, me: &fair::Yard, rival: Option<&Rank>, yard: &Yard) -> Vec<Row> {
        let feud = &me.feud;
        if feud.phase != Phase::Play || !me.is_ready {
            return Vec::new();
        }
        let is_last = feud.rounds == WINDOW as i32 - 1;
        let holds = is_last && feud.wins > feud.losses;
        let mut rows = Vec::new();
        if holds {
            rows.push(Row::tip(
                "Решающая смена: ничьей хватит для победы во вражде.",
            ));
        } else if is_last && feud.wins < feud.losses {
            rows.push(match feud.sum {
                Some([ours, theirs]) => Row::tip(format!(
                    "Решающая смена: победа в раунде сравняет победы, а вражду решит сумма очков — сейчас \
                     {ours}–{theirs}."
                )),
                None => Row::tip("Решающая смена: победа в раунде даст ничью во вражде."),
            });
        } else if is_last {
            let words = "Решающая смена: победа в раунде принесёт флажок.";
            rows.push(Row::tip(words));
        }
        let Some(last) = rival.and_then(|rival| rival.last) else {
            let words = "Ориентир появится после первой сыгранной смены соперника.";
            rows.push(Row::tip(words));
            return rows;
        };
        rows.push(Row::tip(format!(
            "Ориентир раунда: {} очк. соперника в прошлую смену.",
            last.score
        )));
        let chance = self.see_chances(yard);
        let open = [chance.rod.is_some(), chance.sells, false];
        // Новая посылка не окупится до рассвета, а рыбок, которых ракета уже привезла, из ящика забрать можно.
        let pad = self.own_pad(yard);
        let farm = self.household(self.uid).filter(|_| pad.is_some());
        let waiting = farm.map_or(0, |farm| farm.mail.waits());
        let mut plan = me
            .cash
            .round_plan_with_mail(me.focus, last, open, holds, waiting);
        let queued = plan.mail;
        let pad_row = |words: String| {
            let row = Row::new(Item::MAIL_PAD, ROCKET, words, Mark::Tells);
            match pad {
                Some(pad) => row.at(self.buildings[pad].cell),
                None => row,
            }
        };
        if queued > 0 {
            rows.push(pad_row(format!(
                "Забери рыбок из ящика: до {queued} за вернувшиеся рейсы пойдут в зачёт."
            )));
        }
        let on_paper = plan.added.is_none();
        if on_paper {
            plan = me.cash.round_plan(me.focus, last, ALL_LANES, holds);
            if plan.added.is_none() {
                let words = if holds {
                    "При этих зарплатах раунд не удержать, если соперник повторит результат."
                } else {
                    "При этих зарплатах раунд не взять, если соперник повторит результат."
                };
                rows.push(Row::tip(words));
                return rows;
            }
            let words = "Пока это цель на бумаге: доступной выручки не хватает.";
            rows.push(Row::tip(words));
        }
        let Plan { added, tie, .. } = plan;
        let added = added.unwrap_or_default();
        rows.push(Row::tip(match payouts(added) {
            words if !words.is_empty() => {
                let goal = if holds {
                    format!(
                        "Чтобы не проиграть раунд: {words}. При тех же зарплатах и бонусе соперника."
                    )
                } else {
                    format!("Для раунда ещё рыбки: {words}. При тех же зарплатах.")
                };
                if queued > 0 {
                    format!("После почты · {goal}")
                } else {
                    goal
                }
            }
            _ if queued > 0 => {
                "После выдачи рыбок хватит, если соперник повторит очки и бонус.".to_owned()
            }
            _ if holds => "Рыбок уже хватит, если соперник повторит очки и бонус.".to_owned(),
            _ => "Сейчас хватит, если соперник повторит свой результат.".to_owned(),
        }));
        if tie && !holds {
            rows.push(Row::tip(format!(
                "При равных очках решит бонус дела «{}», если у соперника останется прежнее дело и бонус.",
                me.focus.title()
            )));
        }
        self.route_rows(me, &chance, added, on_paper, &mut rows);
        if added[Lane::Mail as usize] > 0 {
            let words = "Новые посылки оплатят не в эту смену.";
            rows.push(match pad {
                Some(_) => pad_row(words.to_owned()),
                None => Row::tip(words),
            });
        }
        rows
    }

    /// Куда идти за рыбками, которых не хватает.
    fn route_rows(
        &self,
        me: &fair::Yard,
        chance: &Chance,
        [pond, stall, _]: [i32; 3],
        on_paper: bool,
        rows: &mut Vec<Row>,
    ) {
        if chance.night {
            if pond > 0 || stall > 0 {
                rows.push(Row::tip("До рассвета рыбак и продавец спят."));
            }
            return;
        }
        if pond > 0 {
            rows.push(match chance.rod {
                Some(rod) => self.rod_row(rod, "Дождись улова рыбака: ручная ловля не в зачёт."),
                None => self.pond_row(&chance.yard.places),
            });
        }
        let shop = self.own_shop(chance.yard);
        if stall > 0 {
            rows.push(match shop {
                Some(shop) => self.shop_row(shop, chance.sells, chance.is_open),
                None => Row::tip(self.stall_how()),
            });
        } else if on_paper && chance.is_open && !chance.sells && me.cash.income[1] < INCOME_CAP {
            // Цель на бумаге могла выбрать пруд: чего не хватает прилавку, тоже видно.
            rows.extend(shop.map(|shop| self.shop_row(shop, false, true)));
        }
    }

    /// Прилавок и площадка почты, которые работают на котика.
    fn own_shop(&self, yard: &Yard) -> Option<usize> {
        yard.stall.filter(|&i| {
            let trade = self.stall(i).map(|stall| stall.trade);
            trade.is_some_and(|trade| !matches!(trade, Trade::Spare | Trade::Nobody))
        })
    }

    fn own_pad(&self, yard: &Yard) -> Option<usize> {
        yard.pad.filter(|&i| {
            let service = self.mail_pad(i).map(|pad| pad.service);
            service.is_some_and(|service| !matches!(service, Service::Spare | Service::Nobody))
        })
    }

    fn see_chances<'a>(&self, yard: &'a Yard) -> Chance<'a> {
        let night = self.clock.is_night();
        let on_shift = yard.places.iter().copied();
        let on_shift = on_shift.filter(|&i| !night && self.joins_pool(i) && self.is_on_shift(i));
        let on_shift: Vec<usize> = on_shift.collect();
        let catches = |&i: &usize| {
            self.rod(i).is_some_and(|rod| {
                rod.has_pond()
                    && f64::from(rod.fish) >= FISH_MIN
                    && self.place(i).why != Some(Why::Locked)
                    && !self.told_stop(i)
                    && self.has_hand(i, &on_shift)
                    && self.linked_pail(i).is_some()
                    && self.pail_room(self.place(i).owner) > 0
            })
        };
        let shop = self.own_shop(yard).filter(|_| !night);
        let stall = shop.and_then(|i| Some((i, self.stall(i)?)));
        let open = stall.filter(|(_, stall)| {
            matches!(stall.trade, Trade::Open | Trade::Far) || stall.waiting().is_some()
        });
        // Без продавца покупатель берёт товар из сундука сам, пока хозяин рядом.
        let sells = open.is_some_and(|(i, stall)| {
            let is_alone = self.place(i).worker.is_none();
            let serves = is_alone && stall.has_chest && stall.trade != Trade::Far;
            serves || self.has_hand(i, &on_shift)
        });
        Chance {
            yard,
            night,
            rod: yard.places.iter().copied().filter(|_| !night).find(catches),
            is_open: open.is_some(),
            sells,
        }
    }

    /// Смена оплачена сегодня, и работник на ногах.
    fn is_on_shift(&self, i: usize) -> bool {
        let is_up = matches!(self.place(i).duty, Duty::Idle | Duty::Works | Duty::Comes);
        is_up && self.is_paid(i)
    }

    /// Есть ли кому тут работать. На свободное место может прийти оплаченный работник из соседних мест того же
    /// хозяина, но это возможность, а не обещание (`_fair_worker_for`).
    fn has_hand(&self, i: usize, on_shift: &[usize]) -> bool {
        let place = self.place(i);
        if place.worker.is_some() {
            return self.is_on_shift(i);
        }
        let mut near = on_shift.iter();
        place.owner.is_some()
            && !self.is_zoneless(i)
            && near.any(|&other| self.place(other).owner == place.owner && self.is_near(other, i))
    }

    /// Что не так с прилавком (`_fair_shop_route`).
    fn shop_row(&self, i: usize, sells: bool, is_open: bool) -> Row {
        let cell = self.buildings[i].cell;
        let stall = self.stall(i);
        let bank = self.linked_pail(i);
        let words = if !is_open {
            match stall.map(|stall| stall.trade) {
                Some(Trade::Night) => "прилавок спит до утра",
                Some(Trade::Closed) => "прилавок закрыт: красный луч",
                _ => "на сегодня все пришли",
            }
        } else if sells {
            "В раунд идут продажи из сундука. Проверь товар у прилавка."
        } else if self.place(i).worker.is_none() {
            if stall.is_some_and(|stall| stall.has_chest) {
                "Будь рядом или найми продавца. Продажи из лап не считаются."
            } else {
                "Поставь сундук у прилавка. Продажи из лап не считаются."
            }
        } else if let Some(bank) = bank.filter(|_| !self.can_pay(i)) {
            let words = "Положи рыбок в копилку на смену.";
            let row = Row::new(Item::FISH_PAIL, "Копилка", words, Mark::Tells);
            return row.at(self.buildings[bank].cell);
        } else if bank.is_none() {
            "Поставь копилку ближе или открой проход."
        } else {
            "Работник ещё не вышел на смену. Учти его зарплату."
        };
        Row::new(Item::STALL, "К прилавку", words, Mark::Tells).at(cell)
    }

    /// Рыбка за смену ждёт работника этого места.
    fn can_pay(&self, i: usize) -> bool {
        self.linked_pail(i).is_some() && self.treasury(self.place(i).owner) >= WORKER_PAY
    }

    fn rod_row(&self, i: usize, words: &str) -> Row {
        Row::new(Item::WORK_ROD, PULL, words, Mark::Tells).at(self.buildings[i].cell)
    }

    /// Что сделать с прудом. Заброшенная удочка не заслоняет ту, у которой есть рыбак (`_rivalry_route`).
    fn pond_row(&self, places: &[usize]) -> Row {
        let rods: Vec<usize> = places
            .iter()
            .copied()
            .filter(|&i| self.rod(i).is_some())
            .collect();
        let is_staffed = |&i: &usize| self.place(i).worker.is_some();
        let staffed: Vec<usize> = rods.iter().copied().filter(is_staffed).collect();
        let relevant = if staffed.is_empty() { &rods } else { &staffed };
        let Some(&first) = relevant.first() else {
            return Row::tip(if self.has_pond_weather() {
                "Начни с удочки у пруда и копилки рядом."
            } else {
                "Воды здесь нет — пруд не налить. Начни с прилавка или почты."
            });
        };
        let pond = |i: usize| {
            let rod = self.rod(i).filter(|rod| rod.has_pond())?;
            rod.pond.filter(|_| self.linked_pail(i).is_some())
        };
        let mut shares = None;
        for &i in relevant {
            let (Some(rod), place) = (self.rod(i), self.place(i)) else {
                continue;
            };
            let (is_staffed, bank) = (place.worker.is_some(), self.linked_pail(i));
            let asks_pay =
                is_staffed && !self.is_paid(i) && place.why == Some(Why::NoPay) && !self.can_pay(i);
            let advice = if !rod.has_pond() {
                "Поставь удочку у пруда."
            } else if bank.is_none() {
                "Поставь копилку ближе или открой проход."
            } else if asks_pay {
                "Положи рыбок в копилку на смену."
            } else if is_staffed && self.pail_room(place.owner) <= 0 {
                let words = "Освободи место в копилке для улова.";
                let row = Row::new(Item::FISH_PAIL, "Копилка", words, Mark::Tells);
                return row.at(self.buildings[bank.unwrap_or(i)].cell);
            } else if rod.fish == 0 {
                "Пруд пуст. Подойди к удочке и выпусти двух рыбок из копилки."
            } else if !is_staffed && self.pool_size(place.owner) == 0 && self.has_guests() {
                "Рыбак придёт сам — на рассвете."
            } else if !is_staffed && self.pool_size(place.owner) == 0 {
                "Расколдуй котика, чтобы он рыбачил сам."
            } else if f64::from(rod.fish) >= FISH_MIN {
                let same = staffed.iter().filter(|&&other| pond(other) == pond(i));
                if shares.is_none() && pond(i).is_some() && same.count() > 1 {
                    let words = "Рыбаки делят один запас. Попробуй отдельный пруд для второго.";
                    shares = Some(self.rod_row(i, words));
                }
                continue;
            } else if rod.is_fed {
                "Рыба уже подкормлена. Дай ей подрасти."
            } else {
                "Рыбы мало. Дай ей подрасти или подкорми у удочки."
            };
            return self.rod_row(i, advice);
        }
        shares.unwrap_or_else(|| {
            let is_fed = self.rod(first).is_some_and(|rod| rod.is_fed);
            let words = if is_fed {
                "Пруд уже подкормлен. Для расширения попробуй отдельный пруд."
            } else {
                "Подкорми рыбу у удочки или попробуй отдельный пруд."
            };
            self.rod_row(first, words)
        })
    }

    // ------------------------------------------------------------------ МЕСТО

    /// Сколько рыбок до двора выше. Первому — его рекорд и напоминание о флажке (`_fair_rank_hint`).
    fn rank_hint(&self, me: &fair::Yard, ranks: &[Rank], yard: &Yard) -> Option<String> {
        let standing = me.rating();
        let above = ranks
            .iter()
            .filter(|rank| !rank.is_own && !rank.is_warming() && rank.score > standing);
        let Some(above) = above.map(|rank| rank.score).min() else {
            return self.lead_hint(me, standing);
        };
        let goal = shift_goal(&me.history, above);
        // Прибавку ищем в своих делах: двору без прилавка рыбок с него взять негде.
        let income = me.cash.income;
        let own = [
            income[0] > 0 || self.has_pond_weather(),
            income[1] > 0 || self.own_shop(yard).is_some(),
            income[2] > 0 || self.own_pad(yard).is_some(),
        ];
        let Some(added) = me.cash.plan(me.focus, goal, own) else {
            let by_all = me.cash.plan(me.focus, goal, ALL_LANES);
            let words = if own != ALL_LANES && by_all.is_some() {
                "Своими делами за одну смену не обогнать. Место — среднее за три смены: копи очки."
            } else {
                "При этих зарплатах за смену не обогнать. Следующие смены тоже идут в зачёт."
            };
            return Some(words.to_owned());
        };
        let words = payouts(added);
        Some(if words.is_empty() {
            let projected = rating(&with_shift(&me.history, me.now().score));
            format!(
                "Сейчас хватит для обгона: {projected} очк. в рейтинге, если соседи не прибавят."
            )
        } else {
            format!("До обгона ещё рыбки: {words}. При тех же зарплатах и счёте соседей.")
        })
    }

    fn lead_hint(&self, me: &fair::Yard, standing: i32) -> Option<String> {
        if standing <= 0 || me.feud.phase != Phase::Free || self.fair.has_invited(self.uid) {
            return None;
        }
        Some(match me.best {
            1.. => format!(
                "Выше тебя никого нет. Рекорд двора — {} очк.: побей его или вызови соседа. За победу во вражде дают \
                 флажок.",
                me.best
            ),
            _ => "Выше тебя никого нет. Вызови соседа: за победу во вражде дают флажок.".to_owned(),
        })
    }

    /// Строка двора в таблице и вызов, если его можно вызвать.
    fn rank_rows(&self, me: &fair::Yard, rank: &Rank, rows: &mut Vec<Row>) {
        let mut detail = match rank.last {
            None => "Разминка".to_owned(),
            Some(last) => format!(
                "{} очк. · {}/3 · последняя {}",
                rank.score,
                rank.history.len(),
                last.score
            ),
        };
        if rank.place > 0 {
            detail = format!("Место {} · {detail}", rank.place);
        }
        if rank.is_own && me.best > 0 {
            detail = format!("{detail} · рекорд {}", me.best);
        }
        let bot = Bot::of(rank.id);
        let name = match bot {
            Some(Bot::Angler) => {
                const GROWN: [&str; 4] = [
                    " (бот, рыбак)",
                    " (бот, рыбак, пруд больше)",
                    " (бот, рыбак, почта)",
                    " (бот, рыбак, почта, свет)",
                ];
                rank.name.clone() + GROWN[self.angler_level()]
            }
            Some(Bot::Merchant) => {
                const GROWN: [&str; 3] = [
                    " (бот, торговля)",
                    " (бот, торговля, сад больше)",
                    " (бот, торговля, пекарня)",
                ];
                rank.name.clone() + GROWN[self.merchant_level()]
            }
            None if rank.is_away => rank.name.clone() + " (нет в сети)",
            None => rank.name.clone(),
        };
        // К соседу ведёт строка до его двора, а к игроку — до копилки, если на него можно пойти в налёт.
        let cell = match bot {
            Some(bot) => self.yard_cell(bot),
            None => self.raid_target(rank.id),
        };
        match cell {
            Some(cell) => rows.push(Row {
                icon: None,
                ..Row::new(Item::NONE, name, detail, Mark::Tells).at(cell)
            }),
            None => rows.push(Row::tip(format!("{name} · {detail}"))),
        }
        if bot.is_none() && cell.is_some() && rank.is_away {
            let words = format!("Ночью у копилки котика {} · 7 с · вражда", rank.name);
            rows.push(action("Налёт", words, FairAct::Raid(rank.id)));
        }
        let is_open = me.feud.phase == Phase::Free && !self.fair.has_invited(self.uid);
        if rank.is_own || rank.is_away || rank.is_busy || !is_open {
            return;
        }
        // Сосед намного слабее — вражда с ним будет тренировкой: сказать до вызова.
        let best = best_shift(&rank.history);
        if bot.is_some() && is_drill(&me.history, rank.history.len(), best) {
            rows.push(Row::tip(drill_ahead(&rank.name)));
        }
        let words = odds(rank, &me.history).unwrap_or_else(|| rank.name.clone());
        rows.push(action("Вызвать", words, FairAct::Invite(rank.id)));
    }

    // ------------------------------------------------------------------ ВРАЖДА

    fn feud_rows(
        &self,
        me: &fair::Yard,
        rival: &Rank,
        hint: Vec<Row>,
        night_feud: bool,
        rows: &mut Vec<Row>,
    ) {
        let feud = &me.feud;
        let name = &rival.name;
        match feud.phase {
            Phase::Free => return,
            Phase::Offer => {
                if feud.is_called {
                    rows.push(Row::tip(if feud.beaten == rival.id {
                        format!("Реванш! {name} снова вызывает тебя на вражду.")
                    } else {
                        format!("{name} вызывает тебя на вражду.")
                    }));
                }
                rows.extend(odds(rival, &me.history).map(Row::tip));
                if !rival.is_warming() && rival.score > me.rating() {
                    rows.push(Row::tip(
                        "Пока соперник сильнее. Можно отказаться или сначала подтянуть своё хозяйство.",
                    ));
                }
                if feud.is_drill {
                    rows.push(Row::tip(drill_ahead(name)));
                }
                let words = format!("Соперник — {name}, вражда с рассвета");
                rows.push(action("Принять", words, FairAct::Accept(rival.id)));
            }
            Phase::Sent => {
                rows.push(Row::tip(format!("Ждём ответ до рассвета · {name}")));
            }
            Phase::Ready => rows.push(Row::tip(format!(
                "Вражда · {name} · раунд начнётся на рассвете"
            ))),
            Phase::Play => {
                let Feud {
                    wins,
                    losses,
                    rounds,
                    ..
                } = *feud;
                rows.push(Row::tip(format!(
                    "Вражда · {name} · победы {wins}–{losses} · сыграно {rounds}/3"
                )));
                // Победы равны — при последнем раунде вражду решит сумма очков.
                let sum = feud.sum.filter(|_| wins == losses && rounds > 0);
                rows.extend(sum.map(|[ours, theirs]| {
                    Row::tip(format!(
                        "При равных победах вражду решит сумма очков: сейчас {ours}–{theirs}."
                    ))
                }));
                rows.extend(hint);
                if night_feud {
                    rows.extend(night_words(me).into_iter().map(Row::tip));
                }
            }
        }
        if feud.phase >= Phase::Ready && feud.is_drill {
            rows.push(Row::tip(
                "Это тренировка: соперник намного слабее, флажка за неё нет.",
            ));
        }
        if let Some(lane) = rival.last.and_then(|last| last.lane) {
            let lane = lane.title();
            rows.push(Row::tip(format!(
                "Последнее успешное дело соперника — {lane}."
            )));
        }
        let mut leave = match feud.phase {
            Phase::Ready | Phase::Play => "Помириться",
            Phase::Offer if rival.id > MERCHANT || feud.is_called => "Отклонить",
            _ => "Отменить",
        };
        // Не впереди после сыгранного раунда: мир — это сдача. Сказать до нажатия.
        if feud.forfeits() {
            leave = "Сдаться";
            rows.push(Row::tip(
                "Ты не впереди. Сдаться — значит отдать флажок сопернику. Можно ещё отыграться.",
            ));
        }
        rows.push(action(leave, name.as_str(), FairAct::Peace(rival.id)));
    }

    /// Значки вражды: какие есть и, пока она идёт, какой можно получить следующим (`FairMarks.lines`).
    fn mark_rows(&self, me: &fair::Yard, night_feud: bool) -> Vec<String> {
        let (got, open): (Vec<_>, Vec<_>) = fair::Mark::ORDER
            .into_iter()
            .partition(|&mark| me.marks.has(mark));
        let names: Vec<&str> = got.iter().map(|mark| mark.name()).collect();
        let got = (!names.is_empty()).then(|| format!("Значки вражды · {}.", names.join(", ")));
        let next = open.first().filter(|_| night_feud);
        let next = next.map(|mark| format!("Ещё можно открыть: {} — {}", mark.name(), mark.how()));
        got.into_iter().chain(next).collect()
    }

    // ------------------------------------------------------------------ ДЕЛО НА ЗАВТРА

    /// Проба каждого дела при сегодняшней выручке и зарплатах. Почта — только из рейса, который уже в пути
    /// (`_fair_focus_rows`).
    fn focus_rows(&self, me: &fair::Yard, rival: Option<&Rank>, yard: &Yard) -> Vec<Row> {
        let mut rows = vec![Row::tip(format!(
            "Сегодня — {}. Завтра — {}.",
            me.focus.title(),
            me.next.title()
        ))];
        let income = me.cash.income;
        let pad = self.own_pad(yard);
        let farm = self.household(self.uid).filter(|_| pad.is_some());
        let flight = farm.and_then(|farm| farm.mail.returns(self.clock.day));
        let [comes, fits] = flight.unwrap_or_default();
        let trial = Cash {
            income: [income[0], income[1], fits],
            ..me.cash
        };
        let is_shown = me.is_ready && (income.iter().any(|&fish| fish > 0) || comes > 0);
        let has_more = match me.feud.phase {
            Phase::Ready => true,
            Phase::Play => me.feud.rounds + 1 < WINDOW as i32,
            _ => false,
        };
        let theirs = rival.and_then(|rival| rival.last);
        let theirs = theirs.filter(|_| is_shown && has_more);
        if is_shown {
            rows.push(Row::tip(
                "Проба: тот же доход пруда и прилавка, те же зарплаты.",
            ));
            if comes > 0 {
                rows.push(Row::tip(format!(
                    "Рейс на рассвете: {}; сейчас влезет {fits}.",
                    fishes(comes)
                )));
                if let Some(pad) = pad.filter(|_| fits < comes) {
                    let words = "Освободи почтовый ящик до рассвета.";
                    let row = Row::new(Item::MAIL_PAD, ROCKET, words, Mark::Tells);
                    rows.push(row.at(self.buildings[pad].cell));
                }
            } else if pad.is_some() || income[2] > 0 {
                rows.push(Row::tip("Почта в пробе: нет подтверждённого рейса."));
            }
        }
        if theirs.is_some() {
            rows.push(Row::tip("Для пробы берём прошлые очки и бонус соперника."));
        }
        // Бонус даёт только выбранное дело. Рыбки идут с другого — говорим прямо.
        if is_shown && income[me.next as usize] < FOCUS_MIN {
            let paid = Lane::ALL
                .into_iter()
                .filter(|&lane| income[lane as usize] >= FOCUS_MIN);
            let best = paid.reduce(|best, lane| {
                if income[lane as usize] > income[best as usize] {
                    lane
                } else {
                    best
                }
            });
            rows.extend(best.map(|best| {
                Row::tip(format!(
                    "Бонус +{FOCUS_POINTS} даёт только выбранное дело, а сегодня рыбки идут с дела «{}» — выбери его \
                     на завтра.",
                    best.title()
                ))
            }));
        }
        for lane in Lane::ALL {
            let is_chosen = lane == me.next;
            let mut words = if is_chosen {
                "Выбрано на завтра".to_owned()
            } else {
                "Выбрать на завтра".to_owned()
            };
            if is_shown {
                let Tally { score, bonus, .. } = trial.tally(lane);
                words += &format!(" · {score} очк. · бонус +{bonus}");
                if let Some(theirs) = theirs {
                    let outcome = trial.shift(lane).compare(theirs);
                    words += match outcome {
                        core::cmp::Ordering::Less => " · Поражение",
                        core::cmp::Ordering::Equal => " · Ничья",
                        core::cmp::Ordering::Greater => " · Победа",
                    };
                }
            }
            let mark = if is_chosen { Mark::Works } else { Mark::Tells };
            rows.push(Row {
                deal: (!is_chosen).then_some(Deal::Fair(FairAct::Focus(lane))),
                ..Row::new(lane.icon(), lane.title(), words, mark)
            });
        }
        rows
    }
}

impl GameWorld {
    /// Разрешить или запретить налёты, и как от них защититься (`_fair_raid_option`).
    fn raid_rows(&self, me: &fair::Yard) -> Vec<Row> {
        let mode = me.raid.mode;
        let switch = |allow: bool| FairAct::AllowRaids(allow);
        let option = if mode != RaidMode::Safe && me.raid.is_bound(self.clock.day) {
            Row::tip("Налёты разрешены. Ты ходил в налёт — запретить их можно через рассвет.")
        } else {
            match mode {
                RaidMode::Queued => action(
                    "Отменить",
                    "Налёты включатся после сыгранного рассвета.",
                    switch(false),
                ),
                RaidMode::On => action(
                    "Запретить налёты",
                    "Запрет действует сразу и не завершает вражду. Оплаченный сторож защищает копилку.",
                    switch(false),
                ),
                RaidMode::Safe => action(
                    "Разрешить налёты",
                    format!(
                        "Сейчас выключены. По согласию обеих сторон: до {RAID_MOST} рыбок ночью, пока хозяина нет."
                    ),
                    switch(true),
                ),
            }
        };
        let mut rows = vec![option];
        if mode == RaidMode::On {
            rows.extend([
                Row::tip("Для налёта нужна своя копилка со свободным местом."),
                // Ловушка: заряд у копилки теперь защита, а не только хлопок.
                Row::tip(
                    "Защитит и ловушка — схема «Охрана двора» в тетради схем: волна срывает налёт до рассвета.",
                ),
                Row::tip("Красный луч на копилке — замок: налётчик унесёт одну рыбку, а не три."),
            ]);
        }
        rows
    }
}

/// Что помнят о налётах других игроков.
fn raid_words(raid: &fair::Raided) -> Vec<String> {
    let (day, raider, taken) = (raid.day, &raid.raider, raid.taken);
    let last = (taken > 0)
        .then(|| format!("Последний налёт · день {day} · {raider} · из копилки унесено {taken}."));
    let (day, raider) = (raid.trap_day, &raid.trapped);
    let trap = (!raider.is_empty())
        .then(|| format!("Ловушка сработала · день {day} · {raider} · налёт сорван."));
    let rests = "Передышка после налёта: копилки под защитой до конца полной смены.";
    let rests = raid.rests.then(|| rests.to_owned());
    last.into_iter().chain(trap).chain(rests).collect()
}

/// Чем кончилась последняя вражда.
fn result_words(result: Outcome, feud: &Feud) -> String {
    let Feud { wins, losses, .. } = *feud;
    let name = match result {
        Outcome::Won => "Победа",
        Outcome::Lost => "Поражение",
        Outcome::Draw => "Ничья",
        Outcome::Peace => "Мир",
    };
    let is_won = matches!(result, Outcome::Won | Outcome::Lost);
    match feud.sum.filter(|_| is_won && wins == losses) {
        Some([ours, theirs]) => {
            format!("{name} · победы {wins}–{losses} · сумма очков {ours}–{theirs}")
        }
        None => format!("{name} · победы {wins}–{losses}"),
    }
}

/// Ночные дела вражды: счёт обеих сторон и по совету на защиту и на вылазку — следующий, когда прошлый уже освоен
/// (`_night_rows`).
fn night_words(me: &fair::Yard) -> Vec<String> {
    let (night, marks) = (&me.night, me.marks);
    let mut words = Vec::new();
    words.extend(night.spies.map(|[caught, gone]| {
        format!("Лазутчики соседа · поймано {caught} · ушло с рыбкой {gone}.")
    }));
    let guard = if marks.has(fair::Mark::Light) {
        "Лазутчика поймает и заводной котик на ходу: схема «Заводной сторож» — в тетради схем."
    } else if marks.has(fair::Mark::Catch) {
        "А захлопнешь замок, пока он возится у копилки, — поймаешь! Схема «Световой капкан» — в тетради схем."
    } else {
        "Ночью сосед шлёт лазутчика к копилке. Коснись его — и сосед откупится. Красный луч на копилке его не пустит."
    };
    words.push(guard.to_owned());
    words.extend(
        night
            .heists
            .map(|[won, lost]| format!("Твои вылазки · удалось {won} · попался {lost}.")),
    );
    let is_skilled = marks.has(fair::Mark::Toy)
        || marks.has(fair::Mark::Paws)
        || night.heists.is_some_and(|[won, _]| won > 0);
    let heist = if is_skilled {
        "К соседу можно послать и заводного котика: схема «Заводной лазутчик» — в тетради схем."
    } else {
        "А ты ночью сходи к копилке соседа и снимай рыбок, пока красный замок погас. По разу на тёмную паузу — и \
         рыбки твои."
    };
    words.push(heist.to_owned());
    words.push(format!(
        "Крючков на замке соседа — {}, рыбок за вылазку — {}. Удача прибавляет, тревога убавляет.",
        night.hooks(),
        night.prize()
    ));
    words
}
