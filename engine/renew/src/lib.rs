//! Новая версия на место старой: где о ней спросить, как скачать и проверить и как поменять программы местами. Одно и то же
//! нужно игре (engine/client) и серверу (engine/server); когда и кого об этом спросить, каждый решает сам.
pub mod channel;
mod package;
mod place;
#[doc(hidden)]
pub mod sample;
pub mod web;

pub use package::Package;
pub use place::Place;
