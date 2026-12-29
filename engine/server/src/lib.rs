//! Выделенный сервер «Мур-Глитч» (docs/server.md): мир, который живёт сам по себе, а котики в него приходят и уходят.
//!
//! [`Hall`] держит мир и сеть и по шагу играет ходы. [`Vault`] пишет мир на диск, [`Diary`] — кто чем в нём занимался,
//! [`Pulse`] раз в минуту говорит, хватает ли серверу сил, а [`Flags`] — как его подняли. Склеивает всё это и ждёт остановки `main.rs`. [`trial`] проверяет
//! готовый мир: заходит в него гостем.

mod bans;
mod diary;
mod flags;
mod hall;
pub mod locks;
pub mod moderation;
mod pulse;
pub mod signals;
pub mod trial;
mod vault;
pub mod worlds;

pub use bans::Bans;
pub use diary::Diary;
pub use flags::{Flags, HELP};
pub use hall::{Complaint, Hall, News, Played};
pub use moderation::Moderation;
pub use pulse::{Pulse, Sight};
pub use vault::{refusal, Vault};

use mur_glitch_core::{skills::Skills, world::Player};

/// Котик из файла мира ничего не умеет: на сервере он только сторож.
pub const WARDEN: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
