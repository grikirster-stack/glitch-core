//! Цензор рядом с сервером: реплика ждёт ответа службы, плохая звучит мурчанием или пересказом, а замолчавшая служба
//! закрывает свой текст. Службу здесь заменяет тест: он пишет `lines.json`, как tools/server/moderator.py.
use mur_glitch_core::{
    chat::{purr, Line, Note},
    godot::Variant,
    world::Crossing,
};
use mur_server::moderation::{Mode, Moderation, NOTE_LINE, NOTE_LINE_SELF, NOTE_RETOLD};
use std::{fs, path::PathBuf};

const NOON: i64 = 1_800_000_000;
const MURA: i64 = 11;
const PUSHOK: i64 = 12;

struct Room {
    watch: Moderation,
    root: PathBuf,
    here: Vec<(i64, String)>,
    /// Шагов по шестидесятой доле секунды.
    steps: u32,
    journal: Vec<String>,
}

impl Drop for Room {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

impl Room {
    fn new(name: &str, mode: Mode) -> Self {
        let root = std::env::temp_dir().join(format!("mur-censor-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        Self {
            watch: Moderation::open(mode, &root, "Мурград", NOON).unwrap(),
            root,
            here: vec![(MURA, "Мура".into()), (PUSHOK, "Пушок".into())],
            steps: 0,
            journal: Vec::new(),
        }
    }

    fn clock(&self) -> f64 {
        f64::from(self.steps) / 60.
    }

    fn now(&self) -> i64 {
        NOON + self.clock() as i64
    }

    fn write(&self, text: &str) {
        fs::write(self.watch.folder().join("lines.json"), text).unwrap();
    }

    /// Служба жива, просит придерживать реплики и отвечает про них: номер, чем плоха и пересказ.
    fn answer(&self, verdicts: &[(u64, &str, &str)]) {
        self.serve(true, verdicts);
    }

    fn serve(&self, hold: bool, verdicts: &[(u64, &str, &str)]) {
        let verdicts: Vec<String> = verdicts
            .iter()
            .map(|(n, category, say)| match (*category, *say) {
                ("", _) => format!(r#"{{"n":{n},"v":"ok"}}"#),
                (_, "") => {
                    format!(r#"{{"n":{n},"v":"bad","category":"{category}","confidence":0.9}}"#)
                }
                _ => format!(
                    r#"{{"n":{n},"v":"bad","category":"{category}","confidence":0.9,"say":"{say}"}}"#
                ),
            })
            .collect();
        self.write(&format!(
            r#"{{"version":1,"alive":{}.25,"hold":{hold},"verdicts":[{}]}}"#,
            self.now(),
            verdicts.join(",")
        ));
    }

    fn say(&mut self, uid: i64, words: &str) {
        let (now, clock) = (self.now(), self.clock());
        self.watch.ask(uid, &Line::new(words), now, clock);
    }

    /// Прошло столько секунд. Что за это время услышали: «Мура: слова», поправку «7 > слова» и сказанное одному
    /// «@Мура слова».
    fn pass(&mut self, seconds: f64) -> Vec<String> {
        let mut heard = Vec::new();
        let nick = |here: &[(i64, String)], uid: i64| {
            let known = here.iter().find(|(known, _)| *known == uid);
            known.map_or("?".to_string(), |(_, nick)| nick.clone())
        };
        for _ in 0..(seconds * 60.).round() as u32 {
            self.steps += 1;
            let (now, clock) = (self.now(), self.clock());
            let deeds = self.watch.step(&self.here, now, clock);
            self.journal.extend(deeds.said);
            heard.extend(deeds.crossings.into_iter().map(|crossing| match crossing {
                Crossing::Say(uid, _, words) => format!("{}: {words}", nick(&self.here, uid)),
                Crossing::Mend(n, words) => format!("{n} > {words}"),
                Crossing::Tell(uid, words) => format!("@{} {words}", nick(&self.here, uid)),
                other => panic!("{other:?}"),
            }));
        }
        heard
    }

    fn window(&self) -> Vec<(i64, String, String)> {
        let path = self.watch.folder().join("window.json");
        let window = Variant::from_json(&fs::read_to_string(path).unwrap()).unwrap();
        let lines = window.get("lines").and_then(Variant::as_array).unwrap();
        lines
            .iter()
            .map(|line| {
                let field = |key: &str| line.text(key, "").to_owned();
                (line.int("n", 0), field("kind"), field("text"))
            })
            .collect()
    }

    fn log(&self) -> String {
        fs::read_to_string(self.watch.folder().join("log.jsonl")).unwrap_or_default()
    }
}

#[test]
fn a_line_waits_for_the_censor_and_a_bad_one_is_heard_only_as_purring() {
    let mut room = Room::new("waits", Mode::Act);
    // Окно лежит ещё до первых слов: по нему служба узнаёт о мире.
    room.pass(0.1);
    assert!(room.window().is_empty());
    room.answer(&[]);
    room.pass(3.);

    let (good, bad) = ("пойдём строить", "уходи, с тобой никто не играет!");
    room.say(MURA, good);
    room.say(PUSHOK, bad);
    assert!(room.pass(0.5).is_empty(), "пока никто не слышал");
    let text = |n: i64, words: &str| (n, "text".to_string(), words.to_string());
    assert_eq!(room.window(), [text(1, good), text(2, bad)]);

    room.answer(&[(1, "", ""), (2, "bullying", "")]);
    assert_eq!(
        room.pass(0.3),
        [
            format!("Мура: {good}"),
            format!("Пушок: {}", purr(bad)),
            format!("@Пушок {NOTE_LINE}"),
        ]
    );
    assert!(room
        .journal
        .contains(&"МОДЕРАТОР: цензор — Пушок: травля. Реплика замурлыкана".to_string()));
    // По этой строке владелец сервера считает, сколько реплик замурлыкано. Слов ребёнка в ней нет.
    let log = room.log();
    let tag = room.watch.tag(PUSHOK);
    assert!(log.contains(r#""event":"line","n":2"#) && log.contains(r#""acted":true"#));
    assert!(log.contains(&tag) && !log.contains("уходи") && !log.contains("Пушок"));
    // Ответ читают один раз.
    assert!(room.pass(5.).is_empty());

    // О себе рассказывать не надо: слова прячем так же, а причина другая.
    room.say(MURA, "я учусь во втором классе");
    room.answer(&[(3, "overshare", "")]);
    let heard = room.pass(0.3);
    assert_eq!(heard[1], format!("@Мура {NOTE_LINE_SELF}"));
}

#[test]
fn no_answer_in_time_lets_the_line_go_and_the_order_of_one_cat_stays() {
    let mut room = Room::new("order", Mode::Act);
    room.answer(&[]);
    room.pass(3.);
    room.say(MURA, "раз");
    room.say(MURA, "два");
    room.say(PUSHOK, "три");
    // Про вторую ответ уже есть, но первая ещё ждёт. Пушка это не держит.
    room.answer(&[(2, "", ""), (3, "", "")]);
    assert_eq!(room.pass(1.), ["Пушок: три"]);
    assert!(room.pass(1.8).is_empty());
    assert_eq!(room.pass(0.4), ["Мура: раз", "Мура: два"]);

    // Кто ушёл, не дождавшись, того уже не услышат.
    room.say(MURA, "четыре");
    room.pass(0.5);
    let mura = room.here.remove(0);
    room.pass(0.1);
    room.here.insert(0, mura);
    assert!(room.pass(4.).is_empty());
}

#[test]
fn a_late_answer_mends_what_was_already_heard() {
    let mut room = Room::new("late", Mode::Act);
    room.answer(&[]);
    room.pass(3.);
    let bad = "фу, отойди от нас";
    room.say(MURA, bad);
    assert_eq!(room.pass(3.1), [format!("Мура: {bad}")]);
    room.pass(10.);
    room.answer(&[(1, "bullying", "")]);
    assert_eq!(
        room.pass(0.3),
        [format!("1 > {}", purr(bad)), format!("@Мура {NOTE_LINE}")]
    );
    assert!(room.log().contains(r#""late":true"#));

    // Модель медлит, и служба просит не ждать: реплика уходит сразу, а поправить её всё равно можно.
    room.serve(false, &[]);
    room.pass(3.);
    room.say(PUSHOK, bad);
    assert_eq!(room.pass(0.1), [format!("Пушок: {bad}")]);
    room.serve(false, &[(2, "bullying", "")]);
    assert_eq!(room.pass(0.3)[0], format!("2 > {}", purr(bad)));

    // Через полторы минуты её уже никто не читает.
    room.serve(false, &[]);
    room.say(PUSHOK, "ну и ладно");
    for _ in 0..19 {
        room.serve(false, &[]);
        room.pass(5.);
    }
    room.serve(false, &[(3, "rude", "")]);
    assert!(room.pass(5.).is_empty());
}

#[test]
fn a_rude_line_with_business_in_it_is_retold() {
    let mut room = Room::new("retold", Mode::Act);
    room.answer(&[]);
    room.pass(3.);
    let line = "ты совсем криворукий, не трогай мою ферму";
    let soft = "не трогай мою ферму, мяу";
    room.say(MURA, line);
    assert_eq!(room.pass(1.), [""; 0]);
    // Сначала приходит «грубая», а пересказ — следом: мурчать ради секунды незачем.
    room.answer(&[(1, "rude", "")]);
    assert_eq!(room.pass(1.), [""; 0]);
    room.answer(&[(1, "rude", soft)]);
    assert_eq!(
        room.pass(0.3),
        [format!("Мура: {soft}"), format!("@Мура {NOTE_RETOLD}")]
    );

    // Пересказ задержался: прозвучало мурчание, потом его сменили слова. В счёт владельца это одна реплика.
    room.say(PUSHOK, line);
    room.answer(&[(2, "rude", "")]);
    assert_eq!(room.pass(2.9), [""; 0]);
    assert_eq!(
        room.pass(0.2),
        [
            format!("Пушок: {}", purr(line)),
            format!("@Пушок {NOTE_LINE}")
        ]
    );
    room.pass(3.);
    room.answer(&[(2, "rude", soft)]);
    assert_eq!(
        room.pass(0.3),
        [format!("2 > {soft}"), format!("@Пушок {NOTE_RETOLD}")]
    );
    let log = room.log();
    assert_eq!(log.matches(r#""event":"line""#).count(), 2);
    assert_eq!(log.matches(r#""event":"retell""#).count(), 1);

    // Модель сказала за ребёнка своё — этого не услышит никто. Травлю не пересказывают вовсе.
    room.pass(10.);
    let twisted = "не трогай мой сундук, криворукий";
    room.say(MURA, twisted);
    room.answer(&[(3, "rude", "трогай мой сундук, мяу")]);
    let heard = room.pass(3.1);
    assert_eq!(heard[0], format!("Мура: {}", purr(twisted)));
    let hunt = "ломай его домик, пусть плачет";
    room.say(PUSHOK, hunt);
    room.answer(&[(4, "bullying", "ломай его домик, мяу")]);
    assert_eq!(room.pass(0.3)[0], format!("Пушок: {}", purr(hunt)));
}

#[test]
fn four_bad_lines_in_five_minutes_purr_the_next_five() {
    let mut room = Room::new("strikes", Mode::Act);
    for n in 1..=4 {
        room.answer(&[]);
        room.pass(8.);
        room.say(MURA, &format!("фу, отойди от нас {n}"));
        room.answer(&[(n, "bullying", "")]);
        let told = &room.pass(0.3)[1];
        let note = if n < 4 {
            NOTE_LINE
        } else {
            Note::WillPurr.words()
        };
        assert_eq!(*told, format!("@Мура {note}"));
    }
    room.answer(&[]);
    room.pass(8.);
    // Дальше мурчит всё, и цензору это не показывают.
    room.say(MURA, "а пойдём копать руду");
    let heard = room.pass(0.1);
    assert_eq!(heard[0], format!("@Мура {}", Note::Purrs.words()));
    assert_eq!(heard[1], format!("Мура: {}", purr("а пойдём копать руду")));
    assert_eq!(room.window().len(), 4);
}

#[test]
fn a_censor_that_went_silent_closes_own_words_until_it_is_back() {
    let mut room = Room::new("rest", Mode::Act);
    // Службы тут не было никогда: ждать некого, работает фильтр слов.
    room.pass(1.);
    room.say(MURA, "пойдём строить");
    assert_eq!(room.pass(0.1), ["Мура: пойдём строить"]);
    assert!(!room.watch.is_text_closed(room.now()));

    // Служба пришла, а через четверть минуты замолчала.
    room.answer(&[]);
    room.pass(4.);
    assert!(!room.watch.is_text_closed(room.now()));
    room.pass(16.);
    assert!(room.watch.is_text_closed(room.now()));
    room.say(MURA, "тут кто-нибудь есть");
    assert_eq!(room.pass(4.), [format!("@Мура {}", Note::Rest.words())]);
    assert_eq!(
        room.window().len(),
        1,
        "закрытый текст не читает и модератор"
    );
    assert_eq!(room.journal.len(), 1);
    assert!(room.journal[0].starts_with("МОДЕРАТОР: цензор молчит — свой текст закрыт"));

    // Вернулась — открыто. Замолчала и сказала почему — это есть в журнале.
    room.answer(&[]);
    room.pass(4.);
    assert!(!room.watch.is_text_closed(room.now()));
    room.write(r#"{"version":1,"alive":0,"hold":false,"verdicts":[],"why":"предел за сутки"}"#);
    room.pass(4.);
    assert!(room.watch.is_text_closed(room.now()));
    assert!(room.journal[2].contains("цензор молчит (предел за сутки)"));

    // Файл, который не дочитался, ничего не меняет. А выключенного цензора не ждут.
    room.answer(&[]);
    room.pass(4.);
    room.write(r#"{"version":1,"ali"#);
    room.pass(4.);
    assert!(!room.watch.is_text_closed(room.now()));
    room.write(r#"{"version":1,"alive":0,"hold":false,"verdicts":[],"off":true}"#);
    room.pass(30.);
    assert!(!room.watch.is_text_closed(room.now()));
    room.say(MURA, "теперь слышно");
    assert_eq!(room.pass(0.1), ["Мура: теперь слышно"]);
}

#[test]
fn an_advised_server_lets_everything_go_and_writes_what_the_censor_thought() {
    let mut room = Room::new("advise", Mode::Advise);
    room.answer(&[]);
    room.pass(3.);
    let bad = "фу, отойди от нас";
    room.say(MURA, bad);
    assert_eq!(room.pass(0.1), [format!("Мура: {bad}")]);
    room.answer(&[(1, "bullying", "")]);
    assert!(room.pass(1.).is_empty());
    let advice = "МОДЕРАТОР: цензор — Мура: травля. Совет: замурлыкать реплику";
    assert_eq!(room.journal, [advice]);
    assert!(room.log().contains(r#""acted":false"#));
    // Советчик и замолчав ничего не закрывает.
    room.pass(30.);
    assert!(!room.watch.is_text_closed(room.now()));
}

#[test]
fn a_flood_of_one_cat_does_not_push_others_out_of_the_window() {
    let mut room = Room::new("flood", Mode::Act);
    room.answer(&[]);
    room.pass(3.);
    room.say(PUSHOK, "у меня есть уголь");
    for n in 0..200 {
        room.say(MURA, &format!("спам {n}"));
    }
    room.pass(0.1);
    let window = room.window();
    assert_eq!(window.len(), 4, "у Муры в запасе три сообщения");
    assert_eq!(window[0].2, "у меня есть уголь");
    // Телефон по кусочкам не проходит и к модели.
    for part in ["мой номер 890", "3 12", "3 45 6", "7 89"] {
        room.answer(&[]);
        room.pass(4.);
        room.say(PUSHOK, part);
    }
    room.pass(0.1);
    let last = &room.window().last().unwrap().2.clone();
    assert!(!last.contains(|ch: char| ch.is_ascii_digit()), "{last}");
}
