//! Жалоба на сообщение (ADR-014, слой 5). Её видит только сервер: другие гости о ней не узнают, а тот, на кого
//! пожаловались, — тем более. Спасибо жалующемуся говорит его же игра: ответ сервера шёл бы в общем ходе.

use crate::state::State;
use alloc::vec::Vec;

/// Жалоб от одного игрока: в запасе столько, одна возвращается раз в столько секунд (`ChatRules.REPORT_*`).
const BURST: f64 = 3.;
const REFILL: f64 = 120.;
/// На того же котика второй раз — не раньше: первая жалоба уже записана.
const SAME: f64 = 300.;

/// Почему жалуются. По сети идёт номер — только дописывать в конец.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Reason {
    Rude,
    Personal,
    Scare,
    Other,
}

impl Reason {
    pub const ALL: [Self; 4] = [Self::Rude, Self::Personal, Self::Scare, Self::Other];

    /// Ключ для службы-модератора (`REPORT_REASONS` в tools/server/moderator.py).
    pub fn key(self) -> &'static str {
        match self {
            Self::Rude => "rude",
            Self::Personal => "personal",
            Self::Scare => "scare",
            Self::Other => "other",
        }
    }

    /// Надпись на кнопке (`ChatRules.REPORT_LABELS`), её переводит окно.
    pub fn label(self) -> &'static str {
        match self {
            Self::Rude => "Грубит",
            Self::Personal => "Выспрашивает про меня",
            Self::Scare => "Пугает",
            Self::Other => "Другое",
        }
    }

    /// Как причину называет журнал сервера (`ChatWatch.REPORT_NAMES`).
    pub fn words(self) -> &'static str {
        match self {
            Self::Rude => "грубит",
            Self::Personal => "выспрашивает личное",
            Self::Scare => "пугает",
            Self::Other => "другое",
        }
    }
}

/// На кого и за что, и сами слова, как их услышал жалующийся. Сервер сверит их с тем, что слышал сам.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Report {
    pub on: i64,
    pub reason: Reason,
    pub words: String,
}

/// Что вышло с жалобой.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Verdict {
    /// Новая: её записывают.
    Fresh,
    /// На этого котика он только что жаловался. Спасибо, но записана уже первая.
    Again,
    /// Жалоб слишком много подряд: подождать.
    TooMany,
}

/// Счёт жалоб одного игрока: у игры — свой, у сервера — по каждому гостю. Часы — секунды.
#[derive(Clone, Debug)]
pub struct Quota {
    have: f64,
    at: Option<f64>,
    /// На кого и когда он жаловался.
    seen: Vec<(i64, f64)>,
}

impl Default for Quota {
    fn default() -> Self {
        Self {
            have: BURST,
            at: None,
            seen: Vec::new(),
        }
    }
}

impl Quota {
    /// Пожаловаться на котика `on`.
    pub fn take(&mut self, on: i64, now: f64) -> Verdict {
        self.seen.retain(|&(_, at)| now - at < SAME);
        if self.seen.iter().any(|&(known, _)| known == on) {
            return Verdict::Again;
        }
        if let Some(at) = self.at {
            self.have = (self.have + (now - at).max(0.) / REFILL).min(BURST);
        }
        self.at = Some(now);
        if self.have < 1. {
            return Verdict::TooMany;
        }
        self.have -= 1.;
        self.seen.push((on, now));
        Verdict::Fresh
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn three_reports_in_a_row_then_one_every_two_minutes() {
        let mut quota = Quota::default();
        let verdicts: Vec<Verdict> = (1..=4).map(|on| quota.take(on, 10.)).collect();
        assert_eq!(
            verdicts,
            [
                Verdict::Fresh,
                Verdict::Fresh,
                Verdict::Fresh,
                Verdict::TooMany
            ]
        );
        // На того же котика второй раз — спасибо, но не запись, и запас не тратится.
        assert_eq!(quota.take(2, 20.), Verdict::Again);
        // Одна жалоба возвращается за две минуты, а не за каждую секунду ожидания.
        assert_eq!(quota.take(5, 129.), Verdict::TooMany);
        assert_eq!(quota.take(5, 131.), Verdict::Fresh);
        assert_eq!(quota.take(6, 132.), Verdict::TooMany);
        // Через пять минут на того же можно снова.
        assert_eq!(quota.take(1, 400.), Verdict::Fresh);
    }
}
