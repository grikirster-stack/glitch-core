//! Поляна за телескопом. Прогулка принадлежит игроку, подарок — миру.
#[cfg(test)]
mod tests;

use super::{press, Area, Light, Material, Scene, STEP};
use crate::scene::bag::SNAPSHOT;
use crate::{
    render::Canvas,
    screen::{Device, Frame},
    text, title,
};
use mur_glitch_core::{
    canvas::{self, Rect},
    echo::song::{step_of, SYLLABLES},
    knock::CALL,
    math::Vec2,
    seven::LANDS,
    telescope::{
        clearing::{Clearing, Layout},
        meeting::{Action, Meeting},
    },
    world::Command,
};

const LINES: [&str; 7] = [
    "Помнишь стук из-под снега? Тук, тук, ту-у-ук! Я до сих пор так мигаю, когда жду друзей.",
    "Тень снова пришла на чай. Впервые она не стала за мной повторять. Подвинула мне стул!",
    "У меня ещё есть пустая табличка. Теперь я знаю, что на ней написать. «Мы тебя ждали».",
    "Мне сверху всё видно. Когда ты поёшь, у Мурры во сне шевелится одно ухо.",
    "Приложи ухо к земле. Слышишь? Теперь у стука два сердца. Одно из них твоё.",
    "Шестеро моих котят учились зевать. А этот научился у тебя растить целые миры!",
    "Копать больше не надо. Тот, кого мы искали под землёй, сидит у грядки. И лапки все в земле!",
];

pub(super) struct Visit {
    state: Meeting,
    art: Clearing,
}

impl Visit {
    /// Котик уже опустился на поляну.
    pub(super) fn is_there(&self) -> bool {
        self.state.landing <= 0.
    }
}

/// Все зоны в координатах полного кадра, вне вырезов. Рисунок и палец используют одну камеру.
struct Page {
    land: Layout,
    back: Area,
    close: Area,
    panel: Area,
    action: Area,
    prev: Area,
    next: Area,
}
impl Page {
    fn new(frame: Frame, x: f64) -> Self {
        let [l, t, r, b] = frame.insets;
        let (w, h) = (frame.size.0 - l - r, frame.size.1 - t - b);
        let room = Rect::new(l as f32, t as f32, w as f32, h as f32);
        let land = Layout::new(room, x);
        let wide = (w - 8).min(854);
        let tall = ((room.bottom() - land.origin.y) * 0.78).clamp(100., 160.) as i32;
        let panel = Area(l + (w - wide) / 2, t + h - tall, wide, tall);
        let aw = (wide - 120).clamp(44, 262);
        let ax = l + (w - aw) / 2;
        let ay = t + h - 49;
        Self {
            land,
            back: Area(l + 5, t + 4, 44, 44),
            close: Area(l + w - 49, t + 4, 44, 44),
            panel,
            prev: Area(ax - 55, ay, 44, 44),
            action: Area(ax, ay, aw, 44),
            next: Area(ax + aw + 11, ay, 44, 44),
        }
    }
}

impl Scene {
    pub(crate) fn at_meeting(&self) -> bool {
        self.lookout.as_ref().is_some_and(|l| l.meeting.is_some())
    }

    pub(super) fn open_meeting(&mut self) {
        let Some(lookout) = &mut self.lookout else {
            return;
        };
        if lookout.answers.is_none() || lookout.meeting.is_some() || !self.world.can_visit_meeting()
        {
            return;
        }
        let song = &self.world.echo.song;
        lookout.meeting = Some(Visit {
            state: Meeting::new(
                song,
                self.less_glitch,
                self.party.is_some(),
                self.heard.heard_knocks,
            ),
            art: Clearing::new(self.world.home, song, &self.gallery.echo),
        });
        self.cues.push(Meeting::opening_sound());
    }

    pub(super) fn step_meeting(&mut self) {
        let friends: Vec<_> = self
            .near_friends()
            .take(3)
            .map(|f| (f.uid, f.look))
            .collect();
        let visit = self.lookout.as_mut().unwrap().meeting.as_mut().unwrap();
        visit
            .art
            .follow(friends.into_iter(), visit.state.spot, STEP);
        visit.state.tick(
            STEP,
            &self.world.echo.song,
            self.less_glitch,
            &mut self.cues,
        );
        self.heard.heard_knocks |= visit.state.heard;
    }

    pub(super) fn settle_meeting(&mut self) {
        let sewn = *self.own_sewn();
        let lookout = self.lookout.as_mut().unwrap();
        let visit = lookout.meeting.as_ref().unwrap();
        let page = Page::new(self.shape, visit.state.x);
        lookout.sketch.clear();
        visit.art.draw(
            &mut lookout.sketch,
            page.land,
            &visit.state,
            &self.world.echo.song,
            self.look,
            Some(sewn.embroidery()),
            self.less_glitch,
        );
    }

    /// Снимок поляны для альбома: все семеро, роща и котик, точка в точку и без кнопок. `None` — телескоп закрыт.
    pub(in crate::scene) fn meeting_shot(&self) -> Option<Vec<u32>> {
        let visit = self.lookout.as_ref()?.meeting.as_ref()?;
        let (wide, tall) = SNAPSHOT;
        let land = Layout {
            room: Rect::new(0., 0., wide as f32, tall as f32),
            // Чуть левее середины: тогда и крайний справа виден целиком.
            origin: Vec2::new(f64::from(wide / 2 - 4), f64::from(tall * 3 / 4)),
            zoom: 1.,
        };
        let mut sketch = canvas::Canvas::default();
        visit.art.draw(
            &mut sketch,
            land,
            &visit.state,
            &self.world.echo.song,
            self.look,
            Some(self.own_sewn().embroidery()),
            self.less_glitch,
        );
        let mut dots = vec![0; (wide * tall) as usize];
        let mut canvas = Canvas::new(&mut dots, SNAPSHOT);
        canvas.rect(0, 0, wide, tall, title::BACKGROUND);
        let light = &mut self.light.borrow_mut();
        canvas.play(&sketch.list, (0, 0), light, Material::Lit);
        Some(dots.into_iter().map(|dot| dot | 0xff00_0000).collect())
    }

    pub(super) fn turn_meeting(&mut self, side: i32) {
        if let Some(v) = self.lookout.as_mut().and_then(|l| l.meeting.as_mut()) {
            v.state.turn(side, &self.world.echo.song);
        }
    }
    pub(super) fn walk_meeting(&mut self, spot: Option<usize>) {
        if let Some(v) = self.lookout.as_mut().and_then(|l| l.meeting.as_mut()) {
            v.state.walk(spot, &self.world.echo.song);
        }
    }
    pub(in crate::scene) fn confirm_meeting(&mut self) {
        if let Some(mask) = self
            .lookout
            .as_mut()
            .and_then(|l| l.meeting.as_mut())
            .and_then(|v| v.state.act(&self.world.echo.song))
        {
            self.ask(Command::PlantMeetingSeed(mask));
        }
    }
    pub(in crate::scene) fn meeting_seed_result(&mut self) {
        if let Some(v) = self.lookout.as_mut().and_then(|l| l.meeting.as_mut()) {
            v.state.sown(&self.world.echo.song);
        }
    }
    pub(in crate::scene::bag) fn meeting_under(&self) -> Option<press::Button> {
        let state = &self.lookout.as_ref()?.meeting.as_ref()?.state;
        let page = Page::new(self.shape, state.x);
        let buttons = [
            ("назад", page.prev),
            ("дальше", page.next),
            ("дело", page.action),
        ];
        press::button_at(self.pointer, buttons)
    }

    pub(super) fn press_meeting(&mut self) {
        let state = &self
            .lookout
            .as_ref()
            .unwrap()
            .meeting
            .as_ref()
            .unwrap()
            .state;
        let page = Page::new(self.shape, state.x);
        let at = self.pointer;
        if page.back.holds(at) {
            self.fold_answers();
        } else if page.close.holds(at) {
            self.lookout = None;
        } else if page.prev.holds(at) {
            self.turn_meeting(-1);
        } else if page.next.holds(at) {
            self.turn_meeting(1);
        } else if page.action.holds(at) {
            self.confirm_meeting();
        } else if !page.panel.holds(at) {
            if let Some(spot) = page.land.hit(Vec2::new(at.0.into(), at.1.into())) {
                self.walk_meeting(spot);
            }
        }
    }

    fn meeting_words(&self, state: &Meeting) -> (String, &str) {
        let lang = self.lang;
        let song = &self.world.echo.song;
        let (mut title, line) = if state.landing > 0. {
            (
                lang.text("Точка сбора").to_owned(),
                "Вижу рощу! Семь огоньков… Ой, у них хвосты!",
            )
        } else if let Some(seat) = state.spot {
            let (_, author) = self.world.answer_author(seat).unwrap();
            (
                lang.text(author).to_owned(),
                LINES[LANDS[seat] as usize - 1],
            )
        } else if state.chosen.is_none() && song.gift == 0 {
            let mut who = self.world.eighth_names();
            if who.is_empty() {
                who = lang.lower_first(lang.text("Это ты"));
            }
            (lang.fill("Мур, {who}!", &[("who",&who)]), "Это я стучал! Теперь давай встретим кого-нибудь ещё. Выбери у друзей песенку для ростка.")
        } else {
            let line = if song.gift == 0 {
                "Посадим эту песенку? Можно ещё послушать друзей."
            } else if state.knocks == CALL.len() {
                "Тук, тук, ту-у-ук… Ты тоже слышишь? На этот раз стучу не я!"
            } else if state.planted {
                "Смотри, ещё семечко! Оставим его тут. Вдруг кто-то тоже ищет нас?"
            } else if !song.late.is_empty() {
                // Последние места уже называют в самом новом мире.
                match self.party.is_some() {
                    true => "Ваше семечко ждёт гостя. Споём ещё раз?",
                    false => "Твоё семечко ждёт гостя. Споём ещё раз?",
                }
            } else if self.party.is_some() {
                "Ваше семечко ждёт гостя. Споём ещё раз? Вон там, за озером, два места пока без имени."
            } else {
                "Твоё семечко ждёт гостя. Споём ещё раз? Вон там, за озером, два места пока без имени."
            };
            (lang.text("Котёнок").to_owned(), line)
        };
        for (k, i) in song
            .tune(state.mask(song))
            .into_iter()
            .filter_map(step_of)
            .enumerate()
        {
            let note = lang.text(SYLLABLES[i]);
            if k == 0 {
                title.push_str("  ·  ");
                title.push_str(note);
            } else {
                title.push('-');
                title.push_str(&lang.lower_first(note));
            }
        }
        (title, lang.text(line))
    }

    pub(in crate::scene::bag) fn draw_meeting(&self, c: &mut Canvas, light: &mut Light) {
        let lookout = self.lookout.as_ref().unwrap();
        let state = &lookout.meeting.as_ref().unwrap().state;
        let page = Page::new(self.shape, state.x);
        c.rect(
            0,
            0,
            self.shape.size.0,
            self.shape.size.1,
            title::BACKGROUND,
        );
        c.play(&lookout.sketch.list, (0, 0), light, Material::Lit);
        let (head, line) = self.meeting_words(state);
        let Area(l, t, w, h) = page.back;
        let space = Area(l + w + 4, t, page.close.0 - l - w - 8, h);
        let size = if text::width(&head, 2) <= space.2 {
            2
        } else {
            1
        };
        let head = text::wrap(&head, text::fit(space.2 / size));
        let n = head.len().min(3) as i32;
        for (i, row) in head.iter().take(3).enumerate() {
            c.centred(
                Area(
                    space.0,
                    t + (h - n * 9 * size) / 2 + i as i32 * 9 * size,
                    space.2,
                    9 * size,
                ),
                size,
                row,
                title::GOLD,
            );
        }
        self.reply_button(c, page.back, "←", false, self.pointer);
        self.reply_button(c, page.close, "×", false, self.pointer);
        let Area(x, y, w, h) = page.panel;
        title::panel(c, (x, y, w, h), title::BORDER, title::INK);
        let height = page.action.1 - y - 8;
        let mut size = 2;
        let mut rows = text::wrap(line, text::fit((w - 16) / size));
        if rows.len() as i32 * 9 * size > height {
            size = 1;
            rows = text::wrap(line, text::fit(w - 16));
        }
        let first = y + 4 + (height - rows.len() as i32 * 9 * size) / 2;
        for (i, row) in rows.iter().enumerate() {
            c.centred(
                Area(x + 6, first + i as i32 * 9 * size, w - 12, 9 * size),
                size,
                row,
                title::TEXT,
            );
        }
        self.reply_button(c, page.prev, "←", false, self.pointer);
        self.reply_button(c, page.next, "→", false, self.pointer);
        if let Some(action) = state.action(&self.world.echo.song) {
            let key = match action {
                Action::ToBed => "К грядке",
                Action::ToFriends => "К друзьям",
                Action::Plant => "Посадить",
                Action::Duet => "Спеть вместе",
            };
            let mut label = self.lang.text(key).to_owned();
            let button = match self.device {
                Device::Gamepad => Some("A"),
                Device::Keys => Some(self.labels().key("E")),
                Device::Touch => None,
            };
            if let Some(button) = button {
                label.push_str(" [");
                label.push_str(button);
                label.push(']');
            }
            self.reply_button(c, page.action, &label, true, self.pointer);
        }
    }
}
