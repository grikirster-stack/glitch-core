//! Слово в чужом небе (docs/adr/0039-answer-me.md, шестидесятый и шестьдесят шестой проходы). Дома [хор у озера](super::echo)
//! повторил слово котика на все миры. И вот котик в гостях, у друга или в «Наших мирах»: стемнело, и над ним складываются те же
//! огоньки. Горят они до рассвета, и видит их каждый, кто здесь играет. Слово приносит профиль, и своего текста в нём нет: это три
//! слога из семи.
//!
//! Котик ушёл, а слово осталось: мир помнит последних гостей и зажигает их слова каждый вечер, с подписью. Один на сервере — и всё
//! равно видно, кто тут бывал.

use super::{GameWorld, STEP};
use crate::{
    afar::{Name, SYLLABLES},
    chat::is_name,
    echo::{lumin::words, song::pitch},
    godot::Variant,
    seven::BELL_DO,
    sound::Sound,
    state::State,
};
use alloc::{
    string::{String, ToString},
    vec::Vec,
};

/// Столько секунд огоньки складываются в картинку, и вот когда звучат слоги.
const DRAWS: f64 = 6.0;
const SUNG: [f64; SYLLABLES] = [0.4, 1.0, 1.6];
/// Свой слог котик слышит громче, чем чужой.
const LOUD: f64 = -9.0;
const QUIET: f64 = -17.0;
/// Поле записи котика: о каком слове ему здесь уже говорили.
const FIELD: &str = "word";
/// Столько картинок помещается в небе.
pub(crate) const PLACES: usize = 5;
/// Раздел мира со словами гостей, скольких последних он помнит и букв в нике.
const BOOK: &str = "sky_words";
const KEPT: usize = 8;
const NICK: usize = 16;
/// Слова тех, кого тут нет, загораются тихо и друг за другом: следующее — через столько секунд.
const GAP: f64 = 2.0;
/// Столько имён лента называет разом.
const NAMED: usize = 3;

/// Картинка в небе.
#[derive(Clone, Debug, PartialEq)]
pub struct SkyWord {
    pub word: Name,
    /// Какая её часть уже горит.
    pub drawn: f64,
    /// Подпись: чья она. У своей и у той, что сложил здешний хор, подписи нет.
    pub nick: String,
}

/// Слово, с которым котик пришёл, и что с ним стало здесь.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Brought {
    /// `None` — на все миры у него ещё не пели.
    pub word: Option<Name>,
    /// Сколько секунд оно складывается в небе. Ноль — этим вечером ещё не загоралось.
    time: f64,
    /// О каком слове здесь уже сказала лента и о каком — сосед. Это помнит запись котика в файле мира.
    told: Option<Name>,
    met: Option<Name>,
    /// День, когда сосед о нём спросил.
    asked: i64,
    /// Сказали ли ему в этот приход, чьи ещё слова горят в небе.
    has_read: bool,
}

/// Слово гостя, и как его подписать.
#[derive(Clone, Debug, PartialEq, State)]
struct Signed {
    uid: i64,
    nick: String,
    word: Name,
}

/// Чьи слова горели над этим миром: последние — в конце.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Skybook {
    guests: Vec<Signed>,
    /// Сколько секунд этим вечером загораются слова тех, кого тут нет.
    time: f64,
}

impl Skybook {
    pub fn read(game: &Variant) -> Self {
        let signed = |saved: &Variant| {
            let [uid, nick, word] = saved.as_array()? else {
                return None;
            };
            // Ник проверили у входа, а читать его будут все, поэтому проверим и тут: фильтр мог поумнеть.
            let nick = Some(short(nick.as_str()?)).filter(|nick| is_name(nick));
            Some(Signed {
                uid: uid.as_int()?,
                nick: nick.unwrap_or_default(),
                word: Name::numbered(word.as_int()?)?,
            })
        };
        let guests = game.list(BOOK).iter().filter_map(signed);
        Self {
            guests: guests.take(KEPT).collect(),
            time: 0.0,
        }
    }

    pub fn save(&self, game: &mut Variant) {
        let guests = self.guests.iter().map(|Signed { uid, nick, word }| {
            let signed = [
                Variant::Int(*uid),
                nick.as_str().into(),
                word.number().into(),
            ];
            signed.into_iter().collect::<Variant>()
        });
        let is_known = !self.guests.is_empty();
        game.set_or_drop(BOOK, is_known.then(|| guests.collect::<Variant>()));
    }

    /// Слово этого котика горит сейчас. Не помещаются все — забывают того, кто был раньше всех.
    fn sign(&mut self, uid: i64, nick: &str, word: Name) {
        self.guests.retain(|signed| signed.uid != uid);
        if self.guests.len() >= KEPT {
            self.guests.remove(0);
        }
        self.guests.push(Signed {
            uid,
            nick: short(nick),
            word,
        });
    }
}

fn short(nick: &str) -> String {
    nick.trim().chars().take(NICK).collect()
}

impl Brought {
    pub fn new(word: Option<Name>) -> Self {
        Self {
            word,
            ..Self::default()
        }
    }

    /// Что здесь помнят о прошлых визитах котика.
    pub fn recall(&mut self, entry: &Variant) {
        let known = entry.list(FIELD).iter();
        let mut known = known.map(|number| number.as_int().and_then(Name::numbered));
        (self.told, self.met) = (known.next().flatten(), known.next().flatten());
    }

    pub fn save(self, entry: &mut Variant) {
        let known = [self.told, self.met].into_iter();
        let known = known.map(|word| Variant::Int(word.map_or(-1, Name::number)));
        let is_known = self.told.is_some();
        entry.set_or_drop(FIELD, is_known.then(|| known.collect::<Variant>()));
    }
}

impl GameWorld {
    /// Горят ли здесь слова. В главе, в мастерской, на звезде и в новом мире им не место.
    fn takes_words(&self) -> bool {
        let is_busy = self.is_story() || self.is_workshop() || self.is_beyond();
        !is_busy && !self.bell_only
    }

    /// Видно ли этому котику небо: он не в доме и не в шахте.
    fn sees_sky(&self, who: usize) -> bool {
        let hero = self.cat(who);
        !hero.indoors && !self.is_far_below(hero)
    }

    /// Те, чьи слова тут помнят, а самих сейчас нет: кто был последним, тот первый.
    fn missed(&self) -> impl Iterator<Item = &Signed> {
        let guests = self.skybook.guests.iter().rev();
        guests.filter(|signed| self.seat_of(signed.uid).is_none())
    }

    /// Слова загораются по одному, когда мир допоёт своё, а гаснут на рассвете. Сперва — слова тех, кто здесь. Котик в доме или в
    /// шахте — его слово подождёт, пока он выйдет: увидеть его первым должен он сам.
    pub(super) fn tend_words(&mut self) {
        let is_alone = !self.is_open_to_friends();
        if is_alone && self.skybook.guests.is_empty() || !self.takes_words() {
            return;
        }
        if !self.is_awake_below() {
            self.skybook.time = 0.0;
            for who in 0..self.players() {
                self.brought_mut(who).time = 0.0;
            }
            return;
        }
        let is_quiet = !self.knock.is_ringing() && self.has_bell_sung() && !self.is_choral();
        let waits = |&who: &usize| {
            let brought = self.brought(who);
            let is_due = self.uid_of(who) != 0 && brought.word.is_some() && brought.time < DRAWS;
            is_due && (brought.time > 0.0 || self.sees_sky(who))
        };
        if let Some(who) = (0..self.players()).find(waits) {
            if is_quiet || self.brought(who).time > 0.0 {
                self.light_word(who);
            }
            return;
        }
        let whole = DRAWS + GAP * PLACES as f64;
        let is_lit = self.skybook.time > 0.0;
        if self.skybook.time < whole && (is_quiet || is_lit) && self.missed().next().is_some() {
            self.skybook.time += STEP;
        }
        if self.skybook.time >= DRAWS && self.is_served() {
            self.tell_of_guests();
        }
    }

    fn light_word(&mut self, who: usize) {
        let uid = self.uid_of(who);
        let brought = self.brought_mut(who);
        let Some(word) = brought.word else {
            return;
        };
        let before = brought.time;
        brought.time += STEP;
        let now = brought.time;
        let is_news = now >= DRAWS && brought.told != Some(word);
        if is_news {
            brought.told = Some(word);
        }
        let mut notes = SUNG.into_iter().zip(word.notes());
        if let Some((_, note)) = notes.find(|(at, _)| (before..now).contains(at)) {
            self.each_cat(|world| {
                let volume = if world.uid == uid { LOUD } else { QUIET };
                world
                    .ear
                    .hear(Sound::KnockDing, volume, BELL_DO * pitch(note));
            });
        }
        if now < DRAWS {
            return;
        }
        let nick = self.nick_of(who).to_string();
        self.skybook.sign(uid, &nick, word);
        if is_news {
            self.note_thing(["word", &nick, &word.number().to_string()], 1);
            self.each_cat(|world| {
                let words = if world.uid == uid {
                    words::arrived(word)
                } else {
                    words::brought(&nick, word)
                };
                world.recite(&words);
            });
        }
    }

    /// Котик один на сервере, а в небе горят чужие слова. Чьи они, ему говорят один раз за приход.
    fn tell_of_guests(&mut self) {
        let is_new = |&who: &usize| !self.brought(who).has_read && self.sees_sky(who);
        let Some(who) = (0..self.players()).find(is_new) else {
            return;
        };
        self.brought_mut(who).has_read = true;
        let left = self.missed().map(|signed| signed.nick.as_str());
        let left: Vec<&str> = left.filter(|nick| !nick.is_empty()).take(NAMED).collect();
        if !left.is_empty() {
            let words = words::left(&left);
            self.recite_one(self.uid_of(who), &words);
        }
    }

    /// Картинки в небе, каким его видит котик, чей ход. Раньше всех то, что спел здешний хор, потом своё слово, потом слова тех, кто
    /// рядом, и тех, кто тут бывал. Одинаковые слова горят одной картинкой.
    pub fn sky_words(&self) -> Vec<SkyWord> {
        let mut words: Vec<SkyWord> = Vec::new();
        let mut light = |word: Option<Name>, drawn: f64, nick: &str| {
            let word = word.filter(|_| drawn > 0.0 && words.len() < PLACES);
            if let Some(word) = word.filter(|word| words.iter().all(|lit| lit.word != *word)) {
                words.push(SkyWord {
                    word,
                    drawn: drawn.min(1.0),
                    nick: nick.into(),
                });
            }
        };
        if let Some((word, drawn)) = self.sky_word() {
            light(Some(word), drawn, "");
        }
        if !self.takes_words() {
            return words;
        }
        let own = self.seated();
        let mut show = |who: usize, nick: &str| {
            let brought = self.brought(who);
            light(brought.word, brought.time / DRAWS, nick);
        };
        show(own, "");
        for who in (0..self.players()).filter(|&who| who != own) {
            show(who, self.nick_of(who));
        }
        for (i, signed) in self.missed().enumerate() {
            let drawn = (self.skybook.time - GAP * i as f64) / DRAWS;
            light(Some(signed.word), drawn, &signed.nick);
        }
        words
    }

    /// Слово, с которым пришёл котик, чей ход.
    pub fn own_word(&self) -> Option<Name> {
        self.brought.word
    }

    /// Долетело ли оно сюда: уже горело в этом небе.
    pub fn has_word_arrived(&self) -> bool {
        self.brought.word.is_some() && self.brought.told == self.brought.word
    }

    /// Слово этого котика здесь уже горело, а сосед о нём ещё не спросил.
    pub(super) fn word_to_praise(&self, who: usize) -> Option<Name> {
        let brought = self.brought(who);
        let is_known = brought.told == brought.word && brought.met != brought.word;
        brought.word.filter(|_| is_known)
    }

    /// Сосед спросил: второй раз о том же слове не спросит, а сегодня о нём и не вспомнит.
    pub(super) fn praise_word(&mut self, who: usize) -> Option<Name> {
        let word = self.word_to_praise(who)?;
        let today = self.clock.day;
        let brought = self.brought_mut(who);
        (brought.met, brought.asked) = (Some(word), today);
        Some(word)
    }

    pub(super) fn is_word_praised_today(&self, who: usize) -> bool {
        self.brought(who).asked == self.clock.day
    }

    pub(super) fn brought(&self, who: usize) -> Brought {
        if who == self.seated() {
            self.brought
        } else {
            self.mates[who].brought
        }
    }

    fn brought_mut(&mut self, who: usize) -> &mut Brought {
        if who == self.seated() {
            &mut self.brought
        } else {
            &mut self.mates[who].brought
        }
    }
}
