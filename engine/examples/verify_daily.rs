//! Сверка мира дня со свежей выгрузкой tools/daily_reference.gd: календарь, край и задание каждого дня, а потом сами
//! миры — какие задания в них выполнимы, какое досталось и что мир отвечает на каждое событие.
use mur_glitch_core::{
    daily::{Date, Task, TASKS},
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    world::{Firework, GameWorld, Player},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let dump = Variant::decode(&file).expect("Эталон не читается");
    let days = dump.list("days");
    days.iter().for_each(check_day);
    let numbers = match dump.get("numbers") {
        Some(Variant::PackedInt64Array(numbers)) => numbers,
        other => panic!("числа {other:?}"),
    };
    for (&number, known) in numbers.iter().zip(dump.list("known")) {
        let date = Date::of_world(number);
        assert_eq!(date.is_some(), *known == true.into(), "{number} — дата?");
        assert!(date.is_none_or(|date| date.number() == number), "{number}");
    }
    let worlds = dump.list("worlds");
    let events: usize = worlds.iter().map(check_world).sum();
    println!(
        "Мир дня Godot и Rust совпал: дней {}, чисел {}, миров {}, событий {events}",
        days.len(),
        numbers.len(),
        worlds.len()
    );
}

fn check_day(day: &Variant) {
    let day = day.as_array().unwrap();
    let int = |i: usize| day[i].as_int().unwrap();
    let text = |i: usize| day[i].as_str().unwrap();
    let date = Date::of_clock(int(0));
    let away = match date.land().id() {
        "meadow" => "",
        land => land,
    };
    let ours = (date.number(), date.yesterday().number());
    assert_eq!((int(1), int(2)), ours, "по часам {}", int(0));
    assert_eq!(Date::of_world(ours.0), Some(date));
    let ours = [away, date.task().key, &date.label(), &date.title()];
    assert_eq!([3, 4, 5, 6].map(text), ours, "{}", int(1));
}

/// Сколько событий сошлось.
fn check_world(case: &Variant) -> usize {
    let number = case.int("number", 0);
    let date = Date::of_world(number).unwrap();
    let new = GameWorld::of_day(date, PLAYER);
    let place = (new.land.seed, new.land.biome.id());
    assert_eq!(
        (case.int("seed", 0), case.text("biome", "")),
        place,
        "мир {number}"
    );
    let hello: Vec<_> = case
        .list("hello")
        .iter()
        .filter_map(Variant::as_str)
        .collect();
    assert_eq!(hello, new.daily_hello(), "мир {number}, начало");

    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
    for (task, can) in TASKS.iter().zip(case.list("can")) {
        let ours = world.can_do(task.goal);
        assert_eq!(*can == true.into(), ours, "мир {number}, «{}»", task.text);
    }
    let events = case.list("events");
    for (i, event) in events.iter().enumerate() {
        let [event, line, done, said, bursts] = event.as_array().unwrap() else {
            panic!("событие {event:?}");
        };
        let event = event.as_array().unwrap();
        world.said.clear();
        world.fireworks.clear();
        obey(&mut world, event);
        let what = format!("мир {number}, событие {i}, {event:?}");
        assert_eq!(line.as_str(), world.daily_line().as_deref(), "{what}");
        let is_done = world
            .daily_line()
            .is_some_and(|line| line.contains("выполнено: "));
        assert_eq!(*done == true.into(), is_done, "{what}");
        assert_eq!(said.as_str(), Some(&*world.said.join("\n")), "{what}");
        let fired: Vec<_> = world.fireworks.iter().map(burst).collect();
        assert_eq!(bursts.as_array().unwrap(), fired, "{what}");
    }
    let theirs = case.get("game").unwrap();
    let saved = world.save();
    let ours = saved.get("game").unwrap();
    for key in ["daily_key", "daily_have", "daily_done"] {
        assert_eq!(
            theirs.get(key),
            ours.get(key),
            "мир {number}, {key} в файле"
        );
    }
    events.len()
}

fn obey(world: &mut GameWorld, event: &[Variant]) {
    match event[0].as_str().unwrap() {
        "note" => {
            let task = Task::by_key(event[1].as_str().unwrap()).unwrap();
            world.note_task(task.goal);
        }
        "tally" => {
            let game = world.rest.get_mut("game").unwrap();
            game.set(event[1].as_str().unwrap(), event[2].clone());
        }
        "move" => {
            let Variant::Vector2([x, y]) = event[1] else {
                panic!("место {:?}", event[1]);
            };
            world.hero.position = Vec2 { x, y };
            world.hero.indoors = event[2] == true.into();
        }
        "check" => world.check_task(),
        name => panic!("что такое {name}"),
    }
}

fn burst(firework: &Firework) -> Variant {
    let Firework::Burst { at, look } = *firework else {
        panic!("не вспышка, а {firework:?}");
    };
    Variant::Array(vec![Variant::Vector2([at.x, at.y]), look.into()])
}
