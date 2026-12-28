//! Ярмарка соседей (scripts/world/neighbor_fair.gd, docs/adr/0034-neighbor-rivalry.md): очки смены, советы,
//! сколько рыбок не хватает, и книга двора. Сами дворы стоят в мире, про них — `world/fair.rs`.

mod score;
mod yard;

pub use score::{
    best_shift, is_drill, rating, shift_goal, with_shift, Cash, Lane, Plan, Shift, Tally,
    ALL_LANES, FOCUS_MIN, FOCUS_POINTS, INCOME_CAP, LIGHT_NEED, LIGHT_POINTS, MAX_POINTS,
    POINTS_PER_FISH, WINDOW,
};
pub use yard::{
    Feud, Id, Mark, Marks, Night, Outcome, Over, Parting, Phase, RaidMode, Raided, Yard, ANGLER,
    MERCHANT, MOST_YARDS, NICK, RAID_MOST,
};
