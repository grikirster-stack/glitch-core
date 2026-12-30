//! Сколько занимают шаг мира и рисунок кадра. Цифры показывает нажатие на часы: по ним на телефоне
//! видно, хватает ли рисования без видеокарты (docs/adr/0037-rust-engine.md). Счёт за весь запуск уходит
//! в отчёт «Нашёл ошибку?» и в запись прогона.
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

/// Сколько раз за весь запуск игры время было таким. Ступень — десятая доля миллисекунды, на последней лежит
/// всё, что дольше пятидесяти.
#[derive(Default)]
struct Tally {
    steps: Vec<u32>,
    count: u32,
}

impl Tally {
    const LONG: usize = 501;

    fn add(&mut self, time: f32) {
        let at = ((time * 10.).ceil() as usize).min(Self::LONG);
        if at >= self.steps.len() {
            self.steps.resize(at + 1, 0);
        }
        self.steps[at] += 1;
        self.count += 1;
    }

    /// Во сколько укладываются столько раз из ста.
    fn within(&self, share: u32) -> String {
        let enough = (u64::from(self.count) * u64::from(share)).div_ceil(100);
        let mut seen = 0;
        let is_there = |&times: &u32| {
            seen += u64::from(times);
            seen >= enough
        };
        match self.steps.iter().position(is_there) {
            Some(at) if at < Self::LONG => format!("до {} мс", number(at as f32 / 10.)),
            _ => "больше 50 мс".into(),
        }
    }

    fn row(&self, what: &str) -> Option<String> {
        let [usual, slow] = [50, 95].map(|share| self.within(share));
        (self.count > 0).then(|| format!("{what}: обычно {usual}, 95 из ста {slow}"))
    }
}

#[derive(Default)]
pub(crate) struct Meter {
    pub shown: bool,
    frames: VecDeque<Frame>,
    now: Frame,
    count: usize,
    lines: Vec<String>,
    /// За весь запуск: от кадра до кадра, шаг мира, рисунок и рисунок издалека. Издалека точек на холсте вчетверо
    /// больше, и это другой счёт.
    whole: [Tally; 4],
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

    /// Кадр нарисован за `took`. `is_far` — мир издалека.
    pub fn drawn(&mut self, took: Duration, is_far: bool) {
        self.now.draw = millis(took);
        let Frame { gap, step, draw } = self.now;
        self.whole[0].add(gap);
        self.whole[1].add(step);
        self.whole[2 + usize::from(is_far)].add(draw);
        self.frames.push_back(self.now);
        if self.frames.len() > FRAMES {
            self.frames.pop_front();
        }
        if self.count.is_multiple_of(RENEW) {
            self.lines = self.read();
        }
        self.count += 1;
    }

    /// Скорость за весь запуск словами. Мира ещё не видели — сказать нечего.
    pub fn summary(&self) -> Vec<String> {
        let names = [
            "От кадра до кадра",
            "Шаг мира",
            "Рисунок",
            "Рисунок издалека",
        ];
        let rows = names.iter().zip(&self.whole);
        let rows: Vec<_> = rows.filter_map(|(what, tally)| tally.row(what)).collect();
        let count = self.whole[0].count;
        let head = (count > 0).then(|| format!("Скорость, кадров {count}:"));
        head.into_iter().chain(rows).collect()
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
            meter.drawn(Duration::from_micros(if slow { 9400 } else { 2600 }), false);
        }
        assert_eq!(meter.frames.len(), FRAMES);
        let lines = [
            "Кадров в секунду 50",
            "Мир 0,1 мс, 95% до 0,9",
            "Рисунок 2,6 мс, 95% до 9,4",
        ];
        assert_eq!(&meter.lines[..3], lines);
    }

    /// Отчёт помнит весь запуск, а не последние секунды, и не мешает близкое с далёким.
    #[test]
    fn the_report_tells_the_speed_of_the_whole_launch() {
        let mut meter = Meter::default();
        assert_eq!(meter.summary(), Vec::<String>::new());
        for i in 0..2000 {
            meter.stepped(17, Duration::from_micros(250));
            // Сперва кадры быстрые, потом сто медленных и три совсем долгих.
            let took = match i {
                ..1897 => 3050,
                1897..1997 => 11_050,
                _ => 90_000,
            };
            meter.drawn(Duration::from_micros(took), false);
        }
        let near = [
            "Скорость, кадров 2000:",
            "От кадра до кадра: обычно до 17,0 мс, 95 из ста до 17,0 мс",
            "Шаг мира: обычно до 0,3 мс, 95 из ста до 0,3 мс",
            "Рисунок: обычно до 3,1 мс, 95 из ста до 11,1 мс",
        ];
        assert_eq!(meter.summary(), near);
        meter.stepped(17, Duration::ZERO);
        meter.drawn(Duration::from_millis(90), true);
        assert_eq!(meter.summary()[3], near[3]);
        let far = "Рисунок издалека: обычно больше 50 мс, 95 из ста больше 50 мс";
        assert_eq!(meter.summary()[4], far);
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
