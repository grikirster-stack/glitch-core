//! Окно телескопа: в круглой линзе Мурра, справа рассказ о крае, на который смотрят, а под ним
//! подсказывает Звёздочка или бортовой компьютер котолёта (scripts/ui/telescope_view.gd). Линзу рисует
//! engine/src/telescope.rs, слова — engine/src/world/voyage/sights.rs.
mod answers;
mod ears;
mod meeting;
mod naming;

pub(in crate::scene) use naming::{Chant, Whom};

use super::{
    draw::{DIM, TEXT},
    press, Area, Scene,
};
use crate::{
    atlas::ink,
    render::Canvas,
    scene::{
        folk::draw_portrait,
        light::{Light, Material},
    },
    screen::STAGE,
    text::{self, wrap},
    title,
    tr::Lang,
};
use mur_glitch_core::{
    canvas,
    catalog::Rgba,
    echo::tone,
    globe::emblem,
    knock::Chime,
    math::Vec2,
    room::Fixture,
    sound::{Cue, Sound},
    telescope::{
        answer::Gate,
        in_choir,
        stars::{near, Near},
        Choir, Falls, Lens, News, Telescope, View,
    },
    world::{Answer, Command, GameWorld, Guide, SightOffer, SightSpot, Sighting, StoryStep, STEP},
};

/// Столько секунд держится ответ, а новость из письма — дольше. Первая звезда её подождёт.
const TOLD: f64 = 4.;
const NEWS: f64 = 6.;
const HUSH: f64 = 6.5;
/// Звезда в линзе стучит раз в столько секунд: та, на которую смотрят, — тихо, а та, что ждёт имени рядом с Муррой, —
/// ещё тише.
const KNOCKS: f64 = 2.6;
const CLOSE: f32 = -18.;
const ASIDE: f32 = -25.;

const NOTE: u32 = 0xffc773;
/// Небо под линзой, ночное и дневное: полосы самой линзы у края оставляют щёлки.
const SKY: [Rgba; 2] = [Rgba::opaque(0x171b41), Rgba::opaque(0x9fc7ec)];
/// Бортовой компьютер: корпус, экран, строки на нём и лампочка.
const CASE: u32 = 0x2a1e24;
const SCREEN: u32 = 0x1e2a3a;
const GREEN: u32 = 0x73f299;
const LAMP: u32 = 0xe8483a;
/// Поля плашки, столько слева отдано тому, кто говорит, и ниже она не бывает: он в ней стоит.
const PAD: i32 = 7;
const SIDE: i32 = 52;
const LOW: i32 = 46;
/// Котик ниже своей середины.
const PAWS: i32 = 11;
/// Скольких друзей, которые там, куда смотрит линза, называем по именам.
const GUESTS: usize = 2;

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Sheet {
    /// Во сколько раз крупнее буквы.
    big: i32,
    frame: Area,
    close: Area,
    /// Середина линзы и её радиус.
    lens: (i32, i32, i32),
    /// Стрелки, имя края между ними.
    back: Area,
    next: Area,
    /// Столбец справа: рассказ, груз и кнопка, а внизу плашка подсказки.
    column: Area,
    call: (i32, i32),
}

/// Окно на весь экран телефона.
static THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    lens: (140, 180, 128),
    back: Area(284, 4, 40, 34),
    next: Area(498, 4, 40, 34),
    column: Area(284, 46, 348, 310),
    call: (240, 38),
};

/// Окно под мышь.
static DESK: Sheet = Sheet {
    big: 1,
    frame: Area(20, 12, 600, 336),
    close: Area(597, 19, 15, 15),
    lens: (176, 180, 142),
    back: Area(334, 42, 22, 22),
    next: Area(590, 42, 22, 22),
    column: Area(334, 74, 278, 254),
    call: (206, 28),
};

/// Что стоит в столбце справа от линзы.
struct Page {
    sighting: Sighting,
    story: Vec<String>,
    cargo: Vec<String>,
    /// С какой строки начинается груз.
    under: i32,
    call: Option<Area>,
    plate: Area,
    says: Vec<String>,
    /// Во сколько раз крупнее буквы на плашке: в других языках слова длиннее, и крупные не всегда влезают.
    says_big: i32,
    /// Хватило ли на плашке места имени того, кто говорит.
    is_signed: bool,
}

impl Sheet {
    fn lens(&self) -> Lens {
        let (x, y, radius) = self.lens;
        Lens {
            center: Vec2::new(x.into(), y.into()),
            radius: radius.into(),
        }
    }

    /// Шаг строк.
    fn line(&self) -> i32 {
        step(self.big)
    }

    fn page(&self, lang: Lang, mut sighting: Sighting, says: &str) -> Page {
        for words in [&mut sighting.name, &mut sighting.story, &mut sighting.cargo] {
            *words = lang.shown(words).into_owned();
        }
        let says = lang.shown(says);
        let Area(x, y, wide, tall) = self.column;
        let high = |rows: &[String]| rows.len() as i32 * self.line();
        let story = rows(&sighting.story, wide, self.big);
        let cargo = rows(&sighting.cargo, wide, self.big);
        let under = y + high(&story) + 4;
        let mut end = under + high(&cargo);
        let call = sighting.offer.map(|_| {
            let (long, thick) = self.call;
            let area = Area(x + (wide - long) / 2, end + 4, long, thick);
            end += thick + 8;
            area
        });
        // Плашке достаётся то, что осталось внизу. Имя того, кто говорит, — если хватает места.
        let room = y + tall - end;
        let least = |rows: &[String], big: i32| rows.len() as i32 * step(big) + 2 * PAD - 4;
        let sizes = (1..=self.big).rev();
        let mut sizes = sizes.map(|big| (big, rows(&says, wide - SIDE - PAD, big)));
        let fits = |(big, rows): &(i32, Vec<String>)| least(rows, *big) <= room || *big == 1;
        let (says_big, mut says) = sizes.find(fits).unwrap_or_default();
        says.truncate(((room - 2 * PAD + 4) / step(says_big)) as usize);
        let least = least(&says, says_big);
        let is_signed = room >= least + self.line();
        let signed = least + if is_signed { self.line() } else { 0 };
        let high = signed.max(LOW);
        Page {
            sighting,
            story,
            cargo,
            under,
            call,
            plate: Area(x, y + tall - high, wide, high),
            says,
            says_big,
            is_signed,
        }
    }
}

/// Шаг строк с буквами такой величины.
fn step(big: i32) -> i32 {
    7 * big + 4
}

/// Слова в столько точек шириной.
fn rows(words: &str, wide: i32, big: i32) -> Vec<String> {
    wrap(words, (wide / text::width("О", big)) as usize)
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Lookout {
    guide: Guide,
    chosen: SightSpot,
    /// Как мигает звезда, на которую смотрят, и сколько секунд она ещё молчит.
    knock: Option<Chime>,
    rest: f64,
    answers: Option<answers::Panel>,
    meeting: Option<meeting::Visit>,
    telescope: Telescope,
    falls: Falls,
    /// Мурру чешут за ушком.
    ears: ears::Ears,
    /// Сколько секунд сюда смотрят.
    time: f64,
    told: (String, f64),
    /// Какие шаги истории за этот раз уже отмечены ([`Scene::mark_lens`]).
    marked: [bool; 3],
    /// Семёрка зовёт на поляну, а ещё светло: её огоньки загорятся при нас.
    awaits: bool,
    /// Линза этого кадра и Звёздочка рядом с ней.
    sketch: canvas::Canvas,
    portrait: canvas::Canvas,
}

impl Lookout {
    pub(super) fn is_answering(&self) -> bool {
        self.answers.is_some()
    }

    fn tell(&mut self, words: String, seconds: f64) {
        self.told = (words, seconds);
    }

    /// Свежий ответ, если он ещё не погас.
    fn told(&self) -> Option<&str> {
        (self.told.1 > 0.).then_some(&self.told.0)
    }

    fn view(&self, world: &GameWorld) -> View {
        let mut view = world.view(self.chosen, self.time, self.falls.shot());
        let light = self.knock.as_ref().map_or(0., Chime::star);
        let is_close = view.star.is_some();
        for speck in view.specks.iter_mut().flatten() {
            let is_nameless = speck.star.color == 0;
            if speck.is_chosen || is_nameless && !is_close {
                speck.star.light = light;
            }
        }
        if let Some(star) = &mut view.star {
            star.light = light;
        }
        view.flick = self.ears.flick(self.time, false);
        view
    }

    fn look(&mut self, spot: SightSpot) {
        self.chosen = spot;
        (self.knock, self.rest) = (None, 0.4);
    }

    /// Звезда, на которую смотрят, стучит своим ритмом: её слышно тихо-тихо. А пока смотрят на Мурру, рядом с ней
    /// мигает и стучит та, что ждёт имени.
    fn listen(&mut self, world: &GameWorld) -> Option<Cue> {
        let (name, volume) = match self.chosen {
            SightSpot::Star(name) => (name, CLOSE),
            SightSpot::Land(_) if world.can_name_star() => (None, ASIDE),
            SightSpot::Land(_) | SightSpot::Cradle => return None,
        };
        let Some(knock) = &mut self.knock else {
            self.rest -= STEP;
            if self.rest <= 0. {
                self.knock = Some(world.star_knock(name));
            }
            return None;
        };
        let (strikes, is_over) = knock.step(STEP);
        if is_over {
            (self.knock, self.rest) = (None, KNOCKS);
        }
        let hit = strikes.first()?;
        Some(Cue {
            sound: Sound::KnockDing,
            at: None,
            volume,
            pitch: (2. * hit.voice()).into(),
        })
    }
}

/// О чём у линзы уже рассказали: о каждой новости раз за игру.
#[derive(Clone, Copy, Default)]
pub(in crate::scene) struct Heard {
    letters: News,
    /// Сколько огоньков семёрки горело, светился ли среди них новый мир и цвёл ли в нём цветок.
    voices: u32,
    newborn: bool,
    planted: bool,
    /// В этот визит уже услышали ответ снизу, следующее открытие линзы его не повторяет.
    heard_knocks: bool,
    /// Рядом с Муррой звезда ждёт имени, и вокруг неё горят звёзды с именами.
    nameless: bool,
    named: bool,
    /// Её ушки уже показали, и столько раз за ними почесали.
    has_ears: bool,
    scratches: usize,
}

impl Heard {
    /// Звёзды вокруг Мурры: их можно коснуться. Пока линза смотрит на звезду, об этом молчат.
    fn stars(&mut self, view: &View, guide: Guide) -> Option<String> {
        if view.star.is_some() {
            return None;
        }
        let mut stars = view.specks.iter().flatten();
        let has_nameless = stars.any(|speck| speck.star.color == 0);
        let has_named = view.specks.iter().flatten().any(|s| s.star.color != 0);
        let words = if has_nameless && !std::mem::replace(&mut self.nameless, true) {
            match guide {
                Guide::Stargazer => {
                    "Смотри, рядом с Муррой мигает звезда! У неё ещё нет имени. Нажми на неё!"
                }
                Guide::Computer => "Бип! Рядом с Муррой мигает звезда без имени. Нажми на неё!",
            }
        } else if has_named && !has_nameless && !std::mem::replace(&mut self.named, true) {
            match guide {
                Guide::Stargazer => "Звёзды с именами горят вокруг Мурры. Нажми на любую!",
                Guide::Computer => "Бип! Звёзды с именами — вокруг Мурры. Нажми на любую!",
            }
        } else {
            return None;
        };
        Some(words.into())
    }

    /// Что переменилось на рисунке. Письма важнее огоньков, а сами огоньки видно только ночью.
    fn news(&mut self, view: &View, guide: Guide) -> Option<String> {
        let said = |stargazer: &str, computer: &str| {
            let words = match guide {
                Guide::Stargazer => stargazer,
                Guide::Computer => computer,
            };
            Some(words.to_owned())
        };
        let (now, told) = (view.news, std::mem::replace(&mut self.letters, view.news));
        if now.is_cat && !told.is_cat {
            return said(
                "Ушки… хвостик… Мурра — кошка! Спит клубком. Тс-с!",
                "Бип! У планеты ушки и хвост. Я не сломан: это кошка!",
            );
        } else if now.knocks && !told.knocks {
            return said(
                "Видишь огонёк в серединке? Две короткие, одна длинная…",
                "Бип! Внутри планеты огонёк: две короткие, одна длинная.",
            );
        } else if now.breathes && !told.breathes {
            return said(
                "Мур! Смотри: Мурра дышит. Вверх-вниз, вверх-вниз…",
                "Бип! Планета дышит. Проверил дважды: дышит.",
            );
        }
        let Choir {
            voices,
            newborn,
            planted,
        } = view.choir;
        let voices = voices.count_ones();
        if view.is_night && voices > self.voices {
            self.voices = voices;
            return said(
                &format!(
                    "Вокруг пустого места горят огоньки: {voices} из 7. Это семёрка тебе отвечает!"
                ),
                &format!("Бип! Новые огоньки в небе: {voices} из 7. Первая семёрка на связи."),
            );
        }
        if view.is_night && planted.is_some() && !self.planted {
            self.planted = true;
            return said(
                "Мур! В новом мире зацвёл твой цветок. Его видно даже отсюда!",
                "Бип! Новый мир — на карте. Там растёт твой цветок.",
            );
        }
        if view.is_night && newborn.is_some() && planted.is_none() && !self.newborn {
            self.newborn = true;
            return said(
                "Все семь огоньков! А посередине кто-то светится. Мур, да это же новый мир!",
                "Бип! В пустом месте кто-то светится. На моей карте его ещё нет.",
            );
        }
        None
    }
}

impl Scene {
    fn tube(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    fn page(&self, lookout: &Lookout) -> Page {
        let sighting = self.world.sighting(lookout.chosen);
        let says = match lookout.told() {
            Some(told) => told.to_owned(),
            None => {
                let friends = self.friends_there(lookout.chosen);
                friends.unwrap_or_else(|| self.world.guide_words(lookout.guide, lookout.chosen))
            }
        };
        self.tube().page(self.lang, sighting, &says)
    }

    /// Кто из друзей сейчас там, куда смотрит линза: есть к кому слетать.
    fn friends_there(&self, spot: SightSpot) -> Option<String> {
        let port = spot.port()?;
        let friends = self.world.far_friends.iter();
        let friends = friends.filter(|friend| friend.place == port);
        let nicks: Vec<&str> = friends.map(|friend| friend.nick.as_str()).collect();
        let more = if nicks.len() > GUESTS { "…" } else { "" };
        let first = nicks.chunks(GUESTS).next()?.join(", ") + more;
        let words = "Там сейчас {nick}. Летим в гости?";
        Some(self.lang.fill(words, &[("nick", &first)]))
    }

    /// Тронули карту в кабине или телескоп Звёздочки: линза смотрит туда, куда летим, а если некуда —
    /// на этот край.
    fn open_telescope(&mut self, guide: Guide) {
        self.end_touch();
        let world = &self.world;
        // Звезда ждёт имени — линза смотрит на неё.
        let nameless = SightSpot::Star(None);
        let is_waiting = world.sighting(nameless).offer.is_some() && world.can_name_star();
        let course = world.course_sight();
        let mut lookout = Lookout {
            guide,
            chosen: if is_waiting { nameless } else { course },
            knock: None,
            rest: 0.8,
            answers: None,
            meeting: None,
            telescope: Telescope::default(),
            falls: Falls::new((world.clock.seconds / STEP) as i64),
            ears: ears::Ears::default(),
            time: 0.,
            told: Default::default(),
            marked: [false; 3],
            awaits: world.can_visit_meeting() && world.echo.song.gift == 0,
            sketch: Default::default(),
            portrait: Default::default(),
        };
        // Письма и огоньки — новости о Мурре: пока линза смотрит на звезду, они подождут.
        let view = lookout.view(world);
        let news = || self.heard.news(&view, guide);
        if let Some(words) = view.star.is_none().then(news).flatten() {
            lookout.tell(words, NEWS);
            lookout.falls.hold(HUSH);
        }
        self.lookout = Some(lookout);
    }

    /// Прошёл шаг мира. Ночью падают звёзды, и на первую загадывают желание.
    pub(in crate::scene) fn step_telescope(&mut self) {
        match self.world.handled.map(|(thing, _)| thing.kind) {
            // У сервера с соседями карта уже сменила курс сама: их миров в линзу не видно.
            Some(Fixture::Map) if self.world.flies_out() => {}
            Some(Fixture::Map) => self.open_telescope(Guide::Computer),
            Some(Fixture::Telescope) => self.open_telescope(Guide::Stargazer),
            _ => {}
        }
        self.step_chant();
        let Some(lookout) = self.lookout.as_mut().filter(|_| self.indoors.is_some()) else {
            self.lookout = None;
            return;
        };
        if self.chant.is_some() {
            return;
        }
        lookout.time += STEP;
        lookout.told.1 -= STEP;
        lookout.ears.step();
        if lookout.meeting.is_some() {
            self.step_meeting();
            return;
        }
        if let Some(panel) = &mut lookout.answers {
            panel.time += STEP;
            self.cues.extend(panel.song.tick(STEP));
            return; // Имя не обрывается на рассвете, а падающие звёзды ждут у карты.
        }
        let view = lookout.view(&self.world);
        let is_night = view.is_night;
        if is_night {
            self.cues.extend(lookout.listen(&self.world));
        }
        // Карточка зовёт к линзе ещё засветло, а огоньков пока не видно: без слов котик ушёл бы.
        if lookout.awaits && is_night {
            lookout.awaits = false;
            if let Some(words) = self.heard.news(&view, lookout.guide) {
                lookout.tell(words, NEWS);
            }
        } else if lookout.awaits && lookout.told().is_none() {
            let words = match lookout.guide {
                Guide::Stargazer => "Семь огоньков загорятся, как стемнеет. Подождём вместе!",
                Guide::Computer => "Бип! Семь огоньков загорятся, как стемнеет. Я подожду с тобой.",
            };
            lookout.tell(words.into(), TOLD);
        }
        if is_night && lookout.told().is_none() {
            if let Some(words) = self.heard.stars(&view, lookout.guide) {
                lookout.tell(words, NEWS);
                lookout.falls.wait_at_least(HUSH);
            }
        }
        lookout.hint_at_ears(&mut self.heard, &view);
        if lookout.falls.step(STEP, is_night) {
            self.ask(Command::Wish);
        }
    }

    /// Звезда упала, и желание загадано.
    pub(in crate::scene) fn tell_wish(&mut self) {
        if let Some(lookout) = &mut self.lookout {
            let words = "Падающая звезда! Загадай желание… +1 рыбка";
            lookout.tell(words.into(), TOLD);
        }
        self.chirp_at(-8., 1.6);
    }

    /// Отметить в мире, что из истории игрок увидел в этой линзе. Сам мир туда не заглядывает.
    pub(in crate::scene) fn mark_lens(&mut self) {
        let Some(lookout) = &mut self.lookout else {
            return;
        };
        let song = lookout.answers.as_ref().map(|panel| &panel.song);
        let has_sung = song.is_some_and(|song| song.completed != 0);
        let is_waving = song.is_some_and(|song| song.waving);
        let has_landed = lookout
            .meeting
            .as_ref()
            .is_some_and(meeting::Visit::is_there);
        let steps = [
            (StoryStep::AnswerBack, has_sung),
            (StoryStep::AnswerWave, is_waving),
            (StoryStep::MeetingPlace, has_landed),
        ];
        for ((step, is_seen), is_marked) in steps.into_iter().zip(&mut lookout.marked) {
            if is_seen && !std::mem::replace(is_marked, true) {
                self.world.mark_story(step);
            }
        }
    }

    fn look_at(&mut self, spot: SightSpot) {
        if let Some(lookout) = &mut self.lookout {
            lookout.look(spot);
        }
        self.chirp_at(-14., 1.25);
    }

    /// Соседний край, а за краями — звёзды, по кругу.
    pub(super) fn turn_telescope(&mut self, step: i32) {
        if let Some(lookout) = self.lookout.as_ref().filter(|_| step != 0) {
            let sights = self.world.sights();
            let now = sights.iter().position(|&spot| spot == lookout.chosen);
            let next = now.unwrap_or(0) as i32 + step;
            self.look_at(sights[next.rem_euclid(sights.len() as i32) as usize]);
        }
    }

    /// Кнопка под рассказом. «Летим туда!»: склад начинает собирать груз. У звезды без имени — «Придумать имя!».
    pub(in crate::scene) fn fly_there(&mut self) {
        let Some(chosen) = self.lookout.as_ref().map(|lookout| lookout.chosen) else {
            return;
        };
        match chosen.port() {
            Some(port) => self.ask(Command::SetCourse(port)),
            None if self.world.sighting(chosen).offer == Some(SightOffer::Name) => {
                self.open_chant(Whom::Star);
            }
            None => {}
        }
    }

    /// Склад ответил, собирать ли груз для этого края.
    pub(in crate::scene) fn tell_telescope(&mut self, answer: Answer) {
        if let Some(lookout) = &mut self.lookout {
            lookout.tell(answer.words(&self.world), TOLD);
        }
        if matches!(answer, Answer::Shut(_)) {
            return;
        }
        self.touched = true;
        self.chirp_at(-8., 1.1);
        self.hear_store();
    }

    pub(super) fn telescope_under(&self) -> Option<press::Button> {
        let (sheet, lookout) = (self.tube(), self.lookout.as_ref()?);
        let call = self.page(lookout).call.map(|area| ("летим", area));
        let turns = [("назад", sheet.back), ("дальше", sheet.next)];
        press::button_at(self.cursor(), turns.into_iter().chain(call))
    }

    pub(super) fn press_telescope(&mut self) {
        let (sheet, at) = (self.tube(), self.cursor());
        let Some(lookout) = &self.lookout else {
            return;
        };
        if lookout.meeting.is_some() {
            return self.press_meeting();
        }
        if lookout.answers.is_some() {
            return self.press_answer_panel();
        }
        let turns = [(sheet.back, -1), (sheet.next, 1)];
        let turn = turns.into_iter().find(|(area, _)| area.holds(at));
        let outside = !self.phone && !sheet.frame.holds(at);
        let point = Vec2::new(at.0.into(), at.1.into());
        let under = near(sheet.lens(), &lookout.view(&self.world), point);
        let in_choir = || in_choir(sheet.lens(), point) && under.is_none();
        let is_open = self.world.answer_gate() != Gate::Closed;
        if sheet.close.holds(at) || outside {
            self.lookout = None;
        } else if is_open && (self.answer_entry().holds(at) || in_choir()) {
            self.try_answers(false);
        } else if let Some((_, step)) = turn {
            self.turn_telescope(step);
        } else if self.page(lookout).call.is_some_and(|area| area.holds(at)) {
            self.fly_there();
        } else if let Some(under) = under {
            self.touch_sky(under);
        }
    }

    /// Тронули в линзе край, звезду рядом с ним или клубочек Мурры. Звезда вблизи сама зовёт дать ей имя, а друг —
    /// просто светит.
    fn touch_sky(&mut self, under: Near) {
        let is_nameless = |lookout: &Lookout| lookout.chosen == SightSpot::Star(None);
        match under {
            Near::Land(land) => self.look_at(land.into()),
            Near::Murra => self.look_at(self.world.murra_sight()),
            Near::Cradle => self.look_at(SightSpot::Cradle),
            Near::Star(seat) => {
                if let Some(star) = self.world.sky_stars()[seat] {
                    self.look_at(star);
                }
            }
            Near::Close if self.lookout.as_ref().is_some_and(is_nameless) => self.fly_there(),
            Near::Close => {}
            Near::Ear(ear) => self.scratch_murra(ear),
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    /// Готовит линзу и Звёздочку к кадру.
    pub(in crate::scene) fn settle_telescope(&mut self) {
        if self.chant.is_some() {
            return self.settle_chant();
        }
        if self.at_meeting() {
            self.settle_meeting();
            return;
        }
        let lens = self.tube().lens();
        let host = self.world.host().map(|host| &self.world.villagers[host]);
        if let Some(lookout) = &mut self.lookout {
            if let Some(panel) = &lookout.answers {
                lookout.sketch.clear();
                Self::answer_sketch(
                    self.shape,
                    &mut lookout.sketch,
                    panel,
                    self.world.heard_voices(),
                    &self.gallery.echo,
                    self.less_glitch,
                );
                return;
            }
            lookout.portrait.clear();
            if let Some(host) = host.filter(|_| lookout.guide == Guide::Stargazer) {
                draw_portrait(&mut lookout.portrait, host, lookout.time);
            }
            let mut view = lookout.view(&self.world);
            view.is_calm = self.less_glitch;
            view.flick = lookout.ears.flick(lookout.time, self.less_glitch);
            let sky = SKY[usize::from(!view.is_night)];
            lookout.sketch.clear();
            lookout.sketch.disk(lens.center, lens.radius, sky);
            lookout.telescope.draw(&mut lookout.sketch, lens, &view);
        }
    }

    pub(super) fn draw_telescope(&self, canvas: &mut Canvas, light: &mut Light, lookout: &Lookout) {
        let sheet = self.tube();
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), title::BORDER, title::BACKGROUND);
        canvas.play(&lookout.sketch.list, (0, 0), light, Material::Lit);

        if self.world.answer_gate() != Gate::Closed {
            self.draw_answer_entry(canvas);
        }
        let page = self.page(lookout);
        let close = if self.phone {
            self.lang.text("Закрыть")
        } else {
            "×"
        };
        let colors = (title::INK, title::BORDER);
        for (area, words) in [(sheet.close, close), (sheet.back, "←"), (sheet.next, "→")] {
            self.draw_push(canvas, (area, sheet.big), words, colors, true);
        }
        if let Some(area) = page.call {
            let words = match page.sighting.offer {
                Some(SightOffer::Name) => "Придумать имя!",
                _ => "Летим туда!",
            };
            let words = self.lang.text(words);
            let colors = (title::primary(false, false), title::MINT);
            self.draw_push(canvas, (area, sheet.big), words, colors, true);
        }
        let Area(left, top, side, high) = sheet.back;
        let between = Area(left + side, top, sheet.next.0 - left - side, high);
        let color = match lookout.chosen {
            SightSpot::Land(land) if page.sighting.is_known => emblem(land).0,
            SightSpot::Land(_) => DIM,
            SightSpot::Cradle => ink(tone(self.world.echo.song.gift)),
            SightSpot::Star(name) => ink(tone(name.map_or(0, |name| name.notes()[0]))),
        };
        canvas.centred(
            between,
            name_big(&page.sighting.name, between),
            &page.sighting.name,
            color,
        );
        let Area(left, top, ..) = sheet.column;
        canvas.rows((left, top), sheet.big, &page.story, TEXT);
        canvas.rows((left, page.under), sheet.big, &page.cargo, DIM);
        self.draw_guide(canvas, light, lookout, &page);
        if !self.phone {
            let way = match page.sighting.offer {
                Some(SightOffer::Name) => "A/D - края. Пробел - придумать имя. E - закрыть",
                _ => "A/D - края. Пробел - летим туда. E - закрыть",
            };
            let way = self.labels().line_in(self.lang, way, self.lang.text(way));
            canvas.label(left, y + tall - 13, 1, &way, DIM);
        }
    }

    /// Плашка внизу: Звёздочка подсказывает, что делать дальше, а бортовой компьютер — что держит старт.
    fn draw_guide(&self, canvas: &mut Canvas, light: &mut Light, lookout: &Lookout, page: &Page) {
        let sheet = self.tube();
        let Area(x, y, wide, tall) = page.plate;
        title::panel(canvas, (x, y, wide, tall), title::BORDER, title::INK);
        let name = match lookout.guide {
            Guide::Stargazer => {
                let corner = (-x - SIDE / 2, -y - tall + PAD + PAWS);
                canvas.play(&lookout.portrait.list, corner, light, Material::Lit);
                "Звёздочка:"
            }
            Guide::Computer => {
                draw_computer(canvas, (x + PAD + 2, y + PAD + 2), lookout.time);
                "Бортовой компьютер:"
            }
        };
        let mut under = y + PAD;
        if page.is_signed {
            canvas.label(
                x + SIDE,
                under,
                sheet.big,
                self.lang.text(name),
                title::MINT,
            );
            under += sheet.line();
        }
        let ink = if lookout.told().is_some() { NOTE } else { TEXT };
        canvas.rows((x + SIDE, under), page.says_big, &page.says, ink);
    }
}

/// Имя между стрелками. «Floresta de Cogumelos» крупно не влезает.
fn name_big(name: &str, Area(_, _, wide, _): Area) -> i32 {
    if text::width(name, 2) - 2 <= wide {
        2
    } else {
        1
    }
}

/// Компьютер мигает лампочкой.
fn draw_computer(canvas: &mut Canvas, (left, top): (i32, i32), time: f64) {
    canvas.rect(left - 2, top - 2, 40, 32, CASE);
    canvas.rect(left, top, 36, 28, SCREEN);
    for (row, long) in (0..).zip([24, 16, 20]) {
        canvas.rect(left + 5, top + 6 + row * 7, long, 3, GREEN);
    }
    if time % 1. < 0.5 {
        canvas.rect(left + 28, top + 20, 4, 4, LAMP);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            indoors::tests::{approach, by_the_door},
            rocket::tests::{launchpad, live},
            Press,
        },
        screen::Device,
        Action,
    };
    use mur_glitch_core::{
        room::Room,
        telescope::{stars::Speck, Beacon},
        terrain::Biome,
        world::{FarFriend, Hitch},
        worldgen::house::Kind,
    };

    pub(super) fn press(scene: &mut Scene, key: Action) {
        scene.step(|action| action == key, Press::default());
        live(scene, 0.05);
    }

    /// Котик в кабине у карты. `time` — доля суток.
    pub(super) fn by_the_map(time: f64) -> Scene {
        let mut scene = launchpad();
        let rocket = scene.world.voyage.rocket.as_ref().unwrap();
        scene.world.hero.position = Room::cabin(rocket.cell, false).threshold();
        press(&mut scene, Action::Use);
        // Карта — в девятом столбце комнаты.
        let corner = scene.world.room().unwrap().corner;
        scene.world.hero.position.x = corner.x + 8.5 * 16.;
        scene.world.clock.time = time;
        live(&mut scene, 0.05);
        scene
    }

    fn click(scene: &mut Scene, Area(x, y, wide, tall): Area) {
        let (left, top) = scene.shape.stage();
        let at = (left + x + wide / 2, top + y + tall / 2);
        assert_eq!(scene.press_window(at, false, false), None);
    }

    fn chosen(scene: &Scene) -> Biome {
        match scene.lookout.as_ref().unwrap().chosen {
            SightSpot::Land(land) => land,
            other => panic!("линза смотрит на {other:?}"),
        }
    }

    fn told(scene: &Scene) -> Option<&str> {
        scene.lookout.as_ref().unwrap().told()
    }

    fn call(scene: &Scene) -> Option<Area> {
        scene.page(scene.lookout.as_ref().unwrap()).call
    }

    #[test]
    fn the_map_opens_the_telescope_and_the_course_is_set_there() {
        let mut scene = by_the_map(0.4);
        scene.world.voyage.visited = Biome::ALL[..4].to_vec();
        press(&mut scene, Action::Use);
        assert!(scene.has_window());
        // Груз в трюме — для Снега, туда линза и смотрит.
        assert_eq!((chosen(&scene), told(&scene)), (Biome::Snow, None));
        assert_eq!(call(&scene), None);

        // Дальше Снега по кругу — Грибной лес, он открыт.
        scene.steer((1, 0));
        assert_eq!(chosen(&scene), Biome::Mushroom);
        let button = call(&scene).unwrap();
        click(&mut scene, button);
        assert_eq!(scene.world.destination(), Some(Biome::Mushroom));
        let words = told(&scene).unwrap();
        assert!(words.starts_with("Летим в «Грибной лес»! Груз: "));
        assert_eq!(call(&scene), None, "курс уже туда");
        live(&mut scene, TOLD + 0.1);
        assert_eq!(told(&scene), None);

        // Клавиатуре хватает стрелок и пробела, закрывает E.
        scene.steer((-1, 0));
        scene.steer((0, 1));
        assert_eq!(chosen(&scene), Biome::Snow);
        scene.choose(Action::Jump);
        assert_eq!(scene.world.destination(), Some(Biome::Snow));
        scene.steer((-1, 0));
        assert_eq!(scene.press_steered(false, false), None);
        assert_eq!(told(&scene), Some("Туда пока нельзя: мы здесь."));
        scene.choose(Action::Use);
        assert!(!scene.has_window());
        // Клавишу ещё держат: окно не открывается снова.
        scene.step(|action| action == Action::Use, Press::default());
        assert!(!scene.has_window());
    }

    #[test]
    fn a_finger_points_at_the_land_itself() {
        let mut scene = by_the_map(0.4);
        press(&mut scene, Action::Use);
        scene.fit(scene.shape, Device::Touch);
        let sheet = scene.tube();
        let lookout = scene.lookout.as_ref().unwrap();
        let view = lookout.view(&scene.world);
        // Первая точка в верхнем ряду линзы, под которой край, да ещё не тот, на который смотрим.
        let (x, y, radius) = sheet.lens;
        let mut row = (x - radius..x + radius).filter_map(|left| {
            let at = (left, y - radius / 3);
            let under = near(sheet.lens(), &view, Vec2::new(at.0.into(), at.1.into()))?;
            let Near::Land(land) = under else {
                return None;
            };
            (land != Biome::Snow).then_some((land, at))
        });
        let (land, (x, y)) = row.next().unwrap();
        click(&mut scene, Area(x, y, 1, 1));
        assert_eq!(chosen(&scene), land);
        // Мимо краёв палец ничего не меняет, а «Закрыть» закрывает.
        click(
            &mut scene,
            Area(sheet.lens.0, sheet.lens.1 - radius + 4, 1, 1),
        );
        assert_eq!(chosen(&scene), land);
        click(&mut scene, sheet.close);
        assert!(!scene.has_window());
    }

    #[test]
    fn the_first_star_of_the_night_grants_a_wish() {
        let mut scene = by_the_map(0.85);
        scene.world.purse.fish = Some(3);
        scene.world.voyage.siege.fuels = false;
        press(&mut scene, Action::Use);
        live(&mut scene, 1.4);
        assert_eq!(told(&scene), None);
        live(&mut scene, 0.3);
        let wish = "Падающая звезда! Загадай желание… +1 рыбка";
        assert_eq!(told(&scene), Some(wish));
        assert_eq!(scene.world.purse.fish, Some(4));
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(said.any(|words| words == "+1 рыбка — всего 4"));
        // Следующие звёзды просто падают.
        live(&mut scene, 8.);
        assert_eq!(told(&scene), None);
        assert_eq!(scene.world.purse.fish, Some(4));
    }

    #[test]
    fn the_stargazer_speaks_at_her_own_telescope() {
        let mut scene = by_the_door(Biome::Meadow, Kind::Stars);
        press(&mut scene, Action::Use);
        approach(&mut scene, Fixture::Telescope);
        press(&mut scene, Action::Use);
        let says = |scene: &Scene| {
            let page = scene.page(scene.lookout.as_ref().unwrap());
            assert!(page.is_signed);
            page.says.join(" ")
        };
        let call =
            "Днём видно только Мурру. Приходи ночью — может, упадёт звезда и сбудется желание!";
        assert_eq!(says(&scene), call);
        scene.settle();
        let is_drawn = |scene: &Scene| !scene.lookout.as_ref().unwrap().portrait.list.is_empty();
        assert!(is_drawn(&scene));
        scene.world.clock.time = 0.85;
        let advice =
            "Котолёт полетит в «Снег», если собрать груз. Поставь доску склада и сундуки рядом!";
        assert_eq!(says(&scene), advice);

        // В кабине говорит компьютер, и котика на плашке нет.
        let mut scene = by_the_map(0.4);
        press(&mut scene, Action::Use);
        scene.settle();
        assert!(says(&scene).starts_with("Курс на «Снег»."));
        assert!(!is_drawn(&scene));
    }

    #[test]
    fn news_of_the_planet_are_told_once() {
        let world = launchpad().world;
        let mut view = world.view(Biome::Meadow, 0., None);
        let mut heard = Heard::default();
        assert_eq!(heard.news(&view, Guide::Computer), None);
        view.news.breathes = true;
        view.choir.voices = 0b100;
        assert!(heard
            .news(&view, Guide::Computer)
            .unwrap()
            .contains("дышит"));
        // Днём огонька не видно, и о нём молчат.
        view.is_night = false;
        assert_eq!(heard.news(&view, Guide::Computer), None);
        view.is_night = true;
        assert!(heard
            .news(&view, Guide::Computer)
            .unwrap()
            .contains("1 из 7"));
        assert_eq!(heard.news(&view, Guide::Computer), None);
        view.choir = Choir {
            voices: 0x7F,
            newborn: Some(2),
            planted: None,
        };
        view.news.is_cat = true;
        let told: Vec<String> = std::iter::from_fn(|| heard.news(&view, Guide::Computer)).collect();
        let parts = ["это кошка", "7 из 7", "кто-то светится"];
        assert_eq!(told.len(), 3);
        assert!(told
            .iter()
            .zip(parts)
            .all(|(words, part)| words.contains(part)));
        // Посадили семечко — о цветке тоже один раз.
        view.choir.planted = Some(3);
        let told: Vec<String> = std::iter::from_fn(|| heard.news(&view, Guide::Computer)).collect();
        assert_eq!(told, ["Бип! Новый мир — на карте. Там растёт твой цветок."]);
    }

    /// Имя, рассказ, груз, кнопка и плашка не налезают друг на друга, а русских слов на другом языке у линзы нет.
    /// Обрывается только ответ о месте, с которого линзу уже увели: `is_left`.
    pub(super) fn check_page(
        (sheet, lang): (&Sheet, Lang),
        sighting: &Sighting,
        says: &str,
        is_left: bool,
    ) {
        let is_foreign = lang != Lang::default();
        let page = sheet.page(lang, sighting.clone(), says);
        let Sighting {
            name, story, cargo, ..
        } = &page.sighting;
        let told = page.says.join(" ");
        for words in [name, story, cargo, &told] {
            let is_russian = words.chars().any(|c| matches!(c, 'А'..='я' | 'ё' | 'Ё'));
            assert!(!is_foreign || !is_russian, "{}: {words}", lang.code());
        }
        let arrows = Area(0, 0, sheet.next.0 - sheet.back.0 - sheet.back.2, 0);
        let big = name_big(name, arrows);
        assert!(text::width(name, big) - big <= arrows.2, "{name}");
        let end = page.call.map_or_else(
            || page.under + page.cargo.len() as i32 * sheet.line(),
            |Area(_, y, _, tall)| y + tall,
        );
        assert!(end <= page.plate.1, "{}, {name}: {told}", lang.code());
        let is_whole = told == lang.shown(says);
        assert!(is_left || is_whole, "{}, {name}: {says}", lang.code());
        // По-русски буквы крупные.
        assert!(is_foreign || is_left || page.says_big == sheet.big);
        assert!(is_foreign || big == 2);
    }

    /// Чем бы ни был занят склад и на каком бы языке ни играли, слова влезают.
    #[test]
    fn words_of_every_land_fit_beside_the_lens() {
        let mut world = launchpad().world;
        let short = [
            Hitch::Covered,
            Hitch::Dry(0, 6),
            Hitch::Empty(Biome::City.into()),
        ];
        let short = short.map(|hitch| format!("Курс на «Город котиков». {}", hitch.words(&world)));
        let mut view = world.view(Biome::Meadow, 0., None);
        let mut stars = |color: u8| {
            let star = Beacon { color, light: 0. };
            view.specks[0] = Some(Speck {
                star,
                is_chosen: false,
                is_target: false,
            });
            let guides = [Guide::Computer, Guide::Stargazer];
            guides.map(|guide| Heard::default().stars(&view, guide).unwrap())
        };
        let stars = [stars(0), stars(1)].concat();
        for (here, visited) in Biome::ALL
            .into_iter()
            .flat_map(|here| [(here, 1), (here, 8)])
        {
            world.land.biome = here;
            world.voyage.visited = Biome::ALL[..visited].to_vec();
            for land in Biome::ALL {
                let _ = world.set_course(land);
                for chosen in Biome::ALL {
                    let sighting = world.sighting(chosen);
                    let says = [Guide::Computer, Guide::Stargazer];
                    let says = says.map(|guide| world.guide_words(guide, chosen));
                    let answer = world.set_course(land).words(&world);
                    let says = says.into_iter().chain([answer]).chain(short.clone());
                    for says in says.chain(stars.clone()) {
                        let is_left = chosen != land && says.starts_with("Летим в «");
                        for page in every_page() {
                            check_page(page, &sighting, &says, is_left);
                        }
                    }
                }
            }
        }
    }

    /// Друг в другом краю — повод слетать: о нём говорят вместо обычных слов, и на любом языке влезают самые длинные ники.
    #[test]
    fn a_friend_far_away_is_a_reason_to_fly() {
        let mut scene = launchpad();
        let snow = SightSpot::Land(Biome::Snow);
        assert_eq!(scene.friends_there(snow), None);
        let far = |nick: &str, place: Biome| FarFriend {
            uid: 0,
            nick: nick.into(),
            face: 0,
            place: place.into(),
        };
        scene.world.far_friends = vec![far("Мура", Biome::Snow), far("Пушок", Biome::City)];
        assert_eq!(
            scene.friends_there(snow).unwrap(),
            "Там сейчас Мура. Летим в гости?"
        );
        assert_eq!(scene.friends_there(SightSpot::Cradle), None);
        assert_eq!(scene.friends_there(SightSpot::Star(None)), None);
        scene.world.far_friends = ["Kisulya-0000001", "Kisulya-0000002", "Kisulya-0000003"]
            .map(|nick| far(nick, Biome::Snow))
            .to_vec();
        let sighting = scene.world.sighting(snow);
        for page in every_page() {
            scene.lang = page.1;
            let says = scene.friends_there(snow).unwrap();
            assert!(says.contains("Kisulya-0000002…"), "{says}");
            check_page(page, &sighting, &says, false);
        }
    }

    /// Необязательный кадр для документации.
    #[test]
    fn a_frame_of_a_friend_far_away() {
        let Some(folder) = std::env::var_os("MUR_HOP_SHOTS") else {
            return;
        };
        let mut scene = by_the_map(0.4);
        scene.world.voyage.visited = Biome::ALL[..4].to_vec();
        scene.world.far_friends = vec![FarFriend {
            uid: 1,
            nick: "Мура".into(),
            face: 0,
            place: Biome::Snow.into(),
        }];
        press(&mut scene, Action::Use);
        live(&mut scene, 2.);
        let (wide, tall) = scene.shape.size;
        let mut data = [wide as u32, tall as u32].map(u32::to_le_bytes).concat();
        for dot in scene.shot() {
            data.extend_from_slice(&dot.to_be_bytes()[1..]);
        }
        std::fs::write(std::path::Path::new(&folder).join("far-lens.rgb"), data).unwrap();
    }

    /// Окно под палец и под мышь на каждом языке.
    pub(super) fn every_page() -> impl Iterator<Item = (&'static Sheet, Lang)> {
        let codes = ["ru", "en", "es", "pt", "id", "tr"];
        codes
            .into_iter()
            .flat_map(|code| [&THUMBS, &DESK].map(|sheet| (sheet, Lang::from_code(code))))
    }
}
