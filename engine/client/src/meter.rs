//! Сколько занимают шаг мира и рисунок кадра. Цифры показывает нажатие на часы: по ним на телефоне
//! видно, хватает ли рисования без видеокарты (docs/adr/0037-rust-engine.md).
use crate::{problem, render::Canvas, text, title, update};
use std::{collections::VecDeque, time::Duration};

/// Столько последних кадров в счёте: около четырёх секунд.
const FRAMES: usize = 240;
/// Раз в столько кадров цифры меняются. Чаще их не прочесть.
const RENEW: usize = 30;

/// Один кадр: сколько прошло с прошлого, шаг мира и рисунок, миллисекунды.
#[derive(Clone, Copy, Default)]
struct Frame {
    gap: f32,
    step: f32,
    draw: f32,
}

#[derive(Default)]
pub(crate) struct Meter {
    pub shown: bool,
    frames: VecDeque<Frame>,
    now: Frame,
    count: usize,
    lines: Vec<String>,
}

fn millis(time: Duration) -> f32 {
    time.as_secs_f32() * 1000.
}

/// Число по-русски, с запятой.
fn number(value: f32) -> String {
    format!("{value:.1}").replace('.', ",")
}

/// Опознавательная строка в отчёте. У выпуска это версия, у сборки из PR — номер запуска в Actions, и у всех —
/// ревизия; локальную сборку не называем официальной. Номер сетевого протокола версию не заменяет.
fn build_stamp(release: &str, run: Option<&str>, revision: Option<&str>) -> Option<String> {
    let revision = revision?.get(..8)?;
    if !revision.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    if update::is_version(release) {
        return Some(format!("Rust {release} · {revision}"));
    }
    match run {
        Some(number) if !number.is_empty() && number.bytes().all(|b| b.is_ascii_digit()) => {
            Some(format!("Rust #{number} · {revision}"))
        }
        _ => Some(format!("Rust · {revision}")),
    }
}

impl Meter {
    /// Мир прошёл свои шаги за `took`, а с прошлого кадра минуло `gap` миллисекунд.
    pub fn stepped(&mut self, gap: u32, took: Duration) {
        (self.now.gap, self.now.step) = (gap as f32, millis(took));
    }

    /// Кадр нарисован за `took`.
    pub fn drawn(&mut self, took: Duration) {
        self.now.draw = millis(took);
        self.frames.push_back(self.now);
        if self.frames.len() > FRAMES {
            self.frames.pop_front();
        }
        if self.count.is_multiple_of(RENEW) {
            self.lines = self.read();
        }
        self.count += 1;
    }

    /// Середина и предел, в который укладываются 95 кадров из ста.
    fn usual(&self, of: impl Fn(&Frame) -> f32) -> (f32, f32) {
        let mut times: Vec<f32> = self.frames.iter().map(of).collect();
        times.sort_by(f32::total_cmp);
        let at = |share: usize| times[(times.len() - 1) * share / 100];
        (at(50), at(95))
    }

    fn read(&self) -> Vec<String> {
        let gaps: f32 = self.frames.iter().map(|frame| frame.gap).sum();
        let pace = self.frames.len() as f32 * 1000. / gaps.max(1.);
        let (step, slow_step) = self.usual(|frame| frame.step);
        let (draw, slow_draw) = self.usual(|frame| frame.draw);
        let row = |what, usual, slow| {
            let [usual, slow] = [usual, slow].map(number);
            format!("{what} {usual} мс, 95% до {slow}")
        };
        let mut lines = vec![
            format!("Кадров в секунду {pace:.0}"),
            row("Мир", step, slow_step),
            row("Рисунок", draw, slow_draw),
        ];
        lines.extend(build_stamp(
            problem::build().0,
            option_env!("GITHUB_RUN_NUMBER"),
            option_env!("GITHUB_SHA").or(option_env!("MUR_PLAYTEST_REV")),
        ));
        lines
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        const LEFT: i32 = 6;
        const TOP: i32 = 64;
        const ROW: i32 = 11;
        let Some(wide) = self.lines.iter().map(|line| text::width(line, 1)).max() else {
            return;
        };
        let tall = ROW * self.lines.len() as i32;
        title::panel(
            canvas,
            (LEFT, TOP, wide + 7, tall + 3),
            title::BORDER,
            title::BACKGROUND,
        );
        for (i, line) in self.lines.iter().enumerate() {
            let y = TOP + 3 + ROW * i as i32;
            canvas.label(LEFT + 4, y, 1, line, title::TEXT);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shows_the_usual_time_and_the_slow_one() {
        let mut meter = Meter::default();
        // Семь кадров из ста медленные. Середина их не видит, а предел видит.
        for i in 0..RENEW * 10 + 1 {
            let slow = i % 100 < 7;
            meter.stepped(20, Duration::from_micros(if slow { 900 } else { 120 }));
            meter.drawn(Duration::from_micros(if slow { 9400 } else { 2600 }));
        }
        assert_eq!(meter.frames.len(), FRAMES);
        let lines = [
            "Кадров в секунду 50",
            "Мир 0,1 мс, 95% до 0,9",
            "Рисунок 2,6 мс, 95% до 9,4",
        ];
        assert_eq!(&meter.lines[..3], lines);
    }

    #[test]
    fn build_id_names_the_release_the_run_or_the_local_revision() {
        let revision = Some("cd44eebb0abcdef0");
        for (release, run, stamp) in [
            ("0.94.0", Some("460"), "Rust 0.94.0 · cd44eebb"),
            ("", Some("415"), "Rust #415 · cd44eebb"),
            ("", None, "Rust · cd44eebb"),
        ] {
            assert_eq!(build_stamp(release, run, revision).as_deref(), Some(stamp));
        }
        assert_eq!(build_stamp("", Some("415"), None), None);
        assert_eq!(build_stamp("0.94.0", None, Some("abcdefgh")), None);
    }
}
