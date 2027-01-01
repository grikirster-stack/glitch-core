//! Луминара: когда хор у озера зовёт, как котик ловит слово и что из него выходит. Слово слышат все котики сразу, а ловит его
//! каждый сам. Повторяют его хоть каждый вечер: наград за праздник нет, и не спеть его — не потерять ничего.
//!
//! Круг голосов, партитура и огоньки — в [`crate::echo::lumin`].

use super::*;
use crate::{
    afar::{Name, SYLLABLES},
    echo::lumin::{Beat, Circle, Cry, Lumin, Plea, Reply, Turn, LUMINARA},
    light::Light,
    seven::BELL_DO,
    sound::mixer::HEARING,
    world::Speech,
};

/// Откуда слышно круг голосов: над водой. За хор говорит крайний справа — там облачко не закрывают плашки, — а чужой голос
/// отзывается в стороне, из темноты.
const RING: f64 = -64.0;
const SAYS: (f64, f64) = (84.0, -98.0);
const ASIDE: (f64, f64) = (-112.0, -34.0);
/// Ниже этого показывают на саму лапу, а выше стоит хор.
const PALM: f64 = -69.0;
/// Светло у озера, пока поют.
const GLOW: Light = Light {
    x: 0.0,
    y: -40.0,
    radius: 184.0,
    power: 1.15,
};
/// Голоса хора: одни поют выше, другие ниже.
const TIMBRE: [f64; 7] = [1.0, 2.0, 1.0, 0.5, 1.0, 2.0, 1.0];

const OPENS: &str = "Хор зовёт: скажи одно слово, а мы повторим его на все миры! Поймай три голоса — жми, когда поёт тот, что нравится.";
const TAIL: &str = "Кто-то повторил последним, тихо-тихо, из темноты. Кто бы это?";
const STARTS_WITH: [&str; 2] = ["Луминара! ", "Тс-с… Слово «"];
const HAS: [&str; 3] = ["зовёт всех на Луминару!", "услышал своё имя", "это же имя двойника"];

/// Слова праздника светятся, как и остальные слова у озера.
pub(super) fn is_ours(words: &str) -> bool {
    [OPENS, TAIL].contains(&words)
        || STARTS_WITH.iter().any(|start| words.starts_with(start))
        || HAS.iter().any(|part| words.contains(part))
}

/// Показали на саму лапу, а не на хор над ней.
fn is_palm(spot: Vec2) -> bool {
    HIT.contains(spot.x, spot.y) && spot.y() > PALM
}

impl GameWorld {
    /// Праздник, который сейчас идёт.
    pub fn lumin(&self) -> Option<&Lumin> {
        self.echo.lumin.as_ref()
    }

    /// Слово, которое ловит котик, чей ход. `None` — голоса в круг не встали.
    pub fn circle(&self) -> Option<&Circle> {
        self.singer.circle.as_ref()
    }

    /// Поёт ли сейчас хор: семёрка у ядра или голоса у озера. Остальные ждут.
    pub(in crate::world) fn is_choral(&self) -> bool {
        self.rainbow.concert.is_some() || self.echo.lumin.is_some()
    }

    /// Ждёт ли хор слова: имена есть у всех семи, стемнело, и больше никто не поёт.
    pub fn choir_waits(&self) -> bool {
        self.echo.song.is_whole()
            && !self.bell_only
            && self.is_awake_below()
            && self.has_paw()
            && self.is_peaceful()
            && self.song_at().is_none()
    }

    /// Какую картинку огоньки сложили в небе и какая её часть уже горит. Гаснет она на рассвете.
    pub fn sky_word(&self) -> Option<(Name, f64)> {
        if let Some(show) = self.lumin() {
            return Some((show.word, show.drawn())).filter(|&(_, share)| share > 0.0);
        }
        let said = &self.echo.song.said;
        let is_tonight = said.day == self.clock.day && self.is_awake_below() && self.has_saga();
        said.word.filter(|_| is_tonight).map(|word| (word, 1.0))
    }

    /// Что хор говорит котику, чей ход, и где низ облачка. Слоги он выпевает по одному.
    pub fn choir_speech(&self) -> Option<(Vec2, Speech)> {
        let say = |at: Vec2, text: String, age, left| Some((at, Speech { text, age, left }));
        let Some(show) = self.lumin() else {
            let (plea, age, left) = self.circle()?.plea()?;
            let top = self.echo.shore?.at().offset(SAYS.0, SAYS.1);
            let words = match plea {
                Plea::Word => "Скажи одно слово, а мы повторим!",
                Plea::Whom => "Всем или только лапе?",
            };
            return say(top, words.into(), age, left);
        };
        let (cry, age, left) = show.cry()?;
        let top = show.at.offset(SAYS.0, SAYS.1);
        let aside = show.at.offset(ASIDE.0, ASIDE.1);
        let sung = |notes: &[u8], whole: usize| {
            let end = if notes.len() == whole { '!' } else { '…' };
            format!("{}{end}", title(notes))
        };
        let word = show.word.title();
        let (at, text) = match cry {
            Cry::Word(count) => (top, sung(&show.word.notes()[..count], SYLLABLES)),
            Cry::Name(count) => {
                let notes = LUMINARA.map(|step| SCALE[usize::from(step)]);
                (top, sung(&notes[..count], LUMINARA.len()))
            }
            Cry::Reply => match show.reply {
                Reply::Friend => (top, "Это меня зовут!".into()),
                Reply::Twin => (aside, "Это же я!".into()),
                Reply::Echo(true) => (aside, format!("{word}!")),
                Reply::Echo(false) => (aside, format!("…{word}…")),
            },
        };
        say(at, text, age, left)
    }

    // ------------------------------------------------------------------ КРУГ ГОЛОСОВ

    /// E у лапы, пока хор ждёт слова или уже поёт. `false` — у лапы всё как обычно: хор не ждёт или котик показал на голову,
    /// чтобы её послушать.
    pub(super) fn press_circle(&mut self, shore: Shore) -> bool {
        if self.echo.lumin.is_some() {
            return true;
        } else if !self.choir_waits() {
            return false;
        }
        let pointer = self.singer.pointer;
        let Some(circle) = &mut self.singer.circle else {
            let listens = self.pick_voice(pointer).is_some();
            if !listens {
                self.open_circle(shore);
            }
            return !listens;
        };
        let spot = pointer - shore.at();
        if let Some(word) = circle.asks() {
            if is_palm(spot) {
                self.whisper(word);
            } else {
                self.begin_lumin(word, shore.at());
            }
            return true;
        }
        let step = circle.pick(spot, false).or_else(|| circle.front());
        if let Some(step) = step.filter(|&step| circle.catch(step)) {
            let at = shore.at().offset(0.0, RING);
            let voice = pitch(SCALE[usize::from(step)]);
            self.overhear(at, Sound::CatMeow, -4.0, voice);
            self.overhear(at, Sound::KnockDing, -9.0, BELL_DO * voice);
        }
        true
    }

    fn open_circle(&mut self, shore: Shore) {
        self.singer.hush();
        self.singer.trial = None;
        self.singer.circle = Some(Circle::default());
        self.overhear(shore.at(), Sound::CatMeow, -8.0, pitch(SCALE[0]));
        if self.echo.song.said.word.is_none() {
            self.recite(OPENS);
        }
    }

    /// Круг голосов перед котиком: чей голос вышел вперёд, тот и слышно. Отошёл или запели без него — голоса встают по местам.
    pub(super) fn step_circle(&mut self, shore: Shore) {
        let Some(mut circle) = self.singer.circle.take() else {
            return;
        };
        if !self.reaches_paw() || !self.choir_waits() {
            return self.singer.hush();
        }
        match circle.step(STEP) {
            Some(Turn::Front(step)) => {
                let at = shore.at().offset(0.0, RING);
                let voice = pitch(SCALE[usize::from(step)]);
                self.overhear(at, Sound::CatMeow, -16.0, voice);
            }
            Some(Turn::Whole(word)) => {
                let notes = word.notes().to_vec();
                self.singer.sing(notes, Shape::Grove, shore.at(), false);
            }
            None => {}
        }
        self.singer.circle = Some(circle);
    }

    /// Что сделает E у лапы, пока хор ждёт. `None` — у лапы всё как обычно.
    pub(super) fn circle_hint(&self, at: Vec2) -> Option<String> {
        if self.echo.lumin.is_some() {
            return Some("Тс-с… слушай!".into());
        } else if !self.choir_waits() {
            return None;
        }
        let Some(circle) = &self.singer.circle else {
            let listens = self.pick_voice(at).is_some();
            return (!listens).then(|| "[E] — сказать хору одно слово".into());
        };
        let name = title(&circle.notes());
        Some(if circle.asks().is_some() {
            let spot = at - self.echo.shore.map(Shore::at).unwrap_or_default();
            if is_palm(spot) {
                format!("[E] — шепнуть «{name}» только лапе")
            } else {
                format!("[E] — спеть «{name}» на все миры")
            }
        } else if circle.word().is_some() {
            format!("«{name}»!")
        } else if name.is_empty() {
            "[E] — поймать голос, который поёт".into()
        } else {
            format!("[E] — поймать ещё один голос · «{name}-…»")
        })
    }

    /// Слово для одной лапы. Снизу его тихо повторяют, а в новом мире котёнок встретит им котика.
    fn whisper(&mut self, word: Name) {
        self.singer.hush();
        self.singer.circle = None;
        self.echo.song.said.secret = Some(word);
        self.jot(Memo::Story(StoryStep::Whisper));
        self.recite(format!(
            "Тс-с… Слово «{}» знаете теперь только ты и лапа. Она его никому не скажет!",
            word.title()
        ));
        let notes = word.notes().into_iter().enumerate();
        let score = notes.map(|(i, note)| Hit {
            at: 0.5 + 0.5 * i as f64,
            knocks: true,
            is_long: i + 1 == SYLLABLES,
            note,
            ..Hit::default()
        });
        let mut chime = Chime::of(score.collect(), true);
        chime.caller = Caller::Paw(self.hero.position);
        self.start_chime(chime);
    }

    // ------------------------------------------------------------------ ПРАЗДНИК

    /// Кто отзовётся последним: тот, чьё имя спели, а если ничьё — двойник, который всегда повторяет с опозданием.
    fn who_replies(&self, word: Name) -> Reply {
        let twin = &self.echo.song.twin;
        if self.afar.is_friend(word) {
            Reply::Friend
        } else if twin.as_slice() == word.notes() {
            Reply::Twin
        } else {
            Reply::Echo(!twin.is_empty())
        }
    }

    fn begin_lumin(&mut self, word: Name, at: Vec2) {
        let (day, reply) = (self.clock.day, self.who_replies(word));
        let is_first = self.echo.song.said.day != day;
        self.echo.lumin = Some(Lumin::new(at, word, reply, is_first));
        // Кто в это время ловил своё слово, дослушает это.
        self.each_cat(|world| {
            world.singer.hush();
            (world.singer.trial, world.singer.circle) = (None, None);
        });
        self.shine_shore(Some(at));
        let nick = self.shown_nick();
        self.recite_friends(&format!(
            "{nick} зовёт всех на Луминару! Слышишь? Это поёт озеро."
        ));
    }

    pub(in crate::world) fn step_lumin(&mut self) {
        let Some(mut show) = self.echo.lumin.take() else {
            return;
        };
        show.time += STEP;
        while let Some(beat) = show.next_beat() {
            self.strike_lumin(&show, beat);
        }
        if !show.is_over() {
            self.echo.lumin = Some(show);
            return;
        }
        self.shine_shore(None);
        // Тени и ниндзя дослушали и уходят, как после переклички, но только с первой песни за вечер: имя — не сила.
        if show.is_first {
            self.lull_shadows();
            self.free_ninjas(false);
        }
    }

    fn strike_lumin(&mut self, show: &Lumin, beat: Beat) {
        let ring = show.at.offset(0.0, RING);
        let notes = show.word.notes();
        match beat {
            Beat::Word(i) => {
                let voice = pitch(notes[usize::from(i)]);
                self.hear_far(ring, Sound::CatMeow, -3.0, voice);
                self.hear_far(ring, Sound::KnockDing, -7.0, BELL_DO * voice);
            }
            Beat::Voice(who, i) => {
                let who = usize::from(who);
                let voice = pitch(notes[usize::from(i)]) * TIMBRE[who];
                self.hear_far(ring, Sound::CatMeow, -11.0 + 0.7 * who as f64, voice);
            }
            Beat::Cry(i) => {
                let voice = pitch(SCALE[usize::from(LUMINARA[usize::from(i)])]);
                self.hear_far(ring, Sound::CatMeow, -2.0, voice);
                self.hear_far(ring, Sound::KnockDing, -5.0, BELL_DO * voice);
                if i == 0 {
                    self.hear_far(ring, Sound::KnockDong, -5.0, BELL_DO);
                } else if usize::from(i) + 1 == LUMINARA.len() {
                    self.hear_far(ring, Sound::Fanfare, -11.0, 1.0);
                }
            }
            Beat::Rise(k) => {
                let voice = pitch(notes[usize::from(k) % notes.len()]);
                self.hear_far(show.at, Sound::KnockDing, -12.0, 2.0 * BELL_DO * voice);
            }
            Beat::Place(step) => {
                let voice = SCALE[usize::from(step)];
                self.flash_island(voice);
                self.hear_far(ring, Sound::KnockDing, -6.0, BELL_DO * pitch(voice));
            }
            Beat::Picture => {
                let day = self.clock.day;
                self.echo.song.said.spread(show.word, day);
                self.hear_far(ring, Sound::KnockDong, -8.0, 2.0 * BELL_DO);
            }
            Beat::Told => {
                self.jot_all(Memo::Story(StoryStep::Luminara));
                let (word, what) = (show.word.title(), show.word.keepsake().name());
                self.recite_all(&format!(
                    "Луминара! «{word}» слышали все миры. Смотри, что горит в небе: {what}!"
                ));
            }
            Beat::Answer => self.answer_lumin(show),
            Beat::Leave => {}
        }
    }

    /// Все уже спели, и отзывается ещё один.
    fn answer_lumin(&mut self, show: &Lumin) {
        let name = show.word.title();
        let notes = show.word.notes();
        match show.reply {
            Reply::Friend => {
                let today = self.clock.day;
                self.echo.song.said.has_called = true;
                let calls = self.has_horn() && self.afar.invite(show.word, today + 1);
                self.recite_all(&if calls {
                    format!("«{name}» услышал своё имя: «Это меня зовут? Утром позвоню!»")
                } else {
                    format!("«{name}» услышал своё имя и мигает тебе с неба!")
                });
            }
            Reply::Twin => self.recite_all(&format!(
                "«{name}» — это же имя двойника! Поёт всё небо, а он слушает и не прячется."
            )),
            // Кто повторяет, ещё загадка: о ней говорят один раз.
            Reply::Echo(false) if self.echo.song.said.seen() == 1 => self.recite_all(TAIL),
            Reply::Echo(_) => {}
        }
        let (volume, timbre) = match show.reply {
            Reply::Friend => (-8.0, 2.0),
            Reply::Twin | Reply::Echo(true) => (-7.0, 0.5),
            Reply::Echo(false) => (-15.0, 0.5),
        };
        let score = notes.into_iter().enumerate();
        for (i, note) in score {
            // Слоги ложатся один на другой, как эхо в пещере: звук у них один, а голоса разные.
            let volume = volume - 1.5 * i as f64;
            self.hear_far(show.at, Sound::KnockDing, volume, timbre * pitch(note));
        }
    }

    /// Праздник слышно во всём мире: далеко от озера — тихо и ниоткуда.
    fn hear_far(&mut self, at: Vec2, sound: Sound, volume: f64, voice: f64) {
        self.each_cat(|world| {
            if at.distance_to(world.hero.position) <= HEARING {
                world.overhear(at, sound, volume, voice);
            } else {
                world.ear.hear(sound, volume - 14.0, voice);
            }
        });
    }

    /// Свет на берегу, пока поют. `None` — погасить.
    fn shine_shore(&mut self, at: Option<Vec2>) {
        if let Some(old) = self.echo.glow.take() {
            self.lights.remove(old);
        }
        self.echo.glow = at.map(|at| {
            self.lights.add(Light {
                x: at.x,
                y: at.y + GLOW.y,
                ..GLOW
            })
        });
    }
}
