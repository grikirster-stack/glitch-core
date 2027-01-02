//! Слово в чужом небе (docs/adr/0039-answer-me.md, шестидесятый проход). Дома [хор у озера](super::echo) повторил слово котика на
//! все миры. И вот котик в гостях, у друга или в «Наших мирах»: стемнело, и над ним складываются те же огоньки. Горят они до
//! рассвета, и видит их каждый, кто здесь играет. Слово приносит профиль, и своего текста в нём нет: это три слога из семи.

use super::{GameWorld, STEP};
use crate::{
    afar::{Name, SYLLABLES},
    echo::{lumin::words, song::pitch},
    godot::Variant,
    seven::BELL_DO,
    sound::Sound,
    state::State,
};
use alloc::{string::ToString, vec::Vec};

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

    /// Какая часть картинки уже горит.
    fn drawn(self) -> f64 {
        (self.time / DRAWS).min(1.0)
    }
}

impl GameWorld {
    /// Горят ли здесь слова гостей. В главе, в мастерской, на звезде и в новом мире им не место.
    fn takes_words(&self) -> bool {
        let is_busy = self.is_story() || self.is_workshop() || self.is_beyond();
        self.is_open_to_friends() && !is_busy && !self.bell_only
    }

    /// Видно ли этому котику небо: он не в доме и не в шахте.
    fn sees_sky(&self, who: usize) -> bool {
        let hero = self.cat(who);
        !hero.indoors && !self.is_far_below(hero)
    }

    /// Слова загораются по одному, когда мир допоёт своё, а гаснут на рассвете. Котик в доме или в шахте — его слово подождёт,
    /// пока он выйдет: увидеть его первым должен он сам.
    pub(super) fn tend_words(&mut self) {
        if !self.takes_words() {
            return;
        }
        if !self.is_awake_below() {
            for who in 0..self.players() {
                self.brought_mut(who).time = 0.0;
            }
            return;
        }
        let waits = |&who: &usize| {
            let brought = self.brought(who);
            let is_due = self.uid_of(who) != 0 && brought.word.is_some() && brought.time < DRAWS;
            is_due && (brought.time > 0.0 || self.sees_sky(who))
        };
        let Some(who) = (0..self.players()).find(waits) else {
            return;
        };
        let is_quiet = !self.knock.is_ringing() && !self.is_choral();
        if is_quiet || self.brought(who).time > 0.0 {
            self.light_word(who);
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
        if is_news {
            let nick = self.nick_of(who).to_string();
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

    /// Картинки в небе, каким его видит котик, чей ход, и какая часть каждой уже горит. Раньше всех то, что спел здешний хор,
    /// потом своё слово, потом чужие. Одинаковые слова горят одной картинкой.
    pub fn sky_words(&self) -> Vec<(Name, f64)> {
        let mut words = Vec::from_iter(self.sky_word());
        if !self.takes_words() {
            return words;
        }
        let own = self.seated();
        let others = (0..self.players()).filter(|&who| who != own);
        for who in [own].into_iter().chain(others) {
            let brought = self.brought(who);
            let word = brought.word.filter(|_| brought.time > 0.0);
            let fresh = word.filter(|word| words.iter().all(|(shown, _)| shown != word));
            if let Some(word) = fresh.filter(|_| words.len() < PLACES) {
                words.push((word, brought.drawn()));
            }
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

    /// Сосед спросил: второй раз о том же слове не спросит.
    pub(super) fn praise_word(&mut self, who: usize) -> Option<Name> {
        let word = self.word_to_praise(who)?;
        self.brought_mut(who).met = Some(word);
        Some(word)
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
