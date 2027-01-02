//! Пауза: мир стоит, поверх него меню (scripts/ui/pause_menu.gd). Отсюда смотрят, что нажимать,
//! переставляют клавиши, меняют настройки и уходят к мирам.
mod cards;
mod cats;
mod help;
mod home;
#[cfg(test)]
mod tests;

use super::{
    super::party::Far,
    draw::{DIM, EDGE, GOOD, PAPER, TEXT, TITLE, WARN},
    press,
    steer::nearest,
    Area, Scene,
};
use crate::{
    keys,
    render::Canvas,
    screen::{Device, STAGE},
    text::{self, wrap},
    title::{
        settings::{drawings_words, wheel_words, CHATS, LOUDNESS},
        RULES,
    },
};
use cards::Card;
pub(in crate::scene) use cards::Surprise;
use mur_glitch_core::{
    campaign::Chapter,
    catalog::Item,
    chat::Mode,
    godot::Variant,
    keymap::{is_free, Keymap, SHIFT},
    profile::Profile,
    skills::{Perk, Skill},
    world::{Command, News, STEP},
};
use mur_glitch_net::{Invite, Trouble};

/// О чём меню просит игру: до файлов, сети и других экранов оно само не достаёт.
#[must_use]
#[derive(Debug, PartialEq)]
pub(crate) enum Wish {
    Save,
    Return,
    /// Сохранить мастерскую и начать обычную игру на её копии.
    PlayMap,
    /// Записать мир и вернуться к карте.
    Leave,
    /// Отдельный ответ на предупреждение при выходе.
    ConfirmExit,
    /// Открыть главу кампании. Со вторым — с самого начала, даже если её уже ведёт путевой журнал.
    Fly(Chapter),
    Restart(Chapter),
    /// Войти в письмо Первой семёрки, а свой мир пока подождёт. И вернуться из него.
    Relive(Chapter),
    Home,
    /// Прожить ещё одну жизнь в таком же мире.
    Again,
    /// Открыть мир друзьям и закрыть его.
    Invite,
    Part,
    /// Запомнить, что правила игры по сети прочитаны: дальше — рейс в гости.
    Learn,
    /// Попросить роутер впускать друзей из других домов, а потом отправить другу эти слова.
    Door,
    Share(String),
    /// Дать то, что скопировали: [`Scene::paste`].
    Paste,
    /// Скопировать отчёт о проблеме: что за сборка и что в мире.
    Report,
    /// Закрыть программу.
    Quit,
    /// Звать ли игрока уведомлением.
    Call(bool),
    /// Запомнить в профиле игрока: раздел, поле и значение.
    Set(&'static str, &'static str, Variant),
}

/// Действия, которые переставляют: обычная клавиша и название (`KeyMap.NAMES`). У остальных ещё
/// нет своих систем.
const ACTIONS: [(u8, &str); 16] = [
    (b'A', "Идти влево"),
    (b'D', "Идти вправо"),
    (b'W', "Вверх: прыжок, лиана"),
    (b'S', "Вниз: слезть, сесть"),
    (b' ', "Прыжок"),
    (SHIFT, "Бежать"),
    (b'E', "Действие рядом"),
    (b'X', "Забрать постройку"),
    (b'Q', "Импульс"),
    (b'F', "Ракета"),
    (b'G', "Перекличка"),
    (b'T', "Чат с друзьями"),
    (b'I', "Рюкзак"),
    (b'J', "Журнал"),
    (b'K', "Навыки котика"),
    (b'P', "Подарок рассвета"),
];
const LEAD: &str = "Нажми на клавишу действия, потом — новую. Esc — передумать.";
/// На телефоне код отправляют через «Поделиться», на компьютере он ложится в буфер обмена.
const ANDROID: bool = cfg!(target_os = "android");
const SHARE: &str = if ANDROID {
    "Отправить код"
} else {
    "Скопировать код"
};

#[derive(Clone, Copy, Debug, Default, PartialEq)]
enum Page {
    #[default]
    Menu,
    Exit,
    Paid,
    Purse,
    Result,
    Close,
    Settings,
    /// Справка. На телефоне она в два листа.
    Help(usize),
    Keys,
    /// Навыки за рыбки. На телефоне они в два листа.
    Skills(usize),
    /// Подарок рассвета.
    Gift,
    /// Котик вернулся: что выросло без него.
    Home,
    /// Кто играет и как позвать ещё.
    Friends,
    /// Кто играет на сервере и с кем делить хозяйство, по столько-то на листе.
    Cats(usize),
    /// Код для друга из другого дома, и как взрослому открыть порт самому.
    Far,
    Manual,
    /// «Прежде чем играть по сети»: перед первым «Позвать друзей» и перед первым рейсом в гости.
    Rules,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Button {
    Resume,
    Save,
    SaveAs,
    Return,
    PlayMap,
    Turn(Page),
    Journal,
    Leave,
    ConfirmExit,
    /// Начать главу кампании заново.
    Restart,
    Invite,
    Part,
    /// Правила прочитаны.
    Agree,
    /// Позвать друзей на перекличку и сказать им что-нибудь.
    Call,
    Talk,
    /// Делить ли хозяйство с котиком этого номера.
    Farm {
        with: i64,
        shares: bool,
    },
    /// Скрыть рисунок котика этого номера или вернуть его.
    Drawing(i64),
    /// Спросить роутер ещё раз, вставить внешний адрес дома и отправить код.
    Door,
    Paste,
    Share,
    Quit,
    Sound,
    /// Читать ли историю вслух.
    Aloud,
    /// Вздрагивать ли телефону от стука снизу.
    Buzz,
    /// Звучит ли музыка имён.
    Music,
    Fatigue,
    Marks,
    Calm,
    /// Показывать ли, что вышили другие котики.
    Drawings,
    /// Чат по сети: всё, только фразы или ничего.
    Chat,
    Steps,
    /// Что листает колесо мыши: вещи или приближение.
    Wheel,
    /// Отчёт о проблеме — в буфер обмена.
    Report,
    /// Ответ, звать ли уведомлением.
    Ring(bool),
    /// Клавиша действия из [`ACTIONS`].
    Key(usize),
    /// Все клавиши — как было.
    Usual,
    Learn(Skill),
    Take(Perk),
    /// Карточка, на которую только смотрят.
    Nothing,
}

#[derive(Default)]
pub(in crate::scene) struct Pause {
    page: Page,
    pub(in crate::scene) save_as: Option<crate::scene::name::Name>,
    /// Страницу открыли прямо из мира, и «Назад» ведёт туда же, а не в меню.
    direct: bool,
    /// Столько секунд страница, которая открылась сама, не слушает нажатий: они были игре.
    guard: f64,
    /// Действие, для которого ждём новую клавишу.
    waits: Option<usize>,
    /// Уже нажимали «Начать главу заново»: со второго раза она и правда начнётся.
    sure: bool,
    /// Ответ на последнее нажатие и хорош ли он. Он встаёт на место строки под названием.
    told: (String, bool),
    /// Ещё столько секунд сама кнопка «Сохранить» говорит, что всё записано.
    kept: f64,
    /// Что вырастет, если уйти сейчас, и что выросло, пока котика не было.
    promise: String,
    news: Vec<News>,
    /// Вопрос под новостями: звать ли игрока уведомлением.
    question: Option<String>,
}

/// Размеры под мышь и под палец.
struct Sizes {
    big: i32,
    /// Кнопка и просвет между ними.
    wide: i32,
    tall: i32,
    gap: i32,
    /// Высота карточки навыка или подарка.
    card: i32,
    /// Букв в столбцах справки, просвет между ними и между строками.
    letters: [usize; 2],
    space: (i32, i32),
}

static DESK: Sizes = Sizes {
    big: 1,
    wide: 220,
    tall: 26,
    gap: 6,
    card: 46,
    letters: [20, 45],
    space: (14, 0),
};

static THUMBS: Sizes = Sizes {
    big: 2,
    wide: 360,
    tall: 46,
    gap: 12,
    card: 50,
    letters: [18, 34],
    space: (8, 5),
};

/// Столько секунд на кнопке видно, что мир записан.
const KEPT: f64 = 2.5;
/// Что нажимать, в справке.
const CAP: u32 = 0x8fd8ff;
/// Поля окна: сбоку и снизу, а сверху ещё и название.
const SIDE: i32 = 14;
/// Строка экрана «Клавиши» и сама клавиша.
const KEY_ROW: i32 = 25;
const KEY: (i32, i32) = (64, 20);

/// Страница, разложенная по кадру.
#[derive(Default)]
struct Sheet {
    frame: Option<Area>,
    title: &'static str,
    /// Строка под названием.
    lead: String,
    buttons: Vec<(Button, Area, String)>,
    /// Надписи: где, что и клавиша ли это.
    words: Vec<((i32, i32), String, bool)>,
    /// Код для друга, самыми крупными буквами.
    code: Option<(Area, i32, String)>,
    cards: Vec<(Area, Card)>,
    /// Строки посередине окна.
    notes: Vec<(Area, String)>,
    /// Листок рядом с окном и его строки.
    aside: Option<(Area, Vec<String>)>,
    /// Новости: где строка, её значок, какими буквами она написана и сами слова.
    news: Vec<(Area, Item, i32, Vec<String>)>,
    /// Вопрос под ними и пояснение к нему: где, какими буквами и сами слова.
    asks: Vec<(Area, i32, Vec<String>)>,
    /// Котики в игре. Строк под названием там несколько, и ответ на нажатие встаёт на их место.
    cats: Vec<cats::Row>,
    speech: Vec<(Area, String)>,
}

/// Просьба запомнить настройку: все они в разделе `access`.
fn set(key: &'static str, value: Variant) -> Option<Wish> {
    Some(Wish::Set("access", key, value))
}

impl Sizes {
    fn line(&self) -> i32 {
        7 * self.big + 4
    }

    /// Начало содержимого от верха окна: над ним название и строка под ним.
    fn head(&self) -> i32 {
        12 + 7 * (self.big + 1) + 8 + self.line() + 6
    }
}

impl Scene {
    pub fn is_paused(&self) -> bool {
        self.pause.is_some()
    }

    pub(crate) fn confirming_exit(&self) -> bool {
        self.pause.as_ref().is_some_and(|pause| {
            matches!(
                pause.page,
                Page::Exit | Page::Paid | Page::Purse | Page::Result | Page::Close
            )
        })
    }

    pub(crate) fn waiting_for_purse(&self) -> bool {
        self.pause
            .as_ref()
            .is_some_and(|pause| matches!(pause.page, Page::Purse | Page::Result))
    }

    pub(crate) fn ask_about_purse(&mut self, pending_pass: bool) {
        self.open_pause();
        self.turn_pause(if pending_pass {
            Page::Result
        } else {
            Page::Purse
        });
    }

    pub(crate) fn confirm_close(&mut self) {
        self.open_pause();
        self.turn_pause(Page::Close);
    }

    pub(crate) fn closing_window(&self) -> bool {
        self.pause
            .as_ref()
            .is_some_and(|pause| pause.page == Page::Close)
    }

    pub(crate) fn ask_before_leaving(&mut self, paid: bool) -> bool {
        if self.is_shared() || self.is_story_over() || self.world.is_over() {
            return false;
        }
        let resting = self.world.hero.is_dead();
        if !resting && !self.world.is_story() {
            return false;
        }
        self.turn_pause(if resting && paid {
            Page::Paid
        } else {
            Page::Exit
        });
        true
    }

    /// Поставить мир на паузу. Другие окна закрываются.
    pub fn open_pause(&mut self) {
        if self.is_paused() {
            return;
        }
        self.end_touch();
        self.close_window();
        if let Some(start) = &mut self.map_start {
            start.available = start.workshop.is_file();
        }
        // С друзьями мир без хозяина не растёт: он закрывается вместе с игрой.
        let promise = if self.party.is_none() && !self.world.is_over() {
            self.world.away_promise()
        } else {
            String::new()
        };
        self.pause = Some(Pause {
            promise,
            ..Pause::default()
        });
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.lead_pause();
        }
    }

    /// Правила игры по сети прямо из мира: в гости без них не летают.
    pub(super) fn open_rules(&mut self) {
        self.open_pause();
        if let Some(pause) = &mut self.pause {
            pause.direct = true;
        }
        self.turn_pause(Page::Rules);
    }

    /// «Назад»: со страницы — в меню, из меню — играть дальше.
    pub(super) fn turn_back(&mut self) {
        if self.waiting_for_purse() && self.farewell().is_some() {
            return;
        }
        let Some(pause) = &mut self.pause else {
            return;
        };
        if pause.waits.take().is_some() || std::mem::take(&mut pause.sure) {
            pause.told = Default::default();
            return;
        }
        match pause.page {
            Page::Menu => self.resume(),
            _ if pause.direct => self.resume(),
            Page::Keys => self.turn_pause(Page::Help(0)),
            Page::Far => self.turn_pause(Page::Friends),
            Page::Manual => self.turn_pause(Page::Far),
            _ => self.turn_pause(Page::Menu),
        }
    }

    /// Играть дальше, что бы ни было открыто.
    pub fn resume(&mut self) {
        if self.waiting_for_purse() && self.farewell().is_some() {
            return;
        }
        self.pause = None;
        self.close_window();
    }

    fn turn_pause(&mut self, page: Page) {
        let old = self.pause.take().unwrap_or_default();
        self.see_gift(page);
        self.pause = Some(Pause {
            page,
            direct: old.direct,
            promise: old.promise,
            ..Pause::default()
        });
        if self.window.steered {
            self.lead_pause();
        }
    }

    /// Поставить рамку на первую кнопку страницы. Ники друзей — не кнопки.
    fn lead_pause(&mut self) {
        let mut buttons = self.pause_sheet().buttons.into_iter();
        let first = buttons.find(|(button, ..)| *button != Button::Nothing);
        if let Some((_, area, _)) = first {
            self.point_to(area);
        }
    }

    /// Рамка на шаг. Из меню она никуда не уходит.
    pub(super) fn steer_pause(&mut self, way: (i32, i32)) {
        let at = self.cursor();
        let mut places = self.pause_sheet().buttons;
        places.retain(|(button, ..)| *button != Button::Nothing);
        let places = places.into_iter().map(|(_, area, _)| (area, area));
        let places: Vec<_> = places.collect();
        let now = places.iter().find(|(area, _)| area.holds(at));
        match now.filter(|_| self.window.steered) {
            None => self.lead_pause(),
            Some(&(from, _)) => {
                if let Some((area, _)) = nearest(from, way, places) {
                    self.point_to(area);
                }
            }
        }
    }

    /// Где в паузе кнопка с этими словами, точка обычного кадра.
    #[cfg(test)]
    pub(in crate::scene) fn pause_button(&self, words: &str) -> (i32, i32) {
        let buttons = self.pause_sheet().buttons;
        let button = buttons.iter().find(|(.., label)| label == words);
        button.expect("такая кнопка есть").1.middle()
    }

    /// Живая кнопка под пальцем.
    pub(super) fn pause_under(&self) -> Option<press::Button> {
        let buttons = self.pause_sheet().buttons.into_iter();
        let buttons = buttons.filter(|(button, ..)| *button != Button::Nothing);
        press::button_at(
            self.cursor(),
            buttons.map(|(button, area, _)| (button, area)),
        )
    }

    /// Нажали мышью, пальцем или рамкой.
    pub(super) fn press_pause(&mut self) -> Option<Wish> {
        let at = self.cursor();
        let buttons = self.pause_sheet().buttons;
        let button = buttons.into_iter().find(|(_, area, _)| area.holds(at))?.0;
        if button == Button::Nothing || self.pause.as_ref()?.guard > 0. {
            return None;
        }
        self.chirp(1.2);
        let names = self.actions();
        let chapter = self.world.mission.as_ref().map(|mission| mission.chapter);
        let pause = self.pause.as_mut()?;
        let is_direct = pause.direct;
        let is_sure = std::mem::replace(&mut pause.sure, button == Button::Restart);
        pause.waits = match button {
            Button::Key(i) if pause.waits != Some(i) => Some(i),
            _ => None,
        };
        pause.told = match button {
            Button::Key(i) if pause.waits.is_some() => {
                let words = format!(
                    "Нажми новую клавишу для «{}». Esc — передумать.",
                    names[i].1
                );
                (words, true)
            }
            Button::Usual => ("Все клавиши — как было.".into(), true),
            Button::Restart => ("Всё начнётся сначала. Точно? Нажми ещё раз".into(), false),
            _ => (String::new(), true),
        };
        match button {
            Button::Resume => self.resume(),
            Button::Turn(page) => {
                self.turn_pause(page);
                let far = self.party.as_ref().map(|party| party.far);
                if page == Page::Far && far == Some(Far::Hidden) {
                    return Some(Wish::Door);
                }
            }
            Button::Door => return Some(Wish::Door),
            Button::Paste => return Some(Wish::Paste),
            Button::Share => return self.share_code(),
            Button::Journal => self.open_journal(),
            Button::Leave => return Some(Wish::Leave),
            Button::ConfirmExit => return Some(Wish::ConfirmExit),
            Button::Restart if is_sure => return chapter.map(Wish::Restart),
            Button::Invite if !self.knows_rules => self.turn_pause(Page::Rules),
            Button::Agree if is_direct => return Some(Wish::Learn),
            Button::Invite | Button::Agree => return Some(Wish::Invite),
            Button::Talk => self.open_chat(),
            Button::Part => return Some(Wish::Part),
            Button::Call => {
                self.resume(); // Огоньки видно только в мире.
                self.call_friends();
            }
            Button::Farm { with, shares } => self.ask(Command::ShareFarm { with, shares }),
            Button::Drawing(uid) => return Some(self.turn_eye(uid)),
            Button::PlayMap => return Some(Wish::PlayMap),
            Button::Return => return Some(Wish::Return),
            Button::Save => return Some(Wish::Save),
            Button::SaveAs => {
                if self.world.hero.is_dead() {
                    self.warn("Котик отдыхает");
                } else {
                    let title = &self.world.title;
                    pause.save_as = Some(crate::scene::name::Name::world(title, self.lang));
                }
            }
            Button::Quit => return Some(Wish::Quit),
            Button::Sound => {
                let next = self.sound.checked_sub(1).unwrap_or(3);
                return set("sound", Variant::Int(next.into()));
            }
            Button::Aloud => return set("aloud", Variant::Bool(!self.reads_aloud)),
            Button::Buzz => return set("vibration", Variant::Bool(!self.vibrates)),
            Button::Music => return set("music", Variant::Bool(!self.is_musical)),
            Button::Fatigue => {
                let tires = !self.world.tires;
                return set("fatigue", Variant::Bool(tires));
            }
            Button::Marks => {
                let marks = !self.color_marks;
                return set("color_marks", Variant::Bool(marks));
            }
            Button::Calm => return set("less_glitch", Variant::Bool(!self.less_glitch)),
            Button::Drawings => return set("patterns", Variant::Bool(!self.shows_drawings)),
            Button::Chat => {
                // От полного к пустому и снова по кругу.
                let less = (self.chat as usize).checked_sub(1);
                let next = less.map_or(Mode::Text, |less| Mode::ALL[less]);
                return set("chat", next.key().into());
            }
            Button::Steps => {
                let steps = !self.world.traits.auto_step;
                return set("auto_step", Variant::Bool(steps));
            }
            Button::Wheel => return set("wheel_zoom", Variant::Bool(!self.zoom.by_wheel)),
            Button::Usual => return set("keys", Keymap::default().save()),
            Button::Report => return Some(Wish::Report),
            Button::Ring(on) => {
                self.resume();
                return Some(Wish::Call(on));
            }
            Button::Learn(skill) => return self.learn(skill),
            Button::Take(perk) => self.ask(Command::TakeGift(perk)),
            Button::Key(_) | Button::Restart | Button::Nothing => (),
        }
        None
    }

    /// Действия и их названия. Друзей в мастерской не бывает, и на клавише чата у неё часы.
    fn actions(&self) -> [(u8, &'static str); ACTIONS.len()] {
        let is_workshop = self.world.is_workshop();
        ACTIONS.map(|(usual, name)| match usual {
            b'T' if is_workshop => (usual, "Часы мастерской"),
            _ => (usual, name),
        })
    }

    /// Мир под меню стоит, а время идёт: страница, которая открылась сама, скоро станет слушаться.
    pub(in crate::scene) fn wait_pause(&mut self) {
        if let Some(pause) = &mut self.pause {
            pause.guard -= STEP;
            pause.kept -= STEP;
        }
    }

    /// Мир только что записан, и об этом говорит сама кнопка: палец закрывает её, а не строку под названием.
    fn is_kept(&self) -> bool {
        self.pause.as_ref().is_some_and(|pause| pause.kept > 0.)
    }

    /// Ждёт ли экран «Клавиши» новую клавишу.
    pub fn waits_key(&self) -> bool {
        let pause = self.pause.as_ref();
        pause.is_some_and(|pause| pause.waits.is_some())
    }

    /// Новая клавиша для действия, которое ждёт (`PauseMenu.take_key`).
    pub fn take_key(&mut self, key: u8) -> Option<Wish> {
        const ESC: u8 = 0x1b;
        let (names, lang) = (self.actions(), self.lang);
        let pause = self.pause.as_mut()?;
        let (usual, name) = names[pause.waits.take()?];
        pause.told = Default::default();
        if key == ESC {
            return None;
        }
        if !is_free(key) {
            let words = "Эту клавишу занять нельзя: на ней пауза, окна или хотбар";
            pause.told = (words.into(), false);
            return None;
        }
        let mut keys = self.keys;
        let other = keys.assign(usual, key);
        let place = |usual: u8| lang.text(keys::name(keys.physical(usual)));
        let other = names.iter().find(|(usual, _)| Some(*usual) == other);
        let name = lang.text(name);
        let words = match other {
            Some(&(moved, whose)) => {
                let (now, then, whose) = (place(usual), place(moved), lang.text(whose));
                let swap = "«{name}» — {now}, а «{whose}» теперь — {then}.";
                let slots = [
                    ("name", name),
                    ("now", now),
                    ("whose", whose),
                    ("then", then),
                ];
                lang.fill(swap, &slots)
            }
            None => lang.fill(
                "«{name}» — {key}.",
                &[("name", name), ("key", place(usual))],
            ),
        };
        pause.told = (words, true);
        set("keys", keys.save())
    }

    /// Лёг ли код в буфер обмена.
    pub(crate) fn shared(&mut self, done: bool) {
        self.card_shared(done);
        self.scheme_shared(done);
        if let Some(pause) = &mut self.pause {
            let words = if done {
                "Скопировано. Вставь это в письмо другу"
            } else {
                "Не скопировалось. Нажми ещё раз"
            };
            pause.told = (words.into(), done);
        }
    }

    /// Лёг ли отчёт о проблеме в буфер обмена.
    pub(crate) fn reported(&mut self, done: bool) {
        if let Some(pause) = &mut self.pause {
            let words = if done {
                "Отчёт скопирован: вставь его в письмо или чат"
            } else {
                "Не скопировалось. Нажми ещё раз"
            };
            pause.told = (words.into(), done);
        }
    }

    /// Что происходит в мире — для отчёта о проблеме. Без ника и названия мира.
    pub(crate) fn problem_lines(&self) -> Vec<String> {
        let world = &self.world;
        let mode = if world.is_workshop() {
            "мастерская".to_owned()
        } else if let Some(mission) = &world.mission {
            format!("глава {:?}, этап {}", mission.chapter, mission.stage)
        } else {
            "свободная игра".to_owned()
        };
        let company = match &self.party {
            None => "один".to_owned(),
            Some(_) if self.is_visiting() => "в гостях".to_owned(),
            Some(_) => format!("хозяин, друзей {}", self.friend_nicks().count()),
        };
        let clock = &world.clock;
        let hero = &world.hero;
        let mut lines = vec![
            format!(
                "Мир: {mode}, край {:?}, сид {}, день {}, время суток {:.2}, {company}",
                world.land.biome, world.land.seed, clock.day, clock.time
            ),
            format!(
                "Котик: x {:.0}, y {:.0}, здоровье {:.0} из {:.0}, усталость {:.0}, стук {:?}",
                hero.position.x,
                hero.position.y,
                hero.hp,
                world.traits.max_hp,
                hero.fatigue,
                world.knock.stage
            ),
        ];
        if let Some(shown) = self.party.as_ref().and_then(|party| party.story_greeting) {
            lines.push(format!("Сюжетная сводка: {shown}"));
        }
        // С друзьями в ленте их ники: тогда её не прикладываем.
        let notes = self.notes.notes().iter().filter(|_| self.party.is_none());
        let recent: Vec<_> = notes.rev().take(6).collect();
        let recent = recent.into_iter().rev();
        lines.extend(recent.map(|note| format!("Лента: {}", note.original())));
        lines
    }

    /// Сказать то, что нельзя пропустить: ленту за меню не видно.
    pub fn warn(&mut self, words: &str) {
        match &mut self.pause {
            Some(pause) => {
                pause.told = (words.into(), false);
                pause.kept = 0.;
            }
            None => self.say(words),
        }
    }

    pub(crate) fn saved(&mut self) {
        let hint = self.device == Device::Keys && !self.is_shared() && !self.world().is_story();
        let words = "Игра сохранена";
        match &mut self.pause {
            Some(pause) => {
                pause.told = (words.into(), true);
                pause.kept = KEPT;
            }
            None if hint => self.say("Игра сохранена (F9 — загрузить)"),
            None => self.say(words),
        }
    }

    /// Слушаться настроек игрока.
    pub fn obey(&mut self, profile: &Profile) {
        self.lang = crate::tr::Lang::from_code(&profile.language);
        self.keys = profile.keys;
        self.sound = profile.sound;
        self.aloud.is_on = profile.aloud && profile.sound > 0;
        self.reads_aloud = profile.aloud;
        self.vibrates = profile.vibration;
        if profile.music && !self.is_musical {
            self.music.greet();
        }
        self.is_musical = profile.music;
        self.color_marks = profile.color_marks;
        if profile.less_glitch && !self.less_glitch {
            self.shake = 0.;
            self.stop_glitch();
        }
        self.less_glitch = profile.less_glitch;
        self.sparks.dim = profile.less_glitch;
        self.obey_zoom(profile);
        self.sewn = profile.sewn();
        self.shows_drawings = profile.drawings;
        self.hidden.clone_from(&profile.hidden);
        self.cards.clone_from(&profile.cards);
        self.solved = profile.solved;
        self.own_schemes.clone_from(&profile.schemes);
        (self.chat, self.knows_rules) = (profile.chat, profile.knows_rules);
        self.unheard.clone_from(&profile.muted);
        self.own_grove.clone_from(&profile.grove);
        self.own_grove_home = profile.grove_home;
        self.own_tale = profile.tale;
        self.hurts.best = profile.jump_best;
        self.lived_best = profile.one_life_best;
        // Общий мир живёт по правилам хозяина, и менять его можно только ходами. Мир из сети открывают раньше, чем
        // экран узнаёт, с кем играет: спрашиваем и сам мир.
        if self.party.is_none() && !self.world.is_open_to_friends() {
            self.world.tires = profile.fatigue;
            self.world.traits.auto_step = profile.auto_step;
        }
    }

    // ---------------------------------------------------------------- РАСКЛАДКА

    /// Слова паузы на языке игрока. Чего нет в словаре — по-русски, как было.
    pub(in crate::scene) fn in_lang(&self, words: &str) -> String {
        self.translated(words).unwrap_or_else(|| words.into())
    }

    /// Страница на языке игрока: название, строка под ним и кнопки. Длинные строки переводят раньше,
    /// до переноса. Ник друга — не слово игры.
    fn pause_sheet(&self) -> Sheet {
        let mut sheet = self.page_sheet();
        sheet.title = self.lang.text(sheet.title);
        sheet.lead = self.in_lang(&sheet.lead);
        for (button, _, words) in &mut sheet.buttons {
            if *button != Button::Nothing {
                *words = self.in_lang(words);
            }
        }
        sheet
    }

    fn page_sheet(&self) -> Sheet {
        let Some(pause) = &self.pause else {
            return Sheet::default();
        };
        match pause.page {
            Page::Menu => self.lay_menu(),
            Page::Close => self.stack(
                "Ошибка записи",
                "Без записи последние изменения пропадут",
                vec![
                    (Button::Turn(Page::Menu), "Назад".into()),
                    (Button::Quit, "Повторить запись".into()),
                    (Button::ConfirmExit, "Выйти без записи".into()),
                ],
                None,
            ),
            Page::Purse | Page::Result => self.stack(
                if pause.page == Page::Result {
                    "Итог не записан"
                } else {
                    "Рыбки не записаны"
                },
                if pause.page == Page::Result {
                    "Звёзды и рыбки могут пропасть"
                } else {
                    "Без записи новые рыбки пропадут"
                },
                vec![
                    (Button::Leave, "Повторить запись".into()),
                    (Button::ConfirmExit, "Выйти без записи".into()),
                ],
                None,
            ),
            Page::Exit | Page::Paid => {
                let (title, lead, leave) = if pause.page == Page::Paid {
                    (
                        "Сохранить и выйти?",
                        "Котик проснётся. Покупки останутся",
                        "Сохранить и выйти",
                    )
                } else if self.world.hero.is_dead() {
                    (
                        "Выйти в меню?",
                        "Котик отдыхает. Игра не сохранится",
                        "Выйти без сохранения",
                    )
                } else {
                    (
                        "Выйти из главы?",
                        "Путевой журнал запомнит твой путь",
                        "Выйти в меню",
                    )
                };
                self.stack(
                    title,
                    lead,
                    vec![
                        (Button::Turn(Page::Menu), "Назад".into()),
                        (Button::ConfirmExit, leave.into()),
                    ],
                    None,
                )
            }
            Page::Settings => self.lay_settings(),
            Page::Help(sheet) => self.lay_help(sheet),
            Page::Keys => self.lay_keys(pause),
            Page::Skills(sheet) => self.lay_skills(sheet),
            Page::Gift => self.lay_gift(),
            Page::Home => self.lay_home(&pause.news, pause.question.as_deref()),
            Page::Friends => self.lay_friends(),
            Page::Cats(leaf) => self.lay_cats(leaf),
            Page::Far => self.lay_far(),
            Page::Manual => self.lay_manual(),
            Page::Rules => self.lay_rules(),
        }
    }

    fn sizes(&self) -> &'static Sizes {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Окно под содержимое посередине кадра, а на телефоне — весь кадр. Ответ — ещё и верх
    /// содержимого.
    fn lay(&self, (wide, tall): (i32, i32)) -> (Area, i32) {
        let head = self.sizes().head();
        let (full, high) = STAGE.size;
        if self.phone {
            let spare = high - head - SIDE - tall;
            return (Area(0, 0, full, high), head + spare.max(0) / 2);
        }
        let (wide, tall) = (wide + 2 * SIDE, head + tall + SIDE);
        let (x, y) = ((full - wide) / 2, (high - tall) / 2);
        (Area(x, y, wide, tall), y + head)
    }

    /// Кнопки столбиком, а с `half` — в два столбца такой ширины. Нечётная первая занимает ряд.
    fn stack(
        &self,
        title: &'static str,
        lead: &str,
        list: Vec<(Button, String)>,
        half: Option<i32>,
    ) -> Sheet {
        let sizes = self.sizes();
        let across = half.unwrap_or(sizes.wide) + sizes.gap;
        let columns = if half.is_some() { 2 } else { 1 };
        let spare = list.len() as i32 % columns;
        let rows = (list.len() as i32 + spare) / columns;
        // Длинный столбик стоит теснее: он не выше кадра.
        let room = STAGE.size.1 - sizes.head() - SIDE + sizes.gap - self.promise_height();
        let down = (sizes.tall + sizes.gap).min(room / rows);
        let full = columns * across - sizes.gap;
        let (frame, top) = self.lay((full, rows * down - sizes.gap));
        let left = (STAGE.size.0 - full) / 2;
        let place = |i: i32| {
            let (at, wide) = match i {
                0 => (0, (1 + spare) * across - sizes.gap),
                _ => (i + spare, across - sizes.gap),
            };
            let (x, y) = (left + at % columns * across, top + at / columns * down);
            Area(x, y, wide, down - sizes.gap)
        };
        let buttons = (0..).zip(list);
        let buttons = buttons.map(|(i, (button, words))| (button, place(i), words));
        Sheet {
            frame: Some(frame),
            title,
            lead: lead.into(),
            buttons: buttons.collect(),
            ..Sheet::default()
        }
    }

    fn lay_menu(&self) -> Sheet {
        let mut list = vec![(Button::Resume, "Продолжить".into())];
        if self.has_gift_page() {
            let waits = self.world.gifts.waits;
            let words = if waits {
                "Подарок рассвета!"
            } else {
                "Подарки рассвета"
            };
            list.push((Button::Turn(Page::Gift), words.into()));
        }
        let is_story = self.world.is_story();
        let is_last = self.world.one_life().is_some();
        let journal = if is_story {
            "Путевой журнал"
        } else {
            "Журнал"
        };
        list.push((Button::Journal, journal.into()));
        list.push((Button::Turn(Page::Help(0)), "Управление".into()));
        list.push((Button::Turn(Page::Settings), "Настройки".into()));
        if self.world.is_workshop() {
            list.push((Button::PlayMap, "Играть на этой карте".into()));
        } else if let Some(fish) = self.world.purse.skill_fish() {
            let words = |name: &str| format!("{name} (рыбок: {fish})");
            let long = words("Навыки котика");
            // Под палец, а в переводе и под мышь, если длинное не влезает, — коротко.
            let fits = text::width(&self.in_lang(&long), 1) < self.sizes().wide - 4;
            let words = if self.phone || !fits {
                words("Навыки")
            } else {
                long
            };
            list.push((Button::Turn(Page::Skills(0)), words));
        }
        let friends = self.friend_nicks().count() + self.world.far_friends.len();
        if self.party.is_some() {
            let (page, words) = if self.world.is_served() && friends == 0 {
                (Page::Cats(0), "Котики в игре: только ты".into())
            } else if self.world.is_served() {
                (Page::Cats(0), format!("Котики в игре: {friends}"))
            } else {
                (Page::Friends, format!("Друзья: {friends}"))
            };
            list.push((Button::Turn(page), words));
        } else if !self.world.is_workshop()
            && self.map_start.is_none()
            && !is_last
            && !self.world.is_letter()
        {
            list.push((Button::Invite, "Позвать друзей".into()));
        }
        if is_story && self.party.is_none() {
            let label = if self.pause.as_ref().is_some_and(|p| p.sure) {
                "Точно?"
            } else if self.world.is_letter() {
                "Начать письмо заново"
            } else {
                "Начать главу заново"
            };
            list.push((Button::Restart, label.into()));
        } else if !self.is_visiting() && !self.is_story_over() && !self.world.is_over() {
            let words = if self.is_kept() {
                "Сохранено ✓"
            } else {
                "Сохранить"
            };
            list.push((Button::Save, words.into()));
            if self.phone && self.keeps_copies() {
                list.push((Button::SaveAs, "Сохранить как...".into()));
            }
        }
        let start = self.map_start.as_ref().filter(|start| start.available);
        if start.is_some() {
            list.push((Button::Return, "В мастерскую".into()));
        }
        list.push((Button::Leave, "В меню".into()));
        if !self.phone {
            list.push((Button::Quit, "Выход из игры".into()));
        }
        let half = self.phone.then_some(300);
        let lead = if start.is_some_and(|s| s.trial) {
            "При возврате проба исчезнет. Сохрани её"
        } else if start.is_some() {
            "Мир останется в твоих сохранениях"
        } else if self.world.is_workshop() {
            "Обычная игра начнётся на копии карты"
        } else if self.party.is_some() && friends > 0 {
            "Друзья играют, и мир не ждёт"
        } else if self.party.is_some() {
            "Мир общий и на паузе не стоит"
        } else if is_story && !self.is_story_over() {
            "Путевой журнал запомнит это место"
        } else if self.world.is_over() {
            "Этот мир закончился"
        } else if is_last {
            "Одна жизнь. Береги котика!"
        } else {
            "Мир ждёт тебя"
        };
        let mut sheet = self.stack("Пауза", lead, list, half);
        // Как в PauseMenu: обе записи в одной строке, чтобы «В меню»
        // не съезжало за нижний край. На телефоне сохраняем крупные кнопки.
        if !self.phone && self.keeps_copies() {
            if let Some(i) = sheet.buttons.iter().position(|b| b.0 == Button::Save) {
                let Area(x, y, w, h) = sheet.buttons[i].1;
                let gap = self.sizes().gap;
                let half = (w - gap) / 2;
                sheet.buttons[i].1 = Area(x, y, half, h);
                let right = Area(x + half + gap, y, w - half - gap, h);
                sheet
                    .buttons
                    .insert(i + 1, (Button::SaveAs, right, "Сохранить как...".into()));
            }
        }
        self.pin_promise(&mut sheet);
        sheet
    }

    /// Записывают ли этот мир и под другим названием. Копия мира с одной жизнью стала бы второй жизнью.
    fn keeps_copies(&self) -> bool {
        !self.world.is_story() && !self.is_shared() && self.world.one_life().is_none()
    }

    /// Кто играет, как найти этот мир и как его закрыть.
    fn lay_friends(&self) -> Sheet {
        let nicks = self.friend_nicks();
        let mut list: Vec<_> = nicks.map(|nick| (Button::Nothing, nick.into())).collect();
        let address = self.party.as_ref().map_or("", |party| &party.address);
        let lead = if self.is_visiting() {
            "Мир хранит тот, кто его открыл".into()
        } else if address.is_empty() {
            "Друг увидит твой мир в «Играть вместе»".into()
        } else {
            format!("Адрес этого мира: {address}")
        };
        if self.has_company() {
            list.push((Button::Call, "Перекличка".into()));
        }
        if self.can_chat() {
            list.push((Button::Talk, "Сказать друзьям".into()));
        }
        if !self.is_visiting() {
            list.push((Button::Turn(Page::Far), "Друг в другом доме".into()));
            list.push((Button::Part, "Закрыть мир для друзей".into()));
        }
        list.push((Button::Turn(Page::Menu), "Назад".into()));
        // Когда пришли все, одним столбиком кнопки под палец не встанут.
        let half = (self.phone && list.len() > 5).then_some(300);
        self.stack("Друзья", &lead, list, half)
    }

    /// Код для друга из другого дома. Не вышло — рассказать почему.
    fn lay_far(&self) -> Sheet {
        let far = self.party.as_ref().map_or(Far::Hidden, |party| party.far);
        let words = match far {
            Far::Hidden | Far::Asking => [
                "Просим роутер впускать друзей из интернета.",
                "Это займёт несколько секунд.",
            ],
            Far::Seen(_) => [
                "Отправь код другу. В игре он нажмёт «Играть вместе», потом «Войти по коду».",
                "Давай код только тем, кого знаешь. Закроешь мир — и код перестанет работать.",
            ],
            Far::Shut(Trouble::Silent) => [
                "Роутер не ответил. Пусть мир откроет друг, а ты войдёшь к нему по коду.",
                "Или попроси взрослого включить в роутере UPnP. По мобильной сети, без Wi-Fi, к тебе не войти.",
            ],
            Far::Shut(Trouble::Refused) => [
                "Роутер не впускает друзей. Пусть мир откроет друг, а ты войдёшь к нему по коду.",
                "Или попроси взрослого включить в роутере UPnP.",
            ],
            Far::Shut(Trouble::Shared) => [
                "У твоего дома и соседних один адрес на всех, и снаружи твой мир не видно.",
                "Пусть мир откроет друг, а ты войдёшь к нему по коду. Или попроси взрослого узнать у провайдера про «белый» адрес.",
            ],
        };
        let mut list = vec![(Button::Turn(Page::Friends), "Назад")];
        match far {
            Far::Seen(_) => list.insert(0, (Button::Share, SHARE)),
            // Общий на много домов адрес не поможет и открытый вручную порт.
            Far::Shut(Trouble::Shared) => list.insert(0, (Button::Door, "Ещё раз")),
            Far::Shut(_) => {
                list.insert(0, (Button::Door, "Ещё раз"));
                list.insert(1, (Button::Turn(Page::Manual), "Вручную"));
            }
            Far::Hidden | Far::Asking => {}
        }
        let size = 2 * self.sizes().big + 1;
        let above = if matches!(far, Far::Seen(_)) {
            9 * size + 2 * self.sizes().line()
        } else {
            0
        };
        let (mut sheet, top) = self.lay_text("Друг в другом доме", (300, above), &words, list);
        if let (Far::Seen(invite), Some(frame)) = (far, sheet.frame) {
            let place = Area(frame.0, top, frame.2, above - self.sizes().line());
            sheet.code = Some((place, size, Invite::spell(&invite.code())));
        }
        sheet
    }

    /// Роутер без UPnP: порт открывает взрослый, а игра делает из внешнего адреса код.
    fn lay_manual(&self) -> Sheet {
        let Some(party) = &self.party else {
            return Sheet::default();
        };
        let own = party.address.split(':').next().unwrap_or("");
        let port = format!(
            "Это для взрослых. Откройте в настройках роутера порт {} (UDP) для адреса {own}.",
            party.port
        );
        let words = [
            &port,
            "Узнайте внешний адрес дома, например на 2ip.ru. Скопируйте его и нажмите «Вставить адрес».",
        ];
        let list = vec![
            (Button::Paste, "Вставить адрес"),
            (Button::Turn(Page::Far), "Назад"),
        ];
        self.lay_text("Порт вручную", (300, 0), &words, list).0
    }

    /// Вот что игрок скопировал.
    pub(crate) fn paste(&mut self, text: &str) {
        self.paste_card(text);
        self.paste_scheme(text);
        if self.pause.as_ref().map(|pause| pause.page) != Some(Page::Manual) {
            return;
        }
        match self.name_door(text) {
            Ok(()) => self.turn_pause(Page::Far),
            Err(why) => self.warn(why),
        }
    }

    /// Код вместе со словами, что с ним делать.
    fn share_code(&self) -> Option<Wish> {
        let Far::Seen(invite) = self.party.as_ref()?.far else {
            return None;
        };
        let code = Invite::spell(&invite.code());
        let letter = "Заходи ко мне в «Мур-Глитч»! Код: {code}. В игре нажми «Играть вместе», потом «Войти по коду».";
        Some(Wish::Share(self.lang.fill(letter, &[("code", &code)])))
    }

    /// Напоминание перед первой игрой по сети (ADR-014, слой 3). Те же строки — на «Играть вместе».
    fn lay_rules(&self) -> Sheet {
        let is_direct = self.pause.as_ref().is_some_and(|pause| pause.direct);
        let back = match is_direct {
            true => Button::Resume,
            false => Button::Turn(Page::Menu),
        };
        let list = vec![(Button::Agree, "Понятно"), (back, "Назад")];
        self.lay_text("Прежде чем играть по сети", (460, 0), &RULES, list)
            .0
    }

    /// Абзацы столбиком, а под ними ряд кнопок. На компьютере окно такой ширины. Над абзацами остаётся
    /// `above` точек, и начинаются они там, где сказано во втором ответе.
    fn lay_text(
        &self,
        title: &'static str,
        (wide, above): (i32, i32),
        texts: &[&str],
        list: Vec<(Button, &str)>,
    ) -> (Sheet, i32) {
        let sizes = self.sizes();
        let wide = if self.phone {
            STAGE.size.0 - 2 * SIDE
        } else {
            wide
        };
        let letters = text::fit(wide / sizes.big);
        let texts = texts
            .iter()
            .map(|words| wrap(&self.in_lang(words), letters));
        let texts: Vec<_> = texts.collect();
        let line = sizes.line();
        let count: usize = texts.iter().map(Vec::len).sum();
        let gap = 5 * sizes.big;
        let high = above + count as i32 * line + texts.len() as i32 * gap;
        let (frame, top) = self.lay((wide, high + sizes.gap + sizes.tall));
        let left = frame.0 + (frame.2 - wide) / 2;
        let mut y = top + above;
        let mut words = Vec::new();
        for rows in texts {
            for row in rows {
                words.push(((left, y), row, false));
                y += line;
            }
            y += gap;
        }
        let sheet = Sheet {
            frame: Some(frame),
            title,
            buttons: self.foot(frame, list),
            words,
            ..Sheet::default()
        };
        (sheet, top)
    }

    fn lay_settings(&self) -> Sheet {
        let yes = |on: bool| if on { "да" } else { "нет" };
        let sound = LOUDNESS[usize::from(self.sound.min(3))];
        let alone = self.party.is_none();
        let buzz = format!("Вибрация: {}", yes(self.vibrates));
        let music = format!("Музыка: {}", yes(self.is_musical));
        let mut list = vec![
            (Button::Sound, format!("Звук: {sound}")),
            (Button::Music, music),
        ];
        if alone {
            let words = format!("Усталость и сон: {}", yes(self.world.tires));
            list.push((Button::Fatigue, words));
        }
        list.extend([
            (
                Button::Marks,
                format!("Знаки цвета на лучах: {}", yes(self.color_marks)),
            ),
            (
                Button::Calm,
                format!("Меньше глитча и мерцания: {}", yes(self.less_glitch)),
            ),
            (Button::Chat, format!("Чат: {}", CHATS[self.chat as usize])),
        ]);
        if !alone {
            list.push((Button::Drawings, drawings_words(self.shows_drawings).into()));
        }
        if alone {
            let steps = self.world.traits.auto_step;
            let how = if steps { "сам" } else { "кнопкой" };
            list.push((Button::Steps, format!("Ступеньки: {how}")));
        } else if self.phone {
            list.push((Button::Buzz, buzz.clone()));
        }
        if !self.phone {
            list.push((Button::Wheel, wheel_words(self.zoom.by_wheel).into()));
        }
        list.push((Button::Turn(Page::Menu), "Назад".into()));
        let mut sheet = self.stack("Настройки", "Запоминается сразу", list, None);
        // Своей строке на телефоне места нет: чтение вслух — в одном ряду со звуком, а вибрация — со ступеньками.
        let aloud = format!("Вслух: {}", yes(self.reads_aloud));
        self.share_row(&mut sheet, Button::Sound, (Button::Aloud, aloud));
        if self.phone && alone {
            self.share_row(&mut sheet, Button::Steps, (Button::Buzz, buzz));
        }
        // Отчёт о проблеме — в одном ряду с «Назад»: кнопки под палец не становятся ниже.
        if let Some((_, back, _)) = sheet.buttons.last_mut() {
            let Area(x, y, wide, tall) = *back;
            let gap = self.sizes().gap;
            let half = (wide - gap) / 2;
            *back = Area(x + wide - half, y, half, tall);
            let report = Area(x, y, wide - half - gap, tall);
            let at = sheet.buttons.len() - 1;
            sheet
                .buttons
                .insert(at, (Button::Report, report, "Нашёл ошибку?".into()));
        }
        sheet
    }

    /// Кнопка уступает новой соседке половину своего ряда.
    fn share_row(&self, sheet: &mut Sheet, with: Button, (button, words): (Button, String)) {
        let Some(at) = sheet.buttons.iter().position(|(own, ..)| *own == with) else {
            return;
        };
        let Area(x, y, wide, tall) = sheet.buttons[at].1;
        let gap = self.sizes().gap;
        let half = (wide - gap) / 2;
        sheet.buttons[at].1 = Area(x, y, half, tall);
        let area = Area(x + half + gap, y, wide - half - gap, tall);
        sheet.buttons.insert(at + 1, (button, area, words));
    }

    /// Ряд кнопок внизу окна.
    fn foot(&self, frame: Area, list: Vec<(Button, &str)>) -> Vec<(Button, Area, String)> {
        let sizes = self.sizes();
        let count = list.len() as i32;
        let room = frame.2 - 2 * SIDE + sizes.gap;
        let wide = (room / count - sizes.gap).min(sizes.wide);
        let left = frame.0 + (frame.2 - count * (wide + sizes.gap) + sizes.gap) / 2;
        let y = frame.1 + frame.3 - SIDE - sizes.tall;
        let place = |i: i32| Area(left + i * (wide + sizes.gap), y, wide, sizes.tall);
        let list = (0..).zip(list);
        let list = list.map(|(i, (button, words))| (button, place(i), words.into()));
        list.collect()
    }

    fn lay_help(&self, sheet: usize) -> Sheet {
        let sizes = self.sizes();
        let line = sizes.line();
        let labels = self.labels();
        // Таблица геймпада уже называет его кнопки. Клавиши в переводе узнают по русской строке.
        let label = |words: &str| match (self.device, self.translated(words)) {
            (Device::Keys, Some(shown)) => labels.line_in(self.lang, words, &shown),
            (Device::Keys, None) => labels.line(words),
            (_, shown) => shown.unwrap_or_else(|| words.to_owned()),
        };
        let rows = help::rows(
            self.device,
            (self.world.traits.auto_step, self.zoom.by_wheel),
            self.world.is_workshop(),
            self.is_shared(),
        );
        let rows = rows.map(|(key, what)| {
            let [left, right] = sizes.letters;
            [wrap(&label(key), left), wrap(&label(what), right)]
        });
        let rows: Vec<_> = rows.collect();
        let tall = |row: &[Vec<String>; 2]| row[0].len().max(row[1].len()) as i32 * line;
        // Сколько строк помещается на лист.
        let (aside, gap) = sizes.space;
        let room = STAGE.size.1 - sizes.head() - sizes.gap - sizes.tall - SIDE;
        let mut sheets: Vec<Vec<_>> = vec![Vec::new()];
        let mut used = 0;
        for row in rows {
            let need = tall(&row) + gap;
            if used + need > room {
                sheets.push(Vec::new());
                used = 0;
            }
            used += need;
            sheets.last_mut().unwrap().push(row);
        }
        let count = sheets.len();
        let rows = sheets.swap_remove(sheet % count);

        let width = |letters: usize| letters as i32 * text::width("О", sizes.big);
        let columns = sizes.letters.map(width);
        let lead = self.in_lang(help::lead(self.device));
        let table = columns[0] + aside + columns[1];
        let wide = table.max(text::width(&lead, sizes.big));
        let high: i32 = rows.iter().map(|row| tall(row) + gap).sum();
        let (frame, mut y) = self.lay((wide, high + sizes.gap + sizes.tall));
        if self.phone {
            y = sizes.head();
        }
        let left = frame.0 + (frame.2 - table) / 2;
        let mut words = Vec::new();
        for row in rows {
            let step = tall(&row) + gap;
            let places = [(left, true), (left + columns[0] + aside, false)];
            for ((x, bright), lines) in places.into_iter().zip(row) {
                let lines = (0..).zip(lines);
                words.extend(lines.map(|(i, line_words)| ((x, y + i * line), line_words, bright)));
            }
            y += step;
        }
        let mut list = Vec::new();
        if count > 1 {
            let next = (sheet + 1) % count;
            let words = if next == 0 {
                "К началу"
            } else {
                "Дальше"
            };
            list.push((Button::Turn(Page::Help(next)), words));
        }
        if self.device == Device::Keys {
            list.push((Button::Turn(Page::Keys), "Клавиши"));
        }
        list.push((Button::Turn(Page::Menu), "Назад"));
        Sheet {
            frame: Some(frame),
            title: "Управление",
            lead,
            buttons: self.foot(frame, list),
            words,
            ..Sheet::default()
        }
    }

    /// Экран «Клавиши»: действия в два столбца, у каждого — его клавиша.
    fn lay_keys(&self, pause: &Pause) -> Sheet {
        let sizes = self.sizes();
        // В мастерской нет ни рыбок, ни подарков, а в игре время идёт само.
        let workshop = self.world.is_workshop();
        let works = |key: u8| match key {
            b'K' | b'P' | b'G' => !workshop,
            _ => true,
        };
        let names = self.actions();
        let actions: Vec<_> = (0..names.len()).filter(|&i| works(names[i].0)).collect();
        let half = actions.len().div_ceil(2);
        let column = 220;
        let high = half as i32 * KEY_ROW + sizes.gap + sizes.tall;
        let (frame, top) = self.lay((2 * column + SIDE, high));
        let mut buttons = Vec::new();
        let mut words = Vec::new();
        for (place, i) in actions.into_iter().enumerate() {
            let (usual, name) = names[i];
            let x = frame.0 + SIDE + (place / half) as i32 * (column + SIDE);
            let y = top + (place % half) as i32 * KEY_ROW;
            words.push(((x, y + (KEY.1 - 7) / 2), self.in_lang(name), false));
            let key = if pause.waits == Some(i) {
                "…"
            } else {
                keys::name(self.keys.physical(usual))
            };
            let area = Area(x + column - KEY.0, y, KEY.0, KEY.1);
            buttons.push((Button::Key(i), area, key.into()));
        }
        let list = vec![
            (Button::Usual, "Как было"),
            (Button::Turn(Page::Help(0)), "Назад"),
        ];
        buttons.extend(self.foot(frame, list));
        Sheet {
            frame: Some(frame),
            title: "Клавиши",
            lead: LEAD.into(),
            buttons,
            words,
            ..Sheet::default()
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_pause(&self, canvas: &mut Canvas) {
        let Some(pause) = &self.pause else {
            return;
        };
        let (sheet, sizes) = (self.pause_sheet(), self.sizes());
        let Some(Area(x, y, wide, tall)) = sheet.frame else {
            return;
        };
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let size = sizes.big + 1;
        let title = Area(x, y + 12, wide, 7 * size);
        // Название в переводе бывает длиннее: тогда оно на размер мельче.
        let fits = text::width(sheet.title, size) <= wide - SIDE;
        let title_size = if fits { size } else { sizes.big };
        canvas.centred(title, title_size, sheet.title, TITLE);
        let (told, good) = &pause.told;
        let told = self.in_lang(told);
        let (words, color) = match (told.is_empty(), good) {
            (true, _) => (&sheet.lead, DIM),
            (_, true) => (&told, GOOD),
            (_, false) => (&told, WARN),
        };
        let under = Area(x, y + 12 + 7 * size + 8, wide, 7 * sizes.big);
        // Длинный ответ крупно не влезет.
        let fits = text::width(words, sizes.big) < wide - SIDE;
        if sheet.speech.is_empty() {
            canvas.centred(under, if fits { sizes.big } else { 1 }, words, color);
        }
        for ((x, y), words, bright) in &sheet.words {
            canvas.label(*x, *y, sizes.big, words, if *bright { CAP } else { TEXT });
        }
        if let Some((area, size, code)) = &sheet.code {
            canvas.centred(*area, *size, code, CAP);
        }
        for (button, area, words) in &sheet.buttons {
            self.draw_pause_button(canvas, *button, *area, words);
        }
        for (area, card) in &sheet.cards {
            self.draw_card(canvas, *area, card);
        }
        for (area, words) in &sheet.notes {
            canvas.centred(*area, sizes.big, words, DIM);
        }
        self.draw_home(canvas, &sheet);
        self.draw_cats(canvas, &sheet);
    }

    fn draw_pause_button(&self, canvas: &mut Canvas, button: Button, area: Area, words: &str) {
        let Area(x, y, wide, tall) = area;
        // Перевод бывает длиннее русского: тогда буквы мельче, но в рамке.
        let big = self.sizes().big;
        let size = if text::width(words, big) - big < wide - 4 {
            big
        } else {
            1
        };
        if button == Button::Nothing && !words.is_empty() {
            // Ник друга: рамка обещала бы, что на него можно нажать.
            return canvas.centred(area, size, words, GOOD);
        }
        let waits = self.pause.as_ref().and_then(|pause| pause.waits);
        let waits = matches!(button, Button::Key(i) if waits == Some(i));
        let gift = button == Button::Turn(Page::Gift) && self.world.gifts.waits;
        let hot = button != Button::Nothing && self.is_hot() && area.holds(self.cursor());
        if button == Button::ConfirmExit
            || button == Button::Restart && self.pause.as_ref().is_some_and(|p| p.sure)
        {
            let edge = if hot { crate::title::MINT } else { EDGE };
            crate::title::panel(canvas, (x, y, wide, tall), edge, crate::title::CONFIRM);
        } else if waits {
            crate::title::panel(canvas, (x, y, wide, tall), crate::title::GOLD, 0x5c4419);
        } else {
            crate::title::control(canvas, (x, y, wide, tall), hot);
        }
        let ink = match button {
            _ if gift => cards::GIFT,
            Button::Save if self.is_kept() => GOOD,
            _ => TEXT,
        };
        canvas.centred(area, size, words, ink);
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }
}
