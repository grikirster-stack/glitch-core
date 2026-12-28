//! Хватает ли серверу сил: строка здоровья в журнал (docs/server.md, «Строка здоровья»).

use std::time::Duration;

/// Сколько длится шаг мира, если их шестьдесят в секунду.
const STEP: Duration = Duration::from_nanos(1_000_000_000 / 60);

/// Что было с прошлой строки.
#[derive(Default)]
pub struct Pulse {
    steps: Vec<Duration>,
    /// Самый большой разрыв между шагами.
    stall: Duration,
    sent: u64,
}

/// Что показать рядом с замерами.
pub struct Sight {
    pub players: usize,
    pub room: usize,
    pub phantoms: usize,
    pub machines: usize,
    pub day: i64,
}

impl Pulse {
    /// Шаг занял `took`, а с начала прошлого прошло `since`.
    pub fn note(&mut self, took: Duration, since: Duration) {
        self.steps.push(took);
        self.stall = self.stall.max(since);
    }

    /// Мир стоял: простой — не заминка.
    pub fn rest(&mut self, sent: u64) {
        *self = Self {
            sent,
            ..Self::default()
        };
    }

    /// Строка за `span`, счёт начинается заново. `sent` — сколько байт сервер отдал с запуска.
    pub fn line(&mut self, span: Duration, sent: u64, sight: &Sight) -> String {
        self.steps.sort();
        let ms = |time: Duration| time.as_secs_f64() * 1000.;
        let count = self.steps.len();
        let busy: Duration = self.steps.iter().sum();
        let mean = ms(busy) / count.max(1) as f64;
        let at = |share: f64| {
            let last = count.saturating_sub(1);
            let i = ((count as f64 * share) as usize).min(last);
            self.steps.get(i).copied().map_or(0., ms)
        };
        let seconds = span.as_secs_f64().max(0.001);
        let rate = sent.saturating_sub(self.sent) as f64 / seconds / 1024.;
        let Sight {
            players,
            room,
            phantoms,
            machines,
            day,
        } = sight;
        let memory = memory().map_or(String::new(), |mb| format!(" · память {mb} МБ"));
        let line = format!(
            "СЕРВЕР: игроков {players}/{room} · такт ср {mean:.1} мс, p95 {:.1}, макс {:.1} · тактов {:.1}/с · занято \
             {:.0} % · заминка {:.0} мс · отдача {rate:.1} КБ/с · теней {phantoms} · машин {machines}{memory} · смена \
             {day}",
            at(0.95),
            at(1.),
            count as f64 / seconds,
            busy.as_secs_f64() / seconds * 100.,
            ms(self.stall.saturating_sub(STEP)),
        );
        self.rest(sent);
        line
    }
}

/// Сколько мегабайт занял сервер. Знает только Linux.
fn memory() -> Option<u64> {
    let file = std::fs::read_to_string("/proc/self/status").ok()?;
    let line = file.lines().find(|line| line.starts_with("VmRSS:"))?;
    let kilobytes: u64 = line.split_whitespace().nth(1)?.parse().ok()?;
    Some(kilobytes / 1024)
}

#[test]
fn the_line_says_whether_the_server_keeps_up() {
    let mut pulse = Pulse::default();
    pulse.rest(1000);
    for tick in 1..=600 {
        let took = Duration::from_micros(if tick % 100 == 0 { 9400 } else { 3000 });
        let since = if tick == 300 { STEP * 3 } else { STEP };
        pulse.note(took, since);
    }
    let sight = Sight {
        players: 12,
        room: 31,
        phantoms: 6,
        machines: 240,
        day: 5,
    };
    let sent = 1000 + 1024 * 1842;
    let line = pulse.line(Duration::from_secs(10), sent, &sight);
    let start = "СЕРВЕР: игроков 12/31 · такт ср 3.1 мс, p95 3.0, макс 9.4 · тактов 60.0/с · занято 18 % · \
                 заминка 33 мс · отдача 184.2 КБ/с · теней 6 · машин 240";
    assert!(
        line.starts_with(start) && line.ends_with(" · смена 5"),
        "{line}"
    );
    let line = pulse.line(Duration::from_secs(10), sent, &sight);
    assert!(line.contains("тактов 0.0/с") && line.contains("отдача 0.0"));
}
