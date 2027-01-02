//! Выделенный сервер «Мур-Глитч» (docs/server.md): мир, который живёт сам по себе, а котики в него приходят и уходят.
//!
//! [`Hall`] держит мир и сеть и по шагу играет ходы. [`Vault`] пишет мир на диск, [`Diary`] — кто чем в нём занимался,
//! [`Pulse`] раз в минуту говорит, хватает ли серверу сил, [`Doorman`] — кого не впустили, а [`Flags`] — как его подняли.
//! С соседними серверами мир знакомит [`Links`]. Всеми файлами ведает [`Office`], и ходы диска не ждут. Склеивает всё это
//! и ждёт остановки [`serve()`]. [`trial`] проверяет готовый мир: заходит в него гостем. Вышла новая версия —
//! [`Renewal`] ставит её сам.

mod bans;
pub mod check;
pub mod crash;
mod desk;
mod diary;
mod doorman;
pub mod farms;
mod flags;
mod hall;
mod head;
mod journal;
pub mod links;
pub mod locks;
pub mod moderation;
mod office;
mod pulse;
pub mod renew;
mod serve;
pub mod signals;
pub mod trial;
mod vault;
pub mod window;
pub mod worlds;

pub use bans::Bans;
pub use desk::Desk;
pub use diary::Diary;
pub use doorman::Doorman;
pub use flags::{Flags, HELP};
pub use hall::{Complaint, Draft, Fall, Hall, News, Played, LONELY, RAISED, STUMBLED};
pub use head::Heads;
pub use journal::Journal;
pub use links::Links;
pub use moderation::Moderation;
pub use office::{Office, Papers, Reply, Round};
pub use pulse::{Pulse, Sight};
pub use renew::Renewal;
pub use serve::{serve, End};
pub use vault::{mark_alive, refusal, Vault, LOCK, SLEPT};

use mur_glitch_core::{skills::Skills, world::Player};
use std::time::{SystemTime, UNIX_EPOCH};

/// Который час, секунды Unix.
pub fn unix_now() -> i64 {
    let since = SystemTime::now().duration_since(UNIX_EPOCH);
    since.map_or(0, |since| since.as_secs() as i64)
}

/// Свежий файл с таким именем в папке миров просит сервер остановиться.
pub const STOP: &str = "server_stop";
/// Это слышат все, кто играет, когда сервер выключают.
pub const LEAVES: &str = "Сервер перезапускается. Мир сохранён — заходи снова через минутку!";

/// Котик из файла мира ничего не умеет: на сервере он только сторож.
pub const WARDEN: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
