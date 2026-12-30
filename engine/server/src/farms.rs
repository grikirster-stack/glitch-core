//! Заброшенные хозяйства в журнале сервера. Правила — в ядре: engine/src/world/owners/lapse.rs.

/// Какой срок у этого мира.
pub fn term(days: i64) -> String {
    match days {
        0 => "хозяйство ушедшего остаётся его навсегда".into(),
        days => format!("хозяйство становится общим через {days} дн. без хозяина"),
    }
}

/// Сколько сервер стоял.
pub fn stood(seconds: i64) -> String {
    match seconds / 3600 {
        hours @ ..48 => format!("{hours} ч"),
        hours => format!("{} дн.", hours / 24),
    }
}

/// Чьё хозяйство стало общим.
pub fn freed(who: &str, count: i64, days: i64) -> String {
    let who = match who {
        "" => "без имени".into(),
        who => format!("«{who}»"),
    };
    format!("хозяина {who} нет больше {days} дней — его хозяйство стало общим: построек {count}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_journal_says_who_is_gone_and_for_how_long() {
        assert_eq!(
            term(100),
            "хозяйство становится общим через 100 дн. без хозяина"
        );
        assert!(term(0).ends_with("навсегда"));
        for (seconds, words) in [(3600, "1 ч"), (47 * 3600, "47 ч"), (50 * 86_400, "50 дн.")] {
            assert_eq!(stood(seconds), words);
        }
        assert_eq!(
            freed("Тим", 14, 100),
            "хозяина «Тим» нет больше 100 дней — его хозяйство стало общим: построек 14"
        );
        assert!(freed("", 1, 30).starts_with("хозяина без имени нет"));
    }
}
