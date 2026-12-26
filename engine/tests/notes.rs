use mur_glitch_core::notes::Feed;

#[test]
fn a_quote_and_an_abbreviation_do_not_split_a_story() {
    let mut feed = Feed::default();
    let text = "«Мяу! Привет!» — сказал кот. За это дают 8 очк. за смену. Подходи завтра!";
    feed.notify(text, 16, 2);
    let parts: Vec<_> = feed.notes().iter().map(|n| n.text.as_str()).collect();
    assert_eq!(
        parts,
        [
            "«Мяу! Привет!» — сказал кот.",
            "За это дают 8 очк. за смену.",
            "Подходи завтра!"
        ]
    );
    assert!(feed.notes().iter().all(|n| n.original() == text));
    feed.age(0.25, true, 7);
    let ttl = feed.notes()[0].ttl;
    feed.notify(text, 16, 2);
    assert!(feed.replace(text, "Мур"));
    assert_eq!(feed.notes()[0].ttl, ttl);
    assert_eq!(feed.notes()[0].text, "Мур");
    assert_eq!(feed.notes().len(), 4, "второй такой же рассказ остаётся");
    assert!(feed.replace(text, "Кот"));
    assert!(!feed.replace(text, "Кот"));
}

#[test]
fn short_lines_wait_when_truncated_and_newest_are_at_the_bottom() {
    let mut feed = Feed::default();
    feed.notify("Старая строка", 10, 2);
    feed.notify("Пора домой", 10, 2);
    let layout = feed.layout(10, 2, 2);
    assert_eq!(layout.lines[0].text, "Пора домой");
    assert_eq!(layout.lines[1].text, "Старая ст…");
    assert_eq!(layout.shown, 0b10);
    feed.age(4., true, layout.shown);
    assert_eq!(feed.notes()[0].ttl, 5.);
    assert_eq!(feed.notes()[0].wait, 4.);
    assert!(feed.age(1., true, layout.shown));
    let next = feed.layout(10, 2, 2);
    assert_eq!(next.shown, 1);
    assert_eq!(next.lines[0].text, "строка");
    assert_eq!(next.lines[1].text, "Старая");
}

#[test]
fn the_oldest_long_note_reserves_rows_and_duplicates_age_together() {
    let mut feed = Feed::default();
    let long = "Котики нашли новое место для дома в городе у самого края леса";
    feed.notify(long, 25, 3);
    feed.notify("Мур", 25, 3);
    feed.notify(long, 25, 3);
    let layout = feed.layout(25, 4, 3);
    assert_eq!(feed.featured(), Some(0));
    assert_eq!(layout.lines.len(), 4);
    assert_eq!(layout.lines[0].source, 2);
    assert_eq!(layout.shown, 1);
    feed.age(1., true, layout.shown);
    assert_eq!(feed.notes()[0].need, feed.notes()[2].need);
    assert_eq!(feed.notes()[0].ttl, feed.notes()[2].ttl);
    assert_eq!(feed.notes()[1].wait, 1.);
}

#[test]
fn a_dash_moves_with_the_key_and_no_rows_means_no_visible_notes() {
    let mut feed = Feed::default();
    feed.notify("Клавиша E — выйти", 9, 3);
    assert_eq!(feed.layout(9, 0, 3).shown, 0);
    let items = feed.layout(9, 3, 3);
    assert_eq!(items.lines[0].text, "E — выйти");
    assert_eq!(items.lines[1].text, "Клавиша");
    assert_eq!(items.shown, 1);
    feed.clear();
    feed.notify("Кот бежит", 5, 1);
    assert_eq!(feed.layout(5, 1, 1).lines[0].text, "Кот…");
}
