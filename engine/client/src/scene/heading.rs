//! Заглавие истории посреди экрана (docs/adr/0039-answer-me.md, сорок третий проход): картинка, имя новой части и одна
//! строка под ним. Какие части начались, знает мир ([`GameWorld::story_headings`]), а экран ждёт тихой минуты: окна закрыты,
//! никто не говорит и не стучит. Игру заглавие не останавливает, под пальцем не мешается и уходит само.
#[cfg(test)]
mod tests;

use super::{
    now::{crosses, grow, Area},
    rest::NIGHT,
    Scene, STEP,
};
use crate::{
    render::{blend, Canvas},
    screen::Frame,
    text, title,
};
use mur_glitch_core::{
    canvas,
    hero::SIZE,
    math::Vec2,
    sound::tune::KNOCK,
    world::{GameWorld, Heading, KnockStage},
};
use std::collections::VecDeque;

/// Как часто спрашиваем мир, не началась ли новая часть.
const LOOK: f64 = 0.5;
/// Столько секунд должно быть тихо. А если рядом всю ночь тени — ждём не дольше.
const CALM: f64 = 1.2;
const PATIENCE: f64 = 12.;
/// Картинка опускается на место, имя складывается по буквам в такт трём ударам, под ним проступает строка. Потом всё это
/// читают, и заглавие гаснет.
const DROPS: f64 = 0.35;
const SPELLS: f64 = 2. * KNOCK;
const WORDS: f64 = SPELLS + 0.25;
const LASTS: f64 = 7.5;
const FADES: f64 = 0.5;
/// Точек в клетке картинки и с какой высоты она опускается.
const DOT: i32 = 2;
const FALL: i32 = 8;
/// Просветы: между картинкой, именем и строкой, до соседних плашек и до головы котика.
const GAPS: (i32, i32) = (6, 7);
const ROOM: i32 = 4;
const HEAD: i32 = 6;
/// Ниже часов и плашки «Ночь через 30 с».
const UNDER_CLOCK: i32 = 42;
/// Тень под словами: насколько она темна из 256, на сколько точек выходит за них и за сколько сходит на нет.
const SHADE: i32 = 150;
const SPREAD: (i32, i32) = (40, 7);
/// Как крупно пишут имя и строку. Не влезло — мельче.
const SIZES: [(i32, i32); 4] = [(3, 2), (3, 1), (2, 2), (2, 1)];

/// Где в кадре стоит заглавие.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Plan {
    /// Всё вместе, с местом, откуда опускается картинка.
    area: Area,
    /// Как крупно написаны имя и строка.
    sizes: (i32, i32),
}

struct Shown {
    heading: Heading,
    time: f64,
    plan: Plan,
    /// Для какого кадра его поставили: повернули телефон — место ищут заново.
    frame: Frame,
}

#[derive(Default)]
pub(super) struct Headings {
    /// Какие части уже начались: что было до сих пор, игрок видел. `None` — игру открыли там, где об истории не спрашивают.
    known: Option<Vec<Heading>>,
    /// Новые по порядку: ждут тихой минуты.
    queue: VecDeque<Heading>,
    look: f64,
    /// Сколько секунд тихо и сколько уже ждёт первая из очереди.
    calm: f64,
    waits: f64,
    shown: Option<Shown>,
}

/// Мягкая тень от этой строки кадра и до низа: слова на ней видно и на снегу, и на фоне облаков.
fn shade(canvas: &mut Canvas, top: i32) {
    let (wide, tall) = canvas.size;
    let (side, edge) = SPREAD;
    for y in top..tall {
        let low = (y - top + 1).min(tall - y).min(edge);
        for (x, dot) in (0..).zip(canvas.row(y)) {
            let near = (x + 1).min(wide - x).min(side);
            *dot = 0xff000000 | blend(*dot, NIGHT, SHADE * low * near / (edge * side));
        }
    }
}

impl Headings {
    pub fn new(world: &GameWorld) -> Self {
        let mut known = world.story_headings();
        if world.is_letter() {
            // Вошёл в письмо — сразу видно, чьё оно.
            known = Some(Vec::new());
        }
        if let Some(known) = known
            .as_mut()
            .filter(|_| world.knock.stage == KnockStage::Called)
        {
            // На первый стук ещё не ответили: открыл игру вечером — и снова видно, с чего всё началось.
            known.retain(|&heading| heading != Heading::Knock);
        }
        Self {
            known,
            ..Self::default()
        }
    }

    /// На экране заглавия нет: итоги утра подождут, пока его прочтут.
    pub fn is_away(&self) -> bool {
        self.shown.is_none()
    }
}

impl Scene {
    pub(super) fn step_heading(&mut self) {
        self.heading.look -= STEP;
        if self.heading.look <= 0. {
            self.heading.look = LOOK;
            self.watch_story();
        }
        if self.covers_heading() {
            self.heading.calm = 0.;
            return;
        }
        let frame = self.shape;
        if let Some(shown) = &mut self.heading.shown {
            shown.time += STEP;
            if shown.time < LASTS && shown.frame == frame {
                return;
            }
            let shown = self.heading.shown.take().filter(|it| it.time < LASTS);
            if let Some(Shown { heading, time, .. }) = shown {
                self.show_heading(heading, time);
            }
            return;
        }
        let Some(&heading) = self.heading.queue.front() else {
            return;
        };
        self.heading.waits += STEP;
        let has_foe = self.world.has_foe_near() && self.heading.waits < PATIENCE;
        let is_calm = !has_foe && !self.world.is_listening();
        self.heading.calm = if is_calm {
            self.heading.calm + STEP
        } else {
            0.
        };
        if self.heading.calm >= CALM && self.show_heading(heading, 0.) {
            self.heading.queue.pop_front();
            (self.heading.calm, self.heading.waits) = (0., 0.);
            self.music.knock();
        }
    }

    /// Новые части — в очередь. На звезде и в новом мире о них не спрашивают.
    fn watch_story(&mut self) {
        let Some(mut begun) = self.world.story_headings() else {
            return;
        };
        let Some(known) = &mut self.heading.known else {
            self.heading.known = Some(begun);
            return;
        };
        begun.retain(|heading| !known.contains(heading));
        known.extend(&begun);
        self.heading.queue.extend(begun);
    }

    /// Занят ли экран: под окном, письмом и звёздами полёта заглавия не видно, и время его стоит.
    pub(super) fn covers_heading(&self) -> bool {
        let (world, hero) = (&self.world, &self.world.hero);
        self.has_window()
            || self.paper.is_some()
            || self.respite.is_some()
            || self.reading_recap()
            || self.discovery.opacity() > 0.
            || self.stars_over() > 0.
            || world.voyage.countdown.is_some()
            || world.is_saluting()
            || world.circle().is_some()
            || world.lumin().is_some()
            || hero.nap.is_some()
            || hero.is_dead()
    }

    /// Поставить заглавие на экран. `false` — места пока нет.
    fn show_heading(&mut self, heading: Heading, time: f64) -> bool {
        // Прежнее заглавие самому себе не мешает.
        self.heading.shown = None;
        let plan = self.plan_heading(heading);
        self.heading.shown = plan.map(|plan| Shown {
            heading,
            time,
            plan,
            frame: self.shape,
        });
        plan.is_some()
    }

    fn heading_words(&self, heading: Heading) -> [String; 2] {
        let mut name = self.tell(heading.title());
        if heading.is_over() {
            name.push_str(" ✓");
        }
        [name, self.tell(heading.words())]
    }

    /// Что на экране написано, и сколько секунд: для голоса.
    pub(super) fn heading_told(&self) -> Option<(String, f64)> {
        let shown = self.heading.shown.as_ref()?;
        let [name, words] = [shown.heading.title(), shown.heading.words()].map(|it| self.tell(it));
        Some((format!("{name} {words}"), shown.time))
    }

    /// Куда его поставить: посередине, под часами и над котиком, мимо плашек и кнопок. Чем крупнее буквы, тем лучше.
    fn plan_heading(&self, heading: Heading) -> Option<Plan> {
        let (wide, _) = self.shape.size;
        let [left, top, right, _] = self.shape.insets;
        let (_, hero) = self.onto((0, self.world.hero.position.y.round() as i32));
        let (high, low) = (top + UNDER_CLOCK, hero - SIZE.y as i32 / 2 - HEAD);
        let mut busy = self.panels();
        busy.extend(self.pad_areas());
        let words = self.heading_words(heading);
        let side = DOT * Heading::CELLS;
        SIZES.into_iter().find_map(|(big, small)| {
            let [name, line] = [(&words[0], big), (&words[1], small)]
                .map(|(words, size)| (text::width(words, size) - size + 2, 7 * size + 2));
            let tall = side + GAPS.0 + name.1 + GAPS.1 + line.1;
            let most = name.0.max(line.0).max(side);
            let mut places = (high..=low - tall).step_by(2);
            let y = places.find(|&y| {
                let under = y + side + GAPS.0;
                let blocks = [
                    (y, (side, side)),
                    (under, name),
                    (under + name.1 + GAPS.1, line),
                ];
                blocks.into_iter().all(|(y, (across, tall))| {
                    let area = [(wide - across) / 2, y, across, tall];
                    let fits = area[0] >= left + ROOM && area[0] + across <= wide - right - ROOM;
                    let wider = grow(area, ROOM);
                    fits && !busy.iter().any(|&panel| crosses(wider, panel))
                })
            })?;
            let from = (y - FALL).max(0);
            let across = (most + 2 * SPREAD.0).min(wide);
            Some(Plan {
                area: [
                    (wide - across) / 2,
                    from,
                    across,
                    y + tall + SPREAD.1 - from,
                ],
                sizes: (big, small),
            })
        })
    }

    /// Место, которое занимает заглавие: облачка его обходят.
    pub(super) fn heading_area(&self) -> Option<Area> {
        let shown = self.heading.shown.as_ref()?;
        (!self.covers_heading()).then_some(shown.plan.area)
    }

    pub(super) fn draw_heading(&self, canvas: &mut Canvas) {
        let Some([x, y, wide, tall]) = self.heading_area() else {
            return;
        };
        let Some(Shown {
            heading,
            time,
            plan,
            ..
        }) = &self.heading.shown
        else {
            return;
        };
        let [name, line] = self.heading_words(*heading);
        let share = |from: f64, long: f64| ((time - from) / long).clamp(0., 1.);
        let (big, small) = plan.sizes;
        // «Меньше глитча»: ничего не падает и не бежит, заглавие просто проступает.
        let (fall, spelt) = if self.less_glitch {
            (0, name.chars().count())
        } else {
            let left = (1. - share(0., DROPS)).powi(2);
            let letters = name.chars().count() as f64 * share(0., SPELLS);
            ((f64::from(FALL) * left) as i32, letters.ceil() as usize)
        };
        let fades = share(0., DROPS).min(1. - share(LASTS - FADES, FADES));
        let side = DOT * Heading::CELLS;
        canvas.faded((x, y), (wide, tall), (fades * 256.) as i32, |canvas| {
            let low = tall - SPREAD.1 - 1 - 7 * small;
            let under = low - 2 - GAPS.1 - 7 * big;
            shade(canvas, under - 1 - SPREAD.1);
            let high = under - 1 - GAPS.0 - side - fall;
            let mut sketch = canvas::Canvas::default();
            let corner = Vec2::new(f64::from((wide - side) / 2), f64::from(high));
            heading.draw(&mut sketch, corner, DOT as f32);
            canvas.sketch(&sketch.list);
            let left = |words: &str, size: i32| (wide - text::width(words, size) + size) / 2;
            let start: String = name.chars().take(spelt).collect();
            canvas.edged((left(&name, big), under), big, &start, title::GOLD);
            let at = (left(&line, small), low);
            let shows = (share(WORDS, FADES) * 256.) as i32;
            canvas.faded((0, low - 1), (wide, 7 * small + 2), shows, |canvas| {
                canvas.edged((at.0, 1), small, &line, title::TEXT);
            });
        });
    }
}
