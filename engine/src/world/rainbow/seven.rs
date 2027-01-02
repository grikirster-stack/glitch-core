//! Ответы на сигнал ядра. Не путать с [`super::super::muster`]: там перекликаются сами игроки.
use super::super::{voyage::sights::SEATS, GameWorld, Memo, Phantom, Port, StoryStep, STEP};
use crate::{
    body::{center, TILE},
    catalog::Rgba,
    echo::song::{pitch, title, SCALE},
    knock::UNDER,
    light::Light,
    math::Vec2,
    profile::DEFAULT_NICK,
    seven::{Beat, Concert, ALL, BELL_DO, SANG},
    sound::{mixer::HEARING, Sound},
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};
use core::mem::take;

/// Цвет слов о перекличке (`RollCall.COLOR`), чем они начинаются и что поёт котёнок.
const INK: Rgba = Rgba::rgb(1.0, 0.92, 0.62);
const STARTS: [&str; 6] = [
    "Пока тихо",
    "На перекличке ",
    "Вся Первая семёрка на связи!",
    "«А кто восьмой?»",
    "Теперь твоя очередь!",
    "Мы ждём тебя у рощи «",
];
const SOLO: &str = "Котёнок запел первым, сам!";

/// Каким цветом говорят о перекличке в ленте. `None` — эти слова не о ней.
pub(in crate::world) fn ink(words: &str) -> Option<Rgba> {
    let is_ours = STARTS.iter().any(|start| words.starts_with(start)) || words.contains(SOLO);
    is_ours.then_some(INK)
}

impl GameWorld {
    /// Перекликается только свободный мир, начатый в Мурграде. Прилетевший из него в другой край не теряет историю.
    pub(in crate::world) fn has_seven(&self) -> bool {
        self.has_saga() && self.voyage.visited.contains(&Biome::Meadow)
    }

    fn full_answer(&self) -> u8 {
        let bits = self.seven_answers();
        if bits == ALL && self.echo.song.is_whole() {
            bits | SANG
        } else {
            bits
        }
    }

    /// Новые голоса в следующем сигнале. Счётчик уходов сигнала сам по себе не заменяет услышанные голоса.
    pub fn fresh_voices(&self) -> u8 {
        self.full_answer() & !self.rainbow.heard
    }

    pub fn heard_voices(&self) -> u8 {
        self.choir().voices & self.rainbow.heard
    }

    /// Песня прозвучала в этом прохождении. Письмо, сложенное после старого сигнала, дорогу само не открывает.
    pub fn heard_eighth(&self) -> bool {
        self.has_seven()
            && self.rainbow.sends > 0
            && self.full_answer() == u8::MAX
            && self.rainbow.heard == u8::MAX
    }

    /// Позывной котёнка уже слышали и сейчас ядро не поёт. Допевать имена в линзе ещё раз не требуется.
    pub fn can_visit_meeting(&self) -> bool {
        self.rainbow.concert.is_none() && self.heard_eighth()
    }

    pub(in crate::world) fn plant_meeting_seed(&mut self, mask: u8) -> bool {
        use crate::room::Fixture;
        let lens = self.room().is_some_and(|r| {
            r.things
                .iter()
                .any(|thing| matches!(thing.kind, Fixture::Telescope | Fixture::Map))
        });
        if !lens || !self.can_visit_meeting() || !self.echo.song.plant(mask) {
            return false;
        }
        let nick = self.sower.nick.clone();
        self.note("seed", &nick, 1);
        self.jot(Memo::Story(StoryStep::MeetingGift));
        if self.can_fly(Port::Cradle) {
            self.recite(crate::cradle::words::INVITES);
        }
        let name = title(&self.echo.song.tune(self.echo.song.color));
        let who = self.shown_nick();
        self.recite_friends(&format!("{who} сажает семечко у рощи «{name}»! Ночью загляни в телескоп, коснись огоньков и лети туда же."));
        true
    }

    pub(in crate::world) fn calls_from_core(&self) -> Option<(u8, String)> {
        let rainbow = &self.rainbow;
        if !self.has_seven()
            || rainbow.cell.is_none()
            || rainbow.next_arc().is_some()
            || rainbow.hold.is_some()
            || self.voyage.siege.fuels
            || rainbow.concert.is_some()
        {
            return None;
        }
        let bits = self.fresh_voices();
        let detail = match bits.count_ones() {
            0 => return None,
            _ if bits & SANG != 0 => {
                "Голосов теперь 7 из 7. Держи E у Радужного ядра — и слушай!".into()
            }
            1 => {
                let name = self.call_sign(bits.trailing_zeros() as u8);
                format!("Держи E у Радужного ядра — отзовётся «{name}»!")
            }
            n => format!("Держи E у Радужного ядра — новых голосов будет {n}!"),
        };
        Some((bits, detail))
    }

    fn letter_writer(&self, seat: u8) -> usize {
        crate::lore::letter_author(SEATS[usize::from(seat)] as u8 - 1)
    }

    /// У кого из семёрки завёлся двойник: его место в гамме.
    pub(in crate::world) fn twin_seat(&self) -> Option<u8> {
        (0..7).find(|&seat| self.letter_writer(seat) == self.land.lore.impostor)
    }

    fn call_sign(&self, seat: u8) -> &'static str {
        self.land.lore.crew[self.letter_writer(seat)].callsign
    }

    pub(super) fn begin_seven(&mut self) {
        if !self.has_seven() {
            return;
        }
        let all = self.full_answer();
        let voices = all & ALL;
        let invite = voices != 0 && all & !self.rainbow.heard != 0;
        let twin = self.twin_seat().filter(|&k| voices >> k & 1 == 1);
        let tune = if all & SANG != 0 {
            self.echo.song.tune(self.echo.song.color)
        } else {
            Vec::new()
        };
        let cell = self.rainbow.cell.unwrap_or(self.land.camp);
        self.stop_choir_light();
        if !self.bell_only {
            // Брошенные звёздочки гаснут вместе с ночными делами.
            self.stars.retain(|star| star.golden);
        }
        let mut show = Concert::new(center((cell.x, cell.y)), voices, tune, twin, invite);
        show.twin = self.echo.song.twin.first().copied().unwrap_or(0);
        self.rainbow.concert = Some(show);
        self.rainbow.heard |= all;
        if self.rainbow.sends == 1 {
            self.recite_all("Зелёнчик: Бип! Я понял, что передать: «Я здесь, отзовись!»");
        }
    }

    pub(in crate::world) fn step_seven(&mut self) {
        let Some(mut show) = self.rainbow.concert.take() else {
            return;
        };
        show.time += STEP;
        while let Some(beat) = show.next_beat() {
            self.strike_seven(&mut show, beat);
        }
        if show.finished() {
            self.stop_choir_light();
            self.lull_shadows();
        } else {
            self.rainbow.concert = Some(show);
        }
    }

    // ------------------------------------------------------------------ КТО СЛУШАЕТ

    /// Где поёт семёрка, пока её слушают тени и ниндзя. Тени — сны того же котёнка, а ниндзя забыли свои имена: под
    /// песню они стоят и никого не трогают. В Godot ночь шла своим чередом, и котика могли свалить посреди песни. Так же
    /// слушают и Луминару у озера, и новогодний бой колокольчика, и «Наши миры», когда те [поют вместе](super::super::greet).
    pub fn song_at(&self) -> Option<Vec2> {
        let show = self.rainbow.concert.as_ref();
        let show = show.filter(|_| !self.bell_only).map(|show| show.at);
        let feast = || self.lumin().map(|show| show.at);
        let show = show.or_else(feast).or_else(|| self.new_year_at());
        show.or_else(|| self.parade_at())
    }

    /// Слышно ли песню котику: дела подождут, пока она не кончится.
    pub(in crate::world) fn hears_song(&self) -> bool {
        let song = self.song_at();
        song.is_some_and(|at| at.distance_to(self.hero.position) <= HEARING)
    }

    /// Насколько видны слушатели: допели — и тени тают, пока огоньки улетают к звёздам.
    pub fn listeners(&self) -> f64 {
        if let Some(show) = self.lumin().filter(|show| show.is_first) {
            return show.fades();
        }
        let show = self.rainbow.concert.as_ref();
        show.filter(|_| !self.bell_only).map_or(1.0, Concert::fades)
    }

    /// Все дослушали: теней больше нет. Рыбок из копилки они оставляют, а лазутчик соседа идёт дальше по своим делам.
    pub(in crate::world) fn lull_shadows(&mut self) {
        if self.bell_only {
            return;
        }
        let mut pack = take(&mut self.phantoms);
        if pack.iter().any(Phantom::is_raider) {
            self.repel_raid();
        }
        for shade in pack.iter_mut().filter(|shade| !shade.is_spy()) {
            shade.drop_fish(self);
        }
        pack.retain(Phantom::is_spy);
        self.phantoms = pack;
    }

    /// Имена прозвучали — и ниндзя вспомнили свои. Остаётся тот, кому есть где работать, остальные расходятся. Никто не
    /// отозвался — ниндзя уходят, как пришли, в облачке дыма.
    pub(in crate::world) fn free_ninjas(&mut self, has_names: bool) {
        let mut squad = take(&mut self.ninjas);
        match squad.iter().filter(|ninja| ninja.is_spelled()).count() {
            _ if !has_names => {}
            0 => {}
            1 => self.recite_all("Ниндзя послушал семёрку — и вспомнил своё имя!"),
            _ => self.recite_all("Ниндзя послушали семёрку — и вспомнили свои имена!"),
        }
        for ninja in squad.iter_mut().filter(|ninja| ninja.is_spelled()) {
            if has_names {
                self.remind_name(ninja);
            } else {
                ninja.vanish(self);
            }
        }
        self.ninjas = squad;
    }

    fn stop_choir_light(&mut self) {
        if let Some(id) = self.rainbow.choir_light.take() {
            self.lights.remove(id);
        }
    }

    fn light_choir(&mut self, at: Vec2, power: f64) {
        self.stop_choir_light();
        let at = at.offset(0., -32.);
        self.rainbow.choir_light = Some(self.lights.add(Light {
            x: at.x,
            y: at.y,
            radius: 144.,
            power,
        }));
    }

    fn strike_seven(&mut self, show: &mut Concert, beat: Beat) {
        use Beat::*;
        let middle = show.at.offset(0., -64.);
        match beat {
            Call(long) => self.hear_seven(
                show.at,
                if long {
                    Sound::KnockDong
                } else {
                    Sound::KnockDing
                },
                -3.,
                1.,
            ),
            Seat(k) | Twin(k) => {
                if show.voices >> k & 1 == 0 {
                    return;
                }
                let twin = matches!(beat, Twin(_));
                let name = self.call_sign(k);
                // Своего имени у двойника не было, и он повторял чужое. Дали — отзывается сам и своим голосом.
                let own = self.echo.song.twin_title();
                let own = own.filter(|_| twin && show.twin != 0);
                let words = match &own {
                    Some(own) => crate::cradle::twin::answers(own),
                    None if twin => format!("…{name}…"),
                    None => format!("Я — {name}!"),
                };
                show.say(words, 1.6, Some(k));
                let mask = match own {
                    Some(_) => show.twin,
                    None => SCALE[usize::from(k)],
                };
                if !twin {
                    if self.rainbow.choir_light.is_none() {
                        self.light_choir(show.at, 1.1);
                    }
                    self.flash_island(mask);
                }
                self.hear_seven(
                    show.at + show.seat(k, false),
                    Sound::KnockDing,
                    if twin && show.twin == 0 { -13. } else { -2. },
                    BELL_DO * pitch(mask),
                );
            }
            Echo(long) => self.hear_seven(
                show.at.offset(0., f64::from(UNDER) * TILE),
                if long {
                    Sound::KnockPurr
                } else {
                    Sound::KnockDeep
                },
                0.,
                1.,
            ),
            Hush => {}
            Sing(k) | Join(k) => {
                let i = usize::from(k);
                let last = i + 1 == show.tune.len();
                let mask = show.tune[i];
                if matches!(beat, Sing(_)) {
                    let sung = title(&show.tune[..=i]);
                    show.say(format!("{sung}{}", if last { "!" } else { "…" }), 4., None);
                    self.hear_seven(middle, Sound::CatMeow, -4., pitch(mask));
                } else {
                    self.hear_seven(middle, Sound::KnockDing, -3., BELL_DO * pitch(mask));
                    if last {
                        self.hear_seven(middle, Sound::KnockDong, -5., BELL_DO);
                    }
                }
                self.flash_island(mask);
            }
            Say => {
                let words = if show.tune.is_empty() {
                    match show.voices.count_ones() {
                        0 if self.laps() => "Пока тихо: Первая семёрка далеко. Облети планету на котолёте — вдруг в окно залетит её письмо!".into(),
                        0 if self.flies_out() => "Пока тихо: Первая семёрка далеко. Слетай на котолёте к соседям — вдруг в окно залетит её письмо!".into(),
                        0 => "Пока тихо. Письма Первой семёрки — в других краях: сложишь письмо — автор отзовётся!".into(),
                        7 if self.echo.song.awake => "Вся Первая семёрка на связи! А котёнок пока только повторяет. Научи его семи именам: лапа ждёт у озера.".into(),
                        7 => "Вся Первая семёрка на связи! А котёнок пока только повторяет: он ещё учится.".into(),
                        n => format!("На перекличке {n} из 7! Кто молчит, видно в журнале: его письмо ещё не сложено."),
                    }
                } else {
                    let name = title(&show.tune);
                    format!("«{name}!» {SOLO} Это имя твоей рощи.")
                };
                if show.voices != 0 {
                    self.jot_all(Memo::Story(if show.tune.is_empty() {
                        StoryStep::RollCall
                    } else {
                        StoryStep::KittenSong
                    }));
                }
                self.recite_all(&words);
            }
            Ask => {
                show.say("А кто восьмой?".into(), 2., None);
                self.hear_seven(middle, Sound::KnockDing, -6., 1.);
            }
            Eighth => {
                let who = self.eighth_names();
                let greeting = if who.is_empty() { "это ты" } else { &who };
                show.say(format!("Мур, {greeting}!"), 6., None);
                let who = if who.is_empty() { "Это ты" } else { &who };
                self.tell_all(&format!("«А кто восьмой?» — спрашивает семёрка. {who}!"));
                self.hear_seven(middle, Sound::Fanfare, -9., 1.);
                self.jot_all(Memo::Story(StoryStep::Eighth));
            }
            Leave => {
                if !self.bell_only {
                    self.free_ninjas(show.voices != 0);
                }
                if show.invite {
                    if show.tune.is_empty() || !self.heard_eighth() {
                        self.recite_all("Теперь твоя очередь! Ночью загляни в телескоп и коснись наших огоньков.");
                    } else {
                        let name = title(&show.tune);
                        self.recite_all(&format!("Мы ждём тебя у рощи «{name}»! Ночью загляни в телескоп, коснись наших огоньков и лети."));
                    }
                }
                if self.rainbow.choir_light.is_some() {
                    self.light_choir(show.at, 0.55);
                }
            }
        }
    }

    pub fn eighth_names(&self) -> String {
        let nicks = (0..self.players()).map(|who| self.nick_of(who));
        let mut named = nicks.filter(|&nick| !nick.is_empty() && nick != DEFAULT_NICK);
        let mut names: Vec<_> = named.by_ref().take(4).collect();
        if named.next().is_some() {
            names.push("…");
        }
        names.join(", ")
    }

    fn hear_seven(&mut self, at: Vec2, sound: Sound, db: f64, pitch: f64) {
        self.each_cat(|world| {
            if at.distance_to(world.hero.position) <= HEARING {
                world.overhear(at, sound, db, pitch);
            } else if !matches!(sound, Sound::KnockPurr | Sound::KnockDeep) {
                world.ear.hear(sound, db - 14., pitch);
            }
        });
    }
}
