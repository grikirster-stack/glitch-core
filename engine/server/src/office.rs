//! Канцелярия сервера: файлы, с которыми он работает, пока идёт игра. Бумаги лежат на [столе](crate::Desk) у своего потока,
//! файл мира пишет ещё один ([`Vault`]), и ходы не ждут ни того ни другого.
//!
//! [`Office`] остаётся при игре: копит новости, отдаёт их на стол [поручением](Round), разносит [ответ](Reply) по миру и
//! решает, когда мир записать. [`Papers`] — сами бумаги: модератор, запреты входа, созвездие, дневник, просьбы соседей.

use crate::{
    crash,
    desk::Desk,
    head::{Found, Wish},
    links::{Beat, Envelope},
    locks,
    moderation::Deeds,
    vault::mark_alive,
    Bans, Diary, Hall, Heads, Links, Moderation, News, Vault,
};
use mur_glitch_core::world::{Arrival, Load, Trade, WorldId};
use mur_glitch_net::{Caller, Locks};
use std::{io, mem::take, path::PathBuf, time::SystemTime};

/// Раз в столько секунд заглядываем к соседним мирам и в список запретов входа, смотрим, не просят ли остановиться, и
/// отмечаем, что сервер жив.
const BEAT: f64 = 3.;
const BANS: f64 = 5.;
const STOP: f64 = 0.3;
const ALIVE: f64 = 300.;
/// Мир не записался — пробуем снова через столько: место на диске могло и освободиться.
const RETRY: f64 = 60.;
/// Диск молчит дольше — об этом узнает владелец: по игре этого больше не видно.
const SLOW: f64 = 5.;

/// Когда делать снова, секунды часов сервера.
#[derive(Default)]
struct Timer(f64);

impl Timer {
    fn is_due(&mut self, every: f64, clock: f64) -> bool {
        let is_due = clock >= self.0;
        if is_due {
            self.0 = clock + every;
        }
        is_due
    }
}

/// Поручение столу: что накопилось в игре с прошлого раза и куда пора заглянуть.
#[derive(Default)]
pub struct Round {
    now: i64,
    clock: f64,
    /// Новости и когда они случились: секунды Unix и часы сервера.
    news: Vec<(i64, f64, News)>,
    /// Кто сейчас играет: номер профиля и ник.
    present: Vec<(i64, String)>,
    wishes: Vec<Wish>,
    /// Кто стоит в дверях: не прилетел ли он от соседей.
    callers: Vec<Caller>,
    locks: Option<Locks>,
    /// Письма из других миров, которые уже в файле мира: записи о них можно стереть.
    done: Vec<Envelope>,
    /// Пора к соседним мирам: кто дома и чем торгует здешний сосед.
    beat: Option<(Vec<i64>, Option<Trade>)>,
    is_for_bans: bool,
    is_for_stop: bool,
    is_for_alive: bool,
}

/// Что ответили со стола.
#[derive(Default)]
pub struct Reply {
    journal: Vec<String>,
    deeds: Deeds,
    found: Vec<Found>,
    callers: Vec<(Caller, Option<Arrival>)>,
    /// Сколько отправлений было в поручении и что из них не улетело.
    posts: usize,
    lost: Vec<(WorldId, Load)>,
    beat: Option<Beat>,
    /// Список запретов входа стал другим.
    bans: Option<Bans>,
    must_stop: bool,
}

/// Бумаги на столе.
pub struct Papers {
    /// Файл мира. Рядом лежат замки котиков и отметка, что сервер жив.
    pub world: PathBuf,
    /// Файл, которым просят остановиться. Тот, что старше сервера, его не гасит.
    pub stop: PathBuf,
    pub started: SystemTime,
    pub watch: Option<Moderation>,
    pub links: Option<Links>,
    pub heads: Heads,
    pub bans: Bans,
    pub diary: Diary,
}

impl Papers {
    pub fn work(&mut self, round: Round) -> Reply {
        let Round { now, clock, .. } = round;
        let mut reply = Reply::default();
        for (now, clock, news) in round.news {
            self.file(news, now, clock, &mut reply);
        }
        if let Some(watch) = &mut self.watch {
            reply.deeds = watch.step(&round.present, now, clock);
        }
        reply.found = self.heads.visit(round.wishes);
        for caller in round.callers {
            let links = self.links.as_ref();
            let arrival = links.and_then(|links| links.arrival(caller.uid(), now));
            reply.callers.push((caller, arrival));
        }
        let locks = round.locks;
        let locks = locks.map(|locks| locks::write(&locks::path(&self.world), &locks));
        if let Some(Err(error)) = locks {
            let line = format!("СЕРВЕР: замки котиков не записались: {error}");
            reply.journal.push(line);
        }
        if let Some(links) = &mut self.links {
            round.done.iter().for_each(|envelope| links.done(envelope));
            let beat = round.beat;
            reply.beat = beat.map(|(home, trade)| links.step(&home, trade, now, clock));
        }
        if round.is_for_bans && self.bans.reload(now) {
            reply.bans = Some(self.bans.clone());
        }
        if round.is_for_stop {
            let touched = self.stop.metadata().and_then(|file| file.modified());
            reply.must_stop = touched.is_ok_and(|touched| touched > self.started);
        }
        if round.is_for_alive {
            mark_alive(&self.world, now);
        }
        reply
    }

    fn file(&mut self, news: News, now: i64, clock: f64, reply: &mut Reply) {
        match news {
            News::Flew(uid, _, to, is_paid) => {
                let links = self.links.as_ref();
                let flight = links.map(|links| links.send(uid, to, is_paid, now));
                if let Some(Err(error)) = flight {
                    let line = format!("СОЗВЕЗДИЕ: рейс не записался: {error}");
                    reply.journal.push(line);
                }
            }
            News::Posted(to, load) => {
                reply.posts += 1;
                let links = self.links.as_mut();
                let sent = links.map(|links| links.dispatch(to, &load, now));
                if let Some(Err(error)) = sent {
                    let line = format!("СОЗВЕЗДИЕ: в другой мир не улетело: {error}");
                    reply.journal.push(line);
                    reply.lost.push((to, load));
                }
            }
            News::Landed(uid, ..) => {
                if let Some(links) = &self.links {
                    links.land(uid);
                }
            }
            News::Played(played) => reply.journal.extend(self.diary.write(&played)),
            News::Fell(fall) => {
                reply
                    .journal
                    .push(match crash::write(&self.world, now, &fall.story) {
                        Ok(path) => format!("ОШИБКА: что случилось — {}", path.display()),
                        Err(error) => format!("ОШИБКА: запись о ней не легла в файл: {error}"),
                    })
            }
            news => {
                if let Some(watch) = &mut self.watch {
                    watch.listen(&news, now, clock);
                }
            }
        }
    }

    /// Сервер выключен. Соседи сразу увидят, что мир спит, а в срок хозяев время с этой секунды не идёт.
    fn sleep(self, now: i64) {
        if let Some(links) = &self.links {
            links.sleep();
        }
        mark_alive(&self.world, now);
    }
}

/// Та часть канцелярии, что остаётся при игре.
#[derive(Default)]
pub struct Office {
    /// Что сказать в журнал сервера.
    pub journal: Vec<String>,
    /// Просят ли остановиться.
    pub must_stop: bool,
    has_links: bool,
    round: Round,
    beat: Timer,
    bans: Timer,
    stop: Timer,
    alive: Timer,
    /// Когда отдали поручение, на которое ждём ответа, и сказали ли, что ждём давно.
    given: f64,
    is_slow: bool,
    /// Зачем писать мир и не раньше какой секунды.
    why: Option<&'static str>,
    retry: f64,
    /// Письма из других миров, которых в файле мира ещё нет, и те, что в файле, который сейчас пишется.
    opened: Vec<Envelope>,
    filed: Vec<Envelope>,
    /// Сколько отправлений ещё не легло в чужие ящики.
    sending: usize,
}

impl Office {
    /// `has_links` — у мира есть соседние серверы.
    pub fn new(has_links: bool) -> Self {
        Self {
            has_links,
            ..Self::default()
        }
    }

    /// Прошёл шаг мира, и вот его новости. Мир пишем первым, пока о каждой перемене в нём уже сказано новостью: ответ со
    /// стола принесёт новые. `clock` — часы сервера в секундах: в отличие от `now`, назад они не ходят.
    pub fn step(
        &mut self,
        hall: &mut Hall,
        vault: &mut Vault,
        desk: &mut Desk<Papers, Round, Reply>,
        news: Vec<News>,
        now: i64,
        clock: f64,
    ) {
        self.note(hall, news, now, clock);
        self.write(hall, vault, now, clock);
        let waited = clock - self.given;
        if let Some(reply) = desk.take() {
            if take(&mut self.is_slow) {
                let line = format!("СЕРВЕР: диск ответил через {waited:.0} с");
                self.journal.push(line);
            }
            self.hand(hall, reply, clock);
        }
        if !desk.is_busy() {
            self.given = clock;
            desk.give(self.errand(hall, now, clock));
        } else if waited >= SLOW && !self.is_slow {
            self.is_slow = true;
            let line =
                "СЕРВЕР: диск не отвечает: игра идёт, а разговор, почта и запреты входа ждут";
            self.journal.push(line.into());
        }
    }

    /// Запомнить, что случилось: до стола оно доедет с ближайшим поручением.
    pub fn note(&mut self, hall: &mut Hall, news: Vec<News>, now: i64, clock: f64) {
        for news in news {
            match news {
                News::Save(why) => {
                    self.why = Some(why);
                    continue;
                }
                News::Opened(envelope) => {
                    self.why = Some("пришло из другого мира");
                    self.opened.push(envelope);
                    continue;
                }
                News::Posted(..) => self.sending += 1,
                _ => (),
            }
            self.round.news.push((now, clock, news));
        }
        self.round.callers.extend(hall.take_callers());
        let (wishes, lines) = hall.wishes(now, clock);
        self.round.wishes.extend(wishes);
        self.journal.extend(lines);
        if let Some(locks) = hall.take_locks() {
            self.round.locks = Some(locks);
        }
    }

    /// Собрать поручение: стол свободен.
    pub fn errand(&mut self, hall: &mut Hall, now: i64, clock: f64) -> Round {
        let is_beat = self.has_links && self.beat.is_due(BEAT, clock);
        Round {
            now,
            clock,
            present: hall.present(),
            beat: is_beat.then(|| (hall.at_home(), hall.trade())),
            is_for_bans: self.bans.is_due(BANS, clock),
            is_for_stop: self.stop.is_due(STOP, clock),
            is_for_alive: self.alive.is_due(ALIVE, clock),
            ..take(&mut self.round)
        }
    }

    /// Разнести ответ по миру.
    pub fn hand(&mut self, hall: &mut Hall, reply: Reply, clock: f64) {
        self.journal.extend(reply.journal);
        let Deeds {
            crossings,
            said,
            is_closed,
        } = reply.deeds;
        self.journal.extend(said);
        hall.obey(crossings, is_closed);
        for (caller, arrival) in reply.callers {
            hall.let_in(caller, arrival);
        }
        for Found {
            room,
            plan,
            trouble,
        } in reply.found
        {
            let line = |error| format!("СОСЕД: просьба не записалась: {error}");
            self.journal.extend(trouble.map(line));
            if let Some(plan) = plan {
                hall.draw(room, plan, clock);
            }
        }
        // Этого в здешнем мире уже нет, и файл пора обновить: упади сервер сейчас, было бы и здесь, и там.
        if reply.posts > reply.lost.len() {
            self.why = Some("отправлено в другой мир");
        }
        self.sending -= reply.posts;
        for (to, load) in reply.lost {
            hall.take_back(to, load);
        }
        if let Some(Beat { sisters, envelopes }) = reply.beat {
            hall.show_worlds(sisters);
            let envelopes = envelopes.into_iter();
            envelopes.for_each(|envelope| hall.deliver(envelope));
        }
        if let Some(bans) = reply.bans {
            let line = format!("СЕРВЕР: запретов входа теперь {}", bans.len());
            self.journal.push(line);
            let gone = hall.bar(bans.door()).into_iter();
            self.journal.extend(gone.map(|(uid, nick)| {
                let tag = bans.tag(uid);
                format!(
                    "МОДЕРАЦИЯ: вход закрыт владельцем сервера — игрок {nick} (метка {tag}) отключён"
                )
            }));
        }
        self.must_stop |= reply.must_stop;
    }

    /// Всё ли, что летело из мира в мир, уже на месте.
    pub fn is_settled(&self, hall: &Hall) -> bool {
        self.sending == 0 && !hall.has_letters()
    }

    /// Записать мир, если пора и прошлая запись кончилась. Отправленное в другие миры сперва должно лечь в их ящики:
    /// упади сервер между записью мира и этим, оно пропало бы и здесь, и там.
    pub fn write(&mut self, hall: &mut Hall, vault: &mut Vault, now: i64, clock: f64) {
        let Some(last) = vault.written() else {
            return;
        };
        self.settle(last, clock);
        if self.sending == 0 && clock >= self.retry {
            self.save(hall, vault, now);
        }
    }

    fn save(&mut self, hall: &mut Hall, vault: &mut Vault, now: i64) {
        let Some(why) = self.why.take() else {
            return;
        };
        self.journal.push(format!("СЕРВЕР: пишу мир — {why}"));
        self.filed.append(&mut self.opened);
        // О прошлой записи уже сказано.
        let _ = vault.save(hall.save(), now);
    }

    /// Запись мира кончилась. Не удалась — письма, которые были в том файле, ещё не спасены.
    fn settle(&mut self, last: io::Result<()>, clock: f64) {
        match last {
            Ok(()) => self.round.done.append(&mut self.filed),
            Err(error) => {
                let line = format!("СЕРВЕР: мир не записался: {error}");
                self.journal.push(line);
                self.opened.append(&mut self.filed);
                self.why = Some("прошлая запись не удалась");
                self.retry = clock + RETRY;
            }
        }
    }

    /// Сервер выключают: дописать мир, отпустить котиков и разобрать стол. В ответе — строки для журнала и записался ли мир.
    pub fn close(
        mut self,
        hall: &mut Hall,
        vault: &mut Vault,
        desk: Desk<Papers, Round, Reply>,
        now: i64,
        clock: f64,
    ) -> (Vec<String>, io::Result<()>) {
        self.settle(vault.finish(), clock);
        if !hall.is_asleep() || hall.is_dirty() {
            self.why = Some("остановка");
        }
        self.save(hall, vault, now);
        let played = hall.end_sessions(now).into_iter();
        let played = played.map(|played| (now, clock, News::Played(played.into())));
        self.round.news.extend(played);
        hall.close();
        let saved = vault.finish();
        if saved.is_ok() {
            self.round.done.append(&mut self.filed);
        }
        let (mut papers, reply) = desk.clear();
        let last = papers.work(self.errand(hall, now, clock));
        for reply in reply.into_iter().chain([last]) {
            self.hand(hall, reply, clock);
        }
        papers.sleep(now);
        (self.journal, saved)
    }
}
