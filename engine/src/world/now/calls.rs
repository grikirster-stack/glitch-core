//! Зовы хозяйства (`HUD._note_calls`, `lead_to_call` и `lead_to_row` из scripts/ui/hud.gd). Строки «?»
//! [доски](crate::world::work::Board) зовут хозяина. На новый зов звенит колокольчик, и карточка «Сейчас»
//! двадцать секунд ведёт к тому, кто зовёт. К остальным постройкам она ведёт, когда попросят.

use super::{apart, middle, Card};
use crate::{
    catalog::Item,
    sound::Sound,
    world::{
        work::{Board, Mark, Row},
        GameWorld,
    },
    worldgen::Cell,
};
use alloc::{collections::BTreeMap, format, string::String, vec::Vec};

/// Доску перечитывают раз в столько секунд: пока на неё смотрят и пока нет.
const SEEN: f64 = 0.5;
const UNSEEN: f64 = 2.0;
/// Первые секунды в мире колокольчик молчит: с этими зовами мир загрузился.
const MUTE: f64 = 6.0;
/// Пять зовов разом — один звонок.
const GAP: f64 = 6.0;
/// Кто зовёт ближе стольких клеток, тот и так на виду.
const NEAR: i32 = 14;
/// Зов без места дальше любой клетки.
const NOWHERE: i32 = 1 << 29;
/// Пропавший зов помнят столько секунд. Вернулся раньше — это тот же зов, он мигает.
const FORGET: f64 = 30.0;
/// Столько секунд карточка ведёт к постройке.
const LEAD: f64 = 20.0;

#[derive(Debug)]
pub struct Calls {
    /// Доска, какой её прочли в последний раз, и сколько секунд назад.
    pub board: Board,
    age: f64,
    /// Зовы, о которых колокольчик уже знает, и сколько секунд их нет на доске.
    known: BTreeMap<String, f64>,
    /// Слова зовов, которые звенели, и в какой день: некоторым хватит раза в день.
    rang: BTreeMap<String, i64>,
    /// Сколько ещё молчать после входа в мир и после звонка.
    mute: f64,
    gap: f64,
    /// Чей зов на карточке и какую постройку выбрали на доске. У обоих — сколько ещё к ним вести.
    call: (String, f64),
    place: (String, Option<Cell>, f64),
}

impl Default for Calls {
    fn default() -> Self {
        Self {
            board: Board {
                is_empty: true,
                stars: 0,
                summary: Vec::new(),
                door: None,
                sections: Vec::new(),
            },
            age: 0.0,
            known: BTreeMap::new(),
            rang: BTreeMap::new(),
            mute: MUTE,
            gap: 0.0,
            call: Default::default(),
            place: Default::default(),
        }
    }
}

impl Calls {
    /// Сколько построек зовёт хозяина.
    pub fn count(&self) -> usize {
        self.board.calls().count()
    }
}

/// Карточка о строке доски.
fn card_of(way: &str, title: &str, row: &Row) -> Card {
    let icon = row.icon.unwrap_or(Item::NONE);
    Card::new(format!("{way}: {title}"), icon, row.cell.map(middle)).titled(&row.text)
}

fn call_card(row: &Row) -> Card {
    let who = row.name.split(" · ").next().unwrap_or_default();
    card_of("Зовёт", who, row)
}

impl GameWorld {
    /// Перечитать доску: на неё смотрят.
    pub fn refresh_board(&mut self) {
        self.calls.board = self.farm_board();
    }

    /// Прошло `passed` секунд: перечитать доску, если пора, и послушать, кто зовёт. `is_seen` — на доску
    /// смотрят. `true` — прозвенел колокольчик.
    pub fn note_calls(&mut self, passed: f64, is_seen: bool) -> bool {
        self.calls.age += passed;
        if self.calls.age >= if is_seen { SEEN } else { UNSEEN } {
            self.calls.age = 0.0;
            self.refresh_board();
        }
        if self.is_workshop() || self.is_story() {
            return false; // Там хозяйство никого не зовёт.
        }
        let (here, day) = (self.here(), self.clock.day);
        let calls = &mut self.calls;
        let is_quiet = calls.mute > 0.0;
        let waits = [&mut calls.mute, &mut calls.gap];
        for wait in waits
            .into_iter()
            .chain([&mut calls.call.1, &mut calls.place.2])
        {
            *wait = (*wait - passed).max(0.0);
        }
        // Из нескольких новых зовов звенит ближний.
        let mut known = BTreeMap::new();
        let mut ring = None;
        let mut least = i32::MAX;
        for row in calls.board.calls() {
            let key = row.call_key();
            let is_told = is_quiet
                || calls.known.contains_key(&key)
                || row.is_daily && calls.rang.get(&row.text) == Some(&day);
            let far = row.cell.map_or(NOWHERE, |cell| apart(cell, here));
            if !is_told && far >= NEAR && far < least {
                least = far;
                ring = Some((key.clone(), row.text.clone()));
            }
            known.insert(key, 0.0);
        }
        for (key, gone) in core::mem::take(&mut calls.known) {
            let gone = gone + passed;
            if gone < FORGET {
                known.entry(key).or_insert(gone);
            }
        }
        calls.known = known;
        let Some((key, words)) = ring.filter(|_| calls.gap <= 0.0) else {
            return false;
        };
        calls.gap = GAP;
        calls.rang.insert(words, day);
        calls.call = (key, LEAD);
        self.hear(Sound::GondolaBell, -9.0, 1.25);
        true
    }

    /// Показать дорогу к постройке с этой строки доски. `false` — у строки нет места, или она зовёт в
    /// мастерской: там никому лапа хозяина не нужна.
    pub fn show_way(&mut self, row: &Row) -> bool {
        let asks = row.mark == Mark::Asks;
        if row.cell.is_none() || asks && self.is_workshop() {
            return false;
        }
        let calls = &mut self.calls;
        (calls.call.1, calls.place.2) = (0.0, 0.0);
        if asks {
            calls.call = (row.call_key(), LEAD);
        } else {
            calls.place = (row.name.clone(), row.cell, LEAD);
        }
        true
    }

    /// Дорога к тому, кто только что позвал, или к постройке, которую выбрали на доске.
    pub(super) fn lead_card(&mut self) -> Option<Card> {
        let calls = &mut self.calls;
        let (key, left) = &calls.call;
        let mut asks = calls.board.calls().filter(|_| *left > 0.0);
        if let Some(row) = asks.find(|row| row.call_key() == *key) {
            return Some(call_card(row));
        }
        let (name, cell, left) = &mut calls.place;
        if *left <= 0.0 {
            return None;
        }
        // Строка могла смениться: работник ушёл, заказ набран. Тогда годится любая о той же постройке.
        let sections = calls.board.sections.iter();
        let rows = sections.flat_map(|section| &section.rows);
        let rows: Vec<&Row> = rows.filter(|row| row.cell == *cell).collect();
        let row = rows.iter().find(|row| row.name == *name).or(rows.first());
        let Some(row) = row else {
            *left = 0.0; // Постройку сняли.
            return None;
        };
        Some(card_of("Дорога", row.title(), row))
    }

    /// Ближайший из тех, кто зовёт: к нему карточка ведёт, когда дел поважнее нет.
    pub fn call_card(&self) -> Option<Card> {
        let here = self.here();
        let steps = |row: &&Row| {
            let away = |cell: Cell| (cell.x - here.x).abs() + (cell.y - here.y).abs();
            row.cell.map_or(NOWHERE, away)
        };
        self.calls.board.calls().min_by_key(steps).map(call_card)
    }
}
