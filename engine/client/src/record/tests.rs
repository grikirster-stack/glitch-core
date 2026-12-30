//! Прогон ребёнка глазами взрослого, который открыл потом его файл.
use super::*;
use crate::{scene::Trip, Action};
use mur_glitch_core::terrain::Biome;

/// Игра, где взрослый включил запись.
fn watched(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    assert!(trip.app.set_setting("access", "playtest", true.into()));
    trip
}

fn enter(trip: &mut Trip) {
    let player = worlds::player(&trip.app.profile, trip.app.home);
    let world = GameWorld::new(31337, Biome::Meadow, player);
    trip.app.start_world(world, None);
    trip.live(2.);
}

/// Все записи этой игры, старые впереди.
fn files(trip: &Trip) -> Vec<PathBuf> {
    let Ok(folder) = fs::read_dir(trip.app.records_folder()) else {
        return Vec::new();
    };
    let mut files: Vec<_> = folder.map(|file| file.unwrap().path()).collect();
    files.retain(|file| file.extension().is_some_and(|end| end == "md"));
    files.sort();
    files
}

/// Что прочтёт взрослый, если игра упадёт прямо сейчас: запись одна, и сводка в ней тоже одна.
fn page(trip: &Trip) -> String {
    let files = files(trip);
    assert_eq!(files.len(), 1, "{files:?}");
    let page = fs::read_to_string(&files[0]).unwrap();
    assert_eq!(page.matches("\nИтог: ").count(), 1, "{page}");
    page
}

/// Строки таблицы, как они лежат в файле.
fn rows(page: &str) -> &str {
    let (_, rest) = page.split_once(RULE).expect("таблица");
    rest.split_once("\n\n").expect("под таблицей сводка").0
}

#[test]
fn a_run_becomes_a_file_only_when_an_adult_asks() {
    let mut trip = Trip::new("record-switch", Device::Keys);
    trip.app.profile.nick = Some("Секретик".into());
    enter(&mut trip);
    trip.app.exit_scene();
    assert_eq!(files(&trip), Vec::<PathBuf>::new(), "никто не просил");

    assert!(trip.app.set_setting("access", "playtest", true.into()));
    enter(&mut trip);
    let first = page(&trip);
    let day = stamp(worlds::unix_now() + trip.app.zone);
    assert!(
        first.starts_with(&format!("# Прогон {}", &day[..10])),
        "{first}"
    );
    let head = [
        "\n- игра: ",
        "номер 31337",
        "\n- режим: ",
        "\n- на чём играют: ",
        "\n- экран: кадр 640×360; играет клавиатурой и мышью\n",
        "\n- история: снизу ещё не стучали\n",
    ];
    for words in head {
        assert!(first.contains(words), "{words} — {first}");
    }
    assert!(rows(&first).starts_with("| 0:0"), "{first}");
    assert!(!first.contains("Секретик"), "{first}");

    trip.app.exit_scene();
    assert!(trip.app.diary.is_none());
    let last = page(&trip);
    assert!(rows(&last).ends_with(" | вышел из мира |"), "{last}");
    // У каждого входа в мир запись своя, даже если вошли в ту же секунду.
    enter(&mut trip);
    enter(&mut trip);
    assert_eq!(files(&trip).len(), 3);
}

/// По записи с телефона видно, хватает ли ему скорости: под сводкой — за сколько рисовались кадры.
#[test]
fn the_run_tells_how_fast_the_frames_were_drawn() {
    let mut trip = watched("record-speed", Device::Keys);
    enter(&mut trip);
    let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
    for _ in 0..20 {
        trip.live(0.05);
        trip.app.render(&mut pixels);
    }
    trip.app.exit_scene();
    let page = page(&trip);
    let (_, below) = page.split_once("\nИтог: ").unwrap();
    let (_, speed) = below
        .split_once("\nСкорость, кадров 20:\n\n- От кадра до кадра: обычно до ")
        .expect("скорость под сводкой");
    for row in [
        "\n- Шаг мира: обычно ",
        "\n- Рисунок: обычно ",
        ", 95 из ста ",
    ] {
        assert!(speed.contains(row), "{speed}");
    }
    // Те же цифры — в отчёте «Нашёл ошибку?», и язык в нём назван, даже если его не выбирали.
    trip.app.ask_report();
    let report = trip.app.asks_report().unwrap();
    assert!(
        report.contains("\nСкорость, кадров 20:\nОт кадра до кадра: "),
        "{report}"
    );
    assert!(
        report.contains("; играет клавиатурой и мышью; язык ru\n"),
        "{report}"
    );
}

/// Мира, где не пробыли и секунды, в записях нет: ребёнок ткнул не туда и сразу вышел.
#[test]
fn a_glance_leaves_no_file() {
    let mut trip = watched("record-glance", Device::Keys);
    enter(&mut trip);
    trip.app.exit_scene();
    let player = worlds::player(&trip.app.profile, trip.app.home);
    trip.app
        .start_world(GameWorld::new(7, Biome::Snow, player), None);
    trip.live(0.2);
    trip.app.exit_scene();
    assert!(page(&trip).contains("номер 31337"));
}

#[test]
fn a_crash_takes_only_the_last_second() {
    let mut trip = watched("record-crash", Device::Keys);
    enter(&mut trip);
    let early = page(&trip);
    trip.press(Action::Bag);
    trip.live(4.);
    trip.press(Action::Bag);
    trip.live(1.5);
    let late = page(&trip);
    assert!(rows(&late).starts_with(rows(&early)), "{early}{late}");
    assert!(rows(&late).contains("окно «рюкзак» — 0:04"), "{late}");
    // Новостей нет — сводка всё равно не отстаёт больше чем на минуту.
    trip.live(61.);
    let summary = |page: &str| page.split_once("\nИтог: ").unwrap().1.to_string();
    assert_ne!(summary(&late), summary(&page(&trip)));
}

/// На паузе мир стоит, и время прогона тоже, а записанное раньше всё равно ложится на диск.
#[test]
fn a_pause_does_not_grow_the_run() {
    let mut trip = watched("record-pause", Device::Keys);
    enter(&mut trip);
    trip.press(Action::Close);
    assert!(trip.scene().is_paused());
    trip.live(1.5);
    let before = page(&trip);
    trip.live(70.);
    assert_eq!(page(&trip), before);
}

#[test]
fn a_hidden_window_is_a_line_and_not_a_minute() {
    let mut trip = watched("record-hidden", Device::Keys);
    enter(&mut trip);
    // Свернули и ещё раз переключились: отсутствие одно. Файл пишется сразу — дальше систему могут и выключить.
    trip.app.lost_focus().unwrap();
    trip.app.lost_focus().unwrap();
    let hidden = "окно игры в фоне (свернули, переключились или заблокировали экран)";
    assert_eq!(page(&trip).matches(hidden).count(), 1);
    let left = trip.app.diary.as_mut().unwrap().left.as_mut();
    *left.expect("запись ждёт") -= 600;
    trip.live(1.5);
    let page = page(&trip);
    let back = "окно игры снова перед глазами — было в фоне 10:0";
    assert!(rows(&page).contains(back), "{page}");
    assert!(page.contains("\nИтог: 0:03 игры, "), "{page}");
    assert!(page.contains(", окно в фоне 1 раз (10:0"), "{page}");
}

/// Телефон зовёт только `pause`: ребёнок ушёл в другое приложение, а игра открыла меню паузы.
#[test]
fn a_phone_call_is_a_line_too() {
    let mut trip = watched("record-phone", Device::Touch);
    enter(&mut trip);
    assert!(page(&trip).contains("; играет пальцами\n"));
    trip.app.pause().unwrap();
    assert!(trip.scene().is_paused());
    let hidden = page(&trip);
    assert!(
        rows(&hidden).ends_with("заблокировали экран) |"),
        "{hidden}"
    );
    trip.live(1.5);
    let back = page(&trip);
    assert!(rows(&back).contains("снова перед глазами"), "{back}");
}

/// Карта пути ложится рядом с записью, когда игру свернули и когда прогон кончился. С телефона её не достать.
#[test]
fn the_way_is_drawn_when_the_game_is_put_away() {
    let map_of = |trip: &Trip| {
        let map = files(trip)[0].to_string_lossy().replace(".md", "_map.png");
        PathBuf::from(map)
    };
    let mut trip = watched("record-map", Device::Keys);
    enter(&mut trip);
    let map = map_of(&trip);
    assert!(!map.exists() && !page(&trip).contains(PATH));
    let name = map.file_name().unwrap().to_string_lossy();
    let link = format!("{PATH}\n**Мурград**\n\n![Мурград]({name})\n");
    trip.app.lost_focus().unwrap();
    assert!(page(&trip).ends_with(&link), "{}", page(&trip));
    assert!(fs::read(&map).unwrap().starts_with(b"\x89PNG"));
    // Вернулся и играет дальше: карта пока прежняя, а кончит — будет новая.
    fs::remove_file(&map).unwrap();
    trip.live(1.5);
    assert!(!map.exists() && page(&trip).ends_with(&link));
    trip.app.exit_scene();
    assert!(map.exists() && page(&trip).ends_with(&link));

    let mut trip = watched("record-map-phone", Device::Touch);
    enter(&mut trip);
    trip.app.pause().unwrap();
    trip.app.exit_scene();
    assert!(!map_of(&trip).exists() && !page(&trip).contains(PATH));
}

#[test]
fn every_land_has_a_picture_of_its_own() {
    let trip = Trip::new("record-maps", Device::Keys);
    let folder = trip.app.records_folder();
    let charts = ["Мурград", "Снег"].map(|place| Chart {
        place: place.into(),
        file: place.into(),
    });
    assert_eq!(draw(&charts, &folder, "прогон"), "", "папки нет");
    fs::create_dir_all(&folder).unwrap();
    let links = "
**Мурград**

![Мурград](прогон_map.png)

**Снег**

![Снег](прогон_map_2.png)
";
    let words = draw(&charts, &folder, "прогон");
    assert_eq!(words.strip_prefix(PATH), Some(links));
    let second = fs::read(folder.join("прогон_map_2.png")).unwrap();
    assert_eq!(second, "Снег".as_bytes());
}

#[test]
fn closing_the_game_is_the_last_line() {
    let mut trip = watched("record-close", Device::Keys);
    enter(&mut trip);
    assert!(trip.app.close_requested().unwrap());
    let page = page(&trip);
    assert!(rows(&page).ends_with(" | закрыл игру |"), "{page}");
    // Крестик — не «свернули».
    assert!(!page.contains("в фоне"), "{page}");
}

/// Диск не пишет: игре это не помеха, а строки дождутся места.
#[test]
fn a_full_disk_does_not_stop_the_game() {
    let mut trip = watched("record-disk", Device::Keys);
    // Папку не создать: её имя занял файл.
    let folder = trip.app.records_folder();
    fs::write(&folder, "").unwrap();
    enter(&mut trip);
    let waits = trip.app.diary.as_ref().unwrap().rows.clone();
    assert!(waits.starts_with("# Прогон "), "{waits}");
    fs::remove_file(&folder).unwrap();
    trip.live(1.5);
    let page = page(&trip);
    assert!(page.starts_with(&waits), "{waits}{page}");
}

#[test]
fn the_last_record_is_the_newest_one() {
    let trip = Trip::new("record-latest", Device::Keys);
    let folder = trip.app.records_folder();
    assert_eq!(latest(&folder), None);
    let names = [
        "2026-12-29_18-02-11",
        "2026-12-29_18-02-11",
        "2026-12-28_23-59-59",
    ];
    for name in names {
        create(&folder, &mut name.into()).unwrap();
    }
    // Чужое взрослый мог положить сюда и сам.
    for name in ["заметки.md", "2027-01-01.txt"] {
        fs::write(folder.join(name), "").unwrap();
    }
    assert_eq!(latest(&folder).as_deref(), Some("2026-12-29_18-02-11_2.md"));
}

#[test]
fn the_stamp_is_the_clock_on_the_wall() {
    assert_eq!(stamp(0), "1970-01-01 00:00:00");
    assert_eq!(stamp(951_782_399), "2000-02-28 23:59:59");
    assert_eq!(stamp(951_782_400), "2000-02-29 00:00:00");
    assert_eq!(stamp(1_798_567_331), "2026-12-29 18:02:11");
}

#[test]
fn a_long_letter_loses_the_beginning_of_the_table() {
    let head = format!("# Прогон\n\n| время | событие |\n{RULE}");
    let end = "\nИтог: всё\n";
    let short = format!("{head}| 0:01 | прыгнул |\n{end}");
    assert_eq!(letter(short.clone()), short);
    let rows: String = (0..9000).map(|i| format!("| {i} | шаг |\n")).collect();
    let long = letter(format!("{head}{rows}{end}"));
    assert!(long.chars().count() < LETTER + 40);
    let gap = format!("{head}| … | начало не поместилось |\n| ");
    assert!(long.starts_with(&gap), "{}", &long[..200]);
    assert!(long.ends_with(&format!("| 8999 | шаг |\n{end}")));
}

/// С компьютера записи открывают папкой, с телефона последнюю отправляют.
#[test]
fn an_adult_takes_the_records() {
    let mut trip = watched("record-folder", Device::Keys);
    enter(&mut trip);
    trip.app.exit_scene();
    let records = trip.app.records();
    assert!(records.is_on && !records.is_phone);
    let name = records.last.expect("запись есть");
    assert!(files(&trip)[0].ends_with(&name));
    assert!(trip.app.show_records());
    let folder = trip.app.records_folder().to_string_lossy().into_owned();
    assert_eq!(trip.app.asks_link(), Some(folder));
    assert_eq!(trip.app.asks_link(), None);
    assert_eq!(trip.app.asks_share(), None);

    let mut trip = watched("record-send", Device::Touch);
    assert!(!trip.app.show_records(), "записей ещё нет");
    enter(&mut trip);
    trip.app.exit_scene();
    assert!(trip.app.records().is_phone);
    assert!(trip.app.show_records());
    let words = trip.app.asks_share().expect("запись уходит письмом");
    assert_eq!(words, page(&trip));
    assert_eq!(trip.app.asks_link(), None);
}
