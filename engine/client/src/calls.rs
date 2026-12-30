//! Зов на телефон (docs/adr/0018-farmilka-calls.md, § 2.6). Игру свернули — ставим уведомление о деле, которое кончится
//! без игрока, вернулся — снимаем. Когда и о чём звать, считает ядро (engine/src/calls.rs), а показывает уведомление сам
//! телефон (android/Bell.java). На компьютере зова нет.
use crate::{tr::Lang, worlds, App};
use mur_glitch_core::{
    calls::{hour, Call, Deed, Event, Memory, TEXTS},
    world::{worm::Lack, Homecoming},
};

/// О чём игра просит телефон.
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Errand {
    /// Спросить игрока, можно ли показывать уведомления. Ответ — в [`App::bell_allowed`].
    Ask,
    /// Показать уведомление в эту секунду Unix.
    Ring {
        at: i64,
        /// Название и описание канала: под ними зов виден в настройках телефона.
        channel: [String; 2],
        words: String,
    },
    /// Снять то, что поставлено, и то, что уже висит.
    Hush,
}

pub(crate) struct Calls {
    memory: Memory,
    /// Когда игра в последний раз появилась на экране, секунды Unix. Этот час и есть привычный.
    opened: i64,
    /// Дела мира, из которого вышли в меню.
    left: Vec<Deed>,
    errand: Option<Errand>,
}

/// Слова зова: `{who}` — кто зовёт, `{n}` — сколько рейсов он сходил.
fn texts(event: Event) -> [&'static str; TEXTS] {
    match event {
        Event::Treats => [
            "{who} сходил в {n} {#рейс|рейса|рейсов} и ждёт лакомств.",
            "{who} вернулся из рейсов и проголодался.",
            "Кормушка пуста: {who} ждёт лакомств.",
        ],
        Event::Full => [
            "{who} наполнил ящик доверху и отдыхает.",
            "Ящик полон: {who} привёз всё, что влезло.",
            "{who} ждёт у норы: класть груз больше некуда.",
        ],
        Event::Bloom => [
            "{who} раскрылся.",
            "{who} раскрылся: лепестки готовы.",
            "{who} распустился и светится.",
        ],
    }
}

/// Говорит первое дело, об остальных — сколько их.
fn words(lang: Lang, call: &Call, lead: &Deed) -> String {
    let who = match lead.event {
        Event::Bloom => "Росток света",
        _ => lead.who,
    };
    let trips = lead.trips.to_string();
    let args = [("who", lang.text(who)), ("n", &trips)];
    let mut words = lang.fill(texts(call.event)[call.text], &args);
    let more = call.keys.len() - 1;
    if more > 0 {
        words.push(' ');
        let more = more.to_string();
        words += &lang.fill(
            "И ещё {n} {#дело ждёт|дела ждут|дел ждут}.",
            &[("n", &more)],
        );
    }
    words
}

impl Calls {
    fn open(app: &App) -> Self {
        Self {
            memory: worlds::calls(&app.worlds, app.saves.as_deref()),
            opened: worlds::unix_now(),
            left: Vec::new(),
            errand: None,
        }
    }

    /// Включён ли зов.
    pub fn is_on(&self) -> bool {
        self.memory.is_on
    }
}

impl App {
    /// Этот телефон умеет показывать уведомления.
    pub fn with_calls(mut self) -> Self {
        self.calls = Some(Calls::open(&self));
        self
    }

    /// Что игра просит сделать с уведомлением.
    pub fn asks_bell(&mut self) -> Option<Errand> {
        self.calls.as_mut()?.errand.take()
    }

    /// Включён ли зов. `None` — это устройство звать не умеет.
    pub(crate) fn is_called(&self) -> Option<bool> {
        self.calls.as_ref().map(Calls::is_on)
    }

    /// Игра снова на экране. О том, что успело прозвучать, больше не зовём, остальное снимаем: игрок уже здесь.
    pub fn shown(&mut self) {
        let Some(calls) = &mut self.calls else { return };
        calls.opened = worlds::unix_now();
        if calls.memory.plan.is_some() {
            calls.memory.settle(calls.opened);
            calls.errand = Some(Errand::Hush);
            self.keep_calls();
        }
    }

    /// Игру сворачивают, и мир уже записан: ставим уведомление о делах, которые кончатся без игрока.
    pub(crate) fn plan_call(&mut self) {
        if self.is_called() != Some(true) {
            return;
        }
        let deeds = self.deeds_ahead();
        let Some(calls) = &mut self.calls else { return };
        let deeds = deeds.unwrap_or_else(|| calls.left.clone());
        let at = hour(calls.opened, worlds::unix_now(), self.zone);
        let Some((call, lead)) = calls.memory.plan(at, &deeds) else {
            return;
        };
        let lang = Lang::from_code(&self.profile.language);
        calls.errand = Some(Errand::Ring {
            at,
            channel: ["Зов хозяйства", "Когда твоё дело ждёт тебя"]
                .map(|words| lang.text(words).into()),
            words: words(lang, call, lead),
        });
        self.keep_calls();
    }

    /// Дела открытого мира. `None` — мир не открыт. В гостях звать не о чем: у чужого мира есть хозяин. И мир, где только
    /// погуляли, не записан: без игрока он не живёт. А где кончилась единственная жизнь, дел больше нет.
    fn deeds_ahead(&self) -> Option<Vec<Deed>> {
        let scene = self.scene.as_ref()?;
        let lives = !scene.is_visiting() && !self.first_write && !scene.world().is_over();
        Some(if lives {
            scene.world().deeds_ahead()
        } else {
            Vec::new()
        })
    }

    /// Из мира выходят в меню: о его делах позовём, когда игру свернут. Зов могут включить уже в меню.
    pub(crate) fn leave_deeds(&mut self) {
        if self.calls.is_none() {
            return;
        }
        let deeds = self.deeds_ahead().unwrap_or_default();
        if let Some(calls) = &mut self.calls {
            calls.left = deeds;
        }
    }

    /// Вопрос для карточки «С возвращением!». Задаём его один раз, когда хозяйство впервые встало без игрока.
    pub(crate) fn call_question(&self, home: &Homecoming) -> Option<String> {
        let calls = self.calls.as_ref()?;
        if calls.memory.is_on || calls.memory.is_asked {
            return None;
        }
        let mut worms = home.farm.iter().flat_map(|farm| &farm.worms);
        let stands = |lack| matches!(lack, Some(Lack::Food | Lack::Room));
        if let Some(worm) = worms.find(|worm| worm.trips > 0 && stands(worm.lack)) {
            let name = worm.name;
            return Some(format!("Позвать тебя, когда {name} вернётся из рейсов?"));
        }
        let has_bloomed = home.light.is_some_and(|light| light.opened > 0);
        has_bloomed.then(|| "Позвать тебя, когда раскроется следующий цветок света?".into())
    }

    /// Включить или выключить зов. `false` — выбор не записался.
    pub(crate) fn switch_calls(&mut self, on: bool) -> bool {
        let Some(calls) = &mut self.calls else {
            return false;
        };
        let before = calls.memory.clone();
        calls.memory.switch(on);
        if self.keep_calls() {
            let errand = if on { Errand::Ask } else { Errand::Hush };
            self.calls.as_mut().unwrap().errand = Some(errand);
            return true;
        }
        self.calls.as_mut().unwrap().memory = before;
        false
    }

    /// Разрешил ли игрок показывать уведомления. Без этого звать нечем, и выключатель честно говорит «нет».
    pub fn bell_allowed(&mut self, allowed: bool) {
        if allowed || self.is_called() != Some(true) {
            return;
        }
        self.switch_calls(false);
        self.menu_calls_denied();
        if let Some(scene) = &mut self.scene {
            scene.warn(DENIED);
        }
    }

    fn keep_calls(&self) -> bool {
        let calls = self.calls.as_ref();
        calls.is_some_and(|calls| worlds::keep_calls(&self.worlds, &calls.memory).is_ok())
    }
}

/// Уведомления запрещены.
pub(crate) const DENIED: &str = "Телефон не разрешил уведомления";

#[cfg(test)]
mod tests;
