//! Доска хозяйства в проверках: `_read_board` из tools/work_reference.gd складывает её в такие же строки.

use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    world::{
        work::{Deal, Entry, Row, Tone},
        Card, FairAct, GameWorld,
    },
};
use std::collections::BTreeMap;

/// Спросить так, будто прилавка у котика нет, а его рецепт закрыт: о прилавке, который лежит в рюкзаке или
/// который пора сделать, доска говорит нарочно иначе, чем игра. Её новые слова держит tests/farm_board.rs.
fn without_stall<T>(world: &mut GameWorld, ask: impl FnOnce(&mut GameWorld) -> T) -> T {
    let kept = (world.bag.clone(), world.team);
    let slots = world.bag.slots.iter_mut();
    for slot in slots.filter(|slot| slot.item == Item::STALL) {
        *slot = Stack::EMPTY;
    }
    let seen = world.bag.seen;
    world.bag.seen = seen.iter().filter(|&item| item != Item::STALL).collect();
    world.team.helped_village = false;
    let answer = ask(world);
    (world.bag, world.team) = kept;
    answer
}

/// Сверить доску целиком: итог, разделы и строки.
pub fn compare_board(when: &str, expected: &Variant, world: &mut GameWorld) -> usize {
    let Some(Variant::PackedStringArray(godot)) = expected.get("board") else {
        panic!("{when}: доски в выгрузке нет");
    };
    let rust = without_stall(world, |world| board_lines(world));
    let pairs = godot.iter().zip(&rust);
    let first = pairs.take_while(|(godot, rust)| godot == rust).count();
    if first == godot.len() && first == rust.len() {
        return 0;
    }
    let line = |lines: &[String]| lines.get(first).cloned().unwrap_or("нет строки".into());
    let (godot, rust) = (line(godot), line(&rust));
    eprintln!("{when}, доска, строка {first}\n  Godot {godot}\n  Rust  {rust}");
    1
}

/// Посчитать строки доски по разделам и сколько из них зовут хозяина.
pub fn count_rows(world: &GameWorld, rows: &mut BTreeMap<&'static str, usize>) {
    let board = world.farm_board();
    for section in &board.sections {
        *rows.entry(section.title).or_default() += section.rows.len();
    }
    *rows.entry("зовут").or_default() += board.calls().count();
}

fn board_lines(world: &GameWorld) -> Vec<String> {
    let board = world.farm_board();
    let head = format!("звёзд {}, пусто {}", board.stars, u8::from(board.is_empty));
    let summary = board.summary.iter().map(|(tone, words)| {
        let tone = match tone {
            Tone::Stars => "stars",
            Tone::Plain => "plain",
            Tone::Works => "ok",
            Tone::Asks => "ask",
            Tone::Dim => "dim",
            Tone::Gold => "gold",
        };
        format!("{tone}: {words}")
    });
    let sections = board.sections.iter().flat_map(|section| {
        let title = format!("{} · {}", section.title, section.note);
        let rows = section.rows.iter().map(|row| row_line(world, row));
        [title].into_iter().chain(rows)
    });
    [head].into_iter().chain(summary).chain(sections).collect()
}

fn row_line(world: &GameWorld, row: &Row) -> String {
    let icon = row.icon.map_or(-1, |item| item.0.into());
    let way = Some(row).filter(|row| row.shows_way());
    let way = way.and_then(|row| world.call_way(row)).unwrap_or_default();
    let deal = row.deal.map_or(String::new(), |deal| match deal {
        Deal::Lesson { name, stars } => format!("teach {}", name | stars << 4),
        Deal::Feast => "feast 1".into(),
        Deal::Fair(act) => {
            let (act, target) = act_number(act);
            format!("act {act} target {target}")
        }
    });
    let strip = row.strip.iter().map(|(entry, stamp)| match entry {
        Entry::Ware(item) => format!("{}:{}", item.0, *stamp as u8),
        Entry::Land(land) => format!("{}:{}", land.id(), *stamp as u8),
    });
    let strip = strip.collect::<Vec<_>>().join(" ");
    let (mark, daily) = (row.mark as u8, u8::from(row.is_daily));
    let (name, text, count) = (&row.name, &row.text, &row.count);
    let (title, key) = (row.title(), row.call_key());
    format!("  {icon} {mark} «{name}» {text} | {count} | {way} | {title} | {key} | {daily} {deal} {strip}")
}

/// Дело на ярмарке числами игры: `Act` и его цель.
pub fn act_number(act: FairAct) -> (i64, i64) {
    match act {
        FairAct::Join => (1, 0),
        FairAct::Focus(lane) => (3, lane as i64),
        FairAct::Invite(id) => (4, id.into()),
        FairAct::Accept(id) => (5, id.into()),
        FairAct::Peace(id) => (6, id.into()),
        FairAct::Trade => (7, 0),
        FairAct::Raid(id) => (8, id.into()),
        FairAct::AllowRaids(allow) => (9, allow.into()),
    }
}

/// Сколько зовут, звенит ли колокольчик и карточки дороги и ближайшего зова (`_listen` в инструменте).
/// Часы журнала и HUD идут в пятнадцать раз быстрее двора.
pub fn listen(world: &mut GameWorld, is_seen: bool) -> String {
    let leads = |card: &Card| ["Зовёт", "Дорога"].contains(&card.text.split(':').next().unwrap());
    without_stall(world, |world| {
        let rings = u8::from(world.note_calls(0.25, is_seen));
        let asks = world.calls.board.calls().count();
        let cards = [world.now(false).filter(leads), world.call_card()];
        let [way, near] = cards.map(|card| card.map_or(String::new(), |card| card_line(&card)));
        format!("{asks} {rings} | {way} | {near}")
    })
}

fn card_line(card: &Card) -> String {
    let icon = Some(card.icon).filter(|&icon| icon != Item::NONE);
    let icon = icon.map_or(-1, |icon| icon.0.into());
    let at = card
        .at
        .map_or(String::new(), |at| format!("({:?}, {:?})", at.x(), at.y()));
    format!("{icon} «{}» {} {at}", card.text, card.title)
}

/// Куда на этом кадре взлетели ракеты праздника и какие они.
pub fn salutes(world: &GameWorld) -> impl Iterator<Item = Variant> + '_ {
    world.fireworks.iter().filter_map(|firework| {
        let (at, look) = firework.salute()?;
        let at = Variant::Vector2([at.x, at.y]);
        Some([at, Variant::Int(look?)].into_iter().collect())
    })
}
