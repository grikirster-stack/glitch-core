//! Выделенный сервер «Мур-Глитч» (docs/server.md): мир, который живёт сам по себе, а котики в него приходят и уходят.
//!
//! [`Hall`] держит мир и сеть и по шагу играет ходы. [`Vault`] пишет мир на диск, [`Pulse`] раз в минуту говорит, хватает
//! ли серверу сил, а [`Flags`] — как его подняли. Склеивает всё это и ждёт остановки `main.rs`.

mod bans;
mod flags;
mod hall;
pub mod locks;
pub mod moderation;
mod pulse;
pub mod signals;
mod vault;

pub use bans::Bans;
pub use flags::{Flags, HELP};
pub use hall::{Complaint, Hall, News};
pub use moderation::Moderation;
pub use pulse::{Pulse, Sight};
pub use vault::{refusal, Vault};
