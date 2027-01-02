//! Друзья приходят в мир и уходят (scripts/net/net_coop.gd, `Save._net_gather`). Рюкзак, здоровье и место
//! вышедшего ждут его по номеру профиля в том же разделе `players`, что и у игры на Godot, а навыки, рыбки и
//! книги он приносит с собой.

pub(super) mod home;
mod mend;
pub(super) mod moving;
pub(super) mod story;

use super::{
    mates::{Guest, Mate, Warden},
    talk::Talk,
    GameWorld, Port,
};
use crate::state::State;
use crate::{
    catalog::balance::QUIET_NIGHTS,
    chat::Mode,
    godot::{Dictionary, Variant},
    profile::plain_uid,
    skills::Perks,
};
use alloc::vec::Vec;

/// Раздел файла с теми, кто здесь уже играл.
const PLAYERS: &str = "players";
/// В записи котика, который улетел в другой край вселенной: в какой. Рюкзака в ней нет.
const FLOWN: &str = "flown";
/// Ближе стольких точек к лагерю котик, считай, и не ходил.
const IDLE: f64 = 32.0;
/// Пробыл в мире столько секунд — хроника запишет, что он тут играл.
const STAYS: f64 = 30.0;

fn rows(players: Option<&Variant>) -> &[(Variant, Variant)] {
    let players = players.and_then(Variant::as_dictionary);
    players.map_or(&[], |players| &players.0)
}

/// Котики ждут своих игроков под теми номерами, какие у профилей теперь, а не под какими их записала игра на Godot.
pub(super) fn plain_uids(tree: &mut Variant) {
    let Some(Variant::Dictionary(players)) = tree.get_mut(PLAYERS) else {
        return;
    };
    for (key, _) in &mut players.0 {
        if let Variant::Int(uid) = key {
            *uid = plain_uid(*uid);
        }
    }
}

impl GameWorld {
    /// Открыть мир друзьям. Хозяин играет в нём и один, и он же решает, чем здесь говорят.
    pub fn open_to_friends(&mut self, chat: Mode) {
        if !self.is_open_to_friends() {
            let host = Guest::blank(0, self.player());
            self.mates = Vec::from([Mate::new(host, self.spawn)]);
            self.talk.mode = chat;
            self.tame_screens();
        }
    }

    /// Отдать мир серверу: хозяина в нём нет, все приходят в гости. Котик из файла мира — теперь сторож.
    pub fn open_to_guests(&mut self, chat: Mode) {
        if self.is_served() {
            return;
        }
        if self.is_open_to_friends() {
            self.close_to_friends();
        }
        self.open_to_friends(chat);
        self.warden = Warden::Alone;
        self.adopt_chests();
        self.adopt_owners();
    }

    /// Больше никого не ждём: кто ещё играл, уходит.
    pub fn close_to_friends(&mut self) {
        for who in (1..self.players()).rev() {
            self.part(self.uid_of(who));
        }
        if let Warden::Aside(_) = self.warden {
            self.part(self.uid_of(0));
        }
        self.share_turn();
        self.warden = Warden::None;
        self.mates.clear();
        self.talk = Talk::default();
    }

    /// Друг пришёл. Возвращает его место. Кто здесь уже бывал, получает своего котика, а новичок встаёт у
    /// лагеря с тем же набором, с каким начинают игру. Первый новичок в мире, который приехал из игры, — [хозяин](moving).
    pub fn join(&mut self, guest: Guest) -> usize {
        if let Some(who) = self.seat_of(guest.uid) {
            return who;
        }
        let (who, known) = self.seat(guest);
        let is_known = known.is_some();
        let known = known.or_else(|| self.move_in(who));
        let is_host = !is_known && known.is_some();
        self.as_cat(who, |world| {
            world.step_in(known);
            if is_host {
                world.greet_settler();
            }
        });
        // С гостинцем прилетают из дома: такой гость выходит из котолёта, как и тот, кто прилетел от соседей.
        if self.has_treat(who) {
            self.step_out(who);
        }
        // Пока мир спал, проверить сроки было некому.
        self.sweep_farms();
        who
    }

    /// Котик прилетел из другого края вселенной: он здесь со всеми вещами, а двор свой найдёт таким, каким оставил.
    /// `cat` — что вернул [`GameWorld::copy_cat`]. `None` — байты испорчены или он уже тут.
    pub(super) fn land_cat(&mut self, uid: i64, mut cat: &[u8]) -> Option<usize> {
        let mut cat = Mate::read(&mut cat)?;
        if self.seat_of(uid).is_some() {
            return None;
        }
        let hums = self.ear.of_guest(&self.night);
        let (who, known) = self.seat(Guest::blank(uid, self.player()));
        self.as_cat(who, |world| {
            world.take_cat(&mut cat);
            world.ear.move_to(&hums);
            // Что было у его двора, помнит этот край, а о прежнем здесь говорить не о чем.
            home::change_marks(&mut world.entry, known.as_ref());
            world.welcome = world.welcome_back();
            // Причуда звезды осталась там, где звезда.
            world.settle_in();
            world.open_guest_purse();
            world.return_to_yard();
        });
        self.sweep_farms();
        Some(who)
    }

    /// Дать котику место. Второе — его запись: каким он отсюда ушёл.
    fn seat(&mut self, guest: Guest) -> (usize, Option<Variant>) {
        let uid = guest.uid;
        self.share_turn();
        self.open_to_friends(Mode::default());
        self.expect_owner(uid);
        let known = self.take_parked(uid);
        let mut mate = Mate::new(guest, self.spawn);
        mate.traits = self.rules.change(mate.traits);
        mate.ear = self.ear.of_guest(&self.night);
        self.mates.push(mate);
        if matches!(self.warden, Warden::Alone) {
            self.relieve_warden();
        }
        (self.mates.len() - 1, known)
    }

    /// С чем котик, чей ход, пришёл бы сюда снова.
    pub fn guest(&self) -> Guest {
        Guest {
            uid: self.uid,
            player: self.player(),
            purse: self.purse.clone(),
            book: self.book,
            album: self.album,
            laurels: self.laurels,
            sower: self.sower.clone(),
            look: self.statue_look,
            sewn: self.sewn,
            word: self.brought.word,
            greets: self.greets.clone(),
        }
    }

    fn step_in(&mut self, known: Option<Variant>) {
        match known {
            // Рюкзак этого котика в другом краю, а туда отсюда уже не попасть: край вынули из вселенной. Он начинает
            // заново, но свой двор узнаёт.
            Some(mut entry) if entry.get(FLOWN).is_some() => {
                entry.set_or_drop(FLOWN, None::<i64>);
                self.entry = entry;
                self.welcome = self.welcome_back();
                self.give_starter_items();
            }
            Some(entry) => {
                let player = self.player();
                self.read_cat(entry.get("state").unwrap_or(&Variant::Nil), player);
                self.deaths = entry.get("stats").map_or(0, |stats| stats.int("deaths", 0));
                if entry.flag("dead", false) || self.hero.is_dead() {
                    self.respawn();
                }
                // При входе окно рюкзака закрыто. Если сервер записался с вещью в лапе, вернуть её
                // обычным путём: в рюкзак, а когда он полон — под ноги. Старое поле не переносим второй раз.
                let mut entry = entry;
                self.hand = super::stack(&entry.take("held_stack"));
                if !self.hand.is_empty() {
                    self.close_bag();
                }
                self.entry = entry;
                self.welcome = self.welcome_back();
            }
            None => {
                self.give_starter_items();
                self.hero.quiet = self.quiet_nights();
            }
        }
        self.brought.recall(&self.entry);
        if self.is_workshop() {
            self.prepare_workshop();
        }
        if self.is_beyond() {
            self.settle_in();
        }
        self.open_guest_purse();
        self.return_to_yard();
    }

    /// Сколько рассветов новенького не будут замечать. Первые две ночи тихие в любом мире, но мир сервера живёт давно, и к
    /// тому, кто пришёл на тысячный день, в первую же ночь вышли бы двойник и отряд ниндзя. В первый день хватит и общих, а
    /// где бояться некого, беречь не от кого.
    fn quiet_nights(&self) -> u8 {
        let is_usual = !self.is_workshop() && !self.is_story() && !self.is_beyond();
        let is_scary = is_usual && !self.is_night_calm();
        if !self.is_served() || self.clock.day < 2 || !is_scary {
            return 0;
        }
        // Если ночь уже идёт, целой она не была бы.
        QUIET_NIGHTS as u8 + u8::from(self.clock.is_night())
    }

    /// Новенький ли в этом мире котик с таким номером профиля: первые ночи его никто не тронет.
    pub fn is_newcomer(&self, uid: i64) -> bool {
        self.seat_of(uid).is_some_and(|who| !self.is_local(who))
    }

    /// Бывал ли тут раньше котик, чей ход: вступление этого мира он уже слышал.
    pub fn has_been_here(&self) -> bool {
        self.entry != Variant::Nil
    }

    /// Свой ли тут котик на этом месте: новенького ночь обходит стороной.
    pub(super) fn is_local(&self, who: usize) -> bool {
        self.cat(who).quiet == 0
    }

    /// Для скольких котиков эта ночь: новенькие её не тяжелят. Кроме них никого — она такая же, как для одного.
    pub(super) fn locals(&self) -> usize {
        let locals = (0..self.players()).filter(|&who| self.is_local(who));
        locals.count().max(1)
    }

    /// Друг вышел. Его постройки стоят как стояли, а котик ждёт здесь со всеми вещами.
    pub fn part(&mut self, uid: i64) {
        // Хозяин мира и сторож сервера не выходят.
        let Some(who) = self.seat_of(uid).filter(|_| uid != 0) else {
            return;
        };
        let entry = self.as_cat(who, |world| {
            world.close_bag();
            world.leave_toys();
            world.drop_grave();
            world.leave_yard();
            let flown = world.flown.as_ref().map(|flown| flown.to);
            let flown = flown.filter(|to| !matches!(to, Port::World(_) | Port::Home));
            if let Some(to) = flown {
                return Some(world.stub(to));
            }
            // Друга хозяйства помним и такого: хозяину надо видеть, как его зовут.
            let is_kept = world.entry != Variant::Nil || world.is_befriended(uid);
            (is_kept || !world.is_untouched()).then(|| world.save_guest(world.seated()))
        });
        self.share_turn();
        self.see_owner(uid);
        self.forget_waits(uid);
        // Новости этого шага называют котиков по местам, а места сдвинутся.
        self.forget_news();
        self.drops.events.clear();
        let is_last = self.players() == 1;
        let hums = self.ear.of_guest(&self.night);
        self.warden = match core::mem::take(&mut self.warden) {
            // Вышел последний гость — сторож снова на месте. Что гудит в вентиляциях, он без гостей не слышал.
            Warden::Aside(mut warden) if is_last => {
                warden.ear = hums;
                self.mates.push(*warden);
                Warden::Alone
            }
            warden => warden,
        };
        self.vacate(who);
        if let Some(entry) = entry {
            self.park(uid, entry);
        }
    }

    /// Что остаётся от котика, чей ход, когда он улетел в другой край вселенной (`Universe.stub`): как его зовут и какой
    /// у него тут двор. Рюкзака и места в записи нет, иначе здесь ждал бы второй.
    fn stub(&self, to: Port) -> Variant {
        let whole = self.save_guest(self.seated());
        home::stub(&whole, &to.id())
    }

    /// Этот котик со всеми вещами ждёт в крае `to`, а здесь лежит его старая запись. Такое бывает в мире, где раньше
    /// играли дома: друзья летали вместе с хозяином, а прежний край помнил их рюкзаки.
    pub fn forget_twin(&mut self, uid: i64, to: Port) {
        if let Some(entry) = self.take_parked(uid) {
            self.park(uid, home::stub(&entry, &to.id()));
        }
    }

    /// Кто ждёт здесь своего игрока вместе с рюкзаком. Улетевшие не в счёт.
    pub(super) fn waiting_cats(&self) -> Vec<i64> {
        let rows = rows(self.rest.get(PLAYERS)).iter();
        let rows = rows.filter(|(_, entry)| entry.get(FLOWN).is_none());
        rows.filter_map(|(uid, _)| uid.as_int()).collect()
    }

    fn park(&mut self, uid: i64, entry: Variant) {
        let mut players = rows(self.rest.get(PLAYERS)).to_vec();
        players.push((uid.into(), entry));
        let players = Variant::Dictionary(Dictionary(players));
        self.rest.set(PLAYERS, players);
    }

    /// Он ничего тут не сделал: ни разу не погиб, стоит, где появился, и с тем же набором. Такого мир не
    /// хранит — вернётся таким же новичком.
    fn is_untouched(&self) -> bool {
        let at_home = self.hero.position.distance_to(self.spawn) <= IDLE;
        let bare = self.gifts.worn == Perks::default();
        self.deaths == 0 && at_home && bare && !self.is_story() && self.has_only_kit()
    }

    /// Забрать котика, который ждал своего игрока.
    fn take_parked(&mut self, uid: i64) -> Option<Variant> {
        let mut players = rows(self.rest.get(PLAYERS)).to_vec();
        let known = players
            .iter()
            .position(|(key, _)| key.as_int() == Some(uid))?;
        let (_, entry) = players.remove(known);
        let players = (!players.is_empty()).then(|| Variant::Dictionary(Dictionary(players)));
        self.rest.set_or_drop(PLAYERS, players);
        Some(entry)
    }

    /// Запись котика, который ждёт своего игрока.
    fn parked(&self, uid: i64) -> Option<&Variant> {
        let mut players = rows(self.rest.get(PLAYERS)).iter();
        let found = players.find(|(key, _)| key.as_int() == Some(uid));
        found.map(|(_, entry)| entry)
    }

    /// Как его зовут. Пусто — такого нет.
    pub(super) fn parked_nick(&self, uid: i64) -> &str {
        self.parked(uid).map_or("", |entry| entry.text("nick", ""))
    }

    /// Когда он ушёл, секунды Unix. `None` — такого нет, или отметки ещё не ставили.
    pub(super) fn left_at(&self, uid: i64) -> Option<i64> {
        self.parked(uid).map(home::left).filter(|&at| at > 0)
    }

    /// Кто ждёт своего игрока, летит в новый край вместе со всеми. Его двор остаётся в прежнем.
    pub(super) fn carry_parked(&mut self, old: &Self) {
        let mut players = old.rest.get(PLAYERS).cloned();
        if let Some(Variant::Dictionary(rows)) = &mut players {
            rows.0
                .iter_mut()
                .for_each(|(_, entry)| home::forget_farm(entry));
        }
        self.rest.set_or_drop(PLAYERS, players);
    }

    /// Все, кроме хозяина: кто играет сейчас и кто ждёт с прошлого раза. `None` — друзей тут не было.
    pub(super) fn save_players(&self) -> Option<Variant> {
        let mut players = rows(self.rest.get(PLAYERS)).to_vec();
        let guests = (0..self.players()).filter(|&who| self.uid_of(who) != 0);
        for who in guests {
            players.push((self.uid_of(who).into(), self.save_guest(who)));
        }
        (!players.is_empty()).then(|| Variant::Dictionary(Dictionary(players)))
    }

    /// Хроника то и дело смотрит, кто играет.
    pub(super) fn note_guests(&mut self) {
        if self.is_open_to_friends() && !self.is_story() && self.chronicle.looks() {
            self.meet_guests();
        }
    }

    /// Кто сейчас играет, тот гость этой смены. Кто заглянул на минутку, не в счёт.
    pub(super) fn meet_guests(&mut self) {
        if !self.is_open_to_friends() {
            return;
        }
        let (day, now) = (self.clock.day, self.chronicle.watched());
        self.each_cat(|world| {
            let since = *world.since.get_or_insert(now);
            if now - since >= STAYS {
                world.chronicle.meet(day, &world.sower.nick);
            }
        });
    }
}
