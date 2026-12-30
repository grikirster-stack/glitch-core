//! Сводка для одного гостя (ADR-039). Мир передаёт факты в первом снимке, перевод и кнопки выбирает
//! его собственный экран. На последующих снимках (ремонт связи) карточку не открываем заново.
use super::Scene;
use crate::{screen::Device, tr::Lang};
use mur_glitch_core::{
    catalog::Item,
    echo::song::{step_of, SYLLABLES},
    lore::{letter_title, LETTER_COUNT},
    world::{GuestStory, Homecoming, MissedStory, News, Welcome},
};

const TITLE: &str = "Кто стучит?";
const FIRST: &str = "{title} {tale} Всё записано в журнале (J).";
const ANSWERED: &str = "Снизу стучали, и твои друзья ответили.";
const WELCOME: &str = "С возвращением! Тебя не было %s.";
/// Как NetAway.ROW_BYTES: длинная строка уступает прежние события, но не последнее и не полслова.
const ROW_BYTES: usize = 255;
/// Столько построек называет карточка, если они зовут хозяина. Остальных покажет колокольчик.
const CALLS: usize = 2;

fn grove(lang: Lang, (color, beats): (u8, u8)) -> String {
    let note = lang.text(SYLLABLES[step_of(color).expect("у рощи есть цвет")]);
    let soft = lang.lower_first(note);
    let mut name = note.to_owned();
    for _ in 1..beats {
        name.push('-');
        name.push_str(&soft);
    }
    name
}

fn number(lang: Lang, key: &str, n: impl ToString) -> String {
    lang.text(key).replacen("%d", &n.to_string(), 1)
}

pub(super) fn gone(lang: Lang, seconds: i64) -> String {
    let span = if seconds < 3600 {
        number(lang, "%d мин", seconds / 60)
    } else if seconds < 86_400 {
        number(lang, "%d ч", seconds / 3600)
    } else {
        number(lang, "%d дн", seconds / 86_400)
    };
    lang.text(WELCOME).replace("%s", &span)
}

fn round_up(lang: Lang, missed: MissedStory) -> String {
    let mut parts = Vec::new();
    if missed.answered {
        parts.push(lang.text("На стук снизу ответили").to_owned());
    }
    let folded = missed.letters.count_ones();
    if folded > 2 {
        parts.push(number(lang, "Сложено писем: %d", folded));
    } else if folded > 0 {
        let titles: Vec<_> = (0..LETTER_COUNT)
            .filter(|i| missed.letters & (1 << i) != 0)
            .map(|i| lang.quote(lang.text(letter_title(i))))
            .collect();
        parts.push(lang.text("Сложено: %s").replace("%s", &titles.join(", ")));
    }
    if let Some(name) = missed.grove {
        parts.push(
            lang.text("За озером выросла роща «%s»")
                .replace("%s", &grove(lang, name)),
        );
    }
    if missed.names != 0 {
        parts.push(number(lang, "Новых имён за озером: %d", missed.names));
    }
    for (happened, key) in [
        (missed.solo, "Котёнок запел сам"),
        (missed.planted, "В новом мире посажено семечко"),
    ] {
        if happened {
            parts.push(lang.text(key).to_owned());
        }
    }
    for first in 0..parts.len() {
        let row = format!("{} {}.", lang.text(TITLE), parts[first..].join(". "));
        if row.len() <= ROW_BYTES {
            return row;
        }
    }
    String::new()
}

impl Scene {
    fn catch_up(&self, letters: u8, name: Option<(u8, u8)>) -> String {
        let lang = self.lang;
        let mut parts = Vec::new();
        if letters != 0 {
            let count = number(lang, "Писем Первой семёрки сложено: %d из %d.", letters);
            parts.push(count.replace("%d", &LETTER_COUNT.to_string()));
        }
        if let Some(name) = name {
            parts.push(
                lang.text("За озером растёт роща «%s».")
                    .replace("%s", &grove(lang, name)),
            );
        }
        if parts.is_empty() {
            parts.push(lang.text(ANSWERED).to_owned());
        }
        let words = lang.fill(
            FIRST,
            &[("title", lang.text(TITLE)), ("tale", &parts.join(" "))],
        );
        match self.device {
            Device::Keys => words.replace("(J)", &format!("({})", self.labels().key("J"))),
            Device::Touch => words.replace(" (J)", lang.text(" — кнопка «журнал»")),
            Device::Gamepad => words.replace("(J)", &format!("(Start → {})", lang.text("Журнал"))),
        }
    }

    /// Кто на дворе зовёт хозяина: он это и сам видит на доске, но в карточке — сразу (`NetAway.call_rows`).
    fn calling(&mut self) -> Vec<News> {
        self.world.refresh_board();
        let lang = self.lang;
        let calls: Vec<_> = self.world.calls.board.calls().collect();
        let named = calls.iter().take(CALLS).map(|row| {
            let words = lang.text("Зовёт %s — %s.").to_owned();
            let words = words.replacen("%s", &self.in_lang(&row.name), 1);
            News {
                words: words.replacen("%s", &self.in_lang(&row.text), 1),
                icon: row.icon.unwrap_or(Item::NONE),
            }
        });
        let more = calls.len().saturating_sub(CALLS);
        let more = (more > 0).then(|| News {
            words: number(
                lang,
                "И ещё зовут: %d — колокольчик покажет, кто и где.",
                more,
            ),
            icon: Item::NONE,
        });
        named.chain(more).collect()
    }

    /// Строки карточки вернувшемуся: его хозяйство, история, кто зовёт, а потом мир.
    fn welcome(&mut self, back: Welcome) -> Vec<News> {
        let mut news = back.farm;
        let story = round_up(self.lang, back.missed);
        if !story.is_empty() {
            news.push(News {
                words: story,
                icon: Item::GARLAND,
            });
        }
        news.extend(self.calling());
        news.extend(back.world);
        news.truncate(Homecoming::ROWS);
        news
    }

    /// У этой истории уже есть приглашение: две общие вводные фразы не должны затмить его.
    pub(crate) fn greet_guest_story(&mut self) -> bool {
        let shown = match self.world.guest_story() {
            Some(GuestStory::First { letters, grove }) => {
                self.notify_shown(&self.catch_up(letters, grove), Some(0xffdc90));
                "первый вход"
            }
            Some(GuestStory::Return(back)) => {
                let hello = gone(self.lang, back.seconds);
                let news = self.welcome(back);
                if news.is_empty() {
                    return false;
                }
                self.greet_missed(hello, news);
                "возвращение"
            }
            None => return false,
        };
        if let Some(party) = &mut self.party {
            party.story_greeting = Some(shown);
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::party::tests::Duo;
    use mur_glitch_core::world::KnockStage;

    #[test]
    fn guest_story_matches_the_letters_and_last_line_in_godot() {
        let lang = Lang::default();
        let mut news = MissedStory {
            letters: 6,
            names: 1,
            ..Default::default()
        };
        assert_eq!(round_up(lang, news), "Кто стучит? Сложено: «Письмо из Грибного леса», «Письмо из Города котиков». Новых имён за озером: 1.");
        news = MissedStory {
            letters: 126,
            names: 6,
            planted: true,
            solo: true,
            ..Default::default()
        };
        assert_eq!(round_up(lang, news), "Кто стучит? Сложено писем: 6. Новых имён за озером: 6. Котёнок запел сам. В новом мире посажено семечко.");
        news.letters = 127;
        news.answered = true;
        news.grove = Some((1, 2));
        let row = round_up(lang, news);
        assert!(
            row.len() <= ROW_BYTES
                && !row.contains("На стук")
                && row.ends_with("В новом мире посажено семечко.")
        );
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for row in [
                round_up(lang, news),
                gone(lang, 600),
                gone(lang, 7200),
                gone(lang, 86_400),
            ] {
                assert!(!row.is_empty() && row.len() <= ROW_BYTES);
                assert!(
                    !row.contains(['%', '{'])
                        && !row.chars().any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё')),
                    "{code}: {row}"
                );
            }
        }
    }

    #[test]
    fn guest_story_is_on_the_newcomers_screen_not_the_hosts() {
        let mut duo = Duo::with("story-welcome", |host| {
            host.app.page = Some(crate::Page::new(
                31337,
                mur_glitch_core::terrain::Biome::Meadow,
            ));
            host.app.enter(None);
            host.scene().world.knock.stage = KnockStage::Done;
        });
        assert!(duo
            .guest
            .scene()
            .notes
            .notes()
            .iter()
            .any(|note| note.original().contains(ANSWERED)));
        assert!(!duo
            .host
            .scene()
            .notes
            .notes()
            .iter()
            .any(|note| note.original().contains(ANSWERED)));
        // Снимки для исправления расхождения присылает хозяин в общий ход, не гость с предсказанием.
        let host = duo.host.scene();
        host.recall();
        host.world.share_turn();
        let state = host.world.snapshot();
        let scene = duo.guest.scene();
        let before = scene
            .notes
            .notes()
            .iter()
            .filter(|note| note.original().contains(ANSWERED))
            .count();
        scene.renew(&state);
        assert_eq!(
            scene
                .notes
                .notes()
                .iter()
                .filter(|note| note.original().contains(ANSWERED))
                .count(),
            before
        );
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            scene.lang = Lang::from_code(code);
            for device in [Device::Keys, Device::Touch, Device::Gamepad] {
                scene.play_with(device);
                let greeting = scene.catch_up(7, Some((1, 3)));
                assert!(!greeting.contains(['%', '{']));
                assert!(!greeting.contains("семечко") && !greeting.contains("запел сам"));
                assert_eq!(
                    greeting.contains("(J)"),
                    device == Device::Keys,
                    "{code}: {greeting}"
                );
                if device == Device::Gamepad {
                    assert!(greeting.contains("Start →"));
                }
                if code != "ru" {
                    assert!(
                        !greeting.chars().any(|c| matches!(c, 'А'..='я' | 'Ё' | 'ё')),
                        "{code}: {greeting}"
                    );
                }
            }
        }
    }

    #[test]
    fn guest_story_card_after_an_hour_is_private_and_does_not_pause_the_host() {
        use crate::{text, Action, Screen};
        use mur_glitch_core::{chat::Mode, terrain::Biome};
        let mut duo = Duo::with_guest("story-return", |host, guest| {
            guest.app.profile.language = "en".into();
            guest.app.home = Device::Touch;
            guest.app.fit(Screen {
                size: (2400, 1080),
                dpi: 420,
                insets: [90, 0, 0, 0],
            });
            guest.app.play_with(Device::Touch);
            host.app.page = Some(crate::Page::new(31337, Biome::Meadow));
            host.app.enter(None);
            let previous = guest.app.me();
            let uid = previous.uid;
            let world = &mut host.scene().world;
            world.unix = crate::worlds::unix_now() - 3600;
            world.open_to_friends(Mode::Text);
            let who = world.join(previous);
            world.pass_turn(who);
            world.hero.position = world.spawn.offset(86., 0.);
            world.knock.stage = KnockStage::Done; // ответ этот котик уже слышал
            world.part(uid);
            world.close_to_friends();
            let song = &mut world.echo.song;
            (song.awake, song.color, song.beats) = (true, 1, 2);
        });
        assert!(duo.guest.scene().is_paused());
        assert!(!duo.host.scene().is_paused());
        let start = duo.host.scene().world.clock.seconds;
        duo.live(60);
        assert!(duo.host.scene().world.clock.seconds > start + 0.7);
        let hello = gone(Lang::from_code("en"), 3600);
        assert!(duo
            .guest
            .scene()
            .notes
            .notes()
            .iter()
            .any(|note| note.original() == hello));
        assert!(!duo
            .host
            .scene()
            .notes
            .notes()
            .iter()
            .any(|note| note.original() == hello));
        let report = duo.guest.scene().problem_lines().join("\n");
        assert!(report.contains("Сюжетная сводка: возвращение"));
        assert!(
            !report.contains("Мура") && !report.contains("Пушок") && !report.contains("Лента:")
        );
        assert!(!duo
            .host
            .scene()
            .problem_lines()
            .iter()
            .any(|s| s.starts_with("Сюжетная сводка:")));
        let (w, h) = duo.guest.app.frame.size;
        let mut pixels = vec![0; (w * h) as usize];
        duo.guest.scene().settle();
        let visible = text::shown(|| duo.guest.app.render(&mut pixels));
        let label = visible.join(" ");
        assert!(
            label.contains("A grove grew") && label.contains("Lu-lu"),
            "{label}"
        );
        assert!(label.contains("Welcome back!") && !label.contains("knock from below"));
        if let Some(dir) = std::env::var_os("MUR_GUEST_STORY_SHOTS") {
            let mut raw = Vec::with_capacity(8 + 3 * pixels.len());
            raw.extend((w as u32).to_le_bytes());
            raw.extend((h as u32).to_le_bytes());
            for dot in pixels {
                raw.extend_from_slice(&dot.to_be_bytes()[1..]);
            }
            std::fs::write(std::path::Path::new(&dir).join("return-phone.rgb"), raw).unwrap();
        }
        duo.guest.app.key(Action::Close, true);
        duo.guest.app.key(Action::Close, false);
        duo.live(10);
        assert!(!duo.guest.scene().is_paused());
    }
}
