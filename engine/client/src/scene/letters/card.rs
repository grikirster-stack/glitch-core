//! Открытка от соседа (docs/adr/0039-answer-me.md, семьдесят девятый проход). Пока котика не было, сосед из «Нашего мира» построил
//! новое — и зовёт посмотреть. Или строит, а блоков не хватает, — и зовёт помочь. Новость настоящая: её говорит сервер, когда игра
//! [спрашивает](crate::title::visits), кто там играет.
//!
//! Приходит открытка домой, в тихую минуту и только от того, у кого котик уже гостил. Каждую видят один раз, а на доске котолёта
//! новость ждёт, пока на неё не посмотрят своими глазами.
use super::{Paper, Scene, EDGE, STEP};
use crate::{render::Canvas, title};
use mur_glitch_core::{
    letters::{above, Sheet},
    terrain::Biome,
    world::{Bulletin, Sister, WorldId},
};

/// Открытка в рамке: рядом со словами и на своём листке.
pub(super) const BESIDE: (i32, i32) = framed(3);
pub(super) const LARGE: (i32, i32) = framed(5);
/// Столько секунд должно быть тихо.
const CALM: f64 = 1.5;

const fn framed(dot: i32) -> (i32, i32) {
    (title::POSTCARD.0 * dot + 2, title::POSTCARD.1 * dot + 2)
}

/// Открытка, которая ждёт тихой минуты.
#[derive(Default)]
pub(in crate::scene) struct Mailbox {
    card: Option<Sister>,
    calm: f64,
    /// Из какого мира показали открытку и о чём: это запомнит паспорт.
    told: Option<(WorldId, Bulletin)>,
}

pub(super) fn draw(
    canvas: &mut Canvas,
    (x, y): (i32, i32),
    (wide, tall): (i32, i32),
    world: (&str, Biome),
) {
    canvas.rect(x, y, wide, tall, EDGE);
    let dot = (wide - 2) / title::POSTCARD.0;
    title::postcard(canvas, (x + 1, y + 1), dot, Some(world), false);
}

impl Scene {
    /// Приходят ли сюда открытки: котик у себя дома, а прошлую уже прочёл.
    pub(crate) fn awaits_card(&self) -> bool {
        let is_home = self.party.is_none() && self.outing.is_none();
        is_home && self.mailbox.card.is_none() && self.world.visits_worlds()
    }

    /// Открытка от соседа того мира. Покажем её, как только станет тихо.
    pub(crate) fn expect_card(&mut self, from: Sister) {
        (self.mailbox.card, self.mailbox.calm) = (Some(from), 0.);
    }

    /// Какую открытку котик только что увидел.
    pub(crate) fn take_told(&mut self) -> Option<(WorldId, Bulletin)> {
        self.mailbox.told.take()
    }

    pub(in crate::scene) fn step_mailbox(&mut self) {
        if self.mailbox.card.is_none() {
            return;
        }
        self.mailbox.calm = if self.is_quiet() {
            self.mailbox.calm + STEP
        } else {
            0.
        };
        if self.mailbox.calm < CALM {
            return;
        }
        let Some(from) = self.mailbox.card.take() else {
            return;
        };
        let at = above(self.world.hero.position);
        let sheets = self.spread(vec![self.sheet_of(&from)], at);
        self.paper = Paper::new(sheets, at, 0);
        self.mailbox.told = Some((from.id, from.news));
        self.chirp(1.2);
    }

    /// Листки, которые сейчас висят и ждут своей очереди.
    #[cfg(test)]
    pub(in crate::scene) fn paper_sheets(&self) -> Vec<Sheet> {
        let paper = self.paper.iter();
        let sheets =
            paper.flat_map(|paper| [&paper.sheet].into_iter().chain(paper.rest.as_slice()));
        sheets.cloned().collect()
    }

    /// Открытка словами и картинкой.
    fn sheet_of(&self, from: &Sister) -> Sheet {
        let Bulletin { thing, lacks } = &from.news;
        let thing = self.lang.shown(thing);
        let words = match lacks {
            Some((item, count)) => {
                let lacks = self.world.catalog.item_name(*item);
                let lacks = format!("{} ×{count}", self.lang.shown(lacks));
                self.lang.fill(
                    "Привет! Я строю «{thing}», а не хватает: {lacks}. Прилетай, поможешь?",
                    &[("thing", &thing), ("lacks", &lacks)],
                )
            }
            None => self.lang.fill(
                "Привет! У меня новая постройка: «{thing}». Прилетай посмотреть!",
                &[("thing", &thing)],
            ),
        };
        let keeper = &from.trade.keeper;
        let sign = (!keeper.is_empty()).then(|| {
            let keeper = self.lang.shown(keeper);
            self.lang
                .fill("Твой сосед {keeper}", &[("keeper", &keeper)])
        });
        let world = self.lang.shown(&from.name);
        Sheet {
            title: self
                .lang
                .fill("Открытка из мира «{world}»", &[("world", &world)]),
            text: [words]
                .into_iter()
                .chain(sign)
                .collect::<Vec<_>>()
                .join(" "),
            card: Some((from.id.as_str().into(), from.biome)),
            ..Sheet::default()
        }
    }
}
