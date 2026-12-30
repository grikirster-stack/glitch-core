//! Нитка света за лепестки. Вопрос живёт только до конца игры, ответ — во всех мирах.
//! См. Player._thread_press и LightThreads.
use super::{color_of, RAINBOW};
use crate::{
    cat::patch::Stitch,
    catalog::{
        balance::{LIGHT_THREAD_CONFIRM, LIGHT_THREAD_PETALS, LIGHT_THREAD_RAINBOW},
        Item,
    },
    dna::Patch,
    inventory::Inventory,
    sound::{Cue, Sound},
};
use alloc::{format, string::String};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct LightThread(u8);

#[derive(Default)]
pub struct Sewing {
    ask: Option<(LightThread, f64)>,
}

pub struct Answer {
    pub words: String,
    pub fanfare: Option<Cue>,
}

impl Answer {
    fn tell(words: String) -> Self {
        Self {
            words,
            fanfare: None,
        }
    }
}

impl LightThread {
    pub fn from_petal(item: Item) -> Option<Self> {
        let kind = color_of(item);
        (kind != 0).then_some(Self(kind))
    }

    pub fn color(self) -> u8 {
        self.0
    }

    pub fn bit(self) -> u8 {
        1 << (self.0 - 1)
    }

    pub fn price(self) -> u32 {
        if self.0 == RAINBOW {
            LIGHT_THREAD_RAINBOW as u32
        } else {
            LIGHT_THREAD_PETALS as u32
        }
    }

    fn name(self) -> &'static str {
        [
            "",
            "Красная",
            "Зелёная",
            "Жёлтая",
            "Синяя",
            "Пурпурная",
            "Голубая",
            "Белая",
            "Радужная",
        ][usize::from(self.0)]
    }

    fn which(self) -> &'static str {
        [
            "",
            "красную",
            "зелёную",
            "жёлтую",
            "синюю",
            "пурпурную",
            "голубую",
            "белую",
            "радужную",
        ][usize::from(self.0)]
    }

    fn petals(self) -> &'static str {
        [
            "",
            "красных",
            "зелёных",
            "жёлтых",
            "синих",
            "пурпурных",
            "голубых",
            "белых",
            "радужных",
        ][usize::from(self.0)]
    }

    fn colors(self) -> &'static str {
        [
            "",
            "красный и оранжевый",
            "салатовый и зелёный",
            "жёлтый и персиковый",
            "синий",
            "фиолетовый и розовый",
            "бирюзовый и голубой",
            "белый и серый",
            "весь рисунок",
        ][usize::from(self.0)]
    }

    pub(super) fn harvest(self, have: u32) -> String {
        let (which, need) = (self.which(), self.price());
        if have >= need {
            format!(
                "Лепестков хватает на {which} нитку света: возьми их в лапу и поставь, как блок."
            )
        } else {
            format!("На {which} нитку света: {have} из {need} лепестков.")
        }
    }

    pub fn hint(self, owned: u8, have: u32, touch: bool) -> Option<String> {
        let (which, need) = (self.which(), self.price());
        if owned & self.bit() != 0 {
            return None;
        }
        Some(if have < need {
            format!(
                "Нитка света: нужно {need} {} лепестков, у тебя {have}",
                self.petals()
            )
        } else if touch {
            format!("Режим «строить» и тап — вшить {which} нитку света")
        } else {
            format!("ПКМ — вшить {which} нитку света ({need} лепестков)")
        })
    }

    fn already(self) -> String {
        format!(
            "{} нитка света у тебя уже есть — лепестки целы. Вложи их в фонарик-цветок.",
            self.name()
        )
    }

    pub fn ask(self) -> String {
        let need = self.price();
        if self.0 == RAINBOW {
            return format!("Вшить в нашивку радужную нитку света? Уйдут {need} радужных лепестков. С ней весь рисунок светится в темноте и переливается. Повтори — и нитка твоя.");
        }
        format!("Вшить в нашивку {} нитку света? Уйдут {need} {} лепестков. Что вышито такой ниткой ({}), светится в темноте. Повтори — и нитка твоя.", self.which(), self.petals(), self.colors())
    }

    fn granted(self, owned: u8, patch: Option<&Patch>) -> String {
        let head = if self.0 == RAINBOW {
            "Радужная нитка света — твоя! Весь рисунок на нашивке светится в темноте и переливается.".into()
        } else {
            format!(
                "{} нитка света — твоя! В темноте на нашивке светится: {}.",
                self.name(),
                self.colors()
            )
        };
        let tip = match patch.filter(|p| p.iter().any(|&v| v != 0)) {
            None => " Вышей нашивку в ателье (главное меню) — и она засветится.",
            Some(cells) => {
                let stitch = Stitch {
                    cells,
                    light: self.bit(),
                    shine: 0,
                };
                if stitch
                    .runs()
                    .any(|r| r.glow != crate::cat::patch::Glow::None)
                {
                    ""
                } else {
                    " На твоей нашивке таких цветов пока нет — вышей ими в ателье (главное меню)."
                }
            }
        };
        format!("{head} Ниток света: {} из 8.{tip}", owned.count_ones())
    }
}

impl Sewing {
    pub fn question(&self) -> Option<(LightThread, f64)> {
        self.ask
    }

    pub fn expire(&mut self, now: f64) -> Option<LightThread> {
        let (thread, until) = self.ask?;
        if now <= until {
            return None;
        }
        self.ask = None;
        Some(thread)
    }

    /// На узком экране конец вопроса про повторное нажатие может ещё ждать в очереди.
    pub fn repeat_hint(&self, thread: LightThread, have: u32, touch: bool) -> Option<String> {
        let (pending, _) = self.ask?;
        if pending != thread || have < thread.price() {
            return None;
        }
        let again = if touch {
            "Повтори тап"
        } else {
            "Ещё раз ПКМ"
        };
        Some(format!(
            "{again} — вшить {} нитку ({} лепестков)",
            thread.which(),
            thread.price()
        ))
    }

    /// Проверяем цвет и весь рюкзак заново. Запись получает один бит и возвращает
    /// прежнюю маску на диске: та же покупка в другом окне не стоит ещё шесть лепестков.
    pub fn press<E>(
        &mut self,
        bag: &mut Inventory,
        owned: &mut u8,
        patch: Option<&Patch>,
        creative: bool,
        now: f64,
        save: impl FnOnce(u8) -> Result<u8, E>,
    ) -> Result<Option<Answer>, E> {
        let item = bag.selected_stack().item;
        let Some(thread) = LightThread::from_petal(item) else {
            return Ok(None);
        };
        let last = self.ask.take();
        let have = bag.count_of(item);
        let price = thread.price();
        let bit = thread.bit();
        let words = if creative {
            "Нитки света вшивают в настоящей игре: мастерская нашивку не трогает.".into()
        } else if *owned & bit != 0 {
            thread.already()
        } else if have < price {
            format!("На {} нитку света нужно {price} {} лепестков, а у тебя {have}. Лепестки растут на цветке света.", thread.which(), thread.petals())
        } else if !last.is_some_and(|(other, until)| other == thread && now <= until) {
            self.ask = Some((thread, now + LIGHT_THREAD_CONFIRM));
            thread.ask()
        } else {
            let previous = save(bit)?;
            *owned |= previous | bit;
            if previous & bit != 0 {
                thread.already()
            } else {
                // Проверка количества и списание в одном нажатии, без хода мира между ними.
                let paid = bag.remove(item, price);
                debug_assert!(paid);
                return Ok(Some(Answer {
                    words: thread.granted(*owned, patch),
                    fanfare: Some(Cue {
                        sound: Sound::Fanfare,
                        at: None,
                        volume: -8.,
                        pitch: 1.15.into(),
                    }),
                }));
            }
        };
        Ok(Some(Answer::tell(words)))
    }
}
