//! Советы котику: дорога в Мурград, оборванные лучи, вода на лаве и полный рюкзак.
use super::{
    super::{
        hud,
        tests::{live, pier, terrace},
        words, Press, FULL_ROWS,
    },
    *,
};
use crate::{
    screen::{Device, Screen},
    tr::Lang,
};
use mur_glitch_core::{
    art::SIZE,
    catalog::{
        balance::{DUSK_START, NIGHT_END, NIGHT_START},
        Item,
    },
    inventory::Stack,
    notes::Feed,
    world::{Denial, Pace, Reply},
};

/// Прожить столько секунд. Ответ — что за это время появлялось в ленте и начинается с этих слов.
fn hear(scene: &mut Scene, seconds: f64, start: &str) -> Vec<String> {
    let shown = |scene: &Scene| -> Vec<String> {
        let notes = scene.notes.notes().iter();
        let lines = notes.map(|note| note.original().to_owned());
        lines.filter(|line| line.starts_with(start)).collect()
    };
    let (mut before, mut heard) = (shown(scene), Vec::new());
    for _ in 0..(seconds / 0.1).round() as usize {
        live(scene, 0.11);
        let now = shown(scene);
        heard.extend(now.iter().filter(|line| !before.contains(line)).cloned());
        before = now;
    }
    heard
}

/// Поставить котика в стольких клетках правее середины Мурграда.
fn stand(scene: &mut Scene, right: i32) {
    let cell = scene.world.land.village.as_ref().unwrap().cell;
    let at = center((cell.x + right, cell.y - 1));
    scene.world.hero.teleport(at);
}

/// Сперва котик осматривается, потом ему показывают дорогу — один раз.
#[test]
fn the_way_to_the_village_is_told_once_after_a_look_around() {
    let mut scene = terrace();
    let way = "Котики Мурграда";
    assert_eq!(hear(&mut scene, 11., way), Vec::<String>::new());
    let heard = hear(&mut scene, 2., way);
    assert_eq!(heard.len(), 1, "{heard:?}");
    assert_eq!(hear(&mut scene, 15., way), Vec::<String>::new());
    // Прилетел в другой край — дорога там другая.
    scene.arrive();
    assert_eq!(hear(&mut scene, 13., way).len(), 1);
}

#[test]
fn nobody_is_called_away_from_the_workshop() {
    let mut scene = terrace();
    scene.world.clock.pace = Pace::Workshop;
    assert_eq!(
        hear(&mut scene, 13., "Котики Мурграда"),
        Vec::<String>::new()
    );
}

/// Всё ближе — всё громче, а назад тише уже не станет.
#[test]
fn purring_is_heard_nearby_and_only_once() {
    let mut scene = terrace();
    let mut felt = Vec::new();
    for right in [-90, -50, -20, -50, 20] {
        stand(&mut scene, right);
        let warm = hear(&mut scene, 0.4, "Слышно мурчание!").len();
        felt.push((warm, scene.way.felt));
    }
    let (warm, hot) = (Some(Warmth::Warm), Some(Warmth::Hot));
    assert_eq!(felt, [(0, None), (1, warm), (0, hot), (0, hot), (0, hot)]);
}

/// В первые ночи новенькому каждый раз говорят, что бояться нечего, и красных уголков у него нет. Кончились они —
/// один раз говорят, что теперь пора беречься.
#[test]
fn a_newcomer_hears_about_his_quiet_nights() {
    let (new, own) = ("Ты тут новенький", "Ты тут уже свой");
    let mut scene = terrace();
    let is_red = |scene: &mut Scene| {
        let wide = scene.shape.size.0;
        scene.shot()[(2 * wide + 2) as usize] == 0xff00_0000 | hud::DANGER
    };
    scene.world.hero.quiet = 2;
    scene.world.clock.time = 0.5;
    assert_eq!(hear(&mut scene, 1., new), Vec::<String>::new());
    for left in [1, 0] {
        scene.world.clock.time = DUSK_START;
        assert_eq!(hear(&mut scene, 1., new).len(), 1, "{left}");
        scene.world.clock.time = NIGHT_START;
        assert_eq!(hear(&mut scene, 1., new), Vec::<String>::new());
        assert!(!is_red(&mut scene));
        scene.world.clock.time = NIGHT_END - 0.0001;
        let words = hear(&mut scene, 1., own).len();
        assert_eq!(
            (scene.world.hero.quiet, words),
            (left, 1 - usize::from(left))
        );
        // К следующему вечеру лента уже другая, а окно с подарком рассвета закрыли.
        scene.notes = Feed::default();
        scene.open_gift();
        scene.pause = None;
    }
    // Дальше он как все.
    scene.world.clock.time = DUSK_START;
    assert_eq!(hear(&mut scene, 1., "Ты тут"), Vec::<String>::new());
    scene.world.clock.time = NIGHT_START;
    live(&mut scene, 1.);
    assert!(is_red(&mut scene));
}

fn stone(scene: &mut Scene, x: i32, y: i32, tile: Tile) {
    scene.world.set_tile(x, y, tile.0);
}

/// Горелка светит вправо: сперва до сирены, потом в камень перед ней.
#[test]
fn a_beam_that_falls_short_says_who_is_left_in_the_dark() {
    let mut scene = terrace();
    let burner = Cell { x: 102, y: 8 };
    scene.world.build(Machine::Burner, burner).unwrap();
    let i = scene.world.building_at(burner).unwrap();
    scene.world.feed(i, Stack::new(Item::COAL, 9));
    let siren = Cell { x: 108, y: 8 };
    scene.world.build(Machine::Siren, siren).unwrap();
    let (wall, short) = ("Луч упёрся в стену", "Свет не дотянулся");
    assert_eq!(hear(&mut scene, 4., wall), Vec::<String>::new());

    stone(&mut scene, 107, 8, Tile::STONE);
    let dark = [format!("{wall}. Сирена теряет свет")];
    assert_eq!(hear(&mut scene, 1., wall), dark);
    // Камень убрали и вернули: об этом обрыве уже сказано.
    stone(&mut scene, 107, 8, Tile::AIR);
    live(&mut scene, 1.);
    stone(&mut scene, 107, 8, Tile::STONE);
    assert_eq!(hear(&mut scene, 1., wall), Vec::<String>::new());
    stone(&mut scene, 107, 8, Tile::AIR);
    live(&mut scene, 1.);

    // Просто о стене и просто о длине луча говорим по разу: дальше видно и так.
    for x in [104, 105] {
        stone(&mut scene, x, 8, Tile::STONE);
        let heard = hear(&mut scene, 1., wall);
        let words = (x == 104).then(|| wall.to_owned());
        assert_eq!(heard, Vec::from_iter(words), "{x}");
        stone(&mut scene, x, 8, Tile::AIR);
        live(&mut scene, 14.);
    }
    let high = Cell { x: 80, y: 3 };
    scene.world.build(Machine::Burner, high).unwrap();
    let i = scene.world.building_at(high).unwrap();
    scene.world.feed(i, Stack::new(Item::COAL, 9));
    assert_eq!(hear(&mut scene, 1., short), [short.to_owned()]);
}

/// Мир только открылся, и в нём уже есть оборванные лучи: о них молчим.
#[test]
fn old_ends_of_beams_are_no_news() {
    let mut scene = terrace();
    let burner = Cell { x: 102, y: 8 };
    scene.world.build(Machine::Burner, burner).unwrap();
    let i = scene.world.building_at(burner).unwrap();
    scene.world.feed(i, Stack::new(Item::COAL, 9));
    stone(&mut scene, 105, 8, Tile::STONE);
    assert_eq!(hear(&mut scene, 20., "Луч упёрся"), Vec::<String>::new());
}

/// Вылил ведро на лаву — игра один раз объясняет, что вышло.
#[test]
fn water_on_lava_is_explained_once() {
    let (mut scene, _) = pier(4.);
    for x in 103..109 {
        for y in 14..17 {
            stone(
                &mut scene,
                x,
                y,
                if y == 16 { Tile::LAVA } else { Tile::AIR },
            );
        }
    }
    live(&mut scene, 1.);
    let mut heard = Vec::new();
    for _ in 0..2 {
        scene.world.bag.slots[0] = Stack::new(Item::BUCKET_WATER, 1);
        let (left, top) = scene.corner();
        let press = Press {
            at: (104 * SIZE + 8 - left, 14 * SIZE + 8 - top),
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        assert_eq!(scene.world.bag.selected_stack().item, Item::BUCKET);
        heard.extend(hear(&mut scene, 6., "Пш-ш!"));
    }
    assert_eq!(heard.len(), 1, "{heard:?}");
}

/// Каждый совет звучит на языке игрока, и на телефоне его видно до последнего слова.
#[test]
fn hints_speak_every_language() {
    let mut scene = terrace();
    let phone = Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    };
    scene.fit(phone.frame(), Device::Touch);
    scene.play_with(Device::Touch);
    let width = scene.letters();
    let is_whole = |text: &str| {
        let feed = |text: &str| {
            let mut feed = Feed::default();
            feed.notify(text, width, FULL_ROWS);
            feed
        };
        let parts = feed(text);
        let mut parts = parts.notes().iter().map(|note| feed(&note.text));
        parts.all(|part| part.layout(width, FULL_ROWS, FULL_ROWS).shown == 1)
    };
    assert!(is_whole("Мяу!") && !is_whole(&"мяу ".repeat(40)));
    let world = &mut scene.world;
    let mut lines = vec![words::crammed(world)];
    world
        .bag
        .set_open(mur_glitch_core::inventory::Inventory::SIZE);
    lines.push(words::crammed(world));
    lines.push(words::reply(world, Reply::Mourned, 0, false));
    let held = [
        Item::PYLON,
        Item::STATUE,
        Item::GOAL,
        Item::HOOP,
        Item::SCOREBOARD,
    ];
    lines.extend(held.map(|item| words::denial(world, Denial::Cramped, item)));
    lines
        .push("Пш-ш! Вода остужает лаву в камень и уходит паром: ведра хватает на 4 клетки".into());
    for what in ["Луч упёрся в стену", "Свет не дотянулся"] {
        lines.push(what.into());
        let sinks = ["Маяк", "Сирена", "Ядро", "Приёмник"].into_iter();
        lines.extend(sinks.map(|name| format!("{what}. {name} теряет свет")));
    }
    for side in ["направо →", "← налево"] {
        let homes = [
            "Котики Мурграда ждут тебя: иди {} по табличкам",
            "Котики Мурграда живут на острове в небе: иди {} по табличкам, у последней лезь вверх по лиане ↑",
            "Котики Мурграда живут на острове в небе: иди {} по табличкам и смотри вверх ↑",
            "Котики Мурграда живут глубоко под землёй: иди {} по табличкам, у последней лезь вниз по лиане ↓",
            "Котики Мурграда живут глубоко под землёй: иди {} по табличкам, у последней копай вниз ↓",
        ];
        for home in homes.map(|home| home.replace("{}", side)) {
            lines.push(format!("Мурград прилетел следом! {home}"));
            lines.push(home);
        }
    }
    lines.push("Мурград прилетел следом — вон его домики!".into());
    for side in ["наверху ↑", "внизу ↓", "справа →", "← слева"] {
        lines.push(format!("Слышно мурчание! Мурград где-то {side}"));
        lines.push(format!("Совсем рядом! Мурград {side}"));
    }
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in &lines {
        if !is_whole(line) {
            left.push(format!("не помещается: {line}"));
        }
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).say(line);
            if !shown
                .as_deref()
                .is_some_and(|words| !is_russian(words) && is_whole(words))
            {
                left.push(format!("{code}: {line} → {shown:?}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}
