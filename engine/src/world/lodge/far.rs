//! Дальняя почта. Почтальону Снега Ива даёт сумку с письмами друзьям в остальные края. Там его ждут у очага, а на прощание дают
//! флажок, и на почте его вешают под крышу. Когда все флажки на месте, друзья прилетают в Снег на вечер — и потом ещё, раз в
//! неделю. Кому письма, сказано в [`crate::lodge::FAR`].
//!
//! Что отвезли, помнит вся игра, а не один край, поэтому это лежит в её разделе и летит с котиком, как и другие счётчики.

use super::mail::{Errand, LEADS};
use crate::{
    catalog::Item,
    godot::Variant,
    hero::Hero,
    inventory::Stack,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    lodge::{pair, FarMail, Site, Skit, Voice, FAR, GATHERS, MAIL, TALES},
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::Biome,
    world::{
        memo::{Memo, StoryStep},
        GameWorld, STEP,
    },
};
use alloc::vec::Vec;
use core::{mem::replace, ops::Range};

const KEY: &str = "far_mail";
/// Вечер друзей бывает раз в столько дней. В каком он будет следующий раз, помнит вся игра, а не один Снег: утром того дня Ива
/// позовёт котика, где бы он ни был. Не пришёл — позовёт ещё через столько дней.
const EVERY: i64 = 7;
const DUE: &str = "evening_due";
const CALLED: &str = "evening_called";
const AGAIN: i64 = 3;
/// Зовёт она не на самом рассвете, когда в ленте итоги ночи, а чуть позже. Это доли суток.
const MORNING: Range<f64> = 0.14..0.5;
/// После третьей сценки над домом взлетает салют, ракета за ракетой. Отсюда они летят, от угла дома, и хлопают прямо над
/// гостями. Столько же ракет почтальону дарят в лапки.
const ROCKETS: [f64; 6] = [132.0, 92.0, 184.0, 40.0, 248.0, -24.0];
const LOW: f64 = -56.0;
const GAP: f64 = 0.8;
/// Гостей на крыше видно и ночью: у каждой трубы по фонарю.
const LAMPS: [(f64, f64); 2] = [(52.0, -112.0), (172.0, -112.0)];
const GLOW: f64 = 0.7;

const TAKEN: &str =
    "Сумка с дальней почтой у тебя! В шести краях друзья ждут писем: садись в котолёт.";
const GIVEN: &str = "Письмо доставлено, и тебе дали флажок! Отвези его на почту Снега.";
const PLANET: &str =
    "Ты почтальон всей планеты! Ива дала тебе фейерверки. А вечером прилетят друзья!";
const EVENING: &str = "Вечер друзей! Все уже сидят на крыше почты.";
const CALL: &str = "Ива зовёт в Снег: сегодня там вечер друзей!";
const HERE: &str = "Сегодня вечером у почты соберутся все друзья!";

/// Вечер друзей на крыше почты.
#[derive(Clone, Debug, Default, State)]
pub struct Evening {
    /// Позвали ли на него почтальона.
    is_invited: bool,
    /// Идёт ли он сейчас.
    pub is_on: bool,
    /// В какой день начался последний и сколько их уже было.
    day: i64,
    count: i64,
    /// Сколько сценок сегодня уже сыграли.
    played: u8,
    /// Сколько ракет ещё не взлетело и сколько секунд ждать следующую.
    rockets: u8,
    wait: f64,
    lamps: Vec<LightId>,
}

impl Evening {
    pub(super) fn read(file: &Variant) -> Self {
        let count = file.int("evenings", 0).max(0);
        Self {
            is_invited: file.flag("invited", false) || count > 0,
            is_on: file.flag("evening", false) && count > 0,
            day: file.int("evening_day", 0),
            count,
            played: file.int("evening_played", 0).clamp(0, u8::MAX.into()) as u8,
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("invited", self.is_invited);
        file.set("evening", self.is_on);
        file.set("evening_day", self.day);
        file.set("evenings", self.count);
        file.set("evening_played", i64::from(self.played));
    }

    /// Пора ли снять вечер на память: котик наверху, вместе со всеми, или сценки сыграны и над крышей салют. Снимают первый.
    pub fn is_memorable(&self, is_up: bool) -> bool {
        self.is_on && self.count == 1 && (is_up || self.played >= TALES)
    }

    /// Какую сценку гости играют следующей: за вечер три, в следующий раз — другие три. А кто просит ещё, тому и ещё.
    fn tale(&self) -> u8 {
        let before = (self.count - 1) * i64::from(TALES);
        (before + i64::from(self.played)).rem_euclid(GATHERS) as u8
    }
}

impl GameWorld {
    /// Что отвезли. Край вселенной узнаёт об этом и от остальных краёв.
    pub(in crate::world) fn far_mail(&self) -> FarMail {
        FarMail::read(self.tally(KEY)).with(self.lodge.bag.far)
    }

    pub(in crate::world) fn learn_far_mail(&mut self, far: FarMail) {
        let far = far.with(self.far_mail());
        self.lodge.bag.far = far;
        if far.number() != self.tally(KEY) {
            self.set_game(KEY, far.number().into());
        }
    }

    /// Какое письмо ждут в этом краю и ещё не получили.
    fn far_letter(&self, land: Biome) -> Option<usize> {
        let far = self.lodge.bag.far;
        let letter = FAR.iter().position(|(home, _)| *home == land)?;
        (far.is_taken() && !far.is_given(letter)).then_some(letter)
    }

    /// Кто в том краю ждёт письма из сумки: об этом говорит доска котолёта.
    pub fn waits_for_letter(&self, land: Biome) -> Option<&'static str> {
        let (home, to) = FAR[self.far_letter(land)?];
        Some(pair(home)?.name(to))
    }

    /// Кому из хозяев здешнего домика привезли письмо: над ним прыгает голубой конверт.
    pub fn far_letter_to(&self) -> Option<Voice> {
        let letter = self.far_letter(self.land.biome);
        let letter = letter.filter(|_| self.lodge.is_out)?;
        Some(FAR[letter].1)
    }

    /// Ждёт ли почтальона сумка с дальней почтой: её дают тому, кто собрал все марки Снега.
    pub(super) fn has_far_bag(&self) -> bool {
        let is_postman = self.land.biome == Biome::Snow && self.lodge.bag.is_postman();
        is_postman && !self.lodge.bag.far.is_taken()
    }

    /// О чём на почте говорят сами: о флажке, который привезли, о вечере друзей и на нём.
    pub(super) fn owes_far(&self) -> bool {
        let (far, evening) = (self.lodge.bag.far, &self.lodge.evening);
        let is_post = self.land.biome == Biome::Snow;
        is_post
            && (far.brought().is_some()
                || far.is_done() && !evening.is_invited
                || evening.is_on && evening.played < TALES)
    }

    /// Дальняя почта, с которой начинают разговор.
    pub(super) fn far_skit(&self, asked: bool) -> Option<Skit> {
        if self.land.biome != Biome::Snow {
            let waits = self.far_letter(self.land.biome).is_some();
            return (asked && waits).then_some(Skit::Far);
        }
        let (far, evening) = (self.lodge.bag.far, &self.lodge.evening);
        if let Some(letter) = far.brought() {
            return Some(Skit::Flag(letter as u8));
        } else if far.is_done() && !evening.is_invited {
            return Some(Skit::Invite);
        } else if evening.is_on && (asked || evening.played < TALES) {
            return Some(Skit::Gather(evening.tale()));
        }
        let is_time = asked && self.has_far_bag() && self.has_letter_to_send();
        is_time.then_some(Skit::FarBag)
    }

    /// Куда ведёт карточка: к тому, кто ждёт письма, или на почту, с флажком.
    pub(super) fn far_lead(&self, site: Site) -> Option<(Errand<'_>, Vec2)> {
        if let Some(to) = self.far_letter_to() {
            let name = self.lodgers()?.name(to);
            return Some((Errand::Letter(name), site.seat(to)));
        }
        let is_post = self.land.biome == Biome::Snow;
        let brings = is_post && self.lodge.bag.far.brought().is_some();
        brings.then(|| (Errand::Flag, site.seat(Voice::First)))
    }

    /// В какой день следующий вечер друзей. Ноль — на него ещё не звали.
    pub(in crate::world) fn evening_due(&self) -> i64 {
        self.tally(DUE)
    }

    pub(in crate::world) fn learn_evening(&mut self, due: i64) {
        if due > self.evening_due() {
            self.set_game(DUE, due.into());
        }
    }

    /// Утром того дня, когда у почты соберутся друзья, об этом говорят в любом краю.
    fn call_to_evening(&mut self) {
        let (day, due) = (self.clock.day, self.evening_due());
        let is_time = due > 0 && day >= due && (day - due) % AGAIN == 0;
        let is_morning = MORNING.contains(&self.clock.time) && !self.lodge.evening.is_on;
        if is_time && is_morning && self.tally(CALLED) != day {
            self.set_game(CALLED, day.into());
            self.recite_all(if self.land.biome == Biome::Snow {
                HERE
            } else {
                CALL
            });
        }
    }

    /// Только что прилетели с письмом или с флажком: карточка пару минут ведёт к домику.
    pub(super) fn follow_far_mail(&mut self) {
        self.learn_far_mail(FarMail::default());
        self.call_to_evening();
        let site = self.lodge.site;
        let has_lead = site.is_some_and(|site| self.far_lead(site).is_some());
        let bag = &mut self.lodge.bag;
        if has_lead && !replace(&mut bag.has_led, true) {
            bag.lead = LEADS;
        }
    }

    // ------------------------------------------------------------------ НА КРЫШЕ

    /// Место на крыше под этим номером, пока идёт вечер друзей. Номера гондол больше нуля, а эти — меньше.
    pub(in crate::world) fn perch(&self, ride: i64) -> Option<Vec2> {
        let site = self.lodge.site.filter(|_| self.lodge.evening.is_on)?;
        site.perch(usize::try_from(-1 - ride).ok()?)
    }

    fn free_perch(&self) -> Option<(i64, Vec2)> {
        let is_taken = |ride: i64| self.cats().any(|cat| cat.ride == Some(ride));
        let rides = (1..).map(|number: i64| -number);
        let mut seats = rides.map_while(|ride| Some((ride, self.perch(ride)?)));
        seats.find(|&(ride, _)| !is_taken(ride))
    }

    /// Позовут ли сейчас к друзьям на крышу: клавиша E у печки поднимет туда.
    pub fn can_climb(&self) -> bool {
        self.lodge.evening.is_on && !self.hero.is_perched() && self.free_perch().is_some()
    }

    pub(super) fn climb_to_friends(&mut self) {
        let Some((ride, seat)) = self.free_perch() else {
            return;
        };
        self.hero.board(ride, seat);
        self.hear(Sound::Place, -12.0, 1.4);
        self.jot(Memo::Story(StoryStep::Roof));
    }

    /// Котик сидит на крыше: E — разговор, а лапы заняты. Спускаются прыжком. `false` — он не там.
    pub(in crate::world) fn sit_with_friends(&mut self, held: bool) -> bool {
        if !self.hero.is_perched() {
            return false;
        }
        if self.key.is_fresh(held) {
            self.key.spend();
            self.ask_lodgers();
        }
        self.key.wait(held);
        self.paws.release();
        true
    }

    /// Где встанет тот, кто сохранился на крыше: у печки. Вечер кончится, а падать ему незачем.
    pub(in crate::world) fn under_the_roof(&self, hero: &Hero) -> Option<Vec2> {
        let site = self.lodge.site.filter(|_| hero.is_perched())?;
        Some(site.seat(Voice::First))
    }

    // ------------------------------------------------------------------ СЦЕНКИ И ВЕЧЕР

    /// Последняя реплика сценки: сумка, флажок, приглашение или салют.
    pub(super) fn end_far_skit(&mut self, site: Site, skit: Skit) {
        let far = self.lodge.bag.far;
        match skit {
            Skit::FarBag => {
                self.learn_far_mail(far.take());
                self.hear_from(site.seat(Voice::First), Sound::Pickup, -6.0, 0.9..=1.0);
                self.recite_all(TAKEN);
                self.jot_all(Memo::Story(StoryStep::FarTaken));
            }
            Skit::Far => {
                let Some(letter) = self.far_letter(self.land.biome) else {
                    return;
                };
                self.learn_far_mail(far.give(letter));
                self.lodge.bag.lead = 0.0;
                // Шесть писем Снега и дальние считают подряд: за каждое платят по разу.
                let number = MAIL.len() as i64 + self.lodge.bag.far.given();
                self.each_cat(|world| world.pay_mail(number));
                self.hear_from(site.seat(FAR[letter].1), Sound::Coin, -6.0, 1.1);
                self.recite_all(GIVEN);
                self.jot_all(Memo::Story(StoryStep::FarGiven));
            }
            Skit::Flag(letter) => {
                self.learn_far_mail(far.hang(letter.into()));
                self.lodge.bag.lead = 0.0;
                self.hear_from(site.hearth(), Sound::Place, -6.0, 1.3);
                self.jot_all(Memo::Story(StoryStep::FarFlag));
            }
            Skit::Invite => {
                self.lodge.evening.is_invited = true;
                // Сегодня уже позвали.
                self.learn_evening(self.clock.day);
                self.set_game(CALLED, self.clock.day.into());
                self.hear_from(site.hearth(), Sound::Fanfare, -6.0, 1.0);
                self.each_cat(|world| {
                    world.hand_over(Stack::new(Item::FIREWORK, ROCKETS.len() as u32));
                });
                self.recite_all(PLANET);
                self.jot_all(Memo::Story(StoryStep::FarPostman));
            }
            Skit::Gather(_) => {
                let evening = &mut self.lodge.evening;
                evening.played = evening.played.saturating_add(1);
                let next = evening.day + EVERY;
                if evening.played == TALES {
                    (evening.rockets, evening.wait) = (ROCKETS.len() as u8, GAP);
                    self.jot_all(Memo::Story(StoryStep::Evening));
                }
                self.learn_evening(next);
            }
            _ => {}
        }
    }

    /// Стемнело — друзья на крыше, рассвело — разлетелись по домам. Никто к ним не пришёл — соберутся и следующим вечером.
    pub(super) fn gather_friends(&mut self, site: Site) {
        let (is_dark, day) = (
            self.clock.is_dusk() || self.clock.is_night(),
            self.clock.day,
        );
        let evening = &mut self.lodge.evening;
        let is_due = evening.count == 0 || day >= evening.day + EVERY;
        let is_on = is_dark && (evening.is_on || evening.is_invited && is_due);
        let was_on = replace(&mut evening.is_on, is_on);
        if is_on && !was_on {
            (evening.day, evening.played) = (day, 0);
            evening.count += 1;
            // Никто не придёт — соберутся и завтра.
            self.learn_evening(day + 1);
            self.recite_all(EVENING);
        } else if was_on && !is_on {
            evening.rockets = 0;
            if evening.played == 0 {
                (evening.day, evening.count) = (day - EVERY, evening.count - 1);
            }
        }
        let evening = &mut self.lodge.evening;
        if !is_on {
            let lamps = evening.lamps.drain(..);
            lamps.for_each(|lamp| self.lights.remove(lamp));
        } else if evening.lamps.is_empty() {
            let lamps = LAMPS.map(|(aside, up)| {
                let Vec2 { x, y } = site.root().offset(aside, up);
                self.lights.add(Light {
                    x,
                    y,
                    radius: RADIUS + RADIUS_PER_POWER * GLOW,
                    power: GLOW,
                })
            });
            evening.lamps.extend(lamps);
        }
        if evening.rockets == 0 {
            return;
        }
        evening.wait -= STEP;
        if evening.wait > 0.0 {
            return;
        }
        (evening.rockets, evening.wait) = (evening.rockets - 1, GAP);
        let shot = evening.rockets;
        let look = evening.count * 11 + i64::from(shot) * 5;
        let at = site.root().offset(ROCKETS[usize::from(shot)], LOW);
        self.firework(at, look, 0.9 + 0.04 * f64::from(shot));
    }
}
