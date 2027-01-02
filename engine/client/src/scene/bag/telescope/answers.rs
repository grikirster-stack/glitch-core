//! Личный разговор в телескопе. Читаем мир, но не двигаем курс, не меняем песни и не шлём игровых команд. Рядом со словами стоит тот, с
//! кем говорят (docs/adr/0039-answer-me.md, семидесятый проход).
#[cfg(test)]
pub(in crate::scene::bag::telescope) mod tests;

use super::{press, Area, Light, Lookout, Material, Scene, TOLD};
use crate::{
    render::Canvas,
    screen::{Device, Frame},
    text, title,
};
use mur_glitch_core::{
    canvas::{Canvas as Sketch, Rect},
    echo::song::{step_of, SYLLABLES},
    math::Vec2,
    seven::{Act, Friend},
    telescope::{
        answer::{Conversation, Gate, Line, RESEND},
        answer_sky::{AnswerSky, Orbit},
    },
};

const WELCOME: &str = "Коснись огонька. Я начну имя, а ты допой!";
const YOUR_TURN: &str = "Твоя очередь! Нажми «{part}».";
const RESONATE: &str = "Голосов теперь 7 из 7. Держи E у Радужного ядра — и слушай!";
const REPLIES: [&str; 9] = [
    "Между деревьями кто-то повесил качели. Попробуем вдвоём?",
    "У лодки два весла. Одно я берегу для тебя.",
    "В окошке горит свет. А на столе две чашки молока!",
    "Здесь за одну песенку дают целую корзину вишни!",
    "На вершине следы лап. А как сюда забрались без лестницы?",
    "Я иду с одного берега. С другого уже слышны шаги!",
    "Тук-тук! Кто-то стучит с той стороны.",
    "Свет маяка добрался до моего окошка!",
    "Колесо крутится, а мука летит, как снег!",
];

/// Столько точек нужно котику вместе с шапкой и тенью.
const TALL: i32 = 42;

#[derive(Default)]
pub(super) struct Panel {
    pub song: Conversation,
    pub sky: AnswerSky,
    pub time: f64,
}

/// Кнопки и текст вне орбиты. Телефон: учитываем вырезы в текущем кадре, а не в кадре открытия.
pub(super) struct Layout {
    pub room: Area,
    pub orbit: Orbit,
    pub back: Area,
    pub close: Area,
    pub info: Area,
}
impl Layout {
    /// Расстояние до семи слогов больше полуширины кнопки: края огоньков остаются играбельными.
    fn board(&self) -> Area {
        let mid = self.orbit.center;
        let w = (self.orbit.radius * 0.94).round().clamp(64., 152.) as i32;
        let h = (self.orbit.radius * 1.06).round().clamp(48., 202.) as i32;
        Area(mid.x as i32 - w / 2, mid.y as i32 - h / 2, w, h)
    }

    pub fn new(frame: Frame) -> Self {
        let [left, top, right, bottom] = frame.insets;
        let (w, h) = (frame.size.0 - left - right, frame.size.1 - top - bottom);
        let header = 48;
        let body = (h - header).max(1);
        let wide = f64::from(w) >= f64::from(h) * 1.4;
        let (dial_w, dial_h) = if wide {
            ((w / 2).min(body + 34), body)
        } else {
            (w, (body * 63 / 100).min(w))
        };
        let r = (f64::from(dial_w.min(dial_h) - 16) / 2.72)
            .floor()
            .clamp(1., 278.);
        let mid = Vec2::new(
            f64::from(left + dial_w / 2),
            f64::from(top + header + dial_h / 2),
        );
        let info = if wide {
            Area(
                left + dial_w + 4,
                top + header + 6,
                w - dial_w - 12,
                body - 16,
            )
        } else {
            Area(
                left + 8,
                top + header + dial_h + 3,
                w - 16,
                body - dial_h - 9,
            )
        };
        let button = (w / 4).clamp(44, 148);
        Self {
            room: Area(left, top, w, h),
            orbit: Orbit {
                center: mid,
                radius: r,
            },
            back: Area(left + 5, top + 4, button, 40),
            close: Area(left + w - button - 5, top + 4, button, 40),
            info,
        }
    }
}

impl Scene {
    /// Слой для маршрутизации ввода (карта или разговор). Без открытой линзы клавиши остаются у игры.
    pub(crate) fn lens_layer(&self) -> Option<bool> {
        if self.is_paused() || self.is_chatting() {
            return None;
        }
        if self.chant.is_some() {
            return Some(true);
        }
        self.lookout.as_ref().map(Lookout::is_answering)
    }

    /// Кнопка на карте использует её обычный, центрированный кадр, в отличие от полноэкранного разговора.
    pub(super) fn answer_entry(&self) -> Area {
        let (sx, sy) = self.shape.stage();
        let Area(x, y, ..) = self.tube().frame;
        let [left, top, ..] = self.shape.insets;
        Area(
            x.max(left - sx) + 5,
            y.max(top - sy) + 4,
            142,
            if self.phone { 40 } else { 28 },
        )
    }

    pub(super) fn try_answers(&mut self, focus: bool) {
        let gate = self.world.answer_gate();
        let Some(lookout) = self.lookout.as_mut() else {
            return;
        };
        if lookout.answers.is_some() {
            return;
        }
        match gate {
            Gate::Closed => {}
            Gate::SendAgain => {
                lookout.tell(self.lang.text(RESEND).into(), TOLD);
                lookout.falls.wait_at_least(4.5);
            }
            Gate::Open => {
                let mut panel = Panel::default();
                if focus {
                    panel.song.focus_first(self.world.heard_voices());
                }
                lookout.answers = Some(panel);
            }
        }
    }

    pub(in crate::scene) fn fold_answers(&mut self) -> bool {
        if self.chant.take().is_some() {
            return true;
        }
        if self
            .lookout
            .as_mut()
            .and_then(|lookout| lookout.meeting.take())
            .is_some()
        {
            return true;
        }
        self.lookout
            .as_mut()
            .and_then(|lookout| lookout.answers.take())
            .is_some()
    }

    pub(crate) fn toggle_answers(&mut self) {
        if !self.fold_answers() {
            self.try_answers(false);
        }
    }

    pub(in crate::scene) fn steer_telescope(&mut self, (dx, dy): (i32, i32)) {
        if dy > 0 && self.fold_answers() {
            return;
        }
        if self.at_meeting() {
            self.turn_meeting(dx);
            return;
        }
        if dy < 0 && self.lookout.as_ref().is_some_and(Lookout::is_answering) {
            self.open_meeting();
            return;
        }
        if let Some(panel) = self.lookout.as_mut().and_then(|l| l.answers.as_mut()) {
            if dx != 0 {
                panel.song.move_cursor(dx, self.world.heard_voices());
            }
        } else if dy < 0 {
            self.try_answers(true);
        } else {
            self.turn_telescope(dx);
        }
    }

    pub(in crate::scene) fn confirm_telescope(&mut self) {
        if self.at_meeting() {
            return self.confirm_meeting();
        }
        if let Some(panel) = self.lookout.as_mut().and_then(|l| l.answers.as_mut()) {
            self.cues
                .extend(panel.song.confirm(&self.world.answer_voices()));
        } else {
            self.fly_there();
        }
    }

    pub(in crate::scene) fn pick_voice_in_lens(&mut self, seat: usize) {
        if self.at_meeting() {
            return self.walk_meeting(Some(seat));
        }
        if let Some(panel) = self.lookout.as_mut().and_then(|l| l.answers.as_mut()) {
            self.cues
                .extend(panel.song.press(seat, &self.world.answer_voices()));
        }
    }

    pub(in crate::scene::bag) fn answers_under(&self) -> Option<press::Button> {
        let layout = Layout::new(self.shape);
        press::button_at(self.pointer, [("назад", layout.back)])
    }

    pub(super) fn press_answer_panel(&mut self) {
        let layout = Layout::new(self.shape);
        let at = self.pointer;
        if layout.close.holds(at) {
            self.lookout = None;
        } else if layout.back.holds(at) {
            self.fold_answers();
        } else if let Some(seat) = layout.orbit.hit(Vec2::new(at.0.into(), at.1.into())) {
            self.pick_voice_in_lens(seat);
        } else if layout.board().holds(at) {
            self.open_meeting();
        }
    }

    fn answer_words(&self, song: &Conversation) -> (String, String) {
        let lang = self.lang;
        let author = song
            .selected
            .and_then(|seat| self.world.answer_author(seat));
        let mut head = lang.text("Перекличка").to_owned();
        if song.waving {
            let names = self.world.eighth_names();
            let who = if names.is_empty() {
                lang.lower_first(lang.text("Это ты"))
            } else {
                names
            };
            head = lang.fill("Мур, {who}!", &[("who", &who)]);
        } else if song.speaker().is_some() {
            if let Some((_, call)) = author {
                head = lang.text(call).into();
            }
            let mut notes = song
                .phrase()
                .iter()
                .filter_map(|&n| step_of(n))
                .map(|i| lang.text(SYLLABLES[i]));
            if let Some(first) = notes.next() {
                head += "  ·  ";
                head += first;
                for part in notes {
                    head.push('-');
                    head += &lang.lower_first(part);
                }
                if song.expected.is_some() {
                    head.push('…');
                }
            }
        }
        let body = match song.line {
            Line::Welcome => lang.text(match self.device {
                Device::Touch => WELCOME,
                Device::Gamepad => "Выбери огонёк крестовиной и нажми A.",
                Device::Keys => "Выбери голос мышью или клавишей 1–7.",
            }).into(),
            Line::SendAgain => lang.text(RESEND).into(),
            Line::Letter => lang.fill("В краю «{land}» есть письмо. Собери его по кусочкам.", &[("land", lang.text(author.unwrap().0))]),
            Line::Lap if self.world.flies_out() => lang.text("Пока тихо: Первая семёрка далеко. Слетай на котолёте к соседям — вдруг в окно залетит её письмо!").into(),
            Line::Lap => lang.text("Пока тихо: Первая семёрка далеко. Облети планету на котолёте — вдруг в окно залетит её письмо!").into(),
            Line::Unnamed => lang.text("Мой цвет ждёт имени у озера.").into(),
            Line::YourTurn => {
                let next = song.expected.expect("в песне есть следующий слог");
                let part = lang.text(SYLLABLES[next]);
                match self.device {
                    Device::Touch => lang.fill(YOUR_TURN, &[("part", part)]),
                    Device::Gamepad => lang.fill("Выбери «{part}» и нажми A.", &[("part", part)]),
                    Device::Keys => lang.fill("Твоя очередь: «{part}» — клавиша {key}.", &[("part", part), ("key", &(next + 1).to_string())]),
                }
            }
            Line::Place(shape) => lang.text(REPLIES[shape as usize]).into(),
            Line::CallAgain => self.seven_advice(RESONATE),
            Line::Wave => lang.text("Вижу твой огонёк! Смотри, я машу тебе лапой!").into(),
        };
        (head, body)
    }

    pub(super) fn reply_button(
        &self,
        c: &mut Canvas,
        area: Area,
        label: &str,
        primary: bool,
        at: (i32, i32),
    ) {
        let hot = self.is_hot() && area.holds(at);
        let Area(x, y, w, h) = area;
        let fill = if primary {
            title::primary(hot, false)
        } else {
            title::shade(hot, false)
        };
        title::wide_button(c, (x, y, w, h), label, primary || hot, fill);
    }

    pub(super) fn draw_answer_entry(&self, c: &mut Canvas) {
        let mut label = self.lang.text("Ответить").to_owned();
        match self.device {
            Device::Keys => label.push_str(" [R]"),
            Device::Gamepad => label.push_str(" ↑"),
            Device::Touch => {}
        }
        // Пока семёрка ждёт на поляне, эта кнопка главная. Дальше к ней ходят петь, а зовут звёзды.
        let is_awaited = self.world.echo.song.gift == 0;
        self.reply_button(c, self.answer_entry(), &label, is_awaited, self.cursor());
    }

    pub(in crate::scene::bag) fn draw_answers(
        &self,
        c: &mut Canvas,
        light: &mut Light,
        lookout: &Lookout,
    ) {
        let panel = lookout.answers.as_ref().unwrap();
        let layout = Layout::new(self.shape);
        let lang = self.lang;
        c.rect(
            0,
            0,
            self.shape.size.0,
            self.shape.size.1,
            title::BACKGROUND,
        );
        c.play(&lookout.sketch.list, (0, 0), light, Material::Lit);
        let Area(left, top, w, _) = layout.room;
        c.centred(
            Area(left + w / 4, top + 6, w / 2, 35),
            2,
            lang.text("Перекличка"),
            title::MINT,
        );
        self.reply_button(c, layout.back, lang.text("К карте"), false, self.pointer);
        self.reply_button(c, layout.close, lang.text("Закрыть"), false, self.pointer);
        if self.world.can_visit_meeting() {
            let Area(x, y, w, h) = layout.board();
            let button = Area(x, y + h - 27, w, 27);
            let mut fly = self.lang.text("Лететь").to_owned();
            if self.device != Device::Touch {
                fly.push_str(" ↑");
            }
            self.reply_button(c, button, &fly, true, self.pointer);
        }
        self.draw_dial_labels(c, &layout.orbit);
        let Area(x, y, w, h) = layout.info;
        title::panel(c, (x, y, w, h), title::BORDER, title::INK);
        let (head, body) = self.answer_words(&panel.song);
        let fit = |s: &str, size| text::wrap(s, text::fit((w - 16) / size));
        let mut big = 2;
        let mut head_lines = fit(&head, big);
        if head_lines.len() > 2 {
            big = 1;
            head_lines = fit(&head, big);
        }
        let mut line = y + 12;
        for s in &head_lines {
            c.centred(Area(x + 6, line, w - 12, 8 * big), big, s, title::GOLD);
            line += 9 * big;
        }
        line += 6;
        let mut size = 2;
        let mut rows = fit(&body, size);
        if line + rows.len() as i32 * 18 > y + h - 38 {
            size = 1;
            rows = fit(&body, size);
        }
        for s in &rows {
            c.centred(Area(x + 6, line, w - 12, 8 * size), size, s, title::TEXT);
            line += 9 * size;
        }
        self.draw_speaker(c, panel, Area(x, line, w, y + h - 42 - line));
        let n = panel.song.completed.count_ones();
        let score = format!("{}  {n}/7", lang.text("Перекличка"));
        c.centred(Area(x + 5, y + h - 38, w - 10, 15), 1, &score, title::MINT);
        let how = match self.device {
            Device::Keys => "1–7   ← →   Enter",
            Device::Gamepad => "← →   A",
            Device::Touch => "Коснись огонька",
        };
        c.centred(
            Area(x + 3, y + h - 22, w - 6, 16),
            1,
            lang.text(how),
            title::LIGHT,
        );
    }

    /// Тот, с кем говорят, и во сколько раз он крупнее обычного: на сколько хватит места. Кого ещё не слышали, того и не видно, а
    /// машет в конце уже не он.
    fn speaker(&self, song: &Conversation, Area(_, _, w, h): Area) -> Option<(Friend, Act, i32)> {
        let seat = song.speaker().filter(|_| !song.waving)?;
        let zoom = (h / TALL).min(w / TALL).min(4);
        // Поёт вместе со своей нотой, а допел ты — радуется.
        let act = if song.pulse > 0.15 {
            Act::Sings
        } else if matches!(song.line, Line::Place(_)) {
            Act::Smiles
        } else {
            Act::Stands
        };
        (zoom > 0).then_some((Friend::at_seat(self.world.home, seat), act, zoom))
    }

    /// Он стоит под словами, посередине своего места.
    fn draw_speaker(&self, c: &mut Canvas, panel: &Panel, room: Area) {
        let Some((friend, act, zoom)) = self.speaker(&panel.song, room) else {
            return;
        };
        let Area(x, y, w, h) = room;
        let low = y + (h + TALL * zoom) / 2 - 3 * zoom;
        let feet = Vec2::new((x + w / 2).into(), low.into());
        let mut sketch = Sketch::default();
        sketch.aside(feet, |sketch| {
            sketch.enlarged(zoom as f32, |sketch| {
                sketch.disk(Vec2::new(0., -12.), 17., friend.hue().alpha(0.18));
                friend.draw(sketch, panel.time, act, self.less_glitch);
            });
        });
        c.sketch(&sketch.list);
    }

    /// Слоги на кругу голосов, а под ними — клавиши.
    pub(super) fn draw_dial_labels(&self, c: &mut Canvas, orbit: &Orbit) {
        let lang = self.lang;
        for (i, syllable) in SYLLABLES.iter().enumerate() {
            let at = orbit.spot(i);
            let (x, y) = (at.x as i32, at.y as i32);
            let word = lang.text(syllable);
            let big = if text::width(word, 2) <= (orbit.touch_radius() * 1.4) as i32 {
                2
            } else {
                1
            };
            let box_y = if self.device == Device::Keys {
                y - 14
            } else {
                y - 10
            };
            c.centred(Area(x - 34, box_y, 68, 20), big, word, title::TEXT);
            if self.device == Device::Keys {
                c.centred(
                    Area(x - 12, y + 7, 24, 9),
                    1,
                    &(i + 1).to_string(),
                    title::LIGHT,
                );
            }
            if self.device == Device::Keys
                && !self.window.steered
                && orbit.hit(Vec2::new(self.pointer.0.into(), self.pointer.1.into())) == Some(i)
            {
                c.rect(x - 8, y + 17, 16, 1, title::LIGHT);
            }
        }
    }

    pub(super) fn answer_sketch(
        frame: Frame,
        canvas: &mut Sketch,
        panel: &Panel,
        heard: u8,
        art: &mur_glitch_core::echo::Art,
        calm: bool,
    ) {
        let layout = Layout::new(frame);
        let Area(x, y, w, h) = layout.room;
        panel.sky.draw(
            canvas,
            Rect::new(x as f32, y as f32, w as f32, h as f32),
            layout.orbit,
            &panel.song,
            heard,
            art,
            panel.time,
            calm,
        );
    }
}
