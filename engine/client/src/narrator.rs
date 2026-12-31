//! Чтение вслух. Весь сюжет — в словах, а играют и те, кто ещё не читает. Что прочесть, решает мир на экране
//! ([`crate::scene`], файл aloud.rs), в каком порядке — [`Narrator`], а голос даёт система: SAPI в Windows, `spd-say` в
//! Linux, `TextToSpeech` на телефоне. Файлов с голосом в игре нет, и в сеть слова не уходят.

pub mod voice;

use std::collections::VecDeque;

/// Сказали голосу говорить, а он ещё не начал: столько секунд считаем его занятым.
const STARTS: f64 = 1.5;
/// Больше стольких реплик в очереди не ждёт: пока их дочитали бы, разговор ушёл бы далеко. А рассказчик говорит о том,
/// что уже случилось, и у него забывается самое давнее.
const TALKS: usize = 2;
const TALES: usize = 5;
/// Самый неторопливый голос говорит столько букв в секунду, а раскачивается столько секунд. Дольше — он застрял:
/// `spd-say` без звуковой службы не вернулся бы никогда.
const SLOW: f64 = 5.;
const STUCK: f64 = 10.;
/// Громкость голоса на каждом уровне «Звука»: без звука он молчит.
const LOUD: [u8; 4] = [0, 45, 70, 100];

/// Что прочесть. Чем ниже в списке, тем важнее.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum Rank {
    /// Карточка «Сейчас» ждёт тишины.
    Card,
    /// Что вышло у котика: «Сундуки склада полны», «Печка: хлеб через 12 с». Важно только последнее.
    Answer,
    /// Облачко того, кто рядом.
    Talk,
    /// Рассказчик главы и слова истории из ленты.
    Tale,
    /// Листок письма или дневника.
    Letter,
    /// Начало страницы, которую открыли сами: всё прежнее уже не о ней. Её продолжение — [`Self::Letter`].
    Page,
}

/// Строка для голоса на языке игрока.
#[derive(Clone, Debug, PartialEq)]
pub struct Line {
    pub rank: Rank,
    pub text: String,
    /// На сколько голос выше обычного, от −10 до 10: у каждого героя свой.
    pub tone: i8,
}

/// Слова для голоса системы.
#[derive(Clone, Debug, PartialEq)]
pub struct Speech {
    pub text: String,
    /// Код языка: «ru».
    pub lang: &'static str,
    /// См. [`Line::tone`].
    pub tone: i8,
    /// Громкость, от 0 до 100.
    pub loud: u8,
}

/// Просьба к голосу системы.
#[derive(Clone, Debug, PartialEq)]
pub enum Order {
    Say(Speech),
    /// Замолчать на полуслове.
    Hush,
}

/// Что голос рассказал о себе.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Report {
    /// Сейчас говорит.
    pub is_busy: bool,
    /// Такого языка он не знает, или голоса у системы нет вовсе.
    pub is_missing: bool,
}

/// Очередь к голосу.
#[derive(Default)]
pub struct Narrator {
    /// Настройка «Читать вслух».
    is_on: bool,
    lang: &'static str,
    loud: u8,
    /// Что читают сейчас и сколько секунд ждём, пока голос начнёт.
    now: Option<Line>,
    starts: f64,
    /// Сколько секунд прошло с просьбы.
    spent: f64,
    /// Сперва важное.
    waits: VecDeque<Line>,
    orders: VecDeque<Order>,
    report: Report,
    /// Просили ли голос сказать хоть что-то на этом языке. Пока нет, он помнит о прежнем.
    is_asked: bool,
    is_covered: bool,
}

impl Narrator {
    /// Слушаться настроек. Выключили или сменили язык — замолчать сразу.
    pub fn obey(&mut self, is_on: bool, lang: &'static str, sound: u8) {
        let loud = LOUD[usize::from(sound).min(LOUD.len() - 1)];
        let is_on = is_on && loud > 0;
        if !is_on || lang != self.lang {
            self.hush();
        }
        // Другой язык голос может и знать, а нужный могли поставить, пока чтение было выключено.
        if lang != self.lang || is_on && !self.is_on {
            (self.report.is_missing, self.is_asked) = (false, false);
        }
        (self.is_on, self.lang, self.loud) = (is_on, lang, loud);
    }

    pub fn is_on(&self) -> bool {
        self.is_on
    }

    /// Просили читать, а читать некому.
    pub fn is_missing(&self) -> bool {
        self.is_on && self.report.is_missing
    }

    /// Говорит ли голос прямо сейчас.
    pub fn speaks(&self) -> bool {
        self.now.is_some()
    }

    /// Читает ли сейчас листок: тот подождёт, пока дочитают.
    pub fn reads_letter(&self) -> bool {
        let mut lines = self.now.iter().chain(&self.waits);
        lines.any(|line| line.rank >= Rank::Letter)
    }

    /// Прочесть это. Письмо прерывает разговор, разговор — карточку, новый ответ — прежний, а прочее ждёт своей очереди.
    pub fn tell(&mut self, line: Line) {
        let text = spoken(&line.text);
        let line = Line { text, ..line };
        let mut told = self.now.iter().chain(&self.waits);
        if !self.is_on || line.text.is_empty() || told.any(|other| *other == line) {
            return;
        }
        if line.rank == Rank::Page {
            self.hush();
        }
        let gives_way = |now: &mut Line| match line.rank {
            Rank::Letter => now.rank < Rank::Letter,
            Rank::Answer => now.rank <= Rank::Answer,
            _ => now.rank == Rank::Card && line.rank > Rank::Card,
        };
        if let Some(now) = self.now.take_if(gives_way) {
            self.stop();
            // Разговор ушёл, а дело на карточке осталось: дочитаем, когда станет тихо.
            self.waits
                .extend(Some(now).filter(|now| now.rank == Rank::Card));
        }
        let same = |other: &Line| other.rank == line.rank;
        let count = self.waits.iter().filter(|other| same(other)).count();
        match line.rank {
            Rank::Card | Rank::Answer => self.waits.retain(|other| !same(other)),
            Rank::Talk if self.reads_letter() || count >= TALKS => return,
            Rank::Tale if count >= TALES => {
                let oldest = self.waits.iter().position(same);
                self.waits.remove(oldest.unwrap_or_default());
            }
            Rank::Letter => self.waits.retain(|other| other.rank != Rank::Talk),
            Rank::Talk | Rank::Tale | Rank::Page => {}
        }
        let place = self.waits.iter().position(|other| other.rank < line.rank);
        self.waits.insert(place.unwrap_or(self.waits.len()), line);
    }

    /// Замолчать и забыть всё, что ждало.
    pub fn hush(&mut self) {
        self.waits.clear();
        if self.now.take().is_some() {
            self.stop();
        }
    }

    /// Открыто ли окно. Оно закрывает и облачка, и листок, а закрытый журнал уже не читают.
    pub fn cover(&mut self, is_covered: bool) {
        if std::mem::replace(&mut self.is_covered, is_covered) != is_covered {
            self.hush();
        }
    }

    fn stop(&mut self) {
        self.starts = 0.;
        self.orders.clear();
        self.orders.push_back(Order::Hush);
    }

    /// Прошло столько секунд. Договорил — читаем следующее.
    pub fn step(&mut self, seconds: f64) {
        self.starts -= seconds;
        self.spent += seconds;
        if self.report.is_busy || self.starts > 0. {
            let long = |line: &mut Line| STUCK + line.text.chars().count() as f64 / SLOW;
            if self.now.take_if(|now| self.spent > long(now)).is_some() {
                self.stop();
            }
            return;
        }
        self.now = self.waits.pop_front();
        if let Some(Line { text, tone, .. }) = &self.now {
            (self.starts, self.spent, self.is_asked) = (STARTS, 0., true);
            self.orders.push_back(Order::Say(Speech {
                text: text.clone(),
                lang: self.lang,
                tone: *tone,
                loud: self.loud,
            }));
        }
    }

    /// Что передать голосу.
    pub fn next(&mut self) -> Option<Order> {
        self.orders.pop_front()
    }

    /// Голос рассказал о себе.
    pub fn hear(&mut self, mut report: Report) {
        if report.is_busy {
            // Начал: дальше верим ему.
            self.starts = 0.;
        }
        report.is_missing &= self.is_asked;
        if report.is_missing {
            self.waits.clear();
            (self.now, self.starts) = (None, 0.);
        }
        self.report = report;
    }
}

/// Знаки, на которых голос меняет интонацию. Остальные он назвал бы по имени: кавычки, «×», нотки и сердечки.
const PAUSES: &str = ".,!?…:;-–—'’%+/()";

/// Слова так, как их произносят: разделители строк — паузы, а стрелка — запятая.
fn spoken(words: &str) -> String {
    let mut text = String::with_capacity(words.len());
    for part in words.split(['·', '\n']) {
        let mut said = String::new();
        for letter in part.chars() {
            if letter == '→' {
                said.truncate(said.trim_end().len());
                said.push(',');
            } else if letter.is_alphanumeric()
                || PAUSES.contains(letter)
                || letter == ' ' && !said.ends_with(' ')
            {
                said.push(letter);
            }
        }
        // «…» и «♪» — не слова.
        if !said.contains(char::is_alphanumeric) {
            continue;
        }
        if !text.is_empty() {
            // «Дело. Как его сделать»: без точки голос слил бы их в одно.
            let ends = text.ends_with(['.', '!', '?', '…', ':', ',']);
            text.push_str(if ends { " " } else { ". " });
        }
        text.push_str(said.trim());
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(rank: Rank, text: &str) -> Line {
        Line {
            rank,
            text: text.into(),
            tone: 0,
        }
    }

    fn reader() -> Narrator {
        let mut narrator = Narrator::default();
        narrator.obey(true, "ru", 3);
        narrator
    }

    /// Что голос услышал за один шаг.
    fn heard(narrator: &mut Narrator) -> Vec<String> {
        narrator.step(1. / 60.);
        let orders = std::iter::from_fn(|| narrator.next());
        let words = orders.map(|order| match order {
            Order::Say(speech) => speech.text,
            Order::Hush => "тише".into(),
        });
        words.collect()
    }

    fn busy(narrator: &mut Narrator, is_busy: bool) {
        narrator.hear(Report {
            is_busy,
            is_missing: false,
        });
    }

    #[test]
    fn a_letter_comes_before_a_talk_and_a_card_waits_for_silence() {
        let mut narrator = reader();
        narrator.tell(line(Rank::Card, "Сруби дерево"));
        assert_eq!(heard(&mut narrator), ["Сруби дерево"]);
        busy(&mut narrator, true);
        // Заговорили рядом — карточка замолкает и ждёт. Второй ждёт первого, а лишних не слушаем.
        for words in ["Привет!", "Слышишь стук?", "Мяу!", "Мур!"] {
            narrator.tell(line(Rank::Talk, words));
        }
        assert_eq!(heard(&mut narrator), ["тише"], "голос ещё не замолчал");
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["Привет!"]);
        busy(&mut narrator, true);
        // Открыли письмо — оно важнее, и дослушают его до конца.
        narrator.tell(line(Rank::Letter, "Мы искали тебя"));
        narrator.tell(line(Rank::Letter, "Рудокоп"));
        narrator.tell(line(Rank::Talk, "Мяу!"));
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["тише", "Мы искали тебя"]);
        assert!(narrator.reads_letter());
        busy(&mut narrator, true);
        narrator.tell(line(Rank::Card, "Прочитай терминал"));
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["Рудокоп"]);
        busy(&mut narrator, true);
        busy(&mut narrator, false);
        assert_eq!(
            heard(&mut narrator),
            ["Прочитай терминал"],
            "прежнего дела уже нет"
        );
        assert!(!narrator.reads_letter());
    }

    /// Голос начинает не сразу. Пока он собирается, следующую строку ему не дают, а молчит долго — значит, договорил.
    #[test]
    fn a_slow_voice_is_not_rushed() {
        let mut narrator = reader();
        narrator.tell(line(Rank::Letter, "раз"));
        narrator.tell(line(Rank::Letter, "два"));
        assert_eq!(heard(&mut narrator), ["раз"]);
        for _ in 0..80 {
            assert_eq!(heard(&mut narrator), [""; 0]);
        }
        let later: Vec<String> = (0..20).flat_map(|_| heard(&mut narrator)).collect();
        assert_eq!(later, ["два"]);
    }

    #[test]
    fn a_stuck_voice_is_stopped_and_a_window_covers_the_words() {
        let mut narrator = reader();
        narrator.tell(line(Rank::Letter, "раз"));
        narrator.tell(line(Rank::Letter, "два"));
        assert_eq!(heard(&mut narrator), ["раз"]);
        busy(&mut narrator, true);
        let later: Vec<String> = (0..700).flat_map(|_| heard(&mut narrator)).collect();
        assert_eq!(later, ["тише"], "замолчать просят один раз");
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["два"]);
        // Окно прерывает, а то, что прочтут уже в нём, — нет. Закрыли — тоже хватит.
        narrator.cover(true);
        assert_eq!(heard(&mut narrator), ["тише"]);
        narrator.tell(line(Rank::Page, "Теперь я читаю"));
        narrator.cover(true);
        assert_eq!(heard(&mut narrator), ["Теперь я читаю"]);
        busy(&mut narrator, true);
        narrator.cover(false);
        assert_eq!(heard(&mut narrator), ["тише"]);
    }

    #[test]
    fn a_new_answer_replaces_the_old_one_but_does_not_interrupt_a_talk() {
        let mut narrator = reader();
        narrator.tell(line(Rank::Card, "Поставь печку"));
        assert_eq!(heard(&mut narrator), ["Поставь печку"]);
        for answer in ["Нужен пол", "Слишком далеко"] {
            narrator.tell(line(Rank::Answer, answer));
            assert_eq!(heard(&mut narrator), ["тише", answer]);
        }
        // Пока говорят другие, ответ ждёт, и помнят только последний.
        narrator.tell(line(Rank::Talk, "Мяу!"));
        busy(&mut narrator, true);
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["Мяу!"]);
        narrator.tell(line(Rank::Answer, "Рюкзак полный"));
        narrator.tell(line(Rank::Answer, "Печка занята"));
        for words in ["Печка занята", "Поставь печку"] {
            busy(&mut narrator, true);
            busy(&mut narrator, false);
            assert_eq!(heard(&mut narrator), [words]);
        }
    }

    #[test]
    fn a_page_starts_anew_and_the_narrator_forgets_the_oldest_news() {
        let mut narrator = reader();
        for words in ["раз", "два", "три", "четыре", "пять", "шесть"] {
            narrator.tell(line(Rank::Tale, words));
        }
        // Рассказчик не перебивает реплику, а она его ждёт.
        narrator.tell(line(Rank::Talk, "Мяу!"));
        narrator.tell(line(Rank::Tale, "шесть"));
        for words in ["два", "три", "четыре", "пять", "шесть", "Мяу!"] {
            assert_eq!(heard(&mut narrator), [words]);
            busy(&mut narrator, true);
            busy(&mut narrator, false);
        }
        narrator.tell(line(Rank::Talk, "Мур!"));
        assert_eq!(heard(&mut narrator), ["Мур!"]);
        busy(&mut narrator, true);
        narrator.tell(line(Rank::Tale, "семь"));
        assert_eq!(heard(&mut narrator), [""; 0]);
        // Открыли страницу, а за ней другую: прежнюю не дочитывают.
        for page in ["Первая", "Вторая"] {
            narrator.tell(line(Rank::Page, page));
            narrator.tell(line(Rank::Letter, "строка"));
            assert_eq!(heard(&mut narrator), ["тише"]);
            busy(&mut narrator, false);
            assert_eq!(heard(&mut narrator), [page]);
            busy(&mut narrator, true);
        }
        busy(&mut narrator, false);
        assert_eq!(heard(&mut narrator), ["строка"]);
        assert_eq!(heard(&mut narrator), [""; 0]);
    }

    #[test]
    fn nobody_reads_when_nobody_asked_or_there_is_no_voice() {
        let mut narrator = Narrator::default();
        narrator.obey(false, "ru", 3);
        narrator.tell(line(Rank::Letter, "письмо"));
        assert_eq!(heard(&mut narrator), [""; 0]);
        // Звук выключен — молчит и голос.
        narrator.obey(true, "ru", 0);
        assert!(!narrator.is_on());
        let mut narrator = reader();
        narrator.tell(line(Rank::Letter, "письмо"));
        assert_eq!(heard(&mut narrator), ["письмо"]);
        narrator.hear(Report {
            is_busy: false,
            is_missing: true,
        });
        assert!(narrator.is_missing() && !narrator.reads_letter());
        // Другой язык голос может и знать, хотя сам пока помнит только о прежнем.
        narrator.obey(true, "en", 3);
        assert!(!narrator.is_missing());
        narrator.tell(line(Rank::Letter, "letter"));
        narrator.hear(Report {
            is_busy: false,
            is_missing: true,
        });
        assert_eq!(heard(&mut narrator), ["letter"]);
        // Выключили посреди слова.
        narrator.obey(false, "en", 3);
        assert_eq!(heard(&mut narrator), ["тише"]);
    }

    #[test]
    fn words_are_said_the_way_people_say_them() {
        let said = [
            ("Нажми [J] или на карточку", "Нажми J или на карточку"),
            ("Курс: Мурград → «Снег»", "Курс: Мурград, Снег"),
            ("Сруби дерево · Бей лапой", "Сруби дерево. Бей лапой"),
            ("Тук-тук!\nКто там?", "Тук-тук! Кто там?"),
            ("Медный слиток ×12 · ♪ Ля ♪", "Медный слиток 12. Ля"),
            ("¡Miau! 7/7", "Miau! 7/7"),
            ("Мур · ♪", "Мур"),
            ("… · ♪ ·", ""),
        ];
        for (written, told) in said {
            assert_eq!(spoken(written), told);
        }
    }
}
