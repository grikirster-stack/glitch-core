//! Что читают вслух, если просили ([`crate::narrator`]): листок письма, облачка тех, кто рядом, слова рассказчика, заглавие
//! истории и новое дело на карточке «Сейчас». А под окном — разговор у станции, страницу журнала, снимок на доске улик или в альбоме и
//! итог главы. Слова те же, что на экране: на языке игрока и с подписями его кнопок.
//!
//! Включают чтение в настройках и [динамиком](Scene::draw_voice_sign): он есть там, где слов много, — на листке письма, под страницей журнала
//! и у картинок на весь экран (docs/adr/0039-answer-me.md, семьдесят пятый проход).
use super::{Scene, Wish, STEP};
use crate::{
    narrator::{Line, Rank},
    render::Canvas,
    title::{SILENT, SPEAKS},
};
use mur_glitch_core::{
    aerial::Voice,
    campaign::Station,
    canvas::Rect,
    godot::Variant,
    lodge,
    math::Vec2,
    world::{name_of, Host, Role, Speaker, Stop, Villager, NPCS},
    yard,
};

/// Дальше стольких точек по сторонам от котика и над ним облачка не читают: это уже не с ним говорят.
const NEAR: (f32, f32) = (300., 170.);
/// Дело на карточке прочтут, когда оно продержится столько секунд. То же самое второй раз — не раньше, чем через столько:
/// у дерева карточка говорит «зажми кнопку на стволе», шаг в сторону — снова «собери брёвна».
const SETTLES: f64 = 1.2;
const AGAIN: f64 = 45.;
/// Страницы листают быстро: читать начинают ту, на которой остановились. А только что включили — сперва голос здоровается.
const LEAFS: f64 = 0.5;
const GREETS: f64 = 3.;
/// Динамик: ширина и высота в точках рисунка.
const SIGN: (i32, i32) = (8, 7);
/// Столько дел помним: как их делать, уже рассказали.
const KNOWN: usize = 64;

/// На сколько голос выше обычного. Тим старше Кира, котята пищат, двойник — тень, а у семёрки каждый поёт своей нотой.
const TIM: i8 = -3;
const KIR: i8 = 3;
const KITTEN: i8 = 8;
const NEIGHBOUR: i8 = 5;
pub(super) const TWIN: i8 = -8;

/// Тон одного из семёрки, по порядку гаммы.
pub(super) fn seat_tone(seat: usize) -> i8 {
    seat as i8 * 2 - 6
}

/// Тон жителя деревни.
fn villager_tone(npc: usize) -> i8 {
    (npc as i8 * 5) % 9 - 4
}

/// Тон котика у станции главы: жители звучат так же, как дома. А о приборе говорит рассказчик.
fn stop_tone(stop: Stop) -> i8 {
    let name = match stop {
        Stop::Station(Station::Iva) => return 4,
        Stop::Station(Station::Tisha) => return -1,
        Stop::Station(station) => name_of(station),
        Stop::Crate | Stop::Sled => None,
    };
    let npc = NPCS.iter().position(|npc| Some(npc.name) == name);
    npc.map_or(0, villager_tone)
}

/// Слова рассказчика.
fn told(words: Vec<String>) -> Vec<(String, i8)> {
    words.into_iter().map(|words| (words, 0)).collect()
}

/// Открытая страница.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Leaf {
    /// Полка журнала и строка на ней.
    Journal((usize, Option<usize>)),
    Logbook,
    /// Дело на доске улик, снимок и почему сказку сейчас не покажут.
    Clue((usize, usize, Option<&'static str>)),
    /// Строчка своей сказки и картинка, которую к ней выбрали.
    Tale((usize, usize)),
    /// Снимок в альбоме.
    Photo(usize),
    /// Станция главы и сколько раз её прибор менялся.
    Station((Stop, u32)),
    Finale,
}

/// Что открыто под окном.
#[derive(Default)]
struct Open {
    leaf: Option<Leaf>,
    /// Сколько ещё ждём, не перелистнут ли.
    wait: f64,
    /// Слова этой станции уже прочли: теперь важно только то, что отвечает прибор.
    is_known: bool,
}

/// Кто говорит.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Who {
    Paper,
    Alarm,
    /// Заглавие новой части истории.
    Heading,
    Radist(Voice),
    Author,
    /// Хозяева домика у лагеря: у каждого свой голос.
    Lodger(lodge::Voice),
    /// Тот, кто говорит на сцене письма, в которое вошли.
    Playlet(Role),
    Puppet(usize),
    Pal,
    Guest,
    /// Котёнок, который отозвался на стук: говорит его огонёк.
    Wisp,
    Host(Host),
    /// Звезда, которая рассказывает сказку на ночь.
    Star(usize),
    Villager(usize),
    Neighbour,
    Resident,
    Seven,
}

/// Слова, которые сейчас висят на экране.
struct Said {
    who: Who,
    text: String,
    age: f64,
    tone: i8,
}

#[derive(Default)]
pub(super) struct Aloud {
    /// Просил ли игрок читать.
    pub is_on: bool,
    /// Голос ещё читает листок: тот подождёт.
    pub holds_paper: bool,
    /// Чьи слова уже отдали голосу и сколько секунд они висят.
    heard: Vec<(Who, String, f64)>,
    clock: f64,
    /// Дело на карточке и сколько ещё ждём, не сменится ли оно.
    card: String,
    wait: f64,
    /// Дела, которые уже прочли, и когда это было в последний раз.
    known: Vec<(String, f64)>,
    open: Open,
    /// Чтение только что включили: столько секунд голос ещё здоровается.
    greets: f64,
    lines: Vec<Line>,
}

impl Aloud {
    /// Слушаться настройки. Включили — страницу, которая уже открыта, читаем с начала.
    pub fn obey(&mut self, is_on: bool) {
        if is_on && !self.is_on {
            self.open = Open::default();
            self.heard.clear();
        }
        self.is_on = is_on;
    }
}

impl Scene {
    /// Нажали на динамик: читать вслух или замолчать.
    pub(super) fn flip_voice(&self) -> Wish {
        Wish::Set("access", "aloud", Variant::Bool(!self.reads_aloud))
    }

    /// Чтение включили, и голос здоровается: открытую страницу начнём, когда он договорит.
    pub(crate) fn hear_greeting(&mut self) {
        self.aloud.greets = GREETS;
    }

    /// Динамик посередине этого места: с волнами игра читает вслух, с крестиком — молчит. Точно такой же в главном меню. `inks` —
    /// какого он цвета, когда она читает и когда молчит.
    pub(super) fn draw_voice_sign(
        &self,
        canvas: &mut Canvas,
        ([x, y, wide, tall], big): ([i32; 4], i32),
        inks: [u32; 2],
    ) {
        let (rows, ink) = if self.reads_aloud {
            (&SPEAKS, inks[0])
        } else {
            (&SILENT, inks[1])
        };
        let left = x + (wide - SIGN.0 * big) / 2;
        canvas.symbol(left, y + (tall - SIGN.1 * big) / 2, big, rows, SIGN.0, ink);
    }

    /// Прошёл шаг: появились ли новые слова.
    pub(super) fn step_aloud(&mut self) {
        if !self.aloud.is_on {
            return;
        }
        self.aloud.clock += STEP;
        self.aloud.greets = (self.aloud.greets - STEP).max(0.);
        self.read_leaf();
        // Окно закрывает и облачка, и листок, и карточку. Закроют его — листок читаем сначала.
        if self.has_window() {
            self.aloud.wait = SETTLES;
            self.aloud.heard.retain(|(who, ..)| *who != Who::Paper);
            return;
        }
        let said = self.words_around();
        let was = std::mem::take(&mut self.aloud.heard);
        for Said {
            who,
            text,
            age,
            tone,
        } in said
        {
            let is_old = |(known, words, before): &(Who, String, f64)| {
                *known == who && *words == text && *before <= age
            };
            if !was.iter().any(is_old) {
                let rank = match who {
                    Who::Paper => Rank::Letter,
                    Who::Alarm | Who::Heading => Rank::Tale,
                    _ => Rank::Talk,
                };
                let text = text.clone();
                self.aloud.lines.push(Line { rank, text, tone });
            }
            self.aloud.heard.push((who, text, age));
        }
        self.read_card();
    }

    /// Листок и облачка, которые видно рядом с котиком.
    fn words_around(&self) -> Vec<Said> {
        let (world, frame) = (&self.world, self.earshot());
        let is_near = |at: Vec2| frame.contains(at.x, at.y);
        let mut said = Vec::new();
        if let Some((text, tone, age)) = self.paper_words() {
            said.push(Said {
                who: Who::Paper,
                text,
                age,
                tone,
            });
        }
        if let Some(text) = self.alarm_words() {
            said.push(Said {
                who: Who::Alarm,
                text,
                age: 0.,
                tone: 0,
            });
        }
        if let Some((text, age)) = self.heading_told() {
            said.push(Said {
                who: Who::Heading,
                text,
                age,
                tone: 0,
            });
        }
        let mut hear = |who: Who, tone: i8, words: &str, age: f64| {
            let text = self.tell(words);
            said.push(Said {
                who,
                text,
                age,
                tone,
            });
        };
        if self.aerial_in(frame).is_some() {
            if let Some((who, speech)) = self.aerial_line() {
                hear(Who::Radist(who), radist(who), &speech.text, speech.age);
            }
            match world.afar.theater.speech() {
                Some((Speaker::Radist(who), speech)) => {
                    hear(Who::Radist(who), radist(who), &speech.text, speech.age)
                }
                Some((Speaker::Guest(seat), speech)) => {
                    let tone = KITTEN - seat as i8 % 4;
                    hear(Who::Puppet(seat), tone, &speech.text, speech.age)
                }
                // Свою сказку рассказывает сам котик.
                Some((Speaker::Author, speech)) => hear(Who::Author, 0, &speech.text, speech.age),
                None => {}
            }
        }
        if let Some((who, speech, _)) = world.act_speech() {
            let tone = if who == Role::Shade { TWIN } else { 0 };
            hear(Who::Playlet(who), tone, &speech.text, speech.age);
        }
        if self.lodge_in(frame).is_some() {
            if let Some((who, speech, tone)) = self.lodge_line() {
                hear(Who::Lodger(who), tone, &speech.text, speech.age);
            }
        }
        if let Some(pal) = world.pal.as_ref().filter(|pal| is_near(pal.at)) {
            if let Some(speech) = pal.speech() {
                hear(Who::Pal, KITTEN, &speech.text, speech.age);
            }
        }
        if let Some(guest) = world
            .afar
            .horn
            .guest
            .as_ref()
            .filter(|guest| is_near(guest.at))
        {
            if let Some(speech) = guest.speech() {
                hear(Who::Guest, KITTEN, &speech.text, speech.age);
            }
        }
        if let Some(wisp) = world.wisp().filter(|wisp| is_near(wisp.place(true))) {
            if let Some(speech) = wisp.speech() {
                hear(Who::Wisp, KITTEN, &speech.text, speech.age);
            }
        }
        let host = world.cradle.as_ref().and_then(|cradle| cradle.speech());
        if let Some((host, speech)) = host.filter(|(host, _)| is_near(world.host_place(*host))) {
            let tone = match host {
                Host::Seat(seat) => seat_tone(seat.into()),
                Host::Kitten | Host::Friend(_) => KITTEN,
                Host::Twin => TWIN,
                Host::Flower => 0,
            };
            hear(Who::Host(host), tone, &speech.text, speech.age);
        }
        if let Some((_, speech)) = world.twin_speech().filter(|(at, _)| is_near(*at)) {
            hear(Who::Host(Host::Twin), TWIN, &speech.text, speech.age);
        }
        if let Some((star, _, speech)) = world.tale_speech() {
            let tone = KITTEN - star as i8 % 4;
            hear(Who::Star(star), tone, &speech.text, speech.age);
        }
        for (npc, Villager { body, .. }) in self.villagers() {
            if let Some(speech) = self.show.speech(npc, body).filter(|_| is_near(body.at)) {
                let tone = villager_tone(npc);
                hear(Who::Villager(npc), tone, &speech.text, speech.age);
            }
        }
        let friend = &world.neighbour;
        if friend.say_t > 0. && is_near(friend.pos) && self.indoors.is_none() {
            let age = yard::SAY_TIME - friend.say_t;
            hear(Who::Neighbour, NEIGHBOUR, &friend.say, age);
        }
        if let Some((_, speech)) = self.resident_speech().filter(|(at, _)| is_near(*at)) {
            hear(Who::Resident, 1, &speech.text, speech.age);
        }
        let concert = world.rainbow.concert.as_ref();
        if let Some((words, at, age, _)) = concert.and_then(|concert| concert.speech()) {
            if is_near(at) {
                let text = self.seven_bubble(words);
                hear(Who::Seven, 2, &text, age);
            }
        }
        if let Some((at, text, age)) = self.choir_told() {
            if is_near(at) {
                hear(Who::Seven, 3, &text, age);
            }
        }
        said
    }

    /// Под окном открыто то, что тоже можно послушать.
    fn read_leaf(&mut self) {
        let is_logbook = self.logbook.is_some();
        let leaf = (self.has_finale().then_some(Leaf::Finale))
            .or_else(|| is_logbook.then_some(Leaf::Logbook))
            .or_else(|| self.station_place().map(Leaf::Station))
            .or_else(|| self.clue_place().map(Leaf::Clue))
            .or_else(|| self.storybook_place().map(Leaf::Tale))
            .or_else(|| self.album_place().map(Leaf::Photo))
            .or_else(|| self.journal_place().map(Leaf::Journal));
        let open = &mut self.aloud.open;
        if open.leaf != leaf {
            let is_same = match (open.leaf, leaf) {
                (Some(Leaf::Station((was, _))), Some(Leaf::Station((stop, _)))) => was == stop,
                _ => false,
            };
            open.is_known = is_same && (open.is_known || open.wait <= 0.);
            (open.leaf, open.wait) = (leaf, LEAFS.max(self.aloud.greets));
        }
        let (Some(leaf), true) = (leaf, open.wait > 0.) else {
            return;
        };
        open.wait -= STEP;
        if open.wait > 0. {
            return;
        }
        let is_known = open.is_known;
        let words: Vec<(String, i8)> = match leaf {
            Leaf::Journal(_) => self.journal_words(),
            Leaf::Station((stop, _)) => {
                let [text, note] = self.station_told().unwrap_or_default();
                let text = (!is_known).then(|| (text, stop_tone(stop)));
                text.into_iter().chain([(note, 0)]).collect()
            }
            Leaf::Clue(_) => told(self.clue_words()),
            Leaf::Tale(_) => told(vec![self.storybook_words()]),
            Leaf::Photo(_) => told(Vec::from_iter(self.album_words())),
            Leaf::Logbook => told(self.logbook_words()),
            Leaf::Finale => told(self.finale_words()),
        };
        let words = words.into_iter().filter(|(text, _)| !text.is_empty());
        let ranks = std::iter::once(Rank::Page).chain(std::iter::repeat(Rank::Letter));
        let lines = words.zip(ranks);
        let lines = lines.map(|((text, tone), rank)| Line { rank, text, tone });
        self.aloud.lines.extend(lines);
    }

    /// Слова истории или нет, решает ядро, а в главе вся лента — у рассказчика. Прочее в ней — мелочи. Что сосед сказал
    /// рядом, уже прозвучало из его облачка.
    pub(super) fn tale_rank(&self, words: &str) -> Option<Rank> {
        let friend = &self.world.neighbour;
        let is_heard = friend.say_t > 0. && self.is_beside(friend.pos);
        let is_tale = self.world.recited.iter().any(|tale| tale == words)
            && !(is_heard && words == yard::note(&friend.say));
        (is_tale || self.world.is_story()).then_some(Rank::Tale)
    }

    /// Строку ленты уже показали на языке игрока — прочесть её.
    pub(super) fn recite(&mut self, text: &str, rank: Option<Rank>) {
        if let Some(rank) = rank.filter(|_| self.aloud.is_on) {
            let text = text.into();
            self.aloud.lines.push(Line {
                rank,
                text,
                tone: 0,
            });
        }
    }

    /// Говорят ли отсюда с котиком, или это уже чужой разговор.
    fn is_beside(&self, at: Vec2) -> bool {
        self.earshot().contains(at.x, at.y)
    }

    fn earshot(&self) -> Rect {
        let (Vec2 { x, y }, (wide, tall)) = (self.world.hero.position, NEAR);
        Rect::new(x - wide, y - tall, 2. * wide, 2. * tall)
    }

    /// Новое дело читают вместе с тем, как его сделать, а знакомое — коротко.
    fn read_card(&mut self) {
        let card = self
            .now
            .card
            .as_ref()
            .filter(|_| !self.world.hero.is_dead());
        let text = card.map_or(String::new(), |card| self.tell(&card.text));
        if text != self.aloud.card {
            (self.aloud.card, self.aloud.wait) = (text, SETTLES);
            return;
        }
        if self.aloud.wait <= 0. || text.is_empty() {
            return;
        }
        self.aloud.wait -= STEP;
        let is_fresh =
            |(known, at): &(String, f64)| *known == text && self.aloud.clock - at < AGAIN;
        if self.aloud.wait <= 0. && !self.aloud.known.iter().any(is_fresh) {
            self.voice_card(text);
        }
    }

    fn voice_card(&mut self, text: String) {
        let mut words = text.clone();
        let place = self.aloud.known.iter().position(|known| known.0 == text);
        if let Some(place) = place {
            self.aloud.known.remove(place);
        } else {
            let detail = || Some(self.tell(&self.now.card.as_ref()?.detail));
            if let Some(how) = self.advice().or_else(detail) {
                words = format!("{words} · {how}");
            }
            if self.aloud.known.len() >= KNOWN {
                self.aloud.known.remove(0);
            }
        }
        self.aloud.known.push((text, self.aloud.clock));
        self.aloud.lines.push(Line {
            rank: Rank::Card,
            text: words,
            tone: 0,
        });
    }

    /// Нажали на карточку: прочесть её ещё раз, и подробно.
    pub(super) fn read_card_again(&mut self) {
        let card = self.now.card.as_ref().filter(|_| self.aloud.is_on);
        let Some(text) = card.map(|card| self.tell(&card.text)) else {
            return;
        };
        self.aloud.known.retain(|known| known.0 != text);
        self.voice_card(text);
    }

    /// Что отдать голосу.
    pub(crate) fn take_aloud(&mut self) -> Vec<Line> {
        std::mem::take(&mut self.aloud.lines)
    }

    /// Слушают ли ещё листок, который уже ушёл с экрана.
    pub(super) fn hears_paper(&self) -> bool {
        self.aloud.holds_paper
    }

    /// Голос читает листок или уже дочитал.
    pub(crate) fn hold_paper(&mut self, holds: bool) {
        self.aloud.holds_paper = holds;
    }
}

fn radist(who: Voice) -> i8 {
    match who {
        Voice::Tim => TIM,
        Voice::Kir => KIR,
        // Звонит друг со звезды.
        Voice::Horn => KITTEN,
        Voice::Air => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            letters::tests::{read, terminal},
            now::tests::task,
            tests::{live, terrace},
        },
        *,
    };
    use crate::tr::Lang;

    fn listener() -> Scene {
        let mut scene = terrace();
        scene.aloud.is_on = true;
        scene
    }

    /// Что отдали голосу из этого разряда.
    fn told(scene: &mut Scene, rank: Rank) -> Vec<Line> {
        let mut lines = scene.take_aloud();
        lines.retain(|line| line.rank == rank);
        lines
    }

    fn step(scene: &mut Scene, seconds: f64) {
        (0..(seconds / STEP) as usize).for_each(|_| scene.step_aloud());
    }

    #[test]
    fn a_page_is_read_sheet_by_sheet_and_each_waits_for_the_voice() {
        let mut scene = listener();
        terminal(&mut scene, 2);
        read(&mut scene);
        let first = told(&mut scene, Rank::Letter);
        assert_eq!(first.len(), 1);
        assert!(first[0].text.starts_with("Глава 1. "), "{first:?}");
        // Голос читает: листок ждёт, хотя глазами его давно прочли бы, а котик ушёл по делам.
        scene.hold_paper(true);
        let hero = &mut scene.world.hero;
        hero.position = hero.position.offset(400., 0.);
        live(&mut scene, 40.);
        assert_eq!(told(&mut scene, Rank::Letter), []);
        scene.hold_paper(false);
        live(&mut scene, 1.);
        let second = told(&mut scene, Rank::Letter);
        assert_eq!(second.len(), 1);
        assert!(!second[0].text.contains("Глава 1"), "заголовок один");
        // Колонок нет, и голос договорил сразу. Листок висит столько, сколько его читают глазами.
        live(&mut scene, 3.);
        assert_eq!(told(&mut scene, Rank::Letter), []);
        live(&mut scene, 30.);
        assert!(!told(&mut scene, Rank::Letter).is_empty());
        // Голос застрял — листок не останется навсегда.
        scene.hold_paper(true);
        live(&mut scene, 500.);
        assert!(scene.paper.is_none());
    }

    #[test]
    fn a_window_interrupts_the_sheet_and_it_starts_again() {
        let mut scene = listener();
        terminal(&mut scene, 2);
        read(&mut scene);
        let first = told(&mut scene, Rank::Letter);
        scene.choose(crate::Action::Bag);
        live(&mut scene, 1.);
        assert_eq!(told(&mut scene, Rank::Letter), []);
        scene.close_window();
        live(&mut scene, 0.1);
        assert_eq!(told(&mut scene, Rank::Letter), first);
        // А в ленте свободной игры — всякая мелочь.
        scene.say("Котик нашёл яблоко");
        assert_eq!(told(&mut scene, Rank::Tale), []);
    }

    #[test]
    fn a_bubble_is_read_once_and_only_beside_the_cat() {
        let mut scene = listener();
        let hero = scene.world.hero.position;
        let say = |scene: &mut Scene, words: &str, at: Vec2| {
            let friend = &mut scene.world.neighbour;
            (friend.say, friend.say_t, friend.pos) = (words.into(), yard::SAY_TIME, at);
        };
        say(&mut scene, "Мяу! Это мой сад", hero.offset(80., 0.));
        step(&mut scene, 2.);
        let heard = told(&mut scene, Rank::Talk);
        assert_eq!(heard.len(), 1);
        assert_eq!(heard[0].text, "Мяу! Это мой сад");
        assert_eq!(heard[0].tone, NEIGHBOUR);
        // Те же слова, но сказаны заново.
        scene.world.neighbour.say_t = 3.;
        step(&mut scene, 1.);
        say(&mut scene, "Мяу! Это мой сад", hero.offset(80., 0.));
        step(&mut scene, 1.);
        assert_eq!(told(&mut scene, Rank::Talk).len(), 1);
        // Далеко — это уже не с ним.
        say(&mut scene, "Кто тут?", hero.offset(320., 0.));
        step(&mut scene, 1.);
        assert_eq!(told(&mut scene, Rank::Talk), []);
        // Без просьбы не читают ничего.
        scene.aloud.is_on = false;
        say(&mut scene, "Мур", hero);
        step(&mut scene, 1.);
        assert_eq!(told(&mut scene, Rank::Talk), []);
    }

    /// Лента свободной игры: слова истории звучат, ответ на дело — тоже, а мелочи — нет.
    #[test]
    fn the_story_and_the_answers_are_read_from_the_feed() {
        let mut scene = listener();
        scene.world.recited = vec!["Снизу кто-то стучит!".into()];
        for words in ["Снизу кто-то стучит!", "Пушок взял 5 бутербродов"]
        {
            scene.say(words);
        }
        let tale = told(&mut scene, Rank::Tale);
        assert_eq!(tale.len(), 1);
        assert_eq!(tale[0].text, "Снизу кто-то стучит!");
        // Что Пушок сказал рядом, прозвучало из его облачка, и строкой повторять незачем.
        let hero = scene.world.hero.position;
        for (at, is_read) in [(hero.offset(60., 0.), false), (hero.offset(900., 0.), true)] {
            let friend = &mut scene.world.neighbour;
            (friend.say, friend.say_t, friend.pos) = ("Это не я!".into(), 5., at);
            let note = yard::note("Это не я!");
            scene.world.recited = vec![note.clone()];
            scene.say(&note);
            assert_eq!(!told(&mut scene, Rank::Tale).is_empty(), is_read);
        }
        // Ответ на своё дело: в рюкзаке нет места.
        scene.world.denied = Some(mur_glitch_core::world::Denial::Cramped);
        for words in scene.news() {
            let rank = scene.tale_rank(&words).unwrap_or(Rank::Answer);
            scene.say_aloud(&words, None, Some(rank));
        }
        assert_eq!(told(&mut scene, Rank::Answer).len(), 1);
    }

    #[test]
    fn a_new_task_is_explained_and_a_known_one_is_only_named() {
        let mut scene = listener();
        let is_long = |line: &Line| line.text.contains("Открой доску");
        let put = |scene: &mut Scene, words: &str| {
            let mut card = task(None);
            card.text = words.to_owned().into();
            scene.now.card = Some(card);
        };
        put(&mut scene, "Неси груз на склад");
        step(&mut scene, SETTLES / 2.);
        assert_eq!(told(&mut scene, Rank::Card), [], "вдруг сменится");
        step(&mut scene, 10.);
        let first = told(&mut scene, Rank::Card);
        assert_eq!(first.len(), 1);
        assert!(first[0].text.starts_with("Неси груз на склад · ") && is_long(&first[0]));
        // Мигнуло другое дело, и вернулось прежнее: повторять ни к чему.
        put(&mut scene, "Поспи");
        step(&mut scene, SETTLES / 2.);
        put(&mut scene, "Неси груз на склад");
        step(&mut scene, 5.);
        assert_eq!(told(&mut scene, Rank::Card), []);
        // Делали другое, а теперь снова это. Только что уже слышали, а через минуту хватит и названия.
        put(&mut scene, "Поспи");
        step(&mut scene, 5.);
        assert!(is_long(&told(&mut scene, Rank::Card)[0]));
        put(&mut scene, "Неси груз на склад");
        step(&mut scene, 5.);
        assert_eq!(told(&mut scene, Rank::Card), []);
        put(&mut scene, "Поспи");
        step(&mut scene, AGAIN);
        put(&mut scene, "Неси груз на склад");
        step(&mut scene, 5.);
        let again = told(&mut scene, Rank::Card);
        assert_eq!(again.last().unwrap().text, "Неси груз на склад");
        assert!(!again.iter().any(is_long), "{again:?}");
        // Нажали на карточку — рассказать подробно ещё раз.
        scene.read_card_again();
        assert!(is_long(&told(&mut scene, Rank::Card)[0]));
    }

    /// Читают то, что на экране, а он говорит на языке игрока.
    #[test]
    fn the_words_are_in_the_language_of_the_player() {
        for code in ["en", "es", "pt", "id", "tr"] {
            let mut scene = listener();
            scene.lang = Lang::from_code(code);
            terminal(&mut scene, 2);
            read(&mut scene);
            live(&mut scene, 60.);
            let lines = scene.take_aloud();
            let count = |rank| lines.iter().filter(|line| line.rank == rank).count();
            assert!(count(Rank::Letter) > 1 && count(Rank::Card) > 0, "{code}");
            for line in lines {
                let is_russian = line.text.chars().any(|ch| matches!(ch, 'А'..='я' | 'ё'));
                assert!(!is_russian, "{code}: {}", line.text);
            }
        }
    }
}
