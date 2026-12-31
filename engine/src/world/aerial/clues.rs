//! Дело «Кто стучит?»: какие снимки уже висят на доске улик, раскрыто ли дело и где она стоит. Рисунок и разговоры — в
//! [`crate::aerial`].
//!
//! Снимок вешают из письма, которое сложили целиком. Принёс котик сразу несколько — их вешают по одному, и каждую
//! версию Кира слышно. Клеток доска, как и сами радисты, не занимает.

use super::{GameWorld, STEP};
use crate::{
    aerial::{case_skit, skit, CaseTalk, Site, Yarn, CASE_TALKS, ROLLS, SHOTS},
    body::{center, TILE},
    catalog::Tile,
    echo::song::{pitch, SCALE},
    godot::Variant,
    math::Vec2,
    seven::LANDS,
    sound::Sound,
    state::State,
    terrain::{Biome, WIDTH},
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Середина доски от мачты: справа от Кира, а занято там — слева от Тима. Ближе — раньше.
const SIDES: [i32; 6] = [4, 5, 6, -6, -7, -8];
/// Столбцов по обе стороны от середины и клеток над травой.
const WIDE: i32 = 1;
const TALL: i32 = 3;
/// До доски достаёт клавиша E.
const REACH: f64 = 40.0;
/// Середина доски над травой.
const MIDDLE: f64 = 16.0;
/// Столько секунд висит снимок, который повесили давно.
const OLD: f64 = 60.0;

/// Доска улик одной игры.
#[derive(Clone, Debug, Default, State)]
pub struct Case {
    /// Кир открыл дело: доска стоит.
    is_open: bool,
    /// Края, чьи снимки висят, по порядку.
    pins: Vec<u8>,
    /// Нитка замкнулась. И клубок нашёлся: его показали в театре.
    is_solved: bool,
    is_ball_found: bool,
    /// Клетка над травой под серединой доски. `None` — её нет, или встать негде.
    place: Option<Cell>,
    /// Сколько секунд назад повесили последний снимок, а нет ни одного — поставили доску.
    age: f64,
}

impl Case {
    /// Из раздела радистов.
    pub(super) fn read(file: &Variant) -> Self {
        let mut pins = Vec::new();
        for land in file.list("pins").iter().filter_map(Variant::as_int) {
            let land = u8::try_from(land).ok();
            let land = land.filter(|&land| usize::from(land) < SHOTS && !pins.contains(&land));
            pins.extend(land);
        }
        let stage = file.int("case", 0);
        Self {
            is_open: stage > 0,
            is_solved: stage > 1 && pins.len() == SHOTS,
            is_ball_found: stage > 2,
            pins,
            place: None,
            age: OLD,
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        if !self.is_open {
            return;
        }
        let stage = 1 + i64::from(self.is_solved) + i64::from(self.is_solved && self.is_ball_found);
        file.set("case", stage);
        if !self.pins.is_empty() {
            let pins = self.pins.iter().map(|&land| i64::from(land));
            file.set("pins", Variant::from_iter(pins));
        }
    }

    /// Чьи снимки висят, по порядку.
    pub fn pins(&self) -> &[u8] {
        &self.pins
    }

    pub fn is_open(&self) -> bool {
        self.is_open
    }

    pub fn is_solved(&self) -> bool {
        self.is_solved
    }

    pub fn age(&self) -> f64 {
        self.age
    }

    pub(super) fn tick(&mut self) {
        self.age = (self.age + STEP).min(OLD);
    }

    /// Разговор у доски начался — и на ней уже всё, о чём в нём говорят.
    pub(super) fn note(&mut self, talk: CaseTalk) {
        match talk {
            CaseTalk::Opens => (self.is_open, self.age) = (true, 0.0),
            CaseTalk::Letter(land) => {
                self.pins.push(land);
                self.age = 0.0;
            }
            CaseTalk::Solved(is_late) => {
                (self.is_solved, self.is_ball_found) = (true, is_late);
            }
            CaseTalk::Ball => self.is_ball_found = true,
        }
    }

    /// Стоит ли доска в этом столбце или вплотную к нему.
    pub(super) fn is_by(&self, x: i32) -> bool {
        let place = self.place.map(|place| (place.x - x).abs());
        place.is_some_and(|away| away <= WIDE + 1)
    }
}

impl GameWorld {
    /// О чём теперь говорят у доски. `None` — новых улик нет.
    pub(super) fn case_talk(&self) -> Option<CaseTalk> {
        let case = &self.aerial.case;
        if !case.is_open {
            return Some(CaseTalk::Opens);
        }
        let is_tale_seen = self.afar.theater.has_shown();
        if let Some(land) = self.waiting_clue() {
            Some(CaseTalk::Letter(land))
        } else if case.pins.len() == SHOTS && !case.is_solved {
            Some(CaseTalk::Solved(is_tale_seen))
        } else {
            let is_found = case.is_solved && !case.is_ball_found && is_tale_seen;
            is_found.then_some(CaseTalk::Ball)
        }
    }

    /// Первое по порядку письмо, которое сложили, а Киру ещё не показали.
    pub fn waiting_clue(&self) -> Option<u8> {
        let pins = &self.aerial.case.pins;
        let mut lands = (0..SHOTS as u8).filter(|land| !pins.contains(land));
        lands.find(|&land| self.diary.is_whole(land))
    }

    /// Ждать следующего дня незачем: письмо уже здесь, или нитка только что замкнулась. А открыть само дело успеют и
    /// завтра.
    pub(super) fn has_case_news(&self) -> bool {
        self.waiting_clue().is_some() || self.aerial.case.is_open && self.case_talk().is_some()
    }

    /// Доска встала, снимок повесили: стук дерева и нота того, кто написал письмо.
    pub(super) fn sound_case(&mut self, site: Site, talk: CaseTalk) {
        let at = self.clue_board().map_or(site.root(), |(at, _)| at);
        match talk {
            CaseTalk::Opens => self.hear_from(at, Sound::PlaceMachine, -8.0, 0.95..=1.05),
            CaseTalk::Letter(land) => {
                self.hear_from(at, Sound::Place, -8.0, 1.2..=1.3);
                let home = Biome::ALL[usize::from(land) + 1];
                let seat = LANDS.iter().position(|&at| at == home).unwrap_or_default();
                self.hear_from(at, Sound::KnockDing, -10.0, 2.0 * pitch(SCALE[seat]));
            }
            CaseTalk::Solved(_) => self.hear_from(at, Sound::KnockPurr, -4.0, 0.8),
            CaseTalk::Ball => {}
        }
    }

    /// Где клубок: дело раскрыли — и он укатывается, пока Тим записывает.
    pub fn yarn(&self) -> Yarn {
        if !self.aerial.case.is_solved {
            return Yarn::Hangs;
        }
        let solved = [false, true].map(|is_late| case_skit(CaseTalk::Solved(is_late).number()));
        let play = self.aerial.play.filter(|play| solved.contains(&play.skit));
        let Some(play) = play else {
            return Yarn::Gone;
        };
        let rolls = ROLLS[usize::from(play.skit == solved[1])];
        if play.line < rolls {
            return Yarn::Hangs;
        }
        let before: f64 = skit(play.skit)[rolls..play.line]
            .iter()
            .map(|line| line.lasts())
            .sum();
        Yarn::Rolls(before + play.age)
    }

    // ------------------------------------------------------------------ МЕСТО

    /// Доска стоит рядом с радистами и переезжает вместе с ними.
    pub(super) fn settle_case(&mut self) {
        let site = self.aerial.site.filter(|_| self.aerial.case.is_open);
        let lot = |site: Site| {
            let mut sides = SIDES.into_iter();
            sides.find_map(|right| self.case_lot(site, site.mast.x + right))
        };
        self.aerial.case.place = site.and_then(lot);
    }

    /// Встанет ли доска в этом столбце: под ножками твердь, а над ними пусто.
    fn case_lot(&self, site: Site, x: i32) -> Option<Cell> {
        let columns = x - WIDE..=x + WIDE;
        if *columns.start() < 1 || *columns.end() >= WIDTH as i32 - 1 {
            return None;
        }
        let y = columns.clone().map(|x| self.lawn(x)).min()?;
        let is_near = (y - site.mast.y).abs() <= 2;
        let top = y - TALL + 1;
        let is_clear = columns.clone().all(|x| {
            let floor = self.lawn(x);
            let holds = self.cells.solid(self.cells.tile(x, floor + 1));
            let holds = holds && !self.is_protected(x, floor + 1);
            floor - y <= 1 && holds && (top..=floor).all(|y| self.cells.tile(x, y) == Tile::AIR.0)
        });
        let is_free = is_near && is_clear && self.is_lot_empty(columns, top..=y + 1);
        is_free.then_some(Cell { x, y })
    }

    /// Клетка над травой в этом столбце.
    fn lawn(&self, x: i32) -> i32 {
        self.land.grass(x) - 1
    }

    /// Где стоит доска: земля под её серединой и на сколько точек ниже земля под левой ножкой и под правой. `None` —
    /// доски нет, или котик в доме и её не видит.
    pub fn clue_board(&self) -> Option<(Vec2, [f32; 2])> {
        let Cell { x, y } = self.aerial.case.place.filter(|_| !self.hero.indoors)?;
        let legs = [x - WIDE, x + WIDE].map(|x| (self.lawn(x) - y) as f32 * TILE as f32);
        Some((center((x, y)).offset(0.0, 0.5 * TILE), legs))
    }

    /// Середина доски, если клавиша E достанет до неё, а не до радистов.
    pub fn clues_at_hand(&self) -> Option<Vec2> {
        let (at, _) = self.clue_board()?;
        let at = at.offset(0.0, -MIDDLE);
        let gap = self.hero.position.distance_to(at);
        let is_nearest = self.aerial_near().is_none_or(|(other, _)| gap < other);
        (gap < REACH && is_nearest).then_some(at)
    }
}

const _: () = assert!(CASE_TALKS.len() == SHOTS + 4);
